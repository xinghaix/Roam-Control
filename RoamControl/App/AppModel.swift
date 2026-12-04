import CoreLocation
import Foundation
import Observation
import SwiftUI

struct BackupRestoreSummary: Equatable, Sendable {
    let schemaVersion: Int
    let createdAt: Date
    let favouritesCount: Int
    let historyCount: Int
    let appearance: AppAppearance
    let mapDisplayStyle: MapDisplayStyle
    let routeUnit: RouteUnitPreference
    let locationCompatibilityMode: LocationCompatibilityMode
    let movementSpeeds: MovementSpeedPreferences
    let locationRandomization: LocationRandomizationPreferences
    let cellularShortcut: CellularShortcutPreferences
    let appLanguage: AppLanguage
}

@MainActor
@Observable
final class AppModel {
    private static let onboardingKey = "hasCompletedOnboarding"
    private static let favouritesKey = "favouriteLocations"
    private static let hasSeenFavouriteReorderHintKey = "hasSeenFavouriteReorderHint"
    private static let historyKey = "locationHistory"
    private static let appearanceKey = "appAppearance"
    private static let mapDisplayStyleKey = "mapDisplayStyle"
    private static let routeUnitKey = "routeUnitPreference"
    private static let locationCompatibilityModeKey = "locationCompatibilityMode"
    private static let movementSpeedsKey = "movementSpeedPreferences"
    private static let locationRandomizationKey = "locationRandomizationPreferences"
    private static let cellularShortcutKey = "cellularShortcutPreferences"
    private static let appLanguageKey = "appLanguagePreference"
    private static let activeSessionRecoveryKey = "activeSessionRecovery"

    private let preferences: UserDefaults

    private(set) var hasCompletedOnboarding: Bool
    private(set) var shouldPresentDeviceSetup = false
    private(set) var connectionState: ConnectionState = .notConfigured
    private(set) var pairingStatus: PairingStatus = .checking
    private(set) var selectedTarget: LocationTarget?
    private(set) var activeAnchorTarget: LocationTarget?
    private(set) var activeDisplayTarget: LocationTarget?
    private(set) var activeDeviceTarget: LocationTarget?
    private(set) var activeRandomizationSample: RandomizedCoordinateSample?
    private(set) var favouriteLocations: [LocationTarget]
    private(set) var hasSeenFavouriteReorderHint: Bool
    private(set) var locationHistory: [LocationTarget]
    private(set) var appearance: AppAppearance
    private(set) var mapDisplayStyle: MapDisplayStyle
    private(set) var routeUnit: RouteUnitPreference
    private(set) var locationCompatibilityMode: LocationCompatibilityMode
    private(set) var movementSpeeds: MovementSpeedPreferences
    private(set) var locationRandomization: LocationRandomizationPreferences
    private(set) var cellularShortcut: CellularShortcutPreferences
    private(set) var appLanguage: AppLanguage
    private(set) var interruptedSession: SessionRecoveryRecord?
    private(set) var isRestoringInterruptedSession = false
    private(set) var interruptedSessionError: String?

    private var activeSessionRecovery: SessionRecoveryRecord?
    private var lastRecoverySaveDate: Date?
    private var pendingAnchorTarget: LocationTarget?
    private var pendingDisplayTarget: LocationTarget?
    private var pendingDeviceTarget: LocationTarget?
    private var pendingRandomizationSample: RandomizedCoordinateSample?
    private var restorationReachedActiveSession = false
    private var restorationWasCancelled = false
    private var isStoppingLocationSessionForRestoration = false

    let pairingService: any PairingService
    let onDevicePairing: OnDevicePairingCoordinator
    let deviceSession: LocalDeviceSessionCoordinator
    let updateCoordinator: ReleaseUpdateCoordinator

    init(
        pairingService: any PairingService = SecurePairingService(),
        preferences: UserDefaults = .standard
    ) {
        self.pairingService = pairingService
        self.onDevicePairing = .shared
        self.deviceSession = LocalDeviceSessionCoordinator()
        self.updateCoordinator = ReleaseUpdateCoordinator(preferences: preferences)
        self.preferences = preferences
        let hasCompletedOnboarding = preferences.bool(forKey: Self.onboardingKey)
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.favouriteLocations = Self.locations(forKey: Self.favouritesKey, in: preferences)
        self.hasSeenFavouriteReorderHint = preferences.bool(forKey: Self.hasSeenFavouriteReorderHintKey)
        self.locationHistory = Self.locations(forKey: Self.historyKey, in: preferences)
        self.appearance = AppAppearance(
            rawValue: preferences.string(forKey: Self.appearanceKey) ?? ""
        ) ?? .automatic
        self.mapDisplayStyle = MapDisplayStyle(
            rawValue: preferences.string(forKey: Self.mapDisplayStyleKey) ?? ""
        ) ?? .standard
        self.routeUnit = RouteUnitPreference(
            rawValue: preferences.string(forKey: Self.routeUnitKey) ?? ""
        ) ?? RouteUnitPreference.defaultForLocale(.current)
        self.locationCompatibilityMode = LocationCompatibilityMode(
            rawValue: preferences.string(forKey: Self.locationCompatibilityModeKey) ?? ""
        ) ?? .automatic
        self.movementSpeeds = Self.movementSpeeds(in: preferences)
        self.locationRandomization = Self.locationRandomization(in: preferences)
        let initialCellularShortcut = Self.cellularShortcut(in: preferences)
        self.cellularShortcut = initialCellularShortcut
        self.deviceSession.cellularShortcutPreferences = initialCellularShortcut
        let initialLanguage = AppLanguage(
            rawValue: preferences.string(forKey: Self.appLanguageKey) ?? ""
        ) ?? .system
        self.appLanguage = initialLanguage
        AppLocalization.setActiveLanguage(initialLanguage)
        self.interruptedSession = Self.recoveryRecord(in: preferences)

        deviceSession.onPhaseChange = { [weak self] phase in
            self?.applyDeviceSessionPhase(phase)
        }
        deviceSession.onTurnBackOnAutoCompleted = { [weak self] in
            guard let self else { return }
            if self.isRestoringInterruptedSession {
                self.completeInterruptedSessionRestorationAfterMobileData()
            } else {
                self.deviceSession.dismissMobileDataGuidance()
            }
        }
        onDevicePairing.onOpenPairingRequested = { [weak self] in
            self?.presentDeviceSetup()
        }
    }

