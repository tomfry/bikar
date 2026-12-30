import Foundation
import simd

/// A map's OpenStreetMap data in its own metres: what `OSMBuild` makes the scenery from. Fetched in two parts: what's
/// near the routes (buildings, every road and path, single trees and tree rows), by `around` queries along each route,
/// and what covers the map's box (land use, woods, water, the coast, the main roads, railways and places), in tiles.
struct OSMWorld: Sendable {
    struct Building: Sendable {
        var id: Int64
        var ring: [P2]
        var tags: [String: String]
    }

    struct Line: Sendable {
        var id: Int64
        var kind: String
        var pts: [P2]
        var tags: [String: String]
        var name: String? { tags["name"] }
    }

    enum AreaKind: String, Sendable, CaseIterable {
        case wood, scrub, heath, park, grass, meadow, farmland, orchard, vineyard, allotments, cemetery
        case residential, commercial, industrial
        case water, wetland, beach, rock, glacier
    }

    struct Area: Sendable {
        var id: Int64
        var kind: AreaKind
        /// Outer rings, each anticlockwise on a north-up map, and the holes in them.
        var outers: [[P2]]
        var holes: [[P2]]
        var tags: [String: String]
        /// Its bounds.
        let lo: P2, hi: P2
        let area: Double

        init(id: Int64, kind: AreaKind, outers: [[P2]], holes: [[P2]], tags: [String: String]) {
            self.id = id
            self.kind = kind
            self.outers = outers
            self.holes = holes
            self.tags = tags
            (lo, hi) = Geo2.bounds(outers.flatMap { $0 })
            area = outers.reduce(0) { $0 + Geo2.area($1) } - holes.reduce(0) { $0 + Geo2.area($1) }
        }

        func contains(_ p: P2) -> Bool {
            guard p.x >= lo.x, p.x <= hi.x, p.y >= lo.y, p.y <= hi.y else { return false }
            return outers.contains { Geo2.contains($0, p) } && !holes.contains { Geo2.contains($0, p) }
        }
    }

    struct Place: Sendable {
        var name: String
        var kind: String
        var at: P2
        var population: Int?
    }

    struct Tree: Sendable {
        var at: P2
        var tags: [String: String]
    }

    var buildings: [Building] = []
    /// Roads and paths near the routes (every kind).
    var highways: [Line] = []
    /// The main roads over the whole box (for the drawn map).
    var mainRoads: [Line] = []
    var railways: [Line] = []
    var waterways: [Line] = []
    var areas: [Area] = []
    /// The sea's coastline, as OpenStreetMap draws it (land on its left), joined into chains.
    var coastline: [[P2]] = []
    var trees: [Tree] = []
    var treeRows: [Line] = []
    /// Car parks and lay-bys on the ground near the routes, and walls and hedges.
    var parking: [Building] = []
    var barriers: [Line] = []
    var places: [Place] = []

    static func areaKind(_ t: [String: String]) -> AreaKind? {
        switch t["natural"] {
        case "wood": return .wood
        case "scrub": return .scrub
        case "heath", "grassland", "fell", "moor": return .heath
        case "water": return .water
        case "wetland": return .wetland
        case "beach", "sand", "shingle": return .beach
        case "bare_rock", "scree", "rock": return .rock
        case "glacier": return .glacier
        default: break
        }
        switch t["landuse"] {
        case "forest": return .wood
        case "farmland", "farmyard", "greenhouse_horticulture", "plant_nursery": return .farmland
        case "orchard": return .orchard
        case "vineyard": return .vineyard
        case "meadow", "grass", "greenfield", "village_green": return .meadow
        case "allotments": return .allotments
        case "cemetery": return .cemetery
        case "recreation_ground": return .park
        case "residential": return .residential
        case "commercial", "retail": return .commercial
        case "industrial", "railway", "construction", "brownfield", "quarry", "military", "garages", "depot": return .industrial
        case "reservoir", "basin": return .water
        default: break
        }
        switch t["leisure"] {
        case "park", "garden", "common", "recreation_ground", "playground": return .park
        case "golf_course", "pitch", "sports_centre": return .grass
        default: break
        }
        if t["waterway"] == "riverbank" { return .water }
        if t["amenity"] == "grave_yard" { return .cemetery }
        return nil
    }
}

