import Foundation
import simd
import BikarCore
import BikarModelKit

/// A map's villages (its places of a kind: `w.villages`), built along every road through them from the map's
/// villages.json (`VillageBook`, AGENTS.md "villages.json: how the villages are built"): houses of the place's style
/// tight at the kerb in the heart, in gardens further out and the odd farm or shed at the edge, each a house model in
/// the house's own colours and stone (`HouseLook`); lamps, the kerb's bollards or planters, benches, bunting; its square
/// (a scene, `VillageSquares`) where the road comes nearest the middle; and, as its kind says, a pier, jetties on a lake shore or a
/// working quay. Nothing here knows one map, village or kind from another: it's all in the data.
extension RouteDressing {
    /// A local frame at `p` turned by `yaw`: x across (into the plot), z along the road.
    struct Plot {
        let p: SIMD3<Float>
        let yaw: Float
        let cs: Float
        let sn: Float
        init(_ p: SIMD3<Float>, yaw: Float) { self.p = p; self.yaw = yaw; cs = cos(yaw); sn = sin(yaw) }
        func at(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { p + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        var right: SIMD3<Float> { SIMD3(cs, 0, -sn) }
        var along: SIMD3<Float> { SIMD3(sn, 0, cs) }
    }

    private static func hx(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// A model by reference (a bare name is the base's).
    static func fileModel(_ ref: String) -> ModelLibrary.Model? { ModelLibrary.model(ref.contains(":") ? ref : "base:" + ref) }

    /// A model placed in the chunk (in its levels of detail, `VillageDetail`), its footprint (its extent, turned with it) noted as `kind` of `system`.
    @discardableResult
    static func putModel(_ ch: inout Chunk, _ ref: String, at p: SIMD3<Float>, yaw: Float, scale: Float = 1, tints: [String: SIMD3<Float>] = [:],
                         phase: Float? = nil, ground: ((Float, Float) -> Float)? = nil, note: (Footprint.System, String)? = nil) -> ModelLibrary.Model? {
        guard let m = fileModel(ref) else { return nil }
        let t: simd_float4x4 = .place(p, yaw: yaw, scale: scale)
        ch.village.put(ref.contains(":") ? ref : "base:" + ref, t, tints: tints, phase: phase, ground: ground)
        if let note { ch.note(footprint(m, t, note.0, note.1)) }
        return m
    }

    /// A model's footprint where it stands: its extent's box (its bottom's middle, its size), turned with it.
    static func footprint(_ m: ModelLibrary.Model, _ t: simd_float4x4, _ system: Footprint.System, _ kind: String) -> Footprint {
        // What stands, not the light it gives (a lamp's pool, its halo).
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for part in m.parts {
            for piece in part.pieces where ![.light, .halo, .lamplight].contains(piece.look) {
                for p in piece.mesh.positions { lo = simd_min(lo, p + part.pivot); hi = simd_max(hi, p + part.pivot) }
            }
        }
        let b: (lo: SIMD3<Float>, hi: SIMD3<Float>) = lo.x > hi.x ? m.bounds : (lo: lo, hi: hi)
        let s = simd_length(SIMD3(t.columns.0.x, t.columns.0.y, t.columns.0.z))
        let mid = (b.lo + b.hi) / 2
        let base = t * SIMD4(mid.x, b.lo.y, mid.z, 1)
        let yaw = atan2(-t.columns.0.z, t.columns.0.x)
        return .box(system, kind, SIMD3(base.x, base.y, base.z), (b.hi - b.lo) * s, yaw: yaw)
    }

    /// Where a village's square stands on a road: the road's nearest point to the village's middle, when this road is
    /// the one that comes closest of all.
    struct VillageAnchor {
        let village: TerrainWorld.Village
        let s: Double
        let side: Float
    }

    static func villageAnchors(_ w: WorldModel, _ road: Road, from a: Double, to b: Double) -> [VillageAnchor] {
        var out: [VillageAnchor] = []
        let mid = road.line.position((a + b) / 2)
        for village in w.villages where simd_distance(mid, village.centre) < village.radius + Float(b - a) / 2 + 60 {
            func nearest(_ line: RoutePolyline) -> (s: Double, d: Float) {
                var best: Float = .greatestFiniteMagnitude, at = 0
                for (i, q) in line.xz.enumerated() {
                    let d = simd_distance_squared(q, village.centre)
                    if d < best { best = d; at = i }
                }
                return (Double(at) * RoutePolyline.step, sqrt(best))
            }
            let mine = nearest(road.line)
            guard mine.s >= a, mine.s < b, mine.d < village.radius * 0.6 else { continue }
            var closest = mine.d
            for line in [w.route.main] + Array(w.route.branches.values) + w.route.extras where line.xz.count != road.line.xz.count || line.xz.first != road.line.xz.first {
                closest = min(closest, nearest(line).d)
            }
            guard mine.d <= closest + 0.5 else { continue }
            let f = road.frame(mine.s)
            let dot = simd_dot(f.r, village.centre - SIMD2(f.p.x, f.p.z))
            out.append(VillageAnchor(village: village, s: mine.s, side: abs(dot) < 12 ? 1 : (dot > 0 ? 1 : -1)))
        }
        return out
    }

    // MARK: One step of a village street

    static func villageStep(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double,
                            _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), village: TerrainWorld.Village, t: Float,
                            anchors: [VillageAnchor], lastHouse: inout [Float: Double], signs: inout Set<String>, fences: inout FenceRun,
                            start a: Double = -.infinity, end b: Double = .infinity, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let yaw = yawFacing(f.d)
        let book = HouseStyles.styles(w)
        guard let kind = book.kinds[village.place.rawValue] else { return }
        let core = t < 0.4, inner = t < 0.75
        func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &rng) < p }
        // Race furniture wins (RaceZones): the street's furniture that would reach into its band is built into nothing
        // instead (so the dice fall the same), and what's built keeps clear of what's already there (`place`).
        // Says whether it was built.
        let zones = RaceZones.of(w)
        @discardableResult
        func unlessRaced(_ side: Float, offset: Float, half: Float, _ build: (inout Chunk) -> Void) -> Bool {
            let q = off(f, side, offset)
            if zones.blocks(road: road.id, s: s, side: side, offset: offset, halfAlong: half, halfAcross: half) || MapPlacements.plan(w).clears(SIMD2(q.x, q.z)) {
                var nothing = Chunk()
                build(&nothing)
                return false
            }
            return place(&ch, w, zones, build)
        }
        /// A village lamp, as the roadside's street lamps (`streetLamp`): behind the race's barriers and boards, never in
        /// an arch or a banner's post, the crowd round it.
        func villageLamp(_ side: Float) {
            guard let lamp = kind.lamp.map({ $0.contains(":") ? $0 : "base:" + $0 }), let model = fileModel(lamp) else { return }
            guard !zones.blocks(road: road.id, s0: s - 0.4, s1: s + 0.4, side: side, inner: hw + 1.0, only: [.point]) else { return }
            let back: Float = zones.blocks(road: road.id, s0: s - 0.4, s1: s + 0.4, side: side, inner: hw + 1.0, only: [.line]) ? 0.6 : 0
            var trial = Chunk()
            if ch.footprints != nil { trial.footprints = [] }
            let q = off(f, side, hw + 1.2 + back)
            let t: simd_float4x4 = .place(SIMD3(q.x, f.p.y, q.z), yaw: 0)
            // Drawn by how near it is (Furniture).
            furnish(&trial, lamp, t)
            trial.note(footprint(model, t, .village, "lamp"))
            guard !RaceZones.enabled || !trial.solids.contains(where: { ch.standsInSolid($0) }) else { return }
            ch.absorb(trial)
        }
        // Parked cars, boats on trailers, the quay's stalls and tables.
        streetLife(&ch, w, road, s, f, village: village, kind: kind, t: t)

        // The name at the edge of the village, on the right as you come in: at the first place there's room for it.
        if t > 0.88, t < 0.99, Int(s) % 2 == 0, !signs.contains(village.name) {
            let post = off(f, 1, hw + 2.0)
            let y = groundY(w, post)
            let stands = unlessRaced(1, offset: hw + 2.0, half: 0.4) {
                $0.props.box(SIMD3(post.x, y - 0.2, post.z), SIMD3(0.14, 2.2, 0.14), yaw: yaw, hx(0x55575E))
                $0.note(.box(.village, "sign", SIMD3(post.x, y - 0.2, post.z), SIMD3(0.14, 2.2, 0.14), yaw: yaw))
                $0.banners.append(Banner(art: .flat(village.name.uppercased(), nil, fill: 0xF2EFE6, text: 0x1A3A6A),
                                         position: SIMD3(post.x, y + 2.5, post.z), yaw: yaw, width: max(1.8, Float(village.name.count) * 0.22 + 0.5), height: 0.7))
            }
            if stands { signs.insert(village.name) }
        }

        if kind.quay {
            quayStep(&ch, w, road, s, f, t: t, kind: kind, rng: &rng)
            if core, Int(s) % 4 == 0, let ref = kind.lights { streetLights(&ch, w, road, s, f, ref) }
            return
        }

