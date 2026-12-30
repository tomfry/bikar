import Foundation

/// A training week, Monday to Sunday: how much you rode, the stress, and how your fitness and form moved.
public struct WeekSummary: Hashable, Sendable, Identifiable {
    /// Monday's start, and the next Monday's.
    public var start: Date
    public var end: Date
    public var rides: Int
    public var races: Int
    public var minutes: Int
    public var tss: Double
    /// Metres.
    public var distance: Double
    /// Fitness on Monday morning, and at the end of the week (or of today, for the week under way).
    public var fitnessBefore: Double
    public var fitnessAfter: Double
    public var fatigueAfter: Double
    /// Days with a ride.
    public var daysRidden: Int
    /// The week under way.
    public var isCurrent: Bool

    public var id: Date { start }
    public var formAfter: Double { fitnessAfter - fatigueAfter }
    public var fitnessChange: Double { fitnessAfter - fitnessBefore }
    public var hours: Double { Double(minutes) / 60 }

    /// Monday at midnight, of the week `date` is in (whatever the region's first day of the week).
    public static func weekStart(_ date: Date, calendar: Calendar = .current) -> Date {
        var cal = calendar
        cal.firstWeekday = 2
        return cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
    }

    /// The week `date` is in, from the model's rides and load. `through`: only as far as the end of that day (a ride's
    /// week so far, on its results), rather than the whole week (or today, for the week under way).
    public static func week(of date: Date, model: FitnessModel, through: Date? = nil) -> WeekSummary {
        let cal = model.calendar
        let start = weekStart(date, calendar: cal)
        let end = cal.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        let stop = through.map { cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: $0)) ?? $0 } ?? end
        let rides = model.rides.filter { $0.date >= start && $0.date < min(end, stop) && $0.date <= model.now }
        let current = model.now >= start && model.now < end
        var last = current ? model.now : (cal.date(byAdding: .day, value: -1, to: end) ?? end)
        if let through { last = min(last, through) }
        let after = model.day(last)
        return WeekSummary(start: start, end: end, rides: rides.count, races: rides.filter(\.isRace).count,
                           minutes: rides.reduce(0) { $0 + $1.minutes }, tss: rides.reduce(0) { $0 + $1.tss },
                           distance: rides.reduce(0) { $0 + $1.distance }, fitnessBefore: model.morning(start).fitness,
                           fitnessAfter: after.fitness, fatigueAfter: after.fatigue,
                           daysRidden: Set(rides.map { cal.startOfDay(for: $0.date) }).count, isCurrent: current)
    }

    /// This week and the `count - 1` before it, newest first.
    public static func recent(_ count: Int, model: FitnessModel) -> [WeekSummary] {
        let cal = model.calendar
        let thisWeek = weekStart(model.now, calendar: cal)
        return (0..<max(count, 0)).compactMap { n in
            cal.date(byAdding: .day, value: -7 * n, to: thisWeek).map { week(of: $0, model: model) }
        }
    }
}

extension FormState {
    /// "Fresh", "Building"…: in the rider's language.
    public var title: String {
        switch self {
        case .rested: tr("Rested", comment: "Fitness page: form well above zero (rested, maybe losing fitness). One word, under 14 characters.")
        case .fresh: tr("Fresh", comment: "Fitness page: form a little above zero (fresh, ready to race). One word, under 14 characters.")
        case .neutral: tr("Balanced", comment: "Fitness page: form near zero. One word, under 14 characters.")
        case .building: tr("Building", comment: "Fitness page: form below zero from training (getting fitter). One word, under 14 characters.")
        case .overreaching: tr("Overreaching", comment: "Fitness page: form far below zero (too tired). One word, under 14 characters.")
        }
    }

    /// A sentence on what the form means today.
    public var advice: String {
        switch self {
        case .rested: tr("Well rested. Good for a test or a race, but a long rest costs fitness.", comment: "Fitness page: advice when form is well above zero.")
        case .fresh: tr("Fresh: a good day to race, test or go hard.", comment: "Fitness page: advice when form is a little above zero.")
        case .neutral: tr("In balance: a normal training day.", comment: "Fitness page: advice when form is near zero.")
        case .building: tr("Carrying the tiredness that makes you fitter. Keep the easy days easy.", comment: "Fitness page: advice when form is moderately below zero.")
        case .overreaching: tr("Very tired. A couple of easy days will bring your form back.", comment: "Fitness page: advice when form is far below zero.")
        }
    }
}
