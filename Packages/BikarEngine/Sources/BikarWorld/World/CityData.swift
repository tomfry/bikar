import Foundation
import simd
import BikarCore

/// Real-city data for a true-scale map, from OpenStreetMap (ODbL) and bundled as JSON: every building along
/// the road with its height and look, the river's banks, lakes, parks, street trees, the bridges that aren't
/// ridden, rail viaducts, and the footprints of the landmarks that are drawn by hand. Coordinates are metres
/// east/south of the map's origin; `CityWorld` lays them into one course's world.
public struct CityData: Sendable {
    struct Building: Sendable {
        var ring: [SIMD2<Double>]
        var height: Double
        var minHeight: Double
        /// 0 stucco, 1 London brick, 2 Portland stone, 3 glass, 4 concrete, 5 church, 6 industrial brick, 7 station, 8 new apartments.
        var style: Int
        var hipped: Bool
        var name: String?
        /// 0 as styled; 1 a house or a terrace of houses (walls to the eaves, then a pitched roof); 2 a church.
        var kind: Int
    }
    struct Polygon: Sendable {
        var ring: [SIMD2<Double>]
        var name: String
    }
    struct Bridge: Sendable {
        var name: String
        var kind: String
        var line: [SIMD2<Double>]
        var ridden: Bool
    }
    struct Footprint: Sendable {
        var kind: String
        var ring: [SIMD2<Double>]
    }
    /// A tube entrance or railway station: where its sign stands and the compass bearing (degrees) from the sign to the road.
    struct Station: Sendable {
        var kind: String
        var name: String
        var at: SIMD2<Double>
        var bearing: Double
    }

    let lap: Double
    let route: [SIMD2<Double>]
    let river: [[SIMD2<Double>]]
    let riverCentre: [SIMD2<Double>]
    let lakes: [Polygon]
    let buildings: [Building]
    /// The blocks further back from the courses, seen over and between the streets' own buildings: outlines and heights
    /// only, drawn as plain blocks. Nothing keeps out of them, so none stands near a course.
    let backdrop: [Building]
    let greens: [Polygon]
    /// A tree: where its trunk stands, how tall it is and how far its crown reaches from the trunk (metres; 0 where
    /// the data doesn't say, and the game picks a size), and what kind it is: 0 a London plane, 1 another large
    /// broadleaf (lime, maple, ash), 2 a small ornamental (cherry, pear, hawthorn, rowan), 3 a columnar tree (poplar),
    /// 4 a birch, 5 a conifer, 6 a heavy dark broadleaf (oak, horse chestnut, beech), 7 a willow.
    struct Tree: Sendable {
        var at: SIMD2<Double>
        var height: Double
        var spread: Double
        var kind: Int
    }
    let trees: [Tree]
    let bridges: [Bridge]
    /// A railway line: its points and the height of the rails above the ground at each, whether OSM has it on a
    /// bridge or viaduct, and whether it's a siding or yard track.
    struct Rail: Sendable {
        var line: [SIMD2<Double>]
        var rise: [Double]
        var bridge: Bool
        var service: Bool
    }
    let rails: [Rail]
    /// Station platforms: a ring at the height of the tracks beside it, and whether it's all under a roof.
    struct Platform: Sendable {
        var ring: [SIMD2<Double>]
        var rise: Double
        var covered: Bool
    }
    let platforms: [Platform]
    /// Residential land (grass behind the houses) and paved land (yards, forecourts, playgrounds, car parks).
    let gardens: [[SIMD2<Double>]]
    let paved: [[SIMD2<Double>]]
    let footprints: [Footprint]
    let stations: [Station]
    /// Walled grounds (the Palace garden): a wall runs round each ring, with gaps where the road passes.
    let walls: [Polygon]
    /// Islands in the lakes (land again inside the water).
    let islands: [[SIMD2<Double>]]
    /// Every street in the city box with its half width, so the ground is tarmac wherever a road runs.
    public struct Street: Sendable {
        public var line: [SIMD2<Double>]
        public var halfWidth: Double
        /// Within sight of a course: drawn as tarmac in 3D, not only coloured on the ground.
        var near: Bool
    }
    public let streets: [Street]
    /// Open parkland (Richmond Park): the roads through it are park roads, with grass to the edge of the tarmac and no
    /// pavements, kerbs, lamps, crossings or street life. Empty in the city.
    let parkland: [[SIMD2<Double>]]

    private static let cache = LockedBox<[String: CityData]>([:])

    /// The data file a map names, decoded once.
    public static func load(_ design: RouteDesign) -> CityData? {
        guard let name = design.dataFile else { return nil }
        if let hit = cache.withLock({ $0[name] }) { return hit }
        // A downloaded map's data is where the app keeps it (`MapLibrary.dataURL`), never in the app's own resources.
        let downloaded = MapLibrary.dataURL(name)
        guard let url = downloaded ?? (name.hasPrefix("maps/") ? nil : Bundle.main.url(forResource: name, withExtension: "json")
                ?? Bundle.main.url(forResource: name, withExtension: "json", subdirectory: name.capitalized)),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(Raw.self, from: data) else {
            if LaunchFlags.perf { print("[city] no data for \(name)") }
            return nil
        }
        let city = CityData(raw)
        cache.withLock { $0[name] = city }
        return city
    }

    // MARK: JSON

