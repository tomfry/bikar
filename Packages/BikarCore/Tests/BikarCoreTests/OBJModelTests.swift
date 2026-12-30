import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// The OBJ reader (`OBJModel`) and materials.json (`ModelMaterials`) on handwritten files: everything AGENTS.md says
/// a model may hold, and the errors a maker sees for what it may not.
final class OBJModelTests: XCTestCase {
    private func read(_ text: String, limits: OBJLimits = .model) throws -> OBJModel {
        try OBJModel.read(Data(text.utf8), limits: limits)
    }

    private func error(_ text: String, limits: OBJLimits = .model) -> OBJError? {
        do { _ = try read(text, limits: limits); return nil } catch let e as OBJError { return e } catch { return nil }
    }

    /// AGENTS.md's own example: the brazier.
    func testTheBrazierFromAGENTSmd() throws {
        let m = try read("""
        # brazier: 0.3 m iron post, flame block on top
        v -0.15 0 -0.15
        v  0.15 0 -0.15
        v  0.15 2 -0.15
        v -0.15 2 -0.15
        v -0.15 0  0.15
        v  0.15 0  0.15
        v  0.15 2  0.15
        v -0.15 2  0.15
        v -0.25 2 -0.25
        v  0.25 2 -0.25
        v  0.25 2.4 -0.25
        v -0.25 2.4 -0.25
        v -0.25 2  0.25
        v  0.25 2  0.25
        v  0.25 2.4  0.25
        v -0.25 2.4  0.25
        usemtl iron
        f 5 6 7 8
        f 2 1 4 3
        f 6 2 3 7
        f 1 5 8 4
        usemtl flame
        f 13 14 15 16
        f 10 9 12 11
        f 14 10 11 15
        f 9 13 16 12
        f 16 15 11 12
        """)
        XCTAssertEqual(m.triangles, 18)
        XCTAssertEqual(m.parts.count, 1)
        XCTAssertNil(m.parts[0].name)
        XCTAssertEqual(m.materials, ["iron", "flame"])
        XCTAssertFalse(m.hasVertexColours)
        let b = m.bounds
        XCTAssertEqual(b.lo, SIMD3(-0.25, 0, -0.25))
        XCTAssertEqual(b.hi, SIMD3(0.25, 2.4, 0.25))
        // The iron's four quads share their corners: 8 vertices, 8 triangles.
        XCTAssertEqual(m.parts[0].meshes[0].positions.count, 8)
        XCTAssertEqual(m.parts[0].meshes[0].triangles, 8)
        XCTAssertFalse(m.parts[0].meshes[0].normalsFromFile)
        // Worked-out normals are unit length, and the post's front corners face out.
        for n in m.parts[0].meshes[0].normals { XCTAssertEqual(simd_length(n), 1, accuracy: 1e-5) }
    }

    func testCornersColoursNormalsAndTextureCoordinates() throws {
        let m = try read("""
        v 0 0 0 1 0 0
        v 1 0 0 0 1 0
        v 1 1 0 0 0 1
        v 0 1 0 0.5 0.5 0.5
        vt 0 0
        vt 1 0 0
        vt 1 1
        vt 0 1
        vn 0 0 2
        f 1/1/1 2/2/1 3/3/1 4/4/1
        f -4//1 -2//1 -1//1
        f 1/1 3/3 4/4
        """)
        XCTAssertEqual(m.triangles, 4)
        XCTAssertTrue(m.hasVertexColours)
        let mesh = m.parts[0].meshes[0]
        // sRGB in the file, linear out: 0.5 is about 0.214.
        let grey = try XCTUnwrap(mesh.colors.first { abs($0.x - $0.y) < 1e-6 && $0.x > 0.1 && $0.x < 0.3 })
        XCTAssertEqual(grey.x, 0.214, accuracy: 0.001)
        XCTAssertTrue(mesh.colors.contains(SIMD3(1, 0, 0)))
        // A normal given is made unit length.
        XCTAssertTrue(mesh.normals.contains(SIMD3(0, 0, 1)))
        // Some corners had no vn: worked out for those.
        XCTAssertFalse(mesh.normalsFromFile)
        XCTAssertEqual(mesh.uvs.count, mesh.positions.count)
        XCTAssertTrue(mesh.uvs.contains(SIMD2(1, 1)))
    }

