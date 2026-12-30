import Foundation

/// A rider on a plan: which plan, from when, on which days and for how many hours a week. Everything else (the sessions,
/// their days, what's been done and what's moved) is worked out from this, the rides and the rider's fitness
/// (`PlanSchedule`), so this is all that's kept.
public struct PlanEnrolment: Codable, Hashable, Sendable {
    public var planID: String
    /// The day the plan began, as midnight where the rider was. Week 1 is the Monday-to-Sunday week holding it; days
    /// before it aren't planned. Read it with `startDate(in:)`.
    public var start: Date
    /// The same day by name ("2026-11-02"), the same wherever the rider goes. Nil in a plan begun before it was kept.
    public var startDay: String?
    /// The days the rider rides: 1 Monday … 7 Sunday.
    public var days: [Int]
    /// Hours a week.
    public var hours: Double
    /// The long ride's day (1–7); nil: Sunday, else Saturday, else the last of `days`.
    public var longDay: Int?
    /// About when the rider rides (hour of the day, 0–23), for the races a plan offers.
    public var rideHour: Int
    /// The threshold when the plan began, in watts.
    public var ftpAtStart: Double
    /// The rider's own changes, in the order made.
    public var changes: [PlanChange]

    public init(planID: String, start: Date, startDay: String? = nil, days: [Int], hours: Double, longDay: Int? = nil, rideHour: Int = 18,
                ftpAtStart: Double, changes: [PlanChange] = []) {
        self.planID = planID
        self.start = start
        self.startDay = startDay
        self.days = Array(Set(days.filter { (1...7).contains($0) })).sorted()
        self.hours = hours
        self.longDay = longDay
        self.rideHour = rideHour
        self.ftpAtStart = ftpAtStart
        self.changes = changes
    }

    /// The day the plan began, at midnight in `calendar`.
    public func startDate(in calendar: Calendar) -> Date { DayName.date(startDay, else: start, in: calendar) }

    /// The long ride's day, as `longDay` says or chosen from the riding days.
    public var longRideDay: Int {
        if let longDay, days.contains(longDay) { return longDay }
        return days.contains(7) ? 7 : days.contains(6) ? 6 : (days.last ?? 7)
    }
}

/// A change the rider made to a day of the plan.
public struct PlanChange: Codable, Hashable, Sendable {
    public enum Action: Codable, Hashable, Sendable {
        /// Not riding it.
        case skip
        /// Riding it on another day instead (that day's session, if any, comes here).
        case move(to: Date)
    }
    public var day: Date
    public var action: Action
    /// `day`, and the day a `move` goes to, by name (as `PlanEnrolment.startDay`). Kept beside the dates, which older
    /// versions read.
    public var dayName: String?
    public var toDayName: String?

    public init(day: Date, action: Action) {
        self.day = day
        self.action = action
    }

    /// The change with its days named as they are in `calendar`.
    public init(day: Date, action: Action, calendar: Calendar) {
        self.init(day: calendar.startOfDay(for: day), action: action)
        dayName = DayName.of(day, in: calendar)
        if case .move(let to) = action { toDayName = DayName.of(to, in: calendar) }
    }

    /// The day it changes, at midnight in `calendar`.
    public func date(in calendar: Calendar) -> Date { DayName.date(dayName, else: day, in: calendar) }

    /// The day a session is moved to, at midnight in `calendar` (nil for a skip).
    public func target(in calendar: Calendar) -> Date? {
        guard case .move(let to) = action else { return nil }
        return DayName.date(toDayName, else: to, in: calendar)
    }
}

/// A calendar day as text ("2026-11-02"), which stays the same day in every time zone; a date is a moment, and one
/// zone's midnight is still the day before further west.
public enum DayName {
    private static func gregorian(_ calendar: Calendar) -> Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        return g
    }

    public static func of(_ date: Date, in calendar: Calendar) -> String {
        let c = gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The named day at midnight in `calendar`. Without a name (saved by an older version), `date`'s own day; and if it's a
    /// midnight, but another zone's, the day it was there: twelve hours on is that day anywhere from about 12 hours west
    /// to 11 hours east.
    public static func date(_ name: String?, else date: Date, in calendar: Calendar) -> Date {
        let parts = (name ?? "").split(separator: "-").compactMap { Int($0) }
        if parts.count == 3, let d = gregorian(calendar).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
            return calendar.startOfDay(for: d)
        }
        let here = calendar.startOfDay(for: date)
        // Every zone's midnight falls on a quarter of an hour.
        guard here != date, date.timeIntervalSince1970.truncatingRemainder(dividingBy: 900) == 0 else { return here }
        return calendar.startOfDay(for: date.addingTimeInterval(12 * 3600))
    }
}

