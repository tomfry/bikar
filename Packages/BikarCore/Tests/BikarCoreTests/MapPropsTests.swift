import Foundation
import XCTest
#if canImport(simd)
import simd
#endif
@testable import BikarCore

/// props.json and scenes (AGENTS.md, "props.json: where models go"): read strictly, and the copies they make: at a
/// spot, along a road (and bent to it), scattered (never on a road), the same every time.
final class MapPropsTests: XCTestCase {
    /// A road round a circle of radius 100 centred on the origin, riding anticlockwise seen from above (x east, z south),
    /// rising a metre every 100 m.
    struct Ring: PropRoad {
        var r: Float = 100
        var length: Double { Double(2 * .pi * r) }
        func angle(_ s: Double) -> Float { Float(s) / r }
        func position(_ s: Double) -> SIMD2<Float> { SIMD2(cos(angle(s)), -sin(angle(s))) * r }
        func direction(_ s: Double) -> SIMD2<Float> { SIMD2(-sin(angle(s)), -cos(angle(s))) }
        func height(_ s: Double) -> Float { Float(s) / 100 }
    }

    func props(_ json: String) throws -> MapProps { try MapProps.read(Data(json.utf8)) }

    func testItReadsEveryKindOfPlacement() throws {
        let p = try props("""
        { "props": [
          { "model": "gate", "at": [0, -260], "yaw": 90, "scale": 2, "clear": 15, "lift": 0.5 },
          { "scene": "yard", "at": [10, 20] },
          { "model": "base:pine", "along": { "route": "loop", "from": 0.25, "to": 0.5, "every": 40, "side": "both", "offset": 7 },
            "vary": { "scale": [0.9, 1.1], "tint": { "paint": ["#ff0000"] } } },
          { "model": "wall", "along": { "route": "loop", "side": "left", "offset": 9, "bend": true } },
          { "model": "rock", "scatter": { "centre": [0, 0], "radius": 450, "count": 150, "seed": 7, "scale": [0.7, 1.5] } }
        ] }
        """)
        XCTAssertEqual(p.props.count, 5)
        XCTAssertEqual(p.props[0].thing, .model("gate"))
        XCTAssertEqual(p.props[0].place, .at(SIMD2(0, -260)))
        XCTAssertEqual(p.props[0].yaw, 90)
        XCTAssertEqual(p.props[0].clear, 15)
        XCTAssertEqual(p.props[1].thing, .scene("yard"))
        guard case .along(let a) = p.props[2].place else { return XCTFail() }
        XCTAssertEqual(a.side, .both)
        XCTAssertEqual(a.every, 40)
        XCTAssertFalse(a.bend)
        XCTAssertNotNil(p.props[2].vary?.scale)
        guard case .along(let b) = p.props[3].place else { return XCTFail() }
        XCTAssertTrue(b.bend)
        XCTAssertNil(b.every)
        XCTAssertEqual(b.from, 0)
        XCTAssertEqual(b.to, 1)
        guard case .scatter(let s) = p.props[4].place else { return XCTFail() }
        XCTAssertEqual(s.count, 150)
        XCTAssertEqual(s.scale, 0.7...1.5)
    }

