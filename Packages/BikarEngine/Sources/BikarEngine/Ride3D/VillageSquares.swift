import Foundation
import simd
import BikarCore
import BikarModelKit

/// Where each village's square is laid out (its scene: villages.json's `squares`, or its kind's `square`): by the road
/// that comes nearest the village's middle, on whichever side and within a few dozen metres along it the ground is
/// levellest. Worked out once per world, so the street's houses, lamps and cars keep off its ground wherever a chunk of
/// road ends. Its paving is level: at the highest ground under it, so no ground shows through, its low side on a
/// retaining wall; the building behind it is seated as a house is (`HouseSeating`), never below the paving. Where nowhere
/// near is level enough the village has no square.
enum VillageSquares {
    /// The most the ground may rise across a square's paving, and how far a square may move along its road for less.
    static let steepest: Float = 3.4
    static let moves: [Double] = [0, 6, -6, 12, -12, 18, -18, 24, -24, 32, -32, 40, -40]
    /// How far the ground may come up into the paving, whose top is 0.15 m over the square's level.
    static let slab: Float = 0.1

    struct Site: Sendable {
        var village: String
        var scene: String
        var road: Int
        var s: Double
        /// The paving's middle, at the square's level, turned to face the road.
        var plot: RouteDressing.Plot
        var halfAcross: Float
        var halfAlong: Float
        /// The lowest and highest ground under the paving.
        var low: Float
        var high: Float
        /// The ground its building takes behind the paving.
        var building: Footprint?

        var centre: SIMD2<Float> { SIMD2(plot.p.x, plot.p.z) }
        /// The paving as something nothing else stands in (from under its wall to just under its top, for what stands on it).
        var paved: Footprint {
            .oblong(.village, "paving", SIMD3(plot.p.x, low - 1, plot.p.z), SIMD3(2 * halfAcross, plot.p.y - low + 1.1, 2 * halfAlong), yaw: plot.yaw)
        }
        /// Whether a house's walls would stand on the square or in its building.
        func takes(_ f: Footprint) -> Bool {
            var lot = paved
            lot.y1 += 40
            lot.half += SIMD2(repeating: 0.6)
            return lot.overlaps(f) || (building?.overlaps(f) ?? false)
        }
    }

    private static let cache = LockedBox<(key: String, sites: [Site])?>(nil)
    private static let working = NSLock()

