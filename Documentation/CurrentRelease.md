# Roam Control 0.9.9-1 (Build 105)

> [!NOTE]
> This page documents the current source-available release **`0.9.9-1 (Build 105)`** built directly from `xinghaix/Roam-Control`.
> See [CHANGELOG.md](../CHANGELOG.md) and [Release History](ReleaseHistory.md) for full details and historical upstream records.

**Roam Control `0.9.9-1` (Build 105)** was built on **30 November 2026** (`2026-11-30T05:32:13Z`) as an optimized, unsigned arm64 Release IPA (`RoamControl-0.9.9-1.ipa`) containing both `RoamControl.app` and the built-in `PlugIns/RoamControlTunnel.appex` Packet Tunnel extension.

## Artifact & Checksum

- **Release tag:** `v0.9.9-1`
- **Version / Build:** `0.9.9` (`Build 105`) on both `RoamControl.app` and `RoamControlTunnel.appex`
- **Package:** `RoamControl-0.9.9-1.ipa`
- **Build timestamp:** `2026-11-30T05:32:13Z`
- **SHA-256:** `5be0df913eb61bd28c2d9f352480cf267b6173c2ea2aa05b247f5c8e985387d6`
- **Download:** [GitHub Releases (`v0.9.9-1`)](https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.9-1)

## Highlights

- **Built-in PacketTunnel VPN + Third-Party Proxy VPN Modes:** includes Roam Control's own local-only `NEPacketTunnelProvider` (`10.7.0.1/32` reflection, prioritized by default) plus selectable Surge, Loon, Shadowrocket, sing-box, and other compatible VPN modes with [ProxyPlugins](../ProxyPlugins/README.md).
- **Two-Stage Verification & Strict Stop Policy:** verifies VPN state plus interface-bound `rc_probe_peer_tcp` double-check probes against `10.7.0.1` both after saving a VPN mode in Settings and before starting every location session. Automatically closes the built-in VPN only when the session used the built-in VPN; never closes third-party VPNs.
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
