import SceneKit
import simd
import BikarCore
import BikarModelKit

struct NodeBox: @unchecked Sendable {
    let node: SCNNode
}

/// A square of ground. `level` 0 is 192 m; each level up doubles the side, so far tiles are few and big.
struct TileKey: Hashable, Sendable {
    let i: Int32
    let j: Int32
    var level: Int8 = 0

    var size: Float { TileBuilder.size * Float(1 << Int(level)) }
    var origin: SIMD2<Float> { SIMD2(Float(i), Float(j)) * size }
    var centre: SIMD2<Float> { origin + SIMD2(repeating: size / 2) }
    var parent: TileKey { TileKey(i: i >> 1, j: j >> 1, level: level + 1) }

    /// Whether two tiles share any ground (not just an edge).
    func overlaps(_ o: TileKey) -> Bool {
        let a = origin, b = o.origin
        return a.x < b.x + o.size - 1 && b.x < a.x + size - 1 && a.y < b.y + o.size - 1 && b.y < a.y + size - 1
    }

    /// Distance from a point to the nearest edge of the tile (0 inside).
    func distance(to p: SIMD2<Float>) -> Float {
        let o = origin
        let dx = max(o.x - p.x, 0, p.x - (o.x + size)), dy = max(o.y - p.y, 0, p.y - (o.y + size))
        return sqrt(dx * dx + dy * dy)
    }
}

/// Builds one square of ground (and its trees, rocks and cacti) at a level of detail. Pure data, so it
/// runs on background threads.
enum TileBuilder {
    static let size: Float = 192
    /// (The last for the country past the rings: `TerrainHorizon`.)
    static let spacing: [Float] = [6, 12, 24, 48, 96]

    struct Output: Sendable {
        let key: TileKey
        let lod: Int
        var ground: MeshData
        var props: MeshData
        var foliage: MeshData
        /// The forests' grass and flowers by the road (`Forests`): swaying, drawn only near the camera, and throwing the
        /// sun's shadows on the nearest tiles, as the trees do.
        var cover = MeshData()
        /// The shade on the ground at the foot of each of them, and of the understorey near the road (`Forests.shade`):
        /// shown and hidden with them.
        var contact = MeshData()
        /// Scrub and stones that throw no shadow: where the sun only grazes the hill, or is behind it, theirs would be ruled
        /// down the whole of it in dark streaks (`Hills.streaks`).
        var quietProps = MeshData(), quietFoliage = MeshData()
        var quietPropsGeo: GeometryBox? = nil, quietFoliageGeo: GeometryBox? = nil
        var groundGeo: GeometryBox? = nil
        var propsGeo: GeometryBox? = nil
        var foliageGeo: GeometryBox? = nil
        var coverGeo: GeometryBox? = nil
        var contactGeo: GeometryBox? = nil
        /// Where the scattered trees, bushes and rocks near a road stand, for the clash check: nil unless `record`.
        var footprints: [Footprint]? = nil

        /// Builds the SceneKit geometry here, off the main thread, so installing is cheap.
        mutating func bake() {
            groundGeo = ground.makeGeometry()
            propsGeo = props.makeGeometry()
            foliageGeo = foliage.makeGeometry()
            coverGeo = cover.makeGeometry()
            contactGeo = contact.makeShade()
            quietPropsGeo = quietProps.makeGeometry()
            quietFoliageGeo = quietFoliage.makeGeometry()
            quietProps = MeshData(); quietFoliage = MeshData()
            ground = MeshData(); props = MeshData(); foliage = MeshData(); cover = MeshData(); contact = MeshData()
        }
    }

    static func build(_ w: WorldModel, _ key: TileKey, lod: Int, props: Bool, record: Bool = false, verges: Bool = false) -> Output {
        if let b = w.blocks { return buildBlocks(w, key, lod: lod, props: props, record: record, b) }
        let size = key.size
        let sp = spacing[lod]
        let n = Int((size / sp).rounded())
        let x0 = key.origin.x, z0 = key.origin.y
        let stride = n + 3
        var hs = [Float](repeating: 0, count: stride * stride)
        // The ground at every point and the ring round them, for the cells beside a road (`FineGround`).
        var ringed: [WorldModel.Ground] = []
        ringed.reserveCapacity(stride * stride)
        var inner: [WorldModel.Ground] = []
        inner.reserveCapacity((n + 1) * (n + 1))
        for jj in 0..<stride {
            for ii in 0..<stride {
                let x = x0 + Float(ii - 1) * sp, z = z0 + Float(jj - 1) * sp
                let g = w.ground(x, z)
                hs[jj * stride + ii] = g.h
                ringed.append(g)
                if ii >= 1 && ii <= n + 1 && jj >= 1 && jj <= n + 1 { inner.append(g) }
            }
        }
        // inner is filled row by row, but the border rows/cols are skipped, so index it as (j * (n+1) + i).
        var mesh = MeshData()
        mesh.positions.reserveCapacity((n + 1) * (n + 1) + 4 * (n + 1))
        mesh.normals.reserveCapacity((n + 1) * (n + 1) + 4 * (n + 1))
        var slopes = [Float](repeating: 0, count: (n + 1) * (n + 1))
        let sun = w.atmosphere.lightDir
        let sunH = SIMD2(sun.x, sun.z)
        let sunLen = max(simd_length(sunH), 0.02)
        let sunDir2 = sunH / sunLen
        let tanElev = sun.y / sunLen
        // The same sun-shadow marches at every level, so a tile's shadows don't jump when it changes detail (the short
        // ones only matter close up, but they're cheap).
        let marches: [Float] = [5, 11, 22, 45, 90, 180, 360, 700]
        let woods = Forests.plan(w)
        let hills = Hills.book(w)
        // Where this ride's ground has no ledges laid on it, its cliffs are stepped themselves (`Hills.Steps`).
        let stepped = Hills.level.coarser == nil ? hills.map { Hills.Steps(book: $0.ledges, seed: w.seed) } : nil
        // The nearest ring carries how far it is from the road, for its photographs' verge.
        let bare = verges && lod == 0
        for j in 0...n {
            for i in 0...n {
                let x = x0 + Float(i) * sp, z = z0 + Float(j) * sp
                let g = inner[j * (n + 1) + i]
                var dx: Float, dz: Float
                // Slope over ±6 m at every level (the nearest level's neighbours are exactly that), so rock and grass,
                // which the slope decides, don't swap when a tile changes detail.
                if lod == 0 {
                    dx = (hs[(j + 1) * stride + i + 2] - hs[(j + 1) * stride + i]) / (2 * sp)
                    dz = (hs[(j + 2) * stride + i + 1] - hs[j * stride + i + 1]) / (2 * sp)
                } else {
                    let e: Float = 6
                    dx = (w.ground(x + e, z).h - w.ground(x - e, z).h) / (2 * e)
                    dz = (w.ground(x, z + e).h - w.ground(x, z - e).h) / (2 * e)
                }
                var slope = 1 - 1 / sqrt(dx * dx + dz * dz + 1)
                // (What grows here goes by its own steepness, the same at every graphics level.)
                slopes[j * (n + 1) + i] = slope
                if stepped != nil, slope > 0.36, g.roadDist > 60 {
                    // A cliff with no ledges is lit by its broad face, not by each fold in it, or it hangs like cloth.
                    let e: Float = 30, k = 0.8 * sstep(0.36, 0.5, slope)
                    let wide = SIMD2(w.ground(x + e, z).h - w.ground(x - e, z).h, w.ground(x, z + e).h - w.ground(x, z - e).h) / (2 * e)
                    dx = mix(dx, wide.x, k); dz = mix(dz, wide.y, k)
                    slope = max(slope, 1 - 1 / sqrt(dx * dx + dz * dz + 1))
                }
                // Its colour, and what it's made of for its photographs (GroundPhotos: the second texture channel).
                // Under a wood, as its canopy leaves it (`Forests.canopyLook`).
                let (bed, surface, sky) = Forests.canopyLook(woods, w, SIMD2(x, z), g, slope: slope,
                                                             w.groundLook(g, x: x, z: z, slope: slope, footprint: sp, bare: bare))
                let step = stepped.flatMap { $0.step(SIMD2(x, z), h: g.h, fall: simd_length(SIMD2(dx, dz)), slope: slope, roadDist: g.roadDist, footprint: sp) }
                let around = (hs[(j + 1) * stride + i + 2] + hs[(j + 1) * stride + i] + hs[(j + 2) * stride + i + 1] + hs[j * stride + i + 1]) / 4
                let col = (step?.shade ?? 1) * (hills.map { bed * Hills.tone($0.patches, w, SIMD2(x, z), g, slope: slope, surface: surface, footprint: sp, dip: Hills.dip(around, g.h, apart: sp)) } ?? bed)
                // Sun visibility: march towards the sun and see whether the ground rises above the ray.
                var vis: Float = 1
                for m in marches {
                    let hAt = w.ground(x + sunDir2.x * m, z + sunDir2.y * m).h
                    let blocked = (hAt - g.h) / m - tanElev
                    if blocked > 0 { vis = min(vis, 1 - sstep(0, 0.07 + m * 0.0001, blocked)) }
                    if vis < 0.02 { break }
                }
                // Cavity: lower than the ground around you means less sky light.
                // (A wood too far off for its trees is drawn as its crowns, out under the open sky: `crownLook`, below.)
                let ao = (1 - min(max((around - g.h) / (sp * 0.9), 0), 0.55)) * (props ? sky : 1)
                // Coarser levels: a vertex beside a road is kept below it, or the long triangles between a bank and the
                // carved road rise over the tarmac and the road vanishes in the middle distance.
                var y = g.h
                let clear = RouteMap.halfWidth + sp * 0.6
                if lod >= 1, g.roadDist < clear, let low = w.index.lowestHeight(SIMD2(x, z), within: clear) {
                    y = min(y, low - 0.25)
                }
                if let step { y += step.lift; dx *= step.turn; dz *= step.turn }
                mesh.normals.append(simd_normalize(SIMD3(-dx, 1, -dz)))
                // (Too far off for its trees to be drawn, a wood is its crowns' colour.)
                let road = bare ? GroundPhotos.packed(w.vergeOut(g, SIMD2(x, z))) : 1
                mesh.vertex(SIMD3(x, y, z), (props ? col : Forests.crownLook(woods, w, SIMD2(x, z), g, slope: slope, col)) / road, uv: SIMD2(vis, ao), alpha: road)
                mesh.uvs2.append(w.marked(surface, g))
            }
        }
        // The cells on a bank beside a road, drawn finer so none of them passes over the road's edge.
        let fine = FineGround.lay(w, x0: x0, z0: z0, sp: sp, n: n, lod: lod, grounds: ringed, slopes: slopes, props: props, bare: bare, into: &mesh)
        for j in 0..<n {
            for i in 0..<n where fine?.isCut(i, j) != true {
                let a = UInt32(j * (n + 1) + i), b = a + 1, c = a + UInt32(n + 1), d = c + 1
                if (i + j) % 2 == 0 { mesh.tri(a, c, b); mesh.tri(b, c, d) } else { mesh.tri(a, c, d); mesh.tri(a, d, b) }
            }
        }
        // Its hills' ledges, on the ground as it's drawn here.
        var stands: [SIMD3<Float>] = []
        if let hills, let coarser = Hills.level.coarser {
            stands = Hills.ledges(hills.ledges, w, key, sp: sp, lod: lod, coarser: coarser, bare: bare, ground: Forests.TileGround(x0: x0, z0: z0, sp: sp, n: n, inner: inner, slopes: slopes, fine: fine), into: &mesh)
        }
        // Skirts hang down from the edges so neighbouring tiles at other detail levels never show a crack: in the ground's
        // own colour, and facing out of the tile, the way one is seen. (Faced in, they'd be seen from behind and lit
        // from below: long dark lines ruled across the ground every 192 m.) `turned`: run the other way.
        let depth = sp * 0.8 + 3
        func skirt(_ idx: [Int], turned: Bool = false) {
            var prev: (UInt32, UInt32)?
            for k in idx {
                let top = UInt32(k)
                let p = mesh.positions[k]
                let c = mesh.colors[k]
                mesh.normals.append(mesh.normals[k])
                let bottom = mesh.vertex(p - SIMD3(0, depth, 0), SIMD3(c.x, c.y, c.z), uv: mesh.uvs[k], alpha: c.w)
                mesh.uvs2.append(mesh.uvs2[k])
                if let (pt, pb) = prev { if turned { mesh.quad(top, pt, bottom, pb) } else { mesh.quad(pt, top, pb, bottom) } }
                prev = (top, bottom)
            }
        }
        if let fine {
            let e = n * FineGround.parts
            skirt(fine.edge({ ($0, 0) }, { ($0, 0) }) { UInt32($0) })
            skirt(fine.edge({ ($0, n - 1) }, { ($0, e) }) { UInt32(n * (n + 1) + $0) }, turned: true)
            skirt(fine.edge({ (0, $0) }, { (0, $0) }) { UInt32($0 * (n + 1)) }, turned: true)
            skirt(fine.edge({ (n - 1, $0) }, { (e, $0) }) { UInt32($0 * (n + 1) + n) })
        } else {
            skirt((0...n).map { $0 })
            skirt((0...n).map { n * (n + 1) + $0 }, turned: true)
            skirt((0...n).map { $0 * (n + 1) }, turned: true)
            skirt((0...n).map { $0 * (n + 1) + n })
        }

        var out = Output(key: key, lod: lod, ground: mesh, props: MeshData(), foliage: MeshData())
        seaRocks(w, key, into: &out)
        if record { out.footprints = [] }
        if props { scatter(w, key, lod: lod, sp: sp, n: n, inner: inner, slopes: slopes, fine: fine, into: &out) }
        if props, let hills { HillDrifts.crown(stands, hills, w, lod: lod, into: &out) }
        out.bake()
        return out
    }

