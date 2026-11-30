import CoreLocation
import Foundation

struct CodableCoordinate: Codable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct SessionRecoveryRecord: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case fixedLocation
        case walkingRoute
        case cyclingRoute
        case drivingRoute
        case joystick
    }

    var kind: Kind
    var lastReportedLocation: LocationTarget
    var destination: LocationTarget?
    var walkingPaceMetresPerSecond: Double?
    var movementMode: RouteMovementMode?
    var targetSpeedMetresPerSecond: Double?
    var routeOrigin: RouteOrigin?
    var remainingWaypoints: [CodableCoordinate]?
    let startedAt: Date
    var updatedAt: Date

    var isWalkingRoute: Bool {
        kind == .walkingRoute && destination != nil
    }

    var isRouteSession: Bool {
        switch kind {
        case .walkingRoute, .cyclingRoute, .drivingRoute:
            destination != nil || (remainingWaypoints?.count ?? 0) >= 2
        case .fixedLocation, .joystick:
            false
        }
    }

    var isJoystickSession: Bool {
        kind == .joystick
    }

    var resolvedMovementMode: RouteMovementMode? {
        if let movementMode {
            return movementMode
        }
        switch kind {
        case .walkingRoute:
            return .walking
        case .cyclingRoute:
            return .cycling
        case .drivingRoute:
            return .driving
        case .fixedLocation, .joystick:
            return nil
        }
    }

    var resolvedTargetSpeedMetresPerSecond: Double? {
        if let targetSpeedMetresPerSecond {
            return targetSpeedMetresPerSecond
        }
        if let walkingPaceMetresPerSecond {
            return walkingPaceMetresPerSecond
        }
        return resolvedMovementMode?.defaultSpeedMetresPerSecond
    }

    var remainingCoordinates: [CLLocationCoordinate2D]? {
        guard let remainingWaypoints, !remainingWaypoints.isEmpty else { return nil }
        return remainingWaypoints.map(\.coordinate)
    }

    static func kind(for mode: RouteMovementMode) -> Kind {
        switch mode {
        case .walking:
            .walkingRoute
        case .cycling:
            .cyclingRoute
        case .driving:
            .drivingRoute
        }
    }

    static func fixed(at target: LocationTarget) -> SessionRecoveryRecord {
        let now = Date.now
        return SessionRecoveryRecord(
            kind: .fixedLocation,
            lastReportedLocation: target,
            destination: nil,
            walkingPaceMetresPerSecond: nil,
            movementMode: nil,
            targetSpeedMetresPerSecond: nil,
            routeOrigin: nil,
            remainingWaypoints: nil,
            startedAt: now,
            updatedAt: now
        )
    }

    static func walking(
        from start: LocationTarget,
        to destination: LocationTarget,
        paceMetresPerSecond: Double
    ) -> SessionRecoveryRecord {
        route(
            from: start,
            to: destination,
            mode: .walking,
            targetSpeedMetresPerSecond: paceMetresPerSecond,
            origin: .appleMaps,
            remainingCoordinates: nil
        )
    }

    static func route(
        from start: LocationTarget,
        to destination: LocationTarget,
        mode: RouteMovementMode,
        targetSpeedMetresPerSecond: Double,
        origin: RouteOrigin = .appleMaps,
        remainingCoordinates: [CLLocationCoordinate2D]? = nil
    ) -> SessionRecoveryRecord {
        let now = Date.now
        let clampedSpeed = mode.clampedSpeed(targetSpeedMetresPerSecond)
        let waypoints: [CodableCoordinate]?
        if let remainingCoordinates, !remainingCoordinates.isEmpty {
            waypoints = remainingCoordinates.map(CodableCoordinate.init)
        } else {
            waypoints = nil
        }
        return SessionRecoveryRecord(
            kind: kind(for: mode),
            lastReportedLocation: start,
            destination: destination,
            walkingPaceMetresPerSecond: mode == .walking ? clampedSpeed : nil,
            movementMode: mode,
            targetSpeedMetresPerSecond: clampedSpeed,
            routeOrigin: origin,
            remainingWaypoints: waypoints,
            startedAt: now,
            updatedAt: now
        )
    }

    static func joystick(at target: LocationTarget) -> SessionRecoveryRecord {
        let now = Date.now
        return SessionRecoveryRecord(
            kind: .joystick,
            lastReportedLocation: target,
            destination: nil,
            walkingPaceMetresPerSecond: nil,
            movementMode: nil,
            targetSpeedMetresPerSecond: nil,
            routeOrigin: nil,
            remainingWaypoints: nil,
            startedAt: now,
            updatedAt: now
        )
    }
}
