import Foundation
import simd

/// A point in the map's metres (x east, y south).
typealias P2 = SIMD2<Double>

/// Plane geometry for OpenStreetMap's shapes in the map's metres: areas, containment, simplifying, clipping, rings from
/// ways, oriented boxes and triangulating footprints.
///
/// Orientation: in the map's frame (x east, y south) a ring whose shoelace sum is negative runs anticlockwise on a
/// north-up map, so its walls (edge a→b, quad a, b, b up, a up) face out and its roof's triangles face up in a model's
/// frame (x east, y up, z south). `Geo2.anticlockwise` turns any ring that way.
enum Geo2 {
    static func signedArea(_ r: [P2]) -> Double {
        guard r.count >= 3 else { return 0 }
        var s = 0.0
        for i in r.indices {
            let a = r[i], b = r[(i + 1) % r.count]
            s += a.x * b.y - b.x * a.y
        }
        return s / 2
    }

    static func area(_ r: [P2]) -> Double { abs(signedArea(r)) }

    /// The ring without a repeated closing point, anticlockwise on a north-up map (negative shoelace in x east, y south).
    static func anticlockwise(_ ring: [P2]) -> [P2] {
        var r = ring
        if r.count > 1, r.first == r.last { r.removeLast() }
        if signedArea(r) > 0 { r.reverse() }
        return r
    }

    /// The area-weighted middle of a ring.
    static func centroid(_ r: [P2]) -> P2 {
        let a = signedArea(r)
        guard abs(a) > 1e-9 else { return r.reduce(.zero, +) / Double(max(r.count, 1)) }
        var c = P2.zero
        for i in r.indices {
            let p = r[i], q = r[(i + 1) % r.count]
            let k = p.x * q.y - q.x * p.y
            c += (p + q) * k
        }
        return c / (6 * a)
    }

    static func contains(_ r: [P2], _ p: P2) -> Bool {
        var inside = false
        var j = r.count - 1
        for i in r.indices {
            let a = r[i], b = r[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    static func bounds(_ pts: [P2]) -> (lo: P2, hi: P2) {
        var lo = P2(repeating: .greatestFiniteMagnitude), hi = -lo
        for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return (lo, hi)
    }

    static func segmentDistance(_ p: P2, _ a: P2, _ b: P2) -> Double {
        let ab = b - a
        let t = simd_clamp(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-12), 0, 1)
        return simd_distance(p, a + ab * t)
    }

    /// How far a point is from a ring's edge.
    static func edgeDistance(_ r: [P2], _ p: P2) -> Double {
        var best = Double.greatestFiniteMagnitude
        for i in r.indices { best = min(best, segmentDistance(p, r[i], r[(i + 1) % r.count])) }
        return best
    }

    /// Douglas–Peucker on an open line, keeping its ends.
    static func simplify(_ pts: [P2], tolerance: Double) -> [P2] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true
        keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            var worst = 0.0, at = -1
            for i in (a + 1)..<b {
                let d = segmentDistance(pts[i], pts[a], pts[b])
                if d > worst { worst = d; at = i }
            }
            if worst > tolerance, at > 0 {
                keep[at] = true
                stack.append((a, at))
                stack.append((at, b))
            }
        }
        return pts.indices.filter { keep[$0] }.map { pts[$0] }
    }

    /// A ring simplified (no closing point), split at its two furthest-apart points so it keeps its shape.
    static func simplifyRing(_ ring: [P2], tolerance: Double) -> [P2] {
        var r = ring
        if r.count > 1, r.first == r.last { r.removeLast() }
        guard r.count > 4 else { return r }
        var far = 0
        for i in r.indices where simd_distance_squared(r[i], r[0]) > simd_distance_squared(r[far], r[0]) { far = i }
        guard far > 0 else { return r }
        let a = simplify(Array(r[0...far]), tolerance: tolerance)
        let b = simplify(Array(r[far...]) + [r[0]], tolerance: tolerance)
        return Array(a.dropLast()) + Array(b.dropLast())
    }

