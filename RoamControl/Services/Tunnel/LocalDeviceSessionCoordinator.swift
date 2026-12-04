import BackgroundTasks
import Foundation
import Network
import Observation
import RoamPairingFFI
import UIKit
import UserNotifications

enum DeviceSessionPhase: Equatable {
    case idle
    case startingTunnel
    case discovering
    case verifyingTunnel
    case connecting
    case active(LocationTarget)
    case stopping
    case failed(String)
}

enum MobileDataGuidance: Equatable {
    case connectionHelp
    case offlineNoWiFi
    case turnOff
    case turnBackOn
}

enum ActiveLocationUpdateResult: Equatable {
    case unavailable
    case updated
    case failed
}

@MainActor
@Observable
final class LocalDeviceSessionCoordinator: NSObject {
    private struct PendingSession {
        let pairingRecord: Data
        let target: LocationTarget
    }

    private struct RemotePairingService: Sendable {
        let port: UInt16
        let identifier: String
        let authTag: String
    }

    private static let tunnelPeerAddress = BuiltInTunnelAddressValidator.peerAddress
    private static let minimumRestorationDisplayDuration: TimeInterval = 1.2
    private static let serviceProbeTimeoutMilliseconds: UInt32 = 1200
    private static let maxActiveSessionReconnectAttempts = 2
    private static let recoveryDiscoveryTimeoutSeconds = 12
    private static let cellularReadyNotificationIdentifier = "com.roamcontrol.cellular.ready"

    private(set) var phase: DeviceSessionPhase = .idle {
        didSet {
            guard phase != oldValue else { return }
            if case .failed(let message) = phase {
                guard !terminalFailureReported else { return }
                terminalFailureReported = true
                let stage = FailureStage.classify(message, fallback: .locationUnknown)
                lastFailureStage = stage
                lastFailureDisposition = .terminal
                onFailure?(failureSnapshot(stage: stage))
            }
            onPhaseChange?(phase)
        }
    }
    private(set) var mobileDataGuidance: MobileDataGuidance?
    private(set) var cellularShortcutStatusMessage: String?
    private(set) var lastVerifiedShortcutDate: Date?
    private(set) var isRestoringMobileDataViaShortcut = false
    var cellularShortcutPreferences: CellularShortcutPreferences = .default
    var onTurnBackOnAutoCompleted: (() -> Void)?
    let builtInTunnel: BuiltInTunnelManager
    let tunnelSelection: TunnelSelectionStore
    let backgroundKeepAlive = BackgroundLocationKeepAlive()
    var backgroundSessionDiagnostics: BackgroundSessionDiagnostics {
        BackgroundSessionDiagnostics(
            status: backgroundKeepAlive.status,
            started: backgroundKeepAlive.started,
            schedulerAvailable: taskRegistrationStatus == .accepted
        )
    }

    /// Captures which VPN provider the current/pending session actually used so that
    /// stopping the session closes ONLY our own built-in VPN and never closes a
    /// third-party VPN, even if settings change mid-session.
    private(set) var activeSessionProvider: TunnelProviderChoice?
    private(set) var activeSessionUsesBuiltInVPN = false

    private(set) var restorationStatus = "Not requested"
    private(set) var isRecoveringConnection = false
    private(set) var lastLocationWriteDate: Date?
    private(set) var lastLocationWriteError: String?
    private(set) var schedulerFailureReason: SchedulerFailureReason?
    private(set) var taskConfigurationStatus: BackgroundTaskConfigurationStatus = .notChecked
    private(set) var taskRegistrationStatus: BackgroundTaskRegistrationStatus = .notAttempted
    private(set) var lastFailureStage: FailureStage?
    private(set) var lastFailureDisposition: FailureDisposition?
    var onRecoveryNeeded: ((FailureDiagnosticSnapshot) -> Void)?
    private var terminalFailureReported = false
    var onFailure: ((FailureDiagnosticSnapshot) -> Void)?

    private func failureSnapshot(
        stage: FailureStage,
        disposition: FailureDisposition = .terminal
    ) -> FailureDiagnosticSnapshot {
        FailureDiagnosticSnapshot(
            stage: stage,
            disposition: disposition,
            schedulerReason: schedulerFailureReason,
            taskConfigurationStatus: taskConfigurationStatus,
            taskRegistrationStatus: taskRegistrationStatus
        )
    }

    var onPhaseChange: ((DeviceSessionPhase) -> Void)?

    private let browser = NetServiceBrowser()
    private let wifiPathMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private let wifiPathMonitorQueue = DispatchQueue(
        label: "com.sean.roamcontrol.wifi-path",
        qos: .utility
    )
    private let cellularPathMonitor = NWPathMonitor(requiredInterfaceType: .cellular)
    private let cellularPathMonitorQueue = DispatchQueue(
        label: "com.sean.roamcontrol.cellular-path",
        qos: .utility
    )
    private var discoveredServices: [NetService] = []
    private var tunnelStartupTask: Task<Void, Never>?
    private var discoveryTimeout: Task<Void, Never>?
    private var automaticDiscoveryTask: Task<Void, Never>?
    private var networkDecisionTask: Task<Void, Never>?
    private var mobileDataDiscoveryLoopTask: Task<Void, Never>?
    private var mobileDataGuidanceDelay: Task<Void, Never>?
    private var externalAppLaunchDelayTask: Task<Void, Never>?
    private var tunnelRetryTask: Task<Void, Never>?
    private var activeSessionReconnectTask: Task<Void, Never>?
    private var pendingSession: PendingSession?
    private var resolvedService: RemotePairingService?
    private var sawNonMatchingService = false
    private var isDiscoveringServices = false
    private var hasRetriedTunnelThisAttempt = false
    private var hasOpenedExternalAppThisAttempt = false
    private var wifiPathStatusIsKnown = false
    private var isWiFiPathSatisfied = false
    private var cellularPathStatusIsKnown = false
    private var isCellularPathSatisfied = false
    private(set) var networkScenario: NetworkOperatingScenario = .checking
    private var needsFreshBuiltInTunnelAfterCellularOff = false
    private var builtInTunnelStartedWhileCellularActive = false
    private var isMobileDataStartupMode = false
    private var serviceProbeTask: Task<Void, Never>?
    private var serviceProbeRetryTask: Task<Void, Never>?
    private var serviceProbeAttemptCount = 0
    private var shortcutSettleTask: Task<Void, Never>?
    private var cellularGuidanceBackgroundTask = UIBackgroundTaskIdentifier.invalid
    private var hasTriggeredAutoRestoreShortcutThisAttempt = false
    private var pendingShortcutTurnOffResume = false
    private var startedTunnelWhileInactive = false

    private var activeSession: OpaquePointer?
    private var activeRunIdentifier: UUID?
    private var schedulerRegistrationAccepted = false
    private var workerIsRunning = false
    private var cancellationRequested = false
    private var wasActiveBeforeUnexpectedEnd = false
    private var activeSessionReconnectAttempts = 0
    private var pendingFailureMessage: String?
    private var restorationDisplayStartDate: Date?

