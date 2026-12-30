import XCTest
@testable import BikarCore

/// The workout builder's blocks and targets, heart-rate zones in workout files, the Zwift (.zwo) export, and the coach's
/// live hints in a workout.
final class WorkoutBuilderTests: XCTestCase {
    // MARK: Blocks

    func testEveryKindOfBlockBuildsTheStepsItDescribes() throws {
        var intervals = WorkoutDraft.Block.new(.intervals)
        intervals.reps = 4
        intervals.onSeconds = 60
        intervals.offSeconds = 60
        intervals.sets = 3
        intervals.setRestSeconds = 300
        intervals.cadence = 100
        var ramp = WorkoutDraft.Block.new(.ramp)
        ramp.cadence = 85
        var free = WorkoutDraft.Block.new(.freeRide)
        free.seconds = 900
        let draft = WorkoutDraft(name: "All of it", blocks: [.new(.warmup), .new(.steady), intervals, .new(.sprints), ramp, free, .new(.cooldown)])
        let w = draft.build(id: "built-all", ftp: 250)
        XCTAssertEqual(w.duration, draft.duration, accuracy: 0.001)
        let oneSet: Double = 4 * 60 + 3 * 60
        XCTAssertEqual(intervals.duration, 3 * oneSet + 2 * 300, accuracy: 0.001)
        // Three sets of four, then the sprints as a set of their own.
        let efforts = w.steps.filter { $0.role == .work }
        XCTAssertEqual(efforts.count, 12 + 6)
        XCTAssertEqual(efforts.compactMap(\.setCount).first, 4)
        XCTAssertEqual(efforts.prefix(12).map { $0.set ?? 0 }, [1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3])
        XCTAssertEqual(efforts.prefix(12).map { $0.rep ?? 0 }, [1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4])
        XCTAssert(efforts.prefix(12).allSatisfy { $0.cadence == 100 })
        XCTAssertEqual(w.steps.filter { $0.role == .rest && $0.seconds == 300 }.count, 2, "five minutes easy between the sets")
        // The free ride is free, and not a sprint the rider can choose to have held.
        let ride = try XCTUnwrap(w.steps.first { $0.label == "Free ride" })
        XCTAssert(ride.isFree)
        XCTAssertFalse(ride.isShortFree)
        XCTAssertEqual(ride.seconds, 900)
        XCTAssert(w.steps.filter { $0.cue == .sprint }.allSatisfy(\.isShortFree))
        let rampStep = try XCTUnwrap(w.steps.first { $0.label == "Ramp" })
        XCTAssertEqual(rampStep.from, 0.7, accuracy: 0.001)
        XCTAssertEqual(rampStep.to, 1.0, accuracy: 0.001)
        XCTAssertEqual(rampStep.cadence, 85)
        XCTAssertEqual(w.origin, .built)
        XCTAssertFalse(w.summary.isEmpty)
        // A draft round-trips, every field.
        XCTAssertEqual(try JSONDecoder().decode(WorkoutDraft.self, from: JSONEncoder().encode(draft)), draft)
    }

    func testTargetsInWattsAndHeartZones() throws {
        var steady = WorkoutDraft.Block.new(.steady)
        steady.pct = 0.72
        steady.setTarget(.watts, ftp: 250)
        XCTAssertEqual(steady.target, .watts)
        XCTAssertEqual(steady.watts, 180, "72% of 250 W, to the nearest 5 W")
        steady.watts = 200
        XCTAssertEqual(steady.level(ftp: 250), 0.8, accuracy: 0.0001)
        XCTAssertEqual(steady.level(ftp: 200), 1.0, accuracy: 0.0001, "watts are a share of the FTP it's built at")
        steady.setTarget(.ftp, ftp: 250)
        XCTAssertEqual(steady.pct, 0.8, accuracy: 0.0001)

        steady.setTarget(.heart, ftp: 250)
        XCTAssertEqual(steady.target, .heart)
        XCTAssertEqual(steady.heartZone, 3, "80% is nearest a zone 3 effort")
        steady.heartZone = 2
        let w = WorkoutDraft(name: "Zone two", blocks: [.new(.warmup), steady, .new(.cooldown)]).build(id: "built-z2", ftp: 250)
        let s = try XCTUnwrap(w.steps.first { $0.role == .steady })
        XCTAssertEqual(s.heartZone, 2)
        XCTAssertEqual(s.from, HeartZone.z2.typicalPower, accuracy: 0.0001, "starts at the zone's usual power")
        XCTAssertEqual(s.label, "Endurance")
        XCTAssertNil(w.steps.first?.heartZone)
        // A kind that can't take a heart-rate zone keeps its target.
        var sprints = WorkoutDraft.Block.new(.sprints)
        sprints.setTarget(.heart, ftp: 250)
        XCTAssertEqual(sprints.target, .ftp)
    }

