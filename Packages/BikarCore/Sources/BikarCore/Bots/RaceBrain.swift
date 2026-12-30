import Foundation

// MARK: - Reading the race

/// What a bot can see of a race: where everyone is and how fast they're going. Only what a person watching the
/// screen could see; never another rider's reserve or power target.
public enum RaceRead {
    public struct Rider: Sendable, Hashable {
        public var key: Data
        /// Race distance, main-road metres since the start.
        public var progress: Double
        /// m/s.
        public var speed: Double
        public var isPerson = false
        public var sprinting = false

        public init(key: Data, progress: Double, speed: Double, isPerson: Bool = false, sprinting: Bool = false) {
            self.key = key
            self.progress = progress
            self.speed = speed
            self.isPerson = isPerson
            self.sprinting = sprinting
        }
    }

    public struct Group: Sendable {
        /// Front first.
        public var riders: [Rider]
        public var front: Double { riders.first?.progress ?? 0 }
        public var back: Double { riders.last?.progress ?? 0 }
        public var count: Int { riders.count }
        /// The group's pace: its middle rider's speed.
        public var speed: Double {
            let s = riders.map(\.speed).sorted()
            return s.isEmpty ? 0 : s[s.count / 2]
        }

        public func contains(_ key: Data) -> Bool { riders.contains { $0.key == key } }
    }

    /// Riders split into groups, front group first: a new group starts wherever the gap to the rider ahead is more
    /// than `gap` seconds at the speed the riders are going (and at least 12 m).
    public static func groups(_ riders: [Rider], gap: Double = 1.5) -> [Group] {
        let sorted = riders.sorted { $0.progress > $1.progress }
        var out: [Group] = []
        var current: [Rider] = []
        for r in sorted {
            if let last = current.last {
                let metres = last.progress - r.progress
                if metres > max(12, gap * max(r.speed, 5)) {
                    out.append(Group(riders: current))
                    current = []
                }
            }
            current.append(r)
        }
        if !current.isEmpty { out.append(Group(riders: current)) }
        return out
    }

    /// Seconds between two positions at a pace (never less than 5 m/s, so a crawl doesn't make gaps look huge).
    public static func seconds(_ metres: Double, at speed: Double) -> Double { metres / max(speed, 5) }
}

// MARK: - Tactics

/// What a racing bot is doing. Riders' phones read the same from what's on the wire (`BotLook`).
public enum RaceTactic: String, Sendable, Codable {
    case sitIn, pull, swingOff, attack, breakaway, cover, chase, bridge, sitUp, cracked, sprint, defend, tempo

    public var title: String {
        switch self {
        case .sitIn: "Sitting in"
        case .pull: "On the front"
        case .swingOff: "Swinging off"
        case .attack: "Attacking"
        case .breakaway: "In the break"
        case .cover: "Covering"
        case .chase: "Chasing"
        case .bridge: "Bridging"
        case .sitUp: "Sitting up"
        case .cracked: "Cracked"
        case .sprint: "Sprinting"
        case .defend: "Fighting to stay in"
        case .tempo: "Riding tempo"
        }
    }
}

/// How hard a plan rides, against the road's own pace for the bot's style (`BotBrain.intent`).
public struct RacePlan: Sendable, Equatable {
    public var tactic: RaceTactic
    /// Multiplies the road's pace.
    public var scale = 1.0
    /// At least this × FTP (an attack, a sprint).
    public var floor: Double? = nil
    /// At most this × FTP (sitting up, cracked).
    public var cap: Double? = nil
    /// May ease to hold the wheel ahead.
    public var sitIn = true
    /// Out of the wheel and up the side.
    public var outOfWheel = false
}

/// The race brain: what a bot is trying to do, re-thought about once a second from what it can see. `BotBrain`
/// is its engine (threshold, reserve, cracking); this decides where the effort goes, by the bot's style (where it's
/// strong) and traits (how it races). Bots honest by construction: nothing here adds power, it only spends it.
public struct RaceBrain: Sendable {
    public let style: BotStyle
    public let traits: BotTraits
    public private(set) var tactic: RaceTactic = .sitIn
    /// Riders this bot has a score to settle with (they beat it last time): it watches their moves.
    public var marked: Set<Data> = []

