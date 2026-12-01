import CoreLocation
import Foundation
import MapKit

/// Shared spherical geodesic utilities for route distances, headings,
/// interpolation, simplification, and joystick kinematics.
enum GeodesicMath: Sendable {
    /// Mean Earth radius in metres (IUGG WGS-84 mean radius).
    static let earthRadiusMetres = 6_371_008.8

    static func isValidCoordinate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude.isFinite
            && coordinate.longitude.isFinite
            && (-90.0...90.0).contains(coordinate.latitude)
            && (-180.0...180.0).contains(coordinate.longitude)
    }

    /// Great-circle Haversine distance in metres between two coordinates.
    static func distance(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        let lat1 = start.latitude * .pi / 180.0
        let lat2 = end.latitude * .pi / 180.0
        let dLat = (end.latitude - start.latitude) * .pi / 180.0
        let dLon = shortestLongitudeDelta(from: start.longitude, to: end.longitude) * .pi / 180.0

        let sinHalfLat = sin(dLat / 2.0)
        let sinHalfLon = sin(dLon / 2.0)
        let a = sinHalfLat * sinHalfLat + cos(lat1) * cos(lat2) * sinHalfLon * sinHalfLon
        let clampedA = min(max(a, 0.0), 1.0)
        let c = 2.0 * atan2(sqrt(clampedA), sqrt(max(0.0, 1.0 - clampedA)))
        return earthRadiusMetres * c
    }

    /// Initial compass bearing in degrees `[0, 360)` from `start` toward `end`
    /// (`0` = North, `90` = East, `180` = South, `270` = West).
    static func bearing(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> CLLocationDirection {
        let lat1 = start.latitude * .pi / 180.0
        let lat2 = end.latitude * .pi / 180.0
        let dLon = shortestLongitudeDelta(from: start.longitude, to: end.longitude) * .pi / 180.0

        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)

        if abs(x) < 1e-15 && abs(y) < 1e-15 {
            return 0
        }

        let radians = atan2(y, x)
        var degrees = radians * 180.0 / .pi
        if degrees < 0 {
            degrees += 360.0
        }
        return degrees.truncatingRemainder(dividingBy: 360.0)
    }

    /// Advances `start` along a great-circle path by `distanceMetres` on compass `bearingDegrees`.
    static func destination(
        from start: CLLocationCoordinate2D,
        bearingDegrees: CLLocationDirection,
        distanceMetres: CLLocationDistance
    ) -> CLLocationCoordinate2D {
        guard distanceMetres.isFinite, distanceMetres > 0, isValidCoordinate(start) else {
            return start
        }

        let angularDistance = distanceMetres / earthRadiusMetres
        let bearingRad = bearingDegrees * .pi / 180.0
        let lat1 = start.latitude * .pi / 180.0
        let lon1 = start.longitude * .pi / 180.0

        let sinLat1 = sin(lat1)
        let cosLat1 = cos(lat1)
        let sinAngular = sin(angularDistance)
        let cosAngular = cos(angularDistance)

        let sinLat2 = min(max(sinLat1 * cosAngular + cosLat1 * sinAngular * cos(bearingRad), -1.0), 1.0)
        let lat2 = asin(sinLat2)
        let lon2 = lon1 + atan2(
            sin(bearingRad) * sinAngular * cosLat1,
            cosAngular - sinLat1 * sinLat2
        )

        let destLat = min(max(lat2 * 180.0 / .pi, -90.0), 90.0)
        let destLon = normalizeLongitude(lon2 * 180.0 / .pi)
        return CLLocationCoordinate2D(latitude: destLat, longitude: destLon)
    }

    /// Minimal absolute deflection angle in degrees `[0, 180]` between two compass bearings.
    static func turnAngleDegrees(
        incomingBearing: CLLocationDirection,
        outgoingBearing: CLLocationDirection
    ) -> Double {
        let rawDelta = abs(outgoingBearing - incomingBearing).truncatingRemainder(dividingBy: 360.0)
        return rawDelta > 180.0 ? 360.0 - rawDelta : rawDelta
    }

    /// Antimeridian-safe linear coordinate interpolation for `fraction` clamped to `0...1`.
    static func interpolate(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        fraction: Double
    ) -> CLLocationCoordinate2D {
        let t = fraction.isFinite ? min(max(fraction, 0.0), 1.0) : 0.0
        if t <= 0.0 { return start }
        if t >= 1.0 { return end }

        let lat = start.latitude + (end.latitude - start.latitude) * t
        let dLon = shortestLongitudeDelta(from: start.longitude, to: end.longitude)
        let lon = normalizeLongitude(start.longitude + dLon * t)
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Shortest perpendicular distance in metres from `point` to segment `lineStart -> lineEnd`
    /// using an equirectangular local tangent plane centered at the segment.
    static func perpendicularDistanceMetres(
        point: CLLocationCoordinate2D,
        lineStart: CLLocationCoordinate2D,
        lineEnd: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        let refLatRad = ((lineStart.latitude + lineEnd.latitude) * 0.5) * .pi / 180.0
        let cosRefLat = cos(refLatRad)
        let metresPerDegreeLat = earthRadiusMetres * .pi / 180.0
        let metresPerDegreeLon = metresPerDegreeLat * cosRefLat

        let ax = 0.0
        let ay = 0.0
        let bx = shortestLongitudeDelta(from: lineStart.longitude, to: lineEnd.longitude) * metresPerDegreeLon
        let by = (lineEnd.latitude - lineStart.latitude) * metresPerDegreeLat
        let px = shortestLongitudeDelta(from: lineStart.longitude, to: point.longitude) * metresPerDegreeLon
        let py = (point.latitude - lineStart.latitude) * metresPerDegreeLat

        let abx = bx - ax
        let aby = by - ay
        let abLenSq = abx * abx + aby * aby
        guard abLenSq > 1e-12 else {
            return hypot(px - ax, py - ay)
        }

        let t = min(max(((px - ax) * abx + (py - ay) * aby) / abLenSq, 0.0), 1.0)
        let projX = ax + t * abx
        let projY = ay + t * aby
        return hypot(px - projX, py - projY)
    }

    static func shortestLongitudeDelta(from start: Double, to end: Double) -> Double {
        var delta = (end - start).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 {
            delta -= 360.0
        } else if delta < -180.0 {
            delta += 360.0
        }
        return delta
    }

    static func normalizeLongitude(_ longitude: Double) -> Double {
        var normalized = longitude.truncatingRemainder(dividingBy: 360.0)
        if normalized > 180.0 {
            normalized -= 360.0
        } else if normalized < -180.0 {
            normalized += 360.0
        }
        return normalized
    }
}

