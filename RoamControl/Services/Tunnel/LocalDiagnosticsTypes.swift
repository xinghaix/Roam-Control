import Foundation

// Captured locally before callbacks or cleanup can change coordinator state.
// Only scheduler failures retain the bundle/plist environment; never error text.
struct FailureDiagnosticSnapshot: Sendable {
    let stage: FailureStage
    let disposition: FailureDisposition
    let schedulerReason: SchedulerFailureReason?
    let taskConfigurationStatus: BackgroundTaskConfigurationStatus?
    let taskRegistrationStatus: BackgroundTaskRegistrationStatus?
    let runtimeBundleIdentifier: String?
    let permittedBackgroundTasks: [String]?

    var isSchedulerFailure: Bool {
        stage == .schedulerRegistration || stage == .schedulerSubmission
    }

    init(
        stage: FailureStage,
        disposition: FailureDisposition = .terminal,
        schedulerReason: SchedulerFailureReason? = nil,
        taskConfigurationStatus: BackgroundTaskConfigurationStatus? = nil,
        taskRegistrationStatus: BackgroundTaskRegistrationStatus? = nil,
        runtimeBundleIdentifier: String? = Bundle.main.bundleIdentifier,
        permittedBackgroundTasks: [String]? = Bundle.main.object(
            forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers"
        ) as? [String]
    ) {
        self.stage = stage
        self.disposition = disposition
        let scheduler = stage == .schedulerRegistration || stage == .schedulerSubmission
        self.schedulerReason = scheduler ? schedulerReason : nil
        self.taskConfigurationStatus = scheduler ? taskConfigurationStatus : nil
        self.taskRegistrationStatus = scheduler ? taskRegistrationStatus : nil
        self.runtimeBundleIdentifier = scheduler ? runtimeBundleIdentifier : nil
        self.permittedBackgroundTasks = scheduler ? permittedBackgroundTasks : nil
    }
}

enum FailureContext: String, Sendable {
    case pairing, location, restoration
}

enum FailureStage: String, CaseIterable, Sendable {
    case pairingRecord
    case discovery
    case vpnConnection
    case pairVerification
    case tunnelCreation
    case tunnelConnection
    case tunnelSecurity
    case serviceDirectory
    case serviceHandshake
    case locationService
    case locationInitialWrite
    case locationActiveWrite
    case locationEngine
    case schedulerRegistration
    case schedulerSubmission
    case pairingAdvertisement
    case pairingConnection
    case pairingAuthentication
    case pairingExpired
    case pairingEngine
    case pairingStorage
    case pairingImport
    case pairingRead
    case locationPreparation
    case locationRestore
    case pairingUnknown
    case locationUnknown

