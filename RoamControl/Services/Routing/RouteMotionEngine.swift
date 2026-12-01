import CoreLocation
import Foundation

/// Snapshot produced on each deterministic step of `RouteMotionEngine`.
struct RouteMotionSnapshot: Equatable, Sendable {
    let coordinate: CLLocationCoordinate2D
    let heading: CLLocationDirection
    let distanceTravelled: CLLocationDistance
    let remainingDistance: CLLocationDistance
    let currentSpeedMetresPerSecond: Double
    let remainingDuration: TimeInterval
    let progress: Double
    let isPausedAtManeuver: Bool
    let hasArrived: Bool

    static func == (lhs: RouteMotionSnapshot, rhs: RouteMotionSnapshot) -> Bool {
        lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
            && lhs.heading == rhs.heading
            && lhs.distanceTravelled == rhs.distanceTravelled
            && lhs.remainingDistance == rhs.remainingDistance
            && lhs.currentSpeedMetresPerSecond == rhs.currentSpeedMetresPerSecond
            && lhs.remainingDuration == rhs.remainingDuration
            && lhs.progress == rhs.progress
            && lhs.isPausedAtManeuver == rhs.isPausedAtManeuver
            && lhs.hasArrived == rhs.hasArrived
    }
}

/// Pure deterministic route physics stepper designed for 5 Hz (200 ms) simulated
/// device location updates plus frame-rate map marker interpolation (0.9.5 / 0.9.9).
struct RouteMotionEngine: Sendable {
    /// Device simulation cadence: 5 Hz (200 ms).
    static let deviceUpdateInterval: TimeInterval = 0.2
    static let deviceUpdateFrequencyHz: Double = 5.0

    /// Maximum internal physics substep so braking & maneuver stops remain accurate
    /// even if a caller advances by a larger `dt`.
    private static let maxPhysicsSubstep: TimeInterval = 0.05

    /// Maneuvers within this buffer of the route endpoints do not trigger mid-route stops.
    private static let endpointManeuverMarginMetres: CLLocationDistance = 5.0
    private static let maneuverTriggerDistanceMetres: CLLocationDistance = 0.35

    let route: PlannedRoute
    private(set) var mode: RouteMovementMode
    private(set) var targetSpeedMetresPerSecond: Double
    private(set) var highSpeedUnlocked: Bool
    private(set) var naturalSpeedVariationEnabled: Bool
    private(set) var distanceTravelled: CLLocationDistance
    private(set) var currentSpeedMetresPerSecond: Double
    private(set) var isUserPaused: Bool
    private(set) var hasArrived: Bool

    private var elapsedMovingSeconds: TimeInterval = 0
    private var remainingManeuverPauseSeconds: TimeInterval = 0
    private var completedPauseManeuverIndices: Set<Int> = []

    init(
        route: PlannedRoute,
        mode: RouteMovementMode,
        targetSpeedMetresPerSecond: Double? = nil,
        initialDistanceTravelled: CLLocationDistance = 0,
        highSpeedUnlocked: Bool = false,
        naturalSpeedVariationEnabled: Bool = false
    ) {
        self.route = route
        self.mode = mode
        self.highSpeedUnlocked = highSpeedUnlocked
        self.naturalSpeedVariationEnabled = naturalSpeedVariationEnabled
        let requestedSpeed = targetSpeedMetresPerSecond ?? mode.defaultSpeedMetresPerSecond
        self.targetSpeedMetresPerSecond = mode.clampedSpeed(requestedSpeed, highSpeedUnlocked: highSpeedUnlocked)
        let clampedStart = min(max(initialDistanceTravelled, 0), route.totalDistance)
        self.distanceTravelled = clampedStart
        self.currentSpeedMetresPerSecond = 0
        self.isUserPaused = false
        self.hasArrived = clampedStart >= route.totalDistance

        // Pre-mark any maneuvers already behind the starting distance (e.g. session recovery).
        for (index, maneuver) in route.maneuvers.enumerated()
        where maneuver.distanceAlongRoute <= clampedStart + Self.maneuverTriggerDistanceMetres {
            completedPauseManeuverIndices.insert(index)
        }
    }

