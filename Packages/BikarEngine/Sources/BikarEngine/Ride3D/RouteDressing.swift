import Foundation
import simd
import BikarCore
import BikarModelKit

/// Everything along the roads: tarmac and neon edges, and the roadside of each biome — buildings,
/// cottages, palms, poles, snow banks, lamps — plus race furniture: arches, banners, sponsor boards,
/// crowds on the climbs and at the finish, and the signs at each fork. Built as 400 m chunks. What the race's furniture
/// is and where it stands is BikarWorld's (`RouteDressing.Race`, `overheads`); here it's drawn.
extension RouteDressing {
    enum Art: Sendable {
        case neon(String, String?, UInt32, checker: Bool)
        /// An arch's own words on its model's banner (`ArchWords`): the title and the line under it, their colours, and how
        /// brightly they shine at night.
        case words(String, String?, color: UInt32, under: UInt32, glow: Float)
        case flat(String, String?, fill: UInt32, text: UInt32)
        case fork(left: String, leftSub: String, right: String, rightSub: String, highlightLeft: Bool)
        /// A sign of one of a map's sign styles (its sign kit: `MapSigns`) with a name on it: the map's library, the
        /// style, the name.
        case sign(String, String, String)
        /// A numbered bend's board (HairpinSigns): its number, big, and the height under it.
        case bend(Int, String)
    }

    struct Banner: Sendable {
        var art: Art
        var position: SIMD3<Float>
        var yaw: Float
        var width: Float
        var height: Float
        /// How far it's tilted in its own plane (`words`, on an arch whose feet stand at different heights).
        var roll: Float = 0
    }

    struct Spinner: Sendable {
        enum Kind: Sendable { case turbine, windmill, beacon, dustDevil, dishScan }
        var kind: Kind
        var position: SIMD3<Float>
        var yaw: Float
    }

    struct Chunk: Sendable {
        var road = MeshData()
        var glow = MeshData()
        var props = MeshData()
        var animated = MeshData()
        var windows = MeshData()
        var pools = MeshData()
        var halos = MeshData()
        var neon = MeshData()
        var boards = MeshData()
        /// Marks laid on the road you ride, drawn after the road without hiding what stands on it (WorldMaterials'
        /// `paint` and `paintGlow`): a crossing's bars, a race's lines across the road.
        var paint = MeshData()
        var paintGlow = MeshData()
        /// The telegraph wires (WorldMaterials' `wires`): flat ribbons the shader turns to the camera.
        var wires = MeshData()
        var banners: [Banner] = []
        var spinners: [Spinner] = []
        var lamps: [SIMD3<Float>] = []
        /// The lights that leave a streak down the road at night (`NightSmear`).
        var smears: [NightSmear] = []
        /// The edge lines' light on the road beside them, until it's laid with the pools.
        var spill = MeshData()
        var crowd: [SIMD3<Float>] = []
        /// The crowd's people, until they're baked into `crowdBlocks` (`CrowdMesh`), which are drawn by distance.
        var people: [CrowdCopy] = []
        var crowdBlocks: [CrowdMesh.Block] = []
        /// Where they stand, by the metre, and the tops of the barriers and boards built so far (`rail`), while they're placed.
        var standing: [SIMD2<Int32>: [SIMD2<Float>]] = [:]
        var rails: [(a: SIMD3<Float>, b: SIMD3<Float>)] = []
        /// The ends of the barriers' feet, on the crowd's side.
        var feet: [SIMD2<Float>] = []
        /// The boards, end to end: nobody under their height can see over one.
        var boarded: [(a: SIMD2<Float>, b: SIMD2<Float>)] = []
        /// What's too fine to see from far off (the barriers' bars), by the crowd's cells, drawn only close to (`CrowdLevels`).
        var close: [SIMD2<Int32>: MeshData] = [:]
        var closeCells: [CrowdMesh.Close] = []
        /// What's built but too fine to see from far off (a gallery's ribs, its icicles), by the same cells, lit as the props are
        /// and throwing shadows, drawn a little further off than the bars are.
        var fine: [SIMD2<Int32>: MeshData] = [:]
        var centre = SIMD3<Float>.zero
        /// Geometry for road, glow, props, animated, windows, pools, halos, neon, boards, paint, paintGlow, wires: built off
        /// the main thread.
        var geos: [GeometryBox?] = []
        /// What stands where, for the clash check: nil (and nothing noted) unless a test builds the chunk with `record`.
        var footprints: [Footprint]?
        /// The street life and furniture placed so far (`note`), for the locals to keep out of; dropped by `bake`.
        var solids: [Footprint] = []
        /// What's built beside the roads (`KeepOut`), while the crowd is placed: its dogs keep out of it too.
        var keepOut: KeepOut?
        /// Copies of the map's moving models (its life.json's `moving`: `MapLife.movingModels`), placed here but not
        /// baked into the meshes: each becomes a node of its own with the chunk's (`MapLife.Copies.copy`).
        var moving: [Moving] = []
        /// Models' faces in projected textures (materials.json's `project`), by their slot's key (`ModelTextures.key`),
        /// each drawn with its own material (`ModelTextureShader.nodes`); `texturedGeos` once baked.
        var textured: [String: MeshData] = [:]
        var texturedGeos: [(key: String, box: GeometryBox)] = []
        /// Its houses and village furniture, in levels of detail by distance (VillageDetail).
        var village = VillageDetail()
        /// Its town's shop fronts, for `TownShops`; dropped by `bake`.
        var fronts: [CityFacades.Front] = []
        /// The shops that opened here, for the check that each is where its trade belongs (noted as `footprints` are).
        var shops: [ShopSeen]?
        /// The names of its village's planned shops that have opened (`TownPlan`).
        var opened: Set<String> = []

        /// A shop front as it was laid: where, which way it faces, and what's over it (a sheet's bay as `sheet#bay`).
        struct ShopSeen: Sendable {
            var at: SIMD2<Float>
            var out: SIMD2<Float>
            var name: String
            var trade: String?
        }

        /// The street and race furniture (`Furniture`), drawn by distance: once baked, its far versions are in the meshes
        /// (`furnitureFar` says where, `furnitureIndices` folds them away).
        var furniture: [Furniture.Copy] = []
        var furnitureFar: [Furniture.Far] = []
        var furnitureIndices: [Int: Furniture.Indices] = [:]

        struct Moving: Sendable {
            var model: String
            var transform: simd_float4x4
            /// Its tint materials' colours, for this copy alone.
            var tints: [String: SIMD3<Float>] = [:]
        }

        /// `ground`: the height of the ground as it's drawn, for the shade at the feet of what stands on it.
        mutating func bake(on ground: ((Float, Float) -> Float)? = nil) {
            furnitureFar = Furniture.lay(&self)
            furniture = []
            let meshes = [road, glow, props, animated, windows, pools, halos, neon, boards, paint, paintGlow, wires]
            for i in Set(furnitureFar.flatMap { $0.faces.map(\.mesh) }) { furnitureIndices[i] = Furniture.Indices(meshes[i]) }
            geos = meshes.enumerated().map { $1.makeGeometry(indexedBy: furnitureIndices[$0]?.buffer, passing: true) }
            road = MeshData(); glow = MeshData(); props = MeshData(); animated = MeshData(); windows = MeshData()
            pools = MeshData(); halos = MeshData(); neon = MeshData(); boards = MeshData(); paint = MeshData(); paintGlow = MeshData()
            wires = MeshData()
            texturedGeos = textured.sorted { $0.key < $1.key }.compactMap { k, m in m.makeGeometry(passing: true).map { (k, $0) } }
            textured = [:]
            village.bake()
            crowdBlocks = CrowdMesh.build(people)
            let shade = ContactShade.lay(people, rails: rails, solids: solids, on: ground)
            people = []
            closeCells = close.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.compactMap { k in close[k].flatMap { CrowdMesh.Close($0) } } + shade
                + fine.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.compactMap { k in fine[k].flatMap { CrowdMesh.Close($0, as: .solid) } }
            close = [:]
            fine = [:]
            standing = [:]
            rails = []
            feet = []
            boarded = []
            solids = []
            if footprints == nil { fronts = [] }
            keepOut = nil
        }
    }

    static let chunkLength = 400.0
    private static func c(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// Context for one road while dressing it.
    struct Road {
        let id: Int
        let line: RoutePolyline
        let course: Course
        let offset: Double
        let fork: CourseFork?
        /// Real places on a true-scale map (landmarks, the river, parks), or nil on every other map.
        let site: Landmarks.Site?

        func frame(_ s: Double) -> (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>) {
            (line.point(s), line.direction(s), line.right(s))
        }
    }

    /// One chunk of one road, before it's built: which road, the stretch, and where it is.
    struct Job: Sendable {
        var road: Int
        var k: Int
        var a: Double
        var b: Double
        var centre: SIMD3<Float>
    }

    static func roads(_ w: WorldModel) -> [Road] {
        if let hit = lastRoads.withLock({ $0.world === w ? $0.roads : nil }) { return hit }
        let made = makeRoads(w)
        lastRoads.withLock { $0 = LastRoads(world: w, roads: made) }
        return made
    }

    /// The roads of the world last asked about (asked for by every tree, house and scene that looks for one).
    private struct LastRoads: @unchecked Sendable {
        weak var world: WorldModel?
        var roads: [Road] = []
    }
    private static let lastRoads = LockedBox(LastRoads())

    private static func makeRoads(_ w: WorldModel) -> [Road] {
        let site = Landmarks.Site.make(w)
        var roads: [Road] = [Road(id: -1, line: w.route.main, course: w.course, offset: 0, fork: nil, site: site)]
        for f in w.route.lapForks(of: w.course) {
            if let line = w.route.branches[f.id] {
                roads.append(Road(id: f.id, line: line, course: w.course.resolving(f.id, alt: true), offset: f.start, fork: f, site: nil))
            }
        }
        // The rest of the island's roads: surfaced and dressed, with nothing to ride for.
        for (i, line) in w.route.extras.enumerated() {
            roads.append(Road(id: 1000 + i, line: line, course: w.course, offset: 0, fork: nil, site: nil))
        }
        return roads
    }

    /// The road on the line `id` (`roads`' numbering), for where things stand along it (its frame) rather than what's
    /// ridden on it: no course of its own, no site.
    static func road(_ w: WorldModel, line id: Int) -> Road? {
        let line: RoutePolyline?
        switch id {
        case -1: line = w.route.main
        case 1000...: line = id - 1000 < w.route.extras.count ? w.route.extras[id - 1000] : nil
        default: line = w.route.branches[id]
        }
        return line.map { Road(id: id, line: $0, course: w.course, offset: 0, fork: nil, site: nil) }
    }

    /// Every chunk of every road, unbuilt, so they can be built as the ride reaches them.
    static func jobs(_ w: WorldModel) -> [Job] {
        var jobs: [Job] = []
        for (ri, road) in roads(w).enumerated() {
            var a = 0.0
            var k = 0
            while a < road.line.length {
                let b = min(a + chunkLength, road.line.length)
                jobs.append(Job(road: ri, k: k, a: a, b: b, centre: road.line.point((a + b) / 2)))
                a = b
                k += 1
            }
        }
        return jobs
    }

    /// Builds one chunk as the course is dressed with no one riding it (`Race.preview`: tests, small maps).
    static func buildChunk(_ w: WorldModel, _ job: Job, units: Units, record: Bool = false) -> Chunk {
        buildChunk(w, job, units: units, race: Race.preview(w.course), record: record)
    }

    /// Builds one chunk (off the main thread). `race` is what the ride races for (nil: a free ride, `Race`). `record`
    /// notes every footprint along the way (the clash check).
    static func buildChunk(_ w: WorldModel, _ job: Job, units: Units, race: Race?, record: Bool = false) -> Chunk {
        let roads = roads(w)
        let road = roads[job.road]
        var rng = SeededRNG(seed: UInt64(bitPattern: Int64(road.id + 7)) &* 1_000_003 &+ UInt64(job.k) &* 7919 &+ UInt64(w.seed))
        var chunk = Chunk()
        chunk.centre = job.centre
        if record { (chunk.footprints, chunk.shops) = ([], []) }
        surface(w, road, job.a, job.b, &chunk)
        roadside(w, road, job.a, job.b, &chunk, &rng)
        // The lamps of the models the map places itself (its bridges), lighting the road beside them, on a map without
        // a city's data (a city's come with its landmarks, `Landmarks.Site.lamps`).
        if road.site == nil, let placed = PlacedModels.make(w) { chunk.lamps += placed.lamps(line: road.id, from: job.a, to: job.b) }
        hairpinSigns(&chunk, w, road, job.a, job.b) // numbered bends (HairpinSigns.swift)
        seaWall(&chunk, w, road, job.a, job.b) // along the open side of a coast road (SeaViews.swift)
        bendBoards(&chunk, w, road, job.a, job.b) // the livery's boards round the sharp ones (RoadLivery.swift)
        avenues(&chunk, w, road, job.a, job.b) // rows of palms (Avenues.swift)
        // People out in a made-up town, once all they stand among is there.
        if road.site == nil, let kit = TownBlock.kit(w) { TownShops.people(&chunk, w, road, job.a, job.b, kit: kit, zones: RaceZones.of(w)) }
        // The race's furniture has dice of its own: whatever the roadside places or leaves out (RaceZones), the crowds
        // come out the same.
        var raceRng = SeededRNG(seed: UInt64(bitPattern: Int64(road.id + 7)) &* 2_000_029 &+ UInt64(job.k) &* 104_729 &+ UInt64(w.seed) &+ 0x5EED)
        if road.id < 1000 { events(w, road, job.a, job.b, &chunk, &raceRng, units: units, race: race) }
        chunk.village.handOver(&chunk.animated, &chunk.halos, &chunk.pools, &chunk.lamps)
        // The lamps' pools of light over the road and the ground they fall on, not flat at the lamps' feet (LightPools).
        chunk.pools = LightPools.lay(chunk.pools, on: w)
        chunk.pools.append(chunk.spill)
        chunk.spill = MeshData()
        shopSmears(&chunk, road, job.a, job.b)
        chunk.shops? += chunk.fronts.map { .init(at: $0.middle, out: $0.out, name: "\($0.sheet)#\($0.bay)", trade: $0.shop.trade) }
        chunk.bake(on: { LightPools.surface(w, $0, $1) })
        return chunk
    }

    /// Every chunk, built now (tests and small maps), as the course is dressed with no one riding it (`Race.preview`).
    static func build(_ w: WorldModel, units: Units) -> [Chunk] {
        jobs(w).map { buildChunk(w, $0, units: units) }
    }

    // MARK: Road surface


    /// Metres over which one road surface blends into the next (tarmac into a village's setts, onto a bridge's planks).
    static let roadBlend = 16.0

    /// The road colour's alpha `t` (0–1) of the way across such a band: 1 where none of the next surface shows, a half
    /// where it's all there. SceneKit hands the shader the colour times its alpha, so the row's colour is divided by it
    /// first (and it never comes near nothing, which left the band's far end black).
    static func bandAlpha(_ t: Float) -> Float { 1 - 0.5 * t }

    /// The road's way up at `s` (its surface's normal): level `across` it, tipped along it by its slope as it's drawn,
    /// over the 5 m round `s`.
    static func roadUp(_ road: Road, _ s: Double, across: SIMD3<Float>) -> SIMD3<Float> {
        let s0 = max(s - 2.5, 0), s1 = min(s + 2.5, road.line.length)
        guard s1 - s0 > 0.1 else { return SIMD3(0, 1, 0) }
        let along = road.line.point(s1) - road.line.point(s0)
        let n = simd_cross(across, along)
        guard simd_length(n) > 1e-5 else { return SIMD3(0, 1, 0) }
        let up = simd_normalize(n)
        return up.y < 0 ? -up : up
    }

    /// Where a bank's shoulder and its foot are across the road (its edge is 1), and a plain skirt's foot, which the shader tells
    /// a bank from: it turfs the bank. (A skirt that shows its ground's turf ends where a shoulder is.)
    static let bankFoot: Float = 1.9, bankTop: Float = 1.4, skirtFoot: Float = 1.06

    /// A bank down from a road's edge: its rounded shoulder, its foot, and the ground's colour there.
    typealias Bank = (foot: SIMD3<Float>, top: SIMD3<Float>, colour: SIMD3<Float>)
    /// The furthest out a bank's foot is (metres), how far out its shoulder is and how far down (shares of the whole).
    static let bankWidest: Float = 7, shoulder = SIMD2<Float>(0.42, 0.24)

    /// The foot of a road's skirt beside its edge at `e` (`out`: away from the road), `ground` being what's 1.6 m out. Where the
    /// ground lies well under the edge (it keeps to the lower of two roads that meet), an earth bank down to it in the
    /// ground's own turf, wide and round-shouldered, not a wall; `nil` where the plain skirt does.
    static func bank(_ w: WorldModel, _ e: SIMD3<Float>, _ out: SIMD2<Float>, _ ground: WorldModel.Ground) -> Bank? {
        guard let b = shape(w, e, out, ground) else { return nil }
        // (Its colour is the field's thereabouts: a spot's own at each row would draw the bank in stripes.)
        let q = SIMD2(b.foot.x, b.foot.z), along = SIMD2(-out.y, out.x) * 3
        var colour = SIMD3<Float>.zero
        for p in [q, q + out * 1.5, q + out * 4, q + along, q - along] { colour += turf(w, w.ground(p.x, p.y), p) }
        return (b.foot, b.top, colour / 5)
    }

    /// That bank's foot and shoulder.
    private static func shape(_ w: WorldModel, _ e: SIMD3<Float>, _ out: SIMD2<Float>, _ ground: WorldModel.Ground) -> (foot: SIMD3<Float>, top: SIMD3<Float>)? {
        let deep = e.y - ground.h
        guard deep > 0.25, w.blocks == nil else { return nil }
        let wide = min(1 + 3.6 * (deep - 0.25), bankWidest), at = SIMD2(e.x, e.z)
        // (Never out over another road: steeper there, and in a mouth as steep as the plain skirt. By small steps, so one row's foot
        // is never far in or out of the next's and the bank doesn't fold.)
        var o = stride(from: wide, to: 0.5, by: -0.2).first { w.index.nearest(at + out * $0, within: RouteMap.halfWidth) == nil } ?? 0.5
        var q = at + out * o, g = w.ground(q.x, q.y)
        // (Where the ground is up again that far out, short of it.)
        if g.h >= e.y - 0.1 {
            o = min(o, 1.6)
            q = at + out * o
            g = w.ground(q.x, q.y)
            guard g.h < e.y - 0.1 else { return nil }
        }
        let foot = SIMD3(q.x, max(g.h - 0.15, e.y - 7), q.y), m = at + out * (o * shoulder.x)
        let top = min(max(e.y - (e.y - foot.y) * shoulder.y, w.ground(m.x, m.y).h + 0.03), e.y - 0.02)
        return (foot, SIMD3(m.x, top, m.y))
    }

    /// How high a road's bank stands at `p`, whose ground is at `y`: nil where there's none over it. For what grows by the road.
    static func bankHeight(_ w: WorldModel, _ p: SIMD2<Float>, ground y: Float) -> Float? {
        let hw = RouteMap.halfWidth
        guard let hit = w.index.nearest(p, within: hw + bankWidest), hit.height - y > 0.02, hit.dist > hw else { return nil }
        let out = (p - hit.foot) / hit.dist, at = hit.foot + out * hw, g = at + out * 1.6
        guard let b = shape(w, SIMD3(at.x, hit.height, at.y), out, w.ground(g.x, g.y)) else { return nil }
        let wide = simd_distance(SIMD2(b.foot.x, b.foot.z), at), t = (hit.dist - hw) / max(wide, 0.01)
        guard t < 1 else { return nil }
        let h = t < shoulder.x ? mix(hit.height, b.top.y, t / shoulder.x) : mix(b.top.y, b.foot.y, (t - shoulder.x) / (1 - shoulder.x))
        return h > y ? h : nil
    }

    /// What a plain skirt shows of the ground beside it (`ground`, 1.6 m out from the edge at `e`): its turf, where the ground lies
    /// at all under the edge, for its tiles can be drawn a little lower than it says; nil in a city, whose roads have kerbs.
    private static func turfed(_ w: WorldModel, _ e: SIMD3<Float>, _ out: SIMD2<Float>, _ ground: WorldModel.Ground) -> SIMD3<Float>? {
        guard e.y - ground.h > 0.05, w.city == nil, w.blocks == nil else { return nil }
        return turf(w, ground, SIMD2(e.x, e.z) + out * 1.6)
    }

    /// The ground's colour at `q`, clear of the road's own gravel shoulder.
    private static func turf(_ w: WorldModel, _ g: WorldModel.Ground, _ q: SIMD2<Float>) -> SIMD3<Float> {
        var g = g
        // (On the plain ground the verge is in the ground's own colours, and the bank runs down into those.)
        guard RoadsideScenes.level != .smooth else { return w.groundLook(g, x: q.x, z: q.y, slope: 0).colour }
        g.roadDist = max(g.roadDist, RouteMap.halfWidth + 4)
        return w.groundLook(g, x: q.x, z: q.y, slope: 0).colour
    }

    /// A bank's foot shows the verge as bright as the ground it meets (the road's crumbled edge is drawn trodden, darker: `RoadPictures.edge`).
    private static func open(_ verge: SIMD2<Float>, _ bank: Bool) -> SIMD2<Float> { bank && verge.x > 0 ? SIMD2(verge.x / RoadPictures.trodden, verge.y) : verge }

    static func surface(_ w: WorldModel, _ road: Road, _ a: Double, _ b: Double, _ ch: inout Chunk) {
        let hw = RouteMap.halfWidth
        // A row of the surface: its places across (its two edges, or `RoadJunctions.across` where it joins another road at a
        // height that differs across it), and its skirts' feet.
        // (And a bank's shoulders, between an edge and its foot.)
        struct Row { var across: [UInt32]; var ls: UInt32; var rs: UInt32; var lt: UInt32?; var rt: UInt32? }
        var prev: Row?
        let galleries = Galleries(w, road, a, b)
        // Where it meets other roads: how far it's drawn under those it gives way to, where its centre line stops and
        // its edges break (RoadJunctions).
        let marks = RoadJunctions.of(w).marks(road.id)
        // The surface's pattern (setts, planks, joints) is laid out along the road in metres (uv.y), counted from a
        // point that every chunk of the road agrees on to a whole number of each pattern's repeat, and kept small so
        // it stays exact. What the surface is rides in uv.x: 4 × its kind, plus the place across the road (−1…1).
        let base = (a / RoadPhotos.repeats).rounded(.down) * RoadPhotos.repeats
        // What the road is made of at `s`: its own surface, or a gallery's concrete.
        func kindAt(_ s: Double) -> RoadSurface {
            let s = min(max(s, 0), road.line.length)
            if galleries.side(s) != nil { return .concrete }
            var p = road.frame(s).p
            p.y -= marks.drop(s, 0)
            return w.roadSurface(at: SIMD2(p.x, p.z), height: p.y)
        }
        // Where the surface changes, the two blend over a stretch of road rather than meeting in a line across it: each
        // change, found to a few centimetres, gets a band (`roadBlend` long, less where another change is near) whose
        // rows carry the surface before, the one after and how far across the band they are. The band is centred on
        // the change, but a village's setts are whole to the edge of their square (its paving starts there), so their
        // band lies on the other side. A zone's own road still starts at its edge (its gate is the line). Worked out
        // from a little past the chunk's ends, so a band across two chunks is the same band in both.
        var changes: [(at: Double, from: RoadSurface, to: RoadSurface, lo: Double, hi: Double)] = []
        do {
            let reach = roadBlend * 1.5
            var t = a - reach, last = kindAt(t)
            while t < b + reach {
                let next = min(t + 1, b + reach), k = kindAt(next)
                if k != last {
                    var lo = t, hi = next
                    for _ in 0..<5 { let mid = (lo + hi) / 2; if kindAt(mid) == last { lo = mid } else { hi = mid } }
                    let at = (lo + hi) / 2
                    let (from, to) = k == .cobbles ? (at - roadBlend, at) : (last == .cobbles ? (at, at + roadBlend) : (at - roadBlend / 2, at + roadBlend / 2))
                    if w.roadSlot(line: road.id, s: max(from, 0)) == w.roadSlot(line: road.id, s: to) {
                        changes.append((at, last, k, from, to))
                    }
                    last = k
                }
                t = next
            }
            // A band stops at the next change either side, and two bands that would overlap meet halfway.
            for i in changes.indices {
                if i > 0 { changes[i].lo = max(changes[i].lo, changes[i - 1].at) }
                if i + 1 < changes.count { changes[i].hi = min(changes[i].hi, changes[i + 1].at) }
            }
            for i in changes.indices.dropFirst() where changes[i].lo < changes[i - 1].hi {
                let mid = (changes[i].lo + changes[i - 1].hi) / 2
                changes[i - 1].hi = mid
                changes[i].lo = mid
            }
            changes.removeAll { $0.hi - $0.lo < 0.5 }
        }
        // The surface at a row: (the surface, the one it's blending into, how far, 0…1). Outside a band the two are the same.
        func blend(_ s: Double, _ kind: RoadSurface) -> (RoadSurface, RoadSurface, Float) {
            for c in changes where s >= c.lo && s < c.hi {
                return (c.from, c.to, Float((s - c.lo) / (c.hi - c.lo)))
            }
            return (kind, kind, 0)
        }
        var last: (kind: RoadSurface, other: RoadSurface, slot: Int, off: Bool, openL: Bool, openR: Bool)?
        // A theme zone's own road (theme.json's zones, `WorldModel.roadSlot`) rides in uv.x too, 32 × its slot; the surface a
        // band blends into, 256 × its kind; how far across the band, in the colour's alpha (`bandAlpha`); and where
        // it meets other roads (`RoadJunctions`), 2048 where its centre line isn't painted (it gives way), 4096 where its
        // left edge opens onto another road's carriageway and 8192 where its right does (no gutter along a mouth).
        var s = a
        while true {
            var closed: Row?
            let f = road.frame(s)
            let r3 = SIMD3(f.r.x, 0, f.r.y)
            var p = f.p
            // Where it joins a road it gives way to, it's drawn at that one's height, place by place across it.
            let level = p.y, shaped = marks.isShaped(s)
            p.y -= marks.drop(s, 0)
            /// The surface's edge on `side`, `o` metres from the road's middle.
            func edge(_ side: Float, _ o: Float) -> SIMD3<Float> {
                var e = f.p + r3 * side * o
                e.y = level - (shaped ? marks.drop(s, side) : 0)
                return e
            }
            // Under a gallery's roof the daylight comes in from the open side, so the road darkens towards the hill.
            let hill = galleries.side(s), away = Float(VergeLook.book?.galleries.away ?? 1)
            func dim(_ x: Float) -> Float { hill.map { 1 + (away - 1) * (x * $0 + 1) / 2 } ?? 1 }
            /// A row's places across, from its left edge to its right.
            func places(_ colour: SIMD3<Float>, _ code: Float, _ along: Float, _ alpha: Float) -> [UInt32] {
                let n = shaped ? RoadJunctions.across : 2
                return (0..<n).map { k in
                    let x = Float(k) / Float(n - 1) * 2 - 1
                    var q = f.p + r3 * x * hw
                    q.y = level - (shaped ? marks.drop(s, x) : 0)
                    return ch.road.vertex(q, colour * dim(x), uv: SIMD2(code + x, along), alpha: alpha)
                }
            }
            /// The road from the last row to this one. Where one has more places across than the other they're all in a
            /// line there (a joint begins and ends at the road's own height), so its two edges are enough.
            func join(_ a: Row, _ b: Row) {
                if a.across.count == b.across.count {
                    for k in 1..<a.across.count { ch.road.quad(a.across[k - 1], a.across[k], b.across[k - 1], b.across[k]) }
                } else {
                    ch.road.quad(a.across[0], a.across[a.across.count - 1], b.across[0], b.across[b.across.count - 1])
                }
                /// One side's skirt, or its bank by way of its shoulder; where only one of the rows has a shoulder, a face to it.
                func side(_ ae: UInt32, _ at: UInt32?, _ af: UInt32, _ be: UInt32, _ bt: UInt32?, _ bf: UInt32, left: Bool) {
                    func quad(_ a0: UInt32, _ a1: UInt32, _ b0: UInt32, _ b1: UInt32) { if left { ch.road.quad(a1, a0, b1, b0) } else { ch.road.quad(a0, a1, b0, b1) } }
                    func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) { if left { ch.road.tri(a, c, b) } else { ch.road.tri(a, b, c) } }
                    switch (at, bt) {
                    case (let at?, let bt?): quad(ae, at, be, bt); quad(at, af, bt, bf)
                    case (nil, nil): quad(ae, af, be, bf)
                    case (let at?, nil): quad(ae, at, be, bf); tri(at, af, bf)
                    case (nil, let bt?): quad(ae, af, be, bt); tri(af, bf, bt)
                    }
                }
                side(a.across[0], a.lt, a.ls, b.across[0], b.lt, b.ls, left: true)
                side(a.across[a.across.count - 1], a.rt, a.rs, b.across[b.across.count - 1], b.rt, b.rs, left: false)
            }
            let off = marks.lineOff(s), openL = marks.open(-1, s), openR = marks.open(1, s)
            let mix = w.biomeWeights(line: road.id, s: s)
            let n = Noise.gradient(p.x / 9, p.z / 9, w.seed &+ 31) * 0.06
            let covered = hill != nil
            let made: RoadSurface = covered ? .concrete : w.roadSurface(at: SIMD2(p.x, p.z), height: p.y)
            let (kind, other, t) = blend(s, made)
            // Under a gallery's roof the road is in shade.
            let shade: Float = covered ? Float(VergeLook.book?.galleries.floor ?? 0.6) * Galleries.daylight(Galleries.run(w, road, s), s) : 1
            let slot = w.roadSlot(line: road.id, s: s)
            func paint(_ k: RoadSurface, _ o: RoadSurface, _ t: Float, _ slot: Int) -> SIMD3<Float> {
                let own = w.roadColour(k, mix, slot: slot)
                var col = (own + (w.roadColour(o, mix, slot: slot) - own) * t) * (1 + n) * shade
                // The Mall is surfaced red, like a carpet up to the Palace.
                if let site = road.site, site.isMall(s) { col = c(0x6A2C2A) * (1 + n) }
                // Inside a warp tunnel the road is near black, so its neon edges carry the eye.
                if tube(w, road, s) != nil { col = c(0x120C22) * (1 + n) }
                return col
            }
            func code(_ k: RoadSurface, _ o: RoadSurface, _ slot: Int, _ off: Bool, _ openL: Bool, _ openR: Bool) -> Float {
                Float(k.rawValue) * 4 + Float(slot) * 32 + Float(o.rawValue) * 256 + (off ? 2048 : 0) + (openL ? 4096 : 0) + (openR ? 8192 : 0)
            }
            let col = paint(kind, other, t, slot)
            let along = Float(s - base)
            // The skirt either side runs down to the ground (within reason), so a road climbing away from a
            // junction or along an embankment stands on earth, not in the air; over water, in a warp tunnel, on a
            // bridge or over a flyover it stays a kerb.
            var skirtL: Float = 0.9, skirtR: Float = 0.9
            var bankL: Bank?, bankR: Bank?
            var turfL: SIMD3<Float>?, turfR: SIMD3<Float>?
            // What the verge is made of either side, for the road's edge to crumble into (none on a span).
            var vergeL = RoadPictures.noVerge, vergeR = RoadPictures.noVerge
            let p2 = SIMD2(p.x, p.z)
            let onSpan = (road.site?.onBridge(s) ?? false)
                || w.inTunnel(p2, within: 14) || w.onDeck(p2, within: 14)
                || (w.route.riverHalfWidth > 0 && w.riverDist(p2) < w.route.riverHalfWidth + 8)
                || w.route.crossings.contains { simd_distance(p2, $0.point) < $0.groundReach + 12 }
            if !onSpan {
                let pl = p2 - f.r * (hw + 1.6), pr = p2 + f.r * (hw + 1.6)
                let gl = w.ground(pl.x, pl.y), gr = w.ground(pr.x, pr.y)
                skirtL = min(max(p.y - gl.h + 0.4, 0.9), 7)
                skirtR = min(max(p.y - gr.h + 0.4, 0.9), 7)
                bankL = bank(w, edge(-1, hw), -f.r, gl)
                bankR = bank(w, edge(1, hw), f.r, gr)
                turfL = bankL?.colour ?? turfed(w, edge(-1, hw), -f.r, gl)
                turfR = bankR?.colour ?? turfed(w, edge(1, hw), f.r, gr)
                if !RoadPictures.kept(w, at: p2, line: road.id, s: s) {
                    if !openL { vergeL = RoadPictures.verge(w, gl, at: pl) }
                    if !openR { vergeR = RoadPictures.verge(w, gr, at: pr) }
                }
            }
            /// The skirt's foot on `side`, and its colour, on a row painted `colour`.
            func foot(_ side: Float, _ open: Bool, _ colour: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
                let drop = SIMD3(0, side < 0 ? skirtL : skirtR, 0)
                if open { return (edge(side, hw + 0.02) - drop, colour) }
                if let b = side < 0 ? bankL : bankR { return (b.foot, b.colour) }
                return (edge(side, hw + 0.5) - drop, (side < 0 ? turfL : turfR) ?? colour * 0.7)
            }
            /// Where that foot is across the road.
            func out(_ side: Float, _ open: Bool) -> Float {
                if open { return skirtFoot }
                return (side < 0 ? bankL : bankR) != nil ? bankFoot : (side < 0 ? turfL : turfR) != nil ? bankTop : skirtFoot
            }
            /// The bank's shoulder on `side`, if it has one.
            func shoulder(_ side: Float, _ open: Bool, _ code: Float, _ alpha: Float) -> UInt32? {
                guard !open, let b = side < 0 ? bankL : bankR else { return nil }
                return ch.road.vertex(b.top, b.colour / alpha, uv: SIMD2(code + side * bankTop, along), alpha: alpha)
            }
            // Where what a row carries changes (a band starting or ending, a zone's road), the last ends on a row of its
            // own here, so no quad mixes the two: at a band's far end that row is all the new surface already.
            if let old = last, old.kind != kind || old.other != other || old.slot != slot || old.off != off || old.openL != openL || old.openR != openR,
               let from = prev {
                let ot: Float = old.kind != old.other ? 1 : 0
                let oc = paint(old.kind, old.other, ot, old.slot)
                let oa = bandAlpha(ot)
                let ou = code(old.kind, old.other, old.slot, old.off, old.openL, old.openR)
                let row = places(oc / oa, ou, along, oa)
                let (lf, lc) = foot(-1, old.openL, oc), (rf, rc) = foot(1, old.openR, oc)
                let ls = ch.road.vertex(lf, lc / oa,
                                        uv: SIMD2(ou - out(-1, old.openL), along), alpha: oa)
                let rs = ch.road.vertex(rf, rc / oa,
                                        uv: SIMD2(ou + out(1, old.openR), along), alpha: oa)
                let end = Row(across: row, ls: ls, rs: rs, lt: shoulder(-1, old.openL, ou, oa), rt: shoulder(1, old.openR, ou, oa))
                join(from, end)
                closed = end
                prev = nil
            }
            last = (kind, other, slot, off, openL, openR)
            let ku = code(kind, other, slot, off, openL, openR), ta = bandAlpha(t)
            let row = places(col / ta, ku, along, ta)
            // Where an edge opens onto another road's carriageway (just under this one), its skirt goes straight down
            // under it, in the road's own colour: a dark wall there would show as a seam along the mouth.
            let (lf, lc) = foot(-1, openL, col), (rf, rc) = foot(1, openR, col)
            let ls = ch.road.vertex(lf, lc / ta, uv: SIMD2(ku - out(-1, openL), along), alpha: ta)
            let rs = ch.road.vertex(rf, rc / ta, uv: SIMD2(ku + out(1, openR), along), alpha: ta)
            let lt = shoulder(-1, openL, ku, ta), rt = shoulder(1, openR, ku, ta)
            // The row's way up, for the lights that shine on the road from close by (your lamp, the street lamps:
            // WorldShaders.road): level across the road, tipped back with its slope along it. Up a climb, a road lit as
            // if level would face away from a lamp at a rider's handlebars a few metres on, and go dark there.
            let up = roadUp(road, s, across: r3)
            while ch.road.normals.count < ch.road.positions.count { ch.road.normals.append(up) }
            let here = Row(across: row, ls: ls, rs: rs, lt: lt, rt: rt)
            // (The verge each edge crumbles into, on the half of the road that's by it.)
            while ch.road.uvs2.count < ch.road.positions.count { ch.road.uvs2.append(RoadPictures.noVerge) }
            // (And how its country has worn it: nothing under a roof.)
            let wear = RoadPictures.stored(covered ? .zero : w.roadWear(mix, at: p2))
            while ch.road.uvs3.count < ch.road.positions.count { ch.road.uvs3.append(wear) }
            for (k, v) in row.enumerated() where k * 2 + 1 != row.count { ch.road.uvs2[Int(v)] = k * 2 < row.count ? vergeL : vergeR }
            ch.road.uvs2[Int(ls)] = open(vergeL, turfL != nil)
            ch.road.uvs2[Int(rs)] = open(vergeR, turfR != nil)
            if let lt { ch.road.uvs2[Int(lt)] = open(vergeL, true) }
            if let rt { ch.road.uvs2[Int(rt)] = open(vergeR, true) }
            if let prev { join(prev, here) }
            // Where what the row carries changed, the last stretch ended on a row of its own, by the same verge.
            if let closed {
                for (v, w) in zip(closed.across, row) { ch.road.uvs2[Int(v)] = ch.road.uvs2[Int(w)] }
                ch.road.uvs2[Int(closed.ls)] = open(vergeL, turfL != nil)
                ch.road.uvs2[Int(closed.rs)] = open(vergeR, turfR != nil)
                if let lt = closed.lt { ch.road.uvs2[Int(lt)] = open(vergeL, true) }
                if let rt = closed.rt { ch.road.uvs2[Int(rt)] = open(vergeR, true) }
            }
            prev = here
            if s >= b { break }
            // A step lands on a zone's edge, so its road starts exactly there, and on each edge of a blend's band.
            let bandEdge = changes.flatMap { [$0.lo, $0.hi] }.filter { $0 > s + 1e-6 }.min() ?? .infinity
            // (And closer together round a bend, `rowStep`, and through a joint.)
            s = min(s + (shaped ? 1 : rowStep(road, s)), b, w.roadEdge(line: road.id, after: s) ?? .infinity, bandEdge, marks.nextChange(after: s) ?? .infinity)
        }

        // Neon edges in the colour of the power zone you'll ride there, or the map's own (theme.json's `road.lines`, and its
        // zones'). It stays open across the mouth of a road that meets this one, where the flared corners carry it round onto
        // that road (`flares`); there's none where another road's carriageway lies over the edge. Across a city's side
        // street it runs on as a broken line, 1 m dashes 1 m apart.
        let lift = SIMD3<Float>(0, 0.035, 0), spill = RoadsideScenes.level == .smooth ? 0 : Float(WorldShaders.night.spill)
        for side: Float in [-1, 1] {
            func strip(_ s0: Double, _ s1: Double, every: Double) {
                var last: (UInt32, UInt32)?, lastGlows = false
                var s = s0
                while true {
                    let f = road.frame(s), always = lineGlows(w, road, s)
                    let r3 = SIMD3(f.r.x, 0, f.r.y)
                    var p = f.p + lift
                    p.y -= marks.drop(s, side)
                    let col = lineColour(w, road, s)
                    let along = Float(s - base)
                    /// Its two corners here, `lineByDay` apart by day and near you (its inner corner's normal says how far in
                    /// that is) and wider far off at night: WorldShaders.lineShape. One that always glows is wide all day.
                    func row(_ glows: Bool) -> (UInt32, UInt32) {
                        let mark = (glows ? RoadPictures.glowMark : RoadPictures.lineMark) + side * (hw - 0.55)
                        let i = ch.glow.vertex(p + r3 * side * (hw - 0.55), col, uv: SIMD2(mark, along))
                        let o = ch.glow.vertex(p + r3 * side * (hw - 0.18), col, uv: SIMD2(mark + side * 0.37, along))
                        while ch.glow.normals.count < Int(i) { ch.glow.normals.append(MeshData.noNormal) }
                        ch.glow.normals.append(r3 * side * (0.37 - lineByDay))
                        ch.glow.normals.append(.zero)
                        // A little of its light on the road inside it, by night.
                        if spill > 0 {
                            _ = ch.spill.vertex(p + r3 * side * (hw - 0.18 - spillWide), col * spill, uv: SIMD2(1, 0.5))
                            _ = ch.spill.vertex(p + r3 * side * (hw - 0.18), col * spill, uv: SIMD2(0.5, 0.5))
                        }
                        return (i, o)
                    }
                    if let (pi, po) = last { 
                        let (i, o) = row(lastGlows)
                        ch.glow.quad(pi, po, i, o)
                        last = (i, o)
                        let n = UInt32(ch.spill.positions.count)
                        if spill > 0 { ch.spill.quad(n - 4, n - 3, n - 2, n - 1) }
                    }
                    // Where it starts or stops always glowing, a row of its own, so no quad is half of each.
                    if last == nil || always != lastGlows { last = row(always) }
                    lastGlows = always
                    if s >= s1 { break }
                    s = min(s + min(every, rowStep(road, s)), s1)
                }
            }
            // The stretches of this chunk's edge on this side: solid, broken or none.
            var cuts = [a, b]
            for g in marks.gaps where g.side == side && g.s1 > a && g.s0 < b { cuts += [max(g.s0, a), min(g.s1, b)] }
            cuts = Array(Set(cuts)).sorted()
            for (s0, s1) in zip(cuts, cuts.dropFirst()) where s1 - s0 > 1e-3 {
                switch marks.edge(side, (s0 + s1) / 2) {
                case .solid: strip(s0, s1, every: 4)
                case .off, .open: continue
                case .dashed:
                    // Dashes counted from the mouth's own start, so a mouth across two chunks is one line of them.
                    let start = marks.gaps.first { $0.side == side && $0.s0 <= s0 + 1e-6 && $0.s1 >= s1 - 1e-6 }?.s0 ?? s0
                    var d = start + ((s0 - start) / 2).rounded(.down) * 2
                    while d < s1 {
                        let lo = max(d, s0), hi = min(d + 1, s1)
                        if hi - lo > 0.05 { strip(lo, hi, every: 0.5) }
                        d += 2
                    }
                }
            }
        }
        flares(w, road, a, b, marks, &ch)
        // The centre dashes are painted by the road's shader (WorldShaders.road), not laid on as strips: a strip has to
        // stand a few centimetres proud to keep from flickering, and hides the bottom of a wheel riding along the line.
    }

