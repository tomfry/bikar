import SwiftUI
import BikarCore
import BikarApp

extension Theme {
    /// The dark glass under everything on the ride screen. Dark enough that small labels keep 4.5 to 1 over snow or a
    /// midday sky, and the figures in any zone's colour 3 to 1 (HUDReadingTests works it out).
    static let glassOpacity = 0.84, glassLabelOpacity = 0.8
    static let glass = Color.black.opacity(glassOpacity)
    /// The labels and units on it.
    static let glassLabel = Color.white.opacity(glassLabelOpacity)
}

/// How often the ride screen's parts are drawn again, for the tests that keep it from being on every tick.
@MainActor enum HUDDraws {
    static var made: [String: Int] = [:]
    static var counting = false
    static func count(_ name: String) { if counting { made[name, default: 0] += 1 } }
}

/// Where you are in the ride, over its label: your place in a race (P3 · OF 13), how much of a workout is done, or the lap.
struct HUDPlace: Equatable {
    var value: String
    var label: String
    /// Leading the race.
    var leads = false
}

/// The ride's main figures as they're shown, worked out together, so the panels that draw them are laid out again only
/// when what they say changes.
struct RideNumbers: Equatable {
    var power: Int
    var target: Int
    var zone: Zone
    /// A step with nothing holding you: the target's one to aim for.
    var free: Bool
    var ergReady: Bool
    /// Cadence, heart rate and speed.
    var figures: [RideFigure]
    /// The road's gradient, in percent, as it's written and as it's coloured.
    var grade: String
    var gradeColor: Color
    var place: HUDPlace
    /// How much the slipstream saves you, in percent; 0 for none.
    var draft = 0
    var attacking = false
    /// The target's only what the gear takes at this speed, moving all the time: nobody's set it.
    var drifts = false
    /// The one of these that matters most now, for the least data (`HUDLevel.simple`).
    var matters = Matter.speed
    enum Matter { case place, grade, cadence, speed }
    /// What the ERG is doing to the target, when it's off it.
    var note: String?
    var time: String
    var distance: String
    var distanceUnit: String
    /// Last on the strip: the time left to ride; with others, the lap of the race's, or how many people are on the road.
    var last: HUDPlace
    /// Stopped by itself, a foot on the road: the clock waits until you pedal.
    var waiting: Bool

    @MainActor init(_ engine: RideEngine) {
        let units = engine.settings.units
        power = Int(engine.power3s.rounded())
        target = engine.aimWatts
        zone = Zone(pct: Double(engine.aimWatts) / max(engine.profile.ftp, 1))
        free = engine.isFreeStep
        ergReady = engine.hub.ergReady
        figures = RideFigure.all(cadence: engine.cadence, aim: engine.workoutStep?.step.cadence, heart: engine.heartRate, maxHR: engine.profile.maxHR, speed: engine.speed, units: units)
        (grade, gradeColor) = Self.written(grade: engine.grade)
        place = HUDPlace(engine)
        draft = engine.draftSaving > 0.03 ? Int((engine.draftSaving * 100).rounded()) : 0
        attacking = engine.userAttacking
        note = engine.ergNote.map { "\($0) · \(engine.ergWatts) W" }
        time = Format.clock(engine.elapsed)
        distance = Format.distance(engine.ridden, units)
        distanceUnit = Format.distanceUnit(units).inCapitals
        last = HUDPlace(value: HUDPlace.timeLeft(engine), label: tr("LEFT", comment: "Ride screen: the label under the time left to ride. Very short."))
        waiting = engine.isAutoPaused
        drifts = engine.inGears && engine.workout == nil
        matters = engine.isRace ? .place : engine.workout != nil ? .cadence : engine.grade >= 3 ? .grade : .speed
    }

    @MainActor init(_ session: MultiplayerSession) {
        let s = session, units = s.settings.units
        power = Int(s.power3s.rounded())
        target = s.targetWatts
        zone = Zone(pct: Double(s.targetWatts) / max(s.profile.ftp, 1))
        free = false
        ergReady = s.hub.ergReady
        figures = RideFigure.all(cadence: s.cadence, heart: s.heartRate, maxHR: s.profile.maxHR, speed: s.speed, units: units)
        (grade, gradeColor) = Self.written(grade: s.grade)
        place = HUDPlace(s)
        draft = s.draftSaving > 0.03 ? Int((s.draftSaving * 100).rounded()) : 0
        time = Format.clock(s.isRace && s.phase != .waiting ? max(s.raceTime, 0) : s.elapsed)
        distance = Format.distance(s.distance, units)
        distanceUnit = Format.distanceUnit(units).inCapitals
        last = HUDPlace.last(s)
        waiting = false
        drifts = s.inGears
        matters = s.isRace && s.phase != .waiting ? .place : s.grade >= 3 ? .grade : .speed
    }

    private static func written(grade: Double) -> (String, Color) {
        let tenths = (grade * 10).rounded() / 10
        return ((tenths == 0 ? "" : tenths > 0 ? "+" : "−") + Format.number(abs(tenths), decimals: 1) + "%", RoadAhead.color(grade: tenths))
    }

