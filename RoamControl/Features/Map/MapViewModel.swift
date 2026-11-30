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

    @ObservationIgnored
    private let searchCompleter = MKLocalSearchCompleter()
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
            searchSuggestions = []
            searchCompleter.queryFragment = ""
            return
        case .notCoordinates:
            break
        }

        guard trimmedQuery.count >= 2 else {
            searchSuggestions = []
            searchCompleter.queryFragment = ""
            return
        }

        searchCompleter.queryFragment = trimmedQuery
    }

    func selectDroppedPin(at coordinate: CLLocationCoordinate2D) async {
        await selectCoordinate(
            coordinate,
            fallbackName: AppLocalization.string("Dropped Pin"),
            fallbackDescription: AppLocalization.string("Selected from the map"),
            coordinateSource: .mapSelection,
            recenter: false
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
            searchSuggestions = []
            errorMessage = AppLocalization.string("Enter latitude from −90 to 90 and longitude from −180 to 180.")
            return
        case .notCoordinates:
            break
        }

        if isOffline {
            searchSuggestions = []
            errorMessage = AppLocalization.string(
                "Offline mode: place search needs internet. Enter coordinates (for example 39.9042, 116.4074), drop a pin, or pick from Favourites."
            )
            return
        }

        await performSearch(for: trimmedQuery)
    }

    func selectSuggestion(_ suggestion: MapSearchSuggestion) async {
        searchQuery = suggestion.title
        searchSuggestions = []

        let query = [suggestion.title, suggestion.subtitle]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        await performSearch(for: query)
    }

    func show(_ target: LocationTarget) {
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

        let distance = visibleCamera?.distance ?? defaultFollowDistance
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

    func handleCameraChange(_ camera: MapCamera, isEnd: Bool) {
        let previousCamera = visibleCamera
        visibleCamera = camera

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
        selectedLocation = nil
        errorMessage = nil
    }

    // MARK: - Private Search & Geocoding

    private func performSearch(for query: String) async {
        isSearching = true
        errorMessage = nil
        searchSuggestions = []
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query

        do {
            let response = try await MKLocalSearch(request: request).start()
            guard let item = response.mapItems.first else {
                errorMessage = AppLocalization.string("No matching place found.")
                return
            }

            let coordinate = item.location.coordinate
            let target = LocationTarget(
                name: item.name ?? searchQuery,
                subtitle: placeDescription(for: item),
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
        } catch is CancellationError {
            return
        } catch let nsError as NSError where nsError.domain == NSURLErrorDomain
            && (nsError.code == NSURLErrorNotConnectedToInternet
                || nsError.code == NSURLErrorNetworkConnectionLost)
        {
            errorMessage = AppLocalization.string(
                "Offline mode: place search needs internet. Enter coordinates (for example 39.9042, 116.4074), drop a pin, or pick from Favourites."
            )
        } catch {
            errorMessage = AppLocalization.string("Search is unavailable right now.")
        }
    }

    private func selectCoordinate(
        _ coordinate: CLLocationCoordinate2D,
        fallbackName: String,
        fallbackDescription: String,
        coordinateSource: CoordinateSource,
        recenter: Bool
    ) async {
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
            guard selectedLocation?.id == pendingTarget.id, let item = items.first else { return }

            selectedLocation = LocationTarget(
                name: item.name ?? fallbackName,
                subtitle: placeDescription(for: item),
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                coordinateSource: coordinateSource
            )
        } catch {
            guard selectedLocation?.id == pendingTarget.id else { return }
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
        searchSuggestions = []
        searchCompleter.queryFragment = ""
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
        let suggestions = completer.results.prefix(6).map {
            MapSearchSuggestion(title: $0.title, subtitle: $0.subtitle)
        }

        Task { @MainActor [weak self] in
            self?.searchSuggestions = suggestions
        }
    }

    nonisolated func completer(
        _ completer: MKLocalSearchCompleter,
        didFailWithError error: any Error
    ) {
        Task { @MainActor [weak self] in
            self?.searchSuggestions = []
        }
    }

    private func placeDescription(for item: MKMapItem) -> String {
        let invisibleCharacters = CharacterSet.whitespacesAndNewlines.union(
            CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{FEFF}")
        )
        let candidates = [
            item.address?.shortAddress,
            item.addressRepresentations?.cityWithContext,
            item.address?.fullAddress
        ]

        for candidate in candidates {
            let detail = candidate?.trimmingCharacters(in: invisibleCharacters) ?? ""
            if !detail.isEmpty {
                return detail
            }
        }
        return AppLocalization.string("Location details unavailable")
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
        programmaticCameraGraceUntil = Date.now.addingTimeInterval(0.6)
        cameraPosition = .region(
            MKCoordinateRegion(
                center: location.coordinate,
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
    let title: String
    let subtitle: String

    var id: String {
        "\(title)|\(subtitle)"
    }
}