    static func classify(_ message: String, fallback: FailureStage) -> FailureStage {
        switch message {
        case "The iPhone did not confirm stopping location simulation in time.",
             "Roam Control could not confirm stopping location simulation.": return .locationRestore
        case "Roam Control could not securely store the new pairing.": return .pairingStorage
        case "The saved pairing record could not be read.",
             "The saved pairing record is missing its device identity.",
             "The discovered device did not match the paired iPhone.": return .pairingRecord
        case "Roam Control could not identify this iPhone's pairing service.",
             "Roam Control found an outdated device announcement. Restart the built-in VPN tunnel, then try again.",
             "Roam Control could not find this iPhone through the built-in VPN tunnel. Check that the tunnel is enabled and try again.",
             "Local Network access is required to find this iPhone.": return .discovery
        case let value where value.hasPrefix("Roam Control found an outdated device announcement. Restart "),
             let value where value.hasPrefix("Roam Control could not verify 10.7.0.1 reflection through "): return .discovery
        case "The local device tunnel returned an invalid device address.",
             "The local device tunnel did not make the iPhone connection available in time.",
             "Roam Control could not reach the iPhone through the local device tunnel.",
             "Roam Control could not start its built-in VPN tunnel.",
             "Roam Control could not start its built-in VPN tunnel. Check VPN permission and signing profiles, then try again.",
             "The built-in VPN tunnel did not connect in time. Check VPN permission and signing profiles, then try again.",
             "iOS cannot start the built-in VPN while completely offline. Turn Mobile Data back on first, then tap Start — Roam Control will connect the VPN before switching data off.",
             "The built-in VPN tunnel disconnected while starting. Check VPN permission and signing profiles, then try again.",
             "iOS kept Roam Control's built-in VPN disabled. Enable it in Settings › General › VPN & Device Management › VPN, then try again.",
             "The built-in VPN configuration changed. Try starting again.",
             "iOS could not save the built-in VPN configuration. Allow VPN permission and verify that both the app and tunnel extension profiles include Packet Tunnel entitlement.",
             "A physical iPhone is required to start the built-in VPN tunnel.": return .vpnConnection
        case let value where value.hasSuffix("is not installed. Install it or switch to Built-in VPN in Settings."): return .vpnConnection
        case "The paired iPhone did not respond in time.",
             "The iPhone rejected the saved pairing session.",
             "Pairing verification took too long.",
             "The saved pairing is no longer valid. Reset Device Setup and pair again.",
             "The VPN tunnel is working, but iOS rejected the saved pairing record. Pair this iPhone again in Device Setup.": return .pairVerification
        case "The iPhone did not create its secure tunnel in time.",
             "The iPhone could not create its secure tunnel.": return .tunnelCreation
        case "The local device tunnel did not open the secure tunnel in time.",
             "Roam Control could not open the secure device tunnel.": return .tunnelConnection
        case "The encrypted device tunnel took too long to start.",
             "Roam Control could not secure the device tunnel.",
             "The iPhone returned an invalid tunnel address.",
             "The iPhone returned an invalid service address.": return .tunnelSecurity
        case "The iPhone's service directory took too long to respond.",
             "Roam Control could not open the iPhone's service directory.": return .serviceDirectory
        case "The iPhone's service handshake took too long.",
             "Roam Control could not complete the iPhone service handshake.": return .serviceHandshake
        case "The location service took too long to open.",
             "The iPhone did not make its location service available.",
             "The location service did not become ready in time.",
             "The iPhone's location service did not become ready.",
             "The location controls took too long to open.",
             "Roam Control could not open the iPhone's location controls.": return .locationService
        case "The iPhone did not accept the selected location.": return .locationInitialWrite
        case "The iPhone ended the active location session.",
             "Roam Control could not update the active location.": return .locationActiveWrite
        case "Roam Control could not start its device session.",
             "The location session stopped unexpectedly.",
             "Roam Control could not start its location engine.": return .locationEngine
        case "iOS could not prepare the location session. Close Roam Control, reopen it, and try again.",
             "iOS could not register the secure pairing task. Close Roam Control, reopen it, and try again.": return .schedulerRegistration
        case "iOS could not keep pairing active in the background. Keep Roam Control open and try again.": return .schedulerSubmission
        case "Local Network access is required. Enable it in Settings › Apps › Roam Control, then try again.": return .pairingAdvertisement
        case "Roam Control could not open a local pairing connection.",
             "Roam Control could not determine its pairing port.",
             "The iPhone could not connect to Roam Control.",
             "The iPhone ended the pairing connection. Start pairing again when you are ready.": return .pairingConnection
        case "The code was not accepted. Start pairing again and enter the new code.": return .pairingAuthentication
        case "Pairing took too long. Return to Roam Control and try again.",
             "Pairing timed out while preparing the local session. Return to Roam Control and try again.",
             "Pairing timed out while waiting for Settings. Open Developer Mode first, then try pairing again.",
             "Pairing timed out before the code was confirmed in Settings. Return to Roam Control and try again with a new code.",
             "Pairing timed out while saving the pairing keys. Return to Roam Control to check whether pairing completed or try again.": return .pairingExpired
        case "Roam Control could not start its pairing engine.",
             "The pairing engine returned an empty record.": return .pairingEngine
        default: return fallback
        }
    }
}

// Terminal means the current operation ended unsuccessfully; a later user retry may succeed.
enum FailureDisposition: String, Sendable {
    case terminal, recoverable
}

// Never serialize NSError's description, userInfo, domain or numeric code.
enum SchedulerFailureReason: String, Sendable {
    case unavailable, tooManyPendingRequests, notPermitted, immediateRunIneligible, unknown

    static func classify(_ error: Error) -> Self {
        let error = error as NSError
        guard error.domain == "BGTaskSchedulerErrorDomain" else { return .unknown }
        switch error.code {
        case 1: return .unavailable
        case 2: return .tooManyPendingRequests
        case 3: return .notPermitted
        case 4: return .immediateRunIneligible
        default: return .unknown
        }
    }

    var pairingGuidance: String {
        switch self {
        case .unavailable:
            "iOS background processing is unavailable. Check Background App Refresh for Roam Control in Settings, then try again."
        case .tooManyPendingRequests:
            "iOS has too many pending background tasks. Let other tasks finish, then return to Roam Control and try pairing again."
        case .notPermitted:
            "iOS did not permit the pairing background task. Copy Diagnostics from Connection Health so this installation can be checked."
        case .immediateRunIneligible:
            "iOS could not start pairing immediately under current system conditions. Keep Roam Control open and try again shortly."
        case .unknown:
            "iOS could not schedule pairing. Try again, and copy Diagnostics from Connection Health if it continues."
        }
    }
}
