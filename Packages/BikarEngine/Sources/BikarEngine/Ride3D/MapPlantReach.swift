import Foundation
import simd
import BikarCore

/// How wide a map's own plants are (theme.json's `plants`), so that the ground's scatter keeps their crowns off the road
/// and off what stands along it: Bikar's own trees are slim enough for the scatter's plain distance, a map's may be of any
/// width (a block oak reaches 4.8 m from its trunk).
extension MapPlants {
    /// How far a map's own plants keep from a road's edge, crown and all: clear of a verge's fence and lamps; and on a map
    /// built of blocks, whose square crowns may come at the road corner first, a little more.
    static let verge: Float = 2.6, blockVerge: Float = 4

    private static let reachCache = LockedBox<(key: String, reaches: [PropKit.Kind: Float])?>(nil)

    /// Each of the map's own plants' reach: from its foot to the furthest of its near model, across the ground, at its own
    /// size. Worked out once a world; empty for a map with none.
    static func reaches(_ w: WorldModel) -> [PropKit.Kind: Float] {
        if let hit = reachCache.withLock({ $0 }), hit.key == w.key { return hit.reaches }
        var made: [PropKit.Kind: Float] = [:]
        for (kind, plant) in kit(w)?.kinds ?? [:] {
            guard let plant else { continue }
            made[kind] = plant.near.positions.reduce(0) { max($0, abs($1.x), abs($1.z)) }
        }
        let out = made
        reachCache.withLock { $0 = (w.key, out) }
        return out
    }

    /// Whether one of the map's own plants, `reach` metres from foot to edge at its own size and drawn `scale` times it,
    /// is too near a road `roadDist` metres away to stand there.
    static func crowds(_ reach: Float?, scale: Float, roadDist: Float, blocky: Bool) -> Bool {
        guard let reach else { return false }
        return roadDist < RouteMap.halfWidth + (blocky ? blockVerge : verge) + reach * scale
    }
}
