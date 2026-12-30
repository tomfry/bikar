import Foundation
import Observation

// The languages Bikar's screens come in, and the rider's choice of one (Settings › Language).
//
// The words themselves are in the app, one plain-text file per language that anyone can open and improve:
// Bikar/Resources/Languages/<code>.lproj/Localizable.strings (Bikar/Resources/Languages/README.md). The key is the
// English text. In SwiftUI a literal (`Text("Ride with others")`) is looked up in the rider's language by itself;
// anything else a rider reads (a String made in a model, BikarCore's texts, an error) goes through `tr(_:)`.
//
// Never through `tr`: anything that feeds an ID, a hash, a signature, a saved file's keys or the wire. Riders on
// every language (and on older versions) have to keep racing together.

/// One of the languages Bikar's screens can be shown in.
public struct AppLanguage: Identifiable, Hashable, Sendable {
    /// The folder (`<code>.lproj`) and the locale: `en`, `zh-Hans`, `pt-BR`.
    public let code: String
    /// Its name in its own script, as its speakers write it: 日本語, العربية.
    public let nativeName: String
    /// Its name in English, shown under the native one.
    public let englishName: String

    public var id: String { code }
    /// Arabic, Urdu and Persian: screens mirror (numbers, the ride's figures, charts and the world don't).
    public var isRightToLeft: Bool { ["ar", "ur", "fa"].contains(code) }
    /// The locale its words, numbers and dates are written in.
    public var locale: Locale { Locale(identifier: code) }
    /// Whether its script takes letter-spacing (Bikar's labels in capitals are spaced out): Latin and Cyrillic do;
    /// Arabic's joined letters, the headline of Devanagari, Bengali and Gujarati, Thai, Tamil, Telugu and Chinese,
    /// Japanese and Korean don't.
    public var spacesLetters: Bool {
        !["ar", "ur", "fa", "hi", "mr", "bn", "gu", "ta", "te", "th", "zh-Hans", "zh-Hant", "ja", "ko"].contains(code)
    }

    public init(code: String, nativeName: String, englishName: String) {
        self.code = code
        self.nativeName = nativeName
        self.englishName = englishName
    }

    public static let english = AppLanguage(code: "en", nativeName: "English", englishName: "English")

    /// Every language, English first, then the others in order of how many people speak them.
    public static let all: [AppLanguage] = [
        english,
        AppLanguage(code: "zh-Hans", nativeName: "中文（简体）", englishName: "Chinese, Simplified"),
        AppLanguage(code: "zh-Hant", nativeName: "中文（繁體）", englishName: "Chinese, Traditional"),
        AppLanguage(code: "hi", nativeName: "हिन्दी", englishName: "Hindi"),
        AppLanguage(code: "es", nativeName: "Español", englishName: "Spanish"),
        AppLanguage(code: "fr", nativeName: "Français", englishName: "French"),
        AppLanguage(code: "ar", nativeName: "العربية", englishName: "Arabic"),
        AppLanguage(code: "bn", nativeName: "বাংলা", englishName: "Bengali"),
        AppLanguage(code: "pt-BR", nativeName: "Português (Brasil)", englishName: "Portuguese, Brazil"),
        AppLanguage(code: "ru", nativeName: "Русский", englishName: "Russian"),
        AppLanguage(code: "ur", nativeName: "اردو", englishName: "Urdu"),
        AppLanguage(code: "id", nativeName: "Bahasa Indonesia", englishName: "Indonesian"),
        AppLanguage(code: "de", nativeName: "Deutsch", englishName: "German"),
        AppLanguage(code: "ja", nativeName: "日本語", englishName: "Japanese"),
        AppLanguage(code: "mr", nativeName: "मराठी", englishName: "Marathi"),
        AppLanguage(code: "te", nativeName: "తెలుగు", englishName: "Telugu"),
        AppLanguage(code: "tr", nativeName: "Türkçe", englishName: "Turkish"),
        AppLanguage(code: "ta", nativeName: "தமிழ்", englishName: "Tamil"),
        AppLanguage(code: "vi", nativeName: "Tiếng Việt", englishName: "Vietnamese"),
        AppLanguage(code: "ko", nativeName: "한국어", englishName: "Korean"),
        AppLanguage(code: "it", nativeName: "Italiano", englishName: "Italian"),
        AppLanguage(code: "fa", nativeName: "فارسی", englishName: "Persian"),
        AppLanguage(code: "th", nativeName: "ไทย", englishName: "Thai"),
        AppLanguage(code: "gu", nativeName: "ગુજરાતી", englishName: "Gujarati"),
        AppLanguage(code: "pl", nativeName: "Polski", englishName: "Polish"),
        AppLanguage(code: "uk", nativeName: "Українська", englishName: "Ukrainian"),
        AppLanguage(code: "nl", nativeName: "Nederlands", englishName: "Dutch"),
        AppLanguage(code: "ms", nativeName: "Bahasa Melayu", englishName: "Malay"),
        AppLanguage(code: "sw", nativeName: "Kiswahili", englishName: "Swahili"),
        AppLanguage(code: "fil", nativeName: "Filipino", englishName: "Filipino"),
    ]

