import CoreLocation
import Foundation
import Observation
import RoamPairingFFI
import UIKit
import UserNotifications

struct PairedDeviceDetails: Equatable, Sendable {
    let name: String
    let model: String
    let udid: String
}

enum OnDevicePairingPhase: Equatable {
    case idle
    case preparing
    case waitingForSettings
    case showingPIN(String)
    case storing
    case cancelling
    case success(PairedDeviceDetails)
    case failed(String)
}

@MainActor
@Observable
final class OnDevicePairingCoordinator {
    typealias RecordStore = @MainActor (Data, Data?) async throws -> PairingRecordSummary

    static let shared = OnDevicePairingCoordinator()
    private static let pairingNotificationPrefix = "com.roamcontrol.pairing."
    private static let pairingCodeNotificationIdentifier = "com.roamcontrol.pairing.code"
    private static let pairingCodeReminderNotificationIdentifier = "com.roamcontrol.pairing.code.reminder"
    private static let pairingCompletedNotificationIdentifier = "com.roamcontrol.pairing.completed"
    private static let pairingExpiredNotificationIdentifier = "com.roamcontrol.pairing.expired"
    private static let pairingSessionTimeoutSeconds = 180

    private(set) var phase: OnDevicePairingPhase = .idle {
        didSet {
            guard phase != oldValue else { return }
            if case .failed(let message) = phase {
                guard !terminalFailureReported else { return }
                terminalFailureReported = true
                let stage = schedulerFailureReason == nil
                    ? FailureStage.classify(message, fallback: .pairingUnknown) : .schedulerSubmission
                lastFailureStage = stage
                onFailure?(failureSnapshot(stage: stage))
            }
            onPhaseChange?(phase)
        }
    }

    private static var allPairingNotificationIdentifiers: [String] {
        [
            pairingCodeNotificationIdentifier,
            pairingCodeReminderNotificationIdentifier,
            pairingCompletedNotificationIdentifier,
            pairingExpiredNotificationIdentifier,
        ]
    }

    private(set) var lastActivePhaseBeforeExpiry: OnDevicePairingPhase = .idle
    private(set) var didExpirePairing = false
    private(set) var expiryRecoveryGuidance: String?
    private(set) var isNotificationAuthorizationDenied = false
    private(set) var isLocationKeepAliveDenied = false
    private(set) var lastFailureStage: FailureStage?
    private(set) var schedulerFailureReason: SchedulerFailureReason?
    private(set) var taskConfigurationStatus: BackgroundTaskConfigurationStatus = .notChecked
    private(set) var taskRegistrationStatus: BackgroundTaskRegistrationStatus = .notAttempted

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

    var onPhaseChange: ((OnDevicePairingPhase) -> Void)?
    var onOpenPairingRequested: (() -> Void)?

    private let publisher = PairingBonjourPublisher()
    private let backgroundKeepAlive = BackgroundLocationKeepAlive()
    private let permissionLocationManager = CLLocationManager()
    private var notificationDelegate: PairingNotificationCenterDelegate?
    private var activeSession: OpaquePointer?
    private var activeRunIdentifier: UUID?
    private var backgroundAssertion = UIBackgroundTaskIdentifier.invalid
    private var pairingTimeoutTask: Task<Void, Never>?
    private var pinNotificationTask: Task<Void, Never>?
    private var recordStore: RecordStore?
    private var cancellationRequested = false
    private var pendingFailureMessage: String?
    private var backgroundTaskFinished = true
    private var workerIsRunning = false
    private var storageIsRunning = false

    var isRunning: Bool {
        workerIsRunning || storageIsRunning || phase == .preparing
    }

