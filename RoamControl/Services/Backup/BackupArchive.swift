import CoreLocation
import Foundation

/// Serializable saved place entry matching `LocationTarget`'s fields so backups
/// remain self-contained and cleanly convertible to/from `LocationTarget`.
struct BackupLocation: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
    let coordinateSourceRawValue: String?

    init(
        name: String,
        subtitle: String,
        latitude: Double,
        longitude: Double,
        coordinateSourceRawValue: String? = nil
    ) {
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.coordinateSourceRawValue = coordinateSourceRawValue
    }

    var resolvedCoordinateSource: CoordinateSource {
        guard let raw = coordinateSourceRawValue,
              let source = CoordinateSource(rawValue: raw)
        else {
            return .mapSelection
        }
        return source
    }

    var hasValidCoordinateSource: Bool {
        guard let raw = coordinateSourceRawValue else { return true }
        return CoordinateSource(rawValue: raw) != nil
    }

    var id: String {
        "\(latitude.bitPattern)-\(longitude.bitPattern)"
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var hasValidCoordinate: Bool {
        latitude.isFinite
            && longitude.isFinite
            && (-90.0...90.0).contains(latitude)
            && (-180.0...180.0).contains(longitude)
    }
}

/// Portable Roam Control backup archive (0.9.4 / 0.9.5 / 0.9.9).
///
/// Includes favourites, location history, and supported user preferences.
/// Explicitly EXCLUDES pairing records, active/interrupted session recovery
/// state, and any analytics/diagnostics identity.
struct RoamControlBackup: Codable, Equatable, Sendable {
    /// Schema v1 corresponds to 0.9.4 backups (without routeUnit/movementSpeeds/languageCode).
    /// Schema v2 corresponds to 0.9.5–0.9.9 backups.
    static let minimumSupportedSchemaVersion = 1
    static let currentSchemaVersion = 2
    static let maximumSupportedSchemaVersion = 2

    static let validAppearanceRawValues: Set<String> = ["automatic", "light", "dark"]
    static let validMapDisplayStyleRawValues: Set<String> = ["standard", "satellite", "hybrid"]

    let schemaVersion: Int
    let createdAt: Date
    let favourites: [BackupLocation]
    let history: [BackupLocation]
    let appearanceRawValue: String
    let mapDisplayStyleRawValue: String
    let routeUnitRawValue: String?
    let locationCompatibilityRawValue: String?
    let movementSpeeds: MovementSpeedPreferences?
    let locationRandomization: LocationRandomizationPreferences?
    let cellularShortcut: CellularShortcutPreferences?
    let languageCode: String?

    init(
        schemaVersion: Int = RoamControlBackup.currentSchemaVersion,
        createdAt: Date = Date(),
        favourites: [BackupLocation],
        history: [BackupLocation],
        appearanceRawValue: String,
        mapDisplayStyleRawValue: String,
        routeUnitRawValue: String? = nil,
        locationCompatibilityRawValue: String? = nil,
        movementSpeeds: MovementSpeedPreferences? = nil,
        locationRandomization: LocationRandomizationPreferences? = nil,
        cellularShortcut: CellularShortcutPreferences? = nil,
        languageCode: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.favourites = favourites
        self.history = history
        self.appearanceRawValue = appearanceRawValue
        self.mapDisplayStyleRawValue = mapDisplayStyleRawValue
        self.routeUnitRawValue = routeUnitRawValue
        self.locationCompatibilityRawValue = locationCompatibilityRawValue
        self.movementSpeeds = movementSpeeds
        self.locationRandomization = locationRandomization
        self.cellularShortcut = cellularShortcut
        self.languageCode = languageCode
    }

    /// Resolved location compatibility preference (graceful default `.automatic` for older backups).
    var resolvedLocationCompatibility: LocationCompatibilityMode {
        guard let raw = locationCompatibilityRawValue,
              let mode = LocationCompatibilityMode(rawValue: raw)
        else {
            return .automatic
        }
        return mode
    }

    /// Resolved route unit preference (graceful locale default for 0.9.4 backups missing `routeUnitRawValue`).
    func resolvedRouteUnit(for locale: Locale = .current) -> RouteUnitPreference {
        guard let raw = routeUnitRawValue,
              let unit = RouteUnitPreference(rawValue: raw)
        else {
            return RouteUnitPreference.defaultForLocale(locale)
        }
        return unit
    }