    func testItRefusesWhatIsntAPlacement() {
        func refuses(_ json: String, _ phrase: String, line: UInt = #line) {
            XCTAssertThrowsError(try props(json), line: line) { e in XCTAssertTrue("\(e)".contains(phrase), "expected “\(phrase)”, got “\(e)”", line: line) }
        }
        refuses(#"{"props": [{"at": [0, 0]}]}"#, "\"model\", a \"scene\" or a \"billboard\"")
        refuses(#"{"props": [{"model": "a", "scene": "b", "at": [0, 0]}]}"#, "\"model\", a \"scene\" or a \"billboard\"")
        refuses(#"{"props": [{"model": "a"}]}"#, "one of \"at\", \"along\" or \"scatter\"")
        refuses(#"{"props": [{"model": "a", "at": [0, 0], "scatter": {"centre": [0, 0], "radius": 9, "count": 2}}]}"#, "one of")
        refuses(#"{"props": [{"model": "Gate", "at": [0, 0]}]}"#, "a model is its name")
        refuses(#"{"props": [{"model": "a:b:c", "at": [0, 0]}]}"#, "a model is its name")
        refuses(#"{"props": [{"model": "a", "at": [0, 0], "spin": 3}]}"#, "isn't a field of a placement")
        refuses(#"{"props": [{"model": "a", "at": [0, 0], "scale": 0}]}"#, "scale is")
        refuses(#"{"props": [{"model": "a", "at": [0, 0], "clear": 900}]}"#, "clear is")
        refuses(#"{"props": [{"model": "a", "at": [0, 0], "vary": {"scale": [1, 2]}}]}"#, "vary is for many copies")
        refuses(#"{"props": [{"scene": "a", "along": {"route": "r", "every": 5}, "vary": {"scale": [1, 2]}}]}"#, "a scene doesn't vary")
        refuses(#"{"props": [{"model": "a", "along": {"route": "r"}}]}"#, "how many metres between copies")
        refuses(#"{"props": [{"model": "a", "along": {"route": "r", "every": 5, "side": "up"}}]}"#, "side is left, right or both")
        refuses(#"{"props": [{"model": "a", "along": {"route": "r", "every": 5, "from": 1.5}}]}"#, "fractions of the lap")
        refuses(#"{"props": [{"model": "a", "scatter": {"centre": [0, 0], "radius": 9, "count": 0}}]}"#, "count is")
        refuses(#"{"props": [{"model": "a", "scatter": {"centre": [0, 0], "radius": 9, "count": 9, "scale": [2, 1]}}]}"#, "scale is [smallest, largest]")
        refuses(#"{"props": [], "extra": 1}"#, "isn't a field of props.json")
        refuses(#"{"props": {}}"#, "expected a list")
        let many = "{\"props\": [" + Array(repeating: #"{"model": "a", "at": [0, 0]}"#, count: 20_001).joined(separator: ",") + "]}"
        refuses(many, "a map may have 20000")
    }

    func testAPiecesFromIsTheLowestLevelThatDrawsIt() throws {
        let s = try PropScene.read(Data(##"{"pieces": [{"model": "base:bench", "at": [0, 0]}, {"model": "base:man", "at": [1, 0], "from": "balanced"}, {"model": "base:dog", "at": [2, 0], "from": "spectacular"}]}"##.utf8))
        func drawn(_ q: GraphicsQuality) -> [String] { s.pieces.filter { $0.drawn(on: q) }.map(\.model) }
        XCTAssertEqual(drawn(.smooth), ["base:bench"])
        XCTAssertEqual(drawn(.balanced), ["base:bench", "base:man"])
        XCTAssertEqual(drawn(.spectacular), ["base:bench", "base:man", "base:dog"])
        XCTAssertEqual(drawn(.ultra), drawn(.spectacular))
        XCTAssertThrowsError(try PropScene.read(Data(##"{"pieces": [{"model": "base:bench", "at": [0, 0], "from": "smooth"}]}"##.utf8)))
    }

    func testScenesReadStrictly() throws {
        let s = try PropScene.read(Data(##"{"pieces": [{"model": "base:bench", "at": [4, -2], "yaw": 90, "flat": true, "lift": 0.4, "tint": {"paint": "#ff0000"}}]}"##.utf8))
        XCTAssertEqual(s.pieces.count, 1)
        XCTAssertEqual(s.pieces[0].yaw, 90)
        XCTAssertTrue(s.pieces[0].flat)
        XCTAssertEqual(s.pieces[0].tint["paint"], ModelMaterials.colour("#ff0000"))
        for (json, phrase) in [(#"{"pieces": []}"#, "1–2000 pieces"), (#"{"pieces": [{"model": "a"}]}"#, "is missing"),
                               (##"{"pieces": [{"model": "a", "at": [0, 0], "tint": {"stone": "#ffffff"}}]}"##, "only tint materials"),
                               (#"{"pieces": [{"scene": "a", "at": [0, 0]}]}"#, "is missing"),
                               (#"{"pieces": [{"model": "a", "at": [5000, 0]}]}"#, "within 2,000 m")] {
            XCTAssertThrowsError(try PropScene.read(Data(json.utf8))) { XCTAssertTrue("\($0)".contains(phrase), "expected “\(phrase)”, got “\($0)”") }
        }
    }

    /// Along a road: every so many metres on the side asked, the front the way the riders go (turned round on the left,
    /// so +x points away from the road on either side), the same copies every time.
    func testCopiesAlongARoad() throws {
        let p = try props(#"{"props": [{"model": "post", "along": {"route": "ring", "from": 0, "to": 0.5, "every": 10, "side": "both", "offset": 7}}]}"#)
        let ring = Ring()
        let copies = p.copies(world: { SIMD2(Float($0.x), Float($0.y)) }, routes: ["ring": ring], onRoad: { _ in false }, segment: { _ in nil })
        let half = Int((ring.length / 2 / 10).rounded(.down)) + 1
        XCTAssertEqual(copies.count, half * 2)
        for c in copies {
            // 7 m off the road: 93 or 107 from the ring's middle.
            let d = simd_length(c.at)
            XCTAssertTrue(abs(d - 93) < 0.01 || abs(d - 107) < 0.01, "\(d)")
            // +x (the model's right, at yaw: (cos, -sin)) points away from the road.
            let plusX = SIMD2(cos(c.yaw), -sin(c.yaw))
            let nearest = simd_normalize(c.at) * 100
            XCTAssertGreaterThan(simd_dot(plusX, simd_normalize(c.at - nearest)), 0.99)
        }
        XCTAssertEqual(copies, p.copies(world: { SIMD2(Float($0.x), Float($0.y)) }, routes: ["ring": ring], onRoad: { _ in false }, segment: { _ in nil }))
    }

    /// A bent segment: laid end to end along the road, each copy's corners on the road's curve and its rise.
    func testABentSegmentFollowsTheRoad() throws {
        let p = try props(#"{"props": [{"model": "wall", "along": {"route": "ring", "from": 0, "to": 0.25, "side": "right", "offset": 8, "bend": true}, "lift": 0.1}]}"#)
        let ring = Ring()
        let copies = p.copies(world: { SIMD2(Float($0.x), Float($0.y)) }, routes: ["ring": ring], onRoad: { _ in false }, segment: { _ in 4 })
        XCTAssertEqual(copies.count, Int((ring.length / 4 / 4).rounded(.up)))
        for c in copies {
            let bend = try XCTUnwrap(c.bend)
            // The segment's corners, a 4 m wall 1 m high, its front at z = -2.
            for v in [SIMD3<Float>(0, 0, -2), SIMD3(0, 1, 2), SIMD3(0.3, 1, 0)] {
                let q = bentPoint(v, road: ring, bend: bend, z: -2...2, scale: 1, lift: c.lift)
                let s = bend.s + Double(2 - v.z)
                XCTAssertEqual(simd_length(SIMD2(q.x, q.z)), 108 + v.x, accuracy: 1e-3)
                XCTAssertEqual(q.y, ring.height(s) + v.y + 0.1, accuracy: 1e-4)
            }
            // Corner to corner, the next segment starts where this one ends.
            XCTAssertEqual(bend.s.truncatingRemainder(dividingBy: 4), 0, accuracy: 1e-6)
        }
    }

    /// Scattered: within the circle, off the road, sizes in range, the same every time for a seed.
    func testScatterIsInItsCircleAndOffTheRoad() throws {
        let p = try props(#"{"props": [{"model": "rock", "scatter": {"centre": [500, 0], "radius": 200, "count": 300, "seed": 3, "scale": [0.5, 2]}}]}"#)
        let onRoad: (SIMD2<Float>) -> Bool = { abs($0.y) < 6 }
        let copies = p.copies(world: { SIMD2(Float($0.x), Float($0.y)) }, routes: [:], onRoad: onRoad, segment: { _ in nil })
        XCTAssertEqual(copies.count, 300)
        for c in copies {
            XCTAssertLessThanOrEqual(simd_distance(c.at, SIMD2(500, 0)), 200.01)
            XCTAssertFalse(onRoad(c.at))
            XCTAssertTrue((0.5...2).contains(c.scale))
        }
        XCTAssertEqual(copies, p.copies(world: { SIMD2(Float($0.x), Float($0.y)) }, routes: [:], onRoad: onRoad, segment: { _ in nil }))
    }

    /// The map's metres to the world: a placement's spot through `world`, its yaw as the world turns models.
    func testAtASpotTurnsClockwise() throws {
        let p = try props(#"{"props": [{"model": "gate", "at": [10, 20], "yaw": 90}]}"#)
        let c = try XCTUnwrap(p.copies(world: { SIMD2(Float($0.x) * 2, Float($0.y) * 2) }, routes: [:], onRoad: { _ in false }, segment: { _ in nil }).first)
        XCTAssertEqual(c.at, SIMD2(20, 40))
        // Yaw 90 (clockwise from north) faces the front (−z) east: (-sin, -cos) of the world's turn.
        XCTAssertEqual(-sin(c.yaw), 1, accuracy: 1e-6)
        XCTAssertEqual(-cos(c.yaw), 0, accuracy: 1e-6)
    }

    // MARK: Billboards

    /// A billboard is a placement of its own: its size, its mount, its picture (or none, for one of the folder's), its
    /// sides and lamps; read strictly, and checked against the map's billboards/.
    func testItReadsBillboards() throws {
        let p = try props("""
        { "props": [
          { "billboard": { "size": [6.1, 3.05], "mount": "stand", "sides": 2, "lit": true }, "at": [420, 80], "yaw": 200, "lift": 2.4 },
          { "billboard": { "size": [12.2, 3.05], "mount": "wall", "image": "cola-wide.jpg" }, "at": [610, -40], "yaw": 95, "lift": 4 },
          { "billboard": { "size": [8, 2.1], "mount": "bridge" }, "along": { "route": "loop", "from": 0.1, "to": 0.2, "every": 200, "offset": 7 } } ] }
        """)
        XCTAssertEqual(p.props[0].thing, .billboard(MapProps.Billboard(size: SIMD2(6.1, 3.05), mount: .stand, image: nil, sides: 2, lit: true)))
        XCTAssertEqual(p.props[0].lift, 2.4)
        XCTAssertEqual(p.props[1].thing, .billboard(MapProps.Billboard(size: SIMD2(12.2, 3.05), mount: .wall, image: "cola-wide.jpg")))
        guard case .billboard(let bridge) = p.props[2].thing else { return XCTFail("not a billboard") }
        XCTAssertEqual(bridge.mount, .bridge)
        XCTAssertEqual(p.props[2].thing.name, "billboard")
        // Nothing else rides along: one of model, scene and billboard; no vary; no bent segment; known fields only.
        for bad in [
            #"{ "props": [{ "billboard": { "size": [6, 3] }, "model": "gate", "at": [0, 0] }] }"#,
            #"{ "props": [{ "billboard": { "size": [60, 3] }, "at": [0, 0] }] }"#,
            #"{ "props": [{ "billboard": { "size": [6, 3], "mount": "roof" }, "at": [0, 0] }] }"#,
            #"{ "props": [{ "billboard": { "size": [6, 3], "image": "poster.gif" }, "at": [0, 0] }] }"#,
            #"{ "props": [{ "billboard": { "size": [6, 3], "sides": 3 }, "at": [0, 0] }] }"#,
            #"{ "props": [{ "billboard": { "size": [6, 3], "glow": true }, "at": [0, 0] }] }"#,
            #"{ "props": [{ "billboard": { "size": [6, 3] }, "along": { "route": "loop", "bend": true } }] }"#,
            #"{ "props": [{ "billboard": { "size": [6, 3] }, "scatter": { "centre": [0, 0], "radius": 50, "count": 3 }, "vary": { "scale": [1, 2] } }] }"#,
        ] {
            XCTAssertThrowsError(try props(bad), bad)
        }
        // Checked against the map: a named picture must be in billboards/; boards with none to show are only flagged.
        let data = Data("""
        { "props": [{ "billboard": { "size": [6, 3], "image": "gone.jpg" }, "at": [0, 0] }, { "billboard": { "size": [6, 3] }, "at": [9, 0] }] }
        """.utf8)
        let missing = MapProps.check(data, models: [], scenes: [], routes: [], billboards: []).issues
        XCTAssertTrue(missing.contains { $0.isError && $0.message.contains("gone.jpg") }, "\(missing)")
        XCTAssertTrue(missing.contains { !$0.isError && $0.message.contains("blank") }, "\(missing)")
        XCTAssertTrue(MapProps.check(data, models: [], scenes: [], routes: [], billboards: ["gone.jpg", "any.png"]).issues.isEmpty)
    }

    /// The folder's pictures are part of a map, and their size comes from their header, a JPEG's as a PNG's.
    func testBillboardPicturesArePartOfAMap() throws {
        XCTAssertEqual(MapWad.kind(of: "billboards/spring-sale.jpg"), .billboard(name: "spring-sale.jpg"))
        XCTAssertEqual(MapWad.kind(of: "billboards/spring-sale.png"), .billboard(name: "spring-sale.png"))
        XCTAssertNil(MapWad.kind(of: "billboards/Spring.jpg"))
        XCTAssertNil(MapWad.kind(of: "billboards/spring.gif"))
        XCTAssertNil(MapWad.kind(of: "billboards/a/b.jpg"))
        // A baseline JPEG's start: SOI, an APP0, then SOF0 with height 384 and width 768.
        var jpeg: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00]
        jpeg += [0xFF, 0xC0, 0x00, 0x11, 0x08, 0x01, 0x80, 0x03, 0x00, 0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01]
        XCTAssertEqual(PictureHeader.size(Data(jpeg)).map { [$0.width, $0.height] }, [768, 384])
        XCTAssertNil(PictureHeader.size(Data([0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x02])))
        XCTAssertNil(MapTextureBudget.pictureProblem(width: 1024, height: 256))
        XCTAssertNotNil(MapTextureBudget.pictureProblem(width: 4096, height: 256))
        var budget = MapTextureBudget(limit: 768 * 384 * 4 + 10)
        XCTAssertEqual(try budget.admitPicture(Data(jpeg), name: "a.jpg").width, 768)
        XCTAssertThrowsError(try budget.admitPicture(Data(jpeg), name: "b.jpg"), "a second would take it over its budget")
    }
}
