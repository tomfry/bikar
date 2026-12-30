import Foundation
import simd
import BikarCore
import BikarModelKit

/// A map's roadside scenes (AGENTS.md, "roadside.json: scenes along the roads"): the small composed places between its
/// villages and landmarks, a farm with its yard, a fishermen's beach, a sawmill in a clearing, a fuel stop, set down
/// along every road of the map so a rider knows where they are at a glance. What the scenes are, where each may stand
/// and which a country deals is the map's data (its roadside.json and the scene files it names); this is the engine
/// that plans and draws them, and it knows no map.
///
/// Where they stand is planned once for a world (`plan`): the places that deserve one first (junctions, the tops of
/// climbs, the land end of each bridge, the edges of the villages), then each road walked end to end, a larger scene
/// every few hundred metres and a small one between, never the same twice running and never at a fixed interval. A
/// scene is only set down where the ground allows: level enough, dry, clear of every road, of the villages and the
/// landmarks, of the roadside's own furniture, and of each other. The trees keep out of a scene's ground (`blocks`,
/// asked by the terrain's scatter), so a hut stands in a clearing rather than in a trunk.
///
/// Each road chunk draws the scenes along it into its own meshes (`dress`): each scene's pieces stand on the ground
/// under their own spots, and a model's `stand` parts and `drape` faces on theirs. `-bikar-no-scenes` leaves them all
/// out, to see or measure what they add.
enum RoadsideScenes {
    static let enabled = !ProcessInfo.processInfo.arguments.contains("-bikar-no-scenes")
    typealias V3 = SIMD3<Float>

    /// The ride's graphics level: a piece whose `from` is above it isn't drawn, and below Spectacular the people and cars
    /// of the scenes are their middle versions. Set as a ride's world is built, as `ModelLibrary.prefersHi` is.
    static var level: GraphicsQuality {
        get { levelBox.withLock { $0 } }
        set { levelBox.withLock { $0 = newValue } }
    }
    private static let levelBox = LockedBox<GraphicsQuality>(.spectacular)

    /// A map's roadside book, its scene files and the library its models go by.
    struct Content: Sendable {
        let library: String
        let book: RoadsideBook
        public let scenes: [String: PropScene]
    }

    /// One scene: what it is, where its middle is, and the frame it's built in (x away from the road, z along it).
    struct Site: Sendable {
        var kind: String
        var p: SIMD2<Float>
        var yaw: Float
        var radius: Float
        /// From the road's centre line to the scene's middle.
        var roadDist: Float
        var seed: UInt64
        var road: Int
        var s: Double
        /// Which side of the road it's on (1 right, −1 left).
        var side: Float
        var biome: Biome
        var snowy: Bool
        var flavour: String
        /// A junction's arms: the way each road leaves it (world yaw).
        var arms: [Float] = []
        /// The scene file that draws it, and the arms' model, if it has arms.
        var scene: String = ""
        var arm: RoadsideBook.Arms?
    }

    struct Plan: Sendable {
        fileprivate(set) var sites: [Site] = []
        fileprivate var byChunk: [Int: [Int]] = [:]
        /// Ground the scenes stand on (x, z, radius), for the trees to keep out of.
        fileprivate var blockers: [SIMD3<Float>] = []
        fileprivate var cells: [Int: [Int32]] = [:]

        private static let cell: Float = 64
        private static func key(_ i: Int, _ j: Int) -> Int { (i &* 73_856_093) ^ (j &* 19_349_663) }

        /// Whether `p` is on a scene's ground (or within `margin` of it).
        func blocks(_ p: SIMD2<Float>, margin: Float = 0) -> Bool {
            guard !cells.isEmpty else { return false }
            let i = Int((p.x / Self.cell).rounded(.down)), j = Int((p.y / Self.cell).rounded(.down))
            guard let list = cells[Self.key(i, j)] else { return false }
            for n in list {
                let b = blockers[Int(n)]
                let dx = b.x - p.x, dz = b.y - p.y, r = b.z + margin
                if dx * dx + dz * dz < r * r { return true }
            }
            return false
        }

        fileprivate mutating func block(_ p: SIMD2<Float>, _ r: Float) {
            let n = Int32(blockers.count)
            blockers.append(SIMD3(p.x, p.y, r))
            let reach = r + 14
            let i0 = Int(((p.x - reach) / Self.cell).rounded(.down)), i1 = Int(((p.x + reach) / Self.cell).rounded(.down))
            let j0 = Int(((p.y - reach) / Self.cell).rounded(.down)), j1 = Int(((p.y + reach) / Self.cell).rounded(.down))
            for j in j0...j1 { for i in i0...i1 { cells[Self.key(i, j), default: []].append(n) } }
        }

        fileprivate static func chunk(_ road: Int, _ k: Int) -> Int { (road + 8) &* 8192 &+ k }
        func sites(road: Int, chunk k: Int) -> [Site] { (byChunk[Self.chunk(road, k)] ?? []).map { sites[$0] } }
    }

    // MARK: The map's content

    private static let contents = LockedBox<[String: Content?]>([:])

