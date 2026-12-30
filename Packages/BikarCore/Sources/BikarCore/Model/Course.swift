import Foundation

public enum CourseType: String, Codable, CaseIterable, Identifiable, Sendable {
    case flat, rolling, hilly, mountain, intervals, timeTrial, crit, hillRepeats, granFondo, recovery
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .flat: tr("Flat", comment: "A kind of course. Short.")
        case .rolling: tr("Rolling", comment: "A kind of course: small hills all the way. Short.")
        case .hilly: tr("Hilly", comment: "A kind of course. Short.")
        case .mountain: tr("Mountain", comment: "A kind of course: long climbs. Short.")
        case .intervals: tr("Intervals", comment: "A kind of course: structured efforts. Short.")
        case .timeTrial: tr("Time Trial", comment: "A kind of course: steady, against the clock. Short.")
        case .crit: tr("Crit", comment: "A kind of course: a criterium, short laps with sprints. Short.")
        case .hillRepeats: tr("Hill Repeats", comment: "A kind of course: one climb ridden again and again. Short.")
        case .granFondo: tr("Gran Fondo", comment: "A kind of course: a long day out (an Italian word riders use). Short.")
        case .recovery: tr("Coffee Ride", comment: "A kind of course: an easy, social ride. Short.")
        }
    }

    public var tagline: String {
        switch self {
        case .flat: tr("Steady endurance with tempo surges")
        case .rolling: tr("Short punchy rollers, never quite flat")
        case .hilly: tr("Climbs of 3–8 minutes, fast descents")
        case .mountain: tr("Long climbs at sweet spot to threshold")
        case .intervals: tr("Structured efforts, drawn as ramps")
        case .timeTrial: tr("Long, steady sweet spot against the clock")
        case .crit: tr("Laps of corner sprints and a kicker", comment: "A crit course: sprints out of corners, and a short steep rise (a kicker).")
        case .hillRepeats: tr("One climb, ridden again and again")
        case .granFondo: tr("A long day out: a bit of everything")
        case .recovery: tr("Easy spin, all chat, no pressure")
        }
    }

    /// Whether the course is described by its efforts rather than its climbs.
    public var countsEfforts: Bool { [.flat, .intervals, .timeTrial, .crit, .recovery].contains(self) }
}

public enum IntervalStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case sweetSpot, threshold, vo2, overUnders, sprints, pyramid, tempo, microBursts
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sweetSpot: tr("Sweet Spot", comment: "A kind of interval session: just under threshold. Short.")
        case .threshold: tr("Threshold", comment: "A kind of interval session: at your FTP. Short.")
        case .vo2: tr("VO₂ Max", comment: "A kind of interval session: very hard efforts of a few minutes. Short.")
        case .overUnders: tr("Over-Unders", comment: "A kind of interval session: just over and just under threshold, in turn. Short.")
        case .sprints: tr("Sprints", comment: "A kind of interval session. Short.")
        case .pyramid: tr("Pyramid", comment: "A kind of interval session: efforts getting longer then shorter. Short.")
        case .tempo: tr("Tempo", comment: "A kind of interval session: a solid, steady effort. Short.")
        case .microBursts: "40/20s"
        }
    }

    public var detail: String {
        switch self {
        case .sweetSpot: tr("10 min at 90%, 4 min easy", comment: "An interval session's efforts: percentages of FTP.")
        case .threshold: tr("8–12 min at 100%, 4 min easy", comment: "An interval session's efforts: percentages of FTP.")
        case .vo2: tr("3 min at 115%, 3 min easy", comment: "An interval session's efforts: percentages of FTP.")
        case .overUnders: tr("2 min at 95% / 1 min at 108%, ×3", comment: "An interval session's efforts: percentages of FTP.")
        case .sprints: tr("30 s at 140%, 2:30 easy", comment: "An interval session's efforts: percentages of FTP; 2:30 is minutes and seconds.")
        case .pyramid: tr("1-2-3-4-3-2-1 min at 108%", comment: "An interval session's efforts: percentages of FTP.")
        case .tempo: tr("15 min at 85%, 3 min easy", comment: "An interval session's efforts: percentages of FTP.")
        case .microBursts: tr("10 × 40 s at 120% / 20 s easy, in sets", comment: "An interval session's efforts: percentages of FTP.")
        }
    }
}

