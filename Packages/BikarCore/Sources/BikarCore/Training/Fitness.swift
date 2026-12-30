import Foundation

/// One day of training load: the stress ridden that day, and fitness, fatigue and form at the end of it.
public struct FitnessDay: Hashable, Sendable, Identifiable {
    /// The start of the day.
    public var date: Date
    /// Training stress ridden that day.
    public var tss: Double
    /// Fitness (chronic training load, CTL): the 42-day average of daily stress.
    public var fitness: Double
    /// Fatigue (acute training load, ATL): the 7-day average.
    public var fatigue: Double
    /// Form (training stress balance, TSB): fitness less fatigue. Positive is fresh, well under zero is tired.
    public var form: Double { fitness - fatigue }

    public var id: Date { date }

    public init(date: Date, tss: Double, fitness: Double, fatigue: Double) {
        self.date = date
        self.tss = tss
        self.fitness = fitness
        self.fatigue = fatigue
    }

    /// The day after this one, with `tss` ridden on it: each average moves a 42nd (fitness) or a 7th (fatigue) of the
    /// way towards the day's stress, as `TrainingLoad` works them out.
    public func next(tss: Double, calendar: Calendar = .current) -> FitnessDay {
        FitnessDay(date: calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86_400), tss: tss,
                   fitness: fitness + (tss - fitness) / FitnessModel.fitnessDays,
                   fatigue: fatigue + (tss - fatigue) / FitnessModel.fatigueDays)
    }
}

/// How fresh a form number is, in words, for the Fitness page and the ride's summary.
public enum FormState: String, Sendable, CaseIterable {
    /// Over +25: rested, perhaps losing fitness.
    case rested
    /// +5 to +25: fresh, ready to race or test.
    case fresh
    /// −10 to +5: in balance.
    case neutral
    /// −30 to −10: building: the tiredness that makes you fitter.
    case building
    /// Under −30: overreaching: time for an easy day or two.
    case overreaching

    public static func of(_ form: Double) -> FormState {
        switch form {
        case 25...: .rested
        case 5..<25: .fresh
        case -10..<5: .neutral
        case -30 ..< -10: .building
        default: .overreaching
        }
    }
}

/// Fitness, fatigue and form from your rides, and your threshold: the fitness model the Fitness page, the ride's
/// summary and training plans read.
///
/// Every day from your first ride to `now`, each ride's stress (`TrainingRide.tss`) is added to the day it was ridden
/// on, and fitness and fatigue follow it (`FitnessDay.next`). Days are the calendar's (the rider's own midnight).
public struct FitnessModel: Sendable {
    public static let fitnessDays = 42.0
    public static let fatigueDays = 7.0
    /// Form and fitness aren't given (nil) for a day fewer than this many days after the first ride: until then the
    /// numbers say more about how recently you started than about how fit or fresh you are.
    public static let settlingDays = 14

    public let rides: [TrainingRide]
    public let ftpHistory: FTPHistory
    /// The threshold now, in watts.
    public let ftp: Double
    public let calendar: Calendar
    public let now: Date
    /// Every day from the first ride's to today's (none without rides), each with its stress and the load at its end.
    public let days: [FitnessDay]

    /// `rides` in any order; `ftp` the threshold set now (the profile's). History is followed back at most ten years.
    public init(rides: [TrainingRide], ftp: Double, ftpHistory: FTPHistory = FTPHistory(), now: Date = Date(),
                calendar: Calendar = .current) {
        self.rides = rides.sorted { $0.date < $1.date }
        self.ftp = ftp
        self.ftpHistory = ftpHistory
        self.now = now
        self.calendar = calendar
        let today = calendar.startOfDay(for: now)
        let floor = calendar.date(byAdding: .year, value: -10, to: today) ?? today
        var byDay: [Date: Double] = [:]
        for r in self.rides where r.date <= now {
            byDay[calendar.startOfDay(for: max(r.date, floor)), default: 0] += r.tss
        }
        guard let first = byDay.keys.min() else { days = []; return }
        var out: [FitnessDay] = []
        var day = FitnessDay(date: first, tss: byDay[first] ?? 0, fitness: 0, fatigue: 0)
        // The first day's own stress moves the averages too.
        day = FitnessDay(date: first, tss: day.tss, fitness: day.tss / Self.fitnessDays, fatigue: day.tss / Self.fatigueDays)
        out.append(day)
        while day.date < today {
            let next = calendar.date(byAdding: .day, value: 1, to: day.date) ?? day.date.addingTimeInterval(86_400)
            day = day.next(tss: byDay[calendar.startOfDay(for: next)] ?? 0, calendar: calendar)
            day.date = calendar.startOfDay(for: day.date)
            out.append(day)
        }
        days = out
    }

