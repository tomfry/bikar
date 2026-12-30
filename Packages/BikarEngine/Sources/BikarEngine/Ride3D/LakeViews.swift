import Foundation
import simd
import BikarCore
import BikarWorld

/// The gaps a wood leaves between a road and a lake beside it (`ForestBook.Views`, forests.json's `water.views`), so a road
/// round a lake has the lake to look at. Found once a world by walking its roads: where one runs near a shore that its
/// riders could see over the ground between, a gap opens every so often, from the road to the water. A village's streets
/// are left alone. All of them are from the world alone, so the same trees are left out on every phone.
struct LakeViews: Sendable {
    /// One gap: from a point of the road towards the nearest water.
    struct Gap: Sendable {
        let from: SIMD2<Float>
        /// The way to the water, and how far it is.
        let way: SIMD2<Float>
        let reach: Float
        let half: Float
        let keep: Float
        let low: Float

        /// How much of the wood grows at `p`: `keep` in the gap, all of it outside, over a few metres at its edges.
        @inline(__always) func share(_ p: SIMD2<Float>) -> Float {
            let d = p - from
            let out = simd_dot(d, way)
            guard out > -8, out < reach + 14 else { return 1 }
            // It opens out a little towards the water.
            let across = abs(d.x * way.y - d.y * way.x) - half - 0.15 * max(out, 0)
            guard across < 6 else { return 1 }
            return keep + (1 - keep) * max(sstep(-6, 6, across), sstep(reach + 4, reach + 14, out))
        }
    }

    private(set) var gaps: [Gap] = []
    private var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = SIMD2<Float>(repeating: -.greatestFiniteMagnitude)

    init(_ gaps: [Gap]) {
        self.gaps = gaps
        for g in gaps {
            let r = g.reach + g.half * 1.5 + 40
            lo = simd_min(lo, g.from - r)
            hi = simd_max(hi, g.from + r)
        }
    }

    /// How much of the wood grows at `p` (1: all of it).
    @inline(__always) func share(_ p: SIMD2<Float>) -> Float {
        guard p.x > lo.x, p.y > lo.y, p.x < hi.x, p.y < hi.y else { return 1 }
        var s: Float = 1
        for g in gaps { s = min(s, g.share(p)) }
        return s
    }

    /// The tallest a sapling or a bush may be at `p`, metres.
    func tallest(_ p: SIMD2<Float>) -> Float {
        guard p.x > lo.x, p.y > lo.y, p.x < hi.x, p.y < hi.y else { return .greatestFiniteMagnitude }
        return gaps.first { $0.share(p) < 0.5 }?.low ?? .greatestFiniteMagnitude
    }

    /// The views on a world's roads, `rule` the book's for the country at a point; nil where there are none.
    static func find(_ w: WorldModel, rule: (SIMD2<Float>) -> ForestBook.Views?) -> LakeViews? {
        guard !w.lakes.isEmpty, w.city == nil, w.blocks == nil else { return nil }
        let step = 20.0
        // How far beyond the shore the water has to be in sight, and how high a rider's eyes are (as heights are drawn).
        let beyond: Float = 150, eyes: Float = 2
        // (Each lake once: the index visits a big one again for every one of its squares within reach.)
        let lakes = w.lakes.polys
        func off(_ p: SIMD2<Float>, _ band: Float) -> Float {
            var best = band
            for lake in lakes where lake.inBounds(p, margin: band) { best = min(best, lake.signedDistance(p)) }
            return best
        }
        var gaps: [Gap] = []
        let branches = w.route.branches.keys.sorted().compactMap { w.route.branches[$0] }
        for line in [w.route.main] + branches + w.route.extras {
            var s = step, last = -Double.greatestFiniteMagnitude
            while s < line.length - step {
                defer { s += step }
                let p = line.position(s)
                // (The widest any book may ask for; most of a map's roads are nowhere near a lake, and stop here.)
                guard off(p, 300) < 300, let v = rule(p), s - last >= Double(v.every) else { continue }
                let d = off(p, v.road)
                guard d > 0, d < v.road else { continue }
                let e: Float = 4, band = v.road + 10
                let east = off(p - SIMD2(e, 0), band) - off(p + SIMD2(e, 0), band)
                let south = off(p - SIMD2(0, e), band) - off(p + SIMD2(0, e), band)
                let to = SIMD2(east, south)
                guard simd_length(to) > 1 else { continue }
                let way = simd_normalize(to)
                // Out to the side of the road, not down it; clear of a village's houses, of a bridge or a tunnel, and of
                // another road's view (a road ridden both ways, or one beside it).
                guard abs(simd_dot(way, line.direction(s))) < 0.8, !w.nearVillage(p, margin: 26 + v.length / 2), !w.inSpan(p, within: v.length / 2),
                      !gaps.contains(where: { simd_distance($0.from, p) < v.every * 0.6 }),
                      let shore = w.lakes.first(containing: p + way * (d + 3)), shore < w.lakeLevels.count else { continue }
                let eye = line.height(s) + eyes, water = w.lakeLevels[shore]
                // Nothing of the ground itself in the way.
                let shares: [Float] = [0.15, 0.3, 0.45, 0.6, 0.75, 0.9]
                let hidden = shares.contains { t in
                    let q = p + way * (d * t)
                    let sight: Float = eye + (water - eye) * (d * t / (d + beyond))
                    return w.ground(q.x, q.y).h > sight + 1.6
                }
                guard !hidden else { continue }
                gaps.append(Gap(from: p, way: way, reach: d, half: v.length / 2, keep: v.keep, low: v.low))
                last = s
            }
        }
        return gaps.isEmpty ? nil : LakeViews(gaps)
    }
}
