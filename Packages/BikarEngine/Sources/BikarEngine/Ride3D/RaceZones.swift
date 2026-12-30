import Foundation
import simd
import BikarCore
import BikarModelKit

/// Where the race's own furniture stands beside each ridden road: the arches and their feet, the power-up gates, the
/// fork gantries, the banners on posts (distance markers, climb boards, the junction chevrons), the crowd barriers and
/// the sponsors' boards, and the crowds at the start, the finish and up the climbs. Worked out once per world from the
/// course, by the same intervals `RouteDressing.events` places it with, so the two always agree.
///
/// The rule: race furniture wins. Street life (parked vehicles, phone boxes, flags, roadside trees, café tables,
/// stalls, kerbside cars, scenes and benches) keeps out of the band between the kerb and the furniture's far edge,
/// wherever there is race furniture, with a margin round it. Every street-life placer asks `blocks`. The answer
/// depends only on the road and the distance along it, so chunks built apart (and in parallel) agree at their edges.
/// The race furniture itself is never moved for street life.
struct RaceZones: Sendable {
    struct Span: Sendable {
        /// Along the road (its own distance): where the furniture starts and ends.
        var s0: Double
        var s1: Double
        /// From the road's centre line out to the furniture's far edge.
        var reach: Float
        /// 1 only the right of the road, −1 only the left, 0 both.
        var side: Float = 0
        /// What stands there: a thing at a point (an arch, a gate, a gantry, a banner on its post), a run of barriers
        /// or boards along the kerb, or a crowd.
        enum Kind: Sendable { case point, line, crowd }
        var kind: Kind = .point
    }

    /// Street life keeps this much further off than the furniture itself, along the road and across it.
    static let marginAlong: Double = 1.5
    static let marginAcross: Float = 0.5

