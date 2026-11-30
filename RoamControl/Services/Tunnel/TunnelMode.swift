import Foundation
import Network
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
enum TunnelPeerProber {
    static func probe(
        peerAddress: String = BuiltInTunnelAddressValidator.peerAddress,
        port: UInt16,
        timeoutMilliseconds: UInt32 = 1200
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
        timeoutMilliseconds: UInt32 = 1200,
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
}
