import CoreLocation
import Foundation
import MapKit
import Observation

@MainActor
@Observable
final class WalkingRoutePlanner {
    /// Maximum total stops in a multi-stop route (up to 9 intermediate stops + 1 final destination).
    static let maxRouteStops = 10

    var selectedMode: RouteMovementMode = .walking
    private(set) var plannedRoute: PlannedRoute?
    private(set) var destination: LocationTarget?
    private(set) var intermediateStops: [LocationTarget] = []
    private(set) var importedGPXRecordedSpeedMetresPerSecond: Double?
    private(set) var routeStartLabel = AppLocalization.string("Current Location")
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    // MARK: - Manual & Freehand Drawing State

    private(set) var isDrawingManualRoute = false
    var manualDrawingMode: ManualDrawingMode = .points
    private(set) var manualWaypoints: [CLLocationCoordinate2D] = []
    private(set) var freehandBuilder = FreehandRouteBuilder()
    private(set) var fixedDestination: LocationTarget?
    private(set) var manualStartAnchor: LocationTarget?

    @ObservationIgnored
    private var directions: MKDirections?
    @ObservationIgnored
    private var previewGeneration: UInt64 = 0

    // MARK: - Computed Manual Drawing Helpers

    var manualPreviewCoordinates: [CLLocationCoordinate2D] {
        switch manualDrawingMode {
        case .points:
            var coords: [CLLocationCoordinate2D] = []
            if let anchor = manualStartAnchor {
                coords.append(anchor.coordinate)
            }
            coords.append(contentsOf: manualWaypoints)
            if let fixedDestination {
                appendIfDistinct(fixedDestination.coordinate, to: &coords)
            }
            return coords

        case .freehand:
            var coords = freehandBuilder.allCoordinates
            if let fixedDestination, !coords.isEmpty {
                appendIfDistinct(fixedDestination.coordinate, to: &coords)
            }
            return coords
        }
    }

    var manualPointCount: Int {
        manualPreviewCoordinates.count
    }

    var manualStrokeCount: Int {
        freehandBuilder.strokeCount
    }

    var manualTotalDistanceMetres: CLLocationDistance {
        let coords = manualPreviewCoordinates
        guard coords.count >= 2 else { return 0 }
        var total: CLLocationDistance = 0
        for index in 1..<coords.count {
            total += GeodesicMath.distance(from: coords[index - 1], to: coords[index])
        }
        return total
    }

    var canUndoManual: Bool {
        switch manualDrawingMode {
        case .points:
            !manualWaypoints.isEmpty
        case .freehand:
            freehandBuilder.canUndo
        }
    }

    var canClearManual: Bool {
        switch manualDrawingMode {
        case .points:
            !manualWaypoints.isEmpty
        case .freehand:
            !freehandBuilder.strokes.isEmpty
        }
    }

    var canFinalizeManualRoute: Bool {
        let coords = manualPreviewCoordinates
        guard coords.count >= 2 else { return false }
        return manualTotalDistanceMetres > 0.5
    }

    // MARK: - Multi-Stop Waypoint Queue (up to 10 total stops)

    var maxIntermediateStops: Int {
        Self.maxRouteStops - 1
    }

    func canAddIntermediateStop(_ target: LocationTarget) -> Bool {
        guard intermediateStops.count < maxIntermediateStops else { return false }
        return intermediateStops.last?.id != target.id
    }

    func addIntermediateStop(_ target: LocationTarget) {
        guard canAddIntermediateStop(target) else { return }
        intermediateStops.append(target)
        errorMessage = nil
    }

    func removeIntermediateStop(at index: Int) {
        guard intermediateStops.indices.contains(index) else { return }
        intermediateStops.remove(at: index)
        errorMessage = nil
    }

    func clearIntermediateStops() {
        intermediateStops.removeAll()
        errorMessage = nil
    }

    func clearPlannedPreviewPreservingStops() {
        previewGeneration &+= 1
        directions?.cancel()
        directions = nil
        plannedRoute = nil
        destination = nil
        importedGPXRecordedSpeedMetresPerSecond = nil
        isLoading = false
        errorMessage = nil
    }

    // MARK: - Apple Maps Route Preview (Single or Multi-Stop)

