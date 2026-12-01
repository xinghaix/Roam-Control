import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Pre-pairing preparation sheet presented before starting the timed on-device
/// pairing session so Developer Mode is already open in Settings (0.9.5).
struct GetSettingsReadySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    let onStartPairing: () -> Void
    let onCancel: (() -> Void)?
    private let pairingCoordinator = OnDevicePairingCoordinator.shared

    init(
        onStartPairing: @escaping () -> Void,
        onCancel: (() -> Void)? = nil
    ) {
        self.onStartPairing = onStartPairing
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    heroHeader
                    settingsPathBanner
                    numberedStepsCard
                    if pairingCoordinator.isNotificationAuthorizationDenied {
                        notificationDeniedCard
                    }
                    if pairingCoordinator.isLocationKeepAliveDenied {
                        locationKeepAliveDeniedCard
                    }
                    keypadTroubleshootingCard
                    timingNoteCard
                    actionButtons
                }
                .padding(20)
            }
            .background(groupedBackground)
            .navigationTitle("Get Settings Ready")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                pairingCoordinator.prepareNotificationPermission()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                pairingCoordinator.handleAppDidBecomeActive()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        onCancel?()
                        dismiss()
                    }
                }
            }
        }
    }

    private var heroHeader: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.blue, .indigo],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? 64 : 76,
                        height: dynamicTypeSize.isAccessibilitySize ? 64 : 76
                    )

                Image(systemName: "gearshape.2.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            Text("Open Developer Mode First")
                .font(.title2.bold())
                .multilineTextAlignment(.center)

            Text("On-device pairing uses a short-lived six-digit code. Having the Developer Mode screen ready in Settings gives you plenty of time to finish pairing.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var settingsPathBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "gear")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                .accessibilityHidden(true)

            Text("Settings → Privacy & Security → Developer Mode")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 14, tint: .blue)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open Settings, then Privacy and Security, then Developer Mode.")
    }

    private var numberedStepsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Before You Start")
                .font(.headline)

            stepRow(
                number: 1,
                title: "Open the Settings app",
                detail: "Switch to the iOS Settings app on this iPhone."
            )

            stepRow(
                number: 2,
                title: "Go to Privacy & Security → Developer Mode",
                detail: "Confirm that Developer Mode is switched on and leave that screen open."
            )

            stepRow(
                number: 3,
                title: "Return to Roam Control",
                detail: "Leave Settings waiting on Developer Mode so you can switch back immediately."
            )

            stepRow(
                number: 4,
                title: "Tap Start Pairing Now",
                detail: "Switch back to Settings and tap Pair with Roam Control. If iOS asks for your iPhone passcode first, enter it — Roam Control will then pop up a notification banner with the six-digit pairing code."
            )
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassCard(cornerRadius: 22)
    }

    private var notificationDeniedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Notifications Are Turned Off", systemImage: "bell.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Allow notifications so Roam Control can show the six-digit pairing code banner directly over Settings without switching apps.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            #if canImport(UIKit)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Open Notification Settings", systemImage: "bell.badge")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #endif
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .orange)
    }

    private var locationKeepAliveDeniedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Background Keep-Alive Is Off", systemImage: "location.slash.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Allow Location access (While Using the App) so Roam Control stays active in the background for up to 3 minutes while you confirm the pairing code in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            #if canImport(UIKit)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Open App Settings", systemImage: "gear")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #endif
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 16, tint: .orange)
    }

    private var keypadTroubleshootingCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "keyboard")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.top, 2)
                .accessibilityHidden(true)

            Text("If iOS Settings shows six circles without a numeric keypad, disconnect external Bluetooth keyboards or controllers, switch to the built-in iOS keyboard, or import an RPPairing file in Device Setup.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 14, tint: .blue)
    }

    private var timingNoteCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "timer")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
                .accessibilityHidden(true)

            Text("The pairing session timer starts only after you tap Start Pairing Now. If a code expires, you can start a fresh attempt right away.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .roamGlassSubcard(cornerRadius: 14)
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                dismiss()
                onStartPairing()
            } label: {
                Label("Start Pairing Now", systemImage: "iphone.and.arrow.forward")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button("Cancel", role: .cancel) {
                onCancel?()
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
        }
    }

    private func stepRow(number: Int, title: String, detail: String) -> some View {
        let localizedTitle = AppLocalization.string(title)
        let localizedDetail = AppLocalization.string(detail)
        return HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(.blue, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(localizedTitle)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)

                Text(localizedDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("Step %lld. %@. %@", number, localizedTitle, localizedDetail))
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
    GetSettingsReadySheet(
        onStartPairing: {},
        onCancel: {}
    )
}
