import Foundation
import simd
import BikarCore

/// A whole map's land, laid into a course's world from the map's data (map.json's `world`: its road network, coasts,
/// lakes, regions, villages and terrain, and heights.png): every road of the network, so the whole map is drawn whichever
/// route you ride; the coastlines and the sea round them; the lakes; the country, region by region; the villages; and
/// the ground's heights, which the ground everywhere but beside the roads takes (WorldModel.ground). AGENTS.md, "map.json"
/// and "The ground's heights", is its specification.
public struct TerrainWorld: Sendable {
    public struct Road: Sendable {
        var name: String
        public var kind: String
        var a: String
        var b: String
        /// World x/z and height, as the data gives them.
        public var pts: [SIMD3<Float>]
        /// What it's paved with (`surface`; tarmac when the data says nothing).
        var surface: RoadSurface
    }
    public struct Region: Sendable {
        public var name: String
        public var biome: Biome
        public var centre: SIMD2<Float>
        public var radius: Float
        var flavour: Flavour?
    }
    /// A village: where its square is, how far its houses reach, and the cobbled square its roads cross (if any).
    public struct Village: Sendable {
        public var name: String
        /// What kind of place it is, as the map's data names it ("harbour", "hill", "alpine"…).
        public var place: PlaceKind
        public var centre: SIMD2<Float>
        public var radius: Float
        var square: Float?
    }
    /// The feel of a part of the map, for its trees and houses (a region's `flavour`).
    public enum Flavour: String, Sendable { case mediterranean, alpine, temperate, other }
    /// An islet: land out at sea the height grid raises (`world.terrain.islets`).
    public struct Islet: Sendable {
        public var centre: SIMD2<Float>
        public var radius: Float
        var height: Float
        public var wooded: Bool
    }
    /// A sea stack off an islet, too small for the grid: the ground's tiles draw it as boulders.
    public struct Rock: Sendable {
        public var centre: SIMD2<Float>
        public var radius: Float
        public var height: Float
        public var seed: UInt64
    }
    /// A lake's water and banks.
    public struct Lake: Sendable {
        public var level: Float
        /// How far from the shore the ground falls into it, and how far under its level the bed lies.
        var bank: Float
        var depth: Float
        /// A band of colour round its edge (linear), if any.
        var shore: SIMD3<Float>?
    }

    /// What the world is built from: a map's world (map.json) and its heights.
    struct Source: Sendable {
        var world: MapFile.World
        var grid: HeightGrid?
        /// An added map's map.json as it was read (when it was last changed): a map being edited is read again.
        var stamp: Date? = nil
    }

    public private(set) var roads: [Road]
    /// The coastlines: each a ring of land; the sea is outside them all.
    let coasts: [GroundPolygon]
    /// The same, indexed for the ground's many questions.
    let coastIndex: CoastIndex
    public private(set) var villages: [Village]
    /// The tunnels (world x/z) and their bounds, for the ground and the dressing.
    private(set) var tunnels: [[SIMD2<Float>]]
    private var tunnelBounds: [(lo: SIMD2<Float>, hi: SIMD2<Float>)]
    /// The bridges: spans where the ground stays sea and the dressing builds a deck.
    public private(set) var bridges: [[SIMD2<Float>]]
    private(set) var bridgeNames: [String]
    private var bridgeBounds: [(lo: SIMD2<Float>, hi: SIMD2<Float>)]
    /// The lakes' shores (world metres) and each one's water.
    public private(set) var lakes: [GroundPolygon]
    public private(set) var lakeInfo: [Lake]
    public let regions: [Region]
    /// The regions' borders follow the ground (`world.regionsFollowGround`, on a map with a grid): `biome`.
    let followGround: Bool
    private(set) var islets: [Islet]
    public private(set) var rocks: [Rock]
    /// Where the snow starts, if the map says.
    let snowline: Float?
    /// The roughness the grid carries on top (`world.terrain.roughness`): its seed, and where its noise is laid out from.
    let roughness: (seed: UInt32, origin: SIMD2<Float>, scale: Float)?
    /// The ground's heights, and how a world point becomes the grid's coordinates (g = p × gScale + gOffset).
    let grid: HeightGrid?
    /// The grid's heights are drawn this many times taller (the route's `relief`).
    private let relief: Float
    /// The feel of the whole country, where every region has the same.
    private let sameFlavour: Flavour?
    private let gScale: Float
    private let gOffset: SIMD2<Float>
    /// World bounds of the map's land, with a margin of sea.
    let lo: SIMD2<Float>
    let hi: SIMD2<Float>
    /// Metres of world per metre of the map (1 at true scale), and where the map's own origin lies in the world (noise
    /// is laid out from it, so the sea floor is the same whichever route laid the map out).
    package let k: Float
    package let origin: SIMD2<Float>

    private static let cache = LockedBox<[String: Source]>([:])

    /// The map's land laid into a course's world (its roads, coast and lakes move with the route's scale and centre), for
    /// a map whose world has a road network or a height grid; nil for any other map.
    static func load(_ design: RouteDesign, map: RouteMap) -> TerrainWorld? {
        guard let source = source(design) else { return nil }
        return TerrainWorld(source, design: design, map: map)
    }

