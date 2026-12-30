import XCTest
@testable import BikarCore

/// What keeps a race's results right when riders go quiet, finish late, or send what never happened.
final class RaceFairnessTests: XCTestCase {
    private func rider(_ id: String, _ c: [CrossingMsg] = [], progress: Double = 0, bot: Bool = false, host: String? = nil, genuine: Bool = true) -> Entrant {
        Entrant(id: id, name: id, flag: "", category: "B", isYou: id == "me", isBot: bot, progress: progress, crossings: c, host: host, genuine: genuine)
    }

    private func race(_ mode: RideMode, _ map: String, laps: Int) -> EventSpec {
        EventSpec(mode: mode, mapID: map, laps: laps, start: Date(timeIntervalSince1970: 1_800_000_000), isPrivate: true)
    }

    // MARK: Race IDs

    /// A race's ID, worked out from its fields as every version has it: what the remembered one must be.
    private func formula(_ e: EventSpec) -> Data {
        let lap = e.design.map { MapLap.of($0).physicsHash } ?? "-"
        var s = "bikar-race|\(BikarNetwork.main)|\(MapLap.rulesVersion)|\(e.mapID)|\(lap)|\(e.mode.rawValue)|\(e.laps)|\(Int(e.start.timeIntervalSince1970))"
        s += "|\(e.minutes)|\(e.workout?.rawValue ?? "-")|\(e.nonce)|\(e.series ?? "-")|\(e.category?.rawValue ?? "open")"
        if let w = e.waitFor { s += "|waits \(w)" }
        if let x = e.special { s += "|special \(x.id)" }
        if let w = e.worlds { s += "|worlds \(w)" }
        if let w = e.mapWad { s += "|wad \(w)" }
        if let h = e.heatOf { s += "|heat \(Int(h.timeIntervalSince1970))" }
        return Data(s.utf8).sha256()
    }

    func testARememberedRaceIDIsTheOneItsFieldsGive() throws {
        // Two weeks of the calendar round a Worlds (28 November 2026), each category, a heat of each, and private races.
        var events = EventCalendar.events(around: Date(timeIntervalSince1970: 1_795_500_000), before: 0, after: 48 * 14).flatMap { [$0] + $0.categoryRaces }
        XCTAssertTrue(events.contains { $0.worlds != nil })
        events += events.filter(\.mode.isRace).prefix(200).map { $0.heat(at: $0.start.addingTimeInterval(120)) }
        for (i, waits) in [Int?.none, 0, 1, 6].enumerated() {
            var e = race(.points, "lakeside", laps: 3)
            e.nonce = UInt32(i)
            e.waitFor = waits
            events.append(e)
        }
        var elsewhere = race(.scratch, "no-such-map", laps: 1)
        events.append(elsewhere)
        elsewhere.mapWad = String(repeating: "ab", count: 32)
        events.append(elsewhere)
        for _ in 0..<2 {   // worked out, then remembered
            for e in events {
                XCTAssertEqual(e.raceID, formula(e), e.title)
                XCTAssertEqual(e.race64, formula(e).readBE(UInt64.self, at: 0))
            }
        }
        var early = EventSpec.practice(map: "lakeside", category: .c)
        let id = early.race64
        early.startedEarly = early.start.addingTimeInterval(-30)
        XCTAssertEqual(early.race64, id, "started early, it's still the same race")
    }

    // MARK: Elimination

    /// A crossing of lap line `lap` on Harbour, which takes 211 s a lap at the least.
    private func line(_ lap: Int, _ t: Double) -> CrossingMsg { CrossingMsg(race: 1, kind: .lap, index: lap, lap: lap, time: t) }

