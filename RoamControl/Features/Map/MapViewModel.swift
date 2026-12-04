import MapKit
import Observation
import SwiftUI

@MainActor
@Observable
final class MapViewModel: NSObject, MKLocalSearchCompleterDelegate {
    var searchQuery = ""
    var searchSuggestions: [MapSearchSuggestion] = []
    var selectedLocation: LocationTarget?
    var isSearching = false
    var isFindingRealLocation = false
    var isFollowingSimulatedLocation = false
    var errorMessage: String?
    var cameraPosition: MapCameraPosition
    private(set) var visibleCamera: MapCamera?
    private(set) var visibleRegion: MKCoordinateRegion?

    @ObservationIgnored
    private let searchCompleter = MKLocalSearchCompleter()
    @ObservationIgnored
    private var suggestionCompletions: [String: MKLocalSearchCompletion] = [:]
    @ObservationIgnored
    private var selectionGeneration: UInt64 = 0
    @ObservationIgnored
    private var lastMapFeatureSelectedAt: Date = .distantPast
    @ObservationIgnored
    private let locationManager = CLLocationManager()
    @ObservationIgnored
    private var recenterOnNextRealLocation = false
    @ObservationIgnored
    private var locationRequestStartedAt: Date?
    @ObservationIgnored
    private var locationTimeout: Task<Void, Never>?
    @ObservationIgnored
    private var shouldReportLocationErrors = false
    @ObservationIgnored
    private var lastRealLocation: CLLocation?
    @ObservationIgnored
    private var isRealLocationCacheTrusted = true
    @ObservationIgnored
    private var requiresFreshRealLocation = false
    @ObservationIgnored
    private var lastFollowedCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored
    private var lastFollowCameraWriteCoordinate: CLLocationCoordinate2D?
    @ObservationIgnored
    private var defaultFollowDistance: CLLocationDistance = RouteMovementMode.walking.initialCameraFollowDistance
    @ObservationIgnored
    private var programmaticCameraGraceUntil: Date = .distantPast
    @ObservationIgnored
    private var userGestureCooldownUntil: Date = .distantPast
    @ObservationIgnored
    var realLocationDisplayMapper: (@MainActor (CLLocationCoordinate2D) -> CLLocationCoordinate2D)?

    override init() {
        cameraPosition = .automatic
        super.init()
        searchCompleter.delegate = self
        searchCompleter.resultTypes = [.address, .pointOfInterest, .query]
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
    }