    /// A block saved before the builder grew reads with the new fields at their defaults.
    func testBlocksSavedBeforeTheNewFieldsStillRead() throws {
        let old = """
        {"name": "Old one", "blocks": [{"id": "6B29FC40-CA47-1067-B31D-00DD010662DA", "kind": "intervals", "seconds": 300, "pct": 1.05,
          "fromPct": 0.6, "reps": 5, "onSeconds": 180, "offSeconds": 120, "offPct": 0.5, "cadence": 0}]}
        """
        let draft = try JSONDecoder().decode(WorkoutDraft.self, from: Data(old.utf8))
        let b = try XCTUnwrap(draft.blocks.first)
        XCTAssertEqual(b.reps, 5)
        XCTAssertEqual(b.pct, 1.05)
        XCTAssertEqual(b.target, .ftp)
        XCTAssertEqual(b.sets, 1)
        XCTAssertEqual(draft.build(id: "old").workCount, 5)
    }

    // MARK: Heart-rate zones in files

    func testAWorkoutFileCarriesHeartZones() throws {
        func file(_ step: String) -> Data {
            Data("{\"format\": \"bikar-workout\", \"version\": 1, \"id\": \"z\", \"name\": \"Z\", \"steps\": [{\"type\": \"warmup\", \"duration\": 300, \"from\": 45, \"to\": 65}, \(step), {\"type\": \"cooldown\", \"duration\": 300, \"from\": 60, \"to\": 40}]}".utf8)
        }
        let w = try WorkoutFile.decode(file("{\"type\": \"steady\", \"duration\": \"20:00\", \"power\": 65, \"heartZone\": 2}")).workout
        XCTAssertEqual(w.steps[1].heartZone, 2)
        let back = try WorkoutFile.decode(WorkoutFile.encode(w)).workout
        XCTAssertEqual(back, w)
        XCTAssert(String(decoding: WorkoutFile.encode(w), as: UTF8.self).contains("\"heartZone\": 2"))
        XCTAssertThrowsError(try WorkoutFile.decode(file("{\"type\": \"steady\", \"duration\": 60, \"power\": 65, \"heartZone\": 7}")))
        XCTAssert(w.outline.contains { $0.text.contains("heart zone 2") }, "\(w.outline.map(\.text))")
    }

    // MARK: Zwift export

    /// Every library workout and a built one go out as .zwo and come back as the same session: the same steps at the
    /// same targets, second by second.
    func testAZwoExportReadsBackAsTheSameSession() throws {
        var free = WorkoutDraft.Block.new(.freeRide)
        free.seconds = 300
        let built = WorkoutDraft(name: "Built & <shared>", blocks: [.new(.warmup), .new(.intervals), .new(.sprints), free, .new(.cooldown)])
            .build(id: "built-zwo", ftp: 250)
        for w in Workout.library + [built] {
            let data = WorkoutZWO.encode(w)
            let back = try WorkoutImport.read(data, filename: WorkoutZWO.fileName(w), ftp: 250)
            XCTAssertEqual(back.name, w.name, w.id)
            XCTAssertEqual(back.duration, w.duration, accuracy: Double(w.steps.count), w.id)
            XCTAssertEqual(back.steps.filter(\.isFree).count, w.steps.filter(\.isFree).count, w.id)
            var t = 1.0
            while t < w.duration - 1 {
                let i = w.stepIndex(at: t)
                // A free step's target is only a guide, and an import guesses one; anything else is held as written.
                if !w.steps[i].isFree, abs(t - w.starts[i]) > 2, abs(w.starts[i] + w.steps[i].seconds - t) > 2 {
                    XCTAssertEqual(back.pct(at: t), w.pct(at: t), accuracy: 0.002, "\(w.id) at \(Int(t)) s")
                }
                t += 7
            }
        }
        // Repeats become one IntervalsT, and the script's words are text events.
        let thr = String(decoding: WorkoutZWO.encode(try XCTUnwrap(Workout.find("thr-45"))), as: UTF8.self)
        XCTAssert(thr.contains("<IntervalsT Repeat=\"2\" OnDuration=\"480\" OffDuration=\"240\" OnPower=\"1.0\" OffPower=\"0.55\""), thr)
        XCTAssert(thr.contains("<textevent timeoffset="))
        XCTAssert(thr.contains("message=\"LAST ONE · GO! · Make it your best block\""))
        let mine = String(decoding: WorkoutZWO.encode(built), as: UTF8.self)
        XCTAssert(mine.contains("<name>Built &amp; &lt;shared&gt;</name>"))
        XCTAssert(mine.contains("<MaxEffort Duration=\"15\"/>"))
        XCTAssert(mine.contains("<FreeRide Duration=\"300\"/>"))
        XCTAssertEqual(WorkoutZWO.fileName(built), "built-zwo.zwo")
    }

