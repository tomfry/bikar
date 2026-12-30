import XCTest
@testable import BikarCore

/// Reports hide a name only when riders at enough different places have reported it, each linked to us for a
/// while and riding: one person with many identities (or a bot fleet on one machine) counts once.
final class ReportTests: XCTestCase {
    private func rider(_ n: Int, ip: String, linkedMinutes: Double = 10, riding: Bool = true, relay: Data? = nil) -> PeerSnapshot {
        PeerSnapshot(key: Data(repeating: UInt8(n), count: 32), card: nil,
                     state: riding ? RiderState(Data(count: RiderState.size)) : nil,
                     stateAge: 0, connected: true, linkedFor: linkedMinutes * 60, viaRelay: relay != nil, relay: relay, onLAN: false,
                     endpoint: Endpoint(ip), rtt: nil, clockOffset: nil, lastHeardAge: 0, source: "dht")
    }

    func testReportsCountOncePerPlace() {
        var book = ModerationBook()
        let target = "aa"
        // Five identities on one machine.
        for n in 1...5 { book.noteReport(target: target, reporter: "r\(n)", origin: ReportOrigin.of(rider(n, ip: "81.2.3.4:\(6000 + n)"))) }
        XCTAssertEqual(book.reportCount(key: target), 1)
        XCTAssertFalse(book.hidesName(key: target, name: "Fine Name"))
        // Four more places: five in all.
        for n in 6...9 { book.noteReport(target: target, reporter: "r\(n)", origin: ReportOrigin.of(rider(n, ip: "81.2.3.\(n):6881"))) }
        XCTAssert(book.hidesName(key: target, name: "Fine Name"))
    }

    func testOneRiderCantFillTheBook() {
        var book = ModerationBook()
        for n in 0..<500 { book.noteReport(target: "t\(n)", reporter: "r", origin: "81.2.3.4") }
        XCTAssertEqual(book.reports.count, ModerationBook.reportsEach)
        // It can still say so again from elsewhere, and others are heard.
        book.noteReport(target: "t0", reporter: "r", origin: "81.2.3.5")
        book.noteReport(target: "t400", reporter: "other", origin: "81.2.3.6")
        XCTAssertEqual(book.reports["t0"]?["r"], "81.2.3.5")
        XCTAssertEqual(book.reportCount(key: "t400"), 1)
    }

    func testOnlyRidersLinkedForAWhileCount() {
        XCTAssertNil(ReportOrigin.of(rider(1, ip: "81.2.3.4:6881", linkedMinutes: 1)), "just arrived")
        XCTAssertNil(ReportOrigin.of(rider(1, ip: "81.2.3.4:6881", riding: false)), "not riding")
        XCTAssertNotNil(ReportOrigin.of(rider(1, ip: "81.2.3.4:6881")))
        // IPv6: one /64 is one place.
        XCTAssertEqual(ReportOrigin.of(rider(1, ip: "[2001:db8:1:2::5]:6881")), ReportOrigin.of(rider(2, ip: "[2001:db8:1:2::9]:7000")))
        // Through a relay: one place per relay.
        let relay = Data(repeating: 7, count: 32)
        XCTAssertEqual(ReportOrigin.of(rider(1, ip: "81.2.3.4:1", relay: relay)), ReportOrigin.of(rider(2, ip: "9.9.9.9:1", relay: relay)))
    }

    func testABookSavedByTheOldVersionKeepsWhatYouHid() throws {
        let old = Data(#"{"hiddenByMe":["bb"],"reports":{"aa":["r1","r2"]}}"#.utf8)
        let book = try JSONDecoder().decode(ModerationBook.self, from: old)
        XCTAssertEqual(book.hiddenByMe, ["bb"])
        XCTAssertEqual(book.reportCount(key: "aa"), 0, "old reports didn't say where they came from")
        let again = try JSONDecoder().decode(ModerationBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(again.hiddenByMe, ["bb"])
    }
}

/// Junk where a rider's position should be: refused, or within what a real ride could reach.
final class RiderStateFuzzTests: XCTestCase {
    func testJunkPositionsAreRefusedOrPlausible() {
        var rng = SplitMix64(seed: 3)
        for i in 0..<200_000 {
            var d = Data(count: RiderState.size + Int(rng.next() % 4))
            for j in d.indices { d[j] = UInt8(truncatingIfNeeded: rng.next()) }
            if i % 3 == 0 { d.replaceSubrange(25..<29, with: [0x7F, 0x7F, 0xFF, 0xFF]) }
            guard let s = RiderState(d) else { continue }
            XCTAssert(abs(s.progress) < 1e8 && abs(s.s) < 1e8 && s.speed < 200 && abs(s.raceTime) < 1e7)
            _ = (Int(s.progress), Int(s.s), Int(s.speed * 3.6), Int(s.raceTime))
        }
    }
}

/// Messages from other riders with absurd numbers are refused before anything uses them.
final class PlausibleTests: XCTestCase {
    func testAbsurdNumbersAreRefused() {
        let lap = LapMsg(map: "london", lapTime: 312, at: 1.8e9, name: "A", flag: "GB", category: "B", avgPower: 250)
        XCTAssert(lap.isPlausible)
        var bad = lap
        bad.lapTime = 1e300
        XCTAssertFalse(bad.isPlausible)
        bad = lap
        bad.lapTime = .nan
        XCTAssertFalse(bad.isPlausible)
        bad = lap
        bad.avgPower = .max
        XCTAssertFalse(bad.isPlausible)
        XCTAssertEqual(Format.clock(1e300), "0:00")
        XCTAssertEqual(Format.clock(.nan), "0:00")
        XCTAssertEqual(Format.clock(75), "1:15")
    }
}
