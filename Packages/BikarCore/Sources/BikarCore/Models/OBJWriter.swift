import Foundation
#if canImport(simd)
import simd
#endif

/// Writes a model as OBJ text that `OBJModel.read` reads back to the same parts, materials and triangles: each part
/// as `o name` with its `# pivot`, its vertices (with colours, sRGB, where the model has them), then its faces by
/// material (texture coordinates with their third number where a mesh has `sway` weights, and normals where they came
/// from the model, not worked out). Used by the exporters (the code-built models, the Blender-made ones) and the tests.
///
/// In OBJ a `usemtl` carries on until the next one, past an `o`: so only the first part's first mesh may have no
/// material ("" after a named one would read back in that one). Give every other mesh a name.
public enum OBJWriter {
    /// How positions are written: `exact` round-trips every Float; `decimals(n)` rounds to n places (4 is a tenth of a
    /// millimetre, and a much smaller file).
    public enum Precision: Sendable { case exact, decimals(Int) }

    public static func write(_ model: OBJModel, header: [String] = [], precision: Precision = .decimals(4)) -> String {
        var out = ""
        out.reserveCapacity(model.triangles * 120)
        for line in header { out += "# " + line + "\n" }
        let colours = model.hasVertexColours
        var base: UInt32 = 1, baseUV: UInt32 = 1, baseN: UInt32 = 1
        func number(_ x: Float) -> String {
            switch precision {
            case .exact: return x == 0 ? "0" : "\(x)"
            case .decimals(let n): return fixed(x, n)
            }
        }
        for part in model.parts {
            if let name = part.name {
                out += "o \(name)\n"
                if part.pivot != .zero { out += "# pivot \(number(part.pivot.x)) \(number(part.pivot.y)) \(number(part.pivot.z))\n" }
            }
            for mesh in part.meshes {
                for (i, p) in mesh.positions.enumerated() {
                    out += "v \(number(p.x)) \(number(p.y)) \(number(p.z))"
                    if colours {
                        let c = i < mesh.colors.count ? srgb(mesh.colors[i]) : .one
                        out += " \(fixed(c.x, 4)) \(fixed(c.y, 4)) \(fixed(c.z, 4))"
                    }
                    out += "\n"
                }
                let uv = mesh.uvs.count == mesh.positions.count
                if uv {
                    // Texture coordinates to five places (a 1024 px texture's fiftieth of a texel), or exact.
                    func n(_ x: Float) -> String { if case .exact = precision { return number(x) } else { return fixed(x, 5) } }
                    let w = mesh.sway.count == mesh.uvs.count
                    for (i, t) in mesh.uvs.enumerated() {
                        out += "vt \(n(t.x)) \(n(t.y))" + (w ? " \(n(mesh.sway[i]))\n" : "\n")
                    }
                }
                let normals = mesh.normalsFromFile && mesh.normals.count == mesh.positions.count
                if normals { for n in mesh.normals { out += "vn \(fixed(n.x, 5)) \(fixed(n.y, 5)) \(fixed(n.z, 5))\n" } }
                if !mesh.material.isEmpty { out += "usemtl \(mesh.material)\n" }
                for t in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    out += "f"
                    for k in 0..<3 {
                        let i = mesh.indices[t + k]
                        out += " \(base + i)"
                        if uv && normals { out += "/\(baseUV + i)/\(baseN + i)" } else if uv { out += "/\(baseUV + i)" } else if normals { out += "//\(baseN + i)" }
                    }
                    out += "\n"
                }
                base += UInt32(mesh.positions.count)
                if uv { baseUV += UInt32(mesh.uvs.count) }
                if normals { baseN += UInt32(mesh.normals.count) }
            }
        }
        return out
    }

    /// Linear to sRGB, 0–1.
    public static func srgb(_ c: SIMD3<Float>) -> SIMD3<Float> {
        func f(_ x: Float) -> Float {
            let v = min(max(x, 0), 1)
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return SIMD3(f(c.x), f(c.y), f(c.z))
    }

    /// `#rrggbb` for a linear colour.
    public static func hex(_ c: SIMD3<Float>) -> String {
        let s = srgb(c)
        func b(_ x: Float) -> Int { Int((x * 255).rounded()) }
        return String(format: "#%02x%02x%02x", b(s.x), b(s.y), b(s.z))
    }

    /// `x` to `places` decimals, without trailing zeros ("1.5", "-0.0625", "3").
    public static func fixed(_ x: Float, _ places: Int) -> String {
        var scale: Int64 = 1
        for _ in 0..<places { scale *= 10 }
        let v = (Double(x) * Double(scale)).rounded()
        guard v.isFinite, abs(v) < 9e17 else { return "0" }
        var n = Int64(v)
        if n == 0 { return "0" }
        let negative = n < 0
        n = abs(n)
        var whole = String(n / scale)
        var frac = n % scale
        var digits = places
        while digits > 0 && frac % 10 == 0 { frac /= 10; digits -= 1 }
        if digits > 0 {
            var f = String(frac)
            while f.count < digits { f = "0" + f }
            whole += "." + f
        }
        return negative ? "-" + whole : whole
    }
}
