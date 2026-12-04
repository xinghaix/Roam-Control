<p align="center">
  <img src="Documentation/Images/RoamControl-AppIcon-v2-source.png" width="128" height="128" alt="Roam Control app icon">
</p>

<h1 align="center">Roam Control</h1>

<p align="center">
  Choose, test and move an iPhone's reported location from one clean Apple Maps interface.
</p>

<p align="center">
  <strong>Current release:</strong> 0.9.15-2 (Build 116) · <strong>VPN:</strong> Built-in PacketTunnel &amp; Third-Party Proxy Modes · <strong>Languages:</strong> 10 · <strong>Requires:</strong> iOS 26+
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-26%2B-blue" alt="iOS 26+">
  <img src="https://img.shields.io/badge/UI-SwiftUI-orange" alt="SwiftUI">
  <img src="https://img.shields.io/badge/Release-0.9.15--2%20Build%20116-brightgreen" alt="Release 0.9.15-2 Build 116">
  <img src="https://img.shields.io/badge/Telemetry-Zero-success" alt="Zero Telemetry">
  <img src="https://img.shields.io/badge/License-PolyForm%20NC%201.0.0-blue" alt="PolyForm Noncommercial 1.0.0">
</p>

Roam Control (`xinghaix/Roam-Control`) is a source-available SwiftUI & Rust app for location-based development, quality assurance and responsible personal testing on an iPhone you own and control. **Release `0.9.15-2` (Build 116)** accelerates 4G/5G cellular-only startup with zero-config single-swipe Control Center completion (ready vibration/banner alerts and auto-dismiss upon cellular reconnect) plus an Apple Shortcuts one-tap loop with an iOS 18+/26+ verified Apple-signed `Roam Cellular Toggle.shortcut`, foreground-safe built-in VPN startup & wedged-state recovery, opt-in auto-restore, and safe round-trip verification — alongside active effective location switching, opt-in **Random Location Range** (`1`–`1000 m`), multi-stop Apple Maps routing, High-Speed & natural speed variation modes, GPX `<time>` pacing, Mainland China & HK/Macau GCJ-02 correction, **iOS 26.0+ compatibility**, Built-in & third-party proxy VPN modes, 10 interface languages, and **100% telemetry removal**.

## Screenshots

<p align="center">
  <img src="Documentation/Images/README/welcome.png" width="240" alt="Roam Control welcome screen">
  <img src="Documentation/Images/README/fixed-location.png" width="240" alt="Selecting a fixed location in London">
  <img src="Documentation/Images/README/walking-active.png" width="240" alt="Active simulated walking route">
</p>

<p align="center">
  <sub>Welcome · Fixed location · Walking route</sub>
</p>

<p align="center">
  <img src="Documentation/Images/README/privacy.png" width="240" alt="Privacy-first local-only design">
  <img src="Documentation/Images/README/settings.png" width="240" alt="Roam Control settings">
</p>

<p align="center">
  <sub>Private by design · Settings</sub>
</p>

## Highlights

- **Built-in PacketTunnel VPN + Third-party proxy modes**: default local-only built-in VPN (`10.7.0.1/32` on-device reflection) plus selectable Surge, Loon, Shadowrocket, sing-box, and other compatible VPN modes with bundled [ProxyPlugins](ProxyPlugins/README.md).
- **Two-stage VPN verification & strict stop policy**: double-checks VPN state and interface-bound `10.7.0.1` reachability before every session and in Settings; automatically closes the built-in VPN on stop and never disconnects third-party VPNs.
- **Walking, Cycling, and Driving routes (5 Hz physics)**: Apple Maps routing, custom speeds, acceleration/braking/manoeuvre behaviour, pause/resume, route reversal, and smart camera following.
- **Joystick, Manual Routes & GPX 1.1**: progressive analog joystick, Points & Freehand route drawing with waypoints/Undo, and copy-based Document Picker GPX 1.1 import/export.
- **Mainland China GCJ-02 compatibility**: Off, Automatic, and Force Correction modes keeping map pins aligned while sending corrected WGS-84 coordinates to the device.
- **Backup & Restore & Units**: local JSON backup/restore via Files and Miles/Kilometres distance and speed formatting.
- **10 interface languages**: English, Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), Hebrew, Arabic, Japanese, Vietnamese, French, German, and Spanish with instant restart-free switching and full RTL/BiDi safety.
- **100% local & zero telemetry**: no TelemetryDeck, no self-hosted analytics servers, no install-country pings, and offline-only reviewable diagnostics.
- **Accessibility & Glass UI**: 11-section Settings, liquid-glass cards, Dynamic Type, VoiceOver, and Reduce Motion support.

