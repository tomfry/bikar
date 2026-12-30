import XCTest

/// The status file's three states on the home screen, read from a local file with `-bikar-status <path>`
/// (docs/status-file.md): the welcome, "Update available" and the update that's required.
///
/// Each keeps a screenshot in the test results. To have the PNGs written to a folder as well:
///
///     TEST_RUNNER_BIKAR_SHOTS=/tmp/status xcodebuild test … -only-testing:BikarUITests/AppStatusUITests
final class AppStatusUITests: XCTestCase {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    override func setUp() { continueAfterFailure = false }

    /// The simulator is an iPhone or an iPad: each has the same TestFlight link ("Open TestFlight"). A device with no
    /// link gets no update message at all (docs/status-file.md), so both need one here.
    private func statusFile(latest: String, minimum: String, whatsNew: [String]) throws -> String {
        let json = """
        {"format": "bikar-status", "version": 1,
         "latest": \(latest), "minimum": \(minimum),
         "whatsNew": [\(whatsNew.map { "\"\($0)\"" }.joined(separator: ", "))],
         "devices": {"iphone": {"download": "https://testflight.apple.com/join/EXAMPLE"}, "ipad": {"download": "https://testflight.apple.com/join/EXAMPLE"},
                     "mac": {"download": "https://www.bikar.app/hubfs/bikar/downloads/Bikar-1.0-mac.dmg"}}}
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("status-\(UUID().uuidString).json")
        try Data(json.utf8).write(to: url)
        return url.path
    }

    private func launch(status path: String, version: String, build: String = "1", reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", path, "-bikar-app-version", version, "-bikar-app-build", build]
            + (reset ? ["-bikar-status-reset"] : [])
        app.launch()
        return app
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

    /// The welcome in the file for bikar.app, on a build that's up to date: shown once, then never again.
    func testWelcome() throws {
        let file = Self.repo.appendingPathComponent("BikarUITests/Fixtures/status.json").path
        let app = launch(status: file, version: "1.0")
        let card = app.descendants(matching: .any)["welcomeMessage"]
        XCTAssertTrue(card.waitForExistence(timeout: 20), "the welcome should show on the home screen")
        XCTAssertTrue(app.staticTexts["WELCOME TO BIKAR"].exists)
        XCTAssertTrue(app.buttons["Let's ride"].exists)
        XCTAssertTrue(app.buttons["Getting started"].exists, "the welcome's link")
        XCTAssertFalse(app.buttons["Later"].exists, "1.0 is up to date: no update notice")
        XCTAssertFalse(app.descendants(matching: .any)["updateRequired"].exists)
        screenshot(app, "status-welcome")
        app.buttons["Let's ride"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startRide"].waitForExistence(timeout: 5) && app.buttons["startRide"].isHittable)

        // Once per message: the next launch goes straight to the home screen.
        app.terminate()
        let again = launch(status: file, version: "1.0", reset: false)
        XCTAssertTrue(again.buttons["startRide"].waitForExistence(timeout: 20))
        sleep(4)
        XCTAssertFalse(again.descendants(matching: .any)["welcomeMessage"].exists, "a welcome shown once shouldn't come back")
    }

    /// Behind the latest version: a notice with what's new, a download button and Later, once per version.
    func testUpdateAvailable() throws {
        let file = try statusFile(latest: #"{"version": "1.2", "build": 7}"#, minimum: #""1.0""#,
                                  whatsNew: ["The Tour of Velora: a 15th map", "Add your own workouts as JSON files"])
        let app = launch(status: file, version: "1.1", build: "4")
        let card = app.descendants(matching: .any)["updateAvailable"]
        XCTAssertTrue(card.waitForExistence(timeout: 20), "behind the latest, the update notice should show")
        XCTAssertTrue(app.staticTexts["Bikar 1.2 is out. You have 1.1."].exists)
        XCTAssertTrue(app.staticTexts["The Tour of Velora: a 15th map"].exists, "what's new")
        XCTAssertTrue(app.buttons["Open TestFlight"].exists, "the device's download button")
        XCTAssertTrue(app.buttons["Later"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["welcomeMessage"].exists, "this file has no welcome")
        screenshot(app, "status-update-available")
        app.buttons["Later"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))

        // Closed for 1.2: not offered again at the next launch.
        app.terminate()
        let again = launch(status: file, version: "1.1", build: "4", reset: false)
        XCTAssertTrue(again.buttons["startRide"].waitForExistence(timeout: 20))
        sleep(4)
        XCTAssertFalse(again.descendants(matching: .any)["updateAvailable"].exists, "once per version")
    }

    /// Below the minimum: the whole screen asks for the update, with the download button and Check again, and
    /// nothing closes it.
    func testUpdateRequired() throws {
        let file = try statusFile(latest: #"{"version": "1.2", "build": 7}"#, minimum: #""1.1""#,
                                  whatsNew: ["Races need 1.1 or later to stay fair"])
        let app = launch(status: file, version: "1.0", build: "3")
        let screen = app.descendants(matching: .any)["updateRequired"]
        XCTAssertTrue(screen.waitForExistence(timeout: 20), "below the minimum, the update screen should show")
        XCTAssertTrue(app.staticTexts["PLEASE UPDATE TO KEEP RIDING"].exists)
        XCTAssertTrue(app.buttons["Open TestFlight"].exists, "the device's download button")
        XCTAssertTrue(app.buttons["Check again"].exists)
        XCTAssertFalse(app.buttons["Later"].exists, "it can't be put off")
        let start = app.buttons["startRide"]
        XCTAssertFalse(start.exists && start.isHittable, "the home screen is covered")
        screenshot(app, "status-update-required")

        // Tapping around and checking again (the file hasn't changed) leaves it in place.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        app.buttons["Check again"].tap()
        sleep(2)
        XCTAssertTrue(screen.exists, "nothing dismisses the update screen")
        XCTAssertFalse(app.descendants(matching: .any)["welcomeMessage"].exists)
    }
}
