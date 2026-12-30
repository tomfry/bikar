import Foundation
import simd
import BikarCore

/// The farmland's fields on a map built of blocks whose textures are drawn in their own colours (theme.json's
/// `ground.blocks.own`): its turf is one green all over, so a map may ask for its fields' colours through it
/// (`ground.blocks.fields`).
extension WorldModel {
    /// What the turf's colour is multiplied by on a block of the farmland whose middle is `p`: its field's colour against a
    /// pasture's, as far as the country there is farmland and the map asks (1 everywhere on any other map). `mean` is the
    /// turf texture's own average colour (linear): a crop, whose hue isn't a green's, is reckoned against that, so wheat
    /// comes out gold; nil, and it's against a pasture's too.
    public func turf(at p: SIMD2<Float>, _ g: Ground, footprint: Float, mean: SIMD3<Float>? = nil) -> SIMD3<Float> {
        guard let b = blocks, b.own != nil, b.fields > 0 else { return .one }
        let farmed = g.weights[Biome.village.rawValue]
        guard farmed > 0.4, g.roadDist > RouteMap.halfWidth else { return .one }
        var surface = SIMD2<Float>(repeating: 0)
        let field = fieldColor(p.x, p.y, n: 0.5, roadDist: g.roadDist, footprint: footprint, surface: &surface)
        let pasture = country.pasture.at(0.5)
        // Held to a range, so a dark hedge isn't black turf and a field of wheat keeps its texture's shades.
        var k = simd_clamp(field / pasture, SIMD3(repeating: 0.35), SIMD3(repeating: 3.5))
        if let mean, mean.min() > 0.001 {
            let plot = fieldPlot(p.x, p.y)
            if Self.sown(plot.crop), plot.edge > max(3, footprint / 2) { k = Self.cropTurf(field, over: mean, pasture: pasture) }
        }
        return mix3(.one, k, min(b.fields * farmed, 1))
    }

    /// A crop's colour through a turf whose average is `mean`: the crop's own hue, as much lighter or darker than the turf as
    /// the crop is than a pasture, within a range that keeps the texture's pattern under a day's sun.
    static func cropTurf(_ field: SIMD3<Float>, over mean: SIMD3<Float>, pasture: SIMD3<Float>) -> SIMD3<Float> {
        func light(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }
        let own = max(light(field), 1e-4)
        let wanted = light(mean) * min(max(own / max(light(pasture), 1e-4), 0.6), 1.4)
        return simd_clamp(field / mean * (wanted / own), SIMD3(repeating: 0.35), SIMD3(repeating: 6))
    }

    /// Whether a field is a crop's or bare soil's colour, rather than grass or a wood.
    private static func sown(_ crop: Crop) -> Bool {
        switch crop {
        case .pasture, .hay, .wood: false
        default: true
        }
    }
}
