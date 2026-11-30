import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct LocalPrivacyView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                heroCard
                zeroTrackingCard
                staysOnDeviceCard
                userControlledExportsCard
                networkConnectionsCard
            }
            .padding(16)
        }
        .background(groupedBackground)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Cards

    private var heroCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.green, .teal],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? 62 : 74,
                        height: dynamicTypeSize.isAccessibilitySize ? 62 : 74
                    )

                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: dynamicTypeSize.isAccessibilitySize ? 28 : 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }

            Text("100% On-Device Privacy")
                .font(.title2.bold())
                .multilineTextAlignment(.center)

            Text("Roam Control runs completely on this iPhone with zero analytics, zero telemetry, zero tracking SDKs, and zero external data collection.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .roamGlassCard(cornerRadius: 24)
        .accessibilityElement(children: .combine)
    }

    private var zeroTrackingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Zero Analytics & Zero Tracking", systemImage: "eye.slash.fill")
                .font(.headline)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 10) {
                privacyRow(
                    symbol: "hand.raised.fill",
                    tint: .green,
                    title: "Zero analytics or usage counters",
                    subtitle: "Roam Control does not record feature usage, session counts, or behavioural metrics."
                )
                Divider()
                privacyRow(
                    symbol: "person.crop.circle.badge.xmark",
                    tint: .teal,
                    title: "Zero installation or tracking identifiers",
                    subtitle: "No anonymous IDs, advertising IDs, or cross-session device fingerprints are created."
                )
                Divider()
                privacyRow(
                    symbol: "server.rack",
                    tint: .indigo,
                    title: "Zero external tracking endpoints",
                    subtitle: "There are no third-party analytics SDKs, crash-upload services, or private reporting servers."
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var staysOnDeviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Stays Strictly on This iPhone", systemImage: "iphone.gen3")
                .font(.headline)
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 10) {
                privacyRow(
                    symbol: "mappin.slash",
                    tint: .blue,
                    title: "Locations & coordinates",
                    subtitle: "Selected places, dropped pins, active coordinates, and Mainland China compatibility conversions remain local."
                )
                Divider()
                privacyRow(
                    symbol: "magnifyingglass",
                    tint: .cyan,
                    title: "Searches, favourites & history",
                    subtitle: "Saved favourites, custom names, and recent location history are stored only on this iPhone."
                )
                Divider()
                privacyRow(
                    symbol: "point.topleft.down.to.point.bottomright.curvepath",
                    tint: .teal,
                    title: "Routes & GPX tracks",
                    subtitle: "Walking, Cycling, Driving, manual, freehand, and imported GPX routes stay strictly on-device."
                )
                Divider()
                privacyRow(
                    symbol: "key.fill",
                    tint: .green,
                    title: "Keychain pairing records",
                    subtitle: "Pairing keys and device identities are generated locally and locked inside this iPhone's Keychain."
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var userControlledExportsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Exports Only When You Choose", systemImage: "doc.text.magnifyingglass")
                .font(.headline)
                .foregroundStyle(.indigo)

            VStack(alignment: .leading, spacing: 10) {
                privacyRow(
                    symbol: "externaldrive.badge.checkmark",
                    tint: .indigo,
                    title: "Local JSON backups",
                    subtitle: "Created and saved to Files only when you tap Create Backup. Backups never contain Keychain pairing records or diagnostics."
                )
                Divider()
                privacyRow(
                    symbol: "stethoscope",
                    tint: .teal,
                    title: "Status-only diagnostics",
                    subtitle: "Copied or exported only from Connection Health when you request it. Never includes locations, coordinates, searches, keys, PINs, or raw error text."
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var networkConnectionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Network Activity", systemImage: "network")
                .font(.headline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                privacyRow(
                    symbol: "lock.shield",
                    tint: .blue,
                    title: "Built-in local VPN tunnel",
                    subtitle: AppLocalization.format(
                        "Routes only %@ locally on-device for iOS developer services. No internet traffic is proxied off your iPhone.",
                        BiDiIsolation.isolateLTR("10.7.0.1/32")
                    ),
                    subtitleAlreadyLocalized: true
                )
                Divider()
                privacyRow(
                    symbol: "map",
                    tint: .green,
                    title: "Apple Maps (MapKit)",
                    subtitle: "Map tiles, place search, and route previews use Apple Maps directly through standard iOS MapKit."
                )
                Divider()
                privacyRow(
                    symbol: "arrow.down.circle",
                    tint: .orange,
                    title: "Public GitHub release checks",
                    subtitle: AppLocalization.format(
                        "Update checks read only the public GitHub releases feed for %@. No locations, pairing records, identifiers, or diagnostics are ever sent.",
                        BiDiIsolation.isolateLTR("xinghaix/Roam-Control")
                    ),
                    subtitleAlreadyLocalized: true
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .roamGlassSubcard(cornerRadius: 16)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    // MARK: - Helpers

    private func privacyRow(
        symbol: String,
        tint: Color,
        title: String,
        subtitle: String,
        subtitleAlreadyLocalized: Bool = false
    ) -> some View {
        let localizedTitle = AppLocalization.string(title)
        let localizedSubtitle = subtitleAlreadyLocalized ? subtitle : AppLocalization.string(subtitle)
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
                Text(localizedSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@. %@", localizedTitle, localizedSubtitle))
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
        LocalPrivacyView()
    }
}