    /// Resolved custom movement speeds (graceful `.default` for older backups missing `movementSpeeds`).
    var resolvedMovementSpeeds: MovementSpeedPreferences {
        movementSpeeds ?? .default
    }

    /// Resolved fixed-location randomization preference (graceful `.default` for older backups).
    var resolvedLocationRandomization: LocationRandomizationPreferences {
        locationRandomization ?? .default
    }

    /// Resolved cellular shortcut acceleration preference (graceful `.default` for older backups).
    var resolvedCellularShortcut: CellularShortcutPreferences {
        cellularShortcut ?? .default
    }

    /// Resolved interface language (graceful `.system` for older backups missing `languageCode`).
    var resolvedLanguage: AppLanguage {
        guard let code = languageCode,
              let language = AppLanguage(rawValue: code)
        else {
            return .system
        }
        return language
    }
}

/// Typed validation and serialization errors for `BackupCodec`.
enum BackupCodecError: Error, LocalizedError, Equatable, Sendable {
    case emptyData
    case invalidJSON(String)
    case unsupportedSchemaVersion(Int)
    case invalidAppearance(String)
    case invalidMapDisplayStyle(String)
    case invalidRouteUnit(String)
    case invalidLocationCompatibility(String)
    case invalidLanguageCode(String)
    case invalidLocationCoordinate(section: String, index: Int)
    case invalidMovementSpeed(mode: RouteMovementMode, value: Double)
    case invalidLocationRandomizationRadius(Double)
    case invalidCellularShortcutName(String)

    var errorDescription: String? {
        switch self {
        case .emptyData:
            return AppLocalization.string("The selected backup file is empty.")
        case .invalidJSON(let detail):
            return AppLocalization.format("The backup file could not be decoded (%@).", detail)
        case .unsupportedSchemaVersion(let version):
            return AppLocalization.format(
                "Backup schema version %lld is not supported by this version of Roam Control.",
                version
            )
        case .invalidAppearance(let value):
            return AppLocalization.format(
                "The backup contains an unrecognised appearance preference (%@).",
                BiDiIsolation.isolateLTR(value)
            )
        case .invalidMapDisplayStyle(let value):
            return AppLocalization.format(
                "The backup contains an unrecognised map display style (%@).",
                BiDiIsolation.isolateLTR(value)
            )
        case .invalidRouteUnit(let value):
            return AppLocalization.format(
                "The backup contains an unrecognised route unit preference (%@).",
                BiDiIsolation.isolateLTR(value)
            )
        case .invalidLocationCompatibility(let value):
            return AppLocalization.format(
                "The backup contains an unrecognised location compatibility mode (%@).",
                BiDiIsolation.isolateLTR(value)
            )
        case .invalidLanguageCode(let value):
            return AppLocalization.format(
                "The backup contains an unrecognised language code (%@).",
                BiDiIsolation.isolateLTR(value)
            )
        case .invalidLocationCoordinate(let section, let index):
            let localizedSection = section == "favourites"
                ? AppLocalization.string("Favourites")
                : (section == "history" ? AppLocalization.string("History") : section)
            return AppLocalization.format(
                "The backup contains an invalid coordinate in %@ at item %lld.",
                localizedSection,
                index + 1
            )
        case .invalidMovementSpeed(let mode, let value):
            let formattedValue = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
            return AppLocalization.format(
                "The backup contains an out-of-range %@ speed (%@ m/s).",
                mode.localizedTitle,
                BiDiIsolation.isolateLTR(formattedValue)
            )
        case .invalidLocationRandomizationRadius(let value):
            let formattedValue = String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), value)
            return AppLocalization.format(
                "The backup contains an out-of-range random location radius (%@ m).",
                BiDiIsolation.isolateLTR(formattedValue)
            )
        case .invalidCellularShortcutName(let value):
            return AppLocalization.format(
                "The backup contains an invalid cellular shortcut name (%@).",
                BiDiIsolation.isolateLTR(value)
            )
        }
    }
}