    /// The colour of a road's edge lines at `s`: the map's own, or the power zone's you'll ride there.
    private static func lineColour(_ w: WorldModel, _ road: Road, _ s: Double) -> SIMD3<Float> {
        let pct = road.course.segment(at: min(road.offset + s, road.course.totalLength - 0.1)).targetPct
        return w.roadLines(line: road.id, s: s) ?? Atmosphere.lin(Zone(pct: pct).hex, 1.6)
    }

    /// The flared corners of the junctions along a stretch of road (`RoadJunctions.Corner`): each paved as the road that
    /// joins there is, with a skirt down to the ground and the edge line carried round from the one road's to the other's.
    private static func flares(_ w: WorldModel, _ road: Road, _ a: Double, _ b: Double, _ marks: RoadJunctions.Marks, _ ch: inout Chunk) {
        for c in marks.corners where c.s >= a && (c.s < b || b >= road.line.length) {
            guard let other = roads(w).first(where: { $0.id == c.minor }) else { continue }
            let end = other.frame(c.minorS).p
            let slot = w.roadSlot(line: c.minor, s: c.minorS), kind = w.roadSurface(at: SIMD2(end.x, end.z), height: end.y)
            let mix = w.biomeWeights(line: c.minor, s: c.minorS), wear = RoadPictures.stored(w.roadWear(mix, at: SIMD2(end.x, end.z)))
            // No centre line or gutter on it: all of it lies by an edge that opens onto the other road. Its picture is laid from
            // the kerb in, and round it.
            let made = Float(kind.rawValue) * (4 + 256) + Float(slot) * 32
            let across = made + Float(2048 + 4096 + 8192)
            let lines = (lineColour(w, road, c.s), lineColour(w, other, c.minorS)), glows = lineGlows(w, road, c.s) || lineGlows(w, other, c.minorS)
            let lift = SIMD3<Float>(0, 0.035, 0)
            var along: Float = 0
            var last: (inner: UInt32, kerb: UInt32, foot: UInt32)?, strip: (i: UInt32, o: UInt32)?
            for i in c.arc.indices {
                let p = c.arc[i], q = c.inner[i], out = SIMD3(c.out[i].x, 0, c.out[i].y)
                if i > 0 { along += simd_distance(p, c.arc[i - 1]) }
                let col = w.roadColour(kind, mix, slot: slot) * (1 + Noise.gradient(p.x / 9, p.z / 9, w.seed &+ 31) * 0.06)
                let foot = p + out * 1.6
                let ground = w.ground(foot.x, foot.z), drop = min(max(p.y - ground.h + 0.4, 0.9), 7)
                let sloped = bank(w, p, c.out[i], ground)
                let hw = RouteMap.halfWidth, inside = max(1 - simd_distance(SIMD2(p.x, p.z), SIMD2(q.x, q.z)) / hw, -0.95)
                let here = (inner: ch.road.vertex(q, col, uv: SIMD2(across + inside, along)), kerb: ch.road.vertex(p, col, uv: SIMD2(across + 1, along)),
                            foot: ch.road.vertex(sloped?.foot ?? p + out * 0.5 - SIMD3(0, drop, 0), sloped?.colour ?? col * 0.7, uv: SIMD2(across + (sloped == nil ? skirtFoot : bankTop), along)))
                let verge = RoadPictures.verge(w, ground, at: SIMD2(foot.x, foot.z))
                while ch.road.uvs2.count < Int(here.inner) { ch.road.uvs2.append(RoadPictures.noVerge) }
                ch.road.uvs2 += [RoadPictures.noVerge, verge, open(verge, sloped != nil)]
                while ch.road.uvs3.count < ch.road.positions.count { ch.road.uvs3.append(wear) }
                while ch.road.normals.count < ch.road.positions.count { ch.road.normals.append(SIMD3(0, 1, 0)) }
                if let last {
                    // Whichever way round the corner goes, its faces are up.
                    func up(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
                        let m = ch.road.positions, n = simd_cross(m[Int(b)] - m[Int(a)], m[Int(c)] - m[Int(a)])
                        if n.y >= 0 { ch.road.tri(a, b, c) } else { ch.road.tri(a, c, b) }
                    }
                    up(last.inner, last.kerb, here.inner)
                    up(last.kerb, here.kerb, here.inner)
                    up(last.kerb, last.foot, here.kerb)
                    up(last.foot, here.foot, here.kerb)
                }
                last = here
                guard c.line[i] else { strip = nil; continue }
                let t = Float(i) / Float(c.arc.count - 1), glow = lines.0 + (lines.1 - lines.0) * t
                // (As wide as the straight lines are, its inner corner's normal saying how far in the paint begins.)
                let mark = (glows ? RoadPictures.glowMark : RoadPictures.lineMark) + hw
                let ends = (i: ch.glow.vertex(p - out * 0.55 + lift, glow, uv: SIMD2(mark - 0.55, along)),
                            o: ch.glow.vertex(p - out * 0.18 + lift, glow, uv: SIMD2(mark - 0.18, along)))
                while ch.glow.normals.count < Int(ends.i) { ch.glow.normals.append(MeshData.noNormal) }
                ch.glow.normals += [out * (0.37 - lineByDay), .zero]
                if let strip { ch.glow.quad(strip.i, strip.o, ends.i, ends.o) }
                strip = ends
            }
        }
    }

    /// How wide a road's edge line is painted by day (m), and how wide its light is at night near you; far off at night it
    /// widens to 0.37 m, so the zones ahead still read.
    static let lineByDay: Float = 0.2
    /// How far in over the road its light reaches at night (m).
    static let spillWide: Float = 1.3

    /// Whether the road's edge lines glow by day too at `s`: a map's own colour for them, the grid country, a tunnel, indoors.
    static func lineGlows(_ w: WorldModel, _ road: Road, _ s: Double) -> Bool {
        if w.roadLines(line: road.id, s: s) != nil || w.dominant(w.biomeWeights(line: road.id, s: s)) == .grid || tube(w, road, s) != nil { return true }
        let p = road.frame(s).p
        if w.inTunnel(SIMD2(p.x, p.z)) { return true }
        guard road.id < 1000, let zones = w.zones else { return false }
        return zones.indoors(zones.weights(at: w.lapS(line: road.id, s: s))).weight > 0.5
    }

    // MARK: Roadside

