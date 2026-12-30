import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// Bikar's own maps are packs (Content/Maps), read through the same door as anyone's. Riders on every version
/// race by a map's id, its network number and its lap's physics hash, so none of those may ever move: every pack must
/// give back the table below.
final class BuiltInPacksTests: XCTestCase {
    /// id, network number, physics hash, lap length (m), forks.
    static let golden: [(String, Int, String, Double, Int)] = [
        // Velora's roads follow the island's natural ground; in 0.9.3 they lie on other ground. So every Velora course but
        // Harbour Circuit, Neon Circuit and Jezero Delta has a lap and physics hash 0.9.3 hasn't got, under the same name
        // and number, and riders on 0.9.3 don't share its races with this version. Isola Lunga (28) and Isola Corvo (29)
        // are on islands 0.9.3 hasn't got.
        ("lakeside", 1, "0e7e04bd2b1b5004", 9650.00, 0),
        ("eight", 2, "f39e6c6f0f7173c1", 6470.00, 1),
        ("trefoil", 3, "b2218377bb34bd7e", 12250.00, 2),
        ("corniche", 4, "98a7175dc6941ee8", 12170.00, 1),
        ("geant", 5, "572f04a6d8d1fdcc", 30210.00, 0),
        ("harbour", 6, "c39b45c403f8a095", 5910.00, 0),
        ("highway", 7, "46485e6b22bef366", 9980.00, 1),
        ("grandtour", 8, "306e05a3fd63befa", 37680.00, 1),
        ("neon", 9, "249a94df23888a19", 4820.00, 0),
        // Mars is Jezero crater: Olympus Rim (10) and Mars Warp (12) are retired, their numbers never to be used again;
        // Jezero Delta is 26 (Jezero Rim's number, 27, is retired too); the Tour of Velora rides Jezero (and isn't
        // raced) and Two Summits has a split to it through the warp tunnels, so their physics hashes differ from
        // 0.9.3's and riders on 0.9.3 don't share their races with this version.
        ("jezero", 26, "ded6e81ee40afed6", 13310.00, 0),
        ("islands", 14, "112916cdaea6add7", 14730.00, 2),
        ("tour", 15, "8b6803709614918f", 118110.00, 2),
        ("corona", 17, "c676b08a3d054064", 17060.00, 0),
        ("bianca", 18, "8ab0a36cd5e9b768", 5800.00, 0),
        ("saddle", 19, "f3ed7466e31bdab8", 15060.00, 0),
        ("orchard", 20, "ab5e1320b7cbbb08", 10850.00, 0),
        ("terrace", 21, "8aaf8f5a1b54ca3c", 8900.00, 0),
        ("summits", 22, "df0c4740c783d537", 32280.00, 1),
        ("lunga", 28, "1cb68771b3754980", 7750.00, 0),
        ("corvo", 29, "24d91fa941a66ec7", 11240.00, 0),
        // London's five rows: their heights are measured from the Environment Agency's terrain by one rule for the city
        // (Content/tools/london/course.py relegs), so their physics hashes differ from 0.9.1's and riders on
        // 0.9.1 don't share London races with this version.
        ("london", 11, "d61f904e999a1573", 12120.00, 0),
        ("clapham", 13, "8f545d692e693974", 22630.00, 0),
        ("hydepark", 16, "ca6ce8c5056d3b3f", 8740.00, 0),
        ("regents", 23, "4399124b17d885a9", 4440.00, 0),
        // The City of London, over Tower Bridge.
        ("city", 25, "2d61d624a2a076ea", 5480.00, 0),
        ("richmond", 24, "8408c39359128318", 10760.00, 0),
    ]