    var isSupportingOSForOnDevicePairing: Bool {
        if #available(iOS 27.0, *) {
            return true
        } else {
            return false
        }
    }

    var isAvailableOnThisDevice: Bool {
#if targetEnvironment(simulator)
        false
#else
        isSupportingOSForOnDevicePairing
#endif
    }

    private init() {
        publisher.onPublished = { [weak self] in
            self?.advertisementDidPublish()
        }
        publisher.onFailure = { [weak self] in
            self?.advertisementDidFail()
        }
        let delegate = PairingNotificationCenterDelegate { [weak self] in
            Task { @MainActor in
                self?.onOpenPairingRequested?()
            }
        }
        notificationDelegate = delegate
        UNUserNotificationCenter.current().delegate = delegate
    }

    func prepareNotificationPermission() {
        if !isRunning {
            clearDeliveredStatusNotifications()
        }
        ensureNotificationAuthorization()
        prepareLocationKeepAliveAuthorization()
    }

    func handleAppDidBecomeActive() {
        clearDeliveredStatusNotifications()
        refreshNotificationAuthorizationStatus()
        refreshLocationKeepAliveAuthorizationStatus()
    }

    func start(storeRecord: @escaping RecordStore) {
        guard isAvailableOnThisDevice else {
            phase = .failed("On-device pairing needs your physical iPhone.")
            return
        }
        guard !isRunning else { return }

        terminalFailureReported = false
        lastActivePhaseBeforeExpiry = .idle
        didExpirePairing = false
        expiryRecoveryGuidance = nil
        lastFailureStage = nil
        schedulerFailureReason = nil
        taskConfigurationStatus = .notChecked
        taskRegistrationStatus = .notAttempted
        cancellationRequested = false
        pendingFailureMessage = nil
        recordStore = storeRecord
        phase = .preparing

        taskConfigurationStatus = BackgroundTaskIdentifier.configurationStatus(for: "pairing")

        // Pairing must not depend on BGTaskScheduler. SideStore may change the runtime
        // bundle identifier without changing the permitted BG task identifiers, and
        // Settings necessarily backgrounds the app during Pair with Host.
        requestNotificationPermissionIfNeeded()
        beginBackgroundAssertion()
        runNativePairing()
    }

    func cancel() {
        // The short secure-store operation must finish before another attempt can begin.
        guard !storageIsRunning else { return }
        didExpirePairing = false
        expiryRecoveryGuidance = nil
        clearPairingCodeNotification()
        guard isRunning else {
            phase = .idle
            return
        }

        cancellationRequested = true
        phase = .cancelling
        publisher.stop()

        if let activeSession {
            rc_remote_pairing_session_cancel(activeSession)
        }
        if !workerIsRunning {
            recordStore = nil
            phase = .idle
            finishBackgroundTask(success: false)
        }
    }

    func reset() {
        cancel()
        lastActivePhaseBeforeExpiry = .idle
        didExpirePairing = false
        expiryRecoveryGuidance = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.allPairingNotificationIdentifiers)
        center.removeDeliveredNotifications(withIdentifiers: Self.allPairingNotificationIdentifiers)
        if !isRunning {
            phase = .idle
        }
    }

    private func beginBackgroundAssertion() {
        backgroundTaskFinished = false
        let locationAuth = permissionLocationManager.authorizationStatus
        if locationAuth != .denied && locationAuth != .restricted {
            backgroundKeepAlive.start()
        }
        refreshLocationKeepAliveAuthorizationStatus()
        pairingTimeoutTask?.cancel()
        pairingTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.pairingSessionTimeoutSeconds))
            guard !Task.isCancelled else { return }
            self?.pairingTaskExpired()
        }
        backgroundAssertion = UIApplication.shared.beginBackgroundTask(withName: "Roam Control pairing") { [weak self] in
            Task { @MainActor in self?.handleSystemBackgroundAssertionExpiring() }
        }
    }

    private func handleSystemBackgroundAssertionExpiring() {
        guard !backgroundTaskFinished else { return }
        if backgroundKeepAlive.started {
            // CoreLocation keep-alive continues sustaining the process in the background;
            // release only the ~30s UIApplication assertion and keep pairing alive up to 3 minutes.
            endSystemBackgroundAssertionOnly()
        } else {
            pairingTaskExpired()
        }
    }

    private func runNativePairing() {
        guard let session = rc_remote_pairing_session_create() else {
            fail("Roam Control could not start its pairing engine.")
            return
        }

        let runIdentifier = UUID()
        activeRunIdentifier = runIdentifier
        activeSession = session
        workerIsRunning = true

        let sessionBits = UInt(bitPattern: session)
        let contextBits = UInt(bitPattern: Unmanaged.passRetained(self).toOpaque())

        DispatchQueue.global(qos: .userInitiated).async {
            guard
                let session = OpaquePointer(bitPattern: sessionBits),
                let context = UnsafeMutableRawPointer(bitPattern: contextBits)
            else { return }

            var result = RCRemotePairingResult()
            let returnCode = "Roam Control".withCString { hostName in
                "Mac17,7".withCString { hostModel in
                    rc_remote_pairing_session_run(
                        session,
                        hostName,
                        hostModel,
                        remotePairingReadyCallback,
                        remotePairingPINCallback,
                        context,
                        &result
                    )
                }
            }

            let outcome = NativePairingOutcome(result: result, returnCode: returnCode)
            rc_remote_pairing_result_destroy(&result)

            DispatchQueue.main.async {
                if let session = OpaquePointer(bitPattern: sessionBits) {
                    rc_remote_pairing_session_destroy(session)
                }
                let coordinator = Unmanaged<OnDevicePairingCoordinator>
                    .fromOpaque(context)
                    .takeRetainedValue()
                coordinator.nativePairingFinished(outcome, runIdentifier: runIdentifier)
            }
        }
    }

    fileprivate func publish(_ advertisement: PairingAdvertisement) {
        guard workerIsRunning, !cancellationRequested else { return }
        publisher.publish(advertisement)
    }

    fileprivate func presentPIN(_ pin: String) {
        guard workerIsRunning, !cancellationRequested else { return }
        phase = .showingPIN(pin)
        postPairingCodeNotification(pin: pin)
    }

    private func advertisementDidPublish() {
        guard workerIsRunning, !cancellationRequested else { return }
        phase = .waitingForSettings
    }

    private func advertisementDidFail() {
        guard workerIsRunning, !cancellationRequested else { return }
        fail(
            "Local Network access is required. Enable it in Settings › Apps › Roam Control, then try again."
        )
    }

    private func nativePairingFinished(
        _ outcome: NativePairingOutcome,
        runIdentifier: UUID
    ) {
        guard activeRunIdentifier == runIdentifier else { return }

        activeRunIdentifier = nil
        activeSession = nil
        workerIsRunning = false
        publisher.stop()
        clearPairingCodeNotification()

        if let pendingFailureMessage {
            self.pendingFailureMessage = nil
            recordStore = nil
            phase = .failed(pendingFailureMessage)
            finishBackgroundTask(success: false)
            return
        }

        if cancellationRequested {
            cancellationRequested = false
            recordStore = nil
            phase = .idle
            finishBackgroundTask(success: false)
            return
        }

        switch outcome {
        case .success(let record, let hostAltIRK, let device):
            storageIsRunning = true
            phase = .storing

            guard let recordStore else {
                storageIsRunning = false
                fail("Roam Control could not securely store the new pairing.")
                return
            }

            Task {
                defer { self.storageIsRunning = false }
                do {
                    _ = try await recordStore(record, hostAltIRK)
                    guard self.phase == .storing else { return }
                    self.recordStore = nil
                    self.phase = .success(device)
                    await self.postPairingCompletedNotification()
                    self.finishBackgroundTask(success: true)
                } catch {
                    guard self.phase == .storing else { return }
                    self.fail("Roam Control could not securely store the new pairing.")
                }
            }

        case .failure(let message):
            fail(message)
        }
    }

    private func pairingTaskExpired() {
        guard !backgroundTaskFinished else { return }
        switch phase {
        case .idle, .success, .failed, .cancelling:
            finishBackgroundTask(success: false)
            return
        case .preparing, .waitingForSettings, .showingPIN, .storing:
            break
        }

        let expiredPhase = phase
        let details = Self.expiryDetails(for: expiredPhase)
        lastActivePhaseBeforeExpiry = expiredPhase
        didExpirePairing = true
        expiryRecoveryGuidance = details.guidance
        cancellationRequested = false
        pendingFailureMessage = details.message
        if let activeSession {
            rc_remote_pairing_session_cancel(activeSession)
        }
        publisher.stop()
        recordStore = nil
        clearPairingCodeNotification()
        phase = .failed(details.message)
        lastFailureStage = .pairingExpired
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.postPairingExpiredNotification(body: details.notificationBody)
            self.finishBackgroundTask(success: false)
        }
    }

    static func formatNotificationPIN(_ pin: String) -> String {
        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        let grouped: String
        if trimmed.count == 6, trimmed.allSatisfy(\.isNumber) {
            grouped = "\(trimmed.prefix(3)) \(trimmed.suffix(3))"
        } else {
            grouped = trimmed
        }
        return BiDiIsolation.isolatePairingPIN(grouped)
    }

    static func expiryDetails(
        for phase: OnDevicePairingPhase
    ) -> (message: String, guidance: String, notificationBody: String) {
        switch phase {
        case .preparing:
            return (
                message: "Pairing timed out while preparing the local session. Return to Roam Control and try again.",
                guidance: "Keep Roam Control open until it says Ready in Settings, then switch to Settings → Privacy & Security → Developer Mode.",
                notificationBody: "Pairing expired while preparing. Open Roam Control to start again."
            )
        case .waitingForSettings:
            return (
                message: "Pairing timed out while waiting for Settings. Open Developer Mode first, then try pairing again.",
                guidance: "Open Settings → Privacy & Security → Developer Mode before starting pairing so you can tap Pair with Roam Control right away.",
                notificationBody: "Pairing expired while waiting for Settings. Return to Roam Control to try again."
            )
        case .showingPIN:
            return (
                message: "Pairing timed out before the code was confirmed in Settings. Return to Roam Control and try again with a new code.",
                guidance: "The previous code has expired. Start pairing again and enter the newly generated six-digit code in Settings.",
                notificationBody: "The pairing code expired before it was confirmed. Return to Roam Control for a new code."
            )
        case .storing:
            return (
                message: "Pairing timed out while saving the pairing keys. Return to Roam Control to check whether pairing completed or try again.",
                guidance: "If this iPhone still appears unpaired, start pairing again and keep Roam Control in the foreground until saving finishes.",
                notificationBody: "Pairing expired while saving keys. Return to Roam Control to check your pairing status."
            )
        case .idle, .cancelling, .success, .failed:
            return (
                message: "Pairing took too long. Return to Roam Control and try again.",
                guidance: "Open Settings → Privacy & Security → Developer Mode first, then start pairing again in Roam Control.",
                notificationBody: "Pairing timed out. Return to Roam Control and try again."
            )
        }
    }

    private func requestNotificationPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.allPairingNotificationIdentifiers)
        center.removeDeliveredNotifications(withIdentifiers: Self.allPairingNotificationIdentifiers)
        ensureNotificationAuthorization()
    }

    private func ensureNotificationAuthorization() {
        Task { @MainActor [weak self] in
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                let updated = await center.notificationSettings()
                self?.isNotificationAuthorizationDenied = Self.areBannersUnavailable(updated)
            } else {
                self?.isNotificationAuthorizationDenied = Self.areBannersUnavailable(settings)
            }
        }
    }

    private func refreshNotificationAuthorizationStatus() {
        Task { @MainActor [weak self] in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            self?.isNotificationAuthorizationDenied = Self.areBannersUnavailable(settings)
        }
    }

    private func prepareLocationKeepAliveAuthorization() {
        let status = permissionLocationManager.authorizationStatus
        switch status {
        case .notDetermined:
            permissionLocationManager.requestWhenInUseAuthorization()
            isLocationKeepAliveDenied = false
        case .denied, .restricted:
            isLocationKeepAliveDenied = true
        case .authorizedAlways, .authorizedWhenInUse:
            isLocationKeepAliveDenied = false
        @unknown default:
            isLocationKeepAliveDenied = false
        }
    }

    private func refreshLocationKeepAliveAuthorizationStatus() {
        let status = permissionLocationManager.authorizationStatus
        isLocationKeepAliveDenied = (status == .denied || status == .restricted)
    }

    private static func areBannersUnavailable(_ settings: UNNotificationSettings) -> Bool {
        if settings.authorizationStatus == .denied {
            return true
        }
        if settings.authorizationStatus == .authorized && settings.alertSetting == .disabled {
            return true
        }
        return false
    }

    private func clearPairingCodeNotification() {
        pinNotificationTask?.cancel()
        pinNotificationTask = nil
        let identifiers = [
            Self.pairingCodeNotificationIdentifier,
            Self.pairingCodeReminderNotificationIdentifier,
        ]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func clearDeliveredStatusNotifications() {
        var identifiers = [
            Self.pairingCompletedNotificationIdentifier,
            Self.pairingExpiredNotificationIdentifier,
        ]
        if case .showingPIN = phase {
            // Keep the active pairing code notification visible while waiting for confirmation.
        } else {
            identifiers.append(Self.pairingCodeNotificationIdentifier)
            identifiers.append(Self.pairingCodeReminderNotificationIdentifier)
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func postPairingCodeNotification(pin: String) {
        pinNotificationTask?.cancel()
        let formattedPIN = Self.formatNotificationPIN(pin)
        pinNotificationTask = Task { @MainActor [weak self] in
            // Wait briefly so iOS finishes dismissing the device unlock passcode sheet
            // (CoreAuthUI) and presents the 6-digit pairing code screen before the banner drops.
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, let self, self.phase == .showingPIN(pin) else { return }
            await Self.deliverNotification(
                identifier: Self.pairingCodeNotificationIdentifier,
                title: AppLocalization.format("Pairing Code: %@", formattedPIN),
                body: AppLocalization.string(
                    "Enter this six-digit code in Settings to finish pairing with Roam Control."
                )
            )

            try? await Task.sleep(for: .milliseconds(5_750))
            guard
                !Task.isCancelled,
                self.phase == .showingPIN(pin),
                UIApplication.shared.applicationState != .active
            else { return }
            await Self.deliverNotification(
                identifier: Self.pairingCodeReminderNotificationIdentifier,
                title: AppLocalization.format("Pairing Code: %@", formattedPIN),
                body: AppLocalization.string(
                    "Enter this six-digit code in Settings to finish pairing with Roam Control."
                )
            )
        }
    }

    private func postPairingCompletedNotification() async {
        guard UIApplication.shared.applicationState != .active else { return }
        await Self.deliverNotification(
            identifier: Self.pairingCompletedNotificationIdentifier,
            title: AppLocalization.string("Pairing Complete"),
            body: AppLocalization.string(
                "Roam Control saved your pairing record securely. Return to the app whenever you are ready."
            )
        )
    }

    private func postPairingExpiredNotification(body: String) async {
        guard UIApplication.shared.applicationState != .active else { return }
        await Self.deliverNotification(
            identifier: Self.pairingExpiredNotificationIdentifier,
            title: AppLocalization.string("Pairing Timed Out"),
            body: AppLocalization.string(body)
        )
    }

    private static func deliverNotification(
        identifier: String,
        title: String,
        body: String
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .active
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: nil
        )
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            UNUserNotificationCenter.current().add(request) { _ in
                continuation.resume()
            }
        }
    }

    private func fail(_ message: String) {
        if workerIsRunning, let activeSession {
            pendingFailureMessage = message
            rc_remote_pairing_session_cancel(activeSession)
        }
        publisher.stop()
        clearPairingCodeNotification()
        recordStore = nil
        phase = .failed(message)
        finishBackgroundTask(success: false)
    }

    private func finishBackgroundTask(success: Bool) {
        _ = success
        guard !backgroundTaskFinished else { return }
        backgroundTaskFinished = true
        pairingTimeoutTask?.cancel()
        pairingTimeoutTask = nil
        backgroundKeepAlive.stop()
        endSystemBackgroundAssertionOnly()
    }

    private func endSystemBackgroundAssertionOnly() {
        if backgroundAssertion != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundAssertion)
            backgroundAssertion = .invalid
        }
    }
}

