# Roam Control Release History

This page records the public evolution of Roam Control, starting with our source-available `xinghaix/Roam-Control` releases followed by historical upstream release records.

## 0.9.16 (Build 117)

Source-available release from `xinghaix/Roam-Control` (`v0.9.16`).

- Created: 4 December 2026 (`2026-12-04T11:12:05Z`)
- Package: `RoamControl-0.9.16.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex` + verified `Roam Cellular Toggle.shortcut`)
- Requires: iOS 26.0 or later (iOS 27.0+ for on-device pairing; iOS 26.x via `RPPairing` import)
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `d7e94c71b271122062445f75a06a9a1e6afb560d9703e510ea0f8eaeb39c77b7`
- Scope:
  - Extended the 3-step cellular-only one-tap Shortcut & single-swipe Control Center flow (`LocalDeviceSessionCoordinator` + `MobileDataGuidanceView`) to all third-party proxy VPN modes (Surge, Loon, Shadowrocket, sing-box, Other): keeps the external VPN connected while briefly turning Mobile Data off, immediately runs `_remotepairing._tcp.` + `10.7.0.1` handshake over the active VIF, and automatically restores 5G once simulation activates.
  - Generalized `ConnectionDiagnosticsCoordinator.isAwaitingCellularOffForCheck` so **Settings › VPN Tunnel** and **Connection Health** automatically re-verify Surge and other third-party VPNs the moment Mobile Data switches off (never restarting offline) and auto-restore 5G via Shortcut once verified.
  - Updated `MobileDataGuidanceView` overflow actions & provider-aware cellular copy across all 10 languages (`1,168` Localizable keys × 10 languages) and packaged as `0.9.16` (`Build 117`).
- Validation: `3,862/3,862` Swift 6 domain engine unit tests (`test-engines.swift` with `-warnings-as-errors`), all 8 Python verification scripts (including live `WorkflowKit` shortcut check and `--app-bundle`), clean iOS Device Release archive build, ZIP/metadata/plist/Mach-O `arm64`/signed-shortcut `AEA1` IPA verification.

## 0.9.15-2 (Build 116)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.15-2`).

- Created: 4 December 2026 (`2026-12-04T10:45:06Z`)
- Package: `RoamControl-0.9.15-2.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex` + verified `Roam Cellular Toggle.shortcut`)
- Requires: iOS 26.0 or later (iOS 27.0+ for on-device pairing; iOS 26.x via `RPPairing` import)
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `d8e14c65c757cc03a9bf88c898f430ee69034eb0857363f1005d503ec745fcba`
- Scope:
  - Fixed iOS `nesessionmanager` offline cold-start timeouts by connecting the built-in local VPN FIRST while 4G/5G is active (`BuiltInCellularStartupPolicy.connectTunnelBeforeCellularOff`) and reusing that already-connected `utun` without restarting when Mobile Data switches off across `LocalDeviceSessionCoordinator`, `BuiltInTunnelSettingsView`, and `ConnectionHealthView`, while also never calling `startVPNTunnel()` while `.background`.
  - Hardened `BuiltInTunnelManager` to cleanly stop and await teardown of any wedged `.connecting`/`.reasserting`/`.disconnecting` tunnel before starting, await teardown on timeout, re-issue `startVPNTunnel()` once if stuck `.disconnected`, and surface `NEVPNConnection.fetchLastDisconnectError` diagnostics in `BuiltInTunnelSettingsView`; added auto-restore after VPN Tunnel verification passes.
  - Redesigned `MobileDataGuidanceView` into a focused 3-step card (`Cellular Off → Start Session → Restore 5G`) with a top-right `⋯` overflow menu for secondary troubleshooting actions and added a non-Wi-Fi cellular quick-toggle pill (`Turn Off` / `Turn On` / `Set Up`) to `LocationSelectionCard` (`1,158` Localizable keys × 10 languages); packaged as `0.9.15-2` (`CFBundleShortVersionString` `0.9.15.2`, `Build 116`).
- Validation: `3,862/3,862` Swift 6 domain engine unit tests (`test-engines.swift` with `-warnings-as-errors`), all 8 Python verification scripts (including live `WorkflowKit` shortcut check and `--app-bundle`), clean iOS Device Release archive build, ZIP/metadata/plist/Mach-O `arm64`/signed-shortcut `AEA1` IPA verification.

