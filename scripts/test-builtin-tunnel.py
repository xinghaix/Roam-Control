#!/usr/bin/env python3
"""Offline unit tests for built-in PacketTunnel CIDR validation, IPv4 reflection,
tunnel mode selection/verification policy, stop policy, and proxy plugins."""

from pathlib import Path
import json
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

# 1. Verify ProxyPlugins (Plan A) files and syntax.
surge = (ROOT / "ProxyPlugins/Surge/RoamControl-Tunnel.sgmodule").read_text()
assert "tun-included-routes = %INSERT% 10.7.0.1/32" in surge
assert "10.7.0.1 = reflect" in surge
assert "ipv6-vif = disabled" in surge
assert "CORE_VERSION>=6010000" in surge

loon = (ROOT / "ProxyPlugins/Loon/RoamControl-Tunnel.lpx").read_text()
assert "include-tun = 10.7.0.1/32" in loon
assert "10.7.0.1 = reflect" in loon
assert "ipv6-vif = off" in loon
assert "loon_version=3.5.3(1007)" in loon

singbox = json.loads((ROOT / "ProxyPlugins/sing-box/roamcontrol-tun-inbound.json").read_text())
tun_inbounds = [item for item in singbox.get("inbounds", []) if item.get("type") == "tun"]
assert len(tun_inbounds) == 1
assert tun_inbounds[0]["loopback_address"] == ["10.7.0.1"]

# 2. Verify two-stage verification, stop policy, serverAddress non-IP guard, and mobile-data loop safety.
session_src = (ROOT / "RoamControl/Services/Tunnel/LocalDeviceSessionCoordinator.swift").read_text()
assert "case verifyingTunnel" in session_src
assert "TunnelPeerProber.doubleCheckReachable(" in session_src
assert "TunnelStopPolicy.shouldCloseBuiltInVPNAfterSession(" in session_src
assert "closeBuiltInVPNIfUsedBySession()" in session_src
assert "activeSessionUsesBuiltInVPN = chosenProvider.isBuiltIn" in session_src
assert "if self.phase == .verifyingTunnel || self.serviceProbeTask != nil" in session_src
assert "NWPathMonitor(requiredInterfaceType: .cellular)" in session_src
assert "BuiltInCellularStartupPolicy.decide(" in session_src
assert "startFreshBuiltInTunnelAfterCellularOff()" in session_src
assert "CellularFlowAccelerationPolicy.shouldStartFreshTunnelOnCellularDrop(" in session_src
assert "CellularFlowAccelerationPolicy.shouldAutoDismissTurnBackOn(" in session_src
assert "deliverCellularReadyFeedback()" in session_src
assert "func triggerCellularShortcut(" in session_src
assert "func handleCellularShortcutCallback(" in session_src

app_entry_src = (ROOT / "RoamControl/App/RoamControlApp.swift").read_text()
assert ".onOpenURL" in app_entry_src
assert "handleIncomingURL" in app_entry_src

pairing_src = (ROOT / "RoamControl/Services/Pairing/OnDevicePairingCoordinator.swift").read_text()
assert 'identifier.hasPrefix("com.roamcontrol.cellular.")' in pairing_src

signed_shortcut = ROOT / "RoamControl/Resources/Roam Cellular Toggle.shortcut"
assert signed_shortcut.is_file(), "Bundled Apple-signed cellular shortcut missing"
assert signed_shortcut.read_bytes().startswith(b"AEA1"), "Bundled shortcut must be Apple-signed (AEA1)"

# Verify bundled shortcut generator produces modern coerced Text conditionals with valid WFTextInputParameter
import importlib.util
shortcut_spec = importlib.util.spec_from_file_location("build_cellular_shortcut", ROOT / "scripts/build-cellular-shortcut.py")
shortcut_mod = importlib.util.module_from_spec(shortcut_spec)
shortcut_spec.loader.exec_module(shortcut_mod)
wf_plist = shortcut_mod.build_workflow_plist()
wf_actions = wf_plist["WFWorkflowActions"]
assert wf_actions[0]["WFWorkflowActionIdentifier"] == "is.workflow.actions.gettext"
if_actions = [
    a for a in wf_actions
    if a["WFWorkflowActionIdentifier"] == "is.workflow.actions.conditional"
    and a["WFWorkflowActionParameters"].get("WFControlFlowMode") == 0
]
assert len(if_actions) == 2
for expected_val, act in zip(("off", "on"), if_actions):
    conds = act["WFWorkflowActionParameters"]["WFConditions"]
    assert conds["WFSerializationType"] == "WFContentPredicateTableTemplate"
    tmpl = conds["Value"]["WFActionParameterFilterTemplates"][0]
    assert tmpl["WFCondition"] == 4
    assert tmpl["WFConditionalActionString"] == expected_val
    aggs = tmpl["WFInput"]["Variable"]["Value"]["Aggrandizements"]
    assert any(
        g.get("Type") == "WFCoercionVariableAggrandizement"
        and g.get("CoercionItemClass") == "WFStringContentItem"
        for g in aggs
    ), "Conditional input must explicitly coerce to WFStringContentItem"