fileprivate struct PairingAdvertisement: Sendable {
    let serviceIdentifier: String
    let port: Int32
    let textRecords: [String: Data]
}

private enum NativePairingOutcome: Sendable {
    case success(
        record: Data,
        hostAltIRK: Data?,
        device: PairedDeviceDetails
    )
    case failure(String)

    init(result: RCRemotePairingResult, returnCode: Int32) {
        guard returnCode == 0 else {
            let message = Self.string(from: result.error_message)
            self = .failure(message.isEmpty ? "The iPhone could not finish pairing." : message)
            return
        }

        guard
            let recordPointer = result.pairing_record,
            result.pairing_record_length > 0
        else {
            self = .failure("The pairing engine returned an empty record.")
            return
        }

        let record = Data(bytes: recordPointer, count: result.pairing_record_length)
        let hostAltIRK: Data?
        if let pointer = result.host_alt_irk, result.host_alt_irk_length > 0 {
            hostAltIRK = Data(bytes: pointer, count: result.host_alt_irk_length)
        } else {
            hostAltIRK = nil
        }

        self = .success(
            record: record,
            hostAltIRK: hostAltIRK,
            device: PairedDeviceDetails(
                name: Self.string(from: result.device_name),
                model: Self.string(from: result.device_model),
                udid: Self.string(from: result.device_udid)
            )
        )
    }

