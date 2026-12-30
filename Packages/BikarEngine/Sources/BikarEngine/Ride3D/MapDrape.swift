import Foundation
import simd
import BikarModelKit

extension MapPlacements {
    /// The ground as the terrain draws it, for a placed model's `drape` faces to lie on (`DrapeFit`): nil for a model
    /// without any, and on a map built of blocks, whose ground is level under each and steps between. One builder's, on one
    /// thread: what's asked of it is kept, so a square of side roads doesn't work the same ground out over again. Its faces
    /// are cut to fit within `drapeReach` of a road the ride knows.
    static func drawnGround(_ w: WorldModel, for model: ModelLibrary.Model) -> DrapeFit.Ground? {
        guard w.blocks == nil, model.parts.contains(where: { $0.pieces.contains { $0.look == .drape } }) else { return nil }
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        let reach = drapeReach(budget)
        return DrapeFit.Ground(height: { drawn.at(SIMD2($0, $1)) }, close: { w.index.nearest(SIMD2($0, $1), within: reach) != nil })
    }

    /// How far from a road what's draped is cut to the ground, by the ride's graphics level: 120 m on Ultra and Spectacular,
    /// 75 on Balanced, 45 on Smooth, and half as far as its level's (at least 45) on a device with little memory.
    static func drapeReach(_ b: Budget) -> Float { min(max(Float(b.triangles) / 33_300, 45), 120) }
}
