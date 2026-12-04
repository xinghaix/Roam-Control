import NetworkExtension
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct BuiltInTunnelSettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var draftProvider: TunnelProviderChoice = .builtIn
    @State private var verifier = ConnectionDiagnosticsCoordinator()
    @State private var localAddressDraft = ""
    @State private var addressValidationMessage: String?
    @State private var didSaveAddress = false
    @State private var transientActionMessage: String?
    @State private var isShowingDeviceSetup = false
    @State private var pendingVerifyAfterCellularOff = false

    private var tunnel: BuiltInTunnelManager {
        appModel.deviceSession.builtInTunnel
    }

    private var selectionStore: TunnelSelectionStore {
        appModel.deviceSession.tunnelSelection
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                currentNetworkEnvironmentCard
                vpnModeVerificationCard
                if draftProvider.isBuiltIn {
                    networkConfigurationCard
                }
                vpnBehaviourCard
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("VPN Tunnel")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            draftProvider = selectionStore.selectedProvider
            localAddressDraft = tunnel.localAddress
            await tunnel.refresh()
        }
        .onChange(of: draftProvider) { _, _ in
            transientActionMessage = nil
        }
        .onChange(of: appModel.deviceSession.networkScenario) { _, newScenario in
            guard
                draftProvider.isBuiltIn,
                verifier.isAwaitingCellularOffForBuiltInCheck,
                !selectionStore.verificationState.isVerifying,
                !appModel.deviceSession.isBusy,
                newScenario != .cellularOnly,
                newScenario != .checking
            else { return }
            if scenePhase == .background {
                pendingVerifyAfterCellularOff = true
                return
            }
            pendingVerifyAfterCellularOff = false
            // Never tear down and cold-restart an already-connected built-in VPN while offline,
            // as iOS `nesessionmanager` stalls offline cold-starts waiting for a physical network.
            let shouldRestart = !(newScenario == .offlineNoNetwork && tunnel.isConnected)
            Task {
                await solidifyAndVerifySelection(
                    restartBuiltInFirst: shouldRestart,
                    triggeredAfterCellularOff: newScenario == .offlineNoNetwork
                )
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard
                newPhase == .active,
                pendingVerifyAfterCellularOff,
                draftProvider.isBuiltIn,
                !selectionStore.verificationState.isVerifying,
                !appModel.deviceSession.isBusy
            else { return }
            let scenario = appModel.deviceSession.networkScenario
            guard scenario != .cellularOnly, scenario != .checking else { return }
            pendingVerifyAfterCellularOff = false
            let shouldRestart = !(scenario == .offlineNoNetwork && tunnel.isConnected)
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                await solidifyAndVerifySelection(
                    restartBuiltInFirst: shouldRestart,
                    triggeredAfterCellularOff: scenario == .offlineNoNetwork
                )
            }
        }
        .onDisappear {
            verifier.cancel()
        }
        .sheet(isPresented: $isShowingDeviceSetup) {
            PairingSetupView()
                .environment(appModel)
                .environment(\.locale, appModel.resolvedLocale)
                .environment(\.layoutDirection, appModel.layoutDirection)
        }
    }

    // MARK: - Cards

    private var currentNetworkEnvironmentCard: some View {
        let scenario = appModel.deviceSession.networkScenario
        let accent: Color = switch scenario {
        case .wifiOnly, .wifiAndCellular: .teal
        case .cellularOnly: .blue
        case .offlineNoNetwork: .orange
        case .checking: .secondary
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: scenario.symbolName)
                    .font(.headline)
                    .foregroundStyle(accent)
                    .frame(width: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Current Network")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(scenario.localizedTitle)
                        .font(.headline)
                }

                Spacer()
            }

            Text(scenario.localizedSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .font(.caption)
                    .foregroundStyle(accent)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                Text(scenario.localizedSuggestion)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 12, tint: accent)

            if scenario == .cellularOnly {
                if appModel.cellularShortcut.isConfiguredAndEnabled {
                    Button {
                        appModel.deviceSession.triggerCellularShortcut(.turnOff)
                    } label: {
                        Label("One-Tap Turn Off Mobile Data", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.indigo)
                    .controlSize(.small)
                } else {
                    NavigationLink {
                        CellularShortcutSettingsView()
                            .environment(appModel)
                    } label: {
                        Label("Speed Up with Cellular Quick Toggle", systemImage: "wand.and.stars")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.indigo)
                    .controlSize(.small)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: RoamGlassTokens.cardCornerRadius)
    }

    private var vpnModeVerificationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("VPN Mode & Verification", systemImage: "checkmark.shield.fill")
                .font(.headline)
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 10) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("VPN Provider")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        providerPicker
                    }
                } else {
                    HStack(spacing: 10) {
                        Text("VPN Provider")
                            .font(.subheadline.weight(.medium))
                        Spacer(minLength: 8)
                        providerPicker
                    }
                }

                Divider()

                Text(draftProvider.localizedConfigurationGuidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            if draftProvider.isBuiltIn {
                builtInIntegratedSection
            } else {
                thirdPartyIntegratedSection
            }

            verificationStatusRow
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 14, tint: verificationColor == .secondary ? nil : verificationColor)

            if let transientActionMessage {
                let isPositiveNotice = selectionStore.verificationState.isVerified && !requiresPairingAction
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: isPositiveNotice ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(isPositiveNotice ? .green : .orange)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text(transientActionMessage)
                            .font(.caption)
                            .foregroundStyle(isPositiveNotice ? .green : .orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if isPositiveNotice,
                       appModel.cellularShortcut.isConfiguredAndEnabled,
                       appModel.deviceSession.networkScenario == .offlineNoNetwork
                    {
                        Button {
                            appModel.deviceSession.triggerCellularShortcut(.turnOn)
                        } label: {
                            Label("One-Tap Restore Mobile Data", systemImage: "bolt.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: isPositiveNotice ? .green : .orange)
            } else if draftProvider.isBuiltIn,
                      let tunnelError = tunnel.lastError,
                      !isTunnelErrorAlreadyInVerificationState(tunnelError)
            {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text(TunnelMessageLocalizer.localize(tunnelError))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: .red)
            }

            if requiresPairingAction {
                Button {
                    isShowingDeviceSetup = true
                } label: {
                    Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            Text(
                draftProvider.isBuiltIn
                    ? AppLocalization.format(
                        "Connect & Verify starts the built-in local VPN first and immediately checks %@ packet reflection plus your iPhone pairing status.",
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    )
                    : AppLocalization.format(
                        "Enable %@ with its %@ reflection rule first, then tap Save & Verify. Roam Control never disconnects your third-party VPN when stopping simulation.",
                        draftProvider.localizedShortTitle,
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var builtInIntegratedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: statusSymbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 26)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Built-in Local VPN")
                        .font(.subheadline.weight(.semibold))
                    Text(tunnel.localizedStatusTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(statusColor == .secondary ? .secondary : statusColor)
                }

                Spacer()

                if tunnel.isTransitioning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Divider()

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
        .overlay(alignment: .bottom) { EmptyView() }
        .modifier(BuiltInActionButtonsModifier(
            isConnected: tunnel.isConnected,
            isTransitioning: tunnel.isTransitioning,
            isVerifying: selectionStore.verificationState.isVerifying,
            isSessionBusy: appModel.deviceSession.isBusy,
            primaryTitle: builtInPrimaryButtonTitle,
            primarySymbol: builtInPrimaryButtonSymbol,
            onPrimary: {
                Task { await connectOrVerifyBuiltIn() }
            },
            onDisconnect: {
                tunnel.stop()
            }
        ))
    }

    private var thirdPartyIntegratedSection: some View {
        VStack(spacing: 10) {
            if appModel.deviceSession.networkScenario == .cellularOnly {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.top, 2)
                        .accessibilityHidden(true)
                    Text(
                        AppLocalization.format(
                            "On cellular-only networks (no Wi-Fi), iOS blocks local pairing on %@ tunnels started while cellular data is on. Connect to Wi-Fi and reconnect %@, or briefly turn off Cellular Data, toggle %@ off and on, verify, and restore cellular.",
                            draftProvider.localizedShortTitle,
                            draftProvider.localizedShortTitle,
                            draftProvider.localizedShortTitle
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: .orange)
            }

            if tunnel.isConnected {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "arrow.triangle.swap")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                        .padding(.top, 2)
                        .accessibilityHidden(true)
                    Text("Built-in Local VPN is currently connected. Saving and verifying a third-party VPN will automatically disconnect Built-in VPN so your third-party VPN owns the system VPN slot.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: .blue)
            }

            #if canImport(UIKit)
            if let openTarget = draftProvider.startURL ?? draftProvider.appURL {
                Button {
                    UIApplication.shared.open(openTarget) { opened in
                        guard !opened else { return }
                        Task { @MainActor in
                            transientActionMessage = AppLocalization.format(
                                "%@ could not be opened. Confirm it is installed or switch to Built-in VPN.",
                                draftProvider.localizedShortTitle
                            )
                        }
                    }
                } label: {
                    Label(
                        AppLocalization.format("Open %@", draftProvider.localizedShortTitle),
                        systemImage: "arrow.up.right.square"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            #endif

            Button {
                Task { await solidifyAndVerifySelection(restartBuiltInFirst: false) }
            } label: {
                HStack(spacing: 8) {
                    if selectionStore.verificationState.isVerifying {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.shield.fill")
                    }
                    Text(saveAndVerifyButtonTitle)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(selectionStore.verificationState.isVerifying || appModel.deviceSession.isBusy)

            if case .failed(let failedProvider, _) = selectionStore.verificationState,
               !failedProvider.isBuiltIn
            {
                Button {
                    draftProvider = .builtIn
                    Task { await connectOrVerifyBuiltIn() }
                } label: {
                    Label("Switch to Built-in VPN & Verify", systemImage: "arrow.uturn.backward.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(selectionStore.verificationState.isVerifying || appModel.deviceSession.isBusy)
            }
        }
    }

    private var providerPicker: some View {
        Picker("VPN Provider", selection: $draftProvider) {
            ForEach(TunnelProviderChoice.allCases) { choice in
                Text(choice.localizedTitle).tag(choice)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .disabled(selectionStore.verificationState.isVerifying || appModel.deviceSession.isBusy)
    }

    private var networkConfigurationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Built-in Network Configuration", systemImage: "network")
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
                        if selectionStore.selectedProvider.isBuiltIn {
                            selectionStore.invalidateVerification()
                        }
                    } label: {
                        Text(
                            AppLocalization.format(
                                "Reset to Default (%@)",
                                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.defaultLocalAddress)
                            )
                        )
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
                Text("Saved. Run Save & Verify so the updated local IP takes effect.")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(
                AppLocalization.format(
                    "Only %@ is routed into the built-in virtual interface and reflected locally on-device. No internet traffic leaves this iPhone.",
                    BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddressCIDR)
                )
            )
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
            Label("Stop & Coexistence Rules", systemImage: "info.circle")
                .font(.headline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text("Using Built-in VPN: starting simulation activates Roam Control's local VPN (disconnecting other Device VPNs) and stopping simulation automatically closes it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                Text(
                    AppLocalization.format(
                        "Using a Third-party VPN (Surge, Loon, Shadowrocket, sing-box): Roam Control verifies %@ reflection before starting and never disconnects your third-party VPN when stopping simulation.",
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                Divider()

                Text("Built-in VPN signing requires provisioning profiles with the Network Extension (packet-tunnel-provider) entitlement for both the main app and tunnel extension.")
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

    // MARK: - Verification Status

    private var hasUnsavedProviderChange: Bool {
        draftProvider != selectionStore.selectedProvider
    }

    private var builtInNeedsReconnectBeforeVerify: Bool {
        guard tunnel.isConnected else { return false }
        if tunnel.needsConfigurationUpdate {
            return true
        }
        if case .failed(let failedProvider, _) = selectionStore.verificationState, failedProvider.isBuiltIn {
            return true
        }
        return false
    }

    private var builtInPrimaryButtonTitle: String {
        if selectionStore.verificationState.isVerifying {
            return AppLocalization.string("Verifying…")
        }
        if !tunnel.isConnected {
            return AppLocalization.string("Connect & Verify Built-in VPN")
        }
        if hasUnsavedProviderChange {
            return AppLocalization.format("Save %@ & Verify", draftProvider.localizedShortTitle)
        }
        if builtInNeedsReconnectBeforeVerify {
            return AppLocalization.string("Reconnect & Verify Built-in VPN")
        }
        return AppLocalization.format("Verify %@ Now", draftProvider.localizedShortTitle)
    }

    private var builtInPrimaryButtonSymbol: String {
        if !tunnel.isConnected {
            return "play.circle.fill"
        }
        if builtInNeedsReconnectBeforeVerify {
            return "arrow.clockwise.circle.fill"
        }
        return "checkmark.shield.fill"
    }

    private var saveAndVerifyButtonTitle: String {
        if hasUnsavedProviderChange {
            return AppLocalization.format("Save %@ & Verify", draftProvider.localizedShortTitle)
        }
        return AppLocalization.format("Verify %@ Now", draftProvider.localizedShortTitle)
    }

    @ViewBuilder
    private var verificationStatusRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: verificationSymbol)
                .foregroundStyle(verificationColor)
                .frame(width: 22)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    AppLocalization.format(
                        "Active Selection: %@",
                        selectionStore.selectedProvider.localizedShortTitle
                    )
                )
                .font(.subheadline.weight(.medium))
                Text(verificationSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if draftProvider.isBuiltIn,
                   case .failed(let failedProvider, _) = selectionStore.verificationState,
                   failedProvider.isBuiltIn,
                   let detail = tunnel.lastErrorDetail,
                   !detail.isEmpty
                {
                    Text(verbatim: detail)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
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
            return AppLocalization.format(
                "Unsaved change (%@) — tap Save & Verify to apply",
                draftProvider.localizedShortTitle
            )
        }
        switch selectionStore.verificationState {
        case .unverified:
            return AppLocalization.string("Not verified yet")
        case .verifying(let step):
            return step
        case .verified(_, let verifiedAt):
            let formattedTime = verifiedAt.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, locale: appModel.resolvedLocale)
            )
            return AppLocalization.format("Passed two-stage check at %@", formattedTime)
        case .failed(_, let reason):
            return TunnelMessageLocalizer.localize(reason)
        }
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

    private var requiresPairingAction: Bool {
        switch appModel.pairingStatus {
        case .notPaired, .failed:
            true
        case .checking, .importing, .paired:
            false
        }
    }

    private func isTunnelErrorAlreadyInVerificationState(_ tunnelError: String) -> Bool {
        guard case .failed(_, let reason) = selectionStore.verificationState else {
            return false
        }
        let localizedTunnelError = TunnelMessageLocalizer.localize(tunnelError)
        let localizedReason = TunnelMessageLocalizer.localize(reason)
        return localizedTunnelError == localizedReason
    }

    @MainActor
    private func connectOrVerifyBuiltIn() async {
        let shouldRestartFirst = builtInNeedsReconnectBeforeVerify
        await solidifyAndVerifySelection(restartBuiltInFirst: shouldRestartFirst)
    }

    @MainActor
    private func solidifyAndVerifySelection(
        restartBuiltInFirst: Bool,
        triggeredAfterCellularOff: Bool = false
    ) async {
        transientActionMessage = nil
        selectionStore.solidifySelection(draftProvider)
        verifier.onPairingInvalidated = { [appModel] reason in
            appModel.invalidatePairingAfterRejection(reason)
        }
        let pairingRecord = try? await appModel.pairingService.pairingRecordData()
        let result = await verifier.verifyProvider(
            draftProvider,
            pairingRecord: pairingRecord,
            sessionPhase: appModel.deviceSession.phase,
            builtInTunnel: tunnel,
            selectionStore: selectionStore,
            networkScenario: appModel.deviceSession.networkScenario,
            keepBuiltInConnectedAfterVerify: draftProvider.isBuiltIn,
            restartBuiltInFirst: restartBuiltInFirst
        )
        switch result {
        case .passed:
            if triggeredAfterCellularOff {
                #if canImport(UIKit)
                if appModel.cellularShortcut.readyFeedbackEnabled {
                    let generator = UINotificationFeedbackGenerator()
                    generator.prepare()
                    generator.notificationOccurred(.success)
                }
                #endif
                if appModel.cellularShortcut.isConfiguredAndEnabled,
                   appModel.cellularShortcut.autoRestoreWhenReady,
                   appModel.deviceSession.networkScenario == .offlineNoNetwork
                {
                    transientActionMessage = AppLocalization.string(
                        "Built-in VPN verified! Restoring mobile data via Shortcut…"
                    )
                    appModel.deviceSession.triggerCellularShortcut(.turnOn)
                } else {
                    transientActionMessage = AppLocalization.string(
                        "Built-in VPN verified! You can turn cellular data back on now."
                    )
                }
            }
        case .failed(let reason):
            if selectionStore.verificationState.isVerified {
                // Tunnel reflection passed (so tunnel stays verified), while pairing needs attention.
                transientActionMessage = TunnelMessageLocalizer.localize(reason)
            }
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
            addressValidationMessage = AppLocalization.format(
                "Enter a valid non-loopback IPv4 CIDR address other than %@ (for example %@ or %@).",
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress),
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.defaultLocalAddress),
                BiDiIsolation.isolateLTR("10.7.1.1/32")
            )
        }
    }
}

private struct BuiltInActionButtonsModifier: ViewModifier {
    let isConnected: Bool
    let isTransitioning: Bool
    let isVerifying: Bool
    let isSessionBusy: Bool
    let primaryTitle: String
    let primarySymbol: String
    let onPrimary: () -> Void
    let onDisconnect: () -> Void

    func body(content: Content) -> some View {
        VStack(spacing: 12) {
            content

            Button(action: onPrimary) {
                HStack(spacing: 8) {
                    if isVerifying || isTransitioning {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: primarySymbol)
                    }
                    Text(primaryTitle)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isVerifying || isTransitioning || isSessionBusy)

            if isConnected {
                Button(action: onDisconnect) {
                    Label("Disconnect Built-in VPN", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .controlSize(.regular)
                .disabled(isVerifying || isTransitioning || isSessionBusy)
            }
        }
    }
}

#Preview {
    NavigationStack {
        BuiltInTunnelSettingsView()
            .environment(AppModel())
    }
}
