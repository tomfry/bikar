import Foundation
#if canImport(simd)
import simd
#endif

/// Converting between the app's designs (`RouteDesign`) and map files, both ways: a file's routes as the app rides
/// them (`MapFile.rideDesigns`, the one way in for every map: the app's own packs, bikar.app's and riders'), and designs
/// as a file (`bikar map export`). A design round-trips exactly: design → file → design gives the same set lap and
/// physics hash (MapFileTests, BuiltInPacksTests).

// MARK: - The names files use for the app's enums

extension Biome {
    /// `coast`, `village`, `forest`, `desert`, `alpine`, `snow`, `city`, `grid`, `mars`.
    public var fileName: String { String(describing: self) }
    public init?(fileName: String) {
        guard let b = Biome.allCases.first(where: { $0.fileName == fileName }) else { return nil }
        self = b
    }
}

extension MapFile.Leg {
    public init(_ leg: Leg) {
        self.init(length: leg.metres, grade: leg.grade, name: leg.name, kind: leg.kind == .sprint ? "sprint" : "road")
    }

    /// The app's leg, or nil for a kind this version doesn't know (validation refuses those).
    public var leg: Leg? {
        switch kind {
        case "road": Leg(metres: length, grade: grade, name: name)
        case "sprint": Leg(metres: length, grade: grade, name: name, kind: .sprint)
        default: nil
        }
    }
}

/// Why a design can't be written as a file without losing something.
public struct MapExportError: Error, CustomStringConvertible, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// A map file ready to package, with its data lumps and anything worth knowing about the conversion.
public struct MapExport: Sendable {
    public var file: MapFile
    public var lumps: [String: Data] = [:]
    /// Things converted with a change (e.g. a generated fork written out as designed legs).
    public var notes: [String] = []
    /// Unit coordinates that couldn't be written as metres that read back to the same bits. They read back within an
    /// ulp (London: none; Velora: about 300 of 2,900, near the box's west and north edges, where a metre value has
    /// fewer bits to spare than the unit value it stands for). The laps ride the same either way.
    public var inexact = 0

    public func package() throws -> MapPackage { try MapPackage(file: file, lumps: lumps) }
}

extension MapFile.Author {
    public static let bikar = MapFile.Author(name: "Bikar")
}

// MARK: - Design → file

extension MapFile.Route {
    /// A design's route in a world's metres. `inexact` counts coordinates that couldn't be hit to the bit.
    public init(design d: RouteDesign, box: MapFile.Box, inexact: inout Int, notes: inout [String]) throws {
        guard d.isLoop else { throw MapExportError("\(d.id): format 1 routes are loops, and this one isn't") }
        var missed = 0
        func m(_ u: SIMD2<Double>) -> SIMD2<Double> {
            let (p, ok) = box.metres(exactly: u)
            if !ok { missed += 1 }
            return p
        }
        var forks: [MapFile.Fork] = []
        for (i, s) in d.splits.enumerated() {
            var legs = s.altLegs.map(MapFile.Leg.init)
            if legs.isEmpty {
                // A generated other road: files never depend on generators, so write out what it generates.
                let lap = MapLap.of(d)
                guard let f = lap.forks.first(where: { abs($0.u0 - s.u0) < 1e-12 && abs($0.u1 - s.u1) < 1e-12 }) else {
                    throw MapExportError("\(d.id): fork \(i) has no designed legs and its lap leaves it out")
                }
                legs = f.altSegments.map { MapFile.Leg(length: $0.length, grade: $0.grade, name: $0.label) }
                notes.append("\(d.id): fork \(i)'s other road was generated in code; written out as \(legs.count) designed legs (its sign will say the road's name, not HILLS/FLATS)")
            }
            forks.append(MapFile.Fork(start: s.u0, end: s.u1, points: s.alt.map(m), legs: legs, name: s.altName, nodes: s.altNodes))
        }
        self.init(id: d.id, index: d.index > 0 ? d.index : nil, name: d.name, blurb: d.blurb,
                  scenery: d.lockedTo.map(\.fileName), suits: d.suits.map(\.rawValue),
                  multiplayer: MapLibrary.isMultiplayer(d.id) && MapLibrary.find(d.id) == d,
                  points: d.points.map(m), startAt: d.startAt, startHeight: d.startHeight,
                  legs: d.legs.map(MapFile.Leg.init), forks: forks,
                  wind: d.wind.map { MapFile.Wind(start: $0.u0, end: $0.u1, speed: $0.speed, from: $0.fromDeg) },
                  streets: d.streets.map { MapFile.Street(start: $0.u, name: $0.name) }, nodes: d.nodes)
        labels = d.labels
        racing = d.racing
        time = d.routeTimes
        weather = d.routeWeather
        inexact += missed
    }
}