    private var until = 0.0
    private var nextThink = 0.0
    private var nextAttackLook = 0.0
    private var nextChaseLook = 0.0
    /// Driving the chase of a group up the road until then.
    private var chasingUntil = 0.0
    private var lastAttack = -1e9
    private var target: Data?
    private var seenMoves: [Data: Double] = [:]
    private var rng: SeededRNG
    /// Where it launches the final sprint, metres out (a craftless bot sometimes goes far too early).
    public let launch: Double
    /// Seconds it takes to see a move (or a split) and react.
    public let reaction: Double
    private var paceMemory: [Double] = []
    /// A move it has decided to follow, once it has seen it (`reaction`).
    private var pending: (key: Data, at: Double)?
    private var last = RacePlan(tactic: .sitIn)

    public init(style: BotStyle, traits: BotTraits, seed: UInt64) {
        self.style = style
        self.traits = traits
        rng = SeededRNG(seed: seed ^ 0xB0B5_EED5)
        let base: Double = switch style {
        case .sprinter: 230
        case .puncheur: 330
        case .allRounder: 300
        case .climber: 220
        case .rouleur: 520
        case .timeTrialist: 800
        case .pace: 0
        }
        var r = rng
        let roll = Double(r.next() % 1000) / 1000
        let slack = (1 - traits.craft) * (1 - traits.craft)
        let mistake: Double = roll * 180 * slack
        let nerveScale: Double = 0.8 + 0.45 * traits.nerve
        launch = base * nerveScale + mistake
        reaction = 0.6 + 3.5 * (1 - traits.craft)
        rng = r
    }

    private mutating func unit() -> Double { Double(rng.next() >> 11) / Double(UInt64(1) << 53) }

    /// What the bot sees at this moment.
    public struct Situation: Sendable {
        public var t: Double
        public var mode: RideMode
        public var grade = 0.0
        public var climbLength = 0.0
        public var climbDone = 0.0
        public var onSprint = false
        /// Metres to the finish, and the whole race distance.
        public var toFinish: Double
        public var total: Double
        /// Metres to the next lap line, and laps after it (elimination).
        public var toLapLine: Double? = nil
        public var lapsLeft = 0
        /// W′ balance, 0…1.
        public var reserve: Double
        public var cracked: Bool
        public var me: RaceRead.Rider
        /// Everyone else racing and still riding.
        public var field: [RaceRead.Rider]
        /// Metres to the wheel ahead in its lane, if it's on one.
        public var wheelGap: Double? = nil
    }

