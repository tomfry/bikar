import XCTest

/// A practice race is only you and your device's bots: once they're in the pen, Start now skips the rest of the
/// countdown. The race starts in GEARS, where Sit in and Sprint (ERG targets) aren't shown.
final class PracticeRaceUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testStartNowOnceTheBotsAreInThePen() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-mp", "-bikar-mp-name", "Sam", "-bikar-mp-practice"]
        app.launch()
        let startNow = app.buttons["startNow"]
        XCTAssertTrue(startNow.waitForExistence(timeout: 70), "Start now, once the bots are in the pen (the race starts 75 s after launch)")
        shot(app, "1-countdown-start-now")
        startNow.tap()
        // Five seconds to go, then racing: the countdown and its button are gone long before the 75 s start.
        XCTAssertTrue(startNow.waitForNonExistence(timeout: 12), "the countdown ends")
        sleep(8)
        shot(app, "2-racing")
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.buttons["SIT IN"].exists || app.buttons["SITTING IN"].exists, "no Sit in in GEARS")
        XCTAssertFalse(app.buttons["SPRINT"].exists, "no Sprint in GEARS")
    }
}