    var resolvedLocale: Locale {
        appLanguage.resolvedLocale()
    }

    var layoutDirection: LayoutDirection {
        appLanguage.resolvedIsRightToLeft() ? .rightToLeft : .leftToRight
    }

    var isCoordinateCorrectionActive: Bool {
        guard let activeDisplayTarget, let activeDeviceTarget else { return false }
        return activeDisplayTarget.latitude != activeDeviceTarget.latitude
            || activeDisplayTarget.longitude != activeDeviceTarget.longitude
    }

    func matchesActiveTarget(_ target: LocationTarget) -> Bool {
        if let activeDisplayTarget, activeDisplayTarget.id == target.id {
            return true
        }
        if let activeAnchorTarget, activeAnchorTarget.id == target.id {
            return true
        }
        return false
    }

    var usesMainlandMapProvider: Bool {
        CoordinateConverter.usesMainlandMapProvider(locale: .current)
    }

    func requiresCoordinateCorrection(for displayTarget: LocationTarget) -> Bool {
        CoordinateConverter.requiresCorrection(
            for: displayTarget.coordinate,
            source: displayTarget.coordinateSource,
            mode: locationCompatibilityMode,
            isMainlandMapProvider: usesMainlandMapProvider
        )
    }

    func mapDisplayCoordinateForRealLocation(_ wgs84Coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CoordinateConverter.mapDisplayCoordinateForRealLocation(
            wgs84Coordinate,
            mode: locationCompatibilityMode,
            isMainlandMapProvider: usesMainlandMapProvider
        )
    }

    func deviceTarget(for displayTarget: LocationTarget) -> LocationTarget {
        let converted = CoordinateConverter.deviceCoordinate(
            for: displayTarget.coordinate,
            source: displayTarget.coordinateSource,
            mode: locationCompatibilityMode,
            isMainlandMapProvider: usesMainlandMapProvider
        )
        guard
            converted.latitude != displayTarget.latitude
                || converted.longitude != displayTarget.longitude
        else {
            return displayTarget
        }
        return LocationTarget(
            name: displayTarget.name,
            subtitle: displayTarget.subtitle,
            latitude: converted.latitude,
            longitude: converted.longitude,
            coordinateSource: displayTarget.coordinateSource
        )
    }

    func speed(for mode: RouteMovementMode) -> Double {
        movementSpeeds.speed(for: mode)
    }

    func chooseTarget(_ target: LocationTarget) {
        selectedTarget = target
        addToHistory(target)
    }

    func isFavourite(_ target: LocationTarget) -> Bool {
        favouriteLocations.contains { $0.id == target.id }
    }

    func toggleFavourite(_ target: LocationTarget) {
        if let index = favouriteLocations.firstIndex(where: { $0.id == target.id }) {
            favouriteLocations.remove(at: index)
        } else {
            favouriteLocations.insert(target, at: 0)
        }
        save(favouriteLocations, forKey: Self.favouritesKey)
    }

    func removeFavourite(_ target: LocationTarget) {
        favouriteLocations.removeAll { $0.id == target.id }
        save(favouriteLocations, forKey: Self.favouritesKey)
    }

    func moveFavouriteLocations(from source: IndexSet, to destination: Int) {
        favouriteLocations.move(fromOffsets: source, toOffset: destination)
        save(favouriteLocations, forKey: Self.favouritesKey)
        dismissFavouriteReorderHint()
    }

    func dismissFavouriteReorderHint() {
        guard !hasSeenFavouriteReorderHint else { return }
        hasSeenFavouriteReorderHint = true
        preferences.set(true, forKey: Self.hasSeenFavouriteReorderHintKey)
    }

