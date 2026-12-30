import Foundation
import simd
import BikarCore

/// The sky over Mars on a ride that only crosses it: the day the rest of the ride has, at the same minute, in Mars's
/// colours (a dust storm where the rest of the ride has rain).
extension DayCycle {
    public init(marsOf world: WorldModel, shared: Bool) {
        let dir = world.route.main.direction(0)
        let plan = world.plan, theme = world.design.theme
        self.init(time: plan.time, weather: plan.weather, azimuth: atan2(dir.x, -dir.y), snowy: false, mars: true, shared: shared,
                  bakedSun: world.atmosphere.sunDir, theme: theme, look: SkyLook(biomes: [.mars], mars: true, theme: theme))
    }

    /// The same where the time of day stays as chosen.
    public static func stillMars(of world: WorldModel) -> Atmosphere {
        let dir = world.route.main.direction(0)
        let plan = world.plan, theme = world.design.theme
        let look = SkyLook(biomes: [.mars], mars: true, theme: theme)
        var a = look.sky(plan.time, plan.weather, azimuth: atan2(dir.x, -dir.y), snowy: false, mars: true)
        theme?.apply(to: &a)
        look.below(&a)
        return a
    }
}
