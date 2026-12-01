import CoreLocation
import Foundation
import Observation

/// Manages free manual joystick movement at 5 Hz (200 ms) using `JoystickKinematics`,
/// with frame-rate marker interpolation and seamless AppModel session updates (0.9.5 / 0.9.9).
@MainActor
@Observable
final class JoystickSessionController {
    private static let tickIntervalMilliseconds = 200

    private(set) var isActive = false
    private(set) var isSessionRunning = false
    private(set) var currentCoordinate: CLLocationCoordinate2D?
    private(set) var currentHeading: CLLocationDirection = 0
    private(set) var currentSpeedMetresPerSecond: Double = 0
    private(set) var errorMessage: String?

    var highSpeedUnlocked = false {
        didSet {
            let ceiling = RouteMovementMode.driving.maxSpeedMetresPerSecond(highSpeedUnlocked: highSpeedUnlocked)
            if maxSpeedMetresPerSecond > ceiling {
                maxSpeedMetresPerSecond = ceiling
            }
        }
    }

    var maxSpeedMetresPerSecond: Double = RouteMovementMode.walking.defaultSpeedMetresPerSecond {
        didSet {
            let ceiling = RouteMovementMode.driving.maxSpeedMetresPerSecond(highSpeedUnlocked: highSpeedUnlocked)
            let clamped = min(
                max(maxSpeedMetresPerSecond.isFinite ? maxSpeedMetresPerSecond : RouteMovementMode.walking.defaultSpeedMetresPerSecond,
                    RouteMovementMode.walking.minSpeedMetresPerSecond),
                ceiling
            )
            if clamped != maxSpeedMetresPerSecond {
                maxSpeedMetresPerSecond = clamped
                return
            }
            refreshInstantaneousSpeed()
        }
    }

    @ObservationIgnored
    private var input: JoystickInput = .zero
    @ObservationIgnored
    private var coordinateSource: CoordinateSource = .mapSelection
    @ObservationIgnored
    private var initialTarget: LocationTarget?
    @ObservationIgnored
    private var hasMovedSinceOpen = false
    @ObservationIgnored
    private var tickTask: Task<Void, Never>?
    @ObservationIgnored
    private var interpolationFromCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored
    private var interpolationToCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored
    private var interpolationStartDate: Date = .now
    @ObservationIgnored
    private var interpolationDuration: TimeInterval = RouteMotionEngine.deviceUpdateInterval

    var isMoving: Bool {
        isActive && isSessionRunning && currentSpeedMetresPerSecond > 0.05
    }

    func open(
        startingAt target: LocationTarget,
        maxSpeed: Double,
        highSpeedUnlocked: Bool = false,
        using appModel: AppModel
    ) async {
        tickTask?.cancel()
        tickTask = nil

        isActive = true
        errorMessage = nil
        input = .zero
        self.highSpeedUnlocked = highSpeedUnlocked
        maxSpeedMetresPerSecond = maxSpeed
        currentSpeedMetresPerSecond = 0
        coordinateSource = target.coordinateSource
        initialTarget = target
        hasMovedSinceOpen = false
        currentCoordinate = target.coordinate
        interpolationFromCoordinate = target.coordinate
        interpolationToCoordinate = target.coordinate
        interpolationStartDate = .now

        guard case .paired = appModel.pairingStatus else {
            isSessionRunning = false
            return
        }

        await appModel.startJoystickSession(at: target)

        if case .active = appModel.deviceSession.phase {
            isSessionRunning = true
            startTickLoop(using: appModel)
        } else {
            isSessionRunning = false
        }
    }

    func updateVector(dx: Double, dy: Double) {
        input = JoystickInput(dx: dx, dy: dy).clampedToUnitCircle
        refreshInstantaneousSpeed()
    }

