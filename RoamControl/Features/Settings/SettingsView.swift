import SwiftUI

struct SettingsView: View {
    private static let bugReportURL = URL(
        string: "https://github.com/xinghaix/Roam-Control/issues/new?template=bug_report.yml"
    )!
    private static let featureRequestURL = URL(
        string: "https://github.com/xinghaix/Roam-Control/issues/new?template=feature_request.yml"
    )!

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isShowingDeviceSetup = false
    @State private var isReplayingOnboarding = false
    @State private var isConfirmingReset = false
    @State private var resetError: String?
    @State private var updateDismissalRevision = 0
    @State private var randomRadiusInputText = ""
    @FocusState private var isRandomRadiusFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                languageSection
                unitsSection
                locationCompatibilitySection
                locationRandomizationSection
                deviceSection
                privacySection
                dataSection
                aboutSection
                updatesSection
                feedbackSection
                resetSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    if isRandomRadiusFocused {
                        Spacer()
                        Button("Done") {
                            commitRandomRadiusInput()
                            isRandomRadiusFocused = false
                        }
                    }
                }
            }
            .task {
                randomRadiusInputText = "\(appModel.locationRandomization.wholeMetresRadius)"
                await appModel.deviceSession.builtInTunnel.refresh()
            }
            .onChange(of: appModel.locationRandomization.wholeMetresRadius) { _, newValue in
                if !isRandomRadiusFocused {
                    randomRadiusInputText = "\(newValue)"
                }
            }
            .onChange(of: isRandomRadiusFocused) { _, focused in
                if !focused {
                    commitRandomRadiusInput()
                }
            }
        }
        .preferredColorScheme(preferredColorScheme)
        .sheet(isPresented: $isShowingDeviceSetup) {
            PairingSetupView()
                .environment(appModel)
                .environment(\.locale, appModel.resolvedLocale)
                .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .fullScreenCover(isPresented: $isReplayingOnboarding) {
            OnboardingView(isReplay: true)
                .environment(appModel)
                .environment(\.locale, appModel.resolvedLocale)
                .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .confirmationDialog(
            "Reset Roam Control?",
            isPresented: $isConfirmingReset,
            titleVisibility: .visible
        ) {
            Button("Reset App", role: .destructive) {
                Task { await resetApp() }
            }
        } message: {
            Text("Your pairing record and local choices will be removed. You will return to the welcome screen.")
        }
        .alert("Reset could not finish", isPresented: isShowingResetError) {
            Button("OK", role: .cancel) {
                resetError = nil
            }
        } message: {
            Text(resetError.map { AppLocalization.string($0) } ?? AppLocalization.string("Please try again."))
        }
    }

    // MARK: - 1. Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Theme")
                    .font(.subheadline.weight(.medium))

                themePicker
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 10) {
                Text("Map Style")
                    .font(.subheadline.weight(.medium))

                mapStylePicker
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 2. Language

    private var languageSection: some View {
        Section {
            NavigationLink {
                LanguagePickerView(selectedLanguage: appLanguageBinding)
            } label: {
                settingsDetailRow(
                    title: AppLocalization.string("Language"),
                    detail: languageDisplaySummary,
                    symbol: "globe",
                    tint: .purple
                )
            }
        } header: {
            Text("Language")
        } footer: {
            Text("Language changes apply immediately across Roam Control without restarting.")
        }
    }

    // MARK: - 3. Units

    private var unitsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Route Units")
                    .font(.subheadline.weight(.medium))

                routeUnitsPicker
            }
            .padding(.vertical, 4)

            NavigationLink {
                MovementSpeedsView(
                    speeds: movementSpeedsBinding,
                    unit: appModel.routeUnit,
                    locale: appModel.resolvedLocale
                )
            } label: {
                settingsDetailRow(
                    title: AppLocalization.string("Movement Speeds"),
                    detail: appModel.movementSpeeds.hasCustomSpeeds
                        ? AppLocalization.string("Custom")
                        : AppLocalization.string("Default"),
                    symbol: "gauge.with.dots.needle.67percent",
                    tint: .orange
                )
            }
        } header: {
            Text("Units")
        } footer: {
            Text("Applies to distances, ETA summaries, joystick readouts, and Walking, Cycling, and Driving speeds.")
        }
    }

    // MARK: - 4. Location Compatibility

    private var locationCompatibilitySection: some View {
        Section {
            Picker(selection: locationCompatibilityBinding) {
                ForEach(LocationCompatibilityMode.allCases) { mode in
                    Label(mode.localizedTitle, systemImage: mode.systemImage)
                        .tag(mode)
                }
            } label: {
                Label {
                    Text("Coordinate Mode")
                } icon: {
                    settingsIcon("globe.asia.australia", tint: .cyan)
                }
            }
            .pickerStyle(.menu)
        } header: {
            Text("Location Compatibility")
        } footer: {
            Text("For locations in Mainland China, GCJ-02 to WGS-84 coordinate correction applies only to the device's simulated coordinate. Map pins stay unchanged, and Automatic mode leaves manually entered coordinates and imported GPX tracks untouched.")
        }
    }

    // MARK: - 4b. Random Location Range

    private var locationRandomizationSection: some View {
        Section {
            Toggle(isOn: locationRandomizationEnabledBinding) {
                Label {
                    Text("Enable Random Range")
                } icon: {
                    settingsIcon("circle.dashed", tint: .green)
                }
            }
            .tint(.green)

            if appModel.locationRandomization.isEnabled {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Radius")
                            .font(.subheadline.weight(.medium))
                        randomRadiusInputControl
                        Stepper(
                            "Radius",
                            value: locationRandomizationRadiusIntBinding,
                            in: Int(LocationRandomizationPreferences.minimumRadiusMetres)...Int(LocationRandomizationPreferences.maximumRadiusMetres),
                            step: 1
                        )
                        .labelsHidden()
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack(spacing: 10) {
                        Text("Radius")
                            .font(.subheadline.weight(.medium))

                        Spacer(minLength: 8)

                        randomRadiusInputControl

                        Stepper(
                            "Radius",
                            value: locationRandomizationRadiusIntBinding,
                            in: Int(LocationRandomizationPreferences.minimumRadiusMetres)...Int(LocationRandomizationPreferences.maximumRadiusMetres),
                            step: 1
                        )
                        .labelsHidden()
                    }
                    .padding(.vertical, 2)
                }

                randomRadiusPresetRow
                    .padding(.vertical, 2)
            }
        } header: {
            Text("Random Location Range")
        } footer: {
            Text("When enabled, each fixed-location simulation picks a random point inside a circle of this radius (in metres) around your chosen pin. Route and joystick movement stay smooth. Takes effect on the next start or update.")
        }
    }

    private var randomRadiusInputControl: some View {
        HStack(spacing: 4) {
            TextField(
                "",
                text: $randomRadiusInputText,
                prompt: Text(verbatim: "5")
            )
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .font(.subheadline.weight(.semibold))
            .focused($isRandomRadiusFocused)
            .frame(width: 58)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel("Random radius in metres")
            .onChange(of: randomRadiusInputText) { _, newValue in
                let filtered = newValue.filter(\.isASCII).filter(\.isNumber)
                if filtered != newValue {
                    randomRadiusInputText = filtered
                    return
                }
                if let parsed = Int(filtered), parsed >= Int(LocationRandomizationPreferences.minimumRadiusMetres) {
                    let clamped = min(parsed, Int(LocationRandomizationPreferences.maximumRadiusMetres))
                    appModel.setLocationRandomizationRadiusMetres(Double(clamped))
                }
            }

            Text(AppLocalization.string("m"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var randomRadiusPresetRow: some View {
        let currentRadius = appModel.locationRandomization.wholeMetresRadius
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LocationRandomizationPreferences.radiusPresetsMetres, id: \.self) { preset in
                    let isSelected = currentRadius == preset
                    Button {
                        isRandomRadiusFocused = false
                        appModel.setLocationRandomizationRadiusMetres(Double(preset))
                        randomRadiusInputText = "\(preset)"
                    } label: {
                        Text(AppLocalization.format("%lld m", preset))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? Color.green.opacity(0.20) : Color.secondary.opacity(0.10),
                                in: Capsule()
                            )
                            .foregroundStyle(isSelected ? .green : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func commitRandomRadiusInput() {
        let trimmed = randomRadiusInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = Int(trimmed) {
            let clamped = min(
                max(parsed, Int(LocationRandomizationPreferences.minimumRadiusMetres)),
                Int(LocationRandomizationPreferences.maximumRadiusMetres)
            )
            appModel.setLocationRandomizationRadiusMetres(Double(clamped))
            randomRadiusInputText = "\(clamped)"
        } else {
            randomRadiusInputText = "\(appModel.locationRandomization.wholeMetresRadius)"
        }
    }

    // MARK: - 5. Device

    private var deviceSection: some View {
        Section("Device") {
            NavigationLink {
                ConnectionHealthView()
                    .environment(appModel)
            } label: {
                settingsDetailRow(
                    title: AppLocalization.string("Connection Health"),
                    detail: sessionBadgeLabel,
                    symbol: "stethoscope",
                    tint: .teal
                )
            }

            NavigationLink {
                BuiltInTunnelSettingsView()
                    .environment(appModel)
            } label: {
                settingsDetailRow(
                    title: AppLocalization.string("VPN Tunnel"),
                    detail: tunnelSettingsSummary,
                    symbol: "lock.shield",
                    tint: .blue
                )
            }

            NavigationLink {
                CellularShortcutSettingsView()
                    .environment(appModel)
            } label: {
                settingsDetailRow(
                    title: AppLocalization.string("Cellular Quick Toggle"),
                    detail: cellularQuickToggleSummary,
                    symbol: "bolt.circle.fill",
                    tint: .indigo
                )
            }

            Button {
                isShowingDeviceSetup = true
            } label: {
                pairingConnectionRow
            }
            .foregroundStyle(.primary)
        }
    }

    // MARK: - 6. Privacy

    private var privacySection: some View {
        Section {
            NavigationLink {
                LocalPrivacyView()
            } label: {
                Label {
                    Text("Privacy Details")
                } icon: {
                    settingsIcon("hand.raised.fill", tint: .green)
                }
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Roam Control runs 100% locally on this iPhone with zero analytics, zero tracking, and zero external data collection.")
        }
    }

    // MARK: - 7. Data

    private var dataSection: some View {
        Section {
            NavigationLink {
                BackupRestoreView(
                    favouriteCount: appModel.favouriteLocations.count,
                    historyCount: appModel.locationHistory.count,
                    unit: appModel.routeUnit,
                    locale: appModel.resolvedLocale,
                    exportBackupData: {
                        try appModel.exportBackupData()
                    },
                    inspectBackupData: { data in
                        try appModel.inspectBackup(from: data)
                    },
                    restoreBackupData: { data in
                        try appModel.restoreBackup(from: data)
                    }
                )
            } label: {
                settingsDetailRow(
                    title: AppLocalization.string("Backup & Restore"),
                    detail: backupSummaryBadge,
                    symbol: "externaldrive.badge.checkmark",
                    tint: .indigo
                )
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Export or restore favourites, location history, and preferences locally via Files. Pairing records stay in this iPhone's Keychain.")
        }
    }

    // MARK: - 8. About

    private var aboutSection: some View {
        Section("About") {
            NavigationLink {
                AboutRoamControlView()
            } label: {
                Label {
                    Text("About Roam Control")
                } icon: {
                    settingsIcon("info.circle.fill", tint: .blue)
                }
            }

            LabeledContent("Version", value: BiDiIsolation.isolateLTR(versionText))
            LabeledContent("Build", value: buildNumberDisplayText)
            LabeledContent("Built", value: buildDateText)

            Button {
                isReplayingOnboarding = true
            } label: {
                Label {
                    Text("Replay Introduction")
                } icon: {
                    settingsIcon("sparkles", tint: .indigo)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    // MARK: - 9. Updates

    private var updatesSection: some View {
        Section {
            Button {
                Task { await checkForUpdates() }
            } label: {
                HStack {
                    Label {
                        Text(updateCheckTitle)
                    } icon: {
                        settingsIcon(updateCheckSymbol, tint: .blue)
                    }

                    Spacer()

                    if releaseUpdateStatus == .checking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .disabled(releaseUpdateStatus == .checking)

            updateStatusDetail

            if let dismissedVersion = dismissedUpdateVersion {
                Button {
                    resetDismissedUpdate()
                } label: {
                    settingsDetailRow(
                        title: AppLocalization.string("Reset Dismissed Update"),
                        detail: BiDiIsolation.isolateLTR(dismissedVersion),
                        symbol: "arrow.uturn.backward.circle",
                        tint: .orange
                    )
                }
                .foregroundStyle(.primary)
            }
        } header: {
            Text("Updates")
        } footer: {
            Text("Checks public GitHub releases for Roam Control. No location, pairing, identifier or diagnostic data is ever sent.")
        }
    }

    // MARK: - 10. Feedback

    private var feedbackSection: some View {
        Section {
            Link(destination: Self.bugReportURL) {
                Label {
                    Text("Report a Bug")
                } icon: {
                    settingsIcon("ladybug.fill", tint: .red)
                }
            }

            Link(destination: Self.featureRequestURL) {
                Label {
                    Text("Request a Feature")
                } icon: {
                    settingsIcon("lightbulb.fill", tint: .yellow)
                }
            }
        } header: {
            Text("Feedback")
        } footer: {
            Text("GitHub may ask you to choose Bug Report or Feature Request first. For pairing or connection problems, open Connection Health and use Copy Diagnostics or Review & Export Diagnostics. Do not include pairing records, credentials or private locations.")
        }
    }

    // MARK: - 11. Reset

    private var resetSection: some View {
        Section {
            Button("Reset Roam Control", role: .destructive) {
                isConfirmingReset = true
            }
        } footer: {
            Text("This clears the pairing record and local app settings, disconnects the built-in VPN tunnel, and shows onboarding again.")
        }
    }

    // MARK: - Pickers & Row Helpers

    private func settingsIcon(_ systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func settingsDetailRow(
        title: String,
        detail: String,
        symbol: String,
        tint: Color
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                settingsIcon(symbol, tint: tint)
            }
        } else {
            Label {
                HStack(spacing: 8) {
                    Text(title)
                    Spacer(minLength: 8)
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } icon: {
                settingsIcon(symbol, tint: tint)
            }
        }
    }

    @ViewBuilder
    private var pairingConnectionRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Pairing & Connection")
                    Text(connectionLabel)
                        .font(.caption)
                        .foregroundStyle(isPairingAttentionNeeded ? .red : .secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                settingsIcon("iphone.and.arrow.forward", tint: isPairingAttentionNeeded ? .orange : .green)
            }
        } else {
            Label {
                HStack(spacing: 8) {
                    Text("Pairing & Connection")
                    Spacer(minLength: 8)
                    Text(connectionLabel)
                        .foregroundStyle(isPairingAttentionNeeded ? .red : .secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            } icon: {
                settingsIcon("iphone.and.arrow.forward", tint: isPairingAttentionNeeded ? .orange : .green)
            }
        }
    }

    @ViewBuilder
    private var themePicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Theme", selection: appearanceBinding) {
                ForEach(AppAppearance.allCases) { appearance in
                    Label(appearance.localizedTitle, systemImage: appearance.systemImage)
                        .tag(appearance)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Theme", selection: appearanceBinding) {
                ForEach(AppAppearance.allCases) { appearance in
                    Label(appearance.localizedTitle, systemImage: appearance.systemImage)
                        .tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var mapStylePicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Map Style", selection: mapStyleBinding) {
                ForEach(MapDisplayStyle.allCases) { style in
                    Text(style.localizedTitle).tag(style)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Map Style", selection: mapStyleBinding) {
                ForEach(MapDisplayStyle.allCases) { style in
                    Text(style.localizedTitle).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var routeUnitsPicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Route Units", selection: routeUnitBinding) {
                ForEach(RouteUnitPreference.allCases) { unit in
                    Text(unit.localizedTitle).tag(unit)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Route Units", selection: routeUnitBinding) {
                ForEach(RouteUnitPreference.allCases) { unit in
                    Text(unit.localizedTitle).tag(unit)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    // MARK: - Bindings & Derived Display State

    private var preferredColorScheme: ColorScheme? {
        switch appModel.appearance {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var appearanceBinding: Binding<AppAppearance> {
        Binding(
            get: { appModel.appearance },
            set: { appModel.setAppearance($0) }
        )
    }

    private var mapStyleBinding: Binding<MapDisplayStyle> {
        Binding(
            get: { appModel.mapDisplayStyle },
            set: { appModel.setMapDisplayStyle($0) }
        )
    }

    private var appLanguageBinding: Binding<AppLanguage> {
        Binding(
            get: { appModel.appLanguage },
            set: { appModel.setAppLanguage($0) }
        )
    }

    private var routeUnitBinding: Binding<RouteUnitPreference> {
        Binding(
            get: { appModel.routeUnit },
            set: { appModel.setRouteUnit($0) }
        )
    }

    private var movementSpeedsBinding: Binding<MovementSpeedPreferences> {
        Binding(
            get: { appModel.movementSpeeds },
            set: { appModel.setMovementSpeeds($0) }
        )
    }

    private var locationCompatibilityBinding: Binding<LocationCompatibilityMode> {
        Binding(
            get: { appModel.locationCompatibilityMode },
            set: { appModel.setLocationCompatibilityMode($0) }
        )
    }

    private var locationRandomizationEnabledBinding: Binding<Bool> {
        Binding(
            get: { appModel.locationRandomization.isEnabled },
            set: { enabled in
                appModel.setLocationRandomizationEnabled(enabled)
                if enabled {
                    randomRadiusInputText = "\(appModel.locationRandomization.wholeMetresRadius)"
                } else {
                    isRandomRadiusFocused = false
                }
            }
        )
    }

    private var locationRandomizationRadiusIntBinding: Binding<Int> {
        Binding(
            get: { appModel.locationRandomization.wholeMetresRadius },
            set: { newValue in
                isRandomRadiusFocused = false
                appModel.setLocationRandomizationRadiusMetres(Double(newValue))
                randomRadiusInputText = "\(appModel.locationRandomization.wholeMetresRadius)"
            }
        )
    }

    private var languageDisplaySummary: String {
        let language = appModel.appLanguage
        if language == .system {
            return language.localizedTitle
        }
        if language.nativeSubtitle == language.localizedTitle {
            return language.nativeSubtitle
        }
        return AppLocalization.format("%@ (%@)", language.localizedTitle, language.nativeSubtitle)
    }

    private var backupSummaryBadge: String {
        let count = appModel.favouriteLocations.count
        return count == 0 ? "JSON" : AppLocalization.format("%lld saved", count)
    }

    private var isPairingAttentionNeeded: Bool {
        if appModel.onDevicePairing.didExpirePairing {
            return true
        }
        switch appModel.pairingStatus {
        case .notPaired, .failed:
            return true
        case .checking, .importing, .paired:
            return false
        }
    }

    private var connectionLabel: String {
        if appModel.onDevicePairing.didExpirePairing {
            return AppLocalization.string("Timed out")
        }
        switch appModel.pairingStatus {
        case .checking:
            return AppLocalization.string("Checking")
        case .importing:
            return AppLocalization.string("Importing")
        case .notPaired:
            return AppLocalization.string("Not paired")
        case .failed:
            return AppLocalization.string("Re-pair needed")
        case .paired:
            switch appModel.connectionState {
            case .connecting:
                return AppLocalization.string("Connecting")
            case .active:
                return AppLocalization.string("Active")
            case .notConfigured, .ready, .failed:
                return AppLocalization.string("Ready")
            }
        }
    }

    private var tunnelSettingsSummary: String {
        let store = appModel.deviceSession.tunnelSelection
        if store.selectedProvider.isBuiltIn {
            let builtInLabel = AppLocalization.string("Built-in")
            if appModel.deviceSession.builtInTunnel.isConnected {
                return AppLocalization.format(
                    "%@ · %@",
                    builtInLabel,
                    appModel.deviceSession.builtInTunnel.localizedStatusTitle
                )
            }
            return AppLocalization.format(
                "%@ · %@",
                builtInLabel,
                store.verificationState.localizedStatusLabel
            )
        }
        return AppLocalization.format(
            "%@ · %@",
            store.selectedProvider.localizedShortTitle,
            store.verificationState.localizedStatusLabel
        )
    }

    private var cellularQuickToggleSummary: String {
        let shortcut = appModel.cellularShortcut
        if shortcut.isConfiguredAndEnabled {
            return shortcut.autoRestoreWhenReady
                ? AppLocalization.string("Auto-Restore")
                : AppLocalization.string("One-Tap")
        }
        return AppLocalization.string("Control Center")
    }

    private var sessionBadgeLabel: String {
        if appModel.deviceSession.isRecoveringConnection {
            return AppLocalization.string("Reconnecting")
        }
        switch appModel.deviceSession.phase {
        case .idle: return AppLocalization.string("Idle")
        case .startingTunnel: return AppLocalization.string("Starting VPN")
        case .verifyingTunnel: return AppLocalization.string("Verifying VPN")
        case .discovering, .connecting: return AppLocalization.string("Connecting")
        case .active: return AppLocalization.string("Active")
        case .stopping: return AppLocalization.string("Stopping")
        case .failed: return AppLocalization.string("Issue")
        }
    }

    private var releaseUpdateStatus: ReleaseUpdateStatus {
        appModel.updateCoordinator.status
    }

    private var dismissedUpdateVersion: String? {
        _ = updateDismissalRevision
        return appModel.updateCoordinator.dismissedVersion
    }

    private var versionText: String {
        if let releaseVersion = (Bundle.main.object(forInfoDictionaryKey: "RoamControlReleaseVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !releaseVersion.isEmpty
        {
            return releaseVersion
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let trimmed = version?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed! : "1.0"
    }

    private var buildNumberText: String? {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let trimmed = build?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    private var buildNumberDisplayText: String {
        if let buildNumberText {
            return BiDiIsolation.isolateLTR(buildNumberText)
        }
        return AppLocalization.string("Unknown")
    }

    private var localVersionSummary: String {
        let semantic = BiDiIsolation.isolateLTR(VersionComparison.canonicalVersion(from: versionText))
        guard let buildNumberText else {
            return semantic
        }
        return AppLocalization.format("%@ (Build %@)", semantic, BiDiIsolation.isolateLTR(buildNumberText))
    }

    private var buildDateText: String {
        let style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: appModel.resolvedLocale)
        if
            let timestamp = Bundle.main.object(
                forInfoDictionaryKey: "RoamControlBuildTimestamp"
            ) as? String,
            let buildDate = ISO8601DateFormatter().date(from: timestamp)
        {
            return buildDate.formatted(style)
        }

        guard
            let executableURL = Bundle.main.executableURL,
            let values = try? executableURL.resourceValues(forKeys: [.contentModificationDateKey]),
            let buildDate = values.contentModificationDate
        else { return AppLocalization.string("Unknown") }

        return buildDate.formatted(style)
    }

    private var updateCheckTitle: String {
        switch releaseUpdateStatus {
        case .checking: AppLocalization.string("Checking for Updates…")
        default: AppLocalization.string("Check for Updates")
        }
    }

    private var updateCheckSymbol: String {
        releaseUpdateStatus == .checking ? "arrow.triangle.2.circlepath" : "arrow.down.circle"
    }

    @ViewBuilder
    private var updateStatusDetail: some View {
        switch releaseUpdateStatus {
        case .idle, .checking:
            EmptyView()
        case .updateAvailable(let release):
            let semantic = BiDiIsolation.isolateLTR(release.canonicalVersion)
            Link(destination: release.releaseURL) {
                Label("Install \(semantic)", systemImage: "arrow.up.right.square")
            }
            Text("A newer public release is available: \(release.name).")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .current(let release):
            let semantic = BiDiIsolation.isolateLTR(release.canonicalVersion)
            Label("You have the latest public release (\(semantic)).", systemImage: "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(.green)
        case .newerLocalBuild(let release):
            let semantic = BiDiIsolation.isolateLTR(release.canonicalVersion)
            Link(destination: release.releaseURL) {
                Label("View public release \(semantic)", systemImage: "arrow.up.right.square")
            }
            Text("You are using a newer local build (\(localVersionSummary)).")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .noPublishedRelease:
            Label("No public GitHub release has been published yet.", systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .unavailable:
            Label("Couldn’t check GitHub right now. Try again later.", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @MainActor
    private func checkForUpdates() async {
        await appModel.updateCoordinator.checkManually()
        updateDismissalRevision += 1
    }

    private func resetDismissedUpdate() {
        appModel.updateCoordinator.reset()
        updateDismissalRevision += 1
    }

    private var isShowingResetError: Binding<Bool> {
        Binding(
            get: { resetError != nil },
            set: { if !$0 { resetError = nil } }
        )
    }

    @MainActor
    private func resetApp() async {
        do {
            try await appModel.resetApp()
            dismiss()
        } catch {
            resetError = error.localizedDescription
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppModel())
}