/// Origin of a planned route (0.9.3–0.9.5).
enum RouteOrigin: String, Codable, Equatable, Sendable {
    case appleMaps
    case manualPoints
    case freehand
    case gpx
}

/// A turn, bend, or intersection along a planned route used by driving and
/// cycling motion models to brake proactively and optionally pause briefly.
struct RouteManeuver: Equatable, Sendable {
    let distanceAlongRoute: CLLocationDistance
    let turnAngleDegrees: Double
    let shouldPauseBriefly: Bool
    let instruction: String?

    init(
        distanceAlongRoute: CLLocationDistance,
        turnAngleDegrees: Double,
        shouldPauseBriefly: Bool,
        instruction: String? = nil
    ) {
        self.distanceAlongRoute = max(0, distanceAlongRoute)
        self.turnAngleDegrees = min(max(abs(turnAngleDegrees), 0), 180)
        self.shouldPauseBriefly = shouldPauseBriefly
        self.instruction = instruction
    }
}

/// Unified, immutable representation of any simulatable route (Apple Maps,
/// manual waypoints, freehand drawing, or imported GPX track).
struct PlannedRoute: Equatable, Sendable {
    static let defaultSlowdownTurnAngleDegrees = 35.0
    static let defaultPauseTurnAngleDegrees = 75.0
    static let defaultFreehandSimplificationToleranceMetres: CLLocationDistance = 4.0

    let coordinates: [CLLocationCoordinate2D]
    let cumulativeDistances: [CLLocationDistance]
    let totalDistance: CLLocationDistance
    let origin: RouteOrigin
    let destinationName: String?
    let maneuvers: [RouteManeuver]
    let intermediateStopCoordinates: [CLLocationCoordinate2D]

    var startCoordinate: CLLocationCoordinate2D? {
        coordinates.first
    }

    var endCoordinate: CLLocationCoordinate2D? {
        coordinates.last
    }

    var isValid: Bool {
        coordinates.count >= 2 && totalDistance > 0
    }

    init?(
        coordinates: [CLLocationCoordinate2D],
        origin: RouteOrigin,
        destinationName: String? = nil,
        maneuvers: [RouteManeuver]? = nil,
        intermediateStopCoordinates: [CLLocationCoordinate2D] = []
    ) {
        let cleaned = Self.cleanCoordinates(coordinates)
        guard cleaned.count >= 2 else { return nil }

        let cumulative = Self.computeCumulativeDistances(for: cleaned)
        guard let total = cumulative.last, total > 0 else { return nil }

        self.coordinates = cleaned
        self.cumulativeDistances = cumulative
        self.totalDistance = total
        self.origin = origin
        self.destinationName = destinationName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
            ? nil
            : destinationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.intermediateStopCoordinates = intermediateStopCoordinates.filter(GeodesicMath.isValidCoordinate)

        if let providedManeuvers = maneuvers {
            self.maneuvers = providedManeuvers
                .filter { $0.distanceAlongRoute > 0 && $0.distanceAlongRoute < total }
                .sorted { $0.distanceAlongRoute < $1.distanceAlongRoute }
        } else {
            self.maneuvers = Self.detectBends(
                coordinates: cleaned,
                cumulativeDistances: cumulative
            )
        }
    }

