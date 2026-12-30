import Foundation
#if canImport(simd)
import simd
#endif

/// A Bikar map as a file: the `map.json` at the heart of a `.bikarmap` package (MapPackage). One file is one
/// **world** (its box, terrain, country, rivers, landmarks, road network and data lumps) and one or more
/// **routes** on it (each a loop with a set lap). The full specification, with every field, unit and rule, is
/// docs/map-format.md; keep the two in step.
///
/// Coordinates are **metres** on a flat local plane: x east, y south, from the world's own origin, with heights
/// in metres above the sea. The world's `box` is the square the app's unit coordinates live in
/// (`unit = (metres − box.origin) / box.size`), and true-scale routes are as long as they're drawn.
public struct MapFile: Hashable, Sendable {
    /// The format `.bikarmap` packages are written in (format 1, docs/map-format.md).
    public static let currentFormat = 1
    /// The newest format this code reads: 2, the `.bikarwad` (a zip of the map's folder, AGENTS.md), whose map.json is
    /// format 1's with `"format": 2`. A file with a higher number is refused (it's for a newer Bikar).
    public static let newestFormat = 2
    /// Features a file may say it needs (`requires`); a reader refuses a file that needs one it doesn't know.
    /// None exist in format 1.
    public static let knownRequirements: Set<String> = []

    public var format: Int = MapFile.currentFormat
    public var requires: [String] = []
    /// The map's own name for itself: lower case letters, digits and hyphens. Not unique on its own: the content
    /// hash is the map's ID on the network.
    public var id: String
    public var name: String
    public var blurb: String = ""
    /// The author's revision, from 1.
    public var version: Int = 1
    /// When this revision was made, RFC 3339 (`2026-11-08` or `2026-11-08T19:00:00Z`).
    public var created: String? = nil
    public var author: Author
    public var license: String? = nil
    public var credits: String? = nil
    public var world: World
    public var routes: [Route]

    public struct Author: Hashable, Sendable {
        public var name: String
        /// Ed25519 public key, 64 lower-case hex characters. With it, the package's signature proves who made it.
        public var key: String? = nil
    }

    /// The square the map's unit coordinates span: `origin` (metres) is its north-west corner.
    public struct Box: Hashable, Sendable {
        public var origin: SIMD2<Double>
        public var size: Double
    }

    /// For real places: the latitude and longitude of the metres' origin (equirectangular, docs/map-format.md).
    public struct Geo: Hashable, Sendable {
        public var origin: SIMD2<Double> // latitude, longitude (degrees)
    }

    public struct World: Hashable, Sendable {
        public var box: Box
        public var geo: Geo? = nil
        public var terrain: Terrain? = nil
        /// The country: regions blend into a biome field (Velora's way).
        public var regions: [Region] = []
        public var rivers: [River] = []
        public var landmarks: [Landmark] = []
        public var network: Network? = nil
        public var lumps: [Lump] = []
        /// Places with houses round a square, which the village builder raises where the roads reach them.
        public var villages: [Village] = []
        /// The country along each route follows the regions it passes through, mile by mile (Velora's way); without it,
        /// a route's biomes share its lap evenly.
        public var followRegions: Bool = false
        /// The regions' borders follow the ground (a map with a height grid): farmland on the flats, woods on the slopes,
        /// the high country above, the shore's country by the sea, so the land isn't cut into circles.
        public var regionsFollowGround: Bool = false
        /// The tightest corner the road is drawn round (radius, metres); nil: 10 for routes that name their streets, 16
        /// otherwise.
        public var tightestBend: Double? = nil
        /// Where a route runs along the same road twice (a street ridden there and back), both passes are drawn at one
        /// height. Nil: yes for a format 1 route on a city lump, no otherwise.
        public var oneRoadBothWays: Bool? = nil
    }

    /// A village: its name, the kind of place it is (which houses, square and furniture it gets), its centre on the
    /// roads and how far its houses reach.
    public struct Village: Hashable, Sendable {
        public var name: String
        /// `harbour`, `hill`, `market`, `alpine`, `lakeside`, `fishing` or `desert`.
        public var kind: String
        public var centre: SIMD2<Double>
        public var radius: Double
        /// The radius of its cobbled square (metres): the roads within it are cobbled. Nil: none.
        public var square: Double? = nil
    }