    /// A map's world, read once: a built-in map's from its pack; an added map's height grid and regions from its folder.
    private static func source(_ design: RouteDesign) -> Source? {
        if let key = design.dataFile {
            if let hit = cache.withLock({ $0[key] }) { return hit }
            guard let pack = BuiltInPacks.pack(of: design), pack.file.world.network != nil || pack.file.world.terrain?.grid != nil else { return nil }
            let world = pack.file.world
            let found = Source(world: world, grid: readGrid(world.terrain?.grid, pack.folder.appendingPathComponent(HeightGrid.fileName), key))
            cache.withLock { $0[key] = found }
            return found
        }
        // A map a rider added: its routes carry its grid's descriptor, and its folder the grid.
        guard let base = design.terrainBase, let folder = MapFolders.installed(design.id) else { return nil }
        let key = folder.path
        let mapFile = folder.appendingPathComponent(MapWad.mapEntry)
        let stamp = (try? FileManager.default.attributesOfItem(atPath: mapFile.path))?[.modificationDate] as? Date
        if let hit = cache.withLock({ $0[key] }), hit.stamp == stamp { return hit }
        guard let grid = readGrid(base, folder.appendingPathComponent(HeightGrid.fileName), design.id) else { return nil }
        var warnings: [MapIssue] = []
        var terrain: [String: JSONValue] = ["base": .object(["origin": .pt(base.origin), "cell": .num(base.cell), "low": .num(base.low), "high": .num(base.high)])]
        if let r = design.terrainRoughness {
            terrain["roughness"] = .object(["seed": .num(Double(r.seed)), "origin": .pt(r.origin), "scale": .num(r.scale)])
        }
        let json = JSONValue.object(["box": .object(["origin": .pt(design.dataLo), "size": .num(design.dataSize)]), "terrain": .object(terrain)])
        guard var world = try? MapFile.World(json, "terrain", &warnings) else { return nil }
        // Its country, region by region, from its map.json (its lakes, coasts and hills come with the design, and the
        // houses of a real place's villages are placed by its props.json).
        if let data = try? Data(contentsOf: mapFile), let file = try? MapFile(data: data, warnings: &warnings) {
            world.regions = file.world.regions
            world.regionsFollowGround = file.world.regionsFollowGround
        }
        let found = Source(world: world, grid: grid, stamp: stamp)
        cache.withLock { $0[key] = found }
        return found
    }

    private static func readGrid(_ base: MapFile.TerrainBase?, _ url: URL, _ name: String) -> HeightGrid? {
        guard let base else { return nil }
        do {
            return try HeightGrid(base, png: Data(contentsOf: url))
        } catch {
            print("[terrain] \(name): \(HeightGrid.fileName) doesn't read: \(error)")
            return nil
        }
    }

    init(_ source: Source, design: RouteDesign, map: RouteMap) {
        func w(_ m: SIMD2<Double>) -> SIMD2<Float> { map.world(design.unit(metres: m)) }
        let world = source.world
        k = Float(map.scale / design.dataSize)
        origin = w(.zero)
        let kk = k
        // The map's heights drawn as tall as its routes' (`map.relief`, from sea level): roads, lakes, islets, the
        // snowline and the grid. Rocks and roughness are the ground's detail and keep their size.
        let up = Float(map.relief)
        relief = up
        roads = (world.network?.roads ?? []).map { r in
            let surface = r.surface.flatMap(RoadSurface.init(name:)) ?? .tarmac
            return Road(name: r.name, kind: r.kind, a: r.from, b: r.to, pts: r.points.map { p in
                let q = w(SIMD2(p.x, p.y))
                return SIMD3(q.x, Float(p.z) * up, q.y)
            }, surface: surface)
        }
        coasts = (world.terrain?.coasts ?? []).map { GroundPolygon($0.map(w), name: "coast") }
        coastIndex = CoastIndex(coasts, cell: 200 * kk)
        villages = world.villages.map {
            Village(name: $0.name, place: PlaceKind(rawValue: $0.kind), centre: w($0.centre), radius: Float($0.radius) * kk, square: $0.square.map { Float($0) * kk })
        }
        let tunnelRoads = roads.filter { $0.kind == "tunnel" }
        tunnels = tunnelRoads.map { $0.pts.map { SIMD2($0.x, $0.z) } }
        func bounds(_ lines: [[SIMD2<Float>]]) -> [(lo: SIMD2<Float>, hi: SIMD2<Float>)] {
            lines.map { line in
                var lo = line.first ?? .zero, hi = lo
                for p in line { lo = simd_min(lo, p); hi = simd_max(hi, p) }
                return (lo - SIMD2(repeating: 20), hi + SIMD2(repeating: 20))
            }
        }
        tunnelBounds = bounds(tunnels)
        let bridgeRoads = roads.filter { $0.kind == "bridge" }
        bridges = bridgeRoads.map { $0.pts.map { SIMD2($0.x, $0.z) } }
        bridgeNames = bridgeRoads.map(\.name)
        bridgeBounds = bounds(bridges)
        let lakeData = world.terrain?.lakes ?? []
        // Their shores worn natural (LakeOutline), but where the ground is built of blocks, whose banks are steps.
        let from = origin, built = design.theme?.ground.blocks != nil
        let byLakes = lakeData.isEmpty || built ? [] : roads.map { $0.pts.map { SIMD2($0.x, $0.z) } }
        lakes = lakeData.map { l in
            let shore = l.points.map(w)
            return GroundPolygon(built ? shore : LakeOutline.natural(shore, roads: byLakes) { ($0 - from) / kk }, name: l.name ?? "")
        }
        lakeInfo = lakeData.map {
            Lake(level: Float($0.level) * up, bank: Float($0.bank ?? 8), depth: Float($0.depth ?? 1.2), shore: $0.shore.flatMap(MapColour.parse).map { Atmosphere.lin($0) })
        }
        regions = world.regions.map {
            Region(name: $0.name, biome: Biome(fileName: $0.biome) ?? .village, centre: w($0.centre), radius: Float($0.radius) * kk,
                   flavour: $0.flavour.flatMap(Flavour.init(rawValue:)))
        }
        let feel = regions.first.map { $0.flavour ?? .mediterranean }
        sameFlavour = regions.allSatisfy { ($0.flavour ?? .mediterranean) == feel } ? feel : nil
        followGround = world.regionsFollowGround && source.grid != nil && !regions.isEmpty
        islets = (world.terrain?.islets ?? []).map { Islet(centre: w($0.at), radius: Float($0.radius) * kk, height: Float($0.height) * up, wooded: $0.wooded) }
        rocks = (world.terrain?.rocks ?? []).map { Rock(centre: w($0.at), radius: Float($0.radius), height: Float($0.height), seed: UInt64($0.seed)) }
        snowline = world.terrain?.snowline.map { Float($0) * up }
        roughness = world.terrain?.roughness.map { (UInt32(truncatingIfNeeded: $0.seed), SIMD2(Float($0.origin.x), Float($0.origin.y)), Float($0.scale)) }
        grid = source.grid
        if let g = source.grid {
            // world → map metres: m = (p − origin) / k; → grid: (m − g.origin) / cell.
            gScale = 1 / (kk * Float(g.cell))
            gOffset = -(origin / kk + SIMD2(Float(g.origin.x), Float(g.origin.y))) / Float(g.cell)
        } else {
            gScale = 1
            gOffset = .zero
        }
        // The whole map's box: its coasts, or its roads, with a margin of sea; a map with neither is the route's own.
        var l = SIMD2<Float>(repeating: .greatestFiniteMagnitude), h = -l
        for c in coasts { l = simd_min(l, c.lo); h = simd_max(h, c.hi) }
        if coasts.isEmpty {
            for r in roads { for p in r.pts { l = simd_min(l, SIMD2(p.x, p.z)); h = simd_max(h, SIMD2(p.x, p.z)) } }
        }
        if l.x > h.x {
            lo = map.boundsLo
            hi = map.boundsHi
        } else {
            lo = l - SIMD2(repeating: 400)
            hi = h + SIMD2(repeating: 400)
        }
    }

