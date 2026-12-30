import Foundation
import simd
import BikarCore
import BikarModelKit

/// The worlds a rider is dressed for: home (every country of the island and every other map), the Neon Quarter (a
/// light-cycle and a suit with glowing seams) and Mars (a pressure suit). Riders change at a warp gate (`WarpGates`),
/// not wherever the country happens to blend.
enum Realm: Int, Sendable, CaseIterable {
    case home, neon, mars

    init(_ biome: Biome) {
        switch biome {
        case .grid: self = .neon
        case .mars: self = .mars
        default: self = .home
        }
    }
}

/// One gate across one road: where it stands, which way it faces, and the world on each side of it.
struct WarpGate: Sendable, Equatable {
    /// The road (-1 the main road, else a fork's alternative by its lap key) and how far along it.
    var line: Int
    var s: Double
    /// The world riders are dressed for before the gate (lower `s`) and after it.
    var before: Realm
    var after: Realm
    /// The road's centre at the gate, the way along the road (level, towards higher `s`) and to its right.
    var pos: SIMD3<Float>
    var normal: SIMD3<Float>
    var right: SIMD3<Float>
    /// Whether it stands in a warp tunnel (framed by the tube) or out on the road.
    var inTunnel: Bool
    /// A map's own gate (at the edge of one of its theme's zones, theme.json's `gate`): its look; nil for a realm's.
    var own: Own? = nil

    /// A map's own gate's look: its colours (linear), whether its sheet is the grid's or the haze's, its ring's radius,
    /// and how bright the flash is as the watched rider goes through.
    struct Own: Sendable, Equatable {
        var colour: SIMD3<Float>
        var accent: SIMD3<Float>
        var grid: Bool
        var radius: Float
        var flash: Float
    }

    /// The changed world it leads to or from: its colours.
    var realm: Realm { after == .home ? before : after }

    /// The gate's plane: dot(xyz, p) + w is positive on the `after` side.
    var plane: SIMD4<Float> { SIMD4(normal, -simd_dot(normal, pos)) }

    /// Which side of the gate a world point is on (metres, positive on the `after` side).
    func side(_ p: SIMD3<Float>) -> Float { simd_dot(normal, p - pos) }
}

/// Every warp gate (a portal between a map's realms: AGENTS.md, "Portals") on a world's ridden roads, and which world
/// each stretch of road is in. Any map with neon-grid or Mars country has them; nothing here knows one map from another.
///
/// The country along a road is read the same way the scene reads it (`WorldModel.biomeWeights`, its dominant biome),
/// every 10 m, and stretches shorter than `minimumRun` are merged into their neighbours, so a border that wanders
/// back and forth doesn't flicker. Each change into or out of the Neon Quarter or Mars then gets one gate. Where a
/// warp tunnel carries the road (as every road to Mars and the Neon Quarter does), the gate stands inside the tube
/// near the mouth that opens onto the changed world, where the scenery changes; elsewhere it stands at the border.
///
/// A rider's look follows the road (`realm`): what they're dressed for changes exactly at a gate, both ways. Rides that
/// start in a changed world start dressed for it.
struct WarpGates: Sendable {
    private(set) var gates: [WarpGate] = []
    /// Gate indices by road (lap key), in order along it.
    private var byLine: [Int: [Int]] = [:]
    /// The world at the start of each road.
    private var startRealm: [Int: Realm] = [:]
    /// The main road's length, when it comes round to its start (a lap).
    private var period: Double?
    private var lapForkCount = 0

    /// How far inside a tunnel's mouth its gate stands, at least: in from the "WARP" arches (`RouteDressing.warpTunnel`
    /// stands one at every step within a metre of the tunnel's end, and on out to the tube's), inside the tube.
    static let tunnelInset: Double = 12
    static let minimumRun: Double = 300
    static let step: Double = 10

    /// The worlds anyone rides in on this course.
    var realms: Set<Realm> { Set(startRealm.values).union(gates.flatMap { [$0.before, $0.after] }) }
    var isEmpty: Bool { gates.isEmpty }

    // MARK: Asking

    private func key(_ line: Int) -> Int { line >= 0 && lapForkCount > 0 ? line % lapForkCount : line }

    private func along(_ line: Int, _ s: Double) -> Double {
        guard line < 0, let period, period > 0 else { return s }
        let x = s.truncatingRemainder(dividingBy: period)
        return x < 0 ? x + period : x
    }

