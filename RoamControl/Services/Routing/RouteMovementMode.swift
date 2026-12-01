import CoreLocation
import Foundation
import MapKit

/// Quick-pick speed tier preset for a movement mode.
struct RouteSpeedPreset: Equatable, Identifiable, Sendable {
    let id: String
    let defaultTitle: String
    let speedMetresPerSecond: Double
    let requiresHighSpeed: Bool

    init(
        id: String,
        defaultTitle: String,
        speedMetresPerSecond: Double,
        requiresHighSpeed: Bool = false
    ) {
        self.id = id
        self.defaultTitle = defaultTitle
        self.speedMetresPerSecond = speedMetresPerSecond
        self.requiresHighSpeed = requiresHighSpeed
    }

    var localizedTitle: String {
        AppLocalization.string(defaultTitle)
    }
}

/// Movement simulation mode supported for Apple Maps, manual, freehand, and GPX routes (0.9.5 / 0.9.9).
enum RouteMovementMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case walking
    case cycling
    case driving

    /// Upper speed ceiling (350 m/s ≈ 1,260 km/h / 783 mph) available when High-Speed Mode is enabled.
    static let unlockedHighSpeedMaxMetresPerSecond: Double = 350.0

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .walking:
            "figure.walk"
        case .cycling:
            "bicycle"
        case .driving:
            "car.fill"
        }
    }

    /// Corresponding MapKit directions transport type.
    var transportType: MKDirectionsTransportType {
        switch self {
        case .walking:
            .walking
        case .cycling:
            .cycling
        case .driving:
            .automobile
        }
    }

    /// Minimum configurable speed in metres per second.
    var minSpeedMetresPerSecond: Double {
        switch self {
        case .walking:
            0.6
        case .cycling:
            2.0
        case .driving:
            4.0
        }
    }

    /// Default cruising speed in metres per second (~5 km/h walking, ~15.1 km/h cycling, ~50 km/h driving).
    var defaultSpeedMetresPerSecond: Double {
        switch self {
        case .walking:
            1.4
        case .cycling:
            4.2
        case .driving:
            13.9
        }
    }

    /// Maximum configurable speed in metres per second (standard range).
    var maxSpeedMetresPerSecond: Double {
        switch self {
        case .walking:
            3.5
        case .cycling:
            12.0
        case .driving:
            38.0
        }
    }

    func maxSpeedMetresPerSecond(highSpeedUnlocked: Bool) -> Double {
        if highSpeedUnlocked && self == .driving {
            return Self.unlockedHighSpeedMaxMetresPerSecond
        }
        return maxSpeedMetresPerSecond
    }

    var speedRange: ClosedRange<Double> {
        minSpeedMetresPerSecond...maxSpeedMetresPerSecond
    }

    func speedRange(highSpeedUnlocked: Bool) -> ClosedRange<Double> {
        minSpeedMetresPerSecond...maxSpeedMetresPerSecond(highSpeedUnlocked: highSpeedUnlocked)
    }

    /// Clamps `speed` to this mode's valid range, falling back to the mode default
    /// when `speed` is non-finite.
    func clampedSpeed(_ speed: Double, highSpeedUnlocked: Bool = false) -> Double {
        guard speed.isFinite else {
            return defaultSpeedMetresPerSecond
        }
        return min(max(speed, minSpeedMetresPerSecond), maxSpeedMetresPerSecond(highSpeedUnlocked: highSpeedUnlocked))
    }

    /// Curated speed tiers for one-tap pace selection.
    func speedPresets(includeHighSpeed: Bool = false) -> [RouteSpeedPreset] {
        switch self {
        case .walking:
            return [
                RouteSpeedPreset(id: "walk.slow", defaultTitle: "Slow", speedMetresPerSecond: 1.0),
                RouteSpeedPreset(id: "walk.normal", defaultTitle: "Normal", speedMetresPerSecond: 1.4),
                RouteSpeedPreset(id: "walk.brisk", defaultTitle: "Brisk", speedMetresPerSecond: 1.9),
                RouteSpeedPreset(id: "walk.jog", defaultTitle: "Jog", speedMetresPerSecond: 2.6),
            ]
        case .cycling:
            return [
                RouteSpeedPreset(id: "cycle.casual", defaultTitle: "Casual", speedMetresPerSecond: 3.4),
                RouteSpeedPreset(id: "cycle.commute", defaultTitle: "Commute", speedMetresPerSecond: 4.2),
                RouteSpeedPreset(id: "cycle.road", defaultTitle: "Road", speedMetresPerSecond: 5.6),
                RouteSpeedPreset(id: "cycle.fast", defaultTitle: "Fast", speedMetresPerSecond: 7.8),
            ]
        case .driving:
            var presets = [
                RouteSpeedPreset(id: "drive.city", defaultTitle: "City", speedMetresPerSecond: 8.3),
                RouteSpeedPreset(id: "drive.suburban", defaultTitle: "Suburban", speedMetresPerSecond: 13.9),
                RouteSpeedPreset(id: "drive.highway", defaultTitle: "Highway", speedMetresPerSecond: 27.8),
            ]
            if includeHighSpeed {
                presets.append(
                    RouteSpeedPreset(
                        id: "drive.rail",
                        defaultTitle: "Rail",
                        speedMetresPerSecond: 83.3,
                        requiresHighSpeed: true
                    )
                )
                presets.append(
                    RouteSpeedPreset(
                        id: "drive.jet",
                        defaultTitle: "Jet",
                        speedMetresPerSecond: 250.0,
                        requiresHighSpeed: true
                    )
                )
            }
            return presets
        }
    }

    /// Sensible initial MapKit camera altitude/distance (in metres) when following
    /// an active route simulation in this mode.
    var initialCameraFollowDistance: CLLocationDistance {
        switch self {
        case .walking:
            450
        case .cycling:
            900
        case .driving:
            1800
        }
    }

    /// Initial camera follow distance (in metres) for freehand joystick movement.
    static let joystickCameraFollowDistance: CLLocationDistance = 500

    // MARK: - Localization Keys & Default English Strings

    var titleKey: String {
        switch self {
        case .walking:
            "movement.mode.walking"
        case .cycling:
            "movement.mode.cycling"
        case .driving:
            "movement.mode.driving"
        }
    }

    var defaultTitle: String {
        switch self {
        case .walking:
            "Walking"
        case .cycling:
            "Cycling"
        case .driving:
            "Driving"
        }
    }

    var returnTripActionKey: String {
        switch self {
        case .walking:
            "route.action.walkRouteBack"
        case .cycling:
            "route.action.rideRouteBack"
        case .driving:
            "route.action.driveRouteBack"
        }
    }

    var defaultReturnTripActionTitle: String {
        switch self {
        case .walking:
            "Walk Route Back"
        case .cycling:
            "Ride Route Back"
        case .driving:
            "Drive Route Back"
        }
    }

    var resumeActionKey: String {
        switch self {
        case .walking:
            "recovery.action.resumeWalking"
        case .cycling:
            "recovery.action.resumeCycling"
        case .driving:
            "recovery.action.resumeDriving"
        }
    }

    var defaultResumeActionTitle: String {
        switch self {
        case .walking:
            "Resume Walking"
        case .cycling:
            "Resume Cycling"
        case .driving:
            "Resume Driving"
        }
    }

    var localizedTitle: String {
        AppLocalization.string(defaultTitle)
    }

    var localizedReturnTripActionTitle: String {
        AppLocalization.string(defaultReturnTripActionTitle)
    }

    var localizedResumeActionTitle: String {
        AppLocalization.string(defaultResumeActionTitle)
    }
}

