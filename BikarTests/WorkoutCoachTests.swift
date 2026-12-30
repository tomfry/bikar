import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Every library workout and the ramp test.
private let scripted = Workout.library + [Workout.rampTest]

/// The workout coach: each workout says its own lines at fixed times (`WorkoutScripts`), spaced out, never quiet for
/// long, with a bigger push for the last set and the last effort. Workouts without a script get lines from their steps.
struct WorkoutCoachTests {
    // MARK: Helpers

    /// The rules every plan keeps, scripted or not: inside the workout, at least `minGap` apart, never quiet for
    /// longer than `maxQuiet`, and the words fit the screen.
    private func keepsTheRules(_ w: Workout, _ what: String) {
        let cues = WorkoutCoach(w).cues
        #expect(!cues.isEmpty, "\(what): no calls")
        for c in cues {
            #expect(c.at > 0 && c.at <= w.duration + 1e-6, "\(what): \(c.call.text) at \(c.at) is outside the workout")
        }
        for (a, b) in zip(cues, cues.dropFirst()) {
            #expect(b.at - a.at >= WorkoutCoach.minGap, "\(what): \(a.call.text) and \(b.call.text) only \(b.at - a.at) s apart")
        }
        let times = [0] + cues.map(\.at) + [w.duration]
        for (a, b) in zip(times, times.dropFirst()) {
            #expect(b - a <= WorkoutCoach.maxQuiet + 1e-6, "\(what): quiet for \(Int(b - a)) s from \(Format.clock(a))")
        }
        for c in cues {
            #expect(c.call.text.count <= 22, "\(what): title too long for the screen: \(c.call.text)")
            #expect((c.call.detail ?? "").count <= 48, "\(what): detail too long for one line: \(c.call.detail ?? "")")
            #expect((c.call.spoken ?? "").count <= 110, "\(what): too much to say: \(c.call.spoken ?? "")")
        }
    }

    /// The call at an effort's start, if there is one.
    private func start(of i: Int, in w: Workout, _ cues: [WorkoutCoach.Cue]) -> WorkoutCoach.Cue? {
        cues.first { $0.step == i && abs($0.at - w.starts[i]) < 1e-6 }
    }

    // MARK: The library's scripts

