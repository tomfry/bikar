import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// Junk, and almost-right files, at the OBJ reader and materials.json: a map's models come from strangers. Swift stops
/// the program on an out-of-range read or an overflow, so a reader that trusted an index or a count would crash these
/// tests; one that looped on a bad line would hang them. Every file read must also keep within its limits.
final class OBJFuzzTests: XCTestCase {
    private var rng = SeededRNG(seed: 0x0B1)

    private func pick(_ n: Int) -> Int { n <= 0 ? 0 : Int(rng.next() % UInt64(n)) }

    private func randomBytes(_ n: Int, text: Bool) -> [UInt8] {
        // Mostly what OBJ is made of, so the junk gets past the first word.
        let alphabet = Array("vtnfusemtlog#pivot0123456789.-+e/ \n\r\t".utf8)
        return (0..<n).map { _ in text ? alphabet[pick(alphabet.count)] : UInt8(truncatingIfNeeded: rng.next()) }
    }

    /// A valid sample, changed: bytes flipped, cut short, extended, a stretch replaced, a number made extreme or a
    /// line repeated.
    private func mutate(_ d: [UInt8]) -> [UInt8] {
        var out = d
        switch pick(7) {
        case 0:
            for _ in 0...pick(4) where !out.isEmpty { out[pick(out.count)] ^= UInt8(1 << pick(8)) }
        case 1:
            out = Array(out.prefix(pick(out.count + 1)))
        case 2:
            out += randomBytes(pick(80), text: pick(2) == 0)
        case 3:
            guard !out.isEmpty else { break }
            let at = pick(out.count), n = min(out.count - at, 1 + pick(12))
            out.replaceSubrange(at..<(at + n), with: randomBytes(n, text: pick(3) != 0))
        case 4:
            // Indices and numbers are what a reader trusts.
            let extremes = ["-1", "0", "99999999999", "-2147483649", "2147483648", "1e38", "-1e39", "nan", "inf", "0x1p9", "4294967296", "1/1/1/1"]
            let word = Array(extremes[pick(extremes.count)].utf8)
            if let at = (0..<out.count).filter({ out[$0] == 0x20 }).randomElement(using: &rng) {
                out.insert(contentsOf: word + [0x20], at: at + 1)
            }
        case 5:
            // A line copied many times over (limits on counts).
            let lines = out.split(separator: 0x0A, omittingEmptySubsequences: true)
            if let l = lines.randomElement(using: &rng) {
                for _ in 0..<(1 + pick(400)) { out += Array(l) + [0x0A] }
            }
        default:
            if !out.isEmpty { out[pick(out.count)] = [0, 0xFF, 0x7F, 0x80, 0x23, 0x2F, 0x0A][pick(7)] }
        }
        return out
    }

    private func samples() -> [[UInt8]] {
        var cube = ""
        for k in 0..<8 { cube += "v \(k & 1) \((k >> 1) & 1) \((k >> 2) & 1) 0.\(k) 0.5 1\n" }
        cube += "vt 0 0\nvt 1 0\nvt 1 1\nvn 0 1 0\nusemtl paint\nf 1/1/1 2/2/1 4/3/1 3/1/1\nf 5//1 6//1 8//1\nf -1 -2 -3 -4 -5 -6 -7 -8\n"
        cube += "o crank\n# pivot 0.5 0.5 0\nusemtl metal.001\nf 1/1 2/2 3/3\no rotor\nf 2 3 4\ng ignored\ns 1\nmtllib x.mtl\n"
        let brazier = """
        v -0.15 0 -0.15
        v  0.15 0 -0.15
        v  0.15 2 -0.15
        v -0.15 2 -0.15
        v -0.15 0  0.15
        v  0.15 0  0.15
        v  0.15 2  0.15
        v -0.15 2  0.15
        usemtl iron
        f 5 6 7 8
        f 2 1 4 3
        f 6 2 3 7
        f 1 5 8 4
        """
        return [Array(cube.utf8), Array(brazier.utf8), Array("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".utf8)]
    }

