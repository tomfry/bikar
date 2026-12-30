import Foundation
import simd
import BikarCore
import BikarModelKit

/// The ground beside a road, drawn finer. The terrain's own cells are 6 m across at their nearest, wider than the strip
/// from a road's edge to the foot of a bank, so a cell with one corner under the road and the next up the bank would be
/// a ramp passing over the road's edge: a row of grass teeth across the tarmac, with the crowd behind it sunk to the
/// waist.
///
/// On a map with a height grid (the only ones whose ground can stand that steeply by a road), each cell beside a road
/// whose ground rises or falls from the road's is drawn as `parts` × `parts` cells (1.5 m at the nearest level); level
/// verges and open country stay as they are, but for the foot of a sheer bank (`foot`). So is one where roads join. Which cells those are follows from the ground at their corners alone, so
/// neighbouring tiles agree, and where a fine cell meets a plain one its points lie on the straight line between that
/// edge's ends, so there's no crack. What stands on the ground reads it the same way (`Tile.surface`, `Drawn.at`).
enum FineGround {
    /// How many fine cells a side of a plain one is cut into.
    static let parts = 4
    /// The coarsest level of detail cut (beyond it the road is a thread, kept clear by `TileBuilder`'s own rule).
    static let lastLevel = 2
    /// How far the ground at a cell's corner may stand over or under the road's own before the cell is cut.
    static let rise: Float = 0.3
    /// How steeply a cell may rise from one corner to another before it's cut, though all are level with a road (metres a
    /// metre of its side, as drawn): a little more than most climbs do.
    static let neck: Float = 0.22
    /// How far past a road's edge the foot of a sheer bank is still cut, and how steep one is (metres a metre of a cell's
    /// side, as drawn): in whole cells its rock ended in teeth 6 m tall. Close to only, and not on Smooth, which has no
    /// triangles for it.
    static let foot: Float = 20
    static let sheer: Float = 0.8

    static func applies(_ w: WorldModel) -> Bool { w.blocks == nil && w.hasHeightGrid }

    /// Whether the cell with these corners, `sp` metres across, is drawn fine: one within reach of a road (its bank, and,
    /// at the coarser levels, any the road runs through between its corners), on ground that isn't the road's level.
    static func cuts(_ a: WorldModel.Ground, _ b: WorldModel.Ground, _ c: WorldModel.Ground, _ d: WorldModel.Ground, sp: Float) -> Bool {
        let near = min(min(a.roadDist, b.roadDist), min(c.roadDist, d.roadDist))
        guard near < RouteMap.halfWidth + max(foot, sp * 0.75) else { return false }
        let high = max(max(a.h, b.h), max(c.h, d.h)), low = min(min(a.h, b.h), min(c.h, d.h))
        if near < RouteMap.halfWidth + max(9, sp * 0.75), max(max(abs(a.rise), abs(b.rise)), max(abs(c.rise), abs(d.rise))) > rise { return true }
        // Where roads join, each on a slope of its own.
        if near < RouteMap.halfWidth + max(9, sp * 0.75), a.joint || b.joint || c.joint || d.joint { return true }
        // Or across the neck of a hairpin, its corners each level with a leg of their own and the bank between the two.
        if high - low > neck * sp, near < RouteMap.halfWidth + max(9, sp * 0.75) { return true }
        // Or up the foot of a sheer bank.
        return high - low > sheer * sp && sp <= TileBuilder.spacing[0] && Hills.level.coarser != nil
    }

    /// Which way a fine cell of these corners is cut in two: along its slope's own level, so the edge of a bank that runs
    /// across the cells is a line rather than a row of teeth; one way and the other in turn (`even`) where it's all one.
    @inline(__always) static func splits(_ a: Float, _ b: Float, _ c: Float, _ d: Float, even: Bool) -> Bool {
        let across = abs(b - c), down = abs(a - d)
        return abs(across - down) > 0.2 ? across < down : even
    }