public enum Intensity: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy, moderate, hard
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .easy: tr("Easy", comment: "How hard a session is. Short.")
        case .moderate: tr("Moderate", comment: "How hard a session is. Short.")
        case .hard: tr("Hard", comment: "How hard a session is. Short.")
        }
    }
    public var terrainScale: Double { switch self { case .easy: 0.9; case .moderate: 1.0; case .hard: 1.08 } }
    public var intervalScale: Double { switch self { case .easy: 0.95; case .moderate: 1.0; case .hard: 1.04 } }
}

public struct CourseRequest: Codable, Hashable, Sendable {
    public var type: CourseType = .hilly
    public var intervalStyle: IntervalStyle = .threshold
    public var durationMin: Int = 45
    public var intensity: Intensity = .moderate
    public var seed: UInt64 = 7
    /// Which designed map the road is laid out on ("auto" picks one to suit).
    public var mapID: String = "auto"
    /// One lap of a set map (multiplayer): the world wraps it into a circuit you can ride round and round.
    public var isLap: Bool = false
    /// A solo ride's mode and its options. When set, the course is laps of the map's own road and `type`,
    /// `intervalStyle`, `durationMin` and `intensity` aren't used.
    public var solo: SoloPlan? = nil

    public init(type: CourseType = .hilly, intervalStyle: IntervalStyle = .threshold, durationMin: Int = 45, intensity: Intensity = .moderate, seed: UInt64 = 7, mapID: String = "auto", isLap: Bool = false) {
        self.type = type; self.intervalStyle = intervalStyle; self.durationMin = durationMin; self.intensity = intensity; self.seed = seed; self.mapID = mapID; self.isLap = isLap
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CourseRequest()
        type = try c.decodeIfPresent(CourseType.self, forKey: .type) ?? d.type
        intervalStyle = try c.decodeIfPresent(IntervalStyle.self, forKey: .intervalStyle) ?? d.intervalStyle
        durationMin = try c.decodeIfPresent(Int.self, forKey: .durationMin) ?? d.durationMin
        intensity = try c.decodeIfPresent(Intensity.self, forKey: .intensity) ?? d.intensity
        seed = try c.decodeIfPresent(UInt64.self, forKey: .seed) ?? d.seed
        mapID = try c.decodeIfPresent(String.self, forKey: .mapID) ?? d.mapID
        isLap = try c.decodeIfPresent(Bool.self, forKey: .isLap) ?? false
        solo = try? c.decodeIfPresent(SoloPlan.self, forKey: .solo)
    }

    /// The designed map this course runs on.
    public var design: RouteDesign { MapLibrary.find(mapID) ?? MapLibrary.auto(for: type, world: .auto, seed: seed) }
}

public struct Segment: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case warmup, flat, climb, descent, effort, recovery, cooldown }
    public var kind: Kind
    public var length: Double          // metres
    public var grade: Double           // percent
    public var targetPct: Double       // fraction of FTP
    public var estDuration: Double     // seconds at target power
    public var label: String?
    public var rep: Int?
    public var repCount: Int?
}

/// A climb or an interval rep: a contiguous run of segments the ride view and banter care about.
public struct CourseFeature: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case climb, effort }
    public var id: Int
    public var kind: Kind
    public var start: Double
    public var end: Double
    public var avgGrade: Double
    public var estDuration: Double
    public var name: String?
    public var rep: Int?
    public var repCount: Int?
    public var length: Double { end - start }
}

/// A point where the road splits: the default branch is the course as planned, the other is an
/// alternative of the opposite character (hills instead of flats, or the reverse) that rejoins later.
public struct CourseFork: Codable, Hashable, Sendable, Identifiable {
    public var id: Int
    /// The junction, in this course's distance.
    public var start: Double
    /// The junction in the course as generated, before any choices: where it sits on the map.
    public var baseStart: Double
    public var mainLength: Double
    public var altSegments: [Segment]
    public var altLength: Double
    public var mainTitle: String
    public var altTitle: String
    public var mainClimbs: Int
    public var altClimbs: Int
    public var mainAscent: Double
    public var altAscent: Double
    /// -1: the alternative branches off to the left, +1: to the right.
    public var altSide: Int
    /// nil until you reach the junction; then whether you took the alternative.
    public var tookAlt: Bool?
    /// Where this fork sits on the designed map: the split's start and end as fractions of the route.
    public var u0: Double = 0
    public var u1: Double = 0