## 0.9.15-1 (Build 115)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.15-1`).

- Created: 4 December 2026 (`2026-12-04T10:03:54Z`)
- Package: `RoamControl-0.9.15-1.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex` + updated `Roam Cellular Toggle.shortcut`)
- Requires: iOS 26.0 or later (iOS 27.0+ for on-device pairing; iOS 26.x via `RPPairing` import)
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `a259929f3d0e7bee8ee5bf52584005837d5a934d2ed05f20224947d427577848`
- Scope:
  - Fixed iOS 18+/26+ Apple Shortcuts `If` condition type coercion in the bundled `Roam Cellular Toggle.shortcut` (`scripts/build-cellular-shortcut.py`) by prepending a `Text` (`is.workflow.actions.gettext`) action coercing Shortcut Input to `WFStringContentItem` and encoding both conditionals in Apple's modern `WFConditions` (`WFContentPredicateTableTemplate`) with `WFCoercionVariableAggrandizement`, eliminating red `"is"` operator errors (*"Please choose a value for each of the parameters in this action"*).
  - Removed unneeded `NCWidget`/`WatchKit` workflow types, re-signed with `shortcuts sign --mode anyone`, added a live `WorkflowKit` regression assertion in `scripts/test-builtin-tunnel.py`, and packaged as `0.9.15-1` (`CFBundleShortVersionString` `0.9.15.1`, `Build 115`).
- Validation: `3,861/3,861` Swift 6 domain engine unit tests (`test-engines.swift` with `-warnings-as-errors`), all 8 Python verification scripts (including live `WorkflowKit` shortcut check and `--app-bundle`), clean iOS Device Release archive build, ZIP/metadata/plist/Mach-O `arm64`/signed-shortcut `AEA1` IPA verification.

## 0.9.15 (Build 114)

Source-available release from `xinghaix/Roam-Control` (`v0.9.15`).

- Created: 4 December 2026 (`2026-12-04T05:42:41Z`)
- Package: `RoamControl-0.9.15.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex` + bundled `Roam Cellular Toggle.shortcut`)
- Requires: iOS 26.0 or later (iOS 27.0+ for on-device pairing; iOS 26.x via `RPPairing` import)
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `26f75e43133d5187847f5fc2e2c481121d1edaefd87572c53492ad8ef67b0b1c`
- Scope:
  - Implemented zero-config single-swipe Control Center cellular acceleration (`LocalDeviceSessionCoordinator` + `MobileDataGuidanceView`): immediately starts the fresh built-in VPN when cellular drops even while Control Center is open (`.inactive`) or under a short-lived cellular startup background assertion, delivers a ready haptic and banner notification (`com.roamcontrol.cellular.ready`) when simulation activates, and auto-dismisses the restore prompt as soon as 4G/5G reconnects.
  - Implemented Apple Shortcuts one-tap cellular loop (`CellularShortcutAssistant` + `CellularShortcutSettingsView`): bundled an Apple-signed `Roam Cellular Toggle.shortcut` (`AEA1` via `scripts/build-cellular-shortcut.py`), added `shortcuts://x-callback-url/run-shortcut` invocation with `roamcontrol://cellular-shortcut` automatic return, one-tap offline import, opt-in auto-restore when ready, safe round-trip verification, 3-step manual guide, standalone Control Center control guide, and Backup & Restore persistence.
  - Surfaced one-tap cellular controls across `MobileDataGuidanceView`, `SettingsView`, `BuiltInTunnelSettingsView`, and `ConnectionHealthView`, added `1,140` Localizable keys × 10 languages, and packaged as `0.9.15` (`Build 114`).
- Validation: `3,861/3,861` Swift 6 domain engine unit tests (`test-engines.swift` with `-warnings-as-errors`), all 8 Python verification scripts (including `--app-bundle`), clean iOS Simulator & iOS Device Release archive builds, ZIP/metadata/plist/Mach-O `arm64`/signed-shortcut `AEA1` IPA verification.

## 0.9.14 (Build 113)

Source-available release from `xinghaix/Roam-Control` (`v0.9.14`).