    /// This land with only what stands on ground that's kept (`keep`, 0–1 at a point): its roads, lakes, villages, islets and
    /// rocks. A tunnel stays with either of its ends.
    func keeping(_ keep: (SIMD2<Float>) -> Float) -> TerrainWorld {
        var out = self
        func stays(_ r: Road) -> Bool {
            func on(_ p: SIMD3<Float>) -> Bool { keep(SIMD2(p.x, p.z)) > 0.8 }
            guard let first = r.pts.first, let last = r.pts.last else { return false }
            return r.kind == "tunnel" ? on(first) || on(last) : r.pts.allSatisfy(on)
        }
        let tunnelStays = roads.filter { $0.kind == "tunnel" }.map(stays), bridgeStays = roads.filter { $0.kind == "bridge" }.map(stays)
        func kept<T>(_ list: [T], _ stays: [Bool]) -> [T] { zip(list, stays).filter { $0.1 }.map { $0.0 } }
        out.roads = roads.filter(stays)
        out.tunnels = kept(tunnels, tunnelStays)
        out.tunnelBounds = kept(tunnelBounds, tunnelStays)
        out.bridges = kept(bridges, bridgeStays)
        out.bridgeNames = kept(bridgeNames, bridgeStays)
        out.bridgeBounds = kept(bridgeBounds, bridgeStays)
        let lakeStays = lakes.map { keep($0.centre) > 0.8 }
        out.lakes = kept(lakes, lakeStays)
        out.lakeInfo = kept(lakeInfo, lakeStays)
        out.villages = villages.filter { keep($0.centre) > 0.5 }
        out.islets = islets.filter { keep($0.centre) > 0.5 }
        out.rocks = rocks.filter { keep($0.centre) > 0.5 }
        return out
    }

    // MARK: The ground

    /// Where a world point is in the roughness's own frame (the map's metres from its origin), or nil without roughness.
    @inline(__always) func roughnessFrame(_ p: SIMD2<Float>) -> SIMD2<Float>? {
        guard let r = roughness else { return nil }
        return ((p - origin) / k - r.origin) * r.scale
    }

    /// The grid's height at a world point, or nil without a grid.
    @inline(__always) func gridHeight(_ p: SIMD2<Float>) -> Float? {
        guard let grid else { return nil }
        let g = p * gScale + gOffset
        return grid.height(gx: g.x, gy: g.y) * relief
    }

    /// 1 well inside the land, 0 at the water's edge, -1 out at sea (1 everywhere on a map without coasts).
    public func coastFactor(_ p: SIMD2<Float>) -> Float {
        guard !coasts.isEmpty else { return 1 }
        if let ring = coastIndex.containing(p) {
            let d = coastIndex.nearest(p, within: 450 * k, ring: ring) ?? 450 * k
            return sstep(0, 450 * k, d)
        }
        let d = coastIndex.nearest(p, within: 500 * k) ?? 500 * k
        return -sstep(0, 500 * k, d)
    }

