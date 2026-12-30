import Foundation

/// A structured session for Workout mode: a warm-up, sets of efforts and a cool-down, timed in seconds rather
/// than metres, so every interval lasts exactly what it says whatever the road does. Power targets are fractions
/// of your FTP and the trainer holds them in ERG; the route you pick is the scenery.
public struct Workout: Identifiable, Hashable, Sendable {
    /// The kind of session: the library's main tag, what plans ask for (`WorkoutFile.focusName` spells it as files and
    /// plans do), and the menu's filter. `test` is the ramp test and the library's other fitness tests.
    public enum Focus: String, CaseIterable, Identifiable, Sendable, Codable {
        case recovery, endurance, tempo, sweetSpot, threshold, vo2, anaerobic, sprint, cadence, climbing, mixed, test
        public var id: String { rawValue }

        /// The kinds you train with (everything but the fitness tests).
        public static let training: [Focus] = allCases.filter { $0 != .test }

        public var title: String {
            switch self {
            case .recovery: tr("Recovery", comment: "Workouts: a kind of session. Under 14 characters.")
            case .endurance: tr("Endurance", comment: "Workouts: a kind of session. Under 14 characters.")
            case .tempo: tr("Tempo", comment: "Workouts: a kind of session. Under 14 characters.")
            case .sweetSpot: tr("Sweet spot", comment: "Workouts: a kind of session, just under threshold. Under 14 characters.")
            case .threshold: tr("Threshold", comment: "Workouts: a kind of session. Under 14 characters.")
            case .vo2: tr("VO₂ max", comment: "Workouts: a kind of session. Under 14 characters.")
            case .anaerobic: tr("Anaerobic", comment: "Workouts: a kind of session. Under 14 characters.")
            case .sprint: tr("Sprints", comment: "Workouts: a kind of session. Under 14 characters.")
            case .cadence: tr("Cadence", comment: "Workouts: a kind of session, pedalling-speed drills. Under 14 characters.")
            case .climbing: tr("Climbing", comment: "Workouts: a kind of session. Under 14 characters.")
            case .mixed: tr("Race sim", comment: "Workouts: a kind of session that rides like a race. Under 14 characters.")
            case .test: tr("FTP test", comment: "Workouts: a kind of session that measures your threshold. Under 14 characters.")
            }
        }

        public var symbol: String {
            switch self {
            case .recovery: "leaf.fill"
            case .endurance: "road.lanes"
            case .tempo: "metronome.fill"
            case .sweetSpot: "drop.fill"
            case .threshold: "gauge.with.dots.needle.67percent"
            case .vo2: "lungs.fill"
            case .anaerobic: "flame.fill"
            case .sprint: "bolt.fill"
            case .cadence: "arrow.triangle.2.circlepath"
            case .climbing: "mountain.2.fill"
            case .mixed: "flag.checkered"
            case .test: "chart.line.uptrend.xyaxis"
            }
        }

        /// Why you'd ride it: what this kind of session builds.
        public var why: String {
            switch self {
            case .recovery: tr("Easy spinning moves blood through tired legs without adding fatigue, so tomorrow's session goes better.", comment: "Workouts: why you'd ride a recovery session.")
            case .endurance: tr("Steady riding builds the aerobic base everything else sits on, and teaches your body to burn fat.", comment: "Workouts: why you'd ride an endurance session.")
            case .tempo: tr("Tempo is comfortably hard: it builds the strength to hold a firm pace for a long time.", comment: "Workouts: why you'd ride a tempo session.")
            case .sweetSpot: tr("Just under threshold is the best return on your time: nearly the benefit of threshold work for much less fatigue.", comment: "Workouts: why you'd ride a sweet spot session.")
            case .threshold: tr("Riding at threshold raises the power you can hold for an hour, which lifts everything below it.", comment: "Workouts: why you'd ride a threshold session.")
            case .vo2: tr("Short, very hard efforts raise your aerobic ceiling: the most oxygen your body can use.", comment: "Workouts: why you'd ride a VO2 max session.")
            case .anaerobic: tr("Repeated efforts well above threshold train you to go deep, recover and go again.", comment: "Workouts: why you'd ride an anaerobic session.")
            case .sprint: tr("Flat-out sprints build peak power and the nerve to use it. The long recoveries are part of the session.", comment: "Workouts: why you'd ride a sprint session.")
            case .cadence: tr("Drills at quick and slow cadences make your pedal stroke smooth at any speed, so you can spin when a race asks for it.", comment: "Workouts: why you'd ride a cadence session.")
            case .climbing: tr("Sustained efforts at a low cadence build the strength for long climbs.", comment: "Workouts: why you'd ride a climbing session.")
            case .mixed: tr("Attacks, chases and a sprint in one session: practice for the changes of pace in a race.", comment: "Workouts: why you'd ride a race simulation.")
            case .test: tr("A test finds your threshold, so every target in Bikar is set right for you.", comment: "Workouts: why you'd ride an FTP test.")
            }
        }