- Created: 4 December 2026 (`2026-12-04T02:55:33Z`)
- Package: `RoamControl-0.9.14.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 26.0 or later (iOS 27.0+ for on-device pairing; iOS 26.x via `RPPairing` import)
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `d3b1ea720ee01b1716da98cb0c5c9a7696c1e9f39bb643fae98b97d4aedaabf9`
- Scope:
  - Added a persistent green active effective location beacon on the map during fixed-location simulation, upgraded the floating location button (plus a quick **Current Location** action on `LocationSelectionCard`) to jump back and refocus onto the currently effective position at street/range zoom, and restored comfortable follow zoom for moving routes and joystick sessions.
  - Added an opt-in **Random Location Range** setting (`LocationRandomizer`, off by default, configurable `1`–`1000 m`, default `5 m`, presets `3 / 5 / 10 / 20 / 50 / 100 / 500 m`) using area-uniform disk sampling while separating anchor vs. effective coordinates so POI names/addresses, favourites, history, and Mainland China GCJ-02/WGS-84 alignment remain intact.
  - Added dashed preview/active random range `MapCircle` overlays, active offset readouts with one-tap **Re-roll**, Backup & Restore serialization/validation, and `1,085` Localizable keys × 10 languages; packaged as `0.9.14` (`Build 113`).
- Validation: `3,826/3,826` Swift 6 domain engine unit tests (`test-engines.swift` with `-warnings-as-errors`), all 8 Python verification scripts (including `--app-bundle`), clean iOS Simulator & iOS Device Release archive builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.13 (Build 112)

Source-available release from `xinghaix/Roam-Control` (`v0.9.13`).

- Created: 1 December 2026 (`2026-12-01T10:53:34Z`)
- Package: `RoamControl-0.9.13.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 26.0 or later (iOS 27.0+ for on-device pairing; iOS 26.x via `RPPairing` import)
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `52c8677e3a66305f30cac7d9ddc90690379eefbdcb140e73e1471c48ba5ad621`
- Scope:
  - Fixed Mainland China (`CN` / AutoNavi) GCJ-02 offset in Hong Kong SAR & Macau SAR, added `CoordinateSource.realLocation` + `mapDisplayCoordinateForRealLocation` for hardware GPS Joystick/camera alignment, preserved `coordinateSource` in backups, and added inline compatibility & manual-coordinate datum (`WGS-84` / `GCJ-02`) controls on `LocationSelectionCard`.
  - Pre-requested Location & Notification permissions in `GetSettingsReadySheet` so the 3-minute `BackgroundLocationKeepAlive` protects first-time onboarding pairing, added iOS Settings numeric-keypad troubleshooting tips, and extended `RoamPairingFFI` primary `utun` matching to `10.7.x.x/32` point-to-point interfaces.
  - Tuned default cycling pace to `4.2 m/s`, added one-tap speed tier presets across all modes, added **Natural Speed Variation** and **Unlock High-Speed Range** (up to `350 m/s` with Rail & Jet tiers), added multi-stop road routing (up to 10 stops) with brief stop pauses, and added GPX 1.1 `<time>` timestamp export & recorded-pace import.
  - Lowered `IPHONEOS_DEPLOYMENT_TARGET` to `26.0` (`1,072` Localizable keys × 10 languages) and packaged as `0.9.13` (`Build 112`).
- Validation: `cargo test` (22/22), `709/709` Swift domain engine unit tests (`test-engines.swift`), all 8 Python verification scripts, clean iOS Simulator & iOS Device Release archive builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.12-2 (Build 111)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.12-2`).

- Created: 1 December 2026 (`2026-12-01T09:29:09Z`)
- Package: `RoamControl-0.9.12-2.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `3e93647dfaf96d734e0371af67571f7d94edfeeb55f16dc5d721e11e91ec3e6b`
- Scope:
  - Switched search suggestion selection in `MapViewModel` to native `MKLocalSearch.Request(completion:)` with visible-map `MKCoordinateRegion` context so companies, parks, hospitals, schools, and institutions retain their exact POI title, detailed street address, and building-level coordinates instead of degrading to bare street numbers or jumping cities.
  - Added `PlaceSearchResolver` to handle bare-address fallback, redundant sub-building `shortAddress` enrichment, composite direct-query title retention, and candidate ranking.
  - Enabled direct `MapFeature` POI/physical-feature icon selection on the map in `HomeView` (`MKMapItemRequest(feature:)` with `MKReverseGeocodingRequest` street-address fallback) alongside existing open-ground pin dropping.
  - Packaged as `0.9.12-2` (`CFBundleShortVersionString` `0.9.12.2`, `Build 111`).
