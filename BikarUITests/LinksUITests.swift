import XCTest

/// Settings › Sharing: intervals.icu (played by the app's recorded stand-in, `-bikar-test-intervals`, never a real
/// account) and Apple Health. `TEST_RUNNER_BIKAR_LINKS_SHOTS=<folder>` keeps the screenshots there too, and
/// `TEST_RUNNER_BIKAR_LINKS_ALLOW_HEALTH=1` says yes on Health's sheet (it stays yes on that simulator).
final class LinksUITests: XCTestCase {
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

    func testIntervalsConnectsAndFetchesPlannedWorkouts() {
        let app = launch(["-bikar-test-intervals"])
        let row = app.buttons["intervalsRow"]
        scrollTo(row, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Settings › Sharing has an intervals.icu row")
        shot(app, "settings-sharing")
        row.tap()

        // Connected from an earlier run: start again from the form.
        if app.descendants(matching: .any)["intervalsConnected"].waitForExistence(timeout: 2) {
            let disconnect = app.buttons["Disconnect intervals.icu"]
            scrollTo(disconnect, in: app)
            disconnect.tap()
        }
        let athlete = app.textFields["intervalsAthlete"]
        XCTAssertTrue(athlete.waitForExistence(timeout: 5))
        shot(app, "intervals-form")
        athlete.tap()
        athlete.typeText("i123456")
        let key = app.secureTextFields["intervalsKey"]
        key.tap()
        key.typeText("not-a-real-key-123456")
        let connect = app.buttons["intervalsConnect"]
        scrollTo(connect, in: app)
        connect.tap()

        let connected = app.descendants(matching: .any)["intervalsConnected"]
        XCTAssertTrue(connected.waitForExistence(timeout: 10), "the recorded intervals.icu accepts the key")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Test Rider'")).firstMatch.exists)
        let fetch = app.buttons["intervalsFetch"]
        scrollTo(fetch, in: app)
        fetch.tap()
        let openers = app.descendants(matching: .any)["planned-icu-9001"]
        XCTAssertTrue(openers.waitForExistence(timeout: 10), "the calendar's workouts are listed")
        XCTAssertTrue(app.descendants(matching: .any)["planned-icu-9002"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["planned-icu-9003"].exists, "a run isn't a bike workout")
        shot(app, "intervals-connected")
        scrollTo(app.descendants(matching: .any)["planned-icu-9002"], in: app)
        shot(app, "intervals-planned")

        // Leave the simulator as it was: no key, no fetched workouts.
        let disconnect = app.buttons["Disconnect intervals.icu"]
        scrollTo(disconnect, in: app)
        disconnect.tap()
        XCTAssertTrue(app.textFields["intervalsAthlete"].waitForExistence(timeout: 5))
    }

    func testAWrongIntervalsKeySaysSo() throws {
        let app = launch(["-bikar-test-intervals"])
        let row = app.buttons["intervalsRow"]
        scrollTo(row, in: app)
        row.tap()
        let athlete = app.textFields["intervalsAthlete"]
        guard athlete.waitForExistence(timeout: 5) else { throw XCTSkip("connected from another run") }
        athlete.tap()
        athlete.typeText("i999")
        let key = app.secureTextFields["intervalsKey"]
        key.tap()
        key.typeText("not-a-real-key-123456")
        app.buttons["intervalsConnect"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["serviceError"].waitForExistence(timeout: 10), "an unknown athlete is an error, not a connection")
        XCTAssertFalse(app.descendants(matching: .any)["intervalsConnected"].exists)
    }

    /// A saved ride's results: upload to the recorded intervals.icu, save to Health where it's allowed, and Export ride's
    /// share sheet. Needs a saved ride in history (a simulator with one), so it skips on a fresh one.
    func testResultsSendTheRideAndExportIt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-mute", "-bikar-demo", "-bikar-language", "en", "-bikar-sheet", "history", "-bikar-test-intervals"]
        app.launch()
        let ride = app.cells.firstMatch
        guard ride.waitForExistence(timeout: 10),
              !app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No rides yet'")).firstMatch.exists else { throw XCTSkip("no saved ride in history") }
        ride.tap()
        let export = app.buttons["exportFIT"]
        scrollTo(export, in: app)
        XCTAssertTrue(export.waitForExistence(timeout: 10), "a saved ride can be exported as a .fit file")
        shot(app, "results-share")

        let connectRow = app.buttons["intervalsConnectRow"]
        if connectRow.exists {
            connectRow.tap()
            let athlete = app.textFields["intervalsAthlete"]
            XCTAssertTrue(athlete.waitForExistence(timeout: 5))
            athlete.tap(); athlete.typeText("i123456")
            let key = app.secureTextFields["intervalsKey"]
            key.tap(); key.typeText("not-a-real-key-123456")
            app.buttons["intervalsConnect"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["intervalsConnected"].waitForExistence(timeout: 10))
            app.navigationBars.buttons.firstMatch.tap()
        }
        let upload = app.buttons["intervalsUpload"]
        scrollTo(upload, in: app)
        if upload.exists { upload.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["intervalsDone"].waitForExistence(timeout: 10), "uploaded: the row links to the activity")
        let save = app.buttons["healthSave"]
        if save.exists {
            save.tap()
            XCTAssertTrue(app.descendants(matching: .any)["healthDone"].waitForExistence(timeout: 15), "saved to Health")
        }
        scrollTo(export, in: app)
        shot(app, "results-share-sent")
        export.tap()
        sleep(2)
        shot(app, "export-share-sheet")

        // Leave the simulator as it was: no intervals.icu key.
        app.terminate()
        app.launchArguments = ["-bikar-mute", "-bikar-demo", "-bikar-language", "en", "-bikar-sheet", "settings", "-bikar-test-intervals"]
        app.launch()
        let row = app.buttons["intervalsRow"]
        scrollTo(row, in: app)
        row.tap()
        let disconnect = app.buttons["Disconnect intervals.icu"]
        scrollTo(disconnect, in: app)
        if disconnect.exists { disconnect.tap() }
    }

    func testHealthPageAndWeightOffer() throws {
        let app = launch(["-bikar-test-health-weight", "72.5"])
        let row = app.buttons["healthRow"]
        scrollTo(row, in: app)
        guard row.waitForExistence(timeout: 10) else { throw XCTSkip("no Health on this device") }
        // Health's weight, offered at the top of Settings.
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        XCTAssertTrue(app.buttons["healthWeightUse"].waitForExistence(timeout: 5), "Health's weight is offered to the profile")
        shot(app, "settings-weight-offer")
        scrollTo(row, in: app)
        row.tap()
        let connect = app.buttons["healthConnect"], autoSave = app.switches["healthAutoSave"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5) || autoSave.exists, "the Apple Health page opens")
        shot(app, "health-page")
        if connect.exists, ProcessInfo.processInfo.environment["BIKAR_LINKS_ALLOW_HEALTH"] == "1" {
            connect.tap()
            let all = app.descendants(matching: .any)["Turn On All"]
            if all.waitForExistence(timeout: 10) {
                shot(app, "health-sheet")
                all.tap()
                app.buttons["Allow"].tap()
                // An iPad not syncing Health through iCloud (a simulator) says so first.
                let notNow = app.buttons["Not Now"]
                if notNow.waitForExistence(timeout: 5) { notNow.tap() }
            }
            XCTAssertTrue(autoSave.waitForExistence(timeout: 10), "allowed: the page says rides go to Health")
            shot(app, "health-connected")
        }
        // Not now: that reading isn't offered again (the profile keeps its weight).
        let notNow = app.buttons["healthWeightDecline"]
        scrollTo(notNow, in: app)
        XCTAssertTrue(notNow.exists, "the offer is on the Health page too")
        notNow.tap()
        XCTAssertFalse(app.buttons["healthWeightUse"].waitForExistence(timeout: 2), "declined, it goes")
    }
}
