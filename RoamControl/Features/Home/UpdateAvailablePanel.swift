import SwiftUI

/// Dedicated glass overlay panel shown when a newer stable GitHub release of
/// Roam Control is detected, replacing ordinary system alerts (0.9.5).
struct UpdateAvailablePanel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL

    let release: PublishedRelease
    let currentVersion: String?
    let releaseNotes: String?
    let onViewRelease: (() -> Void)?
    let onDismissVersion: () -> Void
    let onNotNow: () -> Void

    init(
        release: PublishedRelease,
        currentVersion: String? = nil,
        releaseNotes: String? = nil,
        onViewRelease: (() -> Void)? = nil,
        onDismissVersion: @escaping () -> Void,
        onNotNow: @escaping () -> Void
    ) {
        self.release = release
        let trimmedCurrent = currentVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.currentVersion = (trimmedCurrent?.isEmpty == false) ? trimmedCurrent : nil
        let trimmedNotes = releaseNotes?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.releaseNotes = (trimmedNotes?.isEmpty == false) ? trimmedNotes : nil
        self.onViewRelease = onViewRelease
        self.onDismissVersion = onDismissVersion
        self.onNotNow = onNotNow
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    panelContent
                }
                .frame(maxHeight: 540)
            } else {
                panelContent
            }
        }
        .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 20 : 26)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: 520)
        .roamGlassCard(cornerRadius: RoamGlassTokens.modalCornerRadius)
    }

    private var panelContent: some View {
        VStack(spacing: 18) {
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 38, height: 5)
                .accessibilityHidden(true)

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
                        width: dynamicTypeSize.isAccessibilitySize ? 64 : 74,
                        height: dynamicTypeSize.isAccessibilitySize ? 64 : 74
                    )

                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Update Available")
                    .font(.title2.bold())

                Text(release.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                versionPill
            }

            notesPreviewCard

            VStack(spacing: 10) {
                Button {
                    openURL(release.releaseURL)
                    onViewRelease?()
                } label: {
                    Label("View Release", systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button(action: onDismissVersion) {
                    Label("Dismiss This Version", systemImage: "eye.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("Not Now", role: .cancel, action: onNotNow)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }

            Text("Update checks read only the public GitHub releases feed. Dismissing this version still notifies you when a newer stable release is published.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var versionPill: some View {
        let isolatedTarget = BiDiIsolation.isolateLTR(release.canonicalVersion)
        let labelText: String = {
            if let currentVersion {
                let canonicalCurrent = VersionComparison.canonicalVersion(from: currentVersion)
                return BiDiIsolation.isolateLTR("\(canonicalCurrent) → \(release.canonicalVersion)")
            }
            return AppLocalization.format("Version %@", isolatedTarget)
        }()

        return HStack(spacing: 6) {
            Image(systemName: "tag.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.blue)
                .accessibilityHidden(true)

            Text(labelText)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .roamGlassSubcard(cornerRadius: 999, tint: .blue)
        .accessibilityLabel(
            currentVersion != nil
                ? AppLocalization.format(
                    "Update from version %@ to %@",
                    BiDiIsolation.isolateLTR(currentVersion ?? ""),
                    isolatedTarget
                )
                : AppLocalization.format("Version %@", isolatedTarget)
        )
    }

    private var notesPreviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                releaseNotes != nil
                    ? AppLocalization.string("What's New")
                    : AppLocalization.string("Release Summary"),
                systemImage: "doc.plaintext"
            )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if let releaseNotes {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(releaseNotes)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxHeight: dynamicTypeSize.isAccessibilitySize ? 180 : 120)
            } else {
                Text("A newer stable release of Roam Control (\(BiDiIsolation.isolateLTR(release.canonicalVersion))) is available on GitHub. Open the release page to view full release notes and download options.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16)
    }
}

#Preview {
    ZStack {
        Color.black.opacity(0.45).ignoresSafeArea()
        VStack {
            Spacer()
            UpdateAvailablePanel(
                release: PublishedRelease(
                    version: "v0.9.9",
                    name: "Roam Control 0.9.9",
                    releaseURL: URL(string: "https://github.com/xinghaix/Roam-Control/releases/tag/v0.9.9")!
                ),
                currentVersion: "0.9.5",
                releaseNotes: "• Ten interface languages with instant switching\n• Custom Walking, Cycling, and Driving speeds\n• Improved Personal VPN coexistence and recovery",
                onDismissVersion: {},
                onNotNow: {}
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }
}
