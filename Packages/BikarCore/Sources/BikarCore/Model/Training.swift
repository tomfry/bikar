import Foundation

/// One ride, as far as training load goes.
public struct TrainingRide: Hashable, Sendable {
    public var date: Date
    public var tss: Double
    /// The workout it was, if it was one.
    public var workoutID: String? = nil
    public var minutes: Int = 0
    /// A race: a placing in a solo race, or a race with others.
    public var isRace = false
    /// The ride's course record key (`RideRecord.courseKey`): "mp|<map id>" riding with others, "solo|race|<map>|<laps>"
    /// for a solo race.
    public var courseKey: String? = nil
    /// Its stress came from heart rate, as it had no power (`RideStress.heart`).
    public var heartBased = false
    /// Distance ridden, m.
    public var distance: Double = 0
    /// The ride's id (`RideRecord.id`), for finding it again.
    public var id: String? = nil

    public init(date: Date, tss: Double, workoutID: String? = nil, minutes: Int = 0, isRace: Bool = false,
                courseKey: String? = nil, heartBased: Bool = false, distance: Double = 0, id: String? = nil) {
        self.date = date
        self.tss = tss
        self.workoutID = workoutID
        self.minutes = minutes
        self.isRace = isRace
        self.courseKey = courseKey
        self.heartBased = heartBased
        self.distance = distance
        self.id = id
    }
}

/// How much you've been riding: fitness is the six-week average of daily training stress, fatigue the one-week
/// average, and form the difference (positive is fresh, well under zero is tired).
public struct TrainingLoad: Equatable, Sendable {
    public var fitness = 0.0
    public var fatigue = 0.0
    public var form: Double { fitness - fatigue }
    /// Training stress in the seven days up to now.
    public var week = 0.0

    public static func from(_ rides: [TrainingRide], now: Date = Date(), calendar: Calendar = .current) -> TrainingLoad {
        let today = calendar.startOfDay(for: now)
        var byDay: [Int: Double] = [:]
        for r in rides {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: r.date), to: today).day ?? 0
            if days >= 0 && days < 120 { byDay[days, default: 0] += r.tss }
        }
        var load = TrainingLoad()
        for d in stride(from: 119, through: 0, by: -1) {
            let tss = byDay[d] ?? 0
            load.fitness += (tss - load.fitness) / 42
            load.fatigue += (tss - load.fatigue) / 7
            if d < 7 { load.week += tss }
        }
        return load
    }
}

/// Today's suggestion: a workout and the reason for it.
public struct WorkoutAdvice: Equatable, Sendable {
    public var workout: Workout
    /// "Go hard", "Keep it steady", "Take it easy".
    public var headline: String
    public var reason: String
    public var load: TrainingLoad
}

public enum WorkoutAdvisor {
    /// The sessions that count as a hard day.
    public static let hard: Set<Workout.Focus> = [.threshold, .vo2, .anaerobic, .sprint, .climbing, .mixed, .sweetSpot]

