import Foundation
import simd
import BikarCore

/// Where the roads meet, marked as a road built for cars is. At every junction one road has the right of way and the
/// others give way to it:
///
/// - The two are one paved surface. The road that gives way takes the other's height where they meet, corner by corner
///   across it, and eases back to its own beyond; under the other it's a few centimetres down. So nothing of it comes up
///   through the other, and the ground, which keeps under the lower of the two, never comes up through it.
/// - Each corner between their edges is rounded with a paved flare (`Corner`), wide where the roads part gently and tight
///   in a fork's nose. The edge lines follow it from the one road's edge to the other's, and stay open across the mouth.
/// - The road with the right of way keeps its centre line through the junction. The other's stops short of it, and a
///   double broken line across its lane coming in (the one traffic drives on: the left in Britain and Ireland, the right
///   elsewhere) marks where it gives way, unless the two meet at a shallow angle (a fork leaving, a branch rejoining).
///   Where one road runs on top of another (a street ridden there and back), the edges follow the outside of both and
///   the lower road's centre line isn't drawn.
/// - In a city, a side street's mouth breaks the pavement either side of it, the edge line runs on across it broken, and
///   it carries its own give-way line.
///
/// Which road has the right of way: one running through the junction over one that ends in it; then the road the lap
/// rides over a fork's branch, and a branch over the map's other roads; then the lower id; then (a road crossing
/// itself) the earlier pass. Worked out once per world (`of`), so every chunk of every road agrees.
struct RoadJunctions: Sendable {
    /// How one side of a road's edge line is drawn along a stretch.
    enum Edge: Sendable, Equatable {
        case solid
        /// None, across the mouth of a road that gives way and round its flared corners.
        case open
        /// A broken line, across the mouth of a city's side street.
        case dashed
        /// None: it lies on another road's carriageway (or runs alongside the edge of one with the right of way).
        case off
    }

    /// The paved flare in one corner of a junction, between two roads' edges.
    struct Corner: Sendable {
        /// Where the two edges cross, along the road with the right of way (it's drawn with that stretch of it).
        var s: Double
        /// The other road, and where on it the flare ends.
        var minor: Int
        var minorS: Double
        /// The flare's kerb, from the one road's edge round to the other's; which way is off the road at each point of it;
        /// and whether it has an edge line there (not on a third road's carriageway).
        var arc: [SIMD3<Float>]
        var out: [SIMD2<Float>]
        var line: [Bool]
        /// Along the two roads' edges, a hand's width in: a point for each of `arc`'s.
        var inner: [SIMD3<Float>]

