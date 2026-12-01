import Foundation
import Observation

struct PublishedRelease: Equatable, Sendable {
    let version: String
    let name: String
    let releaseURL: URL

    var canonicalVersion: String {
        VersionComparison.canonicalVersion(from: version)
    }
}

enum ReleaseUpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case updateAvailable(PublishedRelease)
    case current(PublishedRelease)
    case newerLocalBuild(PublishedRelease)
    case noPublishedRelease
    case unavailable
}

struct SemanticVersion: Comparable, Hashable, Sendable {
    enum PrereleaseIdentifier: Comparable, Hashable, Sendable {
        case numeric(Int)
        case alphanumeric(String)

        static func < (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case let (.numeric(left), .numeric(right)):
                left < right
            case let (.alphanumeric(left), .alphanumeric(right)):
                left < right
            case (.numeric, .alphanumeric):
                true
            case (.alphanumeric, .numeric):
                false
            }
        }

        var rawString: String {
            switch self {
            case .numeric(let value): String(value)
            case .alphanumeric(let value): value
            }
        }
    }

    let core: [Int]
    let prerelease: [PrereleaseIdentifier]
    let postReleaseRevision: Int

    var major: Int { core.count > 0 ? core[0] : 0 }
    var minor: Int { core.count > 1 ? core[1] : 0 }
    var patch: Int { core.count > 2 ? core[2] : 0 }

    var canonicalString: String {
        let baseCore = core.count >= 3 ? core : core + Array(repeating: 0, count: 3 - core.count)
        let coreText = baseCore.map(String.init).joined(separator: ".")
        if !prerelease.isEmpty {
            return "\(coreText)-\(prerelease.map(\.rawString).joined(separator: "."))"
        }
        if postReleaseRevision > 0 {
            return "\(coreText)-\(postReleaseRevision)"
        }
        return coreText
    }

    init?(parsing rawValue: String) {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        // Strip trailing parenthetical or space-separated metadata such as "0.9.9 (Build 105)".
        if let spaceIndex = value.firstIndex(where: \.isWhitespace) {
            value = String(value[..<spaceIndex])
        }

        // Strip optional leading "v" or "V" when followed by a digit.
        if (value.hasPrefix("v") || value.hasPrefix("V")),
           let next = value.dropFirst().first,
           next.isNumber
        {
            value.removeFirst()
        }

        // Strip standard SemVer build metadata (+...).
        if let plusIndex = value.firstIndex(of: "+") {
            value = String(value[..<plusIndex])
        }

        let coreString: String
        var suffixString: String?
        if let hyphenIndex = value.firstIndex(of: "-") {
            coreString = String(value[..<hyphenIndex])
            let remainder = String(value[value.index(after: hyphenIndex)...])
            suffixString = remainder.isEmpty ? nil : remainder
        } else {
            coreString = value
        }

        let rawCoreParts = coreString.split(separator: ".", omittingEmptySubsequences: false)
        guard !rawCoreParts.isEmpty else { return nil }
        var parsedCore: [Int] = []
        parsedCore.reserveCapacity(rawCoreParts.count)
        for part in rawCoreParts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let number = Int(part) else {
                return nil
            }
            parsedCore.append(number)
        }

        // Normalize trailing zeros past patch so 0.9 == 0.9.0 and 0.9.9.0 == 0.9.9.
        while parsedCore.count > 3, parsedCore.last == 0 {
            parsedCore.removeLast()
        }
        while parsedCore.count < 3 {
            parsedCore.append(0)
        }

        var parsedPrerelease: [PrereleaseIdentifier] = []
        var parsedRevision = 0
        if var suffix = suffixString {
            // Treat "-build.105", "-build105", or "-build-105" as build metadata rather than a prerelease.
            suffix = Self.strippingBuildSuffix(from: suffix)
            if !suffix.isEmpty {
                if suffix.allSatisfy(\.isNumber), let revisionNumber = Int(suffix), revisionNumber > 0 {
                    // Pure numeric hyphen suffixes such as "0.9.11-1" or "0.9.11-2" denote
                    // post-release bugfix/enhancement revisions newer than "0.9.11".
                    parsedRevision = revisionNumber
                } else {
                    for rawIdentifier in suffix.split(separator: ".") where !rawIdentifier.isEmpty {
                        let text = String(rawIdentifier)
                        if text.allSatisfy(\.isNumber), let number = Int(text) {
                            parsedPrerelease.append(.numeric(number))
                        } else {
                            parsedPrerelease.append(.alphanumeric(text.lowercased()))
                        }
                    }
                }
            }
        }

        self.core = parsedCore
        self.prerelease = parsedPrerelease
        self.postReleaseRevision = parsedRevision
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let coreLength = max(lhs.core.count, rhs.core.count)
        for index in 0..<coreLength {
            let left = index < lhs.core.count ? lhs.core[index] : 0
            let right = index < rhs.core.count ? rhs.core[index] : 0
            if left != right { return left < right }
        }

        switch (lhs.prerelease.isEmpty, rhs.prerelease.isEmpty) {
        case (true, true):
            return lhs.postReleaseRevision < rhs.postReleaseRevision
        case (true, false):
            // Stable release has higher precedence than a prerelease of the same core version.
            return false
        case (false, true):
            return true
        case (false, false):
            let count = min(lhs.prerelease.count, rhs.prerelease.count)
            for index in 0..<count {
                if lhs.prerelease[index] != rhs.prerelease[index] {
                    return lhs.prerelease[index] < rhs.prerelease[index]
                }
            }
            return lhs.prerelease.count < rhs.prerelease.count
        }
    }

    private static func strippingBuildSuffix(from suffix: String) -> String {
        let lowercased = suffix.lowercased()
        if isBuildMetadataToken(lowercased) {
            return ""
        }
        // Handle trailing "-build.105" appended after a prerelease, e.g. "beta.1-build.53".
        if let range = lowercased.range(of: "-build") {
            let candidate = String(lowercased[lowercased.index(after: range.lowerBound)...])
            if isBuildMetadataToken(candidate) {
                return String(suffix[..<range.lowerBound])
            }
        }
        return suffix
    }

    private static func isBuildMetadataToken(_ token: String) -> Bool {
        guard token.hasPrefix("build") else { return false }
        let remainder = token.dropFirst("build".count)
        if remainder.isEmpty { return true }
        let trimmed: Substring
        if remainder.first == "." || remainder.first == "-" {
            trimmed = remainder.dropFirst()
        } else {
            trimmed = remainder
        }
        return !trimmed.isEmpty && trimmed.allSatisfy(\.isNumber)
    }
}

