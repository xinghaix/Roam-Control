import Foundation

/// Supported interface languages for Roam Control (0.9.9), including Simplified
/// Chinese as a first-class option, full Simplified vs. Traditional Chinese
/// distinction, and right-to-left (Hebrew and Arabic) layout support.
enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case hebrew = "he"
    case arabic = "ar"
    case japanese = "ja"
    case vietnamese = "vi"
    case french = "fr"
    case german = "de"
    case spanish = "es"

    var id: Self { self }

    /// The ten explicit interface languages excluding `.system`.
    static var explicitLanguages: [AppLanguage] {
        allCases.filter { $0 != .system }
    }

    /// English display title shown as the primary row label in the language picker.
    var englishTitle: String {
        switch self {
        case .system:
            "System Default"
        case .english:
            "English"
        case .simplifiedChinese:
            "Simplified Chinese"
        case .traditionalChinese:
            "Traditional Chinese"
        case .hebrew:
            "Hebrew"
        case .arabic:
            "Arabic"
        case .japanese:
            "Japanese"
        case .vietnamese:
            "Vietnamese"
        case .french:
            "French"
        case .german:
            "German"
        case .spanish:
            "Spanish"
        }
    }

    /// Native-language subtitle shown alongside `englishTitle` in the language picker.
    var nativeSubtitle: String {
        switch self {
        case .system:
            "Follow Device Language"
        case .english:
            "English"
        case .simplifiedChinese:
            "简体中文"
        case .traditionalChinese:
            "繁體中文"
        case .hebrew:
            "עברית"
        case .arabic:
            "العربية"
        case .japanese:
            "日本語"
        case .vietnamese:
            "Tiếng Việt"
        case .french:
            "Français"
        case .german:
            "Deutsch"
        case .spanish:
            "Español"
        }
    }

    /// Display title localized into the active interface language.
    var localizedTitle: String {
        AppLocalization.string(englishTitle)
    }

    /// Subtitle localized for `.system`, or the native autonym for explicit languages.
    var localizedSubtitle: String {
        switch self {
        case .system:
            AppLocalization.string("Follow Device Language")
        default:
            nativeSubtitle
        }
    }

    /// Canonical BCP-47 locale identifier for explicit languages, or `nil` for `.system`.
    var localeIdentifier: String? {
        switch self {
        case .system:
            nil
        default:
            rawValue
        }
    }

    /// True for explicit right-to-left languages (Hebrew and Arabic).
    /// For `.system`, call `resolvedIsRightToLeft(systemPreferredLanguages:)`.
    var isRightToLeft: Bool {
        switch self {
        case .hebrew, .arabic:
            true
        default:
            false
        }
    }

    /// Resolves `.system` against a list of BCP-47 system preferred language
    /// identifiers, preserving Simplified vs. Traditional Chinese script and
    /// region distinctions (`zh-Hans`, `zh-CN`, `zh-SG` vs `zh-Hant`, `zh-TW`,
    /// `zh-HK`, `zh-MO`), falling back to `.english`.
    func resolvedLanguage(
        systemPreferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        guard self == .system else {
            return self
        }

        for preferred in systemPreferredLanguages {
            if let matched = Self.match(languageIdentifier: preferred) {
                return matched
            }
        }
        return .english
    }

    /// Returns the concrete `Locale` to apply in SwiftUI for immediate,
    /// restart-free language switching.
    func resolvedLocale(
        systemPreferredLanguages: [String] = Locale.preferredLanguages
    ) -> Locale {
        let resolved = resolvedLanguage(systemPreferredLanguages: systemPreferredLanguages)
        return Locale(identifier: resolved.localeIdentifier ?? "en")
    }

    /// Returns whether the resolved UI layout direction is right-to-left.
    func resolvedIsRightToLeft(
        systemPreferredLanguages: [String] = Locale.preferredLanguages
    ) -> Bool {
        resolvedLanguage(systemPreferredLanguages: systemPreferredLanguages).isRightToLeft
    }

    /// Matches a BCP-47 or legacy locale tag (e.g. `"zh-Hans-CN"`, `"zh_TW"`,
    /// `"he-IL"`, `"iw"`, `"ar-SA"`, `"fr-CA"`) to a supported concrete language.
    static func match(languageIdentifier: String) -> AppLanguage? {
        let normalized = languageIdentifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()

        guard !normalized.isEmpty else { return nil }

        let subtags = normalized.split(separator: "-").map(String.init)
        guard let primary = subtags.first else { return nil }

        switch primary {
        case "zh":
            if subtags.contains("hant")
                || subtags.contains("tw")
                || subtags.contains("hk")
                || subtags.contains("mo")
            {
                return .traditionalChinese
            }
            return .simplifiedChinese

        case "en":
            return .english
        case "he", "iw":
            return .hebrew
        case "ar":
            return .arabic
        case "ja":
            return .japanese
        case "vi":
            return .vietnamese
        case "fr":
            return .french
        case "de":
            return .german
        case "es":
            return .spanish
        default:
            return nil
        }
    }
}

/// Unicode Bidirectional Algorithm (UBA) isolation helpers so technical strings
/// (coordinates, pairing PINs, certificate fingerprints, URLs) stay left-to-right
/// when embedded inside Hebrew or Arabic RTL sentences.
enum BiDiIsolation: Sendable {
    /// Unicode Left-to-Right Isolate (`U+2066`).
    static let leftToRightIsolate = "\u{2066}"
    /// Unicode Pop Directional Isolate (`U+2069`).
    static let popDirectionalIsolate = "\u{2069}"

