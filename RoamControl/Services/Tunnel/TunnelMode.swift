import Foundation
import Observation
import RoamPairingFFI

/// Persisted VPN tunnel provider choice.
/// Defaults to `.builtIn` so Roam Control prioritizes its own PacketTunnelProvider VPN,
/// while allowing users to explicitly select and verify a compatible third-party proxy VPN.
enum TunnelProviderChoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case builtIn
    case surge
    case loon
    case shadowrocket
    case singBox
    case otherExternal

    var id: Self { self }

    var isBuiltIn: Bool {
        self == .builtIn
    }

    var title: String {
        switch self {
        case .builtIn: "Built-in VPN (Priority Default)"
        case .surge: "Surge (5.23+)"
        case .loon: "Loon (3.5.3+)"
        case .shadowrocket: "Shadowrocket"
        case .singBox: "sing-box (1.11+)"
        case .otherExternal: "Other Compatible VPN"
        }
    }

    var shortTitle: String {
        switch self {
        case .builtIn: "Built-in VPN"
        case .surge: "Surge"
        case .loon: "Loon"
        case .shadowrocket: "Shadowrocket"
        case .singBox: "sing-box"
        case .otherExternal: "Third-party VPN"
        }
    }

    /// URL scheme that opens the third-party app and requests tunnel activation when supported.
    var startURL: URL? {
        switch self {
        case .builtIn, .otherExternal: nil
        case .surge: URL(string: "surge:///start")
        case .loon: URL(string: "loon://on")
        case .shadowrocket: URL(string: "shadowrocket://connect")
        case .singBox: URL(string: "sing-box://")
        }
    }

    /// URL scheme used only to check installation status or open the app without toggling VPN.
    var appURL: URL? {
        switch self {
        case .builtIn, .otherExternal: nil
        case .surge: URL(string: "surge://")
        case .loon: URL(string: "loon://")
        case .shadowrocket: URL(string: "shadowrocket://")
        case .singBox: URL(string: "sing-box://")
        }
    }

    var configurationGuidance: String {
        switch self {
        case .builtIn:
            "Automatically starts when location simulation begins (disconnecting other Device VPNs) and automatically disconnects when simulation stops."
        case .surge:
            "Requires Surge iOS 5.23.0+ with ProxyPlugins/Surge/RoamControl-Tunnel.sgmodule enabled (10.7.0.1 = reflect). Roam Control will not close Surge when stopping simulation."
        case .loon:
            "Requires Loon 3.5.3 (Build 1007)+ with ProxyPlugins/Loon/RoamControl-Tunnel.lpx enabled (10.7.0.1 = reflect). Roam Control will not close Loon when stopping simulation."
        case .shadowrocket:
            "Requires Shadowrocket with Settings › Other › Include Routes 10.7.0.1/32 enabled. Roam Control will not close Shadowrocket when stopping simulation."
        case .singBox:
            "Requires sing-box 1.11+ with loopback_address: [\"10.7.0.1\"] in its TUN inbound. Roam Control will not close sing-box when stopping simulation."
        case .otherExternal:
            "Any third-party VPN/proxy that reflects 10.7.0.1/32 back to this iPhone. Start it manually before simulating; Roam Control will never disconnect it when stopping."
        }
    }
}

/// Pure policy governing VPN teardown after location simulation ends.
enum TunnelStopPolicy {
    /// Closes Roam Control's own built-in VPN ONLY when the session actually used
    /// the built-in VPN. Third-party VPNs are never closed or toggled off.
    static func shouldCloseBuiltInVPNAfterSession(sessionUsedBuiltInVPN: Bool) -> Bool {
        sessionUsedBuiltInVPN
    }
}

/// Pure policy governing built-in VPN startup ordering relative to Wi-Fi and cellular data.
/// iOS `nesessionmanager` refuses to cold-start a disconnected `NEPacketTunnelProvider` when
/// the device has zero active physical interfaces (both Wi-Fi disconnected and Cellular off),
/// stalling in "waiting for network" until timeout.
/// Therefore, on cellular-only networks (no Wi-Fi), Roam Control MUST start and connect its
/// built-in local VPN FIRST while 4G/5G is still active, then keep that connected tunnel alive
/// while Mobile Data is briefly switched off for `_remotepairing._tcp.` + `10.7.0.1` handshake.
enum BuiltInCellularStartupDecision: Equatable, Sendable {
    case startTunnelImmediately
    case connectTunnelBeforeCellularOff
    case promptCellularOffReusingConnectedTunnel
}

