import CoreLocation
import Foundation
import MapKit

/// Movement simulation mode supported for Apple Maps, manual, freehand, and GPX routes (0.9.5 / 0.9.9).
enum RouteMovementMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case walking
    case cycling
    case driving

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

    /// Default cruising speed in metres per second (~5 km/h walking, ~18 km/h cycling, ~50 km/h driving).
    var defaultSpeedMetresPerSecond: Double {
        switch self {
        case .walking:
            1.4
        case .cycling:
            5.0
        case .driving:
            13.9
        }
    }

    /// Maximum configurable speed in metres per second.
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

    var speedRange: ClosedRange<Double> {
        minSpeedMetresPerSecond...maxSpeedMetresPerSecond
    }

    /// Clamps `speed` to this mode's valid range, falling back to the mode default
    /// when `speed` is non-finite.
    func clampedSpeed(_ speed: Double) -> Double {
        guard speed.isFinite else {
            return defaultSpeedMetresPerSecond
        }
        return min(max(speed, minSpeedMetresPerSecond), maxSpeedMetresPerSecond)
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

/// Persisted custom target speeds for Walking, Cycling, and Driving (0.9.9).
struct MovementSpeedPreferences: Codable, Equatable, Sendable {
    private(set) var walkingSpeedMetresPerSecond: Double
    private(set) var cyclingSpeedMetresPerSecond: Double
    private(set) var drivingSpeedMetresPerSecond: Double

    static let `default` = MovementSpeedPreferences()

    init(
        walkingSpeedMetresPerSecond: Double = RouteMovementMode.walking.defaultSpeedMetresPerSecond,
        cyclingSpeedMetresPerSecond: Double = RouteMovementMode.cycling.defaultSpeedMetresPerSecond,
        drivingSpeedMetresPerSecond: Double = RouteMovementMode.driving.defaultSpeedMetresPerSecond
    ) {
        self.walkingSpeedMetresPerSecond = RouteMovementMode.walking.clampedSpeed(walkingSpeedMetresPerSecond)
        self.cyclingSpeedMetresPerSecond = RouteMovementMode.cycling.clampedSpeed(cyclingSpeedMetresPerSecond)
        self.drivingSpeedMetresPerSecond = RouteMovementMode.driving.clampedSpeed(drivingSpeedMetresPerSecond)
    }

    enum CodingKeys: String, CodingKey {
        case walkingSpeedMetresPerSecond
        case cyclingSpeedMetresPerSecond
        case drivingSpeedMetresPerSecond
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let walking = try container.decodeIfPresent(Double.self, forKey: .walkingSpeedMetresPerSecond)
            ?? RouteMovementMode.walking.defaultSpeedMetresPerSecond
        let cycling = try container.decodeIfPresent(Double.self, forKey: .cyclingSpeedMetresPerSecond)
            ?? RouteMovementMode.cycling.defaultSpeedMetresPerSecond
        let driving = try container.decodeIfPresent(Double.self, forKey: .drivingSpeedMetresPerSecond)
            ?? RouteMovementMode.driving.defaultSpeedMetresPerSecond

        self.walkingSpeedMetresPerSecond = RouteMovementMode.walking.clampedSpeed(walking)
        self.cyclingSpeedMetresPerSecond = RouteMovementMode.cycling.clampedSpeed(cycling)
        self.drivingSpeedMetresPerSecond = RouteMovementMode.driving.clampedSpeed(driving)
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
        let clamped = mode.clampedSpeed(speed)
        switch mode {
        case .walking:
            walkingSpeedMetresPerSecond = clamped
        case .cycling:
            cyclingSpeedMetresPerSecond = clamped
        case .driving:
            drivingSpeedMetresPerSecond = clamped
        }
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
    }
}