    func renameFavourite(_ target: LocationTarget, to proposedName: String) {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            !name.isEmpty,
            let index = favouriteLocations.firstIndex(where: { $0.id == target.id })
        else { return }

        let renamed = LocationTarget(
            name: name,
            subtitle: target.subtitle,
            latitude: target.latitude,
            longitude: target.longitude,
            coordinateSource: target.coordinateSource
        )
        favouriteLocations[index] = renamed
        if selectedTarget?.id == target.id {
            selectedTarget = renamed
        }
        save(favouriteLocations, forKey: Self.favouritesKey)
    }

    func removeFromHistory(_ target: LocationTarget) {
        locationHistory.removeAll { $0.id == target.id }
        save(locationHistory, forKey: Self.historyKey)
    }

    func clearLocationHistory() {
        locationHistory = []
        preferences.removeObject(forKey: Self.historyKey)
    }

    func clearFavouriteLocations() {
        favouriteLocations = []
        preferences.removeObject(forKey: Self.favouritesKey)
    }

    func setAppearance(_ appearance: AppAppearance) {
        self.appearance = appearance
        preferences.set(appearance.rawValue, forKey: Self.appearanceKey)
    }

    func setMapDisplayStyle(_ style: MapDisplayStyle) {
        mapDisplayStyle = style
        preferences.set(style.rawValue, forKey: Self.mapDisplayStyleKey)
    }

    func setRouteUnit(_ unit: RouteUnitPreference) {
        routeUnit = unit
        preferences.set(unit.rawValue, forKey: Self.routeUnitKey)
    }

    func setLocationCompatibilityMode(_ mode: LocationCompatibilityMode) {
        locationCompatibilityMode = mode
        preferences.set(mode.rawValue, forKey: Self.locationCompatibilityModeKey)

        if let currentDisplay = activeDisplayTarget, case .active = deviceSession.phase {
            _ = updateSimulatedLocation(
                currentDisplay,
                recordHistory: false,
                anchorTarget: activeAnchorTarget ?? currentDisplay,
                randomizationSample: activeRandomizationSample
            )
        }
    }

    @discardableResult
    func updateActiveCoordinateSource(_ newSource: CoordinateSource) -> ActiveLocationUpdateResult {
        guard let currentDisplay = activeDisplayTarget, case .active = deviceSession.phase else {
            return .unavailable
        }
        let updatedDisplay = currentDisplay.withCoordinateSource(newSource)
        let updatedAnchor = (activeAnchorTarget ?? currentDisplay).withCoordinateSource(newSource)
        return updateSimulatedLocation(
            updatedDisplay,
            recordHistory: false,
            anchorTarget: updatedAnchor,
            randomizationSample: activeRandomizationSample
        )
    }

    func setLocationRandomization(_ randomization: LocationRandomizationPreferences) {
        locationRandomization = randomization
        if let data = try? JSONEncoder().encode(randomization) {
            preferences.set(data, forKey: Self.locationRandomizationKey)
        }
    }

    func setLocationRandomizationEnabled(_ enabled: Bool) {
        var updated = locationRandomization
        updated.setEnabled(enabled)
        setLocationRandomization(updated)
    }

    func setLocationRandomizationRadiusMetres(_ radiusMetres: Double) {
        var updated = locationRandomization
        updated.setRadiusMetres(radiusMetres)
        setLocationRandomization(updated)
    }

    func setCellularShortcut(_ shortcut: CellularShortcutPreferences) {
        cellularShortcut = shortcut
        deviceSession.cellularShortcutPreferences = shortcut
        if let data = try? JSONEncoder().encode(shortcut) {
            preferences.set(data, forKey: Self.cellularShortcutKey)
        }
    }

    func setCellularShortcutEnabled(_ enabled: Bool) {
        var updated = cellularShortcut
        updated.isEnabled = enabled
        setCellularShortcut(updated)
    }

    func setCellularShortcutName(_ name: String) {
        var updated = cellularShortcut
        updated.setShortcutName(name)
        setCellularShortcut(updated)
    }

    func setCellularShortcutAutoRestore(_ enabled: Bool) {
        var updated = cellularShortcut
        updated.autoRestoreWhenReady = enabled
        setCellularShortcut(updated)
    }

    func setCellularReadyFeedbackEnabled(_ enabled: Bool) {
        var updated = cellularShortcut
        updated.readyFeedbackEnabled = enabled
        setCellularShortcut(updated)
    }

    func handleIncomingURL(_ url: URL) {
        if let callback = CellularShortcutCallback.parse(url) {
            deviceSession.handleCellularShortcutCallback(callback)
        }
    }

    func setMovementSpeeds(_ speeds: MovementSpeedPreferences) {
        movementSpeeds = speeds
        if let data = try? JSONEncoder().encode(speeds) {
            preferences.set(data, forKey: Self.movementSpeedsKey)
        }
    }

    func setMovementSpeed(_ speedMetresPerSecond: Double, for mode: RouteMovementMode) {
        var updated = movementSpeeds
        updated.setSpeed(speedMetresPerSecond, for: mode)
        setMovementSpeeds(updated)
    }

    func resetMovementSpeeds() {
        setMovementSpeeds(.default)
    }

    func setAppLanguage(_ language: AppLanguage) {
        AppLocalization.setActiveLanguage(language)
        appLanguage = language
        preferences.set(language.rawValue, forKey: Self.appLanguageKey)
    }

