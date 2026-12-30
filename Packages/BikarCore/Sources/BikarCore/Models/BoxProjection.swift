import Foundation
#if canImport(simd)
import simd
#endif

/// Lays a projected material's picture on a mesh's faces (`ModelMaterials.Projection`, docs/textures.md), in the model's
/// own metres, before the model is copied anywhere: so the picture follows the copy wherever it's placed, turned, bent
/// along a road or merged with others, and a door's or a rotor's picture moves with it.
///
/// Each triangle takes the side of a box it faces most: upward or downward faces the top's (the picture's height to
/// the model's north, −z, or along `grain` where that lies flat), upright ones the side they face, the picture's height
/// along `grain` where the face holds it and up the face where it doesn't (a fence's end, with `grain` along it). The
/// picture is never mirrored as the face is seen from outside, and is turned `rotate` degrees anticlockwise on it.
///
/// **Outside.** A face's outside is the way its corners run counter-clockwise (AGENTS.md), but Bikar's own bakes wind
/// theirs clockwise, and a few mix the two (London's bridges). So the side a triangle faces is read, in turn, from the
/// file's vertex normals where it gave them; from the piece it's part of where that piece encloses a volume (its signed
/// volume says which way it's wound); and otherwise from the model's own winding (`winding`), as
/// Tools/textures/apply_surfaces.py reads it to name a face's `facing`.
public enum BoxProjection {
    /// The side of the box a face takes: the axis it faces most along (0 x, 1 y, 2 z) and which way (+1, −1).
    public struct Side: Hashable, Sendable {
        public var axis: Int
        public var sign: Float

        public init(axis: Int, sign: Float) {
            self.axis = axis
            self.sign = sign
        }

        /// Its outward normal.
        public var normal: SIMD3<Float> {
            var n = SIMD3<Float>.zero
            n[axis] = sign
            return n
        }
    }

    /// The side a face with normal `n` (any length) takes. Level and upright faces are plain; a face at 45° takes the
    /// top (or bottom) when it leans that way more than any other.
    public static func side(_ n: SIMD3<Float>) -> Side {
        let a = abs(n)
        if a.y >= a.x, a.y >= a.z, a.y > 0 { return Side(axis: 1, sign: n.y < 0 ? -1 : 1) }
        if a.x >= a.z, a.x > 0 { return Side(axis: 0, sign: n.x < 0 ? -1 : 1) }
        if a.z > 0 { return Side(axis: 2, sign: n.z < 0 ? -1 : 1) }
        return Side(axis: 1, sign: 1)
    }

    /// The picture's right and its up (its height, "along") on a side, in the model's frame: up along `grain` where the
    /// side holds it, else up the face (an upright side) or to the north (the top and bottom).
    public static func frame(_ side: Side, grain: ModelMaterials.Projection.Axis) -> (right: SIMD3<Float>, up: SIMD3<Float>) {
        let g: Int = switch grain { case .x: 0; case .y: 1; case .z: 2 }
        var up = SIMD3<Float>.zero
        if g != side.axis {
            // Along x it runs east, along y up, along z to the north (the model's front).
            up[g] = g == 2 ? -1 : 1
        } else if side.axis == 1 {
            up = SIMD3(0, 0, -1)
        } else {
            up = SIMD3(0, 1, 0)
        }
        // Right-handed with the outward normal (right × up = normal): not mirrored as the face is seen.
        return (simd_cross(up, side.normal), up)
    }

    /// Where on the picture a point of the model falls on `side` (u across, v down the picture, as the GPU reads one;
    /// a copy every `tile` metres).
    @inline(__always)
    public static func uv(_ p: SIMD3<Float>, frame: (right: SIMD3<Float>, up: SIMD3<Float>), _ proj: ModelMaterials.Projection,
                          turn: (cos: Float, sin: Float)) -> SIMD2<Float> {
        let a = simd_dot(p, frame.right), b = simd_dot(p, frame.up)
        // Turned anticlockwise on the face: the coordinates turn the other way.
        let ra = a * turn.cos + b * turn.sin, rb = -a * turn.sin + b * turn.cos
        return SIMD2(ra / proj.tile.x, -rb / proj.tile.y)
    }

    /// A mesh's faces laid with the picture: its vertices split where faces on different sides of the box share one,
    /// `source[i]` the original vertex each new one copies (for its colour and normal), `uvs` where each falls on the
    /// picture, and the triangles over the new vertices. `offset` moves the mesh into the model's frame (a part's
    /// pivot) before it's projected. `normals` are the file's own (`vn`, one a vertex; empty if it gave none), and
    /// `wound` the model's winding (`winding`): +1 counter-clockwise seen from outside, −1 clockwise.
    public static func apply(positions: [SIMD3<Float>], indices: [UInt32], normals: [SIMD3<Float>] = [], wound: Float = 1,
                             offset: SIMD3<Float> = .zero,
                             _ proj: ModelMaterials.Projection) -> (source: [Int], uvs: [SIMD2<Float>], indices: [UInt32]) {
        let radians = proj.rotate * .pi / 180
        let turn = (cos: cos(radians), sin: sin(radians))
        let outside = outsides(positions: positions, indices: indices, normals: normals, wound: wound)
        var frames: [Side: (right: SIMD3<Float>, up: SIMD3<Float>)] = [:]
        var made: [Int: UInt32] = [:]
        var source: [Int] = [], uvs: [SIMD2<Float>] = [], out: [UInt32] = []
        source.reserveCapacity(positions.count)
        uvs.reserveCapacity(positions.count)
        out.reserveCapacity(indices.count)
        var t = 0
        while t + 2 < indices.count {
            let i0 = Int(indices[t]), i1 = Int(indices[t + 1]), i2 = Int(indices[t + 2])
            let sign = outside[t / 3]
            t += 3
            guard i0 < positions.count, i1 < positions.count, i2 < positions.count else { continue }
            let a = positions[i0], b = positions[i1], c = positions[i2]
            let side = side(simd_cross(b - a, c - a) * sign)
            let frame = frames[side] ?? {
                let f = BoxProjection.frame(side, grain: proj.grain)
                frames[side] = f
                return f
            }()
            let code = side.axis * 2 + (side.sign < 0 ? 1 : 0)
            for i in [i0, i1, i2] {
                let key = i * 6 + code
                if let hit = made[key] { out.append(hit); continue }
                let k = UInt32(source.count)
                made[key] = k
                source.append(i)
                uvs.append(uv(positions[i] + offset, frame: frame, proj, turn: turn))
                out.append(k)
            }
        }
        return (source, uvs, out)
    }

