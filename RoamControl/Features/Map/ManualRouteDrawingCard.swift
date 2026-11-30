import CoreLocation
import SwiftUI

/// Interactive drawing mode when building a custom route on the map (0.9.4 / 0.9.5).
enum ManualDrawingMode: String, CaseIterable, Identifiable, Sendable {
    case points
    case freehand

    var id: Self { self }

    var title: String {
        switch self {
        case .points:
            "Points"
        case .freehand:
            "Freehand"
        }
    }

    var localizedTitle: String {
        AppLocalization.string(title)
    }

    var systemImage: String {
        switch self {
        case .points:
            "mappin.and.ellipse"
        case .freehand:
            "scribble.variable"
        }
    }
}

/// Compact floating glass card displayed while constructing a manual or freehand route (0.9.3–0.9.5).
struct ManualRouteDrawingCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var environmentLocale

    @Binding var drawingMode: ManualDrawingMode
    let movementMode: RouteMovementMode
    let pointCount: Int
    let strokeCount: Int
    let totalDistanceMetres: CLLocationDistance
    let unit: RouteUnitPreference
    let locale: Locale?
    let fixedDestinationName: String?
    let canUndoOverride: Bool?
    let canClearOverride: Bool?
    let canUseRouteOverride: Bool?
    let onUndo: () -> Void
    let onClear: () -> Void
    let onUseRoute: () -> Void
    let onCancel: () -> Void

    init(
        drawingMode: Binding<ManualDrawingMode>,
        movementMode: RouteMovementMode = .walking,
        pointCount: Int,
        strokeCount: Int = 0,
        totalDistanceMetres: CLLocationDistance = 0,
        unit: RouteUnitPreference = .defaultForLocale(),
        locale: Locale? = nil,
        fixedDestinationName: String? = nil,
        canUndo: Bool? = nil,
        canClear: Bool? = nil,
        canUseRoute: Bool? = nil,
        onUndo: @escaping () -> Void,
        onClear: @escaping () -> Void,
        onUseRoute: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self._drawingMode = drawingMode
        self.movementMode = movementMode
        self.pointCount = max(0, pointCount)
        self.strokeCount = max(0, strokeCount)
        self.totalDistanceMetres = max(0, totalDistanceMetres)
        self.unit = unit
        self.locale = locale
        let trimmedDestination = fixedDestinationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.fixedDestinationName = (trimmedDestination?.isEmpty == false) ? trimmedDestination : nil
        self.canUndoOverride = canUndo
        self.canClearOverride = canClear
        self.canUseRouteOverride = canUseRoute
        self.onUndo = onUndo
        self.onClear = onClear
        self.onUseRoute = onUseRoute
        self.onCancel = onCancel
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    cardContent
                }
                .frame(maxHeight: 460)
            } else {
                cardContent
            }
        }
        .padding(18)
        .roamGlassCard(cornerRadius: RoamGlassTokens.cardCornerRadius)
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            modeToggle

            Text(instructionText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let fixedDestinationName {
                fixedDestinationHint(name: fixedDestinationName)
            }

            metricsBar
            actionRow

            Button("Cancel Manual Route", role: .cancel, action: onCancel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.blue)
                .accessibilityHidden(true)

            Text(headerTitle)
                .font(.headline)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)

            Spacer(minLength: 6)

            Label(movementMode.localizedTitle, systemImage: movementMode.systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .roamGlassSubcard(cornerRadius: 999, tint: .blue)
                .accessibilityLabel(AppLocalization.format("Movement mode: %@", movementMode.localizedTitle))
        }
    }

    @ViewBuilder
    private var modeToggle: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Drawing mode", selection: $drawingMode) {
                ForEach(ManualDrawingMode.allCases) { mode in
                    Label(mode.localizedTitle, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Drawing mode", selection: $drawingMode) {
                ForEach(ManualDrawingMode.allCases) { mode in
                    Text(mode.localizedTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func fixedDestinationHint(name: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "flag.checkered")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.top, 1)
                .accessibilityHidden(true)

            Text("Adding intermediate waypoints before \(name). Your selected destination remains fixed as the final stop.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 12, tint: .blue)
    }

    private var metricsBar: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    progressMetric
                    distanceMetric
                }
            } else {
                HStack(spacing: 10) {
                    progressMetric
                    distanceMetric
                }
            }
        }
    }

    private var progressMetric: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(
                drawingMode == .freehand
                    ? AppLocalization.string("Strokes")
                    : AppLocalization.string("Points"),
                systemImage: drawingMode.systemImage
            )
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(countSummaryText)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .roamGlassSubcard(cornerRadius: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countSummaryText)
    }

    private var distanceMetric: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("Distance", systemImage: "ruler")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(formattedDistance)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .roamGlassSubcard(cornerRadius: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("Total distance, %@", formattedDistance))
    }

    @ViewBuilder
    private var actionRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                useRouteButton
                HStack(spacing: 10) {
                    undoButton
                    clearButton
                }
            }
        } else {
            HStack(spacing: 10) {
                undoButton
                clearButton
                useRouteButton
            }
        }
    }

    private var undoButton: some View {
        Button(action: onUndo) {
            Label("Undo", systemImage: "arrow.uturn.backward")
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(!canUndo)
        .accessibilityLabel(
            drawingMode == .freehand
                ? AppLocalization.string("Undo last stroke")
                : AppLocalization.string("Undo last point")
        )
    }

    private var clearButton: some View {
        Button(role: .destructive, action: onClear) {
            Label("Clear", systemImage: "trash")
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(!canClear)
        .accessibilityLabel("Clear route points")
    }

    private var useRouteButton: some View {
        Button(action: onUseRoute) {
            Label("Use Route", systemImage: "checkmark")
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!canUseRoute)
    }

    // MARK: - Computed Properties

    private var resolvedLocale: Locale {
        locale ?? environmentLocale
    }

    private var headerTitle: String {
        switch movementMode {
        case .walking:
            AppLocalization.string("Build Walking Route")
        case .cycling:
            AppLocalization.string("Build Cycling Route")
        case .driving:
            AppLocalization.string("Build Driving Route")
        }
    }

    private var instructionText: String {
        switch drawingMode {
        case .points:
            if fixedDestinationName != nil {
                return AppLocalization.string("Tap the map to insert waypoints along your path before the fixed destination.")
            }
            return AppLocalization.string("Tap the map to add points along the path you want to follow. The final point becomes the destination.")
        case .freehand:
            return AppLocalization.string("Draw with one finger directly on the map. Use two fingers to pan, zoom, or rotate the map.")
        }
    }

    private var countSummaryText: String {
        switch drawingMode {
        case .points:
            if pointCount == 0 {
                return AppLocalization.string("No points yet")
            } else if pointCount == 1 {
                return AppLocalization.string("1 route point")
            } else {
                return AppLocalization.format("%lld route points", pointCount)
            }
        case .freehand:
            if strokeCount == 0 {
                return pointCount > 0
                    ? AppLocalization.format("%lld pts", pointCount)
                    : AppLocalization.string("No strokes yet")
            } else if strokeCount == 1 {
                return AppLocalization.format("1 stroke (%lld pts)", pointCount)
            } else {
                return AppLocalization.format("%lld strokes (%lld pts)", strokeCount, pointCount)
            }
        }
    }

    private var formattedDistance: String {
        guard totalDistanceMetres > 0 else {
            return "—"
        }
        return MovementFormatting.formatDistance(
            totalDistanceMetres,
            unit: unit,
            locale: resolvedLocale
        )
    }

    private var canUndo: Bool {
        if let canUndoOverride { return canUndoOverride }
        return drawingMode == .freehand ? (strokeCount > 0 || pointCount > 0) : pointCount > 0
    }

    private var canClear: Bool {
        if let canClearOverride { return canClearOverride }
        return pointCount > 0 || strokeCount > 0
    }

    private var canUseRoute: Bool {
        if let canUseRouteOverride { return canUseRouteOverride }
        return pointCount >= 2
    }
}

#Preview {
    ZStack {
        Color.black.opacity(0.75).ignoresSafeArea()
        VStack {
            Spacer()
            ManualRouteDrawingCard(
                drawingMode: .constant(.points),
                movementMode: .cycling,
                pointCount: 4,
                strokeCount: 1,
                totalDistanceMetres: 1420,
                unit: .kilometres,
                fixedDestinationName: "Tower Bridge",
                onUndo: {},
                onClear: {},
                onUseRoute: {},
                onCancel: {}
            )
            .padding()
        }
    }
}
