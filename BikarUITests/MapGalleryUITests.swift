import XCTest

/// The Map gallery (docs/map-gallery.md), from the map screen, on a gallery of the tests' own
/// (BikarUITests/Fixtures/gallery/gallery.json, with its pictures beside it): Inferno Run as checked by Bikar, and Box
/// Hill as a community map reviewed by a test curator. It's signed with a throwaway key, which Debug builds trust when
/// told to (`-bikar-gallery-key`); the real gallery (the index bikar.app serves) is the maintainer's. Downloads
/// come from the fixture's own files, the versions its gallery lists (`-bikar-test-map-download`), never the
/// network. The maps that come with Bikar aren't added (`-bikar-no-bundled-maps`), so the gallery's are new here. Each
/// step keeps a screenshot; to have the PNGs written to a folder as well:
///
///     TEST_RUNNER_BIKAR_SHOTS=/tmp/gallery xcodebuild test … -only-testing:BikarUITests/MapGalleryUITests
final class MapGalleryUITests: XCTestCase {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    private static let fixtures = repo.appendingPathComponent("BikarUITests/Fixtures/gallery")
    private static let galleryFile = fixtures.appendingPathComponent("gallery.json")

    override func setUp() { continueAfterFailure = false }

    /// The key gallery.json is signed with, as the file names it.
    private var signer: String {
        let data = (try? Data(contentsOf: Self.galleryFile)) ?? Data()
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return json?["maintainer"] as? String ?? ""
    }

