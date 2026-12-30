import BikarCore
import Foundation
import simd

/// OpenStreetMap's car parks and lay-bys near the routes: their tarmac or gravel laid on the ground, their bays marked, and
/// cars standing in some of them. Kept off the ride's own road.
enum OSMParking {
    struct Lot: Sendable {
        var ring: [P2]
        var gravel: Bool
        var distance: Double
        var bays: [Bay] = []
    }

    struct Bay: Sendable {
        var centre: P2
        /// The way a car in it faces, and its size across and along that.
        var way: P2
        var size: P2
        var car: Bool
    }

    static let tarmac = "drape-osm-parking", loose = "drape-osm-parking-gravel", lines = "drape-osm-line", car = "osm-car"
    /// Its height over the ground: under the roads that run through it; its lines over them all.
    static let lift = 0.08, lineLift = 0.13
    /// From the middle of the ride's road to its edge.
    static let edge = 5.6
    /// How far from the route its bays are marked, and how many cars a map is given.
    static let marked = 120.0, cars = 450
    /// The steepest ground it's laid on, and that a car stands on, rise over run. Real ones are cut level; where the height
    /// grid is too coarse to know it (at the foot of a cliff), that part's left as the ground is.
    static let steepest = 0.18, steepestBay = 0.12

    /// Whether the ground is no steeper than `limit` at a point (or isn't known).
    static func level(_ p: P2, _ limit: Double, ground: (P2) -> Double?) -> Bool {
        let e = 4.0
        guard let w = ground(p - P2(e, 0)), let x = ground(p + P2(e, 0)), let n = ground(p - P2(0, e)), let s = ground(p + P2(0, e)) else { return true }
        return simd_length(P2(x - w, s - n)) / (2 * e) <= limit
    }

    static func isCarPark(_ t: [String: String]) -> Bool {
        t["amenity"] == "parking" && !["underground", "multi-storey", "rooftop", "sheds", "carports"].contains(t["parking"] ?? "") && t["building"] == nil
    }

    static func lots(_ areas: [OSMWorld.Building], route: SegmentIndex, ribbons: [OSMRoads.Ribbon], reach: Double,
                     ground: (P2) -> Double? = { _ in nil }, blocked: (P2) -> Bool) -> [Lot] {
        let ways = Dictionary(grouping: ribbons, by: \.width).sorted { $0.key < $1.key }.map { (half: $0.key / 2, index: SegmentIndex(lines: $0.value.map(\.pts), cell: 40)) }
        var out: [Lot] = []
        for a in areas {
            let ring = Geo2.anticlockwise(Geo2.simplifyRing(a.ring, tolerance: 0.3))
            guard ring.count >= 3, Geo2.area(ring) >= 40 else { continue }
            let d = Geo2.densify(ring + [ring[0]], step: 4).reduce(reach) { min($0, route.distance($1, within: $0)) }
            guard d < reach else { continue }
            // One that's mostly on a slope isn't where the grid says it is.
            let (lo, hi) = Geo2.bounds(ring)
            var inside = 0, level = 0
            for x in stride(from: lo.x + 2, to: hi.x, by: 4) {
                for y in stride(from: lo.y + 2, to: hi.y, by: 4) where Geo2.contains(ring, P2(x, y)) {
                    inside += 1
                    if Self.level(P2(x, y), steepest, ground: ground) { level += 1 }
                }
            }
            guard inside == 0 || Double(level) >= 0.4 * Double(inside) else { continue }
            let loose: Set<String> = ["unpaved", "gravel", "fine_gravel", "dirt", "earth", "ground", "grass", "compacted", "pebblestone", "mud", "sand"]
            var lot = Lot(ring: ring, gravel: a.tags["surface"].map { loose.contains($0) } ?? false, distance: d)
            if d < marked {
                var rng = OSMRandom(seed: UInt64(bitPattern: a.id))
                lot.bays = bays(ring, rng: &rng) { p in
                    route.distance(p, within: 8) >= 8 && !blocked(p) && Self.level(p, steepestBay, ground: ground) && !ways.contains { $0.index.distance(p, within: $0.half + 0.3) < $0.half + 0.3 }
                }
            }
            out.append(lot)
        }
        out.sort { $0.distance < $1.distance }
        var left = cars
        for i in out.indices {
            for k in out[i].bays.indices where out[i].bays[k].car {
                if left > 0 { left -= 1 } else { out[i].bays[k].car = false }
            }
        }
        return out
    }

