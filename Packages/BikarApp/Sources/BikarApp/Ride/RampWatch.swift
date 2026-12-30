import BikarCore

/// Watches a ramp test for the moment you can't hold it: five seconds well under the target, or under 50 rpm and short of
/// it. A trainer that has gone quiet says nothing either way, so the test waits for it (up to half a minute: some send
/// nothing once their wheel has stopped, and a rider who has stopped has finished). Pure, so it can be tested.
struct RampWatch {
    enum Verdict: Equatable {
        /// On the target, or not long enough off it.
        case riding
        /// No readings: the test's clock waits.
        case waiting
        case over
    }

    static let failAfter = 5.0
    static let longestWait = 30.0
    /// After readings come back, ERG eases in over `ErgStartGuard.restartSeconds`: the watts are short of the target
    /// because the trainer is.
    static let grace = ErgStartGuard.restartSeconds + 2

    private var failingSince: Double?
    private var quietSince: Double?
    private var easyUntil = -Double.infinity

    /// `power3s` and `power` in watts (over 3 s, and now), `target` the ramp's; `timeScale` how fast ride time runs.
    mutating func check(at now: Double, fresh: Bool, power3s: Double, power: Double, cadence: Double, target: Double,
                        timeScale: Double = 1) -> Verdict {
        if !fresh {
            let since = quietSince ?? now
            quietSince = since
            if now - since < Self.longestWait {
                failingSince = nil
                return .waiting
            }
        } else if quietSince != nil {
            quietSince = nil
            easyUntil = now + Self.grace
        }
        // A cadence of 0 with the watts there is a trainer that doesn't send one: a real stop takes the watts with it.
        let failing = power3s < target * 0.85 || (cadence > 0 && cadence < 50 && power < target)
        guard failing, !fresh || now >= easyUntil else { failingSince = nil; return .riding }
        let since = failingSince ?? now
        failingSince = since
        return (now - since) * timeScale > Self.failAfter ? .over : .riding
    }
}