/// Why a session isn't as the plan file had it.
public enum PlanAdaptation: Hashable, Sendable {
    public enum MoveReason: Hashable, Sendable { case missed, tired, rider }
    /// Moved here from that day.
    case moved(from: Date, why: MoveReason)
    /// Form was this low (TSB), so the targets are eased (`PlanSession.bias`).
    case easedForForm(form: Double)
    /// Form was this low, so it's an easy ride instead of the planned session (moved to `movedTo`, or dropped).
    case restForForm(form: Double, was: PlanKind, movedTo: Date?)
    /// The last ride was this many days ago, so it's a step easier and shorter than planned (`was`).
    case backFromBreak(days: Int, was: PlanKind)
    /// A test was planned, but the threshold was set on that day: no need to test again so soon.
    case testNotNeeded(ftpSetOn: Date)
    /// The threshold was last set this many days ago: a test is added (in place of `was`).
    case retestAdded(days: Int, was: PlanKind?)
}

/// A session on a day: what to ride, how long, and why it's changed, if it has.
public struct PlanSession: Hashable, Sendable {
    public var kind: PlanKind
    public var minutes: Int
    /// The training stress it's planned to be.
    public var tss: Double
    /// The workout to ride; nil: just ride for `minutes` at the kind's effort (a long endurance ride).
    public var workout: PlanWorkout?
    public var long: Bool
    /// The plan file's word on it.
    public var note: String?
    /// A race on the calendar may be ridden as it.
    public var raceable: Bool
    /// The race on offer for it, if there's one that suits around the rider's time.
    public var race: PlanRace?
    /// The intensity, as `SoloPlan.workoutBias`: −0.05 eases every target 5%.
    public var bias: Double = 0
    public var adaptations: [PlanAdaptation] = []

    /// Moved rather than dropped when it's missed, and kept apart from other hard days.
    public var isKey: Bool { kind.isHard || long }
}

/// One day of a plan.
public struct PlanDay: Identifiable, Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        /// Nothing planned: a rest day (or a riding day the plan didn't need).
        case rest
        /// Before the plan began.
        case before
        case planned
        case today
        case done
        /// Not ridden, and not moved: gone from the plan.
        case missed
        /// Ridden (or to be ridden) on another day.
        case moved(to: Date)
        /// Skipped by the rider.
        case skipped
    }

    public var date: Date
    /// The week, from 0.
    public var week: Int
    /// 1 Monday … 7 Sunday.
    public var weekday: Int
    public var isRidingDay: Bool
    public var session: PlanSession?
    public var status: Status
    /// An easy session that made way for one moved here.
    public var displaced: PlanSession?
    /// What was ridden that day.
    public var rides: [TrainingRide]

    public var id: Date { date }
    public var stress: Double { rides.reduce(0) { $0 + $1.tss } }
    /// Still to ride: today's, or one to come.
    public var isAhead: Bool { status == .planned || status == .today }
}

/// One week of a plan, laid out on the rider's days.
public struct PlanScheduleWeek: Identifiable, Hashable, Sendable {
    public var index: Int
    /// Its Monday.
    public var start: Date
    public var phase: String
    public var load: Double
    public var note: String?
    /// Monday to Sunday.
    public var days: [PlanDay]
    public var id: Int { index }

    /// The days whose session counts towards the week: not moved away or skipped.
    public var counted: [PlanDay] {
        days.filter { d in
            guard d.session != nil else { return false }
            switch d.status {
            case .moved, .skipped, .rest, .before: return false
            default: return true
            }
        }
    }
    public var sessionsPlanned: Int { counted.count }
    public var sessionsDone: Int { counted.filter { $0.status == .done }.count }
    public var stressPlanned: Double { counted.reduce(0) { $0 + ($1.session?.tss ?? 0) } }
    public var stressDone: Double { days.filter { $0.status != .before }.reduce(0) { $0 + $1.stress } }
}

