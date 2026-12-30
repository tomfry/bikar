import Foundation

/// How a bot rides. Sent in its card (`PeerCard.botStyle`) so other riders can see what they're up against.
public enum BotStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case climber, sprinter, rouleur, puncheur
    case timeTrialist = "time-trialist"
    case allRounder = "all-rounder"
    case pace

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .climber: tr("Climber", comment: "A rider's specialty: best uphill. Short.")
        case .sprinter: tr("Sprinter", comment: "A rider's specialty. Short.")
        case .rouleur: tr("Rouleur", comment: "A rider's specialty: strong on flat and rolling roads. Short.")
        case .puncheur: tr("Puncheur", comment: "A rider's specialty: best on short, steep climbs. Short.")
        case .timeTrialist: tr("Time-trialist", comment: "A rider's specialty: strong against the clock. Short.")
        case .allRounder: tr("All-rounder", comment: "A rider's specialty: good everywhere. Short.")
        case .pace: tr("Pace", comment: "A bot's style: holds a steady pace to follow. Short.")
        }
    }

    public var blurb: String {
        switch self {
        case .climber: tr("Strong uphill, light, slower on the flat")
        case .sprinter: tr("Surges at sprint banners and the finish, fades on long climbs")
        case .rouleur: tr("Steady and strong on the flat")
        case .puncheur: tr("Attacks short rises")
        case .timeTrialist: tr("Holds threshold, no surges")
        case .allRounder: tr("Good everywhere, best nowhere")
        case .pace: tr("Holds a steady W/kg all day, a wheel to follow")
        }
    }

    public var symbol: String {
        switch self {
        case .climber: "mountain.2.fill"
        case .sprinter: "bolt.fill"
        case .rouleur: "wind"
        case .puncheur: "arrow.up.right"
        case .timeTrialist: "stopwatch.fill"
        case .allRounder: "circle.hexagongrid.fill"
        case .pace: "metronome.fill"
        }
    }

    /// The single-player rivals' specialties, mapped onto the styles bots use.
    public init(_ s: Specialty) {
        switch s {
        case .climber: self = .climber
        case .sprinter: self = .sprinter
        case .rouleur, .diesel, .breakaway: self = .rouleur
        case .puncheur: self = .puncheur
        case .timeTrialist: self = .timeTrialist
        case .allRounder: self = .allRounder
        }
    }

    /// Body mass range, kg (the bike's 9 kg comes on top).
    public var bodyMass: ClosedRange<Double> {
        switch self {
        case .climber: 56...64
        case .sprinter: 74...84
        case .rouleur: 72...82
        case .puncheur: 62...70
        case .timeTrialist: 70...78
        case .allRounder: 64...74
        case .pace: 68...76
        }
    }

    /// Anaerobic reserve (W′), joules: sprinters and puncheurs have the deepest, time-triallists the shallowest.
    public var wPrime: Double {
        switch self {
        case .sprinter: 26_000
        case .puncheur: 22_000
        case .allRounder: 20_000
        case .climber: 18_000
        case .rouleur: 18_000
        case .timeTrialist: 14_000
        case .pace: 20_000
        }
    }

    /// The road a bot of this style picks at a fork, when the race doesn't decide it: hills or flats (nil: either).
    public var likesHills: Bool? {
        switch self {
        case .climber, .puncheur: true
        case .rouleur, .timeTrialist, .sprinter: false
        case .allRounder, .pace: nil
        }
    }
}

/// What a bot sees of the road at this moment.
public struct BotSituation: Sendable {
    /// Gradient, percent.
    public var grade = 0.0
    /// Total length of the climb it's on (0 when not climbing), metres.
    public var climbLength = 0.0
    /// How far it has come up that climb, metres.
    public var climbDone = 0.0
    /// Inside a sprint banner's segment.
    public var onSprint = false
    /// Metres to the race's finish (nil when not racing).
    public var toFinish: Double?
    public var racing = false
    /// A group ride or workout: ride at the group's pace.
    public var group = false
    /// The group workout's target as a fraction of FTP, when there is one.
    public var workoutPct: Double?
    /// Seconds since the bot started (for its slow changes of pace).
    public var t = 0.0
}

