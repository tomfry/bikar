import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// The farmland's planted fields: olive groves and vineyards in straight rows, along the way each field's own rows are
/// drawn on the ground (`WorldModel.fieldPlot`, `fieldColor`), over the whole of the field rather than a patch of it. How
/// far apart, and how much is drawn from how far, is the book's (Base/forests.json's `planted`); what a vine looks like is
/// Base/verges.json's `vines`. The rows are laid out in the fields' own frame, so every tile, and every route over the same
/// island, has the same plant in the same place.
extension Forests {
    /// How this world's groves and vineyards are planted; nil where they aren't: no farmland of its own, ground of blocks or
    /// under a map's own textures, a map's own plants, a real place (which has no farms made up for it), or the forests off.
    static func planted(_ w: WorldModel) -> ForestBook.Planted? {
        guard w.land != nil, w.city == nil, config.on, hedged(w), MapPlants.kit(w) == nil, !VergeLook.bringsBuildings(w) else { return nil }
        return book?.planted
    }

    /// A field found on a tile, and the box round what was found of it, in its own frame (across its rows, along them).
    private struct Field {
        let plot: WorldModel.FieldPlot
        var lo: SIMD2<Float>
        var hi: SIMD2<Float>
    }

    /// How high a vineyard's tallest vine stands over its ground, metres (Base/verges.json's `vines`: a hand under it).
    static let vineTop: Float = 1.75

    /// The vine and its post, read once: the vine in full and its far version (the ground has hundreds).
    private static let vine: (near: MeshData, far: MeshData, post: MeshData, farPost: MeshData)? = {
        guard let look = VergeLook.book?.vines, let near = ModelLibrary.model(look.plant, exactly: .near) else { return nil }
        let post = ModelLibrary.model(look.post, exactly: .near)
        return (near.merged, (ModelLibrary.model(look.plant, exactly: .far) ?? near).merged,
                post?.merged ?? MeshData(), (ModelLibrary.model(look.post, exactly: .far) ?? post)?.merged ?? MeshData())
    }()

    /// Plants a tile's groves (on every level of detail; every other tree on the furthest) and its vineyards (round the rider).
    static func plantRows(_ w: WorldModel, _ key: TileKey, lod: Int, ground g: TileGround, blocked: Guard, vines: Guard, into out: inout TileBuilder.Output) {
        let village = Biome.village.rawValue
        guard let book = planted(w), g.inner.contains(where: { $0.weights[village] > 0.4 }) else { return }
        // The fields here, looked for on a coarse grid: only a grove's or a vineyard's own ground is gone over closely.
        let step: Float = lod == 0 ? 8 : (lod == 1 ? 12 : 24)
        let n = Int(key.size / step)
        var fields: [UInt64: Field] = [:]
        for j in 0...n {
            for i in 0...n {
                let c = key.origin + SIMD2(Float(i), Float(j)) * step
                let s = g.sample(c.x, c.y)
                guard s.near.weights[village] > 0.4 else { continue }
                let plot = w.fieldPlot(c.x, c.y)
                let olives = plot.crop == .olives
                guard olives || (plot.crop == .vineyard && lod == 0 && (book.vines.reach == 0 || s.roadDist < book.vines.reach + step * 2)) else { continue }
                let at = rowFrame(w, plot, c), id = UInt64(plot.id) << 1 | (olives ? 1 : 0)
                if let f = fields[id] {
                    fields[id] = Field(plot: f.plot, lo: simd_min(f.lo, at), hi: simd_max(f.hi, at))
                } else {
                    fields[id] = Field(plot: plot, lo: at, hi: at)
                }
            }
        }
        for id in fields.keys.sorted() {
            guard let f = fields[id] else { continue }
            let olives = f.plot.crop == .olives
            plant(f, olives ? book.olives : book.vines, olives: olives, pad: step * 1.5, w, key, lod: lod, g, olives ? blocked : vines, into: &out)
        }
    }

    /// A point in a field's own frame: how far across its rows (whole rows are where the ground's stripes are), and along them.
    static func rowFrame(_ w: WorldModel, _ plot: WorldModel.FieldPlot, _ p: SIMD2<Float>) -> SIMD2<Float> {
        let q = p + w.fieldShift
        return SIMD2(simd_dot(q, SIMD2(-plot.rows.y, plot.rows.x)), simd_dot(q, plot.rows))
    }