    /// A world's map's roadside book and scenes (its folder's roadside.json and scenes/), read once; nil for a map
    /// without one.
    static func content(_ w: WorldModel) -> Content? {
        let design = w.design
        guard let library = MapPlacements.library(design) else { return nil }
        if let hit = contents.withLock({ $0[library] }) { return hit }
        var out: Content?
        if let url = HouseStyles.file(design, "roadside", "json"), let data = try? Data(contentsOf: url) {
            do {
                let book = try RoadsideBook.read(data)
                var scenes: [String: PropScene] = [:]
                for name in book.sceneNames.sorted() {
                    if name.hasPrefix("base:") { scenes[name] = PropScene(model: name); continue }
                    guard MapWad.isName(name), let u = sceneFile(design, name), let d = try? Data(contentsOf: u) else {
                        print("[roadside] \(library): scenes/\(name).json is missing")
                        continue
                    }
                    do { scenes[name] = try PropScene.read(d) } catch { print("[roadside] \(library): scenes/\(name).json doesn't read: \(error)") }
                }
                out = Content(library: library, book: book, scenes: scenes)
            } catch {
                print("[roadside] \(library): roadside.json doesn't read: \(error)")
            }
        }
        contents.withLock { $0[library] = .some(out) }
        return out
    }

    private static func sceneFile(_ design: RouteDesign, _ name: String) -> URL? {
        if let dir = MapPlacements.installedFolder(design.id) {
            let url = dir.appendingPathComponent("scenes").appendingPathComponent(name + ".json")
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        guard let data = design.dataFile, ModelNames.isValid(data) else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Maps/\(data)/scenes")
    }

    /// A model's reference as the library has it: a bare name is the map's own.
    static func ref(_ name: String, _ content: Content) -> String { name.contains(":") ? name : content.library + ":" + name }

    // MARK: The plan

    private static let cache = LockedBox<[String: Plan]>([:])
    private static let building = NSLock()

    /// Every scene in a course's world. Any thread; worked out once and kept for the latest world.
    static func plan(_ w: WorldModel) -> Plan {
        guard enabled, let content = content(w) else { return Plan() }
        if let hit = cache.withLock({ $0[w.key] }) { return hit }
        building.lock()
        defer { building.unlock() }
        if let hit = cache.withLock({ $0[w.key] }) { return hit }
        let t0 = Date()
        var planner = Planner(w, content.book)
        planner.run()
        let plan = planner.plan
        if LaunchFlags.perf {
            var counts: [String: Int] = [:]
            for s in plan.sites { counts[s.kind, default: 0] += 1 }
            let list = counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            print(String(format: "[perf] scenes: %d planned in %.2f s (%@)", plan.sites.count, Date().timeIntervalSince(t0), list))
            for s in plan.sites where s.road == -1 { print("[scene] \(s.kind) \(Int(s.s)) \(s.side > 0 ? "R" : "L") \(s.biome)") }
        }
        cache.withLock { $0 = [w.key: plan] }
        return plan
    }

    /// Whether a tree (or a cottage) at `p` would stand in a scene.
    static func blocks(_ w: WorldModel, _ p: SIMD2<Float>, margin: Float = 0) -> Bool {
        guard enabled, content(w) != nil else { return false }
        return plan(w).blocks(p, margin: margin)
    }

    /// Where the map's set pieces stand (its landmark book's sites, `SetPieces`) and its launch pad, for the scenes
    /// to keep their distance.
    static func landmarkSpots(_ w: WorldModel) -> [SIMD2<Float>] {
        var marks = SetPieces.plan(w).pieces.map { SIMD2($0.origin.x, $0.origin.z) }
        if let pad = SetPieces.padSite(w) { marks.append(pad) }
        return marks
    }

    // MARK: Drawing

    /// Draws the scenes along one chunk of a road into the chunk's meshes.
    static func dress(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, road: Int, from a: Double) {
        guard enabled, let content = content(w) else { return }
        for site in plan(w).sites(road: road, chunk: Int(a / RouteDressing.chunkLength)) {
            draw(&ch, w, site, content)
            // For the clash check: the ground the planner gave it (a strip along the road for the long straight ones).
            let y = w.ground(site.p.x, site.p.y).h
            let straight = Float(content.book.scenes[site.kind]?.straight ?? 0)
            if straight > 0 {
                ch.note(.box(.scene, site.kind, V3(site.p.x, y - 1, site.p.y), V3(2 * site.radius, 13, 2 * straight), yaw: site.yaw))
            } else {
                ch.note(.round(.scene, site.kind, V3(site.p.x, y - 1, site.p.y), radius: site.radius, height: 13))
            }
        }
    }

    /// The height a scene is built from: the water's, for a scene at the water's edge; else the ground's.
    static func base(_ w: WorldModel, _ site: Site, _ spec: RoadsideBook.Scene?) -> Float {
        switch spec?.water {
        case .sea?: return w.waterLevel ?? w.ground(site.p.x, site.p.y).h
        case .lake?:
            if let i = w.lakes.first(containing: site.p), i < w.lakeLevels.count { return w.lakeLevels[i] }
            return w.lakeLevels.first ?? w.ground(site.p.x, site.p.y).h
        case nil: return w.ground(site.p.x, site.p.y).h
        }
    }

    /// One scene into a chunk's meshes: each piece of its scene file at its spot (on the ground under it, or at the
    /// scene's own height when `flat`), turned and sized with the scene; its far version beyond the book's `farDetail`
    /// of the road's edge; a junction's arms down each road.
    static func draw(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ site: Site, _ content: Content) {
        guard let scene = content.scenes[site.scene] else { return }
        let spec = content.book.scenes[site.kind]
        // Its corners' heights are kept: its paths and yards lie on the ground at every level of detail, corners shared.
        var heights: [SIMD2<Float>: Float] = [:]
        let ground: (Float, Float) -> Float = { x, z in
            let q = SIMD2(x, z)
            if let hit = heights[q] { return hit }
            let h = w.ground(x, z).h
            heights[q] = h
            return h
        }
        // Wheels stand on the ground as it's drawn, which on a slope can be a hand's breadth from the world's own.
        lazy var drawn = Landmarks.CityBuild.DrawnGround(w)
        let y0 = base(w, site, spec)
        let cs = cos(site.yaw), sn = sin(site.yaw)
        let hw = RouteMap.halfWidth
        // The map's moving models (life.json) are handed over as copies of their own, not baked into the chunk.
        let moving = MapLife.movingModels(w.design)
        let level = Self.level, light = !GraphicsProfile(level).full
        // One that stands on a hillside whose shadow would be drawn out down it throws none (`Hills.streaks`).
        let out = site.radius * 0.6
        let quiet = spec?.shadow == false || [.zero, SIMD2(out, 0), SIMD2(-out, 0), SIMD2(0, out), SIMD2(0, -out)].contains { (d: SIMD2<Float>) in
            let q = site.p + d, up = SIMD2(ground(q.x + 3, q.y) - ground(q.x - 3, q.y), ground(q.x, q.y + 3) - ground(q.x, q.y - 3)) / 6
            return simd_length(up) > 0.25 && Hills.streaks(w, V3(q.x, ground(q.x, q.y), q.y), up: up)
        }
        for p in scene.pieces where p.drawn(on: level) {
            let lx = Float(p.at.x), lz = Float(p.at.y)
            let q = site.p + SIMD2(lx * cs + lz * sn, lz * cs - lx * sn)
            let y = (p.flat ? y0 : ground(q.x, q.y)) + Float(p.lift)
            let far = site.roadDist + lx - hw > Float(content.book.farDetail)
            let r = ref(p.model, content)
            let t = p.slope ? SlopeSeating.lean(r, at: q, yaw: site.yaw - Float(p.yaw * .pi / 180), scale: Float(p.scale), lift: Float(p.lift)) { drawn.at(SIMD2($0, $1)) }
                : simd_float4x4.place(V3(q.x, y, q.y), yaw: site.yaw - Float(p.yaw * .pi / 180), scale: Float(p.scale))
            if moving.contains(r) {
                ch.moving.append(RouteDressing.Chunk.Moving(model: r, transform: t, tints: p.tint))
                continue
            }
            guard let model = ModelLibrary.model(r, exactly: .near) else { continue }
            let yaw = site.yaw - Float(p.yaw * .pi / 180), k = Float(p.scale)
            // In the village houses' levels of detail (VillageDetail): beyond the book's `farDetail` its far version only.
            func put(_ ref: String, _ t: simd_float4x4, tints: [String: V3] = [:], look: HouseLook? = nil, level: Float? = nil, footings: [String: Float] = [:]) {
                let own = HouseStyles.dressed(ref, look, tints)
                ch.village.put(ref, t, tints: own.tints, builds: own.builds, ground: ground, level: level, footings: footings, fronts: !far, farOnly: far, light: light, still: true, quiet: quiet)
            }
            // Its buildings by their front doors (`HouseSeating`): a piece that is a house, or a yard's in its one model.
            let house = p.flat || p.slope ? (y: y, seat: nil, facts: nil) : HouseSeating.height(r, at: q, yaw: yaw, scale: k, w)
            if let seat = house.seat, let facts = house.facts {
                let look = HouseStyles.placed(r, w, at: V3(q.x, seat.y, q.y))
                put(r, .place(V3(q.x, seat.y + Float(p.lift), q.y), yaw: yaw, scale: k), tints: p.tint, look: look, level: seat.y)
                for (ref, t) in HouseSeating.under(facts, seat, .place(V3(q.x, seat.y, q.y), yaw: yaw), scale: k) { put(ref, t, look: look) }
                continue
            }
            let yard = HouseSeating.footings(r, model, t, yaw: yaw, scale: k, w)
            // (Its buildings in their country's colours, where they wear a house's paints.)
            let look = HouseStyles.placed(r, w, at: V3(q.x, y, q.y))
            put(r, t, tints: p.tint, look: look, footings: yard.levels)
            for (ref, t) in yard.under { put(ref, t, look: look) }
        }
        if let arms = site.arm, let model = ModelLibrary.model(ref(arms.model, content)) {
            let g = ground(site.p.x, site.p.y)
            for (i, a) in site.arms.prefix(arms.most).enumerated() {
                var tints: [String: V3] = [:]
                for (name, list) in arms.tints where !list.isEmpty { tints[name] = list[i % list.count] }
                let t = simd_float4x4.place(V3(site.p.x, g + Float(arms.first - Double(i) * arms.step), site.p.y), yaw: a)
                put(&ch, model, t, tints: tints, ground: ground)
            }
        }
    }

    /// A model copied into a chunk's meshes, standing still: a scene's trees and cacti don't sway (their swaying faces
    /// stay in the swaying things' material, which cuts out their leaf cards, with their weights 0).
    static func put(_ ch: inout RouteDressing.Chunk, _ model: ModelLibrary.Model, _ t: simd_float4x4, tints: [String: V3], ground: @escaping (Float, Float) -> Float) {
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, t, tints: tints, ground: ground)
        ch.props.append(sink.props)
        sink.animated.holdStill()
        ch.animated.append(sink.animated)
        ch.glow.append(sink.glow)
        sink.windows.glazeFlatWindows()
        ch.windows.append(sink.windows)
        ch.halos.append(sink.halos)
        ch.pools.append(sink.pools)
        ch.boards.append(sink.boards)
        for var m in [sink.water, sink.falls, sink.screens] {
            m.uvs = Array(repeating: .zero, count: m.positions.count)
            ch.props.append(m)
        }
        for (key, var m) in sink.textured {
            // A projected texture's faces keep theirs (ModelTextures); a `vt` texture's are drawn in their colours.
            if ModelTextures.isProjected(key) { ch.textured[key, default: MeshData()].append(m); continue }
            m.uvs = Array(repeating: .zero, count: m.positions.count)
            if ModelLibrary.Sink.glows(key) { ch.glow.append(m) } else { ch.props.append(m) }
        }
        ch.lamps += sink.lamps
    }

