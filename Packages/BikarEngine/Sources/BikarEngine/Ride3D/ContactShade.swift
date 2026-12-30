import Foundation
import simd
import BikarCore
import BikarModelKit

/// The soft shade on the ground at the feet of what stands on it: people, barriers, posts, parked cars, houses, garden
/// walls and hedges. Without it they float, above all where nothing throws a sun's shadow (at night, under cloud, on the
/// lower levels). Patches with
/// fading edges, six triangles a person (and four more, but on Smooth, for the dark right under their shoes), multiplied over the ground as the plants' are (`Forests.contactMaterial`, as
/// strong as forests.json's `contact` says) and drawn only close to (`CrowdLevels`).
enum ContactShade {
    /// How far over the ground it's laid.
    private static let lift: Float = 0.04
    /// How dark: the plants' own strength, and nothing for a base without it.
    private static let strength = Forests.book?.forests.values.compactMap(\.ground.contact?.strength).max() ?? 0

    private static let thin: Set<String> = ["lamp", "post", "sign", "pole"]

    /// What's built up from the ground, and how dark and how wide the shade round its foot is.
    private static let houses: Set<String> = ["house", "building", "cabin", "hut", "tower"]
    private static let runs: [String: (k: Float, fade: Float)] = ["wall": (0.85, 0.5), "hedge": (0.95, 0.6), "fence": (0.4, 0.35)]

    /// `ground`: its height as it's drawn; without it, houses, walls and hedges get none.
    static func lay(_ people: [CrowdCopy], rails: [(a: SIMD3<Float>, b: SIMD3<Float>)], solids: [Footprint],
                    on ground: ((Float, Float) -> Float)? = nil) -> [CrowdMesh.Close] {
        guard strength > 0 else { return [] }
        var cells: [SIMD2<Int32>: MeshData] = [:]
        // (As big as the crowd's blocks: there's little in each, and each is a draw.)
        func add(_ p: SIMD3<Float>, _ lay: (inout MeshData) -> Void) {
            lay(&cells[CrowdMesh.block(p), default: MeshData()])
        }
        let soles = RoadsideScenes.level != .smooth
        for c in people {
            // (They stand a little way into sloping ground: a flat patch at their feet's height would be under it. On a
            // pavement or a deck it's flat.)
            let slope = c.slope ?? .zero, p = c.p + SIMD3(0, c.slope == nil ? 0 : RouteDressing.footingSink, 0)
            add(c.p) {
                disc(p, 0.42 * c.scale, slope: slope, &$0)
                if soles, !c.seated { under(c, p, slope, &$0) }
            }
        }
        for r in rails {
            let mid = (r.a + r.b) / 2, d = r.b - r.a, l = simd_length(SIMD2(d.x, d.z))
            guard l > 0.1 else { continue }
            add(mid) { patch(mid, along: d / l, half: SIMD2(0.02, l / 2), fade: SIMD2(0.24, 0), k: 0.8, &$0) }
        }
        for f in solids {
            let p = SIMD3(f.centre.x, f.y0, f.centre.y)
            if thin.contains(f.kind), f.radius < 0.6 {
                add(p) { disc(p, f.radius + 0.22, &$0) }
            } else if f.isVehicle, !f.circle {
                let along = SIMD3(sin(f.yaw), 0, cos(f.yaw))
                add(p) { patch(p, along: along, half: f.half * 0.86, fade: SIMD2(0.4, 0.45), k: 1, &$0) }
            } else if let ground, !f.circle, houses.contains(f.kind), min(f.half.x, f.half.y) > 0.8 {
                skirt(f, ground) { at, quad in add(at) { quad(&$0) } }
            } else if let ground, !f.circle, f.system == .street, let run = runs[f.kind] {
                add(p) { strip(f, k: run.k, fade: run.fade, ground, &$0) }
            }
        }
        return cells.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.compactMap { k in cells[k].flatMap { CrowdMesh.Close($0, shade: true) } }
    }

