import SwiftUI
import UIKit

struct ConnectionHealthView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var diagnostics = ConnectionDiagnosticsCoordinator()
    @State private var isShowingDeviceSetup = false
    @State private var isShowingDiagnosticsReview = false
    @State private var didCopyDiagnostics = false
    @State private var pendingCheckAfterCellularOff = false

    private var tunnel: BuiltInTunnelManager {
        appModel.deviceSession.builtInTunnel
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                connectionStatusCard
                connectionCheckCard
                currentLocationCard
                restorationCard
                supportCard
                otherVPNsCard
                helpCard
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Connection Health")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await tunnel.refresh()
        }
        .onChange(of: appModel.deviceSession.networkScenario) { _, newScenario in
            guard
                diagnostics.isAwaitingCellularOffForCheck,
                diagnostics.state != .running,
                !appModel.deviceSession.isBusy,
                newScenario != .cellularOnly,
                newScenario != .checking
            else { return }
            if scenePhase == .background {
                pendingCheckAfterCellularOff = true
                return
            }
            pendingCheckAfterCellularOff = false
            let shouldRestart = appModel.deviceSession.currentTunnelProvider.isBuiltIn
                && !(newScenario == .offlineNoNetwork && tunnel.isConnected)
            Task {
                await runConnectionCheck(
                    restartBuiltInFirst: shouldRestart,
                    triggeredAfterCellularOff: newScenario == .offlineNoNetwork
                )
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard
                newPhase == .active,
                pendingCheckAfterCellularOff,
                diagnostics.state != .running,
                !appModel.deviceSession.isBusy
            else { return }
            let scenario = appModel.deviceSession.networkScenario
            guard scenario != .cellularOnly, scenario != .checking else { return }
            pendingCheckAfterCellularOff = false
            let shouldRestart = appModel.deviceSession.currentTunnelProvider.isBuiltIn
                && !(scenario == .offlineNoNetwork && tunnel.isConnected)
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                await runConnectionCheck(
                    restartBuiltInFirst: shouldRestart,
                    triggeredAfterCellularOff: scenario == .offlineNoNetwork
                )
            }
        }
        .onDisappear {
            diagnostics.cancel()
        }
        .sheet(isPresented: $isShowingDeviceSetup) {
            PairingSetupView()
                .environment(appModel)
                .environment(\.locale, appModel.resolvedLocale)
                .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .sheet(isPresented: $isShowingDiagnosticsReview) {
            DiagnosticsReviewSheet(
                diagnosticsText: diagnosticsText,
                onCopied: {
                    didCopyDiagnostics = true
                }
            )
            .environment(\.locale, appModel.resolvedLocale)
            .environment(\.layoutDirection, appModel.layoutDirection)
        }
    }

    // MARK: - 1. Pairing, Built-in VPN Tunnel & Location Session

    private var connectionStatusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Connection Overview", systemImage: "heart.text.square.fill")
                .font(.headline)
                .foregroundStyle(.teal)

            VStack(alignment: .leading, spacing: 12) {
                // Pairing
                healthRow(
                    title: AppLocalization.string("Pairing"),
                    value: pairingValue,
                    symbol: pairingSymbol,
                    color: pairingColor
                )

                if appModel.onDevicePairing.didExpirePairing {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Pairing Timed Out", systemImage: "clock.badge.exclamationmark.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)

                        Text(pairingExpiryGuidanceText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            isShowingDeviceSetup = true
                        } label: {
                            Label("Open Pairing & Connection", systemImage: "iphone.and.arrow.forward")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 12, tint: .orange)
                } else if case .failed(let pairingProblem) = appModel.pairingStatus {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Pairing Needs Attention", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)

                        Text(TunnelMessageLocalizer.localize(pairingProblem))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            isShowingDeviceSetup = true
                        } label: {
                            Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 12, tint: .red)
                }

                Divider()

                // Active VPN Tunnel + two-stage interface-bound probe
                healthRow(
                    title: vpnRowTitle,
                    value: builtInVPNValue,
                    symbol: builtInVPNSymbol,
                    color: builtInVPNColor
                )

                detailMetaRow(
                    label: AppLocalization.string("VPN Mode"),
                    value: AppLocalization.format(
                        "%@ · %@",
                        appModel.deviceSession.tunnelSelection.selectedProvider.localizedShortTitle,
                        appModel.deviceSession.tunnelSelection.verificationState.localizedStatusLabel
                    )
                )

                detailMetaRow(
                    label: AppLocalization.string("Tunnel status"),
                    value: "\(tunnel.localizedStatusTitle) · \(BiDiIsolation.isolateLTR(tunnel.localAddress))"
                )

                detailMetaRow(
                    label: AppLocalization.format(
                        "Interface-bound probe (%@)",
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    ),
                    value: probeStatusSummary
                )

                Divider()

                // Live Network Environment
                let scenario = appModel.deviceSession.networkScenario
                let scenarioColor: Color = switch scenario {
                case .wifiOnly, .wifiAndCellular: .teal
                case .cellularOnly: .blue
                case .offlineNoNetwork: .orange
                case .checking: .secondary
                }
                healthRow(
                    title: AppLocalization.string("Current Network"),
                    value: scenario.localizedTitle,
                    symbol: scenario.symbolName,
                    color: scenarioColor
                )

                Text(scenario.localizedSuggestion)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if scenario == .cellularOnly {
                    if appModel.cellularShortcut.isConfiguredAndEnabled {
                        Button {
                            appModel.deviceSession.triggerCellularShortcut(.turnOff)
                        } label: {
                            Label("One-Tap Turn Off Mobile Data", systemImage: "bolt.fill")
                                .font(.caption.weight(.semibold))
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

                Divider()

                // Location Session
                healthRow(
                    title: AppLocalization.string("Location Session"),
                    value: sessionValue,
                    symbol: sessionSymbol,
                    color: sessionColor
                )

                if appModel.deviceSession.isRecoveringConnection {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Automatically recovering the active location connection…")
                            .font(.caption)
                            .foregroundStyle(.blue)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 12, tint: .blue)
                }

                if let lastWriteDate = appModel.deviceSession.lastLocationWriteDate {
                    detailMetaRow(
                        label: AppLocalization.string("Last location update"),
                        value: lastWriteDate.formatted(
                            Date.FormatStyle(date: .omitted, time: .standard, locale: appModel.resolvedLocale)
                        )
                    )
                }

                if let writeError = appModel.deviceSession.lastLocationWriteError {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Last location write issue")
                                .font(.caption.weight(.semibold))
                            Text(TunnelMessageLocalizer.localize(writeError))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 12, tint: .orange)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - 2. Connection Check

    private var connectionCheckCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Connection Check", systemImage: "stethoscope")
                .font(.headline)
                .foregroundStyle(.blue)

            Button {
                Task { await runConnectionCheck() }
            } label: {
                HStack(spacing: 8) {
                    if diagnostics.state == .running {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "play.circle.fill")
                    }
                    Text(
                        diagnostics.state == .running
                            ? AppLocalization.string("Checking Tunnel & Pairing…")
                            : AppLocalization.string("Run Connection Check")
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(diagnostics.state == .running)

            if let resultMessage {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: resultSymbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(resultColor)
                        .padding(.top, 1)
                        .accessibilityHidden(true)

                    Text(TunnelMessageLocalizer.localize(resultMessage))
                        .font(.subheadline)
                        .foregroundStyle(resultColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 14, tint: resultColor)
            }

            if !isPaired && diagnostics.state != .running {
                Button {
                    isShowingDeviceSetup = true
                } label: {
                    Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if let lastChecked = diagnostics.lastChecked {
                detailMetaRow(
                    label: AppLocalization.string("Last checked"),
                    value: lastChecked.formatted(
                        Date.FormatStyle(date: .omitted, time: .shortened, locale: appModel.resolvedLocale)
                    )
                )
            }

            Text(
                AppLocalization.format(
                    "Starts the selected VPN tunnel temporarily if needed, probes %@ reflection, and verifies that iOS still trusts the saved pairing record. It never starts, changes, or stops your location.",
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

    // MARK: - 3. Current Location

    private var currentLocationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Current Location", systemImage: "location.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.indigo)
                Spacer()
                if currentLocationBadgeTitle != nil {
                    Text(currentLocationBadgeTitle ?? "")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(appModel.activeDisplayTarget != nil ? .green : .secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(
                            (appModel.activeDisplayTarget != nil ? Color.green : Color.secondary).opacity(0.14),
                            in: Capsule()
                        )
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                keyValueRow(
                    AppLocalization.string("Place"),
                    value: shownLocationTarget?.name ?? AppLocalization.string("None")
                )

                if let area = shownLocationTarget?.subtitle, !area.isEmpty {
                    Divider()
                    keyValueRow(AppLocalization.string("Area"), value: area)
                }

                Divider()
                keyValueRow(
                    appModel.isCoordinateCorrectionActive
                        ? AppLocalization.string("Map Coordinates")
                        : AppLocalization.string("Coordinates"),
                    value: displayCoordinatesValue,
                    monospaced: shownLocationTarget != nil
                )

                Divider()
                keyValueRow(
                    AppLocalization.string("Coordinate Compatibility"),
                    value: appModel.locationCompatibilityMode.localizedTitle
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            if appModel.isCoordinateCorrectionActive, let deviceTarget = appModel.activeDeviceTarget {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Device-Corrected WGS-84 Active", systemImage: "scope")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.cyan)

                    keyValueRow(
                        AppLocalization.string("Device Coordinates (WGS-84)"),
                        value: isolatedCoordinates(for: deviceTarget),
                        monospaced: true
                    )

                    Text("Mainland China compatibility (\(appModel.locationCompatibilityMode.localizedTitle)) converts the map coordinate (GCJ-02) to WGS-84 only for the simulated device location while keeping your map pin unchanged.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 16, tint: .cyan)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - 4. Restoration

    private var restorationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Restoration", systemImage: "location.slash.fill")
                .font(.headline)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 8) {
                keyValueRow(
                    AppLocalization.string("Status"),
                    value: AppLocalization.string(appModel.deviceSession.restorationStatus)
                )
                Divider()
                Text("An inactive session means Roam Control's location worker has ended and asked iOS to stop simulating. Other apps may briefly show a stale simulated position while iOS reacquires your real GPS and Wi-Fi location.")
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

    // MARK: - 5. Support (Offline, Zero Private Backend)

    private var supportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Support", systemImage: "doc.text.magnifyingglass")
                .font(.headline)
                .foregroundStyle(.blue)

            VStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = diagnosticsText
                    didCopyDiagnostics = true
                } label: {
                    Label(
                        didCopyDiagnostics
                            ? AppLocalization.string("Diagnostics Copied")
                            : AppLocalization.string("Copy Diagnostics"),
                        systemImage: didCopyDiagnostics ? "checkmark.circle.fill" : "doc.on.doc"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(didCopyDiagnostics ? .green : .blue)
                .controlSize(.large)

                Button {
                    isShowingDiagnosticsReview = true
                } label: {
                    Label("Review & Export Diagnostics", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Text("100% offline — Roam Control never uploads diagnostics automatically. Review the exact status-only snapshot before copying or exporting; it never includes locations, coordinates, searches, pairing records, PINs, device names, or error text.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - 6. Other VPNs (0.9.4 / 0.9.7)

    private var otherVPNsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Other VPNs", systemImage: "shield.lefthalf.filled")
                .font(.headline)
                .foregroundStyle(.indigo)

            VStack(alignment: .leading, spacing: 10) {
                vpnNoteRow(
                    symbol: "checkmark.shield.fill",
                    tint: .green,
                    title: AppLocalization.string("Compatible Personal VPNs"),
                    detail: AppLocalization.string("Personal VPNs (for example IKEv2 or IPsec) can stay connected alongside Roam Control. Reachability probes and tunnel connections bind directly to the local tunnel interface so they bypass Personal VPN routing.")
                )
                Divider()
                vpnNoteRow(
                    symbol: "exclamationmark.shield.fill",
                    tint: .orange,
                    title: AppLocalization.string("Other Device VPNs"),
                    detail: AppLocalization.format(
                        "Using Built-in VPN disconnects other Device VPNs while simulating and automatically closes itself when simulation stops. Selecting a third-party VPN verifies %@ reflection before starting and never closes that VPN when stopping.",
                        BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
                    )
                )
                Divider()
                vpnNoteRow(
                    symbol: "doc.plaintext",
                    tint: .blue,
                    title: AppLocalization.format("Proxy Plugins (%@)", BiDiIsolation.isolateLTR("ProxyPlugins/")),
                    detail: AppLocalization.format(
                        "For advanced setups using Surge, Loon, Shadowrocket, or sing-box, see the %@ folder in the Roam Control repository for %@ local packet-reflection references.",
                        BiDiIsolation.isolateLTR("ProxyPlugins/"),
                        BiDiIsolation.isolateLTR("10.7.0.1/32")
                    )
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            Text("Roam Control does not inspect other VPN apps on your device. Note that any iOS background-scheduler observation happens locally before pairing or tunnel connections begin.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - 7. Help Shortcuts

    private var helpCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Setup & Tunnel Controls", systemImage: "wrench.and.screwdriver.fill")
                .font(.headline)
                .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                NavigationLink {
                    BuiltInTunnelSettingsView()
                        .environment(appModel)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.blue)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("VPN Tunnel Settings")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(tunnelShortcutSubtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .roamGlassSubcard(cornerRadius: 14)
                }
                .buttonStyle(.plain)

                Button {
                    isShowingDeviceSetup = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "iphone.and.arrow.forward")
                            .foregroundStyle(.green)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pairing & Connection")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(pairingValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .roamGlassSubcard(cornerRadius: 14)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - Derived State

    private var activeTarget: LocationTarget? {
        if let display = appModel.activeDisplayTarget {
            return display
        }
        if case .active(let target) = appModel.deviceSession.phase {
            return target
        }
        return nil
    }

    private var shownLocationTarget: LocationTarget? {
        activeTarget ?? appModel.selectedTarget
    }

    private var currentLocationBadgeTitle: String? {
        if appModel.activeDisplayTarget != nil || activeTarget != nil {
            return AppLocalization.string("Simulating")
        }
        if appModel.selectedTarget != nil {
            return AppLocalization.string("Selected")
        }
        return nil
    }

    private var displayCoordinatesValue: String {
        guard let target = shownLocationTarget else { return AppLocalization.string("None") }
        return isolatedCoordinates(for: target)
    }

    private func isolatedCoordinates(for target: LocationTarget) -> String {
        let formatted = String(
            format: "%.5f, %.5f",
            locale: Locale(identifier: "en_US_POSIX"),
            target.latitude,
            target.longitude
        )
        return BiDiIsolation.isolateLTR(formatted)
    }

    private var isPaired: Bool {
        if case .paired = appModel.pairingStatus {
            return true
        }
        return false
    }

    private var canonicalPairingValue: String {
        if appModel.onDevicePairing.didExpirePairing {
            return "Timed out"
        }
        switch appModel.pairingStatus {
        case .checking: return "Checking"
        case .importing: return "Importing"
        case .notPaired: return "Not paired"
        case .paired: return "Ready"
        case .failed: return "Re-pair needed"
        }
    }

    private var pairingValue: String {
        AppLocalization.string(canonicalPairingValue)
    }

    private var pairingSymbol: String {
        if appModel.onDevicePairing.didExpirePairing {
            return "clock.badge.exclamationmark.fill"
        }
        switch appModel.pairingStatus {
        case .checking, .importing: return "arrow.triangle.2.circlepath"
        case .notPaired: return "exclamationmark.circle"
        case .paired: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    private var pairingColor: Color {
        if appModel.onDevicePairing.didExpirePairing {
            return .orange
        }
        switch appModel.pairingStatus {
        case .checking, .importing: return .blue
        case .notPaired: return .orange
        case .paired: return .green
        case .failed: return .red
        }
    }

    private var pairingExpiryGuidanceText: String {
        if let guidance = appModel.onDevicePairing.expiryRecoveryGuidance, !guidance.isEmpty {
            return AppLocalization.string(guidance)
        }
        return AppLocalization.string(
            OnDevicePairingCoordinator.expiryDetails(
                for: appModel.onDevicePairing.lastActivePhaseBeforeExpiry
            ).guidance
        )
    }

    private var canonicalBuiltInVPNValue: String {
        switch diagnostics.lastTunnelProbeState {
        case .notChecked:
            if appModel.deviceSession.currentTunnelProvider.isBuiltIn {
                return tunnel.statusTitle
            }
            return appModel.deviceSession.tunnelSelection.verificationState.statusLabel
        case .checking:
            return "Checking"
        case .reachable:
            return "Reachable"
        case .unreachable:
            return "Not reachable"
        }
    }

    private var vpnRowTitle: String {
        appModel.deviceSession.currentTunnelProvider.localizedShortTitle
    }

    private var tunnelShortcutSubtitle: String {
        let store = appModel.deviceSession.tunnelSelection
        if store.selectedProvider.isBuiltIn {
            return tunnel.isConnected
                ? AppLocalization.format("%@ · %@", store.selectedProvider.localizedShortTitle, tunnel.localizedStatusTitle)
                : AppLocalization.format("%@ · %@", store.selectedProvider.localizedShortTitle, store.verificationState.localizedStatusLabel)
        }
        return AppLocalization.format(
            "%@ · %@",
            store.selectedProvider.localizedShortTitle,
            store.verificationState.localizedStatusLabel
        )
    }

    private var builtInVPNValue: String {
        AppLocalization.string(canonicalBuiltInVPNValue)
    }

    private var probeStatusSummary: String {
        switch diagnostics.lastTunnelProbeState {
        case .notChecked: AppLocalization.string("Not checked yet")
        case .checking: AppLocalization.string("Probing over tunnel interface…")
        case .reachable: AppLocalization.string("Reachable via local tunnel")
        case .unreachable: AppLocalization.string("Unreachable")
        }
    }

    private var builtInVPNSymbol: String {
        switch diagnostics.lastTunnelProbeState {
        case .notChecked:
            if appModel.deviceSession.currentTunnelProvider.isBuiltIn {
                if tunnel.isConnected { return "checkmark.circle.fill" }
                if tunnel.isTransitioning { return "arrow.triangle.2.circlepath" }
                return "shield.slash"
            }
            if appModel.deviceSession.tunnelSelection.verificationState.isVerified {
                return "checkmark.circle.fill"
            }
            return "shield"
        case .checking: return "arrow.triangle.2.circlepath"
        case .reachable: return "checkmark.circle.fill"
        case .unreachable: return "xmark.circle.fill"
        }
    }

    private var builtInVPNColor: Color {
        switch diagnostics.lastTunnelProbeState {
        case .notChecked:
            if appModel.deviceSession.currentTunnelProvider.isBuiltIn {
                if tunnel.isConnected { return .green }
                if tunnel.isTransitioning { return .blue }
                return .secondary
            }
            if appModel.deviceSession.tunnelSelection.verificationState.isVerified { return .green }
            return .secondary
        case .checking: return .blue
        case .reachable: return .green
        case .unreachable: return .red
        }
    }

    private var canonicalSessionValue: String {
        if appModel.deviceSession.isRecoveringConnection {
            return "Reconnecting"
        }
        switch appModel.deviceSession.phase {
        case .idle: return "Inactive"
        case .startingTunnel: return "Starting VPN"
        case .discovering: return "Finding this iPhone"
        case .verifyingTunnel: return "Verifying VPN Tunnel"
        case .connecting: return "Connecting"
        case .active: return "Active"
        case .stopping: return "Stopping"
        case .failed: return "Failed"
        }
    }

    private var sessionValue: String {
        AppLocalization.string(canonicalSessionValue)
    }

    private var sessionSymbol: String {
        if appModel.deviceSession.isRecoveringConnection {
            return "arrow.triangle.2.circlepath"
        }
        switch appModel.deviceSession.phase {
        case .idle: return "pause.circle"
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting: return "arrow.triangle.2.circlepath"
        case .active: return "location.circle.fill"
        case .stopping: return "stop.circle"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var sessionColor: Color {
        if appModel.deviceSession.isRecoveringConnection {
            return .blue
        }
        switch appModel.deviceSession.phase {
        case .idle: return .secondary
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping: return .blue
        case .active: return .green
        case .failed: return .red
        }
    }

    private var resultMessage: String? {
        switch diagnostics.state {
        case .notRun, .running: nil
        case .passed(let message), .failed(let message): message
        }
    }

    private var resultSymbol: String {
        switch diagnostics.state {
        case .passed: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .notRun, .running: "circle"
        }
    }

    private var resultColor: Color {
        switch diagnostics.state {
        case .passed: .green
        case .failed: .red
        case .notRun, .running: .secondary
        }
    }

    // MARK: - Row Builders

    private func healthRow(
        title: String,
        value: String,
        symbol: String,
        color: Color
    ) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: symbol)
                        .foregroundStyle(color)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                        Text(value)
                            .font(.subheadline)
                            .foregroundStyle(color == .secondary ? .secondary : color)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .foregroundStyle(color)
                        .frame(width: 22)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Text(value)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(color == .secondary ? .secondary : color)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }

    private func detailMetaRow(label: String, value: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.caption.weight(.medium))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(value)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", label, value))
    }

    private func keyValueRow(
        _ title: String,
        value: String,
        monospaced: Bool = false
    ) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(monospaced ? .subheadline.monospaced() : .subheadline.weight(.medium))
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
                        .font(monospaced ? .subheadline.monospaced() : .subheadline.weight(.medium))
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }

    private func vpnNoteRow(
        symbol: String,
        tint: Color,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@. %@", title, detail))
    }

    // MARK: - Actions & Redacted Diagnostics

    @MainActor
    private func runConnectionCheck(
        restartBuiltInFirst: Bool = false,
        triggeredAfterCellularOff: Bool = false
    ) async {
        await tunnel.refresh()
        let provider = appModel.deviceSession.currentTunnelProvider
        diagnostics.onPairingInvalidated = { [appModel] reason in
            appModel.invalidatePairingAfterRejection(reason)
        }
        let pairingRecord = try? await appModel.pairingService.pairingRecordData()
        let result = await diagnostics.verifyProvider(
            provider,
            pairingRecord: pairingRecord,
            sessionPhase: appModel.deviceSession.phase,
            builtInTunnel: tunnel,
            selectionStore: nil,
            networkScenario: appModel.deviceSession.networkScenario,
            restartBuiltInFirst: restartBuiltInFirst
        )
        if case .passed = result, triggeredAfterCellularOff {
            if appModel.cellularShortcut.readyFeedbackEnabled {
                let generator = UINotificationFeedbackGenerator()
                generator.prepare()
                generator.notificationOccurred(.success)
            }
            if appModel.cellularShortcut.isConfiguredAndEnabled,
               appModel.cellularShortcut.autoRestoreWhenReady,
               appModel.deviceSession.networkScenario == .offlineNoNetwork
            {
                appModel.deviceSession.triggerCellularShortcut(.turnOn)
            }
        }
    }

    private var diagnosticsText: String {
        let releaseVersion = (Bundle.main.object(forInfoDictionaryKey: "RoamControlReleaseVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let appVersion = (releaseVersion?.isEmpty == false ? releaseVersion : nil)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown")
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        let runtimeBundleIdentifier = Bundle.main.bundleIdentifier ?? "Unknown"
        let permittedBackgroundTasks = (
            Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        )?.joined(separator: ", ") ?? "None"
        let posixStyle = Date.FormatStyle(date: .numeric, time: .standard, locale: Locale(identifier: "en_US_POSIX"))
        let checked = diagnostics.lastChecked?.formatted(posixStyle) ?? "Not run"

        return """
        Roam Control Diagnostics
        Generated: \(Date().formatted(posixStyle))
        App: \(appVersion) (\(build))
        iOS: \(UIDevice.current.systemVersion)
        Runtime bundle identifier: \(runtimeBundleIdentifier)
        Runtime permitted background tasks: \(permittedBackgroundTasks)
        Pairing: \(canonicalPairingValue)
        Pairing expired (this launch): \(appModel.onDevicePairing.didExpirePairing)
        Last pairing failure stage (this launch): \(appModel.onDevicePairing.lastFailureStage?.rawValue ?? "None")
        Pairing scheduler reason (this launch): \(appModel.onDevicePairing.schedulerFailureReason?.rawValue ?? "None")
        Pairing task configuration: \(appModel.onDevicePairing.taskConfigurationStatus.rawValue)
        Pairing task registration: \(appModel.onDevicePairing.taskRegistrationStatus.rawValue)
        Network scenario: \(appModel.deviceSession.networkScenario.rawValue)
        Tunnel mode: \(appModel.deviceSession.tunnelSelection.selectedProvider.rawValue)
        Tunnel verification: \(appModel.deviceSession.tunnelSelection.verificationState.statusLabel)
        Built-in VPN: \(canonicalBuiltInVPNValue)
        Built-in VPN status: \(tunnel.statusTitle)
        Built-in VPN local IP: \(tunnel.localAddress)
        Session: \(canonicalSessionValue)
        Session recovering connection: \(appModel.deviceSession.isRecoveringConnection)
        Last location write recorded: \(appModel.deviceSession.lastLocationWriteDate != nil ? "Yes" : "No")
        Last location write issue recorded: \(appModel.deviceSession.lastLocationWriteError != nil ? "Yes" : "No")
        Last session issue stage (this launch): \(appModel.deviceSession.lastFailureStage?.rawValue ?? "None")
        Last session issue disposition: \(appModel.deviceSession.lastFailureDisposition?.rawValue ?? "None")
        Session scheduler reason (this launch): \(appModel.deviceSession.schedulerFailureReason?.rawValue ?? "None")
        Location task configuration: \(appModel.deviceSession.taskConfigurationStatus.rawValue)
        Location task registration: \(appModel.deviceSession.taskRegistrationStatus.rawValue)
        Location scheduler mode: Registration observation only (no task submitted)
        Background keep-alive: coreLocation
        Background keep-alive status: \(appModel.deviceSession.backgroundKeepAlive.status.rawValue)
        Background keep-alive started: \(appModel.deviceSession.backgroundKeepAlive.started)
        Location BG scheduler available: \(appModel.deviceSession.backgroundSessionDiagnostics.schedulerAvailable)
        Restoration: \(appModel.deviceSession.restorationStatus)
        Last connection check: \(checked)
        Connection check result: \(diagnosticResultStatus)
        Appearance: \(appModel.appearance.title)
        Map style: \(appModel.mapDisplayStyle.title)
        Route units: \(appModel.routeUnit.title)
        Location compatibility: \(appModel.locationCompatibilityMode.title)
        Coordinate correction active: \(appModel.isCoordinateCorrectionActive)
        App language: \(appModel.appLanguage.rawValue)
        Location data: Not included
        """
    }

    private var diagnosticResultStatus: String {
        switch diagnostics.state {
        case .notRun: "Not run"
        case .running: "Running"
        case .passed: "Passed"
        case .failed: "Failed"
        }
    }
}

// MARK: - Review & Export Diagnostics Sheet

private struct DiagnosticsExportSession: Identifiable {
    let id = UUID()
    let url: URL
    let fileName: String
}

private struct DiagnosticsReviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let diagnosticsText: String
    let onCopied: () -> Void

    @State private var didCopy = false
    @State private var exportSession: DiagnosticsExportSession?
    @State private var exportNotice: String?
    @State private var exportError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let exportNotice {
                        bannerRow(
                            symbol: "checkmark.circle.fill",
                            tint: .green,
                            text: exportNotice
                        )
                    } else if let exportError {
                        bannerRow(
                            symbol: "exclamationmark.triangle.fill",
                            tint: .red,
                            text: exportError
                        )
                    }

                    scopeCard
                    snapshotCard
                    actionButtons
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Review Diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $exportSession, onDismiss: {
                cleanupTemporaryExport()
            }) { session in
                DocumentExportPicker(
                    url: session.url,
                    onExport: { _ in
                        let fileName = session.fileName
                        cleanupTemporaryFile(at: session.url)
                        exportSession = nil
                        exportError = nil
                        exportNotice = AppLocalization.format("Exported %@.", BiDiIsolation.isolateLTR(fileName))
                    },
                    onCancel: {
                        cleanupTemporaryFile(at: session.url)
                        exportSession = nil
                    }
                )
                .ignoresSafeArea()
            }
        }
    }

    private var scopeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Included in This Snapshot", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)

                Text("App and iOS versions, runtime bundle and background-task status, pairing/tunnel/session status codes, failure stages, and high-level display preferences.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 14, tint: .green)

            VStack(alignment: .leading, spacing: 6) {
                Label("Never Included", systemImage: "hand.raised.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)

                Text("Locations, coordinates, place names, searches, favourites, history, routes, GPX data, Keychain pairing records, PINs, device names, or raw error text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 14, tint: .indigo)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 20)
    }

    private var snapshotCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Exact Snapshot Preview", systemImage: "doc.plaintext")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(diagnosticsText)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .padding(12)
            .roamGlassSubcard(cornerRadius: 14)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 20)
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = diagnosticsText
                didCopy = true
                onCopied()
            } label: {
                Label(
                    didCopy
                        ? AppLocalization.string("Diagnostics Copied")
                        : AppLocalization.string("Copy Diagnostics"),
                    systemImage: didCopy ? "checkmark.circle.fill" : "doc.on.doc"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(didCopy ? .green : .blue)
            .controlSize(.large)

            Button(action: startDiagnosticsExport) {
                Label("Export Diagnostics File", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func bannerRow(symbol: String, tint: Color, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 14, tint: tint)
    }

    private func startDiagnosticsExport() {
        exportError = nil
        exportNotice = nil
        do {
            let fileName = Self.makeDiagnosticsFilename(for: .now)
            let tempDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("RoamControlDiagnosticsExport-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
            let fileURL = tempDirectory.appendingPathComponent(fileName)
            try Data(diagnosticsText.utf8).write(to: fileURL, options: [.atomic])
            exportSession = DiagnosticsExportSession(url: fileURL, fileName: fileName)
        } catch {
            exportError = AppLocalization.format(
                "Could not prepare diagnostics file: %@",
                error.localizedDescription
            )
        }
    }

    private func cleanupTemporaryExport() {
        guard let session = exportSession else { return }
        cleanupTemporaryFile(at: session.url)
        exportSession = nil
    }

    private func cleanupTemporaryFile(at url: URL) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: url)
        if directory.lastPathComponent.hasPrefix("RoamControlDiagnosticsExport-") {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static func makeDiagnosticsFilename(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "RoamControl-Diagnostics-\(formatter.string(from: date)).txt"
    }
}

#Preview {
    NavigationStack {
        ConnectionHealthView()
            .environment(AppModel())
    }
}