        // Houses: tight at the kerb in the core, gardens between them further out, the odd farm at the edge. Each is
        // built the village's own way (its style), the odd one out excepted.
        let style = HouseStyles.style(w, at: village.centre).0
        let squares = VillageSquares.plan(w)
        // The square's ground is kept for it from the moment the street comes near: no lamp, car or planter in its paving.
        for q in squares where q.road == road.id && abs(q.s - s) < 70 && !ch.solids.contains(where: { $0.kind == "paving" && simd_distance($0.centre, q.centre) < 1 }) {
            ch.solids.append(q.paved)
        }
        let ground = HouseSeating.Ground(w)
        // Where the map says which shops open here (its zones), a house is a shop only where one has its place.
        let planned = TownPlan.plans(w, village.name)
        for side: Float in [-1, 1] {
            // Shoulder to shoulder in the heart (a gap between the eaves), an alley or a garden now and then.
            let dice = roll(road.id, Int(lastHouse[side]!) &* 2 + (side > 0 ? 1 : 0), w.seed &+ 4711)
            let gap: Double = core ? (dice % 100 < 16 ? 4 + Double(dice / 100 % 5) : 0.4 + Double(dice / 100 % 12) / 10)
                : (inner ? Double.random(in: 5...12, using: &rng) : Double.random(in: 30...70, using: &rng))
            guard s - lastHouse[side]! > gap else { continue }
            // Clear of the fence or wall the chunk before laid past its end.
            if inner, !core, s - a < 4 { continue }
            // The house's look, from its plot, under snow above the snow line.
            let spot = off(f, side, hw + 6)
            let look = HouseStyles.snowed(HouseStyles.look(style, at: spot, unlike: ch.village.lastWall[side]), w, at: spot)
            let picked = pickHouse(kind, core: core, inner: inner, look: look, rng: &rng)
            // (A place whose plot had no room is the next house's; one too near a chunk's end for a house is the next chunk's.)
            let reach = 7.0
            var opening = !planned || !inner ? nil : TownPlan.site(w, village.name, SIMD2(f.p.x, f.p.z), f.d, f.r * side, from: Float(max(a - reach - s, -12)),
                                                                   to: Float(min(9, b - reach - s)), not: ch.opened)
            let open = opening == nil ? [] : houses(kind, core: true, inner: true, look: look).filter(\.shop)
            if open.isEmpty { opening = nil }
            let homes = !planned ? [] : houses(kind, core: core, inner: inner, look: look).filter { !$0.shop }
            guard var first = opening == nil ? picked : open[Int(dice / 1700) % open.count] else { lastHouse[side] = s + 8; continue }
            if planned, opening == nil, first.shop {
                guard !homes.isEmpty else { lastHouse[side] = s + 8; continue }
                first = homes[Int(dice / 1700) % homes.count]
            }
            let kerb = core || opening != nil
            // One of those that share its plots, not the one next door again, and now and then side on to the road.
            let others = first.shop ? [] : HouseStyles.alike(first.house, book)
            let pool = ([first.house] + others).filter { $0 != ch.village.last[side] }
            if !others.isEmpty, !pool.isEmpty { first.house = pool[Int(dice / 1200) % pool.count] }
            let quarter: Float = dice / 7 % 2 == 0 ? .pi / 2 : -.pi / 2
            let turns: [Float] = others.isEmpty ? [0] : (dice / 11 % 100 < 22 ? [quarter, 0] : [0, quarter])
            let back = kerb ? 2.6 + Float.random(in: 0...1.2, using: &rng)
                : (inner ? 6 + Float.random(in: 0...5, using: &rng) : 12 + Float.random(in: 0...16, using: &rng))
            // Where the dice put it; else a little further back or nearer, or the other way round; else another house that
            // suits the ground (a narrower or shallower one on a steep street); else the plot is left empty.
            let backs: [Float] = kerb ? [back, back + 1.5, back + 3] : [back, back + 3, max(back - 3, 5), back + 7]
            var tries = [first]
            for house in open + others.map({ (house: $0, shop: false) }) + (planned ? homes : houses(kind, core: core, inner: inner, look: look)) where !tries.contains(where: { $0.house == house.house }) {
                tries.append(house)
            }
            var found: HousePlot?
            search: for house in tries.prefix(9) {
                for turn in house.shop ? [0] : turns {
                    for back in backs {
                        found = housePlot(ch, w, road, s, side: side, house, look: look, back: back, turn: turn, inner: inner, squares: squares, on: ground,
                                          from: a, to: b, verge: inner && !core ? 3 : 0)
                        if found != nil { break search }
                    }
                }
            }
            guard let at = found else { lastHouse[side] = s + (core ? 4 : 6); continue }
            // The houses by the kerb in their most detailed on Ultra, close by.
            ch.putHouse(at.ref, at.facts, at.seat, at: at.origin, yaw: at.yaw, look: look, w, fronts: core || back < 12)
            if at.shop, let sign = book.shopSigns[at.house], opening != nil || (!planned && !kind.shops.isEmpty) {
                let name = opening?.name ?? kind.shops[Int.random(in: 0..<kind.shops.count, using: &rng)]
                ch.opened.insert(name)
                let q = simd_float4x4.place(SIMD3(at.origin.x, at.seat.y, at.origin.y), yaw: at.yaw) * SIMD4(Float(sign.sign.x), Float(sign.sign.y), Float(sign.sign.z), 1)
                let fill = opening?.board?.fill ?? sign.fills[ModelMaterials.buildMaterials[look.wallMat.rawValue]] ?? sign.fill
                ch.banners.append(Banner(art: .flat(name, nil, fill: fill, text: opening?.board?.ink ?? sign.text), position: SIMD3(q.x, q.y, q.z), yaw: at.yaw + .pi,
                                         width: Float(sign.size.x), height: Float(sign.size.y)))
                ch.shops?.append(.init(at: SIMD2(q.x, q.z), out: SIMD2(-sin(at.yaw), -cos(at.yaw)), name: name, trade: opening?.trade))
                shopNeon(&ch, opening.map { $0.neon.isEmpty ? kind.neon : $0.neon } ?? kind.neon, sign, on: .place(SIMD3(at.origin.x, at.seat.y, at.origin.y), yaw: at.yaw))
            }
            // Its steps, then its flower troughs and washing line: they keep clear of what's there (its steps too), but not of
            // their own house. No troughs behind a porch or a shopfront; nor anything by a chunk's ends or another road, where
            // the house next door may be another chunk's or another road's.
            if let steps = at.steps { ch.note(steps) }
            let alone = !RaceZones.enabled || (s - a > 16 && b - s > Double(at.along) + 16
                && w.index.otherRoad(at.walls.centre, within: 34, line: road.id, s: Float(s)) == nil)
            if alone, at.turn == 0 {
                houseExtras(&ch, w, base: SIMD3(at.walls.centre.x, at.seat.low - 0.25, at.walls.centre.y), yaw: at.yaw + at.facts.turn - (side > 0 ? .pi / 2 : -.pi / 2),
                            side: side, frontage: at.facts.frontage, depth: at.facts.depth, kind: kind, core: core, inner: inner, porch: at.facts.porch)
            }
            ch.note(at.body)
            ch.village.roofs.append(at.roof)
            ch.village.last[side] = at.house
            ch.village.lastWall[side] = look.wall
            lastHouse[side] = s + Double(at.along)
            if inner, s - a > 14 { behind(&ch, w, road, s, side: side, at, kind: kind, style: style, squares: squares, on: ground, from: a, to: b - 14) }
        }