    /// The pieces of a line inside a rectangle.
    static func clip(_ pts: [P2], lo: P2, hi: P2) -> [[P2]] {
        var out: [[P2]] = []
        var current: [P2] = []
        func inside(_ p: P2) -> Bool { p.x >= lo.x && p.x <= hi.x && p.y >= lo.y && p.y <= hi.y }
        for i in 0..<max(pts.count - 1, 0) {
            let a = pts[i], b = pts[i + 1]
            // Liang–Barsky.
            var t0 = 0.0, t1 = 1.0
            let d = b - a
            var ok = true
            for (p, q) in [(-d.x, a.x - lo.x), (d.x, hi.x - a.x), (-d.y, a.y - lo.y), (d.y, hi.y - a.y)] {
                if p == 0 {
                    if q < 0 { ok = false; break }
                } else {
                    let t = q / p
                    if p < 0 { t0 = max(t0, t) } else { t1 = min(t1, t) }
                    if t0 > t1 { ok = false; break }
                }
            }
            if !ok {
                if current.count >= 2 { out.append(current) }
                current = []
                continue
            }
            let pa = a + d * t0, pb = a + d * t1
            if current.isEmpty { current = [pa] } else if simd_distance(current.last!, pa) > 1e-6 {
                if current.count >= 2 { out.append(current) }
                current = [pa]
            }
            current.append(pb)
            if t1 < 1 || !inside(b) {
                if current.count >= 2 { out.append(current) }
                current = []
            }
        }
        if current.count >= 2 { out.append(current) }
        return out
    }

    /// A ring cut to a rectangle (Sutherland–Hodgman): what of it lies inside, its edge along the rectangle's where it
    /// was cut.
    static func clip(ring: [P2], lo: P2, hi: P2) -> [P2] {
        var out = ring
        let edges: [(inside: (P2) -> Bool, cross: (P2, P2) -> P2)] = [
            ({ $0.x >= lo.x }, { a, b in a + (b - a) * ((lo.x - a.x) / (b.x - a.x)) }),
            ({ $0.x <= hi.x }, { a, b in a + (b - a) * ((hi.x - a.x) / (b.x - a.x)) }),
            ({ $0.y >= lo.y }, { a, b in a + (b - a) * ((lo.y - a.y) / (b.y - a.y)) }),
            ({ $0.y <= hi.y }, { a, b in a + (b - a) * ((hi.y - a.y) / (b.y - a.y)) }),
        ]
        for e in edges {
            guard !out.isEmpty else { break }
            let input = out
            out = []
            var prev = input[input.count - 1]
            for cur in input {
                if e.inside(cur) {
                    if !e.inside(prev) { out.append(e.cross(prev, cur)) }
                    out.append(cur)
                } else if e.inside(prev) {
                    out.append(e.cross(prev, cur))
                }
                prev = cur
            }
        }
        return out
    }