    /// The ground at a fine cell's corner.
    @inline(__always) static func ground(_ w: WorldModel, _ x: Float, _ z: Float, fine: Float) -> WorldModel.Ground {
        w.smoothGround(x, z, under: Double(fine) / 2)
    }

    /// The height at a place in a cell (`u`, `v` 0–1 across it) of corners `a` (0, 0), `b` (1, 0), `c` (0, 1) and `d`,
    /// on the two triangles the terrain cuts it into: one diagonal where its column and row add up even, the other where odd.
    @inline(__always) static func height(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ u: Float, _ v: Float, even: Bool) -> Float {
        if even { return u + v <= 1 ? a + (b - a) * u + (c - a) * v : d + (c - d) * (1 - u) + (b - d) * (1 - v) }
        return v >= u ? a + (d - c) * u + (c - a) * v : a + (b - a) * u + (d - b) * v
    }

    /// A corner's normal: the ground's on each side of it, counted by how level it is, so the lip and the foot of a drop are
    /// the level's. (Counted by their slopes, the sheer would win, and the level beside it be lit and laid as a wall.)
    static func normal(_ h: Float, west: Float, east: Float, north: Float, south: Float, apart: Float) -> SIMD3<Float> {
        var up = SIMD3<Float>()
        for dx in [h - west, east - h] {
            for dz in [h - north, south - h] {
                let n = simd_normalize(SIMD3(-dx, apart, -dz))
                up += n * n.y
            }
        }
        return simd_normalize(up)
    }

    // MARK: A tile's

    /// The fine cells of one tile: which of its cells are cut, and the heights drawn in them.
    struct Tile: Sendable {
        let x0: Float, z0: Float, sp: Float
        let n: Int
        /// By cell, with a ring of the neighbouring tiles' round them.
        fileprivate var cut: [Bool]
        /// The drawn height, and the mesh's vertex, at each fine corner in or on the edge of a cut cell.
        fileprivate var heights: [Float]
        fileprivate var vertices: [UInt32]

        @inline(__always) func isCut(_ i: Int, _ j: Int) -> Bool { cut[(j + 1) * (n + 2) + i + 1] }
        @inline(__always) fileprivate func at(_ i: Int, _ j: Int) -> Int { j * (n * parts + 1) + i }

        /// The drawn height at a point in one of the cut cells, or nil outside them.
        func surface(_ x: Float, _ z: Float) -> Float? {
            let gx = (x - x0) / sp, gz = (z - z0) / sp
            let i = min(max(Int(gx), 0), n - 1), j = min(max(Int(gz), 0), n - 1)
            guard isCut(i, j) else { return nil }
            let fx = min(max(gx - Float(i), 0), 1) * Float(parts), fz = min(max(gz - Float(j), 0), 1) * Float(parts)
            let a = min(Int(fx), parts - 1), b = min(Int(fz), parts - 1)
            let p = i * parts + a, q = j * parts + b
            let h = (heights[at(p, q)], heights[at(p + 1, q)], heights[at(p, q + 1)], heights[at(p + 1, q + 1)])
            return FineGround.height(h.0, h.1, h.2, h.3, fx - Float(a), fz - Float(b), even: FineGround.splits(h.0, h.1, h.2, h.3, even: (p + q) % 2 == 0))
        }

        /// The mesh's vertices along one of the tile's edges, for its skirt: `cell` gives the cells along it, `corner` the
        /// fine corner at a step along it; a plain cell's ends only.
        func edge(_ cell: (Int) -> (Int, Int), _ corner: (Int) -> (Int, Int), plain: (Int) -> UInt32) -> [Int] {
            var out: [Int] = []
            func add(_ v: UInt32) { if out.last != Int(v) { out.append(Int(v)) } }
            for k in 0..<n {
                let c = cell(k)
                if isCut(c.0, c.1) {
                    for s in 0...parts { let f = corner(k * parts + s); add(vertices[at(f.0, f.1)]) }
                } else {
                    add(plain(k)); add(plain(k + 1))
                }
            }
            return out
        }
    }

