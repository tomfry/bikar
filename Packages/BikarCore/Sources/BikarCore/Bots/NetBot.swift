import Foundation

/// What a bot is doing.
public enum BotActivity: String, Sendable, Codable {
    case freeRide = "Free ride"
    case pen = "In the pen"
    case racing = "Racing"
    case finished = "Finished"
    case group = "Group ride"
}

/// Someone on a map, as a bot sees them: for drafting, following wheels, and handing out the odd thumbs up.
public struct FieldRider: Sendable {
    public var key: Data
    public var line: Int
    public var s: Double
    public var lane: Int
    /// Exactly where across the road (metres, + right), for riding round them (`BunchLayout`).
    public var across: Float = 0
    public var speed: Double
    public var race: UInt64
    public var inPen: Bool
    /// A person on the app (not a bot, not the monitor).
    public var isPerson: Bool
    /// Race distance (main-road metres since the start), for reading the race (`RaceRead`).
    public var progress: Double = 0
    public var finished = false
    public var sprinting = false
    /// A fill bot's place in its race, and the cast member a bot is (`FieldFill`).
    public var slot: Int? = nil
    public var cast: String? = nil
}

/// One bot: a network identity and peer node of its own, a body on the road, and a brain. It rides like a phone
/// does, on the same set lap with the same physics, and sends the same messages: state, crossings, results.
/// Not thread-safe: the engine drives it from one queue.
public final class NetBot: @unchecked Sendable {
    public let record: BotRecord
    public let identity: Identity
    public let node: PeerNode
    public let style: BotStyle
    public let wkg: Double
    public let bodyMass: Double
    public let category: RiderCategory
    public let homeMap: String
    public let card: PeerCard
    /// As its card says them (the age band for the age rankings).
    public let gender: RiderGender?
    public let ageBand: AgeBand?
    /// How it races (`BotTraits`): its cast member's, else from its key.
    public let traits: BotTraits
    /// The cast member it plays, if any.
    public let cast: CastMember?
    /// A fill bot: the race and place it was made for. It rides that race, then leaves (`retired`).
    public let fill: (event: EventSpec, slot: FieldFill.Slot)?
    public private(set) var brain: BotBrain
    public private(set) var raceBrain: RaceBrain
    /// What it's doing in a race (nil when not racing).
    public private(set) var tactic: RaceTactic?
    /// A fill bot that's done: taken out of the pen, or home after its race. The engine lets it go.
    public private(set) var retired = false
    public private(set) var lap: MapLap
    public private(set) var terrain: BotTerrain
    public private(set) var rider = LapRider()
    public private(set) var activity = BotActivity.freeRide
    public private(set) var event: EventSpec { didSet { inRace = Self.race(event) } }
    /// The race it's in (0 on a free ride), kept with `event`: it's asked for every rider, every tick.
    public private(set) var inRace: UInt64
    /// An event it's going to: when it heads for it (network time).
    public private(set) var planned: (event: EventSpec, at: Double)?
    public private(set) var power = 0.0
    public private(set) var cadence = 0.0
    public private(set) var crossings: [CrossingMsg] = []
    public private(set) var finishTime: Double?
    public private(set) var eliminatedOnLap: Int?
    public private(set) var resultSent = false
    public private(set) var place: Int?
    private var power3 = 0.0
    /// Its line across the road (metres), held and changed as a rider would (`SteadyLine`), and in lanes.
    private var steady = SteadyLine(at: 0)
    private var laneF: Double { Double(steady.across / RiderState.laneWidth) }
    private var laneGoal = 0
    private var lastLaneMove = -100.0
    private var nextLaneIdea = 0.0
    private var drafting = false
    private var sittingIn = false
    private var t = 0.0
    private var doneAt: Double?
    private var resultDue: Double?
    /// The result last published, and when: sent again if its place or points change while others finish.
    private var sent: (msg: ResultMsg, at: Double)?
    static let resultSpacing = 10.0
    private var raceSeconds: [Double] = []
    private var second = (p: 0.0, t: 0.0)
    private var leaderTrace: ScriptedTrace?
    private var decided: [UInt64] = []
    private var lastThumbs = -1e9
    private var rng: SeededRNG

