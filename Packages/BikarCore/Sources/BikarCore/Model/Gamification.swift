import Foundation

// MARK: - Kit

/// What your rider wears and rides, everywhere: solo, and on other riders' screens when you ride together.
public struct Kit: Codable, Hashable, Sendable {
    /// The jersey's design (`JerseyCatalogue`), by id.
    public var pattern: JerseyPattern = .solid
    public var colorHex: UInt32 = 0x22E4FF
    public var accentHex: UInt32 = 0xFFFFFF
    public var helmetHex: UInt32 = 0xF4F6FA
    public var shortsHex: UInt32 = 0x16161C
    public var socksHex: UInt32 = 0xF4F4F6
    public var shoesHex: UInt32 = 0xF2F2F2
    public var bikeHex: UInt32 = 0x2A2D38
    public var skinHex: UInt32 = 0xE8B996

    public static let colors: [UInt32] = [0x22E4FF, 0xFF2E88, 0xFFE45E, 0x3DFF9A, 0xFF8A3D, 0x8B5CFF, 0xFFFFFF, 0x2B59FF,
                                   0xE0203A, 0x1A1A22, 0xC6FF3D, 0xFF4FD8, 0x00B3A4, 0xF2A0C0, 0x7A4A32, 0xA8B8D0]
    /// Shorts, shoes and bikes come in the kit colours plus the classic neutrals.
    public static let neutrals: [UInt32] = [0x16161C, 0x2A2D38, 0x5A5E6A, 0xA8ACB6, 0xF2F2F2, 0x0B1F4A]
    public static let skins: [UInt32] = [0xF6D5BC, 0xF1C9A5, 0xE8B996, 0xE0AC80, 0xC98E68, 0xA8704C, 0x7A4A32, 0x5A3624]

    public init() {}

    /// What a new rider starts in: hot pink with a yellow sash. (Not `init()`: that fills in what a kit saved by an
    /// older version lacks, so the kit stays as it was.)
    public static let starter: Kit = {
        var k = Kit()
        k.pattern = JerseyPattern(rawValue: "sash") ?? .solid
        k.colorHex = colors[1]
        k.accentHex = colors[2]
        k.socksHex = colors[2]
        k.bikeHex = neutrals[0]
        return k
    }()

    /// Field by field with defaults, so a kit saved before a new field existed still loads.
    ///
    /// The jersey keeps its id, whether or not this version has the design (a newer version's, saved on another device,
    /// is drawn plain here and kept for that device). The jerseys that are won rather than chosen go back to the plain
    /// one: the world champion's (`neon`, or `rainbow` in a kit from 0.9.0) and the leaders' jerseys.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Kit()
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
        pattern = Self.migrated(get(.pattern, d.pattern))
        colorHex = get(.colorHex, d.colorHex)
        accentHex = get(.accentHex, d.accentHex)
        helmetHex = get(.helmetHex, d.helmetHex)
        shortsHex = get(.shortsHex, d.shortsHex)
        socksHex = get(.socksHex, d.socksHex)
        shoesHex = get(.shoesHex, d.shoesHex)
        bikeHex = get(.bikeHex, d.bikeHex)
        skinHex = get(.skinHex, d.skinHex)
    }

    /// A saved kit's jersey as it's worn now: a jersey that's won (the world champion's, the KOM's and sprint leader's) is never
    /// your own, so it's the plain jersey.
    public static func migrated(_ p: JerseyPattern) -> JerseyPattern {
        [JerseyPattern.neon, .rainbow, .polka, .green].contains(p) ? .solid : p
    }
}

// MARK: - Levels and XP

public enum Levels {
    /// Total XP needed to reach a level.
    public static func xpNeeded(_ level: Int) -> Int {
        guard level > 1 else { return 0 }
        return Int(250 * pow(Double(level - 1), 1.5))
    }

    public static func level(for xp: Int) -> Int {
        var l = 1
        while xpNeeded(l + 1) <= xp && l < 99 { l += 1 }
        return l
    }

    /// Progress through the current level, 0…1.
    public static func fraction(for xp: Int) -> Double {
        let l = level(for: xp)
        let a = xpNeeded(l), b = xpNeeded(l + 1)
        return b > a ? Double(xp - a) / Double(b - a) : 1
    }

