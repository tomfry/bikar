import XCTest

/// A private race from start to the pen: make one, open its link (as a friend's QR code would), join, and press Ready.
final class PrivateRaceUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testMakeShareJoinAndGetReady() throws {
        let app = XCUIApplication()
        // A name given, as the other with-others tests do: on a fresh install the app asks for one first ("Your rider",
        // flags and a name box), and that sheet covers the button.
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-mp", "-bikar-mp-name", "Sam"]
        app.launch()
        let open = app.buttons["Private race with friends"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "the button on the with-others home screen")
        // On a phone it's below the fold, under the floating ride button at the foot of the screen: up into view first.
        open.swipeUpUntilHittable(in: app)
        open.tap()
        XCTAssertTrue(app.staticTexts["page-Private race"].waitForExistence(timeout: 20), "a full page")
        XCTAssertTrue(app.descendants(matching: .any)["mapPreview"].exists, "with a preview of the map")
        shot(app, "1-make")
        let make = app.buttons["makeCode"]
        make.swipeUpUntilHittable(in: app)
        make.tap()
        let code = app.staticTexts["raceCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["QR code for the race"].exists)
        shot(app, "2-code")
        let text = code.label
        XCTAssertFalse(text.isEmpty)
        app.buttons["done"].tap()

        // A friend's QR code: the link opens the race, on Join, with the code in.
        app.open(URL(string: "bikar://race/\(text)")!)
        let join = app.buttons["joinRace"]
        XCTAssertTrue(join.waitForExistence(timeout: 8), "the link lands on Join")
        shot(app, "3-join")
        join.swipeUpUntilHittable(in: app)
        join.tap()

        // In the pen: Ready.
        let ready = app.buttons["ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 20), "the pen offers Ready")
        shot(app, "4-pen")
        ready.tap()
        sleep(1)
        shot(app, "5-ready")
        XCTAssertTrue(ready.label.uppercased().contains("READY"))
    }

    /// No bike yet: the page says so with the way to connect one, not a button that does nothing.
    func testJoiningWithoutABikeLeadsToConnectingOne() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-no-demo", "-bikar-mp", "-bikar-mp-name", "Sam"]
        app.launch()
        let open = app.buttons["Private race with friends"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.swipeUpUntilHittable(in: app)
        open.tap()
        let make = app.buttons["makeCode"]
        XCTAssertTrue(make.waitForExistence(timeout: 20))
        XCTAssertTrue(make.isHittable, "a race as it stands is one tap away, with no scrolling")
        make.tap()
        let join = app.buttons["joinNow"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        join.swipeUpUntilHittable(in: app)
        XCTAssertTrue(join.label.uppercased().contains("CONNECT YOUR BIKE"), join.label)
        join.tap()
        XCTAssertTrue(app.navigationBars["Bike & sensors"].waitForExistence(timeout: 10))
    }

    /// A friend's link opened in Solo, where the network is off: joining goes online (With others), or the rider would
    /// wait in the pen with nobody able to see them. Home afterwards is the With others screen.
    func testAFriendsLinkOpenedInSoloJoinsOnline() throws {
        // A code to open, made on the With others screen.
        var app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-mp", "-bikar-mp-name", "Sam"]
        app.launch()
        let open = app.buttons["Private race with friends"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.swipeUpUntilHittable(in: app)
        open.tap()
        let make = app.buttons["makeCode"]
        XCTAssertTrue(make.waitForExistence(timeout: 20))
        make.swipeUpUntilHittable(in: app)
        make.tap()
        let code = app.staticTexts["raceCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        let text = code.label
        XCTAssertFalse(text.isEmpty)
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-mp-name", "Sam"]
        app.launch()
        XCTAssertFalse(app.buttons["Private race with friends"].waitForExistence(timeout: 8), "Solo's home screen")
        app.open(URL(string: "bikar://race/\(text)")!)
        let join = app.buttons["joinRace"]
        XCTAssertTrue(join.waitForExistence(timeout: 8), "the link lands on Join, in Solo too")
        join.swipeUpUntilHittable(in: app)
        join.tap()
        XCTAssertTrue(app.buttons["ready"].waitForExistence(timeout: 20), "the pen")
        shot(app, "solo-link-pen")
        app.buttons["pauseRide"].tap()
        let end = app.buttons["endRide"]
        XCTAssertTrue(end.waitForExistence(timeout: 10))
        end.tap()
        let close = app.buttons["End ride"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(app.buttons["Private race with friends"].waitForExistence(timeout: 20),
                      "home on With others: joining went online")
    }
}

private extension XCUIElement {
    /// Scrolls the page up until this element can be tapped (a few swipes at most).
    func swipeUpUntilHittable(in app: XCUIApplication) {
        var n = 0
        while !isHittable && n < 6 {
            app.swipeUp()
            n += 1
        }
    }
}
