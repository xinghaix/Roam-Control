import SwiftUI

struct ConnectionBadge: View {
    let state: ConnectionState
    var isRecoveringConnection = false
    var pairingFailed = false

    var body: some View {
        HStack(spacing: 7) {
            if isRecoveringConnection {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.orange)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
            }

            Text(label)
                .font(.caption.weight(.semibold))

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .roamGlassPill(tint: isRecoveringConnection ? .orange.opacity(0.15) : nil, interactive: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("Connection status: %@", label))
    }

    private var label: String {
        if isRecoveringConnection {
            return AppLocalization.string("Reconnecting…")
        }
        if pairingFailed {
            return AppLocalization.string("Re-pair needed")
        }
        switch state {
        case .notConfigured: return AppLocalization.string("Set up iPhone")
        case .ready: return AppLocalization.string("Ready")
        case .connecting: return AppLocalization.string("Connecting…")
        case .active: return AppLocalization.string("Session active")
        case .failed: return AppLocalization.string("Connection error")
        }
    }

    private var color: Color {
        if isRecoveringConnection {
            return .orange
        }
        switch state {
        case .notConfigured: return .orange
        case .ready: return .green
        case .connecting: return .blue
        case .active: return .blue
        case .failed: return .red
        }
    }
}