    // MARK: Live hints

    /// Rides `w` second by second with `power` and `cadence` (functions of the step and the clock), and returns the
    /// hints the coach gave.
    private func ride(_ w: Workout, held: Bool, power: (WorkoutStep, Double) -> Double, cadence: (WorkoutStep, Double) -> Double,
                      ftp: Double = 250) -> [CoachHints.Hint] {
        let coach = WorkoutCoach(w)
        var hints = CoachHints(coach)
        var out: [CoachHints.Hint] = []
        var t = 0.0
        while t < w.duration {
            let s = w.steps[w.stepIndex(at: t)]
            let target = ftp * w.pct(at: t)
            if let h = hints.update(.init(clock: t, power: power(s, target), cadence: cadence(s, t), target: target, held: held)) { out.append(h) }
            t += 1
        }
        return out
    }

    /// The rules every hint keeps, whatever the ride.
    private func keepsQuiet(_ w: Workout, _ hints: [CoachHints.Hint], _ what: String) {
        let cues = WorkoutCoach(w).cues
        for h in hints {
            XCTAssertNil(cues.first { abs($0.at - h.at) < WorkoutCoach.minGap }, "\(what): \(h.call.text) at \(h.at) crowds the script")
            XCTAssertLessThanOrEqual(h.call.text.count, 22, what)
            XCTAssertLessThanOrEqual((h.call.detail ?? "").count, 48, "\(what): \(h.call.detail ?? "")")
            XCTAssertLessThanOrEqual((h.call.spoken ?? "").count, 110, what)
        }
        for (a, b) in zip(hints, hints.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.at - a.at, CoachHints.minSpacing, "\(what): \(a.call.text) and \(b.call.text) too close")
        }
        for k in CoachHints.Kind.allCases {
            let same = hints.filter { $0.kind == k }
            for (a, b) in zip(same, same.dropFirst()) { XCTAssertGreaterThanOrEqual(b.at - a.at, CoachHints.sameSpacing, "\(what): \(k) again too soon") }
        }
    }

    func testOffTheCadenceGetsAWordButNotANag() throws {
        var steady = WorkoutDraft.Block.new(.steady)
        steady.seconds = 1200
        steady.cadence = 95
        let w = WorkoutDraft(name: "Spin", blocks: [.new(.warmup), steady, .new(.cooldown)]).build(id: "built-spin")
        // Grinding at 75 rpm all the way through the 95 rpm block.
        let hints = ride(w, held: true, power: { _, t in t }, cadence: { s, _ in s.cadence == nil ? 90 : 75 })
        keepsQuiet(w, hints, "low cadence")
        let up = hints.filter { $0.kind == .cadenceUp }
        XCTAssertEqual(up.count, CoachHints.perStep, "said, but no more than twice in the block: \(hints.map(\.call.text))")
        XCTAssertEqual(up.first?.call.detail, "95 rpm asked · you're on 75")
        XCTAssertEqual(up.first?.call.style, .push)
        // On the cadence, nothing to say about it.
        let fine = ride(w, held: true, power: { _, t in t }, cadence: { s, _ in Double(s.cadence ?? 90) })
        XCTAssertFalse(fine.contains { $0.kind == .cadenceUp || $0.kind == .cadenceDown })
    }

    func testPacingHintsOnlyWhenNothingHoldsThePower() throws {
        let w = WorkoutDraft(name: "Long ones", blocks: [.new(.warmup), {
            var b = WorkoutDraft.Block.new(.intervals)
            b.reps = 2
            b.onSeconds = 600
            b.offSeconds = 300
            b.pct = 0.95
            return b
        }(), .new(.cooldown)]).build(id: "built-long")
        // Riding the efforts 15% over.
        let over: (WorkoutStep, Double) -> Double = { s, t in s.role == .work ? t * 1.15 : t }
        let free = ride(w, held: false, power: over, cadence: { _, _ in 90 })
        keepsQuiet(w, free, "over the target, out of ERG")
        XCTAssert(free.contains { $0.kind == .easeIn || $0.kind == .holdIt }, "\(free.map(\.call.text))")
        XCTAssert(free.contains { $0.call.text == "HOLD IT" })
        // In ERG the trainer holds it: no pacing words.
        let held = ride(w, held: true, power: over, cadence: { _, _ in 90 })
        XCTAssertFalse(held.contains { [.easeIn, .holdIt, .bringUp, .easyNow].contains($0.kind) }, "\(held.map(\.call.text))")
        // Well short, out of ERG: bring it up.
        let short = ride(w, held: false, power: { s, t in s.role == .work ? t * 0.8 : t }, cadence: { _, _ in 90 })
        XCTAssert(short.contains { $0.kind == .bringUp })
        keepsQuiet(w, short, "short of the target")
    }

    func testComingUpOnlyWhereTheScriptIsQuiet() throws {
        var tempo = WorkoutDraft.Block.new(.steady)
        tempo.pct = 0.85
        tempo.cadence = 90
        tempo.seconds = 600
        let w = WorkoutDraft(name: "Two steps", blocks: [.new(.warmup), .new(.steady), tempo, .new(.cooldown)]).build(id: "built-two")
        let hints = ride(w, held: true, power: { _, t in t }, cadence: { s, _ in Double(s.cadence ?? 90) })
        keepsQuiet(w, hints, "two steady blocks")
        let next = hints.filter { $0.kind == .next }
        let boundary = w.starts[2]
        XCTAssertEqual(next.count, 1, "\(hints.map(\.call.text))")
        XCTAssert((boundary - 22...boundary - 12).contains(next.first?.at ?? 0))
        XCTAssertEqual(next.first?.call.text, "COMING UP")
        XCTAssertEqual(next.first?.call.detail, "10 min · Tempo · 85% · 90 rpm")
        // A library workout announces its own efforts: nothing to add, whatever the ride.
        for id in ["thr-45", "vo2-60", "cadence-30", "endurance-90"] {
            let lib = try XCTUnwrap(Workout.find(id))
            let said = ride(lib, held: true, power: { _, t in t }, cadence: { s, _ in Double(s.cadence ?? 90) })
            XCTAssertFalse(said.contains { $0.kind == .next }, "\(id): \(said.map(\.call.text))")
            keepsQuiet(lib, said, id)
            // And off everything at once, it still keeps the rules.
            keepsQuiet(lib, ride(lib, held: false, power: { _, t in t * 1.2 }, cadence: { _, _ in 60 }), "\(id), off everything")
        }
        // The ramp test is ridden as it comes: no hints.
        XCTAssert(ride(Workout.rampTest, held: false, power: { _, t in t * 1.3 }, cadence: { _, _ in 50 }).isEmpty)
    }

    func testRidingInAHeartRateZone() {
        let zone = 120...138
        var f = 1.0
        for _ in 0..<60 { f = CoachHints.zoneFactor(current: f, heartRate: 150, zone: zone, dt: 1) }
        XCTAssertLessThan(f, 0.9, "over the zone: the power comes down")
        let low = f
        for _ in 0..<60 { f = CoachHints.zoneFactor(current: f, heartRate: 128, zone: zone, dt: 1) }
        XCTAssertEqual(f, low, "in the zone: it holds")
        for _ in 0..<600 { f = CoachHints.zoneFactor(current: f, heartRate: 100, zone: zone, dt: 1) }
        XCTAssertEqual(f, 1.25, accuracy: 0.0001, "well under: up slowly, to a quarter over at most")
        XCTAssertEqual(CoachHints.zoneFactor(current: 0.5, heartRate: 190, zone: zone, dt: 1), 0.5)
    }
}
