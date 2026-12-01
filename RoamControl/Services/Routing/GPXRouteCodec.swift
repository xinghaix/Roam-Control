import CoreLocation
import Foundation

/// Parsed GPX track or route payload ready to construct a `PlannedRoute`.
struct GPXRouteData: Equatable, Sendable {
    let name: String?
    let coordinates: [CLLocationCoordinate2D]
    let timestamps: [Date]?

    init(
        name: String?,
        coordinates: [CLLocationCoordinate2D],
        timestamps: [Date]? = nil
    ) {
        self.name = name
        self.coordinates = coordinates
        self.timestamps = timestamps
    }

    var recordedDuration: TimeInterval? {
        guard let timestamps,
              timestamps.count == coordinates.count,
              let first = timestamps.first,
              let last = timestamps.last
        else { return nil }
        let duration = last.timeIntervalSince(first)
        return duration > 0 ? duration : nil
    }

    func recordedAverageSpeedMetresPerSecond(totalDistanceMetres: CLLocationDistance) -> Double? {
        guard totalDistanceMetres.isFinite, totalDistanceMetres > 0,
              let duration = recordedDuration, duration >= 0.5
        else { return nil }
        let speed = totalDistanceMetres / duration
        return speed.isFinite && speed > 0 ? speed : nil
    }

    static func == (lhs: GPXRouteData, rhs: GPXRouteData) -> Bool {
        guard lhs.name == rhs.name,
              lhs.timestamps == rhs.timestamps,
              lhs.coordinates.count == rhs.coordinates.count
        else {
            return false
        }
        for (a, b) in zip(lhs.coordinates, rhs.coordinates) {
            if a.latitude != a.latitude || b.latitude != b.latitude {
                return false
            }
            if a.latitude != b.latitude || a.longitude != b.longitude {
                return false
            }
        }
        return true
    }
}

/// Typed, user-facing errors thrown while importing or exporting GPX 1.1 files.
enum GPXCodecError: Error, LocalizedError, Equatable, Sendable {
    case emptyData
    case malformedXML(String)
    case multipleTrackSegments(Int)
    case multipleRoutes(Int)
    case invalidCoordinate(latitude: String?, longitude: String?)
    case noTrackOrRouteFound
    case insufficientPoints(Int)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .emptyData:
            AppLocalization.string("The selected GPX file is empty.")
        case .malformedXML(let detail):
            AppLocalization.format(
                "The GPX file could not be read because its XML is malformed (%@).",
                detail
            )
        case .multipleTrackSegments(let count):
            AppLocalization.format(
                "This GPX file contains %lld separate track segments. Roam Control only imports a single continuous track segment.",
                count
            )
        case .multipleRoutes(let count):
            AppLocalization.format(
                "This GPX file contains %lld separate routes. Roam Control only imports a single continuous route.",
                count
            )
        case .invalidCoordinate(let latitude, let longitude):
            AppLocalization.format(
                "The GPX file contains an invalid coordinate (lat: %@, lon: %@).",
                latitude.map(BiDiIsolation.isolateLTR) ?? AppLocalization.string("missing"),
                longitude.map(BiDiIsolation.isolateLTR) ?? AppLocalization.string("missing")
            )
        case .noTrackOrRouteFound:
            AppLocalization.string("No track or route points were found in the GPX file.")
        case .insufficientPoints(let count):
            AppLocalization.format(
                "The GPX route must contain at least 2 distinct points (found %lld).",
                count
            )
        case .encodingFailed:
            AppLocalization.string("Failed to encode GPX track XML as UTF-8.")
        }
    }
}

/// Strict GPX 1.1 parser and exporter (0.9.5).
///
/// Supports `<trk>/<trkseg>/<trkpt lat lon>` and `<rte>/<rtept lat lon>`,
/// validates coordinates, removes consecutive duplicates, and strictly rejects
/// GPX files containing multiple non-empty track segments rather than silently
/// joining unrelated tracks.
enum GPXRouteCodec: Sendable {
    private static let duplicateCoordinateToleranceDegrees = 1e-9