extension MapFile {
    /// The box a true-scale design is drawn in: its data box when it has data, else the origin and its scale.
    public static func box(of d: RouteDesign) throws -> MapFile.Box {
        guard let mpu = d.metresPerUnit else {
            throw MapExportError("\(d.id): format 1 routes are drawn true to scale, and this design has no metresPerUnit")
        }
        if d.dataFile != nil {
            guard d.dataSize == mpu else { throw MapExportError("\(d.id): its data box (\(d.dataSize) m) and its scale (\(mpu) m) differ") }
            return MapFile.Box(origin: d.dataLo, size: mpu)
        }
        return MapFile.Box(origin: .zero, size: mpu)
    }

    /// The smallest box holding all of these: one of them, if it holds the rest; otherwise their union.
    public static func box(holding boxes: [MapFile.Box]) -> MapFile.Box {
        func holds(_ a: MapFile.Box, _ b: MapFile.Box) -> Bool {
            b.origin.x >= a.origin.x && b.origin.y >= a.origin.y && b.origin.x + b.size <= a.origin.x + a.size && b.origin.y + b.size <= a.origin.y + a.size
        }
        if let b = boxes.first(where: { a in boxes.allSatisfy { holds(a, $0) } }) { return b }
        var lo = boxes.first?.origin ?? .zero, hi = lo
        for b in boxes { lo = simd_min(lo, b.origin); hi = simd_max(hi, b.origin + SIMD2(repeating: b.size)) }
        return MapFile.Box(origin: lo, size: max(hi.x - lo.x, hi.y - lo.y))
    }

    /// Designs on one world, as a map. Each route keeps its own box when it isn't the world's, and each design that
    /// reads a data file (`dataFile`) gets it as a city lump from `cityData` (by that name), unless the world has a
    /// road network named like the file (Velora's routes read the network). The world's rivers and landmarks are
    /// given in `world`; every route must get back exactly what its design has (`notes` says if one doesn't).
    public static func export(id: String, name: String, blurb: String, designs: [RouteDesign], world base: MapFile.World,
                       cityData: [String: Data] = [:]) throws -> MapExport {
        var world = base, inexact = 0, notes: [String] = []
        var routes: [MapFile.Route] = [], lumps: [String: Data] = [:]
        for d in designs {
            let box = try Self.box(of: d)
            var r = try MapFile.Route(design: d, box: box, inexact: &inexact, notes: &notes)
            if box != world.box { r.box = box }
            if let df = d.dataFile {
                if let data = cityData[df] {
                    let lump = "\(df).json"
                    r.city = lump
                    if lumps[lump] == nil {
                        lumps[lump] = data
                        world.lumps.append(MapFile.Lump(name: lump, kind: "city", sha256: "", bytes: 0))
                    }
                } else if world.network == nil || df != id {
                    throw MapExportError("\(d.id) reads Resources/\(df).json: pass it as city data")
                }
            }
            routes.append(r)
        }
        // With one city lump, routes needn't name it.
        if world.lumps.filter({ $0.kind == "city" }).count == 1 { for i in routes.indices { routes[i].city = nil } }
        let file = MapFile(id: id, name: name, blurb: blurb, author: .bikar, world: world, routes: routes)
        for (d, r) in zip(designs, routes) {
            let back = RouteDesign(file: file, route: r)
            if back.river != d.river || back.riverWidth != d.riverWidth { notes.append("\(d.id): the world's river doesn't give back the design's") }
            if back.landmarks != d.landmarks { notes.append("\(d.id): the world's landmarks don't give back the design's") }
            if back.dataFile != d.dataFile { notes.append("\(d.id): reads \(back.dataFile ?? "nothing") instead of \(d.dataFile ?? "nothing")") }
        }
        return MapExport(file: file, lumps: lumps, notes: notes, inexact: inexact)
    }

