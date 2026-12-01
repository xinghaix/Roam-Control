import CoreLocation
import Foundation
import MapKit
import Observation

enum WalkingSimulationPhase: Equatable {
    case idle
    case preparing
    case walking
    case paused
    case arrived
    case stopping
    case failed(String)
}

@MainActor
@Observable
final class WalkingSimulationController {
    private static let tickIntervalMilliseconds = 200
    private static let recoveryWaypointSyncIntervalSeconds: TimeInterval = 4.0

    private(set) var phase: WalkingSimulationPhase = .idle
    private(set) var mode: RouteMovementMode = .walking
    private(set) var plannedRoute: PlannedRoute?
    private(set) var currentCoordinate: CLLocationCoordinate2D?
    private(set) var currentHeading: CLLocationDirection = 0
    private(set) var distanceTravelled: CLLocationDistance = 0
    private(set) var totalDistance: CLLocationDistance = 0
    private(set) var currentSpeedMetresPerSecond: Double = 0
    private(set) var remainingDuration: TimeInterval = 0
    private(set) var isPausedAtManeuver = false

    var highSpeedUnlocked = false {
        didSet {
            motionEngine?.setHighSpeedUnlocked(highSpeedUnlocked)
            let clamped = mode.clampedSpeed(targetSpeedMetresPerSecond, highSpeedUnlocked: highSpeedUnlocked)
            if clamped != targetSpeedMetresPerSecond {
                targetSpeedMetresPerSecond = clamped
            } else if let motionEngine {
                remainingDuration = motionEngine.remainingDuration
            }
        }
    }

    var naturalSpeedVariationEnabled = false {
        didSet {
            motionEngine?.setNaturalSpeedVariationEnabled(naturalSpeedVariationEnabled)
        }
    }

    var targetSpeedMetresPerSecond: Double = RouteMovementMode.walking.defaultSpeedMetresPerSecond {
        didSet {
            let clamped = mode.clampedSpeed(targetSpeedMetresPerSecond, highSpeedUnlocked: highSpeedUnlocked)
            if clamped != targetSpeedMetresPerSecond {
                targetSpeedMetresPerSecond = clamped
                return
            }
            motionEngine?.setTargetSpeed(clamped)
            if let motionEngine {
                remainingDuration = motionEngine.remainingDuration
            }
        }
    }

    @ObservationIgnored
    private var motionEngine: RouteMotionEngine?
    @ObservationIgnored
    private(set) var destination: LocationTarget?
    @ObservationIgnored
    private var routeStart: LocationTarget?
    @ObservationIgnored
    private var movementTask: Task<Void, Never>?
    @ObservationIgnored
    private var interpolationFromCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored
    private var interpolationToCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored
    private var interpolationStartDate: Date = .now
    @ObservationIgnored
    private var interpolationDuration: TimeInterval = RouteMotionEngine.deviceUpdateInterval
    @ObservationIgnored
    private var lastWaypointSyncDate: Date = .distantPast

    var progress: Double {
        guard totalDistance > 0 else { return 0 }
        return min(max(distanceTravelled / totalDistance, 0), 1)
    }

    var remainingDistance: CLLocationDistance {
        max(totalDistance - distanceTravelled, 0)
    }

    var returnTripTitle: String {
        mode.localizedReturnTripActionTitle
    }

    var isActivelyMoving: Bool {
        phase == .walking
    }

    var locksDestination: Bool {
        switch phase {
        case .preparing, .walking, .paused, .arrived, .stopping:
            true
        case .idle, .failed:
            false
        }
    }

    var routeCoordinateSource: CoordinateSource {
        guard let plannedRoute else { return .mapSelection }
        return plannedRoute.origin == .gpx ? .gpxImport : .mapSelection
    }

