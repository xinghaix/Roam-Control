import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Settings screen for customizing target movement speeds for Walking, Cycling,
/// and Driving in the user's preferred unit (`mph` or `km/h`) (0.9.9).
struct MovementSpeedsView: View {
    @Environment(\.locale) private var environmentLocale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var speeds: MovementSpeedPreferences
    let unit: RouteUnitPreference
    let locale: Locale?

    init(
        speeds: Binding<MovementSpeedPreferences>,
        unit: RouteUnitPreference = .defaultForLocale(),
        locale: Locale? = nil
    ) {
        self._speeds = speeds
        self.unit = unit
        self.locale = locale
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerOverviewCard

                ForEach(RouteMovementMode.allCases) { mode in
                    modeSpeedCard(for: mode)
                }

                realismAndHighSpeedCard
                resetCard
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("Movement Speeds")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Cards

    private var headerOverviewCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.blue)
                .frame(width: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Custom Target Speeds")
                    .font(.headline)

                Text(
                    AppLocalization.format(
                        "Adjust the target cruising speed used for Walking, Cycling, and Driving routes. Speeds are displayed in %@ and included in Roam Control backups.",
                        unit.localizedSpeedUnitSymbol
                    )
                )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 20)
    }

    private func modeSpeedCard(for mode: RouteMovementMode) -> some View {
        let currentMPS = speeds.speed(for: mode)
        let isCustomized = speeds.isCustomized(for: mode)
        let minDisplay = displayRange(for: mode).lowerBound
        let maxDisplay = displayRange(for: mode).upperBound

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: mode.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(accentColor(for: mode))
                    .frame(width: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mode.localizedTitle)
                            .font(.headline)

                        if isCustomized {
                            Text("Custom")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(accentColor(for: mode))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(accentColor(for: mode).opacity(0.16), in: Capsule())
                        }
                    }

                    Text(AppLocalization.format("Default %@", formattedSpeed(mode.defaultSpeedMetresPerSecond)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 6)

                Text(formattedSpeed(currentMPS))
                    .font(.headline.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(accentColor(for: mode))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .roamGlassSubcard(cornerRadius: 999, tint: accentColor(for: mode))
            }

            Slider(
                value: displaySpeedBinding(for: mode),
                in: minDisplay...maxDisplay
            )
            .tint(accentColor(for: mode))
            .accessibilityLabel(AppLocalization.format("%@ target speed", mode.localizedTitle))
            .accessibilityValue(formattedSpeed(currentMPS))

            HStack {
                Text(formattedSpeed(mode.minSpeedMetresPerSecond))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                if isCustomized {
                    Button(AppLocalization.format("Reset %@", mode.localizedTitle)) {
                        speeds.reset(mode: mode)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                }

                Spacer()

                Text(formattedSpeed(mode.maxSpeedMetresPerSecond(highSpeedUnlocked: speeds.isHighSpeedUnlocked)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            speedPresetRow(for: mode)

            if dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 10) {
                    Button {
                        nudgeSpeed(for: mode, byDisplayDelta: -sliderStep(for: mode))
                    } label: {
                        Label("Slower", systemImage: "minus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(currentMPS <= mode.minSpeedMetresPerSecond + 1e-6)

                    Button {
                        nudgeSpeed(for: mode, byDisplayDelta: sliderStep(for: mode))
                    } label: {
                        Label("Faster", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(currentMPS >= mode.maxSpeedMetresPerSecond(highSpeedUnlocked: speeds.isHighSpeedUnlocked) - 1e-6)
                }
            }

            Text(modeDescription(for: mode))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 20)
    }

    private func speedPresetRow(for mode: RouteMovementMode) -> some View {
        let presets = mode.speedPresets(includeHighSpeed: speeds.isHighSpeedUnlocked)
        let currentMPS = speeds.speed(for: mode)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(presets) { preset in
                    let isSelected = abs(currentMPS - preset.speedMetresPerSecond) <= 0.12
                    Button {
                        speeds.setSpeed(preset.speedMetresPerSecond, for: mode)
                    } label: {
                        Text(
                            AppLocalization.format(
                                "%@ · %@",
                                preset.localizedTitle,
                                formattedSpeed(preset.speedMetresPerSecond)
                            )
                        )
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? accentColor(for: mode).opacity(0.20) : Color.secondary.opacity(0.10),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? accentColor(for: mode) : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var realismAndHighSpeedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Motion Options", systemImage: "waveform.path.ecg")
                .font(.headline)
                .foregroundStyle(.indigo)

            Toggle(
                isOn: Binding(
                    get: { speeds.isNaturalSpeedVariationEnabled },
                    set: { speeds.setNaturalSpeedVariationEnabled($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Natural Speed Variation")
                        .font(.subheadline.weight(.medium))
                    Text("Adds gentle, organic cruise speed fluctuation along straight segments instead of holding a rigid constant speed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(.indigo)

            Divider()

            Toggle(
                isOn: Binding(
                    get: { speeds.isHighSpeedUnlocked },
                    set: { speeds.setHighSpeedUnlocked($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Unlock High-Speed Range")
                        .font(.subheadline.weight(.medium))
                    Text(
                        AppLocalization.format(
                            "Extends Driving and Joystick top speed up to %@ for high-speed rail and rapid cross-region travel.",
                            formattedSpeed(RouteMovementMode.unlockedHighSpeedMaxMetresPerSecond)
                        )
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(.indigo)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 20)
    }

    private var resetCard: some View {
        VStack(spacing: 10) {
            Button(role: .destructive) {
                speeds.resetAll()
            } label: {
                Label("Reset to Defaults", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(!speeds.hasCustomSpeeds)

            Text(
                speeds.hasCustomSpeeds
                    ? "Restores Walking, Cycling, and Driving speeds to Roam Control's built-in defaults."
                    : "All movement modes are currently using their default speeds."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .roamGlassSubcard(cornerRadius: 18)
    }

    // MARK: - Speed Conversion & Helpers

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

    private func formattedSpeed(_ metresPerSecond: Double) -> String {
        MovementFormatting.formatSpeed(metresPerSecond, unit: unit, locale: resolvedLocale)
    }

    private func displayRange(for mode: RouteMovementMode) -> ClosedRange<Double> {
        let lower = MovementFormatting.convertSpeedToDisplay(mode.minSpeedMetresPerSecond, unit: unit)
        let upper = MovementFormatting.convertSpeedToDisplay(
            mode.maxSpeedMetresPerSecond(highSpeedUnlocked: speeds.isHighSpeedUnlocked),
            unit: unit
        )
        return lower...max(lower + 0.1, upper)
    }

    private func sliderStep(for mode: RouteMovementMode) -> Double {
        switch mode {
        case .walking:
            0.1
        case .cycling:
            0.5
        case .driving:
            speeds.isHighSpeedUnlocked ? 5.0 : 1.0
        }
    }

    private func displaySpeedBinding(for mode: RouteMovementMode) -> Binding<Double> {
        let range = displayRange(for: mode)
        let step = sliderStep(for: mode)
        let highSpeed = speeds.isHighSpeedUnlocked
        return Binding(
            get: {
                let raw = MovementFormatting.convertSpeedToDisplay(speeds.speed(for: mode), unit: unit)
                return min(max(raw, range.lowerBound), range.upperBound)
            },
            set: { newDisplaySpeed in
                let clampedDisplay = min(max(newDisplaySpeed, range.lowerBound), range.upperBound)
                let newMPS: Double
                if clampedDisplay <= range.lowerBound + step * 0.25 {
                    newMPS = mode.minSpeedMetresPerSecond
                } else if clampedDisplay >= range.upperBound - step * 0.25 {
                    newMPS = mode.maxSpeedMetresPerSecond(highSpeedUnlocked: highSpeed)
                } else {
                    let snappedDisplay = (clampedDisplay / step).rounded() * step
                    newMPS = MovementFormatting.convertSpeedFromDisplay(snappedDisplay, unit: unit)
                }
                speeds.setSpeed(mode.clampedSpeed(newMPS, highSpeedUnlocked: highSpeed), for: mode)
            }
        )
    }

    private func nudgeSpeed(for mode: RouteMovementMode, byDisplayDelta delta: Double) {
        let highSpeed = speeds.isHighSpeedUnlocked
        let currentDisplay = MovementFormatting.convertSpeedToDisplay(speeds.speed(for: mode), unit: unit)
        let updatedMPS = MovementFormatting.convertSpeedFromDisplay(max(0, currentDisplay + delta), unit: unit)
        speeds.setSpeed(mode.clampedSpeed(updatedMPS, highSpeedUnlocked: highSpeed), for: mode)
    }

    private func accentColor(for mode: RouteMovementMode) -> Color {
        switch mode {
        case .walking:
            .blue
        case .cycling:
            .teal
        case .driving:
            .indigo
        }
    }

    private func modeDescription(for mode: RouteMovementMode) -> String {
        switch mode {
        case .walking:
            AppLocalization.string("Steady target walking speed used along Apple Maps, manual, freehand, and GPX walking routes.")
        case .cycling:
            AppLocalization.string("Cruising cycling speed. Roam Control automatically slows around bends and approaching manoeuvres.")
        case .driving:
            AppLocalization.string("Top cruising speed. Driving simulation accelerates smoothly, slows for turns, and pauses briefly at sharp intersections.")
        }
    }
}

#Preview {
    NavigationStack {
        MovementSpeedsView(
            speeds: .constant(.default),
            unit: .kilometres
        )
    }
}
