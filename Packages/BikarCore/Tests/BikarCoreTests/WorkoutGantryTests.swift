import XCTest
@testable import BikarCore

/// The gantry that marks a workout's next stage across the road (BikarCore/Model/WorkoutGantry.swift): its colours,
/// which changes get one, and where it stands as you ride up to it.
final class WorkoutGantryTests: XCTestCase {
    private typealias Kind = WorkoutGantry.Kind

    private func step(_ role: WorkoutStep.Role, _ seconds: Double, _ from: Double, _ to: Double? = nil, free: Bool? = nil) -> WorkoutStep {
        WorkoutStep(role: role, seconds: seconds, from: from, to: to ?? from, label: role.rawValue, free: free)
    }

    private func workout(_ steps: [WorkoutStep]) -> Workout {
        Workout(id: "test", name: "Test", focus: .mixed, summary: "", steps: Workout.numbered(steps), origin: .built)
    }

    /// Rides `w` at `speed(t)` metres a second from the start to `until`, ten ticks a second, and returns every gantry
    /// put up: when it went up, the change it marks, its colour, where it stood when it went up and as the change came,
    /// where the rider was as the change came, and when it came down.
    private struct Up { var up: Double; var at: Double; var kind: Kind; var placed: Double; var atChange: Double?; var riderAtChange: Double?; var down: Double? }

    private func ride(_ marks: [WorkoutGantry.Mark], until: Double, from start: Double = 0, speed: (Double) -> Double,
                      check: (WorkoutGantry.Shown?, WorkoutGantry.Shown?, Double, Double) -> Void = { _, _, _, _ in }) -> [Up] {
        var g = WorkoutGantry()
        var ups: [Up] = []
        var t = start, d = 0.0
        var before: WorkoutGantry.Shown?
        let dt = 0.1
        g.update(marks, clock: t, distance: d)
        while t < until {
            d += speed(t) * dt
            t += dt
            let now = g.update(marks, clock: t, distance: d)
            check(before, now, t, d)
            if let n = now, before?.at != n.at || before?.kind != n.kind {
                if let b = before, ups.last?.at == b.at { ups[ups.count - 1].down = t }
                ups.append(Up(up: t, at: n.at, kind: n.kind, placed: n.distance))
            } else if now == nil, let b = before, ups.last?.at == b.at {
                ups[ups.count - 1].down = t
            }
            if let n = now, abs(t - n.at) < dt / 2 + 1e-9 {
                ups[ups.count - 1].atChange = n.distance
                ups[ups.count - 1].riderAtChange = d
            }
            before = now
        }
        return ups
    }

    // MARK: Colours

