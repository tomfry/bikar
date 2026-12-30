import CoreGraphics
import Foundation
import ImageIO
import simd
import BikarCore
import BikarModelKit

/// A map with a road network drawn as a chart, in Bikar's chart style, for a map whose chart.json asks for it
/// (`"painted": true`, AGENTS.md "chart.json: the drawn map"): the sea in bands of depth with a line of surf, the land
/// tinted by its country (a patchwork of farms, woods drawn crown by crown, alpine meadow, rock and snow, desert strata,
/// rust on Mars, a grid country's glowing grid), shaded from the north-west with contours every 20 m, the lakes, the
/// roads cased in ink (by their surface: back roads paler, bridges on their piers, tunnels dashed in neon), the
/// villages' houses along their streets and their squares, a quay town's blocks, and each landmark drawn small where it
/// stands, as the map's chart.json marks it (`ChartBook.marks`).
///
/// One painter draws both the whole-map image the setup map's table carries (`farImage`, drawn for the world's route
/// and seed; the map's own picture, `chart.png`, is only a fallback) and every close-up patch of it at runtime
/// (`MapDetail`). What it draws is a function of the world's ground and the map's design, worked out in the map's own
/// metres with fixed seeds, never of how a picture happens to be framed or sampled: so a place is the same colour in
/// the far image and in any close-up, at any zoom, and nothing changes under you as the map moves; only the sharpness
/// does. Edges are antialiased by their coverage of each texel (the coast, contours, snow line, field boundaries) and
/// the vector layers by Core Graphics, so nothing is jagged at any scale.
struct MapChart: Sendable {
    let world: WorldModel
    let land: TerrainWorld
    let book: ChartBook

    /// A house (or a block in the town) seen from above: its middle, half its frontage and depth, the way its street
    /// runs, and its roof's colour (sRGB, 0…1).
    struct House: Sendable {
        var c: SIMD2<Float>
        var half: SIMD2<Float>
        var dir: SIMD2<Float>
        var roof: SIMD3<Float>
        var neon = false
    }
    /// A run of one road with one surface, world x/z.
    struct Run: Sendable {
        var pts: [SIMD2<Float>]
        var kind: Kind
    }
    enum Kind: Sendable { case tarmac, gravel, cobbles, timber, concrete, tunnel }
    /// A landmark as the map draws it: which mark (`ChartBook.marks`), where, and which way it faces.
    struct Mark: Sendable {
        var name: String
        var p: SIMD2<Float>
        var yaw: Float
    }

    let houses: [House]
    let squares: [(c: SIMD2<Float>, r: Float)]
    let runs: [Run]
    let piers: [SIMD2<Float>]
    let marks: [Mark]
    /// The ropes (a cable car's), each from its first point to its last.
    let ropes: [[SIMD2<Float>]]
    private let centre: SIMD2<Float>
    private let k: Float
    private let dataLo: SIMD2<Float>
    private let sea: Float
    private let lakeLevel: Float
    private let snowline: Float
    /// How many times taller than true the world's heights are drawn (`RouteMap.relief`): the chart reads true heights,
    /// so its contours, hill shading, snow line and beaches are the same at any relief.
    private let relief: Float

    static let seed: UInt32 = 0x0C4A_27E5

    /// The painter for a world whose chart is painted (`book.painted`), with the landmarks' set pieces to mark; nil for a
    /// world with no road network to paint.
    init?(_ w: WorldModel, book: ChartBook, landmarks: SetPieces.Plan? = nil) {
        guard book.painted, w.hasNetwork, let v = w.land else { return nil }
        world = w
        land = v
        self.book = book
        let design = w.design
        let cen = SIMD2(Float(w.route.centre.x), Float(w.route.centre.y))
        let kk = Float(w.route.scale / design.dataSize)
        let lo0 = SIMD2(Float(design.dataLo.x), Float(design.dataLo.y))
        centre = cen
        k = kk
        dataLo = lo0
        // The sea, the lake and the snow line in true metres, as the heights are read.
        let up = Float(max(w.route.relief, 1e-3))
        relief = up
        sea = (w.waterLevel ?? 0) / up
        lakeLevel = (v.lakeInfo.first?.level ?? 0) / up
        snowline = w.snowline / up
        runs = Self.roadRuns(w, v)
        let (h, sq) = Self.buildHouses(w, v, book: book)
        houses = h
        squares = sq
        piers = Self.bridgePiers(v)
        // Each set piece as its kind's mark (a plain dot for a kind the chart doesn't name), then the turning parts the
        // chart marks at their hubs (a wind farm's rotors), each turning part named `<kind>-<part>-<n>`.
        var marks: [Mark] = []
        for p in landmarks?.pieces ?? [] {
            let mark = book.landmarks[p.name]?.mark ?? "dot"
            if mark != "none" { marks.append(Mark(name: mark, p: SIMD2(p.origin.x, p.origin.z), yaw: p.yaw)) }
        }
        let turning = book.landmarks.flatMap { kind, lm in lm.turning.map { ("\(kind)-\($0.key)-", $0.value) } }
        for s in landmarks?.spinners ?? [] {
            guard let hit = turning.first(where: { s.name.hasPrefix($0.0) }), hit.1 != "none" else { continue }
            marks.append(Mark(name: hit.1, p: SIMD2(s.hub.x, s.hub.z), yaw: s.yaw))
        }
        self.marks = marks
        let ropeNames = Set(book.landmarks.values.compactMap(\.rope))
        ropes = ropeNames.sorted().compactMap { name in
            let line = landmarks?.path(name) ?? []
            return line.count >= 2 ? line.map { SIMD2($0.x, $0.z) } : nil
        }
    }

    /// The same place in the map's own metres, whichever route laid the map into this world.
    @inline(__always) func local(_ p: SIMD2<Float>) -> SIMD2<Float> { (p + centre) / k + dataLo }

    // MARK: Painting