enum BuiltInCellularStartupPolicy {
    static func decide(
        isWiFiSatisfied: Bool,
        isCellularSatisfied: Bool,
        tunnelStartedWhileCellularActive: Bool,
        tunnelCurrentlyConnected: Bool
    ) -> BuiltInCellularStartupDecision {
        _ = tunnelStartedWhileCellularActive
        if isWiFiSatisfied {
            return .startTunnelImmediately
        }
        if isCellularSatisfied {
            return tunnelCurrentlyConnected
                ? .promptCellularOffReusingConnectedTunnel
                : .connectTunnelBeforeCellularOff
        }
        return .startTunnelImmediately
    }
}

/// Live network environment classification used for contextual guidance and
/// friendly recommendations across Home, Settings, Connection Health, and startup flows.
enum NetworkOperatingScenario: String, Equatable, Sendable {
    case wifiOnly
    case wifiAndCellular
    case cellularOnly
    case offlineNoNetwork
    case checking

    static func classify(
        wifiKnown: Bool,
        isWiFiSatisfied: Bool,
        cellularKnown: Bool,
        isCellularSatisfied: Bool
    ) -> NetworkOperatingScenario {
        guard wifiKnown || cellularKnown else { return .checking }
        let hasWiFi = wifiKnown && isWiFiSatisfied
        let hasCellular = cellularKnown && isCellularSatisfied
        switch (hasWiFi, hasCellular) {
        case (true, false): return .wifiOnly
        case (true, true): return .wifiAndCellular
        case (false, true): return .cellularOnly
        case (false, false): return .offlineNoNetwork
        }
    }

    var isOffline: Bool {
        self == .offlineNoNetwork
    }

    var symbolName: String {
        switch self {
        case .wifiOnly: "wifi"
        case .wifiAndCellular: "wifi"
        case .cellularOnly: "antenna.radiowaves.left.and.right"
        case .offlineNoNetwork: "wifi.slash"
        case .checking: "network"
        }
    }

    var localizedTitle: String {
        switch self {
        case .wifiOnly:
            AppLocalization.string("Wi-Fi Only")
        case .wifiAndCellular:
            AppLocalization.string("Wi-Fi & Cellular")
        case .cellularOnly:
            AppLocalization.string("Cellular Only")
        case .offlineNoNetwork:
            AppLocalization.string("Offline Mode")
        case .checking:
            AppLocalization.string("Checking Network")
        }
    }

    var localizedSummary: String {
        switch self {
        case .wifiOnly:
            AppLocalization.string("No cellular data active. Built-in VPN, search, and route planning all work smoothly over Wi-Fi.")
        case .wifiAndCellular:
            AppLocalization.string("Wi-Fi is connected. Built-in VPN and all map features work normally.")
        case .cellularOnly:
            AppLocalization.string("No Wi-Fi connected. Built-in VPN needs mobile data briefly turned off at startup, then restored.")
        case .offlineNoNetwork:
            AppLocalization.string("No Wi-Fi or cellular data. Core location simulation still works locally on this iPhone.")
        case .checking:
            AppLocalization.string("Checking current Wi-Fi and cellular status.")
        }
    }

    var localizedSuggestion: String {
        switch self {
        case .wifiOnly:
            AppLocalization.string("Optimal setup — start location simulation directly without changing cellular settings.")
        case .wifiAndCellular:
            AppLocalization.string("Start location simulation directly; no mobile-data toggle is needed.")
        case .cellularOnly:
            AppLocalization.string("Connect to Wi-Fi when available for instant startup, or follow the brief mobile-data toggle prompt.")
        case .offlineNoNetwork:
            AppLocalization.string("Keep the Wi-Fi switch on (no router needed). Use coordinates, Favourites, GPX, manual routes, or joystick; place search and automatic road routing need internet.")
        case .checking:
            AppLocalization.string("Wait a moment while Roam Control reads the current network state.")
        }
    }

    /// Compact banner headline for HomeView (shown for Wi-Fi Only and Offline Mode).
    var localizedHomeBannerTitle: String? {
        switch self {
        case .wifiOnly:
            AppLocalization.string("Wi-Fi Only · Ready for Direct Simulation")
        case .offlineNoNetwork:
            AppLocalization.string("Offline Mode · Local Simulation Available")
        case .wifiAndCellular, .cellularOnly, .checking:
            nil
        }
    }

