import Foundation
import simd
import BikarModelKit

/// What the buildings hide. In a street you see the two terraces either side and whatever shows over and between
/// them; the parks, railway and streets behind are drawn for nothing. This works out, for where the camera is, which
/// of the city's cells (175 m squares of full detail) and chunks (700 m squares of the lighter far version) can be
/// seen at all, so `CityLOD` leaves the rest out.
///
/// The method is the 2.5D horizon: from an eye a little above the road, rays go out all round over a grid of the
/// buildings' roof heights. Along each ray the steepest angle up to any roof so far is the horizon; a cell or chunk
/// is seen if the top of what's in it rises above the horizon where the ray crosses it. Everything errs towards
/// "seen": the eye is higher than the chase camera gets, the roofs are taken a metre low and only where a grid
/// square's middle is inside a footprint, trees and viaducts hide nothing, and each answer is for several eyes round
/// the camera's patch of road. From a high camera (the overview, the orbit) nothing is culled.
///
/// A building is drawn whole in the cell its middle is in, and the wide ones reach over into the next: a ray that meets
/// one there has its cell seen too, before the building's own roof goes on the horizon (`OccluderGrid.overhang`).

/// The buildings' roofs on a 4 m grid: world height of the top of whatever solid stands there, or -∞.
struct OccluderGrid: Sendable {
    static let cell: Float = 4
    let origin: SIMD2<Float>
    let w: Int
    let h: Int
    private(set) var tops: [Float]

    /// Something standing here that's drawn in a cell other than the one here: the cell (a place in `cells`), the height
    /// of its top, and the next such thing on the same square (-1 none).
    struct Overhang: Sendable {
        var cell: Int32
        var top: Float
        var next: Int32
    }
    /// The cells things standing outside them are drawn in (`Landmarks.Built.fineSize` squares).
    private(set) var cells: [SIMD2<Int32>] = []
    private var cellPlace: [SIMD2<Int32>: Int32] = [:]
    private(set) var overhangs: [Overhang] = []
    /// The first overhang on each square, in pages of 16 × 16 squares made only where there is one (a city of 4 m squares
    /// has millions, and a few in a hundred have any): each page's place in `slots`, or -1.
    private static let page = 16
    private let pagesWide: Int
    private var pages: [Int32]
    private var slots: [Int32] = []

    init(lo: SIMD2<Float>, hi: SIMD2<Float>) {
        origin = lo
        w = max(Int(((hi.x - lo.x) / Self.cell).rounded(.up)), 1)
        h = max(Int(((hi.y - lo.y) / Self.cell).rounded(.up)), 1)
        tops = [Float](repeating: -.infinity, count: w * h)
        pagesWide = (w + Self.page - 1) / Self.page
        pages = [Int32](repeating: -1, count: pagesWide * ((h + Self.page - 1) / Self.page))
    }

    /// A building: every grid square whose middle is inside `ring` is solid up to `top`.
    mutating func add(_ ring: [SIMD2<Float>], top: Float) {
        squares(ring) { g, k, _ in g.tops[k] = max(g.tops[k], top) }
    }

    /// A building (or a raised part of one) drawn in the `size` m cell `key`, reaching up to `top`: its squares outside that
    /// cell, all or in part, are marked with it. Those well inside their own cell need none: a ray there is in it already.
    mutating func own(_ ring: [SIMD2<Float>], cell key: SIMD2<Int32>, size: Float, top: Float) {
        let edge = SIMD2(repeating: Self.cell / 2)
        let lo = SIMD2(Float(key.x), Float(key.y)) * size + edge, hi = lo + SIMD2(repeating: size) - 2 * edge
        guard ring.contains(where: { any($0 .< lo) || any($0 .> hi) }) else { return }
        var place = Int32(cells.count)
        if let known = cellPlace[key] {
            place = known
        } else {
            cells.append(key)
            cellPlace[key] = place
        }
        let cell = place
        squares(ring) { g, k, middle in
            guard any(middle .< lo) || any(middle .>= hi) else { return }
            g.mark(k, cell, top)
        }
    }

