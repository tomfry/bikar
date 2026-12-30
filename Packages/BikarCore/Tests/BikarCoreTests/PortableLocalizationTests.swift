import Foundation
import XCTest
@testable import BikarCore

/// `tr` as it works where Foundation has no string tables (Linux, Android, Windows): the keys it makes, the files it
/// reads and the values it slots in, and, on Apple's platforms, that its English is Apple's.
final class PortableLocalizationTests: XCTestCase {
    func testALiteralMakesApplesKey() {
        let name = "Ann", n = 3
        let passed: PortableLocalizationValue = "\(name) passed you"
        XCTAssertEqual(passed.key, "%@ passed you")
        XCTAssertEqual(passed.arguments, [.text("Ann")])
        let up: PortableLocalizationValue = "\(name) is \(n)% up, lap \(n) of \(UInt(9))"
        XCTAssertEqual(up.key, "%@ is %lld%% up, lap %lld of %llu")
        XCTAssertEqual(up.arguments, [.text("Ann"), .integer(3), .integer(3), .unsigned(9)])
        // Without a value the literal is its own key, as Localizable.strings has it.
        let plain: PortableLocalizationValue = "10 min at 90%, 4 min easy"
        XCTAssertEqual(plain.key, "10 min at 90%, 4 min easy")
        XCTAssertEqual(plain.resolved(in: nil, locale: Locale(identifier: "en")), "10 min at 90%, 4 min easy")
    }

    func testValuesAreSlottedIntoTheLanguagesLine() {
        let table = StringsTable(strings: """
            /* A comment. */
            "%@ beat %@ by %lld s" = "%2$@ verlor gegen %1$@ um %3$lld s";
            // Another.
            "%lld%% of \\"%@\\"" = "%lld %% von „%@“\\nund mehr";
            "10 min at 90%, 4 min easy" = "10 Min. bei 90%, 4 Min. locker";
            "broken" = ;
            "after" = "danach \\U00e4";
            """)
        XCTAssertEqual(table.entries.count, 4)
        let de = Locale(identifier: "de")
        let a = "Ann", b = "Bo", n = 1234
        XCTAssertEqual(("\(a) beat \(b) by \(n) s" as PortableLocalizationValue).resolved(in: table, locale: de), "Bo verlor gegen Ann um 1.234 s")
        XCTAssertEqual(("\(n)% of \"\(a)\"" as PortableLocalizationValue).resolved(in: table, locale: de), "1.234 % von „Ann“\nund mehr")
        XCTAssertEqual(("10 min at 90%, 4 min easy" as PortableLocalizationValue).resolved(in: table, locale: de), "10 Min. bei 90%, 4 Min. locker")
        XCTAssertEqual(PortableLocalizationValue("after").resolved(in: table, locale: de), "danach ä")
        // No line for it: the English, with its values.
        XCTAssertEqual(("\(a) is \(n)% up" as PortableLocalizationValue).resolved(in: table, locale: de), "Ann is 1.234% up")
        // A translator's stray percent sign is left as written; a specifier with no value is left out.
        XCTAssertEqual(PortableLocalizationValue.format("50% mehr für %@ %@", ["Ann"]), "50% mehr für Ann ")
    }

    /// Every language's Localizable.strings reads the same through StringsTable as through the strict reader the
    /// language files' own test uses.
    func testEveryLanguagesFileReads() throws {
        for language in AppLanguage.all {
            let url = LanguageFilesTests.folder.appendingPathComponent("\(language.code).lproj/Localizable.strings")
            let strict = LanguageFilesTests.parse(try String(contentsOf: url, encoding: .utf8))
            XCTAssertEqual(strict.problems, [], language.code)
            let table = try StringsTable(contentsOf: url)
            XCTAssertEqual(table.entries, Dictionary(strict.entries.map { ($0.key, $0.value) }, uniquingKeysWith: { $1 }), language.code)
            XCTAssertGreaterThan(table.entries.count, 500, language.code)
        }
    }

    func testTheRidersLanguageIsReadFromTheFolder() throws {
        defer { Localizer.shared.resetForTests() }
        let german = try StringsTable(contentsOf: LanguageFilesTests.folder.appendingPathComponent("de.lproj/Localizable.strings"))
        let key = "demo bike, not saved"
        let line = try XCTUnwrap(german.entries[key])
        XCTAssertNotEqual(line, key)
        // No files: the English.
        Localizer.shared.language = AppLanguage.named("de")!
        XCTAssertEqual(Localizer.shared.portable("demo bike, not saved"), key)
        Localizer.shared.stringsFolder = LanguageFilesTests.folder
        XCTAssertEqual(Localizer.shared.portable("demo bike, not saved"), line)
        // A line with a value in it, found by its key.
        let n = 40
        let eased: PortableLocalizationValue = "Every target eased by \(n)%. On the ride it shows as ERG −\(n)%."
        let template = try XCTUnwrap(german.entries[eased.key])
        XCTAssertEqual(Localizer.shared.portable(eased), PortableLocalizationValue.format(template, ["40", "40"]))
        XCTAssertFalse(Localizer.shared.portable(eased).contains("%%"))
        // A table handed over wins over the folder's; English has its own file, whose lines are their keys.
        Localizer.shared.setStrings(StringsTable(entries: [key: "Demo"]), for: "de")
        XCTAssertEqual(Localizer.shared.portable("demo bike, not saved"), "Demo")
        Localizer.shared.language = .english
        XCTAssertEqual(Localizer.shared.portable("demo bike, not saved"), key)
    }

    #if canImport(Darwin)
    /// With no translation to hand (a test has no app bundle), Apple's `tr` writes the English with its values as the
    /// language writes them. The portable one must write the same, in every language Bikar has.
    func testTheEnglishIsApplesInEveryLanguage() {
        func apple(_ text: String.LocalizationValue, _ locale: Locale) -> String {
            String(localized: LocalizedStringResource(text, locale: locale, bundle: .main))
        }
        let name = "Ann"
        for language in AppLanguage.all {
            let locale = language.locale
            for n in [0, 1, 5, -42, 999, 1000, 9000, 12345, -98765, 1_234_567, 2_000_000_000] {
                XCTAssertEqual(("\(n) riders, lap \(n) by \(name) at 100% and \(UInt(n.magnitude)) W" as PortableLocalizationValue).resolved(in: nil, locale: locale),
                               apple("\(n) riders, lap \(n) by \(name) at 100% and \(UInt(n.magnitude)) W", locale), "\(language.code) \(n)")
            }
            XCTAssertEqual(("\(name) passed you" as PortableLocalizationValue).resolved(in: nil, locale: locale), apple("\(name) passed you", locale))
            XCTAssertEqual(("8–12 min at 100%, 4 min easy" as PortableLocalizationValue).resolved(in: nil, locale: locale), apple("8–12 min at 100%, 4 min easy", locale))
            for x in [0.0, 3.5, -2.25, 1234567.125] {
                XCTAssertEqual(("\(x) km" as PortableLocalizationValue).resolved(in: nil, locale: locale), apple("\(x) km", locale), "\(language.code) \(x)")
            }
        }
    }
    #endif
}
