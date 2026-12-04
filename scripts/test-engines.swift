import CoreLocation
import Foundation
import MapKit

// Standalone unit test runner for Roam Control 0.9.3-0.9.9 domain engines.
//
// Compile & run on macOS:
//   swiftc -swift-version 6 -parse-as-library \
//     RoamControl/Services/Location/CoordinateConverter.swift \
//     RoamControl/Services/Location/PlaceSearchResolver.swift \
//     RoamControl/Services/Location/LocationRandomizer.swift \
//     RoamControl/Services/Tunnel/CellularShortcutAssistant.swift \
//     RoamControl/Services/Routing/RouteMovementMode.swift \
//     RoamControl/Services/Routing/GPXRouteCodec.swift \
//     RoamControl/Services/Routing/PlannedRoute.swift \
//     RoamControl/Services/Routing/RouteMotionEngine.swift \
//     RoamControl/Services/Backup/BackupArchive.swift \
//     RoamControl/Services/Formatting/MovementFormatting.swift \
//     RoamControl/Services/Localization/AppLanguage.swift \
//     RoamControl/Models/LocationTarget.swift \
//     scripts/test-engines.swift \
//     -o /tmp/roam-engine-tests && /tmp/roam-engine-tests

@main
struct EngineTestRunner {
    private final class SuiteState {
        var passed = 0
        var failed = 0
        var failures: [String] = []
    }

    static func main() {
        let state = SuiteState()

        func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #fileID, line: UInt = #line) {
            if condition() {
                state.passed += 1
            } else {
                state.failed += 1
                let detail = "FAIL [\(file):\(line)] \(message)"
                state.failures.append(detail)
                print(detail)
            }
        }

        func expectEqual<T: Equatable>(
            _ actual: T,
            _ expected: T,
            _ message: String,
            file: StaticString = #fileID,
            line: UInt = #line
        ) {
            if actual == expected {
                state.passed += 1
            } else {
                state.failed += 1
                let detail = "FAIL [\(file):\(line)] \(message) — expected \(expected), got \(actual)"
                state.failures.append(detail)
                print(detail)
            }
        }

        func expectApprox(
            _ actual: Double,
            _ expected: Double,
            tolerance: Double,
            _ message: String,
            file: StaticString = #fileID,
            line: UInt = #line
        ) {
            if actual.isFinite && abs(actual - expected) <= tolerance {
                state.passed += 1
            } else {
                state.failed += 1
                let detail = "FAIL [\(file):\(line)] \(message) — expected \(expected) ± \(tolerance), got \(actual)"
                state.failures.append(detail)
                print(detail)
            }
        }

        func runSection(_ name: String, _ body: @MainActor () -> Void) {
            let beforeFailed = state.failed
            let beforePassed = state.passed
            body()
            let deltaPass = state.passed - beforePassed
            let deltaFail = state.failed - beforeFailed
            let icon = deltaFail == 0 ? "PASS" : "FAIL"
            print("[\(icon)] \(name) (\(deltaPass) passed, \(deltaFail) failed)")
        }

        // MARK: 1. CoordinateConverter Tests

        runSection("CoordinateConverter: Mainland China classification & GCJ-02 math") {
            let mainlandCities: [(String, Double, Double)] = [
                ("Beijing", 39.9042, 116.4074),
                ("Shanghai", 31.2304, 121.4737),
                ("Shanghai Pudong Airport", 31.1443, 121.8083),
                ("Guangzhou", 23.1291, 113.2644),
                ("Shenzhen Futian", 22.5431, 114.0579),
                ("Shenzhen Luohu", 22.5470, 114.1310),
                ("Shenzhen Shekou", 22.4850, 113.9150),
                ("Shenzhen Yantian", 22.5580, 114.2370),
                ("Zhuhai Xiangzhou", 22.2710, 113.5770),
                ("Zhuhai Hengqin", 22.1400, 113.5100),
                ("Chengdu", 30.5728, 104.0668),
                ("Chongqing", 29.5630, 106.5516),
                ("Xi'an", 34.3416, 108.9398),
                ("Wuhan", 30.5928, 114.3055),
                ("Hangzhou", 30.2741, 120.1551),
                ("Tianjin", 39.0842, 117.2009),
                ("Harbin", 45.8038, 126.5349),
                ("Urumqi", 43.8256, 87.6168),
                ("Kashgar", 39.4704, 75.9898),
                ("Lhasa", 29.6500, 91.1700),
                ("Kunming", 24.8801, 102.8329),
                ("Xiamen", 24.4798, 118.0894),
                ("Fuzhou", 26.0745, 119.2965),
                ("Qingdao", 36.0671, 120.3826),
                ("Dalian", 38.9140, 121.6147),
                ("Haikou (Hainan)", 20.0440, 110.1999),
                ("Sanya (Hainan)", 18.2528, 109.5119),
            ]
            for (city, lat, lon) in mainlandCities {
                let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                expect(CoordinateConverter.isInMainlandChina(coord), "\(city) should be inside Mainland China")
            }

            let excludedRegions: [(String, Double, Double)] = [
                // Taiwan
                ("Taipei", 25.0330, 121.5654),
                ("Kaohsiung", 22.6273, 120.3014),
                ("Taichung", 24.1477, 120.6736),
                ("Hualien", 23.9872, 121.6015),
                ("Penghu", 23.5712, 119.5793),
                ("Kinmen", 24.4493, 118.3767),
                ("Matsu", 26.1506, 119.9289),
                // Hong Kong SAR
                ("Hong Kong Central", 22.2819, 114.1580),
                ("Hong Kong Tsim Sha Tsui", 22.2988, 114.1722),
                ("Hong Kong Airport", 22.3080, 113.9185),
                ("Hong Kong Sha Tin", 22.3814, 114.1883),
                ("Hong Kong Tuen Mun", 22.3908, 113.9725),
                ("Hong Kong Yuen Long", 22.4445, 114.0222),
                ("Hong Kong Sheung Shui", 22.5010, 114.1280),
                // Macau SAR
                ("Macau Senado Square", 22.1930, 113.5400),
                ("Macau Taipa", 22.1566, 113.5586),
                ("Macau Coloane", 22.1260, 113.5620),
                // Neighbouring & global cities
                ("Seoul", 37.5665, 126.9780),
                ("Pyongyang", 39.0392, 125.7625),
                ("Tokyo", 35.6762, 139.6503),
                ("Fukuoka", 33.5902, 130.4017),
                ("Hanoi", 21.0285, 105.8542),
                ("Vientiane", 17.9757, 102.6331),
                ("Yangon", 16.8661, 96.1951),
                ("Kathmandu", 27.7172, 85.3240),
                ("Thimphu", 27.4728, 89.6393),
                ("New Delhi", 28.6139, 77.2090),
                ("Ulaanbaatar", 47.9212, 106.9186),
                ("Almaty", 43.2389, 76.8897),
                ("Vladivostok", 43.1155, 131.8855),
                ("London", 51.5074, -0.1278),
                ("San Francisco", 37.7749, -122.4194),
                ("Sydney", -33.8688, 151.2093),
            ]
            for (city, lat, lon) in excludedRegions {
                let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                expect(!CoordinateConverter.isInMainlandChina(coord), "\(city) should be OUTSIDE Mainland China")
            }

            // Known WGS-84 -> GCJ-02 offset magnitude in Beijing (Tiananmen Square)
            let tiananmenWGS = CLLocationCoordinate2D(latitude: 39.908722, longitude: 116.397499)
            let tiananmenGCJ = CoordinateConverter.wgs84ToGCJ02(tiananmenWGS)
            let shiftMetres = GeodesicMath.distance(from: tiananmenWGS, to: tiananmenGCJ)
            expect(shiftMetres > 300.0 && shiftMetres < 800.0, "GCJ-02 shift in Beijing should be ~500m (got \(shiftMetres)m)")
            expect(tiananmenGCJ.longitude > tiananmenWGS.longitude, "GCJ-02 longitude in Beijing shifts east")

            // High-precision round-trip (< 1e-7 degrees = ~1cm) across China and globally
            let roundTripSamples: [CLLocationCoordinate2D] = [
                tiananmenWGS,
                CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737),
                CLLocationCoordinate2D(latitude: 22.5431, longitude: 114.0579),
                CLLocationCoordinate2D(latitude: 18.2528, longitude: 109.5119),
                CLLocationCoordinate2D(latitude: 45.8038, longitude: 126.5349),
                CLLocationCoordinate2D(latitude: 39.4704, longitude: 75.9898),
                CLLocationCoordinate2D(latitude: 51.5074, longitude: -0.1278),
            ]
            for original in roundTripSamples {
                let gcj = CoordinateConverter.wgs84ToGCJ02(original)
                let recovered = CoordinateConverter.gcj02ToWGS84(gcj)
                expectApprox(recovered.latitude, original.latitude, tolerance: 1e-7, "WGS->GCJ->WGS lat convergence")
                expectApprox(recovered.longitude, original.longitude, tolerance: 1e-7, "WGS->GCJ->WGS lon convergence")

                let inverseFirst = CoordinateConverter.gcj02ToWGS84(original)
                let forwardBack = CoordinateConverter.wgs84ToGCJ02(inverseFirst)
                expectApprox(forwardBack.latitude, original.latitude, tolerance: 1e-7, "GCJ->WGS->GCJ lat convergence")
                expectApprox(forwardBack.longitude, original.longitude, tolerance: 1e-7, "GCJ->WGS->GCJ lon convergence")
            }

            // Mode x Source policy matrix
            let beijing = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
            let hongKong = CLLocationCoordinate2D(latitude: 22.2819, longitude: 114.1580)
            let london = CLLocationCoordinate2D(latitude: 51.5074, longitude: -0.1278)

            // .off never modifies anything
            for source in [CoordinateSource.mapSelection, .manualCoordinates, .gpxImport] {
                let out = CoordinateConverter.deviceCoordinate(for: beijing, source: source, mode: .off)
                expectEqual(out.latitude, beijing.latitude, ".off leaves Beijing lat unchanged (\(source))")
                expectEqual(out.longitude, beijing.longitude, ".off leaves Beijing lon unchanged (\(source))")
            }

            // .automatic converts ONLY .mapSelection inside Mainland China
            let autoBeijingMap = CoordinateConverter.deviceCoordinate(for: beijing, source: .mapSelection, mode: .automatic)
            expect(GeodesicMath.distance(from: beijing, to: autoBeijingMap) > 200.0, ".automatic converts mapSelection in Beijing")

            let autoBeijingManual = CoordinateConverter.deviceCoordinate(for: beijing, source: .manualCoordinates, mode: .automatic)
            expectEqual(autoBeijingManual.latitude, beijing.latitude, ".automatic leaves manualCoordinates in Beijing unchanged")
            expectEqual(autoBeijingManual.longitude, beijing.longitude, ".automatic leaves manualCoordinates in Beijing unchanged")

            let autoBeijingGPX = CoordinateConverter.deviceCoordinate(for: beijing, source: .gpxImport, mode: .automatic)
            expectEqual(autoBeijingGPX.latitude, beijing.latitude, ".automatic leaves gpxImport in Beijing unchanged")
            expectEqual(autoBeijingGPX.longitude, beijing.longitude, ".automatic leaves gpxImport in Beijing unchanged")

