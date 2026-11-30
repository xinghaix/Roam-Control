import Foundation
import Network
import Observation
import RoamPairingFFI

enum ConnectionCheckState: Equatable {
    case notRun
    case running
    case passed(String)
    case failed(String)
}

enum TunnelVerificationOutcome: Equatable, Sendable {
    case passed(String)
    case failed(String)
}

@MainActor
@Observable
final class ConnectionDiagnosticsCoordinator: NSObject {
    private let browser = NetServiceBrowser()
    private var pairingRecord: Data?
    private var discoveredServices: [NetService] = []
    private var timeoutTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?
    private var sawNonMatchingService = false
    private var activeProvider: TunnelProviderChoice = .builtIn
    private var builtInTunnelForCheck: BuiltInTunnelManager?
    private var startedBuiltInTemporarily = false
    @ObservationIgnored
    private var completionContinuation: CheckedContinuation<TunnelVerificationOutcome, Never>?

    private(set) var state: ConnectionCheckState = .notRun
    private(set) var lastChecked: Date?

    override init() {
        super.init()
        browser.delegate = self
        browser.includesPeerToPeer = true
    }

    /// Runs a two-stage verification for the currently selected (solidified) VPN provider:
    /// Stage 1: Confirm VPN readiness (start built-in VPN if needed, or ensure built-in VPN
    ///          is off when verifying a third-party VPN so results are never false-positive).
    /// Stage 2: Discover this iPhone's `_remotepairing._tcp.` service, verify its pairing tag,
    ///          and double-check `10.7.0.1:<port>` reachability via `rc_probe_peer_tcp`.
    func verifyProvider(
        _ provider: TunnelProviderChoice,
        pairingRecord: Data?,
        sessionPhase: DeviceSessionPhase,
        builtInTunnel: BuiltInTunnelManager,
        selectionStore: TunnelSelectionStore
    ) async -> TunnelVerificationOutcome {
        cancel(resetState: false)
        activeProvider = provider
        builtInTunnelForCheck = builtInTunnel
        startedBuiltInTemporarily = false

        guard let pairingRecord else {
            let reason = "This iPhone is not paired yet. Pair this iPhone first, then verify the VPN tunnel."
            selectionStore.markFailed(provider, reason: reason)
            finish(.failed(reason))
            return .failed(reason)
        }

        switch sessionPhase {
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            let reason = "A location session is currently changing connection state. Wait for it to finish, then verify again."
            finish(.failed(reason))
            return .failed(reason)
        case .active:
            let message = "The active location session is connected and responding through \(provider.shortTitle)."
            selectionStore.markVerified(provider)
            finish(.passed(message))
            return .passed(message)
        case .idle, .failed:
            break
        }

#if targetEnvironment(simulator)
        let reason = "VPN tunnel verification requires a physical iPhone."
        selectionStore.markFailed(provider, reason: reason)
        finish(.failed(reason))
        return .failed(reason)
#else
        state = .running

        if provider.isBuiltIn {
            selectionStore.markVerifying("Step 1/2: Checking and starting Built-in VPN…")
            await builtInTunnel.refresh()
            let wasAlreadyConnected = builtInTunnel.isConnected
            if !wasAlreadyConnected {
                startedBuiltInTemporarily = true
                let connected = await builtInTunnel.ensureConnectedForSession()
                guard connected, builtInTunnel.isConnected else {
                    startedBuiltInTemporarily = false
                    let reason = builtInTunnel.lastError
                        ?? "Roam Control could not start its built-in VPN tunnel."
                    selectionStore.markFailed(provider, reason: reason)
                    finish(.failed(reason))
                    return .failed(reason)
                }
            }
        } else {
            selectionStore.markVerifying("Step 1/2: Checking \(provider.shortTitle) status…")
            await builtInTunnel.refresh()
            // Disconnect our own built-in VPN first so we genuinely verify the
            // third-party VPN rather than getting a false positive via our own tunnel.
            if builtInTunnel.isConnected {
                builtInTunnel.stop()
                try? await Task.sleep(for: .milliseconds(350))
            }
        }

        selectionStore.markVerifying("Step 2/2: Double-checking 10.7.0.1 reflection through \(provider.shortTitle)…")

        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<TunnelVerificationOutcome, Never>) in
            self.completionContinuation = continuation
            self.startDiscoveryCheck(
                pairingRecord: pairingRecord,
                provider: provider,
                builtInTunnelConnected: builtInTunnel.isConnected
            )
        }

        if startedBuiltInTemporarily {
            startedBuiltInTemporarily = false
            // Tear down temporary verification VPN if no session is active and user did not manually lock it on.
            if !builtInTunnel.keepRunningAfterSession {
                builtInTunnel.stop()
            }
        }

        switch outcome {
        case .passed:
            selectionStore.markVerified(provider)
        case .failed(let reason):
            selectionStore.markFailed(provider, reason: reason)
        }
        return outcome