    static func parse(data: Data) throws -> GPXRouteData {
        guard !data.isEmpty else {
            throw GPXCodecError.emptyData
        }

        let delegate = ParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate

        let succeeded = parser.parse()

        if let semanticError = delegate.semanticError {
            throw semanticError
        }

        if !succeeded {
            let reason = parser.parserError?.localizedDescription
                ?? AppLocalization.string("Unknown XML syntax error")
            throw GPXCodecError.malformedXML(reason)
        }

        // Strictly reject multiple non-empty track segments (never join unrelated tracks).
        if delegate.nonEmptyTrackSegments.count > 1 {
            throw GPXCodecError.multipleTrackSegments(delegate.nonEmptyTrackSegments.count)
        }

        let rawPoints: [TimedCoordinate]
        let chosenName: String?

        if let singleSegment = delegate.nonEmptyTrackSegments.first {
            rawPoints = singleSegment
            chosenName = delegate.trackName ?? delegate.metadataName
        } else if delegate.nonEmptyRoutes.count > 1 {
            throw GPXCodecError.multipleRoutes(delegate.nonEmptyRoutes.count)
        } else if let singleRoute = delegate.nonEmptyRoutes.first {
            rawPoints = singleRoute
            chosenName = delegate.routeName ?? delegate.metadataName
        } else {
            throw GPXCodecError.noTrackOrRouteFound
        }

        let cleaned = deduplicateConsecutivePoints(rawPoints)
        guard cleaned.count >= 2 else {
            throw GPXCodecError.insufficientPoints(cleaned.count)
        }

        let cleanedCoordinates = cleaned.map(\.coordinate)
        let extractedTimestamps = validatedMonotonicTimestamps(from: cleaned)

        return GPXRouteData(
            name: chosenName,
            coordinates: cleanedCoordinates,
            timestamps: extractedTimestamps
        )
    }

    static func export(
        coordinates: [CLLocationCoordinate2D],
        name: String,
        speedMetresPerSecond: Double? = nil,
        startDate: Date = .now
    ) throws -> Data {
        for coordinate in coordinates {
            guard isValidCoordinate(coordinate) else {
                throw GPXCodecError.invalidCoordinate(
                    latitude: String(coordinate.latitude),
                    longitude: String(coordinate.longitude)
                )
            }
        }

        let cleaned = deduplicateConsecutive(coordinates)
        guard cleaned.count >= 2 else {
            throw GPXCodecError.insufficientPoints(cleaned.count)
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? "Roam Control Route" : trimmedName
        let escapedName = escapeXML(resolvedName)
        let posix = Locale(identifier: "en_US_POSIX")
        let validSpeed = speedMetresPerSecond.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]

        var lines: [String] = []
        lines.reserveCapacity(cleaned.count * (validSpeed != nil ? 3 : 1) + 12)
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(#"<gpx version="1.1" creator="Roam Control" xmlns="http://www.topografix.com/GPX/1/1">"#)
        lines.append("  <metadata>")
        lines.append("    <name>\(escapedName)</name>")
        if validSpeed != nil {
            lines.append("    <time>\(isoFormatter.string(from: startDate))</time>")
        }
        lines.append("  </metadata>")
        lines.append("  <trk>")
        lines.append("    <name>\(escapedName)</name>")
        lines.append("    <trkseg>")

        var elapsedSeconds: TimeInterval = 0
        for (index, coordinate) in cleaned.enumerated() {
            if let validSpeed, index > 0 {
                let legDistance = haversineDistanceMetres(from: cleaned[index - 1], to: coordinate)
                elapsedSeconds += legDistance / validSpeed
            }
            let lat = String(format: "%.7f", locale: posix, coordinate.latitude)
            let lon = String(format: "%.7f", locale: posix, coordinate.longitude)
            if validSpeed != nil {
                let timestamp = isoFormatter.string(from: startDate.addingTimeInterval(elapsedSeconds))
                lines.append(#"      <trkpt lat="\#(lat)" lon="\#(lon)">"#)
                lines.append("        <time>\(timestamp)</time>")
                lines.append("      </trkpt>")
            } else {
                lines.append(#"      <trkpt lat="\#(lat)" lon="\#(lon)"/>"#)
            }
        }

        lines.append("    </trkseg>")
        lines.append("  </trk>")
        lines.append("</gpx>")

        let xml = lines.joined(separator: "\n") + "\n"
        guard let data = xml.data(using: .utf8) else {
            throw GPXCodecError.encodingFailed
        }
        return data
    }

    // MARK: - Private Helpers

    private struct TimedCoordinate {
        let coordinate: CLLocationCoordinate2D
        var timestamp: Date?
    }

    private static func haversineDistanceMetres(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        let earthRadius = 6_371_008.8
        let lat1 = start.latitude * .pi / 180.0
        let lat2 = end.latitude * .pi / 180.0
        let dLat = (end.latitude - start.latitude) * .pi / 180.0
        var dLonDeg = (end.longitude - start.longitude).truncatingRemainder(dividingBy: 360.0)
        if dLonDeg > 180.0 { dLonDeg -= 360.0 }
        if dLonDeg < -180.0 { dLonDeg += 360.0 }
        let dLon = dLonDeg * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        let clamped = min(max(a, 0.0), 1.0)
        return earthRadius * 2.0 * atan2(sqrt(clamped), sqrt(max(0.0, 1.0 - clamped)))
    }

    private static func isValidCoordinate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude.isFinite
            && coordinate.longitude.isFinite
            && (-90.0...90.0).contains(coordinate.latitude)
            && (-180.0...180.0).contains(coordinate.longitude)
    }

    private static func deduplicateConsecutivePoints(
        _ points: [TimedCoordinate]
    ) -> [TimedCoordinate] {
        var result: [TimedCoordinate] = []
        result.reserveCapacity(points.count)

        for point in points {
            if let last = result.last,
               abs(last.coordinate.latitude - point.coordinate.latitude) <= duplicateCoordinateToleranceDegrees,
               abs(last.coordinate.longitude - point.coordinate.longitude) <= duplicateCoordinateToleranceDegrees
            {
                continue
            }
            result.append(point)
        }
        return result
    }

    private static func validatedMonotonicTimestamps(from points: [TimedCoordinate]) -> [Date]? {
        guard points.count >= 2 else { return nil }
        var dates: [Date] = []
        dates.reserveCapacity(points.count)
        for point in points {
            guard let ts = point.timestamp else { return nil }
            if let prev = dates.last, ts < prev {
                return nil
            }
            dates.append(ts)
        }
        guard let first = dates.first, let last = dates.last, last > first else {
            return nil
        }
        return dates
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: trimmed) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: trimmed)
    }