        /// What it should feel like while you ride it.
        public var feel: String {
            switch self {
            case .recovery: tr("It should feel almost too easy. If you're breathing hard, back off.", comment: "Workouts: how a recovery session should feel.")
            case .endurance: tr("You should be able to talk in full sentences the whole way.", comment: "Workouts: how an endurance session should feel.")
            case .tempo: tr("Steady and firm: you can speak, but only a few words at a time.", comment: "Workouts: how a tempo session should feel.")
            case .sweetSpot: tr("Hard but under control. You should finish each block knowing you could have done a little more.", comment: "Workouts: how a sweet spot session should feel.")
            case .threshold: tr("On the limit of what you can sustain. Breathing deep and steady, legs burning but holding.", comment: "Workouts: how a threshold session should feel.")
            case .vo2: tr("Very hard. By the last minute of each effort you should be counting the seconds.", comment: "Workouts: how a VO2 max session should feel.")
            case .anaerobic: tr("Each effort hurts and the recoveries feel too short. That's the point.", comment: "Workouts: how an anaerobic session should feel.")
            case .sprint: tr("Everything you have, every time. Spin easy in between until you're ready to go again.", comment: "Workouts: how a sprint session should feel.")
            case .cadence: tr("Light on the lungs, busy on the legs. No bouncing in the saddle when it's quick, no rocking when it's slow.", comment: "Workouts: how a cadence session should feel.")
            case .climbing: tr("Heavy on the legs rather than the lungs. Stay seated and keep the pedal stroke round.", comment: "Workouts: how a climbing session should feel.")
            case .mixed: tr("Uneven and unpredictable. Sit in when it's easy and commit when it's hard.", comment: "Workouts: how a race simulation should feel.")
            case .test: tr("Pace it evenly and finish empty. Ride it fresh, not the day after a hard session.", comment: "Workouts: how an FTP test should feel.")
            }
        }
    }

    /// How long a session is, in the bands the menu filters by.
    public enum LengthBand: Int, CaseIterable, Identifiable, Sendable {
        /// Up to 30 minutes, about 45, about an hour, 75 to 90 minutes, and longer.
        case short, medium, hour, long, epic
        public var id: Int { rawValue }

        public static func of(minutes: Int) -> LengthBand {
            switch minutes {
            case ..<36: .short
            case ..<53: .medium
            case ..<68: .hour
            case ..<100: .long
            default: .epic
            }
        }

        /// The chip in the menu.
        public var title: String {
            switch self {
            case .short: tr("≤ 30 MIN", comment: "Workouts menu: a length filter, sessions of up to 30 minutes. Under 10 characters.")
            case .medium: tr("45 MIN", comment: "Workouts menu: a length filter, sessions of about 45 minutes. Under 10 characters.")
            case .hour: tr("1 H", comment: "Workouts menu: a length filter, sessions of about an hour. Under 10 characters.")
            case .long: tr("75–90 MIN", comment: "Workouts menu: a length filter, sessions of 75 to 90 minutes. Under 10 characters.")
            case .epic: tr("2 H +", comment: "Workouts menu: a length filter, sessions of about two hours and more. Under 10 characters.")
            }
        }
    }

    /// How much a session takes out of you, from its training stress at the targets.
    public enum Stress: Int, CaseIterable, Sendable {
        case light, moderate, hard, veryHard

        public static func of(tss: Double) -> Stress {
            switch tss {
            case ..<35: .light
            case ..<60: .moderate
            case ..<90: .hard
            default: .veryHard
            }
        }

        public var title: String {
            switch self {
            case .light: tr("LIGHT", comment: "Workouts: how much a session takes out of you (its training stress). Under 10 characters.")
            case .moderate: tr("MODERATE", comment: "Workouts: how much a session takes out of you (its training stress). Under 10 characters.")
            case .hard: tr("HARD", comment: "Workouts: how much a session takes out of you (its training stress). Under 10 characters.")
            case .veryHard: tr("VERY HARD", comment: "Workouts: how much a session takes out of you (its training stress). Under 10 characters.")
            }
        }
    }

