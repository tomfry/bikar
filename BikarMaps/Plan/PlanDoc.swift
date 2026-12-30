import Foundation
import CoreGraphics
import simd
import BikarCore

/// What Plan draws, read leniently from the map's files (map.json, props.json, theme.json): a half-made map still shows
/// everything that's readable. Positions are the map's metres (x east, y south); indexes are the items' places in
/// their files' lists, so an edit goes straight back to the same element.
struct PlanDoc: Sendable {
    struct Box: Sendable, Equatable {
        var origin: SIMD2<Double>
        var size: Double
        var centre: SIMD2<Double> { origin + SIMD2(size, size) / 2 }
    }
    struct Region: Sendable, Equatable {
        var name: String
        var biome: String
        var centre: SIMD2<Double>
        var radius: Double
        var flavour: String?
    }
    struct Hill: Sendable, Equatable {
        var centre: SIMD2<Double>
        var sigma: SIMD2<Double>
        var rotation: Double
        var height: Double
    }
    struct Lake: Sendable, Equatable {
        var name: String?
        var points: [SIMD2<Double>]
        var level: Double
    }
    struct River: Sendable, Equatable {
        var name: String?
        var points: [SIMD2<Double>]
        var width: Double
    }
    struct Village: Sendable, Equatable {
        var name: String
        var kind: String
        var centre: SIMD2<Double>
        var radius: Double
        var square: Double?
    }
    struct Fork: Sendable, Equatable {
        var start: Double
        var end: Double
        var points: [SIMD2<Double>]
        var legs: [PlanLeg]
        var name: String?
    }
    struct Route: Sendable, Equatable {
        var id: String
        var name: String
        var points: [SIMD2<Double>]
        var startAt: Double
        var startHeight: Double
        var legs: [PlanLeg]
        var forks: [Fork]
    }
    struct Placement: Sendable, Equatable {
        enum Thing: Sendable, Equatable { case model(String), scene(String), billboard }
        enum Place: Sendable, Equatable {
            case at(SIMD2<Double>)
            case along(route: String, from: Double, to: Double, every: Double?, side: String, offset: Double, bend: Bool)
            case scatter(centre: SIMD2<Double>, radius: Double, count: Int)
            case unreadable
        }
        /// What it's for: most are plain; the scenery a map made from OpenStreetMap places by the thousand (trees, its
        /// squares of buildings and side roads, and the clearings that keep Bikar's own trees off them) is drawn quietly.
        enum Kind: Sendable, Equatable { case plain, tree, clearing, osmBuildings, osmRoads }
        var thing: Thing
        var place: Place
        var yaw: Double
        var scale: Double
        var clear: Double
        var kind: Kind = .plain

        /// Placed by the thousand: shown with Show › Trees and OpenStreetMap Scenery.
        var isScenery: Bool { kind != .plain }

        static let trees: Set<String> = ["pine", "pine-snow", "fir", "broadleaf-tree", "autumn-tree", "birch", "poplar", "willow", "olive",
                                         "cypress", "palm", "cactus", "dead-tree", "bush", "fern", "reeds"]
        static func kind(of thing: Thing) -> Kind {
            guard case .model(let n) = thing else { return .plain }
            if n == "osm-clear" { return .clearing }
            if n.hasPrefix("osm-roads") { return .osmRoads }
            if n.hasPrefix("osm-") { return .osmBuildings }
            if n.hasPrefix("base:"), trees.contains(String(n.dropFirst(5))) { return .tree }
            return .plain
        }

        var title: String {
            switch thing {
            case .model(let n): n
            case .scene(let n): "scene " + n
            case .billboard: "billboard"
            }
        }
        var at: SIMD2<Double>? { if case .at(let p) = place { p } else { nil } }
    }
    struct Zone: Sendable, Equatable {
        var route: String
        var from: Double
        var to: Double
        var blend: Double
        /// The colour the zone is drawn in on the map: its fog's, its sky's horizon, its ground's or its water's.
        var colour: UInt32?
        var indoors: Bool
        var gate: Bool
        /// What it changes, in words ("sky, fog, road").
        var changes: [String]
    }
    struct Landmark: Sendable, Equatable {
        var kind: String
        var at: SIMD2<Double>
    }