    private static func deduplicateConsecutive(
        _ coordinates: [CLLocationCoordinate2D]
    ) -> [CLLocationCoordinate2D] {
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(coordinates.count)

        for coordinate in coordinates {
            if let last = result.last,
               abs(last.latitude - coordinate.latitude) <= duplicateCoordinateToleranceDegrees,
               abs(last.longitude - coordinate.longitude) <= duplicateCoordinateToleranceDegrees
            {
                continue
            }
            result.append(coordinate)
        }
        return result
    }

    private static func escapeXML(_ value: String) -> String {
        var output = ""
        output.reserveCapacity(value.count)

        for scalar in value.unicodeScalars {
            // Filter illegal XML 1.0 control characters.
            let code = scalar.value
            let isLegalXMLChar = code == 0x09
                || code == 0x0A
                || code == 0x0D
                || (code >= 0x20 && code <= 0xD7FF)
                || (code >= 0xE000 && code <= 0xFFFD)
                || (code >= 0x10000 && code <= 0x10FFFF)
            guard isLegalXMLChar else { continue }

            switch scalar {
            case "&":
                output.append("&amp;")
            case "<":
                output.append("&lt;")
            case ">":
                output.append("&gt;")
            case "\"":
                output.append("&quot;")
            case "'":
                output.append("&apos;")
            default:
                output.unicodeScalars.append(scalar)
            }
        }
        return output
    }

    // MARK: - XMLParser Delegate

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var nonEmptyTrackSegments: [[TimedCoordinate]] = []
        var nonEmptyRoutes: [[TimedCoordinate]] = []
        var metadataName: String?
        var trackName: String?
        var routeName: String?
        var semanticError: GPXCodecError?