    private static func string(from pointer: UnsafeMutablePointer<CChar>?) -> String {
        guard let pointer else { return "" }
        return String(cString: pointer)
    }
}

private final class PairingNotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    let onOpenPairingRequested: @Sendable () -> Void

    init(onOpenPairingRequested: @escaping @Sendable () -> Void) {
        self.onOpenPairingRequested = onOpenPairingRequested
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let identifier = notification.request.identifier
        if identifier.hasPrefix("com.roamcontrol.pairing.") || identifier.hasPrefix("com.roamcontrol.cellular.") {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.identifier.hasPrefix("com.roamcontrol.pairing.") {
            onOpenPairingRequested()
        }
        completionHandler()
    }
}

@MainActor
private final class PairingBonjourPublisher: NSObject, NetServiceDelegate {
    var onPublished: (() -> Void)?
    var onFailure: (() -> Void)?

    private var service: NetService?

    func publish(_ advertisement: PairingAdvertisement) {
        stop()

        let service = NetService(
            domain: "",
            type: "_remotepairing-pairable-host._tcp.",
            name: advertisement.serviceIdentifier,
            port: advertisement.port
        )
        service.includesPeerToPeer = true
        service.delegate = self
        service.setTXTRecord(NetService.data(fromTXTRecord: advertisement.textRecords))
        service.schedule(in: .main, forMode: .common)
        service.publish()
        self.service = service
    }

