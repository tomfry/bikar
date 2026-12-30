import XCTest

/// Settings › Sharing › TrainingPeaks, played by the app's recorded stand-in (`-bikar-test-trainingpeaks`: Bikar's sign-in
/// helper and TrainingPeaks' sandbox with a made-up partner app, never a real account, offered without a status file).
/// `TEST_RUNNER_BIKAR_LINKS_SHOTS=<folder>` keeps the screenshots there too.
final class TrainingPeaksUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-mute", "-bikar-demo", "-bikar-language", "en", "-bikar-sheet", "settings"] + extra
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
        if let folder = ProcessInfo.processInfo.environment["BIKAR_LINKS_SHOTS"] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
    }

    private func scrollTo(_ e: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(e.exists && e.isHittable) { app.swipeUp() }
    }

    func testTrainingPeaksConnectsAndFetchesPlannedWorkouts() {
        let app = launch(["-bikar-test-trainingpeaks"])
        let row = app.buttons["trainingPeaksRow"]
        scrollTo(row, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Settings › Sharing has a TrainingPeaks row")
        shot(app, "tp-settings-sharing")
        row.tap()

        // Connected from an earlier run: start again.
        if app.descendants(matching: .any)["trainingPeaksConnected"].waitForExistence(timeout: 2) {
            let disconnect = app.buttons["Disconnect TrainingPeaks"]
            scrollTo(disconnect, in: app)
            disconnect.tap()
        }
        let connect = app.buttons["trainingPeaksConnect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        shot(app, "tp-connect")
        connect.tap()

        let connected = app.descendants(matching: .any)["trainingPeaksConnected"]
        XCTAssertTrue(connected.waitForExistence(timeout: 10), "the recorded TrainingPeaks signs in")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Test Rider'")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["trainingPeaksSandbox"].exists, "a sign-in on TrainingPeaks' sandbox says so")
        let fetch = app.buttons["trainingPeaksFetch"]
        scrollTo(fetch, in: app)
        fetch.tap()
        let openers = app.descendants(matching: .any)["planned-tp-3000000101"]
        XCTAssertTrue(openers.waitForExistence(timeout: 10), "the calendar's workouts are listed")
        XCTAssertTrue(app.descendants(matching: .any)["planned-tp-3000000102"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["planned-tp-3000000103"].exists, "a run isn't a bike workout")
        XCTAssertTrue(app.descendants(matching: .any)["trainingPeaksFetchNote"].exists, "what was left out is said")
        shot(app, "tp-connected")
        scrollTo(app.descendants(matching: .any)["planned-tp-3000000102"], in: app)
        shot(app, "tp-planned")

        // Leave the simulator as it was: signed out, no fetched workouts.
        let disconnect = app.buttons["Disconnect TrainingPeaks"]
        scrollTo(disconnect, in: app)
        disconnect.tap()
        XCTAssertTrue(app.buttons["trainingPeaksConnect"].waitForExistence(timeout: 5))
    }

    /// Without the stand-in, TrainingPeaks is offered only while the status file names Bikar's sign-in helper
    /// (`helpers.trainingpeaks`); until it does, the page says it isn't available yet rather than offering to connect.
    func testWithoutTheHelperItSaysItIsntAvailableYet() throws {
        let app = launch()
        let row = app.buttons["trainingPeaksRow"]
        scrollTo(row, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        guard row.label.contains("Not available yet") else { throw XCTSkip("the status file names TrainingPeaks' sign-in helper") }
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["trainingPeaksUnavailable"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["trainingPeaksConnect"].exists)
        shot(app, "tp-unavailable")
    }
}
