import Foundation
import simd
import BikarCore
import BikarWorld

/// Grass in the colour of the ground it grows from (`ForestBook.Match`): the ground's own colour in a tile, read once for
/// each few metres of it, over the green the grass models are painted for. So a verge's blades are as dry, or as deep a
/// green, as the field behind them, rather than a planting stood on it.
struct Sward {
    private let match: ForestBook.Match?
    private let w: WorldModel
    private let g: Forests.TileGround
    private let lo: SIMD2<Float>
    private let n: Int
    private var known: [SIMD3<Float>?]
    private static let cell: Float = 4

    init(_ match: ForestBook.Match?, _ w: WorldModel, _ key: TileKey, _ ground: Forests.TileGround) {
        self.match = match
        self.w = w
        g = ground
        lo = key.origin
        n = max(Int((key.size / Self.cell).rounded(.up)), 1)
        known = match == nil ? [] : [SIMD3<Float>?](repeating: nil, count: n * n)
    }

    /// The same for a plant that takes only `hue` of the ground's hue (`ForestBook.Plant.hue`): straw is as light or dark as the
    /// ground it stands on, but isn't greened or reddened by it.
    mutating func tint(at p: SIMD2<Float>, hue: Float) -> SIMD3<Float> {
        let own = tint(at: p)
        guard hue < 1 else { return own }
        let grey = SIMD3<Float>(repeating: simd_dot(own, SIMD3(0.2126, 0.7152, 0.0722)))
        return grey + (own - grey) * hue
    }

    /// What to multiply the grass's colours by at `p`.
    mutating func tint(at p: SIMD2<Float>) -> SIMD3<Float> {
        guard let match else { return .one }
        let i = min(max(Int((p.x - lo.x) / Self.cell), 0), n - 1), j = min(max(Int((p.y - lo.y) / Self.cell), 0), n - 1)
        if let hit = known[j * n + i] { return hit }
        let c = lo + (SIMD2(Float(i), Float(j)) + 0.5) * Self.cell
        let s = g.sample(c.x, c.y)
        // (Clear of the road's shoulder, whose gravel isn't what the verge's grass grows in.)
        var ground = s.near
        ground.roadDist = max(ground.roadDist, RouteMap.halfWidth + 4)
        let look = w.groundLook(ground, x: c.x, z: c.y, slope: s.slope)
        let colour = look.colour * (Hills.book(w).map { Hills.tone($0.patches, w, c, ground, slope: s.slope, surface: look.surface, footprint: Self.cell) } ?? .one)
        let ratio = simd_clamp(colour / simd_max(match.colour, SIMD3(repeating: 0.001)), SIMD3(repeating: 0.6), SIMD3(repeating: 1.4))
        let tint = SIMD3<Float>.one + (ratio - .one) * match.amount
        known[j * n + i] = tint
        return tint
    }
}
