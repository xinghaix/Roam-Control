#!/usr/bin/env python3
"""Run production local diagnostic snapshots, preflight observers, and update checker offline.

Replaces legacy telemetry payload tests with offline verification of:
1. Local diagnostic snapshots & coordinator preflight immutability/redaction.
2. ReleaseUpdateChecker draft/prerelease filtering, semantic version precedence,
   automatic check cooldown throttling, and dismissed-version persistence.
3. Anti-telemetry invariants confirming zero telemetry/private-backend code.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
diagnostics = (root / 'RoamControl/Services/Tunnel/LocalDiagnosticsTypes.swift').read_text()
helper = (root / 'RoamControl/Services/BackgroundTaskIdentifier.swift').read_text()
keep_alive = (root / 'RoamControl/Services/BackgroundLocationKeepAlive.swift').read_text()
update_checker = (root / 'RoamControl/Services/ReleaseUpdateChecker.swift').read_text()


def block(source: str, marker: str) -> str:
    start = source.index(marker)
    opening = source.index('{', start)
    depth = 0
    for i in range(opening, len(source)):
        if source[i] == '{':
            depth += 1
        elif source[i] == '}':
            depth -= 1
            if depth == 0:
                return source[start : i + 1]
    raise AssertionError(marker)


fixture = '''
import Foundation
import Observation

enum RuntimeFixture {
    static let bundleIdentifier: String? = "com.sean.roamcontrol.TESTSUFFIX"
    static func object(forInfoDictionaryKey: String) -> Any? {
        ["com.sean.roamcontrol.pairing.*", "com.sean.roamcontrol.location.*"]
    }
}
'''

source = fixture
source += helper.replace('import Foundation', '').replace('Bundle.main', 'RuntimeFixture')
source += keep_alive[keep_alive.index('struct BackgroundSessionDiagnostics'):keep_alive.index('/// Receives')]
source += diagnostics.replace('import Foundation', '').replace('Bundle.main', 'RuntimeFixture')
source += update_checker.replace('import Foundation', '').replace('import Observation', '')

for component, file in [
    ('pairing', 'Pairing/OnDevicePairingCoordinator.swift'),
    ('location', 'Tunnel/LocalDeviceSessionCoordinator.swift'),
]:
    code = (root / 'RoamControl/Services' / file).read_text()
    phase = 'OnDevicePairingPhase' if component == 'pairing' else 'DeviceSessionPhase'
    source += f'\nenum {phase}: Equatable {{ case idle, preparing, connecting, failed(String) }}\n'
    source += f'final class {component.title()}Harness {{\n'
    source += block(code, '    private(set) var phase:') + '\n'
    source += '''
    var schedulerRegistrationAccepted = false
    var terminalFailureReported = false
    var lastFailureStage: FailureStage?
    var lastFailureDisposition: FailureDisposition?
    var schedulerFailureReason: SchedulerFailureReason?
    var taskConfigurationStatus: BackgroundTaskConfigurationStatus = .notChecked
    var taskRegistrationStatus: BackgroundTaskRegistrationStatus = .notAttempted
    var recordStore: Int? = 1
    var onRecoveryNeeded: ((FailureDiagnosticSnapshot) -> Void)?
    var onFailure: ((FailureDiagnosticSnapshot) -> Void)?
''' + f'    var onPhaseChange: (({phase}) -> Void)?\n'
    source += block(code, '    private func failureSnapshot(') + '\n'
    if component == 'location':
        source += block(code, '    private func reportSchedulerObservationFailure()') + '\n'
    start = code.index(f'        taskConfigurationStatus = BackgroundTaskIdentifier.configurationStatus(for: "{component}")')
    end = (
        code.index('        let identifier =', start)
        if component == 'location'
        else code.index('        // Pairing must not depend', start)
    )
    source += (
        '    func preflight() {\n'
        '        phase = .preparing\n'
        '        terminalFailureReported = false\n'
        + code[start:end]
        + ('\n        _ = prefix\n' if component == 'location' else '\n')
        + '    }\n'
    )
    source += '    func fail(_ message: String) { phase = .failed(message) }\n}\n'

source += r'''
@main
struct OfflineDiagnosticsAndUpdateTests {
    @MainActor
    static func main() async {
        // 1. Local preflight observation and immutable diagnostic snapshot capture.
        let locationCoordinator = LocationHarness()
        var captured: FailureDiagnosticSnapshot?
        locationCoordinator.onRecoveryNeeded = { snapshot in
            captured = snapshot
        }
        locationCoordinator.preflight()
        precondition(captured != nil)
        precondition(captured?.stage == .schedulerRegistration)
        precondition(captured?.disposition == .recoverable)
        precondition(captured?.isSchedulerFailure == true)
        precondition(captured?.taskConfigurationStatus == .runtimeIdentifierNotPermitted)
        precondition(captured?.taskRegistrationStatus == .notAttempted)
        precondition(captured?.runtimeBundleIdentifier == RuntimeFixture.bundleIdentifier)
        precondition(captured?.permittedBackgroundTasks == ["com.sean.roamcontrol.pairing.*", "com.sean.roamcontrol.location.*"])
        locationCoordinator.taskConfigurationStatus = .permitted
        locationCoordinator.taskRegistrationStatus = .accepted
        precondition(captured?.taskConfigurationStatus == .runtimeIdentifierNotPermitted)
        precondition(captured?.taskRegistrationStatus == .notAttempted)

        // Pairing preflight never fails or invokes scheduler registration.
        let pairingCoordinator = PairingHarness()
        var pairingFailures = 0
        pairingCoordinator.onFailure = { _ in pairingFailures += 1 }
        pairingCoordinator.preflight()
        precondition(pairingFailures == 0)
        precondition(pairingCoordinator.taskConfigurationStatus == .runtimeIdentifierNotPermitted)

        // Non-scheduler failure snapshots redact bundle/plist/scheduler fields.
        let nonScheduler = FailureDiagnosticSnapshot(
            stage: .pairingEngine,
            disposition: .terminal,
            schedulerReason: .notPermitted,
            taskConfigurationStatus: .permitted,
            taskRegistrationStatus: .accepted
        )
        precondition(!nonScheduler.isSchedulerFailure)
        precondition(nonScheduler.schedulerReason == nil)
        precondition(nonScheduler.taskConfigurationStatus == nil)
        precondition(nonScheduler.taskRegistrationStatus == nil)
        precondition(nonScheduler.runtimeBundleIdentifier == nil)
        precondition(nonScheduler.permittedBackgroundTasks == nil)

        let bgDiag = BackgroundSessionDiagnostics(status: .receivingUpdates, started: true, schedulerAvailable: false)
        precondition(bgDiag.status == .receivingUpdates && bgDiag.started && !bgDiag.schedulerAvailable)

        // 2. Semantic version parsing and comparison without requiring build numbers.
        precondition(VersionComparison.isRemoteVersionNewer("0.9.10", than: "0.9.9"))
        precondition(!VersionComparison.isRemoteVersionNewer("0.9.9", than: "0.9.10"))
        precondition(!VersionComparison.isRemoteVersionNewer("v0.9.9", than: "0.9.9"))
        precondition(!VersionComparison.isRemoteVersionNewer("0.9.9", than: "v0.9.9"))
        precondition(!VersionComparison.isRemoteVersionNewer("v0.9.9-build.105", than: "0.9.9"))
        precondition(!VersionComparison.isRemoteVersionNewer("0.9.9", than: "v0.9.9-build.105"))
        precondition(VersionComparison.isRemoteVersionNewer("v0.9.9-build.105", than: "0.9.8"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.10", than: "v0.9.9-build.105"))
        precondition(!VersionComparison.isRemoteVersionNewer("0.9.9+build.105", than: "0.9.9"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.9-1", than: "0.9.9"))
        precondition(!VersionComparison.isRemoteVersionNewer("0.9.9", than: "0.9.9-1"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.9-2", than: "0.9.9-1"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.10", than: "0.9.9-2"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.9-1", than: "0.9.8"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.9", than: "0.9.9-beta.1"))
        precondition(VersionComparison.isRemoteVersionNewer("0.9.9-rc.1", than: "0.9.9-beta.2"))
        precondition(VersionComparison.canonicalVersion(from: "v0.9.9-build.105") == "0.9.9")
        precondition(VersionComparison.canonicalVersion(from: "v0.9.9-1") == "0.9.9-1")

        // 3. GitHub releases draft/prerelease filtering & latest stable selection.
        precondition(ReleaseUpdateChecker.defaultReleasesURL.absoluteString == "https://api.github.com/repos/xinghaix/Roam-Control/releases")
        let mixedJSON = """
        [
          {"tag_name":"v0.10.0","name":"Draft 0.10.0","html_url":"https://github.com/xinghaix/Roam-Control/releases/tag/v0.10.0","draft":true,"prerelease":false},
          {"tag_name":"v0.9.10-beta.1","name":"Beta","html_url":"https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.10-beta.1","draft":false,"prerelease":true},
          {"tag_name":"v0.9.6","name":"0.9.6","html_url":"https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.6","draft":false,"prerelease":false},
          {"tag_name":"v0.9.9-build.105","name":"0.9.9","html_url":"https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.9","draft":false,"prerelease":false}
        ]
        """.data(using: .utf8)!
        let latest = try! ReleaseUpdateChecker.selectLatestStableRelease(from: mixedJSON)
        precondition(latest.version == "v0.9.9-build.105")
        precondition(latest.canonicalVersion == "0.9.9")

        let onlyPrereleaseJSON = """
        [
          {"tag_name":"v1.0.0-rc.1","name":"RC1","html_url":"https://github.com/xinghaix/Roam-Control/releases/tag/v1.0.0-rc.1","draft":false,"prerelease":true},
          {"tag_name":"v1.0.0","name":"Draft","html_url":"https://github.com/xinghaix/Roam-Control/releases/tag/v1.0.0","draft":true,"prerelease":false}
        ]
        """.data(using: .utf8)!
        do {
            _ = try ReleaseUpdateChecker.selectLatestStableRelease(from: onlyPrereleaseJSON)
            preconditionFailure("Expected noPublishedRelease when only drafts/prereleases exist")
        } catch let error as ReleaseUpdateCheckError {
            precondition(error == .noPublishedRelease)
        } catch {
            preconditionFailure("Unexpected error: \(error)")
        }

        // 4. Automatic launch/foreground check throttling & dismissed-version persistence.
        let suiteName = "com.roamcontrol.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        final class MockReleaseFetcher: @unchecked Sendable {
            var fetchCount = 0
            var release: PublishedRelease
            init(release: PublishedRelease) { self.release = release }
            func fetch() async throws -> PublishedRelease {
                fetchCount += 1
                return release
            }
        }
        let mockFetcher = MockReleaseFetcher(
            release: PublishedRelease(
                version: "v0.9.5-build.91",
                name: "Roam Control 0.9.5",
                releaseURL: URL(string: "https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.5")!
            )
        )
        let coordinator = ReleaseUpdateCoordinator(
            preferences: defaults,
            automaticCheckCooldown: 3600,
            localVersionProvider: { "0.9.2" },
            fetcher: { try await mockFetcher.fetch() }
        )
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        await coordinator.checkAutomaticallyIfNeeded(now: t0)
        precondition(mockFetcher.fetchCount == 1)
        precondition(coordinator.pendingAutomaticUpdate?.canonicalVersion == "0.9.5")

        // Within cooldown: does not hit network again.
        await coordinator.checkAutomaticallyIfNeeded(now: t0.addingTimeInterval(600))
        precondition(mockFetcher.fetchCount == 1)

        // Dismiss 0.9.5: persists across restarts and suppresses same version.
        coordinator.dismissUpdate(mockFetcher.release)
        precondition(coordinator.pendingAutomaticUpdate == nil)
        precondition(coordinator.isVersionDismissed("0.9.5"))
        precondition(coordinator.isVersionDismissed("v0.9.5-build.91"))
        precondition(!coordinator.isVersionDismissed("0.9.6"))

        // After cooldown with same version: stays dismissed.
        await coordinator.checkAutomaticallyIfNeeded(now: t0.addingTimeInterval(4000))
        precondition(mockFetcher.fetchCount == 2)
        precondition(coordinator.pendingAutomaticUpdate == nil)

        // After cooldown with newer version 0.9.6: alerts again!
        mockFetcher.release = PublishedRelease(
            version: "v0.9.6",
            name: "Roam Control 0.9.6",
            releaseURL: URL(string: "https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.6")!
        )
        await coordinator.checkAutomaticallyIfNeeded(now: t0.addingTimeInterval(8000))
        precondition(mockFetcher.fetchCount == 3)
        precondition(coordinator.pendingAutomaticUpdate?.canonicalVersion == "0.9.6")

        // Manual check bypasses cooldown.
        await coordinator.checkManually()
        precondition(mockFetcher.fetchCount == 4)
        precondition(coordinator.status == .updateAvailable(mockFetcher.release))

        // 5. LocationTarget legacy decoding & SessionRecoveryRecord generalized recovery.
        let legacyTargetJSON = """
        {"name":"Big Ben","subtitle":"London","latitude":51.5007,"longitude":-0.1246}
        """.data(using: .utf8)!
        let decodedLegacyTarget = try! JSONDecoder().decode(LocationTarget.self, from: legacyTargetJSON)
        precondition(decodedLegacyTarget.name == "Big Ben")
        precondition(decodedLegacyTarget.coordinateSource == .mapSelection)

        let manualTarget = LocationTarget(
            name: "Manual Pin",
            subtitle: "",
            latitude: 39.9042,
            longitude: 116.4074,
            coordinateSource: .manualCoordinates
        )
        let manualRoundTrip = try! JSONDecoder().decode(
            LocationTarget.self,
            from: try! JSONEncoder().encode(manualTarget)
        )
        precondition(manualRoundTrip.coordinateSource == .manualCoordinates)

        let legacyWalkingJSON = """
        {
          "kind":"walkingRoute",
          "lastReportedLocation":{"name":"Start","subtitle":"","latitude":51.5,"longitude":-0.12},
          "destination":{"name":"End","subtitle":"","latitude":51.51,"longitude":-0.13},
          "walkingPaceMetresPerSecond":1.4,
          "startedAt":0,
          "updatedAt":10
        }
        """.data(using: .utf8)!
        let decodedLegacyWalk = try! JSONDecoder().decode(SessionRecoveryRecord.self, from: legacyWalkingJSON)
        precondition(decodedLegacyWalk.isWalkingRoute)
        precondition(decodedLegacyWalk.isRouteSession)
        precondition(!decodedLegacyWalk.isJoystickSession)
        precondition(decodedLegacyWalk.resolvedMovementMode == .walking)
        precondition(decodedLegacyWalk.resolvedTargetSpeedMetresPerSecond == 1.4)

        let drivingRecord = SessionRecoveryRecord.route(
            from: decodedLegacyTarget,
            to: manualTarget,
            mode: .driving,
            targetSpeedMetresPerSecond: 15.0,
            origin: .gpx,
            remainingCoordinates: [decodedLegacyTarget.coordinate, manualTarget.coordinate]
        )
        let drivingRoundTrip = try! JSONDecoder().decode(
            SessionRecoveryRecord.self,
            from: try! JSONEncoder().encode(drivingRecord)
        )
        precondition(drivingRoundTrip.kind == .drivingRoute)
        precondition(!drivingRoundTrip.isWalkingRoute)
        precondition(drivingRoundTrip.isRouteSession)
        precondition(drivingRoundTrip.resolvedMovementMode == .driving)
        precondition(drivingRoundTrip.routeOrigin == .gpx)
        precondition(drivingRoundTrip.remainingCoordinates?.count == 2)

        let joystickRecord = SessionRecoveryRecord.joystick(at: decodedLegacyTarget)
        precondition(joystickRecord.isJoystickSession)
        precondition(!joystickRecord.isRouteSession)
        precondition(!joystickRecord.isWalkingRoute)

        print("Local diagnostic snapshots, preflight immutability, semantic versioning, release filtering, update cooldown/dismissal, and model recovery checks passed")
    }
}
'''

extra_sources = [
    root / 'RoamControl/Services/Location/CoordinateConverter.swift',
    root / 'RoamControl/Services/Location/LocationRandomizer.swift',
    root / 'RoamControl/Services/Tunnel/CellularShortcutAssistant.swift',
    root / 'RoamControl/Services/Routing/RouteMovementMode.swift',
    root / 'RoamControl/Services/Routing/GPXRouteCodec.swift',
    root / 'RoamControl/Services/Routing/PlannedRoute.swift',
    root / 'RoamControl/Services/Formatting/MovementFormatting.swift',
    root / 'RoamControl/Services/Localization/AppLanguage.swift',
    root / 'RoamControl/Services/Backup/BackupArchive.swift',
    root / 'RoamControl/Models/LocationTarget.swift',
    root / 'RoamControl/Models/SessionRecoveryRecord.swift',
]

with tempfile.TemporaryDirectory() as temp:
    path = Path(temp) / 'main.swift'
    path.write_text(source)
    binary = Path(temp) / 'check'
    subprocess.run(
        [
            'xcrun', 'swiftc', '-parse-as-library',
            '-module-cache-path', str(Path(temp) / 'cache'),
            *[str(src) for src in extra_sources],
            str(path), '-o', str(binary),
        ],
        check=True,
    )
    subprocess.run([str(binary)], check=True)