    private static func plant(_ f: Field, _ r: ForestBook.Rows, olives: Bool, pad: Float, _ w: WorldModel, _ key: TileKey, lod: Int, _ g: TileGround,
                              _ blocked: Guard, into out: inout TileBuilder.Output) {
        let along = f.plot.rows, across = SIMD2(-along.y, along.x)
        let hw = RouteMap.halfWidth, village = Biome.village.rawValue
        let wl = w.waterLevel ?? -100_000
        let config = Forests.config
        // Less of it, and less in full, on the lighter graphics levels and with little memory.
        let level = min(config.near / 30, 1) * (MapMemory.tight ? 0.7 : 1)
        let a0 = Int32(((f.lo.x - pad) / r.row).rounded(.down)), a1 = Int32(((f.hi.x + pad) / r.row).rounded(.up))
        let b0 = Int32(((f.lo.y - pad) / r.spacing).rounded(.down)), b1 = Int32(((f.hi.y + pad) / r.spacing).rounded(.up))
        for a in a0...a1 {
            for b in b0...b1 {
                // Far off, every other tree of a grove.
                if olives, lod > 1, b & 1 != 0 { continue }
                let h = Noise.hash(a, b, f.plot.id)
                func dice(_ k: UInt32) -> Float { Float(Noise.hash(Int32(bitPattern: h), Int32(bitPattern: k), f.plot.id) & 0xFFFF) / 65536 }
                let u = Float(a) * r.row + (dice(1) * 2 - 1) * r.jitter, v = Float(b) * r.spacing + (dice(2) * 2 - 1) * r.jitter
                let p = across * u + along * v - w.fieldShift
                guard p.x >= key.origin.x, p.x < key.origin.x + key.size, p.y >= key.origin.y, p.y < key.origin.y + key.size else { continue }
                let roadDist = g.roadDist(p.x, p.y)
                guard roadDist > hw + 4.5, r.reach == 0 || roadDist < r.reach * level else { continue }
                let thinned = r.thin > 0 && roadDist > r.thin * level
                if thinned, b & 1 != 0 { continue }
                guard dice(3) >= r.gaps else { continue }
                let here = w.fieldPlot(p.x, p.y)
                guard here.id == f.plot.id, here.crop == f.plot.crop, here.edge > r.edge else { continue }
                let s = g.sample(p.x, p.y)
                guard s.near.weights[village] > 0.4, PlantCountry.dry(w, p, s.near.weights) == .green, s.slope < 0.5, s.y > wl + 2,
                      !blocked(p, s.y, roadDist, s.near.weights, true, 0.9) else { continue }
                let near = roadDist < r.near * level
                if olives {
                    olive(p, y: s.y, roadDist: roadDist, near: near, lod: lod, config, dice, into: &out)
                } else {
                    vinePlant(p, y: s.y, roadDist: roadDist, along: along, r, thinned: thinned, near: near,
                              post: r.posts > 0 && !thinned && b % Int32(r.posts) == 0, dice, into: &out)
                }
            }
        }
    }

    private static func olive(_ p: SIMD2<Float>, y: Float, roadDist: Float, near: Bool, lod: Int, _ config: Config, _ dice: (UInt32) -> Float,
                              into out: inout TileBuilder.Output) {
        let copy = ScatterTrees.grow(.olive, roll: dice(4), size: dice(5))
        let scale = copy?.scale ?? 1
        // Its crown (as far as it matters at head height) off the road, as the scatter's are.
        guard roadDist > RouteMap.halfWidth + 3.5 + 0.6 * (copy?.crown ?? 2.6) else { return }
        var detail = ScatterTrees.detail(copy, roadDist: roadDist, lod: lod, config)
        if detail == .near, !near { detail = .far }
        var t = simd_float4x4.place(SIMD3(p.x, y - 0.25 * min(scale, 1), p.y), yaw: dice(6) * 2 * .pi, scale: scale)
        let tint = PropKit.vary(.olive, &t, seed: dice(7)) * (0.88 + dice(8) * 0.24)
        out.foliage.append(copy?.model?.mesh(detail) ?? TileBuilder.scattered(.olive, detail, PropKit.library), t, tint: tint, phase: dice(8) * 7.3)
        if out.footprints != nil, roadDist < RouteMap.halfWidth + 16 {
            out.footprints!.append(.round(.terrain, "olive", SIMD3(p.x, y - 0.3, p.y), radius: 0.35 * scale, height: 3))
        }
    }

    /// One length of a row's leaf, as long as its share of the row (with the overlap the roadside's own rows have), and its post.
    private static func vinePlant(_ p: SIMD2<Float>, y: Float, roadDist: Float, along: SIMD2<Float>, _ r: ForestBook.Rows, thinned: Bool, near: Bool,
                                  post: Bool, _ dice: (UInt32) -> Float, into out: inout TileBuilder.Output) {
        guard let look = VergeLook.book?.vines, let vine, !look.tints.isEmpty else { return }
        let long = r.spacing * (thinned ? 2 : 1) / (look.bay / Float(max(look.plants, 1)))
        let tall = 1 + look.vary * (2 * dice(4) - 1)
        let tint = look.tints[min(Int(dice(5) * Float(look.tints.count)), look.tints.count - 1)] * (0.88 + 0.24 * dice(6))
        let t = simd_float4x4.place(SIMD3(p.x, y + look.from, p.y), yaw: yawFacing(along) + (dice(7) < 0.5 ? .pi : 0),
                                    scale: SIMD3(look.size.x, look.size.y * tall, look.size.z * long))
        out.foliage.append(near ? vine.near : vine.far, t, tint: tint, phase: dice(8) * 7.3)
        if post {
            out.props.append(near ? vine.post : vine.farPost, .place(SIMD3(p.x, y, p.y), yaw: yawFacing(along)))
        }
        if out.footprints != nil, roadDist < RouteMap.halfWidth + 16 {
            out.footprints!.append(.round(.terrain, "vine", SIMD3(p.x, y - 0.2, p.y), radius: 0.35, height: vineTop + 0.2))
        }
    }
}