    public var mass: Double { bodyMass + 9 }
    public var ftp: Double { wkg * bodyMass }
    /// Its public key, worked out once (the identity derives it from the private key every time it's asked).
    public let key: Data
    public let keyHex: String
    public var name: String { record.name }
    public var matches: Double { brain.matches }
    private static func race(_ e: EventSpec) -> UInt64 { e.mode == .freeRide || e.mode == .ghost ? 0 : e.race64 }

    public init(record: BotRecord, identity: Identity, node: PeerNode, wkg: Double, homeMap: String, card: PeerCard, now: Date,
         fill: (event: EventSpec, slot: FieldFill.Slot)? = nil) {
        self.record = record
        self.identity = identity
        key = identity.publicKey
        keyHex = key.hex
        self.node = node
        style = record.style
        self.wkg = wkg
        self.homeMap = homeMap
        self.fill = fill
        cast = record.castMember
        traits = cast?.traits ?? BotTraits.seeded(identity.publicKey, style: record.style)
        let h = UInt64(truncatingIfNeeded: identity.publicKey.hex.hashValueStable)
        rng = SeededRNG(seed: h)
        bodyMass = Self.bodyMass(record.style, identity, woman: record.resolvedGender == .woman)
        category = fill?.slot.category ?? RiderCategory.of(ftp: wkg * bodyMass, weightKg: bodyMass)
        self.card = card
        // Its own record's gender (its build, and Bikar Server's list): cards don't carry gender.
        gender = record.resolvedGender
        ageBand = card.riderAgeBand
        brain = BotBrain(style: record.style, ftp: wkg * bodyMass, seed: h,
                         form: BotBrain.form(key: identity.publicKey.hex, day: Int(now.timeIntervalSince1970 / 86_400)))
        raceBrain = RaceBrain(style: record.style, traits: traits, seed: h)
        let design = MapLibrary.find(homeMap) ?? MapLibrary.multiplayer[0]
        lap = MapLap.of(design)
        terrain = BotTerrain.of(lap)
        event = EventSpec(mode: .freeRide, mapID: design.id, laps: 0, start: now)
        inRace = 0
        rider.s = Double.random(in: 0..<lap.length, using: &rng)
        laneGoal = Int.random(in: -2...2, using: &rng)
        steady = SteadyLine(at: Float(laneGoal) * RiderState.laneWidth)
        rider.alt = forkChoices(lapNumber: 0)
        // A fill bot heads straight for its race's pen.
        if let f = fill { planned = (f.event, now.timeIntervalSince1970) }
    }

    /// The card a bot introduces itself with: its name and flag, a kit of its own, the bot fields, and its age band (only
    /// if it's given an `age`). Its gender sets its build here, and isn't on the card: rankings don't use gender.
    public static func card(_ r: BotRecord, identity: Identity, wkg: Double, operatorID: String, network: String, age: Int? = nil,
                     fill: (event: EventSpec, slot: FieldFill.Slot)? = nil) -> PeerCard {
        let h = abs(r.name.hashValueStable)
        let profile = r.profile.flatMap(BotProfile.find)
        let member = r.castMember
        let jersey = member?.jersey ?? profile?.colorHex ?? Kit.colors[h % Kit.colors.count]
        let gender = r.resolvedGender
        let body = bodyMass(r.style, identity, woman: gender == .woman)
        var c = PeerCard(name: r.name, flag: r.flag, role: .rider, jersey: jersey,
                         accent: profile?.team == "Turbo" ? 0x1A1A22 : 0xFFFFFF, helmet: 0xD8DEE8,
                         pattern: (member?.pattern ?? profile?.pattern ?? JerseyPattern.classic[h % JerseyPattern.classic.count]).rawValue,
                         category: (fill?.slot.category ?? RiderCategory.of(ftp: wkg * body, weightKg: body)).rawValue,
                         massKg: Int(((body + 9) / 2).rounded() * 2), app: "bikar-bot/1.0", network: network,
                         pow: identity.nonce, nameSince: 0,
                         shorts: 0x16161C, socks: 0xF4F4F6, shoes: 0xF2F2F2, bike: jersey, skin: 0xB9C2D3,
                         bot: true, botOperator: operatorID, botStyle: r.style.rawValue, botWkg: wkg,
                         ageBand: age.map { AgeBand.of(age: $0).rawValue }, gender: nil)
        c.botCast = member?.id
        if let f = fill {
            c.botFill = FieldFill.tag(f.event.race64)
            c.botSlot = f.slot.index
        }
        return c
    }