/// Persisted custom target speeds and motion realism options for Walking, Cycling, and Driving (0.9.9+).
struct MovementSpeedPreferences: Codable, Equatable, Sendable {
    private(set) var walkingSpeedMetresPerSecond: Double
    private(set) var cyclingSpeedMetresPerSecond: Double
    private(set) var drivingSpeedMetresPerSecond: Double
    private(set) var isHighSpeedUnlocked: Bool
    private(set) var isNaturalSpeedVariationEnabled: Bool

    static let `default` = MovementSpeedPreferences()

    init(
        walkingSpeedMetresPerSecond: Double = RouteMovementMode.walking.defaultSpeedMetresPerSecond,
        cyclingSpeedMetresPerSecond: Double = RouteMovementMode.cycling.defaultSpeedMetresPerSecond,
        drivingSpeedMetresPerSecond: Double = RouteMovementMode.driving.defaultSpeedMetresPerSecond,
        isHighSpeedUnlocked: Bool = false,
        isNaturalSpeedVariationEnabled: Bool = false
    ) {
        self.isHighSpeedUnlocked = isHighSpeedUnlocked
        self.isNaturalSpeedVariationEnabled = isNaturalSpeedVariationEnabled
        self.walkingSpeedMetresPerSecond = RouteMovementMode.walking.clampedSpeed(walkingSpeedMetresPerSecond)
        self.cyclingSpeedMetresPerSecond = RouteMovementMode.cycling.clampedSpeed(cyclingSpeedMetresPerSecond)
        self.drivingSpeedMetresPerSecond = RouteMovementMode.driving.clampedSpeed(
            drivingSpeedMetresPerSecond,
            highSpeedUnlocked: isHighSpeedUnlocked
        )
    }