    /// The ground away from the roads: a plain, far hills, the coasts (the sea is outside them all) and lakes.
    public struct Terrain: Hashable, Sendable {
        /// Height of the plain above the sea, metres (`base` as a number).
        public var base: Double = 0
        public var hills: [Hill] = []
        public var coasts: [[SIMD2<Double>]] = []
        public var lakes: [Lake] = []
        /// The ground's heights as a grid (`base` as an object; its samples are `heights.png`): the ground everywhere
        /// but beside the roads, which it meets at their own height.
        public var grid: TerrainBase? = nil
        /// Islets the grid raises out of the sea beyond the coasts, and sea stacks standing off them.
        public var islets: [Islet] = []
        public var rocks: [SeaRock] = []
        /// Where the snow starts (metres above the sea); nil: worked out from the roads' heights.
        public var snowline: Double? = nil
        /// With a grid: each region's own roughness (its biome's crags, dunes and folds, as Bikar raises a map without a
        /// grid) on top of the grid, laid out from `origin` with `seed`. Nil: none; the grid is the whole ground.
        public var roughness: TerrainRoughness? = nil
    }

    /// The roughness a grid carries on top: its noise is laid out in the map's metres from `origin` (times `scale`), with
    /// `seed`, so the same map has the same crags whichever route it's ridden on.
    public struct TerrainRoughness: Hashable, Sendable {
        public var seed: Int
        public var origin: SIMD2<Double>
        public var scale: Double = 1
        public init(seed: Int, origin: SIMD2<Double>, scale: Double = 1) {
            self.seed = seed
            self.origin = origin
            self.scale = scale
        }
    }

    /// A height grid: sample (i, j) of heights.png stands at `origin + (i, j) × cell` (metres), its height `low` for 0 up to
    /// `high` for the PNG's top value (HeightGrid).
    public struct TerrainBase: Hashable, Sendable {
        public var origin: SIMD2<Double>
        public var cell: Double
        public var low: Double
        public var high: Double
        public init(origin: SIMD2<Double>, cell: Double, low: Double, high: Double) {
            self.origin = origin
            self.cell = cell
            self.low = low
            self.high = high
        }
    }

    /// An islet: land out at sea that the height grid raises, round `at`; wooded ones grow trees.
    public struct Islet: Hashable, Sendable {
        public var at: SIMD2<Double>
        public var radius: Double
        public var height: Double
        public var wooded: Bool = false
    }

    /// A sea stack: a column of rock out of the water, too small for the grid. `seed` shapes its blocks.
    public struct SeaRock: Hashable, Sendable {
        public var at: SIMD2<Double>
        public var radius: Double
        public var height: Double
        public var seed: Int = 0
    }

    /// A Gaussian hill: `height · exp(−(u²/2σx² + v²/2σy²))`, with (u, v) the offset rotated by `rotation`.
    public struct Hill: Hashable, Sendable {
        public var centre: SIMD2<Double>
        public var sigma: SIMD2<Double>
        public var rotation: Double = 0
        public var height: Double
    }

    public struct Lake: Hashable, Sendable {
        public var name: String? = nil
        public var points: [SIMD2<Double>]
        public var level: Double
        /// How far from its shore the ground falls into it (metres; nil: 8), and how far under its level its bed lies
        /// (metres; nil: 1.2).
        public var bank: Double? = nil
        public var depth: Double? = nil
        /// A band of this colour round its edge (shingle, mud), "#rrggbb"; nil: none.
        public var shore: String? = nil
    }

    public struct Region: Hashable, Sendable {
        public var name: String
        public var biome: String
        public var centre: SIMD2<Double>
        public var radius: Double
        /// The feel of its country, for what grows and how it's built: `mediterranean`, `alpine`, `temperate` or `other`.
        public var flavour: String? = nil
    }

    public struct River: Hashable, Sendable {
        public var name: String? = nil
        public var points: [SIMD2<Double>]
        public var width: Double
    }

    public struct Landmark: Hashable, Sendable {
        public var kind: String
        public var at: SIMD2<Double>
        /// Facing, degrees clockwise from map north.
        public var yaw: Double = 0
    }

