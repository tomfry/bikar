import Foundation
import simd

/// A model written as OBJ text as it's built (AGENTS.md, "Models"): named parts with their pivots (each part's
/// corners in its own frame), vertex colours (sRGB), texture coordinates for every corner, and faces by material.
/// Positions to the centimetre, so a square of a town stays a few megabytes.
struct OBJText {
    private(set) var text = ""
    private(set) var vertices = 0
    private(set) var triangles = 0
    private var normals = 0
    private var material = ""

    init(header: [String] = []) {
        text.reserveCapacity(1 << 16)
        for h in header { text += "# " + h + "\n" }
    }

    /// Starts a part: `o name`, and its pivot (model frame) when it has one.
    mutating func part(_ name: String, pivot: SIMD3<Double>? = nil) {
        text += "o " + name + "\n"
        if let p = pivot { text += "# pivot " + Self.n(p.x, 2) + " " + Self.n(p.y, 2) + " " + Self.n(p.z, 2) + "\n" }
        material = ""
    }

    /// A mesh: its corners (in the current part's frame), their colours (sRGB 0–1) and texture coordinates, and its
    /// triangles (indices into the corners, anticlockwise seen from outside). `normals`, one a corner, shade it round (faceted
    /// without); `sways`, how much each corner moves in the wind.
    mutating func mesh(_ material: String, positions: [SIMD3<Double>], colours: [SIMD3<Double>], uvs: [SIMD2<Double>], triangles: [Int],
                       normals: [SIMD3<Double>] = [], sways: [Double] = []) {
        guard !positions.isEmpty, triangles.count >= 3 else { return }
        let base = vertices + 1, round = normals.count == positions.count ? self.normals + 1 - base : nil
        for (i, p) in positions.enumerated() {
            let c = i < colours.count ? colours[i] : SIMD3(1, 1, 1)
            text += "v " + Self.n(p.x, 2) + " " + Self.n(p.y, 2) + " " + Self.n(p.z, 2) + " "
                + Self.n(c.x, 3) + " " + Self.n(c.y, 3) + " " + Self.n(c.z, 3) + "\n"
        }
        for i in positions.indices {
            let t = i < uvs.count ? uvs[i] : .zero
            text += "vt " + Self.n(t.x, 4) + " " + Self.n(t.y, 4) + (i < sways.count ? " " + Self.n(sways[i], 3) : "") + "\n"
        }
        if round != nil {
            for n in normals { text += "vn " + Self.n(n.x, 3) + " " + Self.n(n.y, 3) + " " + Self.n(n.z, 3) + "\n" }
            self.normals += normals.count
        }
        if material != self.material || self.material.isEmpty {
            text += "usemtl " + material + "\n"
            self.material = material
        }
        for k in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = base + triangles[k], b = base + triangles[k + 1], c = base + triangles[k + 2]
            if let round {
                text += "f \(a)/\(a)/\(a + round) \(b)/\(b)/\(b + round) \(c)/\(c)/\(c + round)\n"
            } else {
                text += "f \(a)/\(a) \(b)/\(b) \(c)/\(c)\n"
            }
        }
        vertices += positions.count
        self.triangles += triangles.count / 3
    }

    var data: Data { Data(text.utf8) }

    /// A number to `places` decimals, without trailing zeros (fast: no format strings).
    static func n(_ x: Double, _ places: Int) -> String {
        guard x.isFinite else { return "0" }
        var scale = 1.0
        for _ in 0..<places { scale *= 10 }
        let v = (x * scale).rounded()
        if v == 0 { return "0" }
        let neg = v < 0
        var i = Int(abs(v))
        var digits: [UInt8] = []
        var frac = places
        var started = false
        while frac > 0 {
            let d = UInt8(i % 10)
            i /= 10
            frac -= 1
            if d != 0 || started { digits.append(48 + d); started = true }
        }
        if started { digits.append(46) }
        repeat { digits.append(48 + UInt8(i % 10)); i /= 10 } while i > 0
        if neg { digits.append(45) }
        return String(decoding: digits.reversed(), as: UTF8.self)
    }
}

/// Colours as `#rrggbb` and sRGB triples.
enum OSMColour {
    static func rgb(_ hex: UInt32) -> SIMD3<Double> {
        SIMD3(Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)) / 255
    }

    static func hex(_ c: SIMD3<Double>) -> String {
        let v = simd_clamp(c, SIMD3(repeating: 0), SIMD3(repeating: 1)) * 255
        return String(format: "#%02x%02x%02x", Int(v.x.rounded()), Int(v.y.rounded()), Int(v.z.rounded()))
    }

    /// A colour tag's value (`building:colour`, `roof:colour`): `#rrggbb`, `#rgb` or a common colour's name.
    static func parse(_ s: String?) -> SIMD3<Double>? {
        guard var t = s?.trimmingCharacters(in: .whitespaces).lowercased(), !t.isEmpty else { return nil }
        if t.hasPrefix("#") {
            t.removeFirst()
            if t.count == 3 { t = t.map { "\($0)\($0)" }.joined() }
            guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
            return rgb(v)
        }
        let names: [String: UInt32] = [
            "white": 0xF2F0EA, "black": 0x3A3A3A, "grey": 0x9A9A98, "gray": 0x9A9A98, "silver": 0xC0C0C0, "darkgrey": 0x6A6A6A,
            "darkgray": 0x6A6A6A, "lightgrey": 0xC8C8C4, "lightgray": 0xC8C8C4, "red": 0xA84A3A, "darkred": 0x7A3A30, "brown": 0x8A5A40,
            "maroon": 0x7A3A30, "orange": 0xD08A50, "yellow": 0xE8D490, "beige": 0xE0D0B0, "cream": 0xEEE4CC, "tan": 0xC8A880,
            "pink": 0xE0B0A8, "green": 0x7A9A6A, "darkgreen": 0x4A6A4A, "blue": 0x7A90B0, "lightblue": 0xA8C0D8, "navy": 0x3A4A6A,
            "sandybrown": 0xE0A870, "terracotta": 0xB4613F, "ivory": 0xF4F0E0, "khaki": 0xC8BC88, "olive": 0x8A8A50,
        ]
        return names[t.replacingOccurrences(of: " ", with: "")].map(rgb)
    }
}