    /// Metres to the water's edge (positive on land, negative at sea), up to `limit` (`limit` on a map without coasts).
    public func shoreDistance(_ p: SIMD2<Float>, limit: Float = 400) -> Float {
        guard !coasts.isEmpty else { return limit }
        if let ring = coastIndex.containing(p) { return coastIndex.nearest(p, within: limit, ring: ring) ?? limit }
        return -(coastIndex.nearest(p, within: limit) ?? limit)
    }

    /// The village a point is in, and how far out it is: 0 at the square, 1 at the edge.
    func village(at p: SIMD2<Float>) -> (village: Village, t: Float)? {
        var best: (Village, Float)?
        for v in villages {
            let t = simd_distance(p, v.centre) / v.radius
            if t < 1, best == nil || t < best!.1 { best = (v, t) }
        }
        return best
    }

    /// The feel of the country here, by the nearest region's own (its `flavour`; `mediterranean` for one that gives none),
    /// or temperate on a map without regions.
    func flavour(_ p: SIMD2<Float>) -> Flavour {
        if regions.isEmpty { return .temperate }
        if let sameFlavour { return sameFlavour }
        var best: Region?, bestW: Float = 0
        for r in regions {
            let d = simd_distance(p, r.centre) / r.radius
            if best == nil || d < bestW { best = r; bestW = d }
        }
        return best?.flavour ?? .mediterranean
    }

    /// The islet a point stands on, if any (for what grows there).
    public func islet(at p: SIMD2<Float>) -> Islet? {
        for i in islets where simd_distance_squared(p, i.centre) < i.radius * i.radius * 1.7 { return i }
        return nil
    }

    // MARK: The sea floor

    /// How far across the shelf round the coasts a point `offshore` metres out is: 0 at the shore, 1 at the shelf's edge.
    /// The shelf is wide in some places and narrow in others.
    @inline(__always) private func shelf(_ q: SIMD2<Float>, offshore s: Float) -> Float {
        let wide = Noise.fbm(q.x / 1700, q.y / 1700, 0x5EA1, octaves: 2)
        return s / (k * (170 + 430 * sstep(-0.4, 0.45, wide)))
    }

    /// Coral heads along the shelf's outer edge, 0…1 (drawn in the sea's colour; the sea bed's shape is the grid's).
    public func reef(_ p: SIMD2<Float>, offshore s: Float) -> Float {
        guard grid != nil, !coasts.isEmpty, s > 0 else { return 0 }
        let q = (p - origin) / k
        let u = shelf(q, offshore: s)
        guard u > 0.5, u < 1.5 else { return 0 }
        let n = Noise.fbm(q.x / 170, q.y / 170, 0x5EA3, octaves: 3)
        return sstep(0.12, 0.36, n) * sstep(0.5, 0.75, u) * (1 - sstep(1.1, 1.5, u))
    }

    // MARK: Spans

    /// Whether a point is in (or within `within` of) a tunnel: a road that runs over the sea in a tube.
    func inTunnel(_ p: SIMD2<Float>, within: Float = 9) -> Bool { near(p, tunnels, tunnelBounds, within: within) }

    /// Whether a point is on (or within `within` of) a bridge.
    func onBridge(_ p: SIMD2<Float>, within: Float = 9) -> Bool { near(p, bridges, bridgeBounds, within: within) }

    /// A span the ground must not rise to meet: a tunnel or a bridge.
    public func inSpan(_ p: SIMD2<Float>, within: Float = 9) -> Bool { inTunnel(p, within: within) || onBridge(p, within: within) }

