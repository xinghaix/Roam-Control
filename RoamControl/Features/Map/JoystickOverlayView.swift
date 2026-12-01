import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Compact glass joystick overlay for free manual simulated movement over the map (0.9.5 / 0.9.9).
///
/// Emits a normalized `(dx, dy)` vector clamped to the unit circle where `+dx` is East
/// and `+dy` is North while dragged, and `(0, 0)` immediately upon release or dismissal.
struct JoystickOverlayView: View {
    private static let padDiameter: CGFloat = 136
    private static let knobDiameter: CGFloat = 46
    private static let maxKnobTravel: CGFloat = (padDiameter - knobDiameter) / 2
    private static let defaultSpeedRange: ClosedRange<Double> =
        RouteMovementMode.walking.minSpeedMetresPerSecond...RouteMovementMode.driving.maxSpeedMetresPerSecond

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var environmentLocale
    @Environment(\.colorScheme) private var colorScheme

    let currentSpeedMetresPerSecond: Double
    @Binding var maxSpeedMetresPerSecond: Double
    let isSessionActive: Bool
    let isPaired: Bool
    let unit: RouteUnitPreference
    let locale: Locale?
    let speedRange: ClosedRange<Double>
    let onVectorChange: (_ dx: Double, _ dy: Double) -> Void
    let onStopAndRestore: () -> Void
    let onClose: () -> Void
    let onOpenPairingSetup: (() -> Void)?

    @State private var knobOffset: CGSize = .zero
    @State private var isDragging = false
    @State private var isConfirmingStop = false
    @State private var activeNudgeDirection: CardinalDirection?
    @State private var nudgeResetTask: Task<Void, Never>?

    init(
        currentSpeedMetresPerSecond: Double,
        maxSpeedMetresPerSecond: Binding<Double>,
        isSessionActive: Bool = true,
        isPaired: Bool = true,
        unit: RouteUnitPreference = .defaultForLocale(),
        locale: Locale? = nil,
        speedRange: ClosedRange<Double> = JoystickOverlayView.defaultSpeedRange,
        onVectorChange: @escaping (_ dx: Double, _ dy: Double) -> Void,
        onStopAndRestore: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onOpenPairingSetup: (() -> Void)? = nil
    ) {
        self.currentSpeedMetresPerSecond = currentSpeedMetresPerSecond
        self._maxSpeedMetresPerSecond = maxSpeedMetresPerSecond
        self.isSessionActive = isSessionActive
        self.isPaired = isPaired
        self.unit = unit
        self.locale = locale
        self.speedRange = speedRange
        self.onVectorChange = onVectorChange
        self.onStopAndRestore = onStopAndRestore
        self.onClose = onClose
        self.onOpenPairingSetup = onOpenPairingSetup
    }