    func exportBackupData() throws -> Data {
        let backup = RoamControlBackup(
            schemaVersion: RoamControlBackup.currentSchemaVersion,
            createdAt: .now,
            favourites: favouriteLocations.map(\.backupLocation),
            history: locationHistory.map(\.backupLocation),
            appearanceRawValue: appearance.rawValue,
            mapDisplayStyleRawValue: mapDisplayStyle.rawValue,
            routeUnitRawValue: routeUnit.rawValue,
            locationCompatibilityRawValue: locationCompatibilityMode.rawValue,
            movementSpeeds: movementSpeeds,
            locationRandomization: locationRandomization,
            cellularShortcut: cellularShortcut,
            languageCode: appLanguage.rawValue
        )
        return try BackupCodec.encode(backup)
    }

    func inspectBackup(from data: Data) throws -> BackupRestoreSummary {
        let backup = try BackupCodec.decode(data: data)
        return try resolvedBackupValues(from: backup).summary
    }

    func restoreBackup(from data: Data) throws -> BackupRestoreSummary {
        let backup = try BackupCodec.decode(data: data)
        let resolved = try resolvedBackupValues(from: backup)

        favouriteLocations = resolved.favourites
        save(favouriteLocations, forKey: Self.favouritesKey)

        locationHistory = resolved.history
        save(locationHistory, forKey: Self.historyKey)

        setAppearance(resolved.summary.appearance)
        setMapDisplayStyle(resolved.summary.mapDisplayStyle)
        setRouteUnit(resolved.summary.routeUnit)
        setLocationCompatibilityMode(resolved.summary.locationCompatibilityMode)
        setMovementSpeeds(resolved.summary.movementSpeeds)
        setLocationRandomization(resolved.summary.locationRandomization)
        setCellularShortcut(resolved.summary.cellularShortcut)
        setAppLanguage(resolved.summary.appLanguage)

        return resolved.summary
    }

    func completeOnboarding() {
        preferences.set(true, forKey: Self.onboardingKey)
        shouldPresentDeviceSetup = true
        hasCompletedOnboarding = true
    }

    func presentDeviceSetup() {
        guard hasCompletedOnboarding else { return }
        shouldPresentDeviceSetup = true
    }

    func deviceSetupWasPresented() {
        shouldPresentDeviceSetup = false
    }

    func resetApp() async throws {
        onDevicePairing.reset()
        deviceSession.reset()
        updateCoordinator.reset()
        try await pairingService.removeRecord()

        if let bundleIdentifier = Bundle.main.bundleIdentifier {
            preferences.removePersistentDomain(forName: bundleIdentifier)
        } else {
            for key in [
                Self.onboardingKey,
                Self.favouritesKey,
                Self.hasSeenFavouriteReorderHintKey,
                Self.historyKey,
                Self.appearanceKey,
                Self.mapDisplayStyleKey,
                Self.routeUnitKey,
                Self.locationCompatibilityModeKey,
                Self.movementSpeedsKey,
                Self.locationRandomizationKey,
                Self.cellularShortcutKey,
                Self.appLanguageKey,
                Self.activeSessionRecoveryKey,
            ] {
                preferences.removeObject(forKey: key)
            }
        }

        selectedTarget = nil
        activeAnchorTarget = nil
        activeDisplayTarget = nil
        activeDeviceTarget = nil
        activeRandomizationSample = nil
        pendingAnchorTarget = nil
        pendingDisplayTarget = nil
        pendingDeviceTarget = nil
        pendingRandomizationSample = nil
        favouriteLocations = []
        hasSeenFavouriteReorderHint = false
        locationHistory = []
        appearance = .automatic
        mapDisplayStyle = .standard
        routeUnit = RouteUnitPreference.defaultForLocale(.current)
        locationCompatibilityMode = .automatic
        movementSpeeds = .default
        locationRandomization = .default
        cellularShortcut = .default
        deviceSession.cellularShortcutPreferences = .default
        AppLocalization.setActiveLanguage(.system)
        appLanguage = .system
        interruptedSession = nil
        activeSessionRecovery = nil
        lastRecoverySaveDate = nil
        isRestoringInterruptedSession = false
        interruptedSessionError = nil
        restorationWasCancelled = false
        pairingStatus = .notPaired
        connectionState = .notConfigured
        shouldPresentDeviceSetup = false
        hasCompletedOnboarding = false
    }

    func restorePairingStatus() async {
        pairingStatus = .checking

        do {
            if let summary = try await pairingService.storedRecord() {
                pairingStatus = .paired(summary)
                if deviceSession.phase == .idle {
                    connectionState = .ready
                }
            } else {
                pairingStatus = .notPaired
                connectionState = .notConfigured
            }
        } catch {
            pairingStatus = .failed(message: error.localizedDescription)
            connectionState = .failed(message: error.localizedDescription)
        }
    }