    func stop() {
        service?.stop()
        service?.remove(from: .main, forMode: .common)
        service?.delegate = nil
        service = nil
    }

    nonisolated func netServiceDidPublish(_ sender: NetService) {
        MainActor.assumeIsolated {
            onPublished?()
        }
    }

    nonisolated func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        MainActor.assumeIsolated {
            onFailure?()
        }
    }
}

private let remotePairingReadyCallback: RCRemotePairingReadyCallback = {
    context,
    serviceIdentifier,
    port,
    keys,
    values,
    count in
    guard
        let context,
        let serviceIdentifier,
        let keys,
        let values
    else { return }

    var textRecords: [String: Data] = [:]
    for index in 0..<Int(count) {
        guard let key = keys[index], let value = values[index] else { continue }
        textRecords[String(cString: key)] = Data(String(cString: value).utf8)
    }

    let advertisement = PairingAdvertisement(
        serviceIdentifier: String(cString: serviceIdentifier),
        port: Int32(port),
        textRecords: textRecords
    )
    let contextBits = UInt(bitPattern: context)

    DispatchQueue.main.async {
        guard let context = UnsafeMutableRawPointer(bitPattern: contextBits) else { return }
        let coordinator = Unmanaged<OnDevicePairingCoordinator>
            .fromOpaque(context)
            .takeUnretainedValue()
        coordinator.publish(advertisement)
    }
}

private let remotePairingPINCallback: RCRemotePairingPINCallback = { context, pin in
    guard let context, let pin else { return }

    let value = String(cString: pin)
    let contextBits = UInt(bitPattern: context)
    DispatchQueue.main.async {
        guard let context = UnsafeMutableRawPointer(bitPattern: contextBits) else { return }
        let coordinator = Unmanaged<OnDevicePairingCoordinator>
            .fromOpaque(context)
            .takeUnretainedValue()
        coordinator.presentPIN(value)
    }
}
