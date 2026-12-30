import Foundation

/// The glowing gantry across the road where a workout's next stage begins: you ride through it as the stage changes.
/// Its colour says what the new stage is: red into a tough stretch, yellow into an easier one between them, green into
/// the cool-down. Only your own ride shows it: a workout runs on your own clock, so in a group workout each phone shows
/// its own rider's.
///
/// A workout runs on the clock, not the road, so where the change will come is a forecast: the distance you'll ride in
/// the time left, at your speed smoothed over a few seconds. The gantry goes up once the change is `lead` seconds away and
/// your speed is steady (setting off, the smoothed speed trails the real one and the forecast would fall short). After that it's moved only gently as your speed changes (a fifth of your own speed at most, a little more while it's
/// far off and small), and not at all in its last few seconds, so it doesn't jump about. Once you've ridden through it
/// (or the change has come and gone without you), it comes down.
///
/// One at a time: the next gantry goes up only once the last is down, and never so late that it would spring up at your
/// wheel (`minLead`). Changes closer together than `minGap` keep the ones that matter: every effort's start and the
/// cool-down, then the easy stretches where there's room. So a set of 20 s efforts with 10 s between (a Tabata) has a red
/// gantry at the start of each effort, not one every ten seconds, and 30 s on, 30 s off has a red and a yellow in turn.
///
/// A plain value with no clock or road of its own: the ride feeds it the workout's clock and how far you've ridden
/// (`update`), and draws what it says (`Shown`).
public struct WorkoutGantry: Sendable {
    /// What the stage a gantry opens is: its colour.
    public enum Kind: Int, Sendable, CaseIterable {
        /// Into a tough stretch: red.
        case tough
        /// Into an easier stretch between the tough ones (a recovery, steady riding, the warm-up): yellow.
        case easy
        /// Into the cool-down: green.
        case coolDown
    }

    /// A stage change that gets a gantry: when it comes (seconds into the session) and what it opens.
    public struct Mark: Sendable, Equatable {
        public init(at: Double, kind: Kind) {
            self.at = at
            self.kind = kind
        }

        public var at: Double
        public var kind: Kind
    }

    /// The gantry as it stands: the change it marks (its time, which is also which gantry it is), its colour, and where
    /// it stands (in the distance the ride gave `update`).
    public struct Shown: Sendable, Equatable {
        public init(at: Double, kind: Kind, distance: Double) {
            self.at = at
            self.kind = kind
            self.distance = distance
        }

        public var at: Double
        public var kind: Kind
        public var distance: Double
    }

    // MARK: When

    /// How long before a change its gantry goes up, in seconds.
    public static let lead = 30.0
    /// No gantry for a change closer than this when it could first go up (just after the last one came down, or a step
    /// skipped): it would spring up a few metres in front of you.
    public static let minLead = 8.0
    /// Changes closer together than this keep only the one that matters most (`spaced`).
    public static let minGap = 20.0
    /// How far past a gantry (metres) you are before it comes down: far enough that the camera behind you is through it too.
    public static let passMargin = 15.0
    /// How long after its change a gantry you haven't reached comes down (you stopped short, or slowed right down).
    public static let lateBy = 3.0
    /// Seconds over which your speed is smoothed for the forecast.
    static let smoothing = 4.0
    /// Held still in its last seconds, or this close: it's moved only while it's small in the distance.
    static let holdTime = 4.0
    static let holdDistance = 35.0
    /// The forecast never assumes you're slower than this (m/s), so a gantry never goes up at your wheel as you set off.
    static let slowest = 1.5
    /// A gantry goes up only while you're moving (this many m/s at least) and your speed is steady: the last tick's within
    /// `settled` (m/s) or 15% of the smoothed speed.
    static let moving = 2.5
    static let settled = 0.6

    // MARK: The colour of a stage

    /// Tough (red): an effort (a `work` step, or a step of the ramp test) at tempo or harder (76% of FTP, where Bikar's
    /// power zones put tempo), or any step at 88% or more (sweet spot and up, where Bikar's importer draws the line
    /// between an effort and steady riding: a warm-up's opener). The cool-down is green. Everything else is yellow: a
    /// recovery, steady riding, the warm-up, and an easy effort (a recovery ride's spin-up, a cadence drill at endurance
    /// power).
    public static func kind(of s: WorkoutStep) -> Kind {
        kind(effort: s.role == .work || s.role == .ramp, coolDown: s.role == .cooldown, top: max(s.from, s.to))
    }

    static func kind(effort: Bool, coolDown: Bool, top: Double) -> Kind {
        if coolDown { return .coolDown }
        if top >= 0.88 || (effort && top >= PowerZone.z3.floor - 1e-9) { return .tough }
        return .easy
    }

    // MARK: Which changes

    /// A workout's changes that get a gantry: the start of every step after the first, kept `minGap` apart (`spaced`).
    public static func marks(_ w: Workout) -> [Mark] {
        var out: [Mark] = []
        for i in w.steps.indices.dropFirst() where w.steps[i].seconds >= 0.5 {
            out.append(Mark(at: w.starts[i], kind: kind(of: w.steps[i])))
        }
        return spaced(out)
    }

