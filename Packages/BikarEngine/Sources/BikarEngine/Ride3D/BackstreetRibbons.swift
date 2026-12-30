import Foundation
import simd
import BikarCore
import BikarModelKit

/// The back streets near a road, laid as ribbons on the drawn ground: tarmac, a kerb each side and the pavement behind
/// it, in the plan's own ground colours (`BackstreetPlan.ground`). The ground's vertices are too far apart to carry a 12 m
/// street, so by themselves its streets are smears; further off, that's all there is of them.
extension Backstreets {
    /// How far from a road a street is laid as a ribbon.
    static let ribbonReach: Float = 110

    /// A street's cross-section and how it lies on the ground.
    struct Ribbon {
        /// Metres from its middle: the pavements' backs, the kerbs and the middle.
        let columns: [Float]
        /// Metres from a crossing's middle to where a street's own ribbon starts.
        var corner: Float { columns[4] }
        let tarmac: (edge: SIMD3<Float>, middle: SIMD3<Float>)
        let pavement: (kerb: SIMD3<Float>, back: SIMD3<Float>)
        static let lift: Float = 0.07
        static let kerb: Float = 0.12

        init?(_ plan: BackstreetPlan) {
            guard let g = plan.ground, let s0 = g.street.first, let s1 = g.street.last, let p0 = g.pavement.first, let p1 = g.pavement.last else { return nil }
            let half = Float(plan.street / 2), out = half + Float(g.walk)
            columns = [-out, -half, 0, half, out]
            tarmac = (Atmosphere.lin(s0), Atmosphere.lin(s1))
            pavement = (Atmosphere.lin(p1), Atmosphere.lin(p0))
        }
    }

    /// The part of a line from `t0` to `t1` that's open, by its ends: all of it, nothing, or from one end to where it's
    /// stopped, found to about half a metre.
    static func stretch(_ t0: Float, _ t1: Float, open: (Float) -> Bool) -> (Float, Float)? {
        let a = open(t0), b = open(t1)
        if a && b { return (t0, t1) }
        guard a || b else { return nil }
        var inside = a ? t0 : t1, outside = a ? t1 : t0
        for _ in 0..<5 {
            let m = (inside + outside) / 2
            if open(m) { inside = m } else { outside = m }
        }
        return a ? (t0, inside) : (inside, t1)
    }