    /// Reads it; if it reads, every index is in range, every number finite, and the limits held.
    private func check(_ bytes: [UInt8], limits: OBJLimits) {
        guard let m = try? OBJModel.read(Data(bytes), limits: limits) else { return }
        XCTAssertLessThanOrEqual(m.triangles, limits.triangles)
        XCTAssertLessThanOrEqual(m.parts.count, limits.parts)
        XCTAssertLessThanOrEqual(Set(m.materials).count, limits.materials + 1)
        for p in m.parts {
            XCTAssertTrue(p.pivot.x.isFinite && p.pivot.y.isFinite && p.pivot.z.isFinite)
            for mesh in p.meshes {
                XCTAssertEqual(mesh.indices.count % 3, 0)
                XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.positions.count })
                XCTAssertTrue(mesh.colors.isEmpty || mesh.colors.count == mesh.positions.count)
                XCTAssertTrue(mesh.uvs.isEmpty || mesh.uvs.count == mesh.positions.count)
                XCTAssertEqual(mesh.normals.count, mesh.positions.count)
                XCTAssertTrue(mesh.positions.allSatisfy { abs($0.x) <= limits.coordinate && abs($0.y) <= limits.coordinate && abs($0.z) <= limits.coordinate })
                XCTAssertTrue(mesh.colors.allSatisfy { simd_reduce_min($0) >= 0 && simd_reduce_max($0) <= 1 })
                XCTAssertTrue(mesh.normals.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
            }
        }
    }

    func testTheReaderSurvivesJunk() {
        let small = OBJLimits(bytes: 64 << 10, triangles: 300, vertices: 500, lineBytes: 512, parts: 8, materials: 4, coordinate: 1000)
        let t0 = Date()
        for s in samples() {
            for _ in 0..<4000 {
                var d = mutate(s)
                if pick(3) == 0 { d = mutate(d) }
                check(d, limits: pick(2) == 0 ? small : .model)
            }
        }
        for _ in 0..<4000 { check(randomBytes(pick(2000), text: pick(4) != 0), limits: small) }
        // Nothing here takes long: the reader is one pass, whatever the file.
        XCTAssertLessThan(Date().timeIntervalSince(t0), 60)
    }

    /// Big files read in time, and stop at the limits rather than run on.
    func testBigFilesStopAtTheLimits() throws {
        var text = "v 0 0 0\nv 1 0 0\nv 0 1 0\n"
        text += String(repeating: "f 1 2 3\n", count: 60_000)
        let t0 = Date()
        XCTAssertThrowsError(try OBJModel.read(Data(text.utf8))) { XCTAssertEqual(($0 as? OBJError)?.message, "more than 50000 triangles") }
        XCTAssertThrowsError(try OBJModel.read(Data(String(repeating: "v 1 2 3\n", count: 260_000).utf8)))
        XCTAssertThrowsError(try OBJModel.read(Data(String(repeating: "f 1 2 3 4 5 6 7 8 9 10 11 12\n", count: 10).utf8)))
        // A line of nothing but spaces, and one long word.
        XCTAssertThrowsError(try OBJModel.read(Data((String(repeating: " ", count: 4000) + "\n").utf8)))
        XCTAssertThrowsError(try OBJModel.read(Data(("v " + String(repeating: "9", count: 4000) + " 0 0\n").utf8)))
        XCTAssertThrowsError(try OBJModel.read(Data(count: 17 << 20)))
        XCTAssertLessThan(Date().timeIntervalSince(t0), 20)
    }

    func testMaterialsSurviveJunk() {
        let good = Array("""
        { "materials": { "stone": { "texture": "stone.png", "color": "#ffffff", "roughness": 0.9 },
          "flame": { "color": "#ffb030", "glow": 2.0 }, "car/paint": { "doubleSided": true } } }
        """.utf8)
        for _ in 0..<20_000 {
            var d = good
            switch pick(4) {
            case 0: for _ in 0...pick(4) { d[pick(d.count)] = UInt8(truncatingIfNeeded: rng.next()) }
            case 1: d = Array(d.prefix(pick(d.count)))
            case 2: d.insert(contentsOf: Array("{\"a\":[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]}".utf8), at: pick(d.count))
            default: d.replaceSubrange(pick(d.count)..<d.count, with: randomBytes(pick(60), text: true))
            }
            if let m = try? ModelMaterials.read(Data(d)) {
                for x in m.materials.values {
                    XCTAssertTrue((0...4).contains(x.glow))
                    if let r = x.roughness { XCTAssertTrue((0...1).contains(r)) }
                }
            }
        }
        XCTAssertThrowsError(try ModelMaterials.read(Data(String(repeating: "[", count: 100_000).utf8)))
    }
}