    /// The scene file (and arms) a site of `kind` is drawn with, from its country, its side of the road and its seed; nil if the book has
    /// none for it.
    static func variant(_ book: RoadsideBook, _ kind: String, flavour: String, biome: Biome, snowy: Bool, side: Float, seed: UInt64)
        -> (scene: String, arms: RoadsideBook.Arms?, curve: Float)? {
        guard let v = book.scenes[kind]?.variant(flavour: flavour, biome: biome, snowy: snowy, side: side < 0 ? -1 : 1), !v.scenes.isEmpty else { return nil }
        let j = Int(seed % UInt64(v.scenes.count))
        // A line's scenes bend in turn: the first the variant's way, the next the other.
        return (v.scenes[j], v.arms, Float(v.curve) * (j % 2 == 0 ? 1 : -1))
    }

    /// A flavour's name in the book (`mediterranean`, `alpine`, `temperate`, `other`).
    static func flavour(_ w: WorldModel, _ p: SIMD2<Float>) -> String { w.flavour(p).map { "\($0)" } ?? "other" }

    // MARK: The planner

    private struct Planner {
        let w: WorldModel
        let book: RoadsideBook
        let hw = RouteMap.halfWidth
        let wl: Float
        let roads: [RouteDressing.Road]
        let landmarks: [SIMD2<Float>]
        /// Where roads meet: a scene keeps well back from a fork's or a junction's mouth, a big one furthest.
        let mouths: [SIMD2<Float>]
        /// Where the race's furniture stands: no scene's ground reaches into its band.
        let zones: RaceZones
        let placed: MapPlacements.Plan
        var plan = Plan()
        var rng = SeededRNG(seed: 77)
        /// The ground as it's drawn, for wheels to stand on.
        let drawn: Landmarks.CityBuild.DrawnGround