- Validation: `682/682` Swift domain engine unit tests (`test-engines.swift`), all 8 Python verification scripts, clean iOS Simulator & iOS Device Release archive builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.12-1 (Build 110)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.12-1`).

- Created: 1 December 2026 (`2026-12-01T07:34:17Z`)
- Package: `RoamControl-0.9.12-1.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `888b7a3c4ff809bf6d45990de504cdcedddacbab220cbbc0787cd3559fcdb101`
- Scope:
  - Added multi-candidate `utun` & system-route fallback in `RoamPairingFFI` (`connect_peer_tcp`) prioritizing Surge (`198.18.0.0/15`), sing-box (`172.18.x.x`), and Loon/Shadowrocket IPv4 VIF interfaces when `10.0.0.0/8` route exclusions or competing carrier `utun` interfaces exist.
  - Added explicit cellular-only diagnostics and UI tips for third-party proxy VPNs explaining iOS `remotepairingd`'s `prohibit_cellular` behavior on cellular-delegated `utun` interfaces (`1,040` Localizable keys × 10 languages).
  - Packaged as `0.9.12-1` (`CFBundleShortVersionString` `0.9.12.1`, `Build 110`).
- Validation: `cargo test --locked` (22/22), all 8 Python verification scripts, clean iOS Simulator & iOS Device Release builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.12 (Build 109)

Source-available release from `xinghaix/Roam-Control` (`v0.9.12`).

- Created: 1 December 2026 (`2026-12-01T06:47:03Z`)
- Package: `RoamControl-0.9.12.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `5ff8847757258a620e44b9db2f2555e43f05e6af44bf3c630a01ae9be3e3b11a`
- Scope:
  - Added `configurationSchemaVersion = 2` in `BuiltInTunnelManager` so upgrading over an already-connected older `RoamControlTunnel` session automatically stops the old extension process, saves the updated profile, and launches the new `PacketTunnelProvider`.
  - Updated `PacketTunnelProvider` `tunnelRemoteAddress` to RFC 5737 `192.0.2.1` and filtered multicast/broadcast traffic out of packet reflection.
  - Added automatic cellular-off detection and instant re-verification in **VPN Tunnel** and **Connection Health** when testing Built-in VPN on 5G/cellular-only networks (`1,037` Localizable keys × 10 languages).
  - Advanced `CFBundleShortVersionString` to `0.9.12` (`Build 109`) so existing `0.9.11` installations and sideloading tools upgrade both app and extension cleanly (enabling `0.9.12-n` revision updates going forward).
- Validation: `cargo test --locked` (21/21), all 8 Python verification scripts, clean iOS Simulator & iOS Device Release builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.11-1 (Build 108)

Source-available revision release from `xinghaix/Roam-Control` (`v0.9.11-1`).

- Created: 1 December 2026 (`2026-12-01T06:09:55Z`)
- Package: `RoamControl-0.9.11-1.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `90a4187f6b0aa76259e2a3552ce966671a975c593b5f6069f226c20e1fa0b7dc`
- Scope:
  - Fixed `PacketTunnelProvider` `NEPacketTunnelNetworkSettings(tunnelRemoteAddress:)` using `"127.0.0.1"` instead of `"10.7.0.1"` (plus `mtu = 1500`) so iOS `nesessionmanager` no longer routes `remotepairingd` `SYN-ACK` packets to `10.7.0.1` over physical interfaces outside `utun`.
  - Fused Built-in VPN connection and two-stage verification into a single **Connect & Verify Built-in VPN** / **Reconnect & Verify Built-in VPN** card in **Settings › VPN Tunnel**, eliminated duplicate failure banners, added network-aware cellular diagnostics, and cleanly separated third-party VPN mode controls.
  - Added `RoamControlReleaseVersion` (`0.9.11-1`) and post-release numeric revision ordering (`0.9.x-n > 0.9.x`) in `ReleaseUpdateChecker` (`1,035` Localizable keys × 10 languages).
