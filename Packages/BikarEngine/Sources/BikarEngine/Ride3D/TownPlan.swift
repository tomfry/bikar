import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// Which shop opens where: the zones of the map's own data (villages.json's `zones` for its villages and made-up towns,
/// city-kit.json's `zones` for its blocks' shop fronts), worked out from the map alone. A shop's place is measured along
/// the map's own roads, never along the course, so it's the same shop from either direction and on every course that
/// shares the road. A map without zones has its shops by chance.
enum TownPlan {
    /// How far apart the names along a street are, in metres: less than the narrowest bay, so no name is next to itself.
    static let pitch: Float = 4.5

    /// A shop of a village's: the kerb it's by, and what's over it.
    struct Site: Sendable {
        var village: String
        var zone: String
        var trade: String
        var name: String
        var at: SIMD2<Float>
        var board: TownZones.Board?
        var neon: [UInt32]
    }

    /// One of the map's roads, in the map's own metres (a course can be laid out a little larger or smaller), with how far along it (and the road it carries on from) each point is.
    private struct Line: Sendable {
        var points: [SIMD2<Float>]
        var along: [Float]
        var lo: SIMD2<Float>
        var hi: SIMD2<Float>

        /// The nearest spot on it to `p`: how far along, whether `p` is on its right, and how far off.
        func near(_ p: SIMD2<Float>, within: Float) -> (along: Float, right: Bool, dist: Float)? {
            guard p.x > lo.x, p.y > lo.y, p.x < hi.x, p.y < hi.y else { return nil }
            var best: (along: Float, right: Bool, dist: Float)?
            for i in 1..<points.count {
                let a = points[i - 1], ab = points[i] - a, l2 = simd_length_squared(ab)
                guard l2 > 1e-6 else { continue }
                let t = min(max(simd_dot(p - a, ab) / l2, 0), 1), v = p - (a + ab * t), dist = simd_length(v)
                guard dist < within, dist < best?.dist ?? .infinity else { continue }
                best = (along[i - 1] + l2.squareRoot() * t, ab.x * v.y - ab.y * v.x > 0, dist)
            }
            return best
        }
    }
    private struct Plan: Sendable {
        var origin: SIMD2<Float>
        var k: Float
        var lines: [Line]
        var sites: [Site] { didSet { shops = Dictionary(grouping: sites, by: \.village) } }
        /// The same by village, for every house that asks.
        var shops: [String: [Site]] = [:]

        /// A spot of the world in the map's metres, to the decimetre its data is in, so every course has the same.
        func map(_ p: SIMD2<Float>) -> SIMD2<Float> { (((p - origin) / k) * 10).rounded(.toNearestOrAwayFromZero) / 10 }
        func world(_ p: SIMD2<Float>) -> SIMD2<Float> { origin + p * k }
    }

    private static let cache = LockedBox<(key: String, plan: Plan)?>(nil)
    private static let working = NSLock()