    func testARiderWhoGoesQuietIsStillInTheRace() {
        let e = race(.elimination, "harbour", laps: 4)
        var roster = RaceRoster()
        var crossed: [String: [CrossingMsg]] = [:]
        func standings(_ heard: [String], at t: Double, progress: Double) -> [String: Int] {
            let rows = roster.standings(e, riding: heard.map { rider($0, crossed[$0] ?? [], progress: progress) }, left: [],
                                        crossings: { crossed[$0] ?? [] }, leavesOut: { _ in false }, now: t)
            return Dictionary(uniqueKeysWithValues: rows.compactMap { r in r.eliminatedOnLap.map { (r.id, $0) } })
        }
        XCTAssertEqual(standings(["me", "a", "b", "x"], at: 590, progress: 5_880), [:])
        // X, last on the road, goes quiet as everyone else crosses: you're last of those heard, but not out.
        crossed = ["a": [line(1, 600)], "b": [line(1, 601)], "me": [line(1, 603)]]
        XCTAssertEqual(standings(["me", "a", "b"], at: 604, progress: 5_930), [:], "X hasn't crossed yet")
        // X is heard again, across the line.
        crossed["x"] = [line(1, 606)]
        XCTAssertEqual(standings(["me", "a", "b", "x"], at: 610, progress: 5_990), ["x": 1])
        // Next lap X is long gone, and A goes quiet for good: the 60 s rule puts A out, nobody else.
        for (id, t) in [("b", 1_200.0), ("me", 1_202)] { crossed[id]?.append(line(2, t)) }
        XCTAssertEqual(standings(["me", "b"], at: 1_203, progress: 11_850), ["x": 1])
        XCTAssertEqual(standings(["me", "b"], at: 1_262, progress: 12_400), ["x": 1, "a": 2])
    }

    func testASettledLapIsNeverWorkedOutAgain() {
        let e = race(.elimination, "harbour", laps: 4)
        var roster = RaceRoster()
        let crossed = ["me": [line(1, 603)], "a": [line(1, 600)], "b": [line(1, 601)], "x": [line(1, 606)]]
        var flagged: Set<String> = []
        func out(at t: Double) -> [String: Int] {
            let riding = crossed.keys.sorted().filter { !flagged.contains($0) }.map { rider($0, crossed[$0]!, progress: 6_500) }
            let rows = roster.standings(e, riding: riding, left: [], crossings: { crossed[$0] ?? [] }, leavesOut: flagged.contains, now: t)
            return Dictionary(uniqueKeysWithValues: rows.compactMap { r in r.eliminatedOnLap.map { (r.id, $0) } })
        }
        XCTAssertEqual(out(at: 607), ["x": 1])
        XCTAssertEqual(out(at: 630), ["x": 1])
        flagged = ["x"]
        XCTAssertEqual(out(at: 640), [:], "X is left out, and you're not put out in their place")
    }

    // MARK: Riders who have gone home

    func testABotThatHasGoneHomeIsStillYourOwnBot() {
        let e = race(.scratch, "regents", laps: 1)
        func finish(_ t: Double) -> [CrossingMsg] { [CrossingMsg(race: 1, kind: .finish, index: 0, lap: 1, time: t)] }
        let crossed = ["mine": finish(400), "soft": finish(395), "me": finish(410), "demo": finish(405)]
        var roster = RaceRoster()
        let riding = [rider("me", crossed["me"]!, progress: 4_500), rider("mine", crossed["mine"]!, progress: 4_500, bot: true, host: "ME"),
                      rider("soft", crossed["soft"]!, progress: 4_500, bot: true, host: "ELSE", genuine: false), rider("demo", crossed["demo"]!, progress: 4_500)]
        let before = roster.standings(e, riding: riding, left: [], crossings: { crossed[$0] ?? [] }, leavesOut: { _ in false }, now: 420)
        XCTAssertEqual(before.map(\.id), ["mine", "demo", "me"], "a fill bot that isn't what its place says never counts")
        // The bots have gone, known only by their results (which don't say whose they were); another finisher has just gone.
        let left = ["mine", "soft"].map { rider($0, crossed[$0]!, progress: 4_442, bot: true) }
        let after = roster.standings(e, riding: [riding[0]], left: left, crossings: { crossed[$0] ?? [] }, leavesOut: { _ in false }, now: 480)
        XCTAssertEqual(after.map(\.id), before.map(\.id))
        let a = RaceRankings.pointsPlace(of: "me", in: before, ownHost: "ME"), b = RaceRankings.pointsPlace(of: "me", in: after, ownHost: "ME")
        XCTAssertEqual(b?.place, a?.place)
        XCTAssertEqual(b?.field, 2)
        XCTAssertEqual(a?.field, 2)
    }

    // MARK: Crossings that couldn't have been

