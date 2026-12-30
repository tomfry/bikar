import BikarCore
import Foundation
import simd

/// OpenStreetMap's land use as the map's country (`world.regions`: a biome round each centre, with the feel of how
/// things grow and are built there), and its places as the map's villages (`world.villages`).
enum OSMLand {
    /// The feel of the country at a place on the Earth and a height: Mediterranean round the Mediterranean and in the
    /// world's other dry-summer coasts, Alpine high up, temperate in the cooler middle latitudes, other elsewhere.
    static func feel(latitude: Double, longitude: Double, altitude: Double?) -> OSMBuildings.Feel {
        if let h = altitude, h > (abs(latitude) > 50 ? 600 : 1000) { return .alpine }
        let lat = abs(latitude)
        let europeMed = latitude > 30 && latitude < 44.5 && longitude > -10 && longitude < 42
        let california = latitude > 32 && latitude < 40 && longitude > -124.5 && longitude < -116
        let chile = latitude < -30 && latitude > -38 && longitude > -75 && longitude < -70
        let cape = latitude < -32 && latitude > -35 && longitude > 17.5 && longitude < 23
        let swAustralia = latitude < -30 && latitude > -36 && longitude > 114 && longitude < 120
        let southAustralia = latitude < -33 && latitude > -39 && longitude > 135 && longitude < 146
        if europeMed || california || chile || cape || swAustralia || southAustralia { return .mediterranean }
        if lat >= 40 && lat < 66 { return .temperate }
        if lat >= 30 && lat < 40 { return .temperate }
        return .other
    }

    /// The land at a point, as the regions count it.
    enum Cover: Hashable { case sea, water, wood, town, city, farm, open, rock, ice, sand }

    /// Regions on a grid over the box (at most 36), each the country most of its cell is, and the feel of each; a
    /// cell that's mostly sea gets none.
    static func regions(_ w: OSMWorld, box: MapFile.Box, coasts: [[P2]], geo: OSMGeo, ground: (P2) -> Double?) -> [MapFile.Region] {
        let n = max(3, min(6, Int((box.size / 1400).rounded())))
        let cell = box.size / Double(n)
        let samples = 10
        // Areas bucketed by cell for speed.
        var byCell: [Int: [Int]] = [:]
        for (k, a) in w.areas.enumerated() {
            let b = Geo2.bounds(a.outers.flatMap { $0 })
            let i0 = max(0, Int((b.lo.x - box.origin.x) / cell)), i1 = min(n - 1, Int((b.hi.x - box.origin.x) / cell))
            let j0 = max(0, Int((b.lo.y - box.origin.y) / cell)), j1 = min(n - 1, Int((b.hi.y - box.origin.y) / cell))
            guard i0 <= i1, j0 <= j1 else { continue }
            for i in i0...i1 { for j in j0...j1 { byCell[j * n + i, default: []].append(k) } }
        }
        func cover(_ p: P2, _ candidates: [Int]) -> Cover {
            if !coasts.isEmpty, !coasts.contains(where: { Geo2.contains($0, p) }) { return .sea }
            var best: Cover = .farm
            var rank = 0
            for k in candidates {
                let a = w.areas[k]
                let (c, r): (Cover, Int)
                switch a.kind {
                case .water: (c, r) = (.water, 9)
                case .glacier: (c, r) = (.ice, 8)
                case .commercial, .industrial: (c, r) = (.city, 7)
                case .residential: (c, r) = (.town, 6)
                case .wood: (c, r) = (.wood, 5)
                case .rock: (c, r) = (.rock, 4)
                case .beach: (c, r) = (.sand, 4)
                case .heath, .scrub, .wetland: (c, r) = (.open, 3)
                case .park, .grass, .meadow, .cemetery, .allotments: (c, r) = (.open, 2)
                case .farmland, .orchard, .vineyard: (c, r) = (.farm, 1)
                }
                if r > rank, a.contains(p) { best = c; rank = r }
            }
            return best
        }
        var out: [MapFile.Region] = []
        var counts: [String: Int] = [:]
        for j in 0..<n {
            for i in 0..<n {
                let candidates = byCell[j * n + i] ?? []
                var tally: [Cover: Int] = [:]
                var heights: [Double] = []
                for sj in 0..<samples {
                    for si in 0..<samples {
                        let p = box.origin + P2((Double(i) + (Double(si) + 0.5) / Double(samples)) * cell, (Double(j) + (Double(sj) + 0.5) / Double(samples)) * cell)
                        tally[cover(p, candidates), default: 0] += 1
                        if si % 3 == 1, sj % 3 == 1, let h = ground(p) { heights.append(h) }
                    }
                }
                let total = Double(samples * samples)
                func share(_ c: Cover) -> Double { Double(tally[c] ?? 0) / total }
                if share(.sea) > 0.6 { continue }
                let land = 1 - share(.sea) - share(.water)
                guard land > 0.05 else { continue }
                let height = heights.isEmpty ? nil : heights.reduce(0, +) / Double(heights.count)
                let biome: String
                if share(.ice) > 0.25 || (height ?? 0) > 2700 { biome = "snow" }
                // Never Bikar's own coast country: it raises a sea of its own beside the road (and palms), where the
                // map's coasts already have the real one.
                else if (height ?? 0) > 1400 || share(.rock) / land > 0.3 { biome = "alpine" }
                else if (share(.city) + share(.town)) / land > 0.4 { biome = "city" }
                else if share(.wood) / land > 0.42 { biome = "forest" }
                else if share(.sand) / land > 0.4 { biome = "desert" }
                else { biome = "village" }
                let centre = box.origin + P2((Double(i) + 0.5) * cell, (Double(j) + 0.5) * cell)
                let ll = geo.latLon(centre)
                let feel = OSMLand.feel(latitude: ll.x, longitude: ll.y, altitude: height)
                let base: String = switch biome {
                case "snow": "Snowfields"
                case "coast": "Coast"
                case "alpine": "High Ground"
                case "city": "Town"
                case "forest": "Woods"
                case "desert": "Sands"
                default: "Countryside"
                }
                counts[base, default: 0] += 1
                if let region = OSMScenery.Parts.region(name: "\(base) \(counts[base]!)", biome: biome, centre: (centre * 10).rounded(.toNearestOrAwayFromZero) / 10,
                                                        radius: (cell * 0.72).rounded(), flavour: feel.rawValue) {
                    out.append(region)
                }
            }
        }
        return out
    }