    /// Junctions and the roads between them (every road drawn, whichever route you ride).
    public struct Network: Hashable, Sendable {
        public var nodes: [Node]
        public var roads: [Road]
    }

    public struct Node: Hashable, Sendable {
        public var id: String
        public var at: SIMD2<Double>
        public var height: Double
    }

    public struct Road: Hashable, Sendable {
        public var name: String
        /// `tarmac`, `dirt`, `tunnel` (a warp tunnel over the sea) or `bridge` (a span over water: the ground stays sea under
        /// it, and the deck, parapets and piers are drawn).
        public var kind: String
        public var from: String
        public var to: String
        /// x, y and height (metres), from `from` to `to`.
        public var points: [SIMD3<Double>]
        /// What it's paved with: `tarmac` (nil), `gravel`, `cobbles`, `boardwalk` or `concrete`. Looks only.
        public var surface: String? = nil
    }

    /// A data file in the package, named here so the content hash covers it.
    public struct Lump: Hashable, Sendable {
        public var name: String
        /// What it holds: `city` (buildings, water, parks, trees, bridges; docs/map-format.md).
        public var kind: String
        /// SHA-256 of its bytes (uncompressed), 64 lower-case hex characters.
        public var sha256: String
        public var bytes: Int
    }

    public struct Route: Hashable, Sendable {
        public var id: String
        /// The number maps bundled with the app use on the wire today (1–31). Community maps leave it out.
        public var index: Int? = nil
        public var name: String
        public var blurb: String = ""
        /// Biomes the route insists on (the first is its default); empty means any.
        public var scenery: [String] = []
        /// Solo road types that pick this route on Auto.
        public var suits: [String] = []
        /// Offered for riding with others.
        public var multiplayer: Bool = false
        /// Offered for a private race (`RouteDesign.racing`); false for a route that's ridden but never raced.
        public var racing: Bool = true
        /// Its small maps (Bikar Server's map cards) name its landmarks and the riders on it.
        public var labels: Bool = false
        /// The times of day and the weather it's ridden in, where they're its own (one, or a list; empty: the theme's).
        public var time: [TimeOfDay] = []
        public var weather: [Weather] = []
        /// The road's control points (a closed centripetal Catmull-Rom loop), metres.
        public var points: [SIMD2<Double>]
        /// Where the lap starts, as a fraction round the drawn loop.
        public var startAt: Double = 0
        /// Height of the start line above the sea, metres.
        public var startHeight: Double = 0
        /// The set lap's profile, from the start line.
        public var legs: [Leg]
        public var forks: [Fork] = []
        public var wind: [Wind] = []
        public var streets: [Street] = []
        /// On a world with a network: the junctions the route passes, in order (the first repeated at the end).
        public var nodes: [String] = []
        /// The route's own unit square, when it isn't the world's (London's routes each have one round their road).
        public var box: Box? = nil
        /// The city lump this route uses, by name; needed when the world has more than one.
        public var city: String? = nil

        /// The square this route's unit coordinates live in.
        public func unitBox(in world: World) -> Box { box ?? world.box }
    }

    public struct Leg: Hashable, Sendable {
        public var length: Double
        /// Percent; negative is downhill.
        public var grade: Double
        public var name: String? = nil
        /// `road`, or `sprint` (a sprint banner).
        public var kind: String = "road"
    }

    /// A choice of roads: the main road runs from `start` to `end` (fractions of the lap); the other road leaves
    /// at `start`, passes through `points` and rejoins at `end`, with its own `legs`.
    public struct Fork: Hashable, Sendable {
        public var start: Double
        public var end: Double
        public var points: [SIMD2<Double>]
        public var legs: [Leg]
        public var name: String? = nil
        public var nodes: [String] = []
    }

    public struct Wind: Hashable, Sendable {
        public var start: Double
        public var end: Double
        /// m/s.
        public var speed: Double
        /// Where it blows from, degrees clockwise from map north.
        public var from: Double
    }

    public struct Street: Hashable, Sendable {
        public var start: Double
        public var name: String
    }
}

/// Something wrong with a map file (an error refuses it; a warning flags it), where a map maker can find it.
public struct MapIssue: Hashable, Sendable, CustomStringConvertible {
    public enum Severity: String, Sendable { case error, warning }
    public var severity: Severity
    /// Where in map.json (`routes[0].legs[5].grade`), or a package entry, or empty for the whole file.
    public var path: String
    public var message: String