/// How a week of the plan went, for the weekly summary.
public struct PlanProgress: Hashable, Sendable {
    public var planName: String
    /// From 1.
    public var week: Int
    /// The plan's length (for a plan that repeats, one time round).
    public var weeks: Int
    public var repeats: Bool
    public var phase: String
    public var sessionsDone: Int
    public var sessionsPlanned: Int
    public var stressDone: Double
    public var stressPlanned: Double
}

/// A plan laid out on the rider's days and hours, and adapted to what's happened: sessions missed are moved or dropped,
/// a tired rider's hard day is eased or swapped, a test is skipped when the threshold was just set and added when it
/// hasn't been for six weeks, and a race on the calendar is offered for a session that can be raced. It's worked out
/// afresh from the enrolment, the rides and the fitness model each time, so nothing but the enrolment is kept.
public struct PlanSchedule: Sendable {
    public let plan: TrainingPlan
    public let enrolment: PlanEnrolment
    public let weeks: [PlanScheduleWeek]
    /// The day it's worked out for.
    public let today: Date
    /// The threshold now, and when the plan began.
    public let ftp: Double

    /// Form under this is tired: a hard session's targets are eased 5%.
    public static let tiredForm = -20.0
    /// Under this, very tired: a hard session is swapped for an easy ride and moved.
    public static let veryTiredForm = -30.0
    /// A test within this many days of the threshold last being set isn't needed.
    public static let retestAfter = 21
    /// A threshold this many days old gets a test added.
    public static let retestBy = 42
    /// This many days without riding is a break: the next hard sessions are a step easier.
    public static let breakDays = 8

    public let calendar: Calendar

    public init(plan: TrainingPlan, enrolment: PlanEnrolment, library: any PlanLibrary = PlanWorkout.library, fitness: any PlanFitness,
                rides: [TrainingRide], races: any PlanRaces = NoRaces(), now: Date = Date(), calendar: Calendar = .current) {
        var b = Builder(plan: plan, enrolment: enrolment, library: library.planWorkouts, fitness: fitness, rides: rides, races: races,
                        now: now, cal: calendar)
        b.build()
        self.plan = plan
        self.enrolment = enrolment
        self.today = calendar.startOfDay(for: now)
        self.ftp = fitness.ftp
        self.calendar = calendar
        self.weeks = b.weeks()
    }

    // MARK: Reading it

    public var days: [PlanDay] { weeks.flatMap(\.days) }

    /// The plan's day on `date`, if it has one.
    public func day(_ date: Date) -> PlanDay? { days.first { calendar.isDate($0.date, inSameDayAs: date) } }

    /// Today, if it's in the plan.
    public var todayDay: PlanDay? { day(today) }

    /// The week holding today, from 0 (nil before the plan or after it).
    public var currentWeek: Int? { todayDay?.week }

    /// The next session still to ride: today's, or the next one after.
    public var next: PlanDay? { days.first { $0.date >= today && $0.isAhead && $0.session != nil } }

    /// Today is past the last day (never, for a plan that repeats).
    public var isFinished: Bool { !plan.repeats && (days.last.map { $0.date < today } ?? true) }

    /// Today is before the first day.
    public var notStarted: Bool { days.first { $0.status != .before }.map { today < $0.date } ?? false }

    /// How the week starting on `monday` went: nil if the plan has no such week.
    public func progress(weekStarting monday: Date) -> PlanProgress? {
        let day = calendar.startOfDay(for: monday)
        guard let w = weeks.first(where: { calendar.isDate($0.start, inSameDayAs: day) }) else { return nil }
        return PlanProgress(planName: plan.name, week: w.index + 1, weeks: plan.weeks.count, repeats: plan.repeats, phase: w.phase,
                            sessionsDone: w.sessionsDone, sessionsPlanned: w.sessionsPlanned,
                            stressDone: w.stressDone, stressPlanned: w.stressPlanned)
    }

    /// The threshold has changed since the plan began (the sessions' targets have moved with it).
    public var ftpChanged: Bool { abs(ftp - enrolment.ftpAtStart) >= 1 }

    // MARK: - Working it out