    public static func title(_ level: Int) -> String {
        switch level {
        case ..<2: tr("Rookie", comment: "A rider's rank at level 1. Short.")
        case 2: tr("Pedaller", comment: "A rider's rank at level 2. Short.")
        case 3: tr("Domestique", comment: "A rider's rank at level 3: a racing team's helper rider. Short.")
        case 4: tr("Rouleur", comment: "A rider's rank at level 4: a strong rider on flat and rolling roads. Short.")
        case 5...6: tr("Puncheur", comment: "A rider's rank at levels 5–6: a rider good on short, steep climbs. Short.")
        case 7...8: tr("Baroudeur", comment: "A rider's rank at levels 7–8: an attacking rider who goes in breakaways. Short.")
        case 9...10: tr("Climber", comment: "A rider's rank at levels 9–10. Short.")
        case 11...13: tr("Captain", comment: "A rider's rank at levels 11–13: a team's leader on the road. Short.")
        case 14...17: tr("Champion", comment: "A rider's rank at levels 14–17. Short.")
        case 18...24: tr("Legend", comment: "A rider's rank at levels 18–24. Short.")
        default: tr("Immortal", comment: "A rider's rank at level 25 and up. Short.")
        }
    }
}

public struct RewardLine: Codable, Hashable, Sendable, Identifiable {
    public var title: String
    public var xp: Int
    public var id: String { title }

    public init(title: String, xp: Int) {
        self.title = title
        self.xp = xp
    }
}

/// What a ride earned you.
public struct RideRewards: Codable, Hashable, Sendable {
    public var lines: [RewardLine] = []
    public var levelBefore = 1
    public var levelAfter = 1
    public var badges: [String] = []
    public var unlocked: [String] = []
    public var challengeDone = false
    public var courseRecord = false
    public var xp: Int { lines.reduce(0) { $0 + $1.xp } }

    public init(
        lines: [RewardLine] = [], levelBefore: Int = 1, levelAfter: Int = 1, badges: [String] = [],
        unlocked: [String] = [], challengeDone: Bool = false, courseRecord: Bool = false) {
        self.lines = lines
        self.levelBefore = levelBefore
        self.levelAfter = levelAfter
        self.badges = badges
        self.unlocked = unlocked
        self.challengeDone = challengeDone
        self.courseRecord = courseRecord
    }
}

// MARK: - Badges

