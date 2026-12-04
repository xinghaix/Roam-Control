import Foundation

/// Persisted preferences for cellular-only acceleration (Plan A feedback + Plan B Shortcuts).
struct CellularShortcutPreferences: Codable, Equatable, Sendable {
    static let defaultShortcutName = "Roam Cellular Toggle"
    static let maximumShortcutNameLength = 120

    static let `default` = CellularShortcutPreferences(
        isEnabled: false,
        shortcutName: defaultShortcutName,
        autoRestoreWhenReady: false,
        readyFeedbackEnabled: true
    )

    var isEnabled: Bool
    var shortcutName: String
    var autoRestoreWhenReady: Bool
    var readyFeedbackEnabled: Bool

    init(
        isEnabled: Bool = false,
        shortcutName: String = CellularShortcutPreferences.defaultShortcutName,
        autoRestoreWhenReady: Bool = false,
        readyFeedbackEnabled: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.shortcutName = Self.sanitizedShortcutName(shortcutName)
        self.autoRestoreWhenReady = autoRestoreWhenReady
        self.readyFeedbackEnabled = readyFeedbackEnabled
    }

    var trimmedShortcutName: String {
        shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveShortcutName: String {
        let trimmed = trimmedShortcutName
        return trimmed.isEmpty ? Self.defaultShortcutName : trimmed
    }

    var isConfiguredAndEnabled: Bool {
        isEnabled && !trimmedShortcutName.isEmpty
    }

    mutating func setShortcutName(_ candidate: String) {
        shortcutName = Self.sanitizedShortcutName(candidate)
    }

    static func sanitizedShortcutName(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultShortcutName }
        if trimmed.count > maximumShortcutNameLength {
            return String(trimmed.prefix(maximumShortcutNameLength))
        }
        return trimmed
    }

    static func isValidShortcutName(_ rawValue: String) -> Bool {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= maximumShortcutNameLength
    }
}

/// Deterministic action passed as text input to the Apple Shortcut.
enum CellularShortcutAction: String, CaseIterable, Equatable, Sendable {
    case turnOff = "off"
    case turnOn = "on"
    case toggle = "toggle"
}

/// Parsed result returned to `roamcontrol://cellular-shortcut?...` via x-callback-url.
enum CellularShortcutCallback: Equatable, Sendable {
    case completed(CellularShortcutAction)
    case cancelled
    case failed(errorMessage: String?)

    static func parse(_ url: URL) -> CellularShortcutCallback? {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == CellularShortcutURLBuilder.callbackScheme
        else { return nil }

        let host = components.host?.lowercased() ?? ""
        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        guard host == CellularShortcutURLBuilder.callbackHost || path == CellularShortcutURLBuilder.callbackHost else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        let actionValue = queryItems
            .first(where: { $0.name.lowercased() == "action" })?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch actionValue {
        case CellularShortcutAction.turnOff.rawValue:
            return .completed(.turnOff)
        case CellularShortcutAction.turnOn.rawValue:
            return .completed(.turnOn)
        case CellularShortcutAction.toggle.rawValue:
            return .completed(.toggle)
        case "cancelled", "cancel":
            return .cancelled
        case "error", "failed":
            let message = queryItems
                .first(where: { $0.name.lowercased() == "errormessage" || $0.name.lowercased() == "error" })?
                .value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(errorMessage: (message?.isEmpty == false) ? message : nil)
        default:
            return nil
        }
    }
}

/// Builds Apple Shortcuts `x-callback-url` deep links and callback URLs for Roam Control.
enum CellularShortcutURLBuilder: Sendable {
    static let callbackScheme = "roamcontrol"
    static let callbackHost = "cellular-shortcut"
    static let bundledShortcutResourceName = "Roam Cellular Toggle"
    static let bundledShortcutFileExtension = "shortcut"
    static let shortcutsAppURL = URL(string: "shortcuts://")!
    static let createShortcutURL = URL(string: "shortcuts://create-shortcut")!

    static func callbackURL(action: String) -> URL {
        var components = URLComponents()
        components.scheme = callbackScheme
        components.host = callbackHost
        components.queryItems = [
            URLQueryItem(name: "action", value: action),
        ]
        return components.url ?? URL(string: "\(callbackScheme)://\(callbackHost)?action=\(action)")!
    }

    static func runURL(
        shortcutName: String,
        action: CellularShortcutAction
    ) -> URL? {
        let trimmed = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "x-callback-url"
        components.path = "/run-shortcut"
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: action.rawValue),
            URLQueryItem(name: "x-success", value: callbackURL(action: action.rawValue).absoluteString),
            URLQueryItem(name: "x-cancel", value: callbackURL(action: "cancelled").absoluteString),
            URLQueryItem(name: "x-error", value: callbackURL(action: "error").absoluteString),
        ]
        return components.url
    }
}

/// Pure policy decisions for Plan A (single-swipe Control Center flow, auto-dismiss, ready alerts)
/// and Plan B (optional auto-restore via Shortcuts).
enum CellularFlowAccelerationPolicy: Sendable {
    /// Starts the fresh built-in VPN immediately when cellular drops while the app is `.active`,
    /// or while Control Center overlays the app (`.inactive`) if the VPN profile is already saved.
    /// Never starts `NEVPNConnection` while `.background` (for example while Apple Shortcuts or
    /// Settings is in the foreground), because iOS `nesessionmanager` can stall background
    /// `startVPNTunnel()` calls and leave the tunnel wedged in `.connecting`.
    static func shouldStartFreshTunnelOnCellularDrop(
        isAppActive: Bool,
        isAppInactive: Bool,
        needsVPNConfigurationSave: Bool
    ) -> Bool {
        if isAppActive {
            return true
        }
        return isAppInactive && !needsVPNConfigurationSave
    }

