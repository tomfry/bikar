import SwiftUI
import BikarCore
import BikarApp

// The training plan in the app: the calendar worked out for today, choosing a session to ride, and the words and colours
// the plan's screens share.

extension AppModel {
    /// The plan you're on, laid out on your days and adapted to today (nil with no plan).
    var planSchedule: PlanSchedule? {
        plans.schedule(rides: trainingRides, ftp: profile.ftp, fitness: { self.fitness.model }, races: net.gate == nil)
    }

    /// How the week starting on `monday` went on your plan, for the weekly summary (nil with no plan, or outside it).
    func planProgress(weekStarting monday: Date) -> PlanProgress? { planSchedule?.progress(weekStarting: monday) }

    /// Sets up a plan session to ride solo: its workout (at its eased targets, if the plan eased them), or a ride of its
    /// length. The home screen's start button starts it.
    func choosePlanSession(_ s: PlanSession) {
        if let id = s.workout?.id, let w = Workout.find(id) {
            chooseWorkout(w)
            updateSolo { $0.workoutBias = s.bias }
        } else {
            let minutes = SoloPlan.rideLengths.min { abs($0 - s.minutes) < abs($1 - s.minutes) } ?? 60
            updateSolo { $0.mode = .justRide; $0.rideMinutes = minutes }
        }
        if playMode != .solo { playMode = .solo }
    }

    /// The session is what's set up to ride now.
    func isChosen(_ s: PlanSession) -> Bool {
        guard playMode == .solo else { return false }
        if let id = s.workout?.id { return solo.mode == .workout && solo.workoutID == id }
        return solo.mode == .justRide && abs(solo.rideMinutes - s.minutes) <= 15
    }
}

/// The words for a plan's kinds, days and changes, in the rider's language.
enum PlanWords {
    static func kind(_ k: PlanKind) -> String {
        if k == .cadence { return tr("Cadence", comment: "Training plan: a kind of session (quick pedalling). Under 16 characters.") }
        return k.focus?.title ?? k.rawValue
    }

    static func symbol(_ k: PlanKind) -> String {
        if k == .cadence { return "speedometer" }
        return k.focus?.symbol ?? "bicycle"
    }

    static func color(_ k: PlanKind) -> Color {
        switch k {
        case .recovery: Color(hex: 0x8FA3C8)
        case .endurance, .cadence: Theme.cyan
        case .tempo: Theme.lime
        case .sweetSpot: Theme.yellow
        case .threshold, .climbing: Theme.orange
        case .vo2, .anaerobic, .mixed: Theme.magenta
        case .sprint: Theme.violet
        case .test: Color.white
        }
    }

    /// "Tuesday".
    static func weekday(_ d: Date) -> String { d.formatted(.dateTime.weekday(.wide).locale(Localizer.shared.locale)) }
    /// "Tue".
    static func shortDay(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).locale(Localizer.shared.locale)) }
    /// "Tuesday 17 November".
    static func longDate(_ d: Date) -> String { d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localizer.shared.locale)) }
    /// "17 Nov".
    static func shortDate(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).locale(Localizer.shared.locale)) }

    /// "Threshold · 75 min".
    static func title(_ s: PlanSession) -> String {
        tr("\(kind(s.kind)) · \(s.minutes) min", comment: "Training plan: a session's kind and length, like \"Threshold · 75 min\".")
    }

    /// What's ridden: the workout's name, or a ride of its length.
    static func what(_ s: PlanSession) -> String {
        if let w = s.workout {
            return Workout.find(w.id)?.name ?? w.name
        }
        return s.long ? tr("Long ride with the bunch", comment: "Training plan: the long endurance ride, ridden with the bots rather than a workout.")
            : tr("Steady ride with the bunch", comment: "Training plan: an easy ride with the bots rather than a workout.")
    }

    /// Why a session isn't as planned, in a sentence.
    static func adaptation(_ a: PlanAdaptation) -> String {
        switch a {
        case .moved(let from, .missed):
            return tr("Moved from \(weekday(from)), when it was missed.", comment: "Training plan: a session moved to a later day. %@ is a day of the week.")
        case .moved(let from, .tired):
            return tr("Moved from \(weekday(from)), when you were too tired for it.", comment: "Training plan: a hard session moved because form was very low. %@ is a day of the week.")
        case .moved(let from, .rider):
            return tr("Moved here from \(weekday(from)).", comment: "Training plan: a session the rider moved. %@ is a day of the week.")
        case .easedForForm(let form):
            return tr("Your form is \(Int(form.rounded())) today, so every target is eased by 5%.",
                      comment: "Training plan: targets eased because the rider is tired. %lld is form (TSB), a negative number.")
        case .restForForm(let form, let was, let movedTo):
            if let movedTo {
                return tr("Your form is \(Int(form.rounded())) today: too tired for \(kind(was)). An easy ride instead, and the \(kind(was)) session moves to \(weekday(movedTo)).",
                          comment: "Training plan: a hard session swapped for an easy ride. %lld is form (a negative number), the first and second %@ the kind of session, the third a day of the week.")
            }
            return tr("Your form is \(Int(form.rounded())) today: too tired for \(kind(was)). An easy ride instead; there's no room to move it this week.",
                      comment: "Training plan: a hard session swapped for an easy ride and dropped. %lld is form (a negative number), %@ the kind of session.")
        case .backFromBreak(let days, let was):
            return tr("Your last ride was \(days) days ago, so this is a step easier than the planned \(kind(was)), and shorter.",
                      comment: "Training plan: easing back in after a break. %lld is a number of days, %@ the kind of session planned.")
        case .testNotNeeded(let on):
            return tr("Your FTP was set on \(shortDate(on)), so there's no need to test again yet: an easy ride instead.",
                      comment: "Training plan: a planned FTP test replaced. %@ is a date like \"17 Nov\".")
        case .retestAdded(let days, _):
            return tr("Your FTP was set \(days) days ago: a test keeps every target right.",
                      comment: "Training plan: a test added. %lld is a number of days.")
        }
    }

    /// A day's state, in a word or two: "Done", "Moved to Thu".
    static func status(_ d: PlanDay) -> String? {
        switch d.status {
        case .done: tr("Done", comment: "Training plan: a session ridden. Under 12 characters.")
        case .missed: tr("Missed", comment: "Training plan: a session not ridden. Under 12 characters.")
        case .moved(let to): tr("Moved to \(shortDay(to))", comment: "Training plan: a session moved. %@ is a short day name like \"Thu\". Under 14 characters.")
        case .skipped: tr("Skipped", comment: "Training plan: a session the rider skipped. Under 12 characters.")
        case .today: tr("Today", comment: "Training plan: today's session. Under 12 characters.")
        case .rest, .before, .planned: nil
        }
    }

    /// "Starts in about 40 minutes" or "On at 19:00", for a race the plan offers.
    static func race(_ r: PlanRace) -> String {
        let time = r.start.formatted(.dateTime.hour().minute().locale(Localizer.shared.locale))
        let map = r.event.design?.name ?? r.event.mapID
        return tr("Or ride the \(time) \(r.event.mode.title) on \(map) as this session: about \(r.minutes) min.",
                  comment: "Training plan: a race offered instead of a session. First %@ is a time like 19:00, second a race kind like \"Points race\", third a map's name; %lld minutes.")
    }
}