/// Fetching a map's data and reading it into its metres.
struct OSMFetcher: Sendable {
    var client: OverpassClient
    var geo: OSMGeo

    /// The routes' lines as Overpass `around` filters, each piece of route no more than about `chunk` metres long and
    /// a hundred points, simplified to 20 m.
    func aroundFilters(_ routes: [[P2]], radius: Double, chunk: Double = 6000) -> [String] {
        var out: [String] = []
        for route in routes where route.count >= 2 {
            let line = Geo2.simplify(route, tolerance: 20)
            var piece: [P2] = [line[0]]
            var length = 0.0
            func flush() {
                guard piece.count >= 2 else { return }
                let coords = piece.map { geo.latLon($0) }.map { String(format: "%.6f,%.6f", $0.x, $0.y) }.joined(separator: ",")
                out.append("around:\(Int(radius.rounded())),\(coords)")
            }
            for p in line.dropFirst() {
                length += simd_distance(piece.last!, p)
                piece.append(p)
                if length >= chunk || piece.count >= 100 {
                    flush()
                    piece = [p]
                    length = 0
                }
            }
            flush()
        }
        return out
    }

    /// Everything near the routes: buildings, roads and paths (and the car parks, walls and hedges beside them), single
    /// trees and tree rows.
    func near(_ routes: [[P2]], radius: Double, buildings: Bool, roads: Bool, trees: Bool,
              progress: @Sendable (Double) -> Void) async throws -> OSMData {
        var data = OSMData()
        let filters = aroundFilters(routes, radius: radius, chunk: 4000)
        for (i, f) in filters.enumerated() {
            var parts: [String] = []
            if buildings {
                parts.append("way[\"building\"](\(f));")
                parts.append("relation[\"building\"][\"type\"=\"multipolygon\"](\(f));")
            }
            if roads {
                parts.append("way[\"highway\"](\(f));")
                parts.append("way[\"amenity\"=\"parking\"](\(f));")
                parts.append("way[\"barrier\"~\"^(wall|hedge|retaining_wall|city_wall)$\"](\(f));")
            }
            if trees {
                parts.append("node[\"natural\"=\"tree\"](\(f));")
                parts.append("way[\"natural\"=\"tree_row\"](\(f));")
            }
            guard !parts.isEmpty else { break }
            let ql = "[out:json][timeout:180];\n(\n  " + parts.joined(separator: "\n  ") + "\n);\nout geom qt;"
            // Nearly every stretch of a route is on a road, so a second server is asked about one that seems not to be.
            data.merge(try await client.fetch(ql, mustHave: roads ? "\"way\"" : nil))
            progress(Double(i + 1) / Double(filters.count))
        }
        return data
    }

