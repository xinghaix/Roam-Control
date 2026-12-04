import Foundation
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

enum TunnelProbeState: Equatable, Sendable {
    case notChecked
    case checking
    case reachable
    case unreachable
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
    private var activeNetworkScenario: NetworkOperatingScenario = .checking
    private var builtInTunnelForCheck: BuiltInTunnelManager?
    private var startedBuiltInTemporarily = false
    @ObservationIgnored
    private var completionContinuation: CheckedContinuation<TunnelVerificationOutcome, Never>?

    private(set) var state: ConnectionCheckState = .notRun
    private(set) var lastTunnelProbeState: TunnelProbeState = .notChecked
    private(set) var isAwaitingCellularOffForCheck = false
    var isAwaitingCellularOffForBuiltInCheck: Bool {
        isAwaitingCellularOffForCheck && activeProvider.isBuiltIn
    }
    private(set) var lastChecked: Date?
    var onPairingInvalidated: ((String) -> Void)?

    override init() {
        super.init()
        browser.delegate = self
        browser.includesPeerToPeer = true
    }

    /// Runs a two-stage verification for the currently selected (solidified) VPN provider:
    /// Stage 1: Confirm VPN readiness (start built-in VPN if needed, or ensure built-in VPN
    ///          is off when verifying a third-party VPN so results are never false-positive).
    /// Stage 2: Discover this iPhone's `_remotepairing._tcp.` service, verify its pairing tag,
    ///          and double-check `10.7.0.1:<port>` reachability via `TunnelPeerProber` (`rc_probe_peer_tcp`).
    func verifyProvider(
        _ provider: TunnelProviderChoice,
        pairingRecord: Data?,
        sessionPhase: DeviceSessionPhase,
        builtInTunnel: BuiltInTunnelManager,
        selectionStore: TunnelSelectionStore? = nil,
        networkScenario: NetworkOperatingScenario = .checking,
        keepBuiltInConnectedAfterVerify: Bool = false,
        restartBuiltInFirst: Bool = false
    ) async -> TunnelVerificationOutcome {
        cancel(resetState: false)
        activeProvider = provider
        activeNetworkScenario = networkScenario
        builtInTunnelForCheck = builtInTunnel
        startedBuiltInTemporarily = false
        isAwaitingCellularOffForCheck = false
        lastTunnelProbeState = .notChecked

        guard let pairingRecord else {
            let reason = AppLocalization.string(
                "This iPhone is not paired yet. Pair this iPhone first, then verify the VPN tunnel."
            )
            selectionStore?.markFailed(provider, reason: reason)
            finish(.failed(reason))
            return .failed(reason)
        }

        switch sessionPhase {
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            let reason = AppLocalization.string(
                "A location session is currently changing connection state. Wait for it to finish, then verify again."
            )
            finish(.failed(reason))
            return .failed(reason)
        case .active:
            lastTunnelProbeState = .reachable
            let message = AppLocalization.format(
                "The active location session is connected and responding through %@.",
                provider.localizedShortTitle
            )
            selectionStore?.markVerified(provider)
            finish(.passed(message))
            return .passed(message)
        case .idle, .failed:
            break
        }

#if targetEnvironment(simulator)
        let reason = AppLocalization.string("VPN tunnel verification requires a physical iPhone.")
        selectionStore?.markFailed(provider, reason: reason)
        finish(.failed(reason))
        return .failed(reason)
#else
        state = .running
        lastTunnelProbeState = .checking

        if provider.isBuiltIn {
            selectionStore?.markVerifying(
                AppLocalization.string("Step 1/2: Checking and starting Built-in VPN…")
            )
            await builtInTunnel.refresh()
            let wasAlreadyConnected = builtInTunnel.isConnected && !builtInTunnel.needsConfigurationUpdate
            if restartBuiltInFirst || !wasAlreadyConnected {
                let connected: Bool
                if restartBuiltInFirst {
                    _ = await builtInTunnel.restartForSession()
                    if keepBuiltInConnectedAfterVerify {
                        connected = await builtInTunnel.startManually()
                    } else {
                        startedBuiltInTemporarily = !builtInTunnel.keepRunningAfterSession
                        connected = builtInTunnel.isConnected
                    }
                } else if keepBuiltInConnectedAfterVerify {
                    startedBuiltInTemporarily = false
                    connected = await builtInTunnel.startManually()
                } else {
                    startedBuiltInTemporarily = !builtInTunnel.isConnected
                    connected = await builtInTunnel.ensureConnectedForSession()
                }

                guard connected, builtInTunnel.isConnected else {
                    startedBuiltInTemporarily = false
                    lastTunnelProbeState = .unreachable
                    let reason = builtInTunnel.lastError.map { TunnelMessageLocalizer.localize($0) }
                        ?? AppLocalization.string("Roam Control could not start its built-in VPN tunnel.")
                    selectionStore?.markFailed(provider, reason: reason)
                    finish(.failed(reason))
                    return .failed(reason)
                }

                // Allow XNU utun route installation and mDNS listener refresh to settle.
                try? await Task.sleep(for: .milliseconds(250))
            }
        } else {
            selectionStore?.markVerifying(
                AppLocalization.format("Step 1/2: Checking %@ status…", provider.localizedShortTitle)
            )
            await builtInTunnel.refresh()
            // Disconnect our own built-in VPN first so we genuinely verify the
            // third-party VPN rather than getting a false positive via our own tunnel.
            if builtInTunnel.isConnected {
                builtInTunnel.stop()
                try? await Task.sleep(for: .milliseconds(350))
            }
        }

        selectionStore?.markVerifying(
            AppLocalization.format(
                "Step 2/2: Double-checking %@ reflection through %@…",
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
                provider.localizedShortTitle
            )
        )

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
            selectionStore?.markVerified(provider)
        case .failed(let reason):
            if lastTunnelProbeState == .reachable {
                // Tunnel reflection succeeded, while pairing itself was rejected; keep tunnel verified!
                selectionStore?.markVerified(provider)
            } else {
                selectionStore?.markFailed(provider, reason: reason)
            }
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
            finish(.failed(AppLocalization.string(
                "This iPhone is not paired. Open Pairing & Connection and pair it first."
            )))
            return
        }

