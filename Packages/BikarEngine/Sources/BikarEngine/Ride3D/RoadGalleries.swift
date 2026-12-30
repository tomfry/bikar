import Foundation
import simd
import BikarCore
import BikarModelKit

/// Avalanche galleries (AGENTS.md, "structures.json"): where a mountain road is cut into a steep slope, a concrete roof
/// over it for a stretch, the hill behind a wall on one side and columns open to the valley on the other, lit inside.
/// On a map whose structures.json names the countries they're built in, and only where the ground really does rise
/// on one side and fall on the other; most of the mountain has none.
extension RouteDressing {
    typealias RoadFrame = (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>)

    /// Which stretches of one road, near one chunk of it, are under a gallery. The road is taken in 160 m windows;
    /// a window is roofed when the slope suits along all of it, so every chunk (and every rider) agrees.
    struct Galleries {
        static let window = 160.0
        /// Its measures across the road from the centre line, towards the hill: its wall, its columns on the open side
        /// (negative: towards the valley), how far at most its roof runs back into the slope (`reach`), and how high it is
        /// inside.
        static let wall = RouteMap.halfWidth + 1.0
        static let open = -(RouteMap.halfWidth + 1.5)
        static let back = RouteMap.halfWidth + 30
        static let height = GalleryDesign.inside
        private var first = 0
        private var sides: [Float?] = []

        init(_ w: WorldModel, _ road: Road, _ a: Double, _ b: Double) {
            let countries = Set(RouteDressing.structures(w.design)?.galleries ?? [])
            guard !countries.isEmpty, road.site == nil else { return }
            // Nowhere but the mountains: a chunk with no road in their country has nothing to work out.
            guard [a, (a + b) / 2, b].contains(where: { Self.mountain(w, road, $0, countries) }) else { return }
            let lo = Int(a / Self.window) - 1, hi = Int(b / Self.window) + 1
            first = lo
            sides = (lo...hi).map { Self.suits(w, road, $0, countries) }
        }

        /// The side the hill is on (1 right, −1 left) where the road at `s` is under a gallery, or nil.
        func side(_ s: Double) -> Float? {
            guard !sides.isEmpty, s >= 0 else { return nil }
            let i = Int(s / Self.window) - first
            return i >= 0 && i < sides.count ? sides[i] : nil
        }

        /// One whole gallery: from where to where along its road, the side its hill is on, how it's built, and the name over
        /// its portals, if the map names its galleries.
        struct Run: Sendable {
            var from: Double
            var to: Double
            var hill: Float
            var design: GalleryDesign
            var name: String?
        }
        private struct Runs: @unchecked Sendable {
            weak var world: WorldModel?
            var at: [SIMD2<Int32>: Run] = [:]
        }
        private static let runs = LockedBox(Runs())

        /// The gallery over the road at `s`. Its design is one of the book's that suit the height it's at, by the number of
        /// the spot it begins at, so it's the same one from every chunk and in every ride.
        static func run(_ w: WorldModel, _ road: Road, _ s: Double) -> Run? {
            let m = Int(s / window), key = SIMD2(Int32(road.id), Int32(m))
            if let hit = runs.withLock({ $0.world === w ? $0.at[key] : nil }) { return hit }
            let book = RouteDressing.structures(w.design), countries = Set(book?.galleries ?? [])
            guard !countries.isEmpty, road.site == nil, s >= 0, let hill = suits(w, road, m, countries) else { return nil }
            var lo = m, hi = m
            while suits(w, road, lo - 1, countries) == hill { lo -= 1 }
            while suits(w, road, hi + 1, countries) == hill { hi += 1 }
            let from = Double(lo) * window, to = Double(hi + 1) * window
            let spot = road.frame(from).p, snowy = road.frame((from + to) / 2).p.y > w.snowline - 60
            let fit = (VergeLook.book?.galleries.designs ?? []).filter { $0.snowy == nil || $0.snowy == snowy }
            // (Never the last one's again, where that's near: a climb with several shows them in turn.)
            let last = stride(from: lo - 1, through: max(lo - 12, 0), by: -1).first { suits(w, road, $0, countries) != nil }
                .flatMap { run(w, road, (Double($0) + 0.5) * window) }?.design.name
            var i = min(Int(spotRoll(spot, 971) * Float(fit.count)), fit.count - 1)
            if fit.count > 1, fit[i].name == last { i = (i + 1) % fit.count }
            let design = fit.isEmpty ? GalleryDesign(name: "plain") : fit[i]
            let names = book?.galleryNames ?? []
            let out = Run(from: from, to: to, hill: hill, design: design, name: names.isEmpty ? nil : names[(lo + abs(road.id) * 7) % names.count])
            runs.withLock {
                if $0.world !== w { $0 = Runs(world: w) }
                for k in lo...hi { $0.at[SIMD2(Int32(road.id), Int32(k))] = out }
            }
            return out
        }

        /// How light what's under the roof at `s` is against deep inside: lighter towards a mouth.
        static func daylight(_ run: Run?, _ s: Double) -> Float {
            guard let run, run.design.mouth > 0 else { return 1 }
            return 1 + run.design.mouth * exp(-Float(max(min(s - run.from, run.to - s), 0)) / 9)
        }

        /// Where the hillside met the roofs measured so far, in the world last asked about: each 2 m step of a gallery asks
        /// again for its neighbours'.
        private struct Spot: Hashable { var road: Int, s: Double, hill: Float }
        private struct Met: @unchecked Sendable {
            weak var world: WorldModel?
            var at: [Spot: Float] = [:]
        }
        private static let met = LockedBox(Met())