    /// The bridge a point is on, its direction there, how far from its nearer end (metres) and its name, or nil.
    func bridgeFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float, name: String)? {
        guard let f = frame(p, bridges, bridgeBounds) else { return nil }
        return (f.dir, f.toEnd, bridgeNames[f.index])
    }

    /// The same, but only beside the bridge's line, never past either end of it, and how far off that line the point is
    /// (metres): what tells a road that runs on the bridge from one that only passes its end.
    func spanFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float, off: Float)? {
        guard let f = frame(p, bridges, bridgeBounds, strict: true) else { return nil }
        return (f.dir, f.toEnd, f.off)
    }

    /// The tunnel a point is in, its direction there and how far from its nearer end (metres), or nil.
    func tunnelFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float)? {
        guard let f = frame(p, tunnels, tunnelBounds) else { return nil }
        return (f.dir, f.toEnd)
    }

    /// The same, but only beside the tunnel's line, never past either end of it (`tunnelFrame` counts the 9 m round each
    /// end too): where its tube is built.
    func tubeFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float)? {
        guard let f = frame(p, tunnels, tunnelBounds, strict: true) else { return nil }
        return (f.dir, f.toEnd)
    }

    private func near(_ p: SIMD2<Float>, _ lines: [[SIMD2<Float>]], _ bounds: [(lo: SIMD2<Float>, hi: SIMD2<Float>)], within: Float) -> Bool {
        for (i, b) in bounds.enumerated() {
            guard p.x >= b.lo.x - within, p.x <= b.hi.x + within, p.y >= b.lo.y - within, p.y <= b.hi.y + within else { continue }
            let line = lines[i]
            let w2 = within * within
            for j in 0..<(line.count - 1) {
                let a = line[j], ab = line[j + 1] - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                if simd_distance_squared(p, a + ab * t) < w2 { return true }
            }
        }
        return false
    }

    private func frame(_ p: SIMD2<Float>, _ lines: [[SIMD2<Float>]], _ bounds: [(lo: SIMD2<Float>, hi: SIMD2<Float>)],
                       strict: Bool = false) -> (index: Int, dir: SIMD2<Float>, toEnd: Float, off: Float)? {
        for (i, b) in bounds.enumerated() {
            guard p.x >= b.lo.x, p.x <= b.hi.x, p.y >= b.lo.y, p.y <= b.hi.y else { continue }
            let line = lines[i]
            var cum: Float = 0, best: Float = 81, at: Float = 0, dir = SIMD2<Float>(1, 0), total: Float = 0, past = false
            for j in 0..<(line.count - 1) {
                let a = line[j], ab = line[j + 1] - a
                let l = simd_length(ab)
                let raw = simd_dot(p - a, ab) / max(l * l, 1e-6)
                let t = min(max(raw, 0), 1)
                let d2 = simd_distance_squared(p, a + ab * t)
                if d2 < best {
                    best = d2; at = cum + t * l; dir = ab / max(l, 1e-6)
                    past = (j == 0 && raw < 0) || (j == line.count - 2 && raw > 1)
                }
                cum += l
            }
            total = cum
            if best < 81 && !(strict && past) { return (i, dir, min(at, total - at), best.squareRoot()) }
        }
        return nil
    }

    // MARK: The country

    /// Which country a point is in: the regions blend by distance, so the borders are soft, and the borders wander (a
    /// warp of a few hundred metres) rather than running in smooth curves between the regions' centres, so from above
    /// the country looks grown, not drawn.
    ///
    /// On a map whose regions follow the ground (`followGround`), the borders also wander at a finer scale, and each
    /// region's pull is weighed by how well the ground suits its country (`suits`): farmland takes the flats, woods the
    /// slopes, the high country the heights and the shore's country the low ground by the sea. A region still only
    /// reaches as far as its radius says: the ground moves its borders, it doesn't plant a country anywhere new.
    func biome(_ p: SIMD2<Float>) -> BiomeMix {
        var mix = BiomeMix(repeating: 0)
        var total: Float = 0
        let s = 1 / (1700 * k)
        var q = p + SIMD2(Noise.fbm(p.x * s, p.y * s, 9101), Noise.fbm(p.x * s + 40, p.y * s - 17, 9102)) * (420 * k)
        let ground = followGround ? groundAt(p) : nil
        if ground != nil {
            let f = 1 / (380 * k)
            q += SIMD2(Noise.fbm(p.x * f + 7, p.y * f, 9103), Noise.fbm(p.x * f, p.y * f - 5, 9104)) * (130 * k)
        }
        // Following the ground shares the natural countries' weight out among them (fields on the flats, woods on the
        // slopes, rock up high), never more or less of it than they have: so Mars, the Neon grid, the town and the
        // desert stand where their regions put them, and never reach into country the ground turns down.
        var natural: Float = 0, suited: Float = 0
        var weights: [(Biome, Float)] = []
        weights.reserveCapacity(regions.count)
        for r in regions {
            let d = simd_distance(q, r.centre) / r.radius
            let wgt = exp(-d * d * 2.2)
            if let ground, Self.isNatural(r.biome) {
                let sw = wgt * Self.suits(r.biome, ground)
                natural += wgt; suited += sw
                weights.append((r.biome, sw))
            } else {
                weights.append((r.biome, wgt))
            }
        }
        let scale: Float = suited > 1e-9 ? natural / suited : 1
        for (b, wgt) in weights {
            let v = Self.isNatural(b) ? wgt * scale : wgt
            mix[b.rawValue] += v
            total += v
        }
        if total > 1e-6 { return mix / total }
        var one = BiomeMix(repeating: 0)
        one[Biome.village.rawValue] = 1
        return one
    }

    /// The ground under a world point, for the country to follow: its height (true metres above the sea), its slope
    /// (rise over run, across 48 m) and how far it is from the shore (metres, up to 900).
    private func groundAt(_ p: SIMD2<Float>) -> (h: Float, slope: Float, shore: Float)? {
        guard let h = gridHeight(p) else { return nil }
        let d = 24 * k
        guard let e = gridHeight(p + SIMD2(d, 0)), let w = gridHeight(p - SIMD2(d, 0)),
              let n = gridHeight(p - SIMD2(0, d)), let so = gridHeight(p + SIMD2(0, d)) else { return nil }
        let slope = simd_length(SIMD2(e - w, so - n)) / (relief * 48)
        return (h / relief, slope, shoreDistance(p, limit: 900))
    }

    /// The countries the ground decides between (the others are built, or another world: their regions alone place them).
    static func isNatural(_ b: Biome) -> Bool {
        switch b {
        case .village, .forest, .alpine, .snow, .coast: true
        default: false
        }
    }

    /// How well the ground suits a country, as a weight on its region's pull (1: as well as anywhere).
    static func suits(_ b: Biome, _ g: (h: Float, slope: Float, shore: Float)) -> Float {
        switch b {
        case .village:
            // Fields and vineyards on the flats and gentle slopes, giving way to woods on steep ground and to pasture
            // and rock up high.
            return (0.35 + 1.25 * (1 - sstep(0.07, 0.26, g.slope))) * (1 - 0.7 * sstep(450, 750, g.h))
        case .forest:
            // Woods on the slopes and up the valleys' sides, thinning on the open flats and above the treeline.
            return (0.65 + 1.15 * sstep(0.08, 0.3, g.slope)) * (1 - 0.8 * sstep(900, 1150, g.h))
        case .alpine:
            return 0.45 + 2.1 * sstep(220, 650, g.h)
        case .snow:
            return 0.3 + 2.7 * sstep(550, 950, g.h)
        case .coast:
            // The shore's country hugs the low ground by the sea.
            let near = 1 - sstep(150, 650, g.shore)
            return (0.55 + 1.6 * near) * (1 - 0.6 * sstep(60, 180, g.h))
        case .desert, .city, .grid, .mars:
            return 1
        }
    }

    // MARK: Roads

    /// The network's roads that the route doesn't ride (its own roads and its forks' alternatives are laid out by the
    /// route), as roads to draw and carve, every 5 m. Where one of them meets the route, a fork's other road or one laid
    /// before it, it takes that one's height (`RoadsLevelled`), so the junction is flat whatever the lap's profile rounding did.
    func extras(for design: RouteDesign, meeting ridden: [RoutePolyline] = []) -> [RoutePolyline] {
        let used = Self.used(design)
        let nodes = Set(used.flatMap { $0.split(separator: "|").map(String.init) })
        var laid = RoadsLevelled()
        for r in ridden { laid.add(r) }
        var out: [RoutePolyline] = []
        for r in roads where r.pts.count >= 2 {
            if used.contains(r.a < r.b ? "\(r.a)|\(r.b)" : "\(r.b)|\(r.a)") { continue }
            var xz: [SIMD2<Float>] = [], h: [Float] = []
            let pts = laid.brought(r.pts, first: nodes.contains(r.a), last: nodes.contains(r.b))
            var cum: [Float] = [0]
            for i in 1..<pts.count { cum.append(cum[i - 1] + simd_distance(SIMD2(pts[i].x, pts[i].z), SIMD2(pts[i - 1].x, pts[i - 1].z))) }
            let total = cum.last ?? 0
            guard total > 10 else { continue }
            let n = Int(total / Float(RoutePolyline.step)) + 1
            var j = 0
            for i in 0...n {
                let s = min(Float(i) * Float(RoutePolyline.step), total)
                while j < cum.count - 2 && cum[j + 1] < s { j += 1 }
                let f = (s - cum[j]) / max(cum[j + 1] - cum[j], 1e-4)
                let a = pts[j], b = pts[j + 1]
                xz.append(SIMD2(a.x + (b.x - a.x) * f, a.z + (b.z - a.z) * f))
                h.append(a.y + (b.y - a.y) * f)
            }
            // The last point is a whole 5 m on from the one before, past the road's end, as every road's is: put at the
            // end itself, the road would be drawn up to a metre and a bit short of it, and its junction have a slit of
            // ground across it.
            let e0 = pts[pts.count - 2], e1 = pts[pts.count - 1], piece = max(simd_distance(SIMD2(e0.x, e0.z), SIMD2(e1.x, e1.z)), 1e-3)
            let past = (Float(n) * Float(RoutePolyline.step) - total) / piece
            xz[n] = SIMD2(e1.x + (e1.x - e0.x) * past, e1.z + (e1.z - e0.z) * past)
            h[n] = e1.y + (e1.y - e0.y) * past
            RoadsLevelled.flatEnds(&h, last: n)
            // (Again, as the first ease brings a road that stood well over the other within reach of it.)
            for _ in 0..<3 { laid.level(&h, xz) }
            out.append(RoutePolyline(xz: xz, h: h, length: Double(total)))
            laid.add(out[out.count - 1])
        }
        return out
    }

    /// The road names of the network, by extra index (for signs).
    func extraNames(for design: RouteDesign) -> [String] {
        let used = Self.used(design)
        return roads.filter { r in !used.contains(r.a < r.b ? "\(r.a)|\(r.b)" : "\(r.b)|\(r.a)") && r.pts.count >= 2 }.map(\.name)
    }

    /// The junction pairs a route and its forks ride.
    private static func used(_ design: RouteDesign) -> Set<String> {
        var used = Set<String>()
        func mark(_ nodes: [String]) { for (a, b) in zip(nodes, nodes.dropFirst()) { used.insert(a < b ? "\(a)|\(b)" : "\(b)|\(a)") } }
        mark(design.nodes)
        for s in design.splits { mark(s.altNodes) }
        return used
    }
}