    /// Where a workout came from.
    public enum Origin: String, Codable, Sendable { case library, imported, built, test }

    public let id: String
    public let name: String
    public let focus: Focus
    /// One line on what it is: "3 × 12 min sweet spot, 4 min easy between".
    public let summary: String
    public let steps: [WorkoutStep]
    public var origin: Origin = .library
    /// Its own note on why you'd ride it (an imported file's description); the focus's otherwise.
    public var note: String? = nil
    /// The coach's last word as the clock runs out ("WORKOUT COMPLETE" when there's none).
    public var finish: WorkoutCoach.Call? = nil
    /// Where each step starts, in seconds from the start.
    public let starts: [Double]
    public let duration: Double

    /// Why you'd ride this one.
    public var why: String { note.flatMap { $0.isEmpty ? nil : $0 } ?? focus.why }
    /// Its name as shown, in the rider's language: the workouts that come with the app are in the language files
    /// (Tools/languages/sync.py reads their JSON); a rider's own and imported ones show as written.
    public var title: String { origin == .library || origin == .test ? trData(name) : name }
    /// Its one-line summary as shown, in the rider's language for the workouts that come with the app.
    public var subtitle: String { origin == .library || origin == .test ? trData(summary) : summary }
    /// The ramp test: it ends when you can't go on, and gives you a threshold.
    public var isTest: Bool { origin == .test }

    public init(id: String, name: String, focus: Focus, summary: String, steps: [WorkoutStep], origin: Origin = .library, note: String? = nil,
         finish: WorkoutCoach.Call? = nil) {
        self.id = id
        self.name = name
        self.focus = focus
        self.summary = summary
        self.steps = steps
        self.origin = origin
        self.note = note
        self.finish = finish
        var acc = 0.0
        var s: [Double] = []
        for step in steps { s.append(acc); acc += step.seconds }
        starts = s
        duration = acc
    }

    public var minutes: Int { Int((duration / 60).rounded()) }
    /// Its length band and how hard it is overall, for browsing.
    public var lengthBand: LengthBand { .of(minutes: minutes) }
    public var stress: Stress { .of(tss: tss) }

    /// The step running at `t` seconds in (the last one after the end).
    public func stepIndex(at t: Double) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= t { lo = mid } else { hi = mid - 1 }
        }
        return max(lo, 0)
    }

    /// The power target at `t` seconds in, as a fraction of FTP.
    public func pct(at t: Double) -> Double {
        guard !steps.isEmpty else { return 0.6 }
        let i = stepIndex(at: t)
        return steps[i].pct(at: t - starts[i])
    }

    /// The next work step starting after `t`, with its index.
    public func nextWork(after t: Double) -> Int? {
        let i = stepIndex(at: t)
        return steps.indices.first { $0 > i && steps[$0].role == .work }
    }

    public var workCount: Int { steps.filter { $0.role == .work }.count }

    /// How hard it is for its length: the intensity factor at the targets (1 is an hour at threshold).
    public var intensity: Double { duration > 0 ? (tss / (duration / 3600) / 100).squareRoot() : 0 }

    /// Training stress at the targets: intensity factor squared, times hours, times 100.
    public var tss: Double {
        guard duration > 0 else { return 0 }
        var p4 = 0.0
        for s in steps {
            // A ramp's fourth-power mean, in a few slices.
            let n = s.from == s.to ? 1 : 6
            for k in 0..<n {
                let p = s.from + (s.to - s.from) * (Double(k) + 0.5) / Double(n)
                p4 += pow(p, 4) * s.seconds / Double(n)
            }
        }
        let intensity = pow(p4 / duration, 0.25)
        return duration / 3600 * intensity * intensity * 100
    }

    public static func find(_ id: String) -> Workout? { id == rampTest.id ? rampTest : library.first { $0.id == id } }
}

extension Workout: Codable {
    private enum Keys: String, CodingKey { case id, name, focus, summary, steps, origin, note, finish }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  focus: (try? c.decode(Focus.self, forKey: .focus)) ?? .mixed,
                  summary: (try? c.decode(String.self, forKey: .summary)) ?? "",
                  steps: try c.decode([WorkoutStep].self, forKey: .steps),
                  origin: (try? c.decode(Origin.self, forKey: .origin)) ?? .imported,
                  note: try? c.decodeIfPresent(String.self, forKey: .note),
                  finish: try? c.decodeIfPresent(WorkoutCoach.Call.self, forKey: .finish))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(focus, forKey: .focus)
        try c.encode(summary, forKey: .summary)
        try c.encode(steps, forKey: .steps)
        try c.encode(origin, forKey: .origin)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(finish, forKey: .finish)
    }
}