    /// Whether going from `old` to these can wait: the same but for figures that drift (power, speed, distance…). A new
    /// target, a second on the clock, a dropped strap or a stop never waits.
    func canWait(after old: RideNumbers) -> Bool {
        guard target == old.target || (drifts && old.drifts && abs(target - old.target) < 25), drifts == old.drifts, matters == old.matters, zone == old.zone, free == old.free, ergReady == old.ergReady, place == old.place, last.label == old.last.label, note == old.note,
              attacking == old.attacking, (draft == 0) == (old.draft == 0),
              time == old.time, waiting == old.waiting, (power == 0) == (old.power == 0), figures.count == old.figures.count else { return false }
        return zip(figures, old.figures).allSatisfy { $0.isBlank == $1.isBlank && $0.label == $1.label }
    }
}

/// One of the figures with your power: cadence, heart rate or speed.
struct RideFigure: Identifiable, Equatable {
    let id: String
    let value: String
    /// What's under it (`RPM`, `BPM Z3`).
    let label: String
    /// White, but where a colour says something: amber for legs turning too slowly.
    let color: Color
    /// The label's: a heart rate's in its zone's colour.
    var labelColor: Color = Theme.glassLabel
    /// Nothing to read: no strap, legs still, stopped.
    var isBlank: Bool { value == "--" || value.allSatisfy { !$0.isNumber || $0.wholeNumberValue == 0 } }

    /// `aim`: the cadence the workout's step asks for, which stands in for the unit.
    static func all(cadence: Double, aim: Int? = nil, heart: Double?, maxHR: Double, speed: Double, units: Units) -> [RideFigure] {
        let rpm = Int(cadence.rounded())
        let beats = tr("BPM", comment: "Unit: heartbeats a minute. Very short.")
        let zone = heart.map { heartZone($0 / max(maxHR, 120)) }
        return [
            RideFigure(id: "cadence", value: Format.integer(rpm), label: aim.map { "\(tr("AIM")) \(Format.integer($0))" } ?? tr("RPM", comment: "Unit: pedal turns a minute (cadence). Very short."),
                       color: rpm > 0 && rpm < (aim.map { $0 - 10 } ?? 70) ? Theme.orange : .white),
            RideFigure(id: "heart", value: heart.map { Format.integer(Int($0.rounded())) } ?? "--",
                       label: zone.map { "\(beats) Z\(Format.integer($0.number))" } ?? beats, color: heart == nil ? Theme.glassLabel : .white,
                       labelColor: zone?.color ?? Theme.glassLabel),
            RideFigure(id: "speed", value: Format.speed(speed, units), label: Format.speedUnit(units).inCapitals, color: .white),
        ]
    }

    private static func heartZone(_ f: Double) -> (number: Int, color: Color) {
        f < 0.6 ? (1, Zone.z1.color) : f < 0.7 ? (2, Zone.z2.color) : f < 0.8 ? (3, Zone.z3.color) : f < 0.9 ? (4, Zone.z5.color) : (5, Zone.z6.color)
    }
}

extension HUDPlace {
    /// The time left on the clock. The ramp test ends when you do, so it has none.
    @MainActor static func timeLeft(_ engine: RideEngine) -> String { rampRunning(engine) ? "—" : Format.clock(engine.remainingTime) }

    /// The ramp test, with its ramp still running.
    @MainActor static func rampRunning(_ engine: RideEngine) -> Bool {
        engine.workout?.isTest == true && !engine.rampOver && engine.phase == .riding
    }

    @MainActor init(_ engine: RideEngine) {
        let ramp = Self.rampRunning(engine)
        if engine.isRace {
            value = engine.phase == .neutral ? "—" : tr("P\(engine.position)", comment: "Ride screen badge: your place in the race, P for position (P3). Two or three characters.")
            leads = engine.position == 1 && engine.phase != .neutral
        } else if ramp {
            value = engine.workoutStep.map { $0.step.role == .ramp ? "\(Format.integer(Int(($0.step.from * 100).rounded())))%" : "—" } ?? "—"
        } else if let w = engine.workout {
            value = "\(Format.integer(Int((min(engine.elapsed / max(w.duration, 1), 1) * 100).rounded())))%"
        } else {
            value = tr("L\(engine.lap ?? 1)", comment: "Ride screen badge: the lap you're on, L for lap (L2). Two or three characters.")
        }
        switch engine.phase {
        case .neutral: label = tr("NEUTRAL", comment: "Ride screen badge: the neutral roll-out before a race starts. Very short.")
        case .racing:
            if let pts = engine.standings.first(where: \.isUser)?.points {
                label = tr("\(pts) PTS", comment: "Ride screen badge: your points in a points race. Very short.")
            } else if let laps = engine.lapCount, laps > 1, let lap = engine.lap {
                label = tr("OF \(engine.fieldSize) · L\(min(lap, laps))/\(laps)", comment: "Ride screen badge, under your place: out of how many riders (first number), then the lap of how many laps (L2/5). Very short.")
            } else {
                label = tr("OF \(engine.fieldSize)", comment: "Ride screen badge, under your place (P3): out of how many riders. Very short.")
            }
        case .riding:
            label = ramp ? tr("OF FTP", comment: "Ride screen badge in the ramp test, under a percentage: the percentage is of your threshold power (FTP). Very short.")
                : engine.workout != nil ? tr("DONE", comment: "Ride screen badge, under a percentage: how much of the workout is done. Very short.")
                : tr("LAP", comment: "Ride screen badge: under the lap you're on. Very short.")
        case .cooldown: label = tr("COOL-DOWN", comment: "Ride screen badge: the cool-down after a race. Very short.")
        case .finished: label = tr("DONE", comment: "Ride screen badge, under a percentage: how much of the workout is done. Very short.")
        }
    }

