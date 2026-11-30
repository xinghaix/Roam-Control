import SwiftUI

struct MobileDataGuidanceView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let guidance: MobileDataGuidance
    let tunnelProvider: TunnelProviderChoice
    let onRestartOrOpenTunnel: () -> Void
    let onSwitchToBuiltInVPN: () -> Void
    let onRetry: () -> Void
    let onUseMobileData: () -> Void
    let onMobileDataOff: () -> Void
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
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .stroke(.white.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.24), radius: 28, y: 12)
    }

    private var content: some View {
        VStack(spacing: 22) {
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 38, height: 5)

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
                        Button("Open \(tunnelProvider.shortTitle)", action: onRestartOrOpenTunnel)
                            .buttonStyle(.bordered)
                    }

                    Button("Use Built-in VPN Instead", action: onSwitchToBuiltInVPN)
                        .buttonStyle(.bordered)
                }

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else if guidance == .turnOff {
                HStack(spacing: 9) {
                    ProgressView()
                    Text("Detecting this iPhone…")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(.thinMaterial, in: Capsule())

                Label(
                    "Roam Control should continue automatically. If it doesn't, tap Continue.",
                    systemImage: "checkmark.seal.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Button("Continue", action: onMobileDataOff)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)

                Button("Restart Built-in VPN", action: onRestartOrOpenTunnel)
                    .buttonStyle(.bordered)

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else {
                Label("Location is active", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)

                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var connectionHelpCaption: String {
        if tunnelProvider.isBuiltIn {
            return "Roam Control has not verified the built-in VPN tunnel yet."
        }
        return "Roam Control has not verified 10.7.0.1 reflection through \(tunnelProvider.shortTitle) yet."
    }

    private var title: String {
        switch guidance {
        case .connectionHelp:
            "Still Verifying VPN"
        case .turnOff:
            "Turn Mobile Data Off"
        case .turnBackOn:
            "Turn Mobile Data Back On"
        }
    }

    private var message: String {
        switch guidance {
        case .connectionHelp:
            if tunnelProvider.isBuiltIn {
                return "If you're on Wi‑Fi, try restarting the built-in VPN tunnel and retry. Choose mobile data only when you're actually using 4G or 5G."
            }
            return "Confirm \(tunnelProvider.shortTitle) is connected with 10.7.0.1 reflection enabled, then try again over Wi‑Fi, or switch back to Built-in VPN."
        case .turnOff:
            return "With the built-in VPN connected, switch mobile data off briefly, then return to Roam Control."
        case .turnBackOn:
            return "The secure location session is ready. You can restore mobile data now; location simulation will continue over 5G."
        }
    }

    private var iconColours: [Color] {
        switch guidance {
        case .connectionHelp: [.purple, .indigo]
        case .turnOff: [.indigo, .blue]
        case .turnBackOn: [.green, .teal]
        }
    }

    private var iconSymbol: String {
        switch guidance {
        case .connectionHelp: "lock.shield.fill"
        case .turnOff: "antenna.radiowaves.left.and.right"
        case .turnBackOn: "checkmark"
        }
    }
}