    private struct Raw: Decodable {
        struct B: Decodable { var p: [[Double]]; var h: Double; var s: Int; var r: Int; var m: Double?; var n: String?; var k: Int? }
        struct P: Decodable { var p: [[Double]]; var n: String? }
        struct Br: Decodable { var n: String; var k: String; var p: [[Double]]; var ridden: Bool }
        struct R: Decodable { var p: [[Double]]; var n: String?; var z: [Double]?; var b: Int?; var s: Int? }
        struct Pl: Decodable { var p: [[Double]]; var z: Double; var c: Int? }
        struct F: Decodable { var k: String; var p: [[Double]] }
        struct St: Decodable { var k: String; var n: String; var x: Double; var y: Double; var yaw: Double }
        var lap: Double
        var route: [[Double]]
        /// The river's water, as polygons, and its centreline (the city data's `thames` and `thamesCentre`: the names
        /// are historical, for any river).
        var river: [[[Double]]]
        var riverCentre: [[Double]]
        var lakes: [P]
        var buildings: [B]
        struct Bd: Decodable { var p: [[Double]]; var h: Double; var s: Int; var r: Int? }
        var backdrop: [Bd]?
        var greens: [P]
        var trees: [[Double]]
        var bridges: [Br]
        var rails: [R]
        struct Sw: Decodable { var p: [[Double]]; var w: Double; var n: Int? }
        var footprints: [F]
        var stations: [St]?
        var walls: [P]?
        var islands: [[[Double]]]?
        var streets: [Sw]?
        var platforms: [Pl]?
        var gardens: [[[Double]]]?
        var paved: [[[Double]]]?
        var parkland: [[[Double]]]?

        enum CodingKeys: String, CodingKey {
            case lap, route, river = "thames", riverCentre = "thamesCentre", lakes, buildings, backdrop, greens, trees, bridges, rails, footprints, stations
            case walls, islands, streets, platforms, gardens, paved, parkland
        }
    }

    private init(_ r: Raw) {
        func v(_ a: [Double]) -> SIMD2<Double> { SIMD2(a[0], a[1]) }
        func ring(_ a: [[Double]]) -> [SIMD2<Double>] { a.map(v) }
        lap = r.lap
        route = ring(r.route)
        river = r.river.map(ring)
        riverCentre = ring(r.riverCentre)
        lakes = r.lakes.map { Polygon(ring: ring($0.p), name: $0.n ?? "") }
        buildings = r.buildings.map { Building(ring: ring($0.p), height: $0.h, minHeight: $0.m ?? 0, style: $0.s, hipped: $0.r == 1, name: $0.n, kind: $0.k ?? 0) }
        backdrop = (r.backdrop ?? []).map { Building(ring: ring($0.p), height: $0.h, minHeight: 0, style: $0.s, hipped: $0.r == 1, name: nil, kind: 0) }
        greens = r.greens.map { Polygon(ring: ring($0.p), name: $0.n ?? "") }
        trees = r.trees.filter { $0.count >= 2 }.map { Tree(at: v($0), height: $0.count > 2 ? $0[2] : 0, spread: $0.count > 3 ? $0[3] : 0, kind: $0.count > 4 ? Int($0[4]) : 0) }
        bridges = r.bridges.map { Bridge(name: $0.n, kind: $0.k, line: ring($0.p), ridden: $0.ridden) }
        rails = r.rails.map { Rail(line: ring($0.p), rise: $0.z ?? Array(repeating: 6.5, count: $0.p.count), bridge: ($0.b ?? 0) == 1, service: ($0.s ?? 0) == 1) }
        platforms = (r.platforms ?? []).map { Platform(ring: ring($0.p), rise: $0.z, covered: ($0.c ?? 0) == 1) }
        gardens = (r.gardens ?? []).map(ring)
        paved = (r.paved ?? []).map(ring)
        footprints = r.footprints.map { Footprint(kind: $0.k, ring: ring($0.p)) }
        stations = (r.stations ?? []).map { Station(kind: $0.k, name: $0.n, at: SIMD2($0.x, $0.y), bearing: $0.yaw) }
        walls = (r.walls ?? []).map { Polygon(ring: ring($0.p), name: $0.n ?? "") }
        islands = (r.islands ?? []).map(ring)
        streets = (r.streets ?? []).map { Street(line: ring($0.p), halfWidth: $0.w, near: ($0.n ?? 0) == 1) }
        parkland = (r.parkland ?? []).map(ring)
    }
}

/// Line segments in grid buckets, for "how far is the nearest street, and how wide is it".
public struct StreetIndex: Sendable {
    private let a: [SIMD2<Float>]
    private let b: [SIMD2<Float>]
    private let halfWidth: [Float]
    private let cell: Float = 40
    private let origin: SIMD2<Float>
    private let w: Int
    private let h: Int
    private let cellStart: [Int32]
    private let items: [Int32]
    var isEmpty: Bool { a.isEmpty }