    func importPairingRecord(from url: URL) async {
        pairingStatus = .importing

        do {
            let summary = try await pairingService.importRecord(from: url)
            if case .failed = deviceSession.phase {
                deviceSession.stop()
            }
            interruptedSessionError = nil
            pairingStatus = .paired(summary)
            if deviceSession.phase == .idle {
                connectionState = .ready
            }
        } catch {
            pairingStatus = .failed(message: error.localizedDescription)
            connectionState = .failed(message: error.localizedDescription)
        }
    }

    func startOnDevicePairing() {
        onDevicePairing.start { [weak self] record, hostAltIRK in
            guard let self else {
                throw PairingServiceError.corruptStoredRecord
            }

            let summary = try await self.pairingService.storeGeneratedRecord(
                record,
                hostAltIRK: hostAltIRK
            )
            if case .failed = self.deviceSession.phase {
                self.deviceSession.stop()
            }
            self.interruptedSessionError = nil
            self.pairingStatus = .paired(summary)
            if self.deviceSession.phase == .idle {
                self.connectionState = .ready
            }
            return summary
        }
    }

    func invalidatePairingAfterRejection(
        _ message: String = PairingFailureClassifier.canonicalRevokedMessage
    ) {
        let resolvedMessage = message.isEmpty
            ? PairingFailureClassifier.canonicalRevokedMessage
            : message
        pairingStatus = .failed(message: resolvedMessage)
        connectionState = .failed(message: resolvedMessage)
        Task { [pairingService] in
            try? await pairingService.removeRecord()
        }
    }

    func cancelOnDevicePairing() {
        onDevicePairing.cancel()
    }

    func startLocationSession(at target: LocationTarget) async {
        let sample = LocationRandomizer.sample(
            around: target.coordinate,
            preferences: locationRandomization
        )
        let effectiveDisplayTarget = sample.isRandomized
            ? target.withCoordinate(sample.effectiveCoordinate)
            : target
        await startLocationSession(
            at: effectiveDisplayTarget,
            anchorTarget: target,
            randomizationSample: sample.isRandomized ? sample : nil,
            selectedTarget: target,
            historyTarget: target,
            recovery: .fixed(at: effectiveDisplayTarget)
        )
    }

    @discardableResult
    func rerollActiveFixedLocation() -> ActiveLocationUpdateResult {
        guard case .active = deviceSession.phase,
              locationRandomization.isEnabled,
              let anchor = activeAnchorTarget ?? activeDisplayTarget
        else {
            return .unavailable
        }

        let sample = LocationRandomizer.sample(
            around: anchor.coordinate,
            preferences: locationRandomization
        )
        let effectiveDisplayTarget = sample.isRandomized
            ? anchor.withCoordinate(sample.effectiveCoordinate)
            : anchor
        return updateSimulatedLocation(
            effectiveDisplayTarget,
            recordHistory: false,
            anchorTarget: anchor,
            randomizationSample: sample.isRandomized ? sample : nil
        )
    }

    func startWalkingLocationSession(
        at initialTarget: LocationTarget,
        destination: LocationTarget,
        paceMetresPerSecond: Double
    ) async {
        await startRouteSession(
            at: initialTarget,
            destination: destination,
            mode: .walking,
            targetSpeedMetresPerSecond: paceMetresPerSecond,
            origin: .appleMaps,
            routeCoordinates: nil
        )
    }

    func startRouteSession(
        at initialTarget: LocationTarget,
        destination: LocationTarget,
        mode: RouteMovementMode,
        targetSpeedMetresPerSecond: Double,
        origin: RouteOrigin = .appleMaps,
        routeCoordinates: [CLLocationCoordinate2D]? = nil
    ) async {
        await startLocationSession(
            at: initialTarget,
            anchorTarget: initialTarget,
            randomizationSample: nil,
            selectedTarget: destination,
            historyTarget: destination,
            recovery: .route(
                from: initialTarget,
                to: destination,
                mode: mode,
                targetSpeedMetresPerSecond: targetSpeedMetresPerSecond,
                origin: origin,
                remainingCoordinates: routeCoordinates
            )
        )
    }

    func startJoystickSession(at initialTarget: LocationTarget) async {
        await startLocationSession(
            at: initialTarget,
            anchorTarget: initialTarget,
            randomizationSample: nil,
            selectedTarget: initialTarget,
            historyTarget: nil,
            recovery: .joystick(at: initialTarget)
        )
    }

    @discardableResult
    func updateSimulatedLocation(
        _ target: LocationTarget,
        recordHistory: Bool = false,
        anchorTarget: LocationTarget? = nil,
        randomizationSample: RandomizedCoordinateSample? = nil
    ) -> ActiveLocationUpdateResult {
        let resolvedAnchor = anchorTarget ?? target
        let converted = deviceTarget(for: target)
        pendingAnchorTarget = resolvedAnchor
        pendingDisplayTarget = target
        pendingDeviceTarget = converted
        pendingRandomizationSample = randomizationSample

        let result = deviceSession.updateLocation(converted)
        guard result == .updated else { return result }

        activeAnchorTarget = resolvedAnchor
        activeDisplayTarget = target
        activeDeviceTarget = converted
        activeRandomizationSample = randomizationSample
        if recordHistory {
            addToHistory(resolvedAnchor)
        }
        persistActiveSessionRecovery(at: target)
        return .updated
    }

