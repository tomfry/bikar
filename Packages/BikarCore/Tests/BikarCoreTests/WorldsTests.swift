import Foundation
import XCTest
@testable import BikarCore

/// The World Championships (`Worlds`): when they are (every phone agrees, and the status file can't fake or move them),
/// who takes the neon jersey and for how long, the cuffs kept for life, and which riders' titles a phone draws.
final class WorldsTests: XCTestCase {
    private func utc(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    // MARK: When

    func testTheWorldsIsTheLastSaturdayOfEveryMonthAt1800UTC() {
        XCTAssertEqual(Worlds.start(month: "2026-11"), utc("2026-11-28T18:00:00Z"))
        XCTAssertEqual(Worlds.start(month: "2026-12"), utc("2026-12-26T18:00:00Z"))
        XCTAssertEqual(Worlds.start(month: "2027-01"), utc("2027-01-30T18:00:00Z"))
        XCTAssertEqual(Worlds.start(month: "2027-02"), utc("2027-02-27T18:00:00Z"))
        XCTAssertEqual(Worlds.start(month: "2028-02"), utc("2028-02-26T18:00:00Z"), "a leap year's February")
        XCTAssertEqual(Worlds.start(month: "2027-07"), utc("2027-07-31T18:00:00Z"), "a month ending on a Saturday")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        for y in 2026...2030 {
            for m in 1...12 {
                let s = Worlds.start(year: y, month: m)
                XCTAssertEqual(cal.component(.weekday, from: s), 7, "a Saturday")
                XCTAssertEqual(cal.component(.month, from: s), m)
                XCTAssertNotEqual(cal.component(.month, from: s.addingTimeInterval(7 * 86_400)), m, "the last one")
                XCTAssertEqual(cal.component(.hour, from: s), 18)
                XCTAssertTrue(Worlds.isSlot(s))
                XCTAssertFalse(Worlds.isSlot(s.addingTimeInterval(EventCalendar.slot)))
                XCTAssertFalse(EventCalendar.isSeriesSlot(s), "never the series' slot")
            }
        }
        XCTAssertEqual(Worlds.next(after: utc("2026-11-13T12:00:00Z")), utc("2026-11-28T18:00:00Z"))
        XCTAssertEqual(Worlds.next(after: utc("2026-11-28T18:00:00Z")), utc("2026-12-26T18:00:00Z"))
        XCTAssertEqual(Worlds.latest(atOrBefore: utc("2026-12-01T00:00:00Z")), "2026-11")
        XCTAssertEqual(Worlds.latest(atOrBefore: utc("2026-11-28T17:59:59Z")), "2026-10")
        XCTAssertEqual(Worlds.after("2026-12"), "2027-01")
        XCTAssertEqual(Worlds.before("2027-01"), "2026-12")
    }

    /// The race is a function of the clock, the same on every phone whatever its time zone and calendar.
    func testEveryPhoneAgreesOnTheWorlds() throws {
        let start = utc("2026-11-28T18:00:00Z")
        let k = Int(start.timeIntervalSince1970 / EventCalendar.slot)
        let here = EventCalendar.event(slot: k)
        let saved = NSTimeZone.default
        defer { NSTimeZone.default = saved }
        for zone in ["Pacific/Kiritimati", "America/Los_Angeles", "Asia/Kolkata", "Europe/London"] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            let there = EventCalendar.event(slot: k)
            XCTAssertEqual(there.raceID, here.raceID, zone)
            for c in RiderCategory.allCases { XCTAssertEqual(there.race(for: c).race64, here.race(for: c).race64, zone) }
            XCTAssertEqual(Worlds.start(month: "2026-11"), start, zone)
        }
    }

