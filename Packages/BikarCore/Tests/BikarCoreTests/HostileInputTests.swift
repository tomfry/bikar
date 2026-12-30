import Foundation
import XCTest
@testable import BikarCore

/// Input made to hurt, or just broken: it's refused or left out, quickly, and never stops the app.
final class HostileInputTests: XCTestCase {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    // MARK: Figures from other riders

    func testAbsurdFiguresAreWrittenNotTrappedOn() {
        for x in [Double.nan, .infinity, -.infinity, 1e300, -1e300, 9.3e18] {
            for units in [Units.metric, .imperial] {
                XCTAssertFalse(Format.shortDistance(x, units).isEmpty)
                XCTAssertFalse(Format.elevation(x, units).isEmpty)
                XCTAssertFalse(Format.spokenDistance(x, units).isEmpty)
                XCTAssertFalse(Format.distance(x, units).isEmpty)
            }
            XCTAssertFalse(Format.gap(x).isEmpty)
            XCTAssertFalse(Format.clock(x).isEmpty)
            XCTAssertFalse(Format.spokenSeconds(x).isEmpty)
        }
        XCTAssertEqual(Format.shortDistance(347, .metric), "350 m")
        XCTAssertEqual(Format.elevation(-12.4, .metric), "-12 m")
        XCTAssertEqual(Format.gap(-75), "−1:15")
    }

    // MARK: Maps

    /// A straight of 100 km across the map: filed along itself, not over its whole box (6 million squares).
    func testALongStraightIsFiledAlongItself() throws {
        let a = SIMD2(-35_000.0, -35_000.0), b = SIMD2(35_000.0, 36_000.0)
        let roads = MapOnRoad.Roads([[a, b]])
        XCTAssertLessThan(roads.squares, 10_000)
        let d = b - a, across = SIMD2(-d.y, d.x) / (d.x * d.x + d.y * d.y).squareRoot()
        for i in 0...200 {
            let on = a + d * (Double(i) / 200)
            XCTAssertEqual(try XCTUnwrap(roads.distance(on + across * 4, within: 5.5)), 4, accuracy: 1e-6)
            XCTAssertEqual(try XCTUnwrap(roads.distance(on - across * 30, within: 40)), 30, accuracy: 1e-6)
            XCTAssertNil(roads.distance(on + across * 6, within: 5.5))
        }
    }

    func testAnOverdueCheckStopsLookingAtTheRoad() throws {
        let props = try MapProps.read(Data(("{\"props\": [" + Array(repeating: "{\"model\": \"base:tractor\", \"at\": [0, 0]}", count: 2_000).joined(separator: ",") + "]}").utf8))
        let roads = MapOnRoad.Roads([[SIMD2(0, -200), SIMD2(0, 200)]])
        XCTAssertEqual(MapOnRoad.issues(props, scenes: [:], shapes: [:], roads: roads).count, 2_000)
        XCTAssertLessThan(MapOnRoad.issues(props, scenes: [:], shapes: [:], roads: roads, stop: .within(.zero)).count, 300)
    }

    func testALifeBooksHeightsAreWithinReason() throws {
        func mover(_ height: String) -> Data {
            Data(("{\"movers\": [{\"model\": \"base:balloon-1\", \"height\": \(height), \"circuit\": {\"centre\": [0, 0], \"radii\": [50, 50], \"period\": 60}}]}").utf8)
        }
        for good in ["{\"surface\": 26}", "{\"water\": 0}", "{\"clear\": 40, \"least\": 100}", "210"] { XCTAssertNoThrow(try LifeBook.read(mover(good)), good) }
        for bad in ["{\"surface\": 1e30}", "{\"water\": -1e30}", "{\"clear\": 40, \"least\": 1e30}", "1e30"] { XCTAssertThrowsError(try LifeBook.read(mover(bad)), bad) }
    }

    // MARK: The network

