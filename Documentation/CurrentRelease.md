# Roam Control 0.9.12 (Build 109)

> [!NOTE]
> This page documents the current source-available release **`0.9.12 (Build 109)`** built directly from `xinghaix/Roam-Control`.
> See [CHANGELOG.md](../CHANGELOG.md) and [Release History](ReleaseHistory.md) for full details and historical upstream records.

**Roam Control `0.9.12` (Build 109)** was built on **1 December 2026** (`2026-12-01T06:47:03Z`) as an optimized, unsigned arm64 Release IPA (`RoamControl-0.9.12.ipa`) containing both `RoamControl.app` and the built-in `PlugIns/RoamControlTunnel.appex` Packet Tunnel extension.

## Artifact & Checksum

- **Release tag:** `v0.9.12`
- **Version / Build:** `0.9.12` (`Build 109`) on both `RoamControl.app` and `RoamControlTunnel.appex`
- **Package:** `RoamControl-0.9.12.ipa`
- **Build timestamp:** `2026-12-01T06:47:03Z`
- **SHA-256:** `5ff8847757258a620e44b9db2f2555e43f05e6af44bf3c630a01ae9be3e3b11a`
- **Download:** [GitHub Releases (`v0.9.12`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.12)

## Highlights

- **Automatic Tunnel Profile Migration, `10.7.0.1` Return-Route Fix & Cellular-Off Auto-Retry:** bumps `configurationSchemaVersion = 2` so upgrading automatically restarts any old `RoamControlTunnel` process, uses RFC 5737 `tunnelRemoteAddress = "192.0.2.1"` so neither `10.7.0.1/32` nor `127.0.0.1` is bypassed, fuses Built-in VPN into **Connect & Verify Built-in VPN** (with automatic re-verification as soon as cellular data switches off on 5G-only networks), and cleanly separates third-party proxy VPN controls.
- **Dual-Stack IPv6/IPv4 Pairing, 3-Minute Keep-Alive & Post-Passcode Banner:** binds on-device pairing on dual-stack `[::]:0` (working over 5G/5GA cellular, AWDL, and Wi-Fi), keeps pairing alive in the background for up to 3 minutes, delivers the grouped 6-digit pairing code banner (`123 456`) right after iOS dismisses its **Enter Passcode** (`CoreAuthUI`) screen, and clearly distinguishes your iPhone unlock passcode from the 6-digit pairing code.
- **Cryptographic Pairing Check & Full-Link Invalidation (`rc_verify_peer_pairing`):** **Run Connection Check** and **Save & Verify** now temporarily start the built-in VPN when needed, probe `10.7.0.1` reflection, and perform non-destructive `validate_pairing` verification against iOS without touching location simulation. Clearing pairing in iOS **Settings › Developer** immediately invalidates `pairingStatus`, purges the stale Keychain record, preserves green VPN tunnel reachability when the tunnel itself is healthy, and surfaces one-tap **Pair This iPhone** actions across all screens.
- **Built-in PacketTunnel VPN, Cellular Startup & Third-Party Proxy VPN Modes:** includes Roam Control's local-only `NEPacketTunnelProvider` (`10.7.0.1/32` reflection, cellular-off-first startup policy, and live Wi-Fi/Cellular/Offline guidance) plus selectable Surge, Loon, Shadowrocket, sing-box, and other compatible VPN modes with [ProxyPlugins](../ProxyPlugins/README.md).
- **Full 0.9.3–0.9.9 Parity:** Walking, Cycling, and Driving 5 Hz physics & custom speeds, analog Joystick movement, Points & Freehand route drawing with waypoints, GPX 1.1 import/export with copy-based Document Picker, Mainland China GCJ-02 coordinate correction, local JSON Backup & Restore, Miles/Kilometres formatting, 11-section Glass UI, pairing prep sheet & expiry notification, bounded active-session auto-reconnect, semantic update checker, and automated build timestamps.
- **10 Interface Languages:** English (`en`), Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), Hebrew (`he`), Arabic (`ar`), Japanese (`ja`), Vietnamese (`vi`), French (`fr`), German (`de`), and Spanish (`es`), plus System Default — with distinct Simplified vs. Traditional Chinese, instant switching without restart, and RTL/BiDi isolation.
- **100% Telemetry & Private-Backend Removal:** zero TelemetryDeck, zero self-hosted analytics endpoints, zero install-country requests, and 100% offline status-only diagnostics review/export.

## Release requirements

- Requires **iOS 27 or newer** (arm64 iPhone).
- **Developer Mode** enabled for on-device pairing.
- SideStore, LiveContainer, or Xcode signing. For the built-in VPN, sign both `RoamControl.app` and `RoamControlTunnel.appex` with provisioning profiles granting the `packet-tunnel-provider` Network Extension entitlement; alternatively, select a compatible third-party proxy VPN (Surge, Loon, Shadowrocket, sing-box) in **Settings › VPN Tunnel**.
- Intended for development, quality assurance, and responsible personal testing on an iPhone you own and control.

## Support and safety

Read [Installation](Installation.md), [Privacy](Privacy.md), [VPN Compatibility](VPNCompatibility.md), [Build and Release Guide](BuildAndRelease.md), and [Responsible Use](ResponsibleUse.md). Report bugs through GitHub Issues and security concerns through a private security advisory.

Location simulation can affect other apps. Restore the real location before using navigation, emergency, safety, or location-sharing features.
