import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct OnboardingView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedPage = 0
    @State private var isShowingBackupPicker = false
    @State private var pendingBackupRestore: OnboardingPendingBackup?
    @State private var restoredBackupSummary: BackupRestoreSummary?
    @State private var backupErrorMessage: String?

    let isReplay: Bool
    private let pages = OnboardingPage.pages

    init(isReplay: Bool = false) {
        self.isReplay = isReplay
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.blue.opacity(colorScheme == .dark ? 0.22 : 0.16),
                    Color.cyan.opacity(colorScheme == .dark ? 0.10 : 0.07),
                    backgroundColor
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                if let restoredBackupSummary {
                    restoredBackupBanner(restoredBackupSummary)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .transition(.opacity)
                }

                TabView(selection: $selectedPage) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                        OnboardingPageView(page: page)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                bottomControls
            }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $isShowingBackupPicker) {
            CopyDocumentImportPicker(
                contentTypes: RoamDocumentContentTypes.backupImportTypes,
                onPickFile: { copiedURL in
                    isShowingBackupPicker = false
                    handleImportedBackupFile(at: copiedURL)
                },
                onCancel: {
                    isShowingBackupPicker = false
                }
            )
            .ignoresSafeArea()
        }
        #endif
        .sheet(item: $pendingBackupRestore) { pending in
            OnboardingBackupConfirmationSheet(
                pending: pending,
                locale: appModel.resolvedLocale,
                onConfirm: {
                    confirmBackupRestore(pending)
                },
                onCancel: {
                    pendingBackupRestore = nil
                }
            )
        }
        .alert("Couldn't Restore Backup", isPresented: isShowingBackupError) {
            Button("OK", role: .cancel) {
                backupErrorMessage = nil
            }
        } message: {
            Text(
                backupErrorMessage.map { AppLocalization.string($0) }
                    ?? AppLocalization.string("Please select a valid Roam Control backup file.")
            )
        }
    }

    // MARK: - Chrome

    private var headerBar: some View {
        ZStack {
            Text(verbatim: "ROAM CONTROL")
                .font(.caption.weight(.bold))
                .tracking(2.2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .roamGlassPill()

            if isReplay {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .roamGlassCircle(size: 38, interactive: true)
                    .accessibilityLabel("Close introduction")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private func restoredBackupBanner(_ summary: BackupRestoreSummary) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Backup Restored")
                    .font(.subheadline.weight(.semibold))
                Text("Restored \(summary.favouritesCount) favourites, \(summary.historyCount) recent locations, and preferences. Pairing is set up separately next.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .green)
        .accessibilityElement(children: .combine)
    }

    private var bottomControls: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == selectedPage ? Color.blue : Color.secondary.opacity(0.28))
                        .frame(width: index == selectedPage ? 24 : 8, height: 8)
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.3),
                            value: selectedPage
                        )
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLocalization.format("Page %lld of %lld", selectedPage + 1, pages.count))

            VStack(spacing: 10) {
                Button {
                    advance()
                } label: {
                    HStack {
                        Text(finalButtonTitle)
                        Image(systemName: finalButtonSymbol)
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if !isReplay {
                    Button {
                        isShowingBackupPicker = true
                    } label: {
                        Label("Restore from Backup", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
        .padding(18)
        .roamGlassCard(cornerRadius: 26)
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    // MARK: - Actions

    private var isLastPage: Bool {
        selectedPage == pages.count - 1
    }

    private func advance() {
        if isLastPage {
            if isReplay {
                dismiss()
            } else {
                appModel.completeOnboarding()
            }
        } else {
            if reduceMotion {
                selectedPage += 1
            } else {
                withAnimation {
                    selectedPage += 1
                }
            }
        }
    }

    private var finalButtonTitle: String {
        if !isLastPage { return AppLocalization.string("Continue") }
        return isReplay ? AppLocalization.string("Done") : AppLocalization.string("Set Up This iPhone")
    }

    private var finalButtonSymbol: String {
        if !isLastPage { return "arrow.right" }
        return isReplay ? "checkmark" : "iphone.and.arrow.forward"
    }

    private func handleImportedBackupFile(at copiedURL: URL) {
        defer {
            cleanupTemporaryFileIfInsideTemp(copiedURL)
        }

        do {
            let data = try Data(contentsOf: copiedURL)
            let summary = try appModel.inspectBackup(from: data)
            pendingBackupRestore = OnboardingPendingBackup(
                summary: summary,
                data: data,
                fileName: copiedURL.lastPathComponent
            )
        } catch let codecError as BackupCodecError {
            backupErrorMessage = codecError.localizedDescription
        } catch {
            backupErrorMessage = error.localizedDescription
        }
    }

    private func confirmBackupRestore(_ pending: OnboardingPendingBackup) {
        do {
            let restored = try appModel.restoreBackup(from: pending.data)
            pendingBackupRestore = nil
            restoredBackupSummary = restored
        } catch let codecError as BackupCodecError {
            pendingBackupRestore = nil
            backupErrorMessage = codecError.localizedDescription
        } catch {
            pendingBackupRestore = nil
            backupErrorMessage = error.localizedDescription
        }
    }

    private func cleanupTemporaryFileIfInsideTemp(_ url: URL) {
        let tempPath = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        if filePath.hasPrefix(tempPath) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private var isShowingBackupError: Binding<Bool> {
        Binding(
            get: { backupErrorMessage != nil },
            set: { if !$0 { backupErrorMessage = nil } }
        )
    }

    private var backgroundColor: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemBackground)
        #else
        Color.clear
        #endif
    }
}

// MARK: - Onboarding Page View

private struct OnboardingPageView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let page: OnboardingPage

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 24) {
                    Spacer(minLength: 14)

                    Image(systemName: page.symbol)
                        .font(.system(
                            size: dynamicTypeSize.isAccessibilitySize ? 44 : 58,
                            weight: .semibold
                        ))
                        .foregroundStyle(.white)
                        .frame(
                            width: dynamicTypeSize.isAccessibilitySize ? 92 : 124,
                            height: dynamicTypeSize.isAccessibilitySize ? 92 : 124
                        )
                        .background(
                            LinearGradient(
                                colors: page.colors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(
                                cornerRadius: dynamicTypeSize.isAccessibilitySize ? 24 : 32,
                                style: .continuous
                            )
                        )
                        .shadow(color: page.colors[0].opacity(0.28), radius: 22, y: 12)
                        .accessibilityHidden(true)

                    VStack(spacing: 12) {
                        Text(AppLocalization.string(page.title))
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(AppLocalization.string(page.message))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 26)

                    if !page.highlights.isEmpty {
                        highlightsCard(page.highlights, accent: page.colors[0])
                            .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 14)
                }
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
    }

    private func highlightsCard(_ items: [OnboardingHighlight], accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                let localizedTitle = AppLocalization.string(item.title)
                let localizedDetail = AppLocalization.string(item.detail)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(item.tint)
                        .frame(width: 22)
                        .padding(.top, 1)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(localizedTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(localizedDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AppLocalization.format("%@. %@", localizedTitle, localizedDetail))

                if index < items.count - 1 {
                    Divider()
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22, tint: accent.opacity(0.12))
    }
}

// MARK: - Onboarding Page Model

private struct OnboardingHighlight {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
}

private struct OnboardingPage {
    let symbol: String
    let title: String
    let message: String
    let colors: [Color]
    let highlights: [OnboardingHighlight]

    static let pages: [OnboardingPage] = [
        OnboardingPage(
            symbol: "location.viewfinder",
            title: "Welcome to Roam Control",
            message: "Choose, test, and move your iPhone's reported location from one clean, local-first map.",
            colors: [.blue, .cyan],
            highlights: [
                OnboardingHighlight(
                    symbol: "mappin.and.ellipse",
                    tint: .blue,
                    title: "Fixed Locations & Coordinates",
                    detail: "Search places, drop map pins, or type exact coordinates with Mainland China compatibility."
                ),
                OnboardingHighlight(
                    symbol: "figure.walk.motion",
                    tint: .teal,
                    title: "Walking, Cycling & Driving",
                    detail: "Follow Apple Maps, manual, freehand, or imported GPX routes at customizable speeds."
                ),
                OnboardingHighlight(
                    symbol: "gamecontroller.fill",
                    tint: .orange,
                    title: "360° Live Joystick",
                    detail: "Steer freely in real time and release to hold your exact position."
                )
            ]
        ),
        OnboardingPage(
            symbol: "point.topleft.down.to.point.bottomright.curvepath.fill",
            title: "Routes, GPX & Joystick",
            message: "Switch smoothly between fixed locations, custom routes, GPX tracks, and live joystick movement.",
            colors: [.indigo, .blue],
            highlights: [
                OnboardingHighlight(
                    symbol: "scribble.variable",
                    tint: .indigo,
                    title: "Manual, Freehand & GPX",
                    detail: "Draw paths directly on the map or import and export standard GPX route files."
                ),
                OnboardingHighlight(
                    symbol: "location.north.line.fill",
                    tint: .blue,
                    title: "Follow Mode & Return Trips",
                    detail: "Keep the map locked onto live movement, pause anytime, or reverse the journey back."
                )
            ]
        ),
        OnboardingPage(
            symbol: "lock.shield.fill",
            title: "Built-in VPN & One-Time Pairing",
            message: "Pair this iPhone privately once on-device. Roam Control manages its own built-in local VPN tunnel automatically.",
            colors: [.green, .teal],
            highlights: [
                OnboardingHighlight(
                    symbol: "network",
                    tint: .green,
                    title: "Built-in Local VPN Tunnel",
                    detail: "Starts automatically for location sessions and disconnects when real location is restored — no external tunnel app needed."
                ),
                OnboardingHighlight(
                    symbol: "iphone.and.arrow.forward",
                    tint: .teal,
                    title: "Private Keychain Pairing",
                    detail: "Generated locally on your iPhone and stored strictly inside Keychain."
                )
            ]
        ),
        OnboardingPage(
            symbol: "hand.raised.fill",
            title: "100% Local & Private",
            message: "Roam Control runs completely on this iPhone with zero analytics, zero tracking, and zero external data collection.",
            colors: [.indigo, .purple],
            highlights: [
                OnboardingHighlight(
                    symbol: "checkmark.shield.fill",
                    tint: .green,
                    title: "Zero Analytics & Zero Tracking",
                    detail: "No usage counters, no installation identifiers, and no background reporting endpoints."
                ),
                OnboardingHighlight(
                    symbol: "externaldrive.badge.checkmark",
                    tint: .indigo,
                    title: "Portable Local Backups",
                    detail: "Restore favourites, history, and preferences from a backup now, or export anytime in Settings."
                )
            ]
        )
    ]
}

// MARK: - Onboarding Backup Confirmation

private struct OnboardingPendingBackup: Identifiable {
    let id = UUID()
    let summary: BackupRestoreSummary
    let data: Data
    let fileName: String
}

private struct OnboardingBackupConfirmationSheet: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let pending: OnboardingPendingBackup
    let locale: Locale
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [.blue, .cyan],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 64, height: 64)

                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .accessibilityHidden(true)

                        Text("Restore Backup During Setup")
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)

                        Text("Review what will be restored from this local backup before applying it.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 4)

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "key.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Pairing Is Set Up Separately Afterward")
                                .font(.subheadline.weight(.semibold))
                            Text("Backups never contain Keychain pairing records. After restoring your places and preferences, continue onboarding to pair this iPhone.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .roamGlassSubcard(cornerRadius: 16, tint: .orange)
                    .accessibilityElement(children: .combine)

                    VStack(alignment: .leading, spacing: 10) {
                        summaryRow(
                            AppLocalization.string("File"),
                            value: BiDiIsolation.isolateLTR(pending.fileName)
                        )
                        Divider()
                        summaryRow(
                            AppLocalization.string("Created"),
                            value: pending.summary.createdAt.formatted(
                                Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
                            )
                        )
                        Divider()
                        summaryRow(
                            AppLocalization.string("Format"),
                            value: AppLocalization.format(
                                "Schema %@",
                                BiDiIsolation.isolateLTR("v\(pending.summary.schemaVersion)")
                            )
                        )
                    }
                    .padding(14)
                    .roamGlassSubcard(cornerRadius: 16)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Items to Restore")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        summaryRow(AppLocalization.string("Favourites"), value: "\(pending.summary.favouritesCount)")
                        Divider()
                        summaryRow(AppLocalization.string("Location history"), value: "\(pending.summary.historyCount)")
                        Divider()
                        summaryRow(AppLocalization.string("Appearance"), value: pending.summary.appearance.localizedTitle)
                        Divider()
                        summaryRow(AppLocalization.string("Map style"), value: pending.summary.mapDisplayStyle.localizedTitle)
                        Divider()
                        summaryRow(AppLocalization.string("Route units"), value: pending.summary.routeUnit.localizedTitle)
                        Divider()
                        summaryRow(AppLocalization.string("Location compatibility"), value: pending.summary.locationCompatibilityMode.localizedTitle)
                        Divider()
                        summaryRow(AppLocalization.string("App language"), value: pending.summary.appLanguage.localizedTitle)
                        Divider()
                        summaryRow(AppLocalization.string("Movement speeds"), value: formattedSpeedsSummary)
                    }
                    .padding(14)
                    .roamGlassSubcard(cornerRadius: 16)

                    VStack(spacing: 10) {
                        Button(action: onConfirm) {
                            Label("Restore Backup", systemImage: "checkmark.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)

                        Button("Cancel", role: .cancel, action: onCancel)
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
            }
            .navigationTitle("Confirm Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
        }
    }

    private var formattedSpeedsSummary: String {
        let speeds = pending.summary.movementSpeeds
        let unit = pending.summary.routeUnit
        let walk = MovementFormatting.formatSpeed(speeds.speed(for: .walking), unit: unit, locale: locale)
        let cycle = MovementFormatting.formatSpeed(speeds.speed(for: .cycling), unit: unit, locale: locale)
        let drive = MovementFormatting.formatSpeed(speeds.speed(for: .driving), unit: unit, locale: locale)
        return "\(walk) · \(cycle) · \(drive)"
    }

    private func summaryRow(_ title: String, value: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.subheadline.weight(.semibold))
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
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }
}

#Preview {
    OnboardingView()
        .environment(AppModel())
}
