import SwiftUI

struct MobileDataGuidanceView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let guidance: MobileDataGuidance
    let sessionPhase: DeviceSessionPhase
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
        .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 20 : 28)
        .padding(.top, 12)
        .padding(.bottom, 26)
        .frame(maxWidth: 520)
        .roamGlassCard(cornerRadius: RoamGlassTokens.modalCornerRadius)
    }

    private var content: some View {
        VStack(spacing: 22) {
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 38, height: 5)
                .accessibilityHidden(true)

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
                        width: dynamicTypeSize.isAccessibilitySize ? 68 : 82,
                        height: dynamicTypeSize.isAccessibilitySize ? 68 : 82
                    )

                Image(systemName: iconSymbol)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(spacing: 10) {
                Text(title)
                    .font(.title2.bold())

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if guidance == .connectionHelp {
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
                    Button("Restart Built-in VPN", action: onRestartOrOpenTunnel)
                        .buttonStyle(.bordered)

                    Button("I'm Using Mobile Data", action: onUseMobileData)
                        .buttonStyle(.bordered)
                } else {
                    if tunnelProvider.startURL != nil {
                        Button(
                            AppLocalization.format("Open %@", tunnelProvider.localizedShortTitle),
                            action: onRestartOrOpenTunnel
                        )
                        .buttonStyle(.bordered)
                    }

                    Button("Use Built-in VPN Instead", action: onSwitchToBuiltInVPN)
                        .buttonStyle(.bordered)
                }

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else if guidance == .offlineNoWiFi {
                HStack(spacing: 9) {
                    ProgressView()
                    Text(mobileDataDetectionStatusText)
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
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

                Button("Restart Built-in VPN", action: onRestartOrOpenTunnel)
                    .buttonStyle(.bordered)

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else if guidance == .turnOff {
                HStack(spacing: 9) {
                    ProgressView()
                    Text(mobileDataDetectionStatusText)
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .roamGlassSubcard(cornerRadius: 999)

                if let shortcutStatusMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(shortcutStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 12, tint: .orange)
                }

                if cellularShortcut.isConfiguredAndEnabled {
                    let isActivelyConnecting = sessionPhase == .startingTunnel
                        || sessionPhase == .verifyingTunnel
                        || sessionPhase == .connecting
                    Button(action: onTriggerTurnOffShortcut) {
                        Label("One-Tap Turn Off Mobile Data", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isActivelyConnecting)

                    HStack(spacing: 10) {
                        Button("Continue", action: onMobileDataOff)
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)

                        Button(action: onOpenShortcutSetup) {
                            Label("Shortcut Settings", systemImage: "slider.horizontal.3")
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    if cellularShortcut.readyFeedbackEnabled {
                        Label(
                            "Stay in Control Center for 1–2 seconds after toggling off — Roam Control vibrates and alerts you as soon as you can switch it back on.",
                            systemImage: "bell.badge.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Label(
                            "Roam Control should continue automatically. If it doesn't, tap Continue.",
                            systemImage: "checkmark.seal.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Button("Continue", action: onMobileDataOff)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)

                    Button(action: onOpenShortcutSetup) {
                        Label("Speed Up with One-Tap Shortcut", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button("Restart Built-in VPN", action: onRestartOrOpenTunnel)
                    .buttonStyle(.bordered)

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else {
                Label("Location is active", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)

                if isRestoringMobileDataViaShortcut {
                    HStack(spacing: 9) {
                        ProgressView()
                        Text("Restoring mobile data via Shortcut…")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .roamGlassSubcard(cornerRadius: 999)
                }

                if let shortcutStatusMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(shortcutStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 12, tint: .orange)
                }

                if cellularShortcut.isConfiguredAndEnabled {
                    Button(action: onTriggerTurnOnShortcut) {
                        Label("One-Tap Restore Mobile Data", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.large)

                    Button("Done", action: onDone)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .frame(maxWidth: .infinity)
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
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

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
            AppLocalization.string("Turn Mobile Data Off")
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
            if cellularShortcut.isConfiguredAndEnabled {
                return AppLocalization.string(
                    "Tap the one-tap shortcut below to briefly switch mobile data off, or toggle Mobile Data off in Control Center."
                )
            }
            return AppLocalization.string(
                "Swipe down Control Center and switch mobile data off briefly. Roam Control will start the built-in VPN immediately without leaving Control Center."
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
        case .turnOff: [.indigo, .blue]
        case .turnBackOn: [.green, .teal]
        }
    }

    private var iconSymbol: String {
        switch guidance {
        case .connectionHelp: "lock.shield.fill"
        case .offlineNoWiFi: "wifi.slash"
        case .turnOff: "antenna.radiowaves.left.and.right"
        case .turnBackOn: "checkmark"
        }
    }
}