- Validation: `cargo test --locked` (21/21), all 8 Python verification scripts, clean iOS Simulator & iOS Device Release builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.11 (Build 107)

Source-available release from `xinghaix/Roam-Control` (`v0.9.11`).

- Created: 1 December 2026 (`2026-12-01T05:40:12Z`)
- Package: `RoamControl-0.9.11.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `5cab81f43273a7074635fc72e9e05cef162c7d158a206ef6941d399e0fbee135`
- Scope:
  - Dual-stack IPv6 + IPv4 pairing listener (`[::]:0`, `IPV6_V6ONLY = false`) and pre-PIN preflight probe loop in `RoamPairingFFI` so on-device pairing succeeds over 5G/5GA cellular, AWDL, and Wi-Fi alike.
  - 3-minute background pairing keep-alive (`BackgroundLocationKeepAlive` + clean `UIBackgroundTask` handover) preventing premature ~28s timeouts while navigating iOS Settings and entering the device passcode.
  - Post-passcode notification banner timing (`+750ms` + `+6.5s` reminder), `alertSetting` banner-disabled detection, XPC notification flush before ending background execution, and 10-language step-by-step guidance distinguishing iOS's **Enter Passcode** (lock-screen passcode) from the 6-digit pairing code (`1,028` Localizable keys × 10 languages).
- Validation: `cargo test --locked` (21/21), all 8 Python verification scripts, clean iOS Simulator & iOS Device Release builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.10 (Build 106)

Source-available release from `xinghaix/Roam-Control` (`v0.9.10`).

- Created: 1 December 2026 (`2026-12-01T05:06:18Z`)
- Package: `RoamControl-0.9.10.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `a57ab8a4e0d1ef47980cb37af1ac519c0785702a35b6db0c0c0334e706f4ba23`
- Scope:
  - Pairing code notification banner (`com.roamcontrol.pairing.code`) delivering the grouped 6-digit PIN directly over iOS Settings, foreground/multitasking presentation delegate, tap-to-open Device Setup routing, background pairing-complete notification, pre-session permission prompt, disabled-notification Settings shortcut, live Home pairing banner, and automatic notification cleanup.
  - Non-destructive cryptographic pairing verification (`rc_verify_peer_pairing`) in `RoamPairingFFI` + `ConnectionDiagnosticsCoordinator`, unified two-stage VPN activation in **Connection Health**, independent `lastTunnelProbeState` vs. pairing status reporting, automatic `AppModel` pairing invalidation and Keychain cleanup when iOS rejects a revoked pairing record, stale session-error reset upon re-pairing, and direct **Pair This iPhone** recovery actions across all settings, map, route, joystick, and session-recovery views.
  - Built-in VPN non-IP `serverAddress` routing fix, cellular-off-first startup ordering (`BuiltInCellularStartupPolicy`), and live network scenario guidance (`NetworkOperatingScenario`).
  - Expanded 10-language String Catalogs (`1,026` Localizable keys + `4` InfoPlist keys × 10 languages; `95.1%` `zh-Hans`/`zh-Hant` script distinction).
- Validation: `cargo test --locked` (20/20), all 8 Python verification scripts (`test-background-session.py`, `test-background-task-identifiers.py`, `test-builtin-tunnel.py`, `test-failure-stages.py`, `test-failure-telemetry.py`, `test-localization.py` including `--app-bundle`, `test-pairing-invalidation.py`, `test-release-invariants.py`), `scripts/test-engines.swift` (663/663), clean iOS Simulator & iOS Device Release builds, ZIP/metadata/plist/Mach-O `arm64` IPA verification.

## 0.9.9-1 (Build 105)

Source-available release from `xinghaix/Roam-Control` (`v0.9.9-1`).