    func preview(
        to target: LocationTarget,
        from source: LocationTarget? = nil,
        mode: RouteMovementMode? = nil,
        isOffline: Bool = false
    ) async -> PlannedRoute? {
        let resolvedMode = mode ?? selectedMode
        selectedMode = resolvedMode

        previewGeneration &+= 1
        let generation = previewGeneration
        directions?.cancel()
        directions = nil
        cancelManualRoute()
        plannedRoute = nil
        destination = target
        importedGPXRecordedSpeedMetresPerSecond = nil
        errorMessage = nil

        if isOffline {
            errorMessage = AppLocalization.string(
                "Offline mode: automatic road routing needs internet. Use Draw Manual Route, Import GPX, or Joystick to move offline."
            )
            return nil
        }

        let effectiveStops = Array(
            intermediateStops
                .filter { $0.id != target.id }
                .prefix(maxIntermediateStops)
        )
        let allWaypoints = effectiveStops + [target]

        isLoading = true
        if let source {
            routeStartLabel = source.name.isEmpty ? AppLocalization.string("Simulated Location") : source.name
        } else {
            routeStartLabel = AppLocalization.string("Current Location")
        }

        defer {
            if previewGeneration == generation {
                directions = nil
                isLoading = false
            }
        }

        do {
            var calculatedLegs: [MKRoute] = []
            calculatedLegs.reserveCapacity(allWaypoints.count)

            for (legIndex, legDestination) in allWaypoints.enumerated() {
                guard previewGeneration == generation, !Task.isCancelled else { return nil }

                let request = MKDirections.Request()
                if legIndex == 0 {
                    if let source {
                        request.source = MKMapItem(
                            location: CLLocation(latitude: source.latitude, longitude: source.longitude),
                            address: nil
                        )
                    } else {
                        request.source = .forCurrentLocation()
                    }
                } else {
                    let prevStop = allWaypoints[legIndex - 1]
                    request.source = MKMapItem(
                        location: CLLocation(latitude: prevStop.latitude, longitude: prevStop.longitude),
                        address: nil
                    )
                }

                request.destination = MKMapItem(
                    location: CLLocation(latitude: legDestination.latitude, longitude: legDestination.longitude),
                    address: nil
                )
                request.transportType = resolvedMode.transportType
                request.requestsAlternateRoutes = false

                let calculation = MKDirections(request: request)
                directions = calculation
                let response = try await calculation.calculate()
                guard previewGeneration == generation, !Task.isCancelled else { return nil }
                guard let preferredLeg = response.routes.first else {
                    setNoRouteFoundError(for: resolvedMode)
                    return nil
                }
                calculatedLegs.append(preferredLeg)
            }

            guard let built = PlannedRoute.fromMKRouteLegs(
                calculatedLegs,
                intermediateStops: effectiveStops.map(\.coordinate),
                destinationName: target.name
            ) else {
                setNoRouteFoundError(for: resolvedMode)
                return nil
            }

            plannedRoute = built
            return built
        } catch is CancellationError {
            return nil
        } catch {
            guard previewGeneration == generation else { return nil }
            switch resolvedMode {
            case .walking:
                errorMessage = AppLocalization.string("Walking directions are unavailable here. Check Location access and internet connection, or draw a manual route.")
            case .cycling:
                errorMessage = AppLocalization.string("Cycling directions are unavailable here. Check Location access and internet connection, or draw a manual route.")
            case .driving:
                errorMessage = AppLocalization.string("Driving directions are unavailable here. Check Location access and internet connection, or draw a manual route.")
            }
            return nil
        }
    }

    private func setNoRouteFoundError(for mode: RouteMovementMode) {
        switch mode {
        case .walking:
            errorMessage = AppLocalization.string("No walking route was found for this destination.")
        case .cycling:
            errorMessage = AppLocalization.string("No cycling route was found for this destination.")
        case .driving:
            errorMessage = AppLocalization.string("No driving route was found for this destination.")
        }
    }

    // MARK: - Manual & Freehand Route Construction (0.9.3 / 0.9.4)

