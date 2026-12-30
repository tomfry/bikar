import Foundation
#if canImport(simd)
import simd
#endif

/// Where a world's own trees stand thick enough to be a wood: a real city's mapped trees (by their crowns), or the trees a
/// map places (props.json). The forests (`Forests` in the app) grow their understorey, ground and younger trees there,
/// so a wood that's only its tall trees feels grown; open ground and lone trees are left as they are.
///
/// It's the share of the ground under the trees' crowns, on a grid of `cell` metres, smoothed over a few cells (a wood's
/// gaps between crowns don't break it up, and a row of street trees doesn't read as one), then eased from 0 where the
/// cover is `open` or less to 1 where it's `closed` or more. The trees themselves are kept too, so what grows keeps off
/// their trunks.
public struct WoodMask: Sendable {
    /// A tree of the world's own: where its trunk stands, and how far its crown reaches.
    public struct Tree: Sendable {
        public var at: SIMD2<Float>
        public var radius: Float
        public init(at: SIMD2<Float>, radius: Float) {
            self.at = at
            self.radius = radius
        }
    }

    /// The grid's cell, in metres.
    public static let cell: Float = 8
    /// The cover where a wood begins and where it's a wood throughout. A closed wood's crowns cover most of its ground; a
    /// park's lone trees and avenues, a fifth or less once smoothed.
    public static let open: Float = 0.3
    public static let closed: Float = 0.55
    /// Passes of the 3 × 3 smoothing.
    static let smoothing = 2

    let origin: SIMD2<Float>
    let nx: Int, nz: Int
    /// How much of a wood each cell is, 0–255.
    private let wood: [UInt8]
    /// Whether any of a 64 m block is wood: a quick answer for a whole tile.
    private let blocks: [Bool]
    private let bx: Int, bz: Int
    private static let block = 8
    /// The trunks of the trees in woods, by 8 m cell.
    private let trunks: [SIMD2<Int32>: [SIMD2<Float>]]

    /// The mask of `trees`, nil if no wood comes of them. `keep` says where a wood may be (a city's parks): a cell whose
    /// middle it refuses is no wood, whatever stands there.
    public init?(trees: [Tree], keep: ((SIMD2<Float>) -> Bool)? = nil) {
        guard !trees.isEmpty else { return nil }
        let c = Self.cell
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for t in trees {
            lo = simd_min(lo, t.at)
            hi = simd_max(hi, t.at)
        }
        let margin: Float = 40
        let origin = ((lo - margin) / c).rounded(.down) * c
        let nx = Int(((hi.x + margin - origin.x) / c).rounded(.up)) + 1
        let nz = Int(((hi.y + margin - origin.y) / c).rounded(.up)) + 1
        guard nx > 0, nz > 0, nx * nz <= 40_000_000 else { return nil }
        // Each crown's area, shared among the cells it reaches.
        var cover = [Float](repeating: 0, count: nx * nz)
        for t in trees {
            let r = max(t.radius, 0.5)
            let i0 = max(Int(((t.at.x - r - origin.x) / c).rounded(.down)), 0), i1 = min(Int(((t.at.x + r - origin.x) / c).rounded(.down)), nx - 1)
            let j0 = max(Int(((t.at.y - r - origin.y) / c).rounded(.down)), 0), j1 = min(Int(((t.at.y + r - origin.y) / c).rounded(.down)), nz - 1)
            guard i0 <= i1, j0 <= j1 else { continue }
            let share = Float.pi * r * r / Float((i1 - i0 + 1) * (j1 - j0 + 1)) / (c * c)
            for j in j0...j1 {
                for i in i0...i1 { cover[j * nx + i] += share }
            }
        }
        for _ in 0..<Self.smoothing { cover = Self.smooth(cover, nx, nz) }
        // Eased into a wood's share, where a wood may be.
        var wood = [UInt8](repeating: 0, count: nx * nz)
        var any = false
        for j in 0..<nz {
            for i in 0..<nx {
                let v = cover[j * nx + i]
                guard v > Self.open else { continue }
                if let keep, !keep(origin + (SIMD2(Float(i), Float(j)) + 0.5) * c) { continue }
                let x = min(max((v - Self.open) / (Self.closed - Self.open), 0), 1)
                wood[j * nx + i] = UInt8((x * x * (3 - 2 * x) * 255).rounded())
                any = true
            }
        }
        guard any else { return nil }
        let b = Self.block
        let bx = (nx + b - 1) / b, bz = (nz + b - 1) / b
        var blocks = [Bool](repeating: false, count: bx * bz)
        for j in 0..<nz {
            for i in 0..<nx where wood[j * nx + i] > 0 { blocks[(j / b) * bx + i / b] = true }
        }
        // The trunks in a wood or beside one: whatever grows at its edge keeps off them too.
        var trunks: [SIMD2<Int32>: [SIMD2<Float>]] = [:]
        for t in trees {
            let i = Int(((t.at.x - origin.x) / c).rounded(.down)), j = Int(((t.at.y - origin.y) / c).rounded(.down))
            guard i >= 0, i < nx, j >= 0, j < nz else { continue }
            var near = false
            for jj in max(j - 1, 0)...min(j + 1, nz - 1) {
                for ii in max(i - 1, 0)...min(i + 1, nx - 1) where wood[jj * nx + ii] > 0 { near = true }
            }
            if near { trunks[Self.key(t.at), default: []].append(t.at) }
        }
        self.origin = origin
        self.nx = nx
        self.nz = nz
        self.wood = wood
        self.blocks = blocks
        self.bx = bx
        self.bz = bz
        self.trunks = trunks
    }

