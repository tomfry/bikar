import Foundation

/// A multi-week training plan, as its file describes it: weeks in order, each with a phase, how much of the rider's
/// hours it uses, and its sessions by kind, most important first. The file says nothing about days or hours: those are
/// the rider's (`PlanEnrolment`), and `PlanSchedule` lays the plan out on them and adapts it as the weeks go by.
///
/// The format is written up in docs/agents/writing-plans.md, with a JSON Schema beside it.
public struct TrainingPlan: Identifiable, Hashable, Sendable {
    /// What a plan is for, for the picker.
    public enum Goal: String, CaseIterable, Sendable, Codable {
        case ftp, base, climbing, sportive, comeback, race, maintain
    }

    /// Where a plan came from.
    public enum Origin: String, Sendable, Codable { case library, imported }

    public var id: String
    public var name: String
    /// One line: "Six weeks of sweet spot and threshold to lift your FTP".
    public var summary: String
    /// Who it's for and how it works, a few sentences.
    public var note: String?
    public var goal: Goal
    /// Where it sits among the app's plans.
    public var order: Int?
    /// The weekly hours it's made for (the rider can choose others; the picker says so).
    public var hours: ClosedRange<Double>
    /// The riding days a week it's made for.
    public var days: ClosedRange<Int>
    /// Starts again from its first week when it ends (a maintenance plan).
    public var repeats: Bool
    public var weeks: [PlanWeek]
    public var origin: Origin = .library

    public init(id: String, name: String, summary: String, note: String? = nil, goal: Goal, order: Int? = nil,
                hours: ClosedRange<Double> = 3...12, days: ClosedRange<Int> = 3...6, repeats: Bool = false, weeks: [PlanWeek],
                origin: Origin = .library) {
        self.id = id
        self.name = name
        self.summary = summary
        self.note = note
        self.goal = goal
        self.order = order
        self.hours = hours
        self.days = days
        self.repeats = repeats
        self.weeks = weeks
        self.origin = origin
    }

    /// The plan's `n`th week (from 0), going round again for a plan that repeats; nil past the end of one that doesn't.
    public func week(_ n: Int) -> PlanWeek? {
        guard n >= 0, !weeks.isEmpty else { return nil }
        if repeats { return weeks[n % weeks.count] }
        return n < weeks.count ? weeks[n] : nil
    }

    /// The weeks that have a test, from 0.
    public var testWeeks: [Int] { weeks.indices.filter { weeks[$0].sessions.contains { $0.kind == .test } } }
}

/// One week of a plan.
public struct PlanWeek: Hashable, Sendable {
    /// "Base", "Build", "Recovery", "Peak", "Taper": shown on the calendar.
    public var phase: String
    /// How much of the rider's weekly hours it uses: 1 is all of them, 0.6 an easier week.
    public var load: Double
    /// What the week is for, a sentence.
    public var note: String?
    /// Most important first: a rider with fewer days than sessions rides the first ones.
    public var sessions: [PlanSessionSpec]

    public init(phase: String, load: Double, note: String? = nil, sessions: [PlanSessionSpec]) {
        self.phase = phase
        self.load = load
        self.note = note
        self.sessions = sessions
    }
}

/// One session of a plan week, as the file asks for it.
public struct PlanSessionSpec: Hashable, Sendable {
    /// Where in the week it goes, when it matters: a test first (fresh), a race or a final test last.
    public enum Day: String, Sendable, Codable { case first, last }

    public var kind: PlanKind
    /// Its part of the week's time, against the week's other sessions (1 is an even share, 2 twice that).
    public var share: Double
    /// The week's long ride: on the rider's long-ride day.
    public var long: Bool
    /// The shortest and longest it may be, in minutes (the kind's own range if nil).
    public var minutes: ClosedRange<Int>?
    /// A workout by id, instead of one chosen by kind and length.
    public var workout: String?
    /// A race on the calendar may be ridden as this session.
    public var race: Bool
    public var day: Day?
    /// Why it's in the plan this week, a sentence.
    public var note: String?

