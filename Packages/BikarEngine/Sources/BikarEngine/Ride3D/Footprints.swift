import Foundation
import simd
import BikarCore
import BikarModelKit

/// A thing's place on the ground, for the clash check (BikarTests/ClashTests): an oriented rectangle or a circle, the
/// heights it stands between, what it is and which system put it there. Recorded only when a test builds a chunk
/// with `record` (or asks a builder for its footprints), so the ride itself never pays for it: every `note` is one
/// nil check when nobody is recording.
struct Footprint: Sendable {
    /// Who placed it. Two things from the same system are that system's own business; two from different systems
    /// must not overlap (unless `ClashTests` allows the pair).
    enum System: String, Sendable, CaseIterable {
        /// `RouteDressing.events`: arches, gates, gantries, banners on posts, barriers, boards, the race's crowds.
        case race
        /// The few locals out in the villages and the city (also `events`).
        case locals
        /// The roadside's fixed furniture: lamps, kerb posts, poles, walls, fences.
        case street
        /// `RouteDressing.cityStreet`: a city's cabs, buses, phone boxes, its avenue's flags and plane trees.
        case kerbside
        /// The countryside's set pieces along the roadside walk: palms, cacti, huts, cabins, logs, rovers, light-cycles.
        case country
        /// Generic city blocks, cottages, chalets, churches.
        case town
        /// `Villages`: the villages' houses, squares and furniture.
        case village
        /// `Villages.streetLife`: kerbside cars, boat trailers, the quay's stalls and café tables.
        case streetLife
        /// `RoadsideScenes`: a composed scene, by its planned ground.
        case scene
        /// A city's mapped street furniture (`StreetDetail`).
        case detail
        /// A city's mapped trees (`CityBuild.trees`).
        case trees
        /// Hand-built landmarks (`Landmarks.Site.placed`, `SetPieces`).
        case landmark
        /// The terrain's own scatter: trees, bushes, rocks and reeds (`TileBuilder`).
        case terrain
        /// What the roads build by rule, for `KeepOut`: avalanche galleries, warp tunnels, the island's bridges, overpasses.
        case structure
        /// A map's own placements (props.json), for `KeepOut`.
        case placed
    }

    var system: System
    var kind: String
    var centre: SIMD2<Float>
    /// Half extents along the rectangle's own x and z (`MeshData.box`'s frame turned by `yaw`); a circle's radius is `half.x`.
    var half: SIMD2<Float>
    var yaw: Float = 0
    var circle = false
    /// The heights it stands between (world y).
    var y0: Float
    var y1: Float

    static let vehicles: Set<String> = ["cab", "bus", "car", "trailer", "lightCycle", "rover", "buggy"]
    var isVehicle: Bool { Self.vehicles.contains(kind) }

    /// A box standing on `base` with `size` (across, up, along), turned by `yaw` as `MeshData.box` turns one.
    static func box(_ system: System, _ kind: String, _ base: SIMD3<Float>, _ size: SIMD3<Float>, yaw: Float) -> Footprint {
        Footprint(system: system, kind: kind, centre: SIMD2(base.x, base.z), half: SIMD2(size.x / 2, size.z / 2), yaw: yaw,
                  y0: base.y, y1: base.y + size.y)
    }

    /// `box` by another name, for code that only keeps ground clear and builds nothing (`KeepOut`): the look guard
    /// (BikarTests/EngineHasNoLookTests) counts a `.box(` as a shape built in code, and a footprint draws nothing.
    static func oblong(_ system: System, _ kind: String, _ base: SIMD3<Float>, _ size: SIMD3<Float>, yaw: Float) -> Footprint {
        box(system, kind, base, size, yaw: yaw)
    }

    /// A post, a trunk or a person: a circle on the ground `height` tall.
    static func round(_ system: System, _ kind: String, _ base: SIMD3<Float>, radius: Float, height: Float) -> Footprint {
        Footprint(system: system, kind: kind, centre: SIMD2(base.x, base.z), half: SIMD2(radius, radius), circle: true,
                  y0: base.y, y1: base.y + height)
    }

    /// A box from `a` to `b` on the ground (a wall, a fence, a run of barrier), `thick` across, standing `y0`…`y1`.
    static func run(_ system: System, _ kind: String, from a: SIMD2<Float>, to b: SIMD2<Float>, thick: Float, y0: Float, y1: Float) -> Footprint {
        let d = b - a
        let l = simd_length(d)
        let dir = l > 1e-5 ? d / l : SIMD2<Float>(0, 1)
        // The box's own z runs along (sin yaw, cos yaw).
        return Footprint(system: system, kind: kind, centre: (a + b) / 2, half: SIMD2(thick / 2, l / 2), yaw: atan2(dir.x, dir.y), y0: y0, y1: y1)
    }