    func updateActiveRouteRemainingCoordinates(_ coordinates: [CLLocationCoordinate2D]) {
        guard activeSessionRecovery != nil else { return }
        activeSessionRecovery?.remainingWaypoints = coordinates.isEmpty
            ? nil
            : coordinates.map(CodableCoordinate.init)
    }

    private func startLocationSession(
        at displayTarget: LocationTarget,
        anchorTarget: LocationTarget,
        randomizationSample: RandomizedCoordinateSample?,
        selectedTarget: LocationTarget,
        historyTarget: LocationTarget?,
        recovery: SessionRecoveryRecord
    ) async {
        guard case .paired = pairingStatus else {
            connectionState = .notConfigured
            return
        }

        let convertedDeviceTarget = deviceTarget(for: displayTarget)
        self.selectedTarget = selectedTarget
        pendingAnchorTarget = anchorTarget
        pendingDisplayTarget = displayTarget
        pendingDeviceTarget = convertedDeviceTarget
        pendingRandomizationSample = randomizationSample
        dismissInterruptedSessionRecovery()
        activeSessionRecovery = recovery
        lastRecoverySaveDate = nil
        if let historyTarget {
            addToHistory(historyTarget)
        }

        switch deviceSession.updateLocation(convertedDeviceTarget) {
        case .updated:
            activeAnchorTarget = anchorTarget
            activeDisplayTarget = displayTarget
            activeDeviceTarget = convertedDeviceTarget
            activeRandomizationSample = randomizationSample
            persistActiveSessionRecovery(at: displayTarget, forceSave: true)
            return
        case .failed:
            return
        case .unavailable:
            break
        }

        do {
            guard let pairingRecord = try await pairingService.pairingRecordData() else {
                activeSessionRecovery = nil
                pendingAnchorTarget = nil
                pendingDisplayTarget = nil
                pendingDeviceTarget = nil
                pendingRandomizationSample = nil
                pairingStatus = .notPaired
                connectionState = .notConfigured
                return
            }
            deviceSession.start(pairingRecord: pairingRecord, target: convertedDeviceTarget)
        } catch {
            activeSessionRecovery = nil
            pendingAnchorTarget = nil
            pendingDisplayTarget = nil
            pendingDeviceTarget = nil
            pendingRandomizationSample = nil
            connectionState = .failed(message: error.localizedDescription)
        }
    }

    func restoreRealLocationFromInterruptedSession() async {
        guard let recovery = interruptedSession else { return }
        guard case .paired = pairingStatus else {
            interruptedSessionError = AppLocalization.string("Pair this iPhone before restoring its real location.")
            return
        }

        interruptedSessionError = nil
        isRestoringInterruptedSession = true
        restorationReachedActiveSession = false
        restorationWasCancelled = false

        let restorationDisplayTarget = recovery.lastReportedLocation
        let restorationDeviceTarget = deviceTarget(for: restorationDisplayTarget)
        pendingAnchorTarget = restorationDisplayTarget
        pendingDisplayTarget = restorationDisplayTarget
        pendingDeviceTarget = restorationDeviceTarget
        pendingRandomizationSample = nil

        do {
            guard let pairingRecord = try await pairingService.pairingRecordData() else {
                isRestoringInterruptedSession = false
                pendingAnchorTarget = nil
                pendingDisplayTarget = nil
                pendingDeviceTarget = nil
                pendingRandomizationSample = nil
                interruptedSessionError = AppLocalization.string("The saved pairing record is unavailable. Pair this iPhone again.")
                return
            }
            deviceSession.start(
                pairingRecord: pairingRecord,
                target: restorationDeviceTarget
            )
        } catch {
            isRestoringInterruptedSession = false
            pendingAnchorTarget = nil
            pendingDisplayTarget = nil
            pendingDeviceTarget = nil
            pendingRandomizationSample = nil
            interruptedSessionError = error.localizedDescription
        }
    }

    func cancelInterruptedSessionRestoration() {
        guard isRestoringInterruptedSession else { return }
        restorationWasCancelled = true
        deviceSession.stop()
    }

    func completeInterruptedSessionRestorationAfterMobileData() {
        guard isRestoringInterruptedSession, restorationReachedActiveSession else { return }
        deviceSession.dismissMobileDataGuidance()
        deviceSession.stop()
    }

    func dismissInterruptedSessionRecovery() {
        interruptedSession = nil
        interruptedSessionError = nil
        preferences.removeObject(forKey: Self.activeSessionRecoveryKey)
    }

    func stopLocationSession() {
        isStoppingLocationSessionForRestoration = true
        deviceSession.stop()
    }

    var availableUpdate: PublishedRelease? {
        updateCoordinator.pendingAutomaticUpdate
    }

    func dismissAvailableUpdate() {
        guard let release = updateCoordinator.pendingAutomaticUpdate else { return }
        updateCoordinator.dismissUpdate(release)
    }

    func appBecameActive() {
        onDevicePairing.handleAppDidBecomeActive()
        guard hasCompletedOnboarding else { return }
        Task { @MainActor [weak self] in
            await self?.updateCoordinator.checkAutomaticallyIfNeeded()
        }
    }