    func beginManualRoute(
        fixedDestination: LocationTarget? = nil,
        activeSimulatedSource: LocationTarget? = nil,
        mode: RouteMovementMode? = nil
    ) {
        if let mode {
            selectedMode = mode
        }
        directions?.cancel()
        directions = nil
        isLoading = false
        plannedRoute = nil
        errorMessage = nil

        self.fixedDestination = fixedDestination
        if let activeSimulatedSource,
           let fixedDestination,
           activeSimulatedSource.id != fixedDestination.id
        {
            self.manualStartAnchor = activeSimulatedSource
        } else {
            self.manualStartAnchor = nil
        }

        manualWaypoints = []
        freehandBuilder.clear()
        manualDrawingMode = .points
        isDrawingManualRoute = true
    }

    func addManualPoint(_ coordinate: CLLocationCoordinate2D) {
        guard isDrawingManualRoute,
              manualDrawingMode == .points,
              GeodesicMath.isValidCoordinate(coordinate)
        else { return }

        if let last = manualWaypoints.last,
           GeodesicMath.distance(from: last, to: coordinate) < 0.5
        {
            return
        }
        manualWaypoints.append(coordinate)
        errorMessage = nil
    }

    func beginFreehandStroke(at coordinate: CLLocationCoordinate2D) {
        guard isDrawingManualRoute,
              manualDrawingMode == .freehand,
              GeodesicMath.isValidCoordinate(coordinate)
        else { return }
        freehandBuilder.beginStroke(at: coordinate)
        errorMessage = nil
    }

    func appendFreehandPoint(_ coordinate: CLLocationCoordinate2D) {
        guard isDrawingManualRoute,
              manualDrawingMode == .freehand,
              GeodesicMath.isValidCoordinate(coordinate)
        else { return }
        freehandBuilder.appendPoint(coordinate, minimumSpacingMetres: 2.0)
    }

    func finishFreehandStroke() {
        guard isDrawingManualRoute else { return }
        freehandBuilder.finishStroke()
    }

    func cancelFreehandStroke() {
        guard isDrawingManualRoute else { return }
        if let last = freehandBuilder.strokes.last, last.count < 2 {
            _ = freehandBuilder.undoLastStroke()
        } else {
            freehandBuilder.finishStroke()
        }
    }

    func undoManualStep() {
        guard isDrawingManualRoute else { return }
        switch manualDrawingMode {
        case .points:
            if !manualWaypoints.isEmpty {
                manualWaypoints.removeLast()
            }
        case .freehand:
            _ = freehandBuilder.undoLastStroke()
        }
    }

    func clearManualPoints() {
        guard isDrawingManualRoute else { return }
        switch manualDrawingMode {
        case .points:
            manualWaypoints.removeAll()
        case .freehand:
            freehandBuilder.clear()
        }
    }

    func cancelManualRoute() {
        isDrawingManualRoute = false
        manualWaypoints.removeAll()
        freehandBuilder.clear()
        fixedDestination = nil
        manualStartAnchor = nil
    }

    func finalizeManualRoute() -> (route: PlannedRoute, destination: LocationTarget)? {
        guard isDrawingManualRoute else { return nil }

        let builtRoute: PlannedRoute?
        let destinationName = fixedDestination?.name

        switch manualDrawingMode {
        case .points:
            let coords = manualPreviewCoordinates
            builtRoute = PlannedRoute.fromManualPoints(coords, destinationName: destinationName)

        case .freehand:
            var strokes = freehandBuilder.strokes
            if let fixedDestination, !strokes.isEmpty {
                var lastStroke = strokes[strokes.count - 1]
                if let lastPoint = lastStroke.last,
                   GeodesicMath.distance(from: lastPoint, to: fixedDestination.coordinate) >= 0.5
                {
                    lastStroke.append(fixedDestination.coordinate)
                    strokes[strokes.count - 1] = lastStroke
                }
            }
            builtRoute = PlannedRoute.fromFreehandStrokes(
                strokes,
                destinationName: destinationName
            )
        }

        guard let route = builtRoute, let endCoordinate = route.endCoordinate else {
            errorMessage = AppLocalization.string("Add at least two distinct points to create a route.")
            return nil
        }

        let resolvedDestination: LocationTarget
        if let fixedDestination {
            resolvedDestination = fixedDestination
        } else {
            resolvedDestination = LocationTarget(
                name: manualDrawingMode == .freehand
                    ? AppLocalization.string("Freehand Destination")
                    : AppLocalization.string("Manual Destination"),
                subtitle: BiDiIsolation.isolateCoordinate(
                    latitude: endCoordinate.latitude,
                    longitude: endCoordinate.longitude
                ),
                latitude: endCoordinate.latitude,
                longitude: endCoordinate.longitude,
                coordinateSource: .mapSelection
            )
        }

        let startLabel = manualStartAnchor?.name
            ?? (manualDrawingMode == .freehand
                ? AppLocalization.string("Freehand Start")
                : AppLocalization.string("Route Start"))

        cancelManualRoute()
        plannedRoute = route
        destination = resolvedDestination
        routeStartLabel = startLabel
        errorMessage = nil
        return (route, resolvedDestination)
    }