        private var elementStack: [String] = []
        private var currentTrackSegmentPoints: [TimedCoordinate] = []
        private var currentRoutePoints: [TimedCoordinate] = []
        private var isInsideTrackSegment = false
        private var isInsideRoute = false
        private var isInsideTrackPoint = false
        private var isInsideRoutePoint = false
        private var isCapturingPointTime = false
        private var capturingNameTarget: NameTarget?
        private var textBuffer = ""

        private enum NameTarget {
            case metadata
            case track
            case route
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let localName = elementName.lowercased()
            let parent = elementStack.last
            elementStack.append(localName)

            switch localName {
            case "trkseg":
                isInsideTrackSegment = true
                currentTrackSegmentPoints = []

            case "rte":
                isInsideRoute = true
                currentRoutePoints = []

            case "trkpt" where isInsideTrackSegment:
                guard let coordinate = parseCoordinate(from: attributeDict) else {
                    semanticError = .invalidCoordinate(
                        latitude: attributeDict["lat"],
                        longitude: attributeDict["lon"]
                    )
                    parser.abortParsing()
                    return
                }
                isInsideTrackPoint = true
                currentTrackSegmentPoints.append(TimedCoordinate(coordinate: coordinate, timestamp: nil))

            case "rtept" where isInsideRoute:
                guard let coordinate = parseCoordinate(from: attributeDict) else {
                    semanticError = .invalidCoordinate(
                        latitude: attributeDict["lat"],
                        longitude: attributeDict["lon"]
                    )
                    parser.abortParsing()
                    return
                }
                isInsideRoutePoint = true
                currentRoutePoints.append(TimedCoordinate(coordinate: coordinate, timestamp: nil))

            case "time" where (parent == "trkpt" && isInsideTrackPoint) || (parent == "rtept" && isInsideRoutePoint):
                textBuffer = ""
                isCapturingPointTime = true

            case "name":
                textBuffer = ""
                switch parent {
                case "metadata":
                    capturingNameTarget = .metadata
                case "trk":
                    capturingNameTarget = .track
                case "rte":
                    capturingNameTarget = .route
                default:
                    capturingNameTarget = nil
                }

            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if capturingNameTarget != nil || isCapturingPointTime {
                textBuffer.append(string)
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let localName = elementName.lowercased()

            switch localName {
            case "trkseg":
                if !currentTrackSegmentPoints.isEmpty {
                    nonEmptyTrackSegments.append(currentTrackSegmentPoints)
                }
                currentTrackSegmentPoints = []
                isInsideTrackSegment = false
                isInsideTrackPoint = false

            case "rte":
                if !currentRoutePoints.isEmpty {
                    nonEmptyRoutes.append(currentRoutePoints)
                }
                currentRoutePoints = []
                isInsideRoute = false
                isInsideRoutePoint = false

            case "trkpt":
                isInsideTrackPoint = false

            case "rtept":
                isInsideRoutePoint = false

            case "time" where isCapturingPointTime:
                let parsedDate = GPXRouteCodec.parseISO8601Date(textBuffer)
                if isInsideTrackPoint, !currentTrackSegmentPoints.isEmpty {
                    currentTrackSegmentPoints[currentTrackSegmentPoints.count - 1].timestamp = parsedDate
                } else if isInsideRoutePoint, !currentRoutePoints.isEmpty {
                    currentRoutePoints[currentRoutePoints.count - 1].timestamp = parsedDate
                }
                isCapturingPointTime = false
                textBuffer = ""

            case "name":
                if let target = capturingNameTarget {
                    let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        switch target {
                        case .metadata where metadataName == nil:
                            metadataName = trimmed
                        case .track where trackName == nil:
                            trackName = trimmed
                        case .route where routeName == nil:
                            routeName = trimmed
                        default:
                            break
                        }
                    }
                }
                capturingNameTarget = nil
                textBuffer = ""

            default:
                break
            }

            if !elementStack.isEmpty {
                elementStack.removeLast()
            }
        }

        private func parseCoordinate(from attributes: [String: String]) -> CLLocationCoordinate2D? {
            guard
                let latString = attributes["lat"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                let lonString = attributes["lon"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                let lat = Double(latString),
                let lon = Double(lonString),
                lat.isFinite,
                lon.isFinite,
                (-90.0...90.0).contains(lat),
                (-180.0...180.0).contains(lon)
            else {
                return nil
            }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
    }
}
