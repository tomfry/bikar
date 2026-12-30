import Foundation
import simd
import BikarCore
import BikarModelKit

/// What a made-up town's street has besides its blocks, on a map whose building kit dresses its town (`TownBlock.kit`):
/// street trees, benches, planters and parked cars along the pavements, and, round a working harbour whose water lies
/// well back from the road, things on the paving behind the pavement and a quay at the water's edge. All of it is laid
/// once the stretch's own roadside stands, and placed by where it is, never by the roadside's dice: nothing already
/// there moves.
extension RouteDressing {
    static func townStreet(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ a: Double, _ b: Double, kit: CityLook,
                           ground: Landmarks.CityBuild.DrawnGround, junctions: RoadJunctions.Marks, zones: RaceZones) {
        guard RoadsideScenes.enabled else { return }
        TownShops.dress(&ch, w, road, a, b, kit: kit, ground: ground, zones: zones)
        for i in stride(from: Int((a / 10).rounded(.up)) * 10, to: Int(b.rounded(.up)), by: 10) where Double(i) < b {
            kerbside(&ch, w, road, i, kit: kit, junctions: junctions, zones: zones)
        }
        for i in stride(from: Int((a / 2).rounded(.up)) * 2, to: Int(b.rounded(.up)), by: 2) where Double(i) < b {
            // (Off the ends of its chunk: the next one's first block knows nothing of it.)
            if Double(i) > a + 5, Double(i) < b - 5 { apron(&ch, w, road, i, ground: ground, zones: zones) }
        }
        WaterQuay.build(&ch, w, road, a, b, kit: kit, ground: ground, zones: zones)
        TownYards.dress(&ch, w, road, a, b, ground: ground, zones: zones)
    }

    /// A number for the place `i` metres along a road, the same on every phone.
    static func townHash(_ road: Road, _ i: Int, _ k: UInt32) -> UInt32 {
        Noise.hash(Int32(truncatingIfNeeded: i), Int32(truncatingIfNeeded: road.id), 5171 &+ k)
    }

    /// The town's street at `s`: its frame, and the working harbour it's in, if it is in one. Nil off its streets: on a
    /// span, in another village, by another road, or in other country.
    static func inTown(_ w: WorldModel, _ road: Road, _ s: Double) -> (f: RoadFrame, quay: TerrainWorld.Village?)? {
        guard s > 15, s < road.line.length - 15, w.dominant(w.biomeWeights(line: road.id, s: s)) == .city else { return nil }
        let f = road.frame(s)
        let village = w.village(at: SIMD2(f.p.x, f.p.z))?.village
        if let village, !isQuay(w, village) { return nil }
        guard tube(w, road, s) == nil, span(w, road, s) == nil, clear(w, road, s, f.p, 8) else { return nil }
        return (f, village)
    }

    /// The car parked at a place whose hash is `h`: one of the kit's `traffic`, `car` and any `car-<word>` beside it.
    static func parkedCar(_ kit: CityKit, _ h: UInt32) -> String? {
        let cars = kit.traffic.filter { $0.key == "car" || $0.key.hasPrefix("car-") }.sorted { $0.key < $1.key }
        return cars.isEmpty ? nil : cars[Int((h >> 16) % UInt32(cars.count))].value
    }