    /// Where the ride's town country (`city`) would raise Bikar's own blocks along the road (where OpenStreetMap's
    /// buildings aren't): circles either side of the road, 13–40 m out from its middle, every 12 m wherever a town
    /// region has an eighth of the country's weight (as the regions blend: exp(−2.2 (d / radius)²)), so the map's own
    /// buildings, or open ground, stand there instead.
    static func townVerges(_ regions: [MapFile.Region], routes: [[P2]], route: SegmentIndex) -> [(P2, Double)] {
        guard regions.contains(where: { $0.biome == "city" }) else { return [] }
        var out: [(P2, Double)] = []
        for line in routes {
            let pts = Geo2.densify(line, step: 12)
            for i in 0..<max(pts.count - 1, 0) {
                let p = pts[i]
                var town = 0.0, total = 0.0
                for g in regions {
                    let d = simd_distance(p, g.centre) / max(g.radius, 1)
                    let w = exp(-2.2 * d * d)
                    total += w
                    if g.biome == "city" { town += w }
                }
                guard total > 1e-9, town / total >= 0.12 else { continue }
                let t = pts[i + 1] - p
                guard simd_length(t) > 1e-6 else { continue }
                let n = P2(t.y, -t.x) / simd_length(t)
                for side in [-1.0, 1.0] {
                    let c = p + n * (26 * side)
                    let r = min(13.5, route.distance(c, within: 15) - 1)
                    if r >= 9 {
                        out.append((c, r))
                    } else {
                        // Squeezed between two stretches of the road (a hairpin, the turn at the end of an out-and-back):
                        // cleared all the same, though it takes Bikar's own roadside off those few metres of road,
                        // rather than let a town's block rise there.
                        out.append((c, 13.5))
                    }
                }
            }
        }
        return out
    }

    /// The towns and villages the routes pass (within 1.5 km) as the map's villages, the nearest first, at most `limit`.
    static func villages(_ w: OSMWorld, box: MapFile.Box, route: SegmentIndex, coastline: SegmentIndex, lakes: [MapFile.Lake],
                         ground: (P2) -> Double?, limit: Int = 10) -> [MapFile.Village] {
        var out: [(d: Double, v: MapFile.Village)] = []
        var seen = Set<String>()
        for p in w.places {
            guard p.at.x > box.origin.x, p.at.y > box.origin.y, p.at.x < box.origin.x + box.size, p.at.y < box.origin.y + box.size,
                  let name = OSMNames.label(p.name), seen.insert(name).inserted else { continue }
            var radius: Double = switch p.kind {
            case "city": 2200
            case "town": 900
            case "suburb": 600
            case "quarter": 350
            case "village": 380
            default: 170
            }
            if let pop = p.population, pop > 0 { radius = min(max(sqrt(Double(pop)) * 7, radius * 0.6), radius * 2) }
            radius = min(max(radius, 20), 5000)
            let nearSea = !coastline.isEmpty && coastline.distance(p.at, within: 900) < 900
            let nearLake = lakes.contains { l in l.points.contains { simd_distance($0, p.at) < 350 } }
            let height = ground(p.at) ?? 0
            let kind: String
            if nearSea { kind = ["city", "town", "suburb"].contains(p.kind) ? "harbour" : "fishing" }
            else if nearLake { kind = "lakeside" }
            else if height > 1000 { kind = "alpine" }
            else if ["city", "town", "suburb", "quarter"].contains(p.kind) { kind = "market" }
            else { kind = "hill" }
            let d = route.distance(p.at, within: 1500)
            guard d < 1500 else { continue }
            if let v = OSMScenery.Parts.village(name: name, kind: kind, centre: (p.at * 10).rounded(.toNearestOrAwayFromZero) / 10, radius: radius.rounded()) { out.append((d, v)) }
        }
        return out.sorted { $0.d < $1.d }.prefix(limit).map(\.v)
    }
}
