import Foundation

/// A workout as you build it: a list of blocks, turned into steps when it's saved.
///
/// Blocks are a warm-up, steady riding, intervals (in one or more sets), sprints, a ramp, a free ride and a cool-down.
/// A block's target is a share of FTP, watts or a heart-rate zone (`Target`); watts are turned into a share of the FTP
/// the workout is built at, so a saved workout scales with your threshold like every other one, and a heart-rate zone
/// rides at the zone's usual power with the ride moving it to keep your heart rate in the zone (`WorkoutStep.heartZone`).
public struct WorkoutDraft: Codable, Hashable, Sendable {
    public struct Block: Identifiable, Codable, Hashable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
            case warmup, steady, intervals, sprints, ramp, freeRide, cooldown
            public var id: String { rawValue }

            public var title: String {
                switch self {
                case .warmup: tr("Warm-up", comment: "Workout builder: a kind of block. Under 16 characters.")
                case .steady: tr("Steady block", comment: "Workout builder: a kind of block, riding at one level. Under 16 characters.")
                case .intervals: tr("Intervals", comment: "Workout builder: a kind of block, repeated efforts. Under 16 characters.")
                case .sprints: tr("Sprints", comment: "Workout builder: a kind of block. Under 16 characters.")
                case .ramp: tr("Ramp", comment: "Workout builder: a kind of block whose target rises or falls steadily. Under 16 characters.")
                case .freeRide: tr("Free ride", comment: "Workout builder: a kind of block ridden without a held target. Under 16 characters.")
                case .cooldown: tr("Cool-down", comment: "Workout builder: a kind of block. Under 16 characters.")
                }
            }

            public var symbol: String {
                switch self {
                case .warmup: "sunrise.fill"
                case .steady: "equal.circle.fill"
                case .intervals: "square.stack.3d.up.fill"
                case .sprints: "bolt.fill"
                case .ramp: "chart.line.uptrend.xyaxis"
                case .freeRide: "wind"
                case .cooldown: "sunset.fill"
                }
            }

            /// The ways this kind's target can be set. A heart-rate zone needs a few minutes to settle, so it's for
            /// steady riding and intervals; warm-ups, cool-downs and free rides are set as a share of FTP.
            public var targets: [Target] {
                switch self {
                case .steady, .intervals: [.ftp, .watts, .heart]
                case .sprints, .ramp: [.ftp, .watts]
                case .warmup, .cooldown, .freeRide: [.ftp]
                }
            }