## Install Roam Control (`0.9.15-2` · Build 116)

Download the unsigned Release IPA from [GitHub Releases (`v0.9.15-2`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.15-2) and sign it with SideStore, LiveContainer, or build directly from source in Xcode:

- **Artifact:** `RoamControl-0.9.15-2.ipa`
- **Version / Build:** `0.9.15-2` (`CFBundleShortVersionString` `0.9.15.2`, `Build 116`, release tag `v0.9.15-2`)
- **SHA-256:** `1397c9acfae10b23d585a1efd3ef4cdd5f3153d13449bb1ef8e4b2a9b575546e`

> **Current release details:** [0.9.15-2 (Build 116)](Documentation/CurrentRelease.md) (see [Changelog](CHANGELOG.md), [Release History](Documentation/ReleaseHistory.md), and [Download History](Documentation/DownloadHistory.md)).

You will need:

- An iPhone running iOS 26.0 or newer (iOS 27+ for on-device pairing; iOS 26.x via `RPPairing` file import).
- Developer Mode enabled.
- Signing provisioning profiles with the Network Extension (`packet-tunnel-provider`) entitlement if using the built-in VPN, OR a compatible third-party proxy VPN (Surge, Loon, Shadowrocket, sing-box) configured with `10.7.0.1` reflection (see [ProxyPlugins](ProxyPlugins/README.md)).
- SideStore, LiveContainer, or Xcode on a Mac to build from source.

Read the complete [installation guide](Documentation/Installation.md) before installing. Free Apple accounts remain subject to Apple's app-count and seven-day refresh limits.

## First-time setup

1. Install and open Roam Control.
2. Complete the introduction.
3. Tap **Pair This iPhone** on Device Setup (use the **Get Settings ready** preparation sheet).
4. Open **Settings → Privacy & Security → Developer Mode → Pair with Roam Control**.
5. Enter the six-digit code shown in Roam Control.
6. In **Settings → VPN Tunnel**, keep **Built-in VPN (Priority Default)** or select a compatible third-party proxy VPN and tap **Save & Verify** to run the two-stage `10.7.0.1` verification check.
7. Choose a location, route, GPX track, or Joystick session.

The pairing record is stored in the iPhone Keychain and is never uploaded.

## Privacy

Roam Control runs **100% locally on this iPhone** with **zero analytics, zero tracking, zero telemetry SDKs, and zero private backends**. Locations, coordinates, searches, favourites, history, routes, backups, and Keychain pairing records stay strictly on your device.

The only optional outbound network request is checking public GitHub Releases (`api.github.com/repos/xinghaix/Roam-Control/releases`) for newer versions, which sends no location, pairing, identifier, or diagnostic data. Read [Privacy](Documentation/Privacy.md) for details.

## Responsible use

Roam Control is intended for development and testing on a device you own and control. Location simulation can affect every app using the iPhone's reported position. Restore the real location before using navigation, emergency, safety, transport or location-sharing features.

Do not use Roam Control to mislead another person, falsify evidence, access something you are not entitled to use, evade safeguards or breach a third-party service's rules. See [Responsible Use](Documentation/ResponsibleUse.md).

## Build from source

1. Clone the repository and open `RoamControl.xcodeproj` in Xcode 27 or newer.
2. Select the Roam Control target.
3. Choose your own Apple development team under **Signing & Capabilities**.
4. Select a connected iPhone and press **Run**.

The iPhone simulator is useful for interface work but cannot complete the physical pairing handshake or start a location session.

Normal builds use the included `Frameworks/RoamPairingFFI.xcframework`. The framework contains arm64 iPhone and Apple Silicon simulator slices. Rebuild it only after changing `Native/RoamPairingFFI`; instructions are in the [build and release guide](Documentation/BuildAndRelease.md).

## How it works

Roam Control generates or imports an RPPairing record for the same iPhone and stores it in the device-only Keychain. When a location starts, it activates its built-in local PacketTunnel VPN (or verifies a user-selected third-party proxy VPN reflecting `10.7.0.1`), confirms `10.7.0.1` reachability via two-stage interface-bound TCP probes, verifies the device identity, and opens the encrypted developer session used to set or clear a simulated location.

The native engine is a narrow Rust-to-Swift bridge around the MIT-licensed [`idevice`](https://github.com/jkcoxson/idevice) library, pinned to an exact revision.

## Documentation

- [Documentation index](Documentation/README.md)
- [ProxyPlugins (Surge / Loon / sing-box)](ProxyPlugins/README.md)
- [Installation](Documentation/Installation.md)
- [Historical 0.9.5 Migration & SideStore FAQ](Documentation/Migration095.md)
- [User guide](Documentation/UserGuide.md)
- [Using a Personal VPN](Documentation/PersonalVPN.md)
- [VPN Compatibility](Documentation/VPNCompatibility.md)
- [Advanced: Self-hosted IKEv2 on Linux](Documentation/SelfHostedIKEv2.md)
- [Current release (0.9.14)](Documentation/CurrentRelease.md)
- [Changelog](CHANGELOG.md)
- [Release history](Documentation/ReleaseHistory.md)
- [Download history](Documentation/DownloadHistory.md)
- [Privacy](Documentation/Privacy.md)
- [Responsible use](Documentation/ResponsibleUse.md)
- [Build and release guide](Documentation/BuildAndRelease.md)
- [Regression checklist](Documentation/RegressionChecklist.md)
- [Build 61 notes](Documentation/Build61.md)
- [Security policy](SECURITY.md)
- [Third-party notices](Documentation/Licensing/THIRD_PARTY_NOTICES.md)

## Community

For casual help, beta discussion and feature ideas, join the [Roam Control Discord](https://discord.gg/fJrNvQ2Vdh).

For bugs and reproducible issues, please use GitHub Issues. For security-sensitive reports, use GitHub Security Advisories.

## Contributing

Bug reports, feature requests, testing results and technical findings are welcome through GitHub Issues. Roam Control is currently maintainer-developed and is not accepting pull requests or unsolicited code contributions. See [CONTRIBUTING.md](CONTRIBUTING.md) for details, and never upload pairing records, signing material, credentials or private location information.

## Licence

Roam Control's current source is available under the [Roam Control Source-Available License](LICENSE). It may be viewed, privately built and privately modified for personal, non-commercial use under those terms. Redistribution, unofficial releases and commercial use are not permitted without prior written permission from the project owner.

Roam Control 0.9.0 Beta 1 was released under the MIT Licence and remains available under those terms. The licence change applies to development after Beta 1 and does not revoke rights already granted for that release.

See [Licensing](Documentation/Licensing/LICENSING.md) for details. Bundled dependencies retain their own licences; see [Third-party notices](Documentation/Licensing/THIRD_PARTY_NOTICES.md). Upstream binary releases from 0.9.3 onward are distributed under upstream's proprietary software licence, which does not revoke rights validly granted under the historical licences for previously published source snapshots.
