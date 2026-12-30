import XCTest
@testable import BikarCore

/// Solo modes (Model/SoloModes.swift) and the workout library and coach (Model/Workouts.swift).
final class WorkoutTests: XCTestCase {
    // MARK: The library

    func testTheLibraryHasEnoughWorkoutsOfEveryLength() {
        let lib = Workout.library
        XCTAssertGreaterThanOrEqual(lib.count, 90)
        XCTAssertLessThanOrEqual(lib.count, 120)
        XCTAssertEqual(Set(lib.map(\.id)).count, lib.count, "workout ids must be unique")
        XCTAssertEqual(Workout.lengths.first, 20)
        XCTAssertEqual(Workout.lengths.last, 300)
        // Up to two hours, every length has a choice of kinds; past that it's long days: endurance, tempo, sweet spot
        // and mountains, with a choice of two at three, four and five hours.
        for m in Workout.lengths where m <= 120 {
            let kinds = Set(lib.filter { $0.minutes == m }.map(\.focus))
            XCTAssertGreaterThanOrEqual(kinds.count, 3, "\(m) min should have at least three kinds of workout")
        }
        for m in [180, 240, 300] {
            XCTAssertGreaterThanOrEqual(lib.filter { $0.minutes == m }.count, 2, "\(m) min should have a choice")
        }
        // Every kind has something to browse in each of the lengths a plan asks for, and every session says why.
        for kind in Workout.Focus.allCases where kind != .test {
            let of = lib.filter { $0.focus == kind }
            XCTAssertGreaterThanOrEqual(of.count, 5, "\(kind): only \(of.count)")
        }
        for band in Workout.LengthBand.allCases {
            XCTAssertGreaterThanOrEqual(lib.filter { $0.lengthBand == band }.count, 8, "\(band)")
        }
        for w in lib {
            XCTAssertFalse((w.note ?? "").isEmpty, "\(w.id) has no note on why you'd ride it")
            XCTAssertLessThanOrEqual(w.note?.count ?? 0, 140, "\(w.id): the why is more than a line")
            XCTAssertFalse(w.summary.isEmpty, w.id)
        }
        // Hard sessions of every kind at 45, 60, 75 and 90 minutes, for plans to choose from.
        for kind: Workout.Focus in [.sweetSpot, .threshold, .vo2, .anaerobic, .tempo] {
            for band: Workout.LengthBand in [.medium, .hour, .long] {
                XCTAssert(lib.contains { $0.focus == kind && $0.lengthBand == band }, "no \(kind) at \(band)")
            }
        }
    }

    /// Every file in the library is written exactly as Bikar's writer writes it (Tools/workouts/make_library.py writes
    /// most of them that way), so the app reads them back byte for byte.
    func testEveryLibraryFileIsWrittenAsTheWriterWritesIt() throws {
        let folder = try XCTUnwrap(WorkoutCatalog.bundledFolder)
        let found = WorkoutCatalog.read(folder, origin: .library)
        XCTAssertEqual(found.problems, [])
        XCTAssertEqual(found.entries.count, Workout.library.count + 1)
        for (file, entry) in found.entries {
            let text = String(decoding: WorkoutFile.encode(entry.workout, order: entry.order), as: UTF8.self)
            XCTAssertEqual(text, try String(contentsOf: file, encoding: .utf8), file.lastPathComponent)
        }
    }

    func testEveryWorkoutWarmsUpWorksAndCoolsDownForExactlyItsLength() {
        for w in Workout.library {
            XCTAssertEqual(w.duration, Double(w.minutes * 60), accuracy: 0.001, w.id)
            XCTAssertEqual(w.steps.first?.role, .warmup, w.id)
            XCTAssertEqual(w.steps.last?.role, .cooldown, w.id)
            XCTAssertGreaterThanOrEqual(w.steps.last?.seconds ?? 0, 180, w.id)
            XCTAssertGreaterThan(w.workCount, 0, w.id)
            for s in w.steps {
                XCTAssertGreaterThan(s.seconds, 0, w.id)
                XCTAssert((0.3...2.0).contains(s.from) && (0.3...2.0).contains(s.to), "\(w.id): \(s.label) at \(s.from)")
            }
            // Every work step knows its set and rep, and they count up.
            let works = w.steps.filter { $0.role == .work }
            XCTAssertEqual(works.map { $0.work ?? 0 }, Array(1...works.count), w.id)
            for s in works {
                let rep = try? XCTUnwrap(s.rep), reps = try? XCTUnwrap(s.repCount)
                XCTAssertNotNil(s.set, w.id)
                XCTAssert((rep ?? 0) >= 1 && (rep ?? 0) <= (reps ?? 0), w.id)
            }
            XCTAssertGreaterThan(w.tss, 5, w.id)
        }
    }

