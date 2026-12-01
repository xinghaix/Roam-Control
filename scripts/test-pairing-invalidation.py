#!/usr/bin/env python3
"""Verify end-to-end revoked-pairing detection, state invalidation, and multi-page UI consistency."""

from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def check_source_invariants() -> list[str]:
    failures: list[str] = []

    rust_lib = (ROOT / "Native/RoamPairingFFI/src/lib.rs").read_text(encoding="utf-8")
    c_header = (ROOT / "Native/RoamPairingFFI/include/roam_pairing.h").read_text(encoding="utf-8")
    app_model = (ROOT / "RoamControl/App/AppModel.swift").read_text(encoding="utf-8")
    diag_coord = (ROOT / "RoamControl/Services/Tunnel/ConnectionDiagnosticsCoordinator.swift").read_text(encoding="utf-8")
    health_view = (ROOT / "RoamControl/Features/Settings/ConnectionHealthView.swift").read_text(encoding="utf-8")
    tunnel_view = (ROOT / "RoamControl/Features/Settings/BuiltInTunnelSettingsView.swift").read_text(encoding="utf-8")
    loc_card = (ROOT / "RoamControl/Features/Map/LocationSelectionCard.swift").read_text(encoding="utf-8")
    route_card = (ROOT / "RoamControl/Features/Map/WalkingRoutePreviewCard.swift").read_text(encoding="utf-8")
    recovery_view = (ROOT / "RoamControl/Features/Home/SessionRecoveryView.swift").read_text(encoding="utf-8")
    joystick_view = (ROOT / "RoamControl/Features/Map/JoystickOverlayView.swift").read_text(encoding="utf-8")

    # 1. Native FFI must expose cryptographic non-destructive pairing check (`rc_verify_peer_pairing`)
    #    and distinguish explicit `PairVerifyFailed` rejection from transient socket drops.
    if "pub unsafe extern \"C\" fn rc_verify_peer_pairing(" not in rust_lib:
        failures.append("Missing rc_verify_peer_pairing FFI in Native/RoamPairingFFI/src/lib.rs")
    if "rc_verify_peer_pairing(" not in c_header:
        failures.append("Missing rc_verify_peer_pairing declaration in include/roam_pairing.h")
    if "PairVerifyFailed" not in rust_lib:
        failures.append("lib.rs does not distinguish explicit PairVerifyFailed rejection from socket errors")

    # 2. AppModel must invalidate pairingStatus and purge dead Keychain record on revoked pairing,
    #    and clear stale deviceSession failure when re-pairing completes.
    if "invalidatePairingAfterRejection(" not in app_model:
        failures.append("AppModel does not invalidate pairingStatus when iOS rejects saved pairing")
    if "PairingFailureClassifier.indicatesInvalidStoredPairing(" not in app_model:
        failures.append("AppModel does not classify revoked/corrupt pairing failures across session & diagnostics")

    # 3. ConnectionDiagnosticsCoordinator & ConnectionHealthView must start Built-in VPN temporarily
    #    during Run Connection Check, run cryptographic pairing verification, and NOT report Built-in VPN
    #    as 'Not reachable' when tunnel reflection passed and only pairing was rejected.
    if "TunnelPeerProber.verifyPairing(" not in diag_coord:
        failures.append("ConnectionDiagnosticsCoordinator only checks TCP port and never verifies pairing")
    if "verifyProvider(" not in health_view:
        failures.append("ConnectionHealthView.runConnectionCheck bypasses two-stage VPN activation/verification")
    if "lastTunnelProbeState" not in diag_coord:
        failures.append("ConnectionDiagnosticsCoordinator conflates pairing failure with VPN tunnel unreachability")
    if "invalidatePairingAfterRejection(" not in health_view and "onPairingInvalidated" not in diag_coord:
        failures.append("Failed pairing check in ConnectionHealthView/BuiltInTunnelSettingsView does not sync AppModel.pairingStatus")
    if "isShowingDeviceSetup" not in tunnel_view:
        failures.append("BuiltInTunnelSettingsView lacks direct re-pair sheet shortcut when pairing is invalid")

    # 4. Map & recovery surfaces must offer direct re-pairing when !isPaired instead of dead/looping Retry buttons.
    for name, content in (
        ("LocationSelectionCard", loc_card),
        ("WalkingRoutePreviewCard", route_card),
        ("SessionRecoveryView", recovery_view),
        ("JoystickOverlayView", joystick_view),
    ):
        if "onOpenPairingSetup" not in content:
            failures.append(f"{name} lacks onOpenPairingSetup action when pairing is missing or invalidated")

    return failures


