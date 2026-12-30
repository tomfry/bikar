import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// What the ground grows in lines and patches of its own, beside the scatter's one thing a cell: the hedgerows along the
/// farmland's field boundaries, and the loose stones on Mars. Where they stand is the world's own, so every tile agrees;
/// how close, how big and how many is the book's (Base/forests.json's `hedges` and `stones`).
extension Forests {
    // MARK: Hedgerows

    /// Whether this world's fields have hedgerows grown along them: not on ground built of blocks, nor under a map's own
    /// ground textures or photographs, where there are no fields to be seen between them.
    static func hedged(_ w: WorldModel) -> Bool {
        w.blocks == nil && !w.groundTextured && w.design.theme?.ground.layers == nil && book?.hedges != nil
    }

    /// Grows a tile's hedgerows, on its two nearest levels of detail: a bush every `spacing` metres on the very line between
    /// two fields, wide enough to close up with the next, with a tree standing in it now and then.
    static func hedgerows(_ w: WorldModel, _ key: TileKey, lod: Int, ground g: TileGround, blocked: Guard, into out: inout TileBuilder.Output) {
        guard lod <= 1, hedged(w), let h = book?.hedges else { return }
        let village = Biome.village.rawValue
        guard g.inner.contains(where: { $0.weights[village] > 0.4 }) else { return }
        let config = Forests.config
        let lib = PropKit.library
        let x0 = key.origin.x, z0 = key.origin.y
        let salt = w.seed &+ 0x4ED6
        // Boundaries are looked for in 6 m squares first: only those one runs through are gone over closely.
        let coarse: Float = 6
        let m = Int(key.size / coarse)
        let step = lod == 0 ? h.spacing : h.far
        for cj in 0..<m {
            for ci in 0..<m {
                let c = SIMD2(x0 + (Float(ci) + 0.5) * coarse, z0 + (Float(cj) + 0.5) * coarse)
                guard g.sample(c.x, c.y).near.weights[village] > 0.4 else { continue }
                let plot = w.fieldPlot(c.x, c.y)
                guard plot.edge < coarse else { continue }
                let lo = c - coarse / 2, hi = c + coarse / 2
                /// The spots on a boundary here, one a `step` along it, each with its own hash.
                func along(_ step: Float, _ salt: UInt32, _ body: (SIMD2<Float>, UInt32) -> Void) {
                    let i0 = Int32((lo.x / step).rounded(.down)), i1 = Int32((hi.x / step).rounded(.down))
                    let j0 = Int32((lo.y / step).rounded(.down)), j1 = Int32((hi.y / step).rounded(.down))
                    for fj in j0...j1 {
                        for fi in i0...i1 {
                            let q = SIMD2(Float(fi) + 0.5, Float(fj) + 0.5) * step
                            guard q.x >= lo.x, q.x < hi.x, q.y >= lo.y, q.y < hi.y else { continue }
                            // A wood's edge is its own.
                            let here = w.fieldPlot(q.x, q.y)
                            guard here.hedge, here.crop != .wood, here.edge < step / 2 else { continue }
                            // On to the boundary itself: away from the way its distance grows.
                            let e: Float = 0.5
                            let up = SIMD2(w.fieldPlot(q.x + e, q.y).edge - here.edge, w.fieldPlot(q.x, q.y + e).edge - here.edge)
                            body(simd_length(up) > 0.05 ? q - simd_normalize(up) * here.edge : q, Noise.hash(fi, fj, salt))
                        }
                    }
                }
                along(step, salt) { p, hash in hedgeBush(w, p, hash, h, lod: lod, g, lib, blocked, into: &out) }
                // Its trees are on one grid whatever the level of detail, so they don't move as a tile nears.
                guard h.trees > 0 else { continue }
                along(h.far, salt &+ 1) { p, hash in hedgeTree(w, p, hash, h, lod: lod, g, config, lib, blocked, into: &out) }
            }
        }
    }

    /// Whether a hedge stands at `p`: off the road and the steep, on dry land (the fields' pattern runs on under the sea),
    /// not in one of its gaps (gateways and thin places, a few metres at a time), nor in a village's gardens or on the
    /// houses' ground.
    private static func hedgeStands(_ w: WorldModel, _ p: SIMD2<Float>, _ s: TileGround.Sample, _ h: ForestBook.Hedges) -> Bool {
        guard s.roadDist > RouteMap.halfWidth + 3.5, s.slope < 0.5, PlantCountry.dry(w, p, s.near.weights) == .green else { return false }
        if let sea = w.waterLevel, s.y < sea + 1.5 { return false }
        let gaps = mix(h.gaps, max(h.gaps, h.banks.gaps), climbing(s.slope))
        if gaps > 0, Noise.cell(Int32((p.x / 6).rounded(.down)), Int32((p.y / 6).rounded(.down)), w.seed &+ 0x6A7E) < gaps { return false }
        if let hit = w.village(at: p), hit.t < 0.8 || s.roadDist < RouteMap.halfWidth + 40 { return false }
        // Nor through one of the map's set pieces.
        return !RoadsideTrees.onSetPiece(w, p)
    }

