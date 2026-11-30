import NetworkExtension
import SwiftUI
import UIKit

struct BuiltInTunnelSettingsView: View {
    @Environment(AppModel.self) private var appModel
    @State private var draftProvider: TunnelProviderChoice = .builtIn
    @State private var verifier = ConnectionDiagnosticsCoordinator()
    @State private var localAddressDraft = ""
    @State private var addressValidationMessage: String?
    @State private var didSaveAddress = false
    @State private var verificationResultMessage: String?

    private var tunnel: BuiltInTunnelManager {
        appModel.deviceSession.builtInTunnel
    }

    private var selectionStore: TunnelSelectionStore {
        appModel.deviceSession.tunnelSelection
    }

    var body: some View {
        Form {
            Section {
                Picker("VPN Provider", selection: $draftProvider) {
                    ForEach(TunnelProviderChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .disabled(selectionStore.verificationState.isVerifying || appModel.deviceSession.isBusy)

                Text(draftProvider.configurationGuidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let openTarget = draftProvider.startURL ?? draftProvider.appURL {
                    Button {
                        UIApplication.shared.open(openTarget) { opened in
                            guard !opened else { return }
                            Task { @MainActor in
                                verificationResultMessage = "\(draftProvider.shortTitle) could not be opened. Confirm it is installed or switch to Built-in VPN."
                            }
                        }
                    } label: {
                        Label("Open \(draftProvider.shortTitle)", systemImage: "arrow.up.right.square")
                    }
                }

                Button {
                    Task { await solidifyAndVerifySelection() }
                } label: {
                    HStack {
                        Label(saveAndVerifyButtonTitle, systemImage: "checkmark.shield.fill")
                        Spacer()
                        if selectionStore.verificationState.isVerifying {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(selectionStore.verificationState.isVerifying || appModel.deviceSession.isBusy)

                verificationStatusRow

                if let verificationResultMessage {
                    Text(verificationResultMessage)
                        .font(.caption)
                        .foregroundStyle(selectionStore.verificationState.isVerified ? .green : .red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if case .failed(let failedProvider, _) = selectionStore.verificationState, !failedProvider.isBuiltIn {
                    Button {
                        draftProvider = .builtIn
                        Task { await solidifyAndVerifySelection() }
                    } label: {
                        Label("Switch to Built-in VPN & Verify", systemImage: "arrow.uturn.backward.circle")
                    }
                    .disabled(selectionStore.verificationState.isVerifying || appModel.deviceSession.isBusy)
                }
            } header: {
                Text("VPN Mode & Verification")
            } footer: {
                Text("Built-in VPN is prioritized by default. After selecting and saving any VPN mode, Roam Control runs a two-stage check (VPN status + 10.7.0.1 reflection double-check) to confirm location simulation will succeed.")
            }

            Section {
                HStack(spacing: 12) {
                    Image(systemName: statusSymbol)
                        .foregroundStyle(statusColor)
                        .frame(width: 22)
                    Text("Built-in VPN Status")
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
                    Task { await toggleBuiltInTunnel() }
                } label: {
                    Label(
                        tunnel.isConnected ? "Disconnect Built-in VPN" : "Connect Built-in VPN",
                        systemImage: tunnel.isConnected ? "stop.circle" : "play.circle.fill"
                    )
                }
                .disabled(tunnel.isTransitioning || selectionStore.verificationState.isVerifying)

                if let error = tunnel.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Built-in Local VPN")
            } footer: {
                Text("When Built-in VPN is selected, Roam Control starts it automatically before location simulation and automatically closes it once simulation stops.")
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
                        if selectionStore.selectedProvider.isBuiltIn {
                            selectionStore.invalidateVerification()
                        }
                    }
                }

                if let addressValidationMessage {
                    Text(addressValidationMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if didSaveAddress {
                    Text("Saved. Run Save & Verify so the updated local IP takes effect.")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            } header: {
                Text("Built-in Network Configuration")
            } footer: {
                Text("Only 10.7.0.1/32 is routed into the built-in virtual interface and reflected locally on-device. No internet traffic leaves this iPhone.")
            }

            Section {
                Text("• Using Built-in VPN: starting simulation activates Roam Control's local VPN (disconnecting other Device VPNs) and stopping simulation automatically closes it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("• Using a Third-party VPN (Surge, Loon, Shadowrocket, sing-box): Roam Control verifies 10.7.0.1 reflection before starting and never disconnects your third-party VPN when stopping simulation.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("• Built-in VPN signing requires provisioning profiles with the Network Extension (packet-tunnel-provider) entitlement for both the main app and tunnel extension.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Stop & Coexistence Rules")
            }
        }
        .navigationTitle("VPN Tunnel")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            draftProvider = selectionStore.selectedProvider
            localAddressDraft = tunnel.localAddress
            await tunnel.refresh()
        }
        .onDisappear {
            verifier.cancel()
        }
    }

    private var hasUnsavedProviderChange: Bool {
        draftProvider != selectionStore.selectedProvider
    }

    private var saveAndVerifyButtonTitle: String {
        if hasUnsavedProviderChange {
            return "Save \(draftProvider.shortTitle) & Verify"
        }
        return "Verify \(draftProvider.shortTitle) Now"
    }

    @ViewBuilder
    private var verificationStatusRow: some View {
        HStack(spacing: 12) {
            Image(systemName: verificationSymbol)
                .foregroundStyle(verificationColor)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("Active Selection: \(selectionStore.selectedProvider.shortTitle)")
                    .font(.subheadline.weight(.medium))
                Text(verificationSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var verificationSymbol: String {
        if hasUnsavedProviderChange {
            return "exclamationmark.circle"
        }
        switch selectionStore.verificationState {
        case .unverified: return "questionmark.circle"
        case .verifying: return "arrow.triangle.2.circlepath"
        case .verified: return "checkmark.seal.fill"
        case .failed: return "xmark.octagon.fill"
        }
    }

    private var verificationColor: Color {
        if hasUnsavedProviderChange {
            return .orange
        }
        switch selectionStore.verificationState {
        case .unverified: return .secondary
        case .verifying: return .blue
        case .verified: return .green
        case .failed: return .red
        }
    }

    private var verificationSubtitle: String {
        if hasUnsavedProviderChange {
            return "Unsaved change (\(draftProvider.shortTitle)) — tap Save & Verify to apply"
        }
        switch selectionStore.verificationState {
        case .unverified:
            return "Not verified yet"
        case .verifying(let step):
            return step
        case .verified(_, let verifiedAt):
            return "Passed two-stage check at \(verifiedAt.formatted(date: .omitted, time: .shortened))"
        case .failed(_, let reason):
            return reason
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
    private func solidifyAndVerifySelection() async {
        verificationResultMessage = nil
        selectionStore.solidifySelection(draftProvider)
        let pairingRecord = try? await appModel.pairingService.pairingRecordData()
        let result = await verifier.verifyProvider(
            draftProvider,
            pairingRecord: pairingRecord,
            sessionPhase: appModel.deviceSession.phase,
            builtInTunnel: tunnel,
            selectionStore: selectionStore
        )
        switch result {
        case .passed(let message):
            verificationResultMessage = message
        case .failed(let reason):
            verificationResultMessage = reason
        }
    }

    @MainActor
    private func toggleBuiltInTunnel() async {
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
            if selectionStore.selectedProvider.isBuiltIn {
                selectionStore.invalidateVerification()
            }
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