    static func == (lhs: PlannedRoute, rhs: PlannedRoute) -> Bool {
        guard lhs.origin == rhs.origin,
              lhs.destinationName == rhs.destinationName,
              lhs.totalDistance == rhs.totalDistance,
              lhs.maneuvers == rhs.maneuvers,
              lhs.cumulativeDistances == rhs.cumulativeDistances,
              lhs.coordinates.count == rhs.coordinates.count,
              lhs.intermediateStopCoordinates.count == rhs.intermediateStopCoordinates.count
        else {
            return false
        }
        for (a, b) in zip(lhs.coordinates, rhs.coordinates) {
            if a.latitude != b.latitude || a.longitude != b.longitude {
                return false
            }
        }
        for (a, b) in zip(lhs.intermediateStopCoordinates, rhs.intermediateStopCoordinates) {
            if a.latitude != b.latitude || a.longitude != b.longitude {
                return false
            }
        }
        return true
    }

    // MARK: - Constructors

    /// Builds a `PlannedRoute` from a MapKit `MKRoute`, extracting both polyline
    /// geometry and turn/intersection maneuvers from `route.steps` merged with
    /// geometric bend detection.
    static func fromMKRoute(
        _ route: MKRoute,
        destinationName: String? = nil
    ) -> PlannedRoute? {
        let polyline = route.polyline
        let count = polyline.pointCount
        guard count >= 2 else { return nil }

        let rawPoints = polyline.points()
        var coords: [CLLocationCoordinate2D] = []
        coords.reserveCapacity(count)
        for index in 0..<count {
            coords.append(rawPoints[index].coordinate)
        }

        let cleaned = cleanCoordinates(coords)
        guard cleaned.count >= 2 else { return nil }
        let cumulative = computeCumulativeDistances(for: cleaned)
        guard let total = cumulative.last, total > 0 else { return nil }

        var stepManeuvers: [RouteManeuver] = []
        for (index, step) in route.steps.enumerated() {
            // Skip origin step and empty steps.
            guard index > 0, step.polyline.pointCount > 0 else { continue }
            let stepStart = step.polyline.points()[0].coordinate
            let projectedDistance = projectDistanceAlongPolyline(
                point: stepStart,
                coordinates: cleaned,
                cumulativeDistances: cumulative
            )
            guard projectedDistance > 1.0, projectedDistance < total - 1.0 else { continue }

            let measuredAngle = localTurnAngle(
                at: projectedDistance,
                coordinates: cleaned,
                cumulativeDistances: cumulative,
                lookaheadMetres: 15.0
            )
            let instructionText = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = instructionText.lowercased()
            let mentionsTurn = lowered.contains("turn")
                || lowered.contains("u-turn")
                || lowered.contains("roundabout")
                || lowered.contains("exit")
                || lowered.contains("merge")
                || lowered.contains("left")
                || lowered.contains("right")
            let mentionsSharpStop = lowered.contains("u-turn")
                || lowered.contains("stop")
                || lowered.contains("turn left")
                || lowered.contains("turn right")

            let effectiveAngle: Double
            if measuredAngle >= defaultSlowdownTurnAngleDegrees {
                effectiveAngle = measuredAngle
            } else if mentionsTurn {
                effectiveAngle = max(measuredAngle, 45.0)
            } else {
                continue
            }

            let shouldPause = effectiveAngle >= defaultPauseTurnAngleDegrees
                || (mentionsSharpStop && effectiveAngle >= 60.0)

            stepManeuvers.append(
                RouteManeuver(
                    distanceAlongRoute: projectedDistance,
                    turnAngleDegrees: effectiveAngle,
                    shouldPauseBriefly: shouldPause,
                    instruction: instructionText.isEmpty ? nil : instructionText
                )
            )
        }

        let geometricBends = detectBends(
            coordinates: cleaned,
            cumulativeDistances: cumulative
        )
        let merged = mergeManeuvers(stepManeuvers + geometricBends, mergeWithinMetres: 20.0)

        let resolvedName = destinationName ?? (route.name.isEmpty ? nil : route.name)
        return PlannedRoute(
            coordinates: cleaned,
            origin: .appleMaps,
            destinationName: resolvedName,
            maneuvers: merged
        )
    }