    var box = Box(origin: SIMD2(-1000, -1000), size: 2000)
    var geo: SIMD2<Double>?
    var regions: [Region] = []
    var hills: [Hill] = []
    var lakes: [Lake] = []
    var coasts: [[SIMD2<Double>]] = []
    var rivers: [River] = []
    var villages: [Village] = []
    /// The road network's roads, flat, for drawing, and the box round each (metres).
    var roads: [[SIMD2<Double>]] = []
    var roadBounds: [CGRect] = []
    var landmarks: [Landmark] = []
    var routes: [Route] = []
    var placements: [Placement] = []
    var zones: [Zone] = []
    /// The drawn map's picture (chart.json's `picture`) and the height grid, when the map has them.
    var chartPicture: String?
    var heightGrid: MapFile.TerrainBase?

    func route(_ id: String?) -> Route? { routes.first { $0.id == id } }
    func routeIndex(_ id: String?) -> Int? { routes.firstIndex { $0.id == id } }

    /// Every point the map has, for fitting it to the window.
    var extent: (lo: SIMD2<Double>, hi: SIMD2<Double>) {
        let all = routes.flatMap(\.points)
        guard let first = all.first else { return (box.origin, box.origin + SIMD2(box.size, box.size)) }
        var lo = first, hi = first
        for p in all { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return (lo, hi)
    }
}

// MARK: - Reading

extension PlanDoc {
    static func read(map: JSONValue?, props: JSONValue?, theme: JSONValue?, chart: JSONValue?) -> PlanDoc {
        var d = PlanDoc()
        if let map { d.readMap(map) }
        if let props { d.placements = (props[plan: "props"]?.planArray ?? []).map(Self.placement) }
        if let theme { d.zones = (theme[plan: "zones"]?.planArray ?? []).compactMap(Self.zone) }
        if let pic = chart?[plan: "picture"]?.planString { d.chartPicture = pic }
        return d
    }