    /// Days are numbered from week 1's Monday (day 0); `slots` holds what's on each.
    private struct Slot {
        var session: PlanSession?
        var status: PlanDay.Status?
        var displaced: PlanSession?
        var riding = false
    }

    private struct Builder {
        let plan: TrainingPlan
        let enrolment: PlanEnrolment
        let library: [PlanWorkout]
        let fitness: any PlanFitness
        let races: any PlanRaces
        let now: Date
        let cal: Calendar
        let monday: Date
        let startN: Int
        let todayN: Int
        let weekCount: Int
        var slots: [Int: Slot] = [:]
        var rides: [Int: [TrainingRide]] = [:]
        /// The last day with a ride before today (any ride, plan or not), as a day number.
        var lastRideN: Int?

        init(plan: TrainingPlan, enrolment: PlanEnrolment, library: [PlanWorkout], fitness: any PlanFitness, rides: [TrainingRide],
             races: any PlanRaces, now: Date, cal: Calendar) {
            self.plan = plan
            self.enrolment = enrolment
            self.library = library
            self.fitness = fitness
            self.races = races
            self.now = now
            self.cal = cal
            let start = enrolment.startDate(in: cal)
            let wd = Self.weekday(start, cal)
            monday = cal.date(byAdding: .day, value: 1 - wd, to: start) ?? start
            startN = wd - 1
            let t = cal.dateComponents([.day], from: monday, to: cal.startOfDay(for: now)).day ?? 0
            todayN = t
            weekCount = plan.repeats ? max(plan.weeks.count, max(t, 0) / 7 + 2) : plan.weeks.count
            for r in rides {
                let n = cal.dateComponents([.day], from: monday, to: cal.startOfDay(for: r.date)).day ?? 0
                if n < t { lastRideN = max(lastRideN ?? n, n) }
                if n >= startN && n < weekCount * 7 { self.rides[n, default: []].append(r) }
            }
        }

        static func weekday(_ d: Date, _ cal: Calendar) -> Int { (cal.component(.weekday, from: d) + 5) % 7 + 1 }

        func date(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: monday) ?? monday }
        func dayNumber(_ d: Date) -> Int { cal.dateComponents([.day], from: monday, to: cal.startOfDay(for: d)).day ?? 0 }
        var setN: Int? { fitness.ftpSetOn.map(dayNumber) }

        mutating func build() {
            for w in 0..<weekCount { layOut(week: w) }
            testsNotNeeded()
            retest()
            riderChanges()
            walk()
            adaptToday()
            offerRaces()
        }

        // MARK: Laying out a week

        mutating func layOut(week w: Int) {
            guard let template = plan.week(w) else { return }
            let riding = enrolment.days
            for d in riding { slots[7 * w + d - 1, default: Slot()].riding = true }
            let available = riding.filter { 7 * w + $0 - 1 >= startN }
            guard !available.isEmpty, !riding.isEmpty else { return }
            var specs = Array(template.sessions.prefix(available.count))
            // A rider with fewer days than sessions rides the first ones, but always the test, when the week has one.
            if let test = template.sessions.first(where: { $0.kind == .test }), !specs.contains(test) {
                specs[specs.count - 1] = test
            }
            let weekMinutes = enrolment.hours * 60 * template.load * Double(available.count) / Double(riding.count)
            let lengths = Self.lengths(specs, weekMinutes: weekMinutes, library: library)
            let sessions = specs.indices.map { i in session(specs[i], minutes: lengths[i], week: w) }
            let days = Self.place(sessions, specs: specs, days: available, longDay: enrolment.longRideDay)
            for (i, d) in days.enumerated() { slots[7 * w + d - 1, default: Slot()].session = sessions[i] }
        }

        /// Each session's minutes: a test is as long as its workout; the rest share out what's left of the week by
        /// their `share`, each within its kind's range, to the nearest five minutes.
        static func lengths(_ specs: [PlanSessionSpec], weekMinutes: Double, library: [PlanWorkout]) -> [Int] {
            func testMinutes(_ s: PlanSessionSpec) -> Int {
                (s.workout.flatMap { id in library.first { $0.id == id } } ?? PlanWorkout.rampTest).minutes
            }
            let fixed = specs.filter { $0.kind == .test }.reduce(0) { $0 + testMinutes($1) }
            let pool = max(weekMinutes - Double(fixed), 0)
            let shares = specs.filter { $0.kind != .test }.reduce(0) { $0 + $1.share }
            return specs.map { s in
                if s.kind == .test { return testMinutes(s) }
                let range = s.minutes ?? s.kind.range
                let m = shares > 0 ? pool * s.share / shares : Double(range.lowerBound)
                return min(max(Int((m / 5).rounded()) * 5, range.lowerBound), range.upperBound)
            }
        }