    public var end: Double { start + (tookAlt == true ? altLength : mainLength) }
    public var leftIsAlt: Bool { altSide < 0 }
}

public struct Course: Codable, Sendable, Identifiable {
    public static let sampleStep = 5.0

    public let id: UUID
    public let name: String
    public let subtitle: String
    public let request: CourseRequest
    public let segments: [Segment]
    public let starts: [Double]
    public let totalLength: Double
    public let raceStart: Double
    public let raceFinish: Double
    public let elevations: [Double]
    public let features: [CourseFeature]
    public let estDuration: Double
    public let ascent: Double
    public let forks: [CourseFork]
    /// The map's roads this course is ridden on (a set map's lap), or nil for a course that is its own road. Heights and
    /// gradients come from the road (`RoadProfile`), so a ride, the shared lap and the 3D road are the same road.
    public let road: LapRoad?
    /// A course that is its own road: its profile.
    private let ownProfile: RoadProfile?
    /// On a lap road: where each lap starts along the course (laps with a fork's other road taken are longer), and the
    /// forks of each lap (indices into `forks`, by where they sit on the lap).
    private let lapStarts: [Double]
    private let lapForks: [[Int]]

    /// Heights are relative: the course starts this high.
    public static let startElevation = 40.0

    public init(name: String, subtitle: String, request: CourseRequest, segments: [Segment], forks: [CourseFork] = [], road: LapRoad? = nil,
         id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.request = request
        self.segments = segments
        self.forks = forks
        self.road = road

        var starts: [Double] = []
        var acc = 0.0
        for s in segments { starts.append(acc); acc += s.length }
        self.starts = starts
        self.totalLength = acc
        self.estDuration = segments.reduce(0) { $0 + $1.estDuration }

        // Race runs from the end of the warm-up to the start of the cool-down.
        var raceStart = 0.0
        for (i, s) in segments.enumerated() where s.kind == .warmup { raceStart = starts[i] + s.length }
        var raceFinish = acc
        if let i = segments.firstIndex(where: { $0.kind == .cooldown }) { raceFinish = starts[i] }
        self.raceStart = raceStart
        self.raceFinish = raceFinish

        // Laps of a lap road: each lap's start and its forks, for placing a distance on the road.
        var lapStarts: [Double] = [0], lapForks: [[Int]] = []
        if let road, road.length > 0 {
            let order = forks.indices.sorted { forks[$0].baseStart < forks[$1].baseStart }
            var k = 0
            while lapStarts[lapStarts.count - 1] <= acc + road.length, k < 100_000 {
                let lo = Double(k) * road.length, hi = lo + road.length
                let mine = order.filter { forks[$0].baseStart >= lo && forks[$0].baseStart < hi }
                lapForks.append(mine)
                let extra = mine.reduce(0.0) { $0 + (forks[$1].tookAlt == true ? forks[$1].altLength - forks[$1].mainLength : 0) }
                lapStarts.append(lapStarts[lapStarts.count - 1] + road.length + extra)
                k += 1
            }
            self.ownProfile = nil
        } else {
            // Its own road: the segments' exact rise, smoothed, carrying on at the end gradients past either end.
            self.ownProfile = RoadProfile(segments.map { RoadProfile.Run(length: $0.length, grade: $0.grade) })
        }
        self.lapStarts = lapStarts
        self.lapForks = lapForks

        // Heights every 5 m, for the profile's extent, the ascent and the climbs.
        let step = Course.sampleStep
        let count = Int(ceil(acc / step)) + 1
        var smooth = [Double](repeating: Course.startElevation, count: count)
        if let road {
            for i in 0..<count {
                let p = Self.place(min(Double(i) * step, acc), lapLength: road.length, forks: forks, lapStarts: lapStarts, lapForks: lapForks)
                smooth[i] = road.elevation(line: p.line, s: p.s) + Course.startElevation
            }
        } else if let ownProfile {
            for i in 0..<count { smooth[i] = ownProfile.elevation(at: min(Double(i) * step, acc)) + Course.startElevation }
        }
        self.elevations = smooth
        var gain = 0.0
        for i in 1..<count where smooth[i] > smooth[i - 1] { gain += smooth[i] - smooth[i - 1] }
        self.ascent = gain

        // A climb's name comes from its legs (`MapLap` names a set map's unnamed climbs by their streets).
        self.features = Course.buildFeatures(segments: segments, starts: starts, elevations: smooth)
    }

