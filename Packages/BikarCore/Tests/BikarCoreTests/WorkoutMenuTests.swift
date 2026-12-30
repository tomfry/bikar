import XCTest
@testable import BikarCore

/// Workout mode's newer parts: changing a session as you ride it, the ramp test, alternates, the outline, files
/// from other apps, the builder, today's pick and the road a workout starts on.
final class WorkoutMenuTests: XCTestCase {
    // MARK: Free sprints and numbering

    func testShortSprintsAreRiddenFreeAndLongEffortsAreNot() throws {
        let sprints = try XCTUnwrap(Workout.find("sprint-20"))
        XCTAssert(sprints.steps.filter { $0.role == .work }.allSatisfy(\.isFree), "15 s sprints leave ERG")
        let threshold = try XCTUnwrap(Workout.find("thr-45"))
        XCTAssertFalse(threshold.steps.contains(where: \.isFree))
        let race = try XCTUnwrap(Workout.find("race-60"))
        let final = try XCTUnwrap(race.steps.last { $0.role == .work })
        XCTAssertFalse(final.isFree, "a one-minute sprint is held in ERG")
        XCTAssert(race.steps.contains { $0.isFree }, "its 30 s attacks are free")
    }

    func testAWorkoutSurvivesBeingSavedAndRead() throws {
        for w in Workout.library + [Workout.rampTest] {
            let back = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(w))
            XCTAssertEqual(back, w, w.id)
            XCTAssertEqual(back.duration, w.duration, accuracy: 0.001)
        }
    }

    // MARK: Changing it as you ride

    func testSkippingEndsTheStepNowAndKeepsTheRest() throws {
        let w = try XCTUnwrap(Workout.find("thr-45"))
        let first = try XCTUnwrap(w.steps.firstIndex { $0.role == .work })
        let t = w.starts[first] + 100
        let skipped = w.skipping(at: t)
        XCTAssertEqual(skipped.duration, w.duration - (w.steps[first].seconds - 100), accuracy: 0.001)
        XCTAssertEqual(skipped.stepIndex(at: t + 0.01), first + 1, "the next step starts at once")
        XCTAssertEqual(skipped.steps.count, w.steps.count)
        XCTAssertEqual(skipped.steps.filter { $0.role == .work }.map { $0.work ?? 0 }, [1, 2, 3], "efforts keep their numbers")
        // Skipping the cool-down ends the workout.
        let end = w.skipping(at: w.duration - 60)
        XCTAssertEqual(end.duration, w.duration - 60, accuracy: 0.001)
    }

    func testAWarmUpRampSkippedPartwayStopsWhereItHadReached() throws {
        let w = try XCTUnwrap(Workout.find("ss-30"))
        let half = w.steps[0].seconds / 2
        let skipped = w.skipping(at: half)
        XCTAssertEqual(skipped.steps[0].to, w.steps[0].pct(at: half), accuracy: 0.001)
        XCTAssertEqual(skipped.pct(at: half - 1), w.pct(at: half - 1), accuracy: 0.01, "what was ridden is unchanged")
    }

    func testExtendingAddsAMinuteToTheStepYouAreIn() throws {
        let w = try XCTUnwrap(Workout.find("thr-45"))
        let rest = try XCTUnwrap(w.steps.firstIndex { $0.role == .rest })
        let more = w.extending(at: w.starts[rest] + 5, by: 60)
        XCTAssertEqual(more.duration, w.duration + 60, accuracy: 0.001)
        XCTAssertEqual(more.steps[rest].seconds, w.steps[rest].seconds + 60, accuracy: 0.001)
        // A ramp isn't stretched: it gets a level minute at the end.
        let warm = w.extending(at: 10, by: 60)
        XCTAssertEqual(warm.steps.count, w.steps.count + 1)
        XCTAssertEqual(warm.steps[1].from, w.steps[0].to, accuracy: 0.001)
        XCTAssertEqual(warm.steps[1].to, w.steps[0].to, accuracy: 0.001)
        XCTAssertEqual(warm.duration, w.duration + 60, accuracy: 0.001)
    }

    func testGoingAgainAddsAnEffortAndItsRecovery() throws {
        let w = try XCTUnwrap(Workout.find("thr-45"))
        XCTAssertFalse(w.canRepeat(at: 10), "nothing to repeat in the warm-up")
        let works = w.steps.indices.filter { w.steps[$0].role == .work }
        // In the last effort: a recovery and one more after it.
        let during = try XCTUnwrap(w.repeating(at: w.starts[works[2]] + 30))
        XCTAssertEqual(during.workCount, 4)
        XCTAssertEqual(during.duration, w.duration + 8 * 60 + 240, accuracy: 0.001)
        XCTAssertEqual(during.steps[works[2] + 1].role, .rest)
        XCTAssertEqual(during.steps[works[2] + 2].role, .work)
        XCTAssertEqual(during.steps.filter { $0.role == .work }.map { $0.work ?? 0 }, [1, 2, 3, 4])
        XCTAssertEqual(during.steps.filter { $0.role == .work }.map { $0.repCount ?? 0 }, [4, 4, 4, 4], "the set grew by one")
        // In a recovery: the effort, then the recovery again.
        let rest = works[0] + 1
        let after = try XCTUnwrap(w.repeating(at: w.starts[rest] + 30))
        XCTAssertEqual(after.steps[rest + 1].role, .work)
        XCTAssertEqual(after.steps[rest + 2].role, .rest)
        XCTAssertEqual(after.steps.filter { $0.role == .work }.map { $0.rep ?? 0 }, [1, 2, 3, 4])
    }

    func testTheCoachStillCountsYouInAfterAChange() throws {
        let w = try XCTUnwrap(Workout.find("vo2-20"))
        let changed = try XCTUnwrap(w.repeating(at: w.starts[w.steps.firstIndex { $0.role == .work }!] + 10))
        let coach = WorkoutCoach(changed)
        for (i, s) in changed.steps.enumerated() where s.role == .work {
            XCTAssertEqual(coach.cues.filter { abs($0.at - changed.starts[i]) < 0.001 && $0.call.style == .go }.count, 1)
        }
        // Only the effort that's now last is started as the last one.
        let lastGo = coach.cues.filter { $0.call.style == .go && $0.call.text.hasPrefix("LAST ONE") }
        XCTAssertEqual(lastGo.count, 1)
        XCTAssertEqual(lastGo.first?.at, changed.starts[changed.steps.lastIndex { $0.role == .work }!])
    }

    // MARK: The ramp test

    func testTheRampTestClimbsEveryMinuteAndEndsWhenYouDo() throws {
        let w = Workout.rampTest
        XCTAssert(w.isTest)
        XCTAssertEqual(Workout.find("ramp-test"), w)
        XCTAssertFalse(Workout.library.contains(w), "the test is offered on its own, not in the library")
        let ramp = w.steps.filter { $0.role == .ramp }
        XCTAssertGreaterThanOrEqual(ramp.count, 20)
        for (a, b) in zip(ramp, ramp.dropFirst()) {
            XCTAssertGreaterThan(b.from, a.from)
            XCTAssertEqual(a.seconds, 60)
        }
        XCTAssertGreaterThan(ramp.last?.from ?? 0, 1.8, "nobody should run out of ramp")
        // Stopping 12 and a half minutes into the ramp: the rest of it goes, the cool-down follows.
        let start = w.starts[w.steps.firstIndex { $0.role == .ramp }!]
        let ended = w.endingRamp(at: start + 750)
        XCTAssertEqual(ended.steps.last?.role, .cooldown)
        XCTAssertEqual(ended.duration, start + 750 + 300, accuracy: 0.001)
        XCTAssertEqual(ended.stepIndex(at: start + 750.1), ended.steps.count - 1)
        XCTAssertEqual(Workout.rampThreshold(bestMinute: 360), 270)
        // The coach doesn't shout GO every minute, and doesn't promise an end on the clock.
        let calls = WorkoutCoach(w).cues.map(\.call.text)
        XCTAssert(calls.contains("THE RAMP STARTS"))
        XCTAssertFalse(calls.contains("HALFWAY THERE"))
        XCTAssertEqual(calls.last, "TEST COMPLETE")
        XCTAssertNil(WorkoutCoach(w).cues.first { $0.call.style == .go && $0.call.text.contains("GO!") })
    }

    func testTheRampIsTheSameWattsWhateverTheThreshold() throws {
        for ftp in [80.0, 120, 159, 160, 200, 250, 320, 400, 500] {
            let w = Workout.rampTest.ramped(ftp: ftp), ramp = w.steps.filter { $0.role == .ramp }
            let (start, step) = ftp < 160 ? (50.0, 10.0) : (100.0, 20.0)
            for (i, s) in ramp.enumerated() {
                XCTAssertEqual(s.from * ftp, start + step * Double(i), accuracy: 0.001)
                XCTAssertEqual(s.from, s.to)
                XCTAssertEqual(s.seconds, 60)
                XCTAssertEqual(s.label, "Step \(i + 1)")
                XCTAssertEqual(s.calls?.first?.call.text, i == 0 ? "THE RAMP STARTS" : "STEP \(i + 1) · \(Int(start + step * Double(i))) W")
            }
            XCTAssertGreaterThanOrEqual(ramp.last?.from ?? 0, 2, "nobody should run out of ramp")
            XCTAssertEqual(w.steps.first?.role, .warmup)
            XCTAssertEqual(w.steps.last?.role, .cooldown)
            XCTAssertEqual(ramp[0].calls?[0].call.detail, "Easy for now. \(Int(step)) W harder every minute")
            let said = ramp.compactMap { $0.calls?.first?.call.spoken }.filter { $0 != "Keep going!" }
            XCTAssertEqual(Set(said).count, said.count, "nothing is said twice at \(ftp) W")
        }
        let other = try XCTUnwrap(Workout.library.first)
        XCTAssertEqual(other.ramped(ftp: 200), other)
        XCTAssertEqual(Workout.rampTest.ramped(ftp: 0), Workout.rampTest)
    }

    // MARK: Alternates and the outline

    func testAlternatesAreCloseAndPointTheRightWay() throws {
        for w in Workout.library {
            let alt = w.alternates()
            if let e = alt.easier { XCTAssertLessThan(e.tss, w.tss, w.id); XCTAssertLessThanOrEqual(abs(e.minutes - w.minutes), 15, w.id) }
            if let h = alt.harder { XCTAssertGreaterThan(h.tss, w.tss, w.id) }
            if let s = alt.shorter { XCTAssertLessThan(s.minutes, w.minutes, w.id) }
            if let l = alt.longer { XCTAssertGreaterThan(l.minutes, w.minutes, w.id) }
            XCTAssertFalse([alt.easier, alt.harder, alt.shorter, alt.longer].compactMap { $0?.id }.contains(w.id))
        }
        let ss60 = try XCTUnwrap(Workout.find("ss-60"))
        XCTAssertEqual(ss60.alternates().shorter?.focus, .sweetSpot, "shorter keeps the kind where it can")
        XCTAssertEqual(ss60.alternates().longer?.focus, .sweetSpot)
        XCTAssertNil(try XCTUnwrap(Workout.library.min { $0.minutes < $1.minutes }).alternates().shorter, "nothing is shorter than the shortest")
    }

    func testTheOutlineGathersRepeatsIntoOneLine() throws {
        let w = try XCTUnwrap(Workout.find("thr-45"))
        let lines = w.outline.map(\.text)
        XCTAssert(lines.contains("3 × 8:00 threshold at 100%, 4:00 easy"), "\(lines)")
        XCTAssertEqual(w.outline.reduce(0) { $0 + $1.seconds }, w.duration, accuracy: 0.001, "every second is in a line")
        let sprints = try XCTUnwrap(Workout.find("sprint-20"))
        XCTAssert(sprints.outline.contains { $0.text.hasPrefix("6 × 0:15 sprint flat out") }, "\(sprints.outline.map(\.text))")
        for w in Workout.library + [Workout.rampTest] {
            XCTAssertEqual(w.outline.reduce(0) { $0 + $1.seconds }, w.duration, accuracy: 0.001, w.id)
        }
    }

    // MARK: Files from other apps

    func testAZwoFileBecomesAWorkout() throws {
        let zwo = """
        <workout_file>
          <author>A Coach</author>
          <name>Tuesday &amp; Thresholds</name>
          <description>Four by six at threshold.</description>
          <sportType>bike</sportType>
          <workout>
            <Warmup Duration="600" PowerLow="0.45" PowerHigh="0.75"/>
            <IntervalsT Repeat="4" OnDuration="360" OffDuration="180" OnPower="1.0" OffPower="0.5" Cadence="90"/>
            <SteadyState Duration="300" Power="0.65"/>
            <FreeRide Duration="120"/>
            <MaxEffort Duration="15"/>
            <Cooldown Duration="300" PowerLow="0.4" PowerHigh="0.6"/>
          </workout>
        </workout_file>
        """
        let w = try WorkoutImport.read(Data(zwo.utf8), filename: "tuesday.zwo", ftp: 250)
        XCTAssertEqual(w.name, "Tuesday & Thresholds")
        XCTAssertEqual(w.note, "Four by six at threshold.")
        XCTAssertEqual(w.origin, .imported)
        XCTAssertEqual(w.duration, 3495, accuracy: 0.001)
        XCTAssertEqual(w.steps.first?.role, .warmup)
        XCTAssertEqual(w.steps.last?.role, .cooldown)
        XCTAssertEqual(w.steps.last?.from ?? 0, 0.6, accuracy: 0.001, "a cool-down goes down, whichever way round it's written")
        let efforts = w.steps.filter { $0.role == .work && !$0.isFree }
        XCTAssertEqual(efforts.count, 4)
        XCTAssertEqual(efforts.map { $0.rep ?? 0 }, [1, 2, 3, 4])
        XCTAssertEqual(efforts.first?.cadence, 90)
        XCTAssertEqual(w.steps.filter(\.isFree).count, 2, "the free ride and the max effort leave ERG")
        XCTAssertEqual(w.focus, .threshold)
        XCTAssertFalse(w.summary.isEmpty)
        // The same file again has the same id, so it replaces itself.
        XCTAssertEqual(try WorkoutImport.read(Data(zwo.utf8), filename: "other-name.zwo", ftp: 300).id, w.id)
        // And it's a workout the coach can call.
        XCTAssertEqual(WorkoutCoach(w).cues.last?.call.text, "WORKOUT COMPLETE")
    }

    func testErgAndMrcTablesBecomeWorkouts() throws {
        let mrc = """
        [COURSE HEADER]
        VERSION = 2
        UNITS = ENGLISH
        DESCRIPTION = Two by ten
        FILE NAME = twobyten.mrc
        MINUTES PERCENT
        [END COURSE HEADER]
        [COURSE DATA]
        0\t50
        10\t70
        10\t95
        20\t95
        20\t50
        25\t50
        25\t95
        35\t95
        35\t55
        40\t40
        [END COURSE DATA]
        """
        let w = try WorkoutImport.read(Data(mrc.utf8), filename: "twobyten.mrc", ftp: 250)
        XCTAssertEqual(w.name, "Two by ten")
        XCTAssertEqual(w.minutes, 40)
        XCTAssertEqual(w.workCount, 2)
        XCTAssertEqual(w.steps.filter { $0.role == .work }.map { $0.repCount ?? 0 }, [2, 2], "matching efforts are one set")
        XCTAssertEqual(w.pct(at: 15 * 60), 0.95, accuracy: 0.001)
        XCTAssertEqual(w.pct(at: 5 * 60), 0.6, accuracy: 0.001, "the warm-up is a ramp")
        XCTAssertEqual(w.focus, .threshold)

        // An .erg file is in watts: its own FTP if it gives one, yours otherwise.
        let erg = "[COURSE HEADER]\nFTP = 200\nMINUTES WATTS\n[END COURSE HEADER]\n[COURSE DATA]\n0 100\n5 100\n5 200\n10 200\n10 100\n15 100\n[END COURSE DATA]\n"
        let e = try WorkoutImport.read(Data(erg.utf8), filename: "simple.erg", ftp: 400)
        XCTAssertEqual(e.pct(at: 7 * 60), 1.0, accuracy: 0.001)
        XCTAssertEqual(e.name, "simple")
        let noFTP = erg.replacingOccurrences(of: "FTP = 200\n", with: "")
        XCTAssertEqual(try WorkoutImport.read(Data(noFTP.utf8), filename: "simple.erg", ftp: 400).pct(at: 7 * 60), 0.5, accuracy: 0.001)
    }

    func testBadFilesAreRefusedWithAReason() {
        XCTAssertThrowsError(try WorkoutImport.read(Data("hello".utf8), filename: "notes.pdf", ftp: 250)) {
            XCTAssertEqual($0 as? WorkoutImport.Failure, .unknownFormat("pdf"))
        }
        XCTAssertThrowsError(try WorkoutImport.read(Data("<workout_file><workout></workout></workout_file>".utf8), filename: "empty.zwo", ftp: 250)) {
            XCTAssertEqual($0 as? WorkoutImport.Failure, .empty)
        }
        XCTAssertThrowsError(try WorkoutImport.read(Data("not xml at all".utf8), filename: "broken.zwo", ftp: 250))
        XCTAssertThrowsError(try WorkoutImport.read(Data("[COURSE DATA]\n0 50\n".utf8), filename: "short.erg", ftp: 250))
        let long = "<workout_file><workout><SteadyState Duration=\"30000\" Power=\"0.6\"/></workout></workout_file>"
        XCTAssertThrowsError(try WorkoutImport.read(Data(long.utf8), filename: "long.zwo", ftp: 250)) {
            XCTAssertEqual($0 as? WorkoutImport.Failure, .tooLong)
        }
    }

    /// A file in Documents/Workouts is read at every launch: a number no whole number holds must be refused, not stop
    /// the app (every launch).
    func testAbsurdNumbersInWorkoutFilesAreRefusedNotFatal() {
        func bikar(_ step: String, version: String = "1") -> Data {
            Data("{\"format\": \"\(WorkoutFile.format)\", \"version\": \(version), \"id\": \"x\", \"name\": \"X\", \"steps\": [\(step)]}".utf8)
        }
        let fine = "{\"type\": \"work\", \"duration\": 60, \"power\": 100}"
        XCTAssertNoThrow(try WorkoutFile.decode(bikar(fine)))
        XCTAssertThrowsError(try WorkoutFile.decode(bikar(fine, version: "1e30")))
        XCTAssertThrowsError(try WorkoutFile.decode(bikar("{\"type\": \"work\", \"duration\": 60, \"power\": 100, \"cadence\": 1e19}")))
        XCTAssertThrowsError(try WorkoutFile.decode(bikar("{\"type\": \"set\", \"repeat\": -1e25, \"steps\": [\(fine)]}")))
        XCTAssertThrowsError(try WorkoutFile.decode(bikar("{\"type\": \"work\", \"duration\": \"9999999999999999:00:00\", \"power\": 100}")))
        XCTAssertThrowsError(try WorkoutFile.decode(bikar("{\"type\": \"work\", \"duration\": 1e300, \"power\": 100}")))
        XCTAssertThrowsError(try WorkoutFile.decode(bikar("{\"type\": \"work\", \"duration\": 60, \"power\": 1e30}")))
        // Other apps' files: "nan", "inf" and 1e30 read as numbers, and are dropped like any other junk.
        for attr in ["Repeat=\"1e30\"", "Repeat=\"nan\"", "Cadence=\"inf\"", "Cadence=\"-1e300\"", "OnPower=\"nan\""] {
            let zwo = "<workout_file><workout><IntervalsT \(attr) OnDuration=\"60\" OffDuration=\"60\" OnPower=\"1.1\" OffPower=\"0.5\"/></workout></workout_file>"
            _ = try? WorkoutImport.read(Data(zwo.utf8), filename: "x.zwo", ftp: 250)
        }
        let erg = "[COURSE HEADER]\nFTP = nan\nMINUTES WATTS\n[END COURSE HEADER]\n[COURSE DATA]\n0 nan\n1 inf\n2 200\n3 1e30\n4 200\n[END COURSE DATA]\n"
        _ = try? WorkoutImport.read(Data(erg.utf8), filename: "x.erg", ftp: 250)
        let mrc = "[COURSE DATA]\n0 50\n10 nan\n20 60\n30 60\n[END COURSE DATA]\n"
        _ = try? WorkoutImport.read(Data(mrc.utf8), filename: "x.mrc", ftp: 250)
    }

    // MARK: The builder

    func testBlocksBuildTheStepsTheyDescribe() throws {
        var draft = WorkoutDraft()
        draft.name = "Mine"
        draft.blocks = [.new(.warmup), .new(.intervals), .new(.sprints), .new(.steady), .new(.cooldown)]
        let w = draft.build(id: "built-test")
        XCTAssertEqual(w.duration, draft.duration, accuracy: 0.001)
        XCTAssertEqual(w.origin, .built)
        XCTAssertEqual(w.name, "Mine")
        XCTAssertEqual(w.workCount, 10)
        XCTAssertEqual(w.steps.filter(\.isFree).count, 6, "15 s sprints are free")
        XCTAssertEqual(w.steps.filter { $0.role == .work }.compactMap(\.setCount).first, 2)
        XCTAssertEqual(w.steps.first?.role, .warmup)
        XCTAssertEqual(w.steps.last?.role, .cooldown)
        XCTAssertFalse(w.summary.isEmpty)
        let back = try JSONDecoder().decode(WorkoutDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(back, draft)
        // A plan carries one of your own whole, and a library one by id.
        var plan = SoloPlan()
        plan.mode = .workout
        plan.choose(w)
        XCTAssertEqual(plan.workout, w)
        let decoded = try JSONDecoder().decode(SoloPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertEqual(decoded.workout, w)
        plan.choose(try XCTUnwrap(Workout.find("ss-60")))
        XCTAssertNil(plan.custom)
        XCTAssertEqual(plan.workout?.id, "ss-60")
    }

    // MARK: Today's pick

    private func day(_ ago: Int, _ tss: Double, _ id: String? = nil, now: Date) -> TrainingRide {
        TrainingRide(date: now.addingTimeInterval(-Double(ago) * 86_400), tss: tss, workoutID: id, minutes: 60)
    }

    func testTodaysPickFollowsWhatYouHaveRidden() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000 + 12 * 3600)
        func advise(_ rides: [TrainingRide]) -> WorkoutAdvice { WorkoutAdvisor.advise(rides, minutes: 60, now: now, calendar: cal) }

        XCTAssertEqual(advise([]).headline, "Start steady")
        // A hard day yesterday: steady today.
        let steady = advise([day(1, 75, "thr-45", now: now), day(3, 50, "ss-60", now: now), day(5, 40, nil, now: now), day(8, 60, nil, now: now)])
        XCTAssertEqual(steady.headline, "Keep it steady")
        XCTAssert([.endurance, .tempo].contains(steady.workout.focus))
        // A huge day yesterday: easy.
        let easy = advise([day(1, 140, nil, now: now), day(2, 60, nil, now: now), day(4, 50, nil, now: now)])
        XCTAssertEqual(easy.headline, "Take it easy")
        XCTAssert([.recovery, .endurance].contains(easy.workout.focus))
        // Already ridden today.
        XCTAssertEqual(advise([day(0, 60, nil, now: now), day(2, 60, nil, now: now), day(4, 50, nil, now: now)]).workout.focus, .recovery)
        // Fresh, and threshold is the kind not done lately.
        let hard = advise([day(2, 45, "ss-60", now: now), day(4, 50, "vo2-60", now: now), day(6, 50, "hills-30", now: now), day(9, 40, "sprint-20", now: now)])
        XCTAssertEqual(hard.headline, "Go hard")
        XCTAssertEqual(hard.workout.focus, .threshold)
        XCTAssertEqual(hard.workout.minutes, 60)
    }

    func testTrainingLoadRisesWithRidingAndFatigueFadesFaster() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000 + 12 * 3600)
        let block = (0..<14).map { day($0, 70, nil, now: now) }
        let load = TrainingLoad.from(block, now: now, calendar: cal)
        XCTAssertGreaterThan(load.fatigue, load.fitness, "two hard weeks: tired")
        XCTAssertLessThan(load.form, 0)
        XCTAssertEqual(load.week, 490, accuracy: 0.001)
        // The same block, three weeks ago: fitness mostly kept, fatigue gone.
        let rested = TrainingLoad.from((21..<35).map { day($0, 70, nil, now: now) }, now: now, calendar: cal)
        XCTAssertGreaterThan(rested.form, 0)
        XCTAssertEqual(rested.week, 0)
        XCTAssertEqual(TrainingLoad.from([], now: now, calendar: cal), TrainingLoad())
    }

    func testAThresholdIsOnlySuggestedWhenYourBestsBeatIt() {
        XCTAssertNil(FTPSuggestion.from(ftp: 250, best20: 255, best60: nil), "95% of 255 is under 250")
        XCTAssertNil(FTPSuggestion.from(ftp: 250, best20: 266, best60: nil), "253 isn't 2% up")
        XCTAssertEqual(FTPSuggestion.from(ftp: 250, best20: 280, best60: nil)?.watts, 266)
        XCTAssertEqual(FTPSuggestion.from(ftp: 250, best20: 270, best60: 262)?.watts, 262, "the higher of the two")
        XCTAssertNil(FTPSuggestion.from(ftp: 250, best20: nil, best60: nil))
    }

    // MARK: The road

    func testAClimbingWorkoutStartsWhereItsClimbsMeetTheHills() throws {
        let design = try XCTUnwrap(MapLibrary.find("london"))
        let lap = MapLap.of(design)
        let hills = try XCTUnwrap(Workout.find("hills-30"))
        let start = WorkoutRoute.bestStart(hills, lap: lap.course, lapLength: lap.length, ftp: 250, mass: 87)
        XCTAssertGreaterThanOrEqual(start, 0)
        XCTAssertLessThan(start, lap.length)
        XCTAssertEqual(start, WorkoutRoute.bestStart(hills, lap: lap.course, lapLength: lap.length, ftp: 250, mass: 87), "the same every time")
        // A session with nothing to place starts on the line.
        let steady = try XCTUnwrap(Workout.find("ss-60"))
        XCTAssertEqual(WorkoutRoute.bestStart(steady, lap: lap.course, lapLength: lap.length, ftp: 250, mass: 87), 0)
        // The course has road for the start, the session and half an hour of extra.
        var plan = SoloPlan()
        plan.mode = .workout
        plan.workoutID = "hills-30"
        var req = CourseRequest(mapID: "london")
        req.solo = plan
        let course = CourseGenerator.make(req, ftp: 250, mass: 87)
        XCTAssertGreaterThan(course.totalLength, start + (hills.duration + 1800) * 16)
    }

    func testTheStartPutsClimbsOnSteeperRoadThanTheLineWould() throws {
        // On the hilliest map there is, the seated climbs should land on road at least as steep as starting on the line.
        let design = try XCTUnwrap(MapLibrary.all.max { MapLap.of($0).course.ascent / MapLap.of($0).length < MapLap.of($1).course.ascent / MapLap.of($1).length })
        let lap = MapLap.of(design)
        let w = try XCTUnwrap(Workout.find("climb-45"))
        func climbGrade(from start: Double) -> Double {
            var d = start, t = 0.0, sum = 0.0, n = 0.0
            while t < w.duration {
                let i = w.stepIndex(at: t)
                let g = lap.course.grade(at: d.truncatingRemainder(dividingBy: lap.length))
                if w.steps[i].cue == .climb { sum += g; n += 1 }
                d += max(Physics.steadySpeed(power: max(250 * w.pct(at: t), 40), grade: g, mass: 87), 0.5) * 15
                t += 15
            }
            return n > 0 ? sum / n : 0
        }
        let start = WorkoutRoute.bestStart(w, lap: lap.course, lapLength: lap.length, ftp: 250, mass: 87)
        XCTAssertGreaterThanOrEqual(climbGrade(from: start), climbGrade(from: 0) - 0.01, "\(design.id): never worse than the line")
    }
}
