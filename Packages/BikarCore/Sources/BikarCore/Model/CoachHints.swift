import Foundation

/// The coach's live hints in a structured workout, on top of its script (`WorkoutCoach`): what's coming next where the
/// script doesn't say, the cadence when you're well off the one a step asks for, and pacing (ease into it, hold it,
/// bring it up, easy now) when nothing holds the power for you: a free step, gears, or a trainer without ERG. In ERG the
/// trainer holds the watts, so pacing is left to it.
///
/// They're said in the coach's voice and shown like its calls, but sparingly, so the coach never chatters:
/// - never within `WorkoutCoach.minGap` of anything else said, before or after (the script's next call included);
/// - at least `minSpacing` apart, the same hint at least `sameSpacing` apart, and each at most `perStep` times a step;
/// - only for a condition that has lasted (`settle` seconds, longer for steady riding), never in a step's first
///   seconds (getting going) or its last (it's nearly over anyway).
///
/// It's a value fed a reading each tick (`update`), so it can be tested without a ride.
public struct CoachHints: Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case next, cadenceUp, cadenceDown, spinUp, easeIn, holdIt, bringUp, easyNow
    }

    /// What the ride is doing now.
    public struct Reading: Sendable {
        /// Seconds into the workout.
        public var clock: Double
        /// Your power over the last few seconds, in watts.
        public var power: Double
        /// Your cadence, in rpm (0 when you're not pedalling).
        public var cadence: Double
        /// The watts the workout asks for now (with any Harder or Easier).
        public var target: Double
        /// Whether something holds the power at the target for you: ERG on a trainer that takes it, outside a free step.
        public var held: Bool

        public init(clock: Double, power: Double, cadence: Double, target: Double, held: Bool) {
            self.clock = clock
            self.power = power
            self.cadence = cadence
            self.target = target
            self.held = held
        }
    }

    public struct Hint: Equatable, Sendable {
        public let kind: Kind
        public let call: WorkoutCoach.Call
        public let at: Double
    }

    /// No two hints closer than this, in seconds.
    public static let minSpacing = 45.0
    /// The same hint again no sooner than this.
    public static let sameSpacing = 120.0
    /// Each hint at most this many times in a step.
    public static let perStep = 2
    /// How long a condition must last before it's worth a word.
    public static let settle = 10.0
    /// Nothing in a step's first or last seconds.
    public static let quietStart = 10.0
    public static let quietEnd = 12.0

    public let coach: WorkoutCoach
    private var workout: Workout { coach.workout }
    /// When anything was last said (a call or a hint), on the workout clock.
    private var lastSaid = -1000.0
    private var lastHint = -1000.0
    private var lastByKind: [Kind: Double] = [:]
    private var countInStep: [Kind: Int] = [:]
    /// Since when each condition has held, while it holds.
    private var since: [Kind: Double] = [:]
    private var step = -1
    /// Your power smoothed over about six seconds: a few seconds' power is too jumpy to pace by.
    private var smooth: Double?
    private var lastClock: Double?
    /// The step boundaries already announced.
    private var announced: Set<Int> = []

    /// `lastSaid`: when anything was last said, if a hint should keep clear of something said before it started.
    public init(_ coach: WorkoutCoach, lastSaid: Double = -1000) {
        self.coach = coach
        self.lastSaid = lastSaid
    }

    /// Something else was said at `clock` (a call of the script, a check-in): hints keep clear of it.
    public mutating func heard(at clock: Double) { lastSaid = max(lastSaid, clock) }

    /// The hint due now, if there is one. Feed it every tick, said or not: it keeps track of how long things have held.
    public mutating func update(_ r: Reading) -> Hint? {
        let w = workout
        guard !w.steps.isEmpty, !w.isTest, r.clock >= 0, r.clock < w.duration else { return nil }
        let dt = lastClock.map { min(max(r.clock - $0, 0), 2) } ?? 0
        lastClock = r.clock
        smooth = smooth.map { $0 + (r.power - $0) * min(dt / 6, 1) } ?? r.power
        let i = w.stepIndex(at: r.clock)
        if i != step {
            step = i
            countInStep = [:]
            since = [:]
        }
        let s = w.steps[i]
        let local = r.clock - w.starts[i], left = w.starts[i] + s.seconds - r.clock

        // What holds now, each with how long it has to have lasted.
        var holding: [(Kind, Double)] = []
        if let next = nextUp(i, left: left) { holding.append((next, 0)) }
        holding += cadenceHints(s, r)
        holding += paceHints(s, r, local: local)
        let now = Set(holding.map(\.0))
        for k in Kind.allCases where !now.contains(k) { since[k] = nil }
        for (k, _) in holding where since[k] == nil { since[k] = r.clock }

        // Room to speak: clear of anything said, of the script's calls either side, of the step's edges.
        guard r.clock - lastSaid >= WorkoutCoach.minGap, r.clock - lastHint >= Self.minSpacing,
              !coach.cues.contains(where: { abs($0.at - r.clock) < WorkoutCoach.minGap }) else { return nil }
        for (k, wait) in holding {
            guard let start = since[k], r.clock - start >= wait, r.clock - (lastByKind[k] ?? -1000) >= Self.sameSpacing else { continue }
            if k != .next {
                guard local >= Self.quietStart, left >= Self.quietEnd, (countInStep[k] ?? 0) < Self.perStep else { continue }
            }
            guard let call = words(k, s, i, r) else { continue }
            if k == .next { announced.insert(i) }
            countInStep[k, default: 0] += 1
            lastByKind[k] = r.clock
            lastHint = r.clock
            lastSaid = r.clock
            since[k] = nil
            return Hint(kind: k, call: call, at: r.clock)
        }
        return nil
    }

    // MARK: What holds

    /// Coming up next: 20 seconds or so before a change the script gives no warning of (nothing said in the half
    /// minute before it), into riding that's different enough to need saying. Not before a recovery or the cool-down:
    /// easing off needs no warning.
    private func nextUp(_ i: Int, left: Double) -> Kind? {
        let w = workout
        guard i + 1 < w.steps.count, !announced.contains(i), left <= 22, left > WorkoutCoach.minGap else { return nil }
        let s = w.steps[i], n = w.steps[i + 1]
        // A step with words of its own (a library workout's, a rider's file) was written with its warnings in.
        guard n.calls == nil, s.seconds >= 45, n.seconds >= 30, n.role != .cooldown, n.role != .rest else { return nil }
        let differs = abs(max(n.from, n.to) - max(s.from, s.to)) >= 0.05 || n.cadence != s.cadence || n.isFree != s.isFree
            || n.heartZone != s.heartZone
        guard differs else { return nil }
        let boundary = w.starts[i + 1]
        guard !coach.cues.contains(where: { $0.at > boundary - 30 && $0.at < boundary }) else { return nil }
        return .next
    }

    private func cadenceHints(_ s: WorkoutStep, _ r: Reading) -> [(Kind, Double)] {
        // Not pedalling, or a short burst: nothing to say.
        guard r.cadence > 20, s.seconds >= 40 else { return [] }
        if let want = s.cadence {
            if r.cadence < Double(want) - 8 { return [(.cadenceUp, Self.settle)] }
            if r.cadence > Double(want) + 10 { return [(.cadenceDown, Self.settle)] }
            return []
        }
        // No cadence asked for, but grinding a hard effort held in ERG: the load is kinder at a quicker cadence.
        if r.held, s.role == .work, max(s.from, s.to) >= 0.85, r.cadence < 65 { return [(.spinUp, 15)] }
        return []
    }

    private func paceHints(_ s: WorkoutStep, _ r: Reading, local: Double) -> [(Kind, Double)] {
        // Held at the target, or a sprint (flat out is the target): no pacing to do.
        guard !r.held, !s.isShortFree, s.cue != .sprint, r.target > 0, let p = smooth, p > 20 else { return [] }
        let ratio = p / r.target
        switch s.role {
        case .work where s.seconds >= 60:
            if ratio > 1.10, local < 90, s.seconds >= 180 { return [(.easeIn, 8)] }
            if ratio > 1.08 { return [(.holdIt, 12)] }
            if ratio < 0.90 { return [(.bringUp, 15)] }
        case .rest where s.seconds >= 45:
            if ratio > 1.3, p > r.target + 30 { return [(.easyNow, Self.settle)] }
        case .steady where s.seconds >= 120 && !s.isFree:
            if ratio > 1.12 { return [(.holdIt, 20)] }
            if ratio < 0.85 { return [(.bringUp, 20)] }
        default:
            break
        }
        return []
    }

    // MARK: The words

    private func words(_ k: Kind, _ s: WorkoutStep, _ i: Int, _ r: Reading) -> WorkoutCoach.Call? {
        let target = Int(r.target.rounded())
        let p = Int((smooth ?? r.power).rounded())
        let rpm = Int(r.cadence.rounded())
        switch k {
        case .next:
            guard i + 1 < workout.steps.count else { return nil }
            let n = workout.steps[i + 1]
            return .info("COMING UP", WorkoutCoach.describe(n), say: "Coming up: " + Self.spoken(n) + ".")
        case .cadenceUp:
            guard let want = s.cadence else { return nil }
            return .push("CADENCE UP", "\(want) rpm asked · you're on \(rpm)", say: "Cadence up. Find \(want).")
        case .cadenceDown:
            guard let want = s.cadence else { return nil }
            return .info("EASE THE CADENCE", "\(want) rpm asked · you're on \(rpm)", say: "Ease the cadence back to \(want).")
        case .spinUp:
            return .info("SPIN IT UP", "Over 80 rpm makes the load kinder", say: "Spin it up a little. The load's kinder over eighty.")
        case .easeIn:
            return .info("EASE INTO IT", "\(target) W is the target · settle there", say: "Ease into it. Settle at the target.")
        case .holdIt:
            return s.role == .work
                ? .push("HOLD IT", "A touch over · \(target) W is plenty", say: "Hold it there. Don't chase more.")
                : .info("STEADY", "\(target) W is the pace today", say: "Steady. Hold the pace you were given.")
        case .bringUp:
            return .push("BRING IT UP", "\(target) W asked · you're on \(p) W", say: "Bring it up a little, to the target.")
        case .easyNow:
            return .relax("EASY NOW", "Recovery · under \(target + 10) W", say: "Easy now. Let the legs recover.")
        }
    }

    /// A step as it's said aloud: "4 minutes v o 2, at 110 percent, 95 r p m".
    static func spoken(_ s: WorkoutStep) -> String {
        let length = s.seconds >= 60 && s.seconds.truncatingRemainder(dividingBy: 60) == 0
            ? "\(Int(s.seconds / 60)) minute\(s.seconds == 60 ? "" : "s")" : "\(Int(s.seconds)) seconds"
        let level = s.isFree ? "ridden free" : s.heartZone.map { "in heart zone \($0)" } ?? "at \(Int((max(s.from, s.to) * 100).rounded())) percent"
        let label = s.label.replacingOccurrences(of: "VO₂", with: "V O 2")
        return "\(length) \(label.lowercased()), \(level)" + (s.cadence.map { ", \($0) r p m" } ?? "")
    }
}

// MARK: - Heart-rate zones

extension CoachHints {
    /// One tick of riding in a heart-rate zone (`WorkoutStep.heartZone`): a factor on the step's power that comes down
    /// quickly while your heart rate is over the zone, and goes up slowly while it's well under it (heart rate lags the
    /// legs by half a minute or more). Between 0.5 and 1.25 of the step's power. `dt` in seconds.
    public static func zoneFactor(current: Double, heartRate: Double, zone: ClosedRange<Int>, dt: Double) -> Double {
        var next = current
        let over = heartRate - Double(zone.upperBound)
        let under = Double(zone.lowerBound) - heartRate
        if over > 0.5 { next -= min(0.003 + over * 0.0012, 0.015) * dt }
        else if under > 3 { next += min(0.001 + under * 0.0003, 0.004) * dt }
        return next.clamped(0.5, 1.25)
    }
}
