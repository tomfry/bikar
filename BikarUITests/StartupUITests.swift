import XCTest

/// The startup screen (Packages/BikarApp/Sources/BikarApp/App/Startup.swift), which a launch with test flags skips
/// unless `-bikar-startup` asks for it: it gives way to a home screen you can use, and the welcome from bikar.app's
/// status file comes after it, never over it.
final class StartupUITests: XCTestCase {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-startup", "-bikar-demo", "-bikar-solo"] + extra
        app.launch()
        return app
    }

    /// It fades into the home screen well within its cap (5 s), and leaves nothing over it.
    func testGivesWayToTheHomeScreen() throws {
        let app = launch(["-bikar-status", "off"])
        let start = app.buttons["startRide"]
        XCTAssertTrue(start.waitForExistence(timeout: 20), "the home screen should be built")
        XCTAssertTrue(app.descendants(matching: .any)["startupScreen"].waitForNonExistence(timeout: 8),
                      "the startup screen should have gone")
        XCTAssertTrue(start.isHittable, "nothing should be left over the home screen")
    }

    /// A welcome found while the startup screen is up waits for it to go.
    func testWelcomeComesAfterIt() throws {
        let file = Self.repo.appendingPathComponent("BikarUITests/Fixtures/status.json").path
        let app = launch(["-bikar-status", file, "-bikar-app-version", "1.0", "-bikar-status-reset"])
        let card = app.descendants(matching: .any)["welcomeMessage"]
        XCTAssertTrue(card.waitForExistence(timeout: 20), "the welcome should show")
        XCTAssertFalse(app.descendants(matching: .any)["startupScreen"].exists, "the welcome should come after the startup screen")
        app.buttons["Let's ride"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
    }
}