# Also validate live with macOS WorkflowKit when available
if Path("/System/Library/PrivateFrameworks/WorkflowKit.framework").exists():
    import plistlib as _plistlib
    with tempfile.NamedTemporaryFile(suffix=".shortcut", delete=False) as tmp_wf:
        _plistlib.dump(wf_plist, tmp_wf, fmt=_plistlib.FMT_BINARY)
        tmp_wf_path = tmp_wf.name
    try:
        wk_check = f'''
import Foundation
_ = Bundle(path: "/System/Library/PrivateFrameworks/WorkflowKit.framework")?.load()
_ = Bundle(path: "/System/Library/PrivateFrameworks/ActionKit.framework")?.load()
_ = Bundle(path: "/System/Library/PrivateFrameworks/ContentKit.framework")?.load()
let data = try! Data(contentsOf: URL(fileURLWithPath: "{tmp_wf_path}"))
let plist = try! PropertyListSerialization.propertyList(from: data, format: nil) as! NSDictionary
let wfFileCls = NSClassFromString("WFWorkflowFile") as! NSObject.Type
let wfFileAlloc = wfFileCls.perform(NSSelectorFromString("alloc"))!.takeUnretainedValue() as! NSObject
typealias InitFileFn = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, Bool) -> AnyObject?
let initSel = NSSelectorFromString("initWithDictionary:name:performMigration:")
let initFn = unsafeBitCast(class_getMethodImplementation(wfFileCls, initSel)!, to: InitFileFn.self)
let wfFile = initFn(wfFileAlloc, initSel, plist, "Roam Cellular Toggle" as NSString, true) as! NSObject
var err: NSError?
typealias RecFn = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> AnyObject?
let recSel = NSSelectorFromString("recordRepresentationWithError:")
let recFn = unsafeBitCast(class_getMethodImplementation(wfFileCls, recSel)!, to: RecFn.self)
let record = recFn(wfFile, recSel, &err) as! NSObject
precondition(err == nil)
let wfCls = NSClassFromString("WFWorkflow") as! NSObject.Type
let wfAlloc = wfCls.perform(NSSelectorFromString("alloc"))!.takeUnretainedValue() as! NSObject
typealias InitWFFn = @convention(c) (AnyObject, Selector, AnyObject, AnyObject?, AnyObject?, AutoreleasingUnsafeMutablePointer<NSError?>) -> AnyObject?
let wfSel = NSSelectorFromString("initWithRecord:reference:storageProvider:error:")
let wfFn = unsafeBitCast(class_getMethodImplementation(wfCls, wfSel)!, to: InitWFFn.self)
let workflow = wfFn(wfAlloc, wfSel, record, nil, nil, &err) as! NSObject
precondition(err == nil)
let actions = workflow.perform(NSSelectorFromString("actions"))!.takeUnretainedValue() as! [NSObject]
var matchedStrings: [String] = []
for a in actions {{
    let id = a.perform(NSSelectorFromString("identifier"))!.takeUnretainedValue() as! String
    if id == "is.workflow.actions.conditional",
       let ser = a.perform(NSSelectorFromString("serializedParameters"))?.takeUnretainedValue() as? NSDictionary,
       (ser["WFControlFlowMode"] as? Int) == 0 {{
        let vis = (a.perform(NSSelectorFromString("visibleParametersForParameterSummary"))?.takeUnretainedValue() as? [NSObject] ?? []).map {{ String(describing: type(of: $0)) }}
        precondition(vis.contains("WFTextInputParameter"), "Conditional missing WFTextInputParameter: \\(vis)")
        if let s = ser["WFConditionalActionString"] as? String {{
            matchedStrings.append(s)
        }}
    }}
}}
precondition(matchedStrings == ["off", "on"], "Unexpected conditional match strings: \\(matchedStrings)")
'''
        subprocess.run(["swift", "-"], input=wk_check, text=True, check=True)
    finally:
        Path(tmp_wf_path).unlink(missing_ok=True)

