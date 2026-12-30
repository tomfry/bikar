import Foundation
import simd

/// What lies on the ground (a model's `drape` faces: a side road, a lawn, a yard) fitted to the ground as it's drawn. A face
/// with only its corners on the ground is flat between them, and where the ground bends under it (over the terrain's
/// own triangles, up a bank) the grass would cut through a lane in teeth, or the lane stand off it. Here an edge that
/// strays from the ground is halved, and halved again, until it doesn't; on level ground nothing's cut.
public enum DrapeFit {
    /// The ground as it's drawn: its height at a world x, z, and whether it's near enough to be seen closely there (beyond, an
    /// edge is left whole: the terrain itself is drawn coarser, and the triangles are better spent by the road).
    public struct Ground {
        public var height: (Float, Float) -> Float
        public var close: (Float, Float) -> Bool

        public init(height: @escaping (Float, Float) -> Float, close: @escaping (Float, Float) -> Bool = { _, _ in true }) {
            self.height = height
            self.close = close
        }
    }

    /// How far an edge may stand off the ground, metres: well inside the 0.09 m the lightest ribbon lies over it.
    static let stray: Float = 0.05
    /// No edge shorter than this is cut.
    static let shortest: Float = 1
    /// Nor any face smaller than this, square metres in plan. Without it the cutting might never end: beside a long edge that
    /// lies as it should, the slivers of a face whose other edges don't are halved for ever.
    static let smallest: Float = 0.06

    /// `mesh` placed at `t`, tinted, its corners their own height over `ground`, its edges cut where they need it. Whether an
    /// edge is cut, and where, goes by its ends alone, so two faces that share one still meet.
    static func laid(_ mesh: MeshData, _ t: simd_float4x4, tint: SIMD3<Float>, phase: Float? = nil, on ground: Ground) -> MeshData {
        var m = MeshData()
        m.append(mesh, t, tint: tint, phase: phase)
        /// Each corner's height over the ground.
        var over = mesh.positions.map { $0.y * t.columns.1.y }
        for i in m.positions.indices { m.positions[i].y = ground.height(m.positions[i].x, m.positions[i].z) + over[i] }

        /// Each edge looked at so far, by its ends: the corner made at its middle, or nil where it lies as it should.
        var middles: [SIMD2<UInt32>: UInt32?] = [:]
        func middle(_ a: UInt32, _ b: UInt32) -> UInt32? {
            let key = SIMD2(min(a, b), max(a, b))
            if let known = middles[key] { return known }
            let i = Int(key.x), j = Int(key.y)
            let p = m.positions[i], q = m.positions[j]
            var made: UInt32?
            if simd_distance(SIMD2(p.x, p.z), SIMD2(q.x, q.z)) > shortest, ground.close((p.x + q.x) / 2, (p.z + q.z) / 2) {
                let off = [Float(0.25), 0.5, 0.75].contains { k in
                    let s = p + (q - p) * k
                    return abs(ground.height(s.x, s.z) + over[i] + (over[j] - over[i]) * k - s.y) > stray
                }
                if off {
                    var s = (p + q) / 2
                    let lift = (over[i] + over[j]) / 2
                    s.y = ground.height(s.x, s.z) + lift
                    made = UInt32(m.positions.count)
                    m.positions.append(s)
                    m.colors.append((m.colors[i] + m.colors[j]) / 2)
                    m.uvs.append((m.uvs[i] + m.uvs[j]) / 2)
                    if !m.normals.isEmpty {
                        // Between two corners with normals; a corner without one (`MeshData.noNormal`) keeps the face flat.
                        let flat = min(simd_length_squared(m.normals[i]), simd_length_squared(m.normals[j])) < 1e-4
                        m.normals.append(flat ? MeshData.noNormal : simd_normalize(m.normals[i] + m.normals[j] + SIMD3(0, 1e-4, 0)))
                    }
                    over.append(lift)
                }
            }
            middles[key] = .some(made)
            return made
        }

        var out: [UInt32] = []
        out.reserveCapacity(m.indices.count)
        var todo: [SIMD3<UInt32>] = stride(from: 0, to: m.indices.count - 2, by: 3).map { SIMD3(m.indices[$0], m.indices[$0 + 1], m.indices[$0 + 2]) }
        while let f = todo.popLast() {
            // The longest of its edges that needs cutting (so its halves stay in proportion): the face in two across it, each
            // looked at again.
            let p = m.positions[Int(f.x)], q = m.positions[Int(f.y)], r = m.positions[Int(f.z)]
            let area = abs((q.x - p.x) * (r.z - p.z) - (r.x - p.x) * (q.z - p.z)) / 2
            var best: (length: Float, at: UInt32, face: SIMD3<UInt32>)?
            if area >= smallest {
                let edges: [(SIMD3<UInt32>, SIMD3<Float>, SIMD3<Float>)] = [(f, p, q), (SIMD3(f.y, f.z, f.x), q, r), (SIMD3(f.z, f.x, f.y), r, p)]
                for (g, a, b) in edges {
                    let length = simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z))
                    if length <= best?.length ?? 0 { continue }
                    if let c = middle(g.x, g.y) { best = (length, c, g) }
                }
            }
            if let best {
                let g = best.face
                todo.append(SIMD3(g.x, best.at, g.z)); todo.append(SIMD3(best.at, g.y, g.z))
            } else {
                out.append(f.x); out.append(f.y); out.append(f.z)
            }
        }
        m.indices = out
        return m
    }
}