    private mutating func mark(_ k: Int, _ cell: Int32, _ top: Float) {
        let i = k % w, j = k / w
        let p = j / Self.page * pagesWide + i / Self.page
        if pages[p] < 0 {
            pages[p] = Int32(slots.count)
            slots.append(contentsOf: repeatElement(-1, count: Self.page * Self.page))
        }
        let slot = Int(pages[p]) + j % Self.page * Self.page + i % Self.page
        var n = slots[slot]
        while n >= 0 {
            if overhangs[Int(n)].cell == cell {
                overhangs[Int(n)].top = max(overhangs[Int(n)].top, top)
                return
            }
            n = overhangs[Int(n)].next
        }
        overhangs.append(Overhang(cell: cell, top: top, next: slots[slot]))
        slots[slot] = Int32(overhangs.count - 1)
    }

    /// The first overhang on square `k` (into `overhangs`; follow `next`), or -1.
    @inline(__always) func overhang(_ k: Int) -> Int32 {
        let i = k % w, j = k / w
        let p = pages[j / Self.page * pagesWide + i / Self.page]
        return p < 0 ? -1 : slots[Int(p) + j % Self.page * Self.page + i % Self.page]
    }

    /// Every grid square whose middle is inside `ring`, with that middle.
    private mutating func squares(_ ring: [SIMD2<Float>], _ each: (inout OccluderGrid, Int, SIMD2<Float>) -> Void) {
        guard ring.count >= 3 else { return }
        var lo = ring[0], hi = ring[0]
        for p in ring { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let i0 = max(Int(((lo.x - origin.x) / Self.cell).rounded(.down)), 0), i1 = min(Int(((hi.x - origin.x) / Self.cell).rounded(.up)), w - 1)
        let j0 = max(Int(((lo.y - origin.y) / Self.cell).rounded(.down)), 0), j1 = min(Int(((hi.y - origin.y) / Self.cell).rounded(.up)), h - 1)
        guard i0 <= i1, j0 <= j1 else { return }
        for j in j0...j1 {
            let z = origin.y + (Float(j) + 0.5) * Self.cell
            // Where this row crosses the ring's edges.
            var xs: [Float] = []
            for k in ring.indices {
                let a = ring[k], b = ring[(k + 1) % ring.count]
                if (a.y > z) != (b.y > z) { xs.append(a.x + (z - a.y) * (b.x - a.x) / (b.y - a.y)) }
            }
            xs.sort()
            var k = 0
            while k + 1 < xs.count {
                let a = Int(((xs[k] - origin.x) / Self.cell - 0.5).rounded(.up)), b = Int(((xs[k + 1] - origin.x) / Self.cell - 0.5).rounded(.down))
                let from = max(a, i0), to = min(b, i1)
                if from <= to {
                    for i in from...to {
                        let middle = SIMD2(origin.x + (Float(i) + 0.5) * Self.cell, z), square = j * w + i
                        each(&self, square, middle)
                    }
                }
                k += 2
            }
        }
    }

    /// The square `p` is in (into `tops`), or -1 off the grid.
    @inline(__always) func square(_ p: SIMD2<Float>) -> Int {
        let i = Int((p.x - origin.x) / Self.cell), j = Int((p.y - origin.y) / Self.cell)
        guard p.x >= origin.x, p.y >= origin.y, i < w, j < h else { return -1 }
        return j * w + i
    }
}

/// The things that can be hidden, as squares on a grid with the height of the tallest thing in each.
struct VisibilityTargets: Sendable {
    /// Side of a square, and the index of the thing in each square of the grid (-1 none).
    let size: Float
    let origin: SIMD2<Float>
    let w: Int
    let h: Int
    let index: [Int32]
    let tops: [Float]

    init(size: Float, squares: [(centre: SIMD2<Float>, top: Float)]) {
        self.size = size
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for s in squares { lo = simd_min(lo, s.centre); hi = simd_max(hi, s.centre) }
        guard !squares.isEmpty else { origin = .zero; w = 0; h = 0; index = []; tops = []; return }
        origin = lo - SIMD2(repeating: size / 2)
        w = Int(((hi.x - lo.x) / size).rounded()) + 1
        h = Int(((hi.y - lo.y) / size).rounded()) + 1
        var idx = [Int32](repeating: -1, count: w * h)
        for (k, s) in squares.enumerated() {
            let i = Int((s.centre.x - origin.x) / size), j = Int((s.centre.y - origin.y) / size)
            if i >= 0, j >= 0, i < w, j < h { idx[j * w + i] = Int32(k) }
        }
        index = idx
        tops = squares.map(\.top)
    }