    /// Half an hour is the busiest length: a session of most kinds, each exactly 30 minutes and coached the whole way in
    /// its own words, with something said aloud in the efforts and a last word of its own.
    func testTheHalfHourSessionsAreCoachedAllTheWay() {
        let half = Workout.library.filter { $0.minutes == 30 }
        XCTAssertGreaterThanOrEqual(half.count, 12)
        XCTAssertGreaterThanOrEqual(Set(half.map(\.focus)).count, 10, "half an hour of most kinds")
        for w in half {
            XCTAssertEqual(w.duration, 1800, accuracy: 0.001, w.id)
            XCTAssert(w.steps.allSatisfy { $0.calls != nil }, "\(w.id): a step without words of its own")
            XCTAssertNotNil(w.finish, w.id)
            let cues = WorkoutCoach(w).cues
            XCTAssertFalse(cues.contains { $0.source == .checkIn }, "\(w.id) went quiet long enough to need a check-in")
            let times = [0] + cues.map(\.at) + [w.duration]
            for (a, b) in zip(times, times.dropFirst()) {
                XCTAssertLessThanOrEqual(b - a, 150, "\(w.id): quiet for \(Int(b - a)) s from \(Int(a)) s")
            }
            XCTAssert(cues.contains { $0.call.spoken != nil && w.steps[$0.step].role == .work }, "\(w.id): nothing said aloud in the efforts")
            XCTAssertEqual(cues.last?.call.style, .done, w.id)
        }
    }

    func testTargetsFollowTheStepsAndRamps() throws {
        let w = try XCTUnwrap(Workout.find("thr-45"))
        XCTAssertEqual(w.pct(at: 0), 0.45, accuracy: 0.001, "the warm-up starts easy")
        let first = try XCTUnwrap(w.steps.firstIndex { $0.role == .work })
        XCTAssertEqual(w.pct(at: w.starts[first] + 1), 1.0, accuracy: 0.001)
        XCTAssertEqual(w.stepIndex(at: w.starts[first] + 1), first)
        XCTAssertEqual(w.nextWork(after: 0), first)
        XCTAssertEqual(w.pct(at: w.duration - 0.001), 0.4, accuracy: 0.01, "the cool-down ends easiest")
        XCTAssertEqual(w.stepIndex(at: w.duration + 100), w.steps.count - 1)
    }

    // MARK: The coach

    func testTheCoachCountsYouIntoEveryEffortAndCallsTheLastSet() throws {
        let w = try XCTUnwrap(Workout.find("ou-60"))
        let coach = WorkoutCoach(w)
        let all = coach.calls(from: -1, to: w.duration + 1)
        for (i, s) in w.steps.enumerated() where s.role == .work {
            // A call as every effort starts (GO, or the switch from an over back to an under), and 15 s to get ready for
            // the first of each set.
            let at = coach.cues.filter { abs($0.at - w.starts[i]) < 0.001 }
            XCTAssertEqual(at.count, 1, "a call at the start of \(s.label) #\(s.work ?? 0)")
            if s.rep == 1 { XCTAssert(coach.cues.contains { abs($0.at - (w.starts[i] - 15)) < 0.001 }, "getting ready for set \(s.set ?? 0)") }
        }
        XCTAssert(all.contains { $0.text.hasPrefix("LAST SET") }, "the last of three sets is called")
        XCTAssert(all.contains { $0.text.hasPrefix("LAST ONE") }, "the last effort is called")
        XCTAssert(all.contains { $0.text == "COOL DOWN" })
        XCTAssertEqual(all.last?.text, "WORKOUT COMPLETE")
        XCTAssert(coach.cues.allSatisfy { $0.at > 0 && $0.at <= w.duration })
        // Each call comes once: back-to-back windows don't repeat or drop any.
        var seen = 0
        var t = 0.0
        while t < w.duration + 1 { seen += coach.calls(from: t, to: t + 0.7).count; t += 0.7 }
        XCTAssertEqual(seen, all.count)
    }

    func testSprintsAreCalledFlatOut() throws {
        let w = try XCTUnwrap(Workout.find("sprint-20"))
        let calls = WorkoutCoach(w).calls(from: 0, to: w.duration)
        XCTAssert(calls.contains { $0.text == "SPRINT!" })
        XCTAssert(calls.contains { $0.text == "LAST ONE · SPRINT!" })
        XCTAssert(calls.contains { $0.text == "ALMOST DONE" || $0.text == "COOL DOWN" })
    }

    // MARK: Solo courses

    private func request(_ map: String, _ plan: SoloPlan) -> CourseRequest {
        var r = CourseRequest(mapID: map)
        r.solo = plan
        return r
    }