    /// Concatenates one or more sequential route legs into a single multi-stop `PlannedRoute`,
    /// preserving per-leg maneuvers and inserting brief pause maneuvers at intermediate stops.
    static func concatenatingLegs(
        _ legs: [PlannedRoute],
        intermediateStops: [CLLocationCoordinate2D] = [],
        pauseAtIntermediateStops: Bool = true,
        destinationName: String? = nil
    ) -> PlannedRoute? {
        guard let firstLeg = legs.first else { return nil }
        if legs.count == 1 && intermediateStops.isEmpty {
            return PlannedRoute(
                coordinates: firstLeg.coordinates,
                origin: firstLeg.origin,
                destinationName: destinationName ?? firstLeg.destinationName,
                maneuvers: firstLeg.maneuvers,
                intermediateStopCoordinates: []
            )
        }

        var combinedCoordinates: [CLLocationCoordinate2D] = []
        var combinedManeuvers: [RouteManeuver] = []
        var runningOffset: CLLocationDistance = 0

        for (legIndex, leg) in legs.enumerated() {
            guard !leg.coordinates.isEmpty else { continue }
            if let previousEnd = combinedCoordinates.last,
               let nextStart = leg.coordinates.first
            {
                let gap = GeodesicMath.distance(from: previousEnd, to: nextStart)
                if gap >= 1e-3 {
                    runningOffset += gap
                    combinedCoordinates.append(contentsOf: leg.coordinates)
                } else {
                    combinedCoordinates.append(contentsOf: leg.coordinates.dropFirst())
                }
            } else {
                combinedCoordinates.append(contentsOf: leg.coordinates)
            }

            for maneuver in leg.maneuvers {
                combinedManeuvers.append(
                    RouteManeuver(
                        distanceAlongRoute: runningOffset + maneuver.distanceAlongRoute,
                        turnAngleDegrees: maneuver.turnAngleDegrees,
                        shouldPauseBriefly: maneuver.shouldPauseBriefly,
                        instruction: maneuver.instruction
                    )
                )
            }

            runningOffset += leg.totalDistance
            if pauseAtIntermediateStops && legIndex < legs.count - 1 && runningOffset > 5.0 {
                combinedManeuvers.append(
                    RouteManeuver(
                        distanceAlongRoute: runningOffset,
                        turnAngleDegrees: 90.0,
                        shouldPauseBriefly: true,
                        instruction: nil
                    )
                )
            }
        }

        let merged = mergeManeuvers(combinedManeuvers, mergeWithinMetres: 15.0)
        return PlannedRoute(
            coordinates: combinedCoordinates,
            origin: firstLeg.origin,
            destinationName: destinationName ?? legs.last?.destinationName,
            maneuvers: merged,
            intermediateStopCoordinates: intermediateStops
        )
    }

    /// Builds a multi-stop `PlannedRoute` from ordered MapKit `MKRoute` legs.
    static func fromMKRouteLegs(
        _ routes: [MKRoute],
        intermediateStops: [CLLocationCoordinate2D] = [],
        destinationName: String? = nil
    ) -> PlannedRoute? {
        guard !routes.isEmpty else { return nil }
        var legs: [PlannedRoute] = []
        legs.reserveCapacity(routes.count)
        for route in routes {
            guard let leg = fromMKRoute(route) else { return nil }
            legs.append(leg)
        }
        return concatenatingLegs(
            legs,
            intermediateStops: intermediateStops,
            pauseAtIntermediateStops: true,
            destinationName: destinationName
        )
    }

    /// Builds a `PlannedRoute` from user-placed manual waypoints with automatic bend detection.
    static func fromManualPoints(
        _ coordinates: [CLLocationCoordinate2D],
        destinationName: String? = nil
    ) -> PlannedRoute? {
        PlannedRoute(
            coordinates: coordinates,
            origin: .manualPoints,
            destinationName: destinationName,
            maneuvers: nil
        )
    }

    /// Builds a `PlannedRoute` from one or more freehand drawing strokes,
    /// applying Douglas-Peucker simplification and automatic bend detection.
    static func fromFreehandStrokes(
        _ strokes: [[CLLocationCoordinate2D]],
        destinationName: String? = nil,
        simplificationToleranceMetres: CLLocationDistance = defaultFreehandSimplificationToleranceMetres
    ) -> PlannedRoute? {
        let flattened = strokes.flatMap { $0 }
        let cleaned = cleanCoordinates(flattened)
        guard cleaned.count >= 2 else { return nil }

        let simplified = simplifyPolyline(
            cleaned,
            toleranceMetres: simplificationToleranceMetres
        )
        return PlannedRoute(
            coordinates: simplified,
            origin: .freehand,
            destinationName: destinationName,
            maneuvers: nil
        )
    }

    /// Builds a `PlannedRoute` from parsed GPX data with automatic bend detection.
    static func fromGPX(_ gpxData: GPXRouteData) -> PlannedRoute? {
        fromGPXCoordinates(gpxData.coordinates, name: gpxData.name)
    }