    @MainActor init(_ session: MultiplayerSession) {
        if session.isRace, session.phase != .waiting {
            value = tr("P\(max(session.myPosition, 1))", comment: "Ride screen badge: your place in the race, P for position (P3). Two or three characters.")
            // Your place is in your category's race.
            label = session.raceCategory.map { tr("OF \(max(session.standings.count, 1)) · CAT \($0.rawValue)", comment: "Ride screen: under your place (P3), how many are racing and your category letter. Very short, in capitals.") }
                ?? tr("OF \(max(session.standings.count, 1))", comment: "Ride screen badge, under your place (P3): out of how many riders. Very short.")
            leads = session.myPosition == 1
        } else {
            let lap = max(session.lapsDone + 1, 1)
            value = tr("L\(lap)", comment: "Ride screen badge: the lap you're on, L for lap (L2). Two or three characters.")
            label = tr("LAP", comment: "Ride screen badge: under the lap you're on. Very short.")
        }
    }
}

extension HUDPlace {
    /// Riding with others, last on the strip: the lap of how many in a race, or the people on the road.
    @MainActor static func last(_ s: MultiplayerSession) -> HUDPlace {
        if s.isRace {
            let lap = max(s.lapsDone + 1, 1), laps = s.event.laps
            return HUDPlace(value: laps > 0 && s.event.mode != .hillClimb ? "\(Format.integer(min(lap, laps)))/\(Format.integer(laps))" : Format.integer(lap),
                            label: tr("LAP", comment: "Ride screen: under the lap number. Very short, in capitals."))
        }
        return HUDPlace(value: Format.integer(s.humansOnMap), label: s.humansOnMap == 1 ? tr("PERSON") : tr("PEOPLE"))
    }
}

/// The figures on show, changed at most twice a second: the trainer's tick is ten times that, which is too quick to read
/// and would have the panels laid out, and the power's digits moving, all the time.
@MainActor final class HeldNumbers {
    static let interval = 0.45
    private var shown: RideNumbers?
    private var since = -Double.infinity

    func show(_ next: RideNumbers, at now: Double) -> RideNumbers {
        if let shown, shown == next || (now - since < Self.interval && next.canWait(after: shown)) { return shown }
        shown = next
        since = now
        return next
    }
}

/// Anything drawn from the ride, changed no more often than its figures are.
@MainActor final class Held<Value: Equatable> {
    private var shown: Value?
    private var since = -Double.infinity

    func show(_ next: Value) -> Value {
        let now = ProcessInfo.processInfo.systemUptime
        if let shown, shown == next || now - since < HeldNumbers.interval { return shown }
        shown = next
        since = now
        return next
    }
}

/// Draws from the ride's figures, and again only when they (or `key`, what else its drawing depends on) change.
struct WithRideNumbers<Content: View>: View {
    /// Reads the figures: from a ride of your own, or one with others.
    let read: @MainActor () -> RideNumbers
    var key: [CGFloat] = []
    var name = "numbers"
    @ViewBuilder let content: (RideNumbers) -> Content
    @State private var held = HeldNumbers()

    var body: some View {
        Shown(numbers: held.show(read(), at: ProcessInfo.processInfo.systemUptime), key: key, name: name, content: content).equatable()
    }

    private struct Shown: View, Equatable {
        let numbers: RideNumbers
        let key: [CGFloat]
        let name: String
        let content: (RideNumbers) -> Content

        nonisolated static func == (a: Shown, b: Shown) -> Bool { a.numbers == b.numbers && a.key == b.key }
        var body: some View {
            let _ = HUDDraws.count(name)
            content(numbers)
        }
    }
}

/// The time ridden; stopped with a foot on the road, it says PAUSED, as the clock is waiting for you to pedal.
struct TimeRidden: View {
    let numbers: RideNumbers
    var size: CGFloat = 16

    var body: some View {
        HUDMetric(value: numbers.time,
                  label: numbers.waiting ? tr("PAUSED") : tr("TIME", comment: "Ride screen: the label under the time ridden. Very short."),
                  size: size, color: numbers.waiting ? Theme.yellow : .white)
    }
}

extension View {
    /// Figures change at once, however the panel round them is moving: rolling or fading digits are a blur for as long as
    /// they turn, and power turns all the time.
    func steadyDigits() -> some View { transaction { $0.animation = nil } }
}