    func prepare(
        route: PlannedRoute,
        mode: RouteMovementMode,
        destination: LocationTarget,
        targetSpeed: Double? = nil,
        highSpeedUnlocked: Bool = false,
        naturalSpeedVariationEnabled: Bool = false
    ) {
        movementTask?.cancel()
        movementTask = nil

        self.mode = mode
        self.highSpeedUnlocked = highSpeedUnlocked
        self.naturalSpeedVariationEnabled = naturalSpeedVariationEnabled
        let resolvedSpeed = mode.clampedSpeed(
            targetSpeed ?? mode.defaultSpeedMetresPerSecond,
            highSpeedUnlocked: highSpeedUnlocked
        )
        let engine = RouteMotionEngine(
            route: route,
            mode: mode,
            targetSpeedMetresPerSecond: resolvedSpeed,
            highSpeedUnlocked: highSpeedUnlocked,
            naturalSpeedVariationEnabled: naturalSpeedVariationEnabled
        )
        motionEngine = engine
        plannedRoute = route
        targetSpeedMetresPerSecond = resolvedSpeed
        totalDistance = route.totalDistance
        distanceTravelled = 0
        currentSpeedMetresPerSecond = 0
        remainingDuration = engine.remainingDuration
        currentHeading = engine.currentHeading
        isPausedAtManeuver = false
        currentCoordinate = nil
        interpolationFromCoordinate = nil
        interpolationToCoordinate = nil
        self.destination = destination

        if let startCoordinate = route.startCoordinate {
            routeStart = LocationTarget(
                name: AppLocalization.string("Route Start"),
                subtitle: AppLocalization.format("Starting point for %@", destination.name),
                latitude: startCoordinate.latitude,
                longitude: startCoordinate.longitude,
                coordinateSource: route.origin == .gpx ? .gpxImport : .mapSelection
            )
        } else {
            routeStart = nil
        }

        phase = route.isValid
            ? .idle
            : .failed(AppLocalization.string("This route does not contain enough detail to simulate movement."))
    }

    func prepareReturnTrip() -> (route: PlannedRoute, destination: LocationTarget)? {
        guard
            phase == .arrived,
            let plannedRoute,
            let returnDestination = routeStart,
            let previousDestination = destination
        else { return nil }

        movementTask?.cancel()
        movementTask = nil

        let reversedRoute = plannedRoute.reversed(destinationName: returnDestination.name)
        let engine = RouteMotionEngine(
            route: reversedRoute,
            mode: mode,
            targetSpeedMetresPerSecond: targetSpeedMetresPerSecond,
            highSpeedUnlocked: highSpeedUnlocked,
            naturalSpeedVariationEnabled: naturalSpeedVariationEnabled
        )
        motionEngine = engine
        self.plannedRoute = reversedRoute
        totalDistance = reversedRoute.totalDistance
        distanceTravelled = 0
        currentSpeedMetresPerSecond = 0
        remainingDuration = engine.remainingDuration
        currentHeading = engine.currentHeading
        isPausedAtManeuver = false
        currentCoordinate = nil
        interpolationFromCoordinate = nil
        interpolationToCoordinate = nil
        destination = returnDestination
        routeStart = previousDestination
        phase = .idle
        return (reversedRoute, returnDestination)
    }

    func interpolatedCoordinate(at date: Date) -> CLLocationCoordinate2D? {
        guard let currentCoordinate else { return nil }
        guard phase == .walking,
              !isPausedAtManeuver,
              let from = interpolationFromCoordinate,
              let to = interpolationToCoordinate
        else {
            return currentCoordinate
        }

        let elapsed = date.timeIntervalSince(interpolationStartDate)
        let duration = max(interpolationDuration, 0.05)
        let fraction = min(max(elapsed / duration, 0.0), 1.0)
        return RouteMotionEngine.interpolatedCoordinate(from: from, to: to, fraction: fraction)
    }