    /// Builds a `PlannedRoute` from validated GPX coordinates with automatic bend detection.
    static func fromGPXCoordinates(
        _ coordinates: [CLLocationCoordinate2D],
        name: String? = nil
    ) -> PlannedRoute? {
        PlannedRoute(
            coordinates: coordinates,
            origin: .gpx,
            destinationName: name,
            maneuvers: nil
        )
    }

    // MARK: - Queries & Reversal

    /// Returns the interpolated coordinate at `distance` metres along the route.
    func coordinate(at distance: CLLocationDistance) -> CLLocationCoordinate2D {
        guard let first = coordinates.first else {
            return CLLocationCoordinate2D(latitude: 0, longitude: 0)
        }
        guard coordinates.count > 1, totalDistance > 0 else { return first }
        if !distance.isFinite || distance <= 0 { return first }
        if distance >= totalDistance { return coordinates[coordinates.count - 1] }

        let upperIndex = upperBoundIndex(for: distance)
        let lowerIndex = max(upperIndex - 1, 0)
        let lowerDistance = cumulativeDistances[lowerIndex]
        let upperDistance = cumulativeDistances[upperIndex]
        let segmentLength = upperDistance - lowerDistance
        guard segmentLength > 0 else { return coordinates[upperIndex] }

        let fraction = (distance - lowerDistance) / segmentLength
        return GeodesicMath.interpolate(
            from: coordinates[lowerIndex],
            to: coordinates[upperIndex],
            fraction: fraction
        )
    }

    /// Returns the compass heading in degrees `[0, 360)` tangent to the route at `distance`.
    func heading(at distance: CLLocationDistance) -> CLLocationDirection {
        guard coordinates.count >= 2 else { return 0 }
        if !distance.isFinite || distance <= 0 {
            return GeodesicMath.bearing(from: coordinates[0], to: coordinates[1])
        }
        if distance >= totalDistance {
            return GeodesicMath.bearing(
                from: coordinates[coordinates.count - 2],
                to: coordinates[coordinates.count - 1]
            )
        }

        let upperIndex = upperBoundIndex(for: distance)
        let lowerIndex = max(upperIndex - 1, 0)
        return GeodesicMath.bearing(
            from: coordinates[lowerIndex],
            to: coordinates[upperIndex]
        )
    }

    /// Returns the route travelling in reverse (for Walk/Ride/Drive Route Back).
    func reversed(destinationName: String? = nil) -> PlannedRoute {
        let reversedCoordinates = Array(coordinates.reversed())
        let reversedManeuvers = maneuvers
            .map { maneuver in
                RouteManeuver(
                    distanceAlongRoute: max(0, totalDistance - maneuver.distanceAlongRoute),
                    turnAngleDegrees: maneuver.turnAngleDegrees,
                    shouldPauseBriefly: maneuver.shouldPauseBriefly,
                    instruction: nil
                )
            }
            .sorted { $0.distanceAlongRoute < $1.distanceAlongRoute }

        return PlannedRoute(
            coordinates: reversedCoordinates,
            origin: origin,
            destinationName: destinationName,
            maneuvers: reversedManeuvers,
            intermediateStopCoordinates: Array(intermediateStopCoordinates.reversed())
        ) ?? self
    }

    // MARK: - Bend Detection & Polyline Simplification

    /// Detects geometric bends along any polyline so driving and cycling motion
    /// models react to turns on manual, freehand, and GPX routes.
    ///
    /// - Turn angles `>= minimumTurnAngleDegrees` (default 35°) trigger proactive slowdown.
    /// - Sharp intersections `>= pauseTurnAngleDegrees` (default 75°) mark `shouldPauseBriefly = true`.
    static func detectBends(
        coordinates: [CLLocationCoordinate2D],
        cumulativeDistances: [CLLocationDistance]? = nil,
        minimumTurnAngleDegrees: Double = defaultSlowdownTurnAngleDegrees,
        pauseTurnAngleDegrees: Double = defaultPauseTurnAngleDegrees,
        lookaheadMetres: CLLocationDistance = 12.0,
        mergeWithinMetres: CLLocationDistance = 18.0
    ) -> [RouteManeuver] {
        guard coordinates.count >= 3 else { return [] }
        let cumulative = cumulativeDistances ?? computeCumulativeDistances(for: coordinates)
        guard cumulative.count == coordinates.count, let total = cumulative.last, total > 0 else {
            return []
        }

        var rawCandidates: [RouteManeuver] = []

        for index in 1..<(coordinates.count - 1) {
            let vertexDistance = cumulative[index]
            let turnAngle = vertexTurnAngle(
                at: index,
                coordinates: coordinates,
                cumulativeDistances: cumulative,
                lookaheadMetres: lookaheadMetres
            )

            if turnAngle >= minimumTurnAngleDegrees {
                rawCandidates.append(
                    RouteManeuver(
                        distanceAlongRoute: vertexDistance,
                        turnAngleDegrees: turnAngle,
                        shouldPauseBriefly: turnAngle >= pauseTurnAngleDegrees
                    )
                )
            }
        }

        return mergeManeuvers(rawCandidates, mergeWithinMetres: mergeWithinMetres)
    }