        func contains(_ q: SIMD2<Float>) -> Bool {
            let ring = arc + inner.reversed()
            var inside = false, j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.z > q.y) != (b.z > q.y), q.x < (b.x - a.x) * (q.y - a.z) / (b.z - a.z) + a.x { inside.toggle() }
                j = i
            }
            return inside
        }
    }

    /// What one road does where it meets others.
    struct Marks: Sendable {
        /// Stretches of each side's edge (−1 left, +1 right) that aren't solid, in order along it.
        var gaps: [(side: Float, s0: Double, s1: Double, edge: Edge)] = []
        /// Stretches without its centre line (`s0..<s1`).
        var noLine: [(s0: Double, s1: Double)] = []
        /// How far under its own height it's drawn (over it, if negative) to join the roads it gives way to: every `step`
        /// metres from its start, `across` places from its left edge to its right (empty: nowhere).
        var drops: [Float] = []
        /// The stretches where it's drawn off its own height.
        var shaped: [(s0: Double, s1: Double)] = []
        /// The flared corners along it, where it has the right of way.
        var corners: [Corner] = []
        /// Stretches of each side's pavement (a city street's) that would lie on another road or across a side street.
        var noPavement: [(side: Float, s0: Double, s1: Double)] = []
        /// Through those stretches, every half metre (from a metre before to a metre after), what's left of the pavement
        /// across it: from its kerb at the road's edge to its back, less where another road's carriageway or a side
        /// street's lies on it (each interval in metres from this road's middle), so it's cut along that road's edge.
        var pavementRows: [(side: Float, s: Double, kept: [ClosedRange<Float>])] = []
        /// Road paint drawn with the stretch of this road at `s` (give-way lines at the mouths along it): quads, their
        /// corners in `MeshData.panel`'s order.
        var paint: [(s: Double, quad: [SIMD3<Float>])] = []

        func edge(_ side: Float, _ s: Double) -> Edge {
            for g in gaps where g.side == side && s >= g.s0 && s < g.s1 { return g.edge }
            return .solid
        }
        func lineOff(_ s: Double) -> Bool { noLine.contains { s >= $0.s0 && s < $0.s1 } }
        /// How far under its own height it's drawn at `s`, `x` across it (−1 its left edge, 1 its right).
        func drop(_ s: Double, _ x: Float) -> Float {
            guard !drops.isEmpty else { return 0 }
            let n = RoadJunctions.across, rows = drops.count / n
            let v = max(s / RoadJunctions.step, 0)
            let i = min(Int(v), rows - 1), j = min(i + 1, rows - 1), f = min(Float(v - Double(i)), 1)
            let u = min(max((x + 1) / 2, 0), 1) * Float(n - 1)
            let k = min(Int(u), n - 2), g = u - Float(k)
            func row(_ r: Int) -> Float { drops[r * n + k] * (1 - g) + drops[r * n + k + 1] * g }
            return row(i) * (1 - f) + row(j) * f
        }
        func isShaped(_ s: Double) -> Bool { shaped.contains { s >= $0.s0 - 1e-6 && s <= $0.s1 + 1e-6 } }
        /// Whether the kerb on `side` runs unbroken from `s0` to `s1`: no side street's mouth or other road meets it there,
        /// so something can stand at it (a lamp, a parked bus).
        func kerbside(_ side: Float, _ s0: Double, _ s1: Double) -> Bool {
            !gaps.contains { $0.side == side && $0.s1 > s0 && $0.s0 < s1 }
                && !noPavement.contains { $0.side == side && $0.s1 > s0 && $0.s0 < s1 }
        }
        /// The pavement's rows from `s0` to `s1` on `side` where it's cut (`pavementRows`), in order; empty where it's whole.
        func pavementRows(_ side: Float, _ s0: Double, _ s1: Double) -> [(s: Double, kept: [ClosedRange<Float>])] {
            pavementRows.filter { $0.side == side && $0.s >= s0 - 1e-6 && $0.s <= s1 + 1e-6 }.map { ($0.s, $0.kept) }
        }
        func pavement(_ side: Float, _ s: Double) -> Bool { !noPavement.contains { $0.side == side && s >= $0.s0 && s < $0.s1 } }
        /// Where along the road anything here changes after `s` (an edge, a line), so a row of the road lands on it.
        func nextChange(after s: Double) -> Double? {
            var best: Double?
            for v in noLine.flatMap({ [$0.s0, $0.s1] }) + gaps.flatMap({ [$0.s0, $0.s1] }) + shaped.flatMap({ [$0.s0, $0.s1] }) where v > s + 1e-6 { best = min(best ?? v, v) }
            return best
        }
        /// Whether the edge on `side` opens onto another road's carriageway at `s` (a mouth, a fork, a crossing).
        func open(_ side: Float, _ s: Double) -> Bool { edge(side, s) != .solid }
    }

    /// One road meeting another (the tests and the junction camera).
    struct Meeting: Sendable {
        enum Kind: String, Sendable {
            /// A road ending at another at a good angle.
            case tee
            /// Two roads crossing on the level.
            case cross
            /// Two roads meeting at a shallow angle, or one running on another.
            case merge
            /// A city's side street opening onto the road.
            case street
        }
        var kind: Kind
        var major: Int
        var majorS: Double
        /// The road giving way (`-2`: a city's side street).
        var minor: Int
        var minorS: Double
        var at: SIMD3<Float>
        /// Between the two roads, 0 (alongside) to 90 degrees (square).
        var angle: Float
    }

    var roads: [Int: Marks] = [:]
    var meetings: [Meeting] = []

    static let step = 2.0
    /// How many places across a road its height is worked out at where it joins another.
    static let across = 5
    /// How far along each road's edge a corner's flare reaches (metres), where there's room.
    static let flare = 6.0
    /// The road paint's white (linear), as the road's own centre line is drawn (WorldShaders.road).
    static let paintColour = WorldShaders.colour(.roadPaint)
    private static let none = Marks()
    func marks(_ id: Int) -> Marks { roads[id] ?? Self.none }

    /// The junctions of a world, worked out once for it.
    static func of(_ w: WorldModel) -> RoadJunctions {
        cache.withLock { box in
            if let hit = box, hit.key == w.key { return hit.plan }
            let plan = { var p = Planner(w); return p.plan() }()
            box = (w.key, plan)
            return plan
        }
    }
    private static let cache = LockedBox<(key: String, plan: RoadJunctions)?>(nil)

    /// Whether traffic keeps left on this map: Britain and Ireland (a real city's map, or a map whose `world.geo` is there).
    static func keepsLeft(_ w: WorldModel) -> Bool {
        if w.city != nil { return true }
        guard let g = w.design.geoOrigin else { return false }
        return g.x > 49.8 && g.x < 61 && g.y > -11 && g.y < 2
    }

    // MARK: Planning

    private struct Planner {
        let w: WorldModel
        let hw = RouteMap.halfWidth
        var line: [Int: RoutePolyline] = [:]
        var loop: [Int: Bool] = [:]
        var ids: [Int] = []
        var bridged: [Int: (Double) -> Bool] = [:]
        /// Each road end (its id, and false for its start, true for its end) that another road carries straight on
        /// from (a network's roads join end to end at a place with a name): the road it carries on as.
        var carriedOn: [Int: [Bool: Int]] = [:]
        /// The flared corners by each road, once they're worked out (`paved`: no pavement stands on one).
        var flares: [Int: [Corner]] = [:]
        let left: Bool
        /// Square enough for a give-way line (35°), and so near alongside it's the same road (8°).
        let squareCos: Float = 0.82
        let alongCos: Float = 0.99

        init(_ w: WorldModel) {
            self.w = w
            left = RoadJunctions.keepsLeft(w)
            for r in RouteDressing.roads(w) {
                line[r.id] = r.line
                loop[r.id] = r.line.count > 2 && simd_distance(r.line.xz[0], r.line.xz[r.line.count - 1]) < 25
                ids.append(r.id)
                if let site = r.site { bridged[r.id] = { site.onBridge($0) } }
            }
            // Where two roads meet end to end and the one carries on as the other (bending by less than 50°), they're
            // one road: neither ends there, and neither gives way to the other.
            var ends: [(id: Int, atEnd: Bool, p: SIMD2<Float>, out: SIMD2<Float>)] = []
            for id in ids where !(loop[id] ?? false) {
                let l = line[id]!
                guard l.length > 10 else { continue }
                // Each end and the way the road leaves it.
                ends.append((id, false, l.position(0), simd_normalize(l.position(6) - l.position(0))))
                ends.append((id, true, l.position(l.length), simd_normalize(l.position(l.length - 6) - l.position(l.length))))
            }
            for (i, e) in ends.enumerated() {
                var best: (id: Int, cos: Float)?
                for (j, o) in ends.enumerated() where j != i && o.id != e.id && simd_distance(e.p, o.p) < 2 {
                    // Carrying on: the other leaves the joint the opposite way to this one.
                    let c = -simd_dot(e.out, o.out)
                    if c > 0.64, best == nil || c > best!.cos { best = (o.id, c) }
                }
                if let best { carriedOn[e.id, default: [:]][e.atEnd] = best.id }
            }
        }

        /// Whether roads `a` and `b` are one road carrying on at a joint near `sa` along `a`.
        func continues(_ a: Int, _ sa: Double, _ b: Int) -> Bool {
            guard let l = line[a], let c = carriedOn[a] else { return false }
            if sa < 16, c[false] == b { return true }
            if l.length - sa < 16, c[true] == b { return true }
            return false
        }

        struct Contact {
            var line: Int
            var s: Double
            /// From the road's centre line, square to it.
            var d: Float
        }

        /// How far `x` is from road `id`'s centre line, square to it, and where along it, looking within 15 m of
        /// `around`: nil where its nearest point is past an open road's end (its ribbon stops square there).
        func across(_ id: Int, _ x: SIMD2<Float>, around: Double) -> (d: Float, s: Double)? {
            guard let l = line[id], l.count > 1 else { return nil }
            let st = RoutePolyline.step, isLoop = loop[id] ?? false
            let n = l.count - 1
            var best: (d: Float, s: Double, past: Bool)?
            for k in Int(((around - 15) / st).rounded(.down))...Int(((around + 15) / st).rounded(.up)) {
                var i = k
                if isLoop {
                    let m = max(Int((l.length / st).rounded(.up)), 1)
                    i = ((k % m) + m) % m
                }
                guard i >= 0, i < n else { continue }
                let a = l.xz[i], b = l.xz[i + 1], ab = b - a
                let raw = simd_dot(x - a, ab) / max(simd_dot(ab, ab), 1e-6)
                var s = (Double(i) + Double(min(max(raw, 0), 1))) * st
                var past = false
                if !isLoop {
                    let sr = (Double(i) + Double(raw)) * st
                    if sr < -1e-3 || sr > l.length + 1e-3 { past = true }
                    s = min(max(s, 0), l.length)
                } else if s >= l.length {
                    s -= l.length
                }
                let d = simd_distance(l.position(s), x)
                if best == nil || d < best!.d { best = (d, s, past) }
            }
            guard let best, !best.past else { return nil }
            return (best.d, best.s)
        }

        /// Whether any other road (or this one, 40 m or more along) comes within `r` of `x`, on the level with `y`.
        func anyNear(_ x: SIMD2<Float>, _ y: Float, within r: Float, not id: Int, s: Double) -> Bool {
            w.index.pieces(near: x, within: r).contains { p in
                guard abs(p.height - y) < 1.5 else { return false }
                return p.line != id || wrapDist(id, Double(p.s), s) >= 40
            }
        }

        /// Every road whose carriageway `x` (at height `y`) lies within `r` of, measured square to it, on the level
        /// with it (a bridge over it doesn't count): not road `id` within 40 m of `s`.
        func contacts(_ x: SIMD2<Float>, _ y: Float, within r: Float, not id: Int, s: Double) -> [Contact] {
            var out: [Contact] = []
            for p in w.index.pieces(near: x, within: r + 0.5) {
                guard abs(p.height - y) < 1.5, let l = line[p.line] else { continue }
                if p.line == id {
                    var ds = abs(Double(p.s) - s)
                    if loop[id] ?? false { ds = min(ds, l.length - ds) }
                    if ds < 40 { continue }
                }
                if out.contains(where: { $0.line == p.line && wrapDist(p.line, $0.s, Double(p.s)) < 15 }) { continue }
                guard let a = across(p.line, x, around: Double(p.s)), a.d < r else { continue }
                out.append(Contact(line: p.line, s: a.s, d: a.d))
            }
            return out
        }

        func wrapDist(_ id: Int, _ a: Double, _ b: Double) -> Double {
            let d = abs(a - b)
            guard loop[id] ?? false, let l = line[id] else { return d }
            return min(d, l.length - d)
        }

        /// How near its end a road that comes in at a shallow angle is already lying on the other.
        static let ending = 40.0

        /// Whether road `id` ends near `s`, rather than running through (or carrying on as another road).
        func ends(_ id: Int, _ s: Double) -> Bool {
            guard !(loop[id] ?? false), let l = line[id] else { return false }
            if s < Self.ending { return carriedOn[id]?[false] == nil }
            if l.length - s < Self.ending { return carriedOn[id]?[true] == nil }
            return false
        }

        /// Whether road `a` at `sa` has the right of way over road `b` at `sb`.
        func over(_ a: Int, _ sa: Double, _ b: Int, _ sb: Double) -> Bool {
            let ea = ends(a, sa), eb = ends(b, sb)
            if ea != eb { return eb }
            func rank(_ id: Int) -> Int { id < 0 ? 0 : id < 1000 ? 1 : 2 }
            if rank(a) != rank(b) { return rank(a) < rank(b) }
            if a != b { return a < b }
            return sa < sb
        }

        func cosAngle(_ a: Int, _ sa: Double, _ b: Int, _ sb: Double) -> Float {
            guard let la = line[a], let lb = line[b] else { return 1 }
            return abs(simd_dot(la.direction(sa), lb.direction(sb)))
        }

        /// A distance along road `id`, round a loop's line once more where it runs past it (a junction on the start line).
        func lapS(_ id: Int, _ s: Double) -> Double {
            guard loop[id] ?? false, let l = line[id], l.length > 0 else { return s }
            let x = s.truncatingRemainder(dividingBy: l.length)
            return x < 0 ? x + l.length : x
        }

        func frame(_ id: Int, _ s: Double) -> (p: SIMD3<Float>, x: SIMD2<Float>, r: SIMD2<Float>) {
            let l = line[id]!
            let s = lapS(id, s)
            let p = l.point(s)
            return (p, SIMD2(p.x, p.z), l.right(s))
        }

        /// What covers road `id`'s edge on `side` at `s`, and so how its line is drawn there; and the road that decides it.
        func edge(_ id: Int, _ s: Double, _ side: Float) -> (Edge, Contact?) {
            let f = frame(id, s)
            var lower: Contact?, lowerAlong = true
            for c in contacts(f.x + f.r * side * hw, f.p.y, within: hw + 0.1, not: id, s: s) {
                let cosA = cosAngle(id, s, c.line, c.s), higher = over(c.line, c.s, id, s)
                // (Where one lies on the other edge to edge, the one with the right of way has the line.)
                // (Two that carry on as one overlap only on the inside of their bend.)
                guard c.d < (higher && cosA > alongCos && !continues(id, s, c.line) ? hw + 0.1 : hw - 0.1) else { continue }
                if higher { return (.off, c) }
                if lower == nil || cosA < squareCos { lower = c; lowerAlong = cosA > alongCos }
            }
            guard let lower else { return (.solid, nil) }
            return (lowerAlong ? .off : .open, lower)
        }

        /// Whether road `id`'s centre line stops at `s`: it gives way to a road whose edge is within 1.2 m of it (square
        /// on), or runs on the carriageway of one with the right of way (alongside).
        func lineOff(_ id: Int, _ s: Double) -> Bool {
            let f = frame(id, s)
            for c in contacts(f.x, f.p.y, within: hw + 1.3, not: id, s: s) where over(c.line, c.s, id, s) && !continues(id, s, c.line) {
                if c.d < (cosAngle(id, s, c.line, c.s) < alongCos ? hw + 1.2 : hw - 0.3) { return true }
            }
            return false
        }

        /// Whether a city street's pavement on `side` at `s` would lie on another road, or across the mouth of a side
        /// street: three points across it, its inner edge, middle and outer edge.
        func pavementOff(_ id: Int, _ s: Double, _ side: Float) -> Bool {
            let f = frame(id, s)
            for o: Float in [hw + 0.3, hw + 2.1, hw + 3.9] {
                let q = f.x + f.r * side * o
                if contacts(q, f.p.y, within: hw - 0.1, not: id, s: s).contains(where: { !continues(id, s, $0.line) }) { return true }
                if flares[id]?.contains(where: { $0.contains(q) }) == true { return true }
            }
            return streetMouth(id, s, side) != nil
        }

        /// The pavement band's inner and outer edges (from the road's middle): `RouteDressing.sidewalk`'s.
        static let band: ClosedRange<Float> = (RouteMap.halfWidth + 0.05)...(RouteMap.halfWidth + 4.2)

        /// Whether a point of road `id`'s pavement (at `s`) lies on another road's carriageway or a side street's.
        func paved(_ id: Int, _ s: Double, _ q: SIMD2<Float>, _ y: Float, _ d: SIMD2<Float>) -> Bool {
            if contacts(q, y, within: hw - 0.05, not: id, s: s).contains(where: { !continues(id, s, $0.line) }) { return true }
            if flares[id]?.contains(where: { $0.contains(q) }) == true { return true }
            guard let city = w.city, id < 1000 else { return false }
            return city.streets.segments(near: q, within: 14).contains { $0.dist < $0.halfWidth - 0.2 && abs(simd_dot($0.dir, d)) < 0.9 }
        }

        /// What's left of road `id`'s pavement across `side` at `s`: the band less what lies on other carriageways.
        func kept(_ id: Int, _ s: Double, _ side: Float) -> [ClosedRange<Float>] {
            let f = frame(id, s)
            let d = line[id]!.direction(s)
            func on(_ o: Float) -> Bool { paved(id, s, f.x + f.r * side * o, f.p.y, d) }
            let lo = Self.band.lowerBound, hi = Self.band.upperBound
            let n = 12
            var out: [ClosedRange<Float>] = []
            var start: Float? = on(lo) ? nil : lo
            var prev = lo, prevOn = start == nil
            for k in 1...n {
                let o = lo + (hi - lo) * Float(k) / Float(n)
                let now = on(o)
                if now != prevOn {
                    var a = prev, b = o
                    for _ in 0..<6 {
                        let m = (a + b) / 2
                        if on(m) == prevOn { a = m } else { b = m }
                    }
                    let at = (a + b) / 2
                    if now, let st = start { if at - st > 0.05 { out.append(st...at) }; start = nil } else if !now { start = at }
                }
                prev = o
                prevOn = now
            }
            if let st = start, hi - st > 0.05 { out.append(st...hi) }
            return out
        }

        /// The side street opening onto road `id` on `side` at `s`, if one does: a city street running through the
        /// pavement's inner and outer edge at an angle to the road (25° or more), at the road's level. Its point there and
        /// which way it runs, and its half width.
        func streetMouth(_ id: Int, _ s: Double, _ side: Float) -> (at: SIMD2<Float>, dir: SIMD2<Float>, halfWidth: Float)? {
            guard let city = w.city, id < 1000 else { return nil }
            let f = frame(id, s)
            let d = line[id]!.direction(s)
            func street(_ o: Float) -> (at: SIMD2<Float>, dir: SIMD2<Float>, halfWidth: Float)? {
                let q = f.x + f.r * side * o
                return city.streets.segments(near: q, within: 14)
                    .filter { $0.dist < $0.halfWidth - 0.2 && abs(simd_dot($0.dir, d)) < 0.9 }
                    .min { $0.dist < $1.dist }
                    .map { ($0.point, $0.dir, $0.halfWidth) }
            }
            guard let inner = street(hw + 0.6), street(hw + 3.6) != nil else { return nil }
            // At the road's level: not a street under a bridge the road crosses on, nor over a cutting.
            let q = f.x + f.r * side * (hw + 0.6)
            if bridged[id]?(s) == true || city.inRiver(q) || abs(w.ground(q.x, q.y).h - f.p.y) > 1.5 { return nil }
            return inner
        }

        /// The stretches of `0...len` where `state(s)` isn't `base`, each with its state, sampled every `step` metres
        /// where `busy` says anything is near and the edges found to a few centimetres.
        func runs<T: Equatable>(_ len: Double, _ busy: [Bool], base: T, _ state: (Double) -> T) -> [(s0: Double, s1: Double, v: T)] {
            let st = RoadJunctions.step
            var out: [(s0: Double, s1: Double, v: T)] = []
            var open: (s0: Double, v: T)?
            var prevS = 0.0, prev = base
            for i in busy.indices {
                let s = min(Double(i) * st, len)
                let v = busy[i] ? state(s) : base
                if v != prev {
                    // The change lies between the last sample and this one: halve the gap until it's 3 cm.
                    var lo = prevS, hi = s
                    if i > 0 && (busy[i] || busy[i - 1]) {
                        for _ in 0..<6 {
                            let m = (lo + hi) / 2
                            if state(m) == prev { lo = m } else { hi = m }
                        }
                    }
                    let at = i == 0 ? 0 : (lo + hi) / 2
                    if let o = open { out.append((o.s0, at, o.v)) }
                    open = v == base ? nil : (at, v)
                }
                prev = v
                prevS = s
            }
            if let o = open { out.append((o.s0, len, o.v)) }
            return out
        }

        mutating func plan() -> RoadJunctions {
            var plan = RoadJunctions()
            let st = RoadJunctions.step
            // First, where along each road anything is near enough to matter (another road within two widths and a
            // pavement, or a side street), so the rest is only worked out there.
            var busy: [Int: [Bool]] = [:]
            for id in ids {
                let l = line[id]!
                let n = Int((l.length / st).rounded(.up)) + 1
                var b = [Bool](repeating: false, count: n)
                for i in 0..<n {
                    let s = min(Double(i) * st, l.length)
                    let f = frame(id, s)
                    if anyNear(f.x, f.p.y, within: 2 * hw + Self.join, not: id, s: s) { b[i] = true }
                }
                if w.city != nil && id < 1000 {
                    for i in 0..<n where !b[i] {
                        let s = min(Double(i) * st, l.length)
                        if streetMouth(id, s, -1) != nil || streetMouth(id, s, 1) != nil { b[i] = true }
                    }
                }
                // A sample either side of anything near, so a run's ends are found between two samples that look.
                var grown = b
                for i in b.indices where b[i] {
                    if i > 0 { grown[i - 1] = true }
                    if i + 1 < n { grown[i + 1] = true }
                }
                busy[id] = grown
            }

            // The height each road is drawn at where it joins those it gives way to.
            let n = RoadJunctions.across
            var drops: [Int: [Float]] = [:]
            func height(_ id: Int, _ s: Double, _ x: Float) -> Float {
                var m = Marks()
                m.drops = drops[id] ?? []
                return line[id]!.height(s) - m.drop(s, x)
            }
            // Roads in order of their right of way's class, so a road's betters are mostly done before it.
            let order = ids.sorted { a, b in
                func rank(_ id: Int) -> Int { id < 0 ? 0 : id < 1000 ? 1 : 2 }
                return rank(a) != rank(b) ? rank(a) < rank(b) : a < b
            }
            for _ in 0..<2 {
                for id in order {
                    let l = line[id]!, b = busy[id]!
                    var d = [Float](repeating: 0, count: b.count * n)
                    for i in b.indices where b[i] {
                        let s = min(Double(i) * st, l.length)
                        let f = frame(id, s)
                        for k in 0..<n {
                            let q = f.x + f.r * hw * (Float(k) / Float(n - 1) * 2 - 1)
                            // Under one of them it's at that one's height (which is at those over it already); between
                            // them, by how near each is.
                            let above = contacts(q, f.p.y, within: hw + Self.join, not: id, s: s).filter { over($0.line, $0.s, id, s) }
                            var sum = f.p.y, weight: Float = 1
                            for c in above {
                                let fc = frame(c.line, c.s)
                                let to = height(c.line, c.s, simd_dot(q - fc.x, fc.r) / hw)
                                let cosA = cosAngle(id, s, c.line, c.s)
                                // Beyond the other's edge it eases back to its own height: over a few metres square on,
                                // sooner alongside, and not down to a road well under it.
                                let reach = 2 + (Self.join - 2) * (max(1 - cosA * cosA, 0)).squareRoot()
                                var share = 1 - sstep(hw, hw + reach, c.d)
                                if c.d > hw { share *= 1 - sstep(0.8, 1.5, abs(to - f.p.y)) }
                                let under = 0.02 + 0.04 * min(max((hw - c.d) / 0.5, 0), 1)
                                let pull = share / (1 - share + 1e-4)
                                sum += (to - under) * pull
                                weight += pull
                            }
                            d[i * n + k] = f.p.y - sum / weight
                        }
                    }
                    drops[id] = d.contains { abs($0) > 1e-3 } ? d : nil
                }
            }

            // Each road's edges: where they lie on another road, or open onto one.
            typealias Gap = (side: Float, s0: Double, s1: Double, edge: Edge)
            var allMet: [Int: [Gap]] = [:]
            for id in ids {
                for side: Float in [-1, 1] {
                    allMet[id, default: []] += runs(line[id]!.length, busy[id]!, base: Edge.solid, { edge(id, $0, side).0 }).map { (side, $0.s0, $0.s1, $0.v) }
                }
            }
            // The corners between them, flared, the edge lines leaving each road's edge where its flare begins.
            var allRounded = allMet, corners: [Int: [Corner]] = [:]
            for id in order {
                for side: Float in [-1, 1] {
                    for (at, way) in ends(of: allMet[id]!, side: side) {
                        guard let c = corner(id, side, at, way, met: allMet, height: height) else { continue }
                        corners[id, default: []].append(c.corner)
                        flares[id, default: []].append(c.corner)
                        flares[c.corner.minor, default: []].append(c.corner)
                        allRounded[id]! += stretch(id, side, at, c.major)
                        // (From just inside the mouth: the two roads' edges needn't stop at the very same place.)
                        let into = (c.corner.minorS - c.minorAt).sign == .minus ? 1.5 : -1.5
                        allRounded[c.corner.minor]! += stretch(c.corner.minor, c.minorSide, c.minorAt + into, c.corner.minorS)
                    }
                }
            }

            let made = joints(height)
            for j in made {
                corners[j.on, default: []].append(j.corner)
                for id in j.lines { flares[id, default: []].append(j.corner) }
            }

            for id in ids {
                let l = line[id]!, b = busy[id]!
                var m = Marks()
                m.drops = drops[id] ?? []
                m.shaped = shapes(m.drops, l.length)
                m.corners = corners[id] ?? []
                // The edges.
                var met = allMet[id]!, rounded = allRounded[id]!
                for side: Float in [-1, 1] {
                    // A side street's mouth: the edge broken across it (unless something else already took it off).
                    if w.city != nil && id < 1000 {
                        for r in runs(l.length, b, base: false, { streetMouth(id, $0, side) != nil }) where r.s1 - r.s0 > 1 {
                            met.append((side, r.s0, r.s1, .dashed))
                            rounded.append((side, r.s0, r.s1, .dashed))
                            if let mouth = streetMouth(id, (r.s0 + r.s1) / 2, side) {
                                giveWayToStreet(&m, id, side, r.s0, r.s1, mouth)
                                let f = frame(id, (r.s0 + r.s1) / 2)
                                plan.meetings.append(Meeting(kind: .street, major: id, majorS: (r.s0 + r.s1) / 2, minor: -2, minorS: 0,
                                                             at: f.p + SIMD3(f.r.x, 0, f.r.y) * side * hw,
                                                             angle: acos(min(abs(simd_dot(mouth.dir, l.direction((r.s0 + r.s1) / 2))), 1)) * 180 / .pi))
                            }
                        }
                    }
                }
                m.gaps = Self.resolve(rounded)
                // Give-way lines where a road meets this one square on, and the meetings.
                for g in met where g.edge == .open {
                    let mid = (g.s0 + g.s1) / 2
                    guard case let (.open, c?) = edge(id, mid, g.side), !continues(id, mid, c.line) else { continue }
                    let cosA = cosAngle(id, mid, c.line, c.s)
                    let square = cosA < squareCos
                    if square { giveWay(&m, id, g.side, g.s0, g.s1, minor: c.line, height: height) }
                    if !plan.meetings.contains(where: { $0.major == id && $0.minor == c.line && abs($0.majorS - mid) < 30 }) {
                        let f = frame(id, mid)
                        plan.meetings.append(Meeting(kind: !square ? .merge : ends(c.line, c.s) ? .tee : .cross, major: id, majorS: mid,
                                                     minor: c.line, minorS: c.s, at: f.p, angle: acos(min(cosA, 1)) * 180 / .pi))
                    }
                }
                // The centre line.
                m.noLine = runs(l.length, b, base: false, { lineOff(id, $0) }).map { wholeDashes($0.s0, $0.s1) }
                // The pavements (where a city street has them).
                for side: Float in [-1, 1] {
                    let cut = runs(l.length, b, base: false, { pavementOff(id, $0, side) })
                    m.noPavement += cut.map { (side, $0.s0, $0.s1) }
                    // What's left of it, row by row, through each cut and a metre either side.
                    var last = -Double.infinity
                    for r in cut {
                        var s = max(((r.s0 - 1) / 0.5).rounded(.down) * 0.5, last + 0.5, 0)
                        while s <= min(r.s1 + 1, l.length) {
                            m.pavementRows.append((side, s, kept(id, s, side)))
                            last = s
                            s += 0.5
                        }
                    }
                }
                if !m.gaps.isEmpty || !m.noLine.isEmpty || !m.drops.isEmpty || !m.corners.isEmpty || !m.noPavement.isEmpty || !m.paint.isEmpty || !m.pavementRows.isEmpty {
                    plan.roads[id] = m
                }
            }
            return plan
        }

        /// A stretch without the centre line, let out to the ends of the dashes it cuts (the road's shader paints 5 m of every
        /// 12, counted from the road's start), so no sliver of one is left at a mouth.
        func wholeDashes(_ s0: Double, _ s1: Double) -> (s0: Double, s1: Double) {
            let a = s0.truncatingRemainder(dividingBy: 12), b = s1.truncatingRemainder(dividingBy: 12)
            return (a < 5 ? s0 - a : s0, b < 5 ? s1 + 5 - b : s1)
        }

        /// Where roads end together and leave a side open between them wider than a straight line (two that meet at a bend),
        /// each stops square at the joint, and a wedge of ground would lie between them on the outside of the bend:
        /// this is that corner, rounded about the joint.
        func joints(_ height: (Int, Double, Float) -> Float) -> [(on: Int, lines: Set<Int>, corner: Corner)] {
            var out: [(on: Int, lines: Set<Int>, corner: Corner)] = []
            var ends: [(id: Int, s: Double, p: SIMD2<Float>, way: SIMD2<Float>)] = []
            // (A loop's two ends too: a lap that turns a corner on its start line isn't rounded there.)
            for id in ids {
                let l = line[id]!
                guard l.length > 10 else { continue }
                // (Its way measured along it: at its very end a loop's direction is its start's.)
                ends.append((id, 0, l.position(0), simd_normalize(l.position(1.5) - l.position(0))))
                ends.append((id, l.length, l.position(l.length), simd_normalize(l.position(l.length - 1.5) - l.position(l.length))))
            }
            let hwLong = Double(hw) + 1
            var done = Set<Int>()
            for i in ends.indices where !done.contains(i) {
                let here = ends.indices.filter { simd_distance(ends[$0].p, ends[i].p) < 2 && abs(line[ends[$0].id]!.height(ends[$0].s) - line[ends[i].id]!.height(ends[i].s)) < 1.5 }
                done.formUnion(here)
                guard here.count > 1 else { continue }
                let p = ends[i].p, y = line[ends[i].id]!.height(ends[i].s)
                // (Not where a road runs on through: it covers the joint.)
                let mine = Set(here.map { ends[$0].id })
                if contacts(p, y, within: 3, not: ends[i].id, s: ends[i].s).contains(where: { c in
                    let len = line[c.line]!.length
                    return !mine.contains(c.line) && ((loop[c.line] ?? false) || (c.s > hwLong && c.s < len - hwLong))
                }) { continue }
                let round = here.map { (end: ends[$0], a: atan2(ends[$0].way.y, ends[$0].way.x)) }.sorted { $0.a < $1.a }
                // Each road runs on a little way under the others past its end: they stop square, a few centimetres
                // from one another and at angles, and slits of ground would show between them.
                for e in here.map({ ends[$0] }) {
                    var under = Corner(s: e.s, minor: e.id, minorS: e.s, arc: [], out: [], line: [], inner: [])
                    let flank = SIMD2(-e.way.y, e.way.x), r = simd_dot(flank, line[e.id]!.right(e.s)) < 0 ? -flank : flank, on: Float = 1
                    for x: Float in [-0.99, -0.5, 0, 0.5, 0.99] {
                        let q = e.p + r * x * hw + e.way * 0.05, h = height(e.id, e.s, x) - 0.03
                        under.arc.append(SIMD3(q.x - e.way.x * on, h, q.y - e.way.y * on))
                        under.out.append(-e.way)
                        under.line.append(false)
                        under.inner.append(SIMD3(q.x, h, q.y))
                    }
                    out.append((e.id, [], under))
                }
                for k in round.indices {
                    let a = round[k], b = round[(k + 1) % round.count]
                    let open = (b.a - a.a) + (k == round.count - 1 ? 2 * .pi : 0)
                    guard open > .pi + 0.02 else { continue }
                    // (A little under each of them, too.)
                    let lap: Float = 0.08, from = a.a + .pi / 2 - lap, sweep = open - .pi + 2 * lap, n = 12
                    var c = Corner(s: a.end.s, minor: b.end.id, minorS: b.end.s, arc: [], out: [], line: [], inner: [])
                    func kerb(_ e: (id: Int, s: Double, p: SIMD2<Float>, way: SIMD2<Float>), _ o: SIMD2<Float>) -> Float {
                        height(e.id, e.s, simd_dot(o, line[e.id]!.right(e.s)) > 0 ? 1 : -1)
                    }
                    let h0 = kerb(a.end, SIMD2(cos(from), sin(from))), h1 = kerb(b.end, SIMD2(cos(from + sweep), sin(from + sweep)))
                    let middle = min(height(a.end.id, a.end.s, 0), height(b.end.id, b.end.s, 0)) - 0.01
                    for j in 0...n {
                        let t = Float(j) / Float(n), o = SIMD2(cos(from + sweep * t), sin(from + sweep * t)), q = p + o * hw
                        let clear = !contacts(q, y, within: hw - 0.3, not: a.end.id, s: a.end.s).contains { !mine.contains($0.line) }
                        c.arc.append(SIMD3(q.x, h0 + (h1 - h0) * t, q.y))
                        c.out.append(o)
                        c.line.append(clear)
                        c.inner.append(SIMD3(p.x, middle, p.y))
                    }
                    out.append((a.end.id, mine, c))
                }
            }
            return out
        }

        /// How far past another road's edge one that gives way is drawn off its own height, square on (metres).
        static let join = WorldModel.join

        /// The stretches of a road drawn off its own height, a row either side of each where it's on it.
        func shapes(_ drops: [Float], _ length: Double) -> [(s0: Double, s1: Double)] {
            let n = RoadJunctions.across, st = RoadJunctions.step, rows = drops.count / n
            var out: [(s0: Double, s1: Double)] = []
            for i in 0..<rows where (0..<n).contains(where: { abs(drops[i * n + $0]) > 1e-3 }) {
                let a = Double(max(i - 1, 0)) * st, b = min(Double(i + 1) * st, length)
                if let last = out.last, a <= last.s1 { out[out.count - 1].s1 = b } else { out.append((a, b)) }
            }
            return out
        }

        /// The ends of one side's stretches on other roads (those touching taken as one), and which way along the road is
        /// off them.
        func ends(of gaps: [(side: Float, s0: Double, s1: Double, edge: Edge)], side: Float) -> [(at: Double, way: Double)] {
            var spans: [(Double, Double)] = []
            for g in gaps where g.side == side {
                if let last = spans.last, g.s0 - last.1 < 1e-3 { spans[spans.count - 1].1 = g.s1 } else { spans.append((g.s0, g.s1)) }
            }
            return spans.flatMap { [($0.0, -1), ($0.1, 1)] }
        }

        /// The stretch of a road's edge between two places on it, as gaps (two, where it runs past a lap's line).
        func stretch(_ id: Int, _ side: Float, _ a: Double, _ b: Double) -> [(side: Float, s0: Double, s1: Double, edge: Edge)] {
            let lo = min(a, b), hi = max(a, b), len = line[id]!.length
            guard loop[id] ?? false else { return [(side, max(lo, 0), min(hi, len), .open)] }
            if lo < 0 { return [(side, lo + len, len, .open), (side, 0, hi, .open)] }
            if hi > len { return [(side, lo, len, .open), (side, 0, hi - len, .open)] }
            return [(side, lo, hi, .open)]
        }

        /// How much of a road's edge is free from `s` on, going `way`, before it's another road's or the road ends: half of
        /// it, as the corner at the far end has the other half.
        func room(_ id: Int, _ side: Float, _ s: Double, _ way: Double, _ met: [Int: [(side: Float, s0: Double, s1: Double, edge: Edge)]]) -> Double {
            let len = line[id]!.length, isLoop = loop[id] ?? false
            var free = isLoop ? len : way > 0 ? len - s : s
            for g in met[id]! where g.side == side {
                // (Past the stretch the corner itself is at the end of, whichever road's edge it was found on.)
                for near in [g.s0, g.s1] {
                    var d = (near - s) * way
                    if isLoop, d < -len / 2 { d += len }
                    if d > 1 { free = min(free, d / 2) }
                }
            }
            return free
        }

        /// The flared corner where road `id`'s edge on `side` leaves a road that gives way to it, at `at`, going `way` along
        /// it: from `flare` metres along the one edge to as far along the other, an arc of a circle where both are straight
        /// (its radius grows with the angle between them, from a couple of metres in a fork's nose to 6 square on and more
        /// where a branch peels off).
        func corner(_ id: Int, _ side: Float, _ at: Double, _ way: Double, met: [Int: [(side: Float, s0: Double, s1: Double, edge: Edge)]],
                    height: (Int, Double, Float) -> Float) -> (corner: Corner, major: Double, minorSide: Float, minorAt: Double)? {
            let len = line[id]!.length
            guard at > 0.05, at < len - 0.05 else { return nil }
            let hit = edge(id, at - way * 0.1, side)
            guard hit.0 != .solid, let c = hit.1, over(id, at, c.line, c.s) else { return nil }
            let other = c.line
            func kerb(_ road: Int, _ sd: Float, _ s: Double, _ o: Float) -> SIMD2<Float> { let f = frame(road, s); return f.x + f.r * sd * o }
            let x = kerb(id, side, at, hw)
            guard let b = across(other, x, around: c.s), abs(b.d - hw) < 0.5 else { return nil }
            let fb = frame(other, b.s)
            let otherSide: Float = simd_dot(x - fb.x, fb.r) >= 0 ? 1 : -1
            // The way along the other road that its edge leaves this one.
            func off(_ s: Double) -> Float {
                guard loop[other] ?? false || (s >= 0 && s <= line[other]!.length) else { return -1 }
                return across(id, kerb(other, otherSide, s, hw), around: at)?.d ?? -1
            }
            let on = off(b.s + 1.5), back = off(b.s - 1.5)
            guard max(on, back) > hw else { return nil }
            let otherWay: Double = on > back ? 1 : -1
            let reach = min(RoadJunctions.flare, room(id, side, at, way, met), room(other, otherSide, b.s, otherWay, met))
            guard reach > 0.5 else { return nil }
            let ta = at + way * reach, tb = b.s + otherWay * reach
            let pa = kerb(id, side, ta, hw), pb = kerb(other, otherSide, tb, hw)
            // Each edge's way back to the corner, and where the two meet.
            let ua = frame(id, ta).r.turnedBack * Float(-way), ub = frame(other, tb).r.turnedBack * Float(-otherWay)
            let cross = ua.x * ub.y - ua.y * ub.x, gap = pb - pa
            var middle = (pa + pb) / 2, weight: Float = 1
            if abs(cross) > 0.04 {
                let da = (gap.x * ub.y - gap.y * ub.x) / cross, db = (gap.x * ua.y - gap.y * ua.x) / cross
                if da > 0, db > 0, da < Float(reach) * 2, db < Float(reach) * 2 {
                    middle = pa + ua * da
                    weight = max(((1 - simd_dot(ua, ub)) / 2).squareRoot(), 0.05)
                }
            }
            let n = 16
            var made = Corner(s: lapS(id, at), minor: other, minorS: tb, arc: [], out: [], line: [], inner: [])
            var way2 = frame(id, ta).r * side
            func point(_ t: Float) -> SIMD2<Float> {
                let p = (1 - t) * (1 - t), q = 2 * t * (1 - t) * weight, r = t * t
                return (pa * p + middle * q + pb * r) / (p + q + r)
            }
            /// A road's surface at a place beside it: how far past its edge, and its height there.
            func beside(_ road: Int, _ q: SIMD2<Float>, _ s: Double) -> (d: Float, h: Float) {
                guard let a = across(road, q, around: s) else { return (100, line[road]!.height(s)) }
                let f = frame(road, a.s)
                return (max(a.d - hw, 0), height(road, a.s, simd_dot(q - f.x, f.r) / hw))
            }
            for i in 0...n {
                let t = Float(i) / Float(n), q = point(t)
                let along = point(min(t + 0.02, 1)) - point(max(t - 0.02, 0))
                var o = simd_length(along) > 1e-5 ? simd_normalize(SIMD2(-along.y, along.x)) : way2
                if simd_dot(o, way2) < 0 { o = -o }
                way2 = o
                let mine = beside(id, q, at), its = beside(other, q, b.s), sum = mine.d + its.d
                // (Over the ground, where it stands higher between two roads that climb apart.)
                let over = i == 0 || i == n ? -.infinity : w.ground(q.x, q.y).h + 0.08
                let y = max(sum > 1e-3 ? (mine.h * its.d + its.h * mine.d) / sum : mine.h, over)
                made.arc.append(SIMD3(q.x, y, q.y))
                made.out.append(o)
                made.line.append(!contacts(q, y, within: hw - 0.3, not: id, s: at).contains { $0.line != other })
                // Its other side, along the one edge to the corner and back along the other.
                let half = Double(i) / Double(n / 2)
                let (road, sd, s) = i <= n / 2 ? (id, side, ta + (at - ta) * half) : (other, otherSide, b.s + (tb - b.s) * (half - 1))
                let e = kerb(road, sd, s, hw - 0.1)
                made.inner.append(SIMD3(e.x, height(road, lapS(road, s), sd * (hw - 0.1) / hw) - 0.008, e.y))
            }
            return (made, ta, otherSide, b.s)
        }

        /// The edge's stretches, a side street's mouth taking the place of a plain one where they overlap.
        static func resolve(_ met: [(side: Float, s0: Double, s1: Double, edge: Edge)]) -> [(side: Float, s0: Double, s1: Double, edge: Edge)] {
            // An `off` stretch wins over a `dashed` one where both are given (a road on top over a mouth).
            var out: [(side: Float, s0: Double, s1: Double, edge: Edge)] = []
            for side: Float in [-1, 1] {
                var cuts = Set<Double>()
                for g in met where g.side == side { cuts.insert(g.s0); cuts.insert(g.s1) }
                let xs = cuts.sorted()
                for (a, b) in zip(xs, xs.dropFirst()) where b - a > 1e-4 {
                    let m = (a + b) / 2
                    let here = met.filter { $0.side == side && m >= $0.s0 && m < $0.s1 }.map(\.edge)
                    let e: Edge = here.contains(.off) ? .off : here.contains(.open) ? .open : here.contains(.dashed) ? .dashed : .solid
                    guard e != .solid else { continue }
                    if let last = out.last, last.side == side, last.edge == e, abs(last.s1 - a) < 1e-4 { out[out.count - 1].s1 = b }
                    else { out.append((side, a, b, e)) }
                }
            }
            return out
        }

        /// The double broken line across the lane of road `minor` coming in to road `major`'s mouth on `side`, from
        /// `s0` to `s1` along the major road: 20 cm lines 30 cm apart, 60 cm dashes with 30 cm gaps, just outside its edge,
        /// laid on the minor road (it's drawn under the major one).
        func giveWay(_ m: inout Marks, _ major: Int, _ side: Float, _ s0: Double, _ s1: Double, minor: Int, height: (Int, Double, Float) -> Float) {
            guard let lm = line[major], line[minor] != nil else { return }
            // Where the minor road's centre line crosses the major road's edge, and which way traffic comes in along it.
            var best: (d: Float, s: Double, sN: Double)?
            var s = s0
            while s <= s1 {
                let f = frame(major, s)
                let e = f.x + f.r * side * hw
                if let a = across(minor, e, around: closest(minor, e)), best == nil || a.d < best!.d { best = (a.d, s, a.s) }
                s += 0.25
            }
            guard let best, best.d < 2 else { return }
            let fc = frame(major, best.s)
            let mid = fc.x + fc.r * side * hw
            var dir = line[minor]!.direction(best.sN)
            if simd_dot(dir, -fc.r * side) < 0 { dir = -dir }
            // The lane coming in: on the left of the way it comes, where traffic keeps left.
            let lane = left ? SIMD2(dir.y, -dir.x) : SIMD2(-dir.y, dir.x)
            let hN = hw - 0.6
            for (o0, o1) in [(hw + 0.3, hw + 0.5), (hw + 0.8, hw + 1.0)] as [(Float, Float)] {
                var a = s0
                while a + 0.6 <= s1 {
                    let b = a + 0.6
                    let pa = frame(major, a), pb = frame(major, b)
                    let corners: [SIMD2<Float>] = [pa.x + pa.r * side * o0, pa.x + pa.r * side * o1, pb.x + pb.r * side * o0, pb.x + pb.r * side * o1]
                    let ok = corners.allSatisfy { q in
                        let k = simd_dot(q - mid, lane)
                        return k > 0.15 && k < hN
                    }
                    if ok, let quad = onRoad(minor, corners, side: side, height: height) {
                        m.paint.append((lapS(major, (a + b) / 2), quad))
                    }
                    a += 0.9
                }
            }
        }

        /// The same across a city side street's lane coming in, laid on the street's tarmac.
        func giveWayToStreet(_ m: inout Marks, _ major: Int, _ side: Float, _ s0: Double, _ s1: Double,
                             _ mouth: (at: SIMD2<Float>, dir: SIMD2<Float>, halfWidth: Float)) {
            let fm = frame(major, (s0 + s1) / 2)
            var dir = mouth.dir
            if simd_dot(dir, -fm.r * side) < 0 { dir = -dir }
            let lane = left ? SIMD2(dir.y, -dir.x) : SIMD2(-dir.y, dir.x)
            // The street's middle where it crosses the road's edge.
            let n = SIMD2(-mouth.dir.y, mouth.dir.x)
            let edgePt = fm.x + fm.r * side * hw
            let mid = edgePt - n * simd_dot(edgePt - mouth.at, n)
            let drawn = Landmarks.CityBuild.DrawnGround(w)
            for (o0, o1) in [(hw + 0.3, hw + 0.5), (hw + 0.8, hw + 1.0)] as [(Float, Float)] {
                var a = s0
                while a + 0.6 <= s1 {
                    let b = a + 0.6
                    let pa = frame(major, a), pb = frame(major, b)
                    let corners: [SIMD2<Float>] = [pa.x + pa.r * side * o0, pa.x + pa.r * side * o1, pb.x + pb.r * side * o0, pb.x + pb.r * side * o1]
                    let ok = corners.allSatisfy { q in
                        let k = simd_dot(q - mid, lane)
                        return k > 0.15 && k < mouth.halfWidth - 0.35
                    }
                    if ok {
                        // The street's ribbon lies 7 cm over the ground as the terrain draws it (`CityBuild.streets`).
                        let quad = corners.map { SIMD3($0.x, drawn.at($0) + 0.07 + 0.035, $0.y) }
                        m.paint.append((lapS(major, (a + b) / 2), side > 0 ? quad : [quad[1], quad[0], quad[3], quad[2]]))
                    }
                    a += 0.9
                }
            }
        }

        /// Where along road `id` is nearest `x` (a rough guess for `across`).
        func closest(_ id: Int, _ x: SIMD2<Float>) -> Double {
            w.index.pieces(near: x, within: 3 * hw).filter { $0.line == id }.min { $0.dist < $1.dist }.map { Double($0.s) } ?? 0
        }

        /// Corners laid on road `id`'s surface (its height there, under whatever it gives way to, and a few centimetres
        /// up), each on its carriageway; nil if any isn't. In `panel`'s order whichever side of the major road it's on.
        func onRoad(_ id: Int, _ corners: [SIMD2<Float>], side: Float, height: (Int, Double, Float) -> Float) -> [SIMD3<Float>]? {
            var out: [SIMD3<Float>] = []
            for q in corners {
                guard let a = across(id, q, around: closest(id, q)), a.d < hw - 0.2 else { return nil }
                let f = frame(id, a.s)
                out.append(SIMD3(q.x, height(id, a.s, simd_dot(q - f.x, f.r) / hw) + 0.035, q.y))
            }
            return side > 0 ? out : [out[1], out[0], out[3], out[2]]
        }

    }
}

private extension SIMD2<Float> {
    /// A quarter turn to the left: a road's forward, from its right.
    var turnedBack: SIMD2<Float> { SIMD2(y, -x) }
}