    /// A private race's code for every network number (scratch, 3 laps, a fixed start and nonce): the code, the map it
    /// names and the first 16 hex digits of its race ID.
    static let codes: [(Int, String, String, String)] = [
        (0, "301G-Q5BA-02D", "-", "-"),
        // Every Velora race ID but Harbour Circuit's, the Neon Circuit's and Jezero Delta's follows its course's physics
        // hash on the natural ground (see `golden`).
        (1, "311G-Q5BA-02D", "lakeside", "2c81c0655c0bf5c9"),
        (2, "321G-Q5BA-02D", "eight", "e9ed84ffc2b5e490"),
        (3, "331G-Q5BA-02D", "trefoil", "6f146b3d7265473b"),
        (4, "341G-Q5BA-02D", "corniche", "28e01595a7c12458"),
        (5, "351G-Q5BA-02D", "geant", "152099e1844ef07a"),
        (6, "361G-Q5BA-02D", "harbour", "1a3ca4f712f77a7d"),
        (7, "371G-Q5BA-02D", "highway", "d7093825130b72bb"),
        (8, "381G-Q5BA-02D", "grandtour", "bac1599464af6901"),
        (9, "391G-Q5BA-02D", "neon", "c01c5c1c7e2e1ce2"),
        // Olympus Rim (10), Mars Warp (12) and Jezero Rim (27) are retired; the Tour's (15) and Two Summits' (22) race
        // IDs follow their physics hashes (see `golden`).
        (10, "3A1G-Q5BA-02D", "-", "-"),
        // London's race IDs (11, 13, 16, 23, 25) follow their physics hashes (see `golden`).
        (11, "3B1G-Q5BA-02D", "london", "e4fbe39688290a24"),
        (12, "3C1G-Q5BA-02D", "-", "-"),
        (13, "3D1G-Q5BA-02D", "clapham", "6125edcfc2fa78d0"),
        (14, "3E1G-Q5BA-02D", "islands", "e2758f7a69d19d2e"),
        (15, "3F1G-Q5BA-02D", "tour", "0798d85e976794b8"),
        (16, "3G1G-Q5BA-02D", "hydepark", "1ead72515232f603"),
        (17, "3H1G-Q5BA-02D", "corona", "10aacddaf0127bcb"),
        (18, "3J1G-Q5BA-02D", "bianca", "0527816d859d8703"),
        (19, "3K1G-Q5BA-02D", "saddle", "fc9f2ef062c9611c"),
        (20, "3M1G-Q5BA-02D", "orchard", "baa843a21b83b8c7"),
        (21, "3N1G-Q5BA-02D", "terrace", "6901745a983e11fa"),
        (22, "3P1G-Q5BA-02D", "summits", "1549b9f68cc1b964"),
        (23, "3Q1G-Q5BA-02D", "regents", "2aaf5023c2a9d089"),
        (24, "3R1G-Q5BA-02D", "richmond", "6fcbfb61e35861aa"),
        (25, "3S1G-Q5BA-02D", "city", "8303473b7507a675"),
        (26, "3T1G-Q5BA-02D", "jezero", "4499b03276fa3a44"),
        (27, "3V1G-Q5BA-02D", "-", "-"),
        (28, "3W1G-Q5BA-02D", "lunga", "c420604583889680"),
        (29, "3X1G-Q5BA-02D", "corvo", "865aa9e5054f310d"),
        (30, "3Y1G-Q5BA-02D", "-", "-"),
        (31, "3Z1G-Q5BA-02D", "-", "-"),
    ]

    /// The event calendar from a fixed moment (two before, forty after): every race ID, hashed. It follows the home
    /// maps' physics hashes (London and Lakeside: see `golden`) and the tour's maps.
    static let calendar = "b07527499b78d1d25ae63d23a37053badde0644aa5558c502798bc874a683ef4"

