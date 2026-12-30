import SwiftUI
import BikarCore
import BikarApp

/// What's next, as the road's panel says it: a climb, an effort, the finish, a workout's next step. Worked out from the
/// ride each tick, but drawn again only when something it says changes.
struct RoadAhead: Equatable {
    /// A column of the little picture: how high, in twentieths, and its colour.
    struct Column: Equatable {
        var height: Int
        var hex: UInt32
        /// Behind you.
        var done = false
    }

    var symbol: String
    var title: String
    var color: Color
    /// How steep it is or how many watts (big, in `factColor`), and how long it is.
    var fact: String?
    var factColor: Color = .white
    var length: String?
    /// A line of words where there's no fact.
    var detail: String?
    var countdown: String?
    /// Under the countdown: how far to it, or to its end.
    var under: String?
    var columns: [Column] = []

    /// The colour of a gradient, wherever the ride screen shows one: easy white, a climb amber then red, a descent cyan.
    static func color(grade: Double) -> Color {
        grade >= 7 ? Theme.magenta : grade >= 3 ? Theme.orange : grade <= -2 ? Theme.cyan : .white
    }

    static let columnCount = 18

    /// The road from `a` to `b` in columns, from its own lowest point to its highest (never less than 12 m, so that a flat
    /// road looks flat), each in the colour of the zone the road asks for, as on the course's strip.
    static func profile(_ c: Course, _ a: Double, _ b: Double, at d: Double? = nil) -> [Column] {
        let n = columnCount, step = (b - a) / Double(n)
        guard step > 0 else { return [] }
        let heights = (0..<n).map { c.elevation(at: a + (Double($0) + 0.5) * step) }
        let lo = heights.min() ?? 0, span = max((heights.max() ?? 0) - lo, 12)
        return heights.enumerated().map { i, h in
            let x = a + (Double(i) + 0.5) * step
            return Column(height: 4 + Int(((h - lo) / span * 16).rounded()), hex: Zone(pct: c.segment(at: x).targetPct).hex, done: d.map { x < $0 } ?? false)
        }
    }

    /// The next kilometre, from a mark every 50 m so it isn't a new picture all the time.
    private static func roadProfile(_ c: Course, at d: Double) -> [Column] {
        let from = (d / 50).rounded(.down) * 50
        return profile(c, from, min(from + 1000, max(c.totalLength, from + 50)))
    }

    // MARK: From a ride

    @MainActor init(_ engine: RideEngine) {
        let c = engine.course, d = engine.distance, units = engine.settings.units
        func time(_ a: Double, _ b: Double) -> String { Format.clock(engine.timeAtYourPace(from: a, to: b)) }
        switch engine.phase {
        case .neutral:
            self.init(symbol: "flag.fill", title: tr("NEUTRAL ROLL-OUT", comment: "Ride screen card: the neutral start before a race. Short."), color: Theme.cyan,
                      detail: tr("Race starts in \(Format.shortDistance(c.raceStart - d, units))", comment: "Ride screen card: %@ is a distance (850 m)."),
                      countdown: time(d, c.raceStart), columns: Self.roadProfile(c, at: d))
            return
        case .cooldown, .finished:
            if engine.mode == .race && engine.eliminated["you"] != nil {
                self.init(symbol: "xmark", title: tr("ELIMINATED", comment: "Ride screen card: you're out of an elimination race. Short."), color: Theme.magenta,
                          detail: tr("Your race is over"), columns: Self.roadProfile(c, at: d))
            } else {
                self.init(symbol: "wind", title: tr("COOL-DOWN", comment: "Ride screen card: the easy riding after a race or workout. Short."), color: Theme.cyan,
                          detail: tr("Spin it out, you've earned it"), countdown: Format.clock(engine.remainingTime), columns: Self.roadProfile(c, at: d))
            }
            return
        case .riding:
            if let info = engine.workoutStep, let w = engine.workout {
                self.init(workout: w, info: info, engine: engine)
                return
            }
        case .racing:
            if let mark = engine.nextEliminationPoint, mark - d < 1500 {
                self.init(symbol: "exclamationmark.triangle.fill", title: tr("ELIMINATION AHEAD", comment: "Ride screen card: an elimination point is coming in an elimination race. Short."),
                          color: Theme.magenta, detail: tr("Last rider over the line is out · \(Format.shortDistance(mark - d, units))", comment: "Ride screen card: %@ is the distance to the elimination line (850 m)."),
                          countdown: time(d, mark), columns: Self.roadProfile(c, at: d))
                return
            }
        }
        if let f = c.feature(containing: d) {
            self.init(on: f, in: c, at: d, units: units, countdown: time(d, f.end),
                      effort: f.kind == .effort ? tr("Hold \(engine.aimWatts) W", comment: "Ride screen card: the power to hold, in watts.") : nil)
        } else if let f = c.nextFeature(after: d), f.start < c.raceFinish {
            self.init(next: f, in: c, at: d, units: units, countdown: time(d, f.start))
        } else if engine.phase == .riding {
            self.init(symbol: "road.lanes", title: tr("LAP \(engine.lap ?? 1)", comment: "Ride screen card: the lap you're on. Short."), color: Theme.cyan,
                      detail: tr("The road sets the effort · tap + or − to change it"), columns: Self.roadProfile(c, at: d))
        } else {
            self.init(symbol: "flag.checkered", title: tr("TO THE FINISH", comment: "Ride screen card: the run-in to the finish line. Short."), color: .white,
                      detail: tr("\(Format.shortDistance(c.raceFinish - d, units)) to go", comment: "Ride screen card: the distance left to the finish (1.2 km)."),
                      countdown: time(d, c.raceFinish), columns: Self.profile(c, max(c.raceFinish - 1000, 0), max(c.raceFinish, 1), at: d))
        }
    }

