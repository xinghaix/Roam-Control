import Foundation
import NetworkExtension
import Observation

enum BuiltInTunnelAddressValidator {
    static let defaultLocalAddress = "10.7.0.2/30"
    static let peerAddress = "10.7.0.1"
    static let peerAddressCIDR = "10.7.0.1/32"

    static func parseLocalAddress(_ rawValue: String) -> (address: String, subnetMask: String)? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let prefix = Int(parts[1]), (1...32).contains(prefix) else {
            return nil
        }

        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        let numbers = octets.compactMap { Int($0) }
        guard
            numbers.count == 4,
            numbers.allSatisfy({ (0...255).contains($0) }),
            (1...223).contains(numbers[0]),
            numbers[0] != 127,
            numbers != [10, 7, 0, 1]
        else { return nil }

        let addressValue = numbers.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let maskValue: UInt32 = prefix == 32 ? UInt32.max : (UInt32.max << (32 - prefix))
        if prefix < 31 {
            let hostBits = addressValue & ~maskValue
            if hostBits == 0 || hostBits == ~maskValue {
                return nil
            }
        }

        let normalizedIP = numbers.map(String.init).joined(separator: ".")
        let subnetMask = [24, 16, 8, 0]
            .map { String((maskValue >> $0) & 0xFF) }
            .joined(separator: ".")
        return (normalizedIP, subnetMask)
    }

    static func normalizedCIDR(_ rawValue: String) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let parsed = parseLocalAddress(trimmed),
            let prefix = trimmed.split(separator: "/", omittingEmptySubsequences: false).last
        else { return nil }
        return "\(parsed.address)/\(prefix)"
    }
}

@MainActor
@Observable
final class BuiltInTunnelManager {
    static let shared = BuiltInTunnelManager()

    private static let localAddressKey = "builtInTunnelLocalAddress"
    private static let tunnelDisplayName = "Roam Control Tunnel"
    /// Must NOT be the peer IP ("10.7.0.1"): iOS NetworkExtension treats an IP literal in
    /// `NETunnelProviderProtocol.serverAddress` as the external VPN gateway and routes it
    /// outside the tunnel, which breaks 10.7.0.1 local reflection.
    static let tunnelServerAddress = "Roam Control local device"
    static let configurationSchemaVersion = 2

    private let preferences: UserDefaults
    private var manager: NETunnelProviderManager?
    private var currentStartID: UUID?
    @ObservationIgnored
    nonisolated(unsafe) private var statusObserver: NSObjectProtocol?

    private(set) var status: NEVPNStatus = .invalid
    private(set) var isConfigured = false
    private(set) var isConfigurationEnabled = false
    private(set) var isOperating = false
    private(set) var lastError: String?
    private(set) var lastErrorDetail: String?
    private(set) var localAddress: String
    private(set) var startedForSession = false
    private(set) var keepRunningAfterSession = false

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let saved = preferences.string(forKey: Self.localAddressKey)
        if let saved, let normalized = BuiltInTunnelAddressValidator.normalizedCIDR(saved) {
            self.localAddress = normalized
        } else {
            self.localAddress = BuiltInTunnelAddressValidator.defaultLocalAddress
        }

        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let connection = notification.object as? NEVPNConnection else { return }
            let newStatus = connection.status
            Task { @MainActor [weak self] in
                guard let self, self.manager?.connection === connection else { return }
                self.status = newStatus
                if newStatus == .disconnected || newStatus == .invalid {
                    self.startedForSession = false
                    self.keepRunningAfterSession = false
                }
            }
        }

        Task { @MainActor [weak self] in
            await self?.refresh()
        }
    }

    deinit {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
    }

    var providerBundleIdentifier: String {
        (Bundle.main.bundleIdentifier ?? "com.sean.roamcontrol") + ".tunnel"
    }

    var isConnected: Bool {
        status == .connected
    }

    var isTransitioning: Bool {
        status == .connecting || status == .reasserting || status == .disconnecting || isOperating
    }

    var statusTitle: String {
        switch status {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reasserting: "Reconnecting"
        case .disconnecting: "Disconnecting"
        case .disconnected: "Disconnected"
        case .invalid: isConfigured ? "Disabled" : "Not configured"
        @unknown default: "Unknown"
        }
    }

    var localizedStatusTitle: String {
        AppLocalization.string(statusTitle)
    }

    @discardableResult
    func setLocalAddress(_ candidate: String) -> Bool {
        guard let normalized = BuiltInTunnelAddressValidator.normalizedCIDR(candidate) else {
            return false
        }
        localAddress = normalized
        preferences.set(normalized, forKey: Self.localAddressKey)
        return true
    }

    func resetLocalAddress() {
        localAddress = BuiltInTunnelAddressValidator.defaultLocalAddress
        preferences.removeObject(forKey: Self.localAddressKey)
    }

    func refresh() async {
#if targetEnvironment(simulator)
        manager = nil
        isConfigured = false
        isConfigurationEnabled = false
        status = .invalid
#else
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            let matching = managers.first { candidate in
                (candidate.protocolConfiguration as? NETunnelProviderProtocol)?
                    .providerBundleIdentifier == providerBundleIdentifier
            } ?? managers.first { $0.localizedDescription == Self.tunnelDisplayName }

            manager = matching
            isConfigured = matching != nil
            isConfigurationEnabled = matching?.isEnabled ?? false
            status = matching?.connection.status ?? .invalid
            if status != .connected && status != .connecting && status != .reasserting {
                startedForSession = false
                keepRunningAfterSession = false
            }
        } catch {
            report(error, stage: "load")
        }
