import Foundation
import XCTest
@testable import BikarCore

/// The rider's own completions on the device: what a ride adds, what it writes, and merging two devices' copies.
final class CourseLogTests: XCTestCase {
    private typealias F = LedgerFixtures

    private func ride(laps: Int = 2, metres: Double = 12_100.4, at t: Double = F.noon, course: String = "city",
                      version: String = F.version) -> CourseRide {
        CourseRide(map: "london", course: course, version: version, laps: laps, metres: metres,
                   proof: RideProof(distance: metres, duration: 1_500, laps: laps, samples: F.samples, at: t), date: Date(timeIntervalSince1970: t))
    }

    func testARideWithAWholeLapCountsAndWritesARecord() throws {
        var log = CourseLog()
        let (entry, msg) = try XCTUnwrap(log.apply(ride: ride()))
        XCTAssertEqual(entry.rides, 1)
        XCTAssertEqual(entry.laps, 2)
        XCTAssertEqual(entry.metres, 12_100)
        XCTAssertEqual(entry.days, [F.day])
        XCTAssertEqual(msg, entry.message)
        XCTAssertEqual(msg.key, "london:city:\(F.version)")
        XCTAssert(msg.isPlausible)
        // The node signing it adds its key's proof of work (`PeerNode.record`): then it's a record servers keep.
        let who = F.id()
        XCTAssertNil(msg.pow)
        XCTAssertNotNil(LedgerRules.subject(topic: 9, body: JSONWire.encode(F.withPow(msg, who)), writer: who.publicKey, ratingWorkBits: 8),
                        "a record servers keep")
        XCTAssertLessThan(JSONWire.encode(msg).count, 500)
    }

    func testALogCanBeMadeFromEntriesAndTrimmedToTheNewest() throws {
        var log = CourseLog()
        for (i, c) in ["city", "clapham", "regents"].enumerated() { log.apply(ride: ride(at: F.noon + Double(i) * 3_600, course: c)) }
        let copy = CourseLog(entries: Array(log.entries.values))
        XCTAssertEqual(copy, log)
        XCTAssertEqual(copy.hashValue, log.hashValue)
        let two = log.keeping(2)
        XCTAssertEqual(Set(two.entries.values.map(\.course)), ["clapham", "regents"], "the two ridden most recently")
        XCTAssertEqual(log.keeping(5), log)
        XCTAssertNotEqual(Set([log, two]).count, 1)
    }

    func testARideWithoutAWholeLapCountsForNothing() {
        var log = CourseLog()
        XCTAssertNil(log.apply(ride: ride(laps: 0)))
        XCTAssertNil(log.apply(ride: ride(metres: .nan)))
        XCTAssertNil(log.apply(ride: ride(course: "Not A Course")))
        XCTAssertNil(log.apply(ride: ride(version: "short")))
        XCTAssert(log.entries.isEmpty)
    }

    func testRidesAddUpAndKeepTheLatestFourteenDays() throws {
        var log = CourseLog()
        log.apply(ride: ride())
        let (e, _) = try XCTUnwrap(log.apply(ride: ride(laps: 1, metres: 6_000, at: F.noon + 3_600)))
        XCTAssertEqual(e.rides, 2)
        XCTAssertEqual(e.laps, 3)
        XCTAssertEqual(e.days, [F.day], "the same day once")
        for d in 1...20 { log.apply(ride: ride(laps: 1, metres: 6_000, at: F.noon + Double(d) * 86_400)) }
        let last = try XCTUnwrap(log.entry(map: "london", course: "city", version: F.version))
        XCTAssertEqual(last.rides, 22)
        XCTAssertEqual(last.days, Array(((F.day + 7)...(F.day + 20)).reversed()))
        XCTAssertEqual(last.proof.at, F.noon + 20 * 86_400, "the latest ride's proof")
        XCTAssert(last.message.isPlausible)
    }

    func testANewVersionOfACourseStartsCountingAgainButTheCourseKeepsItsTotals() throws {
        var log = CourseLog()
        log.apply(ride: ride())
        log.apply(ride: ride(version: "fedcba9876543210"))
        XCTAssertEqual(log.entries.count, 2)
        XCTAssertEqual(log.entry(map: "london", course: "city", version: "fedcba9876543210")?.rides, 1)
        let t = log.totals(map: "london", course: "city")
        XCTAssertEqual(t.rides, 2)
        XCTAssertEqual(t.laps, 4)
        XCTAssertEqual(log.messages.count, 2)
    }

    func testMergingTakesTheLargerTotalsAndBothDevicesDays() throws {
        var a = CourseLog(), b = CourseLog()
        a.apply(ride: ride())
        a.apply(ride: ride(at: F.noon + 86_400))
        b.apply(ride: ride(laps: 5, metres: 30_000, at: F.noon + 2 * 86_400))
        let ab = a.merged(b), ba = b.merged(a)
        XCTAssertEqual(ab, ba, "the same in either order")
        XCTAssertEqual(ab.merged(b), ab, "merging again changes nothing")
        XCTAssertEqual(ab.merged(ab), ab)
        let e = try XCTUnwrap(ab.entry(map: "london", course: "city", version: F.version))
        XCTAssertEqual(e.days, [F.day + 2, F.day + 1, F.day])
        XCTAssertEqual(e.rides, 3, "three days are three rides, whatever each device counted")
        XCTAssertEqual(e.laps, 5)
        XCTAssertEqual(e.metres, 30_000)
        XCTAssertEqual(e.proof.at, F.noon + 2 * 86_400)
        XCTAssert(e.message.isPlausible)
    }

    func testItSavesAndReadsBack() throws {
        var log = CourseLog()
        log.apply(ride: ride())
        let back = try JSONDecoder().decode(CourseLog.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(back, log)
    }

    func testABuiltInRouteIsNamedByItsPack() throws {
        let city = try XCTUnwrap(MapLibrary.find("city"))
        XCTAssertEqual(RiddenMsg.names(of: city).map, "london")
        XCTAssertEqual(RiddenMsg.names(of: city).course, "city")
        let lakeside = try XCTUnwrap(MapLibrary.find("lakeside"))
        let r = CourseRide(design: lakeside, laps: 1, metres: 9_000, proof: F.proof(laps: 1), date: Date(timeIntervalSince1970: F.noon))
        XCTAssertEqual(r.map, "velora")
        XCTAssertEqual(r.version, MapLap.of(lakeside).physicsHash)
        XCTAssert(RiddenMsg.isVersion(r.version))
    }
}
