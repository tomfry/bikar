import Foundation

/// What a solo ride is: just riding the route, racing the computer riders on it, or a structured workout.
/// Whichever you pick, the road is the route's own: its hills and its length come from the map.
public enum SoloMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case justRide, race, workout
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .justRide: tr("Just ride", comment: "A solo ride's mode: riding the route with no race or workout. Short.")
        case .race: tr("Race", comment: "A solo ride's mode: racing the computer riders. Short (a noun).")
        case .workout: tr("Workout", comment: "A solo ride's mode: a structured training session. Short.")
        }
    }

    public var symbol: String {
        switch self {
        case .justRide: "bicycle"
        case .race: "flag.checkered"
        case .workout: "waveform.path.ecg"
        }
    }

    public var blurb: String {
        switch self {
        case .justRide: tr("Ride the route with the bunch. The road sets the effort; you make it harder or easier.")
        case .race: tr("Race the computer riders over laps of the route.")
        case .workout: tr("A structured session with a coach: the trainer holds each target, and lets go for the sprints.")
        }
    }
}

/// How a solo race is won.
public enum RaceFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case road, points, elimination
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .road: tr("Road race", comment: "A solo race's format: first over the line wins. Short.")
        case .points: tr("Points race", comment: "A race won on points at sprints, summits and the finish. Short.")
        case .elimination: tr("Elimination", comment: "A race where the last rider each lap is out. Short.")
        }
    }

    public var symbol: String {
        switch self {
        case .road: "flag.checkered"
        case .points: "star.circle.fill"
        case .elimination: "person.fill.xmark"
        }
    }

    public var blurb: String {
        switch self {
        case .road: tr("First over the line wins.")
        case .points: tr("Points at every sprint and summit, double at the finish. Most points wins.")
        case .elimination: tr("The last rider over each checkpoint is out. The last two sprint for the line.")
        }
    }

    /// Points for the first four over a sprint or summit line, and over the finish (double).
    public static let bannerPoints = [5, 3, 2, 1]
    public static let finishPoints = [10, 6, 4, 2]
}

/// The solo ride's choices, beyond the map.
public struct SoloPlan: Codable, Hashable, Sendable {
    public var mode: SoloMode = .justRide
    /// Just ride: how long, in minutes.
    public var rideMinutes: Int = 45
    /// Race: how many laps of the route, and how it's won.
    public var raceLaps: Int = 2
    public var raceFormat: RaceFormat = .road
    public var powerUps: Bool = true
    /// Workout: which one (`Workout.library`, the ramp test, or `custom`).
    public var workoutID: String = "ss-30"
    /// A workout of your own (imported or built), carried here whole when it's the one chosen.
    public var custom: Workout? = nil
    /// Workout: the bunch rides the session with you (off: you ride alone).
    public var company: Bool = true
    /// Workout: the whole session a little easier or harder, as a fraction (−0.1 is 90%).
    public var workoutBias: Double = 0
    /// Workout: sprints of half a minute or less are ridden free, out of ERG.
    public var freeSprints: Bool = true
    /// Workout: hold your heart rate at or under this (bpm) in the steady and easy parts, by easing the power.
    public var hrCap: Int? = nil

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SoloPlan()
        mode = (try? c.decodeIfPresent(SoloMode.self, forKey: .mode)) ?? d.mode
        rideMinutes = (try? c.decodeIfPresent(Int.self, forKey: .rideMinutes)) ?? d.rideMinutes
        raceLaps = (try? c.decodeIfPresent(Int.self, forKey: .raceLaps)) ?? d.raceLaps
        raceFormat = (try? c.decodeIfPresent(RaceFormat.self, forKey: .raceFormat)) ?? d.raceFormat
        powerUps = (try? c.decodeIfPresent(Bool.self, forKey: .powerUps)) ?? d.powerUps
        workoutID = (try? c.decodeIfPresent(String.self, forKey: .workoutID)) ?? d.workoutID
        custom = (try? c.decodeIfPresent(Workout.self, forKey: .custom)) ?? nil
        company = (try? c.decodeIfPresent(Bool.self, forKey: .company)) ?? d.company
        workoutBias = ((try? c.decodeIfPresent(Double.self, forKey: .workoutBias)) ?? d.workoutBias).clamped(-0.2, 0.2)
        freeSprints = (try? c.decodeIfPresent(Bool.self, forKey: .freeSprints)) ?? d.freeSprints
        hrCap = (try? c.decodeIfPresent(Int.self, forKey: .hrCap)) ?? nil
    }

    /// The workout chosen, whichever mode is showing.
    public var chosenWorkout: Workout {
        if let custom, custom.id == workoutID { return custom }
        return Workout.find(workoutID) ?? Workout.library[0]
    }

    public var workout: Workout? { mode == .workout ? chosenWorkout : nil }

    /// Chooses a workout: one of your own is carried in the plan, a library one by its id.
    public mutating func choose(_ w: Workout) {
        workoutID = w.id
        custom = w.origin == .imported || w.origin == .built ? w : nil
        // Holding a heart rate is for steady riding; the test is ridden as it comes.
        if w.isTest { workoutBias = 0; hrCap = nil }
    }

    /// Whether the heart-rate hold applies to a step: the steady and easy parts, never an effort.
    public static func holdsHeartRate(_ step: WorkoutStep) -> Bool { step.role != .work && step.role != .ramp && !step.isFree }

    /// How long a ride or workout runs, in seconds (a race runs by distance instead).
    public var plannedSeconds: Double? {
        switch mode {
        case .justRide: Double(rideMinutes * 60)
        case .workout: workout?.duration
        case .race: nil
        }
    }

    public static let rideLengths = [20, 30, 45, 60, 75, 90, 120, 180]
}