- Created: 30 November 2026 (`2026-11-30T05:32:13Z`)
- Package: `RoamControl-0.9.9-1.ipa`
- Build: optimized unsigned Release (`arm64` iPhone app + `PlugIns/RoamControlTunnel.appex`)
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore / LiveContainer / Xcode signing
- SHA-256: `5be0df913eb61bd28c2d9f352480cf267b6173c2ea2aa05b247f5c8e985387d6`
- Scope:
  - Full source-available parity with 0.9.3–0.9.9 features (Walking/Cycling/Driving 5 Hz physics & custom speeds, Joystick, Points/Freehand route drawing & waypoints, GPX 1.1 import/export with copy-based Document Picker, Mainland China GCJ-02 compatibility, local JSON Backup & Restore, Miles/Kilometres formatting, 11-section Glass UI, pairing prep sheet & expiry notification, bounded active-session auto-reconnect, semantic update checker, automated UTC build timestamps).
  - Built-in local `PacketTunnelProvider` VPN (`RoamControlTunnel.appex`) prioritized by default, plus selectable third-party proxy VPN modes (Surge, Loon, Shadowrocket, sing-box, other compatible VPNs) with bundled `ProxyPlugins/`, two-stage VPN + `10.7.0.1` interface-bound `rc_probe_peer_tcp` double-check verification, and strict stop teardown policy (closes built-in VPN only when built-in was used; never closes third-party VPNs).
  - Complete 10-language String Catalogs (`en`, `zh-Hans`, `zh-Hant`, `he`, `ar`, `ja`, `vi`, `fr`, `de`, `es`; 982 Localizable keys + 4 InfoPlist keys per language) with idiomatic Simplified Chinese (`zh-Hans`), instant restart-free switching, and RTL/BiDi safety.
  - 100% telemetry and private-backend removal (zero TelemetryDeck, zero self-hosted analytics, zero install-country pings, 100% offline diagnostics).
- Validation: `cargo test --locked` (20/20), all 7 Python verification scripts (`test-background-session.py`, `test-background-task-identifiers.py`, `test-builtin-tunnel.py`, `test-failure-stages.py`, `test-failure-telemetry.py`, `test-localization.py` including `--app-bundle`, `test-release-invariants.py`), `scripts/test-engines.swift` (663/663 under Swift 6 `-warnings-as-errors`), clean iOS Simulator & iOS Device Release builds (0 Swift/Clang warnings/errors), ZIP/metadata/plist/Mach-O `arm64` IPA verification.

---

## Historical Upstream Binary Releases (`seanhowarthdev/Roam-Control`)

Public upstream app distribution briefly moved to the Apple App Store on 24 November 2026 before Build 105 IPA distribution resumed on 25 November 2026. Earlier upstream records are retained below for reference.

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

## 0.9.9 - Build 108

First official App Store release.

Released 24 November 2026.

- Approved by Apple on its first App Review submission.
- Originally distributed through the Apple App Store.
- No sideloading, IPA signing or periodic signing refreshes required.
- Removed from App Store availability on 25 November 2026 following re-evaluation. Migration is suspended.


## 0.9.9 - Build 105

Final public sideloaded release.

Released 20 October 2026.

- Added eight interface languages to English and Hebrew, bringing the total to ten plus System Default, with live switching, right-to-left layouts and Chinese script-aware language selection.
- Improved map controls, coordinate compatibility and route handling.
- Introduced custom Walking, Cycling and Driving speeds, with refined driving calculations, route estimates and live walking-speed display.
- Improved connection recovery flows, within iOS background-execution limitations.
- Refined language selection, recovery presentation and translated app messages.
- Continued support for existing fixed locations, routes, Joystick, backups, diagnostics and Stop & Restore.


## 0.9.7 - Build 96

Previous stable public release.

Released 8 October 2026.

- Improved background location-session connection reliability.
- Improved mobile-data operation with LocalDevVPN.
- Corrected native interface binding when LocalDevVPN and a Personal VPN operate simultaneously.
- No new user-facing features or pairing changes.

## 0.9.6 - Build 92

Previous stable public release.

Released 4 October 2026.

- Carries forward all user-facing changes introduced in 0.9.5.
- Improved backup restore and backup import compatibility in affected signing environments.
- Improved GPX import compatibility in affected signing environments.
- Reworked file importing around a copy-based document picker.
- Build timestamps are now generated automatically for each actual build.
- The GitHub release title retains `Build 92` so Roam Control 0.9.4 can recognise and offer the update.

## 0.9.5 - Build 91

Previous stable public release.