    /// One design as a map of its own: the route, and a world of its box, river and landmarks (and its data file,
    /// if it reads one, as `cityData`).
    public static func export(design d: RouteDesign, cityData: Data? = nil) throws -> MapExport {
        let box = try box(of: d)
        var world = MapFile.World(box: box)
        var inexact = 0
        func m(_ u: SIMD2<Double>) -> SIMD2<Double> {
            let (p, ok) = box.metres(exactly: u)
            if !ok { inexact += 1 }
            return p
        }
        if !d.river.isEmpty { world.rivers = [MapFile.River(name: nil, points: d.river.map(m), width: d.riverWidth)] }
        world.landmarks = d.landmarks.map { MapFile.Landmark(kind: $0.kind, at: m($0.at), yaw: $0.yaw) }
        var e = try export(id: d.id, name: d.name, blurb: d.blurb, designs: [d], world: world,
                           cityData: d.dataFile.flatMap { df in cityData.map { [df: $0] } } ?? [:])
        e.inexact += inexact
        return e
    }

    /// A road network file (`nodes` {id: [x, y, height]} and `roads` [{n, k, a, b, p: [[x, y, h]]}], as the road
    /// builder writes them) as map.json's `world.network`.
    public static func network(fromRoadsJSON data: Data, name: String = "roads.json") throws -> MapFile.Network {
        let v = try JSONValue.parse(data)
        var o = try JSONFields(v, name)
        guard case .object(let nodeMap) = try o.need("nodes") else { throw MapDecodeError(path: "\(name).nodes", message: "expected an object") }
        let nodes = try nodeMap.keys.sorted().map { id -> MapFile.Node in
            let a = try JSONValue.array(nodeMap[id]!, "\(name).nodes.\(id)")
            guard a.count == 3 else { throw MapDecodeError(path: "\(name).nodes.\(id)", message: "expected [x, y, height]") }
            let n = try a.map { try JSONValue.number($0, "\(name).nodes.\(id)") }
            return MapFile.Node(id: id, at: SIMD2(n[0], n[1]), height: n[2])
        }
        let roads = try o.list("roads") { v, p -> MapFile.Road in
            var r = try JSONFields(v, p)
            return MapFile.Road(name: try r.string("n"), kind: try r.string("k"), from: try r.string("a"), to: try r.string("b"),
                                points: try r.list("p", JSONValue.point3))
        }
        return MapFile.Network(nodes: nodes, roads: roads)
    }

    /// Every built-in pack as a format 1 file (`bikar map export`, and the round-trip tests): the pack's world and
    /// routes, with each route's data file as a city lump when the pack has one (`Cities/<Name>/<name>.json` in
    /// `resources`, Content) and no road network of its own.
    public static func builtIns(resources: URL, packs: [BuiltInPacks.Pack] = BuiltInPacks.packs) throws -> [MapExport] {
        try packs.map { pack in
            var world = pack.file.world
            var city: [String: Data] = [:]
            if world.network == nil {
                let folder = "\(pack.name.prefix(1).uppercased() + pack.name.dropFirst())/\(pack.name).json"
                if let data = try? Data(contentsOf: resources.appendingPathComponent("Cities/" + folder)) { city[pack.name] = data }
            }
            world.lumps = []
            var e = try export(id: pack.file.id, name: pack.file.name, blurb: pack.file.blurb, designs: pack.designs, world: world, cityData: city)
            e.file.license = pack.file.license
            e.file.credits = pack.file.credits
            return e
        }
    }

