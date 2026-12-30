import Foundation

// What a plan reads from the rest of Bikar, each through something small, so the schedule can be worked out (and tested)
// from plain values: the rider's fitness, the workout library, and the races on the calendar.

/// What a training plan needs from the fitness model (`FitnessModel` provides it).
public protocol PlanFitness {
    /// Form (TSB = CTL − ATL) at the start of `day`, before that day's riding; nil with too little history to say.
    func form(on day: Date) -> Double?
    /// Fitness (CTL, 42-day) at the start of `day`; nil with too little history.
    func fitness(on day: Date) -> Double?
    /// The threshold now, in watts.
    var ftp: Double { get }
    /// When the threshold was last set by a test, by hand, or by the rider confirming a rise Bikar spotted (never a rise
    /// only suggested). It resets the plan's retest clock. Nil: never.
    var ftpSetOn: Date? { get }
}

/// Fitness worked out from rides alone, with the threshold as the profile has it: what a plan uses when there's no
/// fitness model to hand (and a stand-in in tests).
public struct RideFitness: PlanFitness, Sendable {
    public var rides: [TrainingRide]
    public var ftp: Double
    public var ftpSetOn: Date?
    public var calendar: Calendar

    public init(rides: [TrainingRide], ftp: Double, ftpSetOn: Date? = nil, calendar: Calendar = .current) {
        self.rides = rides
        self.ftp = ftp
        self.ftpSetOn = ftpSetOn
        self.calendar = calendar
    }

    public func form(on day: Date) -> Double? { load(day)?.form }
    public func fitness(on day: Date) -> Double? { load(day)?.fitness }

    /// The load at the start of `day` (the rides before it), once there are two weeks of riding to go on.
    private func load(_ day: Date) -> TrainingLoad? {
        let start = calendar.startOfDay(for: day)
        let before = rides.filter { $0.date < start }
        guard let first = before.map(\.date).min(), start.timeIntervalSince(first) >= 14 * 86_400 else { return nil }
        let eve = calendar.date(byAdding: .day, value: -1, to: start) ?? start
        return TrainingLoad.from(before, now: eve, calendar: calendar)
    }
}

/// A workout as a plan sees it: its kind (as workout files spell their focus), length and stress.
public struct PlanWorkout: Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: String
    public var minutes: Int
    public var tss: Double

    public init(id: String, name: String, kind: String, minutes: Int, tss: Double) {
        self.id = id
        self.name = name
        self.kind = kind
        self.minutes = minutes
        self.tss = tss
    }

    public init(_ w: Workout) {
        self.init(id: w.id, name: w.name, kind: WorkoutFile.focusName(w.focus), minutes: w.minutes, tss: w.tss)
    }

    /// The ramp test, as a plan counts it: about 25 minutes, warm-up and all, and about as much stress.
    public static let rampTest = PlanWorkout(id: Workout.rampTest.id, name: Workout.rampTest.name, kind: PlanKind.test.rawValue, minutes: 25, tss: 25)
}

/// The workouts a plan chooses from.
public protocol PlanLibrary {
    var planWorkouts: [PlanWorkout] { get }
}

/// A list of workouts is a library: Bikar's own is `Workout.library`, with the ramp test added (`PlanWorkout.library`).
extension Array: PlanLibrary where Element == PlanWorkout {
    public var planWorkouts: [PlanWorkout] { self }
}

extension PlanWorkout {
    /// Bikar's library and the ramp test: what plans are made of. A rider's own workouts aren't in it.
    public static var library: [PlanWorkout] { Workout.library.map(PlanWorkout.init) + [rampTest] }
}

/// A race on the calendar a plan offers in place of a hard session: "ride the 19:00 points race as your VO₂ session".
public struct PlanRace: Hashable, Sendable {
    /// The calendar's race.
    public var event: EventSpec
    /// About how long it takes, in minutes.
    public var minutes: Int

    public init(event: EventSpec, minutes: Int) {
        self.event = event
        self.minutes = minutes
    }

    public var start: Date { event.start }
    public var mode: RideMode { event.mode }
}

/// The races a plan can offer on a day.
public protocol PlanRaces {
    /// The races starting on the day that starts at `day`.
    func races(on day: Date, calendar: Calendar) -> [PlanRace]
}

/// The public calendar's races (`EventCalendar`), every phone's the same.
public struct CalendarRaces: PlanRaces, Sendable {
    public init() {}

    public func races(on day: Date, calendar: Calendar) -> [PlanRace] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let first = Int((start.timeIntervalSince1970 / EventCalendar.slot).rounded(.up))
        let last = Int((end.timeIntervalSince1970 / EventCalendar.slot).rounded(.up)) - 1
        guard first <= last else { return [] }
        return (first...last).map(EventCalendar.event(slot:)).filter { $0.mode.isRace && !$0.isPrivate }.map { e in
            PlanRace(event: e, minutes: Self.minutes(e))
        }
    }

    /// About how long a race takes: its distance at 36 km/h (a hill climb at 18), or its own minutes.
    public static func minutes(_ e: EventSpec) -> Int {
        guard let km = e.distanceKm else { return max(e.minutes, 30) }
        let speed = e.mode == .hillClimb ? 18.0 : 36.0
        return max(10, Int((km / speed * 60).rounded()))
    }
}

/// No races (a plan without the calendar: tests, or a device that can't ride with others).
public struct NoRaces: PlanRaces, Sendable {
    public init() {}
    public func races(on day: Date, calendar: Calendar) -> [PlanRace] { [] }
}