    public init(kind: PlanKind, share: Double = 1, long: Bool = false, minutes: ClosedRange<Int>? = nil, workout: String? = nil,
                race: Bool = false, day: Day? = nil, note: String? = nil) {
        self.kind = kind
        self.share = share
        self.long = long
        self.minutes = minutes
        self.workout = workout
        self.race = race
        self.day = day
        self.note = note
    }

    /// Placed at the start of the week unless it says otherwise: a test, so it's ridden fresh.
    var placement: Day? { day ?? (kind == .test ? .first : nil) }
}

/// The kinds of session a plan asks for, spelled as workout files spell their `focus` (docs/agents/writing-workouts.md),
/// plus `test`, an FTP test.
public enum PlanKind: String, CaseIterable, Sendable, Codable, Identifiable {
    case recovery, endurance, tempo, sweetSpot = "sweet-spot", threshold, vo2, anaerobic, sprint, cadence, climbing, mixed, test
    public var id: String { rawValue }

    /// The workout focus it matches (none for a kind the library doesn't have yet).
    public var focus: Workout.Focus? { WorkoutFile.focusNamed(rawValue) }

    /// Hard on the legs: never two of these on days in a row if it can be helped, and moved rather than dropped when
    /// missed.
    public var isHard: Bool { [.sweetSpot, .threshold, .vo2, .anaerobic, .sprint, .climbing, .mixed, .test].contains(self) }

    /// How long a session of this kind may be, in minutes, unless the plan says otherwise.
    public var range: ClosedRange<Int> {
        switch self {
        case .recovery: 20...60
        case .endurance: 45...300
        case .tempo, .sweetSpot: 30...120
        case .threshold: 30...100
        case .vo2, .anaerobic: 30...90
        case .sprint: 20...75
        case .cadence: 30...75
        case .climbing: 30...150
        case .mixed: 30...120
        case .test: 20...75
        }
    }

    /// A step down, for a tired rider or one back from a break.
    public var easier: PlanKind? {
        switch self {
        case .vo2, .anaerobic, .mixed: .threshold
        case .threshold, .climbing: .sweetSpot
        case .sweetSpot: .tempo
        case .tempo: .endurance
        case .sprint: .cadence
        default: nil
        }
    }

    /// What to ride when the library has nothing of this kind, nearest first.
    public var fallbacks: [PlanKind] {
        switch self {
        case .recovery: [.endurance]
        case .endurance: [.tempo, .recovery]
        case .tempo: [.sweetSpot, .endurance]
        case .sweetSpot: [.threshold, .tempo]
        case .threshold: [.sweetSpot, .vo2]
        case .vo2: [.anaerobic, .threshold]
        case .anaerobic: [.vo2, .sprint]
        case .sprint: [.anaerobic, .cadence]
        case .cadence: [.endurance, .recovery]
        case .climbing: [.sweetSpot, .threshold]
        case .mixed: [.vo2, .anaerobic, .threshold]
        case .test: []
        }
    }

    /// The intensity factor of riding it for its length without a workout (an endurance ride): for its stress.
    var rideIntensity: Double {
        switch self {
        case .recovery: 0.55
        case .endurance, .cadence: 0.65
        case .tempo: 0.8
        default: 0.85
        }
    }

    /// The races that suit it, when a race on the calendar can be ridden as it.
    public var raceModes: Set<RideMode> {
        switch self {
        case .vo2, .anaerobic, .mixed: [.scratch, .points, .crit, .elimination, .chase]
        case .sprint: [.crit, .points, .scratch]
        case .threshold, .sweetSpot: [.timeTrial, .chase, .scratch]
        case .climbing: [.hillClimb, .scratch, .points]
        default: [.scratch, .points, .chase]
        }
    }
}