    func interpolatedCoordinate(at date: Date) -> CLLocationCoordinate2D? {
        guard let currentCoordinate else { return nil }
        guard isMoving,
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

    func handleDeviceSessionPhase(
        _ phase: DeviceSessionPhase,
        appModel: AppModel
    ) {
        guard isActive else { return }

        switch phase {
        case .active:
            errorMessage = nil
            isSessionRunning = true
            if tickTask == nil {
                startTickLoop(using: appModel)
            }

        case .stopping:
            tickTask?.cancel()
            tickTask = nil
            isSessionRunning = false
            currentSpeedMetresPerSecond = 0

        case .idle:
            tickTask?.cancel()
            tickTask = nil
            isSessionRunning = false
            currentSpeedMetresPerSecond = 0

        case .failed(let message):
            tickTask?.cancel()
            tickTask = nil
            isSessionRunning = false
            currentSpeedMetresPerSecond = 0
            errorMessage = TunnelMessageLocalizer.localize(message)

        case .startingTunnel, .discovering, .verifyingTunnel, .connecting:
            break
        }
    }

    func close() -> LocationTarget? {
        tickTask?.cancel()
        tickTask = nil
        input = .zero
        currentSpeedMetresPerSecond = 0
        isActive = false
        isSessionRunning = false
        errorMessage = nil

        guard let coordinate = currentCoordinate else { return nil }
        if !hasMovedSinceOpen, let initialTarget {
            return initialTarget
        }
        return LocationTarget(
            name: AppLocalization.string("Joystick Location"),
            subtitle: BiDiIsolation.isolateCoordinate(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            ),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            coordinateSource: coordinateSource
        )
    }

    func stopAndRestore(using appModel: AppModel) {
        tickTask?.cancel()
        tickTask = nil
        input = .zero
        currentSpeedMetresPerSecond = 0
        isActive = false
        isSessionRunning = false
        currentCoordinate = nil
        interpolationFromCoordinate = nil
        interpolationToCoordinate = nil
        errorMessage = nil
        appModel.stopLocationSession()
    }

    func clearError() {
        errorMessage = nil
    }

    func reset() {
        tickTask?.cancel()
        tickTask = nil
        input = .zero
        currentSpeedMetresPerSecond = 0
        isActive = false
        isSessionRunning = false
        currentCoordinate = nil
        interpolationFromCoordinate = nil
        interpolationToCoordinate = nil
        errorMessage = nil
    }

    // MARK: - Private 5 Hz Movement Loop

    private func refreshInstantaneousSpeed() {
        guard isActive else {
            currentSpeedMetresPerSecond = 0
            return
        }
        let velocity = JoystickKinematics.velocity(
            for: input,
            maxSpeedMetresPerSecond: maxSpeedMetresPerSecond
        )
        currentSpeedMetresPerSecond = velocity.speedMetresPerSecond
        if let bearing = velocity.bearingDegrees {
            currentHeading = bearing
        }
    }

    private func startTickLoop(using appModel: AppModel) {
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self, weak appModel] in
            var lastTick = Date.now

            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Self.tickIntervalMilliseconds))
                guard !Task.isCancelled, let self, let appModel, self.isActive else { return }

                let now = Date.now
                let elapsed = min(max(now.timeIntervalSince(lastTick), 0.01), 2.0)
                lastTick = now

                guard let current = self.currentCoordinate else { continue }

                if appModel.deviceSession.isRecoveringConnection {
                    self.interpolationFromCoordinate = current
                    self.interpolationToCoordinate = current
                    continue
                }

                let step = JoystickKinematics.advance(
                    from: current,
                    input: self.input,
                    maxSpeedMetresPerSecond: self.maxSpeedMetresPerSecond,
                    dt: elapsed
                )
                self.currentSpeedMetresPerSecond = step.velocity.speedMetresPerSecond
                if let bearing = step.velocity.bearingDegrees {
                    self.currentHeading = bearing
                }

                guard step.distanceMovedMetres > 0 else {
                    self.interpolationFromCoordinate = current
                    self.interpolationToCoordinate = current
                    continue
                }

                self.interpolationFromCoordinate = current
                self.interpolationToCoordinate = step.coordinate
                self.interpolationStartDate = now
                self.interpolationDuration = RouteMotionEngine.deviceUpdateInterval
                self.currentCoordinate = step.coordinate
                self.hasMovedSinceOpen = true

                let updatedTarget = LocationTarget(
                    name: AppLocalization.string("Joystick Location"),
                    subtitle: BiDiIsolation.isolateCoordinate(
                        latitude: step.coordinate.latitude,
                        longitude: step.coordinate.longitude
                    ),
                    latitude: step.coordinate.latitude,
                    longitude: step.coordinate.longitude,
                    coordinateSource: self.coordinateSource
                )

                let result = appModel.updateSimulatedLocation(updatedTarget, recordHistory: false)
                switch result {
                case .updated:
                    break
                case .unavailable:
                    if appModel.deviceSession.isRecoveringConnection {
                        continue
                    }
                    self.isSessionRunning = false
                    self.currentSpeedMetresPerSecond = 0
                    self.errorMessage = AppLocalization.string("The active location session ended.")
                    return
                case .failed:
                    self.isSessionRunning = false
                    self.currentSpeedMetresPerSecond = 0
                    self.errorMessage = AppLocalization.string("Roam Control could not update the joystick location.")
                    return
                }
            }
        }
    }
}