#endif
    }

    func run(
        pairingRecord: Data?,
        sessionPhase: DeviceSessionPhase,
        provider: TunnelProviderChoice = .builtIn,
        builtInTunnelConnected: Bool? = nil
    ) {
        cancel(resetState: false)
        activeProvider = provider
        builtInTunnelForCheck = nil
        startedBuiltInTemporarily = false
        let isTunnelConnected = builtInTunnelConnected ?? BuiltInTunnelManager.shared.isConnected

        guard let pairingRecord else {
            finish(.failed("This iPhone is not paired. Open Pairing & Connection and pair it first."))
            return
        }

        switch sessionPhase {
        case .active:
            finish(.passed("The secure location session is active and responding."))
            return
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            finish(.failed("Roam Control is already changing the connection. Let it finish, then run the check again."))
            return
        case .idle, .failed:
            break
        }

#if targetEnvironment(simulator)
        finish(.failed("Local tunnel reachability can only be checked on a physical iPhone."))
#else
        startDiscoveryCheck(
            pairingRecord: pairingRecord,
            provider: provider,
            builtInTunnelConnected: isTunnelConnected
        )
#endif
    }

    func cancel() {
        cancel(resetState: true)
    }

    private func startDiscoveryCheck(
        pairingRecord: Data,
        provider: TunnelProviderChoice,
        builtInTunnelConnected: Bool
    ) {
        self.pairingRecord = pairingRecord
        sawNonMatchingService = false
        state = .running
        browser.delegate = self
        browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")

        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled, let self, self.state == .running else { return }

            if self.sawNonMatchingService {
                self.finish(.failed(
                    "The local tunnel is visible, but its device announcement does not match the paired iPhone. Restart \(provider.shortTitle), then try again."
                ))
            } else if provider.isBuiltIn && !builtInTunnelConnected {
                self.finish(.failed(
                    "The built-in VPN tunnel is currently disconnected. Connect it in VPN Tunnel settings or run Save & Verify."
                ))
            } else if provider.isBuiltIn {
                self.finish(.failed(
                    "This iPhone was not reachable through the built-in VPN tunnel. Restart the tunnel, or on mobile data switch data off briefly and run the check again."
                ))
            } else {
                self.finish(.failed(
                    "This iPhone was not reachable through \(provider.shortTitle). Confirm \(provider.shortTitle) is connected with 10.7.0.1 reflection enabled, and verify over Wi-Fi first."
                ))
            }
        }
    }

    private func cancel(resetState: Bool) {
        probeTask?.cancel()
        probeTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        browser.stop()

        for service in discoveredServices {
            service.stopMonitoring()
            service.stop()
            service.remove(from: .main, forMode: .common)
            service.delegate = nil
        }

        discoveredServices = []
        pairingRecord = nil
        sawNonMatchingService = false

        if let continuation = completionContinuation {
            completionContinuation = nil
            continuation.resume(returning: .failed("Tunnel verification was cancelled."))
        }

        if startedBuiltInTemporarily {
            startedBuiltInTemporarily = false
            if let tunnel = builtInTunnelForCheck, !tunnel.keepRunningAfterSession {
                tunnel.stop()
            }
        }

        if resetState, state == .running {
            state = .notRun
        }
    }

    private func resolve(_ service: NetService) {
        guard state == .running else { return }
        service.delegate = self
        service.includesPeerToPeer = true
        service.schedule(in: .main, forMode: .common)
        service.resolve(withTimeout: 7)
        discoveredServices.append(service)
    }

    private func inspect(_ service: NetService) {
        guard state == .running, discoveredServices.contains(where: { $0 === service }),
              service.port > 0, service.port <= Int(UInt16.max) else { return }
        service.startMonitoring()

        guard
            let pairingRecord,
            let txtData = service.txtRecordData()
        else { return }

        let values = NetService.dictionary(fromTXTRecord: txtData)
        guard
            let identifierData = values["identifier"],
            let authTagData = values["authTag"]
        else { return }

        let identifier = String(decoding: identifierData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let authTag = String(decoding: authTagData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty, !authTag.isEmpty else { return }

        let matchesPairedDevice = pairingRecord.withUnsafeBytes { recordBytes in
            guard let recordBaseAddress = recordBytes.bindMemory(to: UInt8.self).baseAddress else {
                return false
            }

            return identifier.withCString { serviceIdentifier in
                authTag.withCString { serviceAuthTag in
                    rc_pairing_record_matches_service(
                        recordBaseAddress,
                        pairingRecord.count,
                        serviceIdentifier,
                        serviceAuthTag
                    ) == 1
                }
            }
        }

        if matchesPairedDevice {
            verifyReachability(port: UInt16(service.port))
        } else {
            sawNonMatchingService = true
        }
    }

    private func verifyReachability(port: UInt16) {
        guard probeTask == nil else { return }
        let provider = activeProvider
        let builtInTunnel = builtInTunnelForCheck
        probeTask = Task { @MainActor [weak self] in
            let reachable = await TunnelPeerProber.doubleCheckReachable(port: port)
            guard !Task.isCancelled, let self, self.state == .running else { return }
            self.probeTask = nil

            if reachable {
                if provider.isBuiltIn, let builtInTunnel, !builtInTunnel.isConnected {
                    self.finish(.failed(
                        "The built-in VPN tunnel disconnected during verification. Try again."
                    ))
                    return
                }
                self.finish(.passed(
                    "Verified: this iPhone's pairing service passed two-stage 10.7.0.1 reflection checks through \(provider.shortTitle)."
                ))
            } else if provider.isBuiltIn {
                self.finish(.failed(
                    "The device announcement matches, but 10.7.0.1 could not be reached through the built-in VPN tunnel. Restart the built-in VPN and check signing entitlements."
                ))
            } else {
                self.finish(.failed(
                    "The device announcement matches, but 10.7.0.1 reflection failed through \(provider.shortTitle). Confirm the 10.7.0.1 reflect plugin/toggle is enabled and reconnect \(provider.shortTitle)."
                ))
            }
        }
    }

    private func finish(_ newState: ConnectionCheckState) {
        let continuation = completionContinuation
        completionContinuation = nil
        cancel(resetState: false)
        state = newState
        lastChecked = Date()

        if let continuation {
            switch newState {
            case .passed(let message):
                continuation.resume(returning: .passed(message))
            case .failed(let message):
                continuation.resume(returning: .failed(message))
            case .notRun, .running:
                continuation.resume(returning: .failed("Tunnel verification did not complete."))
            }
        }
    }
}

extension ConnectionDiagnosticsCoordinator: NetServiceBrowserDelegate, NetServiceDelegate {
    nonisolated func netServiceBrowser(
        _ browser: NetServiceBrowser,
        didFind service: NetService,
        moreComing: Bool
    ) {
        MainActor.assumeIsolated {
            resolve(service)
        }
    }

    nonisolated func netServiceBrowser(
        _ browser: NetServiceBrowser,
        didNotSearch errorDict: [String: NSNumber]
    ) {
        MainActor.assumeIsolated {
            finish(.failed("Local Network access is unavailable. Allow it in iPhone Settings, then try again."))
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            inspect(sender)
        }
    }

    nonisolated func netService(_ sender: NetService, didUpdateTXTRecord data: Data) {
        MainActor.assumeIsolated {
            inspect(sender)
        }
    }
}