    init(
        route: PlannedRoute,
        mode: RouteMovementMode,
        speedPreferences: MovementSpeedPreferences,
        initialDistanceTravelled: CLLocationDistance = 0
    ) {
        self.init(
            route: route,
            mode: mode,
            targetSpeedMetresPerSecond: speedPreferences.speed(for: mode),
            initialDistanceTravelled: initialDistanceTravelled,
            highSpeedUnlocked: speedPreferences.isHighSpeedUnlocked,
            naturalSpeedVariationEnabled: speedPreferences.isNaturalSpeedVariationEnabled
        )
    }

    // MARK: - Live Properties

    var remainingDistance: CLLocationDistance {
        max(0, route.totalDistance - distanceTravelled)
    }

    var progress: Double {
        guard route.totalDistance > 0 else { return 0 }
        return min(max(distanceTravelled / route.totalDistance, 0), 1)
    }

    var isPausedAtManeuver: Bool {
        remainingManeuverPauseSeconds > 0
    }

    var currentCoordinate: CLLocationCoordinate2D {
        route.coordinate(at: distanceTravelled)
    }

    var currentHeading: CLLocationDirection {
        route.heading(at: distanceTravelled)
    }

    /// Estimated remaining duration accounting for movement mode, custom target speed,
    /// upcoming maneuver slowdowns/pauses, and deceleration into the destination.
    var remainingDuration: TimeInterval {
        guard !hasArrived, remainingDistance > 0 else { return 0 }

        let cruiseSpeed = max(targetSpeedMetresPerSecond, 0.1)
        var estimate = remainingDistance / cruiseSpeed

        switch mode {
        case .walking:
            // Minor ramp-up / final stop overhead.
            let rampDelta = max(0, cruiseSpeed - currentSpeedMetresPerSecond)
            estimate += rampDelta / (2.0 * accelerationRate(for: .walking))

        case .cycling:
            // Account for proactive slowdowns around upcoming bends.
            for maneuver in route.maneuvers where maneuver.distanceAlongRoute > distanceTravelled {
                let cornerSpeed = corneringSpeed(
                    for: .cycling,
                    turnAngleDegrees: maneuver.turnAngleDegrees,
                    targetSpeed: cruiseSpeed
                )
                if cornerSpeed < cruiseSpeed {
                    let speedLoss = cruiseSpeed - cornerSpeed
                    estimate += (speedLoss / cruiseSpeed) * 2.5
                }
            }
            let rampDelta = max(0, cruiseSpeed - currentSpeedMetresPerSecond)
            estimate += rampDelta / (2.0 * accelerationRate(for: .cycling))

        case .driving:
            estimate += remainingManeuverPauseSeconds
            let accel = accelerationRate(for: .driving)
            let brake = comfortableBrakingRate(for: .driving)

            for (index, maneuver) in route.maneuvers.enumerated()
            where maneuver.distanceAlongRoute > distanceTravelled
                && maneuver.distanceAlongRoute < route.totalDistance - Self.endpointManeuverMarginMetres
            {
                if maneuver.shouldPauseBriefly && !completedPauseManeuverIndices.contains(index) {
                    estimate += Self.drivingPauseDuration(for: maneuver)
                    // Braking to zero and re-accelerating back to cruise adds v/(2a_brake) + v/(2a_accel)
                    estimate += cruiseSpeed / (2.0 * brake) + cruiseSpeed / (2.0 * accel)
                } else {
                    let cornerSpeed = corneringSpeed(
                        for: .driving,
                        turnAngleDegrees: maneuver.turnAngleDegrees,
                        targetSpeed: cruiseSpeed
                    )
                    if cornerSpeed < cruiseSpeed {
                        let speedDrop = cruiseSpeed - cornerSpeed
                        estimate += (speedDrop * speedDrop) / (2.0 * cruiseSpeed) * (1.0 / brake + 1.0 / accel)
                    }
                }
            }

            // Final braking to destination + current acceleration deficit.
            estimate += cruiseSpeed / (2.0 * brake)
            let rampDelta = max(0, cruiseSpeed - currentSpeedMetresPerSecond)
            estimate += rampDelta / (2.0 * accel)
        }

        return max(0, estimate)
    }