    /// Picks today's workout from what you've ridden lately: easy after a hard day or when you're tired, steady the
    /// day after that, and otherwise the kind of hard session you've gone longest without. `minutes` is how long
    /// you like to ride (the nearest library length is used).
    public static func advise(_ rides: [TrainingRide], minutes: Int = 45, now: Date = Date(), calendar: Calendar = .current,
                       library: [Workout] = Workout.library) -> WorkoutAdvice {
        let load = TrainingLoad.from(rides, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ r: TrainingRide) -> Int { calendar.dateComponents([.day], from: calendar.startOfDay(for: r.date), to: today).day ?? 0 }
        let recent = rides.filter { daysAgo($0) >= 0 && daysAgo($0) < 28 }
        func tss(_ day: Int) -> Double { recent.filter { daysAgo($0) == day }.reduce(0) { $0 + $1.tss } }
        func focus(_ r: TrainingRide) -> Workout.Focus? { r.workoutID.flatMap { id in library.first { $0.id == id }?.focus } }
        func wasHard(_ r: TrainingRide) -> Bool { focus(r).map(hard.contains) ?? (r.tss >= 70) }
        func pick(_ kinds: [Workout.Focus], _ length: Int) -> Workout {
            let pool = library.filter { kinds.contains($0.focus) }
            let best = (pool.isEmpty ? library : pool).min { a, b in
                let da = abs(a.minutes - length), db = abs(b.minutes - length)
                if da != db { return da < db }
                return (kinds.firstIndex(of: a.focus) ?? 99) < (kinds.firstIndex(of: b.focus) ?? 99)
            }
            return best ?? library[0]
        }

        if recent.count < 3 {
            return WorkoutAdvice(workout: pick([.sweetSpot, .tempo], min(minutes, 45)), headline: tr("Start steady", comment: "Today's suggested workout: its headline. Short."),
                                 reason: recent.isEmpty ? tr("No rides in the last four weeks: a short sweet spot session is a good way back in.",
                                                             comment: "Today's suggested workout: why. Sweet spot is a kind of workout (just under threshold).")
                                     : tr("You're just getting going: build with something firm but controlled."), load: load)
        }
        if tss(0) >= 40 {
            return WorkoutAdvice(workout: pick([.recovery], min(minutes, 30)), headline: tr("Take it easy", comment: "Today's suggested workout: its headline. Short."),
                                 reason: tr("You've already ridden today. If you want more, keep it to an easy spin."), load: load)
        }
        if load.form < -20 || tss(1) >= 90 {
            return WorkoutAdvice(workout: pick([.recovery, .endurance], min(minutes, 45)), headline: tr("Take it easy", comment: "Today's suggested workout: its headline. Short."),
                                 reason: tss(1) >= 90 ? tr("Yesterday was a big day. Easy riding today lets it sink in.")
                                     : tr("You're carrying a lot of fatigue from the last week. Ride easy and come back stronger."), load: load)
        }
        if recent.contains(where: { daysAgo($0) == 1 && wasHard($0) }) {
            return WorkoutAdvice(workout: pick([.endurance, .tempo], minutes), headline: tr("Keep it steady", comment: "Today's suggested workout: its headline. Short."),
                                 reason: tr("You went hard yesterday, so today is for steady riding."), load: load)
        }
        // A hard day: the kind you've gone longest without.
        let kinds: [Workout.Focus] = [.sweetSpot, .threshold, .vo2, .climbing, .sprint]
        func last(_ k: Workout.Focus) -> Int { recent.filter { focus($0) == k }.map(daysAgo).min() ?? 999 }
        let stalest = kinds.max { last($0) < last($1) } ?? .sweetSpot
        let gap = last(stalest)
        // The kind in a sentence: lower case, except in German, which keeps its nouns' capitals.
        let kind = Localizer.shared.language.code == "de" ? stalest.title : stalest.title.lowercased(with: Localizer.shared.locale)
        let since = gap >= 999
            ? tr("You're fresh enough for a hard session. You haven't done a \(kind) session lately.",
                 comment: "Today's suggested workout: why. %@ is a kind of workout (threshold, sprint).")
            : tr("You're fresh enough for a hard session. It's been \(gap) days since your last \(kind) session.",
                 comment: "Today's suggested workout: why. Placeholders: a number of days, then a kind of workout (threshold, sprint).")
        return WorkoutAdvice(workout: pick([stalest], minutes), headline: tr("Go hard", comment: "Today's suggested workout: its headline. Short."),
                             reason: since, load: load)
    }
}

/// A threshold suggested by what you've actually ridden.
public struct FTPSuggestion: Equatable, Sendable {
    public var watts: Double
    /// "your best 20 minutes (268 W)".
    public var basis: String

    /// Your best 20 minutes is worth about 95% of it as a threshold, and your best hour is one outright. Suggested
    /// only when it's at least 2% above the threshold you have set: bests can show you've got stronger, never weaker.
    public static func from(ftp: Double, best20: Double?, best60: Double?) -> FTPSuggestion? {
        var options: [FTPSuggestion] = []
        if let b = best20, b > 0 { options.append(FTPSuggestion(watts: (b * 0.95).rounded(), basis: tr("your best 20 minutes (\(Int(b.rounded())) W)", comment: "Where a suggested FTP comes from: %lld is watts. Lower case: it follows 'From'."))) }
        if let b = best60, b > 0 { options.append(FTPSuggestion(watts: b.rounded(), basis: tr("your best hour (\(Int(b.rounded())) W)", comment: "Where a suggested FTP comes from: %lld is watts. Lower case: it follows 'From'."))) }
        guard let best = options.max(by: { $0.watts < $1.watts }), best.watts >= (ftp * 1.02).rounded(.up) else { return nil }
        return best
    }
}
