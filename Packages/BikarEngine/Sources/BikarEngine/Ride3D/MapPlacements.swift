import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// The engine that places a map's models from its data (AGENTS.md, "props.json: where models go"): its props.json's
/// placements at a spot, along a route (and bent to it) or scattered, and the scenes (`scenes/<name>.json`) they name,
/// for any map: an installed `.bikarwad` (its folder in Application Support/Maps) or a map that comes with the app (its
/// folder in the app, `Maps/<its data>/`). Nothing here knows one map from another.
///
/// Every copy's model is read from its file (`ModelLibrary`) and copied into the world's meshes by how its materials
/// are drawn (lit, glowing, windows, halos, flags, water: `ModelLibrary.Sink`), in 700 m cells; a `drape` face lies on
/// the ground where it's placed, and a bent segment's every corner follows the road (`bentPoint`). The copies'
/// `clear` radii keep the ground's own scenery off them (`clears`).
public enum MapPlacements {
    /// A map's own folder of content: where its files are, the library its models go by, and what it places.
    public struct Content: Sendable {
        /// The name its models go by in `ModelLibrary` (`velora`, `map-3fa2c81b09d4`).
        let library: String
        let props: MapProps
        public let scenes: [String: PropScene]
        /// Its billboards' pictures (`billboards/`) and their shapes, for the boards that don't name theirs.
        var pictures: [(name: String, aspect: Float)] = []
    }

    /// Everything a world's map places, worked out once.
    public struct Plan: Sendable {
        public var content: Content?
        public var copies: [PropCopy] = []
        /// What the copies keep clear (centre, radius), in 64 m cells.
        var clearings: [SIMD2<Int32>: [(SIMD2<Float>, Float)]] = [:]

        /// Whether a spot is in a placement's clearing (the ground's scenery keeps off it).
        func clears(_ p: SIMD2<Float>) -> Bool {
            guard !clearings.isEmpty else { return false }
            let k = SIMD2<Int32>(Int32((p.x / 64).rounded(.down)), Int32((p.y / 64).rounded(.down)))
            return clearings[k]?.contains { simd_distance_squared($0.0, p) < $0.1 * $0.1 } ?? false
        }
    }

    /// Whether any of `box`'s ground (its middle, its corners and its sides') is in a placement's clearing.
    static func keepsClear(_ w: WorldModel, _ box: Footprint) -> Bool {
        let placed = plan(w)
        guard !placed.clearings.isEmpty else { return false }
        let ring = box.corners
        return placed.clears(box.centre) || ring.indices.contains { k in placed.clears(ring[k]) || placed.clears((ring[k] + ring[(k + 1) % ring.count]) / 2) }
    }

    private static let cache = LockedBox<(key: String, plan: Plan)?>(nil)

    // MARK: Finding a map's folder

    /// The folder of a map file the rider added, by its design's id (`MapFolders.installed`).
    /// The last one found for each map is remembered (`MapFolders.installed` lists the folder of maps at every call, and
    /// the roadside asks hundreds of times a chunk), as long as it's still there and no working copy is shown instead.
    static func installedFolder(_ designID: String) -> URL? {
        guard let at = designID.lastIndex(of: "@") else { return nil }
        let map = String(designID[designID.index(after: at)...])
        if MapFolders.shown.withLock({ $0[map] }) == nil, let hit = found.withLock({ $0[map] }), access(hit.path, F_OK) == 0 { return hit }
        guard let dir = MapFolders.installed(designID) else { return nil }
        if MapFolders.shown.withLock({ $0[map] }) == nil { found.withLock { $0[map] = dir } }
        return dir
    }
    private static let found = LockedBox<[String: URL]>([:])

    /// Map folders shown without being added (`MapFolders.shown`): the working copies of the maps Bikar Maps is editing.
    public static var shownFolders: LockedBox<[String: URL]> { MapFolders.shown }

    /// The library a design's own models and textures go by: an added map's folder (registered with `ModelLibrary`),
    /// or the app's folder for the map's data (`Maps/<dataFile>/`); nil for a map with neither.
    public static func library(_ design: RouteDesign) -> String? { library(id: design.id, dataFile: design.dataFile) }

    /// The same from a design's id and the folder of its data (`RiderLook.Source`).
    static func library(id: String, dataFile: String?) -> String? {
        if let dir = installedFolder(id) {
            let library = "map-" + id[id.index(after: id.lastIndex(of: "@")!)...]
            ModelLibrary.register(library, folder: dir)
            return library
        }
        guard let data = dataFile, ModelNames.isValid(data) else { return nil }
        return data
    }

    /// A design's content: an added map's folder, or the app's folder for the map's data (`Maps/<dataFile>/`).
    static func content(_ design: RouteDesign) -> Content? {
        if let dir = installedFolder(design.id), let library = library(design) {
            return read(library: library) { dir.appendingPathComponent($0) }
        }
        guard let data = design.dataFile, ModelNames.isValid(data) else { return nil }
        return read(library: data) { path in
            var parts = path.split(separator: "/").map(String.init)
            let file = parts.removeLast()
            guard let dot = file.lastIndex(of: ".") else { return nil }
            return Bundle.main.url(forResource: String(file[..<dot]), withExtension: String(file[file.index(after: dot)...]),
                                   subdirectory: (["Maps", data] + parts).joined(separator: "/"))
        }
    }

    /// props.json and the scenes it names, through `file` (a path in the folder to its URL, nil if it isn't there).
    /// A file that doesn't read is left out (an added map was checked when it was added).
    static func read(library: String, _ file: (String) -> URL?) -> Content? {
        guard let url = file("props.json"), let data = try? Data(contentsOf: url) else { return nil }
        let props: MapProps
        do { props = try MapProps.read(data) } catch {
            print("[props] \(library): props.json doesn't read: \(error)")
            return nil
        }
        var scenes: [String: PropScene] = [:]
        for case .scene(let name) in props.props.map(\.thing) where scenes[name] == nil {
            guard MapWad.isName(name), let u = file("scenes/\(name).json"), let d = try? Data(contentsOf: u) else { continue }
            do { scenes[name] = try PropScene.read(d) } catch { print("[props] \(library): scenes/\(name).json doesn't read: \(error)") }
        }
        let boards = props.props.contains { if case .billboard = $0.thing { return true } else { return false } }
        return Content(library: library, props: props, scenes: scenes, pictures: boards ? MapTextures.pictureShapes(library) : [])
    }

    /// A model's reference as the library has it: a bare name is the map's own.
    public static func ref(_ name: String, _ content: Content) -> String { name.contains(":") ? name : content.library + ":" + name }

    // MARK: The plan

