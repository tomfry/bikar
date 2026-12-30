import XCTest

/// The ride's resistance controls. ERG shows Harder and Easier and no gear (it isn't known there); GEARS swaps them for the gear
/// buttons, which shift; back to ERG brings Harder and Easier back. In a race there's no Harder or Easier (the effort
/// is yours to give), but GEARS is there.
final class RideControlsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-solo", "-bikar-mode", mode, "-bikar-skip", "1500", "-bikar-landscape"]
        app.launch()
        return app
    }

    private func readout(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["gearReadout"] }

    /// Into ERG or GEARS: the switch where there's room, the one pill where it's tight (a phone in landscape).
    private func set(_ app: XCUIApplication, gears: Bool) {
        let half = app.buttons[gears ? "modeGears" : "modeERG"]
        if half.exists { half.tap(); return }
        let pill = app.buttons["resistancePill"]
        XCTAssertTrue(pill.exists, "the ERG/GEARS switch or pill")
        if pill.label.hasPrefix(gears ? "Gears" : "ERG") == false { pill.tap() }
    }

    private func modeControl(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["modeERG"].exists ? app.buttons["modeERG"] : app.buttons["resistancePill"]
    }

    func testErgThenGearsThenErg() {
        let app = launch("justRide")
        XCTAssertTrue(app.buttons["pauseRide"].waitForExistence(timeout: 30))
        sleep(2)
        XCTAssertTrue(modeControl(app).exists, "the ERG | GEARS switch should show on the demo bike")
        // The choice is kept between rides: start from ERG.
        set(app, gears: false)
        let harder = app.buttons["intensityHarder"]
        XCTAssertTrue(harder.waitForExistence(timeout: 5), "ERG has Harder")
        XCTAssertTrue(app.buttons["intensityEasier"].exists, "and Easier")
        XCTAssertFalse(readout(app).exists, "and no gear on show: in ERG it isn't known, so it isn't guessed")
        XCTAssertFalse(app.buttons["gearUp"].exists, "but no gear buttons")
        harder.tap()
        XCTAssertTrue(app.buttons["ergBias"].waitForExistence(timeout: 3), "Harder moves the watts")
        attach(app, "erg")

        set(app, gears: true)
        let up = app.buttons["gearUp"]
        XCTAssertTrue(up.waitForExistence(timeout: 5), "GEARS brings up the gear buttons")
        XCTAssertTrue(app.buttons["gearDown"].exists)
        XCTAssertFalse(harder.exists, "and puts Harder and Easier away")
        let shown = { self.readout(app).exists ? self.readout(app).label : app.buttons["resistancePill"].label }
        let before = shown()
        up.tap()
        XCTAssertNotEqual(shown(), before, "Gear up shifts: \(before) → \(shown())")
        attach(app, "gears")

        set(app, gears: false)
        XCTAssertTrue(harder.waitForExistence(timeout: 5), "back to ERG brings Harder back")
        XCTAssertFalse(up.exists)
    }

    func testARaceHasGearsButNoHarderOrEasier() {
        let app = launch("race")
        XCTAssertTrue(app.buttons["pauseRide"].waitForExistence(timeout: 30))
        sleep(3)
        XCTAssertTrue(modeControl(app).exists, "GEARS in a race")
        set(app, gears: false)
        XCTAssertFalse(app.buttons["intensityHarder"].exists, "no Harder in a race")
        XCTAssertFalse(app.buttons["intensityEasier"].exists, "no Easier in a race")
        attach(app, "race")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
