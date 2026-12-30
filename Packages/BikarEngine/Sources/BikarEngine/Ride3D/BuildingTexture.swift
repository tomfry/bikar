import Foundation
import Metal
import simd
import BikarCore
import BikarModelKit

/// The building materials' atlas (see `BuildMat` and `WorldShaders.vernacular`): sixteen tiles, four by four, each a
/// patch of wall or roof that repeats without a seam. Like the noise texture its channels are numbers, not colours
/// (the house's own vertex colour says what colour the brick or the render is):
///   R  shade, 0.5 = the vertex colour as it is, with the relief (lit from above and a little from the left) baked in
///   G  a random number for each brick, stone, board, slate or tile, so each can be a touch lighter or warmer
///   B  the joints: mortar between bricks and stones, the dark gap between boards, slates and tiles
///   A  an accent: a burnt brick, flint's white rind, render fallen away to the stone, lichen, a knot or a check
/// Each tile is 256 texels: a 240-texel repeat in the middle and 8 texels of the same pattern wrapped round it, and
/// each of the four mip levels is filtered inside its own tile, so a tile never bleeds into its neighbour. Drawn once,
/// in code.
extension RetroTextures {
    nonisolated(unsafe) static let building: MTLTexture? = BuildingAtlas.make()
}

enum BuildingAtlas {
    static let tile = 256, pad = 8, inner = 240, grid = 4, levels = 4
    static let size = tile * grid

    /// One texel of a tile before it's shaded: relief height, the unit's random number, joint, accent and tone.
    struct Texel {
        var h: Float = 1
        var id: Float = 0.5
        var joint: Float = 0
        var accent: Float = 0
        var tone: Float = 0
    }