    /// The language with this code (`ja`, `zh-Hant`, `pt-BR`; case doesn't matter), if Bikar has it.
    public static func named(_ code: String) -> AppLanguage? {
        all.first { $0.code.lowercased() == code.lowercased() }
    }

    /// The first of these preferred languages (the device's, most wanted first) that Bikar has, else English:
    /// `ja-JP` is Japanese, `zh-Hant-TW` Traditional Chinese, `pt-PT` Portuguese (Brazil), `es-419` Spanish.
    public static func best(for preferred: [String]) -> AppLanguage {
        for wanted in preferred {
            let w = Locale(identifier: wanted)
            let lang = w.language.languageCode?.identifier ?? ""
            if lang == "zh" {
                let script = w.language.script?.identifier
                let region = w.region?.identifier ?? ""
                let traditional = script == "Hant" || (script == nil && ["TW", "HK", "MO"].contains(region))
                return named(traditional ? "zh-Hant" : "zh-Hans")!
            }
            if lang == "pt" { return named("pt-BR")! }
            // Tagalog is Filipino's base; Bikar's file is Filipino.
            if lang == "tl" { return named("fil")! }
            if let hit = named(lang) { return hit }
        }
        return english
    }
}

/// The rider's language, for everything that isn't a SwiftUI literal. Observable: a view whose body called `tr`
/// draws again when the language changes, so a switch shows at once.
public final class Localizer: Observable, @unchecked Sendable {
    public static let shared = Localizer()

    private let lock = NSLock()
    private var current = AppLanguage.english
    private var chosen = false
    private var ordinals: (code: String, formatter: NumberFormatter)?
    private var folder: URL?
    private var tables: [String: StringsTable?] = [:]
    private let registrar = ObservationRegistrar()

    /// The language Bikar's screens are in. English until the app sets it (the CLI and the monitor stay English).
    public var language: AppLanguage {
        get {
            registrar.access(self, keyPath: \.language)
            return lock.withLock { current }
        }
        set {
            registrar.withMutation(of: self, keyPath: \.language) {
                lock.withLock {
                    current = newValue
                    chosen = true
                }
            }
        }
    }

    /// The locale numbers and dates are written in. The rider's language decides: Polish writes 10,9 km on any phone.
    /// The device's region counts only where the language has its own version for it (en_GB, de_CH, fr_CA, es_US):
    /// iOS lets the region set the number format, which would give Polish 10.9 on a US phone.
    public var locale: Locale {
        let lang = language
        guard lang.locale.region == nil, let region = Locale.current.region?.identifier else { return lang.locale }
        let regional = "\(lang.code.replacingOccurrences(of: "-", with: "_"))_\(region)"
        return Self.regional.contains(regional) ? Locale(identifier: regional) : lang.locale
    }

    /// The language-and-region locales the system knows (en_GB, de_CH…).
    private static let regional = Set(Locale.availableIdentifiers)

    /// `locale` once the app has set a language; nil before (the CLI, the monitor, tests), where `Format` writes
    /// numbers in plain English form.
    public var formatLocale: Locale? {
        lock.withLock { chosen } ? locale : nil
    }

    /// Where the languages' files are (the folder holding `<code>.lproj/Localizable.strings`), for platforms whose
    /// Foundation has no string tables: `tr` reads the rider's language's from here the first time it's wanted. Apple's
    /// platforms don't set it; their `tr` goes through the app's bundle.
    public var stringsFolder: URL? {
        get { lock.withLock { folder } }
        set {
            registrar.withMutation(of: self, keyPath: \.language) {
                lock.withLock {
                    folder = newValue
                    tables = [:]
                }
            }
        }
    }

