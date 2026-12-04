#!/usr/bin/env python3
"""Check release, scheduler, anti-telemetry, and build-metadata invariants offline."""

from pathlib import Path
import plistlib
import re


ROOT = Path(__file__).resolve().parents[1]


def function_body(source: str, signature: str) -> str:
    start = source.index(signature)
    opening = source.index("{", start)
    depth = 0
    for index in range(opening, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return source[opening : index + 1]
    raise AssertionError(f"Unterminated function: {signature}")


# 1. Xcode project: automated build timestamp phase, no hardcoded stale timestamp, built-in tunnel extension.
project = (ROOT / "RoamControl.xcodeproj/project.pbxproj").read_text()
assert len(re.findall(r"CURRENT_PROJECT_VERSION = \d+;", project)) == 4
assert project.count("CURRENT_PROJECT_VERSION = 116;") == 4
assert len(re.findall(r"MARKETING_VERSION = [0-9.]+;", project)) == 4
assert project.count("MARKETING_VERSION = 0.9.15.2;") == 4
assert 'ROAMCONTROL_BUILD_TIMESTAMP = "2026-09-14T20:11:19Z";' not in project
assert "PBXShellScriptBuildPhase" in project
assert "RoamControlBuildTimestamp" in project
assert "PlistBuddy" in project
assert "date -u" in project
assert "RoamControlTunnel.appex" in project
assert 'CODE_SIGN_ENTITLEMENTS = "Configuration/RoamControl.entitlements";' in project
assert 'CODE_SIGN_ENTITLEMENTS = "Configuration/RoamControlTunnel.entitlements";' in project

# 2. Info.plist & xcconfig: zero telemetry keys, valid background configuration.
with (ROOT / "Configuration/RoamControl-Info.plist").open("rb") as stream:
    info = plistlib.load(stream)

for forbidden_plist_key in (
    "RoamControlTelemetryAppID",
    "RoamControlTelemetryNamespace",
    "RoamControlSelfHostedTelemetryEndpoint",
    "RoamControlSelfHostedTelemetryToken",
):
    assert forbidden_plist_key not in info, f"Forbidden plist key found: {forbidden_plist_key}"

assert "RoamControlBuildTimestamp" in info
query_schemes = info.get("LSApplicationQueriesSchemes", [])
assert "localdevvpn" not in [scheme.lower() for scheme in query_schemes]
assert set(query_schemes) == {"surge", "loon", "shadowrocket", "sing-box", "shortcuts"}
assert info["UIBackgroundModes"] == ["location"]
assert info["BGTaskSchedulerPermittedIdentifiers"] == [
    "$(PRODUCT_BUNDLE_IDENTIFIER).pairing.*",
    "$(PRODUCT_BUNDLE_IDENTIFIER).location.*",
]

# 2b. Built-in Packet Tunnel extension Info.plist & entitlements.
with (ROOT / "Configuration/RoamControlTunnel-Info.plist").open("rb") as stream:
    tunnel_info = plistlib.load(stream)
assert tunnel_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.networkextension.packet-tunnel"
assert tunnel_info["NSExtension"]["NSExtensionPrincipalClass"] == "$(PRODUCT_MODULE_NAME).PacketTunnelProvider"

for ent_rel in ("Configuration/RoamControl.entitlements", "Configuration/RoamControlTunnel.entitlements"):
    with (ROOT / ent_rel).open("rb") as stream:
        ent = plistlib.load(stream)
    assert ent["com.apple.developer.networking.networkextension"] == ["packet-tunnel-provider"], f"Missing packet-tunnel-provider in {ent_rel}"

assert (ROOT / "RoamControlTunnel/PacketTunnelProvider.swift").exists()
assert (ROOT / "RoamControl/Services/Tunnel/BuiltInTunnelManager.swift").exists()
assert (ROOT / "RoamControl/Services/Tunnel/TunnelMode.swift").exists()
assert (ROOT / "RoamControl/Services/Tunnel/CellularShortcutAssistant.swift").exists()
signed_shortcut = ROOT / "RoamControl/Resources/Roam Cellular Toggle.shortcut"
assert signed_shortcut.is_file() and signed_shortcut.read_bytes().startswith(b"AEA1")
assert (ROOT / "ProxyPlugins/README.md").exists()
assert (ROOT / "ProxyPlugins/Surge/RoamControl-Tunnel.sgmodule").exists()
assert (ROOT / "ProxyPlugins/Loon/RoamControl-Tunnel.lpx").exists()
assert (ROOT / "ProxyPlugins/sing-box/roamcontrol-tun-inbound.json").exists()

for config_rel in ("Configuration/Local.xcconfig", "Configuration/Local.private.xcconfig.example"):
    config_text = (ROOT / config_rel).read_text()
    for forbidden_key in (
        "ROAMCONTROL_TELEMETRY_APP_ID",
        "ROAMCONTROL_TELEMETRY_NAMESPACE",
        "ROAMCONTROL_SELFHOSTED_TELEMETRY_TOKEN",
        "TELEMETRY",
    ):
        assert forbidden_key not in config_text.upper(), f"Forbidden config token in {config_rel}: {forbidden_key}"

# 3. Privacy manifest: zero collected data types, UserDefaults CA92.1 preserved.
with (ROOT / "RoamControl/Resources/PrivacyInfo.xcprivacy").open("rb") as stream:
    privacy = plistlib.load(stream)

assert privacy["NSPrivacyTracking"] is False
assert privacy["NSPrivacyTrackingDomains"] == []
assert privacy["NSPrivacyCollectedDataTypes"] == []
assert privacy["NSPrivacyAccessedAPITypes"] == [
    {
        "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
        "NSPrivacyAccessedAPITypeReasons": ["CA92.1"],
    }
]

# 4. Deleted telemetry files must not exist; local replacements must exist.
assert not (ROOT / "RoamControl/Services/UsageAnalyticsService.swift").exists()
assert not (ROOT / "RoamControl/Features/Settings/UsageStatisticsPrivacyView.swift").exists()
assert (ROOT / "RoamControl/Services/Tunnel/LocalDiagnosticsTypes.swift").exists()
assert (ROOT / "RoamControl/Features/Settings/LocalPrivacyView.swift").exists()

# 5. Anti-telemetry & terminology scan across all RoamControl/ and Configuration/ files.
forbidden_tokens = (
    "telemetrydeck",
    "seanhowarth.ddns.net",
    "seanhowarthdev",
    "usageanalyticsservice",
    "usageanalyticsevent",
    "usagestatisticsprivacyview",
    "roamcontrolselfhostedtelemetry",
    "roamcontroltelemetryappid",
    "roamcontroltelemetrynamespace",
    "sharesanonymoususagestatistics",
    "anonymoususageidentifier",
    "hasreportedanalyticsparticipation",
    "spoofing",
    "spoofed",
    "localdevvpn",
)

for base_dir in ("RoamControl", "RoamControlTunnel", "Configuration"):
    for file_path in sorted((ROOT / base_dir).rglob("*")):
        if not file_path.is_file():
            continue
        if file_path.suffix in {".png", ".jpg", ".jpeg", ".pdf", ".xcassets", ".shortcut"}:
            continue
        content_lower = file_path.read_text(errors="ignore").lower()
        for token in forbidden_tokens:
            assert token not in content_lower, f"Forbidden token '{token}' found in {file_path.relative_to(ROOT)}"

# 6. Core release update checker & Settings feedback URL invariants.
update_checker = (ROOT / "RoamControl/Services/ReleaseUpdateChecker.swift").read_text()
assert "https://api.github.com/repos/xinghaix/Roam-Control/releases" in update_checker
assert "releases/latest" not in update_checker
assert "!release.draft, !release.prerelease" in update_checker

settings = (ROOT / "RoamControl/Features/Settings/SettingsView.swift").read_text()
assert "https://github.com/xinghaix/Roam-Control/issues/new?template=bug_report.yml" in settings
assert "https://github.com/xinghaix/Roam-Control/issues/new?template=feature_request.yml" in settings
assert "LocalPrivacyView()" in settings

# 7. Scheduler independence, keep-alive, and Connection Health local diagnostic invariants.
session = (ROOT / "RoamControl/Services/Tunnel/LocalDeviceSessionCoordinator.swift").read_text()
submission = function_body(session, "private func observeLocationScheduler()")
assert 'BackgroundTaskIdentifier.configurationStatus(for: "location")' in submission
assert "guard taskConfigurationStatus == .permitted," in submission
assert "submitTaskRequest" not in session
assert "runNativeLocationSession()" in function_body(session, "private func submitLocationTask()")

pairing = (ROOT / "RoamControl/Services/Pairing/OnDevicePairingCoordinator.swift").read_text()
assert "taskConfigurationStatus: BackgroundTaskConfigurationStatus = .notChecked" in pairing
assert "taskRegistrationStatus: BackgroundTaskRegistrationStatus = .notAttempted" in pairing
assert 'taskConfigurationStatus = BackgroundTaskIdentifier.configurationStatus(for: "pairing")' in pairing
assert "taskRegistrationStatus = wasRegistered ? .accepted : .rejected" not in pairing
assert "runNativePairing()" in pairing[pairing.index("func start(") : pairing.index("func cancel(")]
assert "BGTaskScheduler.shared" not in pairing

diagnostics = (ROOT / "RoamControl/Features/Settings/ConnectionHealthView.swift").read_text()
assert "Location task configuration:" in diagnostics
assert "Location task registration:" in diagnostics
assert "Pairing task configuration:" in diagnostics
assert "Pairing task registration:" in diagnostics
assert "Location data: Not included" in diagnostics

# 8. Immediate locale/RTL wiring and interface-bound reachability probe invariants.
app_entry = (ROOT / "RoamControl/App/RoamControlApp.swift").read_text()
assert r".environment(\.locale, appModel.resolvedLocale)" in app_entry
assert r".environment(\.layoutDirection, appModel.layoutDirection)" in app_entry

diag_coordinator = (ROOT / "RoamControl/Services/Tunnel/ConnectionDiagnosticsCoordinator.swift").read_text()
tunnel_mode = (ROOT / "RoamControl/Services/Tunnel/TunnelMode.swift").read_text()
assert "rc_probe_peer_tcp(" in tunnel_mode
assert "TunnelPeerProber.doubleCheckReachable(" in session
assert "TunnelPeerProber.doubleCheckReachable(" in diag_coordinator
assert "NWConnection" not in session
assert "NWConnection" not in diag_coordinator
assert "NWConnection" not in tunnel_mode

print("Release, scheduler independence, build-timestamp, and anti-telemetry invariants passed; no network requests made.")