        init(_ w: WorldModel, _ book: RoadsideBook) {
            self.w = w
            self.book = book
            drawn = Landmarks.CityBuild.DrawnGround(w)
            wl = w.waterLevel ?? -100_000
            roads = RouteDressing.roads(w)
            zones = RaceZones.of(w)
            placed = MapPlacements.plan(w)
            landmarks = RoadsideScenes.landmarkSpots(w)
            mouths = RoadJunctions.of(w).meetings.filter { $0.kind != .street }.map { SIMD2($0.at.x, $0.at.z) }
        }

        mutating func unit() -> Float { Float.random(in: 0..<1, using: &rng) }
        mutating func range(_ r: ClosedRange<Double>) -> Float {
            r.lowerBound == r.upperBound ? Float(r.lowerBound) : Float.random(in: Float(r.lowerBound)...Float(r.upperBound), using: &rng)
        }

        mutating func run() {
            junctions()
            for i in roads.indices { summits(i) }
            for i in roads.indices { walk(i) }
        }

        func gh(_ p: SIMD2<Float>) -> Float { w.ground(p.x, p.y).h }

        /// The side of the road the sea is on (the nearer shore), or nil with no shore near.
        func seaSide(_ p: SIMD2<Float>, _ r: SIMD2<Float>) -> Float? {
            RouteDressing.shoreSide(w, p, r)
        }

        /// The side the ground climbs away on, or nil where it's much the same both sides.
        func uphill(_ p: SIMD2<Float>, _ r: SIMD2<Float>) -> Float? {
            let a = gh(p + r * 30), b = gh(p - r * 30)
            guard abs(a - b) > 2.5 else { return nil }
            return a > b ? 1 : -1
        }

        /// The roadside's own furniture comes round at set distances (a vineyard every 700 m, a cabin every 1.9 km…:
        /// `RouteDressing.roadside`): whether a scene `reach` metres long at `s` would stand on any of it.
        func reserved(_ biome: Biome, _ road: RouteDressing.Road, _ s: Double, _ reach: Float) -> Bool {
            func near(_ period: Int, _ phase: Int, _ before: Float, _ after: Float) -> Bool {
                let m = (s - Double(phase)).truncatingRemainder(dividingBy: Double(period))
                let d = m < 0 ? m + Double(period) : m
                return d < Double(after + reach) || d > Double(period) - Double(before + reach)
            }
            switch biome {
            case .village:
                if RouteDressing.inVillage(w, road.id, s - 20) || RouteDressing.inVillage(w, road.id, s + 20) { return true }
                return near(700, 350, 5, 22) || near(900, 120, 34, 34) || near(2300, 1500, 8, 8)
            case .coast: return near(560, 300, 6, 6) || near(2900, 1700, 5, 5) || near(420, 0, 2, 34)
            case .forest:
                return near(1900, 400, 14, 14) || near(1300, 650, 7, 7) || near(2200, 1700, 6, 6) || near(1700, 1200, 7, 7)
                    || near(1100, 900, 3, 3) || near(2600, 1300, 5, 5) || near(1500, 700, 2, 2)
            case .desert: return near(3100, 1200, 24, 22)
            case .alpine: return near(800, 500, 3, 3) || near(3300, 2000, 5, 5)
            case .mars:
                return Outposts.reserves(w, road, s, reach: reach) || near(4200, 1500, 30, 8) || near(4200, 3400, 5, 5)
            default: return false
            }
        }

