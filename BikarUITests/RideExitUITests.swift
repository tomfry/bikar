import XCTest

/// Drives the real app: start a demo ride, pause it (by hand or by stopping pedalling), and get out.
final class RideExitUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-skip", "3000"] + extra
        app.launch()
        return app
    }

    /// A real ride's results keep Share your ride (only the demo bike's lose it). Not on the demo bike: a simulator that
    /// has had it on keeps it on, so this skips there (it runs first on a fresh install).
    func testARealRidesResultsOfferSharing() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-autoride", "-bikar-skip", "3000"]
        app.launch()
        let pause = app.buttons["pauseRide"]
        XCTAssertTrue(pause.waitForExistence(timeout: 30))
        pause.tap()
        let end = app.buttons["endRide"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.tap()
        let save = app.buttons["End and save"]
        guard save.waitForExistence(timeout: 5) else { throw XCTSkip("the demo bike is on on this simulator") }
        save.tap()
        XCTAssertTrue(app.staticTexts["page-Results"].waitForExistence(timeout: 10), "results should show after saving")
        let notNow = app.buttons["Not this time"]
        if notNow.waitForExistence(timeout: 3) { notNow.tap() }
        let share = app.staticTexts["SHARE YOUR RIDE"]
        for _ in 0..<6 where !share.exists { app.swipeUp() }
        XCTAssertTrue(share.exists, "a saved ride's results offer Share your ride")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "results-real-share"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// These rides are on the demo bike, which never saves: ending one asks only "End ride" or "Keep riding".
    func testEndRideFromPauseScreen() {
        let app = launch()
        let pause = app.buttons["pauseRide"]
        XCTAssertTrue(pause.waitForExistence(timeout: 20))
        pause.tap()
        let end = app.buttons["endRide"]
        XCTAssertTrue(end.waitForExistence(timeout: 5), "pause screen should offer End ride")
        end.tap()
        let endIt = app.buttons["End ride"]
        XCTAssertTrue(endIt.waitForExistence(timeout: 5), "end-ride popup should appear")
        XCTAssertFalse(app.buttons["End and save"].exists, "a demo ride isn't offered saving")
        XCTAssertFalse(app.buttons["Discard ride"].exists, "nor discarding: it's never kept")
        endIt.tap()
        XCTAssertTrue(app.staticTexts["page-Results"].waitForExistence(timeout: 10), "results should show after saving")
        XCTAssertFalse(app.buttons["pauseRide"].exists, "ride screen should be gone")
        // The results are a full page, closed with its own Done.
        sleep(2)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "results"
        shot.lifetime = .keepAlways
        add(shot)
        // A demo ride is never saved, so its results have no Share your ride (Strava, intervals.icu, the file) at all.
        for _ in 0..<5 { app.swipeUp() }
        XCTAssertFalse(app.staticTexts["SHARE YOUR RIDE"].exists, "a demo ride's results have nothing to share")
        XCTAssertFalse(app.staticTexts["EXPORT RIDE"].exists)
        let bottom = XCTAttachment(screenshot: app.screenshot())
        bottom.name = "results-demo-bottom"
        bottom.lifetime = .keepAlways
        add(bottom)
        let done = app.buttons["done"]
        XCTAssertTrue(done.exists)
        done.tap()
        XCTAssertFalse(app.staticTexts["page-Results"].waitForExistence(timeout: 3), "Done closes the results")
    }

    func testKeepRidingFromPauseScreen() {
        let app = launch()
        let pause = app.buttons["pauseRide"]
        XCTAssertTrue(pause.waitForExistence(timeout: 20))
        // No × on the ride screen: pause, then end the ride.
        XCTAssertFalse(app.buttons["closeRide"].exists)
        pause.tap()
        let end = app.buttons["endRide"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.tap()
        let keep = app.buttons["Keep riding"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()
        XCTAssertFalse(app.buttons["End ride"].waitForExistence(timeout: 2), "the popup should close")
        XCTAssertTrue(pause.exists, "still riding")
    }

    /// Stopping pedalling brings no pause screen: the rider brakes, puts a foot down and waits. The pause button
    /// still ends the ride.
    func testEndRideWhenAutoPaused() {
        let app = launch(["-bikar-demo-idle"])
        let pause = app.buttons["pauseRide"]
        XCTAssertTrue(pause.waitForExistence(timeout: 20))
        let end = app.buttons["endRide"]
        XCTAssertFalse(end.waitForExistence(timeout: 18), "stopping pedalling shouldn't bring up the pause screen")
        XCTAssertTrue(pause.exists, "the ride screen should stay up while you're stopped")
        pause.tap()
        XCTAssertTrue(end.waitForExistence(timeout: 5), "the pause button should still offer End ride")
        end.tap()
        let endIt = app.buttons["End ride"]
        XCTAssertTrue(endIt.waitForExistence(timeout: 5))
        endIt.tap()
        XCTAssertTrue(app.staticTexts["page-Results"].waitForExistence(timeout: 10))
    }

    /// Nothing is ridden behind the loading screen: the clock stays at 0:00 until the world shows, then runs.
    func testTheClockWaitsForTheWorld() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-map", "london"]
        app.launch()
        let loading = app.descendants(matching: .any)["worldLoading"]
        XCTAssertTrue(loading.waitForExistence(timeout: 30), "the ride opens on the loading screen")
        // The clock is one element with its label: its figure is the value.
        let zero = app.descendants(matching: .any).matching(NSPredicate(format: "value == '0:00' OR label == '0:00'")).firstMatch
        var looked = 0
        for _ in 0..<240 {
            // The clock first, then the loading screen: if that's still up, the clock was read behind it.
            let atZero = zero.exists
            guard loading.exists else { break }
            XCTAssertTrue(atZero, "the clock stays at 0:00 while the world is built")
            looked += 1
            usleep(500_000)
        }
        XCTAssertGreaterThan(looked, 2, "the loading screen was seen")
        XCTAssertTrue(loading.waitForNonExistence(timeout: 120), "the world never finished building")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "world-ready"
        shot.lifetime = .keepAlways
        add(shot)
        sleep(4)
        XCTAssertFalse(zero.exists, "the clock runs once the world shows")
    }
}
