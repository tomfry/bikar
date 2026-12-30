import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// What people have put on the open hillsides (Base/hills.json's `stock` and `walls`): a few cows or sheep at grass on a
/// big mound, and a dry-stone wall running up it. Well off the road, near the rider only, in the light far models.
enum HillFields {
    static func lay(_ book: HillBook, _ w: WorldModel, _ key: TileKey, lod: Int, ground g: Forests.TileGround,
                    blocked: Forests.Guard, into out: inout TileBuilder.Output) {
        let thick = Hills.level.drifts
        guard thick > 0, lod == 0, w.city == nil else { return }
        if let stock = book.stock { graze(stock, w, key, thick: thick, ground: g, blocked: blocked, into: &out) }
        if let walls = book.walls { build(walls, w, key, thick: thick, ground: g, blocked: blocked, into: &out) }
    }

    /// Whether a spot is open grass: no wood, crop, village, snow or sea.
    private static func open(_ w: WorldModel, _ p: SIMD2<Float>, _ s: Forests.TileGround.Sample) -> Bool {
        let wts = s.near.weights
        guard Forests.weight(w, p, wts) < 0.2, s.near.sea < 0.5, w.village(at: p) == nil, s.y < w.snowline - 40 else { return false }
        if wts[Biome.village.rawValue] > 0.4, s.slope < 0.12 {
            let crop = w.fieldPlot(p.x, p.y).crop
            return crop == .pasture || crop == .hay
        }
        return true
    }

    private static func country(_ wts: BiomeMix) -> String { "\(Biome.allCases.max { wts[$0.rawValue] < wts[$1.rawValue] } ?? .village)" }

    private static func graze(_ d: HillBook.Stock, _ w: WorldModel, _ key: TileKey, thick: Float, ground g: Forests.TileGround,
                              blocked: Forests.Guard, into out: inout TileBuilder.Output) {
        let lo = key.origin, hi = lo + SIMD2(repeating: key.size), hw = RouteMap.halfWidth
        for j in Int32((lo.y / d.cell).rounded(.down))...Int32((hi.y / d.cell).rounded(.down)) {
            for i in Int32((lo.x / d.cell).rounded(.down))...Int32((hi.x / d.cell).rounded(.down)) {
                let h = Noise.hash(i, j, w.seed &+ 0x4D31)
                func dice(_ k: Int32) -> Float { Float(Noise.hash(Int32(bitPattern: h), k, w.seed) & 0xFFFF) / 65536 }
                guard dice(1) < d.share * thick else { continue }
                let c = SIMD2(Float(i) + dice(2), Float(j) + dice(3)) * d.cell
                guard c.x > lo.x, c.x < hi.x, c.y > lo.y, c.y < hi.y else { continue }
                let at = g.sample(c.x, c.y)
                guard d.slope.contains(at.slope), d.beyond.contains(at.roadDist - hw), let of = d.of[country(at.near.weights)], !of.isEmpty else { continue }
                let of1 = of[min(Int(dice(4) * Float(of.count)), of.count - 1)]
                guard let mesh = ModelLibrary.model(of1, exactly: .far)?.merged ?? ModelLibrary.model(of1)?.merged else { continue }
                for n in 0..<Int32(d.count.lowerBound + Int(dice(5) * Float(d.count.count))) {
                    let k = 10 + n * 4, a = dice(k) * 2 * .pi, p = c + SIMD2(cos(a), sin(a)) * (d.spread * dice(k + 1).squareRoot())
                    guard p.x > lo.x + 1, p.x < hi.x - 1, p.y > lo.y + 1, p.y < hi.y - 1 else { continue }
                    let q = g.sample(p.x, p.y)
                    guard q.slope <= d.slope.upperBound, q.roadDist - hw > d.beyond.lowerBound, open(w, p, q), !blocked(p, q.y, q.roadDist, q.near.weights, true, 1.5) else { continue }
                    // (Most of them the same way about, across the slope, its feet a little in the grass.)
                    let up = g.gradient(p.x, p.y), across = simd_length(up) > 0.05 ? atan2(-up.y, up.x) : 0
                    var t = simd_float4x4.place(.zero, yaw: across + (dice(k + 2) < 0.7 ? 0 : .pi) + (dice(k + 3) - 0.5) * 1.4, scale: 1)
                    t.columns.3 = SIMD4(p.x, g.surface(p.x, p.y) - 0.05, p.y, 1)
                    // (None whose shadow would be drawn out down the hill.)
                    if Hills.streaks(w, SIMD3(p.x, q.y, p.y), up: up) { out.quietProps.append(mesh, t, tint: .one) } else { out.props.append(mesh, t, tint: .one) }
                }
            }
        }
    }