    var snapshot: RouteMotionSnapshot {
        RouteMotionSnapshot(
            coordinate: currentCoordinate,
            heading: currentHeading,
            distanceTravelled: distanceTravelled,
            remainingDistance: remainingDistance,
            currentSpeedMetresPerSecond: currentSpeedMetresPerSecond,
            remainingDuration: remainingDuration,
            progress: progress,
            isPausedAtManeuver: isPausedAtManeuver,
            hasArrived: hasArrived
        )
    }

    // MARK: - Runtime Controls

    mutating func setTargetSpeed(_ speedMetresPerSecond: Double) {
        targetSpeedMetresPerSecond = mode.clampedSpeed(speedMetresPerSecond, highSpeedUnlocked: highSpeedUnlocked)
    }

    mutating func setHighSpeedUnlocked(_ unlocked: Bool) {
        highSpeedUnlocked = unlocked
        targetSpeedMetresPerSecond = mode.clampedSpeed(targetSpeedMetresPerSecond, highSpeedUnlocked: unlocked)
    }

    mutating func setNaturalSpeedVariationEnabled(_ enabled: Bool) {
        naturalSpeedVariationEnabled = enabled
    }

    mutating func setUserPaused(_ paused: Bool) {
        isUserPaused = paused
        if paused {
            currentSpeedMetresPerSecond = 0
        }
    }

    // MARK: - Deterministic Physics Stepper

    /// Advances the simulation by `dt` seconds and returns the updated state snapshot.
    @discardableResult
    mutating func step(dt: TimeInterval) -> RouteMotionSnapshot {
        guard dt.isFinite, dt > 0, !isUserPaused, !hasArrived else {
            return snapshot
        }

        var remaining = dt
        while remaining > 1e-9 && !hasArrived {
            let slice = min(remaining, Self.maxPhysicsSubstep)
            advanceSubstep(dt: slice)
            remaining -= slice
        }

        return snapshot
    }

    /// Smoothly interpolates between two 5 Hz device-update coordinates at display
    /// refresh cadence (`fraction` in `0...1`).
    static func interpolatedCoordinate(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        fraction: Double
    ) -> CLLocationCoordinate2D {
        GeodesicMath.interpolate(from: start, to: end, fraction: fraction)
    }

    /// Deterministic driving pause duration (`1.5...3.0` seconds) for sharp or
    /// major intersection maneuvers.
    static func drivingPauseDuration(for maneuver: RouteManeuver) -> TimeInterval {
        guard maneuver.shouldPauseBriefly else { return 0 }
        // Maps [75°, 180°] smoothly into [1.6s, 2.8s] with minor deterministic
        // variation from distanceAlongRoute, strictly clamped within [1.5s, 3.0s].
        let normalizedTurn = min(max((maneuver.turnAngleDegrees - 75.0) / 105.0, 0.0), 1.0)
        let distanceVariation = abs(sin(maneuver.distanceAlongRoute * 0.037)) * 0.25
        let duration = 1.6 + normalizedTurn * 1.15 + distanceVariation
        return min(max(duration, 1.5), 3.0)
    }

    // MARK: - Private Physics Implementation