    // MARK: Blocks

    /// A square of ground built of blocks (theme.json's `ground.blocks`, `WorldModel.blocks`): each block level at its
    /// height (`WorldModel.block`), with upright sides down to each lower neighbour, coloured as the country is where it
    /// stands (a shade of its own each) and shaded as blocks are: darker in the corners where higher blocks meet it, its
    /// sun shadow cast block by block. Close to, a cell is one block; each level of detail further out doubles its side.
    /// The tile's own edges hang a skirt down, so a neighbour at another detail never shows a crack. With its scatter,
    /// as any tile has.
    private static func buildBlocks(_ w: WorldModel, _ key: TileKey, lod: Int, props: Bool, record: Bool, _ b: WorldModel.Blocks) -> Output {
        let size = key.size
        let x0 = key.origin.x, z0 = key.origin.y
        var out = Output(key: key, lod: lod, ground: blockGround(w, key, lod: lod, b), props: MeshData(), foliage: MeshData())
        seaRocks(w, key, into: &out)
        if record { out.footprints = [] }
        if props {
            // The scatter reads the smooth ground on the tile's own grid, as on any map, and stands each thing on its block.
            let sp = spacing[lod]
            let n = Int((size / sp).rounded())
            var inner: [WorldModel.Ground] = []
            inner.reserveCapacity((n + 1) * (n + 1))
            for jj in 0...n { for ii in 0...n { inner.append(w.smoothGround(x0 + Float(ii) * sp, z0 + Float(jj) * sp)) } }
            var slopes = [Float](repeating: 0, count: (n + 1) * (n + 1))
            for jj in 0...n {
                for ii in 0...n {
                    let l = inner[jj * (n + 1) + max(ii - 1, 0)].h, r = inner[jj * (n + 1) + min(ii + 1, n)].h
                    let u = inner[max(jj - 1, 0) * (n + 1) + ii].h, d = inner[min(jj + 1, n) * (n + 1) + ii].h
                    let ddx = (r - l) / (sp * Float(min(ii + 1, n) - max(ii - 1, 0))), ddz = (d - u) / (sp * Float(min(jj + 1, n) - max(jj - 1, 0)))
                    slopes[jj * (n + 1) + ii] = 1 - 1 / sqrt(ddx * ddx + ddz * ddz + 1)
                }
            }
            scatter(w, key, lod: lod, sp: sp, n: n, inner: inner, slopes: slopes, into: &out)
        }
        out.bake()
        return out
    }

    /// The average colour (linear) of the turf's texture, theme.json's ground texture: worked out once a texture.
    static func turfMean(_ w: WorldModel) -> SIMD3<Float>? {
        let design = w.design
        guard let texture = design.theme?.ground.texture, let library = MapPlacements.library(design) else { return nil }
        return MapTextures.mean(library, texture)
    }

