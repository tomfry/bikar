import Foundation
import simd
import BikarCore
import BikarWorld

/// The sky of a ride that crosses more than one world: Mars's own while the watched rider is on Mars, eased in over the
/// 40 m round the gate they ride through (`WarpGates`), which stands inside a tunnel where the road has one. Only the sky,
/// its light and its haze; the ground is each country's own wherever it's seen from. A ride all on Mars has its sky
/// from the start (`WorldPlan.isMars`), and one that never goes there has none of this.
struct CountrySky {
    private let gates: WarpGates
    /// Mars's day, or its sky where the time of day stays as chosen.
    private let cycle: DayCycle?
    private let still: Atmosphere

    /// Metres either side of a gate over which the sky changes.
    static let ease = 20.0

    /// `clock`: the ride's day, if it moves on.
    init?(_ world: WorldModel, clock: DayClock?) {
        guard !world.plan.isMars else { return nil }
        let gates = WarpGates.of(world)
        guard gates.realms.contains(.mars) else { return nil }
        self.gates = gates
        cycle = clock.map { DayCycle(marsOf: world, shared: $0.shared) }
        still = DayCycle.stillMars(of: world)
    }

    /// How much of the sky is Mars's for a rider at `s` along road `line` (0–1).
    func share(line: Int, s: Double) -> Float {
        Self.share(gates, line: line, s: s)
    }

    static func share(_ gates: WarpGates, line: Int, s: Double) -> Float {
        guard let hit = gates.near(line: line, s: s, within: ease), hit.gate.before != hit.gate.after else {
            return gates.realm(line: line, s: s) == .mars ? 1 : 0
        }
        let from: Float = hit.gate.before == .mars ? 1 : 0, to: Float = hit.gate.after == .mars ? 1 : 0
        return from + (to - from) * Float(smooth01((hit.offset + ease) / (2 * ease)))
    }

    /// The sky with `share` of it Mars's, over `home` (the rest of the ride's), at `minute` of the day.
    func over(_ home: Atmosphere, minute: Double?, share: Float) -> Atmosphere {
        guard share > 0 else { return home }
        var mars = still
        if let minute, let cycle { mars = cycle.atmosphere(at: minute) }
        // The sun stays where it is: the ground's own shadows are worked out for it.
        mars.sunDir = home.sunDir
        mars.shadowBake = home.shadowBake
        return Atmosphere.mix(home, mars, share)
    }
}