        /// The session for a spec: its workout (by id, or of its kind nearest its length, taking turns week by week
        /// among those about as near), or a ride of its length when the library has nothing near enough.
        func session(_ s: PlanSessionSpec, minutes: Int, week: Int) -> PlanSession {
            let (kind, workout, length) = Self.pick(s.kind, minutes: minutes, pinned: s.workout, week: week, library: library)
            return PlanSession(kind: kind, minutes: length, tss: workout?.tss ?? Self.rideStress(kind, minutes: length), workout: workout,
                               long: s.long, note: s.note, raceable: s.race, race: nil)
        }

        static func rideStress(_ kind: PlanKind, minutes: Int) -> Double {
            Double(minutes) / 60 * kind.rideIntensity * kind.rideIntensity * 100
        }

        /// The kinds a plan may just ride, without a workout, when no workout is near the length it wants.
        static let rideable: Set<PlanKind> = [.endurance, .recovery, .cadence]

        static func pick(_ kind: PlanKind, minutes: Int, pinned: String?, week: Int, library: [PlanWorkout])
            -> (PlanKind, PlanWorkout?, Int) {
            if let pinned, let w = library.first(where: { $0.id == pinned }) { return (kind, w, w.minutes) }
            if kind == .test {
                let w = library.first { $0.id == PlanWorkout.rampTest.id } ?? PlanWorkout.rampTest
                return (.test, w, w.minutes)
            }
            for k in [kind] + kind.fallbacks {
                // Library tests are only for test sessions.
                let options = library.filter { $0.kind == k.rawValue }
                guard !options.isEmpty else { continue }
                let near = options.sorted { a, b in
                    let da = abs(a.minutes - minutes), db = abs(b.minutes - minutes)
                    return da != db ? da < db : a.id < b.id
                }
                let best = abs(near[0].minutes - minutes)
                if rideable.contains(k), Double(best) > Double(minutes) * 0.25 { return (k, nil, minutes) }
                // About as near: within five minutes, or 15% of the length, of the nearest.
                let close = near.filter { Double(abs($0.minutes - minutes)) <= Double(best) + max(5, Double(minutes) * 0.15) }
                return (k, close[week % close.count], close[week % close.count].minutes)
            }
            return (rideable.contains(kind) ? kind : .endurance, nil, minutes)
        }

        /// Which day each session goes on: every way of putting them on the available days is scored, and the best
        /// (the first found, of equals) kept. The long ride on the long-ride day; tests first (or where the plan says);
        /// hard days apart, never the day before a test; an easy day after a hard one.
        static func place(_ sessions: [PlanSession], specs: [PlanSessionSpec], days: [Int], longDay: Int) -> [Int] {
            let n = sessions.count
            guard n > 0 else { return [] }
            func weight(_ s: PlanSession) -> Int { s.kind.isHard || s.long ? 2 : s.kind == .tempo ? 1 : 0 }
            func score(_ assigned: [Int]) -> Int {
                var total = 0
                var on: [Int: Int] = [:]
                for (i, d) in assigned.enumerated() { on[d] = i }
                for (i, d) in assigned.enumerated() {
                    let s = sessions[i], pos = days.firstIndex(of: d) ?? 0
                    // The long ride's day comes first: a test the plan puts last goes on the last day before it.
                    if s.long && days.contains(longDay) && d != longDay { total += 60 }
                    switch specs[i].placement {
                    case .first: total += 15 * pos
                    case .last: total += 15 * (days.count - 1 - pos)
                    case nil: break
                    }
                    // The day after (Sunday's is Monday: the weeks run on).
                    if let j = on[d % 7 + 1] {
                        let t = sessions[j]
                        total += 3 * weight(s) * weight(t)
                        if t.kind == .test && s.kind.isHard { total += 10 }
                        if t.kind == .recovery && weight(s) == 2 { total -= 2 }
                    }
                }
                return total
            }
            var best: (score: Int, days: [Int])? = nil
            var current: [Int] = []
            var used = Set<Int>()
            func search() {
                if current.count == n {
                    let s = score(current)
                    if best == nil || s < best!.score { best = (s, current) }
                    return
                }
                for d in days where !used.contains(d) {
                    used.insert(d); current.append(d)
                    search()
                    used.remove(d); current.removeLast()
                }
            }
            search()
            return best?.days ?? Array(days.prefix(n))
        }