    func testTheCalendarHoldsTheWorldsAndNothingCanTakeItsSlot() throws {
        let start = utc("2026-11-28T18:00:00Z")
        let k = Int(start.timeIntervalSince1970 / EventCalendar.slot)
        let w = EventCalendar.event(slot: k)
        XCTAssertEqual(w.worlds, "2026-11")
        XCTAssertEqual(w.mode, .scratch)
        XCTAssertTrue(EventCalendar.homeMaps.contains(w.mapID))
        XCTAssertNil(w.special)
        XCTAssertEqual(w.title, "World Championships")
        XCTAssertGreaterThan(try XCTUnwrap(w.distanceKm), 25)
        // One race per category, each with its own ID, filled with bots as every calendar race is.
        XCTAssertTrue(w.splitsByCategory)
        XCTAssertEqual(Set(w.categoryRaces.map(\.race64)).count, 4)
        XCTAssertEqual(w.race(for: .b).title, "World Championships · Cat B")
        XCTAssertTrue(FieldFill.fills(w.race(for: .b)))
        XCTAssertTrue(w.race(for: .b).scoresCategoryPoints)
        XCTAssertEqual(Worlds.event(month: "2026-11")?.raceID, w.raceID)
        XCTAssertEqual(WorldTitle(month: "2026-11", category: .b).race?.race64, w.race(for: .b).race64)
        // Its ID says it's the Worlds: the same race without that is another race.
        var plain = w
        plain.worlds = nil
        XCTAssertNotEqual(plain.raceID, w.raceID)
        XCTAssertNil(EventCalendar.regular(slot: k - 1).worlds)
        XCTAssertNil(EventCalendar.regular(slot: k + 1).worlds)
        // Next month's is on the other home map.
        XCTAssertNotEqual(Worlds.event(month: "2026-12")?.mapID, w.mapID)
        // A month of the calendar has exactly one.
        let month = (Int(utc("2026-11-01T00:00:00Z").timeIntervalSince1970 / EventCalendar.slot)..<Int(utc("2026-12-01T00:00:00Z").timeIntervalSince1970 / EventCalendar.slot))
        XCTAssertEqual(month.filter { EventCalendar.regular(slot: $0).worlds != nil }, [k])

        // The status file can't put a special there, nor make a Worlds, nor take its slot.
        let raw = SpecialEvent.Raw(id: "fake-worlds", title: "World Championships", about: "", start: "2026-11-28T18:00:00Z",
                                   ride: "scratch", map: w.mapID, laps: w.laps)
        guard case .failure(let why) = SpecialEvent.make(raw) else { return XCTFail("a special in the Worlds' slot") }
        XCTAssertTrue(why.message.contains("World Championships"), why.message)
        let saved = EventCalendar.specials
        defer { EventCalendar.specials = saved }
        // Even one that got onto the calendar some other way is passed over in that slot.
        let forced = SpecialEvent(id: "fake-worlds", title: "Worlds", about: "", start: start, mode: .scratch, mapID: w.mapID, laps: w.laps,
                                  km: nil, minutes: 0, workout: nil, link: nil)
        let elsewhere = SpecialEvent(id: "gp", title: "Grand prix", about: "", start: start.addingTimeInterval(3600), mode: .scratch,
                                     mapID: w.mapID, laps: w.laps, km: nil, minutes: 0, workout: nil, link: nil)
        EventCalendar.specials = [forced, elsewhere]
        XCTAssertEqual(EventCalendar.event(slot: k).raceID, w.raceID)
        XCTAssertNil(EventCalendar.special(at: start))
        XCTAssertEqual(EventCalendar.upcomingSpecials(after: start.addingTimeInterval(-86_400)).map { $0.special?.id }, ["gp"])
        XCTAssertNil(EventCalendar.event(slot: k + 2).worlds, "a special elsewhere is a special")
        XCTAssertNotEqual(elsewhere.event.raceID, w.raceID)
    }

    // MARK: The title

    private func entrant(_ id: String, finish: Double?, bot: Bool = false, category: String = "B", race: UInt64) -> Entrant {
        Entrant(id: id, name: id, flag: "", category: category, isYou: id == "me", isBot: bot, progress: finish == nil ? 30_000 : 36_000,
                crossings: finish.map { [CrossingMsg(race: race, kind: .finish, index: 0, lap: 5, time: $0)] } ?? [])
    }