    /// Wraps `text` with Unicode LRI (`\u{2066}`) and PDI (`\u{2069}`) so RTL
    /// contexts cannot reorder negative signs, punctuation, or digit groups.
    static func isolateLTR(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        if text.hasPrefix(leftToRightIsolate), text.hasSuffix(popDirectionalIsolate) {
            return text
        }
        return "\(leftToRightIsolate)\(text)\(popDirectionalIsolate)"
    }

    /// Formats a latitude/longitude pair with POSIX decimal dots and LTR isolation.
    static func isolateCoordinate(
        latitude: Double,
        longitude: Double,
        decimalPlaces: Int = 5
    ) -> String {
        let digits = max(0, min(decimalPlaces, 8))
        let posix = Locale(identifier: "en_US_POSIX")
        let formatted = String(
            format: "%.\(digits)f, %.\(digits)f",
            locale: posix,
            latitude,
            longitude
        )
        return isolateLTR(formatted)
    }

    /// Isolates a pairing PIN (e.g. `"123456"` or `"123 456"`) in LTR order.
    static func isolatePairingPIN(_ pin: String) -> String {
        isolateLTR(pin)
    }

    /// Isolates a hex fingerprint or identifier in LTR order.
    static func isolateFingerprint(_ fingerprint: String) -> String {
        isolateLTR(fingerprint)
    }

    /// Isolates a URL string in LTR order.
    static func isolateURL(_ url: URL) -> String {
        isolateLTR(url.absoluteString)
    }
}

/// Fast, thread-safe bundle-backed localization lookup that accurately resolves
/// exact `.lproj` bundles inside `Bundle.main` (distinguishing `zh-Hans` vs `zh-Hant`)
/// so dynamic `String` properties, ViewModels, Models, Coordinators, error descriptions,
/// and notifications update immediately without restarting the app.
enum AppLocalization: Sendable {
    static let preferenceKey = "appLanguagePreference"

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var activeLanguage: AppLanguage
        var bundleCache: [String: Bundle] = [:]

        init() {
            if let raw = UserDefaults.standard.string(forKey: AppLocalization.preferenceKey),
               let saved = AppLanguage(rawValue: raw)
            {
                self.activeLanguage = saved
            } else {
                self.activeLanguage = .system
            }
        }
    }

    private static let state = State()

    /// Currently active user-selected language preference (`.system` or explicit).
    static var activeLanguage: AppLanguage {
        state.lock.withLock { state.activeLanguage }
    }

    /// Updates the active language immediately so all dynamic string lookups reflect
    /// the new language before SwiftUI re-renders.
    static func setActiveLanguage(_ language: AppLanguage) {
        state.lock.withLock {
            state.activeLanguage = language
        }
    }

    /// Concrete resolved language (never `.system`).
    static var resolvedLanguage: AppLanguage {
        activeLanguage.resolvedLanguage()
    }

    /// Concrete resolved `Locale` matching `activeLanguage`.
    static var resolvedLocale: Locale {
        activeLanguage.resolvedLocale()
    }

    /// Resolves the exact `.lproj` bundle inside `baseBundle` for `language`,
    /// accurately distinguishing `zh-Hans` from `zh-Hant`.
    static func bundle(
        for language: AppLanguage? = nil,
        in baseBundle: Bundle = .main
    ) -> Bundle {
        let effective = (language ?? activeLanguage).resolvedLanguage()
        let code = effective.localeIdentifier ?? "en"

        if baseBundle === Bundle.main,
           let cached = state.lock.withLock({ state.bundleCache[code] })
        {
            return cached
        }

        let resolved = resolveLprojBundle(code: code, in: baseBundle)
        if baseBundle === Bundle.main {
            state.lock.withLock {
                state.bundleCache[code] = resolved
            }
        }
        return resolved
    }

    private static func resolveLprojBundle(code: String, in baseBundle: Bundle) -> Bundle {
        let candidates: [String]
        switch code {
        case "zh-Hans":
            candidates = ["zh-Hans", "zh_Hans", "zh-CN"]
        case "zh-Hant":
            candidates = ["zh-Hant", "zh_Hant", "zh-TW"]
        case "he":
            candidates = ["he", "iw"]
        default:
            candidates = [code, code.lowercased()]
        }

        for candidate in candidates {
            if let path = baseBundle.path(forResource: candidate, ofType: "lproj"),
               let lprojBundle = Bundle(path: path)
            {
                return lprojBundle
            }
        }

        if code != "en",
           let englishPath = baseBundle.path(forResource: "en", ofType: "lproj"),
           let englishBundle = Bundle(path: englishPath)
        {
            return englishBundle
        }

        return baseBundle
    }

    /// Looks up a localized string for `key` in the resolved `.lproj` bundle.
    /// Returns `defaultValue ?? key` when no `.lproj` bundle or entry exists.
    static func string(
        _ key: String,
        defaultValue: String? = nil,
        language: AppLanguage? = nil,
        table: String? = nil,
        comment: String = ""
    ) -> String {
        _ = comment
        let targetBundle = bundle(for: language)
        let fallback = defaultValue ?? key
        return targetBundle.localizedString(forKey: key, value: fallback, table: table)
    }

    /// Formats a localized format template using the active language's resolved `Locale`.
    static func format(
        _ key: String,
        language: AppLanguage? = nil,
        table: String? = nil,
        _ arguments: any CVarArg...
    ) -> String {
        let effective = (language ?? activeLanguage).resolvedLanguage()
        let template = string(key, language: effective, table: table)
        return String(format: template, locale: effective.resolvedLocale(), arguments: arguments)
    }
}