    @inline(__always) func at(_ p: SIMD2<Float>) -> Int {
        let fx = (p.x - origin.x) / size, fz = (p.y - origin.y) / size
        guard fx >= 0, fz >= 0 else { return -1 }
        let i = Int(fx), j = Int(fz)
        guard i < w, j < h else { return -1 }
        return Int(index[j * w + i])
    }
}

struct CityVisibility: Sendable {
    let grid: OccluderGrid
    let cells: VisibilityTargets
    let chunks: VisibilityTargets
    /// The tallest thing anywhere: a ray whose horizon is above it can stop.
    let ceiling: Float
    /// The grid's `cells` (what overhanging buildings are drawn in) as places in `cells` and `chunks`: -1 for none.
    private let owners: [(cell: Int, chunk: Int)]

    /// The eye's height over the ground, above any camera this is used for.
    static let eyeHeight: Float = 7
    static let reach: Float = 3200
    static let rays = 720

    struct Seen: Sendable {
        var cells: [Bool]
        var chunks: [Bool]

        mutating func formUnion(_ o: Seen) {
            for i in cells.indices where o.cells[i] { cells[i] = true }
            for i in chunks.indices where o.chunks[i] { chunks[i] = true }
        }
    }

    init(grid: OccluderGrid, cells: [(centre: SIMD2<Float>, top: Float)], cellSize: Float, chunks: [(centre: SIMD2<Float>, top: Float)], chunkSize: Float) {
        self.grid = grid
        self.cells = VisibilityTargets(size: cellSize, squares: cells)
        self.chunks = VisibilityTargets(size: chunkSize, squares: chunks)
        let fine = self.cells, wide = self.chunks
        owners = grid.cells.map { key in
            let middle = (SIMD2(Float(key.x), Float(key.y)) + SIMD2(repeating: 0.5)) * cellSize
            return (fine.at(middle), wide.at(middle))
        }
        ceiling = max(cells.map(\.top).max() ?? 0, chunks.map(\.top).max() ?? 0)
    }

    /// What can be seen from any of `eyes` (world positions, the eye itself).
    func seen(from eyes: [SIMD3<Float>]) -> Seen {
        var out = Seen(cells: [Bool](repeating: false, count: cells.tops.count), chunks: [Bool](repeating: false, count: chunks.tops.count))
        let step = OccluderGrid.cell
        for eye in eyes {
            let o = SIMD2(eye.x, eye.z)
            for r in 0..<Self.rays {
                let a = Float(r) / Float(Self.rays) * 2 * .pi
                let dir = SIMD2(cos(a), sin(a))
                var horizon = -Float.infinity
                var d = step * 0.5
                while d < Self.reach {
                    let p = o + dir * d
                    let square = grid.square(p)
                    if square < 0 { break }
                    let top = grid.tops[square]
                    let c = cells.at(p)
                    if c >= 0, !out.cells[c], (cells.tops[c] - eye.y) / d > horizon { out.cells[c] = true }
                    let k = chunks.at(p)
                    if k >= 0, !out.chunks[k], (chunks.tops[k] - eye.y) / d > horizon { out.chunks[k] = true }
                    // What stands here but is drawn in another cell.
                    var over = grid.overhang(square)
                    while over >= 0 {
                        let o = grid.overhangs[Int(over)]
                        if (o.top - eye.y) / d > horizon {
                            let (cell, chunk) = owners[Int(o.cell)]
                            if cell >= 0 { out.cells[cell] = true }
                            if chunk >= 0 { out.chunks[chunk] = true }
                        }
                        over = o.next
                    }
                    // Nothing within a few metres hides anything (the eye may stand at a wall).
                    if d > 8, top > -.infinity {
                        horizon = max(horizon, (top - eye.y) / d)
                        if horizon > (ceiling - eye.y) / d { break }
                    }
                    d += step
                }
            }
        }
        return out
    }
}

extension OccluderGrid {
    /// One of the city's buildings, drawn in the cell `cell` (`Landmarks.Built.fineSize`): it hides what's behind it up to
    /// `top` if it's a whole building over 4 m (a raised part has air, or its podium, under it), and wherever it reaches out
    /// of its cell, the cell is seen from there. Its own top is taken high enough for its roof and what's on it.
    mutating func stand(_ s: Landmarks.CityBuild.Standing, cell: SIMD2<Int32>, top: Float) {
        let b = s.building
        if b.minHeight < 0.5, b.height > 4 { add(s.ring, top: top) }
        let roof: Float = b.kind == 2 ? 30 : 6
        own(s.ring, cell: cell, size: Landmarks.Built.fineSize, top: s.high + b.height + roof)
    }
}