    // MARK: Overlap

    private var axes: (SIMD2<Float>, SIMD2<Float>) {
        let c = cos(yaw), s = sin(yaw)
        return (SIMD2(c, -s), SIMD2(s, c))
    }

    /// The corners of a rectangle.
    var corners: [SIMD2<Float>] {
        let (u, v) = axes
        return [centre - u * half.x - v * half.y, centre + u * half.x - v * half.y, centre + u * half.x + v * half.y, centre - u * half.x + v * half.y]
    }

    /// How far it reaches from its centre, at most.
    var radius: Float { circle ? half.x : simd_length(half) }

    /// Whether the two stand in each other: on the ground, shrunk by `slack` all round (so things that only touch
    /// don't count), and at heights that meet.
    func overlaps(_ o: Footprint, slack: Float = 0.03) -> Bool {
        guard y0 < o.y1 - slack, o.y0 < y1 - slack else { return false }
        guard simd_distance(centre, o.centre) < radius + o.radius - 2 * slack else { return false }
        switch (circle, o.circle) {
        case (true, true):
            return simd_distance(centre, o.centre) < half.x + o.half.x - 2 * slack
        case (true, false):
            return o.inRect(centre, grow: half.x - 2 * slack)
        case (false, true):
            return inRect(o.centre, grow: o.half.x - 2 * slack)
        case (false, false):
            // Separating axes: the two rectangles' own.
            let a = corners, b = o.corners
            for axis in [axes.0, axes.1, o.axes.0, o.axes.1] {
                let pa = a.map { simd_dot($0, axis) }, pb = b.map { simd_dot($0, axis) }
                if pa.max()! - slack <= pb.min()! + slack || pb.max()! - slack <= pa.min()! + slack { return false }
            }
            return true
        }
    }

    /// Whether `p` is within `grow` of the rectangle (rounded at its corners).
    private func inRect(_ p: SIMD2<Float>, grow: Float) -> Bool {
        let (u, v) = axes
        let d = p - centre
        let lx = abs(simd_dot(d, u)) - half.x, lz = abs(simd_dot(d, v)) - half.y
        let out = SIMD2(max(lx, 0), max(lz, 0))
        return simd_length(out) < grow
    }
}

extension Footprint.System {
    /// What the locals (and anything else placed late in a chunk) must not stand in: the street's furniture and
    /// vehicles, the country's set pieces, houses and scenes. Not the race's furniture or its crowd.
    var solid: Bool {
        switch self {
        case .race, .locals, .terrain: false
        default: true
        }
    }
}

extension RouteDressing {
    /// Builds something of the roadside's only where it has room. It's built aside first, and kept only if everything
    /// solid it noted stands clear of the race furniture's band (RaceZones), of what this chunk has already placed, of a
    /// scene's ground (RoadsideScenes) and of a real city's buildings and mapped furniture. Returns whether it was kept.
    @discardableResult
    static func place(_ ch: inout Chunk, _ w: WorldModel, _ zones: RaceZones, _ build: (inout Chunk) -> Void) -> Bool {
        guard RaceZones.enabled else {
            build(&ch)
            return true
        }
        var trial = Chunk()
        if ch.footprints != nil { trial.footprints = [] }
        build(&trial)
        guard roomFor(trial.solids, in: ch, w, zones) else { return false }
        ch.absorb(trial)
        return true
    }

    /// The country's pieces small enough to find room between the scatter's spots; the big ones (a cabin, a hide,
    /// solar panels, beach huts, the motel) stand in a clearing the scatter leaves them (`inClearing`).
    private static let smallPieces: Set<String> = ["deer", "logs", "trunk", "palm", "cactus", "cairn", "hive", "table", "fire", "sign",
                                                   "boat", "bench"]

    /// Whether a point is in the clearing round one of the roadside's big set pieces, which stand at set places along a
    /// road (a forester's cabin every 1.9 km of forest, a hide every 2.2 km, the motel, the beach huts, the habitat and
    /// solar farm on Mars): the scatter grows nothing there.
    static func inClearing(_ w: WorldModel, _ roads: [Road], _ p: SIMD2<Float>, reach: Float = 0) -> Bool {
        // Every road within reach, each from its nearest point, not just the nearest road: where a course passes the same
        // place twice (the Tour back past Jezero's base), a set piece beside one pass stands by the other too. (Each pass
        // of one road is its own: pieces more than 100 m apart along it.)
        var near: [(line: Int, s: Float, dist: Float)] = []
        for piece in w.index.pieces(near: p, within: 48) {
            if let k = near.firstIndex(where: { $0.line == piece.line && abs($0.s - piece.s) < 100 }) {
                if piece.dist < near[k].dist { near[k] = (piece.line, piece.s, piece.dist) }
            } else {
                near.append((piece.line, piece.s, piece.dist))
            }
        }
        for hit in near {
            // (By its number: a road's course is a lot to copy for every tuft of grass.)
            guard let k = roads.firstIndex(where: { $0.id == hit.line }) else { continue }
            let s = Double(hit.s)
            let side: Float = simd_dot(p - roads[k].line.position(s), roads[k].line.right(s)) < 0 ? -1 : 1
            if inClearing(w, roads[k], p, s: s, out: hit.dist - RouteMap.halfWidth, side: side, reach: reach) { return true }
        }
        return false
    }

