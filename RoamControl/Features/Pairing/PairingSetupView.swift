import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

struct PairingSetupView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @State private var isImporting = false
    @State private var isShowingSettingsReadySheet = false
    @State private var isConfirmingRemoval = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard
                    requirementsCard
                    privacyCard
                }
                .padding(16)
            }
            .background(groupedBackground)
            .navigationTitle("Device Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $isImporting) {
            CopyDocumentImportPicker(
                contentTypes: allowedPairingTypes,
                onPickFile: { copiedURL in
                    isImporting = false
                    Task {
                        await importCopiedPairingFile(at: copiedURL)
                    }
                },
                onCancel: {
                    isImporting = false
                }
            )
            .ignoresSafeArea()
        }
        #endif
        .sheet(isPresented: $isShowingSettingsReadySheet) {
            GetSettingsReadySheet(
                onStartPairing: {
                    appModel.startOnDevicePairing()
                },
                onCancel: {
                    isShowingSettingsReadySheet = false
                }
            )
        }
        .confirmationDialog(
            "Remove this pairing record?",
            isPresented: $isConfirmingRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove Pairing", role: .destructive) {
                Task { await appModel.removePairingRecord() }
            }
        } message: {
            Text("Roam Control will need a new RPPairing file before it can connect again.")
        }
    }

    // MARK: - Cards

    private var statusCard: some View {
        setupCard {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: statusSymbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 32)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(statusTitle)
                        .font(.headline)
                    Text(statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLocalization.format("%@. %@", statusTitle, statusMessage))

            if case .paired(let summary) = appModel.pairingStatus {
                VStack(alignment: .leading, spacing: 10) {
                    pairingDetail(
                        title: AppLocalization.string("Fingerprint"),
                        value: BiDiIsolation.isolateLTR(summary.fingerprint),
                        monospaced: true
                    )

                    Divider()

                    pairingDetail(
                        title: AppLocalization.string("Added"),
                        value: summary.importedAt.formatted(
                            Date.FormatStyle(date: .abbreviated, time: .shortened, locale: appModel.resolvedLocale)
                        )
                    )
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 16, tint: .green)

                VStack(spacing: 10) {
                    Button {
                        isImporting = true
                    } label: {
                        Label("Replace Pairing File", systemImage: "doc.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button("Remove Pairing", role: .destructive) {
                        isConfirmingRemoval = true
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
                }
            } else {
                pairingProgress

                if appModel.onDevicePairing.didExpirePairing {
                    expiryGuidanceCard
                }

                if appModel.onDevicePairing.isNotificationAuthorizationDenied {
                    notificationBannersDisabledCard
                }

                if appModel.onDevicePairing.isLocationKeepAliveDenied && appModel.onDevicePairing.isAvailableOnThisDevice {
                    locationKeepAliveDisabledCard
                }

                if appModel.onDevicePairing.isAvailableOnThisDevice {
                    if appModel.onDevicePairing.isRunning {
                        Button("Cancel Pairing", role: .cancel) {
                            appModel.cancelOnDevicePairing()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                    } else if shouldShowDirectRetryButton {
                        VStack(spacing: 10) {
                            Button {
                                appModel.startOnDevicePairing()
                            } label: {
                                Label("Try Pairing Again", systemImage: "arrow.clockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(isBusy)

                            Button {
                                isShowingSettingsReadySheet = true
                            } label: {
                                Label("Open Settings Preparation Guide", systemImage: "gearshape.2")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isBusy)
                        }
                    } else {
                        Button {
                            isShowingSettingsReadySheet = true
                        } label: {
                            Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(isBusy)
                    }
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "iphone")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(
                            appModel.onDevicePairing.isSupportingOSForOnDevicePairing
                                ? "On-device pairing needs your physical iPhone."
                                : "On-device pairing requires iOS 27 or later. On iOS 26, generate an RPPairing file on a computer and tap Import Existing File below."
                        )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 14)
                }

                Button {
                    isImporting = true
                } label: {
                    Label("Import Existing File", systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(isBusy)
            }
        }
    }

    private var expiryGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("How to Recover", systemImage: "clock.badge.exclamationmark.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text(expiryRecoveryGuidanceText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .orange)
        .accessibilityElement(children: .combine)
    }

    private var notificationBannersDisabledCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Notifications Are Turned Off", systemImage: "bell.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Allow notifications so Roam Control can show the six-digit pairing code banner directly over Settings without switching apps.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            #if canImport(UIKit)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Open Notification Settings", systemImage: "bell.badge")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #endif
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .orange)
    }

    private var locationKeepAliveDisabledCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Background Keep-Alive Is Off", systemImage: "location.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Allow Location access (While Using the App) so Roam Control stays active in the background for up to 3 minutes while you confirm the pairing code in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            #if canImport(UIKit)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Open App Settings", systemImage: "gear")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #endif
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .orange)
    }

    @ViewBuilder
    private var pairingProgress: some View {
        switch appModel.onDevicePairing.phase {
        case .idle, .success, .failed:
            EmptyView()

        case .preparing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Preparing a secure pairing session…")
                    .font(.subheadline)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16, tint: .blue)

        case .waitingForSettings:
            VStack(alignment: .leading, spacing: 10) {
                Text("Finish in Settings")
                    .font(.subheadline.weight(.semibold))
                instructionRow("Open Settings › Privacy & Security › Developer Mode.")
                instructionRow("Tap Pair with Roam Control.")
                instructionRow("If iOS prompts to Enter Passcode first, enter this iPhone's lock-screen passcode.")
                instructionRow("Enter the six-digit code from the notification banner, or return here to view it.")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16, tint: .blue)

        case .showingPIN(let pin):
            let spacedPIN = pin.map(String.init).joined(separator: " ")
            VStack(alignment: .leading, spacing: 8) {
                Text("Enter this code in Settings")
                    .font(.subheadline.weight(.semibold))

                Text(BiDiIsolation.isolateLTR(spacedPIN))
                    .font(.largeTitle.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(.blue)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(
                        AppLocalization.format("Pairing code %@", BiDiIsolation.isolatePairingPIN(pin))
                    )

                Text("The code is generated on this iPhone and expires with this pairing attempt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16, tint: .blue)

        case .storing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Securing the pairing record in Keychain…")
                    .font(.subheadline)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16, tint: .blue)

        case .cancelling:
            HStack(spacing: 10) {
                ProgressView()
                Text("Stopping pairing…")
                    .font(.subheadline)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
    }

    private var requirementsCard: some View {
        setupCard {
            Text("Before connecting")
                .font(.headline)

            VStack(alignment: .leading, spacing: 12) {
                requirementRow(number: "1", text: "Pair this iPhone here, or import its existing RPPairing file.")
                requirementRow(number: "2", text: "Allow Roam Control to add its built-in local VPN configuration when you start your first location session.")
                requirementRow(number: "3", text: "Keep Developer Mode enabled on this iPhone.")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            Text("On-device pairing runs locally on a physical iPhone. The simulator can preview this screen, but Apple only exposes the real handshake on hardware.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var privacyCard: some View {
        setupCard {
            Label("Stored securely", systemImage: "lock.shield.fill")
                .font(.headline)
                .foregroundStyle(.green)

            Text("The pairing record is generated or checked locally on this iPhone, then stored strictly inside its Keychain. Roam Control never uploads it or includes it in backups.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private func setupCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassCard(cornerRadius: 22)
    }

    private func requirementRow(number: String, text: String) -> some View {
        let localizedText = AppLocalization.string(text)
        return HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(.blue, in: Circle())
                .accessibilityHidden(true)

            Text(localizedText)
                .font(.subheadline)
                .padding(.top, 2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("Step %@. %@", number, localizedText))
    }

    private func instructionRow(_ text: String) -> some View {
        let localizedText = AppLocalization.string(text)
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.blue)
                .padding(.top, 3)
                .accessibilityHidden(true)
            Text(localizedText)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localizedText)
    }

    private func pairingDetail(
        title: String,
        value: String,
        monospaced: Bool = false
    ) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(monospaced ? .caption.monospaced() : .caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(value)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
                }
                .font(monospaced ? .caption.monospaced() : .caption)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }

    @MainActor
    private func importCopiedPairingFile(at copiedURL: URL) async {
        defer {
            cleanupTemporaryFileIfInsideTemp(copiedURL)
        }
        await appModel.importPairingRecord(from: copiedURL)
    }

    private func cleanupTemporaryFileIfInsideTemp(_ url: URL) {
        let tempPath = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        if filePath.hasPrefix(tempPath) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private var allowedPairingTypes: [UTType] {
        var types: [UTType] = [.propertyList]
        if let mobileDevicePairing = UTType(filenameExtension: "mobiledevicepairing") {
            types.append(mobileDevicePairing)
        }
        if let rpPairing = UTType(filenameExtension: "rppairing") {
            types.append(rpPairing)
        }
        return types
    }

    private var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color.clear
        #endif
    }

    private var isBusy: Bool {
        appModel.pairingStatus == .checking
            || appModel.pairingStatus == .importing
            || appModel.onDevicePairing.isRunning
    }

    private var shouldShowDirectRetryButton: Bool {
        if appModel.onDevicePairing.didExpirePairing {
            return true
        }
        if case .failed = appModel.onDevicePairing.phase {
            return true
        }
        return false
    }

    private var expiryRecoveryGuidanceText: String {
        if let guidance = appModel.onDevicePairing.expiryRecoveryGuidance, !guidance.isEmpty {
            return AppLocalization.string(guidance)
        }
        return AppLocalization.string(
            OnDevicePairingCoordinator.expiryDetails(
                for: appModel.onDevicePairing.lastActivePhaseBeforeExpiry
            ).guidance
        )
    }

    private var statusSymbol: String {
        if appModel.onDevicePairing.didExpirePairing {
            return "clock.badge.exclamationmark.fill"
        }

        switch appModel.onDevicePairing.phase {
        case .preparing, .waitingForSettings, .showingPIN, .storing, .cancelling:
            return "iphone.radiowaves.left.and.right"
        case .failed:
            return "exclamationmark.triangle.fill"
        case .idle, .success:
            break
        }

        switch appModel.pairingStatus {
        case .checking, .importing: return "arrow.triangle.2.circlepath"
        case .notPaired: return "iphone.badge.exclamationmark"
        case .paired: return "checkmark.shield.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        if appModel.onDevicePairing.didExpirePairing {
            return .orange
        }

        switch appModel.onDevicePairing.phase {
        case .preparing, .waitingForSettings, .showingPIN, .storing, .cancelling:
            return .blue
        case .failed:
            return .red
        case .idle, .success:
            break
        }

        switch appModel.pairingStatus {
        case .checking, .importing: return .blue
        case .notPaired: return .orange
        case .paired: return .green
        case .failed: return .red
        }
    }

    private var statusTitle: String {
        if appModel.onDevicePairing.didExpirePairing {
            return AppLocalization.string("Pairing timed out")
        }

        switch appModel.onDevicePairing.phase {
        case .preparing: return AppLocalization.string("Preparing pairing")
        case .waitingForSettings: return AppLocalization.string("Ready in Settings")
        case .showingPIN: return AppLocalization.string("Pairing code ready")
        case .storing: return AppLocalization.string("Finishing pairing")
        case .cancelling: return AppLocalization.string("Stopping pairing")
        case .failed: return AppLocalization.string("Pairing problem")
        case .idle, .success: break
        }

        switch appModel.pairingStatus {
        case .checking: return AppLocalization.string("Checking this iPhone")
        case .importing: return AppLocalization.string("Checking pairing file")
        case .notPaired: return AppLocalization.string("Pairing required")
        case .paired: return AppLocalization.string("Pairing file ready")
        case .failed: return AppLocalization.string("Pairing problem")
        }
    }

    private var statusMessage: String {
        switch appModel.onDevicePairing.phase {
        case .preparing:
            return AppLocalization.string("Starting a private session on this iPhone.")
        case .waitingForSettings:
            return AppLocalization.string("Roam Control is visible to the iOS pairing screen.")
        case .showingPIN:
            return AppLocalization.string("Enter the six-digit code in Settings to confirm.")
        case .storing:
            return AppLocalization.string("The handshake worked. Saving its keys securely.")
        case .cancelling:
            return AppLocalization.string("Closing the local session and advertisement.")
        case .failed(let message):
            return AppLocalization.string(message)
        case .idle, .success:
            break
        }

        switch appModel.pairingStatus {
        case .checking:
            return AppLocalization.string("Looking for a securely stored pairing record.")
        case .importing:
            return AppLocalization.string("Validating the record and its keys.")
        case .notPaired:
            if appModel.onDevicePairing.isAvailableOnThisDevice {
                return AppLocalization.string("Create the pairing securely on this iPhone, or import an existing file.")
            } else if !appModel.onDevicePairing.isSupportingOSForOnDevicePairing {
                return AppLocalization.string("Import an existing RPPairing file generated on your computer.")
            } else {
                return AppLocalization.string("Connect your physical iPhone to create the pairing, or import an existing file.")
            }
        case .paired:
            return AppLocalization.string("Roam Control will start its built-in local VPN automatically when you begin a location session.")
        case .failed(let message):
            return AppLocalization.string(message)
        }
    }
}

#Preview {
    PairingSetupView()
        .environment(AppModel())
}
