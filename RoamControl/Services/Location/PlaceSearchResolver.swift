import MapKit

struct PlaceItemMetadata: Equatable, Sendable {
    let name: String?
    let shortAddress: String?
    let cityWithContext: String?
    let fullAddress: String?
    let hasPointOfInterestCategory: Bool

    init(
        name: String?,
        shortAddress: String?,
        cityWithContext: String?,
        fullAddress: String?,
        hasPointOfInterestCategory: Bool = false
    ) {
        self.name = name
        self.shortAddress = shortAddress
        self.cityWithContext = cityWithContext
        self.fullAddress = fullAddress
        self.hasPointOfInterestCategory = hasPointOfInterestCategory
    }

    init(mapItem: MKMapItem) {
        self.init(
            name: mapItem.name,
            shortAddress: mapItem.address?.shortAddress,
            cityWithContext: mapItem.addressRepresentations?.cityWithContext,
            fullAddress: mapItem.address?.fullAddress,
            hasPointOfInterestCategory: mapItem.pointOfInterestCategory != nil
        )
    }
}

enum PlaceSearchOrigin: Equatable, Sendable {
    case completion(title: String, subtitle: String)
    case directQuery(String)
    case mapFeature(title: String)
    case reverseGeocode(fallbackName: String, fallbackDescription: String)
}

struct PlaceResolvedDetails: Equatable, Sendable {
    let name: String
    let subtitle: String
}

enum PlaceSearchResolver {
    private static let trimCharacterSet = CharacterSet.whitespacesAndNewlines.union(
        CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{FEFF}")
    )

    private static let genericNearbySubtitles: Set<String> = [
        "search nearby",
        "buscar cerca",
        "rechercher à proximité",
        "in der nähe suchen",
        "tìm gần đây",
        "搜索附近",
        "搜尋附近",
        "周辺を検索",
        "البحث بالقرب منك",
        "חיפוש בסביבה",
    ]

    static func clean(_ text: String?) -> String {
        text?.trimmingCharacters(in: trimCharacterSet) ?? ""
    }

    static func preferredItemIndex(
        in items: [PlaceItemMetadata],
        origin: PlaceSearchOrigin
    ) -> Int? {
        guard !items.isEmpty else { return nil }

        let desiredTitle: String
        switch origin {
        case .completion(let title, let subtitle):
            let cleanedTitle = clean(title)
            if isGenericNearbySubtitle(clean(subtitle)) || cleanedTitle.isEmpty {
                return 0
            }
            desiredTitle = cleanedTitle
        case .directQuery(let query):
            let cleanedQuery = clean(query)
            guard !cleanedQuery.isEmpty else { return 0 }
            desiredTitle = extractLeadingPlaceName(fromCompositeQuery: cleanedQuery) ?? cleanedQuery
        case .mapFeature(let title):
            let cleanedTitle = clean(title)
            guard !cleanedTitle.isEmpty else { return 0 }
            desiredTitle = cleanedTitle
        case .reverseGeocode:
            return 0
        }

        let firstName = clean(items[0].name)
        if namesMatchOrContain(firstName, desiredTitle) {
            return 0
        }

        let searchWindow = min(items.count, 5)
        for index in 1..<searchWindow {
            let candidateName = clean(items[index].name)
            if candidateName.caseInsensitiveCompare(desiredTitle) == .orderedSame {
                return index
            }
        }

        if !hasStructuredAddress(items[0]) {
            for index in 1..<searchWindow {
                let candidateName = clean(items[index].name)
                if namesMatchOrContain(candidateName, desiredTitle), hasStructuredAddress(items[index]) {
                    return index
                }
            }
        }

        return 0
    }