    /// How much of a hillside a slope is, for the hedges up it (`ForestBook.Hedges.banks`).
    private static func climbing(_ slope: Float) -> Float { sstep(0.03, 0.1, slope) }

    /// A tree grown up in the hedge, `trees` metres or so from the next.
    private static func hedgeTree(_ w: WorldModel, _ p: SIMD2<Float>, _ hash: UInt32, _ h: ForestBook.Hedges, lod: Int, _ g: TileGround,
                                  _ config: Config, _ lib: PropKit.Library, _ blocked: Guard, into out: inout TileBuilder.Output) {
        func dice(_ k: UInt32) -> Float { Float(Noise.hash(Int32(bitPattern: hash), Int32(bitPattern: k), w.seed) & 0xFFFF) / 65536 }
        guard dice(1) < h.far / h.trees else { return }
        let s = g.sample(p.x, p.y)
        guard s.roadDist > RouteMap.halfWidth + 7, hedgeStands(w, p, s, h), !blocked(p, s.y, s.roadDist, s.near.weights, true, 0.9) else { return }
        // Nor in the way of a lake's view.
        if !w.lakes.isEmpty, let views = plan(w)?.views, views.share(p) < 0.5 { return }
        let flavour = w.flavour(p) ?? .temperate, r = dice(2)
        let kind: PropKit.Kind = flavour == .mediterranean ? (r < 0.5 ? .oak : (r < 0.8 ? .cypress : .olive))
            : (r < 0.7 ? .oak : (r < 0.85 ? .autumn : .birch))
        let copy = ScatterTrees.grow(kind, roll: dice(3), size: dice(4), flavour: flavour)
        let detail = ScatterTrees.detail(copy, roadDist: s.roadDist, lod: lod, config)
        let scale = copy?.scale ?? 1
        var t = simd_float4x4.place(SIMD3(p.x, s.y - 0.25 * min(scale, 1), p.y), yaw: dice(5) * 2 * .pi, scale: scale)
        let tint = PropKit.vary(kind, &t, seed: dice(4)) * (0.88 + dice(6) * 0.24)
        out.foliage.append(copy?.model?.mesh(detail) ?? TileBuilder.scattered(kind, detail, lib), t, tint: tint, phase: dice(6) * 7.3)
        if out.footprints != nil, s.roadDist < RouteMap.halfWidth + 16 {
            out.footprints!.append(.round(.terrain, "\(kind)", SIMD3(p.x, s.y - 0.3, p.y), radius: 0.35 * scale, height: 3))
        }
    }

    private static func hedgeBush(_ w: WorldModel, _ p: SIMD2<Float>, _ hash: UInt32, _ h: ForestBook.Hedges, lod: Int, _ g: TileGround,
                                  _ lib: PropKit.Library, _ blocked: Guard, into out: inout TileBuilder.Output) {
        func dice(_ k: UInt32) -> Float { Float(Noise.hash(Int32(bitPattern: hash), Int32(bitPattern: k), w.seed) & 0xFFFF) / 65536 }
        var p = p, s = g.sample(p.x, p.y)
        // Up a hillside it's gone wild: thin, and off its line.
        let stray = h.banks.wander * climbing(s.slope)
        if stray > 0.05 {
            p += SIMD2(dice(12) - 0.5, dice(13) - 0.5) * 2 * stray
            s = g.sample(p.x, p.y)
        }
        guard hedgeStands(w, p, s, h), !blocked(p, s.y, s.roadDist, s.near.weights, false, 0.9) else { return }
        // Wider where they stand further apart, so the hedge stays whole.
        let wide = mix(h.across.lowerBound, h.across.upperBound, dice(7)) * (lod == 0 ? 1 : 1.3)
        let tall = mix(h.up.lowerBound, h.up.upperBound, dice(8))
        let detail: PropKit.Detail = lod == 0 && s.roadDist < h.near ? .near : (lod == 0 && s.roadDist < 130 ? .far : .distant)
        // On a bank it leans with the ground, as the wild ones do (`BankPlants`).
        let bank = BankPlants.stand(g.gradient(p.x, p.y), leans: BankPlants.bush.leans)
        var t = bank.lean * simd_float4x4.place(.zero, yaw: dice(9) * 2 * .pi, scale: SIMD3(wide, tall, wide))
        t.columns.3 = SIMD4(p.x, s.y - max(0.2, BankPlants.bush.height * tall * bank.sink), p.y, 1)
        out.foliage.append(TileBuilder.scattered(.bush, detail, lib), t, tint: PropKit.woodlandTint(dice(10)) * (0.86 + dice(11) * 0.2), phase: dice(11) * 7.3)
        if out.footprints != nil, s.roadDist < RouteMap.halfWidth + 16 {
            out.footprints!.append(.round(.terrain, "bush", SIMD3(p.x, s.y - 0.3, p.y), radius: 0.7 * wide, height: 3))
        }
    }