    func start(using appModel: AppModel) async {
        guard
            let route = plannedRoute,
            let startCoordinate = route.startCoordinate,
            let destination,
            phase == .idle || isFailed
        else { return }

        guard case .paired = appModel.pairingStatus else {
            switch mode {
            case .walking:
                phase = .failed(AppLocalization.string("Pair this iPhone before starting a walking session."))
            case .cycling:
                phase = .failed(AppLocalization.string("Pair this iPhone before starting a cycling session."))
            case .driving:
                phase = .failed(AppLocalization.string("Pair this iPhone before starting a driving session."))
            }
            return
        }

        movementTask?.cancel()
        movementTask = nil

        let engine = RouteMotionEngine(
            route: route,
            mode: mode,
            targetSpeedMetresPerSecond: targetSpeedMetresPerSecond,
            highSpeedUnlocked: highSpeedUnlocked,
            naturalSpeedVariationEnabled: naturalSpeedVariationEnabled
        )
        motionEngine = engine
        distanceTravelled = 0
        currentSpeedMetresPerSecond = 0
        remainingDuration = engine.remainingDuration
        currentHeading = engine.currentHeading
        isPausedAtManeuver = false
        currentCoordinate = startCoordinate
        interpolationFromCoordinate = startCoordinate
        interpolationToCoordinate = startCoordinate
        interpolationStartDate = .now
        lastWaypointSyncDate = .now
        phase = .preparing

        await appModel.startRouteSession(
            at: movementTarget(at: startCoordinate, destination: destination),
            destination: destination,
            mode: mode,
            targetSpeedMetresPerSecond: targetSpeedMetresPerSecond,
            origin: route.origin,
            routeCoordinates: route.coordinates
        )

        if case .active = appModel.deviceSession.phase, phase == .preparing {
            phase = .walking
            beginMovement(using: appModel)
        } else if case .idle = appModel.deviceSession.phase, phase == .preparing {
            switch mode {
            case .walking:
                phase = .failed(AppLocalization.string("Roam Control could not start the walking session."))
            case .cycling:
                phase = .failed(AppLocalization.string("Roam Control could not start the cycling session."))
            case .driving:
                phase = .failed(AppLocalization.string("Roam Control could not start the driving session."))
            }
        }
    }

    func togglePause() {
        switch phase {
        case .walking:
            motionEngine?.setUserPaused(true)
            currentSpeedMetresPerSecond = 0
            isPausedAtManeuver = false
            interpolationFromCoordinate = currentCoordinate
            interpolationToCoordinate = currentCoordinate
            phase = .paused
        case .paused:
            motionEngine?.setUserPaused(false)
            phase = .walking
        case .idle, .preparing, .arrived, .stopping, .failed:
            break
        }
    }

    func stop(using appModel: AppModel) {
        guard locksDestination || isFailed else { return }
        movementTask?.cancel()
        movementTask = nil

        if case .idle = appModel.deviceSession.phase {
            clearActiveMotionState()
            phase = .idle
            return
        }

        phase = .stopping
        appModel.stopLocationSession()
    }

    func handleDeviceSessionPhase(
        _ devicePhase: DeviceSessionPhase,
        appModel: AppModel
    ) {
        switch devicePhase {
        case .active:
            if phase == .preparing {
                phase = .walking
                beginMovement(using: appModel)
            }

        case .stopping:
            if locksDestination || isFailed {
                movementTask?.cancel()
                movementTask = nil
                currentSpeedMetresPerSecond = 0
                phase = .stopping
            }

        case .idle:
            guard phase == .stopping else { return }
            movementTask?.cancel()
            movementTask = nil
            clearActiveMotionState()
            phase = .idle

        case .failed(let message):
            guard locksDestination || phase == .preparing else { return }
            movementTask?.cancel()
            movementTask = nil
            clearActiveMotionState()
            phase = .failed(message)

        case .startingTunnel, .discovering, .verifyingTunnel, .connecting:
            break
        }
    }

    func clearFailureAfterPairing() {
        guard isFailed, let plannedRoute, plannedRoute.isValid else { return }
        clearActiveMotionState()
        phase = .idle
    }

    func reset() {
        movementTask?.cancel()
        movementTask = nil
        motionEngine = nil
        plannedRoute = nil
        destination = nil
        routeStart = nil
        clearActiveMotionState()
        totalDistance = 0
        remainingDuration = 0
        phase = .idle
    }

    // MARK: - Private Movement Loop (5 Hz / 200 ms)

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func clearActiveMotionState() {
        currentCoordinate = nil
        interpolationFromCoordinate = nil
        interpolationToCoordinate = nil
        distanceTravelled = 0
        currentSpeedMetresPerSecond = 0
        isPausedAtManeuver = false
    }

    private func beginMovement(using appModel: AppModel) {
        movementTask?.cancel()
        movementTask = Task { @MainActor [weak self, weak appModel] in
            var lastTick = Date.now

            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Self.tickIntervalMilliseconds))
                guard !Task.isCancelled, let self, let appModel else { return }