    /// The record a fill bot rides under: its place's cast member, with a fresh identity.
    public static func fillRecord(_ slot: FieldFill.Slot, identity: Identity) -> BotRecord {
        let m = slot.member
        return BotRecord(key: identity.exported.base64EncodedString(), name: m.name, flag: m.flag, style: m.style, seed: 0.5,
                         profile: m.profile, gender: m.gender, cast: m.id)
    }

    /// A fill bot's racing age: fixed by its cast member, so the same character is the same age everywhere.
    public static func fillAge(_ m: CastMember) -> Int { 22 + abs("\(m.id)|age".hashValueStable) % 44 }

    /// A bot's body mass: somewhere in its style's range, fixed by its key (8 kg lighter for a woman).
    public static func bodyMass(_ style: BotStyle, _ identity: Identity, woman: Bool = false) -> Double {
        let h = UInt64(truncatingIfNeeded: identity.publicKey.hex.hashValueStable)
        let range = style.bodyMass
        return (range.lowerBound + (range.upperBound - range.lowerBound) * Double(h % 1000) / 1000).rounded() - (woman ? 8 : 0)
    }

    // MARK: Planning

    /// Looks at what's on soon on its map and decides whether to go. `turnout` is the share of bots that go;
    /// which ones is a hash of the bot and the event, so it's the same after a restart. A bot in a group ride can
    /// still plan a race, and leaves the group for the pen when it's time (group rides run into the next slot).
    /// A calendar race runs one race per category: the bot goes to its own category's (bots never race up).
    public func plan(events: [EventSpec], netNow: Double, racing: Bool, turnout: Double) {
        guard fill == nil, activity == .freeRide || activity == .group, planned == nil else { return }
        let now = Date(timeIntervalSince1970: netNow)
        for e in events.map({ $0.race(for: category) }) where e.mapID == homeMap && !decided.contains(e.race64) && e.admits(category.rawValue) {
            if activity == .group && !e.mode.isRace { continue }
            let toStart = e.start.timeIntervalSince1970 - netNow
            guard toStart < EventSpec.lobbyOpens, e.isJoinable(at: now) else { continue }
            decided.append(e.race64)
            if decided.count > 40 { decided.removeFirst() }
            guard (e.mode.isRace && racing) || e.mode.keepsTogether else { continue }
            let roll = Double(abs("\(keyHex)|\(e.id)".hashValueStable) % 10_000) / 10_000
            guard roll < turnout else { continue }
            if e.mode.isRace && toStart < 8 { continue } // too late to make the pen
            // Into the pen between three minutes and thirty seconds before the start (group rides: just before).
            let early = e.mode.isRace ? 30 + roll / max(turnout, 0.01) * 150 : 20 + roll / max(turnout, 0.01) * 40
            planned = (e, max(netNow, e.start.timeIntervalSince1970 - early))
            return
        }
    }

    /// A practice race started early by its rider (`EventSpec.startedEarly`): same race, the new start.
    public func adoptEarlyStart(_ e: EventSpec) {
        guard e.race64 == event.race64, e.startedEarly != event.startedEarly else { return }
        event.startedEarly = e.startedEarly
    }