    /// Bays along a car park's edges, nose in; along a lay-by, end to end. `free`: whether a spot can be stood on.
    static func bays(_ ring: [P2], rng: inout OSMRandom, free: (P2) -> Bool) -> [Bay] {
        let layby = 2 * Geo2.orientedBox(ring).half.y < 9
        let size = layby ? P2(2.2, 5.6) : P2(2.5, 4.8)
        var out: [Bay] = []
        let edges = ring.indices.map { (ring[$0], ring[($0 + 1) % ring.count]) }.sorted { simd_distance($0.0, $0.1) > simd_distance($1.0, $1.1) }
        for (a, b) in layby ? Array(edges.prefix(1)) : edges {
            let length = simd_distance(a, b), pitch = layby ? size.y + 0.6 : size.x
            guard length > pitch * 2 else { continue }
            // The ring runs anticlockwise on a north-up map, so its inside is on the left of each edge.
            let along = (b - a) / length, inside = P2(along.y, -along.x)
            let n = Int((length - 1) / pitch), start = (length - Double(n) * pitch) / 2
            for k in 0..<n {
                let c = a + along * (start + (Double(k) + 0.5) * pitch) + inside * (layby ? size.x / 2 + 0.5 : size.y / 2 + 0.5)
                let way = layby ? along : (rng.unit() < 0.75 ? -inside : inside)
                let across = P2(-way.y, way.x)
                let corners = [P2(-1, -1), P2(1, -1), P2(1, 1), P2(-1, 1)].map { c + across * ($0.x * (size.x / 2 - 0.1)) + way * ($0.y * size.y / 2) }
                guard (corners + [c]).allSatisfy({ Geo2.contains(ring, $0) && free($0) }) else { continue }
                // Not over a row along another edge.
                if out.contains(where: { simd_distance($0.centre, c) < (abs(simd_dot($0.way, way)) > 0.95 ? size.x - 0.1 : 4.6) }) { continue }
                out.append(Bay(centre: c, way: way, size: size, car: rng.unit() < 0.5))
            }
        }
        // A big one's middle: rows back to back beside its longest side, a lane between them and round them.
        guard !layby, Geo2.area(ring) > 900, let (a, b) = edges.first else { return out }
        let along = simd_normalize(b - a), inside = P2(along.y, -along.x), lane = 6.5, round = out
        let us = ring.map { simd_dot($0 - a, along) }, deep = ring.map { simd_dot($0 - a, inside) }.max() ?? 0
        var row = 0.5 + size.y + lane
        while row + 2 * size.y < deep {
            for (back, way) in [(0.0, -inside), (size.y, inside)] {
                for u in stride(from: (us.min() ?? 0) + size.x, to: us.max() ?? 0, by: size.x) {
                    let c = a + along * u + inside * (row + back + size.y / 2)
                    let corners = [P2(-1, -1), P2(1, -1), P2(1, 1), P2(-1, 1)].map { c + along * ($0.x * (size.x / 2 - 0.1)) + inside * ($0.y * size.y / 2) }
                    guard (corners + [c]).allSatisfy({ Geo2.contains(ring, $0) && free($0) }), !round.contains(where: { simd_distance($0.centre, c) < 9 }) else { continue }
                    out.append(Bay(centre: c, way: way, size: size, car: rng.unit() < 0.5))
                }
            }
            row += 2 * size.y + lane
        }
        return out
    }

    /// The part of a convex piece at least `edge` from the ride's road.
    static func offRoad(_ piece: [P2], route: SegmentIndex) -> [P2] {
        guard piece.count >= 3 else { return [] }
        let c = piece.reduce(.zero, +) / Double(piece.count)
        guard let hit = route.nearest(c, within: edge + 12) else { return piece }
        guard hit.distance > 0.01 else { return [] }
        let away = (c - hit.point) / hit.distance
        func over(_ p: P2) -> Double { simd_dot(p - hit.point, away) - edge }
        var out: [P2] = []
        for i in piece.indices {
            let p = piece[i], q = piece[(i + 1) % piece.count], a = over(p), b = over(q)
            if a >= 0 { out.append(p) }
            if (a < 0) != (b < 0) { out.append(p + (q - p) * (a / (a - b))) }
        }
        return out.count >= 3 ? out : []
    }

