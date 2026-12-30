import XCTest

/// The Fitness page and a ride's training card, on sixteen weeks of made-up rides (`-bikar-fitness-demo`, debug builds:
/// Storage/FitnessDemo.swift). The made-up rides fill an empty history only, so on a simulator with rides of its own
/// they're those rides.
final class FitnessUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A ride swiped away in the history goes only once the rider says so.
    func testDeletingARideAsksFirst() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-fitness-demo", "-bikar-sheet", "history"]
        app.launch()
        let ride = app.cells.firstMatch
        XCTAssertTrue(ride.waitForExistence(timeout: 20))
        let what = ride.label
        let rides = app.cells.count
        ride.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        let keep = app.buttons["Keep it"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "deleting asks first")
        keep.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.cells.firstMatch.label, what, "and it's still there")
        XCTAssertEqual(app.cells.count, rides)
    }

    private func find(_ app: XCUIApplication, _ id: String, swipes: Int = 10) -> XCUIElement {
        let e = app.descendants(matching: .any)[id]
        for _ in 0..<swipes where !(e.exists && e.isHittable) { app.swipeUp() }
        return e
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Home's chart button opens the page: form now and over time, the weeks, the power curve, the threshold and zones.
    func testFitnessPageFromHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-fitness-demo"]
        app.launch()
        let button = app.buttons["fitnessButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 20), "Home has a Fitness button")
        button.tap()
        XCTAssertTrue(app.descendants(matching: .any)["formState"].waitForExistence(timeout: 10), "today's form, in words")
        XCTAssertTrue(app.descendants(matching: .any)["formChart"].exists, "the form chart")
        XCTAssertTrue(app.staticTexts["FITNESS"].exists)
        attach(app, "fitness-top")
        app.buttons["1 year"].tap()
        XCTAssertTrue(find(app, "weeksCard").exists, "this week and last")
        XCTAssertTrue(find(app, "powerCurve").exists, "the power curve")
        attach(app, "fitness-curve")
        XCTAssertTrue(find(app, "thresholdCard").exists, "the threshold and its history")
        XCTAssertTrue(app.staticTexts["Ramp test"].exists || app.staticTexts["From your rides"].exists, "where each threshold came from")
        XCTAssertTrue(find(app, "zonesCard").exists, "the zones")
        XCTAssertTrue(app.staticTexts["Endurance"].exists)
        attach(app, "fitness-zones")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["fitnessStrip"].waitForExistence(timeout: 5) || app.buttons["startRide"].exists)
    }

    /// The newest ride's results carry its training: stress, zones, and fitness and form after it.
    func testRideResultsShowTraining() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-fitness-demo", "-bikar-last-ride", "efforts"]
        app.launch()
        // Fresh results ask about Strava first.
        let notNow = app.buttons.containing(NSPredicate(format: "label CONTAINS[c] 'not this time'")).firstMatch
        if notNow.waitForExistence(timeout: 10) { notNow.tap() }
        let card = find(app, "rideTraining", swipes: 12)
        XCTAssertTrue(card.waitForExistence(timeout: 20), "the results have a training card")
        XCTAssertTrue(app.staticTexts["TSS"].exists)
        attach(app, "ride-training")
        XCTAssertTrue(app.descendants(matching: .any)["effortAccuracy"].exists || find(app, "effortAccuracy", swipes: 2).exists,
                      "how closely each effort was ridden")
        XCTAssertTrue(find(app, "rideForm", swipes: 4).exists, "fitness and form after the day's riding")
        attach(app, "ride-form")
    }
}