    /// Simplifies a polyline using the Douglas-Peucker algorithm with perpendicular
    /// distance measured in metres so freehand routes stay smooth without jitter.
    static func simplifyPolyline(
        _ coordinates: [CLLocationCoordinate2D],
        toleranceMetres: CLLocationDistance
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > 2, toleranceMetres.isFinite, toleranceMetres > 0 else {
            return coordinates
        }

        var keep = Array(repeating: false, count: coordinates.count)
        keep[0] = true
        keep[coordinates.count - 1] = true

        // Iterative stack avoids recursion depth limits on long freehand / GPX tracks.
        var ranges: [(Int, Int)] = [(0, coordinates.count - 1)]
        while let (startIndex, endIndex) = ranges.popLast() {
            guard endIndex - startIndex > 1 else { continue }

            var maxDistance: CLLocationDistance = -1
            var splitIndex = startIndex

            let lineStart = coordinates[startIndex]
            let lineEnd = coordinates[endIndex]

            for index in (startIndex + 1)..<endIndex {
                let distance = GeodesicMath.perpendicularDistanceMetres(
                    point: coordinates[index],
                    lineStart: lineStart,
                    lineEnd: lineEnd
                )
                if distance > maxDistance {
                    maxDistance = distance
                    splitIndex = index
                }
            }

            if maxDistance > toleranceMetres {
                keep[splitIndex] = true
                ranges.append((startIndex, splitIndex))
                ranges.append((splitIndex, endIndex))
            }
        }

        var simplified: [CLLocationCoordinate2D] = []
        simplified.reserveCapacity(coordinates.count)
        for index in 0..<coordinates.count where keep[index] {
            simplified.append(coordinates[index])
        }
        return simplified
    }

    // MARK: - Private Helpers