provider_src_check = (ROOT / "RoamControlTunnel/PacketTunnelProvider.swift").read_text()
assert "excludedRoutes = [.default()]" not in provider_src_check
assert 'static let tunnelRemoteAddress = "192.0.2.1"' in provider_src_check
assert "NEPacketTunnelNetworkSettings(tunnelRemoteAddress: Self.peerAddress)" not in provider_src_check

manager_src_check = (ROOT / "RoamControl/Services/Tunnel/BuiltInTunnelManager.swift").read_text()
assert 'static let tunnelServerAddress = "Roam Control local device"' in manager_src_check
assert "static let configurationSchemaVersion = 2" in manager_src_check
assert "configuration.serverAddress = BuiltInTunnelAddressValidator.peerAddress" not in manager_src_check

diag_src = (ROOT / "RoamControl/Services/Tunnel/ConnectionDiagnosticsCoordinator.swift").read_text()
assert "func verifyProvider(" in diag_src
assert "TunnelPeerProber.doubleCheckReachable(port: port)" in diag_src
assert "if builtInTunnel.isConnected {" in diag_src
assert "isAwaitingCellularOffForCheck" in diag_src

# 3. Compile and execute CIDR, IPv4 reflection, TunnelSelectionStore, and TunnelStopPolicy tests.
provider_src = (ROOT / "RoamControlTunnel/PacketTunnelProvider.swift").read_text()
manager_src = (ROOT / "RoamControl/Services/Tunnel/BuiltInTunnelManager.swift").read_text()
tunnel_mode_src = (ROOT / "RoamControl/Services/Tunnel/TunnelMode.swift").read_text()

validator_src = manager_src[
    manager_src.index("enum BuiltInTunnelAddressValidator") : manager_src.index("@MainActor")
]
tunnel_mode_pure = tunnel_mode_src[
    tunnel_mode_src.index("enum TunnelProviderChoice") : tunnel_mode_src.index("/// Runs the interface-bound")
]
# Stub AppLocalization for offline Swift harness tests.
app_loc_stub = """
enum AppLocalization {
    static func string(_ key: String) -> String { key }
    static func format(_ key: String, _ args: CVarArg...) -> String { String(format: key, arguments: args) }
}
"""

def extract_func(source: str, marker: str) -> str:
    start = source.index(marker)
    opening = source.index("{", start)
    depth = 0
    for index in range(opening, len(source)):
        depth += (source[index] == "{") - (source[index] == "}")
        if depth == 0:
            return source[start : index + 1]
    raise AssertionError(f"Could not find {marker}")

reflect_fn = extract_func(provider_src, "    static func reflectIPv4Packet(")
parse_fn = extract_func(provider_src, "    static func parseLocalAddress(")