        // MARK: The threshold

        /// A test still to come within three weeks of the threshold being set isn't needed: it's an easy ride instead.
        mutating func testsNotNeeded() {
            guard let set = setN, let on = fitness.ftpSetOn else { return }
            for (n, slot) in slots where n >= todayN && n > set && n - set < PlanSchedule.retestAfter {
                guard let s = slot.session, s.kind == .test else { continue }
                let (kind, workout, length) = Self.pick(.endurance, minutes: 45, pinned: nil, week: n / 7, library: library)
                var easy = PlanSession(kind: kind, minutes: length, tss: workout?.tss ?? Self.rideStress(kind, minutes: length),
                                       workout: workout, long: false, note: nil, raceable: false, race: nil)
                easy.adaptations = [.testNotNeeded(ftpSetOn: on)]
                slots[n]?.session = easy
            }
        }

        /// A threshold six weeks old with no test coming this week gets one, on the week's first riding day still to
        /// come: once, and not where the plan already tests that week.
        mutating func retest() {
            guard let set = setN else { return }
            for w in 0..<weekCount where 7 * w + 6 >= todayN {
                let weekDays = (7 * w..<7 * w + 7)
                if weekDays.contains(where: { slots[$0]?.session?.kind == .test }) { return }
                guard let d = weekDays.first(where: { $0 >= todayN && $0 >= startN && slots[$0]?.riding == true }) else { continue }
                guard d - set > PlanSchedule.retestBy else { continue }
                let was = slots[d]?.session
                var test = PlanSession(kind: .test, minutes: 0, tss: 0, workout: nil, long: false, note: nil, raceable: false, race: nil)
                let (_, workout, length) = Self.pick(.test, minutes: 25, pinned: nil, week: w, library: library)
                test.workout = workout
                test.minutes = length
                test.tss = workout?.tss ?? 25
                test.adaptations = [.retestAdded(days: d - set, was: was?.kind)]
                slots[d]?.session = test
                // A hard session it took the place of goes later in the week, if there's room.
                if let was, was.isKey, let m = moveTarget(for: was, from: d, past: false) {
                    var moved = was
                    moved.adaptations.append(.moved(from: date(d), why: .missed))
                    put(moved, on: m)
                }
                return
            }
        }

        // MARK: The rider's changes

        mutating func riderChanges() {
            for c in enrolment.changes {
                let n = dayNumber(c.date(in: cal))
                guard slots[n]?.session != nil, slots[n]?.status == nil else { continue }
                switch c.action {
                case .skip:
                    slots[n]?.status = .skipped
                case .move(let to):
                    let m = dayNumber(c.target(in: cal) ?? to)
                    guard m != n, m >= startN, m < weekCount * 7 else { continue }
                    var moving = slots[n]!.session!
                    moving.adaptations.append(.moved(from: date(n), why: .rider))
                    let there = slots[m]?.session
                    slots[m, default: Slot()].session = moving
                    let mDate = date(m)
                    if var back = there, slots[m]?.status == nil {
                        back.adaptations.append(.moved(from: mDate, why: .rider))
                        slots[n]?.session = back
                    } else {
                        slots[n]?.status = .moved(to: mDate)
                    }
                }
            }
        }

        // MARK: What's happened