/// What kind of place a village is, as the map's data names it: "harbour", "hill", "market", "alpine", "lakeside",
/// "fishing", "desert", or a kind of a map's own.
public struct PlaceKind: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

/// The terrain's questions, asked of any world: on a map without a whole-map terrain (`land`), there are no coasts,
/// spans, villages or islets, so each answers nil, false or "far inland".
extension WorldModel {
    // MARK: Spans

    /// The tunnel a point is in, its direction there and how far from its nearer end (metres), or nil.
    public func tunnelFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float)? { land?.tunnelFrame(p) }

    /// Where a tunnel's tube is: beside its line, not past its ends (`TerrainWorld.tubeFrame`).
    public func tubeFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float)? { land?.tubeFrame(p) }

    /// The bridge a point is on, its direction there, how far from its nearer end (metres) and its name, or nil.
    public func bridgeFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float, name: String)? { land?.bridgeFrame(p) }

    /// The bridge a point is beside, never past its ends, and how far off its line (`TerrainWorld.spanFrame`).
    public func spanFrame(_ p: SIMD2<Float>) -> (dir: SIMD2<Float>, toEnd: Float, off: Float)? { land?.spanFrame(p) }

    /// Whether a point is in (or within `within` of) a tunnel: a road that runs over the sea in a tube.
    public func inTunnel(_ p: SIMD2<Float>, within: Float = 9) -> Bool { land?.inTunnel(p, within: within) ?? false }

    /// Whether a point is on (or within `within` of) a bridge of the map's network.
    public func onBridge(_ p: SIMD2<Float>, within: Float = 9) -> Bool { land?.onBridge(p, within: within) ?? false }

    /// A span the ground must not rise to meet: a tunnel or a bridge.
    public func inSpan(_ p: SIMD2<Float>, within: Float = 9) -> Bool { land?.inSpan(p, within: within) ?? false }

    // MARK: Coasts

    /// Metres to the water's edge (positive on land, negative at sea), up to `limit`; `limit` on a map without coasts.
    public func shoreDistance(_ p: SIMD2<Float>, limit: Float = 400) -> Float { land?.shoreDistance(p, limit: limit) ?? limit }

    /// 1 well inside the land, 0 at the water's edge, -1 out at sea; 1 on a map without coasts.
    func coastFactor(_ p: SIMD2<Float>) -> Float { land?.coastFactor(p) ?? 1 }

    /// The coastlines (each a ring of land; the sea is outside them all), in world metres.
    public var coastlines: [GroundPolygon] { land?.coasts ?? [] }

    /// Whether the map's world is a network of roads (every road drawn, whichever route you ride), not just the route's.
    public var hasNetwork: Bool { land.map { !$0.roads.isEmpty } ?? false }

    /// The whole map's box in the world (its land and a margin of sea), or nil when the world is just the route's.
    public var terrainBounds: (lo: SIMD2<Float>, hi: SIMD2<Float>)? { land.map { ($0.lo, $0.hi) } }

    // MARK: Places

    /// The map's villages.
    public var villages: [TerrainWorld.Village] { land?.villages ?? [] }

    /// The village a point is in, and how far out it is: 0 at its square, 1 at its edge.
    public func village(at p: SIMD2<Float>) -> (village: TerrainWorld.Village, t: Float)? { land?.village(at: p) }

    /// Whether a point is in a village.
    public func inVillage(_ p: SIMD2<Float>) -> Bool { land?.village(at: p) != nil }

    /// Whether a point is within `margin` metres of a village's reach (whose houses stand to its edge, and their gardens
    /// and walls a little beyond).
    public func nearVillage(_ p: SIMD2<Float>, margin: Float) -> Bool {
        land?.villages.contains { simd_distance(p, $0.centre) < $0.radius + margin } ?? false
    }

    /// The map's regions (its country: a biome round each centre).
    public var regions: [TerrainWorld.Region] { land?.regions ?? [] }

    /// The feel of the country at a point, for what grows and how it's built; nil on a map without regions.
    public func flavour(_ p: SIMD2<Float>) -> TerrainWorld.Flavour? { land?.flavour(p) }

    /// Every road of the map's network (world x/z and height), ridden or not.
    public var networkRoads: [TerrainWorld.Road] { land?.roads ?? [] }

    // MARK: The sea floor

    /// Whether the map brings its own ground, as a height grid.
    public var hasHeightGrid: Bool { land?.grid != nil }

    /// Whether the map shapes its own sea bed (a shelf, sandbars, reefs and islets), which the water is drawn over.
    public var hasSeaFloor: Bool { land.map { $0.grid != nil && !$0.coasts.isEmpty } ?? false }

    /// The islets off the coasts: land out at sea the coastlines don't hold.
    public var islets: [TerrainWorld.Islet] { land?.islets ?? [] }

    /// The islet a point stands on, if any (for what grows there).
    public func islet(at p: SIMD2<Float>) -> TerrainWorld.Islet? { land?.islet(at: p) }

    /// How much reef lies on the sea bed at `p`, `offshore` metres out (0…1).
    public func reef(_ p: SIMD2<Float>, offshore: Float) -> Float { land?.reef(p, offshore: offshore) ?? 0 }

    /// The sea seen from above at a depth (metres) and with so much reef (0…1), linear: pale sand through a metre of
    /// water, turquoise over the shelf, deep blue offshore.
    public static func seaColor(depth: Float, reef: Float = 0) -> SIMD3<Float> {
        let sand = SIMD3<Float>(0.50, 0.68, 0.58), turquoise = SIMD3<Float>(0.07, 0.50, 0.56), deep = SIMD3<Float>(0.012, 0.085, 0.25)
        var col = sand + (turquoise - sand) * sstep(0.6, 6.5, depth)
        col = col + (deep - col) * sstep(5, 34, depth)
        return col + (SIMD3<Float>(0.06, 0.20, 0.19) - col) * (reef * 0.75 * (1 - sstep(5, 20, depth)))
    }
}

