import CoreLocation
import Foundation

/// Controls whether coordinates selected in Mainland China are converted
/// between Apple Maps display coordinates (GCJ-02) and simulated device GPS
/// coordinates (WGS-84).
enum LocationCompatibilityMode: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Never apply GCJ-02 <-> WGS-84 coordinate conversion.
    case off
    /// Convert map-selected coordinates inside Mainland China while keeping
    /// manually entered coordinates and imported GPX tracks unchanged.
    case automatic
    /// Always apply GCJ-02 -> WGS-84 conversion regardless of region or source.
    case forceCorrection

    var id: Self { self }

    var title: String {
        switch self {
        case .off:
            "Off"
        case .automatic:
            "Automatic"
        case .forceCorrection:
            "Force Correction"
        }
    }

    var localizedTitle: String {
        AppLocalization.string(title)
    }

    var titleKey: String {
        switch self {
        case .off:
            "locationCompatibility.mode.off"
        case .automatic:
            "locationCompatibility.mode.automatic"
        case .forceCorrection:
            "locationCompatibility.mode.forceCorrection"
        }
    }

    var systemImage: String {
        switch self {
        case .off:
            "location.slash"
        case .automatic:
            "globe.asia.australia"
        case .forceCorrection:
            "scope"
        }
    }
}

/// Identifies where a coordinate originated so automatic Mainland China
/// compatibility only transforms map-selected display coordinates.
enum CoordinateSource: String, Codable, Hashable, Sendable {
    /// Chosen via MapKit search, map tap, or map-based route planning.
    case mapSelection
    /// Explicitly entered by the user as raw latitude/longitude.
    case manualCoordinates
    /// Imported from a GPX file (defined by the GPX standard as WGS-84).
    case gpxImport
    /// Obtained from Core Location hardware GPS (always WGS-84).
    case realLocation
}

/// Pure, stateless WGS-84 <-> GCJ-02 coordinate conversion and Mainland China
/// region classifier.
enum CoordinateConverter: Sendable {
    // Krasovsky 1940 ellipsoid parameters used by the GCJ-02 datum offset.
    private static let semiMajorAxis = 6_378_245.0
    private static let eccentricitySquared = 0.00669342162296594323

    private static let inverseConvergenceThresholdDegrees = 1e-9
    private static let maxInverseIterations = 24

    // Rough bounding envelope around Mainland China + Hainan for fast rejection.
    private static let outerLatitudeRange = 18.0...53.7
    private static let outerLongitudeRange = 73.4...135.2

    private struct Vertex: Sendable {
        let latitude: Double
        let longitude: Double
    }

