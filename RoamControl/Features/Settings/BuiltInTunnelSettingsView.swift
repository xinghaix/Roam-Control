import NetworkExtension
import SwiftUI

struct BuiltInTunnelSettingsView: View {
    @Environment(AppModel.self) private var appModel
    @State private var localAddressDraft = ""
    @State private var addressValidationMessage: String?
    @State private var didSaveAddress = false

    private var tunnel: BuiltInTunnelManager {
        appModel.deviceSession.builtInTunnel
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: statusSymbol)
                        .foregroundStyle(statusColor)
                        .frame(width: 22)
                    Text("Status")
                    Spacer()
                    if tunnel.isTransitioning {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(tunnel.statusTitle)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Peer Address", value: BuiltInTunnelAddressValidator.peerAddressCIDR)
                    .font(.subheadline)
                LabeledContent("Local Tunnel IP", value: tunnel.localAddress)
                    .font(.subheadline)
                LabeledContent("Extension ID", value: tunnel.providerBundleIdentifier)
                    .font(.caption.monospaced())

                Button {
                    Task { await toggleTunnel() }
                } label: {
                    Label(
                        tunnel.isConnected ? "Disconnect Built-in VPN" : "Connect Built-in VPN",
                        systemImage: tunnel.isConnected ? "stop.circle" : "play.circle.fill"
                    )
                }
                .disabled(tunnel.isTransitioning)

                if let error = tunnel.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Built-in Local VPN")
            } footer: {
                Text("Roam Control starts this local-only VPN automatically when location simulation begins and disconnects it after real location is restored. Connecting manually keeps it active until you disconnect here.")
            }

            Section {
                TextField("10.7.0.2/30", text: $localAddressDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                    .font(.body.monospaced())

                Button("Apply Local IP") {
                    applyLocalAddress()
                }
                .disabled(localAddressDraft.trimmingCharacters(in: .whitespacesAndNewlines) == tunnel.localAddress)

                if tunnel.localAddress != BuiltInTunnelAddressValidator.defaultLocalAddress {
                    Button("Reset to Default (10.7.0.2/30)") {
                        tunnel.resetLocalAddress()
                        localAddressDraft = tunnel.localAddress
                        addressValidationMessage = nil
                        didSaveAddress = true
                    }
                }

                if let addressValidationMessage {
                    Text(addressValidationMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if didSaveAddress {
                    Text("Saved. Reconnect the built-in VPN for the new local address to take effect.")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            } header: {
                Text("Network Configuration")
            } footer: {
                Text("Only 10.7.0.1/32 is routed into this virtual interface and reflected locally on-device. No internet traffic is proxied or sent off this iPhone.")
            }

            Section {
                Text("Activating Roam Control's built-in VPN uses iOS's Device VPN slot and will disconnect any other active Device VPN (such as proxy apps). Personal VPNs (for example IKEv2) can remain connected at the same time.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("Building and signing this app requires provisioning profiles with the Network Extension (packet-tunnel-provider) capability for both the main app and its tunnel extension.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("VPN Behaviour & Signing")
            }
        }
        .navigationTitle("Built-in VPN Tunnel")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            localAddressDraft = tunnel.localAddress
            await tunnel.refresh()
        }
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
            addressValidationMessage = "Enter a valid non-loopback IPv4 CIDR address other than 10.7.0.1 (for example 10.7.0.2/30 or 10.7.1.1/32)."
        }
    }
}

#Preview {
    NavigationStack {
        BuiltInTunnelSettingsView()
            .environment(AppModel())
    }
}