/// The coastlines in a grid of cells, so "how far is the shore" and "is this land" are quick however long the
/// natural rings are. Each cell lists the segments that touch it; cells that no segment comes near remember which
/// ring holds them, so only cells on the shore itself need the exact point-in-polygon test.
struct CoastIndex: Sendable {
    let rings: [GroundPolygon]
    private let cell: Float
    private let origin: SIMD2<Float>
    private let w: Int
    private let h: Int
    /// The segments that touch each cell, cell by cell, and where each cell's start.
    private let segs: [Segment]
    private let cellStart: [Int32]
    /// Per cell: the ring holding the cell, -1 for sea, -2 where the shore runs through (ask exactly).
    private let holder: [Int16]

    private struct Segment {
        /// Its start, what's from there to its end, the square of its length (never nothing) and its ring.
        var a: SIMD2<Float>, ab: SIMD2<Float>
        var square: Float
        var ring: Int32
    }

    init(_ rings: [GroundPolygon], cell: Float = 200) {
        self.rings = rings
        self.cell = max(cell, 1)
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for r in rings { lo = simd_min(lo, r.lo); hi = simd_max(hi, r.hi) }
        if rings.isEmpty { lo = .zero; hi = .zero }
        let pad = self.cell * 3
        origin = lo - SIMD2(repeating: pad)
        w = max(1, Int((hi.x - lo.x + 2 * pad) / self.cell) + 1)
        h = max(1, Int((hi.y - lo.y + 2 * pad) / self.cell) + 1)
        var s = [[Int32]](repeating: [], count: w * h)
        for (ri, ring) in rings.enumerated() {
            let n = ring.pts.count
            for i in 0..<n {
                let a = ring.pts[i], b = ring.pts[(i + 1) % n]
                let l = simd_min(a, b) - origin, u = simd_max(a, b) - origin
                let i0 = max(Int(l.x / self.cell), 0), i1 = min(Int(u.x / self.cell), w - 1)
                let j0 = max(Int(l.y / self.cell), 0), j1 = min(Int(u.y / self.cell), h - 1)
                if i1 < i0 || j1 < j0 { continue }
                let key = Int32(ri << 20 | i)
                for j in j0...j1 { for ii in i0...i1 { s[j * w + ii].append(key) } }
            }
        }
        segs = s.flatMap { keys in
            keys.map { key in
                let pts = rings[Int(key >> 20)].pts, k = Int(key & 0xFFFFF), ab = pts[(k + 1) % pts.count] - pts[k]
                return Segment(a: pts[k], ab: ab, square: max(simd_dot(ab, ab), 1e-6), ring: key >> 20)
            }
        }
        cellStart = s.reduce(into: [0]) { $0.append($0.last! + Int32($1.count)) }
        // Cells the shore passes near ask exactly; the rest are settled once.
        var hold = [Int16](repeating: -1, count: w * h)
        let near = self.cell * 0.75
        for j in 0..<h {
            for i in 0..<w {
                let c = origin + SIMD2(Float(i) + 0.5, Float(j) + 0.5) * self.cell
                var shore = false
                for jj in max(j - 1, 0)...min(j + 1, h - 1) where !shore {
                    for ii in max(i - 1, 0)...min(i + 1, w - 1) where !shore {
                        for key in s[jj * w + ii] {
                            let ring = rings[Int(key >> 20)], k = Int(key & 0xFFFFF)
                            let a = ring.pts[k], b = ring.pts[(k + 1) % ring.pts.count]
                            let ab = b - a
                            let t = min(max(simd_dot(c - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                            if simd_distance(c, a + ab * t) < near { shore = true; break }
                        }
                    }
                }
                if shore { hold[j * w + i] = -2; continue }
                for (ri, ring) in rings.enumerated() where ring.contains(c) { hold[j * w + i] = Int16(ri); break }
            }
        }
        holder = hold
    }

    private func cellOf(_ p: SIMD2<Float>) -> (Int, Int)? {
        let q = (p - origin) / cell
        guard q.x >= 0, q.y >= 0, q.x < Float(w), q.y < Float(h) else { return nil }
        return (Int(q.x), Int(q.y))
    }

    /// The ring that holds `p`, or nil at sea.
    func containing(_ p: SIMD2<Float>) -> Int? {
        guard let (i, j) = cellOf(p) else { return nil }
        let hd = holder[j * w + i]
        if hd >= 0 { return Int(hd) }
        if hd == -1 { return nil }
        for (ri, ring) in rings.enumerated() where ring.inBounds(p) && ring.contains(p) { return ri }
        return nil
    }

    /// Distance to the nearest shore within `within` (of one ring if given), or nil when none is that close.
    func nearest(_ p: SIMD2<Float>, within: Float, ring only: Int? = nil) -> Float? {
        let q = (p - origin) / cell
        let r = Int(ceil(within / cell))
        let ci = Int(q.x.rounded(.down)), cj = Int(q.y.rounded(.down))
        guard ci + r >= 0, cj + r >= 0, ci - r < w, cj - r < h else { return nil }
        var best = within * within
        var hit = false
        let ring = only.map(Int32.init) ?? -1
        segs.withUnsafeBufferPointer { segs in
            func look(_ i: Int, _ j: Int) {
                let c = j * w + i
                for n in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                    let s = segs[n]
                    if ring >= 0, s.ring != ring { continue }
                    let t = min(max(simd_dot(p - s.a, s.ab) / s.square, 0), 1)
                    let d2 = simd_distance_squared(p, s.a + s.ab * t)
                    if d2 < best { best = d2; hit = true }
                }
            }
            // Its own cell first: what's found there rules out most of the others. (A segment is in every cell it touches, so
            // its nearest point's own cell has it.)
            if ci >= 0, cj >= 0, ci < w, cj < h { look(ci, cj) }
            for j in max(cj - r, 0)...min(cj + r, h - 1) {
                for i in max(ci - r, 0)...min(ci + r, w - 1) {
                    let lo = origin + SIMD2(Float(i), Float(j)) * cell - 0.5
                    let off = simd_max(simd_max(lo - p, p - (lo + cell + 1)), .zero)
                    if simd_dot(off, off) < best { look(i, j) }
                }
            }
        }
        return hit ? sqrt(best) : nil
    }
}
