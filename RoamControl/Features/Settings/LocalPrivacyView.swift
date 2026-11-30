import SwiftUI

struct LocalPrivacyView: View {
    var body: some View {
        List {
            Section {
                Label {
                    Text("Roam Control runs 100% locally on this iPhone with zero analytics, zero tracking, and zero external data collection.")
                } icon: {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                }
            }

            Section("100% Local & Private") {
                privacyRow(
                    "Zero usage statistics or installation identifiers",
                    symbol: "hand.raised.fill"
                )
                privacyRow(
                    "Zero tracking SDKs or background reporting endpoints",
                    symbol: "eye.slash"
                )
                privacyRow(
                    "Locations, searches, favourites, history and routes stay on this iPhone",
                    symbol: "mappin.slash"
                )
                privacyRow(
                    "Pairing records stay inside this iPhone's Keychain",
                    symbol: "key.fill"
                )
                privacyRow(
                    "Diagnostics are copied only when you tap Copy Diagnostics",
                    symbol: "doc.text.magnifyingglass"
                )
            }

            Section("Network Requests You Control") {
                Text("Release update checks query only the public GitHub releases feed for xinghaix/Roam-Control. Roam Control never sends locations, pairing data, identifiers or diagnostics with update checks.")
                    .foregroundStyle(.secondary)

                Text("Map tiles, place search and route previews use Apple Maps directly through standard iOS MapKit.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func privacyRow(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
    }
}

#Preview {
    NavigationStack {
        LocalPrivacyView()
    }
}