    func testEveryRouteIsWhereItWasOnTheNetwork() {
        let all = MapLibrary.all
        XCTAssertEqual(all.map(\.id), Self.golden.map(\.0), "the same maps, in the same order")
        for (d, g) in zip(all, Self.golden) {
            let lap = MapLap.of(d)
            XCTAssertEqual(d.index, g.1, d.id)
            XCTAssertEqual(lap.physicsHash, g.2, "\(d.id): its physics hash, so riders on 0.9.0 still race it with us")
            XCTAssertEqual(lap.length, g.3, accuracy: 0.005, d.id)
            XCTAssertEqual(lap.forks.count, g.4, d.id)
            XCTAssertEqual(MapLibrary.find(index: g.1)?.id, d.id)
        }
    }

    func testRaceCodesAndTheCalendarAreUnchanged() {
        let start = Date(timeIntervalSince1970: 1_790_000_000 - 1_790_000_000.truncatingRemainder(dividingBy: 60))
        for (i, code, map, race) in Self.codes {
            XCTAssertEqual(PrivateCode.make(mode: .scratch, mapIndex: i, laps: 3, start: start, nonce: 77), code, "index \(i)")
            let e = PrivateCode.decode(code)
            XCTAssertEqual(e?.mapID ?? "-", map, "index \(i)")
            XCTAssertEqual(e.map { String($0.raceID.hex.prefix(16)) } ?? "-", race, "index \(i)")
        }
        let events = EventCalendar.events(around: Date(timeIntervalSince1970: 1_795_000_000), before: 2, after: 40)
        XCTAssertEqual(Data(events.map { $0.raceID.hex }.joined().utf8).sha256().hex, Self.calendar)
    }

    func testTheIndexListsThePacksAndTheCalendarsMaps() throws {
        let index = BuiltInPacks.index
        XCTAssertEqual(index.packs, ["velora", "london", "richmond"])
        XCTAssertEqual(BuiltInPacks.packs.map(\.name), index.packs)
        // The calendar reads its maps from the index, and they're the lists every build has raced by: changing either
        // moves every race on the calendar (and its race IDs, `testRaceCodesAndTheCalendarAreUnchanged`).
        XCTAssertEqual(index.calendarHome, ["london", "lakeside"])
        XCTAssertEqual(index.calendarTour, ["lakeside", "eight", "trefoil", "corniche", "geant", "harbour", "highway", "grandtour", "neon",
                                            "jezero", "islands", "corona", "bianca", "saddle", "orchard", "terrace",
                                            "summits", "london", "clapham", "hydepark", "richmond", "regents", "city"])
        XCTAssertEqual(EventCalendar.tourMaps, index.calendarTour, "the tour is the index's")
        XCTAssertEqual(EventCalendar.homeMaps, index.calendarHome, "the home maps are the index's")
        for id in index.calendarHome + index.calendarTour { XCTAssertNotNil(MapLibrary.find(id), id) }
        // Every route of every pack is a built-in map, with its pack's folder as its data.
        for p in BuiltInPacks.packs {
            XCTAssertEqual(p.file.format, MapWad.format, p.name)
            for d in p.designs {
                XCTAssertEqual(d.dataFile, p.name, d.id)
                XCTAssertEqual(BuiltInPacks.pack(of: d)?.name, p.name, d.id)
                XCTAssertEqual(MapLibrary.find(d.id), d, d.id)
            }
        }
    }

    /// A map's ways are its data, never its name: the world's country, its bends, its passes, its place.
    func testTheWorldsWaysAreData() throws {
        for d in MapLibrary.all {
            let velora = d.dataFile == "velora"
            XCTAssertEqual(d.followRegions, velora, d.id)
            XCTAssertEqual(d.regions.isEmpty, !velora, d.id)
            XCTAssertEqual(d.tightestBend, velora ? 16 : 10, d.id)
            XCTAssertEqual(d.oneRoadBothWays, !velora, d.id)
            XCTAssertNotNil(d.geoOrigin, "\(d.id) has a place on the Earth")
            if velora { XCTAssertEqual(d.geoOrigin, SIMD2(36.0, -42.0), "Velora stays in the open Atlantic") }
            XCTAssertTrue(d.lakes.isEmpty && d.hills.isEmpty && d.coasts.isEmpty, "\(d.id): a pack's terrain is drawn from the pack, not the design")
        }
        XCTAssertEqual(MapLibrary.find("london")?.metres(latitude: 51.4950, longitude: -0.1330), SIMD2(0, 0))
        let w = try XCTUnwrap(BuiltInPacks.pack("velora")).file.world
        XCTAssertEqual(w.villages.count, 21)    // 19 on the main islands, and Isola Lunga's Borgo Lungo and Isola Corvo's Corvo
        XCTAssertNotNil(w.network)
    }

