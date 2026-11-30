import SwiftUI

struct RestoringRealLocationCard: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(.blue)

            Text("Location Simulation Stopped")
                .font(.headline)

            Text("Waiting for a fresh location from this iPhone. Other apps may also take time to update…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .roamGlassCard(cornerRadius: RoamGlassTokens.cardCornerRadius)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Location simulation stopped. Waiting for a fresh location from this iPhone.")
    }
}