    func testTheColourRule() {
        XCTAssertEqual(WorkoutGantry.kind(of: step(.work, 180, 1.1)), .tough)
        XCTAssertEqual(WorkoutGantry.kind(of: step(.work, 720, 0.80)), .tough, "a tempo effort is tough")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.work, 15, 1.7, free: true)), .tough, "a free sprint")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.work, 60, 0.62)), .easy, "a recovery ride's spin-up isn't")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.work, 120, 0.70)), .easy, "nor a cadence drill at endurance power")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.warmup, 20, 0.95)), .tough, "a warm-up's opener")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.warmup, 540, 0.45, 0.72)), .easy)
        XCTAssertEqual(WorkoutGantry.kind(of: step(.steady, 600, 0.90)), .tough, "steady at sweet spot is tough")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.steady, 1800, 0.68)), .easy)
        XCTAssertEqual(WorkoutGantry.kind(of: step(.steady, 300, 0.65, free: true)), .easy, "a free ride")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.rest, 240, 0.55)), .easy)
        XCTAssertEqual(WorkoutGantry.kind(of: step(.rest, 45, 0.85)), .easy, "a crit's hard-ish bunch riding is still between the efforts")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.cooldown, 360, 0.6, 0.4)), .coolDown)
        XCTAssertEqual(WorkoutGantry.kind(of: step(.ramp, 60, 0.5)), .easy, "the ramp test's first steps are easy")
        XCTAssertEqual(WorkoutGantry.kind(of: step(.ramp, 60, 1.0)), .tough)
    }

    /// Every workout that comes with Bikar: the warm-up's end into the first hard set is red, the cool-down green, and
    /// no two changes left closer than they should be.
    func testTheLibrarysWarmUpsEndRedAndCoolDownsGreen() {
        for w in Workout.library {
            let marks = WorkoutGantry.marks(w)
            XCTAssertEqual(marks.map(\.at), marks.map(\.at).sorted(), w.id)
            // The first step after the warm-up.
            if let i = w.steps.firstIndex(where: { $0.role != .warmup }), i > 0, WorkoutGantry.kind(of: w.steps[i]) == .tough {
                XCTAssertEqual(marks.first { abs($0.at - w.starts[i]) < 0.01 }?.kind, .tough, "\(w.id): out of the warm-up into the first effort")
            }
            if let c = w.steps.lastIndex(where: { $0.role == .cooldown }), c > 0 {
                XCTAssertEqual(marks.last { $0.kind == .coolDown }?.at ?? -1, w.starts[c], accuracy: 0.01, "\(w.id): into the cool-down")
                XCTAssertEqual(marks.last?.kind, .coolDown, "\(w.id): nothing after the cool-down starts")
            }
            for (a, b) in zip(marks, marks.dropFirst()) where a.kind == b.kind || b.kind == .easy {
                XCTAssertGreaterThanOrEqual(b.at - a.at, WorkoutGantry.minGap - 1e-6, "\(w.id): \(a) then \(b)")
            }
        }
    }

    // MARK: Which changes

    func testShortStepsAreThinnedToTheEfforts() {
        // A Tabata: 8 × 20 s on, 10 s off, then three minutes easy and the cool-down.
        var steps = [step(.warmup, 600, 0.45, 0.75)]
        for k in 0..<8 {
            steps.append(step(.work, 20, 1.5))
            if k < 7 { steps.append(step(.rest, 10, 0.5)) }
        }
        steps += [step(.rest, 180, 0.5), step(.cooldown, 300, 0.6, 0.4)]
        let marks = WorkoutGantry.marks(workout(steps))
        let efforts = (0..<8).map { 600.0 + Double($0) * 30 }
        XCTAssertEqual(marks.filter { $0.kind == .tough }.map(\.at), efforts, "a red gantry at the start of every effort")
        XCTAssertEqual(marks.filter { $0.kind == .easy }.map(\.at), [830], "the 10 s rests go without; the long one after gets one")
        XCTAssertEqual(marks.filter { $0.kind == .coolDown }.map(\.at), [1010])

        // 30 s on, 30 s off: room for both, in turn.
        var thirties = [step(.warmup, 600, 0.45, 0.75)]
        for k in 0..<6 {
            thirties.append(step(.work, 30, 1.2))
            if k < 5 { thirties.append(step(.rest, 30, 0.5)) }
        }
        thirties.append(step(.cooldown, 300, 0.6, 0.4))
        let m30 = WorkoutGantry.marks(workout(thirties))
        XCTAssertEqual(m30.count, 12)
        let turns = Array(repeating: [Kind.tough, .easy], count: 6).flatMap { $0 }
        XCTAssertEqual(m30.map(\.kind), Array(turns.dropLast()) + [.coolDown])
    }

    func testTheCoolDownKeepsItsGantryAfterAShortLastEffort() {
        // A last 15 s sprint straight into the cool-down: both kept.
        let w = workout([step(.warmup, 600, 0.45, 0.75), step(.work, 15, 1.7, free: true), step(.cooldown, 300, 0.6, 0.4)])
        XCTAssertEqual(WorkoutGantry.marks(w), [.init(at: 600, kind: .tough), .init(at: 615, kind: .coolDown)])
    }

    func testGroupWorkoutsMarkEveryChangeOfTarget() {
        for style in IntervalStyle.allCases {
            for minutes in [30, 45, 60, 90] {
                let e = EventSpec(mode: .groupWorkout, mapID: "lakeside", laps: 0, start: Date(timeIntervalSince1970: 0), minutes: minutes, workout: style)
                let marks = WorkoutGantry.marks(groupWorkout: e)
                let total = Double(minutes) * 60
                XCTAssertEqual(marks.last, .init(at: total - 300, kind: .coolDown), "\(style) \(minutes)")
                XCTAssertGreaterThanOrEqual(marks.first?.at ?? 0, 300, "\(style) \(minutes): nothing in the warm-up")
                for m in marks {
                    // Each is where the target changes, and its colour is the target's after it.
                    let before = e.workoutPct(at: m.at - 0.25) ?? 0, after = e.workoutPct(at: m.at + 0.25) ?? 0
                    XCTAssertNotEqual(before, after, accuracy: 0.001, "\(style) \(minutes) at \(m.at)")
                    if m.kind == .tough { XCTAssertGreaterThanOrEqual(after, 0.76, "\(style) \(minutes) at \(m.at)") }
                    if m.kind == .easy { XCTAssertLessThan(after, 0.76, "\(style) \(minutes) at \(m.at)") }
                }
                // The first effort is red.
                if let first = (0..<Int(total)).first(where: { (e.workoutPct(at: Double($0) + 0.5) ?? 0) >= 0.76 }) {
                    XCTAssertTrue(marks.contains { $0.kind == .tough && abs($0.at - Double(first)) <= 0.51 }, "\(style) \(minutes): first effort")
                }
            }
        }
    }

    // MARK: Where it stands

    func testItStandsWhereYoullBeAsTheStageChanges() {
        let w = workout([step(.warmup, 600, 0.45, 0.75), step(.work, 300, 1.05), step(.cooldown, 300, 0.6, 0.4)])
        var moved = 0.0
        let ups = ride(WorkoutGantry.marks(w), until: 1200, speed: { _ in 10 }) { before, now, _, _ in
            if let b = before, let n = now, b.at == n.at { moved = max(moved, abs(n.distance - b.distance)) }
        }
        XCTAssertEqual(ups.count, 2)
        // Up 30 s before the change, 300 m ahead, where you are as it changes, and steady all the way.
        XCTAssertEqual(ups[0].kind, .tough)
        XCTAssertEqual(ups[0].up, 570, accuracy: 0.11)
        XCTAssertEqual(ups[0].placed, 6000, accuracy: 1.5)
        XCTAssertEqual(ups[0].atChange ?? 0, ups[0].riderAtChange ?? -100, accuracy: 1.5)
        XCTAssertLessThan(moved, 0.05, "at a steady speed it never moves")
        // Down once you (and the camera behind you) are through it.
        XCTAssertEqual(ups[0].down ?? 0, 600 + WorkoutGantry.passMargin / 10, accuracy: 0.2)
        // The last stage: green into the cool-down, and nothing after it.
        XCTAssertEqual(ups[1].kind, .coolDown)
        XCTAssertEqual(ups[1].at, 900)
        XCTAssertNotNil(ups[1].down)
    }

    func testASpeedChangeMovesItGentlyAndItStillLandsWhereYouAre() {
        let w = workout([step(.warmup, 600, 0.45, 0.75), step(.work, 300, 1.05), step(.cooldown, 300, 0.6, 0.4)])
        for (a, b) in [(10.0, 7.0), (7.0, 10.0), (12.0, 9.0)] {
            var fastest = 0.0, heldMoved = false
            let ups = ride(WorkoutGantry.marks(w), until: 700, speed: { $0 < 575 ? a : b }) { before, now, t, d in
                guard let p = before, let n = now, p.at == n.at else { return }
                fastest = max(fastest, abs(n.distance - p.distance) / 0.1)
                // Held still in its last seconds and its last few dozen metres.
                if n.at - t < 4 - 0.11 || p.distance - d < 30 { heldMoved = heldMoved || abs(n.distance - p.distance) > 1e-9 }
            }
            let first = ups[0]
            // A fifth of your speed, or a fortieth of the way to it a second (at most 30 s of riding away).
            XCTAssertLessThanOrEqual(fastest, 0.025 * 30 * max(a, b) + 0.01, "\(a)→\(b): moved too fast")
            XCTAssertFalse(heldMoved, "\(a)→\(b): moved when close")
            // Where it stood against where you were as the change came (or, a little faster, through it a moment early).
            if let g = first.atChange, let r = first.riderAtChange {
                XCTAssertEqual(g, r, accuracy: 12, "\(a)→\(b)")
            } else {
                XCTAssertNotNil(first.down, "\(a)→\(b)")
                XCTAssertGreaterThan(first.down ?? 0, 600 - 3, "\(a)→\(b): through it no more than a few seconds early")
            }
        }
    }

    /// Setting off (the start of a ride, after a stop): the smoothed speed trails the real one, so the gantry waits for it
    /// to settle, and is let go if it doesn't in time; stopped (a group workout's clock runs on), none goes up at all.
    func testSettingOffItWaitsForASteadySpeed() {
        let marks: [WorkoutGantry.Mark] = [.init(at: 600, kind: .tough)]
        for (from, push) in [(560.0, 0.3), (565, 0.6), (572, 0.6), (575, 0.3), (585, 1.0)] {
            let ups = ride(marks, until: 620, from: 540, speed: { $0 < from ? 0 : min(1 + push * ($0 - from), 9) })
            for u in ups {
                XCTAssertGreaterThanOrEqual(u.up, from + 3, "set off at \(from): not while standing still")
                if let g = u.atChange, let r = u.riderAtChange {
                    XCTAssertEqual(g, r, accuracy: 3, "set off at \(from)")
                } else {
                    XCTAssertGreaterThan(u.down ?? 0, 599, "set off at \(from): not ridden through early")
                }
            }
        }
        // Standing still the whole time: nothing.
        XCTAssertTrue(ride(marks, until: 620, from: 540, speed: { _ in 0 }).isEmpty)
    }

    func testOneAtATimeAndNeverAtYourWheel() {
        // 30 s on, 30 s off, at 9 m/s.
        var steps = [step(.warmup, 600, 0.45, 0.75)]
        for k in 0..<8 {
            steps.append(step(.work, 30, 1.2))
            if k < 7 { steps.append(step(.rest, 30, 0.5)) }
        }
        steps.append(step(.cooldown, 300, 0.6, 0.4))
        let w = workout(steps)
        let ups = ride(WorkoutGantry.marks(w), until: 1500, speed: { _ in 9 })
        XCTAssertEqual(ups.count, 16)
        for (a, b) in zip(ups, ups.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.up, a.down ?? .infinity, "the next goes up only once the last is down")
            XCTAssertGreaterThanOrEqual(b.at - b.up, WorkoutGantry.minLead, "and not at your wheel")
            XCTAssertNotEqual(a.kind, b.kind, "red and yellow in turn, then green")
        }
        XCTAssertEqual(ups.last?.kind, .coolDown)
    }

    func testAChangeTooCloseIsLetGo() {
        // Two changes 12 s apart that both keep their gantries (an effort, then the cool-down): the second would go up
        // too close once the first is down, so it's let go rather than springing up at the wheel.
        let marks: [WorkoutGantry.Mark] = [.init(at: 600, kind: .tough), .init(at: 609, kind: .coolDown)]
        let ups = ride(marks, until: 700, speed: { _ in 10 })
        XCTAssertEqual(ups.map(\.at), [600])
    }

    func testPausedItStandsStill() {
        let marks: [WorkoutGantry.Mark] = [.init(at: 600, kind: .tough)]
        var g = WorkoutGantry()
        var t = 560.0, d = 5600.0
        g.update(marks, clock: t, distance: d)
        for _ in 0..<150 { t += 0.1; d += 1; g.update(marks, clock: t, distance: d) }
        let up = g.shown
        XCTAssertNotNil(up)
        // Stopped: the clock and the road stand still, and so does it.
        for _ in 0..<600 { g.update(marks, clock: t, distance: d) }
        XCTAssertEqual(g.shown, up)
    }

    func testAnEditedWorkoutMovesTheGantry() {
        let w = workout([step(.warmup, 600, 0.6), step(.work, 300, 1.05), step(.cooldown, 300, 0.6, 0.4)])
        var g = WorkoutGantry()
        var marks = WorkoutGantry.marks(w)
        var t = 550.0, d = 5500.0
        g.update(marks, clock: t, distance: d)
        while t < 585 { t += 0.1; d += 1; g.update(marks, clock: t, distance: d) }
        XCTAssertEqual(g.shown?.at, 600)
        XCTAssertEqual(g.shown?.kind, .tough)
        // A ramped warm-up stretched instead gets a level minute after it: the change still comes now, but into that
        // minute, so the gantry there turns yellow.
        let ramped = workout([step(.warmup, 600, 0.45, 0.75), step(.work, 300, 1.05), step(.cooldown, 300, 0.6, 0.4)])
        var r = g
        let stretched = r.update(WorkoutGantry.marks(ramped.extending(at: t, by: 60)), clock: t + 0.1, distance: d + 1)
        XCTAssertEqual(stretched?.at, 600)
        XCTAssertEqual(stretched?.kind, .easy)
        XCTAssertEqual(stretched?.distance ?? 0, 6000, accuracy: 1.5, "where it stood")
        // A minute more of a level warm-up: the change is now a minute and a quarter off, so the gantry comes down.
        marks = WorkoutGantry.marks(w.extending(at: t, by: 60))
        XCTAssertNil(g.update(marks, clock: t + 0.1, distance: d + 1))
        t += 0.1; d += 1
        while t < 640 { t += 0.1; d += 1; g.update(marks, clock: t, distance: d) }
        XCTAssertEqual(g.shown?.at ?? 0, 660, accuracy: 0.01, "and goes up again for the change where it now is")
        XCTAssertEqual(g.shown?.distance ?? 0, d + 10 * (660 - t), accuracy: 2)

        // The step skipped: the change comes now, too close for a gantry; the next is the cool-down's.
        var h = WorkoutGantry()
        var m2 = WorkoutGantry.marks(w)
        t = 550; d = 5500
        h.update(m2, clock: t, distance: d)
        while t < 585 { t += 0.1; d += 1; h.update(m2, clock: t, distance: d) }
        m2 = WorkoutGantry.marks(w.skipping(at: t))
        XCTAssertNil(h.update(m2, clock: t + 0.1, distance: d + 1))
    }
}
