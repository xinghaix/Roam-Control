import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Redesigned glass/grouped Backup & Restore screen (0.9.4 / 0.9.5 / 0.9.6).
///
/// Clearly separates included and excluded data, exports `.json` backups via
/// `DocumentExportPicker`, and restores backups via the SideStore/re-signed-safe
/// `CopyDocumentImportPicker` with a full confirmation summary before applying.
struct BackupRestoreView: View {
    @Environment(\.locale) private var environmentLocale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let favouriteCount: Int?
    let historyCount: Int?
    let unit: RouteUnitPreference
    let locale: Locale?
    let exportBackupData: @MainActor () throws -> Data
    private let inspectBackupData: @MainActor (Data) throws -> BackupRestoreSummary
    private let applyBackupData: @MainActor (Data) throws -> BackupRestoreSummary

    @State private var exportSession: BackupExportSession?
    @State private var isShowingImportPicker = false
    @State private var pendingRestore: PendingBackupRestore?
    @State private var feedbackBanner: FeedbackBanner?

    init(
        favouriteCount: Int? = nil,
        historyCount: Int? = nil,
        unit: RouteUnitPreference = .defaultForLocale(),
        locale: Locale? = nil,
        exportBackupData: @escaping @MainActor () throws -> Data,
        onRestoreBackup: @escaping @MainActor (RoamControlBackup) throws -> Void
    ) {
        self.favouriteCount = favouriteCount
        self.historyCount = historyCount
        self.unit = unit
        self.locale = locale
        self.exportBackupData = exportBackupData
        let fallbackLocale = locale ?? .current
        self.inspectBackupData = { data in
            let backup = try BackupCodec.decode(data: data)
            return try Self.summary(from: backup, locale: fallbackLocale)
        }
        self.applyBackupData = { data in
            let backup = try BackupCodec.decode(data: data)
            let summary = try Self.summary(from: backup, locale: fallbackLocale)
            try onRestoreBackup(backup)
            return summary
        }
    }