public struct Badge: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let blurb: String
    public let symbol: String

    /// Every badge, its words in the rider's language (made each time, so a change of language shows).
    public static var all: [Badge] { [
        Badge(id: "first_ride", title: tr("First Pedal", comment: "A badge's name. Short."), blurb: tr("Finish your first ride"), symbol: "bicycle"),
        Badge(id: "first_win", title: tr("Winner", comment: "A badge's name. Short."), blurb: tr("Win a race"), symbol: "trophy.fill"),
        Badge(id: "podium", title: tr("On the Box", comment: "A badge's name: 'the box' is the podium. Short."), blurb: tr("Finish on the podium"), symbol: "medal.fill"),
        Badge(id: "kom", title: tr("King of the Mountain", comment: "A badge's name: the best climber's title. Short."),
              blurb: tr("Set the fastest time on a climb"), symbol: "mountain.2.fill"),
        Badge(id: "sprint_king", title: tr("Sprint King", comment: "A badge's name. Short."), blurb: tr("Win a sprint segment"), symbol: "bolt.fill"),
        Badge(id: "road_less_travelled", title: tr("Road Less Travelled", comment: "A badge's name. Short."),
              blurb: tr("Take the other road at a fork"), symbol: "arrow.triangle.branch"),
        Badge(id: "night_owl", title: tr("Night Owl", comment: "A badge's name. Short."), blurb: tr("Ride at night"), symbol: "moon.stars.fill"),
        Badge(id: "early_bird", title: tr("Early Bird", comment: "A badge's name. Short."), blurb: tr("Ride at sunrise"), symbol: "sunrise.fill"),
        Badge(id: "rain_rider", title: tr("Rain Rider", comment: "A badge's name. Short."), blurb: tr("Finish a ride in the rain"), symbol: "cloud.rain.fill"),
        Badge(id: "martian", title: tr("Martian", comment: "A badge's name. Short."), blurb: tr("Ride on Mars"), symbol: "circle.hexagonpath.fill"),
        Badge(id: "dust_devil", title: tr("Dust Devil", comment: "A badge's name. Short."), blurb: tr("Ride through a Martian dust storm"), symbol: "wind"),
        Badge(id: "grand_tourist", title: tr("Grand Tourist", comment: "A badge's name. Short."), blurb: tr("Finish a Grand Tour"), symbol: "map.fill"),
        Badge(id: "globetrotter", title: tr("Globetrotter", comment: "A badge's name. Short."), blurb: tr("Ride in every kind of country"),
              symbol: "globe.europe.africa.fill"),
        Badge(id: "century", title: tr("Century", comment: "A badge's name: 100 km. Short."), blurb: tr("100 km in total"), symbol: "c.circle.fill"),
        Badge(id: "everester", title: tr("Everester", comment: "A badge's name: climbing the height of Everest. Short."),
              blurb: tr("8,848 m of climbing in total"), symbol: "arrow.up.to.line"),
        Badge(id: "big_day", title: tr("Big Day Out", comment: "A badge's name. Short."), blurb: tr("1,000 m of climbing in one ride"), symbol: "figure.climbing"),
        Badge(id: "iron_legs", title: tr("Iron Legs", comment: "A badge's name. Short."),
              blurb: tr("A ride with 150+ TSS", comment: "A badge: TSS is Training Stress Score; keep TSS as it is."), symbol: "dumbbell.fill"),
        Badge(id: "perfect_intervals", title: tr("Metronome", comment: "A badge's name. Short."),
              blurb: tr("Three stars on every rep of an interval session"), symbol: "star.fill"),
        Badge(id: "streak_7", title: tr("Week of Wheels", comment: "A badge's name. Short."), blurb: tr("Ride seven days in a row"), symbol: "flame.fill"),
        Badge(id: "first_workout", title: tr("By the Book", comment: "A badge's name. Short."), blurb: tr("Finish a workout"), symbol: "waveform.path.ecg"),
        Badge(id: "ramp_tester", title: tr("Know Your Number", comment: "A badge's name: your number is your FTP. Short."),
              blurb: tr("Finish a ramp test"), symbol: "chart.line.uptrend.xyaxis"),
        Badge(id: "sprint_star", title: tr("Full Gas", comment: "A badge's name: riding flat out. Short."), blurb: tr("Three stars on a free sprint"), symbol: "bolt.circle.fill"),
        Badge(id: "boost_junkie", title: tr("Boost Junkie", comment: "A badge's name. Short."), blurb: tr("Use ten power-ups"), symbol: "sparkles"),
        Badge(id: "level_10", title: tr("Double Digits", comment: "A badge's name: reaching level 10. Short."), blurb: tr("Reach level 10"), symbol: "10.circle.fill"),
    ] + BotProfile.roster.map {
        Badge(id: "beat_\($0.id)", title: tr("Beat \($0.short)", comment: "A badge's name: %@ is a rival rider's name."),
              blurb: tr("Finish ahead of \($0.short)", comment: "A badge: %@ is a rival rider's name."), symbol: "flag.checkered")
    } }

    public static func find(_ id: String) -> Badge? { all.first { $0.id == id } }
}

// MARK: - Segments

public struct RaceSegment: Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case kom, sprint }
    public var id: Int
    public var kind: Kind
    public var name: String
    public var start: Double
    public var end: Double
    public var length: Double { end - start }
}

public struct SegmentResult: Codable, Hashable, Sendable, Identifiable {
    public var id: Int
    public var kind: RaceSegment.Kind
    public var name: String
    public var time: Double
    public var previousBest: Double?
    public var leaderName: String?
    public var leaderTime: Double?
    public var wonOverall: Bool
    public var isPB: Bool { previousBest.map { time < $0 } ?? true }

    public init(
        id: Int, kind: RaceSegment.Kind, name: String, time: Double, previousBest: Double? = nil,
        leaderName: String? = nil, leaderTime: Double? = nil, wonOverall: Bool) {
        self.id = id
        self.kind = kind
        self.name = name
        self.time = time
        self.previousBest = previousBest
        self.leaderName = leaderName
        self.leaderTime = leaderTime
        self.wonOverall = wonOverall
    }
}