    /// Lays a tile's fine cells into its mesh, whose plain vertices are in already (row by row, `n + 1` a side), and says
    /// which they are; nil where it has none. `grounds`: the ground at the tile's plain corners with a ring round them.
    ///
    /// Each fine corner has its own height, normal and colour; the sun's shadow and the hollows' shade are its cell's,
    /// between the cell's corners (marching to the sun again for each would double a tile's work). `props`: whether the tile
    /// has its trees, or is too far off for them and shows its woods as their crowns' colour. `bare`: as `TileBuilder.build`'s
    /// nearest ring, for the photographs' verge.
    static func lay(_ w: WorldModel, x0: Float, z0: Float, sp: Float, n: Int, lod: Int, grounds: [WorldModel.Ground], slopes: [Float],
                    props: Bool = true, bare: Bool = false, into mesh: inout MeshData) -> Tile? {
        guard lod <= lastLevel, applies(w) else { return nil }
        let ring = n + 3, side = n * parts + 1
        var cut = [Bool](repeating: false, count: (n + 2) * (n + 2))
        var any = false
        for j in -1...n {
            for i in -1...n {
                let k = (j + 1) * ring + i + 1
                guard cuts(grounds[k], grounds[k + 1], grounds[k + ring], grounds[k + ring + 1], sp: sp) else { continue }
                cut[(j + 1) * (n + 2) + i + 1] = true
                if i >= 0, j >= 0, i < n, j < n { any = true }
            }
        }
        // The plain corners round them are lit by the level ground beside a drop too, not by the drop (both tiles alike).
        if lod == 0 {
            for j in 0...n {
                for i in 0...n where cut[j * (n + 2) + i] || cut[j * (n + 2) + i + 1] || cut[(j + 1) * (n + 2) + i] || cut[(j + 1) * (n + 2) + i + 1] {
                    let k = (j + 1) * ring + i + 1, h = grounds[k].h
                    mesh.normals[j * (n + 1) + i] = normal(h, west: grounds[k - 1].h, east: grounds[k + 1].h, north: grounds[k - ring].h, south: grounds[k + ring].h, apart: sp)
                }
            }
        }
        guard any else { return nil }
        let woods = Forests.plan(w), patches = Hills.book(w)?.patches
        var tile = Tile(x0: x0, z0: z0, sp: sp, n: n, cut: cut, heights: [Float](repeating: .nan, count: side * side),
                        vertices: [UInt32](repeating: .max, count: side * side))
        let fine = sp / Float(parts)
        // The true ground's heights at the fine corners asked for so far, and a ring round the tile's, for the slopes.
        let wide = side + 2
        var known = [Float](repeating: .nan, count: wide * wide)
        func trueHeight(_ p: Int, _ q: Int) -> Float {
            let k = (q + 1) * wide + p + 1
            if known[k].isNaN { known[k] = ground(w, x0 + Float(p) * fine, z0 + Float(q) * fine, fine: fine).h }
            return known[k]
        }
        // Further off, a corner beside a road keeps under it for a fine triangle's reach.
        let clear = RouteMap.halfWidth + fine * 1.45

        /// The vertex at a fine corner: a plain one of the tile's, one on the line between two, or one of its own.
        func vertex(_ p: Int, _ q: Int) -> UInt32 {
            let slot = tile.at(p, q)
            if tile.vertices[slot] != .max { return tile.vertices[slot] }
            let i = p / parts, j = q / parts, u = p % parts, v = q % parts
            let id: UInt32
            let whole: Bool
            switch (u, v) {
            case (0, 0): whole = tile.isCut(i - 1, j - 1) && tile.isCut(i, j - 1) && tile.isCut(i - 1, j) && tile.isCut(i, j)
            case (_, 0): whole = tile.isCut(i, j - 1) && tile.isCut(i, j)
            case (0, _): whole = tile.isCut(i - 1, j) && tile.isCut(i, j)
            default: whole = true
            }
            // The plain corners round it, and how much of each it is.
            let i1 = min(i + 1, n), j1 = min(j + 1, n)
            let corners = [j * (n + 1) + i, j * (n + 1) + i1, j1 * (n + 1) + i, j1 * (n + 1) + i1]
            let fu = Float(u) / Float(parts), fv = Float(v) / Float(parts)
            let shares = [(1 - fu) * (1 - fv), fu * (1 - fv), (1 - fu) * fv, fu * fv]
            func between<V: SIMD>(_ of: (Int) -> V) -> V where V.Scalar == Float {
                var out = V()
                for k in 0..<4 where shares[k] > 0 { out += of(corners[k]) * shares[k] }
                return out
            }
            if !whole, u == 0, v == 0 {
                id = UInt32(corners[0])
            } else if !whole {
                let c = between { mesh.colors[$0] }
                let position = between { mesh.positions[$0] }, normal = simd_normalize(between { mesh.normals[$0] })
                let light = between { mesh.uvs[$0] }, surface = between { mesh.uvs2[$0] }
                mesh.normals.append(normal)
                id = mesh.vertex(position, SIMD3(c.x, c.y, c.z), uv: light, alpha: c.w)
                mesh.uvs2.append(surface)
            } else {
                let x = x0 + Float(p) * fine, z = z0 + Float(q) * fine
                let g = ground(w, x, z, fine: fine)
                known[(q + 1) * wide + p + 1] = g.h
                let up = normal(g.h, west: trueHeight(p - 1, q), east: trueHeight(p + 1, q), north: trueHeight(p, q - 1), south: trueHeight(p, q + 1), apart: fine)
                var slope: Float = 0
                for k in 0..<4 { slope += slopes[corners[k]] * shares[k] }
                // (A sheer bank between two of them is its own rock.)
                slope = max(slope, 1 - up.y)
                var look = Forests.canopyLook(woods, w, SIMD2(x, z), g, slope: slope, w.groundLook(g, x: x, z: z, slope: slope, footprint: sp, bare: bare))
                if let patches {
                    // (Its hollow as the plain corners round it have it, so the two are one ground.)
                    func dip(_ k: Int) -> Float {
                        let i = k % (n + 1), j = k / (n + 1), c = (j + 1) * ring + i + 1
                        return Hills.dip((grounds[c - 1].h + grounds[c + 1].h + grounds[c - ring].h + grounds[c + ring].h) / 4, grounds[c].h, apart: sp)
                    }
                    var deep: Float = 0
                    for k in 0..<4 { deep += dip(corners[k]) * shares[k] }
                    look.colour *= Hills.tone(patches, w, SIMD2(x, z), g, slope: slope, surface: look.surface, footprint: sp, dip: deep)
                }
                var y = g.h
                if lod >= 1, g.roadDist < clear, let low = w.index.lowestPass(SIMD2(x, z), within: clear) { y = min(y, low - 0.25) }
                let light = between { mesh.uvs[$0] }
                mesh.normals.append(up)
                let road = bare ? GroundPhotos.packed(w.vergeOut(g, SIMD2(x, z))) : 1
                id = mesh.vertex(SIMD3(x, y, z), (props ? look.colour : Forests.crownLook(woods, w, SIMD2(x, z), g, slope: slope, look.colour)) / road, uv: light, alpha: road)
                mesh.uvs2.append(w.marked(look.surface, g))
            }
            tile.vertices[slot] = id
            tile.heights[slot] = mesh.positions[Int(id)].y
            return id
        }
        for j in 0..<n {
            for i in 0..<n where tile.isCut(i, j) {
                for q in (j * parts)..<((j + 1) * parts) {
                    for p in (i * parts)..<((i + 1) * parts) {
                        let a = vertex(p, q), b = vertex(p + 1, q), c = vertex(p, q + 1), d = vertex(p + 1, q + 1)
                        let split = splits(mesh.positions[Int(a)].y, mesh.positions[Int(b)].y, mesh.positions[Int(c)].y, mesh.positions[Int(d)].y, even: (p + q) % 2 == 0)
                        if split { mesh.tri(a, c, b); mesh.tri(b, c, d) } else { mesh.tri(a, c, d); mesh.tri(a, d, b) }
                    }
                }
            }
        }
        return tile
    }