    func testARaceIsLapsOfTheRoutesOwnRoad() throws {
        var plan = SoloPlan()
        plan.mode = .race
        plan.raceLaps = 3
        let design = try XCTUnwrap(MapLibrary.find("london"))
        let lap = MapLap.of(design)
        let c = CourseGenerator.make(request("london", plan), ftp: 250, mass: 84)
        XCTAssertEqual(c.raceFinish, lap.length * 3, accuracy: 0.5, "the race finishes on the lap line after three laps")
        XCTAssertGreaterThan(c.raceStart, 0, "a neutral roll-out")
        XCTAssertGreaterThan(c.totalLength, c.raceFinish, "a cool-down after the line")
        // The road is the map's: every grade matches the lap's at the same place.
        for d in stride(from: 50.0, to: c.raceFinish, by: 997) {
            let mine = c.segment(at: d).grade
            let theirs = lap.course.segment(at: d.truncatingRemainder(dividingBy: lap.length)).grade
            XCTAssertEqual(mine, theirs, accuracy: 0.001, "grade at \(d) m")
        }
        XCTAssert(c.forks.allSatisfy { $0.start > c.raceStart && $0.start + $0.mainLength < c.raceFinish })
        XCTAssertEqual(c.recordKey, "solo|race|london|3")
    }

    /// A climb's personal best is kept by its place on the lap and road, so taking a fork's other road (which rebuilds
    /// the segments, and renumbers every one after it) never compares a climb with another's best.
    func testSegmentBestsKeepTheirClimbWhateverForkWasTaken() throws {
        var courses: [Course] = []
        for map in MapLibrary.all.map(\.id) {
            var plan = SoloPlan()
            plan.mode = .race
            plan.raceLaps = 3
            let c = CourseGenerator.make(request(map, plan), ftp: 250, mass: 84)
            if !c.forks.isEmpty { courses.append(c) }
        }
        for seed: UInt64 in [1, 5, 9, 23] {
            courses.append(CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 60, seed: seed, mapID: "trefoil"), ftp: 250, mass: 84))
        }
        XCTAssertFalse(courses.isEmpty)
        var renumbered = 0, checked = 0
        for base in courses {
            for f in base.forks {
                let alt = base.resolving(f.id, alt: true)
                let delta = f.altLength - f.mainLength
                for s in base.raceSegments where s.start > f.start + f.mainLength + 1 {
                    let moved = try XCTUnwrap(alt.raceSegments.first { abs($0.start - (s.start + delta)) < 0.5 && $0.kind == s.kind },
                                              "\(base.request.mapID): \(s.name) after fork \(f.id)")
                    XCTAssertEqual(alt.segmentRecordKey(moved), base.segmentRecordKey(s), "\(base.request.mapID): \(s.name) keeps its best")
                    if moved.id != s.id { renumbered += 1 }
                    checked += 1
                }
                // A climb on the other road has a best of its own, never a main-road climb's.
                let mainKeys = Set(base.raceSegments.map(base.segmentRecordKey))
                for s in alt.raceSegments where s.start >= f.start && s.start < f.start + f.altLength {
                    XCTAssertFalse(mainKeys.contains(alt.segmentRecordKey(s)), "\(base.request.mapID): \(s.name) on fork \(f.id)'s other road")
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
        XCTAssertGreaterThan(renumbered, 0, "some fork's other road changes the numbering after it (what used to swap bests)")
    }

    func testRidesAndWorkoutsHaveRoadEnoughForTheClock() throws {
        var plan = SoloPlan()
        plan.mode = .justRide
        plan.rideMinutes = 90
        let ride = CourseGenerator.make(request("lakeside", plan), ftp: 250, mass: 84)
        XCTAssertGreaterThan(ride.totalLength, 90 * 60 * 16)
        XCTAssertEqual(plan.plannedSeconds, 90 * 60)
        XCTAssertEqual(ride.raceStart, 0)

        plan.mode = .workout
        plan.workoutID = "mountain-120"
        let w = try XCTUnwrap(plan.workout)
        let course = CourseGenerator.make(request("neon", plan), ftp: 250, mass: 84)
        XCTAssertGreaterThan(course.totalLength, w.duration * 16)
        XCTAssertEqual(plan.plannedSeconds, w.duration)
        XCTAssertEqual(course.name, w.name)
        XCTAssertFalse(course.segments.contains { $0.kind == .effort }, "a workout doesn't sprint for banners")
    }

    func testOldSetupsStartAsJustRide() throws {
        let old = #"{"request":{"type":"hilly","durationMin":60,"mapID":"london"},"opponentIDs":["mara"]}"#
        let setup = try JSONDecoder().decode(RideSetup.self, from: Data(old.utf8))
        XCTAssertEqual(setup.request.solo?.mode, .justRide)
        XCTAssertEqual(setup.request.mapID, "london")
        let plan = try JSONDecoder().decode(SoloPlan.self, from: Data(#"{"mode":"race","raceFormat":"bogus"}"#.utf8))
        XCTAssertEqual(plan.mode, .race)
        XCTAssertEqual(plan.raceFormat, .road, "an unknown format falls back")
    }
}