extension Course {
    /// Timed segments: every real climb is a KOM, every short hard effort a sprint.
    public var raceSegments: [RaceSegment] {
        features.compactMap { f in
            if f.kind == .climb && f.length >= 500 {
                return RaceSegment(id: f.id, kind: .kom, name: f.name ?? tr("Climb", comment: "A timed climb (a KOM) with no name of its own. Short."), start: f.start, end: f.end)
            }
            if f.kind == .effort && f.rep == nil && f.length <= 1500 && f.start >= raceStart {
                let pct = segment(at: f.start + 1).targetPct
                if pct >= 1.0 { return RaceSegment(id: f.id, kind: .sprint, name: f.name ?? tr("Sprint", comment: "A timed sprint with no name of its own. Short."), start: f.start, end: f.end) }
            }
            return nil
        }
    }

    /// A timed segment's personal-best key: this course's `recordKey` and the segment's place (`segmentPlace`). Not its
    /// id: ids count features from the start, and taking a fork's other road rebuilds them, so every climb after it
    /// gets another's id and its best would be compared with the wrong climb. (Bests that older versions saved under
    /// `|seg<id>` keys go unused.)
    public func segmentRecordKey(_ seg: RaceSegment) -> String {
        let p = segmentPlace(seg.start)
        // To the centimetre first: a climb that starts on a half metre lands a hair either side of it with a fork's
        // other road taken (its lengths summed another way), and would round to the next metre.
        var metre = Int(((p.s * 100).rounded() / 100).rounded())
        // On a lap road the lap line is 0 and the lap's length both: a climb starting on it is the same climb, however
        // the sums of lengths before it round (with a fork's other road taken, it can land a hair either side).
        if p.line < 0, let road, road.length > 0 {
            let lap = max(Int(road.length.rounded()), 1)
            metre = ((metre % lap) + lap) % lap
        }
        return "\(recordKey)|seg@\(p.line)|\(metre)"
    }

    /// Where a distance along the course is, whatever was taken at the forks before it: which road (-1 the main road,
    /// otherwise the id of the fork whose other road it is) and how far along it. On a lap road that's the place on the
    /// lap (`place`), so a climb is the same climb on every lap; on a course that's its own road, the distance the
    /// course as generated (every fork on its main road) would put it at.
    public func segmentPlace(_ d: Double) -> (line: Int, s: Double) {
        if road != nil { return place(d) }
        var shift = 0.0
        for f in forks.sorted(by: { $0.start < $1.start }) where f.tookAlt == true {
            if d < f.start { break }
            if d < f.start + f.altLength { return (f.id, d - f.start) }
            shift += f.altLength - f.mainLength
        }
        return (-1, d - shift)
    }

    /// Identifies this course (and its FTP-dependent lengths) for personal bests.
    public var recordKey: String {
        if let plan = request.solo {
            // Solo modes ride the map's own road: personal bests belong to the map and how it's ridden.
            switch plan.mode {
            case .race: return "solo|race|\(request.mapID)|\(plan.raceLaps)"
            case .justRide: return "solo|ride|\(request.mapID)"
            case .workout: return "solo|workout|\(plan.workoutID)"
            }
        }
        return "\(request.type.rawValue)|\(request.intervalStyle.rawValue)|\(request.durationMin)|\(request.intensity.rawValue)|\(request.seed)"
    }
}

// MARK: - Intervals

public struct IntervalScore: Codable, Hashable, Sendable, Identifiable {
    public var rep: Int
    /// The fraction of the rep within ±5% of target. A free sprint has no target to sit on, so it scores its
    /// average power against the power to aim for (capped at 1).
    public var onTarget: Double
    // A workout's efforts also keep what was asked and what was ridden (nil on older rides and road intervals).
    public var label: String? = nil
    public var seconds: Double? = nil
    public var target: Double? = nil
    public var avgPower: Double? = nil
    public var peakPower: Double? = nil
    public var avgCadence: Double? = nil
    public var avgHR: Double? = nil
    /// The cadence asked for, and the fraction of the rep within 8 rpm of it.
    public var cadenceTarget: Int? = nil
    public var cadenceOn: Double? = nil
    /// Ridden free, out of ERG.
    public var free: Bool? = nil
    /// When the effort ended, in seconds into the ride (for how fast your heart rate came down after it).
    public var endedAt: Double? = nil
    public var id: Int { rep }
    public var stars: Int { onTarget >= 0.9 ? 3 : (onTarget >= 0.72 ? 2 : (onTarget >= 0.45 ? 1 : 0)) }

