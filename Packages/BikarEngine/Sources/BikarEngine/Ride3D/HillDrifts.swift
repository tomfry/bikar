import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// How the hills are dressed (Base/hills.json, `HillBook`): the ledges on their ground (`HillLedges`), the patches of their
/// grass, and the drifts of scrub and stones on them (`HillDrifts`). On a map's own smooth ground only: not on blocks, nor
/// under a map's own ground picture, which are its look.
enum Hills {
    private static let base: HillBook? = {
        guard let url = Bundle.main.url(forResource: "hills", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "hills", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        do { return try HillBook.read(data) } catch {
            print("[hills] \(HillBook.fileName): \(error)")
            return nil
        }
    }()

    static func book(_ w: WorldModel) -> HillBook? { w.blocks == nil && !w.groundTextured ? base : nil }

    private static let current = LockedBox<(coarser: Int?, drifts: Float)>((0, 1))
    /// A test's own level, in place of the ride's.
    @TaskLocal static var forced: (coarser: Int?, drifts: Float)?
    static var level: (coarser: Int?, drifts: Float) { forced ?? current.withLock { $0 } }

    /// The graphics level of the ride whose ground is about to be built (`TerrainStreamer`).
    static func configure(_ g: GraphicsProfile) {
        let h = g.hills
        current.withLock { $0 = h }
    }

    /// How scrubby a spot is, −1 (dry, open) to 1 (thick): the same for the patches of grass and the drifts that stand in them.
    static func scrub(_ p: SIMD2<Float>, size: Float, seed: UInt32) -> Float {
        min(max(Noise.fbm(p.x / size, p.y / size, seed &+ 0x4D1F, octaves: 2) * 4.2, -1), 1)
    }

    /// What a spot's own colour is multiplied by: 1 but on a hillside's open grass.
    static func tone(_ book: HillBook.Patches, _ w: WorldModel, _ p: SIMD2<Float>, _ g: WorldModel.Ground, slope: Float, surface: SIMD2<Float>, footprint: Float, dip: Float = 0) -> SIMD3<Float> {
        // (Grass: neither soil, sand and snow, nor paving and a wood's floor.)
        let grass = (1 - sstep(0.1, 0.4, abs(surface.x))) * (1 - sstep(0.1, 0.5, abs(surface.y)))
        guard grass > 0.01 else { return .one }
        let rise = sstep(book.slope.lowerBound, book.slope.upperBound, slope)
        var out = SIMD3<Float>.one
        if let b = book.broad {
            let k = grass * (b.level + (1 - b.level) * rise) * (1 - sstep(0.4, 0.8, footprint / b.size))
            if k > 0.01 {
                // One green or another, with a soft ragged edge between.
                let n = Noise.fbm(p.x / b.size, p.y / b.size, w.seed &+ 0x4D30, octaves: 3)
                let t = min(max(0.5 + n * 1.5, 0), 0.9999) * Float(b.tones.count - 1), i = Int(t)
                let tone = mix3(b.tones[i], b.tones[i + 1], sstep(0.32, 0.68, t - Float(i)))
                out = .one + (tone - .one) * k
                out *= .one + (b.hollow - .one) * (k * dip)
            }
        }
        let k = grass * rise * (1 - sstep(0.4, 0.8, footprint / book.size))
        guard k > 0.01 else { return out }
        let s = scrub(p, size: book.size, seed: w.seed)
        return out * (.one + ((s > 0 ? book.scrub : book.dry) - .one) * (abs(s) * k))
    }

    /// How far a spot lies in a hollow (0–1): `around` the mean height `apart` metres off either way, `h` its own.
    static func dip(_ around: Float, _ h: Float, apart: Float) -> Float {
        // (By how the ground bends, so it's the same however far apart the heights are read.)
        sstep(0.08, 0.7, (around - h) * 36 / (apart * apart))
    }

    /// A cliff stepped in beds by its own vertices, for the graphics level that has no triangles for ledges: flat where a bed's
    /// top is and steeper between, in the same mesh, so it costs nothing a frame. Only what's drawn:
    /// `WorldModel.ground` knows nothing of it.
    struct Steps {
        var book: HillBook.Ledges
        var seed: UInt32

        /// How far a vertex moves up, what its slope is multiplied by, and its colour.
        func step(_ p: SIMD2<Float>, h: Float, fall: Float, slope: Float, roadDist: Float, footprint: Float) -> (lift: Float, turn: Float, shade: Float)? {
            guard slope > 0.2, roadDist > book.clear else { return nil }
            let bed = book.bed * 1.5
            // Less of it where the vertices are too far apart to draw a bed.
            let gather = 0.45 + 0.55 * sstep(-0.2, 0.15, Noise.fbm(p.x / 110, p.y / 110, seed &+ 7410, octaves: 2))
            let k = gather * sstep(0.2, 0.34, slope) * sstep(book.clear, book.clear * 2, roadDist) * (1 - sstep(0.45, 1.2, footprint * fall * 0.5 / bed))
            guard k > 0.02 else { return nil }
            let u = (h - p.x * 0.021 + p.y * 0.034) / bed + Noise.fbm(p.x / 70, p.y / 70, seed &+ 7414, octaves: 2) * 1.2
            let f = u - u.rounded(.down), flat: Float = 0.32, tread: Float = 0.2, riser = (1 - flat * tread) / (1 - flat)
            let on = f < flat
            let lift = bed * ((on ? f * tread : flat * tread + (f - flat) * riser) - f)
            let foot = on ? 0 : 1 - sstep(flat, flat + 0.3, f)
            let shade = on ? book.shade.upperBound : 1 - (1 - book.under) * 0.55 * foot
            return (lift * k * 0.8, 1 + ((on ? tread : riser) - 1) * k, 1 + (shade - 1) * k)
        }
    }

    /// Whether a shadow thrown from `p` would be drawn out into streaks: the sun only grazes the slope there, or goes down
    /// behind it, and the shadow (the ground itself throws none) comes out on the hill's far side.
    static func streaks(_ w: WorldModel, _ p: SIMD3<Float>, up: SIMD2<Float>) -> Bool {
        let sun = w.atmosphere.sunDir
        // (Against what level ground has of it: a low sun's long shadows on the flat are its own.)
        if simd_dot(simd_normalize(SIMD3(-up.x, 1, -up.y)), sun) < min(0.3, sun.y * 0.7) { return true }
        // On a slope, the shadow of something two metres tall, or of a tree's top, is as good as endless at over twice its
        // length on the flat.
        if simd_length_squared(up) > 0.0225 {
            for tall: Float in [2, 9] {
                let limit = 2.2 * tall / max(sun.y, 0.05)
                var lands = false
                for i in 1...4 where !lands {
                    let q = p + SIMD3(0, tall, 0) - sun * (limit * Float(i) / 4)
                    lands = q.y <= w.ground(q.x, q.z).h
                }
                if !lands { return true }
            }
        }
        var under = false
        for t: Float in [12, 24, 40, 60, 90, 130] {
            let q = p + SIMD3(0, 1, 0) - sun * t, over = q.y - w.ground(q.x, q.z).h, below = over < (under ? 0 : -1.5)
            // Out behind the hill, or clear over ground that falls away as steeply as the light does.
            if under && !below || over > 1.5 { return true }
            under = below
        }
        return false
    }

    /// Settles a rock just added to a mesh (its vertices from `from` on) into its country: the country's own stone, with its
    /// ground blown over the foot (Base/hills.json's `stones`).
    static func bed(_ kind: PropKit.Kind, _ biome: Biome, _ w: WorldModel, foot: Float, from: Int, in m: inout MeshData) {
        guard kind == .rock || kind == .boulder, let look = book(w)?.stones["\(biome)"] else { return }
        let sand = w.country.desertSand.at(0.5)
        for v in from..<m.vertexCount {
            let c = m.colors[v], own = SIMD3(c.x, c.y, c.z) * look.tint
            let k = look.dust * (1 - sstep(0.05, 0.8, m.positions[v].y - foot))
            let to = own + (sand - own) * k
            m.colors[v] = SIMD4(to.x, to.y, to.z, c.w)
        }
    }

    /// Lays a tile's ledges into its ground.
    static func ledges(_ book: HillBook.Ledges, _ w: WorldModel, _ key: TileKey, sp: Float, lod: Int, coarser: Int, bare: Bool, ground g: Forests.TileGround, into mesh: inout MeshData) -> [SIMD3<Float>] {
        // Nothing to stand one on: most of the country, told from the slopes already worked out.
        guard lod + coarser < book.least.count, let from = book.share.first?.x, g.slopes.contains(where: { $0 > from }) else { return [] }
        let sun = w.atmosphere.sunDir, flat = SIMD2(sun.x, sun.z), long = max(simd_length(flat), 0.02), to = flat / long, rise = sun.y / long
        let wl = w.waterLevel ?? -100_000, n = g.n
        // (The verge the nearest ring's ground carries (`GroundPhotos.packed`): none of it reaches a ledge.)
        let road = bare ? GroundPhotos.packed(nil) : 1
        // Off the roads (further where they're only roughly known), and off everything that keeps the trees off it.
        let clear = book.clear + (lod > 1 ? sp : 0), scenes = RoadsideScenes.plan(w), placed = MapPlacements.plan(w)
        let roads = RaceZones.enabled && w.land != nil ? RouteDressing.roads(w) : []
        func nearest(_ p: SIMD2<Float>) -> Int {
            let i = min(max(Int(((p.x - g.x0) / sp).rounded()), 0), n), j = min(max(Int(((p.y - g.z0) / sp).rounded()), 0), n)
            return j * (n + 1) + i
        }
        return HillLedges.lay(book, lo: key.origin, size: key.size, sp: sp, lod: lod + coarser, seed: w.seed, on: .init(
            surface: { g.surface($0.x, $0.y) },
            slope: { g.slopes[nearest($0)] },
            open: { p, y in
                let at = g.inner[nearest(p)], road = min(g.roadDist(p.x, p.y), at.roadDist + sp)
                guard road > mix(clear, min(book.near + (lod > 1 ? sp : 0), clear), sstep(0.42, 0.58, g.slopes[nearest(p)])), y > wl + 2, at.weights[Biome.city.rawValue] + at.weights[Biome.grid.rawValue] < 0.3 else { return false }
                if placed.clears(p) || w.lakes.first(containing: p) != nil || RoadsideTrees.keepsClear(w, p, roadDist: road, at.weights) { return false }
                if road < 48, !roads.isEmpty, RouteDressing.inClearing(w, roads, p, reach: 6) { return false }
                return road > 130 || !scenes.blocks(p, margin: 8)
            },
            room: { p in g.roadDist(p.x, p.y) - book.near },
            look: { p, slope in
                let at = g.inner[nearest(p)], look = w.groundLook(at, x: p.x, z: p.y, slope: slope, footprint: sp)
                return (look.colour / road, w.marked(look.surface, at))
            },
            sun: { p in
                var vis: Float = 1
                for m: Float in [22, 45, 90, 180, 360, 700] {
                    let blocked = (w.ground(p.x + to.x * m, p.z + to.y * m).h - p.y) / m - rise
                    if blocked > 0 { vis = min(vis, 1 - sstep(0, 0.07 + m * 0.0001, blocked)) }
                    if vis < 0.02 { break }
                }
                return vis
            }), alpha: road, into: &mesh)
    }
}

/// Drifts of scrub and stones on the open hillsides (Base/hills.json's `drifts`): a few big things, more of a middle size
/// and many small, gathered in the hollows and the scrubby patches of the grass, where the scatter's own stand one by one.
/// They go into the tile's own meshes with the rest of what grows there, in their light far versions but right by the road.
enum HillDrifts {
    private static let kinds: [String: PropKit.Kind] = Dictionary(uniqueKeysWithValues: PropKit.models.map { ("base:" + $0.value.file, $0.key) })