    /// What stands along the pavements `i` metres along the road, every 10 m between the lamps: a tree, or here and there
    /// a bench or a planter in its place, and a car or two parked at the kerb.
    private static func kerbside(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ i: Int, kit: CityLook, junctions: RoadJunctions.Marks, zones: RaceZones) {
        let hw = RouteMap.halfWidth, s = Double(i)
        // The lamps stand on the left at 0 and the right at 30 (of 60), the made-up crossings every 280 m.
        let m = i % 60, side: Float = m == 20 || m == 40 || m == 30 ? -1 : 1, parks = m == 0 || m == 30
        guard min(i % 280, 280 - i % 280) >= 8, junctions.kerbside(side, s - 8, s + 8), let (f, quay) = inTown(w, road, s) else { return }
        // A quay's own paving, where the water is by the road, has its own things on it.
        if quay != nil, side == seaSide(w, f) {
            let q = off(f, side, hw + 3)
            if w.shoreDistance(SIMD2(q.x, q.z), limit: 60) < 50 { return }
        }
        let h = townHash(road, i, 1), yaw = yawFacing(f.d)
        if parks {
            if Float(h & 0xFF) / 256 >= kit.n("town.cars") { return scooters(&ch, w, road, s, f, side, kit: kit, h: h, zones: zones) }
            guard let name = parkedCar(kit.kit, h), let library = kit.library,
                  let size = ModelLibrary.model(LandmarkModels.ref(name, library: library), exactly: .near).map({ $0.bounds.hi - $0.bounds.lo }) else { return }
            let at = off(f, side, hw + 1.12) + SIMD3(0, pavementHeight, 0)
            guard clear(w, road, s, at, 2.6), !zones.blocks(road: road.id, s: s, side: side, offset: hw + 1.12, halfAlong: 2.6, halfAcross: 1) else { return }
            let paints = kit.palette("traffic.car"), way = yaw + (side > 0 ? 0 : .pi)
            let paint = paints.isEmpty ? nil : paints[Int((h >> 8) % UInt32(paints.count))].first
            // Pitched to the street's rise, its wheels on it.
            let tilt = onSlope(road, s, at, along: side > 0)
            place(&ch, w, zones) {
                $0.village.put(LandmarkModels.ref(name, library: library), tilt, tints: paint.map { ["paint": kit.colour($0)] } ?? [:], car: true)
                $0.note(.oblong(.streetLife, "car", at, SIMD3(max(size.x, 1.85), 1.6, max(size.z, 4.3)), yaw: way))
            }
            return
        }
        let at = off(f, side, hw + 2.8) + SIMD3(0, pavementHeight, 0)
        guard clear(w, road, s, at, 2), !zones.blocks(road: road.id, s: s, side: side, offset: hw + 2.8, halfAlong: 1, halfAcross: 0.6) else { return }
        if (h >> 4) % 4 == 0 {
            let part = (h >> 6) & 1 == 0 ? "town.bench" : "town.planter"
            guard let ref = kit.parts[part], let library = kit.library else { return }
            place(&ch, w, zones) {
                putModel(&$0, LandmarkModels.ref(ref, library: library), at: at, yaw: yaw + (side > 0 ? .pi : 0), note: (.street, part == "town.bench" ? "bench" : "planter"))
            }
            return
        }
        guard !kit.trees.isEmpty else { return }
        let tree = kit.trees[Int((h >> 8) % UInt32(kit.trees.count))]
        let u = Float((h >> 16) & 0xFF) / 255, scale = kit.n("town.tree", 0.9) * (0.92 + 0.16 * u)
        // Its crown clear of the fronts behind it, and of anything else that tall.
        guard !ch.standsInSolid(.round(.street, "tree", at + SIMD3(0, 2.4, 0), radius: 2.1 * scale, height: 3.4)) else { return }
        place(&ch, w, zones) {
            putModel(&$0, LandmarkModels.ref(tree.model, library: "base"), at: at - SIMD3(0, 0.1, 0), yaw: u * 6.28, scale: scale, phase: u * 7.3)
            $0.note(.round(.street, "tree", at, radius: 0.25, height: 4))
        }
    }

    /// Scooters on their stands at the kerb, side by side, their backs to the road, at a share `town.scooters` of the places
    /// without a car: one to three of the kit's `town.scooter`.
    private static func scooters(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame, _ side: Float, kit: CityLook, h: UInt32, zones: RaceZones) {
        guard Float((h >> 8) & 0xFF) / 256 < kit.n("town.scooters"), let ref = kit.parts["town.scooter"], let library = kit.library else { return }
        let paints = kit.palette("traffic.car"), n = 1 + Int((h >> 16) % 3), o = RouteMap.halfWidth + 1.25
        for k in 0..<n {
            let at = off(f, side, o, along: Float(k) * 1.05) + SIMD3(0, pavementHeight, 0)
            guard clear(w, road, s, at, 1.2), !zones.blocks(road: road.id, s: s + Double(k), side: side, offset: o, halfAlong: 0.4, halfAcross: 1) else { return }
            let paint = paints.isEmpty ? nil : paints[(Int(h >> 20) + k * 3) % paints.count].first
            // Its front, to the north as modelled, to the shops, a little askew.
            let yaw = atan2(-f.r.x * side, -f.r.y * side) + (Float((h >> (k * 3)) & 7) - 3.5) * 0.05
            place(&ch, w, zones) {
                putModel(&$0, LandmarkModels.ref(ref, library: library), at: at, yaw: yaw, tints: paint.map { ["paint": kit.colour($0)] } ?? [:], note: (.streetLife, "scooter"))
            }
        }
    }