    /// Coarse yet accurate border polygon for Mainland China, excluding
    /// neighbouring countries that fall inside China's outer bounding box
    /// (Korea, Japan, Mongolia, Russia/Vladivostok, Central Asia, India, Nepal,
    /// Bhutan, Myanmar, Laos, Vietnam).
    private static let mainlandPolygon: [Vertex] = [
        Vertex(latitude: 39.85, longitude: 124.20),
        Vertex(latitude: 41.80, longitude: 127.00),
        Vertex(latitude: 42.42, longitude: 130.65),
        Vertex(latitude: 44.90, longitude: 131.20),
        Vertex(latitude: 45.30, longitude: 133.20),
        Vertex(latitude: 48.40, longitude: 135.08),
        Vertex(latitude: 47.70, longitude: 132.50),
        Vertex(latitude: 49.50, longitude: 127.60),
        Vertex(latitude: 53.56, longitude: 123.30),
        Vertex(latitude: 53.30, longitude: 120.70),
        Vertex(latitude: 49.60, longitude: 117.40),
        Vertex(latitude: 47.70, longitude: 119.90),
        Vertex(latitude: 46.60, longitude: 119.50),
        Vertex(latitude: 45.00, longitude: 115.00),
        Vertex(latitude: 43.50, longitude: 111.80),
        Vertex(latitude: 41.70, longitude: 105.00),
        Vertex(latitude: 42.80, longitude: 96.30),
        Vertex(latitude: 45.00, longitude: 91.00),
        Vertex(latitude: 49.20, longitude: 87.30),
        Vertex(latitude: 47.00, longitude: 82.80),
        Vertex(latitude: 45.20, longitude: 82.50),
        Vertex(latitude: 44.20, longitude: 80.20),
        Vertex(latitude: 42.00, longitude: 80.10),
        Vertex(latitude: 40.50, longitude: 75.30),
        Vertex(latitude: 39.50, longitude: 73.50),
        Vertex(latitude: 37.10, longitude: 74.90),
        Vertex(latitude: 35.50, longitude: 77.90),
        Vertex(latitude: 32.50, longitude: 78.60),
        Vertex(latitude: 30.20, longitude: 81.00),
        Vertex(latitude: 27.85, longitude: 86.90),
        Vertex(latitude: 27.50, longitude: 88.90),
        Vertex(latitude: 28.00, longitude: 92.00),
        Vertex(latitude: 29.20, longitude: 97.40),
        Vertex(latitude: 28.20, longitude: 98.60),
        Vertex(latitude: 24.00, longitude: 97.60),
        Vertex(latitude: 21.20, longitude: 100.30),
        Vertex(latitude: 22.40, longitude: 102.10),
        Vertex(latitude: 22.90, longitude: 105.00),
        Vertex(latitude: 21.55, longitude: 108.00),
        Vertex(latitude: 20.20, longitude: 109.90),
        Vertex(latitude: 21.50, longitude: 112.50),
        Vertex(latitude: 22.05, longitude: 113.50),
        Vertex(latitude: 22.35, longitude: 114.60),
        Vertex(latitude: 23.30, longitude: 116.80),
        Vertex(latitude: 24.35, longitude: 118.22),
        Vertex(latitude: 25.00, longitude: 119.20),
        Vertex(latitude: 26.00, longitude: 119.80),
        Vertex(latitude: 28.00, longitude: 121.30),
        Vertex(latitude: 30.00, longitude: 122.40),
        Vertex(latitude: 31.50, longitude: 122.10),
        Vertex(latitude: 34.50, longitude: 120.50),
        Vertex(latitude: 36.00, longitude: 120.90),
        Vertex(latitude: 37.50, longitude: 122.80),
        Vertex(latitude: 38.00, longitude: 120.50),
        Vertex(latitude: 38.65, longitude: 121.70),
        Vertex(latitude: 39.30, longitude: 123.00),
    ]

    /// Hainan Island inclusion polygon (uses GCJ-02 as part of Mainland China).
    private static let hainanPolygon: [Vertex] = [
        Vertex(latitude: 20.18, longitude: 110.20),
        Vertex(latitude: 20.05, longitude: 111.05),
        Vertex(latitude: 19.10, longitude: 110.70),
        Vertex(latitude: 18.10, longitude: 109.60),
        Vertex(latitude: 18.40, longitude: 108.60),
        Vertex(latitude: 19.40, longitude: 108.55),
        Vertex(latitude: 20.00, longitude: 109.50),
    ]

    /// Hong Kong SAR exclusion polygon tracing the Shenzhen River / Deep Bay
    /// border so Shenzhen remains inside Mainland China while all of Hong Kong
    /// (Hong Kong Island, Kowloon, New Territories, Lantau) stays WGS-84.
    private static let hongKongExclusionPolygon: [Vertex] = [
        Vertex(latitude: 22.140, longitude: 113.820),
        Vertex(latitude: 22.465, longitude: 113.820),
        Vertex(latitude: 22.470, longitude: 113.930),
        Vertex(latitude: 22.490, longitude: 113.990),
        Vertex(latitude: 22.515, longitude: 114.060),
        Vertex(latitude: 22.522, longitude: 114.120),
        Vertex(latitude: 22.548, longitude: 114.220),
        Vertex(latitude: 22.545, longitude: 114.450),
        Vertex(latitude: 22.140, longitude: 114.450),
    ]