    /// Finds Content (Bikar's content, the bikar-content submodule) by walking up from a folder (a checkout, or a build folder inside one).
    public static func findResources(from start: URL) -> URL? {
        var dir = start.standardizedFileURL
        for _ in 0..<12 {
            let r = dir.appendingPathComponent("Content")
            if FileManager.default.fileExists(atPath: r.appendingPathComponent("Maps/\(BuiltInPacks.indexEntry)").path) { return r }
            let up = dir.deletingLastPathComponent()
            if up == dir { break }
            dir = up
        }
        return nil
    }
}

// MARK: - File → design

extension RouteDesign {
    /// A file's route as the app's design. `id` defaults to the route's own; give community maps a namespaced
    /// one (`MapFile.designID`) so a file can never stand in for a built-in map (MapLap caches laps by id).
    ///
    /// The route's unit box is its own `box`, or the world's. It gets the world's first river and the landmarks in
    /// sight of its box (`MapFile.inSight`). `dataFile` bridges to the loaders, which read bundle resources by name:
    /// the route's city lump (`city`, or the world's only one) without `.json`, or, for a world with a road network,
    /// the file's id ("velora").
    public init(file: MapFile, route r: MapFile.Route, id: String? = nil) {
        let w = file.world, box = r.unitBox(in: w)
        let cities = w.lumps.filter { $0.kind == "city" }
        let city = r.city.flatMap { name in cities.first { $0.name == name } } ?? (cities.count == 1 ? cities[0] : nil)
        let dataFile = city.map { $0.name.hasSuffix(".json") ? String($0.name.dropLast(5)) : $0.name } ?? (w.network != nil ? file.id : nil)
        self.init(id: id ?? r.id, index: r.index ?? 0, name: r.name, blurb: r.blurb, isLoop: true,
                  lockedTo: r.scenery.compactMap(Biome.init(fileName:)), suits: r.suits.compactMap(CourseType.init(rawValue:)),
                  points: r.points.map(box.unit),
                  splits: r.forks.map { f in
                      SplitDesign(u0: f.start, u1: f.end, alt: f.points.map(box.unit), altLegs: f.legs.compactMap(\.leg), altName: f.name, altNodes: f.nodes)
                  },
                  startAt: r.startAt, legs: r.legs.compactMap(\.leg),
                  wind: r.wind.map { WindZone(u0: $0.start, u1: $0.end, speed: $0.speed, fromDeg: $0.from) },
                  metresPerUnit: box.size,
                  river: w.rivers.first?.points.map(box.unit) ?? [], riverWidth: w.rivers.first?.width ?? 0,
                  landmarks: w.landmarks.compactMap { l in
                      let u = box.unit(l.at)
                      return MapFile.inSight(u) ? LandmarkSpot(kind: l.kind, at: u, yaw: l.yaw) : nil
                  },
                  dataFile: dataFile, dataLo: dataFile != nil ? box.origin : .zero, dataSize: dataFile != nil ? box.size : 1,
                  geoOrigin: w.geo?.origin,
                  streets: r.streets.map { StreetSpan(u: $0.start, name: $0.name) }, nodes: r.nodes, startHeight: r.startHeight)
        // The world's ways (AGENTS.md, map.json): its country, its roads' bends, and one height for a road ridden twice.
        regions = w.regions.map { MapRegion(name: $0.name, biome: Biome(fileName: $0.biome) ?? .village, centre: $0.centre, radius: $0.radius) }
        followRegions = w.followRegions
        tightestBend = w.tightestBend
        oneRoadBothWays = w.oneRoadBothWays ?? (city != nil)
        labels = r.labels
        racing = r.racing
        routeTimes = r.time
        routeWeather = r.weather
    }
}