    public init(
        rep: Int, onTarget: Double, label: String? = nil, seconds: Double? = nil, target: Double? = nil,
        avgPower: Double? = nil, peakPower: Double? = nil, avgCadence: Double? = nil, avgHR: Double? = nil,
        cadenceTarget: Int? = nil, cadenceOn: Double? = nil, free: Bool? = nil, endedAt: Double? = nil) {
        self.rep = rep
        self.onTarget = onTarget
        self.label = label
        self.seconds = seconds
        self.target = target
        self.avgPower = avgPower
        self.peakPower = peakPower
        self.avgCadence = avgCadence
        self.avgHR = avgHR
        self.cadenceTarget = cadenceTarget
        self.cadenceOn = cadenceOn
        self.free = free
        self.endedAt = endedAt
    }
}

// MARK: - Power-ups

public enum PowerUp: String, Codable, CaseIterable, Sendable {
    case feather, aero, slipstream, nitro

    public var title: String {
        switch self {
        case .feather: tr("Featherweight", comment: "A power-up: lighter for 30 s. Short.")
        case .aero: tr("Aero Tuck", comment: "A power-up: less drag for 30 s. Short.")
        case .slipstream: tr("Slipstream", comment: "A power-up: double draft for 30 s. Short.")
        case .nitro: tr("Nitro", comment: "A power-up: more power for 15 s. Short.")
        }
    }

    public var blurb: String {
        switch self {
        case .feather: tr("15 kg lighter for 30 s: fly up the climb", comment: "A power-up's effect. Short.")
        case .aero: tr("25% less drag for 30 s", comment: "A power-up's effect. Short.")
        case .slipstream: tr("Double draft for 30 s", comment: "A power-up's effect: twice the shelter behind other riders. Short.")
        case .nitro: tr("12% more virtual power for 15 s", comment: "A power-up's effect. Short.")
        }
    }

    public var symbol: String {
        switch self {
        case .feather: "leaf.fill"
        case .aero: "wind"
        case .slipstream: "arrow.right.to.line"
        case .nitro: "flame.fill"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .feather: 0x3DFF9A
        case .aero: 0x22E4FF
        case .slipstream: 0x8B5CFF
        case .nitro: 0xFF8A3D
        }
    }

    public var duration: Double { self == .nitro ? 15 : 30 }
}

// MARK: - Daily challenge

public struct DailyChallenge: Hashable, Sendable {
    public enum Goal: Hashable, Sendable {
        case win, podium, beat(String), distance(Double), ascent(Double), takeFork, segmentWin, night, rain, perfectIntervals, mars
    }
    public let goal: Goal
    public let title: String
    public let symbol: String
    public static let xp = 250

    public static func dayKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    public static func today(_ date: Date = Date()) -> DailyChallenge {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        var rng = SeededRNG(seed: UInt64((c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)) &* 7919)
        let bot = BotProfile.roster[Int.random(in: 0..<BotProfile.roster.count, using: &rng)]
        let options: [DailyChallenge] = [
            DailyChallenge(goal: .win, title: tr("Win a race"), symbol: "trophy.fill"),
            DailyChallenge(goal: .podium, title: tr("Finish on the podium"), symbol: "medal.fill"),
            DailyChallenge(goal: .beat(bot.id), title: tr("Beat \(bot.short)", comment: "Today's challenge or a badge: %@ is a rival rider's name."), symbol: "flag.checkered"),
            DailyChallenge(goal: .distance(20_000), title: tr("Ride 20 km", comment: "Today's challenge."), symbol: "road.lanes"),
            DailyChallenge(goal: .ascent(400), title: tr("Climb 400 m", comment: "Today's challenge."), symbol: "mountain.2.fill"),
            DailyChallenge(goal: .takeFork, title: tr("Take the other road at a fork"), symbol: "arrow.triangle.branch"),
            DailyChallenge(goal: .segmentWin, title: tr("Win a KOM or sprint", comment: "Today's challenge: KOM is a timed climb; keep KOM as it is."), symbol: "bolt.fill"),
            DailyChallenge(goal: .night, title: tr("Ride at night"), symbol: "moon.stars.fill"),
            DailyChallenge(goal: .perfectIntervals, title: tr("Three stars on an interval session"), symbol: "star.fill"),
            DailyChallenge(goal: .mars, title: tr("Ride on Mars"), symbol: "circle.hexagonpath.fill"),
        ]
        return options[Int.random(in: 0..<options.count, using: &rng)]
    }
}
