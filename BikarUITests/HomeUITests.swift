import XCTest

/// Getting about from the home screen: each page is one tap away by name and closes back to it, the course and the way
/// to change it are on the first screen, a page opened from another goes back with the arrow (or a swipe from the edge),
/// and the map screen's sections are a tap away.
final class HomeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func launch(_ extra: [String] = [], mode: String = "justRide") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off",
                               "-bikar-mode", mode, "-bikar-map", "lakeside"] + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }

    func testEveryPageIsOneTapAwayAndCloses() {
        let app = launch()
        XCTAssertTrue(app.buttons["homeBike"].waitForExistence(timeout: 30))
        for (id, title) in [("homeBike", "Bike"), ("homeKit", "Kit"), ("fitnessButton", "Fitness"), ("homeHistory", "History"), ("homeSettings", "Settings")] {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 10) && button.isHittable, "\(title) is on the first screen")
            XCTAssertEqual(button.label, title)
            XCTAssertGreaterThanOrEqual(min(button.frame.width, button.frame.height), 44, "\(title) is big enough to hit")
            button.tap()
            let done = app.buttons.matching(NSPredicate(format: "identifier == 'done' OR label == 'Done'")).firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 10), "\(title) opens, with a way out")
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 10), "\(title) closes")
        }
        XCTAssertTrue(app.buttons["startRide"].isHittable)
    }

    /// The start button says what it starts, and the course can be changed without scrolling, either way up.
    func testTheCourseIsOnTheFirstScreen() {
        let app = launch(["-bikar-ride-minutes", "30"])
        let row = app.buttons["mapRow"], start = app.buttons["startRide"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        XCTAssertTrue(row.isHittable, "the course and its Change button")
        XCTAssertLessThan(row.frame.maxY, start.frame.minY + 1, "clear of the start button")
        XCTAssertEqual(start.value as? String, "JUST RIDE · 30 MIN · \(courseName(row))")
        shot(app, "home-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssertTrue(row.isHittable, "and on its side")
        XCTAssertTrue(start.isHittable)
        shot(app, "home-landscape")
    }

    /// "Map: Lakeside. Change map", as the start button writes it.
    private func courseName(_ row: XCUIElement) -> String {
        row.label.replacingOccurrences(of: "Map: ", with: "").replacingOccurrences(of: ". Change map", with: "").uppercased()
    }

    func testAWorkoutsPageGoesBackToTheLibrary() {
        let app = launch(["-bikar-sheet", "workouts", "-bikar-workout-tab", "library"], mode: "workout")
        let card = app.buttons["workout_thr-30"], kind = app.buttons["focus_threshold"]
        XCTAssertTrue(kind.waitForExistence(timeout: 30))
        kind.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        let back = app.buttons["back"], choose = app.buttons["chooseWorkout"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "an arrow back")
        back.tap()
        XCTAssertTrue(choose.waitForNonExistence(timeout: 5), "back at the library")
        card.tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(choose.waitForNonExistence(timeout: 5), "a swipe from the edge goes back too")
        XCTAssertTrue(kind.exists, "to the library, not out of it")
    }

    func testTheMapScreensSectionsAreATapAway() {
        let app = launch(["-bikar-sheet", "maps"])
        let yours = app.buttons["mapSection_yours"]
        XCTAssertTrue(yours.waitForExistence(timeout: 30))
        shot(app, "maps")
        yours.tap()
        sleep(1)
        let first = app.descendants(matching: .any).matching(identifier: "yourMap").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertLessThan(first.frame.minY, app.frame.height * 0.6, "your maps are on show")
        shot(app, "maps-yours")
        app.buttons["mapSection_bikar"].tap()
        sleep(1)
        XCTAssertTrue(app.buttons["world_velora"].isHittable, "and back up to Bikar's")
    }
}
