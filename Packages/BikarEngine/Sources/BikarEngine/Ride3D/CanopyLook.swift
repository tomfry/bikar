import Foundation
import simd
import BikarCore
import BikarWorld

/// The ground under a wood, as its canopy leaves it: leaf litter and moss rather than a meadow's green, and less of the
/// sky's light. It's in the ground's own colours, at every level of detail, so a wood beyond the reach of the sun's
/// shadows still stands on a dark floor, and its glades stay green.
extension Forests {
    /// How closed the wood is over a spot (0 open sky, 1 under a closed canopy), and how much of that is the map's own
    /// trees (props.json's woods, a real city's mapped trees), whatever the country round them. Nothing on or beside a
    /// road, nor on ground too steep for trees.
    static func canopyShade(_ plan: Plan, _ w: WorldModel, _ p: SIMD2<Float>, _ g: WorldModel.Ground, slope: Float) -> (shade: Float, own: Float) {
        let open = sstep(RouteMap.halfWidth + 2, RouteMap.halfWidth + 9, g.roadDist) * (1 - sstep(0.45, 0.62, slope))
        guard open > 0 else { return (0, 0) }
        let own = (plan.woods?.at(p) ?? 0) * open
        if plan.ownOnly { return (own, own) }
        var shade: Float = 0
        let country = weight(w, p, g.weights)
        if country > 0.05 {
            shade = country * closedness(w, p, plan.recipes[recipe(plan, w, at: p)].f.canopy) * open
            if shade > 0.01, let views = plan.views { shade *= views.share(p) }
            if shade > 0.01, treeless(w, p, g) { shade = 0 }
        }
        return (max(shade, own), own)
    }

    /// Whether the country's tall trees keep off a spot for the sake of the houses (`RoadsideTrees.keepsClear`), or it's in a
    /// village's gardens, where they're thinned: there's no canopy there to darken the ground.
    private static func treeless(_ w: WorldModel, _ p: SIMD2<Float>, _ g: WorldModel.Ground) -> Bool {
        if let hit = w.village(at: p), hit.t < 0.6 { return true }
        return RoadsideTrees.keepsClear(w, p, roadDist: g.roadDist, g.weights)
    }

    /// A village in the woods stands in meadows and gardens: where its country is forest but no canopy closes over the spot,
    /// its ground is grass, not a wood's litter. (Along its streets it is already: `WorldModel.villageGardens`.)
    private static func clearings(_ w: WorldModel, _ p: SIMD2<Float>, _ g: WorldModel.Ground, shade: Float,
                                  _ look: (colour: SIMD3<Float>, surface: SIMD2<Float>)) -> (colour: SIMD3<Float>, surface: SIMD2<Float>) {
        guard g.weights[Biome.forest.rawValue] > 0.05, look.surface.y > 0.05, shade < 1, !w.groundTextured, let hit = w.village(at: p) else { return look }
        let off = sstep(RouteMap.halfWidth + 2, RouteMap.halfWidth + 9, g.roadDist)
        let grass = off * g.weights[Biome.forest.rawValue] * (1 - shade) * (1 - sstep(0.8, 1, hit.t)) * sstep(0.05, 0.6, look.surface.y)
        guard grass > 0 else { return look }
        let n = Noise.gradient(p.x / 37, p.y / 37, w.seed &+ 901) * 0.5 + 0.5
        return (mix3(look.colour, w.country.gardens.at(n), grass), look.surface * SIMD2(1, 1 - grass))
    }

    /// The ground's look (`WorldModel.groundLook`) under the wood standing on it, and how much of the sky it sees (its
    /// `sky` term, times this).
    static func canopyLook(_ plan: Plan?, _ w: WorldModel, _ p: SIMD2<Float>, _ g: WorldModel.Ground, slope: Float,
                           _ look: (colour: SIMD3<Float>, surface: SIMD2<Float>)) -> (colour: SIMD3<Float>, surface: SIMD2<Float>, sky: Float) {
        guard let plan else { return (look.colour, look.surface, 1) }
        let (shade, own) = canopyShade(plan, w, p, g, slope: slope)
        let look = clearings(w, p, g, shade: shade, look)
        guard shade > 0.01 else { return (look.colour, look.surface, 1) }
        // (A bank turns to the light from the side, and has green things on it: not as dark, or as brown, as a wood's level floor.)
        let level = 1 - 0.6 * sstep(0.04, 0.25, slope)
        let sky = 1 - 0.42 * shade * level
        // A park's mown grass stays grass under its trees, and a ground in a map's own texture stays that texture.
        if plan.ownOnly || w.groundTextured { return (look.colour, look.surface, sky) }
        let n = Noise.gradient(p.x / 9, p.y / 9, w.seed &+ 0xF1E1) * 0.5 + 0.5
        var colour = look.colour, surface = look.surface
        // The map's own wood on farmland: the crop its trees were set down in gives way to a wood's floor.
        let wts = g.weights
        var bare = wts[Biome.desert.rawValue] + wts[Biome.mars.rawValue] + wts[Biome.grid.rawValue]
        bare += wts[Biome.city.rawValue] + wts[Biome.snow.rawValue]
        let natural = own * max(0, 1 - bare)
        if natural > 0 {
            colour = mix3(colour, w.country.forestFloor.at(n), natural)
            surface = surface + (SIMD2(0, 1) - surface) * natural
        }
        return (mix3(colour, w.country.forestLitter.at(n), 0.6 * shade * level), surface, sky)
    }
}