    init(
        builtInTunnel: BuiltInTunnelManager? = nil,
        tunnelSelection: TunnelSelectionStore? = nil
    ) {
        self.builtInTunnel = builtInTunnel ?? .shared
        self.tunnelSelection = tunnelSelection ?? .shared
        super.init()
        browser.delegate = self
        browser.includesPeerToPeer = true
        wifiPathMonitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.wifiPathStatusIsKnown = true
                self.isWiFiPathSatisfied = isSatisfied
                self.refreshNetworkScenario()
                if isSatisfied,
                   self.mobileDataGuidance == .turnOff || self.mobileDataGuidance == .offlineNoWiFi,
                   self.pendingSession != nil,
                   !self.workerIsRunning
                {
                    if self.activeSessionUsesBuiltInVPN {
                        let needsRestart = self.needsFreshBuiltInTunnelAfterCellularOff || !self.builtInTunnel.isConnected
                        self.needsFreshBuiltInTunnelAfterCellularOff = false
                        self.isMobileDataStartupMode = false
                        if needsRestart {
                            self.startBuiltInTunnelForPendingSession(
                                restart: self.builtInTunnel.isConnected,
                                preserveMobileDataGuidance: false
                            )
                        } else {
                            self.mobileDataGuidance = nil
                            self.mobileDataDiscoveryLoopTask?.cancel()
                            self.mobileDataDiscoveryLoopTask = nil
                            self.beginDiscovery(showConnectionHelpIfUnavailable: true)
                        }
                    } else {
                        self.isMobileDataStartupMode = false
                        self.mobileDataGuidance = nil
                        self.mobileDataDiscoveryLoopTask?.cancel()
                        self.mobileDataDiscoveryLoopTask = nil
                        self.beginDiscovery(showConnectionHelpIfUnavailable: true)
                    }
                }
            }
        }
        wifiPathMonitor.start(queue: wifiPathMonitorQueue)

        cellularPathMonitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasSatisfied = self.isCellularPathSatisfied
                self.cellularPathStatusIsKnown = true
                self.isCellularPathSatisfied = isSatisfied
                self.refreshNetworkScenario()

                if !isSatisfied,
                   self.pendingSession != nil,
                   !self.workerIsRunning,
                   self.mobileDataGuidance == .turnOff
                {
                    if !self.activeSessionUsesBuiltInVPN {
                        // Third-party VPN (e.g. Surge/Loon/Shadowrocket/sing-box) stays connected;
                        // immediately discover & verify 10.7.0.1 over its active VIF once cellular drops.
                        self.isMobileDataStartupMode = true
                        if self.phase != .verifyingTunnel && self.serviceProbeTask == nil {
                            self.startMobileDataDiscoveryLoop()
                        }
                    } else if self.builtInTunnel.isConnected && !self.builtInTunnel.needsConfigurationUpdate {
                        // Reuse the already-connected built-in VPN immediately without calling
                        // startVPNTunnel() offline — works seamlessly even while Control Center
                        // is open (.inactive) or right as Apple Shortcuts finishes.
                        self.needsFreshBuiltInTunnelAfterCellularOff = false
                        self.isMobileDataStartupMode = true
                        if self.phase != .verifyingTunnel && self.serviceProbeTask == nil {
                            self.startMobileDataDiscoveryLoop()
                        }
                    } else {
                        let needsFreshTunnel = self.needsFreshBuiltInTunnelAfterCellularOff
                            || self.builtInTunnelStartedWhileCellularActive
                            || !self.builtInTunnel.isConnected
                            || wasSatisfied
                        if needsFreshTunnel {
                            self.needsFreshBuiltInTunnelAfterCellularOff = true
                            let appState = UIApplication.shared.applicationState
                            if CellularFlowAccelerationPolicy.shouldStartFreshTunnelOnCellularDrop(
                                isAppActive: appState == .active,
                                isAppInactive: appState == .inactive,
                                needsVPNConfigurationSave: self.builtInTunnel.needsConfigurationUpdate
                            ) {
                                self.startFreshBuiltInTunnelAfterCellularOff()
                            }
                        }
                    }
                } else if CellularFlowAccelerationPolicy.shouldAutoDismissTurnBackOn(
                    isShowingTurnBackOn: self.mobileDataGuidance == .turnBackOn,
                    isCellularSatisfied: isSatisfied
                ) {
                    self.completeTurnBackOnAfterCellularRestored()
                }
            }
        }
        cellularPathMonitor.start(queue: cellularPathMonitorQueue)
    }

    var isBusy: Bool {
        switch phase {
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            true
        case .idle, .active, .failed:
            false
        }
    }

    var currentTunnelProvider: TunnelProviderChoice {
        activeSessionProvider ?? tunnelSelection.selectedProvider
    }

    func start(pairingRecord: Data, target: LocationTarget) {
        guard !workerIsRunning, !isBusy else { return }
        terminalFailureReported = false
        schedulerFailureReason = nil
        taskConfigurationStatus = .notChecked
        taskRegistrationStatus = .notAttempted
        lastFailureStage = nil
        lastFailureDisposition = nil
        restorationStatus = "Not requested"
        isRecoveringConnection = false
        wasActiveBeforeUnexpectedEnd = false
        activeSessionReconnectAttempts = 0
        activeSessionReconnectTask?.cancel()
        activeSessionReconnectTask = nil
        lastLocationWriteDate = nil
        lastLocationWriteError = nil

#if targetEnvironment(simulator)
        phase = .failed("A real iPhone is required to start a location session.")
#else
        cancellationRequested = false
        pendingFailureMessage = nil
        restorationDisplayStartDate = nil
        mobileDataGuidance = nil
        cellularShortcutStatusMessage = nil
        isRestoringMobileDataViaShortcut = false
        hasTriggeredAutoRestoreShortcutThisAttempt = false
        pendingShortcutTurnOffResume = false
        startedTunnelWhileInactive = false
        clearCellularReadyNotification()
        endCellularGuidanceBackgroundTask()
        hasRetriedTunnelThisAttempt = false
        hasOpenedExternalAppThisAttempt = false
        needsFreshBuiltInTunnelAfterCellularOff = false
        isMobileDataStartupMode = false
        pendingSession = PendingSession(pairingRecord: pairingRecord, target: target)
        resolvedService = nil

        // Prioritize Roam Control's own built-in VPN (default) unless the user
        // explicitly selected and solidified a compatible third-party VPN.
        let chosenProvider = tunnelSelection.selectedProvider
        activeSessionProvider = chosenProvider
        activeSessionUsesBuiltInVPN = chosenProvider.isBuiltIn

        if chosenProvider.isBuiltIn {
            beginBuiltInSessionStartup()
        } else {
            startExternalTunnelForPendingSession(chosenProvider)
        }
#endif
    }

    @discardableResult
    func updateLocation(_ target: LocationTarget) -> ActiveLocationUpdateResult {
        guard
            workerIsRunning,
            case .active = phase,
            let activeSession,
            let pendingSession
        else { return .unavailable }

        guard rc_location_session_update(activeSession, target.latitude, target.longitude) == 0 else {
            let errorMessage = "Roam Control could not update the active location."
            lastLocationWriteError = errorMessage
            fail(errorMessage)
            return .failed
        }

        lastLocationWriteDate = .now
        lastLocationWriteError = nil
        self.pendingSession = PendingSession(
            pairingRecord: pendingSession.pairingRecord,
            target: target
        )
        phase = .active(target)
        return .updated
    }

    /// Primary recovery action shown in Connection Help / Mobile Data Guidance:
    /// restarts the built-in VPN in built-in mode, or opens the configured third-party
    /// VPN app in external mode.
    func restartOrOpenTunnel() {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning else { return }
        if activeSessionUsesBuiltInVPN {
            hasRetriedTunnelThisAttempt = true
            needsFreshBuiltInTunnelAfterCellularOff = false
            startBuiltInTunnelForPendingSession(
                restart: true,
                preserveMobileDataGuidance: mobileDataGuidance == .turnOff || mobileDataGuidance == .offlineNoWiFi
            )
        } else if let provider = activeSessionProvider {
            openExternalTunnelAppForPendingSession(provider)
        }
#endif
    }

    /// Allows one-tap fallback from an unverified third-party VPN to the priority
    /// built-in VPN right from Connection Help.
    func switchToBuiltInVPNAndRetry() {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning else { return }
        tunnelSelection.solidifySelection(.builtIn)
        activeSessionProvider = .builtIn
        activeSessionUsesBuiltInVPN = true
        hasRetriedTunnelThisAttempt = false
        hasOpenedExternalAppThisAttempt = false
        needsFreshBuiltInTunnelAfterCellularOff = false
        isMobileDataStartupMode = false
        beginBuiltInSessionStartup()
#endif
    }

    func dismissMobileDataGuidance() {
        mobileDataGuidance = nil
        cellularShortcutStatusMessage = nil
        isRestoringMobileDataViaShortcut = false
        clearCellularReadyNotification()
        endCellularGuidanceBackgroundTask()
    }

    func clearCellularShortcutStatusMessage() {
        cellularShortcutStatusMessage = nil
    }

    @discardableResult
    func triggerCellularShortcut(_ action: CellularShortcutAction) -> Bool {
#if targetEnvironment(simulator)
        cellularShortcutStatusMessage = AppLocalization.string(
            "Apple Shortcuts cellular actions require a physical iPhone."
        )
        return false
#else
        let shortcutName = cellularShortcutPreferences.effectiveShortcutName
        guard let url = CellularShortcutURLBuilder.runURL(shortcutName: shortcutName, action: action) else {
            cellularShortcutStatusMessage = AppLocalization.string(
                "Enter a valid Shortcut name in Cellular Quick Toggle settings."
            )
            return false
        }

        cellularShortcutStatusMessage = nil
        if action == .turnOff {
            pendingShortcutTurnOffResume = false
            beginCellularGuidanceBackgroundTask()
        } else if action == .turnOn && mobileDataGuidance == .turnBackOn {
            isRestoringMobileDataViaShortcut = true
        }

        UIApplication.shared.open(url) { [weak self] opened in
            guard !opened else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRestoringMobileDataViaShortcut = false
                self.cellularShortcutStatusMessage = AppLocalization.string(
                    "Apple Shortcuts could not be opened. Make sure the Shortcuts app is installed, or toggle Mobile Data in Control Center."
                )
            }
        }
        return true