    private mutating func advanceSubstep(dt: TimeInterval) {
        // Handle active driving intersection pause.
        if remainingManeuverPauseSeconds > 0 {
            currentSpeedMetresPerSecond = 0
            remainingManeuverPauseSeconds = max(0, remainingManeuverPauseSeconds - dt)
            return
        }

        elapsedMovingSeconds += dt
        let desiredSpeed = computeSpeedEnvelope()
        let accel = accelerationRate(for: mode)
        let maxBrake = maxBrakingRate(for: mode)

        if currentSpeedMetresPerSecond < desiredSpeed {
            currentSpeedMetresPerSecond = min(desiredSpeed, currentSpeedMetresPerSecond + accel * dt)
        } else if currentSpeedMetresPerSecond > desiredSpeed {
            currentSpeedMetresPerSecond = max(desiredSpeed, currentSpeedMetresPerSecond - maxBrake * dt)
        }

        let deltaDistance = currentSpeedMetresPerSecond * dt
        let nextDistance = distanceTravelled + deltaDistance

        // Check if driving encounters an uncompleted pause maneuver during this substep.
        if mode == .driving,
           let stopMatch = nextPauseManeuver(between: distanceTravelled, and: nextDistance)
        {
            distanceTravelled = stopMatch.maneuver.distanceAlongRoute
            currentSpeedMetresPerSecond = 0
            remainingManeuverPauseSeconds = Self.drivingPauseDuration(for: stopMatch.maneuver)
            completedPauseManeuverIndices.insert(stopMatch.index)
            return
        }

        if nextDistance >= route.totalDistance - 1e-6 {
            distanceTravelled = route.totalDistance
            currentSpeedMetresPerSecond = 0
            hasArrived = true
        } else {
            distanceTravelled = nextDistance
        }
    }

    private func computeSpeedEnvelope() -> Double {
        let baseCruise = targetSpeedMetresPerSecond
        let cruise: Double
        if naturalSpeedVariationEnabled {
            // Smooth dual-harmonic ±8% organic variation so straightaways are never robotic.
            let wave = 0.052 * sin(elapsedMovingSeconds * 0.43)
                + 0.028 * sin(elapsedMovingSeconds * 1.13 + 0.7)
            cruise = mode.clampedSpeed(baseCruise * (1.0 + wave), highSpeedUnlocked: highSpeedUnlocked)
        } else {
            cruise = baseCruise
        }
        let brake = comfortableBrakingRate(for: mode)
        let creep = minimumCreepSpeed(for: mode)

        // Destination braking curve: v = sqrt(2 * a * remainingDistance)
        var limit = cruise
        if remainingDistance > 0 {
            let destLimit = max(creep, sqrt(2.0 * brake * remainingDistance))
            limit = min(limit, destLimit)
        }

        guard mode != .walking else {
            return limit
        }

        // Look ahead at upcoming bends and intersections.
        let lookaheadHorizon = (cruise * cruise) / (2.0 * brake) + 25.0
        for (index, maneuver) in route.maneuvers.enumerated() {
            let distToManeuver = maneuver.distanceAlongRoute - distanceTravelled

            // Keep corner speed slightly past the apex so cycling/driving doesn't jump mid-turn.
            if distToManeuver < 0 && distToManeuver >= -4.0 {
                let apexSpeed = corneringSpeed(
                    for: mode,
                    turnAngleDegrees: maneuver.turnAngleDegrees,
                    targetSpeed: cruise
                )
                limit = min(limit, apexSpeed)
                continue
            }

            guard distToManeuver >= 0 else { continue }
            if distToManeuver > lookaheadHorizon { break }

            let isEndpoint = maneuver.distanceAlongRoute <= Self.endpointManeuverMarginMetres
                || maneuver.distanceAlongRoute >= route.totalDistance - Self.endpointManeuverMarginMetres

            if mode == .driving
                && maneuver.shouldPauseBriefly
                && !isEndpoint
                && !completedPauseManeuverIndices.contains(index)
            {
                let stopApproachSpeed = max(creep, sqrt(2.0 * brake * distToManeuver))
                limit = min(limit, stopApproachSpeed)
            } else {
                let cornerSpeed = corneringSpeed(
                    for: mode,
                    turnAngleDegrees: maneuver.turnAngleDegrees,
                    targetSpeed: cruise
                )
                let brakingEnvelope = sqrt(cornerSpeed * cornerSpeed + 2.0 * brake * distToManeuver)
                limit = min(limit, brakingEnvelope)
            }
        }

        return limit
    }