    /// Compact actionable advice paired with `localizedHomeBannerTitle`.
    var localizedHomeBannerDetail: String? {
        switch self {
        case .wifiOnly:
            AppLocalization.string("No cellular needed — start simulation directly with full map search and routing.")
        case .offlineNoNetwork:
            AppLocalization.string("Keep Wi-Fi switch on (no router needed). Use coordinates, Favourites, GPX, manual routes, or joystick.")
        case .wifiAndCellular, .cellularOnly, .checking:
            nil
        }
    }
}

enum TunnelVerificationState: Equatable, Sendable {
    case unverified
    case verifying(String)
    case verified(provider: TunnelProviderChoice, verifiedAt: Date)
    case failed(provider: TunnelProviderChoice, reason: String)

    var isVerified: Bool {
        if case .verified = self { return true }
        return false
    }

    var isVerifying: Bool {
        if case .verifying = self { return true }
        return false
    }

    var statusLabel: String {
        switch self {
        case .unverified: "Not verified"
        case .verifying: "Verifying…"
        case .verified: "Verified"
        case .failed: "Verification failed"
        }
    }
}

@MainActor
@Observable
final class TunnelSelectionStore {
    static let shared = TunnelSelectionStore()

    private static let selectedProviderKey = "tunnelSelectedProvider"
    private static let verifiedProviderKey = "tunnelVerifiedProvider"
    private static let verifiedTimestampKey = "tunnelVerifiedTimestamp"

    private let preferences: UserDefaults

    /// Currently persisted (solidified) VPN tunnel provider. Defaults to `.builtIn`.
    private(set) var selectedProvider: TunnelProviderChoice
    /// Verification status for `selectedProvider`.
    private(set) var verificationState: TunnelVerificationState

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let savedProvider = preferences.string(forKey: Self.selectedProviderKey)
            .flatMap(TunnelProviderChoice.init(rawValue:)) ?? .builtIn
        self.selectedProvider = savedProvider

        let verifiedProvider = preferences.string(forKey: Self.verifiedProviderKey)
            .flatMap(TunnelProviderChoice.init(rawValue:))
        let verifiedTimestamp = preferences.double(forKey: Self.verifiedTimestampKey)
        if verifiedProvider == savedProvider, verifiedTimestamp > 0 {
            self.verificationState = .verified(
                provider: savedProvider,
                verifiedAt: Date(timeIntervalSince1970: verifiedTimestamp)
            )
        } else {
            self.verificationState = .unverified
        }
    }

    /// Solidifies (persists) a provider choice and resets its verification state until
    /// post-selection verification succeeds.
    func solidifySelection(_ provider: TunnelProviderChoice) {
        let changed = (selectedProvider != provider)
        selectedProvider = provider
        preferences.set(provider.rawValue, forKey: Self.selectedProviderKey)
        if changed || !isVerified(for: provider) {
            clearPersistedVerification()
            verificationState = .unverified
        }
    }

    func markVerifying(_ detail: String) {
        verificationState = .verifying(detail)
    }

    func markVerified(_ provider: TunnelProviderChoice, at date: Date = .now) {
        guard selectedProvider == provider else { return }
        preferences.set(provider.rawValue, forKey: Self.verifiedProviderKey)
        preferences.set(date.timeIntervalSince1970, forKey: Self.verifiedTimestampKey)
        verificationState = .verified(provider: provider, verifiedAt: date)
    }

    func markFailed(_ provider: TunnelProviderChoice, reason: String) {
        guard selectedProvider == provider else { return }
        clearPersistedVerification()
        verificationState = .failed(provider: provider, reason: reason)
    }

    func invalidateVerification() {
        clearPersistedVerification()
        verificationState = .unverified
    }

    func isVerified(for provider: TunnelProviderChoice) -> Bool {
        if case .verified(let verifiedProvider, _) = verificationState {
            return verifiedProvider == provider
        }
        return false
    }

    func reset() {
        selectedProvider = .builtIn
        verificationState = .unverified
        preferences.removeObject(forKey: Self.selectedProviderKey)
        clearPersistedVerification()
    }

    private func clearPersistedVerification() {
        preferences.removeObject(forKey: Self.verifiedProviderKey)
        preferences.removeObject(forKey: Self.verifiedTimestampKey)
    }
}

/// Runs the interface-bound TCP peer probe in RoamPairingFFI on a background thread.
/// Uses the exact same `utun` socket-binding logic as active location sessions.
enum PeerPairingCheckResult: Equatable, Sendable {
    case verified
    case unreachableOrTransient
    case pairingRejected
    case invalidLocalRecord
}

