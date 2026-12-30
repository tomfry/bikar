import XCTest

/// Settings › Language switches the app at once, without a relaunch: choosing Arabic mirrors the screens, the sheet
/// it's chosen in and the home screen under it.
final class LanguageUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testChoosingArabicMirrorsTheAppAtOnce() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off",
                               "-bikar-sheet", "language"]
        app.launch()
        let english = app.buttons["language-en"], arabic = app.buttons["language-ar"]
        XCTAssertTrue(arabic.waitForExistence(timeout: 15), "Settings › Language lists Arabic")
        XCTAssertTrue(english.isSelected, "English to begin with")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'language-'")).count, 30, "30 languages")
        attach(app, "language-en")

        arabic.tap()
        XCTAssertTrue(arabic.isSelected, "Arabic is chosen")
        attach(app, "language-ar")

        // The home screen under the sheet has mirrored too: the settings button moves from the right to the left.
        app.swipeDown(velocity: .fast)
        let settings = app.buttons["homeSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        let width = app.windows.firstMatch.frame.width
        XCTAssertLessThan(settings.frame.midX, width / 2, "in Arabic the home screen's buttons are on the left")
        attach(app, "home-ar")

        // And back: English, left to right again (and the simulator's app is left in English for the other tests).
        settings.tap()
        let languageRow = app.descendants(matching: .any)["languageRow"]
        XCTAssertTrue(languageRow.waitForExistence(timeout: 10))
        languageRow.tap()
        XCTAssertTrue(english.waitForExistence(timeout: 10))
        english.tap()
        XCTAssertTrue(english.isSelected)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(settings.frame.midX, width / 2, "in English they're on the right")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