    /// The country a spot is most in.
    private static func country(_ wts: BiomeMix) -> Biome {
        var biome = Biome.village
        for b in 0..<Biome.count where wts[b] > wts[biome.rawValue] { biome = Biome(rawValue: b)! }
        return biome
    }

    /// Scrub on the ledges themselves (`HillLedges.lay`'s stands): on about half of them, whatever small thing grows there.
    static func crown(_ stands: [SIMD3<Float>], _ book: HillBook, _ w: WorldModel, lod: Int, into out: inout TileBuilder.Output) {
        let thick = Hills.level.drifts, plants = MapPlants.kit(w)
        guard thick > 0, let last = book.drifts.sizes.last, plants?.kinds[.bush] == nil else { return }
        let mesh = TileBuilder.scattered(.bush, .far, PropKit.library)
        for p in stands {
            let h = Noise.hash(Int32(p.x), Int32(p.z), w.seed &+ 0x4D22), seed = Float(h & 0xFFFF) / 65536, r = Float(h >> 16) / 65536
            guard r < 0.55 * thick, let of = last.of["\(country(w.ground(p.x, p.z).weights))"] ?? last.of["other"], of.contains("base:bush") else { continue }
            var t = simd_float4x4.place(p - SIMD3(0, 0.25, 0), yaw: seed * 2 * .pi, scale: 0.7 + 1.1 * seed)
            let tint = SIMD3<Float>(repeating: 0.86 + 0.24 * seed) * PropKit.vary(.bush, &t, seed: seed)
            // (A few leaves high up: they throw no shadow, or a row of them would comb the hill below.)
            if lod == 0 { out.quietFoliage.append(mesh, t, tint: tint, phase: seed * 7.3) } else { out.foliage.append(mesh, t, tint: tint, phase: seed * 7.3) }
        }
    }