    /// How much of a wood `p` is in, 0 (open ground) to 1, between the cells' middles.
    public func at(_ p: SIMD2<Float>) -> Float {
        let g = (p - origin) / Self.cell - 0.5
        let i = Int(g.x.rounded(.down)), j = Int(g.y.rounded(.down))
        let fx = g.x - Float(i), fz = g.y - Float(j)
        func v(_ i: Int, _ j: Int) -> Float { i < 0 || j < 0 || i >= nx || j >= nz ? 0 : Float(wood[j * nx + i]) / 255 }
        let a = v(i, j) + (v(i + 1, j) - v(i, j)) * fx
        let b = v(i, j + 1) + (v(i + 1, j + 1) - v(i, j + 1)) * fx
        return a + (b - a) * fz
    }

    /// Whether any of the square from `lo` to `hi` is wood.
    public func any(from lo: SIMD2<Float>, to hi: SIMD2<Float>) -> Bool {
        let s = Self.cell * Float(Self.block)
        let i0 = max(Int(((lo.x - origin.x) / s).rounded(.down)) - 1, 0), i1 = min(Int(((hi.x - origin.x) / s).rounded(.down)) + 1, bx - 1)
        let j0 = max(Int(((lo.y - origin.y) / s).rounded(.down)) - 1, 0), j1 = min(Int(((hi.y - origin.y) / s).rounded(.down)) + 1, bz - 1)
        guard i0 <= i1, j0 <= j1 else { return false }
        for j in j0...j1 {
            for i in i0...i1 where blocks[j * bx + i] { return true }
        }
        return false
    }

    /// Whether one of the woods' own trees stands within `r` of `p` (at most 8 m).
    public func nearTrunk(_ p: SIMD2<Float>, within r: Float) -> Bool {
        let k = Self.key(p)
        for dj: Int32 in -1...1 {
            for di: Int32 in -1...1 {
                guard let list = trunks[k &+ SIMD2(di, dj)] else { continue }
                for t in list where simd_distance_squared(t, p) < r * r { return true }
            }
        }
        return false
    }

    private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 8).rounded(.down)), Int32((p.y / 8).rounded(.down))) }

    /// One pass of a 3 × 3 box blur, the edges held.
    private static func smooth(_ g: [Float], _ nx: Int, _ nz: Int) -> [Float] {
        var out = [Float](repeating: 0, count: g.count)
        for j in 0..<nz {
            for i in 0..<nx {
                var s: Float = 0
                for dj in -1...1 {
                    let jj = min(max(j + dj, 0), nz - 1)
                    for di in -1...1 { s += g[jj * nx + min(max(i + di, 0), nx - 1)] }
                }
                out[j * nx + i] = s / 9
            }
        }
        return out
    }
}