    /// The paving behind the pavement on the sea side of a working harbour whose water is well back from the road: a
    /// stall, café tables, a boat hauled out or a car in most stretches of 54 m, and crates every 44 m, as on a quay
    /// that's by the road (`Villages.quayStep`, `quayLife`).
    private static func apron(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ i: Int, ground: Landmarks.CityBuild.DrawnGround, zones: RaceZones) {
        let h = townHash(road, i / 54, 2)
        let thing = i % 54 == 6 + Int(h % 20) * 2 && (h >> 5) % 10 < 7, crates = i % 44 == 10
        guard thing || crates else { return }
        let s = Double(i), hw = RouteMap.halfWidth
        guard let (f, village) = inTown(w, road, s), let quay = village, let kind = HouseStyles.styles(w).kinds[quay.place.rawValue], kind.streetLife,
              simd_dot(road.frame(s - 6).d, road.frame(s + 6).d) > 0.99 else { return }
        let sea = shoreSide(w, SIMD2(f.p.x, f.p.z), f.r) ?? seaSide(w, f)
        let far = off(f, sea, 44)
        guard w.shoreDistance(SIMD2(far.x, far.z), limit: 20) > 6 else { return }
        let yaw = yawFacing(f.d) + (sea < 0 ? .pi : 0)
        /// Its spot `o` metres out, at the height of the ground there, where that's level enough to stand things on.
        func spot(_ o: Float) -> SIMD3<Float>? {
            let q = off(f, sea, o)
            guard clear(w, road, s, q, 4) else { return nil }
            let corners: [SIMD2<Float>] = [SIMD2(-1.2, -2.6), SIMD2(-1.2, 2.6), SIMD2(1.2, -2.6), SIMD2(1.2, 2.6)]
            let ys = corners.map { c -> Float in
                let p = off(f, sea, o + c.x, along: c.y)
                return ground.at(SIMD2(p.x, p.z))
            }
            guard let lo = ys.min(), let hi = ys.max(), hi - lo < 0.4 else { return nil }
            return SIMD3(q.x, (lo + hi) / 2, q.z)
        }
        if thing, let p = spot(hw + 6.5 + Float((h >> 12) % 6) * 0.5) {
            place(&ch, w, zones) { quayThing(&$0, kind: kind, at: p, yaw: yaw, h: h) }
        }
        if crates, let p = spot(hw + 8 + Float(townHash(road, i, 3) % 13) * 0.5) {
            place(&ch, w, zones) { putModel(&$0, "base:quay-crates", at: p, yaw: yaw, note: (.village, "crates")) }
        }
    }
}

/// A working harbour's quay where the water is well back from the road (44 to 130 m, further than `Villages.quayStep`
/// looks): a wall along the water's edge down into the sea, a paved strip behind it that ends on the ground, a capstone,
/// and bollards, moored boats and a crane now and then, all in their far versions. Its colours are the map's building
/// kit's (`quay.wall`, `quay.cap`, `quay.paving`).
enum WaterQuay {
    /// Metres of road between its cross-sections, how deep its paved strip is, and how far its face stands out past the
    /// water's edge (over the foot of the bank).
    static let step = 4.0
    static let strip: Float = 9
    static let proud: Float = 1.5

    /// The quay across from one place on the road: how far out the water's edge is, on which side, and its top's height.
    struct Section {
        var f: RouteDressing.RoadFrame
        var side: Float
        var edge: Float
        var top: Float