    /// Automatically closes the "Turn Mobile Data Back On" guidance once cellular data returns.
    static func shouldAutoDismissTurnBackOn(
        isShowingTurnBackOn: Bool,
        isCellularSatisfied: Bool
    ) -> Bool {
        isShowingTurnBackOn && isCellularSatisfied
    }

    /// Posts a local notification banner when the session activates while Control Center,
    /// Settings, or Shortcuts is covering the app so the user can immediately restore cellular
    /// without leaving Control Center.
    static func shouldPostReadyBannerNotification(
        wasAwaitingCellularOff: Bool,
        isAppActive: Bool,
        readyFeedbackEnabled: Bool
    ) -> Bool {
        wasAwaitingCellularOff && !isAppActive && readyFeedbackEnabled
    }

    /// Automatically runs the configured turn-on Shortcut once the session becomes active in the
    /// foreground, if the user opted into auto-restore and it has not already fired this attempt.
    static func shouldAutoTriggerRestoreShortcut(
        preferences: CellularShortcutPreferences,
        isShowingTurnBackOn: Bool,
        isCellularSatisfied: Bool,
        isAppActive: Bool,
        alreadyTriggeredThisAttempt: Bool
    ) -> Bool {
        preferences.isConfiguredAndEnabled
            && preferences.autoRestoreWhenReady
            && isShowingTurnBackOn
            && !isCellularSatisfied
            && isAppActive
            && !alreadyTriggeredThisAttempt
    }
}

#if canImport(UIKit)
import UIKit

/// Prepares a clean temporary copy of the bundled Apple-signed `.shortcut` file and presents
/// the native iOS "Open in Shortcuts" interaction menu (falling back to the Share Sheet).
@MainActor
final class SignedShortcutInstaller: NSObject, UIDocumentInteractionControllerDelegate {
    static let shared = SignedShortcutInstaller()

    private var activeController: UIDocumentInteractionController?
    private var temporaryCopyURL: URL?

    var bundledShortcutURL: URL? {
        Bundle.main.url(
            forResource: CellularShortcutURLBuilder.bundledShortcutResourceName,
            withExtension: CellularShortcutURLBuilder.bundledShortcutFileExtension
        )
    }

    var canOpenShortcutsApp: Bool {
        UIApplication.shared.canOpenURL(CellularShortcutURLBuilder.shortcutsAppURL)
    }

    /// Presents Apple Shortcuts import UI for the bundled signed shortcut.
    /// Returns `true` if a system presentation sheet/menu was shown.
    @discardableResult
    func presentInstallSheet() -> Bool {
        guard let sourceURL = bundledShortcutURL else { return false }
        guard let presenter = Self.topViewController() else { return false }

        cleanupTemporaryCopy()

        let fileName = "\(CellularShortcutURLBuilder.bundledShortcutResourceName).\(CellularShortcutURLBuilder.bundledShortcutFileExtension)"
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RoamControlShortcut-\(UUID().uuidString)", isDirectory: true)
        let copyURL = tempDir.appendingPathComponent(fileName)

        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: sourceURL, to: copyURL)
            temporaryCopyURL = copyURL
        } catch {
            return false
        }

        let interaction = UIDocumentInteractionController(url: copyURL)
        interaction.delegate = self
        interaction.uti = "com.apple.shortcuts.workflow"
        activeController = interaction

        let anchorRect = CGRect(
            x: presenter.view.bounds.midX,
            y: presenter.view.bounds.maxY - 80,
            width: 1,
            height: 1
        )
        if interaction.presentOpenInMenu(from: anchorRect, in: presenter.view, animated: true) {
            return true
        }

        // Fallback to Share Sheet (also works on Simulator / when Open-In menu is unavailable).
        activeController = nil
        let activity = UIActivityViewController(activityItems: [copyURL], applicationActivities: nil)
        activity.completionWithItemsHandler = { [weak self] _, _, _, _ in
            Task { @MainActor in
                self?.cleanupTemporaryCopy()
            }
        }
        if let popover = activity.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = anchorRect
            popover.permittedArrowDirections = []
        }
        presenter.present(activity, animated: true)
        return true
    }

    nonisolated func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
        Task { @MainActor [weak self] in
            self?.activeController = nil
        }
    }

    nonisolated func documentInteractionController(
        _ controller: UIDocumentInteractionController,
        didEndSendingToApplication application: String?
    ) {
        Task { @MainActor [weak self] in
            // Allow Shortcuts a moment to finish copying the file before removing temp copy.
            try? await Task.sleep(for: .seconds(5))
            self?.cleanupTemporaryCopy()
        }
    }

    private func cleanupTemporaryCopy() {
        guard let copyURL = temporaryCopyURL else { return }
        temporaryCopyURL = nil
        let directory = copyURL.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: copyURL)
        if directory.lastPathComponent.hasPrefix("RoamControlShortcut-") {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        guard let root = scenes.first?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        else { return nil }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }
}
#endif
