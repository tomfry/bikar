import SwiftUI
import BikarCore
import BikarApp

/// Settings › Language: English first, then the other 29, each by its own name in its own script with its English name
/// under it. Choosing one switches the app at once.
struct LanguageSettingsView: View {
    var body: some View {
        let current = Localizer.shared.language
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    ForEach(Array(AppLanguage.all.enumerated()), id: \.element.id) { i, lang in
                        if i > 0 { Rectangle().fill(Theme.faint).frame(height: 1).padding(.leading, 14) }
                        row(lang, selected: lang == current)
                    }
                }
                .neonCard(Theme.cyan.opacity(0.7), padding: 4)
                Text("Bikar is open source, and its words in each language are a file of their own that anyone can improve. If something reads oddly in yours, you can fix it in Bikar's source, in Bikar/Resources/Languages.",
                     comment: "Settings › Language: the note under the list of languages. Keep the folder name Bikar/Resources/Languages as it is.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .neonTitle(tr("Language", comment: "Settings › Language: the page's title."))
    }

    private func row(_ lang: AppLanguage, selected: Bool) -> some View {
        Button {
            withAnimation(.snappy) { LanguageChoice.choose(lang) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: lang.nativeName)
                        .font(Theme.body(16)).foregroundStyle(.white)
                    if lang.englishName != lang.nativeName {
                        Text(verbatim: lang.englishName)
                            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                    }
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .black)).foregroundStyle(Theme.cyan)
                }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("language-\(lang.code)")
    }
}
