import Foundation
import simd
import BikarModelKit

/// The pools of light the lamps throw on the ground at night (a street lamp's, a gallery's, a model's `light` faces),
/// laid on the road and the ground they fall on.
///
/// A pool is a flat square of light, drawn added onto what's under it (`WorldMaterials.pools`) and hidden by whatever
/// stands in front of it. Laid flat at the lamp's foot, it would do for a level road, but up a climb (drawn twice as
/// steep as it is) its uphill half would sink under the road and its downhill half stand in the air, a ragged half of a
/// pool cut by the road's and the ground's triangles. So each pool is draped over what it falls on: the road's surface
/// on the carriageway, the ground beyond it, cut into cells small enough to follow both and lifted just clear of them.
enum LightPools {
    /// How high a pool lies over what it lights.
    static let lift: Float = 0.06
    /// The cells a draped pool is cut into are at most this many metres across.
    static let cell: Float = 1.5
    /// Beyond a road's edge, the metres over which a pool eases down from the road's surface to the ground under its
    /// kerb (`WorldModel.smoothGround` lays the ground 0.18 m under the road out to 0.8 m past its edge).
    static let verge: Float = 0.8

    /// The top of what's drawn at a point: a road's surface on its carriageway (whatever the ground does there: in a
    /// tunnel it's overhead), easing down over the verge past its edge, and the ground everywhere else.
    static func surface(_ w: WorldModel, _ x: Float, _ z: Float) -> Float {
        let hw = RouteMap.halfWidth
        var road: Float?
        var edge = -Float.greatestFiniteMagnitude
        // Each pass of a road by its nearest piece: the road's other pieces within reach are its own surface a few metres
        // up or down the slope, not over this point.
        var passes: [(line: Int, s: Float)] = []
        for piece in w.index.pieces(near: SIMD2(x, z), within: hw + verge).sorted(by: { $0.dist < $1.dist }) {
            guard !passes.contains(where: { $0.line == piece.line && abs($0.s - piece.s) < 20 }) else { continue }
            passes.append((piece.line, piece.s))
            if piece.dist <= hw {
                road = max(road ?? piece.height, piece.height)
            } else {
                edge = max(edge, piece.height - 0.18 * sstep(hw, hw + verge, piece.dist))
            }
        }
        if let road { return road }
        return max(w.ground(x, z).h, edge)
    }

    /// `pools` with every pool lying on the ground laid over the road and the ground under it (`surface`). A pool is a
    /// flat quad (two triangles sharing a diagonal) near the surface under its middle; anything else (a lighthouse's
    /// beam, a pool on a model's own floor, well above the ground) is kept as it is.
    static func lay(_ pools: MeshData, on w: WorldModel) -> MeshData {
        guard !pools.isEmpty else { return pools }
        return lay(pools) { surface(w, $0, $1) }
    }

    /// As `lay(_:on:)`, over any surface (`top`: its height at a world x, z).
    static func lay(_ pools: MeshData, top: (Float, Float) -> Float) -> MeshData {
        var out = MeshData()
        let tris = pools.indices.count / 3
        // Triangles sharing a vertex are one piece of light.
        var parent = Array(0..<pools.positions.count)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for t in 0..<tris {
            let a = find(Int(pools.indices[t * 3]))
            let b = find(Int(pools.indices[t * 3 + 1]))
            parent[b] = a
            let c = find(Int(pools.indices[t * 3 + 2]))
            parent[c] = a
        }
        var pieces: [Int: [Int]] = [:]
        var order: [Int] = []
        for t in 0..<tris {
            let root = find(Int(pools.indices[t * 3]))
            if pieces[root] == nil { order.append(root) }
            pieces[root, default: []].append(t)
        }
        for root in order {
            let piece = pieces[root]!
            if piece.count == 2, drape(pools, piece[0], piece[1], into: &out, top: top) { continue }
            for t in piece { copy(pools, t, into: &out) }
        }
        return out
    }