    /// A group workout's changes (`EventSpec.workoutPct`, stage by stage): the end of its five-minute warm-up, each block
    /// of its session, and its five-minute cool-down.
    public static func marks(groupWorkout e: EventSpec) -> [Mark] {
        guard let style = e.workout else { return [] }
        let total = Double(max(e.minutes, 30)) * 60
        let warm = 300.0, cool = 300.0
        let (blocks, _) = CourseGenerator.intervals(style, main: total - warm - cool, scale: 1)
        var out: [Mark] = []
        var at = warm
        for b in blocks where b.duration >= 0.5 {
            out.append(Mark(at: at, kind: kind(effort: b.kind == .effort, coolDown: false, top: b.pct)))
            at += b.duration
        }
        // Anything the blocks leave before the cool-down is ridden easy (60%).
        if at < total - cool - 0.5 { out.append(Mark(at: at, kind: .easy)) }
        out.append(Mark(at: total - cool, kind: .coolDown))
        return spaced(out)
    }

    /// Keeps changes at least `minGap` apart where they crowd, keeping what matters: the cool-down always, then the start
    /// of each effort (the earlier of two close together), then the easy stretches where nothing else is near.
    public static func spaced(_ marks: [Mark]) -> [Mark] {
        let inOrder = marks.sorted { $0.at < $1.at }
        var kept = inOrder.filter { $0.kind == .coolDown }
        for m in inOrder where m.kind == .tough && !kept.contains(where: { $0.kind == .tough && abs($0.at - m.at) < minGap }) {
            kept.append(m)
        }
        for m in inOrder where m.kind == .easy && !kept.contains(where: { abs($0.at - m.at) < minGap }) {
            kept.append(m)
        }
        return kept.sorted { $0.at < $1.at }
    }

    // MARK: Riding

    public init() {}

    /// The gantry up now, if any.
    public private(set) var shown: Shown?
    /// Your speed, smoothed (metres a second of the clock), once there's been a tick to measure it.
    public private(set) var speed: Double?
    /// Your speed over the last tick alone.
    private var latest = 0.0
    private var last: (t: Double, d: Double)?
    /// The latest change already dealt with (its gantry up and down, or let go as too close): never put up again.
    private var doneUpTo = -Double.infinity

    /// A tick of riding: the workout's changes (`marks`, worked out again when the workout changes: a step skipped,
    /// stretched or repeated), its clock now (seconds into the session) and how far you've ridden (any distance that only
    /// grows: the gantry's own is in the same). Returns the gantry to draw. Ticks where the clock stands still (paused)
    /// change nothing.
    @discardableResult
    public mutating func update(_ marks: [Mark], clock t: Double, distance d: Double) -> Shown? {
        var dt = 0.0
        if let l = last {
            dt = t - l.t
            if dt > 0 {
                let v = max(d - l.d, 0) / dt
                speed = speed.map { $0 + (v - $0) * (1 - exp(-dt / Self.smoothing)) } ?? v
                latest = v
            }
        }
        if last == nil || dt > 0 { last = (t, d) }
        let v = max(speed ?? 0, Self.slowest)

        if var g = shown {
            // Still the workout's change (not skipped, moved or changed), not yet ridden through, and not long gone?
            let still = marks.contains { abs($0.at - g.at) < 0.5 && $0.kind == g.kind }
            let passed = d >= g.distance + Self.passMargin
            let late = t >= g.at + Self.lateBy && d < g.distance
            if passed || late {
                doneUpTo = max(doneUpTo, g.at)
                shown = nil
            } else if !still {
                // The workout changed under it: whatever now comes next gets its own gantry.
                shown = nil
            } else {
                let left = g.at - t
                if dt > 0, left > Self.holdTime, g.distance - d > Self.holdDistance {
                    // Towards where you'll be now, but only gently: at a fifth of your speed, or a fortieth of the way to
                    // it a second while it's far off and small (whichever is more).
                    let target = d + v * left
                    let most = max(1.0, 0.2 * v, 0.025 * (g.distance - d)) * dt
                    g.distance += min(max(target - g.distance, -most), most)
                }
                shown = g
            }
        }
        // A new one, once you're moving and your speed has settled (setting off, the smoothed speed trails the real one and
        // the forecast would fall short; stopped, there's nothing to forecast with): wait, and let the change go if it
        // doesn't settle in time.
        if shown == nil, let s = speed, let next = marks.first(where: { $0.at > t && $0.at > doneUpTo + 0.5 }) {
            let left = next.at - t
            if left < Self.minLead {
                doneUpTo = max(doneUpTo, next.at)
            } else if left <= Self.lead, s >= Self.moving, abs(latest - s) <= max(Self.settled, 0.15 * s) {
                shown = Shown(at: next.at, kind: next.kind, distance: d + v * left)
            }
        }
        return shown
    }
}