    /// The blocks of a square of ground (`buildBlocks`), as a mesh: each block's top, and its sides.
    static func blockGround(_ w: WorldModel, _ key: TileKey, lod: Int, _ b: WorldModel.Blocks) -> MeshData {
        let size = key.size
        let cell = b.size * Float(1 << lod)
        let x0 = key.origin.x, z0 = key.origin.y, x1 = x0 + size, z1 = z0 + size
        // The cells over the tile, on the map's grid, and a ring round them (their sides and their corners' shade).
        let i0 = Int(((x0 - b.origin.x) / cell).rounded(.down)) - 1
        let j0 = Int(((z0 - b.origin.y) / cell).rounded(.down)) - 1
        let i1 = Int(((x1 - b.origin.x) / cell - 1e-4).rounded(.down)) + 1
        let j1 = Int(((z1 - b.origin.y) / cell - 1e-4).rounded(.down)) + 1
        let ni = i1 - i0 + 1, nj = j1 - j0 + 1
        var tops = [Float](repeating: 0, count: ni * nj)
        var smooth = [Float](repeating: 0, count: ni * nj)
        var grounds: [WorldModel.Ground] = []
        grounds.reserveCapacity(ni * nj)
        for j in 0..<nj {
            for i in 0..<ni {
                let (g, s) = w.block(at: b.origin + (SIMD2(Float(i0 + i), Float(j0 + j)) + 0.5) * cell, cell: cell)
                tops[j * ni + i] = g.h
                smooth[j * ni + i] = s
                grounds.append(g)
            }
        }
        let sun = w.atmosphere.lightDir
        let sunH = SIMD2(sun.x, sun.z)
        let sunLen = max(simd_length(sunH), 0.02)
        let sunDir2 = sunH / sunLen
        let tanElev = sun.y / sunLen
        let marches: [Float] = [5, 11, 22, 45, 90, 180, 360, 700]
        let skirt = cell * 0.5 + 2
        let shades: [Float] = [1, 0.8, 0.66, 0.54]
        let turfMean = b.own == nil ? nil : Self.turfMean(w)
        var mesh = MeshData()
        mesh.positions.reserveCapacity(ni * nj * 8)
        for j in 1..<(nj - 1) {
            for i in 1..<(ni - 1) {
                let cx = b.origin.x + Float(i0 + i) * cell, cz = b.origin.y + Float(j0 + j) * cell
                // Clipped to the tile: a block across a tile's edge is drawn in part by each.
                let ax = max(cx, x0), bx = min(cx + cell, x1), az = max(cz, z0), bz = min(cz + cell, z1)
                guard bx > ax + 1e-3, bz > az + 1e-3 else { continue }
                let h = tops[j * ni + i]
                let g = grounds[j * ni + i]
                let c = SIMD2(cx + cell / 2, cz + cell / 2)
                // The slope of the smooth ground under it, for its colour (rock on a steep hillside, grass on the level).
                let dx = (smooth[j * ni + i + 1] - smooth[j * ni + i - 1]) / (2 * cell)
                let dz = (smooth[(j + 1) * ni + i] - smooth[(j - 1) * ni + i]) / (2 * cell)
                let slope = 1 - 1 / sqrt(dx * dx + dz * dz + 1)
                let k = Noise.hash(Int32(truncatingIfNeeded: i0 + i), Int32(truncatingIfNeeded: j0 + j), w.seed &+ 4243)
                let jitter = 0.94 + Float(k & 0xFF) / 255 * 0.12
                // Its kind (stone, sand, snow: their own textures, in their own colours), packed into its corners'
                // texture coordinates over their shade (y = shade + 2 × kind), and its colour: the country's, or under
                // textures of their own colours a shade of the ground's colour.
                let kind = w.blockKind(at: c, top: h, slope: slope, cell: cell)
                let tag = Float(kind.rawValue) * 2
                let col = (kind != .turf ? b.kindColour : (b.own ?? w.groundColor(g, x: c.x, z: c.y, slope: slope, footprint: cell))) * jitter
                // Its top, in its field's colour too where the map asks for its farmland's crops (`fields`).
                let crown = kind == .turf ? col * w.turf(at: c, g, footprint: cell, mean: turfMean) : col
                var vis: Float = 1
                for m in marches {
                    let blocked = (w.ground(c.x + sunDir2.x * m, c.y + sunDir2.y * m).h - h) / m - tanElev
                    if blocked > 0 { vis = min(vis, 1 - sstep(0, 0.07 + m * 0.0001, blocked)) }
                    if vis < 0.02 { break }
                }
                // Each corner of its top darker for each higher block beside it (the two along its edges, and the one
                // across the corner), as blocks are shaded.
                func higher(_ di: Int, _ dj: Int) -> Bool { tops[(j + dj) * ni + i + di] > h + 0.05 }
                func corner(_ di: Int, _ dj: Int) -> Float {
                    let along = higher(di, 0), across = higher(0, dj)
                    return shades[along && across ? 3 : (along ? 1 : 0) + (across ? 1 : 0) + (higher(di, dj) ? 1 : 0)]
                }
                let s00 = corner(-1, -1), s10 = corner(1, -1), s01 = corner(-1, 1), s11 = corner(1, 1)
                func shade(_ x: Float, _ z: Float) -> Float {
                    let u = (x - cx) / cell, v = (z - cz) / cell
                    return (s00 * (1 - u) + s10 * u) * (1 - v) + (s01 * (1 - u) + s11 * u) * v
                }
                func top(_ x: Float, _ z: Float) -> UInt32 {
                    mesh.normals.append(SIMD3(0, 1, 0))
                    return mesh.vertex(SIMD3(x, h, z), crown, uv: SIMD2(vis, shade(x, z) + tag))
                }
                mesh.quad(top(ax, az), top(ax, bz), top(bx, az), top(bx, bz))
                // Its sides: down to each lower neighbour, and at the tile's edge a skirt as well.
                // (With how far its top is off the whole steps, in sixteenths, times 8: the sides' texture starts there.)
                let steps = h / b.step, phase = Float(Int(((steps - steps.rounded(.down)) * 16).rounded()) % 16) * 8
                func side(_ n: Float, edge: Bool, _ normal: SIMD3<Float>, _ p0: SIMD2<Float>, _ p1: SIMD2<Float>) {
                    let low: Float
                    if edge { low = min(n, h) - skirt } else if n < h - 0.01 { low = n } else { return }
                    let wall = col * 0.94
                    // Down a deep side (a cliff), stone from `stoneDeep` under the block's top: the side in two, the
                    // block's own kind above and stone below.
                    var bands: [(top: Float, bottom: Float, tag: Float, colour: SIMD3<Float>)] = [(h, low, tag, wall)]
                    if let deep = b.stoneDeep, kind != .stone, h - low > deep + 0.01 {
                        bands = [(h, h - deep, tag, wall), (h - deep, low, Float(WorldModel.BlockKind.stone.rawValue) * 2, b.kindColour * jitter * 0.94)]
                    }
                    for band in bands {
                        // Lighter at the top, darker at its foot.
                        func s(_ y: Float) -> Float { 0.62 + 0.38 * (y - low) / max(h - low, 0.01) }
                        var v: [UInt32] = []
                        for (p, y) in [(p0, band.top), (p1, band.top), (p0, band.bottom), (p1, band.bottom)] {
                            mesh.normals.append(normal)
                            v.append(mesh.vertex(SIMD3(p.x, y, p.y), band.colour, uv: SIMD2(vis, s(y) + band.tag + phase)))
                        }
                        mesh.quad(v[0], v[1], v[2], v[3])
                    }
                }
                side(tops[j * ni + i + 1], edge: bx >= x1 - 1e-3, SIMD3(1, 0, 0), SIMD2(bx, az), SIMD2(bx, bz))
                side(tops[j * ni + i - 1], edge: ax <= x0 + 1e-3, SIMD3(-1, 0, 0), SIMD2(ax, bz), SIMD2(ax, az))
                side(tops[(j + 1) * ni + i], edge: bz >= z1 - 1e-3, SIMD3(0, 0, 1), SIMD2(bx, bz), SIMD2(ax, bz))
                side(tops[(j - 1) * ni + i], edge: az <= z0 + 1e-3, SIMD3(0, 0, -1), SIMD2(ax, az), SIMD2(bx, az))
            }
        }
        return mesh
    }

    // MARK: Sea rocks

    /// A map's sea stacks (`world.terrain.rocks`): each a column of rock out of the water (`SeaStack`) with boulders at its
    /// foot. Too small for the ground's grid, so each tile draws the ones it holds, at every level of detail (with fewer
    /// faces beyond the ring round the rider).
    private static func seaRocks(_ w: WorldModel, _ key: TileKey, into out: inout Output) {
        guard let v = w.land, let wl = w.waterLevel, !v.rocks.isEmpty, let look = VergeLook.book?.stacks else { return }
        let lo = key.origin, hi = key.origin + SIMD2(repeating: key.size)
        for r in v.rocks where r.centre.x >= lo.x && r.centre.x < hi.x && r.centre.y >= lo.y && r.centre.y < hi.y {
            let bed = min(w.ground(r.centre.x, r.centre.y).h, wl - 1)
            SeaStack.add(&out.props, look, at: r.centre, bed: bed, sea: wl, height: r.height, radius: r.radius, seed: r.seed, coarse: out.lod > 0)
            var rng = SeededRNG(seed: r.seed &+ 1)
            for _ in 0..<3 {
                let a = Float.random(in: 0...(2 * .pi), using: &rng), d = r.radius * Float.random(in: 1.2...2.1, using: &rng)
                let s = Float.random(in: 0.7...1.6, using: &rng)
                out.props.append(PropKit.library.mesh(.boulder, far: out.lod > 0),
                                 .place(SIMD3(r.centre.x + cos(a) * d, wl - s, r.centre.y + sin(a) * d), yaw: a * 3, scale: s), tint: SIMD3(repeating: 0.7))
            }
        }
    }

    // MARK: Scatter

    /// Where in its cell the scatter stands something, by the cell's roll: kept off the edges, so nothing stands in what the
    /// next cell grew.
    @inline(__always) private static func inset(_ r: Float) -> Float { 0.2 + 0.6 * r }

    /// The spots near `p` (within `radius`) where the scatter could stand something in a full-detail tile: one per 7 m
    /// cell, set by the cell's hash, whether or not anything grows there. The roadside's own set pieces (a log, a
    /// deer, a palm) keep off them, so no tree grows through one.
    static func scatterSpots(_ w: WorldModel, near p: SIMD2<Float>, radius: Float) -> [SIMD2<Float>] {
        let cell: Float = 7
        let m = Int(size / cell)
        var out: [SIMD2<Float>] = []
        let lo = p - SIMD2(repeating: radius + cell), hi = p + SIMD2(repeating: radius + cell)
        var gy = (lo.y / cell).rounded(.down) * cell
        while gy <= hi.y {
            var gx = (lo.x / cell).rounded(.down) * cell
            while gx <= hi.x {
                let key = TileKey(i: Int32((gx / size).rounded(.down)), j: Int32((gy / size).rounded(.down)))
                let ci = Int(((gx - key.origin.x) / cell).rounded(.down)), cj = Int(((gy - key.origin.y) / cell).rounded(.down))
                if ci >= 0, ci < m, cj >= 0, cj < m {
                    let h0 = Noise.hash(key.i &* 64 &+ Int32(ci), key.j &* 64 &+ Int32(cj), w.seed &+ 555)
                    let r0 = Float(h0 & 0xFFFF) / 65536, r1 = Float((h0 >> 16) & 0xFFFF) / 65536
                    let q = key.origin + SIMD2((Float(ci) + inset(r0)) * cell, (Float(cj) + inset(r1)) * cell)
                    if simd_distance(q, p) < radius { out.append(q) }
                }
                gx += cell
            }
            gy += cell
        }
        // And the forests' trees and litter (Forests), where they grow.
        if let plan = Forests.plan(w) { out += Forests.spots(plan, w, near: p, radius: radius) }
        return out
    }