enum TunnelPeerProber {
    static func probe(
        peerAddress: String = BuiltInTunnelAddressValidator.peerAddress,
        port: UInt16,
        timeoutMilliseconds: UInt32 = 2000
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let reachable = peerAddress.withCString { addressPointer in
                    rc_probe_peer_tcp(addressPointer, port, timeoutMilliseconds) == 1
                }
                continuation.resume(returning: reachable)
            }
        }
    }

    /// Secondary confirmation probe: performs an initial interface-bound TCP check
    /// followed by a brief confirmation probe to prove the tunnel stays stable and
    /// is genuinely reflecting 10.7.0.1 back to this iPhone's remotepairing service.
    static func doubleCheckReachable(
        peerAddress: String = BuiltInTunnelAddressValidator.peerAddress,
        port: UInt16,
        timeoutMilliseconds: UInt32 = 2000,
        confirmDelayMilliseconds: UInt64 = 180
    ) async -> Bool {
        let first = await probe(
            peerAddress: peerAddress,
            port: port,
            timeoutMilliseconds: timeoutMilliseconds
        )
        guard first else { return false }
        try? await Task.sleep(for: .milliseconds(confirmDelayMilliseconds))
        guard !Task.isCancelled else { return false }
        return await probe(
            peerAddress: peerAddress,
            port: port,
            timeoutMilliseconds: timeoutMilliseconds
        )
    }

    /// Non-destructively verifies that the iPhone accepts the saved pairing record over
    /// the active tunnel interface (`attempt_pair_verify` + `validate_pairing`) without
    /// opening RSD/DVT or modifying simulated location state.
    static func verifyPairing(
        pairingRecord: Data,
        peerAddress: String = BuiltInTunnelAddressValidator.peerAddress,
        port: UInt16,
        serviceIdentifier: String,
        authTag: String,
        timeoutMilliseconds: UInt32 = 5_000
    ) async -> PeerPairingCheckResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let code: Int32 = pairingRecord.withUnsafeBytes { recordBytes in
                    guard let recordBaseAddress = recordBytes.bindMemory(to: UInt8.self).baseAddress else {
                        return 3
                    }
                    return peerAddress.withCString { addressPointer in
                        serviceIdentifier.withCString { identifierPointer in
                            authTag.withCString { authTagPointer in
                                rc_verify_peer_pairing(
                                    recordBaseAddress,
                                    pairingRecord.count,
                                    addressPointer,
                                    port,
                                    identifierPointer,
                                    authTagPointer,
                                    timeoutMilliseconds
                                )
                            }
                        }
                    }
                }

                let outcome: PeerPairingCheckResult = switch code {
                case 0: .verified
                case 2: .pairingRejected
                case 3: .invalidLocalRecord
                default: .unreachableOrTransient
                }
                continuation.resume(returning: outcome)
            }
        }
    }
}

extension TunnelProviderChoice {
    var localizedTitle: String {
        switch self {
        case .builtIn:
            AppLocalization.string("Built-in VPN (Priority Default)")
        case .otherExternal:
            AppLocalization.string("Other Compatible VPN")
        case .surge, .loon, .shadowrocket, .singBox:
            BiDiIsolation.isolateLTR(title)
        }
    }

    var localizedShortTitle: String {
        switch self {
        case .builtIn:
            AppLocalization.string("Built-in VPN")
        case .otherExternal:
            AppLocalization.string("Third-party VPN")
        case .surge, .loon, .shadowrocket, .singBox:
            BiDiIsolation.isolateLTR(shortTitle)
        }
    }