    init(_ streets: [(line: [SIMD2<Float>], halfWidth: Float)]) {
        var a: [SIMD2<Float>] = [], b: [SIMD2<Float>] = [], hw: [Float] = []
        for s in streets where s.line.count >= 2 {
            for i in 0..<(s.line.count - 1) { a.append(s.line[i]); b.append(s.line[i + 1]); hw.append(s.halfWidth) }
        }
        self.a = a; self.b = b; halfWidth = hw
        guard !a.isEmpty else {
            origin = .zero; w = 1; h = 1; cellStart = [0, 0]; items = []
            return
        }
        var lo = a[0], hi = a[0]
        for p in a + b { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        lo -= SIMD2(repeating: 20); hi += SIMD2(repeating: 20)
        origin = lo
        w = max(Int(ceil((hi.x - lo.x) / cell)), 1); h = max(Int(ceil((hi.y - lo.y) / cell)), 1)
        var buckets = [[Int32]](repeating: [], count: w * h)
        for i in a.indices {
            let x0 = Int((min(a[i].x, b[i].x) - lo.x) / cell), x1 = Int((max(a[i].x, b[i].x) - lo.x) / cell)
            let y0 = Int((min(a[i].y, b[i].y) - lo.y) / cell), y1 = Int((max(a[i].y, b[i].y) - lo.y) / cell)
            for y in max(y0, 0)...min(y1, h - 1) { for x in max(x0, 0)...min(x1, w - 1) { buckets[y * w + x].append(Int32(i)) } }
        }
        var start = [Int32](repeating: 0, count: w * h + 1)
        var flat: [Int32] = []
        for (c, bk) in buckets.enumerated() { start[c] = Int32(flat.count); flat += bk }
        start[w * h] = Int32(flat.count)
        cellStart = start; items = flat
    }

    /// The nearest point on any street's centre line within `radius` of `p`, and that street's half width.
    public func nearestPoint(_ p: SIMD2<Float>, within radius: Float) -> (point: SIMD2<Float>, halfWidth: Float)? {
        guard !a.isEmpty else { return nil }
        let cx = Int(((p.x - origin.x) / cell).rounded(.down)), cy = Int(((p.y - origin.y) / cell).rounded(.down))
        let reach = Int(ceil(radius / cell))
        var best = radius * radius
        var out: (point: SIMD2<Float>, halfWidth: Float)?
        for y in (cy - reach)...(cy + reach) where y >= 0 && y < h {
            for x in (cx - reach)...(cx + reach) where x >= 0 && x < w {
                let c = y * w + x
                for n in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                    let i = Int(items[n])
                    let ab = b[i] - a[i], ap = p - a[i]
                    let t = min(max(simd_dot(ap, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                    let q = a[i] + ab * t
                    let d2 = simd_distance_squared(q, p)
                    if d2 < best { best = d2; out = (q, halfWidth[i]) }
                }
            }
        }
        return out
    }

    /// Every stretch of street within `radius` of `p`: the nearest point of each, which way it runs, its half width and
    /// how far it is (`RoadJunctions`: where a side street's mouth opens onto the ridden road).
    public func segments(near p: SIMD2<Float>, within radius: Float) -> [(point: SIMD2<Float>, dir: SIMD2<Float>, halfWidth: Float, dist: Float)] {
        guard !a.isEmpty else { return [] }
        let cx = Int(((p.x - origin.x) / cell).rounded(.down)), cy = Int(((p.y - origin.y) / cell).rounded(.down))
        let reach = Int(ceil(radius / cell))
        var out: [(point: SIMD2<Float>, dir: SIMD2<Float>, halfWidth: Float, dist: Float)] = []
        for y in (cy - reach)...(cy + reach) where y >= 0 && y < h {
            for x in (cx - reach)...(cx + reach) where x >= 0 && x < w {
                let c = y * w + x
                for n in Int(cellStart[c])..<Int(cellStart[c + 1]) {
                    let i = Int(items[n])
                    let ab = b[i] - a[i]
                    let l2 = simd_dot(ab, ab)
                    guard l2 > 1e-6 else { continue }
                    let t = min(max(simd_dot(p - a[i], ab) / l2, 0), 1)
                    let q = a[i] + ab * t
                    let d = simd_distance(q, p)
                    // A segment spanning several cells is met once.
                    if d < radius, !out.contains(where: { simd_distance_squared($0.point, q) < 1e-4 && $0.halfWidth == halfWidth[i] }) {
                        out.append((q, ab / l2.squareRoot(), halfWidth[i], d))
                    }
                }
            }
        }
        return out
    }

    /// The nearest street within `radius` of `p`: its distance and half width.
    public func nearest(_ p: SIMD2<Float>, within radius: Float) -> (dist: Float, halfWidth: Float)? {
        guard !a.isEmpty else { return nil }
        let cx = Int(((p.x - origin.x) / cell).rounded(.down)), cy = Int(((p.y - origin.y) / cell).rounded(.down))
        let reach = Int(ceil(radius / cell))
        var best = radius * radius, bestI = -1
        for y in (cy - reach)...(cy + reach) where y >= 0 && y < h {
            for x in (cx - reach)...(cx + reach) where x >= 0 && x < w {
                let c = y * w + x
                var n = Int(cellStart[c])
                let end = Int(cellStart[c + 1])
                while n < end {
                    let i = Int(items[n])
                    let ab = b[i] - a[i], ap = p - a[i]
                    let t = min(max(simd_dot(ap, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                    let q = a[i] + ab * t - p
                    let d2 = simd_dot(q, q)
                    // Prefer the wider road when two are equally near, so a kerb isn't drawn across a junction.
                    if d2 < best || (bestI >= 0 && abs(d2 - best) < 0.25 && halfWidth[i] > halfWidth[bestI]) { best = d2; bestI = i }
                    n += 1
                }
            }
        }
        guard bestI >= 0 else { return nil }
        return (sqrt(best), halfWidth[bestI])
    }
}

// MARK: - Flat geometry

/// A closed polygon on the ground (world x/z) with its bounds.
public struct GroundPolygon: Sendable {
    public let pts: [SIMD2<Float>]
    public let lo: SIMD2<Float>
    public let hi: SIMD2<Float>
    public let name: String
    let tag: Int

    public init(_ pts: [SIMD2<Float>], name: String = "", tag: Int = 0) {
        self.pts = pts
        var lo = pts.first ?? .zero, hi = lo
        for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        self.lo = lo
        self.hi = hi
        self.name = name
        self.tag = tag
    }

    public var centre: SIMD2<Float> { (lo + hi) / 2 }
    public var area: Float {
        var a: Float = 0
        for i in pts.indices {
            let p = pts[i], q = pts[(i + 1) % pts.count]
            a += p.x * q.y - q.x * p.y
        }
        return a / 2
    }

    public func inBounds(_ p: SIMD2<Float>, margin: Float = 0) -> Bool {
        p.x >= lo.x - margin && p.x <= hi.x + margin && p.y >= lo.y - margin && p.y <= hi.y + margin
    }

    public func contains(_ p: SIMD2<Float>) -> Bool {
        guard inBounds(p) else { return false }
        return pts.withUnsafeBufferPointer { pts in
            guard var b = pts.last else { return false }
            var inside = false
            for a in pts {
                if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                b = a
            }
            return inside
        }
    }

    /// Distance to the nearest edge.
    public func edgeDistance(_ p: SIMD2<Float>) -> Float {
        var best = Float.greatestFiniteMagnitude
        pts.withUnsafeBufferPointer { pts in
            for i in pts.indices {
                let a = pts[i], ab = pts[i + 1 < pts.count ? i + 1 : 0] - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                best = min(best, simd_distance_squared(p, a + ab * t))
            }
        }
        return sqrt(best)
    }

    /// Negative inside, positive outside.
    public func signedDistance(_ p: SIMD2<Float>) -> Float {
        let d = edgeDistance(p)
        return contains(p) ? -d : d
    }
}

/// Polygons bucketed on a grid, so a point can find the one it's in without testing them all.
public struct PolygonIndex: Sendable {
    public let polys: [GroundPolygon]
    private let cell: Float
    private let origin: SIMD2<Float>
    private let w: Int
    private let h: Int
    private let buckets: [[Int32]]

    public init(_ polys: [GroundPolygon], cell: Float = 120) {
        self.polys = polys
        self.cell = cell
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for p in polys { lo = simd_min(lo, p.lo); hi = simd_max(hi, p.hi) }
        if polys.isEmpty { lo = .zero; hi = .zero }
        origin = lo
        w = max(1, Int((hi.x - lo.x) / cell) + 1)
        h = max(1, Int((hi.y - lo.y) / cell) + 1)
        var b = [[Int32]](repeating: [], count: w * h)
        for (k, p) in polys.enumerated() {
            let i0 = max(Int((p.lo.x - lo.x) / cell), 0), i1 = min(Int((p.hi.x - lo.x) / cell), w - 1)
            let j0 = max(Int((p.lo.y - lo.y) / cell), 0), j1 = min(Int((p.hi.y - lo.y) / cell), h - 1)
            if i1 < i0 || j1 < j0 { continue }
            for j in j0...j1 { for i in i0...i1 { b[j * w + i].append(Int32(k)) } }
        }
        buckets = b
    }

    public var isEmpty: Bool { polys.isEmpty }

    /// Indices of the polygons whose bounds hold `p` (plus a margin).
    public func candidates(_ p: SIMD2<Float>, margin: Float = 0) -> [Int32] {
        var out: [Int32] = []
        forEachCandidate(p, margin: margin) { k in if !out.contains(k) { out.append(k) } }
        return out
    }

    /// Visits the polygons whose bucket holds `p` (plus a margin), without allocating; a polygon spanning
    /// several buckets may be visited more than once. `body` returns true to stop.
    @inline(__always)
    public func forEachCandidate(_ p: SIMD2<Float>, margin: Float = 0, _ body: (Int32) -> Void) {
        guard !polys.isEmpty else { return }
        let i0 = Int((p.x - margin - origin.x) / cell), i1 = Int((p.x + margin - origin.x) / cell)
        let j0 = Int((p.y - margin - origin.y) / cell), j1 = Int((p.y + margin - origin.y) / cell)
        guard i1 >= 0, j1 >= 0, i0 < w, j0 < h else { return }
        for j in max(j0, 0)...min(j1, h - 1) {
            for i in max(i0, 0)...min(i1, w - 1) {
                for k in buckets[j * w + i] { body(k) }
            }
        }
    }

    /// The first polygon containing `p`.
    public func first(containing p: SIMD2<Float>) -> Int? {
        var hit: Int?
        forEachCandidate(p) { k in
            if hit == nil, polys[Int(k)].contains(p) { hit = Int(k) }
        }
        return hit
    }

    public func contains(_ p: SIMD2<Float>) -> Bool { first(containing: p) != nil }

    /// Smallest signed distance to any polygon within `band` of `p` (negative inside), else `band`.
    public func signedDistance(_ p: SIMD2<Float>, band: Float) -> Float {
        var best = band
        forEachCandidate(p, margin: band) { k in
            let poly = polys[Int(k)]
            guard poly.inBounds(p, margin: band) else { return }
            best = min(best, poly.signedDistance(p))
        }
        return best
    }
}

/// A signed distance to the edge of a set of polygons (negative inside), sampled on a fine grid and clamped
/// to ±band. Built with a scanline fill for the sign and by stamping each edge for the distance.
struct DistanceField: Sendable {
    let origin: SIMD2<Float>
    let cell: Float
    let w: Int
    let h: Int
    let band: Float
    private let values: [Float]

    init(_ polys: [GroundPolygon], band: Float, cell: Float) {
        self.band = band
        self.cell = cell
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for p in polys { lo = simd_min(lo, p.lo); hi = simd_max(hi, p.hi) }
        if polys.isEmpty { lo = .zero; hi = .zero }
        lo -= SIMD2(repeating: band + cell)
        hi += SIMD2(repeating: band + cell)
        origin = lo
        w = max(2, Int((hi.x - lo.x) / cell) + 2)
        h = max(2, Int((hi.y - lo.y) / cell) + 2)
        var inside = [Bool](repeating: false, count: w * h)
        // Sign: even-odd scanline fill, one row of cell centres at a time.
        for poly in polys {
            let n = poly.pts.count
            let j0 = max(Int((poly.lo.y - lo.y) / cell), 0), j1 = min(Int((poly.hi.y - lo.y) / cell) + 1, h - 1)
            guard j1 >= j0 else { continue }
            var xs: [Float] = []
            for j in j0...j1 {
                let y = lo.y + Float(j) * cell
                xs.removeAll(keepingCapacity: true)
                for i in 0..<n {
                    let a = poly.pts[i], b = poly.pts[(i + 1) % n]
                    if (a.y > y) != (b.y > y) { xs.append(a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)) }
                }
                xs.sort()
                var k = 0
                while k + 1 < xs.count {
                    let i0 = max(Int((xs[k] - lo.x) / cell) + 1, 0), i1 = min(Int((xs[k + 1] - lo.x) / cell), w - 1)
                    if i1 >= i0 { for i in i0...i1 { inside[j * w + i].toggle() } }
                    k += 2
                }
            }
        }
        var dist = [Float](repeating: band, count: w * h)
        // Magnitude: every edge stamps the cells within `band` of it.
        let reach = Int(band / cell) + 1
        for poly in polys {
            let n = poly.pts.count
            for i in 0..<n {
                let a = poly.pts[i], b = poly.pts[(i + 1) % n]
                let ab = b - a
                let l2 = max(simd_dot(ab, ab), 1e-6)
                let elo = simd_min(a, b), ehi = simd_max(a, b)
                let i0 = max(Int((elo.x - lo.x) / cell) - reach, 0), i1 = min(Int((ehi.x - lo.x) / cell) + reach, w - 1)
                let j0 = max(Int((elo.y - lo.y) / cell) - reach, 0), j1 = min(Int((ehi.y - lo.y) / cell) + reach, h - 1)
                guard i1 >= i0, j1 >= j0 else { continue }
                for j in j0...j1 {
                    let y = lo.y + Float(j) * cell
                    for ii in i0...i1 {
                        let p = SIMD2(lo.x + Float(ii) * cell, y)
                        let t = min(max(simd_dot(p - a, ab) / l2, 0), 1)
                        let d = simd_distance(p, a + ab * t)
                        let idx = j * w + ii
                        if d < dist[idx] { dist[idx] = d }
                    }
                }
            }
        }
        for i in dist.indices where inside[i] { dist[i] = -dist[i] }
        values = dist
    }

    /// Bilinear sample; outside the grid it's `band` (far from the water).
    func sample(_ p: SIMD2<Float>) -> Float {
        let gx = (p.x - origin.x) / cell, gy = (p.y - origin.y) / cell
        guard gx >= 0, gy >= 0, gx < Float(w - 1), gy < Float(h - 1) else { return band }
        let i = Int(gx), j = Int(gy)
        let fx = gx - Float(i), fy = gy - Float(j)
        let i00 = j * w + i
        let a = values[i00] + (values[i00 + 1] - values[i00]) * fx
        let b = values[i00 + w] + (values[i00 + w + 1] - values[i00 + w]) * fx
        return a + (b - a) * fy
    }
}

/// Grid cells within `reach` of any of a set of footprints, as bits: a cheap "is this near one of them".
struct GroundMask: Sendable {
    private let origin: SIMD2<Float>
    private let cell: Float
    private let w: Int
    private let h: Int
    private let bits: [UInt8]

    init(_ rings: [[SIMD2<Float>]], reach: Float, cell: Float) {
        self.cell = cell
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for r in rings { for p in r { lo = simd_min(lo, p); hi = simd_max(hi, p) } }
        guard lo.x < hi.x else { origin = .zero; w = 0; h = 0; bits = []; return }
        lo -= SIMD2(repeating: reach + cell)
        hi += SIMD2(repeating: reach + cell)
        origin = lo
        w = Int(((hi.x - lo.x) / cell).rounded(.up)) + 1
        h = Int(((hi.y - lo.y) / cell).rounded(.up)) + 1
        var b = [UInt8](repeating: 0, count: w * h)
        for r in rings where r.count >= 3 {
            let poly = GroundPolygon(r)
            let i0 = max(Int(((poly.lo.x - reach) - origin.x) / cell), 0), i1 = min(Int(((poly.hi.x + reach) - origin.x) / cell) + 1, w - 1)
            let j0 = max(Int(((poly.lo.y - reach) - origin.y) / cell), 0), j1 = min(Int(((poly.hi.y + reach) - origin.y) / cell) + 1, h - 1)
            guard i0 <= i1, j0 <= j1 else { continue }
            for j in j0...j1 {
                for i in i0...i1 where b[j * w + i] == 0 {
                    let c = origin + SIMD2(Float(i) + 0.5, Float(j) + 0.5) * cell
                    if poly.contains(c) || poly.edgeDistance(c) < reach { b[j * w + i] = 1 }
                }
            }
        }
        bits = b
    }

    func contains(_ p: SIMD2<Float>) -> Bool {
        let i = Int(((p.x - origin.x) / cell).rounded(.down)), j = Int(((p.y - origin.y) / cell).rounded(.down))
        guard i >= 0, j >= 0, i < w, j < h else { return false }
        return bits[j * w + i] != 0
    }
}

// MARK: - In the world

/// A city's data laid into one course's world coordinates, with the lookups the terrain and the builders need.
public struct CityWorld: Sendable {
    public struct Building: Sendable {
        public var ring: [SIMD2<Float>]
        public var height: Float
        public var minHeight: Float
        public var style: Int
        public var hipped: Bool
        public var name: String?
        /// 0 as styled; 1 a house or terrace (pitched roof over walls to the eaves); 2 a church; 3 a shop parade's
        /// single-storey extension over a front garden (`ShopParades`, made here rather than read from the data).
        public var kind: Int
        /// A period terrace or mansion block, by its city's kit (`isPeriod`).
        public var period = false
        /// How high the tallest part standing on its roof reaches, in metres; 0 for none.
        public var carries: Float = 0
    }
    public struct Bridge: Sendable {
        public var name: String
        var kind: String
        public var line: [SIMD2<Float>]
        public var ridden: Bool
    }
    /// A railway line in world metres: the rails' height above the ground at each point (see `CityData.Rail`).
    public struct Rail: Sendable {
        public var line: [SIMD2<Float>]
        public var rise: [Float]
        public var bridge: Bool
        public var service: Bool
    }
    public struct Platform: Sendable {
        public var ring: [SIMD2<Float>]
        public var rise: Float
        public var covered: Bool
    }

    public let buildings: [Building]
    /// The blocks further back (`CityData.backdrop`), drawn and nothing more.
    public let backdrop: [Building]
    /// The river's water, as polygons, and a fine signed distance to its banks.
    public let river: [GroundPolygon]
    let riverCentre: [SIMD2<Float>]
    let riverField: DistanceField?
    public let lakes: PolygonIndex
    /// Each lake's water level (ground at its middle, less a little), by lake index.
    public let greens: PolygonIndex
    public struct Tree: Sendable {
        public var at: SIMD2<Float>
        public var height: Float
        public var spread: Float
        public var kind: Int
    }
    public let trees: [Tree]
    /// Whether the trees are surveyed ones (each with its real height), so the roadside needn't plant its own.
    public let treesSurveyed: Bool
    public let bridges: [Bridge]
    public let rails: [Rail]
    public let platforms: [Platform]
    /// Residential land, where the ground behind the street's pavement is gardens, and paved land.
    let gardens: PolygonIndex
    let paved: PolygonIndex
    /// The ground within a garden's reach of a house we know is a house, or of a period terrace or mansion block (front
    /// gardens and back gardens): only there does residential land turn to gardens; where the data has no houses it's
    /// rough ground, yards and hedges.
    let houseGround: GroundMask
    /// The ground within a yard's reach of any building: past it, land the data says nothing of is rough ground, not paving
    /// (`WorldModel.cityLook`).
    let builtGround: GroundMask
    /// Footprints of hand-built landmarks (tag = index into `footprintKinds`).
    public let footprints: PolygonIndex
    let footprintKinds: [String]
    /// Every building's footprint, for keeping trees and street furniture out of them.
    public let buildingsIndex: PolygonIndex
    /// Tube entrances and railway stations: sign position (world x/z) and the yaw that turns a sign to face the road.
    public let stations: [(kind: String, name: String, at: SIMD2<Float>, yaw: Float)]
    /// Walled grounds, as rings in world metres.
    public let walls: [[SIMD2<Float>]]
    /// Islands in the lakes, and every street in the box with its half width.
    public let islands: PolygonIndex
    public let streets: StreetIndex
    /// The streets within sight of a course, as lines in world metres with their half widths, for the tarmac.
    public let nearStreets: [(line: [SIMD2<Float>], halfWidth: Float)]
    /// The street furniture, railings, pitches and shop fronts along the ridden roads (`CityDetail`), when the map
    /// bundles them.
    public let detail: CityDetail.World?
    /// Open parkland (`CityData.parkland`): its roads are park roads, with no pavements, lamps or street life.
    let parkland: PolygonIndex
    /// How far a point is inside the parkland's edge (`betweenRoads`); nil in a city without any.
    private let parklandField: DistanceField?
    /// Whether the phone boxes are the real ones from the data, so the roadside needn't make up its own.
    public var phonesSurveyed: Bool { detail != nil }

    init(_ data: CityData, design: RouteDesign, map: RouteMap) {
        func w(_ m: SIMD2<Double>) -> SIMD2<Float> { map.world(design.unit(metres: m)) }
        func ring(_ r: [SIMD2<Double>]) -> [SIMD2<Float>] { r.map(w) }
        let period = PeriodKit(MapKits.kit(design.dataFile))
        // The footprints clear of the road you ride (RoadTrim).
        let ridden = RoadIndex(route: map, margin: 60)
        var mapped = data.buildings.map {
            var b = Building(ring: RoadTrim.trimmed(ring($0.ring), ridden), height: Float($0.height), minHeight: Float($0.minHeight), style: $0.style, hipped: $0.hipped, name: $0.name, kind: $0.kind)
            b.period = period.map(b.isPeriod) ?? false
            return b
        }
        // What stands on each block's roof: its middle, and its corners a quarter of the way in, over the block (as
        // `CityBuild.standing` has it; a crescent's middle isn't over it).
        let raised = mapped.filter { $0.minHeight >= 0.5 && $0.ring.count >= 3 }.map { b in
            let c = b.ring.reduce(.zero, +) / Float(b.ring.count)
            return (at: c, reach: b.ring.reduce(Float(0)) { max($0, simd_distance($1, c)) }, foot: b.minHeight, top: b.height, probes: [c] + b.ring.map { $0 + (c - $0) * 0.25 })
        }
        for i in mapped.indices where mapped[i].minHeight < 0.5 && mapped[i].kind == 0 && mapped[i].ring.count >= 3 {
            let b = mapped[i], c = b.ring[0], reach = b.ring.reduce(Float(0)) { max($0, simd_distance($1, c)) }
            var poly: GroundPolygon?
            for r in raised where r.foot <= b.height + 0.5 && r.top > max(b.height, b.carries) && simd_distance_squared(r.at, c) < (reach + r.reach) * (reach + r.reach) {
                let p = poly ?? GroundPolygon(b.ring)
                poly = p
                if r.probes.count(where: { p.contains($0) }) * 2 >= r.probes.count { mapped[i].carries = r.top }
            }
            // (A low block with a taller one on it is that one's podium, not a terrace.)
            if let period, mapped[i].period, mapped[i].carries >= b.height + period.carries { mapped[i].period = false }
        }
        backdrop = data.backdrop.map { Building(ring: ring($0.ring), height: Float($0.height), minHeight: 0, style: $0.style, hipped: $0.hipped, name: nil, kind: 0) }
        river = data.river.map { GroundPolygon(ring($0)) }
        riverCentre = ring(data.riverCentre)
        riverField = river.isEmpty ? nil : DistanceField(river, band: 90, cell: 5)
        lakes = PolygonIndex(data.lakes.map { GroundPolygon(ring($0.ring), name: $0.name) })
        greens = PolygonIndex(data.greens.map { GroundPolygon(ring($0.ring), name: $0.name) })
        trees = data.trees.map { Tree(at: w($0.at), height: Float($0.height), spread: Float($0.spread), kind: $0.kind) }
        treesSurveyed = data.trees.contains { $0.height > 0 }
        bridges = data.bridges.map { Bridge(name: $0.name, kind: $0.kind, line: ring($0.line), ridden: $0.ridden) }
        rails = data.rails.map { Rail(line: ring($0.line), rise: $0.rise.map { Float($0) }, bridge: $0.bridge, service: $0.service) }
        platforms = data.platforms.map { Platform(ring: ring($0.ring), rise: Float($0.rise), covered: $0.covered) }
        gardens = PolygonIndex(data.gardens.map { GroundPolygon(ring($0), name: "gardens") }, cell: 120)
        paved = PolygonIndex(data.paved.map { GroundPolygon(ring($0), name: "paved") }, cell: 120)
        houseGround = GroundMask(mapped.filter { $0.kind == 1 || $0.period }.map(\.ring), reach: 22, cell: 6)
        builtGround = GroundMask(mapped.map(\.ring), reach: 12, cell: 6)
        var kinds: [String] = []
        footprints = PolygonIndex(data.footprints.map { f in
            if !kinds.contains(f.kind) { kinds.append(f.kind) }
            return GroundPolygon(ring(f.ring), name: f.kind, tag: kinds.firstIndex(of: f.kind)!)
        })
        footprintKinds = kinds
        stations = data.stations.map { st in
            let b = Float(st.bearing) * .pi / 180
            let toRoad = SIMD2(sin(b), -cos(b))   // east, south
            return (kind: st.kind, name: st.name, at: w(st.at), yaw: atan2(toRoad.x, toRoad.y))
        }
        walls = data.walls.map { ring($0.ring) }
        islands = PolygonIndex(data.islands.map { GroundPolygon(ring($0), name: "island") })
        parkland = PolygonIndex(data.parkland.map { GroundPolygon(ring($0), name: "parkland") }, cell: 250)
        parklandField = parkland.isEmpty ? nil : DistanceField(parkland.polys, band: 64, cell: 8)
        let k = Float(map.scale / design.dataSize)
        streets = StreetIndex(data.streets.map { (line: ring($0.line), halfWidth: Float($0.halfWidth) * k) })
        nearStreets = data.streets.filter(\.near).map { (line: ring($0.line), halfWidth: Float($0.halfWidth) * k) }
        // The shop parades' single-storey extensions over the old front gardens (ShopParades), as buildings of their
        // own, with the shops' fronts moved onto them.
        var detail = CityDetail.load(design).map { CityDetail.World($0, scale: k, place: w) }
        var all = mapped
        if let shops = detail?.shops, let kit = ShopParades.Kit(MapKits.kit(design.dataFile)) {
            let parades = ShopParades.build(kit: kit, buildings: mapped, index: PolygonIndex(mapped.map { GroundPolygon($0.ring) }, cell: 80), shops: shops,
                                            map: map, streets: streets, greens: greens, landmarks: footprints)
            all += parades.buildings
            detail?.shops = parades.shops
            if LaunchFlags.perf { print("[city] shop parades: \(parades.units) units in \(parades.buildings.count) extensions") }
        }
        buildings = all
        buildingsIndex = PolygonIndex(all.map { GroundPolygon($0.ring) }, cell: 80)
        self.detail = detail
        if LaunchFlags.perf {
            let probe = buildings.first?.ring.first ?? .zero
            print("[city] streets \(data.streets.count) islands \(data.islands.count) walls \(data.walls.count); nearest street to a building corner: \(String(describing: streets.nearest(probe, within: 40)))")
        }
    }

    /// Signed distance to the river bank (negative in the water), within ±90 m.
    public func bankDistance(_ p: SIMD2<Float>) -> Float { riverField?.sample(p) ?? 90 }

    /// Whether `p` lies along one of the river's bridges (the data's bank-to-bank lines, ridden or not).
    public func nearBridge(_ p: SIMD2<Float>, within: Float) -> Bool {
        for br in bridges {
            for i in 0..<(br.line.count - 1) {
                let a = br.line[i], b = br.line[i + 1]
                let ab = b - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                if simd_distance_squared(p, a + ab * t) < within * within { return true }
            }
        }
        return false
    }

    public func inRiver(_ p: SIMD2<Float>) -> Bool { bankDistance(p) < 0 }

    /// Whether a point is in open parkland, where a road is a park road (no pavement, kerb, lamps or street life).
    public func inParkland(_ p: SIMD2<Float>) -> Bool { !parkland.isEmpty && parkland.contains(p) }

    /// How far the ground at a point ramps between the roads near it rather than keeping to the nearest one's height (0–1):
    /// all the way in open parkland, whose hills are its own, coming in over the 60 m inside its edge; nowhere in the streets.
    public func betweenRoads(_ p: SIMD2<Float>) -> Float { parklandField.map { sstep(0, 60, -$0.sample(p)) } ?? 0 }

    /// Whether a point is inside a hand-built landmark's footprint.
    public func inLandmark(_ p: SIMD2<Float>, margin: Float = 0) -> Bool {
        for k in footprints.candidates(p, margin: margin) {
            let poly = footprints.polys[Int(k)]
            if poly.contains(p) || (margin > 0 && poly.inBounds(p, margin: margin) && poly.edgeDistance(p) < margin) { return true }
        }
        return false
    }
}

extension CityWorld {
    /// Which of a city's plain blocks are period terraces and mansion blocks, from its kit (`CityKit.periodNumbers`):
    /// on London's streets, stucco or brick, two to about eight storeys, and as narrow as a row of houses. Nil where the
    /// kit marks no style `period` (or there's no kit): none are.
    struct PeriodKit: Sendable {
        var styles: Set<Int>
        var heights: ClosedRange<Float>
        /// The footprint's area over its length, at most.
        var depth: Float
        var length: Float
        /// A part this much taller standing on its roof makes it a podium (`period.carries`).
        var carries: Float

        init?(_ kit: CityKit?) {
            guard let kit else { return nil }
            let styles = Set(kit.styles.indices.filter { kit.styles[$0].period })
            let n = kit.numbers
            guard !styles.isEmpty, let low = n["period.low"], let high = n["period.high"], let depth = n["period.depth"],
                  let length = n["period.length"], low <= high else { return nil }
            self.styles = styles
            heights = low...high
            self.depth = depth
            self.length = length
            carries = n["period.carries"] ?? .infinity
        }
    }
}

extension CityWorld.Building {
    /// A plain block of one of the kit's `period` styles, unnamed, as tall as its `period` heights and as narrow as a row
    /// of houses or a mansion block (the footprint's area over the length of the box along its longest wall at most its
    /// `period.depth`): most likely a Victorian or Edwardian terrace or mansion block, which `CityBuild.terraceBlock`
    /// draws as one, with gardens round it. `CityWorld` works it out once, into `period`.
    func isPeriod(_ kit: CityWorld.PeriodKit) -> Bool {
        guard kind == 0, minHeight < 0.5, kit.styles.contains(style), name == nil, kit.heights.contains(height), ring.count >= 3 else { return false }
        var best: (l: Float, u: SIMD2<Float>) = (-1, SIMD2(1, 0))
        var area: Float = 0
        for i in ring.indices {
            let p = ring[i], q = ring[(i + 1) % ring.count]
            area += p.x * q.y - q.x * p.y
            let l = simd_distance(p, q)
            if l > best.l { best = (l, (q - p) / max(l, 1e-6)) }
        }
        let u = best.u, v = SIMD2(-u.y, u.x)
        var ulo = Float.greatestFiniteMagnitude, uhi = -ulo, vlo = ulo, vhi = -ulo
        for p in ring {
            let a = simd_dot(p, u), b = simd_dot(p, v)
            ulo = min(ulo, a); uhi = max(uhi, a); vlo = min(vlo, b); vhi = max(vhi, b)
        }
        let length = max(uhi - ulo, vhi - vlo)
        return abs(area) / 2 / max(length, 1) <= kit.depth && length >= kit.length
    }
}