    private func enter(_ e: EventSpec, netNow: Double) {
        event = e
        crossings = []
        finishTime = nil
        eliminatedOnLap = nil
        resultSent = false
        resultDue = nil
        sent = nil
        doneAt = nil
        place = nil
        raceSeconds = []
        second = (0, 0)
        leaderTrace = RideLeader.trace(for: e)
        brain.newRace()
        let marked = raceBrain.marked
        raceBrain = RaceBrain(style: style, traits: traits, seed: UInt64(truncatingIfNeeded: "\(keyHex)|\(e.id)".hashValueStable))
        raceBrain.marked = marked
        if let d = e.design, d.id != lap.design.id {
            lap = MapLap.of(d)
            terrain = BotTerrain.of(lap)
        }
        let t = netNow - e.raceStart.timeIntervalSince1970
        if t < e.startDelay(for: category) {
            placeInPen()
            activity = .pen
        } else if e.mode.keepsTogether, let lt = leaderTrace {
            // Joining a group ride that's under way: just behind the leader.
            let d = lt.at(t).distance
            rider = LapRider()
            rider.lap = Int(d / lap.length)
            rider.s = max(d.truncatingRemainder(dividingBy: lap.length) - 25, 0)
            rider.alt = forkChoices(lapNumber: rider.lap)
            activity = .group
        } else {
            backToFreeRide(netNow: netNow)
        }
    }

    /// The same spot a phone takes: a few metres before the line in its category's pen, in a lane picked from the key.
    private func placeInPen() {
        let spot = EventSpec.penSpot(lapLength: lap.length, pen: event.pen(for: category), key: keyHex)
        rider = LapRider()
        rider.s = spot.s
        rider.lap = -1
        laneGoal = spot.lane
        steady = SteadyLine(at: Float(laneGoal) * RiderState.laneWidth)
    }

    private func backToFreeRide(netNow: Double) {
        // A fill bot's job is done (or it was too late for the start): it goes.
        if fill != nil { retired = true }
        tactic = nil
        event = EventSpec(mode: .freeRide, mapID: homeMap, laps: 0, start: Date(timeIntervalSince1970: netNow))
        activity = .freeRide
        planned = nil
        leaderTrace = nil
        if rider.lap < 0 {
            rider.lap = 0
            rider.s = max(rider.s - lap.length, 0)
        }
    }

    /// Hills or flats at each fork this lap: its style decides, or a coin it tosses each lap. Never in a race or a group
    /// ride: there everyone rides the one route (or the field would split in two at a fork).
    private func forkChoices(lapNumber: Int) -> Set<Int> {
        if event.mode.isRace || event.mode.keepsTogether { return [] }
        var out = Set<Int>()
        for f in lap.forks {
            // The hillier road, whatever it's called (made-up "HILLS", or a real road's name).
            let altIsHills = f.altAscent > f.mainAscent
            let takeAlt: Bool = if let hills = style.likesHills { hills == altIsHills } else {
                abs("\(keyHex)|\(lapNumber)|\(f.id)".hashValueStable) % 2 == 0
            }
            if takeAlt { out.insert(f.id) }
        }
        return out
    }

    // MARK: Riding

