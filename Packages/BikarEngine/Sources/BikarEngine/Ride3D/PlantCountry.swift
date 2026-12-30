import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// Whose plants grow at a spot where two countries meet. The countries' weights blend over hundreds of metres, and a
/// plant drawn from the blend puts a cactus beside a spruce; where the ground is dry, on Mars or on the grid, one side
/// has it to itself. What decides is the spot's own (its weights, and noise laid on the world), so every phone and every
/// level of detail grows the same.
enum PlantCountry {
    /// How dry a spot is: the desert's own plants, neither's (scrub: bushes and rocks), or the green country's.
    enum Dry: Equatable { case green, scrub, desert }

    /// The desert's border wanders by up to `wander` of the weight, in patches about 75 m across.
    private static let wander: Float = 0.15

    static func dry(_ w: WorldModel, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Dry {
        let d = wts[Biome.desert.rawValue]
        // (Too little or too much of it for the border's wandering to matter: no noise to work out.)
        if d <= 0.35 - wander { return .green }
        if d > 0.5 + wander { return .desert }
        return dry(d, noise: Noise.fbm(p.x / 75, p.y / 75, w.seed &+ 0xD217, octaves: 2))
    }

    static func dry(_ desert: Float, noise: Float) -> Dry {
        let d = desert + min(max(noise * 0.4, -wander), wander)
        return d > 0.5 ? .desert : (d > 0.35 ? .scrub : .green)
    }

    /// Leaves each country's plants on its own ground, in the scatter's densities: the desert's where it's dry and nothing
    /// else's there, and Mars's rocks on Mars and nothing of the Earth's.
    static func settle(_ dens: inout BiomeMix, _ wts: BiomeMix, _ dry: Dry) {
        let mars = Biome.mars.rawValue, desert = Biome.desert.rawValue
        if wts[mars] > 0.5 {
            let own = dens[mars]
            dens = BiomeMix(repeating: 0)
            dens[mars] = own
        } else if dry == .desert {
            let own = dens[desert]
            dens = BiomeMix(repeating: 0)
            dens[desert] = own
        } else {
            dens[mars] = 0
            dens[desert] = 0
        }
    }

    /// How much of what would grow does by the grid, where nothing does: all of it outside, thinning out over the border.
    static func offGrid(_ wts: BiomeMix) -> Float { 1 - sstep(0.25, 0.55, wts[Biome.grid.rawValue]) }

    /// What stands in the scrub between the green country and the desert in place of a tree.
    static func scrub(_ kind: PropKit.Kind) -> PropKit.Kind {
        switch kind {
        case .pine, .pineSnow, .fir, .oak, .autumn, .birch, .willow, .poplar, .cypress, .olive: .bush
        default: kind
        }
    }

    /// How many of the mountains' conifers are laden with snow at a height (as drawn): none in the green meadows, all
    /// where the ground turns white.
    static func snowy(_ y: Float, snowline: Float) -> Float { sstep(snowline - 70, snowline - 40, y) }

    /// Whether a spot is in a wood: no bale, no paddock.
    static func wooded(_ w: WorldModel, _ p: SIMD2<Float>, _ wts: BiomeMix) -> Bool { Forests.weight(w, p, wts) > 0.3 }

    /// Whether a scene's ground, `radius` metres about `c`, reaches into a wood.
    static func wooded(_ w: WorldModel, about c: SIMD2<Float>, radius: Float) -> Bool {
        [SIMD2<Float>.zero, SIMD2(radius, 0), SIMD2(-radius, 0), SIMD2(0, radius), SIMD2(0, -radius)].contains { d in
            let p = c + d
            return wooded(w, p, w.ground(p.x, p.y).weights)
        }
    }

    /// Whether round bales could lie at a spot: a field that's cut (hay, corn, a pasture), and not among trees.
    static func bales(_ w: WorldModel, _ p: SIMD2<Float>) -> Bool {
        guard [.hay, .pasture, .wheat, .barley].contains(w.fieldPlot(p.x, p.y).crop) else { return false }
        return !wooded(w, p, w.ground(p.x, p.y).weights)
    }
}

/// How a low round plant stands on a bank (`ForestBook.Plant.leans`). Upright on a steep one its downhill side hangs in the
/// air like a ball stuck on a wall; it leans with the ground instead, goes further in, and on rock too steep for more is
/// smaller, scrub in the cracks. On level ground it stands as it always has.
enum BankPlants {
    /// How far a bush leans (the book's), and how tall it is at its own size, for the ground's scatter.
    static let bush: (leans: Float, height: Float) = (Forests.book?.plants["bush"]?.leans ?? 0,
                                                      ModelLibrary.model("base:bush", exactly: .near)?.bounds.hi.y ?? 0)

    struct Stand {
        /// How it's turned to lean with the ground (to go before its own turn and size).
        var lean = matrix_identity_float4x4
        /// Its size, times what it would be.
        var size: Float = 1
        /// How much further into the ground it goes for each metre of its height.
        var sink: Float = 0
    }

    /// How one stands on ground rising by `grad` (metres a metre, east and south).
    static func stand(_ grad: SIMD2<Float>, leans: Float) -> Stand {
        let steep = simd_length(grad)
        guard leans > 0, steep > 0.05 else { return Stand() }
        let slope = 1 - 1 / (1 + steep * steep).squareRoot()
        // Turned about the level line across the slope, from upright towards the ground's normal.
        let axis = SIMD3(-grad.y, 0, grad.x) / steep
        let q = simd_quatf(angle: atan(steep) * leans, axis: axis)
        return Stand(lean: simd_float4x4(q), size: 1 - 0.4 * sstep(0.36, 0.48, slope), sink: 0.3 * min(slope / 0.3, 1))
    }
}

extension Forests.TileGround {
    /// Which way the ground rises at a point as it's drawn, and how fast (metres a metre, east and south).
    func gradient(_ x: Float, _ z: Float) -> SIMD2<Float> {
        // (Within the tile: past its edge there's nothing to read.)
        let e: Float = 0.75, far = sp * Float(n)
        let west = max(x - e, x0), east = min(x + e, x0 + far), north = max(z - e, z0), south = min(z + e, z0 + far)
        return SIMD2((surface(east, z) - surface(west, z)) / max(east - west, 0.1), (surface(x, south) - surface(x, north)) / max(south - north, 0.1))
    }
}