public struct WorkoutStep: Hashable, Sendable, Codable {
    /// `ramp` is one step of the ramp test: held until you can't.
    public enum Role: String, Sendable, Codable { case warmup, work, rest, steady, cooldown, ramp }
    /// How a work step is ridden, for the coach and the screen.
    public enum Cue: String, Sendable, Codable { case effort, sprint, climb, spin, steady }

    public var role: Role
    public var seconds: Double
    /// The target at the step's start and end, as fractions of FTP: a ramp when they differ.
    public var from: Double
    public var to: Double
    public var cue: Cue = .steady
    /// A cadence to aim for (spin-ups, seated climbs), if the step asks for one.
    public var cadence: Int? = nil
    public var label: String
    /// The step's label as shown, in the rider's language when it's one the app's own workouts use.
    public var title: String { trData(label) }
    /// Ridden free: the trainer lets go of ERG so you can jump as hard as you like (a sprint), and the step's
    /// target is something to aim at, not a load the trainer holds. Nil in files saved before this existed.
    public var free: Bool? = nil
    /// A heart-rate zone to ride the step in (1 to 5, by share of your maximum: `HeartZone`). The step starts at its
    /// power target and the ride moves the power to keep your heart rate in the zone. Nil: ridden by power alone.
    public var heartZone: Int? = nil
    /// For work steps: its rep within its set, and its set, among the workout's sets.
    public var rep: Int? = nil
    public var repCount: Int? = nil
    public var set: Int? = nil
    public var setCount: Int? = nil
    /// For work steps: which effort this is in the whole workout ("4 of 12").
    public var work: Int? = nil
    /// What the coach says in this step, from the workout's file. Nil: the coach's standard lines for the step (a step
    /// added as you ride, or a workout without a script); empty: nothing.
    public var calls: [ScriptLine]? = nil

    public func pct(at local: Double) -> Double {
        guard seconds > 0 else { return from }
        return from + (to - from) * min(max(local / seconds, 0), 1)
    }

    public var isLastRepOfSet: Bool { rep != nil && rep == repCount }
    public var isFree: Bool { free == true }
    /// A short free effort (a sprint or an attack of 30 s or less): the one kind of free step the rider can choose to
    /// have held in ERG instead (`SoloPlan.freeSprints`). A longer free step (a free ride, a test's long effort) is
    /// always ridden free.
    public var isShortFree: Bool { isFree && role == .work && seconds <= 30 }
}

extension Workout {
    /// Numbers the work steps: each one's rep within its set (steps sharing a `set`), the sets among the workout's,
    /// and its place among all the efforts. A work step with no set is a set of its own.
    public static func numbered(_ steps: [WorkoutStep]) -> [WorkoutStep] {
        var out = steps
        var next = (out.compactMap(\.set).max() ?? 0) + 1
        for i in out.indices where out[i].role == .work && out[i].set == nil { out[i].set = next; next += 1 }
        // Sets in the order they first appear, numbered from 1.
        var order: [Int] = []
        for s in out where s.role == .work { if let id = s.set, !order.contains(id) { order.append(id) } }
        var work = 0
        var seen: [Int: Int] = [:]
        for i in out.indices where out[i].role == .work {
            guard let id = out[i].set, let n = order.firstIndex(of: id) else { continue }
            work += 1
            seen[n, default: 0] += 1
            out[i].set = n + 1
            out[i].setCount = order.count
            out[i].rep = seen[n]
            out[i].work = work
        }
        for i in out.indices where out[i].role == .work {
            if let n = out[i].set { out[i].repCount = seen[n - 1] }
        }
        return out
    }
}

// MARK: - The library

extension Workout {
    /// Every workout that comes with the app, shortest first. Each is a file in `Resources/Workouts` (see
    /// `WorkoutCatalog`): drop another file in that folder and it's here.
    public static let library: [Workout] = WorkoutCatalog.bundled.library

    /// The lengths the library has, for the picker.
    public static var lengths: [Int] { Array(Set(library.map(\.minutes))).sorted() }
}

// MARK: - The coach