    /// Eleven false claims of a billion metres each: the map's tally can still be read, so it can still be signed.
    func testFalseClaimsNeverMakeATallyUnreadable() throws {
        typealias F = LedgerFixtures
        let raws = (0..<11).map { _ in F.signed(.ridden, F.ridden(rides: 1, laps: 1, metres: 1_000_000_000), by: F.id()) }
        let r = LedgerTally.tally(raws, witness: F.witness(full: []), day: F.day, checkSignatures: true, ratingWorkBits: 8)
        XCTAssertEqual(r.counted.count, 11, "every claim is one a server keeps")
        XCTAssertFalse(r.tallies.isEmpty)
        for t in r.tallies { XCTAssertEqual(TallyMsg(t.encoded()), t, "\(t.subject)") }
        for case .map(let m) in r.tallies { XCTAssertEqual(m.metres, LedgerRules.mostCounted) }
    }

    func testOneReporterCantFillTheReportBook() {
        var book = ModerationBook()
        for i in 0..<1_000 { book.noteReport(target: "t\(i)", reporter: "r", origin: "here") }
        XCTAssertEqual(book.reports.count, ModerationBook.reportsEach)
        book.noteReport(target: "t999", reporter: "other", origin: "there")
        XCTAssertEqual(book.reportCount(key: "t999"), 1, "anyone else's report still counts")
        book.noteReport(target: "t999", reporter: "r", origin: "here")
        XCTAssertEqual(book.reportCount(key: "t999"), 1, "and theirs is full, whoever else reported the rider")
    }

    // MARK: Broken files

    /// Workouts, maps and pictures' headers with bytes changed, cut or doubled: read or refused, never a trap.
    func testBrokenFilesAreReadOrRefused() {
        var random = Seeded(state: 3)
        let zwo = "<workout_file><name>Hills</name><workout><Warmup Duration=\"600\" PowerLow=\"0.5\" PowerHigh=\"0.75\"/><IntervalsT Repeat=\"5\" OnDuration=\"60\" OffDuration=\"60\" OnPower=\"1.2\" OffPower=\"0.5\"/><SteadyState Duration=\"300\" Power=\"0.9\"/></workout></workout_file>"
        let erg = "[COURSE HEADER]\nFTP = 250\nMINUTES WATTS\n[END COURSE HEADER]\n[COURSE DATA]\n0 100\n10 200\n10 150\n20 150\n[END COURSE DATA]\n"
        let life = "{\"flocks\": [{\"flock\": \"gulls\", \"at\": [200, 4455], \"height\": {\"surface\": 26}, \"radius\": 30}]}"
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 16, 0, 0, 0, 16, 8, 6, 0, 0, 0, 0, 0, 0, 0])
        let seeds: [(String, Data)] = [("a.zwo", Data(zwo.utf8)), ("a.erg", Data(erg.utf8)), ("a.mrc", Data(erg.utf8)), ("a.fit", Data([14, 16, 0, 0, 9, 0, 0, 0, 46, 70, 73, 84, 0, 0, 0x40, 0, 0, 0, 0, 1, 0, 1, 0])),
                                       ("a.json", Data(life.utf8)), ("a.png", png)]
        for (name, seed) in seeds {
            for _ in 0..<500 {
                var d = [UInt8](seed)
                for _ in 0..<Int.random(in: 1...6, using: &random) where !d.isEmpty {
                    let i = Int.random(in: 0..<d.count, using: &random)
                    switch Int.random(in: 0..<4, using: &random) {
                    case 0: d[i] = UInt8.random(in: 0...255, using: &random)
                    case 1: d.removeSubrange(i...)
                    case 2: d.insert(contentsOf: Array("9999999999".utf8), at: i)
                    default: d.insert(contentsOf: d[i..<min(i + 40, d.count)], at: i)
                    }
                }
                let data = Data(d)
                if name != "a.json", name != "a.png" { _ = try? WorkoutImport.read(data, filename: name, ftp: 250) }
                _ = try? LifeBook.read(data)
                _ = PNGHeader.size(data)
            }
        }
    }
}