            /// Whether the block can ask for a cadence.
            public var takesCadence: Bool { [.steady, .intervals, .ramp, .freeRide].contains(self) }
        }

        /// How a block's target is set.
        public enum Target: String, Codable, CaseIterable, Identifiable, Sendable {
            case ftp, watts, heart
            public var id: String { rawValue }

            public var title: String {
                switch self {
                case .ftp: tr("% FTP", comment: "Workout builder: set a block's target as a share of FTP. Under 10 characters.")
                case .watts: tr("Watts", comment: "Workout builder: set a block's target in watts. Under 10 characters.")
                case .heart: tr("Heart zone", comment: "Workout builder: set a block's target as a heart-rate zone. Under 12 characters.")
                }
            }
        }

        public var id = UUID()
        public var kind: Kind
        /// Warm-up, steady, ramp, free ride and cool-down: how long, in seconds.
        public var seconds: Double = 300
        /// The target, as a fraction of FTP (a ramp and a warm-up climb to it; a cool-down falls from it; a free ride's
        /// is only something to aim at).
        public var pct: Double = 0.7
        /// A ramp's starting target.
        public var fromPct: Double = 0.6
        /// Intervals and sprints: how many, how long each is, and the easy riding between them.
        public var reps: Int = 4
        public var onSeconds: Double = 240
        public var offSeconds: Double = 180
        public var offPct: Double = 0.5
        /// A cadence to aim for in the efforts or the steady block (0: none).
        public var cadence: Int = 0
        /// How the target is set: `pct`, `watts` (and `fromWatts` for a ramp's start), or `heartZone`.
        public var target: Target = .ftp
        public var watts: Int = 200
        public var fromWatts: Int = 150
        /// A heart-rate zone, 1 to 5 (`HeartZone`).
        public var heartZone: Int = 2
        /// Intervals: how many sets of `reps`, and the easy riding between the sets.
        public var sets: Int = 1
        public var setRestSeconds: Double = 300

        public init(kind: Kind, seconds: Double = 300, pct: Double = 0.7, fromPct: Double = 0.6, reps: Int = 4, onSeconds: Double = 240,
                    offSeconds: Double = 180, offPct: Double = 0.5, cadence: Int = 0) {
            self.kind = kind
            self.seconds = seconds
            self.pct = pct
            self.fromPct = fromPct
            self.reps = reps
            self.onSeconds = onSeconds
            self.offSeconds = offSeconds
            self.offPct = offPct
            self.cadence = cadence
        }

        /// Read field by field, so a block saved before a field existed still reads, with the field's default.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decode(Kind.self, forKey: .kind)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? seconds
            pct = try c.decodeIfPresent(Double.self, forKey: .pct) ?? pct
            fromPct = try c.decodeIfPresent(Double.self, forKey: .fromPct) ?? fromPct
            reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? reps
            onSeconds = try c.decodeIfPresent(Double.self, forKey: .onSeconds) ?? onSeconds
            offSeconds = try c.decodeIfPresent(Double.self, forKey: .offSeconds) ?? offSeconds
            offPct = try c.decodeIfPresent(Double.self, forKey: .offPct) ?? offPct
            cadence = try c.decodeIfPresent(Int.self, forKey: .cadence) ?? cadence
            target = try c.decodeIfPresent(Target.self, forKey: .target) ?? target
            watts = try c.decodeIfPresent(Int.self, forKey: .watts) ?? watts
            fromWatts = try c.decodeIfPresent(Int.self, forKey: .fromWatts) ?? fromWatts
            heartZone = try c.decodeIfPresent(Int.self, forKey: .heartZone) ?? heartZone
            sets = try c.decodeIfPresent(Int.self, forKey: .sets) ?? sets
            setRestSeconds = try c.decodeIfPresent(Double.self, forKey: .setRestSeconds) ?? setRestSeconds
        }

        public static func new(_ kind: Kind) -> Block {
            switch kind {
            case .warmup: Block(kind: kind, seconds: 480, pct: 0.72)
            case .steady: Block(kind: kind, seconds: 600, pct: 0.7)
            case .intervals: Block(kind: kind, pct: 1.0, reps: 4, onSeconds: 240, offSeconds: 180)
            case .sprints: Block(kind: kind, pct: 1.7, reps: 6, onSeconds: 15, offSeconds: 105)
            case .ramp: Block(kind: kind, seconds: 300, pct: 1.0, fromPct: 0.7)
            case .freeRide: Block(kind: kind, seconds: 600, pct: 0.65)
            case .cooldown: Block(kind: kind, seconds: 300, pct: 0.6)
            }
        }

        /// How long the block runs.
        public var duration: Double {
            switch kind {
            case .intervals:
                let set = Double(max(reps, 1)) * onSeconds + Double(max(reps - 1, 0)) * offSeconds
                return Double(max(sets, 1)) * set + Double(max(sets - 1, 0)) * setRestSeconds
            case .sprints: return Double(max(reps, 1)) * onSeconds + Double(max(reps - 1, 0)) * offSeconds
            default: return seconds
            }
        }

        /// The block's target as a fraction of FTP, however it's set: watts as a share of `ftp`, a heart-rate zone at
        /// the zone's usual power.
        public func level(ftp: Double) -> Double {
            Self.clampLevel(level(pct, watts, ftp: ftp))
        }

        /// A ramp's starting target as a fraction of FTP.
        public func fromLevel(ftp: Double) -> Double {
            Self.clampLevel(level(fromPct, fromWatts, ftp: ftp))
        }

        private func level(_ pct: Double, _ watts: Int, ftp: Double) -> Double {
            switch target {
            case .ftp: pct
            case .watts: Double(watts) / max(ftp, 1)
            case .heart: HeartZone(rawValue: heartZone)?.typicalPower ?? 0.65
            }
        }

        /// Inside what a workout file holds (20% to 300% of FTP).
        static func clampLevel(_ x: Double) -> Double { x.clamped(0.2, 3.0) }

        /// Switches how the target is set, carrying the target across at `ftp`: 72% becomes 180 W at 250 W, and back.
        public mutating func setTarget(_ t: Target, ftp: Double) {
            guard t != target, kind.targets.contains(t) else { return }
            let now = level(ftp: ftp), start = fromLevel(ftp: ftp)
            target = t
            switch t {
            case .ftp:
                pct = (now * 100).rounded() / 100
                fromPct = (start * 100).rounded() / 100
            case .watts:
                watts = Int((now * ftp / 5).rounded()) * 5
                fromWatts = Int((start * ftp / 5).rounded()) * 5
            case .heart:
                heartZone = HeartZone.allCases.min { abs($0.typicalPower - now) < abs($1.typicalPower - now) }?.rawValue ?? 2
            }
        }

        /// The target in words: "72%", "180 W", "heart zone 2".
        public func levelText(ftp: Double) -> String {
            switch target {
            case .ftp: return "\(Int((pct * 100).rounded()))%"
            case .watts: return "\(watts) W"
            case .heart: return tr("heart zone \(heartZone)", comment: "Workout builder: a block's target. %lld is a heart-rate zone, 1 to 5.")
            }
        }

        /// "4 × 4:00 at 100%, 3:00 easy".
        public func summary(ftp: Double) -> String {
            let p = levelText(ftp: ftp)
            let rpm = cadence > 0 && kind.takesCadence ? " · " + tr("\(cadence) rpm", comment: "Workout builder: a cadence. %lld is revolutions a minute.") : ""
            switch kind {
            case .warmup:
                return tr("\(Format.clock(seconds)) up to \(p)", comment: "Workout builder: a warm-up block. The first %@ is a time (8:00), the second a target (72%).")
            case .steady:
                return tr("\(Format.clock(seconds)) at \(p)", comment: "Workout builder: a steady block. The first %@ is a time (10:00), the second a target (70%, 180 W or heart zone 2).") + rpm
            case .intervals:
                let line = tr("\(reps) × \(Format.clock(onSeconds)) at \(p), \(Format.clock(offSeconds)) easy",
                              comment: "Workout builder: an intervals block. %lld is how many, then the effort's time, its target and the easy time between.")
                guard sets > 1 else { return line + rpm }
                return tr("\(sets) sets of \(line)", comment: "Workout builder: intervals in sets. %lld is how many sets, %@ the line for one set (4 × 4:00 at 100%, 3:00 easy).") + rpm
            case .sprints:
                return tr("\(reps) × \(Int(onSeconds)) s flat out, \(Format.clock(offSeconds)) easy",
                          comment: "Workout builder: a sprints block. %lld is how many, then each sprint's seconds, then the easy time between.")
            case .ramp:
                let from = target == .watts ? "\(fromWatts) W" : "\(Int((fromPct * 100).rounded()))%"
                return tr("\(Format.clock(seconds)) from \(from) to \(p)", comment: "Workout builder: a ramp block. The time, then the target at its start and at its end.") + rpm
            case .freeRide:
                return tr("\(Format.clock(seconds)) ridden free", comment: "Workout builder: a free-ride block, with no target held. %@ is a time.") + rpm
            case .cooldown:
                return tr("\(Format.clock(seconds)) down from \(p)", comment: "Workout builder: a cool-down block. The time, then the target it starts at.")
            }
        }

        /// The label a step at this level carries: its zone's name ("Endurance" for a heart-rate zone 2 block, ridden at
        /// that zone's usual power).
        func label(_ level: Double) -> String { Workout.zoneLabel(level) }
    }

    public var name = "My workout"
    public var blocks: [Block] = [.new(.warmup), .new(.intervals), .new(.cooldown)]

    public var duration: Double { blocks.reduce(0) { $0 + $1.duration } }

    /// The workout these blocks make, at threshold `ftp` (for blocks set in watts). Each set of intervals or sprints is
    /// a set of its own.
    public func build(id: String, ftp: Double = 250) -> Workout {
        var steps: [WorkoutStep] = []
        var set = 0
        for b in blocks {
            let cadence = b.cadence > 0 && b.kind.takesCadence ? b.cadence : nil
            let p = b.level(ftp: ftp)
            let zone = b.target == .heart ? b.heartZone : nil
            switch b.kind {
            case .warmup:
                steps.append(WorkoutStep(role: .warmup, seconds: b.seconds, from: min(0.45, p), to: p, label: "Warm up"))
            case .steady:
                var s = WorkoutStep(role: .steady, seconds: b.seconds, from: p, to: p, cadence: cadence, label: b.label(p))
                s.heartZone = zone
                steps.append(s)
            case .ramp:
                steps.append(WorkoutStep(role: .steady, seconds: b.seconds, from: b.fromLevel(ftp: ftp), to: p, cadence: cadence, label: "Ramp"))
            case .freeRide:
                steps.append(WorkoutStep(role: .steady, seconds: b.seconds, from: p, to: p, cadence: cadence, label: "Free ride", free: true))
            case .cooldown:
                steps.append(WorkoutStep(role: .cooldown, seconds: b.seconds, from: p, to: min(0.4, p), label: "Cool down"))
            case .intervals, .sprints:
                let sprint = b.kind == .sprints
                let sets = sprint ? 1 : max(b.sets, 1)
                for k in 0..<sets {
                    set += 1
                    for r in 0..<max(b.reps, 1) {
                        var s = WorkoutStep(role: .work, seconds: b.onSeconds, from: p, to: p, cue: sprint ? .sprint : .effort,
                                            cadence: sprint ? nil : cadence, label: sprint ? "Sprint" : b.label(p),
                                            free: sprint && b.onSeconds <= 30 ? true : nil, set: set)
                        s.heartZone = sprint ? nil : zone
                        steps.append(s)
                        if r < b.reps - 1, b.offSeconds > 0 {
                            steps.append(WorkoutStep(role: .rest, seconds: b.offSeconds, from: b.offPct, to: b.offPct, label: "Easy"))
                        }
                    }
                    if k < sets - 1, b.setRestSeconds > 0 {
                        steps.append(WorkoutStep(role: .rest, seconds: b.setRestSeconds, from: b.offPct, to: b.offPct, label: "Easy"))
                    }
                }
            }
        }
        let w = Workout(id: id, name: name.isEmpty ? "My workout" : name, focus: .mixed, summary: "", steps: Workout.numbered(steps), origin: .built)
        return w.described()
    }

    public init(name: String = "My workout", blocks: [Block] = [.new(.warmup), .new(.intervals), .new(.cooldown)]) {
        self.name = name
        self.blocks = blocks
    }
}

