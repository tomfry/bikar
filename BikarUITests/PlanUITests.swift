import XCTest

/// Training plans: choosing one from the home screen, setting it up and starting it, its calendar, and leaving it; and,
/// on a plan, today's session card and the way into the calendar.
final class PlanUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo"] + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }

    func testChooseStartAndLeaveAPlan() {
        let app = launch(["-bikar-plan", "none"])
        let offer = app.buttons["planOffer"]
        XCTAssertTrue(offer.waitForExistence(timeout: 30), "with no plan, the home screen offers one")
        // Under the ride's own choices: scroll to it, clear of the start button.
        for _ in 0..<8 where !offer.isHittable || offer.frame.maxY > app.frame.height * 0.8 { app.swipeUp(velocity: .slow) }
        offer.tap()

        let base = app.buttons["plan_base-builder"]
        XCTAssertTrue(base.waitForExistence(timeout: 10), "the plans page lists Bikar's plans")
        XCTAssertTrue(app.buttons["plan_ftp-builder"].exists)
        shot(app, "plan-chooser")
        base.tap()

        let start = app.buttons["planStart"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "a plan opens its setup")
        XCTAssertTrue(app.buttons["planDayToggle_2"].exists, "with the days of the week to choose")
        shot(app, "plan-setup")
        start.tap()

        let change = app.buttons["planChange"]
        XCTAssertTrue(change.waitForExistence(timeout: 10), "starting it shows its calendar")
        shot(app, "plan-calendar")

        let leave = app.buttons["planLeave"]
        if !leave.isHittable { app.swipeUp(); app.swipeUp() }
        leave.tap()
        let confirm = app.buttons["Leave the plan"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "leaving asks first")
        confirm.tap()
        XCTAssertTrue(app.buttons["plan_ftp-builder"].waitForExistence(timeout: 10), "left, the page offers the plans again")
    }

    func testTodaysSessionCardOpensTheCalendar() {
        let app = launch(["-bikar-plan", "ftp-builder"])
        let open = app.buttons["planOpen"]
        XCTAssertTrue(open.waitForExistence(timeout: 30), "on a plan, the home screen shows today's session")
        shot(app, "plan-home")
        open.tap()
        XCTAssertTrue(app.buttons["planChange"].waitForExistence(timeout: 10), "the card opens the calendar")
        XCTAssertTrue(app.staticTexts["page-Training plan"].exists || app.otherElements["page-Training plan"].exists
                      || app.descendants(matching: .any)["page-Training plan"].exists)
    }
}
