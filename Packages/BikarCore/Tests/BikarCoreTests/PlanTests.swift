import XCTest
@testable import BikarCore

/// Training plans: the files (the app's six, and the rules every file keeps), laying a plan out on a rider's days and
/// hours, and adapting it to sessions missed, to form, to the threshold, to races and to the rider's own changes.
final class PlanTests: XCTestCase {
    // MARK: Fixtures

    private static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Monday 2 November 2026, 00:00 UTC.
    private static let monday = Date(timeIntervalSince1970: 1_793_577_600)

    private func day(_ n: Int, hour: Int = 0) -> Date { Self.monday.addingTimeInterval(Double(n) * 86_400 + Double(hour) * 3600) }

    private struct Fitness: PlanFitness {
        var formValue: Double? = nil
        var ftp = 250.0
        var ftpSetOn: Date? = nil
        func form(on day: Date) -> Double? { formValue }
        func fitness(on day: Date) -> Double? { formValue.map { _ in 50 } }
    }

    private struct Races: PlanRaces {
        var list: [PlanRace]
        func races(on day: Date, calendar: Calendar) -> [PlanRace] { list.filter { calendar.isDate($0.start, inSameDayAs: day) } }
    }

    private static func w(_ id: String, _ kind: String, _ minutes: Int, _ tss: Double) -> PlanWorkout {
        PlanWorkout(id: id, name: id, kind: kind, minutes: minutes, tss: tss)
    }

    private static let library: [PlanWorkout] = [
        w("rec-30", "recovery", 30, 20), w("rec-45", "recovery", 45, 28),
        w("end-60", "endurance", 60, 45), w("end-90", "endurance", 90, 65), w("end-120", "endurance", 120, 85),
        w("tempo-60", "tempo", 60, 60), w("ss-45", "sweet-spot", 45, 50), w("ss-60", "sweet-spot", 60, 70), w("ss-90", "sweet-spot", 90, 100),
        w("thr-60", "threshold", 60, 80), w("thr-75", "threshold", 75, 95), w("vo2-45", "vo2", 45, 55), w("vo2-60", "vo2", 60, 70),
        w("ana-45", "anaerobic", 45, 55), w("spr-45", "sprint", 45, 45), w("climb-60", "climbing", 60, 75),
        w("mix-60", "mixed", 60, 75), w("cad-45", "cadence", 45, 35), PlanWorkout.rampTest,
    ]

    /// Four weeks, three on and one easier, with a test to start.
    private static let plan = TrainingPlan(id: "test-plan", name: "Test Plan", summary: "", goal: .ftp, weeks: [
        PlanWeek(phase: "Build", load: 1, sessions: [
            .init(kind: .test), .init(kind: .threshold), .init(kind: .endurance, share: 2, long: true), .init(kind: .vo2, race: true),
            .init(kind: .recovery, share: 0.6),
        ]),
        PlanWeek(phase: "Build", load: 1, sessions: [
            .init(kind: .threshold), .init(kind: .endurance, share: 2, long: true), .init(kind: .vo2, race: true), .init(kind: .sweetSpot),
            .init(kind: .recovery, share: 0.6),
        ]),
        PlanWeek(phase: "Build", load: 1.1, sessions: [
            .init(kind: .threshold), .init(kind: .endurance, share: 2, long: true), .init(kind: .vo2, race: true), .init(kind: .sweetSpot),
        ]),
        PlanWeek(phase: "Recovery", load: 0.6, sessions: [
            .init(kind: .sweetSpot), .init(kind: .endurance, share: 1.5, long: true), .init(kind: .recovery, share: 0.6),
        ]),
    ])

    private func enrol(days: [Int] = [2, 4, 6, 7], hours: Double = 6, start: Int = 0, changes: [PlanChange] = []) -> PlanEnrolment {
        PlanEnrolment(planID: Self.plan.id, start: day(start), days: days, hours: hours, ftpAtStart: 250, changes: changes)
    }

    private func schedule(_ plan: TrainingPlan = PlanTests.plan, _ e: PlanEnrolment? = nil, fitness: Fitness = Fitness(),
                          rides: [TrainingRide] = [], races: [PlanRace] = [], today: Date) -> PlanSchedule {
        PlanSchedule(plan: plan, enrolment: e ?? enrol(), library: Self.library, fitness: fitness, rides: rides,
                     races: Races(list: races), now: today, calendar: Self.cal)
    }