    /// What covers the map: land use, woods, water, the coast, the main roads, railways and places. A box over about
    /// 14 km a side has its land use fetched only within 1.5 km of the routes (the rest of it is the drawn map's
    /// main roads, coast and places).
    func cover(box: (lo: P2, hi: P2), routes: [[P2]], progress: @Sendable (Double) -> Void) async throws -> OSMData {
        var data = OSMData()
        let nw = geo.latLon(box.lo), se = geo.latLon(box.hi)
        let s = se.x, w = nw.y, n = nw.x, e = se.y
        let landuse = "landuse~\"^(forest|farmland|farmyard|orchard|vineyard|meadow|grass|greenfield|village_green|allotments|cemetery|recreation_ground|residential|commercial|retail|industrial|railway|construction|brownfield|quarry|military|reservoir|basin)$\""
        let natural = "natural~\"^(wood|water|scrub|heath|grassland|fell|moor|wetland|beach|sand|shingle|bare_rock|scree|glacier)$\""
        let leisure = "leisure~\"^(park|garden|common|recreation_ground|golf_course|pitch)$\""
        func query(_ parts: [String]) -> String { "[out:json][timeout:180];\n(\n  " + parts.joined(separator: "\n  ") + "\n);\nout geom qt;" }
        func ways(_ f: String) -> [String] {
            ["way[\(landuse)](\(f));", "way[\(natural)](\(f));", "way[\(leisure)](\(f));",
             "way[\"waterway\"~\"^(river|canal|stream|riverbank)$\"](\(f));"]
        }
        func relations(_ f: String) -> [String] {
            ["relation[\(landuse)][\"type\"=\"multipolygon\"](\(f));", "relation[\(natural)][\"type\"=\"multipolygon\"](\(f));",
             "relation[\(leisure)][\"type\"=\"multipolygon\"](\(f));"]
        }
        // Small queries the busy public servers can answer: the land use's ways in tiles of about 4 km (near the routes,
        // on a wide map), its multipolygons in one go (each whole, wherever it reaches), then the lines and places.
        let wide = max(box.hi.x - box.lo.x, box.hi.y - box.lo.y) > 14_000
        var queries: [String] = []
        if wide {
            for f in aroundFilters(routes, radius: 1500, chunk: 4000) { queries.append(query(ways(f))) }
            for f in aroundFilters(routes, radius: 1500, chunk: 12_000) { queries.append(query(relations(f))) }
        } else {
            for (ts, tw, tn, te) in OverpassClient.tiles(south: s, west: w, north: n, east: e, most: 0.05) {
                queries.append(query(ways(OverpassClient.bbox(ts, tw, tn, te))))
            }
            queries.append(query(relations(OverpassClient.bbox(s, w, n, e))))
        }
        for (ts, tw, tn, te) in OverpassClient.tiles(south: s, west: w, north: n, east: e, most: wide ? 0.12 : 0.08) {
            let b = OverpassClient.bbox(ts, tw, tn, te)
            queries.append(query(["way[\"natural\"=\"coastline\"](\(b));",
                                  "way[\"highway\"~\"^(motorway|motorway_link|trunk|trunk_link|primary|primary_link|secondary|secondary_link\(wide ? "" : "|tertiary|tertiary_link"))$\"](\(b));",
                                  "way[\"railway\"~\"^(rail|light_rail|narrow_gauge)$\"][\"service\"!~\".\"](\(b));",
                                  "node[\"place\"~\"^(city|town|village|hamlet|suburb|quarter)$\"](\(b));"]))
        }
        for (i, q) in queries.enumerated() {
            data.merge(try await client.fetch(q))
            progress(Double(i + 1) / Double(queries.count))
        }
        return data
    }