        /// Sets a scene down beside `road` at `s` if the ground there suits it.
        @discardableResult
        mutating func place(_ kind: String, _ road: RouteDressing.Road, _ s: Double, biome: Biome, snowy: Bool, sides only: Float? = nil) -> Bool {
            guard let spec = book.scenes[kind] else { return false }
            let radius = Float(spec.radius), straight = spec.straight
            let len = road.line.length
            guard s > 12, s < len - 12 else { return false }
            let f = road.frame(s)
            let p2 = SIMD2(f.p.x, f.p.z)
            if straight > 0 {
                guard s - straight > 0, s + straight < len,
                      simd_dot(road.frame(s - straight).d, road.frame(s + straight).d) > 0.994,
                      simd_dot(road.frame(s - straight).d, f.d) > 0.997 else { return false }
            }
            guard !reserved(biome, road, s, spec.big ? radius : 2) else { return false }
            var sides: [Float]
            if let only { sides = [only] } else {
                switch spec.side {
                case .either:
                    sides = unit() < 0.5 ? [1, -1] : [-1, 1]
                    // On a coast road the hill's side: the other is the sea's (`SeaViews`).
                    if spec.water == nil, let open = SeaViews.of(w)?.side(road.id, s) { sides = [-open] }
                case .sea:
                    // By the water where there is any; a boatyard's things can stand back from it, a beach can't.
                    if let sea = seaSide(p2, f.r) { sides = [sea] } else {
                        guard spec.anySide else { return false }
                        sides = unit() < 0.5 ? [1, -1] : [-1, 1]
                    }
                case .inland: sides = seaSide(p2, f.r).map { [-$0] } ?? [1, -1]
                case .uphill: sides = uphill(p2, f.r).map { [$0] } ?? (unit() < 0.5 ? [1, -1] : [-1, 1])
                case .downhill: sides = uphill(p2, f.r).map { [-$0] } ?? (unit() < 0.5 ? [1, -1] : [-1, 1])
                }
            }
            for side in sides {
                let out = f.r * side
                var setback = range(spec.setback)
                var c = p2 + out * (hw + setback + radius)
                var wet = false
                // The scenes that stand at the water's edge find it first.
                if let water = spec.water {
                    var o = hw + 8
                    var found = false
                    while o < hw + 64 {
                        let q = p2 + out * o
                        let inWater = water == .lake ? w.lakes.contains(q) : gh(q) < wl + 0.15
                        if inWater { found = true; break }
                        o += 2
                    }
                    guard found, o > hw + radius * 0.75 + 4 else { continue }
                    c = p2 + out * o
                    setback = o - hw - radius
                    wet = true
                }
                let roadDist = hw + setback + radius
                if mouths.contains(where: { simd_distance($0, c) < radius + hw + (spec.big ? 14 : 5) }) { continue }
                // Race furniture wins (RaceZones): nothing of a scene in its band, along the road or across it.
                if zones.blocks(road: road.id, s: s, side: side, offset: roadDist, halfAlong: radius + Float(straight), halfAcross: radius) { continue }
                // … nor in another ridden road's, where that road runs close by (a climb's board by a junction).
                if zones.blocks(w, c, radius: radius) { continue }
                // Nor on a telegraph pole (`RouteDressing.pole`: on the left, every 50 m in farmland, 55 in the desert).
                let reachAlong = Double(radius) + straight + 2
                let byVillage = w.village(at: road.line.position(s - reachAlong)) != nil || w.village(at: road.line.position(s + reachAlong)) != nil
                // (Both spacings: where the farmland meets the desert, the poles may be the other country's.)
                // A long scene is checked all along, at both its ends' countries.
                let poled = [s, s - reachAlong, s + reachAlong].contains { [.village, .desert].contains(w.dominant(w.biomeWeights(line: road.id, s: $0))) }
                let along = straight > 0 ? Array(stride(from: -Float(straight), through: Float(straight), by: radius)) : [0]
                if side < 0, biome == .village || biome == .desert || byVillage || poled,
                   along.contains(where: { t in
                       [50.0, 55.0].contains { RouteDressing.onPole(zones, road, period: $0, near: s, reach: reachAlong, c + f.d * t, radius) }
                   }) { continue }
                // Clear of every road: this one (a bend's inside brings it nearer) and any other.
                if let hit = w.index.nearest(c, within: roadDist + 8), hit.dist < roadDist - (wet ? 4 : 1.2) { continue }
                if straight > 0 {
                    var ok = true
                    for t: Float in [-1, -0.5, 0.5, 1] {
                        let q = c + f.d * (t * Float(straight)) - out * (radius - 0.4)
                        if let hit = w.index.nearest(q, within: hw + setback + 4), hit.dist < hw + setback - 0.6 { ok = false }
                        // Level along its length too: a wall or a pipe run can't step up a bank.
                        let h = gh(c + f.d * (t * Float(straight)))
                        if h < wl + 0.7 || abs(h - f.p.y) > Float(spec.step) + 0.5 || w.village(at: q) != nil || plan.blocks(q, margin: radius + 2) { ok = false }
                    }
                    guard ok else { continue }
                }
                guard !w.inSpan(c, within: radius + 16), w.village(at: c) == nil else { continue }
                guard !w.route.crossings.contains(where: { simd_distance(c, $0.point) < $0.groundReach + radius + 12 }) else { continue }
                guard !landmarks.contains(where: { simd_distance(c, $0) < radius + Float(spec.landmarks) }) else { continue }
                let hc = gh(c)
                if !wet {
                    var lo = hc, hi = hc
                    for k in 0..<8 {
                        let a = Float(k) / 8 * 2 * .pi
                        let h = gh(c + SIMD2(cos(a), sin(a)) * radius * 0.9)
                        lo = min(lo, h); hi = max(hi, h)
                    }
                    guard lo > wl + 0.7, hi - lo <= Float(spec.rise), abs(hc - f.p.y) <= Float(spec.step) else { continue }
                    // The road's own bank: the ground at its edge is where the road is, not down a wall.
                    guard abs(gh(p2 + out * (hw + 1.5)) - f.p.y) < 1.6 else { continue }
                    if !w.lakes.isEmpty, w.lakes.signedDistance(c, band: radius + 14) < radius + 3 { continue }
                    if w.lakes.contains(c) { continue }
                    let shore = w.shoreDistance(c, limit: radius + 30)
                    if shore < (spec.beach ? 3 : radius * 0.7 + 4) { continue }
                    // What the slope scenes are for: fences want a slope above them, a lookout stands above the road.
                    if let above = spec.slopeAbove, gh(c + out * radius) - f.p.y < Float(above) { continue }
                    if let above = spec.aboveRoad, hc - f.p.y < Float(above) { continue }
                }
                guard !plan.blocks(c, margin: radius + 2.5) else { continue }
                // A paddock isn't in a wood.
                if spec.open, PlantCountry.wooded(w, about: c, radius: radius) { continue }
                let yaw = yawFacing(f.d) + (side < 0 ? .pi : 0)
                let flavour = RoadsideScenes.flavour(w, c)
                var site = Site(kind: kind, p: c, yaw: yaw, radius: radius, roadDist: roadDist, seed: rng.next(),
                                road: road.id, s: s, side: side, biome: biome, snowy: snowy, flavour: flavour)
                guard let drawn = RoadsideScenes.variant(book, kind, flavour: flavour, biome: biome, snowy: snowy, side: site.side, seed: site.seed) else { continue }
                site.scene = drawn.scene
                site.arm = drawn.arms
                // Its buildings can stand there by their front doors (`HouseSeating`).
                guard seats(site) else { continue }
                var extra: [SIMD3<Float>] = []
                if let line = spec.line {
                    // A line running out across the ground (pylons up the hill, tracks into the dust): every point of it
                    // on dry ground clear of the roads and the other scenes.
                    func at(_ x: Float) -> SIMD2<Float> {
                        line.bend > 0 ? c + out * x + SIMD2(sin(yaw), cos(yaw)) * (drawn.curve * x * x / Float(line.bend)) : c + out * x
                    }
                    var ok = true
                    for x in stride(from: Float(line.from), through: Float(line.to), by: Float(line.every)) {
                        let q = at(x)
                        if w.index.nearest(q, within: hw + Float(line.clear)) != nil || gh(q) < wl + 1 || w.village(at: q) != nil
                            || plan.blocks(q, margin: Float(line.margin)) { ok = false; break }
                        if line.block > 0 { extra.append(SIMD3(q.x, q.y, Float(line.block))) }
                    }
                    if ok, line.climb != 0, gh(at(Float(line.climbAt))) - hc <= Float(line.climb) { ok = false }
                    guard ok else { continue }
                    if let end = line.end {
                        let e = at(Float(end.x))
                        extra.append(SIMD3(e.x, e.y, Float(end.y)))
                    }
                }
                if straight > 0 {
                    for t: Float in [-0.8, -0.4, 0.4, 0.8] {
                        let q = c + f.d * (t * Float(straight))
                        extra.append(SIMD3(q.x, q.y, radius))
                    }
                }
                add(site, extra: extra)
                return true
            }
            return false
        }