    /// Its surface in the square from `lo` to `hi`, in pieces of 6 m at most so it lies on the ground.
    static func draw(_ lot: Lot, origin: P2, lo: P2, hi: P2, route: SegmentIndex, ground: (P2) -> Double? = { _ in nil },
                     into m: inout OSMBarriers.Mesh) {
        let cell = 6.0, t = Geo2.triangulate(lot.ring)
        for k in stride(from: 0, to: t.count - 2, by: 3) {
            let tri = Geo2.clip(ring: [lot.ring[t[k]], lot.ring[t[k + 1]], lot.ring[t[k + 2]]], lo: lo, hi: hi)
            guard tri.count >= 3 else { continue }
            let (a, b) = Geo2.bounds(tri)
            for i in Int((a.x / cell).rounded(.down))...Int((b.x / cell).rounded(.down)) {
                for j in Int((a.y / cell).rounded(.down))...Int((b.y / cell).rounded(.down)) {
                    let at = P2(Double(i), Double(j)) * cell
                    guard level(at + cell / 2, steepest, ground: ground) else { continue }
                    let piece = Geo2.anticlockwise(offRoad(Geo2.clip(ring: tri, lo: at, hi: at + cell), route: route))
                    guard piece.count >= 3, Geo2.area(piece) > 0.05 else { continue }
                    let n = m.positions.count
                    for p in piece {
                        let q = p - origin
                        m.positions.append(SIMD3(q.x, lift, q.y))
                        m.colours.append(SIMD3(repeating: 0.93 + 0.1 * OSMBarriers.roll(p, 7)))
                    }
                    // (None between corners in a line.)
                    for v in 1..<(piece.count - 1) where Geo2.area([piece[0], piece[v], piece[v + 1]]) > 1e-4 { m.triangles += [n, n + v, n + v + 1] }
                }
            }
        }
    }

    /// The lines between its bays (none on gravel).
    static func drawLines(_ lot: Lot, origin: P2, lo: P2, hi: P2, into m: inout OSMBarriers.Mesh) {
        guard !lot.gravel else { return }
        for b in lot.bays where b.centre.x >= lo.x && b.centre.x < hi.x && b.centre.y >= lo.y && b.centre.y < hi.y {
            let across = P2(-b.way.y, b.way.x)
            for side in [-1.0, 1] {
                let c = b.centre - origin + across * (side * b.size.x / 2)
                let e = b.way * (b.size.y / 2), w = across * 0.05
                let q = [c - e - w, c - e + w, c + e + w, c + e - w].map { SIMD3($0.x, lineLift, $0.y) }
                m.quad(q, Array(repeating: SIMD3(1, 1, 1), count: 4), out: SIMD3(0, 1, 0))
            }
        }
    }

    /// The colours cars are painted, the common ones listed more often.
    static let paints = ["#e8e8e6", "#e8e8e6", "#b9bcbf", "#b9bcbf", "#5d6166", "#5d6166", "#1d1f22", "#1d1f22", "#23406e", "#23406e", "#8c1f22", "#3f5a46", "#7c8f9e"]

    /// The cars in its bays, as a scene's pieces round `origin`.
    static func pieces(_ lot: Lot, origin: P2, lo: P2, hi: P2) -> [JSONLike] {
        lot.bays.filter { $0.car && $0.centre.x >= lo.x && $0.centre.x < hi.x && $0.centre.y >= lo.y && $0.centre.y < hi.y }.map { b in
            let r = OSMBarriers.roll(b.centre, 8)
            // Degrees clockwise from north, and a degree or two off square.
            let yaw = atan2(b.way.x, -b.way.y) * 180 / .pi + (r - 0.5) * 5
            return ["model": .s(car), "at": .pt(b.centre + b.way * ((r - 0.5) * 0.4) - origin), "yaw": .n(yaw.rounded()), "scale": .n(((0.95 + 0.1 * r) * 100).rounded() / 100),
                    "tint": ["paint": .s(paints[Int(r * 997) % paints.count])]]
        }
    }