    init(
        favouriteCount: Int? = nil,
        historyCount: Int? = nil,
        unit: RouteUnitPreference = .defaultForLocale(),
        locale: Locale? = nil,
        exportBackupData: @escaping @MainActor () throws -> Data,
        inspectBackupData: @escaping @MainActor (Data) throws -> BackupRestoreSummary,
        restoreBackupData: @escaping @MainActor (Data) throws -> BackupRestoreSummary
    ) {
        self.favouriteCount = favouriteCount
        self.historyCount = historyCount
        self.unit = unit
        self.locale = locale
        self.exportBackupData = exportBackupData
        self.inspectBackupData = inspectBackupData
        self.applyBackupData = restoreBackupData
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let banner = feedbackBanner {
                    feedbackBannerCard(banner)
                        .transition(.opacity)
                }

                actionsCard
                privacyNoticeCard
                includedSectionCard
                excludedSectionCard
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("Backup & Restore")
        .navigationBarTitleDisplayMode(.inline)
        #if canImport(UIKit)
        .sheet(item: $exportSession, onDismiss: {
            cleanupTemporaryExportFile()
        }) { session in
            DocumentExportPicker(
                url: session.url,
                onExport: { _ in
                    let fileName = session.fileName
                    cleanupTemporaryFile(at: session.url)
                    exportSession = nil
                    feedbackBanner = FeedbackBanner(
                        kind: .success,
                        title: AppLocalization.string("Backup Created"),
                        message: AppLocalization.format(
                            "Saved %@. Keep this file in a safe place outside Roam Control.",
                            BiDiIsolation.isolateLTR(fileName)
                        )
                    )
                },
                onCancel: {
                    cleanupTemporaryFile(at: session.url)
                    exportSession = nil
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $isShowingImportPicker) {
            CopyDocumentImportPicker(
                contentTypes: RoamDocumentContentTypes.backupImportTypes,
                onPickFile: { copiedURL in
                    isShowingImportPicker = false
                    handleImportedBackupFile(at: copiedURL)
                },
                onCancel: {
                    isShowingImportPicker = false
                }
            )
            .ignoresSafeArea()
        }
        #endif
        .sheet(item: $pendingRestore) { pending in
            BackupRestoreConfirmationSheet(
                pending: pending,
                locale: resolvedLocale,
                onConfirm: {
                    applyRestore(pending)
                },
                onCancel: {
                    pendingRestore = nil
                }
            )
        }
    }

    // MARK: - Sections

    private var actionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 32)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Local JSON Backup")
                        .font(.headline)

                    Text("Export your saved places and supported preferences to Files, or restore an existing Roam Control backup.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(action: startBackupExport) {
                Label("Create Backup", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button {
                feedbackBanner = nil
                isShowingImportPicker = true
            } label: {
                Label("Restore Backup", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var privacyNoticeCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Store Backups Safely")
                    .font(.subheadline.weight(.semibold))

                Text("Backup files are unencrypted JSON files that contain your saved place names and coordinates. Save them only in locations you trust and avoid sharing them publicly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .orange)
        .accessibilityElement(children: .combine)
    }

    private var includedSectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Included in Backup", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)

            VStack(spacing: 10) {
                checklistRow(
                    symbol: "heart.fill",
                    tint: .pink,
                    title: AppLocalization.string("Favourites"),
                    detail: favouriteCount.map { AppLocalization.format("%lld saved", $0) }
                )
                Divider()
                checklistRow(
                    symbol: "clock.arrow.circlepath",
                    tint: .blue,
                    title: AppLocalization.string("Location history"),
                    detail: historyCount.map { AppLocalization.format("%lld recent", $0) }
                )
                Divider()
                checklistRow(
                    symbol: "paintbrush.fill",
                    tint: .indigo,
                    title: AppLocalization.string("Appearance & map style"),
                    detail: nil
                )
                Divider()
                checklistRow(
                    symbol: "ruler",
                    tint: .teal,
                    title: AppLocalization.string("Route units"),
                    detail: AppLocalization.string("Miles / Kilometres")
                )
                Divider()
                checklistRow(
                    symbol: "globe.asia.australia",
                    tint: .cyan,
                    title: AppLocalization.string("Location compatibility"),
                    detail: nil
                )
                Divider()
                checklistRow(
                    symbol: "gauge.with.dots.needle.67percent",
                    tint: .orange,
                    title: AppLocalization.string("Custom movement speeds"),
                    detail: AppLocalization.string("Walking, Cycling & Driving")
                )
                Divider()
                checklistRow(
                    symbol: "circle.dashed",
                    tint: .green,
                    title: AppLocalization.string("Random location range"),
                    detail: nil
                )
                Divider()
                checklistRow(
                    symbol: "bolt.circle.fill",
                    tint: .blue,
                    title: AppLocalization.string("Cellular quick toggle"),
                    detail: nil
                )
                Divider()
                checklistRow(
                    symbol: "globe",
                    tint: .purple,
                    title: AppLocalization.string("App language"),
                    detail: nil
                )
            }
            .padding(14)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var excludedSectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Never Included", systemImage: "minus.circle.fill")
                .font(.headline)
                .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                excludedRow(
                    symbol: "key.fill",
                    title: AppLocalization.string("Pairing records (Keychain)"),
                    subtitle: AppLocalization.string("Kept strictly inside this iPhone's Keychain. Re-pair after moving to a new installation.")
                )
                Divider()
                excludedRow(
                    symbol: "location.fill.viewfinder",
                    title: AppLocalization.string("Active or interrupted sessions"),
                    subtitle: AppLocalization.string("Live location sessions and recovery records remain local to the current install.")
                )
                Divider()
                excludedRow(
                    symbol: "stethoscope",
                    title: AppLocalization.string("Diagnostics"),
                    subtitle: AppLocalization.string("Connection checks and diagnostic snapshots are never written into backups.")
                )
            }
            .padding(14)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private func feedbackBannerCard(_ banner: FeedbackBanner) -> some View {
        let accent: Color = banner.kind == .success ? .green : .red
        let icon = banner.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"

        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(accent)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(banner.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(banner.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button {
                feedbackBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: accent)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Row Builders

    private func checklistRow(
        symbol: String,
        tint: Color,
        title: String,
        detail: String?
    ) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(width: 22)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline)
                        if let detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(width: 22)
                        .accessibilityHidden(true)

                    Text(title)
                        .font(.subheadline)

                    Spacer(minLength: 8)

                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func excludedRow(symbol: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.medium))

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Export & Restore Logic

    private var resolvedLocale: Locale {
        locale ?? environmentLocale
    }

    private var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color.clear
        #endif
    }

    private func startBackupExport() {
        feedbackBanner = nil
        do {
            let data = try exportBackupData()
            let fileName = Self.makeBackupFilename(for: .now)
            let tempDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("RoamControlBackupExport-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
            let fileURL = tempDirectory.appendingPathComponent(fileName)
            try data.write(to: fileURL, options: [.atomic])
            exportSession = BackupExportSession(url: fileURL, fileName: fileName)
        } catch let codecError as BackupCodecError {
            feedbackBanner = FeedbackBanner(
                kind: .error,
                title: AppLocalization.string("Couldn't Create Backup"),
                message: codecError.localizedDescription
            )
        } catch {
            feedbackBanner = FeedbackBanner(
                kind: .error,
                title: AppLocalization.string("Couldn't Create Backup"),
                message: error.localizedDescription
            )
        }
    }

    private func handleImportedBackupFile(at copiedURL: URL) {
        feedbackBanner = nil
        defer {
            cleanupTemporaryFileIfInsideTemp(copiedURL)
        }

        do {
            let data = try Data(contentsOf: copiedURL)
            let summary = try inspectBackupData(data)
            pendingRestore = PendingBackupRestore(
                summary: summary,
                data: data,
                fileName: copiedURL.lastPathComponent
            )
        } catch let codecError as BackupCodecError {
            feedbackBanner = FeedbackBanner(
                kind: .error,
                title: AppLocalization.string("Invalid Backup File"),
                message: codecError.localizedDescription
            )
        } catch {
            feedbackBanner = FeedbackBanner(
                kind: .error,
                title: AppLocalization.string("Couldn't Read Backup File"),
                message: error.localizedDescription
            )
        }
    }

    private func applyRestore(_ pending: PendingBackupRestore) {
        do {
            let summary = try applyBackupData(pending.data)
            pendingRestore = nil
            feedbackBanner = FeedbackBanner(
                kind: .success,
                title: AppLocalization.string("Backup Restored"),
                message: AppLocalization.format(
                    "Restored %lld favourites, %lld recent locations, and supported preferences.",
                    summary.favouritesCount,
                    summary.historyCount
                )
            )
        } catch let codecError as BackupCodecError {
            pendingRestore = nil
            feedbackBanner = FeedbackBanner(
                kind: .error,
                title: AppLocalization.string("Restore Failed"),
                message: codecError.localizedDescription
            )
        } catch {
            pendingRestore = nil
            feedbackBanner = FeedbackBanner(
                kind: .error,
                title: AppLocalization.string("Restore Failed"),
                message: error.localizedDescription
            )
        }
    }

    private static func summary(
        from backup: RoamControlBackup,
        locale: Locale
    ) throws -> BackupRestoreSummary {
        guard let appearance = AppAppearance(rawValue: backup.appearanceRawValue) else {
            throw BackupCodecError.invalidAppearance(backup.appearanceRawValue)
        }
        guard let mapStyle = MapDisplayStyle(rawValue: backup.mapDisplayStyleRawValue) else {
            throw BackupCodecError.invalidMapDisplayStyle(backup.mapDisplayStyleRawValue)
        }
        return BackupRestoreSummary(
            schemaVersion: backup.schemaVersion,
            createdAt: backup.createdAt,
            favouritesCount: backup.favourites.count,
            historyCount: backup.history.count,
            appearance: appearance,
            mapDisplayStyle: mapStyle,
            routeUnit: backup.resolvedRouteUnit(for: locale),
            locationCompatibilityMode: backup.resolvedLocationCompatibility,
            movementSpeeds: backup.resolvedMovementSpeeds,
            locationRandomization: backup.resolvedLocationRandomization,
            cellularShortcut: backup.resolvedCellularShortcut,
            appLanguage: backup.resolvedLanguage
        )
    }

    private func cleanupTemporaryExportFile() {
        guard let session = exportSession else { return }
        cleanupTemporaryFile(at: session.url)
        exportSession = nil
    }

    private func cleanupTemporaryFile(at url: URL) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: url)
        if directory.lastPathComponent.hasPrefix("RoamControlBackupExport-") {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func cleanupTemporaryFileIfInsideTemp(_ url: URL) {
        let tempPath = FileManager.default.temporaryDirectory.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        if filePath.hasPrefix(tempPath) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func makeBackupFilename(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return "RoamControl-Backup-\(formatter.string(from: date)).json"
    }
}

// MARK: - Supporting Models & Confirmation Sheet

private struct BackupExportSession: Identifiable {
    let id = UUID()
    let url: URL
    let fileName: String
}

private struct PendingBackupRestore: Identifiable {
    let id = UUID()
    let summary: BackupRestoreSummary
    let data: Data
    let fileName: String
}

private struct FeedbackBanner: Equatable {
    enum Kind {
        case success
        case error
    }

    let kind: Kind
    let title: String
    let message: String
}

private struct BackupRestoreConfirmationSheet: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let pending: PendingBackupRestore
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

                        Text("Review Backup Before Restoring")
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)

                        Text("Restoring replaces your current favourites, location history, and supported preferences. Pairing records in Keychain are not changed.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 4)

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
                        summaryRow(AppLocalization.string("Random location range"), value: formattedRandomizationSummary)
                        Divider()
                        summaryRow(AppLocalization.string("Cellular quick toggle"), value: formattedCellularShortcutSummary)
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

    private var formattedRandomizationSummary: String {
        let randomization = pending.summary.locationRandomization
        guard randomization.isEnabled else {
            return AppLocalization.string("Off")
        }
        return AppLocalization.format("%lld m", randomization.wholeMetresRadius)
    }

    private var formattedCellularShortcutSummary: String {
        let shortcut = pending.summary.cellularShortcut
        guard shortcut.isConfiguredAndEnabled else {
            return AppLocalization.string("Control Center")
        }
        return BiDiIsolation.isolateLTR(shortcut.effectiveShortcutName)
    }

    private var formattedSpeedsSummary: String {
        let speeds = pending.summary.movementSpeeds
        let displayUnit = pending.summary.routeUnit
        let walk = MovementFormatting.formatSpeed(speeds.speed(for: .walking), unit: displayUnit, locale: locale)
        let cycle = MovementFormatting.formatSpeed(speeds.speed(for: .cycling), unit: displayUnit, locale: locale)
        let drive = MovementFormatting.formatSpeed(speeds.speed(for: .driving), unit: displayUnit, locale: locale)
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
    NavigationStack {
        BackupRestoreView(
            favouriteCount: 5,
            historyCount: 14,
            unit: .kilometres,
            exportBackupData: {
                let sample = RoamControlBackup(
                    favourites: [],
                    history: [],
                    appearanceRawValue: AppAppearance.automatic.rawValue,
                    mapDisplayStyleRawValue: MapDisplayStyle.standard.rawValue,
                    routeUnitRawValue: RouteUnitPreference.kilometres.rawValue,
                    locationCompatibilityRawValue: LocationCompatibilityMode.automatic.rawValue,
                    movementSpeeds: .default,
                    languageCode: AppLanguage.system.rawValue
                )
                return try BackupCodec.encode(sample)
            },
            onRestoreBackup: { _ in }
        )
    }
}