    /// Riding with others: the same card, over the lap you're on.
    @MainActor init(_ session: MultiplayerSession) {
        let c = session.course, units = session.settings.units, lap = max(c.totalLength, 1)
        let d = session.you.s.clamped(0, lap)
        func time(_ metres: Double) -> String? { session.speed > 1 ? Format.clock(metres / session.speed) : nil }
        if session.you.line < 0, let f = c.feature(containing: d) {
            self.init(on: f, in: c, at: d, units: units, countdown: time(f.end - d), effort: nil)
        } else if session.you.line < 0, let f = c.nextFeature(after: d) {
            self.init(next: f, in: c, at: d, units: units, countdown: time(f.start - d))
        } else {
            self.init(symbol: "road.lanes", title: tr("LAP \(max(session.lapsDone + 1, 1))", comment: "Ride screen card: the lap you're on. Short."), color: Theme.cyan,
                      detail: tr("\(Format.shortDistance(lap - d, units)) to go", comment: "Ride screen card: the distance left to the finish (1.2 km)."),
                      countdown: time(lap - d), columns: Self.roadProfile(c, at: d))
        }
    }

    private static func inDistance(_ metres: Double, _ units: Units) -> String {
        tr("in \(Format.shortDistance(metres, units))", comment: "Ride screen card: how far away the next climb or effort starts (850 m).")
    }

    /// Its name: the climb's own, or what it is; an effort's repeat with how many there are.
    @MainActor private static func name(_ f: CourseFeature) -> String {
        if f.kind == .climb { return f.name?.uppercased() ?? tr("CLIMB", comment: "Ride screen card: a climb with no name of its own. Very short.") }
        return f.rep.map { tr("REP \($0)/\(f.repCount ?? $0)", comment: "Ride screen card: which repeat of an effort you're on, of how many (REP 2/5). Short.") }
            ?? f.name?.uppercased() ?? tr("EFFORT", comment: "Ride screen card: a hard effort on the course. Short.")
    }

    private static func next(_ what: String) -> String { tr("NEXT ▸ \(what)", comment: "Ride screen card: what's coming next on the course. Short.") }

    private static func percent(_ grade: Double) -> String { Format.number(grade, decimals: 1) + "%" }

    /// On a climb or in an effort: how steep, how far to the top, and the time left.
    @MainActor private init(on f: CourseFeature, in c: Course, at d: Double, units: Units, countdown: String?, effort: String?) {
        let climb = f.kind == .climb, zone = Zone(pct: c.segment(at: d).targetPct)
        let left = Format.shortDistance(f.end - d, units)
        self.init(symbol: climb ? "mountain.2.fill" : "bolt.fill", title: Self.name(f), color: climb ? Theme.orange : zone.color,
                  fact: climb ? Self.percent(f.avgGrade) : effort, factColor: climb ? Self.color(grade: f.avgGrade) : zone.color,
                  countdown: countdown, under: tr("\(left) to go", comment: "Ride screen card: the distance left to the finish (1.2 km)."), columns: Self.profile(c, f.start, f.end, at: d))
    }

