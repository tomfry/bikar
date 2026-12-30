import SwiftUI
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarTrainers
@testable import BikarUI

/// A page of the ride screen's figures in a window of its own: where each part is and, with
/// `TEST_RUNNER_BIKAR_SHOTS=<folder>`, a picture of it over a bright sky and road.
@MainActor enum HUDPage {
    private final class Spots { var at: [String: CGRect] = [:] }

    static func lay(_ view: some View, _ size: CGSize, mirrored: Bool = false, picture: String) async throws -> [String: CGRect] {
        let spots = Spots()
        let page = ZStack {
            LinearGradient(colors: [.cyan, .white, .gray], startPoint: .top, endPoint: .bottom)
            view.environment(\.hudSpots) { spots.at[$0] = $1 }
        }
        .frame(width: size.width, height: size.height).ignoresSafeArea()
        .environment(\.hudWindow, size).environment(\.layoutDirection, mirrored ? .rightToLeft : .leftToRight).environment(\.colorScheme, .dark)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: page)
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        if let folder = ProcessInfo.processInfo.environment["BIKAR_SHOTS"] {
            let png = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(picture) \(Int(size.width))x\(Int(size.height)).png"))
        }
        return spots.at
    }

    /// Everything on the screen, and nothing over anything else; the two panels one size, one height and as far from
    /// their edges as each other.
    static func check(_ at: [String: CGRect], in size: CGSize, _ what: String) {
        let names = at.keys.sorted().filter { (at[$0]?.width ?? 0) > 1 && (at[$0]?.height ?? 0) > 1 }
        for (i, a) in names.enumerated() {
            let f = at[a]!
            #expect(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(f), "\(a) is off the screen, \(f): \(what)")
            for b in names[(i + 1)...] {
                let over = f.insetBy(dx: 0.5, dy: 0.5).intersects(at[b]!)
                #expect(!over, "\(a) \(f) is over \(b) \(at[b]!): \(what)")
            }
        }
        guard let you = at["you"], let road = at["road"] else { Issue.record("no panels: \(what)"); return }
        #expect(abs(you.width - road.width) < 1 && abs(you.height - road.height) < 1 && abs(you.minY - road.minY) < 1, "you \(you), the road \(road): \(what)")
        #expect(abs(min(you.minX, road.minX) - (size.width - max(you.maxX, road.maxX))) < 1, "uneven margins: \(what)")
    }
}

/// The ride screen's three levels of data, at every size of window.
@MainActor @Suite(.serialized)
struct HUDLevelTests {
    /// Inside the safe area: iPhones on their side and upright, iPads both ways, a Mac's windows.
    static let windows: [CGSize] = [(667, 375), (712, 354), (734, 372), (832, 419), (375, 667), (390, 797), (402, 812), (440, 894),
                                    (1133, 744), (744, 1133), (1376, 1032), (1032, 1376), (1280, 800), (1000, 700)].map { CGSize(width: $0.0, height: $0.1) }

    private func engine(_ mode: SoloMode, at metres: Double = 0, seconds: Double = 0, map: String? = nil) async throws -> RideEngine {
        var plan = SoloPlan()
        plan.mode = mode
        plan.workoutID = "ss-60"
        var req = CourseRequest(mapID: map ?? (mode == .race ? "lakeside" : "geant"))
        req.solo = plan
        let profile = RiderProfile(), hub = TrainerHub()
        var settings = AppSettings()
        settings.music = .off
        settings.voiceEnabled = false
        hub.useDemo = true
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        let e = RideEngine(course: course, profile: profile, settings: settings, difficulty: .matched, opponents: mode == .race ? BotProfile.roster : [], hub: hub)
        e.worldReady()
        for _ in 0..<50 where !e.canUseGears { try await Task.sleep(for: .milliseconds(100)) }
        if metres > 0 { e.fastForward(to: metres) }
        if seconds > 0 { e.fastForward(seconds: seconds) }
        return e
    }

    private func dash(_ e: RideEngine, _ size: CGSize, _ level: HUDLevel) -> some View {
        RideDash(engine: e, window: size, level: .constant(level)) { EmptyView() }
    }