    /// The plan for this moment.
    public mutating func plan(_ s: Situation) -> RacePlan {
        // No tactics against the clock: the style's own pacing.
        // Against the clock: no tactics, an even all-out effort for the distance (a hill climb's is shorter and
        // harder), and the style's own kick at the end.
        if s.mode == .timeTrial || s.mode == .hillClimb {
            let minutes = s.total / max(s.me.speed, 5) / 60
            let pace = (minutes < 15 ? 1.08 : (minutes < 30 ? 1.04 : 1.0)) + 0.03 * traits.nerve - 0.02 * (1 - traits.craft)
            return set(.tempo, RacePlan(tactic: .tempo, scale: 1, floor: pace, sitIn: false))
        }
        if s.cracked { return set(.cracked, RacePlan(tactic: .cracked, cap: 0.86)) }

        // The finish.
        if s.toFinish < launch, s.reserve > 0.04 {
            return set(.sprint, RacePlan(tactic: .sprint, floor: kick * (0.92 + 0.12 * traits.nerve), sitIn: false, outOfWheel: true))
        }
        // A banner in a points race or crit: the fast ones contest it.
        if s.onSprint && s.mode.scoresPoints && s.reserve > 0.45 && (style == .sprinter || style == .puncheur || traits.aggression > 0.6) {
            return set(.sprint, RacePlan(tactic: .sprint, floor: kick * 0.85, sitIn: false, outOfWheel: true))
        }

        let groups = RaceRead.groups(s.field + [s.me])
        guard let gi = groups.firstIndex(where: { $0.contains(s.me.key) }) else { return set(.sitIn, RacePlan(tactic: .sitIn)) }
        let group = groups[gi]
        let ahead = gi > 0 ? groups[gi - 1] : nil
        let behind = gi + 1 < groups.count ? groups[gi + 1] : nil
        let pace = max(s.me.speed, group.speed, 5)
        let gapAhead = ahead.map { RaceRead.seconds($0.back - s.me.progress, at: pace) }
        let gapBehind = behind.map { RaceRead.seconds(s.me.progress - $0.front, at: pace) }
        let done = ((s.total - s.toFinish) / max(s.total, 1)).clamped(0, 1)
        paceMemory.append(group.speed)
        if paceMemory.count > 30 { paceMemory.removeFirst() }

        // Elimination: near the line, a bot at the back of the race fights to stay in.
        if s.mode == .elimination, let line = s.toLapLine, line < 450, s.lapsLeft > 0 {
            let order = (s.field + [s.me]).sorted { $0.progress > $1.progress }
            if let i = order.firstIndex(where: { $0.key == s.me.key }), i >= order.count - 3, s.reserve > 0.08 {
                return set(.defend, RacePlan(tactic: .defend, floor: 1.2 + 0.15 * traits.nerve, sitIn: false, outOfWheel: true))
            }
        }

        // A turn on the front ends: swing off and let the group come past.
        if (tactic == .pull || tactic == .chase) && until > 0 && s.t >= until {
            return commit(.swingOff, s.t, 6, RacePlan(tactic: .swingOff, scale: 0.82, cap: 0.9, sitIn: false, outOfWheel: true))
        }
        // The start: everyone goes hard off the line, on the wheels.
        if s.t < 20 { return set(.sitIn, RacePlan(tactic: .sitIn, floor: 1.1)) }
        // Carry on with what it's committed to, while it still makes sense.
        if s.t < until, let p = carryOn(s, group: group, ahead: ahead, gapAhead: gapAhead, gapBehind: gapBehind) { return p }

        // A move it saw a moment ago: now it goes after it.
        if let p = pending, s.t >= p.at {
            pending = nil
            if s.reserve > 0.25, s.field.contains(where: { $0.key == p.key && $0.progress > s.me.progress + 4 }) {
                target = p.key
                return commit(.cover, s.t, 25, RacePlan(tactic: .cover, floor: 1.15 + 0.2 * traits.nerve, sitIn: false, outOfWheel: true))
            }
        }

        guard s.t >= nextThink else { return last }
        nextThink = s.t + 1

        // On its own.
        if group.count == 1 {
            if let g = gapAhead, g < 9, s.reserve > 0.35 {
                return commit(.bridge, s.t, 35, RacePlan(tactic: .bridge, scale: 1.0, floor: 1.12 + 0.12 * traits.nerve, sitIn: false, outOfWheel: true))
            }
            let leading = ahead == nil
            if leading, let b = gapBehind, b > 4 || s.reserve > 0.3 {
                // The break: ride it out at what it can hold.
                return commit(.breakaway, s.t, 20, RacePlan(tactic: .breakaway, scale: 1.0, floor: breakFloor(s), sitIn: false))
            }
            if let b = gapBehind, b < 25, gapAhead.map({ $0 > 15 }) ?? true {
                return commit(.sitUp, s.t, 30, RacePlan(tactic: .sitUp, scale: 0.8, cap: 0.82))
            }
            return set(.tempo, RacePlan(tactic: .tempo, scale: 0.98, sitIn: false))
        }

        // A move: someone in its group (or just ahead of it) riding away from it.
        if let move = spotMove(s, group: group, ahead: ahead), s.reserve > 0.3 {
            let fresh = seenMoves[move.key] == nil || s.t - seenMoves[move.key]! > 25
            if fresh {
                seenMoves[move.key] = s.t
                var p = 0.1 + 0.3 * traits.aggression + 0.25 * traits.craft
                if marked.contains(move.key) { p += 0.5 * traits.grudge }
                if done > 0.7 { p += 0.15 }
                let responders = group.riders.filter { $0.key != move.key && $0.key != s.me.key && $0.speed > group.speed + 0.8 }.count
                if responders > 0 { p *= 0.35 }
                if s.reserve < 0.45 { p *= traits.craft < 0.4 ? 0.8 : 0.3 }
                if unit() < p { pending = (move.key, s.t + reaction) }
            }
        }

        // Riders up the road: the hard workers organise the chase. A chaser drives its group: harder turns on the
        // front, and on the wheels in between (the group's pace rises, nobody rides off on their own).
        if ahead != nil, let g = gapAhead, g > 3, g < 120, group.count >= 2, s.t >= nextChaseLook {
            nextChaseLook = s.t + 10
            // Early on a break gets some rope; late, everyone with a work rate chases.
            if traits.workRate > 0.3, unit() < (0.04 + 0.36 * traits.workRate) * (0.3 + 1.2 * done) { chasingUntil = s.t + 30 + 60 * traits.workRate }
        }
        if s.t < chasingUntil, ahead == nil || (gapAhead ?? 0) > 150 { chasingUntil = 0 }

        // A chance to go: where its style is strong, when its patience says it's time, and when the bunch has eased.
        if s.t >= nextAttackLook, s.t > 45, s.reserve > 0.55, s.toFinish > max(launch, 600), s.t - lastAttack > 60 {
            nextAttackLook = s.t + 8
            let chance = attackChance(s, group: group, done: done)
            if unit() < chance {
                lastAttack = s.t
                let length = 14 + 26 * traits.nerve + 10 * unit()
                return commit(.attack, s.t, length, RacePlan(tactic: .attack, floor: attackFloor, sitIn: false, outOfWheel: true))
            }
        }

        // On the front of the group: a turn, as long as its work rate says, then off. With the group ahead only a few
        // seconds up the road, it rides across to it instead (on its wheel: `NetBot` closes the gap).
        let front = group.riders.first?.key == s.me.key || (s.wheelGap == nil && group.riders.prefix(2).contains { $0.key == s.me.key })
        if front, let g = gapAhead, g < 6 { return set(.sitIn, RacePlan(tactic: .sitIn)) }
        if front, group.count >= 2 {
            let turn = 4 + 46 * traits.workRate
            // Chasing: a harder turn. A break up the road and nobody chasing: the front looks around and eases.
            let chasing = s.t < chasingUntil
            let factor: Double = chasing ? 1.12 : (ahead != nil ? 0.9 : 1)
            return commit(chasing ? .chase : .pull, s.t, chasing ? turn * 0.7 + 8 : turn,
                          RacePlan(tactic: chasing ? .chase : .pull, scale: (0.94 + 0.12 * traits.workRate) * factor, sitIn: false))
        }
        return set(.sitIn, RacePlan(tactic: .sitIn))
    }

