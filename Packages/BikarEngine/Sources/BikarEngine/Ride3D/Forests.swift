import Foundation
import simd
import SceneKit
import BikarCore
import BikarModelKit

/// Woods that read as forest (Base/forests.json, `ForestBook`): grown in layers on forest ground in place of the ground
/// scatter's one-thing-a-cell (`TileBuilder.scatter`), which still grows everything else. The engine here is only how
/// the layers are laid out; what grows, how tall and how close is the book's.
///
/// - **Stands.** The country is split into broad patches (a jittered grid of cells `stands.size` across, its edges
///   warped by noise), each patch of one kind of stand from the book (a beechwood, a sprucewood), its trees and its
///   understorey drawn from the kind's own lists; within `blend` metres of the edge between two, they mix.
/// - **Canopy.** One tall tree a `canopy.spacing` cell where the wood is closed, jittered, thinned into glades by noise
///   `clumps` metres across. Each tree is of an age group (its size times the plant's full height) or a dead snag; near
///   the wood's edges (the road, a glade, the forest's border) a share of trees come from the book's `edges` list, by
///   lakes and the sea from `water`. The nearest few lean in towards the road.
/// - **Understorey.** Saplings, bushes and ferns between the trees (never on a trunk's spot), thicker where the canopy
///   lets the light in, and thickest in the roadside's band of shrubs.
/// - **Ground.** Grass and flowers (in drifts, each drift one palette) on the verge and under the nearest trees, thinning
///   away from the road; stumps, logs and rocks beyond the verge. Only on the ring round the rider, into a mesh of its
///   own (`TileBuilder.Output.cover`) that's drawn only near the camera.
///
/// - **The world's own woods.** Where a world's own trees stand as a wood (`WoodMask`: a real city's mapped trees in its
///   parks, or the trees a map places), the layers grow there too, whatever the country: the understorey and the ground
///   in full, and younger trees between the wood's own, fewer, and never on one of their trunks. Open ground and lone
///   trees are left as they are. In a real city these are its only forests.
///
/// Every layer is a grid anchored to the world, so a tree stands in the same place whichever tile, or detail, builds it.
/// Off with `-bikar-forests off` (to see what they cost); never on a map that brings its own plants
/// (theme.json's `plants`) or a map built of blocks, nor in a real city that has no woods of its own.
public enum Forests {
    // MARK: The switch

    /// For tests: the forests on or off whatever the launch says, for the task (or thread) that sets it.
    @TaskLocal static var forced: Bool?

    /// On, unless launched with `-bikar-forests off`.
    static let chosen = LaunchFlags.value("-bikar-forests") != "off"

    struct Config: Sendable, Equatable {
        var on: Bool
        /// The ground layer's density against Detailed's (`GraphicsProfile.forestCover`).
        var cover: Float = 1
        /// How far from the road the canopy's trees are drawn in full, and in their far versions (`GraphicsProfile.forestDetail`).
        var near: Float = 30
        var far: Float = 230
        /// And in their far versions on the rings further out.
        var outer: Float = 110
    }

    private static let current = LockedBox(Config(on: chosen))

    /// Fixes the ground layer's density for a ride, as its ground starts building (`TerrainStreamer`), so
    /// changing Settings mid-ride applies from the next ride.
    static func configure(_ g: GraphicsProfile) {
        let c = Config(on: chosen, cover: g.forestCover, near: g.forestDetail.near, far: g.forestDetail.far, outer: g.forestDetail.outer)
        current.withLock { $0 = c }
    }

    static var config: Config {
        var c = current.withLock { $0 }
        if let forced { c.on = forced }
        return c
    }

    /// The grass and flowers by the road are drawn only on tiles this close to the camera (the nearest edge: a tile
    /// further off is under a pixel's worth of grass), in a node of this name (so `-bikar-perf` counts it apart).
    /// (Or none of it left above the ground, `GraphicsProfile.coverReach`, so a tile's comes and goes unseen.)
    static let coverDistance: Float = 60
    static let coverNode = "#cover"

    // MARK: The book