    /// Paints a box of the world (`lo`, `size` in world metres) into a `width` × `height` RGBA image (row 0 at `lo.y`,
    /// the north). `grid`: texels between ground samples (the heights between are read bilinearly); `ss`: samples a
    /// texel a side, for the finest antialiasing (the far image); `houses`: how strongly the houses are drawn (they
    /// fade as the map comes right in, where the ride's own houses stand on it).
    func paint(lo: SIMD2<Float>, size: SIMD2<Float>, width: Int, height: Int, grid: Int = 4, ss: Int = 1, houses: Float = 1) -> CGContext? {
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        let bytesPerRow = ctx.bytesPerRow
        let texel = SIMD2(size.x / Float(width), size.y / Float(height))
        let e = max(texel.x, texel.y)
        // The ground's true heights on a grid of samples (the sea bed's too: the sea is coloured by its depth).
        let g = max(grid, 1)
        let gw = (width + g - 1) / g + 2, gh = (height + g - 1) / g + 2
        let step = texel * Float(g)
        let origin = lo - step   // one sample beyond each edge, for the normals there
        var heights = [Float](repeating: 0, count: gw * gh)
        let w = world, up = relief
        heights.withUnsafeMutableBufferPointer { hb in
            // Each row is written by one thread only.
            let base = Shared(hb.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: gh) { j in
                for i in 0..<gw {
                    let p = origin + SIMD2(Float(i), Float(j)) * step
                    base.p[j * gw + i] = w.ground(p.x, p.y).h / up
                }
            }
        }
        // The slope at each sample by central differences, read between them bilinearly too: the slope of the
        // bilinear surface itself jumps at every cell's edge, and rock and snow (drawn by slope) would come out in
        // blocks.
        var slopes = [SIMD2<Float>](repeating: .zero, count: gw * gh)
        for j in 0..<gh {
            for i in 0..<gw {
                let l = heights[j * gw + max(i - 1, 0)], r = heights[j * gw + min(i + 1, gw - 1)]
                let u = heights[max(j - 1, 0) * gw + i], d = heights[min(j + 1, gh - 1) * gw + i]
                let sx = Float(min(i + 1, gw - 1) - max(i - 1, 0)) * step.x, sz = Float(min(j + 1, gh - 1) - max(j - 1, 0)) * step.y
                slopes[j * gw + i] = SIMD2((r - l) / sx, (d - u) / sz)
            }
        }
        let rows = 16
        let px = Shared(data.bindMemory(to: UInt8.self, capacity: bytesPerRow * height))
        let hs = heights, gs = slopes
        DispatchQueue.concurrentPerform(iterations: (height + rows - 1) / rows) { block in
            for py in (block * rows)..<min((block + 1) * rows, height) {
                for pxi in 0..<width {
                    var acc = SIMD3<Float>(repeating: 0)
                    for sy in 0..<ss {
                        for sx in 0..<ss {
                            let fx = (Float(pxi) + (Float(sx) + 0.5) / Float(ss)) * texel.x
                            let fy = (Float(py) + (Float(sy) + 0.5) / Float(ss)) * texel.y
                            let p = lo + SIMD2(fx, fy)
                            // The height and its slope from the grid (bilinear).
                            let gx = (p.x - origin.x) / step.x, gz = (p.y - origin.y) / step.y
                            let i = min(max(Int(gx), 0), gw - 2), j = min(max(Int(gz), 0), gh - 2)
                            let tx = gx - Float(i), tz = gz - Float(j)
                            let h00 = hs[j * gw + i], h10 = hs[j * gw + i + 1], h01 = hs[(j + 1) * gw + i], h11 = hs[(j + 1) * gw + i + 1]
                            let h = (h00 * (1 - tx) + h10 * tx) * (1 - tz) + (h01 * (1 - tx) + h11 * tx) * tz
                            let g0 = gs[j * gw + i] * (1 - tx) + gs[j * gw + i + 1] * tx
                            let g1 = gs[(j + 1) * gw + i] * (1 - tx) + gs[(j + 1) * gw + i + 1] * tx
                            acc += colour(p, h: h, slope: g0 * (1 - tz) + g1 * tz, e: e / Float(ss))
                        }
                    }
                    let c = acc / Float(ss * ss)
                    let o = py * bytesPerRow + pxi * 4
                    px.p[o] = Self.encode(c.x)
                    px.p[o + 1] = Self.encode(c.y)
                    px.p[o + 2] = Self.encode(c.z)
                    px.p[o + 3] = 255
                }
            }
        }
        drawVectors(ctx, lo: lo, size: size, width: width, height: height, houses: houses)
        return ctx
    }

    // MARK: The whole map

    /// Bumped whenever the painter's look changes, so an image drawn by an older one isn't reused. (7: true heights at
    /// any relief.)
    static let version = 7
    private static let far = LockedBox<(key: String, image: CGImage)?>(nil)

