import Foundation
import simd

/// A lake's shore as nature leaves it. A map draws one with a point every twenty metres or more, and drawn as it
/// stands, each stretch between two would be a ruled line and each point a sharp corner, traced in foam. The shore
/// keeps its shape (never more than `leeway` from the map's own line) with its corners worn round and a slight waver
/// between them. Everything that asks for the lake (the ground's bank, the water, the foam, the reeds, the sea's chart)
/// has the same.
enum LakeOutline {
    /// No stretch longer than this while it's worn; how many times over it's worn; how far the shore may move, how far it
    /// wavers, and over what length (all metres).
    static let step: Float = 8, passes = 5, leeway: Float = 6, waver: Float = 1.2, wave: Float = 25
    /// Shapes of this few points are left as they are: a pool or a dock drawn square is meant to be.
    static let plain = 8
    /// How near a road the shore may come: `clear` metres, or as near as the map's own line does.
    static let clear: Float = 20

    /// `frame` puts a point in the map's own metres, which the waver is laid out in, so it's the same on every route.
    static func natural(_ ring: [SIMD2<Float>], roads: [[SIMD2<Float>]] = [], frame: (SIMD2<Float>) -> SIMD2<Float> = { $0 }) -> [SIMD2<Float>] {
        guard ring.count > plain else { return ring }
        var start: [SIMD2<Float>] = []
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            let n = max(Int((simd_distance(a, b) / step).rounded(.up)), 1)
            for k in 0..<n { start.append(a + (b - a) * (Float(k) / Float(n))) }
        }
        let n = start.count
        var p = start
        for _ in 0..<passes {
            let q = p
            for i in 0..<n { p[i] = q[i] * 0.5 + (q[(i + n - 1) % n] + q[(i + 1) % n]) * 0.25 }
        }
        // Only the roads that come by the lake.
        var lo = ring[0], hi = ring[0]
        for q in ring { lo = simd_min(lo, q); hi = simd_max(hi, q) }
        lo -= SIMD2(repeating: clear + leeway); hi += SIMD2(repeating: clear + leeway)
        var near: [(a: SIMD2<Float>, b: SIMD2<Float>)] = []
        for r in roads where r.count > 1 {
            for i in 1..<r.count {
                let a = simd_min(r[i - 1], r[i]), b = simd_max(r[i - 1], r[i])
                if a.x < hi.x, b.x > lo.x, a.y < hi.y, b.y > lo.y { near.append((r[i - 1], r[i])) }
            }
        }
        func toRoad(_ q: SIMD2<Float>) -> Float {
            var best = Float.greatestFiniteMagnitude
            for s in near { best = min(best, distance(q, s.a, s.b)) }
            return best
        }
        for i in 0..<n {
            let m = frame(start[i])
            var q = p[i] + SIMD2(Noise.gradient(m.x / wave, m.y / wave, 0x1A4E), Noise.gradient(m.x / wave, m.y / wave, 0x1A4F)) * waver
            let off = q - start[i], d = simd_length(off)
            if d > leeway { q = start[i] + off * (leeway / d) }
            p[i] = near.isEmpty || toRoad(q) >= min(clear, toRoad(start[i])) ? q : start[i]
        }
        // As few points as will show it: every tile's ground near the lake is measured from them.
        let most = max(ring.count * 2, 64)
        var tolerance: Float = 0.3
        var out = thinned(p, tolerance)
        while out.count > most, tolerance < 1.5 {
            tolerance *= 1.4
            out = thinned(p, tolerance)
        }
        return out.count > 3 ? out : ring
    }

    private static func distance(_ q: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let ab = b - a
        let t = min(max(simd_dot(q - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
        return simd_distance(q, a + ab * t)
    }

    /// The ring without the points that lie within `tolerance` metres of the line through those left (Douglas and Peucker's).
    private static func thinned(_ p: [SIMD2<Float>], _ tolerance: Float) -> [SIMD2<Float>] {
        let n = p.count, half = n / 2
        var keep = [Bool](repeating: false, count: n)
        keep[0] = true
        keep[half] = true
        var spans = [(0, half), (half, n)]
        while let (i, j) = spans.popLast() {
            guard j - i > 1 else { continue }
            var worst: Float = 0, at = i
            for k in (i + 1)..<j {
                let d = distance(p[k], p[i], p[j % n])
                if d > worst { worst = d; at = k }
            }
            guard worst > tolerance else { continue }
            keep[at] = true
            spans.append((i, at))
            spans.append((at, j))
        }
        return p.indices.filter { keep[$0] }.map { p[$0] }
    }
}
