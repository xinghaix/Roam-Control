import CoreLocation
import SwiftUI

struct WalkingRoutePreviewCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var environmentLocale

    let route: PlannedRoute
    let destination: LocationTarget
    let startLabel: String
    let simulation: WalkingSimulationController
    let routeUnit: RouteUnitPreference
    let locale: Locale?
    let isPaired: Bool
    let isRecoveringConnection: Bool
    let isCoordinateCorrectionActive: Bool
    let isCustomSpeedConfigured: Bool
    let onModeChange: ((RouteMovementMode) -> Void)?
    let onSpeedChange: (Double) -> Void
    let onResetSpeed: () -> Void
    let onExportGPX: () -> Void
    let onStart: () -> Void
    let onTogglePause: () -> Void
    let onReturnTrip: () -> Void
    let onChooseNewLocation: () -> Void
    let onStop: () -> Void
    let onDone: () -> Void
    var onOpenPairingSetup: (() -> Void)? = nil

    @State private var isConfirmingStop = false
    @State private var isShowingSpeedSlider = false

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    cardContent
                }
                .frame(maxHeight: 480)
            } else {
                cardContent
            }
        }
        .padding(18)
        .roamGlassCard(cornerRadius: RoamGlassTokens.cardCornerRadius)
        .confirmationDialog(
            stopConfirmationTitle,
            isPresented: $isConfirmingStop,
            titleVisibility: .visible
        ) {
            Button("Stop & Restore", role: .destructive, action: onStop)
            Button("Keep Simulated Location", role: .cancel) {}
        } message: {
            Text(stopConfirmationMessage)
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow

            if simulation.isPausedAtManeuver && simulation.phase == .walking {
                statusPill(
                    text: AppLocalization.string("Paused briefly at turn"),
                    symbol: "hand.raised.fill",
                    tint: .orange
                )
            } else if isRecoveringConnection {
                statusPill(
                    text: AppLocalization.string("Reconnecting location session…"),
                    symbol: "arrow.triangle.2.circlepath",
                    tint: .orange
                )
            } else if isCoordinateCorrectionActive && showsProgress {
                statusPill(
                    text: AppLocalization.string("Mainland China coordinate correction active"),
                    symbol: "globe.asia.australia.fill",
                    tint: .blue
                )
            }

            if showsProgress {
                ProgressView(value: simulation.progress)
                    .tint(simulation.phase == .arrived ? .green : .blue)
            }

            routeMetrics

            if canSwitchMovementMode, let onModeChange {
                Picker(
                    "Movement mode",
                    selection: Binding(
                        get: { simulation.mode },
                        set: { onModeChange($0) }
                    )
                ) {
                    ForEach(RouteMovementMode.allCases) { mode in
                        Label(mode.localizedTitle, systemImage: mode.systemImage).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            if canAdjustSpeed {
                speedControlSection
            }

            controls
            footer
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: phaseSymbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(phaseColour)
                .frame(width: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(phaseTitle)
                        .font(.headline)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)

                    if let originBadge {
                        Text(originBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .roamGlassSubcard(cornerRadius: 999, tint: .blue)
                    }
                }

                Text(phaseSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
            }

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Button(action: onExportGPX) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Export route as GPX")

                if canClose {
                    Button(action: onDone) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(closeRouteAccessibilityLabel)
                }
            }
        }
    }

    private func statusPill(text: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 12, tint: tint)
    }

    @ViewBuilder
    private var routeMetrics: some View {
        let distance = RouteMetric(
            title: showsProgress ? AppLocalization.string("Remaining") : AppLocalization.string("Distance"),
            value: distanceText,
            symbol: "point.topleft.down.to.point.bottomright.curvepath"
        )
        let speedOrDuration = RouteMetric(
            title: showsLiveSpeed
                ? AppLocalization.string("Speed")
                : (simulation.phase == .arrived ? AppLocalization.string("Status") : AppLocalization.string("ETA")),
            value: showsLiveSpeed ? liveSpeedText : durationText,
            symbol: showsLiveSpeed ? "speedometer" : (simulation.phase == .arrived ? "checkmark.circle" : "clock")
        )
        let arrival = RouteMetric(
            title: showsLiveSpeed ? AppLocalization.string("Remaining") : AppLocalization.string("Arrive"),
            value: showsLiveSpeed ? durationText : arrivalText,
            symbol: showsLiveSpeed ? "clock" : "flag.checkered"
        )

        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                distance
                speedOrDuration
                arrival
            }
        } else {
            HStack(spacing: 10) {
                distance
                speedOrDuration
                arrival
            }
        }
    }

    private var speedControlSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    if reduceMotion {
                        isShowingSpeedSlider.toggle()
                    } else {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            isShowingSpeedSlider.toggle()
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gauge.with.needle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                        Text("Target Speed")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(targetSpeedText)
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Image(systemName: isShowingSpeedSlider ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppLocalization.format("Target speed, %@", targetSpeedText))
                .accessibilityHint(
                    isShowingSpeedSlider
                        ? AppLocalization.string("Hides speed slider")
                        : AppLocalization.string("Shows speed slider")
                )
            }

            if isShowingSpeedSlider {
                VStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(simulation.mode.speedPresets(includeHighSpeed: simulation.highSpeedUnlocked)) { preset in
                                let isSelected = abs(simulation.targetSpeedMetresPerSecond - preset.speedMetresPerSecond) <= 0.12
                                Button {
                                    onSpeedChange(preset.speedMetresPerSecond)
                                } label: {
                                    Text(preset.localizedTitle)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(
                                            isSelected ? Color.blue.opacity(0.22) : Color.secondary.opacity(0.10),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(isSelected ? .blue : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Slider(
                        value: speedBinding,
                        in: simulation.mode.speedRange(highSpeedUnlocked: simulation.highSpeedUnlocked)
                    )
                    .tint(.blue)
                    .accessibilityLabel(AppLocalization.format("%@ target speed", simulation.mode.localizedTitle))
                    .accessibilityValue(targetSpeedText)

                    HStack {
                        Text(
                            MovementFormatting.formatSpeed(
                                simulation.mode.minSpeedMetresPerSecond,
                                unit: routeUnit,
                                locale: resolvedLocale
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()

                        Spacer()

                        if isCustomSpeedConfigured {
                            Button("Default") {
                                onResetSpeed()
                            }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(.blue)
                        }

                        Spacer()

                        Text(
                            MovementFormatting.formatSpeed(
                                simulation.mode.maxSpeedMetresPerSecond(highSpeedUnlocked: simulation.highSpeedUnlocked),
                                unit: routeUnit,
                                locale: resolvedLocale
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .roamGlassSubcard(cornerRadius: 14)
    }

    @ViewBuilder
    private var controls: some View {
        switch simulation.phase {
        case .idle:
            if !isPaired, let onOpenPairingSetup {
                Button(action: onOpenPairingSetup) {
                    Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button(action: onStart) {
                    Label(startButtonTitle, systemImage: simulation.mode.systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!isPaired)
            }

        case .preparing:
            HStack(spacing: 10) {
                ProgressView()
                Text(startingSessionText)
                    .font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity)

        case .walking, .paused:
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        pauseButton
                        stopRouteButton(showTitle: true)
                    }
                } else {
                    HStack(spacing: 10) {
                        pauseButton
                        stopRouteButton(showTitle: false)
                    }
                }
            }

        case .arrived:
            Button(action: onReturnTrip) {
                Label(simulation.returnTripTitle, systemImage: "arrow.uturn.backward")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        newLocationButton
                        stopAtArrivalButton(showTitle: true)
                    }
                } else {
                    HStack(spacing: 10) {
                        newLocationButton
                        stopAtArrivalButton(showTitle: false)
                    }
                }
            }

        case .stopping:
            HStack(spacing: 10) {
                ProgressView()
                Text("Restoring this iPhone's real location…")
                    .font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity)

        case .failed:
            if !isPaired, let onOpenPairingSetup {
                Button(action: onOpenPairingSetup) {
                    Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button(action: onStart) {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!isPaired)
            }
        }
    }

    private var pauseButton: some View {
        Button(action: onTogglePause) {
            Label(
                simulation.phase == .paused
                    ? AppLocalization.string("Resume")
                    : AppLocalization.string("Pause"),
                systemImage: simulation.phase == .paused ? "play.fill" : "pause.fill"
            )
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    @ViewBuilder
    private func stopRouteButton(showTitle: Bool) -> some View {
        Button(role: .destructive) {
            isConfirmingStop = true
        } label: {
            if showTitle {
                Label("Stop & Restore", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            } else {
                Image(systemName: "stop.fill")
                    .frame(width: 28)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityLabel(stopRouteAccessibilityLabel)
    }

    private var newLocationButton: some View {
        Button(action: onChooseNewLocation) {
            Label("New Location", systemImage: "mappin.and.ellipse")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    @ViewBuilder
    private func stopAtArrivalButton(showTitle: Bool) -> some View {
        Button(role: .destructive) {
            isConfirmingStop = true
        } label: {
            if showTitle {
                Label("Stop & Restore", systemImage: "location.slash.fill")
                    .frame(maxWidth: .infinity)
            } else {
                Image(systemName: "location.slash.fill")
                    .frame(width: 28)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityLabel("Stop and restore real location")
    }

    @ViewBuilder
    private var footer: some View {
        switch simulation.phase {
        case .idle:
            Text(
                isPaired
                    ? AppLocalization.format("Your location will move along this route at %@.", targetSpeedText)
                    : pairBeforeStartingSessionText
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .fixedSize(horizontal: false, vertical: true)

        case .preparing:
            Text("Follow the mobile-data guidance if it appears.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

        case .walking:
            Text("Keep Roam Control running. You can use other apps while the route continues.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

        case .paused:
            Text("Your simulated location is being held here until you resume.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

        case .arrived:
            Text("The destination remains active until you stop and restore your real location.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

        case .stopping:
            Text("Keep Roam Control open until the real location has been restored.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

        case .failed(let message):
            Text(TunnelMessageLocalizer.localize(message))
                .font(.caption)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Computed Properties

    private var resolvedLocale: Locale {
        locale ?? environmentLocale
    }

    private var originBadge: String? {
        switch route.origin {
        case .appleMaps:
            nil
        case .manualPoints:
            AppLocalization.string("Manual")
        case .freehand:
            AppLocalization.string("Freehand")
        case .gpx:
            AppLocalization.string("GPX")
        }
    }

    private var canClose: Bool {
        switch simulation.phase {
        case .idle, .failed:
            true
        case .preparing, .walking, .paused, .arrived, .stopping:
            false
        }
    }

    private var canSwitchMovementMode: Bool {
        route.origin != .appleMaps && simulation.phase == .idle
    }

    private var canAdjustSpeed: Bool {
        switch simulation.phase {
        case .idle, .walking, .paused, .failed:
            true
        case .preparing, .arrived, .stopping:
            false
        }
    }

    private var showsProgress: Bool {
        switch simulation.phase {
        case .walking, .paused, .arrived:
            true
        case .idle, .preparing, .stopping, .failed:
            false
        }
    }

    private var showsLiveSpeed: Bool {
        simulation.phase == .walking || simulation.phase == .paused
    }

    private var startButtonTitle: String {
        switch simulation.mode {
        case .walking: AppLocalization.string("Start Walking")
        case .cycling: AppLocalization.string("Start Cycling")
        case .driving: AppLocalization.string("Start Driving")
        }
    }

    private var startingSessionText: String {
        switch simulation.mode {
        case .walking: AppLocalization.string("Starting walking session…")
        case .cycling: AppLocalization.string("Starting cycling session…")
        case .driving: AppLocalization.string("Starting driving session…")
        }
    }

    private var closeRouteAccessibilityLabel: String {
        switch simulation.mode {
        case .walking: AppLocalization.string("Close walking route")
        case .cycling: AppLocalization.string("Close cycling route")
        case .driving: AppLocalization.string("Close driving route")
        }
    }

    private var stopRouteAccessibilityLabel: String {
        switch simulation.mode {
        case .walking: AppLocalization.string("Stop walking and restore real location")
        case .cycling: AppLocalization.string("Stop cycling and restore real location")
        case .driving: AppLocalization.string("Stop driving and restore real location")
        }
    }

    private var pairBeforeStartingSessionText: String {
        switch simulation.mode {
        case .walking: AppLocalization.string("Pair this iPhone before starting a walking session.")
        case .cycling: AppLocalization.string("Pair this iPhone before starting a cycling session.")
        case .driving: AppLocalization.string("Pair this iPhone before starting a driving session.")
        }
    }

    private var stopConfirmationTitle: String {
        switch simulation.mode {
        case .walking: AppLocalization.string("Stop walking and restore this iPhone's real location?")
        case .cycling: AppLocalization.string("Stop cycling and restore this iPhone's real location?")
        case .driving: AppLocalization.string("Stop driving and restore this iPhone's real location?")
        }
    }

    private var stopConfirmationMessage: String {
        switch simulation.mode {
        case .walking:
            AppLocalization.string("Roam Control will end the simulated walking route and restore your real location. Your route progress will be reset.")
        case .cycling:
            AppLocalization.string("Roam Control will end the simulated cycling route and restore your real location. Your route progress will be reset.")
        case .driving:
            AppLocalization.string("Roam Control will end the simulated driving route and restore your real location. Your route progress will be reset.")
        }
    }

    private var phaseTitle: String {
        switch (simulation.mode, simulation.phase) {
        case (.walking, .idle): AppLocalization.string("Walking route")
        case (.cycling, .idle): AppLocalization.string("Cycling route")
        case (.driving, .idle): AppLocalization.string("Driving route")
        case (.walking, .preparing): AppLocalization.string("Preparing walking")
        case (.cycling, .preparing): AppLocalization.string("Preparing cycling")
        case (.driving, .preparing): AppLocalization.string("Preparing driving")
        case (let mode, .walking): mode.localizedTitle
        case (.walking, .paused): AppLocalization.string("Walking paused")
        case (.cycling, .paused): AppLocalization.string("Cycling paused")
        case (.driving, .paused): AppLocalization.string("Driving paused")
        case (_, .arrived): AppLocalization.string("Arrived")
        case (_, .stopping): AppLocalization.string("Ending route")
        case (.walking, .failed): AppLocalization.string("Walking unavailable")
        case (.cycling, .failed): AppLocalization.string("Cycling unavailable")
        case (.driving, .failed): AppLocalization.string("Driving unavailable")
        }
    }

    private var phaseSubtitle: String {
        switch simulation.phase {
        case .idle, .preparing, .failed:
            AppLocalization.format("%@ to %@", startLabel, destination.name)
        case .walking, .paused:
            AppLocalization.format(
                "Heading to %@ · %lld%%",
                destination.name,
                Int((simulation.progress * 100).rounded())
            )
        case .arrived:
            AppLocalization.format("Location active at %@", destination.name)
        case .stopping:
            AppLocalization.string("Restoring this iPhone's real location")
        }
    }

    private var phaseSymbol: String {
        switch simulation.phase {
        case .idle, .preparing, .walking: simulation.mode.systemImage
        case .paused: "pause.circle.fill"
        case .arrived: "checkmark.circle.fill"
        case .stopping: "location.slash.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var phaseColour: Color {
        switch simulation.phase {
        case .arrived: .green
        case .failed: .red
        case .idle, .preparing, .walking, .paused, .stopping: .blue
        }
    }

    private var speedBinding: Binding<Double> {
        Binding(
            get: { simulation.targetSpeedMetresPerSecond },
            set: { onSpeedChange($0) }
        )
    }

    private var distanceText: String {
        let distance = showsProgress ? simulation.remainingDistance : route.totalDistance
        return MovementFormatting.formatDistance(
            distance,
            unit: routeUnit,
            locale: resolvedLocale
        )
    }

    private var liveSpeedText: String {
        MovementFormatting.formatSpeed(
            simulation.currentSpeedMetresPerSecond,
            unit: routeUnit,
            locale: resolvedLocale
        )
    }

    private var targetSpeedText: String {
        MovementFormatting.formatSpeed(
            simulation.targetSpeedMetresPerSecond,
            unit: routeUnit,
            locale: resolvedLocale
        )
    }

    private var durationText: String {
        guard simulation.phase != .arrived else { return AppLocalization.string("Complete") }
        return MovementFormatting.formatDuration(simulation.remainingDuration)
    }

    private var arrivalText: String {
        guard simulation.phase != .arrived else { return AppLocalization.string("Now") }
        return Date.now
            .addingTimeInterval(simulation.remainingDuration)
            .formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: resolvedLocale))
    }
}

private struct RouteMetric: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .roamGlassSubcard(cornerRadius: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }
}