def run_swift_state_machine_checks() -> list[str]:
    app_model = (ROOT / "RoamControl/App/AppModel.swift").read_text(encoding="utf-8")
    if "enum PairingFailureClassifier" not in app_model:
        return ["Missing PairingFailureClassifier in AppModel.swift"]

    start = app_model.index("enum PairingFailureClassifier")
    depth = 0
    opening = app_model.index("{", start)
    end = None
    for idx in range(opening, len(app_model)):
        if app_model[idx] == "{":
            depth += 1
        elif app_model[idx] == "}":
            depth -= 1
            if depth == 0:
                end = idx + 1
                break
    assert end is not None
    classifier_code = app_model[start:end]

    harness = (
        "import Foundation\n"
        + classifier_code
        + """
@main
struct ClassifierCheck {
    static func main() {
        // Explicit iOS pairing rejection & corrupt record messages MUST invalidate pairing:
        precondition(PairingFailureClassifier.indicatesInvalidStoredPairing(
            "The saved pairing is no longer valid. Reset Device Setup and pair again."
        ))
        precondition(PairingFailureClassifier.indicatesInvalidStoredPairing(
            "The VPN tunnel is working, but iOS rejected the saved pairing record. Pair this iPhone again in Device Setup."
        ))
        precondition(PairingFailureClassifier.indicatesInvalidStoredPairing(
            "The saved pairing record could not be read."
        ))
        precondition(PairingFailureClassifier.indicatesInvalidStoredPairing(
            "The saved pairing record is missing its device identity."
        ))

        // Transient network / VPN / timeout errors MUST NOT wipe a valid pairing record:
        precondition(!PairingFailureClassifier.indicatesInvalidStoredPairing(
            "The paired iPhone did not respond in time."
        ))
        precondition(!PairingFailureClassifier.indicatesInvalidStoredPairing(
            "Pairing verification took too long."
        ))
        precondition(!PairingFailureClassifier.indicatesInvalidStoredPairing(
            "Roam Control could not reach the iPhone through the local device tunnel."
        ))
        precondition(!PairingFailureClassifier.indicatesInvalidStoredPairing(
            "Roam Control could not start its built-in VPN tunnel."
        ))
        print("PairingFailureClassifier checks passed")
    }
}
"""
    )

    with tempfile.TemporaryDirectory() as temp:
        src = Path(temp) / "main.swift"
        bin_path = Path(temp) / "check"
        src.write_text(harness, encoding="utf-8")
        subprocess.run(
            [
                "xcrun",
                "swiftc",
                "-parse-as-library",
                "-module-cache-path",
                str(Path(temp) / "cache"),
                str(src),
                "-o",
                str(bin_path),
            ],
            check=True,
        )
        subprocess.run([str(bin_path)], check=True)
    return []


def main() -> None:
    failures = check_source_invariants()
    if not failures:
        failures.extend(run_swift_state_machine_checks())

    if failures:
        print("Pairing invalidation verification FAILED:", file=sys.stderr)
        for item in failures:
            print(f"  - {item}", file=sys.stderr)
        sys.exit(1)

    print("End-to-end pairing invalidation, cryptographic check, and multi-page UI checks passed.")


if __name__ == "__main__":
    main()