    /// Lays the ribbons of the streets on two sides of each of `cells`, and the crossing at the corner between them, whose
    /// nearest road is this chunk's (`mine`).
    static func ribbons(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ grid: BackstreetGrid, _ cells: [BackstreetGrid.Cell],
                        ground: Landmarks.CityBuild.DrawnGround, mine: (Int, Double) -> Bool) {
        // (Not on ground built of blocks: a street there would climb every step.)
        guard w.blocks == nil, let look = Ribbon(grid.plan) else { return }
        let half = Float(grid.plan.block) / 2, cols = look.columns, country = grid.country.rawValue
        let hw = RouteMap.halfWidth
        guard half > look.corner * 1.5 else { return }
        let placed = MapPlacements.plan(w)
        // Each corner is asked for by the pieces either side of it and ahead: worked out once.
        var opens: [SIMD2<Float>: Bool] = [:], heights: [SIMD2<Float>: Float] = [:]

        /// Whether a street runs over a point: clear of the ridden roads and their pavements, of the water and a quay at
        /// its edge, in the town, and not on what the map places.
        func open(_ p: SIMD2<Float>) -> Bool {
            if let hit = opens[p] { return hit }
            let made = runs(over: p)
            opens[p] = made
            return made
        }
        func runs(over p: SIMD2<Float>) -> Bool {
            guard w.index.nearest(p, within: hw + 4.3) == nil, w.shoreDistance(p, limit: 20) > WaterQuay.strip + 3 else { return false }
            guard w.fields.sample(p).weights[country] >= BackstreetGrid.builtFrom, w.lakes.isEmpty || w.lakes.signedDistance(p, band: 8) > 6 else { return false }
            return !placed.clears(p) && !w.inSpan(p, within: 12) && (w.village(at: p).map { RouteDressing.isQuay(w, $0.village) } ?? true)
        }
        /// The ribbon's height at a point: a few centimetres over the drawn ground, and over the bulge of it between this
        /// point and the ones round it.
        func height(_ p: SIMD2<Float>) -> Float {
            if let hit = heights[p] { return hit }
            let y = ground.at(p)
            var bulge: Float = 0
            for e in [grid.along, grid.along * -1, grid.across, grid.across * -1] {
                bulge = max(bulge, ground.at(p + e * 3) - (y + ground.at(p + e * 6)) / 2)
            }
            let made = y + min(bulge, 0.4) + Ribbon.lift
            heights[p] = made
            return made
        }
        func on(_ p: SIMD2<Float>, up: Float = 0) -> SIMD3<Float> { SIMD3(p.x, height(p) + up, p.y) }
        /// A piece facing up: the left end and the right of its near edge, then of its far one.
        func lay(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ left: SIMD3<Float>, _ right: SIMD3<Float>) {
            let i = [ch.props.vertex(a, left), ch.props.vertex(b, right), ch.props.vertex(c, left), ch.props.vertex(d, right)]
            ch.props.quad(i[0], i[1], i[2], i[3])
        }
        /// A kerb's face under the pavement's edge from `a` to `b`, seen from the right going that way (or the left).
        func kerb(_ a: SIMD3<Float>, _ b: SIMD3<Float>, right: Bool) {
            let down = SIMD3<Float>(0, Ribbon.kerb + 0.02, 0), (p, q) = right ? (a, b) : (b, a), c = look.pavement.kerb
            let i = [p, q, p - down, q - down].map { ch.props.vertex($0, c) }
            ch.props.quad(i[0], i[1], i[2], i[3])
        }

        /// One street from `t0` to `t1`: `at` is the point a way along it and to its right; whether it has a pavement each side.
        func street(_ t0: Float, _ t1: Float, left: Bool, right: Bool, depth: Int = 0, at: (Float, Float) -> SIMD2<Float>) {
            // Shorter pieces where the ground rises through a straight one.
            if depth < 2 {
                for o in [cols[1], cols[2], cols[3]] {
                    let y0 = height(at(t0, o)), y1 = height(at(t1, o))
                    let quarters: [Float] = [0.25, 0.5, 0.75]
                    let through = quarters.contains { (k: Float) -> Bool in
                        let under = ground.at(at(t0 + (t1 - t0) * k, o)), over = y0 + (y1 - y0) * k
                        return under + 0.02 > over
                    }
                    if through {
                        let m = (t0 + t1) / 2
                        street(t0, m, left: left, right: right, depth: depth + 1, at: at)
                        street(m, t1, left: left, right: right, depth: depth + 1, at: at)
                        return
                    }
                }
            }
            let ends = cols.map { o in stretch(t0, t1) { open(at($0, o)) } }
            for k in 0..<4 where (k > 0 || left) && (k < 3 || right) {
                guard let a = ends[k], let b = ends[k + 1] else { continue }
                let walk = k == 0 || k == 3, up: Float = walk ? Ribbon.kerb : 0
                // A pavement's back is down on the ground; its front is the kerb.
                let p = on(at(a.0, cols[k]), up: k == 0 ? 0 : up), q = on(at(b.0, cols[k + 1]), up: k == 3 ? 0 : up)
                let r = on(at(a.1, cols[k]), up: k == 0 ? 0 : up), s = on(at(b.1, cols[k + 1]), up: k == 3 ? 0 : up)
                switch k {
                case 0: lay(p, q, r, s, look.pavement.back, look.pavement.kerb); kerb(q, s, right: true)
                case 3: lay(p, q, r, s, look.pavement.kerb, look.pavement.back); kerb(p, r, right: false)
                case 1: lay(p, q, r, s, look.tarmac.edge, look.tarmac.middle)
                default: lay(p, q, r, s, look.tarmac.middle, look.tarmac.edge)
                }
            }
        }

        for cell in cells {
            guard w.fields.sample(grid.point(cell, SIMD2(half, half))).weights[country] > 0.3 else { continue }
            func beside(_ i: Float, _ j: Float) -> BackstreetGrid.Cell { grid.cell(at: grid.point(cell, SIMD2(i, j) * half * 2)).cell }
            func owned(_ at: SIMD2<Float>) -> Bool { w.index.nearest(grid.point(cell, at), within: ribbonReach).map { mine($0.line, Double($0.s)) } ?? false }
            let own = !grid.isPark(cell), run = half - look.corner, pieces = max(Int((run * 2 / 12).rounded(.up)), 1)
            let east = !grid.isPark(beside(1, 0)), south = !grid.isPark(beside(0, 1))
            func whole(left: Bool, right: Bool, _ at: @escaping (Float, Float) -> SIMD2<Float>) {
                for n in 0..<pieces {
                    street(-run + run * 2 * Float(n) / Float(pieces), -run + run * 2 * Float(n + 1) / Float(pieces), left: left, right: right, at: at)
                }
            }
            // The street on its far side along the plan, which runs across it; and the one across, which runs along.
            if owned(SIMD2(half, 0)) { whole(left: east, right: own) { grid.point(cell, SIMD2(half - $1, $0)) } }
            if owned(SIMD2(0, half)) { whole(left: own, right: south) { grid.point(cell, SIMD2($0, half + $1)) } }
            // The crossing at the corner between them.
            guard owned(SIMD2(half, half)) else { continue }
            let far = !grid.isPark(beside(1, 1))
            func at(_ i: Int, _ j: Int) -> SIMD2<Float> { grid.point(cell, SIMD2(half + cols[i], half + cols[j])) }
            let clear = (0..<5).map { i in (0..<5).map { j in open(at(i, j)) } }
            for i in 0..<4 {
                for j in 0..<4 where clear[i][j] && clear[i + 1][j] && clear[i][j + 1] && clear[i + 1][j + 1] {
                    let outerI = i == 0 || i == 3, outerJ = j == 0 || j == 3
                    guard outerI && outerJ else {
                        let left = j == 2 ? look.tarmac.middle : look.tarmac.edge, right = j == 1 ? look.tarmac.middle : look.tarmac.edge
                        lay(on(at(i, j)), on(at(i, j + 1)), on(at(i + 1, j)), on(at(i + 1, j + 1)), left, right)
                        continue
                    }
                    // A corner of pavement, kerbed on its two sides to the streets, unless it's a park's.
                    guard i == 0 ? (j == 0 ? own : south) : (j == 0 ? east : far) else { continue }
                    func up(_ i: Int, _ j: Int) -> SIMD3<Float> { on(at(i, j), up: i == 0 || i == 4 || j == 0 || j == 4 ? 0 : Ribbon.kerb) }
                    lay(up(i, j), up(i, j + 1), up(i + 1, j), up(i + 1, j + 1), look.pavement.back, look.pavement.back)
                    if j == 0 { kerb(up(i, 1), up(i + 1, 1), right: true) } else { kerb(up(i, 3), up(i + 1, 3), right: false) }
                    if i == 0 { kerb(up(1, j), up(1, j + 1), right: false) } else { kerb(up(3, j), up(3, j + 1), right: true) }
                }
            }
        }
    }
}