    private func nextPauseManeuver(
        between startDistance: CLLocationDistance,
        and endDistance: CLLocationDistance
    ) -> (index: Int, maneuver: RouteManeuver)? {
        for (index, maneuver) in route.maneuvers.enumerated() {
            guard maneuver.shouldPauseBriefly,
                  !completedPauseManeuverIndices.contains(index),
                  maneuver.distanceAlongRoute > Self.endpointManeuverMarginMetres,
                  maneuver.distanceAlongRoute < route.totalDistance - Self.endpointManeuverMarginMetres
            else {
                continue
            }

            let d = maneuver.distanceAlongRoute
            if d >= startDistance - 1e-6 && d <= endDistance + Self.maneuverTriggerDistanceMetres {
                return (index, maneuver)
            }
        }
        return nil
    }

    private var highSpeedPhysicsScale: Double {
        guard mode == .driving, targetSpeedMetresPerSecond > RouteMovementMode.driving.maxSpeedMetresPerSecond else {
            return 1.0
        }
        return max(1.0, targetSpeedMetresPerSecond / RouteMovementMode.driving.maxSpeedMetresPerSecond)
    }

    private func accelerationRate(for mode: RouteMovementMode) -> Double {
        switch mode {
        case .walking:
            1.2
        case .cycling:
            1.4
        case .driving:
            2.2 * highSpeedPhysicsScale
        }
    }

    private func comfortableBrakingRate(for mode: RouteMovementMode) -> Double {
        switch mode {
        case .walking:
            1.5
        case .cycling:
            2.0
        case .driving:
            2.8 * highSpeedPhysicsScale
        }
    }

    private func maxBrakingRate(for mode: RouteMovementMode) -> Double {
        switch mode {
        case .walking:
            2.0
        case .cycling:
            3.0
        case .driving:
            4.2 * highSpeedPhysicsScale
        }
    }

    private func minimumCreepSpeed(for mode: RouteMovementMode) -> Double {
        switch mode {
        case .walking:
            0.35
        case .cycling:
            0.55
        case .driving:
            0.75
        }
    }

    /// Computes realistic cornering speed proportional to the turn deflection angle.
    private func corneringSpeed(
        for mode: RouteMovementMode,
        turnAngleDegrees: Double,
        targetSpeed: Double
    ) -> Double {
        let clampedAngle = min(max(turnAngleDegrees, 0), 180)
        // Normalize [30°, 135°] -> [0.0, 1.0] severity.
        let severity = min(max((clampedAngle - 30.0) / 105.0, 0.0), 1.0)

        switch mode {
        case .walking:
            return targetSpeed
        case .cycling:
            // Gentle bends: ~80% target; 90° corner: ~48% target; hairpin: ~30% target.
            let factor = 0.80 - 0.50 * severity
            return max(1.4, min(targetSpeed, targetSpeed * factor))
        case .driving:
            // Gentle bends: ~72% target (capped ~10 m/s); 90° turn: ~35% (capped ~4.5 m/s); hairpin: ~22% (~2.5 m/s).
            let factor = 0.72 - 0.50 * severity
            let physicsCap = 10.5 - 8.0 * severity
            return max(2.2, min(targetSpeed, min(targetSpeed * factor, physicsCap)))
        }
    }
}

// MARK: - Joystick Kinematics (0.9.5)

/// Normalized 2D thumb offset inside the unit circle (`dx`: East/West, `dy`: North/South).
struct JoystickInput: Equatable, Sendable {
    let dx: Double
    let dy: Double

    static let zero = JoystickInput(dx: 0, dy: 0)

    /// Input clamped to the unit circle (`dx^2 + dy^2 <= 1`).
    var clampedToUnitCircle: JoystickInput {
        guard dx.isFinite, dy.isFinite else { return .zero }
        let magnitude = hypot(dx, dy)
        if magnitude <= 1.0 {
            return self
        }
        return JoystickInput(dx: dx / magnitude, dy: dy / magnitude)
    }

    var rawMagnitude: Double {
        guard dx.isFinite, dy.isFinite else { return 0 }
        return min(hypot(dx, dy), 1.0)
    }
}

/// Velocity vector computed from joystick deflection.
struct JoystickVelocity: Equatable, Sendable {
    let eastMetresPerSecond: Double
    let northMetresPerSecond: Double
    let speedMetresPerSecond: Double
    let bearingDegrees: CLLocationDirection?
    /// Progressive cubic intensity in `[0, 1]` after deadzone remapping.
    let responseIntensity: Double