        // Street furniture.
        if core {
            if Int(s) % 22 == 0 { villageLamp(Int(s) % 44 == 0 ? -1 : 1) }
            if Int(s) % 64 == 20, kind.bunting { bunting(&ch, w, road, s, f, rng: &rng) }
            if Int(s) % 18 == 9, let kerb = kind.kerb {
                let side: Float = Int(s) % 36 == 9 ? -1 : 1
                let q = off(f, side, hw + 0.9)
                unlessRaced(side, offset: hw + 0.9, half: 0.6) {
                    putModel(&$0, kerb, at: SIMD3(q.x, groundY(w, q), q.z), yaw: yaw, note: (.village, "kerb"))
                }
            }
            if Int(s) % 46 == 30, !RaceZones.enabled || (s - a > 4 && b - s > 4 && w.index.otherRoad(SIMD2(f.p.x, f.p.z), within: hw + 10, line: road.id, s: Float(s)) == nil) {
                let side: Float = Int(s) % 92 == 30 ? 1 : -1
                let q = off(f, side, hw + 1.5)
                unlessRaced(side, offset: hw + 1.5, half: 0.9) {
                    putModel(&$0, "base:village-bench", at: SIMD3(q.x, groundY(w, q), q.z), yaw: yaw + (side > 0 ? .pi : 0), note: (.village, "bench"))
                }
            }
            if Int(s) % 170 == 100 {
                let q = off(f, -1, hw + 1.4)
                unlessRaced(-1, offset: hw + 1.4, half: 1.6) { putModel(&$0, "base:bike-rack", at: SIMD3(q.x, groundY(w, q), q.z), yaw: yaw, note: (.village, "bikeRack")) }
            }
        } else if inner {
            if Int(s) % 38 == 0 { villageLamp(Int(s) % 76 == 0 ? -1 : 1) }
            /// Whether a terrace house of the core can stand by the 4 m from here (the kerbside walls and fences give way
            /// at the core's edge, whichever is built first and wherever the chunk ends).
            func byTheCore() -> Bool {
                RaceZones.enabled && stride(from: s - 14, through: s + 6, by: 2).contains { q in
                    q >= 0 && q <= road.line.length && (w.village(at: road.line.position(q))?.t ?? 1) < 0.4
                }
            }
            if Int(s) % 4 == 0, (Int(s / 60) + road.id) % 3 == 0, kind.lane == "wall", !byTheCore() {
                // It stops short of a roadside scene's ground.
                let beside = [0.0, 2, 4].map { off(road.frame(min(s + $0, road.line.length)), 1, hw + 2.4) }
                if !beside.contains(where: { RoadsideScenes.blocks(w, SIMD2($0.x, $0.z), margin: 0.4) }) {
                    unlessRaced(1, offset: hw + 2.4, half: 0.4) { wall(&$0, w, f, road.frame(min(s + 4, road.line.length)), side: 1) }
                }
            }
            if Int(s) % 4 == 0, (Int(s / 60) + road.id) % 3 == 1, kind.lane == "fence", !byTheCore() {
                let s1 = min(s + 4, road.line.length)
                fences.lay(-1, from: s, to: s1) { post in
                    unlessRaced(-1, offset: hw + 2.6, half: 0.2) { fence(&$0, w, f, road.frame(s1), side: -1, startPost: post) }
                }
            }
        } else {
            if Int(s) % 50 == 0 { pole(&ch, w, f, road.frame(min(s + 50, road.line.length)), side: -1, from: poleOffset(zones, road.id, s), to: poleOffset(zones, road.id, min(s + 50, road.line.length))) }
        }
        if inner, Int(s) % 4 == 0, let ref = kind.lights { streetLights(&ch, w, road, s, f, ref, apart: core ? 24 : 44) }
        if kind.jetties { lakeShoreStep(&ch, w, road, s, f, rng: &rng) }
        if kind.pier { pierStep(&ch, w, s, f, rng: &rng) }

        // The square, where the road comes nearest the village's heart.
        for q in squares where q.road == road.id && Int(q.s / 2) == Int(s / 2) { square(&ch, w, q, rng: &rng) }
    }

    // MARK: Which house goes here

    /// A house on its plot: which, where it stands, and what it takes up.
    struct HousePlot {
        var house: String
        var shop: Bool
        var ref: String
        var facts: HouseSeating.Facts
        var seat: HouseSeating.Seat
        /// Where the model's origin goes, and its turn.
        var origin: SIMD2<Float>
        var yaw: Float
        /// Its turn from facing the road (a quarter, side on), and how far back from the road's middle its back wall is.
        var turn: Float
        var rear: Float
        /// What it covers seen from above, its eaves and all.
        var roof: Footprint
        /// How much of the road's side it takes, its walls' ground, all its ground (its porch and steps too), and its steps'.
        var along: Float
        var walls: Footprint
        var lot: Footprint
        /// Its walls, porch and shopfront, for the street's furniture, its crowd and the house next door to keep off (its
        /// steps are noted apart, and leave room beside them).
        var body: Footprint
        var steps: Footprint?
    }

    /// The turn that faces a house's front to the road from its `side`.
    static func facing(_ d: SIMD2<Float>, side: Float, _ f: HouseSeating.Facts) -> Float { yawFacing(d) + (side > 0 ? .pi / 2 : -.pi / 2) - f.turn }