    /// The packs check out as any map does (only the warnings a built-in pack expects).
    func testThePacksCheckOut() throws {
        for p in BuiltInPacks.packs {
            let data = try Data(contentsOf: p.folder.appendingPathComponent(MapWad.mapEntry))
            var warnings: [MapIssue] = []
            _ = try MapFile(data: data, warnings: &warnings)
            XCTAssertEqual(warnings.filter { $0.message.contains("isn't a field") }, [], "\(p.name): every field is one Bikar reads")
            let (issues, routes) = MapValidation.validate(p.file, contentHash: nil, bundled: true)
            XCTAssertEqual(issues.filter(\.isError), [], p.name)
            XCTAssertEqual(routes.count, p.designs.count, p.name)
        }
    }

    /// Each pack's whole folder checks out as anyone's map folder does (`bikar map check`): every file a kind a map
    /// may hold, read strictly, everything it names there, and within every limit (no exemptions for Bikar's own).
    func testEveryPackFolderChecksOutAsAMap() throws {
        for p in BuiltInPacks.packs {
            let r = MapValidation.check(wad: try MapWad.read(folder: p.folder))
            XCTAssertEqual(r.errors, [], p.name)
            XCTAssertEqual(r.routes.count, p.designs.count, p.name)
            print("[packs] \(p.name): \(r.wad?.files.count ?? 0) files, \(r.modelFamilies) models of \(MapWadLimits.standard.models) (\(r.models.count) with their bakes), "
                  + "\(r.textures.count) textures; warnings: \(r.warnings.map { "\($0.path) \($0.message)" })")
        }
    }

    /// Reading every pack is quick enough for the app's first look at its maps: by the processor time it takes, on every
    /// thread, so other work on the machine doesn't count against it.
    func testThePacksReadQuickly() throws {
        let folder = try XCTUnwrap(BuiltInPacks.locate())
        let t0 = clock()
        let (_, packs) = try BuiltInPacks.read(folder: folder)
        let ms = Double(clock() - t0) / Double(CLOCKS_PER_SEC) * 1000
        let bytes = packs.reduce(0) { $0 + ((try? Data(contentsOf: $1.folder.appendingPathComponent(MapWad.mapEntry)).count) ?? 0) }
        print("[packs] read \(packs.count) packs (\(bytes.formatted()) bytes of map.json) in \(Int(ms)) ms")
        XCTAssertLessThan(ms, 2000)
    }

    /// Each pack's map.json is its source, changed in place by the map tools (Content/tools: London's courses, Velora's
    /// roads), which write it as Bikar writes a map.json (`JSONValue.prettyData`, and Content/tools/mapjson.py the same,
    /// byte for byte): a tool that changes one route leaves every other line as it was. So every pack, and the index, is
    /// laid out that way (a hand edit that isn't: `python3 tools/mapjson.py --write`).
    func testThePacksAreLaidOutAsTheirToolsWriteThem() throws {
        let folder = try XCTUnwrap(BuiltInPacks.locate())
        for url in BuiltInPacks.packs.map({ $0.folder.appendingPathComponent(MapWad.mapEntry) }) + [folder.appendingPathComponent(BuiltInPacks.indexEntry)] {
            let data = try Data(contentsOf: url)
            XCTAssertEqual(try JSONValue.parse(data).prettyData, data, "\(url.path) is laid out as Bikar writes it")
        }
    }
}
