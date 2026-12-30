import BikarCore
import Foundation
import simd

/// OpenStreetMap's walls and hedges beside the routes, where they really are. Each follows its own line on the ground
/// (`drape` faces); one that hugs the ride's road is set out to the verge, since the road Bikar draws is wider than most
/// lanes. They open where a side road or a path goes through, and stop at a building.
enum OSMBarriers {
    struct Run: Sendable {
        var hedge: Bool
        /// Its height over the ground (metres).
        var height: Double
        var pts: [P2]
    }

    /// How far from the route they're brought in; further off, the country's own hedgerows do.
    static let reach = 60.0
    /// The nearest a barrier stands to the middle of the ride's road: where Bikar's own walls stand.
    static let verge = 7.4
    /// A hedge has leaves this near the road, and its shape alone further off.
    static let leafy = 28.0
    static let step = 3.0

    static let wall = "drape-osm-wall", hedge = "drape-osm-hedge", leaves = "leaves"

    static func isBarrier(_ t: [String: String]) -> Bool {
        ["wall", "hedge", "retaining_wall", "city_wall"].contains(t["barrier"] ?? "")
    }

    /// The runs near the routes. `ribbons`: the side roads and paths they open for; `blocked`: where nothing can stand (a
    /// building).
    static func runs(_ lines: [OSMWorld.Line], route: SegmentIndex, ribbons: [OSMRoads.Ribbon], blocked: (P2) -> Bool) -> [Run] {
        let ways = Dictionary(grouping: ribbons, by: \.width).sorted { $0.key < $1.key }.map { (half: $0.key / 2, index: SegmentIndex(lines: $0.value.map(\.pts), cell: 40)) }
        /// A point set out `least` from the line it's beside.
        func out(_ p: P2, _ hit: (distance: Double, point: P2, direction: P2), _ least: Double) -> P2? {
            guard hit.distance > 0.8 else { return nil }
            return hit.point + (p - hit.point) / hit.distance * least
        }
        func place(_ p: P2, along d: P2) -> P2? {
            guard let hit = route.nearest(p, within: reach) else { return nil }
            var q = p
            if hit.distance < verge {
                guard let set = out(p, hit, verge), route.distance(set, within: verge) > verge - 0.6 else { return nil }
                q = set
            }
            for way in ways {
                let least = way.half + 0.5
                guard let near = way.index.nearest(q, within: least) else { continue }
                // Beside a lane it stands at the lane's edge; across one, it opens.
                guard abs(simd_dot(near.direction, d)) > 0.8, let set = out(q, near, least) else { return nil }
                q = set
            }
            return route.distance(q, within: verge) < verge - 0.6 || blocked(q) ? nil : q
        }
        var runs: [Run] = []
        for line in lines {
            let hedge = line.kind == "hedge"
            let height = min(max(line.tags["height"].flatMap(OSMBuildings.metres) ?? (hedge ? 1.5 : 1.1), 0.5), 3)
            let pts = Geo2.densify(Geo2.simplify(line.pts, tolerance: 0.3), step: step)
            var piece: [P2] = []
            func flush() {
                if piece.count >= 2, Geo2.length(piece) >= 4 { runs.append(Run(hedge: hedge, height: height, pts: piece)) }
                piece = []
            }
            for i in pts.indices {
                let d = pts[min(i + 1, pts.count - 1)] - pts[max(i - 1, 0)]
                guard simd_length(d) > 1e-6, let q = place(pts[i], along: simd_normalize(d)) else { flush(); continue }
                if let last = piece.last {
                    let gap = simd_distance(last, q)
                    if gap < 0.3 { continue }
                    // Set out to the other side of the road: it crossed there.
                    if gap > 3 * step || route.distance((last + q) / 2, within: 5) < 5 { flush() }
                }
                piece.append(q)
            }
            flush()
        }
        return runs
    }

    /// Triangles `draw` makes of a run, at most.
    static func triangles(_ r: Run, far: Bool) -> Int { (r.pts.count - 1) * (r.hedge ? (far ? 6 : 34) : (far ? 0 : 10)) + 8 }

    /// One run's piece into a model whose origin is `origin`. `part` numbers the hedges' leaves, each length of them a part on its own
    /// ground. `far`: a hedge's plain shape, and no walls (they're lost in the grass from there).
    static func draw(_ r: Run, origin: P2, route: SegmentIndex, far: Bool, part: inout Int, walls: inout Mesh, hedges: inout Mesh, leaves: inout [Leaves]) {
        if far {
            guard r.hedge else { return }
            var f = r
            f.pts = stride(from: 0, to: r.pts.count, by: 3).map { r.pts[$0] }
            if f.pts.last != r.pts.last { f.pts.append(r.pts[r.pts.count - 1]) }
            return core(f, origin: origin, route: route, simple: true, into: &hedges)
        }
        guard r.hedge else { return stone(r, origin: origin, into: &walls) }
        core(r, origin: origin, route: route, simple: false, into: &hedges)
        for (a, b) in zip(r.pts, r.pts.dropFirst()) where route.distance((a + b) / 2, within: leafy) < leafy {
            leaves.append(Leaves(a, b, height: r.height, index: part))
            part += 1
        }
    }