    public static func error(_ path: String, _ message: String) -> MapIssue { MapIssue(severity: .error, path: path, message: message) }
    public static func warning(_ path: String, _ message: String) -> MapIssue { MapIssue(severity: .warning, path: path, message: message) }

    public var isError: Bool { severity == .error }
    public var description: String { "\(severity.rawValue)\(path.isEmpty ? "" : " at \(path)"): \(message)" }
}

// MARK: - Unit coordinates

extension MapFile.Box {
    /// Metres to the app's unit box. Every conversion goes through here, so files and the app agree to the bit.
    public func unit(_ m: SIMD2<Double>) -> SIMD2<Double> { (m - origin) / size }

    /// Metres that convert back to exactly `u` (shortest decimals preferred), and whether that was possible.
    public func metres(exactly u: SIMD2<Double>) -> (SIMD2<Double>, exact: Bool) {
        let x = component(u.x, origin.x) { unit(SIMD2($0, origin.y)).x }
        let y = component(u.y, origin.y) { unit(SIMD2(origin.x, $0)).y }
        return (SIMD2(x.0, y.0), x.1 && y.1)
    }

    /// Searches near `u · size + o` for metres whose `back` (the unit conversion) is exactly `u`.
    private func component(_ u: Double, _ o: Double, _ back: (Double) -> Double) -> (Double, Bool) {
        let m0 = u * size + o
        // Short decimals first (centimetres, millimetres…), so files read well.
        var scale = 1.0
        for _ in 0...9 {
            let r = (m0 * scale).rounded() / scale
            if back(r) == u { return (r, true) }
            scale *= 10
        }
        if back(m0) == u { return (m0, true) }
        var up = m0, down = m0
        for _ in 0..<64 {
            up = up.nextUp
            down = down.nextDown
            if back(up) == u { return (up, true) }
            if back(down) == u { return (down, true) }
        }
        return (m0, false)
    }
}

// MARK: - Reading map.json

extension MapFile {
    /// Reads a parsed map.json. Throws on the first thing that can't be read (with where it is); unknown fields
    /// and unknown names come back as warnings.
    public init(json v: JSONValue, warnings: inout [MapIssue]) throws {
        var o = try JSONFields(v, "")
        format = try o.integer("format")
        guard format >= 1 else { throw MapDecodeError(path: "format", message: "must be 1 or more") }
        guard format <= MapFile.newestFormat else {
            throw MapDecodeError(path: "format", message: "this map was made for a newer Bikar (format \(format)); this version reads formats 1 to \(MapFile.newestFormat). Update Bikar to ride it.")
        }
        requires = try o.strings("requires")
        let unknown = requires.filter { !MapFile.knownRequirements.contains($0) }
        guard unknown.isEmpty else {
            throw MapDecodeError(path: "requires", message: "this map needs features this version of Bikar doesn't have (\(unknown.joined(separator: ", "))). Update Bikar to ride it.")
        }
        id = try o.string("id")
        name = try o.string("name")
        blurb = try o.optString("blurb") ?? ""
        version = try o.integer("version")
        created = try o.optString("created")
        var a = try JSONFields(o.need("author"), o.at("author"))
        author = Author(name: try a.string("name"), key: try a.optString("key"))
        MapFile.unknown(a, &warnings)
        license = try o.optString("license")
        credits = try o.optString("credits")
        world = try World(o.need("world"), o.at("world"), &warnings)
        var w = warnings
        routes = try o.list("routes") { try Route($0, $1, &w) }
        warnings = w
        MapFile.unknown(o, &warnings)
    }

    /// Reads map.json bytes.
    public init(data: Data, warnings: inout [MapIssue]) throws {
        let v: JSONValue
        do { v = try JSONValue.parse(data) } catch let e as JSONParseError {
            throw MapDecodeError(path: "map.json", message: "isn't valid JSON (\(e))")
        }
        try self.init(json: v, warnings: &warnings)
    }

    public static func unknown(_ f: JSONFields, _ warnings: inout [MapIssue]) {
        for k in f.unknownKeys() {
            warnings.append(.warning(f.at(k), "isn't a field this version of Bikar knows; it's ignored"))
        }
    }
}