        /// Each day in turn: done if ridden; a hard session missed goes to a later day of its week (a test, within the
        /// next seven days) where there's room, and is otherwise dropped; an easy one missed is dropped.
        mutating func walk() {
            for n in max(startN, 0)..<weekCount * 7 {
                guard let s = slots[n]?.session, slots[n]?.status == nil else { continue }
                let ridden = rides[n] ?? []
                if matches(ridden, s, day: n) {
                    slots[n]?.status = .done
                } else if n < todayN {
                    if s.isKey, let m = moveTarget(for: s, from: n, past: true) {
                        var moved = s
                        moved.adaptations.append(.moved(from: date(n), why: .missed))
                        let to = PlanDay.Status.moved(to: date(m))
                        slots[n]?.status = to
                        put(moved, on: m)
                    } else {
                        slots[n]?.status = .missed
                    }
                } else {
                    let status: PlanDay.Status = n == todayN ? .today : .planned
                    slots[n]?.status = status
                }
            }
        }

        /// Puts a moved session on day `m`, the easy session there (if any) making way. A day still to come is planned; one
        /// up to today is left for `walk` to see whether it was ridden.
        mutating func put(_ s: PlanSession, on m: Int) {
            if let easy = slots[m]?.session { slots[m]?.displaced = easy }
            slots[m, default: Slot()].session = s
            let status: PlanDay.Status? = m > todayN ? .planned : nil
            slots[m]?.status = status
        }

        /// Where a missed (or tired-out) hard session can go: a later riding day of its week (a test, any riding day in
        /// the next seven) that's free or easy and has no hard session either side. A day already ridden counts only if
        /// what was ridden would do for it; with `past` false, only days from tomorrow.
        func moveTarget(for s: PlanSession, from n: Int, past: Bool) -> Int? {
            let end = s.kind == .test ? n + 7 : (n / 7) * 7 + 6
            let lastDay = weekCount * 7 - 1
            guard n < min(end, lastDay) else { return nil }
            var ridden: Int? = nil, free: Int? = nil, easy: Int? = nil
            for m in (n + 1)...min(end, lastDay) where slots[m]?.riding == true && m >= startN {
                let there = slots[m]?.session
                let open = there == nil || slots[m]?.status == .rest || !(there!.isKey)
                guard open, slots[m]?.status != .skipped, slots[m]?.status != .done else { continue }
                if m < todayN {
                    if past, ridden == nil, matches(rides[m] ?? [], s, day: m) { ridden = m }
                    continue
                }
                if !past && m <= todayN { continue }
                let neighbours = [m - 1, m + 1].filter { $0 != n }.compactMap { k -> PlanSession? in
                    guard let st = slots[k]?.status else { return slots[k]?.session }
                    switch st {
                    case .moved, .skipped, .missed: return nil
                    default: return slots[k]?.session
                    }
                }
                guard !neighbours.contains(where: { $0.kind.isHard }) else { continue }
                if there == nil { free = free ?? m } else { easy = easy ?? m }
            }
            return ridden ?? free ?? easy
        }

        /// Whether the day's rides did the session: its own workout, or (for anything but a test) enough of its stress or
        /// its time. A test is done by a test workout, or by the threshold being set that day.
        func matches(_ ridden: [TrainingRide], _ s: PlanSession, day n: Int) -> Bool {
            if s.kind == .test {
                if setN == n { return true }
                let tests = Set(library.filter { $0.kind == PlanKind.test.rawValue }.map(\.id)).union([PlanWorkout.rampTest.id])
                return ridden.contains { $0.workoutID.map(tests.contains) ?? false }
            }
            guard !ridden.isEmpty else { return false }
            if let id = s.workout?.id, ridden.contains(where: { $0.workoutID == id }) { return true }
            // A session a race can stand in for is done by a race.
            if s.raceable, ridden.contains(where: \.isRace) { return true }
            let tss = ridden.reduce(0) { $0 + $1.tss }, minutes = ridden.reduce(0) { $0 + $1.minutes }
            return tss >= 0.6 * s.tss || (Double(minutes) >= 0.75 * Double(s.minutes) && tss >= 0.4 * s.tss)
        }

        // MARK: Today