    /// The stones at the foot of a sheer bank by a road, where its rock comes down to the turf: most right under it, the
    /// smallest furthest out.
    static func scree(_ book: HillBook, _ w: WorldModel, _ key: TileKey, lod: Int, ground g: Forests.TileGround, plants: MapPlants.Kit?,
                      blocked: Forests.Guard, into out: inout TileBuilder.Output) {
        let thick = Hills.level.drifts
        guard thick > 0, lod == 0, let d = book.drifts.scree, g.fine != nil else { return }
        let lo = key.origin, hi = lo + SIMD2(repeating: key.size), hw = RouteMap.halfWidth
        for j in Int32((lo.y / d.cell).rounded(.down))...Int32((hi.y / d.cell).rounded(.down)) {
            for i in Int32((lo.x / d.cell).rounded(.down))...Int32((hi.x / d.cell).rounded(.down)) {
                let h = Noise.hash(i, j, w.seed &+ 0x4D23)
                func dice(_ k: Int32) -> Float { Float(Noise.hash(Int32(bitPattern: h), k, w.seed) & 0xFFFF) / 65536 }
                guard dice(1) < d.share * thick else { continue }
                let p = SIMD2(Float(i) + dice(2), Float(j) + dice(3)) * d.cell
                guard p.x > lo.x + 3, p.x < hi.x - 3, p.y > lo.y + 3, p.y < hi.y - 3 else { continue }
                // Only in the cells cut fine, where the drawn foot is the ground's own.
                guard g.roadDist(p.x, p.y) > hw + d.beyond, let y = g.fine?.surface(p.x, p.y) else { continue }
                // Up the bank from here, and how near it stands.
                let e: Float = 3
                let up = SIMD2(g.surface(p.x + e, p.y) - g.surface(p.x - e, p.y), g.surface(p.x, p.y + e) - g.surface(p.x, p.y - e))
                guard simd_length(up) > 0.5 else { continue }
                let to = simd_normalize(up), next = g.surface(p.x + to.x * e, p.y + to.y * e) - y, here = y - g.surface(p.x - to.x, p.y - to.y)
                // (Where the slope breaks: on one that runs on evenly they'd be dotted all the way up it.)
                guard here < 0.8, next - e * max(here, 0) > d.rise else { continue }
                let q = g.sample(p.x, p.y), near = sstep(d.rise, d.rise * 2.5, next)
                let s = mix(d.scale.lowerBound, d.scale.upperBound, dice(4) * dice(5) * (0.35 + 0.65 * near))
                let biome = country(q.near.weights)
                guard q.near.weights[Biome.city.rawValue] + q.near.weights[Biome.grid.rawValue] < 0.3, !blocked(p, y, q.roadDist, q.near.weights, false, s),
                      let kind = (d.of["\(biome)"] ?? d.of["other"]).flatMap({ kinds[$0] }) else { continue }
                var t = simd_float4x4.place(SIMD3(p.x, y - 0.3 * s, p.y), yaw: dice(6) * 2 * .pi, scale: s)
                let own = plants?.kinds[kind], mesh: MeshData
                if let own { guard let own else { continue }; mesh = own.mesh(.far) } else { mesh = TileBuilder.scattered(kind, .far, PropKit.library) }
                guard !mesh.isEmpty else { continue }
                let tint = SIMD3<Float>(repeating: 0.8 + 0.3 * dice(7)) * PropKit.vary(kind, &t, seed: dice(8)), from = out.quietProps.vertexCount
                out.quietProps.append(mesh, t, tint: tint)
                if own == nil { Hills.bed(kind, biome, w, foot: y, from: from, in: &out.quietProps) }
            }
        }
    }