    private func upperBoundIndex(for distance: CLLocationDistance) -> Int {
        var low = 1
        var high = cumulativeDistances.count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if cumulativeDistances[mid] < distance {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private static func cleanCoordinates(
        _ coordinates: [CLLocationCoordinate2D]
    ) -> [CLLocationCoordinate2D] {
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(coordinates.count)
        for coordinate in coordinates where GeodesicMath.isValidCoordinate(coordinate) {
            if let last = result.last,
               GeodesicMath.distance(from: last, to: coordinate) < 1e-3
            {
                continue
            }
            result.append(coordinate)
        }
        return result
    }

    private static func computeCumulativeDistances(
        for coordinates: [CLLocationCoordinate2D]
    ) -> [CLLocationDistance] {
        guard !coordinates.isEmpty else { return [] }
        var values: [CLLocationDistance] = [0]
        values.reserveCapacity(coordinates.count)
        for index in 1..<coordinates.count {
            values.append(
                values[index - 1] + GeodesicMath.distance(from: coordinates[index - 1], to: coordinates[index])
            )
        }
        return values
    }

    private static func vertexTurnAngle(
        at index: Int,
        coordinates: [CLLocationCoordinate2D],
        cumulativeDistances: [CLLocationDistance],
        lookaheadMetres: CLLocationDistance
    ) -> Double {
        let prev = coordinates[index - 1]
        let vertex = coordinates[index]
        let next = coordinates[index + 1]

        // Immediate vertex deflection between the two incident segments.
        let directIncoming = GeodesicMath.bearing(from: prev, to: vertex)
        let directOutgoing = GeodesicMath.bearing(from: vertex, to: next)
        let directAngle = GeodesicMath.turnAngleDegrees(
            incomingBearing: directIncoming,
            outgoingBearing: directOutgoing
        )

        // Ignore virtually collinear interior points so straight segments never borrow nearby corners.
        guard directAngle >= 3.0 else {
            return directAngle
        }

        // Also compare tangent headings ±lookaheadMetres along the polyline so
        // multi-vertex curved corners (e.g. dense GPX/freehand 90° turns) report
        // their full aggregate turn angle rather than a single vertex's fraction.
        let vertexDist = cumulativeDistances[index]
        let total = cumulativeDistances[cumulativeDistances.count - 1]
        let beforeDist = max(0, vertexDist - lookaheadMetres)
        let afterDist = min(total, vertexDist + lookaheadMetres)

        let tangentIncoming = sampleHeading(
            at: beforeDist,
            coordinates: coordinates,
            cumulativeDistances: cumulativeDistances,
            preferIncoming: true
        )
        let tangentOutgoing = sampleHeading(
            at: afterDist,
            coordinates: coordinates,
            cumulativeDistances: cumulativeDistances,
            preferIncoming: false
        )
        let tangentAngle = GeodesicMath.turnAngleDegrees(
            incomingBearing: tangentIncoming,
            outgoingBearing: tangentOutgoing
        )

        return max(directAngle, tangentAngle)
    }

    private static func sampleHeading(
        at distance: CLLocationDistance,
        coordinates: [CLLocationCoordinate2D],
        cumulativeDistances: [CLLocationDistance],
        preferIncoming: Bool
    ) -> CLLocationDirection {
        guard coordinates.count >= 2, let total = cumulativeDistances.last else { return 0 }
        if distance <= 0 {
            return GeodesicMath.bearing(from: coordinates[0], to: coordinates[1])
        }
        if distance >= total {
            return GeodesicMath.bearing(
                from: coordinates[coordinates.count - 2],
                to: coordinates[coordinates.count - 1]
            )
        }

        var low = 1
        var high = cumulativeDistances.count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if preferIncoming {
                if cumulativeDistances[mid] < distance {
                    low = mid + 1
                } else {
                    high = mid
                }
            } else {
                if cumulativeDistances[mid] <= distance {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
        }
        let lowerIndex = max(low - 1, 0)
        return GeodesicMath.bearing(from: coordinates[lowerIndex], to: coordinates[low])
    }

    private static func localTurnAngle(
        at distance: CLLocationDistance,
        coordinates: [CLLocationCoordinate2D],
        cumulativeDistances: [CLLocationDistance],
        lookaheadMetres: CLLocationDistance
    ) -> Double {
        guard let total = cumulativeDistances.last, total > 0 else { return 0 }
        let beforeDist = max(0, distance - lookaheadMetres)
        let afterDist = min(total, distance + lookaheadMetres)
        let pBefore = sampleCoordinate(at: beforeDist, coordinates: coordinates, cumulativeDistances: cumulativeDistances)
        let pCenter = sampleCoordinate(at: distance, coordinates: coordinates, cumulativeDistances: cumulativeDistances)
        let pAfter = sampleCoordinate(at: afterDist, coordinates: coordinates, cumulativeDistances: cumulativeDistances)
        let incoming = GeodesicMath.bearing(from: pBefore, to: pCenter)
        let outgoing = GeodesicMath.bearing(from: pCenter, to: pAfter)
        return GeodesicMath.turnAngleDegrees(incomingBearing: incoming, outgoingBearing: outgoing)
    }

    private static func sampleCoordinate(
        at distance: CLLocationDistance,
        coordinates: [CLLocationCoordinate2D],
        cumulativeDistances: [CLLocationDistance]
    ) -> CLLocationCoordinate2D {
        guard let first = coordinates.first, let total = cumulativeDistances.last else {
            return CLLocationCoordinate2D(latitude: 0, longitude: 0)
        }
        if distance <= 0 { return first }
        if distance >= total { return coordinates[coordinates.count - 1] }

        var low = 1
        var high = cumulativeDistances.count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if cumulativeDistances[mid] < distance {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let lowerIndex = max(low - 1, 0)
        let segLen = cumulativeDistances[low] - cumulativeDistances[lowerIndex]
        guard segLen > 0 else { return coordinates[low] }
        let fraction = (distance - cumulativeDistances[lowerIndex]) / segLen
        return GeodesicMath.interpolate(from: coordinates[lowerIndex], to: coordinates[low], fraction: fraction)
    }

    private static func projectDistanceAlongPolyline(
        point: CLLocationCoordinate2D,
        coordinates: [CLLocationCoordinate2D],
        cumulativeDistances: [CLLocationDistance]
    ) -> CLLocationDistance {
        var bestError = CLLocationDistance.greatestFiniteMagnitude
        var bestDistance: CLLocationDistance = 0

        for index in 0..<(coordinates.count - 1) {
            let a = coordinates[index]
            let b = coordinates[index + 1]
            let segLen = cumulativeDistances[index + 1] - cumulativeDistances[index]
            guard segLen > 0 else { continue }

            let distA = GeodesicMath.distance(from: a, to: point)
            let distB = GeodesicMath.distance(from: b, to: point)
            let crossTrack = GeodesicMath.perpendicularDistanceMetres(point: point, lineStart: a, lineEnd: b)

            // Estimate along-track fraction cleanly from local tangent projection.
            let refLatRad = ((a.latitude + b.latitude) * 0.5) * .pi / 180.0
            let metresPerDegLat = GeodesicMath.earthRadiusMetres * .pi / 180.0
            let metresPerDegLon = metresPerDegLat * cos(refLatRad)
            let bx = GeodesicMath.shortestLongitudeDelta(from: a.longitude, to: b.longitude) * metresPerDegLon
            let by = (b.latitude - a.latitude) * metresPerDegLat
            let px = GeodesicMath.shortestLongitudeDelta(from: a.longitude, to: point.longitude) * metresPerDegLon
            let py = (point.latitude - a.latitude) * metresPerDegLat
            let denom = bx * bx + by * by
            let t = denom > 1e-12 ? min(max((px * bx + py * by) / denom, 0.0), 1.0) : 0.0

            let candidateError = min(crossTrack, min(distA, distB))
            if candidateError < bestError {
                bestError = candidateError
                bestDistance = cumulativeDistances[index] + t * segLen
            }
        }
        return bestDistance
    }

    private static func mergeManeuvers(
        _ maneuvers: [RouteManeuver],
        mergeWithinMetres: CLLocationDistance
    ) -> [RouteManeuver] {
        guard !maneuvers.isEmpty else { return [] }
        let sorted = maneuvers.sorted { $0.distanceAlongRoute < $1.distanceAlongRoute }
        var merged: [RouteManeuver] = []

        for candidate in sorted {
            if let last = merged.last,
               candidate.distanceAlongRoute - last.distanceAlongRoute <= mergeWithinMetres
            {
                let shouldPause = last.shouldPauseBriefly || candidate.shouldPauseBriefly
                let preferredInstruction = last.instruction ?? candidate.instruction
                if candidate.turnAngleDegrees > last.turnAngleDegrees {
                    merged[merged.count - 1] = RouteManeuver(
                        distanceAlongRoute: candidate.distanceAlongRoute,
                        turnAngleDegrees: candidate.turnAngleDegrees,
                        shouldPauseBriefly: shouldPause,
                        instruction: preferredInstruction
                    )
                } else {
                    merged[merged.count - 1] = RouteManeuver(
                        distanceAlongRoute: last.distanceAlongRoute,
                        turnAngleDegrees: last.turnAngleDegrees,
                        shouldPauseBriefly: shouldPause,
                        instruction: preferredInstruction
                    )
                }
            } else {
                merged.append(candidate)
            }
        }

        return merged
    }
}

/// Stroke-based helper for one-finger freehand route drawing with stroke-level
/// undo and Douglas-Peucker simplification (0.9.4).
struct FreehandRouteBuilder: Equatable, Sendable {
    private(set) var strokes: [[CLLocationCoordinate2D]] = []
    private var isDrawingStroke = false

    var strokeCount: Int {
        strokes.count
    }

    var canUndo: Bool {
        !strokes.isEmpty
    }

    var allCoordinates: [CLLocationCoordinate2D] {
        strokes.flatMap { $0 }
    }

    static func == (lhs: FreehandRouteBuilder, rhs: FreehandRouteBuilder) -> Bool {
        guard lhs.isDrawingStroke == rhs.isDrawingStroke,
              lhs.strokes.count == rhs.strokes.count
        else {
            return false
        }
        for (strokeA, strokeB) in zip(lhs.strokes, rhs.strokes) {
            guard strokeA.count == strokeB.count else { return false }
            for (a, b) in zip(strokeA, strokeB) {
                if a.latitude != b.latitude || a.longitude != b.longitude {
                    return false
                }
            }
        }
        return true
    }

    mutating func beginStroke(at coordinate: CLLocationCoordinate2D) {
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }
        strokes.append([coordinate])
        isDrawingStroke = true
    }

    mutating func appendPoint(
        _ coordinate: CLLocationCoordinate2D,
        minimumSpacingMetres: CLLocationDistance = 2.0
    ) {
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }
        if !isDrawingStroke || strokes.isEmpty {
            beginStroke(at: coordinate)
            return
        }

        if let lastPoint = strokes[strokes.count - 1].last,
           GeodesicMath.distance(from: lastPoint, to: coordinate) < minimumSpacingMetres
        {
            return
        }
        strokes[strokes.count - 1].append(coordinate)
    }

    mutating func finishStroke() {
        isDrawingStroke = false
    }

    mutating func addStroke(_ points: [CLLocationCoordinate2D]) {
        let valid = points.filter(GeodesicMath.isValidCoordinate)
        guard !valid.isEmpty else { return }
        strokes.append(valid)
        isDrawingStroke = false
    }

    @discardableResult
    mutating func undoLastStroke() -> Bool {
        guard !strokes.isEmpty else { return false }
        strokes.removeLast()
        isDrawingStroke = false
        return true
    }

    mutating func clear() {
        strokes.removeAll()
        isDrawingStroke = false
    }

    func buildRoute(
        destinationName: String? = nil,
        simplificationToleranceMetres: CLLocationDistance = PlannedRoute.defaultFreehandSimplificationToleranceMetres
    ) -> PlannedRoute? {
        PlannedRoute.fromFreehandStrokes(
            strokes,
            destinationName: destinationName,
            simplificationToleranceMetres: simplificationToleranceMetres
        )
    }
}
