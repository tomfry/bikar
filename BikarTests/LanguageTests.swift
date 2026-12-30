import Foundation
import Observation
import XCTest
import BikarCore
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The app's languages (Bikar/Resources/Languages): every one is in the app, the rider's choice switches what `tr`
/// looks up and how numbers are written at once, and the right-to-left ones are the three that mirror.
/// (The files themselves are checked by BikarCoreTests' LanguageFilesTests.)
@MainActor
final class LanguageTests: XCTestCase {
    private var before = AppLanguage.english

    override func setUp() {
        super.setUp()
        before = Localizer.shared.language
    }

    override func tearDown() {
        Localizer.shared.language = before
        super.tearDown()
    }

    func testEveryLanguageIsInTheApp() {
        for lang in AppLanguage.all {
            let folder = Bundle.main.path(forResource: lang.code, ofType: "lproj")
            XCTAssertNotNil(folder, "\(lang.code).lproj is in the app")
            guard let folder else { continue }
            let table = NSDictionary(contentsOfFile: (folder as NSString).appendingPathComponent("Localizable.strings"))
            XCTAssertGreaterThan(table?.count ?? 0, 500, "\(lang.code)'s strings are in the app")
            XCTAssertNotNil(NSDictionary(contentsOfFile: (folder as NSString).appendingPathComponent("InfoPlist.strings")),
                            "\(lang.code)'s InfoPlist.strings is in the app")
        }
    }

    func testTrLooksUpTheRidersLanguage() throws {
        // Every language's table answers for an English key, and what tr returns is that table's line.
        for lang in AppLanguage.all {
            Localizer.shared.language = lang
            let folder = try XCTUnwrap(Bundle.main.path(forResource: lang.code, ofType: "lproj"))
            let table = try XCTUnwrap(NSDictionary(contentsOfFile: (folder as NSString).appendingPathComponent("Localizable.strings")) as? [String: String])
            XCTAssertEqual(tr("Language"), table["Language"], lang.code)
        }
    }

    func testNumbersFollowTheRidersLanguage() {
        // The rider's language decides, not the device's region: Polish and German write a decimal comma on this
        // (US-region) simulator, as they would on a phone set to Poland or Germany.
        Localizer.shared.language = AppLanguage.named("pl")!
        XCTAssertEqual(Format.distance(10_900, .metric), "10,9")
        XCTAssertEqual(Format.ordinal(3), "3.")
        Localizer.shared.language = AppLanguage.named("de")!
        XCTAssertEqual(Format.distance(12_345, .metric), "12,3")
        XCTAssertEqual(Format.clock(3725), "1:02:05")
        XCTAssertEqual(Format.bytes(1_200_000).contains(","), true, Format.bytes(1_200_000))
        Localizer.shared.language = AppLanguage.named("fr")!
        XCTAssertEqual(Format.ordinal(1), Localizer.shared.ordinal(1, locale: Localizer.shared.locale))
        // English on an English-speaking region keeps that region's own conventions.
        Localizer.shared.language = .english
        XCTAssertEqual(Format.distance(12_345, .metric), "12.3")
        XCTAssertEqual(Format.ordinal(22), "22nd")
    }

    func testCountsTakeTheirPluralForms() {
        // en.lproj/Localizable.stringsdict, through tr: one ride, two rides.
        Localizer.shared.language = .english
        XCTAssertEqual(tr("\(1) riders left"), "1 rider left")
        XCTAssertEqual(tr("\(3) riders left"), "3 riders left")
        XCTAssertEqual(tr("\(1) riders online · \(2) bots"), "1 rider online · 2 bots")
        XCTAssertEqual(tr("\(2) riders online · \(1) bots"), "2 riders online · 1 bot")
        XCTAssertEqual(tr("\("Lakeside") · \(1) laps"), "Lakeside · 1 lap")
    }

    func testRideLabelsFollowRepeatedLanguageSwitches() {
        let labels: [String.LocalizationValue] = [
            "TIME", "RPM", "Race starts in \("10 km")", "\(1) riders left", "\(2) riders online · \(1) bots"
        ]
        for language in AppLanguage.all + [.english] {
            Localizer.shared.language = language
            for label in labels {
                let expected = String(localized: LocalizedStringResource(label, locale: language.locale, bundle: .main))
                XCTAssertEqual(tr(label), expected, language.code)
            }
        }
    }

    /// Words that come from data (a step's name, a jersey's) take the rider's language too, and stay as they are without one.
    func testDataWordsFollowTheLanguage() {
        for language in AppLanguage.all + [.english] {
            Localizer.shared.language = language
            for word in ["Warm-up", "Sweet spot", "Not in any table"] {
                let value = String.LocalizationValue(word)
                XCTAssertEqual(trData(word), String(localized: LocalizedStringResource(value, locale: language.locale, bundle: .main)), language.code)
            }
        }
    }

    func testSwitchingIsSeenByObservers() {
        // A view whose body called tr draws again: the switch is an observed change.
        let changed = expectation(description: "observers hear the switch")
        withObservationTracking { _ = Localizer.shared.language } onChange: { changed.fulfill() }
        Localizer.shared.language = AppLanguage.named("ja")!
        wait(for: [changed], timeout: 1)
    }

    func testOnlyArabicUrduAndPersianMirror() {
        XCTAssertEqual(AppLanguage.all.filter(\.isRightToLeft).map(\.code).sorted(), ["ar", "fa", "ur"])
    }
}