                let now = Date.now
                let elapsed = min(max(now.timeIntervalSince(lastTick), 0.01), 5.0)
                lastTick = now

                if self.phase == .paused {
                    self.currentSpeedMetresPerSecond = 0
                    self.interpolationFromCoordinate = self.currentCoordinate
                    self.interpolationToCoordinate = self.currentCoordinate
                    continue
                }

                guard self.phase == .walking,
                      let destination = self.destination,
                      var engine = self.motionEngine
                else { return }

                // Hold in place while bounded connection recovery reconnects the session.
                if appModel.deviceSession.isRecoveringConnection {
                    self.currentSpeedMetresPerSecond = 0
                    self.interpolationFromCoordinate = self.currentCoordinate
                    self.interpolationToCoordinate = self.currentCoordinate
                    continue
                }

                let previousCoordinate = self.currentCoordinate ?? engine.currentCoordinate
                let snapshot = engine.step(dt: elapsed)
                self.motionEngine = engine

                self.interpolationFromCoordinate = previousCoordinate
                self.interpolationToCoordinate = snapshot.coordinate
                self.interpolationStartDate = now
                self.interpolationDuration = RouteMotionEngine.deviceUpdateInterval

                self.currentCoordinate = snapshot.coordinate
                self.currentHeading = snapshot.heading
                self.distanceTravelled = snapshot.distanceTravelled
                self.currentSpeedMetresPerSecond = snapshot.currentSpeedMetresPerSecond
                self.remainingDuration = snapshot.remainingDuration
                self.isPausedAtManeuver = snapshot.isPausedAtManeuver

                if now.timeIntervalSince(self.lastWaypointSyncDate) >= Self.recoveryWaypointSyncIntervalSeconds {
                    self.lastWaypointSyncDate = now
                    appModel.updateActiveRouteRemainingCoordinates(
                        self.remainingCoordinates(from: snapshot.distanceTravelled, current: snapshot.coordinate)
                    )
                }

                let target = snapshot.hasArrived
                    ? destination
                    : self.movementTarget(at: snapshot.coordinate, destination: destination)

                let updateResult = appModel.updateSimulatedLocation(target, recordHistory: false)
                switch updateResult {
                case .updated:
                    break
                case .unavailable:
                    if appModel.deviceSession.isRecoveringConnection {
                        continue
                    }
                    self.phase = .failed(AppLocalization.string("The active location session ended before the route finished."))
                    return
                case .failed:
                    self.phase = .failed(AppLocalization.string("Roam Control could not update the active location."))
                    return
                }

                if snapshot.hasArrived {
                    self.currentCoordinate = destination.coordinate
                    self.interpolationFromCoordinate = destination.coordinate
                    self.interpolationToCoordinate = destination.coordinate
                    self.currentSpeedMetresPerSecond = 0
                    self.remainingDuration = 0
                    self.isPausedAtManeuver = false
                    appModel.updateActiveRouteRemainingCoordinates([])
                    self.phase = .arrived
                    return
                }
            }
        }
    }

    private func remainingCoordinates(
        from travelledDistance: CLLocationDistance,
        current: CLLocationCoordinate2D
    ) -> [CLLocationCoordinate2D] {
        guard let plannedRoute else { return [] }
        var remaining: [CLLocationCoordinate2D] = [current]
        for (index, cumulative) in plannedRoute.cumulativeDistances.enumerated()
        where cumulative > travelledDistance + 0.5
        {
            remaining.append(plannedRoute.coordinates[index])
        }
        return remaining
    }

    private func movementTarget(
        at coordinate: CLLocationCoordinate2D,
        destination: LocationTarget
    ) -> LocationTarget {
        let name: String
        switch mode {
        case .walking:
            name = AppLocalization.format("Walking to %@", destination.name)
        case .cycling:
            name = AppLocalization.format("Cycling to %@", destination.name)
        case .driving:
            name = AppLocalization.format("Driving to %@", destination.name)
        }

        return LocationTarget(
            name: name,
            subtitle: AppLocalization.format("%lld%% complete", Int((progress * 100).rounded())),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            coordinateSource: routeCoordinateSource
        )
    }
}