    /// The whole map as this world has it, drawn by this painter: the image the setup map's table carries, its far
    /// view. The map's hills away from the roads are shaped by the course's own seed, so it's drawn for the route and
    /// seed (a few seconds, off the main thread) and kept in the app's caches, the last few of them: the far view then
    /// always matches the 3D table under it and every close-up of it.
    /// `lo`, `size`: the box it covers (world metres), the whole table.
    static func farImage(_ chart: MapChart, lo: SIMD2<Float>, size: Float) -> CGImage? {
        let w = chart.world
        let key = "\(w.design.id)-\(w.course.request.seed)"
        return far.withLock { cached in
            if let cached, cached.key == key { return cached.image }
            let side = MapMemory.tight ? 2048 : 3072
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
            let fm = FileManager.default
            let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("MapChart", isDirectory: true)
            let file = dir?.appendingPathComponent("far-v\(version)-\(build)-\(side)-\(key).png")
            if let file, let src = CGImageSourceCreateWithURL(file as CFURL, nil),
               let image = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) {
                cached = keep(key, image)
                return image
            }
            let t0 = Date()
            guard let image = chart.paint(lo: lo, size: SIMD2(repeating: size), width: side, height: side, grid: 2, ss: 1)?.makeImage() else { return nil }
            cached = keep(key, image)
            if let dir, let file {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                if let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, image, nil)
                    CGImageDestinationFinalize(dest)
                }
                // Keep the newest few drawings (another painter's, another build's, go first).
                let keys: Set<URLResourceKey> = [.contentModificationDateKey]
                let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))) ?? []
                let dated = files.map { ($0, (try? $0.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast) }
                for (old, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(4) { try? fm.removeItem(at: old) }
                for f in files where !f.lastPathComponent.hasPrefix("far-v\(version)-\(build)-") { try? fm.removeItem(at: f) }
            }
            if LaunchFlags.perf { print(String(format: "[chart] whole map, %d px, in %.1f s", side, Date().timeIntervalSince(t0))) }
            return image
        }
    }

    /// What's kept of the last far image in memory: the image, or on a 4 GB iPad nothing (the map holds it on the GPU, and
    /// the drawing in the caches folder is read back in a moment if it's wanted again).
    private static func keep(_ key: String, _ image: CGImage) -> (key: String, image: CGImage)? {
        MapMemory.tight ? nil : (key, image)
    }

    /// A buffer that several threads write, each to its own rows.
    private struct Shared<T>: @unchecked Sendable {
        let p: UnsafeMutablePointer<T>
        init(_ p: UnsafeMutablePointer<T>) { self.p = p }
    }

    @inline(__always) private static func encode(_ v: Float) -> UInt8 {
        UInt8(min(max(pow(min(max(v, 0), 1), 1 / 2.2) * 255 + 0.5, 0), 255))
    }

    // MARK: The colour of a point

    private static func c(_ hex: UInt32) -> SIMD3<Float> { Atmosphere.lin(hex) }
    private static let sun = simd_normalize(SIMD3<Float>(-0.55, 0.75, -0.4))
    private static let strata: [SIMD3<Float>] = [0xF0C987, 0xE6A466, 0xD07A4A, 0xC0654A, 0xEDBB86, 0xDA8A58].map(c)
    /// Depths (m) the sea's faint contour lines are drawn at, and how strongly.
    private static let soundings: [(Float, Float)] = [(2, 0.10), (5, 0.10), (10, 0.12), (20, 0.14)]

    /// How much of a footprint `f` wide, at `d` from a line, a band of half width `hw` along the line covers.
    @inline(__always) private static func band(_ d: Float, _ hw: Float, _ f: Float) -> Float {
        let w = max(f, 0.05)
        return max(0, min(hw, d + w / 2) - max(-hw, d - w / 2)) / w
    }

    @inline(__always) private static func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }

    /// The map's colour (linear) at a world point: `h` the ground's true height there, `slope` its true gradient (rise
    /// per metre in x and z), `e` the size of the footprint (metres) the colour stands for.
    func colour(_ p: SIMD2<Float>, h: Float, slope: SIMD2<Float>, e: Float) -> SIMD3<Float> {
        let q = local(p)
        let f = world.fields.sample(p)
        let grad = simd_length(slope)
        let n = simd_normalize(SIMD3(-slope.x * 1.4, 1, -slope.y * 1.4))
        let steep = 1 - 1 / sqrt(grad * grad + 1)   // 0 flat … 1 cliff, as the world's `slope`
        let above = h - sea
        // How much of the texel is land: the coast antialiased by its own slope.
        let rise = max(grad * e, 0.04)
        let land = Self.clamp01(0.5 + above / rise)
        var seaCol = SIMD3<Float>(repeating: 0)
        if land < 1 {
            let depth = max(-above, 0)
            let reef = depth < 12 ? self.land.reef(p, offshore: -f.shore) : 0
            seaCol = WorldModel.seaColor(depth: depth, reef: reef)
            // Faint lines at 2, 5, 10 and 20 m, as a chart's soundings.
            // Only where the bed slopes: over the flat open sea a line would smear into a band.
            let slopes = sstep(0.004, 0.015, grad)
            if slopes > 0 {
                for (z, a) in Self.soundings {
                    let d = abs(depth - z) / grad
                    seaCol = mix3(seaCol, seaCol * 1.35 + 0.02, Self.band(d, max(e * 0.45, 1.2), e) * a * slopes)
                }
            }
            // Surf on the beach's edge.
            let foam = Self.c(0xD8ECEE)
            seaCol = mix3(seaCol, foam, 0.75 * (1 - sstep(0, 1.1, depth)))
        }
        if land <= 0 { return seaCol }
        var col = landColour(p, q, f, h: h, above: above, n: n, steep: steep, grad: grad, e: e)
        // The lake, flat at its level, with a dark line round its shore.
        if world.lakes.signedDistance(p, band: 60) < 40 {
            let depth = lakeLevel - h
            let water = Self.clamp01(0.5 + depth / rise)
            if water > 0 {
                let lakeCol = mix3(Self.c(0x6DB4D8), Self.c(0x2E73AE), sstep(0.5, 6, depth))
                col = mix3(col, lakeCol, water)
                col = mix3(col, Self.c(0x2B5A7A), Self.band(abs(depth) / max(grad, 0.01), max(e * 0.5, 0.8), e) * 0.6)
            }
        }
        // The coast's ink line, where land meets water.
        col = mix3(col, Self.c(0x2D6A78), Self.band(abs(above) / max(grad, 0.01), max(e * 0.45, 0.7), e) * 0.55)
        return land >= 1 ? col : mix3(seaCol, col, land)
    }

    /// The land at a point, before the water.
    private func landColour(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ f: FieldGrid.Value, h: Float, above: Float, n: SIMD3<Float>,
                            steep: Float, grad: Float, e: Float) -> SIMD3<Float> {
        let s = Self.seed
        let wts = f.weights
        let noise = Noise.gradient(q.x / 41, q.y / 41, s &+ 1) * 0.5 + 0.5
        var col = SIMD3<Float>(repeating: 0)
        var total: Float = 0
        for b in 0..<Biome.count where wts[b] > 0.015 {
            col += wts[b] * biome(Biome(rawValue: b)!, p, q, h: h, steep: steep, grad: grad, n: noise, e: e)
            total += wts[b]
        }
        if total > 0 { col /= total }
        // Islets: rock round their foot, scrub or wood on top.
        if f.sea > 0.8 {
            let wooded = self.land.islet(at: p)?.wooded ?? false
            let top = wooded ? mix3(Self.c(0x4E8A3E), Self.c(0x6E9E4A), noise) : mix3(Self.c(0xA3A867), Self.c(0xBDB07E), noise)
            col = mix3(top, Self.c(0x8D8474), max(sstep(0.3, 0.5, steep), 1 - sstep(1, 2.5, above)))
        } else if steep < 0.45 {
            // A beach wherever the land comes down to the sea gently: wet sand, then dry.
            let wild = wts[Biome.mars.rawValue] + wts[Biome.grid.rawValue]
            let top = 2.6 + noise * 1.2
            if above < top + 1, wild < 0.5 {
                let sand = mix3(Self.c(0xD9C08E), Self.c(0xF2E3BA), sstep(0.2, 0.9, above))
                col = mix3(sand, col, max(sstep(top - 0.9, top, above), wild * 2))
            }
        }
        // A touch richer than the plain tints: the table's camera (HDR, bloom) lifts them.
        let lum = simd_dot(col, SIMD3(0.2126, 0.7152, 0.0722))
        col = simd_max(SIMD3(repeating: lum) + (col - lum) * 1.18, .zero)
        // Hillshade, from the north-west as maps are lit.
        let lit = 0.66 + 0.46 * max(simd_dot(n, Self.sun), 0)
        col *= lit
        // Contours every 20 m, every 100 m darker; left out where they'd crowd into a smudge.
        if grad > 0.004 {
            let spacing = 20 / grad
            let fade = sstep(e * 2.5, e * 6, spacing) * sstep(0.004, 0.012, grad)
            if fade > 0 {
                let t = h / 20
                let d = abs(t - t.rounded()) * 20 / grad
                let index = Int((t.rounded() / 5).rounded()) * 5 == Int(t.rounded())
                let a = Self.band(d, max(e * (index ? 0.55 : 0.4), index ? 1.4 : 0.9), e) * fade * (index ? 0.42 : 0.24)
                col = mix3(col, col * 0.55, a)
            }
        }
        return col
    }

    /// A country's own colour at a point.
    private func biome(_ b: Biome, _ p: SIMD2<Float>, _ q: SIMD2<Float>, h: Float, steep: Float, grad: Float, n: Float, e: Float) -> SIMD3<Float> {
        let c = Self.c
        let s = Self.seed
        switch b {
        case .coast:
            if steep > 0.45 { return mix3(c(0xB8A07E), c(0x968066), n) }
            return mix3(c(0x95C468), c(0xB4CA74), n)
        case .village:
            if steep > 0.55 { return c(0x9A9484) }
            return farm(p, q, n: n, e: e)
        case .forest:
            if steep > 0.55 { return c(0x7A7464) }
            return woods(q, n: n, e: e)
        case .desert:
            let flat = mix3(c(0xEBBE78), c(0xDFA866), n)
            // Banded rock where the mesas break away.
            let bands = h / 9 + n * 0.6
            let t = bands - bands.rounded(.down)
            let k = Int(bands.rounded(.down)) & 0x7FFF
            let stripe = mix3(Self.strata[k % Self.strata.count], Self.strata[(k + 1) % Self.strata.count],
                              sstep(0.85, 1, t + min(grad * e / 9, 0.5) * 0.5))
            return mix3(flat, stripe, sstep(0.26, 0.38, steep))
        case .alpine:
            let meadow = mix3(c(0x84B85A), c(0xA2C466), n)
            let rock = mix3(c(0x8F8A84), c(0x726D6A), n)
            var col = mix3(meadow, rock, sstep(0.44, 0.56, steep))
            // The snow, its edge drawn by how much of the texel lies above the line.
            let line = snowline + (Noise.gradient(q.x / 210, q.y / 210, s &+ 3)) * 45
            let snow = Self.clamp01(0.5 + (h - line) / max(grad * e + 2, 2)) * (1 - sstep(0.58, 0.66, steep))
            col = mix3(col, mix3(c(0xF4F7FA), c(0xE2EAF2), n), snow)
            return col
        case .snow:
            return mix3(mix3(c(0xF2F6FA), c(0xDCE6F1), n), mix3(c(0x6E707A), c(0x55575F), n), sstep(0.52, 0.62, steep))
        case .city:
            // Paved town (its blocks are drawn over it), with a green park here and there.
            let park = Noise.fbm(q.x / 260, q.y / 260, s &+ 5, octaves: 2)
            let green = sstep(0.32, 0.38, park)
            return mix3(mix3(c(0xD6CDBE), c(0xCCC2B2), n), mix3(c(0x86BC5C), c(0x98C468), n), green)
        case .grid:
            // A grid country's floor: night-violet, ruled in a glowing grid every 50 m.
            let g = q / 50
            let dx = abs(g.x - g.x.rounded()) * 50, dz = abs(g.y - g.y.rounded()) * 50
            let line = max(Self.band(dx, max(e * 0.5, 0.8), e), Self.band(dz, max(e * 0.5, 0.8), e))
            return mix3(c(0x22103E), c(0x6A3CC8), line * 0.8)
        case .mars:
            if steep > 0.4 { return mix3(c(0x6E3E2C), c(0x8A5038), n) }
            let dust = Noise.fbm(q.x / 90, q.y / 90, s &+ 7, octaves: 2) * 0.5 + 0.5
            return mix3(mix3(c(0xA8532E), c(0xBE6A40), n), mix3(c(0xD8925E), c(0xCC8250), n), dust * 0.75)
        }
    }

    /// The countryside: the map's own farms (`WorldModel.fieldPlot`, fixed to the map), each field its crop's tint,
    /// with hedgerows and tracks along the boundaries.
    private func farm(_ p: SIMD2<Float>, _ q: SIMD2<Float>, n: Float, e: Float) -> SIMD3<Float> {
        let c = Self.c
        let plot = world.fieldPlot(p.x, p.y)
        let shade = 0.94 + 0.12 * Float(plot.id >> 24) / 255
        let across = SIMD2(-plot.rows.y, plot.rows.x)
        let u = simd_dot(q, across)
        func rows(_ period: Float, _ width: Float) -> Float {
            let t = u / period
            let d = abs(t - t.rounded()) * period
            return mix(Self.band(d, width / 2, e), width / period, sstep(period * 0.4, period, e))
        }
        var col: SIMD3<Float>
        switch plot.crop {
        case .pasture: col = mix3(c(0x8CC060), c(0x9ACA68), n)
        case .hay: col = mix3(c(0xBCCF78), c(0xC6D584), n) * (1 - 0.08 * rows(9, 4.5))
        case .wheat: col = mix3(c(0xE6CC78), c(0xEDD48A), n)
        case .barley: col = mix3(c(0xDCCF98), c(0xE4D7A6), n)
        case .ploughed: col = mix3(c(0xAE8E6C), c(0xBA9A78), n) * (1 - 0.1 * rows(2.2, 1))
        case .greenCrop: col = mix3(c(0x82B656), c(0x90C060), n) * (1 - 0.08 * rows(1.6, 0.8))
        case .rapeseed: col = mix3(c(0xEBDA5E), c(0xF0E070), n)
        case .sunflowers: col = mix3(c(0xE8C04E), c(0xEFCB5E), n)
        case .lavender: col = mix3(c(0xA693C8), c(0x8E78BC), rows(2, 1))
        case .vineyard: col = mix3(c(0xC2A97E), c(0x749A4A), rows(2.6, 1.1))
        case .olives:
            col = mix3(c(0xC4C08E), c(0xCCC79A), n)
            // Olive trees in their rows, as dots.
            let g = q / 8
            let cell = SIMD2(g.x.rounded(), g.y.rounded())
            let d = simd_length(g - cell) * 8
            col = mix3(col, c(0x7E8A4E), mix(Self.band(d, 1.8, e) * 0.8, 0.18, sstep(2, 5, e)))
        case .wood: return woods(q, n: n, e: e)
        }
        col *= shade
        // Hedgerows (dark, ragged), farm tracks (pale) or a grass margin along the boundary.
        if plot.track {
            col = mix3(col, c(0xD6C29A), Self.band(plot.edge, 1.6, e))
        } else if plot.hedge {
            col = mix3(col, c(0x4C7C3A), Self.band(plot.edge, 1.6, e) * 0.85)
        } else {
            col = mix3(col, c(0xA6C77A), Self.band(plot.edge, 0.7, e) * 0.7)
        }
        return col
    }

    /// A wood seen from above: a canopy of crowns, each lit on its north-west side, the shade between them darker;
    /// one flat green where a crown is smaller than the footprint.
    private func woods(_ q: SIMD2<Float>, n: Float, e: Float) -> SIMD3<Float> {
        let c = Self.c
        let flat = mix3(c(0x3F7A3C), c(0x4E8A44), n)
        let detail = 1 - sstep(2.5, 6, e)
        guard detail > 0 else { return flat }
        let size: Float = 9
        let g = q / size
        let ci = g.x.rounded(.down), cj = g.y.rounded(.down)
        var best: Float = 9, bestOff = SIMD2<Float>.zero, bestR: Float = 1
        for dj in -1...1 {
            for di in -1...1 {
                let i = Int32(ci) + Int32(di), j = Int32(cj) + Int32(dj)
                let hsh = Noise.hash(i, j, Self.seed &+ 11)
                let cc = SIMD2(Float(i) + 0.2 + 0.6 * Float(hsh & 0xFF) / 255, Float(j) + 0.2 + 0.6 * Float((hsh >> 8) & 0xFF) / 255)
                let r = 0.42 + 0.22 * Float((hsh >> 16) & 0xFF) / 255
                let off = g - cc
                let d = simd_length(off) / r
                if d < best { best = d; bestOff = off; bestR = r }
            }
        }
        // Inside a crown: lit towards the north-west, darker to the south-east.
        let rim = Self.clamp01((1 - best) * bestR * size / max(e, 0.3) + 0.5)
        let light = simd_dot(simd_normalize(bestOff + SIMD2(1e-4, 0)), simd_normalize(SIMD2<Float>(-0.6, -0.8))) * (best < 1 ? best : 0)
        let crown = mix3(c(0x4A8C44), c(0x6AA654), Self.clamp01(0.45 + light * 0.55))
        let gap = c(0x2C5A30)
        return mix3(flat, mix3(gap, crown, rim), detail)
    }

    // MARK: The drawn layers

    private static func cg(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }

    /// Roads, bridges and tunnels, the squares, the houses, the ropes and the landmarks, in world metres.
    private func drawVectors(_ ctx: CGContext, lo: SIMD2<Float>, size: SIMD2<Float>, width: Int, height: Int, houses: Float) {
        let sx = CGFloat(Float(width) / size.x), sy = CGFloat(Float(height) / size.y)
        let ppm = min(sx, sy)   // texels a metre
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        func pt(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(p.x - lo.x) * sx, y: CGFloat(p.y - lo.y) * sy) }
        let margin = 60 / Float(ppm) + 40
        let boxLo = lo - SIMD2(repeating: margin), boxHi = lo + size + SIMD2(repeating: margin)
        func inside(_ p: SIMD2<Float>) -> Bool { p.x >= boxLo.x && p.x <= boxHi.x && p.y >= boxLo.y && p.y <= boxHi.y }
        /// A metre width in texels, never thinner than `minPx`.
        func px(_ m: CGFloat, _ minPx: CGFloat) -> CGFloat { max(m * ppm, minPx) }

        // The squares, paved.
        for s in squares where inside(s.c) {
            let r = CGFloat(s.r) * ppm
            guard r > 0.6 else { continue }
            let c = pt(s.c)
            ctx.setFillColor(Self.cg(0xE9DCC4))
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.setStrokeColor(Self.cg(0x8A7A62, 0.6))
            ctx.setLineWidth(px(0.8, 0.5))
            ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            let f = max(r * 0.16, 0.8)
            ctx.setFillColor(Self.cg(0x6FB6D8))
            ctx.fillEllipse(in: CGRect(x: c.x - f, y: c.y - f, width: 2 * f, height: 2 * f))
        }

        // The roads: every casing, then every fill, so junctions run together; bridges and tunnels over the top.
        func path(_ run: Run) -> CGPath? {
            guard run.pts.count >= 2, run.pts.contains(where: inside) else { return nil }
            let p = CGMutablePath()
            p.move(to: pt(run.pts[0]))
            for q in run.pts.dropFirst() { p.addLine(to: pt(q)) }
            return p
        }
        let paths = runs.map(path)
        let fillW = px(10, 1.5), caseW = fillW + px(3.2, 1.3)
        for (run, p) in zip(runs, paths) where run.kind != .concrete && run.kind != .timber && run.kind != .tunnel {
            guard let p else { continue }
            ctx.addPath(p)
            ctx.setStrokeColor(Self.cg(run.kind == .gravel ? 0x8C7452 : 0x4A3E36, run.kind == .gravel ? 0.75 : 0.9))
            ctx.setLineWidth(run.kind == .gravel ? caseW * 0.85 : caseW)
            ctx.strokePath()
        }
        for (run, p) in zip(runs, paths) where run.kind != .concrete && run.kind != .timber && run.kind != .tunnel {
            guard let p else { continue }
            ctx.addPath(p)
            let fill: UInt32 = switch run.kind {
            case .gravel: 0xEAD7AE
            case .cobbles: 0xF2E4C8
            default: 0xFFF6DC
            }
            ctx.setStrokeColor(Self.cg(fill))
            ctx.setLineWidth(run.kind == .gravel ? fillW * 0.75 : fillW)
            ctx.strokePath()
        }

        // Houses along the village streets, the town's blocks.
        if houses > 0.02 {
            ctx.saveGState()
            ctx.setAlpha(CGFloat(houses))
            // First each house's yard, run together along the street, so a village reads as a place from afar.
            for hs in self.houses where inside(hs.c) {
                let c = pt(hs.c)
                let hx = CGFloat(hs.half.x) * ppm + px(5, 1.2), hy = CGFloat(hs.half.y) * ppm + px(5, 1.2)
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                ctx.rotate(by: CGFloat(atan2(hs.dir.y, hs.dir.x)))
                ctx.setFillColor(hs.neon ? Self.cg(0x1A0C30, 0.8) : Self.cg(0xE6DCC6, 0.7))
                ctx.fill(CGRect(x: -hx, y: -hy, width: 2 * hx, height: 2 * hy))
                ctx.restoreGState()
            }
            let minSide: CGFloat = 2
            for hs in self.houses where inside(hs.c) {
                let c = pt(hs.c)
                let a = CGFloat(atan2(hs.dir.y, hs.dir.x))
                let hx = max(CGFloat(hs.half.x) * ppm, minSide / 2), hy = max(CGFloat(hs.half.y) * ppm, minSide / 2)
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                ctx.rotate(by: a)
                let rect = CGRect(x: -hx, y: -hy, width: 2 * hx, height: 2 * hy)
                // A soft shadow to the south-east, then the roof, then its ridge.
                if ppm > 0.5 {
                    ctx.setFillColor(Self.cg(0x000000, 0.18))
                    ctx.fill(rect.offsetBy(dx: px(1.2, 0.4), dy: px(1.2, 0.4)))
                }
                ctx.setFillColor(CGColor(srgbRed: CGFloat(hs.roof.x), green: CGFloat(hs.roof.y), blue: CGFloat(hs.roof.z), alpha: 1))
                ctx.fill(rect)
                if hs.neon {
                    ctx.setStrokeColor(Self.cg(0x3EE6FF, 0.9))
                    ctx.setLineWidth(px(1.2, 0.5))
                    ctx.stroke(rect)
                } else if ppm > 0.35 {
                    ctx.setStrokeColor(Self.cg(0x3A2A22, 0.45))
                    ctx.setLineWidth(px(0.5, 0.35))
                    ctx.stroke(rect)
                    ctx.setStrokeColor(Self.cg(0xFFFFFF, 0.28))
                    ctx.move(to: CGPoint(x: -hx, y: 0))
                    ctx.addLine(to: CGPoint(x: hx, y: 0))
                    ctx.strokePath()
                }
                ctx.restoreGState()
            }
            ctx.restoreGState()
        }

        // Bridges: the piers in the water, then the deck between its parapets.
        ctx.setFillColor(Self.cg(0x3C3A40, 0.85))
        for p in piers where inside(p) {
            let c = pt(p), r = px(3.5, 0.9)
            ctx.fill(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        for (run, p) in zip(runs, paths) where run.kind == .concrete || run.kind == .timber {
            guard let p else { continue }
            ctx.addPath(p)
            ctx.setStrokeColor(Self.cg(0x2E2C34, 0.95))
            ctx.setLineWidth(caseW + px(1, 0.4))
            ctx.setLineCap(.butt)
            ctx.strokePath()
            ctx.addPath(p)
            ctx.setStrokeColor(Self.cg(run.kind == .timber ? 0xC69A68 : 0xE8E6E0))
            ctx.setLineWidth(fillW)
            ctx.strokePath()
            ctx.setLineCap(.round)
        }
        // The tunnels: a dashed neon tube under the sea.
        for (run, p) in zip(runs, paths) where run.kind == .tunnel {
            guard let p else { continue }
            ctx.addPath(p)
            ctx.setStrokeColor(Self.cg(0x12082A, 0.85))
            ctx.setLineWidth(caseW + px(4, 1))
            ctx.strokePath()
            ctx.addPath(p)
            ctx.setStrokeColor(Self.cg(0xC04BFF))
            ctx.setLineWidth(max(fillW * 0.5, 1))
            let dash = max(px(30, 4), 4)
            ctx.setLineDash(phase: 0, lengths: [dash, dash * 0.6])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }
        // The ropes: each dashed, with a pylon at each end.
        for cable in ropes where cable.count >= 2 && cable.contains(where: inside) {
            let p = CGMutablePath()
            p.move(to: pt(cable[0]))
            for q in cable.dropFirst() { p.addLine(to: pt(q)) }
            ctx.addPath(p)
            ctx.setStrokeColor(Self.cg(0x26222E, 0.9))
            ctx.setLineWidth(px(1.6, 0.7))
            ctx.setLineDash(phase: 0, lengths: [max(px(6, 2), 2), max(px(4, 1.5), 1.5)])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            for q in [cable[0], cable[cable.count - 1]] {
                let c = pt(q), r = px(5, 1.4)
                ctx.setFillColor(Self.cg(0xC0392B))
                ctx.fill(CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
        }
        for m in marks where inside(m.p) { drawMark(ctx, m, at: pt(m.p), ppm: ppm) }
    }

    /// A landmark's mark (`ChartBook.marks`), seen from above, at its true size (or a few texels, whichever is more).
    private func drawMark(_ ctx: CGContext, _ m: Mark, at c: CGPoint, ppm: CGFloat) {
        func r(_ metres: CGFloat, _ minPx: CGFloat) -> CGFloat { max(metres * ppm, minPx) }
        func disc(_ x: CGFloat, _ y: CGFloat, _ rad: CGFloat, _ fill: UInt32, stroke: UInt32? = nil, _ lw: CGFloat = 1) {
            let rect = CGRect(x: c.x + x - rad, y: c.y + y - rad, width: 2 * rad, height: 2 * rad)
            ctx.setFillColor(Self.cg(fill))
            ctx.fillEllipse(in: rect)
            if let stroke {
                ctx.setStrokeColor(Self.cg(stroke))
                ctx.setLineWidth(lw)
                ctx.strokeEllipse(in: rect)
            }
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let lw = r(1.2, 0.6)
        switch m.name {
        case "lighthouse":
            disc(0, 0, r(9, 2.2), 0xFFFFFF, stroke: 0xC0392B, r(3, 0.9))
        case "castle":
            // A ring of curtain wall with towers at its corners, the keep in the middle.
            let rad = r(22, 3)
            ctx.setStrokeColor(Self.cg(0x6E6458))
            ctx.setLineWidth(r(4, 1))
            ctx.strokeEllipse(in: CGRect(x: c.x - rad, y: c.y - rad, width: 2 * rad, height: 2 * rad))
            for k in 0..<5 {
                let a = CGFloat(k) / 5 * 2 * .pi
                disc(cos(a) * rad, sin(a) * rad, r(4, 1), 0x8C8070)
            }
            ctx.setFillColor(Self.cg(0x9A8E7C))
            let kr = r(7, 1.4)
            ctx.fill(CGRect(x: c.x - kr, y: c.y - kr, width: 2 * kr, height: 2 * kr))
        case "chapel":
            disc(0, 0, r(7, 1.6), 0xF6F4EE, stroke: 0x2C6AB0, lw)
            disc(0, 0, r(3, 0.8), 0x2C6AB0)
        case "windmill":
            disc(0, 0, r(5, 1.4), 0xEDE6D8, stroke: 0x6A5A48, lw)
            ctx.setStrokeColor(Self.cg(0x5A4A3A))
            ctx.setLineWidth(r(1.5, 0.6))
            let arm = r(14, 3)
            let a = CGFloat(m.yaw) + .pi / 4
            for k in 0..<2 {
                let b = a + CGFloat(k) * .pi / 2
                ctx.move(to: CGPoint(x: c.x - cos(b) * arm, y: c.y - sin(b) * arm))
                ctx.addLine(to: CGPoint(x: c.x + cos(b) * arm, y: c.y + sin(b) * arm))
            }
            ctx.strokePath()
        case "observatory":
            disc(-r(6, 1.4), 0, r(6, 1.4), 0xF4F6F8, stroke: 0x5A6070, lw)
            disc(r(7, 1.6), r(2, 0.5), r(4, 1.1), 0xF4F6F8, stroke: 0x5A6070, lw)
        case "waterfall":
            // The falls: a streak of white water down the crag, pooling at its foot.
            let a = CGFloat(m.yaw)
            let d = CGPoint(x: -sin(a), y: -cos(a))
            ctx.setStrokeColor(Self.cg(0xEAF6FF))
            ctx.setLineWidth(r(4, 1.2))
            ctx.move(to: CGPoint(x: c.x - d.x * r(20, 3), y: c.y - d.y * r(20, 3)))
            ctx.addLine(to: CGPoint(x: c.x + d.x * r(10, 1.5), y: c.y + d.y * r(10, 1.5)))
            ctx.strokePath()
            disc(d.x * r(14, 2), d.y * r(14, 2), r(7, 1.5), 0x6DB4D8)
        case "quay":
            // A container mole: a long quay in the sea, stacks of boxes along it.
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: CGFloat(m.yaw))
            let l = r(150, 8), wq = r(36, 2.5)
            ctx.setFillColor(Self.cg(0xB8B4AA))
            ctx.fill(CGRect(x: -wq / 2, y: -l / 2, width: wq, height: l))
            let colours: [UInt32] = [0xC0392B, 0x2C6AB0, 0xE0A030, 0x3A8A4A]
            let rows = max(Int(l / max(r(14, 2.5), 2.5)), 2)
            for k in 0..<rows {
                ctx.setFillColor(Self.cg(colours[k % colours.count]))
                let y = -l / 2 + (CGFloat(k) + 0.2) * l / CGFloat(rows)
                ctx.fill(CGRect(x: -wq * 0.35, y: y, width: wq * 0.3, height: l / CGFloat(rows) * 0.6))
            }
        case "dishes":
            // A radio telescope's array: the big dish and two small ones.
            disc(0, 0, r(24, 3), 0xF2F2F0, stroke: 0x707480, r(2, 0.7))
            disc(0, 0, r(4, 0.8), 0x707480)
            disc(r(46, 4), r(10, 1), r(6, 1.2), 0xF2F2F0, stroke: 0x707480, lw)
            disc(-r(40, 4), r(18, 1.5), r(6, 1.2), 0xF2F2F0, stroke: 0x707480, lw)
        case "arch":
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: CGFloat(m.yaw))
            ctx.setStrokeColor(Self.cg(0xA8482A))
            ctx.setLineWidth(r(6, 1.4))
            ctx.addArc(center: .zero, radius: r(14, 2.4), startAngle: .pi * 1.1, endAngle: .pi * 1.9, clockwise: false)
            ctx.strokePath()
        case "tower":
            // A tower seen from above: dark, in a neon ring.
            disc(0, 0, r(26, 3.2), 0x1A0A30, stroke: 0x3EE6FF, r(3, 0.9))
            disc(0, 0, r(12, 1.6), 0xFF3EC8)
        case "domes":
            // Two domes and rows of solar panels.
            disc(0, 0, r(12, 2), 0xF0EEEA, stroke: 0x6A6A70, lw)
            disc(r(22, 3), r(6, 1), r(8, 1.5), 0xF0EEEA, stroke: 0x6A6A70, lw)
            ctx.setFillColor(Self.cg(0x24305A))
            for k in 0..<4 {
                let x = c.x - r(30, 4) - CGFloat(k) * r(10, 1.6)
                ctx.fill(CGRect(x: x, y: c.y - r(10, 1.6), width: r(7, 1.2), height: r(20, 3)))
            }
        case "turbine":
            // A white tower seen from above, its rotor a bar across the wind.
            let a = CGFloat(m.yaw)
            ctx.setStrokeColor(Self.cg(0xF4F6F8))
            ctx.setLineWidth(r(3, 0.8))
            let arm = r(40, 3)
            ctx.move(to: CGPoint(x: c.x - cos(a) * arm, y: c.y + sin(a) * arm))
            ctx.addLine(to: CGPoint(x: c.x + cos(a) * arm, y: c.y - sin(a) * arm))
            ctx.strokePath()
            disc(0, 0, r(4, 1.1), 0xFFFFFF, stroke: 0x6A707A, lw)
        default:
            disc(0, 0, r(6, 1.5), 0xFFFFFF, stroke: 0x333333, lw)
        }
    }

    // MARK: Building the layers

    /// Every road of the map as runs of one surface: tunnels and bridges by their kind, back roads, village setts.
    private static func roadRuns(_ w: WorldModel, _ v: TerrainWorld) -> [Run] {
        var out: [Run] = []
        for r in v.roads where r.pts.count >= 2 {
            let pts = r.pts.map { SIMD2($0.x, $0.z) }
            if r.kind == "tunnel" { out.append(Run(pts: pts, kind: .tunnel)); continue }
            // A point every 5 m, so a surface changes where it does.
            var dense: [SIMD2<Float>] = []
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                let n = max(1, Int((simd_distance(a, b) / 5).rounded(.up)))
                for k in 0..<n { dense.append(a + (b - a) * (Float(k) / Float(n))) }
            }
            dense.append(pts[pts.count - 1])
            var run: [SIMD2<Float>] = []
            var kind: Kind?
            for p in dense {
                let s = w.surfaces?.kind(at: p, approach: { w.onApproach(p) }) ?? .tarmac
                let k: Kind = switch s {
                case .gravel: .gravel
                case .cobbles: .cobbles
                case .boardwalk: .timber
                case .concrete: .concrete
                case .tarmac: .tarmac
                }
                if let kind, k != kind {
                    run.append(p)
                    out.append(Run(pts: run, kind: kind))
                    run = [run[run.count - 2]]
                }
                kind = k
                run.append(p)
            }
            if let kind, run.count >= 2 { out.append(Run(pts: run, kind: kind)) }
        }
        return out
    }

    /// A pier every 48 m along each bridge, where it stands in the sea.
    private static func bridgePiers(_ v: TerrainWorld) -> [SIMD2<Float>] {
        var out: [SIMD2<Float>] = []
        for line in v.bridges where line.count >= 2 {
            var s: Float = 0, next: Float = 24
            for i in 0..<(line.count - 1) {
                let a = line[i], b = line[i + 1]
                let l = simd_distance(a, b)
                while next <= s + l {
                    let p = a + (b - a) * ((next - s) / max(l, 1e-4))
                    if v.coastFactor(p) < 0 { out.append(p) }
                    next += 48
                }
                s += l
            }
        }
        return out
    }

    /// Houses along every village's streets, as the ride builds them: tight at the kerb in the core, villas in gardens
    /// further out, the odd farm at the edge; a quay town's blocks (a kind of village with a quay, villages.json); and what
    /// stands behind the roads of a town or a grid country (villages.json's `backstreets`). Each is placed from its own
    /// hash of where it is along which road, or on which block, so it stands in the same place from every route. Also the
    /// squares, of the kinds of village the chart draws them for (`ChartBook.squares`).
    private static func buildHouses(_ w: WorldModel, _ v: TerrainWorld, book: ChartBook) -> ([House], [(c: SIMD2<Float>, r: Float)]) {
        let hw = RouteMap.halfWidth
        let roads = v.roads.filter { $0.kind != "tunnel" && $0.kind != "bridge" && $0.pts.count >= 2 }.map { $0.pts.map { SIMD2($0.x, $0.z) } }
        // A coarse grid of road segments for "is any road this near".
        let cell: Float = 120
        var buckets: [SIMD2<Int32>: [(SIMD2<Float>, SIMD2<Float>)]] = [:]
        for line in roads {
            for i in 0..<(line.count - 1) {
                let a = line[i], b = line[i + 1]
                let lo = simd_min(a, b) - 30, hi = simd_max(a, b) + 30
                for gx in Int32((lo.x / cell).rounded(.down))...Int32((hi.x / cell).rounded(.down)) {
                    for gz in Int32((lo.y / cell).rounded(.down))...Int32((hi.y / cell).rounded(.down)) {
                        buckets[SIMD2(gx, gz), default: []].append((a, b))
                    }
                }
            }
        }
        func roadNear(_ p: SIMD2<Float>, within r: Float) -> Bool {
            let key = SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)))
            for (a, b) in buckets[key] ?? [] {
                let ab = b - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                if simd_distance_squared(p, a + ab * t) < r * r { return true }
            }
            return false
        }
        var houses: [House] = []
        var squares: [(c: SIMD2<Float>, r: Float)] = []
        let kinds = HouseStyles.styles(w).kinds
        // A village's square, where the chart draws one: the kinds it names, or every kind with a square; never a quay's.
        func square(_ vl: TerrainWorld.Village) -> Bool {
            if RouteDressing.isQuay(w, vl) { return false }
            if let named = book.squares { return named.contains(vl.place.rawValue) }
            return kinds[vl.place.rawValue]?.square != nil
        }
        // A town's blocks behind its roads, and a grid country's towers, just where the ride builds them (`Backstreets`).
        for lot in Backstreets.all(w, .city) {
            houses.append(House(c: lot.centre, half: lot.half, dir: lot.along, roof: Self.srgb(Self.townRoofs[Int(lot.seed % UInt32(Self.townRoofs.count))]), neon: false))
        }
        for lot in Backstreets.all(w, .grid) {
            houses.append(House(c: lot.centre, half: lot.half, dir: lot.along, roof: Self.srgb(Self.neonRoofs[Int(lot.seed % UInt32(Self.neonRoofs.count))]), neon: true))
        }
        for (pi, vl) in v.villages.enumerated() {
            let centre = vl.centre, radius = vl.radius
            // The square, where a road comes nearest the heart.
            if square(vl) {
                var best: (d: Float, p: SIMD2<Float>)?
                for line in roads {
                    for i in 0..<(line.count - 1) {
                        let a = line[i], ab = line[i + 1] - a
                        let t = min(max(simd_dot(centre - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                        let q = a + ab * t
                        let d = simd_distance(q, centre)
                        if d < (best?.d ?? radius * 0.6) { best = (d, q) }
                    }
                }
                if let b = best {
                    // Beside the road, on the side the heart is.
                    let away = b.d > 1 ? simd_normalize(centre - b.p) : SIMD2<Float>(1, 0)
                    squares.append((b.p + away * (hw + 16), 15))
                }
            }
            for (ri, line) in roads.enumerated() {
                // Skip roads nowhere near.
                var lo = line[0], hi = line[0]
                for p in line { lo = simd_min(lo, p); hi = simd_max(hi, p) }
                guard centre.x > lo.x - radius, centre.x < hi.x + radius, centre.y > lo.y - radius, centre.y < hi.y + radius else { continue }
                var next: [Float] = [0, 0]
                var s: Float = 0
                for i in 0..<(line.count - 1) {
                    let a = line[i], b = line[i + 1]
                    let l = simd_distance(a, b)
                    guard l > 0.01 else { continue }
                    let d = (b - a) / l
                    let nrm = SIMD2(-d.y, d.x)
                    var u: Float = 0
                    while u < l {
                        let p = a + d * u
                        let t = simd_distance(p, centre) / radius
                        let at = s + u
                        let step = Int32(u / 2)
                        u += 2
                        guard t < 1 else { continue }
                        for (si, side) in [Float(-1), 1].enumerated() where at >= next[si] {
                            // Seeded by where along which road of which place: the same house from every route.
                            var rng = SeededRNG(seed: UInt64(Noise.hash(Int32(i), step, seed &+ UInt32(si) &+ 21)) ^ (UInt64(pi) << 32 | UInt64(ri)))
                            func rnd(_ x: Float, _ y: Float) -> Float { Float.random(in: x...y, using: &rng) }
                            let core = t < 0.4, inner = t < 0.75
                            var front: Float, depth: Float, setback: Float, gap: Float, chance: Float
                            var roof: UInt32 = 0
                            if RouteDressing.isQuay(w, vl) {
                                // A quay town: blocks of four and five storeys along every street.
                                front = rnd(14, 26); depth = rnd(14, 22); setback = hw + rnd(2.5, 4); gap = rnd(1.5, 4)
                                chance = t < 0.85 ? 0.92 : 0.5
                                roof = Self.townRoofs[Int(rng.next() % UInt64(Self.townRoofs.count))]
                            } else {
                                if core {
                                    front = rnd(7, 10); depth = rnd(9, 12); setback = hw + 2.6 + rnd(0, 1.2); gap = 1.5; chance = 0.9
                                } else if inner {
                                    front = rnd(10, 15); depth = rnd(9, 13); setback = hw + 6 + rnd(0, 5); gap = rnd(5, 12); chance = 0.7
                                } else {
                                    front = rnd(10, 15); depth = rnd(8, 11); setback = hw + 12 + rnd(0, 16); gap = rnd(30, 70); chance = 0.45
                                }
                            }
                            guard rnd(0, 1) < chance else { next[si] = at + 8; continue }
                            let c = p + d * (front / 2) + nrm * side * (setback + depth / 2)
                            // Room for it: no other road under it, dry land, clear of the lake.
                            let reach = hw + depth / 2 + 1.5
                            if roadNear(c, within: reach) || v.shoreDistance(c, limit: 40) < depth / 2 + 4
                                || (v.lakes.first?.signedDistance(c) ?? 99) < 8 || (v.inSpan(c, within: 30)) {
                                next[si] = at + 6
                                continue
                            }
                            // A village's roofs as its own houses are roofed in the ride (`HouseStyles`): terracotta, slate,
                            // shingle, flat screed, each house its own shade.
                            var colour = Self.srgb(roof)
                            if !RouteDressing.isQuay(w, vl) {
                                let look = HouseStyles.look(HouseStyles.style(w, at: vl.centre).0, at: SIMD3(c.x, 0, c.y))
                                colour = Self.srgb(linear: look.form == .flat ? look.flat : look.roof)
                            }
                            houses.append(House(c: c, half: SIMD2(front / 2, depth / 2), dir: d, roof: colour, neon: false))
                            next[si] = at + front + gap
                        }
                    }
                    s += l
                }
            }
        }
        return (houses, squares)
    }

    private static let neonRoofs: [UInt32] = [0x2A1648, 0x321A58, 0x24123E]
    private static let townRoofs: [UInt32] = [0xC8683F, 0xB65A36, 0xA8A196, 0xCFC8BA, 0xD27A4E, 0x9C958A]

    private static func srgb(_ hex: UInt32) -> SIMD3<Float> {
        SIMD3(Float((hex >> 16) & 0xFF), Float((hex >> 8) & 0xFF), Float(hex & 0xFF)) / 255
    }

    private static func srgb(linear c: SIMD3<Float>) -> SIMD3<Float> {
        func f(_ x: Float) -> Float { let v = min(max(x, 0), 1); return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        return SIMD3(f(c.x), f(c.y), f(c.z))
    }
}

// MARK: - The map's chart.json

extension MapChart {
    private static let books = LockedBox<[String: ChartBook?]>([:])

    /// The drawn map a route's map brings (its chart.json, AGENTS.md "chart.json: the drawn map"), read once; nil for a
    /// map without one, or one that doesn't read (an added map was checked when it was added).
    static func book(_ design: RouteDesign) -> ChartBook? {
        let key = MapPlacements.installedFolder(design.id) != nil ? design.id : (design.dataFile ?? design.id)
        if let hit = books.withLock({ $0[key] }) { return hit }
        var book: ChartBook?
        if let url = HouseStyles.file(design, "chart", "json"), let data = try? Data(contentsOf: url) {
            do { book = try ChartBook.read(data) } catch { print("[chart] \(key): chart.json doesn't read: \(error)") }
        }
        books.withLock { $0[key] = book }
        return book
    }

    /// The chart's picture (chart.png or chart.jpg, beside chart.json), if it's there.
    static func picture(_ design: RouteDesign, _ book: ChartBook) -> URL? {
        guard let name = book.picture, let dot = name.lastIndex(of: ".") else { return nil }
        return HouseStyles.file(design, String(name[..<dot]), String(name[name.index(after: dot)...]))
    }
}
