import Foundation
import simd
import BikarCore

/// A route's road as Bikar draws it: the smooth curve through its points (`RouteDesign.catmullRom`, the same samples
/// the check and the ride use), in the map's metres, from the start line round the lap.
struct RouteCurve: Sendable {
    /// Dense points from the start line all the way round, the first repeated at the end.
    let pts: [SIMD2<Double>]
    /// Metres along the curve to each of `pts`.
    let cum: [Double]
    /// Samples between each control point and the next (the curve's sample `j` lies between control points
    /// `raw(j) / per` and the one after it).
    let per: Int
    /// How far round the samples were turned to put the start line first.
    let rotation: Int
    let controlCount: Int

    static let samples = 1600

    init(points: [SIMD2<Double>], startAt: Double) {
        controlCount = points.count
        guard points.count >= 2 else {
            pts = points
            cum = points.isEmpty ? [] : [0]
            per = 1
            rotation = 0
            return
        }
        var raw = RouteDesign.catmullRom(points, closed: true, samples: Self.samples)
        per = max(Self.samples / points.count, 4)
        var k = 0
        if startAt > 0, !raw.isEmpty {
            k = min(Int(Double(raw.count) * Self.wrap(startAt)), raw.count - 1)
            raw = Array(raw[k...] + raw[..<k])
        }
        rotation = k
        if let first = raw.first { raw.append(first) }
        var c = [0.0]
        c.reserveCapacity(raw.count)
        for i in 1..<raw.count { c.append(c[i - 1] + simd_distance(raw[i], raw[i - 1])) }
        pts = raw
        cum = c
    }

    /// The drawn length (metres).
    var length: Double { cum.last ?? 0 }
    /// The lap's length as the check works it out: the drawn length to the nearest 10 m.
    var lap: Double { (length / 10).rounded() * 10 }

    /// The control point before sample `j` (the segment it's on runs to the next one).
    func segment(ofSample j: Int) -> Int {
        let n = max(pts.count - 1, 1)
        return ((j % n + rotation) % n) / per
    }

    /// The spot a fraction `u` of the way round (0 at the start line).
    func point(at u: Double) -> SIMD2<Double> {
        guard pts.count >= 2 else { return pts.first ?? .zero }
        return RouteDesign.point((pts, cum), at: Self.wrap(u))
    }

    /// Which way the road runs at `u`, degrees clockwise from north.
    func heading(at u: Double) -> Double {
        let a = point(at: Self.wrap(u) - 0.0005), b = point(at: Self.wrap(u) + 0.0005)
        let d = b - a
        guard simd_length(d) > 1e-9 else { return 0 }
        var h = atan2(d.x, -d.y) * 180 / .pi
        if h < 0 { h += 360 }
        return h
    }

    /// Unit vector along the road at `u`.
    func tangent(at u: Double) -> SIMD2<Double> {
        let a = point(at: Self.wrap(u) - 0.0005), b = point(at: Self.wrap(u) + 0.0005)
        let d = b - a
        let l = simd_length(d)
        return l > 1e-9 ? d / l : SIMD2(0, -1)
    }

    /// Places every `step` metres along `length`, from `first`. A map's file may put a road's points anywhere at all, so
    /// a length no real road has is marked in a couple of thousand steps rather than one that never ends.
    static func steps(_ length: Double, every step: Double, from first: Double = 0) -> [Double] {
        guard length.isFinite, length > 0, step.isFinite, step > 0 else { return [] }
        let every = length / step > 100_000 ? length / 2000 : step
        let count = Int((length - min(first, length)) / every)
        return (0...count).map { min(first, every) + Double($0) * every }.filter { $0 <= length }
    }

    /// The nearest place on the road to `p`: its fraction of the lap, how far off, and the sample.
    func nearest(to p: SIMD2<Double>) -> (u: Double, distance: Double, sample: Int)? {
        guard pts.count >= 2, length > 0 else { return nil }
        var best = (u: 0.0, distance: Double.infinity, sample: 0)
        for j in 0..<(pts.count - 1) {
            let a = pts[j], b = pts[j + 1]
            let ab = b - a
            let l2 = simd_length_squared(ab)
            let t = l2 > 0 ? min(max(simd_dot(p - a, ab) / l2, 0), 1) : 0
            let q = a + ab * t
            let d = simd_distance(p, q)
            if d < best.distance {
                best = ((cum[j] + (cum[j + 1] - cum[j]) * t) / length, d, j)
            }
        }
        return best
    }

    /// The road between two fractions of the lap (`to` below `from` runs on through the start line).
    func stretch(from: Double, to: Double) -> [SIMD2<Double>] {
        guard pts.count >= 2, length > 0 else { return [] }
        let a = min(max(from, 0), 1), b = min(max(to, 0), 1)
        if b >= a { return run(a * length, b * length) }
        return run(a * length, length) + run(0, b * length).dropFirst()
    }

    /// The road beside itself, `offset` metres to the right (negative: the left), between two fractions.
    func beside(from: Double, to: Double, offset: Double) -> [SIMD2<Double>] {
        let line = stretch(from: from, to: to)
        guard line.count >= 2 else { return line }
        return line.indices.map { i in
            let a = line[max(i - 1, 0)], b = line[min(i + 1, line.count - 1)]
            var d = b - a
            let l = simd_length(d)
            d = l > 1e-9 ? d / l : SIMD2(0, -1)
            // x east, y south: the right of a heading d is (−d.y, d.x).
            let right = SIMD2(-d.y, d.x)
            return line[i] + right * offset
        }
    }

    private func run(_ s0: Double, _ s1: Double) -> [SIMD2<Double>] {
        guard s1 > s0 else { return [point(at: s0 / length)] }
        var out = [point(at: s0 / length)]
        for j in cum.indices where cum[j] > s0 && cum[j] < s1 { out.append(pts[j]) }
        out.append(point(at: s1 / length))
        return out
    }

    static func wrap(_ u: Double) -> Double {
        let f = u.truncatingRemainder(dividingBy: 1)
        return f < 0 ? f + 1 : f
    }

    /// A fork's other road: from the main road at `start` through its points to the main road at `end`.
    func branch(start: Double, end: Double, points: [SIMD2<Double>]) -> [SIMD2<Double>] {
        guard pts.count >= 2 else { return points }
        let a = point(at: start), b = point(at: end)
        return RouteDesign.catmullRom([a] + points + [b], closed: false, samples: 500)
    }
}