    /// A mesh as it's gathered.
    struct Mesh {
        var positions: [SIMD3<Double>] = []
        var colours: [SIMD3<Double>] = []
        var triangles: [Int] = []

        /// A face of four corners of its own, wound to face `out`.
        mutating func quad(_ p: [SIMD3<Double>], _ c: [SIMD3<Double>], out: SIMD3<Double>) {
            let n = positions.count
            positions += p
            colours += c
            let facing = simd_dot(simd_cross(p[1] - p[0], p[2] - p[0]) + simd_cross(p[2] - p[0], p[3] - p[0]), out) >= 0
            triangles += facing ? [n, n + 1, n + 2, n, n + 2, n + 3] : [n, n + 2, n + 1, n, n + 3, n + 2]
        }
    }

    /// 0–1 by the spot, so two pieces that meet at a square's edge agree.
    static func roll(_ p: P2, _ salt: Double) -> Double {
        let v = sin((p.x * 10).rounded() * 1.29898 + (p.y * 10).rounded() * 7.8233 + salt * 3.7719) * 43758.5453
        return v - v.rounded(.down)
    }

    /// A profile swept along a run: `profile` gives each point's section as (across, height, colour), left to right.
    private static func sweep(_ r: Run, origin: P2, into m: inout Mesh, _ profile: (P2) -> [(Double, Double, SIMD3<Double>)]) {
        let sections = r.pts.map(profile)
        guard let n = sections.first?.count, r.pts.count >= 2 else { return }
        // Each corner on its own line beside the run, so bends are mitred.
        let lefts = Geo2.offset(r.pts, 1).enumerated().map { $0.element - r.pts[$0.offset] }
        func corner(_ i: Int, _ k: Int) -> SIMD3<Double> {
            let s = sections[i][k], p = r.pts[i] - origin - lefts[i] * s.0
            return SIMD3(p.x, s.1, p.y)
        }
        for i in 0..<(r.pts.count - 1) {
            let middle = (r.pts[i] + r.pts[i + 1]) / 2 - origin
            for k in 0..<(n - 1) {
                let q = [corner(i, k), corner(i + 1, k), corner(i + 1, k + 1), corner(i, k + 1)]
                let c = (q[0] + q[1] + q[2] + q[3]) / 4
                m.quad(q, [sections[i][k].2, sections[i + 1][k].2, sections[i + 1][k + 1].2, sections[i][k + 1].2],
                       out: SIMD3(c.x - middle.x, c.y - 0.4, c.z - middle.y))
            }
        }
        for (i, j) in [(0, 1), (r.pts.count - 1, r.pts.count - 2)] {
            let away = r.pts[i] - r.pts[j]
            for k in 0..<(n / 2) where n - 1 - k > k + 1 {
                m.quad([corner(i, k), corner(i, k + 1), corner(i, n - 2 - k), corner(i, n - 1 - k)],
                       [sections[i][k].2, sections[i][k + 1].2, sections[i][n - 2 - k].2, sections[i][n - 1 - k].2], out: SIMD3(away.x, 0, away.y))
            }
        }
    }

    /// A stone wall: two faces leaning in, under a cope a little proud of them.
    private static func stone(_ r: Run, origin: P2, into m: inout Mesh) {
        sweep(r, origin: origin, into: &m) { p in
            let h = r.height + (roll(p, 1) - 0.5) * 0.12, shade = 0.86 + 0.2 * roll(p, 2)
            let stone = OSMColour.rgb(roll(p, 3) < 0.5 ? 0xAEAA9C : 0xBDB7A4) * shade
            return [(-0.3, -0.4, stone * 0.7), (-0.24, h - 0.14, stone), (-0.2, h, stone * 1.06),
                    (0.2, h, stone * 1.06), (0.24, h - 0.14, stone), (0.3, -0.4, stone * 0.7)]
        }
    }

