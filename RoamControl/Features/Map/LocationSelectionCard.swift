import SwiftUI
import UIKit

struct LocationSelectionCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let location: LocationTarget?
    let activeAnchorTarget: LocationTarget?
    let activeDisplayTarget: LocationTarget?
    let activeRandomizationSample: RandomizedCoordinateSample?
    let isRandomizationEnabled: Bool
    let configuredRandomRadiusMetres: Int
    let isFavourite: Bool
    let isPaired: Bool
    let sessionPhase: DeviceSessionPhase
    let isRecoveringConnection: Bool
    let isCoordinateCorrectionActive: Bool
    let willApplyCoordinateCorrection: Bool
    var locationCompatibilityMode: LocationCompatibilityMode = .automatic
    var networkScenario: NetworkOperatingScenario = .checking
    var cellularShortcut: CellularShortcutPreferences = .default
    @Binding var selectedMovementMode: RouteMovementMode
    var intermediateStops: [LocationTarget] = []
    var canAddSelectedAsStop: Bool = false
    let isPreviewingRoute: Bool
    let routeError: String?
    let onToggleFavourite: () -> Void
    let onClearSelection: () -> Void
    let onPreviewRoute: () -> Void
    var onAddSelectedAsStop: (() -> Void)? = nil
    var onRemoveIntermediateStop: ((Int) -> Void)? = nil
    var onClearIntermediateStops: (() -> Void)? = nil
    let onDrawManualRoute: () -> Void
    let onImportGPX: () -> Void
    let onOpenJoystick: () -> Void
    let onStart: () -> Void
    let onStop: () -> Void
    var onSwitchToActiveLocation: (() -> Void)? = nil
    var onRerollRandomLocation: (() -> Void)? = nil
    var onChangeCompatibilityMode: ((LocationCompatibilityMode) -> Void)? = nil
    var onToggleManualCoordinateDatum: (() -> Void)? = nil
    var onToggleCellularData: ((CellularShortcutAction) -> Void)? = nil
    var onOpenCellularShortcutSetup: (() -> Void)? = nil
    var onOpenPairingSetup: (() -> Void)? = nil

    @State private var didCopyCoordinates = false
    @State private var isConfirmingStop = false
    @State private var isCardCollapsed = false
    @State private var isRoutePlanningExpanded = false

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize && !isCardCollapsed {
                ScrollView(.vertical, showsIndicators: false) {
                    cardContent
                }
                .frame(maxHeight: 480)
            } else {
                cardContent
            }
        }
        .padding(isCardCollapsed ? 14 : 18)
        .roamGlassCard(cornerRadius: RoamGlassTokens.cardCornerRadius)
        .confirmationDialog(
            "Stop the simulated location and restore your real location?",
            isPresented: $isConfirmingStop,
            titleVisibility: .visible
        ) {
            Button("Stop & Restore", role: .destructive, action: onStop)
            Button("Keep Simulated Location", role: .cancel) {}
        } message: {
            Text("Roam Control will end the simulated location and restore this iPhone's real location.")
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        VStack(alignment: .leading, spacing: isCardCollapsed ? 10 : 14) {
            if let location {
                if isCardCollapsed {
                    collapsedLocationBar(for: location)
                } else {
                    locationHeader(for: location)

                    if showsCoordinateCorrectionBadge {
                        coordinateCorrectionBadge
                    }

                    if showsRandomizationBadge {
                        randomizationBadge
                    }

                    if showsCellularQuickToggleBadge {
                        cellularQuickToggleBadge
                    }

                    Button(action: primaryAction) {
                        HStack(spacing: 8) {
                            if isWorking {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: primarySymbol)
                            }
                            Text(primaryTitle)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(isShowingActiveTarget ? .red : .blue)
                    .disabled(isPrimaryDisabled)

                    if canOpenRouteTools {
                        routePlanningDrawer(hasSelectedLocation: true)
                    }

                    if let routeError {
                        Text(AppLocalization.string(routeError))
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if isActive && !isShowingActiveTarget {
                        if dynamicTypeSize.isAccessibilitySize {
                            VStack(spacing: 8) {
                                if let onSwitchToActiveLocation {
                                    switchToActiveLocationButton(action: onSwitchToActiveLocation)
                                }
                                stopAndRestoreSecondaryButton
                            }
                        } else {
                            HStack(spacing: 8) {
                                if let onSwitchToActiveLocation {
                                    switchToActiveLocationButton(action: onSwitchToActiveLocation)
                                }
                                stopAndRestoreSecondaryButton
                            }
                        }
                    }

                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(isFailure ? .red : .secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                emptySelectionHeader

                if showsCellularQuickToggleBadge {
                    cellularQuickToggleBadge
                }

                if isActive, let onSwitchToActiveLocation {
                    switchToActiveLocationButton(action: onSwitchToActiveLocation)
                }

                if canOpenRouteTools {
                    routePlanningDrawer(hasSelectedLocation: false)
                }

                if let routeError {
                    Text(AppLocalization.string(routeError))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var emptySelectionHeader: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.tap")
                .font(.title2)
                .foregroundStyle(.blue)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Choose a location")
                    .font(.headline)
                Text("Search above or tap anywhere on the map.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func collapsedLocationBar(for location: LocationTarget) -> some View {
        let displayCoordinate = displayedCoordinate(for: location)
        return HStack(spacing: 10) {
            Image(systemName: isShowingActiveTarget ? "location.fill" : "mappin.and.ellipse")
                .font(.body.weight(.semibold))
                .foregroundStyle(isShowingActiveTarget ? .green : .blue)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(location.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(
                    BiDiIsolation.isolateCoordinate(
                        latitude: displayCoordinate.latitude,
                        longitude: displayCoordinate.longitude
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isShowingActiveTarget {
                Button(role: .destructive) {
                    isConfirmingStop = true
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.caption.weight(.bold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .clipShape(Circle())
                .accessibilityLabel("Stop and restore real location")
            } else if isActive, let onSwitchToActiveLocation {
                Button(action: onSwitchToActiveLocation) {
                    Image(systemName: "location.fill")
                        .font(.caption.weight(.bold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .clipShape(Circle())
                .accessibilityLabel("Switch to active location")
            }

            Button {
                toggleCardCollapsed()
            } label: {
                Image(systemName: "chevron.up")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Expand location card")
        }
    }

    @ViewBuilder
    private func locationHeader(for location: LocationTarget) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                locationSummary(for: location)
                HStack(spacing: 4) {
                    Spacer()
                    locationActions
                }
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                locationSummary(for: location)
                Spacer(minLength: 0)
                locationActions
            }
        }
    }

    private func locationSummary(for location: LocationTarget) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.title2)
                .foregroundStyle(.blue)
                .frame(width: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(location.name)
                    .font(.headline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)

                HStack(spacing: 6) {
                    Text(locationDescription(for: location))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)

                    Button {
                        copyLocation(for: location)
                    } label: {
                        Image(systemName: didCopyCoordinates ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(didCopyCoordinates ? .green : .blue)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(didCopyCoordinates ? "Location copied" : "Copy location")
                }

                HStack(spacing: 8) {
                    let displayCoordinate = displayedCoordinate(for: location)
                    Text(
                        BiDiIsolation.isolateCoordinate(
                            latitude: displayCoordinate.latitude,
                            longitude: displayCoordinate.longitude
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)

                    if onChangeCompatibilityMode != nil {
                        coordinateCompatibilityMenu(for: location, compact: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var locationActions: some View {
        HStack(spacing: 2) {
            Button(action: onToggleFavourite) {
                Image(systemName: isFavourite ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundStyle(isFavourite ? .pink : .secondary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavourite ? "Remove from favourites" : "Add to favourites")

            Button {
                toggleCardCollapsed()
            } label: {
                Image(systemName: "chevron.down.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Collapse location card")

            if canClearSelection {
                Button(action: onClearSelection) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear selected location")
            }
        }
    }

    private var coordinateCorrectionBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe.asia.australia.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.blue)
                .accessibilityHidden(true)

            Text(
                isCoordinateCorrectionActive
                    ? "Mainland China coordinate correction active"
                    : "Mainland China coordinate correction will apply"
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if let location, onChangeCompatibilityMode != nil {
                coordinateCompatibilityMenu(for: location, compact: false)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 12, tint: .blue)
    }

    @ViewBuilder
    private var randomizationBadge: some View {
        if isShowingActiveTarget, let sample = activeRandomizationSample {
            let appliedRadius = Int(sample.appliedRadiusMetres.rounded())
            let formattedOffset = formattedOffsetMetres(sample.offsetDistanceMetres)
            HStack(spacing: 8) {
                Image(systemName: "circle.dashed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)

                Text(
                    AppLocalization.format(
                        "Random range %lld m · Offset %@ m",
                        appliedRadius,
                        BiDiIsolation.isolateLTR(formattedOffset)
                    )
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                if isRandomizationEnabled, let onRerollRandomLocation {
                    Button(action: onRerollRandomLocation) {
                        Label("Re-roll", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Generate a new random location within range")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 12, tint: .green)
        } else if !isShowingActiveTarget && isRandomizationEnabled {
            HStack(spacing: 8) {
                Image(systemName: "circle.dashed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)

                Text(
                    AppLocalization.format(
                        "Random range %lld m will apply",
                        configuredRandomRadiusMetres
                    )
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 12, tint: .green)
        }
    }

    private var showsCellularQuickToggleBadge: Bool {
        guard onToggleCellularData != nil || onOpenCellularShortcutSetup != nil else { return false }
        return networkScenario == .cellularOnly || networkScenario == .offlineNoNetwork
    }

    private var cellularQuickToggleBadge: some View {
        let isOffline = networkScenario == .offlineNoNetwork
        let hasShortcut = cellularShortcut.isConfiguredAndEnabled
        let tint: Color = isOffline ? (hasShortcut ? .green : .orange) : .indigo
        let symbol = isOffline ? "wifi.slash" : "antenna.radiowaves.left.and.right"
        let title: String = {
            if isOffline {
                return AppLocalization.string("Mobile Data Off · Offline")
            }
            return hasShortcut
                ? AppLocalization.string("Cellular 4G/5G · Quick Toggle")
                : AppLocalization.string("Cellular 4G/5G · Toggle off to start")
        }()

        return HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if hasShortcut, let onToggleCellularData {
                let action: CellularShortcutAction = isOffline ? .turnOn : .turnOff
                Button {
                    onToggleCellularData(action)
                } label: {
                    Label(
                        isOffline
                            ? AppLocalization.string("Turn On")
                            : AppLocalization.string("Turn Off"),
                        systemImage: "bolt.fill"
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isOffline
                        ? AppLocalization.string("One-Tap Restore Mobile Data")
                        : AppLocalization.string("One-Tap Turn Off Mobile Data")
                )
            } else if let onOpenCellularShortcutSetup {
                Button(action: onOpenCellularShortcutSetup) {
                    Label(AppLocalization.string("Set Up"), systemImage: "wand.and.stars")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(tint.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppLocalization.string("Speed Up with Cellular Quick Toggle"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 12, tint: tint)
    }

    private func switchToActiveLocationButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Current Location", systemImage: "location.fill")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(.green)
        .controlSize(.regular)
        .accessibilityLabel("Switch to active location")
    }

    private var stopAndRestoreSecondaryButton: some View {
        Button("Stop & Restore", role: .destructive) {
            isConfirmingStop = true
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func coordinateCompatibilityMenu(for location: LocationTarget, compact: Bool) -> some View {
        Menu {
            Section(AppLocalization.string("Location Compatibility")) {
                ForEach(LocationCompatibilityMode.allCases) { mode in
                    Button {
                        onChangeCompatibilityMode?(mode)
                    } label: {
                        HStack {
                            Text(mode.localizedTitle)
                            if mode == locationCompatibilityMode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }

            if let onToggleManualCoordinateDatum,
               location.coordinateSource == .manualCoordinates || location.name == AppLocalization.string("Entered Location")
            {
                Section(AppLocalization.string("Entered Coordinates")) {
                    Button {
                        if location.coordinateSource != .manualCoordinates {
                            onToggleManualCoordinateDatum()
                        }
                    } label: {
                        HStack {
                            Text(AppLocalization.string("Treat as WGS-84 (GPS)"))
                            if location.coordinateSource == .manualCoordinates {
                                Image(systemName: "checkmark")
                            }
                        }
                    }

                    Button {
                        if location.coordinateSource == .manualCoordinates {
                            onToggleManualCoordinateDatum()
                        }
                    } label: {
                        HStack {
                            Text(AppLocalization.string("Treat as GCJ-02 (CN Map)"))
                            if location.coordinateSource != .manualCoordinates {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: locationCompatibilityMode.systemImage)
                Text(
                    location.coordinateSource == .manualCoordinates && locationCompatibilityMode == .automatic
                        ? BiDiIsolation.isolateLTR("WGS-84")
                        : locationCompatibilityMode.localizedTitle
                )
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(compact ? Color.secondary : Color.blue)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.blue.opacity(compact ? 0.10 : 0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            AppLocalization.format(
                "Location compatibility, %@",
                locationCompatibilityMode.localizedTitle
            )
        )
    }

    @ViewBuilder
    private func routePlanningDrawer(hasSelectedLocation: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                toggleRoutePlanningDrawer()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.blue)
                        .accessibilityHidden(true)

                    Text("Route Planning")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 6)

                    Text(selectedMovementMode.localizedTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Image(systemName: isRoutePlanningExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.format("Route Planning, %@", selectedMovementMode.localizedTitle))
            .accessibilityHint(
                isRoutePlanningExpanded
                    ? AppLocalization.string("Collapses route planning options")
                    : AppLocalization.string("Expands route planning options")
            )

            if isRoutePlanningExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    movementModePicker

                    if !intermediateStops.isEmpty {
                        intermediateStopsList
                    }

                    if hasSelectedLocation {
                        Button(action: onPreviewRoute) {
                            HStack(spacing: 8) {
                                if isPreviewingRoute {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: selectedMovementMode.systemImage)
                                }
                                Text(previewRouteButtonTitle)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(isPreviewingRoute)

                        if canAddSelectedAsStop, let onAddSelectedAsStop {
                            Button(action: onAddSelectedAsStop) {
                                Label(
                                    AppLocalization.format(
                                        "Add as Stop (%lld/%lld)",
                                        intermediateStops.count + 1,
                                        WalkingRoutePlanner.maxRouteStops - 1
                                    ),
                                    systemImage: "plus.circle"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .disabled(isPreviewingRoute)
                        }
                    }

                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 8) {
                            drawManualRouteButton
                            importGPXButton
                            joystickButton
                        }
                    } else {
                        HStack(spacing: 8) {
                            drawManualRouteButton
                            importGPXButton
                        }
                        joystickButton
                    }
                }
                .padding(12)
                .roamGlassSubcard(cornerRadius: 16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private var intermediateStopsList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(
                    AppLocalization.format("Stops (%lld)", intermediateStops.count),
                    systemImage: "list.number"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Spacer()

                if let onClearIntermediateStops {
                    Button("Clear", role: .destructive, action: onClearIntermediateStops)
                        .font(.caption2.weight(.semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(.red)
                }
            }

            ForEach(Array(intermediateStops.enumerated()), id: \.offset) { index, stop in
                HStack(spacing: 8) {
                    Text(verbatim: "\(index + 1)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(.indigo, in: Circle())
                        .accessibilityHidden(true)

                    Text(stop.name)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if let onRemoveIntermediateStop {
                        Button {
                            onRemoveIntermediateStop(index)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AppLocalization.format("Remove stop %lld", index + 1))
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(10)
        .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var movementModePicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Movement mode", selection: $selectedMovementMode) {
                ForEach(RouteMovementMode.allCases) { mode in
                    Label(mode.localizedTitle, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Movement mode", selection: $selectedMovementMode) {
                ForEach(RouteMovementMode.allCases) { mode in
                    Label(mode.localizedTitle, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var drawManualRouteButton: some View {
        Button(action: onDrawManualRoute) {
            Label("Draw Manual Route", systemImage: "scribble.variable")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(isPreviewingRoute)
    }

    private var importGPXButton: some View {
        Button(action: onImportGPX) {
            Label("Import GPX", systemImage: "square.and.arrow.down")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(isPreviewingRoute)
    }

    private var joystickButton: some View {
        Button(action: onOpenJoystick) {
            Label("Open Joystick", systemImage: "gamecontroller.fill")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(isPreviewingRoute)
    }

    // MARK: - Helpers

    private func toggleCardCollapsed() {
        if reduceMotion {
            isCardCollapsed.toggle()
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                isCardCollapsed.toggle()
            }
        }
    }

    private func toggleRoutePlanningDrawer() {
        if reduceMotion {
            isRoutePlanningExpanded.toggle()
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                isRoutePlanningExpanded.toggle()
            }
        }
    }

    private func locationDescription(for location: LocationTarget) -> String {
        let name = location.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = location.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subtitle.isEmpty else { return name }

        if subtitle.lowercased().hasPrefix(name.lowercased()) {
            let remainder = subtitle.dropFirst(name.count)
                .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
            if !remainder.isEmpty {
                return remainder
            }
        }

        return subtitle
    }

    private func copyLocation(for location: LocationTarget) {
        let name = location.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = location.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)

        if subtitle.isEmpty || subtitle.caseInsensitiveCompare(name) == .orderedSame {
            UIPasteboard.general.string = name
        } else if subtitle.lowercased().hasPrefix(name.lowercased()) {
            UIPasteboard.general.string = subtitle
        } else {
            UIPasteboard.general.string = "\(name), \(subtitle)"
        }
        didCopyCoordinates = true

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            didCopyCoordinates = false
        }
    }

    private func displayedCoordinate(for location: LocationTarget) -> (latitude: Double, longitude: Double) {
        if isShowingActiveTarget, let activeDisplayTarget {
            return (activeDisplayTarget.latitude, activeDisplayTarget.longitude)
        }
        return (location.latitude, location.longitude)
    }

    private func formattedOffsetMetres(_ metres: Double) -> String {
        let clamped = (metres.isFinite && metres >= 0) ? metres : 0
        if clamped < 100 {
            return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), clamped)
        }
        return String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), clamped.rounded())
    }

    private var showsCoordinateCorrectionBadge: Bool {
        if isShowingActiveTarget {
            return isCoordinateCorrectionActive
        }
        return willApplyCoordinateCorrection
    }

    private var showsRandomizationBadge: Bool {
        if isShowingActiveTarget {
            return activeRandomizationSample != nil
        }
        return isRandomizationEnabled
    }

    private var isActive: Bool {
        if case .active = sessionPhase { return true }
        return false
    }

    private var isShowingActiveTarget: Bool {
        guard let location else { return false }
        if case .active(let activeDeviceTarget) = sessionPhase {
            if let activeAnchorTarget, location.id == activeAnchorTarget.id {
                return true
            }
            let referenceTarget = activeDisplayTarget ?? activeDeviceTarget
            return location.id == referenceTarget.id
        }
        return false
    }

    private var isWorking: Bool {
        switch sessionPhase {
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            true
        case .idle, .active, .failed:
            false
        }
    }

    private var isFailure: Bool {
        if case .failed = sessionPhase { return true }
        return false
    }

    private var previewRouteButtonTitle: String {
        switch (selectedMovementMode, isPreviewingRoute) {
        case (.walking, true): AppLocalization.string("Planning Walking Route…")
        case (.walking, false): AppLocalization.string("Preview Walking Route")
        case (.cycling, true): AppLocalization.string("Planning Cycling Route…")
        case (.cycling, false): AppLocalization.string("Preview Cycling Route")
        case (.driving, true): AppLocalization.string("Planning Driving Route…")
        case (.driving, false): AppLocalization.string("Preview Driving Route")
        }
    }

    private var primaryTitle: String {
        if isRecoveringConnection {
            return AppLocalization.string("Reconnecting…")
        }
        if !isPaired && !isActive && !isWorking && onOpenPairingSetup != nil {
            return AppLocalization.string("Pair This iPhone")
        }
        switch sessionPhase {
        case .startingTunnel:
            return AppLocalization.string("Starting VPN Tunnel…")
        case .discovering:
            return AppLocalization.string("Finding This iPhone…")
        case .verifyingTunnel:
            return AppLocalization.string("Verifying VPN Tunnel…")
        case .connecting:
            return AppLocalization.string("Starting Location…")
        case .active:
            return isShowingActiveTarget
                ? AppLocalization.string("Stop & Restore")
                : AppLocalization.string("Update Location")
        case .stopping:
            return AppLocalization.string("Restoring Real Location…")
        case .failed:
            return AppLocalization.string("Try Again")
        case .idle:
            return AppLocalization.string("Start Location")
        }
    }

    private var primarySymbol: String {
        if !isPaired && !isActive && !isWorking && onOpenPairingSetup != nil {
            return "iphone.and.arrow.forward"
        }
        switch sessionPhase {
        case .active: return isShowingActiveTarget ? "stop.circle.fill" : "location.fill"
        case .failed: return "arrow.clockwise"
        case .idle: return "location.fill"
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping: return "hourglass"
        }
    }

    private var isPrimaryDisabled: Bool {
        if isWorking { return true }
        if !isPaired && !isActive {
            return onOpenPairingSetup == nil
        }
        return false
    }

    private var canClearSelection: Bool {
        switch sessionPhase {
        case .idle, .failed:
            true
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .active, .stopping:
            false
        }
    }

    private var canOpenRouteTools: Bool {
        switch sessionPhase {
        case .idle, .active:
            true
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping, .failed:
            false
        }
    }

    private var statusMessage: String {
        if isRecoveringConnection {
            return AppLocalization.string("Reconnecting the active location session through the VPN tunnel.")
        }
        switch sessionPhase {
        case .idle:
            return isPaired
                ? AppLocalization.string("Start when ready. Stop restores this iPhone's real location.")
                : AppLocalization.string("Pair this iPhone before starting location control.")
        case .startingTunnel:
            return AppLocalization.string("Checking and activating the selected VPN tunnel.")
        case .discovering:
            return AppLocalization.string("Finding the paired iPhone through the local tunnel.")
        case .verifyingTunnel:
            return AppLocalization.format(
                "Double-checking that the VPN tunnel reflects %@ to this iPhone.",
                BiDiIsolation.isolateLTR(BuiltInTunnelAddressValidator.peerAddress)
            )
        case .connecting:
            return AppLocalization.string("Opening the secure location session.")
        case .active(let activeDeviceTarget):
            let activeName = (activeDisplayTarget ?? activeDeviceTarget).name
            if !isShowingActiveTarget, let location {
                return AppLocalization.format(
                    "Currently using %@. Update to move to %@.",
                    activeName,
                    location.name
                )
            }
            return AppLocalization.format(
                "This iPhone is using %@. Stop & Restore ends the simulation and restores its real location.",
                activeName
            )
        case .stopping:
            return AppLocalization.string("Restoring this iPhone's real location. Keep Roam Control open until this finishes.")
        case .failed(let message):
            return TunnelMessageLocalizer.localize(message)
        }
    }

    private func primaryAction() {
        if isShowingActiveTarget {
            isConfirmingStop = true
        } else if !isPaired, let onOpenPairingSetup {
            onOpenPairingSetup()
        } else {
            onStart()
        }
    }
}