    private static func build(_ d: HillBook.Walls, _ w: WorldModel, _ key: TileKey, thick: Float, ground g: Forests.TileGround,
                              blocked: Forests.Guard, into out: inout TileBuilder.Output) {
        guard let mesh = (ModelLibrary.model(d.model, exactly: .near) ?? ModelLibrary.model(d.model))?.merged else { return }
        let plain = ModelLibrary.model(d.model, exactly: .far)?.merged ?? mesh
        // A wall runs from tile to tile: each draws the lengths that start in it, of every wall that could reach it.
        let far = Float(d.run.upperBound) * d.length, lo = key.origin, hi = lo + SIMD2(repeating: key.size), hw = RouteMap.halfWidth
        for j in Int32(((lo.y - far) / d.cell).rounded(.down))...Int32(((hi.y + far) / d.cell).rounded(.down)) {
            for i in Int32(((lo.x - far) / d.cell).rounded(.down))...Int32(((hi.x + far) / d.cell).rounded(.down)) {
                let h = Noise.hash(i, j, w.seed &+ 0x4D32)
                func dice(_ k: Int32) -> Float { Float(Noise.hash(Int32(bitPattern: h), k, w.seed) & 0xFFFF) / 65536 }
                guard dice(1) < d.share * thick else { continue }
                var p = SIMD2(Float(i) + dice(2), Float(j) + dice(3)) * d.cell
                // Up the hill, more or less.
                let e: Float = 12, up = SIMD2(w.ground(p.x + e, p.y).h - w.ground(p.x - e, p.y).h, w.ground(p.x, p.y + e).h - w.ground(p.x, p.y - e).h)
                guard simd_length(up) > 0.5 else { continue }
                var way = atan2(up.y, up.x) + (dice(4) - 0.5) * 1.2
                for n in 0..<Int32(d.run.lowerBound + Int(dice(5) * Float(d.run.count))) {
                    way += (dice(10 + n) - 0.5) * 0.16
                    let q = p + SIMD2(cos(way), sin(way)) * d.length
                    defer { p = q }
                    guard p.x >= lo.x, p.x < hi.x, p.y >= lo.y, p.y < hi.y else { continue }
                    let s = g.sample(p.x, p.y)
                    guard d.slope.contains(s.slope), d.beyond.contains(s.roadDist - hw), d.countries.contains(country(s.near.weights)), open(w, p, s),
                          !blocked(p, s.y, s.roadDist, s.near.weights, true, 1) else { continue }
                    // Sheared to the ground, so each length meets the next.
                    let a = g.surface(p.x, p.y), b = w.ground(q.x, q.y).h
                    var t = simd_float4x4.place(.zero, yaw: atan2(q.x - p.x, q.y - p.y), scale: 1)
                    t.columns.2.y = (b - a) / d.length
                    t.columns.3 = SIMD4(p.x, a - 0.08, p.y, 1)
                    // (Its courses only near enough to be seen.)
                    out.props.append(s.roadDist < 50 ? mesh : plain, t, tint: SIMD3(repeating: 0.9 + 0.2 * dice(60 + n)))
                }
            }
        }
    }
}