    @Test(arguments: [SoloMode.race, .justRide, .workout], HUDLevel.allCases)
    func nothingOverlapsAtAnySize(_ mode: SoloMode, level: HUDLevel) async throws {
        let e = try await engine(mode, at: mode == .workout ? 0 : 1240, seconds: mode == .workout ? 660 : 0)
        for size in Self.windows {
            let what = "\(mode) \(level) \(Int(size.width))x\(Int(size.height))"
            let at = try await HUDPage.lay(dash(e, size, level), size, picture: "\(mode) \(level)")
            HUDPage.check(at, in: size, what)
            #expect(at["ride"] != nil && at["pause"] != nil || size.width < 500, "\(what): \(at.keys)")
            #expect((at["profile"] ?? at["strip"]) != nil || level == .simple, "\(what)")
            // (A phone on its side gives them up for a KOM's timer or a rider's words.)
            #expect((at["extras"] != nil) == (level == .everything) || (level == .everything && DashSize(size).kind == .side), "\(what)")
            if mode == .race, level != .simple { #expect((at["rivals"]?.height ?? 0) > 0, "\(what)") }
            // Your rider and the road just ahead: nothing's laid over the middle.
            if size.width > size.height {
                let middle = CGRect(x: size.width * 0.38, y: size.height * 0.36, width: size.width * 0.24, height: size.height * 0.4)
                for (name, f) in at { #expect(!f.intersects(middle), "\(name) \(f) is over your rider: \(what)") }
            }
        }
    }

    /// The choice at a fork is above your rider, in the gap between the panels, which stay where they were.
    @Test(arguments: HUDLevel.allCases) func aForkLeavesYourRiderClear(_ level: HUDLevel) async throws {
        let e = try await engine(.justRide, map: "trefoil")
        let fork = try #require(e.course.forks.first)
        e.fastForward(to: fork.start - 400)
        let wide = Self.windows.filter { $0.width > $0.height }
        var quiet: [[String: CGRect]] = []
        for size in wide { quiet.append(try await HUDPage.lay(dash(e, size, level), size, picture: "no fork \(level)")) }
        #expect(!ForkPrompt.shows(e))
        e.fastForward(to: fork.start - 40)
        #expect(ForkPrompt.shows(e))
        for (size, before) in zip(wide, quiet) {
            let at = try await HUDPage.lay(dash(e, size, level), size, picture: "fork \(level)")
            HUDPage.check(at, in: size, "a fork, \(level) \(size)")
            let call = try #require(at["call"])
            #expect(call.height > 60 && call.maxY < size.height * 0.5, "\(call) in \(size)")
            for name in ["you", "road"] {
                let a = try #require(at[name]), b = try #require(before[name])
                #expect(a.insetBy(dx: -0.01, dy: -0.01).contains(b) && b.insetBy(dx: -0.01, dy: -0.01).contains(a), "\(name) moved from \(b) to \(a) in \(size)")
            }
        }
    }

    @Test func mirroredForAnArabicRider() async throws {
        let language = Localizer.shared.language
        Localizer.shared.language = AppLanguage.named("ar")!
        defer { Localizer.shared.language = language }
        let e = try await engine(.race, at: 1240)
        for size in [CGSize(width: 667, height: 375), CGSize(width: 375, height: 667)] {
            let at = try await HUDPage.lay(dash(e, size, .everything), size, mirrored: true, picture: "arabic")
            HUDPage.check(at, in: size, "Arabic \(size)")
        }
    }

    /// Going from Standard to Everything, or a message arriving, leaves your figures and the road's where they were.
    @Test func theFiguresStayWhereTheyAre() async throws {
        let e = try await engine(.race, at: 1240)
        for size in Self.windows where size.width > size.height {
            let quiet = try await HUDPage.lay(dash(e, size, .standard), size, picture: "still a")
            e.toast("A NOTICE", "Something worth two lines of a narrow column", symbol: "bolt.fill", color: 0xFFFFFF, kind: .camera)
            let busy = try await HUDPage.lay(dash(e, size, .standard), size, picture: "still b")
            let all = try await HUDPage.lay(dash(e, size, .everything), size, picture: "still c")
            for name in ["you", "road", "ride", "easier", "harder", "pause", "camera", "level"] {
                #expect(quiet[name] == busy[name] && quiet[name] == all[name], "\(name) moved in \(size)")
            }
        }
    }

    @Test func theCardKeepsItsHeightWhateverIsNext() {
        let size = DashSize(CGSize(width: 667, height: 375))
        func height(_ r: RoadAhead) -> CGFloat {
            UIHostingController(rootView: RoadAheadCard(road: r, size: size).frame(width: size.side)).sizeThatFits(in: CGSize(width: size.side, height: 400)).height
        }
        let long = "Notre-Dame de la Très Longue Montée du Géant".uppercased()
        let all = [RoadAhead(symbol: "flag.fill", title: "A", color: .white),
                   RoadAhead(symbol: "flag.fill", title: long, color: .white, detail: long + " " + long),
                   RoadAhead(symbol: "flag.fill", title: long, color: .white, fact: "12.5%", length: "12.4 km", countdown: "1:12:40", under: "in 12.4 km")].map(height)
        #expect(Set(all).count == 1, "\(all)")
    }

    // MARK: The setting

    @Test func theOldMinimalStatsBecomeSimple() throws {
        let name = "hud-level-\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        #expect(HUDLevel.first(in: store) == .standard)
        store.set(true, forKey: HUDLevel.oldKey)
        #expect(HUDLevel.first(in: store) == .simple)
        store.set(false, forKey: HUDLevel.oldKey)
        #expect(HUDLevel.first(in: store) == .standard)
    }

    @Test func theButtonGoesRoundAllThree() {
        #expect(HUDLevel.simple.next == .standard && HUDLevel.standard.next == .everything && HUDLevel.everything.next == .simple)
        #expect(Set(HUDLevel.allCases.map(\.title)).count == 3)
        #expect(HUDLevel(rawValue: "everything") == .everything, "the saved names never change")
    }

    // MARK: What's in it

    @Test func rivalsAreWholeRowsRoundYou() {
        #expect(RivalRows.shown(count: 13, you: 6, rows: 3) == [5, 6, 7])
        #expect(RivalRows.shown(count: 13, you: 0, rows: 3) == [0, 1, 2])
        #expect(RivalRows.shown(count: 13, you: 12, rows: 3) == [10, 11, 12])
        #expect(RivalRows.shown(count: 13, you: 9, rows: 5) == [0, 7, 8, 9, 10])
        #expect(RivalRows.shown(count: 2, you: 1, rows: 5) == [0, 1])
        #expect(RivalRows.shown(count: 13, you: 4, rows: 0).isEmpty)
        for rows in 1...13 { for you in 0..<13 {
            let s = RivalRows.shown(count: 13, you: you, rows: rows)
            #expect(s.count == rows && s.contains(you) && s == s.sorted() && Set(s).count == rows)
        } }
        #expect(RivalRows.fits(RivalRows.rowHeight * 3 + 2 * RivalRows.pad) == 3)
        #expect(RivalRows.fits(RivalRows.rowHeight * 3.9 + 2 * RivalRows.pad) == 3)
    }

    @Test func theLampsAreFullAtTheTarget() {
        #expect(PowerLamps.lit(0, of: 200) == 0 && PowerLamps.lit(200, of: 200) == 16 && PowerLamps.lit(900, of: 200) == PowerLamps.lamps && PowerLamps.lit(200, of: 0) == 0)
    }

    @Test func aNameBehindAPanelIsHidden() {
        let tag = CGRect(x: 10, y: 10, width: 60, height: 20), panel = CGRect(x: 0, y: 0, width: 200, height: 150)
        #expect(NameTagOverlay.covered([tag, tag.offsetBy(dx: 300, dy: 0)], was: [false, false], panels: [panel]) == [true, false])
        // Half out of a panel is still behind it, and it comes back only when it's clear.
        #expect(NameTagOverlay.covered([tag.offsetBy(dx: 185, dy: 0)], was: [false], panels: [panel]) == [true])
        #expect(NameTagOverlay.covered([tag.offsetBy(dx: 192, dy: 0)], was: [true], panels: [panel]) == [true])
        #expect(NameTagOverlay.covered([tag.offsetBy(dx: 192, dy: 0)], was: [false], panels: [panel]) == [false])
    }

    /// Turning the phone swaps one layout for the other: the world still knows where the new one's panels are.
    @Test func thePanelsAreKnownAfterTurning() async throws {
        let e = try await engine(.race, at: 1240)
        let status = SceneStatus()
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        defer { window.isHidden = true }
        let upright = CGSize(width: 372, height: 734), side = CGSize(width: 734, height: 372)
        func page(_ size: CGSize) -> some View { dash(e, size, .standard).environment(\.hudWindow, size).environment(\.hudPanels) { status.cover($0, $1) } }
        window.frame = CGRect(origin: .zero, size: upright)
        let host = UIHostingController(rootView: page(upright))
        window.rootViewController = host
        window.isHidden = false
        try await Task.sleep(for: .seconds(1))
        let first = status.panels.count
        #expect(first > 2)
        window.frame = CGRect(origin: .zero, size: side)
        host.rootView = page(side)
        try await Task.sleep(for: .seconds(2))
        for (what, corner) in [("you", CGPoint(x: 100, y: 80)), ("the road", CGPoint(x: side.width - 100, y: 80))] {
            #expect(status.panels.values.contains { $0.contains(corner) }, "\(what): \(status.panels)")
        }
    }

    /// Ten seconds of a ride: no panel is drawn again more than four times a second, where the bike ticks at ten.
    @Test func thePanelsAreDrawnNoMoreThanTheyWere() async throws {
        let e = try await engine(.race, at: 1240)
        let size = CGSize(width: 734, height: 372)
        e.start()
        defer { e.shutdown() }
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: dash(e, size, .everything).environment(\.hudWindow, size))
        window.isHidden = false
        e.worldReady()
        try await Task.sleep(for: .seconds(1))
        HUDDraws.made = [:]
        HUDDraws.counting = true
        let from = e.elapsed
        try await Task.sleep(for: .seconds(10))
        HUDDraws.counting = false
        window.isHidden = true
        print("[hud] draws in \(e.elapsed - from) s of riding: \(HUDDraws.made.sorted { $0.key < $1.key })")
        #expect(e.elapsed > from + 5, "it's riding")
        for (name, n) in HUDDraws.made { #expect(n <= (name == "rivals" ? 60 : 40), "\(name): \(n)") }
    }
}