    /// The pieces that stand in a clearing, country by country: (period, phase, along before and after the spot, across from and
    /// to, the piece's side if it's set, by where it is and its road's id).
    private typealias Cleared = (period: Double, phase: Double, before: Double, after: Double, near: Float, far: Float, side: @Sendable (Double, Int) -> Float?)
    private static let cleared: [(land: Biome, pieces: [Cleared])] = [
        (.forest, [(1900, 400, 12, 12, 7, 32, { sp, id in (Int(sp / 1900) + id) % 2 == 0 ? -1 : 1 }),
                   (2200, 1700, 5, 5, 13, 20, { sp, id in (Int(sp / 2200) + id) % 2 == 0 ? -1 : 1 })]),
        // A vineyard's rows (`vineyard`), either side.
        (.village, [(700, 350, 2, 19, 4, 46, { _, _ in nil })]),
        (.coast, [(420, 0, 4, 38, 22, 36, { _, _ in nil })]),
        (.desert, [(3100, 1200, 22, 22, 18, 34, { _, _ in 1 })]),
        // The rovers, big and small. (The habitats, solar farms and dishes are `Outposts`'.)
        (.mars, [(4200, 1500, 4, 4, 8, 15, { sp, id in (Int(sp / 4200) + id) % 2 == 0 ? -1 : 1 }),
                 (4200, 3400, 2, 2, 5, 9, { sp, id in (Int(sp / 4200) + id) % 2 == 0 ? 1 : -1 })]),
    ]

    /// Whether `p`, `out` metres beyond the edge of `road` at `s` on its `side`, is in one of that road's clearings
    /// (`reach`: how far what would grow there spreads at its foot, which a telegraph pole keeps clear of).
    private static func inClearing(_ w: WorldModel, _ road: Road, _ p: SIMD2<Float>, s: Double, out: Float, side: Float, reach: Float) -> Bool {
        func country(_ s: Double) -> Biome { w.dominant(w.biomeWeights(line: road.id, s: s)) }
        let biome = country(s)
        // The telegraph poles on the left in farmland and the desert (`pole`).
        // (Each by the country where the pole itself stands: at a wood's edge the spot beside one can be the wood's.)
        if side < 0, out < 12 {
            for at in [s, max(s - 4, 0), min(s + 4, road.line.length)] {
                // (And every 50 m at the edge of one of the map's villages, whatever its country.)
                let street = w.village(at: road.line.position(at)) != nil
                let there = street ? .village : (at == s ? biome : w.dominant(w.biomeWeights(line: road.id, s: at)))
                if there == .village || there == .desert,
                   onPole(RaceZones.of(w), road, period: there == .desert ? 55 : 50, near: s, reach: 4, p, max(1.2, reach)) { return true }
            }
        }
        if biome == .mars, Outposts.takes(w, road, s: s, out: out, side: side) { return true }
        // (By the country at the piece's own spot, which can be the next one's from here.)
        for (land, pieces) in cleared { for pc in pieces {
            // The piece's own spot along the road, a little further off than its ground reaches: it's built square to the road
            // there, so inside a bend its ground is nearest the road some way past it.
            let bend = 14.0
            let m = (s - pc.phase).truncatingRemainder(dividingBy: pc.period)
            let d = m < 0 ? m + pc.period : m
            let sp = d <= pc.after + bend ? s - d : (pc.period - d <= pc.before + bend ? s + (pc.period - d) : -1)
            guard sp >= 0, sp <= road.line.length else { continue }
            if !(out >= pc.near && out <= pc.far && s - sp <= pc.after && sp - s <= pc.before) {
                let q = p - road.line.position(sp)
                let along = Double(simd_dot(q, road.line.direction(sp))), across = abs(simd_dot(q, road.line.right(sp))) - RouteMap.halfWidth
                guard along >= -pc.before, along <= pc.after, across >= pc.near, across <= pc.far else { continue }
            }
            if let want = pc.side(sp, road.id), want != side { continue }
            // (No rows are built there where the vineyards are planted fields: `Forests.plantRows`.)
            if land == .village, Forests.planted(w) != nil { continue }
            if land == biome || country(sp) == land { return true }
        } }
        return false
    }