    func testOnlyTheCoursesBannersInTheRacesLapsScore() throws {
        let e = race(.points, "lakeside", laps: 2)
        let lap = MapLap.of(try XCTUnwrap(e.design))
        let b = try XCTUnwrap(lap.segments.first)
        let kind: CrossingMsg.Kind = b.kind == .kom ? .kom : .sprint
        func points(_ c: CrossingMsg, now: Double = 3_000) -> Int { RaceScoring.standings(e, [rider("a", [c])], now: now)[0].points }
        let t = b.end / 9
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: b.id, lap: 0, time: t)), 5)
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: b.id, lap: 1, time: t + 1_100)), 5)
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: 999, lap: 0, time: t)), 0, "no such banner")
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind == .kom ? .sprint : .kom, index: b.id, lap: 0, time: t)), 0, "a banner of the other kind")
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: b.id, lap: 7, time: t)), 0, "a lap beyond the race")
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: b.id, lap: 1, time: 10)), 0, "sooner than anyone can ride there")
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: b.id, lap: 0, time: t), now: t - 5), 5, "a clock a little ahead of ours")
        XCTAssertEqual(points(CrossingMsg(race: 1, kind: kind, index: b.id, lap: 0, time: t), now: t - 100), 0, "not yet")
    }

    func testAFinishMustBeRideableAndTheEarlierOfTwoCounts() throws {
        let e = race(.scratch, "lakeside", laps: 2)
        func finish(_ t: Double) -> CrossingMsg { CrossingMsg(race: 1, kind: .finish, index: 0, lap: 2, time: t) }
        XCTAssertNil(RaceScoring.standings(e, [rider("a", [finish(300)])], now: 2_000)[0].time, "19.3 km in five minutes")
        for list in [[finish(1_500), finish(1_400)], [finish(1_400), finish(1_500)]] {
            XCTAssertEqual(RaceScoring.standings(e, [rider("a", list)], now: 2_000)[0].time, 1_400)
        }
        // A finish signed while the rider is half a lap short waits for them to get there, heard or not.
        var roster = RaceRoster()
        func time(_ heard: Bool, _ progress: Double, at now: Double) -> Double? {
            let c = [finish(1_400)]
            return roster.standings(e, riding: heard ? [rider("a", c, progress: progress)] : [], left: [], crossings: { _ in c }, leavesOut: { _ in false }, now: now)
                .first?.time
        }
        XCTAssertNil(time(true, 14_000, at: 1_400))
        XCTAssertNil(time(false, 0, at: 1_410))
        XCTAssertEqual(time(true, 19_290, at: 1_401), 1_400)
        XCTAssertEqual(time(false, 0, at: 1_600), 1_400, "and it stands once they've gone")
    }

    // MARK: Plausibility

    private struct Ride { var watts: Double, mass: Double, hold: Bool, every: Double, draft: Double }

    /// One lap of every map with the real physics: a steady target or surges and coasting, alone, drafted or in and out of
    /// the draft, heard four times a second to once in three, with power as phones send it (a 3 s average).
    func testNoHonestRiderIsFlaggedOnAnyMap() {
        let rides = [Ride(watts: 144, mass: 84, hold: true, every: 0.5, draft: 0.68), Ride(watts: 120, mass: 93, hold: false, every: 1.5, draft: 0.68),
                     Ride(watts: 240, mass: 75, hold: false, every: 0.5, draft: 1), Ride(watts: 350, mass: 93, hold: false, every: 3, draft: 0.8)]
        var ridden = 0.0
        for d in MapLibrary.all where d.id != "tour" {
            let lap = MapLap.of(d)
            for (n, x) in rides.enumerated() {
                var check = RiderCheck(), me = LapRider(), t = 0.0, sent = -10.0, flags = 0, heard = 0
                var recent: [Double] = []
                let dt = 0.25
                while me.lap == 0, t < 20_000 {
                    let g = me.grade(lap), phase = t.truncatingRemainder(dividingBy: 90)
                    var w = x.watts * CourseGenerator.pctForGrade(g) / 0.75
                    if !x.hold { w = phase < 12 ? x.watts * 2.2 : (phase > 75 ? 0 : w) }
                    let draft = x.draft == 0.8 ? (phase < 45 ? 0.68 : 1) : x.draft
                    let drag = draft * (g < -3 && me.speed > 13.9 ? 0.88 : 1)
                    me.step(lap, power: w, mass: x.mass, dt: dt, drag: drag)
                    t += dt
                    recent.append(w)
                    if recent.count > 12 { recent.removeFirst() }
                    if t - sent >= x.every {
                        sent = t
                        heard += 1
                        let s = me.s
                        check.note(progress: me.progress(lap), speed: me.speed, power: recent.reduce(0, +) / Double(recent.count),
                                   mass: (x.mass / 2).rounded() * 2, mode: .scratch, at: t) { lap.grade(line: -1, s: max(s - $0, 0)) }
                        if check.flagged { flags += 1 }
                    }
                }
                XCTAssertEqual(flags, 0, "\(d.id), rider \(n)")
                // The whole lap was ridden, and checked all the way.
                XCTAssertGreaterThanOrEqual(me.distance, lap.length, "\(d.id), rider \(n)")
                XCTAssertGreaterThan(t, lap.quickestLap, "\(d.id), rider \(n)")
                XCTAssertGreaterThan(Double(heard) * (x.every + dt), t * 0.9, "\(d.id), rider \(n)")
                ridden += t
            }
        }
        print("[plausibility] \(Int(ridden / 3600)) hours ridden over \(MapLibrary.all.count - 1) maps")
    }

    func testARiderFasterThanTheirPowerIsFlaggedAndClearedWhenTheyArent() {
        var check = RiderCheck(), at = 0.0, t = 0.0, flaggedAt: Double?
        let honest = Physics.steadySpeed(power: 150, grade: 0, mass: 84)
        func ride(_ v: Double, _ seconds: Double) {
            let end = t + seconds
            while t < end {
                t += 0.5
                at += v * 0.5
                check.note(progress: at, speed: v, power: 150, mass: 84, mode: .scratch, at: t) { _ in 0 }
                if check.flagged, flaggedAt == nil { flaggedAt = t }
            }
        }
        ride(honest, 60)
        XCTAssertFalse(check.flagged)
        t = 0
        check = RiderCheck()
        ride(honest + 10, 30)
        XCTAssertLessThan(try XCTUnwrap(flaggedAt), 20, "10 m/s more than 150 W gives")
        ride(honest, 60)
        XCTAssertFalse(check.flagged, "riding as anyone could, they're back")
        // A position that jumps.
        for _ in 0..<4 {
            at += 900
            ride(honest, 0.5)
        }
        XCTAssertTrue(check.flagged)
    }

    /// Power-ups are for free rides: what one does there is no fault, and would be in a race.
    func testAFreeRideAllowsForPowerUps() {
        func flagged(_ mode: RideMode) -> Bool {
            var check = RiderCheck(), v = 8.0, at = 0.0
            for i in 1...240 {
                v = Physics.step(v: v, power: 220 * 1.12, grade: 0, mass: 84, dt: 0.5, drag: 0.36)
                at += v * 0.5
                check.note(progress: at, speed: v, power: 220, mass: 84, mode: mode, at: Double(i) * 0.5) { _ in 0 }
            }
            return check.flagged
        }
        XCTAssertFalse(flagged(.freeRide))
        XCTAssertTrue(flagged(.scratch))
    }

    // MARK: Laps

    func testALapNobodyCouldRideIsntOne() {
        XCTAssertFalse(MapLap.isRideable(100, on: "lakeside"), "the last kilometre, called a lap")
        XCTAssertTrue(MapLap.isRideable(600, on: "lakeside"))
        XCTAssertTrue(MapLap.isRideable(100, on: "a-map-we-havent-got"))
        let whole = (0...965).map { Double($0) * 1.1 }
        XCTAssertTrue(ScriptedTrace(times: whole).isRideable)
        XCTAssertFalse(ScriptedTrace(times: [Double](repeating: 0, count: 860) + (0...105).map(Double.init)).isRideable, "timed from part way round")
    }

    // MARK: The series table

    func testOnlyAStageOfTheSeriesCountsOnceEach() throws {
        let series = "2026-W45"
        // Tuesday 3 November 2026, 19:00 UTC: stage 2, a crit; Wednesday's points race is stage 3.
        let tuesday = EventCalendar.regular(slot: Int(1_793_732_400 / EventCalendar.slot))
        XCTAssertEqual(tuesday.series, series)
        XCTAssertEqual(tuesday.stage, 2)
        func result(_ race: UInt64, _ place: Int?) -> ResultMsg {
            ResultMsg(race: race, map: "london", mode: "Crit", name: "n", flag: "", category: "B", time: 1_900, laps: 2, place: place, points: 0,
                      avgPower: 0, best20: 0, best5: 0, series: series)
        }
        var table: [String: ResultMsg] = [:]
        func take(_ race: UInt64, _ place: Int?, limit: Int = 100) -> Bool { SeriesTable.take(result(race, place), key: "k", series: series, into: &table, limit: limit) }
        XCTAssertFalse(take(12_345, 1), "a race that never was")
        XCTAssertFalse(take(EventCalendar.regular(slot: Int(1_793_732_400 / EventCalendar.slot) + 1).race64, 1), "a race that isn't a stage")
        let b = tuesday.race(for: .b).race64, a = tuesday.race(for: .a).race64
        XCTAssertTrue(take(b, 3))
        XCTAssertFalse(take(b, 3), "nothing new")
        XCTAssertTrue(take(b, 2), "a newer result of the same race takes its place")
        XCTAssertFalse(take(a, 4), "another category's race of the same stage, no better")
        XCTAssertTrue(take(a, 1))
        XCTAssertEqual(table.count, 1, "one row a stage")
        XCTAssertEqual(SeriesTable.points(table)["k"], 25)
        // A heat of the next day's stage is that stage.
        let wednesday = EventCalendar.regular(slot: Int(1_793_818_800 / EventCalendar.slot)).race(for: .b)
        XCTAssertFalse(take(wednesday.heat(at: wednesday.start.addingTimeInterval(600)).race64, 2, limit: 1), "the table's full")
        XCTAssertTrue(take(wednesday.heat(at: wednesday.start.addingTimeInterval(600)).race64, 2))
        XCTAssertEqual(table.count, 2)
    }

    // MARK: Results

    /// First over the line in a points race isn't always the winner: a bot says so again once it's passed.
    func testABotsPlaceFollowsTheRaceAfterItFinishes() throws {
        var e = race(.points, "regents", laps: 1)
        e.isPrivate = false
        e.category = .c
        let slot = FieldFill.slots(e)[0], id = Identity.generate(bits: 1)
        let record = NetBot.fillRecord(slot, identity: id), start = e.start.timeIntervalSince1970
        let card = NetBot.card(record, identity: id, wkg: slot.wkg, operatorID: "T", network: BikarNetwork.test, fill: (e, slot))
        var cfg = PeerNode.Config()
        cfg.network = BikarNetwork.test
        cfg.useDHT = false
        cfg.useLAN = false
        cfg.autoTick = false
        cfg.powBits = 0
        let node = try PeerNode(identity: id, card: card, config: cfg, transport: MemorySwitch(latency: 0, jitter: 0).makeTransport())
        let bot = NetBot(record: record, identity: id, node: node, wkg: slot.wkg, homeMap: e.mapID, card: card,
                         now: Date(timeIntervalSince1970: start - 5), fill: (e, slot))
        func standing(_ place: Int, points: Int) -> [Standing] {
            [Standing(id: bot.keyHex, name: "b", flag: "", category: "C", isYou: false, isBot: true, position: place, points: points, progress: 0)]
        }
        var t = start - 5
        while bot.finishTime == nil, t < start + 2_000 {
            t += 0.25
            bot.step(dt: 0.25, netNow: t, field: [], standings: standing(1, points: 0))
        }
        XCTAssertNotNil(bot.finishTime)
        func ride(_ seconds: Double, _ s: [Standing]) {
            let end = t + seconds
            while t < end {
                t += 0.25
                bot.step(dt: 0.25, netNow: t, field: [], standings: s)
            }
        }
        ride(3, standing(1, points: 10))
        XCTAssertEqual(bot.place, 1)
        ride(12, standing(2, points: 10))
        XCTAssertEqual(bot.place, 2, "the rider behind had more points")
    }

    // MARK: Codes

    func testACodeNeverNamesAnotherMap() {
        let start = Date(timeIntervalSince1970: PrivateCode.epoch + 6_000_000)
        XCTAssertNil(PrivateCode.decode(PrivateCode.make(mode: .scratch, mapIndex: 129, laps: 2, start: start)), "a downloaded map's number doesn't fit")
        XCTAssertFalse(PrivateCode.carries(mapIndex: 129))
        XCTAssertFalse(PrivateCode.carries(mapIndex: 0))
        for d in MapLibrary.all { XCTAssertTrue(PrivateCode.carries(mapIndex: d.index), d.id) }
    }
}