    /// Gives a language its table directly (read from somewhere other than a folder: an Android app's assets), or
    /// takes it away again (nil: back to `stringsFolder`'s, read when next wanted).
    public func setStrings(_ table: StringsTable?, for code: String) {
        registrar.withMutation(of: self, keyPath: \.language) {
            lock.withLock {
                if let table { tables[code] = .some(table) } else { tables[code] = nil }
            }
        }
    }

    /// A language's table: the one it was given, else its file in `stringsFolder` (read once; nil without one).
    func strings(for code: String) -> StringsTable? {
        lock.withLock {
            if let held = tables[code] { return held }
            let read = folder.flatMap { try? StringsTable(contentsOf: $0.appendingPathComponent("\(code).lproj/Localizable.strings")) }
            tables[code] = .some(read)
            return read
        }
    }

    /// Back to English and no language chosen (tests that choose one put this back after).
    func resetForTests() {
        registrar.withMutation(of: self, keyPath: \.language) {
            lock.withLock {
                current = .english
                chosen = false
                folder = nil
                tables = [:]
            }
        }
    }

    /// `n` as an ordinal in the rider's language (1., 1er, 1º, 第1).
    public func ordinal(_ n: Int, locale: Locale) -> String {
        lock.withLock {
            if ordinals?.code != locale.identifier {
                let f = NumberFormatter()
                f.numberStyle = .ordinal
                f.locale = locale
                ordinals = (locale.identifier, f)
            }
            return ordinals!.formatter.string(from: NSNumber(value: n)) ?? String(n)
        }
    }
}

#if canImport(Darwin)
// Resolving a locale explicitly through the main bundle can reparse the
// entire strings table on every HUD refresh. A language bundle lets
// Foundation cache both the strings and their plural rules. Keep the
// lookup of the observed language in tr so switching still updates views.
private let languageBundles: [String: Bundle] = {
    var bundles = [String: Bundle]()
    for language in AppLanguage.all {
        if let url = Bundle.main.url(forResource: language.code, withExtension: "lproj"),
           let bundle = Bundle(url: url) {
            bundles[language.code] = bundle
        }
    }
    return bundles
}()
#endif

/// `text` in the rider's language: the line for it in Bikar/Resources/Languages/<code>.lproj/Localizable.strings,
/// whose key is the English. Use it for anything a rider reads that isn't a SwiftUI literal: a String made in a model
/// or in BikarCore, an alert's message, an error. Interpolate Strings and Ints only (`tr("\(name) passed you")` is the
/// key `%@ passed you`); format a number first (`Format.*`) and interpolate the String. `comment` tells translators
/// where it shows, what each `%@` is, and how long it may be. Without the app's files (tests, the CLI, the monitor)
/// it's the English.
#if canImport(Darwin)
public func tr(_ text: String.LocalizationValue, comment: StaticString? = nil) -> String {
    let language = Localizer.shared.language
    if let bundle = languageBundles[language.code] {
        return String(localized: text, bundle: bundle, locale: language.locale, comment: comment)
    }
    return String(localized: LocalizedStringResource(text, locale: language.locale, bundle: .main, comment: comment))
}
#else
/// Where Foundation has no string tables (Linux, Android, Windows), the line comes from the tables BikarCore reads
/// itself (PortableLocalization.swift): the same files, the same keys.
public func tr(_ text: String.LocalizationValue, comment: StaticString? = nil) -> String {
    Localizer.shared.portable(text)
}
#endif

extension String {
    /// A name or title as it reads inside a sentence in the rider's language: "Skip seated climb" in English, where a
    /// common noun is lower case mid-sentence, but "Sitzende Kletterei überspringen" in German, whose nouns keep their
    /// capital. Lower-cased by the language's own rules (Turkish İ is i). For a step's, a setting's or a time of day's
    /// name slotted into a sentence; never for a person's or a place's name.
    public var inSentence: String {
        let lang = Localizer.shared.language
        return lang.code == "de" ? self : lowercased(with: lang.locale)
    }
}

/// English text that comes from data rather than code (a jersey's name from jerseys.json, a thumbs-up's reason),
/// in the rider's language if the language files have it, else as it is. Its keys are added to the files by
/// Tools/languages/sync.py from the data, since the compiler can't see them.
public func trData(_ english: String) -> String {
    guard !english.isEmpty, !english.contains("%") else { return english }
    #if canImport(Darwin)
    // The ride screen asks many times a second: from the language's own bundle, as `tr` does.
    return tr(String.LocalizationValue(english))
    #else
    return Localizer.shared.portable(PortableLocalizationValue(english))
    #endif
}