    /// Circles that keep Bikar's own trees and houses off it, none reaching the road.
    static func clearings(_ lots: [Lot], route: SegmentIndex, limit: Int) -> [(P2, Double)] {
        let size = 9.0
        var out: [(d: Double, p: P2, r: Double)] = []
        for lot in lots {
            let (lo, hi) = Geo2.bounds(lot.ring)
            for i in Int((lo.x / size).rounded(.down))...Int((hi.x / size).rounded(.down)) {
                for j in Int((lo.y / size).rounded(.down))...Int((hi.y / size).rounded(.down)) {
                    let c = (P2(Double(i), Double(j)) + 0.5) * size
                    guard Geo2.contains(lot.ring, c) else { continue }
                    let d = route.distance(c, within: 200), r = min(size * 0.75, d - 1.5)
                    if r >= 3 { out.append((d, c, r)) }
                }
            }
        }
        return out.sorted { $0.d < $1.d }.prefix(limit).map { ($0.p, $0.r) }
    }

    /// A small hatchback, its nose north, its paint a tint: about 300 triangles; `far`, its body alone.
    static func carModel(far: Bool) -> Data {
        var obj = OBJText(header: ["A parked car for OpenStreetMap's car parks, made by Bikar Maps."])
        obj.part("car")
        typealias P = SIMD3<Double>
        /// Rings of (half width, height) at stations along the car, joined up the sides and over the top.
        func loft(_ stations: [(z: Double, ring: [(Double, Double)])], into m: inout OSMBarriers.Mesh) {
            func at(_ s: Int, _ k: Int, _ side: Double) -> P { P(stations[s].ring[k].0 * side, stations[s].ring[k].1, stations[s].z) }
            let n = stations[0].ring.count
            for s in 0..<(stations.count - 1) {
                for side in [-1.0, 1] {
                    for k in 0..<(n - 1) {
                        let q = [at(s, k, side), at(s + 1, k, side), at(s + 1, k + 1, side), at(s, k + 1, side)]
                        let up = q[2].y + q[3].y - q[0].y - q[1].y, narrows = abs(q[0].x) + abs(q[1].x) - abs(q[2].x) - abs(q[3].x)
                        m.quad(q, Array(repeating: .one, count: 4), out: P(side * max(up, 0.05), max(narrows, 0), 0))
                    }
                }
                m.quad([at(s, n - 1, -1), at(s + 1, n - 1, -1), at(s + 1, n - 1, 1), at(s, n - 1, 1)], Array(repeating: .one, count: 4), out: P(0, 1, 0))
            }
            for (s, way) in [(0, -1.0), (stations.count - 1, 1)] {
                for k in 0..<(n - 1) {
                    m.quad([at(s, k, -1), at(s, k, 1), at(s, k + 1, 1), at(s, k + 1, -1)], Array(repeating: .one, count: 4), out: P(0, 0, way))
                }
            }
        }
        var body = OSMBarriers.Mesh()
        // The body to its waist: bumper, bonnet, doors, tail.
        loft([(-2.02, [(0.62, 0.3), (0.7, 0.48), (0.66, 0.66)]), (-1.78, [(0.78, 0.22), (0.85, 0.5), (0.76, 0.78)]),
              (-0.95, [(0.82, 0.2), (0.88, 0.55), (0.82, 0.93)]), (0.9, [(0.82, 0.2), (0.89, 0.58), (0.83, 0.97)]),
              (1.75, [(0.8, 0.24), (0.86, 0.6), (0.79, 0.98)]), (1.98, [(0.66, 0.34), (0.74, 0.58), (0.68, 0.9)])], into: &body)
        // The roof and its pillars.
        let glassy: [(z: Double, ring: [(Double, Double)])] = [(-0.98, [(0.8, 0.92), (0.78, 0.95)]), (-0.2, [(0.82, 0.94), (0.6, 1.42)]),
                                                               (1.1, [(0.82, 0.96), (0.6, 1.45)]), (1.78, [(0.78, 0.96), (0.62, 1.14)])]
        loft(glassy, into: &body)
        obj.mesh("paint", positions: body.positions, colours: body.colours, uvs: [], triangles: body.triangles)
        var glass = OSMBarriers.Mesh()
        func pane(_ p: [P], _ out: P) { glass.quad(p.map { $0 + out * 0.012 }, Array(repeating: SIMD3(0.16, 0.19, 0.22), count: 4), out: out) }
        pane([P(-0.7, 0.98, -0.93), P(0.7, 0.98, -0.93), P(0.55, 1.38, -0.27), P(-0.55, 1.38, -0.27)], P(0, 0.85, -0.52))
        pane([P(-0.66, 1.18, 1.68), P(0.66, 1.18, 1.68), P(0.54, 1.41, 1.18), P(-0.54, 1.41, 1.18)], P(0, 0.85, 0.52))
        for s in [-1.0, 1] {
            pane([P(0.79 * s, 1.0, -0.62), P(0.8 * s, 1.0, 0.3), P(0.625 * s, 1.37, 0.3), P(0.63 * s, 1.36, -0.14)], P(s, 0.45, 0) * 1.5)
            pane([P(0.8 * s, 1.0, 0.38), P(0.79 * s, 1.02, 1.42), P(0.64 * s, 1.3, 1.22), P(0.625 * s, 1.37, 0.38)], P(s, 0.45, 0) * 1.5)
        }
        obj.mesh("osm-car-glass", positions: glass.positions, colours: glass.colours, uvs: [], triangles: glass.triangles)
        guard !far else { return obj.data }
        var dark = OSMBarriers.Mesh()
        for x in [-1.0, 1] {
            for z in [-1.28, 1.24] {
                let sides = 12, r = 0.31
                func rim(_ i: Int, _ r: Double, _ x: Double) -> P { P(x, 0.31 + r * sin(Double(i) / Double(sides) * 2 * .pi), z + r * cos(Double(i) / Double(sides) * 2 * .pi)) }
                for i in 0..<sides {
                    let tyre = SIMD3(repeating: 0.09), hub = SIMD3(repeating: 0.52), mid = rim(i, 0, 0)
                    let tread = [rim(i, r, 0.7 * x), rim(i + 1, r, 0.7 * x), rim(i + 1, r, 0.91 * x), rim(i, r, 0.91 * x)]
                    dark.quad(tread, Array(repeating: tyre, count: 4), out: (tread[0] + tread[1]) / 2 - P(0.7 * x, mid.y, mid.z))
                    dark.quad([rim(i, r, 0.91 * x), rim(i + 1, r, 0.91 * x), rim(i + 1, 0.2, 0.92 * x), rim(i, 0.2, 0.92 * x)], Array(repeating: tyre, count: 4), out: P(x, 0, 0))
                    if i % 2 == 0 {
                        dark.quad([rim(i, 0.2, 0.92 * x), rim(i + 1, 0.2, 0.92 * x), rim(i + 2, 0.2, 0.92 * x), rim(0, 0, 0.9 * x)], Array(repeating: hub, count: 4), out: P(x, 0, 0))
                    }
                }
            }
            // Head and tail lamps, a number plate's width apart from the corners.
            dark.quad([P(0.42 * x, 0.56, -2.035), P(0.66 * x, 0.56, -1.985), P(0.64 * x, 0.65, -1.985), P(0.42 * x, 0.65, -2.035)], Array(repeating: SIMD3(0.9, 0.92, 0.9), count: 4), out: P(0, 0, -1))
            dark.quad([P(0.5 * x, 0.68, 1.995), P(0.7 * x, 0.68, 1.99), P(0.68 * x, 0.86, 1.99), P(0.5 * x, 0.86, 1.995)], Array(repeating: SIMD3(0.55, 0.05, 0.05), count: 4), out: P(0, 0, 1))
        }
        obj.mesh("osm-car-trim", positions: dark.positions, colours: dark.colours, uvs: [], triangles: dark.triangles)
        return obj.data
    }
}
