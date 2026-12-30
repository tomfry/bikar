import XCTest

/// Racing friends on a map of your own (AGENTS.md, "Sharing it"): a private race on Inferno Run (one of the maps that
/// come with Bikar, under Your maps), shared, and its link opened and joined; then the same link on a device
/// that hasn't got the map (`-bikar-no-bundled-maps`), which downloads it (in test builds, `-bikar-test-map-download`
/// serves the app's own copy of the file, so nothing goes online), checks it, asks (saying Bikar has checked it: Inferno Run is signed by the
/// maintainer; an unsigned map shows `CustomMaps.warning` there instead), adds it and joins the pen. Each
/// step keeps a screenshot in the test results; with `TEST_RUNNER_BIKAR_SHOTS=<folder>` the PNGs are written there too.
final class CustomMapRaceUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Where the race's maker says friends can download the map (only ever served by the test flag).
    private let address = "https://maps.example.org/inferno-run.bikarwad"

    func testMakeShareAndJoinARaceOnAnAddedMap() throws {
        let app = XCUIApplication()
        let link = try makeRaceOnInfernoRun(app, share: true)

        // A friend's QR code: it holds the link the app opens, which lands on Join with the race in.
        app.buttons["done"].tap()
        app.open(appLink(link))
        let join = app.buttons["joinRace"]
        XCTAssertTrue(join.waitForExistence(timeout: 10), "the link lands on Join, with the map already here")
        screenshot(app, "race-map-4-join")
        join.swipeUpUntilHittable(in: app)
        join.tap()
        let ready = app.buttons["ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 30), "in the pen")
        screenshot(app, "race-map-5-pen")
        ready.tap()
        sleep(1)
        XCTAssertTrue(ready.label.uppercased().contains("READY"))
    }

    func testJoinARaceWhoseMapYouHaventGot() throws {
        var app = XCUIApplication()
        let link = try makeRaceOnInfernoRun(app, share: false)
        app.terminate()

        // A device without the map: no maps added, not even the ones that come with Bikar, and the download served from
        // the app's own copy.
        app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-mp", "-bikar-mp-name", "Ann", "-bikar-status", "off",
                               "-bikar-forget-maps", "-bikar-no-bundled-maps", "-bikar-test-map-download", "inferno-run.bikarwad"]
        app.launch()
        XCTAssertTrue(app.buttons["Private race with friends"].waitForExistence(timeout: 30))
        app.open(appLink(link))
        let get = app.buttons["getMap"]
        XCTAssertTrue(get.waitForExistence(timeout: 10), "the race's map isn't here: it offers to get it from where its maker said")
        XCTAssertTrue(get.label.uppercased().contains("MAPS.EXAMPLE.ORG"), "naming the host: \(get.label)")
        XCTAssertFalse(app.buttons["joinRace"].exists, "and there's no joining without it")
        screenshot(app, "race-map-6-needs-map")
        get.swipeUpUntilHittable(in: app)
        get.tap()

        // Downloaded and checked: who made it, how big, where from, and whether Bikar has checked it, before anything is
        // added. Inferno Run is signed with the maintainer's key, so it says so, and there's no unsigned-map warning.
        let add = app.buttons["Add map and join"]
        XCTAssertTrue(add.waitForExistence(timeout: 30), "it asks before adding the map")
        let checked = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Checked by Bikar")).firstMatch
        XCTAssertTrue(checked.exists, "saying Bikar has checked it (the example is signed by the maintainer)")
        let warning = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "hasn't been checked by Bikar")).firstMatch
        XCTAssertFalse(warning.exists, "and without the warning for a map Bikar hasn't checked")
        let details = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "from maps.example.org")).firstMatch
        XCTAssertTrue(details.exists, "and where it came from")
        screenshot(app, "race-map-7-add")
        add.tap()
        let ready = app.buttons["ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 30), "added, and into the pen")
        screenshot(app, "race-map-8-pen")
    }

    // MARK: Steps

    /// Chooses Inferno Run under Your maps (it comes with Bikar), then makes a race on it with a download address, and
    /// returns the race's web link (as the message carries it).
    private func makeRaceOnInfernoRun(_ app: XCUIApplication, share: Bool) throws -> String {
        // The map screen is on Solo's home screen: a new install, as far as maps go, has Inferno Run; choose it.
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-forget-maps",
                               "-bikar-mode", "justRide", "-bikar-map", "auto", "-bikar-mp-name", "Sam"]
        app.launch()
        let row = app.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        reveal(row, in: app)
        row.tap()
        let inferno = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map_inferno-run@")).firstMatch
        XCTAssertTrue(inferno.waitForExistence(timeout: 30), "Inferno Run, under Your maps")
        reveal(inferno, in: app)
        inferno.tap()
        app.buttons["done"].tap()
        // Inferno Run is signed by the maintainer, so its badge is "checked by Bikar" (MapCheckBadge).
        XCTAssertTrue(app.descendants(matching: .any)["mapChecked"].waitForExistence(timeout: 10), "chosen")
        app.terminate()

        // With others: a private race on it.
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-mp", "-bikar-mp-name", "Sam", "-bikar-status", "off"]
        app.launch()
        let open = app.buttons["Private race with friends"]
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.swipeUpUntilHittable(in: app)
        open.tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map_inferno-run@")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "your maps, beside Bikar's")
        reveal(tile, in: app)
        tile.tap()
        let field = app.textFields["mapDownload"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "where friends can download it")
        reveal(field, in: app)
        field.tap()
        field.typeText(address + "\n")
        screenshot(app, "race-map-1-make")
        let make = app.buttons["makeCode"]
        make.swipeUpUntilHittable(in: app)
        make.tap()
        let code = app.staticTexts["raceCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        let link = app.staticTexts["raceLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        let text = link.label
        XCTAssertTrue(text.hasPrefix("https://www.bikar.app/race?code="), text)
        XCTAssertTrue(text.contains("&map=") && text.contains("&get=https%3A%2F%2Fmaps.example.org"), "the map's ID and its address: \(text)")
        XCTAssertGreaterThan(code.label.filter { $0.isLetter || $0.isNumber }.count, 12, "the longer code: \(code.label)")
        reveal(code, in: app)
        screenshot(app, "race-map-2-code")

        if share {
            let button = app.buttons["shareRace"]
            button.swipeUpUntilHittable(in: app)
            button.tap()
            XCTAssertTrue(waitForShareSheet(app), "the share sheet comes up")
            screenshot(app, "race-map-3-share")
            closeShareSheet(app)
        }
        return text
    }

    /// The link the QR code holds: the web link's race, in the scheme the app opens.
    private func appLink(_ web: String) -> URL {
        // https://www.bikar.app/race?code=C&map=…&get=… → bikar://race/C?map=…&get=…
        var c = URLComponents(string: web)!
        let code = c.queryItems?.first { $0.name == "code" }?.value ?? ""
        let rest = (c.percentEncodedQuery ?? "").split(separator: "&").filter { !$0.hasPrefix("code=") }.joined(separator: "&")
        c = URLComponents(string: "bikar://race/\(code)")!
        if !rest.isEmpty { c.percentEncodedQuery = rest }
        return c.url!
    }

    private func waitForShareSheet(_ app: XCUIApplication) -> Bool {
        let candidates = [app.otherElements["ActivityListView"], app.navigationBars["UIActivityContentView"],
                          app.buttons["Copy"], app.cells["Copy"], app.buttons["Close"], app.buttons["AirDrop"]]
        for _ in 0..<20 {
            if candidates.contains(where: { $0.exists }) { return true }
            usleep(500_000)
        }
        return false
    }

    private func closeShareSheet(_ app: XCUIApplication) {
        for close in [app.buttons["Close"], app.navigationBars.buttons["Close"]] where close.exists {
            close.tap()
            sleep(1)
            return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        sleep(1)
    }

    /// Scrolls until the element is in the screen's middle part, clear of the page's header and the floating buttons.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            let f = element.frame, h = app.frame.height
            if element.exists, f.minY > h * 0.18, f.maxY < h * 0.72 { return }
            let down = f.maxY >= h * 0.72
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.7 : 0.4))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.4 : 0.7)))
        }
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