    var localizedConfigurationGuidance: String {
        switch self {
        case .builtIn:
            AppLocalization.string(
                "Automatically starts when location simulation begins (disconnecting other Device VPNs) and automatically disconnects when simulation stops."
            )
        case .surge:
            AppLocalization.format(
                "Requires Surge iOS 5.23.0+ with %@ enabled (%@). Roam Control will not close Surge when stopping simulation.",
                BiDiIsolation.isolateLTR("ProxyPlugins/Surge/RoamControl-Tunnel.sgmodule"),
                BiDiIsolation.isolateLTR("10.7.0.1 = reflect")
            )
        case .loon:
            AppLocalization.format(
                "Requires Loon 3.5.3 (Build 1007)+ with %@ enabled (%@). Roam Control will not close Loon when stopping simulation.",
                BiDiIsolation.isolateLTR("ProxyPlugins/Loon/RoamControl-Tunnel.lpx"),
                BiDiIsolation.isolateLTR("10.7.0.1 = reflect")
            )
        case .shadowrocket:
            AppLocalization.format(
                "Requires Shadowrocket with Settings › Other › Include Routes %@ enabled. Roam Control will not close Shadowrocket when stopping simulation.",
                BiDiIsolation.isolateLTR("10.7.0.1/32")
            )
        case .singBox:
            AppLocalization.format(
                "Requires sing-box 1.11+ with %@ in its TUN inbound. Roam Control will not close sing-box when stopping simulation.",
                BiDiIsolation.isolateLTR("loopback_address: [\"10.7.0.1\"]")
            )
        case .otherExternal:
            AppLocalization.format(
                "Any third-party VPN/proxy that reflects %@ back to this iPhone. Start it manually before simulating; Roam Control will never disconnect it when stopping.",
                BiDiIsolation.isolateLTR("10.7.0.1/32")
            )
        }
    }
}

extension TunnelVerificationState {
    var localizedStatusLabel: String {
        switch self {
        case .unverified:
            AppLocalization.string("Not verified")
        case .verifying:
            AppLocalization.string("Verifying…")
        case .verified:
            AppLocalization.string("Verified")
        case .failed:
            AppLocalization.string("Verification failed")
        }
    }
}

/// Localizes canonical English session/tunnel error messages (including dynamic
/// provider-scoped messages) while keeping canonical English inside coordinators
/// for `FailureStage.classify(_:fallback:)` and diagnostics invariants.
enum TunnelMessageLocalizer {
    private static let notInstalledSuffix =
        " is not installed. Install it or switch to Built-in VPN in Settings."
    private static let outdatedAnnouncementPrefix =
        "Roam Control found an outdated device announcement. Restart "
    private static let outdatedAnnouncementSuffix = ", then try again."
    private static let verifyReflectionPrefix =
        "Roam Control could not verify 10.7.0.1 reflection through "
    private static let verifyReflectionSuffix =
        ". Confirm it is connected with the reflection module enabled, or switch to Built-in VPN."
    private static let secondaryVerificationPrefix =
        "Secondary 10.7.0.1 tunnel verification did not pass through "
    private static let secondaryVerificationSuffix = "."

    static func localize(_ message: String) -> String {
        if message.hasSuffix(notInstalledSuffix) {
            let rawProvider = String(message.dropLast(notInstalledSuffix.count))
            return AppLocalization.format(
                "%@ is not installed. Install it or switch to Built-in VPN in Settings.",
                localizedProviderName(rawProvider)
            )
        }

        if message.hasPrefix(outdatedAnnouncementPrefix),
           message.hasSuffix(outdatedAnnouncementSuffix),
           message != "Roam Control found an outdated device announcement. Restart the built-in VPN tunnel, then try again."
        {
            let rawProvider = String(
                message
                    .dropFirst(outdatedAnnouncementPrefix.count)
                    .dropLast(outdatedAnnouncementSuffix.count)
            )
            return AppLocalization.format(
                "Roam Control found an outdated device announcement. Restart %@, then try again.",
                localizedProviderName(rawProvider)
            )
        }

        if message.hasPrefix(verifyReflectionPrefix),
           message.hasSuffix(verifyReflectionSuffix)
        {
            let rawProvider = String(
                message
                    .dropFirst(verifyReflectionPrefix.count)
                    .dropLast(verifyReflectionSuffix.count)
            )
            return AppLocalization.format(
                "Roam Control could not verify %@ reflection through %@. Confirm it is connected with the reflection module enabled, or switch to Built-in VPN.",
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
                localizedProviderName(rawProvider)
            )
        }

        if message.hasPrefix(secondaryVerificationPrefix),
           message.hasSuffix(secondaryVerificationSuffix)
        {
            let rawProvider = String(
                message
                    .dropFirst(secondaryVerificationPrefix.count)
                    .dropLast(secondaryVerificationSuffix.count)
            )
            return AppLocalization.format(
                "Secondary %@ tunnel verification did not pass through %@.",
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
                localizedProviderName(rawProvider)
            )
        }

        return AppLocalization.string(message)
    }

    private static func localizedProviderName(_ rawShortTitle: String) -> String {
        if let provider = TunnelProviderChoice.allCases.first(where: { $0.shortTitle == rawShortTitle }) {
            return provider.localizedShortTitle
        }
        return BiDiIsolation.isolateLTR(rawShortTitle)
    }
}