        /// Whether a scene's buildings (the parts of its models that have a seat) can stand where it's put, and its cars and
        /// vans with every wheel on the ground (`SlopeSeating.sits`).
        func seats(_ site: Site) -> Bool {
            guard let scene = RoadsideScenes.content(w)?.scenes[site.scene], let library = RoadsideScenes.content(w)?.library else { return true }
            let ground = HouseSeating.Ground(w), cs = cos(site.yaw), sn = sin(site.yaw)
            for p in scene.pieces {
                let ref = p.model.contains(":") ? p.model : library + ":" + p.model
                guard let m = ModelLibrary.model(ref, exactly: .near) else { continue }
                let lx = Float(p.at.x), lz = Float(p.at.y), yaw = site.yaw - Float(p.yaw * .pi / 180), k = Float(p.scale)
                let q = site.p + SIMD2(lx * cs + lz * sn, lz * cs - lx * sn)
                if p.slope, !SlopeSeating.sits(ref, at: q, yaw: yaw, scale: k, ground: { drawn.at(SIMD2($0, $1)) }) { return false }
                if !HouseSeating.suits(ref, m, .place(V3(q.x, 0, q.y), yaw: yaw, scale: k), yaw: yaw, scale: k, on: ground) { return false }
            }
            return true
        }