Released 3 October 2026.

- Major visual redesign across Roam Control.
- Added Driving and Cycling route modes.
- Added Joystick free movement.
- Added smoother simulated movement and improved map following.
- Added GPX route import and export.
- Added Miles/Kilometres route units and mph/km/h display.
- Added the dedicated 0.9.4 migration and backup/restore flow.
- Improved pairing readiness, expiry recovery and interrupted-session recovery.
- Redesigned Connection Health, Backup & Restore and Privacy Details.
- Added the anonymous country-level install count with updated privacy disclosure.
- Fixed future semantic-version update handling.

## 0.9.4 - Build 74

Historical stable release previously retained for migration.

Released 26 September 2026.

- Added Backup & Restore.
- Added freehand route drawing and redesigned walking-route controls.
- Added Mainland China coordinate compatibility.
- Improved walking, session recovery and Stop & Restore behaviour.
- Improved update checking and Personal VPN guidance.
- Added preparation for the one-time app migration planned for 0.9.5.
- Restored an immutable packaged build timestamp for SideStore installations.

## 0.9.3 - Build 63

Released 22 September 2026.

- Added manual route drawing and expanded walking-route planning.
- Added Manual Diagnostics with short support codes.
- Added automatic and manual update checking.
- Improved pairing-expiry handling, recovery and Connection Health.
- Improved timezone, restoration and active-session behaviour.

> [!NOTE]
> Releases from **0.9.3** onward are upstream binary-only releases. The detailed release records below (**0.9.2 Build 61** and earlier) correspond to the source-available snapshot retained in this repository.

## 0.9.2 (Build 61)

- Released: 14 September 2026
- Promoted from Preview to the main 0.9.2 release: 16 September 2026
- Package: `RoamControl-0.9.2-build61.ipa`
- Requires: iOS 27.0 or later
- Distribution: unsigned IPA for SideStore re-signing
- SHA-256: `a6dde76eb02a696347be9ccfc3bff34b4a86745c0de7964811363e88fce1890d`
- Change: pairing no longer depends on successful BGTaskScheduler registration or submission. The RPPairing listener starts directly, allowing pairing to continue on affected SideStore-resigned installations where the runtime bundle identifier does not match the permitted background-task identifier.
- Validation: on-device pairing, Settings transition, six-digit pairing completion, pairing-record storage, location start and Stop & Restore passed before publication. Build 61 was then published as a Preview for wider real-world testing before promotion to the main 0.9.2 release.

## 0.9.2 (Build 56 — Beta 5)

- Created: 13 September 2026, 21:08 BST
- Package: `RoamControl-0.9.2-build56.ipa`
- Build: optimized unsigned Release for iPhone
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore re-signing
- Build timestamp: `2026-09-13T20:07:39Z`
- SHA-256: `ede639ef010e8ba1b4763e112f1fb272d9a56fdbb2267c4d09a504c7fec7cc5a`
- Validation: ZIP integrity, bundle identity and metadata checks passed. The final candidate was installed through SideStore and passed owner-device fixed-location, Stop & Restore and self-hosted telemetry consent-gating checks.
- Scope: carries forward bounded location-task registration validation and lifecycle hardening, adds fixed configuration/registration diagnostics and consent-gated self-hosted telemetry. It does not establish that all iOS `schedulerRegistration` failures are fixed.
- Packaging note: an earlier Build 56 package with a stale embedded build timestamp was rejected during validation and is not the release artifact. The SHA-256 above identifies the final candidate.


## 0.9.2 (Build 54 — private diagnostic)

- Distribution: private diagnostic build only; not published as a public release.
- Scope: location continued-processing task registration validation and fixed copied-diagnostic fields only.
- History: the Build 54 source changes were not committed and are not present in the retained Git history. Build 55 reconstructs the narrowly scoped validation rather than treating Build 54 as a source baseline.
- Validation: external validation was limited. Build 54 does not establish that `schedulerRegistration` failures were fixed.

## 0.9.2 (Build 53)