    private static func buildFeatures(segments: [Segment], starts: [Double], elevations: [Double]) -> [CourseFeature] {
        var out: [CourseFeature] = []
        func elev(_ d: Double) -> Double {
            let i = Int((d / sampleStep).rounded()).clamped(0, elevations.count - 1)
            return elevations[i]
        }
        var i = 0
        while i < segments.count {
            let kind: CourseFeature.Kind?
            switch segments[i].kind {
            case .climb: kind = .climb
            case .effort: kind = .effort
            default: kind = nil
            }
            guard let kind else { i += 1; continue }
            var j = i
            var duration = 0.0
            // Efforts group by rep number; climbs by contiguity.
            while j < segments.count {
                let s = segments[j]
                let same = kind == .climb ? s.kind == .climb : (s.kind == .effort && s.rep == segments[i].rep)
                if !same { break }
                duration += s.estDuration
                j += 1
            }
            let start = starts[i]
            let end = starts[j - 1] + segments[j - 1].length
            let grade = (elev(end) - elev(start)) / max(end - start, 1) * 100
            // A climb is named by the first of its legs that has a name (a map often names the steep part, not the foot).
            let name = kind == .climb ? segments[i..<j].lazy.compactMap(\.label).first : segments[i].label
            out.append(CourseFeature(id: out.count, kind: kind, start: start, end: end, avgGrade: grade,
                                     estDuration: duration, name: name,
                                     rep: segments[i].rep, repCount: segments[i].repCount))
            i = j
        }
        // Tiny rollers aren't worth announcing as climbs.
        return out.filter { $0.kind == .effort || ($0.length >= 250 && $0.avgGrade >= 2.5) }
    }

    // MARK: Forks

    /// The same course with a fork decided. Taking the alternative swaps its segments in and moves
    /// everything after it along by the difference in length.
    public func resolving(_ forkID: Int, alt: Bool) -> Course {
        guard let i = forks.firstIndex(where: { $0.id == forkID }), forks[i].tookAlt == nil else { return self }
        var f = forks
        f[i].tookAlt = alt
        guard alt else { return Course(name: name, subtitle: subtitle, request: request, segments: segments, forks: f, road: road, id: id) }
        let fork = forks[i]
        guard let a = boundary(at: fork.start), let b = boundary(at: fork.start + fork.mainLength), a < b else {
            f[i].tookAlt = false
            return Course(name: name, subtitle: subtitle, request: request, segments: segments, forks: f, road: road, id: id)
        }
        var segs = segments
        segs.replaceSubrange(a..<b, with: fork.altSegments)
        let delta = fork.altLength - fork.mainLength
        for k in f.indices where f[k].start > fork.start { f[k].start += delta }
        return Course(name: name, subtitle: subtitle, request: request, segments: segs, forks: f, road: road, id: id)
    }

    /// Index of the segment starting at `d` (or the end of the list for the course's end).
    private func boundary(at d: Double) -> Int? {
        if abs(d - totalLength) < 0.5 { return segments.count }
        return starts.firstIndex { abs($0 - d) < 0.5 }
    }

    /// The next fork you haven't reached yet.
    public func nextFork(after d: Double) -> CourseFork? {
        forks.filter { $0.tookAlt == nil && $0.start >= d - 1 }.min { $0.start < $1.start }
    }

    // MARK: Lookups