    @Test func everyWorkoutHasItsOwnScript() {
        // Every step of every one says its own words (or is quiet on purpose): none falls back to the standard lines.
        for w in scripted {
            for s in w.steps { #expect(s.calls != nil, "\(w.id): \(s.label) has no calls of its own") }
            #expect(w.finish != nil, "\(w.id) has no last word of its own")
        }
        #expect(Workout.library.count == 107)
        #expect(WorkoutCatalog.bundled.problems.isEmpty, "\(WorkoutCatalog.bundled.problems)")
    }

    @Test(arguments: scripted) func everyCallFallsInsideTheWorkout(_ w: Workout) {
        let cues = WorkoutCoach(w).cues
        for c in cues { #expect(c.at > 0 && c.at <= w.duration, "\(w.id): \(c.call.text) at \(c.at)") }
        #expect(cues.last?.at == w.duration && cues.last?.call.style == .done, "\(w.id) ends with its last word as the clock runs out")
    }

    @Test(arguments: scripted) func noTwoCallsAreCloserThanTwelveSeconds(_ w: Workout) {
        let cues = WorkoutCoach(w).cues
        for (a, b) in zip(cues, cues.dropFirst()) {
            #expect(b.at - a.at >= 12, "\(w.id): \(a.call.text) at \(Format.clock(a.at)) and \(b.call.text) \(b.at - a.at) s later")
        }
    }

    @Test(arguments: scripted) func neverQuietForMoreThanTwoAndAHalfMinutes(_ w: Workout) {
        let times = [0] + WorkoutCoach(w).cues.map(\.at) + [w.duration]
        for (a, b) in zip(times, times.dropFirst()) {
            #expect(b - a <= 150, "\(w.id): quiet for \(Int(b - a)) s from \(Format.clock(a))")
        }
    }

    /// Each script is timed as it's written: no line is dropped for crowding another, and no check-in is needed to
    /// fill a silence.
    @Test(arguments: scripted) func scriptsAreSaidAsWritten(_ w: Workout) {
        let said = WorkoutCoach(w).cues
        #expect(said == WorkoutScripts.lines(for: w), "\(w.id): the plan differs from its script")
        #expect(!said.contains { $0.source == .checkIn }, "\(w.id) needed a check-in")
    }

    @Test(arguments: scripted) func theWordsFitTheScreen(_ w: Workout) {
        keepsTheRules(w, w.id)
    }

    @Test(arguments: scripted) func theLastSetAndTheLastEffortGetAnExtraPush(_ w: Workout) throws {
        guard let last = w.steps.lastIndex(where: { $0.role == .work }) else { return }
        let cues = WorkoutCoach(w).cues
        let go = try #require(start(of: last, in: w, cues), "\(w.id): no call as the last effort starts")
        #expect(go.call.style == .go)
        #expect(go.call.text.contains("LAST") || go.call.text.contains("FINAL"), "\(w.id): the last effort starts with \(go.call.text)")
        let s = w.steps[last]
        // The first effort of the last set, where it isn't the last effort itself, says it's the last set.
        if let sets = s.setCount, sets > 1,
           let first = w.steps.firstIndex(where: { $0.role == .work && $0.set == sets && $0.rep == 1 }), first != last {
            let go = try #require(start(of: first, in: w, cues), "\(w.id): no call as the last set starts")
            #expect(go.call.text.contains("LAST SET"), "\(w.id): the last set starts with \(go.call.text)")
        }
        // The last effort pushes at least as often as the first of its kind, and an effort of any length gets a push.
        func pushes(_ i: Int) -> Int { cues.filter { $0.step == i && $0.call.style == .push }.count }
        if let twin = w.steps.firstIndex(where: { $0.role == .work && $0.label == s.label && $0.seconds == s.seconds }), twin != last {
            #expect(pushes(last) >= pushes(twin), "\(w.id): \(pushes(last)) pushes in the last effort, \(pushes(twin)) in the first")
        }
        if s.seconds >= 30 { #expect(pushes(last) >= 1, "\(w.id): no push in the last effort") }
    }

    @Test(arguments: scripted) func theWarmUpComesBeforeTheFirstEffort(_ w: Workout) throws {
        let cues = WorkoutCoach(w).cues
        let firstHard = try #require(w.steps.firstIndex { $0.role == .work || $0.role == .ramp })
        let warmUp = cues.filter { w.steps[$0.step].role == .warmup }
        #expect(warmUp.count >= 3, "\(w.id): only \(warmUp.count) lines in the warm-up")
        for c in warmUp { #expect(c.at < w.starts[firstHard], "\(w.id): \(c.call.text) is after the first effort starts") }
        // It opens with the warm-up, straight away.
        let first = try #require(cues.first)
        #expect(w.steps[first.step].role == .warmup && first.at <= 5, "\(w.id) opens with \(first.call.text) at \(first.at)")
        // Until the warm-up's over, it's the warm-up's lines, and the call to get ready for what comes next.
        let after = try #require(w.steps.firstIndex { $0.role != .warmup })
        for c in cues where c.at < w.starts[after] {
            #expect(w.steps[c.step].role == .warmup || c.step == after, "\(w.id): \(c.call.text) during the warm-up")
        }
    }

    @Test(arguments: scripted) func everyEffortStartsWithACall(_ w: Workout) {
        let cues = WorkoutCoach(w).cues
        for (i, s) in w.steps.enumerated() where s.role == .work || s.role == .ramp {
            #expect(start(of: i, in: w, cues) != nil, "\(w.id): nothing said as \(s.label) starts at \(Format.clock(w.starts[i]))")
        }
    }

    /// The cadence a step asks for is in the script, so nothing needs shouting about it on the fly.
    @Test(arguments: scripted) func cadenceTargetsAreInTheScript(_ w: Workout) {
        let cues = WorkoutCoach(w).cues
        for (i, s) in w.steps.enumerated() {
            guard let rpm = s.cadence else { continue }
            #expect(cues.contains { $0.step == i && "\($0.call.text) \($0.call.detail ?? "")".contains("\(rpm)") },
                    "\(w.id): \(s.label) asks for \(rpm) rpm and nothing says so")
        }
    }

    @Test(arguments: scripted) func thePlanIsTheSameEveryTime(_ w: Workout) throws {
        #expect(WorkoutCoach(w).cues == WorkoutCoach(w).cues)
        // The same workout read back from a file plans the same, word for word.
        let copy = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(w))
        #expect(WorkoutCoach(copy).cues == WorkoutCoach(w).cues)
    }

    // MARK: The ramp test

    @Test func theRampTestIsScriptedByLevel() {
        let w = Workout.rampTest
        let cues = WorkoutCoach(w).cues
        for (i, s) in w.steps.enumerated() where s.role == .ramp {
            let level = cues.first { $0.step == i && $0.at == w.starts[i] }
            let n = Int(s.label.split(separator: " ").last ?? "") ?? 0
            #expect(level?.call.text == (n == 1 ? "THE RAMP STARTS" : "STEP \(n) · \(Int((s.from * 100).rounded()))%"))
            // The hard part gets a second word halfway through each minute.
            #expect(cues.contains { $0.step == i && $0.at == w.starts[i] + 30 } == (s.from > 1.1), "\(s.label)")
        }
    }

    @Test func theRampTestEndsWhenYouDo() throws {
        let w = Workout.rampTest
        let step13 = try #require(w.steps.firstIndex { $0.label == "Step 13" })
        // You can't hold 118%, 25 s into it: the rest of the ramp goes, and the cool-down follows.
        let ended = w.endingRamp(at: w.starts[step13] + 25)
        let cool = try #require(ended.steps.firstIndex { $0.role == .cooldown })
        let cues = WorkoutCoach(ended).cues
        keepsTheRules(ended, "ramp test ended at step 13")
        #expect(!cues.contains { ended.steps[$0.step].role == .ramp && $0.at > ended.starts[cool] }, "nothing about the ramp after it's over")
        #expect(!cues.contains { $0.step == step13 && $0.at > w.starts[step13] }, "step 13's half-minute line went with the rest of the minute")
        // The ride says your threshold as the ramp ends: the cool-down leaves room for it.
        let next = try #require(cues.first { $0.at > ended.starts[cool] })
        #expect(next.at - ended.starts[cool] >= WorkoutCoach.minGap)
        #expect(cues.last?.call.text == "TEST COMPLETE")
        // However far you get.
        let rampEnd = try #require(w.steps.firstIndex { $0.role == .cooldown })
        for t in stride(from: w.starts[1] + 5, to: w.starts[rampEnd], by: 41) { keepsTheRules(w.endingRamp(at: t), "ramp test ended at \(Int(t)) s") }
    }

    // MARK: Workouts without a script

    @Test func builtAndImportedWorkoutsGetLinesFromTheirSteps() throws {
        let zwo = """
        <workout_file><name>Saturday Special</name><workout>
        <Warmup Duration="600" PowerLow="0.4" PowerHigh="0.75"/>
        <SteadyState Duration="300" Power="0.7" Cadence="95"/>
        <IntervalsT Repeat="6" OnDuration="45" OffDuration="75" OnPower="1.15" OffPower="0.5"/>
        <SteadyState Duration="1200" Power="0.92"/>
        <IntervalsT Repeat="3" OnDuration="600" OffDuration="180" OnPower="0.88" OffPower="0.55" Cadence="90"/>
        <FreeRide Duration="900"/>
        <IntervalsT Repeat="8" OnDuration="20" OffDuration="10" OnPower="1.5" OffPower="0.4"/>
        <Cooldown Duration="480" PowerLow="0.65" PowerHigh="0.4"/>
        </workout></workout_file>
        """
        let imported = try WorkoutImport.read(Data(zwo.utf8), filename: "saturday.zwo", ftp: 250)
        let built = WorkoutDraft().build(id: "built-1")
        // A library workout with its words taken out gets the standard lines in their place.
        let thr = try #require(Workout.find("thr-45"))
        let bare = thr.with(steps: thr.steps.map { var s = $0; s.calls = nil; return s })
        for (w, what) in [(imported, "imported"), (built, "built"), (bare, "thr-45 without its words")] {
            #expect(w.steps.allSatisfy { $0.calls == nil }, "\(what) has calls of its own")
            keepsTheRules(w, what)
            let cues = WorkoutCoach(w).cues
            #expect(WorkoutCoach(w).cues == cues, "\(what): the same every time")
            for (i, s) in w.steps.enumerated() where s.role == .work {
                #expect(start(of: i, in: w, cues)?.call.style == .go, "\(what): no GO as \(s.label) starts")
            }
            let last = try #require(w.steps.lastIndex { $0.role == .work })
            #expect(start(of: last, in: w, cues)?.call.text.hasPrefix("LAST ONE") == true, "\(what): the last effort gets no push")
            for (i, s) in w.steps.enumerated() where s.role == .work && s.cadence != nil {
                #expect(cues.contains { $0.step == i && ($0.call.detail ?? "").contains("\(s.cadence!) rpm") }, "\(what): \(s.label) cadence unsaid")
            }
        }
        // A built workout with nothing but a warm-up and a cool-down still talks.
        var draft = WorkoutDraft()
        draft.blocks = [.new(.warmup), .new(.cooldown)]
        keepsTheRules(draft.build(id: "built-2"), "built without efforts")
    }

    // MARK: Changing the workout as you ride

    /// Going again, a minute more and skipping change the steps under the clock; the lines move with them.
    @Test(arguments: Workout.library) func changesAsYouRideKeepTheRules(_ w: Workout) throws {
        let first = try #require(w.steps.firstIndex { $0.role == .work })
        let mid = w.starts[first] + w.steps[first].seconds / 2
        var changed: [(String, Workout)] = [
            ("three minutes more warm-up", w.extending(at: 30, by: 60).extending(at: 30, by: 60).extending(at: 30, by: 60)),
            ("two minutes more of the first effort", w.extending(at: mid, by: 60).extending(at: mid, by: 60)),
            ("warm-up skipped", w.skipping(at: 40)),
            ("first effort skipped", w.skipping(at: mid)),
            ("five minutes more cool-down", w.extending(at: w.duration - 30, by: 300)),
        ]
        if let again = w.repeating(at: mid) { changed.append(("one more effort", again)) }
        for (what, c) in changed {
            keepsTheRules(c, "\(w.id), \(what)")
            // Still its own words where its steps were, and its last effort is still the one with the extra push.
            #expect(c.steps.filter { $0.calls != nil }.count >= w.steps.count - 1, "\(w.id), \(what): lost its words")
            if let last = c.steps.lastIndex(where: { $0.role == .work }), let go = start(of: last, in: c, WorkoutCoach(c).cues) {
                #expect(go.call.text.contains("LAST") || go.call.text.contains("FINAL"), "\(w.id), \(what): last effort starts with \(go.call.text)")
            }
        }
    }
}