        /// How far from the road's middle the roof runs back at `s`: to where the hillside comes up to it, or to `back`
        /// where it doesn't. Evened out over a few metres of the road, so its edge isn't jagged.
        static func reach(_ w: WorldModel, _ road: Road, _ s: Double, hill: Float) -> Float {
            func meets(_ s: Double) -> Float {
                let key = Spot(road: road.id, s: s, hill: hill)
                if let hit = met.withLock({ $0.world === w ? $0.at[key] : nil }) { return hit }
                let far = measure(s)
                met.withLock {
                    if $0.world !== w { $0 = Met(world: w) }
                    $0.at[key] = far
                }
                return far
            }
            func measure(_ s: Double) -> Float {
                let fr = road.frame(min(max(s, 0), road.line.length))
                let roof = fr.p.y + height + 0.9
                var o = wall + 2, under: Float?
                while o < back {
                    let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (o * hill)
                    let over = w.ground(q.x, q.z).h - roof
                    if over >= 0 { return under.map { o - 3 * over / max(over - $0, 0.01) } ?? o }
                    under = over
                    o += 3
                }
                return back
            }
            return (meets(s - 4) + meets(s) + meets(s + 4)) / 3
        }

        /// Where the roof's far edge, `reach` metres from the middle of the road at frame `fr`, meets the hillside: just
        /// under the slope where the hill is there to take it, never lower than the roof nor more than 12 m above it.
        static func roofBack(_ w: WorldModel, _ fr: RoadFrame, reach: Float, hill: Float) -> SIMD3<Float> {
            let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (reach * hill)
            let y = min(max(w.ground(q.x, q.z).h - 0.4, fr.p.y + height + 0.9), fr.p.y + height + 12)
            return SIMD3(q.x, y, q.z)
        }

        private static func mountain(_ w: WorldModel, _ road: Road, _ s: Double, _ countries: Set<Biome>) -> Bool {
            countries.contains(w.dominant(w.biomeWeights(line: road.id, s: min(max(s, 0), road.line.length))))
        }

        private static func suits(_ w: WorldModel, _ road: Road, _ m: Int, _ countries: Set<Biome>) -> Float? {
            let s0 = Double(m) * window
            guard s0 >= 80, s0 + window <= road.line.length - 80 else { return nil }
            let hw = RouteMap.halfWidth
            var side: Float = 0
            for i in 0...4 {
                let s = s0 + Double(i) * window / 4
                guard mountain(w, road, s, countries) else { return nil }
                let f = road.frame(s)
                let p = SIMD2(f.p.x, f.p.z)
                guard !w.inSpan(p, within: 40), !w.inVillage(p), clear(w, road, s, f.p, 22),
                      !w.route.crossings.contains(where: { simd_distance(p, $0.point) < $0.groundReach + 40 }) else { return nil }
                // The ground keeps to the road's level for a few metres either side, then the mountainside takes over:
                // 35 m out it must be well above the road on one side and well below it on the other.
                let right = w.ground(p.x + f.r.x * (hw + 35), p.y + f.r.y * (hw + 35)).h - f.p.y
                let left = w.ground(p.x - f.r.x * (hw + 35), p.y - f.r.y * (hw + 35)).h - f.p.y
                let here: Float
                if right >= 6, left <= -4 { here = 1 } else if left >= 6, right <= -4 { here = -1 } else { return nil }
                if side != 0, side != here { return nil }
                side = here
            }
            return side
        }
    }

    /// The ground one 2 m step of a gallery takes from `s` (`galleryStep`'s measures, for `KeepOut`): from the steep
    /// ground below its columns, where nobody stands to watch, across the road under its roof to the back of its wall;
    /// and its roof's slab running back over the hillside, in three bands, each up to the slab's height there (so the
    /// ground above it, where a hairpin's upper leg may pass, stays open).
    static func galleryGround(_ w: WorldModel, _ road: Road, _ s: Double, hill: Float) -> [Footprint] {
        let hw = RouteMap.halfWidth
        let f = road.frame(s), g = road.frame(min(s + 2, road.line.length))
        let low = min(f.p.y, g.p.y), high = max(f.p.y, g.p.y)
        let wall = Galleries.wall, eaves = Galleries.height + 0.9
        let back0 = Galleries.reach(w, road, s, hill: hill), back1 = Galleries.reach(w, road, min(s + 2, road.line.length), hill: hill)
        let back = max(back0, back1)
        // (A portal stands higher than the roof behind it.)
        let run = Galleries.run(w, road, s)
        let crown = run.map { s <= $0.from || s + 2 >= $0.to ? max(Galleries.height + $0.design.portal.crown + $0.design.portal.raised - eaves, 0) : 0 } ?? 0
        // Each a little longer than its step: the columns and the pilasters stand astride a step's start, and the portal
        // and its wing wall at the ends.
        let pad: Float = 0.8
        var out = [across(f, g, from: -(hw + 7) * hill, to: (wall + 0.6) * hill, y0: low - 4, y1: high + eaves + 0.3 + crown, "gallery", pad: pad)]
        let top = max(Galleries.roofBack(w, f, reach: back0, hill: hill).y - f.p.y, Galleries.roofBack(w, g, reach: back1, hill: hill).y - g.p.y)
        for k in 0..<3 {
            let t0 = Float(k) / 3, t1 = Float(k + 1) / 3
            // The slab climbs from the wall's top to its back: highest at the band's far edge.
            let slab = eaves + (top - eaves) * t1
            out.append(across(f, g, from: (wall + (back - wall) * t0) * hill, to: (wall + (back - wall) * t1) * hill,
                              y0: low - 4, y1: high + slab + 0.6, "gallery roof", pad: pad))
        }
        return out
    }
}