extension MapFile.World {
    public init(_ v: JSONValue, _ path: String, _ warnings: inout [MapIssue]) throws {
        var o = try JSONFields(v, path)
        var b = try JSONFields(o.need("box"), o.at("box"))
        box = MapFile.Box(origin: try b.point("origin"), size: try b.number("size"))
        MapFile.unknown(b, &warnings)
        if let g = o.value("geo") {
            var f = try JSONFields(g, o.at("geo"))
            geo = MapFile.Geo(origin: try f.point("origin"))
            MapFile.unknown(f, &warnings)
        }
        if let t = o.value("terrain") {
            var f = try JSONFields(t, o.at("terrain"))
            var w = warnings
            var grid: MapFile.TerrainBase?
            var plain: Double = 0
            var roughness: MapFile.TerrainRoughness?
            if let r = f.value("roughness") {
                var g = try JSONFields(r, f.at("roughness"))
                roughness = MapFile.TerrainRoughness(seed: try g.integer("seed"), origin: try g.point("origin"), scale: try g.number("scale", default: 1))
                MapFile.unknown(g, &w)
            }
            if case .some(.object) = f.value("base") {
                var g = try JSONFields(f.need("base"), f.at("base"))
                grid = MapFile.TerrainBase(origin: try g.point("origin"), cell: try g.number("cell"), low: try g.number("low"), high: try g.number("high"))
                MapFile.unknown(g, &w)
            } else {
                plain = try f.number("base", default: 0)
            }
            terrain = MapFile.Terrain(
                base: plain,
                hills: try f.optList("hills") { v, p in
                    var h = try JSONFields(v, p)
                    let hill = MapFile.Hill(centre: try h.point("centre"), sigma: try h.point("sigma"),
                                            rotation: try h.number("rotation", default: 0), height: try h.number("height"))
                    MapFile.unknown(h, &w)
                    return hill
                },
                coasts: try f.optList("coasts") { try JSONValue.list($0, $1, JSONValue.point) },
                lakes: try f.optList("lakes") { v, p in
                    var l = try JSONFields(v, p)
                    var lake = MapFile.Lake(name: try l.optString("name"), points: try l.points("points"), level: try l.number("level"))
                    if l.value("bank") != nil { lake.bank = try l.number("bank") }
                    if l.value("depth") != nil { lake.depth = try l.number("depth") }
                    lake.shore = try l.optString("shore")
                    MapFile.unknown(l, &w)
                    return lake
                },
                grid: grid,
                islets: try f.optList("islets") { v, p in
                    var i = try JSONFields(v, p)
                    let islet = MapFile.Islet(at: try i.point("at"), radius: try i.number("radius"), height: try i.number("height"),
                                              wooded: try i.bool("wooded", default: false))
                    MapFile.unknown(i, &w)
                    return islet
                },
                rocks: try f.optList("rocks") { v, p in
                    var r = try JSONFields(v, p)
                    let rock = MapFile.SeaRock(at: try r.point("at"), radius: try r.number("radius"), height: try r.number("height"),
                                               seed: try r.optInteger("seed") ?? 0)
                    MapFile.unknown(r, &w)
                    return rock
                },
                snowline: f.value("snowline") == nil ? nil : try f.number("snowline"),
                roughness: roughness)
            warnings = w
            MapFile.unknown(f, &warnings)
        }
        var w = warnings
        regions = try o.optList("regions") { v, p in
            var r = try JSONFields(v, p)
            let region = MapFile.Region(name: try r.string("name"), biome: try r.string("biome"), centre: try r.point("centre"), radius: try r.number("radius"),
                                        flavour: try r.optString("flavour"))
            MapFile.unknown(r, &w)
            return region
        }
        rivers = try o.optList("rivers") { v, p in
            var r = try JSONFields(v, p)
            let river = MapFile.River(name: try r.optString("name"), points: try r.points("points"), width: try r.number("width"))
            MapFile.unknown(r, &w)
            return river
        }
        landmarks = try o.optList("landmarks") { v, p in
            var l = try JSONFields(v, p)
            let mark = MapFile.Landmark(kind: try l.string("kind"), at: try l.point("at"), yaw: try l.number("yaw", default: 0))
            MapFile.unknown(l, &w)
            return mark
        }
        if let n = o.value("network") {
            var f = try JSONFields(n, o.at("network"))
            network = MapFile.Network(
                nodes: try f.list("nodes") { v, p in
                    var j = try JSONFields(v, p)
                    let node = MapFile.Node(id: try j.string("id"), at: try j.point("at"), height: try j.number("height"))
                    MapFile.unknown(j, &w)
                    return node
                },
                roads: try f.list("roads") { v, p in
                    var r = try JSONFields(v, p)
                    let road = MapFile.Road(name: try r.string("name"), kind: try r.string("kind"), from: try r.string("from"), to: try r.string("to"),
                                            points: try r.list("points", JSONValue.point3), surface: try r.optString("surface"))
                    MapFile.unknown(r, &w)
                    return road
                })
            MapFile.unknown(f, &w)
        }
        lumps = try o.optList("lumps") { v, p in
            var l = try JSONFields(v, p)
            let lump = MapFile.Lump(name: try l.string("name"), kind: try l.string("kind"), sha256: try l.string("sha256"), bytes: try l.integer("bytes"))
            MapFile.unknown(l, &w)
            return lump
        }
        villages = try o.optList("villages") { v, p in
            var f = try JSONFields(v, p)
            var village = MapFile.Village(name: try f.string("name"), kind: try f.string("kind"), centre: try f.point("centre"), radius: try f.number("radius"))
            if f.value("square") != nil { village.square = try f.number("square") }
            MapFile.unknown(f, &w)
            return village
        }
        followRegions = try o.bool("followRegions", default: false)
        regionsFollowGround = try o.bool("regionsFollowGround", default: false)
        tightestBend = o.value("tightestBend") == nil ? nil : try o.number("tightestBend")
        oneRoadBothWays = o.value("oneRoadBothWays") == nil ? nil : try o.bool("oneRoadBothWays", default: false)
        warnings = w
        MapFile.unknown(o, &warnings)
    }
}

