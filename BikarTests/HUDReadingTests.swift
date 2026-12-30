import SwiftUI
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarTrainers
@testable import BikarUI

/// The ride screen's figures: held long enough to read, never late with what matters, and clear on their glass.
@MainActor
struct HUDReadingTests {
    private func engine(_ mode: SoloMode = .workout, hub: TrainerHub = TrainerHub()) -> RideEngine {
        var plan = SoloPlan()
        plan.mode = mode
        plan.workoutID = "ss-60"
        var req = CourseRequest(mapID: "lakeside")
        req.solo = plan
        let profile = RiderProfile()
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        let e = RideEngine(course: course, profile: profile, settings: AppSettings(), difficulty: .matched, opponents: [], hub: hub)
        e.worldReady()
        return e
    }

    /// Ten seconds of ticks, the power never the same twice: at most three changes a second, where every tick would be
    /// one.
    @Test func theFiguresChangeSlowlyEnoughToRead() {
        var n = RideNumbers(engine())
        let held = HeldNumbers()
        var changes = 0, last: RideNumbers?
        for tick in 0..<100 {
            n.power = 200 + tick % 7
            n.time = Format.clock(Double(tick / 10))
            let shown = held.show(n, at: Double(tick) / 10)
            if shown != last { changes += 1 }
            last = shown
            #expect(abs(shown.power - n.power) <= 6)
        }
        #expect(changes <= 30, "\(changes) changes in ten seconds")
        #expect(changes >= 10, "the clock still runs: \(changes)")
    }

    @Test func whatMattersNeverWaits() {
        let first = RideNumbers(engine())
        func shows(_ change: (inout RideNumbers) -> Void) -> Bool {
            let held = HeldNumbers()
            var riding = first
            riding.power = 210
            _ = held.show(riding, at: 0)
            var next = riding
            change(&next)
            return held.show(next, at: 0.1) == next
        }
        #expect(!shows { $0.power = 214 }, "a few watts can wait")
        #expect(shows { $0.target += 50 }, "a new target")
        #expect(shows { $0.power = 0 }, "stopping")
        #expect(shows { $0.time = "59:59" }, "the clock")
        #expect(shows { $0.waiting.toggle() }, "the clock stopping by itself")
        #expect(shows { $0.ergReady.toggle() }, "ERG gone")
    }

    /// A workout ridden in GEARS still asks for its step's watts: the target there is only what the gear takes.
    @Test func aWorkoutInGearsShowsItsOwnWatts() async throws {
        // The gear's kept between rides: left at the hardest, the next ride (RideControlsUITests') couldn't shift up.
        let mode = ResistanceMode.saved
        defer { UserDefaults.standard.removeObject(forKey: "bikar.gear"); ResistanceMode.saved = mode }
        let hub = TrainerHub()
        hub.useDemo = true
        let e = engine(hub: hub)
        for _ in 0..<50 where !e.canUseGears { try await Task.sleep(for: .milliseconds(100)) }
        try #require(e.canUseGears, "the demo bike has gears")
        e.setResistance(.gears)
        for _ in 0..<6 { e.shiftUp() }
        try await Task.sleep(for: .milliseconds(400))
        let step = Int((e.profile.ftp * e.basePct).rounded())
        #expect(e.inGears && abs(e.targetWatts - step) > 20, "the gear takes \(e.targetWatts) W")
        #expect(abs(RideNumbers(e).target - max(step, 30)) <= 2)
        e.setResistance(.erg)
        #expect(e.aimWatts == e.targetWatts)
    }

    /// A phone on its side: the longest line a rider can say, under your panel, clear of the buttons on the smallest iPhone,
    /// in a workout and out of one. It's in your panel's column: nothing said lies over your rider.
    @Test func theLongestMessageFitsBesideTheRoad() {
        let size = DashSize(CGSize(width: 667, height: 375))
        func height(_ view: some View) -> CGFloat {
            UIHostingController(rootView: view.frame(width: size.side).fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: CGSize(width: size.side, height: 400)).height
        }
        let text = String(String(repeating: "I will wait for you by the barn ", count: 5).prefix(140))
        let said = ChatMessage(botID: "a", name: "Mara Kessel", emoji: "🔥", colorHex: 0xFF2E88, text: text, ai: false)
        let bubble = height(ChatBubble(message: said, size: 11, onClose: {}))
        for mode in [SoloMode.workout, .race] {
            let e = engine(mode)
            let panel = max(height(YouPanel(read: { RideNumbers(e) }, size: size, level: .standard, sensors: SensorIcons(e))),
                            height(RoadPanel(source: RoadSource(e), size: size, level: .standard)))
            // 375 points: the panel at the top, the row of buttons at the bottom, and the gaps.
            let room = 375 - 12 - panel - 2 * size.gap - max(size.button, 56)
            #expect(bubble <= room, "\(mode): a message, \(bubble) of \(room) under a panel of \(panel)")
        }
    }

    /// The results' skyline: the ride's own shape from edge to edge, and a flat ride looks flat.
    @Test func theSkylineIsTheRidesOwn() throws {
        let climb = try #require(RideHorizon.heights((0..<600).map { 100 + Double($0) }))
        #expect(climb.count == 90 && climb.first == 0 && climb.last == 1 && climb == climb.sorted())
        let flat = try #require(RideHorizon.heights((0..<600).map { 10 + Double($0 % 7) }))
        #expect(flat.allSatisfy { $0 <= 0.11 })
        #expect(RideHorizon.heights([1, 2, 3]) == nil)
    }

    /// Contrast (WCAG) over the brightest thing a ride can put behind the glass, white snow in full sun.
    @Test func theGlassKeepsItsWordsReadableOverSnow() {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let behind = 1 - Theme.glassOpacity
        func contrast(_ rgb: (Double, Double, Double)) -> Double {
            func light(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b) }
            return (light(rgb.0, rgb.1, rgb.2) + 0.05) / (light(behind, behind, behind) + 0.05)
        }
        let label = Theme.glassLabelOpacity + (1 - Theme.glassLabelOpacity) * behind
        #expect(contrast((label, label, label)) >= 4.5)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        for color in [Theme.magenta, Theme.orange, Theme.cyan, Theme.yellow, Theme.lime] + Zone.allCases.map(\.color) {
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            #expect(contrast((r, g, b)) >= 3, "\(color)")
        }
    }

    /// The ride's strip between the panels, hours in: whole, whatever size it takes.
    @Test func theStripFitsBetweenThePanels() {
        let e = engine()
        e.fastForward(seconds: 4000)
        for (w, h) in [(667.0, 375.0), (712, 354), (734, 372), (832, 419), (744, 1133), (834, 1194), (1032, 1376), (1024, 768), (1194, 834), (1366, 1024)] {
            let size = DashSize(CGSize(width: w, height: h))
            let room = size.kind == .tall ? w - 32 : w - 2 * (size.margin + size.side + 8)
            for level in HUDLevel.allCases {
                let strip = RideSummaryStrip(read: { RideNumbers(e) }, size: size, level: level)
                let width = UIHostingController(rootView: strip).sizeThatFits(in: CGSize(width: room, height: 400)).width
                #expect(width <= room + 0.5, "\(w)x\(h) \(level): \(width) of \(room)")
            }
        }
    }
}