    /// The world's squares (any thread; kept for the latest world).
    static func plan(_ w: WorldModel) -> [Site] {
        guard !w.villages.isEmpty else { return [] }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.sites }
        working.lock()
        defer { working.unlock() }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.sites }
        let sites = make(w)
        cache.withLock { $0 = (w.key, sites) }
        return sites
    }

    static func make(_ w: WorldModel) -> [Site] {
        let book = HouseStyles.styles(w)
        let ground = HouseSeating.Ground(w)
        var out: [Site] = []
        for road in RouteDressing.roads(w) {
            for anchor in RouteDressing.villageAnchors(w, road, from: 0, to: road.line.length + 1) {
                // One a village, where two roads (a lap and the island's own under it) run by its middle alike.
                guard !out.contains(where: { $0.village == anchor.village.name }), let kind = book.kinds[anchor.village.place.rawValue], !kind.quay,
                      let name = book.squares[anchor.village.name] ?? kind.square,
                      let scene = VillageScenes.scene(w.design, name) else { continue }
                var best: (site: Site, cost: Float)?
                for ds in moves {
                    for side in [anchor.side, -anchor.side] {
                        guard let site = site(w, road, anchor.village.name, name, scene, at: anchor.s + ds, side: side, ground: ground) else { continue }
                        // The flattest, nearest the middle, on the middle's side; its edge near the road's height.
                        let f = road.frame(anchor.s + ds)
                        let cost = (site.high - site.low) + abs(site.plot.p.y - f.p.y) * 0.5 + abs(Float(ds)) * 0.03 + (side == anchor.side ? 0 : 0.4)
                        if best == nil || cost < best!.cost { best = (site, cost) }
                    }
                }
                if let q = best?.site {
                    out.append(q)
                    if LaunchFlags.perf {
                        print(String(format: "[squares] %@: road %d at %.0f m, ground %.1f m across, %.1f m over the lowest, %.1f over the road",
                                     q.village, q.road, q.s, q.high - q.low, q.plot.p.y - q.low, q.plot.p.y - road.frame(q.s).p.y))
                    }
                } else if LaunchFlags.perf {
                    print("[squares] \(anchor.village.name): nowhere level enough")
                }
            }
        }
        return out
    }

    /// The square by `road` at `s`, or nil where it can't be there: another road across it, water, or too steep.
    private static func site(_ w: WorldModel, _ road: RouteDressing.Road, _ village: String, _ name: String, _ scene: PropScene, at s: Double, side: Float,
                             ground: HouseSeating.Ground) -> Site? {
        let hw = RouteMap.halfWidth
        guard s > 4, s < road.line.length - 4 else { return nil }
        let f = road.frame(s)
        let yaw = yawFacing(f.d) + (side < 0 ? .pi : 0)
        let r3 = SIMD3(f.r.x, 0, f.r.y) * side
        // Its size: its paving's (its first piece), or its pieces' reach across the road and along it.
        var across: Float = 0, along: Float = 0
        for p in scene.pieces { across = max(across, abs(Float(p.at.x))); along = max(along, abs(Float(p.at.y))) }
        let paving = scene.pieces.first.flatMap { ModelLibrary.model(ref($0.model, w), exactly: .near) }.map { $0.bounds }
        let halfAcross = paving.map { ($0.hi.x - $0.lo.x) / 2 } ?? across, halfAlong = paving.map { ($0.hi.z - $0.lo.z) / 2 } ?? along
        // Behind the race furniture's band, where there is one (RaceZones): the square opens off the crowd.
        let band = RaceZones.of(w).reach(road: road.id, s0: s - Double(halfAlong + 6), s1: s + Double(halfAlong + 6), side: side)
        let c0 = f.p + r3 * (max(hw + 0.8, band) + halfAcross)
        // The ground under it as it's drawn: round its edge, and every 4 m inside.
        let flat = RouteDressing.Plot(SIMD3(c0.x, 0, c0.z), yaw: yaw)
        func at(_ x: Float, _ z: Float) -> SIMD2<Float> { let q = flat.at(x, 0, z); return SIMD2(q.x, q.z) }
        var g = ground.along([at(-halfAcross, -halfAlong), at(halfAcross, -halfAlong), at(halfAcross, halfAlong), at(-halfAcross, halfAlong)])
        for x in stride(from: -halfAcross + 2, to: halfAcross, by: 4) {
            for z in stride(from: -halfAlong + 2, to: halfAlong, by: 4) { let h = ground.at(at(x, z)); g = (min(g.low, h), max(g.high, h)) }
        }
        guard g.high - g.low <= steepest, let wl = w.waterLevel, g.low > wl + 0.8 else { return nil }
        // No other road may cross the square or its furniture and hall (a 4 m grid over the lot, a few metres beyond
        // the paving; this road itself is left out).
        let reachX = halfAcross + 3, reachZ = halfAlong + 6
        for x in stride(from: -reachX, through: reachX, by: 4) {
            for z in stride(from: -reachZ, through: reachZ, by: 4) where !RouteDressing.clear(w, road, s, flat.at(x, 0, z), 0.5) { return nil }
        }
        // Nor its own road, where it bends round behind.
        if let hit = w.index.nearest(SIMD2(c0.x, c0.z), within: halfAcross + hw), hit.dist < halfAcross + hw - 1.5 { return nil }
        let level = max(g.high - slab, w.ground(c0.x, c0.z).h)
        var site = Site(village: village, scene: name, road: road.id, s: s, plot: RouteDressing.Plot(SIMD3(c0.x, level, c0.z), yaw: yaw),
                        halfAcross: halfAcross, halfAlong: halfAlong, low: g.low, high: g.high)
        // Its building has somewhere to stand behind it.
        for piece in scene.pieces.dropFirst() where !piece.flat {
            let ref = self.ref(piece.model, w)
            guard let m = ModelLibrary.model(ref, exactly: .near), isBuilding(m), let facts = HouseSeating.facts(ref, book: HouseStyles.styles(w)) else { continue }
            let q = site.plot.at(Float(piece.at.x), 0, Float(piece.at.y)), pyaw = yaw - Float(piece.yaw * .pi / 180)
            guard HouseSeating.seat(facts, at: SIMD2(q.x, q.z), yaw: pyaw, scale: Float(piece.scale), on: ground, level: level + 0.15) != nil else { return nil }
            if site.building == nil {
                let mid = (facts.lo + facts.hi) / 2, size = facts.hi - facts.lo
                site.building = .oblong(.village, "square", RouteDressing.Plot(q, yaw: pyaw).at(mid.x, -20, mid.y), SIMD3(size.x, 60, size.y), yaw: pyaw)
            }
        }
        return site
    }

    /// A square's piece's model as the library has it: a bare name is the map's own.
    static func ref(_ model: String, _ w: WorldModel) -> String { model.contains(":") ? model : VillageScenes.library(w.design) + ":" + model }

    /// Whether a scene's piece is a building (seated as a house is) rather than a tree or a bench.
    static func isBuilding(_ m: ModelLibrary.Model) -> Bool {
        let b = m.bounds
        return !m.sways && b.hi.x - b.lo.x > 4 && b.hi.z - b.lo.z > 4 && b.hi.y > 3.5
    }
}

