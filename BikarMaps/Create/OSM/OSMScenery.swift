import BikarCore
import Foundation
import simd

/// OpenStreetMap into a map's scenery (Foundation only: the app and `bikar map from-gpx` share it).
///
/// Given where the map is on the Earth (`world.geo`), its box and its routes' drawn roads, `make` fetches the map's
/// OpenStreetMap data (`OverpassClient`) and turns it into the map's own files and world, all within the map format's
/// limits (AGENTS.md):
/// - **buildings**: every building near the roads, extruded from its footprint to its height (its tags, or a guess by
///   its kind), with simple roofs, as one model per 350 m square of the ride's world (`models/osm-<i>-<j>.obj`), each
///   building a `stand-<n>` part on its own ground, with a lighter `.far.obj`;
/// - **roads**: the side roads, lanes and paths as `drape` ribbons (never the ride's own road), the car parks beside them with
///   cars standing in them (`OSMParking`), and the walls and hedges by the road (`OSMBarriers`);
/// - **trees**: Bikar's own trees (`base:`) in the woods, parks and orchards, along tree rows and where single trees are
///   mapped (props.json);
/// - **water**: lakes (`world.terrain.lakes`, kept off the roads) and the sea's coasts (`world.terrain.coasts`);
/// - **land use**: the country as regions and biomes (`world.regions`);
/// - **places**: towns and villages (`world.villages`);
/// - **chart**: the drawn map (`chart.png` and `chart.json`).
enum OSMScenery {
    /// What can be brought in, each a choice in the new-map wizard.
    enum Layer: String, CaseIterable, Sendable, Hashable {
        case buildings, roads, trees, water, landuse, places, chart

        var title: String {
            switch self {
            case .buildings: "Buildings"
            case .roads: "Side roads, car parks and walls"
            case .trees: "Trees and woods"
            case .water: "Lakes and the sea"
            case .landuse: "Country (fields, woods, towns)"
            case .places: "Town and village names"
            case .chart: "Drawn map"
            }
        }

        var detail: String {
            switch self {
            case .buildings: "Every building near the route, at its real height, with simple roofs."
            case .roads: "The roads, lanes and paths that meet the route, its car parks and lay-bys, and the walls and hedges beside it."
            case .trees: "Trees in the woods and parks, along tree rows and where single trees are mapped."
            case .water: "Lakes and ponds near the route, and the coast where it reaches the sea."
            case .landuse: "Woods, farmland, towns and moors set the country the route runs through."
            case .places: "The towns and villages the route passes, named on the map."
            case .chart: "A map of the area (roads, water, woods and buildings) for the map table and the map's card."
            }
        }
    }

    struct Request: Sendable {
        /// The map's name, for the drawn map's title.
        var name: String
        /// The routes' names, in the order of `routes`.
        var routeNames: [String] = []
        /// world.geo.origin: [latitude, longitude].
        var geo: SIMD2<Double>
        /// world.box (metres, x east, y south).
        var box: MapFile.Box
        /// Each route's drawn road, dense and closed, in the map's metres. The first route's sets the ride's world grid
        /// the building squares are laid on, unless `worldOrigin` says it.
        var routes: [[SIMD2<Double>]]
        var layers: Set<Layer> = Set(Layer.allCases)
        /// The ground's height (metres above the sea) at a map point; nil where it isn't known.
        var ground: @Sendable (SIMD2<Double>) -> Double? = { _ in nil }
        /// Where Overpass replies are cached.
        var cache: URL?
        /// Notes how old the data used is.
        var age: OSMAge? = nil
        /// The map point at the ride's world (0, 0) for the first route (box.origin + the mean of its drawn road's
        /// points × box.size, as `RouteMap.build` centres it); nil: the mean of `routes[0]`.
        var worldOrigin: SIMD2<Double>? = nil
        /// The most square models to write (the map may hold 128 in all).
        var maxModels = 100
        /// How far from the roads buildings, side roads and trees are brought in (metres).
        var reach: Double = 260
    }

    struct Result: Sendable {
        /// models/osm-*.obj (and their .far.obj), props.json, materials.json, chart.json, chart.png.
        var files: [String: Data] = [:]
        var lakes: [MapFile.Lake] = []
        var coasts: [[SIMD2<Double>]] = []
        /// The engine draws only the first river; empty unless one suits it.
        var rivers: [MapFile.River] = []
        var regions: [MapFile.Region] = []
        var villages: [MapFile.Village] = []
        /// Whether the regions came from land use (world.followRegions should be set).
        var followRegions = false
        /// The data's credit, for map.json's credits.
        var credit = OSMScenery.credit
        /// What was brought in, a line each ("412 buildings in 18 squares"), for the wizard's summary.
        var notes: [String] = []
    }

    /// map.json's parts, made the way map.json is read (their memberwise initialisers are BikarCore's own).
    enum Parts {
        static func lake(name: String?, points: [P2], level: Double, bank: Double? = nil, depth: Double? = nil) -> MapFile.Lake? {
            var o: [String: JSONValue] = ["points": .pts(points), "level": .number(level)]
            if let name { o["name"] = .string(name) }
            if let bank { o["bank"] = .number(bank) }
            if let depth { o["depth"] = .number(depth) }
            return world(["terrain": .object(["lakes": .array([.object(o)])])])?.terrain?.lakes.first
        }

        static func river(name: String?, points: [P2], width: Double) -> MapFile.River? {
            var o: [String: JSONValue] = ["points": .pts(points), "width": .number(width)]
            if let name { o["name"] = .string(name) }
            return world(["rivers": .array([.object(o)])])?.rivers.first
        }

        static func region(name: String, biome: String, centre: P2, radius: Double, flavour: String?) -> MapFile.Region? {
            var o: [String: JSONValue] = ["name": .string(name), "biome": .string(biome), "centre": .pt(centre), "radius": .number(radius)]
            if let flavour { o["flavour"] = .string(flavour) }
            return world(["regions": .array([.object(o)])])?.regions.first
        }

        static func village(name: String, kind: String, centre: P2, radius: Double) -> MapFile.Village? {
            world(["villages": .array([.object(["name": .string(name), "kind": .string(kind), "centre": .pt(centre), "radius": .number(radius)])])])?.villages.first
        }

        private static func world(_ fields: [String: JSONValue]) -> MapFile.World? {
            var f = fields
            f["box"] = .object(["origin": .pt(.zero), "size": .number(1000)])
            var warnings: [MapIssue] = []
            return try? MapFile.World(.object(f), "world", &warnings)
        }
    }

    static let credit = "Map data © OpenStreetMap contributors (ODbL)."
    static let license = "ODbL-1.0"

    /// The scenery for a new map. Calls `progress` with how far along it is (0–1) and what it's doing; honours the
    /// task's cancellation.
    static func make(_ r: Request, progress: @escaping @Sendable (Double, String) -> Void = { _, _ in }) async throws -> Result {
        try await OSMBuild(request: r, progress: progress).run()
    }

    /// The scenery from Overpass replies already in hand (`near`: the `around` replies along the routes; `cover`: the
    /// box's), without asking the servers: for tests, and for data fetched another way.
    static func make(_ r: Request, near: OSMData, cover: OSMData) throws -> Result {
        let b = OSMBuild(request: r) { _, _ in }
        return try b.build(OSMFetcher(client: OverpassClient(cache: nil), geo: OSMGeo(origin: r.geo)).world(near: near, cover: cover))
    }
}