    static let stationary = JoystickVelocity(
        eastMetresPerSecond: 0,
        northMetresPerSecond: 0,
        speedMetresPerSecond: 0,
        bearingDegrees: nil,
        responseIntensity: 0
    )
}

/// Outcome of advancing a coordinate with `JoystickKinematics.advance`.
struct JoystickStepResult: Equatable, Sendable {
    let coordinate: CLLocationCoordinate2D
    let velocity: JoystickVelocity
    let distanceMovedMetres: CLLocationDistance

    static func == (lhs: JoystickStepResult, rhs: JoystickStepResult) -> Bool {
        lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
            && lhs.velocity == rhs.velocity
            && lhs.distanceMovedMetres == rhs.distanceMovedMetres
    }
}

/// Free manual joystick movement kinematics with a progressive cubic response
/// curve and spherical-Earth position advancement (0.9.5).
enum JoystickKinematics: Sendable {
    static let defaultDeadzone: Double = 0.05

    /// Computes progressive cubic velocity vector from normalized joystick offset `(dx, dy)`
    /// where `+dx` is East and `+dy` is North.
    static func velocity(
        for input: JoystickInput,
        maxSpeedMetresPerSecond: Double,
        deadzone: Double = defaultDeadzone
    ) -> JoystickVelocity {
        guard maxSpeedMetresPerSecond.isFinite, maxSpeedMetresPerSecond > 0 else {
            return .stationary
        }

        let clamped = input.clampedToUnitCircle
        let magnitude = clamped.rawMagnitude
        let safeDeadzone = min(max(deadzone.isFinite ? deadzone : defaultDeadzone, 0.0), 0.95)

        guard magnitude > safeDeadzone else {
            return .stationary
        }

        let linearIntensity = min(max((magnitude - safeDeadzone) / (1.0 - safeDeadzone), 0.0), 1.0)
        // Progressive cubic curve: gentle fine control near center, full speed at rim.
        let cubicIntensity = linearIntensity * linearIntensity * linearIntensity
        let speed = cubicIntensity * maxSpeedMetresPerSecond

        let unitX = clamped.dx / magnitude
        let unitY = clamped.dy / magnitude
        let east = unitX * speed
        let north = unitY * speed

        // Compass bearing: 0° = North (+dy), 90° = East (+dx), 180° = South (-dy), 270° = West (-dx).
        var bearing = atan2(unitX, unitY) * 180.0 / .pi
        if bearing < 0 {
            bearing += 360.0
        }
        bearing = bearing.truncatingRemainder(dividingBy: 360.0)

        return JoystickVelocity(
            eastMetresPerSecond: east,
            northMetresPerSecond: north,
            speedMetresPerSecond: speed,
            bearingDegrees: bearing,
            responseIntensity: cubicIntensity
        )
    }

    /// Advances `coordinate` over `dt` seconds using spherical-Earth geodesy.
    static func advance(
        from coordinate: CLLocationCoordinate2D,
        input: JoystickInput,
        maxSpeedMetresPerSecond: Double,
        dt: TimeInterval,
        deadzone: Double = defaultDeadzone
    ) -> JoystickStepResult {
        let velocity = velocity(
            for: input,
            maxSpeedMetresPerSecond: maxSpeedMetresPerSecond,
            deadzone: deadzone
        )

        guard dt.isFinite,
              dt > 0,
              velocity.speedMetresPerSecond > 0,
              let bearing = velocity.bearingDegrees
        else {
            return JoystickStepResult(
                coordinate: coordinate,
                velocity: velocity,
                distanceMovedMetres: 0
            )
        }

        let distance = velocity.speedMetresPerSecond * dt
        let nextCoordinate = GeodesicMath.destination(
            from: coordinate,
            bearingDegrees: bearing,
            distanceMetres: distance
        )

        return JoystickStepResult(
            coordinate: nextCoordinate,
            velocity: velocity,
            distanceMovedMetres: distance
        )
    }
}