        func at(_ o: Float, _ y: Float, along: Float = 0) -> SIMD3<Float> {
            let p = RouteDressing.off(f, side, o, along: along)
            return SIMD3(p.x, y, p.z)
        }
    }

    /// How far out the water's edge is across from `f`, from 44 to 130 m, or nil: each step out is as long as the shore
    /// is far, so it takes a handful.
    static func edge(from o0: Float = 44, to o1: Float = 130, _ shore: (Float) -> Float) -> Float? {
        var o = o0, d = shore(o)
        guard d >= 1 else { return nil }
        for _ in 0..<40 {
            o += max(d - 0.6, 0.4)
            guard o <= o1 else { return nil }
            d = shore(o)
            if d < 1 { return o }
        }
        return nil
    }

    /// Whether the wall runs on from one section to the next: not where the shore turns away.
    static func joins(_ p: Section, _ q: Section) -> Bool { p.side == q.side && abs(p.edge - q.edge) <= 3 && abs(p.top - q.top) <= 2 }

    static func build(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ road: RouteDressing.Road, _ a: Double, _ b: Double, kit: CityLook,
                      ground: Landmarks.CityBuild.DrawnGround, zones: RaceZones) {
        guard let sea = w.waterLevel, w.villages.contains(where: { RouteDressing.isQuay(w, $0) }) else { return }
        // Every chunk works out the same sections, those just past its ends too, so its wall meets the next one's.
        var sides: [Int: Float] = [:], raw: [Int: Section?] = [:]
        func section(_ k: Int) -> Section? {
            if let hit = raw[k] { return hit }
            let made = make(k)
            raw[k] = .some(made)
            return made
        }
        func make(_ k: Int) -> Section? {
            let s = Double(k) * step
            guard s >= 0, s <= road.line.length else { return nil }
            let f = road.frame(s), p = SIMD2(f.p.x, f.p.z)
            guard let village = w.village(at: p)?.village, RouteDressing.isQuay(w, village) else { return nil }
            let block = Int((s / 40).rounded(.down))
            if sides[block] == nil {
                let g = road.frame(Double(block) * 40)
                sides[block] = RouteDressing.shoreSide(w, SIMD2(g.p.x, g.p.z), g.r) ?? RouteDressing.seaSide(w, g)
            }
            let side = sides[block]!
            guard let edge = Self.edge({ w.shoreDistance(p + f.r * side * $0, limit: 130) }) else { return nil }
            // This road's own water, not another's (a road along the shore has the quay).
            let q = p + f.r * side * edge
            guard let road1 = w.index.nearest(q, within: edge + 1), road1.line == road.id, abs(Double(road1.s) - s) < 60, !w.inSpan(q, within: 30) else { return nil }
            var top = sea + 1.2
            for o in stride(from: edge - strip, through: edge + proud, by: 1.5) { top = max(top, ground.at(p + f.r * side * o)) }
            return Section(f: f, side: side, edge: edge, top: top + 0.08)
        }
        // Its top no lower than its neighbours', so the ground between two sections stays under it.
        func level(_ k: Int) -> Section? {
            guard var c = section(k) else { return nil }
            for j in [k - 1, k + 1] { if let n = section(j), n.side == c.side, abs(n.edge - c.edge) <= 3 { c.top = max(c.top, n.top) } }
            return c
        }
        let wall = kit.c("quay.wall"), cap = kit.c("quay.cap"), paving = kit.c("quay.paving")
        let stone = kit.build("quay.wall"), flags = kit.build("quay.paving")
        func face(_ p: SIMD3<Float>, _ q: SIMD3<Float>, _ r: SIMD3<Float>, _ t: SIMD3<Float>, _ c: SIMD3<Float>, _ uv: SIMD2<Float>) {
            let i = [p, q, r, t].map { ch.props.vertex($0, c, uv: uv) }
            ch.props.quad(i[0], i[1], i[2], i[3])
        }
        /// A length of an upright face from `p` to `q`, `down` to each one's foot: towards the water, or the land.
        func upright(_ p: SIMD3<Float>, _ q: SIMD3<Float>, _ y0: Float, _ y1: Float, _ c: SIMD3<Float>, _ uv: SIMD2<Float>, out: Bool) {
            let lo = (SIMD3(p.x, y0, p.z), SIMD3(q.x, y1, q.z))
            if out { face(p, q, lo.0, lo.1, c, uv) } else { face(q, p, lo.1, lo.0, c, uv) }
        }
        /// One of its ends, seen from both sides.
        func end(_ c: Section) {
            let p = c.at(c.edge - strip, c.top), q = c.at(c.edge + proud, c.top)
            upright(p, q, sea - 3, sea - 3, wall, stone, out: true)
            upright(p, q, sea - 3, sea - 3, wall, stone, out: false)
        }
        func put(_ ref: String, _ at: SIMD3<Float>, yaw: Float, tints: [String: SIMD3<Float>] = [:], _ kind: String) {
            guard let m = ModelLibrary.model(ref, exactly: .far) ?? ModelLibrary.model(ref) else { return }
            RouteDressing.place(&ch, w, zones) {
                let t = simd_float4x4.place(at, yaw: yaw)
                $0.village.put(ref, t, tints: tints, farOnly: true)
                $0.note(RouteDressing.footprint(m, t, .village, kind))
            }
        }
        let hulls = kit.palette("quay.hulls").compactMap(\.first)
        for k in Int((a / step).rounded(.up))..<Int((b / step).rounded(.up)) {
            guard let c = level(k) else { continue }
            let before = level(k - 1).map { joins($0, c) } ?? false
            let next = level(k + 1), on = next.map { joins(c, $0) } ?? false
            if before != on { end(c) }
            guard on, let n = next else { continue }
            let out = c.side > 0
            let i0 = c.at(c.edge - strip, c.top), i1 = n.at(n.edge - strip, n.top)
            let l0 = c.at(c.edge + proud - 0.5, c.top), l1 = n.at(n.edge + proud - 0.5, n.top)
            let e0 = c.at(c.edge + proud, c.top + 0.3), e1 = n.at(n.edge + proud, n.top + 0.3)
            let up = SIMD3<Float>(0, 0.3, 0)
            if out { face(i0, l0, i1, l1, paving, flags); face(l0 + up, e0, l1 + up, e1, cap, stone) }
            else { face(l0, i0, l1, i1, paving, flags); face(e0, l0 + up, e1, l1 + up, cap, stone) }
            upright(e0, e1, sea - 3, sea - 3, wall, stone, out: out)
            upright(l0 + up, l1 + up, c.top, n.top, cap, stone, out: !out)
            // Its inner edge down to the ground it ends on.
            upright(i0, i1, min(ground.at(SIMD2(i0.x, i0.z)), c.top) - 0.3, min(ground.at(SIMD2(i1.x, i1.z)), n.top) - 0.3, paving, stone, out: !out)

            let h = Noise.hash(Int32(truncatingIfNeeded: k), Int32(truncatingIfNeeded: road.id), 5179), yaw = yawFacing(c.f.d)
            if k % 3 == 1 { put("base:quay-bollard", c.at(c.edge + proud - 1.1, c.top), yaw: 0, "bollard") }
            // The marinas (`Villages.quayStep`) are every 840 m from 210.
            let marina = abs(Int(Double(k) * step) % 840 - 210) < 28
            if k % 15 == 0, !marina, !hulls.isEmpty {
                let p = c.at(c.edge + proud + 3.4, sea, along: Float(h % 7) - 3)
                if w.ground(p.x, p.z).h < sea - 1.5 {
                    put("base:fishing-boat", p, yaw: yaw + (Float((h >> 8) % 21) - 10) * 0.01, tints: ["paint": kit.colour(hulls[Int((h >> 16) % UInt32(hulls.count))])], "boat")
                }
            }
            if k % 75 == 38 { put("base:harbour-crane", c.at(c.edge - 3, c.top), yaw: yaw + (out ? 0 : .pi), "crane") }
        }
    }
}
