import Foundation
import simd

/// OpenStreetMap's other roads, lanes and paths near the routes, as ribbons that lie on the ground (`drape`), by
/// kind: their width, their colour (`drape-osm-*` in materials.json) and how high over the ground they lie (so a wider
/// road covers a path where they cross). Never the ride's own road: whatever runs along it, or within its width, is
/// left out, and where a side road meets it the ribbon stops at its edge.
enum OSMRoads {
    struct Ribbon: Sendable {
        var kind: String
        var material: String
        var width: Double
        var lift: Double
        var pts: [P2]
    }

    /// Width (metres), material and lift by highway kind; nil for what isn't drawn.
    static func style(_ kind: String, tags: [String: String]) -> (width: Double, material: String, lift: Double)? {
        let unpaved: Set<String> = ["unpaved", "gravel", "fine_gravel", "dirt", "earth", "ground", "grass", "mud", "sand", "compacted", "pebblestone", "woodchips"]
        let rough = tags["surface"].map { unpaved.contains($0) } ?? false
        let road = rough ? "drape-osm-track" : "drape-osm-road"
        switch kind {
        case "motorway": return (11, "drape-osm-road", 0.16)
        case "trunk", "primary": return (8, road, 0.16)
        case "motorway_link", "trunk_link", "primary_link", "secondary_link": return (5.5, road, 0.15)
        case "secondary": return (7, road, 0.15)
        case "tertiary", "tertiary_link": return (6.2, road, 0.15)
        case "unclassified", "road", "busway": return (5.2, road, 0.14)
        case "residential": return (5.6, road, 0.14)
        case "living_street": return (4.6, rough ? road : "drape-osm-paving", 0.14)
        case "pedestrian": return (5, rough ? "drape-osm-track" : "drape-osm-paving", 0.13)
        case "service":
            let s = tags["service"]
            if s == "parking_aisle" || s == "drive-through" { return (4, road, 0.12) }
            return (s == "driveway" ? 2.8 : 3.6, road, 0.12)
        case "track": return (3, "drape-osm-track", 0.11)
        case "cycleway": return (2.4, rough ? "drape-osm-track" : "drape-osm-cycle", 0.1)
        case "footway", "path", "bridleway": return (1.6, rough || kind != "footway" ? "drape-osm-path" : "drape-osm-paving", 0.09)
        default: return nil
        }
    }

    /// The materials the ribbons use, for materials.json.
    static let materials: [(String, String)] = [
        ("drape-osm-road", "#4e4e52"), ("drape-osm-track", "#9a8a6a"), ("drape-osm-path", "#b0a286"),
        ("drape-osm-paving", "#a8a49c"), ("drape-osm-cycle", "#6a5654"),
    ]

    /// The ribbons near the routes: each road cut where it runs within the ride's road, or along it, or beyond `reach`.
    static func ribbons(_ lines: [OSMWorld.Line], route: SegmentIndex, reach: Double) -> [Ribbon] {
        var out: [Ribbon] = []
        for line in lines {
            let t = line.tags
            guard let st = style(line.kind, tags: t) else { continue }
            if t["area"] == "yes" || t["bridge"].map({ $0 != "no" }) == true || t["tunnel"].map({ $0 != "no" }) == true
                || t["covered"] == "yes" || (Int(t["layer"] ?? "0") ?? 0) != 0 || t["access"] == "no" && line.kind == "service" { continue }
            if line.kind == "footway", t["footway"] == "sidewalk" || t["footway"] == "crossing" { continue }
            if line.kind == "path" || line.kind == "footway", t["informal"] == "yes" { continue }
            let pts = Geo2.densify(line.pts, step: 5)
            guard pts.count >= 2 else { continue }
            // Which points are kept: off the ride's road, not running along it, within reach.
            var keep = [Bool](repeating: true, count: pts.count)
            for (i, p) in pts.enumerated() {
                guard let hit = route.nearest(p, within: reach + 30) else { keep[i] = false; continue }
                let edge = 5.6 + st.width * 0.1
                if hit.distance < edge { keep[i] = false; continue }
                if hit.distance < 17 {
                    let a = pts[max(i - 1, 0)], b = pts[min(i + 1, pts.count - 1)]
                    let d = b - a
                    if simd_length(d) > 1e-6, abs(simd_dot(simd_normalize(d), hit.direction)) > 0.9 { keep[i] = false }
                }
            }
            var piece: [P2] = []
            func flush() {
                if piece.count >= 2, Geo2.length(piece) >= 6 {
                    out.append(Ribbon(kind: line.kind, material: st.material, width: st.width, lift: st.lift, pts: Geo2.simplify(piece, tolerance: 0.4)))
                }
                piece = []
            }
            for i in pts.indices {
                if keep[i] {
                    // Where it leaves a dropped stretch towards the ride's road, it starts at the road's edge.
                    piece.append(pts[i])
                } else {
                    flush()
                }
            }
            flush()
        }
        return out
    }

    /// A ribbon's triangles into a model whose origin is `origin`: a strip on the ground, its corners `lift` above it.
    static func draw(_ r: Ribbon, origin: P2, positions: inout [SIMD3<Double>], triangles: inout [Int]) {
        let pts = Geo2.densify(r.pts, step: 6)
        guard pts.count >= 2 else { return }
        let left = Geo2.offset(pts, r.width / 2), right = Geo2.offset(pts, -r.width / 2)
        let base = positions.count
        for i in pts.indices {
            let l = left[i] - origin, rr = right[i] - origin
            positions.append(SIMD3(rr.x, r.lift, rr.y))
            positions.append(SIMD3(l.x, r.lift, l.y))
        }
        for i in 0..<(pts.count - 1) {
            let r0 = base + 2 * i, l0 = r0 + 1, r1 = r0 + 2, l1 = r0 + 3
            triangles += [r0, r1, l1, r0, l1, l0]
        }
    }
}