    private func launch(_ extra: [String], forget: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off",
                               "-bikar-mode", "justRide", "-bikar-map", "auto", "-bikar-no-bundled-maps"] + (forget ? ["-bikar-forget-maps"] : []) + extra
        app.launch()
        return app
    }

    private func openGallery(_ app: XCUIApplication) {
        let row = app.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        reveal(row, in: app)
        row.tap()
        let open = app.buttons["openGallery"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the map screen has a way into the gallery")
        reveal(open, in: app)
        open.tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-Map gallery"].waitForExistence(timeout: 10), "the gallery opens")
    }

    /// Browse, search, a map's page, Get it (with Bikar's check), then Ride it and Race friends on it; the author's page.
    func testBrowseGetAndRaceAMap() {
        let app = launch(["-bikar-gallery", Self.galleryFile.path, "-bikar-gallery-key", signer, "-bikar-gallery-reset",
                          "-bikar-test-map-download", Self.fixtures.appendingPathComponent("inferno-run-5.bikarwad").path])
        openGallery(app)
        let cards = app.descendants(matching: .any).matching(identifier: "galleryCard")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10), "the gallery's maps are listed")
        XCTAssertEqual(cards.count, 2, "Inferno Run and Box Hill Circuit")
        sleep(2) // the pictures
        screenshot(app, "gallery-browse")

        // By tag, and by search.
        app.buttons["galleryTag_real-place"].tap()
        XCTAssertTrue(wait { cards.count == 1 }, "one real place")
        XCTAssertTrue(cards.firstMatch.label.localizedCaseInsensitiveContains("Box Hill"), cards.firstMatch.label)
        screenshot(app, "gallery-tag-real-place")
        app.buttons["galleryTag_all"].tap()
        XCTAssertTrue(wait { cards.count == 2 })
        let search = app.textFields["gallerySearch"]
        search.tap()
        search.typeText("inferno")
        XCTAssertTrue(wait { cards.count == 1 }, "one map matches")
        XCTAssertTrue(cards.firstMatch.label.localizedCaseInsensitiveContains("Inferno Run"), cards.firstMatch.label)
        app.buttons["gallerySort_newest"].tap()

        // Its page, and Get it.
        cards.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-Inferno Run"].waitForExistence(timeout: 10), "the map's page opens")
        XCTAssertTrue(app.descendants(matching: .any)["galleryChecked"].exists, "checked by Bikar")
        screenshot(app, "gallery-map-page")
        let get = app.buttons["galleryGet"]
        XCTAssertTrue(get.waitForExistence(timeout: 5))
        get.tap()
        let add = app.buttons["Add map"]
        XCTAssertTrue(add.waitForExistence(timeout: 30), "downloaded and checked: Bikar asks before adding it")
        screenshot(app, "gallery-add")
        add.tap()
        XCTAssertTrue(app.buttons["galleryRide"].waitForExistence(timeout: 10), "added: it can be ridden")
        XCTAssertTrue(app.buttons["galleryRace"].exists, "and raced")
        screenshot(app, "gallery-added")

        // The author's page.
        app.buttons["galleryAuthor"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-Bikar Maps"].waitForExistence(timeout: 10), "the author's page opens")
        screenshot(app, "gallery-author")
        back(app)

        // Race friends on it: the private race page, on its route.
        let race = app.buttons["galleryRace"]
        XCTAssertTrue(race.waitForExistence(timeout: 10))
        race.tap()
        XCTAssertTrue(app.descendants(matching: .any)["page-Private race"].waitForExistence(timeout: 15), "the private race page opens")
        sleep(1)
        screenshot(app, "gallery-race-friends")
    }

    /// A community map (reviewed by a curator, not checked by Bikar): added after the warning; then, with no gallery to
    /// say it's listed, Submit to gallery sends it (the function's reply is the test's own).
    func testACommunityMapAndSubmittingOne() {
        let boxHill = Self.fixtures.appendingPathComponent("box-hill.bikarwad").path
        let app = launch(["-bikar-gallery", Self.galleryFile.path, "-bikar-gallery-key", signer, "-bikar-gallery-reset",
                          "-bikar-test-map-download", boxHill])
        openGallery(app)
        let card = app.descendants(matching: .any).matching(identifier: "galleryCard").element(matching: NSPredicate(format: "label CONTAINS[c] 'Box Hill'"))
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.descendants(matching: .any)["galleryCommunity"].waitForExistence(timeout: 10), "reviewed by a curator")
        app.buttons["galleryGet"].tap()
        let add = app.buttons["Add map"]
        XCTAssertTrue(add.waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "hasn't been checked by Bikar")).firstMatch.exists,
                      "the warning for a map Bikar hasn't checked")
        screenshot(app, "gallery-community-warning")
        add.tap()
        XCTAssertTrue(app.buttons["galleryRide"].waitForExistence(timeout: 10))
        app.terminate()

        // No gallery read, so nothing says it's listed: Submit to gallery is on its card.
        let again = launch(["-bikar-gallery", "off", "-bikar-test-submit", "queued"], forget: false)
        let row = again.buttons["mapRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        reveal(row, in: again)
        row.tap()
        let submit = again.buttons["submitMap"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "Submit to gallery, under Your maps")
        reveal(submit, in: again)
        submit.tap()
        let send = again.buttons["submitSend"]
        XCTAssertTrue(send.waitForExistence(timeout: 30), "it passes the gallery's rules: a 17 km route, under 4 MB")
        let note = again.textFields["submitNote"]
        if note.exists {
            note.tap()
            note.typeText("The 2012 circuit, from OpenStreetMap and LIDAR.")
        }
        screenshot(again, "gallery-submit")
        send.tap()
        XCTAssertTrue(again.descendants(matching: .any)["submitSent"].waitForExistence(timeout: 10), "sent, with a ticket")
        screenshot(again, "gallery-submitted")
    }

    // MARK: Helpers

    /// The page on top's Back (the pages under it keep theirs).
    private func back(_ app: XCUIApplication) {
        let buttons = app.buttons.matching(identifier: "back").allElementsBoundByIndex
        (buttons.last { $0.isHittable } ?? buttons.last)?.tap()
    }

    private func wait(_ done: () -> Bool) -> Bool {
        for _ in 0..<40 where !done() { usleep(250_000) }
        return done()
    }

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
