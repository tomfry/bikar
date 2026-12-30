import XCTest

/// The camera button cycles the views, and says so.
final class CameraUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCameraButtonCyclesViews() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-course", "flat", "-bikar-skip", "3000"]
        app.launch()
        let button = app.buttons["cameraMode"]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "camera button should appear once the world is ready")
        for expected in ["CAMERA · FRONT", "CAMERA · SIDE", "CAMERA · ABOVE", "CAMERA · CHASE"] {
            button.tap()
            let toast = app.staticTexts[expected]
            XCTAssertTrue(toast.waitForExistence(timeout: 4), "expected \(expected), button says '\(button.label)'")
            // Let the notice go before the next tap: a tap landing as it animates away is lost.
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: toast)
            _ = XCTWaiter().wait(for: [gone], timeout: 8)
            sleep(1)
        }
        XCTAssertTrue(app.buttons["pauseRide"].exists)
    }

    /// Pressed again and again, the camera's notice says only the view it's on: one notice, changed each time, never a stack.
    func testCameraNoticesReplaceEachOther() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-autoride", "-bikar-course", "flat", "-bikar-skip", "3000"]
        app.launch()
        let button = app.buttons["cameraMode"]
        XCTAssertTrue(button.waitForExistence(timeout: 60), "camera button should appear once the world is ready")
        let notices = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "CAMERA ·"))
        // A rider's chat bubble can come up over the camera button (its × where the button is): closed first.
        let closeChat = app.buttons["Close message"]
        for expected in ["CAMERA · FRONT", "CAMERA · SIDE", "CAMERA · ABOVE"] {
            if closeChat.exists { closeChat.tap() }
            let before = button.label
            button.tap()
            // The bubble came up in between and took the tap: again, once it's closed.
            if !app.staticTexts[expected].waitForExistence(timeout: 4), button.label == before {
                if closeChat.exists { closeChat.tap() }
                button.tap()
            }
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 4), "expected \(expected)")
            XCTAssertEqual(notices.count, 1, "one camera notice on screen, not \(notices.count)")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "camera-notice"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