    /// What a world's map places, once per world (any thread).
    public static func plan(_ w: WorldModel) -> Plan {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.plan }
        ModelLibrary.onRelease("placements") { release() }
        var plan = Plan()
        let design = w.design
        if let content = content(design) {
            plan.content = content
            let route = String(design.id.split(separator: "@").first ?? Substring(design.id))
            plan.copies = content.props.copies(
                world: { w.route.world(design.unit(metres: $0)) },
                routes: [route: w.route.main],
                onRoad: { w.index.nearest($0, within: RouteMap.halfWidth + 1.5) != nil },
                segment: { name in ModelLibrary.model(ref(name, content), exactly: .near).map { $0.bounds.hi.z - $0.bounds.lo.z } })
            // (None on country the ride hasn't got: `WorldModel.ridden`.)
            plan.copies.removeAll { !w.keeps($0.at) }
            for c in plan.copies where c.clear > 0 {
                let r = c.clear
                let lo = SIMD2<Int32>(Int32(((c.at.x - r) / 64).rounded(.down)), Int32(((c.at.y - r) / 64).rounded(.down)))
                let hi = SIMD2<Int32>(Int32(((c.at.x + r) / 64).rounded(.down)), Int32(((c.at.y + r) / 64).rounded(.down)))
                for i in lo.x...hi.x { for j in lo.y...hi.y { plan.clearings[SIMD2(i, j), default: []].append((c.at, r)) } }
            }
            if LaunchFlags.perf { print("[props] \(content.library): \(content.props.props.count) placements, \(plan.copies.count) copies, \(content.scenes.count) scenes") }
        }
        // The theme's indoor stretches keep Bikar's own scenery (the crowd, the boards, trees and rocks) off their road,
        // `clear` metres either side: a circle every 6 m along it.
        if let zones = w.zones, zones.zones.contains(where: { $0.indoors != nil }) {
            let line = w.route.main
            var s = 0.0
            while s < line.length {
                let r = Float(zones.clear(at: s))
                if r > 0 {
                    let c = line.position(s)
                    let lo = SIMD2<Int32>(Int32(((c.x - r) / 64).rounded(.down)), Int32(((c.y - r) / 64).rounded(.down)))
                    let hi = SIMD2<Int32>(Int32(((c.x + r) / 64).rounded(.down)), Int32(((c.y + r) / 64).rounded(.down)))
                    for i in lo.x...hi.x { for j in lo.y...hi.y { plan.clearings[SIMD2(i, j), default: []].append((c, r)) } }
                }
                s += 6
            }
        }
        cache.withLock { $0 = (w.key, plan) }
        return plan
    }

    // MARK: Building

    /// The copies are drawn in cells this many metres square, each in full near the camera and, where any of its
    /// models has a far version (`models/<name>.far.obj`), in those beyond `farFrom` metres of the cell's middle: so
    /// a copy within 150 m of the camera is always drawn in full (AGENTS.md, "A far version").
    static let cellSize: Float = 350
    static let farFrom: Float = 150 + cellSize * 0.7072

    /// What a cell's meshes are drawn with: the world's shared materials, or a map texture's (`ModelLibrary.Sink.key`).
    enum Slot: Hashable, Sendable {
        case props, glow, windows, halos, boards, pools
        case textured(String)

        /// Whether its faces throw the sun's shadow: what's solid does; light and glow (a lamp's halo, its pool, a
        /// glowing texture) don't.
        var solid: Bool {
            switch self {
            case .props, .windows, .boards: true
            case .textured(let k): !ModelLibrary.Sink.glows(k)
            case .glow, .halos, .pools: false
            }
        }
    }

    /// One cell's meshes, around its middle (`centre`, where its node stands): in full, and in its models' far
    /// versions (nil when they'd be the same); what sways in the wind, in the world's own frame (the wind's and
    /// the crowd's shader read where each corner stands), near and, where it differs, far (`Swaying` shows one or the other).
    struct Cell: Sendable {
        var centre: SIMD3<Float>
        var near: [Slot: GeometryBox] = [:]
        var far: [Slot: GeometryBox]?
        var animated: GeometryBox?
        var animatedFar: GeometryBox?
        /// Trees on a hillside that would draw their shadows out down it (`Hills.streaks`): they throw none.
        var quiet = false
    }

    /// The copies' meshes in cells, and the water and falling water apart.
    struct Built: Sendable {
        var cells: [Cell] = []
        var water = MeshData()
        var falls = MeshData()
        var triangles = 0
        /// Triangles in the far versions of the cells that have them (what sways apart).
        var farTriangles = 0
        var farSwaying = 0
        /// Where the copies' lamps light the road from (their `lamplight`).
        var lamps: [SIMD3<Float>] = []
        /// Their lights that streak the road at night (`NightSmear`).
        var smears: [NightSmear] = []
        /// The copies' doors (`MapDoors`).
        var doors: [ModelLibrary.Sink.Door] = []
        /// Copies of the map's moving models (life.json's `moving`), not baked into the cells: each becomes a node of
        /// its own that moves where it stands (`MapLife.Copies`).
        var moving: [RouteDressing.Chunk.Moving] = []
    }

    // MARK: How much is drawn of each

    /// Ultra draws a copy in its most detailed version (`.hi.obj`) this close to a road, no further.
    static let hiWithin: Float = 40

    /// How many triangles a map's placements may come to at a graphics level, near and far versions together: past that,
    /// the copies furthest from the roads are drawn in their far versions near to as well, and past that left out
    /// (`fit`). `detailed`: how many more Ultra's most detailed versions may come to, nearest the roads first.
    struct Budget: Sendable, Equatable {
        var triangles: Int
        var detailed: Int

        init(triangles: Int, detailed: Int) {
            self.triangles = triangles
            self.detailed = detailed
        }

        init(_ quality: GraphicsQuality) {
            switch quality {
            case .ultra: self.init(triangles: 6_000_000, detailed: 2_000_000)
            case .spectacular: self.init(triangles: 4_000_000, detailed: 0)
            case .balanced: self.init(triangles: 2_500_000, detailed: 0)
            case .smooth: self.init(triangles: 1_500_000, detailed: 0)
            }
        }
    }

    private static let chosenBudget = LockedBox(Budget(.spectacular))
    /// The ride's budget (`configure`).
    static var budget: Budget { chosenBudget.withLock { $0 } }

    /// The graphics level of the ride whose world is about to be built.
    static func configure(_ g: GraphicsProfile) {
        var b = Budget(g.quality)
        // Half of it on a device with little memory, whatever its level.
        if MapMemory.tight { b = Budget(triangles: b.triangles / 2, detailed: b.detailed / 2) }
        let made = b
        chosenBudget.withLock { $0 = made }
    }

    /// How a copy is drawn: as it's meant to be, in its most detailed version by the road too, or in its far version
    /// near to as well.
    enum Draw: Sendable { case full, detailed, lean }

    /// A placed model's versions, and what's needed to choose between them; read before the cells are built.
    struct Kind: Sendable {
        var near: ModelLibrary.Model
        var hi: ModelLibrary.Model?
        var far: ModelLibrary.Model?
        var distant: ModelLibrary.Model?
        /// A tree or a plant: every face of it moves in the wind. Its version goes by how far from a road it stands, as the
        /// ground's own trees' do (`PropKit.Detail`).
        var plant = false
        /// Whether it has faces that move in the wind, and faces that don't.
        var sways = false
        var solid = false

        init?(_ ref: String) {
            guard let near = ModelLibrary.model(ref, exactly: .near) else { return nil }
            self.near = near
            hi = ModelLibrary.prefersHi ? ModelLibrary.model(ref, exactly: .hi) : nil
            far = ModelLibrary.model(ref, exactly: .far)
            let looks = Set(near.parts.flatMap { $0.pieces.map(\.look) })
            sways = !looks.isDisjoint(with: [.sway, .leaves, .flutter])
            solid = !looks.isSubset(of: [.sway, .leaves, .flutter])
            plant = !looks.isEmpty && looks.isSubset(of: [.sway, .leaves])
            distant = plant ? ModelLibrary.model(ref, exactly: .distant) : nil
        }

        /// How far it reaches from its origin across the ground, along whichever axis is further.
        var reach: Float {
            let b = near.bounds
            return max(-b.lo.x, b.hi.x, -b.lo.z, b.hi.z)
        }

        /// The version for a copy `road` metres from the nearest road, in its cell's near meshes or its `far` ones.
        func version(road: Float, _ draw: Draw, far isFar: Bool) -> ModelLibrary.Model {
            if plant {
                switch PropKit.Detail.at(roadDist: road, lod: isFar || draw == .lean ? 1 : 0) {
                case .near: return draw == .detailed && road < hiWithin ? hi ?? near : near
                case .far: return far ?? near
                case .distant: return distant ?? far ?? near
                }
            }
            if isFar || draw == .lean { return far ?? near }
            return draw == .detailed && road < hiWithin ? hi ?? near : near
        }
    }

    /// How far `p` is from the nearest road, up to the distance beyond which nothing changes.
    static func roadDistance(_ w: WorldModel, _ p: SIMD2<Float>) -> Float { w.index.nearest(p, within: 240)?.dist ?? 240 }

    /// What building the copies needs to know of them: their models, how each is drawn (nil: left out), and which go into
    /// a cell's far meshes at all.
    /// A model that reaches further than this from its origin (metres) is ranked by its edge (`fit`).
    static let wideModel: Float = 40

    struct Fit: Sendable {
        var kinds: [String: Kind] = [:]
        /// The trees of Bikar's own that have other forms (`TreeForms`), each with all of them.
        var forms: [String: [String]] = [:]
        var draws: [Draw?] = []
    }

    /// The model references a copy places (a scene's pieces', or its own).
    static func refs(_ thing: MapProps.Thing, _ content: Content) -> [String] {
        switch thing {
        case .model(let name): [ref(name, content)]
        case .scene(let name): content.scenes[name]?.pieces.map { ref($0.model, content) } ?? []
        case .billboard: []
        }
    }

    /// Fits the copies to the budget: each as it's meant to be while they all fit; otherwise those furthest from a road
    /// in their far versions, as many as it takes; and if even those are too many, the furthest left out. The same
    /// copies every time, for the same map and level.
    static func fit(_ copies: [PropCopy], _ content: Content, _ w: WorldModel, budget: Budget) -> Fit {
        var out = Fit()
        out.draws = Array(repeating: .full, count: copies.count)
        /// Triangles of one of a thing: as it's meant to be (near and far), in its far versions only, and how many more its
        /// most detailed versions have.
        struct Cost { var full = 0, lean = 0, detailed = 0 }
        var costs: [String: Cost] = [:]
        for c in copies {
            let name: String
            switch c.thing {
            case .model(let n): name = "model:" + n
            case .scene(let n): name = "scene:" + n
            case .billboard: continue
            }
            guard costs[name] == nil else { continue }
            var cost = Cost()
            for r in refs(c.thing, content) {
                if out.kinds[r] == nil {
                    out.kinds[r] = Kind(r)
                    // (Its other forms cost what it does.)
                    let forms = TreeForms.ofRef(r)
                    if forms.count > 1 {
                        out.forms[r] = forms
                        for f in forms where out.kinds[f] == nil { out.kinds[f] = Kind(f) }
                    }
                }
                // (The crowd's people stand in for the figure: a couple of hundred triangles.)
                if r == RouteDressing.codedSpectator { cost.full += 250; cost.lean += 100; continue }
                guard let k = out.kinds[r] else { cost.full += 1; cost.lean += 1; continue }
                let near = k.near.triangles, far = k.far.map(\.triangles) ?? near
                cost.full += near + (k.far == nil ? 0 : far)
                cost.lean += min(far * (k.far == nil ? 1 : 2), near + far)
                cost.detailed += max(0, (k.hi?.triangles ?? 0) - near)
            }
            costs[name] = cost
        }
        // Each copy's distance from a road, once it matters: a tree's versions go by it.
        var road: [Float] = []
        func cost(_ i: Int) -> Cost {
            switch copies[i].thing {
            case .model(let n):
                guard !road.isEmpty, let k = out.kinds[ref(n, content)], k.plant else { return costs["model:" + n] ?? Cost() }
                let near = k.version(road: road[i], .full, far: false).triangles, far = k.version(road: road[i], .full, far: true).triangles
                return Cost(full: near + (road[i] < 240 ? far : 0), lean: far, detailed: road[i] < hiWithin ? max(0, (k.hi?.triangles ?? 0) - near) : 0)
            case .scene(let n): return costs["scene:" + n] ?? Cost()
            case .billboard: return Cost(full: 40, lean: 40)
            }
        }
        var full = 0, lean = 0, detailed = 0
        func add() {
            (full, lean, detailed) = (0, 0, 0)
            for i in copies.indices { let c = cost(i); full += c.full; lean += c.lean; detailed += c.detailed }
        }
        add()
        guard full > budget.triangles || (detailed > 0 && budget.detailed > 0) else { return out }
        road = copies.map { roadDistance(w, $0.at) }
        add()
        // Nearest a road first: a model that holds a whole square of a town by its own edge, not by its middle, which can be
        // 200 m from a road its houses stand beside.
        var reaches: [String: Float] = [:]
        for (r, k) in out.kinds where !k.plant { let wide = k.reach; if wide > wideModel { reaches[r] = wide } }
        let near = copies.indices.map { i in
            guard case .model(let n) = copies[i].thing, let wide = reaches[ref(n, content)] else { return road[i] }
            return max(road[i] - wide * copies[i].scale, 0)
        }
        let order = copies.indices.sorted { near[$0] != near[$1] ? near[$0] < near[$1] : $0 < $1 }
        if full > budget.triangles {
            if lean <= budget.triangles {
                var room = budget.triangles - lean
                for i in order {
                    let c = cost(i)
                    if c.full - c.lean <= room { room -= c.full - c.lean } else { out.draws[i] = .lean }
                }
            } else {
                var room = budget.triangles
                for i in order {
                    let c = cost(i)
                    if c.lean <= room { room -= c.lean; out.draws[i] = .lean } else { out.draws[i] = nil }
                }
            }
            let left = out.draws.reduce(0) { $0 + ($1 == nil ? 1 : 0) }, light = out.draws.reduce(0) { $0 + ($1 == .lean ? 1 : 0) }
            print("[props] \(content.library): \(full) triangles placed, over this graphics level's \(budget.triangles): \(light) of \(copies.count) copies in their far versions, \(left) left out")
        }
        // The most detailed versions, by the road (a scene's pieces each by their own place, so its reach counts).
        var room = budget.detailed
        for i in order where out.draws[i] == .full {
            let c = cost(i)
            guard c.detailed > 0 else { continue }
            if case .model = copies[i].thing, road[i] >= hiWithin { continue }
            if c.detailed <= room { room -= c.detailed; out.draws[i] = .detailed }
        }
        return out
    }

    /// Which of a cell's meshes something goes into: all of the near ones, or of the far ones what still, or what
    /// sways, or both.
    struct Into: Sendable {
        var far = false
        var solid = true
        var swaying = true
        static let near = Into()

        func takes(_ k: Kind) -> Bool { !far || (solid && k.solid) || (swaying && k.sways) }
    }

    /// One model copied in at `t` (its `drape` faces on the ground), in the version for where it stands (`at`).
    static func put(_ ref: String, at p: SIMD2<Float>, _ t: simd_float4x4, tints: [String: SIMD3<Float>] = [:], builds: [String: SIMD2<Float>] = [:],
                    into sink: inout ModelLibrary.Sink, _ w: WorldModel, _ fit: Fit, _ draw: Draw, _ side: Into, level: Float? = nil, footings: [String: Float] = [:]) {
        // `base:spectator` (the figure drawn in code) is one of the crowd's people in its place.
        if putPerson(ref, at: p, t, tints: tints, into: &sink, draw, side) { return }
        // One of Bikar's trees is the one of its kind that stands here.
        guard let k = fit.kinds[fit.forms[ref].map { TreeForms.pick($0, TreeForms.roll(p)) } ?? ref], side.takes(k) else { return }
        // (How far the road is only matters to a plant, or to a copy that may be in its most detailed version.)
        let road = k.plant || (draw == .detailed && k.hi != nil) ? roadDistance(w, p) : 0
        // Its doors (parts named `door`) aside, to open as riders come (`MapDoors`).
        let first = sink.doors.count
        let model = k.version(road: road, draw, far: side.far)
        model.add(to: &sink, t, tints: tints, ground: { w.ground($0, $1).h }, lie: drawnGround(w, for: model), builds: builds, doors: true,
                  level: level, footings: footings)
        for i in first..<sink.doors.count { sink.doors[i].model = ref }
    }

    /// A model a map places by `at`, `along` or `scatter`, or a scene's piece, standing on the ground at `p` (`lift` over it),
    /// turned `yaw`: a house, and a yard's buildings in their one model, by their front doors (`HouseSeating`), with the
    /// plinth and steps they need, near and far.
    static func stand(_ ref: String, at p: SIMD2<Float>, yaw: Float, scale k: Float, lift: Float, tints: [String: SIMD3<Float>], into sink: inout ModelLibrary.Sink,
                      _ w: WorldModel, _ fit: Fit, _ draw: Draw, _ side: Into) {
        let h = HouseSeating.height(ref, at: p, yaw: yaw, scale: k, w)
        let t = simd_float4x4.place(SIMD3(p.x, h.y + lift, p.y), yaw: yaw, scale: k)
        guard let kind = fit.kinds[ref] else { return put(ref, at: p, t, tints: tints, into: &sink, w, fit, draw, side) }
        guard side.takes(kind) else { return }
        // A house, or a yard's, in the colours its country builds in, but for those its placement gives.
        let look = HouseStyles.placed(ref, w, at: SIMD3(p.x, h.y, p.y))
        func beneath(_ list: [(ref: String, t: simd_float4x4)]) {
            guard side.solid || !side.far else { return }
            // In the house's own plinth's colour, if its placement gives one.
            let stone = tints.first { $0.key.hasPrefix("paint-socle") }.map { ["paint-socle-stone": $0.value] } ?? [:]
            for (ref, t) in list {
                let own = HouseStyles.dressed(ref, look, stone)
                ModelLibrary.model(ref, exactly: .near)?.add(to: &sink, t, tints: own.tints, ground: { w.ground($0, $1).h }, builds: own.builds)
            }
        }
        if let seat = h.seat, let facts = h.facts {
            beneath(HouseSeating.under(facts, seat, .place(SIMD3(p.x, seat.y, p.y), yaw: yaw), scale: k))
            let own = HouseStyles.dressed(ref, look, tints)
            return put(ref, at: p, t, tints: own.tints, builds: own.builds, into: &sink, w, fit, draw, side, level: seat.y)
        }
        // (Its parts' levels by the full version's, whichever is drawn: a yard doesn't shift between them.)
        if kind.near.parts.contains(where: \.standsAlone) {
            let yard = HouseSeating.footings(ref, kind.near, t, yaw: yaw, scale: k, w)
            beneath(yard.under)
            let own = HouseStyles.dressed(ref, look, tints)
            return put(ref, at: p, t, tints: own.tints, builds: own.builds, into: &sink, w, fit, draw, side, footings: yard.levels)
        }
        put(ref, at: p, t, tints: tints, into: &sink, w, fit, draw, side)
    }

    /// Where `ref` is `base:spectator` (the figure drawn in code), one of the crowd's people at `t`
    /// (`RouteDressing.standIn`, chosen by where it stands, `at`): its middle version up close, about the figure's
    /// triangles, and its far version far off. False for any other model.
    private static func putPerson(_ ref: String, at: SIMD2<Float>, _ t: simd_float4x4, tints: [String: SIMD3<Float>],
                                  into sink: inout ModelLibrary.Sink, _ draw: Draw, _ side: Into) -> Bool {
        guard ref == RouteDressing.codedSpectator, let person = RouteDressing.standIn(for: ref, at: at, tints: tints) else { return false }
        guard side.solid || !side.far else { return true }
        let far = side.far || draw == .lean ? ModelLibrary.model(person.ref, .far) : nil
        (far ?? ModelLibrary.model(person.ref, .mid) ?? ModelLibrary.many(person.ref))?.add(to: &sink, t, tints: person.tints)
        return true
    }

    /// A bent segment: every corner of the model laid along the road from where the copy starts (a far or most detailed
    /// version laid over the same stretch as the full one).
    static func bent(_ ref: String, _ c: PropCopy, into sink: inout ModelLibrary.Sink, _ w: WorldModel, _ fit: Fit, _ draw: Draw, _ side: Into) {
        guard let k = fit.kinds[ref], let b = c.bend, side.takes(k) else { return }
        let box = k.near.bounds
        let road = k.plant || (draw == .detailed && k.hi != nil) ? roadDistance(w, c.at) : 0
        var straight = ModelLibrary.Sink()
        k.version(road: road, draw, far: side.far).add(to: &straight, matrix_identity_float4x4, tints: c.tints)
        func bend(_ m: MeshData) -> MeshData {
            var m = m
            func bent(_ p: SIMD3<Float>) -> SIMD3<Float> { bentPoint(p, road: w.route.main, bend: b, z: box.lo.z...box.hi.z, scale: c.scale, lift: c.lift) }
            // Faceted faces work their normals out as drawn; given ones are turned with the road.
            for i in m.normals.indices where i < m.positions.count && simd_length_squared(m.normals[i]) > 1e-4 {
                let p = m.positions[i], turned = bent(p + m.normals[i] * 0.05) - bent(p - m.normals[i] * 0.05)
                if simd_length_squared(turned) > 1e-8 { m.normals[i] = simd_normalize(turned) }
            }
            for i in m.positions.indices { m.positions[i] = bent(m.positions[i]) }
            return m
        }
        sink.props.append(bend(straight.props))
        sink.glow.append(bend(straight.glow))
        sink.animated.append(bend(straight.animated))
        sink.windows.append(bend(straight.windows))
        sink.halos.append(bend(straight.halos))
        sink.boards.append(bend(straight.boards))
        sink.water.append(bend(straight.water))
        sink.falls.append(bend(straight.falls))
        for (k, m) in straight.textured { sink.textured[k, default: MeshData()].append(bend(m)) }
        // Its lamps (`lamplight`: a corridor's light panels) where the bent segment puts them.
        for l in straight.lamps { sink.lamps.append(bentPoint(l, road: w.route.main, bend: b, z: box.lo.z...box.hi.z, scale: c.scale, lift: c.lift)) }
    }

    /// One copy (a model, a bent segment or a scene's pieces) into `sink`, a cell's near meshes or its far ones (`side`).
    /// A copy of one of `moving` (life.json's moving models) isn't put in: it's handed to `handed` instead (once, in
    /// full), to move where it stands.
    static func add(_ c: PropCopy, _ content: Content, into sink: inout ModelLibrary.Sink, _ w: WorldModel, _ fit: Fit, _ draw: Draw, _ side: Into,
                    moving: Set<String> = [], handed: ((RouteDressing.Chunk.Moving) -> Void)? = nil) {
        let first = sink.halos.positions.count
        defer { hushIndoors(&sink.halos, from: first, w) }
        switch c.thing {
        case .model(let name):
            let r = ref(name, content)
            if c.bend != nil { return bent(r, c, into: &sink, w, fit, draw, side) }
            let y = w.ground(c.at.x, c.at.y).h + c.lift
            let t = simd_float4x4.place(SIMD3(c.at.x, y, c.at.y), yaw: c.yaw, scale: c.scale)
            if moving.contains(r) {
                if !side.far { handed?(RouteDressing.Chunk.Moving(model: r, transform: t, tints: c.tints)) }
                return
            }
            let (at, yaw) = HouseSeating.entrance(r, at: c.at, yaw: c.yaw, scale: c.scale, w)
            stand(r, at: at, yaw: yaw, scale: c.scale, lift: c.lift, tints: c.tints, into: &sink, w, fit, draw, side)
        case .billboard(let b):
            guard side.solid || !side.far else { return }
            // On the ground under the middle of its face (a bridge's board from the road under it), its picture `lift` up.
            let ground = b.mount == .bridge ? (w.index.nearest(c.at, within: 30)?.height ?? w.ground(c.at.x, c.at.y).h) : w.ground(c.at.x, c.at.y).h
            let picture = BillboardBuild.picture(b, at: c.at, placement: c.placement, pictures: content.pictures)
            BillboardBuild.add(b, picture: picture?.name, aspect: picture?.aspect, .place(SIMD3(c.at.x, ground, c.at.y), yaw: c.yaw, scale: c.scale),
                               lift: c.lift, into: &sink)
        case .scene(let name):
            guard let scene = content.scenes[name] else { return }
            let base = w.ground(c.at.x, c.at.y).h + c.lift
            let cs = cos(c.yaw), sn = sin(c.yaw)
            let level = RoadsideScenes.level
            lazy var drawn = Landmarks.CityBuild.DrawnGround(w)
            for p in scene.pieces where p.drawn(on: level) {
                // The piece's spot in the scene's frame (x right, y back), turned and sized with the scene.
                let lx: Float = Float(p.at.x) * c.scale, lz: Float = Float(p.at.y) * c.scale
                let dx: Float = lx * cs + lz * sn, dz: Float = lz * cs - lx * sn
                let q = c.at + SIMD2<Float>(dx, dz)
                let y = (p.flat ? base : w.ground(q.x, q.y).h + c.lift) + Float(p.lift) * c.scale
                let r = ref(p.model, content), yaw = c.yaw - Float(p.yaw * .pi / 180), scale = c.scale * Float(p.scale)
                let t = p.slope ? SlopeSeating.lean(r, at: q, yaw: yaw, scale: scale, lift: c.lift + Float(p.lift) * c.scale) { drawn.at(SIMD2($0, $1)) }
                    : simd_float4x4.place(SIMD3(q.x, y, q.y), yaw: yaw, scale: scale)
                if moving.contains(r) {
                    if !side.far { handed?(RouteDressing.Chunk.Moving(model: r, transform: t, tints: p.tint)) }
                    continue
                }
                if p.flat || p.slope {
                    put(r, at: q, t, tints: p.tint, into: &sink, w, fit, draw, side)
                } else {
                    stand(r, at: q, yaw: c.yaw - Float(p.yaw * .pi / 180), scale: c.scale * Float(p.scale), lift: c.lift + Float(p.lift) * c.scale, tints: p.tint,
                          into: &sink, w, fit, draw, side)
                }
            }
        }
    }

    /// The glows (`halo` faces, from `first` on) that stand inside one of the theme's indoor stretches, between its walls and
    /// under its ceiling, dimmed and drawn smaller as Base's `shading.night` says (`indoors`, `indoorsSize`): each lights
    /// what's round it and leaves the walls to be seen. Outdoors they're left alone.
    static func hushIndoors(_ halos: inout MeshData, from first: Int, _ w: WorldModel) {
        guard first < halos.positions.count, let zones = w.zones, zones.zones.contains(where: { $0.indoors != nil }) else { return }
        let night = WorldShaders.night
        for i in first..<halos.positions.count {
            let p = halos.positions[i]
            guard let hit = w.index.nearest(SIMD2(p.x, p.z), within: 30) else { continue }
            let weights = zones.weights(at: w.lapS(line: hit.line, s: Double(hit.s))), inside = Float(zones.indoors(weights).weight)
            // (Where a hall opens off a corridor, both of them indoor stretches, the bigger's walls and roof.)
            let rooms = zip(zones.zones, weights).compactMap { $1 > 0 ? $0.indoors : nil }
            guard inside > 0, let width = rooms.map(\.width).max(), let ceiling = rooms.map(\.ceiling).max(),
                  hit.dist < Float(width) / 2 + 1, p.y - hit.height < Float(ceiling) + 1 else { continue }
            let dim = 1 + (Float(night.indoors) - 1) * inside, size = 1 + (Float(night.indoorsSize) - 1) * inside
            // (A glow's size is its colour's alpha: `ModelLibrary`.)
            halos.colors[i] *= SIMD4(dim, dim, dim, size)
        }
    }

    /// What a cell's far meshes are needed for: whether, far off, any of its copies (`list`) would be drawn in another
    /// version than near to, of what stands still and of what sways. Where neither would, there are none, and nothing is
    /// built twice.
    static func farNeeds(_ list: [Int], _ copies: [PropCopy], _ content: Content, _ w: WorldModel, _ fit: Fit, moving: Set<String>) -> Into {
        var out = Into(far: true, solid: false, swaying: false)
        for i in list {
            guard let draw = fit.draws[i] else { continue }
            for r in refs(copies[i].thing, content) where !moving.contains(r) {
                if out.solid && out.swaying { return out }
                if r == RouteDressing.codedSpectator { out.solid = out.solid || draw != .lean; continue }
                guard let k = fit.kinds[r] else { continue }
                if k.plant {
                    guard !out.swaying, k.far != nil || k.distant != nil || (draw == .detailed && k.hi != nil) else { continue }
                    // (A scene's trees stand round its middle: some may be nearer a road.)
                    if case .model = copies[i].thing { out.swaying = draw != .lean && roadDistance(w, copies[i].at) < 240 } else { out.swaying = true }
                } else if draw != .lean, k.far != nil || (draw == .detailed && k.hi != nil) {
                    out.solid = out.solid || k.solid
                    out.swaying = out.swaying || k.sways
                }
            }
        }
        return out
    }

    /// Every copy built (off the main thread), a cell at a time and several cells at once (one at a time on a device with
    /// little memory, since each holds its meshes while it's built). A texture that can't be drawn (missing, or refused
    /// by `MapTextures`) leaves its faces in their colours.
    static func build(_ w: WorldModel, budget: Budget = budget) -> Built {
        let plan = plan(w)
        guard let content = plan.content, !plan.copies.isEmpty else { return Built() }
        let copies = plan.copies
        // The map's moving models move where they stand, each a node of its own (life.json's `moving`).
        let moving = MapLife.movingModels(w.design)
        let fit = fit(copies, content, w, budget: budget)
        var inCell: [SIMD2<Int32>: [Int]] = [:]
        for (i, c) in copies.enumerated() where fit.draws[i] != nil {
            inCell[SIMD2(Int32((c.at.x / cellSize).rounded(.down)), Int32((c.at.y / cellSize).rounded(.down))), default: []].append(i)
        }
        let hilly = w.city == nil && w.blocks == nil
        /// A tree on a hillside that would draw its shadow out down it.
        func streaks(_ i: Int) -> Bool {
            guard hilly, case .model(let m) = copies[i].thing, fit.kinds[ref(m, content)]?.plant == true else { return false }
            let p = copies[i].at, e: Float = 6
            let up = SIMD2(w.ground(p.x + e, p.y).h - w.ground(p.x - e, p.y).h, w.ground(p.x, p.y + e).h - w.ground(p.x, p.y - e).h) / (2 * e)
            return Hills.streaks(w, SIMD3(p.x, w.ground(p.x, p.y).h, p.y), up: up)
        }
        let cells = inCell.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }
        /// One cell's share of what's built, and the moving copies in it by their place in the plan.
        struct Made: Sendable { var built = Built(); var moving: [(copy: Int, it: RouteDressing.Chunk.Moving)] = [] }
        func make(_ k: SIMD2<Int32>, _ list: [Int], quiet: Bool) -> Made {
            var made = Made(), s = ModelLibrary.Sink()
            for i in list {
                let pools = s.pools.positions.count
                add(copies[i], content, into: &s, w, fit, fit.draws[i] ?? .full, .near, moving: moving) { made.moving.append((i, $0)) }
                if let light = NightSmear.over(s.pools, from: pools) { made.built.smears.append(light) }
            }
            let centre = SIMD3((Float(k.x) + 0.5) * cellSize, 0, (Float(k.y) + 0.5) * cellSize)
            func drawable(_ s: ModelLibrary.Sink) -> Set<String> {
                Set(s.textured.keys.map(ModelLibrary.Sink.texture)).filter { MapTextures.image(content.library, $0) != nil }
            }
            // Their pools of light over the road and the ground they fall on (LightPools).
            s.pools = LightPools.lay(s.pools, on: w)
            var cell = Cell(centre: centre)
            cell.quiet = quiet
            cell.near = slots(s, around: centre, drawable: drawable(s))
            cell.animated = s.animated.makeGeometry()
            made.built.water = s.water
            made.built.falls = s.falls
            made.built.lamps = s.lamps
            made.built.doors = s.doors
            made.built.triangles = s.triangles
            s = ModelLibrary.Sink()
            let needs = farNeeds(list, copies, content, w, fit, moving: moving)
            if needs.solid || needs.swaying {
                for i in list { add(copies[i], content, into: &s, w, fit, fit.draws[i] ?? .full, needs, moving: moving) }
                if needs.solid {
                    s.pools = LightPools.lay(s.pools, on: w)
                    cell.far = slots(s, around: centre, drawable: drawable(s))
                    made.built.farTriangles = s.triangles - s.animated.indices.count / 3
                }
                if needs.swaying {
                    cell.animatedFar = s.animated.makeGeometry()
                    made.built.farSwaying = s.animated.indices.count / 3
                }
            }
            made.built.cells = [cell]
            return made
        }
        /// A cell's copies, and apart from them those that throw no shadow.
        func both(_ c: (key: SIMD2<Int32>, value: [Int])) -> [Made] {
            let quiet = c.value.filter(streaks), rest = quiet.isEmpty ? c.value : c.value.filter { !quiet.contains($0) }
            return (rest.isEmpty ? [] : [make(c.key, rest, quiet: false)]) + (quiet.isEmpty ? [] : [make(c.key, quiet, quiet: true)])
        }
        let all = LockedBox<[[Made]]>(Array(repeating: [], count: cells.count))
        if MapMemory.tight {
            for (i, c) in cells.enumerated() { let m = both(c); all.withLock { $0[i] = m } }
        } else {
            DispatchQueue.concurrentPerform(iterations: cells.count) { i in
                let m = both(cells[i])
                all.withLock { $0[i] = m }
            }
        }
        var out = Built(), handed: [(copy: Int, it: RouteDressing.Chunk.Moving)] = []
        for m in all.withLock({ $0 }).joined() {
            out.cells += m.built.cells
            out.water.append(m.built.water)
            out.falls.append(m.built.falls)
            out.lamps += m.built.lamps
            out.smears += m.built.smears
            out.doors += m.built.doors
            out.triangles += m.built.triangles
            out.farTriangles += m.built.farTriangles
            out.farSwaying += m.built.farSwaying
            handed += m.moving
        }
        // As the plan has them (a scene's pieces in their order), whichever cell was done first.
        out.moving = handed.enumerated().sorted { ($0.element.copy, $0.offset) < ($1.element.copy, $1.offset) }.map(\.element.it)
        return out
    }

    // MARK: What sways, near and far

    /// One cell's swaying copies in the scene, near and far. They stand in the world's frame (the wind's shader reads
    /// where each corner is), so no level of detail of SceneKit's can be measured from the cell: `show` hides one or the
    /// other by how far the rider is from its middle.
    struct Swaying: @unchecked Sendable {
        var centre: SIMD2<Float>
        var near: SCNNode
        var far: SCNNode
    }

    private static let swayBox = LockedBox<(key: String, cells: [Swaying])?>(nil)

    /// Shows each cell's swaying copies near or far for a rider at `p` (the ride's render thread, each frame: `MapLife`).
    /// Back to the far ones a little further out than to the near ones, so a cell doesn't flip at the line.
    static func show(_ worldKey: String, from p: SIMD3<Float>) {
        guard let box = swayBox.withLock({ $0 }), box.key == worldKey else { return }
        show(box.cells, from: SIMD2(p.x, p.z))
    }

    static func show(_ cells: [Swaying], from p: SIMD2<Float>) {
        for c in cells {
            let isNear = !c.near.isHidden
            let near = simd_distance(c.centre, p) < farFrom + (isNear ? 50 : 0)
            guard near != isNear else { continue }
            c.near.isHidden = !near
            c.far.isHidden = near
        }
    }

    /// A sink's meshes by what they're drawn with, moved to stand round `centre` (their node's place), as geometry.
    /// Textured faces whose texture can't be drawn join the lit or glowing ones, in their colours.
    static func slots(_ s: ModelLibrary.Sink, around centre: SIMD3<Float>, drawable: Set<String>) -> [Slot: GeometryBox] {
        var props = s.props, glow = s.glow
        var meshes: [Slot: MeshData] = [.windows: s.windows, .halos: s.halos, .boards: s.boards, .pools: s.pools]
        for (k, m) in s.textured {
            if drawable.contains(ModelLibrary.Sink.texture(k)) {
                meshes[.textured(k)] = m
            } else {
                var plain = m
                plain.uvs = Array(repeating: .zero, count: m.positions.count)
                if ModelLibrary.Sink.glows(k) { glow.append(plain) } else { props.append(plain) }
            }
        }
        meshes[.props] = props
        meshes[.glow] = glow
        var out: [Slot: GeometryBox] = [:]
        for (slot, var m) in meshes where !m.isEmpty {
            for i in m.positions.indices { m.positions[i] -= centre }
            out[slot] = m.makeGeometry()
        }
        return out
    }

    /// The copies as scene nodes, built off the main thread; and the map's ground and road textures put on the world's
    /// materials (`surfaces`).
    @MainActor static func node(_ w: WorldModel, mats: WorldMaterials) async -> SCNNode {
        let root = SCNNode()
        root.name = "#map-props"
        surfaces(w, mats: mats)
        // The theme's zones by place, its zones' roads and its sky pictures (ThemeZoneLook).
        let zoneMap = await Task.detached(priority: .userInitiated) { ThemeZoneLook.map(w) }.value
        mats.skyPictureSlots = ThemeZoneLook.install(w, mats: mats, map: zoneMap)
        let built = await Task.detached(priority: .userInitiated) { build(w) }.value
        lampBox.withLock { $0 = (w.key, built.lamps, built.smears) }
        guard !built.cells.isEmpty, let library = plan(w).content?.library else { return root }
        let pixelArt = w.design.theme?.pixelArt ?? false
        func material(_ slot: Slot) -> SCNMaterial { Self.material(slot, library: library, pixelArt: pixelArt, mats: mats) }
        var swaying: [Swaying] = []
        for c in built.cells {
            let n = SCNNode()
            n.simdPosition = c.centre
            for (slot, box) in c.near.sorted(by: { "\($0.key)" < "\($1.key)" }) {
                let m = material(slot)
                let g = box.node(m, shadow: slot.solid && !c.quiet)
                if [.halos, .pools].contains(slot) { g.renderingOrder = 5 }
                if let far = c.far {
                    // Beyond `farFrom` of the cell's middle, its far version (nothing, where the far version has none: one
                    // triangle with no area, since SceneKit needs a level of detail to have something in it).
                    let fg = far[slot]?.geometry ?? Self.nothing()
                    fg.materials = [m]
                    g.geometry?.levelsOfDetail = [SCNLevelOfDetail(geometry: fg, worldSpaceDistance: CGFloat(farFrom))]
                }
                n.addChildNode(g)
            }
            if let a = c.animated {
                let near = a.node(mats.animated, shadow: !c.quiet)
                root.addChildNode(near)
                // Its far version instead beyond `farFrom` (`show`).
                if let f = c.animatedFar {
                    let far = f.node(mats.animated)
                    far.isHidden = true
                    root.addChildNode(far)
                    swaying.append(Swaying(centre: SIMD2(c.centre.x, c.centre.z), near: near, far: far))
                }
            }
            root.addChildNode(n)
        }
        let shown = swaying
        swayBox.withLock { $0 = (w.key, shown) }
        if let geo = built.water.makeGeometry() { root.addChildNode(geo.node(mats.water)) }
        if let geo = built.falls.makeGeometry() { root.addChildNode(geo.node(fallsMaterial(mats), shadow: false)) }
        // The doors, each a node of its own that opens as riders come.
        if !built.doors.isEmpty {
            let doors = MapDoors(built.doors, material: material, drawable: { MapTextures.image(library, $0) != nil })
            root.addChildNode(doors.root)
            madeDoors = (w.key, doors)
        }
        // The map's moving models placed here (a grazing herd, a hen in a farmyard), each a node of its own.
        let design = w.design
        for m in built.moving {
            root.addChildNode(MapLife.Copies.copy(m.model, m.transform, design: design, mats: mats, tints: m.tints, ground: { w.ground($0, $1).h }))
        }
        if LaunchFlags.perf {
            print("[props] built \(built.cells.count) cells, \(built.triangles) triangles (\(built.farTriangles + built.farSwaying) in far versions), textures \(MapTextures.used(library) >> 10) KB")
        }
        return root
    }

    /// The world's material for a slot of a map's meshes (a map texture's own, made once; its faces lit or glowing).
    @MainActor static func material(_ slot: Slot, library: String, pixelArt: Bool, mats: WorldMaterials) -> SCNMaterial {
        switch slot {
        case .props: return mats.props
        case .glow: return mats.glow
        case .windows: return mats.windows
        case .halos: return mats.halos
        case .boards: return mats.boards
        case .pools: return mats.pools
        case .textured(let key) where ModelTextures.isProjected(key):
            return ModelTextureShader.material(key, library: library, pixelArt: pixelArt, mats: mats)
        case .textured(let key):
            guard let image = MapTextures.image(library, ModelLibrary.Sink.texture(key)) else { return ModelLibrary.Sink.glows(key) ? mats.glow : mats.props }
            return mats.mapped(image, pixelArt: pixelArt, glow: ModelLibrary.Sink.glows(key))
        }
    }

    /// A model's meshes (a `Sink`, in its own frame) as nodes drawn with the world's materials: everything it has,
    /// what sways or flutters and its textured faces too (a moving thing's: `MapLife`).
    @MainActor public static func nodes(_ sink: ModelLibrary.Sink, library: String?, pixelArt: Bool, mats: WorldMaterials, shadow: Bool = false) -> [SCNNode] {
        nodes(geometry(sink, library: library), library: library, pixelArt: pixelArt, mats: mats, shadow: shadow)
    }

    /// The same for meshes already made (`geometry`), which any number of copies may share.
    @MainActor static func nodes(_ made: (slots: [(Slot, GeometryBox)], animated: GeometryBox?), library: String?, pixelArt: Bool,
                                 mats: WorldMaterials, shadow: Bool = false) -> [SCNNode] {
        var out = made.slots.map { $0.1.node(material($0.0, library: library, pixelArt: pixelArt, mats: mats), shadow: shadow) }
        if let g = made.animated { out.append(g.node(mats.animated, shadow: shadow)) }
        return out
    }

    /// A model's meshes as geometry, by slot (and what sways), to be drawn with `material` (shared by its copies).
    static func geometry(_ sink: ModelLibrary.Sink, library: String?) -> (slots: [(Slot, GeometryBox)], animated: GeometryBox?) {
        // Bikar's own textures (`base:`) whatever the library.
        let names = sink.textured.keys.map(ModelLibrary.Sink.texture)
        let drawable = library.map { lib in Set(names.filter { MapTextures.image(lib, $0) != nil }) }
            ?? Set(names.filter { $0.hasPrefix(MapTextures.basePrefix) && MapTextures.image("base", $0) != nil })
        return (slots(sink, around: .zero, drawable: drawable).sorted { "\($0.key)" < "\($1.key)" }.map { ($0.key, $0.value) }, sink.animated.makeGeometry())
    }

    /// The world's material for a slot, for a map's library or none (lit or glowing).
    @MainActor static func material(_ slot: Slot, library: String?, pixelArt: Bool, mats: WorldMaterials) -> SCNMaterial {
        // A projected texture's may be Bikar's own (`base:`), with or without a map's library.
        if case .textured(let key) = slot, ModelTextures.isProjected(key) { return ModelTextureShader.material(key, library: library, pixelArt: pixelArt, mats: mats) }
        guard let library else { return slot == .glow ? mats.glow : mats.props }
        return material(slot, library: library, pixelArt: pixelArt, mats: mats)
    }

    /// A geometry that draws nothing: one triangle with no area.
    static func nothing() -> SCNGeometry {
        var m = MeshData()
        m.positions = [.zero, .zero, .zero]
        m.colors = Array(repeating: SIMD4(0, 0, 0, 1), count: 3)
        m.uvs = Array(repeating: .zero, count: 3)
        m.indices = [0, 1, 2]
        return m.makeGeometry()!.geometry
    }

    /// The map's ground and road (theme.json's `ground` and `road`: their textures, the road's edge) on the world's
    /// materials.
    @MainActor static func surfaces(_ w: WorldModel, mats: WorldMaterials) {
        guard let theme = w.design.theme else { return }
        let library = library(w.design)
        func image(_ name: String?, ground: Bool) -> CGImage? {
            guard let name, let library else { return nil }
            return MapTextures.image(library, name, ground: ground)
        }
        mats.setGround(image(theme.ground.texture, ground: true), tile: Float(theme.ground.tile ?? 16), pixelArt: theme.pixelArt)
        mats.setRoad(image(theme.road.texture, ground: false), tile: Float(theme.road.tile ?? 8), pixelArt: theme.pixelArt,
                     edge: theme.road.edge.map { Atmosphere.lin($0) })
    }

    /// Lets go of the plan kept for the latest world (with the models: `ModelLibrary.release`, `onRelease`).
    static func release() {
        cache.withLock { $0 = nil }
        lampBox.withLock { $0 = nil }
        swayBox.withLock { $0 = nil }
    }

    /// The latest world's copies' lamps (their `lamplight`), once they're built (`node`); empty before.
    static func lamps(_ w: WorldModel) -> [SIMD3<Float>] {
        lampBox.withLock { $0?.key == w.key ? $0!.lamps : [] }
    }
    /// The same, their lights that streak the road.
    static func smears(_ w: WorldModel) -> [NightSmear] {
        lampBox.withLock { $0?.key == w.key ? $0!.smears : [] }
    }
    private static let lampBox = LockedBox<(key: String, lamps: [SIMD3<Float>], smears: [NightSmear])?>(nil)

    /// The latest world's doors (`node`), taken once by the ride.
    @MainActor static func takeDoors(_ w: WorldModel) -> MapDoors? {
        defer { madeDoors = nil }
        return madeDoors?.key == w.key ? madeDoors?.doors : nil
    }
    @MainActor private static var madeDoors: (key: String, doors: MapDoors)?

    // MARK: Falling water

    @MainActor private static var falls: (mats: ObjectIdentifier, material: SCNMaterial)?

    /// Falling water: white, with streaks that run down it (worked out from where each pixel is, so it needs no
    /// texture), lit by the scene's sun and fogged like everything else. One per world's materials. On a map whose
    /// water gives light (theme.json's `water.glow`: lava), it falls in that water's colour and glows, at the water's
    /// own pace (`water.flow`).
    @MainActor static func fallsMaterial(_ mats: WorldMaterials) -> SCNMaterial {
        if let f = falls, f.mats == ObjectIdentifier(mats) { return f.material }
        let a = mats.atmosphere
        let m = SCNMaterial()
        m.lightingModel = .lambert
        let hot = a.waterGlow > 0
        m.diffuse.contents = hot ? RideScene.color(a.water) : UIColor.white
        m.emission.contents = hot ? RideScene.color(a.water, min(a.waterGlow, 2.5)) : UIColor(white: 0.12, alpha: 1)
        m.isDoubleSided = true
        let pace = String(format: "%.3f", a.waterFlow)
        m.shaderModifiers = [.surface: """
        #pragma body
        float3 fwp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
        float flane = floor((fwp.x * 0.83 + fwp.z * 0.71) * 1.1);
        float fh = fract(sin(flane * 12.9898) * 43758.5453);
        float ft = scn_frame.time * \(pace);
        float fstreak = 0.5 + 0.5 * sin((fwp.y + ft * (10.0 + fh * 6.0)) * (0.55 + fh * 0.5) + fh * 6.28);
        float ffine = 0.5 + 0.5 * sin((fwp.y + ft * 17.0) * 2.3 + flane * 1.7);
        float fk = 0.66 + 0.26 * fstreak + 0.08 * ffine;
        _surface.diffuse.rgb *= fk;
        _surface.emission.rgb *= \(hot ? "fk * fk * 1.3" : "1.0");
        """]
        mats.fog(m)
        falls = (ObjectIdentifier(mats), m)
        return m
    }
}

extension RoutePolyline: PropRoad {}
