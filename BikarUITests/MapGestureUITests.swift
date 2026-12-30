import XCTest

/// The full map's Street View rider (MapView.swift): carried quickly out of his button, he leaves the map where it is.
/// A pan only begins some points from where the finger came down, by when a quick drag is off the button, so the map
/// could be dragged along with him. The map is compared before and after: it doesn't turn on its own full screen, so
/// a pan shows as most of it changing.
final class MapGestureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-status", "off", "-bikar-map", "richmond", "-bikar-mapfull"] + extra
        app.launch()
        return app
    }

    /// How much of the map's middle changed between two screenshots (0…1): a pan moves nearly all of it, the lap's
    /// travelling light and the labels a little.
    private func changed(_ a: XCUIScreenshot, _ b: XCUIScreenshot) -> Double {
        guard let x = a.image.cgImage, let y = b.image.cgImage, x.width == y.width, x.height == y.height else { return 1 }
        func pixels(_ image: CGImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
            data.withUnsafeMutableBytes { buf in
                let ctx = CGContext(data: buf.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                ctx?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return data
        }
        let p = pixels(x), q = pixels(y)
        let w = x.width, h = x.height
        var differ = 0, total = 0
        // The middle band, left of the buttons down the right-hand side.
        for row in stride(from: h * 3 / 10, to: h * 7 / 10, by: 4) {
            for col in stride(from: w / 20, to: w * 8 / 10, by: 4) {
                let o = (row * w + col) * 4
                let d = abs(Int(p[o]) - Int(q[o])) + abs(Int(p[o + 1]) - Int(q[o + 1])) + abs(Int(p[o + 2]) - Int(q[o + 2]))
                if d > 60 { differ += 1 }
                total += 1
            }
        }
        return Double(differ) / Double(max(total, 1))
    }

    /// Drags the rider out of his button, quickly, to the top left of the map (away from the route, so Street View
    /// doesn't open), and lets go. Returns how much of the map changed. (Quickly as a flick on an iPad: at XCUI's own
    /// "fast" the pan begins while the finger is still over the button, which a simpler check would catch.)
    private func carryRider(_ app: XCUIApplication) -> Double {
        let rider = app.buttons["map_streetView"]
        XCTAssertTrue(rider.waitForExistence(timeout: 30), "the full map should open")
        // Its 3D table is built and swapped in, and the camera settles.
        sleep(12)
        let before = XCUIScreen.main.screenshot()
        let to = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.25))
        rider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: to, withVelocity: XCUIGestureVelocity(8000), thenHoldForDuration: 0)
        // Long enough for a pan's coast to have carried the map on.
        sleep(2)
        return changed(before, XCUIScreen.main.screenshot())
    }

    func testCarryingTheRiderLeavesTheMapStill() throws {
        let app = launch()
        let moved = carryRider(app)
        XCTAssertLessThan(moved, 0.1, "the map shouldn't pan with the rider (\(Int(moved * 100))% of it changed)")
    }

    /// The same drag with the guard switched off (`-bikar-mapoff touchfix`) does move the map: the test can see it.
    func testWithoutTheFixTheMapPans() throws {
        let app = launch(["-bikar-mapoff", "touchfix"])
        let moved = carryRider(app)
        XCTAssertGreaterThan(moved, 0.25, "with the old behaviour the map should pan (\(Int(moved * 100))% of it changed)")
    }
}
