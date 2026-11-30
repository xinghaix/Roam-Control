import NetworkExtension
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct BuiltInTunnelSettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var localAddressDraft = ""
    @State private var addressValidationMessage: String?
    @State private var didSaveAddress = false

    private var tunnel: BuiltInTunnelManager {
        appModel.deviceSession.builtInTunnel
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                tunnelStatusCard
                networkConfigurationCard
                vpnBehaviourCard
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("Built-in VPN Tunnel")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            localAddressDraft = tunnel.localAddress
            await tunnel.refresh()
        }
    }

    // MARK: - Cards

    private var tunnelStatusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: statusSymbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 30)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Built-in Local VPN")
                        .font(.headline)
                    Text(tunnel.localizedStatusTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(statusColor == .secondary ? .secondary : statusColor)
                }

                Spacer()

                if tunnel.isTransitioning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                detailRow(
                    AppLocalization.string("Peer Address"),
                    value: BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddressCIDR)
                )
                Divider()
                detailRow(
                    AppLocalization.string("Local Tunnel IP"),
                    value: BiDiIsolation.isolateLTR(tunnel.localAddress)
                )
                Divider()
                detailRow(
                    AppLocalization.string("Extension ID"),
                    value: BiDiIsolation.isolateLTR(tunnel.providerBundleIdentifier),
                    captionStyle: true
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            Button {
                Task { await toggleTunnel() }
            } label: {
                Label(
                    tunnel.isConnected
                        ? AppLocalization.string("Disconnect Built-in VPN")
                        : AppLocalization.string("Connect Built-in VPN"),
                    systemImage: tunnel.isConnected ? "stop.circle" : "play.circle.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(tunnel.isConnected ? .orange : .blue)
            .controlSize(.large)
            .disabled(tunnel.isTransitioning)

            if let error = tunnel.lastError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text(AppLocalization.string(error))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: .red)
            }

            Text("Roam Control starts this local-only VPN automatically when location simulation begins and disconnects it after real location is restored. Connecting manually keeps it active until you disconnect here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var networkConfigurationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Network Configuration", systemImage: "network")
                .font(.headline)
                .foregroundStyle(.indigo)

            TextField("", text: $localAddressDraft, prompt: Text(verbatim: "10.7.0.2/30"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.numbersAndPunctuation)
                .font(.body.monospaced())
                .environment(\.layoutDirection, .leftToRight)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .roamGlassSubcard(cornerRadius: 12)

            VStack(spacing: 10) {
                Button {
                    applyLocalAddress()
                } label: {
                    Text("Apply Local IP")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(localAddressDraft.trimmingCharacters(in: .whitespacesAndNewlines) == tunnel.localAddress)

                if tunnel.localAddress != BuiltInTunnelAddressValidator.defaultLocalAddress {
                    Button {
                        tunnel.resetLocalAddress()
                        localAddressDraft = tunnel.localAddress
                        addressValidationMessage = nil
                        didSaveAddress = true
                    } label: {
                        Text("Reset to Default (\(BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.defaultLocalAddress)))")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }

            if let addressValidationMessage {
                Text(addressValidationMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if didSaveAddress {
                Text("Saved. Reconnect the built-in VPN for the new local address to take effect.")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Only \(BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddressCIDR)) is routed into this virtual interface and reflected locally on-device. No internet traffic is proxied or sent off this iPhone.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var vpnBehaviourCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("VPN Behaviour & Signing", systemImage: "info.circle")
                .font(.headline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text("Activating Roam Control's built-in VPN uses iOS's Device VPN slot and will disconnect any other active Device VPN (such as proxy apps). Personal VPNs (for example IKEv2) can remain connected at the same time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                Text("Building and signing this app requires provisioning profiles with the Network Extension (packet-tunnel-provider) capability for both the main app and its tunnel extension.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - Helpers

    private func detailRow(_ title: String, value: String, captionStyle: Bool = false) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(captionStyle ? .caption.monospaced() : .subheadline.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(value)
                        .font(captionStyle ? .caption.monospaced() : .subheadline.monospaced())
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }

    private var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color.clear
        #endif
    }

    private var statusSymbol: String {
        switch tunnel.status {
        case .connected: "checkmark.shield.fill"
        case .connecting, .reasserting, .disconnecting: "arrow.triangle.2.circlepath"
        case .disconnected, .invalid: "shield.slash"
        @unknown default: "questionmark.circle"
        }
    }

    private var statusColor: Color {
        switch tunnel.status {
        case .connected: .green
        case .connecting, .reasserting, .disconnecting: .blue
        case .disconnected, .invalid: .secondary
        @unknown default: .secondary
        }
    }

    @MainActor
    private func toggleTunnel() async {
        if tunnel.isConnected {
            tunnel.stop()
        } else {
            _ = await tunnel.startManually()
        }
    }

    private func applyLocalAddress() {
        if tunnel.setLocalAddress(localAddressDraft) {
            localAddressDraft = tunnel.localAddress
            addressValidationMessage = nil
            didSaveAddress = true
        } else {
            didSaveAddress = false
            addressValidationMessage = AppLocalization.format(
                "Enter a valid non-loopback IPv4 CIDR address other than %@ (for example %@ or %@).",
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.defaultLocalAddress),
                BiDiIsolation.isolateLTR("10.7.1.1/32")
            )
        }
    }
}

#Preview {
    NavigationStack {
        BuiltInTunnelSettingsView()
            .environment(AppModel())
    }
}