    /// Copies triangle `t` of `m` into `out` as it is.
    private static func copy(_ m: MeshData, _ t: Int, into out: inout MeshData) {
        var v: [UInt32] = []
        for k in 0..<3 {
            let i = Int(m.indices[t * 3 + k])
            let c = m.colors[i]
            v.append(out.vertex(m.positions[i], SIMD3(c.x, c.y, c.z), uv: m.uvs[i], alpha: c.w))
        }
        out.tri(v[0], v[1], v[2])
    }

    /// Lays the quad made of triangles `t0` and `t1` of `m` over the surface, into `out`. False (and nothing added) when
    /// it isn't a flat quad lying on the ground.
    private static func drape(_ m: MeshData, _ t0: Int, _ t1: Int, into out: inout MeshData, top: (Float, Float) -> Float) -> Bool {
        let first = (0..<3).map { Int(m.indices[t0 * 3 + $0]) }, second = (0..<3).map { Int(m.indices[t1 * 3 + $0]) }
        // As `MeshData.quad` writes one: (a, b, c) and (b, d, c), the diagonal b–c shared. Whichever corner the first
        // triangle starts at, its corner not in the second is a, and the two after it are b and c.
        guard let ai = first.firstIndex(where: { !second.contains($0) }),
              let d = second.first(where: { !first.contains($0) }),
              Set(first).intersection(second).count == 2 else { return false }
        let a = first[ai], b = first[(ai + 1) % 3], c = first[(ai + 2) % 3]
        let corners = [a, b, c, d].map { m.positions[$0] }
        // Flat (a pool, not a beam).
        let ys = corners.map(\.y)
        guard ys.max()! - ys.min()! < 0.05 else { return false }
        // On the ground: its middle no more than a little above what's under it (a pool on a model's own floor, a
        // bridge's deck over the water, stays where it was modelled), nor buried in it.
        let mid = corners.reduce(.zero, +) / 4
        let under = top(mid.x, mid.z)
        guard mid.y - under > -0.5, mid.y - under < 1.5 else { return false }

        // The corners' places on the map, colours and texture coordinates, bilinear between them.
        let pa = SIMD2(corners[0].x, corners[0].z), pb = SIMD2(corners[1].x, corners[1].z)
        let pc = SIMD2(corners[2].x, corners[2].z), pd = SIMD2(corners[3].x, corners[3].z)
        func at(_ u: Float, _ v: Float) -> SIMD2<Float> { (pa * (1 - u) + pb * u) * (1 - v) + (pc * (1 - u) + pd * u) * v }
        let cs = [a, b, c, d].map { m.colors[$0] }, uvs = [a, b, c, d].map { m.uvs[$0] }
        func colour(_ u: Float, _ v: Float) -> SIMD4<Float> { (cs[0] * (1 - u) + cs[1] * u) * (1 - v) + (cs[2] * (1 - u) + cs[3] * u) * v }
        func uv(_ u: Float, _ v: Float) -> SIMD2<Float> { (uvs[0] * (1 - u) + uvs[1] * u) * (1 - v) + (uvs[2] * (1 - u) + uvs[3] * u) * v }
        let size = max(simd_distance(pa, pb), simd_distance(pa, pc), simd_distance(pb, pd), simd_distance(pc, pd))
        let n = min(max(Int((size / cell).rounded(.up)), 1), 16)

        // The surface at every corner of the cells and half-way between them (row by row, 2n + 1 a side).
        let side = 2 * n + 1
        var s = [Float](repeating: 0, count: side * side)
        for j in 0..<side {
            for i in 0..<side {
                let p = at(Float(i) / Float(side - 1), Float(j) / Float(side - 1))
                s[j * side + i] = top(p.x, p.y)
            }
        }
        func sample(_ i: Int, _ j: Int) -> Float { s[j * side + i] }

        // Where the surface is one plane under the whole pool (a level street, a steady climb with the verge level
        // with the road) its four corners are enough.
        let c00 = sample(0, 0), c10 = sample(side - 1, 0), c01 = sample(0, side - 1), c11 = sample(side - 1, side - 1)
        var planar = abs(c00 + c11 - c10 - c01) < 0.02
        if planar {
            for j in 0..<side where planar {
                for i in 0..<side {
                    let u = Float(i) / Float(side - 1), v = Float(j) / Float(side - 1)
                    // The two triangles' plane (they're one): a + (b − a) u + (c − a) v.
                    if abs(c00 + (c10 - c00) * u + (c01 - c00) * v - sample(i, j)) > 0.02 { planar = false; break }
                }
            }
        }
        let cells = planar ? 1 : n
        let step = planar ? 2 * n : 2
        // Each cell's corners on the surface, lifted; then any cell whose middle or edges' middles the surface rises
        // into (a kerb, a bank, the crown of a bend) lifted as a whole until it's clear of them: a pool may stand a
        // few centimetres off a bump, never sink into it.
        var h = [Float](repeating: 0, count: (cells + 1) * (cells + 1))
        for j in 0...cells { for i in 0...cells { h[j * (cells + 1) + i] = sample(i * step, j * step) + lift } }
        if !planar {
            var raise = [Float](repeating: 0, count: h.count)
            for j in 0..<cells {
                for i in 0..<cells {
                    let k00 = j * (cells + 1) + i, k10 = k00 + 1, k01 = k00 + cells + 1, k11 = k01 + 1
                    let si = i * 2, sj = j * 2
                    // Each half-way point and the height the cell's two triangles (a, b, c and b, d, c) give it there.
                    let checks: [(Float, Float)] = [
                        (sample(si + 1, sj), (h[k00] + h[k10]) / 2),
                        (sample(si, sj + 1), (h[k00] + h[k01]) / 2),
                        (sample(si + 1, sj + 1), (h[k10] + h[k01]) / 2),
                        (sample(si + 2, sj + 1), (h[k10] + h[k11]) / 2),
                        (sample(si + 1, sj + 2), (h[k01] + h[k11]) / 2),
                    ]
                    var need: Float = 0
                    for (ground, pool) in checks { need = max(need, ground + lift * 0.5 - pool) }
                    if need > 0 { for k in [k00, k10, k01, k11] { raise[k] = max(raise[k], need) } }
                }
            }
            for k in h.indices { h[k] += raise[k] }
        }
        var idx = [UInt32](repeating: 0, count: h.count)
        for j in 0...cells {
            for i in 0...cells {
                let u = Float(i) / Float(cells), v = Float(j) / Float(cells)
                let p = at(u, v), c = colour(u, v)
                idx[j * (cells + 1) + i] = out.vertex(SIMD3(p.x, h[j * (cells + 1) + i], p.y), SIMD3(c.x, c.y, c.z), uv: uv(u, v), alpha: c.w)
            }
        }
        // A cell that stands up like a wall (off a bridge's edge, down an embankment, up a cutting's side) is left out:
        // the light doesn't hang in the air.
        func upright(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> Bool {
            let n = simd_cross(out.positions[Int(y)] - out.positions[Int(x)], out.positions[Int(z)] - out.positions[Int(x)])
            let l = simd_length(n)
            return l > 1e-6 && abs(n.y) / l < 0.5
        }
        for j in 0..<cells {
            for i in 0..<cells {
                let k00 = idx[j * (cells + 1) + i], k10 = idx[j * (cells + 1) + i + 1]
                let k01 = idx[(j + 1) * (cells + 1) + i], k11 = idx[(j + 1) * (cells + 1) + i + 1]
                if !upright(k00, k10, k01) { out.tri(k00, k10, k01) }
                if !upright(k10, k11, k01) { out.tri(k10, k11, k01) }
            }
        }
        return true
    }
}