    /// In a break: what it can hold, and more as the line comes closer (in the last 5 km it empties the tank).
    private func breakFloor(_ s: Situation) -> Double {
        let late = (1 - s.toFinish / 5000).clamped(0, 1)
        return 0.98 + 0.05 * traits.nerve + 0.14 * late * (0.5 + 0.5 * traits.nerve)
    }

    /// The finishing kick, × FTP.
    private var kick: Double {
        switch style {
        case .sprinter: 1.95
        case .puncheur: 1.6
        case .allRounder: 1.5
        case .climber: 1.35
        case .rouleur: 1.3
        case .timeTrialist: 1.15
        case .pace: 1
        }
    }

    private var attackFloor: Double {
        let base: Double = switch style {
        case .puncheur: 1.5
        case .climber: 1.35
        case .sprinter: 1.4
        case .allRounder: 1.3
        case .rouleur: 1.2
        case .timeTrialist: 1.15
        case .pace: 1
        }
        return base + 0.1 * traits.nerve
    }

    /// The chance, at one look, that it goes now.
    private func attackChance(_ s: Situation, group: RaceRead.Group, done: Double) -> Double {
        let up = s.grade >= 3
        let affinity: Double = switch style {
        case .climber: up && s.climbLength > 500 ? 3.0 : 0.25
        case .puncheur: up && s.climbLength < 1500 ? 3.4 : 0.35
        case .rouleur: !up ? 1.3 : 0.2
        case .sprinter: 0.25
        case .allRounder: up ? 1.4 : 0.8
        case .timeTrialist: !up ? 0.6 : 0.1
        case .pace: 0
        }
        // Impatient riders go early; patient ones save it for late in the race.
        let early = 1.3 - 0.8 * done, late = 0.15 + 1.5 * done
        let timing = early + (late - early) * traits.patience
        // The bunch has eased off: the moment.
        let avg = paceMemory.reduce(0, +) / Double(max(paceMemory.count, 1))
        let eased = paceMemory.count > 10 && group.speed < avg * 0.97 ? 1.6 : 1.0
        return min(0.35, 0.022 * traits.aggression * affinity * timing * eased + (traits.aggression > 0.85 ? 0.005 : 0))
    }

