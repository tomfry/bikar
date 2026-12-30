import XCTest

/// The Kit page lists the jerseys by what unlocks them: the ones you've unlocked to wear, the locked ones saying what
/// unlocks them (a level, or a feat), and the jerseys won on the road (the world champion's neon jersey, the leaders') apart.
final class KitUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// An element further down the page (the jerseys' grid is lazy: rows below aren't there until they're shown).
    /// Slow swipes on the choices (the rider above or beside them doesn't scroll), so a fling doesn't carry a row past
    /// unseen; back up again if it went by.
    private func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let e = app.descendants(matching: .any)[id]
        let options = app.scrollViews["kit-options"]
        let area: XCUIElement = options.exists ? options : app
        for _ in 0..<14 where !(e.exists && e.isHittable) { area.swipeUp(velocity: .slow) }
        for _ in 0..<14 where !(e.exists && e.isHittable) { area.swipeDown(velocity: .slow) }
        return e
    }

    /// Selected, now or within five seconds.
    private func selected(_ e: XCUIElement) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: e)], timeout: 5) == .completed
    }

    /// A screenshot kept with the results, and written to `TEST_RUNNER_BIKAR_KIT_SHOTS` (a folder) when it's set.
    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = app.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let folder = ProcessInfo.processInfo.environment["BIKAR_KIT_SHOTS"] {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
    }

    /// Types over a colour's code and enters it (tapped at its end, so the cursor is after the code).
    private func type(_ code: String, into field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 4) + code + "\n")
    }

    /// Any colour, not just the swatches: a code typed (#RRGGBB, rgb(R, G, B)) is the jersey's colour and shows as
    /// its code; anything else is refused with a word why, and the colour stays; the system's picker opens from the
    /// colour wheel. The kit is put back as it was at the end.
    func testAnyColourByItsCodeOrThePicker() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-sheet", "kit", "-bikar-kit-angle", "200"]
        app.launch()
        XCTAssertTrue(app.buttons["jersey-solid"].waitForExistence(timeout: 20), "the Kit page")
        XCTAssertTrue(app.buttons["done"].exists, "the page's way back")
        shot(app, "kit-full-screen")
        // Below the jerseys: the jersey's colours, brought up the page to type in.
        let field = find(app, "code-jersey")
        XCTAssertTrue(field.exists, "the jersey colour's code")
        let o = app.scrollViews["kit-options"].frame, target = o.minY + o.height * 0.3
        // Dragged and held, so it stops where it's put; from well above the screen's bottom edge, whose swipes are the
        // system's (going home), and again if the field was too far down for one drag.
        for _ in 0..<3 where field.frame.midY > target + 20 {
            let origin = app.coordinate(withNormalizedOffset: .zero), from = min(field.frame.midY, o.maxY - 90)
            let start = origin.withOffset(CGVector(dx: o.minX + 8, dy: from))
            start.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: o.minX + 8, dy: max(from - (field.frame.midY - target), o.minY + 10))),
                        withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        XCTAssertLessThan(field.frame.maxY, o.maxY - 60, "the page scrolls to the colours")
        shot(app, "kit-colours")
        let before = (field.value as? String) ?? "#22E4FF"
        XCTAssertTrue(before.hasPrefix("#") && before.count == 7, before)

        type("rgb(255, 128, 0)", into: field)
        XCTAssertEqual(field.value as? String, "#FF8000", "the code typed is the colour, shown as its code")
        XCTAssertFalse(app.staticTexts["code-problem-jersey"].exists)
        // The colour that isn't a swatch is shown as one of its own, chosen.
        XCTAssertTrue(app.buttons["Colour FF8000"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Colour FF8000"].isSelected)
        sleep(2)
        shot(app, "kit-code-entered")

        type("#0a0", into: field)
        XCTAssertEqual(field.value as? String, "#00AA00", "#RGB")
        type("ff8000", into: field)
        XCTAssertEqual(field.value as? String, "#FF8000", "RRGGBB")

        type("orange", into: field)
        let problem = app.staticTexts["code-problem-jersey"]
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "a word why")
        XCTAssertTrue(problem.label.contains("#RRGGBB"), problem.label)
        shot(app, "kit-code-refused")
        type("rgb(300, 0, 0)", into: field)
        XCTAssertTrue(app.staticTexts["code-problem-jersey"].label.contains("0 to 255"))
        // Refused codes leave the colour as it was.
        XCTAssertTrue(app.buttons["Colour FF8000"].isSelected)

        // Any colour at all: the system's picker, from the colour wheel.
        let wheel = app.descendants(matching: .any)["any-jersey"]
        XCTAssertTrue(wheel.exists)
        wheel.tap()
        let close = app.buttons.matching(NSPredicate(format: "label ==[c] 'close' OR identifier ==[c] 'close' OR label ==[c] 'xmark'")).firstMatch
        _ = close.waitForExistence(timeout: 8)
        sleep(1)
        shot(app, "kit-colour-picker")
        // Closed again: its close button (a phone's sheet), or a tap on the rider beside it (an iPad's popover).
        if close.exists && close.isHittable { close.tap() } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        }
        sleep(2)

        // As it was.
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        type(before, into: field)
        XCTAssertEqual(field.value as? String, before)
        XCTAssertFalse(app.staticTexts["code-problem-jersey"].exists)
        app.buttons["done"].tap()
        XCTAssertFalse(field.waitForExistence(timeout: 2), "Done closes the page")
    }

    func testTheKitPageShowsLockedAndUnlockedJerseys() {
        let app = XCUIApplication()
        // As a level-12 rider who has won a race (testing flags: nothing is saved by them).
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-sheet", "kit", "-bikar-level", "12", "-bikar-feats", "first-win"]
        app.launch()
        let solid = app.buttons["jersey-solid"]
        XCTAssertTrue(solid.waitForExistence(timeout: 20), "the Kit page lists the jerseys")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "kit-page"
        shot.lifetime = .keepAlways
        add(shot)
        // Wearing one that's unlocked, then the plain jersey again (both in the first row).
        let chosen = find(app, "jersey-stripes")
        // A tap's change shows a moment later on a busy Mac.
        chosen.tap()
        XCTAssertTrue(selected(chosen), "the stripes are worn")
        solid.tap()
        XCTAssertTrue(selected(solid), "and the plain jersey again")

        let flames = find(app, "jersey-flames")
        XCTAssertEqual(flames.value as? String, "unlocked")
        XCTAssertTrue(flames.isEnabled)
        let cola = find(app, "jersey-cadence-cola")
        XCTAssertEqual(cola.value as? String, "locked", "level 13's")
        XCTAssertFalse(cola.isEnabled)
        XCTAssertTrue(cola.label.contains("level 13"), cola.label)
        let immortal = find(app, "jersey-immortal")
        XCTAssertEqual(immortal.value as? String, "locked")
        XCTAssertTrue(immortal.label.contains("level 50"), immortal.label)
        // The feats: a win unlocked Victory at level 12; 100 rides are still to come.
        let victory = find(app, "jersey-victory")
        XCTAssertEqual(victory.value as? String, "unlocked")
        let centurion = find(app, "jersey-centurion")
        XCTAssertEqual(centurion.value as? String, "locked")
        XCTAssertTrue(centurion.label.contains("100 rides"), centurion.label)
        let lower = XCTAttachment(screenshot: app.screenshot())
        lower.name = "kit-page-feats"
        lower.lifetime = .keepAlways
        add(lower)
        // The neon jersey isn't one to choose: it's the world champion's. The rainbow is no one's.
        XCTAssertFalse(app.buttons["jersey-neon"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["worn-rainbow"].exists)
        let neon = find(app, "worn-neon")
        XCTAssertTrue(neon.exists)
        XCTAssertTrue(neon.label.lowercased().contains("worlds"), neon.label)
        XCTAssertTrue(find(app, "worlds-status").exists)
    }
}