    /// A line resampled so no step is longer than `step` metres (its own points kept).
    static func densify(_ pts: [P2], step: Double) -> [P2] {
        guard pts.count >= 2 else { return pts }
        var out = [pts[0]]
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let n = max(1, Int((simd_distance(a, b) / step).rounded(.up)))
            for k in 1...n { out.append(a + (b - a) * (Double(k) / Double(n))) }
        }
        return out
    }

    static func length(_ pts: [P2]) -> Double {
        var s = 0.0
        for i in 1..<max(pts.count, 1) { s += simd_distance(pts[i - 1], pts[i]) }
        return s
    }

    /// Closed rings made by joining ways end to end (a multipolygon's members): ends that meet within a centimetre
    /// join. Pieces that never close are closed straight across when they're nearly closed, otherwise left out.
    static func rings(_ ways: [[P2]]) -> [[P2]] {
        var open = ways.filter { $0.count >= 2 }
        var out: [[P2]] = []
        func same(_ a: P2, _ b: P2) -> Bool { simd_distance_squared(a, b) < 1e-4 }
        while !open.isEmpty {
            var ring = open.removeLast()
            var grew = true
            while !same(ring.first!, ring.last!) && grew {
                grew = false
                for (i, w) in open.enumerated() {
                    if same(ring.last!, w.first!) { ring += w.dropFirst(); open.remove(at: i); grew = true; break }
                    if same(ring.last!, w.last!) { ring += w.reversed().dropFirst(); open.remove(at: i); grew = true; break }
                    if same(ring.first!, w.last!) { ring = w + ring.dropFirst(); open.remove(at: i); grew = true; break }
                    if same(ring.first!, w.first!) { ring = w.reversed() + ring.dropFirst(); open.remove(at: i); grew = true; break }
                }
            }
            if same(ring.first!, ring.last!) || (ring.count >= 4 && simd_distance(ring.first!, ring.last!) < 20) {
                if same(ring.first!, ring.last!) { ring.removeLast() }
                if ring.count >= 3 { out.append(ring) }
            }
        }
        return out
    }

    static func convexHull(_ pts: [P2]) -> [P2] {
        let p = pts.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard p.count > 2 else { return p }
        func cross(_ o: P2, _ a: P2, _ b: P2) -> Double { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [P2] = [], upper: [P2] = []
        for q in p {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }
            lower.append(q)
        }
        for q in p.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }
            upper.append(q)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// The smallest rectangle round a ring (rotating calipers over its hull): its middle, the unit direction of its
    /// long side, and its half length and half width.
    struct OrientedBox {
        var centre: P2
        var axis: P2
        var half: P2
        var area: Double { 4 * half.x * half.y }
        /// Its corners, anticlockwise on a north-up map.
        var corners: [P2] {
            let n = P2(-axis.y, axis.x)
            return Geo2.anticlockwise([centre - axis * half.x - n * half.y, centre + axis * half.x - n * half.y,
                                       centre + axis * half.x + n * half.y, centre - axis * half.x + n * half.y])
        }
    }

    static func orientedBox(_ ring: [P2]) -> OrientedBox {
        let hull = convexHull(ring)
        var best = OrientedBox(centre: centroid(ring), axis: P2(1, 0), half: P2(1, 1))
        var bestArea = Double.greatestFiniteMagnitude
        guard hull.count >= 2 else { return best }
        for i in hull.indices {
            let e = hull[(i + 1) % hull.count] - hull[i]
            let l = simd_length(e)
            guard l > 1e-6 else { continue }
            let u = e / l, v = P2(-u.y, u.x)
            var lo = P2(repeating: .greatestFiniteMagnitude), hi = -lo
            for p in hull {
                let q = P2(simd_dot(p, u), simd_dot(p, v))
                lo = simd_min(lo, q); hi = simd_max(hi, q)
            }
            let a = (hi.x - lo.x) * (hi.y - lo.y)
            if a < bestArea {
                bestArea = a
                let mid = (lo + hi) / 2
                let size = (hi - lo) / 2
                if size.x >= size.y {
                    best = OrientedBox(centre: u * mid.x + v * mid.y, axis: u, half: size)
                } else {
                    best = OrientedBox(centre: u * mid.x + v * mid.y, axis: v, half: P2(size.y, size.x))
                }
            }
        }
        return best
    }

    /// Triangles over a simple ring (ear clipping), as indices into it, each anticlockwise on a north-up map when the
    /// ring is. Falls back to a fan for a ring it can't clip.
    static func triangulate(_ ring: [P2]) -> [Int] {
        let n = ring.count
        guard n >= 3 else { return [] }
        if n == 3 { return [0, 1, 2] }
        let sign: Double = signedArea(ring) < 0 ? -1 : 1
        var idx = Array(0..<n)
        var out: [Int] = []
        out.reserveCapacity((n - 2) * 3)
        func cross(_ a: P2, _ b: P2, _ c: P2) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        func inTri(_ p: P2, _ a: P2, _ b: P2, _ c: P2) -> Bool {
            let d1 = cross(a, b, p) * sign, d2 = cross(b, c, p) * sign, d3 = cross(c, a, p) * sign
            return d1 >= 0 && d2 >= 0 && d3 >= 0
        }
        var guardCount = 0
        while idx.count > 3 && guardCount < n * n {
            guardCount += 1
            var clipped = false
            for k in idx.indices {
                let i0 = idx[(k + idx.count - 1) % idx.count], i1 = idx[k], i2 = idx[(k + 1) % idx.count]
                let a = ring[i0], b = ring[i1], c = ring[i2]
                if cross(a, b, c) * sign <= 1e-9 { continue }
                var ear = true
                for j in idx where j != i0 && j != i1 && j != i2 {
                    if inTri(ring[j], a, b, c) { ear = false; break }
                }
                if ear {
                    out += [i0, i1, i2]
                    idx.remove(at: k)
                    clipped = true
                    break
                }
            }
            if !clipped { break }
        }
        if idx.count == 3 { out += idx } else if idx.count > 3 {
            for k in 1..<(idx.count - 1) { out += [idx[0], idx[k], idx[k + 1]] }
        }
        return out
    }

    /// A line's points pushed `d` metres to its left (+) or right (−) on a north-up map, with mitred corners (capped).
    static func offset(_ pts: [P2], _ d: Double) -> [P2] {
        guard pts.count >= 2 else { return pts }
        var out: [P2] = []
        out.reserveCapacity(pts.count)
        // The left of a direction (dx, dy) in x east, y south is (dy, −dx).
        func left(_ a: P2, _ b: P2) -> P2 {
            let t = b - a
            let l = simd_length(t)
            return l > 1e-9 ? P2(t.y, -t.x) / l : P2(0, 0)
        }
        for i in pts.indices {
            let n: P2
            if i == 0 { n = left(pts[0], pts[1]) } else if i == pts.count - 1 { n = left(pts[i - 1], pts[i]) } else {
                let a = left(pts[i - 1], pts[i]), b = left(pts[i], pts[i + 1])
                var m = a + b
                let ml = simd_length(m)
                if ml < 1e-6 { m = a } else {
                    m /= ml
                    let c = max(simd_dot(m, a), 0.5) // mitre, capped at twice the width
                    m /= c
                }
                n = m
            }
            out.append(pts[i] + n * d)
        }
        return out
    }
}