    /// `house` stood `back` metres behind the kerb from `s` along the road, turned `turn` from facing it, or nil where it
    /// can't stand there. `behind`: in the row behind the street's, where no road may come nearer than its own. `a` to `b`:
    /// the chunk's stretch of the road. `verge`: the kerbside its porch and steps keep off (a garden wall's or a fence's).
    static func housePlot(_ ch: Chunk, _ w: WorldModel, _ road: Road, _ s: Double, side: Float, _ house: (house: String, shop: Bool), look: HouseLook, back: Float,
                          turn: Float = 0, behind: Bool = false, inner: Bool, squares: [VillageSquares.Site], on ground: HouseSeating.Ground,
                          from a: Double, to b: Double, verge: Float = 0) -> HousePlot? {
        let hw = RouteMap.halfWidth, zones = RaceZones.of(w), book = HouseStyles.styles(w)
        // Its snowy self where it's under snow and has one.
        let families = HouseStyles.families(book)
        guard let (ref, _) = (look.snow == nil ? nil : HouseStyles.model(house.house + "-snow", look, families: families)) ?? HouseStyles.model(house.house, look, families: families),
              let facts = HouseSeating.facts(ref, book: book) else { return nil }
        /// A rectangle of the model's as it lies by the road at `f`: from its origin out from the road (x) and along it (y).
        func lie(_ r: (lo: SIMD2<Float>, hi: SIMD2<Float>), _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>)) -> (lo: SIMD2<Float>, hi: SIMD2<Float>) {
            let yaw = facing(f.d, side: side, facts) + turn, cs = cos(yaw), sn = sin(yaw)
            let at = facts.corners(r.lo, r.hi).map { v -> SIMD2<Float> in
                let q = SIMD2(v.x * cs + v.y * sn, v.y * cs - v.x * sn)
                return SIMD2(simd_dot(q, f.r * side), simd_dot(q, f.d))
            }
            return (at.dropFirst().reduce(at[0], simd_min), at.dropFirst().reduce(at[0], simd_max))
        }
        // Its near wall's distance out: its porch, its steps and what stands before it clear of the tarmac, whatever the
        // dice, and its eaves clear of the lamps at the kerb.
        let f0 = road.frame(s), w0 = lie((facts.lo, facts.hi), f0), eaves0 = lie(facts.eaves, f0)
        let forward = max(turn == 0 ? facts.forward : 0, w0.lo.x - lie(facts.lot, f0).lo.x), depth = w0.hi.x - w0.lo.x
        var setback = hw + max(back, forward + max(HouseSeating.offRoad, verge), w0.lo.x - eaves0.lo.x + 1.6)
        // Its place along the road is all it takes there: its walls, porch, steps and eaves.
        let along = eaves0.hi.y - eaves0.lo.y
        // Behind the race furniture's band, where there is one (RaceZones), with room for a shop's café table in front: the
        // street opens up at a finish or a climb's top in the village. (A stride clear of it: the band's own test
        // counts the front's corners 5 cm round, and a street that bends a little brings them nearer.)
        let clearance = max(3.2, forward) + 0.1
        let band = zones.reach(road: road.id, s0: s, s1: s + Double(along), side: side)
        if band > 0 { setback = max(setback, band + clearance + 0.3) }
        // A house is finished in the chunk that starts it: the next chunk's first house knows nothing of it.
        guard s + Double(along) <= b - 0.5 else { return nil }
        let mid = s + Double(along / 2), fc = road.frame(min(mid, road.line.length))
        // The model's origin, its near wall `setback` out and the middle of all it takes at `mid` along the road.
        let yaw = facing(fc.d, side: side, facts) + turn, cs = cos(yaw), sn = sin(yaw)
        func turned(_ v: SIMD2<Float>) -> SIMD2<Float> { SIMD2(v.x * cs + v.y * sn, v.y * cs - v.x * sn) }
        let near = lie((facts.lo, facts.hi), fc).lo.x, over = lie(facts.eaves, fc)
        let origin = SIMD2(fc.p.x, fc.p.z) + fc.r * side * (setback - near) - fc.d * ((over.lo.y + over.hi.y) / 2)
        /// A rectangle of the model's where it stands: its middle, and its sizes in its own frame.
        func rect(_ kind: String, _ lo: SIMD2<Float>, _ hi: SIMD2<Float>, _ seat: HouseSeating.Seat?, top: Float) -> Footprint {
            let c = origin + turned((lo + hi) / 2), low = seat?.low ?? 0
            return .oblong(.village, kind, SIMD3(c.x, low - 0.25, c.y), SIMD3(hi.x - lo.x, (seat?.y ?? 0) - low + top, hi.y - lo.y), yaw: yaw)
        }
        let walls = rect("house", facts.lo, facts.hi, nil, top: 8), c2 = walls.centre
        // Room for it: no other road under the footprint, and dry land.
        let reach = hw + depth / 2 + 1.5
        guard (w.index.nearest(c2, within: reach)?.dist ?? .greatestFiniteMagnitude) > reach,
              !rect("lot", facts.lot.lo, facts.lot.hi, nil, top: 1).corners.contains(where: { w.index.nearest($0, within: hw + HouseSeating.offRoad - 0.25) != nil }) else { return nil }
        let lotCentre = origin + turned((facts.lot.lo + facts.lot.hi) / 2)
        // Nor on ground the map keeps clear for something of its own (props.json's `clear`: a garage's yard).
        if MapPlacements.keepsClear(w, rect("lot", facts.lot.lo, facts.lot.hi, nil, top: 1)) { return nil }
        // Out of another road's kerbside (its fences, its parked cars), which another chunk lays; and in the row behind, of
        // the houses along it.
        if RaceZones.enabled, rect("lot", facts.lot.lo, facts.lot.hi, nil, top: 1).corners.contains(where: { w.index.otherRoad($0, within: hw + 3.2, line: road.id, s: Float(mid)) != nil }) { return nil }
        if behind {
            guard w.village(at: c2) != nil, w.index.otherRoad(c2, within: 48, line: road.id, s: Float(mid)) == nil,
                  (w.index.nearest(c2, within: setback)?.dist ?? .greatestFiniteMagnitude) > setback - 1 else { return nil }
        }
        let roof = rect("eaves", facts.eaves.lo, facts.eaves.hi, nil, top: 100)
        if ch.village.roofs.contains(where: { $0.overlaps(roof, slack: -0.1) }) { return nil }
        // All of it nearer to this stretch of the road than to any other of the same road's: inside a tight bend, or where the
        // lap closes, that ground is another chunk's to build on.
        if roof.corners.contains(where: { p in
            guard let hit = w.index.nearest(p, within: setback + depth + 8), hit.line == road.id else { return false }
            return Double(hit.s) < a - 1 || Double(hit.s) > b + 1
        }) { return nil }
        if !w.lakes.isEmpty, w.lakes.signedDistance(c2, band: 12) < 8 { return nil }
        if w.shoreDistance(c2, limit: 40) < depth / 2 + 4 { return nil }
        // Off a scene's ground, and out of the band of any road's race furniture (a junction's other road too), with the
        // café table a shop sets out in front of it; and off the telegraph poles at the village's edge, and another road's
        // where that road runs close by.
        let half = simd_length(facts.lot.hi - facts.lot.lo) / 2
        if RaceZones.enabled {
            let front = Footprint.oblong(.village, "house", off(fc, side, setback + depth / 2 - clearance / 2), SIMD3(depth + clearance - 0.1, 8, along), yaw: yawFacing(fc.d))
            if RoadsideScenes.blocks(w, c2, margin: half) || zones.blocks(w, front) { return nil }
            // (The street's last houses reach to the first pole beyond them.)
            let beyond = [s - 4, s + Double(along) + 4].contains { (w.village(at: road.line.position(min(max($0, 0), road.line.length)))?.t ?? 1) >= 0.75 }
            if !inner || beyond, side < 0, onPole(zones, road, period: 50, near: mid, reach: Double(along) + 4, lotCentre, half) { return nil }
            if onOtherPoles(w, zones, road, s: mid, lotCentre, half) { return nil }
        }
        guard let seat = HouseSeating.seat(facts, at: origin, yaw: yaw, on: ground) else { return nil }
        if let wl = w.waterLevel, seat.low < wl + 0.8 { return nil }
        // All it takes, porch and steps and all, for the street's furniture, its crowd and the house next door to keep off;
        // clear of what already stands in this chunk (a kerbside wall or fence, a parked car, a planter, the house before it
        // round a bend) and of every village's square.
        let lot = rect("house", facts.lot.lo, facts.lot.hi, seat, top: 6)
        if RaceZones.enabled, ch.solids.contains(where: { simd_distance($0.centre, lot.centre) < $0.radius + lot.radius
            // (Beside a wall or another house it may touch; never a parked car, by however little.)
            && ($0.system == .streetLife ? $0.overlaps(lot) : $0.overlaps(lot, slack: 0.1)) }) { return nil }
        if squares.contains(where: { $0.takes(lot) }) { return nil }
        return HousePlot(house: house.house, shop: house.shop, ref: ref, facts: facts, seat: seat, origin: origin, yaw: yaw, turn: turn, rear: setback + depth, roof: roof,
                         along: along, walls: walls, lot: lot, body: rect("house", facts.body.lo, facts.body.hi, seat, top: 6),
                         steps: facts.steps.map { rect("steps", $0.lo, $0.hi, seat, top: 1) })
    }

    /// What stands behind some of the street's houses where the ground allows, so a village isn't one row deep: a house of its
    /// gardens or a barn of its edge, across a yard from `front`, facing any way but the back.
    static func behind(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, side: Float, _ front: HousePlot, kind: VillageBook.Kind,
                       style: VillageBook.Style?, squares: [VillageSquares.Site], on ground: HouseSeating.Ground, from a: Double, to b: Double) {
        var dice = SeededRNG(seed: UInt64(roll(Int(front.origin.x * 4), Int(front.origin.y * 4), w.seed &+ 6151)))
        guard RaceZones.enabled, Int.random(in: 0..<100, using: &dice) < 55 else { return }
        let book = HouseStyles.styles(w), hw = RouteMap.halfWidth
        let yard = front.rear - hw + Float.random(in: 5...11, using: &dice)
        let spot = off(road.frame(s), side, hw + yard), look = HouseStyles.snowed(HouseStyles.look(style, at: spot), w, at: spot)
        var pool = (houses(kind, core: false, inner: true, look: look) + houses(kind, core: false, inner: false, look: look)).filter { !$0.shop }
        for house in pool.map(\.house) { pool += HouseStyles.alike(house, book).filter { other in !pool.contains { $0.house == other } }.map { ($0, false) } }
        guard !pool.isEmpty else { return }
        pool.shuffle(using: &dice)
        let turn: Float = [0, .pi / 2, -.pi / 2][Int.random(in: 0..<3, using: &dice)], start = s + Double.random(in: 0...5, using: &dice)
        for house in pool.prefix(3) {
            for back in [yard, yard + 5] {
                guard let at = housePlot(ch, w, road, start, side: side, house, look: look, back: back, turn: turn, behind: true, inner: true,
                                         squares: squares, on: ground, from: a, to: b) else { continue }
                ch.putHouse(at.ref, at.facts, at.seat, at: at.origin, yaw: at.yaw, look: look, w)
                if let steps = at.steps { ch.note(steps) }
                ch.note(at.body)
                ch.village.roofs.append(at.roof)
                return
            }
        }
    }

    /// A house for a plot: one of its zone's choices by share (among those that suit the house's walls), one of the
    /// choice's houses; nil for an empty plot.
    static func pickHouse(_ kind: VillageBook.Kind, core: Bool, inner: Bool, look: HouseLook, rng: inout SeededRNG) -> (house: String, shop: Bool)? {
        let wall = ModelMaterials.buildMaterials[look.wallMat.rawValue]
        let zone = (core ? kind.core : inner ? kind.inner : kind.edge).filter { $0.walls.isEmpty || $0.walls.contains(wall) }
        var roll = Double.random(in: 0..<1, using: &rng)
        for c in zone {
            if roll < c.share {
                let house = c.houses[Int.random(in: 0..<c.houses.count, using: &rng)]
                return (house, c.shop)
            }
            roll -= c.share
        }
        return nil
    }

    /// Every house of a plot's zone that suits the house's walls, each once: what else could stand there.
    static func houses(_ kind: VillageBook.Kind, core: Bool, inner: Bool, look: HouseLook) -> [(house: String, shop: Bool)] {
        let wall = ModelMaterials.buildMaterials[look.wallMat.rawValue]
        var out: [(house: String, shop: Bool)] = []
        for c in core ? kind.core : inner ? kind.inner : kind.edge where c.walls.isEmpty || c.walls.contains(wall) {
            for h in c.houses where !out.contains(where: { $0.house == h }) { out.append((h, c.shop)) }
        }
        return out
    }

    /// Houses whose front is their +x side, where no `seat` says so (`HouseSeating`): a cottage, a chalet.
    static let endOnHouses = ["cottage", "cottage-b", "chalet", "chalet-snow"]

    // MARK: Lake shores and piers

    /// Jetties and moored boats where the lake road runs by the water, and a willow now and then.
    private static func lakeShoreStep(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double,
                                     _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), rng: inout SeededRNG) {
        guard Int(s) % 90 == 40 else { return }
        let hw = RouteMap.halfWidth
        for side: Float in [-1, 1] {
            let shore = off(f, side, hw + 30)
            guard !w.lakes.isEmpty, w.lakes.signedDistance(SIMD2(shore.x, shore.z), band: 40) < 0 else { continue }
            // Walk out from the road to the water's edge, then plank a jetty out over it.
            var o: Float = hw + 4
            var edge: SIMD3<Float>?
            while o < 60 {
                let q = off(f, side, o)
                if w.lakes.signedDistance(SIMD2(q.x, q.z), band: 40) < 1 { edge = q; break }
                o += 2
            }
            guard let edge else { continue }
            // The water it stands over: this lake's, on a map with more than one.
            let out = off(f, side, o + 4), lake = w.lakes.first(containing: SIMD2(out.x, out.z)) ?? 0
            guard lake < w.lakeLevels.count else { continue }
            let level = w.lakeLevels[lake]
            // Its +x runs out from the road, its water's edge at its origin.
            let pl = Plot(SIMD3(edge.x, level, edge.z), yaw: yawFacing(f.d) + (side < 0 ? .pi : 0))
            putModel(&ch, "base:scene-jetty", at: pl.p, yaw: pl.yaw, note: (.village, "jetty"))
            // A boat on its other side.
            let hulls: [UInt32] = [0xD94A3A, 0x2E6FB8, 0xE8E0C8]
            let hull = hx(hulls[Int.random(in: 0..<hulls.count, using: &rng)]), swing = Float.random(in: -0.15...0.15, using: &rng)
            putModel(&ch, "base:rowing-boat", at: pl.at(4.6, -0.22, -2.1), yaw: pl.yaw - .pi / 2 + swing, tints: ["paint": hull])
            // A willow near it.
            let tree = off(f, side, max(hw + 6, o - 6), along: -8)
            ch.animated.append(PropKit.library.mesh(.willow, far: false), .place(SIMD3(tree.x, groundY(w, tree) - 0.2, tree.z), yaw: Float.random(in: 0...6.28, using: &rng), scale: 1.1), phase: Float.random(in: 0...7, using: &rng))
            ch.note(.round(.village, "tree", SIMD3(tree.x, groundY(w, tree) - 0.2, tree.z), radius: 0.5, height: 9))
        }
    }

    /// A fishing village's pier: where its road runs by the sea, a timber pier out over the water on tarred piles,
    /// a lamp and a stack of pots at its end, and a couple of small boats tied alongside.
    private static func pierStep(_ ch: inout Chunk, _ w: WorldModel, _ s: Double,
                                 _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), rng: inout SeededRNG) {
        guard Int(s) % 110 == 54, let wl = w.waterLevel else { return }
        for side: Float in [1, -1] {
            // Walk out from the road to the water's edge.
            guard let o = waterEdge(w, f, side: side, wl: wl) else { continue }
            let length: Float = 40
            // Open water all the way out, and no road, bridge or tunnel anywhere near.
            let tip = off(f, side, o + length), mid = off(f, side, o + length / 2)
            guard w.ground(tip.x, tip.z).h < wl - 1, w.ground(mid.x, mid.z).h < wl - 0.6,
                  w.index.nearest(SIMD2(tip.x, tip.z), within: 40) == nil, w.index.nearest(SIMD2(mid.x, mid.z), within: 22) == nil,
                  !w.inSpan(SIMD2(tip.x, tip.z), within: 60) else { continue }
            let out2 = f.r * side
            // Its land end 4 m up the shore, beyond the roadside's wall and kerb: none where the water comes up to the road.
            guard o - 4 >= RouteMap.halfWidth + 3.6 else { continue }
            // (Its plot's +z runs out over the water: a plot faces its −z, so it faces the shore.)
            let pl = Plot(SIMD3(off(f, side, o - 4).x, wl + 1.25, off(f, side, o - 4).z), yaw: yawFacing(-out2))
            let wood = hx(0x9A7A54), pile = hx(0x4A3A2C)
            let total = length + 4
            ch.props.box(pl.at(0, 0, total / 2), SIMD3(2.8, 0.16, total), yaw: pl.yaw, wood, top: hx(0xB08E64))
            ch.note(.box(.village, "pier", pl.at(0, -3, total / 2), SIMD3(2.8, 7.4, total), yaw: pl.yaw))
            var z: Float = 2
            while z <= total {
                for x: Float in [-1.25, 1.25] { ch.props.box(pl.at(x, -4.2, z), SIMD3(0.24, 4.9, 0.24), yaw: pl.yaw, pile) }
                ch.props.box(pl.at(0, -0.3, z), SIMD3(2.9, 0.18, 0.2), yaw: pl.yaw, pile)
                z += 4.25
            }
            // A rail along one side, a lamp and lobster pots at the end.
            for z in stride(from: Float(6), through: total, by: 4) { ch.props.box(pl.at(1.3, 0.16, z), SIMD3(0.1, 1.0, 0.1), yaw: pl.yaw, pile) }
            ch.props.beam(pl.at(1.3, 1.12, 6), pl.at(1.3, 1.12, total), width: 0.09, wood)
            let lamp = pl.at(-1.1, 0.16, total - 0.6)
            ch.props.box(lamp, SIMD3(0.14, 3.0, 0.14), yaw: pl.yaw, hx(0x3A3D46))
            ch.glow.box(lamp + SIMD3(0, 3.0, 0), SIMD3(0.4, 0.3, 0.4), yaw: 0, hx(0xFFD49A, 1.6))
            ch.lamps.append(lamp + SIMD3(0, 2.9, 0))
            for k in 0..<3 { ch.props.box(pl.at(0.5 - Float(k % 2) * 0.7, 0.16 + Float(k / 2) * 0.5, total - 2.2 - Float(k % 2) * 0.4), SIMD3(0.8, 0.5, 0.6), yaw: pl.yaw + Float(k) * 0.3, hx(0x6A5A40)) }
            // Small boats alongside, out where the water has some depth.
            for (x, z) in [(-3.2, total - 7), (3.3, total - 15), (-3.1, total - 22)] as [(Float, Float)] where Double.random(in: 0..<1, using: &rng) < 0.8 {
                let b = pl.at(x, 0, z)
                guard w.ground(b.x, b.z).h < wl - 0.5 else { continue }
                boat(&ch, "base:dinghy", at: SIMD3(b.x, wl, b.z), yaw: pl.yaw + Float.random(in: -0.25...0.25, using: &rng),
                     hulls: [0x2E6FB8, 0xD94A3A, 0xF0E8D8, 0x2A7A5A, 0xE8B83A], rng: &rng)
            }
            return
        }
    }

    /// A boat (a model with a `paint` hull) afloat at `p`, its hull one of `hulls`.
    static func boat(_ ch: inout Chunk, _ ref: String, at p: SIMD3<Float>, yaw: Float, scale: Float = 1, hulls: [UInt32], rng: inout SeededRNG) {
        let hull = hx(hulls[Int.random(in: 0..<hulls.count, using: &rng)])
        putModel(&ch, ref, at: p, yaw: yaw, scale: scale, tints: ["paint": hull])
    }

    /// How far out from the road, on one side, the land ends and the sea begins (within 240 m), or nil.
    static func waterEdge(_ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, wl: Float) -> Float? {
        var o: Float = RouteMap.halfWidth + 5
        while o < 240 {
            let q = off(f, side, o)
            let g = w.ground(q.x, q.z)
            if g.h < wl - 0.2 { return g.sea > 0.001 ? o : nil }
            o += 2.5
        }
        return nil
    }

    // MARK: The quay

    /// A working harbour on the sea side of its road: a quay wall with bollards and ladders, moored fishing boats,
    /// crates and nets, a crane now and then, a lighthouse at the mole, and a marina.
    private static func quayStep(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double,
                                 _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), t: Float, kind: VillageBook.Kind, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let sea = seaSide(w, f)
        // The quay wall stands at the water's edge: walk out from the road on the sea side until the shore.
        var edgeO: Float = hw + 3
        var found = false
        while edgeO < 44 {
            let q = off(f, sea, edgeO)
            if w.shoreDistance(SIMD2(q.x, q.z), limit: 50) < 1.0 { found = true; break }
            edgeO += 1
        }
        // The marina lies off the shore wherever the water is, quay wall or no.
        if t < 0.8, Int(s) % 840 == 210 { marina(&ch, w, f, rng: &rng) }
        guard found else { return }
        edgeO = max(edgeO - 0.8, hw + 2.5)
        let wl = w.waterLevel ?? 0
        let yaw = yawFacing(f.d)
        if Int(s) % 2 == 0 {
            // Quay wall: granite face from the pavement down into the water, a capstone, and the paved quay from the kerb to the edge.
            let g = road.frame(min(s + 2, road.line.length))
            let a0 = off(f, sea, edgeO), a1 = off(g, sea, edgeO)
            let top0 = SIMD3(a0.x, f.p.y + 0.25, a0.z), top1 = SIMD3(a1.x, g.p.y + 0.25, a1.z)
            let bot0 = SIMD3(a0.x, wl - 3, a0.z), bot1 = SIMD3(a1.x, wl - 3, a1.z)
            let granite = hx(0x8A8880)
            if sea > 0 { ch.props.panel(top0, top1, bot0, bot1, granite) } else { ch.props.panel(top1, top0, bot1, bot0, granite) }
            let in0 = off(f, sea, hw + 0.05) + SIMD3(0, 0.25, 0), in1 = off(g, sea, hw + 0.05) + SIMD3(0, 0.25, 0)
            if sea > 0 { ch.props.panel(in0, top0 + SIMD3(0, 0.1, 0), in1, top1 + SIMD3(0, 0.1, 0), hx(0xA8A49E)) }
            else { ch.props.panel(top0 + SIMD3(0, 0.1, 0), in0, top1 + SIMD3(0, 0.1, 0), in1, hx(0xA8A49E)) }
            ch.props.beam(top0 + SIMD3(0, 0.3, 0), top1 + SIMD3(0, 0.3, 0), width: 0.5, hx(0x9A968E))   // the capstone
        }
        let zones = RaceZones.of(w)
        if Int(s) % 8 == 4 { place(&ch, w, zones) { putModel(&$0, "base:quay-bollard", at: off(f, sea, edgeO - 0.9) + SIMD3(0, 0.35, 0), yaw: 0, note: (.village, "bollard")) } }
        if Int(s) % 60 == 30 {
            // A fishing boat moored alongside, with its mast and nets.
            let b = off(f, sea, edgeO + 3.4, along: Float.random(in: -3...3, using: &rng))
            boat(&ch, "base:fishing-boat", at: SIMD3(b.x, wl, b.z), yaw: yaw + Float.random(in: -0.1...0.1, using: &rng), hulls: [0x2E6FB8, 0xD94A3A, 0x2A7A5A, 0xF0E8D8], rng: &rng)
        }
        if Int(s) % 20 == 10 {
            // An iron ladder down the wall and a mooring ring.
            let l = off(f, sea, edgeO - 0.1) + SIMD3(0, 0.25, 0)
            ch.props.beam(l, SIMD3(l.x, wl - 0.5, l.z), width: 0.06, hx(0x3A3A40))
            ch.props.beam(l + SIMD3(f.d.x, 0, f.d.y) * 0.4, SIMD3(l.x, wl - 0.5, l.z) + SIMD3(f.d.x, 0, f.d.y) * 0.4, width: 0.06, hx(0x3A3A40))
        }
        if Int(s) % 44 == 10 {
            let c0 = off(f, sea, min(hw + 2.8, edgeO - 2.5), along: Float.random(in: -2...2, using: &rng)) + SIMD3(0, 0.25, 0)
            place(&ch, w, zones) { putModel(&$0, "base:quay-crates", at: c0, yaw: yaw, note: (.village, "crates")) }
        }
        if Int(s) % 300 == 150 {
            place(&ch, w, zones) { putModel(&$0, "base:harbour-crane", at: off(f, sea, min(hw + 3.0, edgeO - 2.2)) + SIMD3(0, 0.25, 0), yaw: yaw + (sea < 0 ? .pi : 0), note: (.village, "crane")) }
        }
        if Int(s) % 36 == 0, let lamp = kind.lamp {
            place(&ch, w, zones) {
                let q = off(f, sea, RouteMap.halfWidth + 1.2)
                putModel(&$0, lamp, at: SIMD3(q.x, f.p.y, q.z), yaw: 0, note: (.village, "lamp"))
            }
        }
        if t > 0.86, t < 0.9, Int(s) % 2 == 0 {
            let l = off(f, sea, hw + 10)
            if let light = kind.light, w.shoreDistance(SIMD2(l.x, l.z), limit: 30) > 3 { putModel(&ch, light, at: SIMD3(l.x, groundY(w, l) - 0.3, l.z), yaw: 0, note: (.village, "lighthouse")) }
        }
    }

    /// The harbour's small marina: a gangway down from the quay to a floating pontoon running out into the basin, finger
    /// berths either side with yachts in most of them, piles to hold it and a light at the end.
    private static func marina(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), rng: inout SeededRNG) {
        guard let wl = w.waterLevel else { return }
        for side: Float in [1, -1] {
            guard let edge = waterEdge(w, f, side: side, wl: wl) else { continue }
            if marina(&ch, w, f, sea: side, from: edge, wl: wl, rng: &rng) { return }
        }
    }

    private static func marina(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), sea: Float,
                               from edge: Float, wl: Float, rng: inout SeededRNG) -> Bool {
        let length: Float = 52
        // Room for it: open water the whole way out and nothing else's road near.
        for o in stride(from: edge + 6, through: edge + length + 10, by: 8) {
            let q = off(f, sea, o)
            guard w.ground(q.x, q.z).h < wl - 1.2, w.index.nearest(SIMD2(q.x, q.z), within: 26) == nil else { return false }
        }
        if w.inSpan(SIMD2(off(f, sea, edge + length).x, off(f, sea, edge + length).z), within: 80) { return false }
        let start = off(f, sea, edge + 0.4)
        let pl = Plot(SIMD3(start.x, wl + 0.42, start.z), yaw: yawFacing(f.r * sea))
        let deck = hx(0xB9B4A8), float = hx(0x6E7078), pile = hx(0x3E4046)
        // Gangway from the quay's top down to the pontoon.
        let land = off(f, sea, edge - 5)
        ch.props.beam(SIMD3(land.x, max(groundY(w, land), wl + 0.5) + 0.15, land.z), pl.at(0, 0.2, 7), width: 1.3, hx(0x8E9098))
        // The spine.
        ch.props.box(pl.at(0, -0.5, 6 + (length - 6) / 2), SIMD3(2.6, 0.5, length - 6), yaw: pl.yaw, float, top: deck)
        var z: Float = 13
        var k = 0
        while z < length - 2 {
            for side: Float in [-1, 1] {
                // A finger berth and its pile; most have a yacht alongside, bow to the spine.
                ch.props.box(pl.at(side * 5.6, -0.45, z), SIMD3(8.6, 0.45, 1.1), yaw: pl.yaw, float, top: deck)
                ch.props.prism(pl.at(side * 10.1, -5, z), r0: 0.22, r1: 0.22, height: 7.4, sides: 6, pile)
                ch.props.prism(pl.at(side * 10.1, 2.4, z), r0: 0.26, r1: 0.05, height: 0.4, sides: 6, hx(0xE8E8E8))
                if Double.random(in: 0..<1, using: &rng) < 0.78 {
                    let b = pl.at(side * 6.4, -0.42, z + ((k + (side > 0 ? 1 : 0)) % 2 == 0 ? 2.5 : -2.5))
                    boat(&ch, "base:moored-yacht", at: b, yaw: pl.yaw + (side > 0 ? -.pi / 2 : .pi / 2), scale: Float.random(in: 0.9...1.1, using: &rng),
                         hulls: [0x1E4E8A, 0xC83A3A, 0x2A7A5A, 0x2A2A30], rng: &rng)
                }
            }
            z += 9.5
            k += 1
        }
        // The light at the end.
        let tipLamp = pl.at(0, 0, length - 0.8)
        ch.props.box(tipLamp, SIMD3(0.16, 3.2, 0.16), yaw: pl.yaw, pile)
        ch.glow.box(tipLamp + SIMD3(0, 3.2, 0), SIMD3(0.36, 0.3, 0.36), yaw: 0, hx(0x40FF90, 1.6))
        ch.lamps.append(tipLamp + SIMD3(0, 3.1, 0))
        return true
    }

    // MARK: Street life

    private static func roll(_ a: Int, _ b: Int, _ seed: UInt32) -> UInt32 { Noise.hash(Int32(truncatingIfNeeded: a), Int32(truncatingIfNeeded: b), seed) }

    /// One 2 m step of a village street's life: one thing at the kerb in each 46 m of street (a car, or a boat on its
    /// trailer where the kind has boats), placed by where it is (not by the street's dice); on a quay, a stall, café
    /// tables, a boat hauled out or a car on the paving between the kerb and the water.
    static func streetLife(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame,
                           village: TerrainWorld.Village, kind: VillageBook.Kind, t: Float) {
        guard RoadsideScenes.enabled, kind.streetLife else { return }
        let si = Int(s)
        guard si % 2 == 0, s > 12, s < road.line.length - 12 else { return }
        if kind.quay {
            quayLife(&ch, w, road, s, f, kind: kind)
            return
        }
        guard t >= 0.38, t < 0.84, kind.flowers || t < 0.7 else { return }
        let block = si / 46
        let h = roll(block, road.id, w.seed &+ 9001)
        guard si % 46 == 8 + Int(h % 14) * 2, (h >> 4) % 10 < 7 else { return }
        // Clear of the street's lamps (every 38 m), on a straight, with no other road in the way.
        let lamp = si % 38
        guard lamp > 5, lamp < 33, simd_dot(road.frame(s - 5).d, road.frame(s + 5).d) > 0.996 else { return }
        let side: Float = (h >> 8) % 2 == 0 ? -1 : 1
        let hw = RouteMap.halfWidth
        // Tight to the kerb: clear of a garden wall at hw + 2.4 (`RouteDressing.wall`).
        let p = off(f, side, hw + 1.12)
        guard clear(w, road, s, p, 3.2), abs(groundY(w, p) - f.p.y) < 0.6 else { return }
        // Race furniture wins (RaceZones): no car at the kerb in its band, this road's or, at a junction, a ridden
        // road's beside it (a crowd would stand in a car parked round the corner).
        let zones = RaceZones.of(w)
        guard !zones.blocks(road: road.id, s: s, side: side, offset: hw + 1.12, halfAlong: 2.9, halfAcross: 1.0),
              !zones.blocks(w, SIMD2(p.x, p.z), radius: 2.6) else { return }
        let yaw = yawFacing(f.d) + (side < 0 ? 0 : .pi)
        let at = SIMD3(p.x, f.p.y, p.z)
        // Nor in anything already at the kerb (a bollard, a planter, a lamp, a house's steps).
        let trailer = kind.boats && (h >> 12) % 5 < 2 && fileModel("base:boat-on-trailer") != nil
        let takes = trailer ? Footprint.box(.streetLife, "trailer", Plot(at, yaw: yaw).at(0, 0, -0.5), SIMD3(1.8, 1.6, 5.0), yaw: yaw)
            : .box(.streetLife, "car", at, SIMD3(1.85, 1.6, 5.0), yaw: yaw)
        guard !ch.standsInSolid(takes) else { return }
        // On the ground beside the road, which lies a little under it, pitched to its rise: every wheel down, or nothing.
        if trailer {
            guard let tilt = SlopeSeating.seat(w, "base:boat-on-trailer", at: SIMD2(p.x, p.z), yaw: yaw) else { return }
            var takes = takes
            (takes.y0, takes.y1) = (tilt.columns.3.y, tilt.columns.3.y + takes.y1 - takes.y0)
            ch.village.put("base:boat-on-trailer", tilt, tints: ["paint": hx([0xD94A3A, 0x2E6FB8, 0xE8E0C8, 0x3A8A5A][Int((h >> 16) % 4)])])
            ch.note(takes)
        } else {
            car(&ch, kind, .place(at, yaw: yaw), at, yaw: yaw, on: w, kerb: -SIMD3(f.r.x, 0, f.r.y) * side, h: h, paints: [0xC8402E, 0x2FA9B5, 0xE8E4DC, 0x3A3C42, 0x8CC8A8, 0xE0B040, 0xF0806A, 0x7A2E3A])
        }
    }

    /// A parked car (one of the kind's list; a car named twice in it comes up twice as often), in its street's levels of
    /// detail (`VillageDetail`), taking the ground its own model does. `kerb`: the way to the road, where it's parked along
    /// one: a wide one stands that much nearer it, its far side no further out than a narrow one's.
    private static func car(_ ch: inout Chunk, _ kind: VillageBook.Kind, _ t: simd_float4x4, _ at: SIMD3<Float>, yaw: Float, on w: WorldModel? = nil, kerb: SIMD3<Float> = .zero, h: UInt32, paints: [UInt32]) {
        guard !kind.cars.isEmpty else { return }
        let car = kind.cars[Int((h >> 24) % UInt32(kind.cars.count))], ref = car.contains(":") ? car : "base:" + car
        guard let size = ModelLibrary.model(ref, exactly: .near).map({ $0.bounds.hi - $0.bounds.lo }) else { return }
        let closer = kerb * max((size.x - 1.85) / 2, 0)
        var t = t
        t.columns.3 += SIMD4(closer, 0)
        // (`w`: on its ground, every wheel down, or no car.)
        if let w {
            guard let seat = SlopeSeating.seat(w, ref, at: SIMD2(t.columns.3.x, t.columns.3.z), yaw: yaw) else { return }
            t = seat
        }
        ch.village.put(ref, t, tints: ["paint": hx(paints[Int((h >> 16) % UInt32(paints.count))])], car: true)
        ch.note(.oblong(.streetLife, "car", SIMD3(at.x + closer.x, t.columns.3.y, at.z + closer.z), SIMD3(max(size.x, 1.85), 1.6, max(size.z, 4.3)), yaw: yaw))
    }

    /// One step of a quay: now and then something on the paving between the kerb and the water.
    private static func quayLife(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame, kind: VillageBook.Kind) {
        let si = Int(s)
        let block = si / 54
        let h = roll(block, road.id, w.seed &+ 9107)
        guard si % 54 == 6 + Int(h % 20) * 2, (h >> 5) % 10 < 7 else { return }
        // Clear of the quay's own crates, cranes and lamps.
        let crates = (si + 34) % 44, crane = (si + 150) % 300, lamp = si % 36
        guard crates > 7, crates < 37, crane > 12, crane < 288, lamp > 4, lamp < 32 else { return }
        let hw = RouteMap.halfWidth
        let sea = seaSide(w, f)
        // The water's edge on the sea side, as the quay itself finds it.
        var edge: Float = hw + 3
        var found = false
        while edge < 44 {
            let q = off(f, sea, edge)
            if w.shoreDistance(SIMD2(q.x, q.z), limit: 50) < 1.0 { found = true; break }
            edge += 1
        }
        guard found, edge - hw > 7.5, simd_dot(road.frame(s - 6).d, road.frame(s + 6).d) > 0.99 else { return }
        let o = min(hw + 3.6, edge - 3.6)
        let q = off(f, sea, o)
        guard clear(w, road, s, q, 4) else { return }
        // Race furniture wins (RaceZones): nothing of the quay's in its band.
        guard !RaceZones.of(w).blocks(road: road.id, s: s, side: sea, offset: o, halfAlong: 2.9, halfAcross: 1.3) else { return }
        quayThing(&ch, kind: kind, at: SIMD3(q.x, f.p.y + 0.35, q.z), yaw: yawFacing(f.d) + (sea < 0 ? .pi : 0), h: h)
    }

    /// What stands on a quay's paving at `p`, by `h`: a boat hauled out, a fish stall, café tables or a car.
    static func quayThing(_ ch: inout Chunk, kind: VillageBook.Kind, at p: SIMD3<Float>, yaw: Float, h: UInt32) {
        let l = Plot(p, yaw: yaw)
        switch (h >> 9) % 4 {
        case 0:
            putModel(&ch, "base:boat-on-trailer", at: p, yaw: yaw, tints: ["paint": hx([0xD94A3A, 0x2E6FB8, 0xE8E0C8, 0x3A8A5A][Int((h >> 16) % 4)])])
            ch.note(.box(.streetLife, "trailer", l.at(0, 0, -0.5), SIMD3(1.8, 1.6, 5.0), yaw: yaw))
        case 1:
            // A fish stall: a table under a striped awning, boxes of the catch on ice, the fishmonger.
            putModel(&ch, "base:fish-stall", at: p, yaw: yaw, tints: ["paint": hx([0xC8402E, 0x2E6FB8, 0x3A8A5A][Int((h >> 16) % 3)])])
            ch.note(.box(.streetLife, "stall", p, SIMD3(2.3, 2.6, 3.0), yaw: yaw))
            ModelAsset.place(h & 1 == 0 ? "man" : "woman", far: true, &ch.props, &ch.glow, l.at(0.95, 0, 0.2), yaw: yaw + .pi / 2, colours: ["shirt": hx(0xF2F2EE)])
        case 2:
            // Café tables under parasols.
            for z: Float in [-1.7, 1.7] {
                let t = l.at(Float(Int(h >> 3) % 7 - 3) * 0.1, 0, z)
                putModel(&ch, "base:quay-table", at: t, yaw: 0, tints: ["paint": hx([0xC8402E, 0xF2E8D0, 0x2E6FB8, 0xE0B040][Int((h >> 16) % 4)])])
                ch.note(.round(.streetLife, "table", t, radius: 1.15, height: 2.4))
            }
        default:
            car(&ch, kind, .place(p, yaw: yaw), p, yaw: yaw, h: h, paints: [0xC8402E, 0x2E5A9A, 0xE8E4DC, 0x3A3C42, 0x4E8A6A, 0xE0B040])
        }
    }

    /// What a village house gains: troughs of flowers at its front, and (where there's a garden beside it) washing
    /// on a line from its side wall. `base` is the middle of its footprint, `yaw` the road's.
    static func houseExtras(_ ch: inout Chunk, _ w: WorldModel, base: SIMD3<Float>, yaw: Float, side: Float, frontage: Float, depth: Float,
                            kind: VillageBook.Kind, core: Bool, inner: Bool, porch: Float = 0) {
        guard RoadsideScenes.enabled, frontage < 16 else { return }
        let h = roll(Int(base.x * 2), Int(base.z * 2), w.seed &+ 9203)
        // x away from the road, z along it; the road's own line of travel is the +z end on the left, −z on the right.
        let l = Plot(base, yaw: yaw + (side < 0 ? .pi : 0))
        func ground(_ x: Float, _ z: Float) -> SIMD3<Float> {
            let q = l.at(x, 0, z)
            return SIMD3(q.x, w.ground(q.x, q.z).h, q.z)
        }
        // Race furniture wins (RaceZones): no flower troughs in its band (the house stands where it was).
        let raced = w.index.nearest(SIMD2(base.x, base.z), within: 60).map { hit in
            RaceZones.of(w).blocks(road: hit.line, s: Double(hit.s), side: side, offset: hit.dist - depth / 2 - 0.6, halfAlong: frontage / 2, halfAcross: 0.3)
        } ?? false
        let flowers = kind.flowers && h % 10 < 6
        if porch < 0.5, flowers, !raced {
            let blooms: [UInt32] = [0xD8302A, 0xE86A9A, 0xF4D03A, 0xF2F2F2, 0xC84AC8]
            for (i, z) in [-frontage * 0.3, frontage * 0.3].enumerated() where (h >> (6 + UInt32(i))) % 4 != 0 {
                let g = ground(-depth / 2 - porch - 0.32, z)
                // Not in a bench, a bollard or the house next door.
                let trough = Footprint.box(.streetLife, "planter", g - SIMD3(0, 0.1, 0), SIMD3(0.34, 0.7, 1.1), yaw: l.yaw)
                guard !ch.standsInSolid(trough) else { continue }
                var tints: [String: SIMD3<Float>] = ["paint": hx(kind.lane == "fence" && kind.washing == false ? 0x6A4428 : 0xB5653A)]
                for j in 0..<3 { tints["paint-bloom-\(j + 1)"] = hx(blooms[Int((h >> (10 + UInt32(j * 3))) % 5)]) }
                putModel(&ch, "base:flower-trough", at: g, yaw: l.yaw, tints: tints)
                ch.note(trough)
            }
        }
        // In the heart, what the house next to the shops sets out before its front: a bench, a bicycle, a café's table.
        if core, porch < 0.5, !flowers || h % 2 == 0, !kind.fronts.isEmpty, !raced {
            let ref = kind.fronts[Int((h >> 16) % UInt32(kind.fronts.count))]
            if let m = ModelLibrary.model(ref) {
                // In one of the colours of the shops about it.
                let boards = TownPlan.boards(w, SIMD2(base.x, base.z)), paint = boards.isEmpty ? [:] : ["paint": hx(boards[Int((h >> 24) % UInt32(boards.count))].fill)]
                // To one side of the door (between the troughs, where there are any), its back to the wall.
                let deep = (m.bounds.hi.x - m.bounds.lo.x) / 2, z = flowers ? 0 : ((h >> 12) % 2 == 0 ? 1 : -1) * frontage * 0.24
                let g = ground(-depth / 2 - porch - deep - 0.2, z), t = simd_float4x4.place(g, yaw: l.yaw + .pi), print = footprint(m, t, .streetLife, "front")
                if abs(g.y - ground(-depth / 2, z).y) < 0.5, !ch.standsInSolid(print), !print.corners.contains(where: { w.index.nearest($0, within: RouteMap.halfWidth + 1.6) != nil }) {
                    ch.village.put(ref, t, tints: paint, farOnly: !GraphicsProfile(RoadsideScenes.level).full)
                    ch.note(print)
                }
            }
        }
        guard kind.flowers, kind.washing, !core, inner, (h >> 20) % 10 < 4 else { return }
        // The washing line runs from the side wall back the way the street came, where the garden is.
        let back: Float = side > 0 ? 1 : -1
        let a = ground(depth * 0.1, back * (frontage / 2 + 0.05)), b = ground(depth * 0.1, back * (frontage / 2 + 3.6))
        guard abs(a.y - b.y) < 1.2, w.index.nearest(SIMD2(b.x, b.z), within: RouteMap.halfWidth + 2) == nil,
              !ch.standsInSolid(.round(.streetLife, "post", b - SIMD3(0, 0.2, 0), radius: 0.12, height: 2.4)),
              !ch.standsInSolid(.run(.streetLife, "line", from: SIMD2(a.x, a.z), to: SIMD2(b.x, b.z), thick: 0.1, y0: a.y + 1.4, y1: a.y + 2.2)) else { return }
        let cloths: [UInt32] = [0xF4F2EC, 0xC8402E, 0x2E6FB8, 0xF4D03A, 0xF4F2EC, 0x6AA8D8]
        var tints: [String: SIMD3<Float>] = [:]
        for i in 0..<4 { tints["paint-cloth-\(i + 1)"] = hx(cloths[Int((h >> (4 + UInt32(i) * 3)) % 6)]) }
        // The line's own frame: from the wall (its origin) back along the garden (its −z), the post standing on its ground.
        let lineYaw = yawFacing(SIMD2(b.x - a.x, b.z - a.z) / max(simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z)), 1e-3))
        putModel(&ch, "base:washing-line", at: SIMD3(a.x, max(a.y, b.y), a.z), yaw: lineYaw, tints: tints, ground: { w.ground($0, $1).h })
        ch.note(.round(.streetLife, "post", b - SIMD3(0, 0.2, 0), radius: 0.08, height: 2.4))
    }
}

