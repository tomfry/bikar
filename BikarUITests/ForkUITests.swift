import XCTest

/// Approaching a fork shows both roads; tapping the other one switches to it, and passing the junction
/// confirms which way you went.
final class ForkUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testChooseTheOtherRoadAtAFork() {
        let app = XCUIApplication()
        // A free ride, whatever was ridden last: a race has no choice of road.
        // The prompt shows only in the last nine seconds or so before the junction, and the engine rides on while
        // the 3D world builds, so start 200 m back and wait for it.
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-mode", "justRide", "-bikar-course", "hilly", "-bikar-seed", "7",
                               "-bikar-map", "trefoil", "-bikar-world", "forest", "-bikar-skipfork", "200"]
        app.launch()
        let left = app.buttons["forkLeft"], right = app.buttons["forkRight"]
        XCTAssertTrue(left.waitForExistence(timeout: 120), "route choice should appear before the fork")
        XCTAssertTrue(right.exists)
        // Exactly one road is picked to start with: the planned one.
        XCTAssertNotEqual(left.value as? String, right.value as? String)
        let other = (left.value as? String) == "chosen" ? right : left
        other.tap()
        // Choosing dismisses the prompt at once; passing the junction brings the confirmation.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: other)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the prompt should go when you choose")
        let confirm = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'YOU TOOK THE'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 30), "should confirm which road you took")
    }

    /// In Arabic the screen mirrors, but the road on the left keeps its button on the left.
    func testLeftIsOnTheLeftInArabic() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "ar", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-mode", "justRide", "-bikar-course", "hilly", "-bikar-seed", "7",
                               "-bikar-map", "trefoil", "-bikar-world", "forest", "-bikar-skipfork", "200"]
        app.launch()
        let left = app.buttons["forkLeft"], right = app.buttons["forkRight"]
        XCTAssertTrue(left.waitForExistence(timeout: 120))
        XCTAssertLessThan(left.frame.midX, right.frame.midX)
    }
}