    private static func scatter(_ w: WorldModel, _ key: TileKey, lod: Int, sp: Float, n: Int,
                                inner: [WorldModel.Ground], slopes: [Float], fine: FineGround.Tile? = nil, into out: inout Output) {
        let cell: Float = 7
        let size = key.size
        let m = Int(size / cell)
        let x0 = key.origin.x, z0 = key.origin.y
        let far = lod > 0
        let lib = PropKit.library
        let wl = w.waterLevel ?? -100_000
        // The roadside's composed scenes keep their ground clear (a hut stands in a clearing, not in a trunk).
        let scenes = RoadsideScenes.plan(w)
        // And the race's furniture its band (RaceZones): no tree, bush or rock in a crowd or through a barrier.
        let zones = RaceZones.of(w)
        // Nor in the clearings round the roadside's big set pieces (a cabin, a hide, the beach huts, the motel).
        let roads = RaceZones.enabled && w.land != nil ? RouteDressing.roads(w) : []
        // In a real city, nothing grows through its mapped walls and railings either.
        let lines = RaceZones.enabled ? w.city.flatMap { c in Landmarks.Site.make(w).map { Landmarks.StreetDetail.lines(w, $0, c) } } : nil
        // The forests in a city's parks, and what sows itself on its rough ground, keep off all it maps by the road: its
        // benches and stands as well, and its trees.
        let forest = Forests.plan(w), seaViews = SeaViews.of(w)
        let taken = RaceZones.enabled ? w.city.flatMap { c in Landmarks.Site.make(w).map { Landmarks.StreetDetail.occupancy(w, $0, c) } } : nil
        // And off the landmarks the book places (each one's ground), as the city's own trees keep off them.
        let landmarks = w.city != nil ? Landmarks.Site.make(w)?.placed.flatMap(\.rects) ?? [] : []
        // Nor where the map's placements keep their ground clear (props.json's `clear`).
        let placed = MapPlacements.plan(w)
        // The map's own plants in place of Bikar's (theme.json's `plants`).
        let plants = MapPlants.kit(w), reaches = MapPlants.reaches(w)
        // The woods grown in layers (Forests, Base/forests.json) in place of the cells' trees, ferns and bushes there: `forest`.
        // The farmland's hedges run along its boundaries (`Forests.hedgerows`), not in the cells, where those grow.
        let hedged = forest != nil && Forests.hedged(w)
        // And its olive groves and vineyards in rows (`Forests.plantRows`).
        let planted = forest != nil && Forests.planted(w) != nil
        let config = Forests.config
        let tileGround = Forests.TileGround(x0: x0, z0: z0, sp: sp, n: n, inner: inner, slopes: slopes, fine: fine)
        let started = LaunchFlags.perf ? Date() : nil
        for cj in 0..<m {
            for ci in 0..<m {
                let h0 = Noise.hash(key.i &* 64 &+ Int32(ci), key.j &* 64 &+ Int32(cj), w.seed &+ 555)
                let r0 = Float(h0 & 0xFFFF) / 65536, r1 = Float((h0 >> 16) & 0xFFFF) / 65536
                let h1 = Noise.hash(Int32(ci), Int32(cj), h0)
                let r2 = Float(h1 & 0xFFFF) / 65536, r3 = Float((h1 >> 16) & 0xFFFF) / 65536
                var x = x0 + (Float(ci) + inset(r0)) * cell, z = z0 + (Float(cj) + inset(r1)) * cell
                // On a map built of blocks, each stands in the middle of the block it's on, on its top.
                if let b = w.blocks {
                    x = b.origin.x + (((x - b.origin.x) / b.size).rounded(.down) + 0.5) * b.size
                    z = b.origin.y + (((z - b.origin.y) / b.size).rounded(.down) + 0.5) * b.size
                }
                let gx = (x - x0) / sp, gz = (z - z0) / sp
                let i = min(max(Int(gx), 0), n - 1), j = min(max(Int(gz), 0), n - 1)
                let fx = min(max(gx - Float(i), 0), 1), fz = min(max(gz - Float(j), 0), 1)
                let g00 = inner[j * (n + 1) + i], g10 = inner[j * (n + 1) + i + 1]
                let g01 = inner[(j + 1) * (n + 1) + i], g11 = inner[(j + 1) * (n + 1) + i + 1]
                let hA = g00.h + (g10.h - g00.h) * fx, hB = g01.h + (g11.h - g01.h) * fx
                let y = w.blocks != nil ? w.ground(x, z).h : fine?.surface(x, z) ?? (hA + (hB - hA) * fz)
                let rdA = g00.roadDist + (g10.roadDist - g00.roadDist) * fx
                let rdB = g01.roadDist + (g11.roadDist - g01.roadDist) * fx
                let roadDist = rdA + (rdB - rdA) * fz
                guard roadDist > RouteMap.halfWidth + 3.5 else { continue }
                if roadDist < 130, scenes.blocks(SIMD2(x, z), margin: 1.5) { continue }
                if placed.clears(SIMD2(x, z)) { continue }
                if roadDist < zones.maxReach + 2, zones.blocks(w, SIMD2(x, z), radius: 0.8) { continue }
                // A real city's lakes are open water, and its landmarks keep their ground: nothing grows in either.
                if let city = w.city, w.lakes.contains(SIMD2(x, z)) || city.inLandmark(SIMD2(x, z)) { continue }
                // A map's lakes are water too, a map file's as well as the land's: nothing grows on their beds (the sea's
                // level isn't a lake's).
                if w.city == nil, let k = w.lakes.first(containing: SIMD2(x, z)), k < w.lakeLevels.count, y < w.lakeLevels[k] + 0.4 { continue }
                // Nor in a river, but for the reeds along its banks.
                let river = w.gridRiver?.near(SIMD2(x, z))
                if let river, let r = w.gridRiver, river.dist < r.half + 3 { continue }
                let near = fx < 0.5 ? (fz < 0.5 ? g00 : g01) : (fz < 0.5 ? g10 : g11)
                let slope = slopes[(j + (fz < 0.5 ? 0 : 1)) * (n + 1) + i + (fx < 0.5 ? 0 : 1)]
                let wts = near.weights
                let clump = Noise.fbm(x / 140, z / 140, w.seed &+ 9, octaves: 2)

                // Per-biome density for this spot.
                var dens = BiomeMix(repeating: 0)
                // By the sea palms stand in groves on the low ground; behind them, the scrub's own thickets.
                let palms = wts[Biome.coast.rawValue] > 0.02 && y < wl + 25 && (!w.hasSeaFloor || w.fields.sample(SIMD2(x, z)).shore < 180)
                let grove40 = palms ? Noise.fbm(x / 40, z / 40, w.seed &+ 23, octaves: 2) : clump
                dens[Biome.coast.rawValue] = 0.03 + 0.3 * sstep(0.05, 0.45, grove40)
                dens[Biome.village.rawValue] = 0.025 + 0.50 * sstep(0.21, 0.53, clump)
                dens[Biome.forest.rawValue] = 1.15 * sstep(-0.45, 0.05, clump) + 0.08
                dens[Biome.desert.rawValue] = 0.02 + 0.22 * sstep(0.15, 0.5, clump)
                dens[Biome.alpine.rawValue] = 0.75 * (1 - sstep(w.snowline - 160, w.snowline - 40, y)) * sstep(-0.1, 0.25, clump) + 0.03
                dens[Biome.snow.rawValue] = 0.2 * sstep(-0.3, 0.2, clump) + 0.03
                dens[Biome.city.rawValue] = Backstreets.density(w, SIMD2(x, z), wts, slope: slope, open: dens[Biome.village.rawValue]) ?? 0.015
                dens[Biome.grid.rawValue] = 0
                dens[Biome.mars.rawValue] = Outposts.rockDensity(clump: clump, slope: slope)
                // The desert's plants on dry ground, the green country's off it, and nothing of either on Mars (`PlantCountry`).
                let dry = PlantCountry.dry(w, SIMD2(x, z), wts)
                PlantCountry.settle(&dens, wts, dry)
                var p = (wts * dens).sum() * (far ? 0.55 : 1)
                // The countryside's fields (WorldModel.fieldPlot, which also colours them): hedgerows of bushes and trees
                // along their boundaries, woods filling some, olive groves, and the odd tree or hay bale in a meadow.
                var hedge = false, grove: PropKit.Kind?
                if dry != .desert, wts[Biome.village.rawValue] > 0.4 {
                    let plot = w.fieldPlot(x, z)
                    let v = wts[Biome.village.rawValue] * (far ? 0.6 : 1)
                    if plot.crop == .wood {
                        p = max(p, 0.85 * v)
                        grove = .oak
                    } else if hedged, plot.hedge, plot.edge < 3.6 {
                        p = 0
                    } else if plot.hedge, plot.edge < 3.6 {
                        hedge = true
                        p = max(p, 0.95 * v)
                    } else if !planted, plot.crop == .olives, plot.edge > 4 {
                        p = max(p, 0.5 * v)
                        grove = .olive
                    } else if plot.edge > 3, plot.crop != .pasture, plot.crop != .hay {
                        // Nothing grows wild in a crop.
                        p = min(p, (1 - wts[Biome.village.rawValue]) * p)
                    }
                }
                // An islet out at sea: pines, cypresses and scrub on the wooded ones' tops, nothing on the bare rock.
                var isletKind: PropKit.Kind?
                if near.sea > 0.8, y > wl - 0.5, w.hasSeaFloor {
                    guard y > wl + 2.5, slope < 0.32, let islet = w.islet(at: SIMD2(x, z)), islet.wooded else { continue }
                    p = far ? 0.3 : 0.5
                    isletKind = r3 < 0.45 ? .pine : (r3 < 0.7 ? .cypress : (r3 < 0.85 ? .oak : .bush))
                }
                // A real city's rough ground, where its data has nothing standing: a self-sown tree or bush here and there.
                // (Not at the river's edge, where what grows is reeds.)
                if w.city != nil, r2 >= p, r2 < (far ? 0.05 : 0.09), y > wl + 0.6, w.isRoughCityGround(SIMD2(x, z)) { p = 0.1 }
                // Nothing grows on the grid, whatever the country beside it.
                p *= PlantCountry.offGrid(wts)
                guard r2 < p else { continue }
                // Nothing grows inside a real city's buildings.
                if RaceZones.enabled, let city = w.city, city.buildingsIndex.contains(SIMD2(x, z)) { continue }
                if let lines, roadDist < 60, lines.blocks(.round(.terrain, "tree", SIMD3(x, y, z), radius: 0.6, height: 3)) { continue }
                if let taken, roadDist < 60, taken.blocks(.round(.terrain, "tree", SIMD3(x, y, z), radius: 1, height: 3)) { continue }
                if landmarks.contains(where: { $0.contains(SIMD2(x, z), margin: 1.5) }) { continue }
                if !roads.isEmpty, roadDist < 48, RouteDressing.inClearing(w, roads, SIMD2(x, z)) { continue }
                // Nor in the town's buildings behind its roads.
                if roadDist > 20, Backstreets.blocks(w, SIMD2(x, z), margin: 1.5) { continue }
                // Which biome this one belongs to.
                var pickT = r3 * (wts * dens).sum()
                var biome = Biome.village
                for b in 0..<Biome.count {
                    pickT -= wts[b] * dens[b]
                    if pickT <= 0, wts[b] * dens[b] > 0 { biome = Biome(rawValue: b)!; break }
                }
                let r4 = Float(Noise.hash(Int32(ci) &+ 99, Int32(cj), h1) & 0xFFFF) / 65536
                let wet = y < wl + 0.6 || river.map { $0.dist < (w.gridRiver?.half ?? 0) + 7 } == true || (w.blocks != nil && w.onBlockShore(SIMD2(x, z), top: y))
                if wet && !(y > wl - 0.4 && biome != .desert && biome != .mars) { continue }
                // The forests' layers grow the woods (the reeds at the water and the rocks on the steep stay the cells').
                if forest != nil, isletKind == nil, !wet, slope <= 0.55, biome == .forest || (grove == .oak && biome == .village) { continue }
                var kind: PropKit.Kind
                if let isletKind {
                    kind = isletKind
                } else if wet {
                    kind = .reed
                } else if slope > 0.55 {
                    guard r4 < 0.35 else { continue }
                    kind = biome == .snow ? .snowRock : (biome == .mars ? .marsRock : .rock)
                } else if let grove, biome == .village {
                    if grove == .olive {
                        kind = .olive
                    } else {
                        switch w.flavour(SIMD2(x, z)) {
                        case .alpine: kind = r4 < 0.45 ? .fir : (r4 < 0.8 ? .pine : .birch)
                        case .mediterranean: kind = r4 < 0.55 ? .oak : (r4 < 0.72 ? .cypress : (r4 < 0.88 ? .pine : .bush))
                        default: kind = r4 < 0.5 ? .oak : (r4 < 0.68 ? .autumn : (r4 < 0.84 ? .birch : (r4 < 0.93 ? .poplar : .bush)))
                        }
                    }
                } else if hedge && biome == .village {
                    let flavour = w.flavour(SIMD2(x, z)) ?? .temperate
                    kind = r4 < 0.72 ? .bush : (r4 < 0.86 ? .oak : (flavour == .mediterranean ? (r4 < 0.95 ? .cypress : .olive) : (r4 < 0.94 ? .autumn : .poplar)))
                } else {
                    // By the sea and in the desert, stands of a kind or two rather than one of each.
                    var roll = r4
                    if biome == .coast || biome == .desert {
                        roll = 0.35 * r4 + 0.65 * min(max(Noise.fbm(x / 90, z / 90, w.seed &+ 21, octaves: 2) * 0.9 + 0.5, 0), 0.999)
                    }
                    kind = pick(biome, roll, y: y, wl: wl, snowline: w.snowline, slope: slope, flavour: w.flavour(SIMD2(x, z)), palms: palms,
                                white: wts[Biome.snow.rawValue] > 0.5)
                }
                // Between the green country and the desert, scrub.
                if dry == .scrub { kind = PlantCountry.scrub(kind) }
                // The roadside belongs to the houses (the roadside dressing builds them, and plants round them): nothing
                // taller than a bush is scattered within reach of a village's streets, or along a road through farmland or
                // the mountains within reach of its cottages and chalets, where it would stand in a wall
                // (`RoadsideTrees`, which has the trees of that strip).
                // (A town's blocks and a meadow's bales count too: nothing stands in a building, and a bale's no bush.)
                if kind != .bush, kind != .reed, kind != .fern, kind != .haybale || RaceZones.enabled, RoadsideTrees.keepsClear(w, SIMD2(x, z), roadDist: roadDist, wts) { continue }
                var s = 0.72 + Float(Noise.hash(Int32(ci), Int32(cj) &+ 7, h0) & 0xFF) / 255 * 0.65
                if w.blocks?.whole == true, plants?.kinds[kind] != nil { s = 1 }
                if hedge && kind == .bush && roadDist > 20 && w.blocks == nil { s *= 1.5 }
                if kind == .marsRock || kind == .marsBoulder { s = Outposts.rockSize((s - 0.72) / 0.65) }
                // On blocks, square to the grid (a quarter turn at a time) and standing on the block's top.
                let blocky = w.blocks != nil
                // One of Bikar's trees grows to its kind's height, its crown (as far as it matters at head height) off the road
                // and off a scene's ground.
                let copy = blocky || plants?.kinds[kind] != nil ? nil
                    : ScatterTrees.grow(kind, roll: Float(Noise.hash(Int32(ci) &+ 31, Int32(cj), h1) & 0xFFFF) / 65536, size: (s - 0.72) / 0.65,
                                         flavour: w.flavour(SIMD2(x, z)))
                if let copy {
                    // None in the way of a lake's view.
                    if let views = forest?.views, views.share(SIMD2(x, z)) < 0.5 { continue }
                    s = copy.scale
                    if roadDist < RouteMap.halfWidth + 3.5 + 0.6 * copy.crown { continue }
                    if roadDist < 130, copy.crown > 2.5, scenes.blocks(SIMD2(x, z), margin: 0.6 * copy.crown) { continue }
                } else if kind == .bush, !blocky, let views = forest?.views, BankPlants.bush.height * s > views.tallest(SIMD2(x, z)) {
                    continue
                }
                let yaw = blocky ? Float(Int(r0 * 4) % 4) * .pi / 2 : r0 * 6.283 + r3 * 3
                let shade = 0.88 + r1 * 0.24
                // One of the map's own keeps its whole crown off the road and its verge (a bush's or a rock's too).
                if MapPlants.crowds(reaches[kind], scale: s, roadDist: roadDist, blocky: blocky) { continue }
                // A rock's as wide as it's scaled: a big one by the road would reach the roadside fence (hw + 2.6).
                if RaceZones.enabled, [.rock, .snowRock, .marsRock, .boulder, .marsBoulder].contains(kind), roadDist < RouteMap.halfWidth + 2.9 + s { continue }
                // Nor anything dense between a coast road and its sea.
                if !blocky, let seaViews, kind != .palm, kind != .fern, kind != .reed,
                   seaViews.hides(w, SIMD2(x, z), top: y + (kind == .bush ? BankPlants.bush.height * s : copy != nil ? 5 : s), roadDist: roadDist) { continue }
                // A quarter of a metre in, and Mars's bare rocks further on a slope, so their downhill side is in it too.
                // A bush leans with a bank, and goes further into it (`BankPlants`).
                let bank = kind == .bush && !blocky && plants?.kinds[kind] == nil
                    ? BankPlants.stand(tileGround.gradient(x, z), leans: BankPlants.bush.leans) : BankPlants.Stand()
                s *= bank.size
                let sink = blocky ? 0 : max(0.25 * min(s, 1), BankPlants.bush.height * s * bank.sink) + Outposts.rockSink(kind, scale: s, slope: slope)
                var t = bank.lean * simd_float4x4.place(.zero, yaw: yaw, scale: s)
                t.columns.3 = SIMD4(x, y - sink, z, 1)
                if out.footprints != nil, roadDist < RouteMap.halfWidth + 16 {
                    let r: Float = switch kind {
                    case .bush, .fern: 0.7 * s
                    case .reed, .haybale: 0.5 * s
                    case .rock, .snowRock, .marsRock, .boulder, .marsBoulder: 1.0 * s
                    default: copy?.tall != nil ? 0.4 : 0.3 * s
                    }
                    out.footprints!.append(.round(.terrain, "\(kind)", SIMD3(x, y - 0.3, z), radius: r, height: 3))
                }
                // Full detail beside the road; lighter models the further from any road a tree stands.
                let detail = ScatterTrees.detail(copy, roadDist: roadDist, lod: lod, config)
                let mesh: MeshData, sways: Bool
                var tint = SIMD3<Float>(repeating: shade)
                if let own = plants?.kinds[kind] {
                    // The map's own, or nothing of this kind.
                    guard let own else { continue }
                    mesh = own.mesh(detail)
                    sways = own.sways
                } else {
                    mesh = copy?.model?.mesh(detail) ?? scattered(kind, detail, lib)
                    sways = copy?.model?.sways ?? PropKit.sways(kind)
                    if !blocky {
                        let seed = Float(Noise.hash(Int32(ci), Int32(cj), h0 &+ 127) & 255) / 255
                        tint *= PropKit.vary(kind, &t, seed: seed)
                    }
                }
                if mesh.isEmpty { continue }
                // (On a hillside none whose shadow would be drawn out down it.)
                let quiet = lod == 0 && !blocky && w.city == nil && Hills.streaks(w, SIMD3(x, y, z), up: tileGround.gradient(x, z))
                if sways {
                    if quiet { out.quietFoliage.append(mesh, t, tint: tint, phase: r2 * 7.3) } else { out.foliage.append(mesh, t, tint: tint, phase: r2 * 7.3) }
                } else {
                    let from = out.props.vertexCount
                    out.props.append(mesh, t, tint: tint)
                    if !blocky, plants?.kinds[kind] == nil { Hills.bed(kind, biome, w, foot: y, from: from, in: &out.props) }
                }
            }
        }
        if let forest {
            // The scatter's own guards, for every layer: the roadside's scenes, the map's clearings, the race's band, lakes,
            // a city's walls and buildings, the roadside's set pieces, and nothing taller than a bush in a village.
            let galleried = !(RouteDressing.structures(w.design)?.galleries ?? []).isEmpty
            func keptClear(_ p: SIMD2<Float>, _ y: Float, _ roadDist: Float, _ wts: BiomeMix, _ tall: Bool, _ radius: Float, crowd: Bool, vine: Bool = false) -> Bool {
                // Nothing green in the snow: the woods and the meadows thin out below the line and stop at it.
                if y > w.snowline - 160, wts[Biome.mars.rawValue] < 0.3,
                   y > w.snowline - 60 - 100 * Noise.cell(Int32((p.x * 2).rounded(.down)), Int32((p.y * 2).rounded(.down)), w.seed &+ 0x5E0) { return true }
                if roadDist < 130, scenes.blocks(p, margin: 1.5) { return true }
                if placed.clears(p) || w.gridRiver?.holds(p, margin: radius) == true { return true }
                // Nor on the floor of an avalanche gallery, under its roof.
                if galleried, roadDist < RouteMap.halfWidth + 2, RoadsideTrees.inGallery(w, p) { return true }
                if crowd, roadDist < zones.maxReach + 2 + radius, zones.blocks(w, p, radius: max(radius, 0.8)) { return true }
                if let city = w.city, w.lakes.contains(p) || city.inLandmark(p, margin: radius) { return true }
                if landmarks.contains(where: { $0.contains(p, margin: radius + 0.5) }) { return true }
                if w.city == nil, let k = w.lakes.first(containing: p), k < w.lakeLevels.count, y < w.lakeLevels[k] + 0.4 { return true }
                // Nor in a city's buildings, nor reaching into one (a log, a rock).
                if RaceZones.enabled, let city = w.city, city.buildingsIndex.signedDistance(p, band: radius + 1) < radius { return true }
                // Nor out of a city's paving, past its parks' own edges.
                if let city = w.city, !city.greens.contains(p), !city.inParkland(p), !city.islands.contains(p) { return true }
                // Nor on a city's streets and paths: a wood in a park keeps its paths clear.
                if let city = w.city, let st = city.streets.nearest(p, within: 10), st.dist < st.halfWidth + 0.8 { return true }
                if let taken, roadDist < 60 + radius, taken.blocks(.round(.terrain, "tree", SIMD3(p.x, y, p.y), radius: max(radius, 0.6), height: 3)) { return true }
                if !roads.isEmpty, roadDist < 48, RouteDressing.inClearing(w, roads, p, reach: radius) { return true }
                if tall, roadDist > 20, Backstreets.blocks(w, p, margin: radius + 1) { return true }
                guard tall else { return false }
                if let seaViews, seaViews.hides(w, p, top: y + (vine ? Forests.vineTop : 5), roadDist: roadDist, rows: vine) { return true }
                if RoadsideTrees.keepsClear(w, p, roadDist: roadDist, wts) { return true }
                // Nor one whose boughs would reach into that ground.
                guard radius > 1.2 else { return false }
                return [SIMD2(radius, 0), SIMD2(-radius, 0), SIMD2(0, radius), SIMD2(0, -radius)].contains { d in
                    let g = w.ground(p.x + d.x, p.y + d.y)
                    return RoadsideTrees.keepsClear(w, p + d, roadDist: g.roadDist, g.weights)
                }
            }
            let guards: Forests.Guard = { keptClear($0, $1, $2, $3, $4, $5, crowd: true) }
            Forests.grow(forest, w, key, lod: lod, ground: tileGround, blocked: guards, into: &out)
            // And the meadows: grass and wild flowers on the open country's grass (Base/forests.json's `meadows`).
            // (The crowd's own ground too: they stand in the grass.)
            Forests.meadows(forest, w, key, lod: lod, ground: tileGround, blocked: { keptClear($0, $1, $2, $3, $4, $5, crowd: false) }, into: &out)
            // The farmland's hedgerows, the trees along its roads, and the stones on Mars.
            Forests.hedgerows(w, key, lod: lod, ground: tileGround, blocked: guards, into: &out)
            Forests.plantRows(w, key, lod: lod, ground: tileGround, blocked: guards, vines: { keptClear($0, $1, $2, $3, $4, $5, crowd: true, vine: true) }, into: &out)
            RoadsideTrees.plant(w, key, lod: lod, ground: tileGround, roads: roads, into: &out)
            Forests.stones(w, key, lod: lod, ground: tileGround, blocked: guards, into: &out)
            if let hills = Hills.book(w) {
                HillDrifts.grow(hills, w, key, lod: lod, ground: tileGround, plants: plants, blocked: guards, into: &out)
                HillFields.lay(hills, w, key, lod: lod, ground: tileGround, blocked: guards, into: &out)
                HillDrifts.scree(hills, w, key, lod: lod, ground: tileGround, plants: plants, blocked: guards, into: &out)
            }
        }
        if let started {
            let tris = [out.props, out.foliage, out.cover].map { $0.indices.count / 3 }
            print(String(format: "[perf] scatter %@ (%d, %d) level %d lod %d: %.1f ms, props %d foliage %d cover %d triangles", forest == nil ? "old" : "new",
                         key.i, key.j, key.level, lod, Date().timeIntervalSince(started) * 1000, tris[0], tris[1], tris[2]))
        }
    }