    private func sessionDays(_ s: PlanSchedule, week: Int) -> [PlanDay] {
        s.weeks[week].days.filter { $0.session != nil && $0.status != .before }
    }

    // MARK: The app's plans

    func testTheAppsSixPlansAreReadWithoutProblems() {
        XCTAssertEqual(PlanCatalog.bundled.problems, [])
        XCTAssertEqual(PlanCatalog.library.map(\.id), ["ftp-builder", "base-builder", "climbs-and-sportives", "back-on-the-bike", "race-ready", "keep-fit"])
        let byID = Dictionary(uniqueKeysWithValues: PlanCatalog.library.map { ($0.id, $0) })
        XCTAssertEqual(byID["ftp-builder"]?.weeks.count, 6)
        XCTAssertEqual(byID["base-builder"]?.weeks.count, 8)
        XCTAssertEqual(byID["climbs-and-sportives"]?.weeks.count, 12)
        XCTAssertEqual(byID["back-on-the-bike"]?.weeks.count, 4)
        XCTAssertEqual(byID["race-ready"]?.weeks.count, 6)
        XCTAssertEqual(byID["keep-fit"]?.repeats, true)
        XCTAssert(byID["race-ready"]!.weeks.contains { $0.sessions.contains(where: \.race) }, "race prep rides real races")
    }

    func testEveryAppPlanLaysOutSensiblyOnFewAndManyDays() {
        for plan in PlanCatalog.library {
            for (days, hours) in [([2, 4, 7], 4.0), ([2, 4, 6, 7], 6.0), ([1, 2, 3, 4, 6, 7], 10.0)] {
                let e = PlanEnrolment(planID: plan.id, start: day(0), days: days, hours: hours, ftpAtStart: 250)
                let s = PlanSchedule(plan: plan, enrolment: e, fitness: Fitness(), rides: [], now: day(-1), calendar: Self.cal)
                XCTAssertEqual(s.weeks.count, plan.repeats ? max(plan.weeks.count, 2) : plan.weeks.count, plan.id)
                for week in s.weeks {
                    let on = week.days.filter { $0.session != nil }
                    let label = "\(plan.id) \(days) week \(week.index + 1)"
                    XCTAssertLessThanOrEqual(on.count, days.count, label)
                    XCTAssert(on.allSatisfy { days.contains($0.weekday) }, "\(label): only on riding days")
                    for d in on {
                        let session = d.session!
                        let range = session.kind.range
                        XCTAssert(range.contains(session.minutes) || session.workout != nil, "\(label): \(session.kind) \(session.minutes) min")
                        if session.workout == nil { XCTAssert([.endurance, .recovery, .cadence].contains(session.kind), "\(label): only steady rides go without a workout") }
                        if session.long { XCTAssertEqual(d.weekday, 7, "\(label): the long ride on Sunday") }
                    }
                    // Hard days apart when the riding days are.
                    if days == [2, 4, 6, 7] {
                        let hard = on.filter { $0.session!.kind.isHard }.map(\.weekday)
                        XCTAssertFalse(zip(hard, hard.dropFirst()).contains { $1 - $0 == 1 }, "\(label): hard days \(hard)")
                    }
                }
                // An easier week every fourth week: its planned stress under the week before's.
                for i in plan.weeks.indices where plan.weeks[i].phase == "Recovery" && i > 0 {
                    XCTAssertLessThan(s.weeks[i].stressPlanned, s.weeks[i - 1].stressPlanned, "\(plan.id) \(days): week \(i + 1)")
                }
            }
        }
    }

    // MARK: The file and its rules

    private func json(_ weeks: String, extra: String = "") -> Data {
        Data("""
        { "format": "bikar-plan", "version": 1, "id": "mine", "name": "Mine", "goal": "base"\(extra), "weeks": [\(weeks)] }
        """.utf8)
    }

    private func problem(_ data: Data) -> String? {
        do { _ = try PlanFile.decode(data); return nil } catch { return (error as? PlanFile.Problem)?.message ?? "\(error)" }
    }