// MARK: - Courses

extension CourseGenerator {
    /// A solo ride on its route: laps of the map's own road, with its real gradients, banners and forks.
    /// - Just ride: the road sets the effort (`pctForGrade`, an endurance pace), for as long as you've chosen.
    /// - Race: a short neutral roll-out, then `raceLaps` laps to the line, then a cool-down; the road paces it a
    ///   little harder.
    /// - Workout: the workout sets the effort, by time; the road is long enough for it at any speed.
    public static func makeSolo(_ req: CourseRequest, plan: SoloPlan, ftp: Double, mass: Double) -> Course {
        let design = req.design
        let lap = MapLap.of(design)
        let lapLength = max(lap.length, 100)
        let km = tr("\(Format.number(lapLength / 1000, decimals: 1)) km", comment: "A distance in kilometres: %@ is the number (12.5).")
        var pieces: [(length: Double, role: Piece)] = []
        let name: String
        let subtitle: String
        switch plan.mode {
        case .race:
            let laps = max(plan.raceLaps, 1)
            let race = lapLength * Double(laps)
            let rollOut = min(800, lapLength * 0.1)
            pieces = [(rollOut, .rollOut), (race - rollOut, .race), (1500, .cooldown)]
            name = tr("\(plan.raceFormat.title) · \(design.name)", comment: "A solo race's name: the kind of race, then the map's name.")
            subtitle = laps == 1 ? tr("1 lap of \(km)", comment: "A solo race's length: %@ is the lap's length (8.2 km).")
                : tr("\(laps) laps of \(km)", comment: "A solo race's length: the number of laps, then the lap's length (8.2 km).")
        case .justRide:
            // Long enough for the time at any sensible pace; the ride ends on the clock.
            let seconds = Double(plan.rideMinutes * 60)
            pieces = [(seconds * 16 + 2000, .ride)]
            name = "\(design.name)"
            subtitle = tr("Just ride · \(plan.rideMinutes) min · laps of \(km)", comment: "A solo ride's description: minutes, then the lap's length (8.2 km).")
        case .workout:
            let w = plan.workout ?? Workout.library[0]
            // Road for the session at any speed, with room to stretch it (an extra rep, a longer cool-down) and a
            // lap in hand for starting where the road suits it (`WorkoutRoute`).
            pieces = [((w.duration + 1800) * 16 + 2000 + lapLength, .ride)]
            name = w.name
            subtitle = tr("Workout · \(w.minutes) min · \(design.name)", comment: "A workout ride's description: minutes, then the map's name.")
        }
        // The road's pace (`roadPct`), at each leg's own gradient: what the times are estimated from. As you ride, the
        // target follows the smoothed gradient where you are (`Course.targetPct(at:)`), from the same function.
        func pace(_ s: Segment, _ role: Piece) -> Double {
            switch role {
            case .rollOut: roadPct(grade: s.grade, kind: .warmup, mode: plan.mode)
            case .cooldown: roadPct(grade: s.grade, kind: .cooldown, mode: plan.mode)
            // A sprint leg: flat out in a race, a threshold push on a ride (still enough to time it as a sprint).
            case .race: s.kind == .effort ? s.targetPct : roadPct(grade: s.grade, kind: s.kind, mode: plan.mode)
            case .ride: s.kind == .effort ? 1.0 : roadPct(grade: s.grade, kind: s.kind, mode: plan.mode)
            }
        }
        var segments: [Segment] = []
        var at = 0.0
        let lapSegs = lap.course.segments, lapStarts = lap.course.starts
        for (length, role) in pieces {
            var remaining = length
            var first = true
            while remaining > 1e-3, segments.count < 40_000 {
                var m = at.truncatingRemainder(dividingBy: lapLength)
                if lapLength - m < 0.05 { m = 0; at = (at / lapLength).rounded() * lapLength }
                var i = 0
                while i + 1 < lapStarts.count && lapStarts[i + 1] <= m + 1e-4 { i += 1 }
                let end = i + 1 < lapStarts.count ? lapStarts[i + 1] : lapLength
                let piece = max(min(remaining, end - m), min(remaining, 0.05))
                var s = lapSegs.isEmpty ? Segment(kind: .flat, length: piece, grade: 0, targetPct: 0.7, estDuration: 0) : lapSegs[i]
                s.length = piece
                // A sprint leg cut short (or out of the race) is ridden as road.
                switch role {
                case .rollOut: s.kind = .warmup; s.label = first ? tr("Neutral roll-out", comment: "The start of a solo race, ridden easy before racing. Short.") : nil
                case .cooldown: s.kind = .cooldown; s.label = first ? tr("Cool-down", comment: "The easy riding at the end. Short.") : nil
                case .ride: if s.kind == .effort && plan.mode == .workout { s.kind = .flat }
                case .race: break
                }
                s.targetPct = pace(s, role)
                let v = Physics.steadySpeed(power: max(ftp * s.targetPct, 40), grade: s.grade, mass: mass)
                s.estDuration = piece / max(v, 0.5)
                s.rep = nil; s.repCount = nil
                segments.append(s)
                remaining -= piece
                at += piece
                first = false
            }
        }
        // Each piece's time as it will be ridden at the road's pace: through the smoothed road, carrying speed into the
        // climbs and out of the descents. What the HUD counts down to the top of a climb.
        segments = timed(Course(name: name, subtitle: subtitle, request: req, segments: segments, forks: [], road: lap.road), ftp: ftp, mass: mass)
        let probe = Course(name: name, subtitle: subtitle, request: req, segments: segments, forks: [], road: lap.road)
        // The lap's forks, once per lap: you choose afresh each lap. Ids count on, so each copy is its own fork; the
        // world finds the road by id modulo the lap's fork count.
        var forks: [CourseFork] = []
        let m = lap.forks.count
        let laps = Int((probe.totalLength / lapLength).rounded(.up))
        if m > 0 {
            for k in 0...laps {
                for f in lap.forks {
                    var c = f
                    c.id = k * m + f.id
                    c.start = f.start + Double(k) * lapLength
                    c.baseStart = c.start
                    c.tookAlt = nil
                    guard c.start > probe.raceStart + 1, c.start + c.mainLength < probe.raceFinish - 1 else { continue }
                    c.altSegments = c.altSegments.map { s in
                        var s = s
                        s.targetPct = plan.mode == .workout ? 0.7 : roadPct(grade: s.grade, kind: s.kind, mode: plan.mode)
                        let v = Physics.steadySpeed(power: max(ftp * s.targetPct, 40), grade: s.grade, mass: mass)
                        s.estDuration = s.length / max(v, 0.5)
                        return s
                    }
                    forks.append(c)
                }
            }
        }
        return Course(name: name, subtitle: subtitle, request: req, segments: segments, forks: forks, road: lap.road)
    }

