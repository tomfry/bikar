import SwiftUI
import UIKit
import XCTest
import BikarCore
@testable import Bikar_Maps

/// Pictures of the screens nobody sees in an ordinary run, light and dark, and what their alerts say, kept in the test's
/// results. Only when asked: `TEST_RUNNER_BIKAR_MAPS_SHOTS=1 xcodebuild test … -scheme BikarMaps`, then
/// `xcrun xcresulttool export attachments`. Every map and folder in them is made up, in a folder of the test's own.
@MainActor
final class ScreenShots: XCTestCase {
    private var root = FileManager.default.temporaryDirectory
    private var shelf: RecoveredMaps { RecoveredMaps(root: root.appendingPathComponent("Recovered Maps")) }

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BIKAR_MAPS_SHOTS"] == "1", "pictures only when asked for")
        root = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-shots-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        if root != FileManager.default.temporaryDirectory { try? FileManager.default.removeItem(at: root) }
    }

    private func studio() -> Studio {
        Studio(library: Library(root: root.appendingPathComponent("Maps"), defaults: UserDefaults(suiteName: "bikar-maps-shots")!, recovered: shelf))
    }

    private func keep(_ name: String, _ folder: String, _ why: String) throws -> URL {
        try shelf.keep(try MapTemplate.make(id: "test-loop").files, name: name,
                       from: URL(fileURLWithPath: Library.home + "/Documents/Bikar Maps/" + folder), why: why)
    }

    // MARK: The kept maps

    func testOneKeptMap() async throws {
        _ = try keep("Ember Loop", "ember-loop", "the map's folder isn't there any more")
        let s = studio()
        s.lookForRecovered()
        try await shoot("recovered-one", RecoveredMapsSheet().environment(s))
    }

    func testThreeKeptMaps() async throws {
        _ = try keep("Ember Loop", "ember-loop", "the map's folder isn't there any more")
        _ = try keep("The Long Way Round Every Hill in Umbria", "the-long-way-round-every-hill-in-umbria-with-a-longer-folder-name-2",
                     "You don’t have permission to save the file “the-long-way-round-every-hill-in-umbria-near-and-far.far.obj” in the folder “models”. To view or change permissions, select the item in the Finder and choose File > Get Info")
        _ = try keep("Velora copy", "velora-copy", "You can’t save the file “props.json” because the volume “Macintosh HD” is out of space")
        let s = studio()
        s.lookForRecovered()
        try await shoot("recovered-three", RecoveredMapsSheet().environment(s))
    }

    func testAKeptMapThatDoesntOpen() async throws {
        let folder = try keep("Ember Loop", "ember-loop", "the map's folder isn't there any more")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("map.json"))
        let s = studio()
        s.lookForRecovered()
        s.openRecovered(try XCTUnwrap(s.recovered.first))
        XCTAssertNotNil(s.recoveredProblem)
        try await shoot("recovered-open-failed", RecoveredMapsSheet().environment(s))
    }

    // MARK: The window

    func testTheWindow() async throws {
        let s = studio(), folder = root.appendingPathComponent("Maps/ember-loop")
        try MapProject.write(try MapTemplate.make(id: "ember-loop").files, to: folder)
        s.library.reload()
        try await shoot("window-welcome", StudioRoot().environment(s).environment(s.library))
        s.open(try XCTUnwrap(s.library.mine.first))
        await s.waitUntilOpen()
        for mode in WorkspaceMode.allCases where mode != .street {
            s.mode = mode
            try await shoot("window-\(mode.rawValue)", StudioRoot().environment(s).environment(s.library))
        }
        s.open(try XCTUnwrap(s.library.builtIn.first))
        await s.waitUntilOpen()
        s.mode = .plan
        try await shoot("window-velora", StudioRoot().environment(s).environment(s.library))
    }

    // MARK: The questions

    /// SwiftUI gives a cancel button Esc, never Return: no button's the default here, so Return can't throw a map away.
    func testDiscardAsksFirstAndIsNeverTheDefault() async throws {
        _ = try keep("Ember Loop", "ember-loop", "the map's folder isn't there any more")
        let s = studio()
        s.lookForRecovered()
        let alert = try await question("discard", RecoveredMapsSheet().environment(s), ask: { s.discarding = s.recovered.first })
        XCTAssertNotEqual(alert.preferredAction?.title, "Discard")
        XCTAssertEqual(alert.actions.filter { $0.style == .destructive }.map(\.title), ["Discard"])
        s.discarding = s.recovered.first
        let w = try await window(RecoveredMapsSheet().environment(s), .light)
        try await waitForPanel()
        XCTAssertNil(Self.defaultButton)
        try await close(w)
        XCTAssertEqual(shelf.list().count, 1)
    }

    func testTheQuitThatsStoppedOffersToExportFirst() async throws {
        let s = studio(), folder = root.appendingPathComponent("Maps/ember-loop")
        try MapProject.write(try MapTemplate.make(id: "ember-loop").files, to: folder)
        s.library.reload()
        s.open(try XCTUnwrap(s.library.mine.first))
        await s.waitUntilOpen()
        let p = try XCTUnwrap(s.project)
        p.autosaves = false
        p.set("theme.json", Data(#"{"time":"night"}"#.utf8), action: "Night")
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: shelf.root)
        let view = Color.clear.modifier(QuitStoppedAlert()).environment(s)
        let alert = try await question("quit-stopped", view, ask: { XCTAssertFalse(s.readyToQuit()) })
        XCTAssertEqual(alert.preferredAction?.title, "Export .bikarwad…")
        XCTAssertEqual(alert.actions.filter { $0.style == .destructive }.map(\.title), ["Quit Without Saving"])
        // Its own button, pressed: the Mac's asked to quit, and told it may (no, here, or the tests would end).
        QuitGuard.install()
        let before = QuitGuard.allows
        var answers: [Bool] = []
        QuitGuard.allows = { answers.append(s.readyToQuit()); return false }
        defer { QuitGuard.allows = before }
        XCTAssertFalse(s.readyToQuit())
        let w = try await window(view, .light)
        try await press("Quit Without Saving")
        XCTAssertEqual(answers, [true])
        try await close(w)
        // Return would export it, not quit.
        XCTAssertFalse(s.readyToQuit())
        let again = try await window(view, .light)
        try await waitForPanel()
        XCTAssertEqual(Self.defaultButton, "Export .bikarwad…")
        try await close(again)
    }

    // MARK: A map from a GPX track: how old OpenStreetMap's data is

    func testHowOldTheDataIs() async throws {
        // A climb that ends far from its start, so the way back by the roads is offered.
        let s = studio(), m = GPXWizardModel(), old = Date().addingTimeInterval(-12.5 * 86_400)
        m.load(MapMakerTests.fixtures.appendingPathComponent("alpe-climb.gpx"))
        for _ in 0..<500 where m.phase != .options { try await Task.sleep(for: .milliseconds(20)) }
        m.roadsBack = [.zero, SIMD2(6200, 0)]
        m.wayBack = .byRoads
        m.roadsState = .found(6200)
        m.roadsDate = old
        let sheet = NewMapFromGPXSheet(start: nil, model: m, showsMap: false) { _ in }.environment(s).environment(s.library)
        try await shoot("gpx-way-back", sheet)
        m.phase = .making
        m.progress = 0.4
        m.step = "OpenStreetMap's server is busy (overpass.kumi.systems said 429); asking another in 40 s…"
        m.osmDate = old
        try await shoot("gpx-making", sheet)
        m.phase = .done(root, ["The file has 2 tracks: only the first is used."])
        try await shoot("gpx-done", sheet)
    }

    // MARK: Taking them

    private func scene() async throws -> UIWindowScene {
        for _ in 0..<200 {
            if let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first { return s }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw XCTSkip("no window to draw in")
    }

    private func window(_ view: some View, _ style: UIUserInterfaceStyle) async throws -> UIWindow {
        let host = UIHostingController(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity))
        host.view.backgroundColor = .systemBackground
        let w = UIWindow(windowScene: try await scene())
        w.overrideUserInterfaceStyle = style
        w.rootViewController = host
        w.isHidden = false
        return w
    }

    private func shoot(_ name: String, _ view: some View) async throws {
        for (style, suffix) in [(UIUserInterfaceStyle.light, "light"), (.dark, "dark")] {
            let w = try await window(view, style)
            try await Task.sleep(for: .milliseconds(900))
            picture(w, "\(name)-\(suffix)")
            putAway(w)
        }
    }

    /// The Mac's own alert as it's up: its panel, and each button with the key that presses it.
    private static func panel() -> (view: NSObject, buttons: [(title: String, key: String, button: NSObject)])? {
        guard let app = (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject,
              let windows = app.value(forKey: "windows") as? [NSObject], let button = NSClassFromString("NSButton") else { return nil }
        func buttons(_ v: NSObject) -> [(title: String, key: String, button: NSObject)] {
            let mine = v.isKind(of: button) && (v.value(forKey: "hidden") as? Bool) == false
                ? [(v.value(forKey: "title") as? String ?? "", v.value(forKey: "keyEquivalent") as? String ?? "", v)] : []
            return mine + ((v.value(forKey: "subviews") as? [NSObject]) ?? []).flatMap(buttons)
        }
        for w in windows where (w.value(forKey: "visible") as? Bool) == true && String(describing: type(of: w)).contains("Alert") {
            if let v = w.value(forKey: "contentView") as? NSObject { return (v, buttons(v)) }
        }
        return nil
    }

    /// Shows a view that asks something, and returns what it asks: its words and buttons are kept as text.
    private func question(_ name: String, _ view: some View, ask: () -> Void) async throws -> UIAlertController {
        var found: UIAlertController?
        for (style, suffix) in [(UIUserInterfaceStyle.light, "light"), (.dark, "dark")] {
            ask()
            let w = try await window(view, style)
            for _ in 0..<100 where !(w.rootViewController?.presentedViewController is UIAlertController) { try await Task.sleep(for: .milliseconds(50)) }
            let alert = try XCTUnwrap(w.rootViewController?.presentedViewController as? UIAlertController, "nothing was asked")
            try await Task.sleep(for: .milliseconds(500))
            picture(w, "\(name)-\(suffix)")
            if style == .light {
                let keys = Self.panel()?.buttons.map { "\($0.title): \($0.key == "\r" ? "Return" : $0.key == "\u{1b}" ? "Esc" : $0.key.isEmpty ? "-" : $0.key.debugDescription)" } ?? ["no panel"]
                attach(Data((keys.joined(separator: "\n") + "\n").utf8), "\(name)-keys.txt", "public.plain-text")
                let buttons = alert.actions.map { a in
                    "[\(a.title ?? "")]" + (a.style == .destructive ? " destructive" : a.style == .cancel ? " cancel" : "") + (a === alert.preferredAction ? " default (Return)" : "")
                }
                attach(Data("\(alert.title ?? "")\n\n\(alert.message ?? "")\n\n\(buttons.joined(separator: "\n"))\n".utf8), "\(name).txt", "public.plain-text")
                found = alert
            }
            try await close(w)
        }
        return try XCTUnwrap(found)
    }

    /// Its view goes too: left alive, it would ask the next question again.
    private func putAway(_ w: UIWindow) {
        w.rootViewController = nil
        w.isHidden = true
        w.windowScene = nil
    }

    /// Puts a window away, and whatever it's asking, so nothing's left up for the tests after.
    private func close(_ w: UIWindow) async throws {
        if let cancel = Self.panel()?.buttons.first(where: { $0.title == "Cancel" })?.button {
            _ = cancel.perform(NSSelectorFromString("performClick:"), with: nil)
        }
        // The answer's told to the view a moment after the panel's gone.
        for _ in 0..<100 where Self.panel() != nil || w.rootViewController?.presentedViewController != nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(Self.panel())
        putAway(w)
    }

    private func waitForPanel() async throws {
        for _ in 0..<100 where Self.panel() == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(Self.panel())
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Presses one of the Mac's alert's own buttons.
    private func press(_ title: String) async throws {
        try await waitForPanel()
        let button = try XCTUnwrap(Self.panel()?.buttons.first { $0.title == title }?.button)
        _ = button.perform(NSSelectorFromString("performClick:"), with: nil)
        try await Task.sleep(for: .seconds(1))
    }

    /// The title of the button the Mac's alert gives Return to, if any.
    private static var defaultButton: String? {
        ((panel()?.view.value(forKey: "window") as? NSObject)?.value(forKey: "defaultButtonCell") as? NSObject)?.value(forKey: "title") as? String
    }

    private func picture(_ w: UIWindow, _ name: String) {
        let image = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        if let d = image.pngData() { attach(d, "\(name).png", "public.png") }
        // The Mac draws an alert in a panel of its own, which UIKit's drawing leaves out.
        // It's see-through, so it's laid on the window's own colour.
        if Self.panel() != nil, let alert = Self.appKitPicture().flatMap(UIImage.init(data:)) {
            let d = UIGraphicsImageRenderer(size: alert.size).pngData { c in
                UIColor.systemBackground.resolvedColor(with: w.traitCollection).setFill()
                c.fill(CGRect(origin: .zero, size: alert.size))
                alert.draw(at: .zero)
            }
            attach(d, "\(name)-alert.png", "public.png")
        }
    }

    private func attach(_ data: Data, _ name: String, _ type: String) {
        let a = XCTAttachment(uniformTypeIdentifier: type, name: name, payload: data)
        a.lifetime = .keepAlways
        add(a)
    }

    /// This app's own window as AppKit draws it (reached by name, as `Finder` reaches the workspace).
    private static func appKitPicture() -> Data? {
        guard let app = (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject,
              let windows = app.value(forKey: "windows") as? [NSObject] else { return nil }
        func bounds(_ v: NSObject) -> CGRect { (v.value(forKey: "bounds") as? NSValue)?.cgRectValue ?? .zero }
        let views = panel().map { [$0.view] } ?? windows.compactMap { $0.value(forKey: "contentView") as? NSObject }
        guard let view = views.max(by: { bounds($0).width * bounds($0).height < bounds($1).width * bounds($1).height }) else { return nil }
        typealias Make = @convention(c) (AnyObject, Selector, CGRect) -> Unmanaged<AnyObject>?
        typealias Draw = @convention(c) (AnyObject, Selector, CGRect, AnyObject) -> Void
        typealias Encode = @convention(c) (AnyObject, Selector, UInt, NSDictionary) -> Unmanaged<NSData>?
        let make = NSSelectorFromString("bitmapImageRepForCachingDisplayInRect:"), draw = NSSelectorFromString("cacheDisplayInRect:toBitmapImageRep:")
        let encode = NSSelectorFromString("representationUsingType:properties:")
        guard view.responds(to: make), let rep = unsafeBitCast(view.method(for: make), to: Make.self)(view, make, bounds(view))?.takeUnretainedValue() as? NSObject else { return nil }
        unsafeBitCast(view.method(for: draw), to: Draw.self)(view, draw, bounds(view), rep)
        return unsafeBitCast(rep.method(for: encode), to: Encode.self)(rep, encode, 4, NSDictionary())?.takeUnretainedValue() as Data?
    }
}