        /// Back from a break, the rest of this week's hard sessions are a step easier and shorter; and today's hard
        /// session is eased for a tired rider, or swapped for an easy ride (and moved) for a very tired one.
        mutating func adaptToday() {
            guard todayN >= max(startN, 0), todayN < weekCount * 7 else { return }
            if let last = lastRideN, todayN - last >= PlanSchedule.breakDays {
                for n in todayN...((todayN / 7) * 7 + 6) where slots[n]?.status == .today || slots[n]?.status == .planned {
                    guard let s = slots[n]?.session, s.kind.isHard, s.kind != .test, let easier = s.kind.easier else { continue }
                    let target = min(max(Int((Double(s.minutes) * 0.8 / 5).rounded()) * 5, easier.range.lowerBound), easier.range.upperBound)
                    let (kind, workout, length) = Self.pick(easier, minutes: target, pinned: nil, week: n / 7, library: library)
                    var eased = s
                    eased.kind = kind
                    eased.workout = workout
                    eased.minutes = length
                    eased.tss = workout?.tss ?? Self.rideStress(kind, minutes: length)
                    eased.raceable = false
                    eased.adaptations.append(.backFromBreak(days: todayN - last, was: s.kind))
                    slots[n]?.session = eased
                }
            }
            guard slots[todayN]?.status == .today, let s = slots[todayN]?.session, s.kind.isHard,
                  let form = fitness.form(on: date(todayN)) else { return }
            if form < PlanSchedule.veryTiredForm || (s.kind == .test && form < PlanSchedule.tiredForm) {
                let m = moveTarget(for: s, from: todayN, past: false)
                if let m {
                    var moved = s
                    moved.adaptations.append(.moved(from: date(todayN), why: .tired))
                    put(moved, on: m)
                }
                let (kind, workout, length) = Self.pick(.recovery, minutes: min(max(s.minutes / 2, 30), 45), pinned: nil, week: todayN / 7,
                                                        library: library)
                var easy = PlanSession(kind: kind, minutes: length, tss: workout?.tss ?? Self.rideStress(kind, minutes: length),
                                       workout: workout, long: false, note: nil, raceable: false, race: nil)
                easy.adaptations = [.restForForm(form: form, was: s.kind, movedTo: m.map(date))]
                slots[todayN]?.session = easy
            } else if form < PlanSchedule.tiredForm, s.kind != .test {
                var eased = s
                eased.bias = -0.05
                eased.tss = s.tss * 0.9
                eased.adaptations.append(.easedForForm(form: form))
                slots[todayN]?.session = eased
            }
        }

        // MARK: Races

        /// For a session that can be raced, today or in the coming week: the calendar's race of a kind that suits it,
        /// nearest the rider's time (within two hours) and about its length.
        mutating func offerRaces() {
            let first = max(todayN, startN, 0), last = min(todayN + 6, weekCount * 7 - 1)
            guard first <= last else { return }
            for n in first...last {
                guard let s = slots[n]?.session, s.raceable, slots[n]?.status == .today || slots[n]?.status == .planned else { continue }
                let options = races.races(on: date(n), calendar: cal).filter { r in
                    guard s.kind.raceModes.contains(r.mode), r.start > now else { return false }
                    return abs(cal.component(.hour, from: r.start) - enrolment.rideHour) <= 2
                        && Double(r.minutes) >= 0.6 * Double(s.minutes) && Double(r.minutes) <= 1.6 * Double(s.minutes)
                }
                let best = options.min { a, b in
                    let ha = abs(cal.component(.hour, from: a.start) - enrolment.rideHour), hb = abs(cal.component(.hour, from: b.start) - enrolment.rideHour)
                    if ha != hb { return ha < hb }
                    let ma = abs(a.minutes - s.minutes), mb = abs(b.minutes - s.minutes)
                    return ma != mb ? ma < mb : a.start < b.start
                }
                slots[n]?.session?.race = best
            }
        }

        // MARK: The result

        func weeks() -> [PlanScheduleWeek] {
            (0..<weekCount).compactMap { w in
                guard let template = plan.week(w) else { return nil }
                let days = (0..<7).map { i -> PlanDay in
                    let n = 7 * w + i
                    let slot = slots[n] ?? Slot()
                    let status: PlanDay.Status = n < startN ? .before : (slot.status ?? (slot.session == nil ? .rest : n < todayN ? .missed : n == todayN ? .today : .planned))
                    return PlanDay(date: date(n), week: w, weekday: i + 1, isRidingDay: slot.riding, session: n < startN ? nil : slot.session,
                                   status: status, displaced: slot.displaced, rides: rides[n] ?? [])
                }
                return PlanScheduleWeek(index: w, start: date(7 * w), phase: template.phase, load: template.load, note: template.note, days: days)
            }
        }
    }
}
