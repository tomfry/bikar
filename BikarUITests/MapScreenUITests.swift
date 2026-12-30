import XCTest

/// Choose your map: the home screen's map row opens the map screen; a new install has Inferno Run and Box Hill under
/// Your maps (they come with Bikar, checked by Bikar), then one section to add a map file or make your own, with the
/// way to Bikar Maps' page; a solo ride then starts on Inferno Run. Each step keeps a screenshot in the test results;
/// to have the PNGs written to a folder as well:
///
///     TEST_RUNNER_BIKAR_SHOTS=/tmp/maps xcodebuild test … -only-testing:BikarUITests/MapScreenUITests
final class MapScreenUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Inferno Run's first route's tile under Your maps (`map_<route>@<12 hex>`), and Box Hill's.
    private func tile(_ route: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map_\(route)@")).firstMatch
    }

    func testAFreshInstallHasInfernoRunAndBoxHillUnderYourMaps() {
        let app = XCUIApplication()
        // No maps kept from before: as a new install, so the maps that come with Bikar are added; Auto chosen.
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-forget-maps",
                               "-bikar-mode", "justRide", "-bikar-map", "auto"]
        app.launch()

        let row = app.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30), "the home screen shows the chosen map in one row")
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-Choose your map"].waitForExistence(timeout: 10), "the map screen opens")
        XCTAssertTrue(app.buttons["world_velora"].waitForExistence(timeout: 5), "Bikar's own maps are on it, as the picker had them")
        XCTAssertTrue(app.buttons["map_auto"].waitForExistence(timeout: 5))
        screenshot(app, "maps-screen")

        // Your maps: Inferno Run and Box Hill, each with its card (its routes, the menu, delete), checked by Bikar.
        let inferno = tile("inferno-run", in: app), boxHill = tile("box-hill", in: app)
        XCTAssertTrue(inferno.waitForExistence(timeout: 30), "Inferno Run is under Your maps")
        XCTAssertTrue(boxHill.waitForExistence(timeout: 10), "and Box Hill")
        let cards = app.descendants(matching: .any).matching(identifier: "yourMap")
        XCTAssertEqual(cards.count, 4, "the four maps that come with Bikar")
        for card in cards.allElementsBoundByIndex {
            XCTAssertTrue(card.descendants(matching: .any)["mapChecked"].exists, "each checked by Bikar: \(card.label)")
        }
        XCTAssertEqual(app.buttons.matching(identifier: "deleteMap").count, 4)
        XCTAssertEqual(app.buttons.matching(identifier: "mapMenu").count, 4)
        reveal(boxHill, in: app)
        screenshot(app, "maps-your-maps")

        // One section to add a map file or make your own: no example card, and the way to Bikar Maps.
        XCTAssertFalse(app.buttons["rideExample"].exists || app.buttons["saveExample"].exists, "no example card")
        let link = app.buttons["bikarMapsLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Make maps on your Mac with Bikar Maps")
        reveal(link, in: app)
        XCTAssertTrue(app.buttons["addMapFile"].exists, "and Add a map file, in the same section")
        XCTAssertTrue(link.label.contains("Bikar Maps"), link.label)
        screenshot(app, "maps-add-or-make")

        // The link opens Bikar Maps' page in the browser, and Bikar is where it was when the rider comes back.
        link.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20) || app.wait(for: .runningBackground, timeout: 5),
                      "Bikar Maps' page opens in the browser")
        app.activate()
        XCTAssertTrue(link.waitForExistence(timeout: 10))

        // Ride Inferno Run: its tile chooses it, and the home screen's row says Bikar has checked it.
        reveal(inferno, in: app)
        inferno.tap()
        app.buttons["done"].tap()
        let chosen = app.buttons.matching(NSPredicate(format: "identifier == 'mapRow' AND label CONTAINS 'Inferno Run'")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 10), "Inferno Run is chosen")
        XCTAssertTrue(app.descendants(matching: .any)["mapChecked"].waitForExistence(timeout: 5), "checked by Bikar")
        screenshot(app, "maps-home-row")

        let start = app.buttons["startRide"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(app.buttons["pauseRide"].waitForExistence(timeout: 60), "a solo ride starts on it")
        sleep(25)
        screenshot(app, "maps-riding-inferno-run")
    }

    /// The same screen in another language (German, whose words run long; `TEST_RUNNER_BIKAR_MAPS_LANGUAGE` picks
    /// another): Your maps and the Add or make your own section, found by their identifiers.
    func testTheMapScreenInAnotherLanguage() {
        let language = ProcessInfo.processInfo.environment["BIKAR_MAPS_LANGUAGE"] ?? "de"
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", language, "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-forget-maps",
                               "-bikar-mode", "justRide", "-bikar-map", "auto", "-bikar-sheet", "maps"]
        app.launch()
        let boxHill = tile("box-hill", in: app)
        XCTAssertTrue(boxHill.waitForExistence(timeout: 30), "Your maps, with the maps that come with Bikar")
        reveal(boxHill, in: app)
        screenshot(app, "maps-your-maps-\(language)")
        let link = app.buttons["bikarMapsLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        reveal(link, in: app)
        XCTAssertTrue(link.isHittable)
        XCTAssertTrue(app.buttons["addMapFile"].isHittable)
        screenshot(app, "maps-add-or-make-\(language)")
    }

    /// Rides Inferno Run (as the first test leaves it: chosen, on its first route) from the
    /// spots of its lap (Content/community/maps/inferno-run/tools/make_scenery.py's PLAN; its other routes, the Reactor
    /// Ring and the Ashfall Ascent, aren't ridden here), a screenshot at each: the start in the outpost's yard, the
    /// blast door into the base, the Control Deck, the Slime Hall, the Gate Room, then in Hell the Molten Stair, Cinder
    /// Crest and the Hall of Pillars, and the Return Ramp back to the outpost. Each is a fresh launch that
    /// fast-forwards to its spot (`-bikar-skip`, metres round the 8.1 km lap), with the HUD at its smallest. Runs after
    /// `testAFreshInstallHasInfernoRunAndBoxHillUnderYourMaps` (in name order), which chooses the map; on its own it
    /// chooses it first, under Your maps.
    func testRideInfernoRunsSpots() {
        let chooser = XCUIApplication()
        chooser.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-mode", "justRide"]
        chooser.launch()
        let row = chooser.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        if !row.label.contains("Inferno Run") {
            reveal(row, in: chooser)
            row.tap()
            let inferno = tile("inferno-run", in: chooser)
            XCTAssertTrue(inferno.waitForExistence(timeout: 30), "Inferno Run is under Your maps")
            reveal(inferno, in: chooser)
            inferno.tap()
            chooser.buttons["done"].tap()
            XCTAssertTrue(chooser.descendants(matching: .any)["mapChecked"].waitForExistence(timeout: 10), "Inferno Run is chosen (checked by Bikar)")
        }
        chooser.terminate()
        // Where each starts, and how long it's ridden before the picture (the demo bike rides on: fast down to the Hall
        // of Pillars and the Return Ramp, slowly up the Molten Stair). The base: the blast door at 292 m, the
        // Control Deck 567–850, the Slime Hall 1,742–2,123, the gate at 2,431.
        let spots: [(name: String, metres: Int, wait: UInt32)] = [
            ("start", 0, 10), ("blast-door", 150, 10), ("control-deck", 600, 12), ("slime-hall", 1800, 12),
            ("gate-room", 2250, 10), ("molten-stair", 3880, 22), ("cinder-crest", 5080, 22), ("hall-of-pillars", 6330, 22),
            ("return-ramp", 7450, 14),
        ]
        for spot in spots {
            let app = XCUIApplication()
            app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-mode", "justRide",
                                   "-bikar-autoride", "-bikar-skip", "\(spot.metres)", "-bikar.hud.minimal", "YES"]
            app.launch()
            XCTAssertTrue(app.buttons["pauseRide"].waitForExistence(timeout: 90), "a ride starts on Inferno Run (\(spot.name))")
            // The world built round the spot, and a few seconds ridden.
            sleep(spot.wait)
            screenshot(app, "inferno-run-\(spot.name)")
            app.terminate()
        }
    }

    /// Hide this map (AGENTS.md, "Hidden maps"): Inferno Run, under Your maps as it comes with Bikar, is hidden from
    /// its card's menu and is gone (and not added again at the next launch); Settings lists it under Hidden maps, and
    /// Unhide brings it back under Your maps. Starts afresh (`-bikar-forget-maps`) and leaves nothing hidden behind;
    /// runs between the two tests that ride (in name order).
    func testHideInfernoRunAndBringItBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-forget-maps",
                               "-bikar-mode", "justRide", "-bikar-map", "auto"]
        app.launch()
        let row = app.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        reveal(row, in: app)
        row.tap()

        // Under Your maps, its card's menu: Hide this map.
        let inferno = tile("inferno-run", in: app)
        XCTAssertTrue(inferno.waitForExistence(timeout: 30), "Inferno Run is under Your maps")
        let menu = app.buttons.matching(NSPredicate(format: "identifier == 'mapMenu' AND label CONTAINS 'Inferno Run'")).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "its card has a menu")
        reveal(menu, in: app)

        // Report this map: why, then the email (which the simulator has no app for), then whether to hide it too.
        menu.tap()
        let report = app.buttons["Report this map"]
        XCTAssertTrue(report.waitForExistence(timeout: 5), "the menu reports")
        report.tap()
        let broken = app.buttons["Broken"]
        XCTAssertTrue(broken.waitForExistence(timeout: 5), "a report says why")
        XCTAssertTrue(app.buttons["Offensive pictures or text"].exists && app.buttons["Copied from elsewhere"].exists)
        screenshot(app, "maps-report-why")
        broken.tap()
        if app.wait(for: .runningForeground, timeout: 5) == false { app.activate() }
        let keep = app.buttons["Keep it"]
        XCTAssertTrue(keep.waitForExistence(timeout: 10), "then hiding it too is offered")
        screenshot(app, "maps-report-hide-too")
        keep.tap()
        XCTAssertTrue(inferno.waitForExistence(timeout: 5), "kept: still under Your maps")

        // Hide this map.
        menu.tap()
        let hide = app.buttons["Hide this map"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "the menu hides")
        hide.tap()
        let confirm = app.buttons["Hide map"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "hiding asks first")
        screenshot(app, "maps-hide-confirm")
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5), "the dialog closes")
        if !inferno.waitForNonExistence(timeout: 10) {
            // Which went wrong: the hide (Settings doesn't list it), or the screen (it does, and the card stayed).
            screenshot(app, "maps-not-hidden")
            app.terminate()
            let check = XCUIApplication()
            check.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-sheet", "settings"]
            check.launch()
            let listed = check.buttons["unhideMap"].waitForExistence(timeout: 30)
            XCTFail(listed ? "it's hidden, but its card stayed under Your maps" : "it's still under Your maps: the hide didn't happen")
            return
        }
        XCTAssertTrue(tile("box-hill", in: app).exists, "Box Hill stays")
        screenshot(app, "maps-hidden")
        app.terminate()

        // The next launch doesn't add it again.
        let next = XCUIApplication()
        next.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-mode", "justRide",
                                "-bikar-sheet", "maps"]
        next.launch()
        XCTAssertTrue(tile("box-hill", in: next).waitForExistence(timeout: 30))
        sleep(3)
        XCTAssertFalse(tile("inferno-run", in: next).exists, "hidden, it isn't added back")
        next.terminate()

        // Settings lists it, with Unhide.
        let settings = XCUIApplication()
        settings.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-sheet", "settings"]
        settings.launch()
        let unhide = settings.buttons["unhideMap"]
        XCTAssertTrue(settings.descendants(matching: .any)["riderCardWkg"].waitForExistence(timeout: 30), "Settings opens")
        for _ in 0..<10 where !unhide.isHittable { settings.swipeUp() }
        XCTAssertTrue(unhide.waitForExistence(timeout: 5), "Settings lists the hidden map")
        screenshot(settings, "settings-hidden-maps")
        unhide.tap()
        XCTAssertTrue(unhide.waitForNonExistence(timeout: 5), "and brings it back")
        settings.terminate()

        // Back under Your maps, and offered again.
        let again = XCUIApplication()
        again.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-mode", "justRide"]
        again.launch()
        let row2 = again.buttons["mapRow"]
        XCTAssertTrue(row2.waitForExistence(timeout: 30))
        reveal(row2, in: again)
        row2.tap()
        XCTAssertTrue(tile("inferno-run", in: again).waitForExistence(timeout: 20), "it's back under Your maps")
        screenshot(again, "maps-unhidden")
    }

    /// Scrolls the screen a little at a time until the element is in its middle part: clear of the page's header at the
    /// top, and of the start button that floats over the bottom of the home screen.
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
