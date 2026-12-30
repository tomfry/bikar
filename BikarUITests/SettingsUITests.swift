import XCTest

/// The settings page says plainly what each graphics level draws, and which one suits this device.
final class SettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testGraphicsLevelsAndRecommendation() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-sheet", "settings"]
        app.launch()
        let detailed = app.buttons["DETAILED"]
        for _ in 0..<8 where !detailed.exists { app.swipeUp() }
        XCTAssertTrue(detailed.waitForExistence(timeout: 10), "graphics levels should be Detailed, Moderate, Basic")
        XCTAssertTrue(app.buttons["MODERATE"].exists)
        XCTAssertTrue(app.buttons["BASIC"].exists)
        // "this iPhone", "this iPad" or "this Mac": whichever the test runs on.
        let recommended = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'the level for this '")).firstMatch
        for _ in 0..<3 where !recommended.isHittable { app.swipeUp() }
        XCTAssertTrue(recommended.exists, "the footer should recommend a level for this device")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "graphics-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Bike & sensors is in Settings too, and the choices say which one is chosen.
    func testSettingsLeadToTheBike() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-sheet", "settings"]
        app.launch()
        let detailed = app.buttons["DETAILED"]
        let bike = app.descendants(matching: .any)["devicesRow"]
        XCTAssertTrue(bike.waitForExistence(timeout: 10), "near the top, with the rider")
        for _ in 0..<8 where !(detailed.exists && detailed.isHittable) { app.swipeUp() }
        detailed.tap()
        XCTAssertTrue(detailed.isSelected, "the level chosen is said to be")
        XCTAssertFalse(app.buttons["BASIC"].isSelected)
        for _ in 0..<8 where !bike.isHittable { app.swipeDown() }
        bike.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'Demo bike'")).firstMatch.waitForExistence(timeout: 5))
    }

    /// Settings > Credits names the map data's sources with their licences, as the licences ask.
    func testCreditsNameTheMapData() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-sheet", "settings"]
        app.launch()
        let credits = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Credits'")).firstMatch
        for _ in 0..<10 where !credits.isHittable { app.swipeUp() }
        XCTAssertTrue(credits.waitForExistence(timeout: 10), "Settings ends with About > Credits")
        credits.tap()
        let osm = app.descendants(matching: .any)["credit-OpenStreetMap"]
        XCTAssertTrue(osm.waitForExistence(timeout: 5), "the credits page names OpenStreetMap")
        // The licence is a link of its own (to the licence's page), so it's an element beside the credit's text.
        let odbl = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'ODbL'")).firstMatch
        XCTAssertTrue(odbl.exists, "with its licence")
        XCTAssertTrue(app.descendants(matching: .any)["credit-Environment Agency LIDAR"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["credit-Kokoro"].exists || {
            app.swipeUp(); return app.descendants(matching: .any)["credit-Kokoro"].exists
        }())
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "credits"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