    static func seaSide(_ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>)) -> Float {
        guard w.route.isLoop else { return 1 }
        return simd_dot(f.r, SIMD2(f.p.x, f.p.z)) >= 0 ? 1 : -1
    }

    static func groundY(_ w: WorldModel, _ p: SIMD3<Float>) -> Float { w.ground(p.x, p.z).h }

    /// The ground's height under a point, for a builder that stands its pieces on it: the world's (`groundAt`), or a
    /// level patch's where the model is built on its own (BikarTests' `Bench`), so its file carries no slope.
    typealias GroundAt = (SIMD3<Float>) -> Float
    static func groundAt(_ w: WorldModel) -> GroundAt { { groundY(w, $0) } }

    /// Whether something at `p`, reaching `r` metres round it, keeps off every other road (and off this road further
    /// along, a hairpin's other leg). Each road dresses its own roadside, so without this one road's walls, houses and
    /// crowds stand on another where they meet: at forks, junctions and hairpins.
    /// Whether a house at `p`, reaching `half` round it, stands clear of every road's kerbside walls and fences (hw + 2.4
    /// to 2.75 out), its own road's too: built from one stretch, it can stand on the inside of a bend, by the road's next
    /// stretch, which another chunk dresses.
    static func farFromKerbs(_ w: WorldModel, _ p: SIMD3<Float>, half: Float) -> Bool {
        let need = RouteMap.halfWidth + 3 + half
        return (w.index.nearest(SIMD2(p.x, p.z), within: need)?.dist ?? .greatestFiniteMagnitude) >= need
    }

    static func clear(_ w: WorldModel, _ road: Road, _ s: Double, _ p: SIMD3<Float>, _ r: Float) -> Bool {
        let line = road.line
        let closed = line.count > 2 && simd_distance(line.xz[0], line.xz[line.count - 1]) < 25
        // Nor in what a map's own placements keep clear (props.json's `clear`: AGENTS.md).
        if MapPlacements.plan(w).clears(SIMD2(p.x, p.z)) { return false }
        return w.index.otherRoad(SIMD2(p.x, p.z), within: RouteMap.halfWidth + 0.8 + r, line: road.id, s: Float(s),
                                 period: closed ? Float(line.length) : nil) == nil
    }

    /// Whether race furniture at `p` (set out beyond the kerb of its own road) keeps off every road's tarmac by `r`, its
    /// own road's other stretches too. `clear` passes over the 40 m of its own road either way, since that's the road
    /// it stands beside; but where a lap turns hard through its line (Trefoil's hub), the last metres of the finish
    /// straight and the first of the start are that close along the lap and point different ways, and the finish's
    /// boards, barriers and crowd would stand across the start.
    static func offTarmac(_ w: WorldModel, _ p: SIMD3<Float>, _ r: Float) -> Bool {
        w.index.nearest(SIMD2(p.x, p.z), within: RouteMap.halfWidth + r) == nil
    }

    /// Where a vehicle parked beside the road at `s` stands, at `at`, facing along the road (or back the way it came,
    /// `along` false): pitched to the road's rise there (as drawn, its heights doubled), so on a climb all four wheels
    /// sit on the slope rather than one end in the air and the other in the road.
    static func onSlope(_ road: Road, _ s: Double, _ at: SIMD3<Float>, along: Bool) -> simd_float4x4 {
        let len = road.line.length
        var f = road.line.point(min(s + 2, len)) - road.line.point(max(s - 2, 0))
        guard simd_length(f) > 1e-3 else { return .place(at, yaw: yawFacing(road.line.direction(s) * (along ? 1 : -1))) }
        f = simd_normalize(f) * (along ? 1 : -1)
        let x = simd_normalize(simd_cross(f, SIMD3(0, 1, 0)))
        let y = simd_cross(x, f)
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(-f, 0), SIMD4(at, 1)))
    }

    static func off(_ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), _ side: Float, _ o: Float, along: Float = 0) -> SIMD3<Float> {
        f.p + SIMD3(f.r.x, 0, f.r.y) * (side * o) + SIMD3(f.d.x, 0, f.d.y) * along
    }

    /// Whether the road is in one of the villages the roadside makes up, on a map whose own don't line it: never on a map
    /// of a real place that brings its own buildings.
    static func inVillage(_ w: WorldModel, _ id: Int, _ s: Double) -> Bool {
        if VergeLook.bringsBuildings(w) { return false }
        let shift = Double(w.seed % 997) + Double(id + 1) * 311
        return (s + shift).truncatingRemainder(dividingBy: 2300) < (w.villages.isEmpty ? 420 : 200)
    }

    /// One 2 m step of a warp tunnel: a dark tube round the road with a neon ring every 20 m, and a portal arch
    /// at each end. The road's own neon edges run on through it.
    /// Whether road `road` runs in a warp tunnel's tube at `s`: beside the tunnel's line (not past its ends), running
    /// along it, and clear of every other road. A tunnel ends at a junction (the Neon Quarter's at the Neon Circuit's
    /// start): its tube stops short of the road it meets, and that road isn't in it.
    static func tube(_ w: WorldModel, _ road: Road, _ s: Double) -> (dir: SIMD2<Float>, toEnd: Float)? {
        guard s >= 0, s <= road.line.length else { return nil }
        let f = road.frame(s)
        let x = SIMD2(f.p.x, f.p.z)
        guard let tf = w.tubeFrame(x), abs(simd_dot(tf.dir, f.d)) > 0.8 else { return nil }
        let closed = road.line.count > 2 && simd_distance(road.line.xz[0], road.line.xz[road.line.count - 1]) < 25
        if w.index.otherRoad(x, within: RouteMap.halfWidth + 9, line: road.id, s: Float(s), period: closed ? Float(road.line.length) : nil) != nil {
            return nil
        }
        return tf
    }

    static func warpTunnel(_ ch: inout Chunk, _ road: Road, _ s: Double, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), toEnd: Float) {
        let sides = 14
        let radius: Float = 5.6
        let centreUp: Float = 3.2
        let shell = c(0x16102A)
        if Int(s) % 4 == 0 {
            let g = road.frame(min(s + 4, road.line.length))
            let r0 = SIMD3(f.r.x, 0, f.r.y), r1 = SIMD3(g.r.x, 0, g.r.y)
            let c0 = f.p + SIMD3(0, centreUp, 0), c1 = g.p + SIMD3(0, centreUp, 0)
            let up = SIMD3<Float>(0, 1, 0)
            let first = ch.props.colors.count
            for j in 0..<sides {
                let a0 = Float(j) / Float(sides) * 2 * .pi, a1 = Float(j + 1) / Float(sides) * 2 * .pi
                let p00 = c0 + (r0 * cos(a0) + up * sin(a0)) * radius, p01 = c0 + (r0 * cos(a1) + up * sin(a1)) * radius
                let p10 = c1 + (r1 * cos(a0) + up * sin(a0)) * radius, p11 = c1 + (r1 * cos(a1) + up * sin(a1)) * radius
                // Faces inward: the rider sees the inside of the tube, panelled in two shades.
                let shade = shell * (0.75 + 0.5 * Float(j % 2))
                ch.props.panel(p01, p00, p11, p10, shade)
                // Faint ribs along every other seam, so the tube's speed reads between the rings.
                if j % 2 == 0 {
                    let rib = c(0x3A2C6A, 0.9)
                    let o = (r0 * cos(a0) + up * sin(a0)) * 0.06
                    ch.glow.panel(p00 - o, p10 - o, p00 - o * 2, p10 - o * 2, rib)
                }
            }
            ch.props.cover(from: first)
            // A line of pale lights along the crown, a 2 m strip every 4 m, hung clear of the crown's flat panel (which
            // is 0.14 m in from the tube's own radius: there, the two would flicker).
            let m0 = c0 + up * (radius - 0.3), m1 = (c0 + c1) / 2 + up * (radius - 0.3)
            ch.glow.panel(m0 - r0 * 0.22, m0 + r0 * 0.22, m1 - r0 * 0.22, m1 + r0 * 0.22, c(0xBFC4FF, 1.1))
        }
        if Int(s) % 20 == 0 {
            // A neon ring, alternating cyan and magenta down the tunnel.
            let hue: UInt32 = (Int(s) / 20) % 2 == 0 ? 0x22E4FF : 0xFF2E88
            let col = c(hue, 2.2)
            let r3 = SIMD3(f.r.x, 0, f.r.y), up = SIMD3<Float>(0, 1, 0)
            let centre = f.p + SIMD3(0, centreUp, 0)
            let along = SIMD3(f.d.x, 0, f.d.y) * 0.18
            for j in 0..<sides {
                let a0 = Float(j) / Float(sides) * 2 * .pi, a1 = Float(j + 1) / Float(sides) * 2 * .pi
                let q0 = centre + (r3 * cos(a0) + up * sin(a0)) * (radius - 0.12), q1 = centre + (r3 * cos(a1) + up * sin(a1)) * (radius - 0.12)
                ch.glow.panel(q0 - along, q1 - along, q0 + along, q1 + along, col)
            }
            ch.lamps.append(centre + SIMD3(0, -1.0, 0))
        }
        if toEnd < 1.0 {
            arch(&ch, road, s, color: 0x22E4FF, art: .neon("WARP", "HOLD ON", 0x22E4FF, checker: false))
        }
    }

    /// One 2 m step of an island bridge: a stone viaduct (`viaductStep`, Bridges.swift).
    private static func bridgeSpan(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double,
                                   _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), toEnd: Float, name: String) {
        viaductStep(&ch, w, road, s, f, toEnd: toEnd, name: name)
    }

    private static func roadside(_ w: WorldModel, _ road: Road, _ a: Double, _ b: Double, _ ch: inout Chunk, _ rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        // Walk the chunk in 2 m steps; each biome decides what to put where.
        var s = a
        var lastHouse: [Float: Double] = [-1: -100, 1: -100]
        var lastBuilding: [Float: Double] = [-1: a - 100, 1: a - 100]
        let anchors = villageAnchors(w, road, from: a, to: b)
        let galleries = Galleries(w, road, a, b)
        var signs = Set<String>()
        var lastRocks = a - 2000
        // The map's roadside scenes along this stretch (RoadsideScenes): farms, beaches, sawmills, fuel stops.
        RoadsideScenes.dress(&ch, w, road: road.id, from: a)
        // The town behind the road's own row of blocks, where there is one (Backstreets).
        Backstreets.dress(&ch, w, road: road, from: a, to: b)
        // The made-up blocks' own look, and the ground they stand on, its heights shared by the stretch's (TownBlock).
        let townKit = road.site == nil ? TownBlock.kit(w) : nil
        let quays = townKit == nil ? [] : w.villages.filter { isQuay(w, $0) }.map(\.centre)
        lazy var lotGround = Landmarks.CityBuild.DrawnGround(w)
        // Where other roads meet this one (RoadJunctions): the give-way lines at their mouths, and the pavements' gaps.
        let junctions = RoadJunctions.of(w).marks(road.id)
        for p in junctions.paint where p.s >= a && p.s < b {
            // Laid on the road as its neon edges are (RoadJunctions worked out each dash's corners on the surface).
            let v = p.quad.map { ch.paint.vertex($0, RoadJunctions.paintColour) }
            ch.paint.quad(v[0], v[1], v[2], v[3])
        }
        // Race furniture wins (RaceZones): street life that would reach into its band is built into nothing instead, so
        // the dice fall the same and the rest of the chunk (its crowds too) doesn't move. Says whether it was built.
        let zones = RaceZones.of(w)
        @discardableResult
        func unlessRaced(_ side: Float, inner: Float, along: ClosedRange<Float> = -2...2, _ build: (inout Chunk) -> Void) -> Bool {
            if zones.blocks(road: road.id, s0: s + Double(along.lowerBound), s1: s + Double(along.upperBound), side: side, inner: inner) {
                var nothing = Chunk()
                build(&nothing)
                return false
            }
            // And clear of whatever's already there (`place`).
            return place(&ch, w, zones, build)
        }
        // How far each side's kerbside fence has got (`FenceRun`), its villages' lanes' too.
        var fences = FenceRun()
        var boundaries = FieldBoundaries(w, road, zones, galleries)
        // A real place's own buildings (VergeLook): no cottages of ours between them.
        let invents = !VergeLook.bringsBuildings(w)
        /// A street lamp: a street keeps its lights through the race. Where the race's barriers or boards run along the
        /// kerb, the post stands just behind them; it never stands in an arch, a gate or a banner's post (RaceZones), nor
        /// in anything already there; and the race's crowd stands round it (`crowdZone`).
        func streetLamp(_ side: Float, _ country: Biome) {
            guard let kind = Furniture.book.lamps[country] else { return }
            // Not in a side road's mouth, nor where the kerb stops for another road (RoadJunctions).
            guard junctions.kerbside(side, s - 1, s + 1) else { return }
            guard !zones.blocks(road: road.id, s0: s - 0.4, s1: s + 0.4, side: side, inner: hw + 1.1, only: [.point]) else { return }
            let back: Float = zones.blocks(road: road.id, s0: s - 0.4, s1: s + 0.4, side: side, inner: hw + 1.1, only: [.line]) ? 0.45 : 0
            let f = road.frame(s)
            var trial = Chunk()
            if ch.footprints != nil { trial.footprints = [] }
            // (Its banner hangs over the pavement, where no building of a real city comes out that far.)
            let wall = [Float(0.5), 1.2].contains { o in let q = off(f, side, hw + 1.3 + back + o); return w.city?.buildingsIndex.contains(SIMD2(q.x, q.z)) ?? false }
            lamp(&trial, f, side: side, kind, back: back, banner: !wall && bannersHang(w, road, s, race: .preview(w.course)))
            if RaceZones.enabled {
                guard !trial.solids.contains(where: { ch.standsInSolid($0) }) else { return }
                // In a real city, not in its buildings (the street can be narrower than the road) or its mapped furniture.
                if let site = road.site, let city = site.city {
                    let taken = Landmarks.StreetDetail.occupancy(w, site, city)
                    guard !trial.solids.contains(where: { fp in taken.blocks(fp) || fp.corners.contains { city.buildingsIndex.contains($0) } }) else { return }
                }
            }
            ch.absorb(trial)
        }
        // The chunk's dice, put aside while a step throws its own.
        var kept: SeededRNG?
        while s < b {
            if let dice = kept { rng = dice; kept = nil }
            let f = road.frame(s)
            // A warp tunnel: a tube over the sea between two islands, with nothing of the country inside it. Its arch
            // stands at each end of the tube.
            if let tf = tube(w, road, s) {
                warpTunnel(&ch, road, s, f, toEnd: tube(w, road, s - 2) == nil || tube(w, road, s + 2) == nil ? 0 : max(tf.toEnd, 1))
                tubeShell(&ch, w, road, s, f)
                s += 2
                continue
            }
            // A bridge between islands: deck, parapets and piers down into the sea; nothing else on the span.
            if let bf = span(w, road, s) {
                bridgeSpan(&ch, w, road, s, f, toEnd: bf.toEnd, name: bf.name)
                s += 2
                continue
            }
            // Its stretch over level ground has no deck: the country's own roadside, by the step's own dice, so the
            // rest of the chunk falls as it would with a deck there.
            if bridgeLine(w, road, s) != nil {
                kept = rng
                rng = SeededRNG(seed: UInt64(bitPattern: Int64(road.id + 7)) &* 1_000_003 &+ UInt64(s) &* 104_729 &+ UInt64(w.seed))
            }
            // An avalanche gallery on a mountainside: its roof, wall and columns, and nothing else under it.
            if let hill = galleries.side(s) {
                galleryStep(&ch, w, road, s, f, hill: hill, first: galleries.side(s - 2) == nil, last: galleries.side(s + 2) == nil)
                s += 2
                continue
            }
            // Another road close by (a fork splitting off, a junction, a hairpin's other leg): nothing on this road's
            // roadside here, or its kerbside walls, lamps and crowds would stand on that road.
            if !clear(w, road, s, f.p, 8) {
                s += 2
                continue
            }
            let biome = w.dominant(w.biomeWeights(line: road.id, s: s))
            let yaw = yawFacing(f.d)
            func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &rng) < p }
            // Rocks off the coast, here and there where the road runs by the sea.
            // At most one cluster in each 1.4 km of road (and none in every third), whichever chunk it falls in.
            let rockStretch = Int(s / 1400)
            if Int(s) % 40 == 0, Int(s) % 1400 < 600, s - lastRocks > 1400, biome != .grid, biome != .mars,
               (rockStretch &* 7919 &+ road.id &* 31) % 3 != 0, seaStacks(&ch, w, f, rng: &rng) {
                lastRocks = s
            }
            let sea = seaSide(w, f)
            // A designed village: its own houses, square and furniture, whatever the country round it.
            if biome != .grid, biome != .mars, let hit = w.village(at: SIMD2(f.p.x, f.p.z)) {
                villageStep(&ch, w, road, s, f, village: hit.village, t: hit.t, anchors: anchors, lastHouse: &lastHouse, signs: &signs,
                            fences: &fences, start: a, end: b, rng: &rng)
                // A working quay adds itself to the city's own blocks and pavements; every other village is complete in itself.
                if !isQuay(w, hit.village) {
                    s += 2
                    continue
                }
            }
            let village = biome == .village && inVillage(w, road.id, s)
            switch biome {
            case .city:
                let site = road.site
                let onBridge = site?.onBridge(s) ?? false
                // A park road through open parkland (Richmond Park): grass to the tarmac's edge, and none of the
                // city's pavements, kerbs, lamps, zebra crossings or street life.
                let parkRoad = site?.city?.inParkland(SIMD2(f.p.x, f.p.z)) ?? false
                // A real city's buildings come from its data (CityBuild); the generic blocks are for every other town.
                // Round the harbour the quay is open to the water, and the blocks facing it are warehouses, not towers.
                let harbour = w.village(at: SIMD2(f.p.x, f.p.z)).flatMap { isQuay(w, $0.village) ? $0 : nil }
                for side: Float in [-1, 1] where s >= lastBuilding[side]! && !(site?.hasBuildings ?? false) {
                    let width = Float.random(in: 12...32, using: &rng)
                    let depth = Float.random(in: 14...26, using: &rng)
                    var setback = hw + 4 + Float.random(in: 0...3, using: &rng)
                    // Behind the race furniture's band, where there is one (RaceZones): the street opens up there.
                    setback = max(setback, zones.reach(road: road.id, s0: s, s1: s + Double(width), side: side))
                    let tall = chance(0.14)
                    var height = tall ? Float.random(in: 70...150, using: &rng) : Float.random(in: 12...48, using: &rng)
                    if let harbour {
                        let plot = off(f, side, setback + depth / 2)
                        let shore = w.shoreDistance(SIMD2(plot.x, plot.z), limit: 120)
                        // Nothing on the quay or in the basin; the blocks facing the water are warehouses, not towers.
                        if shore < depth / 2 + 6 || (side == sea && shore < 90) { lastBuilding[side] = s + Double(width); continue }
                        height = min(height, harbour.t < 0.6 ? Float.random(in: 9...22, using: &rng) : Float.random(in: 18...45, using: &rng))
                    }
                    // A town's blocks are lower towards its working quay (the kit's `town.drop`, `town.drop.reach`),
                    // the dice still thrown for their full height, so the street's plan is the same.
                    let full = height
                    if !tall || harbour != nil, let kit = townKit, height > kit.n("town.tower", 60) * 0.25, let away = quays.map({ simd_distance($0, SIMD2(f.p.x, f.p.z)) }).min() {
                        let near = 1 - sstep(0.6, 1, away / max(kit.n("town.drop.reach", 1), 1))
                        height = max(height - kit.n("town.drop") * near, min(height, kit.n("town.tower", 60) * 0.25))
                    }
                    // A block is finished in the chunk that starts it (the next chunk's first block knows nothing of it),
                    // and keeps off a scene's ground.
                    if RaceZones.enabled, s + Double(width) > b - 0.5 { lastBuilding[side] = b; continue }
                    let fc = road.frame(s + Double(width / 2))
                    // Along the Mall the terraces stand back behind the plane trees.
                    let mall = site?.isMall(s) ?? false
                    let centre = off(fc, side, setback + depth / 2 + (mall ? 22 : 0))
                    // A block's far corners can reach across a side road or a fork's other branch, or over the trees and
                    // the parked cars on its pavement.
                    let ring = [(-1, -1), (-1, 0), (-1, 1), (0, 1), (1, 1), (1, 0), (1, -1), (0, -1)].map { (u: Float, v: Float) in
                        centre + SIMD3(fc.d.x, 0, fc.d.y) * (u * width / 2) + SIMD3(fc.r.x, 0, fc.r.y) * (v * depth / 2)
                    }
                    if !clear(w, road, s, centre, max(width, depth) * 0.62) || !ring.allSatisfy({ clear(w, road, s, $0, 3.1) }) {
                        lastBuilding[side] = s + 6
                        continue
                    }
                    if RaceZones.enabled, (RoadsideScenes.blocks(w, SIMD2(centre.x, centre.z), margin: max(width, depth) / 2))
                        || ch.standsInSolid(.box(.town, "building", centre, SIMD3(depth, 30, width), yaw: yawFacing(fc.d))) {
                        lastBuilding[side] = s + 6
                        continue
                    }
                    // Its walls down to the lowest ground along them (as the terrain draws it), its rows of windows fitted
                    // down to the highest: on a slope not in the air at one end, nor a row of windows cut by the ground at
                    // the other.
                    let along3 = SIMD2(fc.d.x, fc.d.y) * (width / 2), across3 = SIMD2(fc.r.x, fc.r.y) * (depth / 2)
                    let c2 = SIMD2(centre.x, centre.z)
                    let lot = lotGround.along([c2 + along3 + across3, c2 + along3 - across3, c2 - along3 - across3, c2 - along3 + across3])
                    let base = SIMD3(centre.x, min(lot.low, groundY(w, centre), fc.p.y) - 0.5, centre.z)
                    let tint = Int.random(in: 0..<6, using: &rng)
                    // On real maps, keep out of the river, the parks and the landmarks, and keep low except near the towers.
                    if let site {
                        if onBridge || site.blocks(w, SIMD2(centre.x, centre.z), along: fc.d, halfAlong: width / 2, halfAcross: depth / 2) {
                            lastBuilding[side] = s + Double(width) + Double.random(in: 1...4, using: &rng)
                            continue
                        }
                        height = mall ? min(height, 24) : site.cap(height, at: SIMD2(centre.x, centre.z))
                    }
                    // A map's own town (villages.json's `town`): its lower blocks washed in its colours, some with a
                    // pitched roof; its towers, and every real city, keep their own colours.
                    let town = site == nil ? HouseStyles.book(w.design)?.town : nil
                    let harbourTown = town.map { full < Float($0.below) } ?? false
                    let washed = harbourTown || (town != nil && townKit.map { height < $0.n("town.tower", 60) - 1 } ?? false)
                    let tints: [UInt32] = washed ? town!.colours
                                        : site == nil ? [0xE8E2D6, 0xC9D6E6, 0xD8B8A8, 0xBFC4CC, 0xF0E6C8, 0xA8B8D0]
                                        : mall ? [0xF2EBDD, 0xEDE4D2, 0xF0E8D8, 0xE8DFCC, 0xF4EEE2, 0xEAE2D0]
                                        : [0xE6DFD0, 0xC9B79A, 0xB4664E, 0xD8CFC0, 0x8E5A44, 0xBFC6CC]
                    let pitched = harbourTown && full < Float(town!.pitchedBelow) && chance(town!.pitched)
                    var block = TownBlock(kit: townKit, ground: lotGround, low: lot.low, high: lot.high, hash: Landmarks.CityBuild.hash(c2), street: true)
                    block.heart = townKit.map { (w.village(at: c2)?.t ?? 1) < $0.n("town.heart") } ?? false
                    if site == nil, let kit = townKit {
                        block.zone = TownPlan.zone(w, SIMD2(fc.p.x, fc.p.z), in: kit.kit)
                        block.slot = { TownPlan.slot(w, $0, count: $1) }
                    }
                    // (A side onto another road round the corner has the corner's shop on it too, and shops after it.)
                    if site == nil, townKit != nil {
                        let line = road.id, at = Float(s) + width / 2, loop: Float? = simd_distance(road.line.xz[0], road.line.xz[road.line.count - 1]) < 25 ? Float(road.line.length) : nil
                        // (Or that ends a row as you come to it, with open ground beside it.)
                        let start = SIMD2(fc.p.x, fc.p.z) - fc.d * (width / 2), row = s - a > 14 ? ch.solids.filter { $0.system == .town && $0.kind == "building" } : nil
                        func ends(_ m: SIMD2<Float>, _ out: SIMD2<Float>) -> Bool {
                            guard let row, simd_dot(out, fc.d) < -0.9, abs(simd_dot(m - start, fc.d)) < 1 else { return false }
                            return ![Float(1), 4, 7, 10].contains { q in row.contains { $0.overlaps(.round(.town, "gap", SIMD3(m.x + out.x * q, base.y, m.y + out.y * q), radius: 1.5, height: 3)) } }
                        }
                        block.corner = { a, b in
                            let l = simd_distance(a, b), d = (b - a) / max(l, 0.01), out = SIMD2(d.y, -d.x), m = (a + b) / 2, reach = hw + 12
                            guard l > 3 else { return false }
                            if ends(m, out) { return true }
                            guard let near = w.index.otherRoad(m, within: reach, line: line, s: at, period: loop) else { return false }
                            return (w.index.otherRoad(m + out * 2, within: reach, line: line, s: at, period: loop) ?? reach) < near - 1
                        }
                    }
                    // Its front on the pavement, where it stands by it.
                    if !onBridge, !parkRoad, setback < hw + 7.5, !mall {
                        let y0 = road.frame(s).p.y, y1 = road.frame(s + Double(width)).p.y
                        let mid = SIMD2(fc.p.x, fc.p.z), rise = (y1 - y0) / width, dir = fc.d
                        block.pavement = { (y0 + y1) / 2 + simd_dot($0 - mid, dir) * rise + pavementHeight }
                    }
                    building(&ch, base: base, width: width, depth: depth, height: height + 0.5, yaw: yawFacing(fc.d),
                             tint: tints[tint], facing: side, pitched: pitched, full: full + 0.5, on: block, rng: &rng)
                    ch.note(.box(.town, "building", base, SIMD3(depth, height + 0.5, width), yaw: yawFacing(fc.d)))
                    lastBuilding[side] = s + Double(width) + Double.random(in: 1...4, using: &rng)
                }
                if !onBridge && !parkRoad {
                    if Int(s) % 30 == 0 {
                        let side: Float = Int(s) % 60 == 0 ? -1 : 1
                        // In a real city, not in its buildings (the street can be narrower than the road), its mapped
                        // furniture, or a landmark's ground (a side street round a cathedral).
                        var room = true
                        if RaceZones.enabled, let site, let city = site.city {
                            let foot = off(f, side, hw + 1.3)
                            let at = SIMD2(foot.x, foot.z)
                            let post = Footprint.box(.street, "lamp", SIMD3(foot.x, f.p.y - 0.3, foot.z), SIMD3(0.22, 7.8, 0.22), yaw: yaw)
                            room = !post.corners.contains(where: { city.buildingsIndex.contains($0) }) && !Landmarks.StreetDetail.occupancy(w, site, city).blocks(post)
                                && !city.inLandmark(at, margin: 1) && !site.placed.contains { $0.rects.contains { $0.contains(at, margin: 1) } }
                        }
                        if room { streetLamp(side, .city) }
                    }
                    // A made-up zebra now and then, where the city's data hasn't its own (London's are mapped:
                    // StreetDetail), and not in a junction.
                    if Int(s) % 280 == 0, road.site?.city == nil, junctions.edge(-1, s) == .solid, junctions.edge(1, s) == .solid,
                       !junctions.lineOff(s - 6), !junctions.lineOff(s + 6) {
                        crossing(&ch, f)
                    }
                    sidewalk(&ch, road, s, min(s + 2, b), junctions)
                    if let site { cityStreet(&ch, w, road, s, f, site, &rng) }
                }
            case .village:
                if village {
                    for side: Float in [-1, 1] where s - lastHouse[side]! > Double.random(in: 13...20, using: &rng) {
                        // Whole in its own chunk (7 m along), clear of the walls the chunks either side run up to its ends.
                        guard s - 4.5 >= a, s + 4.5 <= b else { continue }
                        // Clear of the hay meadow (`hayBales`) and the telegraph poles of the stretch after.
                        roadsideHouse(&ch, w, road, s, "cottage", side: side, out: Float.random(in: 7...11, using: &rng), reach: 7...13, half: 5.8, from: a, to: b,
                                      zones: zones, poles: true, keep: { inHay(road, $0, $1) }, rng: &rng)
                        lastHouse[side] = s
                    }
                    if Int(s) % 34 == 0 {
                        let side: Float = Int(s) % 68 == 0 ? -1 : 1
                        streetLamp(side, .village)
                    }
                    if Int(s) % 52 == 0 { bunting(&ch, w, road, s, f, rng: &rng) }
                    if Int(s) % 2300 == 210 { church(&ch, groundAt(w), f, side: chance(0.5) ? -1 : 1) }
                } else {
                    // The field's boundary on each side: a wall, a fence, a hedge or nothing (FieldWalls.swift).
                    for side: Float in [1, -1] where Int(s) % 4 == 0 {
                        let next = road.frame(s + 4)
                        switch boundaries.kind(s, side) {
                        case .wall?:
                            let ends = boundaries.ends(s, side)
                            unlessRaced(side, inner: hw + 2, along: 0...4) { wall(&$0, w, f, next, side: side, ends: ends) }
                        case .fence?:
                            fences.lay(side, from: s, to: s + 4) { post in
                                unlessRaced(side, inner: hw + 2.4, along: 0...4) { fence(&$0, w, f, next, side: side, startPost: post) }
                            }
                        case .hedge?:
                            unlessRaced(side, inner: hw + 2, along: 0...4) { hedge(&$0, w, f, next, side: side) }
                        case nil: break
                        }
                    }
                    if Int(s) % 50 == 0 { pole(&ch, w, f, road.frame(s + 50), side: -1, from: poleOffset(zones, road.id, s), to: poleOffset(zones, road.id, s + 50)) }
                    if chance(0.004) {
                        let side: Float = chance(0.5) ? -1 : 1
                        if invents {
                            roadsideHouse(&ch, w, road, s, "cottage", side: side, out: Float.random(in: 18...40, using: &rng), reach: 10...40, half: 6.4, from: a, to: b,
                                          zones: zones, poles: true, keep: { inHay(road, $0, $1) }, rng: &rng)
                        }
                    }
                    if chance(0.0012) {
                        let side: Float = chance(0.5) ? -1 : 1
                        let out = hw + Float.random(in: 110...260, using: &rng)
                        if let p = turbineSpot(w, f, side: side, out: out) { turbine(&ch, groundAt(w), p) }
                    }
                    if Int(s) % 2300 == 1500 {
                        let p = off(f, 1, hw + 55)
                        if dry(w, SIMD2(p.x, p.z), shore: 25, above: 4) { windmill(&ch, groundAt(w), p, yaw: yaw) }
                    }
                    if Int(s) % 700 == 350 {
                        // Vines in the Mediterranean country, in a field that could grow them (where its vineyards aren't
                        // planted over their whole ground: `Forests.plantRows`).
                        if invents, Forests.planted(w) == nil, let side = vineyardSide(w, f, preferred: (Int(s / 700) + road.id) % 2 == 0 ? -1 : 1) {
                            unlessRaced(side, inner: hw + 4.7, along: -1...17) { vineyard(&$0, w, line: road.id, s: s, f, side: side, rng: &rng) }
                        }
                    }
                    if Int(s) % 900 == 120 {
                        let side: Float = (Int(s / 900) + road.id) % 2 == 0 ? 1 : -1
                        unlessRaced(side, inner: hw + 13, along: -31...31) { hayBales(&$0, w, f, side: side, rng: &rng) }
                    }
                }
            case .coast:
                // Which side the sea is really on; with no shore near, nothing of the beach's, and the palms and lamps
                // take their side from `seaSide`.
                let shore = shoreSide(w, SIMD2(f.p.x, f.p.z), f.r)
                let sea = shore ?? seaSide(w, f)
                let inland = -sea
                let planted = hasAvenue(w, road, s)     // the map's own rows of palms stand here instead
                for (odds, side, reach, sizes) in [(0.035, inland, Float(6)...14, Float(0.85)...1.25), (0.02, sea, Float(6)...10, Float(0.8)...1.15)] where chance(odds) {
                    let o = hw + Float.random(in: reach, using: &rng)
                    let p = off(f, side, o)
                    let turn = Float.random(in: 0...6.28, using: &rng), scale = Float.random(in: sizes, using: &rng), phase = Float.random(in: 0...7, using: &rng)
                    let base = SIMD3(p.x, groundY(w, p) - 0.2, p.z)
                    // A palm by the water; where the coast's country climbs away from it, one of its own trees.
                    let tree = RoadsideTrees.coastal(w, SIMD2(p.x, p.z), roll: phase / 7)
                    // (Those stay off the seaward side, whose view is the sea, and out of the villages, whose houses reach there.)
                    if tree != .palm, (shore != nil && side == sea) || w.nearVillage(SIMD2(p.x, p.z), margin: 26) { continue }
                    // Nor on a tree's spot: the roadside's own, or the scatter's.
                    let taken = Footprint.round(.country, "palm", base, radius: 0.3, height: 7)
                    if RoadsideTrees.takes(w, taken) || TileBuilder.scatterSpots(w, near: taken.centre, radius: 1.5).contains(where: { simd_distance($0, taken.centre) < 1.5 }) { continue }
                    if planted, tree == .palm { continue }
                    unlessRaced(side, inner: o - 0.5, along: -0.5...0.5) {
                        $0.animated.append(TileBuilder.scattered(tree, .near, PropKit.library), .place(base, yaw: turn, scale: scale), phase: phase)
                        $0.note(.round(.country, tree == .bush ? "bush" : "palm", base, radius: 0.3, height: tree == .bush ? 1.4 : 7))
                    }
                }
                // Marker posts where the ground drops away to the sea.
                if Int(s) % 20 == 0, shore != nil, SeaViews.of(w)?.rule.wall == nil, groundY(w, off(f, sea, hw + 15)) < f.p.y - 3 {
                    let p = off(f, sea, hw + 1.2)
                    unlessRaced(sea, inner: hw + 1.0, along: -0.3...0.3) {
                        $0.props.box(SIMD3(p.x, f.p.y - 0.2, p.z), SIMD3(0.22, 1.1, 0.22), yaw: yaw, c(0xF2F2F2), top: c(0xE0303A))
                        $0.note(.box(.street, "post", SIMD3(p.x, f.p.y - 0.2, p.z), SIMD3(0.22, 1.1, 0.22), yaw: yaw))
                    }
                }
                // Street lamps along the front, within reach of a village or the town.
                if Int(s) % 36 == 0, inhabited(w, road, s) { streetLamp(inland, .coast) }
                if Int(s) % 420 == 0 {
                    // (Each hut clear of any other road and what stands at its kerb: a road that bends round behind the
                    // beach would have a street lamp in one.)
                    unlessRaced(sea, inner: hw + 24, along: -2...35) { huts(&$0, groundAt(w), sea: w.waterLevel, f, side: sea, rng: &rng) { q in onBeach(w, q) && clear(w, road, s, q, 6) } }
                }
                if Int(s) % 560 == 300 { unlessRaced(sea, inner: hw + 7) { beachBoat(&$0, w, f, side: sea, rng: &rng) } }
                if Int(s) % 2900 == 1700, shore != nil, let b = boards(w), let board = b.boards.viewpoints[.coast] {
                    unlessRaced(sea, inner: hw + 2.7, along: -1...3) { viewpoint(&$0, w, f, side: sea, board: board, library: b.library) }
                }
                if chance(0.0009) {
                    let out = hw + Float.random(in: 120...300, using: &rng)
                    if let p = turbineSpot(w, f, side: inland, out: out) { turbine(&ch, groundAt(w), p) }
                }
            case .forest:
                if chance(0.004) {
                    let side: Float = chance(0.5) ? -1 : 1
                    let p = off(f, side, hw + 4)
                    // The pile runs to the road's right of `p`, whichever side it's on.
                    unlessRaced(side, inner: hw + 2.6, along: -3...3) {
                        logs(&$0, SIMD3(p.x, groundY(w, p), p.z), yaw: yaw)
                        let mid = off(f, 1, side * (hw + 4) + 0.45)
                        $0.note(.box(.country, "logs", SIMD3(mid.x, groundY(w, p), mid.z), SIMD3(1.8, 1.6, 5.2), yaw: yaw))
                    }
                }
                if Int(s) % 1500 == 700 { unlessRaced(1, inner: hw + 1.3, along: -0.5...0.5) { warningSign(&$0, f, side: 1) } }
                // A post-and-rail fence on the left, 220 m of it in every 880: a 4 m length every other 2 m step, each
                // meeting the last (`FenceRun`), so it runs on unbroken until something stands in its way.
                if Int(s) % 4 == 0 && (Int(s / 220) + road.id) % 4 == 0 {
                    fences.lay(-1, from: s, to: s + 4) { post in
                        unlessRaced(-1, inner: hw + 2.4, along: 0...4) { fence(&$0, w, f, road.frame(s + 4), side: -1, startPost: post) }
                    }
                }
                if Int(s) % 1100 == 900 {
                    let side: Float = (Int(s / 1100)) % 2 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 4.4) { cairn(&$0, w, f, side: side, rng: &rng) }
                }
                if Int(s) % 2600 == 1300, let b = boards(w), let board = b.boards.viewpoints[.forest] {
                    unlessRaced(1, inner: hw + 2.7, along: -1...3) { viewpoint(&$0, w, f, side: 1, board: board, library: b.library) }
                }
                // The wood's own life: a forester's cabin, a picnic clearing, a hide, a fallen tree, hives at the edge.
                if Int(s) % 1900 == 400 {
                    let side: Float = (Int(s / 1900) + road.id) % 2 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 9, along: -6...10) { forestCabin(&$0, w, f, side: side, rng: &rng) }
                }
                if Int(s) % 1300 == 650 {
                    let side: Float = (Int(s / 1300) + road.id) % 2 == 0 ? 1 : -1
                    let b = boards(w)
                    unlessRaced(side, inner: hw + 3, along: -3...5) { picnicSpot(&$0, w, f, side: side, board: b?.boards.picnics[.forest], library: b?.library ?? "", rng: &rng) }
                }
                if Int(s) % 2200 == 1700 {
                    let side: Float = (Int(s / 2200) + road.id) % 2 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 14) { watchtower(&$0, w, f, side: side) }
                }
                if chance(0.0025) {
                    let side: Float = chance(0.5) ? -1 : 1
                    unlessRaced(side, inner: hw + 1.5, along: -6...6) { fallenTrunk(&$0, w, f, side: side, rng: &rng) }
                }
                if Int(s) % 1700 == 1200 {
                    let side: Float = (Int(s / 1700) + road.id) % 2 == 0 ? 1 : -1
                    unlessRaced(side, inner: hw + 8.6, along: -4...5) { beehives(&$0, w, f, side: side, rng: &rng) }
                }
                if Int(s) % 60 == 30 && (Int(s / 60) + road.id) % 5 == 0 {
                    // A deer at the edge of the trees, looking at the road.
                    let side: Float = chance(0.5) ? -1 : 1
                    let o = hw + Float.random(in: 7...12, using: &rng)
                    let p = off(f, side, o)
                    let turn = yaw + .pi / 2 * side + Float.random(in: -0.4...0.4, using: &rng), scale = Float.random(in: 0.9...1.1, using: &rng)
                    unlessRaced(side, inner: o - 1) {
                        $0.props.append(PropKit.library.mesh(.deer, far: false), .place(SIMD3(p.x, groundY(w, p), p.z), yaw: turn, scale: scale))
                        $0.note(.round(.country, "deer", SIMD3(p.x, groundY(w, p), p.z), radius: 0.8, height: 1.6))
                    }
                }
            case .desert:
                // The walk's steps are 2 m, so a pole every 55 is at a step or half way to the next.
                let post = (s / 55).rounded(.up) * 55
                if post < min(s + 2, b) {
                    pole(&ch, w, road.frame(post), road.frame(post + 55), side: -1, from: poleOffset(zones, road.id, post), to: poleOffset(zones, road.id, post + 55))
                }
                if chance(0.012) {
                    let side: Float = chance(0.5) ? -1 : 1
                    let o = hw + Float.random(in: 6...22, using: &rng)
                    let p = off(f, side, o)
                    let turn = Float.random(in: 0...6.28, using: &rng), scale = Float.random(in: 0.8...1.3, using: &rng)
                    let base = SIMD3(p.x, groundY(w, p) - 0.2, p.z)
                    unlessRaced(side, inner: o - 0.6, along: -0.6...0.6) {
                        $0.props.append(PropKit.library.mesh(.cactus, far: false), .place(base, yaw: turn, scale: scale))
                        $0.note(.round(.country, "cactus", base, radius: 0.45, height: 3))
                    }
                }
                if Int(s) % 3100 == 1200 { motel(&ch, groundAt(w), f, side: 1) }
            case .alpine:
                let snowy = f.p.y > w.snowline - 60
                if snowy && Int(s) % 26 == 0 {
                    let side: Float = Int(s) % 52 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 1.2, along: -0.3...0.3) { snowPole(&$0, f, side: side) }
                }
                // The pastures' fence on the right, 240 m in every 720, as the forest's.
                if !snowy && Int(s) % 4 == 0 && (Int(s / 240) + road.id) % 3 == 0 {
                    fences.lay(1, from: s, to: s + 4) { post in
                        unlessRaced(1, inner: hw + 2.4, along: 0...4) { fence(&$0, w, f, road.frame(s + 4), side: 1, startPost: post) }
                    }
                }
                if chance(0.0028) {
                    let side: Float = chance(0.5) ? -1 : 1
                    roadsideHouse(&ch, w, road, s, snowy ? "chalet-snow" : "chalet", side: side, out: Float.random(in: 12...30, using: &rng), reach: 8...36, half: 7.6,
                                  style: HouseStyles.styles(w).chalets, from: a, to: b, zones: zones, rng: &rng)
                }
                if Int(s) % 800 == 500 {
                    let side: Float = (Int(s / 800)) % 2 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 4.4) { cairn(&$0, w, f, side: side, rng: &rng) }
                }
                if Int(s) % 3300 == 2000, let b = boards(w), let board = b.boards.viewpoints[.alpine] {
                    unlessRaced(1, inner: hw + 2.7, along: -1...3) { viewpoint(&$0, w, f, side: 1, board: board, library: b.library) }
                }
            case .snow:
                if Int(s) % 4 == 0 { snowBank(&ch, f, road.frame(s + 4)) }
                if Int(s) % 24 == 0 {
                    let side: Float = Int(s) % 48 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 1.2, along: -0.3...0.3) { snowPole(&$0, f, side: side) }
                }
                if chance(0.0022) {
                    let side: Float = chance(0.5) ? -1 : 1
                    roadsideHouse(&ch, w, road, s, "chalet-snow", side: side, out: Float.random(in: 14...32, using: &rng), reach: 8...38, half: 7.6,
                                  style: HouseStyles.styles(w).chalets, from: a, to: b, zones: zones, rng: &rng)
                }
            case .grid:
                if Int(s) % 40 == 0 {
                    let side: Float = Int(s) % 80 == 0 ? -1 : 1
                    unlessRaced(side, inner: hw + 0.8, along: -0.4...0.4) { neonPost(&$0, f, side: side, hue: Int(s / 40)) }
                }
                // Light-cycles parked along the kerb, in cyan and orange, now and then a pair.
                if Int(s) % 130 == 60 {
                    let side: Float = Int(s / 130) % 2 == 0 ? -1 : 1
                    let p = off(f, side, hw + 1.9)      // (stood on the ground beside the road, a little under it)
                    let hue: UInt32 = Int(s / 130) % 3 == 0 ? 0xFF8A3D : 0x22E4FF
                    unlessRaced(side, inner: hw + 1.6, along: -1.8...5.2) { ch in
                        lightCycle(&ch, at: SIMD3(p.x, groundY(w, p), p.z), yaw: yaw + .pi * (side < 0 ? 0 : 1), hue: hue)
                        if Int(s / 130) % 4 == 1 {
                            let p2 = off(f, side, hw + 1.9, along: 3.4)
                            lightCycle(&ch, at: SIMD3(p2.x, groundY(w, p2), p2.z), yaw: yaw + .pi * (side < 0 ? 0 : 1), hue: hue == 0x22E4FF ? 0xFF2E88 : 0x22E4FF)
                        }
                    }
                }
                if chance(0.004) {
                    let side: Float = chance(0.5) ? -1 : 1
                    let out = hw + Float.random(in: 60...260, using: &rng)
                    placePyramid(&ch, w, road, s, zones, side: side, out: out, size: Float.random(in: 20...60, using: &rng))
                }
            case .mars:
                if Int(s) % 20 == 0, let light = Outposts.marker(w, road, s) {
                    unlessRaced(light.side, inner: hw + 0.7, along: -0.3...0.3) { markerLight(&$0, f, side: light.side, blue: light.blue) }
                }
                // What people have built out here (Outposts): round the map's base, where it has one, and a lone habitat.
                if Int(s) % 1900 == 600 {
                    _ = chance(0.5) // (an unused draw, so the dice after it fall the same)
                    if let h = Outposts.habitat(w, road, at: s) {
                        place(&ch, w, zones) { habitat(&$0, groundAt(w), road.frame(h.s), side: h.side, floors: h.floors) }
                    }
                }
                if Int(s) % 2300 == 1400 {
                    let side: Float = chance(0.5) ? -1 : 1
                    if Outposts.stands(.solarFarm, w, road, s), clear(w, road, s, off(f, side, hw + 27), 14) {
                        unlessRaced(side, inner: hw + 12, along: -30...30) { solarFarm(&$0, w, f, side: side, rng: &rng) }
                    }
                }
                if Int(s) % 3100 == 300 {
                    let side: Float = chance(0.5) ? -1 : 1
                    if Outposts.stands(.dish, w, road, s) { dish(&ch, groundAt(w), f, side: side) }
                }
                // The rovers: a big one parked off the road at work, a small one further on, both facing up the road.
                if Int(s) % 4200 == 1500 {
                    let side: Float = (Int(s / 4200) + road.id) % 2 == 0 ? -1 : 1
                    let p = off(f, side, hw + 11)
                    // (Its wheels stand each on its own ground.)
                    unlessRaced(side, inner: hw + 9) { marsRover(&$0, at: SIMD3(p.x, groundY(w, p), p.z), yaw: yaw + side * 0.35) { q in groundY(w, q) } }
                }
                if Int(s) % 4200 == 3400 {
                    let side: Float = (Int(s / 4200) + road.id) % 2 == 0 ? 1 : -1
                    let p = off(f, side, hw + 7)
                    if SlopeSeating.level(w, "base:mars-rover-small", at: p, yaw: yaw - side * 0.5) { unlessRaced(side, inner: hw + 6.4) { smallRover(&$0, at: SIMD3(p.x, groundY(w, p), p.z), yaw: yaw - side * 0.5) { q in groundY(w, q) } } }
                }
                if chance(0.0012) {
                    let p = off(f, chance(0.5) ? -1 : 1, hw + Float.random(in: 90...400, using: &rng))
                    ch.spinners.append(Spinner(kind: .dustDevil, position: SIMD3(p.x, groundY(w, p), p.z), yaw: 0))
                }
            }
            s += 2
        }
        // A made-up town's trees, parked cars and quay, round all of that (TownStreets).
        if let townKit { townStreet(&ch, w, road, a, b, kit: townKit, ground: lotGround, junctions: junctions, zones: zones) }
    }

    /// A real city's street life, from its building kit (`city-kit.json`): flags (the kit's `flag`) and plane trees on its
    /// avenue (the landmark book's `avenue`), its buses and cabs (`traffic`) at the kerb, phone boxes (`phone-box`).
    private static func cityStreet(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double,
                                   _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), _ site: Landmarks.Site, _ rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let yaw = yawFacing(f.d)
        let look = site.look
        func free(_ p: SIMD3<Float>) -> Bool {
            let q = SIMD2(p.x, p.z)
            if let city = site.city, city.inLandmark(q, margin: 2) || city.buildingsIndex.contains(q) { return false }
            return !site.placed.contains { pl in pl.rects.contains { $0.contains(q, margin: 2) } }
        }
        // Race furniture wins: nothing of this stands in its band (RaceZones).
        let zones = RaceZones.of(w)
        // Nor in what a real city's data stands on the pavement: its mapped street furniture and its trees.
        let taken = RaceZones.enabled ? site.city.map { Landmarks.StreetDetail.occupancy(w, site, $0) } : nil
        func room(_ fp: Footprint) -> Bool {
            guard let taken else { return true }
            // Its corners out of the buildings too: the real street can be narrower than the road.
            if let city = site.city, fp.corners.contains(where: { city.buildingsIndex.contains($0) }) { return false }
            return !taken.blocks(fp)
        }
        func raced(_ side: Float, _ offset: Float, halfAlong: Float, halfAcross: Float, along: Float = 0) -> Bool {
            zones.blocks(road: road.id, s: s + Double(along), side: side, offset: offset, halfAlong: halfAlong, halfAcross: halfAcross)
        }
        // Nothing parks across a side street's mouth or stands in it (RoadJunctions).
        let junctions = RoadJunctions.of(w).marks(road.id)
        if site.isMall(s) {
            if Int(s) % 18 == 0 {
                for side: Float in [-1, 1] {
                    let p = off(f, side, hw + 2.3)
                    let pole = Footprint.round(.kerbside, "flag", SIMD3(p.x, f.p.y - 0.2, p.z), radius: 0.1, height: 9.6)
                    guard free(p), !raced(side, hw + 2.3, halfAlong: 1.4, halfAcross: 0.2), room(pole) else { continue }
                    ch.note(pole)
                    ch.props.prism(SIMD3(p.x, f.p.y - 0.2, p.z), r0: 0.09, r1: 0.06, height: 9.4, sides: 5, look.c("detail.flagpole"))
                    ch.props.box(SIMD3(p.x, f.p.y + 9.2, p.z), SIMD3(0.22, 0.22, 0.22), yaw: yaw, look.c("detail.flagpole.finial"))
                    look.put("flag", &ch, .place(SIMD3(p.x, f.p.y + 9.0, p.z)), phase: Float(s.truncatingRemainder(dividingBy: 97)) / 97)
                }
            }
            // The Mall's planes, unless the city's data has the real ones.
            if Int(s) % 14 == 8, !(site.city?.treesSurveyed ?? false) {
                for side: Float in [-1, 1] {
                    let o = hw + 7 + Float.random(in: 0...1.5, using: &rng)
                    let p = off(f, side, o)
                    let trunk = Footprint.round(.kerbside, "tree", SIMD3(p.x, groundY(w, p) - 0.2, p.z), radius: 0.45, height: 14)
                    guard free(p), !raced(side, o, halfAlong: 0.5, halfAcross: 0.5), room(trunk) else { continue }
                    ch.note(trunk)
                    Landmarks.planeTree(&ch.animated, SIMD3(p.x, groundY(w, p) - 0.2, p.z), scale: Float.random(in: 2.2...2.7, using: &rng),
                                        near: true, phase: Float.random(in: 0...1, using: &rng))
                }
            }
            return
        }
        // Buses and cabs pulled in at the kerb, clear of the lamps, each a node of its own that's in full only near you
        // (`MapLife.Copies.show`); phone boxes on the pavement.
        if Int(s) % 60 == 30 || Int(s) % 60 == 0 {
            let side: Float = Int(s) % 60 == 30 ? -1 : 1
            let roll = Double.random(in: 0..<1, using: &rng)
            let along = SIMD3(f.d.x, 0, f.d.y)
            // They stand up on the pavement where there's a raised one.
            let kerb = pavementLift(w, road, s)
            // Only on a straight (an 11 m bus on a bend pokes its ends into the lanes) and clear of any other road.
            let straight = simd_dot(road.frame(s - 7).d, road.frame(s + 7).d) > 0.995
            if roll < 0.13 {
                let p = off(f, side, hw + 1.25)
                let bus = Footprint.box(.kerbside, "bus", SIMD3(p.x, f.p.y + kerb, p.z),
                                        SIMD3(look.n("traffic.bus.width"), look.n("traffic.bus.height"), look.n("traffic.bus.length")), yaw: yaw)
                if let model = look.vehicle("bus"), straight && junctions.kerbside(side, s - 7, s + 7) && free(p) && free(p + along * 6) && free(p - along * 6) && clear(w, road, s, p, 6.2)
                    && !raced(side, hw + 1.25, halfAlong: 5.6, halfAcross: 1.3) && room(bus) {
                    ch.moving.append(Chunk.Moving(model: model, transform: onSlope(road, s, SIMD3(p.x, f.p.y + kerb, p.z), along: side < 0)))
                    ch.note(bus)
                }
            } else if roll < 0.3 {
                let p = off(f, side, hw + 0.9)
                let cab = Footprint.box(.kerbside, "cab", SIMD3(p.x, f.p.y + kerb, p.z),
                                        SIMD3(look.n("traffic.cab.width"), look.n("traffic.cab.height"), look.n("traffic.cab.length")), yaw: yaw)
                if let model = look.vehicle("cab"), straight && junctions.kerbside(side, s - 3.5, s + 3.5) && free(p) && clear(w, road, s, p, 2.6) && !raced(side, hw + 0.9, halfAlong: 2.4, halfAcross: 1.0)
                    && room(cab) {
                    ch.moving.append(Chunk.Moving(model: model, transform: onSlope(road, s, SIMD3(p.x, f.p.y + kerb, p.z), along: side < 0)))
                    ch.note(cab)
                }
            }
        }
        if Int(s) % 90 == 46 && Double.random(in: 0..<1, using: &rng) < 0.35 {
            let side: Float = Double.random(in: 0..<1, using: &rng) < 0.5 ? -1 : 1
            for k in 0..<2 {
                let p = off(f, side, hw + 3.4, along: Float(k) * 1.15)
                // Where the city's data has the real phone boxes (StreetDetail), those stand instead.
                let box = Footprint.box(.kerbside, "phoneBox", SIMD3(p.x, f.p.y + 0.16, p.z), SIMD3(0.95, 2.73, 0.95), yaw: yaw)
                if look.parts["phone-box"] != nil, free(p), !(site.city?.phonesSurveyed ?? false), junctions.kerbside(side, s - 1, s + Double(k) * 1.15 + 1),
                   !raced(side, hw + 3.4, halfAlong: 0.5, halfAcross: 0.5, along: Float(k) * 1.15), room(box) {
                    look.put("phone-box", &ch, .place(SIMD3(p.x, f.p.y + 0.16, p.z), yaw: yaw))
                    ch.note(box)
                }
            }
        }
    }

    // MARK: Pieces

    /// `back`: how much further from the kerb the post stands (behind the race's barriers and boards, `streetLamp`).
    static func lamp(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, _ lamp: FurnitureBook.Lamp, back: Float = 0, banner hangs: Bool = true) {
        let out = RouteMap.halfWidth + 1.3 + back
        let foot = off(f, side, out), color = c(lamp.color, lamp.strength)
        let stand = simd_float4x4.place(off(f, side, out - lamp.foot), yaw: yawFacing(f.r * -side))
        guard furnish(&ch, lamp.model, stand) else { return }
        if hangs, let banner = lamp.banner { furnish(&ch, banner, stand) }
        ch.note(.oblong(.street, "lamp", SIMD3(foot.x, f.p.y - 0.3, foot.z), SIMD3(0.22, lamp.up + 0.65, 0.22), yaw: yawFacing(f.d)))
        let light = off(f, side, out - lamp.foot - lamp.out) + SIMD3(0, lamp.up, 0)
        halo(&ch, light, color: color * 0.5, size: 0.55)
        pool(&ch, SIMD3(light.x, f.p.y + 0.06, light.z), radius: 7.5, color: color * 0.07)
        ch.lamps.append(light - SIMD3(0, 0.1, 0))
        ch.smears.append(NightSmear(at: light, colour: c(lamp.color, 2), half: 0.3, pull: 0.6))
    }

    static func halo(_ ch: inout Chunk, _ p: SIMD3<Float>, color: SIMD3<Float>, size: Float) {
        let a = ch.halos.vertex(p, color, uv: SIMD2(0, 0), alpha: size / 10)
        let b = ch.halos.vertex(p, color, uv: SIMD2(1, 0), alpha: size / 10)
        let cc = ch.halos.vertex(p, color, uv: SIMD2(0, 1), alpha: size / 10)
        let d = ch.halos.vertex(p, color, uv: SIMD2(1, 1), alpha: size / 10)
        ch.halos.quad(a, b, cc, d)
    }

    static func pool(_ ch: inout Chunk, _ p: SIMD3<Float>, radius r: Float, color: SIMD3<Float>) {
        let a = ch.pools.vertex(p + SIMD3(-r, 0, -r), color, uv: SIMD2(0, 0))
        let b = ch.pools.vertex(p + SIMD3(r, 0, -r), color, uv: SIMD2(1, 0))
        let cc = ch.pools.vertex(p + SIMD3(-r, 0, r), color, uv: SIMD2(0, 1))
        let d = ch.pools.vertex(p + SIMD3(r, 0, r), color, uv: SIMD2(1, 1))
        ch.pools.quad(a, b, cc, d)
    }

    /// The top of a city pavement above the road; spectators and street furniture stand on it.
    static let pavementHeight: Float = 0.16
    /// How far out from the road's middle it lies, the kerb's face to its back.
    static let pavement: ClosedRange<Float> = (RouteMap.halfWidth + 0.05)...(RouteMap.halfWidth + 4.2)

    /// A city street's pavements from `s0` to `s1`, either side: raised, with a kerb at the road's edge. Where another
    /// road's carriageway or a side street's crosses it (`RoadJunctions`), it's cut along that road's edge, a kerb
    /// along the cut, so the corner is kerbed and the street's tarmac meets the road's. It's part of the road's own mesh, and
    /// the road's shader lays its kerbstones and flags (its kind 5: uv.x 20, plus −1 at the kerb's face to 1 at its back, and
    /// past −1 the face itself; uv.y metres along the road).
    static func sidewalk(_ ch: inout Chunk, _ road: Road, _ s0: Double, _ s1: Double, _ junctions: RoadJunctions.Marks) {
        let stone = WorldShaders.colour(.pavement), band = pavement
        let up = SIMD3<Float>(0, pavementHeight, 0), down = SIMD3<Float>(0, 0.3, 0)
        let base = (s0 / RoadPhotos.repeats).rounded(.down) * RoadPhotos.repeats
        let f0 = road.frame(s0), lie = roadUp(road, s0, across: SIMD3(f0.r.x, 0, f0.r.y))
        /// A corner of it: `u` where across it (above), `s` along the road.
        func corner(_ p: SIMD3<Float>, _ u: Float, _ s: Double) -> UInt32 {
            while ch.road.normals.count < ch.road.positions.count { ch.road.normals.append(SIMD3(0, 1, 0)) }
            while ch.road.uvs2.count < ch.road.positions.count { ch.road.uvs2.append(RoadPictures.noVerge) }
            ch.road.normals.append(lie)
            ch.road.uvs2.append(RoadPictures.noVerge)
            while ch.road.uvs3.count < ch.road.uvs2.count { ch.road.uvs3.append(.zero) }
            return ch.road.vertex(p, stone, uv: SIMD2(20 + u, Float(s - base)))
        }
        /// A kerb's face, down from the pavement's edge from `p` to `q`, `a` and `b` metres along (across the road, the
        /// stones are counted from its start).
        func kerb(_ p: SIMD3<Float>, _ q: SIMD3<Float>, _ a: Double, _ b: Double) {
            let b = abs(b - a) < 1e-3 ? a + Double(simd_distance(p, q)) : b
            ch.road.quad(corner(p - down, -1.08, a), corner(p, -1.02, a), corner(q - down, -1.08, b), corner(q, -1.02, b))
        }
        for side: Float in [-1, 1] {
            func at(_ s: Double, _ o: Float) -> SIMD3<Float> { off(road.frame(s), side, o) + up }
            // Rows across it: its two ends where it's whole, and every half metre where something cuts it.
            var rows = junctions.pavementRows(side, s0, s1)
            if rows.isEmpty { rows = [(s0, [band]), (s1, [band])] }
            if rows[0].s > s0 + 1e-6 { rows.insert((s0, [band]), at: 0) }
            if rows[rows.count - 1].s < s1 - 1e-6 { rows.append((s1, [band])) }
            for (a, b) in zip(rows, rows.dropFirst()) where b.s - a.s > 1e-3 {
                // Each stretch of pavement left in one row, with the one it overlaps most in the next.
                var used = Set<Int>()
                for ia in a.kept {
                    let match = b.kept.indices.filter { !used.contains($0) }.max { x, y in
                        overlap(ia, b.kept[x]) < overlap(ia, b.kept[y])
                    }
                    guard let m = match, overlap(ia, b.kept[m]) > -0.5 else {
                        kerb(at(a.s, ia.upperBound), at(a.s, ia.lowerBound), a.s, a.s)   // it ends here: a kerb across its end
                        continue
                    }
                    used.insert(m)
                    let ib = b.kept[m]
                    func top(_ s: Double, _ o: Float) -> UInt32 { corner(at(s, o), (o - band.lowerBound) / (band.upperBound - band.lowerBound) * 2 - 1, s) }
                    ch.road.quad(top(a.s, ia.lowerBound), top(a.s, ia.upperBound), top(b.s, ib.lowerBound), top(b.s, ib.upperBound))
                    // Its inner edge is a kerb, at the road's edge or along a cut; its back only where it's cut.
                    kerb(at(a.s, ia.lowerBound), at(b.s, ib.lowerBound), a.s, b.s)
                    if ia.upperBound < band.upperBound - 0.02 || ib.upperBound < band.upperBound - 0.02 {
                        kerb(at(b.s, ib.upperBound), at(a.s, ia.upperBound), b.s, a.s)
                    }
                }
                for (k, ib) in b.kept.enumerated() where !used.contains(k) { kerb(at(b.s, ib.lowerBound), at(b.s, ib.upperBound), b.s, b.s) }
            }
        }
    }

    /// How much two stretches across the pavement overlap (negative: how far apart they are).
    private static func overlap(_ a: ClosedRange<Float>, _ b: ClosedRange<Float>) -> Float {
        min(a.upperBound, b.upperBound) - max(a.lowerBound, b.lowerBound)
    }

    private static func crossing(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>)) {
        let hw = RouteMap.halfWidth
        let lift = SIMD3<Float>(0, 0.04, 0)
        var x: Float = -hw + 0.8
        while x < hw - 0.8 {
            let p0 = off(f, 1, x, along: -1.6) + lift, p1 = off(f, 1, x + 0.55, along: -1.6) + lift
            let p2 = off(f, 1, x, along: 1.6) + lift, p3 = off(f, 1, x + 0.55, along: 1.6) + lift
            ch.props.panel(p0, p1, p2, p3, RoadJunctions.paintColour)
            x += 1.1
        }
    }

    /// A city block: its walls in rows of windows or a facade down to the ground they stand on (`TownBlock`); a flat roof
    /// with plant and the odd billboard, or (`pitched`, the harbour's lower blocks) a hipped roof of terracotta.
    static func building(_ ch: inout Chunk, base: SIMD3<Float>, width: Float, depth: Float, height: Float, yaw: Float,
                                 tint: UInt32, facing side: Float, pitched: Bool = false, full: Float? = nil, on block: TownBlock, rng: inout SeededRNG) {
        let cs = cos(yaw), sn = sin(yaw)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        let dice = (Int.random(in: 0..<16, using: &rng), Int.random(in: 0..<16, using: &rng))
        let made = block.walls(&ch, base: base, width: width, depth: depth, height: height, yaw: yaw, tint: c(tint), facing: side, pitched: pitched, dice: dice)
        // Its roof's half depth and half width (a tower's top may be set in).
        let hx = made.half.x, hz = made.half.y
        if pitched {
            let tile = c([0xB4613F, 0xA9573A, 0xBF6D48][Int.random(in: 0..<3, using: &rng)])
            let uv = BuildMat.uv(wall: .render, roof: .pantile, seed: Float.random(in: 0..<1, using: &rng))
            ch.props.box(base + SIMD3(0, height - 0.1, 0), SIMD3(depth + 0.9, 0.2, width + 0.9), yaw: yaw, tile * 0.75, uv: uv)
            ch.props.hipRoof(base + SIMD3(0, height + 0.08, 0), width: depth, depth: width, rise: min(depth, width) * 0.17, yaw: yaw, overhang: 0.45, tile, uv: uv)
            return
        }
        // Roof with a parapet, plant and maybe an aerial with a red warning light.
        // (A front of the kit's has an edge in its own colour, and its own things on the roof.)
        let own = made.front == nil ? nil : block.kit
        ch.props.box(base + SIMD3(0, height, 0), SIMD3(hx * 2 + 0.4, 0.6, hz * 2 + 0.4), yaw: yaw, own == nil ? c(0x5A5C64) : made.colour * 0.92, top: own?.c("town.roof") ?? c(0x6E7078))
        let topped = block.roof(&ch, made, base: base, height: height, yaw: yaw, facing: side)
        if Double.random(in: 0..<1, using: &rng) < 0.6 {
            let at = p(Float.random(in: -hx * 0.5...hx * 0.5, using: &rng), height + 0.6, Float.random(in: -hz * 0.5...hz * 0.5, using: &rng))
            if !topped { ch.props.box(at, SIMD3(3, 1.6, 2.4), yaw: yaw, c(0x8A8C94)) }
        }
        if height > 60, made.mast {
            let top = base + SIMD3(0, height + 0.6, 0)
            ch.props.beam(top, top + SIMD3(0, 12, 0), width: 0.3, c(0x9A9CA4))
            halo(&ch, top + SIMD3(0, 12.2, 0), color: c(0xFF2030, 2), size: 1.4)
        }
        // A neon sign over the shop front facing the road: in a town with a kit, on some of its shop fronts' fascias.
        let lights: Double = 0.45
        let lit = Double.random(in: 0..<1, using: &rng) < lights
        let anyRow = lit ? Float(Int.random(in: 0..<RetroTextures.neonRows, using: &rng)) : 0
        // (In a zone, the sign of the shop it's over.)
        let row = made.neon.map { Float($0) } ?? anyRow
        let wears = block.zone != nil ? made.neon != nil : block.kit.map { made.sign != nil && Double(block.share(7)) * lights < Double($0.n("town.signs")) } ?? true
        if lit || block.zone != nil, wears {
            let w: Float = made.sign?.width ?? min(width * 0.6, 8), h: Float = w / 4
            let y0: Float = made.sign.map { $0.y - base.y } ?? 4.2, z = made.sign?.z ?? 0
            let deep: Float = made.sign == nil ? 0.25 : 0.12
            if let sign = made.sign { block.board(&ch, sign, base: base, front: -side * hx, side: side, yaw: yaw, deep: deep) }
            let face = -side * (hx + deep + (made.sign == nil ? 0 : 0.03))
            let a = p(face, y0, z - w / 2), b = p(face, y0, z + w / 2), cc = p(face, y0 + h, z - w / 2), d = p(face, y0 + h, z + w / 2)
            let v0 = row / Float(RetroTextures.neonRows), v1 = (row + 1) / Float(RetroTextures.neonRows)
            let col = SIMD3<Float>(repeating: 1.6)
            if side > 0 {
                ch.neon.panel(a, b, cc, d, col, uv: (SIMD2(0, v1), SIMD2(1, v1), SIMD2(0, v0), SIMD2(1, v0)))
            } else {
                ch.neon.panel(b, a, d, cc, col, uv: (SIMD2(0, v1), SIMD2(1, v1), SIMD2(0, v0), SIMD2(1, v0)))
            }
            // Its light on the wall round it and the pavement under it, in a town whose kit says how strong.
            let hues = block.kit?.palette("town.sign.light") ?? []
            if let kit = block.kit, let hue = hues.isEmpty ? nil : hues[Int(row) % hues.count].first {
                var foot = p(-side * (hx + 1.8), 0, z)
                foot.y = block.pavement?(SIMD2(foot.x, foot.z)) ?? base.y
                let mid = p(face - side * 0.04, y0 + h / 2, z) - p(face, y0, z)
                signLight(&ch, wall: (a + mid, b + mid), foot: foot, c(kit.hex(hue)), kit.n("town.sign.glow", 1), paved: block.pavement != nil)
            }
        }
        // Billboards on some roofs.
        if Double.random(in: 0..<1, using: &rng) < 0.12 && (full ?? height) < 50 {
            let row = Float(Int.random(in: 0..<RetroTextures.sponsorRows, using: &rng))
            if topped { return }
            let face = -side * (hx * 0.3)
            let w: Float = min(width * 0.9, 14), h = w / 8 * 1.6
            let y0 = height + 2.5
            for z in [-w / 2 + 0.5, w / 2 - 0.5] { ch.props.beam(p(face + side * 0.4, height, z), p(face + side * 0.4, y0, z), width: 0.25, c(0x55575E)) }
            let a = p(face, y0, -w / 2), b = p(face, y0, w / 2), cc = p(face, y0 + h, -w / 2), d = p(face, y0 + h, w / 2)
            let v0 = row / Float(RetroTextures.sponsorRows), v1 = (row + 1) / Float(RetroTextures.sponsorRows)
            if side > 0 {
                ch.boards.panel(a, b, cc, d, .one, uv: (SIMD2(0, v1), SIMD2(1, v1), SIMD2(0, v0), SIMD2(1, v0)))
            } else {
                ch.boards.panel(b, a, d, cc, .one, uv: (SIMD2(0, v1), SIMD2(1, v1), SIMD2(0, v0), SIMD2(1, v0)))
            }
        }
    }

    static func church(_ ch: inout Chunk, _ ground: GroundAt, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) {
        let hw = RouteMap.halfWidth
        let p = off(f, side, hw + 24)
        // A stone chapel with its bell-cote at the back (base:country-church, adapted from a scan: Tools/models/adapted.json),
        // along the road, sunk half a metre so its footings meet the ground.
        putModel(&ch, "base:country-church", SIMD3(p.x, ground(p) - 0.5, p.z), yaw: yawFacing(f.d))
    }

    /// A base model copied into the chunk as the roadside's scenes copy theirs (its projected textures with it), standing
    /// level on `at`, its tints in `tints`' colours; `except` leaves out a part (a windmill's sails, which turn as a
    /// spinner of their own).
    static func putModel(_ ch: inout Chunk, _ ref: String, _ at: SIMD3<Float>, yaw: Float, tints: [String: SIMD3<Float>] = [:],
                         except: String? = nil) {
        guard var model = ModelLibrary.model(ref) else { return }
        if let except { model.parts.removeAll { $0.name == except } }
        RoadsideScenes.put(&ch, model, .place(at, yaw: yaw), tints: tints, ground: { _, _ in at.y })
    }

    /// A length of post-and-rail fence along the kerb, from the road's frame `f0` to `f1`: two rails on a post at each
    /// end, following the ground. A run of them is laid end to end (`FenceRun`), and a length that carries on from the
    /// last leaves out its first post (`startPost` false), since the last one's stands there: one post at each join,
    /// and a run's last length (or one the race's furniture cuts short) ends on a post, not on two rails in the air.
    static func fence(_ ch: inout Chunk, _ w: WorldModel, _ f0: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), _ f1: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float,
                      startPost: Bool = true) {
        let hw = RouteMap.halfWidth
        let a = off(f0, side, hw + 2.6), b = off(f1, side, hw + 2.6)
        let ya = groundY(w, a), yb = groundY(w, b)
        // (Its first post is at the model's far end on the right, where a length is turned round.)
        furnish(&ch, "base:post-rail-fence", length(SIMD3(a.x, ya, a.z), SIMD3(b.x, yb, b.z), across: f0.r, side: side, long: 4),
                without: startPost ? nil : side > 0 ? "post-b" : "post-a", row: true)
        ch.note(.run(.street, "fence", from: SIMD2(a.x, a.z), to: SIMD2(b.x, b.z), thick: 0.16, y0: min(ya, yb) - 0.2, y1: max(ya, yb) + 1.2))
    }

    /// How far each side's kerbside fence has got, as the roadside's walk lays it a length at a time (`fence`): a
    /// length that starts where the last one built on its side ended carries the run on, and shares that one's post.
    struct FenceRun {
        private var ends: [Float: Double] = [:]

        /// Lays a length on `side` from `s0` to `s1` along the road with `build`, which is told whether to stand a post
        /// at the length's start (only where it starts a run) and says whether it built the length.
        mutating func lay(_ side: Float, from s0: Double, to s1: Double, _ build: (_ startPost: Bool) -> Bool) {
            let carries = ends[side].map { abs($0 - s0) < 0.01 } ?? false
            if build(!carries) { ends[side] = s1 }
        }
    }

    /// Whether anyone standing at `p` would be in one of a real city's buildings, by their shoulders as well as their middle.
    static func inBuilding(_ city: CityWorld, _ p: SIMD2<Float>) -> Bool {
        [SIMD2<Float>(0, 0), SIMD2(0.3, 0), SIMD2(-0.3, 0), SIMD2(0, 0.3), SIMD2(0, -0.3)].contains { city.buildingsIndex.contains(p + $0) }
    }

    /// How far out a telegraph pole stands (they're every 50 m on the left, 55 in the desert): hw + 5, or behind the
    /// race furniture's band where there is one (RaceZones). The next pole's the same function, so the wires meet it.
    static func poleOffset(_ zones: RaceZones, _ road: Int, _ s: Double) -> Float {
        max(RouteMap.halfWidth + 5, zones.reach(road: road, s0: s - 0.3, s1: s + 0.3, side: -1) + 0.3)
    }

    /// Whether something at `p` reaching `r` round it would stand on a telegraph pole of `road` (poles every `period`
    /// metres), anywhere within `reach` of `s` along it.
    static func onPole(_ zones: RaceZones, _ road: Road, period: Double, near s: Double, reach: Double, _ p: SIMD2<Float>, _ r: Float) -> Bool {
        var sp = ((s - reach) / period).rounded(.up) * period
        while sp <= s + reach {
            if sp >= 0, sp <= road.line.length {
                let q = off(road.frame(sp), -1, poleOffset(zones, road.id, sp))
                if simd_distance(SIMD2(q.x, q.z), p) < r + 0.3 { return true }
            }
            sp += period
        }
        return false
    }

    /// Whether something at `p`, reaching `r` round it, would stand on another road's telegraph poles (or on this road's
    /// further along, a hairpin's other leg): where two roads run close, one's deep plots reach the other's poles. A
    /// road puts them up every 50 m on its left (55 in the desert), out in the country and at a village's edge, never
    /// in its core or inner streets.
    static func onOtherPoles(_ w: WorldModel, _ zones: RaceZones, _ road: Road, s: Double, _ p: SIMD2<Float>, _ r: Float) -> Bool {
        let reach = r + RouteMap.halfWidth + 6
        guard let hit = w.index.otherRoadHit(p, within: reach, line: road.id, s: Float(s)),
              let other = hit.line == road.id ? road : Self.road(w, line: hit.line) else { return false }
        for period in [50.0, 55.0] {
            var sp = ((Double(hit.s) - Double(reach)) / period).rounded(.up) * period
            while sp <= Double(hit.s) + Double(reach) {
                if sp >= 0, sp <= other.line.length {
                    let f = other.frame(sp)
                    let inStreets = w.village(at: SIMD2(f.p.x, f.p.z)).map { $0.t < 0.75 } ?? false
                    let q = off(f, -1, poleOffset(zones, other.id, sp))
                    if !inStreets, simd_distance(SIMD2(q.x, q.z), p) < r + 0.3 { return true }
                }
                sp += period
            }
        }
        return false
    }

    static func pole(_ ch: inout Chunk, _ w: WorldModel, _ f0: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), _ f1: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float,
                     from o0: Float = RouteMap.halfWidth + 5, to o1: Float = RouteMap.halfWidth + 5) {
        let hw = RouteMap.halfWidth
        let a = off(f0, side, o0), b = off(f1, side, o1)
        // Not on another road (this one is hw + 5 away, beyond the search), nor (with the rules on) by one, where
        // another road's houses stand: and the wires only run on to a pole that stands.
        // Nor on ground the map keeps clear for something of its own, nor in a roadside scene set down from a road that
        // runs along this one the other way (the scenes know their own road's poles: `RoadsideScenes`).
        guard w.index.nearest(SIMD2(a.x, a.z), within: hw + 0.6) == nil else { return }
        let placed = MapPlacements.plan(w)
        func byAnother(_ q: SIMD3<Float>, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>)) -> Bool {
            if placed.clears(SIMD2(q.x, q.z)) || RoadsideScenes.blocks(w, SIMD2(q.x, q.z), margin: 0.2) { return true }
            guard RaceZones.enabled, let hit = w.index.nearest(SIMD2(f.p.x, f.p.z), within: 1) else { return false }
            return w.index.otherRoad(SIMD2(q.x, q.z), within: hw + 17, line: hit.line, s: hit.s) != nil
        }
        guard !byAnother(a, f0) else { return }
        let wires = !byAnother(b, f1)
        let ya = groundY(w, a), yb = groundY(w, b)
        // (Its arm across the road's line, the wires' tops on its insulators.)
        furnish(&ch, "base:telegraph-pole", upright(SIMD3(a.x, ya, a.z), out: f0.r * side))
        ch.note(.round(.street, "pole", SIMD3(a.x, ya - 0.3, a.z), radius: 0.16, height: 8.3))
        let r3 = SIMD3(f0.r.x, 0, f0.r.y)
        // Two sagging wires to the next pole.
        for o: Float in [-0.75, 0.75] where wires {
            wire(&ch.wires, (0...8).map { k in
                let t = Float(k) / 8
                var q = a + (b - a) * t + r3 * o
                q.y = ya + (yb - ya) * t + 7.45 - sin(t * .pi) * 0.7
                return q
            }, c(0x1A1A20))
        }
    }

    /// Bunting across the road at `s`, on a slim pole either side; none where a pole would stand in the race's furniture
    /// or in anything already there (its dice still fall).
    static func bunting(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth, zones = RaceZones.of(w)
        let poles = [Float(-1), 1].map { side -> Footprint in
            let p = off(f, side, hw + 1.5)
            return .round(.street, "post", SIMD3(p.x, min(groundY(w, p), f.p.y) - 0.3, p.z), radius: 0.06, height: 6.1)
        }
        let room = roomFor(poles, in: ch, w, zones) && [Float(-1), 1].allSatisfy { !zones.blocks(road: road.id, s0: s - 0.3, s1: s + 0.3, side: $0, inner: hw + 1.3) }
        guard room else {
            var nothing = Chunk()
            bunting(&nothing, f, rng: &rng)
            return
        }
        bunting(&ch, f, poles: poles, rng: &rng)
        for p in poles { ch.note(p) }
    }

    /// A wire through `points`: a ribbon with no width, two corners at each point (uv.x its side) and the way it runs in
    /// their normals, for the shader to give it a width and turn it to the camera (`WorldShaders.wireShape`).
    static func wire(_ m: inout MeshData, _ points: [SIMD3<Float>], _ colour: SIMD3<Float>) {
        guard points.count > 1 else { return }
        var last: (UInt32, UInt32)?
        for (i, p) in points.enumerated() {
            let along = simd_normalize(points[min(i + 1, points.count - 1)] - points[max(i - 1, 0)])
            m.normals.append(along)
            let l = m.vertex(p, colour, uv: SIMD2(-1, 0))
            m.normals.append(along)
            let r = m.vertex(p, colour, uv: SIMD2(1, 0))
            if let (pl, pr) = last { m.quad(pl, pr, l, r) }
            last = (l, r)
        }
    }

    /// The bunting itself: a string that sags across the road from 5.6 m up either side with pennants along it, 1.5 m out from
    /// the road's edges, and the `poles` it's tied to, if it has its own.
    static func bunting(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), poles: [Footprint] = [], rng: inout SeededRNG) {
        let phase = Float.random(in: 0...1, using: &rng)
        guard let ref = Furniture.book.bunting, furnish(&ch, ref, .place(f.p, yaw: yawFacing(-f.d)), phase: phase) else { return }
        for p in poles { ch.props.beam(SIMD3(p.centre.x, p.y0, p.centre.y), SIMD3(p.centre.x, p.y1, p.centre.y), width: 2 * p.half.x, c(0xEEEEEE)) }
    }

    static func huts(_ ch: inout Chunk, _ ground: GroundAt, sea: Float?, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG,
                     keep: (SIMD3<Float>) -> Bool = { _ in true }) {
        let hw = RouteMap.halfWidth
        let colors: [UInt32] = [0xFF6F91, 0x5BD1F0, 0xFFE07A, 0x8EE07A, 0xFFFFFF, 0xC59BFF]
        for k in 0..<Int.random(in: 3...6, using: &rng) {
            let p = off(f, side, hw + 29 + Float(k % 2) * 3, along: Float(k) * 6.5)
            let y = ground(p)
            guard let wl = sea, y > wl + 0.6 else { continue }
            let col = c(colors[Int.random(in: 0..<colors.count, using: &rng)])
            guard keep(p) else { continue }
            // A painted hut with its deck (base:beach-hut, Tools/models/adapted.json), its doors to the sea.
            let yaw = yawFacing(SIMD2(f.r.x, f.r.y) * side)
            putModel(&ch, "base:beach-hut", SIMD3(p.x, y - 0.15, p.z), yaw: yaw, tints: ["paint": col])
            ch.note(.box(.country, "hut", SIMD3(p.x, y - 0.2, p.z), SIMD3(4.2, 3.8, 8.3), yaw: yaw))
        }
    }

    /// A pile of logs (base:log-pile) lying along the way `yaw` faces, to the right of `p`.
    static func logs(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float) {
        let across = SIMD3(cos(yaw), 0, -sin(yaw))
        furnish(&ch, "base:log-pile", .place(p + across * 0.45, yaw: yaw + .pi / 2))
    }

    /// A warning sign, its face (the model's +x) to the riders coming.
    static func warningSign(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) {
        let p = off(f, side, RouteMap.halfWidth + 2)
        guard let ref = Furniture.book.warning, furnish(&ch, ref, .place(p, yaw: atan2(f.d.y, -f.d.x))) else { return }
        ch.note(.oblong(.street, "sign", SIMD3(p.x, f.p.y - 0.2, p.z), SIMD3(0.1, 3.4, 0.1), yaw: yawFacing(f.d)))
        ch.note(.oblong(.street, "sign", SIMD3(p.x, f.p.y + 2.2, p.z), SIMD3(1.2, 1.0, 0.1), yaw: yawFacing(f.d)))
    }

    static func motel(_ ch: inout Chunk, _ ground: GroundAt, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) {
        let hw = RouteMap.halfWidth
        let p = off(f, side, hw + 26)
        // A 1950s roadside motel with its sign (base:motel, Tools/models/adapted.json), its front and sign to the road.
        putModel(&ch, "base:motel", SIMD3(p.x, ground(p) - 0.3, p.z), yaw: yawFacing(SIMD2(f.r.x, f.r.y) * -side))
    }

    static func snowPole(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) {
        let hw = RouteMap.halfWidth
        let p = off(f, side, hw + 1.4)
        ch.note(.box(.street, "post", SIMD3(p.x, f.p.y - 0.2, p.z), SIMD3(0.14, 2.4, 0.14), yaw: yawFacing(f.d)))
        furnish(&ch, "base:snow-pole", .place(SIMD3(p.x, f.p.y, p.z), yaw: yawFacing(f.d)))
    }

    private static func snowBank(_ ch: inout Chunk, _ f0: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), _ f1: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>)) {
        let hw = RouteMap.halfWidth
        let snow = c(0xF2F6FB), shade = c(0xD8E4F2)
        for side: Float in [-1, 1] {
            let a0 = off(f0, side, hw + 0.3), a1 = off(f1, side, hw + 0.3)
            let t0 = off(f0, side, hw + 1.1) + SIMD3(0, 0.75, 0), t1 = off(f1, side, hw + 1.1) + SIMD3(0, 0.75, 0)
            let b0 = off(f0, side, hw + 2.4) - SIMD3(0, 0.2, 0), b1 = off(f1, side, hw + 2.4) - SIMD3(0, 0.2, 0)
            ch.props.panel(a0, t0, a1, t1, shade)
            ch.props.panel(t0, b0, t1, b1, snow)
        }
    }

    static func neonPost(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, hue: Int) {
        let hw = RouteMap.halfWidth
        let p = off(f, side, hw + 1.0)
        ch.note(.box(.street, "post", SIMD3(p.x, f.p.y, p.z), SIMD3(0.16, 3.5, 0.16), yaw: yawFacing(f.d)))
        let col = c(hue % 2 == 0 ? 0xFF2E88 : 0x22E4FF, 1.6)
        guard furnish(&ch, hue % 2 == 0 ? "base:neon-post" : "base:neon-post-cyan", .place(SIMD3(p.x, f.p.y, p.z), yaw: yawFacing(f.d))) else { return }
        halo(&ch, SIMD3(p.x, f.p.y + 3.5, p.z), color: col * 0.4, size: 0.9)
        ch.smears.append(NightSmear(at: SIMD3(p.x, f.p.y + 2, p.z), colour: col, half: 0.2, pull: 0.6))
    }

    /// A pyramid of light (base:neon-pyramid, 40 m a side, seated a metre into the ground), `s` metres a side on `base`.
    static func pyramid(_ ch: inout Chunk, _ base: SIMD3<Float>, size s: Float, yaw: Float) {
        let k = s / 40
        furnish(&ch, "base:neon-pyramid", .place(base + SIMD3(0, k, 0), yaw: yaw, scale: k))
    }

    static func turbine(_ ch: inout Chunk, _ ground: GroundAt, _ p: SIMD3<Float>) {
        // A wind turbine (base:wind-turbine, Tools/models/adapted.json) without its rotor, which turns about its hub as a
        // spinner (RideSceneView.spinner draws the file's rotor there), every one facing the same wind.
        let base = SIMD3(p.x, ground(p) - 0.5, p.z), yaw: Float = 0.6
        putModel(&ch, "base:wind-turbine", base, yaw: yaw, except: "rotor")
        let hub = ModelLibrary.model("base:wind-turbine")?.part("rotor")?.pivot ?? SIMD3(-0.2886, 42.3935, -2.7077)
        let at = simd_float4x4.place(base, yaw: yaw) * SIMD4(hub, 1)
        ch.spinners.append(Spinner(kind: .turbine, position: SIMD3(at.x, at.y, at.z), yaw: yaw))
        // Its warning light, on the nacelle over the tower.
        halo(&ch, SIMD3(p.x, at.y + 2, p.z), color: c(0xFF2030, 1.5), size: 1.2)
    }

    static func windmill(_ ch: inout Chunk, _ ground: GroundAt, _ p: SIMD3<Float>, yaw: Float) {
        // A tower mill (base:country-windmill, Tools/models/adapted.json) without its sails, which turn about their hub
        // as a spinner (RideSceneView.spinner draws the file's sails there).
        let base = SIMD3(p.x, ground(p) - 0.5, p.z)
        putModel(&ch, "base:country-windmill", base, yaw: yaw, except: "sails")
        let hub = ModelLibrary.model("base:country-windmill")?.part("sails")?.pivot ?? SIMD3(0, 13.5, -3.6)
        let at = simd_float4x4.place(base, yaw: yaw) * SIMD4(hub, 1)
        ch.spinners.append(Spinner(kind: .windmill, position: SIMD3(at.x, at.y, at.z), yaw: yaw))
    }

    // MARK: Mars

    /// A marker light at the road's edge, blue or amber (its cap half as bright as a lamp: a reflector by day; the glow more
    /// than doubles after dark).
    static func markerLight(_ ch: inout Chunk, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, blue: Bool) {
        let hw = RouteMap.halfWidth
        let p = off(f, side, hw + 0.9)
        ch.note(.box(.street, "post", SIMD3(p.x, f.p.y - 0.2, p.z), SIMD3(0.26, 0.9, 0.26), yaw: yawFacing(f.d)))
        guard furnish(&ch, blue ? "base:marker-light" : "base:marker-light-amber", .place(SIMD3(p.x, f.p.y, p.z), yaw: yawFacing(f.d))) else { return }
        halo(&ch, SIMD3(p.x, f.p.y + 0.62, p.z), color: (blue ? c(0x4AB8FF, 1.8) : c(0xFF8A3D, 1.8)) * 0.35, size: 0.5)
    }

    /// Where a habitat's two domes stand beside the road at `f`: the big one (9 m) and the small one (6 m).
    static func habitatDomes(_ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) -> (SIMD3<Float>, SIMD3<Float>) {
        let p = off(f, side, RouteMap.halfWidth + 34)
        return (p, p + SIMD3(f.d.x, 0, f.d.y) * 22 + SIMD3(f.r.x, 0, f.r.y) * side * 6)
    }

    /// A habitat (base:mars-habitat, and its mirror image for the road's right): two domes joined by a tunnel, an airlock
    /// towards the road, a mast with its flag, and crates each on their own ground. `floors`: the lowest ground under each
    /// dome (`Outposts.habitat`); without them, the ground at their middles. It stands on the higher of the two, its
    /// footings reaching down to the lower.
    static func habitat(_ ch: inout Chunk, _ ground: @escaping GroundAt, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, floors: (Float, Float)? = nil) {
        let (p, p2) = habitatDomes(f, side: side)
        let y = max(floors?.0 ?? ground(p) - 0.3, floors?.1 ?? ground(p2) - 0.3) + 0.3
        let d3 = SIMD3(f.d.x, 0, f.d.y), r3 = SIMD3(f.r.x, 0, f.r.y) * side
        // Its big dome is 8.9 m to one side of the model's middle.
        let at = SIMD3(p.x, y, p.z) + d3 * 8.9
        ch.village.put(side < 0 ? "base:mars-habitat" : "base:mars-habitat-right", .place(at, yaw: yawFacing(f.r * -side)),
                       ground: { ground(SIMD3($0, 0, $1)) })
        ch.note(.round(.country, "habitat", SIMD3(p.x, y - 0.3, p.z), radius: 9, height: 9))
        ch.note(.round(.country, "habitat", SIMD3(p2.x, y - 0.3, p2.z), radius: 6, height: 6))
        let lock = p - r3 * 13, mast = p - d3 * 10
        halo(&ch, SIMD3(mast.x, y + 12, mast.z), color: c(0xFF2030, 2), size: 1.2)
        ch.lamps.append(SIMD3(lock.x, y + 3, lock.z))
    }

    static func solarFarm(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        for row in 0..<4 {
            for k in 0..<10 {
                let p = off(f, side, hw + 14 + Float(row) * 9, along: Float(k) * 6 - 27)
                let y = groundY(w, p)
                // (Its low edge to the road.)
                furnish(&ch, "base:solar-table", upright(SIMD3(p.x, y, p.z), out: f.r * side), row: true)
                ch.note(.box(.country, "solar", SIMD3(p.x, y - 0.2, p.z), SIMD3(3.4, 2.8, 5.4), yaw: yawFacing(f.d)))
            }
        }
        _ = rng
    }

    static func dish(_ ch: inout Chunk, _ ground: GroundAt, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) {
        let hw = RouteMap.halfWidth
        let p = off(f, side, hw + 40)
        // Its mast (base:dish-mast) without its dish, which sweeps to and fro as a spinner (RideSceneView.spinner draws the
        // file's there).
        let base = SIMD3(p.x, ground(p), p.z), yaw = yawFacing(f.d)
        putModel(&ch, "base:dish-mast", base, yaw: yaw, except: "rotor")
        let hub = ModelLibrary.model("base:dish-mast")?.part("rotor")?.pivot ?? SIMD3(0.3035, 8, 0)
        let at = simd_float4x4.place(base, yaw: yaw) * SIMD4(hub, 1)
        ch.spinners.append(Spinner(kind: .dishScan, position: SIMD3(at.x, at.y, at.z), yaw: yaw))
        halo(&ch, SIMD3(at.x, at.y + 0.4, at.z), color: c(0xFF2030, 1.2), size: 0.8)
    }

    // MARK: Race furniture

    /// What stands over a road: its arches and gantries, from its course and what the ride races for (`race`; nil, a free
    /// ride), no two within `overheadGap` of each other (round the line, on a lap). `events` builds them; `RaceZones`
    /// keeps them clear.
    static func overheads(_ w: WorldModel, _ road: Road, race: Race?) -> [Overhead] {
        let len = road.line.length
        let out = overheads(road.course, length: len, offset: road.offset, wraps: w.route.wraps && road.fork == nil && len > 0,
                            main: road.fork == nil, forks: road.fork == nil ? w.route.lapForks(of: road.course) : [], race: race)
        return out.map {
            var o = $0
            switch o.kind {
            case .line, .rollOut, .raceStart: o.s = footing(w, road, o.s)
            default: break
            }
            return o
        }
    }

    /// Where a start's arch stands: at `s`, or the nearest place within 40 m where neither foot is on another road (a small lap's three
    /// roads run through one start). A finish stays on its line.
    static func footing(_ w: WorldModel, _ road: Road, _ s: Double) -> Double {
        func stands(_ at: Double) -> Bool {
            guard at >= 0, at <= road.line.length else { return false }
            let f = road.frame(at)
            return [Float(-1), 1].allSatisfy { offTarmac(w, off(f, $0, archFoot), 0.75) }
        }
        for k in 0...20 { for at in [s + Double(k) * 2, s - Double(k) * 2] where stands(at) { return at } }
        return s
    }


    /// The climbs dressed along `road` (their crowds, barriers, boards and banners): each once, however many laps the course
    /// comes round to it. A branch has only those that start on it. `events` builds them; `RaceZones` keeps them clear.
    static func climbs(_ w: WorldModel, _ road: Road) -> [CourseFeature] {
        let len = road.line.length
        let all = road.course.features.filter {
            $0.kind == .climb && (road.fork == nil || ($0.start >= road.offset && $0.start < road.offset + len))
        }
        return w.route.wraps && road.fork == nil && len > 0 ? onceRound(all, lap: len) : all
    }

    /// `climbs` of a course ridden round and round a road `lap` metres long, one for each place on the road: two that share
    /// more than half of the shorter one's road are the same climb on two laps. The longest is kept, the first of equals:
    /// the course may end part way up its last, and a race's roll-out may take the foot off its first.
    static func onceRound(_ climbs: [CourseFeature], lap: Double) -> [CourseFeature] {
        /// How much of the road two of them share.
        func shared(_ a: CourseFeature, _ b: CourseFeature) -> Double {
            var d = (b.start - a.start).truncatingRemainder(dividingBy: lap)
            if d < 0 { d += lap }
            // `b` starts `d` on from `a`'s foot; it may run on round to it.
            return max(0, min(a.length, d + b.length) - d) + max(0, min(a.length, d + b.length - lap))
        }
        var out: [CourseFeature] = []
        for c in climbs {
            let same = out.indices.filter { shared(out[$0], c) * 2 > min(out[$0].length, c.length) }
            guard let first = same.first else { out.append(c); continue }
            guard same.allSatisfy({ c.length > out[$0].length + 1 }) else { continue }
            out[first] = c
            for i in same.dropFirst().reversed() { out.remove(at: i) }
        }
        return out
    }

    private static func events(_ w: WorldModel, _ road: Road, _ a: Double, _ b: Double, _ ch: inout Chunk, _ rng: inout SeededRNG, units: Units, race: Race?) {
        let course = road.course
        let lo = road.offset + a, hi = road.offset + b
        let lineEnd = road.offset + road.line.length
        // On a lap (true-scale maps ridden round and round) every course distance comes round to the one road.
        let wraps = w.route.wraps && road.fork == nil && road.line.length > 0
        func wrap(_ d: Double) -> Double {
            guard wraps else { return d }
            var x = d.truncatingRemainder(dividingBy: road.line.length)
            if x < 0 { x += road.line.length }
            return x
        }
        func inChunk(_ d: Double) -> Bool {
            let x = road.offset + wrap(d - road.offset)
            return x >= lo && x < hi && x >= road.offset && x <= lineEnd
        }
        func s(_ d: Double) -> Double { wrap(d - road.offset) }
        /// A stretch from `from` to `to`: one piece, or, where it runs over the end of a lap (a finish at the lap's end,
        /// a climb that tops out on the line), its two pieces either side of the line. As one, it would end before it
        /// starts and nothing would be built: no crowd, barriers or boards at the finish.
        func pieces(_ from: Double, _ to: Double) -> [(Double, Double)] {
            wraps && from > to ? [(from, road.line.length), (0, to)] : [(from, to)]
        }

        // The arches and gantries over the road (`overheads`): the line's, the race's, the climbs' tops, the sprints' and
        // reps' starts, and the signs ahead of each fork.
        for o in overheads(w, road, race: race) where o.s >= a && o.s < b {
            switch o.kind {
            case .line:
                raceArch(&ch, w, road, o.s, .line, course.request.design.name.uppercased(), nil)
            case .rollOut:
                raceArch(&ch, w, road, o.s, .rollOut, "ROLL OUT", course.request.design.name.uppercased())
            case .raceStart:
                raceArch(&ch, w, road, o.s, .raceStart, "RACE START", "KM 0")
            case .finish:
                raceArch(&ch, w, road, o.s, .finish, "FINISH", nil)
            case .flammeRouge:
                raceArch(&ch, w, road, o.s, .flammeRouge, "1 KM", "FLAMME ROUGE")
            case .summit(let i):
                raceArch(&ch, w, road, o.s, .summit, "KING OF THE HILL", (course.features[i].name ?? "SUMMIT").uppercased())
            case .effort(let i):
                let feat = course.features[i]
                if let rep = feat.rep, let count = feat.repCount {
                    let pct = course.segment(at: feat.start + 1).targetPct
                    raceArch(&ch, w, road, o.s, .effort, "REP \(rep)/\(count)", Format.clock(feat.estDuration), color: Zone(pct: pct).hex)
                } else {
                    raceArch(&ch, w, road, o.s, .sprint, (feat.name ?? "SPRINT").uppercased(), Format.clock(feat.estDuration))
                }
            case .fork(let id):
                guard let f = w.route.lapForks(of: course).first(where: { $0.id == id }) else { continue }
                let leftAlt = f.altSide < 0
                func info(_ title: String, _ climbs: Int, _ length: Double) -> String {
                    (climbs > 0 ? "\(climbs) CLIMB\(climbs == 1 ? "" : "S") · " : "") + Format.shortDistance(length, units).uppercased()
                }
                let alt = info(f.altTitle, f.altClimbs, f.altLength), main = info(f.mainTitle, f.mainClimbs, f.mainLength)
                gantry(&ch, road, o.s, art: .fork(left: leftAlt ? f.altTitle : f.mainTitle, leftSub: leftAlt ? alt : main,
                                                   right: leftAlt ? f.mainTitle : f.altTitle, rightSub: leftAlt ? main : alt,
                                                   highlightLeft: !leftAlt))
            }
        }

        if road.fork == nil {
            // Bridges where the road flies over itself.
            for x in w.route.crossings where x.isBridge && x.highS + Double(x.deckHalf) >= lo && x.highS - Double(x.deckHalf) < hi {
                bridge(&ch, w, road, s(x.highS), half: x.deckHalf, chunk: (a, b))
            }
            // The lamps of the bridges the map places over the water (its landmark book's placed models), lighting the road.
            if let site = road.site { ch.lamps += site.lamps(line: road.id, from: a, to: b) }
            // Power-up gates and sprint finish lines.
            for g in RouteDressing.powerUpGates(course) where inChunk(g) { gate(&ch, road, s(g)) }
            var lines = Set<Int>()
            for seg in course.raceSegments where seg.kind == .sprint && inChunk(seg.end) && lines.insert(Int(s(seg.end).rounded())).inserted {
                finishLine(&ch, road, s(seg.end))
            }
            // Distance markers.
            let step = units == .metric ? 1000.0 : 1609.344
            var k = 1
            while Double(k) * step < (wraps ? road.line.length : course.totalLength) {
                let d = Double(k) * step
                if inChunk(d) {
                    let f = road.frame(s(d))
                    // On the right, unless a real city's building stands where its board would be (the street's narrower
                    // than the road there): then on the left.
                    var side: Float = 1
                    if let city = w.city, [0.9, 2.2, 3.5].contains(where: { o in let q = off(f, 1, RouteMap.halfWidth + Float(o)); return city.buildingsIndex.contains(SIMD2(q.x, q.z)) }) { side = -1 }
                    if !distancePylon(&ch, road, s(d), side: side, k, units) {
                        let p = off(f, side, RouteMap.halfWidth + 2.2)
                        board(&ch, "base:distance-marker", at: SIMD3(p.x, f.p.y, p.z), f.d, up: 1.8, width: 2.6, height: 1.08, legs: 0.7,
                              .neon(units == .metric ? "\(k) KM" : "\(k) MI", nil, 0x8B5CFF, checker: false))
                        ch.note(.box(.race, "banner", SIMD3(p.x, f.p.y + 1.26, p.z), SIMD3(2.6, 1.08, 0.05), yaw: yawFacing(f.d)))
                    }
                }
                k += 1
            }
        }

        // The livery on the road itself.
        for m in paintMarks(w, road, units: units, race: race) where m.s >= a && m.s < b { roadPaint(&ch, w, road, m) }

        // The climbs on this road, each once however many laps come round to it (`climbs`); a gathering's groups once at
        // a top two climbs share.
        var gathered = Set<Int>()
        for feat in climbs(w, road) {
            if inChunk(feat.start - 30) {
                // 30 m before the climb on the right, unless a real city's building stands where its banner would be
                // (the street's narrower than the road there): then on the left, or a little further back or on.
                var f = road.frame(s(feat.start - 30)), side: Float = 1
                if let city = w.city {
                    func clear(_ g: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), _ sd: Float) -> Bool {
                        !stride(from: Float(0.3), through: 7.7, by: 0.6).contains { o in
                            let q = off(g, sd, RouteMap.halfWidth + o)
                            return city.buildingsIndex.contains(SIMD2(q.x, q.z))
                        }
                    }
                    search: for back in [30.0, 40, 50, 20, 60, 70] {
                        let g = road.frame(s(feat.start - back))
                        for sd: Float in [1, -1] where clear(g, sd) { f = g; side = sd; break search }
                    }
                }
                let p = off(f, side, RouteMap.halfWidth + 4)
                let title = "▲ " + String(format: "%.1f%%", feat.avgGrade)
                let sub = (feat.name?.uppercased() ?? "CLIMB") + " · " + Format.shortDistance(feat.length, units).uppercased()
                board(&ch, "base:climb-board", at: SIMD3(p.x, f.p.y, p.z), f.d, up: 3.4, width: 7, height: 1.82, legs: 2.25,
                      .neon(title, sub, 0xFF8A3D, checker: false))
                ch.note(.box(.race, "banner", SIMD3(p.x, f.p.y + 2.49, p.z), SIMD3(7, 1.82, 0.05), yaw: yawFacing(f.d)))
            }
            // The crowd thickens up the climb; over the last few hundred metres it's held back behind crowd
            // barriers, which give way to the sponsors' boards for the last hundred to the line.
            let fenced = min(320, feat.length * 0.4)
            for (p0, p1) in pieces(s(feat.end - fenced), s(feat.end - 110)) { barriers(w, road, p0, p1, a, b, &ch) }
            for (p0, p1) in pieces(s(feat.end - 110), s(feat.end + 15)) { boards(w, road, p0, p1, a, b, &ch, &rng) }
            for crowd in climbCrowds(w, road, feat) {
                if crowd.car, let side = crowd.sides.first, inChunk(feat.start + (crowd.from + crowd.to) / 2) { campCar(&ch, w, road, s(feat.start + (crowd.from + crowd.to) / 2), side: side) }
                for (p0, p1) in pieces(s(feat.start + crowd.from), s(feat.start + crowd.to)) {
                    crowdZone(w, road, p0, p1, a, b, &ch, density: { t in (crowd.low + (crowd.high - crowd.low) * t * t) * (crowd.camp ? 1.4 : clumped(w, road, p0 + Double(t) * (p1 - p0), bare: w.city == nil)) },
                              barrier: w.city != nil, sides: crowd.sides, company: true)
                }
            }
            for (p0, p1) in pieces(s(feat.end - fenced), s(feat.end + 25)) { crowdZone(w, road, p0, p1, a, b, &ch, density: { t in 4 + 8 * t * t }, barrier: true) }
            // Out of a gathering's reach (Jezero's base), its crowd is a group or two at the top, by their buggy.
            for g in Gathering.groups(w, road, top: s(feat.end), length: feat.length) where gathered.insert(Int(g.s.rounded())).inserted {
                crowdZone(w, road, g.s - 6, g.s + 6, a, b, &ch, density: { _ in 6 }, barrier: true, sides: [g.side], group: true)
                if g.s >= a, g.s < b { parkGatheringVehicle(&ch, w, road, g.s, side: g.side) }
            }
        }

        // Each sprint's last stretch, watched as a finish is: barriers, then boards to the line, and the crowd behind them.
        for sprint in sprintStretches(w, road) {
            for (p0, p1) in pieces(sprint.from, wrap(sprint.line - 60)) { barriers(w, road, p0, p1, a, b, &ch) }
            for (p0, p1) in pieces(wrap(sprint.line - 60), wrap(sprint.line + 15)) { boards(w, road, p0, p1, a, b, &ch, &rng) }
            for (p0, p1) in pieces(sprint.from, wrap(sprint.line + 30)) { crowdZone(w, road, p0, p1, a, b, &ch, density: { t in 2 + 10 * t * t }, barrier: true) }
        }

        // A city lap's barriers (`lapBarriers`), round what of the race already stands at the kerb: the climbs' own
        // barriers and boards, a sprint's and the finish's.
        let lap = lapBarriers(w, road).filter { $0.upperBound > a && $0.lowerBound < b }
        if !lap.isEmpty {
            var taken: [(Double, Double)] = []
            for feat in climbs(w, road) {
                let fenced = min(320, feat.length * 0.4)
                taken += pieces(s(feat.end - fenced), s(feat.end + 15))
            }
            for sprint in sprintStretches(w, road) { taken += pieces(sprint.from, wrap(sprint.line + 15)) }
            if road.fork == nil {
                let finish = race?.finish ?? 0
                taken += pieces(s(finish - 320), s(finish + 50))
            }
            // (Each ends where its last board does.)
            taken = taken.map { ($0.0, boardsEnd($0.1)) }
            // The rings stand just inside them: no feet there.
            let rings = road.fork == nil ? RouteDressing.powerUpGates(course).map { s($0) } : []
            for run in lap {
                var from = run.lowerBound
                let to = run.upperBound
                for t in taken.sorted(by: { $0.0 < $1.0 }) where t.1 > from && t.0 < to {
                    if t.0 > from { barriers(w, road, from, t.0, a, b, &ch, rings: rings) }
                    from = max(from, t.1)
                }
                if to > from { barriers(w, road, from, to, a, b, &ch, rings: rings) }
            }
        }
        let cityFenced = w.city != nil

        if road.fork == nil {
            // The crowds at the race's start and its finish, behind barriers and boards there; on a free ride, both on the line.
            let start = race?.start ?? 0, finish = race?.finish ?? 0
            for (p0, p1) in pieces(s(start - 70), s(start + 130)) { crowdZone(w, road, p0, p1, a, b, &ch, density: { _ in 5 }, barrier: cityFenced) }
            for (p0, p1) in pieces(s(finish - 320), s(finish + 50)) { boards(w, road, p0, p1, a, b, &ch, &rng) }
            for (p0, p1) in pieces(s(finish - 330), s(finish + 60)) { crowdZone(w, road, p0, p1, a, b, &ch, density: { t in finishCrowd(w, road, p0 + Double(t) * (p1 - p0), line: s(finish)) }, barrier: true) }
        }
        // A crowd watching wherever the road passes close by a gathering's set pieces (Jezero's base).
        var g = (a / 50).rounded(.down) * 50
        while g < b {
            if Gathering.watches(w, road, g) { crowdZone(w, road, g, g + 50, a, b, &ch, density: { _ in 1.6 }) }
            g += 50
        }
        // A few locals out in the villages and the city.
        var d = a
        while d < b {
            if let out = localCrowd(w, road, d) {
                let from = d
                crowdZone(w, road, d, d + 50, a, b, &ch, density: { t in out * clumped(w, road, from + 50 * Double(t), over: cityFenced ? 70 : 35, least: cityFenced ? 0.5 : 0.1, bare: !cityFenced) },
                          barrier: cityFenced, locals: true, company: true)
            }
            d += 50
        }
        if cityFenced { fillBarriers(w, road, a, b, &ch) }
        // Junction chevrons where the two roads part.
        if let fork = road.fork, a == 0 {
            let main = w.route.main
            var t = 20.0
            while t < 400 {
                let pm = main.point(fork.start + t), pb = road.line.point(t)
                if simd_distance(pm, pb) > 17 {
                    let mid = (pm + pb) / 2
                    let dir = road.line.direction(t)
                    board(&ch, "base:fork-marker", at: mid, dir, legs: 1)
                    ch.note(.box(.race, "banner", mid + SIMD3(0, 1.87, 0), SIMD3(3, 0.65, 0.05), yaw: yawFacing(dir)))
                    break
                }
                t += 5
            }
        }
    }

    /// A board on two legs at `p`, its face to the riders coming along `d`: its model, and `art` (if the model doesn't say it)
    /// on its face, its middle `up` over the ground. `legs`: how far out from its middle each stands.
    private static func board(_ ch: inout Chunk, _ ref: String, at p: SIMD3<Float>, _ d: SIMD2<Float>, up: Float = 0, width: Float = 0, height: Float = 0,
                              legs: Float, _ art: Art? = nil) {
        furnish(&ch, ref, .place(p, yaw: yawFacing(-d)))
        if let art {
            // Just clear of the case's face, 7 cm (a climb's, 8) in front of its legs' line.
            ch.banners.append(Banner(art: art, position: p + SIMD3(-d.x * 0.095, up, -d.y * 0.095), yaw: yawFacing(d), width: width, height: height))
        }
        for side: Float in [-1, 1] {
            let q = p + SIMD3(-d.y, 0, d.x) * (side * legs)
            ch.note(.box(.race, "post", SIMD3(q.x, p.y - 0.2, q.z), SIMD3(0.14, 1.5, 0.14), yaw: yawFacing(d)))
        }
    }

    /// An arch that says `title` with content from before the arches' models.
    static func plainArch(_ ch: inout Chunk, _ road: Road, _ s: Double, _ title: String, _ under: String?, _ color: UInt32? = nil) {
        let color = color ?? 0x22E4FF
        arch(&ch, road, s, color: color, art: .neon(title, under, color, checker: false))
    }

    /// The arch drawn in code, for what no model says (a warp tunnel's), and for the race's own with content from before
    /// their models (`raceArch`).
    static func arch(_ ch: inout Chunk, _ road: Road, _ s: Double, color: UInt32, art: Art) {
        let f = road.frame(s)
        let r3 = SIMD3(f.r.x, 0, f.r.y)
        let radius = RouteMap.halfWidth + 1.4
        let tube: Float = 0.55
        let segs = 22
        let base = f.p - SIMD3(0, 0.3, 0)
        // Inflatable arch: a half-torus over the road.
        var rings: [[UInt32]] = []
        for k in 0...segs {
            let a = Float(k) / Float(segs) * .pi
            let centre = base + r3 * (-cos(a) * radius) + SIMD3(0, sin(a) * radius * 1.05, 0)
            let outward = simd_normalize(r3 * -cos(a) + SIMD3(0, sin(a), 0))
            let d3 = SIMD3(f.d.x, 0, f.d.y)
            let stripe = k % 2 == 0 ? c(color) : c(color) * 0.75
            var ring: [UInt32] = []
            for j in 0...8 {
                let b = Float(j) / 8 * 2 * .pi
                let n = outward * cos(b) + d3 * sin(b)
                ring.append(ch.props.vertex(centre + n * tube, stripe))
            }
            rings.append(ring)
        }
        for k in 0..<segs { for j in 0..<8 { ch.props.quad(rings[k][j], rings[k][j + 1], rings[k + 1][j], rings[k + 1][j + 1]) } }
        // Neon piping on the front face.
        var prev: SIMD3<Float>?
        let d3 = SIMD3(f.d.x, 0, f.d.y)
        for k in 0...segs {
            let a = Float(k) / Float(segs) * .pi
            let p = base + r3 * (-cos(a) * radius) + SIMD3(0, sin(a) * radius * 1.05, 0) - d3 * (tube + 0.02)
            if let q = prev { ch.glow.beam(q, p, width: 0.12, c(color, 1.5)) }
            prev = p
        }
        // The banner hangs on the arch's front, clear of the tube and its piping, so the tube covers neither end of a name.
        ch.banners.append(Banner(art: art, position: base + SIMD3(0, radius * 0.78, 0) - d3 * (tube + 0.15), yaw: yawFacing(f.d),
                                 width: radius * 1.45, height: radius * 1.45 * 0.215))
        // Its feet, where the tube comes down either side (up to about head height it stays this far out).
        for side: Float in [-1, 1] {
            ch.note(.box(.race, "arch", f.p + r3 * side * (radius - 0.175) - SIMD3(0, 0.3, 0), SIMD3(1.45, 3.5, 1.1), yaw: yawFacing(f.d)))
        }
    }

    /// Where the road flies over itself: an overpass (`overpass`, Bridges.swift).
    private static func bridge(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, half: Float, chunk: (Double, Double)) {
        overpass(&ch, w, road, s, half: half, chunk: chunk)
    }

    private static func plainGate(_ ch: inout Chunk, _ centre: SIMD3<Float>, _ r3: SIMD3<Float>, _ d3: SIMD3<Float>, _ radius: Float) {
        var last: SIMD3<Float>?
        for k in 0...28 {
            let a = Float(k) / 28 * 2 * .pi, p = centre + r3 * (cos(a) * radius) + SIMD3(0, sin(a) * radius, 0)
            if let last { ch.glow.beam(last, p, width: 0.4, k % 2 == 0 ? c(0x22E4FF, 1.7) : c(0xFF2E88, 1.7)) }
            last = p
        }
    }

    /// A glowing ring over the road: ride through it to pick up a power-up.
    static func gate(_ ch: inout Chunk, _ road: Road, _ s: Double) {
        let f = road.frame(s)
        let r3 = SIMD3(f.r.x, 0, f.r.y), d3 = SIMD3(f.d.x, 0, f.d.y)
        let radius = RouteMap.halfWidth + 0.6
        let centre = f.p + SIMD3(0, radius - 0.2, 0)
        // The ring and its sign (base:boost-gate); a plain ring where the app hasn't the model.
        if !furnish(&ch, "base:boost-gate", .place(f.p, yaw: yawFacing(-f.d)), arch: true) { plainGate(&ch, centre, r3, d3, radius) }
        halo(&ch, centre + SIMD3(0, radius, 0), color: c(0x22E4FF, 0.8), size: 1.6)
        // Over the road it reaches the ground; past the kerb it's only the ring's sides, well overhead.
        ch.note(.box(.race, "gate", f.p - SIMD3(0, 0.2, 0), SIMD3(2 * RouteMap.halfWidth, 2 * radius, 0.45), yaw: yawFacing(f.d)))
        for side: Float in [-1, 1] {
            ch.note(.box(.race, "gate", f.p + r3 * side * (RouteMap.halfWidth + 0.41) + SIMD3(0, 2.9, 0), SIMD3(0.82, 2 * radius - 3.1, 0.45), yaw: yawFacing(f.d)))
        }
        halo(&ch, centre + r3 * radius, color: c(0xFF2E88, 0.6), size: 1.1)
        halo(&ch, centre - r3 * radius, color: c(0xFF2E88, 0.6), size: 1.1)
        // Pool of light on the road so you can line it up.
        let p = f.p + SIMD3(0, 0.05, 0)
        let a = ch.pools.vertex(p - r3 * 6 - d3 * 6, c(0x22E4FF, 0.12), uv: SIMD2(0, 0))
        let b = ch.pools.vertex(p + r3 * 6 - d3 * 6, c(0x22E4FF, 0.12), uv: SIMD2(1, 0))
        let cc = ch.pools.vertex(p - r3 * 6 + d3 * 6, c(0x22E4FF, 0.12), uv: SIMD2(0, 1))
        let d = ch.pools.vertex(p + r3 * 6 + d3 * 6, c(0x22E4FF, 0.12), uv: SIMD2(1, 1))
        ch.pools.quad(a, b, cc, d)
    }

    /// A sprint's line across the road (base:sprint-line), lying along its slope. It's road paint (`paint`, `paintGlow`), so a
    /// wheel rolling over it isn't cut off by it.
    static func finishLine(_ ch: inout Chunk, _ road: Road, _ s: Double) {
        guard let model = ModelLibrary.model("base:sprint-line") else { return }
        let f = road.frame(s), s0 = max(s - 1, 0), s1 = min(s + 1, road.line.length)
        let rise = s1 > s0 ? (road.line.point(s1).y - road.line.point(s0).y) / Float(s1 - s0) : 0
        let t = simd_float4x4(columns: (SIMD4(-f.r.x, 0, -f.r.y, 0), SIMD4(0, 1, 0, 0), SIMD4(f.d.x, rise, f.d.y, 0), SIMD4(f.p, 1)))
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, t)
        ch.paint.append(sink.props)
        ch.paintGlow.append(sink.glow)
    }

    /// The gantry before a choice of road (base:fork-gantry), the ride's own words over its panel.
    static func gantry(_ ch: inout Chunk, _ road: Road, _ s: Double, art: Art) {
        let f = road.frame(s)
        let r3 = SIMD3(f.r.x, 0, f.r.y)
        let hw = RouteMap.halfWidth
        furnish(&ch, "base:fork-gantry", .place(f.p, yaw: yawFacing(-f.d)), arch: true)
        for side: Float in [-1, 1] {
            let p = f.p + r3 * side * (hw + 1.6)
            ch.note(.box(.race, "gantry", p - SIMD3(0, 0.3, 0), SIMD3(0.4, 8.6, 0.4), yaw: yawFacing(f.d)))
        }
        ch.note(.box(.race, "gantry", f.p + SIMD3(0, 4.7, 0), SIMD3(2 * hw + 3.6, 3.6, 0.4), yaw: yawFacing(f.d)))
        // Just in front of the panel, over the words it has of its own.
        let width: Float = 2 * hw + 2.2
        ch.banners.append(Banner(art: art, position: f.p + SIMD3(0, 6.3, 0) - SIMD3(f.d.x, 0, f.d.y) * 0.06, yaw: yawFacing(f.d), width: width, height: width * 320 / 1024))
    }

    // MARK: A city lap's barriers

    /// Where a real city's lap (London's loops, Richmond Park) runs between crowd barriers, along road `road`: nearly
    /// all of it, as a city race is held, but for its quietest stretches. A stretch is busy where a building stands
    /// within 40 m, where the road runs between streets rather than parkland, where another road joins within 20 m, on
    /// a bridge, and within 300 m of the line; the barriers open only in the middle of a long quiet stretch, 250 m or
    /// more from anything busy, and never on more than 15% of the road. On a bridge and across a junction there are
    /// none (`barriers`, `clear`). In the road's own distances; empty on every other map. Worked out once per world, so
    /// `events` and `RaceZones` agree.
    static func lapBarriers(_ w: WorldModel, _ road: Road) -> [ClosedRange<Double>] {
        guard let city = w.city, road.id < 1000, road.line.length > 50 else { return [] }
        if let hit = lapBarrierCache.withLock({ $0 }), hit.key == w.key, let list = hit.roads[road.id] { return list }
        let list = planLapBarriers(w, road, city)
        lapBarrierCache.withLock { box in
            if box?.key != w.key { box = (w.key, [:]) }
            box?.roads[road.id] = list
        }
        return list
    }
    private static let lapBarrierCache = LockedBox<(key: String, roads: [Int: [ClosedRange<Double>]])?>(nil)

    private static func planLapBarriers(_ w: WorldModel, _ road: Road, _ city: CityWorld) -> [ClosedRange<Double>] {
        let hw = RouteMap.halfWidth, len = road.line.length, step = 20.0
        let closed = road.fork == nil && w.route.wraps
        let n = Int(len / step) + 1
        var busy = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let s = min(Double(i) * step, len)
            let f = road.frame(s)
            var b = road.site?.onBridge(s) ?? false
            if !b, road.fork == nil { b = min(s, closed ? len - s : .infinity) < 300 }
            if !b {
                b = w.index.otherRoad(SIMD2(f.p.x, f.p.z), within: hw + 20, line: road.id, s: Float(s), period: closed ? Float(len) : nil) != nil
            }
            if !b {
                for side: Float in [-1, 1] {
                    let edge = off(f, side, hw + 8)
                    if !city.inParkland(SIMD2(edge.x, edge.z)) { b = true; break }
                    for o: Float in [hw + 3, 12, 20, 30, 40] {
                        let q = off(f, side, o)
                        if city.buildingsIndex.contains(SIMD2(q.x, q.z)) { b = true; break }
                    }
                    if b { break }
                }
            }
            busy[i] = b
        }
        // How far each sample is, along the road, from the nearest busy one (round the lap on a closed one).
        var quiet = [Double](repeating: .infinity, count: n)
        let marks = busy.indices.filter { busy[$0] }
        if marks.isEmpty { quiet = quiet.map { _ in 1e9 } }
        for i in 0..<n where !busy[i] {
            for m in marks {
                var d = abs(Double(i - m)) * step
                if closed { d = min(d, len - d) }
                quiet[i] = min(quiet[i], d)
            }
        }
        for i in 0..<n where busy[i] { quiet[i] = 0 }
        // The quietest, at most 15% of the road, and only 250 m or more from anything busy.
        let sorted = quiet.sorted(by: >)
        let cap = sorted[min(sorted.count - 1, Int(Double(n) * 0.15))]
        let threshold = max(250, cap.isFinite ? cap : 250)
        var out: [ClosedRange<Double>] = []
        var start: Double? = nil
        for i in 0..<n {
            let s = min(Double(i) * step, len)
            let barred = quiet[i] < threshold && !(road.site?.onBridge(s) ?? false)
            if barred, start == nil { start = s }
            if !barred, let a = start { out.append(a...max(a, s - step)); start = nil }
        }
        if let a = start { out.append(a...len) }
        return out
    }

    /// Steel crowd barriers down both sides of the road: 2.5 m sections with a top and bottom rail, end posts and feet, and
    /// the bars between them (`Chunk.close`). One unbroken line from `s0` to `s1`, whoever's behind it: it opens only for
    /// another road and a landmark, and its first and last sections are as long as it takes. No two are quite the same
    /// grey, and about one in five, in runs, has a sponsor's banner tied over its bars.
    static func barriers(_ w: WorldModel, _ road: Road, _ s0: Double, _ s1: Double, _ a: Double, _ b: Double, _ ch: inout Chunk, rings: [Double] = []) {
        let end = min(s1, road.line.length), lo = max(s0, a), hi = min(end, b)
        guard hi > lo else { return }
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var s = (lo / 2.5).rounded(.up) * 2.5
        // (From where it starts, if that's in this chunk; the chunk before's last section reaches in here otherwise.)
        if s0 >= a, s - s0 > 0.4 { barrier(w, road, s0, min(s - 0.1, end), drawn, &ch, rings: rings) }
        while s < hi {
            if end - s > 0.4 { barrier(w, road, s, min(s + 2.4, end), drawn, &ch, rings: rings) }
            s += 2.5
        }
    }

    /// As much of a section from `s` to `e` as stands clear of its own road. Round the inside of a corner tighter than the
    /// barriers are from the middle of the road, their line crosses itself and comes back over the tarmac: each section
    /// stops where it crosses, so the two sides of the corner meet there. Nil when there's none left.
    private static func roundCorner(_ w: WorldModel, _ road: Road, _ side: Float, _ s: Double, _ e: Double) -> (Double, Double)? {
        func clear(_ at: Double) -> Bool { offTarmac(w, off(road.frame(at), side, RouteMap.halfWidth + 1.1), 0.95) }
        let from = clear(s), to = clear(e)
        if from && to { return (s, e) }
        guard from || to else { return nil }
        var good = from ? s : e, bad = from ? e : s
        for _ in 0..<6 {
            let mid = (good + bad) / 2
            if clear(mid) { good = mid } else { bad = mid }
        }
        guard abs(good - (from ? s : e)) > 0.2 else { return nil }
        return from ? (s, good) : (good, e)
    }

    /// One section of barrier each side of the road (or on `sides`), from `s` to `e`.
    private static func barrier(_ w: WorldModel, _ road: Road, _ s: Double, _ e: Double, _ drawn: Landmarks.CityBuild.DrawnGround, _ ch: inout Chunk, rings: [Double] = [], sides: [Float] = [-1, 1]) {
        let hw = RouteMap.halfWidth
        let k = Int32(truncatingIfNeeded: Int((s / 2.5).rounded()))
        for side in sides {
            guard let (s, e) = roundCorner(w, road, side, s, e) else { continue }
            let f0 = road.frame(s), f1 = road.frame(e)
            let p0 = kerbside(w, road, s, drawn, off(f0, side, hw + 1.1)), p1 = kerbside(w, road, s, drawn, off(f1, side, hw + 1.1))
            // Not across another road where one joins (see `clear`).
            guard clear(w, road, s, p0, 0.2), clear(w, road, e, p1, 0.2), offTarmac(w, p0, 0.45), offTarmac(w, p1, 0.45) else { continue }
            // Nor in a real city's landmark, whose ground reaches the road (St Paul's steps).
            if let site = road.site, site.placed.contains(where: { pl in
                pl.rects.contains { $0.contains(SIMD2(p0.x, p0.z), margin: 0.5) || $0.contains(SIMD2(p1.x, p1.z), margin: 0.5) }
            }) { continue }
            let one = Barrier(p0: p0, p1: p1, across: f0.r, side: side, index: k, road: road.id,
                              footless: rings.contains { $0 > s - 0.9 && $0 < e + 0.9 })
            ch.rails.append((p0, p1))
            ch.feet += one.feet.map { SIMD2($0.x, $0.z) + f0.r * (side * 0.32) }
            draw(one, &ch)
        }
    }

    /// One section of barrier, down one side of the road.
    struct Barrier: Sendable {
        var p0: SIMD3<Float>
        var p1: SIMD3<Float>
        /// The road's right, there.
        var across: SIMD2<Float>
        var side: Float
        var index: Int32
        var road: Int
        /// Beside a power-up ring, whose sides come down where its feet would be.
        var footless = false
        /// Where its feet are, along it.
        var feet: [SIMD3<Float>] { footless ? [] : [p0 + (p1 - p0) * 0.12, p0 + (p1 - p0) * 0.88] }
    }

    private static func draw(_ b: Barrier, _ ch: inout Chunk) {
        let p0 = b.p0, p1 = b.p1, up = SIMD3<Float>(0, 1, 0), k = b.index
        let dice = b.side > 0 ? k : ~k, worn = 0.9 + 0.18 * Noise.cell(dice, Int32(b.road), 0xBA)
        let dark = c(0x7C828C) * worn
        ch.note(.run(.race, "barrier", from: SIMD2(p0.x, p0.z), to: SIMD2(p1.x, p1.z), thick: 0.06, y0: p0.y, y1: p0.y + 1.1))
        // Its frame (`base:crowd-barrier`, 2.4 m), drawn out to the length it fills: one version at any distance, for a city's
        // lap has thousands of them.
        if let frame = Furniture.solid("base:crowd-barrier", .near, without: b.footless ? "feet" : nil) {
            let t = length(p0, p1, across: b.across, side: b.side, long: 2.4)
            for piece in frame.parts.flatMap(\.pieces) { ch.props.append(piece.mesh, t, tint: SIMD3(repeating: worn)) }
        }
        // (The bars are as far apart in a short section as in a whole one.)
        let bars = max((simd_distance(p0, p1) / 0.171).rounded(), 2), along = (p1 - p0) / bars, bannered = Noise.cell(dice >> 2, Int32(b.road), 0xBB) < 0.22
        if bannered {
            // In front of the bars, its words running the way they're read from the road (`boards`).
            let row = Float(Noise.hash(dice >> 2, Int32(b.road), 0xBC) % UInt32(RetroTextures.sponsorRows)), n = Float(RetroTextures.sponsorRows)
            let front = SIMD3(b.across.x, 0, b.across.y) * -b.side * 0.05, e = along * 0.4
            let (l, m) = b.side > 0 ? (p0 + e, p1 - e) : (p1 - e, p0 + e)
            ch.boards.panel(l + front + up * 0.24, m + front + up * 0.24, l + front + up * 1.0, m + front + up * 1.0, .one,
                            uv: (SIMD2(1, (row + 1) / n), SIMD2(0, (row + 1) / n), SIMD2(1, row / n), SIMD2(0, row / n)))
        } else {
            // One panel, the bars at its whole numbers (`CrowdLevels.barShader`).
            ch.close[CrowdMesh.block(p0), default: MeshData()].panel(p0 + up * 0.2, p1 + up * 0.2, p0 + up * 1.06, p1 + up * 1.06, dark,
                                                                     uv: (.zero, SIMD2(bars, 0), .zero, SIMD2(bars, 0)))
        }
        // Feet, across the line of the barrier.
        let across = SIMD3(b.across.x, 0, b.across.y) * 0.32
        for q in b.feet {
            ch.note(.run(.race, "barrier", from: SIMD2(q.x - across.x, q.z - across.z), to: SIMD2(q.x + across.x, q.z + across.z), thick: 0.05, y0: q.y, y1: q.y + 0.2))
        }
    }

    /// The sponsors' boards down both sides, 5.8 m each; every fourth is two sections of barrier instead, where the children
    /// can see out.
    static func boards(_ w: WorldModel, _ road: Road, _ s0: Double, _ s1: Double, _ a: Double, _ b: Double, _ ch: inout Chunk, _ rng: inout SeededRNG) {
        let lo = max(s0, a), hi = min(s1, b, road.line.length)
        guard hi > lo else { return }
        let hw = RouteMap.halfWidth
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        // Barriers from where it starts to the first board.
        let first = min(boardsEnd(s0), s1)
        if first - s0 > 0.4 { barriers(w, road, s0, first - 0.1, a, b, &ch) }
        var s = (lo / 6).rounded(.up) * 6
        while s < hi {
            if Int((s / 6).rounded()) % 4 == 2 {
                for at in [s - 0.1, s + 2.95] { barrier(w, road, max(at, 0), at + 2.95, drawn, &ch) }
                s += 6
                continue
            }
            let f0 = road.frame(s), f1 = road.frame(s + 5.8)
            let row = Float(Int(abs(s / 6 + Double(road.id))) % RetroTextures.sponsorRows)
            let v0 = row / Float(RetroTextures.sponsorRows), v1 = (row + 1) / Float(RetroTextures.sponsorRows)
            for side: Float in [-1, 1] {
                let a0 = kerbside(w, road, s, drawn, off(f0, side, hw + 0.9)), a1 = kerbside(w, road, s, drawn, off(f1, side, hw + 0.9))
                guard clear(w, road, s, a0, 0.2), clear(w, road, s + 5.8, a1, 0.2), offTarmac(w, a0, 0.4), offTarmac(w, a1, 0.4),
                      offTarmac(w, (a0 + a1) / 2, 0.15) else {
                    // No room for a whole board (a junction near its end, or a bend so tight that a straight board round the
                    // outside of it would stand on the road): barriers as far as there is.
                    for k in 0..<3 { barrier(w, road, s + Double(k) * 1.95, s + Double(k) * 1.95 + 1.85, drawn, &ch, sides: [side]) }
                    continue
                }
                ch.note(.run(.race, "board", from: SIMD2(a0.x, a0.z) + f0.r * side * 0.06, to: SIMD2(a1.x, a1.z) + f1.r * side * 0.06, thick: 0.14, y0: a0.y, y1: a0.y + 1.1))
                let t0 = a0 + SIMD3(0, 1.1, 0) + SIMD3(f0.r.x, 0, f0.r.y) * side * 0.12
                let t1 = a1 + SIMD3(0, 1.1, 0) + SIMD3(f1.r.x, 0, f1.r.y) * side * 0.12
                ch.rails.append((t0 - SIMD3(0, 1.1, 0), t1 - SIMD3(0, 1.1, 0)))
                // What holds it up: its edge, its back and its struts.
                furnish(&ch, "base:sponsor-board", length(a0, a1, across: f0.r, side: side, long: 5.8), row: true)
                ch.boarded.append((SIMD2(a0.x, a0.z), SIMD2(a1.x, a1.z)))
                // Seen from the road, the stretch ahead is on your left when you face a board on the right
                // (and behind is on your left when you face one on the left), so the text runs that way.
                if side > 0 {
                    ch.boards.panel(a0, a1, t0, t1, .one, uv: (SIMD2(1, v1), SIMD2(0, v1), SIMD2(1, v0), SIMD2(0, v0)))
                } else {
                    ch.boards.panel(a1, a0, t1, t0, .one, uv: (SIMD2(1, v1), SIMD2(0, v1), SIMD2(1, v0), SIMD2(0, v0)))
                }
            }
            s += 6
        }
    }

    /// Where a run of boards that stops at `s` really ends: with its last one, 6 m from the one before.
    static func boardsEnd(_ s: Double) -> Double { (s / 6).rounded(.up) * 6 }

    private static let shirts: [UInt32] = [0xFF2E88, 0x22E4FF, 0xFFE45E, 0x3DFF9A, 0xFF8A3D, 0x8B5CFF, 0xFFFFFF, 0xE0203A,
                                           0x2B59FF, 0x12A594, 0xF2A0C0, 0x6AD0A0]
    private static let skins: [UInt32] = [0xF1C9A5, 0xE0AC80, 0xC98E68, 0xA8704C, 0x7A4A32, 0xF6D5BC]

    /// A gathering's group's vehicle, parked behind it at `s` on `side`: one of the rule's `parked`, its nose swung out
    /// from the road, on the ground, in its rule's colours (`Gathering.tints`). Not where it would stand on another road,
    /// nor in anything built beside the roads (`KeepOut`: a gallery's wall, a span).
    private static func parkGatheringVehicle(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, side: Float) {
        guard let rule = Gathering.rule(w, road, s), let ref = Gathering.vehicle(rule, at: s) else { return }
        let f = road.frame(s)
        let p = off(f, side, Gathering.parkedOut)
        guard clear(w, road, s, p, 3), offTarmac(w, p, 3) else { return }
        let yaw = yawFacing(f.d) + side * Gathering.parkedTurn
        guard let t = SlopeSeating.seat(w, ref, at: SIMD2(p.x, p.z), yaw: yaw), let model = ModelLibrary.model(ref) else { return }
        let base = SIMD3(p.x, t.columns.3.y, p.z)
        guard !KeepOut.of(w).blocks(.round(.race, "buggy", base, radius: 2.2, height: 2.2)) else { return }
        ch.village.put(ref, t, tints: Gathering.tints(rule, at: s), ground: { x, z in w.ground(x, z).h })
        ch.note(footprint(model, t, .race, "buggy"))
    }

    /// Where a spectator whose spot is taken looks for room instead, in turn (metres along the road, metres further
    /// out): a step either way, a row back or forward, then a little further; never out of their crowd's stretch or
    /// its depth.
    static let crowdSteps: [(along: Double, out: Float)] = [(0, 0), (0.8, 0), (-0.8, 0), (0, 0.9), (0, -0.9), (1.6, 0.5), (-1.6, -0.5),
                                                             (1.6, -0.5), (-1.6, 0.5), (2.4, 0), (-2.4, 0)]
    /// The same where a crowd's packed: a shuffle along, then the next row back.
    static let packedSteps: [(along: Double, out: Float)] = [Float(0), 0.55, 1.1, 1.65].flatMap { out in
        [0, 0.3, -0.3, 0.6, -0.6, 0.9, -0.9, 1.2, -1.2].map { (along: $0, out: out) }
    }

    /// How high a snow country's bank of ploughed snow (`snowBank`) is `o` metres from the road's centre line: up from
    /// the road's edge to its crest and down the far side into the ground.
    static func snowBankHeight(_ o: Float) -> Float {
        let hw = RouteMap.halfWidth
        if o <= hw + 0.3 || o >= hw + 2.4 { return 0 }
        return o < hw + 1.1 ? 0.75 * (o - hw - 0.3) / 0.8 : max(0.75 - 0.95 * (o - hw - 1.1) / 1.3, 0)
    }

    /// Spectators either side of the road between s0 and s1 (clipped to this chunk), density per 10 m per side.
    /// `sides`: the sides of the road it stands on. `group`: a gathering's group out on a climb (`Gathering.groups`),
    /// which stands where it is; every other race crowd in a country whose crowd gathers (`Gathering`) stands only within
    /// reach of its set pieces. `company`: nearly everyone's with someone (`CrowdGroup`), as people who've gone out of their
    /// way to be there are.
    ///
    /// Nobody stands in anything solid: what this chunk has placed so far (`Chunk.solids`: houses, garden walls, fences,
    /// lamps, posts, parked cars, a scene's ground), nor the race's own arches, gates, gantries and posts (`RaceZones`),
    /// nor anything built anywhere else beside the roads (`KeepOut`: an avalanche gallery, a span, an overpass, the map's
    /// own placements and set pieces). A spectator whose spot is taken stands on the nearest clear ground of their crowd's
    /// a step or two away (`crowdSteps`); where there's none (all along a gallery), they stay at home. And they stand on
    /// the ground as it's drawn (`footing`), never sunk in it or over a drop: up a cutting's bank, on top of a snow country's
    /// ploughed bank.
    ///
    /// People come in ones, twos and small families (`CrowdGroup`), turned to each other and up the road, never in each
    /// other's way (`Chunk.room`); where there's a barrier most of the front stand right at it, and some lean on it.
    static func crowdZone(_ w: WorldModel, _ road: Road, _ s0: Double, _ s1: Double, _ a: Double, _ b: Double,
                                  _ ch: inout Chunk, density: (Float) -> Float, barrier: Bool = false, locals: Bool = false,
                                  sides: [Float] = [-1, 1], group: Bool = false, company: Bool = false) {
        let lo = max(s0, a, 0), hi = min(s1, b, road.line.length)
        guard hi > lo, s1 > s0 else { return }
        let hw = RouteMap.halfWidth
        let zones = locals && RaceZones.enabled ? RaceZones.of(w) : nil
        // In a real city the race's crowd stands round its buildings, walls, railings and hedges and its landmarks,
        // never in them: they're there to stay.
        let site = w.city != nil && RaceZones.enabled ? Landmarks.Site.make(w) : nil
        let fixed = site.flatMap { site in w.city.map { Landmarks.StreetDetail.occupancy(w, site, $0) } }
        // (And its stations' signs.)
        let middle = road.line.position((lo + hi) / 2), near = Float(hi - lo) / 2 + 40
        let stations = site == nil ? [] : (w.city?.stations ?? []).filter { simd_distance($0.at, middle) < near }.map { Landmarks.stationSpot(w, $0.at) }
        // (`-bikar-crowd-anywhere`: clear of the street's lamps and signs and nothing else.)
        let keepOut = KeepOut.enabled
        let keep = KeepOut.of(w)
        if keepOut { ch.keepOut = keep }
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        // Include rails and boards from neighbouring chunks and the other end of
        // a lap. Leave space for arms and leaning bodies behind the outermost foot.
        let furniture = keepOut && RaceZones.enabled ? RaceZones.of(w) : nil
        var s = lo
        var count = 0
        while s < hi {
            let t = Float((s - s0) / (s1 - s0))
            let per = density(t) / 10
            // City streets have a raised pavement (see `sidewalk`): stand on top of it, and stay on it rather
            // than drifting back into the shop fronts.
            let onDeck = road.site?.onBridge(s) ?? false
            let country = w.dominant(w.biomeWeights(line: road.id, s: s))
            let pavement = pavementLift(w, road, s) > 0
            // Nobody comes out to watch in the neon grid's country: its roads run through an empty world of light.
            if country == .grid {
                s += 1
                continue
            }
            let gathers = locals || group ? nil : Gathering.rule(w, country)
            // Where the roadside's ploughed the snow into a bank along the kerb (`roadside`: snow country, away from a
            // village and another road).
            let banked = keepOut && country == .snow && !onDeck && w.village(at: road.line.position(s)) == nil && clear(w, road, s, road.frame(s).p, 8)
            let holiday = Self.isHoliday(w)
            let weather = Self.crowdWeather(w, country, height: road.line.point(s).y)
            // (Where it's packed, two parties to a metre.)
            let packed = per > 1, rounds = packed ? 2 : 1
            for (side, round) in sides.flatMap({ side in (0..<rounds).map { (side, $0) } }) {
                // Their own dice, by where they are: a crowd here is the same however the course comes to it.
                var own = Self.crowdDice(w, road, s, side, locals: locals)
                if round > 0 { own = SeededRNG(seed: own.next()) }
                guard Float.random(in: 0..<1, using: &own) < per / (company ? CrowdGroup.companyShare : CrowdGroup.mean) / Float(rounds) else { continue }
                let steps = keepOut ? (packed ? Self.packedSteps : Self.crowdSteps) : [Self.crowdSteps[0]]
                let group = CrowdGroup(fenced: barrier, locals: locals, company: company, &own)
                // (In a city's park the trees come close to the road.)
                let rows: Float = min(1 + density(t) * 0.5, locals && w.city != nil ? 1.5 : (pavement ? 2.6 : 4))
                let sf0 = s + Double.random(in: 0...1, using: &own)
                // Whether a gathering's crowd turned out for this one: drawn once, wherever they end up standing.
                var turnedOut: Bool?
                /// Where this spectator stands `o` out at `sf` (their feet), if there's room for them there.
                func spot(_ o: Float, _ sf: Double) -> SIMD3<Float>? {
                    let f = road.frame(sf)
                    // (A step along can take them on to a bridge, or off it.)
                    let decked = road.site?.onBridge(sf) ?? false
                    let paved = decked == onDeck ? pavement : pavementLift(w, road, sf) > 0
                    let p = off(f, side, o)
                    // Each road brings its own crowd: none of it may stand on another road (a junction, a fork, the
                    // other leg of a hairpin, a parallel road alongside), where it would be sunk in that road's surface.
                    guard clear(w, road, sf, p, 0.35), offTarmac(w, p, 0.4) else { return nil }
                    // Where the crowd gathers round a base, nobody stands out of its reach but its groups, and only its
                    // turnout of a full crowd comes out.
                    if let gathers {
                        guard gathers.reaches(SIMD2(p.x, p.z)) else { return nil }
                        if turnedOut == nil { turnedOut = Float.random(in: 0..<1, using: &own) < gathers.gather.turnout }
                        guard turnedOut == true else { return nil }
                    }
                    var y = f.p.y + Self.pavementHeight
                    if keepOut, !decked, !paved {
                        guard let ground = Self.footing(w, drawn, p, road: f.p.y, across: f.r) else { return nil }
                        y = ground
                    } else if !decked, !paved {
                        y = barrier ? f.p.y : max(min(groundY(w, p), f.p.y + 1.5), f.p.y - 0.4)
                    }
                    if banked { y = max(y, f.p.y + Self.snowBankHeight(o)) }
                    let me = Footprint.round(locals ? .locals : .race, "spectator", SIMD3(p.x, y, p.z), radius: 0.3, height: 1.9)
                    // Nor in anything built beside any road, here or in another chunk (by what's above their knees: they
                    // may stand on a quay, a step or a floor), nor in the race's own furniture.
                    if keep.blocks(KeepOut.body(me)) { return nil }
                    // The race's crowd stands round the street lamps (`streetLamp`), the numbered bends' signs
                    // (HairpinSigns) and whatever else this chunk has placed; nor in the last half metre of the chunk,
                    // where the next chunk's first lamp may stand.
                    if !locals, RaceZones.enabled {
                        if sf > b - 0.5 { return nil }
                        if keepOut {
                            if ch.standsInSolid(me) { return nil }
                        } else {
                            let old = Footprint.round(.race, "spectator", SIMD3(p.x, f.p.y, p.z), radius: 0.3, height: 1.9)
                            if ch.solids.contains(where: { ($0.kind == "lamp" || ($0.system == .street && $0.kind == "sign")) && $0.overlaps(old) }) { return nil }
                        }
                        // Nor at another road's kerb (where a junction's roads meet), among that road's own lamps, walls and
                        // signs, which this chunk knows nothing of.
                        if w.index.otherRoad(SIMD2(p.x, p.z), within: hw + 3, line: road.id, s: Float(sf)) != nil { return nil }
                    }
                    if let site, let city = w.city {
                        let q = SIMD2(p.x, p.z)
                        if stations.contains(where: { simd_distance($0, q) < 0.65 }) { return nil }
                        if Self.inBuilding(city, q) || site.placed.contains(where: { pl in pl.rects.contains { $0.contains(q, margin: 0.3) } }) { return nil }
                        if let fixed, fixed.blocks(.round(.race, "spectator", SIMD3(p.x, f.p.y, p.z), radius: 0.3, height: 1.9)) { return nil }
                    }
                    if let zones {
                        // The locals keep out of the race's arches, gates, signs and crowds (RaceZones): only the race's own crowd
                        // stands there. They come up to its barriers, as anyone would.
                        let bands: Set<RaceZones.Span.Kind> = [.point, .crowd]
                        if zones.blocks(road: road.id, s0: sf - 0.4, s1: sf + 0.4, side: side, inner: o - 0.4, only: bands)
                            || zones.blocks(w, SIMD2(p.x, p.z), radius: 0.4, only: bands) { return nil }
                        // And out of whatever stands on the pavement or the verge: parked cars, lamps, benches, a real city's
                        // furniture, trees and buildings. Not at a chunk's very ends, where a bus of the next chunk's might be;
                        // but a real city's street is known all along (`StreetDetail.occupancy`), or its barriers would
                        // be bare for 21 m in every 400. (The lightest level's still are: it draws nobody it didn't.)
                        let known = w.city != nil && RoadsideScenes.level != .smooth
                        if sf < a + (known ? 0.6 : 15) || sf > b - (known ? 0.6 : 6) { return nil }
                        // Nor by another road (a junction), whose houses and furniture this chunk knows nothing of. A real city's
                        // are known all over the map: there, only whoever's beside both roads (or both ways down one street, which
                        // much of a city's lap is) is one road's to place, the first's.
                        if let other = w.index.otherRoadHit(SIMD2(p.x, p.z), within: w.city == nil ? hw + 30 : hw + 4.5, line: road.id, s: Float(sf)),
                           w.city == nil || (other.line, other.s) < (road.id, Float(sf)) { return nil }
                        let them = Footprint.round(.locals, "spectator", SIMD3(p.x, f.p.y, p.z), radius: 0.3, height: 1.9)
                        if ch.standsInSolid(keepOut ? me : them) { return nil }
                        if let city = w.city {
                            if Self.inBuilding(city, SIMD2(p.x, p.z)) { return nil }
                            if let site, Landmarks.StreetDetail.occupancy(w, site, city).blocks(keepOut ? me : them) { return nil }
                        }
                    }
                    // In a city the side streets aren't ridden roads, so `clear` doesn't know them: nobody stands in a
                    // side street's mouth either (its tarmac follows the ground, not the ridden road's level). The
                    // ridden road's own street doesn't count: its centre line lies on the ridden road.
                    if paved, let city = w.city, let st = city.streets.nearestPoint(SIMD2(p.x, p.z), within: 16),
                       simd_distance(st.point, SIMD2(p.x, p.z)) < st.halfWidth + 0.3,
                       (w.index.nearest(st.point, within: hw + 1.5)?.dist ?? 99) > hw + 1.0 { return nil }
                    return SIMD3(p.x, y, p.z)
                }
                // Everyone who's found somewhere, before any of them is drawn: someone in company doesn't stand out there alone.
                var party: [(p: SIMD3<Float>, sf: Double, rail: Bool, child: Bool, turn: Float, back: Bool)] = []
                for (k, member) in group.members.enumerated() {
                    // Their spot, or the nearest clear ground of their crowd's (`crowdSteps`).
                    var found: (p: SIMD3<Float>, sf: Double, rail: Bool, back: Bool)?
                    for step in steps {
                        let sf = sf0 + Double(member.along) + step.along
                        if sf < lo || sf >= hi { continue }
                        // The front row: at the barrier or the boards, where there are any, else at the road's edge; and clear of
                        // the race's arches, gates and signs.
                        let line = furniture?.reach(road: road.id, s0: sf, s1: sf, side: side, only: [.line]) ?? 0
                        let point = furniture?.reach(road: road.id, s0: sf, s1: sf, side: side, only: [.point]) ?? 0
                        var front = max(barrier || line > 0 ? Self.behindRail : hw + 0.9, point > 0 ? point + 0.55 : 0)
                        var outer = hw + (barrier ? 1.8 : 0.9) + rows
                        // On a bridge they keep to its footway, between the kerb and the parapet; nobody stands on one whose
                        // footway the book doesn't give (its outer lane may be where they'd be, or the air beyond its parapet).
                        if keepOut, road.site?.onBridge(sf) ?? false {
                            guard let walk = road.site?.footway(sf) else { continue }
                            front = max(front, walk.lowerBound)
                            outer = min(max(outer, front + rows), walk.upperBound)
                        }
                        guard front <= outer else { continue }
                        let depth = group.railed ? 0 : (group.behind ? 0.55 : 0) + (outer - front) * group.depth
                        let o = min(max(front + depth + member.out + step.out, front), outer)
                        guard let at = spot(o, sf), case let p = line > 0 ? ch.behindRail(at) : at,
                              ch.room(for: SIMD2(p.x, p.z), child: member.child),
                              !party.contains(where: { simd_distance($0.p, p) < 0.52 }) else { continue }
                        found = (p, sf, o < front + 0.02 && line > 0, barrier && o > front + 1.2)
                        break
                    }
                    guard let (p, sf, atRail, back) = found else { continue }
                    // No child stands behind a board, which they can't see over: they're at the gaps between them.
                    let hidden = ch.behindBoard(SIMD2(p.x, p.z))
                    let child = member.child ? !hidden && party.contains { simd_distance($0.p, p) < 1 } : (k > 0 && atRail && !hidden && ch.betweenBoards(SIMD2(p.x, p.z)) && Float.random(in: 0..<1, using: &own) < 0.4)
                    party.append((p, sf, atRail, child, member.turn, back))
                }
                if company, party.count == 1, group.members.count > 1 { continue }
                for (p, sf, atRail, child, facing, behind) in party {
                    let f = road.frame(sf)
                    ch.stand(SIMD2(p.x, p.z))
                    let drawnSoFar = ch.people.count
                    defer { if behind { for i in drawnSoFar..<ch.people.count { ch.people[i].back = true } } }
                    // Right behind a barrier that's there, and at its level: half of them lean on it, square to it.
                    let rail = atRail && !child && ch.rail(near: SIMD2(p.x, p.z), height: p.y) && Float.random(in: 0..<1, using: &own) < 0.7
                    // Towards the road, a little up it to where the riders come from, and in to whoever they're with.
                    let square = SIMD3(f.r.x, 0, f.r.y) * -side, back = -SIMD3(f.d.x, 0, f.d.y)
                    // (Nobody who's come for the race has their back to it, however they stand talking.)
                    let turn = rail ? facing * 0.25 : locals ? facing : max(facing, -0.6)
                    let toward = square * cos(turn) + back * sin(turn)
                    // At the front where there's no barrier, someone with space round them may have brought a folding chair: nobody
                    // else, nor anything solid, where it, their feet and their cooler are.
                    let place = SIMD2(p.x, p.z), out = abs(simd_dot(place - SIMD2(f.p.x, f.p.z), f.r))
                    let round = Footprint.round(locals ? .locals : .race, "spectator", p, radius: 0.75, height: 1.4)
                    let seat = !barrier && !atRail && !child && !pavement && !(road.site?.onBridge(sf) ?? false) && out > hw + 0.85 && out < hw + 2.4
                        && ch.alone(at: place, within: 1.15) && !party.contains { $0.p != p && simd_distance($0.p, p) < 1.15 }
                        && !ch.standsInSolid(round) && !keep.blocks(KeepOut.body(round))
                    // A map that dresses its riders (skins) dresses its crowd too: Bikar's people, in its kits' colours. A map
                    // with a crowd of its own (crowds.json) has that, in the country of the road here.
                    let kits = w.design.skins
                    if !codedCrowd, let mine = Self.mapCrowd(w, road: road, s: sf) {
                        let front = abs(simd_dot(SIMD2(p.x - f.p.x, p.z - f.p.z), f.r)) < frontRow
                        Self.mapPerson(&ch, p, crowd: mine, front: front, rail: rail, toRoad: toward, along: SIMD3(f.d.x, 0, f.d.y), rng: &own)
                    } else {
                        spectator(&ch, p, facing: -side, f: f, rng: &own,
                                  country: w.plan.isMars && kits.isEmpty ? "\(Biome.mars)" : nil, colours: Self.kitColours(kits),
                                  toward: toward, child: child, rail: rail, seat: seat,
                                  weather: weather, holiday: holiday, ground: { drawn.at(SIMD2($0.x, $0.z)) },
                                  dogRoom: { p, along in
                                      guard RaceZones.enabled else { return true }
                                      let at = SIMD2(p.x, p.z), kept = RaceZones.of(w)
                                      return kept.blocks(w, at + along * 0.6, radius: 0.25) && kept.blocks(w, at - along * 0.6, radius: 0.25)
                                  })
                    }
                    for k in drawnSoFar..<ch.people.count { ch.people[k].slope = Self.slope(w, drawn, ch.people[k].p) }
                    if ch.people.count > drawnSoFar, ch.people[drawnSoFar].seated {
                        // (The rest of the crowd keep off the chair and whatever's beside it.)
                        for (x, z) in [(0.5, 0.05), (-0.5, 0.05), (0, -0.5)] as [(Float, Float)] {
                            let at = simd_float4x4.place(p, yaw: ch.people[drawnSoFar].yaw, scale: 1) * SIMD4(x, 0, z, 1)
                            ch.stand(SIMD2(at.x, at.z))
                        }
                    }
                    ch.note(.round(locals ? .locals : .race, "spectator", p, radius: 0.22, height: 1.9))
                    count += 1
                    if count % 4 == 0 { ch.crowd.append(SIMD3(p.x, f.p.y, p.z)) }
                }
            }
            s += 1
        }
    }

    /// A spectator facing the road: one of the authored people (`crowdPerson`), a man, a woman or, one in ten, a child,
    /// in clothes of their own. The front row, close to the road, are the full models beside you (`fullShare` of them); the rows
    /// behind and everyone further on are their middle versions (the same people and clothes with a plain head, about 240
    /// triangles), and far off their far ones (`CrowdMesh`). A `country` with a crowd of its own
    /// (Base/crowds.json: the spacesuits on Mars) has that instead (`countryPerson`); one without, the people. Only
    /// `-bikar-coded-crowd` (to see or measure what the authored people cost), or a bundle without them, draws the
    /// figure in code.
    /// `toward`: the way they face, if not square to the road; `child`: whether they're a child (drawn, if it isn't said);
    /// `rail`: right behind a barrier; `weather`: what they've dressed for; `ground`: the ground's height, for a dog
    /// beside them; `dogRoom`: whether one can stand either side of them along the road.
    static func spectator(_ ch: inout Chunk, _ p: SIMD3<Float>, facing side: Float, f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), rng: inout SeededRNG, country: String? = nil,
                          colours: [SIMD3<Float>] = [], toward: SIMD3<Float>? = nil, child: Bool? = nil, rail: Bool = false, seat: Bool = false, weather: CrowdWeather = .fair, holiday: Bool = false, ground: GroundAt? = nil,
                          dogRoom: (_ p: SIMD3<Float>, _ along: SIMD2<Float>) -> Bool = { _, _ in true }) {
        let toRoad = toward ?? SIMD3(f.r.x, 0, f.r.y) * side
        if let country, !codedCrowd, countryCrowds[country] != nil {
            let front = abs(simd_dot(SIMD2(p.x - f.p.x, p.z - f.p.z), f.r)) < frontRow
            if countryPerson(&ch, p, country: country, detailed: front, rail: rail, toRoad: toRoad, along: SIMD3(f.d.x, 0, f.d.y), rng: &rng) { return }
        }
        if !codedCrowd {
            let front = abs(simd_dot(SIMD2(p.x - f.p.x, p.z - f.p.z), f.r)) < frontRow
            let full = front && Float.random(in: 0..<1, using: &rng) < fullShare
            // No dog on a city pavement (the street's own furniture there isn't among what the chunk knows of), nor
            // behind the front row; nor where it would be off the end of the ground kept for them (`RaceZones`).
            let dog = full && abs(p.y - f.p.y - pavementHeight) > 0.02 && dogRoom(p, f.d)
            if crowdPerson(&ch, p, toRoad: toRoad, along: SIMD3(f.d.x, 0, f.d.y), rng: &rng, dog: dog, full: full, colours: colours,
                           child: child, rail: rail, seat: seat, weather: weather, holiday: holiday, ground: ground) != nil { return }
        }
        crowdFigure(&ch, p, facing: side, f: f, rng: &rng)
    }

    /// One spectator drawn in code (`-bikar-coded-crowd`, or where the authored people aren't in the bundle): legs, a
    /// shirt, a head (a hat on some), arms in a mix of cheering poses, and now and then a flag.
    static func crowdFigure(_ ch: inout Chunk, _ p: SIMD3<Float>, facing side: Float, f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), rng: inout SeededRNG) {
        let phase = Float.random(in: 0...1, using: &rng)
        let shirt = c(shirts[Int.random(in: 0..<shirts.count, using: &rng)])
        let pants = c([0x2A2E3A, 0x3A4A6A, 0x5A4A3A, 0x1A1A1A][Int.random(in: 0..<4, using: &rng)])
        let skin = c(skins[Int.random(in: 0..<skins.count, using: &rng)])
        let h = Float.random(in: 0.82...0.98, using: &rng)
        let r3 = SIMD3(f.r.x, 0, f.r.y)
        let toRoad = r3 * side
        let along = SIMD3(f.d.x, 0, f.d.y)
        let body = SIMD2<Float>(phase, 2)
        let yaw = yawFacing(SIMD2(toRoad.x, toRoad.z))
        var m = MeshData()
        for s: Float in [-1, 1] {
            m.box(p + along * (0.1 * s), SIMD3(0.15, 0.82 * h, 0.17), yaw: yaw, pants, uv: body)
        }
        m.prism(p + SIMD3(0, 0.8 * h, 0), r0: 0.2, r1: 0.24, height: 0.6 * h, sides: 6, shirt, uv: body)
        m.box(p + SIMD3(0, 1.38 * h, 0), SIMD3(0.09, 0.08, 0.09), yaw: yaw, skin, uv: body)
        m.blob(p + SIMD3(0, 1.55 * h, 0), radius: SIMD3(0.12, 0.14, 0.12), skin, rng: &rng, jitter: 0.08, uv: body)
        if Double.random(in: 0..<1, using: &rng) < 0.3 {
            m.prism(p + SIMD3(0, 1.62 * h, 0), r0: 0.14, r1: 0.11, height: 0.09, sides: 6, c(shirts[Int.random(in: 0..<shirts.count, using: &rng)]), uv: body)
        }
        // Arms with an elbow, in a mix of poses: cheering, waving, clapping, or down by their sides. Upper arm
        // and forearm are about 0.3 and 0.26 of the figure's scale, so a raised hand ends a little above the
        // head, as a real one does. The shader sways moving hands sideways rather than stretching them up.
        let up = SIMD3<Float>(0, 1, 0)
        let sleeves = Double.random(in: 0..<1, using: &rng) < 0.5
        func arm(_ s: Float, _ toElbow: SIMD3<Float>, _ toHand: SIMD3<Float>, moves: Bool) {
            let shoulder = p + SIMD3(0, 1.32 * h, 0) + along * (0.21 * s)
            let elbow = shoulder + simd_normalize(toElbow) * (0.30 * h)
            let hand = elbow + simd_normalize(toHand) * (0.26 * h)
            let i0 = m.vertexCount
            m.beam(shoulder, elbow, width: 0.085, shirt, uv: body)
            m.beam(elbow, hand, width: 0.075, sleeves ? shirt : skin, uv: body)
            m.blob(hand + simd_normalize(toHand) * 0.035, radius: SIMD3(repeating: 0.05), skin, rng: &rng, jitter: 0.05, uv: body)
            guard moves else { return }
            let reach = 0.56 * h + 0.06
            for k in i0..<m.vertexCount {
                let wgt = min(max(simd_distance(m.positions[k], shoulder) / reach, 0), 1)
                m.uvs[k] = SIMD2(phase, 3 + wgt * 0.98)
            }
        }
        func down(_ s: Float) { arm(s, -up + along * (0.12 * s) + toRoad * 0.03, -up + along * (0.04 * s) + toRoad * 0.14, moves: false) }
        let pose = Double.random(in: 0..<1, using: &rng)
        // The figure drawn in code keeps the poses its file (Base/models/people/spectator.obj) was exported with: it's
        // only drawn with `-bikar-coded-crowd` (or without Bikar's people), and ModelParityTests holds it to the file.
        // The crowd's mix (`crowdCheers`, `crowdWaves`) is Bikar's people's.
        if pose < 0.45 {
            for s: Float in [-1, 1] { arm(s, up * 0.7 + along * (0.6 * s) + toRoad * 0.15, up * 0.95 + along * (0.2 * s) + toRoad * 0.1, moves: true) }
        } else if pose < 0.65 {
            let s: Float = Bool.random(using: &rng) ? 1 : -1
            arm(s, up * 0.55 + along * (0.75 * s) + toRoad * 0.1, up - along * (0.1 * s) + toRoad * 0.1, moves: true)
            down(-s)
        } else if pose < 0.85 {
            for s: Float in [-1, 1] { arm(s, -up * 0.75 + along * (0.25 * s) + toRoad * 0.35, up * 0.35 + toRoad * 0.9 - along * (0.45 * s), moves: true) }
        } else {
            down(-1)
            down(1)
        }
        // Some wave flags.
        if Double.random(in: 0..<1, using: &rng) < 0.22 {
            crowdFlag(&m, top: p + SIMD3(0, 2.6 * h, 0) + along * 0.35, along: along, colour: c(shirts[Int.random(in: 0..<shirts.count, using: &rng)]), phase: phase)
        }
        ch.animated.append(m)
    }

    /// A flag on a pole, its top at `top`, the cloth flying along `along` in `colour`: the base's `crowd-flag` model (its
    /// pole, and its `flag` part, the cloth, painted with its `paint` tint). The pole bobs with its holder (kind 2, the
    /// same `phase`), standing as the file has it; the cloth (channel 5) turns to fly along the road, jumps with them
    /// and flutters from the pole outwards (its weight 0 at the pole, 0.98 at the free end).
    /// `still`: held by one of the crowd's people (`CrowdRig`), whose hand holds it where it is: the pole stands still
    /// and the cloth only flutters (its phase 2 or more).
    static func crowdFlag(_ m: inout MeshData, top: SIMD3<Float>, along: SIMD3<Float>, colour: SIMD3<Float>, phase: Float, still: Bool = false) {
        guard let flag = crowdFlagPieces else { return }
        let yaw = atan2(-along.z, along.x)
        for piece in flag {
            let t: simd_float4x4 = piece.cloth ? .place(top + piece.pivot, yaw: yaw) : .place(top + piece.pivot)
            var mesh = piece.mesh
            if still && !piece.cloth { mesh.uvs = Array(repeating: .zero, count: mesh.positions.count) }
            m.append(mesh, t, tint: piece.tint ? colour : .one, phase: still ? (piece.cloth ? 2 + phase : nil) : phase)
        }
    }

    /// The crowd's flag (`crowd-flag.obj`), its pieces with the crowd shader's flags on them; nil if it isn't there.
    static let crowdFlagPieces: [(mesh: MeshData, pivot: SIMD3<Float>, cloth: Bool, tint: Bool)]? = {
        guard let model = ModelLibrary.model("base:crowd-flag") else { return nil }
        var out: [(mesh: MeshData, pivot: SIMD3<Float>, cloth: Bool, tint: Bool)] = []
        for part in model.parts {
            let cloth = part.name == "flag"
            let reach = part.pieces.flatMap(\.mesh.positions).map(\.x).max() ?? 1
            for piece in part.pieces {
                var mesh = piece.mesh
                for k in mesh.positions.indices {
                    mesh.uvs[k] = cloth ? SIMD2(0, 5 + min(max(mesh.positions[k].x / max(reach, 0.01), 0), 1) * 0.98) : SIMD2(0, 2)
                }
                out.append((mesh, part.pivot, cloth, piece.tint != nil))
            }
        }
        return out
    }()

    // MARK: The crowd's people

    /// Every spectator drawn in code (`-bikar-coded-crowd`), rather than from the authored people's models.
    static let codedCrowd = ProcessInfo.processInfo.arguments.contains("-bikar-coded-crowd")

    /// What outfits.json's parts (the Blender models' material names) are in the people's files: the tints the crowd
    /// sets per spectator.
    static let outfitSlots: [String: String] = ModelAsset.slots

    /// The arms' materials, in the people's files.
    static let armSlots = ["clothes-sleeve", "skin-forearm", "skin-hand"]

    /// How far from the road's centre line the crowd's front row stands: the full authored people stand here, close
    /// enough to be seen as people (about 700 triangles each, half of them the head); their middle versions (about 190)
    /// fill the rows behind. Behind barriers that's the first 0.8 m of the crowd, elsewhere the first 1.7.
    static let frontRow = RouteMap.halfWidth + 2.6

    /// How many of the front row are the full people close to (`CrowdMesh`: about 750 triangles each, to the middle version's
    /// 240): all of them, as only the few dozen metres round you are drawn so; a third on a 4 GB device.
    static let fullShare: Float = MapMemory.tight ? 1.0 / 3 : 1

    /// One of the crowd's people (the base's man, woman or child, or a country's own: the spacesuits) made ready for
    /// the crowd in one pose: each part (by its tint, or its material) in its vertex colours, a tint's with the colour
    /// it has in the model beside it, so an outfit or a complexion can tint it, and the crowd shader's flags in its texture coordinates (`WorldShaders.animate`): kind 2 for the body, which
    /// bobs and now and then jumps; kind 3 for the arms, weighted by the distance from the shoulder, so the hands move most.
    struct CrowdPerson: Sendable {
        var parts: [(name: String, colour: SIMD3<Float>, mesh: MeshData)] = []
    }

    /// The crowd's people, by kind: the base's `man`, `woman` and `child` (`crowdKind`).
    static let peopleModels = ["base:man", "base:woman", "base:child"]

    /// Who a spectator is, from a draw of 0..<20: nine men, nine women and two children in every twenty, so a child is
    /// one in ten. An index into `peopleModels` (and `crowdPeople`).
    static func crowdKind(_ draw: Int) -> Int { draw < 9 ? 0 : (draw < 18 ? 1 : 2) }

    /// The poses a map's own crowd whose models the crowd's shader can't move (`CrowdRig.make`) stands in, as
    /// `crowdPose`'s lifts (left arm, right arm): cheering with both arms up, waving one, arms down (last).
    static let crowdPoses: [(Float, Float)] = [(-2.5, 2.5), (0, 2.75), (0, 0)]

    /// How the crowd stands: most watch; one in fifty cheers with both arms up (two in five of them jumping too) and one
    /// in twenty waves an arm, as the riders come near; some of those hold up a flag instead.
    static let crowdCheers = 0.02
    static let crowdWaves = 0.05

    /// The authored people (`peopleModels`), made ready for the crowd's shader to move (`CrowdRig`); never in a heavy most
    /// detailed version (`ModelLibrary.many`), for there are hundreds of them. Empty when the
    /// models aren't in the bundle (the crowd is then all drawn in code).
    static let crowdPeople: [CrowdRig.Person] = peopleModels.compactMap { ModelLibrary.many($0).flatMap { CrowdRig.make($0) } }

    /// The same people's middle versions (`<name>.mid.obj`, about 200 triangles: their clothes and limbs in fewer sides
    /// and a plainer head), for the crowd beyond the full people. Index for index with `crowdPeople`; the full models
    /// stand in for any that aren't in the bundle.
    static let crowdPeopleMid: [CrowdRig.Person] = peopleModels.compactMap { ref in
        (ModelLibrary.model(ref, .mid) ?? ModelLibrary.many(ref)).flatMap { CrowdRig.make($0) }
    }

    /// The crowds some countries have in place of the authored people (Base/crowds.json: the spacesuits on Mars), by
    /// country: each model made ready for the crowd's shader as the people are (those it can't move left out), its
    /// height to its crown, and how its copies vary.
    static let countryCrowds: [String: (people: [CrowdRig.Person], heights: [Float], crowd: CrowdBook.Crowd)] = {
        guard let url = Bundle.main.url(forResource: "crowds", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "crowds", withExtension: "json"),
              let data = try? Data(contentsOf: url), let book = try? CrowdBook.read(data) else { return [:] }
        var out: [String: (people: [CrowdRig.Person], heights: [Float], crowd: CrowdBook.Crowd)] = [:]
        for (country, crowd) in book.crowds {
            let people = crowd.models.compactMap { ModelLibrary.many($0.contains(":") ? $0 : "base:" + $0).flatMap { CrowdRig.make($0) } }
            guard !people.isEmpty else { continue }
            out[country] = (people, people.map(\.height), crowd)
        }
        return out
    }()

    /// What a spectator does (`CrowdRig.Action`), from the crowd's draw `pose` (0..<1) and their own draws (`own`):
    /// cheering (one in fifty, two in five of those jumping too), waving an arm (one in twenty) or, if `flag`, holding
    /// up a flag; most of the rest watch with their arms loose, their hands in their pockets or on their hips, or their arms
    /// folded, more clap as the riders come, and some point them out (not on Smooth), where `bends` (the model's elbows bend).
    /// `rail`: a grown-up who's come to lean on the barrier in front of them.
    static func crowdAction(pose: Double, flag: Bool, bends: Bool, rail: Bool = false, own: inout SeededRNG) -> CrowdRig.Action {
        if flag { return .flag }
        if pose < crowdCheers { return pose < crowdCheers * 0.4 ? .jump : .cheer }
        if pose < crowdCheers + crowdWaves { return Bool.random(using: &own) ? .waveRight : .waveLeft }
        guard bends else { return .watch }
        let r = Double.random(in: 0..<1, using: &own)
        let point: CrowdRig.Action = RoadsideScenes.level == .smooth ? .clap : .pointRight
        if rail { return r < 0.76 ? .lean : (r < 0.93 ? .clap : point) }
        return r < 0.27 ? .watch : (r < 0.61 ? .clap : (r < 0.73 ? point : (r < 0.81 ? .hips : (r < 0.90 ? .folded : .pockets))))
    }

    /// Which of faces.png's faces a spectator wears: open-mouthed or smiling cheering and waving, smiling or not
    /// clapping, and watching any but the shouting one (the heavier brows and shaved beard's shadow on a man only).
    static func crowdFace(_ action: CrowdRig.Action, man: Bool, own: inout SeededRNG) -> Int {
        switch action {
        case .cheer, .jump, .waveRight, .waveLeft: Bool.random(using: &own) ? 3 : 1
        case .clap, .pointRight, .pointLeft: Bool.random(using: &own) ? 1 : 0
        default: man && Int.random(in: 0..<3, using: &own) == 0 ? 2 : Int.random(in: 0..<2, using: &own)
        }
    }

    /// One of a country's own crowd (`countryCrowds`) facing the road: one of its models, its size and colours drawn as
    /// the crowd's `vary` says, as many as its `flags` share holding up a flag, and the rest doing what a crowd does
    /// (`crowdAction`). False if the country has none.
    static func countryPerson(_ ch: inout Chunk, _ p: SIMD3<Float>, country: String, detailed: Bool = true, rail: Bool = false, toRoad: SIMD3<Float>, along: SIMD3<Float>, rng: inout SeededRNG) -> Bool {
        guard let crowd = countryCrowds[country], !crowd.people.isEmpty else { return false }
        let phase = Float.random(in: 0...1, using: &rng)
        let i = Int.random(in: 0..<crowd.people.count, using: &rng)
        let (scale, tints) = crowd.crowd.vary.draw(&rng)
        let holds = Float.random(in: 0..<1, using: &rng) < crowd.crowd.flags
        // Their own draws, seeded from the crowd's (which are drawn the same whatever these are, so the rest of the
        // chunk doesn't move).
        var own = SeededRNG(seed: UInt64(phase.bitPattern) << 32 | UInt64(i) | 0xC0DE_0000)
        let pose = Double.random(in: 0..<1, using: &own)
        let action = crowdAction(pose: pose, flag: holds, bends: crowd.people[i].forearms, rail: rail, own: &own).pointing(toRoad: toRoad, along: along)
        let levels = countryLevels[country]
        ch.people.append(CrowdCopy(full: crowd.people[i], mid: levels?.mid[i] ?? crowd.people[i], far: levels?.far[i] ?? crowd.people[i], ref: levels?.refs[i],
                                   p: p, yaw: yawFacing(SIMD2(toRoad.x, toRoad.z)), scale: scale, tints: tints, phase: Int(phase * 63.99) & ~CrowdRig.printed, action: action, face: 0,
                                   detailed: detailed,
                                   flag: holds ? .init(along: along, colour: c(shirts[Int.random(in: 0..<shirts.count, using: &rng)]), phase: phase) : nil,
                                   mirrored: Bool.random(using: &own)))
        return true
    }

    // MARK: A map's own crowd

    /// A map's own crowd for one country (its crowds.json, `CrowdBook`): each model made ready for the crowd's shader
    /// (`rigs`, in full, and `rigsMid`, its middle version, `.mid.obj`, or the full one), or where it can't be, posed
    /// three ways (cheering with both arms up, waving one, arms down: its `arm-left` and `arm-right` turned up about their
    /// shoulders); its height to its crown, and how its copies vary.
    struct MapCrowd: Sendable {
        var people: [[CrowdPerson]]
        var mid: [[CrowdPerson]]
        var rigs: [CrowdRig.Person?] = []
        var rigsMid: [CrowdRig.Person?] = []
        var rigsFar: [CrowdRig.Person?] = []
        var heights: [Float]
        var crowd: CrowdBook.Crowd
    }

    /// The map's crowd in the country of road `road` at `s` (its biome's crowd, or its "all"); nil for a map without
    /// one there.
    static func mapCrowd(_ w: WorldModel, road: Road, s: Double) -> MapCrowd? {
        let crowds = mapCrowds(w)
        guard !crowds.isEmpty else { return nil }
        return crowds["\(w.dominant(w.biomeWeights(line: road.id, s: s)))"] ?? crowds["all"]
    }

    private static let mapCrowdCache = LockedBox<(key: String, crowds: [String: MapCrowd])?>(nil)

    /// A world's map's own crowd book (its crowds.json: in an added map's folder, or a built-in pack's) and the library
    /// its models' bare names are in; nil for a map without one.
    static func mapCrowdBook(_ w: WorldModel) -> (book: CrowdBook, library: String)? {
        let design = w.design
        let url: URL? = MapPlacements.installedFolder(design.id).map { $0.appendingPathComponent("crowds.json") }
            ?? design.dataFile.flatMap { ModelNames.isValid($0) ? Bundle.main.url(forResource: "crowds", withExtension: "json", subdirectory: "Maps/" + $0) : nil }
        guard let url, let library = MapPlacements.library(design), let data = try? Data(contentsOf: url), let book = try? CrowdBook.read(data) else { return nil }
        return (book, library)
    }

    /// A world's map crowds by country, read once (`mapCrowdBook`).
    static func mapCrowds(_ w: WorldModel) -> [String: MapCrowd] {
        if let hit = mapCrowdCache.withLock({ $0 }), hit.key == w.key { return hit.crowds }
        var out: [String: MapCrowd] = [:]
        if let (book, library) = mapCrowdBook(w) {
            for (country, crowd) in book.crowds {
                let refs = crowd.models.map { $0.contains(":") ? $0 : library + ":" + $0 }
                let models = refs.compactMap { ModelLibrary.many($0) }
                guard models.count == refs.count, !models.isEmpty else { continue }
                let people = models.map { m in crowdPoses.map { crowdPose(m, lift: $0, glows: true) } }
                let mid = zip(refs, models).map { ref, m in crowdPoses.map { crowdPose(ModelLibrary.model(ref, .mid) ?? m, lift: $0, glows: true) } }
                let rigs = models.map { CrowdRig.make($0, glows: true) }
                let rigsMid = zip(refs, models).map { ref, m in CrowdRig.make(ModelLibrary.model(ref, .mid) ?? m, glows: true) }
                let heights = models.map { m in m.parts.flatMap { part in part.pieces.flatMap { $0.mesh.positions.map { $0.y + part.pivot.y } } }.max() ?? 1.75 }
                out[country] = MapCrowd(people: people, mid: mid, rigs: rigs, rigsMid: rigsMid, rigsFar: refs.map { CrowdRig.far($0, glows: true) }, heights: heights, crowd: crowd)
            }
        }
        ModelLibrary.onRelease("map-crowds") { mapCrowdCache.withLock { $0 = nil } }
        mapCrowdCache.withLock { $0 = (w.key, out) }
        return out
    }

    /// One of a map's own crowd facing the road (`front`: in the front row, in full; behind it, its middle version): one
    /// of its models doing what a crowd does (`crowdAction`; or, a model the crowd's shader can't move, in one of the
    /// three poses), its size and colours drawn as the crowd's `vary` says, and as many as its `flags` share of those
    /// with an arm up holding up a flag.
    static func mapPerson(_ ch: inout Chunk, _ p: SIMD3<Float>, crowd: MapCrowd, front: Bool, rail: Bool = false, toRoad: SIMD3<Float>, along: SIMD3<Float>,
                          rng: inout SeededRNG) {
        let phase = Float.random(in: 0...1, using: &rng)
        let i = Int.random(in: 0..<crowd.people.count, using: &rng)
        let pose = Double.random(in: 0..<1, using: &rng)
        let k = pose < crowdCheers ? 0 : (pose < crowdCheers + crowdWaves ? 1 : 2)
        let (scale, tints) = crowd.crowd.vary.draw(&rng)
        if i < crowd.rigs.count, let rig = crowd.rigs[i] {
            let holds = k < 2 && Float.random(in: 0..<1, using: &rng) < crowd.crowd.flags
            var own = SeededRNG(seed: (UInt64(phase.bitPattern) << 32 | UInt64(i)) ^ pose.bitPattern)
            let action = crowdAction(pose: pose, flag: holds, bends: rig.forearms, rail: rail, own: &own).pointing(toRoad: toRoad, along: along)
            let mid = i < crowd.rigsMid.count ? crowd.rigsMid[i] ?? rig : rig
            ch.people.append(CrowdCopy(full: rig, mid: mid, far: (i < crowd.rigsFar.count ? crowd.rigsFar[i] : nil) ?? mid, p: p,
                                       yaw: yawFacing(SIMD2(toRoad.x, toRoad.z)), scale: scale, tints: tints, phase: Int(phase * 63.99) & ~CrowdRig.printed, action: action,
                                       face: crowdFace(action, man: false, own: &own), detailed: front,
                                       flag: holds ? .init(along: along, colour: c(shirts[Int.random(in: 0..<shirts.count, using: &rng)]), phase: phase) : nil,
                                       mirrored: Bool.random(using: &own)))
            return
        }
        let t = simd_float4x4.place(p, yaw: yawFacing(SIMD2(toRoad.x, toRoad.z)), scale: scale)
        for part in (front ? crowd.people : crowd.mid)[i][k].parts { ch.animated.append(part.mesh, t, tint: tints[part.name] ?? part.colour, phase: phase) }
        if k < 2, Float.random(in: 0..<1, using: &rng) < crowd.crowd.flags {
            var flag = MeshData()
            crowdFlag(&flag, top: p + SIMD3(0, crowd.heights[i] * scale * 2.6 / 1.75, 0) + along * 0.35, along: along,
                      colour: c(shirts[Int.random(in: 0..<shirts.count, using: &rng)]), phase: phase)
            ch.animated.append(flag)
        }
    }

    /// A dog to stand beside the odd spectator (the base's `dog`), in its far version: they're baked into the roadside, drawn
    /// the same however far off, and a finish's hundred in full would be more triangles than all its people.
    static let crowdDog: MeshData? = (ModelLibrary.model("base:dog", .far) ?? ModelLibrary.model("base:dog"))?.merged

    /// The model in a pose: its `arm-left` and `arm-right` turned up about their shoulders (their pivots) by `lift`
    /// (radians, about the axis from front to back: out and up in a V), each tint's part with its colour beside it,
    /// so an outfit or a complexion can tint it (the faces' vertex colours shade it), and the crowd shader's flags in its texture coordinates
    /// (`WorldShaders.animate`): kind 2 for the body, which bobs and now and then jumps; kind 3 for the arms, weighted
    /// by the distance from the shoulder, so the hands move most.
    /// `glows`: its glowing pieces too (a map's crowd: an ember, lava cracks), as bright as they glow, lit with the rest.
    private static func crowdPose(_ m: ModelLibrary.Model, lift: (Float, Float), glows: Bool = false) -> CrowdPerson {
        var out = CrowdPerson()
        for part in m.parts {
            let side: Int? = part.name == "arm-left" ? 0 : part.name == "arm-right" ? 1 : nil
            let angle: Float = side.map { [lift.0, lift.1][$0] } ?? 0
            let reach: Float = max(part.pieces.flatMap(\.mesh.positions).map { simd_length($0) }.max() ?? 0, 0.05)
            let c = cos(angle), s = sin(angle), pivot = part.pivot
            for piece in part.pieces where piece.glow == 0 || glows {
                var mesh = piece.mesh
                if piece.glow > 0 { for k in mesh.colors.indices { mesh.colors[k] *= SIMD4(piece.glow, piece.glow, piece.glow, 1) } }
                for k in mesh.positions.indices {
                    let d = mesh.positions[k]
                    guard side != nil else { mesh.uvs[k] = SIMD2(0, 2); mesh.positions[k] = pivot + d; continue }
                    mesh.uvs[k] = SIMD2(0, 3 + min(simd_length(d) / reach, 1) * 0.98)
                    mesh.positions[k] = angle != 0 ? pivot + SIMD3(d.x * c - d.y * s, d.x * s + d.y * c, d.z) : pivot + d
                }
                // Its vertex colours stay (a tint's shading, or a plain piece's own colours), with a tint's colour
                // beside it for an outfit or a complexion to replace.
                out.parts.append((piece.tint ?? piece.material, piece.tint == nil ? .one : piece.colour, mesh))
            }
        }
        return out
    }

    /// Outfits and complexions for the crowd's people (outfits.json, beside the models): sRGB hex by part, "skin" for
    /// bare skin; and the hair some have in place of their complexion's (`hair`), and some grown-ups' grey (`grey`).
    private struct Wardrobe: Decodable {
        /// (`retro`: the eighties', on Bikar's own island alone but for a model's; `model`: one of the crowd's models', worn whole by nobody else.)
        struct Outfit: Decodable { let colours: [String: String]; let retro: Bool?, model: String? }
        struct Complexion: Decodable { let skin: String; let hair: String }
        let outfits: [Outfit]
        let people: [Complexion]
        let hair: [String]?
        let grey: [String]?
        let hats: [String]?
        let umbrellas: [String]?
        let crowd: [Kind]?
        let held: Held?
        /// How many of those in a plain top have a print on it.
        let prints: Double?
        /// How many off the island, where nobody wears a map's kit, may come out in the eighties' clothes (`Kind.retro`).
        let eighties: Double?

        /// One of the crowd's models: who it is (`of`: man, woman or child), how often it's drawn among them in each weather,
        /// whether it's a coat or a jacket (`warm`: its outfit then has long sleeves), and how many of them are grey.
        /// `open`: a jacket worn open over a top of another colour (`unders`); `carries`: someone with a child on their shoulders;
        /// `seated`: someone in a folding chair, at the front where there's no barrier.
        struct Kind: Decodable {
            let model: String, of: String, share: [String: Double], warm: Bool?, grey: Double?, retro: Bool?
            let open: Bool?, carries: Bool?, seated: Bool?
        }
        /// The colours of the tops under open jackets.
        let unders: [String]?
        /// The colours of the eighties' headbands and visors.
        let neons: [String]?
        /// How many of those with a hand free have a phone out to film, or hold up a painted sign; how many in the rain are under
        /// an umbrella; and how many on the island have a cassette player on their shoulder.
        struct Held: Decodable { let phones: Double, umbrellas: Double, signs: Double?, stereos: Double? }
    }

    /// What the crowd has dressed for: a fair day, the cool of the night, of early morning or up in the mountains, the snow, or
    /// the rain.
    enum CrowdWeather: String, CaseIterable, Sendable { case fair, cool, cold, wet }

    /// Whether it's Bikar's own island, where a good part of the crowd is out in the eighties' clothes: a real city, or
    /// a map someone has added, keeps to modern clothes.
    static func isHoliday(_ w: WorldModel) -> Bool { w.city == nil && MapPlacements.installedFolder(w.design.id) == nil }

    static func crowdWeather(_ w: WorldModel, _ country: Biome, height: Float) -> CrowdWeather {
        if country == .snow || (country == .alpine && height > w.snowline - 60) { return .cold }
        if w.plan.weather == .rain, !w.plan.isMars { return .wet }
        return w.plan.time == .night || w.plan.time == .sunrise || country == .alpine ? .cool : .fair
    }

    /// One of the crowd's models made ready at each of its levels.
    struct CrowdKind: Sendable {
        var ref: String
        /// Its share of the men, the women or the children in each weather.
        var share: [CrowdWeather: Double]
        var warm = false, grey = 0.0, retro = false, open = false, carries = false, seated = false
        var full: CrowdRig.Person, mid: CrowdRig.Person, far: CrowdRig.Person
    }

    /// The men, the women and the children there are (outfits.json's `crowd`), by `crowdKind`'s number: `peopleModels`' three
    /// alone where the book lists none.
    static let crowdKinds: [[CrowdKind]] = peopleModels.enumerated().map { i, plain in
        guard crowdPeople.count == peopleModels.count, crowdPeopleMid.count == peopleModels.count else { return [] }
        let kinds = (wardrobe?.crowd ?? []).filter { "base:" + $0.of == plain }.compactMap { k -> CrowdKind? in
            let ref = "base:" + k.model
            let share = Dictionary(uniqueKeysWithValues: CrowdWeather.allCases.map { ($0, max(k.share[$0.rawValue] ?? 0, 0)) })
            if ref == plain { return CrowdKind(ref: ref, share: share, full: crowdPeople[i], mid: crowdPeopleMid[i], far: crowdPeopleFar[i]) }
            guard let full = ModelLibrary.many(ref).flatMap({ CrowdRig.make($0) }) else { return nil }
            let mid = ModelLibrary.model(ref, .mid).flatMap { CrowdRig.make($0) } ?? full
            return CrowdKind(ref: ref, share: share, warm: k.warm ?? false, grey: k.grey ?? 0, retro: k.retro ?? false,
                             open: k.open ?? false, carries: k.carries ?? false, seated: k.seated ?? false, full: full, mid: mid, far: CrowdRig.far(ref) ?? mid)
        }
        return kinds.isEmpty ? [CrowdKind(ref: plain, share: [:], full: crowdPeople[i], mid: crowdPeopleMid[i], far: crowdPeopleFar[i])] : kinds
    }

    /// One of `kinds` for the weather, each as often as its share says.
    private static func pick(_ kinds: [CrowdKind], _ weather: CrowdWeather, _ rng: inout SeededRNG) -> CrowdKind? {
        let all = kinds.reduce(0) { $0 + ($1.share[weather] ?? 0) }
        guard all > 0 else { return kinds.first }
        var x = Double.random(in: 0..<all, using: &rng)
        return kinds.first { x -= $0.share[weather] ?? 0; return x < 0 } ?? kinds.last
    }

    private static let wardrobe: Wardrobe? = {
        guard let url = Bundle.main.url(forResource: "outfits", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "outfits", withExtension: "json"), let data = try? Data(contentsOf: url),
              let w = try? JSONDecoder().decode(Wardrobe.self, from: data), !w.outfits.isEmpty, !w.people.isEmpty else { return nil }
        return w
    }()

    private static func hexColour(_ s: String) -> SIMD3<Float> { c(UInt32(s.dropFirst(), radix: 16) ?? 0x808080) }

    /// The outfits for the snow: long sleeves and long trousers.
    private static let warmOutfits: [Wardrobe.Outfit] = (wardrobe?.outfits ?? []).filter {
        ($0.colours["arm_skin"] ?? "skin") != "skin" && ($0.colours["trousers_b"] ?? "skin") != "skin" && $0.model == nil
    }

    /// outfits.json's parts below the waist: what a spectator may wear from another outfit than their top's.
    private static let legParts: Set<String> = ["trousers", "trousers_b", "shoes"]

    /// A person's colours by the people's tints (`clothes`, `clothes-legs`, `skin`, `hair`…: outfits.json's parts by
    /// `outfitSlots`). Their top is outfit `top` (outfits.json's, by number) and, as often as not, their trousers or
    /// shorts and shoes another outfit's; each garment a shade lighter or darker than the book has it, so two in one
    /// outfit aren't twins. Their skin is complexion `look`'s, their hair its own or, on some, another natural colour
    /// (`hair`), and on some grown-ups grey. `kit`: a map's kit colours (its skins), one drawn from `rng` for each of
    /// the top outfit's garments in place of the book's (in the parts' order, so every phone draws the same). The
    /// rest of the choices come from `own`, the person's own draws. `cold`: up in the snow, where both outfits are ones with
    /// long sleeves and long trousers (picked with the same draws, so nobody else changes); a map's kit is worn as it is. `retro`: the eighties'
    /// outfits alone, none of them (`false`), or any (nil).
    /// `model`: whose they are (outfits.json's `crowd`): one that has outfits of its own wears one of those, whole.
    /// Nil without outfits.json.
    static func dress(child: Bool, top: Int, look: Int, model: String? = nil, kit: [SIMD3<Float>] = [], cold: Bool = false, retro: Bool? = false, rng: inout SeededRNG, own: inout SeededRNG) -> [String: SIMD3<Float>]? {
        guard let wardrobe else { return nil }
        let mine = kit.isEmpty ? wardrobe.outfits.filter { $0.model != nil && $0.model == model } : []
        func pick(_ i: Int) -> Wardrobe.Outfit {
            if !mine.isEmpty { return mine[i % mine.count] }
            // (A windbreaker's colours, its sleeves in two, are for a windbreaker: on a T-shirt they look like bandaged arms.)
            let all = cold && kit.isEmpty ? warmOutfits : wardrobe.outfits.filter { $0.model == nil && ($0.retro != true || $0.colours["arm_skin"] == "skin") }
            let some = retro.map { want in all.filter { ($0.retro ?? false) == want } } ?? all
            return some.isEmpty ? wardrobe.outfits[i % wardrobe.outfits.count] : some[i % some.count]
        }
        let outfit = pick(top)
        let complexion = wardrobe.people[look % wardrobe.people.count]
        let skin = hexColour(complexion.skin)
        var hair = hexColour(complexion.hair)
        let h = Float.random(in: 0..<1, using: &own)
        if !child, h < 0.04, let grey = wardrobe.grey?.first {
            // (Going grey, no more: who's older has a build of their own, `CrowdKind.grey`.)
            hair = hexColour(grey)
        } else if h > 0.72, let other = wardrobe.hair, !other.isEmpty {
            // (Hair that goes with their skin: the dark half of the list on a dark one.)
            let suits = other.prefix(simd_reduce_add(skin) < 0.75 ? other.count / 2 : other.count)
            hair = hexColour(suits[Int.random(in: 0..<suits.count, using: &own)])
        }
        var colours: [String: SIMD3<Float>] = ["skin": skin, "face": skin, "arm_skin": skin, "arm_hand": skin, "hair": hair]
        if kit.isEmpty {
            let other = Bool.random(using: &own) ? nil : pick(Int.random(in: 0..<wardrobe.outfits.count, using: &own))
            let legs = mine.isEmpty ? other ?? outfit : outfit
            let topShade = Float.random(in: 0.8...1.12, using: &own), legShade = Float.random(in: 0.8...1.12, using: &own)
            func worn(_ hex: String, _ shade: Float) -> SIMD3<Float> { hex == "skin" ? skin : simd_min(hexColour(hex) * shade, SIMD3(repeating: 1)) }
            for (part, value) in outfit.colours where !legParts.contains(part) { colours[part] = worn(value, topShade) }
            for (part, value) in legs.colours where legParts.contains(part) { colours[part] = worn(value, part == "shoes" ? 1 : legShade) }
        } else {
            for (part, value) in outfit.colours.sorted(by: { $0.key < $1.key }) {
                colours[part] = value == "skin" ? skin : kit[Int.random(in: 0..<kit.count, using: &rng)]
            }
        }
        return Dictionary(colours.map { (outfitSlots[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
    }

    /// The colours a map's kits (skins) dress its crowd in: each skin's jersey, accent and shorts.
    static func kitColours(_ skins: [MapSkin]) -> [SIMD3<Float>] {
        skins.flatMap { [$0.color, $0.accent ?? $0.color, $0.shorts ?? 0x1A1A1A] }.map { c($0) }
    }

    /// The spectator drawn in code (`crowdFigure`), as a file: a map that places it itself
    /// (props.json, a scene's piece: Box Hill's climb) gets one of the crowd's people in its place (`standIn`).
    static let codedSpectator = "base:spectator"

    /// One of the crowd's people standing in for `base:spectator` where a map places it at `at` (nil for any other
    /// model, and with `-bikar-coded-crowd`): a man, a woman or, one in ten, a child (`crowdKind`), dressed as the crowd
    /// is (`dress`), and the placement's own colours over that: its `clothes` the whole top (sleeves, and stripes where
    /// the outfit's top is plain), its `clothes-legs` the trousers (the legs too, but for shorts); any other tint as it
    /// says. All drawn from where it stands, so it's the same person every time. Its middle version up close (about the
    /// figure's triangles) and its far version far off (`MapPlacements.putPerson`).
    static func standIn(for ref: String, at: SIMD2<Float>, tints: [String: SIMD3<Float>]) -> (ref: String, tints: [String: SIMD3<Float>])? {
        guard ref == codedSpectator, !codedCrowd, crowdPeople.count == peopleModels.count else { return nil }
        let q = SIMD2<Int64>(Int64((at.x * 4).rounded()), Int64((at.y * 4).rounded()))
        var rng = SeededRNG(seed: UInt64(bitPattern: q.x &* 73_856_093 ^ q.y &* 19_349_663) &+ 0x5EC7)
        let kind = crowdKind(Int.random(in: 0..<20, using: &rng))
        guard let wardrobe else { return nil }
        let top = Int.random(in: 0..<wardrobe.outfits.count, using: &rng), look = Int.random(in: 0..<wardrobe.people.count, using: &rng)
        var own = SeededRNG(seed: rng.next())
        guard var colours = dress(child: kind == 2, top: top, look: look, rng: &rng, own: &own) else { return nil }
        if let shirt = tints["clothes"] {
            if colours["clothes-stripe"] == colours["clothes"] { colours["clothes-stripe"] = shirt }
            if colours["skin-forearm"] != colours["skin"] { colours["skin-forearm"] = shirt }
            colours["clothes"] = shirt
            colours["clothes-sleeve"] = shirt
        }
        if let trousers = tints["clothes-legs"] {
            if colours["clothes-shins"] != colours["skin"] { colours["clothes-shins"] = trousers }
            colours["clothes-legs"] = trousers
        }
        for (name, colour) in tints where name != "clothes" && name != "clothes-legs" { colours[name] = colour }
        return (peopleModels[kind], colours)
    }

    /// One of the authored people in the crowd, facing the road: a man, a woman or, one in ten, a child (`crowdKind`;
    /// `full`: the full model close to, or else the middle version) in one of the builds and coats and hats people come out in
    /// that `weather` (`crowdKinds`), some filming or under an umbrella, dressed from outfits.json (`dress`: a top, trousers or
    /// shorts, a complexion and hair of their own; `kit`, a map's kit colours in place of the outfits'); cheering with
    /// both arms up, waving one arm or the other, or arms down; some with a flag; and now and then (`dog`) a dog beside
    /// them, along the kerb, where nothing else stands. All from the crowd's seeded draws (who, the pose, the outfit,
    /// the complexion, the size: always the same number of draws, so the rest of the chunk doesn't move) and the
    /// person's own, seeded from those: a spectator is the same one every time, on every phone. The kind drawn (an
    /// index into `peopleModels`), or nil if the models or outfits.json aren't there.
    @discardableResult
    static func crowdPerson(_ ch: inout Chunk, _ p: SIMD3<Float>, toRoad: SIMD3<Float>, along: SIMD3<Float>, rng: inout SeededRNG, dog: Bool, full: Bool = true,
                            colours kit: [SIMD3<Float>] = [], child: Bool? = nil, rail: Bool = false, seat: Bool = false, weather: CrowdWeather = .fair, holiday: Bool = false, ground: GroundAt? = nil) -> Int? {
        let people = crowdPeople
        guard !people.isEmpty, crowdKinds.allSatisfy({ !$0.isEmpty }), let wardrobe else { return nil }
        let phase = Float.random(in: 0...1, using: &rng)
        let who = Int.random(in: 0..<20, using: &rng)
        let kind = min(child.map { $0 ? 2 : who % 2 } ?? crowdKind(who), people.count - 1)
        let pose = Double.random(in: 0..<1, using: &rng)
        var own = SeededRNG(seed: (UInt64(phase.bitPattern) << 32 | UInt64(who)) ^ pose.bitPattern)
        let top = Int.random(in: 0..<wardrobe.outfits.count, using: &rng)
        let look = Int.random(in: 0..<wardrobe.people.count, using: &rng)
        // Their build and what they've come out in, and what they hold: more dice of their own, so nobody else's fall otherwise.
        var worn = SeededRNG(seed: (UInt64(phase.bitPattern) << 32 | UInt64(who)) ^ pose.bitPattern ^ 0xC10_7ED)
        // (The eighties are the island's; elsewhere some still come out in them.)
        let dated = Double.random(in: 0..<1, using: &worn) < wardrobe.eighties ?? 0, eighties = holiday || dated && kit.isEmpty
        guard let model = pick(crowdKinds[kind].filter { (eighties || !$0.retro) && (seat || !$0.seated) }, weather, &worn) else { return nil }
        // Dressed, in another outfit if somebody near them is in a top of the same colour (as many draws each time).
        let near = ch.people.suffix(10).filter { simd_distance_squared($0.p, p) < 9 }.compactMap { $0.tints["clothes"] }
        var dressed: [String: SIMD3<Float>]?
        let before = own
        for k in 0..<(kit.isEmpty ? 5 : 1) {
            own = before
            dressed = dress(child: kind == 2, top: top + 7 * k, look: look, model: String(model.ref.dropFirst(5)), kit: kit,
                            cold: model.warm || weather == .cold || weather == .wet, retro: model.retro ? true : holiday ? nil : false, rng: &rng, own: &own)
            guard let top = dressed?["clothes"], near.contains(where: { simd_distance($0, top) < 0.16 }) else { break }
        }
        guard var colours = dressed else { return nil }
        let greying = Double.random(in: 0..<1, using: &worn) < model.grey
        if greying, let hex = wardrobe.grey?.randomElement(using: &worn) { colours["hair"] = hexColour(hex) }
        if let hex = (model.retro || model.carries || model.seated ? wardrobe.neons : wardrobe.hats)?.randomElement(using: &worn) { colours["clothes-hat"] = hexColour(hex) }
        if let hex = wardrobe.umbrellas?.randomElement(using: &worn) { colours["paint"] = hexColour(hex) }
        if model.open, kit.isEmpty, let hex = wardrobe.unders?.randomElement(using: &worn) { colours["clothes-stripe"] = hexColour(hex) }
        // (A sleeve is one colour to the cuff, in a map's kit too.)
        if model.warm, !model.retro, let sleeve = colours["clothes-sleeve"] { colours["skin-forearm"] = sleeve }
        let yaw = yawFacing(SIMD2(toRoad.x, toRoad.z))
        // A grown-up 7% or so either side of the model's height, a child (a smaller model) a little more.
        let scale = Float.random(in: kind == 2 ? 0.86...1.12 : 0.92...1.07, using: &rng)
        // Some of those with an arm in the air hold up a flag instead.
        let holds = pose < crowdCheers + crowdWaves && Double.random(in: 0..<1, using: &rng) < 0.18
        var action = crowdAction(pose: pose, flag: holds, bends: model.full.forearms, rail: rail && kind != 2 && !model.carries && !model.seated, own: &own).pointing(toRoad: toRoad, along: along)
        action = model.carries ? action.carrying : model.seated ? action.sitting : action
        if let held = wardrobe.held, kind != 2, action != .flag, !model.carries, !model.seated {
            let hand = Double.random(in: 0..<1, using: &worn)
            if weather == .wet {
                // (An umbrella needs a metre to itself.)
                let room = !ch.people.suffix(60).contains { $0.action.wide && simd_distance_squared($0.p, p) < 1.05 }
                if hand < held.umbrellas, room, model.full.held[.umbrella] != nil { action = .umbrella }
            } else if action == .watch, hand < held.phones, model.full.held[.film] != nil {
                action = .film
            } else if action == .watch {
                // A painted sign held up, or on the island a cassette player on the shoulder: one to a stretch of the crowd.
                let signs = held.phones + (held.signs ?? 0), stereos = holiday ? held.stereos ?? 0 : 0
                let thing: CrowdRig.Action? = hand >= held.phones && hand < signs ? .sign : hand >= signs && hand < signs + stereos ? .stereo : nil
                // (A sign is for the riders to read as they come.)
                if let thing, model.full.held[thing] != nil, thing != .sign || simd_dot(toRoad, along) < 0.3,
                   !ch.people.suffix(60).contains(where: { $0.action.wide && simd_distance_squared($0.p, p) < 36 }) { action = thing }
            }
        }
        // The eighties' prints are the island's too, on a top of one colour that isn't a coat.
        let plainTop = !model.warm && colours["clothes-stripe"] == colours["clothes"]
        let printed = holiday && plainTop && Double.random(in: 0..<1, using: &worn) < (wardrobe.prints ?? 0)
        ch.people.append(CrowdCopy(full: model.full, mid: model.mid, far: model.far, ref: model.ref, seated: model.seated,
                                   p: p, yaw: yaw, scale: scale, tints: colours,
                                   phase: Int(phase * 63.99) & ~CrowdRig.printed | (printed ? CrowdRig.printed : 0), action: action,
                                   face: crowdFace(action, man: kind == 0, own: &own), detailed: full,
                                   flag: holds ? .init(along: along, colour: c(shirts[Int.random(in: 0..<shirts.count, using: &rng)]), phase: phase) : nil,
                                   mirrored: Bool.random(using: &own)))
        if dog, let dogMesh = crowdDog, Double.random(in: 0..<1, using: &rng) < 0.03 {
            let s: Float = Bool.random(using: &rng) ? 1 : -1
            var at = p + along * (0.6 * s)
            if let ground { at.y = ground(at) }
            let me = Footprint.round(.race, "spectator", at, radius: 0.32, height: 0.7)
            if !ch.standsInSolid(me), !(ch.keepOut?.blocks(me) ?? false) {
                ch.props.append(dogMesh, .place(at, yaw: yawFacing(SIMD2(along.x, along.z) * s) + Float.random(in: -0.3...0.3, using: &rng)))
                ch.note(me)
            }
        }
        return kind
    }
}

extension VehicleModel {
    /// Copies the model into a chunk, standing on `p` facing along `yaw`, its projected textures with their pictures.
    func place(_ ch: inout RouteDressing.Chunk, _ p: SIMD3<Float>, yaw: Float) {
        place(&ch, Self.transform(p, yaw: yaw))
    }

    /// The same at `t` (a vehicle pitched to the road: `RouteDressing.onSlope`).
    func place(_ ch: inout RouteDressing.Chunk, _ t: simd_float4x4) {
        ch.props.append(props, t)
        ch.glow.append(glow, t)
        for (key, m) in textured { ch.textured[key, default: MeshData()].append(m, t) }
    }
}