extension MapFile.Route {
    public init(_ v: JSONValue, _ path: String, _ warnings: inout [MapIssue]) throws {
        var o = try JSONFields(v, path)
        id = try o.string("id")
        index = try o.optInteger("index")
        name = try o.string("name")
        blurb = try o.optString("blurb") ?? ""
        scenery = try o.strings("scenery")
        suits = try o.strings("suits")
        multiplayer = try o.bool("multiplayer", default: false)
        racing = try o.bool("racing", default: true)
        labels = try o.bool("labels", default: false)
        time = try MapTheme.allowed(&o, "time", TimeOfDay.init(rawValue:), "sunrise, day, sunset, night or any")
        weather = try MapTheme.allowed(&o, "weather", Weather.init(rawValue:), "clear, rain or any")
        points = try o.points("points")
        startAt = try o.number("startAt", default: 0)
        startHeight = try o.number("startHeight", default: 0)
        var w = warnings
        legs = try o.list("legs") { try MapFile.Leg($0, $1, &w) }
        forks = try o.optList("forks") { v, p in
            var f = try JSONFields(v, p)
            let fork = MapFile.Fork(start: try f.number("start"), end: try f.number("end"), points: try f.optPoints("points"),
                                    legs: try f.list("legs") { try MapFile.Leg($0, $1, &w) },
                                    name: try f.optString("name"), nodes: try f.strings("nodes"))
            MapFile.unknown(f, &w)
            return fork
        }
        wind = try o.optList("wind") { v, p in
            var f = try JSONFields(v, p)
            let zone = MapFile.Wind(start: try f.number("start"), end: try f.number("end"), speed: try f.number("speed"), from: try f.number("from"))
            MapFile.unknown(f, &w)
            return zone
        }
        streets = try o.optList("streets") { v, p in
            var f = try JSONFields(v, p)
            let street = MapFile.Street(start: try f.number("start"), name: try f.string("name"))
            MapFile.unknown(f, &w)
            return street
        }
        nodes = try o.strings("nodes")
        if let b = o.value("box") {
            var f = try JSONFields(b, o.at("box"))
            box = MapFile.Box(origin: try f.point("origin"), size: try f.number("size"))
            MapFile.unknown(f, &w)
        }
        city = try o.optString("city")
        warnings = w
        MapFile.unknown(o, &warnings)
    }
}