    /// One step: `field` is everyone else on its map (other bots and people), `standings` the race's standings
    /// if it's racing. Returns what it published, for the engine's own books.
    @discardableResult
    public func step(dt: Double, netNow: Double, field: [FieldRider], standings: [Standing]?) -> [CrossingMsg] {
        guard !retired else { return [] }
        t += dt
        if activity == .freeRide || activity == .group, let p = planned, netNow >= p.at {
            planned = nil
            enter(p.event, netNow: netNow)
        }
        let raceTime = netNow - event.raceStart.timeIntervalSince1970
        var published: [CrossingMsg] = []
        switch activity {
        case .pen:
            power = brain.ftp * 0.45
            rider.speed = 0
            cadence = 70
            if raceTime >= event.startDelay(for: category) {
                rider = LapRider()
                rider.alt = forkChoices(lapNumber: 0)
                activity = event.mode.isRace ? .racing : .group
            }
        case .racing:
            published = ride(dt, field: field, raceTime: raceTime, racing: true, group: false)
            if finishTime != nil {
                activity = .finished
                doneAt = netNow
                resultDue = netNow + 1.5
            } else if event.mode == .elimination, let out = standings?.first(where: { $0.id == keyHex })?.eliminatedOnLap {
                eliminatedOnLap = out
                activity = .finished
                doneAt = netNow
                resultDue = netNow
            }
        case .group:
            ride(dt, field: field, raceTime: raceTime, racing: false, group: true)
            if raceTime > Double(max(event.minutes, 30) * 60) { backToFreeRide(netNow: netNow) }
        case .finished:
            ride(dt, field: field, raceTime: raceTime, racing: false, group: false)
            // A couple of minutes' cool-down on the course, then back to riding laps (a fill bot goes home).
            let done = doneAt.map { netNow - $0 > (fill != nil ? 60 : 120) } ?? false
            if let due = resultDue {
                if netNow >= due {
                    resultDue = nil
                    publishResult(standings: standings, netNow: netNow)
                }
            } else if let s = sent, done || netNow - s.at >= Self.resultSpacing {
                publishResult(standings: standings, netNow: netNow)
            }
            if done { backToFreeRide(netNow: netNow) }
        case .freeRide:
            ride(dt, field: field, raceTime: raceTime, racing: false, group: false)
        }
        if !retired { sendState(raceTime: raceTime, netNow: netNow) }
        return published
    }