    // MARK: - GPX Import (0.9.5)

    func importGPX(from url: URL) -> (route: PlannedRoute, destination: LocationTarget)? {
        directions?.cancel()
        directions = nil
        cancelManualRoute()
        errorMessage = nil
        defer {
            if url.path.hasPrefix(FileManager.default.temporaryDirectory.path) {
                try? FileManager.default.removeItem(at: url)
            }
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            errorMessage = AppLocalization.string("Could not read the selected GPX file.")
            return nil
        }

        let parsed: GPXRouteData
        do {
            parsed = try GPXRouteCodec.parse(data: data)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }

        guard let route = PlannedRoute.fromGPX(parsed),
              let endCoordinate = route.endCoordinate
        else {
            errorMessage = GPXCodecError.insufficientPoints(parsed.coordinates.count).localizedDescription
            return nil
        }

        let routeTitle = parsed.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = (routeTitle?.isEmpty == false) ? routeTitle! : AppLocalization.string("GPX Destination")
        let resolvedDestination = LocationTarget(
            name: resolvedName,
            subtitle: BiDiIsolation.isolateCoordinate(
                latitude: endCoordinate.latitude,
                longitude: endCoordinate.longitude
            ),
            latitude: endCoordinate.latitude,
            longitude: endCoordinate.longitude,
            coordinateSource: .gpxImport
        )

        plannedRoute = route
        destination = resolvedDestination
        importedGPXRecordedSpeedMetresPerSecond = parsed.recordedAverageSpeedMetresPerSecond(
            totalDistanceMetres: route.totalDistance
        )
        routeStartLabel = AppLocalization.string("GPX Start")
        errorMessage = nil
        return (route, resolvedDestination)
    }

    // MARK: - Recovery & Lifecycle

    func loadRecoveredRoute(
        _ route: PlannedRoute,
        destination: LocationTarget,
        mode: RouteMovementMode,
        startLabel: String
    ) {
        previewGeneration &+= 1
        directions?.cancel()
        directions = nil
        cancelManualRoute()
        selectedMode = mode
        plannedRoute = route
        self.destination = destination
        importedGPXRecordedSpeedMetresPerSecond = nil
        routeStartLabel = startLabel
        isLoading = false
        errorMessage = nil
    }

    func clear() {
        previewGeneration &+= 1
        directions?.cancel()
        directions = nil
        cancelManualRoute()
        plannedRoute = nil
        destination = nil
        intermediateStops.removeAll()
        importedGPXRecordedSpeedMetresPerSecond = nil
        routeStartLabel = AppLocalization.string("Current Location")
        isLoading = false
        errorMessage = nil
    }

    func retargetExistingRoute(
        to target: LocationTarget,
        reversedRoute: PlannedRoute? = nil,
        startLabel: String? = nil
    ) {
        if let reversedRoute {
            plannedRoute = reversedRoute
        }
        guard plannedRoute != nil else { return }
        destination = target
        if let startLabel {
            routeStartLabel = startLabel
        }
        errorMessage = nil
    }

    private func appendIfDistinct(
        _ coordinate: CLLocationCoordinate2D,
        to array: inout [CLLocationCoordinate2D]
    ) {
        if let last = array.last,
           GeodesicMath.distance(from: last, to: coordinate) < 0.5
        {
            return
        }
        array.append(coordinate)
    }
}
