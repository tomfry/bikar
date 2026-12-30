import Foundation
import XCTest
@testable import BikarCore

/// A map from anyone can be wrong, slow or huge; checking it says so, and never stops the app or runs on.
final class MapSafetyTests: XCTestCase {
    // MARK: Numbers out of range

    /// A map.json with something in every field that holds a number, and heights for it.
    private func fullMap() throws -> MapWad {
        var files = try MapWadTests.sample().files
        guard case .object(var o) = try JSONValue.parse(try XCTUnwrap(files["map.json"])), case .object(var world)? = o["world"],
              case .array(var routes)? = o["routes"], case .object(var route) = routes[0], case .array(let points)? = route["points"] else {
            throw MapWadError("the template has a world and a route")
        }
        func json(_ s: String) throws -> JSONValue { try JSONValue.parse(Data(s.utf8)) }
        world["terrain"] = try json("""
        {"base": {"origin": [-900, -900], "cell": 600, "low": 0, "high": 100}, "snowline": 900, "roughness": {"seed": 1, "origin": [0, 0], "scale": 1},
         "hills": [{"centre": [0, 0], "sigma": [50, 50], "height": 5}], "coasts": [[[-900, -900], [900, -900], [900, 900], [-900, 900]]],
         "lakes": [{"points": [[-20, -20], [20, -20], [20, 20]], "level": 1, "bank": 5, "depth": 1}],
         "islets": [{"at": [0, 0], "radius": 9, "height": 2, "wooded": true}], "rocks": [{"at": [0, 0], "radius": 6, "height": 12, "seed": 77}]}
        """)
        world["rivers"] = try json(#"[{"points": [[0, 0], [50, 50]], "width": 10}]"#)
        world["landmarks"] = try json(#"[{"kind": "tower", "at": [0, 0]}]"#)
        world["villages"] = try json(#"[{"name": "Valle", "kind": "hill", "centre": [10, 10], "radius": 300, "square": 120}]"#)
        world["geo"] = try json(#"{"origin": [36, -42]}"#)
        world["tightestBend"] = .number(12)
        world["network"] = try json("""
        {"nodes": [{"id": "A", "at": [0, 0], "height": 10}, {"id": "B", "at": [100, 0], "height": 10}],
         "roads": [{"name": "Lane", "kind": "bridge", "from": "A", "to": "B", "points": [[0, 0, 10], [100, 0, 10]]}]}
        """)
        route["box"] = world["box"]
        route["wind"] = try json(#"[{"start": 0.1, "end": 0.2, "speed": 5, "from": 90}]"#)
        route["streets"] = try json(#"[{"start": 0, "name": "High Street"}]"#)
        route["startAt"] = .number(0)
        route["startHeight"] = .number(20)
        route["index"] = .number(3)
        route["forks"] = .array([.object(["start": .number(0.1), "end": .number(0.3), "points": .array([points[1]]), "legs": try json(#"[{"length": 500, "grade": 0}]"#)])])
        routes[0] = .object(route)
        o["world"] = .object(world)
        o["routes"] = .array(routes)
        files["map.json"] = JSONValue.object(o).prettyData
        files["heights.png"] = HeightGrid.encodePNG(width: 4, height: 4, samples: (0..<16).map { UInt16($0 * 4000) })
        return MapWad(files: files)
    }

    /// `v` with its `n`th number (counting through the whole of it) changed, and how many numbers there are.
    private func change(_ v: JSONValue, _ n: inout Int, to x: Double) -> JSONValue {
        switch v {
        case .number:
            n -= 1
            return n == -1 ? .number(x) : v
        case .array(let a): return .array(a.map { change($0, &n, to: x) })
        case .object(let o):
            var out = o
            for k in o.keys.sorted() { out[k] = change(o[k]!, &n, to: x) }
            return .object(out)
        default: return v
        }
    }

    func testNoNumberInAMapStopsTheCheck() throws {
        let wad = try fullMap()
        let map = try JSONValue.parse(try XCTUnwrap(wad.files["map.json"]))
        var n = Int.max
        _ = change(map, &n, to: 0)
        let count = Int.max - n
        XCTAssertGreaterThan(count, 90)
        for i in 0..<count {
            for x in [1e300, -1e300, 1e19, -1e19, 0] {
                var files = wad.files, k = i
                files["map.json"] = change(map, &k, to: x).prettyData
                _ = MapValidation.check(wad: MapWad(files: files))
            }
        }
        // And one is refused with a message.
        guard case .object(var o) = map, case .object(var world)? = o["world"] else { return XCTFail() }
        world["box"] = .object(["origin": .pt(.zero), "size": .number(1e300)])
        o["world"] = .object(world)
        var files = wad.files
        files["map.json"] = JSONValue.object(o).prettyData
        XCTAssertTrue(MapValidation.check(wad: MapWad(files: files)).errors.contains { $0.path == "world.box.size" })
    }

    func testAHeightGridThatCantBeLaidOutIsRefused() throws {
        let png = HeightGrid.encodePNG(width: 2, height: 2, samples: [0, 1, 2, 65_535])
        func base(_ origin: SIMD2<Double> = .zero, cell: Double = 8, low: Double = 0, high: Double = 100) -> MapFile.TerrainBase {
            MapFile.TerrainBase(origin: origin, cell: cell, low: low, high: high)
        }
        XCTAssertNoThrow(try HeightGrid(base(), png: png))
        for b in [base(high: 1e300), base(low: -1e300), base(cell: 0), base(cell: -8), base(SIMD2(1e300, 0)), base(cell: .nan), base(high: .infinity)] {
            XCTAssertThrowsError(try HeightGrid(b, png: png), "\(b)")
        }
    }

    func testWholeNumbersFromOutsideNeverTrap() {
        XCTAssertEqual(Int(clamped: 1e300), .max)
        XCTAssertEqual(Int(clamped: -Double.infinity), .min)
        XCTAssertEqual(Int(clamped: Double.nan), 0)
        XCTAssertEqual(Int(clamped: 9.99), 9)
        XCTAssertEqual(Int(clamped: -9.99 as Float), -9)
    }

    // MARK: Time

    /// A cast.json at its limits, every word a letter on its own: hundreds of thousands of words for the filter.
    func testACastAtItsLimitsChecksQuickly() throws {
        let line = String(String(repeating: "a b ", count: 35).dropLast())
        let lines = JSONValue.array(Array(repeating: .string(line), count: MapCastRider.linesPerEvent))
        let events = JSONValue.object(Dictionary(uniqueKeysWithValues: MapCastRider.events.map { ($0, lines) }))
        let riders = (0..<32).map { i in
            JSONValue.object(["id": .string("rider-\(i)"), "name": .string("Ash"), "emoji": .string("🔥"), "specialty": .string("climber"),
                              "personality": .string("deadpan"), "lines": events])
        }
        let data = JSONValue.object(["riders": .array(riders)]).prettyData
        let clock = ContinuousClock()
        var issues: [MapIssue] = []
        let took = clock.measure { issues = MapCastRider.read(data, skins: []).1 }
        XCTAssertTrue(issues.isEmpty, "\(issues.prefix(3))")
        // Well under a second in a release build; the tests run a debug one, so they allow more. (A filter that's slow
        // on single letters takes minutes.)
        XCTAssertLessThan(took, .seconds(15))
    }

    func testACheckStopsWhenItsTimeIsUp() throws {
        let wad = try MapWadTests.sample()
        let r = MapValidation.check(wad: wad, stop: .within(.zero))
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.stopped)
        XCTAssertTrue(r.errors.contains { $0.message.contains("took too long") })
        XCTAssertTrue(MapValidation.check(wad: wad, stop: .within(.seconds(600))).ok)
    }

    func testACheckStopsWhenItsTaskIsCancelled() async throws {
        let wad = try MapWadTests.sample()
        let task = Task.detached { () -> MapReport in
            while !Task.isCancelled { await Task.yield() }
            return MapValidation.check(wad: wad, stop: .within(.seconds(600)))
        }
        task.cancel()
        let r = await task.value
        XCTAssertTrue(r.stopped)
    }

    func testAMapCheckedBeforeReadsTheSameForARide() throws {
        let wad = try MapWadTests.sample()
        let full = MapValidation.check(wad: wad), again = MapValidation.check(wad: wad, hash: wad.contentHash, kept: true)
        XCTAssertTrue(again.ok, "\(again.errors)")
        XCTAssertEqual(again.contentHash, full.contentHash)
        XCTAssertEqual(again.wadDesigns.map(\.id), full.wadDesigns.map(\.id))
        XCTAssertEqual(again.routes.map(\.physicsHash), full.routes.map(\.physicsHash))
        XCTAssertEqual(again.theme?.time, full.theme?.time)
        XCTAssertEqual(again.cast.map(\.id), full.cast.map(\.id))
        XCTAssertEqual(Set(again.skins.keys), Set(full.skins.keys))
    }

    func testNearPointsAnswersAsLookingAtEveryPointDoes() {
        var rng = SeededRNG(seed: 9)
        func spot() -> SIMD2<Double> { SIMD2(.random(in: -400...400, using: &rng), .random(in: -400...400, using: &rng)) }
        let points = (0..<120).map { _ in spot() }
        let near = MapValidation.NearPoints(points, within: 30)
        for _ in 0..<3000 {
            let m = spot()
            XCTAssertEqual(near.near(m), points.contains { ($0.x - m.x) * ($0.x - m.x) + ($0.y - m.y) * ($0.y - m.y) < 900 })
        }
        XCTAssertFalse(MapValidation.NearPoints([], within: 30).near(.zero))
    }

    // MARK: What it places

    func testTheTrianglesAMapPlacesAreCounted() throws {
        var books = MapPlacedTriangles.Books()
        books.props = try MapProps.read(Data("""
        {"props": [{"model": "post", "at": [0, 0]},
                   {"model": "post", "scatter": {"centre": [0, 0], "radius": 50, "count": 10}},
                   {"model": "post", "along": {"route": "loop", "from": 0.75, "to": 0.25, "every": 100, "side": "both"}},
                   {"model": "wall", "along": {"route": "loop", "bend": true}},
                   {"scene": "yard", "at": [5, 5]}, {"model": "base:bench", "at": [1, 1]}]}
        """.utf8))
        books.scenes["yard"] = PropScene(pieces: [.init(model: "post", at: .zero), .init(model: "wall", at: .zero)])
        let n = MapPlacedTriangles.most(books, triangles: ["post": 10, "wall": 100], lengths: ["wall": 20], routes: ["loop": 2_000, "short": 1_000])
        // 1 + 10 + 2 × 10 posts, 100 walls laid end to end, and the yard's post and wall.
        XCTAssertEqual(n, 31 * 10 + 100 * 100 + 110)
    }

    func testTooManyPlacedTrianglesIsAWarning() throws {
        var files = try MapWadTests.sample().files
        files["props.json"] = Data(#"{"props":[{"model":"post","scatter":{"centre":[0,0],"radius":50,"count":100}}]}"#.utf8)
        var limits = MapWadLimits.standard
        limits.placedTriangles = 99
        let r = MapValidation.check(wad: MapWad(files: files), wadLimits: limits)
        XCTAssertTrue(r.ok, "older builds take it, so this one does too")
        XCTAssertEqual(r.placedTriangles, 100)
        XCTAssertTrue(r.warnings.contains { $0.message.contains("100 triangles") }, "\(r.warnings)")
    }

    // MARK: Words

    func testLinksAreFoundWithTheirPathsAndPorts() {
        for s in ["example.com", "See example.com/page now", "example.com:8080", "(example.co.uk/a?b=c)", "example.photography", "me@example", "http://x",
                  "www.example", "WWW.EXAMPLE", "bikar.app", "AGENTS.md", "see Example.COM/Page.", "a.b.example.cycling/rides", "example.com#top"] {
            XCTAssertTrue(MapText.hasLink(s), s)
        }
        for s in ["St. John's Road", "7 a.m. to 5 p.m.", "a.m./p.m.", "U.S. Embassy, e.g. the Strand", "U.K./U.S.A.", "No.10", "1.5 km/h", "Up the climb.Through the woods",
                  "J.R.R.Tolkien Way", "and/or", "Time: 10:30", "Wait... what?", "3.5km/2.2mi", ""] {
            XCTAssertFalse(MapText.hasLink(s), s)
        }
    }

    func testTextIsSafeToPrint() {
        XCTAssertEqual(MapText.printable("Ember\u{1B}[31m Loop\r\nneeds fixing\u{202E}"), "Ember?[31m Loop??needs fixing?")
        XCTAssertEqual(MapText.printable("Côte 🔥"), "Côte 🔥")
        XCTAssertEqual(MapText.printable("abcdef", most: 3), "abc…")
    }

    func testTheBooksWordsAreWarnedAbout() throws {
        var files = try MapWadTests.sample().files
        files["landmarks.json"] = Data(#"{"landmarks":{"stop":{"model":"post","board":{"program":["here"],"centre":[0,0,0],"here":"SHIT SQUARE"},"signs":[{"style":"tube","text":"example.com/x","at":[0,3,0],"size":[1,1]}]}}}"#.utf8)
        files["signs.json"] = Data(##"{"signs":{"tube":{"plate":"ground.png","size":[64,48],"board":[1.5,1.2],"text":{"x":2,"y":24,"width":60,"fit":56,"font":20,"least":8,"color":"#ffffff"}}},"areas":{"Fuck Street":"SE1","Tooley Street":"SE1"}}"##.utf8)
        files["scenes/yard.json"] = Data(#"{"pieces":[{"model":"post","at":[0,0]}]}"#.utf8)
        files["villages.json"] = Data(##"{"styles":{"plain":{"walls":[{"material":"brick","colours":["#d9bf8e"]}],"roofs":[{"material":"slate","colours":["#404040"]}],"flat":{"material":"screed","colours":["#c8b496"]},"trim":["#ffffff"],"forms":["gable"],"pitch":[0.3,0.4],"eaves":0.3,"roof":"low"}},"signs":{"yard":[{"text":"WANK","at":[0,0,0],"size":[1,1]},{"text":"DINER","sub":"OPEN 24 H","at":[0,0,0],"size":[1,1]}]}}"##.utf8)
        let r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.ok, "\(r.errors)")
        let said = r.warnings.map(\.description).filter { $0.contains("doesn't allow") }
        XCTAssertEqual(said.count, 4, "\(said)")
        for word in ["SHIT SQUARE", "example.com/x", "Fuck Street", "WANK"] { XCTAssertTrue(said.contains { $0.contains(word) }, word) }
    }
}