enum VersionComparison {
    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if let left = SemanticVersion(parsing: lhs), let right = SemanticVersion(parsing: rhs) {
            if left < right { return .orderedAscending }
            if right < left { return .orderedDescending }
            return .orderedSame
        }

        let left = fallbackComponents(from: lhs)
        let right = fallbackComponents(from: rhs)
        let length = max(left.count, right.count)
        for index in 0..<length {
            let leftValue = index < left.count ? left[index] : 0
            let rightValue = index < right.count ? right[index] : 0
            if leftValue != rightValue {
                return leftValue < rightValue ? .orderedAscending : .orderedDescending
            }
        }
        return .orderedSame
    }

    static func isRemoteVersionNewer(_ remoteVersion: String, than localVersion: String) -> Bool {
        compare(remoteVersion, localVersion) == .orderedDescending
    }

    static func canonicalVersion(from value: String) -> String {
        if let parsed = SemanticVersion(parsing: value) {
            return parsed.canonicalString
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fallbackComponents(from value: String) -> [Int] {
        value
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
    }
}

struct ReleaseUpdateChecker: Sendable {
    static let defaultReleasesURL = URL(
        string: "https://api.github.com/repos/xinghaix/Roam-Control/releases"
    )!

    let releasesURL: URL

    init(releasesURL: URL = defaultReleasesURL) {
        self.releasesURL = releasesURL
    }

    func latestRelease(using session: URLSession = .shared) async throws -> PublishedRelease {
        var request = URLRequest(url: releasesURL)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw ReleaseUpdateCheckError.unavailable
        }
        guard response.statusCode == 200 else {
            throw response.statusCode == 404
                ? ReleaseUpdateCheckError.noPublishedRelease
                : ReleaseUpdateCheckError.unavailable
        }

        return try Self.selectLatestStableRelease(from: data)
    }

    static func selectLatestStableRelease(from data: Data) throws -> PublishedRelease {
        let releases: [GitHubRelease]
        do {
            releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        } catch {
            throw ReleaseUpdateCheckError.unavailable
        }

        let stableCandidates: [PublishedRelease] = releases.compactMap { release in
            guard !release.draft, !release.prerelease else { return nil }
            let tag = release.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty, let releaseURL = URL(string: release.htmlURL) else { return nil }
            let trimmedName = release.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (trimmedName?.isEmpty == false) ? trimmedName! : tag
            return PublishedRelease(version: tag, name: displayName, releaseURL: releaseURL)
        }

        guard var best = stableCandidates.first else {
            throw ReleaseUpdateCheckError.noPublishedRelease
        }

        for candidate in stableCandidates.dropFirst() {
            if VersionComparison.isRemoteVersionNewer(candidate.version, than: best.version) {
                best = candidate
            }
        }

        return best
    }

    static func evaluate(
        remoteRelease: PublishedRelease,
        localVersion: String
    ) -> ReleaseUpdateStatus {
        switch VersionComparison.compare(remoteRelease.version, localVersion) {
        case .orderedDescending:
            .updateAvailable(remoteRelease)
        case .orderedAscending:
            .newerLocalBuild(remoteRelease)
        case .orderedSame:
            .current(remoteRelease)
        }
    }

    private struct GitHubRelease: Decodable {
        let tagName: String
        let name: String?
        let htmlURL: String
        let draft: Bool
        let prerelease: Bool

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case htmlURL = "html_url"
            case draft
            case prerelease
        }
    }
}

