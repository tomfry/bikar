import Foundation
import BikarCore

/// The rider's language (Settings › Language, Bikar/Resources/Languages/README.md): set at launch before anything is
/// drawn, and switched at once, without a relaunch.
public enum LanguageChoice {
    /// At launch: `-bikar-language <code>` (tests and screenshots), else the language chosen in Settings, else the
    /// device's if Bikar has it, else English. The choice is kept as the app's own `AppleLanguages`, which is also what
    /// iOS's per-app language setting (Settings › Bikar › Language) changes, so the two always agree.
    @MainActor public static func applyAtLaunch() {
        // Unit tests (the app hosting BikarTests) run in English whatever the simulator's language.
        let unitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let lang = LaunchFlags.value("-bikar-language").flatMap(AppLanguage.named)
            ?? (unitTests ? .english : AppLanguage.best(for: Locale.preferredLanguages))
        Localizer.shared.language = lang
        mirrorUIKit(lang)
    }

    /// The rider picked a language: the screens switch now; the system's own words (the share sheet, permission
    /// prompts) follow from the next launch.
    @MainActor public static func choose(_ lang: AppLanguage) {
        UserDefaults.standard.set([lang.code], forKey: "AppleLanguages")
        Localizer.shared.language = lang
        mirrorUIKit(lang)
        applyToWindows()
    }

    /// The screens' own views (UIKit's navigation bars and text fields) mirror for Arabic, Urdu and Persian as SwiftUI's
    /// do (`AppPlatform.mirror`).
    @MainActor private static func mirrorUIKit(_ lang: AppLanguage) { AppPlatform.mirror(lang.isRightToLeft) }

    /// Every window's layout direction (`AppPlatform.mirrorWindows`): sheets and covers take theirs from the window, not
    /// from the SwiftUI environment of the view that presents them.
    @MainActor public static func applyToWindows() { AppPlatform.mirrorWindows(Localizer.shared.language.isRightToLeft) }
}