    /// Each kind in full as every level but Ultra has it (`PropKit.library`'s near mesh there).
    private static let plainKinds: [MeshData] = PropKit.Kind.allCases.map { k in
        PropKit.models[k].flatMap { ModelLibrary.model("base:" + $0.file, exactly: .near)?.merged } ?? MeshData()
    }
    private static func plain(_ k: PropKit.Kind) -> MeshData { plainKinds[k.rawValue] }

    /// One of Bikar's plants as the ground grows it. (There are hundreds: a heavy most detailed version is for the few copies
    /// nearest the riders.)
    static func scattered(_ kind: PropKit.Kind, _ detail: PropKit.Detail, _ lib: PropKit.Library) -> MeshData {
        detail == .near && lib.near[kind.rawValue].indices.count / 3 > ModelLibrary.manyMost ? plain(kind) : lib.mesh(kind, detail)
    }

    /// What a country grows at a spot, by its roll. `white`: whether the ground is the snow's own country, white at any height.
    static func pick(_ b: Biome, _ r: Float, y: Float, wl: Float, snowline: Float, slope: Float, flavour: TerrainWorld.Flavour? = nil,
                     palms: Bool = true, white: Bool = false) -> PropKit.Kind {
        switch b {
        case .coast:
            // Palms on the low ground near the water, and the coast's own scrub behind it: maquis, or pine and gorse.
            if y < wl + 5 { return r < 0.8 ? .palm : (r < 0.92 ? .bush : .cypress) }
            if palms, r < 0.45 { return .palm }
            let t = palms ? (r - 0.45) / 0.55 : r
            // (The roll gathers round its middle, so the shares aren't the lengths of the bands: about four plants in ten are
            // bushes, four olives, one a pine and one a cypress.)
            if flavour == .mediterranean { return t < 0.45 ? .bush : (t < 0.64 ? .olive : (t < 0.71 ? .pine : (t < 0.88 ? .cypress : .rock))) }
            return t < 0.48 ? .bush : (t < 0.84 ? .pine : .rock)
        case .village:
            switch flavour {
            case .mediterranean:
                if r < 0.22 { return .olive }
                if r < 0.36 { return .cypress }
                if r < 0.56 { return .oak }
                if r < 0.64 { return .poplar }
                if r < 0.86 { return .bush }
                return slope < 0.12 ? .haybale : .bush
            case .alpine:
                if r < 0.3 { return .fir }
                if r < 0.5 { return .pine }
                if r < 0.68 { return .oak }
                if r < 0.78 { return .birch }
                if r < 0.9 { return .bush }
                return slope < 0.12 ? .haybale : .rock
            default:
                if r < 0.42 { return .oak }
                if r < 0.54 { return .autumn }
                if r < 0.66 { return .birch }
                if r < 0.86 { return .bush }
                return slope < 0.12 ? .haybale : .bush
            }
        case .forest:
            // Willows at the water, ferns under the trees, a deer in the odd clearing.
            if y < wl + 2.5, r < 0.5 { return .willow }
            if r < 0.3 { return .pine }
            if r < 0.46 { return .fir }
            if r < 0.6 { return .oak }
            if r < 0.68 { return .birch }
            if r < 0.76 { return .autumn }
            if r < 0.94 { return .fern }
            if r < 0.975 { return .bush }
            return r < 0.985 ? .deer : .rock
        case .desert:
            if r < 0.45 { return .cactus }
            if r < 0.7 { return .rock }
            if r < 0.8 { return .boulder }
            return .deadTree
        case .alpine:
            if y > snowline - 40 { return .snowRock }
            if r < 0.8 { return r / 0.8 < PlantCountry.snowy(y, snowline: snowline) ? .pineSnow : (r < 0.36 ? .fir : .pine) }
            return r < 0.92 ? .rock : .boulder
        case .snow:
            if !white, r < 0.82, r / 0.82 >= PlantCountry.snowy(y, snowline: snowline) { return r < 0.4 ? .fir : .pine }
            return r < 0.82 ? .pineSnow : .snowRock
        case .city:
            return r < 0.6 ? .oak : .bush
        case .grid:
            return .rock
        case .mars:
            return r < 0.7 ? .marsRock : .marsBoulder
        }
    }
}