    @discardableResult
    private func ride(_ dt: Double, field: [FieldRider], raceTime: Double, racing: Bool, group: Bool) -> [CrossingMsg] {
        let g = rider.grade(lap)
        var sit = BotSituation(grade: g, racing: racing, group: group, t: t)
        if rider.line < 0 {
            if let c = terrain.climb(at: rider.s) { sit.climbLength = c.length; sit.climbDone = c.done }
            sit.onSprint = terrain.onSprint(rider.s)
        } else if g > 2 {
            sit.climbLength = 800
            sit.climbDone = rider.s
        }
        if racing, let total = event.raceDistance { sit.toFinish = total - rider.progress(lap) }
        if group, event.mode == .groupWorkout { sit.workoutPct = event.workoutPct(at: raceTime) }

        // Who's around: the rider ahead in its line, for following a wheel and sitting in.
        let mine = inRace
        let others = field.filter { $0.line == rider.line && $0.key != key && !$0.inPen && (!racing || $0.race == mine) }
        func gap(_ o: FieldRider) -> Double {
            var d = o.s - rider.s
            if rider.line < 0 {
                if d > lap.length / 2 { d -= lap.length } else if d < -lap.length / 2 { d += lap.length }
            }
            return d
        }
        let ahead = others.map { ($0, gap($0)) }.filter { $0.1 > 1 && $0.1 < 25 }.min { $0.1 < $1.1 }
        let heading = lap.heading(at: rider.lapPosition(lap))
        let wind = lap.crosswind(at: rider.lapPosition(lap), heading: heading)
        if let a = ahead, t - lastLaneMove > 4 {
            laneGoal = LaneDraft.pocket(lane: a.0.lane, crosswind: wind)
        } else if t > nextLaneIdea {
            nextLaneIdea = t + Double.random(in: 25...90, using: &rng)
            laneGoal = (laneGoal + Int.random(in: -1...1, using: &rng)).clamped(-2, 2)
            lastLaneMove = t
        }
        // Racing: the race brain decides what it's doing (who it reads: everyone in the race, on any road).
        var plan: RacePlan?
        if racing, let total = event.raceDistance {
            var rs = RaceBrain.Situation(t: raceTime, mode: event.mode, grade: g, climbLength: sit.climbLength, climbDone: sit.climbDone,
                                         onSprint: sit.onSprint, toFinish: max(total - rider.progress(lap), 0), total: total,
                                         reserve: brain.matches, cracked: brain.cracked,
                                         me: RaceRead.Rider(key: key, progress: rider.progress(lap), speed: rider.speed),
                                         field: field.filter { $0.race == mine && !$0.inPen && !$0.finished && $0.key != key }
                                             .map { RaceRead.Rider(key: $0.key, progress: $0.progress, speed: $0.speed, isPerson: $0.isPerson, sprinting: $0.sprinting) },
                                         wheelGap: ahead?.1)
            if event.mode == .elimination {
                rs.toLapLine = lap.length - rider.lapPosition(lap)
                rs.lapsLeft = max(event.laps - rider.lap - 1, 0)
            }
            plan = raceBrain.plan(rs)
            tactic = plan?.tactic
        } else {
            tactic = nil
        }
        let attacking = plan?.outOfWheel ?? brain.attacking
        if attacking, ahead != nil, t - lastLaneMove > 6 {
            // Attacking, bridging, sprinting: out of the wheel and up the side.
            laneGoal = laneGoal >= 1 ? laneGoal - 1 : laneGoal + 1
            lastLaneMove = t
        }
        // The bunch (`BunchLayout`): the lane it wants, moved to the nearest free spot, so it passes round the side
        // and never rides through anyone. People and other bots are where they are.
        let w = Double(RiderState.laneWidth)
        var bunch = [BunchLayout.Rider(along: rider.s, across: steady.across, wants: Float(Double(laneGoal) * w), speed: rider.speed,
                                       follows: false, holding: steady.goal)]
        for o in others where abs(gap(o)) < 40 {
            bunch.append(BunchLayout.Rider(along: rider.s + gap(o), across: o.across, wants: o.across, speed: o.speed, fixed: true))
        }
        let spot = BunchLayout.plan(bunch, half: 2 * RiderState.laneWidth + 0.4)[0]
        steady.ride(to: spot, speed: rider.speed, now: attacking, dt: dt)
        let lane = Int(laneF.rounded())

        var draft = 1.0
        if event.mode.drafting {
            draft = LaneDraft.drag(s: rider.s, lane: lane, others: others.map { (s: $0.s, lane: $0.lane) }, crosswind: wind,
                                   lapLength: rider.line < 0 ? lap.length : nil)
        }
        drafting = draft < 0.95
        // Sitting in: on a wheel and faster than it needs to be, it eases to what holds the gap (as a phone does).
        var limit = Double.infinity
        sittingIn = false
        let kicking = plan.map { !$0.sitIn } ?? ((sit.toFinish ?? .infinity) < 1000 || sit.onSprint)
        if let a = ahead, a.1 < 6, drafting, !brain.attacking, !kicking {
            let v = max(a.0.speed, 1)
            limit = max(Physics.resistance(v: v, grade: g, mass: mass, drag: draft) * v / Physics.drivetrain * 1.02, brain.ftp * 0.5)
            sittingIn = true
        }
        // Racing in a group: hold the wheel ahead, harder when a gap opens and easier when it's close, as a person
        // following a wheel does, up to what its nerve and reserve allow.
        var hold: Double?
        var wheel: (rider: FieldRider, gap: Double)?
        if plan?.sitIn == true, mine != 0 {
            var near: [(rider: FieldRider, gap: Double)] = []
            for o in others where o.race == mine {
                let d: Double = gap(o)
                if d > 1, d < 45 { near.append((o, d)) }
            }
            near.sort { $0.gap < $1.gap }
            wheel = near.first
            // A wheel that's itself losing the one in front: go round it and hold the better one.
            var i = 0
            while i + 1 < near.count, let w = wheel, near[i + 1].gap - w.gap > 8, w.rider.speed <= near[i + 1].rider.speed + 0.3 {
                i += 1
                wheel = near[i]
            }
        }
        if let a = wheel {
            let close: Double = ((a.gap - 2.5) * 0.18).clamped(-0.8, 1.6)
            let v: Double = max(a.rider.speed + close, 1)
            // What holds that speed, and what it takes to get there (the start, a surge ahead).
            let steady: Double = Physics.resistance(v: v, grade: g, mass: mass, drag: draft) * v / Physics.drivetrain
            let dv: Double = max(v - rider.speed, 0)
            let accel: Double = mass * dv * 0.7 * max(rider.speed, 3) / Physics.drivetrain
            hold = steady + accel
            sittingIn = a.gap < 6 && drafting
        }
        _ = ahead
        power = brain.power(sit, dt: dt, limit: limit, plan: plan, hold: hold, followCap: 1.12 + 0.25 * traits.nerve)
        power3 += (power - power3) * min(dt / 3, 1)
        cadence = power > brain.ftp * 1.4 ? 108 : (g > 4 ? 78 : (power < 60 ? 70 : 90))

        var band = 1.0
        if group, let lt = leaderTrace {
            let gapToLeader = rider.progress(lap) - lt.at(raceTime).distance
            if gapToLeader > 50 { band = max(0.7, 1 - (gapToLeader - 50) / 200) } else if gapToLeader < -50 { band = min(1.6, 1 + (-gapToLeader - 50) / 150) }
        }
        let before = rider.lapPosition(lap)
        let lapped = rider.step(lap, power: power, mass: mass, dt: dt, drag: draft, speedScale: band)
        if lapped { rider.alt = forkChoices(lapNumber: rider.lap) }
        guard racing else { return [] }

        // Scoring, as a phone does it: the lap line, sprint banners and summits, the finish.
        second.p += power * dt
        second.t += dt
        if second.t >= 1 {
            raceSeconds.append(second.p / second.t)
            second = (0, 0)
        }
        var out: [CrossingMsg] = []
        if lapped { out.append(CrossingMsg(race: event.race64, kind: .lap, index: rider.lap, lap: rider.lap, time: raceTime)) }
        for b in LapBanners.crossed(lap, from: before, to: rider.lapPosition(lap), lapped: lapped, onMainRoad: rider.line < 0, lapNow: rider.lap) {
            out.append(CrossingMsg(race: event.race64, kind: b.segment.kind == .kom ? .kom : .sprint, index: b.segment.id, lap: b.lap, time: raceTime))
        }
        if finishTime == nil, let total = event.raceDistance, rider.progress(lap) >= total {
            finishTime = raceTime
            out.append(CrossingMsg(race: event.race64, kind: .finish, index: 0, lap: rider.lap, time: raceTime))
        }
        for c in out {
            crossings.append(c)
            node.publish(c)
        }
        return out
    }