/// Validates, encodes, and decodes `RoamControlBackup` JSON archives.
enum BackupCodec: Sendable {
    /// Validates and encodes `backup` into pretty-printed UTF-8 JSON with ISO-8601 dates.
    static func encode(_ backup: RoamControlBackup) throws -> Data {
        try validate(backup)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            return try encoder.encode(backup)
        } catch {
            throw BackupCodecError.invalidJSON(error.localizedDescription)
        }
    }

    /// Decodes and strictly validates a Roam Control backup archive.
    ///
    /// Gracefully accepts older v1 (0.9.4) backups where `routeUnitRawValue`,
    /// `locationCompatibilityRawValue`, `movementSpeeds`, or `languageCode` are absent.
    static func decode(data: Data) throws -> RoamControlBackup {
        guard !data.isEmpty else {
            throw BackupCodecError.emptyData
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)

            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: string) {
                return date
            }

            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            if let date = standardFormatter.date(from: string) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date string: \(string)"
            )
        }

        let raw: RawBackupPayload
        do {
            raw = try decoder.decode(RawBackupPayload.self, from: data)
        } catch {
            throw BackupCodecError.invalidJSON(error.localizedDescription)
        }

        // Strictly validate raw movement speed bounds before constructing clamped MovementSpeedPreferences.
        let validatedSpeeds: MovementSpeedPreferences?
        if let rawSpeeds = raw.movementSpeeds {
            let highSpeed = rawSpeeds.isHighSpeedUnlocked ?? false
            let naturalVariation = rawSpeeds.isNaturalSpeedVariationEnabled ?? false
            let walking = rawSpeeds.walkingSpeedMetresPerSecond
                ?? RouteMovementMode.walking.defaultSpeedMetresPerSecond
            let cycling = rawSpeeds.cyclingSpeedMetresPerSecond
                ?? RouteMovementMode.cycling.defaultSpeedMetresPerSecond
            let driving = rawSpeeds.drivingSpeedMetresPerSecond
                ?? RouteMovementMode.driving.defaultSpeedMetresPerSecond

            guard walking.isFinite, RouteMovementMode.walking.speedRange.contains(walking) else {
                throw BackupCodecError.invalidMovementSpeed(mode: .walking, value: walking)
            }
            guard cycling.isFinite, RouteMovementMode.cycling.speedRange.contains(cycling) else {
                throw BackupCodecError.invalidMovementSpeed(mode: .cycling, value: cycling)
            }
            guard driving.isFinite, RouteMovementMode.driving.speedRange(highSpeedUnlocked: highSpeed).contains(driving) else {
                throw BackupCodecError.invalidMovementSpeed(mode: .driving, value: driving)
            }

            validatedSpeeds = MovementSpeedPreferences(
                walkingSpeedMetresPerSecond: walking,
                cyclingSpeedMetresPerSecond: cycling,
                drivingSpeedMetresPerSecond: driving,
                isHighSpeedUnlocked: highSpeed,
                isNaturalSpeedVariationEnabled: naturalVariation
            )
        } else {
            validatedSpeeds = nil
        }

        let validatedRandomization: LocationRandomizationPreferences?
        if let rawRandomization = raw.locationRandomization {
            let isEnabled = rawRandomization.isEnabled ?? false
            let radius = rawRandomization.radiusMetres
                ?? LocationRandomizationPreferences.defaultRadiusMetres
            guard radius.isFinite, LocationRandomizationPreferences.radiusRange.contains(radius) else {
                throw BackupCodecError.invalidLocationRandomizationRadius(radius)
            }
            validatedRandomization = LocationRandomizationPreferences(
                isEnabled: isEnabled,
                radiusMetres: radius
            )
        } else {
            validatedRandomization = nil
        }

        let validatedCellularShortcut: CellularShortcutPreferences?
        if let rawShortcut = raw.cellularShortcut {
            let isEnabled = rawShortcut.isEnabled ?? false
            let rawName = rawShortcut.shortcutName ?? CellularShortcutPreferences.defaultShortcutName
            guard CellularShortcutPreferences.isValidShortcutName(rawName) else {
                throw BackupCodecError.invalidCellularShortcutName(rawName)
            }
            validatedCellularShortcut = CellularShortcutPreferences(
                isEnabled: isEnabled,
                shortcutName: rawName,
                autoRestoreWhenReady: rawShortcut.autoRestoreWhenReady ?? false,
                readyFeedbackEnabled: rawShortcut.readyFeedbackEnabled ?? true
            )
        } else {
            validatedCellularShortcut = nil
        }

        let backup = RoamControlBackup(
            schemaVersion: raw.schemaVersion,
            createdAt: raw.createdAt,
            favourites: raw.favourites,
            history: raw.history,
            appearanceRawValue: raw.appearanceRawValue,
            mapDisplayStyleRawValue: raw.mapDisplayStyleRawValue,
            routeUnitRawValue: raw.routeUnitRawValue,
            locationCompatibilityRawValue: raw.locationCompatibilityRawValue,
            movementSpeeds: validatedSpeeds,
            locationRandomization: validatedRandomization,
            cellularShortcut: validatedCellularShortcut,
            languageCode: raw.languageCode
        )

        try validate(backup)
        return backup
    }

    /// Validates all structural, schema, enum, coordinate, and speed invariants.
    static func validate(_ backup: RoamControlBackup) throws {
        let supportedRange =
            RoamControlBackup.minimumSupportedSchemaVersion...RoamControlBackup.maximumSupportedSchemaVersion
        guard supportedRange.contains(backup.schemaVersion) else {
            throw BackupCodecError.unsupportedSchemaVersion(backup.schemaVersion)
        }

        guard RoamControlBackup.validAppearanceRawValues.contains(backup.appearanceRawValue) else {
            throw BackupCodecError.invalidAppearance(backup.appearanceRawValue)
        }

        guard RoamControlBackup.validMapDisplayStyleRawValues.contains(backup.mapDisplayStyleRawValue) else {
            throw BackupCodecError.invalidMapDisplayStyle(backup.mapDisplayStyleRawValue)
        }

        if let routeUnit = backup.routeUnitRawValue,
           RouteUnitPreference(rawValue: routeUnit) == nil
        {
            throw BackupCodecError.invalidRouteUnit(routeUnit)
        }

        if let compatibility = backup.locationCompatibilityRawValue,
           LocationCompatibilityMode(rawValue: compatibility) == nil
        {
            throw BackupCodecError.invalidLocationCompatibility(compatibility)
        }

        if let languageCode = backup.languageCode,
           AppLanguage(rawValue: languageCode) == nil
        {
            throw BackupCodecError.invalidLanguageCode(languageCode)
        }

        for (index, location) in backup.favourites.enumerated() {
            if !location.hasValidCoordinate || !location.hasValidCoordinateSource {
                throw BackupCodecError.invalidLocationCoordinate(section: "favourites", index: index)
            }
        }

        for (index, location) in backup.history.enumerated() {
            if !location.hasValidCoordinate || !location.hasValidCoordinateSource {
                throw BackupCodecError.invalidLocationCoordinate(section: "history", index: index)
            }
        }

        if let speeds = backup.movementSpeeds {
            for mode in RouteMovementMode.allCases {
                let speed = speeds.speed(for: mode)
                guard speed.isFinite, mode.speedRange(highSpeedUnlocked: speeds.isHighSpeedUnlocked).contains(speed) else {
                    throw BackupCodecError.invalidMovementSpeed(mode: mode, value: speed)
                }
            }
        }

        if let randomization = backup.locationRandomization {
            guard randomization.radiusMetres.isFinite,
                  LocationRandomizationPreferences.radiusRange.contains(randomization.radiusMetres)
            else {
                throw BackupCodecError.invalidLocationRandomizationRadius(randomization.radiusMetres)
            }
        }

        if let shortcut = backup.cellularShortcut {
            guard CellularShortcutPreferences.isValidShortcutName(shortcut.shortcutName) else {
                throw BackupCodecError.invalidCellularShortcutName(shortcut.shortcutName)
            }
        }
    }

    // MARK: - Private Raw Decoding Models

    private struct RawMovementSpeeds: Decodable {
        let walkingSpeedMetresPerSecond: Double?
        let cyclingSpeedMetresPerSecond: Double?
        let drivingSpeedMetresPerSecond: Double?
        let isHighSpeedUnlocked: Bool?
        let isNaturalSpeedVariationEnabled: Bool?
    }

    private struct RawLocationRandomization: Decodable {
        let isEnabled: Bool?
        let radiusMetres: Double?
    }

    private struct RawCellularShortcut: Decodable {
        let isEnabled: Bool?
        let shortcutName: String?
        let autoRestoreWhenReady: Bool?
        let readyFeedbackEnabled: Bool?
    }

    private struct RawBackupPayload: Decodable {
        let schemaVersion: Int
        let createdAt: Date
        let favourites: [BackupLocation]
        let history: [BackupLocation]
        let appearanceRawValue: String
        let mapDisplayStyleRawValue: String
        let routeUnitRawValue: String?
        let locationCompatibilityRawValue: String?
        let movementSpeeds: RawMovementSpeeds?
        let locationRandomization: RawLocationRandomization?
        let cellularShortcut: RawCellularShortcut?
        let languageCode: String?
    }
}