    // MARK: Which way is out

    /// Which way a model's faces are wound, seen from outside: +1 counter-clockwise (each triangle's normal by the
    /// right-hand rule points out), −1 clockwise. Read from its closed pieces (`pieces`, of four triangles or more):
    /// whether more of their triangles' normals point away from the piece's middle than towards it; +1 if none says.
    public static func winding(_ meshes: [(positions: [SIMD3<Float>], indices: [UInt32])]) -> Float {
        var out = 0, inward = 0
        for m in meshes {
            for piece in pieces(positions: m.positions, indices: m.indices) where piece.triangles.count >= 4 {
                for t in piece.triangles {
                    let (a, b, c) = (m.positions[Int(m.indices[t])], m.positions[Int(m.indices[t + 1])], m.positions[Int(m.indices[t + 2])])
                    let d = simd_dot(simd_cross(b - a, c - a), (a + b + c) / 3 - piece.middle)
                    if d > 1e-12 { out += 1 } else if d < -1e-12 { inward += 1 }
                }
            }
        }
        return inward > out ? -1 : 1
    }

    /// Each triangle's outside (one an index triple): +1 where it's counter-clockwise seen from outside, −1 where it's
    /// clockwise. The file's normals decide where they're given; a piece that encloses a volume (its signed volume about
    /// its middle a twentieth of its box or more) decides for its own; any other takes `wound`.
    static func outsides(positions: [SIMD3<Float>], indices: [UInt32], normals: [SIMD3<Float>], wound: Float) -> [Float] {
        var out = [Float](repeating: wound, count: indices.count / 3)
        for piece in pieces(positions: positions, indices: indices) where piece.triangles.count >= 4 {
            var volume: Float = 0
            for t in piece.triangles {
                let a = positions[Int(indices[t])] - piece.middle, b = positions[Int(indices[t + 1])] - piece.middle
                let c = positions[Int(indices[t + 2])] - piece.middle
                volume += simd_dot(a, simd_cross(b, c)) / 6
            }
            let e = piece.hi - piece.lo
            let box = e.x * e.y * e.z
            guard box > 0, abs(volume) >= 0.05 * box else { continue }
            for t in piece.triangles { out[t / 3] = volume > 0 ? 1 : -1 }
        }
        guard normals.count == positions.count else { return out }
        var t = 0
        while t + 2 < indices.count {
            let i0 = Int(indices[t]), i1 = Int(indices[t + 1]), i2 = Int(indices[t + 2])
            if i0 < positions.count, i1 < positions.count, i2 < positions.count {
                let wound = simd_cross(positions[i1] - positions[i0], positions[i2] - positions[i0])
                let d = simd_dot(wound, normals[i0] + normals[i1] + normals[i2])
                if d != 0 { out[t / 3] = d > 0 ? 1 : -1 }
            }
            t += 3
        }
        return out
    }

    /// A mesh's triangles joined where they share a corner (to the millimetre): each piece's triangles (by their first
    /// index in `indices`), its extent and its middle.
    static func pieces(positions: [SIMD3<Float>], indices: [UInt32]) -> [(triangles: [Int], lo: SIMD3<Float>, hi: SIMD3<Float>, middle: SIMD3<Float>)] {
        let n = indices.count / 3
        guard n > 0 else { return [] }
        var parent = Array(0..<n)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        var seen: [SIMD3<Int32>: Int] = [:]
        for t in 0..<n {
            for j in 0..<3 {
                let i = Int(indices[3 * t + j])
                guard i < positions.count else { continue }
                let key = SIMD3<Int32>(positions[i] * 1000, rounding: .toNearestOrAwayFromZero)
                if let other = seen[key] {
                    let a = root(t), b = root(other)
                    if a != b { parent[a] = b }
                } else {
                    seen[key] = t
                }
            }
        }
        var order: [Int: Int] = [:]
        var out: [(triangles: [Int], lo: SIMD3<Float>, hi: SIMD3<Float>, middle: SIMD3<Float>)] = []
        for t in 0..<n {
            let corners = (0..<3).map { Int(indices[3 * t + $0]) }
            guard corners.allSatisfy({ $0 < positions.count }) else { continue }
            let r = root(t)
            let k = order[r] ?? {
                order[r] = out.count
                out.append(([], SIMD3(repeating: .greatestFiniteMagnitude), SIMD3(repeating: -.greatestFiniteMagnitude), .zero))
                return out.count - 1
            }()
            out[k].triangles.append(3 * t)
            for i in corners {
                out[k].lo = simd_min(out[k].lo, positions[i])
                out[k].hi = simd_max(out[k].hi, positions[i])
            }
        }
        for k in out.indices { out[k].middle = (out[k].lo + out[k].hi) / 2 }
        return out
    }
}
