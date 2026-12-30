import Foundation
import Observation
import BikarCore

/// The training plan you're on (or none), and the plans to choose from: Bikar's own, and plan files of your own in
/// `Documents/Plans` (the Files app's Bikar › Plans; docs/agents/writing-plans.md). The enrolment is all that's kept:
/// the calendar is worked out from it, your rides and your fitness each time it's wanted (`PlanSchedule`). It follows
/// you to your other devices through iCloud's key-value store, the latest change winning.
@MainActor @Observable
public final class PlanStore {
    /// What's saved: the enrolment (nil: no plan) and when it last changed.
    struct Saved: Codable, Equatable {
        var enrolment: PlanEnrolment?
        var updated: Date
    }

    public private(set) var enrolment: PlanEnrolment?
    /// Plan files in the plans folder, in file-name order.
    private(set) var own: [TrainingPlan] = []
    /// The files in the plans folder that couldn't be used, each with what's wrong.
    public private(set) var fileProblems: [String] = []
    let folder: URL

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var updated = Date.distantPast
    @ObservationIgnored private let kvs: NSUbiquitousKeyValueStore?
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var cache: (key: String, schedule: PlanSchedule?)?

    static let key = "bikar.trainingPlan"

    /// Tests pass their own defaults and folder, and no iCloud.
    init(defaults: UserDefaults = .standard, folder: URL? = nil, iCloud: Bool = true) {
        self.defaults = defaults
        if let folder {
            self.folder = folder
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            self.folder = docs.appendingPathComponent("Plans", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        kvs = iCloud ? .default : nil
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            enrolment = saved.enrolment
            updated = saved.updated
        }
        rescan()
        if let kvs {
            adoptCloud()
            observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                              object: kvs, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.adoptCloud() }
            }
            kvs.synchronize()
        }
        // Testing and screenshots: `-bikar-plan <id>` starts that plan this week (Tuesday, Thursday, Saturday and
        // Sunday, six hours), and `-bikar-plan none` leaves any plan.
        if let id = LaunchFlags.value("-bikar-plan") {
            if id == "none" {
                enrolment = nil
            } else if let plan = plans.first(where: { $0.id == id }) {
                enrolment = PlanEnrolment(planID: plan.id, start: Self.monday(of: Date()), days: [2, 4, 6, 7], hours: 6, ftpAtStart: 250)
            }
        }
    }

    // MARK: The plans

    /// Bikar's plans, then your own (one with the id of one of Bikar's is left out).
    public var plans: [TrainingPlan] {
        PlanCatalog.library + own.filter { o in !PlanCatalog.library.contains { $0.id == o.id } }
    }

    /// The plan you're on.
    public var plan: TrainingPlan? { enrolment.flatMap { e in plans.first { $0.id == e.planID } } }

    /// Reads the plans folder again (plan files dropped in with the Files app or the Finder).
    public func rescan() {
        let found = PlanCatalog.read(folder, origin: .imported)
        own = found.plans
        fileProblems = found.problems
    }

    // MARK: Starting, changing and leaving

    /// Starts `plan` on these days (1 Monday … 7 Sunday) and hours a week, from `start` (today, or the Monday it starts).
    public func start(_ plan: TrainingPlan, days: [Int], hours: Double, longDay: Int?, start: Date, rideHour: Int, ftp: Double) {
        let cal = Calendar.current
        save(PlanEnrolment(planID: plan.id, start: cal.startOfDay(for: start), startDay: DayName.of(start, in: cal), days: days, hours: hours,
                           longDay: longDay, rideHour: rideHour, ftpAtStart: ftp))
    }

    /// New days, hours or ride time for the plan you're on; what's been done and your changes stay.
    public func update(days: [Int], hours: Double, longDay: Int?, rideHour: Int) {
        guard var e = enrolment else { return }
        e.days = Array(Set(days)).sorted()
        e.hours = hours
        e.longDay = longDay
        e.rideHour = rideHour
        save(e)
    }

    public func leave() { save(nil) }

    /// Skips a day's session, moves it to another day, or (nil) undoes what you'd changed on that day.
    public func change(_ day: Date, _ action: PlanChange.Action?) {
        guard var e = enrolment else { return }
        let cal = Calendar.current
        e.changes.removeAll { cal.isDate($0.date(in: cal), inSameDayAs: day) }
        if let action { e.changes.append(PlanChange(day: day, action: action, calendar: cal)) }
        save(e)
    }

    /// What you'd changed on a day, if anything.
    public func changeOn(_ day: Date) -> PlanChange.Action? {
        let cal = Calendar.current
        return enrolment?.changes.last { cal.isDate($0.date(in: cal), inSameDayAs: day) }?.action
    }

    private func save(_ e: PlanEnrolment?) {
        enrolment = e
        updated = Date()
        cache = nil
        guard let data = try? JSONEncoder().encode(Saved(enrolment: e, updated: updated)) else { return }
        defaults.set(data, forKey: Self.key)
        kvs?.set(data, forKey: Self.key)
    }

    /// Another device's change, if it's newer than ours.
    private func adoptCloud() {
        guard let data = kvs?.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.updated > updated else { return }
        enrolment = saved.enrolment
        updated = saved.updated
        cache = nil
        defaults.set(data, forKey: Self.key)
    }

    // MARK: The calendar

    /// The plan laid out and adapted to today: worked out again only when the rides, the threshold, the enrolment or the
    /// hour have changed. `fitness` is only called then.
    public func schedule(rides: [TrainingRide], ftp: Double, fitness: () -> any PlanFitness, races: Bool, now: Date = Date()) -> PlanSchedule? {
        guard let e = enrolment, let plan else { return nil }
        let stress = rides.reduce(0) { $0 + $1.tss }
        let hour = Int(now.timeIntervalSince1970 / 3600)
        let key = "\(e.hashValue)|\(plan.id)|\(rides.count)|\(rides.first?.date.timeIntervalSince1970 ?? 0)|\(stress)|\(ftp)|\(hour)|\(races)|\(TimeZone.current.identifier)"
        if let cache, cache.key == key { return cache.schedule }
        let s = PlanSchedule(plan: plan, enrolment: e, fitness: fitness(), rides: rides, races: races ? CalendarRaces() : NoRaces(), now: now)
        cache = (key, s)
        return s
    }

    /// The Monday of the week holding `date`.
    public static func monday(of date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = (calendar.component(.weekday, from: day) + 5) % 7 + 1
        return calendar.date(byAdding: .day, value: 1 - weekday, to: day) ?? day
    }
}
