> [!IMPORTANT]
> **Upstream distribution update - 25 November 2026**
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
> Roam Control has not been discontinued. Further updates regarding availability will be published on the upstream repository.

<p align="center">
  <img src="Documentation/Images/RoamControl-AppIcon-v2-source.png" width="128" height="128" alt="Roam Control app icon">
</p>

<h1 align="center">Roam Control</h1>

<p align="center">
  Choose, test and move an iPhone's reported location from one clean Apple Maps interface.
</p>

<p align="center">
  <strong>Source snapshot:</strong> 0.9.2 Build 61 · <strong>Upstream binary release:</strong> 0.9.9 Build 105 · <strong>Requires:</strong> iOS 27+
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-27%2B-blue" alt="iOS 27+">
  <img src="https://img.shields.io/badge/UI-SwiftUI-orange" alt="SwiftUI">
  <img src="https://img.shields.io/badge/Source-0.9.2%20Build%2061-lightgrey" alt="Source 0.9.2 Build 61">
  <img src="https://img.shields.io/badge/Upstream-0.9.9-lightgrey" alt="Upstream release 0.9.9">
  <img src="https://img.shields.io/badge/License-PolyForm%20NC%201.0.0-blue" alt="PolyForm Noncommercial 1.0.0">
</p>

Roam Control is a SwiftUI app for location-based development, quality assurance and responsible personal testing on an iPhone you own and control. This repository retains the source-available **0.9.2 Build 61** source snapshot (supporting fixed locations, walking routes, favourites, history, native on-device pairing and LocalDevVPN-compatible sessions) alongside synced upstream documentation and release notes through **0.9.9 Build 105**. Upstream moved to closed-source binary distribution starting from 0.9.3.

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
  <img src="Documentation/Images/README/privacy.png" width="240" alt="Privacy-first anonymous statistics choice">
  <img src="Documentation/Images/README/settings.png" width="240" alt="Roam Control settings">
</p>

<p align="center">
  <sub>Private by design · Settings</sub>
</p>

## Highlights

- Search places live with MapKit, enter coordinates or tap the map.
- Start a fixed reported location and update it without reconnecting.
- Preview an Apple Maps walking route before starting.
- Pause, resume, reverse or redirect an active walk.
- Save named favourites and revisit recent locations.
- Restore the real location explicitly when testing is finished.
- Recover safely after an interrupted fixed or walking session.
- Follow separate, guided LocalDevVPN flows for Wi-Fi and mobile data.
- Choose automatic, light or dark appearance and standard, satellite or hybrid maps.
- Use Dynamic Type, VoiceOver and Reduce Motion.

## Install Roam Control

Independent IPA distribution of **Roam Control 0.9.9 (Build 105)** has resumed on upstream GitHub Releases (App Store Build 108 and TestFlight availability remain suspended pending clarification from Apple). Download the unsigned IPA from the [0.9.9 release](https://github.com/seanhowarthdev/Roam-Control/releases/tag/v0.9.9) and sign it with SideStore or LiveContainer using your own Apple account, or build the retained **0.9.2 Build 61** source snapshot directly in Xcode.

> **Latest upstream binary release:** [0.9.9 Build 105](Documentation/CurrentRelease.md) (see [Changelog](CHANGELOG.md) and [Download History](Documentation/DownloadHistory.md)). Earlier releases remain available as historical records.

You will need:

- An iPhone running iOS 27 or newer.
- Developer Mode enabled.
- [LocalDevVPN](https://apps.apple.com/app/localdevvpn/id6755608044).
- SideStore, LiveContainer, or Xcode on a Mac (for building the retained 0.9.2 Build 61 source).

Read the complete [installation guide](Documentation/Installation.md) before installing. Free Apple accounts remain subject to Apple's app-count and seven-day refresh limits.

## First-time setup

1. Install and open Roam Control.
2. Complete the four-page introduction.
3. Tap **Pair This iPhone** on Device Setup.
4. Open **Settings → Privacy & Security → Developer Mode → Pair with Roam Control**.
5. Enter the six-digit code shown in Roam Control.
6. Install and connect LocalDevVPN.
7. Choose a location or walking route.

The pairing record is stored in the iPhone Keychain and is never uploaded.

## Privacy

Locations, coordinates, searches, favourites, history, walking routes and pairing records stay on the iPhone.

Anonymous usage statistics are optional and off by default. When enabled, a narrow first-party sender reports only a fixed set of activity events, app version/build, hashed random installation identifier and fixed failure/scheduler categories to the maintainer-operated service and, in configured beta builds, TelemetryDeck. It never sends locations, searches, routes, pairing data, device names, raw error messages or diagnostic reports. No third-party analytics SDK is embedded.

The public project contains the self-hosted ingestion URL but no ingestion token, TelemetryDeck identifiers or Apple signing team. A checkout therefore sends no statistics unless the builder deliberately supplies a private local configuration. Separately, upstream binary releases from 0.9.5 onward send one anonymous country install-count request per installation.

Read [Privacy](Documentation/Privacy.md) for the exact event and retention disclosure.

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

Roam Control generates or imports an RPPairing record for the same iPhone and stores it in the device-only Keychain. When a location starts, it discovers that iPhone's remote-pairing service through LocalDevVPN, verifies the device identity and opens the encrypted developer session used to set or clear a simulated location.

The native engine is a narrow Rust-to-Swift bridge around the MIT-licensed [`idevice`](https://github.com/jkcoxson/idevice) library, pinned to an exact revision.

## Documentation

- [Documentation index](Documentation/README.md)
- [Installation](Documentation/Installation.md)
- [Historical 0.9.5 Migration & SideStore FAQ](Documentation/Migration095.md)
- [User guide](Documentation/UserGuide.md)
- [Using a Personal VPN](Documentation/PersonalVPN.md)
- [VPN Compatibility](Documentation/VPNCompatibility.md)
- [Advanced: Self-hosted IKEv2 on Linux](Documentation/SelfHostedIKEv2.md)
- [Current release (0.9.9)](Documentation/CurrentRelease.md)
- [Changelog](CHANGELOG.md)
- [Release history](Documentation/ReleaseHistory.md)
- [Download history](Documentation/DownloadHistory.md)
- [Privacy](Documentation/Privacy.md)
- [Responsible use](Documentation/ResponsibleUse.md)
- [Build and release guide (0.9.2 source)](Documentation/BuildAndRelease.md)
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