    static func make() -> MTLTexture? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let start = Date()
        // Each tile's inner repeat, shaded, as RGBA in 0…1.
        var tiles: [[SIMD4<Float>]] = []
        for t in 0..<(grid * grid) { tiles.append(shade(field(t), relief: reliefScale(t))) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: true)
        d.mipmapLevelCount = levels
        d.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        for level in 0..<levels {
            let k = 1 << level
            let n = inner / k, p = pad / k, ts = tile / k, w = size / k
            var px = [UInt8](repeating: 0, count: w * w * 4)
            for (t, src) in tiles.enumerated() {
                // This level's repeat: each texel the average of k × k of the full-size one.
                var lv = [SIMD4<Float>](repeating: .zero, count: n * n)
                for y in 0..<n {
                    for x in 0..<n {
                        var s = SIMD4<Float>.zero
                        for yy in 0..<k { for xx in 0..<k { s += src[(y * k + yy) * inner + x * k + xx] } }
                        lv[y * n + x] = s / Float(k * k)
                    }
                }
                let ox = (t % grid) * ts, oy = (t / grid) * ts
                for y in 0..<ts {
                    let sy = ((y - p) % n + n) % n
                    for x in 0..<ts {
                        let sx = ((x - p) % n + n) % n
                        let v = simd_clamp(lv[sy * n + sx], SIMD4(repeating: 0), SIMD4(repeating: 1)) * 255 + 0.5
                        let o = ((oy + y) * w + ox + x) * 4
                        px[o] = UInt8(v.x); px[o + 1] = UInt8(v.y); px[o + 2] = UInt8(v.z); px[o + 3] = UInt8(v.w)
                    }
                }
            }
            tex.replace(region: MTLRegionMake2D(0, 0, w, w), mipmapLevel: level, withBytes: px, bytesPerRow: w * 4)
        }
        if LaunchFlags.perf { print(String(format: "[perf] building atlas drawn in %.0f ms", Date().timeIntervalSince(start) * 1000)) }
        return tex
    }

    /// How strongly a tile's relief shows in its shade (roofs and rough stone more than render).
    private static func reliefScale(_ t: Int) -> Float {
        switch t {
        case 4, 8, 14: return 2.2
        case 9, 12: return 1.6
        default: return 1.3
        }
    }

    /// Bakes the light into a tile: R from the tone and the relief's slope (light from above, a little from the left).
    private static func shade(_ f: [Texel], relief: Float) -> [SIMD4<Float>] {
        let n = inner
        var out = [SIMD4<Float>](repeating: .zero, count: n * n)
        for y in 0..<n {
            let up = ((y + 1) % n) * n, down = ((y - 1 + n) % n) * n, row = y * n
            for x in 0..<n {
                let t = f[row + x]
                let dv = f[up + x].h - f[down + x].h
                let du = f[row + (x + 1) % n].h - f[row + (x - 1 + n) % n].h
                let lit = (-dv * 1.0 - du * 0.45) * relief
                let r = 0.5 + t.tone + lit * 0.8 - t.joint * 0.06
                out[row + x] = SIMD4(r, t.id, t.joint, t.accent)
            }
        }
        return out
    }

    // MARK: Pattern helpers (all repeat across the tile)

    @inline(__always) static func hash(_ a: Int, _ b: Int, _ s: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: a &* 374_761_393 &+ b &* 668_265_263 &+ s &* 1_274_126_177)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Float(h & 0xFFFFFF) / Float(0x1000000)
    }

    /// Value noise repeating every 1 in u and v, with `px` × `py` cells across the tile.
    static func noise(_ u: Float, _ v: Float, _ px: Int, _ py: Int, _ seed: Int) -> Float {
        let x = u * Float(px), y = v * Float(py)
        let fx = x.rounded(.down), fy = y.rounded(.down)
        let i = ((Int(fx) % px) + px) % px, j = ((Int(fy) % py) + py) % py
        let i1 = (i + 1) % px, j1 = (j + 1) % py
        var a = x - fx, b = y - fy
        a = a * a * (3 - 2 * a); b = b * b * (3 - 2 * b)
        let h00 = hash(i, j, seed), h10 = hash(i1, j, seed), h01 = hash(i, j1, seed), h11 = hash(i1, j1, seed)
        return (h00 + (h10 - h00) * a) * (1 - b) + (h01 + (h11 - h01) * a) * b
    }

    /// Fractal noise from `cells` cells across, doubling `octaves` times (0…1, about 0.5 on average).
    static func fbm(_ u: Float, _ v: Float, _ cells: Int, _ octaves: Int, _ seed: Int) -> Float {
        var s: Float = 0, a: Float = 0.5, total: Float = 0, c = cells
        for o in 0..<octaves {
            s += noise(u, v, c, c, seed &+ o &* 31) * a
            total += a
            a *= 0.5
            c *= 2
        }
        return s / total
    }

    /// A repeating Voronoi pattern of `nx` × `ny` jittered cells over a tile `w` × `h` metres: the nearest cell and how
    /// far (metres) the point is from that cell's edge.
    static func voronoi(_ u: Float, _ v: Float, nx: Int, ny: Int, w: Float, h: Float, jitter: Float, seed: Int)
        -> (id: Float, edge: Float, centre: Float, ci: Int, cj: Int) {
        let x = u * Float(nx), y = v * Float(ny)
        let cx = Int(x.rounded(.down)), cy = Int(y.rounded(.down))
        let sx = w / Float(nx), sy = h / Float(ny)
        func point(_ i: Int, _ j: Int) -> SIMD2<Float> {
            let wi = ((i % nx) + nx) % nx, wj = ((j % ny) + ny) % ny
            return SIMD2(Float(i) + 0.5 + (hash(wi, wj, seed) - 0.5) * jitter, Float(j) + 0.5 + (hash(wi, wj, seed &+ 7) - 0.5) * jitter)
        }
        let p = SIMD2(x, y)
        var best: Float = .greatestFiniteMagnitude, bi = 0, bj = 0
        var bp = SIMD2<Float>.zero
        for dj in -1...1 {
            for di in -1...1 {
                let q = point(cx + di, cy + dj)
                let d = (q - p) * SIMD2(sx, sy)
                let dd = simd_length_squared(d)
                if dd < best { best = dd; bi = cx + di; bj = cy + dj; bp = q }
            }
        }
        var edge: Float = .greatestFiniteMagnitude
        for dj in -2...2 {
            for di in -2...2 {
                let i = bi + di, j = bj + dj
                if i == bi && j == bj { continue }
                let q = point(i, j)
                let a = bp * SIMD2(sx, sy), b = q * SIMD2(sx, sy), pp = p * SIMD2(sx, sy)
                let n = simd_normalize(b - a)
                edge = min(edge, simd_dot((a + b) / 2 - pp, n))
            }
        }
        let wi = ((bi % nx) + nx) % nx, wj = ((bj % ny) + ny) % ny
        return (hash(wi, wj, seed &+ 13), edge, sqrt(best), wi, wj)
    }

    /// Cuts a length into pieces between `lo` and `hi` that add up to it exactly, for courses and runs of units.
    static func runs(_ total: Float, _ lo: Float, _ hi: Float, seed: Int) -> [Float] {
        var out: [Float] = [0]
        var x: Float = 0, k = 0
        while x < total {
            x += lo + (hi - lo) * hash(k, 3, seed)
            out.append(x)
            k += 1
        }
        let s = total / x
        return out.map { $0 * s }
    }

    /// Which piece of `edges` (ascending, from 0 to the total) holds `x`, and how far it is from each end.
    static func piece(_ x: Float, _ edges: [Float]) -> (k: Int, from: Float, to: Float) {
        var k = 0
        while k < edges.count - 2 && edges[k + 1] <= x { k += 1 }
        return (k, x - edges[k], edges[k + 1] - x)
    }

    @inline(__always) static func ss(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: The tiles

    /// Tile `t`'s texels, row by row (row index runs up the wall or up the roof's slope).
    static func field(_ t: Int) -> [Texel] {
        let n = inner
        var f = [Texel](repeating: Texel(), count: n * n)
        let gen: (Float, Float) -> Texel
        switch t {
        case 0: gen = brick()
        case 1: gen = flint()
        case 2: gen = ashlar()
        case 3: gen = rubble()
        case 4: gen = render()
        case 5: gen = weatherboard()
        case 6: gen = logs()
        case 7: gen = battens()
        case 8: gen = adobe()
        case 9: gen = pantile()
        case 10: gen = slate()
        case 11: gen = shingle()
        case 12: gen = stoneSlab()
        case 13: gen = plainTile()
        case 14: gen = screed()
        default: gen = { _, _ in Texel(h: 1, id: 0.5, joint: 0, accent: 0, tone: 0) }
        }
        for y in 0..<n {
            let v = (Float(y) + 0.5) / Float(n)
            for x in 0..<n { f[y * n + x] = gen((Float(x) + 0.5) / Float(n), v) }
        }
        return f
    }

    /// 0 · Brick, 1.8 m: stretcher courses 75 mm high, a course of headers every sixth, mortar 12 mm, a few
    /// over-burnt bricks.
    static func brick() -> (Float, Float) -> Texel {
        let s: Float = 1.8, course: Float = 0.075
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / course), 23)
            let fy = Y - Float(r) * course
            let header = r % 6 == 5
            let len: Float = header ? 0.1125 : 0.225
            let count = header ? 16 : 8
            var xx = X + (header ? 0.056 : (r % 2 == 0 ? 0 : 0.1125))
            if xx >= s { xx -= s }
            let k = min(Int(xx / len), count - 1)
            let fx = xx - Float(k) * len
            let rough = (noise(u, v, 96, 96, 11) - 0.5) * 0.004
            let e = min(min(fx, len - fx), min(fy, course - fy)) + rough
            let joint = 1 - ss(0.0045, 0.0075, e)
            let id = hash(k, r, 1)
            let tone = (hash(k, r, 2) - 0.5) * 0.08 + (noise(u, v, 240, 240, 3) - 0.5) * 0.08 + (noise(u, v, 60, 60, 4) - 0.5) * 0.05
            return Texel(h: 0.25 + 0.75 * ss(0.004, 0.014, e), id: id, joint: joint, accent: hash(k, r, 5) < 0.07 ? 1 : 0, tone: tone)
        }
    }

    /// 1 · Flint, 1.2 m: knapped nodules set in lime, glassy and dark, some with their white rind showing.
    static func flint() -> (Float, Float) -> Texel {
        let s: Float = 1.2
        return { u, v in
            let c = voronoi(u, v, nx: 10, ny: 13, w: s, h: s, jitter: 0.85, seed: 21)
            let e = c.edge + (noise(u, v, 48, 48, 22) - 0.5) * 0.008
            let joint = 1 - ss(0.009, 0.014, e)
            let dome = sqrt(ss(0.01, 0.045, e))
            let glass = (noise(u, v, 120, 120, 23) - 0.5) * 0.16 + (noise(u, v, 30, 30, 24) - 0.5) * 0.08
            let rind = c.id < 0.5 ? (1 - ss(0.015, 0.024, e)) * (1 - joint) : 0
            return Texel(h: 0.3 + 0.7 * dome, id: c.id, joint: joint, accent: rind, tone: glass)
        }
    }

    /// 2 · Coursed stone, 2.4 m: seven courses of dressed blocks of different heights and lengths, thin joints,
    /// chisel-worked faces and weathered arrises.
    static func ashlar() -> (Float, Float) -> Texel {
        let s: Float = 2.4
        let rows = runs(s, 0.26, 0.46, seed: 31)
        let blocks = (0..<(rows.count - 1)).map { runs(s, 0.36, 0.9, seed: 40 + $0) }
        return { u, v in
            let X = u * s, Y = v * s
            let r = piece(Y, rows)
            var xx = X + Float(r.k) * 0.37
            if xx >= s { xx -= s }
            let b = piece(xx, blocks[r.k])
            let rough = (noise(u, v, 80, 80, 32) - 0.5) * 0.005
            let e = min(min(b.from, b.to), min(r.from, r.to)) + rough
            let joint = 1 - ss(0.004, 0.0085, e)
            let face = (noise(u, v, 12, 12, 33 + b.k) - 0.5) * 0.12
            let chisel = (noise(u, v, 200, 200, 34) - 0.5) * 0.07 + (noise(u, v, 50, 50, 35) - 0.5) * 0.05
            let worn = -0.06 * (1 - ss(0.0, 0.05, e))
            let id = hash(b.k, r.k, 36)
            return Texel(h: 0.3 + 0.7 * ss(0.004, 0.02, e) + face, id: id, joint: joint, accent: 0,
                         tone: (hash(b.k, r.k, 37) - 0.5) * 0.08 + chisel + worn)
        }
    }

    /// 3 · Rubble, 2.4 m: field stones laid roughly in courses, wider than tall, in a thick lime mortar.
    static func rubble() -> (Float, Float) -> Texel {
        let s: Float = 2.4
        return { u, v in
            let c = voronoi(u, v, nx: 8, ny: 12, w: s, h: s, jitter: 0.9, seed: 51)
            let e = c.edge + (noise(u, v, 40, 40, 52) - 0.5) * 0.018
            let joint = 1 - ss(0.011, 0.019, e)
            let dome = sqrt(ss(0.012, 0.08, e)) + (noise(u, v, 30, 30, 53) - 0.5) * 0.25
            let tone = (c.id - 0.5) * 0.06 + (fbm(u, v, 24, 3, 54) - 0.5) * 0.14
            return Texel(h: 0.25 + 0.65 * dome, id: c.id, joint: joint, accent: 0, tone: tone)
        }
    }

    /// 4 · Render, 4 m: lime render, trowelled and mottled, fallen away here and there to the rubble under it.
    static func render() -> (Float, Float) -> Texel {
        return { u, v in
            let mottle = (fbm(u, v, 4, 4, 61) - 0.5) * 0.14 + (noise(u, v, 160, 160, 62) - 0.5) * 0.04
            let trowel = (noise(u, v, 24, 70, 63) - 0.5) * 0.05
            let hole = ss(0.68, 0.72, fbm(u, v, 6, 4, 64))
            var t = Texel(h: 1 + (noise(u, v, 120, 120, 65) - 0.5) * 0.06, id: 0.5, joint: 0, accent: 0, tone: mottle + trowel)
            if hole > 0 {
                let c = voronoi(u, v, nx: 16, ny: 22, w: 4, h: 4, jitter: 0.9, seed: 66)
                let joint = 1 - ss(0.01, 0.017, c.edge)
                let dome = sqrt(ss(0.01, 0.06, c.edge))
                t.h = 1 - hole * (0.62 - 0.3 * dome)
                t.joint = joint * hole
                t.accent = hole
                t.id = 0.5 + (c.id - 0.5) * hole
                t.tone = mottle * (1 - hole) + hole * ((c.id - 0.5) * 0.12 + (noise(u, v, 90, 90, 67) - 0.5) * 0.1)
            }
            return t
        }
    }

    /// 5 · Weatherboard, 2 m: lapped boards 200 mm deep, a shadow under each lap, butt joints, the grain along them.
    static func weatherboard() -> (Float, Float) -> Texel {
        let s: Float = 2.0, board: Float = 0.2
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / board), 9)
            let fy = Y - Float(r) * board
            let cut = hash(r, 0, 71) * s
            var dx = abs(X - cut); dx = min(dx, s - dx)
            let seg = X < cut ? 0 : 1
            // Each board's lower edge laps over the top of the one below: the shadow is at the top of each board.
            let lap = ss(board - 0.014, board - 0.002, fy)
            let butt = 1 - ss(0.002, 0.005, dx)
            let grain = (noise(u, v, 6, 160, 72 + r) - 0.5) * 0.1 + (noise(u, v, 30, 240, 73) - 0.5) * 0.05
            let knot = hash(r, seg, 74) < 0.3 ? (1 - ss(0.01, 0.02, simd_length(SIMD2(X - hash(r, seg, 75) * s, fy - 0.1)))) : 0
            return Texel(h: 0.35 + 0.65 * (1 - fy / board), id: hash(r, seg, 76), joint: max(lap, butt), accent: knot, tone: grain)
        }
    }

    /// 6 · Logs, 2.4 m: squared timbers 240 mm high laid one on another, rounded at the edges, dark chinking between,
    /// long checks in some, a joint in each course.
    static func logs() -> (Float, Float) -> Texel {
        let s: Float = 2.4, course: Float = 0.24
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / course), 9)
            let fy = Y - Float(r) * course
            let x = (fy - course / 2) / (course / 2)
            let profile = 1 - pow(abs(x), 6)
            let cut = hash(r, 1, 81) * s
            var dx = abs(X - cut); dx = min(dx, s - dx)
            let seg = X < cut ? 0 : 1
            let chink = ss(0.8, 0.94, abs(x))
            let butt = 1 - ss(0.003, 0.007, dx)
            let grain = (noise(u, v, 5, 200, 82 + r) - 0.5) * 0.12 + (noise(u, v, 40, 240, 83) - 0.5) * 0.06
            let checkY = (hash(r, seg, 84) - 0.5) * 0.12
            let check = hash(r, seg, 85) < 0.5 ? (1 - ss(0.0, 0.004, abs(fy - course / 2 - checkY))) * ss(0.3, 0.6, noise(u, v, 10, 2, 86 + r)) : 0
            return Texel(h: 0.2 + 0.8 * profile, id: hash(r, seg, 87), joint: max(chink, butt), accent: check, tone: grain)
        }
    }

    /// 7 · Board and batten, 2.4 m: upright boards 200 mm wide with a batten over each joint.
    static func battens() -> (Float, Float) -> Texel {
        let s: Float = 2.4, board: Float = 0.2
        return { u, v in
            let X = u * s, Y = v * s
            let k = min(Int(X / board), 11)
            let fx = X - Float(k) * board
            let e = min(fx, board - fx)
            let batten = 1 - ss(0.022, 0.028, e)
            let cut = hash(k, 2, 91) * s
            var dy = abs(Y - cut); dy = min(dy, s - dy)
            let butt = (1 - ss(0.002, 0.005, dy)) * (1 - batten)
            let grain = (noise(u, v, 240, 6, 92 + k) - 0.5) * 0.1 + (noise(u, v, 240, 30, 93) - 0.5) * 0.05
            let seg = Y < cut ? 0 : 1
            return Texel(h: 0.5 + 0.5 * batten, id: hash(k, seg, 94) * (1 - batten) + hash(k, 9, 95) * batten,
                         joint: butt, accent: 0, tone: grain + batten * 0.04)
        }
    }

    /// 8 · Adobe, 3 m: mud plaster in soft lumps, the courses of mud brick showing where it has washed away, flecks of
    /// straw.
    static func adobe() -> (Float, Float) -> Texel {
        let s: Float = 3.0
        return { u, v in
            let X = u * s, Y = v * s
            let lump = fbm(u, v, 5, 4, 101)
            let worn = ss(0.6, 0.66, fbm(u, v, 5, 3, 102))
            let course: Float = 0.12, len: Float = 0.375
            let r = min(Int(Y / course), 24)
            let fy = Y - Float(r) * course
            var xx = X + (r % 2 == 0 ? 0 : len / 2)
            if xx >= s { xx -= s }
            let k = min(Int(xx / len), 7)
            let fx = xx - Float(k) * len
            let e = min(min(fx, len - fx), min(fy, course - fy)) + (noise(u, v, 60, 60, 103) - 0.5) * 0.01
            let joint = (1 - ss(0.006, 0.014, e)) * worn
            let straw = noise(u, v, 240, 240, 104) > 0.8 && noise(u, v, 120, 40, 105) > 0.55 ? Float(1) : 0
            let tone = (lump - 0.5) * 0.12 + (noise(u, v, 200, 200, 106) - 0.5) * 0.05 + worn * ((hash(k, r, 107) - 0.5) * 0.08 - 0.03)
            return Texel(h: lump * 0.9 - worn * 0.2 * (1 - joint), id: 0.5 + (hash(k, r, 108) - 0.5) * worn, joint: joint, accent: straw * (1 - worn), tone: tone)
        }
    }

    /// 9 · Pantiles, 2.4 m: channel tiles and cover tiles in rows up the slope, each row's lower edge throwing a
    /// shadow on the row below, the odd patch of lichen.
    static func pantile() -> (Float, Float) -> Texel {
        let s: Float = 2.4, pitch: Float = 0.2, row: Float = 0.4
        return { u, v in
            let X = u * s, Y = v * s
            let c = min(Int(X / pitch), 11)
            let x = (X - Float(c) * pitch) / pitch
            let r = min(Int(Y / row), 5)
            let fy = Y - Float(r) * row
            let cap = x < 0.42
            let prof: Float = cap ? 0.62 + 0.38 * sin(.pi * x / 0.42) : 0.32 + 0.16 * (1 - sin(.pi * (x - 0.42) / 0.58))
            let lap = (1 - fy / row) * 0.22
            let edge = ss(0.36, 0.395, fy)
            let side = cap ? (1 - ss(0.0, 0.05, x)) + (1 - ss(0.0, 0.05, 0.42 - x)) : 0
            let lichen = ss(0.66, 0.78, fbm(u, v, 12, 3, 111)) * ss(0.35, 0.6, noise(u, v, 200, 200, 112))
            let id = hash(c, r, 113)
            let tone = (hash(c, r, 114) - 0.5) * 0.1 + (noise(u, v, 160, 160, 115) - 0.5) * 0.06
            return Texel(h: prof + lap, id: id, joint: max(edge, min(side, 1) * 0.6), accent: lichen, tone: tone)
        }
    }

    /// 10 · Slate, 1.6 m: riven slates 320 mm wide in rows 200 mm apart, broken joints, a dark line under each row.
    static func slate() -> (Float, Float) -> Texel {
        let s: Float = 1.6, row: Float = 0.2, w: Float = 0.32
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / row), 7)
            let fy = Y - Float(r) * row
            var xx = X + (r % 2 == 0 ? 0 : w / 2) + hash(r, 0, 121) * 0.03
            if xx >= s { xx -= s }
            let k = min(Int(xx / w), 4)
            let fx = xx - Float(k) * w
            let gap = 1 - ss(0.0025, 0.005, min(fx, w - fx))
            let under = ss(0.188, 0.198, fy)
            let tilt = (hash(k, r, 122) - 0.5) * 0.3 * (fx / w - 0.5)
            let riven = (noise(u, v, 30, 160, 123) - 0.5) * 0.08 + (noise(u, v, 200, 200, 124) - 0.5) * 0.04
            return Texel(h: 0.4 + 0.4 * (1 - fy / row) + tilt, id: hash(k, r, 125), joint: max(gap, under), accent: 0,
                         tone: (hash(k, r, 126) - 0.5) * 0.08 + riven)
        }
    }

    /// 11 · Wooden shingles, 1.2 m: split shingles of all widths in rows 120 mm apart, ragged at the butts, silvering.
    static func shingle() -> (Float, Float) -> Texel {
        let s: Float = 1.2, row: Float = 0.12
        let cuts = (0..<10).map { runs(s, 0.06, 0.16, seed: 130 + $0) }
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / row), 9)
            let b = piece(X, cuts[r])
            let drop = hash(b.k, r, 131) * 0.012
            let fy = Y - Float(r) * row - drop
            let gap = 1 - ss(0.0015, 0.0035, min(b.from, b.to))
            let under = fy < 0 ? 1 : ss(0.112, 0.12 - 0.0001, fy + drop)
            let grain = (noise(u, v, 200, 8, 132 + r) - 0.5) * 0.14
            return Texel(h: fy < 0 ? 0.3 : 0.3 + 0.6 * (1 - fy / row), id: hash(b.k, r, 133), joint: max(gap, under), accent: 0,
                         tone: (hash(b.k, r, 134) - 0.5) * 0.12 + grain)
        }
    }

    /// 12 · Stone slabs, 3 m: big split slabs in rows, ragged lower edges, thick, with lichen.
    static func stoneSlab() -> (Float, Float) -> Texel {
        let s: Float = 3.0, row: Float = 0.5
        let cuts = (0..<6).map { runs(s, 0.45, 1.0, seed: 140 + $0) }
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / row), 5)
            var xx = X + Float(r) * 0.31
            if xx >= s { xx -= s }
            let b = piece(xx, cuts[r])
            // A slab's lower edge is ragged: where it stops short, the row below shows, in its shadow.
            let raise = noise(u, 0.5, 40, 1, 141 + r) * 0.07
            let fy = Y - Float(r) * row - raise
            let gap = 1 - ss(0.008, 0.016, min(b.from, b.to) + (noise(u, v, 60, 60, 142) - 0.5) * 0.01)
            let under = fy < 0 ? 1 : ss(0.465, 0.495, fy + raise)
            let lichen = ss(0.62, 0.75, fbm(u, v, 10, 3, 143))
            let surf = (fbm(u, v, 20, 3, 144) - 0.5)
            return Texel(h: (fy < 0 ? 0.3 : 0.3 + 0.5 * (1 - fy / row)) + surf * 0.3, id: hash(b.k, r, 145), joint: max(gap, under), accent: lichen,
                         tone: (hash(b.k, r, 146) - 0.5) * 0.12 + surf * 0.12)
        }
    }

    /// 13 · Plain clay tiles, 1.2 m: small flat tiles 150 mm wide in rows 100 mm apart, cambered, every one its own
    /// shade, moss along some of the lower edges.
    static func plainTile() -> (Float, Float) -> Texel {
        let s: Float = 1.2, row: Float = 0.1, w: Float = 0.15
        return { u, v in
            let X = u * s, Y = v * s
            let r = min(Int(Y / row), 11)
            let fy = Y - Float(r) * row
            var xx = X + (r % 2 == 0 ? 0 : w / 2)
            if xx >= s { xx -= s }
            let k = min(Int(xx / w), 7)
            let fx = xx - Float(k) * w
            let gap = 1 - ss(0.0015, 0.0035, min(fx, w - fx))
            let under = ss(0.091, 0.099, fy)
            let camber = sin(.pi * fx / w) * 0.15
            let moss = ss(0.68, 0.8, fbm(u, v, 10, 3, 151)) * (1 - ss(0.02, 0.05, fy))
            return Texel(h: 0.4 + camber + 0.3 * (1 - fy / row), id: hash(k, r, 152), joint: max(gap, under), accent: moss,
                         tone: (hash(k, r, 153) - 0.5) * 0.1 + (noise(u, v, 200, 200, 154) - 0.5) * 0.05)
        }
    }

    /// 14 · Screed, 4 m: a flat roof's lime or mud screed, smooth, with hairline cracks and stains.
    static func screed() -> (Float, Float) -> Texel {
        return { u, v in
            let c = voronoi(u, v, nx: 5, ny: 5, w: 4, h: 4, jitter: 0.9, seed: 161)
            let crack = (1 - ss(0.002, 0.005, c.edge + (noise(u, v, 80, 80, 162) - 0.5) * 0.004)) * ss(0.45, 0.55, fbm(u, v, 6, 2, 163))
            let stain = ss(0.62, 0.72, fbm(u, v, 5, 4, 164))
            return Texel(h: 1 + (noise(u, v, 100, 100, 165) - 0.5) * 0.08, id: 0.5, joint: crack, accent: stain,
                         tone: (fbm(u, v, 4, 4, 166) - 0.5) * 0.1 + (noise(u, v, 200, 200, 167) - 0.5) * 0.03)
        }
    }
}