#endif
    }

    /// Starts the built-in Packet Tunnel if not already connected.
    /// Starting this Device VPN cleanly takes over the iOS VPN slot (disconnecting
    /// any other active Device VPN) so Roam Control can reach 10.7.0.1 locally.
    func ensureConnectedForSession() async -> Bool {
#if targetEnvironment(simulator)
        lastError = "A physical iPhone is required to start the built-in VPN tunnel."
        lastErrorDetail = "simulator: NetworkExtension packet tunnel unavailable"
        return false
#else
        let startID = UUID()
        currentStartID = startID
        isOperating = true
        lastError = nil
        lastErrorDetail = nil
        defer {
            if currentStartID == startID {
                isOperating = false
            }
        }

        await refresh()
        guard !Task.isCancelled, currentStartID == startID else { return false }
        guard lastError == nil else { return false }

        if status == .connected && !needsConfigurationUpdate {
            return true
        }

        if !keepRunningAfterSession {
            startedForSession = true
        }

        await startTunnel(startID: startID)
        guard !Task.isCancelled, currentStartID == startID else { return false }
        guard lastError == nil else {
            startedForSession = false
            return false
        }

        return await waitForConnection(startID: startID, stopOnTimeout: true)
#endif
    }

    /// Manually starts the built-in VPN from Settings; stays connected until stopped manually.
    @discardableResult
    func startManually() async -> Bool {
#if targetEnvironment(simulator)
        lastError = "A physical iPhone is required to start the built-in VPN tunnel."
        lastErrorDetail = "simulator: NetworkExtension packet tunnel unavailable"
        return false
#else
        let startID = UUID()
        currentStartID = startID
        isOperating = true
        lastError = nil
        lastErrorDetail = nil
        defer {
            if currentStartID == startID {
                isOperating = false
            }
        }

        await refresh()
        guard !Task.isCancelled, currentStartID == startID else { return false }
        guard lastError == nil else { return false }

        keepRunningAfterSession = true
        startedForSession = false

        if status == .connected && !needsConfigurationUpdate {
            return true
        }

        await startTunnel(startID: startID)
        guard !Task.isCancelled, currentStartID == startID else { return false }
        guard lastError == nil else {
            keepRunningAfterSession = false
            return false
        }

        let connected = await waitForConnection(startID: startID, stopOnTimeout: true)
        if !connected {
            keepRunningAfterSession = false
        }
        return connected
#endif
    }

    /// Restarts the built-in VPN for recovery when the local tunnel needs a fresh route.
    func restartForSession() async -> Bool {
#if targetEnvironment(simulator)
        lastError = "A physical iPhone is required to restart the built-in VPN tunnel."
        return false
#else
        let preserveManualMode = keepRunningAfterSession
        if status == .connected || status == .connecting || status == .reasserting {
            manager?.connection.stopVPNTunnel()
            for _ in 0..<16 {
                if manager?.connection.status == .disconnected || manager?.connection.status == .invalid {
                    break
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        keepRunningAfterSession = preserveManualMode
        return await ensureConnectedForSession()
#endif
    }

    func stop() {
        currentStartID = nil
        isOperating = false
        keepRunningAfterSession = false
        startedForSession = false
        manager?.connection.stopVPNTunnel()
        status = manager?.connection.status ?? .invalid
    }

    func stopIfStartedForSession() {
        guard startedForSession, !keepRunningAfterSession else { return }
        currentStartID = nil
        isOperating = false
        startedForSession = false
        manager?.connection.stopVPNTunnel()
        status = manager?.connection.status ?? .invalid
    }

    private func waitForConnection(startID: UUID, stopOnTimeout: Bool) async -> Bool {
        var sawConnecting = (manager?.connection.status == .connecting)
        var didReissueStart = false
        for iteration in 0..<40 {
            guard !Task.isCancelled, currentStartID == startID else {
                if stopOnTimeout { stopIfStartedForSession() }
                return false
            }
            guard lastError == nil else {
                if stopOnTimeout { stopIfStartedForSession() }
                return false
            }

            let liveStatus = manager?.connection.status ?? status
            status = liveStatus
            if liveStatus == .connected {
                // Brief settle re-check to ensure the extension stays connected
                // rather than immediately dropping after startup.
                try? await Task.sleep(for: .milliseconds(150))
                let confirmedStatus = manager?.connection.status ?? status
                status = confirmedStatus
                if confirmedStatus == .connected {
                    return true
                }
                sawConnecting = true
                continue
            }
            if liveStatus == .connecting || liveStatus == .reasserting {
                sawConnecting = true
            } else if sawConnecting && (liveStatus == .disconnected || liveStatus == .invalid) {
                let disconnectDetail = await fetchLastDisconnectErrorDetail(for: manager)
                lastError = "The built-in VPN tunnel disconnected while starting. Check VPN permission and signing profiles, then try again."
                lastErrorDetail = disconnectDetail.map { "connect: disconnected before connected — \($0)" }
                    ?? "connect: disconnected before reaching connected state"
                return false
            } else if !sawConnecting && !didReissueStart && iteration == 10 && liveStatus == .disconnected {
                // If an earlier teardown swallowed the first start request while settling,
                // re-issue startVPNTunnel once in foreground before waiting out the full timeout.
                didReissueStart = true
                if let tunnel = manager, tunnel.isEnabled {
                    try? tunnel.connection.startVPNTunnel(options: [
                        "localAddress": localAddress as NSString
                    ])
                }
            }

            try? await Task.sleep(for: .milliseconds(250))
        }

        let timedOutStatus = manager?.connection.status ?? status
        let disconnectDetail = await fetchLastDisconnectErrorDetail(for: manager)
        if stopOnTimeout, let tunnel = manager {
            tunnel.connection.stopVPNTunnel()
            startedForSession = false
            await waitForTeardown(of: tunnel, maxSteps: 10)
            status = tunnel.connection.status
        }
        lastError = "The built-in VPN tunnel did not connect in time. Check VPN permission and signing profiles, then try again."
        if let disconnectDetail {
            lastErrorDetail = "connect: timeout after 10 seconds (status=\(timedOutStatus.rawValue)) — \(disconnectDetail)"
        } else {
            lastErrorDetail = "connect: timeout after 10 seconds (status=\(timedOutStatus.rawValue))"
        }
        return false
    }

    private func waitForTeardown(of tunnel: NETunnelProviderManager, maxSteps: Int = 16) async {
        for _ in 0..<maxSteps {
            let current = tunnel.connection.status
            status = current
            if current == .disconnected || current == .invalid {
                break
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private func fetchLastDisconnectErrorDetail(for tunnel: NETunnelProviderManager?) async -> String? {
        guard let tunnel else { return nil }
        return await withCheckedContinuation { continuation in
            tunnel.connection.fetchLastDisconnectError { error in
                guard let error else {
                    continuation.resume(returning: nil)
                    return
                }
                let nsError = error as NSError
                continuation.resume(returning: "\(nsError.domain) \(nsError.code) — \(nsError.localizedDescription)")
            }
        }
    }

    var needsConfigurationUpdate: Bool {
        guard let tunnel = manager else { return true }
        let savedProtocol = tunnel.protocolConfiguration as? NETunnelProviderProtocol
        let savedAddress = savedProtocol?.providerConfiguration?["localAddress"] as? String
        let savedSchema = savedProtocol?.providerConfiguration?["schemaVersion"] as? Int
        return !tunnel.isEnabled
            || savedProtocol?.providerBundleIdentifier != providerBundleIdentifier
            || savedProtocol?.serverAddress != Self.tunnelServerAddress
            || savedAddress != localAddress
            || savedSchema != Self.configurationSchemaVersion
            || tunnel.localizedDescription != Self.tunnelDisplayName
    }

    private func startTunnel(startID: UUID, allowStaleRetry: Bool = true) async {
        do {
            let tunnel = manager ?? NETunnelProviderManager()
            let needsSave = needsConfigurationUpdate

            if needsSave {
                if tunnel.connection.status == .connected
                    || tunnel.connection.status == .connecting
                    || tunnel.connection.status == .reasserting
                    || tunnel.connection.status == .disconnecting
                {
                    tunnel.connection.stopVPNTunnel()
                    await waitForTeardown(of: tunnel)
                }
                let configuration = NETunnelProviderProtocol()
                configuration.providerBundleIdentifier = providerBundleIdentifier
                configuration.serverAddress = Self.tunnelServerAddress
                configuration.providerConfiguration = [
                    "localAddress": localAddress,
                    "schemaVersion": Self.configurationSchemaVersion,
                ]
                tunnel.protocolConfiguration = configuration
                tunnel.localizedDescription = Self.tunnelDisplayName
                tunnel.isEnabled = true
                try await tunnel.saveToPreferences()
                try await tunnel.loadFromPreferences()
            }

            manager = tunnel
            isConfigured = true
            isConfigurationEnabled = tunnel.isEnabled

            guard tunnel.isEnabled else {
                throw NSError(domain: NEVPNErrorDomain, code: NEVPNError.configurationDisabled.rawValue)
            }
            guard !Task.isCancelled, currentStartID == startID else { return }

            // Cleanly settle any in-flight teardown or wedged connecting state before
            // issuing a fresh startVPNTunnel() request.
            switch tunnel.connection.status {
            case .disconnecting:
                await waitForTeardown(of: tunnel)
            case .connecting, .reasserting:
                tunnel.connection.stopVPNTunnel()
                await waitForTeardown(of: tunnel)
            default:
                break
            }
            guard !Task.isCancelled, currentStartID == startID else { return }

            if tunnel.connection.status != .connected {
                try tunnel.connection.startVPNTunnel(options: [
                    "localAddress": localAddress as NSString
                ])
            }
            status = tunnel.connection.status
            lastError = nil
            lastErrorDetail = nil
        } catch let error as NSError
            where allowStaleRetry
            && error.domain == NEVPNErrorDomain
            && error.code == NEVPNError.configurationStale.rawValue
        {
            await refresh()
            guard !Task.isCancelled, currentStartID == startID else { return }
            await startTunnel(startID: startID, allowStaleRetry: false)
        } catch {
            report(error, stage: "start")
        }
    }

    private func report(_ error: Error, stage: String) {
        let nsError = error as NSError
        lastErrorDetail = "\(stage): \(nsError.domain) \(nsError.code) — \(nsError.localizedDescription)"
        if nsError.domain == NEVPNErrorDomain {
            switch nsError.code {
            case NEVPNError.configurationDisabled.rawValue:
                lastError = "iOS kept Roam Control's built-in VPN disabled. Enable it in Settings › General › VPN & Device Management › VPN, then try again."
            case NEVPNError.configurationStale.rawValue:
                lastError = "The built-in VPN configuration changed. Try starting again."
            case NEVPNError.configurationReadWriteFailed.rawValue:
                lastError = "iOS could not save the built-in VPN configuration. Allow VPN permission and verify that both the app and tunnel extension profiles include Packet Tunnel entitlement."
            default:
                lastError = "Roam Control could not start its built-in VPN tunnel. Check VPN permission and signing profiles, then try again."
            }
        } else {
            lastError = "Roam Control could not start its built-in VPN tunnel. Check VPN permission and signing profiles, then try again."
        }
    }
}
