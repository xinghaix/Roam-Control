# Changelog

Public-facing changes to Roam Control are recorded here.

This source-available repository (`xinghaix/Roam-Control`) provides full SwiftUI & Rust source parity through **0.9.16 (Build 117)** with a built-in local PacketTunnel VPN, selectable third-party proxy VPN modes with two-stage verification, single-swipe & Apple Shortcuts cellular acceleration across both Built-in and third-party VPNs, pairing code notification banners, cryptographic pairing verification, 10 interface languages, and zero telemetry or private backends. Historical upstream binary release notes (`0.9.3`–`0.9.9`) are preserved below for reference.

See [Current Release](Documentation/CurrentRelease.md), [Release History](Documentation/ReleaseHistory.md), and [Download History](Documentation/DownloadHistory.md) for additional release records.

## 0.9.16 (Build 117)

Source-available release from `xinghaix/Roam-Control` (`v0.9.16`). Released 4 December 2026.

### Full 3-Step Cellular One-Tap & Auto-Reverify Parity for Surge & Third-Party VPNs

- **Third-party VPN cellular-only 3-step flow (`LocalDeviceSessionCoordinator` + `MobileDataGuidanceView`)**: extends the focused 3-step cellular modal (`Cellular Off → Start Session → Restore 5G`), Apple Shortcuts one-tap turn-off/auto-restore loop, and single-swipe Control Center completion to **Surge, Loon, Shadowrocket, sing-box, and Other Compatible VPNs**. On 4G/5G without Wi-Fi, Roam Control keeps your third-party VPN connected, guides you through briefly toggling Mobile Data off (never disconnecting or restarting the external VPN), completes `_remotepairing._tcp.` + `10.7.0.1` handshake immediately over the active VIF, and automatically restores 5G once simulation activates.
- **Automatic cellular-off re-verification & auto-restore in Settings (`ConnectionDiagnosticsCoordinator` + `BuiltInTunnelSettingsView` + `ConnectionHealthView`)**: generalizes `isAwaitingCellularOffForCheck` so **Settings › VPN Tunnel** and **Connection Health** automatically complete Surge/third-party verification the moment Mobile Data turns off (reusing the connected VPN without restarting) and auto-restore 5G via Shortcut once verified.
- **Provider-aware UI copy & 10-language localizations**: updates `MobileDataGuidanceView`'s top-right `⋯` menu (`Open Surge` / `Use Built-in VPN Instead`), Connection Help cellular entry, and Surge/third-party cellular instructions across all 10 languages (`1,168` Localizable keys × 10 languages).

### Release Artifact (`v0.9.16`)