harness = f"""
import Foundation
import Observation

enum TunnelProviderHelpers {{
{reflect_fn}

{parse_fn}
}}

{validator_src}

{app_loc_stub}

{tunnel_mode_pure}

func ipv4HeaderChecksum(_ header: [UInt8]) -> UInt16 {{
    var sum: UInt32 = 0
    var i = 0
    while i + 1 < header.count {{
        let word = (UInt32(header[i]) << 8) | UInt32(header[i + 1])
        sum += word
        i += 2
    }}
    while (sum >> 16) != 0 {{
        sum = (sum & 0xFFFF) + (sum >> 16)
    }}
    return ~UInt16(sum & 0xFFFF)
}}

@main
struct BuiltInTunnelTests {{
    @MainActor
    static func main() {{
        // 1. Valid CIDR addresses
        let p30 = TunnelProviderHelpers.parseLocalAddress("10.7.0.2/30")
        precondition(p30?.address == "10.7.0.2" && p30?.subnetMask == "255.255.255.252")
        let p32 = TunnelProviderHelpers.parseLocalAddress("10.7.1.1/32")
        precondition(p32?.address == "10.7.1.1" && p32?.subnetMask == "255.255.255.255")
        let p31 = TunnelProviderHelpers.parseLocalAddress("10.7.0.3/31")
        precondition(p31?.address == "10.7.0.3" && p31?.subnetMask == "255.255.255.254")
        let p24 = TunnelProviderHelpers.parseLocalAddress(" 10.7.0.5/24 ")
        precondition(p24?.address == "10.7.0.5" && p24?.subnetMask == "255.255.255.0")

        // Validator consistency
        precondition(BuiltInTunnelAddressValidator.normalizedCIDR(" 10.7.0.2/30 ") == "10.7.0.2/30")
        precondition(BuiltInTunnelAddressValidator.normalizedCIDR("10.7.1.1/32") == "10.7.1.1/32")

        // Rejected addresses
        for invalid in [
            "10.7.0.1/32",
            "10.7.0.1/30",
            "10.7.0.0/30",
            "10.7.0.3/30",
            "127.0.0.1/8",
            "224.0.0.1/24",
            "0.0.0.1/24",
            "10.7.0.2",
            "10.7.0.2/0",
            "10.7.0.2/33",
            "10.7.0.256/30",
            "not-an-ip/30",
        ] {{
            precondition(TunnelProviderHelpers.parseLocalAddress(invalid) == nil, "Provider should reject \\(invalid)")
            precondition(BuiltInTunnelAddressValidator.parseLocalAddress(invalid) == nil, "Validator should reject \\(invalid)")
        }}

        // 2. IPv4 packet reflection & checksum invariance
        var header: [UInt8] = [
            0x45, 0x00, 0x00, 0x18,
            0x12, 0x34, 0x40, 0x00,
            0x40, 0x06, 0x00, 0x00,
            10, 7, 0, 2,
            10, 7, 0, 1,
        ]
        let csum = ipv4HeaderChecksum(header)
        header[10] = UInt8((csum >> 8) & 0xFF)
        header[11] = UInt8(csum & 0xFF)
        precondition(ipv4HeaderChecksum(header) == 0)

        let payload: [UInt8] = [0xDE, 0xAD, 0xBE, 0xEF]
        let packet = Data(header + payload)
        guard let reflected = TunnelProviderHelpers.reflectIPv4Packet(packet) else {{
            preconditionFailure("Valid IPv4 packet must reflect")
        }}
        precondition(Array(reflected[12..<16]) == [10, 7, 0, 1])
        precondition(Array(reflected[16..<20]) == [10, 7, 0, 2])
        precondition(Array(reflected[20..<24]) == payload)
        precondition(ipv4HeaderChecksum(Array(reflected[0..<20])) == 0)
        precondition(TunnelProviderHelpers.reflectIPv4Packet(reflected) == packet)

        precondition(TunnelProviderHelpers.reflectIPv4Packet(Data([0x45, 0x00])) == nil)
        var ipv6Packet = Data(repeating: 0, count: 40)
        ipv6Packet[0] = 0x60
        precondition(TunnelProviderHelpers.reflectIPv4Packet(ipv6Packet) == nil)
        var badIHL = packet
        badIHL[0] = 0x4F
        precondition(TunnelProviderHelpers.reflectIPv4Packet(badIHL) == nil)

        // 3. Stop policy: close ONLY built-in VPN; NEVER close third-party VPN
        precondition(TunnelStopPolicy.shouldCloseBuiltInVPNAfterSession(sessionUsedBuiltInVPN: true) == true)
        precondition(TunnelStopPolicy.shouldCloseBuiltInVPNAfterSession(sessionUsedBuiltInVPN: false) == false)

        // 3b. Cellular startup ordering policy: connect built-in VPN FIRST while cellular is active
        // (iOS nesessionmanager stalls cold-starts when completely offline), then reuse it offline
        precondition(
            BuiltInCellularStartupPolicy.decide(
                isWiFiSatisfied: true,
                isCellularSatisfied: true,
                tunnelStartedWhileCellularActive: false,
                tunnelCurrentlyConnected: false
            ) == .startTunnelImmediately
        )
        precondition(
            BuiltInCellularStartupPolicy.decide(
                isWiFiSatisfied: false,
                isCellularSatisfied: true,
                tunnelStartedWhileCellularActive: false,
                tunnelCurrentlyConnected: false
            ) == .connectTunnelBeforeCellularOff
        )
        precondition(
            BuiltInCellularStartupPolicy.decide(
                isWiFiSatisfied: false,
                isCellularSatisfied: true,
                tunnelStartedWhileCellularActive: true,
                tunnelCurrentlyConnected: true
            ) == .promptCellularOffReusingConnectedTunnel
        )
        precondition(
            BuiltInCellularStartupPolicy.decide(
                isWiFiSatisfied: false,
                isCellularSatisfied: false,
                tunnelStartedWhileCellularActive: true,
                tunnelCurrentlyConnected: true
            ) == .startTunnelImmediately
        )
        precondition(
            BuiltInCellularStartupPolicy.decide(
                isWiFiSatisfied: false,
                isCellularSatisfied: false,
                tunnelStartedWhileCellularActive: false,
                tunnelCurrentlyConnected: false
            ) == .startTunnelImmediately
        )

        // 3c. NetworkOperatingScenario classification for Wi-Fi Only, Offline, Cellular Only, Wi-Fi + Cellular
        precondition(
            NetworkOperatingScenario.classify(
                wifiKnown: false, isWiFiSatisfied: false,
                cellularKnown: false, isCellularSatisfied: false
            ) == .checking
        )
        precondition(
            NetworkOperatingScenario.classify(
                wifiKnown: true, isWiFiSatisfied: true,
                cellularKnown: true, isCellularSatisfied: false
            ) == .wifiOnly
        )
        precondition(
            NetworkOperatingScenario.classify(
                wifiKnown: true, isWiFiSatisfied: true,
                cellularKnown: true, isCellularSatisfied: true
            ) == .wifiAndCellular
        )
        precondition(
            NetworkOperatingScenario.classify(
                wifiKnown: true, isWiFiSatisfied: false,
                cellularKnown: true, isCellularSatisfied: true
            ) == .cellularOnly
        )
        precondition(
            NetworkOperatingScenario.classify(
                wifiKnown: true, isWiFiSatisfied: false,
                cellularKnown: true, isCellularSatisfied: false
            ) == .offlineNoNetwork
        )
        precondition(NetworkOperatingScenario.wifiOnly.localizedHomeBannerTitle != nil)
        precondition(NetworkOperatingScenario.offlineNoNetwork.localizedHomeBannerTitle != nil)
        precondition(NetworkOperatingScenario.wifiAndCellular.localizedHomeBannerTitle == nil)
        precondition(NetworkOperatingScenario.offlineNoNetwork.isOffline == true)
        precondition(NetworkOperatingScenario.wifiOnly.isOffline == false)

        // 4. TunnelSelectionStore: built-in priority default, solidification, verification & persistence
        let suite = "com.roamcontrol.tunneltest.\\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer {{ defaults.removePersistentDomain(forName: suite) }}

        let store = TunnelSelectionStore(preferences: defaults)
        precondition(store.selectedProvider == .builtIn, "Default must prioritize built-in VPN")
        precondition(store.verificationState == .unverified)

        store.markVerified(.builtIn, at: Date(timeIntervalSince1970: 1_800_000_000))
        precondition(store.isVerified(for: .builtIn))

        // Switching to a third-party VPN solidifies it and clears previous verification
        store.solidifySelection(.surge)
        precondition(store.selectedProvider == .surge)
        precondition(!store.isVerified(for: .surge))
        precondition(store.verificationState == .unverified)

        store.markFailed(.surge, reason: "10.7.0.1 reflection failed")
        if case .failed(let provider, _) = store.verificationState {{
            precondition(provider == .surge)
        }} else {{
            preconditionFailure("Expected failed state for Surge")
        }}

        store.markVerified(.surge, at: Date(timeIntervalSince1970: 1_800_000_100))
        precondition(store.isVerified(for: .surge))

        // Reloading from UserDefaults restores solidified selection and verified state
        let reloaded = TunnelSelectionStore(preferences: defaults)
        precondition(reloaded.selectedProvider == .surge)
        precondition(reloaded.isVerified(for: .surge))

        // Reset restores priority built-in default
        reloaded.reset()
        precondition(reloaded.selectedProvider == .builtIn)
        precondition(reloaded.verificationState == .unverified)

        // Third-party URL schemes verified (and never localdevvpn)
        precondition(TunnelProviderChoice.builtIn.startURL == nil)
        precondition(TunnelProviderChoice.surge.startURL?.absoluteString == "surge:///start")
        precondition(TunnelProviderChoice.loon.startURL?.absoluteString == "loon://on")
        precondition(TunnelProviderChoice.shadowrocket.startURL?.absoluteString == "shadowrocket://connect")
        precondition(TunnelProviderChoice.singBox.startURL?.absoluteString == "sing-box://")
        precondition(TunnelProviderChoice.otherExternal.startURL == nil)

        print("Built-in tunnel CIDR, IPv4 reflection, mode solidification, two-stage policy, stop policy, and ProxyPlugins checks passed")
    }}
}}
"""

with tempfile.TemporaryDirectory() as temp:
    src = Path(temp) / "main.swift"
    src.write_text(harness)
    binary = Path(temp) / "check"
    subprocess.run(
        [
            "xcrun", "swiftc", "-parse-as-library",
            "-module-cache-path", str(Path(temp) / "cache"),
            str(src), "-o", str(binary),
        ],
        check=True,
    )
    subprocess.run([str(binary)], check=True)