    private let easyWeek = #"{ "phase": "Base", "load": 0.8, "sessions": [ { "kind": "endurance", "long": true }, { "kind": "tempo" } ] }"#
    private let restWeek = #"{ "phase": "Recovery", "load": 0.5, "sessions": [ { "kind": "endurance" } ] }"#
    private let testWeek = #"{ "phase": "Base", "load": 0.8, "sessions": [ { "kind": "test" }, { "kind": "endurance" } ] }"#

    func testAPlanFileIsReadAndItsMistakesNamed() throws {
        let plan = try PlanFile.decode(json([easyWeek, easyWeek, restWeek].joined(separator: ","), extra: #", "hours": [3, 8], "days": [2, 4]"#))
        XCTAssertEqual(plan.weeks.count, 3)
        XCTAssertEqual(plan.hours, 3...8)
        XCTAssertEqual(plan.days, 2...4)
        XCTAssertEqual(plan.weeks[0].sessions[0].long, true)
        XCTAssertEqual(plan.origin, .imported)

        XCTAssertEqual(problem(json(easyWeek, extra: #", "colour": "red""#)), "unknown field \"colour\". Check its spelling against docs/agents/writing-plans.md.")
        XCTAssertEqual(problem(json(#"{ "phase": "Base", "load": 0.8, "sessions": [ { "kind": "vo3" } ] }"#))?.hasPrefix("week 1, session 1: unknown kind \"vo3\""), true)
        XCTAssertEqual(problem(json(#"{ "phase": "Base", "load": 0.8, "sessions": [ { "kind": "tempo", "long": true } ] }"#)),
                       "week 1, session 1: only an endurance session can be the long ride.")
        XCTAssertEqual(problem(json(#"{ "phase": "Base", "load": 2, "sessions": [ { "kind": "tempo" } ] }"#)),
                       "week 1: \"load\" should be from 0.3 to 1.5 (1 is all the rider's hours).")
        XCTAssertEqual(problem(json(#"{ "phase": "Base", "load": 0.8, "sessions": [ { "kind": "test", "race": true } ] }"#)),
                       "week 1, session 1: a test can't be a race.")
        XCTAssertNotNil(problem(Data("{ \"format\": \"bikar-workout\" }".utf8)))
        XCTAssertNotNil(problem(Data("not json".utf8)))
    }

    func testThreeWeeksOnAndOneEasierIsRequired() {
        XCTAssertEqual(problem(json([easyWeek, easyWeek, easyWeek, easyWeek].joined(separator: ","))),
                       "Weeks 1 to 4 are all hard: make one week in every four easier (a load at most 85% of the hardest).")
        XCTAssertNil(problem(json([easyWeek, easyWeek, easyWeek, restWeek].joined(separator: ","))))
    }

    func testTestsComeEveryFourToSixWeeks() {
        let eight = [testWeek, easyWeek, easyWeek, restWeek, testWeek, easyWeek, easyWeek, restWeek]
        XCTAssertNil(problem(json(eight.joined(separator: ","))))
        var noTest = eight
        noTest[0] = easyWeek
        noTest[4] = easyWeek
        XCTAssertEqual(problem(json(noTest.joined(separator: ","))),
                       "A plan this long needs an FTP test (\"kind\": \"test\") in week 1 or 2 and then every 4 to 6 weeks.")
        var oneTest = eight
        oneTest[4] = easyWeek
        XCTAssertEqual(problem(json(oneTest.joined(separator: ","))), "The last test, in week 1, is more than 6 weeks before the end: add another.")
        var late = noTest
        late[2] = testWeek
        XCTAssertEqual(problem(json(late.joined(separator: ","))), "The first FTP test should be in week 1 or 2, not week 3.")
        var close = eight
        close[2] = testWeek
        XCTAssertEqual(problem(json(close.joined(separator: ","))), "The tests in weeks 1 and 3 should be 4 to 6 weeks apart.")
    }

    func testTheSchemaAndTheGuideMatchTheReader() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let schema = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: repo.appendingPathComponent("docs/agents/plan.schema.json"))) as? [String: Any])
        func properties(_ o: [String: Any]?) -> Set<String> { Set((o?["properties"] as? [String: Any] ?? [:]).keys) }
        let defs = schema["$defs"] as? [String: Any]
        XCTAssertEqual(properties(schema), PlanFile.fields["plan"])
        XCTAssertEqual(properties(defs?["week"] as? [String: Any]), PlanFile.fields["week"])
        XCTAssertEqual(properties(defs?["session"] as? [String: Any]), PlanFile.fields["session"])
        let kinds = ((defs?["session"] as? [String: Any])?["properties"] as? [String: Any])?["kind"] as? [String: Any]
        XCTAssertEqual(kinds?["enum"] as? [String], PlanKind.allCases.map(\.rawValue))
        // Every example plan in the guide is a plan Bikar reads.
        let guide = try String(contentsOf: repo.appendingPathComponent("docs/agents/writing-plans.md"), encoding: .utf8)
        let examples = guide.components(separatedBy: "```json\n").dropFirst().compactMap { $0.components(separatedBy: "\n```").first }
            .filter { $0.contains("\"format\": \"bikar-plan\"") }
        XCTAssertFalse(examples.isEmpty)
        for e in examples { XCTAssertNoThrow(try PlanFile.decode(Data(e.utf8)), String(e.prefix(80))) }
    }

    // MARK: Laying it out

    func testAWeekIsLaidOutOnTheRidersDaysAndHours() {
        let s = schedule(today: day(-1))
        XCTAssert(s.notStarted)
        let first = sessionDays(s, week: 0)
        XCTAssertEqual(first.map(\.weekday), [2, 4, 6, 7], "four days, four sessions: the recovery ride doesn't fit")
        XCTAssertEqual(first.first?.session?.kind, .test, "the test first, ridden fresh")
        XCTAssertEqual(first.last?.session?.long, true, "the long ride on Sunday")
        XCTAssertNil(first.last?.session?.workout, "nothing in the library is near three hours: it's a ride")
        // 6 h: the test's 25 min, and the rest shared 1:2:1 (85, 170, 85), each taken to the nearest workout; the two
        // hard sessions on Thursday and Saturday, not side by side.
        XCTAssertEqual(first.map { $0.session!.minutes }, [25, 75, 60, 170])
        XCTAssertEqual(first.map { $0.session!.kind }, [.test, .threshold, .vo2, .endurance])
        XCTAssertEqual(s.weeks[3].phase, "Recovery")
        XCTAssertLessThan(s.weeks[3].stressPlanned, s.weeks[2].stressPlanned)
        XCTAssertEqual(s.weeks[0].days.filter { !$0.isRidingDay }.map(\.status), Array(repeating: .rest, count: 3))
    }

    func testHardDaysAreKeptApart() {
        // Monday to Friday, three sessions: the long ride goes to Friday (no weekend), and the two hard days aren't side by side.
        let plan = TrainingPlan(id: "p", name: "P", summary: "", goal: .ftp, weeks: [
            PlanWeek(phase: "Build", load: 1, sessions: [.init(kind: .threshold), .init(kind: .vo2), .init(kind: .endurance, share: 2, long: true)]),
        ])
        let s = schedule(plan, enrol(days: [1, 2, 3, 4, 5]), today: day(-1))
        let on = sessionDays(s, week: 0)
        XCTAssertEqual(on.first { $0.session!.long }?.weekday, 5)
        let hard = on.filter { $0.session!.kind.isHard }.map(\.weekday)
        XCTAssertEqual(hard.count, 2)
        XCTAssertFalse(zip(hard, hard.dropFirst()).contains { $1 - $0 == 1 }, "\(hard)")
    }

    func testAPlanStartedMidweekUsesTheDaysLeft() {
        let s = schedule(Self.plan, enrol(start: 3), today: day(3))
        XCTAssertEqual(s.weeks[0].days.prefix(3).map(\.status), [.before, .before, .before])
        XCTAssert(sessionDays(s, week: 0).allSatisfy { $0.weekday >= 4 })
        XCTAssertEqual(sessionDays(s, week: 0).first?.session?.kind, .test, "the test is kept, whatever else goes")
        XCTAssertEqual(sessionDays(s, week: 1).count, 4)
    }

    func testWorkoutsTakeTurnsWeekByWeek() {
        // 50 minutes of sweet spot: ss-45 and ss-60 are about as near, so the weeks take turns.
        let week = PlanWeek(phase: "Build", load: 1, sessions: [.init(kind: .sweetSpot)])
        let plan = TrainingPlan(id: "p", name: "P", summary: "", goal: .ftp, weeks: [week, week, week])
        let s = schedule(plan, enrol(days: [3], hours: 50.0 / 60), today: day(-1))
        let picked = s.weeks.compactMap { $0.days.first { $0.session != nil }?.session?.workout?.id }
        XCTAssertEqual(picked, ["ss-45", "ss-60", "ss-45"])
    }

    // MARK: What's happened

    /// Threshold, a long ride and a recovery ride on Tuesday, Wednesday, Thursday and Sunday: threshold on Tuesday,
    /// recovery the day after, Thursday free, the long ride on Sunday.
    private static let three = TrainingPlan(id: "three", name: "Three", summary: "", goal: .ftp, weeks: [
        PlanWeek(phase: "Build", load: 1, sessions: [.init(kind: .threshold), .init(kind: .endurance, share: 2, long: true), .init(kind: .recovery)]),
    ])

    func testRiddenSessionsAreDoneAndMissedOnesMovedOrDropped() throws {
        let e = enrol(days: [2, 3, 4, 7])
        let base = schedule(Self.three, e, today: day(-1))
        XCTAssertEqual(sessionDays(base, week: 0).map { $0.session!.kind }, [.threshold, .recovery, .endurance])
        XCTAssertEqual(sessionDays(base, week: 0).map(\.weekday), [2, 3, 7])
        // Ridden: done.
        let thrTSS = try XCTUnwrap(base.day(day(1))?.session?.tss)
        let ridden = schedule(Self.three, e, rides: [TrainingRide(date: day(1, hour: 18), tss: thrTSS, minutes: 60)], today: day(2))
        XCTAssertEqual(ridden.day(day(1))?.status, .done)
        // Missed: moved to Thursday, the free day, not next to another hard day.
        let missed = schedule(Self.three, e, today: day(2))
        XCTAssertEqual(missed.day(day(1))?.status, .moved(to: day(3)))
        XCTAssertEqual(missed.day(day(3))?.session?.kind, .threshold)
        XCTAssertEqual(missed.day(day(3))?.session?.adaptations, [.moved(from: day(1), why: .missed)])
        XCTAssertEqual(missed.day(day(3))?.status, .planned)
        XCTAssertEqual(missed.weeks[0].sessionsPlanned, 3, "moved, not counted twice")
        // An easy session missed is just dropped.
        XCTAssertEqual(schedule(Self.three, e, today: day(3)).day(day(2))?.status, .missed)
    }

    func testAMissedSessionRiddenOnAFreeDayCountsThere() {
        let e = enrol(days: [2, 3, 4, 7])
        let s = schedule(Self.three, e, rides: [TrainingRide(date: day(3, hour: 18), tss: 75, minutes: 60)], today: day(4))
        XCTAssertEqual(s.day(day(1))?.status, .moved(to: day(3)))
        XCTAssertEqual(s.day(day(3))?.status, .done)
        XCTAssertEqual(s.day(day(2))?.status, .missed)
        XCTAssertEqual(s.weeks[0].sessionsDone, 1)
    }

    func testARaceStandsInForARaceableSession() throws {
        let base = schedule(today: day(-1))
        let vo2 = try XCTUnwrap(sessionDays(base, week: 1).first { $0.session!.kind == .vo2 })
        let n = Int(vo2.date.timeIntervalSince(Self.monday) / 86_400)
        let race = TrainingRide(date: day(n, hour: 19), tss: 40, minutes: 40, isRace: true)
        XCTAssertEqual(schedule(rides: [race], today: day(n + 1)).day(vo2.date)?.status, .done)
        // Offered: a points race at the rider's time, about the session's length.
        let points = PlanRace(event: EventSpec(mode: .points, mapID: "london", laps: 3, start: day(n, hour: 18)), minutes: 55)
        let hillClimb = PlanRace(event: EventSpec(mode: .hillClimb, mapID: "col", laps: 1, start: day(n, hour: 18)), minutes: 55)
        let tooEarly = PlanRace(event: EventSpec(mode: .scratch, mapID: "london", laps: 3, start: day(n, hour: 9)), minutes: 55)
        let offered = schedule(races: [hillClimb, tooEarly, points], today: day(n, hour: 8)).day(vo2.date)?.session?.race
        XCTAssertEqual(offered, points)
        XCTAssertNil(schedule(races: [points], today: day(n, hour: 19)).day(vo2.date)?.session?.race, "it's started")
    }

    // MARK: Form

    func testATiredRidersHardDayIsEasedAndAVeryTiredOnesIsSwapped() throws {
        let base = schedule(today: day(-1))
        let thr = try XCTUnwrap(sessionDays(base, week: 1).first { $0.session!.kind == .threshold })
        let n = Int(thr.date.timeIntervalSince(Self.monday) / 86_400)
        let fine = schedule(fitness: Fitness(formValue: -5), today: day(n))
        XCTAssertEqual(fine.todayDay?.session?.kind, .threshold)
        XCTAssertEqual(fine.todayDay?.session?.bias, 0)

        let tired = schedule(fitness: Fitness(formValue: -24), today: day(n))
        XCTAssertEqual(tired.todayDay?.session?.kind, .threshold)
        XCTAssertEqual(tired.todayDay?.session?.bias, -0.05)
        XCTAssertEqual(tired.todayDay?.session?.adaptations, [.easedForForm(form: -24)])

        let spent = schedule(fitness: Fitness(formValue: -35), today: day(n))
        let today = try XCTUnwrap(spent.todayDay?.session)
        XCTAssertEqual(today.kind, .recovery)
        guard case .restForForm(let form, let was, let movedTo)? = today.adaptations.first else { return XCTFail("\(today.adaptations)") }
        XCTAssertEqual(form, -35)
        XCTAssertEqual(was, .threshold)
        if let movedTo {
            XCTAssertEqual(spent.day(movedTo)?.session?.kind, .threshold)
            XCTAssertEqual(spent.day(movedTo)?.session?.adaptations.last, .moved(from: thr.date, why: .tired))
        }
    }

    func testComingBackFromABreakEasesTheWeeksHardSessions() throws {
        let base = schedule(today: day(-1))
        let thr = try XCTUnwrap(sessionDays(base, week: 2).first { $0.session!.kind == .threshold })
        let n = Int(thr.date.timeIntervalSince(Self.monday) / 86_400)
        let s = schedule(rides: [TrainingRide(date: day(n - 12, hour: 18), tss: 60, minutes: 60)], today: day(n))
        let session = try XCTUnwrap(s.todayDay?.session)
        XCTAssertEqual(session.kind, .sweetSpot, "a step easier")
        XCTAssertEqual(session.adaptations, [.backFromBreak(days: 12, was: .threshold)])
        XCTAssertFalse(s.weeks[2].days.contains { $0.isAhead && $0.session?.kind == .vo2 }, "the week's VO₂ too")
    }

    // MARK: The threshold

    func testATestSoonAfterTheThresholdWasSetIsSkipped() throws {
        let s = schedule(fitness: Fitness(ftpSetOn: day(-3)), today: day(0))
        let tuesday = try XCTUnwrap(s.day(day(1)))
        XCTAssertEqual(tuesday.session?.kind, .endurance)
        XCTAssertEqual(tuesday.session?.adaptations, [.testNotNeeded(ftpSetOn: day(-3))])
        // Set six weeks ago, the plan's own test stands.
        XCTAssertEqual(schedule(fitness: Fitness(ftpSetOn: day(-42)), today: day(0)).day(day(1))?.session?.kind, .test)
    }

    func testAThresholdSixWeeksOldGetsATestAdded() throws {
        // Week 2 has no test of its own; the threshold was set 50 days before its first riding day.
        let s = schedule(fitness: Fitness(ftpSetOn: day(8 - 50)), today: day(7))
        let tuesday = try XCTUnwrap(s.day(day(8)))
        XCTAssertEqual(tuesday.session?.kind, .test)
        guard case .retestAdded(let days, _)? = tuesday.session?.adaptations.first else { return XCTFail("\(String(describing: tuesday.session))") }
        XCTAssertEqual(days, 50)
        // Set lately: nothing added.
        XCTAssertEqual(schedule(fitness: Fitness(ftpSetOn: day(1)), today: day(7)).day(day(8))?.session?.kind, .threshold)
    }

    func testATestIsDoneByATestWorkoutOrANewThreshold() {
        let rode = schedule(rides: [TrainingRide(date: day(1, hour: 18), tss: 25, workoutID: "ramp-test", minutes: 22)], today: day(2))
        XCTAssertEqual(rode.day(day(1))?.status, .done)
        let set = schedule(fitness: Fitness(ftpSetOn: day(1, hour: 19)), today: day(2))
        XCTAssertEqual(set.day(day(1))?.status, .done)
        let easy = schedule(rides: [TrainingRide(date: day(1, hour: 18), tss: 60, minutes: 60)], today: day(2))
        XCTAssertNotEqual(easy.day(day(1))?.status, .done, "an endurance ride isn't a test")
    }

    // MARK: The rider's changes

    func testTheRiderCanSkipOrMoveADay() throws {
        let base = schedule(today: day(7))
        let thr = try XCTUnwrap(sessionDays(base, week: 1).first { $0.session!.kind == .threshold })
        let skipped = schedule(Self.plan, enrol(changes: [PlanChange(day: thr.date, action: .skip)]), today: day(7))
        XCTAssertEqual(skipped.day(thr.date)?.status, .skipped)
        XCTAssertEqual(skipped.weeks[1].sessionsPlanned, base.weeks[1].sessionsPlanned - 1)

        let wednesday = day(9)
        XCTAssertNil(base.day(wednesday)?.session, "Wednesday isn't a riding day")
        let moved = schedule(Self.plan, enrol(changes: [PlanChange(day: thr.date, action: .move(to: wednesday))]), today: day(7))
        XCTAssertEqual(moved.day(thr.date)?.status, .moved(to: wednesday))
        XCTAssertEqual(moved.day(wednesday)?.session?.kind, .threshold)
        XCTAssertEqual(moved.day(wednesday)?.session?.adaptations, [.moved(from: thr.date, why: .rider)])
        XCTAssertEqual(moved.day(wednesday)?.status, .planned)
    }

    // MARK: Progress

    func testAWeeksProgressCountsSessionsAndStress() throws {
        let base = schedule(today: day(-1))
        let w2 = sessionDays(base, week: 1)
        let firstN = Int(w2[0].date.timeIntervalSince(Self.monday) / 86_400)
        let s = schedule(rides: [TrainingRide(date: day(firstN, hour: 18), tss: w2[0].session!.tss, workoutID: w2[0].session!.workout?.id, minutes: 60)],
                         today: day(firstN + 1))
        let p = try XCTUnwrap(s.progress(weekStarting: day(7)))
        XCTAssertEqual(p.planName, "Test Plan")
        XCTAssertEqual(p.week, 2)
        XCTAssertEqual(p.weeks, 4)
        XCTAssertEqual(p.sessionsDone, 1)
        XCTAssertEqual(p.sessionsPlanned, 4)
        XCTAssertEqual(p.stressDone, w2[0].session!.tss, accuracy: 0.01)
        XCTAssertEqual(p.stressPlanned, w2.reduce(0) { $0 + $1.session!.tss }, accuracy: 0.01)
        XCTAssertNil(s.progress(weekStarting: day(70)))
        XCTAssertEqual(s.currentWeek, 1)
        XCTAssertEqual(s.next?.date, w2[1].date)
    }

    func testAPlanThatRepeatsGoesOn() throws {
        let keep = try XCTUnwrap(PlanCatalog.library.first { $0.id == "keep-fit" })
        let e = PlanEnrolment(planID: keep.id, start: day(0), days: [2, 4, 7], hours: 5, ftpAtStart: 250)
        let s = PlanSchedule(plan: keep, enrolment: e, fitness: Fitness(), rides: [], now: day(70), calendar: Self.cal)
        XCTAssertFalse(s.isFinished)
        XCTAssertEqual(s.currentWeek, 10)
        XCTAssertGreaterThanOrEqual(s.weeks.count, 12)
        XCTAssertEqual(s.weeks[10].phase, keep.weeks[2].phase)
        let done = PlanSchedule(plan: PlanTests.plan, enrolment: enrol(), library: Self.library, fitness: Fitness(), rides: [], now: day(40), calendar: Self.cal)
        XCTAssert(done.isFinished)
        XCTAssertNil(done.next)
    }

    func testAnEnrolmentSurvivesBeingSaved() throws {
        let e = enrol(changes: [PlanChange(day: day(1), action: .skip), PlanChange(day: day(2), action: .move(to: day(3)))])
        XCTAssertEqual(try JSONDecoder().decode(PlanEnrolment.self, from: JSONEncoder().encode(e)), e)
        XCTAssertEqual(PlanEnrolment(planID: "x", start: day(0), days: [7, 2, 2, 9], hours: 5, ftpAtStart: 200).days, [2, 7])
        XCTAssertEqual(PlanEnrolment(planID: "x", start: day(0), days: [2, 4], hours: 5, ftpAtStart: 200).longRideDay, 4)
    }

    /// A plan keeps its days wherever it's opened: begun on a Monday in London, it's still that Monday in New York and in
    /// Auckland, with the same skipped and moved days. One saved before days had names is read right to the west.
    func testAPlanKeepsItsDaysInAnotherTimeZone() throws {
        func zone(_ id: String) -> Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: id)!
            return c
        }
        let london = zone("Europe/London")
        func at(_ n: Int, _ cal: Calendar) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 2 + n))! }
        let e = PlanEnrolment(planID: Self.plan.id, start: at(0, london), startDay: DayName.of(at(0, london), in: london), days: [2, 4, 6, 7],
                              hours: 6, ftpAtStart: 250,
                              changes: [PlanChange(day: at(1, london), action: .skip, calendar: london),
                                        PlanChange(day: at(3, london), action: .move(to: at(4, london)), calendar: london)])
        let kept = try JSONDecoder().decode(PlanEnrolment.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(kept, e)
        // As an older version saved it: the dates alone.
        var old = e
        old.startDay = nil
        old.changes = [PlanChange(day: at(1, london), action: .skip), PlanChange(day: at(3, london), action: .move(to: at(4, london)))]
        for (id, enrolment) in [("Europe/London", kept), ("America/New_York", kept), ("Pacific/Auckland", kept), ("America/Los_Angeles", kept),
                                ("Europe/London", old), ("America/New_York", old), ("America/Los_Angeles", old)] {
            let cal = zone(id)
            let s = PlanSchedule(plan: Self.plan, enrolment: enrolment, library: Self.library, fitness: Fitness(), rides: [],
                                 races: Races(list: []), now: at(0, cal).addingTimeInterval(9 * 3600), calendar: cal)
            XCTAssertEqual(s.weeks[0].start, at(0, cal), id)
            XCTAssertEqual(s.currentWeek, 0, id)
            XCTAssertEqual(s.day(at(1, cal))?.status, .skipped, id)
            XCTAssertEqual(s.day(at(3, cal))?.status, .moved(to: at(4, cal)), id)
            XCTAssertNotNil(s.day(at(4, cal))?.session, id)
        }
    }

    /// Older versions still read what's saved: the dates are where they were, and only new names are added.
    func testAnOlderVersionReadsTheSavedPlan() throws {
        struct OldChange: Codable { var day: Date; var action: PlanChange.Action }
        struct OldEnrolment: Codable { var planID: String; var start: Date; var days: [Int]; var hours: Double; var changes: [OldChange] }
        let e = PlanEnrolment(planID: "x", start: day(0), startDay: "2026-11-02", days: [2], hours: 5, ftpAtStart: 200,
                              changes: [PlanChange(day: day(1), action: .move(to: day(2)), calendar: Self.cal)])
        let old = try JSONDecoder().decode(OldEnrolment.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(old.start, day(0))
        XCTAssertEqual(old.changes[0].day, day(1))
        XCTAssertEqual(old.changes[0].action, .move(to: day(2)))
    }
}