#endif
    }

    func handleCellularShortcutCallback(_ callback: CellularShortcutCallback) {
        shortcutSettleTask?.cancel()
        shortcutSettleTask = nil

        switch callback {
        case .completed(let action):
            lastVerifiedShortcutDate = .now
            cellularShortcutStatusMessage = nil
            switch action {
            case .turnOff:
                guard mobileDataGuidance == .turnOff,
                      pendingSession != nil,
                      !workerIsRunning
                else { return }
                if activeSessionUsesBuiltInVPN {
                    needsFreshBuiltInTunnelAfterCellularOff = true
                }
                // Wait until Roam Control finishes returning to `.active` foreground before
                // starting/probing; `onOpenURL` can fire slightly before scene activation.
                if UIApplication.shared.applicationState != .active {
                    pendingShortcutTurnOffResume = true
                    return
                }
                scheduleForegroundTunnelStartAfterShortcutTurnOff()
            case .turnOn:
                isRestoringMobileDataViaShortcut = false
                if mobileDataGuidance == .turnBackOn, isCellularPathSatisfied {
                    completeTurnBackOnAfterCellularRestored()
                }
            case .toggle:
                isRestoringMobileDataViaShortcut = false
            }

        case .cancelled:
            isRestoringMobileDataViaShortcut = false
            cellularShortcutStatusMessage = AppLocalization.string(
                "Shortcut was cancelled. Try again or toggle Mobile Data in Control Center."
            )

        case .failed(let errorMessage):
            isRestoringMobileDataViaShortcut = false
            if let errorMessage, !errorMessage.isEmpty {
                cellularShortcutStatusMessage = AppLocalization.format(
                    "Shortcut could not run (%@). Confirm \"%@\" is installed in Apple Shortcuts, or toggle Mobile Data in Control Center.",
                    errorMessage,
                    BiDiIsolation.isolateLTR(cellularShortcutPreferences.effectiveShortcutName)
                )
            } else {
                cellularShortcutStatusMessage = AppLocalization.format(
                    "Shortcut \"%@\" could not run. Install it from Cellular Quick Toggle settings, or toggle Mobile Data in Control Center.",
                    BiDiIsolation.isolateLTR(cellularShortcutPreferences.effectiveShortcutName)
                )
            }
        }
    }

    func confirmMobileDataIsOff() {
        guard mobileDataGuidance == .turnOff, pendingSession != nil else { return }
        automaticDiscoveryTask?.cancel()
        mobileDataDiscoveryLoopTask?.cancel()
        mobileDataDiscoveryLoopTask = nil

        if activeSessionUsesBuiltInVPN,
           (!builtInTunnel.isConnected || builtInTunnel.needsConfigurationUpdate)
        {
            startFreshBuiltInTunnelAfterCellularOff()
            return
        }

        isMobileDataStartupMode = true
        automaticDiscoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.automaticDiscoveryTask = nil
            self.startMobileDataDiscoveryLoop()
        }
    }

    func useMobileDataGuidance() {
        guard mobileDataGuidance == .connectionHelp, pendingSession != nil else { return }
        isMobileDataStartupMode = true
        needsFreshBuiltInTunnelAfterCellularOff = activeSessionUsesBuiltInVPN && !builtInTunnel.isConnected
        enterMobileDataGuidance(startDiscoveryImmediately: false)
    }

    func retryConnection() {
        guard mobileDataGuidance == .connectionHelp || mobileDataGuidance == .offlineNoWiFi,
              pendingSession != nil else { return }
        if mobileDataGuidance == .offlineNoWiFi {
            automaticDiscoveryTask?.cancel()
            mobileDataDiscoveryLoopTask?.cancel()
            mobileDataDiscoveryLoopTask = nil
            resolvedService = nil
            if activeSessionUsesBuiltInVPN && !builtInTunnel.isConnected {
                startBuiltInTunnelForPendingSession(restart: false, preserveMobileDataGuidance: true)
            } else {
                startMobileDataDiscoveryLoop()
            }
            return
        }
        mobileDataGuidance = nil
        resolvedService = nil
        if activeSessionUsesBuiltInVPN {
            if builtInTunnel.isConnected {
                beginDiscovery(showConnectionHelpIfUnavailable: true)
            } else {
                startBuiltInTunnelForPendingSession(restart: false)
            }
        } else {
            beginDiscovery(
                openExternalAppIfUnavailable: false,
                showConnectionHelpIfUnavailable: true
            )
        }
    }

    func appDidBecomeActive() {
        Task { @MainActor [weak self] in
            await self?.builtInTunnel.refresh()
        }

        // After returning from a third-party VPN app, run Stage 2 discovery + double-check.
        if
            !activeSessionUsesBuiltInVPN,
            phase == .startingTunnel,
            pendingSession != nil,
            !workerIsRunning
        {
            automaticDiscoveryTask?.cancel()
            automaticDiscoveryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                guard
                    !Task.isCancelled,
                    let self,
                    !self.activeSessionUsesBuiltInVPN,
                    self.pendingSession != nil,
                    self.phase == .startingTunnel,
                    !self.workerIsRunning
                else { return }
                self.automaticDiscoveryTask = nil
                if self.wifiPathStatusIsKnown,
                   !self.isWiFiPathSatisfied,
                   self.cellularPathStatusIsKnown,
                   self.isCellularPathSatisfied
                {
                    self.isMobileDataStartupMode = true
                    self.enterMobileDataGuidance(startDiscoveryImmediately: false)
                } else {
                    self.beginDiscovery(
                        openExternalAppIfUnavailable: false,
                        showConnectionHelpIfUnavailable: true
                    )
                }
            }
            return
        }

        if mobileDataGuidance == .turnBackOn {
            clearCellularReadyNotification()
            if isCellularPathSatisfied {
                completeTurnBackOnAfterCellularRestored()
                return
            }
            if CellularFlowAccelerationPolicy.shouldAutoTriggerRestoreShortcut(
                preferences: cellularShortcutPreferences,
                isShowingTurnBackOn: true,
                isCellularSatisfied: isCellularPathSatisfied,
                isAppActive: UIApplication.shared.applicationState == .active,
                alreadyTriggeredThisAttempt: hasTriggeredAutoRestoreShortcutThisAttempt
            ) {
                hasTriggeredAutoRestoreShortcutThisAttempt = true
                triggerCellularShortcut(.turnOn)
            }
            return
        }

        clearCellularReadyNotification()

        guard mobileDataGuidance == .turnOff || mobileDataGuidance == .offlineNoWiFi else { return }

        if mobileDataGuidance == .turnOff, pendingShortcutTurnOffResume {
            pendingShortcutTurnOffResume = false
            scheduleForegroundTunnelStartAfterShortcutTurnOff()
            return
        }

        if mobileDataGuidance == .turnOff,
           pendingSession != nil,
           !workerIsRunning,
           !isCellularPathSatisfied
        {
            if !activeSessionUsesBuiltInVPN {
                isMobileDataStartupMode = true
                if phase != .startingTunnel && phase != .verifyingTunnel && serviceProbeTask == nil {
                    startMobileDataDiscoveryLoop()
                }
                return
            }
            if builtInTunnel.isConnected && !builtInTunnel.needsConfigurationUpdate {
                needsFreshBuiltInTunnelAfterCellularOff = false
                isMobileDataStartupMode = true
                if phase != .startingTunnel && phase != .verifyingTunnel && serviceProbeTask == nil {
                    startMobileDataDiscoveryLoop()
                }
                return
            }
            if needsFreshBuiltInTunnelAfterCellularOff || !builtInTunnel.isConnected {
                startFreshBuiltInTunnelAfterCellularOff()
                return
            }
        }

        if !needsFreshBuiltInTunnelAfterCellularOff,
           phase != .startingTunnel,
           phase != .verifyingTunnel,
           serviceProbeTask == nil
        {
            startMobileDataDiscoveryLoop()
        }
    }

    func stop() {
        backgroundKeepAlive.stop()
        activeSessionReconnectTask?.cancel()
        activeSessionReconnectTask = nil
        isRecoveringConnection = false
        wasActiveBeforeUnexpectedEnd = false
        activeSessionReconnectAttempts = 0
        mobileDataGuidance = nil
        cellularShortcutStatusMessage = nil
        isRestoringMobileDataViaShortcut = false
        clearCellularReadyNotification()
        endCellularGuidanceBackgroundTask()
        switch phase {
        case .idle:
            return
        case .startingTunnel, .discovering, .verifyingTunnel:
            cancellationRequested = true
            cleanupDiscovery()
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
            phase = .idle
        case .connecting:
            cancellationRequested = true
            phase = .stopping
            if let activeSession {
                rc_location_session_cancel(activeSession)
            }
        case .active:
            cancellationRequested = true
            restorationStatus = "Stop requested; awaiting device response"
            restorationDisplayStartDate = .now
            phase = .stopping
            if let activeSession {
                rc_location_session_cancel(activeSession)
            }
        case .stopping:
            break
        case .failed:
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
            phase = .idle
        }
    }

    func reset() {
        stop()
        // Only ever stops Roam Control's own built-in VPN; third-party VPNs are untouched.
        builtInTunnel.stop()
        tunnelSelection.reset()
        activeSessionUsesBuiltInVPN = false
        activeSessionProvider = nil
        if !workerIsRunning {
            clearPendingSession()
            phase = .idle
        }
    }

    /// Strict teardown policy: closes Roam Control's own built-in VPN ONLY when this
    /// session used the built-in VPN. Third-party VPNs are never closed.
    private func closeBuiltInVPNIfUsedBySession() {
        let shouldClose = TunnelStopPolicy.shouldCloseBuiltInVPNAfterSession(
            sessionUsedBuiltInVPN: activeSessionUsesBuiltInVPN
        )
        activeSessionUsesBuiltInVPN = false
        activeSessionProvider = nil
        if shouldClose {
            builtInTunnel.stop()
        }
    }

    // MARK: - Stage 1: VPN Check & Activation

    private func beginBuiltInSessionStartup() {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning else { return }
        networkDecisionTask?.cancel()
        networkDecisionTask = nil

        if wifiPathStatusIsKnown && cellularPathStatusIsKnown {
            applyBuiltInCellularStartupDecision()
            return
        }

        phase = .startingTunnel
        networkDecisionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard
                !Task.isCancelled,
                let self,
                self.pendingSession != nil,
                !self.workerIsRunning
            else { return }
            self.networkDecisionTask = nil
            self.applyBuiltInCellularStartupDecision()
        }
