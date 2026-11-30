import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct AboutRoamControlView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                appSummaryCard
                quickStartCard

                guideSectionCard(
                    title: "Choosing Locations & Coordinates",
                    symbol: "mappin.and.ellipse",
                    tint: .blue
                ) {
                    guideRow(
                        "Search Places & Coordinates",
                        symbol: "magnifyingglass",
                        tint: .blue,
                        text: "Search by place name or enter latitude and longitude directly. Selecting a result clears the search field ready for the next lookup."
                    )
                    Divider()
                    guideRow(
                        "Tap the Map",
                        symbol: "hand.tap",
                        tint: .cyan,
                        text: "Tap anywhere on the map to drop a precise pin. Use the close button on the selection card to clear the pin."
                    )
                    Divider()
                    guideRow(
                        "Favourites & History",
                        symbol: "heart.fill",
                        tint: .pink,
                        text: "Save frequently tested destinations to Favourites or revisit recent picks from History. Rename, reorder, or swipe to remove saved items."
                    )
                }

                guideSectionCard(
                    title: "Map Controls & Follow Mode",
                    symbol: "map.fill",
                    tint: .indigo
                ) {
                    guideRow(
                        "Current Location & Compass",
                        symbol: "location.fill",
                        tint: .blue,
                        text: "Jump back to your iPhone's real position and reset map rotation to north-up. Tap the compass whenever the map is rotated."
                    )
                    Divider()
                    guideRow(
                        "Follow Mode",
                        symbol: "location.north.line.fill",
                        tint: .indigo,
                        text: "While a route or joystick session is active, Follow Mode keeps the map smoothly centred on your simulated position. Dragging the map pauses Follow Mode until you tap Follow again."
                    )
                    Divider()
                    guideRow(
                        "Appearance, Style & Languages",
                        symbol: "paintbrush.fill",
                        tint: .purple,
                        text: "Switch between Auto, Light, and Dark themes, Standard, Satellite, and Hybrid maps, and ten interface languages with instant restart-free switching."
                    )
                }

                guideSectionCard(
                    title: "Routes: Walking, Cycling & Driving",
                    symbol: "point.topleft.down.to.point.bottomright.curvepath.fill",
                    tint: .teal
                ) {
                    guideRow(
                        "Three Movement Modes",
                        symbol: "figure.walk",
                        tint: .blue,
                        text: "Simulate Walking, Cycling, or Driving with customizable target speeds in mph or km/h. Cycling and Driving naturally accelerate, slow around turns, and pause briefly at sharp intersections."
                    )
                    Divider()
                    guideRow(
                        "Apple Maps, Manual, Freehand & GPX",
                        symbol: "scribble.variable",
                        tint: .teal,
                        text: "Preview Apple Maps routes, place custom waypoints step-by-step, sketch a freehand path with one finger while using two fingers to pan or zoom, or import and export standard GPX route files."
                    )
                    Divider()
                    guideRow(
                        "Live Playback & Return Trips",
                        symbol: "arrow.uturn.backward",
                        tint: .indigo,
                        text: "Pause or resume without losing your place, adjust speed on the fly, reverse a completed route to travel back, or confirm Stop & Restore when finished."
                    )
                }

                guideSectionCard(
                    title: "Joystick Free Movement",
                    symbol: "gamecontroller.fill",
                    tint: .orange
                ) {
                    guideRow(
                        "360° Real-Time Control",
                        symbol: "dot.scope",
                        tint: .orange,
                        text: "Move freely in any direction without pre-planning a route. Drag farther from the centre of the pad to move faster; release the thumb to hold your exact position."
                    )
                    Divider()
                    guideRow(
                        "Accessible Steering",
                        symbol: "accessibility",
                        tint: .blue,
                        text: "Includes dedicated VoiceOver directional nudge controls and respects Reduce Motion and Reduce Transparency preferences."
                    )
                }

                guideSectionCard(
                    title: "Mainland China Coordinate Compatibility",
                    symbol: "globe.asia.australia.fill",
                    tint: .cyan
                ) {
                    guideRow(
                        "Device-Only GCJ-02 Correction",
                        symbol: "scope",
                        tint: .cyan,
                        text: "In Mainland China (including Hainan; excluding Hong Kong, Macau, and Taiwan), Apple Maps displays GCJ-02 coordinates while iOS simulated GPS expects WGS-84. Correction adjusts only the coordinate sent to the device while keeping your map pin visually accurate."
                    )
                    Divider()
                    guideRow(
                        "Automatic, Off & Force Correction",
                        symbol: "slider.horizontal.3",
                        tint: .blue,
                        text: "Automatic mode converts map-selected locations inside Mainland China while leaving manually typed coordinates and GPX tracks untouched. Choose Off or Force Correction in Settings whenever needed."
                    )
                }

                guideSectionCard(
                    title: "Backup & Restore",
                    symbol: "externaldrive.badge.checkmark",
                    tint: .indigo
                ) {
                    guideRow(
                        "Portable Local JSON Backups",
                        symbol: "square.and.arrow.up",
                        tint: .indigo,
                        text: "Export favourites, location history, appearance, map style, route units, location compatibility, custom speeds, and app language to Files, and review a full summary before restoring."
                    )
                    Divider()
                    guideRow(
                        "Keychain Credentials Stay Protected",
                        symbol: "key.fill",
                        tint: .green,
                        text: "Pairing records, active sessions, and diagnostics are never included in backups. After moving to a new installation, pair your iPhone again separately."
                    )
                }

                guideSectionCard(
                    title: "Built-in VPN Tunnel & Personal VPNs",
                    symbol: "lock.shield.fill",
                    tint: .blue
                ) {
                    guideRow(
                        "Automatic Local Packet Tunnel",
                        symbol: "network",
                        tint: .blue,
                        text: AppLocalization.format(
                            "Roam Control includes its own built-in local VPN tunnel that starts automatically for location sessions and disconnects when real location is restored. Only %@ is reflected locally — no internet traffic leaves your iPhone.",
                            BiDiIsolation.isolateLTR("10.7.0.1/32")
                        ),
                        textAlreadyLocalized: true
                    )
                    Divider()
                    guideRow(
                        "Personal VPN Coexistence",
                        symbol: "shield.lefthalf.filled",
                        tint: .green,
                        text: "Tunnel reachability probes and device connections bind directly to the local tunnel interface, allowing compatible Personal VPNs (such as IKEv2) to remain connected at the same time."
                    )
                    Divider()
                    guideRow(
                        "Other Device VPNs & Proxy Plugins",
                        symbol: "arrow.triangle.branch",
                        tint: .orange,
                        text: AppLocalization.format(
                            "iOS allows only one active Device VPN at a time, so starting Roam Control's built-in VPN disconnects another Device VPN while active. Advanced proxy users can inspect the repository's %@ folder for Surge, Loon, Shadowrocket, and sing-box reference configurations.",
                            BiDiIsolation.isolateLTR("ProxyPlugins/")
                        ),
                        textAlreadyLocalized: true
                    )
                }

                guideSectionCard(
                    title: "On-Device Pairing & Recovery",
                    symbol: "iphone.and.arrow.forward",
                    tint: .green
                ) {
                    guideRow(
                        "Prepare Settings Before Pairing",
                        symbol: "gearshape.2.fill",
                        tint: .green,
                        text: "Open Settings › Privacy & Security › Developer Mode before starting on-device pairing so you have plenty of time to enter the six-digit code. You can also import an existing RPPairing file via Files."
                    )
                    Divider()
                    guideRow(
                        "Automatic Reconnect & Interrupted Recovery",
                        symbol: "arrow.trianglehead.2.clockwise.rotate.90",
                        tint: .blue,
                        text: "If an active session drops momentarily, Roam Control attempts bounded automatic recovery. If the app closes before a clean stop, the next launch offers to resume your fixed, route, or joystick session or reconnect briefly to restore your real location."
                    )
                    Divider()
                    guideRow(
                        "Mobile-Data Guidance",
                        symbol: "antenna.radiowaves.left.and.right",
                        tint: .orange,
                        text: "When connecting on mobile data, briefly toggle cellular data off if prompted. Roam Control advances automatically once the local tunnel responds and lets you know when mobile data can be turned back on."
                    )
                }

                guideSectionCard(
                    title: "100% Offline Privacy",
                    symbol: "checkmark.shield.fill",
                    tint: .green
                ) {
                    guideRow(
                        "Zero Analytics & Zero Tracking",
                        symbol: "hand.raised.fill",
                        tint: .green,
                        text: "Roam Control runs completely on your iPhone with zero analytics, zero tracking SDKs, zero advertising identifiers, and zero private reporting servers."
                    )
                    Divider()
                    guideRow(
                        "User-Controlled Diagnostics",
                        symbol: "doc.text.magnifyingglass",
                        tint: .teal,
                        text: "Inspect, copy, or export a status-only diagnostics snapshot from Connection Health only when you choose. Locations, coordinates, searches, pairing records, PINs, and raw error text are never included."
                    )
                }

                footerDisclaimer
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("About Roam Control")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Hero & Quick Start

    private var appSummaryCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.blue, .cyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? 64 : 78,
                        height: dynamicTypeSize.isAccessibilitySize ? 64 : 78
                    )

                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: dynamicTypeSize.isAccessibilitySize ? 32 : 40, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }

            VStack(spacing: 6) {
                Text("Roam Control")
                    .font(.title2.bold())

                Text("Choose, test, and move this iPhone's reported location from one private, on-device map.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 112), spacing: 8)],
                spacing: 8
            ) {
                capabilityChip("Fixed & Routes", symbol: "map.fill", tint: .blue)
                capabilityChip("Joystick", symbol: "gamecontroller.fill", tint: .orange)
                capabilityChip("GPX & Drawing", symbol: "scribble.variable", tint: .teal)
                capabilityChip("Built-in VPN", symbol: "lock.shield.fill", tint: .indigo)
                capabilityChip("100% Local", symbol: "checkmark.shield.fill", tint: .green)
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .roamGlassCard(cornerRadius: 24)
    }

    private var quickStartCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("How It Works", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 12) {
                stepRow(1, "Pair this iPhone once in Settings › Privacy & Security › Developer Mode.")
                stepRow(2, "Allow Roam Control's built-in local VPN when prompted.")
                stepRow(3, "Search a place, enter coordinates, drop a pin, draw a path, or import a GPX file.")
                stepRow(4, "Hold a fixed location, simulate Walking, Cycling, or Driving, or steer live with the Joystick.")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var footerDisclaimer: some View {
        Text("Roam Control is designed for location-based app development, accessibility testing, and personal verification on your own iPhone.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }

    // MARK: - Reusable Builders

    private func guideSectionCard<Content: View>(
        title: String,
        symbol: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let localizedTitle = AppLocalization.string(title)
        return VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(localizedTitle)
                    .font(.headline)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private func capabilityChip(_ title: String, symbol: String, tint: Color) -> some View {
        let localizedTitle = AppLocalization.string(title)
        return HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
            Text(localizedTitle)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .roamGlassSubcard(cornerRadius: 999, tint: tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localizedTitle)
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        let localizedText = AppLocalization.string(text)
        return HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(.blue, in: Circle())
                .accessibilityHidden(true)

            Text(localizedText)
                .font(.subheadline)
                .padding(.top, 2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("Step %lld. %@", number, localizedText))
    }

    private func guideRow(
        _ title: String,
        symbol: String,
        tint: Color,
        text: String,
        textAlreadyLocalized: Bool = false
    ) -> some View {
        let localizedTitle = AppLocalization.string(title)
        let localizedText = textAlreadyLocalized ? text : AppLocalization.string(text)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 22)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(localizedTitle)
                    .font(.subheadline.weight(.semibold))

                Text(localizedText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@. %@", localizedTitle, localizedText))
    }

    private var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color.clear
        #endif
    }
}

#Preview {
    NavigationStack {
        AboutRoamControlView()
    }
}