    static func grow(_ book: HillBook, _ w: WorldModel, _ key: TileKey, lod: Int, ground g: Forests.TileGround, plants: MapPlants.Kit?,
                     blocked: Forests.Guard, into out: inout TileBuilder.Output) {
        let d = book.drifts, thick = Hills.level.drifts, sea = SeaViews.of(w)
        guard thick > 0, g.slopes.contains(where: { d.slope.contains($0) }) else { return }
        let lo = key.origin, hi = lo + SIMD2(repeating: key.size), hw = RouteMap.halfWidth, lib = PropKit.library, config = Forests.config
        let i0 = Int32((lo.x / d.cell).rounded(.down)), i1 = Int32((hi.x / d.cell).rounded(.down))
        let j0 = Int32((lo.y / d.cell).rounded(.down)), j1 = Int32((hi.y / d.cell).rounded(.down))
        func inside(_ p: SIMD2<Float>) -> Bool { p.x > lo.x + 0.5 && p.x < hi.x - 0.5 && p.y > lo.y + 0.5 && p.y < hi.y - 0.5 }
        for j in j0...j1 {
            for i in i0...i1 {
                let h = Noise.hash(i, j, w.seed &+ 0x4D20)
                func dice(_ k: Int32) -> Float { Float(Noise.hash(Int32(bitPattern: h), k, w.seed) & 0xFFFF) / 65536 }
                let c = SIMD2(Float(i) + dice(1), Float(j) + dice(2)) * d.cell
                guard inside(c) else { continue }
                let at = g.sample(c.x, c.y)
                guard d.slope.contains(at.slope), at.roadDist > hw + d.clear, at.near.sea < 0.6 else { continue }
                // In the hollows most, and where the grass is scrubby.
                let e: Float = 14
                let round = [SIMD2(e, 0), SIMD2(-e, 0), SIMD2(0, e), SIMD2(0, -e)].reduce(Float(0)) { sum, o in
                    sum + g.surface(min(max(c.x + o.x, lo.x), hi.x), min(max(c.y + o.y, lo.y), hi.y)) } / 4 - at.y
                let gather = 0.4 + 0.45 * sstep(-0.3, 0.9, round) + 0.45 * Hills.scrub(c, size: book.patches.size, seed: w.seed)
                guard dice(3) < d.share * thick * min(max(gather, 0), 1) else { continue }
                let wts = at.near.weights
                let biome = country(wts)
                if biome == .village, wts[Biome.village.rawValue] > 0.4 {
                    // Not in a crop (on a bank too steep for one there's none: `WorldModel.fieldColor`).
                    let plot = w.fieldPlot(c.x, c.y)
                    if plot.crop == .wood || plot.crop == .vineyard || plot.crop == .olives { continue }
                    if plot.crop != .pasture, at.slope < 0.12 { continue }
                }
                let up = g.gradient(c.x, c.y), steep = simd_length(up)
                let along = steep > 0.05 ? SIMD2(-up.y, up.x) / steep : SIMD2(1, 0), down = SIMD2(-along.y, along.x)
                let quiet = lod == 0 && Hills.streaks(w, SIMD3(c.x, at.y, c.y), up: up)
                let spread = mix(d.spread.lowerBound, d.spread.upperBound, dice(4))
                var k: Int32 = 10
                for (rank, size) in d.sizes.enumerated() {
                    // The small ones only close by.
                    if lod > 0, rank == d.sizes.count - 1, rank > 0 { continue }
                    guard let of = size.of["\(biome)"] ?? size.of["other"], !of.isEmpty else { continue }
                    if at.roadDist < hw + size.beyond { continue }
                    // (Fewer beyond the nearest ring, where a drift is a few pixels.)
                    let count = Int(mix(Float(size.count.lowerBound), Float(size.count.upperBound) + 0.999, dice(5 + Int32(rank))) * (lod == 0 ? 1 : 0.6))
                    for _ in 0..<count {
                        k += 6
                        // Thickest in the middle, the small ones strung out furthest.
                        let r = spread * dice(k) * (rank == 0 ? 0.45 : 1), a = dice(k + 1) * 2 * .pi
                        let p = c + along * (cos(a) * r) + down * (sin(a) * r * 0.5)
                        guard inside(p), !w.lakes.contains(p), let kind = kinds[of[min(Int(dice(k + 2) * Float(of.count)), of.count - 1)]] else { continue }
                        let s = mix(size.scale.lowerBound, size.scale.upperBound, dice(k + 3)), q = g.sample(p.x, p.y)
                        guard q.roadDist > hw + d.clear + s, !blocked(p, q.y, q.roadDist, q.near.weights, false, s) else { continue }
                        // Nor between a coast road and its sea.
                        if let sea, sea.hides(w, p, top: q.y + max(BankPlants.bush.height, 1) * s, roadDist: q.roadDist) { continue }
                        let detail: PropKit.Detail = lod == 0 && q.roadDist < 26 ? .near : ScatterTrees.detail(nil, roadDist: max(q.roadDist, 80), lod: lod, config), seed = dice(k + 4)
                        var t = simd_float4x4.place(SIMD3(p.x, g.surface(p.x, p.y) - 0.22 * s - 0.45 * s * min(q.slope * 2, 1), p.y), yaw: dice(k + 5) * 2 * .pi, scale: s)
                        let mesh: MeshData, sways: Bool
                        if let own = plants?.kinds[kind] {
                            guard let own else { continue }
                            mesh = own.mesh(detail); sways = own.sways
                        } else {
                            mesh = TileBuilder.scattered(kind, detail, lib); sways = PropKit.sways(kind)
                        }
                        guard !mesh.isEmpty else { continue }
                        let tint = SIMD3<Float>(repeating: 0.86 + 0.24 * seed) * PropKit.vary(kind, &t, seed: seed)
                        if sways {
                            if quiet { out.quietFoliage.append(mesh, t, tint: tint, phase: seed * 7.3) } else { out.foliage.append(mesh, t, tint: tint, phase: seed * 7.3) }
                        } else if quiet {
                            let from = out.quietProps.vertexCount
                            out.quietProps.append(mesh, t, tint: tint)
                            if plants?.kinds[kind] == nil { Hills.bed(kind, biome, w, foot: q.y, from: from, in: &out.quietProps) }
                        } else {
                            let from = out.props.vertexCount
                            out.props.append(mesh, t, tint: tint)
                            if plants?.kinds[kind] == nil { Hills.bed(kind, biome, w, foot: q.y, from: from, in: &out.props) }
                        }
                    }
                }
            }
        }
    }
}