    static func resolve(
        item: PlaceItemMetadata,
        origin: PlaceSearchOrigin,
        unavailablePlaceholder: String
    ) -> PlaceResolvedDetails {
        let itemName = clean(item.name)
        let shortAddress = clean(item.shortAddress)
        let cityWithContext = clean(item.cityWithContext)
        let fullAddress = clean(item.fullAddress)

        switch origin {
        case .completion(let rawTitle, let rawSubtitle):
            let compTitle = clean(rawTitle)
            let compSubtitle = clean(rawSubtitle)
            let isGenericQuery = isGenericNearbySubtitle(compSubtitle)

            let resolvedName = resolveCompletionName(
                itemName: itemName,
                item: item,
                compTitle: compTitle,
                compSubtitle: compSubtitle,
                isGenericQuery: isGenericQuery
            )

            let resolvedSubtitle = resolveCompletionSubtitle(
                resolvedName: resolvedName,
                itemName: itemName,
                shortAddress: shortAddress,
                cityWithContext: cityWithContext,
                fullAddress: fullAddress,
                compSubtitle: isGenericQuery ? "" : compSubtitle,
                unavailablePlaceholder: unavailablePlaceholder
            )

            return PlaceResolvedDetails(name: resolvedName, subtitle: resolvedSubtitle)

        case .directQuery(let rawQuery):
            let query = clean(rawQuery)
            let resolvedName = resolveDirectQueryName(
                itemName: itemName,
                item: item,
                query: query
            )

            let demotedAddress = (!itemName.isEmpty && itemName.caseInsensitiveCompare(resolvedName) != .orderedSame)
                ? itemName
                : ""
            let resolvedSubtitle = firstDistinctCandidate(
                [shortAddress, cityWithContext, fullAddress, demotedAddress],
                excluding: resolvedName
            ) ?? unavailablePlaceholder

            return PlaceResolvedDetails(name: resolvedName, subtitle: resolvedSubtitle)

        case .mapFeature(let rawTitle):
            let featureTitle = clean(rawTitle)
            let resolvedName = !featureTitle.isEmpty ? featureTitle : itemName
            let demotedAddress = (!itemName.isEmpty && itemName.caseInsensitiveCompare(resolvedName) != .orderedSame)
                ? itemName
                : ""
            let resolvedSubtitle = firstDistinctCandidate(
                [shortAddress, fullAddress, demotedAddress, cityWithContext],
                excluding: resolvedName
            ) ?? unavailablePlaceholder

            return PlaceResolvedDetails(name: resolvedName, subtitle: resolvedSubtitle)

        case .reverseGeocode(let fallbackName, _):
            let cleanedFallbackName = clean(fallbackName)
            let resolvedName = itemName.isEmpty ? cleanedFallbackName : itemName
            let resolvedSubtitle = firstNonEmpty([shortAddress, cityWithContext, fullAddress])
                ?? unavailablePlaceholder
            return PlaceResolvedDetails(name: resolvedName, subtitle: resolvedSubtitle)
        }
    }

    // MARK: - Private Helpers

    private static func hasStructuredAddress(_ item: PlaceItemMetadata) -> Bool {
        !clean(item.shortAddress).isEmpty
            || !clean(item.cityWithContext).isEmpty
            || !clean(item.fullAddress).isEmpty
    }

    private static func isGenericNearbySubtitle(_ subtitle: String) -> Bool {
        guard !subtitle.isEmpty else { return false }
        return genericNearbySubtitles.contains(subtitle.lowercased())
    }

    private static func resolveCompletionName(
        itemName: String,
        item: PlaceItemMetadata,
        compTitle: String,
        compSubtitle: String,
        isGenericQuery: Bool
    ) -> String {
        guard !compTitle.isEmpty else { return itemName }
        guard !itemName.isEmpty else { return compTitle }
        if itemName.caseInsensitiveCompare(compTitle) == .orderedSame {
            return itemName
        }
        if isGenericQuery {
            return itemName
        }

        // Case 1: MapKit degraded to a bare street-address geocode item (empty structured address & no POI category).
        if !hasStructuredAddress(item) && !item.hasPointOfInterestCategory {
            return compTitle
        }

        // Case 2: MapKit returned the street address from the suggestion's subtitle instead of the POI title
        // (for example compTitle = "武汉市和平公园", compSubtitle = "新沟桥街道建设四路3号", itemName = "建设四路3号").
        if !compSubtitle.isEmpty,
           textsOverlap(itemName, compSubtitle),
           !namesMatchOrContain(itemName, compTitle)
        {
            return compTitle
        }

        return itemName
    }

    private static func resolveCompletionSubtitle(
        resolvedName: String,
        itemName: String,
        shortAddress: String,
        cityWithContext: String,
        fullAddress: String,
        compSubtitle: String,
        unavailablePlaceholder: String
    ) -> String {
        let demotedItemAddress = (!itemName.isEmpty && itemName.caseInsensitiveCompare(resolvedName) != .orderedSame)
            ? itemName
            : ""

        if !shortAddress.isEmpty {
            // Sub-building or gate completions sometimes return shortAddress = "<City> <BuildingName>"
            // (repeating resolvedName without street detail) or just "<City>" while compSubtitle holds the street/line.
            if let enriched = enrichShortAddressIfNeeded(
                shortAddress: shortAddress,
                resolvedName: resolvedName,
                cityWithContext: cityWithContext,
                compSubtitle: compSubtitle
            ) {
                return enriched
            }

            if shortAddress.caseInsensitiveCompare(resolvedName) != .orderedSame {
                return shortAddress
            }
        }

        if let fallback = firstDistinctCandidate(
            [demotedItemAddress, compSubtitle, fullAddress, cityWithContext, shortAddress],
            excluding: resolvedName
        ) {
            return fallback
        }

        return firstNonEmpty([shortAddress, cityWithContext, fullAddress]) ?? unavailablePlaceholder
    }