/// The scenes a map's villages lay out as their squares (`scenes/<name>.json`, `PropScene`), and the signs over them
/// (villages.json's `signs`), read once per map.
enum VillageScenes {
    private static let cache = LockedBox<[String: PropScene]>([:])

    /// The library a map's own models go by.
    static func library(_ design: RouteDesign) -> String { MapPlacements.library(design) ?? "base" }

    static func scene(_ design: RouteDesign, _ name: String) -> PropScene? {
        let key = (design.dataFile ?? design.id) + "/" + name
        if let hit = cache.withLock({ $0[key] }) { return hit }
        guard MapWad.isName(name), let url = HouseStyles.file(design, "scenes/" + name, "json"), let data = try? Data(contentsOf: url),
              let scene = try? PropScene.read(data) else { return nil }
        cache.withLock { $0[key] = scene }
        return scene
    }

    static func signs(_ design: RouteDesign, _ scene: String) -> [VillageBook.Sign] { HouseStyles.book(design)?.signs[scene] ?? [] }
}

extension RouteDressing {
    /// Whether a village is a working quay (its kind's `quay`): the city's own blocks stand round it.
    static func isQuay(_ w: WorldModel, _ village: TerrainWorld.Village) -> Bool {
        HouseStyles.styles(w).kinds[village.place.rawValue]?.quay ?? false
    }