    /// Its result: when it's done, then again whenever its place or points have changed since (riders still to finish can
    /// pass it in a points race, and a crossing can arrive late), as a phone does. The newest counts.
    private func publishResult(standings: [Standing]?, netNow: Double) {
        guard event.mode.isRace else { return }
        let me = standings?.first { $0.id == keyHex }
        if var r = sent?.msg {
            guard let me else { return }
            r.place = finishTime != nil ? me.position : nil
            r.points = me.points
            guard r != sent?.msg else { return }
            place = r.place
            sent = (r, netNow)
            node.publish(r)
            return
        }
        resultSent = true
        place = finishTime != nil ? me?.position : nil
        let avg = raceSeconds.isEmpty ? power : raceSeconds.reduce(0, +) / Double(raceSeconds.count)
        let r = ResultMsg(race: event.race64, map: lap.design.id, mode: event.mode.wireName, name: record.name, flag: record.flag,
                          category: category.rawValue, time: finishTime, laps: max(rider.lap, 0), place: place, points: me?.points ?? 0,
                          avgPower: Int(avg.rounded()), best20: Int(Self.best(raceSeconds, 1200).rounded()),
                          best5: Int(Self.best(raceSeconds, 300).rounded()), series: event.series, bot: true,
                          ageBand: ageBand?.rawValue, gender: nil)
        sent = (r, netNow)
        node.publish(r)
    }