    public enum Piece { case rollOut, race, ride, cooldown }

    /// The course's segments with their times (`estDuration`) as they're ridden at the road's pace from the start: a
    /// rider holding `Course.targetPct(at:)` on the road's own gradient, with the physics' inertia, in half-second steps.
    /// Steady speed on each leg's own gradient (the plan's first guess) misses the speed you carry into a climb off a
    /// descent, and the road easing into it: up to 18% too slow on a short climb after a fast descent.
    public static func timed(_ c: Course, ftp: Double, mass: Double) -> [Segment] {
        var segs = c.segments
        guard !segs.isEmpty else { return segs }
        let dt = 0.5
        var d = 0.0, t = 0.0
        var v = Physics.steadySpeed(power: max(ftp * c.targetPct(at: 0), 40), grade: c.grade(at: 0), mass: mass)
        var i = 0, last = 0.0
        while i < segs.count, t < 400_000 {
            let before = d
            v = max(Physics.step(v: v, power: max(ftp * c.targetPct(at: d), 40), grade: c.grade(at: d), mass: mass, dt: dt), 0.5)
            d += v * dt
            t += dt
            // Every piece whose end this step passed: when it was passed, between this step and the last.
            while i < segs.count, c.starts[i] + segs[i].length <= d {
                let crossed = t - dt * (d - (c.starts[i] + segs[i].length)) / max(d - before, 1e-9)
                segs[i].estDuration = max(crossed - last, 0)
                last = crossed
                i += 1
            }
        }
        return segs
    }

    /// The effort a solo ride's road asks for at a gradient, as a fraction of FTP: an endurance pace that climbs the zones
    /// with the road (`pctForGrade`), a touch harder in a race. The roll-out is capped easy and the cool-down is easy.
    /// One function for the plan's estimated times and for the trainer's target as you ride (`Course.targetPct(at:)`).
    public static func roadPct(grade: Double, kind: Segment.Kind, mode: SoloMode) -> Double {
        switch kind {
        case .warmup: return min(pctForGrade(grade), 0.62)
        case .cooldown: return 0.5
        default: return min(pctForGrade(grade) * (mode == .race ? 1.06 : 0.97), 1.15)
        }
    }
}
