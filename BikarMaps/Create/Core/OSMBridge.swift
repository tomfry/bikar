import Foundation
import simd
import BikarCore

/// The map maker's door to OpenStreetMap: Create/OSM's Overpass client for the roads, and its scenery, turned into the
/// maker's own shapes (`RoadWay`, `SceneryResult`).
struct OSMBridge: MapMakerOSM {
    /// Where OpenStreetMap's answers are kept (`<cache>/osm`).
    var cache: URL?
    private let age = OSMAge()
    var dataDate: Date? { age.oldest }

    init(cache: URL?) { self.cache = cache }

    /// The layers the wizard offers: id, title and what each brings in.
    static let layers: [(id: String, title: String, detail: String)] = OSMScenery.Layer.allCases.map { ($0.rawValue, $0.title, $0.detail) }

    private var osmCache: URL? { cache?.appendingPathComponent("osm", isDirectory: true) }

    func roads(south: Double, west: Double, north: Double, east: Double, frame: GeoFrame) async throws -> [RoadWay] {
        let ways = try await OverpassClient(cache: osmCache, age: age).highways(south: south, west: west, north: north, east: east)
        return ways.compactMap { w in
            guard w.geometry.count >= 2 else { return nil }
            return RoadWay(id: w.id, tags: w.tags, nodes: w.nodes.count == w.geometry.count ? w.nodes : [],
                           points: w.geometry.map { frame.metres(lat: $0.x, lon: $0.y) })
        }
    }

    func scenery(_ r: SceneryRequest, progress: @escaping MapMaker.Progress) async throws -> SceneryResult {
        var warnings: [MapIssue] = []
        let world = try MapFile.World(.object(["box": .object(["origin": .pt(r.box.origin), "size": .number(r.box.size)])]), "world", &warnings)
        let ground = r.ground
        let req = OSMScenery.Request(name: r.name, routeNames: r.routeNames, geo: r.geo, box: world.box, routes: r.routes,
                                     layers: Set(r.layers.compactMap(OSMScenery.Layer.init(rawValue:))),
                                     ground: { ground($0) }, cache: osmCache, age: age, worldOrigin: r.worldOrigin)
        let s = try await OSMScenery.make(req, progress: progress)
        var out = SceneryResult()
        out.files = s.files
        out.lakes = s.lakes.map { l in
            var o: [String: JSONValue] = ["points": .pts(l.points.map(MapMaker.tidy)), "level": .number((l.level * 100).rounded() / 100)]
            if let n = l.name { o["name"] = .string(n) }
            if let b = l.bank { o["bank"] = .number(b) }
            if let d = l.depth { o["depth"] = .number(d) }
            if let c = l.shore { o["shore"] = .string(c) }
            return .object(o)
        }
        out.coasts = s.coasts
        out.rivers = s.rivers.map { v in
            var o: [String: JSONValue] = ["points": .pts(v.points.map(MapMaker.tidy)), "width": .number(v.width)]
            if let n = v.name { o["name"] = .string(n) }
            return .object(o)
        }
        out.regions = s.regions.map { MapMaker.Region(name: $0.name, biome: $0.biome, centre: $0.centre, radius: $0.radius, flavour: $0.flavour) }
        out.villages = s.villages.map { v in
            var o: [String: JSONValue] = ["name": .string(v.name), "kind": .string(v.kind), "centre": .pt(MapMaker.tidy(v.centre)), "radius": .number(v.radius)]
            if let sq = v.square { o["square"] = .number(sq) }
            return .object(o)
        }
        out.followRegions = s.followRegions
        out.credit = s.credit
        out.notes = s.notes
        return out
    }
}