    /// Returns true if `coordinate` is finite and within valid geographic bounds.
    static func isValidCoordinate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude.isFinite
            && coordinate.longitude.isFinite
            && (-90.0...90.0).contains(coordinate.latitude)
            && (-180.0...180.0).contains(coordinate.longitude)
    }

    /// Returns true if `coordinate` lies in Mainland China (including Hainan),
    /// excluding Taiwan, Hong Kong SAR, Macau SAR, and neighbouring countries.
    static func isInMainlandChina(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard isValidCoordinate(coordinate) else { return false }

        let lat = coordinate.latitude
        let lon = coordinate.longitude

        guard outerLatitudeRange.contains(lat), outerLongitudeRange.contains(lon) else {
            return false
        }

        if isInExcludedRegion(latitude: lat, longitude: lon) {
            return false
        }

        return pointInPolygon(latitude: lat, longitude: lon, polygon: mainlandPolygon)
            || pointInPolygon(latitude: lat, longitude: lon, polygon: hainanPolygon)
    }

    /// Returns true if the coordinate falls inside Taiwan (including Penghu,
    /// Kinmen, and Matsu), Hong Kong SAR, or Macau SAR.
    static func isInExcludedRegion(latitude: Double, longitude: Double) -> Bool {
        // Taiwan main island & Penghu
        if (21.80...25.40).contains(latitude) && (119.25...122.15).contains(longitude) {
            return true
        }
        // Kinmen Islands (east of Xiamen)
        if (24.38...24.53).contains(latitude) && (118.21...118.49).contains(longitude) {
            return true
        }
        // Matsu Islands (east of Fuzhou)
        if (25.92...26.40).contains(latitude) && (119.88...120.55).contains(longitude) {
            return true
        }
        // Macau SAR (south of Zhuhai Gongbei, east of Hengqin)
        if (22.105...22.217).contains(latitude) && (113.525...113.600).contains(longitude) {
            return true
        }
        // Hong Kong SAR
        if (22.140...22.550).contains(latitude)
            && (113.820...114.450).contains(longitude)
            && pointInPolygon(latitude: latitude, longitude: longitude, polygon: hongKongExclusionPolygon)
        {
            return true
        }
        return false
    }

    /// Returns true if `coordinate` lies inside Hong Kong SAR or Macau SAR.
    /// On Mainland China (`CN`) region devices using the AutoNavi MapKit data provider,
    /// MapKit returns GCJ-02 display coordinates in Hong Kong and Macau as well, whereas
    /// international MapKit providers keep Hong Kong and Macau in WGS-84.
    static func isInHongKongOrMacau(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard isValidCoordinate(coordinate) else { return false }
        let latitude = coordinate.latitude
        let longitude = coordinate.longitude

        if (22.105...22.217).contains(latitude) && (113.525...113.600).contains(longitude) {
            return true
        }
        if (22.140...22.550).contains(latitude)
            && (113.820...114.450).contains(longitude)
            && pointInPolygon(latitude: latitude, longitude: longitude, polygon: hongKongExclusionPolygon)
        {
            return true
        }
        return false
    }

    /// Heuristic indicating whether the device is configured for the Mainland China (`CN`)
    /// region where Apple Maps / MapKit uses the AutoNavi GCJ-02 tile & search provider
    /// across Mainland China, Hong Kong SAR, and Macau SAR.
    static func usesMainlandMapProvider(locale: Locale = .current) -> Bool {
        locale.region?.identifier.uppercased() == "CN"
    }

    /// Determines whether `deviceCoordinate(for:source:mode:isMainlandMapProvider:)` will apply
    /// GCJ-02 -> WGS-84 correction for the given coordinate, source, and compatibility mode.
    static func requiresCorrection(
        for displayCoordinate: CLLocationCoordinate2D,
        source: CoordinateSource,
        mode: LocationCompatibilityMode,
        isMainlandMapProvider: Bool = false
    ) -> Bool {
        guard isValidCoordinate(displayCoordinate) else { return false }
        if source == .realLocation {
            return false
        }

        switch mode {
        case .off:
            return false
        case .automatic:
            switch source {
            case .mapSelection:
                return isInMainlandChina(displayCoordinate)
                    || (isMainlandMapProvider && isInHongKongOrMacau(displayCoordinate))
            case .manualCoordinates, .gpxImport, .realLocation:
                return false
            }
        case .forceCorrection:
            return true
        }
    }

    /// Converts a user-facing map display coordinate into the WGS-84 coordinate
    /// that should be sent to the simulated iOS location service.
    ///
    /// - `.off`: returns `displayCoordinate` unchanged.
    /// - `.automatic`: leaves `.manualCoordinates`, `.gpxImport`, and `.realLocation` unchanged;
    ///   converts `.mapSelection` from GCJ-02 to WGS-84 when inside Mainland China (plus
    ///   Hong Kong & Macau when `isMainlandMapProvider` is true).
    /// - `.forceCorrection`: converts from GCJ-02 to WGS-84 regardless of region or source
    ///   (except `.realLocation`, which is already hardware WGS-84).
    static func deviceCoordinate(
        for displayCoordinate: CLLocationCoordinate2D,
        source: CoordinateSource,
        mode: LocationCompatibilityMode,
        isMainlandMapProvider: Bool = false
    ) -> CLLocationCoordinate2D {
        guard requiresCorrection(
            for: displayCoordinate,
            source: source,
            mode: mode,
            isMainlandMapProvider: isMainlandMapProvider
        ) else {
            return displayCoordinate
        }
        return gcj02ToWGS84(displayCoordinate)
    }

    /// Inverse helper mapping a WGS-84 device coordinate back to the GCJ-02
    /// map display coordinate under the same source and mode policy.
    static func displayCoordinate(
        for deviceCoordinate: CLLocationCoordinate2D,
        source: CoordinateSource,
        mode: LocationCompatibilityMode,
        isMainlandMapProvider: Bool = false
    ) -> CLLocationCoordinate2D {
        guard requiresCorrection(
            for: deviceCoordinate,
            source: source,
            mode: mode,
            isMainlandMapProvider: isMainlandMapProvider
        ) else {
            return deviceCoordinate
        }
        return wgs84ToGCJ02(deviceCoordinate)
    }

    /// Maps a hardware WGS-84 coordinate from `CLLocationManager` onto MapKit's display
    /// coordinate space so camera centering and joystick start anchors align with GCJ-02 tiles.
    static func mapDisplayCoordinateForRealLocation(
        _ wgs84Coordinate: CLLocationCoordinate2D,
        mode: LocationCompatibilityMode,
        isMainlandMapProvider: Bool = false
    ) -> CLLocationCoordinate2D {
        guard isValidCoordinate(wgs84Coordinate), mode != .off else {
            return wgs84Coordinate
        }
        let needsGCJDisplay = isInMainlandChina(wgs84Coordinate)
            || (isMainlandMapProvider && isInHongKongOrMacau(wgs84Coordinate))
        return needsGCJDisplay ? wgs84ToGCJ02(wgs84Coordinate) : wgs84Coordinate
    }

    /// Forward mathematical WGS-84 -> GCJ-02 transform (always applied, without
    /// region gating, so callers and `.forceCorrection` have full control).
    static func wgs84ToGCJ02(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard isValidCoordinate(coordinate), abs(coordinate.latitude) < 89.999 else {
            return coordinate
        }

        let offset = gcj02Offset(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return CLLocationCoordinate2D(
            latitude: min(max(coordinate.latitude + offset.dLat, -90.0), 90.0),
            longitude: normalizeLongitude(coordinate.longitude + offset.dLon)
        )
    }

    /// High-precision iterative GCJ-02 -> WGS-84 inverse solver converging to
    /// well below 1e-7 degrees (~1 cm accuracy). Always applies the mathematical
    /// inverse without region gating.
    static func gcj02ToWGS84(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard isValidCoordinate(coordinate), abs(coordinate.latitude) < 89.999 else {
            return coordinate
        }

        let initialOffset = gcj02Offset(latitude: coordinate.latitude, longitude: coordinate.longitude)
        var wgsLat = min(max(coordinate.latitude - initialOffset.dLat, -89.999), 89.999)
        var wgsLon = normalizeLongitude(coordinate.longitude - initialOffset.dLon)

        for _ in 0..<maxInverseIterations {
            let estimated = wgs84ToGCJ02(CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon))
            let errorLat = estimated.latitude - coordinate.latitude
            let errorLon = shortestLongitudeDelta(from: coordinate.longitude, to: estimated.longitude)

            wgsLat = min(max(wgsLat - errorLat, -89.999), 89.999)
            wgsLon = normalizeLongitude(wgsLon - errorLon)

            if max(abs(errorLat), abs(errorLon)) < inverseConvergenceThresholdDegrees {
                break
            }
        }

        return CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon)
    }

    // MARK: - Private GCJ-02 Math

    private static func gcj02Offset(latitude: Double, longitude: Double) -> (dLat: Double, dLon: Double) {
        let x = longitude - 105.0
        let y = latitude - 35.0

        var dLat = transformLatitude(x: x, y: y)
        var dLon = transformLongitude(x: x, y: y)

        let radLat = latitude / 180.0 * .pi
        let sinLat = sin(radLat)
        let magic = 1.0 - eccentricitySquared * sinLat * sinLat
        let sqrtMagic = sqrt(magic)

        dLat = (dLat * 180.0) / ((semiMajorAxis * (1.0 - eccentricitySquared)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180.0) / (semiMajorAxis / sqrtMagic * cos(radLat) * .pi)

        return (dLat, dLon)
    }

    private static func transformLatitude(x: Double, y: Double) -> Double {
        var result = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        result += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        result += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return result
    }

    private static func transformLongitude(x: Double, y: Double) -> Double {
        var result = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        result += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        result += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return result
    }

    private static func normalizeLongitude(_ longitude: Double) -> Double {
        var normalized = longitude.truncatingRemainder(dividingBy: 360.0)
        if normalized > 180.0 {
            normalized -= 360.0
        } else if normalized < -180.0 {
            normalized += 360.0
        }
        return normalized
    }

    private static func shortestLongitudeDelta(from start: Double, to end: Double) -> Double {
        var delta = (end - start).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 {
            delta -= 360.0
        } else if delta < -180.0 {
            delta += 360.0
        }
        return delta
    }

    /// Standard ray-casting point-in-polygon test (latitude = Y, longitude = X).
    private static func pointInPolygon(latitude: Double, longitude: Double, polygon: [Vertex]) -> Bool {
        guard polygon.count >= 3 else { return false }

        var isInside = false
        var previousIndex = polygon.count - 1

        for currentIndex in 0..<polygon.count {
            let current = polygon[currentIndex]
            let previous = polygon[previousIndex]

            let crossesLatitude = (current.latitude > latitude) != (previous.latitude > latitude)
            if crossesLatitude {
                let slope = (previous.longitude - current.longitude) / (previous.latitude - current.latitude)
                let intersectionLongitude = current.longitude + slope * (latitude - current.latitude)
                if longitude < intersectionLongitude {
                    isInside.toggle()
                }
            }
            previousIndex = currentIndex
        }

        return isInside
    }
}