    private static func plan(_ w: WorldModel) -> Plan {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.plan }
        working.lock()
        defer { working.unlock() }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.plan }
        let plan = make(w)
        cache.withLock { $0 = (w.key, plan) }
        return plan
    }

    private static func make(_ w: WorldModel) -> Plan {
        guard let land = w.land else { return Plan(origin: .zero, k: 1, lines: [], sites: []) }
        var plan = Plan(origin: land.origin, k: land.k, lines: [], sites: [])
        var lines: [Line] = [], ends: [SIMD2<Int32>: Float] = [:]
        func node(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 4).rounded()), Int32((p.y / 4).rounded())) }
        for road in w.networkRoads where road.pts.count > 1 {
            let p = road.pts.map { plan.map(SIMD2($0.x, $0.z)) }
            var along = [ends[node(p[0])] ?? 0], lo = p[0], hi = p[0]
            for i in 1..<p.count {
                along.append(along[i - 1] + simd_distance(p[i - 1], p[i]))
                (lo, hi) = (simd_min(lo, p[i]), simd_max(hi, p[i]))
            }
            ends[node(p[p.count - 1])] = along[along.count - 1]
            lines.append(Line(points: p, along: along, lo: lo - 45, hi: hi + 45))
        }
        plan.lines = lines
        if let zones = HouseStyles.styles(w).zones { plan.sites = sites(w, zones, plan) }
        return plan
    }

    /// The zone at a spot, by villages.json; nil on a map without zones.
    static func zone(_ w: WorldModel, _ p: SIMD2<Float>) -> String? {
        guard let zones = HouseStyles.styles(w).zones else { return nil }
        let plan = plan(w)
        return zones.zone(at: SIMD2<Double>((p - plan.origin) / plan.k))
    }

    /// The colours of the shops' boards where `p` is; none on a map without zones.
    static func boards(_ w: WorldModel, _ p: SIMD2<Float>) -> [TownZones.Board] {
        zone(w, p).flatMap { HouseStyles.styles(w).zones?.kinds[$0]?.boards } ?? []
    }

    // MARK: A village's shops

    /// Every village's shops: places along both sides of its roads, each zone's `every` metres apart, given its names from
    /// the middle of the village out, a trade at a time. A name opens once, so none is ever twice in a village. With more
    /// places than names the street's shops thin out from its middle to its ends, rather than stopping where the names do.
    private static func sites(_ w: WorldModel, _ zones: TownZones, _ plan: Plan) -> [Site] {
        let hw = RouteMap.halfWidth
        var out: [Site] = []
        for village in w.villages {
            guard let place = zones.places[village.name], !place.shops.isEmpty else { continue }
            let centre = plan.map(village.centre), radius = (village.radius / plan.k).rounded(), lo = centre - radius, hi = centre + radius
            let near = plan.lines.filter { $0.lo.x < hi.x && $0.lo.y < hi.y && $0.hi.x > lo.x && $0.hi.y > lo.y }
            /// Whether a house could stand there with the sea by the road: a name given to the water would never open. (Not
            /// the square: that moves a little with the course, and every course must have the same shops.)
            func dry(_ at: SIMD2<Float>, by p: SIMD2<Float>) -> Bool {
                w.shoreDistance(plan.world(p + (at - p) * (hw + 9) / (hw + 6)), limit: 40).rounded() >= 9
            }
            var spots: [(at: SIMD2<Float>, zone: String, t: Float)] = []
            // Its high street (the roads by its middle) before the others, wherever they come as near.
            let nearest = near.map { line in line.points.reduce(Float.infinity) { min($0, simd_distance($1, centre)) } }
            for (line, off) in zip(near, nearest) {
                let later: Float = off > (nearest.min() ?? 0) + 40 ? 300 : 0
                let end = line.along[line.along.count - 1], from = line.along[0]
                for side: Float in [1, -1] {
                    var s = from + (side > 0 ? 3 : 9), i = 1
                    while s < end - 3 {
                        while i < line.along.count - 1, line.along[i] < s { i += 1 }
                        let a = line.points[i - 1], b = line.points[i], d = (b - a) / max(simd_distance(a, b), 0.01)
                        let p = a + d * (s - line.along[i - 1]), at = p + SIMD2(-d.y, d.x) * side * (hw + 6), t = (simd_distance(p, centre) / radius * 1000).rounded()
                        s += 3
                        guard t < 700, let zone = zones.zone(at: SIMD2<Double>(p)), let kind = zones.kinds[zone], !kind.trades.isEmpty,
                              // Not where another road runs, nor by a shop round the corner.
                              !spots.contains(where: { simd_distance($0.at, at) < 11 }), !near.contains(where: { $0.near(at, within: hw + 4) != nil }), dry(at, by: p) else { continue }
                        spots.append((at, zone, t + later))
                        s += Float(kind.every) - 3
                    }
                }
            }
            spots.sort { ($0.t, $0.at.x) < ($1.t, $1.at.x) }
            // A trade's names shared between the zones that have it.
            let here = Dictionary(grouping: spots.indices, by: { spots[$0].zone })
            var kept: Set<Int> = []
            for (zone, places) in here {
                let names = zones.kinds[zone]?.trades.reduce(0.0) { n, trade in
                    n + Double(place.shops[trade]?.count ?? 0) / Double(max(here.keys.count { zones.kinds[$0]?.trades.contains(trade) ?? false }, 1))
                } ?? 0
                kept.formUnion(thinned(places.count, to: Int(names.rounded(.up))).map { places[$0] })
            }
            spots = spots.indices.filter(kept.contains).map { spots[$0] }
            var opened: Set<String> = [], turn: [String: Int] = [:]
            for spot in spots {
                guard let kind = zones.kinds[spot.zone] else { continue }
                // The next of the zone's trades with a name to open, each trade in turn.
                for _ in kind.trades {
                    let n = turn[spot.zone, default: 0]
                    turn[spot.zone] = n + 1
                    let trade = kind.trades[n % kind.trades.count]
                    guard let name = place.shops[trade]?.first(where: { !opened.contains($0) }) else { continue }
                    opened.insert(name)
                    out.append(Site(village: village.name, zone: spot.zone, trade: trade, name: name, at: plan.world(spot.at),
                                    board: kind.boards.isEmpty ? nil : kind.boards[opened.count % kind.boards.count], neon: kind.neon))
                    break
                }
            }
        }
        return out
    }

    /// `n` of a street's `count` places, in order from its middle: nearly all of the first, then fewer and fewer, the last one
    /// its last.
    static func thinned(_ count: Int, to n: Int) -> [Int] {
        guard n < count, n > 1 else { return Array(0..<min(max(n, 0), count)) }
        return (0..<n).map { k in
            let x = Double(k) / Double(n - 1)
            return k + Int((Double(count - n) * x * x * x).rounded())
        }
    }

    /// The planned shops, for the check of which open.
    static func planned(_ w: WorldModel) -> [Site] { plan(w).sites }

    /// Whether a village's shops are planned; its kind's are left to chance where they aren't.
    static func plans(_ w: WorldModel, _ village: String) -> Bool { !(HouseStyles.styles(w).zones?.places[village]?.shops.isEmpty ?? true) }

    /// The shop that opens in a house by the road from `from` to `to` metres along the way `d` from `p`, on its side `r` (out
    /// from the road): the first place along it that isn't in `taken`, so one the last house had no room for is the next's.
    static func site(_ w: WorldModel, _ village: String, _ p: SIMD2<Float>, _ d: SIMD2<Float>, _ r: SIMD2<Float>, from: Float, to: Float, not taken: Set<String>) -> Site? {
        var best: (site: Site, along: Float)?
        for q in plan(w).shops[village] ?? [] where !taken.contains(q.name) {
            let v = q.at - p, along = simd_dot(v, d), across = simd_dot(v, r)
            guard along >= from, along < min(to, best?.along ?? .infinity), across > RouteMap.halfWidth, across < RouteMap.halfWidth + 13 else { continue }
            best = (q, along)
        }
        return best?.site
    }

    // MARK: A block's row of shop fronts

    /// The number of the shop at `p` in a made-up town, of a sheet of `count`: by how far along the map's road it is, the far
    /// side of the street half of them on, and up a side street in threes, so that going round a corner never comes back to one. Nil by no road of the map's.
    static func slot(_ w: WorldModel, _ p: SIMD2<Float>, count: Int) -> Int? {
        var hit: (along: Float, right: Bool, dist: Float)?
        let plan = plan(w), q = plan.map(p)
        for line in plan.lines { if let h = line.near(q, within: 45), h.dist < hit?.dist ?? .infinity { hit = h } }
        guard let hit else { return nil }
        return Int(hit.along / pitch) + Int(max(hit.dist - RouteMap.halfWidth - 9, 0) / pitch) * 3 + (hit.right ? count / 2 : 0)
    }

    /// The shop fronts of a made-up town's block: its zone's in the building kit; nil where the kit or the map has none.
    static func zone(_ w: WorldModel, _ p: SIMD2<Float>, in kit: CityKit) -> CityKit.Zone? {
        guard !kit.zones.isEmpty, let name = zone(w, p) else { return nil }
        return kit.zones.first { $0.name == name }
    }

    /// The shop fronts of a real city's block at `c`: the first of the kit's zones it suits, by the data's shops round
    /// about and the railways' arches; `own` are the kinds of the data's shops on the block itself.
    static func zone(_ city: CityWorld, _ c: SIMD2<Float>, across: Float, in look: CityLook, over own: [Int] = []) -> CityKit.Zone? {
        guard !look.kit.zones.isEmpty else { return nil }
        if !own.isEmpty {
            // (Over shops the data names, the zone whose sheet has most of their windows, a pub's or a baker's.)
            let suits = look.kit.zones.filter { $0.rails == nil }.map { z in (z, look.facade(z.ground).map { f in own.count { !windows(f, of: $0, look).isEmpty } } ?? 0) }
            if let most = suits.map(\.1).max(), most > 0, suits.contains(where: { $0.1 < most }) { return suits.first { $0.1 == most }?.0 }
        }
        let near = look.n("ground.near", 60) + across
        var kinds: [Int]?
        return look.kit.zones.first { z in
            if let reach = z.rails {
                let arches = city.rails.contains { r in
                    r.line.indices.dropFirst().contains { i in
                        let a = r.line[i - 1], ab = r.line[i] - a, t = min(max(simd_dot(c - a, ab) / max(simd_length_squared(ab), 0.01), 0), 1)
                        return min(r.rise[i - 1], r.rise[i]) > 3 && simd_distance(c, a + ab * t) < Float(reach) + across
                    }
                }
                guard arches else { return false }
            }
            guard !z.near.isEmpty else { return true }
            let all = kinds ?? (city.detail?.shops ?? []).filter { simd_distance_squared($0.at, c) < near * near }.map(\.kind)
            kinds = all
            let some = all.count { CityKit.Zone.shopKinds.indices.contains($0) && z.near.contains(CityKit.Zone.shopKinds[$0]) }
            return some >= 2 && Double(some) >= z.nearShare * Double(all.count)
        }
    }
    /// Opens a real city's `zone` on its sheet `f`: behind a shop the data names, its own trade's window where the sheet has one.
    static func open(_ f: inout CityFacades.Look, _ zone: CityKit.Zone, _ city: CityWorld, _ look: CityLook) {
        let only = look.kit.bays(zone), sheet = f
        f.only = only
        f.pick = { unit in
            guard let shop = city.detail?.shops.first(where: { simd_distance_squared($0.at, unit.at) < 9 }) else { return nil }
            return windows(sheet, of: shop.kind, look).pick(Int(unit.seed >> 7) + unit.number)
        }
    }

    /// The windows `f` of a shop of the kind `kind`: those of its trades alone.
    static func window(_ f: CityFacades.Look, of kind: Int, _ look: CityLook) -> CityFacades.Look {
        var out = f
        out.only = windows(f, of: kind, look)
        return out
    }

    /// The shops of the sheet `f` in the trades of a named shop's kind (the kit's palette `shop.window`: a kind, then its trades).
    static func windows(_ f: CityFacades.Look, of kind: Int, _ look: CityLook) -> [Int] {
        guard CityKit.Zone.shopKinds.indices.contains(kind), let trades = look.palette("shop.window").first(where: { $0.first == CityKit.Zone.shopKinds[kind] })?.dropFirst() else { return [] }
        return f.shops.indices.filter { f.shops[$0].trade.map(trades.contains) ?? false }
    }
}

extension [Int] {
    /// The one numbered `n`, round and round; nil of none.
    func pick(_ n: Int) -> Int? { isEmpty ? nil : self[(n % count + count) % count] }
}