    /// Round a house's foot: dark from just inside its walls, gone a stride out, following the ground. A few metres of wall
    /// at a time, each put with what's near it: a whole terrace's in one would be drawn from its far end.
    private static func skirt(_ f: Footprint, _ ground: (Float, Float) -> Float,
                              _ add: (_ at: SIMD3<Float>, _ quad: (inout MeshData) -> Void) -> Void) {
        let u = SIMD2(cos(f.yaw), -sin(f.yaw)), v = SIMD2(sin(f.yaw), cos(f.yaw))
        func point(_ at: SIMD2<Float>, _ out: SIMD2<Float>, _ grow: Float) -> SIMD3<Float> {
            let l = at * f.half + out * grow, q = f.centre + u * l.x + v * l.y
            return SIMD3(q.x, ground(q.x, q.y) + lift, q.y)
        }
        let corners: [SIMD2<Float>] = [SIMD2(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)]
        for (i, a) in corners.enumerated() {
            let b = corners[(i + 1) % 4], parts = max(Int((simd_length((b - a) * f.half) / 3).rounded(.up)), 1)
            // (A corner's way out is both its sides'.)
            let ends = (0...parts).map { j -> (inner: SIMD3<Float>, outer: SIMD3<Float>) in
                let at = simd_mix(a, b, SIMD2(repeating: Float(j) / Float(parts)))
                let out = j == 0 ? a : j == parts ? b : (a + b) / 2
                return (point(at, out, -0.4), point(at, out, 1.1))
            }
            for (p, q) in zip(ends, ends.dropFirst()) {
                add((p.outer + q.outer) / 2) { m in
                    let first = UInt32(m.vertexCount)
                    for x in [p.inner, q.inner] { _ = m.vertex(x, SIMD3(repeating: 1 - strength * 0.9)) }
                    for x in [p.outer, q.outer] { _ = m.vertex(x, .one) }
                    m.quad(first, first + 1, first + 2, first + 3)
                }
            }
        }
    }

    /// Along a length of wall, hedge or fence, either side of it: the next length's carries on from its end.
    private static func strip(_ f: Footprint, k: Float, fade: Float, _ ground: (Float, Float) -> Float, _ m: inout MeshData) {
        let u = SIMD2(cos(f.yaw), -sin(f.yaw)), v = SIMD2(sin(f.yaw), cos(f.yaw)), first = UInt32(m.vertexCount)
        for z in [-f.half.y, f.half.y] {
            for (x, dark) in [(-f.half.x - fade, Float(1)), (0, 1 - strength * k), (f.half.x + fade, 1)] {
                let q = f.centre + u * x + v * z
                _ = m.vertex(SIMD3(q.x, ground(q.x, q.y) + lift, q.y), SIMD3(repeating: dark))
            }
        }
        for i in 0..<UInt32(2) { m.quad(first + i, first + i + 1, first + 3 + i, first + 4 + i) }
    }

    /// The dark between and right round someone's two shoes, where no sky gets in: over the soft patch, as wide as they stand.
    private static func under(_ c: CrowdCopy, _ p: SIMD3<Float>, _ slope: SIMD2<Float>, _ m: inout MeshData) {
        let side = SIMD2(cos(c.yaw), -sin(c.yaw)), front = -SIMD2(sin(c.yaw), cos(c.yaw))
        func at(_ x: Float, _ z: Float) -> SIMD3<Float> {
            let q = (side * x + front * z) * c.scale
            return p + SIMD3(q.x, simd_dot(q, slope) + lift * 1.2, q.y)
        }
        let mid = m.vertex(at(0, 0.04), SIMD3(repeating: 1 - strength)), first = UInt32(m.vertexCount)
        for (x, z) in [(Float(0.27), Float(0)), (0, 0.26), (-0.27, 0), (0, -0.2)] { _ = m.vertex(at(x, z), .one) }
        for k in 0..<UInt32(4) { m.tri(mid, first + (k + 1) % 4, first + k) }
    }

    private static func disc(_ p: SIMD3<Float>, _ r: Float, slope: SIMD2<Float> = .zero, _ m: inout MeshData) {
        let mid = m.vertex(p + SIMD3(0, lift, 0), SIMD3(repeating: 1 - strength)), first = UInt32(m.vertexCount)
        for k in 0..<6 {
            let a = Float(k) / 6 * 2 * .pi
            let q = SIMD2(cos(a), sin(a)) * r
            _ = m.vertex(p + SIMD3(q.x, simd_dot(q, slope) + lift, q.y), .one)
        }
        for k in 0..<UInt32(6) { m.tri(mid, first + (k + 1) % 6, first + k) }
    }

    /// Dark over `half` (across, along), fading out over `fade` beyond it.
    private static func patch(_ p: SIMD3<Float>, along: SIMD3<Float>, half: SIMD2<Float>, fade: SIMD2<Float>, k: Float, _ m: inout MeshData) {
        let across = SIMD3(along.z, 0, -along.x), first = UInt32(m.vertexCount)
        for (h, dark) in [(half, 1 - strength * k), (half + fade, 1)] {
            for (x, z) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                _ = m.vertex(p + across * (h.x * x) + along * (h.y * z) + SIMD3(0, lift, 0), SIMD3(repeating: dark))
            }
        }
        m.quad(first, first + 1, first + 3, first + 2)
        for k in 0..<UInt32(4) where fade.y > 0 || k % 2 == 1 {
            let j = (k + 1) % 4
            m.quad(first + k, first + j, first + 4 + k, first + 4 + j)
        }
    }
}
