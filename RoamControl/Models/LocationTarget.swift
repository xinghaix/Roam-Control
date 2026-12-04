import CoreLocation

struct LocationTarget: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
    let coordinateSource: CoordinateSource

    enum CodingKeys: String, CodingKey {
        case name
        case subtitle
        case latitude
        case longitude
        case coordinateSource
    }

    init(
        name: String,
        subtitle: String,
        latitude: Double,
        longitude: Double,
        coordinateSource: CoordinateSource = .mapSelection
    ) {
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.coordinateSource = coordinateSource
    }

    init(
        backupLocation: BackupLocation,
        coordinateSource: CoordinateSource? = nil
    ) {
        self.init(
            name: backupLocation.name,
            subtitle: backupLocation.subtitle,
            latitude: backupLocation.latitude,
            longitude: backupLocation.longitude,
            coordinateSource: coordinateSource ?? backupLocation.resolvedCoordinateSource
        )
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        subtitle = try container.decode(String.self, forKey: .subtitle)
        latitude = try container.decode(Double.self, forKey: .latitude)
        longitude = try container.decode(Double.self, forKey: .longitude)
        coordinateSource = try container.decodeIfPresent(
            CoordinateSource.self,
            forKey: .coordinateSource
        ) ?? .mapSelection
    }

    var id: String {
        "\(latitude.bitPattern)-\(longitude.bitPattern)"
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func withCoordinateSource(_ newSource: CoordinateSource) -> LocationTarget {
        LocationTarget(
            name: name,
            subtitle: subtitle,
            latitude: latitude,
            longitude: longitude,
            coordinateSource: newSource
        )
    }

    func withCoordinate(_ newCoordinate: CLLocationCoordinate2D) -> LocationTarget {
        LocationTarget(
            name: name,
            subtitle: subtitle,
            latitude: newCoordinate.latitude,
            longitude: newCoordinate.longitude,
            coordinateSource: coordinateSource
        )
    }

    var backupLocation: BackupLocation {
        BackupLocation(
            name: name,
            subtitle: subtitle,
            latitude: latitude,
            longitude: longitude,
            coordinateSourceRawValue: coordinateSource == .mapSelection ? nil : coordinateSource.rawValue
        )
    }
}