    enum CodingKeys: String, CodingKey {
        case walkingSpeedMetresPerSecond
        case cyclingSpeedMetresPerSecond
        case drivingSpeedMetresPerSecond
        case isHighSpeedUnlocked
        case isNaturalSpeedVariationEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let highSpeed = try container.decodeIfPresent(Bool.self, forKey: .isHighSpeedUnlocked) ?? false
        let variation = try container.decodeIfPresent(Bool.self, forKey: .isNaturalSpeedVariationEnabled) ?? false
        let walking = try container.decodeIfPresent(Double.self, forKey: .walkingSpeedMetresPerSecond)
            ?? RouteMovementMode.walking.defaultSpeedMetresPerSecond
        let cycling = try container.decodeIfPresent(Double.self, forKey: .cyclingSpeedMetresPerSecond)
            ?? RouteMovementMode.cycling.defaultSpeedMetresPerSecond
        let driving = try container.decodeIfPresent(Double.self, forKey: .drivingSpeedMetresPerSecond)
            ?? RouteMovementMode.driving.defaultSpeedMetresPerSecond

        self.isHighSpeedUnlocked = highSpeed
        self.isNaturalSpeedVariationEnabled = variation
        self.walkingSpeedMetresPerSecond = RouteMovementMode.walking.clampedSpeed(walking)
        self.cyclingSpeedMetresPerSecond = RouteMovementMode.cycling.clampedSpeed(cycling)
        self.drivingSpeedMetresPerSecond = RouteMovementMode.driving.clampedSpeed(
            driving,
            highSpeedUnlocked: highSpeed
        )
    }

    func speed(for mode: RouteMovementMode) -> Double {
        switch mode {
        case .walking:
            walkingSpeedMetresPerSecond
        case .cycling:
            cyclingSpeedMetresPerSecond
        case .driving:
            drivingSpeedMetresPerSecond
        }
    }

    mutating func setSpeed(_ speed: Double, for mode: RouteMovementMode) {
        let clamped = mode.clampedSpeed(speed, highSpeedUnlocked: isHighSpeedUnlocked)
        switch mode {
        case .walking:
            walkingSpeedMetresPerSecond = clamped
        case .cycling:
            cyclingSpeedMetresPerSecond = clamped
        case .driving:
            drivingSpeedMetresPerSecond = clamped
        }
    }

    mutating func setHighSpeedUnlocked(_ unlocked: Bool) {
        isHighSpeedUnlocked = unlocked
        if !unlocked {
            drivingSpeedMetresPerSecond = RouteMovementMode.driving.clampedSpeed(
                drivingSpeedMetresPerSecond,
                highSpeedUnlocked: false
            )
        }
    }

    mutating func setNaturalSpeedVariationEnabled(_ enabled: Bool) {
        isNaturalSpeedVariationEnabled = enabled
    }

    mutating func reset(mode: RouteMovementMode) {
        setSpeed(mode.defaultSpeedMetresPerSecond, for: mode)
    }

    mutating func resetAll() {
        self = .default
    }

    func isCustomized(for mode: RouteMovementMode) -> Bool {
        abs(speed(for: mode) - mode.defaultSpeedMetresPerSecond) > 1e-6
    }

    var hasCustomSpeeds: Bool {
        RouteMovementMode.allCases.contains { isCustomized(for: $0) }
            || isHighSpeedUnlocked
            || isNaturalSpeedVariationEnabled
    }
}