extension MapFile.Leg {
    public init(_ v: JSONValue, _ path: String, _ warnings: inout [MapIssue]) throws {
        var o = try JSONFields(v, path)
        length = try o.number("length")
        grade = try o.number("grade")
        name = try o.optString("name")
        kind = try o.optString("kind") ?? "road"
        MapFile.unknown(o, &warnings)
    }
}

// MARK: - Writing map.json

extension MapFile {
    /// The file as a JSON value; fields at their defaults are left out.
    public var json: JSONValue {
        var o = JSONObjectBuilder()
        o.set("format", .num(Double(format)))
        o.setList("requires", requires.map { .string($0) })
        o.set("id", id)
        o.set("name", name)
        if !blurb.isEmpty { o.set("blurb", blurb) }
        o.set("version", .num(Double(version)))
        o.set("created", created)
        var a = JSONObjectBuilder()
        a.set("name", author.name)
        a.set("key", author.key)
        o.set("author", a.value)
        o.set("license", license)
        o.set("credits", credits)
        o.set("world", world.json)
        o.set("routes", .array(routes.map(\.json)))
        return o.value
    }

    /// The canonical map.json bytes (RFC 8785): what goes in a package, and what the content hash is of.
    public var canonicalData: Data { json.canonicalData }
}

extension MapFile.World {
    public var json: JSONValue {
        var o = JSONObjectBuilder()
        o.set("box", .object(["origin": .pt(box.origin), "size": .num(box.size)]))
        if let geo { o.set("geo", .object(["origin": .pt(geo.origin)])) }
        if let t = terrain {
            var f = JSONObjectBuilder()
            if let g = t.grid {
                f.set("base", .object(["origin": .pt(g.origin), "cell": .num(g.cell), "low": .num(g.low), "high": .num(g.high)]))
            } else {
                f.set("base", t.base, default: 0)
            }
            f.setList("hills", t.hills.map { h in
                var b = JSONObjectBuilder()
                b.set("centre", .pt(h.centre))
                b.set("sigma", .pt(h.sigma))
                b.set("rotation", h.rotation, default: 0)
                b.set("height", .num(h.height))
                return b.value
            })
            f.setList("coasts", t.coasts.map(JSONValue.pts))
            f.setList("lakes", t.lakes.map { l in
                var b = JSONObjectBuilder()
                b.set("name", l.name)
                b.set("points", .pts(l.points))
                b.set("level", .num(l.level))
                if let bank = l.bank { b.set("bank", .num(bank)) }
                if let depth = l.depth { b.set("depth", .num(depth)) }
                b.set("shore", l.shore)
                return b.value
            })
            f.setList("islets", t.islets.map { i in
                var b = JSONObjectBuilder()
                b.set("at", .pt(i.at))
                b.set("radius", .num(i.radius))
                b.set("height", .num(i.height))
                if i.wooded { b.set("wooded", .bool(true)) }
                return b.value
            })
            f.setList("rocks", t.rocks.map { .object(["at": .pt($0.at), "radius": .num($0.radius), "height": .num($0.height), "seed": .num(Double($0.seed))]) })
            if let snowline = t.snowline { f.set("snowline", .num(snowline)) }
            if let r = t.roughness {
                var b = JSONObjectBuilder()
                b.set("seed", .num(Double(r.seed)))
                b.set("origin", .pt(r.origin))
                b.set("scale", r.scale, default: 1)
                f.set("roughness", b.value)
            }
            o.set("terrain", f.value)
        }
        o.setList("regions", regions.map { r in
            var b = JSONObjectBuilder()
            b.set("name", r.name)
            b.set("biome", r.biome)
            b.set("centre", .pt(r.centre))
            b.set("radius", .num(r.radius))
            b.set("flavour", r.flavour)
            return b.value
        })
        o.setList("rivers", rivers.map { r in
            var b = JSONObjectBuilder()
            b.set("name", r.name)
            b.set("points", .pts(r.points))
            b.set("width", .num(r.width))
            return b.value
        })
        o.setList("landmarks", landmarks.map { l in
            var b = JSONObjectBuilder()
            b.set("kind", l.kind)
            b.set("at", .pt(l.at))
            b.set("yaw", l.yaw, default: 0)
            return b.value
        })
        if let n = network {
            o.set("network", .object([
                "nodes": .array(n.nodes.map { .object(["id": .string($0.id), "at": .pt($0.at), "height": .num($0.height)]) }),
                "roads": .array(n.roads.map { r in
                    var b = JSONObjectBuilder()
                    b.set("name", r.name)
                    b.set("kind", r.kind)
                    b.set("from", r.from)
                    b.set("to", r.to)
                    b.set("points", .array(r.points.map(JSONValue.pt3)))
                    b.set("surface", r.surface)
                    return b.value
                }),
            ]))
        }
        o.setList("lumps", lumps.map { .object(["name": .string($0.name), "kind": .string($0.kind), "sha256": .string($0.sha256), "bytes": .num(Double($0.bytes))]) })
        o.setList("villages", villages.map { v in
            var b = JSONObjectBuilder()
            b.set("name", v.name)
            b.set("kind", v.kind)
            b.set("centre", .pt(v.centre))
            b.set("radius", .num(v.radius))
            if let square = v.square { b.set("square", .num(square)) }
            return b.value
        })
        if followRegions { o.set("followRegions", .bool(true)) }
        if regionsFollowGround { o.set("regionsFollowGround", .bool(true)) }
        if let tightestBend { o.set("tightestBend", .num(tightestBend)) }
        if let oneRoadBothWays { o.set("oneRoadBothWays", .bool(oneRoadBothWays)) }
        return o.value
    }
}

