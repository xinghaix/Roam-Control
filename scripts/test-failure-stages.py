#!/usr/bin/env python3
"""Compile the production classifier and check native-message coverage offline."""
from pathlib import Path
import json, re, subprocess, tempfile

root = Path(__file__).resolve().parents[1]
diagnostics = root / 'RoamControl/Services/Tunnel/LocalDiagnosticsTypes.swift'
bg_helper = root / 'RoamControl/Services/BackgroundTaskIdentifier.swift'
native = (root / 'Native/RoamPairingFFI/src/lib.rs').read_text()
location = native[native.index('async fn run_location_session('):native.index('fn current_coordinates(')]
messages = re.findall(r'"([^"\n]+)"\.to_string\(\)', location)
assert len(messages) >= 30

checks = [
    'import Foundation',
    'precondition(FailureStage.classify("Roam Control could not confirm stopping location simulation.", fallback: .locationUnknown) == .locationRestore)',
    'precondition(SchedulerFailureReason.classify(NSError(domain: "BGTaskSchedulerErrorDomain", code: 1)) == .unavailable)',
    'precondition(SchedulerFailureReason.classify(NSError(domain: "BGTaskSchedulerErrorDomain", code: 2)) == .tooManyPendingRequests)',
    'precondition(SchedulerFailureReason.classify(NSError(domain: "BGTaskSchedulerErrorDomain", code: 3)) == .notPermitted)',
    'precondition(SchedulerFailureReason.classify(NSError(domain: "BGTaskSchedulerErrorDomain", code: 4)) == .immediateRunIneligible)',
    'precondition(SchedulerFailureReason.classify(NSError(domain: "BGTaskSchedulerErrorDomain", code: 99)) == .unknown)',
    'precondition(SchedulerFailureReason.classify(NSError(domain: "private network detail", code: 4, userInfo: [NSLocalizedDescriptionKey: "credential PIN device name"])) == .unknown)',
    'precondition(FailureDisposition.terminal.rawValue == "terminal")',
    'precondition(FailureDisposition.recoverable.rawValue == "recoverable")',
]

coordinator = (root / 'RoamControl/Services/Tunnel/LocalDeviceSessionCoordinator.swift').read_text()
assert 'onRecoveryNeeded?(failureSnapshot(stage: .schedulerRegistration, disposition: .recoverable))' in coordinator
assert 'onRecoveryNeeded?(failureSnapshot(stage: stage, disposition: .recoverable))' in coordinator
assert 'onFailure?(failureSnapshot(stage: stage))' in coordinator
assert 'self.onFailure?(.schedulerSubmission)' not in coordinator

for message in messages:
    checks.append('precondition(FailureStage.classify(' + json.dumps(message) + ', fallback: .locationUnknown) != .locationUnknown)')

checks += [
    'precondition(FailureStage.classify("The iPhone rejected the saved pairing session.", fallback: .locationUnknown) == .pairVerification)',
    'precondition(FailureStage.classify("The local device tunnel did not open the secure tunnel in time.", fallback: .locationUnknown) == .tunnelConnection)',
    'precondition(FailureStage.classify("Roam Control could not start its built-in VPN tunnel.", fallback: .locationUnknown) == .vpnConnection)',
    'precondition(FailureStage.classify("The iPhone ended the active location session.", fallback: .locationUnknown) == .locationActiveWrite)',
    'precondition(FailureStage.classify("Roam Control could not securely store the new pairing.", fallback: .pairingUnknown) == .pairingStorage)',
    'precondition(FailureStage.classify("Pairing took too long. Return to Roam Control and try again.", fallback: .pairingUnknown) == .pairingExpired)',
    'precondition(FailureStage.classify("Pairing timed out while preparing the local session. Return to Roam Control and try again.", fallback: .pairingUnknown) == .pairingExpired)',
    'precondition(FailureStage.classify("Pairing timed out while waiting for Settings. Open Developer Mode first, then try pairing again.", fallback: .pairingUnknown) == .pairingExpired)',
    'precondition(FailureStage.classify("Pairing timed out before the code was confirmed in Settings. Return to Roam Control and try again with a new code.", fallback: .pairingUnknown) == .pairingExpired)',
    'precondition(FailureStage.classify("Pairing timed out while saving the pairing keys. Return to Roam Control to check whether pairing completed or try again.", fallback: .pairingUnknown) == .pairingExpired)',
    'precondition(FailureStage.classify("private device name PIN 123456 coordinates 51.5,-0.1", fallback: .locationUnknown) == .locationUnknown)',
    'precondition(FailureStage.classify("unknown credentials", fallback: .pairingUnknown) == .pairingUnknown)',
    'precondition(FailureStage.allCases.allSatisfy { $0.rawValue.allSatisfy { $0.isLetter } })',
]

pairing = (root / 'RoamControl/Services/Pairing/OnDevicePairingCoordinator.swift').read_text()
assert 'lastActivePhaseBeforeExpiry' in pairing
assert 'didExpirePairing = true' in pairing
assert 'lastFailureStage = .pairingExpired' in pairing
assert 'UNUserNotificationCenter' in pairing

with tempfile.TemporaryDirectory() as temp:
    source = Path(temp) / 'main.swift'
    source.write_text('\n'.join(checks) + '\nprint("Failure-stage checks passed")\n')
    binary = Path(temp) / 'check'
    subprocess.run(
        [
            'xcrun', 'swiftc', '-module-cache-path', str(Path(temp) / 'cache'),
            str(bg_helper), str(diagnostics), str(source), '-o', str(binary),
        ],
        check=True,
    )
    subprocess.run([str(binary)], check=True)

print(f'Covered {len(messages)} native location error messages; no network requests made.')