        mutating func add(_ site: Site, extra: [SIMD3<Float>] = []) {
            // Where the map has put something of its own and keeps the ground clear, that stands instead.
            guard !placed.clears(site.p) else { return plan.block(site.p, site.radius) }
            let n = plan.sites.count
            plan.sites.append(site)
            plan.byChunk[Plan.chunk(site.road, Int(site.s / RouteDressing.chunkLength)), default: []].append(n)
            plan.block(site.p, site.radius)
            for e in extra { plan.block(SIMD2(e.x, e.y), e.z) }
        }

        // MARK: Places that deserve one

        /// The book's junction scene (a fingerpost) where three or more roads meet, its arms down each.
        mutating func junctions() {
            guard let kind = book.junctions, let spec = book.scenes[kind] else { return }
            let radius = Float(spec.radius)
            let network = w.networkRoads
            var ends: [SIMD2<Float>] = []
            for r in network where r.pts.count > 2 {
                ends.append(SIMD2(r.pts[0].x, r.pts[0].z))
                ends.append(SIMD2(r.pts[r.pts.count - 1].x, r.pts[r.pts.count - 1].z))
            }
            var done: [SIMD2<Float>] = []
            for e in ends where !done.contains(where: { simd_distance($0, e) < 60 }) {
                let group = ends.filter { simd_distance($0, e) < 30 }
                guard group.count >= 3 else { continue }
                var j = SIMD2<Float>.zero
                for g in group { j += g }
                j /= Float(group.count)
                done.append(j)
                guard !w.inSpan(j, within: 40), w.village(at: j).map({ $0.t > 0.6 }) ?? true else { continue }
                let g = w.ground(j.x, j.y)
                let biome = w.dominant(g.weights)
                guard biome != .city else { continue }
                // Somewhere on the verge a few metres back from the junction, in the angle between two roads.
                let turn = unit() * 2 * .pi
                var best: (p: SIMD2<Float>, hit: RoadIndex.Hit)?
                search: for r: Float in [11, 14, 17, 21] {
                    for k in 0..<12 {
                        let a = turn + Float(k) / 12 * 2 * .pi
                        let q = j + SIMD2(cos(a), sin(a)) * r
                        guard let hit = w.index.nearest(q, within: hw + 8), hit.dist > hw + 2.2, hit.dist < hw + 5.5 else { continue }
                        let h = gh(q)
                        guard h > wl + 0.7, abs(h - hit.height) < 1.5, !plan.blocks(q, margin: 3) else { continue }
                        best = (q, hit)
                        break search
                    }
                }
                guard let best, !zones.blocks(w, best.p, radius: radius) else { continue }
                // Its arms point down each road that leaves the junction.
                let yaw = yawFacing(best.hit.direction) + (best.hit.side < 0 ? .pi : 0)
                var arms: [Float] = []
                for r in network where r.pts.count > 6 {
                    let a = SIMD2(r.pts[0].x, r.pts[0].z), b = SIMD2(r.pts[r.pts.count - 1].x, r.pts[r.pts.count - 1].z)
                    var to: SIMD2<Float>?
                    if simd_distance(a, j) < 30 { to = SIMD2(r.pts[5].x, r.pts[5].z) }
                    if simd_distance(b, j) < 30 { to = SIMD2(r.pts[r.pts.count - 6].x, r.pts[r.pts.count - 6].z) }
                    if let to { arms.append(yawFacing(simd_normalize(to - best.p))) }
                }
                let snowy = biome == .snow || (biome == .alpine && g.h > w.snowline - 60)
                let flavour = RoadsideScenes.flavour(w, best.p)
                var site = Site(kind: kind, p: best.p, yaw: yaw, radius: radius, roadDist: best.hit.dist, seed: rng.next(),
                                road: roads[0].id, s: 0, side: best.hit.side < 0 ? -1 : 1, biome: biome, snowy: snowy, flavour: flavour)
                site.arms = Array(arms.prefix(4))
                if site.arms.isEmpty { site.arms = [yaw, yaw + .pi] }
                guard let drawn = RoadsideScenes.variant(book, kind, flavour: flavour, biome: biome, snowy: snowy, side: site.side, seed: site.seed) else { continue }
                site.scene = drawn.scene
                site.arm = drawn.arms
                // Drawn by whichever road it stands beside.
                site.road = best.hit.line
                site.s = Double(best.hit.s)
                add(site)
            }
        }

        /// The top of each real climb on a road: the book's summit scene (a cross in the mountains, a stone elsewhere).
        mutating func summits(_ ri: Int) {
            guard let kind = book.summits else { return }
            let road = roads[ri]
            let line = road.line
            guard line.length > 1500 else { return }
            let step = 20.0
            let n = Int(line.length / step)
            let hs = (0...n).map { line.height(Double($0) * step) }
            var i = 20
            while i < n - 20 {
                defer { i += 1 }
                let h = hs[i]
                let lo = max(0, i - 40), hi = min(n, i + 40)
                guard hs[max(0, i - 15)...min(n, i + 15)].max() == h else { continue }
                guard let before = hs[lo..<i].min(), let after = hs[(i + 1)...hi].min(), h - before > 20, h - after > 20 else { continue }
                let s = Double(i) * step
                let p = line.position(s)
                guard !plan.sites.contains(where: { $0.kind == kind && simd_distance($0.p, p) < 260 }) else { continue }
                let biome = w.dominant(w.biomeWeights(line: road.id, s: s))
                guard biome != .city, biome != .grid, biome != .mars, w.village(at: p) == nil else { continue }
                let snowy = biome == .snow || (biome == .alpine && h > w.snowline - 60)
                for ds in [0.0, 14, -14, 28, -28] {
                    guard RouteDressing.clear(w, road, s + ds, line.point(s + ds), 9) else { continue }
                    if place(kind, road, s + ds, biome: biome, snowy: snowy) { break }
                }
                i += 30
            }
        }

