import XCTest

/// Closing a ride once its world is on screen, and turning the device round mid-ride. Neither may crash the app, and
/// turning round mustn't build the whole world again beside the first.
@MainActor
final class RideTeardownUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launchWorkout(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-workout", "tabata-30"] + extra
        app.launch()
        return app
    }

    /// The world has finished building: the loading screen has gone.
    private func waitForWorld(_ app: XCUIApplication) {
        let pause = app.buttons["pauseRide"]
        XCTAssertTrue(pause.waitForExistence(timeout: 60), "the ride never started")
        let loading = app.descendants(matching: .any)["worldLoading"]
        XCTAssertTrue(loading.waitForNonExistence(timeout: 120), "the world never finished building")
        sleep(4)   // a few seconds of riding, so the world has rendered and streamed
    }

    /// Pauses the ride and ends it: PAUSE, END RIDE, then the dialog's End ride. With the world still streaming in
    /// on the main thread, a tap can land while the pause screen or its dialog is still on its way and be lost: each
    /// step is tapped again until the next one shows.
    private func endRide(_ app: XCUIApplication) {
        let pause = app.buttons["pauseRide"], end = app.buttons["endRide"], close = app.buttons["End ride"]
        XCTAssertTrue(pause.waitForExistence(timeout: 20), "the ride has no pause button")
        for _ in 0..<3 where !end.exists {
            if pause.exists, pause.isHittable { pause.tap() }
            _ = end.waitForExistence(timeout: 8)
        }
        XCTAssertTrue(end.exists, "the pause screen never showed")
        for _ in 0..<3 where !close.exists {
            if end.exists, end.isHittable { end.tap() }
            _ = close.waitForExistence(timeout: 8)
        }
        XCTAssertTrue(close.exists, "the end-ride dialog never showed")
        close.tap()
    }

    /// Pause, end, and close the ride (on the demo bike, a ride under a minute is discarded, as "Discard ride" does).
    func testPausingAndEndingARideOnceTheWorldIsUpDoesNotCrash() {
        let app = launchWorkout()
        waitForWorld(app)
        endRide(app)
        sleep(6)
        XCTAssertEqual(app.state, .runningForeground, "the app went down closing the ride")
        XCTAssertFalse(app.buttons["pauseRide"].exists, "the ride didn't close")
        // And again, to be sure the second ride's world closes as cleanly as the first.
        app.terminate()
        let again = launchWorkout()
        waitForWorld(again)
        endRide(again)
        sleep(6)
        XCTAssertEqual(again.state, .runningForeground, "the app went down closing the second ride")
    }

    /// Turning round keeps the same world (no loading screen) and the app keeps running.
    func testTurningRoundMidRideKeepsTheWorld() {
        let app = launchWorkout()
        waitForWorld(app)
        let loading = app.descendants(matching: .any)["worldLoading"]
        for o in [UIDeviceOrientation.landscapeLeft, .portrait, .landscapeRight, .portrait, .landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = o
            sleep(1)
            XCTAssertFalse(loading.exists, "turning to orientation \(o.rawValue) built the world again")
            sleep(3)
            XCTAssertEqual(app.state, .runningForeground, "the app went down turning to orientation \(o.rawValue)")
        }
        endRide(app)
        sleep(6)
        XCTAssertEqual(app.state, .runningForeground, "the app went down closing the ride after turning round")
    }
}