extension MapFile.Route {
    public var json: JSONValue {
        var o = JSONObjectBuilder()
        o.set("id", id)
        if let index { o.set("index", .num(Double(index))) }
        o.set("name", name)
        if !blurb.isEmpty { o.set("blurb", blurb) }
        o.setList("scenery", scenery.map { .string($0) })
        o.setList("suits", suits.map { .string($0) })
        if multiplayer { o.set("multiplayer", .bool(true)) }
        if !racing { o.set("racing", .bool(false)) }
        if labels { o.set("labels", .bool(true)) }
        if !time.isEmpty { o.set("time", time.count == 1 ? .string(time[0].rawValue) : .array(time.map { .string($0.rawValue) })) }
        if !weather.isEmpty { o.set("weather", weather.count == 1 ? .string(weather[0].rawValue) : .array(weather.map { .string($0.rawValue) })) }
        o.set("points", .pts(points))
        o.set("startAt", startAt, default: 0)
        o.set("startHeight", startHeight, default: 0)
        o.set("legs", .array(legs.map(\.json)))
        o.setList("forks", forks.map { f in
            var b = JSONObjectBuilder()
            b.set("start", .num(f.start))
            b.set("end", .num(f.end))
            b.setList("points", f.points.map(JSONValue.pt))
            b.set("legs", .array(f.legs.map(\.json)))
            b.set("name", f.name)
            b.setList("nodes", f.nodes.map { .string($0) })
            return b.value
        })
        o.setList("wind", wind.map { .object(["start": .num($0.start), "end": .num($0.end), "speed": .num($0.speed), "from": .num($0.from)]) })
        o.setList("streets", streets.map { .object(["start": .num($0.start), "name": .string($0.name)]) })
        o.setList("nodes", nodes.map { .string($0) })
        if let box { o.set("box", .object(["origin": .pt(box.origin), "size": .num(box.size)])) }
        o.set("city", city)
        return o.value
    }
}

extension MapFile.Leg {
    public var json: JSONValue {
        var o = JSONObjectBuilder()
        o.set("length", .num(length))
        o.set("grade", .num(grade))
        o.set("name", name)
        if kind != "road" { o.set("kind", kind) }
        return o.value
    }
}

// MARK: - Codable

/// Through JSONEncoder/JSONDecoder, for convenience; packages always use `canonicalData`, and the reader's
/// warnings are dropped here.
extension MapFile: Codable {
    public init(from decoder: Decoder) throws {
        var w: [MapIssue] = []
        try self.init(json: try JSONValue(from: decoder), warnings: &w)
    }

    public func encode(to encoder: Encoder) throws { try json.encode(to: encoder) }
}
