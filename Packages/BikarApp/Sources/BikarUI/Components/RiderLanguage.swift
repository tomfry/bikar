import SwiftUI
import BikarCore
import BikarApp

/// The rider's language for everything under it: SwiftUI's literals are looked up in it, numbers and dates written in
/// its locale, and the layout mirrors for a right-to-left language. On the window's root and on each full-screen cover.
struct LanguageEnvironment: ViewModifier {
    func body(content: Content) -> some View {
        let lang = Localizer.shared.language
        content
            .environment(\.locale, Localizer.shared.locale)
            .environment(\.layoutDirection, lang.isRightToLeft ? .rightToLeft : .leftToRight)
            .task(id: lang.code) { LanguageChoice.applyToWindows() }
    }
}

extension String {
    /// In capitals as the rider's language writes them (Turkish's i keeps its dot). For words in their language, never for a
    /// name (a map's, a climb's, a rider's, a make's), a code or a key: nobody knows what language a name is in, most are
    /// English, and Turkish capitals would misspell them (İNFERNO RUN). Those take the plain `uppercased()`.
    var inCapitals: String { uppercased(with: Localizer.shared.locale) }
}

extension View {
    /// The rider's language, locale and layout direction (`LanguageEnvironment`).
    public func riderLanguage() -> some View { modifier(LanguageEnvironment()) }

    /// Keeps a chart, a map or a row of the ride's figures left to right in Arabic, Urdu and Persian, where the rest
    /// of the screen mirrors: distance runs left to right on a profile in every language.
    func keepsLeftToRight() -> some View { environment(\.layoutDirection, .leftToRight) }

    /// Letter-spacing for a label, in the scripts that take it (`AppLanguage.spacesLetters`): spaced-out Arabic
    /// letters come apart, and Devanagari's headline breaks.
    func labelTracking(_ points: CGFloat) -> some View {
        tracking(Localizer.shared.language.spacesLetters ? points : 0)
    }
}

extension Text {
    /// `labelTracking` for a Text, which stays a Text (so it can still be joined with `+`).
    func labelTracking(_ points: CGFloat) -> Text {
        tracking(Localizer.shared.language.spacesLetters ? points : 0)
    }
}
