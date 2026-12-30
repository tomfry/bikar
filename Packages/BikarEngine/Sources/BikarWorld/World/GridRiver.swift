import Foundation
import simd

/// A river on a map with its own heights (heights.png) and no city's data: `world.rivers`, running down through the real
/// ground. A city's river lies at one level between walls; this one falls with its valley, so it has a level at every
/// point of its line, worked out from the ground beside it, and the ground dips into it over a few metres of bank.
public struct GridRiver: Sendable {
    /// Its centreline, every `step` metres downstream or up, and the water's height at each point (as drawn).
    public let line: [SIMD2<Float>]
    public let levels: [Float]
    /// Half its width: from its middle to the foot of its bank.
    public let half: Float

    static let step: Float = 10
    /// How far under the ground beside it the water lies, and how far under the water its bed (metres, as drawn).
    static let below: Float = 1, depth: Float = 1.5
    /// Its bank: from this far inside its edge to this far outside.
    static let inside: Float = 2, bank: Float = 7
    /// How far past its edge its water is drawn: under the bank, which hides the water's own edge.
    public static let lap: Float = 4

    /// The pieces of its line near each 32 m square of the map, for `near`.
    private let origin: SIMD2<Float>
    private let across: Int
    private let down: Int
    private let start: [Int32]
    private let items: [Int32]
    private static let cell: Float = 32

    /// `ground` is the map's own height at a point; `sea` the water a river runs out into (it ends just under it).
    init?(_ raw: [SIMD2<Float>], half: Float, sea: Float?, ground: (SIMD2<Float>) -> Float) {
        guard raw.count >= 2, half > 0 else { return nil }
        let length = zip(raw, raw.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        guard length > Self.step * 2 else { return nil }
        let pts = RouteMap.spread(raw, count: Int(length / Self.step) + 2)
        let n = pts.count
        // The lowest ground across it at each point: the water in the survey itself, or as near it as the grid has.
        let lowest: [Float] = pts.indices.map { i in
            let t = simd_normalize(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)] + SIMD2(1e-6, 0))
            let r = SIMD2(-t.y, t.x)
            return (-4...4).map { ground(pts[i] + r * (Float($0) / 4 * (half + 4))) }.min() ?? 0
        }
        // Smoothed over 60 m, then never rising downstream (whichever way the map draws it).
        let smooth: [Float] = lowest.indices.map { i in
            let near = lowest[max(i - 3, 0)...min(i + 3, n - 1)]
            return near.reduce(0, +) / Float(near.count)
        }
        let end = max(n / 10, 1)
        let falls = smooth.prefix(end).reduce(0, +) >= smooth.suffix(end).reduce(0, +)
        var level = smooth
        var least = Float.greatestFiniteMagnitude
        for i in falls ? Array(0..<n) : Array((0..<n).reversed()) {
            least = min(least, smooth[i])
            level[i] = max(least - Self.below, (sea ?? -.greatestFiniteMagnitude) - 0.3)
        }
        line = pts
        levels = level
        self.half = half

        let reach = half + Self.bank + 8
        var lo = pts[0], hi = pts[0]
        for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        lo -= SIMD2(repeating: reach)
        hi += SIMD2(repeating: reach)
        let w = Int((hi.x - lo.x) / Self.cell) + 1, h = Int((hi.y - lo.y) / Self.cell) + 1
        var cells = [[Int32]](repeating: [], count: w * h)
        for k in 0..<(n - 1) {
            let a = (simd_min(pts[k], pts[k + 1]) - SIMD2(repeating: reach) - lo) / Self.cell
            let b = (simd_max(pts[k], pts[k + 1]) + SIMD2(repeating: reach) - lo) / Self.cell
            for j in max(Int(a.y), 0)...min(Int(b.y), h - 1) { for i in max(Int(a.x), 0)...min(Int(b.x), w - 1) { cells[j * w + i].append(Int32(k)) } }
        }
        var start: [Int32] = [0]
        for c in cells { start.append(start[start.count - 1] + Int32(c.count)) }
        origin = lo
        across = w
        down = h
        self.start = start
        items = cells.flatMap { $0 }
    }

    /// How far `p` is from the river's middle and the water's height there, or nil away from its banks.
    public func near(_ p: SIMD2<Float>) -> (dist: Float, level: Float)? {
        let g = (p - origin) / Self.cell
        guard g.x >= 0, g.y >= 0, Int(g.x) < across, Int(g.y) < down else { return nil }
        let c = Int(g.y) * across + Int(g.x)
        var best = Float.greatestFiniteMagnitude, level: Float = 0
        for n in Int(start[c])..<Int(start[c + 1]) {
            let k = Int(items[n])
            let a = line[k], ab = line[k + 1] - a
            let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
            let d = simd_distance_squared(p, a + ab * t)
            if d < best { best = d; level = levels[k] + (levels[k + 1] - levels[k]) * t }
        }
        guard best < .greatestFiniteMagnitude else { return nil }
        return (best.squareRoot(), level)
    }

    /// The ground at `p` with the river's channel in it, `h` without: only ever lower, and left alone beside a road
    /// (`roadDist`), which crosses on its own ground.
    func carved(_ h: Float, at p: SIMD2<Float>, roadDist: Float) -> Float {
        guard let hit = near(p), hit.dist < half + Self.bank else { return h }
        let dip = (1 - sstep(half - Self.inside, half + Self.bank, hit.dist)) * sstep(RouteMap.halfWidth + 3, RouteMap.halfWidth + 13, roadDist)
        return min(h, mix(h, hit.level - Self.depth, dip))
    }

    /// Whether `p` is in its water or on the wet foot of its bank, where nothing but reeds grows.
    public func holds(_ p: SIMD2<Float>, margin: Float = 0) -> Bool { near(p).map { $0.dist < half + 3 + margin } ?? false }
}