extension Workout {
    /// A name for a level of effort: "Threshold" for 100%.
    public static func zoneLabel(_ pct: Double) -> String {
        switch pct {
        case ..<0.56: "Easy"
        case ..<0.76: "Endurance"
        case ..<0.88: "Tempo"
        case ..<0.95: "Sweet spot"
        case ..<1.06: "Threshold"
        case ..<1.21: "VO₂"
        default: "Anaerobic"
        }
    }

    /// The kind of session these steps are, from where the work is done.
    public static func focus(of steps: [WorkoutStep]) -> Focus {
        let work = steps.filter { $0.role == .work }
        guard !work.isEmpty else {
            let top = steps.map { max($0.from, $0.to) }.max() ?? 0.6
            return top < 0.6 ? .recovery : (top < 0.78 ? .endurance : .tempo)
        }
        var time: [Focus: Double] = [:]
        for s in work {
            let f: Focus
            if s.cue == .sprint || s.isFree { f = .sprint }
            else if s.cue == .climb { f = .climbing }
            else {
                switch max(s.from, s.to) {
                case ..<0.76: f = .endurance
                case ..<0.88: f = .tempo
                case ..<0.95: f = .sweetSpot
                case ..<1.06: f = .threshold
                case ..<1.21: f = .vo2
                default: f = .anaerobic
                }
            }
            // Short efforts count for more than their seconds, or a sprint session would read as endurance.
            time[f, default: 0] += max(s.seconds, 60)
        }
        return time.max { $0.value < $1.value }?.key ?? .mixed
    }

    /// The same workout with its focus and one-line summary worked out from its steps (for one you've imported or
    /// built, which come without them).
    public func described() -> Workout {
        let work = steps.filter { $0.role == .work }
        var line = summary
        if line.isEmpty {
            if work.isEmpty {
                line = "\(minutes) min of steady riding"
            } else {
                let longest = work.map(\.seconds).max() ?? 0
                let top = work.map { max($0.from, $0.to) }.max() ?? 1
                line = "\(work.count) effort\(work.count == 1 ? "" : "s") of up to \(Format.clock(longest)), to \(Int((top * 100).rounded()))%"
            }
        }
        return Workout(id: id, name: name, focus: focus == .mixed || focus == .test ? Workout.focus(of: steps) : focus,
                       summary: line, steps: steps, origin: origin, note: note, finish: finish)
    }
}