    func testTheNeonJerseyGoesToTheCategorysFirstPersonOverTheLine() throws {
        let race = try XCTUnwrap(Worlds.event(month: "2026-11")).race(for: .b)
        let r = race.race64
        var standings = RaceScoring.standings(race, [
            entrant("racing-down", finish: 3_400, category: "A", race: r),   // an A rider in the B race: left out
            entrant("bot", finish: 3_500, bot: true, race: r),
            entrant("pat", finish: 3_510, race: r),
            entrant("me", finish: 3_520, race: r),
            entrant("sam", finish: nil, race: r),
            entrant("c-racing-up", finish: 3_600, category: "C", race: r),
        ], now: 4_000)
        XCTAssertFalse(standings.contains { $0.id == "racing-down" })
        XCTAssertEqual(standings.first?.id, "bot", "bots race the Worlds and are placed like anyone")
        XCTAssertEqual(Worlds.champion(standings)?.id, "pat", "but a bot can't hold a title: the first person over the line")
        // A rider racing up into the category can win it.
        standings = RaceScoring.standings(race, [entrant("c-racing-up", finish: 3_400, category: "C", race: r), entrant("me", finish: 3_520, race: r)], now: 4_000)
        XCTAssertEqual(Worlds.champion(standings)?.id, "c-racing-up")
        // Nobody finished: no champion.
        standings = RaceScoring.standings(race, [entrant("sam", finish: nil, race: r), entrant("bot", finish: 3_500, bot: true, race: r)], now: 4_000)
        XCTAssertNil(Worlds.champion(standings))
    }

    /// Only riders seen in the race count (`RaceEntrants`): a result from a rider who wasn't is held back, so it can't
    /// put them on top of the standings the title comes from.
    func testAResultFromARiderNotSeenInTheRaceWaits() throws {
        let race = try XCTUnwrap(Worlds.event(month: "2026-11")).race(for: .b).race64
        var entrants = RaceEntrants()
        let stranger = Data(repeating: 7, count: 32)
        let claim = ResultMsg(race: race, map: "x", mode: "Scratch race", name: "Ghost", flag: "", category: "B", time: 1, laps: 5,
                              place: 1, points: 0, avgPower: 400, best20: 400, best5: 500)
        XCTAssertFalse(entrants.admit(.result(from: stranger, msg: claim), race: race))
        XCTAssertFalse(entrants.contains(stranger))
    }

    func testTheNeonJerseyRunsToTheNextWorldsAndTheCuffsForLife() throws {
        let t = try XCTUnwrap(WorldTitle(code: "2026-11-B"))
        XCTAssertEqual(t.month, "2026-11")
        XCTAssertEqual(t.category, .b)
        XCTAssertEqual(t.code, "2026-11-B")
        XCTAssertNil(WorldTitle(code: "2026-13-B"))
        XCTAssertNil(WorldTitle(code: "2026-11-E"))
        XCTAssertNil(WorldTitle(code: "nonsense"))
        XCTAssertEqual(t.until, utc("2026-12-26T18:00:00Z"))
        XCTAssertFalse(t.isWorn(at: utc("2026-11-28T17:59:00Z")))
        XCTAssertTrue(t.isWorn(at: utc("2026-11-28T19:30:00Z")))
        XCTAssertTrue(t.isWorn(at: utc("2026-12-26T17:59:59Z")))
        XCTAssertFalse(t.isWorn(at: utc("2026-12-26T18:00:00Z")), "the next Worlds takes it")
        // Your own: the neon jersey while it's current, the cuffs from then on, for life.
        let during = WornTitles.mine(["2026-11-B"], now: utc("2026-12-01T00:00:00Z"))
        XCTAssertEqual(during.neon, t)
        XCTAssertTrue(during.cuffs)
        let after = WornTitles.mine(["2026-11-B"], now: utc("2026-12-27T00:00:00Z"))
        XCTAssertNil(after.neon)
        XCTAssertTrue(after.cuffs)
        XCTAssertTrue(WornTitles.mine(["2026-11-B"], now: utc("2036-01-01T00:00:00Z")).cuffs, "for life")
        XCTAssertEqual(WornTitles.mine([], now: Date()), .none)
        // Won again the next month: the newer title's neon jersey.
        let twice = WornTitles.mine(["2026-11-B", "2026-12-A"], now: utc("2027-01-01T00:00:00Z"))
        XCTAssertEqual(twice.neon?.code, "2026-12-A")
    }