    // MARK: Anywhere

    /// The ground as the nearest level draws it, fine cells and all, at any point of the world: for what's built on it
    /// away from its tile (`Landmarks.CityBuild.DrawnGround`). Its heights are kept, as neighbours share them; one
    /// builder's, on one thread.
    final class Drawn {
        private let w: WorldModel
        private let sp = TileBuilder.spacing[0]
        private var plain: [SIMD2<Int32>: WorldModel.Ground] = [:]
        private var cut: [SIMD2<Int32>: Bool] = [:]
        private var fine: [SIMD2<Int32>: Float] = [:]

        init?(_ w: WorldModel) {
            guard FineGround.applies(w) else { return nil }
            self.w = w
        }

        private func corner(_ i: Int32, _ j: Int32) -> WorldModel.Ground {
            let k = SIMD2(i, j)
            if let g = plain[k] { return g }
            let g = w.ground(Float(i) * sp, Float(j) * sp)
            plain[k] = g
            return g
        }

        private func isCut(_ i: Int32, _ j: Int32) -> Bool {
            let k = SIMD2(i, j)
            if let c = cut[k] { return c }
            let c = FineGround.cuts(corner(i, j), corner(i + 1, j), corner(i, j + 1), corner(i + 1, j + 1), sp: sp)
            cut[k] = c
            return c
        }

