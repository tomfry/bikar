import Foundation
import simd
import BikarCore

/// Roads that meet, brought to one height where they do. Each road's heights are its own (a course's profile, a network's
/// survey), so two that meet or cross could stand a metre or two apart there: one would be drawn as a step across the
/// other, and the ground, under the lower of the two at one point and the higher at the next, come up through both.
/// Looks only: the riding keeps its own profile.
struct RoadsLevelled {
    /// Two roads' edges touch within this (metres between their middles), and a road further over or under than this is a
    /// bridge's or another road altogether.
    static let reach: Float = 2 * RouteMap.halfWidth + 1, apart: Float = 3
    /// How far from where they meet the difference eases out, along the road that's moved.
    static let ease = 150.0

    private var lines: [RoutePolyline] = []
    private var cells: [SIMD2<Int32>: [(line: Int32, i: Int32)]] = [:]
    private static let cell: Float = 16

    private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> {
        SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)))
    }

    mutating func add(_ line: RoutePolyline) {
        for i in 0..<max(line.count - 1, 0) { cells[Self.key(line.xz[i]), default: []].append((Int32(lines.count), Int32(i))) }
        lines.append(line)
    }

    /// A network road with its ends brought onto the ridden roads they meet. The lap's corners are rounded, so its road
    /// passes up to a few metres to one side of the junction the network's roads end at, and one of them would stop
    /// short of it with a slit of ground between, or run out over its far edge. The end moves onto the road's middle,
    /// easing out over `bend` metres. `first`, `last`: whether the junction at that end is one the course rides
    /// through.
    func brought(_ pts: [SIMD3<Float>], first atFirst: Bool, last atLast: Bool) -> [SIMD3<Float>] {
        let bend: Float = 60
        func off(_ p: SIMD3<Float>) -> SIMD2<Float>? {
            guard let q = nearest(SIMD2(p.x, p.z), near: p.y, within: 2 * Self.cell), simd_distance(q.at, SIMD2(p.x, p.z)) > 0.2 else { return nil }
            return q.at - SIMD2(p.x, p.z)
        }
        guard let first = pts.first, let last = pts.last else { return pts }
        let a = atFirst ? off(first) : nil, b = atLast ? off(last) : nil
        guard a != nil || b != nil else { return pts }
        // Every 5 m or closer, so the road bends rather than swinging its last long piece.
        var out = [first]
        for i in 1..<pts.count {
            let p = pts[i - 1], q = pts[i], n = max(Int((simd_distance(p, q) / 5).rounded(.up)), 1)
            for k in 1...n { out.append(p + (q - p) * (Float(k) / Float(n))) }
        }
        func shift(_ d: SIMD2<Float>, _ order: [Int], _ to: inout [SIMD3<Float>]) {
            var run: Float = 0
            for (k, i) in order.enumerated() {
                if k > 0 { run += simd_distance(out[order[k - 1]], out[i]) }
                guard run < bend else { return }
                let m = d * Float(1 - smooth01(Double(run / bend)))
                to[i].x += m.x
                to[i].z += m.y
            }
        }
        var moved = out
        if let a { shift(a, Array(out.indices), &moved) }
        if let b { shift(b, out.indices.reversed(), &moved) }
        return moved
    }

    /// The height of the nearest road laid so far, within reach of `p` and of its height.
    private func height(at p: SIMD2<Float>, near y: Float) -> Float? { nearest(p, near: y, within: Self.reach)?.h }

    private func nearest(_ p: SIMD2<Float>, near y: Float, within reach: Float) -> (at: SIMD2<Float>, h: Float)? {
        let span = Int32((reach / Self.cell).rounded(.up))
        var best = reach, found: (at: SIMD2<Float>, h: Float)?
        let k = Self.key(p)
        for dz in -span...span {
            for dx in -span...span {
                for c in cells[k &+ SIMD2(dx, dz)] ?? [] {
                    let l = lines[Int(c.line)], i = Int(c.i), a = l.xz[i], ab = l.xz[i + 1] - a
                    let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                    let d = simd_distance(a + ab * t, p), h = l.h[i] + (l.h[i + 1] - l.h[i]) * t
                    if d < best, abs(h - y) < Self.apart { best = d; found = (a + ab * t, h) }
                }
            }
        }
        return found
    }

    /// A road's height held level over the last 5 m to each of its ends, easing back to its own over the next 40: two
    /// that meet at a bend, both climbing, would otherwise stand a hand's breadth apart where they overlap on the
    /// inside of it.
    static func flatEnds(_ h: inout [Float], last: Int) {
        guard last > 12 else { return }
        let a = h[0], b = h[last]
        for i in 0...min(9, last / 2) {
            let own = Float(smooth01(Double(max(i - 1, 0)) / 8))
            h[i] = a + (h[i] - a) * own
            h[last - i] = b + (h[last - i] - b) * own
        }
        for i in h.indices where i > last { h[i] = b }
    }

    /// Brings a road's heights to those of the roads laid before it wherever it lies on one or beside it, easing back to
    /// its own either side.
    func level(_ h: inout [Float], _ xz: [SIMD2<Float>]) {
        var off = [Float?](repeating: nil, count: h.count)
        for i in h.indices { off[i] = height(at: xz[i], near: h[i]).map { $0 - h[i] } }
        guard off.contains(where: { $0 != nil }) else { return }
        // The last meeting before each point and the next one after it: how far, and how much it was moved there.
        func sweep(_ order: [Int]) -> [(share: Float, off: Float)] {
            var out = [(share: Float, off: Float)](repeating: (0, 0), count: h.count), last: (i: Int, off: Float)?
            for i in order {
                if let o = off[i] { last = (i, o) }
                guard let last else { continue }
                out[i] = (Float(1 - smooth01(Double(abs(i - last.i)) * RoutePolyline.step / Self.ease)), last.off)
            }
            return out
        }
        let before = sweep(Array(h.indices)), after = sweep(h.indices.reversed())
        for i in h.indices {
            if let o = off[i] { h[i] += o; continue }
            let a = before[i], b = after[i]
            h[i] += (a.off * a.share + b.off * b.share) / max(a.share + b.share, 1)
        }
    }
}