    var isShowingSuggestions: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !searchSuggestions.isEmpty
    }

    var lastKnownRealLocationCoordinate: CLLocationCoordinate2D? {
        cachedRealLocation()?.coordinate
    }

    func updateSearchQuery(_ query: String) {
        searchQuery = query
        errorMessage = nil

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        switch coordinateInput(from: trimmedQuery) {
        case .coordinate, .invalid:
            clearSuggestions()
            searchCompleter.queryFragment = ""
            return
        case .notCoordinates:
            break
        }

        guard trimmedQuery.count >= 2 else {
            clearSuggestions()
            searchCompleter.queryFragment = ""
            return
        }

        if let region = visibleRegion, Self.isValidSearchRegion(region) {
            searchCompleter.region = region
        }
        searchCompleter.queryFragment = trimmedQuery
    }

    func selectDroppedPin(at coordinate: CLLocationCoordinate2D) async {
        guard Date.now.timeIntervalSince(lastMapFeatureSelectedAt) >= 0.35 else { return }
        await selectCoordinate(
            coordinate,
            fallbackName: AppLocalization.string("Dropped Pin"),
            fallbackDescription: AppLocalization.string("Selected from the map"),
            coordinateSource: .mapSelection,
            recenter: false
        )
    }

    func selectMapFeature(_ feature: MapFeature) async {
        let coordinate = feature.coordinate
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }

        lastMapFeatureSelectedAt = Date.now
        selectionGeneration &+= 1
        let generation = selectionGeneration
        errorMessage = nil

        let featureTitle = PlaceSearchResolver.clean(feature.title)
        let fallbackName = featureTitle.isEmpty
            ? AppLocalization.string("Dropped Pin")
            : featureTitle
        let fallbackDescription = AppLocalization.string("Selected from the map")
        let unavailablePlaceholder = AppLocalization.string("Location details unavailable")

        selectedLocation = LocationTarget(
            name: fallbackName,
            subtitle: AppLocalization.string("Finding nearby address…"),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            coordinateSource: .mapSelection
        )

        var resolvedCoordinate = coordinate
        if let item = try? await MKMapItemRequest(feature: feature).mapItem {
            guard selectionGeneration == generation else { return }
            if GeodesicMath.isValidCoordinate(item.location.coordinate) {
                resolvedCoordinate = item.location.coordinate
            }
            let metadata = PlaceItemMetadata(mapItem: item)
            let hasAddress = !PlaceSearchResolver.clean(metadata.shortAddress).isEmpty
                || !PlaceSearchResolver.clean(metadata.cityWithContext).isEmpty
                || !PlaceSearchResolver.clean(metadata.fullAddress).isEmpty

            if hasAddress {
                let resolved = PlaceSearchResolver.resolve(
                    item: metadata,
                    origin: .mapFeature(title: featureTitle),
                    unavailablePlaceholder: unavailablePlaceholder
                )
                selectedLocation = LocationTarget(
                    name: resolved.name.isEmpty ? fallbackName : resolved.name,
                    subtitle: resolved.subtitle,
                    latitude: resolvedCoordinate.latitude,
                    longitude: resolvedCoordinate.longitude,
                    coordinateSource: .mapSelection
                )
                return
            }
        }

        guard selectionGeneration == generation else { return }

        if let reverseRequest = MKReverseGeocodingRequest(
            location: CLLocation(latitude: resolvedCoordinate.latitude, longitude: resolvedCoordinate.longitude)
        ),
           let reverseItems = try? await reverseRequest.mapItems,
           let firstReverse = reverseItems.first
        {
            guard selectionGeneration == generation else { return }
            let resolved = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(mapItem: firstReverse),
                origin: featureTitle.isEmpty
                    ? .reverseGeocode(fallbackName: fallbackName, fallbackDescription: fallbackDescription)
                    : .mapFeature(title: featureTitle),
                unavailablePlaceholder: unavailablePlaceholder
            )
            selectedLocation = LocationTarget(
                name: resolved.name.isEmpty ? fallbackName : resolved.name,
                subtitle: resolved.subtitle,
                latitude: resolvedCoordinate.latitude,
                longitude: resolvedCoordinate.longitude,
                coordinateSource: .mapSelection
            )
            return
        }

        guard selectionGeneration == generation else { return }
        selectedLocation = LocationTarget(
            name: fallbackName,
            subtitle: fallbackDescription,
            latitude: resolvedCoordinate.latitude,
            longitude: resolvedCoordinate.longitude,
            coordinateSource: .mapSelection
        )
    }

    func search(isOffline: Bool = false) async {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return }

        switch coordinateInput(from: trimmedQuery) {
        case .coordinate(let coordinate):
            isSearching = true
            errorMessage = nil
            resetSearchField()
            await selectCoordinate(
                coordinate,
                fallbackName: AppLocalization.string("Entered Location"),
                fallbackDescription: AppLocalization.string("Entered using coordinates"),
                coordinateSource: .manualCoordinates,
                recenter: true
            )
            isSearching = false
            return
        case .invalid:
            clearSuggestions()
            errorMessage = AppLocalization.string("Enter latitude from −90 to 90 and longitude from −180 to 180.")
            return
        case .notCoordinates:
            break
        }

        if isOffline {
            clearSuggestions()
            errorMessage = AppLocalization.string(
                "Offline mode: place search needs internet. Enter coordinates (for example 39.9042, 116.4074), drop a pin, or pick from Favourites."
            )
            return
        }

        if let topSuggestion = searchSuggestions.first,
           PlaceSearchResolver.clean(topSuggestion.title).caseInsensitiveCompare(trimmedQuery) == .orderedSame
        {
            await selectSuggestion(topSuggestion)
            return
        }

        await performSearch(for: trimmedQuery)
    }

    func selectSuggestion(_ suggestion: MapSearchSuggestion) async {
        let completion = suggestionCompletions[suggestion.id]
        searchQuery = suggestion.title
        clearSuggestions()
        await performCompletionSearch(for: suggestion, completion: completion)
    }

    func show(_ target: LocationTarget) {
        selectionGeneration &+= 1
        selectedLocation = target
        resetSearchField()
        errorMessage = nil
        stopFollowingSimulatedLocation()
        center(on: target)
    }

    func center(on target: LocationTarget) {
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.6)
        cameraPosition = .region(
            MKCoordinateRegion(
                center: target.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
            )
        )
    }

    func show(_ route: PlannedRoute) {
        guard let boundingRect = boundingMapRect(for: route.coordinates) else { return }
        stopFollowingSimulatedLocation()
        frameMapRectForBottomCard(boundingRect)
    }

    func show(_ route: MKRoute) {
        let routeRect = route.polyline.boundingMapRect
        guard !routeRect.isNull, !routeRect.isEmpty else { return }
        stopFollowingSimulatedLocation()
        frameMapRectForBottomCard(routeRect)
    }

    // MARK: - Follow Simulated Location

    func beginFollowingSimulatedLocation(
        at coordinate: CLLocationCoordinate2D,
        initialDistance: CLLocationDistance
    ) {
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }
        defaultFollowDistance = max(initialDistance, 150)
        isFollowingSimulatedLocation = true
        lastFollowedCoordinate = coordinate
        lastFollowCameraWriteCoordinate = coordinate
        userGestureCooldownUntil = .distantPast
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.75)

        let heading = visibleCamera?.heading ?? 0
        let pitch = visibleCamera?.pitch ?? 0
        cameraPosition = .camera(
            MapCamera(
                centerCoordinate: coordinate,
                distance: defaultFollowDistance,
                heading: heading,
                pitch: pitch
            )
        )
    }

    func focusFixedSimulatedLocation(
        at coordinate: CLLocationCoordinate2D,
        randomRadiusMetres: Double? = nil
    ) {
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }
        stopFollowingSimulatedLocation()
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.75)

        let distance: CLLocationDistance
        if let radius = randomRadiusMetres, radius.isFinite, radius > 0 {
            let minComfortable = max(radius * 2.5, 180.0)
            let idealDistance = min(max(radius * 6.0, 350.0), 12_000.0)
            let maxComfortable = min(max(radius * 10.0, 1_500.0), 12_000.0)
            if let currentDistance = visibleCamera?.distance,
               (minComfortable...maxComfortable).contains(currentDistance)
            {
                distance = currentDistance
            } else {
                distance = idealDistance
            }
        } else {
            if let currentDistance = visibleCamera?.distance,
               (180.0...2_500.0).contains(currentDistance)
            {
                distance = currentDistance
            } else {
                distance = 1_200.0
            }
        }

        let pitch = visibleCamera?.pitch ?? 0
        cameraPosition = .camera(
            MapCamera(
                centerCoordinate: coordinate,
                distance: distance,
                heading: 0,
                pitch: pitch
            )
        )
    }

    func resumeFollowingSimulatedLocation(
        at coordinate: CLLocationCoordinate2D,
        defaultDistance: CLLocationDistance
    ) {
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }
        defaultFollowDistance = max(defaultDistance, 150)
        isFollowingSimulatedLocation = true
        lastFollowedCoordinate = coordinate
        lastFollowCameraWriteCoordinate = coordinate
        userGestureCooldownUntil = .distantPast
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.75)

        let maxComfortableDistance = max(defaultFollowDistance * 3.0, 2_500.0)
        let distance: CLLocationDistance
        if let currentDistance = visibleCamera?.distance, currentDistance <= maxComfortableDistance {
            distance = currentDistance
        } else {
            distance = defaultFollowDistance
        }
        let heading = visibleCamera?.heading ?? 0
        let pitch = visibleCamera?.pitch ?? 0
        cameraPosition = .camera(
            MapCamera(
                centerCoordinate: coordinate,
                distance: distance,
                heading: heading,
                pitch: pitch
            )
        )
    }

    func followSimulatedLocation(at coordinate: CLLocationCoordinate2D) {
        guard GeodesicMath.isValidCoordinate(coordinate) else { return }
        lastFollowedCoordinate = coordinate
        guard isFollowingSimulatedLocation else { return }

        let now = Date.now
        guard now >= userGestureCooldownUntil else { return }

        if let lastWrite = lastFollowCameraWriteCoordinate,
           GeodesicMath.distance(from: lastWrite, to: coordinate) < 0.35
        {
            return
        }

        let distance = visibleCamera?.distance ?? defaultFollowDistance
        let heading = visibleCamera?.heading ?? 0
        let pitch = visibleCamera?.pitch ?? 0

        lastFollowCameraWriteCoordinate = coordinate
        programmaticCameraGraceUntil = now.addingTimeInterval(0.28)
        cameraPosition = .camera(
            MapCamera(
                centerCoordinate: coordinate,
                distance: distance,
                heading: heading,
                pitch: pitch
            )
        )
    }

    func stopFollowingSimulatedLocation() {
        isFollowingSimulatedLocation = false
        lastFollowedCoordinate = nil
        lastFollowCameraWriteCoordinate = nil
        userGestureCooldownUntil = .distantPast
    }

    func handleCameraChange(_ camera: MapCamera, region: MKCoordinateRegion? = nil, isEnd: Bool) {
        let previousCamera = visibleCamera
        visibleCamera = camera
        if let region, Self.isValidSearchRegion(region) {
            visibleRegion = region
        }

        guard isFollowingSimulatedLocation, let followed = lastFollowedCoordinate else {
            return
        }

        let now = Date.now

        if let previousCamera {
            let relativeZoomDelta = abs(camera.distance - previousCamera.distance)
                / max(previousCamera.distance, 1.0)
            let headingDelta = GeodesicMath.turnAngleDegrees(
                incomingBearing: previousCamera.heading,
                outgoingBearing: camera.heading
            )
            let pitchDelta = abs(camera.pitch - previousCamera.pitch)

            if relativeZoomDelta > 0.01 || headingDelta > 1.0 || pitchDelta > 0.8 {
                // User is pinch-zooming, rotating, or tilting — pause programmatic camera writes
                // briefly so we never fight the gesture, while preserving Follow mode.
                userGestureCooldownUntil = now.addingTimeInterval(isEnd ? 0.18 : 0.45)
                return
            }
        }

        let driftMetres = GeodesicMath.distance(from: followed, to: camera.centerCoordinate)
        let dragThreshold = max(14.0, camera.distance * 0.035)
        let strongDragThreshold = max(50.0, camera.distance * 0.14)

        if now >= programmaticCameraGraceUntil && now >= userGestureCooldownUntil {
            if driftMetres > dragThreshold {
                isFollowingSimulatedLocation = false
            }
        } else if isEnd && now >= userGestureCooldownUntil && driftMetres > strongDragThreshold {
            isFollowingSimulatedLocation = false
        }
    }

    func resetHeadingToNorth() {
        guard let camera = visibleCamera else { return }
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.45)
        cameraPosition = .camera(
            MapCamera(
                centerCoordinate: camera.centerCoordinate,
                distance: camera.distance,
                heading: 0,
                pitch: camera.pitch
            )
        )
    }

    // MARK: - Real Location

    func prepareCurrentLocation(recenter: Bool = false) {
        requestCurrentLocation(
            recenter: recenter,
            reportErrors: false,
            requireFreshLocation: false
        )
    }

    func showRealLocationAfterSession() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            self?.refreshRealLocationAfterRestoration()
        }
    }

    func refreshRealLocationAfterRestoration() {
        requestCurrentLocation(
            recenter: true,
            reportErrors: true,
            requireFreshLocation: true
        )
    }

    func showCurrentLocation() {
        stopFollowingSimulatedLocation()
        if let cachedLocation = cachedRealLocation() {
            center(on: cachedLocation)
            errorMessage = nil
            isFindingRealLocation = false
            requestCurrentLocation(
                recenter: false,
                reportErrors: false,
                requireFreshLocation: false
            )
            return
        }

        requestCurrentLocation(
            recenter: true,
            reportErrors: true,
            requireFreshLocation: !isRealLocationCacheTrusted
        )
    }

    func invalidateRealLocationCache() {
        lastRealLocation = nil
        isRealLocationCacheTrusted = false
    }

    func clearSearch() {
        resetSearchField()
        errorMessage = nil
    }

    func clearSelectedLocation() {
        selectionGeneration &+= 1
        selectedLocation = nil
        errorMessage = nil
    }

    // MARK: - Private Search & Geocoding

    private func performCompletionSearch(
        for suggestion: MapSearchSuggestion,
        completion: MKLocalSearchCompletion?
    ) async {
        selectionGeneration &+= 1
        let generation = selectionGeneration
        isSearching = true
        errorMessage = nil
        clearSuggestions()
        defer { isSearching = false }

        let origin = PlaceSearchOrigin.completion(
            title: suggestion.title,
            subtitle: suggestion.subtitle
        )

        if let completion {
            let completionRequest = MKLocalSearch.Request(completion: completion)
            do {
                let response = try await MKLocalSearch(request: completionRequest).start()
                guard selectionGeneration == generation else { return }
                if !response.mapItems.isEmpty {
                    applySearchItems(response.mapItems, origin: origin)
                    return
                }
            } catch is CancellationError {
                return
            } catch let nsError as NSError where Self.isOfflineNetworkError(nsError) {
                errorMessage = AppLocalization.string(
                    "Offline mode: place search needs internet. Enter coordinates (for example 39.9042, 116.4074), drop a pin, or pick from Favourites."
                )
                return
            } catch {
                // Fall back to natural-language search while preserving suggestion metadata.
            }
        }

        let fallbackQueries = [
            PlaceSearchResolver.clean(suggestion.title),
            [suggestion.title, suggestion.subtitle]
                .map { PlaceSearchResolver.clean($0) }
                .filter { !$0.isEmpty }
                .joined(separator: " "),
        ]
        var seenQueries: Set<String> = []

        for candidateQuery in fallbackQueries where !candidateQuery.isEmpty && seenQueries.insert(candidateQuery).inserted {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = candidateQuery
            if let region = visibleRegion, Self.isValidSearchRegion(region) {
                request.region = region
            }

            do {
                let response = try await MKLocalSearch(request: request).start()
                guard selectionGeneration == generation else { return }
                if !response.mapItems.isEmpty {
                    applySearchItems(response.mapItems, origin: origin)
                    return
                }
            } catch is CancellationError {
                return
            } catch let nsError as NSError where Self.isOfflineNetworkError(nsError) {
                errorMessage = AppLocalization.string(
                    "Offline mode: place search needs internet. Enter coordinates (for example 39.9042, 116.4074), drop a pin, or pick from Favourites."
                )
                return
            } catch {
                continue
            }
        }

        guard selectionGeneration == generation else { return }
        errorMessage = AppLocalization.string("No matching place found.")
    }

    private func performSearch(for query: String) async {
        selectionGeneration &+= 1
        let generation = selectionGeneration
        isSearching = true
        errorMessage = nil
        clearSuggestions()
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region = visibleRegion, Self.isValidSearchRegion(region) {
            request.region = region
        }

        do {
            let response = try await MKLocalSearch(request: request).start()
            guard selectionGeneration == generation else { return }
            guard !response.mapItems.isEmpty else {
                errorMessage = AppLocalization.string("No matching place found.")
                return
            }

            applySearchItems(response.mapItems, origin: .directQuery(query))
        } catch is CancellationError {
            return
        } catch let nsError as NSError where Self.isOfflineNetworkError(nsError) {
            errorMessage = AppLocalization.string(
                "Offline mode: place search needs internet. Enter coordinates (for example 39.9042, 116.4074), drop a pin, or pick from Favourites."
            )
        } catch {
            errorMessage = AppLocalization.string("Search is unavailable right now.")
        }
    }

    private func applySearchItems(_ mapItems: [MKMapItem], origin: PlaceSearchOrigin) {
        let metadataList = mapItems.map(PlaceItemMetadata.init(mapItem:))
        guard let index = PlaceSearchResolver.preferredItemIndex(in: metadataList, origin: origin),
              mapItems.indices.contains(index)
        else {
            errorMessage = AppLocalization.string("No matching place found.")
            return
        }

        let chosenItem = mapItems[index]
        let coordinate = chosenItem.location.coordinate
        let resolved = PlaceSearchResolver.resolve(
            item: metadataList[index],
            origin: origin,
            unavailablePlaceholder: AppLocalization.string("Location details unavailable")
        )

        let target = LocationTarget(
            name: resolved.name.isEmpty ? searchQuery : resolved.name,
            subtitle: resolved.subtitle,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            coordinateSource: .mapSelection
        )

        selectedLocation = target
        stopFollowingSimulatedLocation()
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.6)
        cameraPosition = .region(
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
            )
        )
        resetSearchField()
    }

    private func selectCoordinate(
        _ coordinate: CLLocationCoordinate2D,
        fallbackName: String,
        fallbackDescription: String,
        coordinateSource: CoordinateSource,
        recenter: Bool
    ) async {
        selectionGeneration &+= 1
        let generation = selectionGeneration
        errorMessage = nil
        let pendingTarget = LocationTarget(
            name: fallbackName,
            subtitle: AppLocalization.string("Finding nearby address…"),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            coordinateSource: coordinateSource
        )
        selectedLocation = pendingTarget

        if recenter {
            stopFollowingSimulatedLocation()
            programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.6)
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
                )
            )
        }

        guard let request = MKReverseGeocodingRequest(
            location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        ) else {
            selectedLocation = LocationTarget(
                name: fallbackName,
                subtitle: fallbackDescription,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                coordinateSource: coordinateSource
            )
            return
        }

        do {
            let items = try await request.mapItems
            guard selectionGeneration == generation, let item = items.first else { return }

            let resolved = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(mapItem: item),
                origin: .reverseGeocode(
                    fallbackName: fallbackName,
                    fallbackDescription: fallbackDescription
                ),
                unavailablePlaceholder: AppLocalization.string("Location details unavailable")
            )
            selectedLocation = LocationTarget(
                name: resolved.name.isEmpty ? fallbackName : resolved.name,
                subtitle: resolved.subtitle,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                coordinateSource: coordinateSource
            )
        } catch {
            guard selectionGeneration == generation else { return }
            selectedLocation = LocationTarget(
                name: fallbackName,
                subtitle: fallbackDescription,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                coordinateSource: coordinateSource
            )
        }
    }

    private func coordinateInput(from query: String) -> CoordinateInput {
        let trimmed = query.trimmingCharacters(
            in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "()[]"))
        )
        let parts = trimmed.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return .notCoordinates }

        let latitudeText = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let longitudeText = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let latitude = Double(latitudeText),
            let longitude = Double(longitudeText)
        else { return .notCoordinates }

        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            return .invalid
        }

        return .coordinate(
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        )
    }

    private func resetSearchField() {
        searchQuery = ""
        clearSuggestions()
        searchCompleter.queryFragment = ""
    }

    private func clearSuggestions() {
        searchSuggestions = []
        suggestionCompletions.removeAll()
    }

    private static func isValidSearchRegion(_ region: MKCoordinateRegion) -> Bool {
        GeodesicMath.isValidCoordinate(region.center)
            && region.span.latitudeDelta.isFinite
            && region.span.longitudeDelta.isFinite
            && region.span.latitudeDelta > 0
            && region.span.longitudeDelta > 0
    }

    private static func isOfflineNetworkError(_ nsError: NSError) -> Bool {
        nsError.domain == NSURLErrorDomain
            && (nsError.code == NSURLErrorNotConnectedToInternet
                || nsError.code == NSURLErrorNetworkConnectionLost)
    }

    private func boundingMapRect(for coordinates: [CLLocationCoordinate2D]) -> MKMapRect? {
        guard !coordinates.isEmpty else { return nil }
        var minX = Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude

        for coordinate in coordinates where GeodesicMath.isValidCoordinate(coordinate) {
            let point = MKMapPoint(coordinate)
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }

        guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite else { return nil }
        let width = max(maxX - minX, 800)
        let height = max(maxY - minY, 800)
        let centerX = (minX + maxX) * 0.5
        let centerY = (minY + maxY) * 0.5
        return MKMapRect(
            x: centerX - width * 0.5,
            y: centerY - height * 0.5,
            width: width,
            height: height
        )
    }

    private func frameMapRectForBottomCard(_ routeRect: MKMapRect) {
        let horizontalPadding = max(routeRect.size.width * 0.28, 1_100)
        let topPadding = max(routeRect.size.height * 0.30, 1_100)
        let bottomPadding = max(routeRect.size.height * 0.55, 1_800)

        let paddedRect = MKMapRect(
            x: routeRect.origin.x - horizontalPadding,
            y: routeRect.origin.y - topPadding,
            width: routeRect.size.width + horizontalPadding * 2,
            height: routeRect.size.height + topPadding + bottomPadding
        )
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.7)
        cameraPosition = .rect(paddedRect)
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                applyCompleterResults(from: completer)
            }
        } else {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyCompleterResults(from: self.searchCompleter)
            }
        }
    }

    nonisolated func completer(
        _ completer: MKLocalSearchCompleter,
        didFailWithError error: any Error
    ) {
        Task { @MainActor [weak self] in
            self?.clearSuggestions()
        }
    }

    private func applyCompleterResults(from completer: MKLocalSearchCompleter) {
        guard !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            clearSuggestions()
            return
        }

        var nextSuggestions: [MapSearchSuggestion] = []
        var nextCompletions: [String: MKLocalSearchCompletion] = [:]

        for (index, completion) in completer.results.prefix(6).enumerated() {
            let suggestion = MapSearchSuggestion(
                id: "\(index)|\(completion.title)|\(completion.subtitle)",
                title: completion.title,
                subtitle: completion.subtitle
            )
            nextSuggestions.append(suggestion)
            nextCompletions[suggestion.id] = completion
        }

        suggestionCompletions = nextCompletions
        searchSuggestions = nextSuggestions
    }

    private func requestCurrentLocation(
        recenter: Bool,
        reportErrors: Bool,
        requireFreshLocation: Bool
    ) {
        shouldReportLocationErrors = reportErrors
        requiresFreshRealLocation = requireFreshLocation
        switch locationManager.authorizationStatus {
        case .notDetermined:
            recenterOnNextRealLocation = recenter
            isFindingRealLocation = recenter
            locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            recenterOnNextRealLocation = recenter
            isFindingRealLocation = recenter
            locationRequestStartedAt = Date()
            locationManager.startUpdatingLocation()
            locationTimeout?.cancel()
            locationTimeout = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    return
                }

                guard let self, self.locationRequestStartedAt != nil else { return }
                // A simulated-location session can take a little longer than a
                // normal location request to hand control back to Core Location.
                // Do not turn a delayed, fresh callback into an error after the
                // session itself has already ended.
                self.isFindingRealLocation = false
                self.errorMessage = nil

                do {
                    try await Task.sleep(for: .seconds(45))
                } catch {
                    return
                }

                guard self.locationRequestStartedAt != nil else { return }
                self.locationManager.stopUpdatingLocation()
                self.locationRequestStartedAt = nil
                self.recenterOnNextRealLocation = false
                self.requiresFreshRealLocation = false
            }
        case .denied, .restricted:
            isFindingRealLocation = false
            if recenter && shouldReportLocationErrors {
                errorMessage = AppLocalization.string("Allow Location access in Settings to show your real position.")
            }
        @unknown default:
            break
        }
    }

    private func receiveLocations(_ locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        if requiresFreshRealLocation,
           let locationRequestStartedAt,
           location.timestamp < locationRequestStartedAt.addingTimeInterval(-0.5) {
            return
        }

        lastRealLocation = location
        isRealLocationCacheTrusted = true
        requiresFreshRealLocation = false
        locationManager.stopUpdatingLocation()
        locationTimeout?.cancel()
        locationTimeout = nil
        self.locationRequestStartedAt = nil
        isFindingRealLocation = false

        guard recenterOnNextRealLocation else { return }
        recenterOnNextRealLocation = false
        errorMessage = nil
        center(on: location)
    }

    private func center(on location: CLLocation) {
        let displayCenter = realLocationDisplayMapper?(location.coordinate) ?? location.coordinate
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.6)
        cameraPosition = .region(
            MKCoordinateRegion(
                center: displayCenter,
                span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
            )
        )
    }

    private func cachedRealLocation() -> CLLocation? {
        guard isRealLocationCacheTrusted else { return nil }

        let candidates = [lastRealLocation, locationManager.location]
            .compactMap { $0 }
            .filter {
                $0.horizontalAccuracy >= 0
                    && $0.horizontalAccuracy <= 1_000
                    && Date().timeIntervalSince($0.timestamp) <= 300
            }

        return candidates.max { $0.timestamp < $1.timestamp }
    }
}