    func testEightCornersFanAndNineDont() throws {
        var text = ""
        for k in 0..<9 {
            let a = Float(k) / 9 * 2 * .pi
            text += "v \(cos(a)) 0 \(sin(a))\n"
        }
        XCTAssertEqual(try read(text + "f 1 2 3 4 5 6 7 8\n").triangles, 6)
        XCTAssertEqual(error(text + "f 1 2 3 4 5 6 7 8 9\n")?.message, "a face has 3 to 8 corners, not 9")
        XCTAssertEqual(error(text + "f 1 2\n")?.line, 10)
    }

    func testPartsAndPivots() throws {
        let m = try read("""
        # a frame with a crank that turns about its own middle
        v 0 0 0
        v 1 0 0
        v 0 1 0
        f 1 2 3
        o crank
        # pivot 0.5 0.3 -0.25
        v -0.1 0 0
        v 0.1 0 0
        v 0 0.2 0
        usemtl metal
        f 4 5 6
        o rotor
        # a turbine's blades; this comment isn't a pivot
        # pivot 0 10 0
        v 0 0 0
        v 0 0 1
        v 0 1 0
        f 7 8 9
        o rotor
        f 7 9 8
        """)
        XCTAssertEqual(m.parts.map(\.name), [nil, "crank", "rotor", "rotor"])
        XCTAssertEqual(m.parts[1].pivot, SIMD3(0.5, 0.3, -0.25))
        XCTAssertEqual(m.parts[2].pivot, SIMD3(0, 10, 0))
        XCTAssertEqual(m.parts[3].pivot, .zero)
        // The material carries on past an o.
        XCTAssertEqual(m.parts[2].meshes[0].material, "metal")
        XCTAssertEqual(m.parts[0].meshes[0].material, "")
        // The model's extent counts each part at its pivot.
        XCTAssertEqual(m.bounds.hi.y, 11)
        XCTAssertEqual(m.bounds.lo.x, 0)
        XCTAssertTrue(OBJModel.movingParts.contains("crank"))
    }

    func testIgnoredAndWhatsAnError() throws {
        let ok = try read("""
        mtllib model.mtl
        g group one
        s off
        l 1 2
        v 0 0 0 # a corner
        v 1 0 0
        v 0 1 0\r
        s 1
        f 1 2 3
        """)
        XCTAssertEqual(ok.triangles, 1)
        XCTAssertEqual(ok.warnings, ["\"l\" lines were ignored"])
        XCTAssertEqual(error("v 0 0\nf 1 1 1")?.message, "v takes x y z, or x y z r g b")
        XCTAssertEqual(error("v 0 0 0 255 0 0\n")?.message, "vertex colours are 0–1 (sRGB), not 255.0")
        XCTAssertEqual(error("v nan 0 0\n")?.message, "\"nan\" isn't a number")
        XCTAssertEqual(error("v inf 0 0\n")?.message, "\"inf\" isn't a number")
        XCTAssertEqual(error("v 1e39 0 0\n")?.message, "\"1e39\" isn't a number")
        XCTAssertEqual(error("v 200000 0 0\n")?.message, "200000.0 is further than 100000 m from the origin")
        XCTAssertNotNil(error("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 4\n"), "a face beyond the vertices")
        XCTAssertNotNil(error("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 0\n"), "vertex 0")
        XCTAssertNotNil(error("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 -4\n"), "before the first")
        XCTAssertNotNil(error("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 99999999999\n"), "a huge index")
        XCTAssertNotNil(error("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1/2 2/2 3/2\n"), "a texture coordinate that isn't there")
        XCTAssertNotNil(error("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1/// 2 3\n"))
        XCTAssertEqual(error("usemtl two words\n")?.message, "usemtl takes one name: 1–64 of A–Z a–z 0–9 _ - .")
        XCTAssertEqual(error("o ../../etc\n")?.message, "o takes one name: 1–64 of A–Z a–z 0–9 _ - .")
        XCTAssertEqual(error("o crank\n# pivot 1 2\n")?.message, "# pivot takes x y z")
        XCTAssertEqual(error("# nothing\n")?.message, "the model has no faces")
        XCTAssertEqual(error("")?.message, "the model has no faces")
    }

