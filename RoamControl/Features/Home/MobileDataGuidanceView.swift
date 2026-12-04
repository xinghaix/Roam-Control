import SwiftUI

struct MobileDataGuidanceView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let guidance: MobileDataGuidance
    let sessionPhase: DeviceSessionPhase
    let networkScenario: NetworkOperatingScenario
    let tunnelProvider: TunnelProviderChoice
    let cellularShortcut: CellularShortcutPreferences
    let shortcutStatusMessage: String?
    let isRestoringMobileDataViaShortcut: Bool
    let onRestartOrOpenTunnel: () -> Void
    let onSwitchToBuiltInVPN: () -> Void
    let onRetry: () -> Void
    let onUseMobileData: () -> Void
    let onMobileDataOff: () -> Void
    let onTriggerTurnOffShortcut: () -> Void
    let onTriggerTurnOnShortcut: () -> Void
    let onOpenShortcutSetup: () -> Void
    let onCancel: () -> Void
    let onDone: () -> Void

    private var isCellularAlreadyOffInTurnOffStage: Bool {
        guard guidance == .turnOff else { return false }
        if networkScenario == .offlineNoNetwork {
            return true
        }
        return sessionPhase == .startingTunnel
            || sessionPhase == .verifyingTunnel
            || sessionPhase == .connecting
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    content
                }
                .frame(maxHeight: 540)
            } else {
                content
            }
        }
        .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 20 : 24)
        .padding(.top, 12)
        .padding(.bottom, 22)
        .frame(maxWidth: 520)
        .roamGlassCard(cornerRadius: RoamGlassTokens.modalCornerRadius)
    }

    private var content: some View {
        VStack(spacing: 16) {
            headerBar

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: iconColours,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? 52 : 58,
                        height: dynamicTypeSize.isAccessibilitySize ? 52 : 58
                    )

                Image(systemName: iconSymbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(title)
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if guidance == .turnOff || guidance == .turnBackOn {
                cellularStepProgressBar
            }

            if guidance == .connectionHelp {
                connectionHelpActions
            } else if guidance == .offlineNoWiFi {
                offlineNoWiFiActions
            } else if guidance == .turnOff {
                turnOffActions
            } else {
                turnBackOnActions
            }
        }
    }

    // MARK: - Top Header Bar

    private var headerBar: some View {
        ZStack {
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 38, height: 5)
                .accessibilityHidden(true)

            if guidance == .turnOff || guidance == .offlineNoWiFi {
                HStack {
                    Spacer()
                    Menu {
                        if guidance == .turnOff {
                            Button(action: onMobileDataOff) {
                                Label("Continue Now", systemImage: "play.circle")
                            }
                        } else {
                            Button(action: onRetry) {
                                Label("Try Again", systemImage: "arrow.clockwise")
                            }
                        }

                        if tunnelProvider.isBuiltIn {
                            Button(action: onRestartOrOpenTunnel) {
                                Label("Restart Built-in VPN", systemImage: "arrow.triangle.2.circlepath")
                            }
                        } else {
                            if tunnelProvider.startURL != nil {
                                Button(action: onRestartOrOpenTunnel) {
                                    Label(
                                        AppLocalization.format("Open %@", tunnelProvider.localizedShortTitle),
                                        systemImage: "arrow.up.right.square"
                                    )
                                }
                            }
                            Button(action: onSwitchToBuiltInVPN) {
                                Label("Use Built-in VPN Instead", systemImage: "arrow.uturn.backward.circle")
                            }
                        }

                        Divider()

                        Button(action: onOpenShortcutSetup) {
                            Label("Shortcut Settings", systemImage: "wand.and.stars")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .background(Color.secondary.opacity(0.14), in: Circle())
                    }
                    .accessibilityLabel("More cellular options")
                }
            }
        }
        .frame(height: 32)
    }

    // MARK: - 3-Step Cellular Progress Bar

    private enum CellularStepState {
        case pending
        case active
        case activeLoading
        case completed
    }

    private var cellularStepProgressBar: some View {
        let step1State: CellularStepState
        let step2State: CellularStepState
        let step3State: CellularStepState

        if guidance == .turnBackOn {
            step1State = .completed
            step2State = .completed
            step3State = isRestoringMobileDataViaShortcut ? .activeLoading : .active
        } else if isCellularAlreadyOffInTurnOffStage {
            step1State = .completed
            step2State = .activeLoading
            step3State = .pending
        } else {
            step1State = .active
            step2State = .pending
            step3State = .pending
        }

        return HStack(spacing: 6) {
            stepBadge(
                number: 1,
                label: AppLocalization.string("Cellular Off"),
                state: step1State,
                activeColor: .blue
            )

            stepConnector(filled: step1State == .completed)

            stepBadge(
                number: 2,
                label: AppLocalization.string("Start Session"),
                state: step2State,
                activeColor: .indigo
            )

            stepConnector(filled: step2State == .completed)

            stepBadge(
                number: 3,
                label: AppLocalization.string("Restore 5G"),
                state: step3State,
                activeColor: .green
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .roamGlassSubcard(cornerRadius: 14)
    }

    private func stepBadge(
        number: Int,
        label: String,
        state: CellularStepState,
        activeColor: Color
    ) -> some View {
        VStack(spacing: 4) {
            ZStack {
                switch state {
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                case .activeLoading:
                    ProgressView()
                        .controlSize(.mini)
                        .tint(activeColor)
                case .active:
                    Text(verbatim: "\(number)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(activeColor, in: Circle())
                case .pending:
                    Text(verbatim: "\(number)")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Color.secondary.opacity(0.16), in: Circle())
                }
            }
            .frame(height: 20)

            Text(label)
                .font(.caption2.weight(state == .pending ? .regular : .semibold))
                .foregroundStyle(state == .pending ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func stepConnector(filled: Bool) -> some View {
        Capsule()
            .fill(filled ? Color.green.opacity(0.6) : Color.secondary.opacity(0.22))
            .frame(width: 16, height: 2)
            .padding(.bottom, 14)
            .accessibilityHidden(true)
    }

    // MARK: - State Action Sections

    @ViewBuilder
    private var connectionHelpActions: some View {
        Label(
            connectionHelpCaption,
            systemImage: "lock.shield"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)

        Button("Try Again", action: onRetry)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity)

        if tunnelProvider.isBuiltIn {
            HStack(spacing: 10) {
                Button("Restart Built-in VPN", action: onRestartOrOpenTunnel)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)

                Button("I'm Using Mobile Data", action: onUseMobileData)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
            }
        } else {
            if tunnelProvider.startURL != nil {
                Button(
                    AppLocalization.format("Open %@", tunnelProvider.localizedShortTitle),
                    action: onRestartOrOpenTunnel
                )
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 10) {
                Button("I'm Using Mobile Data", action: onUseMobileData)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)

                Button("Use Built-in VPN Instead", action: onSwitchToBuiltInVPN)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
            }
        }

        Button("Cancel", role: .cancel, action: onCancel)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var offlineNoWiFiActions: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(mobileDataDetectionStatusText)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .roamGlassSubcard(cornerRadius: 999)

        Label(
            "In offline mode, coordinates, Favourites, GPX, manual routes, and joystick all work locally without internet.",
            systemImage: "wifi.slash"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)

        Button("Try Again", action: onRetry)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity)

        Button("Cancel", role: .cancel, action: onCancel)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var turnOffActions: some View {
        if let shortcutStatusMessage {
            shortcutErrorBanner(shortcutStatusMessage)
        }

        if isCellularAlreadyOffInTurnOffStage {
            HStack(spacing: 9) {
                ProgressView()
                    .controlSize(.small)
                Text(mobileDataDetectionStatusText)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .roamGlassSubcard(cornerRadius: 14, tint: .indigo)
        } else if cellularShortcut.isConfiguredAndEnabled {
            Button(action: onTriggerTurnOffShortcut) {
                Label("One-Tap Turn Off Mobile Data", systemImage: "bolt.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else {
            Button(action: onOpenShortcutSetup) {
                Label("Speed Up with One-Tap Shortcut", systemImage: "wand.and.stars")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
            .controlSize(.large)
        }

        Button("Cancel", role: .cancel, action: onCancel)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
    }

    @ViewBuilder
    private var turnBackOnActions: some View {
        if let shortcutStatusMessage {
            shortcutErrorBanner(shortcutStatusMessage)
        }

        if isRestoringMobileDataViaShortcut {
            HStack(spacing: 9) {
                ProgressView()
                    .controlSize(.small)
                Text("Restoring mobile data via Shortcut…")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .roamGlassSubcard(cornerRadius: 14, tint: .green)

            Button("Done", action: onDone)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if cellularShortcut.isConfiguredAndEnabled {
            Button(action: onTriggerTurnOnShortcut) {
                Label("One-Tap Restore Mobile Data", systemImage: "bolt.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .controlSize(.large)

            Button("Done", action: onDone)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            Label(
                "Closes automatically as soon as 4G/5G reconnects.",
                systemImage: "checkmark.circle"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            Button("Done", action: onDone)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
        }
    }

    private func shortcutErrorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption)
                .foregroundStyle(.orange)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 12, tint: .orange)
    }

    // MARK: - Copy & Visual Tokens

    private var mobileDataDetectionStatusText: String {
        switch sessionPhase {
        case .startingTunnel:
            AppLocalization.string("Starting VPN Tunnel…")
        case .verifyingTunnel:
            AppLocalization.string("Verifying VPN Tunnel…")
        case .connecting:
            AppLocalization.string("Starting Location…")
        default:
            AppLocalization.string("Detecting this iPhone…")
        }
    }

    private var connectionHelpCaption: String {
        if tunnelProvider.isBuiltIn {
            return AppLocalization.string("Roam Control has not verified the built-in VPN tunnel yet.")
        }
        return AppLocalization.format(
            "Roam Control has not verified %@ reflection through %@ yet.",
            BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
            tunnelProvider.localizedShortTitle
        )
    }

    private var title: String {
        switch guidance {
        case .connectionHelp:
            AppLocalization.string("Still Verifying VPN")
        case .offlineNoWiFi:
            AppLocalization.string("Offline Local Connection")
        case .turnOff:
            isCellularAlreadyOffInTurnOffStage
                ? AppLocalization.string("Starting Local Session")
                : AppLocalization.string("Turn Mobile Data Off")
        case .turnBackOn:
            AppLocalization.string("Turn Mobile Data Back On")
        }
    }

    private var message: String {
        switch guidance {
        case .connectionHelp:
            if tunnelProvider.isBuiltIn {
                return AppLocalization.string(
                    "If you're on Wi‑Fi, try restarting the built-in VPN tunnel and retry. Choose mobile data only when you're actually using 4G or 5G."
                )
            }
            return AppLocalization.format(
                "Confirm %@ is connected with %@ reflection enabled, then try again over Wi‑Fi, or switch back to Built-in VPN.",
                tunnelProvider.localizedShortTitle,
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
            )
        case .offlineNoWiFi:
            return AppLocalization.string(
                "No Wi-Fi or cellular data is connected, but built-in VPN simulation still works offline. Keep the system Wi-Fi switch on (no router needed), or restart the built-in VPN."
            )
        case .turnOff:
            if isCellularAlreadyOffInTurnOffStage {
                if tunnelProvider.isBuiltIn {
                    return cellularShortcut.isConfiguredAndEnabled && cellularShortcut.autoRestoreWhenReady
                        ? AppLocalization.string("Mobile data is off. Connecting local VPN now — 5G will restore automatically once active.")
                        : AppLocalization.string("Mobile data is off. Connecting local VPN and activating simulated location…")
                }
                return cellularShortcut.isConfiguredAndEnabled && cellularShortcut.autoRestoreWhenReady
                    ? AppLocalization.format(
                        "Mobile data is off. Connecting through %@ now — 5G will restore automatically once active.",
                        tunnelProvider.localizedShortTitle
                    )
                    : AppLocalization.format(
                        "Mobile data is off. Connecting through %@ and activating simulated location…",
                        tunnelProvider.localizedShortTitle
                    )
            }
            if !tunnelProvider.isBuiltIn {
                if cellularShortcut.isConfiguredAndEnabled {
                    return cellularShortcut.autoRestoreWhenReady
                        ? AppLocalization.format(
                            "Keep %@ connected and tap below to briefly turn mobile data off. Roam Control will connect and restore 5G automatically.",
                            tunnelProvider.localizedShortTitle
                        )
                        : AppLocalization.format(
                            "Keep %@ connected and tap below to briefly turn mobile data off, or switch it off in Control Center.",
                            tunnelProvider.localizedShortTitle
                        )
                }
                return AppLocalization.format(
                    "Keep %@ connected, swipe down Control Center, and switch Mobile Data off for 1–2s until you feel the ready vibration.",
                    tunnelProvider.localizedShortTitle
                )
            }
            if cellularShortcut.isConfiguredAndEnabled {
                return cellularShortcut.autoRestoreWhenReady
                    ? AppLocalization.string("Tap below to briefly turn mobile data off. Roam Control will connect and restore 5G automatically.")
                    : AppLocalization.string("Tap the one-tap shortcut below to briefly switch mobile data off, or toggle Mobile Data off in Control Center.")
            }
            return AppLocalization.string(
                "Swipe down Control Center and switch Mobile Data off. Stay 1–2s until you feel the ready vibration."
            )
        case .turnBackOn:
            return AppLocalization.string(
                "The secure location session is ready. Restore mobile data now — location simulation will continue over 5G."
            )
        }
    }

    private var iconColours: [Color] {
        switch guidance {
        case .connectionHelp: [.purple, .indigo]
        case .offlineNoWiFi: [.orange, .indigo]
        case .turnOff:
            isCellularAlreadyOffInTurnOffStage ? [.indigo, .purple] : [.indigo, .blue]
        case .turnBackOn: [.green, .teal]
        }
    }

    private var iconSymbol: String {
        switch guidance {
        case .connectionHelp: "lock.shield.fill"
        case .offlineNoWiFi: "wifi.slash"
        case .turnOff:
            isCellularAlreadyOffInTurnOffStage ? "lock.shield.fill" : "antenna.radiowaves.left.and.right"
        case .turnBackOn: "checkmark"
        }
    }
}