    func testAPhoneDrawsAnotherRidersTitleOnlyIfItSawThemWin() {
        let winner = String(repeating: "ab", count: 32), other = String(repeating: "cd", count: 32)
        var w = WorldsWitness()
        w.note(WorldTitle(code: "2026-11-B")!, winner: winner.uppercased())
        let now = utc("2026-12-01T00:00:00Z")
        let seen = WornTitles.verified(claims: ["2026-11-B"], key: winner, witness: w, now: now)
        XCTAssertEqual(seen.neon?.code, "2026-11-B")
        XCTAssertTrue(seen.cuffs)
        // Someone else claiming the same title, a title this phone didn't see decided, another category: nothing.
        XCTAssertEqual(WornTitles.verified(claims: ["2026-11-B"], key: other, witness: w, now: now), .none)
        XCTAssertEqual(WornTitles.verified(claims: ["2026-10-B"], key: winner, witness: w, now: now), .none)
        XCTAssertEqual(WornTitles.verified(claims: ["2026-11-A"], key: winner, witness: w, now: now), .none)
        XCTAssertEqual(WornTitles.verified(claims: nil, key: winner, witness: w, now: now), .none)
        XCTAssertEqual(WornTitles.verified(claims: ["junk", "2026-11-B"], key: winner, witness: w, now: now).neon?.code, "2026-11-B")
        // Past its month: the cuffs only.
        let later = WornTitles.verified(claims: ["2026-11-B"], key: winner, witness: w, now: utc("2027-06-01T00:00:00Z"))
        XCTAssertNil(later.neon)
        XCTAssertTrue(later.cuffs)
        // Only the first eight claims are read.
        let padded = (0..<8).map { "2025-0\($0 + 1)-A" } + ["2026-11-B"]
        XCTAssertEqual(WornTitles.verified(claims: padded, key: winner, witness: w, now: now), .none)
        // What a card claims: newest first, eight at most.
        XCTAssertEqual(WorldTitle.claims(["2026-10-C", "2026-11-B", "bad"]), ["2026-11-B", "2026-10-C"])
        XCTAssertEqual(WorldTitle.claims((1...12).map { String(format: "2026-%02d-A", $0) })?.count, 8)
        XCTAssertEqual(WorldTitle.claims([String]())?.count, nil)
        // The witness keeps the newest 96, and round-trips.
        var many = WorldsWitness()
        for y in 2030...2033 { for m in 1...12 { for c in ["A", "B", "C"] { many.note(WorldTitle(code: String(format: "%04d-%02d-%@", y, m, c))!, winner: winner) } } }
        XCTAssertEqual(many.winners.count, WorldsWitness.limit)
        XCTAssertNil(many.winner(of: WorldTitle(code: "2030-01-A")!))
        XCTAssertNotNil(many.winner(of: WorldTitle(code: "2033-12-C")!))
        XCTAssertEqual(try JSONDecoder().decode(WorldsWitness.self, from: JSONEncoder().encode(w)), w)
    }

    // MARK: A series won

    func testASeriesIsWonOutrightOnceItsWeekIsOver() {
        func result(_ place: Int?, bot: Bool = false) -> ResultMsg {
            ResultMsg(race: 1, map: "x", mode: "Scratch race", name: "n", flag: "", category: "B", time: place == nil ? nil : 100, laps: 1,
                      place: place, points: 0, avgPower: 0, best20: 0, best5: 0, series: "2026-W45", bot: bot)
        }
        let results = ["me|1": result(1), "me|2": result(3), "you|1": result(2), "you|2": result(1), "bot|1": result(1, bot: true),
                       "bot|2": result(1, bot: true), "dnf|1": result(nil)]
        let table = SeriesTable.points(results)
        XCTAssertEqual(table["me"], 25 + 23)
        XCTAssertEqual(table["you"], 24 + 25)
        XCTAssertNil(table["bot"], "bots can't win a series")
        let over = utc("2026-11-10T12:00:00Z"), during = utc("2026-11-08T12:00:00Z")
        XCTAssertEqual(SeriesTable.won(by: "you", in: ["2026-W45": results], now: over), ["2026-W45"])
        XCTAssertEqual(SeriesTable.won(by: "me", in: ["2026-W45": results], now: over), [])
        XCTAssertEqual(SeriesTable.won(by: "you", in: ["2026-W45": results], now: during), [], "not until its week is over")
        XCTAssertEqual(SeriesTable.won(by: "you", in: ["2026-W45": ["you|1": result(1), "me|1": result(1)]], now: over), [], "a tie isn't a win")
    }
}