#endif
    }

    private func applyBuiltInCellularStartupDecision() {
        let decision = BuiltInCellularStartupPolicy.decide(
            isWiFiSatisfied: wifiPathStatusIsKnown ? isWiFiPathSatisfied : true,
            isCellularSatisfied: cellularPathStatusIsKnown ? isCellularPathSatisfied : false,
            tunnelStartedWhileCellularActive: builtInTunnelStartedWhileCellularActive,
            tunnelCurrentlyConnected: builtInTunnel.isConnected && !builtInTunnel.needsConfigurationUpdate
        )
        switch decision {
        case .startTunnelImmediately:
            startBuiltInTunnelForPendingSession(restart: false, preserveMobileDataGuidance: false)
        case .connectTunnelBeforeCellularOff:
            // Connect built-in VPN FIRST while 4G/5G provides an active path so iOS
            // `nesessionmanager` brings up `utun` cleanly (~0.3s), then prompt cellular off
            // while keeping the connected tunnel alive.
            isMobileDataStartupMode = true
            needsFreshBuiltInTunnelAfterCellularOff = false
            startBuiltInTunnelForPendingSession(
                restart: false,
                preserveMobileDataGuidance: false,
                enterCellularOffImmediatelyAfterConnect: true
            )
        case .promptCellularOffReusingConnectedTunnel:
            isMobileDataStartupMode = true
            needsFreshBuiltInTunnelAfterCellularOff = false
            enterMobileDataGuidance(startDiscoveryImmediately: false)
        }
    }

    private func scheduleForegroundTunnelStartAfterShortcutTurnOff() {
        shortcutSettleTask?.cancel()
        shortcutSettleTask = Task { @MainActor [weak self] in
            // Give iOS a brief moment to finish foreground scene activation and flush the
            // cellular interface teardown before probing or starting the tunnel.
            try? await Task.sleep(for: .milliseconds(350))
            guard
                !Task.isCancelled,
                let self,
                self.mobileDataGuidance == .turnOff,
                self.pendingSession != nil,
                !self.workerIsRunning
            else { return }
            self.shortcutSettleTask = nil
            if !self.isCellularPathSatisfied {
                if self.activeSessionUsesBuiltInVPN {
                    self.startFreshBuiltInTunnelAfterCellularOff()
                } else {
                    self.isMobileDataStartupMode = true
                    self.startMobileDataDiscoveryLoop()
                }
            } else {
                // Wait one more brief window in case NWPathMonitor lags behind Shortcuts.
                try? await Task.sleep(for: .milliseconds(500))
                guard
                    !Task.isCancelled,
                    self.mobileDataGuidance == .turnOff,
                    self.pendingSession != nil,
                    !self.workerIsRunning
                else { return }
                if !self.isCellularPathSatisfied {
                    if self.activeSessionUsesBuiltInVPN {
                        self.startFreshBuiltInTunnelAfterCellularOff()
                    } else {
                        self.isMobileDataStartupMode = true
                        self.startMobileDataDiscoveryLoop()
                    }
                } else if self.phase != .startingTunnel && self.phase != .verifyingTunnel {
                    self.startMobileDataDiscoveryLoop()
                }
            }
        }
    }

    /// Invoked once cellular data switches OFF (or when the user taps Continue):
    /// reuses the already-connected built-in VPN `utun` directly when offline (avoiding
    /// iOS `nesessionmanager` stalling cold-starts with zero active physical paths), and
    /// only invokes `startVPNTunnel()` if the tunnel is not currently connected.
    private func startFreshBuiltInTunnelAfterCellularOff() {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning, activeSessionUsesBuiltInVPN else { return }
        guard phase != .startingTunnel else { return }
        needsFreshBuiltInTunnelAfterCellularOff = false
        pendingShortcutTurnOffResume = false

        if builtInTunnel.isConnected && !builtInTunnel.needsConfigurationUpdate {
            isMobileDataStartupMode = true
            phase = .discovering
            startMobileDataDiscoveryLoop()
            return
        }

        startedTunnelWhileInactive = (UIApplication.shared.applicationState != .active)
        startBuiltInTunnelForPendingSession(restart: false, preserveMobileDataGuidance: true)
#endif
    }

    private func startBuiltInTunnelForPendingSession(
        restart: Bool,
        preserveMobileDataGuidance: Bool = false,
        enterCellularOffImmediatelyAfterConnect: Bool = false
    ) {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning else { return }
        cleanupDiscovery()
        if !preserveMobileDataGuidance {
            mobileDataGuidance = nil
        }
        tunnelStartupTask?.cancel()
        phase = .startingTunnel

        tunnelStartupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let connected = restart
                ? await self.builtInTunnel.restartForSession()
                : await self.builtInTunnel.ensureConnectedForSession()
            guard
                !Task.isCancelled,
                self.pendingSession != nil,
                !self.workerIsRunning,
                self.phase == .startingTunnel
            else { return }

            self.tunnelStartupTask = nil
            // Stage 1 check: verify the built-in VPN actually reached and stayed .connected.
            guard connected, self.builtInTunnel.isConnected else {
                // If an opportunistic startup while Control Center (`.inactive`) was open
                // could not finish, seamlessly retry once Roam Control becomes `.active` instead
                // of terminating the pending session immediately.
                if self.startedTunnelWhileInactive,
                   preserveMobileDataGuidance,
                   self.mobileDataGuidance == .turnOff
                {
                    self.startedTunnelWhileInactive = false
                    self.needsFreshBuiltInTunnelAfterCellularOff = true
                    self.phase = .discovering
                    if UIApplication.shared.applicationState == .active {
                        self.startFreshBuiltInTunnelAfterCellularOff()
                    }
                    return
                }
                self.startedTunnelWhileInactive = false
                let reason: String
                if !self.isWiFiPathSatisfied && !self.isCellularPathSatisfied {
                    reason = "iOS cannot start the built-in VPN while completely offline. Turn Mobile Data back on first, then tap Start — Roam Control will connect the VPN before switching data off."
                } else {
                    reason = self.builtInTunnel.lastError
                        ?? "Roam Control could not start its built-in VPN tunnel."
                }
                self.tunnelSelection.markFailed(.builtIn, reason: reason)
                self.fail(reason)
                return
            }
            self.startedTunnelWhileInactive = false
            self.builtInTunnelStartedWhileCellularActive = !self.isWiFiPathSatisfied && self.isCellularPathSatisfied
            if enterCellularOffImmediatelyAfterConnect,
               !self.isWiFiPathSatisfied,
               self.isCellularPathSatisfied
            {
                self.isMobileDataStartupMode = true
                self.enterMobileDataGuidance(startDiscoveryImmediately: false)
            } else if preserveMobileDataGuidance,
               self.mobileDataGuidance == .turnOff || self.mobileDataGuidance == .offlineNoWiFi
            {
                self.isMobileDataStartupMode = true
                self.startMobileDataDiscoveryLoop()
            } else {
                self.routeDiscoveryAfterBuiltInTunnelConnected()
            }
        }