/// The distance to a set of lines, fast: their segments bucketed in square cells.
struct SegmentIndex: Sendable {
    let cell: Double
    private var segments: [(P2, P2)] = []
    private var buckets: [SIMD2<Int32>: [Int32]] = [:]

    init(lines: [[P2]], cell: Double = 60, closed: Bool = false) {
        self.cell = cell
        for line in lines where line.count >= 2 {
            let n = closed ? line.count : line.count - 1
            for i in 0..<n {
                let a = line[i], b = line[(i + 1) % line.count]
                if simd_distance_squared(a, b) < 1e-12 { continue }
                let k = Int32(segments.count)
                segments.append((a, b))
                let lo = simd_min(a, b), hi = simd_max(a, b)
                let i0 = Int32((lo.x / cell).rounded(.down)), i1 = Int32((hi.x / cell).rounded(.down))
                let j0 = Int32((lo.y / cell).rounded(.down)), j1 = Int32((hi.y / cell).rounded(.down))
                for i in i0...i1 { for j in j0...j1 { buckets[SIMD2(i, j), default: []].append(k) } }
            }
        }
    }

    var isEmpty: Bool { segments.isEmpty }

    /// The distance to the nearest segment, or `within` if none is closer.
    func distance(_ p: P2, within: Double) -> Double {
        nearest(p, within: within)?.distance ?? within
    }

    /// The nearest segment within `within`: how far, the closest point on it and its direction.
    func nearest(_ p: P2, within: Double) -> (distance: Double, point: P2, direction: P2)? {
        guard !segments.isEmpty else { return nil }
        let r = Int32(min((within / cell).rounded(.up), 4000))
        let ci = Int32((p.x / cell).rounded(.down)), cj = Int32((p.y / cell).rounded(.down))
        var best = within
        var hit: (Double, P2, P2)?
        var seen = Set<Int32>()
        func visit(_ i: Int32, _ j: Int32) {
            guard let list = buckets[SIMD2(i, j)] else { return }
            for k in list where seen.insert(k).inserted {
                let (a, b) = segments[Int(k)]
                let ab = b - a
                let t = simd_clamp(simd_dot(p - a, ab) / simd_dot(ab, ab), 0, 1)
                let q = a + ab * t
                let d = simd_distance(p, q)
                if d < best {
                    best = d
                    hit = (d, q, simd_normalize(ab))
                }
            }
        }
        // Ring by ring outwards, stopping once nothing further out can be nearer; a long way from everything, every
        // segment instead.
        var ring: Int32 = 0
        while ring <= r {
            if ring > 48 {
                for k in segments.indices where !seen.contains(Int32(k)) {
                    let (a, b) = segments[k]
                    let ab = b - a
                    let t = simd_clamp(simd_dot(p - a, ab) / simd_dot(ab, ab), 0, 1)
                    let q = a + ab * t
                    let d = simd_distance(p, q)
                    if d < best { best = d; hit = (d, q, simd_normalize(ab)) }
                }
                break
            }
            if ring == 0 { visit(ci, cj) } else {
                for i in (ci - ring)...(ci + ring) { visit(i, cj - ring); visit(i, cj + ring) }
                for j in (cj - ring + 1)...(cj + ring - 1) { visit(ci - ring, j); visit(ci + ring, j) }
            }
            if hit != nil, best <= Double(ring) * cell { break }
            ring += 1
        }
        return hit
    }
}

/// A small deterministic random generator (splitmix64), so the same data makes the same map.
struct OSMRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ r: ClosedRange<Double>) -> Double { r.lowerBound + (r.upperBound - r.lowerBound) * unit() }
}