    /// The base's recipe, read once.
    static let book: ForestBook? = {
        guard let url = Bundle.main.url(forResource: "forests", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "forests", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        do { return try ForestBook.read(data) } catch {
            print("[forests] forests.json: \(error)")
            return nil
        }
    }()

    // MARK: Plants

    /// A plant ready to grow: its model at each detail (the faces in a tint material apart, for the flowers' colours), how
    /// much to scale it to the book's full height, and its foot (the extent of what's at the ground, in its own frame).
    struct Plant: Sendable {
        var near = MeshData(), far = MeshData(), distant = MeshData()
        var nearTint = MeshData(), farTint = MeshData()
        var sways = false
        var scale: Float = 1
        /// How much wider than its model it's drawn, for its height.
        var girth: Float = 1
        /// How far its foot (its trunk at the ground) reaches from its origin, at its own size.
        var footReach: Float = 0
        /// Its whole extent on the ground's plane, in its own frame (a log's length, a rock's width).
        var extent: (lo: SIMD2<Float>, hi: SIMD2<Float>) = (.zero, .zero)
        /// How far its lowest branches reach out from its trunk (what's under 2.5 m of it, at its own size): a willow's
        /// trail far, a beech's crown is high above.
        var lowReach: Float = 0
        /// How tall it stands, at its own size.
        var height: Float = 0
        /// How far it leans with a bank it grows on (`BankPlants`): a low round one, a bush.
        var leans: Float = 0
        /// How much of the ground's hue it takes in a meadow (`ForestBook.Plant.hue`).
        var hue: Float = 1
        /// The others of its kind (`TreeForms`), each ready to grow as it is.
        var forms: [Plant] = []
        var isEmpty: Bool { near.isEmpty && nearTint.isEmpty }
        /// The one of its kind that stands where the hash `h` is.
        func form(_ h: UInt32) -> Plant {
            guard !forms.isEmpty else { return self }
            let k = Int((h &* 0x9E37_79B1) >> 16) % (forms.count + 1)
            return k == 0 ? self : forms[k - 1]
        }
        /// How far all of it reaches from its origin, at its own size.
        var reach: Float { max(simd_length(extent.lo), simd_length(extent.hi)) }
        /// Half its width on the ground's plane, the mean of across and along, at its own size: its radius, near enough.
        var spread: Float { ((extent.hi.x - extent.lo.x) + (extent.hi.y - extent.lo.y)) / 4 }

        func mesh(_ d: PropKit.Detail) -> MeshData {
            switch d {
            case .near: near
            case .far: far
            case .distant: distant
            }
        }
        func tint(_ d: PropKit.Detail) -> MeshData { d == .near ? nearTint : farTint }
    }

    /// A weighted list of plants, by their place in `Plan.plants`.
    struct Choice: Sendable {
        var plants: [Int] = []
        var cumulative: [Float] = []
        var isEmpty: Bool { plants.isEmpty }

        init() {}
        init(_ list: [ForestBook.Pick], _ index: [String: Int]) {
            let total = list.reduce(0) { $0 + $1.weight }
            var run: Float = 0
            for p in list {
                guard let i = index[p.name] else { continue }
                run += p.weight / max(total, 1e-6)
                plants.append(i)
                cumulative.append(run)
            }
        }

        func pick(_ r: Float) -> Int? {
            for k in cumulative.indices where r < cumulative[k] { return plants[k] }
            return plants.last
        }
    }

    /// One flavour's forest, its names resolved.
    struct Recipe: Sendable {
        let f: ForestBook.Forest
        let stands: [Float]
        /// Each kind of stand's canopy spacing: each has a grid of its own, kept where that stand grows.
        let spacings: [Float]
        let trees: [Choice]
        let under: [Choice]
        let edges: Choice
        let water: Choice
        let snag: Int?
        let ages: [Float]
        let grass: Choice
        let shade: Choice
        let flowers: Int?
        let litter: Choice
    }

    /// One flavour's meadow (`ForestBook.Meadow`), its names resolved.
    struct MeadowRecipe: Sendable {
        let m: ForestBook.Meadow
        let grass: Choice
        /// Each kind of flower's plant, and the kinds' running shares by weight (which a drift is of).
        let blooms: [Int]
        let shares: [Float]
    }

    struct Plan: Sendable {
        let plants: [Plant]
        /// Each plant's name in the book (its footprint's kind for the clash check).
        let names: [String]
        let recipes: [Recipe]
        /// Each flavour's recipe (`ForestBook.flavours`' order), as an index into `recipes`.
        let of: [Int]
        let cover: Float
        let near: Float
        let far: Float
        let outer: Float
        /// What a real city's mown parks grow between their mapped trees (the book's `park`), as an index into `recipes`.
        var park: Int? = nil
        /// The same in a real city's open parkland (the book's `parkland`).
        var parkland: Int? = nil
        /// The woods the world's own trees make, and whether they're its only forests (a real city).
        var woods: WoodMask? = nil
        var ownOnly = false
        /// The gaps the woods leave for a lake to be seen from its roads.
        var views: LakeViews? = nil
        /// The open side of the coast roads.
        var sea: SeaViews? = nil
        /// The meadows, and each flavour's (`ForestBook.flavours`' order) as an index into them (−1: none).
        var meadows: [MeadowRecipe] = []
        var meadowOf: [Int] = []
        /// A real city's open parkland's meadow (the book's `meadows.parkland`), as an index into them.
        var parklandMeadow: Int? = nil
        /// Open desert sand's (`meadows.desert`).
        var desertMeadow: Int? = nil
        /// What grows on a roadside bank (the book's `banks`), by recipe.
        var banks: [Int: (look: ForestBook.Bank, kinds: Choice)] = [:]
    }

    private static let cache = LockedBox<(key: String, plan: Plan?)?>(nil)

    /// The temperate forest's place in `ForestBook.flavours`: what a world without regions grows.
    private static let temperate = ForestBook.flavours.firstIndex(of: "temperate") ?? 0

    /// The recipe for the country at `p`, read at the middle of its 32 m square (as every tile reads it: `grow`).
    @inline(__always) static func recipe(_ plan: Plan, _ w: WorldModel, at p: SIMD2<Float>) -> Int {
        let c = ((p / squares).rounded(.down) + 0.5) * squares
        // A real city's lawns are mown; its open parkland (Richmond Park) grows as the country does.
        // (Its own trees, though, where the book has them: `parkland`.)
        if let city = w.city, let own = city.inParkland(c) ? plan.parkland : plan.park { return own }
        let f = (w.flavour(c) ?? .temperate).rawValue
        return plan.of[ForestBook.flavours.firstIndex(of: f) ?? temperate]
    }

    /// The side of the squares the feel of the country is read in.
    private static let squares: Float = 32

    /// How far beyond the road's edge `p` is, exactly (the tile's grid is a metre or so out on a bend), when it's close.
    @inline(__always) private static func outside(_ w: WorldModel, _ p: SIMD2<Float>) -> Float {
        (w.index.nearest(p, within: 40)?.dist ?? 40) - RouteMap.halfWidth
    }

    /// The world's forests: nil when they're switched off, or the map grows its own plants, is built of blocks or is a
    /// real city with no woods of its own. Made once a world.
    static func plan(_ w: WorldModel) -> Plan? {
        let c = config
        guard c.on, w.blocks == nil, let book else { return nil }
        let key = "\(w.key)|\(ModelLibrary.prefersHi)|\(c.cover)|\(c.near)|\(c.far)|\(c.outer)"
        // Made under the lock, so the tiles building at once wait for one plan rather than each making its own.
        return cache.withLock { hit in
            if let hit, hit.key == key { return hit.plan }
            var made: Plan?
            if MapPlants.kit(w) == nil {
                let woods = woodMask(w)
                if w.city == nil || woods != nil {
                    made = make(book, c)
                    made?.woods = woods
                    made?.ownOnly = w.city != nil
                    made?.sea = SeaViews.of(w)
                    if let plan = made { made?.views = LakeViews.find(w) { plan.recipes[recipe(plan, w, at: $0)].f.water?.views } }
                }
            }
            if LaunchFlags.perf { print("[forests] \(made == nil ? "off" : "on")\(made?.woods == nil ? "" : ", with the world's own woods")\(made?.ownOnly == true ? " only" : "")") }
            hit = (key, made)
            return made
        }
    }

    // MARK: The world's own woods

    /// The woods the world's own trees make (`WoodMask`): a real city's mapped trees, only in its parks (a street's
    /// avenue of planes is no wood), or the trees a map places (props.json), wherever they stand.
    static func woodMask(_ w: WorldModel) -> WoodMask? {
        if let city = w.city {
            let trees = city.trees.map { t in
                WoodMask.Tree(at: t.at, radius: t.spread > 0 ? t.spread : max(2, t.height > 0 ? t.height * 0.22 : 3))
            }
            return WoodMask(trees: trees) { city.greens.contains($0) || city.inParkland($0) }
        }
        let trees: [WoodMask.Tree] = MapPlacements.plan(w).copies.compactMap { c in
            guard case .model(let name) = c.thing, let r = crowns[name] else { return nil }
            return WoodMask.Tree(at: c.at, radius: r * c.scale)
        }
        return WoodMask(trees: trees)
    }

    /// How far the crowns of Bikar's own trees reach (metres, at their own size): the ones a map's woods are made of.
    static let crowns: [String: Float] = [
        "base:broadleaf-tree": 3.6, "base:autumn-tree": 3.4, "base:birch": 2.6, "base:pine": 2.8, "base:pine-snow": 2.8,
        "base:fir": 2.6, "base:poplar": 1.8, "base:willow": 3.5, "base:olive": 2.6, "base:cypress": 1.2, "base:palm": 2.4,
        "base:dead-tree": 2.0, "base:bush": 1.3, "base:forest-beech": 6, "base:forest-oak": 6.5, "base:forest-pine": 3.6,
        "base:forest-spruce": 3.1, "base:broadleaf-mid": 5.3, "base:broadleaf-tall": 8, "base:plane-tree": 8, "base:birch-tall": 4.2,
        "base:pine-tall": 4.3,
    ]

    /// Where the world's own trees are the canopy, the forest's trees between them: this share of its own, and none
    /// within `ownTrunk` metres of one of theirs.
    static let ownCanopy: Float = 0.4
    static let ownTrunk: Float = 4

    private static func make(_ book: ForestBook, _ c: Config) -> Plan? {
        let names = book.plants.keys.sorted()
        var index: [String: Int] = [:]
        for (i, n) in names.enumerated() { index[n] = i }
        var tinted = Set(book.forests.values.compactMap { $0.ground.flowers?.plant } + book.meadows.values.flatMap { $0.blooms.map(\.plant) })
        for flower in [book.park, book.parkland].compactMap({ $0?.ground.flowers?.plant }) { tinted.insert(flower) }
        for bloom in (book.parklandMeadow?.blooms ?? []) + (book.desertMeadow?.blooms ?? []) { tinted.insert(bloom.plant) }
        let plants = names.map { name -> Plant in
            let p = book.plants[name]!
            var out = load(p, tinted: tinted.contains(name))
            // The other trees of its kind, each as tall as the book has it.
            out.forms = TreeForms.of(p.model).dropFirst().map { form in
                var other = p
                other.model = form
                return load(other, tinted: tinted.contains(name))
            }.filter { !$0.isEmpty }
            return out
        }
        var recipes: [Recipe] = []
        var of = [Int](repeating: -1, count: ForestBook.flavours.count)
        func resolve(_ f: ForestBook.Forest) {
            let standTotal = f.stands.reduce(0) { $0 + $1.share }
            var run: Float = 0
            let ageTotal = f.ages.reduce(0) { $0 + $1.share }
            var arun: Float = 0
            recipes.append(Recipe(
                f: f,
                stands: f.stands.map { run += $0.share / standTotal; return run },
                spacings: f.stands.map { $0.spacing ?? f.canopy.spacing },
                trees: f.stands.map { Choice($0.trees, index) },
                under: f.stands.map { Choice($0.under, index) },
                edges: f.edges.map { Choice($0.trees, index) } ?? Choice(),
                water: f.water.map { Choice($0.trees, index) } ?? Choice(),
                snag: f.snags.flatMap { index[$0.plant] },
                ages: f.ages.map { arun += $0.share / ageTotal; return arun },
                grass: Choice(f.ground.grass, index),
                shade: Choice(f.ground.shade, index),
                flowers: f.ground.flowers.flatMap { index[$0.plant] },
                litter: f.ground.litter.map { Choice($0.kinds, index) } ?? Choice()))
        }
        for (k, flavour) in ForestBook.flavours.enumerated() {
            guard let f = book.forests[flavour] else { continue }
            resolve(f)
            of[k] = recipes.count - 1
        }
        guard !recipes.isEmpty else { return nil }
        // The parks' last, so the forests' own places (and their dice) are what they are without it.
        let park = book.park.map { f -> Int in resolve(f); return recipes.count - 1 }
        let parkland = book.parkland.map { f -> Int in resolve(f); return recipes.count - 1 }
        // A flavour without a forest of its own grows the temperate one's (or the first there is).
        let fallback = max(of[temperate], 0)
        of = of.map { $0 >= 0 ? $0 : fallback }
        if LaunchFlags.perf {
            let line = zip(names, plants).map { "\($0.0) \($0.1.near.indices.count / 3)/\($0.1.far.indices.count / 3)/\($0.1.distant.indices.count / 3)×\(String(format: "%.2f", $0.1.scale))" }
            print("[perf] forest plants near/far/distant×scale: " + line.joined(separator: ", "))
        }
        var plan = Plan(plants: plants, names: names, recipes: recipes, of: of, cover: c.cover, near: c.near, far: c.far, outer: c.outer, park: park, parkland: parkland)
        for (k, flavour) in ForestBook.flavours.enumerated() where book.forests[flavour] != nil {
            if let b = book.banks[flavour] { plan.banks[of[k]] = (b, Choice(b.kinds, index)) }
        }
        // The meadows, each flavour's; one without a meadow of its own has the temperate one's.
        var meadowOf = [Int](repeating: -1, count: ForestBook.flavours.count)
        func sow(_ m: ForestBook.Meadow) {
            let total = m.blooms.reduce(0) { $0 + $1.weight }
            var run: Float = 0
            plan.meadows.append(MeadowRecipe(m: m, grass: Choice(m.grass, index), blooms: m.blooms.compactMap { index[$0.plant] },
                                             shares: m.blooms.map { run += $0.weight / max(total, 1e-6); return run }))
        }
        for (k, flavour) in ForestBook.flavours.enumerated() {
            guard let m = book.meadows[flavour] else { continue }
            sow(m)
            meadowOf[k] = plan.meadows.count - 1
        }
        let meadowFallback = meadowOf[temperate] >= 0 ? meadowOf[temperate] : (meadowOf.first { $0 >= 0 } ?? -1)
        plan.meadowOf = meadowOf.map { $0 >= 0 ? $0 : meadowFallback }
        // (Last, so the country's own meadows keep their places, and their dice.)
        if let m = book.parklandMeadow {
            sow(m)
            plan.parklandMeadow = plan.meadows.count - 1
        }
        if let m = book.desertMeadow {
            sow(m)
            plan.desertMeadow = plan.meadows.count - 1
        }
        return plan
    }

    /// A plant's model (or its stand-in while the model isn't there), at each detail, scaled to the book's height.
    private static func load(_ p: ForestBook.Plant, tinted: Bool) -> Plant {
        func ref(_ m: String) -> String { m.contains(":") ? m : "base:" + m }
        var r = ref(p.model)
        if ModelLibrary.model(r) == nil, let or = p.or { r = ref(or) }
        // (There are hundreds of each: a heavy most detailed version is for the few copies nearest the riders, and grass and
        // flowers, grown by the thousand, are never drawn in theirs.)
        guard let near = (p.height ?? 0) > 2 ? ModelLibrary.many(r) : ModelLibrary.model(r, exactly: .near) else { return Plant() }
        let far = ModelLibrary.model(r, exactly: .far) ?? near
        let distant = ModelLibrary.model(r, exactly: .distant) ?? far
        var out = Plant()
        if tinted {
            (out.near, out.nearTint) = split(near)
            (out.far, out.farTint) = split(far)
            out.distant = split(distant).plain
        } else {
            out.near = near.merged
            out.far = far.merged
            out.distant = distant.merged
        }
        out.sways = near.sways
        let b = near.bounds
        let height = b.hi.y
        if let h = p.height, height > 0.01 { out.scale = h / height }
        out.girth = p.girth
        out.leans = p.leans
        out.hue = p.hue
        out.height = max(height, 0)
        // Its foot: whatever stands in the lowest 6% of it, or its lowest 60 cm (a trunk, not a spruce's low twigs); and how
        // far what's low reaches.
        let cut = b.lo.y + min(max(height - b.lo.y, 0.1) * 0.06, 0.6)
        out.extent = (SIMD2(b.lo.x, b.lo.z), SIMD2(b.hi.x, b.hi.z))
        var foot: Float?
        for part in near.parts {
            for piece in part.pieces {
                for q in piece.mesh.positions {
                    let y = q.y + part.pivot.y, xz = SIMD2(q.x + part.pivot.x, q.z + part.pivot.z)
                    if y < 2.5 { out.lowReach = max(out.lowReach, simd_length(xz)) }
                    // (Its bark: a spruce's lowest boughs and a willow's trailing ones are leaves.)
                    guard y <= cut, piece.look != .leaves else { continue }
                    foot = max(foot ?? 0, simd_length(xz))
                }
            }
        }
        out.footReach = foot ?? 0.3 * max(simd_length(SIMD2(b.lo.x, b.lo.z)), simd_length(SIMD2(b.hi.x, b.hi.z)))
        return out
    }

    /// A model's faces that aren't glowing, as `ModelLibrary.Model.merged` makes them, its tint materials' faces apart
    /// (in their vertex colours, to be coloured per copy).
    private static func split(_ m: ModelLibrary.Model) -> (plain: MeshData, tint: MeshData) {
        var plain = MeshData(), tint = MeshData()
        for part in m.parts {
            let at: simd_float4x4 = .place(part.pivot)
            for piece in part.pieces where piece.glow == 0 {
                if piece.tint != nil { tint.append(piece.mesh, at) } else { plain.append(piece.mesh, at) }
            }
        }
        return (plain, tint)
    }

    // MARK: The tile's ground

    /// The ground a tile was built on (`TileBuilder.build`'s grid), read between its points.
    struct TileGround {
        let x0: Float, z0: Float, sp: Float
        let n: Int
        let inner: [WorldModel.Ground]
        let slopes: [Float]
        /// The tile's finer cells beside a road, if it has any.
        var fine: FineGround.Tile? = nil

        /// Away from the nearest road.
        func away(_ p: SIMD2<Float>) -> SIMD2<Float> {
            let d = SIMD2(roadDist(p.x + 1, p.y) - roadDist(p.x - 1, p.y), roadDist(p.x, p.y + 1) - roadDist(p.x, p.y - 1))
            return simd_length(d) > 0.01 ? simd_normalize(d) : .zero
        }

        struct Sample {
            var y: Float
            var roadDist: Float
            var near: WorldModel.Ground
            var slope: Float
        }

        @inline(__always) private func cell(_ x: Float, _ z: Float) -> (i: Int, j: Int, fx: Float, fz: Float) {
            let gx = (x - x0) / sp, gz = (z - z0) / sp
            let i = min(max(Int(gx), 0), n - 1), j = min(max(Int(gz), 0), n - 1)
            return (i, j, min(max(gx - Float(i), 0), 1), min(max(gz - Float(j), 0), 1))
        }

        /// The road's distance at a point of the tile, between the grid's.
        @inline(__always) func roadDist(_ x: Float, _ z: Float) -> Float {
            let (i, j, fx, fz) = cell(x, z)
            let a = inner[j * (n + 1) + i].roadDist, b = inner[j * (n + 1) + i + 1].roadDist
            let c = inner[(j + 1) * (n + 1) + i].roadDist, d = inner[(j + 1) * (n + 1) + i + 1].roadDist
            let ab = a + (b - a) * fx, cd = c + (d - c) * fx
            return ab + (cd - ab) * fz
        }

        /// The height of the ground as it's drawn at a point: on the grid's triangles, split as `TileBuilder` splits them
        /// (one diagonal or the other, in a checkerboard), so what lies on the ground meets it exactly.
        @inline(__always) func surface(_ x: Float, _ z: Float) -> Float {
            if let y = fine?.surface(x, z) { return y }
            let (i, j, fx, fz) = cell(x, z)
            let h00 = inner[j * (n + 1) + i].h, h10 = inner[j * (n + 1) + i + 1].h
            let h01 = inner[(j + 1) * (n + 1) + i].h, h11 = inner[(j + 1) * (n + 1) + i + 1].h
            if (i + j) % 2 == 0 {
                return fx + fz <= 1 ? h00 + (h10 - h00) * fx + (h01 - h00) * fz : h11 + (h01 - h11) * (1 - fx) + (h10 - h11) * (1 - fz)
            }
            return fz >= fx ? h00 + (h11 - h01) * fx + (h01 - h00) * fz : h00 + (h10 - h00) * fx + (h11 - h10) * fz
        }

        /// The height and road distance between the grid's points, and the nearest point's own (its weights, its slope),
        /// as the scatter reads them.
        func sample(_ x: Float, _ z: Float) -> Sample {
            let (i, j, fx, fz) = cell(x, z)
            let g00 = inner[j * (n + 1) + i], g10 = inner[j * (n + 1) + i + 1]
            let g01 = inner[(j + 1) * (n + 1) + i], g11 = inner[(j + 1) * (n + 1) + i + 1]
            let hA = g00.h + (g10.h - g00.h) * fx, hB = g01.h + (g11.h - g01.h) * fx
            let rA = g00.roadDist + (g10.roadDist - g00.roadDist) * fx, rB = g01.roadDist + (g11.roadDist - g01.roadDist) * fx
            let near = fx < 0.5 ? (fz < 0.5 ? g00 : g01) : (fz < 0.5 ? g10 : g11)
            let slope = slopes[(j + (fz < 0.5 ? 0 : 1)) * (n + 1) + i + (fx < 0.5 ? 0 : 1)]
            return Sample(y: fine?.surface(x, z) ?? (hA + (hB - hA) * fz), roadDist: rA + (rB - rA) * fz, near: near, slope: slope)
        }
    }

    /// Whether something may stand at a spot (the scatter's own guards: the roadside's scenes, the race's band, the
    /// map's clearings, lakes, villages, a city's mapped walls and railings): its place, the ground's height, the road's
    /// distance, the biomes' weights, whether it's taller than a bush, and how far it reaches from its spot (a log's length).
    typealias Guard = (SIMD2<Float>, Float, Float, BiomeMix, Bool, Float) -> Bool

    // MARK: Growing

    /// Dice for one spot: the same rolls every time for the same hash.
    private struct Dice {
        var rng: SeededRNG
        init(_ h: UInt32, _ salt: UInt32) { rng = SeededRNG(seed: UInt64(h) << 32 | UInt64(salt)) }
        mutating func roll() -> Float { Float(rng.next() >> 40) / Float(1 << 24) }
    }

    /// The layers' salts: each its own grid and its own dice.
    private enum Salt: UInt32 { case canopy = 0xF0E5_0000, under = 0xF0E6_0000, ground = 0xF0E7_0000, litter = 0xF0E8_0000, meadow = 0xF0E9_0000, bank = 0xF0EA_0000 }

    /// How much of the forest stands at a spot by the country: the forest's own ground, and the farmland's woods.
    @inline(__always) static func weight(_ w: WorldModel, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Float {
        var f = wts[Biome.forest.rawValue]
        let v = wts[Biome.village.rawValue]
        if v > 0.4, w.fieldPlot(p.x, p.y).crop == .wood { f += v }
        return min(f, 1)
    }

    /// How much of the forest stands at a spot: the country's, and the world's own woods (in a real city, only those).
    @inline(__always) static func weight(_ plan: Plan, _ w: WorldModel, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Float {
        let own = plan.woods?.at(p) ?? 0
        return plan.ownOnly ? own : max(weight(w, p, wts), own)
    }

    /// The forest's floor at a spot (the litter's): the forest's own ground, and the world's own woods.
    @inline(__always) private static func floor(_ plan: Plan, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Float {
        let own = plan.woods?.at(p) ?? 0
        return plan.ownOnly ? own : max(wts[Biome.forest.rawValue], own)
    }

    /// How closed the canopy is at a spot: 0 in a glade, 1 where the wood is closed.
    @inline(__always) static func closedness(_ w: WorldModel, _ p: SIMD2<Float>, _ c: ForestBook.Canopy) -> Float {
        sstep(c.open, c.closed, Noise.fbm(p.x / c.clumps, p.y / c.clumps, w.seed &+ 0xC1A, octaves: 3))
    }

    /// The salt of recipe `ri`'s canopy grid for stand kind `k`.
    @inline(__always) private static func canopySalt(_ ri: Int, _ k: Int) -> UInt32 { Salt.canopy.rawValue &+ UInt32(ri << 4 + k) }

    /// The jittered spot of a canopy grid's cell (ci, cj), whether or not a tree grows there (as `grid` lays it out).
    @inline(__always) private static func canopySpot(_ w: WorldModel, _ ci: Int32, _ cj: Int32, _ spacing: Float, _ salt: UInt32) -> SIMD2<Float> {
        let h = Noise.hash(ci, cj, w.seed &+ salt)
        let u = Float(h & 0xFFFF) / 65536, v = Float(h >> 16) / 65536
        return SIMD2((Float(ci) + 0.1 + 0.8 * u) * spacing, (Float(cj) + 0.1 + 0.8 * v) * spacing)
    }

    /// Whether any of recipe `ri`'s canopy spots is within `r` of `p` (a trunk might stand there).
    private static func nearTrunk(_ w: WorldModel, _ p: SIMD2<Float>, _ r: Recipe, _ ri: Int, within d: Float) -> Bool {
        for (k, spacing) in r.spacings.enumerated() {
            let ci = Int32((p.x / spacing).rounded(.down)), cj = Int32((p.y / spacing).rounded(.down))
            for dj: Int32 in -1...1 {
                for di: Int32 in -1...1 where simd_distance_squared(canopySpot(w, ci + di, cj + dj, spacing, canopySalt(ri, k)), p) < d * d { return true }
            }
        }
        return false
    }

    /// The stand at a spot: its kind, the neighbouring stand's kind, and how much of the neighbour's mixes in (0 deep
    /// in a stand, ½ on the edge between two).
    private static func stand(_ w: WorldModel, _ p: SIMD2<Float>, _ r: Recipe) -> (a: Int, b: Int, mix: Float) {
        let size = r.f.standSize
        let s = w.seed &+ 0x57A0
        let warp = SIMD2(Noise.fbm(p.x / (size * 0.8), p.y / (size * 0.8), s, octaves: 2),
                         Noise.fbm(p.x / (size * 0.8) + 17.3, p.y / (size * 0.8) - 9.1, s &+ 1, octaves: 2))
        let q = p + warp * size * 0.5
        let ci = Int32((q.x / size).rounded(.down)), cj = Int32((q.y / size).rounded(.down))
        var d1 = Float.greatestFiniteMagnitude, d2 = d1
        var k1 = 0, k2 = 0
        for dj: Int32 in -1...1 {
            for di: Int32 in -1...1 {
                let h = Noise.hash(ci + di, cj + dj, s &+ 2)
                let c = SIMD2((Float(ci + di) + 0.15 + 0.7 * Float(h & 0xFFFF) / 65536) * size,
                              (Float(cj + dj) + 0.15 + 0.7 * Float(h >> 16) / 65536) * size)
                let d = simd_distance(c, q)
                let kr = Noise.cell(ci + di, cj + dj, s &+ 3)
                let k = r.stands.firstIndex { kr < $0 } ?? (r.stands.count - 1)
                if d < d1 { d2 = d1; k2 = k1; d1 = d; k1 = k } else if d < d2 { d2 = d; k2 = k }
            }
        }
        let blend = r.f.standBlend
        return (k1, k2, blend > 0 ? 0.5 * (1 - sstep(0, blend, d2 - d1)) : 0)
    }

    /// How much a spot is at the wood's edge (0 deep in, 1 at it): by the road, in a glade, at the forest's border.
    @inline(__always) private static func edge(_ r: Recipe, outside: Float, closed: Float, weight: Float) -> Float {
        let start = r.f.roadside.trees, reach = r.f.edges?.reach ?? 0
        let road = reach > 0 ? 1 - sstep(start, start + reach, outside) : 0
        return max(road, (1 - closed) * 0.8, 1 - sstep(0.3, 0.8, weight))
    }

    /// How much a spot is by the water (0 not, 1 at its edge): a lake's shore, or just above the sea.
    private static func water(_ w: WorldModel, _ r: Recipe, _ p: SIMD2<Float>, y: Float) -> Float {
        guard let f = r.f.water else { return 0 }
        var v: Float = 0
        if f.above > 0, let sea = w.waterLevel, y < sea + f.above { v = 1 - max(y - sea, 0) / f.above }
        if f.reach > 0, !w.lakes.isEmpty {
            let d = w.lakes.signedDistance(p, band: f.reach)
            if d < f.reach { v = max(v, 1 - max(d, 0) / f.reach) }
        }
        return v
    }

    /// The canopy's detail at a road distance: full close to the road (where its trunks rise past the camera), its far
    /// version through the wood, its distant one beyond. On the next ring out (400 m and more from the rider) that goes by its
    /// `height` too, a big tree keeping its shape further off, and one at the wood's `edge`, against the sky or across the
    /// water from the road, keeps its far version further still where the graphics level reaches out at all.
    @inline(__always) private static func canopyDetail(_ plan: Plan, _ roadDist: Float, lod: Int, height: Float, edge: Bool) -> PropKit.Detail {
        if lod > 1 { return .distant }
        if lod == 1 {
            let reach = plan.outer * min(max(height / 15, 1), 1.6)
            return roadDist < (edge && plan.outer > 70 ? max(reach, 350) : reach) ? .far : .distant
        }
        return roadDist < plan.near ? .near : (roadDist < plan.far ? .far : .distant)
    }

    /// Visits the spots of a world-anchored jittered grid (`cell` metres) inside the tile, with each one's hash.
    @inline(__always) private static func grid(_ w: WorldModel, _ key: TileKey, _ cell: Float, _ salt: UInt32, inset: Float,
                                               _ body: (SIMD2<Float>, UInt32) -> Void) {
        let x0 = key.origin.x, z0 = key.origin.y, size = key.size
        let i0 = Int32((x0 / cell).rounded(.down)), i1 = Int32(((x0 + size) / cell).rounded(.down))
        let j0 = Int32((z0 / cell).rounded(.down)), j1 = Int32(((z0 + size) / cell).rounded(.down))
        let span = 1 - 2 * inset
        for cj in j0...j1 {
            for ci in i0...i1 {
                let h = Noise.hash(ci, cj, w.seed &+ salt)
                let p = SIMD2((Float(ci) + inset + span * Float(h & 0xFFFF) / 65536) * cell,
                              (Float(cj) + inset + span * Float(h >> 16) / 65536) * cell)
                guard p.x >= x0, p.x < x0 + size, p.y >= z0, p.y < z0 + size else { continue }
                body(p, h)
            }
        }
    }

    /// Copies a plant in: into the cover (grass, flowers), or with the swaying things or the still ones, its tint faces in
    /// `colour`, and the cover's grass and stems times `ground` (`Sward`).
    @inline(__always) private static func put(_ plant: Plant, _ d: PropKit.Detail, _ t: simd_float4x4, shade: Float, phase: Float,
                                              colour: SIMD3<Float>? = nil, ground: SIMD3<Float> = .one, cover: Bool, into out: inout TileBuilder.Output) {
        let tone = phase * 1.37
        let tint = plant.sways && !cover ? PropKit.woodlandTint(tone - tone.rounded(.down)) * shade : SIMD3<Float>(repeating: shade)
        let tinted = plant.tint(d)
        if cover {
            // (Marked, so that the shader sinks it far off: `WorldShaders.coverMark`.)
            let phase = phase + WorldShaders.coverMark
            out.cover.append(plant.mesh(d), t, tint: tint * ground, phase: phase)
            if !tinted.isEmpty { out.cover.append(tinted, t, tint: (colour ?? .one) * shade, phase: phase) }
        } else if plant.sways {
            out.foliage.append(plant.mesh(d), t, tint: tint, phase: phase)
            if !tinted.isEmpty { out.foliage.append(tinted, t, tint: (colour ?? .one) * shade, phase: phase) }
        } else {
            out.props.append(plant.mesh(d), t, tint: tint)
            if !tinted.isEmpty { out.props.append(tinted, t, tint: (colour ?? .one) * shade) }
        }
    }

    /// The shade on the ground at a plant's foot (`ForestBook.Contact`): a disc lying on the ground as it's drawn, the
    /// ground's own colour times 1 − `strength` over its middle half (`contactMaterial` multiplies), fading out to its rim.
    @inline(__always) private static func shade(_ c: ForestBook.Contact, at p: SIMD2<Float>, radius r: Float, _ g: TileGround,
                                                into m: inout MeshData) {
        let sides = 8, lift: Float = 0.04
        let dark = SIMD3<Float>(repeating: 1 - c.strength)
        let mid = m.vertex(SIMD3(p.x, g.surface(p.x, p.y) + lift, p.y), dark)
        // Two rings: the inner as dark as the middle, the outer the ground's own.
        let first = UInt32(m.vertexCount)
        for ring in 0..<2 {
            for k in 0..<sides {
                let a = Float(k) / Float(sides) * 2 * .pi
                let q = p + SIMD2(cos(a), sin(a)) * r * (ring == 0 ? 0.5 : 1)
                _ = m.vertex(SIMD3(q.x, g.surface(q.x, q.y) + lift, q.y), ring == 0 ? dark : .one)
            }
        }
        let n = UInt32(sides)
        for k in 0..<n {
            let i = first + k, j = first + (k + 1) % n
            m.tri(mid, j, i)
            m.quad(i, j, i + n, j + n)
        }
    }

    /// What the shades are drawn with: their colour times what's behind them, never written to the depth buffer, so
    /// they darken the ground and hide behind whatever stands on it.
    @MainActor static let contactMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = RetroTextures.white
        m.blendMode = .multiply
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        // How much of the shade is drawn (`setContactShade`): in a mist nothing throws much shade.
        m.shaderModifiers = [.fragment: """
            #pragma arguments
            float wShade;
            float4 wCover;
            #pragma body
            _output.color.rgb = mix(float3(1.0), _output.color.rgb, wShade * (1.0 - smoothstep(wCover.x, wCover.y, length(_surface.position))));
            """]
        m.setValue(NSNumber(value: 1.0), forKey: "wShade")
        m.set("wCover", SIMD4(1e6, 2e6, 0, 0))
        return m
    }()

    /// How much of the plants' shade on the ground is drawn (1 all of it), as the sky changes: little in a mist.
    @MainActor static func setContactShade(_ k: Float) {
        contactMaterial.setValue(NSNumber(value: k), forKey: "wShade")
    }

    /// How far off the plants by the road have gone into the ground (`GraphicsProfile.coverReach`), and their shade with them.
    /// (The shade goes first: a dark spot with no plant over it shows more than a plant without one.)
    @MainActor static func setCoverReach(_ r: SIMD2<Float>) { contactMaterial.set("wCover", SIMD4(r.x * 0.75, r.y * 0.85, 0, 0)) }

    /// How far to sink something standing on a slope so its foot is in the ground all round.
    @inline(__always) private static func sink(_ foot: Float, slope: Float) -> Float {
        let ny = max(1 - slope, 0.2)
        return foot * (1 / (ny * ny) - 1).squareRoot()
    }

    /// Grows a tile's woods, every layer, as `TileBuilder.scatter` grows the rest. `blocked` is the scatter's guards.
    static func grow(_ plan: Plan, _ w: WorldModel, _ key: TileKey, lod: Int, ground g: TileGround, blocked: Guard,
                     into out: inout TileBuilder.Output) {
        let x0 = key.origin.x, z0 = key.origin.y
        let hw = RouteMap.halfWidth
        let wl = w.waterLevel ?? -100_000
        let record = out.footprints != nil
        // Nothing to do on a tile without forest ground, the farmland that might hold a wood, or the world's own woods.
        let ownWoods = plan.woods?.any(from: key.origin, to: key.origin + SIMD2(repeating: key.size)) ?? false
        guard ownWoods || (!plan.ownOnly && g.inner.contains(where: { $0.weights[Biome.forest.rawValue] > 0.02 || $0.weights[Biome.village.rawValue] > 0.4 })) else { return }
        // The feel of the country, a 32 m square at a time (tiles start on whole squares, so every tile reads it alike).
        let fc = squares
        let m = max(Int(key.size / fc), 1)
        var flavours = [Int](repeating: 0, count: m * m)
        for j in 0..<m {
            for i in 0..<m { flavours[j * m + i] = Self.recipe(plan, w, at: SIMD2(x0 + (Float(i) + 0.5) * fc, z0 + (Float(j) + 0.5) * fc)) }
        }
        let present = Set(flavours)
        func recipe(at p: SIMD2<Float>) -> Int {
            flavours[min(max(Int((p.y - z0) / fc), 0), m - 1) * m + min(max(Int((p.x - x0) / fc), 0), m - 1)]
        }

        for (ri, r) in plan.recipes.enumerated() where present.contains(ri) {
            let f = r.f
            let side = f.roadside

            // The canopy: the tall trees, on a grid for each kind of stand (its trees' own spacing), kept where it grows.
            for (k, spacing) in r.spacings.enumerated() {
                grid(w, key, spacing, canopySalt(ri, k), inset: 0.1) { p, h in
                    let roadDist = g.roadDist(p.x, p.y)
                    let outside = roadDist - hw
                    guard outside >= side.trees, recipe(at: p) == ri else { return }
                    let s = g.sample(p.x, p.y)
                    let wts = s.near.weights
                    let fw = weight(plan, w, p, wts)
                    guard fw > 0.02, s.slope <= 0.55, s.y >= wl + 0.6 else { return }
                    let st = stand(w, p, r)
                    guard st.a == k else { return }
                    var dice = Dice(h, 1)
                    let closed = closedness(w, p, f.canopy)
                    var occupy = f.canopy.fill * closed * min(fw * 1.15, 1)
                    if lod > 0 { occupy *= f.canopy.far }
                    // Fewer on the steep (the ground's drawn twice as steep as it is: a wood climbs most of what looks like a cliff).
                    if s.slope > f.canopy.steep { occupy *= 1 - 0.6 * min((s.slope - f.canopy.steep) / max(0.55 - f.canopy.steep, 0.01), 1) }
                    // In the world's own wood its trees are the canopy: fewer of the forest's, younger, and off their trunks.
                    let own = plan.woods.map { plan.ownOnly || $0.at(p) > weight(w, p, wts) } ?? false
                    if own { occupy *= ownCanopy }
                    // By a lake, a few trunks only where the road looks out over it.
                    if let views = plan.views { occupy *= views.share(p) }
                    guard dice.roll() < occupy, !blocked(p, s.y, roadDist, wts, true, 0.6) else { return }
                    if own, plan.woods?.nearTrunk(p, within: ownTrunk) == true { return }
                    // What it is: a snag, a tree by the water, at the wood's edge, or of its stand; and how old.
                    var kind: Int?
                    var size: ClosedRange<Float>
                    var shore = false
                    let age = dice.roll()
                    let oldest = own ? min(1, f.ages.count - 1) : 0
                    let a = max(r.ages.firstIndex { age < $0 } ?? (f.ages.count - 1), oldest)
                    size = f.ages[a].size
                    if let snag = r.snag, let sn = f.snags, dice.roll() < sn.share {
                        kind = snag
                        size = sn.size
                    } else {
                        let u = dice.roll()
                        let wet = r.water.isEmpty ? 0 : water(w, r, p, y: s.y)
                        shore = wet > 0
                        if wet > 0, u < (f.water?.share ?? 0) * wet {
                            kind = r.water.pick(dice.roll())
                        } else if !r.edges.isEmpty, dice.roll() < (f.edges?.share ?? 0) * edge(r, outside: outside, closed: closed, weight: fw) {
                            kind = r.edges.pick(dice.roll())
                        } else {
                            kind = r.trees[dice.roll() < st.mix ? st.b : st.a].pick(dice.roll())
                        }
                    }
                    guard let kind else { return }
                    let plant = plan.plants[kind].form(h)
                    guard !plant.isEmpty else { return }
                    let scale = plant.scale * mix(size.lowerBound, size.upperBound, dice.roll())
                    // Its low branches over the bank, not trailing in a lake.
                    let low = plant.lowReach * scale * plant.girth
                    if low > 2, !w.lakes.isEmpty, w.lakes.signedDistance(p, band: low) < low - 2 { return }
                    let yaw = dice.roll() * 2 * .pi
                    var t = simd_float4x4.place(.zero, yaw: yaw, scale: scale)
                    // The nearest few lean in over the road.
                    let leanRoll = dice.roll(), leanAngle = dice.roll()
                    if outside < side.trees + side.lean.reach, leanRoll < side.lean.share {
                        let e: Float = 1
                        let gx = w.ground(p.x + e, p.y).roadDist - w.ground(p.x - e, p.y).roadDist
                        let gz = w.ground(p.x, p.y + e).roadDist - w.ground(p.x, p.y - e).roadDist
                        let grad = SIMD2(gx, gz)
                        if simd_length(grad) > 0.2 {
                            let d = -simd_normalize(grad)
                            let angle = mix(side.lean.angle.lowerBound, side.lean.angle.upperBound, leanAngle) * .pi / 180
                            t = simd_float4x4(simd_quatf(angle: angle, axis: simd_normalize(SIMD3(d.y, 0, -d.x)))) * t
                        }
                    }
                    let footR = plant.footReach * scale * plant.girth
                    // Close to the road, its trunk's edge as far off as the scatter's, by the road's exact distance.
                    if outside < side.trees + 3, Self.outside(w, p) - footR < side.trees - 1 { return }
                    // (A big tree's roots off what stands by the road as well: a telegraph pole.)
                    if footR > 1.2, roadDist < hw + 14, blocked(p, s.y, roadDist, wts, true, footR) { return }
                    // And one whose boughs come down to the ground keeps them off the tarmac, the crowd, the clearings and the
                    // houses.
                    if low > footR + 0.8, roadDist < hw + 50 {
                        let boughs = low * 0.85
                        if Self.outside(w, p) - boughs < 0.6 || blocked(p, s.y, roadDist, wts, true, boughs) { return }
                    }
                    // (The models' own feet are a little in the ground already: only a slope sinks them further.)
                    t.columns.3 = SIMD4(p.x, s.y - sink(footR, slope: s.slope), p.y, 1)
                    let shade = 0.86 + dice.roll() * 0.24, phase = dice.roll() * 7.3
                    // No two alike: its girth, and each a little broader, narrower or taller than the next.
                    let broad = plant.girth * (0.9 + 0.2 * dice.roll()), deep = plant.girth * (0.9 + 0.2 * dice.roll())
                    t = t * simd_float4x4(diagonal: SIMD4<Float>(broad, 0.93 + 0.14 * dice.roll(), deep, 1))
                    let detail = canopyDetail(plan, roadDist, lod: lod, height: plant.height * scale, edge: shore || fw < 0.6 || closed < 0.3)
                    put(plant, detail, t, shade: shade, phase: phase, cover: false, into: &out)
                    if record, roadDist < hw + 16 {
                        out.footprints!.append(.round(.terrain, "tree", SIMD3(p.x, s.y - 0.3, p.y), radius: max(footR, 0.2), height: 3))
                    }
                }
            }

            // The rest grows only round the rider.
            guard lod == 0 else { continue }

            // The understorey: saplings, bushes and ferns between the trees.
            let us = f.understorey
            grid(w, key, us.spacing, Salt.under.rawValue &+ UInt32(ri), inset: 0.05) { p, h in
                let roadDist = g.roadDist(p.x, p.y)
                let outside = roadDist - hw
                guard outside >= side.shrubs.lowerBound, roadDist < 240, recipe(at: p) == ri else { return }
                var dice = Dice(h, 2)
                let s = g.sample(p.x, p.y)
                let wts = s.near.weights
                let fw = weight(plan, w, p, wts)
                guard fw > 0.02, s.slope <= 0.55, s.y >= wl + 0.6 else { return }
                if plan.woods?.nearTrunk(p, within: 1.2) == true { return }
                let closed = closedness(w, p, f.canopy)
                let light = max(1 - closed, edge(r, outside: outside, closed: closed, weight: fw) * 0.6)
                var occupy = us.fill + (us.glades - us.fill) * light
                // In thickets, with the floor clear between; and thinner back from the road, behind the trees.
                if us.clumps > 0 { occupy = min(occupy * 1.6 * sstep(-0.15, 0.25, Noise.fbm(p.x / us.clumps, p.y / us.clumps, w.seed &+ 0x7B1C, octaves: 2)), 1) }
                if outside > 60 { occupy *= 0.5 }
                if side.shrubs.contains(outside) { occupy = max(occupy, side.fill) }
                guard dice.roll() < occupy * fw else { return }
                guard !nearTrunk(w, p, r, ri, within: 1.6), !blocked(p, s.y, roadDist, wts, false, 0.7) else { return }
                let st = stand(w, p, r)
                guard let kind = r.under[dice.roll() < st.mix ? st.b : st.a].pick(dice.roll()) else { return }
                let plant = plan.plants[kind]
                guard !plant.isEmpty else { return }
                var scale = plant.scale * mix(us.size.lowerBound, us.size.upperBound, dice.roll())
                // Nothing tall in a lake's view.
                if let views = plan.views, plant.height * scale > views.tallest(p) { return }
                if let sea = plan.sea, sea.hides(w, p, top: s.y + plant.height * scale, roadDist: roadDist) { return }
                // A bush leans with a bank; a sapling or a fern stands up.
                let bank = plant.leans > 0 ? BankPlants.stand(g.gradient(p.x, p.y), leans: plant.leans) : BankPlants.Stand()
                scale *= bank.size
                var t = bank.lean * simd_float4x4.place(.zero, yaw: dice.roll() * 2 * .pi, scale: scale)
                let down = max(plant.leans > 0 ? plant.height * scale * bank.sink : 0, sink(plant.footReach * scale * 0.5, slope: s.slope))
                t.columns.3 = SIMD4(p.x, s.y - down, p.y, 1)
                put(plant, roadDist < 40 ? .near : .far, t, shade: 0.84 + dice.roll() * 0.26, phase: dice.roll() * 7.3, cover: false, into: &out)
                if let c = f.ground.contact, plan.cover > 0, outside <= f.ground.reach, plant.height * scale <= c.below {
                    shade(c, at: p, radius: min(plant.spread * scale * c.size, c.most), g, into: &out.contact)
                }
                if record, roadDist < hw + 16 {
                    // Soft things, saplings too: they grow up against anything (ClashTests' cover).
                    out.footprints!.append(.round(.terrain, plan.names[kind].contains("fern") ? "fern" : "bush", SIMD3(p.x, s.y - 0.3, p.y),
                                                  radius: 0.7 * scale, height: 3))
                }
            }

            // The ground: grass and flowers by the road, ferns under the trees.
            let gr = f.ground
            if plan.cover > 0 {
                let span = max(gr.reach - side.verge.upperBound, 0.1)
                var sward = Sward(gr.match, w, key, g)
                grid(w, key, gr.spacing, Salt.ground.rawValue &+ UInt32(ri), inset: 0) { p, h in
                    let roadDist = g.roadDist(p.x, p.y)
                    let outside = roadDist - hw
                    guard outside >= side.verge.lowerBound, outside <= gr.reach, recipe(at: p) == ri else { return }
                    var dice = Dice(h, 3)
                    let s = g.sample(p.x, p.y)
                    let wts = s.near.weights
                    // (The farmland's woods have it too.)
                    let fw = weight(plan, w, p, wts)
                    guard fw > 0.02, s.slope <= 0.55, s.y >= wl + 0.6 else { return }
                    let verge = outside <= side.verge.upperBound
                    let fill = verge ? gr.fill : mix(gr.fill, gr.fade, (outside - side.verge.upperBound) / span)
                    // In clumps, with gaps between: a sward, not a planting.
                    let clump = gr.clumps > 0 ? sstep(-0.2, 0.3, Noise.fbm(p.x / gr.clumps, p.y / gr.clumps, w.seed &+ 0x6A55, octaves: 2)) : 1
                    guard dice.roll() < fill * fw * plan.cover * (verge ? 0.5 + 0.5 * clump : 0.25 + 0.75 * clump), !blocked(p, s.y, roadDist, wts, false, 0.3) else { return }
                    var kind: Int?
                    var colours: [SIMD3<Float>]?
                    var copies = 1
                    if let fl = gr.flowers, let flowers = r.flowers, let palette = drift(w, p, fl), dice.roll() < fl.share * (verge ? 1 : 0.6) {
                        kind = flowers
                        colours = fl.palettes[palette]
                        copies = fl.stems
                    } else {
                        kind = (verge || r.shade.isEmpty ? r.grass : r.shade).pick(dice.roll())
                        if clump > 0.6 { copies = gr.tufts }
                    }
                    guard let kind else { return }
                    let plant = plan.plants[kind]
                    guard !plant.isEmpty else { return }
                    let ground = sward.tint(at: p, hue: plant.hue)
                    for c in 0..<copies {
                        // The first on its spot, the rest of a clump round it (never onto the road).
                        var q = p, y = s.y
                        if c > 0 {
                            q += SIMD2(dice.roll() - 0.5, dice.roll() - 0.5) * gr.spacing * 0.9
                            guard g.roadDist(q.x, q.y) - hw >= side.verge.lowerBound else { continue }
                            y = g.sample(q.x, q.y).y
                        }
                        // (By the road itself, its true distance: round a bend the tile's, read between its corners, can be a
                        // metre out.)
                        if outside < 3, Self.outside(w, q) < side.verge.lowerBound * 0.5 { continue }
                        if outside < RouteDressing.bankWidest, let on = RouteDressing.bankHeight(w, q, ground: y) { y = on }
                        let scale = plant.scale * mix(gr.size.lowerBound, gr.size.upperBound, dice.roll())
                        var t = simd_float4x4.place(.zero, yaw: dice.roll() * 2 * .pi, scale: scale)
                        t.columns.3 = SIMD4(q.x, y, q.y, 1)
                        let colour = colours.map { $0[min(Int(dice.roll() * Float($0.count)), $0.count - 1)] }
                        put(plant, .near, t, shade: mix(gr.tone.lowerBound, gr.tone.upperBound, dice.roll()), phase: dice.roll() * 7.3,
                            colour: colour, ground: ground, cover: true, into: &out)
                        if let c = gr.contact, plant.height * scale <= c.below {
                            shade(c, at: q, radius: min(plant.spread * scale * c.size, c.most), g, into: &out.contact)
                        }
                    }
                }
            }

            if plan.cover > Self.smoothCover, let bank = plan.banks[ri] { banks(plan, bank.look, bank.kinds, ri, w, key, ground: g, at: recipe, blocked: blocked, into: &out) }

            // Litter: stumps, logs and rocks in the wood.
            if let li = gr.litter, !r.litter.isEmpty {
                grid(w, key, li.spacing, Salt.litter.rawValue &+ UInt32(ri), inset: 0.1) { p, h in
                    let roadDist = g.roadDist(p.x, p.y)
                    let outside = roadDist - hw
                    guard outside >= side.shrubs.lowerBound, outside <= li.reach, recipe(at: p) == ri else { return }
                    var dice = Dice(h, 4)
                    let s = g.sample(p.x, p.y)
                    let wts = s.near.weights
                    let fw = floor(plan, p, wts)
                    guard fw > 0.02, s.slope <= 0.55, s.y >= wl + 0.6, dice.roll() < li.fill * fw else { return }
                    guard let kind = r.litter.pick(dice.roll()) else { return }
                    let plant = plan.plants[kind]
                    guard !plant.isEmpty else { return }
                    let scale = plant.scale * mix(0.8, 1.25, dice.roll())
                    let reach = plant.reach * scale
                    // Kept off the verge and the trunks, however long it is.
                    guard outside - reach >= side.shrubs.lowerBound, Self.outside(w, p) - reach >= side.shrubs.lowerBound,
                          !nearTrunk(w, p, r, ri, within: reach + 0.8), plan.woods?.nearTrunk(p, within: reach + 0.8) != true,
                          w.lakes.isEmpty || w.lakes.signedDistance(p, band: reach + 1) > reach,
                          !blocked(p, s.y, roadDist, wts, true, reach) else { return }
                    let yaw = dice.roll() * 2 * .pi
                    var t = simd_float4x4.place(.zero, yaw: yaw, scale: scale)
                    t.columns.3 = SIMD4(p.x, s.y - sink(reach * 0.5, slope: s.slope) * 0.5, p.y, 1)
                    // Small and low: past the ground's plants the far version is as good.
                    put(plant, roadDist < 35 ? .near : .far, t, shade: 0.86 + dice.roll() * 0.24, phase: 0, cover: false, into: &out)
                    if record, roadDist < hw + 16 + reach {
                        let mid = (plant.extent.lo + plant.extent.hi) / 2 * scale, half = (plant.extent.hi - plant.extent.lo) / 2 * scale
                        let c = cos(yaw), sn = sin(yaw)
                        let centre = p + SIMD2(mid.x * c + mid.y * sn, -mid.x * sn + mid.y * c)
                        out.footprints!.append(Footprint(system: .terrain, kind: plan.names[kind], centre: centre,
                                                         half: simd_max(half, SIMD2(repeating: 0.2)), yaw: yaw, y0: s.y - 0.3, y1: s.y + 2.7))
                    }
                }
            }
        }
    }

    /// The simplest level's cover (`GraphicsProfile.forestCover`): no banks and no verge grass.
    static let smoothCover: Float = 0.2

    /// The banks beside a road through the woods (`ForestBook.Bank`): ivy, brambles, ferns and leaves lying with the slope, in
    /// clumps of one kind, where the ground is too steep for the rest. In the cover drawn near the camera, as the ground's is.
    private static func banks(_ plan: Plan, _ b: ForestBook.Bank, _ kinds: Choice, _ ri: Int, _ w: WorldModel, _ key: TileKey, ground g: TileGround,
                              at recipe: (SIMD2<Float>) -> Int, blocked: Guard, into out: inout TileBuilder.Output) {
        let hw = RouteMap.halfWidth, wl = w.waterLevel ?? -100_000
        grid(w, key, b.spacing, Salt.bank.rawValue &+ UInt32(ri), inset: 0) { p, h in
            let roadDist = g.roadDist(p.x, p.y), outside = roadDist - hw
            guard outside >= 1, outside <= b.reach, recipe(p) == ri else { return }
            let s = g.sample(p.x, p.y)
            guard b.slope.contains(s.slope), s.y >= wl + 0.6 else { return }
            let fw = weight(plan, w, p, s.near.weights)
            guard fw > 0.02 else { return }
            var dice = Dice(h, 7)
            let clump = Noise.fbm(p.x / b.clumps, p.y / b.clumps, w.seed &+ 0xBA4C, octaves: 2)
            // Thicker the steeper, and thinning out at its reach.
            let there = sstep(b.slope.lowerBound, b.slope.lowerBound + 0.08, s.slope) * (1 - 0.5 * sstep(b.reach * 0.4, b.reach * 0.7, outside) - 0.5 * sstep(b.reach * 0.7, b.reach, outside))
            guard dice.roll() < b.fill * sstep(0.02, 0.3, fw) * plan.cover * there * (1 - b.gaps * (1 - sstep(-0.15, 0.2, clump))), !blocked(p, s.y, roadDist, s.near.weights, false, 0.6) else { return }
            // Mostly its neighbours' kind.
            let patch = Noise.fbm(p.x / (b.clumps * 1.6) + 31, p.y / (b.clumps * 1.6) - 17, w.seed &+ 0xBA4D, octaves: 2) * 1.4 + 0.5
            guard let kind = kinds.pick(dice.roll() < 0.7 ? min(max(patch, 0), 0.999) : dice.roll()) else { return }
            let plant = plan.plants[kind]
            guard !plant.isEmpty, outside > 1 || Self.outside(w, p) > 0.8 else { return }
            let up = g.gradient(p.x, p.y), stand = BankPlants.stand(up, leans: plant.leans)
            let flat = plant.leans >= 1, scale = plant.scale * mix(b.size.lowerBound, b.size.upperBound, dice.roll()) * (flat ? 1 : stand.size)
            // (What lies flat on the bank hangs down it.)
            let turn = dice.roll(), yaw = flat && simd_length(up) > 0.1 ? atan2(-up.x, -up.y) + (turn - 0.5) : turn * 2 * .pi
            var t = stand.lean * simd_float4x4.place(.zero, yaw: yaw, scale: scale)
            t.columns.3 = SIMD4(p.x, s.y - (flat ? 0 : plant.height * scale * stand.sink * 0.5), p.y, 1)
            put(plant, .near, t, shade: mix(b.tone.lowerBound, b.tone.upperBound, dice.roll()), phase: dice.roll() * 7.3, cover: true, into: &out)
        }
    }

    /// The flower drift a spot is in, if any: drifts are round patches, about `drifts` metres across, on a share of the
    /// ground (`cover`), each one palette (its index in `palettes`).
    private static func drift(_ w: WorldModel, _ p: SIMD2<Float>, _ fl: ForestBook.Flowers) -> Int? {
        let size = fl.drifts
        let ci = Int32((p.x / size).rounded(.down)), cj = Int32((p.y / size).rounded(.down))
        let s = w.seed &+ 0xF10A
        for dj: Int32 in -1...1 {
            for di: Int32 in -1...1 {
                let h = Noise.hash(ci + di, cj + dj, s)
                guard Float(h & 0xFF) / 256 < fl.cover else { continue }
                let c = SIMD2((Float(ci + di) + 0.2 + 0.6 * Float((h >> 8) & 0xFF) / 256) * size,
                              (Float(cj + dj) + 0.2 + 0.6 * Float((h >> 16) & 0xFF) / 256) * size)
                let radius = size * (0.3 + 0.3 * Float(h >> 24) / 256)
                // A ragged edge: the drift thins out over its last third.
                let d = simd_distance(c, p) / radius
                if d < 1, d < 0.66 || Noise.cell(Int32(p.x * 2), Int32(p.y * 2), s) > (d - 0.66) * 3 {
                    return Int(Noise.hash(ci + di, cj + dj, s &+ 1) % UInt32(fl.palettes.count))
                }
            }
        }
        return nil
    }

    // MARK: Meadows

    /// How dry open parkland's grass may be and still be grass: its ground runs from 0.08 to 0.18 (`WorldModel.cityLook`),
    /// and the bracken across it is drier.
    static let parklandDry: Float = 0.2

    /// Grows a tile's meadows (`ForestBook.Meadow`): grass and wild flowers on the open country's grass near the road,
    /// outside the woods, into the cover drawn near the camera. Only round the rider (`lod` 0), as the woods' ground is.
    static func meadows(_ plan: Plan, _ w: WorldModel, _ key: TileKey, lod: Int, ground g: TileGround, blocked: Guard,
                        into out: inout TileBuilder.Output) {
        // `-bikar-meadows off`: none (screenshots before and after).
        guard lod == 0, plan.cover > 0, !plan.meadows.isEmpty, w.blocks == nil, LaunchFlags.value("-bikar-meadows") != "off" else { return }
        let hw = RouteMap.halfWidth
        let wl = w.waterLevel ?? -100_000
        let reach = plan.meadows.map(\.m.reach).max() ?? 0
        guard g.inner.contains(where: { $0.roadDist < hw + reach + 10 }) else { return }
        // Each flavour's meadow, a 32 m square at a time (as the woods read it).
        let x0 = key.origin.x, z0 = key.origin.y
        let fc = squares
        let n = max(Int(key.size / fc), 1)
        var which = [Int](repeating: -1, count: n * n)
        for j in 0..<n {
            for i in 0..<n {
                let c = SIMD2(x0 + (Float(i) + 0.5) * fc, z0 + (Float(j) + 0.5) * fc)
                if let own = plan.parklandMeadow, let city = w.city, city.inParkland(c) {
                    which[j * n + i] = own
                    continue
                }
                if let own = plan.desertMeadow, g.sample(c.x, c.y).near.weights[Biome.desert.rawValue] > 0.5 {
                    which[j * n + i] = own
                    continue
                }
                let f = (w.flavour(c) ?? .temperate).rawValue
                which[j * n + i] = plan.meadowOf[ForestBook.flavours.firstIndex(of: f) ?? temperate]
            }
        }
        func meadow(at p: SIMD2<Float>) -> Int {
            which[min(max(Int((p.y - z0) / fc), 0), n - 1) * n + min(max(Int((p.x - x0) / fc), 0), n - 1)]
        }
        // Whether the ground is open grass, read once for each 2.5 m cell of the tile (the ground's look is costly, and the
        // grass is the grass for metres at a time): not the woods (their own ground grows there), nor a city's mown
        // lawns (only its parkland), and by the ground's own reckoning not paved, the road's shoulder, a wood's floor,
        // soil, sand or snow, nor a crop drier than hay. (Parkland's rough grass is tawnier than any lawn, but grass.)
        let gc: Float = 2.5
        let gn = Int((key.size / gc).rounded(.up))
        var grassy = [Int8](repeating: -1, count: gn * gn)
        func grass(at p: SIMD2<Float>) -> Bool {
            let i = min(max(Int((p.x - x0) / gc), 0), gn - 1), j = min(max(Int((p.y - z0) / gc), 0), gn - 1)
            if grassy[j * gn + i] < 0 {
                let c = SIMD2(x0 + (Float(i) + 0.5) * gc, z0 + (Float(j) + 0.5) * gc)
                let s = g.sample(c.x, c.y)
                let parkland = w.city?.inParkland(c)
                var ok = weight(plan, w, c, s.near.weights) < 0.4 && parkland ?? true
                if ok {
                    // (Without the road's verge: the grass comes to its gravel's edge, from the meadow's own `from`.)
                    let look = w.groundLook(s.near, x: c.x, z: c.y, slope: s.slope, bare: true).surface
                    // (A desert's is its sand, and the desert's alone.)
                    ok = which[min(Int((c.y - z0) / fc), n - 1) * n + min(Int((c.x - x0) / fc), n - 1)] == plan.desertMeadow
                        ? look.x > 0.6 && look.y > -0.2 && look.y < 0.3
                        : look.x > -0.05 && look.x < (parkland == true ? Self.parklandDry : 0.09) && look.y > -0.2 && look.y < 0.3
                }
                grassy[j * gn + i] = ok ? 1 : 0
            }
            return grassy[j * gn + i] == 1
        }
        for (mi, r) in plan.meadows.enumerated() where which.contains(mi) {
            let md = r.m
            let span = max(md.reach - md.from, 0.1)
            var sward = Sward(md.match, w, key, g)
            // The road's own banks are grass whatever the field below is: tufts over them, and over their foot.
            if plan.cover > Self.smoothCover, mi != plan.desertMeadow, mi != plan.parklandMeadow, w.city == nil {
                grid(w, key, md.spacing * 0.5, Salt.bank.rawValue &+ 0x100 &+ UInt32(mi), inset: 0) { p, h in
                    let roadDist = g.roadDist(p.x, p.y), outside = roadDist - hw
                    guard outside > 0.2, outside < RouteDressing.bankWidest + 0.5, meadow(at: p) == mi else { return }
                    let s = g.sample(p.x, p.y), wts = s.near.weights
                    guard wts[Biome.snow.rawValue] + wts[Biome.mars.rawValue] + wts[Biome.grid.rawValue] + wts[Biome.city.rawValue] + wts[Biome.desert.rawValue] < 0.4,
                          Self.outside(w, p) > 0.35 else { return }
                    let top = RouteDressing.bankHeight(w, p, ground: s.y)
                    guard top != nil || RouteDressing.bankHeight(w, p - g.away(p) * 0.6, ground: s.y) != nil else { return }
                    var dice = Dice(h, 9)
                    guard dice.roll() < 0.85 * plan.cover, !blocked(p, s.y, roadDist, wts, false, 0.3), let kind = r.grass.pick(dice.roll()) else { return }
                    let plant = plan.plants[kind]
                    guard !plant.isEmpty else { return }
                    let scale = plant.scale * mix(md.size.lowerBound, md.size.upperBound, dice.roll()) * mix(0.7, 1, sstep(0.4, 1.8, outside))
                    var t = simd_float4x4.place(.zero, yaw: dice.roll() * 2 * .pi, scale: scale)
                    t.columns.3 = SIMD4(p.x, top.map { $0 + 0.12 } ?? s.y - 0.04, p.y, 1)
                    put(plant, .near, t, shade: mix(md.tone.lowerBound, md.tone.upperBound, dice.roll()), phase: dice.roll() * 7.3,
                        ground: sward.tint(at: p, hue: plant.hue), cover: true, into: &out)
                }
            }
            grid(w, key, md.spacing, Salt.meadow.rawValue &+ UInt32(mi), inset: 0) { p, h in
                guard meadow(at: p) == mi else { return }
                let roadDist = g.roadDist(p.x, p.y)
                let outside = roadDist - hw
                guard outside >= md.from, outside <= md.reach else { return }
                var dice = Dice(h, 5)
                // Thinning away from the road, and in clumps with thinner ground between: a sward, not a planting.
                let fill = md.fill + (md.fade - md.fill) * (outside - md.from) / span
                let clump = md.clumps > 0 ? sstep(-0.2, 0.3, Noise.fbm(p.x / md.clumps, p.y / md.clumps, w.seed &+ 0x3EAD, octaves: 2)) : 1
                // (By the road its flowers' drifts are clumps too.)
                let beside = md.beside.flatMap { outside < $0.within ? $0 : nil }
                let drift = beside.flatMap { meadowDrift(w, p, r, mi, cover: $0.cover, size: $0.drifts) }
                let thick = 1 - md.gaps + md.gaps * clump, roll = dice.roll()
                guard roll < fill * plan.cover * (drift == nil ? thick : 1) else { return }
                let s = g.sample(p.x, p.y)
                guard s.slope <= 0.6, s.y >= wl + 0.4 else { return }
                let wts = s.near.weights
                guard grass(at: p), !blocked(p, s.y, roadDist, wts, false, 0.3) else { return }
                // A drift's flowers, a lone flower, or grass.
                var kind: Int?
                var colours: [SIMD3<Float>]?
                var copies = 1
                if let d = drift ?? (beside == nil ? meadowDrift(w, p, r, mi, cover: md.cover, size: md.drifts) : nil), dice.roll() < beside?.share ?? md.share {
                    kind = r.blooms[d.kind]
                    colours = md.blooms[d.kind].palettes[d.palette]
                    copies = beside?.stems ?? md.stems
                } else if dice.roll() < md.dotted, !r.blooms.isEmpty {
                    let k = r.shares.firstIndex { dice.roll() < $0 } ?? r.blooms.count - 1
                    kind = r.blooms[k]
                    let palettes = md.blooms[k].palettes
                    colours = palettes[min(Int(dice.roll() * Float(palettes.count)), palettes.count - 1)]
                } else {
                    // (A drift's bare ground stays bare between its flowers.)
                    guard drift == nil || roll < fill * plan.cover * thick else { return }
                    kind = r.grass.pick(dice.roll())
                    if clump > 0.6 { copies = md.tufts }
                }
                guard let kind else { return }
                let plant = plan.plants[kind]
                guard !plant.isEmpty else { return }
                let ground = sward.tint(at: p, hue: plant.hue)
                // On a slope its blades stand up and its feet follow the ground, or half of it is buried and the rest is a line.
                let fall = g.gradient(p.x, p.y), steep = simd_length(fall), tip = steep > 0.9 ? fall * (0.9 / steep) : fall
                for c in 0..<copies {
                    // The first on its spot, the rest of a clump round it (never onto the road).
                    var q = p, y = s.y
                    if c > 0 {
                        q += SIMD2(dice.roll() - 0.5, dice.roll() - 0.5) * md.spacing * 0.9
                        guard g.roadDist(q.x, q.y) - hw >= md.from else { continue }
                        y = g.sample(q.x, q.y).y
                    }
                    // (On the road's own bank, where that's over the ground.)
                    if outside < RouteDressing.bankWidest, let on = RouteDressing.bankHeight(w, q, ground: y) { y = on }
                    let scale = plant.scale * (md.size.lowerBound + (md.size.upperBound - md.size.lowerBound) * dice.roll())
                    var t = simd_float4x4.place(.zero, yaw: dice.roll() * 2 * .pi, scale: scale)
                    t.columns.0.y = t.columns.0.x * tip.x + t.columns.0.z * tip.y
                    t.columns.2.y = t.columns.2.x * tip.x + t.columns.2.z * tip.y
                    t.columns.3 = SIMD4(q.x, y, q.y, 1)
                    let colour = colours.map { $0[min(Int(dice.roll() * Float($0.count)), $0.count - 1)] }
                    put(plant, .near, t, shade: md.tone.lowerBound + (md.tone.upperBound - md.tone.lowerBound) * dice.roll(), phase: dice.roll() * 7.3,
                        colour: colour, ground: ground, cover: true, into: &out)
                    if let c = md.contact, plant.height * scale <= c.below {
                        shade(c, at: q, radius: min(plant.spread * scale * c.size, c.most), g, into: &out.contact)
                    }
                }
            }
        }
    }

    /// The meadow's flower drift a spot is in, if any: which of its kinds and which of that kind's palettes. Drifts are round
    /// patches about `size` metres across on a share of the ground (`cover`), ragged at the edge, as the woods' are.
    private static func meadowDrift(_ w: WorldModel, _ p: SIMD2<Float>, _ r: MeadowRecipe, _ mi: Int, cover: Float, size: Float) -> (kind: Int, palette: Int)? {
        let md = r.m
        guard !r.blooms.isEmpty else { return nil }
        let ci = Int32((p.x / size).rounded(.down)), cj = Int32((p.y / size).rounded(.down))
        let s = w.seed &+ 0xF10B &+ UInt32(mi) &* 977
        for dj: Int32 in -1...1 {
            for di: Int32 in -1...1 {
                let h = Noise.hash(ci + di, cj + dj, s)
                guard Float(h & 0xFF) / 256 < cover else { continue }
                let c = SIMD2((Float(ci + di) + 0.2 + 0.6 * Float((h >> 8) & 0xFF) / 256) * size,
                              (Float(cj + dj) + 0.2 + 0.6 * Float((h >> 16) & 0xFF) / 256) * size)
                let radius = size * (0.3 + 0.3 * Float(h >> 24) / 256)
                let d = simd_distance(c, p) / radius
                if d < 1, d < 0.66 || Noise.cell(Int32(p.x * 2), Int32(p.y * 2), s) > (d - 0.66) * 3 {
                    // Which kind and palette, from dice of the drift's own (the hash that chose the drift, read again, leans
                    // the way it did).
                    var dice = Dice(Noise.hash(ci + di, cj + dj, s &+ 1), 6)
                    let roll = dice.roll()
                    let k = r.shares.firstIndex { roll < $0 } ?? r.blooms.count - 1
                    return (k, min(Int(dice.roll() * Float(md.blooms[k].palettes.count)), md.blooms[k].palettes.count - 1))
                }
            }
        }
        return nil
    }

    // MARK: Spots

    /// Where the forests could stand a tree or a stump near `p` (within `radius`), on forest ground: the roadside's own
    /// set pieces keep off them, as they keep off the scatter's (`TileBuilder.scatterSpots`).
    static func spots(_ plan: Plan, _ w: WorldModel, near p: SIMD2<Float>, radius: Float) -> [SIMD2<Float>] {
        var out: [SIMD2<Float>] = []
        for (ri, r) in plan.recipes.enumerated() {
            let grids = r.spacings.enumerated().map { (cell: $0.element, kind: $0.offset) } + [(cell: r.f.ground.litter?.spacing ?? 0, kind: -1)]
            for (cell, kind) in grids where cell > 0 {
                let i0 = Int32(((p.x - radius) / cell).rounded(.down)), i1 = Int32(((p.x + radius) / cell).rounded(.down))
                let j0 = Int32(((p.y - radius) / cell).rounded(.down)), j1 = Int32(((p.y + radius) / cell).rounded(.down))
                for cj in j0...j1 {
                    for ci in i0...i1 {
                        let q: SIMD2<Float>
                        if kind >= 0 {
                            q = canopySpot(w, ci, cj, cell, canopySalt(ri, kind))
                            guard simd_distance(q, p) < radius, stand(w, q, r).a == kind else { continue }
                        } else {
                            let h = Noise.hash(ci, cj, w.seed &+ Salt.litter.rawValue &+ UInt32(ri))
                            q = SIMD2((Float(ci) + 0.1 + 0.8 * Float(h & 0xFFFF) / 65536) * cell, (Float(cj) + 0.1 + 0.8 * Float(h >> 16) / 65536) * cell)
                        }
                        guard simd_distance(q, p) < radius, recipe(plan, w, at: q) == ri else { continue }
                        // On forest ground as the tiles read it: at the corners of the ground's 6 m grid round it.
                        let g0 = (q / 6).rounded(.down) * 6
                        let corners: [SIMD2<Float>] = [g0, g0 + SIMD2(6, 0), g0 + SIMD2(0, 6), g0 + SIMD2(6, 6)]
                        guard corners.contains(where: { weight(plan, w, $0, w.ground($0.x, $0.y).weights) > 0.02 }) else { continue }
                        out.append(q)
                    }
                }
            }
        }
        return out
    }
}

extension GraphicsProfile {
    /// How far from the road the forests' canopy is drawn in full, and in its far versions (beyond, its distant ones).
    /// On the full levels the far versions reach as far as the nearest ring of ground does, and `outer` metres from a road on
    /// the next ring: a wood on a hillside facing the road is in plain view all the way up.
    var forestDetail: (near: Float, far: Float, outer: Float) {
        switch quality {
        case .ultra: (40, terrainRanges[0], 160)
        case .spectacular: (30, terrainRanges[0], 110)
        case .balanced: (20, 170, 70)
        case .smooth: (14, 130, 70)
        }
    }

    /// The forests' ground layer (grass, flowers and ferns by the road), against Detailed's.
    var forestCover: Float {
        switch quality {
        case .ultra: 1.15
        case .spectacular: 1
        case .balanced: 0.5
        case .smooth: Forests.smoothCover
        }
    }
}