    /// A hedge's body: broad at its shoulders, uneven along its top; slighter where it has leaves, which stand round it.
    private static func core(_ r: Run, origin: P2, route: SegmentIndex, simple: Bool, into m: inout Mesh) {
        let low = OSMColour.rgb(0x2C4820), high = OSMColour.rgb(0x4D7030)
        sweep(r, origin: origin, into: &m) { p in
            let leafed = !simple && route.distance(p, within: leafy) < leafy
            let h = r.height * (0.9 + 0.2 * roll(p, 4)) * (leafed ? 0.85 : 1), w = (0.45 + 0.2 * roll(p, 5)) * (leafed ? 0.6 : 1), shade = 0.88 + 0.24 * roll(p, 6)
            if simple { return [(-w, -0.4, low), (-w * 0.8, h, high * shade), (w * 0.8, h, high * shade), (w, -0.4, low)] }
            return [(-w * 0.75, -0.4, low * 0.8), (-w, h * 0.6, (low + high) / 2 * shade), (-w * 0.6, h, high * shade),
                    (w * 0.6, h, high * shade), (w, h * 0.6, (low + high) / 2 * shade), (w * 0.75, -0.4, low * 0.8)]
        }
    }

    /// The leaves over a length of hedge, as cards of Bikar's leaf texture round its body.
    struct Leaves {
        var index: Int
        var middle: P2
        var positions: [SIMD3<Double>] = []
        var colours: [SIMD3<Double>] = []
        var normals: [SIMD3<Double>] = []
        var uvs: [SIMD2<Double>] = []
        var sways: [Double] = []
        var triangles: [Int] = []

        init(_ a: P2, _ b: P2, height: Double, index: Int) {
            self.index = index
            middle = (a + b) / 2
            let along = simd_normalize(b - a), left = P2(along.y, -along.x), length = simd_distance(a, b)
            let n = max(Int((length / 0.75).rounded()), 1)
            for k in 0..<n {
                let at = (Double(k) + 0.5) / Double(n) * length - length / 2
                // Either side of it and over its top.
                for (row, side) in [-1.0, 1, 0].enumerated() {
                    let seed = a + along * (Double(k) * 0.75), r1 = roll(seed, 11 + Double(row)), r2 = roll(seed, 17 + Double(row)), r3 = roll(seed, 23 + Double(row))
                    let c = along * (at + (r1 - 0.5) * 0.4) + left * (side * 0.48)
                    let centre = SIMD3(c.x, side == 0 ? height * (0.94 + 0.12 * r2) : height * (0.42 + 0.2 * r2), c.y)
                    let out = simd_normalize(SIMD3(left.x * side, side == 0 ? 1 : 0.45, left.y * side) + SIMD3(along.x, 0, along.y) * (r3 - 0.5) * 0.7)
                    let u = simd_normalize(simd_cross(SIMD3(0.01, 1, 0.02), abs(out.y) > 0.95 ? SIMD3(along.x, 0, along.y) : out)), v = simd_cross(out, u)
                    let size = 0.5 + 0.14 * r1, turn = r2 * 1.2 - 0.6
                    let p = (u * cos(turn) + v * sin(turn)) * size, q = (v * cos(turn) - u * sin(turn)) * size
                    let green = OSMColour.rgb(r3 < 0.5 ? 0x4D7A33 : 0x5C8038) * (side == 0 ? 1.05 : 0.85) * (0.9 + 0.2 * r1)
                    let base = positions.count
                    for (corner, uv) in [(-p - q, SIMD2(0.015, 0.515)), (p - q, SIMD2(0.485, 0.515)), (p + q, SIMD2(0.485, 0.985)), (-p + q, SIMD2(0.015, 0.985))] {
                        positions.append(centre + corner)
                        colours.append(green)
                        // As a crown's: out from its middle, so it's lit as one round mass.
                        normals.append(simd_normalize(out + corner * 0.5))
                        uvs.append(uv)
                        sways.append(0.12)
                    }
                    triangles += [base, base + 1, base + 2, base, base + 2, base + 3]
                }
            }
        }

        func write(_ obj: inout OBJText, origin: P2) {
            let p = middle - origin
            obj.part("stand-h\(index)", pivot: SIMD3(p.x, 0, p.y))
            obj.mesh(OSMBarriers.leaves, positions: positions, colours: colours, uvs: uvs, triangles: triangles, normals: normals, sways: sways)
        }
    }

    /// Circles that keep Bikar's own field walls, hedges and trees off the mapped ones by the road (its own stand at the same
    /// verge), none reaching the road.
    static func clearings(_ runs: [Run], route: SegmentIndex, limit: Int) -> [(P2, Double)] {
        var out: [(d: Double, p: P2)] = []
        for r in runs {
            for p in Geo2.densify(r.pts, step: 3.5) {
                let d = route.distance(p, within: 14)
                if d < 14, !out.suffix(3).contains(where: { simd_distance($0.p, p) < 2.5 }) { out.append((d, p)) }
            }
        }
        return out.sorted { $0.d < $1.d }.prefix(limit).map { ($0.p, 3) }
    }
}