    /// Whether a spot by `road` at `s`, on `side`, is in the hay meadow (`hayBales`: every 900 m, 30 m either way).
    static func inHay(_ road: Road, _ side: Float, _ s: Double) -> Bool {
        let hay = (s - 120).truncatingRemainder(dividingBy: 900), toHay = min(abs(hay), abs(900 - hay))
        return RaceZones.enabled && toHay < 37 && ((Int((s + 450) / 900) + road.id) % 2 == 0 ? side > 0 : side < 0)
    }

    /// A house of the roadside's own (a cottage on a country lane, one of two; a chalet in the mountains), built in the way
    /// of `style` (or its place's) somewhere by the road near `s` that suits it: `out` metres beyond the kerb on `side`, or
    /// nearer or further, a little along, or across the road, wherever its seat (`HouseSeating`) is flattest. Its front to
    /// the road, or side on where only that fits the slope. `half`: the room it takes round it; `poles`: whether the
    /// telegraph poles run on the left here; `keep`: ground of the caller's it stays out of. Built only where there's room,
    /// in the chunk's own stretch (`from`…`to`). Says whether it was.
    @discardableResult
    static func roadsideHouse(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ house: String, side first: Float, out: Float,
                              reach: ClosedRange<Float>, half: Float, style: String? = nil, from a: Double, to b: Double, zones: RaceZones,
                              poles: Bool = false, keep: (_ side: Float, _ s: Double) -> Bool = { _, _ in false }, rng: inout SeededRNG) -> Bool {
        let hw = RouteMap.halfWidth
        let name = house == "cottage" && rng.next() % 2 == 1 ? "cottage-b" : house
        let book = HouseStyles.styles(w), ground = HouseSeating.Ground(w)
        let look = HouseStyles.look(w, style: style, at: off(road.frame(s), first, hw + out))
        guard let (ref, _) = HouseStyles.model(name, look, families: HouseStyles.families(book)), let facts = HouseSeating.facts(ref, book: book) else { return false }
        // Its porch and steps in the room it takes.
        let half = max(half, facts.span)
        var tries: [(p: SIMD2<Float>, yaw: Float, away: Float)] = []
        var spots: [(p: SIMD2<Float>, yaw: Float, seat: HouseSeating.Seat, cost: Float)] = []
        let outs = [out] + stride(from: reach.lowerBound, through: reach.upperBound, by: 4).filter { abs($0 - out) > 2 }
        for ds in [0.0, 12, -12, 24, -24] {
            let q = s + ds
            guard q - Double(half) > a, q + Double(half) < b else { continue }
            let f = road.frame(q)
            for side in [first, -first] where !keep(side, q) {
                for o in outs {
                    let p = off(f, side, hw + o), p2 = SIMD2(p.x, p.z)
                    guard clear(w, road, q, p, half - 0.6), farFromKerbs(w, p, half: half), w.village(at: p2) == nil else { continue }
                    if RaceZones.enabled, RoadsideScenes.blocks(w, p2, margin: half + 0.4) || (poles && side < 0 && onPole(zones, road, period: 50, near: q, reach: 10, p2, half)) { continue }
                    if !w.lakes.isEmpty, w.lakes.signedDistance(p2, band: half + 6) < half + 1 { continue }
                    if w.shoreDistance(p2, limit: half + 6) < half + 1 { continue }
                    // The flattest, near where the dice put it, facing the road; not up on a crag or down a bank.
                    let away = abs(groundY(w, p) - f.p.y) * 0.25 + abs(Float(ds)) * 0.03 + abs(o - out) * 0.04 + (side == first ? 0 : 0.3)
                    for turn: Float in [0, .pi / 2, -.pi / 2] {
                        tries.append((p2, facing(f.d, side: side, facts) + turn, away + (turn == 0 ? 0 : 1)))
                    }
                }
            }
        }
        // Only the best six are tried, and how it sits on the ground (slow to measure) only adds to a spot's cost: measured
        // nearest first, until none of the rest can come before those.
        for t in tries.sorted(by: { $0.away < $1.away }) {
            if spots.count >= 6, t.away >= spots[5].cost { break }
            guard let seat = HouseSeating.seat(facts, at: t.p, yaw: t.yaw, on: ground) else { continue }
            if let wl = w.waterLevel, seat.low < wl + 0.8 { continue }
            let cost = t.away + (seat.high - seat.low) + seat.drop * 0.5
            spots.insert((t.p, t.yaw, seat, cost), at: spots.firstIndex { $0.cost > cost } ?? spots.count)
        }
        for at in spots.prefix(6) {
            let cs = cos(at.yaw), sn = sin(at.yaw)
            func foot(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>, _ kind: String, _ top: Float) -> Footprint {
                let mid = (lo + hi) / 2
                return .oblong(.town, kind, SIMD3(at.p.x + mid.x * cs + mid.y * sn, at.seat.low - 0.25, at.p.y + mid.y * cs - mid.x * sn),
                               SIMD3(hi.x - lo.x, at.seat.floor - at.seat.low + top, hi.y - lo.y), yaw: at.yaw)
            }
            let built = place(&ch, w, zones) {
                $0.putHouse(ref, facts, at.seat, at: at.p, yaw: at.yaw, look: look, w)
                $0.note(foot(facts.lot.lo, facts.lot.hi, "house", 6))
            }
            if built { return true }
        }
        return false
    }
}