/// What the coach says and when. Every library workout's file carries a script of its own, step by step: the warm-up,
/// what each effort is for, focus and form through the hard work, the recoveries, a bigger push for the last set and
/// the last effort, and what you did in the cool-down. A step without calls (a workout you built, or one from another
/// app) gets lines chosen for it (`WorkoutScripts`). Either way the lines hang on the steps, so the same workout always
/// says the same things at the same times, and a step you skip, stretch or repeat as you ride takes its lines with it.
public struct WorkoutCoach: Sendable {
    public struct Call: Hashable, Sendable, Codable {
        public enum Style: String, Sendable, Codable, CaseIterable { case go, push, info, relax, done }
        public var text: String
        public var detail: String? = nil
        public var style: Style
        /// Said aloud when voices are on (nil: shown only).
        public var spoken: String? = nil

        public init(text: String, detail: String? = nil, style: Style, spoken: String? = nil) {
            self.text = text
            self.detail = detail
            self.style = style
            self.spoken = spoken
        }
    }

    public struct Cue: Equatable, Sendable {
        /// The workout's script (or, without one, lines chosen from its steps), or a check-in where it went quiet.
        public enum Source: Sendable { case script, checkIn }
        public let at: Double
        public let call: Call
        /// The step the line belongs to.
        public var step: Int = 0
        public var source: Source = .script
    }

    /// No two calls closer than this, in seconds, so each is read (and said) before the next.
    public static let minGap = 12.0
    /// Never quiet for longer than this: a longer gap (a step stretched as you ride) gets a check-in.
    public static let maxQuiet = 150.0

    public let workout: Workout
    public let cues: [Cue]

    public init(_ workout: Workout) {
        self.workout = workout
        cues = Self.plan(workout)
    }

    /// The calls due after `t0` up to and including `t1` (seconds into the workout).
    public func calls(from t0: Double, to t1: Double) -> [Call] {
        guard t1 > t0 else { return [] }
        return cues.filter { $0.at > t0 && $0.at <= t1 }.map(\.call)
    }

    /// The workout's lines in order: its script placed on its steps, kept `minGap` apart, with a check-in wherever
    /// it would otherwise be quiet for longer than `maxQuiet`.
    public static func plan(_ w: Workout) -> [Cue] {
        checkIns(spaced(WorkoutScripts.lines(for: w)), in: w)
    }

    /// Keeps the calls at least `minGap` apart. Where two crowd, the more urgent stays (the finish, then GO, then a
    /// push, then a recovery, then the rest), and between equals the earlier one.
    public static func spaced(_ cues: [Cue]) -> [Cue] {
        func rank(_ s: Call.Style) -> Int {
            switch s {
            case .done: 4
            case .go: 3
            case .push: 2
            case .relax: 1
            case .info: 0
            }
        }
        let byUrgency = cues.sorted { a, b in rank(a.call.style) != rank(b.call.style) ? rank(a.call.style) > rank(b.call.style) : a.at < b.at }
        var kept: [Cue] = []
        for c in byUrgency where !kept.contains(where: { abs($0.at - c.at) < minGap }) { kept.append(c) }
        return kept.sorted { $0.at < $1.at }
    }

    /// A quiet stretch longer than `maxQuiet` (a step you've stretched as you ride, a long block of an imported
    /// workout) gets check-ins spread evenly through it, worded for the part of the workout they fall in.
    public static func checkIns(_ cues: [Cue], in w: Workout) -> [Cue] {
        guard !w.steps.isEmpty else { return cues }
        var out: [Cue] = []
        var last = 0.0
        var said = 0
        for next in cues.map(\.at) + [w.duration] {
            let gap = next - last
            if gap > maxQuiet {
                let n = Int((gap / 90).rounded(.up)) - 1
                for k in 1...n {
                    let t = last + gap * Double(k) / Double(n + 1)
                    let i = w.stepIndex(at: t)
                    out.append(Cue(at: t, call: WorkoutScripts.checkIn(w.steps[i].role, said), step: i, source: .checkIn))
                    said += 1
                }
            }
            last = max(last, next)
        }
        return (cues + out).sorted { $0.at < $1.at }
    }

    /// "3 min · Threshold · 100%" or "15 s · Sprint · free ride".
    public static func describe(_ s: WorkoutStep) -> String {
        let length = s.seconds >= 60 ? (s.seconds.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(s.seconds / 60)) min" : Format.clock(s.seconds)) : "\(Int(s.seconds)) s"
        let pct = s.isFree ? "free ride" : s.heartZone.map { "heart zone \($0)" } ?? "\(Int((s.from * 100).rounded()))%"
        return "\(length) · \(s.label) · \(pct)" + (s.cadence.map { " · \($0) rpm" } ?? "")
    }
}