/// A map's own plants (theme.json's `plants`, AGENTS.md): the models that grow in place of Bikar's trees, plants and
/// rocks wherever the ground's scatter (`TileBuilder.scatter`) puts one of a kind, or nothing there. Read once a world.
enum MapPlants {
    struct Plant: Sendable {
        let near: MeshData
        let far: MeshData
        let distant: MeshData
        let sways: Bool

        func mesh(_ d: PropKit.Detail) -> MeshData {
            switch d {
            case .near: near
            case .far: far
            case .distant: distant
            }
        }
    }

    /// Each kind the map changes: its own model, or nil for nothing there. A kind it leaves out isn't in it.
    struct Kit: Sendable {
        var kinds: [PropKit.Kind: Plant?] = [:]
    }

    private static let cache = LockedBox<(key: String, kit: Kit?)?>(nil)

    /// The world's map's plants; nil when it changes none.
    static func kit(_ w: WorldModel) -> Kit? {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.kit }
        let made = make(w.design)
        cache.withLock { $0 = (w.key, made) }
        return made
    }

    private static func make(_ design: RouteDesign) -> Kit? {
        guard let plants = design.theme?.plants, !plants.isEmpty else { return nil }
        let library = MapPlacements.library(design)
        var kit = Kit()
        for kind in PropKit.Kind.allCases {
            guard let file = PropKit.models[kind]?.file, let choice = plants[file] else { continue }
            // "none", or a model that isn't there (the check says so): nothing of this kind grows.
            guard let name = choice, let library, let model = ModelLibrary.many(library + ":" + name) else {
                if choice != nil { print("[plants] \(file): no model “\(choice ?? "")” in the map") }
                kit.kinds[kind] = .some(nil)
                continue
            }
            let ref = library + ":" + name
            let near = model.merged
            let far = ModelLibrary.model(ref, .far)?.merged ?? near
            kit.kinds[kind] = .some(Plant(near: near, far: far, distant: ModelLibrary.model(ref, .distant)?.merged ?? far, sways: model.sways))
        }
        return kit
    }
}