    public func segmentIndex(at d: Double) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= d { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    public func segment(at d: Double) -> Segment { segments[segmentIndex(at: d)] }

    /// Height at a distance along the course (it starts at `startElevation`), from the road's profile.
    public func elevation(at d: Double) -> Double {
        if let road {
            let p = place(d)
            return road.elevation(line: p.line, s: p.s) + Course.startElevation
        }
        return (ownProfile?.elevation(at: d.clamped(0, totalLength)) ?? 0) + Course.startElevation
    }

    /// Gradient (percent) at a distance: the one gradient everything uses. The physics (yours and the riders'), the
    /// trainer's target, the HUD and the climb banners read it here; the 3D road is drawn from the same profile.
    public func grade(at d: Double) -> Double {
        if let road {
            let p = place(d)
            return road.profile(p.line).grade(at: p.s)
        }
        guard let ownProfile else { return 0 }
        return ownProfile.grade(at: d.clamped(0, totalLength))
    }

    /// Which road a distance along the course is on (-1 the main road, otherwise the id of the fork whose other road
    /// it is), and how far along that road: on a lap road, each lap is the road's length plus whatever the forks'
    /// other roads taken in it add. A course that is its own road is all main road.
    public func place(_ d: Double) -> (line: Int, s: Double) {
        guard let road, road.length > 0 else { return (-1, d) }
        return Self.place(d, lapLength: road.length, forks: forks, lapStarts: lapStarts, lapForks: lapForks)
    }

    private static func place(_ d: Double, lapLength: Double, forks: [CourseFork], lapStarts: [Double], lapForks: [[Int]]) -> (line: Int, s: Double) {
        // The lap it's in (before the start, the lap before the line; past the last lap worked out, the last one).
        var lo = 0, hi = lapStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lapStarts[mid] <= d { lo = mid } else { hi = mid - 1 }
        }
        let k = min(lo, max(lapForks.count - 1, 0))
        var x = d - lapStarts[k]
        guard k < lapForks.count else { return (-1, x) }
        let base = Double(k) * lapLength
        var shift = 0.0
        for i in lapForks[k] {
            let f = forks[i]
            let fs = f.baseStart - base
            if x < fs + shift { return (-1, x - shift) }
            if f.tookAlt == true {
                if x < fs + shift + f.altLength { return (f.id, x - fs - shift) }
                shift += f.altLength - f.mainLength
            }
        }
        x -= shift
        return (-1, x)
    }

    /// The effort the road asks for here, as a fraction of FTP. On a solo ride's road it follows the gradient under your
    /// wheels (`grade(at:)`, the same one the physics and the HUD use), so the trainer eases into a climb as the road
    /// does, and over the top as it does, instead of jumping at each change of gradient on the map. A sprint, the
    /// roll-out's cap and the cool-down are what the segment says; a workout's targets come from the workout.
    public func targetPct(at d: Double) -> Double {
        let s = segment(at: d)
        guard let plan = request.solo, plan.mode != .workout, s.kind != .effort else { return s.targetPct }
        return CourseGenerator.roadPct(grade: grade(at: d), kind: s.kind, mode: plan.mode)
    }

    public func feature(containing d: Double) -> CourseFeature? {
        features.first { d >= $0.start && d < $0.end }
    }

    public func nextFeature(after d: Double) -> CourseFeature? {
        features.first { $0.start > d }
    }

    /// Estimated time left at target power.
    public func remainingTime(from d: Double) -> Double {
        guard d < totalLength else { return 0 }
        let i = segmentIndex(at: d)
        let s = segments[i]
        let frac = 1 - ((d - starts[i]) / max(s.length, 1)).clamped(0, 1)
        var t = s.estDuration * frac
        for k in (i + 1)..<segments.count { t += segments[k].estDuration }
        return t
    }

    public var minElevation: Double { elevations.min() ?? 0 }
    public var maxElevation: Double { elevations.max() ?? 0 }

    /// Training stress estimate at target power across the whole ride.
    public var estimatedTSS: Double {
        let total = max(estDuration, 1)
        let p4 = segments.reduce(0) { $0 + $1.estDuration * pow($1.targetPct, 4) } / total
        let intensityFactor = pow(p4, 0.25)
        return total / 3600 * intensityFactor * intensityFactor * 100
    }

    public var effortCount: Int { features.filter { $0.kind == .effort }.count }
    public var climbCount: Int { features.filter { $0.kind == .climb }.count }
}