    /// The world a rider at `s` along road `line` is dressed for.
    func realm(line: Int, s: Double) -> Realm {
        let k = key(line)
        var r = startRealm[k] ?? startRealm[-1] ?? .home
        guard let list = byLine[k] else { return r }
        let x = along(line, s)
        for i in list where gates[i].s <= x { r = gates[i].after }
        return r
    }

    /// The gate within `within` metres of `s` along road `line` (the nearest, if two are), and how far past it the
    /// point is (negative before it).
    func near(line: Int, s: Double, within: Double) -> (gate: WarpGate, offset: Double)? {
        guard let list = byLine[key(line)] else { return nil }
        let x = along(line, s)
        var best: (WarpGate, Double)?
        for i in list {
            var d = x - gates[i].s
            if line < 0, let period {
                if d > period / 2 { d -= period } else if d < -period / 2 { d += period }
            }
            if abs(d) <= within, best == nil || abs(d) < abs(best!.1) { best = (gates[i], d) }
        }
        return best
    }

    // MARK: Working them out

    private static let cache = LockedBox<(key: String, gates: WarpGates)?>(nil)

    /// The world's gates: worked out once and kept for the latest world (any thread).
    static func of(_ w: WorldModel) -> WarpGates {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.gates }
        let gates = make(w)
        cache.withLock { $0 = (w.key, gates) }
        return gates
    }

    static func make(_ w: WorldModel) -> WarpGates {
        var out = WarpGates()
        out.lapForkCount = w.route.lapForkCount
        if w.route.wraps { out.period = w.route.main.length }
        var roads: [(id: Int, line: RoutePolyline)] = [(-1, w.route.main)]
        for k in w.route.branches.keys.sorted() { roads.append((k, w.route.branches[k]!)) }
        for (id, line) in roads where line.length > 1 {
            let runs = self.runs(w, id, line)
            out.startRealm[id] = runs.first?.realm ?? .home
            var list: [Int] = []
            for k in 1..<max(runs.count, 1) {
                let before = runs[k - 1].realm, after = runs[k].realm
                guard before != after else { continue }
                let (s, tunnel) = place(w, id, line, border: runs[k].start, before: before, after: after)
                let f = w.route.frame(line: id, s: s)
                var n = SIMD3(f.forward.x, 0, f.forward.z)
                n = simd_length(n) > 1e-4 ? simd_normalize(n) : SIMD3(0, 0, -1)
                list.append(out.gates.count)
                out.gates.append(WarpGate(line: id, s: s, before: before, after: after, pos: f.pos, normal: n,
                                          right: SIMD3(-n.z, 0, n.x), inTunnel: tunnel))
            }
            if !list.isEmpty { out.byLine[id] = list.sorted { out.gates[$0].s < out.gates[$1].s } }
        }
        // A map's own gates, at the edges of its theme's zones (theme.json's `gate`): across the main road where the
        // zone starts or ends, the world the same either side (they change the look, not what riders wear).
        if let zones = w.zones, !zones.gates.isEmpty {
            var list = out.byLine[-1] ?? []
            for g in zones.gates {
                guard let spec = zones.zones[g.zone].gate else { continue }
                let f = w.route.frame(line: -1, s: g.s)
                var n = SIMD3(f.forward.x, 0, f.forward.z)
                n = simd_length(n) > 1e-4 ? simd_normalize(n) : SIMD3(0, 0, -1)
                let realm = out.realm(line: -1, s: g.s)
                let own = WarpGate.Own(colour: Atmosphere.lin(spec.color), accent: Atmosphere.lin(spec.accent), grid: spec.look == .grid,
                                       radius: Float(spec.radius), flash: Float(spec.flash))
                list.append(out.gates.count)
                out.gates.append(WarpGate(line: -1, s: g.s, before: realm, after: realm, pos: f.pos, normal: n, right: SIMD3(-n.z, 0, n.x),
                                          inTunnel: false, own: own))
            }
            out.byLine[-1] = list.sorted { out.gates[$0].s < out.gates[$1].s }
        }
        return out
    }

    /// The road's stretches, each in one world: read every `step` metres, and the short ones merged into their
    /// neighbours. The ends of a road are left as they are: a lap's start line, or where a fork's alternative meets
    /// the main road (which says what it is there).
    static func runs(_ w: WorldModel, _ id: Int, _ line: RoutePolyline) -> [(start: Double, realm: Realm)] {
        var runs: [(start: Double, realm: Realm)] = []
        let n = max(Int(line.length / step), 1)
        // A map that brings its riders' kits (skins) keeps everyone in them: no changed world, so no gates.
        let keepKit = w.design.ridersKeepKit
        for i in 0...n {
            let s = min(Double(i) * step, line.length)
            let r = keepKit ? .home : Realm(w.dominant(w.biomeWeights(line: id, s: s)))
            if runs.last?.realm != r { runs.append((s, r)) }
        }
        while runs.count > 2 {
            var shortest: (k: Int, l: Double)?
            for k in 1..<(runs.count - 1) {
                let l = runs[k + 1].start - runs[k].start
                if l < minimumRun, shortest == nil || l < shortest!.l { shortest = (k, l) }
            }
            guard let sh = shortest else { break }
            runs.remove(at: sh.k)
            var merged: [(start: Double, realm: Realm)] = []
            for r in runs where merged.last?.realm != r.realm { merged.append(r) }
            runs = merged
        }
        return runs
    }

    /// Where the gate for a border at `border` goes: in the warp tunnel that carries the road across, near the mouth
    /// that opens onto the changed world (mid-tunnel if both sides are changed worlds), or at the border itself.
    static func place(_ w: WorldModel, _ id: Int, _ line: RoutePolyline, border: Double, before: Realm, after: Realm) -> (s: Double, tunnel: Bool) {
        // The tunnel nearest the border, within a couple of kilometres either way along the road.
        let reach = 2500.0
        var spans: [(Double, Double)] = []
        var start: Double?
        var s = max(border - reach, 0)
        let end = min(border + reach, line.length)
        while s <= end {
            if w.tunnelFrame(line.position(s)) != nil {
                if start == nil { start = s }
            } else if let a = start {
                spans.append((a, s - 2))
                start = nil
            }
            s += 2
        }
        if let a = start { spans.append((a, end)) }
        let best = spans.filter { $0.1 - $0.0 > 2 * tunnelInset + 10 }
            .min { distance(border, $0) < distance(border, $1) }
        guard let (t0, t1) = best, distance(border, (t0, t1)) < reach else { return (refine(w, id, border), false) }
        // Where the mouths' arches begin, from each end of the tube inwards.
        func archesEnd(from x0: Double, step: Double) -> Double {
            var x = x0
            while x > t0 - 1, x < t1 + 1, (w.tunnelFrame(line.position(x))?.toEnd ?? 0) < 1.5 { x += step }
            return x
        }
        // Half way between two of the tube's rings (one every 20 m of road, `RouteDressing.warpTunnel`), at least
        // `tunnelInset` in from the arches.
        func between(_ x: Double, inward: Double) -> Double {
            inward < 0 ? ((x - 10) / 20).rounded(.down) * 20 + 10 : ((x - 10) / 20).rounded(.up) * 20 + 10
        }
        var at: Double
        if before == .home {
            at = between(archesEnd(from: t1, step: -1) - tunnelInset, inward: -1)
        } else if after == .home {
            at = between(archesEnd(from: t0, step: 1) + tunnelInset, inward: 1)
        } else {
            at = between((t0 + t1) / 2, inward: -1)
        }
        // The race's own furniture across the road wins (RaceZones: an arch, a power-up ring, a fork's gantry): the gate
        // steps a ring further into the tube, away from the mouth, until it's clear. (Barriers, boards and crowds stand
        // along the roadside, beyond the tube's walls.)
        let zones = RaceZones.of(w).spans(road: id).filter(Self.spansTheRoad)
        let inward: Double = before == .home ? -20 : 20
        for k in 0..<6 {
            let x = at + inward * Double(k)
            guard x > t0 + 4, x < t1 - 4 else { break }
            if !zones.contains(where: { $0.s1 + 3 > x && $0.s0 - 3 < x }) { return (x, true) }
        }
        return (min(max(at, t0 + 4), t1 - 4), true)
    }

    /// Race furniture that stands across the road (an arch, a power-up ring, a gantry), not along it.
    static func spansTheRoad(_ sp: RaceZones.Span) -> Bool {
        sp.side == 0 && sp.reach <= RouteMap.halfWidth + 2 && sp.s1 - sp.s0 < 2
    }

    private static func distance(_ x: Double, _ span: (Double, Double)) -> Double {
        x < span.0 ? span.0 - x : (x > span.1 ? x - span.1 : 0)
    }

    /// The border to the metre: where the dominant country changes, within a step before `s`.
    private static func refine(_ w: WorldModel, _ id: Int, _ s: Double) -> Double {
        let after = Realm(w.dominant(w.biomeWeights(line: id, s: s)))
        var lo = max(s - step, 0), hi = s
        for _ in 0..<5 {
            let mid = (lo + hi) / 2
            if Realm(w.dominant(w.biomeWeights(line: id, s: mid))) == after { hi = mid } else { lo = mid }
        }
        return hi
    }
}