            let autoHKMap = CoordinateConverter.deviceCoordinate(for: hongKong, source: .mapSelection, mode: .automatic)
            expectEqual(autoHKMap.latitude, hongKong.latitude, ".automatic leaves Hong Kong unchanged")

            let autoLondonMap = CoordinateConverter.deviceCoordinate(for: london, source: .mapSelection, mode: .automatic)
            expectEqual(autoLondonMap.latitude, london.latitude, ".automatic leaves London unchanged")

            // .forceCorrection converts regardless of region or source
            let forceLondonManual = CoordinateConverter.deviceCoordinate(for: london, source: .manualCoordinates, mode: .forceCorrection)
            expect(GeodesicMath.distance(from: london, to: forceLondonManual) > 10.0, ".forceCorrection converts London manualCoordinates")
            let forceHKGPX = CoordinateConverter.deviceCoordinate(for: hongKong, source: .gpxImport, mode: .forceCorrection)
            expect(GeodesicMath.distance(from: hongKong, to: forceHKGPX) > 100.0, ".forceCorrection converts Hong Kong gpxImport")

            // Pole & non-finite safety
            let northPole = CLLocationCoordinate2D(latitude: 90.0, longitude: 0.0)
            let poleOut = CoordinateConverter.deviceCoordinate(for: northPole, source: .mapSelection, mode: .forceCorrection)
            expect(poleOut.latitude.isFinite && poleOut.longitude.isFinite, "Pole forceCorrection stays finite")
        }

        // MARK: 2. RouteMovementMode & MovementSpeedPreferences Tests

        runSection("RouteMovementMode & MovementSpeedPreferences") {
            expectEqual(RouteMovementMode.allCases, [.walking, .cycling, .driving], "All 3 movement modes present")
            expectEqual(RouteMovementMode.walking.transportType, .walking, "Walking transportType")
            expectEqual(RouteMovementMode.cycling.transportType, .cycling, "Cycling transportType")
            expectEqual(RouteMovementMode.driving.transportType, .automobile, "Driving transportType")

            expectEqual(RouteMovementMode.walking.defaultSpeedMetresPerSecond, 1.4, "Walking default speed")
            expectEqual(RouteMovementMode.cycling.defaultSpeedMetresPerSecond, 4.2, "Cycling default speed")
            expectEqual(RouteMovementMode.driving.defaultSpeedMetresPerSecond, 13.9, "Driving default speed")

            expectEqual(RouteMovementMode.walking.defaultReturnTripActionTitle, "Walk Route Back", "Walking return title")
            expectEqual(RouteMovementMode.cycling.defaultReturnTripActionTitle, "Ride Route Back", "Cycling return title")
            expectEqual(RouteMovementMode.driving.defaultReturnTripActionTitle, "Drive Route Back", "Driving return title")

            expect(
                RouteMovementMode.walking.initialCameraFollowDistance < RouteMovementMode.cycling.initialCameraFollowDistance
                    && RouteMovementMode.cycling.initialCameraFollowDistance < RouteMovementMode.driving.initialCameraFollowDistance,
                "Initial camera follow distance increases with movement mode speed"
            )
            expect(RouteMovementMode.joystickCameraFollowDistance > 0, "Joystick follow distance positive")

            var prefs = MovementSpeedPreferences.default
            expect(!prefs.hasCustomSpeeds, "Default prefs have no custom speeds")

            prefs.setSpeed(99.0, for: .walking)
            expectEqual(prefs.speed(for: .walking), RouteMovementMode.walking.maxSpeedMetresPerSecond, "Walking clamps to max")
            prefs.setSpeed(0.1, for: .cycling)
            expectEqual(prefs.speed(for: .cycling), RouteMovementMode.cycling.minSpeedMetresPerSecond, "Cycling clamps to min")
            prefs.setSpeed(.nan, for: .driving)
            expectEqual(prefs.speed(for: .driving), RouteMovementMode.driving.defaultSpeedMetresPerSecond, "NaN falls back to default")
            expect(prefs.isCustomized(for: .walking), "Walking marked customized")
            expect(prefs.hasCustomSpeeds, "Prefs marked customized")

            let encoded = try? JSONEncoder().encode(prefs)
            let decoded = encoded.flatMap { try? JSONDecoder().decode(MovementSpeedPreferences.self, from: $0) }
            expectEqual(decoded, prefs, "MovementSpeedPreferences Codable round-trip")

            prefs.reset(mode: .walking)
            expect(!prefs.isCustomized(for: .walking), "Single mode reset works")
            prefs.resetAll()
            expectEqual(prefs, .default, "resetAll restores defaults")
        }

        // MARK: 3. PlannedRoute, Bend Detection & FreehandRouteBuilder Tests

        runSection("PlannedRoute, bend detection, reversal & freehand simplification") {
            // Build an L-shaped route: 200m East then 200m North (exact 90° left turn)
            let p0 = CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194)
            let p1 = GeodesicMath.destination(from: p0, bearingDegrees: 90, distanceMetres: 200)
            let p2 = GeodesicMath.destination(from: p1, bearingDegrees: 0, distanceMetres: 200)

            let lRoute = PlannedRoute.fromManualPoints([p0, p1, p2], destinationName: "Corner Cafe")
            expect(lRoute != nil, "L-shaped manual route constructs cleanly")
            if let lRoute {
                expectEqual(lRoute.origin, .manualPoints, "Manual route origin")
                expectEqual(lRoute.destinationName, "Corner Cafe", "Destination name preserved")
                expectApprox(lRoute.totalDistance, 400.0, tolerance: 0.5, "L-route total distance ~400m")
                expectEqual(lRoute.maneuvers.count, 1, "Single 90° bend detected")
                if let bend = lRoute.maneuvers.first {
                    expectApprox(bend.distanceAlongRoute, 200.0, tolerance: 0.5, "Bend located at 200m")
                    expectApprox(bend.turnAngleDegrees, 90.0, tolerance: 1.0, "Bend turn angle ~90°")
                    expect(bend.shouldPauseBriefly, "90° bend marks shouldPauseBriefly = true")
                }

                // Coordinate & heading queries
                let midFirstLeg = lRoute.coordinate(at: 100.0)
                expectApprox(GeodesicMath.distance(from: p0, to: midFirstLeg), 100.0, tolerance: 0.5, "Midpoint on first leg")
                expectApprox(lRoute.heading(at: 50.0), 90.0, tolerance: 0.5, "Heading on East leg is 90°")
                expectApprox(lRoute.heading(at: 300.0), 0.0, tolerance: 0.5, "Heading on North leg is 0°")

                // Reversal
                let reversed = lRoute.reversed(destinationName: "Origin")
                expectApprox(reversed.totalDistance, lRoute.totalDistance, tolerance: 0.5, "Reversed distance preserved")
                expectApprox(reversed.startCoordinate!.latitude, p2.latitude, tolerance: 1e-7, "Reversed starts at old end")
                expectApprox(reversed.endCoordinate!.latitude, p0.latitude, tolerance: 1e-7, "Reversed ends at old start")
                expectApprox(reversed.heading(at: 50.0), 180.0, tolerance: 0.5, "Reversed first leg heads South (180°)")
                expectApprox(reversed.heading(at: 300.0), 270.0, tolerance: 0.5, "Reversed second leg heads West (270°)")
                expectEqual(reversed.maneuvers.count, 1, "Reversed preserves maneuver")
                if let revBend = reversed.maneuvers.first {
                    expectApprox(revBend.distanceAlongRoute, 200.0, tolerance: 0.5, "Reversed bend distance mirrored")
                    expect(revBend.shouldPauseBriefly, "Reversed sharp bend still pauses")
                }
            }

            // Gentle bend (20°) ignored, medium bend (45°) detected without pause
            let g0 = CLLocationCoordinate2D(latitude: 51.5000, longitude: -0.1000)
            let g1 = GeodesicMath.destination(from: g0, bearingDegrees: 0, distanceMetres: 100)
            let g2 = GeodesicMath.destination(from: g1, bearingDegrees: 20, distanceMetres: 100)
            let g3 = GeodesicMath.destination(from: g2, bearingDegrees: 65, distanceMetres: 100) // 45° deflection
            if let gentleAndMedium = PlannedRoute.fromManualPoints([g0, g1, g2, g3]) {
                expectEqual(gentleAndMedium.maneuvers.count, 1, "20° ignored, 45° detected")
                if let bend = gentleAndMedium.maneuvers.first {
                    expectApprox(bend.turnAngleDegrees, 45.0, tolerance: 1.0, "45° bend measured accurately")
                    expect(!bend.shouldPauseBriefly, "45° bend should NOT trigger driving pause")
                }
            } else {
                expect(false, "gentleAndMedium route should construct")
            }

            // Dense curved 90° turn (3 × 30° vertices spaced 4m apart) should merge into ONE sharp maneuver
            var denseCorner: [CLLocationCoordinate2D] = [p0]
            var cursor = GeodesicMath.destination(from: p0, bearingDegrees: 90, distanceMetres: 100)
            denseCorner.append(cursor)
            for heading in [60.0, 30.0, 0.0] {
                cursor = GeodesicMath.destination(from: cursor, bearingDegrees: heading, distanceMetres: 4)
                denseCorner.append(cursor)
            }
            denseCorner.append(GeodesicMath.destination(from: cursor, bearingDegrees: 0, distanceMetres: 100))
            let denseBends = PlannedRoute.detectBends(coordinates: denseCorner)
            expectEqual(denseBends.count, 1, "Dense 90° curve merges into single maneuver")
            if let bend = denseBends.first {
                expect(bend.turnAngleDegrees >= 75.0, "Merged dense corner measures full ~90° bend (got \(bend.turnAngleDegrees)°)")
                expect(bend.shouldPauseBriefly, "Merged dense 90° corner pauses briefly")
            }

            // FreehandRouteBuilder stroke-based undo + Douglas-Peucker simplification
            var builder = FreehandRouteBuilder()
            expect(!builder.canUndo, "Empty builder cannot undo")

            // Stroke 1: noisy straight segment (25 points with ±1m lateral jitter over 240m)
            builder.beginStroke(at: p0)
            for step in 1...24 {
                let along = GeodesicMath.destination(from: p0, bearingDegrees: 90, distanceMetres: Double(step) * 10.0)
                let jitterBearing = (step % 2 == 0) ? 0.0 : 180.0
                let jittered = GeodesicMath.destination(from: along, bearingDegrees: jitterBearing, distanceMetres: 1.0)
                builder.appendPoint(jittered)
            }
            builder.finishStroke()

            // Stroke 2: second leg North
            let stroke2Start = builder.allCoordinates.last!
            builder.addStroke([
                stroke2Start,
                GeodesicMath.destination(from: stroke2Start, bearingDegrees: 0, distanceMetres: 100),
                GeodesicMath.destination(from: stroke2Start, bearingDegrees: 0, distanceMetres: 200),
            ])
            expectEqual(builder.strokeCount, 2, "Builder holds 2 strokes")
            expect(builder.canUndo, "Builder can undo")

            if let freehandRoute = builder.buildRoute(destinationName: "Drawn Path", simplificationToleranceMetres: 4.0) {
                expectEqual(freehandRoute.origin, .freehand, "Freehand origin")
                expect(freehandRoute.coordinates.count < 8, "Douglas-Peucker simplifies jittered 28-pt route (got \(freehandRoute.coordinates.count))")
                expectEqual(freehandRoute.maneuvers.count, 1, "Simplified freehand route retains real 90° corner without false jitter bends")
            } else {
                expect(false, "Freehand route should build")
            }

            expect(builder.undoLastStroke(), "undoLastStroke returns true")
            expectEqual(builder.strokeCount, 1, "Stroke-based undo removes entire second stroke")
            builder.clear()
            expectEqual(builder.strokeCount, 0, "clear removes all strokes")
        }

        // MARK: 4. RouteMotionEngine & JoystickKinematics Tests

        runSection("RouteMotionEngine (5 Hz physics) & JoystickKinematics") {
            // Route: 250m East -> 90° turn (pause) -> 200m North -> 50° bend (slowdown) -> 250m NE
            let s0 = CLLocationCoordinate2D(latitude: 37.7700, longitude: -122.4200)
            let s1 = GeodesicMath.destination(from: s0, bearingDegrees: 90, distanceMetres: 250)
            let s2 = GeodesicMath.destination(from: s1, bearingDegrees: 0, distanceMetres: 200)
            let s3 = GeodesicMath.destination(from: s2, bearingDegrees: 50, distanceMetres: 250)
            let testRoute = PlannedRoute.fromManualPoints([s0, s1, s2, s3], destinationName: "Pier")!
            expectEqual(testRoute.maneuvers.count, 2, "Test route has 2 maneuvers (90° pause + 50° slowdown)")

            // 4a. Determinism at 5 Hz
            var detA = RouteMotionEngine(route: testRoute, mode: .driving)
            var detB = RouteMotionEngine(route: testRoute, mode: .driving)
            for _ in 0..<200 {
                let snapA = detA.step(dt: RouteMotionEngine.deviceUpdateInterval)
                let snapB = detB.step(dt: RouteMotionEngine.deviceUpdateInterval)
                expectEqual(snapA, snapB, "5 Hz physics stepping is strictly deterministic")
                if snapA.hasArrived { break }
            }

            // 4b. Walking mode: smooth ramp to custom speed (2.4 m/s) & arrival
            let shortWalkRoute = PlannedRoute.fromManualPoints([
                s0,
                GeodesicMath.destination(from: s0, bearingDegrees: 90, distanceMetres: 60),
            ])!
            var walker = RouteMotionEngine(route: shortWalkRoute, mode: .walking, targetSpeedMetresPerSecond: 2.4)
            let walkStep1 = walker.step(dt: 0.2)
            expect(walkStep1.currentSpeedMetresPerSecond > 0 && walkStep1.currentSpeedMetresPerSecond < 2.4, "Walking ramps up smoothly")
            var walkPeakSpeed = 0.0
            for _ in 0..<400 {
                let snap = walker.step(dt: 0.2)
                walkPeakSpeed = max(walkPeakSpeed, snap.currentSpeedMetresPerSecond)
                expect(!snap.isPausedAtManeuver, "Walking never does driving intersection pauses")
                if snap.hasArrived { break }
            }
            expect(walker.hasArrived, "Walking arrives at destination")
            expectApprox(walkPeakSpeed, 2.4, tolerance: 0.05, "Walking reaches custom target speed")
            expectEqual(walker.remainingDistance, 0.0, "Walking remainingDistance is 0 on arrival")
            expectEqual(walker.remainingDuration, 0.0, "Walking remainingDuration is 0 on arrival")
            expectEqual(walker.progress, 1.0, "Walking progress is 1.0 on arrival")

            // 4c. Cycling mode: route-aware slowdown before 90° bend, NO full pause, re-accelerates after
            var cyclist = RouteMotionEngine(route: testRoute, mode: .cycling, targetSpeedMetresPerSecond: 6.0)
            var cyclingCruiseSpeedBeforeBend = 0.0
            var cyclingMinSpeedNearBend = Double.greatestFiniteMagnitude
            var cyclingSpeedAfterBend = 0.0
            var cyclingEverPaused = false
            for _ in 0..<2000 {
                let snap = cyclist.step(dt: 0.2)
                if snap.isPausedAtManeuver { cyclingEverPaused = true }
                if snap.distanceTravelled > 80 && snap.distanceTravelled < 180 {
                    cyclingCruiseSpeedBeforeBend = max(cyclingCruiseSpeedBeforeBend, snap.currentSpeedMetresPerSecond)
                }
                if abs(snap.distanceTravelled - 250.0) < 5.0 {
                    cyclingMinSpeedNearBend = min(cyclingMinSpeedNearBend, snap.currentSpeedMetresPerSecond)
                }
                if snap.distanceTravelled > 310 && snap.distanceTravelled < 390 {
                    cyclingSpeedAfterBend = max(cyclingSpeedAfterBend, snap.currentSpeedMetresPerSecond)
                }
                if snap.hasArrived { break }
            }
            expect(cyclist.hasArrived, "Cycling arrives at destination")
            expect(!cyclingEverPaused, "Cycling slows down without full driving stop")
            expectApprox(cyclingCruiseSpeedBeforeBend, 6.0, tolerance: 0.1, "Cycling cruises at target speed")
            expect(cyclingMinSpeedNearBend < 4.0 && cyclingMinSpeedNearBend > 1.0, "Cycling slows for 90° bend (got \(cyclingMinSpeedNearBend) m/s)")
            expect(cyclingSpeedAfterBend > cyclingMinSpeedNearBend + 1.5, "Cycling re-accelerates after bend")

            // 4d. Driving mode: ~2.2 m/s² acceleration, proactive braking, 1.5-3.0s pause at 90°, cornering slowdown at 50°, arrival
            var driver = RouteMotionEngine(route: testRoute, mode: .driving, targetSpeedMetresPerSecond: 13.9)
            let initialETA = driver.remainingDuration
            let naiveETA = testRoute.totalDistance / 13.9
            expect(initialETA > naiveETA + 3.0, "Driving ETA accounts for pauses/braking/acceleration (\(initialETA)s > \(naiveETA)s)")

            // Check acceleration rate over first 1.0s (5 steps of 0.2s)
            for _ in 0..<5 {
                driver.step(dt: 0.2)
            }
            expectApprox(driver.currentSpeedMetresPerSecond, 2.2, tolerance: 0.2, "Driving accelerates at ~2.2 m/s²")

            var drivingCruiseSpeed = 0.0
            var pauseTicks = 0
            var speedAt50DegBend = Double.greatestFiniteMagnitude
            var pausedAt50DegBend = false
            var speedBeforeDestination: [Double] = []

            for _ in 0..<3000 {
                let snap = driver.step(dt: 0.2)
                if snap.distanceTravelled > 80 && snap.distanceTravelled < 180 {
                    drivingCruiseSpeed = max(drivingCruiseSpeed, snap.currentSpeedMetresPerSecond)
                }
                if snap.isPausedAtManeuver {
                    pauseTicks += 1
                    expectEqual(snap.currentSpeedMetresPerSecond, 0.0, "Speed is 0 during driving maneuver pause")
                    if abs(snap.distanceTravelled - 450.0) < 10.0 {
                        pausedAt50DegBend = true
                    }
                }
                if abs(snap.distanceTravelled - 450.0) < 5.0 {
                    speedAt50DegBend = min(speedAt50DegBend, snap.currentSpeedMetresPerSecond)
                }
                if snap.remainingDistance > 1.0 && snap.remainingDistance < 25.0 {
                    speedBeforeDestination.append(snap.currentSpeedMetresPerSecond)
                }
                if snap.hasArrived { break }
            }

            let observedPauseSeconds = Double(pauseTicks) * 0.2
            expect(driver.hasArrived, "Driving arrives cleanly at destination")
            expectApprox(drivingCruiseSpeed, 13.9, tolerance: 0.15, "Driving cruises at 13.9 m/s")
            expect(observedPauseSeconds >= 1.4 && observedPauseSeconds <= 3.2, "Driving pauses 1.5-3.0s at 90° intersection (observed \(observedPauseSeconds)s)")
            expect(!pausedAt50DegBend, "Driving does NOT full-pause at 50° bend")
            expect(speedAt50DegBend < 10.5 && speedAt50DegBend > 2.0, "Driving slows around 50° bend (got \(speedAt50DegBend) m/s)")
            if let firstBrake = speedBeforeDestination.first, let lastBrake = speedBeforeDestination.last {
                expect(lastBrake < firstBrake, "Driving proactively brakes approaching destination (\(firstBrake) -> \(lastBrake) m/s)")
            } else {
                expect(false, "Expected destination braking samples")
            }

            // User pause/resume test
            var pausable = RouteMotionEngine(route: shortWalkRoute, mode: .walking)
            pausable.step(dt: 2.0)
            let distBeforePause = pausable.distanceTravelled
            pausable.setUserPaused(true)
            pausable.step(dt: 5.0)
            expectEqual(pausable.distanceTravelled, distBeforePause, "Paused engine does not advance")
            expectEqual(pausable.currentSpeedMetresPerSecond, 0.0, "Paused engine speed is 0")
            pausable.setUserPaused(false)
            pausable.step(dt: 2.0)
            expect(pausable.distanceTravelled > distBeforePause, "Resumed engine continues advancing")

            // Frame-rate display interpolation (including antimeridian)
            let interpMid = RouteMotionEngine.interpolatedCoordinate(
                from: CLLocationCoordinate2D(latitude: 10.0, longitude: 179.9),
                to: CLLocationCoordinate2D(latitude: 12.0, longitude: -179.9),
                fraction: 0.5
            )
            expectApprox(interpMid.latitude, 11.0, tolerance: 1e-9, "Display interpolation midpoint lat")
            expectApprox(abs(interpMid.longitude), 180.0, tolerance: 1e-9, "Display interpolation wraps cleanly across antimeridian")

            // JoystickKinematics: deadzone, cubic curve, bearings, spherical advancement
            let deadzoneVel = JoystickKinematics.velocity(for: JoystickInput(dx: 0.02, dy: 0.02), maxSpeedMetresPerSecond: 10.0)
            expectEqual(deadzoneVel.speedMetresPerSecond, 0.0, "Deadzone eliminates tiny drift")
            expect(deadzoneVel.bearingDegrees == nil, "Stationary joystick bearing is nil")

            let halfVel = JoystickKinematics.velocity(for: JoystickInput(dx: 0, dy: 0.5), maxSpeedMetresPerSecond: 8.0, deadzone: 0.0)
            expectApprox(halfVel.speedMetresPerSecond, 1.0, tolerance: 1e-9, "Cubic response: 0.5^3 * 8.0 == 1.0 m/s")
            expectApprox(halfVel.bearingDegrees ?? -1, 0.0, tolerance: 1e-9, "North joystick input -> 0°")

            let eastClamped = JoystickKinematics.velocity(for: JoystickInput(dx: 3.0, dy: 0.0), maxSpeedMetresPerSecond: 10.0)
            expectApprox(eastClamped.speedMetresPerSecond, 10.0, tolerance: 1e-9, "Outside unit circle clamps to max speed")
            expectApprox(eastClamped.bearingDegrees ?? -1, 90.0, tolerance: 1e-9, "East joystick input -> 90°")

            let southVel = JoystickKinematics.velocity(for: JoystickInput(dx: 0, dy: -1.0), maxSpeedMetresPerSecond: 5.0)
            expectApprox(southVel.bearingDegrees ?? -1, 180.0, tolerance: 1e-9, "South joystick input -> 180°")

            let westVel = JoystickKinematics.velocity(for: JoystickInput(dx: -1.0, dy: 0), maxSpeedMetresPerSecond: 5.0)
            expectApprox(westVel.bearingDegrees ?? -1, 270.0, tolerance: 1e-9, "West joystick input -> 270°")

            let startCoord = CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194)
            let moved = JoystickKinematics.advance(
                from: startCoord,
                input: JoystickInput(dx: 0, dy: 1.0),
                maxSpeedMetresPerSecond: 10.0,
                dt: 10.0
            )
            expectApprox(moved.distanceMovedMetres, 100.0, tolerance: 1e-9, "Joystick step distance is 100m")
            expectApprox(GeodesicMath.distance(from: startCoord, to: moved.coordinate), 100.0, tolerance: 0.01, "Spherical earth move matches 100m")
            expect(moved.coordinate.latitude > startCoord.latitude, "Moving North increases latitude")
        }

        // MARK: 5. GPXRouteCodec Tests

        runSection("GPXRouteCodec: track/route parsing, multi-trkseg rejection & GPX 1.1 export") {
            // Valid track with consecutive duplicate points
            let validTrackXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="Test" xmlns="http://www.topografix.com/GPX/1/1">
              <metadata><name>Meta Name</name></metadata>
              <trk>
                <name>Morning &amp; Jog</name>
                <trkseg>
                  <trkpt lat="37.774900" lon="-122.419400"/>
                  <trkpt lat="37.774900" lon="-122.419400"/>
                  <trkpt lat="37.775900" lon="-122.418400"/>
                  <trkpt lat="37.776900" lon="-122.417400"/>
                </trkseg>
                <trkseg></trkseg>
              </trk>
            </gpx>
            """.data(using: .utf8)!

            do {
                let parsed = try GPXRouteCodec.parse(data: validTrackXML)
                expectEqual(parsed.name, "Morning & Jog", "Parses XML-unescaped track name")
                expectEqual(parsed.coordinates.count, 3, "Deduplicates consecutive identical points and ignores empty trkseg")
                let route = PlannedRoute.fromGPX(parsed)
                expect(route != nil && route?.origin == .gpx, "GPXRouteData converts to PlannedRoute(.gpx)")
            } catch {
                expect(false, "Valid GPX should parse, got error: \(error)")
            }

            // Valid <rte>/<rtept>
            let validRouteXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
              <rte>
                <name>Bike Path</name>
                <rtept lat="51.5000" lon="-0.1200"/>
                <rtept lat="51.5050" lon="-0.1150"/>
              </rte>
            </gpx>
            """.data(using: .utf8)!

            do {
                let parsed = try GPXRouteCodec.parse(data: validRouteXML)
                expectEqual(parsed.name, "Bike Path", "Parses <rte> name")
                expectEqual(parsed.coordinates.count, 2, "Parses <rtept> points")
            } catch {
                expect(false, "Valid <rte> GPX should parse, got error: \(error)")
            }

            // Strictly reject multiple non-empty <trkseg> within a single <trk>
            let multiSegXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
              <trk>
                <trkseg>
                  <trkpt lat="37.7749" lon="-122.4194"/>
                  <trkpt lat="37.7759" lon="-122.4184"/>
                </trkseg>
                <trkseg>
                  <trkpt lat="37.8000" lon="-122.4000"/>
                  <trkpt lat="37.8010" lon="-122.3990"/>
                </trkseg>
              </trk>
            </gpx>
            """.data(using: .utf8)!

            do {
                _ = try GPXRouteCodec.parse(data: multiSegXML)
                expect(false, "Multiple non-empty <trkseg> must throw multipleTrackSegments")
            } catch let error as GPXCodecError {
                expectEqual(error, .multipleTrackSegments(2), "Throws exact multipleTrackSegments(2)")
            } catch {
                expect(false, "Unexpected error type: \(error)")
            }

            // Strictly reject multiple <trk> each with a non-empty <trkseg>
            let multiTrackXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
              <trk><trkseg><trkpt lat="1.0" lon="1.0"/><trkpt lat="1.1" lon="1.1"/></trkseg></trk>
              <trk><trkseg><trkpt lat="2.0" lon="2.0"/><trkpt lat="2.1" lon="2.1"/></trkseg></trk>
            </gpx>
            """.data(using: .utf8)!
            do {
                _ = try GPXRouteCodec.parse(data: multiTrackXML)
                expect(false, "Multiple <trk> segments must throw multipleTrackSegments")
            } catch let error as GPXCodecError {
                expectEqual(error, .multipleTrackSegments(2), "Throws multipleTrackSegments(2) across multiple <trk>")
            } catch {
                expect(false, "Unexpected error type: \(error)")
            }

            // Invalid coordinates, insufficient points, malformed XML, empty data
            let outOfBoundsXML = """
            <gpx version="1.1"><trk><trkseg>
              <trkpt lat="95.0" lon="10.0"/>
              <trkpt lat="10.0" lon="10.0"/>
            </trkseg></trk></gpx>
            """.data(using: .utf8)!
            do {
                _ = try GPXRouteCodec.parse(data: outOfBoundsXML)
                expect(false, "lat=95 must throw invalidCoordinate")
            } catch let error as GPXCodecError {
                expectEqual(error, .invalidCoordinate(latitude: "95.0", longitude: "10.0"), "Rejects out-of-range latitude")
            } catch {
                expect(false, "Unexpected error: \(error)")
            }

            let onePointXML = """
            <gpx version="1.1"><trk><trkseg>
              <trkpt lat="10.0" lon="20.0"/>
              <trkpt lat="10.0" lon="20.0"/>
            </trkseg></trk></gpx>
            """.data(using: .utf8)!
            do {
                _ = try GPXRouteCodec.parse(data: onePointXML)
                expect(false, "Single unique point must throw insufficientPoints")
            } catch let error as GPXCodecError {
                expectEqual(error, .insufficientPoints(1), "Rejects < 2 unique points")
            } catch {
                expect(false, "Unexpected error: \(error)")
            }

            do {
                _ = try GPXRouteCodec.parse(data: Data())
                expect(false, "Empty data must throw")
            } catch let error as GPXCodecError {
                expectEqual(error, .emptyData, "Rejects empty data")
            } catch {
                expect(false, "Unexpected error: \(error)")
            }

            do {
                _ = try GPXRouteCodec.parse(data: "<gpx><trk><broken".data(using: .utf8)!)
                expect(false, "Malformed XML must throw")
            } catch let error as GPXCodecError {
                if case .malformedXML = error {
                    expect(true, "Rejects malformed XML")
                } else {
                    expect(false, "Expected malformedXML, got \(error)")
                }
            } catch {
                expect(false, "Unexpected error: \(error)")
            }

            // Export with special XML characters & round-trip parse
            let exportCoords = [
                CLLocationCoordinate2D(latitude: 31.230416, longitude: 121.473701),
                CLLocationCoordinate2D(latitude: 31.235000, longitude: 121.480000),
                CLLocationCoordinate2D(latitude: 31.240000, longitude: 121.490000),
            ]
            let specialName = #"Bund & <Pudong> "Walk" '01'"#
            do {
                let gpxData = try GPXRouteCodec.export(coordinates: exportCoords, name: specialName)
                let xmlText = String(data: gpxData, encoding: .utf8) ?? ""
                expect(xmlText.contains(#"version="1.1""#), "Exported GPX declares version 1.1")
                expect(xmlText.contains("&amp;") && xmlText.contains("&lt;Pudong&gt;"), "Exported GPX escapes XML entities")

                let reparsed = try GPXRouteCodec.parse(data: gpxData)
                expectEqual(reparsed.name, specialName, "Export->parse preserves escaped name")
                expectEqual(reparsed.coordinates.count, exportCoords.count, "Export->parse preserves point count")
                for (orig, rt) in zip(exportCoords, reparsed.coordinates) {
                    expectApprox(rt.latitude, orig.latitude, tolerance: 1e-7, "GPX round-trip lat")
                    expectApprox(rt.longitude, orig.longitude, tolerance: 1e-7, "GPX round-trip lon")
                }
            } catch {
                expect(false, "GPX export/round-trip failed: \(error)")
            }
        }

        // MARK: 6. BackupArchive & BackupCodec Tests

        runSection("BackupArchive & BackupCodec validation & legacy migration") {
            let fixedDate = Date(timeIntervalSince1970: 1_792_000_000)
            let customSpeeds = MovementSpeedPreferences(
                walkingSpeedMetresPerSecond: 1.8,
                cyclingSpeedMetresPerSecond: 6.5,
                drivingSpeedMetresPerSecond: 20.0
            )
            let backup = RoamControlBackup(
                schemaVersion: RoamControlBackup.currentSchemaVersion,
                createdAt: fixedDate,
                favourites: [
                    BackupLocation(name: "Shanghai", subtitle: "The Bund", latitude: 31.2400, longitude: 121.4900),
                ],
                history: [
                    BackupLocation(name: "London", subtitle: "Westminster", latitude: 51.5007, longitude: -0.1246),
                ],
                appearanceRawValue: "dark",
                mapDisplayStyleRawValue: "hybrid",
                routeUnitRawValue: RouteUnitPreference.kilometres.rawValue,
                locationCompatibilityRawValue: LocationCompatibilityMode.automatic.rawValue,
                movementSpeeds: customSpeeds,
                languageCode: AppLanguage.simplifiedChinese.rawValue
            )

            do {
                let jsonData = try BackupCodec.encode(backup)
                let jsonText = String(data: jsonData, encoding: .utf8) ?? ""
                expect(!jsonText.lowercased().contains("pairing"), "Backup JSON never includes pairing data")
                expect(!jsonText.lowercased().contains("session"), "Backup JSON never includes active/interrupted session data")
                expect(!jsonText.lowercased().contains("analytics"), "Backup JSON never includes analytics data")
                expect(!jsonText.lowercased().contains("telemetry"), "Backup JSON never includes telemetry data")

                let decoded = try BackupCodec.decode(data: jsonData)
                expectEqual(decoded, backup, "v2 Backup encode/decode round-trip")
                expectEqual(decoded.resolvedLanguage, .simplifiedChinese, "Resolved language matches zh-Hans")
                expectEqual(decoded.resolvedLocationCompatibility, .automatic, "Resolved location compatibility")
                expectEqual(decoded.resolvedRouteUnit(for: Locale(identifier: "en_US")), .kilometres, "Explicit route unit overrides locale default")
            } catch {
                expect(false, "Valid v2 backup encode/decode failed: \(error)")
            }

            // Legacy v1 (0.9.4) backup missing routeUnitRawValue, movementSpeeds, languageCode
            let legacyV1JSON = """
            {
              "schemaVersion": 1,
              "createdAt": "2026-09-26T12:00:00.500Z",
              "favourites": [
                { "name": "Home", "subtitle": "Saved", "latitude": 35.6762, "longitude": 139.6503 }
              ],
              "history": [],
              "appearanceRawValue": "automatic",
              "mapDisplayStyleRawValue": "standard",
              "locationCompatibilityRawValue": "off"
            }
            """.data(using: .utf8)!

            do {
                let legacy = try BackupCodec.decode(data: legacyV1JSON)
                expectEqual(legacy.schemaVersion, 1, "v1 backup decodes cleanly")
                expectEqual(legacy.resolvedLocationCompatibility, .off, "v1 compatibility preserved")
                expectEqual(legacy.resolvedMovementSpeeds, .default, "v1 defaults missing movementSpeeds")
                expectEqual(legacy.resolvedLanguage, .system, "v1 defaults missing languageCode to .system")
                expectEqual(legacy.resolvedRouteUnit(for: Locale(identifier: "en_US")), .miles, "v1 falls back to US miles")
                expectEqual(legacy.resolvedRouteUnit(for: Locale(identifier: "zh_CN")), .kilometres, "v1 falls back to CN km")
            } catch {
                expect(false, "Legacy v1 backup should decode gracefully, got: \(error)")
            }

            // Strict validation error cases
            let expectBackupError: @MainActor (String, BackupCodecError, String) -> Void = { json, expected, label in
                do {
                    _ = try BackupCodec.decode(data: json.data(using: .utf8)!)
                    expect(false, "\(label) should fail validation")
                } catch let err as BackupCodecError {
                    expectEqual(err, expected, label)
                } catch {
                    expect(false, "\(label) threw wrong error type: \(error)")
                }
            }

            expectBackupError(
                #"{"schemaVersion":99,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"standard"}"#,
                .unsupportedSchemaVersion(99),
                "Rejects future schema version"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"neon","mapDisplayStyleRawValue":"standard"}"#,
                .invalidAppearance("neon"),
                "Rejects invalid appearance"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"3d"}"#,
                .invalidMapDisplayStyle("3d"),
                "Rejects invalid map style"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"standard","routeUnitRawValue":"knots"}"#,
                .invalidRouteUnit("knots"),
                "Rejects invalid route unit"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"standard","locationCompatibilityRawValue":"always"}"#,
                .invalidLocationCompatibility("always"),
                "Rejects invalid location compatibility"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"standard","languageCode":"tlh"}"#,
                .invalidLanguageCode("tlh"),
                "Rejects invalid language code"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[{"name":"Bad","subtitle":"","latitude":91.0,"longitude":0.0}],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"standard"}"#,
                .invalidLocationCoordinate(section: "favourites", index: 0),
                "Rejects invalid favourite coordinate"
            )
            expectBackupError(
                #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"light","mapDisplayStyleRawValue":"standard","movementSpeeds":{"walkingSpeedMetresPerSecond":50.0,"cyclingSpeedMetresPerSecond":5.0,"drivingSpeedMetresPerSecond":13.9}}"#,
                .invalidMovementSpeed(mode: .walking, value: 50.0),
                "Rejects out-of-range movement speed in backup"
            )
        }

        // MARK: 7. MovementFormatting Tests

        runSection("MovementFormatting: imperial/metric thresholds, speeds & durations") {
            let enUS = Locale(identifier: "en_US")
            let enGB = Locale(identifier: "en_GB")
            let deDE = Locale(identifier: "de_DE")
            let zhCN = Locale(identifier: "zh_CN")

            expectEqual(RouteUnitPreference.defaultForLocale(enUS), .miles, "US defaults to miles")
            expectEqual(RouteUnitPreference.defaultForLocale(enGB), .miles, "UK defaults to miles")
            expectEqual(RouteUnitPreference.defaultForLocale(deDE), .kilometres, "DE defaults to kilometres")
            expectEqual(RouteUnitPreference.defaultForLocale(zhCN), .kilometres, "CN defaults to kilometres")

            // Imperial threshold: < 0.25 mi -> yd, >= 0.25 mi -> mi
            expectEqual(MovementFormatting.formatDistance(0, unit: .miles, locale: enUS), "0 yd", "0m -> 0 yd")
            expectEqual(MovementFormatting.formatDistance(100, unit: .miles, locale: enUS), "109 yd", "100m -> 109 yd")
            expectEqual(MovementFormatting.formatDistance(400, unit: .miles, locale: enUS), "437 yd", "400m (<0.25mi) -> 437 yd")
            expectEqual(MovementFormatting.formatDistance(402.336, unit: .miles, locale: enUS), "0.25 mi", "Exact 0.25 mi threshold -> 0.25 mi")
            expectEqual(MovementFormatting.formatDistance(1609.344, unit: .miles, locale: enUS), "1.0 mi", "1 mile -> 1.0 mi")
            expectEqual(MovementFormatting.formatDistance(200_000, unit: .miles, locale: enUS), "124 mi", "Large imperial distance -> whole miles")

            // Metric threshold: < 1 km -> m, >= 1 km -> km
            expectEqual(MovementFormatting.formatDistance(0, unit: .kilometres, locale: enUS), "0 m", "0m -> 0 m")
            expectEqual(MovementFormatting.formatDistance(250, unit: .kilometres, locale: enUS), "250 m", "250m -> 250 m")
            expectEqual(MovementFormatting.formatDistance(999, unit: .kilometres, locale: enUS), "999 m", "999m -> 999 m")
            expectEqual(MovementFormatting.formatDistance(999.7, unit: .kilometres, locale: enUS), "1.0 km", "999.7m rounds to 1.0 km cleanly")
            expectEqual(MovementFormatting.formatDistance(1000, unit: .kilometres, locale: enUS), "1.0 km", "1000m -> 1.0 km")
            expectEqual(MovementFormatting.formatDistance(2500, unit: .kilometres, locale: deDE), "2,5 km", "German locale uses comma decimal")
            expectEqual(MovementFormatting.formatDistance(150_000, unit: .kilometres, locale: enUS), "150 km", "Large metric distance -> whole km")

            // Speed formatting & round-trip conversions
            expectEqual(MovementFormatting.formatSpeed(1.4, unit: .miles, locale: enUS), "3.1 mph", "Walking speed in mph")
            expectEqual(MovementFormatting.formatSpeed(1.4, unit: .kilometres, locale: enUS), "5.0 km/h", "Walking speed in km/h")
            expectEqual(MovementFormatting.formatSpeed(13.9, unit: .miles, locale: enUS), "31 mph", "Driving speed in mph")
            expectEqual(MovementFormatting.formatSpeed(13.9, unit: .kilometres, locale: enUS), "50 km/h", "Driving speed in km/h")

            let mph = MovementFormatting.convertSpeedToDisplay(10.0, unit: .miles)
            expectApprox(MovementFormatting.convertSpeedFromDisplay(mph, unit: .miles), 10.0, tolerance: 1e-12, "mph round-trip")
            let kmh = MovementFormatting.convertSpeedToDisplay(10.0, unit: .kilometres)
            expectApprox(kmh, 36.0, tolerance: 1e-12, "10 m/s == 36 km/h")
            expectApprox(MovementFormatting.convertSpeedFromDisplay(kmh, unit: .kilometres), 10.0, tolerance: 1e-12, "km/h round-trip")

            // Duration formatting
            expectEqual(MovementFormatting.formatDuration(-5), "0s", "Negative duration -> 0s")
            expectEqual(MovementFormatting.formatDuration(45), "45s", "45s")
            expectEqual(MovementFormatting.formatDuration(59.6), "1m", "59.6s rounds to 1m (never 60s)")
            expectEqual(MovementFormatting.formatDuration(90), "1m 30s", "90s -> 1m 30s")
            expectEqual(MovementFormatting.formatDuration(600), "10m", "600s -> 10m")
            expectEqual(MovementFormatting.formatDuration(3600), "1h", "3600s -> 1h")
            expectEqual(MovementFormatting.formatDuration(4500), "1h 15m", "4500s -> 1h 15m")
        }

        // MARK: 8. AppLanguage & BiDiIsolation Tests

        runSection("AppLanguage (10 languages + Chinese script split) & BiDiIsolation") {
            expectEqual(AppLanguage.allCases.count, 11, "System + 10 explicit languages")
            expectEqual(AppLanguage.explicitLanguages.count, 10, "10 explicit languages")

            expectEqual(AppLanguage.system.localeIdentifier, nil, "System localeIdentifier is nil")
            expectEqual(AppLanguage.simplifiedChinese.localeIdentifier, "zh-Hans", "Simplified Chinese identifier")
            expectEqual(AppLanguage.simplifiedChinese.nativeSubtitle, "简体中文", "Simplified Chinese native subtitle")
            expectEqual(AppLanguage.traditionalChinese.localeIdentifier, "zh-Hant", "Traditional Chinese identifier")
            expectEqual(AppLanguage.traditionalChinese.nativeSubtitle, "繁體中文", "Traditional Chinese native subtitle")
            expectEqual(AppLanguage.hebrew.nativeSubtitle, "עברית", "Hebrew native subtitle")
            expectEqual(AppLanguage.arabic.nativeSubtitle, "العربية", "Arabic native subtitle")

            // RTL flags
            for lang in AppLanguage.allCases {
                let expectedRTL = (lang == .hebrew || lang == .arabic)
                expectEqual(lang.isRightToLeft, expectedRTL, "RTL flag for \(lang.rawValue)")
                expect(!lang.englishTitle.isEmpty && !lang.nativeSubtitle.isEmpty, "Non-empty titles for \(lang.rawValue)")
            }

            // System language resolution (especially zh-Hans vs zh-Hant)
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["zh-Hans-CN"]), .simplifiedChinese, "zh-Hans-CN -> Simplified")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["zh-CN"]), .simplifiedChinese, "zh-CN -> Simplified")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["zh-SG"]), .simplifiedChinese, "zh-SG -> Simplified")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["zh-Hant-TW"]), .traditionalChinese, "zh-Hant-TW -> Traditional")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["zh_HK"]), .traditionalChinese, "zh_HK -> Traditional")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["zh-MO"]), .traditionalChinese, "zh-MO -> Traditional")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["he-IL"]), .hebrew, "he-IL -> Hebrew")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["iw"]), .hebrew, "legacy iw -> Hebrew")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["ar-EG"]), .arabic, "ar-EG -> Arabic")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["ko-KR", "vi-VN"]), .vietnamese, "Skips unsupported language to match Vietnamese")
            expectEqual(AppLanguage.system.resolvedLanguage(systemPreferredLanguages: ["ko-KR"]), .english, "Falls back to English when unsupported")

            expect(AppLanguage.system.resolvedIsRightToLeft(systemPreferredLanguages: ["ar-SA"]), "System Arabic resolves RTL")
            expect(!AppLanguage.system.resolvedIsRightToLeft(systemPreferredLanguages: ["zh-Hans-CN"]), "System Simplified Chinese resolves LTR")
            expectEqual(
                AppLanguage.simplifiedChinese.resolvedLocale(systemPreferredLanguages: ["en-US"]).identifier,
                "zh-Hans",
                "Explicit language overrides system preferred languages"
            )

            // BiDi LTR isolation using U+2066 (LRI) ... U+2069 (PDI)
            let pin = BiDiIsolation.isolatePairingPIN("482910")
            expectEqual(pin, "\u{2066}482910\u{2069}", "Pairing PIN wrapped in LRI/PDI")
            expectEqual(BiDiIsolation.isolateLTR(pin), pin, "isolateLTR does not double-wrap")
            expectEqual(BiDiIsolation.isolateLTR(""), "", "isolateLTR preserves empty string")

            let coordText = BiDiIsolation.isolateCoordinate(latitude: 31.23041, longitude: -121.47370)
            expectEqual(coordText, "\u{2066}31.23041, -121.47370\u{2069}", "Coordinate isolated with POSIX decimals")

            let urlText = BiDiIsolation.isolateURL(URL(string: "https://github.com/xinghaix/Roam-Control")!)
            expect(urlText.hasPrefix("\u{2066}") && urlText.hasSuffix("\u{2069}"), "URL wrapped in LRI/PDI")
        }

        // MARK: 9. PlaceSearchResolver Tests

        runSection("PlaceSearchResolver: POI, park, hospital, institution & MapFeature retention") {
            let unavailable = "暂无地点详情"

            // 1. Normal completion POI match preserves POI name and structured shortAddress.
            let normalPark = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "青山公园",
                    shortAddress: "武汉市 和平大道1546号",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区和平大道1546号"
                ),
                origin: .completion(title: "青山公园", subtitle: "和平大道1546号"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(normalPark.name, "青山公园", "Normal park completion name")
            expectEqual(normalPark.subtitle, "武汉市 和平大道1546号", "Normal park completion subtitle")

            // 2. Completion fallback when MapKit degrades to a bare street-address item (company / building).
            let bareCompany = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "湖北省武汉市青山区工业路3号",
                    shortAddress: "",
                    cityWithContext: "",
                    fullAddress: "",
                    hasPointOfInterestCategory: false
                ),
                origin: .completion(title: "一冶综合科技大楼", subtitle: "工业路3号"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(bareCompany.name, "一冶综合科技大楼", "Bare-address degradation retains company/building title")
            expectEqual(bareCompany.subtitle, "湖北省武汉市青山区工业路3号", "Bare-address degradation promotes street address to subtitle")

            // 3. Completion fallback when MapKit returns the street address from subtitle instead of park name.
            let streetDegradedPark = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "建设四路3号",
                    shortAddress: "武汉市 建设四路3号",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区建设四路3号"
                ),
                origin: .completion(title: "武汉市和平公园", subtitle: "新沟桥街道建设四路3号"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(streetDegradedPark.name, "武汉市和平公园", "Park name retained when item name degrades to street")
            expectEqual(streetDegradedPark.subtitle, "武汉市 建设四路3号", "Street address kept as subtitle")

            // 4. Sub-building completion where MapKit shortAddress merely repeats "<City> <BuildingName>".
            let hospitalBuilding = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "武汉市普仁医院5号楼",
                    shortAddress: "武汉市 武汉市普仁医院5号楼",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区武汉市普仁医院5号楼"
                ),
                origin: .completion(title: "武汉市普仁医院5号楼", subtitle: "本溪街1号武汉科技大学附属普仁医院附近"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(hospitalBuilding.name, "武汉市普仁医院5号楼", "Hospital building name preserved")
            expectEqual(hospitalBuilding.subtitle, "武汉市 本溪街1号武汉科技大学附属普仁医院附近", "Hospital building subtitle enriched with street context")

            // 5. Station / park completion where shortAddress only has city name while subtitle carries line detail.
            let stationCompletion = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "和平公园",
                    shortAddress: "武汉市",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区"
                ),
                origin: .completion(title: "和平公园", subtitle: "5号线"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(stationCompletion.name, "和平公园", "Station/park completion name")
            expectEqual(stationCompletion.subtitle, "武汉市 5号线", "City-only shortAddress enriched with line subtitle")

            // 6. Generic "Search Nearby" / "搜索附近" completion keeps the specific POI returned by MapKit.
            let genericNearby = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "华润武钢总医院",
                    shortAddress: "武汉市 冶金大道209号",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区冶金大道209号",
                    hasPointOfInterestCategory: true
                ),
                origin: .completion(title: "医院", subtitle: "搜索附近"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(genericNearby.name, "华润武钢总医院", "Generic nearby query keeps concrete hospital name")
            expectEqual(genericNearby.subtitle, "武汉市 冶金大道209号", "Generic nearby query keeps hospital address")

            // 7. Direct composite query ("<Company>, <Address>") degrading to bare street address preserves company name.
            let compositeDirect = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "湖北省武汉市青山区和平大道1560号",
                    shortAddress: "",
                    cityWithContext: "",
                    fullAddress: ""
                ),
                origin: .directQuery("中国十九冶集团有限公司湖北分公司, 和平大道1560号"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(compositeDirect.name, "中国十九冶集团有限公司湖北分公司", "Composite direct query retains company name")
            expectEqual(compositeDirect.subtitle, "湖北省武汉市青山区和平大道1560号", "Composite direct query uses resolved address as subtitle")

            // 8. Direct pure-address query keeps the resolved street address as title.
            let pureAddressDirect = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "湖北省武汉市青山区工业路3号",
                    shortAddress: "",
                    cityWithContext: "",
                    fullAddress: ""
                ),
                origin: .directQuery("青山区工业路3号"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(pureAddressDirect.name, "湖北省武汉市青山区工业路3号", "Pure address query keeps street address title")
            expectEqual(pureAddressDirect.subtitle, unavailable, "Pure address query uses unavailable placeholder when no extra detail exists")

            // 9. Tapped MapFeature preserves POI/institution/hospital/park title even on reverse-geocode fallback.
            let tappedFeatureFallback = PlaceSearchResolver.resolve(
                item: PlaceItemMetadata(
                    name: "临江大道868号",
                    shortAddress: "武汉市 临江大道868号",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区临江大道868号"
                ),
                origin: .mapFeature(title: "武汉市青山区人民政府"),
                unavailablePlaceholder: unavailable
            )
            expectEqual(tappedFeatureFallback.name, "武汉市青山区人民政府", "Tapped MapFeature retains institution title")
            expectEqual(tappedFeatureFallback.subtitle, "武汉市 临江大道868号", "Tapped MapFeature uses reverse-geocoded street subtitle")

            // 10. preferredItemIndex selects named POI when first item is a bare street address.
            let candidates = [
                PlaceItemMetadata(
                    name: "湖北省武汉市青山区工业路3号",
                    shortAddress: "",
                    cityWithContext: "",
                    fullAddress: ""
                ),
                PlaceItemMetadata(
                    name: "一冶综合科技大楼",
                    shortAddress: "武汉市 工业路3号",
                    cityWithContext: "中国湖北省武汉市",
                    fullAddress: "中国湖北省武汉市青山区工业路3号"
                ),
            ]
            expectEqual(
                PlaceSearchResolver.preferredItemIndex(
                    in: candidates,
                    origin: .directQuery("一冶综合科技大楼")
                ),
                1,
                "Prefers exact named POI over bare street address at index 0"
            )
        }

        // MARK: 10. Upstream Issue Enhancements & Edge-Case Regression Tests

        runSection("Upstream issues: HK/Macau CN provider, realLocation, multi-stop, high-speed, variation & GPX time") {
            // 1. Hong Kong Mong Kok (#22) & Macau: converted on CN AutoNavi provider, untouched internationally
            let mongKok = CLLocationCoordinate2D(latitude: 22.3193, longitude: 114.1694)
            let macau = CLLocationCoordinate2D(latitude: 22.1930, longitude: 113.5400)
            expect(CoordinateConverter.isInHongKongOrMacau(mongKok), "Mong Kok recognized in HK/Macau")
            expect(CoordinateConverter.isInHongKongOrMacau(macau), "Macau recognized in HK/Macau")
            expect(
                CoordinateConverter.usesMainlandMapProvider(locale: Locale(identifier: "zh_CN")),
                "zh_CN locale uses Mainland map provider"
            )
            expect(
                !CoordinateConverter.usesMainlandMapProvider(locale: Locale(identifier: "zh_HK")),
                "zh_HK locale does not force Mainland map provider"
            )

            let hkCNDevice = CoordinateConverter.deviceCoordinate(
                for: mongKok,
                source: .mapSelection,
                mode: .automatic,
                isMainlandMapProvider: true
            )
            expect(
                GeodesicMath.distance(from: mongKok, to: hkCNDevice) > 300.0,
                "Mong Kok converts from GCJ-02 to WGS-84 on CN map provider"
            )
            let hkIntlDevice = CoordinateConverter.deviceCoordinate(
                for: mongKok,
                source: .mapSelection,
                mode: .automatic,
                isMainlandMapProvider: false
            )
            expectEqual(hkIntlDevice.latitude, mongKok.latitude, "Mong Kok stays WGS-84 on international map provider")

            // 2. Hardware GPS (.realLocation) never double-converts even in .forceCorrection
            let beijingGPS = CLLocationCoordinate2D(latitude: 39.908722, longitude: 116.397499)
            let realForce = CoordinateConverter.deviceCoordinate(
                for: beijingGPS,
                source: .realLocation,
                mode: .forceCorrection,
                isMainlandMapProvider: true
            )
            expectEqual(realForce.latitude, beijingGPS.latitude, ".realLocation never applies gcj02ToWGS84")
            let mappedDisplay = CoordinateConverter.mapDisplayCoordinateForRealLocation(
                beijingGPS,
                mode: .automatic,
                isMainlandMapProvider: false
            )
            expect(
                GeodesicMath.distance(from: beijingGPS, to: mappedDisplay) > 300.0,
                "Real WGS-84 location maps onto GCJ-02 display space in Beijing"
            )
            let roundTrippedGPS = CoordinateConverter.deviceCoordinate(
                for: mappedDisplay,
                source: .mapSelection,
                mode: .automatic
            )
            expectApprox(roundTrippedGPS.latitude, beijingGPS.latitude, tolerance: 1e-7, "Joystick display->device round-trip lat")
            expectApprox(roundTrippedGPS.longitude, beijingGPS.longitude, tolerance: 1e-7, "Joystick display->device round-trip lon")

            // 3. BackupLocation preserves CoordinateSource (.manualCoordinates / .gpxImport)
            let manualTarget = LocationTarget(
                name: "Entered WGS",
                subtitle: "39.9042, 116.4074",
                latitude: 39.9042,
                longitude: 116.4074,
                coordinateSource: .manualCoordinates
            )
            let highSpeedPrefs = MovementSpeedPreferences(
                walkingSpeedMetresPerSecond: 1.4,
                cyclingSpeedMetresPerSecond: 4.2,
                drivingSpeedMetresPerSecond: 83.3,
                isHighSpeedUnlocked: true,
                isNaturalSpeedVariationEnabled: true
            )
            let backup = RoamControlBackup(
                favourites: [manualTarget.backupLocation],
                history: [],
                appearanceRawValue: "automatic",
                mapDisplayStyleRawValue: "standard",
                routeUnitRawValue: "kilometres",
                locationCompatibilityRawValue: "automatic",
                movementSpeeds: highSpeedPrefs,
                languageCode: "zh-Hans"
            )
            if let encoded = try? BackupCodec.encode(backup),
               let decoded = try? BackupCodec.decode(data: encoded)
            {
                let restoredTarget = LocationTarget(backupLocation: decoded.favourites[0])
                expectEqual(restoredTarget.coordinateSource, .manualCoordinates, "Backup preserves manualCoordinates source")
                expectEqual(decoded.resolvedMovementSpeeds.isHighSpeedUnlocked, true, "Backup preserves isHighSpeedUnlocked")
                expectEqual(decoded.resolvedMovementSpeeds.isNaturalSpeedVariationEnabled, true, "Backup preserves isNaturalSpeedVariationEnabled")
                expectApprox(decoded.resolvedMovementSpeeds.drivingSpeedMetresPerSecond, 83.3, tolerance: 1e-6, "Backup preserves rail driving speed")
            } else {
                expect(false, "Backup with coordinateSource and highSpeedPrefs should encode and decode")
            }

            // 4. Speed presets, High-Speed ceiling (#18/#17), and Natural Speed Variation (#21)
            expectEqual(RouteMovementMode.cycling.speedPresets().count, 4, "Cycling exposes 4 speed tiers")
            expectEqual(RouteMovementMode.driving.speedPresets(includeHighSpeed: false).count, 3, "Standard driving exposes 3 speed tiers")
            expectEqual(RouteMovementMode.driving.speedPresets(includeHighSpeed: true).count, 5, "Unlocked driving adds Rail & Jet tiers")

            let start = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
            let farEnd = GeodesicMath.destination(from: start, bearingDegrees: 90, distanceMetres: 5_000)
            if let straightRoute = PlannedRoute.fromManualPoints([start, farEnd], destinationName: "Straight") {
                var variedEngine = RouteMotionEngine(
                    route: straightRoute,
                    mode: .walking,
                    targetSpeedMetresPerSecond: 1.5,
                    naturalSpeedVariationEnabled: true
                )
                var speeds: [Double] = []
                for _ in 0..<40 {
                    let snap = variedEngine.step(dt: 0.5)
                    speeds.append(snap.currentSpeedMetresPerSecond)
                }
                let cruiseSlice = Array(speeds.suffix(30))
                let minCruise = cruiseSlice.min() ?? 0
                let maxCruise = cruiseSlice.max() ?? 0
                expect(maxCruise - minCruise > 0.03, "Natural speed variation fluctuates smoothly over time")
                expect(minCruise > 1.5 * 0.88 && maxCruise < 1.5 * 1.12, "Natural speed variation stays bounded within ±12%")

                var jetEngine = RouteMotionEngine(
                    route: straightRoute,
                    mode: .driving,
                    targetSpeedMetresPerSecond: 250.0,
                    highSpeedUnlocked: true
                )
                for _ in 0..<80 {
                    _ = jetEngine.step(dt: 0.5)
                }
                expect(jetEngine.hasArrived, "High-speed 250 m/s jet route completes 5 km cleanly within 40 s")
            }

            // 5. Multi-stop route concatenation (up to 10 stops, #21)
            let s0 = CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671)
            let s1 = GeodesicMath.destination(from: s0, bearingDegrees: 0, distanceMetres: 300)
            let s2 = GeodesicMath.destination(from: s1, bearingDegrees: 90, distanceMetres: 400)
            let s3 = GeodesicMath.destination(from: s2, bearingDegrees: 0, distanceMetres: 300)
            if let leg1 = PlannedRoute.fromManualPoints([s0, s1]),
               let leg2 = PlannedRoute.fromManualPoints([s1, s2]),
               let leg3 = PlannedRoute.fromManualPoints([s2, s3]),
               let multiRoute = PlannedRoute.concatenatingLegs(
                   [leg1, leg2, leg3],
                   intermediateStops: [s1, s2],
                   pauseAtIntermediateStops: true,
                   destinationName: "Final Stop"
               )
            {
                expectApprox(multiRoute.totalDistance, 1_000.0, tolerance: 1.0, "3-leg multi-stop route total distance ~1000m")
                expectEqual(multiRoute.intermediateStopCoordinates.count, 2, "2 intermediate stop coordinates retained")
                expectEqual(multiRoute.destinationName, "Final Stop", "Multi-stop destination name")
                let pauseStops = multiRoute.maneuvers.filter(\.shouldPauseBriefly)
                expect(pauseStops.count >= 2, "Intermediate stop boundaries insert brief pause maneuvers")
            } else {
                expect(false, "Multi-stop PlannedRoute.concatenatingLegs must succeed")
            }

            // 6. GPX <time> timestamp export & recorded-pace import (#21)
            let gpxStart = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
            let gpxMid = GeodesicMath.destination(from: gpxStart, bearingDegrees: 90, distanceMetres: 500)
            let gpxEnd = GeodesicMath.destination(from: gpxMid, bearingDegrees: 90, distanceMetres: 500)
            let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
            if let timedGPX = try? GPXRouteCodec.export(
                coordinates: [gpxStart, gpxMid, gpxEnd],
                name: "Timed Ride",
                speedMetresPerSecond: 5.0,
                startDate: baseDate
            ),
               let reparsed = try? GPXRouteCodec.parse(data: timedGPX),
               let gpxRoute = PlannedRoute.fromGPX(reparsed)
            {
                let xmlText = String(data: timedGPX, encoding: .utf8) ?? ""
                expect(xmlText.contains("<time>"), "Exported timed GPX contains <time> tags")
                expectEqual(reparsed.timestamps?.count, 3, "Parsed GPX recovers 3 timestamps")
                let avgSpeed = reparsed.recordedAverageSpeedMetresPerSecond(totalDistanceMetres: gpxRoute.totalDistance) ?? 0
                expectApprox(avgSpeed, 5.0, tolerance: 0.15, "Parsed GPX recovers ~5.0 m/s recorded average speed")
            } else {
                expect(false, "Timed GPX export and parse round-trip must succeed")
            }
        }

        // MARK: 10. LocationRandomizer & Random Range Backup Tests

        runSection("LocationRandomizer: disk sampling, POI preservation, and backup validation") {
            struct SeededGenerator: RandomNumberGenerator {
                private var state: UInt64
                init(seed: UInt64) { self.state = seed }
                mutating func next() -> UInt64 {
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    return state
                }
            }

            // Defaults & clamping
            let defaults = LocationRandomizationPreferences.default
            expectEqual(defaults.isEnabled, false, "Randomization defaults to disabled")
            expectApprox(defaults.radiusMetres, 5.0, tolerance: 1e-9, "Default random radius is 5 m")
            expectEqual(defaults.wholeMetresRadius, 5, "Default whole metres radius is 5")

            var clampedPrefs = LocationRandomizationPreferences(isEnabled: true, radiusMetres: 0)
            expectApprox(clampedPrefs.radiusMetres, 1.0, tolerance: 1e-9, "Radius clamps lower bound to 1 m")
            clampedPrefs.setRadiusMetres(50_000)
            expectApprox(clampedPrefs.radiusMetres, 1_000.0, tolerance: 1e-9, "Radius clamps upper bound to 1000 m")
            clampedPrefs.setRadiusMetres(.nan)
            expectApprox(clampedPrefs.radiusMetres, 5.0, tolerance: 1e-9, "Non-finite radius falls back to 5 m")

            // Disabled returns exact anchor coordinate
            let anchorPOI = LocationTarget(
                name: "武汉市和平公园",
                subtitle: "湖北省武汉市青山区和平大道",
                latitude: 30.6312,
                longitude: 114.3749,
                coordinateSource: .mapSelection
            )
            var rng = SeededGenerator(seed: 0x5EED_2026)
            let disabledSample = LocationRandomizer.sample(
                around: anchorPOI.coordinate,
                preferences: .default,
                using: &rng
            )
            expectEqual(disabledSample.isRandomized, false, "Disabled preference produces unrandomized sample")
            expectEqual(disabledSample.effectiveCoordinate.latitude, anchorPOI.latitude, "Disabled lat unchanged")
            expectEqual(disabledSample.effectiveCoordinate.longitude, anchorPOI.longitude, "Disabled lon unchanged")
            expectApprox(disabledSample.offsetDistanceMetres, 0.0, tolerance: 1e-9, "Disabled offset is 0 m")

            // 5 m uniform-disk sampling & POI metadata preservation
            let fiveMetrePrefs = LocationRandomizationPreferences(isEnabled: true, radiusMetres: 5.0)
            var withinHalfRadius = 0
            var quadrants: Set<Int> = []
            var maxObservedOffset = 0.0
            let sampleCount = 500

            for _ in 0..<sampleCount {
                let sample = LocationRandomizer.sample(
                    around: anchorPOI.coordinate,
                    preferences: fiveMetrePrefs,
                    using: &rng
                )
                expect(sample.isRandomized, "Enabled sample marks isRandomized")
                expect(GeodesicMath.isValidCoordinate(sample.effectiveCoordinate), "Sampled coordinate is valid")

                let measured = GeodesicMath.distance(from: anchorPOI.coordinate, to: sample.effectiveCoordinate)
                expect(measured <= 5.0 + 1e-6, "Sampled offset stays within 5 m radius (got \(measured))")
                maxObservedOffset = max(maxObservedOffset, measured)
                if measured <= 2.5 {
                    withinHalfRadius += 1
                }
                let quadrant = Int(sample.offsetBearingDegrees / 90.0) % 4
                quadrants.insert(quadrant)

                // Effective LocationTarget preserves full POI metadata
                let effectiveTarget = anchorPOI.withCoordinate(sample.effectiveCoordinate)
                expectEqual(effectiveTarget.name, anchorPOI.name, "POI name preserved after randomization")
                expectEqual(effectiveTarget.subtitle, anchorPOI.subtitle, "POI subtitle preserved after randomization")
                expectEqual(effectiveTarget.coordinateSource, anchorPOI.coordinateSource, "CoordinateSource preserved")
            }

            let innerFraction = Double(withinHalfRadius) / Double(sampleCount)
            expect(
                innerFraction > 0.15 && innerFraction < 0.38,
                "Uniform disk inner-half area fraction near 0.25 (got \(innerFraction))"
            )
            expectEqual(quadrants.count, 4, "Samples span all 4 compass quadrants")
            expect(maxObservedOffset > 3.5, "Samples reach outer ring of 5 m disk")

            // GCJ-02 -> WGS-84 device coordinate preserves ~5 m bound in Mainland China
            let sampleCN = LocationRandomizer.sample(
                around: anchorPOI.coordinate,
                preferences: fiveMetrePrefs,
                using: &rng
            )
            let deviceAnchor = CoordinateConverter.deviceCoordinate(
                for: anchorPOI.coordinate,
                source: .mapSelection,
                mode: .automatic
            )
            let deviceEffective = CoordinateConverter.deviceCoordinate(
                for: sampleCN.effectiveCoordinate,
                source: .mapSelection,
                mode: .automatic
            )
            let deviceOffset = GeodesicMath.distance(from: deviceAnchor, to: deviceEffective)
            expect(deviceOffset <= 5.05, "WGS-84 converted offset stays within ~5 m (got \(deviceOffset))")

            // Antimeridian safety at 500 m
            let antimeridian = CLLocationCoordinate2D(latitude: 0.0, longitude: 179.99999)
            let widePrefs = LocationRandomizationPreferences(isEnabled: true, radiusMetres: 500.0)
            for _ in 0..<50 {
                let sample = LocationRandomizer.sample(
                    around: antimeridian,
                    preferences: widePrefs,
                    using: &rng
                )
                expect(GeodesicMath.isValidCoordinate(sample.effectiveCoordinate), "Antimeridian sample valid")
                let measured = GeodesicMath.distance(from: antimeridian, to: sample.effectiveCoordinate)
                expect(measured <= 500.0 + 1e-3, "Antimeridian offset within 500 m")
            }

            // Backup round-trip & invalid radius rejection
            let customRandom = LocationRandomizationPreferences(isEnabled: true, radiusMetres: 25.0)
            let backupWithRandom = RoamControlBackup(
                favourites: [],
                history: [],
                appearanceRawValue: "automatic",
                mapDisplayStyleRawValue: "standard",
                routeUnitRawValue: "kilometres",
                locationCompatibilityRawValue: "automatic",
                movementSpeeds: .default,
                locationRandomization: customRandom,
                languageCode: "zh-Hans"
            )
            if let encoded = try? BackupCodec.encode(backupWithRandom),
               let decoded = try? BackupCodec.decode(data: encoded)
            {
                expectEqual(decoded.resolvedLocationRandomization, customRandom, "Backup preserves random range preference")
            } else {
                expect(false, "Backup with locationRandomization should encode and decode")
            }

            let legacyNoRandomJSON = #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"automatic","mapDisplayStyleRawValue":"standard"}"#
            if let decodedLegacy = try? BackupCodec.decode(data: legacyNoRandomJSON.data(using: .utf8)!) {
                expectEqual(decodedLegacy.resolvedLocationRandomization, .default, "Legacy backup defaults randomization to off/5m")
            } else {
                expect(false, "Legacy backup without locationRandomization must still decode")
            }

            let badRadiusJSON = #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"automatic","mapDisplayStyleRawValue":"standard","locationRandomization":{"isEnabled":true,"radiusMetres":2500}}"#
            do {
                _ = try BackupCodec.decode(data: badRadiusJSON.data(using: .utf8)!)
                expect(false, "Out-of-range random radius must fail backup decoding")
            } catch let error as BackupCodecError {
                expectEqual(error, .invalidLocationRandomizationRadius(2500), "Out-of-range random radius error")
            } catch {
                expect(false, "Unexpected error type for out-of-range random radius: \(error)")
            }
        }

        // MARK: 11. Cellular Quick Toggle (Plan A Acceleration + Plan B Shortcuts)

        runSection("Cellular Quick Toggle & Shortcuts") {
            let defaults = CellularShortcutPreferences.default
            expect(!defaults.isEnabled, "Shortcuts one-tap defaults to off until user installs")
            expectEqual(defaults.shortcutName, "Roam Cellular Toggle", "Default shortcut name")
            expect(!defaults.autoRestoreWhenReady, "Auto-restore defaults to off")
            expect(defaults.readyFeedbackEnabled, "Ready vibration/banner feedback defaults to on")
            expect(!defaults.isConfiguredAndEnabled, "Not configured while disabled")

            let customChinese = CellularShortcutPreferences(
                isEnabled: true,
                shortcutName: "  Roam 蜂窝切换  ",
                autoRestoreWhenReady: true,
                readyFeedbackEnabled: true
            )
            expectEqual(customChinese.shortcutName, "Roam 蜂窝切换", "Shortcut name trimmed")
            expect(customChinese.isConfiguredAndEnabled, "Enabled custom shortcut is configured")
            expect(!CellularShortcutPreferences.isValidShortcutName("   "), "Blank shortcut name invalid")
            expect(
                !CellularShortcutPreferences.isValidShortcutName(String(repeating: "a", count: 121)),
                "Overlong shortcut name invalid"
            )

            // x-callback-url construction & round-trip parsing
            if let offURL = CellularShortcutURLBuilder.runURL(shortcutName: "Roam 蜂窝切换", action: .turnOff),
               let components = URLComponents(url: offURL, resolvingAgainstBaseURL: false)
            {
                expectEqual(components.scheme, "shortcuts", "URL scheme is shortcuts")
                expectEqual(components.host, "x-callback-url", "URL host is x-callback-url")
                expectEqual(components.path, "/run-shortcut", "URL path is /run-shortcut")
                let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
                expectEqual(items["name"], "Roam 蜂窝切换", "Shortcut name preserved across encoding")
                expectEqual(items["input"], "text", "Input mode is text")
                expectEqual(items["text"], "off", "Text payload is off")
                if let successRaw = items["x-success"], let successURL = URL(string: successRaw) {
                    expectEqual(
                        CellularShortcutCallback.parse(successURL),
                        .completed(.turnOff),
                        "x-success callback round-trips to .completed(.turnOff)"
                    )
                } else {
                    expect(false, "x-success must parse into valid callback URL")
                }
                if let cancelRaw = items["x-cancel"], let cancelURL = URL(string: cancelRaw) {
                    expectEqual(
                        CellularShortcutCallback.parse(cancelURL),
                        .cancelled,
                        "x-cancel callback round-trips to .cancelled"
                    )
                } else {
                    expect(false, "x-cancel must parse into valid callback URL")
                }
                if let errorRaw = items["x-error"], let errorURL = URL(string: errorRaw) {
                    expectEqual(
                        CellularShortcutCallback.parse(errorURL),
                        .failed(errorMessage: nil),
                        "x-error callback round-trips to .failed"
                    )
                } else {
                    expect(false, "x-error must parse into valid callback URL")
                }
            } else {
                expect(false, "Valid shortcut name must produce x-callback-url")
            }

            expect(
                CellularShortcutURLBuilder.runURL(shortcutName: "   ", action: .turnOn) == nil,
                "Blank shortcut name produces nil URL"
            )

            // Callback URL parsing edge cases
            expectEqual(
                CellularShortcutCallback.parse(URL(string: "roamcontrol://cellular-shortcut?action=on")!),
                .completed(.turnOn),
                "Parses turnOn callback"
            )
            expectEqual(
                CellularShortcutCallback.parse(URL(string: "roamcontrol://cellular-shortcut?action=error&errorMessage=Not%20Found")!),
                .failed(errorMessage: "Not Found"),
                "Parses error callback with message"
            )
            expect(
                CellularShortcutCallback.parse(URL(string: "https://example.com/cellular-shortcut?action=off")!) == nil,
                "Rejects non-roamcontrol scheme"
            )
            expect(
                CellularShortcutCallback.parse(URL(string: "roamcontrol://other?action=off")!) == nil,
                "Rejects unrelated callback host"
            )

            // Plan A & Plan B pure policies
            expect(
                CellularFlowAccelerationPolicy.shouldStartFreshTunnelOnCellularDrop(
                    isAppActive: true,
                    isAppInactive: false,
                    needsVPNConfigurationSave: true
                ),
                "Starts tunnel immediately while foreground active"
            )
            expect(
                CellularFlowAccelerationPolicy.shouldStartFreshTunnelOnCellularDrop(
                    isAppActive: false,
                    isAppInactive: true,
                    needsVPNConfigurationSave: false
                ),
                "Starts tunnel immediately while Control Center (.inactive) is open and VPN profile is saved"
            )
            expect(
                !CellularFlowAccelerationPolicy.shouldStartFreshTunnelOnCellularDrop(
                    isAppActive: false,
                    isAppInactive: true,
                    needsVPNConfigurationSave: true
                ),
                "Defers tunnel start in .inactive when VPN profile needs saving/permission"
            )
            expect(
                !CellularFlowAccelerationPolicy.shouldStartFreshTunnelOnCellularDrop(
                    isAppActive: false,
                    isAppInactive: false,
                    needsVPNConfigurationSave: false
                ),
                "Never starts NEVPNConnection while .background (e.g. inside Apple Shortcuts)"
            )
            expect(
                CellularFlowAccelerationPolicy.shouldAutoDismissTurnBackOn(
                    isShowingTurnBackOn: true,
                    isCellularSatisfied: true
                ),
                "Auto-dismisses turnBackOn when cellular reconnects"
            )
            expect(
                !CellularFlowAccelerationPolicy.shouldAutoDismissTurnBackOn(
                    isShowingTurnBackOn: true,
                    isCellularSatisfied: false
                ),
                "Keeps turnBackOn visible while cellular is still off"
            )
            expect(
                CellularFlowAccelerationPolicy.shouldPostReadyBannerNotification(
                    wasAwaitingCellularOff: true,
                    isAppActive: false,
                    readyFeedbackEnabled: true
                ),
                "Posts banner notification when ready while Control Center or Settings is open"
            )
            expect(
                !CellularFlowAccelerationPolicy.shouldPostReadyBannerNotification(
                    wasAwaitingCellularOff: true,
                    isAppActive: true,
                    readyFeedbackEnabled: true
                ),
                "Skips duplicate banner notification when Roam Control is already active"
            )
            expect(
                CellularFlowAccelerationPolicy.shouldAutoTriggerRestoreShortcut(
                    preferences: customChinese,
                    isShowingTurnBackOn: true,
                    isCellularSatisfied: false,
                    isAppActive: true,
                    alreadyTriggeredThisAttempt: false
                ),
                "Auto-triggers restore shortcut once when enabled & ready in foreground"
            )
            expect(
                !CellularFlowAccelerationPolicy.shouldAutoTriggerRestoreShortcut(
                    preferences: customChinese,
                    isShowingTurnBackOn: true,
                    isCellularSatisfied: false,
                    isAppActive: true,
                    alreadyTriggeredThisAttempt: true
                ),
                "Never auto-triggers restore shortcut twice in the same attempt"
            )

            // Backup round-trip & invalid shortcut name rejection
            let backupWithShortcut = RoamControlBackup(
                favourites: [],
                history: [],
                appearanceRawValue: "automatic",
                mapDisplayStyleRawValue: "standard",
                routeUnitRawValue: "kilometres",
                locationCompatibilityRawValue: "automatic",
                movementSpeeds: .default,
                locationRandomization: .default,
                cellularShortcut: customChinese,
                languageCode: "zh-Hans"
            )
            if let encoded = try? BackupCodec.encode(backupWithShortcut),
               let decoded = try? BackupCodec.decode(data: encoded)
            {
                expectEqual(decoded.resolvedCellularShortcut, customChinese, "Backup preserves cellular shortcut preference")
            } else {
                expect(false, "Backup with cellularShortcut should encode and decode")
            }

            let legacyNoShortcutJSON = #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"automatic","mapDisplayStyleRawValue":"standard"}"#
            if let decodedLegacy = try? BackupCodec.decode(data: legacyNoShortcutJSON.data(using: .utf8)!) {
                expectEqual(decodedLegacy.resolvedCellularShortcut, .default, "Legacy backup defaults cellular shortcut cleanly")
            } else {
                expect(false, "Legacy backup without cellularShortcut must still decode")
            }

            let badShortcutJSON = #"{"schemaVersion":2,"createdAt":"2026-10-20T00:00:00Z","favourites":[],"history":[],"appearanceRawValue":"automatic","mapDisplayStyleRawValue":"standard","cellularShortcut":{"isEnabled":true,"shortcutName":"   "}}"#
            do {
                _ = try BackupCodec.decode(data: badShortcutJSON.data(using: .utf8)!)
                expect(false, "Blank cellular shortcut name must fail backup decoding")
            } catch let error as BackupCodecError {
                expectEqual(error, .invalidCellularShortcutName("   "), "Blank cellular shortcut name error")
            } catch {
                expect(false, "Unexpected error type for blank cellular shortcut name: \(error)")
            }
        }

        print("")
        print("TOTAL: \(state.passed) passed, \(state.failed) failed")
        if state.failed > 0 {
            exit(1)
        }
    }
}
