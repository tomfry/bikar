import Foundation
import simd
import BikarModelKit

/// The foam along a lake's edge. A lake's outline in a map's data is its bank, a little above the water; the water's
/// edge itself is where the ground dips under the lake's level, some metres in. This finds that edge all round the
/// lake and lays a narrow strip of the water's surface along it, marked (its texture coordinate: x 0 at the water's
/// edge to 1 at the strip's inner side, y 2) for the water's shader to draw foam on, lapping in and out
/// (`WorldShaders.water`). The sea has its surf from its chart (`SeaChart`); this is the lakes'.
enum LakeShore {
    /// How far apart the edge is looked for round the lake, how wide the strip is, and how far in from the bank the
    /// water's edge may lie (all metres).
    static let spacing: Float = 3, width: Float = 2.4, reach: Float = 40

    /// The texture coordinate that marks the rest of a lake's surface, inside the strip, for the same shader.
    static let sheet = SIMD2<Float>(0, 3)

    static func foam(_ w: WorldModel, bank: [SIMD2<Float>], level: Float, into m: inout MeshData) {
        guard bank.count >= 3 else { return }
        // Which way is in: the bank's points run one way or the other round the lake.
        var area: Float = 0
        for i in bank.indices {
            let p = bank[i], q = bank[(i + 1) % bank.count]
            area += p.x * q.y - q.x * p.y
        }
        let turn: Float = area > 0 ? 1 : -1
        // The water's edge at each step round the bank (nil where the ground never dips under the lake within reach).
        var edge: [(at: SIMD2<Float>, inward: SIMD2<Float>)?] = []
        for i in bank.indices {
            let a = bank[i], b = bank[(i + 1) % bank.count]
            let len = simd_distance(a, b)
            guard len > 0.01 else { continue }
            let along = (b - a) / len
            let inward = SIMD2(-along.y, along.x) * turn
            let steps = max(Int((len / spacing).rounded(.up)), 1)
            for k in 0..<steps {
                let p = a + (b - a) * (Float(k) / Float(steps))
                var found: SIMD2<Float>?
                var d: Float = 0
                while d <= reach {
                    let q = p + inward * d
                    if w.ground(q.x, q.y).h <= level { found = q; break }
                    d += 0.4
                }
                edge.append(found.map { ($0, inward) })
            }
        }
        guard edge.count >= 3 else { return }
        let y = level + 0.03
        for i in edge.indices {
            guard let e0 = edge[i], let e1 = edge[(i + 1) % edge.count], simd_distance(e0.at, e1.at) < spacing * 4 else { continue }
            // A little up the bank too, so the foam meets the ground whatever the bank's slope there.
            let o0 = e0.at - e0.inward * 0.3, o1 = e1.at - e1.inward * 0.3
            let i0 = e0.at + e0.inward * width, i1 = e1.at + e1.inward * width
            let a = m.vertex(SIMD3(o0.x, y, o0.y), .one, uv: SIMD2(0, 2))
            let b = m.vertex(SIMD3(o1.x, y, o1.y), .one, uv: SIMD2(0, 2))
            let c = m.vertex(SIMD3(i0.x, y, i0.y), .one, uv: SIMD2(1, 2))
            let d = m.vertex(SIMD3(i1.x, y, i1.y), .one, uv: SIMD2(1, 2))
            // Both ways up: the strip is seen from above whichever way the bank's points run.
            m.quad(a, b, c, d)
            m.quad(b, a, d, c)
        }
    }
}
