# Roam Control 0.9.15-2 (Build 116)

> [!NOTE]
> This page documents the current source-available release **`0.9.15-2 (Build 116)`** built directly from `xinghaix/Roam-Control`.
> See [CHANGELOG.md](../CHANGELOG.md) and [Release History](ReleaseHistory.md) for full details and historical upstream records.

**Roam Control `0.9.15-2` (Build 116)** was built on **4 December 2026** (`2026-12-04T10:45:06Z`) as an optimized, unsigned arm64 Release IPA (`RoamControl-0.9.15-2.ipa`) containing `RoamControl.app`, the built-in `PlugIns/RoamControlTunnel.appex` Packet Tunnel extension, and the iOS 18+/26+ verified Apple-signed `Roam Cellular Toggle.shortcut`.

## Artifact & Checksum

- **Release tag:** `v0.9.15-2`
- **Version / Build:** `0.9.15-2` (`CFBundleShortVersionString` `0.9.15.2`, `Build 116`)
- **Package:** `RoamControl-0.9.15-2.ipa`
- **Build timestamp:** `2026-12-04T10:45:06Z`
- **SHA-256:** `d8e14c65c757cc03a9bf88c898f430ee69034eb0857363f1005d503ec745fcba`
- **Download:** [GitHub Releases (`v0.9.15-2`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.15-2)

## Highlights

- **Cellular Quick Toggle (VPN-First 5G Startup + Single-Swipe Control Center + Apple Shortcuts One-Tap + 3-Step Modal & Bottom-Card Pill):** connects the built-in local VPN first while 4G/5G is active and keeps that connected tunnel alive when Mobile Data switches off (avoiding iOS `nesessionmanager` offline cold-start timeouts), fires a ready haptic and banner notification (`com.roamcontrol.cellular.ready`), auto-dismisses once 4G/5G reconnects, provides a focused 3-step cellular modal (`Cellular Off → Start Session → Restore 5G`) with secondary actions tucked into a top-right `⋯` menu, adds a non-Wi-Fi cellular quick-toggle pill (`Turn Off` / `Turn On` / `Set Up`) directly inside `LocationSelectionCard`, and bundles an iOS 18+/26+ verified Apple-signed `Roam Cellular Toggle.shortcut` with opt-in **Auto-Restore Mobile Data When Ready** (for both simulation startup and VPN Tunnel verification), safe round-trip verification, Backup & Restore support, and `1,158` Localizable keys × 10 languages.

- **Active Effective Location Switcher & Persistent Active Beacon:** keeps a distinct green beacon at the currently effective simulated position while browsing or selecting other pins on the map, upgrades the floating location button (plus an inline **Current Location** action on `LocationSelectionCard`) to jump back and refocus onto the effective position at street/range zoom, and recovers comfortable follow zoom during route and joystick sessions.
- **Random Location Range (m) & One-Tap Re-roll:** adds an opt-in **Random Location Range** switch in Settings (off by default, radius `1`–`1000 m`, default `5 m`, presets `3 / 5 / 10 / 20 / 50 / 100 / 500 m`) that samples an area-uniform random coordinate inside the configured circle for each fixed-location start/update while preserving original POI names/addresses, favourites, history, and GCJ-02/WGS-84 alignment — complete with dashed map range circles, offset readouts, one-tap **Re-roll**, and Backup & Restore support (`1,085` Localizable keys × 10 languages).
- **Multi-Stop Road Routing, Speed Tiers, High-Speed Unlock & GPX Timing:** supports queuing up to 10 stops along Apple Maps routes with brief intermediate-stop pauses, tunes default cycling pace to `4.2 m/s` (`~15.1 km/h`) with one-tap speed preset chips across all modes, adds **Natural Speed Variation** and **Unlock High-Speed Range** (up to `350 m/s` with Rail & Jet presets), and exports/imports ISO-8601 `<time>` GPX track pacing.
- **HK/Macau CN-Provider Coordinate Accuracy, Real-Location Mapping & Inline Datum Controls:** corrects GCJ-02 offsets automatically in Hong Kong & Macau on Mainland China (`CN` / AutoNavi) devices while keeping international maps in WGS-84, eliminates double-offset on hardware GPS Joystick/camera centering, preserves `coordinateSource` across backups, and provides inline compatibility and manual-coordinate (`WGS-84` / `GCJ-02`) switching on `LocationSelectionCard`.
- **First-Time Pairing Keep-Alive, Keypad Guidance & iOS 26.0+ Compatibility:** pre-checks Location & Notification permissions before starting on-device pairing so the 3-minute background keep-alive works on fresh installs, adds iOS Settings numeric-keypad troubleshooting tips, and lowers the minimum deployment target to **iOS 26.0** (with `RPPairing` file import on iOS 26.x and on-device pairing on iOS 27+).

- **POI Name & Coordinate Retention Across Search & Map Icons:** resolves autocomplete suggestions natively via `MKLocalSearch.Request(completion:)` with visible-map region context, preserves company, park, hospital, school, and institution names plus detailed street subtitles (`PlaceSearchResolver`) instead of degrading to bare street numbers, and supports tapping POI/park/hospital icons directly on the map (`MapFeature`).
- **Surge & Third-Party Proxy VIF `utun` Fallback + Cellular-Only Guidance:** adds multi-candidate `IP_BOUND_IF` fallback onto Surge (`198.18.0.0/15`), sing-box (`172.18.x.x`), and Loon/Shadowrocket IPv4 `utun` interfaces when `10.0.0.0/8` exclusions or competing carrier tunnels exist, plus explicit cellular-only reconnect instructions for third-party VPNs.
- **Dual-Stack IPv6/IPv4 Pairing, 3-Minute Keep-Alive & Post-Passcode Banner:** binds on-device pairing on dual-stack `[::]:0` (working over 5G/5GA cellular, AWDL, and Wi-Fi), keeps pairing alive in the background for up to 3 minutes, delivers the grouped 6-digit pairing code banner (`123 456`) right after iOS dismisses its **Enter Passcode** (`CoreAuthUI`) screen, and clearly distinguishes your iPhone unlock passcode from the 6-digit pairing code.
- **Cryptographic Pairing Check & Full-Link Invalidation (`rc_verify_peer_pairing`):** **Run Connection Check** and **Save & Verify** now temporarily start the built-in VPN when needed, probe `10.7.0.1` reflection, and perform non-destructive `validate_pairing` verification against iOS without touching location simulation. Clearing pairing in iOS **Settings › Developer** immediately invalidates `pairingStatus`, purges the stale Keychain record, preserves green VPN tunnel reachability when the tunnel itself is healthy, and surfaces one-tap **Pair This iPhone** actions across all screens.
- **Built-in PacketTunnel VPN, Cellular Startup & Third-Party Proxy VPN Modes:** includes Roam Control's local-only `NEPacketTunnelProvider` (`10.7.0.1/32` reflection, cellular-off-first startup policy, and live Wi-Fi/Cellular/Offline guidance) plus selectable Surge, Loon, Shadowrocket, sing-box, and other compatible VPN modes with [ProxyPlugins](../ProxyPlugins/README.md).
- **Full 0.9.3–0.9.9 Parity:** Walking, Cycling, and Driving 5 Hz physics & custom speeds, analog Joystick movement, Points & Freehand route drawing with waypoints, GPX 1.1 import/export with copy-based Document Picker, Mainland China GCJ-02 coordinate correction, local JSON Backup & Restore, Miles/Kilometres formatting, 11-section Glass UI, pairing prep sheet & expiry notification, bounded active-session auto-reconnect, semantic update checker, and automated build timestamps.
- **10 Interface Languages:** English (`en`), Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), Hebrew (`he`), Arabic (`ar`), Japanese (`ja`), Vietnamese (`vi`), French (`fr`), German (`de`), and Spanish (`es`), plus System Default — with distinct Simplified vs. Traditional Chinese, instant switching without restart, and RTL/BiDi isolation.
- **100% Telemetry & Private-Backend Removal:** zero TelemetryDeck, zero self-hosted analytics endpoints, zero install-country requests, and 100% offline status-only diagnostics review/export.

## Release requirements

- Requires **iOS 26.0 or newer** (arm64 iPhone; on-device pairing requires iOS 27+, while iOS 26.x supports importing an `RPPairing` file).
- **Developer Mode** enabled for on-device pairing.
- SideStore, LiveContainer, or Xcode signing. For the built-in VPN, sign both `RoamControl.app` and `RoamControlTunnel.appex` with provisioning profiles granting the `packet-tunnel-provider` Network Extension entitlement; alternatively, select a compatible third-party proxy VPN (Surge, Loon, Shadowrocket, sing-box) in **Settings › VPN Tunnel**.
- Intended for development, quality assurance, and responsible personal testing on an iPhone you own and control.

## Support and safety

Read [Installation](Installation.md), [Privacy](Privacy.md), [VPN Compatibility](VPNCompatibility.md), [Build and Release Guide](BuildAndRelease.md), and [Responsible Use](ResponsibleUse.md). Report bugs through GitHub Issues and security concerns through a private security advisory.

Location simulation can affect other apps. Restore the real location before using navigation, emergency, safety, or location-sharing features.