/// Keeps the ground around the camera built: detailed nearby, coarser with distance, more ahead than
/// behind. Tiles build on background threads and swap in when ready, so the ride never stalls.
@MainActor
final class TerrainStreamer: ViewReach {
    let root = SCNNode()
    private let world: WorldModel
    private let mats: WorldMaterials
    private struct Tile { var lod: Int; var node: SCNNode }
    /// The newest build of each wanted tile (possibly still uploading).
    private var tiles: [TileKey: Tile] = [:]
    /// What's actually in the scene for each tile.
    private var shown: [TileKey: Tile] = [:]
    /// The last tiles taken off the screen, newest last: a hairpin turns the camera round and back, and what it turns to
    /// was built a moment ago.
    private var kept: [(key: TileKey, tile: Tile)] = []
    private static let keepsTiles = MapMemory.tight ? 6 : 20
    /// How much further out ground keeps its detail than it gains it, and how far ground behind the camera counts as
    /// meanwhile (`plan`): less on a device with little memory, which has room for fewer tiles.
    private static let hold: (slack: Float, behind: Float) = MapMemory.tight ? (1.1, 1.4) : (1.25, 1.25)
    /// Tiles no longer wanted, kept on screen (since when) until the tiles replacing them are showing, so changing
    /// detail never opens a hole in the ground.
    private var retiring: [TileKey: Double] = [:]
    private var inFlight: [TileKey: Int] = [:]
    private var queue: [(key: TileKey, lod: Int)] = []
    private var ready: [TileBuilder.Output] = []
    /// What's built and waiting to go into the scene (key → detail), so it isn't asked for again meanwhile. Without
    /// this, every replan would queue a second build of each tile still waiting, the waiting list would fill with
    /// duplicates, and new ground would fall further and further behind the rider.
    private var readyKeys: [TileKey: Int] = [:]
    /// The view, for uploading a tile's geometry to the GPU before it's shown.
    weak var view: SCNView?
    private var lastPlan: Double = 0
    /// Where the camera was at the last update (on the ground's plane).
    private var lastCamera = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
    private var wanted: [TileKey: Int] = [:]