    /// The next one: how steep and how long it is, and how soon.
    @MainActor private init(next f: CourseFeature, in c: Course, at d: Double, units: Units, countdown: String?) {
        let climb = f.kind == .climb, zone = Zone(pct: c.segment(at: (f.start + f.end) / 2).targetPct)
        self.init(symbol: climb ? "mountain.2.fill" : "bolt.fill", title: Self.next(Self.name(f)), color: climb ? Theme.orange : zone.color,
                  fact: climb ? Self.percent(f.avgGrade) : Format.clock(f.estDuration), factColor: climb ? Self.color(grade: f.avgGrade) : zone.color,
                  length: Format.shortDistance(f.length, units), countdown: countdown, under: Self.inDistance(f.start - d, units),
                  columns: Self.profile(c, f.start, f.end))
    }

    /// A workout: the step after this one, its watts and its length, and the time this one has left; the ramp test and the
    /// last step say what they always have.
    @MainActor private init(workout w: Workout, info: (index: Int, step: WorkoutStep, left: Double), engine: RideEngine) {
        let left = Format.clock(info.left), s = info.step, columns = Self.steps(w, at: engine.elapsed, info.index)
        if s.role == .ramp {
            let next = Int((engine.profile.ftp * s.from + Workout.rampWatts(ftp: engine.profile.ftp).step).rounded())
            self.init(symbol: "stairs", title: s.title.inCapitals, color: Zone(pct: s.from).color,
                      detail: tr("Hold it as long as you can · next step \(next) W", comment: "Ride screen card in the ramp test: the next step's power in watts."),
                      countdown: left, columns: columns)
        } else if s.role == .cooldown, w.isTest, engine.rampOver {
            self.init(symbol: "checkmark", title: tr("TEST DONE · COOL DOWN", comment: "Ride screen card: the ramp test is over, now ride easy. Short."), color: Theme.cyan,
                      detail: engine.ftpEstimate.map { tr("Your threshold: \(Int($0)) W", comment: "Ride screen card after the ramp test: your new threshold power (FTP) in watts.") }
                          ?? tr("Too short to measure a threshold"),
                      countdown: left, columns: columns)
        } else if info.index + 1 < w.steps.count {
            let next = w.steps[info.index + 1], zone = Zone(pct: next.pct(at: next.seconds / 2))
            let watts = Int((engine.profile.ftp * next.pct(at: 0) * (1 + engine.bias)).rounded())
            self.init(symbol: next.role == .work ? "bolt.fill" : "wind", title: Self.next(next.title.inCapitals), color: zone.color,
                      fact: next.isFree ? tr("FREE", comment: "Ride screen: a workout step with no power target, ride as hard as you like. Very short.")
                          : tr("\(watts) W", comment: "Ride screen: the power target in watts. Very short."),
                      factColor: zone.color, length: Format.clock(next.seconds), countdown: left, columns: columns)
        } else {
            self.init(symbol: "flag.checkered", title: s.title.inCapitals, color: Theme.cyan,
                      detail: s.role == .cooldown ? tr("Spin it out, you've earned it") : tr("Ride steady"), countdown: left, columns: columns)
        }
    }

    /// The step you're on and the one after it in columns, as high as their watts.
    private static func steps(_ w: Workout, at t: Double, _ i: Int) -> [Column] {
        let from = w.steps[..<i].reduce(0) { $0 + $1.seconds }
        let span = w.steps[i..<min(i + 2, w.steps.count)].reduce(0) { $0 + $1.seconds }
        let top = max(w.steps.map { max($0.from, $0.to) }.max() ?? 1, 1)
        return (0..<columnCount).map { n in
            let at = from + (Double(n) + 0.5) * span / Double(columnCount), pct = w.pct(at: at)
            return Column(height: max(Int((pct / top * 20).rounded()), 2), hex: Zone(pct: pct).hex, done: at < t)
        }
    }