extension MapFile {
    /// Where a map came from, which decides what its routes are called and numbered.
    public enum Origin: Sendable {
        /// One of the app's own packs (its folder's name, `BuiltInPacks`): ids as written, its network numbers, and its
        /// data in its folder (the routes' `dataFile`); its world builder draws its terrain from the pack.
        case builtIn(pack: String)
        /// A map a rider added (a `.bikarwad`, by its ID): ids namespaced so it can never stand in for another map, no
        /// network number (solo, or private races by its ID), and its hills, coasts and lakes drawn from the design.
        case added(contentHash: Data)
    }

    /// Every route as the app rides it: the one way in for every map, Bikar's own and riders'. A route with no scenery of
    /// its own runs through the biomes of the regions round it; its unit box's metres (props' spots, the regions) are
    /// `dataLo` and `dataSize`.
    public func rideDesigns(_ origin: Origin, theme: MapTheme? = nil, skins: [MapSkin] = [], cast: [MapCastRider] = []) -> [RouteDesign] {
        routes.map { r in
            var route = r
            if route.scenery.isEmpty { route.scenery = MapFile.regionScenery(world, route) }
            let box = r.unitBox(in: world)
            var d: RouteDesign
            switch origin {
            case .builtIn(let pack):
                d = RouteDesign(file: self, route: route)
                d.dataFile = pack
            case .added(let hash):
                d = RouteDesign(file: self, route: route, id: MapFile.designID(route: r.id, contentHash: hash))
                d.index = 0
                // No lumps or network in format 2: nothing to load by name.
                d.dataFile = nil
                d.lakes = (world.terrain?.lakes ?? []).map {
                    DesignLake(name: $0.name, points: $0.points.map(box.unit), level: $0.level, bank: $0.bank, depth: $0.depth,
                               shore: $0.shore.flatMap(MapColour.parse))
                }
                // Its hills and coasts, in the same box (a hill's spread in the box's units too).
                d.hills = (world.terrain?.hills ?? []).map {
                    MapFile.Hill(centre: box.unit($0.centre), sigma: $0.sigma / box.size, rotation: $0.rotation, height: $0.height)
                }
                d.coasts = (world.terrain?.coasts ?? []).map { $0.map(box.unit) }
                d.snowline = world.terrain?.snowline
                // Its height grid, whose samples the app reads from the map's folder (heights.png).
                d.terrainBase = world.terrain?.grid
                d.terrainRoughness = world.terrain?.roughness
            }
            d.dataLo = box.origin
            d.dataSize = box.size
            d.theme = theme
            // Its riders' kits and its bots, ridden in its solo rides (`castBots`).
            d.skins = skins
            d.cast = cast
            return d
        }
    }
}

extension MapFile.Geo {
    /// A latitude and longitude as metres east and south of the origin: the flat-earth step the map tools use (110,574 m
    /// a degree of latitude, 111,320 × cos(latitude) of longitude), the inverse of the ride's GPS track (`MapGeo`).
    public func metres(latitude: Double, longitude: Double) -> SIMD2<Double> {
        let east = (longitude - origin.y) * cos(origin.x * .pi / 180) * 111_320
        let south = (origin.x - latitude) * 110_574
        return SIMD2(east, south)
    }
}

extension RouteDesign {
    /// A latitude and longitude in the map's metres (its `world.geo`), for a map placed on the Earth; nil otherwise.
    public func metres(latitude: Double, longitude: Double) -> SIMD2<Double>? {
        geoOrigin.map { MapFile.Geo(origin: $0).metres(latitude: latitude, longitude: longitude) }
    }
}

extension MapFile {
    /// Whether a landmark at unit coordinates is in sight of a route's box: within 3% of it.
    public static func inSight(_ u: SIMD2<Double>) -> Bool { u.x > -0.03 && u.x < 1.03 && u.y > -0.03 && u.y < 1.03 }
}