enum ReleaseUpdateCheckError: Error, Equatable, Sendable {
    case noPublishedRelease
    case unavailable
}

@MainActor
@Observable
final class ReleaseUpdateCoordinator {
    nonisolated static let lastAutomaticCheckDateKey = "releaseUpdateLastAutomaticCheckDate"
    nonisolated static let dismissedVersionKey = "releaseUpdateDismissedVersion"
    nonisolated static let defaultAutomaticCheckCooldown: TimeInterval = 6 * 60 * 60

    private(set) var status: ReleaseUpdateStatus = .idle
    private(set) var pendingAutomaticUpdate: PublishedRelease?

    private let preferences: UserDefaults
    private let automaticCheckCooldown: TimeInterval
    private let fetcher: @Sendable () async throws -> PublishedRelease
    private let localVersionProvider: () -> String
    private var isAutomaticCheckInFlight = false

    init(
        checker: ReleaseUpdateChecker = ReleaseUpdateChecker(),
        preferences: UserDefaults = .standard,
        automaticCheckCooldown: TimeInterval = defaultAutomaticCheckCooldown,
        localVersionProvider: @escaping () -> String = {
            if let releaseVersion = (Bundle.main.object(forInfoDictionaryKey: "RoamControlReleaseVersion") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !releaseVersion.isEmpty
            {
                return releaseVersion
            }
            return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        },
        fetcher: (@Sendable () async throws -> PublishedRelease)? = nil
    ) {
        self.preferences = preferences
        self.automaticCheckCooldown = automaticCheckCooldown
        self.localVersionProvider = localVersionProvider
        self.fetcher = fetcher ?? { try await checker.latestRelease() }
    }

    var lastAutomaticCheckDate: Date? {
        guard preferences.object(forKey: Self.lastAutomaticCheckDateKey) != nil else {
            return nil
        }
        return Date(timeIntervalSince1970: preferences.double(forKey: Self.lastAutomaticCheckDateKey))
    }

    var dismissedVersion: String? {
        let stored = preferences.string(forKey: Self.dismissedVersionKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stored?.isEmpty == false) ? stored : nil
    }

    func shouldPerformAutomaticCheck(now: Date = .now) -> Bool {
        guard let lastDate = lastAutomaticCheckDate else { return true }
        return now.timeIntervalSince(lastDate) >= automaticCheckCooldown
    }

    func isVersionDismissed(_ version: String) -> Bool {
        guard let dismissedVersion else { return false }
        return !VersionComparison.isRemoteVersionNewer(version, than: dismissedVersion)
    }

    func dismissUpdate(_ release: PublishedRelease) {
        preferences.set(release.canonicalVersion, forKey: Self.dismissedVersionKey)
        if pendingAutomaticUpdate?.canonicalVersion == release.canonicalVersion {
            pendingAutomaticUpdate = nil
        }
    }

    func checkAutomaticallyIfNeeded(now: Date = .now) async {
        guard !isAutomaticCheckInFlight, status != .checking else { return }
        guard shouldPerformAutomaticCheck(now: now) else { return }

        isAutomaticCheckInFlight = true
        preferences.set(now.timeIntervalSince1970, forKey: Self.lastAutomaticCheckDateKey)
        defer { isAutomaticCheckInFlight = false }

        do {
            let release = try await fetcher()
            let evaluated = ReleaseUpdateChecker.evaluate(
                remoteRelease: release,
                localVersion: localVersionProvider()
            )
            status = evaluated
            if case .updateAvailable(let available) = evaluated,
               !isVersionDismissed(available.version)
            {
                pendingAutomaticUpdate = available
            } else {
                pendingAutomaticUpdate = nil
            }
        } catch ReleaseUpdateCheckError.noPublishedRelease {
            pendingAutomaticUpdate = nil
            if status == .idle {
                status = .noPublishedRelease
            }
        } catch {
            // Keep automatic checks quiet when offline or temporarily unreachable.
        }
    }

    func checkManually() async {
        guard status != .checking else { return }
        status = .checking

        do {
            let release = try await fetcher()
            let evaluated = ReleaseUpdateChecker.evaluate(
                remoteRelease: release,
                localVersion: localVersionProvider()
            )
            status = evaluated
            if case .updateAvailable(let available) = evaluated,
               !isVersionDismissed(available.version)
            {
                pendingAutomaticUpdate = available
            } else {
                pendingAutomaticUpdate = nil
            }
        } catch ReleaseUpdateCheckError.noPublishedRelease {
            pendingAutomaticUpdate = nil
            status = .noPublishedRelease
        } catch {
            status = .unavailable
        }
    }

    func reset() {
        status = .idle
        pendingAutomaticUpdate = nil
        preferences.removeObject(forKey: Self.lastAutomaticCheckDateKey)
        preferences.removeObject(forKey: Self.dismissedVersionKey)
    }
}