    private static func enrichShortAddressIfNeeded(
        shortAddress: String,
        resolvedName: String,
        cityWithContext: String,
        compSubtitle: String
    ) -> String? {
        guard !compSubtitle.isEmpty,
              compSubtitle.caseInsensitiveCompare(resolvedName) != .orderedSame
        else {
            return nil
        }

        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，"))

        // Pattern A: shortAddress is "<City> <resolvedName>" (e.g. "武汉市 武汉市普仁医院5号楼").
        if !resolvedName.isEmpty,
           shortAddress.lowercased().hasSuffix(resolvedName.lowercased())
        {
            let rawPrefix = String(shortAddress.dropLast(resolvedName.count))
                .trimmingCharacters(in: separators)
            if rawPrefix.isEmpty {
                return compSubtitle
            }
            if cityWithContext.isEmpty || cityWithContext.lowercased().hasSuffix(rawPrefix.lowercased()) {
                if compSubtitle.lowercased().hasPrefix(rawPrefix.lowercased()) {
                    return compSubtitle
                }
                return "\(rawPrefix) \(compSubtitle)"
            }
        }

        // Pattern B: shortAddress is purely the city name (e.g. "武汉市" when cityWithContext is "中国湖北省武汉市")
        // while compSubtitle carries specific line/street context (e.g. "5号线" or "工业路3号").
        if !cityWithContext.isEmpty,
           cityWithContext.lowercased().hasSuffix(shortAddress.lowercased()),
           !shortAddress.localizedCaseInsensitiveContains(compSubtitle)
        {
            if compSubtitle.lowercased().hasPrefix(shortAddress.lowercased()) {
                return compSubtitle
            }
            return "\(shortAddress) \(compSubtitle)"
        }

        return nil
    }

    private static func resolveDirectQueryName(
        itemName: String,
        item: PlaceItemMetadata,
        query: String
    ) -> String {
        guard !itemName.isEmpty else { return query }
        guard !query.isEmpty else { return itemName }

        // When a composite query such as "<POI Name>, <Street Address>" degrades to a bare street-address item,
        // preserve the leading POI name if the trailing address matches itemName and the leading name does not.
        if !hasStructuredAddress(item) && !item.hasPointOfInterestCategory,
           let leadingName = extractLeadingPlaceName(fromCompositeQuery: query, matchingAddress: itemName)
        {
            return leadingName
        }

        return itemName
    }

    private static func extractLeadingPlaceName(
        fromCompositeQuery query: String,
        matchingAddress resolvedAddress: String? = nil
    ) -> String? {
        let delimiterSet = CharacterSet(charactersIn: ",，;；").union(.whitespacesAndNewlines)
        let parts = query
            .components(separatedBy: delimiterSet)
            .map { clean($0) }
            .filter { !$0.isEmpty }

        guard parts.count >= 2 else { return nil }
        let candidateName = parts[0]
        let trailingParts = parts.dropFirst()

        if let resolvedAddress, !resolvedAddress.isEmpty {
            guard !resolvedAddress.localizedCaseInsensitiveContains(candidateName) else {
                return nil
            }
            let trailingMatchesAddress = trailingParts.contains { part in
                part.count >= 2 && textsOverlap(resolvedAddress, part)
            }
            return trailingMatchesAddress ? candidateName : nil
        }

        return candidateName
    }

    private static func namesMatchOrContain(_ lhs: String, _ rhs: String) -> Bool {
        guard !lhs.isEmpty, !rhs.isEmpty else { return false }
        return lhs.localizedCaseInsensitiveContains(rhs)
            || rhs.localizedCaseInsensitiveContains(lhs)
    }

    private static func textsOverlap(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalizedCompact(lhs)
        let b = normalizedCompact(rhs)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a.contains(b) || b.contains(a)
    }

    private static func normalizedCompact(_ text: String) -> String {
        let ignored = CharacterSet.whitespacesAndNewlines.union(
            CharacterSet(charactersIn: ",，.。()（）[]【】-—")
        )
        return text.unicodeScalars
            .filter { !ignored.contains($0) }
            .map(String.init)
            .joined()
            .lowercased()
    }

    private static func firstDistinctCandidate(
        _ candidates: [String],
        excluding excluded: String
    ) -> String? {
        for candidate in candidates where !candidate.isEmpty {
            if candidate.caseInsensitiveCompare(excluded) != .orderedSame {
                return candidate
            }
        }
        return nil
    }

    private static func firstNonEmpty(_ candidates: [String]) -> String? {
        candidates.first { !$0.isEmpty }
    }
}
