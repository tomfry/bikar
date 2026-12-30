import XCTest
@testable import BikarCore

/// A heat (2.7): a calendar race joined after its start by a rider nobody else was racing, run again for them from the
/// next minute with bots. It's its own race (its own id, places and checks), it earns no category points, and it can be
/// started until the calendar's next race.
final class HeatTests: XCTestCase {
    private func calendarRace(_ now: Date) throws -> EventSpec {
        try XCTUnwrap(EventCalendar.events(around: now, before: 1, after: 1).first { $0.mode.isRace && !$0.isPrivate && $0.start <= now })
    }

    func testAHeatIsItsOwnRaceWithoutPoints() throws {
        let base = Date(timeIntervalSince1970: 1_900_000_000)
        let e = try calendarRace(base.addingTimeInterval(1800)).race(for: .c)
        let joined = e.start.addingTimeInterval(300)
        XCTAssertFalse(e.isJoinable(at: joined), "five minutes in, it can't be joined as itself")
        XCTAssertTrue(e.allowsHeat(at: joined), "but it can as a heat")
        let start = EventSpec.heatStart(joining: joined)
        XCTAssertEqual(start.timeIntervalSince1970.truncatingRemainder(dividingBy: 60), 0, "on a whole minute")
        XCTAssertGreaterThanOrEqual(start.timeIntervalSince(joined), EventSpec.heatPen)
        let h = e.heat(at: start)
        XCTAssertTrue(h.isHeat)
        XCTAssertEqual(h.heatOf, e.start)
        XCTAssertEqual(h.start, start)
        XCTAssertNotEqual(h.race64, e.race64, "its own race")
        XCTAssertNotEqual(h.race64, e.heat(at: start.addingTimeInterval(60)).race64, "and each heat its own")
        XCTAssertNotEqual(FieldFill.slots(h).map(\.member.id), FieldFill.slots(e).map(\.member.id), "its own places")
        XCTAssertTrue(FieldFill.fills(h), "filled like any race")
        XCTAssertEqual(FieldFill.size(h), FieldFill.serverField)
        XCTAssertTrue(e.scoresCategoryPoints)
        XCTAssertFalse(h.scoresCategoryPoints, "no category points")
        XCTAssertFalse(h.allowsHeat(at: joined), "no heat of a heat")
        XCTAssertTrue(h.title.contains("Your heat"))
    }

    func testHeatsLastUntilTheNextRaceAndServersFindThem() throws {
        let base = Date(timeIntervalSince1970: 1_900_000_000)
        let e = try calendarRace(base.addingTimeInterval(1800))
        let next = EventCalendar.nextRaceStart(after: e.start)
        XCTAssertGreaterThan(next, e.start)
        XCTAssertFalse(e.allowsHeat(at: e.start.addingTimeInterval(10)), "in its first 20 s, it's joined as itself")
        XCTAssertTrue(e.allowsHeat(at: next.addingTimeInterval(-5)))
        XCTAssertFalse(e.allowsHeat(at: next.addingTimeInterval(1)), "not once the next race has started")
        XCTAssertFalse(EventSpec(mode: e.mode, mapID: e.mapID, laps: e.laps, start: e.start).with { $0.isPrivate = true }.allowsHeat(at: e.start.addingTimeInterval(300)),
                       "never a private race")
        // A rider joining now: the heat they start is among those a server looks for.
        let joined = e.start.addingTimeInterval(600)
        let mine = e.race(for: .b).heat(at: EventSpec.heatStart(joining: joined))
        let found = EventCalendar.heats(of: e, around: joined).flatMap(\.categoryRaces).map(\.race64)
        XCTAssertTrue(found.contains(mine.race64))
        XCTAssertTrue(EventCalendar.heats(of: e, around: next.addingTimeInterval(1)).isEmpty)
    }
}

private extension EventSpec {
    func with(_ change: (inout EventSpec) -> Void) -> EventSpec {
        var e = self
        change(&e)
        return e
    }
}