    /// The replies read into the map's metres.
    func world(near: OSMData, cover: OSMData) -> OSMWorld {
        var w = OSMWorld()
        func m(_ g: [SIMD2<Double>]) -> [P2] { g.map { geo.metres($0) } }
        for way in near.ways {
            let t = way.tags
            if t["building"] != nil, t["building"] != "no", way.closed {
                w.buildings.append(.init(id: way.id, ring: Geo2.anticlockwise(m(way.geometry)), tags: t))
            } else if let kind = t["highway"], way.geometry.count >= 2 {
                w.highways.append(.init(id: way.id, kind: kind, pts: m(way.geometry), tags: t))
            } else if t["natural"] == "tree_row", way.geometry.count >= 2 {
                w.treeRows.append(.init(id: way.id, kind: "tree_row", pts: m(way.geometry), tags: t))
            } else if OSMParking.isCarPark(t), way.closed {
                w.parking.append(.init(id: way.id, ring: Geo2.anticlockwise(m(way.geometry)), tags: t))
            } else if OSMBarriers.isBarrier(t), way.geometry.count >= 2 {
                w.barriers.append(.init(id: way.id, kind: t["barrier"]!, pts: m(way.geometry), tags: t))
            }
        }
        for rel in near.relations where rel.tags["building"] != nil {
            for ring in Geo2.rings(rel.members.filter { $0.role == "outer" && $0.type == "way" }.map { m($0.geometry) }) {
                var tags = rel.tags
                tags.removeValue(forKey: "type")
                w.buildings.append(.init(id: rel.id, ring: Geo2.anticlockwise(ring), tags: tags))
            }
        }
        for node in near.nodes where node.tags["natural"] == "tree" {
            w.trees.append(.init(at: geo.metres(node.at), tags: node.tags))
        }
        var coast: [[P2]] = []
        var coastIDs: [(first: Int64, last: Int64, pts: [P2])] = []
        for way in cover.ways {
            let t = way.tags
            if t["natural"] == "coastline", way.geometry.count >= 2 {
                coastIDs.append((way.nodes.first ?? 0, way.nodes.last ?? 0, m(way.geometry)))
                continue
            }
            if let kind = t["highway"], way.geometry.count >= 2 {
                w.mainRoads.append(.init(id: way.id, kind: kind, pts: m(way.geometry), tags: t))
                continue
            }
            if let kind = t["railway"], way.geometry.count >= 2, t["tunnel"] == nil {
                w.railways.append(.init(id: way.id, kind: kind, pts: m(way.geometry), tags: t))
                continue
            }
            if let kind = t["waterway"], kind != "riverbank", way.geometry.count >= 2 {
                w.waterways.append(.init(id: way.id, kind: kind, pts: m(way.geometry), tags: t))
                continue
            }
            if let kind = OSMWorld.areaKind(t), way.closed {
                let ring = Geo2.anticlockwise(m(way.geometry))
                if ring.count >= 3 { w.areas.append(.init(id: way.id, kind: kind, outers: [ring], holes: [], tags: t)) }
            }
        }
        for rel in cover.relations {
            guard let kind = OSMWorld.areaKind(rel.tags) else { continue }
            let outers = Geo2.rings(rel.members.filter { $0.type == "way" && $0.role != "inner" }.map { m($0.geometry) }).map(Geo2.anticlockwise)
            let holes = Geo2.rings(rel.members.filter { $0.type == "way" && $0.role == "inner" }.map { m($0.geometry) }).map(Geo2.anticlockwise)
            if !outers.isEmpty { w.areas.append(.init(id: rel.id, kind: kind, outers: outers, holes: holes, tags: rel.tags)) }
        }
        for node in cover.nodes {
            guard let kind = node.tags["place"], let raw = node.tags["name:en"] ?? node.tags["name"] else { continue }
            w.places.append(.init(name: raw, kind: kind, at: geo.metres(node.at), population: node.tags["population"].flatMap { Int($0.filter(\.isNumber)) }))
        }
        // The coastline's ways joined end to end by their nodes, in the direction OpenStreetMap draws them.
        var byFirst: [Int64: Int] = [:]
        for (i, c) in coastIDs.enumerated() { byFirst[c.first] = i }
        var used = Set<Int>()
        // Start each chain at a way nothing leads into.
        let leadsIn = Set(coastIDs.map(\.last))
        let starts = coastIDs.indices.filter { !leadsIn.contains(coastIDs[$0].first) } + coastIDs.indices
        for s in starts where !used.contains(s) {
            var chain = coastIDs[s].pts
            used.insert(s)
            var last = coastIDs[s].last
            while let next = byFirst[last], !used.contains(next) {
                used.insert(next)
                chain += coastIDs[next].pts.dropFirst()
                last = coastIDs[next].last
            }
            coast.append(chain)
        }
        w.coastline = coast
        return w
    }
}
