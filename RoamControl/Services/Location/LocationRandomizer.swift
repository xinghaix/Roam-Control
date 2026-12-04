import CoreLocation
import Foundation

/// Persisted preferences for fixed-location random range offsets (radius in metres).
/// Disabled by default so exact selected coordinates are simulated unless opted in.
struct LocationRandomizationPreferences: Codable, Equatable, Sendable {
    static let defaultRadiusMetres: Double = 5.0
    static let minimumRadiusMetres: Double = 1.0
    static let maximumRadiusMetres: Double = 1_000.0
    static let radiusPresetsMetres: [Int] = [3, 5, 10, 20, 50, 100, 500]
    static let radiusRange: ClosedRange<Double> = minimumRadiusMetres...maximumRadiusMetres

    static let `default` = LocationRandomizationPreferences()

    private(set) var isEnabled: Bool
    private(set) var radiusMetres: Double

    init(
        isEnabled: Bool = false,
        radiusMetres: Double = defaultRadiusMetres
    ) {
        self.isEnabled = isEnabled
        self.radiusMetres = Self.clampedRadius(radiusMetres)
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled
        case radiusMetres
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        let decodedRadius = try container.decodeIfPresent(Double.self, forKey: .radiusMetres)
            ?? Self.defaultRadiusMetres
        self.radiusMetres = Self.clampedRadius(decodedRadius)
    }

    var wholeMetresRadius: Int {
        Int(radiusMetres.rounded())
    }

    static func clampedRadius(_ metres: Double) -> Double {
        guard metres.isFinite else {
            return defaultRadiusMetres
        }
        return min(max(metres, minimumRadiusMetres), maximumRadiusMetres)
    }

    mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
    }

    mutating func setRadiusMetres(_ metres: Double) {
        radiusMetres = Self.clampedRadius(metres)
    }

    mutating func reset() {
        self = .default
    }
}

/// Output of applying fixed-location randomization around an anchor coordinate.
struct RandomizedCoordinateSample: Equatable, Sendable {
    let anchorCoordinate: CLLocationCoordinate2D
    let effectiveCoordinate: CLLocationCoordinate2D
    let appliedRadiusMetres: Double
    let offsetDistanceMetres: CLLocationDistance
    let offsetBearingDegrees: CLLocationDirection

    var isRandomized: Bool {
        appliedRadiusMetres > 0
    }

    static func == (lhs: RandomizedCoordinateSample, rhs: RandomizedCoordinateSample) -> Bool {
        lhs.anchorCoordinate.latitude == rhs.anchorCoordinate.latitude
            && lhs.anchorCoordinate.longitude == rhs.anchorCoordinate.longitude
            && lhs.effectiveCoordinate.latitude == rhs.effectiveCoordinate.latitude
            && lhs.effectiveCoordinate.longitude == rhs.effectiveCoordinate.longitude
            && lhs.appliedRadiusMetres == rhs.appliedRadiusMetres
            && lhs.offsetDistanceMetres == rhs.offsetDistanceMetres
            && lhs.offsetBearingDegrees == rhs.offsetBearingDegrees
    }
}

/// Pure, stateless uniform-disk coordinate randomizer backed by `GeodesicMath`.
enum LocationRandomizer: Sendable {
    static func sample(
        around center: CLLocationCoordinate2D,
        preferences: LocationRandomizationPreferences
    ) -> RandomizedCoordinateSample {
        var generator = SystemRandomNumberGenerator()
        return sample(around: center, preferences: preferences, using: &generator)
    }

    static func sample<G: RandomNumberGenerator>(
        around center: CLLocationCoordinate2D,
        preferences: LocationRandomizationPreferences,
        using generator: inout G
    ) -> RandomizedCoordinateSample {
        guard preferences.isEnabled else {
            return unchangedSample(at: center)
        }
        return sample(around: center, radiusMetres: preferences.radiusMetres, using: &generator)
    }

    /// Generates a uniformly distributed random point inside the circular disk of
    /// `radiusMetres` centred on `center` using `r = R * sqrt(u)` area-uniform polar sampling.
    static func sample<G: RandomNumberGenerator>(
        around center: CLLocationCoordinate2D,
        radiusMetres: Double,
        using generator: inout G
    ) -> RandomizedCoordinateSample {
        guard GeodesicMath.isValidCoordinate(center),
              radiusMetres.isFinite,
              radiusMetres > 0
        else {
            return unchangedSample(at: center)
        }

        let uniformArea = Double.random(in: 0.0...1.0, using: &generator)
        let sampledDistance = radiusMetres * sqrt(uniformArea)
        let sampledBearing = Double.random(in: 0.0..<360.0, using: &generator)

        let effectiveCoordinate = sampledDistance > 0
            ? GeodesicMath.destination(
                from: center,
                bearingDegrees: sampledBearing,
                distanceMetres: sampledDistance
            )
            : center

        let actualOffset = GeodesicMath.distance(from: center, to: effectiveCoordinate)
        return RandomizedCoordinateSample(
            anchorCoordinate: center,
            effectiveCoordinate: effectiveCoordinate,
            appliedRadiusMetres: radiusMetres,
            offsetDistanceMetres: actualOffset,
            offsetBearingDegrees: sampledBearing
        )
    }

    private static func unchangedSample(at coordinate: CLLocationCoordinate2D) -> RandomizedCoordinateSample {
        RandomizedCoordinateSample(
            anchorCoordinate: coordinate,
            effectiveCoordinate: coordinate,
            appliedRadiusMetres: 0,
            offsetDistanceMetres: 0,
            offsetBearingDegrees: 0
        )
    }
}