    // MARK: Days

    /// The load at the end of the day `date` falls in (after its riding). Before the first ride: all zero. After
    /// today: carried on with no riding.
    public func day(_ date: Date) -> FitnessDay {
        let d = calendar.startOfDay(for: date)
        guard let first = days.first, let last = days.last else { return FitnessDay(date: d, tss: 0, fitness: 0, fatigue: 0) }
        if d < first.date { return FitnessDay(date: d, tss: 0, fitness: 0, fatigue: 0) }
        if d <= last.date {
            let i = calendar.dateComponents([.day], from: first.date, to: d).day ?? 0
            if days.indices.contains(i), days[i].date == d { return days[i] }
            return days.last { $0.date <= d } ?? first
        }
        var day = last
        while day.date < d { day = day.next(tss: 0, calendar: calendar); day.date = calendar.startOfDay(for: day.date) }
        return day
    }

    /// The load at the start of `date`'s day, before its riding: the end of the day before.
    public func morning(_ date: Date) -> FitnessDay {
        let d = calendar.startOfDay(for: date)
        let before = calendar.date(byAdding: .day, value: -1, to: d) ?? d.addingTimeInterval(-86_400)
        var day = self.day(before)
        day.date = d
        day.tss = 0
        return day
    }

    /// Today, after today's riding so far.
    public var today: FitnessDay { day(now) }

    /// The days from `from` through `through` (start of day each), each with the load at its end.
    public func days(from: Date, through: Date) -> [FitnessDay] {
        var out: [FitnessDay] = []
        var d = calendar.startOfDay(for: from)
        let end = calendar.startOfDay(for: through)
        while d <= end {
            out.append(day(d))
            d = calendar.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86_400)
        }
        return out
    }

    /// Whether there's enough history for `date`'s numbers to mean something (`settlingDays` since the first ride).
    public func isSettled(on date: Date) -> Bool {
        guard let first = days.first?.date else { return false }
        return (calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day ?? 0) >= Self.settlingDays
    }

    // MARK: What training plans read (`PlanFitness`)

    /// Form at the start of `day`, before that day's riding; nil with too little history to say.
    public func form(on day: Date) -> Double? { isSettled(on: day) ? morning(day).form : nil }

    /// Fitness at the start of `day`; nil with too little history.
    public func fitness(on day: Date) -> Double? { isSettled(on: day) ? morning(day).fitness : nil }

    /// Fatigue at the start of `day`; nil with too little history.
    public func fatigue(on day: Date) -> Double? { isSettled(on: day) ? morning(day).fatigue : nil }

    /// When the threshold was last set by a test, by hand, or by confirming a rise Bikar spotted (never a rise only
    /// suggested, nor a threshold read back from old rides). Nil: never.
    public var ftpSetOn: Date? { ftpHistory.lastSet?.date }

    // MARK: Looking ahead

    /// The days after `from`, if `plannedTSS` is ridden on them (one number a day, the first for the day after `from`).
    public static func project(from: FitnessDay, plannedTSS: [Double], calendar: Calendar = .current) -> [FitnessDay] {
        var day = from
        return plannedTSS.map { tss in
            day = day.next(tss: tss, calendar: calendar)
            day.date = calendar.startOfDay(for: day.date)
            return day
        }
    }
}