    /// Each ridden road's spans (by road id, as `RouteDressing.Road.id`), in order along it.
    private(set) var roads: [Int: [Span]] = [:]
    /// A lap's length, for the roads that come round to their start (a span near the end reaches over it).
    private var periods: [Int: Double] = [:]
    /// Every span sampled each metre along its road (margin included), by 16 m cell: for asking about a point in the
    /// world beside whichever roads it's near (two roads meet at a junction; a side road runs past a finish).
    private var samples: [SIMD2<Int32>: [Sample]] = [:]
    private struct Sample: Sendable {
        var p: SIMD2<Float>
        var d: SIMD2<Float>
        var reach: Float
        var side: Float
        var kind: Span.Kind
        /// Half of how far apart this sample and the next are at the band's outer edge: half a metre on a straight, and more
        /// round the outside of a bend, where they fan out (over two metres apart outside a hairpin).
        var half: Float
    }
    private static let cell: Float = 16
    private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down))) }
    /// The furthest any furniture reaches from its road's centre line.
    private(set) var maxReach: Float = 0

    var isEmpty: Bool { roads.values.allSatisfy(\.isEmpty) }

    func spans(road: Int) -> [Span] { roads[road] ?? [] }

    /// Whether something beside road `road`, from `s0` to `s1` along it, on `side` (1 right, −1 left) and coming in
    /// to `inner` metres from the road's centre line, would stand in the race furniture's band.
    func blocks(road: Int, s0: Double, s1: Double, side: Float, inner: Float, only kinds: Set<Span.Kind>? = nil) -> Bool {
        guard let list = roads[road], !list.isEmpty, inner < maxReach + Self.marginAcross else { return false }
        let period = periods[road]
        for sp in list {
            if let kinds, !kinds.contains(sp.kind) { continue }
            if sp.side != 0, side != 0, sp.side != side { continue }
            guard inner < sp.reach + Self.marginAcross else { continue }
            let a = sp.s0 - Self.marginAlong, b = sp.s1 + Self.marginAlong
            if s1 >= a && s0 <= b { return true }
            if let period, (s1 + period >= a && s0 + period <= b) || (s1 - period >= a && s0 - period <= b) { return true }
        }
        return false
    }

    /// How far out the band reaches (from the centre line, margin included) anywhere from `s0` to `s1` on `side`, or 0
    /// where there's no race furniture: a house in a band stands back behind it. `only`: of these kinds of furniture.
    func reach(road: Int, s0: Double, s1: Double, side: Float, only kinds: Set<Span.Kind>? = nil) -> Float {
        guard let list = roads[road], !list.isEmpty else { return 0 }
        let period = periods[road]
        var out: Float = 0
        for sp in list {
            if let kinds, !kinds.contains(sp.kind) { continue }
            if sp.side != 0, side != 0, sp.side != side { continue }
            let a = sp.s0 - Self.marginAlong, b = sp.s1 + Self.marginAlong
            var hit = s1 >= a && s0 <= b
            if let period, !hit { hit = (s1 + period >= a && s0 + period <= b) || (s1 - period >= a && s0 - period <= b) }
            if hit { out = max(out, sp.reach + Self.marginAcross) }
        }
        return out
    }

    /// The same for something centred `offset` metres out on `side` at `s`, reaching `halfAlong` either way along the
    /// road and `halfAcross` either way across it.
    func blocks(road: Int, s: Double, side: Float, offset: Float, halfAlong: Float, halfAcross: Float) -> Bool {
        blocks(road: road, s0: s - Double(halfAlong), s1: s + Double(halfAlong), side: side, inner: offset - halfAcross)
    }

    /// Whether something standing at `p` (ground x/z) and reaching `radius` round it is in the band beside whichever
    /// ridden road is nearest: for the placers that work in the world rather than along a road (London's mapped
    /// street furniture and trees, Velora's scenes).
    func blocks(_ w: WorldModel, _ p: SIMD2<Float>, radius: Float, only kinds: Set<Span.Kind>? = nil) -> Bool {
        guard !samples.isEmpty else { return false }
        let r = maxReach + Self.marginAcross + radius
        let lo = Self.key(p - SIMD2(repeating: r)), hi = Self.key(p + SIMD2(repeating: r))
        for j in lo.y...hi.y {
            for i in lo.x...hi.x {
                guard let list = samples[SIMD2(i, j)] else { continue }
                for q in list {
                    if let kinds, !kinds.contains(q.kind) { continue }
                    let v = p - q.p
                    guard abs(simd_dot(v, q.d)) < q.half + radius else { continue }
                    let across = simd_dot(v, SIMD2(-q.d.y, q.d.x))
                    if q.side != 0, (across < 0 ? -1 : 1) != q.side { continue }
                    if abs(across) - radius < q.reach + Self.marginAcross { return true }
                }
            }
        }
        return false
    }

    /// Whether a footprint stands in a band: by its middle and, for a rectangle, its corners.
    func blocks(_ w: WorldModel, _ f: Footprint) -> Bool {
        if blocks(w, f.centre, radius: f.circle ? f.radius : min(f.half.x, f.half.y)) { return true }
        return !f.circle && f.corners.contains { blocks(w, $0, radius: 0.05) }
    }

    // MARK: Working it out

    private static let cache = LockedBox<(key: String, zones: RaceZones)?>(nil)

    /// `-bikar-no-race-zones` lets street life stand where it would without them, to see what they change.
    static let enabled = !ProcessInfo.processInfo.arguments.contains("-bikar-no-race-zones")

    /// The world's zones: worked out once and kept for the latest world (any thread).
    static func of(_ w: WorldModel) -> RaceZones {
        guard enabled else { return RaceZones() }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.zones }
        let zones = make(w)
        cache.withLock { $0 = (w.key, zones) }
        return zones
    }

    static func make(_ w: WorldModel) -> RaceZones {
        var z = RaceZones()
        for road in RouteDressing.roads(w) where road.id < 1000 {
            let list = spans(w, road).sorted { $0.s0 < $1.s0 }
            z.roads[road.id] = list
            let len = road.line.length
            let wraps = w.route.wraps && road.fork == nil && len > 0
            if wraps { z.periods[road.id] = len }
            for sp in list {
                z.maxReach = max(z.maxReach, sp.reach)
                var t = sp.s0 - marginAlong
                while t <= sp.s1 + marginAlong {
                    var u = t
                    if wraps { u = u.truncatingRemainder(dividingBy: len); if u < 0 { u += len } }
                    if u >= 0, u <= len {
                        let f = road.frame(u)
                        let turn = simd_distance(f.d, road.frame(min(u + 1, len)).d)
                        let q = Sample(p: SIMD2(f.p.x, f.p.z), d: f.d, reach: sp.reach, side: sp.side, kind: sp.kind,
                                       half: 0.5 * (1 + min(turn, 0.3) * (sp.reach + marginAcross)))
                        z.samples[key(q.p), default: []].append(q)
                    }
                    t += 1
                }
            }
        }
        return z
    }

    /// One road's spans, from its course: `RouteDressing.events` piece by piece.
    private static func spans(_ w: WorldModel, _ road: RouteDressing.Road) -> [Span] {
        let hw = RouteMap.halfWidth
        let course = road.course
        let len = road.line.length
        guard len > 0 else { return [] }
        let lineEnd = road.offset + len
        let wraps = w.route.wraps && road.fork == nil
        func wrap(_ d: Double) -> Double {
            guard wraps else { return d }
            var x = d.truncatingRemainder(dividingBy: len)
            if x < 0 { x += len }
            return x
        }
        func s(_ d: Double) -> Double { wrap(d - road.offset) }
        var out: [Span] = []
        /// Something standing at course distance `d` (if it's on this road), `half` metres either way along it.
        func at(_ d: Double, half: Double, reach: Float, side: Float = 0) {
            let x = road.offset + wrap(d - road.offset)
            guard x >= road.offset, x <= lineEnd else { return }
            let sx = x - road.offset
            out.append(Span(s0: sx - half, s1: sx + half, reach: reach, side: side))
        }
        /// Something running from `a` to `b` along the road (its own distances), and `tail` metres on past the last
        /// piece it starts (a board is 5.8 m long, a barrier 2.4 m, a spectator stands up to a metre on).
        func along(_ a: Double, _ b: Double, reach: Float, tail: Double, kind: Span.Kind = .crowd, side: Float = 0) {
            // A stretch that wraps past the end of a lap (a finish at the lap's end) is its two pieces either side of
            // the line, as RouteDressing builds it.
            if b < a {
                along(a, len, reach: reach, tail: 0, kind: kind, side: side)
                along(0, b, reach: reach, tail: tail, kind: kind, side: side)
                return
            }
            let lo = max(a, 0), hi = min(b, len)
            guard hi > lo else { return }
            out.append(Span(s0: lo, s1: hi + tail, reach: reach, side: side, kind: kind))
        }
        // An inflatable arch: its feet are a tube 0.55 thick on a radius of hw + 1.4.
        let arch = hw + 1.95
        // Spectators stand a body's width either side of where they're put (`spectator`: shoulders, raised arms).
        let body: Float = 0.4
        /// How deep a crowd stands at its thickest (`crowdZone`: rows grow with the density, four at most).
        func crowd(_ density: Float, barrier: Bool) -> Float { hw + (barrier ? 1.8 : 0.9) + min(1 + density * 0.5, 4) + body }

        // The world is built once for every ride on its course, free or raced (a map's lap is both), so what's kept clear is
        // the furniture of every way it can be ridden (`RouteDressing.Race.possible`).
        let races = RouteDressing.Race.possible(w.course)
        // The arches and the forks' gantries over the road (`RouteDressing.overheads`): an arch's feet are a tube 0.55
        // thick on a radius of hw + 1.4, a gantry's steel legs 0.4 square at hw + 1.6.
        var overheads = Set<[Double]>()
        for race in races {
            for o in RouteDressing.overheads(w, road, race: race) where overheads.insert([o.s, o.isGantry ? 1 : 0]).inserted {
                let half = o.isGantry ? 0.4 : 0.6
                out.append(Span(s0: o.s - half, s1: o.s + half, reach: o.isGantry ? hw + 1.8 : arch))
            }
        }
        if road.fork == nil {
            // The power-up rings, hw + 0.6 round with a 0.22 tube.
            for g in RouteDressing.powerUpGates(course) { at(g, half: 0.3, reach: hw + 0.85) }
            // The distance markers: a pylon 1.9 m across at hw + 2.5, just behind a coast road's sea wall, on the right. Whichever units the
            // rider has, both sets are kept clear (the zones are the world's, not the rider's).
            for step in [1000.0, 1609.344] {
                var k = 1
                while Double(k) * step < (wraps ? len : course.totalLength) {
                    at(Double(k) * step, half: 0.2, reach: hw + 3.5, side: 1)
                    k += 1
                }
            }
        }
        // (Each climb once, however many laps come round to it.)
        for feat in RouteDressing.climbs(w, road) {
            // The climb's board: 7 m wide on a post at hw + 4, on the right.
            at(feat.start - 30, half: 0.3, reach: hw + 7.5, side: 1)
            let fenced = min(320, feat.length * 0.4)
            for stand in RouteDressing.climbCrowds(w, road, feat) {
                along(s(feat.start + stand.from), s(feat.start + stand.to), reach: crowd(stand.most, barrier: w.city != nil), tail: 1,
                      side: stand.sides.count == 1 ? stand.sides[0] : 0)
                // (Their car, parked behind them: `campCar`.)
                if stand.car { at(feat.start + (stand.from + stand.to) / 2, half: 3.2, reach: hw + 9, side: stand.sides[0]) }
            }
            along(s(feat.end - fenced), s(feat.end + 25), reach: crowd(12, barrier: true), tail: 1)
            // Barriers (feet 0.32 either side of hw + 1.1) and boards (hw + 0.9, leaning out 0.12, barriers in their gaps): inside the crowd's
            // band, but they run on past it where the crowd stops short.
            along(s(feat.end - fenced), s(feat.end - 110), reach: hw + 1.45, tail: 2.4, kind: .line)
            along(s(feat.end - 110), s(feat.end + 15), reach: hw + 1.45, tail: 5.8, kind: .line)
            // Out of a gathering's reach, its groups at the top and the buggies behind them (`Gathering.groups`): a
            // group 12 m along, as deep as a crowd at 6; its vehicle (a buggy's 3.7 m by 2.3) parked out beyond it.
            for g in Gathering.groups(w, road, top: s(feat.end), length: feat.length) {
                out.append(Span(s0: g.s - 6, s1: g.s + 7, reach: crowd(6, barrier: true), side: g.side, kind: .crowd))
                out.append(Span(s0: g.s - 3, s1: g.s + 3, reach: Gathering.parkedOut + 2.3, side: g.side))
            }
        }
        // Each sprint's last stretch (`RouteDressing.sprintStretches`), as `events` lays it.
        for sprint in RouteDressing.sprintStretches(w, road) {
            along(sprint.from, wrap(sprint.line + 30), reach: crowd(12, barrier: true), tail: 1)
            along(sprint.from, wrap(sprint.line - 60), reach: hw + 1.45, tail: 2.4, kind: .line)
            along(wrap(sprint.line - 60), wrap(sprint.line + 15), reach: hw + 1.45, tail: 5.8, kind: .line)
        }
        // A crowd watching where the road passes close by a gathering's set pieces (`Gathering.watches`), 50 m at a time.
        var g = 0.0
        while g < len {
            if Gathering.watches(w, road, g) { along(g, g + 50, reach: crowd(1.6, barrier: false), tail: 1) }
            g += 50
        }
        if road.fork == nil {
            // The crowds at each race's start and finish (a free ride's both on the line), as `RouteDressing.events` puts them.
            var ends = Set<[Double]>()
            for race in races {
                let start = race?.start ?? 0, finish = race?.finish ?? 0
                guard ends.insert([s(start), s(finish)]).inserted else { continue }
                along(s(start - 70), s(start + 130), reach: crowd(5, barrier: w.city != nil), tail: 1)
                along(s(finish - 330), s(finish + 60), reach: crowd(9, barrier: true), tail: 1)
                along(s(finish - 320), s(finish + 50), reach: hw + 1.45, tail: 5.8, kind: .line)
            }
        }
        // A city lap's barriers (`RouteDressing.lapBarriers`): nearly the whole lap, feet 0.32 either side of hw + 1.1.
        for run in RouteDressing.lapBarriers(w, road) {
            out.append(Span(s0: run.lowerBound, s1: run.upperBound + 2.4, reach: hw + 1.45, kind: .line))
        }
        // The chevrons where a branch parts from the main road: a post and a 3 m board between the two; kept clear along
        // both roads (the roadside along the main road stands in the same gore).
        if road.fork == nil {
            let main = w.route.main
            for branch in RouteDressing.roads(w) {
                guard let fork = branch.fork else { continue }
                var t = 20.0
                while t < 400 {
                    let pm = main.point(fork.start + t), pb = branch.line.point(t)
                    let gap = simd_distance(pm, pb)
                    if gap > 17 {
                        let f = road.frame(wrap(fork.start + t))
                        let side: Float = simd_dot(f.r, SIMD2(pb.x - pm.x, pb.z - pm.z)) >= 0 ? 1 : -1
                        at(fork.start + t, half: 0.3, reach: gap / 2 + 1.6, side: side)
                        break
                    }
                    t += 5
                }
            }
        }
        if let fork = road.fork {
            let main = w.route.main
            var t = 20.0
            while t < 400 {
                let pm = main.point(fork.start + t), pb = road.line.point(t)
                let gap = simd_distance(pm, pb)
                if gap > 17 {
                    let f = road.frame(t)
                    let side: Float = simd_dot(f.r, SIMD2(pm.x - pb.x, pm.z - pb.z)) >= 0 ? 1 : -1
                    out.append(Span(s0: t - 0.3, s1: t + 0.3, reach: gap / 2 + 1.6, side: side))
                    break
                }
                t += 5
            }
        }
        return out
    }
}