    func testLimits() throws {
        let tri = "v 0 0 0\nv 1 0 0\nv 0 1 0\n"
        let many = tri + String(repeating: "f 1 2 3\n", count: 11)
        XCTAssertEqual(try read(many, limits: OBJLimits(triangles: 11)).triangles, 11)
        XCTAssertEqual(error(many, limits: OBJLimits(triangles: 10))?.message, "more than 10 triangles")
        XCTAssertEqual(error(String(repeating: "v 0 0 0\n", count: 6), limits: OBJLimits(vertices: 5))?.message, "more than 5 vertices")
        XCTAssertEqual(error(tri + "f 1 2 3\n", limits: OBJLimits(bytes: 10))?.line, 0)
        XCTAssertEqual(error("# " + String(repeating: "x", count: 5000))?.message, "the line is longer than 4096 bytes")
        var mats = tri
        for k in 0..<4 { mats += "usemtl m\(k)\nf 1 2 3\n" }
        XCTAssertEqual(error(mats, limits: OBJLimits(materials: 3))?.message, "more than 3 materials")
        XCTAssertEqual(error(tri + "o a\no b\no c\nf 1 2 3\n", limits: OBJLimits(parts: 3))?.message, "more than 3 parts")
        XCTAssertEqual(OBJLimits.far.triangles, 5_000)
    }

    /// What the writer writes, the reader reads back: parts, pivots, materials, colours and triangles.
    func testWriterRoundTrip() throws {
        let m = try read("""
        v 0 0 0 0.2 0.4 0.6
        v 1 0 0 0.2 0.4 0.6
        v 0 1 0 1 1 1
        usemtl paint
        f 1 2 3
        o flag
        # pivot 0 2.5 0
        v 0 0 0 1 0 0
        v 0.9 0 0 1 0 0
        v 0 -0.55 0 1 0 0
        v 0.9 -0.55 0 1 0 0
        usemtl clothes-flag
        f 6 7 4
        f 7 5 4
        """)
        for precision in [OBJWriter.Precision.exact, .decimals(4)] {
            let back = try OBJModel.read(Data(OBJWriter.write(m, header: ["round trip"], precision: precision).utf8))
            XCTAssertEqual(back.triangles, m.triangles)
            XCTAssertEqual(back.parts.map(\.name), m.parts.map(\.name))
            XCTAssertEqual(back.parts.map(\.pivot), m.parts.map(\.pivot))
            XCTAssertEqual(back.materials, m.materials)
            for (a, b) in zip(m.parts.flatMap(\.meshes), back.parts.flatMap(\.meshes)) {
                XCTAssertEqual(a.positions, b.positions)
                XCTAssertEqual(a.indices, b.indices)
                for (x, y) in zip(a.colors, b.colors) { XCTAssertEqual(simd_distance(x, y), 0, accuracy: 2e-4) }
            }
        }
        // Exact precision gives back every bit.
        let odd = OBJModel(parts: [OBJModel.Part(name: "arm-left", pivot: SIMD3(0.1234567, -1.0e-7, 3.3333333),
                                                 meshes: [OBJModel.Mesh(material: "skin", positions: [SIMD3(0.70710677, 1.0 / 3, -2.0e-6), .zero, SIMD3(1, 1, 1)],
                                                                        indices: [0, 1, 2])])])
        let exact = try OBJModel.read(Data(OBJWriter.write(odd, precision: .exact).utf8))
        XCTAssertEqual(exact.parts[0].pivot, odd.parts[0].pivot)
        XCTAssertEqual(exact.parts[0].meshes[0].positions, odd.parts[0].meshes[0].positions)
        XCTAssertEqual(OBJWriter.fixed(-0.06250001, 4), "-0.0625")
        XCTAssertEqual(OBJWriter.fixed(3, 4), "3")
        XCTAssertEqual(OBJWriter.fixed(-0.00001, 4), "0")
    }