- IPA: `RoamControl-0.9.16.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex` and verified `Roam Cellular Toggle.shortcut`; supports iOS 26.0+)
- Build timestamp: `2026-12-04T11:12:05Z`
- SHA-256: `d7e94c71b271122062445f75a06a9a1e6afb560d9703e510ea0f8eaeb39c77b7`
- [GitHub release (`v0.9.16`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.16)

## 0.9.15-2 (Build 116)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.15-2`). Released 4 December 2026.

### Built-in VPN Startup Race Fix, 3-Step Cellular Modal Redesign & Bottom-Card Cellular Quick Toggle

- **Connect built-in VPN on 4G/5G FIRST & reuse while offline (`TunnelMode` + `LocalDeviceSessionCoordinator` + `BuiltInTunnelSettingsView` + `ConnectionHealthView`)**: resolves iOS `nesessionmanager` stalling cold-starts of a disconnected `NEPacketTunnelProvider` in `"waiting for network"` when completely offline (no Wi-Fi and cellular off). On cellular-only networks, Roam Control now connects its built-in local VPN first while 4G/5G is still active (~0.3s), keeps that connected `utun` alive without tearing it down when Mobile Data switches off, immediately runs `_remotepairing._tcp.` + `10.7.0.1` handshake over the connected tunnel, and auto-restores 5G as soon as location simulation activates (and after VPN Tunnel verification passes). Also ensures `startVPNTunnel()` is never called in `.background` while Apple Shortcuts runs, and surfaces clear offline guidance if started while already offline with VPN disconnected.
- **Clean wedged `.connecting`/`.disconnecting` recovery & disconnect-error diagnostics (`BuiltInTunnelManager` + `BuiltInTunnelSettingsView`)**: explicitly stops and awaits teardown of any wedged `.connecting`, `.reasserting`, or `.disconnecting` tunnel before issuing `startVPNTunnel()`, awaits teardown on timeout so immediate retries never drop into a stale state, re-issues `startVPNTunnel()` once if stuck `.disconnected`, captures `NEVPNConnection.fetchLastDisconnectError` diagnostics (shown as monospaced detail on Built-in VPN failures in Settings), and guards `BuiltInTunnelSettingsView` & `ConnectionHealthView` auto-verification against `.background` transitions.
- **3-step focused cellular guidance modal & map bottom-card cellular quick toggle (`MobileDataGuidanceView` + `LocationSelectionCard` + `HomeView`)**: streamlines `MobileDataGuidanceView` with a compact 3-step progress bar (`Cellular Off → Start Session → Restore 5G`), moves secondary troubleshooting actions (`Continue Now`, `Restart Built-in VPN`, `Shortcut Settings`) into a top-right `⋯` menu, hides the redundant turn-off button once cellular is off, and adds a single-row cellular quick-toggle pill (`Turn Off` / `Turn On` / `Set Up`) to `LocationSelectionCard` whenever on cellular-only or offline networks (`1,158` Localizable keys × 10 languages).

### Release Artifact (`v0.9.15-2`)

- IPA: `RoamControl-0.9.15-2.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex` and verified `Roam Cellular Toggle.shortcut`; supports iOS 26.0+)
- Build timestamp: `2026-12-04T10:45:06Z`
- SHA-256: `d8e14c65c757cc03a9bf88c898f430ee69034eb0857363f1005d503ec745fcba`
- [GitHub release (`v0.9.15-2`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.15-2)

## 0.9.15-1 (Build 115)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.15-1`). Released 4 December 2026.

### Bundled Cellular Shortcut Type-Coercion Fix (iOS 18+/26+)

- **Fix `If` condition text coercion in `Roam Cellular Toggle.shortcut` (`scripts/build-cellular-shortcut.py`)**: prepends an explicit `Text` (`is.workflow.actions.gettext`) action coercing Shortcut Input to `WFStringContentItem` and encodes both conditionals using Apple's modern `WFConditions` (`WFContentPredicateTableTemplate`) with `WFCoercionVariableAggrandizement`. Resolves iOS Shortcuts marking `"is"` red and failing with *"Please choose a value for each of the parameters in this action"* when evaluating un-coerced `ExtensionInput`.
- **Clean shortcut metadata & live `WorkflowKit` regression check**: removes unneeded `NCWidget`/`WatchKit` workflow types, re-signs with `shortcuts sign --mode anyone`, and adds a live `WorkflowKit` verification in `scripts/test-builtin-tunnel.py` confirming `WFTextInputParameter` (`"off"` / `"on"`) is exposed on both conditionals.

### Release Artifact (`v0.9.15-1`)

- IPA: `RoamControl-0.9.15-1.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex` and fixed `Roam Cellular Toggle.shortcut`; supports iOS 26.0+)
- Standalone signed shortcut: `Roam Cellular Toggle.shortcut` (SHA-256 `1460808eb1a910320bfe92c893f661b62788c94f68fbb83a109abc4400757d2c`)
- Build timestamp: `2026-12-04T10:03:54Z`
- SHA-256: `a259929f3d0e7bee8ee5bf52584005837d5a934d2ed05f20224947d427577848`
- [GitHub release (`v0.9.15-1`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.15-1)

## 0.9.15 (Build 114)

Source-available release from `xinghaix/Roam-Control` (`v0.9.15`). Released 4 December 2026.

### Cellular Quick Toggle: Single-Swipe Control Center Acceleration & Apple Shortcuts One-Tap Loop

- **Zero-config single-swipe Control Center flow (`LocalDeviceSessionCoordinator` + `MobileDataGuidanceView`)**: immediately starts the fresh built-in VPN and completes the `10.7.0.1` handshake the instant Mobile Data switches off — even while Control Center is still open (`.inactive`) or during a short-lived background assertion (Settings/Shortcuts) — without requiring the user to dismiss Control Center first; delivers a success haptic and local banner alert (`com.roamcontrol.cellular.ready`) the moment simulation activates so you can toggle Mobile Data off and back on in a single Control Center pull-down; and automatically dismisses the restore prompt as soon as 4G/5G reconnects.
- **One-tap Apple Shortcuts loop & bundled signed shortcut (`CellularShortcutAssistant` + `CellularShortcutSettingsView`)**: bundles an Apple-signed `Roam Cellular Toggle.shortcut` (`AEA1`, reproducibly built via `scripts/build-cellular-shortcut.py` and `shortcuts sign --mode anyone`) that deterministically handles `"off"`, `"on"`, and direct manual toggle; adds `shortcuts://x-callback-url/run-shortcut` invocation with automatic return via `roamcontrol://cellular-shortcut`, one-tap offline shortcut import, customizable shortcut name, opt-in **Auto-Restore Mobile Data When Ready**, non-destructive **Test Shortcut Round-Trip (Safe)** verification, 3-step manual build guide, and iOS 18+/26+ standalone Control Center button guidance.
- **Multi-screen integration, Backup & Restore & 10-language parity**: exposes **Cellular Quick Toggle** under **Settings › Device**, adds one-tap turn-off/restore and quick setup buttons across `MobileDataGuidanceView`, `BuiltInTunnelSettingsView`, and `ConnectionHealthView`, persists and validates `CellularShortcutPreferences` in Backup & Restore, adds 10-language localizations (`1,140` Localizable keys × 10 languages), and expands Swift 6 (`3,861` assertions) and Python invariant tests.

### Release Artifact (`v0.9.15`)

- IPA: `RoamControl-0.9.15.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex` and bundled `Roam Cellular Toggle.shortcut`; supports iOS 26.0+)
- Build timestamp: `2026-12-04T05:42:41Z`
- SHA-256: `26f75e43133d5187847f5fc2e2c481121d1edaefd87572c53492ad8ef67b0b1c`
- [GitHub release (`v0.9.15`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.15)

## 0.9.14 (Build 113)

Source-available release from `xinghaix/Roam-Control` (`v0.9.14`). Released 4 December 2026.

### Active Effective Location Switcher & Random Location Range (m)

- **Quick switch to currently effective location (`HomeView` + `MapViewModel` + `LocationSelectionCard`)**: keeps a persistent green active-location beacon on the map during fixed-location simulation even while panning or inspecting another candidate pin; upgrades the bottom-right floating location button to jump straight back to the currently effective position (green for active fixed simulation, blue follow-recovery for moving routes/joystick, blue GPS locate when idle) with sensible street/circle framing; and adds a one-tap **Current Location** shortcut in `LocationSelectionCard` whenever viewing an unapplied candidate pin while a session is active.
- **Opt-in Random Location Range in Settings (`LocationRandomizer` + `SettingsView` + `AppModel`)**: adds a **Random Location Range** toggle (off by default) with configurable radius in metres (`1`–`1000 m`, default `5 m`, presets `3 / 5 / 10 / 20 / 50 / 100 / 500 m`, numeric input & stepper) using area-uniform disk sampling ($r = R\sqrt{u}$) backed by `GeodesicMath.destination`.
- **Anchor vs. effective separation, map circle visualization & one-tap Re-roll**: keeps user-selected POI names, street subtitles, favourites, and history intact without reverse-geocoding drift while sending the randomized effective coordinate (with full Mainland China `GCJ-02 → WGS-84` alignment); displays dashed preview and active radius circles on Apple Maps; adds an active offset readout with one-tap **Re-roll** on `LocationSelectionCard`; and preserves the setting across Backup & Restore (`1,085` Localizable keys × 10 languages).

### Release Artifact (`v0.9.14`)

- IPA: `RoamControl-0.9.14.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`; supports iOS 26.0+)
- Build timestamp: `2026-12-04T02:55:33Z`
- SHA-256: `d3b1ea720ee01b1716da98cb0c5c9a7696c1e9f39bb643fae98b97d4aedaabf9`
- [GitHub release (`v0.9.14`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.14)

## 0.9.13 (Build 112)

Source-available release from `xinghaix/Roam-Control` (`v0.9.13`). Released 1 December 2026.

### HK/Macau Coordinate Accuracy, Pairing Keep-Alive, Speed Tiers & High-Speed Mode, Multi-Stop Routing, GPX Timing & iOS 26 Support

- **HK/Macau CN-provider GCJ-02 correction, real-location mapping & inline datum controls (`CoordinateConverter` + `LocationSelectionCard`)**: automatically applies `GCJ-02 → WGS-84` correction in Hong Kong SAR and Macau SAR when the device uses the Mainland China (`CN` / AutoNavi) map provider while keeping international map providers in `WGS-84`; adds `CoordinateSource.realLocation` and `mapDisplayCoordinateForRealLocation` to eliminate double-conversion when starting Joystick or centering on hardware GPS; preserves `coordinateSource` across Backup & Restore; and adds an inline compatibility & manual-coordinate datum (`WGS-84` / `GCJ-02`) menu directly on `LocationSelectionCard`.
- **First-time pairing 3-minute keep-alive, keypad guidance & `10.7.x.x/32` `utun` matching (`OnDevicePairingCoordinator` + `RoamPairingFFI`)**: pre-requests Location When-In-Use and Notification permissions on `GetSettingsReadySheet` so `BackgroundLocationKeepAlive` keeps first-time pairing active for up to 3 minutes while Settings is open, sets `.active` interruption priority on pairing banners, adds troubleshooting guidance when iOS Settings omits the numeric keypad, and extends primary `utun` matching in `RoamPairingFFI` to `10.7.x.x/32` point-to-point interfaces.
- **Speed presets, tuned cycling pace, High-Speed unlock & natural cruise variation (`RouteMovementMode` + `RouteMotionEngine`)**: tunes default cycling cruising speed to `4.2 m/s` (`~15.1 km/h`), adds one-tap speed tier chips across Walking, Cycling, and Driving, adds **Natural Speed Variation** for organic non-robotic straightaway pacing, and adds **Unlock High-Speed Range** extending Driving and Joystick top speeds up to `350 m/s` (`1,260 km/h`, with Rail and Jet presets).
- **Multi-stop road routing (up to 10 stops) & GPX `<time>` pacing (`PlannedRoute` + `WalkingRoutePlanner` + `GPXRouteCodec`)**: supports queuing up to 9 intermediate stops plus a final destination (`10` stops total) along Apple Maps routes with automatic brief pauses at intermediate stops, exports ISO-8601 `<time>` trackpoints in GPX 1.1 files at the selected pace, and automatically adopts recorded track pace when importing timestamped GPX files.
- **iOS 26.0+ deployment compatibility**: lowers `IPHONEOS_DEPLOYMENT_TARGET` to `26.0` across `RoamControl.app` and `RoamControlTunnel.appex` (`1,072` Localizable keys × 10 languages), gating iOS 27-only on-device pairing cleanly behind `#available(iOS 27.0, *)` while supporting computer-generated `RPPairing` file import on iOS 26.x.

### Release Artifact (`v0.9.13`)

- IPA: `RoamControl-0.9.13.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`; supports iOS 26.0+)
- Build timestamp: `2026-12-01T10:53:34Z`
- SHA-256: `52c8677e3a66305f30cac7d9ddc90690379eefbdcb140e73e1471c48ba5ad621`
- [GitHub release (`v0.9.13`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.13)

## 0.9.12-2 (Build 111)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.12-2`). Released 1 December 2026.

### POI Name & Coordinate Retention Across Search Suggestions, Direct Queries & Map Icons

- **Native `MKLocalSearch.Request(completion:)` resolution (`MapViewModel`)**: preserves the underlying `MKLocalSearchCompletion` handle when selecting autocomplete suggestions instead of re-querying a comma-joined `"<title>, <subtitle>"` string via `naturalLanguageQuery`, keeping exact POI names, street subtitles, and building-level coordinates for companies, parks, hospitals, schools, and public institutions while preventing cross-city ambiguity jumps.
- **Multi-layer place name & subtitle fallback (`PlaceSearchResolver`)**: syncs the visible map region to `MKLocalSearchCompleter` and `MKLocalSearch.Request`, prefers named POI candidates over bare street-address geocodes, enriches city-only or redundant sub-building `shortAddress` values with completion street/line context, and retains user-selected POI titles when MapKit degrades to bare street numbers.
- **Direct map POI icon selection (`HomeView` + `MapFeature`)**: enables tapping parks, hospitals, companies, institutions, and physical features directly on the Apple Map (`MKMapItemRequest(feature:)` with `MKReverseGeocodingRequest` street-address fallback) while preserving dropped-pin reverse geocoding on open ground and manual route point drawing.

### Release Artifact (`v0.9.12-2`)

- IPA: `RoamControl-0.9.12-2.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-12-01T09:29:09Z`
- SHA-256: `3e93647dfaf96d734e0371af67571f7d94edfeeb55f16dc5d721e11e91ec3e6b`
- [GitHub release (`v0.9.12-2`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.12-2)

## 0.9.12-1 (Build 110)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.12-1`). Released 1 December 2026.

### Surge & Third-Party VIF `utun` Fallback + Cellular-Only Proxy Guidance

- **Multi-candidate `utun` & system-route fallback in `connect_peer_tcp` (`RoamPairingFFI`)**: tries `10.7.0.x` tunnel interfaces first, then system-routed `TcpStream::connect`, and falls back to binding `IP_BOUND_IF` directly onto active IPv4 proxy VIF interfaces (prioritizing Surge `198.18.0.0/15`, sing-box `172.18.x.x`, and Loon/Shadowrocket VIF blocks) so third-party rulesets with `tun-excluded-routes = 10.0.0.0/8` or competing `10.0.0.0/8` carrier tunnels cannot hijack `10.7.0.1` probes.
- **Cellular-only diagnostics & UI guidance for Surge / third-party VPNs**: clearly explains iOS `remotepairingd`'s `prohibit_cellular` restriction when a third-party proxy VPN was started on cellular without Wi-Fi, with step-by-step instructions (connect Wi-Fi and reconnect Surge, or briefly turn off Cellular Data, toggle Surge off/on, verify, and restore cellular) across all 10 languages (`1,040` Localizable keys).
- **Sideload-friendly `0.9.12-1` revision packaging**: pairs `RoamControlReleaseVersion = 0.9.12-1` with `CFBundleShortVersionString = 0.9.12.1` (`Build 110`) so both the in-app update checker and sideloading tools upgrade cleanly.

### Release Artifact (`v0.9.12-1`)

- IPA: `RoamControl-0.9.12-1.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-12-01T07:34:17Z`
- SHA-256: `888b7a3c4ff809bf6d45990de504cdcedddacbab220cbbc0787cd3559fcdb101`
- [GitHub release (`v0.9.12-1`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.12-1)

## 0.9.12 (Build 109)

Source-available release from `xinghaix/Roam-Control` (`v0.9.12`). Released 1 December 2026.

### Tunnel Profile Schema Auto-Migration, RFC 5737 Gateway & Automatic Cellular-Off Re-Verification

- **Automatic built-in VPN profile schema migration (`configurationSchemaVersion = 2`)**: forces `BuiltInTunnelManager` to stop any running older `RoamControlTunnel.appex` process, save the updated VPN configuration, and spawn the updated `PacketTunnelProvider` binary automatically after an in-place app upgrade.
- **RFC 5737 `tunnelRemoteAddress` (`192.0.2.1`) & multicast noise filtering**: prevents iOS `nesessionmanager` from installing bypass routes affecting either `10.7.0.1/32` or `127.0.0.1` (`lo0`), and drops multicast/broadcast packets (`224.0.0.0/4`) inside `PacketTunnelProvider`.
- **Automatic cellular-off re-verification on 5G/Cellular-Only**: when iOS withholds local pairing routing while cellular data is active without Wi-Fi, **VPN Tunnel** and **Connection Health** automatically restart Built-in VPN and complete verification the instant you toggle Cellular Data off in Control Center (and remind you to turn cellular back on right away).
- **Clean upgrade baseline (`0.9.12`)**: advances `CFBundleShortVersionString` so existing `0.9.11` installs (whose earlier SemVer parser predated `0.9.x-n` revision support) and sideloading installers upgrade both `RoamControl.app` and `RoamControlTunnel.appex` cleanly; subsequent minor revisions (`0.9.12-1`, `0.9.12-2`, …) are supported directly by the built-in update checker.

### Release Artifact (`v0.9.12`)

- IPA: `RoamControl-0.9.12.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-12-01T06:47:03Z`
- SHA-256: `5ff8847757258a620e44b9db2f2555e43f05e6af44bf3c630a01ae9be3e3b11a`
- [GitHub release (`v0.9.12`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.12)

## 0.9.11-1 (Build 108)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.11-1`). Released 1 December 2026.

### Built-in VPN `10.7.0.1` Return-Route Fix & Fused Verification UI

- **Fix `NEPacketTunnelNetworkSettings.tunnelRemoteAddress` hijacking `10.7.0.1/32` (`RoamControlTunnel`)**: replaces `tunnelRemoteAddress: "10.7.0.1"` with `"127.0.0.1"` (and sets `mtu = 1500`) in `PacketTunnelProvider`. Passing `"10.7.0.1"` as `tunnelRemoteAddress` caused iOS `nesessionmanager` to pin a host bypass route for `10.7.0.1/32` onto the physical interface (`en0` / `pdp_ip0`), hijacking `remotepairingd` `SYN-ACK` replies outside `utun` even when Built-in VPN showed **Connected**.
- **Fused Built-in VPN Connect & Verify UI + Third-Party VPN Separation (`BuiltInTunnelSettingsView`)**: merges the competing **Verify** and **Connect Built-in VPN** cards into a single cohesive **Connect & Verify Built-in VPN** / **Reconnect & Verify Built-in VPN** flow that starts and keeps Built-in VPN connected before immediately running two-stage verification, eliminates duplicate error banners, and cleanly isolates third-party VPN modes (Surge, Loon, Shadowrocket, sing-box, Other) from Built-in VPN controls.
- **Post-release revision versioning (`0.9.x-n`)**: adds `RoamControlReleaseVersion` in `Info.plist` / `Local.xcconfig` and teaches `SemanticVersion` to treat numeric hyphen revisions (`0.9.11-1 > 0.9.11`) as post-release updates while keeping alphabetic tags (`-beta`, `-rc`) as prereleases (`1,035` Localizable keys × 10 languages).

### Release Artifact (`v0.9.11-1`)

- IPA: `RoamControl-0.9.11-1.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-12-01T06:09:55Z`
- SHA-256: `90a4187f6b0aa76259e2a3552ce966671a975c593b5f6069f226c20e1fa0b7dc`
- [GitHub release (`v0.9.11-1`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.11-1)

## 0.9.11 (Build 107)

Source-available release from `xinghaix/Roam-Control` (`v0.9.11`). Released 1 December 2026.

### On-Device Pairing Reliability on 5G/Cellular & Post-Passcode Banner Delivery

- **Dual-stack IPv6 + IPv4 pairing listener & preflight retry (`RoamPairingFFI`)**: binds `_remotepairing-pairable-host._tcp.` on `[::]:0` with `IPV6_V6ONLY = false` so iOS `remotepairingd` connects over both IPv6 (`::1`, `fe80::`, AWDL, 5G/5GA cellular) and IPv4 (`127.0.0.1`, Wi-Fi), and absorbs pre-PIN preflight probes while iOS prompts for the device unlock passcode.
- **3-minute background pairing keep-alive (`OnDevicePairingCoordinator`)**: sustains active pairing sessions in the background for up to 3 minutes via `BackgroundLocationKeepAlive` instead of expiring after ~28 seconds when `UIApplication.beginBackgroundTask` ends.
- **Post-passcode notification timing & XPC flush**: delivers the grouped 6-digit pairing code banner (`123 456`) right after iOS finishes dismissing the **Enter Passcode** (`CoreAuthUI`) sheet onto the 6-digit pairing screen (with a single 6-second reminder if still waiting), detects disabled notification banners (`alertSetting == .disabled`), and awaits `UNUserNotificationCenter` delivery before ending background execution.
- **Clear iPhone Passcode vs. 6-digit Pairing Code guidance**: explicitly distinguishes iOS's **Enter Passcode** prompt (this iPhone's lock-screen passcode) from the subsequent **6-digit pairing code** screen across **Get Settings Ready** and **Device Setup** in all 10 languages (`1,028` Localizable keys).

### Release Artifact (`v0.9.11`)

- IPA: `RoamControl-0.9.11.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-12-01T05:40:12Z`
- SHA-256: `5cab81f43273a7074635fc72e9e05cef162c7d158a206ef6941d399e0fbee135`
- [GitHub release (`v0.9.11`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.11)

## 0.9.10 (Build 106)

Source-available release from `xinghaix/Roam-Control` (`v0.9.10`). Released 1 December 2026.

### Pairing Notifications & Revoked-Pairing Detection

- **Pairing code notification banner**: immediately delivers a system notification banner with the grouped 6-digit pairing code (for example `123 456`) when on-device pairing enters the PIN stage, so you can enter the code directly in iOS Settings without switching back to Roam Control.
- **Foreground/Split View support & auto-cleanup**: presents pairing banners in foreground/multitasking contexts, opens **Device Setup** when tapped, notifies upon background Keychain completion, pre-requests notification authorization in **Get Settings Ready**, shows a one-tap Notification Settings shortcut if notifications are turned off, surfaces live PIN/progress status on the Home screen, and automatically clears used or stale pairing notifications.
- **Non-destructive cryptographic pairing verification (`rc_verify_peer_pairing`)**: **Run Connection Check** in **Connection Health** and **Save & Verify** in **VPN Tunnel** now start the built-in VPN temporarily when needed, verify `10.7.0.1` reflection, and perform a real `attempt_pair_verify` + `validate_pairing` Ed25519 handshake against `remotepairingd` without starting RSD/DVT or altering simulated location state.
- **Full-link revoked-pairing invalidation & UI sync**: when a pairing record has been cleared in iOS **Settings › Developer**, `AppModel` immediately demotes `pairingStatus`, purges the invalidated Keychain record so restarts do not resurrect a false `Ready` status, keeps healthy VPN tunnel reachability green rather than blaming the tunnel, clears residual session errors after re-pairing, and surfaces direct **Pair This iPhone** actions across **Connection Health**, **VPN Tunnel**, **Settings**, **Home**, **Location Selection**, **Walking/Cycling/Driving Route Preview**, **Joystick**, and **Session Recovery**.

### Built-in VPN Routing, Cellular Startup & Live Network Guidance

- **Built-in VPN routing bypass fix**: uses a non-IP `serverAddress` label and omits `excludedRoutes = [.default()]` in `PacketTunnelProvider` so iOS routes only `10.7.0.1/32` into the virtual tunnel interface without interfering with general traffic.
- **Cellular-off-first startup & offline guidance**: detects Wi-Fi vs. cellular-only vs. offline states (`NetworkOperatingScenario`), guides cellular-only sessions cleanly before bringing up a fresh `utun`, and surfaces live network environment cards and contextual tips across **Home**, **VPN Tunnel**, and **Connection Health**.
- **Expanded 10-language localization**: updated String Catalogs (`1,026` `Localizable.xcstrings` keys + `4` `InfoPlist.xcstrings` keys × 10 languages) across English, Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), Hebrew, Arabic, Japanese, Vietnamese, French, German, and Spanish.

### Release Artifact (`v0.9.10`)

- IPA: `RoamControl-0.9.10.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-12-01T05:06:18Z`
- SHA-256: `a57ab8a4e0d1ef47980cb37af1ac519c0785702a35b6db0c0c0334e706f4ba23`
- [GitHub release (`v0.9.10`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.10)

## 0.9.9-1 (Build 105)

Source-available release from `xinghaix/Roam-Control` (`v0.9.9-1`). Released 30 November 2026.

### Built-in PacketTunnel VPN & Third-Party Proxy VPN Modes

- **Built-in Local VPN (`RoamControlTunnel.appex`)**: replaces external `LocalDevVPN` dependency with a local-only iOS `NEPacketTunnelProvider` reflecting `10.7.0.1/32` on-device (default priority mode).
- **Selectable third-party proxy VPN modes**: supports Surge (5.23+), Loon (3.5.3+), Shadowrocket, sing-box (1.11+), and other `10.7.0.1`-reflecting VPNs alongside bundled `ProxyPlugins/` configuration templates.
- **Two-stage VPN verification**: performs VPN readiness checks plus interface-bound `rc_probe_peer_tcp` double-checks against `10.7.0.1` both immediately after saving a VPN mode in Settings and before starting every location session.
- **Strict stop teardown policy**: automatically closes Roam Control's built-in VPN only when the session used the built-in VPN, and never disconnects or toggles off third-party VPNs when stopping simulation.
- **Personal VPN coexistence & bounded auto-reconnect**: interface-bound `utun` sockets bypass Personal VPNs (e.g. IKEv2/IPsec), and active sessions perform bounded automatic reconnection on transient drops while respecting the active tunnel provider and stop policy.

### Full 0.9.3–0.9.9 Feature Parity (Source-Available)

- **Walking, Cycling, and Driving routes (5 Hz physics)**: Apple Maps routing and custom movement speeds with acceleration, cruising, manoeuvre braking/pauses, live speed/ETA display, pause/resume, route reversal, and camera follow mode.
- **Joystick free movement**: progressive analog joystick control with 5 Hz updates, unit-aware speed display, and recovery support.
- **Manual route drawing & GPX 1.1**: Points and Freehand drawing (with stroke Undo and waypoints), copy-based iOS Document Picker import/export, strict multi-segment track validation, and GPX 1.1 export.
- **Mainland China GCJ-02 coordinate compatibility**: Off, Automatic, and Force Correction modes that adjust only the device's simulated WGS-84 coordinate while preserving map pins and manually entered/GPX coordinates.
- **11-section Glass UI & Backup/Restore**: cohesive liquid-glass presentation across map, cards, onboarding, pairing, Connection Health, Privacy Details, About guide, and local JSON Backup & Restore via Files.
- **Pairing reliability & build metadata**: "Get Settings ready" preparation sheet, phase-aware pairing expiry guidance and local notification, semantic GitHub release update checker, and automated UTC `RoamControlBuildTimestamp` stamping.

### Ten Interface Languages (First-Class Simplified Chinese & RTL)

- Full 10-language String Catalogs (`Localizable.xcstrings` — 982 keys × 10 languages; `InfoPlist.xcstrings` — 4 keys × 10 languages): **English (`en`), Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), Hebrew (`he`), Arabic (`ar`), Japanese (`ja`), Vietnamese (`vi`), French (`fr`), German (`de`), and Spanish (`es`)**, plus System Default.
- Distinct, idiomatic Mainland Simplified Chinese (`zh-Hans`) separate from Traditional Chinese (`zh-Hant`), immediate restart-free switching, and Unicode BiDi/RTL isolation for coordinates, IP addresses, PINs, and URLs.

### 100% Local Privacy (Zero Telemetry & Zero Private Backends)

- Completely removed TelemetryDeck, self-hosted analytics endpoints, anonymous install-country pings, and remote diagnostics uploads.
- Diagnostics in Connection Health are 100% offline, status-only, and reviewable before copying or exporting locally via Files.

### Release Artifact (`v0.9.9-1`)

- IPA: `RoamControl-0.9.9-1.ipa` (unsigned arm64 Release IPA including `PlugIns/RoamControlTunnel.appex`)
- Build timestamp: `2026-11-30T05:32:13Z`
- SHA-256: `5be0df913eb61bd28c2d9f352480cf267b6173c2ea2aa05b247f5c8e985387d6`
- [GitHub release (`v0.9.9-1`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.9-1)

---

## Historical Upstream Binary Releases (`seanhowarthdev/Roam-Control`)

## 0.9.9 - Build 108

Released 24 November 2026.

### App Store release

- First official Apple App Store release.
- Public IPA distribution temporarily retired on 24 November 2026. Build 105 distribution resumed on 25 November 2026.
- Build 108 was distributed without requiring SideStore, LiveContainer or IPA signing.
- LocalDevVPN and device pairing remain required.

> [!IMPORTANT]
> **Distribution update - 25 November 2026**
>
> Roam Control was released on the App Store on 24 November 2026. Following a subsequent re-evaluation by Apple, App Store and TestFlight availability have been disabled.
>
> The previously released Roam Control 0.9.9 (Build 105) IPA is available again for independent sideloading through [GitHub Releases](https://github.com/seanhowarthdev/Roam-Control/releases/tag/v0.9.9). This is an existing release, not a new update.
>
> Apple has been contacted and clarification is pending.
>
> **Do not unnecessarily delete or uninstall your existing Roam Control installation.** Migration to the App Store remains suspended. Build 105 is available for independent sideloading.
>
> Existing users are encouraged to create a backup through **Settings > Backup & Restore**, where supported, and save it safely outside the app.
>
> Roam Control has not been discontinued. Further updates regarding availability will be published here.


## 0.9.9 - Build 105

Released 20 October 2026.

### Highlights

- **Ten interface languages:** English, Hebrew, Arabic, Simplified Chinese, Traditional Chinese, Japanese, Vietnamese, French, German and Spanish, plus System Default.
- **Improved maps and routes:** refined route handling, map interaction and coordinate compatibility.
- **Connection recovery:** improved detection and recovery of interrupted connections when the app is able to run; iOS background restrictions still apply.
- **Custom movement speeds:** configurable speeds for Walking, Cycling and Driving, with refined driving calculations, route estimates and walking-speed display.
- **Interface refinements:** clearer recovery presentation, a redesigned language picker and improved translated UI formatting.

### Languages and accessibility

- Added eight languages to English and Hebrew, with 831 localisable catalogue entries and six app-name/permission resources per new language.
- Added Arabic and Hebrew right-to-left layout handling, including isolation of technical text and pairing codes.
- Added immediate language switching without restarting the app, including correct distinction between Simplified and Traditional Chinese.
- Refined the language picker with English language titles, native-language subtitles and selection indicators.
- Improved plural formatting, translated notices, speed-label sizing and locale-sensitive display of values.
- Translations were tested automatically; feedback on language quality is welcome.

### Maps, movement and routing

- Improved coordinate compatibility and map controls.
- Refined route handling and clearer handling of route failures.
- Added custom movement-speed controls for Walking, Cycling and Driving.
- Refined driving targets and estimated times, and improved live walking-speed presentation.

### Connection and session recovery

- Improved automatic reconnection and recovery flows for interrupted connections and location sessions while iOS permits the app to execute.
- Refined recovery controls and guidance. These improvements do not guarantee automatic recovery when iOS suspends or terminates the app.
- Retained existing pairing, LocalDevVPN and real-location restoration workflows.

### Installation and migration

- Requires iOS 27 or newer, Developer Mode and LocalDevVPN for pairing connectivity. Originally distributed as an unsigned IPA for signing through SideStore or a compatible installation method.
- **Upgrading directly from 0.9.4 or earlier:** Back up favourites, history and supported preferences before moving to the newer `com.roamcontrol` app identifier. Data does not automatically transfer from the old app container; pairing records are not included in app backups and the device must be paired again.
- See [Installation](Documentation/Installation.md), [Migration FAQ](Documentation/Migration095.md) and [Current Release](Documentation/CurrentRelease.md).

### Original sideloaded distribution

- IPA: `RoamControl-0.9.9-Build105.ipa`
- SHA-256: `211f1057c70292da468226b39808d8777549c02923c14afc504d9e1d2daba86e`
- [GitHub release](https://github.com/seanhowarthdev/Roam-Control/releases/tag/v0.9.9)

## 0.9.7 - Build 96

Released 8 October 2026.

### Background and mobile-data reliability

- Improved native connection handling for LocalDevVPN.
- Corrected interface selection for device connections when a separate Personal VPN is also active.
- Improved reliability of location sessions during tested background and mobile-data scenarios.
- Verified fixed-location, Walking, Driving and Cycling behaviour, including LocalDevVPN reconnection.

This maintenance update does not introduce new features or change the pairing implementation.

## 0.9.6 - Build 92

Released 4 October 2026.

### File import compatibility

- Improved backup restore and backup import compatibility on some re-signed and paid-certificate installations.
- Improved GPX import compatibility in the same environments.
- Replaced the affected SwiftUI file-import paths with a copy-based document picker.
- This avoids cases where selecting a file could leave the Files picker open without returning the selected document to Roam Control.

### Build metadata

- Build date metadata is now generated automatically during every app build.
- New development or release builds no longer inherit an older manually stored build timestamp.

### Update compatibility

- The GitHub release title includes `Build 92` so the older Roam Control 0.9.4 updater can recognise 0.9.6 and show its update prompt.
- Roam Control 0.9.5 and later use semantic-version update detection.

All user-facing features introduced in 0.9.5 remain part of 0.9.6 and are documented below.

## 0.9.5 - Build 91

Released 3 October 2026.

> [!IMPORTANT]
> **Upgrading from Roam Control 0.9.4? Back up before installing 0.9.5.**
>
> Roam Control 0.9.5 uses a new app identifier, so your existing 0.9.4 app data will **not automatically carry across**.
>
> Before installing 0.9.5, open Roam Control 0.9.4 and create a backup from **Settings > Backup & Restore** if you want to preserve your favourites, history and supported settings.
>
> After installing 0.9.5, choose **Restore Backup** during the migration flow.
>
> Pairing information is not included in backups, so this iPhone will need to be paired again.
>
> **If you install 0.9.5 without creating a backup first, Roam Control cannot automatically recover those items from the old app.**


### A major new interface

- Roam Control has had a substantial visual redesign using the new glass-style interface throughout the app.
- The main map, search controls, location cards, connection/status controls, route planning, active movement sessions, mobile-data guidance, recovery screens, onboarding and pairing all received the new presentation.
- Settings has been reorganised into clearer grouped sections for Appearance, Units, Location Compatibility, Device, Privacy, Data, About, Updates, Feedback and Reset.
- Connection Health, Backup & Restore, Privacy Details and About Roam Control have all been substantially redesigned rather than simply restyled.
- Update notifications and the special 0.9.5 migration warning now use dedicated in-app glass panels instead of ordinary system alerts.
- About Roam Control now doubles as a much more comprehensive in-app guide to choosing locations, map controls, location sessions, routes, pairing, recovery and support.

### Walking, Driving and Cycling

- Route simulation is no longer walking-only. Roam Control now supports **Walking, Driving and Cycling** modes.
- Apple Maps routing uses the appropriate transport type for each mode.
- Route controls, status, progress, speed, remaining distance/time, pause/resume, Stop & Restore and route-back behaviour have been generalised across the new movement modes.
- Driving uses a new motion model with acceleration, cruising, deceleration, braking toward the destination, slower behaviour around manoeuvres and realistic pauses at selected route manoeuvres.
- Cycling uses route-aware automatic speed behaviour and slows for approaching manoeuvres.
- Manual and Freehand routes work with the selected movement mode, including bend detection so driving/cycling behaviour can react to manually created routes.
- Route-back actions adapt appropriately, including Walk Route Back, Drive Route Back and Ride Route Back.

### Joystick movement

- Added a completely new **Joystick** mode for free manual movement without creating a route.
- Open the joystick directly from the map and drag the control to move the simulated location in any direction.
- Movement speed responds progressively to joystick input rather than behaving as a simple on/off control.
- The joystick can begin from an already active simulated location or establish a new session.
- Manual joystick movement does not fill normal location history with every intermediate position.
- Joystick sessions participate in Stop & Restore and recovery handling.
- Speed is shown using the user's selected mph or km/h units.

### Smoother simulated movement and map following

- Route and joystick location writes now update around five times per second rather than the previous one-second route cadence.
- Map presentation interpolates those updates at roughly display-frame cadence, making the simulated marker visibly smoother.
- Added proper **follow simulated location** behaviour.
- Starting movement can automatically centre and follow the simulated position.
- Dragging the map temporarily breaks follow mode so the map can be explored manually.
- Pinch zooming can retain follow mode instead of immediately fighting the user's gesture.
- The location control can be used to resume following the simulated position.
- Existing zoom, heading and pitch are preserved where appropriate instead of constantly resetting the camera.
- Walking, driving, cycling and joystick sessions use sensible initial follow distances.
- Route framing and map padding have been reworked to leave better space around route endpoints and on-screen controls.

### GPX routes

- Added **GPX import**.
- GPX tracks and routes can be loaded directly into Roam Control and used with the selected movement mode.
- Imported coordinates are validated and cleaned before use.
- Multiple separate track segments are rejected rather than silently joining unrelated tracks.
- Added **GPX export** for prepared routes.
- Exported files use standard GPX 1.1 track data and can be saved/shared using the normal iOS document interface.
- Import/export failures now provide proper user-facing errors.

### Miles, kilometres and speed units

- Added a route-unit preference with **Miles** and **Kilometres**.
- The initial default follows the device's region.
- Imperial distance displays yards below 0.25 miles and miles above it.
- Metric distance displays metres below 1 km and kilometres above it.
- Speeds display in mph or km/h.
- Joystick speed respects this preference.
- Route-unit preference is included in Roam Control backups.

### The 0.9.5 migration

- Roam Control moves from the old `com.sean.roamcontrol` app identifier to **`com.roamcontrol`**.
- Because that identifier change prevents iOS from automatically carrying the old app container across, 0.9.5 has a dedicated migration flow.
- 0.9.4 users are warned to create a backup before moving to 0.9.5.
- The 0.9.5 first-run flow can restore an existing 0.9.4 backup or set up Roam Control as a new installation.
- Favourites, history and included app preferences can be restored.
- Pairing deliberately does not transfer in the backup, so the iPhone is paired again after migration.
- The migration flow makes the privacy/anonymous-statistics choice clear before pairing.
- The update prompt for this migration specifically offers Create Backup, Continue Without Backup and Not Now.

### Backup & Restore

- Backup & Restore has a substantially redesigned interface.
- It now makes the distinction between included and excluded information much clearer.
- Included data covers favourites, history and selected preferences.
- Pairing records, active/interrupted sessions and anonymous-statistics identity remain excluded.
- Backup restore validates the new route-unit preference as well as the existing stored preferences.
- Warnings around backups containing saved place names and coordinates are clearer.

### Pairing reliability and recovery

- Pairing now opens a new **Get Settings ready** sheet before starting the timed pairing session.
- It walks the user through opening Settings > Privacy & Security > Developer Mode and leaving that screen ready before the pairing timer begins.
- Failed pairing now provides a direct **Try Pairing Again** action.
- Pairing expiry handling is phase-aware instead of always returning a generic timeout message.
- Expiry while waiting for Settings, displaying the PIN, saving the pairing or preparing the session now gives appropriate recovery guidance.
- Pairing expiry is recorded explicitly as `pairingExpired`, improving diagnostics and telemetry.
- Pairing setup itself received the new UI treatment and clearer Replace Pairing File, Remove Pairing, Import Existing File and LocalDevVPN actions.

### LiveContainer

- LiveContainer installation is documented as a supported setup.
- The guide explains that **Fix Local Notifications** should be enabled for Roam Control before its first launch so pairing notifications return to the correct app instance.
- The documentation explains why LiveContainer pairing notifications may display sandbox/LiveContainer-style details while remaining functional.
- SideStore behaviour is unaffected.

### Session recovery

- Interrupted-session recovery has been generalised from walking routes to Walking, Driving and Cycling routes.
- Recovery remembers the route movement type and offers the correct Resume Walking, Resume Driving or Resume Cycling behaviour.
- Route recovery regenerates the remaining route from the last saved point.
- Joystick movement periodically saves its current reported position so a force-close still has a useful recovery point.
- Recovery wording and icons reflect the actual session type rather than assuming every route is a walk.

### Connection Health and diagnostics

- Connection Health has been extensively reorganised and redesigned.
- Pairing, LocalDevVPN and location-session state are presented more clearly.
- Added clearer restoration status and guidance explaining that other apps may briefly show a stale simulated location while iOS reacquires the real position.
- Current location and connection-check information have cleaner dedicated sections.
- The connection check remains non-destructive and does not start, change or stop a simulated location.
- Support and Share Diagnostics have clearer explanations.
- The diagnostics review explicitly shows what will and will not be shared before upload.
- Support codes and their retention information are presented more clearly.
- Personal VPN coexistence/conflict guidance has been moved into an explicit Other VPNs section.
- Pairing help and the LocalDevVPN App Store link are easier to reach.

### Privacy and anonymous statistics

- The Privacy Details screen has been comprehensively redesigned.
- Optional Anonymous Usage Statistics remain **off by default**.
- The app clearly lists the limited event information that can be shared and the categories that are never shared.
- Privacy wording now distinguishes normal anonymous usage statistics from the separate install-country counter.
- The privacy manifest has been updated accordingly.

### Anonymous install-country count

- Added a separate anonymous one-per-install country counter to understand Roam Control's geographic reach.
- This is independent of the optional Anonymous Usage Statistics toggle.
- The app sends a bodyless authenticated HTTPS request. It does not send an installation ID, coordinates, city, region, country, version, activity data or user content in that request body.
- The server derives only an approximate country from the connection IP.
- Raw IP addresses are not retained for this feature and the endpoint is excluded from Roam Control's normal web-server access log.
- Only aggregate country totals are stored.
- VPN/proxy users may be counted against their exit country.
- Failed reports retry on a later foreground activation.
- Once a report succeeds, that installation does not report again.
- Reset Roam Control preserves the successful-report flag, while reinstalling the app may count as another installation.

### Telemetry refinements

- Added separate anonymous session-start events for Driving and Cycling when Anonymous Usage Statistics are enabled.
- Known harmless sideload scheduler-registration noise is no longer promoted into anonymous failure/recovery telemetry.
- Recoverable telemetry deduplication is tracked independently by failure signature instead of only remembering the most recent recoverable failure.
- Scheduler/configuration status participates in that deduplication so genuinely different failures are not collapsed together.

### Release and update handling

- Fixed the update checker so current versions are compared primarily by semantic version and a public release no longer requires an internal build number.
- The internal build number is now optional release metadata instead of part of normal public version presentation.
- Release dismissal/identity now follows semantic version rather than the version/build pair.
- Restored the packaged build timestamp so About/diagnostics can report the precise build creation time.
- **For this release only**, the GitHub title includes `Build 91` so the older 0.9.4 updater can recognise 0.9.5 and show its update prompt.


## 0.9.4 - Build 74

Released 26 September 2026.

### Backup & Restore

- Added Backup & Restore in Settings.
- Backups include favourites, history, appearance, map style and location compatibility preferences.
- Pairing records, analytics consent and identity, active-session recovery state and diagnostics are deliberately excluded.
- Added migration preparation for Roam Control 0.9.5, including reminders to create a fresh backup before moving to the new app identifier.

### Walking routes and map controls

- Added freehand route drawing alongside point-by-point manual route creation.
- Added Points and Freehand route-drawing modes.
- Added one-finger freehand drawing with two-finger map pan, zoom and rotation.
- Added stroke-based Undo for freehand routes.
- Redesigned walking and route-planning controls into a more compact, responsive layout.
- Added collapsible location and Route Planning cards.
- Kept Pause, Resume and Stop & Restore readily accessible during active walking sessions.
- Added clearer Start and End route markers.
- Refined walking progress presentation and route-preview behaviour.
- Preserved normal map pin selection outside freehand drawing mode.

### Location compatibility

- Added automatic Mainland China coordinate correction for searched and selected locations.
- Added Off, Automatic and Force Correction location compatibility modes.
- Applied compatibility correction only to the final simulated device location so the map marker remains at the location the user selected.
- Kept manually entered coordinates unchanged by automatic correction.
- Improved location compatibility and correction handling around fixed and walking sessions.

### Sessions and restoration

- Refined Stop & Restore behaviour and messaging.
- Improved guidance while iOS reacquires the real device location after simulation ends.
- Improved active-session and recovery presentation without changing the underlying location-session workflow.

### Updates and VPN guidance

- Stable update checks now ignore GitHub draft and prerelease releases.
- Updated Connection Health guidance to reflect tested coexistence with compatible Personal VPNs.
- Clarified that VPN apps using the Device VPN connection can conflict with LocalDevVPN.
- Improved troubleshooting guidance for temporarily pausing another VPN while keeping LocalDevVPN enabled.

### Release and packaging

- Restored an immutable packaged build timestamp so SideStore re-signing does not change the displayed build date and time.
- Added release-package validation to reduce the risk of publishing a stale or incorrectly configured build.

## 0.9.3 - Build 63

### New

- Added manual route drawing for locations where Apple walking directions are unavailable.
- Added support for planning routes from an active simulated location.
- Added support for intermediate waypoints while keeping an existing selected destination fixed as the route endpoint.
- Added Manual Diagnostics in Connection Health, allowing users to submit a privacy-conscious troubleshooting snapshot and receive a short support code.
- Added automatic and manual release update checking.

### Pairing and recovery

- Added a pairing-expiry notification so users are alerted when the six-digit pairing flow has taken too long and needs to be restarted.
- Improved guidance when pairing expires or does not complete successfully.
- Added clearer recovery actions when pairing or reconnecting fails.
- Improved pairing status and failure information in Connection Health.

### Location, timezone and session behaviour

- Improved timezone handling during location simulation.
- Improved timezone restoration when simulation ends and the device returns to its real location.
- Improved Stop & Restore messaging so it is clearer when Roam Control has stopped simulation and iOS is reacquiring the real location.
- Replaced older user-facing “spoofing” terminology with clearer “location simulation” wording.
- Refined restoration and background-session status messaging.
- Clarified guidance for continuing an active location session over mobile data.

### Route planning and map behaviour

- Improved route planning while a simulated-location session is already active.
- Refined route preview, manual route drawing and map framing.
- Improved map recenter behaviour so it follows the relevant real or simulated location for the current session.
- Refined floating map-control placement across route-planning, route-preview and manual-drawing states.

### Known issue

- A region-specific location-selection issue can still cause searched or selected locations to appear several hundred metres away from the intended position in some configurations. Investigation is ongoing.

### Diagnostics and updates

- Expanded Connection Health with clearer pairing, session, scheduler and location-write information.
- Improved troubleshooting information for failed location writes and ended device sessions.
- Improved update notifications so dismissing one build does not prevent a newer release from being surfaced later.
- Refined the “New version available” experience and manual update checking.

### General

- Refined wording and recovery guidance across pairing, Connection Health, route planning and session restoration.

## [0.9.2] - 2026-09-16

Roam Control 0.9.2 is the latest source-available snapshot retained in this repository. Build 61 was initially published as a Preview for wider SideStore testing and was promoted to the main 0.9.2 release on 16 September 2026.

### Fixed

- Build 58: derive pairing and location continued-processing task prefixes only from the runtime bundle identifier; require the exact runtime-rooted permitted wildcard and stop before registration when it is missing. Remove cross-bundle fallback and development-team plist variants. Preserve Build 57 telemetry and the existing immediate-failure scheduling strategy.

- Build 55: validate each generated location continued-processing identifier against the app's runtime permitted-identifier list before registration; reject obsolete or cancelled location-task launch callbacks and submission completions.
- Build 55: expose only fixed location-task configuration and registration states in copied diagnostics. These checks narrow configuration and lifecycle failures but do not establish that iOS `schedulerRegistration` failures are fixed.

- Build 53: guard submission before scheduling and cancel obsolete completions; keep pairing busy during secure storage and guard its completion; report terminal failure once per attempt, including teardown after cancellation.

- Build 53: retain fixed scheduler rejection reasons in pairing/session telemetry and copied diagnostics; reject late pairing launch callbacks and clean up cancelled pre-worker requests.
- Build 53: bound the native stop-simulation response wait, propagate clear errors through cancellation, and distinguish stop acknowledgement from unverified real-location reacquisition. Rebuilt both native slices.
- Build 53: retain local session failure stage/disposition, correct premature real-location-restored wording, and add cautious other-VPN comparison guidance without detection or sensitive network telemetry.

- Separated recoverable scheduler/tunnel interruptions into Connection.RecoveryNeeded, reserving Failure.Observed for terminal operation failures. Added a fixed disposition field so corrected data can be filtered separately from historical observations. Included in Build 52; earlier IPAs are unchanged.

- Added one bounded automatic discovery retry after enabling LocalDevVPN before showing manual connection help; foreground wait and cancellation are bounded. Owner-device automatic recovery verified on Build 53; affected-user verification remains open.

- Prevented cancelled discovery and connection-check timers from failing a replacement attempt.
- Fixed a pairing-session lifetime race when cancelling near native completion.
- Ignored obsolete or cancelled background-task submission failures.
- Suppressed repeated identical failure notifications during worker teardown to avoid duplicate failure counts.

### Improved

- Added the consent-gated first-party self-hosted telemetry destination. Configured beta builds continue sending the same fixed event to TelemetryDeck in parallel; no location, pairing material, free-form error text or diagnostics are added.
- Updated the in-app and repository privacy disclosures for both telemetry destinations, HTTPS connection metadata, the self-hosted live database's daily 90-day retention, backup/access-log limitations and consent withdrawal behaviour.

- Connection Health now verifies TCP reachability of the matched pairing service, and explains that secure session verification happens during session startup.
- Added fixed failure-stage and operation categories to optional telemetry, including recoverable native startup failures and background-task submission failures.
- Added connection-help, manual retry and successful-after-retry events to show recoverable connection friction.
- Updated the anonymous-statistics disclosure and user guide. No locations, searches, pairing records, credentials, PINs, device names or raw error text are transmitted.
- Removed macOS metadata files from test IPA packaging after an installation signature-verification failure; metadata was a suspected contributor, not a confirmed root cause.

### Validation and remaining work

- Build 54 was a private diagnostic build focused only on location-task registration validation and copied diagnostics. It was not committed, its exact source was not retained in Git, and external validation was limited. Build 55 reconstructs and carries forward that narrow intent; Build 54 must not be cited as proof of a scheduler fix.
- A targeted Build 29 versus current audit found no material change to the generated location-task identifier pattern, permitted wildcard configuration, registration API call or immediate-run strategy. Later builds added recovery paths and asynchronous lifecycle guards. The missing location callback identity guard was a plausible stale-callback risk after a retry, but it does not explain `register(...) == false` by itself.
- Build 56 consent gating was verified on the final SideStore-installed release candidate against the live self-hosted backend. After sharing was explicitly disabled, a force-close and relaunch produced no new self-hosted event. After sharing was enabled, participation and activation events were accepted by the backend. This verifies the Build 56 self-hosted consent gate; separate TelemetryDeck request verification remains open.

- Build 56 source invariants and release checks passed on the owner's Mac. The final unsigned Release IPA passed ZIP and identity checks, was installed through SideStore, and passed owner-device fixed-location, Stop & Restore and self-hosted telemetry consent-gating validation.
- Owner-device Build 53 testing passed repeated pairing cancellation and subsequent pairing, Wi-Fi automatic recovery, 5G startup/guidance, and quick stop/restore on both networks. Recoverable scheduler classification matched the active session diagnostics.
- First pairing attempt timed out; suspected manual-step delay is unconfirmed. Immediate retry succeeded.
- The Build 52 restoration delay was not reproduced. Affected-user pairing/session reports and other-VPN interference remain open; no universal fix is claimed.
- Walking-session foreground/background continuity and Stop & Restore also passed owner-device smoke testing on Build 53.

## [0.9.1] - 2026-09-10

First beta polish release, corresponding to app version 0.9.1 Build 47.

### Improved

- Made location restoration clearer: confirmation, visible restoration progress and a clean return to the ready state.
- Improved interrupted-session recovery and removed unnecessary resume controls after a successful stop and restore.
- Kept active location sessions reliable in the background while allowing the Dynamic Island presentation to stay compact.
- Restored richer, faster place-search results, including useful address detail.
- Added drag-to-reorder for favourites while keeping history in chronological order.
- Made the selected map location reliably recenter when returning to it.

### Added

- Added **Copy Diagnostics** under Settings → Connection Health. The copied report deliberately excludes locations, searches, pairing records, PINs, device names and error text.
- Added Settings links for GitHub bug reports and feature requests, plus structured GitHub issue forms.
- Added a manual **Check for Updates** control in Settings that checks only the public GitHub release.
- Added privacy-preserving telemetry for handled pairing, preparation, restoration, start and LocalDevVPN failures.

## [0.9.0-beta.1] - 2026-09-04

First public beta, corresponding to app version 0.9.0 Build 29.

### Added

- Fixed reported locations selected by search, coordinates or map pin.
- Live MapKit search, favourites, history and renamed saved places.
- Walking-route preview, pace control, pause/resume, reverse and redirect.
- Native on-device pairing with secure Keychain storage.
- Guided LocalDevVPN flows for Wi-Fi and mobile data.
- Interrupted-session recovery and explicit real-location restoration.
- Light, dark and automatic appearance; map styles; Dynamic Type, VoiceOver and Reduce Motion support.
- Optional, off-by-default anonymous usage statistics with an in-app disclosure and Apple privacy manifest.

### Privacy and release hardening

- Removed per-launch analytics session identifiers.
- Preserved existing consent choices while defaulting new installations to sharing off.
- Prevented failed location updates from being counted as successful.
- Moved the release analytics destination and Apple development-team identifier out of tracked project settings.

[0.9.2]: https://github.com/seanhowarthdev/Roam-Control/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/seanhowarthdev/Roam-Control/compare/v0.9.0-beta.1...v0.9.1
[0.9.0-beta.1]: https://github.com/seanhowarthdev/Roam-Control/releases/tag/v0.9.0-beta.1