        /// The height drawn at a fine corner (counted in fine cells from the world's middle), as `lay` has it.
        private func height(_ p: Int32, _ q: Int32) -> Float {
            let k = SIMD2(p, q)
            if let h = fine[k] { return h }
            let m = Int32(parts)
            let u = (p % m + m) % m, v = (q % m + m) % m, i = (p - u) / m, j = (q - v) / m
            let h: Float
            func own() -> Float { FineGround.ground(w, Float(p) * sp / Float(parts), Float(q) * sp / Float(parts), fine: sp / Float(parts)).h }
            func line(_ a: Float, _ b: Float, _ t: Int32) -> Float { a + (b - a) * Float(t) / Float(parts) }
            switch (u, v) {
            case (0, 0): h = isCut(i - 1, j - 1) && isCut(i, j - 1) && isCut(i - 1, j) && isCut(i, j) ? own() : corner(i, j).h
            case (_, 0): h = isCut(i, j - 1) && isCut(i, j) ? own() : line(corner(i, j).h, corner(i + 1, j).h, u)
            case (0, _): h = isCut(i - 1, j) && isCut(i, j) ? own() : line(corner(i, j).h, corner(i, j + 1).h, v)
            default: h = own()
            }
            fine[k] = h
            return h
        }

        func at(_ p: SIMD2<Float>) -> Float {
            let fx = p.x / sp, fz = p.y / sp
            let i = Int32(fx.rounded(.down)), j = Int32(fz.rounded(.down))
            let u = fx - Float(i), v = fz - Float(j)
            guard isCut(i, j) else {
                return FineGround.height(corner(i, j).h, corner(i + 1, j).h, corner(i, j + 1).h, corner(i + 1, j + 1).h, u, v, even: (i + j) & 1 == 0)
            }
            let gu = u * Float(parts), gv = v * Float(parts)
            let a = min(Int32(gu), Int32(parts) - 1), b = min(Int32(gv), Int32(parts) - 1)
            let c = i * Int32(parts) + a, d = j * Int32(parts) + b
            let h = (height(c, d), height(c + 1, d), height(c, d + 1), height(c + 1, d + 1))
            return FineGround.height(h.0, h.1, h.2, h.3, gu - Float(a), gv - Float(b), even: FineGround.splits(h.0, h.1, h.2, h.3, even: (c + d) & 1 == 0))
        }
    }
}