- Created: 12 September 2026
- Package: `RoamControl-0.9.2-Beta3-build53.ipa`
- Build: optimized unsigned Release, stripped arm64 iPhone executable
- Requires: iOS 27.0 or later
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `5222a17a68fe88ad059bda8d91569ead39f65bc5f85c5132bddff0dbec3f187b`
- Change: stability and reliability update focused on pairing cancellation and scheduler handling, bounded LocalDevVPN recovery, clearer session diagnostics, more reliable Stop & Restore acknowledgement and privacy-preserving recovery/failure telemetry.

## 0.9.1 (Build 47)

- Created: 10 September 2026, 18:06 BST
- Package: `RoamControl-0.9.1-build47.ipa`
- Build: optimized unsigned Release, stripped arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 beta (`27A5252f`)
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `9d72c2e14a5b5b5c83f516ac4b7f1fdde14bbb5d806c0083f8ca7c2f3d44d9b1`
- Change: incorporates the first wave of public-beta feedback: clearer stop-and-restore progress, improved interrupted-session recovery, compact background task presentation, richer place search and reorderable favourites. Adds Copy Diagnostics, GitHub feedback forms, manual update checks and privacy-preserving telemetry for handled failures.

## 0.9.0 (Build 29)

- Created: 4 September 2026, 15:36 BST
- Package: `RoamControl-0.9.0-build29.ipa`
- Build: optimized Release, stripped arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 beta (`27A5252f`)
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `af48336dd735286783b6d7269776ca95f5f34b97b81f9ed6a1f8679768220f37`
- Change: hardens anonymous statistics for public beta. New installs now start with sharing off, saved choices are preserved, app foreground activity is counted without a per-launch session ID, participation is confirmed only after successful delivery, and failed location updates are not counted. The privacy disclosure now includes approximate event time and retention, the app contains an Apple privacy manifest, and the live TelemetryDeck destination is held outside the public project configuration.

## 0.9.0 (Build 28)

- Created: 4 September 2026, 14:48 BST
- Package: `RoamControl-0.9.0-build28.ipa`
- Build: optimized Release, stripped arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 beta (`27A5252f`)
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `21205149bf4b54df54de5387c97f78957c50fc6e0e6f0933b856a1778494d535`
- Change: adds clearly disclosed optional anonymous usage statistics. New users see the enabled switch before setup completes; existing installations remain disabled until explicitly enabled. The direct TelemetryDeck client sends only fixed activity events, app version/build and a hashed random installation identifier—never locations, searches, routes, saved places, pairing material, personal details or diagnostics.

## 0.9.0 (Build 27)

- Created: 4 September 2026, 13:25 BST
- Package: `RoamControl-0.9.0-build27.ipa`
- Build: optimized Release, arm64 iPhone
- Requires: iOS 27.0 or later
- Xcode: 27.0 beta (`27A5252f`)
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `44c7b69f280edaca58d77dd41b927bfca7003870cf85433d76ce5f7a94eada32`
- Change: permits both the Xcode bundle identifier and SideStore's team-suffixed bundle identifier for pairing and location background tasks. The build timestamp is now embedded so it remains accurate after SideStore re-signs the app.

## 0.9.0 (Build 26)

- Created: 4 September 2026, 13:18 BST
- Package: `RoamControl-0.9.0-build26.ipa`
- Build: optimized Release, arm64 iPhone
- Requires: iOS 27.0 or later
- Xcode: 27.0 beta (`27A5252f`)
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `925a8a5cb62e8729a668880d76b6f1ea9327a4536f9260980cadd00d82389f57`
- Change: background-task identifiers now follow the installed IPA's permitted identifiers, allowing pairing and location sessions after SideStore renames and re-signs the app.

## 0.9.0 (Build 25)

- Created: 4 September 2026, 13:01 BST
- Package: `RoamControl-0.9.0-build25.ipa`
- Build: optimized Release, arm64 iPhone
- Requires: iOS 27.0 or later
- Xcode: 27.0 beta (`27A5252f`)
- Distribution: unsigned IPA (for SideStore re-signing)
- SHA-256: `3ef4b5808ea462bf7058232f99d4da157594aebcde7c2217f200d618ef985042`

The IPA passed ZIP integrity and payload-layout checks. Complete the device regression checklist after installing it through SideStore because SideStore's signing identity differs from an Xcode-installed build.

Historical licensing terms for previously published source snapshots remain governed by the licence under which those snapshots were originally released.