    /// Whether every one of `list` stands clear (see `place`).
    static func roomFor(_ list: [Footprint], in ch: Chunk, _ w: WorldModel, _ zones: RaceZones) -> Bool {
        let city = w.city
        let site = city == nil ? nil : Landmarks.Site.make(w)
        let taken = city.flatMap { c in site.map { Landmarks.StreetDetail.occupancy(w, $0, c) } }
        for f in list {
            if !zones.isEmpty {
                // A rectangle by its middle and its corners: a long one (a wall's run) is only in the band where the
                // band reaches it.
                if zones.blocks(w, f.centre, radius: f.circle ? f.radius : min(f.half.x, f.half.y)) { return false }
                if !f.circle, f.corners.contains(where: { zones.blocks(w, $0, radius: 0.05) }) { return false }
            }
            if ch.standsInSolid(f) { return false }
            if RoadsideScenes.enabled {
                // A long thing (a row of vines) by points along it.
                let n = f.circle ? 0 : Int(max(f.half.x, f.half.y) / 1.5)
                let (u, v) = (SIMD2(cos(f.yaw), -sin(f.yaw)), SIMD2(sin(f.yaw), cos(f.yaw)))
                let axis = f.half.x > f.half.y ? u * f.half.x : v * f.half.y
                let margin = f.circle ? f.radius : min(f.half.x, f.half.y)
                for k in -n...n where RoadsideScenes.blocks(w, f.centre + axis * (n == 0 ? 0 : Float(k) / Float(n)), margin: margin) { return false }
            }
            if let city, city.buildingsIndex.contains(f.centre) { return false }
            // A house, or anything as big, off the trees along the road and out of the woods (`RoadsideTrees`).
            if RoadsideTrees.takes(w, f) { return false }
            // The country's set pieces off the scatter's spots (a tree may grow on any of them), where the scatter grows
            // anything: away from the roadside's first few metres and a real city.
            if f.system == .country, city == nil, smallPieces.contains(f.kind),
               TileBuilder.scatterSpots(w, near: f.centre, radius: f.radius + 1.6).contains(where: { q in
                   (w.index.nearest(q, within: RouteMap.halfWidth + 2.5) == nil) && f.overlaps(.round(.terrain, "spot", SIMD3(q.x, f.y0, q.y), radius: 1.5, height: f.y1 - f.y0))
               }) { return false }
            if let taken, taken.blocks(f) { return false }
        }
        return true
    }
}

extension RouteDressing.Chunk {
    /// Notes a footprint: kept in `solids` if it's something people mustn't stand in (a few dozen a chunk, so always),
    /// and in `footprints` when a test is recording.
    @inline(__always) mutating func note(_ f: @autoclosure () -> Footprint) {
        let fp = f()
        if fp.system.solid { solids.append(fp) }
        if footprints != nil { footprints!.append(fp) }
    }

    /// Takes in everything `o` built: its meshes, signs, lamps, spinners and footprints.
    mutating func absorb(_ o: RouteDressing.Chunk) {
        road.append(o.road); glow.append(o.glow); props.append(o.props); animated.append(o.animated); windows.append(o.windows)
        pools.append(o.pools); spill.append(o.spill); halos.append(o.halos); neon.append(o.neon); boards.append(o.boards); wires.append(o.wires)
        banners += o.banners; spinners += o.spinners; lamps += o.lamps; smears += o.smears; crowd += o.crowd; people += o.people
        solids += o.solids; moving += o.moving; furniture += o.furniture; fronts += o.fronts
        village.absorb(o.village)
        // Its faces in projected textures (ModelTextures) too, or a model placed on trial loses them.
        for (key, m) in o.textured { textured[key, default: MeshData()].append(m) }
        for (cell, m) in o.fine { fine[cell, default: MeshData()].append(m) }
        if footprints != nil, let more = o.footprints { footprints! += more }
    }

    /// Whether something with footprint `f` would stand in anything solid this chunk has placed so far. A length of the
    /// roadside's walls and fences (`RouteDressing.wall`, `fence`) meets the lengths either side of it end to end, and
    /// round a bend their corners cross a little: it doesn't stand in them.
    func standsInSolid(_ f: Footprint) -> Bool {
        let run = f.system == .street && Self.runs.contains(f.kind)
        return solids.contains {
            simd_distance_squared($0.centre, f.centre) < ($0.radius + f.radius) * ($0.radius + f.radius) && $0.overlaps(f)
                && !(run && $0.system == f.system && $0.kind == f.kind)
        }
    }

    /// The roadside's kinds laid a length at a time, end to end.
    private static let runs: Set<String> = ["wall", "fence", "hedge"]
}