        // MARK: Along each road

        mutating func walk(_ ri: Int) {
            let road = roads[ri]
            let len = road.line.length
            guard len > 140 else { return }
            let first = road.line.position(0)
            rng = SeededRNG(seed: UInt64(Noise.hash(Int32(first.x / 8), Int32(first.y / 8), w.seed &+ 4242)) &+ UInt64(ri) &* 977)
            var nextBig = 40 + Double(unit()) * 160, nextSmall = 30 + Double(unit()) * 70
            var recent: [String] = []
            var galleries = RouteDressing.Galleries(w, road, 0, RouteDressing.chunkLength)
            var galleryChunk = 0
            var wasBridge = false
            var wasVillage: TerrainWorld.Village?
            var lastJetty = -2000.0
            // The scenes at the water's edge of a lake (a jetty), tried where the road runs by one.
            let lakeKinds = book.scenes.filter { $0.value.water == .lake }.keys.sorted()
            var s = 24.0
            while s < len - 24 {
                defer { s += 6 }
                let f = road.frame(s)
                let p2 = SIMD2(f.p.x, f.p.z)
                let biome = w.dominant(w.biomeWeights(line: road.id, s: s))
                let snowy = biome == .snow || (biome == .alpine && f.p.y > w.snowline - 60)
                // Where a bridge comes to land.
                let onBridge = w.onBridge(p2, within: 12)
                if onBridge != wasBridge {
                    wasBridge = onBridge
                    let at = onBridge ? s - 44 : s + 44
                    if let kind = book.bridgeheads, at > 24, at < len - 24, biome != .city { place(kind, road, at, biome: biome, snowy: snowy) }
                }
                if w.inSpan(p2, within: 18) { continue }
                let k = Int(s / RouteDressing.chunkLength)
                if k != galleryChunk {
                    galleryChunk = k
                    galleries = RouteDressing.Galleries(w, road, Double(k) * RouteDressing.chunkLength, Double(k + 1) * RouteDressing.chunkLength)
                }
                if galleries.side(s - 8) != nil || galleries.side(s + 8) != nil { continue }
                guard RouteDressing.clear(w, road, s, f.p, 9) else { continue }
                // The edge of a village: something of the village's own a little way out along the road.
                let hit = (biome == .grid || biome == .mars) ? nil : w.village(at: p2)
                if let hit {
                    if wasVillage == nil, s > 80 { villageEdge(hit.village, road, s - 34, biome: biome, snowy: snowy) }
                    wasVillage = hit.village
                    continue
                } else if let left = wasVillage {
                    wasVillage = nil
                    villageEdge(left, road, s + 30, biome: biome, snowy: snowy)
                }
                guard biome != .city else { continue }
                // A lake's shore: a jetty where the road runs by the water.
                if !snowy, !lakeKinds.isEmpty, s - lastJetty > 520, Int(s / 6) % 5 == 0 {
                    for side: Float in [1, -1] where w.lakes.contains(p2 + f.r * side * (hw + 34)) || w.lakes.contains(p2 + f.r * side * (hw + 18)) {
                        if lakeKinds.contains(where: { place($0, road, s, biome: biome, snowy: snowy, sides: side) }) { lastJetty = s; break }
                    }
                }
                let big = s >= nextBig
                guard big || s >= nextSmall else { continue }
                let deck = book.deck(biome: biome, flavour: RoadsideScenes.flavour(w, p2), snowy: snowy)
                var cards = ((big ? deck?.big : deck?.small) ?? []).filter { $0.1 > 0 && !recent.contains($0.0) }
                var placed: String?
                var tries = 0
                while placed == nil, !cards.isEmpty, tries < 3 {
                    tries += 1
                    var t = Int(unit() * Float(cards.reduce(0) { $0 + $1.1 }))
                    var pick = 0
                    for (i, c) in cards.enumerated() { t -= c.1; if t < 0 { pick = i; break } }
                    let kind = cards.remove(at: pick).0
                    if place(kind, road, s, biome: biome, snowy: snowy) { placed = kind }
                }
                let gap = book.spacing[biome] ?? SIMD2(10_000, 10_000)
                if let placed {
                    recent.append(placed)
                    if recent.count > 3 { recent.removeFirst() }
                    if big {
                        nextBig = s + Double(Float(gap.x) * (0.55 + unit() * 0.9))
                        nextSmall = max(nextSmall, s + 40 + Double(unit()) * 30)
                    } else {
                        nextSmall = s + Double(Float(gap.y) * (0.45 + unit() * 1.1))
                    }
                } else if big {
                    nextBig = s + 24
                } else {
                    nextSmall = s + 12
                }
            }
        }

        mutating func villageEdge(_ village: TerrainWorld.Village, _ road: RouteDressing.Road, _ s: Double, biome: Biome, snowy: Bool) {
            for k in book.villageEdges[village.place.rawValue] ?? [] {
                let ds = Double(unit() * 16)
                if place(k, road, s + ds, biome: biome, snowy: snowy) { return }
            }
        }
    }
}
