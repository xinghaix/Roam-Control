import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct CellularShortcutSettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL

    let isPresentedAsSheet: Bool

    @State private var shortcutNameDraft = ""
    @State private var installStatusMessage: String?
    @State private var installStatusIsError = false
    @State private var isShowingManualGuide = false
    @FocusState private var isNameFieldFocused: Bool

    init(isPresentedAsSheet: Bool = false) {
        self.isPresentedAsSheet = isPresentedAsSheet
    }

    private var shortcutPrefs: CellularShortcutPreferences {
        appModel.cellularShortcut
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                overviewCard
                appleShortcutCard
                controlCenterCard
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("Cellular Quick Toggle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isPresentedAsSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                if isNameFieldFocused {
                    Spacer()
                    Button("Done") {
                        commitShortcutName()
                        isNameFieldFocused = false
                    }
                }
            }
        }
        .task {
            shortcutNameDraft = shortcutPrefs.shortcutName
        }
        .onChange(of: shortcutPrefs.shortcutName) { _, newValue in
            if !isNameFieldFocused {
                shortcutNameDraft = newValue
            }
        }
        .onChange(of: isNameFieldFocused) { _, focused in
            if !focused {
                commitShortcutName()
            }
        }
    }

    // MARK: - 1. Overview

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.circle.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Faster 4G/5G Startup")
                        .font(.headline)
                    Text("Cut manual cellular toggling down to one tap or a single Control Center swipe.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("When Wi-Fi is unavailable, iOS requires switching Mobile Data off briefly while the local VPN tunnel handshakes. You can automate this with an Apple Shortcut, or stay inside Control Center until Roam Control vibrates and notifies you.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: RoamGlassTokens.cardCornerRadius)
    }

    // MARK: - 2. Apple Shortcuts Integration (Plan B)

    private var appleShortcutCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Apple Shortcuts One-Tap", systemImage: "wand.and.stars")
                .font(.headline)
                .foregroundStyle(.indigo)

            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: shortcutEnabledBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable One-Tap Shortcut")
                            .font(.subheadline.weight(.medium))
                        Text("Show one-tap turn-off and restore buttons on cellular prompts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(.indigo)

                if shortcutPrefs.isEnabled {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Shortcut Name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        TextField(
                            "",
                            text: $shortcutNameDraft,
                            prompt: Text(verbatim: CellularShortcutPreferences.defaultShortcutName)
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isNameFieldFocused)
                        .font(.subheadline.monospaced())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .roamGlassSubcard(cornerRadius: 12)

                        if shortcutPrefs.shortcutName != CellularShortcutPreferences.defaultShortcutName {
                            Button {
                                isNameFieldFocused = false
                                shortcutNameDraft = CellularShortcutPreferences.defaultShortcutName
                                appModel.setCellularShortcutName(CellularShortcutPreferences.defaultShortcutName)
                            } label: {
                                Text(
                                    AppLocalization.format(
                                        "Reset Name (%@)",
                                        BiDiIsolation.isolateLTR(CellularShortcutPreferences.defaultShortcutName)
                                    )
                                )
                                .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    Divider()

                    Toggle(isOn: autoRestoreBinding) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Auto-Restore Mobile Data When Ready")
                                .font(.subheadline.weight(.medium))
                            Text("Automatically runs the shortcut to turn 4G/5G back on as soon as the location session activates in the foreground.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(.green)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            // Install & Test buttons
            VStack(spacing: 10) {
                #if canImport(UIKit)
                Button {
                    installSignedShortcut()
                } label: {
                    Label("Install Signed Shortcut", systemImage: "square.and.arrow.down.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .controlSize(.large)
                #endif

                if !shortcutPrefs.isEnabled {
                    Button {
                        appModel.setCellularShortcutEnabled(true)
                        installStatusMessage = AppLocalization.format(
                            "One-tap shortcut enabled for \"%@\". Tap Test Round-Trip below to confirm.",
                            BiDiIsolation.isolateLTR(shortcutPrefs.effectiveShortcutName)
                        )
                        installStatusIsError = false
                    } label: {
                        Label("I've Added It — Enable One-Tap", systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                } else {
                    Button {
                        commitShortcutName()
                        isNameFieldFocused = false
                        appModel.deviceSession.triggerCellularShortcut(.turnOn)
                    } label: {
                        Label("Test Shortcut Round-Trip (Safe)", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
            }

            if let verifiedDate = appModel.deviceSession.lastVerifiedShortcutDate {
                let formattedTime = verifiedDate.formatted(
                    Date.FormatStyle(date: .omitted, time: .shortened, locale: appModel.resolvedLocale)
                )
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text(
                        AppLocalization.format(
                            "Shortcut round-trip verified at %@. Roam Control can now invoke Apple Shortcuts and return automatically.",
                            formattedTime
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: .green)
            }

            if let runtimeError = appModel.deviceSession.cellularShortcutStatusMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text(runtimeError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: .orange)
            } else if let installStatusMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: installStatusIsError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                        .foregroundStyle(installStatusIsError ? .orange : .blue)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text(installStatusMessage)
                        .font(.caption)
                        .foregroundStyle(installStatusIsError ? .orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 12, tint: installStatusIsError ? .orange : .blue)
            }

            DisclosureGroup(isExpanded: $isShowingManualGuide) {
                VStack(alignment: .leading, spacing: 10) {
                    manualStepRow(
                        number: 1,
                        text: AppLocalization.format(
                            "Open Apple Shortcuts and create a shortcut named %@.",
                            BiDiIsolation.isolateLTR(CellularShortcutPreferences.defaultShortcutName)
                        )
                    )
                    manualStepRow(
                        number: 2,
                        text: AppLocalization.format(
                            "Add If (Shortcut Input is \"%@\") › Set Cellular Data (Turn Off, disable Show When Run).",
                            BiDiIsolation.isolateLTR("off")
                        )
                    )
                    manualStepRow(
                        number: 3,
                        text: AppLocalization.string(
                            "In Otherwise, add Set Cellular Data (Turn On, disable Show When Run). Roam Control automatically returns via callback."
                        )
                    )

                    Button {
                        openURL(CellularShortcutURLBuilder.createShortcutURL)
                    } label: {
                        Label("Open Apple Shortcuts", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.top, 2)
                }
                .padding(.top, 8)
            } label: {
                Text("Or Create Manually in Apple Shortcuts (3 Steps)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(12)
            .roamGlassSubcard(cornerRadius: 12)

            Text(
                AppLocalization.format(
                    "The first time Roam Control runs your shortcut, iOS asks once for permission to open Shortcuts. Safe Test only sends \"%@\" so it will not interrupt your internet connection.",
                    BiDiIsolation.isolateLTR("on")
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

    // MARK: - 3. Single-Swipe Control Center (Plan A)

    private var controlCenterCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Single-Swipe Control Center", systemImage: "switch.2")
                .font(.headline)
                .foregroundStyle(.teal)

            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: readyFeedbackBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ready Vibration & Banner Alert")
                            .font(.subheadline.weight(.medium))
                        Text("Starts the VPN immediately while Control Center is open, vibrates and notifies you when ready, and auto-closes once 4G/5G returns.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(.teal)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)

            VStack(alignment: .leading, spacing: 10) {
                Text("Add a Standalone Cellular Data Control")
                    .font(.subheadline.weight(.semibold))

                manualStepRow(
                    number: 1,
                    text: AppLocalization.string("Swipe down from the top-right corner to open Control Center.")
                )
                manualStepRow(
                    number: 2,
                    text: AppLocalization.string("Touch and hold an empty area, tap Add a Control, and search for Cellular Data.")
                )
                manualStepRow(
                    number: 3,
                    text: AppLocalization.string("Place the standalone Cellular Data button on the first page so you never have to open the Connectivity folder. You can also assign the shortcut to the Action Button or Back Tap.")
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16, tint: .teal)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - Helpers

    private func manualStepRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: "\(number)")
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(.blue, in: Circle())
                .accessibilityHidden(true)

            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var shortcutEnabledBinding: Binding<Bool> {
        Binding(
            get: { shortcutPrefs.isEnabled },
            set: { appModel.setCellularShortcutEnabled($0) }
        )
    }

    private var autoRestoreBinding: Binding<Bool> {
        Binding(
            get: { shortcutPrefs.autoRestoreWhenReady },
            set: { appModel.setCellularShortcutAutoRestore($0) }
        )
    }

    private var readyFeedbackBinding: Binding<Bool> {
        Binding(
            get: { shortcutPrefs.readyFeedbackEnabled },
            set: { appModel.setCellularReadyFeedbackEnabled($0) }
        )
    }

    private func commitShortcutName() {
        let trimmed = shortcutNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            shortcutNameDraft = shortcutPrefs.effectiveShortcutName
        } else {
            appModel.setCellularShortcutName(trimmed)
            shortcutNameDraft = appModel.cellularShortcut.shortcutName
        }
    }

    #if canImport(UIKit)
    private func installSignedShortcut() {
        appModel.deviceSession.clearCellularShortcutStatusMessage()
        if SignedShortcutInstaller.shared.presentInstallSheet() {
            installStatusIsError = false
            installStatusMessage = AppLocalization.format(
                "Choose Shortcuts › Add Shortcut to import \"%@\", then return here and enable One-Tap.",
                BiDiIsolation.isolateLTR(CellularShortcutPreferences.defaultShortcutName)
            )
        } else {
            installStatusIsError = true
            installStatusMessage = AppLocalization.string(
                "Could not open the bundled shortcut file. Use the 3-step manual guide below instead."
            )
        }
    }
    #endif

    private var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color.clear
        #endif
    }
}