    init(symbol: String, title: String, color: Color, fact: String? = nil, factColor: Color = .white, length: String? = nil, detail: String? = nil,
         countdown: String? = nil, under: String? = nil, columns: [Column] = []) {
        (self.symbol, self.title, self.color, self.fact, self.factColor) = (symbol, title, color, fact, factColor)
        (self.length, self.detail, self.countdown, self.under) = (length, detail, countdown, under)
        self.columns = columns
    }

    /// Whether going from `old` to this can wait a moment: only its distances and its picture have moved on.
    func canWait(after old: RoadAhead) -> Bool {
        title == old.title && symbol == old.symbol && fact == old.fact && countdown == old.countdown && detail == old.detail
    }
}

/// What's next, changed no more often than the figures are (`HeldNumbers`).
@MainActor final class HeldRoad {
    private var shown: RoadAhead?
    private var since = -Double.infinity

    func show(_ next: RoadAhead, at now: Double) -> RoadAhead {
        if let shown, shown == next || (now - since < HeldNumbers.interval && next.canWait(after: shown)) { return shown }
        shown = next
        since = now
        return next
    }
}

/// What's next, drawn: its mark and name along the top; under them the road in columns, how steep and how long it is, and
/// at the end the time to it, with the distance under that. The same height whatever it says.
struct RoadAheadCard: View, Equatable {
    let road: RoadAhead
    let size: DashSize
    /// The whole panel's, with no map over it: bigger, the road in columns across the foot of it.
    var alone = false

    nonisolated static func == (a: RoadAheadCard, b: RoadAheadCard) -> Bool { a.road == b.road && a.size == b.size && a.alone == b.alone }

    var body: some View {
        let _ = HUDDraws.count("next")
        let countdown = size.countdown * (alone ? 1.3 : 1)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: road.symbol).font(.system(size: 11 * Theme.textScale, weight: .black)).foregroundStyle(road.color)
                Text(road.title).font(Theme.mono(alone ? 14 : 12, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
            .frame(height: (alone ? 19 : 16) * Theme.textScale)
            HStack(alignment: .center, spacing: 6) {
                if let detail = road.detail {
                    Text(detail).font(Theme.body(11, .semibold)).foregroundStyle(Theme.glassLabel).lineLimit(2).minimumScaleFactor(0.75)
                } else {
                    if !alone { RoadColumns(columns: road.columns).frame(width: size.side * 0.18) }
                    VStack(alignment: .leading, spacing: -1) {
                        if let fact = road.fact { Text(fact).font(Theme.mono(countdown * 0.68, .black)).foregroundStyle(road.factColor) }
                        if let length = road.length { Text(length).font(Theme.mono(10, .bold)).foregroundStyle(Theme.glassLabel) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    // An hour's climb gives way to how steep it is, not the other way about.
                    .layoutPriority(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: -2) {
                    if let c = road.countdown { Text(c).font(Theme.mono(countdown, .black)).monospacedDigit().foregroundStyle(.white).steadyDigits() }
                    if let under = road.under { Text(under).font(Theme.mono(10, .bold)).foregroundStyle(Theme.glassLabel) }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .layoutPriority(road.detail == nil ? 0 : 1)
            }
            .frame(height: (countdown * 1.2 + 11) * Theme.textScale)
            if alone { RoadColumns(columns: road.columns).frame(minHeight: 14, maxHeight: .infinity).padding(.top, 3) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([road.title, road.fact, road.length, road.detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue([road.countdown, road.under].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("whatsNext")
    }
}

/// The little picture of the road ahead: pixel columns, as on the course's strip.
private struct RoadColumns: View {
    let columns: [RoadAhead.Column]

    var body: some View {
        Canvas { ctx, size in
            let step = size.width / CGFloat(max(columns.count, 1))
            for (i, c) in columns.enumerated() {
                let h = size.height * CGFloat(c.height) / 20
                ctx.fill(Path(CGRect(x: CGFloat(i) * step, y: size.height - h, width: max(step - 1, 1), height: h)),
                         with: .color(Color(hex: c.hex).opacity(c.done ? 0.35 : 1)))
            }
        }
        .keepsLeftToRight()
    }
}