/// The engine of a bot: what power it puts out on this bit of road, for its style, with a W′ reserve that
/// attacks burn and easy riding refills. A bot that empties it cracks and rides at a little under threshold
/// until it's back to a third.
public struct BotBrain: Sendable {
    public let style: BotStyle
    /// Threshold power (W): W/kg × body mass, as its card says. Pace bots hold exactly this.
    public let ftp: Double
    /// Today's form: a few percent either side of its threshold, from its key and the date (`form(key:day:)`).
    public let form: Double
    public private(set) var wbal: WPrimeBalance
    public private(set) var cracked = false
    /// An attack in progress (free of the race brain: rides that aren't races): until when, and how hard (× FTP).
    public private(set) var attack: (until: Double, factor: Double)?
    /// Reserve spent in this race, joules: every full reserve emptied costs 1.5% of threshold for the rest of it.
    public private(set) var spent = 0.0
    private var nextLook = 0.0
    private var rng: SeededRNG
    private let phase: Double

    public init(style: BotStyle, ftp: Double, seed: UInt64, form: Double = 1) {
        self.style = style
        self.ftp = max(ftp, 60)
        self.form = style == .pace ? 1 : form
        wbal = WPrimeBalance(ftp: max(ftp, 60) * self.form, capacity: style.wPrime)
        rng = SeededRNG(seed: seed)
        phase = Double(seed % 1000) / 1000 * 2 * .pi
    }

    public var matches: Double { wbal.fraction }

    /// What it can hold now: its threshold, today's form, less what this race has taken out of it.
    public var threshold: Double { ftp * form * max(0.85, 1 - 0.015 * spent / wbal.capacity) }

    /// A new race: fresh legs (the reserve refills as it rides to the pen).
    public mutating func newRace() {
        spent = 0
        cracked = false
        attack = nil
    }

    /// Form for a bot on a day: ±3%, from its key and the day number (UTC), the same on every device.
    public static func form(key: String, day: Int) -> Double {
        let h = abs("\(key)|form|\(day)".hashValueStable) % 10_000
        return 0.97 + 0.06 * Double(h) / 10_000
    }

    /// The share of FTP this style wants on this bit of road, before attacks, fatigue and drafting. A pure
    /// function of the style and the road, so it can be tested and documented.
    public static func intent(_ style: BotStyle, _ s: BotSituation) -> Double {
        let g = s.grade
        let up = g > 2, down = g < -2
        if style == .pace {
            // A pace partner's plan: steady, a touch more uphill, easing off downhill.
            return g > 3 ? 1.08 : (g < -3 ? 0.55 : 1.0)
        }
        if s.group, let pct = s.workoutPct { return pct }
        // How each style responds to the road, relative to its threshold.
        var k: Double
        switch style {
        case .climber:
            k = up ? 1.0 + min(g, 9) * 0.035 : (down ? 0.5 : 0.9)
        case .rouleur:
            if up {
                // Suffers on climbs, more the longer they go on.
                k = 0.96 - 0.12 * min(s.climbDone / 1500, 1)
            } else {
                k = down ? 0.7 : 1.08
            }
        case .sprinter:
            if up {
                k = s.climbLength > 600 ? 0.95 - 0.12 * min(s.climbDone / 1000, 1) : 1.02
            } else {
                k = down ? 0.55 : 0.97
            }
            if s.onSprint { k = s.racing ? 1.9 : 1.45 }
        case .puncheur:
            if up {
                k = s.climbLength < 1200 ? 1.15 + min(g, 8) * 0.025 : 1.0
            } else {
                k = down ? 0.55 : 0.95
            }
        case .timeTrialist:
            k = down ? 0.8 : (up ? 1.02 : 1.0)
        case .allRounder:
            k = up ? 1.05 : (down ? 0.6 : 1.0)
        case .pace:
            k = 1
        }
        // Free rides are steady endurance; races ride near threshold; group rides sit in between.
        let level = s.racing ? 0.9 : (s.group ? 0.72 : 0.76)
        var out = k * level
        if s.racing, let left = s.toFinish {
            // The finish: each style's kick, from its own distance out.
            let (from, kick): (Double, Double) = switch style {
            case .sprinter: (350, 1.9)
            case .puncheur: (500, 1.55)
            case .allRounder: (400, 1.45)
            case .climber: (300, 1.3)
            case .rouleur: (800, 1.2)
            case .timeTrialist: (1000, 1.08)
            case .pace: (0, 1)
            }
            if left < from { out = max(out, kick) }
        }
        return out
    }

    public var attacking: Bool { attack != nil }