    /// The rider making a move off the front of its group (or out of the group just ahead), if any.
    private func spotMove(_ s: Situation, group: RaceRead.Group, ahead: RaceRead.Group?) -> RaceRead.Rider? {
        let pace = group.speed
        var candidates = group.riders.filter { $0.key != s.me.key && $0.progress > s.me.progress + 3 && $0.speed > pace + 1.3 && !$0.sprinting }
        if let a = ahead, a.count <= 2, a.back - s.me.progress < 80 {
            candidates += a.riders.filter { $0.speed > pace + 0.8 }
        }
        return candidates.max { $0.speed < $1.speed }
    }

    /// Keeps going with the current tactic, or nil if it's time to think again.
    private mutating func carryOn(_ s: Situation, group: RaceRead.Group, ahead: RaceRead.Group?, gapAhead: Double?, gapBehind: Double?) -> RacePlan? {
        switch tactic {
        case .attack:
            // Gives up when the reserve runs low: a bot with nerve digs much deeper first.
            if s.reserve < 0.45 * (1 - traits.nerve) + 0.05 { break }
            return RacePlan(tactic: .attack, floor: attackFloor, sitIn: false, outOfWheel: true)
        case .cover:
            if s.reserve < 0.12 + 0.25 * traits.craft { break }
            if let k = target, let r = s.field.first(where: { $0.key == k }) {
                let gap = r.progress - s.me.progress
                if gap < 4 { break } // on the wheel
                if gap > 120 { break } // gone
            }
            return RacePlan(tactic: .cover, floor: 1.15 + 0.2 * traits.nerve, sitIn: false, outOfWheel: true)
        case .bridge:
            if s.reserve < 0.2 || group.count > 1 { break }
            return RacePlan(tactic: .bridge, floor: 1.12 + 0.12 * traits.nerve, sitIn: false, outOfWheel: true)
        case .breakaway:
            if group.count > 1 && ahead == nil && gapBehind.map({ $0 > 3 }) ?? true { return RacePlan(tactic: .breakaway, floor: breakFloor(s), sitIn: false) }
            if group.count > 1 { break }
            return RacePlan(tactic: .breakaway, floor: breakFloor(s), sitIn: false)
        case .sitUp:
            if group.count > 1 { break }
            return RacePlan(tactic: .sitUp, scale: 0.8, cap: 0.82)
        case .chase:
            // A chaser's turn on the front: over when someone comes past, or the gap's closed.
            if ahead == nil || (gapAhead ?? 99) > 150 { break }
            if group.riders.first?.key != s.me.key, s.wheelGap.map({ $0 < 8 }) ?? false { break }
            return RacePlan(tactic: .chase, scale: (0.94 + 0.12 * traits.workRate) * 1.12, sitIn: false)
        case .pull:
            // Someone came past: the turn's over.
            if group.riders.first?.key != s.me.key, s.wheelGap.map({ $0 < 8 }) ?? false { break }
            return RacePlan(tactic: .pull, scale: 0.94 + 0.12 * traits.workRate, sitIn: false)
        case .swingOff:
            return RacePlan(tactic: .swingOff, scale: 0.82, cap: 0.9, sitIn: false, outOfWheel: true)
        default:
            break
        }
        until = 0
        tactic = .sitIn
        target = nil
        return nil
    }

    private mutating func set(_ t: RaceTactic, _ p: RacePlan) -> RacePlan {
        tactic = t
        until = 0
        last = p
        return p
    }

    private mutating func commit(_ t: RaceTactic, _ now: Double, _ seconds: Double, _ p: RacePlan) -> RacePlan {
        tactic = t
        until = now + seconds
        last = p
        return p
    }
}
