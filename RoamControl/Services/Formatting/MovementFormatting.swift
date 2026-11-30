import Foundation

/// User-selectable distance and speed unit system for routes and joystick movement.
enum RouteUnitPreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case miles
    case kilometres

    var id: Self { self }

    var title: String {
        switch self {
        case .miles:
            "Miles"
        case .kilometres:
            "Kilometres"
        }
    }

    var localizedTitle: String {
        AppLocalization.string(title)
    }

    var titleKey: String {
        switch self {
        case .miles:
            "units.route.miles"
        case .kilometres:
            "units.route.kilometres"
        }
    }

    var distanceUnitSymbol: String {
        switch self {
        case .miles:
            "mi"
        case .kilometres:
            "km"
        }
    }

    var shortDistanceUnitSymbol: String {
        switch self {
        case .miles:
            "yd"
        case .kilometres:
            "m"
        }
    }

    var speedUnitSymbol: String {
        switch self {
        case .miles:
            "mph"
        case .kilometres:
            "km/h"
        }
    }

    var localizedSpeedUnitSymbol: String {
        AppLocalization.string(speedUnitSymbol)
    }

    /// Selects Miles for US/UK measurement systems and Kilometres elsewhere.
    static func defaultForLocale(_ locale: Locale = .current) -> RouteUnitPreference {
        switch locale.measurementSystem {
        case .us, .uk:
            .miles
        default:
            .kilometres
        }
    }
}

/// Locale-aware formatting and unit conversion for movement distances, speeds,
/// and route ETAs.
enum MovementFormatting: Sendable {
    static let metresPerMile = 1609.344
    static let metresPerYard = 0.9144
    static let imperialMilesThresholdMiles = 0.25
    static let imperialMilesThresholdMetres = imperialMilesThresholdMiles * metresPerMile
    static let metresPerKilometre = 1000.0
    static let mphPerMetrePerSecond = 3600.0 / metresPerMile
    static let kmhPerMetrePerSecond = 3.6

    /// Formats a distance in metres according to Roam Control's unit thresholds:
    /// - `.miles`: `< 0.25 mi` displays yards (`yd`); `>= 0.25 mi` displays miles (`mi`).
    /// - `.kilometres`: `< 1 km` displays metres (`m`); `>= 1 km` displays kilometres (`km`).
    static func formatDistance(
        _ metres: Double,
        unit: RouteUnitPreference,
        locale: Locale = .current
    ) -> String {
        let clampedMetres = (metres.isFinite && metres > 0) ? metres : 0
        let language = AppLanguage.match(languageIdentifier: locale.identifier)

        switch unit {
        case .miles:
            let miles = clampedMetres / metresPerMile
            if miles < imperialMilesThresholdMiles {
                let yards = (clampedMetres / metresPerYard).rounded()
                let formatted = formatNumber(yards, minFractionDigits: 0, maxFractionDigits: 0, locale: locale)
                let symbol = AppLocalization.string("yd", language: language)
                return "\(formatted) \(symbol)"
            }

            let formatted: String
            if miles < 1.0 {
                formatted = formatNumber(miles, minFractionDigits: 2, maxFractionDigits: 2, locale: locale)
            } else if miles < 100.0 {
                formatted = formatNumber(miles, minFractionDigits: 1, maxFractionDigits: 1, locale: locale)
            } else {
                formatted = formatNumber(miles.rounded(), minFractionDigits: 0, maxFractionDigits: 0, locale: locale)
            }
            let symbol = AppLocalization.string("mi", language: language)
            return "\(formatted) \(symbol)"

        case .kilometres:
            if clampedMetres < metresPerKilometre {
                let wholeMetres = clampedMetres.rounded()
                // Guard boundary rounding (e.g. 999.6m -> 1.0 km instead of "1,000 m")
                if wholeMetres >= metresPerKilometre {
                    let formatted = formatNumber(1.0, minFractionDigits: 1, maxFractionDigits: 1, locale: locale)
                    let symbol = AppLocalization.string("km", language: language)
                    return "\(formatted) \(symbol)"
                }
                let formatted = formatNumber(wholeMetres, minFractionDigits: 0, maxFractionDigits: 0, locale: locale)
                let symbol = AppLocalization.string("m", language: language)
                return "\(formatted) \(symbol)"
            }

            let kilometres = clampedMetres / metresPerKilometre
            let formatted: String
            if kilometres < 100.0 {
                formatted = formatNumber(kilometres, minFractionDigits: 1, maxFractionDigits: 1, locale: locale)
            } else {
                formatted = formatNumber(kilometres.rounded(), minFractionDigits: 0, maxFractionDigits: 0, locale: locale)
            }
            let symbol = AppLocalization.string("km", language: language)
            return "\(formatted) \(symbol)"
        }
    }

