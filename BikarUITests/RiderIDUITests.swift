import XCTest

/// Deleting the rider ID asks first, and a link opened over another page still shows its own.
final class RiderIDUITests: XCTestCase {
    /// A private race made now, on map 1, that starts when its riders are ready (`PrivateCode.make`, which this bundle hasn't got).
    static var code: String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        var v: UInt64 = 1 << 4 | 1
        v = v << 5 | 1
        v = v << 6 | 3
        v = v << 23 | UInt64((Date().timeIntervalSince1970 - 1_767_225_600) / 60)
        v = v << 16 | 4
        let s = String((0..<11).map { alphabet[Int(v >> (UInt64(10 - $0) * 5) & 31)] })
        return "\(s.prefix(4))-\(s.dropFirst(4).prefix(4))-\(s.suffix(3))"
    }

    override func setUp() { continueAfterFailure = false }

    func testDeletingTheRiderIDAsksFirst() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-mp", "-bikar-mp-name", "Sam"]
        app.launch()
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 30))
        edit.tap()
        let row = app.buttons["deleteRiderID"]
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        let keep = app.buttons["Keep it"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "it asks first")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'series points'")).firstMatch.exists, "and says what goes")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "delete-rider-id"
        shot.lifetime = .keepAlways
        add(shot)
        keep.tap()
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        XCTAssertEqual(app.textFields["Your name"].value as? String, "Sam", "nothing's gone")
    }

    /// A race's link opened while the workouts or Settings are up closes them and opens the race page.
    func testARaceLinkShowsOverAnOpenPage() {
        for sheet in ["workouts", "settings", "kit"] {
            let app = XCUIApplication()
            app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-mode", "workout", "-bikar-sheet", sheet]
            app.launch()
            sleep(6)
            app.open(URL(string: "bikar://race/\(Self.code)")!)
            XCTAssertTrue(app.staticTexts["page-Private race"].waitForExistence(timeout: 15), "over \(sheet)")
        }
    }
}