        switch sessionPhase {
        case .active:
            finish(.passed(AppLocalization.string(
                "The secure location session is active and responding."
            )))
            return
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            finish(.failed(AppLocalization.string(
                "Roam Control is already changing the connection. Let it finish, then run the check again."
            )))
            return
        case .idle, .failed:
            break
        }

#if targetEnvironment(simulator)
        finish(.failed(AppLocalization.string(
            "Local tunnel reachability can only be checked on a physical iPhone."
        )))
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
        lastTunnelProbeState = .checking
        browser.delegate = self
        browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")

        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled, let self, self.state == .running else { return }

            self.lastTunnelProbeState = .unreachable
            if self.sawNonMatchingService {
                self.finish(.failed(
                    AppLocalization.format(
                        "The local tunnel is visible, but its device announcement does not match the paired iPhone. Restart %@, then try again.",
                        provider.localizedShortTitle
                    )
                ))
            } else if provider.isBuiltIn && self.activeNetworkScenario == .cellularOnly {
                self.isAwaitingCellularOffForCheck = true
                self.finish(.failed(
                    AppLocalization.format(
                        "Built-in VPN is connected, but iOS requires cellular data to be briefly turned off when Wi-Fi is unavailable. Switch off Cellular Data in Control Center — Roam Control will automatically re-verify %@ right away, then you can turn cellular back on.",
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    )
                ))
            } else if provider.isBuiltIn && !builtInTunnelConnected {
                self.finish(.failed(
                    AppLocalization.string(
                        "The built-in VPN tunnel is currently disconnected. Connect it in VPN Tunnel settings or run Save & Verify."
                    )
                ))
            } else if provider.isBuiltIn {
                self.finish(.failed(
                    AppLocalization.string(
                        "This iPhone was not reachable through the built-in VPN tunnel. Restart the tunnel, or on mobile data switch data off briefly and run the check again."
                    )
                ))
            } else if self.activeNetworkScenario == .cellularOnly {
                self.isAwaitingCellularOffForCheck = true
                self.finish(.failed(
                    AppLocalization.format(
                        "Cellular data is active without Wi-Fi: iOS blocks local pairing over %@ while mobile data is on. Keep %@ connected and briefly turn off Cellular Data — Roam Control will automatically verify %@ right away, then restore cellular.",
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
                        provider.localizedShortTitle,
                        provider.localizedShortTitle
                    )
                ))
            } else {
                self.finish(.failed(
                    AppLocalization.format(
                        "This iPhone was not reachable through %@. Confirm %@ is connected with %@ reflection enabled, and verify over Wi-Fi first.",
                        provider.localizedShortTitle,
                        provider.localizedShortTitle,
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    )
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
            continuation.resume(returning: .failed(AppLocalization.string("Tunnel verification was cancelled.")))
        }

        if startedBuiltInTemporarily {
            startedBuiltInTemporarily = false
            if let tunnel = builtInTunnelForCheck, !tunnel.keepRunningAfterSession {
                tunnel.stop()
            }
        }

        if resetState, state == .running {
            state = .notRun
            lastTunnelProbeState = .notChecked
            isAwaitingCellularOffForCheck = false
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
            verifyReachability(
                port: UInt16(service.port),
                serviceIdentifier: identifier,
                authTag: authTag,
                pairingRecord: pairingRecord
            )
        } else {
            sawNonMatchingService = true
        }
    }

    private func verifyReachability(
        port: UInt16,
        serviceIdentifier: String,
        authTag: String,
        pairingRecord: Data
    ) {
        guard probeTask == nil else { return }
        let provider = activeProvider
        let scenario = activeNetworkScenario
        let builtInTunnel = builtInTunnelForCheck
        probeTask = Task { @MainActor [weak self] in
            var reachable = await TunnelPeerProber.doubleCheckReachable(port: port)
            if !reachable {
                for _ in 0..<2 {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled, let self, self.state == .running else { return }
                    if await TunnelPeerProber.doubleCheckReachable(port: port) {
                        reachable = true
                        break
                    }
                }
            }
            guard !Task.isCancelled, let self, self.state == .running else { return }

            let peerAddress = BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
            if reachable {
                if provider.isBuiltIn, let builtInTunnel, !builtInTunnel.isConnected {
                    self.probeTask = nil
                    self.lastTunnelProbeState = .unreachable
                    self.finish(.failed(
                        AppLocalization.string(
                            "The built-in VPN tunnel disconnected during verification. Try again."
                        )
                    ))
                    return
                }

                self.lastTunnelProbeState = .reachable

                let pairingCheck = await TunnelPeerProber.verifyPairing(
                    pairingRecord: pairingRecord,
                    port: port,
                    serviceIdentifier: serviceIdentifier,
                    authTag: authTag
                )
                guard !Task.isCancelled, self.state == .running else { return }
                self.probeTask = nil

                switch pairingCheck {
                case .verified:
                    self.finish(.passed(
                        AppLocalization.format(
                            "Verified: this iPhone's pairing service passed two-stage %@ reflection checks through %@.",
                            peerAddress,
                            provider.localizedShortTitle
                        )
                    ))
                case .pairingRejected:
                    let canonical = "The VPN tunnel is working, but iOS rejected the saved pairing record. Pair this iPhone again in Device Setup."
                    self.onPairingInvalidated?(canonical)
                    self.finish(.failed(AppLocalization.string(canonical)))
                case .invalidLocalRecord:
                    let canonical = "The saved pairing is no longer valid. Reset Device Setup and pair again."
                    self.onPairingInvalidated?(canonical)
                    self.finish(.failed(AppLocalization.string(canonical)))
                case .unreachableOrTransient:
                    self.lastTunnelProbeState = .unreachable
                    self.finish(.failed(
                        AppLocalization.string(
                            "The paired iPhone did not respond in time."
                        )
                    ))
                }
            } else if provider.isBuiltIn {
                self.probeTask = nil
                self.lastTunnelProbeState = .unreachable
                if scenario == .cellularOnly {
                    self.isAwaitingCellularOffForCheck = true
                    self.finish(.failed(
                        AppLocalization.format(
                            "Built-in VPN is connected, but iOS requires cellular data to be briefly turned off when Wi-Fi is unavailable. Switch off Cellular Data in Control Center — Roam Control will automatically re-verify %@ right away, then you can turn cellular back on.",
                            peerAddress
                        )
                    ))
                } else if builtInTunnel?.isConnected == true {
                    self.finish(.failed(
                        AppLocalization.format(
                            "Built-in VPN is connected and the device announcement matched, but %@ did not respond yet. Tap Reconnect & Verify Built-in VPN to refresh the local tunnel.",
                            peerAddress
                        )
                    ))
                } else {
                    self.finish(.failed(
                        AppLocalization.format(
                            "The device announcement matches, but %@ could not be reached through the built-in VPN tunnel. Restart the built-in VPN and check signing entitlements.",
                            peerAddress
                        )
                    ))
                }
            } else if scenario == .cellularOnly {
                self.probeTask = nil
                self.lastTunnelProbeState = .unreachable
                self.isAwaitingCellularOffForCheck = true
                self.finish(.failed(
                    AppLocalization.format(
                        "The device announcement matched, but iOS blocked %@ over %@ while cellular data is active without Wi-Fi. Keep %@ connected and briefly turn off Cellular Data — Roam Control will automatically verify here, then restore cellular.",
                        peerAddress,
                        provider.localizedShortTitle,
                        provider.localizedShortTitle
                    )
                ))
            } else {
                self.probeTask = nil
                self.lastTunnelProbeState = .unreachable
                self.finish(.failed(
                    AppLocalization.format(
                        "The device announcement matches, but %@ reflection failed through %@. Confirm the %@ reflect plugin/toggle is enabled and reconnect %@.",
                        peerAddress,
                        provider.localizedShortTitle,
                        peerAddress,
                        provider.localizedShortTitle
                    )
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
                continuation.resume(returning: .failed(
                    AppLocalization.string("Tunnel verification did not complete.")
                ))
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
            finish(.failed(AppLocalization.string(
                "Local Network access is unavailable. Allow it in iPhone Settings, then try again."
            )))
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
