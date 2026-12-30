import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// Projected textures on models (materials.json's `"project": "box"`, docs/textures.md): how materials.json says them,
/// the errors a maker sees, and where `BoxProjection` lays a picture on a model's faces.
final class ProjectedTextureTests: XCTestCase {
    private func read(_ json: String) throws -> ModelMaterials { try ModelMaterials.read(Data(json.utf8)) }

    private func message(_ material: String) -> String? {
        do { _ = try read("{ \"materials\": { \"rail\": \(material) } }"); return nil } catch { return "\(error)" }
    }

    // MARK: materials.json

    func testEveryFieldReads() throws {
        let m = try read("""
        { "materials": {
            "rail": { "texture": "base:timber.png", "normal": "base:timber-n.png", "project": "box", "tile": [0.6, 2.4],
                      "grain": "z", "rotate": 90, "contrast": 0.8, "bump": 1.5, "color": "#8a6a4a" },
            "wall": { "texture": "stone.png", "project": "box", "tile": 1.8, "own": true },
            "plank": { "texture": "plank.png" } } }
        """)
        let rail = try XCTUnwrap(m.materials["rail"]?.project)
        XCTAssertEqual(rail.tile, SIMD2(0.6, 2.4))
        XCTAssertEqual(rail.grain, .z)
        XCTAssertEqual(rail.rotate, 90)
        XCTAssertEqual(rail.contrast, 0.8)
        XCTAssertEqual(rail.normal, "base:timber-n.png")
        XCTAssertEqual(rail.bump, 1.5)
        XCTAssertFalse(rail.own)
        XCTAssertEqual(m.materials["rail"]?.texture, "base:timber.png")
        let wall = try XCTUnwrap(m.materials["wall"]?.project)
        XCTAssertEqual(wall.tile, SIMD2(1.8, 1.8), "one number is both ways")
        XCTAssertEqual(wall.grain, .y, "the default grain runs up")
        XCTAssertEqual(wall.rotate, 0)
        XCTAssertEqual(wall.contrast, 1)
        XCTAssertTrue(wall.own)
        XCTAssertNil(wall.normal)
        XCTAssertNil(m.materials["plank"]?.project, "a texture without project keeps the file's vt")
    }