    /// Convenience initializer when max speed is controlled externally rather than edited inline.
    init(
        currentSpeedMetresPerSecond: Double,
        maxSpeedMetresPerSecond: Double,
        isSessionActive: Bool = true,
        isPaired: Bool = true,
        unit: RouteUnitPreference = .defaultForLocale(),
        locale: Locale? = nil,
        speedRange: ClosedRange<Double> = JoystickOverlayView.defaultSpeedRange,
        onVectorChange: @escaping (_ dx: Double, _ dy: Double) -> Void,
        onStopAndRestore: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onOpenPairingSetup: (() -> Void)? = nil
    ) {
        self.init(
            currentSpeedMetresPerSecond: currentSpeedMetresPerSecond,
            maxSpeedMetresPerSecond: .constant(maxSpeedMetresPerSecond),
            isSessionActive: isSessionActive,
            isPaired: isPaired,
            unit: unit,
            locale: locale,
            speedRange: speedRange,
            onVectorChange: onVectorChange,
            onStopAndRestore: onStopAndRestore,
            onClose: onClose,
            onOpenPairingSetup: onOpenPairingSetup
        )
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    overlayContent
                }
                .frame(maxHeight: 440)
            } else {
                overlayContent
            }
        }
        .padding(16)
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 380 : 320)
        .roamGlassCard(cornerRadius: 26)
        .onDisappear {
            cancelNudgeAndEmitZero()
        }
        .confirmationDialog(
            "Stop location simulation and restore this iPhone's real location?",
            isPresented: $isConfirmingStop,
            titleVisibility: .visible
        ) {
            Button("Stop & Restore", role: .destructive) {
                cancelNudgeAndEmitZero()
                onStopAndRestore()
            }
            Button("Keep Joystick Active", role: .cancel) {}
        } message: {
            Text("Roam Control will end joystick movement and restore your real location.")
        }
    }

    private var overlayContent: some View {
        VStack(spacing: 14) {
            headerBar

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 14) {
                    joystickPad
                    telemetryColumn
                }
            } else {
                HStack(alignment: .center, spacing: 14) {
                    joystickPad
                    telemetryColumn
                }
            }

            if voiceOverEnabled {
                voiceOverNudgeControls
            }

            speedPresetBar
            actionButtons
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)

                Text(statusLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .roamGlassSubcard(cornerRadius: 999, tint: statusDotColor)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLocalization.format("Joystick status: %@", statusLabel))

            Spacer(minLength: 4)

            Button {
                cancelNudgeAndEmitZero()
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Joystick")
        }
    }

    private var joystickPad: some View {
        let radius = Self.padDiameter / 2
        let travel = Self.maxKnobTravel
        let intensity = currentDeflectionIntensity

        return ZStack {
            // Outer glass dish
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.accentColor.opacity(isDragging ? 0.16 : 0.06),
                            colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: radius
                    )
                )

            // Concentric radial guide rings
            Circle()
                .strokeBorder(.primary.opacity(0.14), lineWidth: 1)

            Circle()
                .strokeBorder(.primary.opacity(0.12), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                .frame(width: Self.padDiameter * 0.66, height: Self.padDiameter * 0.66)

            Circle()
                .strokeBorder(.primary.opacity(0.10), lineWidth: 0.75)
                .frame(width: Self.padDiameter * 0.34, height: Self.padDiameter * 0.34)

            // Crosshair guide lines
            Path { path in
                path.move(to: CGPoint(x: radius, y: 18))
                path.addLine(to: CGPoint(x: radius, y: Self.padDiameter - 18))
                path.move(to: CGPoint(x: 18, y: radius))
                path.addLine(to: CGPoint(x: Self.padDiameter - 18, y: radius))
            }
            .stroke(.primary.opacity(0.10), lineWidth: 0.75)

            // Cardinal directional ticks (N/E/S/W)
            Group {
                Text(AppLocalization.string("N"))
                    .foregroundStyle(.blue)
                    .offset(y: -(radius - 11))
                Text(AppLocalization.string("S"))
                    .foregroundStyle(.secondary)
                    .offset(y: radius - 11)
                Text(AppLocalization.string("E"))
                    .foregroundStyle(.secondary)
                    .offset(x: radius - 11)
                Text(AppLocalization.string("W"))
                    .foregroundStyle(.secondary)
                    .offset(x: -(radius - 11))
            }
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .accessibilityHidden(true)

            // Active deflection vector beam from center to thumb
            if intensity > 0.04 {
                Path { path in
                    path.move(to: CGPoint(x: radius, y: radius))
                    path.addLine(
                        to: CGPoint(
                            x: radius + knobOffset.width,
                            y: radius + knobOffset.height
                        )
                    )
                }
                .stroke(
                    LinearGradient(
                        colors: [.blue.opacity(0.25), .blue.opacity(0.85)],
                        startPoint: .center,
                        endPoint: .top
                    ),
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                )
            }

            // Center anchor dot
            Circle()
                .fill(.primary.opacity(0.22))
                .frame(width: 6, height: 6)

            // Draggable thumb knob
            Circle()
                .fill(
                    LinearGradient(
                        colors: isDragging || activeNudgeDirection != nil
                            ? [.blue, .cyan]
                            : [Color.blue.opacity(0.92), Color.blue.opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    Circle()
                        .strokeBorder(.white.opacity(0.55), lineWidth: 1.5)
                }
                .overlay {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .frame(width: Self.knobDiameter, height: Self.knobDiameter)
                .shadow(color: .blue.opacity(isDragging ? 0.42 : 0.24), radius: isDragging ? 10 : 6, y: 3)
                .scaleEffect(isDragging && !reduceMotion ? 1.07 : 1.0)
                .offset(knobOffset)
        }
        .frame(width: Self.padDiameter, height: Self.padDiameter)
        .environment(\.layoutDirection, .leftToRight)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard isPaired else { return }
                    nudgeResetTask?.cancel()
                    activeNudgeDirection = nil

                    let rawX = Double(value.translation.width) / Double(travel)
                    let rawY = -Double(value.translation.height) / Double(travel)
                    let clamped = JoystickInput(dx: rawX, dy: rawY).clampedToUnitCircle

                    if !isDragging {
                        isDragging = true
                        triggerLightHaptic()
                    }

                    knobOffset = CGSize(
                        width: clamped.dx * Double(travel),
                        height: -clamped.dy * Double(travel)
                    )
                    onVectorChange(clamped.dx, clamped.dy)
                }
                .onEnded { _ in
                    endDragAndSpringBack()
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Movement joystick")
        .accessibilityValue(formattedLiveSpeed)
        .accessibilityHint("Drag in any direction to move, or use directional nudge actions.")
        .accessibilityAction(named: "Nudge North") { performVoiceOverNudge(.north) }
        .accessibilityAction(named: "Nudge East") { performVoiceOverNudge(.east) }
        .accessibilityAction(named: "Nudge South") { performVoiceOverNudge(.south) }
        .accessibilityAction(named: "Nudge West") { performVoiceOverNudge(.west) }
        .accessibilityAction(named: "Stop Moving") { cancelNudgeAndEmitZero() }
    }

    private var telemetryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Speed")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)

                Text(formattedLiveSpeed)
                    .font(.title3.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .roamGlassSubcard(cornerRadius: 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLocalization.format("Current speed, %@", formattedLiveSpeed))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("Max")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    Text(formattedMaxSpeed)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }

                HStack(spacing: 6) {
                    Button {
                        adjustMaxSpeed(byDisplayStep: -speedAdjustmentStep)
                    } label: {
                        Image(systemName: "minus")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(maxSpeedMetresPerSecond <= speedRange.lowerBound + 1e-6)
                    .accessibilityLabel("Decrease maximum joystick speed")

                    Button {
                        adjustMaxSpeed(byDisplayStep: speedAdjustmentStep)
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(maxSpeedMetresPerSecond >= speedRange.upperBound - 1e-6)
                    .accessibilityLabel("Increase maximum joystick speed")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .roamGlassSubcard(cornerRadius: 14)
        }
        .frame(maxWidth: .infinity)
    }

    private var speedPresetBar: some View {
        HStack(spacing: 6) {
            ForEach(RouteMovementMode.allCases) { mode in
                let isClosestPreset = closestPresetMode == mode
                Button {
                    maxSpeedMetresPerSecond = clampSpeed(mode.defaultSpeedMetresPerSecond)
                    triggerLightHaptic()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode.systemImage)
                            .font(.caption2.weight(.semibold))
                        Text(mode.localizedTitle)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .background(
                        isClosestPreset ? Color.blue.opacity(0.22) : Color.clear,
                        in: Capsule()
                    )
                    .foregroundStyle(isClosestPreset ? .blue : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    AppLocalization.format(
                        "Set max speed to %@, %@",
                        mode.localizedTitle,
                        MovementFormatting.formatSpeed(mode.defaultSpeedMetresPerSecond, unit: unit, locale: resolvedLocale)
                    )
                )
                .accessibilityAddTraits(isClosestPreset ? .isSelected : [])
            }
        }
        .padding(4)
        .roamGlassSubcard(cornerRadius: 999)
    }

    private var voiceOverNudgeControls: some View {
        VStack(spacing: 8) {
            Text("Directional Nudge")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                nudgeButton(.north)
                nudgeButton(.south)
                nudgeButton(.west)
                nudgeButton(.east)
            }
        }
        .padding(10)
        .roamGlassSubcard(cornerRadius: 14)
    }

    private func nudgeButton(_ direction: CardinalDirection) -> some View {
        let isActive = activeNudgeDirection == direction
        return Button {
            performVoiceOverNudge(direction)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: direction.systemImage)
                    .font(.subheadline.weight(.bold))
                Text(direction.shortLabel)
                    .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(isActive ? .blue : .secondary)
        .disabled(!isPaired)
        .accessibilityLabel(direction.moveActionLabel)
    }

    private var actionButtons: some View {
        VStack(spacing: 8) {
            if !isPaired, let onOpenPairingSetup {
                Button {
                    cancelNudgeAndEmitZero()
                    onOpenPairingSetup()
                } label: {
                    Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    stopAndRestoreButton
                    closeJoystickButton
                }
            } else {
                HStack(spacing: 8) {
                    stopAndRestoreButton
                    closeJoystickButton
                }
            }
        }
    }

    private var stopAndRestoreButton: some View {
        Button(role: .destructive) {
            isConfirmingStop = true
        } label: {
            Label("Stop & Restore", systemImage: "location.slash.fill")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(!isSessionActive)
    }

    private var closeJoystickButton: some View {
        Button {
            cancelNudgeAndEmitZero()
            onClose()
        } label: {
            Label("Close Joystick", systemImage: "xmark")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
    }

    // MARK: - Helpers

    private var resolvedLocale: Locale {
        locale ?? environmentLocale
    }

    private var formattedLiveSpeed: String {
        MovementFormatting.formatSpeed(currentSpeedMetresPerSecond, unit: unit, locale: resolvedLocale)
    }

    private var formattedMaxSpeed: String {
        MovementFormatting.formatSpeed(maxSpeedMetresPerSecond, unit: unit, locale: resolvedLocale)
    }

    private var currentDeflectionIntensity: Double {
        let travel = Double(Self.maxKnobTravel)
        guard travel > 0 else { return 0 }
        return min(hypot(Double(knobOffset.width), Double(knobOffset.height)) / travel, 1.0)
    }

    private var statusLabel: String {
        if !isPaired {
            return AppLocalization.string("Pairing required")
        }
        if isDragging || activeNudgeDirection != nil || currentSpeedMetresPerSecond > 0.05 {
            return AppLocalization.string("Moving")
        }
        return isSessionActive ? AppLocalization.string("Holding") : AppLocalization.string("Ready")
    }

    private var statusDotColor: Color {
        if !isPaired {
            return .orange
        }
        if isDragging || activeNudgeDirection != nil || currentSpeedMetresPerSecond > 0.05 {
            return .green
        }
        return isSessionActive ? .blue : .secondary
    }

    private var closestPresetMode: RouteMovementMode? {
        RouteMovementMode.allCases.min { lhs, rhs in
            abs(lhs.defaultSpeedMetresPerSecond - maxSpeedMetresPerSecond)
                < abs(rhs.defaultSpeedMetresPerSecond - maxSpeedMetresPerSecond)
        }
    }

    private var speedAdjustmentStep: Double {
        let displayCurrent = MovementFormatting.convertSpeedToDisplay(maxSpeedMetresPerSecond, unit: unit)
        if displayCurrent < 10 {
            return 1.0
        }
        if displayCurrent >= 120 {
            return 25.0
        }
        return 5.0
    }

    private func adjustMaxSpeed(byDisplayStep delta: Double) {
        let currentDisplay = MovementFormatting.convertSpeedToDisplay(maxSpeedMetresPerSecond, unit: unit)
        let nextDisplay = max(0.5, (currentDisplay + delta).rounded())
        let nextMPS = MovementFormatting.convertSpeedFromDisplay(nextDisplay, unit: unit)
        maxSpeedMetresPerSecond = clampSpeed(nextMPS)
        triggerLightHaptic()
    }

    private func clampSpeed(_ speed: Double) -> Double {
        guard speed.isFinite else { return RouteMovementMode.walking.defaultSpeedMetresPerSecond }
        return min(max(speed, speedRange.lowerBound), speedRange.upperBound)
    }

    private func endDragAndSpringBack() {
        isDragging = false
        onVectorChange(0, 0)
        if reduceMotion {
            knobOffset = .zero
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                knobOffset = .zero
            }
        }
    }

    private func performVoiceOverNudge(_ direction: CardinalDirection) {
        guard isPaired else { return }
        nudgeResetTask?.cancel()
        activeNudgeDirection = direction

        let travel = Double(Self.maxKnobTravel)
        let vector = direction.nudgeVector
        let targetOffset = CGSize(
            width: vector.dx * travel,
            height: -vector.dy * travel
        )
        if reduceMotion {
            knobOffset = targetOffset
        } else {
            withAnimation(.easeOut(duration: 0.14)) {
                knobOffset = targetOffset
            }
        }

        onVectorChange(vector.dx, vector.dy)
        triggerLightHaptic()

        nudgeResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            activeNudgeDirection = nil
            endDragAndSpringBack()
        }
    }

    private func cancelNudgeAndEmitZero() {
        nudgeResetTask?.cancel()
        nudgeResetTask = nil
        activeNudgeDirection = nil
        isDragging = false
        knobOffset = .zero
        onVectorChange(0, 0)
    }

    private func triggerLightHaptic() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }

    private enum CardinalDirection: Hashable {
        case north
        case south
        case east
        case west

        var shortLabel: String {
            switch self {
            case .north: AppLocalization.string("N")
            case .south: AppLocalization.string("S")
            case .east: AppLocalization.string("E")
            case .west: AppLocalization.string("W")
            }
        }

        var moveActionLabel: String {
            switch self {
            case .north: AppLocalization.string("Move North")
            case .south: AppLocalization.string("Move South")
            case .east: AppLocalization.string("Move East")
            case .west: AppLocalization.string("Move West")
            }
        }

        var systemImage: String {
            switch self {
            case .north: "arrow.up"
            case .south: "arrow.down"
            case .east: "arrow.right"
            case .west: "arrow.left"
            }
        }

        var nudgeVector: (dx: Double, dy: Double) {
            switch self {
            case .north: (0, 0.78)
            case .south: (0, -0.78)
            case .east: (0.78, 0)
            case .west: (-0.78, 0)
            }
        }
    }
}

#Preview {
    ZStack {
        LinearGradient(colors: [.blue.opacity(0.35), .teal.opacity(0.25)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()

        JoystickOverlayView(
            currentSpeedMetresPerSecond: 1.4,
            maxSpeedMetresPerSecond: .constant(RouteMovementMode.walking.defaultSpeedMetresPerSecond),
            isSessionActive: true,
            unit: .kilometres,
            onVectorChange: { _, _ in },
            onStopAndRestore: {},
            onClose: {}
        )
        .padding()
    }
}