    /// Power for the next `dt` seconds, burning or refilling W′. `limit` caps it (sitting in on a wheel). In a race,
    /// `plan` is the race brain's: how this moment's effort compares with the road's pace (`RacePlan`).
    public mutating func power(_ s: BotSituation, dt: Double, limit: Double = .infinity, plan: RacePlan? = nil, hold: Double? = nil,
                        followCap: Double = 1.2) -> Double {
        if style == .pace {
            let p = min(ftp * Self.intent(style, s), max(limit, 40))
            wbal.update(power: p, dt: dt)
            return p
        }
        let base = threshold
        wbal.cp = base
        var k: Double
        if s.racing, let plan {
            // The race brain decides the kick: the road's pace without the style's own finish.
            var road = s
            if plan.tactic != .tempo { road.toFinish = nil }
            k = Self.intent(style, road) * plan.scale
            if let f = plan.floor { k = max(k, f) }
            if let c = plan.cap { k = min(k, c) }
            attack = nil
        } else {
            k = Self.intent(style, s)
            if s.racing { k = maybeAttack(k, s) } else { attack = nil }
        }
        // Slow changes of pace, so a bunch doesn't ride like a train (time-triallists hardly vary).
        let swing = (style == .timeTrialist ? 0.015 : 0.05) * (plan == nil ? 1 : 0.5)
        k *= 1 + swing * sin(s.t / 37 + phase) + swing * 0.4 * sin(s.t / 7.3 + phase * 3)
        var p = base * k
        if let hold {
            // Following a wheel: whatever holds it, from easy to as hard as it will dig (less once the reserve is low).
            let cap = wbal.fraction > 0.2 ? followCap : 1.02
            p = min(max(hold, base * 0.45), base * cap)
            if let c = plan?.cap { p = min(p, base * c) }
        }
        if cracked {
            p = min(p, base * 0.88)
            if wbal.fraction > 0.35 { cracked = false }
        } else if wbal.fraction < 0.05 && p > base {
            cracked = true
            attack = nil
            p = base * 0.88
        }
        p = max(min(p, limit), 40)
        let before = wbal.balance
        wbal.update(power: p, dt: dt)
        if s.racing && wbal.balance < before { spent += before - wbal.balance }
        return p
    }

    /// Racing: now and then a style goes on the attack where it's strongest, if it has the matches for it.
    private mutating func maybeAttack(_ k: Double, _ s: BotSituation) -> Double {
        if let a = attack {
            if s.t < a.until { return max(k, a.factor) }
            attack = nil
        }
        guard s.t >= nextLook, wbal.fraction > 0.5, !cracked else { return k }
        nextLook = s.t + 20
        let roll = Double.random(in: 0...1, using: &rng)
        let up = s.grade > 2
        switch style {
        case .climber where up && roll < 0.35:
            attack = (s.t + Double.random(in: 20...40, using: &rng), 1.35)
        case .puncheur where up && s.climbLength < 1200 && roll < 0.5:
            attack = (s.t + Double.random(in: 12...25, using: &rng), 1.55)
        case .rouleur where !up && roll < 0.08:
            attack = (s.t + Double.random(in: 40...80, using: &rng), 1.18)
        case .allRounder where roll < 0.06:
            attack = (s.t + Double.random(in: 20...40, using: &rng), 1.25)
        default:
            break
        }
        return attack.map { max(k, $0.factor) } ?? k
    }
}

/// A map's climbs, for the bots: where each starts and ends on the main road.
public struct BotTerrain: Sendable {
    public let climbs: [ClosedRange<Double>]
    public let sprints: [ClosedRange<Double>]

    private static let cache = LockedBox<[String: BotTerrain]>([:])

    public static func of(_ lap: MapLap) -> BotTerrain {
        if let hit = cache.withLock({ $0[lap.design.id] }) { return hit }
        var climbs: [ClosedRange<Double>] = []
        var start: Double?
        var at = 0.0
        for seg in lap.course.segments {
            if seg.grade > 1.5 {
                if start == nil { start = at }
            } else if let s = start {
                if at - s >= 150 { climbs.append(s...at) }
                start = nil
            }
            at += seg.length
        }
        if let s = start, at - s >= 150 { climbs.append(s...at) }
        let t = BotTerrain(climbs: climbs, sprints: lap.segments.filter { $0.kind == .sprint }.map { $0.start...$0.end })
        cache.withLock { $0[lap.design.id] = t }
        return t
    }

    /// The climb at a main-road position: its length and how far up it you are.
    public func climb(at s: Double) -> (length: Double, done: Double)? {
        guard let c = climbs.first(where: { $0.contains(s) }) else { return nil }
        return (c.upperBound - c.lowerBound, s - c.lowerBound)
    }

    public func onSprint(_ s: Double) -> Bool { sprints.contains { $0.contains(s) } }
}