    // MARK: materials.json

    func testMetalIsReadAndWritten() throws {
        let m = try ModelMaterials.read(Data(#"{ "materials": { "chrome": { "roughness": 0.15, "metal": true }, "paint": { "roughness": 0.15 } } }"#.utf8))
        XCTAssertEqual(m.material("chrome")?.metal, true)
        XCTAssertEqual(m.material("paint")?.metal, false)
        XCTAssertEqual(try ModelMaterials.read(m.encoded()), m)
        XCTAssertThrowsError(try ModelMaterials.read(Data(#"{ "materials": { "chrome": { "metal": 1 } } }"#.utf8)))
    }

    func testMaterialsFromAGENTSmd() throws {
        let m = try ModelMaterials.read(Data("""
        { "materials": {
            "stone":   { "texture": "stone.png", "color": "#ffffff", "roughness": 0.9 },
            "iron":    { "color": "#3a3a40", "roughness": 0.4 },
            "flame":   { "color": "#ffb030", "glow": 2.0 },
            "banner":  { "texture": "banner.png", "doubleSided": true },
            "paint":   { "color": "#C8322E" },
            "pickup/paint": { "color": "#2e5a8a" },
            "plain":   {}
        } }
        """.utf8))
        XCTAssertEqual(m.materials.count, 7)
        XCTAssertEqual(m.material("stone")?.texture, "stone.png")
        XCTAssertEqual(m.material("flame")?.glow, 2)
        XCTAssertEqual(m.material("banner")?.doubleSided, true)
        XCTAssertEqual(m.material("iron")?.color, Atmosphere.lin(0x3A3A40))
        XCTAssertEqual(m.material("paint")?.hex, "#c8322e")
        // A model's own entry comes first; others share the folder's.
        XCTAssertEqual(m.material("paint", model: "pickup")?.hex, "#2e5a8a")
        XCTAssertEqual(m.material("paint", model: "tractor")?.hex, "#c8322e")
        XCTAssertNil(m.material("plain")?.color)
        XCTAssertNil(m.material("missing"))
        // Written and read again, the same.
        XCTAssertEqual(try ModelMaterials.read(m.encoded()), m)
    }

    func testTints() {
        for t in ["kit", "accent", "skin", "hair", "clothes", "paint", "clothes-legs", "skin-hand", "paint-sail"] {
            XCTAssertTrue(ModelMaterials.isTint(t), t)
        }
        for t in ["shirt", "clothes-", "paints", "glow", "", "-paint", "kitchen"] { XCTAssertFalse(ModelMaterials.isTint(t), t) }
    }

    func testMaterialErrors() {
        func message(_ s: String) -> String? {
            do { _ = try ModelMaterials.read(Data(s.utf8)); return nil } catch { return "\(error)" }
        }
        XCTAssertNotNil(message("{}"))
        XCTAssertNotNil(message("{ \"materials\": [] }"))
        XCTAssertNotNil(message("{ \"materials\": {}, \"extra\": 1 }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"colour\": \"#ffffff\" } } }"), "unknown field")
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"color\": \"red\" } } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"color\": \"#ff00zz\" } } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"glow\": 5 } } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"roughness\": -1 } } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"texture\": \"../secret.png\" } } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": { \"texture\": \"pic.jpg\" } } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a b\": {} } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a/b/c\": {} } }"))
        XCTAssertNotNil(message("{ \"materials\": { \"a\": {}, \"a\": {} } }"), "duplicate keys")
        XCTAssertNil(message("{ \"materials\": { \"car/paint\": {} } }"))
    }
}
