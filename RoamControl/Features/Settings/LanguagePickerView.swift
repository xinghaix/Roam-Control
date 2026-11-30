import SwiftUI

/// Interface language selector supporting System Default and all ten Roam Control languages (0.9.9).
///
/// Displays each language's English title, properly direction-isolated native subtitle,
/// and active checkmark indicator. Changes take effect immediately without restarting.
struct LanguagePickerView: View {
    @Binding var selectedLanguage: AppLanguage
    let onSelect: ((AppLanguage) -> Void)?

    init(
        selectedLanguage: Binding<AppLanguage>,
        onSelect: ((AppLanguage) -> Void)? = nil
    ) {
        self._selectedLanguage = selectedLanguage
        self.onSelect = onSelect
    }

    var body: some View {
        List {
            Section {
                languageRow(for: .system)
            } header: {
                Text("Automatic")
            } footer: {
                Text(
                    AppLocalization.format(
                        "Follows your iPhone's preferred language list. Currently resolves to %@.",
                        AppLanguage.system.resolvedLanguage().localizedTitle
                    )
                )
            }

            Section {
                ForEach(AppLanguage.explicitLanguages) { language in
                    languageRow(for: language)
                }
            } header: {
                Text("Languages")
            } footer: {
                Text("Language changes apply immediately across Roam Control without restarting the app. Right-to-left layouts for Hebrew and Arabic switch automatically.")
            }
        }
        .navigationTitle("Language")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func languageRow(for language: AppLanguage) -> some View {
        let isSelected = selectedLanguage == language
        let primaryTitle = language.localizedTitle
        let subtitle = language.localizedSubtitle

        return Button {
            selectedLanguage = language
            onSelect?(language)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(primaryTitle)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)

                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .environment(
                            \.layoutDirection,
                            language == .system
                                ? (AppLocalization.resolvedLanguage.isRightToLeft ? .rightToLeft : .leftToRight)
                                : (language.isRightToLeft ? .rightToLeft : .leftToRight)
                        )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.blue)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@, %@", primaryTitle, subtitle))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

#Preview {
    NavigationStack {
        LanguagePickerView(selectedLanguage: .constant(.simplifiedChinese))
    }
}
