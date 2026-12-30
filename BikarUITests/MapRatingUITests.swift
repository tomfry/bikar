import XCTest

/// Rate this map: a ride of 5 km or more on an added map, a whole lap included, ends with the stars on its results; one
/// tap gives them, and the map's card under Your maps shows them. The demo bike's rides are never kept, so this runs
/// with `-bikar-rate-demo`, which offers the stars after a demo ride and shows them for that launch without signing them.
/// Screenshots are kept in the test results; to have the PNGs written to a folder as well:
///
///     TEST_RUNNER_BIKAR_SHOTS=/tmp/ratings xcodebuild test … -only-testing:BikarUITests/MapRatingUITests
final class MapRatingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testALongEnoughRideOnAnAddedMapOffersStars() {
        // Inferno Run (an 8.1 km lap), which comes with Bikar: under Your maps on a new install, and chosen there.
        let chooser = XCUIApplication()
        chooser.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-forget-maps",
                                   "-bikar-mode", "race", "-bikar-map", "auto"]
        chooser.launch()
        let row = chooser.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        reveal(row, in: chooser)
        row.tap()
        let inferno = chooser.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map_inferno-run@")).firstMatch
        XCTAssertTrue(inferno.waitForExistence(timeout: 30), "Inferno Run is under Your maps")
        reveal(inferno, in: chooser)
        inferno.tap()
        chooser.buttons["done"].tap()
        XCTAssertTrue(chooser.descendants(matching: .any)["mapChecked"].waitForExistence(timeout: 10), "Inferno Run is chosen")
        chooser.terminate()

        // One lap, fast-forwarded to just before the line, and the results shown when it's over (after the race's
        // cool-down, about five minutes).
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-rate-demo",
                               "-bikar-mode", "race", "-bikar-laps", "1", "-bikar-autoride", "-bikar-skip", "8000", "-bikar-autoresults"]
        app.launch()
        let card = app.descendants(matching: .any)["map-rating-card"]
        XCTAssertTrue(card.waitForExistence(timeout: 600), "the results offer the stars")
        XCTAssertTrue(app.staticTexts["RATE THIS MAP"].exists || app.staticTexts["Rate this map"].exists)
        screenshot(app, "rating-offer")
        let four = app.buttons["rate-4"]
        XCTAssertTrue(four.exists)
        four.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Demo-bike rides")).firstMatch.waitForExistence(timeout: 5),
                      "the stars are given (and, on the demo bike, not signed)")
        XCTAssertFalse(app.buttons["rate-5"].isEnabled, "once only")
        screenshot(app, "rating-given")

        // Back home, the map's card under Your maps shows them.
        let close = app.buttons["done"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        let home = app.buttons["mapRow"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        reveal(home, in: app)
        home.tap()
        let yours = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map_inferno-run@")).firstMatch
        XCTAssertTrue(yours.waitForExistence(timeout: 10), "Inferno Run's card under Your maps")
        reveal(yours, in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Rated 4.0 by 1")).firstMatch.exists,
                      "its stars and count")
        screenshot(app, "rating-your-maps")
    }

    /// Scrolls the screen a little at a time until the element is in its middle part (as MapScreenUITests does).
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            let f = element.frame, h = app.frame.height
            if element.exists, f.minY > h * 0.18, f.maxY < h * 0.72 { return }
            let down = f.maxY >= h * 0.72
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.7 : 0.4))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.4 : 0.7)))
        }
    }

    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["BIKAR_SHOTS"] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
    }
}