    /// A world projection (a tree's bark, the ground's rocks, the crowd's clothes): laid as it's drawn, so it has a size,
    /// a strength, bumps and its own colours, but no model's axis to turn it by.
    func testAWorldProjectionReadsAndWritesBack() throws {
        let m = try read("""
        { "materials": {
            "pine/sway": { "texture": "base:bark.png", "normal": "base:bark-n.png", "project": "world", "tile": [0.9, 1.8],
                           "contrast": 0.9, "bump": 1.2 },
            "rock": { "texture": "base:rock.png", "project": "world", "tile": 2, "own": true } } }
        """)
        let bark = try XCTUnwrap(m.materials["pine/sway"]?.project)
        XCTAssertEqual(bark.space, .world)
        XCTAssertEqual(bark.tile, SIMD2(0.9, 1.8))
        XCTAssertEqual(bark.contrast, 0.9)
        XCTAssertEqual(bark.normal, "base:bark-n.png")
        XCTAssertEqual(bark.bump, 1.2)
        XCTAssertEqual(m.materials["rock"]?.project?.space, .world)
        XCTAssertEqual(m.materials["rock"]?.project?.own, true)
        XCTAssertEqual(try ModelMaterials.read(m.encoded()), m)
        XCTAssertTrue(String(decoding: m.encoded(), as: UTF8.self).contains("\"rock\": { \"texture\": \"base:rock.png\", \"project\": \"world\", \"tile\": 2, \"own\": true }"))
        XCTAssertEqual(try XCTUnwrap(read("{ \"materials\": { \"a\": { \"texture\": \"a.png\", \"project\": \"box\" } } }").materials["a"]?.project).space, .box)
        XCTAssertEqual(message("{ \"texture\": \"a.png\", \"project\": \"world\", \"grain\": \"z\" }").map { $0.contains("goes with") }, true)
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"world\", \"rotate\": 90 }"))
        XCTAssertNotNil(message("{ \"project\": \"world\" }"), "a world projection needs a texture too")
    }

    /// A library's world looks, each once, in the order of their materials' names: the places a ride gives them.
    func testWorldLooksAreEachOnceInTheOrderOfTheirMaterials() throws {
        let m = try read("""
        { "materials": {
            "b/sway": { "texture": "base:bark.png", "project": "world", "tile": 1 },
            "a/sway": { "texture": "base:bark.png", "project": "world", "tile": 1 },
            "c": { "texture": "base:rock.png", "project": "world", "tile": 2, "color": "#808080" },
            "d": { "texture": "base:rock.png", "project": "box", "tile": 2 } } }
        """)
        XCTAssertEqual(m.worldLooks.map(\.texture), ["base:bark.png", "base:rock.png"], "a/sway and b/sway share a look")
        XCTAssertEqual(m.worldLook(try XCTUnwrap(m.materials["b/sway"])), 0)
        XCTAssertEqual(m.worldLook(try XCTUnwrap(m.materials["c"])), 1)
        XCTAssertNil(m.worldLook(try XCTUnwrap(m.materials["d"])), "a box projection has no place")
    }

    func testTheDefaultsAreATileOfAMetreAndNoTurn() throws {
        let p = try XCTUnwrap(read("{ \"materials\": { \"a\": { \"texture\": \"a.png\", \"project\": \"box\" } } }").materials["a"]?.project)
        XCTAssertEqual(p, ModelMaterials.Projection())
        XCTAssertEqual(p.tile, SIMD2(1, 1))
    }

    func testWhatsWrittenReadsBack() throws {
        let m = try read("""
        { "materials": {
            "rail": { "texture": "base:timber.png", "normal": "base:timber-n.png", "project": "box", "tile": [0.6, 2.4],
                      "grain": "z", "rotate": -45, "contrast": 0.8, "bump": 0.5, "color": "#8a6a4a" },
            "wall": { "texture": "stone.png", "project": "box", "own": true },
            "iron": { "color": "#3a3a40" } } }
        """)
        XCTAssertEqual(try ModelMaterials.read(m.encoded()), m)
        let text = String(decoding: m.encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"wall\": { \"texture\": \"stone.png\", \"project\": \"box\", \"tile\": 1, \"own\": true }"), text)
    }

    /// Bikar's own materials.json is written as `encoded` writes it, so Bikar Models' panel changes only the lines it
    /// means to.
    func testBasesMaterialsAreWrittenTheWayEncodedWritesThem() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")
        let data = try Data(contentsOf: BaseFolder.book("materials.json", in: url))
        XCTAssertEqual(String(decoding: try ModelMaterials.read(data).encoded(), as: UTF8.self), String(decoding: data, as: UTF8.self))
    }

    func testMistakesAreErrorsThatSayWhere() {
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"sphere\" }"))
        XCTAssertEqual(message("{ \"project\": \"box\" }").map { $0.contains("needs a texture") }, true)
        XCTAssertEqual(message("{ \"texture\": \"a.png\", \"tile\": 2 }").map { $0.contains("materials.rail.tile") }, true, "tile without project")
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"grain\": \"z\" }"), "grain without project")
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"normal\": \"a-n.png\" }"), "a normal map without project")
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"tile\": 0 }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"tile\": [1, 101] }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"tile\": [1, 2, 3] }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"tile\": \"1m\" }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"grain\": \"w\" }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"rotate\": 400 }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"contrast\": 4 }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"bump\": 1 }"), "bump without a normal map")
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"normal\": \"a-n.png\", \"bump\": 9 }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"normal\": \"n.jpg\" }"))
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"own\": true, \"color\": \"#ffffff\" }"), "own and color")
        XCTAssertNotNil(message("{ \"texture\": \"a.png\", \"project\": \"box\", \"build\": { \"wall\": \"brick\", \"roof\": \"slate\" } }"))
        XCTAssertNotNil(message("{ \"texture\": \"base:\" }"))
        XCTAssertNotNil(message("{ \"texture\": \"other:a.png\" }"), "only Bikar's own go by a prefix")
        XCTAssertNil(message("{ \"texture\": \"base:timber.png\" }"), "Bikar's own textures, with vt too")
    }

    // MARK: Where the picture falls

    private let unit = ModelMaterials.Projection()

    /// Two triangles of a square in the plane of `side`, facing out along it (counter-clockwise seen from outside).
    private func square(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>) -> ([SIMD3<Float>], [UInt32]) {
        ([a, b, c, d], [0, 1, 2, 0, 2, 3])
    }

    func testEachFaceTakesTheSideItFacesMost() {
        XCTAssertEqual(BoxProjection.side(SIMD3(0, 1, 0)), .init(axis: 1, sign: 1))
        XCTAssertEqual(BoxProjection.side(SIMD3(0.1, -0.9, 0.2)), .init(axis: 1, sign: -1))
        XCTAssertEqual(BoxProjection.side(SIMD3(-0.8, 0.5, 0.3)), .init(axis: 0, sign: -1))
        XCTAssertEqual(BoxProjection.side(SIMD3(0.2, 0.3, 0.9)), .init(axis: 2, sign: 1))
        XCTAssertEqual(BoxProjection.side(.zero), .init(axis: 1, sign: 1), "a face with no area lies flat")
    }

    func testThePictureIsNeverMirrored() {
        for axis in 0..<3 {
            for sign: Float in [1, -1] {
                for grain in ModelMaterials.Projection.Axis.allCases {
                    let side = BoxProjection.Side(axis: axis, sign: sign)
                    let f = BoxProjection.frame(side, grain: grain)
                    XCTAssertEqual(simd_cross(f.right, f.up), side.normal, "\(side) \(grain)")
                    XCTAssertEqual(simd_dot(f.right, f.up), 0)
                }
            }
        }
    }

    /// A wall facing south: a metre a copy, its picture's top up the wall and its right to the east (as you face it).
    func testAnUprightFaceTakesThePictureUpright() {
        let (p, i) = square(SIMD3(0, 0, 0), SIMD3(2, 0, 0), SIMD3(2, 1, 0), SIMD3(0, 1, 0))
        let laid = BoxProjection.apply(positions: p, indices: i, unit)
        XCTAssertEqual(laid.source, [0, 1, 2, 3], "a flat face shares its corners")
        XCTAssertEqual(laid.uvs, [SIMD2(0, 0), SIMD2(2, 0), SIMD2(2, -1), SIMD2(0, -1)], "u east, v down the picture as it goes up")
    }

    /// Planks along a fence that runs north to south: on its side the picture's height runs along z, at its real size.
    func testGrainTurnsThePictureAlongTheModel() {
        var p = unit
        p.grain = .z
        p.tile = SIMD2(0.25, 2)
        // The fence's east side: its normal +x.
        let (q, i) = square(SIMD3(0, 0, 0), SIMD3(0, 0, -4), SIMD3(0, 1, -4), SIMD3(0, 1, 0))
        let laid = BoxProjection.apply(positions: q, indices: i, p)
        // Along it (north, −z) is up the picture: v falls by one copy every 2 m; across is up and down the fence.
        XCTAssertEqual(laid.uvs[1].y - laid.uvs[0].y, -2, accuracy: 1e-5)
        XCTAssertEqual(laid.uvs[1].x - laid.uvs[0].x, 0, accuracy: 1e-5)
        XCTAssertEqual(abs(laid.uvs[3].x - laid.uvs[0].x), 4, accuracy: 1e-5, "a metre up the fence is four copies across")
        // Its end (facing north, along the grain) can't hold the grain: the picture stands upright there.
        let end = BoxProjection.frame(.init(axis: 2, sign: -1), grain: .z)
        XCTAssertEqual(end.up, SIMD3(0, 1, 0))
    }

    func testTheTopTakesThePictureWithItsTopToTheNorth() {
        let (q, i) = square(SIMD3(0, 1, 0), SIMD3(1, 1, 0), SIMD3(1, 1, -1), SIMD3(0, 1, -1))
        let laid = BoxProjection.apply(positions: q, indices: i, unit)
        XCTAssertEqual(laid.uvs, [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, -1), SIMD2(0, -1)])
    }

    func testRotateTurnsThePictureAnticlockwise() {
        var p = unit
        p.rotate = 90
        let (q, i) = square(SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0))
        let laid = BoxProjection.apply(positions: q, indices: i, p)
        // A step up the face is a step to the picture's right (u): the picture's right edge now at the top.
        XCTAssertEqual(laid.uvs[3].x - laid.uvs[0].x, 1, accuracy: 1e-5)
        XCTAssertEqual(laid.uvs[3].y - laid.uvs[0].y, 0, accuracy: 1e-5)
    }

    /// A box's corner is shared by three sides: each side takes a corner of its own, so none smears another's picture.
    func testACornerSharedBySidesIsSplit() {
        // A unit cube's eight corners, its six sides counter-clockwise from outside.
        let p: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                 SIMD3(0, 0, -1), SIMD3(1, 0, -1), SIMD3(1, 1, -1), SIMD3(0, 1, -1)]
        let quads: [[UInt32]] = [[0, 1, 2, 3], [5, 4, 7, 6], [1, 5, 6, 2], [4, 0, 3, 7], [3, 2, 6, 7], [4, 5, 1, 0]]
        let indices = quads.flatMap { [$0[0], $0[1], $0[2], $0[0], $0[2], $0[3]] }
        let laid = BoxProjection.apply(positions: p, indices: indices, unit)
        XCTAssertEqual(laid.source.count, 24, "four corners a side")
        XCTAssertEqual(laid.indices.count, indices.count)
        for t in stride(from: 0, to: laid.indices.count, by: 3) {
            let a = p[laid.source[Int(laid.indices[t])]], b = p[laid.source[Int(laid.indices[t + 1])]], c = p[laid.source[Int(laid.indices[t + 2])]]
            XCTAssertEqual(simd_cross(b - a, c - a), simd_cross(p[Int(indices[t + 1])] - p[Int(indices[t])], p[Int(indices[t + 2])] - p[Int(indices[t])]),
                           "the triangles keep their corners and their winding")
        }
    }

    /// Whether the picture reads unmirrored on each triangle as it's seen from outside (`centre` is inside): with the
    /// corners taken counter-clockwise from outside, they run counter-clockwise on the picture too (u right, v down).
    private func readsUnmirrored(_ p: [SIMD3<Float>], _ laid: (source: [Int], uvs: [SIMD2<Float>], indices: [UInt32]),
                                 centre: SIMD3<Float>, _ what: String) {
        for t in stride(from: 0, to: laid.indices.count, by: 3) {
            var k = [Int(laid.indices[t]), Int(laid.indices[t + 1]), Int(laid.indices[t + 2])]
            let a = p[laid.source[k[0]]], b = p[laid.source[k[1]]], c = p[laid.source[k[2]]]
            if simd_dot(simd_cross(b - a, c - a), (a + b + c) / 3 - centre) < 0 { k.swapAt(1, 2) }
            let u0 = laid.uvs[k[0]], u1 = laid.uvs[k[1]], u2 = laid.uvs[k[2]]
            // On the picture, up is −v.
            let area = (u1.x - u0.x) * -(u2.y - u0.y) - -(u1.y - u0.y) * (u2.x - u0.x)
            XCTAssertGreaterThan(area, 0, "\(what): triangle \(t / 3) is mirrored")
        }
    }

    /// Bikar's bakes wind their faces clockwise; a map's models, as AGENTS.md asks, counter-clockwise. A box wound
    /// either way reads the right way round on every side (the checker's dark half on the right, its arrows up), whether
    /// the model's winding is passed or not: a closed piece's volume says which way is out.
    func testThePictureReadsTheRightWayRoundWhicheverWayTheFacesAreWound() {
        let p: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                 SIMD3(0, 0, -1), SIMD3(1, 0, -1), SIMD3(1, 1, -1), SIMD3(0, 1, -1)]
        let quads: [[UInt32]] = [[0, 1, 2, 3], [5, 4, 7, 6], [1, 5, 6, 2], [4, 0, 3, 7], [3, 2, 6, 7], [4, 5, 1, 0]]
        let anticlockwise = quads.flatMap { [$0[0], $0[1], $0[2], $0[0], $0[2], $0[3]] }
        let clockwise = quads.flatMap { [$0[0], $0[2], $0[1], $0[0], $0[3], $0[2]] }
        XCTAssertEqual(BoxProjection.winding([(p, anticlockwise)]), 1)
        XCTAssertEqual(BoxProjection.winding([(p, clockwise)]), -1)
        let centre = SIMD3<Float>(0.5, 0.5, -0.5)
        for grain in ModelMaterials.Projection.Axis.allCases {
            var proj = unit
            proj.grain = grain
            for (name, indices) in [("anticlockwise", anticlockwise), ("clockwise", clockwise)] {
                for wound: Float in [1, -1, BoxProjection.winding([(p, indices)])] {
                    readsUnmirrored(p, BoxProjection.apply(positions: p, indices: indices, wound: wound, proj), centre: centre,
                                    "\(name), grain \(grain), wound \(wound)")
                }
            }
        }
        // Both windings lay the same picture on each side.
        let a = BoxProjection.apply(positions: p, indices: anticlockwise, unit)
        let c = BoxProjection.apply(positions: p, indices: clockwise, wound: -1, unit)
        XCTAssertEqual(Set(a.uvs.map { [$0.x, $0.y] }), Set(c.uvs.map { [$0.x, $0.y] }))
    }

    /// A face on its own (no closed piece to read) takes its outside from the file's normals where it gave them, and
    /// from the model's winding where it didn't.
    func testALoneFaceTakesItsOutsideFromItsNormalsOrTheModel() {
        // A wall facing south (+z), wound clockwise as seen from the south.
        let p: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(0, 1, 0), SIMD3(2, 1, 0), SIMD3(2, 0, 0)]
        let i: [UInt32] = [0, 1, 2, 0, 2, 3]
        let south = [SIMD3<Float>](repeating: SIMD3(0, 0, 1), count: 4)
        let centre = SIMD3<Float>(1, 0.5, -1)
        readsUnmirrored(p, BoxProjection.apply(positions: p, indices: i, normals: south, unit), centre: centre, "by its normals")
        readsUnmirrored(p, BoxProjection.apply(positions: p, indices: i, wound: -1, unit), centre: centre, "by the model's winding")
        // Its picture's right is to the east, as you face it.
        let laid = BoxProjection.apply(positions: p, indices: i, normals: south, unit)
        XCTAssertEqual(laid.uvs[laid.source.firstIndex(of: 3)!].x - laid.uvs[laid.source.firstIndex(of: 0)!].x, 2, accuracy: 1e-5)
    }

    /// A part's faces are laid in the model's frame (its pivot added), so a door's picture lines up with its frame's.
    func testAPartIsLaidWhereItStandsInTheModel() {
        let (q, i) = square(SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0))
        let laid = BoxProjection.apply(positions: q, indices: i, offset: SIMD3(0.5, 0, 0), unit)
        XCTAssertEqual(laid.uvs[0], SIMD2(0.5, 0))
    }

    // MARK: The map check

    func testTheMapCheckFindsTheTexturesAProjectedMaterialNames() throws {
        func issues(_ materials: String) throws -> [MapIssue] {
            var files = try MapWadTests.sample().files
            files["materials.json"] = Data(materials.utf8)
            return MapValidation.check(wad: MapWad(files: files)).issues.filter { $0.path.hasPrefix("materials.json") }
        }
        XCTAssertEqual(try issues("{ \"materials\": { \"rail\": { \"texture\": \"base:timber.png\", \"normal\": \"base:timber-n.png\", \"project\": \"box\" } } }"), [],
                       "Bikar's own textures go by base:")
        let missing = try issues("{ \"materials\": { \"rail\": { \"texture\": \"base:timber.png\", \"normal\": \"rail-n.png\", \"project\": \"box\" } } }")
        XCTAssertEqual(missing.map(\.path), ["materials.json rail.normal"])
        let swaying = try issues("{ \"materials\": { \"sway\": { \"texture\": \"base:bark.png\", \"project\": \"box\" } } }")
        XCTAssertEqual(swaying.map(\.path), ["materials.json sway.project"])
        XCTAssertFalse(swaying[0].isError)
    }
}