    func removePairingRecord() async {
        onDevicePairing.reset()
        deviceSession.reset()
        activeAnchorTarget = nil
        activeDisplayTarget = nil
        activeDeviceTarget = nil
        activeRandomizationSample = nil
        pendingAnchorTarget = nil
        pendingDisplayTarget = nil
        pendingDeviceTarget = nil
        pendingRandomizationSample = nil
        clearActiveSessionRecovery()
        do {
            try await pairingService.removeRecord()
            pairingStatus = .notPaired
            connectionState = .notConfigured
        } catch {
            pairingStatus = .failed(message: error.localizedDescription)
            connectionState = .failed(message: error.localizedDescription)
        }
    }

    private func addToHistory(_ target: LocationTarget) {
        locationHistory.removeAll { $0.id == target.id }
        locationHistory.insert(target, at: 0)
        locationHistory = Array(locationHistory.prefix(30))
        save(locationHistory, forKey: Self.historyKey)
    }

    private func applyDeviceSessionPhase(_ phase: DeviceSessionPhase) {
        switch phase {
        case .idle:
            isStoppingLocationSessionForRestoration = false
            activeAnchorTarget = nil
            activeDisplayTarget = nil
            activeDeviceTarget = nil
            activeRandomizationSample = nil
            pendingAnchorTarget = nil
            pendingDisplayTarget = nil
            pendingDeviceTarget = nil
            pendingRandomizationSample = nil
            if isRestoringInterruptedSession {
                let didRestore = restorationReachedActiveSession && !restorationWasCancelled
                isRestoringInterruptedSession = false
                restorationReachedActiveSession = false
                restorationWasCancelled = false
                if didRestore {
                    dismissInterruptedSessionRecovery()
                }
            }
            clearActiveSessionRecovery()
            if case .paired = pairingStatus {
                connectionState = .ready
            } else {
                connectionState = .notConfigured
            }
        case .startingTunnel, .discovering, .verifyingTunnel, .connecting, .stopping:
            connectionState = .connecting
        case .active(let reportedDeviceTarget):
            connectionState = .active
            isStoppingLocationSessionForRestoration = false
            let resolvedDisplayTarget: LocationTarget
            let resolvedAnchorTarget: LocationTarget
            let resolvedRandomization: RandomizedCoordinateSample?
            if
                let pendingDisplayTarget,
                let pendingDeviceTarget,
                pendingDeviceTarget.id == reportedDeviceTarget.id
            {
                resolvedDisplayTarget = pendingDisplayTarget
                resolvedAnchorTarget = pendingAnchorTarget ?? pendingDisplayTarget
                resolvedRandomization = pendingRandomizationSample
            } else {
                resolvedDisplayTarget = reportedDeviceTarget
                resolvedAnchorTarget = reportedDeviceTarget
                resolvedRandomization = nil
            }
            activeAnchorTarget = resolvedAnchorTarget
            activeDisplayTarget = resolvedDisplayTarget
            activeDeviceTarget = reportedDeviceTarget
            activeRandomizationSample = resolvedRandomization

            if isRestoringInterruptedSession {
                restorationReachedActiveSession = true
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard
                        let self,
                        self.isRestoringInterruptedSession,
                        !self.restorationWasCancelled
                    else { return }
                    if self.deviceSession.mobileDataGuidance != .turnBackOn {
                        self.deviceSession.stop()
                    }
                }
            } else {
                persistActiveSessionRecovery(at: resolvedDisplayTarget)
            }
        case .failed(let message):
            let hadActiveSession = activeDisplayTarget != nil
            activeAnchorTarget = nil
            activeDisplayTarget = nil
            activeDeviceTarget = nil
            activeRandomizationSample = nil
            pendingAnchorTarget = nil
            pendingDisplayTarget = nil
            pendingDeviceTarget = nil
            pendingRandomizationSample = nil
            if PairingFailureClassifier.indicatesInvalidStoredPairing(message) {
                invalidatePairingAfterRejection(message)
            } else {
                connectionState = .failed(message: message)
            }
            if isRestoringInterruptedSession || isStoppingLocationSessionForRestoration {
                let wasRestoringInterruptedSession = isRestoringInterruptedSession
                isRestoringInterruptedSession = false
                restorationReachedActiveSession = false
                restorationWasCancelled = false
                isStoppingLocationSessionForRestoration = false
                if wasRestoringInterruptedSession {
                    interruptedSessionError = message
                }
            } else {
                if deviceSession.lastFailureStage != .locationRestore && !hadActiveSession {
                    clearActiveSessionRecovery()
                }
            }
        }
    }

    private func persistActiveSessionRecovery(
        at target: LocationTarget,
        forceSave: Bool = false
    ) {
        guard var recovery = activeSessionRecovery else { return }
        let now = Date.now
        let previousLocationID = recovery.lastReportedLocation.id
        let previousKind = recovery.kind

        if
            recovery.isRouteSession,
            let destination = recovery.destination,
            destination.id == target.id
        {
            recovery = .fixed(at: destination)
        } else {
            recovery.lastReportedLocation = target
            recovery.updatedAt = now
        }
        activeSessionRecovery = recovery

        let didTransitionToFixed = recovery.kind == .fixedLocation
            && (previousKind != .fixedLocation || previousLocationID != target.id)
        let shouldSave = forceSave
            || lastRecoverySaveDate == nil
            || now.timeIntervalSince(lastRecoverySaveDate ?? .distantPast) >= 5
            || didTransitionToFixed
        guard shouldSave, let data = try? JSONEncoder().encode(recovery) else { return }
        preferences.set(data, forKey: Self.activeSessionRecoveryKey)
        lastRecoverySaveDate = now
    }

    private func clearActiveSessionRecovery() {
        guard activeSessionRecovery != nil else { return }
        activeSessionRecovery = nil
        lastRecoverySaveDate = nil
        preferences.removeObject(forKey: Self.activeSessionRecoveryKey)
    }

    private func resolvedBackupValues(
        from backup: RoamControlBackup
    ) throws -> (
        favourites: [LocationTarget],
        history: [LocationTarget],
        summary: BackupRestoreSummary
    ) {
        guard let restoredAppearance = AppAppearance(rawValue: backup.appearanceRawValue) else {
            throw BackupCodecError.invalidAppearance(backup.appearanceRawValue)
        }
        guard let restoredMapStyle = MapDisplayStyle(rawValue: backup.mapDisplayStyleRawValue) else {
            throw BackupCodecError.invalidMapDisplayStyle(backup.mapDisplayStyleRawValue)
        }

        let restoredFavourites = backup.favourites.map { LocationTarget(backupLocation: $0) }
        let restoredHistory = backup.history.map { LocationTarget(backupLocation: $0) }
        let restoredRouteUnit = backup.resolvedRouteUnit(for: .current)
        let restoredCompatibility = backup.resolvedLocationCompatibility
        let restoredSpeeds = backup.resolvedMovementSpeeds
        let restoredRandomization = backup.resolvedLocationRandomization
        let restoredCellularShortcut = backup.resolvedCellularShortcut
        let restoredLanguage = backup.resolvedLanguage

        let summary = BackupRestoreSummary(
            schemaVersion: backup.schemaVersion,
            createdAt: backup.createdAt,
            favouritesCount: restoredFavourites.count,
            historyCount: restoredHistory.count,
            appearance: restoredAppearance,
            mapDisplayStyle: restoredMapStyle,
            routeUnit: restoredRouteUnit,
            locationCompatibilityMode: restoredCompatibility,
            movementSpeeds: restoredSpeeds,
            locationRandomization: restoredRandomization,
            cellularShortcut: restoredCellularShortcut,
            appLanguage: restoredLanguage
        )
        return (restoredFavourites, restoredHistory, summary)
    }

    private func save(_ locations: [LocationTarget], forKey key: String) {
        guard let data = try? JSONEncoder().encode(locations) else { return }
        preferences.set(data, forKey: key)
    }

    private static func locations(forKey key: String, in preferences: UserDefaults) -> [LocationTarget] {
        guard
            let data = preferences.data(forKey: key),
            let locations = try? JSONDecoder().decode([LocationTarget].self, from: data)
        else {
            return []
        }
        return locations
    }

    private static func movementSpeeds(in preferences: UserDefaults) -> MovementSpeedPreferences {
        guard
            let data = preferences.data(forKey: Self.movementSpeedsKey),
            let decoded = try? JSONDecoder().decode(MovementSpeedPreferences.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    private static func locationRandomization(in preferences: UserDefaults) -> LocationRandomizationPreferences {
        guard
            let data = preferences.data(forKey: Self.locationRandomizationKey),
            let decoded = try? JSONDecoder().decode(LocationRandomizationPreferences.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    private static func cellularShortcut(in preferences: UserDefaults) -> CellularShortcutPreferences {
        guard
            let data = preferences.data(forKey: Self.cellularShortcutKey),
            let decoded = try? JSONDecoder().decode(CellularShortcutPreferences.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    private static func recoveryRecord(in preferences: UserDefaults) -> SessionRecoveryRecord? {
        guard
            let data = preferences.data(forKey: Self.activeSessionRecoveryKey),
            let recovery = try? JSONDecoder().decode(SessionRecoveryRecord.self, from: data)
        else { return nil }
        return recovery
    }
}

enum PairingFailureClassifier {
    static let canonicalRevokedMessage =
        "The saved pairing is no longer valid. Reset Device Setup and pair again."

    static func indicatesInvalidStoredPairing(_ message: String) -> Bool {
        switch message {
        case "The saved pairing is no longer valid. Reset Device Setup and pair again.",
             "The VPN tunnel is working, but iOS rejected the saved pairing record. Pair this iPhone again in Device Setup.",
             "The saved pairing record could not be read.",
             "The saved pairing record is missing its device identity.":
            true
        default:
            false
        }
    }
}

enum PairingStatus: Equatable {
    case checking
    case importing
    case notPaired
    case paired(PairingRecordSummary)
    case failed(message: String)
}

enum ConnectionState: Equatable {
    case notConfigured
    case ready
    case connecting
    case active
    case failed(message: String)
}