    /// Tiles built at once: all but two cores (the render and main threads keep theirs), between 2 and 8. An older
    /// iPhone builds four at a time; a Mac or a Pro iPad eight, so coming out of a tunnel onto new ground fills in fast.
    static let maxJobs = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount - 2))
    /// Many cores (a Mac, a Pro iPad): every tile builds at the ride's own priority, not just the urgent ones.
    static let roomy = ProcessInfo.processInfo.activeProcessorCount >= 10
    /// How far below its replacements old ground is kept while they build, so the two never fight for the same pixels.
    private static let retiredDrop: Float = 0.35
    private var ranges: [Float]
    /// The graphics level's own rings, and the shorter view's (`ViewReach`): the same but for the furthest, drawn in, so
    /// nothing nearer is built again.
    private let ownRanges: [Float]
    func setReach(_ share: Float) {
        ranges = ownRanges.map { min($0, (ownRanges.last ?? $0) * share) }
        horizon.setReach(share)
    }
    private let propsUpTo: Int
    private let coverDistance: Float
    /// Whether the ground's photographs draw the country roads' verges (`GroundPhotos.Installed.verges`).
    private let verges: Bool
    private var horizon: TerrainHorizon

    /// The graphics level sets how far each detail ring reaches and how far out tiles get trees and rocks.
    init(world: WorldModel, materials: WorldMaterials, graphics: GraphicsProfile = GraphicsProfile(.spectacular)) {
        self.world = world
        self.mats = materials
        ranges = graphics.terrainRanges
        ownRanges = graphics.terrainRanges
        propsUpTo = graphics.terrainPropsUpTo
        coverDistance = min(Forests.coverDistance, graphics.coverReach.y)
        horizon = TerrainHorizon(world: world, graphics: graphics)
        // The forests this ride grows (Settings' switch, and how thick their ground layer is at this graphics level).
        Forests.configure(graphics)
        // And how much of what the map places it has room for.
        MapPlacements.configure(graphics)
        VergeLook.configure(graphics)
        Hills.configure(graphics)
        SeaChart.install(world, on: materials.water)
        Self.blockSides(world, materials)
        GroundLayers.install(world, materials)
        verges = GroundPhotos.install(world, materials, level: graphics.groundPhotos)?.verges ?? false
        RoadPictures.install(on: materials, level: graphics.roadPictures)
    }

    /// The sides of the ground's blocks (theme.json's `ground.blocks`): their own texture, or the ground's on its side, a
    /// copy every `sideTile` metres (a step's height, by default); none on smooth ground.
    private static func blockSides(_ w: WorldModel, _ mats: WorldMaterials) {
        let design = w.design
        guard w.blocks != nil, let theme = design.theme, let b = theme.ground.blocks, let library = MapPlacements.library(design) else {
            mats.setGroundSide(nil, tile: 1, pixelArt: false)
            mats.setBlockKinds([], pixelArt: false)
            return
        }
        if let name = b.side ?? theme.ground.texture {
            mats.setGroundSide(MapTextures.image(library, name, ground: true), tile: Float(b.sideTile ?? b.stepHeight), pixelArt: theme.pixelArt)
        } else {
            mats.setGroundSide(nil, tile: 1, pixelArt: false)
        }
        // The kinds of block (stone, sand, snow), in that order: their textures, a copy a block unless they say.
        let kinds = [b.stone, b.sand, b.snow].map { k -> (top: CGImage?, side: CGImage?, tile: Float) in
            guard let k else { return (nil, nil, 1) }
            return (MapTextures.image(library, k.top, ground: true), k.side.flatMap { MapTextures.image(library, $0, ground: true) },
                    Float(k.tile ?? b.size))
        }
        mats.setBlockKinds(kinds, pixelArt: theme.pixelArt)
    }

    /// Which tiles to show, at what detail. Near the camera: 192 m tiles at full detail. Further out the
    /// tiles double in size at each step, so the far country costs a handful of nodes, not hundreds.
    /// Tiles nest exactly (a big tile replaces its four children), so there are no gaps or overlaps.
    ///
    /// `was`: the last plan. A tile steps down to less detail (or goes) only `slack` times further out than it steps up,
    /// and one that's only behind the camera for now counts as `behind` times as far, not 1.7: so a camera that swings
    /// about, or turns back at a hairpin, doesn't have the same ground built again and again.
    static func plan(camera: SIMD3<Float>, forward: SIMD3<Float>, ranges: [Float], was: [TileKey: Int] = [:], limit: Float = .infinity) -> [TileKey: Int] {
        let cam = SIMD2(camera.x, camera.z)
        var fwd = SIMD2(forward.x, forward.z)
        fwd = simd_length(fwd) > 1e-4 ? simd_normalize(fwd) : SIMD2(0, -1)
        // Behind the camera, tiles count as further away than they are.
        func effective(_ key: TileKey, behind: Float = 1.7) -> Float {
            let d = key.distance(to: cam)
            let to = key.centre - cam
            if simd_length(to) > 1, simd_dot(simd_normalize(to), fwd) < -0.3, d > 250 { return d * behind }
            return d
        }
        let (slack, behind) = hold
        /// Whether a big tile takes over from the finer ones: further out than `from`, and further still unless it's there
        /// already.
        func takesOver(_ key: TileKey, _ from: Float) -> Bool {
            was.isEmpty || was[key] != nil ? effective(key) >= from : effective(key, behind: behind) >= from * slack
        }
        /// Whether a tile is near enough for detail that reaches `to`, further out if it `has` it already.
        func within(_ key: TileKey, _ to: Float, has: Bool) -> Bool {
            has ? effective(key, behind: behind) < to * slack : effective(key) < to
        }
        var out: [TileKey: Int] = [:]
        // Levels 2 and 3 use tiles two and four times the size.
        let levels: [(lod: Int, level: Int8, from: Float, to: Float)] = [(3, 2, ranges[2], ranges[3]), (2, 1, ranges[1], ranges[3])]
        var covered = Set<TileKey>()
        for (lod, level, from, to) in levels {
            let size = TileBuilder.size * Float(1 << Int(level))
            let reach = Int32(ceil(ranges.last! * slack / size)) + 1
            let ci = Int32((cam.x / size).rounded(.down)), cj = Int32((cam.y / size).rounded(.down))
            for j in (cj - reach)...(cj + reach) {
                for i in (ci - reach)...(ci + reach) {
                    let key = TileKey(i: i, j: j, level: level)
                    if level < 2, covered.contains(key.parent) { continue }
                    guard takesOver(key, from), within(key, to, has: was[key] != nil), effective(key) < limit else { continue }
                    out[key] = lod
                    covered.insert(key)
                }
            }
        }
        let size = TileBuilder.size
        let reach = Int32(ceil(ranges[1] * slack / size)) + 2
        let ci = Int32((cam.x / size).rounded(.down)), cj = Int32((cam.y / size).rounded(.down))
        for j in (cj - reach)...(cj + reach) {
            for i in (ci - reach)...(ci + reach) {
                let key = TileKey(i: i, j: j, level: 0)
                if covered.contains(key.parent) || covered.contains(key.parent.parent) { continue }
                guard within(key, ranges[3], has: was[key] != nil), effective(key) < limit else { continue }
                out[key] = within(key, ranges[0], has: was[key] == 0) ? 0 : 1
            }
        }
        return out
    }

    /// Builds everything within about a kilometre before the ride appears.
    func preload(camera: SIMD3<Float>, forward: SIMD3<Float>) async {
        let jobs = Self.plan(camera: camera, forward: forward, ranges: ranges, limit: 1300)
        let world = self.world
        let outs = await withTaskGroup(of: TileBuilder.Output.self) { group in
            for (key, lod) in jobs {
                let props = lod <= propsUpTo, verges = self.verges
                group.addTask { TileBuilder.build(world, key, lod: lod, props: props, verges: verges) }
            }
            var all: [TileBuilder.Output] = []
            for await o in group { all.append(o) }
            return all
        }
        for o in outs { install(o) }
    }

    func update(camera: SIMD3<Float>, forward: SIMD3<Float>, now: Double) {
        lastCamera = SIMD2(camera.x, camera.z)
        if now - lastPlan > 0.4 {
            lastPlan = now
            wanted = horizon.plan(camera: camera, forward: forward, ranges: ranges, was: wanted)
            for key in tiles.keys where wanted[key] == nil {
                tiles[key] = nil
                if let old = shown[key], retiring[key] == nil {
                    retiring[key] = now
                    old.node.simdPosition.y = -Self.retiredDrop
                }
            }
            for key in wanted.keys where retiring[key] != nil {
                retiring[key] = nil
                shown[key]?.node.simdPosition.y = 0
                // It's still built: not to be built again as if it were missing.
                if tiles[key] == nil { tiles[key] = shown[key] }
            }
            // What was taken off a moment ago goes back as it was.
            for (key, lod) in wanted where tiles[key]?.lod != lod {
                guard let i = kept.lastIndex(where: { $0.key == key && $0.tile.lod == lod }) else { continue }
                let tile = kept.remove(at: i).tile
                tiles[key] = tile
                show(key, tile)
            }
            retire(now: now)
            let cam = SIMD2(camera.x, camera.z)
            // The forests' grass and flowers on the tiles round the camera only.
            for (key, tile) in shown { tile.node.childNode(withName: Forests.coverNode, recursively: false)?.isHidden = key.distance(to: cam) > coverDistance }
            queue = wanted.compactMap { key, lod -> (TileKey, Int, Float)? in
                if tiles[key]?.lod == lod || inFlight[key] == lod || readyKeys[key] == lod { return nil }
                // Missing tiles first, then nearer ones.
                let missing: Float = tiles[key] == nil ? 0 : 5000
                return (key, lod, simd_distance(key.centre, cam) + missing)
            }
            .sorted { $0.2 < $1.2 }
            .map { (key: $0.0, lod: $0.1) }
        }
        // A few tiles go into the scene each frame (installing is cheap: the geometry was built off the main thread and
        // uploads on SceneKit's own queue), more when a lot of new ground is waiting.
        var budget = ready.count > 12 ? 6 : 2
        while budget > 0, !ready.isEmpty {
            install(ready.removeFirst())
            budget -= 1
        }
        pump()
    }

    private func pump() {
        while inFlight.count < Self.maxJobs, !queue.isEmpty {
            let job = queue.removeFirst()
            if inFlight[job.key] != nil || readyKeys[job.key] == job.lod { continue }
            inFlight[job.key] = job.lod
            let world = self.world
            let props = job.lod <= propsUpTo, verges = self.verges
            // Below the render and main threads (older phones have two fast cores), except a missing tile near the
            // rider: fresh ground after a tunnel, a fork or a fast descent.
            let urgent = (job.lod <= 1 && tiles[job.key] == nil) || Self.roomy
            Task.detached(priority: urgent ? .userInitiated : .utility) { [weak self] in
                let out = TileBuilder.build(world, job.key, lod: job.lod, props: props, verges: verges)
                await self?.enqueue(out)
            }
        }
    }

    private func enqueue(_ out: TileBuilder.Output) {
        inFlight[out.key] = nil
        // A newer build of the same tile replaces one still waiting.
        ready.removeAll { $0.key == out.key }
        ready.append(out)
        readyKeys[out.key] = out.lod
    }

    private func install(_ out: TileBuilder.Output) {
        inFlight[out.key] = nil
        if readyKeys[out.key] == out.lod { readyKeys[out.key] = nil }
        if !wanted.isEmpty, wanted[out.key] == nil { return }
        let node = SCNNode()
        if let g = out.groundGeo { node.addChildNode(g.node(mats.terrain)) }
        // Only the ring round the rider is ever within the shadows' reach.
        for plants in [out.propsGeo?.node(mats.props, shadow: out.lod == 0), out.foliageGeo?.node(mats.animated, shadow: out.lod == 0),
                       out.quietPropsGeo?.node(mats.props, shadow: false), out.quietFoliageGeo?.node(mats.animated, shadow: false)] {
            guard let plants else { continue }
            plants.name = Self.plantsNode
            node.addChildNode(plants)
        }
        if out.coverGeo != nil || out.contactGeo != nil {
            // Grass and flowers, shown only on the tiles near the camera (`update`): further off they're under a pixel.
            // They throw the sun's shadows as the trees do, and stand in a shade of their own at their feet.
            let cover = out.coverGeo.map { $0.node(mats.animated, shadow: out.lod == 0) } ?? SCNNode()
            if let s = out.contactGeo { cover.addChildNode(s.node(Forests.contactMaterial)) }
            cover.name = Forests.coverNode
            cover.isHidden = true
            node.addChildNode(cover)
        }
        let tile = Tile(lod: out.lod, node: node)
        tiles[out.key] = tile
        guard let view else {
            show(out.key, tile)
            return
        }
        // Upload buffers off the main thread, then swap the tile in: no hitch on first sight.
        let box = NodeBox(node: node)
        view.prepareKeepingAlive([node]) { [weak self] _ in
            Task { @MainActor in
                // Superseded by a newer build, or no longer wanted: never shown (what's on screen stays until replaced).
                guard let self, self.tiles[out.key]?.node === box.node else { return }
                self.show(out.key, Tile(lod: out.lod, node: box.node))
            }
        }
    }

    private func show(_ key: TileKey, _ tile: Tile) {
        let node = tile.node
        if let old = shown[key], old.node !== node {
            // Where the ground out there had none, its trees come up over a second and a half, or a whole wood would be
            // there from one frame to the next.
            if old.lod > propsUpTo, tile.lod <= propsUpTo { grow(node) }
            take(key, old)
        }
        node.simdPosition.y = 0
        node.childNode(withName: Forests.coverNode, recursively: false)?.isHidden = key.distance(to: lastCamera) > coverDistance
        root.addChildNode(node)
        shown[key] = tile
        retire(now: ProcessInfo.processInfo.systemUptime)
    }

    /// How far under the ground a tile's trees start (metres), and the seconds they take.
    private static let rise = (from: Float(14), over: 1.5)
    private func grow(_ tile: SCNNode) {
        let up = SCNAction.move(to: SCNVector3Zero, duration: Self.rise.over)
        up.timingMode = .easeOut
        for n in tile.childNodes where n.name == Self.plantsNode {
            n.simdPosition.y = -Self.rise.from
            n.runAction(up)
        }
    }
    private static let plantsNode = "#plants"

    /// Takes a tile off the screen, and keeps it a while.
    private func take(_ key: TileKey, _ tile: Tile) {
        tile.node.removeFromParentNode()
        kept.removeAll { $0.key == key && $0.tile.lod == tile.lod }
        kept.append((key, tile))
        if kept.count > Self.keepsTiles { kept.removeFirst(kept.count - Self.keepsTiles) }
    }

    /// Takes away retired tiles once every wanted tile over the same ground is showing. Until then the old ground
    /// stays (a little lower): coarser ground for a few seconds is far better than a hole through to the sea, and where
    /// a lot of new ground is needed at once (out of the warp tunnel onto Mars) it can take longer than that. The long
    /// timeout only catches ground that nothing will replace.
    private func retire(now: Double) {
        for (key, since) in retiring {
            let covered = wanted.keys.allSatisfy { !$0.overlaps(key) || shown[$0] != nil }
            guard covered || now - since > 45 else { continue }
            if let old = shown[key] { take(key, old) }
            shown[key] = nil
            retiring[key] = nil
        }
    }

    var tileCount: Int { shown.count }
    /// For `-bikar-perf`: tiles waiting to build, building, built and waiting to go in, and old ones kept until
    /// their replacements show.
    var backlog: String { "queued \(queue.count) building \(inFlight.count) ready \(ready.count) kept \(retiring.count)" }
}
