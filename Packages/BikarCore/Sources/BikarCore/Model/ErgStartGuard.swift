import Foundation

/// ERG never fights a rider who has stopped. Holding a target with the legs still, a trainer winds its resistance up
/// and up trying to make the watts, and starting again is like setting off in the hardest gear. So: a moment under
/// 25 rpm and the trainer is asked for almost nothing (`rest`); pedal again and the target comes back over a few
/// seconds, from easy, however long the stop was. Pure, so it can be tested; `TrainerHub` runs it on every target it
/// sends to a trainer that reports cadence.
public struct ErgStartGuard: Sendable {
    /// Under this cadence for `stopDelay` seconds counts as stopped.
    public static let stoppedRPM = 25.0
    public static let stopDelay = 1.0
    /// What a stopped rider is asked for, and how long the target takes to come back once they pedal.
    public static let rest = 40
    public static let restartSeconds = 6.0
    /// A cadence sensor that has died mustn't hold a rider at `rest`: with no cadence for `deadAfter` seconds, watts over
    /// `powerOnlyWatts` for `powerOnlySeconds` in a row count as pedalling. Never on time alone, which would put the
    /// whole target on a trainer standing still.
    public static let deadAfter = 120.0
    public static let powerOnlyWatts = 15.0
    public static let powerOnlySeconds = 3.0

    public private(set) var stopped = false
    private var under: Double?
    private var resumedAt: Double?
    /// The last time there was any cadence.
    private var cadenceAt = -Double.infinity
    /// Since when there have been watts with no cadence.
    private var poweredSince: Double?
    /// The cadence is taken as dead: the watts alone say whether you're riding.
    private var onPowerAlone = false

    /// The watts to send for this target, at this cadence and power, now (seconds, any clock). A stop is the cadence
    /// gone *and* the watts with it: a trainer's cadence can drop out for a moment while you're still pushing (a
    /// Wattbike's does, and on cadence alone it would be eased to 40 W mid-ride), so watts still well up mean you're
    /// riding. `power` nil: a trainer that doesn't say, judged on cadence alone.
    public mutating func watts(_ target: Int, cadence: Double, power: Double? = nil, now: Double) -> Int {
        judgeCadence(cadence, power: power, now: now)
        if !isPedalling(target, cadence: cadence, power: power) {
            if under == nil { under = now }
            if !stopped, let u = under, now - u >= Self.stopDelay { rest() }
        } else {
            under = nil
            if stopped { stopped = false; resumedAt = now }
        }
        if stopped { return min(target, Self.rest) }
        if let r = resumedAt {
            let f = (now - r) / Self.restartSeconds
            guard f < 1 else { resumedAt = nil; return target }
            let eased = Double(Self.rest) + Double(max(target - Self.rest, 0)) * f
            return min(target, Int(eased.rounded()))
        }
        return target
    }

    /// Whether the rider is turning the pedals, by the cadence or by the watts (see `watts`).
    public func isPedalling(_ target: Int, cadence: Double, power: Double?) -> Bool {
        if cadence >= Self.stoppedRPM { return true }
        guard let power else { return false }
        return power >= max(Double(Self.rest), Double(target) * 0.3) || (onPowerAlone && power > Self.powerOnlyWatts)
    }

    /// Stopped from now, without waiting to see it: ERG beginning with the legs still. Pedalling brings the target back as
    /// after any stop.
    public mutating func rest() {
        stopped = true
        resumedAt = nil
        onPowerAlone = false
        poweredSince = nil
    }

    private mutating func judgeCadence(_ cadence: Double, power: Double?, now: Double) {
        guard cadence <= 0 else {
            cadenceAt = now
            onPowerAlone = false
            poweredSince = nil
            return
        }
        guard let power, power > Self.powerOnlyWatts else { poweredSince = nil; return }
        let since = poweredSince ?? now
        poweredSince = since
        if now - since >= Self.powerOnlySeconds, now - cadenceAt >= Self.deadAfter { onPowerAlone = true }
    }

    public init() {}
}