    // MARK: Stones

    private static let stone: MeshData = {
        guard let s = book?.stones else { return MeshData() }
        let ref = "base:" + s.model
        return (ModelLibrary.model(ref, exactly: .distant) ?? ModelLibrary.model(ref, exactly: .far) ?? ModelLibrary.model(ref, exactly: .near))?.merged ?? MeshData()
    }()

    /// Strews Mars's ground by the road with loose stones, from a fist's size to a knee's height, half sunk in the soil:
    /// round the rider only, fewer on the lighter graphics levels and none on the lightest.
    static func stones(_ w: WorldModel, _ key: TileKey, lod: Int, ground g: TileGround, blocked: Guard, into out: inout TileBuilder.Output) {
        let share = min(Forests.config.cover, 1)
        guard lod == 0, share > 0.3, w.blocks == nil, let s = book?.stones, !stone.isEmpty else { return }
        let mars = Biome.mars.rawValue, hw = RouteMap.halfWidth
        guard g.inner.contains(where: { $0.weights[mars] > 0.5 && $0.roadDist < hw + s.reach.upperBound + 6 }) else { return }
        let salt = w.seed &+ 0x570E
        let i0 = Int32((key.origin.x / s.spacing).rounded(.down)), i1 = Int32(((key.origin.x + key.size) / s.spacing).rounded(.down))
        let j0 = Int32((key.origin.y / s.spacing).rounded(.down)), j1 = Int32(((key.origin.y + key.size) / s.spacing).rounded(.down))
        for cj in j0...j1 {
            for ci in i0...i1 {
                let h = Noise.hash(ci, cj, salt)
                let p = SIMD2(Float(ci) + Float(h & 0xFFFF) / 65536, Float(cj) + Float(h >> 16) / 65536) * s.spacing
                guard p.x >= key.origin.x, p.x < key.origin.x + key.size, p.y >= key.origin.y, p.y < key.origin.y + key.size else { continue }
                let beyond = g.roadDist(p.x, p.y) - hw
                guard beyond >= s.from, beyond <= s.reach.upperBound else { continue }
                func dice(_ k: UInt32) -> Float { Float(Noise.hash(Int32(bitPattern: h), Int32(bitPattern: k), w.seed) & 0xFFFF) / 65536 }
                let span = max(s.reach.upperBound - s.reach.lowerBound, 0.1)
                let fill = mix(s.fill, s.fade, min(max((beyond - s.reach.lowerBound) / span, 0), 1))
                // In patches, with bare dust between.
                let patch = s.clumps > 0 ? sstep(-0.25, 0.3, Noise.fbm(p.x / s.clumps, p.y / s.clumps, w.seed &+ 0x57A1, octaves: 2)) : 1
                guard dice(1) < fill * patch * share else { continue }
                let at = g.sample(p.x, p.y)
                guard at.near.weights[mars] > 0.5, at.slope < 0.6, !blocked(p, at.y, at.roadDist, at.near.weights, false, 0.3) else { continue }
                // Ten small ones to each big one: as many of a size as one over its square.
                let least = s.size.lowerBound, most = s.size.upperBound
                let size = 1 / (1 / least + (1 / most - 1 / least) * dice(2))
                let height = stoneHeight * size
                let sunk = height * mix(s.sunk.lowerBound, s.sunk.upperBound, dice(3))
                var t = simd_float4x4.place(SIMD3(p.x, at.y - sunk, p.y), yaw: dice(4) * 2 * .pi, scale: size)
                let tint = PropKit.vary(.marsRock, &t, seed: dice(5)) * (0.85 + dice(6) * 0.25)
                out.props.append(stone, t, tint: tint)
            }
        }
    }

    private static let stoneHeight: Float = stone.positions.map(\.y).max() ?? 1

    // MARK: Woods past their trees

    /// The ground's colour on a tile too far off to have its trees drawn: the tops of the wood standing on it, a shade
    /// lighter and darker as stands of trees are, so a hill's woods don't stop at a ring round the rider.
    static func crownLook(_ plan: Plan?, _ w: WorldModel, _ p: SIMD2<Float>, _ g: WorldModel.Ground, slope: Float, _ colour: SIMD3<Float>) -> SIMD3<Float> {
        guard let plan, let crowns = book?.crowns, !w.groundTextured else { return colour }
        let shade = canopyShade(plan, w, p, g, slope: slope).shade
        guard shade > 0.01 else { return colour }
        let n = min(max(Noise.fbm(p.x / 60, p.y / 60, w.seed &+ 0xC0A7, octaves: 2) * 0.8 + 0.5, 0), 1)
        return colour + (crowns.dark + (crowns.light - crowns.dark) * n - colour) * (shade * crowns.cover)
    }
}
