import XCTest
@testable import BikarCore

/// The fitness model (Sources/BikarCore/Training): zones, a ride's stress, the power curve, fitness, fatigue and form,
/// the threshold's history and spotting a rise, how closely efforts were ridden, and the week's summary.
final class FitnessTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    /// Noon on Friday 15 January 2027, UTC.
    private let now = Date(timeIntervalSince1970: 1_800_000_000 + 12 * 3600 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400))

    private func ride(_ daysAgo: Int, _ tss: Double, minutes: Int = 60, race: Bool = false) -> TrainingRide {
        TrainingRide(date: now.addingTimeInterval(-Double(daysAgo) * 86_400), tss: tss, minutes: minutes, isRace: race, distance: 30_000)
    }

    // MARK: Zones

    func testPowerZonesAreCogganStyleFractionsOfThreshold() {
        XCTAssertEqual(PowerZone.of(fraction: 0.30), .z1)
        XCTAssertEqual(PowerZone.of(fraction: 0.55), .z1)
        XCTAssertEqual(PowerZone.of(fraction: 0.56), .z2)
        XCTAssertEqual(PowerZone.of(fraction: 0.90), .z3)
        XCTAssertEqual(PowerZone.of(fraction: 1.00), .z4)
        XCTAssertEqual(PowerZone.of(fraction: 1.10), .z5)
        XCTAssertEqual(PowerZone.of(fraction: 1.30), .z6)
        XCTAssertEqual(PowerZone.of(fraction: 1.50), .z6)
        XCTAssertEqual(PowerZone.of(fraction: 2.00), .z7)
        XCTAssertEqual(PowerZone.of(watts: 250, ftp: 250), .z4)
        // At 200 W the zones run 0–111, 112–151, 152–181, 182–211, 212–241, 242–301, 302 up.
        XCTAssertEqual(PowerZone.z1.watts(ftp: 200).low, 0)
        XCTAssertEqual(PowerZone.z1.watts(ftp: 200).high, 111)
        XCTAssertEqual(PowerZone.z2.watts(ftp: 200).low, 112)
        XCTAssertEqual(PowerZone.z4.watts(ftp: 200).high, 211)
        XCTAssertEqual(PowerZone.z7.watts(ftp: 200).low, 302)
        XCTAssertNil(PowerZone.z7.watts(ftp: 200).high)
        XCTAssertEqual(PowerZone.seconds([100, 100, 200, 300, 0], ftp: 200), [3, 0, 0, 1, 0, 1, 0])
    }

    func testHeartZonesSplitAtTenthsOfMaximum() {
        XCTAssertEqual(HeartZone.of(bpm: 119, maxHR: 200), .z1)
        XCTAssertEqual(HeartZone.of(bpm: 120, maxHR: 200), .z2)
        XCTAssertEqual(HeartZone.of(bpm: 185, maxHR: 200), .z5)
        XCTAssertEqual(HeartZone.z1.bpm(maxHR: 200), 0...119)
        XCTAssertEqual(HeartZone.z2.bpm(maxHR: 200), 120...139)
        XCTAssertEqual(HeartZone.z5.bpm(maxHR: 200), 180...200)
        XCTAssertEqual(HeartZone.allCases.map { $0.rawValue }, [1, 2, 3, 4, 5])
    }

    // MARK: A ride's stress

    func testAnHourAtThresholdIsAHundred() {
        let hour = [Double](repeating: 250, count: 3600)
        let s = RideStress.power(hour, ftp: 250)
        XCTAssertEqual(s.normalizedPower, 250, accuracy: 0.001)
        XCTAssertEqual(s.intensity, 1, accuracy: 0.0001)
        XCTAssertEqual(s.tss, 100, accuracy: 0.01)
        XCTAssertEqual(s.kilojoules, 900, accuracy: 0.001)
        XCTAssertEqual(s.source, .power)
        // Half an hour at 75%: 0.5 × 0.75² × 100.
        XCTAssertEqual(RideStress.power([Double](repeating: 150, count: 1800), ftp: 200).tss, 28.125, accuracy: 0.01)
    }

    func testNormalisedPowerWeighsSurgesAsTheRideDoes() {
        // Alternate minutes at 100 and 300 W: the average is 200, but normalised power is well over it.
        let surges = (0..<1800).map { ($0 / 60) % 2 == 0 ? 100.0 : 300.0 }
        let np = RideStress.normalizedPower(surges)
        XCTAssertGreaterThan(np, 230)
        XCTAssertLessThan(np, 260)
        // Under 30 seconds it's the plain average.
        XCTAssertEqual(RideStress.normalizedPower([100, 200, 300]), 200)
        XCTAssertEqual(RideStress.normalizedPower([]), 0)
        // The ride's own way: each full 30-second window's average to the fourth power.
        var windows: [Double] = []
        for end in 30...surges.count { windows.append(surges[(end - 30)..<end].reduce(0, +) / 30) }
        let direct = pow(windows.map { pow($0, 4) }.reduce(0, +) / Double(windows.count), 0.25)
        XCTAssertEqual(np, direct, accuracy: 0.01)
    }

    func testHeartRateGivesStressWhenThereIsNoPower() {
        // An hour at threshold heart rate (90% of 200) is a hundred; resting is nothing.
        let threshold = [Int?](repeating: 180, count: 3600)
        XCTAssertEqual(RideStress.heart(threshold, maxHR: 200).tss, 100, accuracy: 0.01)
        XCTAssertEqual(RideStress.heart([Int?](repeating: 60, count: 3600), maxHR: 200).tss, 0, accuracy: 0.01)
        // An easy hour, halfway from resting to threshold: a quarter.
        XCTAssertEqual(RideStress.heart([Int?](repeating: 120, count: 3600), maxHR: 200).tss, 25, accuracy: 0.01)
        XCTAssertEqual(RideStress.heart([nil, nil], maxHR: 200), .none)
        // Power wins when there's power; heart rate when there isn't.
        let zeros = [Double](repeating: 0, count: 3600)
        XCTAssertEqual(RideStress.of(power: zeros, heart: threshold, ftp: 250, maxHR: 200).source, .heart)
        XCTAssertEqual(RideStress.of(power: [Double](repeating: 200, count: 3600), heart: threshold, ftp: 250, maxHR: 200).source, .power)
        XCTAssertEqual(RideStress.of(power: zeros, heart: [], ftp: 250, maxHR: 200).source, .none)
    }

    // MARK: The power curve

    func testBestsAreTheHighestAverageOverEachLength() {
        // Ten minutes at 200 W with a 20-second burst of 600 W and a five-minute stretch at 300 W.
        var watts = [Double](repeating: 200, count: 600)
        for i in 100..<120 { watts[i] = 600 }
        for i in 300..<600 { watts[i] = 300 }
        let b = PowerCurve.bests(watts)
        XCTAssertEqual(b[1], 600)
        XCTAssertEqual(b[5], 600)
        XCTAssertEqual(b[15], 600)
        XCTAssertEqual(b[30] ?? 0, (20 * 600 + 10 * 200) / 30, accuracy: 0.001)
        XCTAssertEqual(b[300], 300)
        XCTAssertEqual(b[600] ?? 0, watts.reduce(0, +) / 600, accuracy: 0.001)
        XCTAssertNil(b[1200], "longer than the ride")

        let old = RideBests(date: now.addingTimeInterval(-200 * 86_400), bests: [5: 900, 60: 400], id: "old")
        let recent = RideBests(date: now.addingTimeInterval(-10 * 86_400), bests: [5: 700, 60: 420, 300: 320], id: "new")
        let allTime = PowerCurve.best([old, recent])
        XCTAssertEqual(allTime[5]?.watts, 900)
        XCTAssertEqual(allTime[5]?.rideID, "old")
        XCTAssertEqual(allTime[60]?.watts, 420)
        let ninety = PowerCurve.best([old, recent], since: now.addingTimeInterval(-90 * 86_400))
        XCTAssertEqual(ninety[5]?.watts, 700)
        XCTAssertNil(PowerCurve.best([old, recent], until: now.addingTimeInterval(-100 * 86_400))[300])
    }

    func testARideAnalysisCountsZonesStressAndBests() {
        let power = [Double](repeating: 150, count: 600) + [Double](repeating: 260, count: 600)
        let heart: [Int?] = [Int?](repeating: 140, count: 600) + [Int?](repeating: 175, count: 600)
        let a = RideAnalysis.of(power: power, heart: heart, ftp: 250, maxHR: 190)
        XCTAssertEqual(a.powerZones, [0, 600, 0, 600, 0, 0, 0])
        XCTAssertEqual(a.heartZones, [0, 0, 600, 0, 600])
        XCTAssertEqual(a.stress.source, .power)
        XCTAssertEqual(a.bests[600], 260)
        XCTAssertTrue(a.hasHeart)
        XCTAssertTrue(a.hasPower)
        let back = try? JSONDecoder().decode(RideAnalysis.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(back, a)
    }

    // MARK: Fitness, fatigue and form

    func testOneRideMovesFitnessAndFatigue() {
        let m = FitnessModel(rides: [ride(0, 100)], ftp: 250, now: now, calendar: cal)
        XCTAssertEqual(m.days.count, 1)
        XCTAssertEqual(m.today.fitness, 100 / 42, accuracy: 0.0001)
        XCTAssertEqual(m.today.fatigue, 100 / 7, accuracy: 0.0001)
        XCTAssertEqual(m.today.form, 100 / 42 - 100 / 7, accuracy: 0.0001)
        XCTAssertEqual(m.morning(now).fitness, 0, "this morning was before the ride")
        XCTAssertNil(m.form(on: now), "too little history to say")
        XCTAssertEqual(FitnessModel(rides: [], ftp: 250, now: now, calendar: cal).today.fitness, 0)
    }

    func testTheModelAgreesWithTrainingLoad() {
        let rides = (0..<60).filter { $0 % 3 != 1 }.map { ride($0, Double(40 + ($0 * 7) % 60)) }
        let m = FitnessModel(rides: rides, ftp: 250, now: now, calendar: cal)
        let load = TrainingLoad.from(rides, now: now, calendar: cal)
        XCTAssertEqual(m.today.fitness, load.fitness, accuracy: 0.0001)
        XCTAssertEqual(m.today.fatigue, load.fatigue, accuracy: 0.0001)
        XCTAssertEqual(m.today.form, load.form, accuracy: 0.0001)
    }

    func testSteadyRidingSettlesAndRestFreshensYouUp() {
        // Sixty TSS every day for six months, today included: fitness and fatigue both close to sixty.
        let steady = (0..<180).map { ride($0, 60) }
        let m = FitnessModel(rides: steady, ftp: 250, now: now, calendar: cal)
        XCTAssertEqual(m.today.fitness, 60, accuracy: 1)
        XCTAssertEqual(m.today.fatigue, 60, accuracy: 0.01)
        // Form at the start of today is yesterday's end.
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        XCTAssertEqual(m.form(on: now)!, m.day(yesterday).form, accuracy: 0.0001)
        XCTAssertEqual(m.fitness(on: now)!, m.day(yesterday).fitness, accuracy: 0.0001)
        // A week off: fatigue falls much faster than fitness, so form rises.
        let week = FitnessModel.project(from: m.today, plannedTSS: [0, 0, 0, 0, 0, 0, 0], calendar: cal)
        XCTAssertEqual(week.count, 7)
        XCTAssertGreaterThan(week.last!.form, 20)
        XCTAssertGreaterThan(week.last!.fitness, 48)
        XCTAssertEqual(week.last!.date, cal.startOfDay(for: cal.date(byAdding: .day, value: 7, to: now)!))
        // The model carries on past today without riding.
        let ahead = m.day(cal.date(byAdding: .day, value: 7, to: now)!)
        XCTAssertEqual(ahead.form, week.last!.form, accuracy: 0.0001)
        XCTAssertEqual(m.days(from: yesterday, through: now).count, 2)
    }

    func testFormStates() {
        XCTAssertEqual(FormState.of(30), .rested)
        XCTAssertEqual(FormState.of(10), .fresh)
        XCTAssertEqual(FormState.of(0), .neutral)
        XCTAssertEqual(FormState.of(-20), .building)
        XCTAssertEqual(FormState.of(-40), .overreaching)
    }

    // MARK: The threshold's history

    func testHistoryIsReadBackFromRides() {
        let d = { (n: Int) in self.now.addingTimeInterval(-Double(n) * 86_400) }
        let rides = [
            FTPRideFact(date: d(100), ftp: 230),
            FTPRideFact(date: d(90), ftp: 230),
            FTPRideFact(date: d(80), ftp: 240),
            FTPRideFact(date: d(60), ftp: 240, rampEstimate: 262),
            FTPRideFact(date: d(58), ftp: 240),
            FTPRideFact(date: d(50), ftp: 262),
        ]
        let h = FTPHistory(set: [], rides: rides)
        XCTAssertEqual(h.changes.map(\.watts), [230, 240, 262])
        XCTAssertEqual(h.changes.map(\.source), [.ridden, .ridden, .test])
        XCTAssertEqual(h.changes[2].date, d(60), "dated at the test it came from")
        XCTAssertEqual(h.lastSet?.watts, 262)
        XCTAssertEqual(h.ftp(on: d(85)), 230)
        XCTAssertEqual(h.ftp(on: d(70)), 240)
        XCTAssertNil(h.ftp(on: d(200)))

        // A change kept since then explains the next ride's threshold: nothing is read back for it.
        let kept = FTPChange(date: d(45), watts: 270, source: .manual)
        let both = FTPHistory(set: [kept], rides: rides + [FTPRideFact(date: d(40), ftp: 270)])
        XCTAssertEqual(both.changes.map(\.watts), [230, 240, 262, 270])
        XCTAssertEqual(both.changes.last?.source, .manual)
        XCTAssertEqual(FitnessModel(rides: [], ftp: 270, ftpHistory: both, now: now, calendar: cal).ftpSetOn, d(45))
        // Only read-back changes: never set.
        XCTAssertNil(FTPHistory(set: [], rides: [FTPRideFact(date: d(3), ftp: 200)]).lastSet)
    }

    func testChangesByHandCloseTogetherAreOne() {
        var h = FTPHistory()
        h.add(FTPChange(date: now, watts: 255, source: .manual))
        let replaced = h.add(FTPChange(date: now.addingTimeInterval(5), watts: 260, source: .manual))
        XCTAssertEqual(replaced?.watts, 255)
        h.add(FTPChange(date: now.addingTimeInterval(10), watts: 265, source: .manual))
        XCTAssertEqual(h.changes.map(\.watts), [265])
        XCTAssertNil(h.add(FTPChange(date: now.addingTimeInterval(20), watts: 280, source: .test)))
        XCTAssertNil(h.add(FTPChange(date: now.addingTimeInterval(3600), watts: 270, source: .manual)))
        XCTAssertEqual(h.changes.map(\.watts), [265, 280, 270])
        // Its ledger key is the same on every device.
        XCTAssertEqual(FTPChange(date: Date(timeIntervalSince1970: 12.3456), watts: 1, source: .manual).id, "12346")
        // A source this version doesn't know reads as by hand.
        let json = #"{"date":0,"watts":250,"source":"coach"}"#.data(using: .utf8)!
        XCTAssertEqual(try JSONDecoder().decode(FTPChange.self, from: json).source, .manual)
    }

    func testARiseIsSpottedFromHardEffortsSinceTheThresholdWasSet() {
        let d = { (n: Int) in self.now.addingTimeInterval(-Double(n) * 86_400) }
        let rides = [
            RideBests(date: d(120), bests: [1200: 330]),          // too long ago
            RideBests(date: d(30), bests: [1200: 280, 300: 340]),  // 95% of 280 is 266
            RideBests(date: d(10), bests: [3600: 262]),
        ]
        let rise = FTPDetector.rise(ftp: 250, rides: rides, now: now)
        XCTAssertEqual(rise?.watts, 266)
        XCTAssertEqual(rise?.duration, 1200)
        XCTAssertEqual(rise?.effort, 280)
        XCTAssertEqual(rise?.date, d(30))
        // Set since that effort: only the hour counts.
        XCTAssertEqual(FTPDetector.rise(ftp: 250, rides: rides, since: d(20), now: now)?.watts, 262)
        // Not 2% up: nothing.
        XCTAssertNil(FTPDetector.rise(ftp: 262, rides: rides, since: d(20), now: now))
        // Turned down at 266: 270 isn't 2% above it, 272 is.
        XCTAssertNil(FTPDetector.rise(ftp: 250, rides: rides + [RideBests(date: d(2), bests: [1200: 284])], declined: 266, now: now))
        XCTAssertEqual(FTPDetector.rise(ftp: 250, rides: rides + [RideBests(date: d(2), bests: [1200: 287])], declined: 266, now: now)?.watts, 273)
        XCTAssertNil(FTPDetector.rise(ftp: 250, rides: [], now: now))
    }

    func testTheTwentyMinuteTestMeasuresAThreshold() {
        let test = [IntervalScore(rep: 1, onTarget: 1, label: "Blow-out", seconds: 300, target: 262, avgPower: 265),
                    IntervalScore(rep: 2, onTarget: 1, label: "Test", seconds: 1200, avgPower: 280, free: true)]
        XCTAssertEqual(FTPTest.estimate(workoutID: "test-20", intervals: test), 266)
        XCTAssertEqual(FTPTest.effort(workoutID: "test-20", intervals: test), 280)
        XCTAssertNil(FTPTest.estimate(workoutID: "ss-60", intervals: test), "only the test")
        XCTAssertNil(FTPTest.estimate(workoutID: "test-20", intervals: [test[0], IntervalScore(rep: 2, onTarget: 1, seconds: 600, avgPower: 300, free: true)]),
                     "stopped halfway: no result")
        XCTAssertNil(FTPTest.estimate(workoutID: "test-20", intervals: nil))
    }

    // MARK: How closely the efforts were ridden

    func testIntervalAccuracyWeighsEachEffortByItsLength() throws {
        let efforts = [
            IntervalScore(rep: 1, onTarget: 0.95, seconds: 300, target: 300, avgPower: 306),  // 2% over
            IntervalScore(rep: 2, onTarget: 0.60, seconds: 100, target: 300, avgPower: 270),  // 10% under
            IntervalScore(rep: 3, onTarget: 1, seconds: 20, target: 600, avgPower: 650, free: true),
        ]
        let a = try XCTUnwrap(IntervalAccuracy.of(efforts))
        XCTAssertEqual(a.efforts.count, 3)
        XCTAssertNil(a.efforts[2].deviation, "a free effort has nothing to hold")
        XCTAssertEqual(a.efforts[0].deviation!, 0.02, accuracy: 0.0001)
        XCTAssertEqual(a.meanDeviation, (0.02 * 300 + 0.10 * 100) / 400, accuracy: 0.0001)
        XCTAssertEqual(a.onTarget, (0.95 * 300 + 0.6 * 100) / 400, accuracy: 0.0001)
        XCTAssertEqual(a.verdict, .close)
        XCTAssertEqual(a.worst?.rep, 2)
        XCTAssertEqual(IntervalAccuracy.of([efforts[0]])?.verdict, .spotOn)
        XCTAssertNil(IntervalAccuracy.of([IntervalScore(rep: 1, onTarget: 0.5)]), "road intervals carry no target")
    }

    // MARK: The week

    func testTheWeekRunsMondayToSunday() {
        // `now` is a Friday: this week's rides are Monday to today.
        XCTAssertEqual(cal.component(.weekday, from: now), 6)
        let monday = WeekSummary.weekStart(now, calendar: cal)
        XCTAssertEqual(cal.component(.weekday, from: monday), 2)
        XCTAssertEqual(monday, cal.startOfDay(for: now.addingTimeInterval(-4 * 86_400)))
        let rides = [ride(0, 80, minutes: 90, race: true), ride(2, 50), ride(4, 40), ride(5, 100, minutes: 120), ride(12, 60)]
        let m = FitnessModel(rides: rides, ftp: 250, now: now, calendar: cal)
        let week = WeekSummary.week(of: now, model: m)
        XCTAssertTrue(week.isCurrent)
        XCTAssertEqual(week.rides, 3)
        XCTAssertEqual(week.races, 1)
        XCTAssertEqual(week.minutes, 210)
        XCTAssertEqual(week.tss, 170)
        XCTAssertEqual(week.distance, 90_000)
        XCTAssertEqual(week.daysRidden, 3)
        XCTAssertEqual(week.fitnessBefore, m.morning(monday).fitness, accuracy: 0.0001)
        XCTAssertEqual(week.fitnessAfter, m.today.fitness, accuracy: 0.0001)
        XCTAssertGreaterThan(week.fitnessChange, 0)
        // A Wednesday ride's week so far: Monday and Wednesday.
        let wednesday = now.addingTimeInterval(-2 * 86_400)
        let soFar = WeekSummary.week(of: wednesday, model: m, through: wednesday)
        XCTAssertEqual(soFar.rides, 2)
        XCTAssertEqual(soFar.tss, 90)
        XCTAssertEqual(soFar.fitnessAfter, m.day(wednesday).fitness, accuracy: 0.0001)
        let last = WeekSummary.recent(2, model: m)
        XCTAssertEqual(last.count, 2)
        XCTAssertFalse(last[1].isCurrent)
        XCTAssertEqual(last[1].rides, 1, "Sunday's ride, five days ago")
        XCTAssertEqual(last[1].tss, 100)
    }
}