private enum CoordinateInput {
    case notCoordinates
    case invalid
    case coordinate(CLLocationCoordinate2D)
}

extension MapViewModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            switch status {
            case .authorizedAlways, .authorizedWhenInUse:
                requestCurrentLocation(
                    recenter: recenterOnNextRealLocation,
                    reportErrors: shouldReportLocationErrors,
                    requireFreshLocation: requiresFreshRealLocation
                )
            case .denied, .restricted:
                isFindingRealLocation = false
                if recenterOnNextRealLocation {
                    recenterOnNextRealLocation = false
                    if shouldReportLocationErrors {
                        errorMessage = AppLocalization.string("Allow Location access in Settings to show your real position.")
                    }
                }
            case .notDetermined:
                break
            @unknown default:
                break
            }
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        MainActor.assumeIsolated {
            receiveLocations(locations)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated {
            let locationError = error as NSError
            if locationError.domain == kCLErrorDomain,
               locationError.code == CLError.Code.locationUnknown.rawValue {
                return
            }

            locationManager.stopUpdatingLocation()
            locationTimeout?.cancel()
            locationTimeout = nil
            locationRequestStartedAt = nil
            isFindingRealLocation = false
            if recenterOnNextRealLocation {
                recenterOnNextRealLocation = false
                if shouldReportLocationErrors {
                    errorMessage = AppLocalization.string("Your real location is not available yet.")
                }
            }
        }
    }
}

struct MapSearchSuggestion: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String

    init(id: String? = nil, title: String, subtitle: String) {
        self.id = id ?? "\(title)|\(subtitle)"
        self.title = title
        self.subtitle = subtitle
    }
}
