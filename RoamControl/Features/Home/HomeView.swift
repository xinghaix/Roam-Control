import CoreLocation
import MapKit
import SwiftUI

struct HomeView: View {
    private struct ExportedGPXDocument: Identifiable {
        let id = UUID()
        let url: URL
    }

    private struct TrackedCoordinate: Equatable {
        let latitude: Double
        let longitude: Double

        init(_ coordinate: CLLocationCoordinate2D) {
            self.latitude = coordinate.latitude
            self.longitude = coordinate.longitude
        }
    }

    @Environment(AppModel.self) private var appModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mapModel = MapViewModel()
    @State private var walkingRoutePlanner = WalkingRoutePlanner()
    @State private var walkingSimulation = WalkingSimulationController()
    @State private var joystickController = JoystickSessionController()
    @State private var isShowingDeviceSetup: Bool
    @State private var isShowingSettings: Bool
    @State private var isShowingCellularShortcutSetup = false
    @State private var isShowingSavedPlaces = false
    @State private var isShowingGPXImporter = false
    @State private var exportedGPXDocument: ExportedGPXDocument?
    @State private var pendingExportedGPXURL: URL?
    @State private var shouldRefreshRealLocationWhenActive = false
    @State private var shouldClearLocationAfterRestoration = false
    @State private var isLocatingRealLocationAfterRestoration = false
    @State private var isPreparingRecoveredSession = false
    @State private var recoveredSessionError: String?
    @State private var hasDeferredUpdatePanel = false
    @State private var dismissedNetworkBannerScenario: NetworkOperatingScenario?
    @State private var selectedMapFeature: MapFeature?
    @FocusState private var isSearchFocused: Bool

    init(
        showDeviceSetupInitially: Bool = false,
        showSettingsInitially: Bool = false
    ) {
        _isShowingDeviceSetup = State(initialValue: showDeviceSetupInitially)
        _isShowingSettings = State(initialValue: showSettingsInitially)
    }