#endif
    }

    private func startExternalTunnelForPendingSession(_ provider: TunnelProviderChoice) {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning else { return }
        cleanupDiscovery()
        mobileDataGuidance = nil
        tunnelStartupTask?.cancel()
        phase = .startingTunnel

        tunnelStartupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.builtInTunnel.refresh()
            // Ensure our own built-in VPN is not occupying the Device VPN slot when
            // the user explicitly chose a third-party VPN.
            if self.builtInTunnel.isConnected {
                self.builtInTunnel.stop()
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard
                !Task.isCancelled,
                self.pendingSession != nil,
                !self.workerIsRunning,
                self.phase == .startingTunnel
            else { return }

            self.tunnelStartupTask = nil
            // On cellular-only networks (no Wi-Fi), iOS blocks 10.7.0.1 reflection over
            // third-party proxy VIFs while cellular data is active. Keep the third-party VPN
            // connected and guide the user through the 3-step cellular-off flow.
            if self.wifiPathStatusIsKnown,
               !self.isWiFiPathSatisfied,
               self.cellularPathStatusIsKnown,
               self.isCellularPathSatisfied
            {
                self.isMobileDataStartupMode = true
                self.enterMobileDataGuidance(startDiscoveryImmediately: false)
                return
            }

            // Probe first in case the third-party VPN is already active and reflecting 10.7.0.1.
            let isOffline = self.wifiPathStatusIsKnown && !self.isWiFiPathSatisfied
                && self.cellularPathStatusIsKnown && !self.isCellularPathSatisfied
            let canLaunchApp = !isOffline && provider.startURL != nil
            self.beginDiscovery(
                openExternalAppIfUnavailable: canLaunchApp,
                showConnectionHelpIfUnavailable: !canLaunchApp
            )
        }
#endif
    }

    private func openExternalTunnelAppForPendingSession(_ provider: TunnelProviderChoice) {
#if !targetEnvironment(simulator)
        guard pendingSession != nil, !workerIsRunning else { return }
        guard let launchURL = provider.startURL else {
            mobileDataGuidance = .connectionHelp
            return
        }

        cleanupDiscovery()
        mobileDataGuidance = nil
        hasOpenedExternalAppThisAttempt = true
        phase = .startingTunnel

        UIApplication.shared.open(launchURL) { [weak self] opened in
            guard !opened else { return }
            Task { @MainActor in
                let message = "\(provider.shortTitle) is not installed. Install it or switch to Built-in VPN in Settings."
                self?.tunnelSelection.markFailed(provider, reason: message)
                self?.fail(message)
            }
        }
#endif
    }

    // MARK: - Stage 2: Discovery & Double-Check Verification

    private func showConnectionHelp() {
        guard pendingSession != nil, !workerIsRunning else { return }
        guard activeSessionUsesBuiltInVPN, !isMobileDataStartupMode, !hasRetriedTunnelThisAttempt else {
            mobileDataGuidance = .connectionHelp
            return
        }
        hasRetriedTunnelThisAttempt = true
        cleanupDiscovery()
        phase = .discovering
        mobileDataGuidance = nil
        tunnelRetryTask = Task { @MainActor [weak self] in
            for _ in 0..<8 {
                do { try await Task.sleep(for: .milliseconds(300)) }
                catch { return }
                guard let self, self.pendingSession != nil,
                      self.phase == .discovering, !self.workerIsRunning else { return }
                if UIApplication.shared.applicationState == .active, self.builtInTunnel.isConnected {
                    self.tunnelRetryTask = nil
                    self.resolvedService = nil
                    self.beginDiscovery(showConnectionHelpIfUnavailable: true)
                    return
                }
            }
            guard let self, self.pendingSession != nil, self.phase == .discovering else { return }
            self.tunnelRetryTask = nil
            self.mobileDataGuidance = .connectionHelp
        }
    }

    private func beginDiscovery(
        reportTimeout: Bool = true,
        openExternalAppIfUnavailable: Bool = false,
        showConnectionHelpIfUnavailable: Bool = false
    ) {
        cleanupDiscovery()
        sawNonMatchingService = false
        isDiscoveringServices = true
        phase = .discovering
        browser.delegate = self
        browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")

        if showConnectionHelpIfUnavailable {
            mobileDataGuidanceDelay = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard
                    !Task.isCancelled,
                    let self,
                    self.pendingSession != nil,
                    self.phase == .discovering,
                    !self.workerIsRunning,
                    self.resolvedService == nil
                else { return }
                self.showConnectionHelp()
            }
        }

        if openExternalAppIfUnavailable,
           let provider = activeSessionProvider,
           !provider.isBuiltIn,
           provider.startURL != nil,
           !hasOpenedExternalAppThisAttempt
        {
            externalAppLaunchDelayTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2.5))
                guard
                    !Task.isCancelled,
                    let self,
                    self.pendingSession != nil,
                    self.phase == .discovering,
                    !self.workerIsRunning,
                    self.resolvedService == nil
                else { return }
                self.externalAppLaunchDelayTask = nil
                self.openExternalTunnelAppForPendingSession(provider)
            }
        }

        if reportTimeout {
            let timeoutSeconds = isRecoveringConnection ? Self.recoveryDiscoveryTimeoutSeconds : 30
            discoveryTimeout = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                guard !Task.isCancelled, let self,
                      self.phase == .discovering || self.phase == .verifyingTunnel else { return }
                let provider = self.currentTunnelProvider
                let message: String
                if self.sawNonMatchingService {
                    message = provider.isBuiltIn
                        ? "Roam Control found an outdated device announcement. Restart the built-in VPN tunnel, then try again."
                        : "Roam Control found an outdated device announcement. Restart \(provider.shortTitle), then try again."
                } else {
                    message = provider.isBuiltIn
                        ? "Roam Control could not find this iPhone through the built-in VPN tunnel. Check that the tunnel is enabled and try again."
                        : "Roam Control could not verify 10.7.0.1 reflection through \(provider.shortTitle). Confirm it is connected with the reflection module enabled, or switch to Built-in VPN."
                }
                if
                    self.isRecoveringConnection,
                    !self.cancellationRequested,
                    self.pendingSession != nil,
                    self.activeSessionReconnectAttempts < Self.maxActiveSessionReconnectAttempts
                {
                    self.scheduleActiveSessionReconnect(after: message)
                } else {
                    self.tunnelSelection.markFailed(provider, reason: message)
                    self.fail(message)
                }
            }
        }
    }

    private func resolve(_ service: NetService) {
        service.delegate = self
        service.includesPeerToPeer = true
        service.schedule(in: .main, forMode: .common)
        service.resolve(withTimeout: 8)
        discoveredServices.append(service)
    }

    private func useResolvedService(_ service: NetService) {
        guard phase == .discovering else { return }
        guard service.port > 0, service.port <= Int(UInt16.max) else { return }
        guard
            let txtData = service.txtRecordData(),
            let identifierData = NetService.dictionary(fromTXTRecord: txtData)["identifier"],
            let authTagData = NetService.dictionary(fromTXTRecord: txtData)["authTag"]
        else { return }

        let identifier = String(decoding: identifierData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let authTag = String(decoding: authTagData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty, !authTag.isEmpty else { return }
        guard let pairingRecord = pendingSession?.pairingRecord else { return }

        let matchesPairedDevice = pairingRecord.withUnsafeBytes { recordBytes in
            guard let recordBaseAddress = recordBytes.bindMemory(to: UInt8.self).baseAddress else {
                return false
            }

            return identifier.withCString { serviceIdentifier in
                authTag.withCString { authTag in
                    rc_pairing_record_matches_service(
                        recordBaseAddress,
                        pairingRecord.count,
                        serviceIdentifier,
                        authTag
                    ) == 1
                }
            }
        }

        guard matchesPairedDevice else {
            sawNonMatchingService = true
            service.startMonitoring()
            return
        }

        guard serviceProbeTask == nil, serviceProbeRetryTask == nil else { return }
        verifyServiceIsReachable(RemotePairingService(
            port: UInt16(service.port),
            identifier: identifier,
            authTag: authTag
        ))
    }

    /// Stage 2 secondary verification before starting the native location engine:
    /// 1) Re-checks built-in VPN connection state (when in built-in mode).
    /// 2) Runs two consecutive interface-bound `rc_probe_peer_tcp("10.7.0.1", port)`
    ///    checks to confirm the tunnel is truly reflecting traffic to this iPhone.
    private func verifyServiceIsReachable(_ service: RemotePairingService) {
        guard
            phase == .discovering || phase == .verifyingTunnel,
            pendingSession != nil,
            serviceProbeTask == nil
        else { return }

        externalAppLaunchDelayTask?.cancel()
        externalAppLaunchDelayTask = nil
        serviceProbeAttemptCount += 1
        phase = .verifyingTunnel

        let usesBuiltIn = activeSessionUsesBuiltInVPN
        let timeoutMilliseconds = Self.serviceProbeTimeoutMilliseconds
        serviceProbeTask = Task { @MainActor [weak self] in
            guard let self else { return }

            if usesBuiltIn {
                if self.builtInTunnel.status == .invalid {
                    await self.builtInTunnel.refresh()
                }
                guard self.builtInTunnel.isConnected else {
                    self.serviceProbeTask = nil
                    self.handleServiceProbeResult(false, service: service)
                    return
                }
            }

            let reachable = await TunnelPeerProber.doubleCheckReachable(
                peerAddress: Self.tunnelPeerAddress,
                port: service.port,
                timeoutMilliseconds: timeoutMilliseconds
            )
            guard !Task.isCancelled else { return }
            self.serviceProbeTask = nil

            if reachable, usesBuiltIn, !self.builtInTunnel.isConnected {
                self.handleServiceProbeResult(false, service: service)
                return
            }

            self.handleServiceProbeResult(reachable, service: service)
        }
    }

    private func handleServiceProbeResult(
        _ reachable: Bool,
        service: RemotePairingService
    ) {
        guard phase == .verifyingTunnel || phase == .discovering, pendingSession != nil else { return }

        if reachable {
            serviceProbeAttemptCount = 0
            resolvedService = service
            mobileDataDiscoveryLoopTask?.cancel()
            mobileDataDiscoveryLoopTask = nil
            if mobileDataGuidance == .connectionHelp {
                mobileDataGuidance = nil
            }
            if let provider = activeSessionProvider {
                tunnelSelection.markVerified(provider)
            }
            cleanupDiscovery()
            submitLocationTask()
            return
        }

        if isRecoveringConnection {
            guard serviceProbeAttemptCount < 3 else {
                serviceProbeAttemptCount = 0
                let provider = currentTunnelProvider
                let message = provider.isBuiltIn
                    ? "Roam Control could not reach the iPhone through the local device tunnel."
                    : "Roam Control could not verify 10.7.0.1 reflection through \(provider.shortTitle). Confirm it is connected with the reflection module enabled, or switch to Built-in VPN."
                if
                    !cancellationRequested,
                    pendingSession != nil,
                    activeSessionReconnectAttempts < Self.maxActiveSessionReconnectAttempts
                {
                    scheduleActiveSessionReconnect(after: message)
                } else {
                    tunnelSelection.markFailed(provider, reason: message)
                    fail(message)
                }
                return
            }

            serviceProbeRetryTask?.cancel()
            serviceProbeRetryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, let self else { return }
                self.serviceProbeRetryTask = nil
                self.verifyServiceIsReachable(service)
            }
            return
        }

        if isMobileDataStartupMode {
            serviceProbeAttemptCount = 0
            phase = .discovering
            return
        }

        if activeSessionUsesBuiltInVPN {
            if !builtInTunnel.isConnected && !hasRetriedTunnelThisAttempt {
                serviceProbeAttemptCount = 0
                hasRetriedTunnelThisAttempt = true
                startBuiltInTunnelForPendingSession(restart: false)
                return
            }
        } else if let provider = activeSessionProvider,
                  provider.startURL != nil,
                  !hasOpenedExternalAppThisAttempt
        {
            serviceProbeAttemptCount = 0
            openExternalTunnelAppForPendingSession(provider)
            return
        }

        guard serviceProbeAttemptCount < 3 else {
            serviceProbeAttemptCount = 0
            phase = .discovering
            if let provider = activeSessionProvider {
                tunnelSelection.markFailed(
                    provider,
                    reason: "Secondary 10.7.0.1 tunnel verification did not pass through \(provider.shortTitle)."
                )
            }
            showConnectionHelp()
            return
        }

        serviceProbeRetryTask?.cancel()
        serviceProbeRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            self.serviceProbeRetryTask = nil
            self.verifyServiceIsReachable(service)
        }
    }

    // MARK: - Native Location Session

    private func submitLocationTask() {
        guard pendingSession != nil, resolvedService != nil else {
            fail("Roam Control could not prepare the selected location.")
            return
        }
        phase = .connecting
        observeLocationScheduler()
        // Scheduler observation never owns, delays or cancels the native worker.
        runNativeLocationSession()
    }

    private func observeLocationScheduler() {
        taskConfigurationStatus = BackgroundTaskIdentifier.configurationStatus(for: "location")
        taskRegistrationStatus = .notAttempted
        guard taskConfigurationStatus == .permitted,
              let prefix = BackgroundTaskIdentifier.prefix(for: "location") else {
            reportSchedulerObservationFailure()
            return
        }
        // Keep one successful registration per process; repeated sessions must not
        // accumulate handlers or register the same identifier twice.
        if schedulerRegistrationAccepted {
            taskRegistrationStatus = .accepted
            return
        }
        let identifier = "\(prefix).\(UUID().uuidString)"
        let wasRegistered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: identifier, using: .main
        ) { task in
            task.setTaskCompleted(success: true)
        }
        taskRegistrationStatus = wasRegistered ? .accepted : .rejected
        // No request is submitted: this build measures registration availability only.
        schedulerRegistrationAccepted = wasRegistered
        if !wasRegistered { reportSchedulerObservationFailure() }
    }

    private func reportSchedulerObservationFailure() {
        lastFailureStage = .schedulerRegistration
        lastFailureDisposition = .recoverable
        onRecoveryNeeded?(failureSnapshot(stage: .schedulerRegistration, disposition: .recoverable))
    }

    private func runNativeLocationSession() {
        guard let pendingSession, let resolvedService else {
            fail("Roam Control lost the location session details.")
            return
        }
        guard let session = rc_location_session_create() else {
            fail("Roam Control could not start its location engine.")
            return
        }

        let runIdentifier = UUID()
        activeRunIdentifier = runIdentifier
        activeSession = session
        workerIsRunning = true

        let sessionBits = UInt(bitPattern: session)
        let contextBits = UInt(bitPattern: Unmanaged.passRetained(self).toOpaque())
        let pairingRecord = pendingSession.pairingRecord
        let target = pendingSession.target
        let peerAddressString = Self.tunnelPeerAddress

        DispatchQueue.global(qos: .userInitiated).async {
            guard
                let session = OpaquePointer(bitPattern: sessionBits),
                let context = UnsafeMutableRawPointer(bitPattern: contextBits)
            else { return }

            var result = RCLocationResult()
            let returnCode = pairingRecord.withUnsafeBytes { recordBytes in
                guard let recordBaseAddress = recordBytes.bindMemory(to: UInt8.self).baseAddress else {
                    return Int32(-1)
                }

                return peerAddressString.withCString { peerAddress in
                    resolvedService.identifier.withCString { serviceIdentifier in
                        resolvedService.authTag.withCString { authTag in
                            rc_location_session_run(
                                session,
                                recordBaseAddress,
                                pairingRecord.count,
                                peerAddress,
                                resolvedService.port,
                                serviceIdentifier,
                                authTag,
                                target.latitude,
                                target.longitude,
                                locationStartedCallback,
                                context,
                                &result
                            )
                        }
                    }
                }
            }

            let outcome = NativeLocationOutcome(result: result, returnCode: returnCode)
            rc_location_result_destroy(&result)

            DispatchQueue.main.async {
                if let session = OpaquePointer(bitPattern: sessionBits) {
                    rc_location_session_destroy(session)
                }
                let coordinator = Unmanaged<LocalDeviceSessionCoordinator>
                    .fromOpaque(context)
                    .takeRetainedValue()
                coordinator.nativeLocationFinished(outcome, runIdentifier: runIdentifier)
            }
        }
    }

    fileprivate func nativeLocationStarted() {
        guard workerIsRunning, !cancellationRequested, let target = pendingSession?.target else { return }
        mobileDataDiscoveryLoopTask?.cancel()
        mobileDataDiscoveryLoopTask = nil
        wasActiveBeforeUnexpectedEnd = true
        isRecoveringConnection = false
        activeSessionReconnectAttempts = 0
        lastLocationWriteDate = .now
        lastLocationWriteError = nil
        backgroundKeepAlive.start()
        endCellularGuidanceBackgroundTask()
        let wasAwaitingCellularOff = (mobileDataGuidance == .turnOff)
        phase = .active(target)
        if wasAwaitingCellularOff {
            mobileDataGuidance = .turnBackOn
            cellularShortcutStatusMessage = nil
            deliverCellularReadyFeedback()
            if CellularFlowAccelerationPolicy.shouldAutoTriggerRestoreShortcut(
                preferences: cellularShortcutPreferences,
                isShowingTurnBackOn: true,
                isCellularSatisfied: isCellularPathSatisfied,
                isAppActive: UIApplication.shared.applicationState == .active,
                alreadyTriggeredThisAttempt: hasTriggeredAutoRestoreShortcutThisAttempt
            ) {
                hasTriggeredAutoRestoreShortcutThisAttempt = true
                triggerCellularShortcut(.turnOn)
            }
        } else if mobileDataGuidance == .offlineNoWiFi {
            mobileDataGuidance = nil
        }
    }

    private func nativeLocationFinished(
        _ outcome: NativeLocationOutcome,
        runIdentifier: UUID
    ) {
        guard activeRunIdentifier == runIdentifier else { return }

        backgroundKeepAlive.stop()
        activeRunIdentifier = nil
        activeSession = nil
        workerIsRunning = false

        if let pendingFailureMessage {
            self.pendingFailureMessage = nil
            isRecoveringConnection = false
            wasActiveBeforeUnexpectedEnd = false
            activeSessionReconnectAttempts = 0
            mobileDataGuidance = nil
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
            phase = .failed(pendingFailureMessage)
            return
        }

        if cancellationRequested {
            cancellationRequested = false
            isRecoveringConnection = false
            wasActiveBeforeUnexpectedEnd = false
            activeSessionReconnectAttempts = 0
            if case .failure(let message) = outcome,
               message != "The location session was stopped." {
                restorationStatus = "Stop not confirmed; real location unverified"
                clearPendingSession()
                closeBuiltInVPNIfUsedBySession()
                phase = .failed(message)
                return
            }
            if restorationDisplayStartDate != nil {
                restorationStatus = "Stop command acknowledged; real location reacquisition unverified"
            }
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
            finishCancelledLocationSession()
            return
        }

        switch outcome {
        case .success:
            isRecoveringConnection = false
            wasActiveBeforeUnexpectedEnd = false
            activeSessionReconnectAttempts = 0
            mobileDataGuidance = nil
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
            phase = .idle
        case .failure(let message):
            if wasActiveBeforeUnexpectedEnd {
                lastLocationWriteError = message
                if
                    !cancellationRequested,
                    pendingSession != nil,
                    isAutomaticallyReconnectableActiveDrop(message),
                    activeSessionReconnectAttempts < Self.maxActiveSessionReconnectAttempts
                {
                    scheduleActiveSessionReconnect(after: message)
                    return
                }

                isRecoveringConnection = false
                wasActiveBeforeUnexpectedEnd = false
                activeSessionReconnectAttempts = 0
                mobileDataGuidance = nil
                clearPendingSession()
                closeBuiltInVPNIfUsedBySession()
                phase = .failed(message)
                return
            }

            if isRecoverableTunnelConnectionFailure(message) {
                let stage = FailureStage.classify(message, fallback: .locationUnknown)
                lastFailureStage = stage
                lastFailureDisposition = .recoverable
                onRecoveryNeeded?(failureSnapshot(stage: stage, disposition: .recoverable))
                resolvedService = nil
                if isMobileDataStartupMode {
                    enterMobileDataGuidance()
                } else if activeSessionUsesBuiltInVPN {
                    if hasRetriedTunnelThisAttempt {
                        phase = .discovering
                        showConnectionHelp()
                    } else {
                        hasRetriedTunnelThisAttempt = true
                        startBuiltInTunnelForPendingSession(restart: true)
                    }
                } else if let provider = activeSessionProvider,
                          provider.startURL != nil,
                          !hasOpenedExternalAppThisAttempt
                {
                    openExternalTunnelAppForPendingSession(provider)
                } else {
                    phase = .discovering
                    showConnectionHelp()
                }
                return
            }

            mobileDataGuidance = nil
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
            phase = .failed(message)
        }
    }

    private func fail(_ message: String) {
        backgroundKeepAlive.stop()
        tunnelStartupTask?.cancel()
        tunnelStartupTask = nil
        activeSessionReconnectTask?.cancel()
        activeSessionReconnectTask = nil
        isRecoveringConnection = false
        wasActiveBeforeUnexpectedEnd = false
        activeSessionReconnectAttempts = 0
        mobileDataGuidance = nil
        cellularShortcutStatusMessage = nil
        isRestoringMobileDataViaShortcut = false
        clearCellularReadyNotification()
        endCellularGuidanceBackgroundTask()
        cleanupDiscovery()

        if workerIsRunning, let activeSession {
            pendingFailureMessage = message
            rc_location_session_cancel(activeSession)
        } else {
            clearPendingSession()
            closeBuiltInVPNIfUsedBySession()
        }

        phase = .failed(message)
    }

    private func cleanupDiscovery() {
        tunnelRetryTask?.cancel()
        tunnelRetryTask = nil
        isDiscoveringServices = false
        cleanupServiceProbe()
        discoveryTimeout?.cancel()
        discoveryTimeout = nil
        mobileDataGuidanceDelay?.cancel()
        mobileDataGuidanceDelay = nil
        externalAppLaunchDelayTask?.cancel()
        externalAppLaunchDelayTask = nil
        browser.stop()

        for service in discoveredServices {
            service.stopMonitoring()
            service.stop()
            service.remove(from: .main, forMode: .common)
            service.delegate = nil
        }
        discoveredServices = []
    }

    private func cleanupServiceProbe() {
        serviceProbeTask?.cancel()
        serviceProbeTask = nil
        serviceProbeRetryTask?.cancel()
        serviceProbeRetryTask = nil
        serviceProbeAttemptCount = 0
    }

    private func clearPendingSession() {
        backgroundKeepAlive.stop()
        tunnelStartupTask?.cancel()
        tunnelStartupTask = nil
        activeSessionReconnectTask?.cancel()
        activeSessionReconnectTask = nil
        isRecoveringConnection = false
        wasActiveBeforeUnexpectedEnd = false
        activeSessionReconnectAttempts = 0
        automaticDiscoveryTask?.cancel()
        automaticDiscoveryTask = nil
        networkDecisionTask?.cancel()
        networkDecisionTask = nil
        mobileDataDiscoveryLoopTask?.cancel()
        mobileDataDiscoveryLoopTask = nil
        shortcutSettleTask?.cancel()
        shortcutSettleTask = nil
        endCellularGuidanceBackgroundTask()
        cleanupDiscovery()
        pendingSession = nil
        resolvedService = nil
        hasRetriedTunnelThisAttempt = false
        hasOpenedExternalAppThisAttempt = false
        needsFreshBuiltInTunnelAfterCellularOff = false
        isMobileDataStartupMode = false
        hasTriggeredAutoRestoreShortcutThisAttempt = false
        isRestoringMobileDataViaShortcut = false
        pendingShortcutTurnOffResume = false
        startedTunnelWhileInactive = false
    }

    private func scheduleActiveSessionReconnect(after message: String) {
        guard
            !cancellationRequested,
            pendingSession != nil,
            activeSessionReconnectAttempts < Self.maxActiveSessionReconnectAttempts
        else {
            fail(message)
            return
        }

        activeSessionReconnectAttempts += 1
        let stage = FailureStage.classify(message, fallback: .locationUnknown)
        lastFailureStage = stage
        lastFailureDisposition = .recoverable
        onRecoveryNeeded?(failureSnapshot(stage: stage, disposition: .recoverable))

        isRecoveringConnection = true
        resolvedService = nil
        mobileDataGuidance = nil
        cleanupDiscovery()
        phase = .discovering

        let backoffMilliseconds = activeSessionReconnectAttempts * 1_200
        activeSessionReconnectTask?.cancel()
        activeSessionReconnectTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(backoffMilliseconds))
            } catch {
                return
            }
            guard
                let self,
                !Task.isCancelled,
                !self.cancellationRequested,
                self.isRecoveringConnection,
                self.pendingSession != nil,
                !self.workerIsRunning
            else { return }
            self.activeSessionReconnectTask = nil

            if self.activeSessionUsesBuiltInVPN {
                await self.builtInTunnel.refresh()
                guard
                    !Task.isCancelled,
                    !self.cancellationRequested,
                    self.isRecoveringConnection,
                    self.pendingSession != nil,
                    !self.workerIsRunning
                else { return }

                if !self.builtInTunnel.isConnected {
                    let connected = await self.builtInTunnel.ensureConnectedForSession()
                    guard
                        !Task.isCancelled,
                        !self.cancellationRequested,
                        self.isRecoveringConnection,
                        self.pendingSession != nil,
                        !self.workerIsRunning
                    else { return }

                    guard connected, self.builtInTunnel.isConnected else {
                        let tunnelError = self.builtInTunnel.lastError
                            ?? "Roam Control could not start its built-in VPN tunnel."
                        if self.activeSessionReconnectAttempts < Self.maxActiveSessionReconnectAttempts {
                            self.scheduleActiveSessionReconnect(after: tunnelError)
                        } else {
                            self.tunnelSelection.markFailed(.builtIn, reason: tunnelError)
                            self.fail(tunnelError)
                        }
                        return
                    }
                }
            }

            self.beginDiscovery(
                reportTimeout: true,
                openExternalAppIfUnavailable: false,
                showConnectionHelpIfUnavailable: false
            )
        }
    }

    private func isAutomaticallyReconnectableActiveDrop(_ message: String) -> Bool {
        if message.localizedCaseInsensitiveContains("physical iPhone")
            || message.localizedCaseInsensitiveContains("entitlement")
            || message.localizedCaseInsensitiveContains("kept Roam Control's built-in VPN disabled")
            || message.localizedCaseInsensitiveContains("is not installed.")
        {
            return false
        }
        let stage = FailureStage.classify(message, fallback: .locationUnknown)
        switch stage {
        case .locationActiveWrite,
             .locationEngine,
             .vpnConnection,
             .tunnelCreation,
             .tunnelConnection,
             .tunnelSecurity,
             .serviceDirectory,
             .serviceHandshake,
             .locationService,
             .locationInitialWrite,
             .discovery:
            return true
        default:
            return false
        }
    }

    private func finishCancelledLocationSession() {
        let elapsed = restorationDisplayStartDate.map { Date.now.timeIntervalSince($0) } ?? .infinity
        restorationDisplayStartDate = nil
        let remaining = max(0, Self.minimumRestorationDisplayDuration - elapsed)

        guard remaining > 0 else {
            phase = .idle
            return
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard let self, !self.workerIsRunning, self.phase == .stopping else { return }
            self.phase = .idle
        }
    }

    private func isRecoverableTunnelConnectionFailure(_ message: String) -> Bool {
        message.localizedCaseInsensitiveContains("through the local device tunnel")
            || message.localizedCaseInsensitiveContains("make the iPhone connection available")
            || message.localizedCaseInsensitiveContains("open the secure device tunnel")
    }

    private func routeDiscoveryAfterBuiltInTunnelConnected() {
        networkDecisionTask?.cancel()
        networkDecisionTask = nil
        mobileDataGuidance = nil

        if wifiPathStatusIsKnown {
            if isWiFiPathSatisfied {
                beginDiscovery(showConnectionHelpIfUnavailable: true)
            } else {
                probeBrieflyBeforeMobileDataGuidance()
            }
            return
        }

        networkDecisionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard
                !Task.isCancelled,
                let self,
                self.pendingSession != nil,
                !self.workerIsRunning
            else { return }

            self.networkDecisionTask = nil
            if self.wifiPathStatusIsKnown, !self.isWiFiPathSatisfied {
                self.probeBrieflyBeforeMobileDataGuidance()
            } else {
                self.beginDiscovery(showConnectionHelpIfUnavailable: true)
            }
        }
    }

    /// Runs a quick local discovery check before showing "Turn Mobile Data Off",
    /// so devices that already have mobile data off (or already advertise
    /// `_remotepairing._tcp.`) connect directly without an unnecessary prompt.
    private func probeBrieflyBeforeMobileDataGuidance() {
        guard pendingSession != nil, !workerIsRunning else { return }
        isMobileDataStartupMode = true
        beginDiscovery(reportTimeout: false)
        networkDecisionTask?.cancel()
        networkDecisionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard
                !Task.isCancelled,
                let self,
                self.pendingSession != nil,
                !self.workerIsRunning,
                self.resolvedService == nil
            else { return }
            self.networkDecisionTask = nil
            // If Stage 2 verification is already in progress, give it time to complete.
            if self.phase == .verifyingTunnel || self.serviceProbeTask != nil {
                try? await Task.sleep(for: .seconds(3))
                guard
                    !Task.isCancelled,
                    self.pendingSession != nil,
                    !self.workerIsRunning,
                    self.resolvedService == nil
                else { return }
            }
            if self.phase == .discovering || self.phase == .verifyingTunnel {
                if self.cellularPathStatusIsKnown && !self.isCellularPathSatisfied {
                    self.enterOfflineNoWiFiGuidance()
                } else {
                    self.enterMobileDataGuidance()
                }
            }
        }
    }

    private func refreshNetworkScenario() {
        networkScenario = NetworkOperatingScenario.classify(
            wifiKnown: wifiPathStatusIsKnown,
            isWiFiSatisfied: isWiFiPathSatisfied,
            cellularKnown: cellularPathStatusIsKnown,
            isCellularSatisfied: isCellularPathSatisfied
        )
    }

    private func enterOfflineNoWiFiGuidance() {
        guard pendingSession != nil, !workerIsRunning else { return }
        cleanupDiscovery()
        phase = .discovering
        mobileDataGuidance = .offlineNoWiFi
        startMobileDataDiscoveryLoop()
    }

    private func enterMobileDataGuidance(startDiscoveryImmediately: Bool = true) {
        guard pendingSession != nil, !workerIsRunning else { return }
        cleanupDiscovery()
        phase = .discovering
        mobileDataGuidance = .turnOff
        cellularShortcutStatusMessage = nil
        isRestoringMobileDataViaShortcut = false
        beginCellularGuidanceBackgroundTask()
        prepareCellularReadyNotificationAuthorizationIfNeeded()
        if startDiscoveryImmediately {
            startMobileDataDiscoveryLoop()
        }
    }

    private func completeTurnBackOnAfterCellularRestored() {
        guard mobileDataGuidance == .turnBackOn else { return }
        isRestoringMobileDataViaShortcut = false
        cellularShortcutStatusMessage = nil
        clearCellularReadyNotification()
        endCellularGuidanceBackgroundTask()
        if cellularShortcutPreferences.readyFeedbackEnabled {
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(.success)
        }
        if let onTurnBackOnAutoCompleted {
            onTurnBackOnAutoCompleted()
        } else {
            mobileDataGuidance = nil
        }
    }

    private func beginCellularGuidanceBackgroundTask() {
        guard cellularGuidanceBackgroundTask == .invalid else { return }
        cellularGuidanceBackgroundTask = UIApplication.shared.beginBackgroundTask(
            withName: "Roam Control cellular startup"
        ) { [weak self] in
            Task { @MainActor [weak self] in
                self?.endCellularGuidanceBackgroundTask()
            }
        }
    }

    private func endCellularGuidanceBackgroundTask() {
        guard cellularGuidanceBackgroundTask != .invalid else { return }
        let taskID = cellularGuidanceBackgroundTask
        cellularGuidanceBackgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(taskID)
    }

    private func prepareCellularReadyNotificationAuthorizationIfNeeded() {
        guard cellularShortcutPreferences.readyFeedbackEnabled else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
        }
    }

    private func deliverCellularReadyFeedback() {
        guard cellularShortcutPreferences.readyFeedbackEnabled else { return }

        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)

        guard CellularFlowAccelerationPolicy.shouldPostReadyBannerNotification(
            wasAwaitingCellularOff: true,
            isAppActive: UIApplication.shared.applicationState == .active,
            readyFeedbackEnabled: cellularShortcutPreferences.readyFeedbackEnabled
        ) else { return }

        let content = UNMutableNotificationContent()
        content.title = AppLocalization.string("Location Ready — Restore Mobile Data")
        content.body = AppLocalization.string(
            "You can switch mobile data back on right now. Location simulation will continue over 5G."
        )
        content.sound = .default
        content.interruptionLevel = .active

        let request = UNNotificationRequest(
            identifier: Self.cellularReadyNotificationIdentifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    private func clearCellularReadyNotification() {
        let center = UNUserNotificationCenter.current()
        let ids = [Self.cellularReadyNotificationIdentifier]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private func startMobileDataDiscoveryLoop() {
        guard
            isMobileDataStartupMode,
            mobileDataGuidance == .turnOff || mobileDataGuidance == .offlineNoWiFi,
            pendingSession != nil,
            !workerIsRunning
        else { return }

        mobileDataDiscoveryLoopTask?.cancel()
        mobileDataDiscoveryLoopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard
                    let self,
                    self.isMobileDataStartupMode,
                    self.mobileDataGuidance == .turnOff || self.mobileDataGuidance == .offlineNoWiFi,
                    self.pendingSession != nil,
                    !self.workerIsRunning
                else { return }

                // Never cancel an active Stage 2 verification probe mid-flight.
                if self.phase == .verifyingTunnel || self.serviceProbeTask != nil {
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }

                self.resolvedService = nil
                self.beginDiscovery(reportTimeout: false)
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }
}

extension LocalDeviceSessionCoordinator: NetServiceBrowserDelegate, NetServiceDelegate {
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
            fail("Local Network access is required to find this iPhone.")
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            useResolvedService(sender)
        }
    }

    nonisolated func netService(_ sender: NetService, didUpdateTXTRecord data: Data) {
        MainActor.assumeIsolated {
            useResolvedService(sender)
        }
    }
}

private enum NativeLocationOutcome: Sendable {
    case success
    case failure(String)

    init(result: RCLocationResult, returnCode: Int32) {
        guard returnCode != 0 else {
            self = .success
            return
        }

        let message: String
        if let errorMessage = result.error_message {
            message = String(cString: errorMessage)
        } else {
            message = ""
        }
        self = .failure(message.isEmpty ? "The iPhone could not start the location session." : message)
    }
}

private let locationStartedCallback: RCLocationStartedCallback = { context in
    guard let context else { return }
    let contextBits = UInt(bitPattern: context)

    DispatchQueue.main.async {
        guard let context = UnsafeMutableRawPointer(bitPattern: contextBits) else { return }
        let coordinator = Unmanaged<LocalDeviceSessionCoordinator>
            .fromOpaque(context)
            .takeUnretainedValue()
        coordinator.nativeLocationStarted()
    }
}
