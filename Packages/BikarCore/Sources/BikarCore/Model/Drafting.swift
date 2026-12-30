import Foundation

/// Where everyone is, for drafting and tactics.
public struct RiderPosition: Sendable {
    public var id: String
    public var distance: Double
    public var speed: Double

    public init(id: String, distance: Double, speed: Double) {
        self.id = id
        self.distance = distance
        self.speed = speed
    }
}

/// How much less drag a rider has sitting behind another: full effect a wheel's length back, none at 9 m.
public enum Drafting {
    public static let maxSaving = 0.32
    public static func factor(gap: Double, reach: Double = 9) -> Double {
        guard gap > 0.3, gap < reach else { return 1 }
        let t = max(0, (gap - 1.5) / (reach - 1.5))
        return 1 - maxSaving * (1 - t)
    }

    /// Drag multiplier for a rider at `d`, given everyone else.
    public static func drag(for id: String, at d: Double, among riders: [RiderPosition], reach: Double = 9, boost: Double = 1) -> Double {
        var best = 1.0
        for r in riders where r.id != id {
            let gap = r.distance - d
            guard gap > 0.3, gap < reach else { continue }
            best = min(best, 1 - (1 - factor(gap: gap, reach: reach)) * boost)
        }
        return max(best, 0.45)
    }
}