    private mutating func readMap(_ m: JSONValue) {
        let w = m[plan: "world"] ?? .object([:])
        if let o = w[plan: "box", "origin"]?.planPoint, let s = w[plan: "box", "size"]?.planNumber, s > 0 {
            box = Box(origin: o, size: s)
        }
        geo = w[plan: "geo", "origin"]?.planPoint
        regions = (w[plan: "regions"]?.planArray ?? []).map { r in
            Region(name: r[plan: "name"]?.planString ?? "", biome: r[plan: "biome"]?.planString ?? "village",
                   centre: r[plan: "centre"]?.planPoint ?? .zero, radius: r[plan: "radius"]?.planNumber ?? 0,
                   flavour: r[plan: "flavour"]?.planString)
        }
        let t = w[plan: "terrain"] ?? .object([:])
        hills = (t[plan: "hills"]?.planArray ?? []).map { h in
            Hill(centre: h[plan: "centre"]?.planPoint ?? .zero, sigma: h[plan: "sigma"]?.planPoint ?? SIMD2(100, 100),
                 rotation: h[plan: "rotation"]?.planNumber ?? 0, height: h[plan: "height"]?.planNumber ?? 0)
        }
        lakes = (t[plan: "lakes"]?.planArray ?? []).map { l in
            Lake(name: l[plan: "name"]?.planString, points: l[plan: "points"]?.planPoints ?? [], level: l[plan: "level"]?.planNumber ?? 0)
        }
        coasts = (t[plan: "coasts"]?.planArray ?? []).map(\.planPoints)
        if case .object = t[plan: "base"] ?? .null,
           let o = t[plan: "base", "origin"]?.planPoint, let c = t[plan: "base", "cell"]?.planNumber,
           let lo = t[plan: "base", "low"]?.planNumber, let hi = t[plan: "base", "high"]?.planNumber {
            heightGrid = MapFile.TerrainBase(origin: o, cell: c, low: lo, high: hi)
        }
        rivers = (w[plan: "rivers"]?.planArray ?? []).map { r in
            River(name: r[plan: "name"]?.planString, points: r[plan: "points"]?.planPoints ?? [], width: r[plan: "width"]?.planNumber ?? 10)
        }
        villages = (w[plan: "villages"]?.planArray ?? []).map { v in
            Village(name: v[plan: "name"]?.planString ?? "", kind: v[plan: "kind"]?.planString ?? "market",
                    centre: v[plan: "centre"]?.planPoint ?? .zero, radius: v[plan: "radius"]?.planNumber ?? 100,
                    square: v[plan: "square"]?.planNumber)
        }
        roads = (w[plan: "network", "roads"]?.planArray ?? []).map { r in
            (r[plan: "points"]?.planArray ?? []).compactMap(\.planPoint)
        }
        roadBounds = roads.map { r in
            guard let f = r.first else { return .null }
            var lo = f, hi = f
            for p in r { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
        }
        landmarks = (w[plan: "landmarks"]?.planArray ?? []).compactMap { l in
            guard let k = l[plan: "kind"]?.planString, let at = l[plan: "at"]?.planPoint else { return nil }
            return Landmark(kind: k, at: at)
        }
        routes = (m[plan: "routes"]?.planArray ?? []).enumerated().map { i, r in
            Route(id: r[plan: "id"]?.planString ?? "route-\(i + 1)", name: r[plan: "name"]?.planString ?? "",
                  points: r[plan: "points"]?.planPoints ?? [], startAt: r[plan: "startAt"]?.planNumber ?? 0,
                  startHeight: r[plan: "startHeight"]?.planNumber ?? 0, legs: Self.legs(r[plan: "legs"]),
                  forks: (r[plan: "forks"]?.planArray ?? []).map { f in
                      Fork(start: f[plan: "start"]?.planNumber ?? 0, end: f[plan: "end"]?.planNumber ?? 0,
                           points: f[plan: "points"]?.planPoints ?? [], legs: Self.legs(f[plan: "legs"]), name: f[plan: "name"]?.planString)
                  })
        }
    }

    static func legs(_ v: JSONValue?) -> [PlanLeg] {
        (v?.planArray ?? []).map { l in
            PlanLeg(length: l[plan: "length"]?.planNumber ?? 0, grade: l[plan: "grade"]?.planNumber ?? 0,
                    name: l[plan: "name"]?.planString, kind: l[plan: "kind"]?.planString ?? "road")
        }
    }

    static func placement(_ v: JSONValue) -> Placement {
        let thing: Placement.Thing
        if let m = v[plan: "model"]?.planString { thing = .model(m) }
        else if let s = v[plan: "scene"]?.planString { thing = .scene(s) }
        else { thing = .billboard }
        var place = Placement.Place.unreadable
        if let p = v[plan: "at"]?.planPoint {
            place = .at(p)
        } else if let a = v[plan: "along"], let r = a[plan: "route"]?.planString {
            place = .along(route: r, from: a[plan: "from"]?.planNumber ?? 0, to: a[plan: "to"]?.planNumber ?? 1,
                           every: a[plan: "every"]?.planNumber, side: a[plan: "side"]?.planString ?? "right",
                           offset: a[plan: "offset"]?.planNumber ?? 7, bend: a[plan: "bend"]?.planBool ?? false)
        } else if let s = v[plan: "scatter"], let c = s[plan: "centre"]?.planPoint {
            place = .scatter(centre: c, radius: s[plan: "radius"]?.planNumber ?? 100, count: Int(clamped: s[plan: "count"]?.planNumber ?? 0))
        }
        return Placement(thing: thing, place: place, yaw: v[plan: "yaw"]?.planNumber ?? 0, scale: v[plan: "scale"]?.planNumber ?? 1,
                         clear: v[plan: "clear"]?.planNumber ?? 0, kind: Placement.kind(of: thing))
    }

    static func zone(_ v: JSONValue) -> Zone? {
        guard let r = v[plan: "route"]?.planString else { return nil }
        let colourOf: (PlanStep, PlanStep) -> UInt32? = { a, b in v[plan: a, b]?.planString.flatMap(MapColour.parse) }
        let colour = colourOf("fog", "color") ?? colourOf("sky", "horizon") ?? colourOf("water", "color")
            ?? colourOf("ground", "color") ?? colourOf("road", "color") ?? v[plan: "indoors", "light"]?.planString.flatMap(MapColour.parse)
        let looks = ["sky", "sun", "ambient", "fog", "ground", "road", "water", "music"].filter { v[plan: .key($0)] != nil }
        return Zone(route: r, from: v[plan: "from"]?.planNumber ?? 0, to: v[plan: "to"]?.planNumber ?? 1,
                    blend: v[plan: "blend"]?.planNumber ?? 40, colour: colour, indoors: v[plan: "indoors"] != nil,
                    gate: v[plan: "gate"] != nil, changes: looks)
    }
}