    /// Formats a speed in metres per second as `mph` or `km/h` using locale-appropriate decimals.
    static func formatSpeed(
        _ metresPerSecond: Double,
        unit: RouteUnitPreference,
        locale: Locale = .current
    ) -> String {
        let displayValue = convertSpeedToDisplay(metresPerSecond, unit: unit)
        let language = AppLanguage.match(languageIdentifier: locale.identifier)
        let formatted: String
        if displayValue < 10.0 {
            formatted = formatNumber(displayValue, minFractionDigits: 1, maxFractionDigits: 1, locale: locale)
        } else {
            formatted = formatNumber(displayValue.rounded(), minFractionDigits: 0, maxFractionDigits: 0, locale: locale)
        }
        let symbol = AppLocalization.string(unit.speedUnitSymbol, language: language)
        return "\(formatted) \(symbol)"
    }

    /// Converts speed from internal metres/second to display units (`mph` or `km/h`).
    static func convertSpeedToDisplay(_ metresPerSecond: Double, unit: RouteUnitPreference) -> Double {
        let sanitized = (metresPerSecond.isFinite && metresPerSecond > 0) ? metresPerSecond : 0
        switch unit {
        case .miles:
            return sanitized * mphPerMetrePerSecond
        case .kilometres:
            return sanitized * kmhPerMetrePerSecond
        }
    }

    /// Converts speed from display units (`mph` or `km/h`) back to internal metres/second.
    static func convertSpeedFromDisplay(_ displaySpeed: Double, unit: RouteUnitPreference) -> Double {
        let sanitized = (displaySpeed.isFinite && displaySpeed > 0) ? displaySpeed : 0
        switch unit {
        case .miles:
            return sanitized / mphPerMetrePerSecond
        case .kilometres:
            return sanitized / kmhPerMetrePerSecond
        }
    }

    /// Formats an estimated duration in seconds into a concise, readable string
    /// (e.g. `"0s"`, `"45s"`, `"3m 20s"`, `"12m"`, `"1h 15m"`).
    static func formatDuration(_ seconds: TimeInterval, language: AppLanguage? = nil) -> String {
        guard seconds.isFinite, seconds > 0 else {
            return AppLocalization.format("%llds", language: language, 0)
        }

        let totalSeconds = Int(seconds.rounded())
        if totalSeconds < 60 {
            return AppLocalization.format("%llds", language: language, totalSeconds)
        }

        let totalMinutes = totalSeconds / 60
        let remainingSeconds = totalSeconds % 60

        if totalMinutes < 60 {
            if totalMinutes < 10, remainingSeconds > 0 {
                return AppLocalization.format("%lldm %llds", language: language, totalMinutes, remainingSeconds)
            }
            return AppLocalization.format("%lldm", language: language, totalMinutes)
        }

        let hours = totalMinutes / 60
        let remainingMinutes = totalMinutes % 60
        if remainingMinutes == 0 {
            return AppLocalization.format("%lldh", language: language, hours)
        }
        return AppLocalization.format("%lldh %lldm", language: language, hours, remainingMinutes)
    }

    // MARK: - Private Formatting Helper

    private static func formatNumber(
        _ value: Double,
        minFractionDigits: Int,
        maxFractionDigits: Int,
        locale: Locale
    ) -> String {
        value.formatted(
            FloatingPointFormatStyle<Double>(locale: locale)
                .precision(.fractionLength(minFractionDigits...maxFractionDigits))
        )
    }
}