extension RouteDressing {
    /// A village's square: its scene laid out on its level paving, a wall under the paving's low side, its building seated
    /// behind it, its signs, and locals about it.
    static func square(_ ch: inout Chunk, _ w: WorldModel, _ q: VillageSquares.Site, rng: inout SeededRNG) {
        guard let scene = VillageScenes.scene(w.design, q.scene) else { return }
        let pl = q.plot, y = pl.p.y, yaw = pl.yaw
        let ground = HouseSeating.Ground(w), book = HouseStyles.styles(w)
        let look = HouseStyles.look(w, at: pl.p)
        // The retaining wall, in the place's own stone: a hand inside the paving's kerb, down past the lowest ground.
        if y - q.low > 0.2 {
            let half = SIMD2(q.halfAcross, q.halfAlong)
            ch.putUnder([("base:plinth", .place(pl.p, yaw: yaw) * HouseSeating.plinth(-half, half, depth: y - q.low + 0.4, proud: -0.05))], look: look)
        }
        // Each piece where the scene puts it (the first, the paving, whatever's there): on the paving when it's `flat`, a
        // building on a seat of its own, anything else on the ground under it; what stands in the race's band or in something
        // already there is left out.
        let zones = RaceZones.of(w)
        let onGround: (Float, Float) -> Float = { w.ground($0, $1).h }
        let level = RoadsideScenes.level
        for (i, piece) in scene.pieces.enumerated() where piece.drawn(on: level) {
            let at = pl.at(Float(piece.at.x), 0, Float(piece.at.y))
            let pyaw = yaw - Float(piece.yaw * .pi / 180), k = Float(piece.scale)
            let ref = VillageSquares.ref(piece.model, w)
            guard let m = ModelLibrary.model(ref, exactly: .near) else { continue }
            if i > 0, !piece.flat, VillageSquares.isBuilding(m), let facts = HouseSeating.facts(ref, book: book),
               let seat = HouseSeating.seat(facts, at: SIMD2(at.x, at.z), yaw: pyaw, scale: k, on: ground, level: y + 0.15) {
                let t: simd_float4x4 = .place(SIMD3(at.x, seat.y + Float(piece.lift), at.z), yaw: pyaw, scale: k)
                let paints = look.paints(m.materialNames)
                ch.village.put(ref, t, tints: paints.tints.merging(piece.tint) { $1 }, builds: paints.builds, ground: onGround, level: seat.y, fronts: true)
                ch.putUnder(HouseSeating.under(facts, seat, .place(SIMD3(at.x, seat.y, at.z), yaw: pyaw), scale: k), look: look)
                ch.note(footprint(m, t, .village, "square"))
                continue
            }
            let py = (piece.flat ? y : groundY(w, at)) + Float(piece.lift)
            let t: simd_float4x4 = .place(SIMD3(at.x, py, at.z), yaw: pyaw, scale: k)
            // A tree sways in its own time.
            let phase: Float? = m.sways ? Float(Noise.hash(Int32(at.x * 4), Int32(at.z * 4), 77) % 7000) / 1000 : nil
            if i == 0 {
                ch.village.put(ref, t, tints: piece.tint, phase: phase)
                continue
            }
            place(&ch, w, zones) {
                $0.village.put(ref, t, tints: piece.tint, phase: phase, ground: onGround)
                // A tree by its trunk: its crown reaches over the lamps and benches.
                $0.note(m.sways ? .round(.village, "tree", SIMD3(at.x, py, at.z), radius: 0.35 * k, height: 8 * k) : footprint(m, t, .village, "square"))
            }
        }
        for sign in VillageScenes.signs(w.design, q.scene) {
            let at = pl.at(Float(sign.at.x), Float(sign.at.y), Float(sign.at.z))
            let art: Art = sign.neon ? .neon(sign.text, sign.sub, sign.fill, checker: false) : .flat(sign.text, sign.sub, fill: sign.fill, text: sign.ink)
            ch.banners.append(Banner(art: art, position: at, yaw: yaw - Float(sign.yaw * .pi / 180), width: Float(sign.size.x), height: Float(sign.size.y)))
        }
        // Locals in the square.
        for _ in 0..<Int.random(in: 4...8, using: &rng) {
            ch.crowd.append(pl.at(Float.random(in: -q.halfAcross * 0.8...q.halfAcross * 0.8, using: &rng), 0.15, Float.random(in: -q.halfAlong * 0.8...q.halfAlong * 0.8, using: &rng)))
        }
    }
}