    var body: some View {
        ZStack {
            interactiveMapLayer

            VStack(spacing: 12) {
                MapSearchBar(
                    query: Binding(
                        get: { mapModel.searchQuery },
                        set: { mapModel.updateSearchQuery($0) }
                    ),
                    isFocused: $isSearchFocused,
                    isSearching: mapModel.isSearching,
                    onSubmit: {
                        Task {
                            await mapModel.search(
                                isOffline: appModel.deviceSession.networkScenario.isOffline
                            )
                        }
                    },
                    onClear: mapModel.clearSearch
                )
                .disabled(isMapSearchDisabled)

                if mapModel.isShowingSuggestions && !isMapSearchDisabled {
                    SearchSuggestionsView(
                        suggestions: mapModel.searchSuggestions,
                        onSelect: { suggestion in
                            isSearchFocused = false
                            Task { await mapModel.selectSuggestion(suggestion) }
                        }
                    )
                }

                if !isSearchingForLocation {
                    topActionRow

                    if appModel.deviceSession.isRecoveringConnection {
                        connectionRecoveryBanner
                    }

                    if needsPairingPrompt {
                        pairingPromptBanner
                    }

                    if shouldShowNetworkScenarioBanner {
                        networkScenarioBanner
                    }

                    Spacer()

                    floatingMapControlsRow

                    bottomControlSurface
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)

            if let message = activeTransientErrorMessage {
                VStack {
                    Spacer()
                    Text(AppLocalization.string(message))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.red, in: Capsule())
                        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                        .padding(.bottom, 210)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }

            if let guidance = appModel.deviceSession.mobileDataGuidance {
                Color.black.opacity(0.34)
                    .ignoresSafeArea()

                VStack {
                    Spacer()
                    MobileDataGuidanceView(
                        guidance: guidance,
                        sessionPhase: appModel.deviceSession.phase,
                        networkScenario: appModel.deviceSession.networkScenario,
                        tunnelProvider: appModel.deviceSession.currentTunnelProvider,
                        cellularShortcut: appModel.cellularShortcut,
                        shortcutStatusMessage: appModel.deviceSession.cellularShortcutStatusMessage,
                        isRestoringMobileDataViaShortcut: appModel.deviceSession.isRestoringMobileDataViaShortcut,
                        onRestartOrOpenTunnel: appModel.deviceSession.restartOrOpenTunnel,
                        onSwitchToBuiltInVPN: appModel.deviceSession.switchToBuiltInVPNAndRetry,
                        onRetry: appModel.deviceSession.retryConnection,
                        onUseMobileData: appModel.deviceSession.useMobileDataGuidance,
                        onMobileDataOff: appModel.deviceSession.confirmMobileDataIsOff,
                        onTriggerTurnOffShortcut: {
                            appModel.deviceSession.triggerCellularShortcut(.turnOff)
                        },
                        onTriggerTurnOnShortcut: {
                            appModel.deviceSession.triggerCellularShortcut(.turnOn)
                        },
                        onOpenShortcutSetup: {
                            isShowingCellularShortcutSetup = true
                        },
                        onCancel: appModel.stopLocationSession,
                        onDone: {
                            if appModel.isRestoringInterruptedSession {
                                appModel.completeInterruptedSessionRestorationAfterMobileData()
                            } else {
                                appModel.deviceSession.dismissMobileDataGuidance()
                            }
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                .zIndex(12)
            }

            if
                let recovery = appModel.interruptedSession,
                appModel.deviceSession.mobileDataGuidance == nil
            {
                Color.black.opacity(0.34)
                    .ignoresSafeArea()

                VStack {
                    Spacer()
                    SessionRecoveryView(
                        recovery: recovery,
                        isPaired: isPaired,
                        isResuming: isPreparingRecoveredSession,
                        isRestoring: appModel.isRestoringInterruptedSession,
                        errorMessage: recoveredSessionError ?? appModel.interruptedSessionError,
                        onResume: {
                            resumeInterruptedSession(recovery)
                        },
                        onRestore: {
                            recoveredSessionError = nil
                            walkingSimulation.reset()
                            walkingRoutePlanner.clear()
                            joystickController.reset()
                            mapModel.stopFollowingSimulatedLocation()
                            Task { await appModel.restoreRealLocationFromInterruptedSession() }
                        },
                        onAlreadyRestored: {
                            dismissInterruptedSessionRecovery()
                        },
                        onCancel: {
                            if appModel.isRestoringInterruptedSession {
                                appModel.cancelInterruptedSessionRestoration()
                            }
                        },
                        onOpenPairingSetup: {
                            isShowingDeviceSetup = true
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                .zIndex(11)
            }

            if
                let availableUpdate = appModel.availableUpdate,
                !hasDeferredUpdatePanel,
                appModel.deviceSession.mobileDataGuidance == nil,
                appModel.interruptedSession == nil
            {
                Color.black.opacity(0.34)
                    .ignoresSafeArea()

                VStack {
                    Spacer()
                    UpdateAvailablePanel(
                        release: availableUpdate,
                        currentVersion: currentBundleVersion,
                        onDismissVersion: {
                            appModel.dismissAvailableUpdate()
                        },
                        onNotNow: {
                            hasDeferredUpdatePanel = true
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                .zIndex(10)
            }
        }
        .task {
            mapModel.realLocationDisplayMapper = { [weak appModel] coordinate in
                appModel?.mapDisplayCoordinateForRealLocation(coordinate) ?? coordinate
            }
            await appModel.restorePairingStatus()
            if let interruptedLocation = appModel.interruptedSession?.lastReportedLocation {
                mapModel.center(on: interruptedLocation)
            }
            mapModel.prepareCurrentLocation(
                recenter: appModel.interruptedSession == nil
            )
            if isShowingDeviceSetup {
                appModel.deviceSetupWasPresented()
            }
        }
        .onChange(of: appModel.shouldPresentDeviceSetup) { _, shouldPresent in
            guard shouldPresent else { return }
            isShowingDeviceSetup = true
            appModel.deviceSetupWasPresented()
        }
        .onChange(of: isPaired) { _, nowPaired in
            guard nowPaired else { return }
            recoveredSessionError = nil
            walkingSimulation.clearFailureAfterPairing()
            joystickController.clearError()
        }
        .onChange(of: appModel.deviceSession.phase) { oldPhase, newPhase in
            walkingSimulation.handleDeviceSessionPhase(
                newPhase,
                appModel: appModel
            )
            joystickController.handleDeviceSessionPhase(
                newPhase,
                appModel: appModel
            )

            switch newPhase {
            case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
                shouldRefreshRealLocationWhenActive = false
                mapModel.invalidateRealLocationCache()
            case .active:
                shouldRefreshRealLocationWhenActive = false
                mapModel.invalidateRealLocationCache()
                let wasActive: Bool
                if case .active = oldPhase {
                    wasActive = true
                } else {
                    wasActive = false
                }
                if !wasActive,
                   !walkingSimulation.locksDestination,
                   !joystickController.isActive,
                   let effective = appModel.activeDisplayTarget,
                   let sample = appModel.activeRandomizationSample
                {
                    focusFixedSimulatedLocation(
                        at: effective.coordinate,
                        randomRadiusMetres: sample.appliedRadiusMetres
                    )
                }
            case .idle:
                mapModel.stopFollowingSimulatedLocation()
                if oldPhase == .stopping, shouldClearLocationAfterRestoration {
                    shouldClearLocationAfterRestoration = false
                    walkingSimulation.reset()
                    walkingRoutePlanner.clear()
                    joystickController.reset()
                    mapModel.clearSelectedLocation()
                    shouldRefreshRealLocationWhenActive = false
                    isLocatingRealLocationAfterRestoration = true
                    mapModel.refreshRealLocationAfterRestoration()
                }
            case .failed:
                shouldClearLocationAfterRestoration = false
                mapModel.stopFollowingSimulatedLocation()
            }

            guard oldPhase == .stopping, newPhase == .idle else { return }
            guard !isLocatingRealLocationAfterRestoration else { return }
            shouldRefreshRealLocationWhenActive = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                guard shouldRefreshRealLocationWhenActive, scenePhase == .active else { return }
                shouldRefreshRealLocationWhenActive = false
                guard case .idle = appModel.deviceSession.phase else { return }
                mapModel.showRealLocationAfterSession()
            }
        }
        .onChange(of: walkingSimulation.phase) { oldPhase, newPhase in
            if newPhase == .walking && oldPhase != .walking && oldPhase != .paused {
                if let coord = walkingSimulation.currentCoordinate ?? walkingSimulation.plannedRoute?.startCoordinate {
                    mapModel.beginFollowingSimulatedLocation(
                        at: coord,
                        initialDistance: walkingSimulation.mode.initialCameraFollowDistance
                    )
                }
            }
        }
        .onChange(of: trackedRouteCoordinate) { _, newCoord in
            guard let newCoord, walkingSimulation.phase == .walking else { return }
            mapModel.followSimulatedLocation(
                at: CLLocationCoordinate2D(latitude: newCoord.latitude, longitude: newCoord.longitude)
            )
        }
        .onChange(of: trackedJoystickCoordinate) { _, newCoord in
            guard let newCoord, joystickController.isActive else { return }
            mapModel.followSimulatedLocation(
                at: CLLocationCoordinate2D(latitude: newCoord.latitude, longitude: newCoord.longitude)
            )
        }
        .onChange(of: appModel.movementSpeeds) { _, newSpeeds in
            walkingSimulation.highSpeedUnlocked = newSpeeds.isHighSpeedUnlocked
            walkingSimulation.naturalSpeedVariationEnabled = newSpeeds.isNaturalSpeedVariationEnabled
            joystickController.highSpeedUnlocked = newSpeeds.isHighSpeedUnlocked
            guard walkingSimulation.phase == .idle, walkingSimulation.plannedRoute != nil else { return }
            walkingSimulation.targetSpeedMetresPerSecond = newSpeeds.speed(for: walkingSimulation.mode)
        }
        .onChange(of: appModel.deviceSession.networkScenario) { oldScenario, newScenario in
            if oldScenario != newScenario && dismissedNetworkBannerScenario != newScenario {
                dismissedNetworkBannerScenario = nil
            }
        }
        .onChange(of: mapModel.selectedLocation?.id) { _, selectedLocationID in
            guard !walkingSimulation.locksDestination, !walkingRoutePlanner.isDrawingManualRoute else { return }
            guard let destination = walkingRoutePlanner.destination else { return }
            if destination.id != selectedLocationID {
                walkingSimulation.reset()
                walkingRoutePlanner.clearPlannedPreviewPreservingStops()
            }
        }
        .onChange(of: mapModel.isFindingRealLocation) { _, isFindingRealLocation in
            guard isLocatingRealLocationAfterRestoration, !isFindingRealLocation else { return }
            isLocatingRealLocationAfterRestoration = false
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            appModel.deviceSession.appDidBecomeActive()

            guard shouldRefreshRealLocationWhenActive else { return }
            shouldRefreshRealLocationWhenActive = false
            guard case .idle = appModel.deviceSession.phase else { return }
            mapModel.showRealLocationAfterSession()
        }
        .sheet(isPresented: $isShowingDeviceSetup) {
            PairingSetupView()
                .environment(appModel)
                .environment(\.locale, appModel.resolvedLocale)
                .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
                .environment(appModel)
                .environment(\.locale, appModel.resolvedLocale)
                .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .sheet(isPresented: $isShowingCellularShortcutSetup) {
            NavigationStack {
                CellularShortcutSettingsView(isPresentedAsSheet: true)
            }
            .environment(appModel)
            .environment(\.locale, appModel.resolvedLocale)
            .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .sheet(isPresented: $isShowingSavedPlaces) {
            SavedPlacesView(
                favourites: appModel.favouriteLocations,
                history: appModel.locationHistory,
                shouldShowFavouriteReorderHint: !appModel.hasSeenFavouriteReorderHint,
                isFavourite: appModel.isFavourite,
                onSelect: { target in
                    guard !isSelectionLocked else { return }
                    mapModel.show(target)
                },
                onToggleFavourite: appModel.toggleFavourite,
                onDeleteFavourite: appModel.removeFavourite,
                onMoveFavourites: appModel.moveFavouriteLocations,
                onDismissFavouriteReorderHint: appModel.dismissFavouriteReorderHint,
                onRenameFavourite: appModel.renameFavourite,
                onDeleteHistory: appModel.removeFromHistory,
                onClearFavourites: appModel.clearFavouriteLocations,
                onClearHistory: appModel.clearLocationHistory
            )
            .environment(\.locale, appModel.resolvedLocale)
            .environment(\.layoutDirection, appModel.layoutDirection)
        }
        .sheet(isPresented: $isShowingGPXImporter) {
            CopyDocumentImportPicker(
                contentTypes: RoamDocumentContentTypes.gpxImportTypes,
                onPickFile: { url in
                    isShowingGPXImporter = false
                    importGPXFile(from: url)
                },
                onCancel: {
                    isShowingGPXImporter = false
                }
            )
        }
        .sheet(item: $exportedGPXDocument, onDismiss: {
            cleanupExportedGPXFile()
        }) { document in
            DocumentExportPicker(
                url: document.url,
                onExport: { _ in
                    exportedGPXDocument = nil
                },
                onCancel: {
                    exportedGPXDocument = nil
                }
            )
        }
    }

    // MARK: - Interactive Map Layer

    private var interactiveMapLayer: some View {
        MapReader { proxy in
            ZStack {
                TimelineView(.animation(paused: !shouldAnimateMovingMarker)) { timeline in
                    Map(position: $mapModel.cameraPosition, selection: $selectedMapFeature) {
                        // Planned route polyline & clear Start / End markers
                        if let route = walkingRoutePlanner.plannedRoute {
                            MapPolyline(coordinates: route.coordinates)
                                .stroke(
                                    .blue,
                                    style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                                )

                            if let startCoord = route.startCoordinate {
                                Annotation(AppLocalization.string("Start"), coordinate: startCoord) {
                                    RouteEndpointBadge(kind: .start)
                                }
                            }

                            ForEach(Array(route.intermediateStopCoordinates.enumerated()), id: \.offset) { index, stopCoord in
                                Annotation(AppLocalization.format("Stop %lld", index + 1), coordinate: stopCoord) {
                                    ManualWaypointDot(index: index + 1, tint: .indigo)
                                }
                            }

                            if let endCoord = route.endCoordinate {
                                let endName = walkingSimulation.destination?.name
                                    ?? walkingRoutePlanner.destination?.name
                                    ?? AppLocalization.string("Destination")
                                Annotation(endName, coordinate: endCoord) {
                                    RouteEndpointBadge(kind: .end)
                                }
                            }
                        }

                        // Live manual / freehand route drawing preview
                        if walkingRoutePlanner.isDrawingManualRoute {
                            let previewCoords = walkingRoutePlanner.manualPreviewCoordinates
                            if previewCoords.count >= 2 {
                                MapPolyline(coordinates: previewCoords)
                                    .stroke(
                                        .cyan,
                                        style: StrokeStyle(
                                            lineWidth: 5,
                                            lineCap: .round,
                                            lineJoin: .round,
                                            dash: walkingRoutePlanner.manualDrawingMode == .points ? [10, 6] : []
                                        )
                                    )
                            }

                            if let startAnchor = walkingRoutePlanner.manualStartAnchor {
                                Annotation(AppLocalization.string("Start"), coordinate: startAnchor.coordinate) {
                                    RouteEndpointBadge(kind: .start)
                                }
                            }

                            if walkingRoutePlanner.manualDrawingMode == .points {
                                ForEach(Array(walkingRoutePlanner.manualWaypoints.enumerated()), id: \.offset) { index, coord in
                                    Annotation(AppLocalization.format("Waypoint %lld", index + 1), coordinate: coord) {
                                        ManualWaypointDot(index: index + 1)
                                    }
                                }
                            }

                            if let fixedDest = walkingRoutePlanner.fixedDestination {
                                Annotation(fixedDest.name, coordinate: fixedDest.coordinate) {
                                    RouteEndpointBadge(kind: .end)
                                }
                            }
                        }

                        if walkingRoutePlanner.plannedRoute == nil,
                           !walkingRoutePlanner.isDrawingManualRoute,
                           !walkingRoutePlanner.intermediateStops.isEmpty
                        {
                            ForEach(Array(walkingRoutePlanner.intermediateStops.enumerated()), id: \.offset) { index, stop in
                                Annotation(AppLocalization.format("Stop %lld", index + 1), coordinate: stop.coordinate) {
                                    ManualWaypointDot(index: index + 1, tint: .indigo)
                                }
                            }
                        }

                        if shouldShowRealLocation {
                            UserAnnotation()
                        }

                        // Active fixed-location randomization range circle & effective beacon
                        if isFixedLocationSessionActive {
                            if let activeRandom = appModel.activeRandomizationSample {
                                MapCircle(
                                    center: activeRandom.anchorCoordinate,
                                    radius: activeRandom.appliedRadiusMetres
                                )
                                .foregroundStyle(.green.opacity(0.14))
                                .stroke(
                                    .green.opacity(0.75),
                                    style: StrokeStyle(lineWidth: 1.8, dash: [6, 4])
                                )

                                if activeRandom.offsetDistanceMetres >= 0.5 {
                                    Annotation(
                                        appModel.activeAnchorTarget?.name ?? "",
                                        coordinate: activeRandom.anchorCoordinate
                                    ) {
                                        RandomAnchorCenterDot()
                                    }
                                    .annotationTitles(.hidden)
                                }
                            }

                            if let activeEffective = appModel.activeDisplayTarget {
                                Annotation(activeEffective.name, coordinate: activeEffective.coordinate) {
                                    ActiveSimulatedLocationBeacon()
                                }
                            }
                        }

                        if let target = mapModel.selectedLocation,
                           walkingRoutePlanner.plannedRoute == nil,
                           !walkingRoutePlanner.isDrawingManualRoute,
                           !joystickController.isActive
                        {
                            let isRepresentingActiveFixed = isFixedLocationSessionActive
                                && appModel.matchesActiveTarget(target)

                            if !isRepresentingActiveFixed {
                                if appModel.locationRandomization.isEnabled {
                                    MapCircle(
                                        center: target.coordinate,
                                        radius: appModel.locationRandomization.radiusMetres
                                    )
                                    .foregroundStyle(.blue.opacity(0.12))
                                    .stroke(
                                        .blue.opacity(0.65),
                                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                                    )
                                }

                                Marker(target.name, coordinate: target.coordinate)
                                    .tint(.blue)
                            }
                        }

                        // Smoothly interpolated moving marker for Route or Joystick
                        if let marker = activeMovingMarker(at: timeline.date) {
                            Annotation(marker.label, coordinate: marker.coordinate) {
                                MovingSimulationBeacon(
                                    symbol: marker.symbol,
                                    tint: marker.tint
                                )
                            }
                        }
                    }
                    .roamControlMapStyle(appModel.mapDisplayStyle)
                    .mapFeatureSelectionAccessory(nil)
                    .mapFeatureSelectionDisabled { feature in
                        !canSelectMapFeatures || feature.kind == .territory
                    }
                    .mapControls {
                        MapScaleView()
                    }
                    .onMapCameraChange(frequency: .continuous) { context in
                        mapModel.handleCameraChange(context.camera, region: context.region, isEnd: false)
                    }
                    .onMapCameraChange(frequency: .onEnd) { context in
                        mapModel.handleCameraChange(context.camera, region: context.region, isEnd: true)
                    }
                    .onChange(of: selectedMapFeature) { _, feature in
                        guard let feature else { return }
                        selectedMapFeature = nil
                        guard canSelectMapFeatures, feature.kind != .territory else { return }
                        Task { await mapModel.selectMapFeature(feature) }
                    }
                    .simultaneousGesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                let point = value.location
                                if isSearchFocused {
                                    isSearchFocused = false
                                    return
                                }

                                if walkingRoutePlanner.isDrawingManualRoute {
                                    guard walkingRoutePlanner.manualDrawingMode == .points,
                                          let coordinate = proxy.convert(point, from: .local)
                                    else { return }
                                    walkingRoutePlanner.addManualPoint(coordinate)
                                    return
                                }

                                guard !isSelectionLocked else { return }
                                guard let coordinate = proxy.convert(point, from: .local) else { return }
                                Task { await mapModel.selectDroppedPin(at: coordinate) }
                            }
                    )
                }

                // Single-finger Freehand drawing overlay with two-finger map passthrough
                if walkingRoutePlanner.isDrawingManualRoute && walkingRoutePlanner.manualDrawingMode == .freehand {
                    FreehandDrawingOverlay(
                        isEnabled: true,
                        onStrokeBegan: { point in
                            guard let coordinate = proxy.convert(point, from: .local) else { return }
                            walkingRoutePlanner.beginFreehandStroke(at: coordinate)
                        },
                        onStrokePoint: { point in
                            guard let coordinate = proxy.convert(point, from: .local) else { return }
                            walkingRoutePlanner.appendFreehandPoint(coordinate)
                        },
                        onStrokeEnded: {
                            walkingRoutePlanner.finishFreehandStroke()
                        },
                        onStrokeCancelled: {
                            walkingRoutePlanner.cancelFreehandStroke()
                        }
                    )
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Overlay Chrome

    private var topActionRow: some View {
        HStack {
            Button {
                isShowingDeviceSetup = true
            } label: {
                ConnectionBadge(
                    state: appModel.connectionState,
                    isRecoveringConnection: appModel.deviceSession.isRecoveringConnection,
                    pairingFailed: isPairingFailed
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens device pairing setup")

            Spacer()

            HStack(spacing: 10) {
                Button {
                    isShowingSavedPlaces = true
                } label: {
                    Image(systemName: "heart.text.square.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .roamGlassCircle(size: 44, interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Favourites and history")

                Button {
                    isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .roamGlassCircle(size: 44, interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
        }
    }

    private var connectionRecoveryBanner: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(.orange)

            Text("Reconnecting location session…")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .roamGlassPill(tint: .orange.opacity(0.18))
        .transition(.opacity)
    }

    private var pairingPromptBanner: some View {
        Button {
            isShowingDeviceSetup = true
        } label: {
            HStack(spacing: 12) {
                if case .showingPIN(let pin) = appModel.onDevicePairing.phase {
                    Image(systemName: "key.radiowaves.forward.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            AppLocalization.format(
                                "Pairing Code: %@",
                                OnDevicePairingCoordinator.formatNotificationPIN(pin)
                            )
                        )
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.blue)

                        Text("Enter this six-digit code in Settings, or tap for details.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if appModel.onDevicePairing.isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pairing in progress…")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Tap to open Device Setup")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if isPairingFailed {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pairing Invalid — Tap to Re-pair")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("iOS no longer trusts the previous pairing record")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pair this iPhone")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Required before location control")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .roamGlassCard(cornerRadius: 18, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var shouldShowNetworkScenarioBanner: Bool {
        let scenario = appModel.deviceSession.networkScenario
        guard scenario.localizedHomeBannerTitle != nil else { return false }
        guard dismissedNetworkBannerScenario != scenario else { return false }
        guard !needsPairingPrompt, !appModel.deviceSession.isRecoveringConnection else { return false }
        return true
    }

    @ViewBuilder
    private var networkScenarioBanner: some View {
        let scenario = appModel.deviceSession.networkScenario
        if let title = scenario.localizedHomeBannerTitle,
           let detail = scenario.localizedHomeBannerDetail
        {
            let accent: Color = scenario == .offlineNoNetwork ? .orange : .teal
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: scenario.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
                    .padding(.top, 1)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Button {
                    dismissedNetworkBannerScenario = scenario
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss network tip")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .roamGlassCard(cornerRadius: 16, tint: accent.opacity(0.08))
            .transition(.opacity)
        }
    }

    private var floatingMapControlsRow: some View {
        HStack {
            Spacer()

            VStack(spacing: 10) {
                if shouldShowMapCompass {
                    Button(action: resetMapHeading) {
                        CompassRoseDial()
                            .rotationEffect(.degrees(-normalisedMapHeading))
                            .roamGlassCircle(size: 44, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Return map to north")
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }

                if let movingCoordinate = activeMovingFollowCoordinate {
                    Button {
                        resumeFollowingSimulatedLocation(at: movingCoordinate)
                    } label: {
                        Image(systemName: mapModel.isFollowingSimulatedLocation ? "location.fill" : "location")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(mapModel.isFollowingSimulatedLocation ? .white : .blue)
                            .roamGlassCircle(
                                size: 44,
                                tint: mapModel.isFollowingSimulatedLocation ? .blue : nil,
                                interactive: true
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        mapModel.isFollowingSimulatedLocation
                            ? "Following simulated location"
                            : "Follow simulated location"
                    )
                } else if isLocationSessionActive, appModel.activeDisplayTarget != nil {
                    Button {
                        switchToCurrentEffectiveLocation()
                    } label: {
                        Image(systemName: "location.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .roamGlassCircle(
                                size: 44,
                                tint: .green,
                                interactive: true
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Switch to active location")
                } else if canRequestRealLocation {
                    Button {
                        showCurrentLocationNorthUp()
                    } label: {
                        Group {
                            if mapModel.isFindingRealLocation {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "location.fill")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.blue)
                            }
                        }
                        .roamGlassCircle(size: 44, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(mapModel.isFindingRealLocation)
                    .accessibilityLabel("Show my current location")
                }
            }
        }
    }

    @ViewBuilder
    private var bottomControlSurface: some View {
        if isLocatingRealLocationAfterRestoration {
            RestoringRealLocationCard()
        } else if joystickController.isActive {
            JoystickOverlayView(
                currentSpeedMetresPerSecond: joystickController.currentSpeedMetresPerSecond,
                maxSpeedMetresPerSecond: Binding(
                    get: { joystickController.maxSpeedMetresPerSecond },
                    set: { joystickController.maxSpeedMetresPerSecond = $0 }
                ),
                isSessionActive: joystickController.isSessionRunning || isLocationSessionActive,
                isPaired: isPaired,
                unit: appModel.routeUnit,
                locale: appModel.resolvedLocale,
                speedRange: RouteMovementMode.walking.minSpeedMetresPerSecond...RouteMovementMode.driving.maxSpeedMetresPerSecond(
                    highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked
                ),
                onVectorChange: { dx, dy in
                    joystickController.updateVector(dx: dx, dy: dy)
                },
                onStopAndRestore: {
                    shouldClearLocationAfterRestoration = true
                    mapModel.stopFollowingSimulatedLocation()
                    joystickController.stopAndRestore(using: appModel)
                },
                onClose: {
                    let finalTarget = joystickController.close()
                    mapModel.stopFollowingSimulatedLocation()
                    if let finalTarget {
                        mapModel.selectedLocation = finalTarget
                    }
                },
                onOpenPairingSetup: {
                    isShowingDeviceSetup = true
                }
            )
        } else if walkingRoutePlanner.isDrawingManualRoute {
            ManualRouteDrawingCard(
                drawingMode: Binding(
                    get: { walkingRoutePlanner.manualDrawingMode },
                    set: { walkingRoutePlanner.manualDrawingMode = $0 }
                ),
                movementMode: walkingRoutePlanner.selectedMode,
                pointCount: walkingRoutePlanner.manualPointCount,
                strokeCount: walkingRoutePlanner.manualStrokeCount,
                totalDistanceMetres: walkingRoutePlanner.manualTotalDistanceMetres,
                unit: appModel.routeUnit,
                locale: appModel.resolvedLocale,
                fixedDestinationName: walkingRoutePlanner.fixedDestination?.name,
                canUndo: walkingRoutePlanner.canUndoManual,
                canClear: walkingRoutePlanner.canClearManual,
                canUseRoute: walkingRoutePlanner.canFinalizeManualRoute,
                onUndo: walkingRoutePlanner.undoManualStep,
                onClear: walkingRoutePlanner.clearManualPoints,
                onUseRoute: finalizeManualRoute,
                onCancel: walkingRoutePlanner.cancelManualRoute
            )
        } else if let route = walkingRoutePlanner.plannedRoute,
                  let destination = walkingRoutePlanner.destination
        {
            WalkingRoutePreviewCard(
                route: route,
                destination: walkingSimulation.destination ?? destination,
                startLabel: walkingRoutePlanner.routeStartLabel,
                simulation: walkingSimulation,
                routeUnit: appModel.routeUnit,
                locale: appModel.resolvedLocale,
                isPaired: isPaired,
                isRecoveringConnection: appModel.deviceSession.isRecoveringConnection,
                isCoordinateCorrectionActive: appModel.isCoordinateCorrectionActive,
                isCustomSpeedConfigured: appModel.movementSpeeds.isCustomized(for: walkingSimulation.mode),
                onModeChange: { newMode in
                    walkingRoutePlanner.selectedMode = newMode
                    walkingSimulation.prepare(
                        route: walkingSimulation.plannedRoute ?? route,
                        mode: newMode,
                        destination: walkingSimulation.destination ?? destination,
                        targetSpeed: appModel.speed(for: newMode),
                        highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
                        naturalSpeedVariationEnabled: appModel.movementSpeeds.isNaturalSpeedVariationEnabled
                    )
                },
                onSpeedChange: { speed in
                    walkingSimulation.targetSpeedMetresPerSecond = speed
                    appModel.setMovementSpeed(speed, for: walkingSimulation.mode)
                },
                onResetSpeed: {
                    let defaultSpeed = walkingSimulation.mode.defaultSpeedMetresPerSecond
                    walkingSimulation.targetSpeedMetresPerSecond = defaultSpeed
                    appModel.setMovementSpeed(defaultSpeed, for: walkingSimulation.mode)
                },
                onExportGPX: {
                    exportRouteAsGPX(
                        route: walkingSimulation.plannedRoute ?? route,
                        name: (walkingSimulation.destination ?? destination).name
                    )
                },
                onStart: {
                    Task { await walkingSimulation.start(using: appModel) }
                },
                onTogglePause: walkingSimulation.togglePause,
                onReturnTrip: {
                    guard let returned = walkingSimulation.prepareReturnTrip() else { return }
                    walkingRoutePlanner.retargetExistingRoute(
                        to: returned.destination,
                        reversedRoute: returned.route,
                        startLabel: destination.name
                    )
                    mapModel.show(returned.route)
                },
                onChooseNewLocation: {
                    walkingSimulation.reset()
                    walkingRoutePlanner.clear()
                    mapModel.stopFollowingSimulatedLocation()
                    mapModel.clearSelectedLocation()
                },
                onStop: {
                    shouldClearLocationAfterRestoration = true
                    mapModel.stopFollowingSimulatedLocation()
                    walkingSimulation.stop(using: appModel)
                },
                onDone: {
                    walkingSimulation.reset()
                    walkingRoutePlanner.clear()
                    mapModel.show(destination)
                },
                onOpenPairingSetup: {
                    isShowingDeviceSetup = true
                }
            )
        } else {
            LocationSelectionCard(
                location: mapModel.selectedLocation,
                activeAnchorTarget: appModel.activeAnchorTarget,
                activeDisplayTarget: appModel.activeDisplayTarget,
                activeRandomizationSample: appModel.activeRandomizationSample,
                isRandomizationEnabled: appModel.locationRandomization.isEnabled,
                configuredRandomRadiusMetres: appModel.locationRandomization.wholeMetresRadius,
                isFavourite: mapModel.selectedLocation.map(appModel.isFavourite) ?? false,
                isPaired: isPaired,
                sessionPhase: appModel.deviceSession.phase,
                isRecoveringConnection: appModel.deviceSession.isRecoveringConnection,
                isCoordinateCorrectionActive: appModel.isCoordinateCorrectionActive,
                willApplyCoordinateCorrection: willSelectedLocationApplyCoordinateCorrection,
                locationCompatibilityMode: appModel.locationCompatibilityMode,
                networkScenario: appModel.deviceSession.networkScenario,
                cellularShortcut: appModel.cellularShortcut,
                selectedMovementMode: Binding(
                    get: { walkingRoutePlanner.selectedMode },
                    set: { walkingRoutePlanner.selectedMode = $0 }
                ),
                intermediateStops: walkingRoutePlanner.intermediateStops,
                canAddSelectedAsStop: mapModel.selectedLocation.map(walkingRoutePlanner.canAddIntermediateStop) ?? false,
                isPreviewingRoute: walkingRoutePlanner.isLoading,
                routeError: walkingRoutePlanner.errorMessage,
                onToggleFavourite: {
                    guard let target = mapModel.selectedLocation else { return }
                    appModel.toggleFavourite(target)
                },
                onClearSelection: {
                    walkingSimulation.reset()
                    walkingRoutePlanner.clearPlannedPreviewPreservingStops()
                    mapModel.clearSelectedLocation()
                },
                onPreviewRoute: previewSelectedRoute,
                onAddSelectedAsStop: {
                    guard let target = mapModel.selectedLocation else { return }
                    walkingRoutePlanner.addIntermediateStop(target)
                    mapModel.clearSelectedLocation()
                },
                onRemoveIntermediateStop: { index in
                    walkingRoutePlanner.removeIntermediateStop(at: index)
                },
                onClearIntermediateStops: {
                    walkingRoutePlanner.clearIntermediateStops()
                },
                onDrawManualRoute: startManualRouteDrawing,
                onImportGPX: {
                    isShowingGPXImporter = true
                },
                onOpenJoystick: launchJoystick,
                onStart: {
                    guard let target = mapModel.selectedLocation else { return }
                    shouldRefreshRealLocationWhenActive = false
                    mapModel.show(target)
                    Task {
                        await appModel.startLocationSession(at: target)
                        if let effective = appModel.activeDisplayTarget,
                           let sample = appModel.activeRandomizationSample
                        {
                            focusFixedSimulatedLocation(
                                at: effective.coordinate,
                                randomRadiusMetres: sample.appliedRadiusMetres
                            )
                        }
                    }
                },
                onStop: {
                    shouldClearLocationAfterRestoration = true
                    mapModel.stopFollowingSimulatedLocation()
                    appModel.stopLocationSession()
                },
                onSwitchToActiveLocation: switchToCurrentEffectiveLocation,
                onRerollRandomLocation: rerollActiveRandomLocation,
                onChangeCompatibilityMode: { mode in
                    appModel.setLocationCompatibilityMode(mode)
                },
                onToggleManualCoordinateDatum: {
                    guard let current = mapModel.selectedLocation else { return }
                    let toggledSource: CoordinateSource =
                        current.coordinateSource == .manualCoordinates ? .mapSelection : .manualCoordinates
                    let updated = current.withCoordinateSource(toggledSource)
                    mapModel.selectedLocation = updated
                    if isLocationSessionActive, appModel.matchesActiveTarget(current) {
                        _ = appModel.updateActiveCoordinateSource(toggledSource)
                    }
                },
                onToggleCellularData: { action in
                    appModel.deviceSession.triggerCellularShortcut(action)
                },
                onOpenCellularShortcutSetup: {
                    isShowingCellularShortcutSetup = true
                },
                onOpenPairingSetup: {
                    isShowingDeviceSetup = true
                }
            )
        }
    }

    // MARK: - Actions

    private func previewSelectedRoute() {
        guard let target = mapModel.selectedLocation else { return }
        let mode = walkingRoutePlanner.selectedMode
        let activeSource: LocationTarget?
        if isLocationSessionActive,
           let active = appModel.activeDisplayTarget,
           active.id != target.id
        {
            activeSource = active
        } else {
            activeSource = nil
        }

        Task {
            if let route = await walkingRoutePlanner.preview(
                to: target,
                from: activeSource,
                mode: mode,
                isOffline: appModel.deviceSession.networkScenario.isOffline
            ) {
                walkingSimulation.prepare(
                    route: route,
                    mode: mode,
                    destination: target,
                    targetSpeed: appModel.speed(for: mode),
                    highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
                    naturalSpeedVariationEnabled: appModel.movementSpeeds.isNaturalSpeedVariationEnabled
                )
                mapModel.show(route)
            }
        }
    }

    private func startManualRouteDrawing() {
        let fixedDestination = mapModel.selectedLocation
        let activeSource = isLocationSessionActive ? appModel.activeDisplayTarget : nil
        walkingSimulation.reset()
        walkingRoutePlanner.beginManualRoute(
            fixedDestination: fixedDestination,
            activeSimulatedSource: activeSource,
            mode: walkingRoutePlanner.selectedMode
        )
    }

    private func finalizeManualRoute() {
        guard let result = walkingRoutePlanner.finalizeManualRoute() else { return }
        let mode = walkingRoutePlanner.selectedMode
        mapModel.selectedLocation = result.destination
        walkingSimulation.prepare(
            route: result.route,
            mode: mode,
            destination: result.destination,
            targetSpeed: appModel.speed(for: mode),
            highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
            naturalSpeedVariationEnabled: appModel.movementSpeeds.isNaturalSpeedVariationEnabled
        )
        mapModel.show(result.route)
    }

    private func importGPXFile(from url: URL) {
        guard let result = walkingRoutePlanner.importGPX(from: url) else { return }
        let recordedSpeed = walkingRoutePlanner.importedGPXRecordedSpeedMetresPerSecond
        let mode: RouteMovementMode
        if let recordedSpeed {
            if recordedSpeed > RouteMovementMode.cycling.maxSpeedMetresPerSecond {
                mode = .driving
            } else if recordedSpeed > RouteMovementMode.walking.maxSpeedMetresPerSecond {
                mode = .cycling
            } else {
                mode = walkingRoutePlanner.selectedMode
            }
            walkingRoutePlanner.selectedMode = mode
        } else {
            mode = walkingRoutePlanner.selectedMode
        }
        let initialSpeed = recordedSpeed ?? appModel.speed(for: mode)
        mapModel.selectedLocation = result.destination
        walkingSimulation.prepare(
            route: result.route,
            mode: mode,
            destination: result.destination,
            targetSpeed: initialSpeed,
            highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
            naturalSpeedVariationEnabled: appModel.movementSpeeds.isNaturalSpeedVariationEnabled
        )
        mapModel.show(result.route)
    }

    private func exportRouteAsGPX(route: PlannedRoute, name: String) {
        do {
            let exportSpeed = walkingSimulation.targetSpeedMetresPerSecond > 0
                ? walkingSimulation.targetSpeedMetresPerSecond
                : appModel.speed(for: walkingSimulation.mode)
            let gpxData = try GPXRouteCodec.export(
                coordinates: route.coordinates,
                name: name,
                speedMetresPerSecond: exportSpeed
            )
            let sanitizedName = sanitizedGPXFilename(from: name)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(sanitizedName).gpx")
            try gpxData.write(to: url, options: .atomic)
            pendingExportedGPXURL = url
            exportedGPXDocument = ExportedGPXDocument(url: url)
        } catch {
            mapModel.errorMessage = error.localizedDescription
        }
    }

    private func cleanupExportedGPXFile() {
        guard let url = pendingExportedGPXURL else { return }
        pendingExportedGPXURL = nil
        try? FileManager.default.removeItem(at: url)
    }

    private func sanitizedGPXFilename(from name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = name.unicodeScalars
            .filter { allowed.contains($0) }
            .map(String.init)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
        return filtered.isEmpty ? "roam-control-route" : String(filtered.prefix(64))
    }

    private func launchJoystick() {
        let startTarget: LocationTarget
        if isLocationSessionActive, let active = appModel.activeDisplayTarget {
            startTarget = active
        } else if let selected = mapModel.selectedLocation {
            startTarget = selected
        } else if let realCoordinate = mapModel.lastKnownRealLocationCoordinate {
            let displayCoordinate = appModel.mapDisplayCoordinateForRealLocation(realCoordinate)
            let wasMappedToGCJ = displayCoordinate.latitude != realCoordinate.latitude
                || displayCoordinate.longitude != realCoordinate.longitude
            startTarget = LocationTarget(
                name: AppLocalization.string("Current Location"),
                subtitle: BiDiIsolation.isolateCoordinate(
                    latitude: displayCoordinate.latitude,
                    longitude: displayCoordinate.longitude
                ),
                latitude: displayCoordinate.latitude,
                longitude: displayCoordinate.longitude,
                coordinateSource: wasMappedToGCJ ? .mapSelection : .realLocation
            )
        } else if let mapCenter = mapModel.visibleCamera?.centerCoordinate {
            startTarget = LocationTarget(
                name: AppLocalization.string("Map Center"),
                subtitle: BiDiIsolation.isolateCoordinate(
                    latitude: mapCenter.latitude,
                    longitude: mapCenter.longitude
                ),
                latitude: mapCenter.latitude,
                longitude: mapCenter.longitude,
                coordinateSource: .mapSelection
            )
        } else {
            mapModel.errorMessage = AppLocalization.string("Choose a location on the map before starting the joystick.")
            return
        }

        walkingSimulation.reset()
        walkingRoutePlanner.clear()
        let initialSpeed = appModel.speed(for: walkingRoutePlanner.selectedMode)
        mapModel.beginFollowingSimulatedLocation(
            at: startTarget.coordinate,
            initialDistance: RouteMovementMode.joystickCameraFollowDistance
        )
        Task {
            await joystickController.open(
                startingAt: startTarget,
                maxSpeed: initialSpeed,
                highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
                using: appModel
            )
        }
    }

    private func resumeFollowingSimulatedLocation(at coordinate: CLLocationCoordinate2D) {
        let defaultDistance: CLLocationDistance
        if joystickController.isActive {
            defaultDistance = RouteMovementMode.joystickCameraFollowDistance
        } else if walkingSimulation.locksDestination {
            defaultDistance = walkingSimulation.mode.initialCameraFollowDistance
        } else {
            defaultDistance = RouteMovementMode.walking.initialCameraFollowDistance
        }

        if reduceMotion {
            mapModel.resumeFollowingSimulatedLocation(
                at: coordinate,
                defaultDistance: defaultDistance
            )
        } else {
            withAnimation(.easeInOut(duration: 0.3)) {
                mapModel.resumeFollowingSimulatedLocation(
                    at: coordinate,
                    defaultDistance: defaultDistance
                )
            }
        }
    }

    private func focusFixedSimulatedLocation(
        at coordinate: CLLocationCoordinate2D,
        randomRadiusMetres: Double?
    ) {
        if reduceMotion {
            mapModel.focusFixedSimulatedLocation(
                at: coordinate,
                randomRadiusMetres: randomRadiusMetres
            )
        } else {
            withAnimation(.easeInOut(duration: 0.35)) {
                mapModel.focusFixedSimulatedLocation(
                    at: coordinate,
                    randomRadiusMetres: randomRadiusMetres
                )
            }
        }
    }

    private func switchToCurrentEffectiveLocation() {
        guard isLocationSessionActive, let activeEffective = appModel.activeDisplayTarget else {
            showCurrentLocationNorthUp()
            return
        }

        if !walkingRoutePlanner.isDrawingManualRoute && walkingRoutePlanner.plannedRoute == nil {
            mapModel.selectedLocation = appModel.activeAnchorTarget ?? activeEffective
            mapModel.clearSearch()
        }

        focusFixedSimulatedLocation(
            at: activeEffective.coordinate,
            randomRadiusMetres: appModel.activeRandomizationSample?.appliedRadiusMetres
        )
    }

    private func rerollActiveRandomLocation() {
        let result = appModel.rerollActiveFixedLocation()
        guard result == .updated,
              let effective = appModel.activeDisplayTarget
        else { return }
        focusFixedSimulatedLocation(
            at: effective.coordinate,
            randomRadiusMetres: appModel.activeRandomizationSample?.appliedRadiusMetres
        )
    }

    private func resetMapHeading() {
        if reduceMotion {
            mapModel.resetHeadingToNorth()
        } else {
            withAnimation(.easeInOut(duration: 0.3)) {
                mapModel.resetHeadingToNorth()
            }
        }
    }

    private func showCurrentLocationNorthUp() {
        if reduceMotion {
            mapModel.showCurrentLocation()
        } else {
            withAnimation(.easeInOut(duration: 0.3)) {
                mapModel.showCurrentLocation()
            }
        }
    }

    private func resumeInterruptedSession(_ recovery: SessionRecoveryRecord) {
        recoveredSessionError = nil

        if recovery.isJoystickSession {
            appModel.dismissInterruptedSessionRecovery()
            let target = recovery.lastReportedLocation
            mapModel.selectedLocation = target
            mapModel.beginFollowingSimulatedLocation(
                at: target.coordinate,
                initialDistance: RouteMovementMode.joystickCameraFollowDistance
            )
            Task {
                await joystickController.open(
                    startingAt: target,
                    maxSpeed: appModel.speed(for: .walking),
                    highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
                    using: appModel
                )
            }
            return
        }

        guard recovery.isRouteSession else {
            appModel.dismissInterruptedSessionRecovery()
            mapModel.show(recovery.lastReportedLocation)
            Task { await appModel.startLocationSession(at: recovery.lastReportedLocation) }
            return
        }

        let mode = recovery.resolvedMovementMode ?? .walking
        let targetSpeed = recovery.resolvedTargetSpeedMetresPerSecond ?? appModel.speed(for: mode)
        let origin = recovery.routeOrigin ?? .appleMaps

        // Direct polyline restoration for manual, freehand, or GPX routes when saved remaining waypoints exist.
        if origin != .appleMaps,
           let remainingCoords = recovery.remainingCoordinates,
           remainingCoords.count >= 2,
           let recoveredRoute = PlannedRoute(
               coordinates: remainingCoords,
               origin: origin,
               destinationName: recovery.destination?.name
           ),
           let endCoord = recoveredRoute.endCoordinate
        {
            let destination = recovery.destination ?? LocationTarget(
                name: recoveredRoute.destinationName ?? AppLocalization.string("Destination"),
                subtitle: BiDiIsolation.isolateCoordinate(
                    latitude: endCoord.latitude,
                    longitude: endCoord.longitude
                ),
                latitude: endCoord.latitude,
                longitude: endCoord.longitude,
                coordinateSource: origin == .gpx ? .gpxImport : .mapSelection
            )

            appModel.dismissInterruptedSessionRecovery()
            walkingRoutePlanner.loadRecoveredRoute(
                recoveredRoute,
                destination: destination,
                mode: mode,
                startLabel: recovery.lastReportedLocation.name
            )
            walkingSimulation.prepare(
                route: recoveredRoute,
                mode: mode,
                destination: destination,
                targetSpeed: targetSpeed,
                highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
                naturalSpeedVariationEnabled: appModel.movementSpeeds.isNaturalSpeedVariationEnabled
            )
            mapModel.selectedLocation = destination
            mapModel.show(recoveredRoute)
            Task { await walkingSimulation.start(using: appModel) }
            return
        }

        guard let destination = recovery.destination else {
            appModel.dismissInterruptedSessionRecovery()
            mapModel.show(recovery.lastReportedLocation)
            Task { await appModel.startLocationSession(at: recovery.lastReportedLocation) }
            return
        }

        isPreparingRecoveredSession = true
        Task { @MainActor in
            let plannedRoute: PlannedRoute?
            if let regenerated = await walkingRoutePlanner.preview(
                to: destination,
                from: recovery.lastReportedLocation,
                mode: mode
            ) {
                plannedRoute = regenerated
            } else if let remainingCoords = recovery.remainingCoordinates,
                      remainingCoords.count >= 2,
                      let fallback = PlannedRoute(
                          coordinates: remainingCoords,
                          origin: origin,
                          destinationName: destination.name
                      )
            {
                walkingRoutePlanner.loadRecoveredRoute(
                    fallback,
                    destination: destination,
                    mode: mode,
                    startLabel: recovery.lastReportedLocation.name
                )
                plannedRoute = fallback
            } else {
                plannedRoute = nil
            }

            guard let route = plannedRoute else {
                let fallbackError: String
                switch mode {
                case .walking:
                    fallbackError = AppLocalization.string("The remaining walking route could not be prepared.")
                case .cycling:
                    fallbackError = AppLocalization.string("The remaining cycling route could not be prepared.")
                case .driving:
                    fallbackError = AppLocalization.string("The remaining driving route could not be prepared.")
                }
                recoveredSessionError = walkingRoutePlanner.errorMessage ?? fallbackError
                isPreparingRecoveredSession = false
                return
            }

            appModel.dismissInterruptedSessionRecovery()
            walkingSimulation.prepare(
                route: route,
                mode: mode,
                destination: destination,
                targetSpeed: targetSpeed,
                highSpeedUnlocked: appModel.movementSpeeds.isHighSpeedUnlocked,
                naturalSpeedVariationEnabled: appModel.movementSpeeds.isNaturalSpeedVariationEnabled
            )
            mapModel.selectedLocation = destination
            mapModel.show(route)
            isPreparingRecoveredSession = false
            await walkingSimulation.start(using: appModel)
        }
    }

    private func dismissInterruptedSessionRecovery() {
        recoveredSessionError = nil
        isPreparingRecoveredSession = false
        walkingSimulation.reset()
        walkingRoutePlanner.clear()
        joystickController.reset()
        mapModel.stopFollowingSimulatedLocation()
        appModel.dismissInterruptedSessionRecovery()
        mapModel.showRealLocationAfterSession()
    }

    // MARK: - Derived State

    private var trackedRouteCoordinate: TrackedCoordinate? {
        walkingSimulation.currentCoordinate.map(TrackedCoordinate.init)
    }

    private var trackedJoystickCoordinate: TrackedCoordinate? {
        joystickController.currentCoordinate.map(TrackedCoordinate.init)
    }

    private var shouldAnimateMovingMarker: Bool {
        walkingSimulation.isActivelyMoving || joystickController.isMoving
    }

    private func activeMovingMarker(at date: Date) -> (coordinate: CLLocationCoordinate2D, symbol: String, label: String, tint: Color)? {
        if joystickController.isActive,
           let coord = joystickController.interpolatedCoordinate(at: date)
        {
            return (coord, "gamecontroller.fill", AppLocalization.string("Joystick location"), .indigo)
        }
        if let coord = walkingSimulation.interpolatedCoordinate(at: date) {
            let label: String
            switch walkingSimulation.mode {
            case .walking:
                label = AppLocalization.string("Walking location")
            case .cycling:
                label = AppLocalization.string("Cycling location")
            case .driving:
                label = AppLocalization.string("Driving location")
            }
            return (
                coord,
                walkingSimulation.mode.systemImage,
                label,
                .green
            )
        }
        return nil
    }

    private var activeMovingFollowCoordinate: CLLocationCoordinate2D? {
        if joystickController.isActive, let coord = joystickController.currentCoordinate {
            return coord
        }
        if walkingSimulation.locksDestination, let coord = walkingSimulation.currentCoordinate {
            return coord
        }
        return nil
    }

    private var isFixedLocationSessionActive: Bool {
        isLocationSessionActive
            && !joystickController.isActive
            && !walkingSimulation.locksDestination
            && walkingRoutePlanner.plannedRoute == nil
            && !walkingRoutePlanner.isDrawingManualRoute
    }

    private var activeTransientErrorMessage: String? {
        mapModel.errorMessage ?? joystickController.errorMessage
    }

    private var willSelectedLocationApplyCoordinateCorrection: Bool {
        guard let target = mapModel.selectedLocation else { return false }
        return appModel.requiresCoordinateCorrection(for: target)
    }

    private var currentBundleVersion: String? {
        if let releaseVersion = (Bundle.main.object(forInfoDictionaryKey: "RoamControlReleaseVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !releaseVersion.isEmpty
        {
            return releaseVersion
        }
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    private var isMapSearchDisabled: Bool {
        walkingSimulation.locksDestination
            || walkingRoutePlanner.isDrawingManualRoute
            || joystickController.isActive
    }

    private var isSelectionLocked: Bool {
        walkingSimulation.locksDestination
            || walkingRoutePlanner.isDrawingManualRoute
            || joystickController.isActive
    }

    private var canSelectMapFeatures: Bool {
        !isSearchFocused && !isSelectionLocked
    }

    private var needsPairingPrompt: Bool {
        switch appModel.pairingStatus {
        case .notPaired, .failed:
            true
        case .checking, .importing, .paired:
            false
        }
    }

    private var isSearchingForLocation: Bool {
        isSearchFocused || mapModel.isShowingSuggestions
    }

    private var isPaired: Bool {
        if case .paired = appModel.pairingStatus {
            return true
        }
        return false
    }

    private var isPairingFailed: Bool {
        if case .failed = appModel.pairingStatus {
            return true
        }
        return false
    }

    private var shouldShowRealLocation: Bool {
        switch appModel.deviceSession.phase {
        case .active, .stopping:
            false
        case .idle, .startingTunnel, .discovering, .verifyingTunnel, .connecting, .failed:
            true
        }
    }

    private var canRequestRealLocation: Bool {
        switch appModel.deviceSession.phase {
        case .idle, .failed:
            true
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .active, .stopping:
            false
        }
    }

    private var isLocationSessionActive: Bool {
        if case .active = appModel.deviceSession.phase { return true }
        return false
    }

    private var normalisedMapHeading: Double {
        guard let heading = mapModel.visibleCamera?.heading else { return 0 }
        let remainder = heading.truncatingRemainder(dividingBy: 360)
        return remainder >= 0 ? remainder : remainder + 360
    }

    private var shouldShowMapCompass: Bool {
        let heading = normalisedMapHeading
        return min(heading, 360 - heading) > 1
    }
}

// MARK: - Map Annotations & Controls

private struct ActiveSimulatedLocationBeacon: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.green.opacity(0.24))
                .frame(width: 42, height: 42)

            Circle()
                .fill(Color.green)
                .frame(width: 28, height: 28)
                .overlay {
                    Circle()
                        .strokeBorder(.white, lineWidth: 2.5)
                }
                .overlay {
                    Image(systemName: "location.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        }
    }
}

private struct RandomAnchorCenterDot: View {
    var body: some View {
        Circle()
            .fill(.white)
            .frame(width: 10, height: 10)
            .overlay {
                Circle()
                    .strokeBorder(.green, lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }
}

private struct MovingSimulationBeacon: View {
    let symbol: String
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.24))
                .frame(width: 44, height: 44)

            Circle()
                .fill(tint)
                .frame(width: 32, height: 32)
                .overlay {
                    Circle()
                        .strokeBorder(.white, lineWidth: 2.5)
                }
                .overlay {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        }
    }
}

private struct RouteEndpointBadge: View {
    enum Kind {
        case start
        case end
    }

    let kind: Kind

    var body: some View {
        ZStack {
            Circle()
                .fill(kind == .start ? Color.green : Color.blue)
                .frame(width: 28, height: 28)
                .overlay {
                    Circle()
                        .strokeBorder(.white, lineWidth: 2)
                }
                .overlay {
                    Image(systemName: kind == .start ? "play.fill" : "flag.checkered")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
        }
    }
}

private struct ManualWaypointDot: View {
    let index: Int
    var tint: Color = .cyan

    var body: some View {
        ZStack {
            Circle()
                .fill(tint)
                .frame(width: 22, height: 22)
                .overlay {
                    Circle()
                        .strokeBorder(.white, lineWidth: 2)
                }
                .overlay {
                    Text(verbatim: "\(index)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        }
    }
}

private struct CompassRoseDial: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(.primary.opacity(0.06))

            Circle()
                .strokeBorder(.primary.opacity(0.28), lineWidth: 0.8)

            Text(AppLocalization.string("N"))
                .foregroundStyle(.red)
                .offset(y: -10.5)

            Text(AppLocalization.string("E"))
                .offset(x: 10.5)

            Text(AppLocalization.string("S"))
                .offset(y: 10.5)

            Text(AppLocalization.string("W"))
                .offset(x: -10.5)

            Circle()
                .fill(.primary.opacity(0.65))
                .frame(width: 3, height: 3)
        }
        .font(.system(size: 7.5, weight: .bold, design: .rounded))
        .foregroundStyle(.primary.opacity(0.78))
        .frame(width: 34, height: 34)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private extension View {
    @ViewBuilder
    func roamControlMapStyle(_ style: MapDisplayStyle) -> some View {
        switch style {
        case .standard:
            mapStyle(.standard(elevation: .realistic))
        case .satellite:
            mapStyle(.imagery(elevation: .realistic))
        case .hybrid:
            mapStyle(.hybrid(elevation: .realistic))
        }
    }
}

#Preview {
    HomeView()
        .environment(AppModel())
}