    /// Best average over a window of seconds (0 if the ride was shorter).
    public static func best(_ secs: [Double], _ w: Int) -> Double {
        guard secs.count >= w, w > 0 else { return 0 }
        var sum = secs.prefix(w).reduce(0, +), best = sum
        for i in w..<secs.count {
            sum += secs[i] - secs[i - w]
            best = max(best, sum)
        }
        return best / Double(w)
    }

    private var seq: UInt32 = 0

    private func sendState(raceTime: Double, netNow: Double) {
        seq &+= 1
        var st = RiderState()
        st.seq = seq
        st.sentAt = RiderState.stamp(netNow)
        st.map = UInt8(lap.design.index)
        st.mode = event.mode.rawValue
        st.race = inRace
        st.lap = UInt16(clamping: max(rider.lap, 0))
        st.line = Int8(clamping: rider.line)
        st.s = Float(rider.s)
        st.progress = Float(rider.progress(lap))
        st.speed = Float(rider.speed)
        st.power = UInt16(clamping: Int(power3.rounded()))
        st.cadence = UInt8(clamping: Int(cadence.rounded()))
        st.across = steady.across
        var f: RiderState.Flags = []
        if drafting { f.insert(.drafting) }
        if sittingIn { f.insert(.sittingIn) }
        // Racing, only a real sprint is one (an attack shows as power); otherwise any big effort.
        if tactic == .sprint || (tactic == nil && power > brain.ftp * 1.4) { f.insert(.sprinting) }
        if finishTime != nil { f.insert(.finished) }
        if eliminatedOnLap != nil { f.insert(.eliminated) }
        if activity == .pen { f.insert(.inPen) }
        st.flags = f
        st.matches = UInt8(clamping: Int((brain.matches * 255).rounded()))
        st.raceTime = Float(raceTime)
        node.setLocal(st)
    }

    /// Where the bot is, for the others' field.
    public var asField: FieldRider {
        FieldRider(key: key, line: rider.line, s: rider.s, lane: Int(laneF.rounded()),
                   across: steady.across, speed: rider.speed,
                   race: inRace, inPen: activity == .pen, isPerson: false, progress: rider.progress(lap),
                   finished: finishTime != nil || eliminatedOnLap != nil, sprinting: tactic == .sprint,
                   slot: fill?.slot.index, cast: cast?.id)
    }

    /// Takes a fill bot out (the pen has enough riders, or nobody to race): it stops riding and the engine lets it go.
    public func withdraw() {
        retired = true
        node.setLocal(nil)
    }

    /// Riders it has a score to settle with (`RaceBrain.marked`).
    public func mark(_ keys: Set<Data>) { raceBrain.marked = keys }

    /// How long a fill bot has wanted out of the pen, for the engine's patience (`FieldFill.settle`).
    public var unwantedSince: Double?

    public var speed: Double { rider.speed }
    public var laneNow: Double { laneF }
    public var isDrafting: Bool { drafting }
    public var lapNumber: Int { rider.lap }
    public var mapID: String { lap.design.id }

    // MARK: Thumbs up

    /// Now and then a bot gives a person riding near it a thumbs up (never more than one every five minutes).
    public func maybeThumbs(_ field: [FieldRider], netNow: Double) -> Data? {
        guard netNow - lastThumbs > 300, Double.random(in: 0...1, using: &rng) < 0.0015 else { return nil }
        let near = field.filter { $0.isPerson && $0.line == rider.line && abs($0.s - rider.s) < 60 }
        guard let p = near.randomElement(using: &rng) else { return nil }
        lastThumbs = netNow
        node.sendThumbs(to: p.key, race: inRace)
        return p.key
    }
}
