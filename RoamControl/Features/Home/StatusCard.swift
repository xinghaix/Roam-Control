import SwiftUI

struct StatusCard: View {
    let state: ConnectionState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .foregroundStyle(tint)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding()
        .roamGlassSubcard(cornerRadius: 16, tint: tint)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch state {
        case .notConfigured: AppLocalization.string("Not configured")
        case .ready: AppLocalization.string("Ready")
        case .connecting: AppLocalization.string("Connecting")
        case .active: AppLocalization.string("Location session active")
        case .failed: AppLocalization.string("Connection error")
        }
    }

    private var detail: String {
        switch state {
        case .notConfigured: AppLocalization.string("Pairing support has not been added yet.")
        case .ready: AppLocalization.string("The paired device is available.")
        case .connecting: AppLocalization.string("Roam Control is preparing the secure device session.")
        case .active: AppLocalization.string("Roam Control is controlling the session.")
        case .failed(let message): TunnelMessageLocalizer.localize(message)
        }
    }

    private var iconName: String {
        switch state {
        case .notConfigured: "circle.dashed"
        case .ready: "checkmark.circle.fill"
        case .connecting: "arrow.triangle.2.circlepath"
        case .active: "location.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch state {
        case .notConfigured: .secondary
        case .ready: .green
        case .connecting: .blue
        case .active: .blue
        case .failed: .red
        }
    }
}