extension MapFile {
    /// The id a community map's route gets in the app: its own id and the first 12 hex digits of the map's
    /// content hash (`lakeside@3fa2c81b09d4`), so it can't collide with a built-in map or another file.
    public static func designID(route: String, contentHash: Data) -> String { "\(route)@\(contentHash.prefix(6).hex)" }

    /// Every route as a design. Pass the content hash for a community map (namespaced ids); leave it out for
    /// maps bundled with the app (their ids as written).
    public func designs(contentHash: Data? = nil) -> [RouteDesign] {
        routes.map { r in RouteDesign(file: self, route: r, id: contentHash.map { MapFile.designID(route: r.id, contentHash: $0) }) }
    }
}

// MARK: - A world's island, for the terrain

/// A world with terrain, regions and a road network, in the road builder's own layout.
public struct MapIsland: Sendable {
    public var lo: SIMD2<Double>
    public var size: Double
    public var base: Double
    public var hills: [MapFile.Hill]
    public var coasts: [[SIMD2<Double>]]
    public var lake: [SIMD2<Double>]
    public var lakeLevel: Double
    public var regions: [MapRegion]
    /// The road builder's layout (`lo`, `size`, `roads`, `coasts`, `lake`, `lakeLevel`, `regions`, `nodes`).
    public var networkJSON: Data
}

extension MapFile.World {
    /// The island, for worlds with terrain, regions and a road network.
    public var island: MapIsland? {
        guard let t = terrain, let n = network else { return nil }
        let lake = t.lakes.first
        let regions = self.regions.map { MapRegion(name: $0.name, biome: Biome(fileName: $0.biome) ?? .village, centre: $0.centre, radius: $0.radius) }
        var json: [String: JSONValue] = [
            "lo": .pt(box.origin), "size": .num(box.size),
            "roads": .array(n.roads.map { .object(["n": .string($0.name), "k": .string($0.kind), "a": .string($0.from), "b": .string($0.to), "p": .array($0.points.map(JSONValue.pt3))]) }),
            "coasts": .array(t.coasts.map(JSONValue.pts)),
            "regions": .array(self.regions.map { .object(["n": .string($0.name), "b": .string($0.biome), "c": .pt($0.centre), "r": .num($0.radius)]) }),
            "nodes": .object(Dictionary(n.nodes.map { ($0.id, JSONValue.array([.num($0.at.x), .num($0.at.y), .num($0.height)])) }, uniquingKeysWith: { a, _ in a })),
        ]
        if let lake { json["lake"] = .pts(lake.points); json["lakeLevel"] = .num(lake.level) }
        return MapIsland(lo: box.origin, size: box.size, base: t.base, hills: t.hills, coasts: t.coasts, lake: lake?.points ?? [], lakeLevel: lake?.level ?? 0, regions: regions,
                         networkJSON: JSONValue.object(json).canonicalData)
    }
}

// MARK: - Comparing laps

extension MapLap {
    /// Whether two laps ride the same: every length and gradient, fork, banner and wind zone, which is everything
    /// the physics hash covers apart from the map's id. Laps of the same id that ride alike have the same hash.
    public func ridesLike(_ o: MapLap) -> Bool {
        func segs(_ s: [Segment]) -> [Double] { s.flatMap { [$0.length, $0.grade, $0.targetPct] } }
        return length == o.length
            && segs(course.segments) == segs(o.course.segments)
            && course.segments.map(\.kind) == o.course.segments.map(\.kind)
            && forks.map { [$0.start, $0.mainLength, $0.altLength] + segs($0.altSegments) } == o.forks.map { [$0.start, $0.mainLength, $0.altLength] + segs($0.altSegments) }
            && segments.map { "\($0.kind.rawValue)|\($0.name)|\($0.start)|\($0.end)" } == o.segments.map { "\($0.kind.rawValue)|\($0.name)|\($0.start)|\($0.end)" }
            && design.wind == o.design.wind
    }
}
