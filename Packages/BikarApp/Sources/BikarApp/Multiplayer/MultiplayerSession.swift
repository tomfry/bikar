import Foundation
import Observation
import BikarCore
import BikarTrainers
import BikarWorld

/// One ride with others on a set map: you, everyone the network can see on that map (people, and the bots
/// people run to keep the roads busy), plus a ride leader in group rides and your ghost. Everyone is the authority on
/// themselves: this phone simulates you from your trainer's power, signs what it sends, and builds the
/// standings from everyone's signed crossings with the same rules every other phone uses.
@MainActor @Observable
public final class MultiplayerSession: Identifiable {
    public enum Phase: Equatable { case waiting, racing, finished, riding }

    /// People and bots both come over the network (a bot's card says so); the leader and your ghost are worked out here.
    public enum Kind: String { case human, bot, leader, ghost }

    /// Someone else on the map.
    public struct Rider: Identifiable, Equatable {
        public var id: String
        public var key: Data?
        public var name: String
        public var flag: String
        public var category: String
        var jersey: UInt32
        var accent: UInt32
        var helmet: UInt32
        var pattern: JerseyPattern
        public var kind: Kind
        /// The rest of their kit, from their card (nil from older versions: the defaults are used).
        var shorts: UInt32?
        var socks: UInt32?
        var shoes: UInt32?
        var bike: UInt32?
        var skin: UInt32?
        var line = -1
        var s = 0.0
        var lap = 0
        var progress = 0.0
        var speed = 0.0
        public var power = 0
        var cadence = 0.0
        /// Their drafting lane (-2 … +2), and where exactly they are across the road (metres, + right).
        var lane = 0
        var across: Float = 0
        public var flags: RiderState.Flags = []
        public var race: UInt64 = 0
        /// In the pen of a race that waits for its riders, and ready.
        public var ready = false
        /// Metres up the road from you (+ ahead), laps folded away.
        public var gap = 0.0
        var nameHidden = false
        /// Failed this phone's plausibility checks: still rides, left out of the standings.
        public var unverified = false
        /// For bots: who runs it (their short ID), how it rides, and its W/kg.
        public var botOperator: String?
        public var botStyle: BotStyle?
        public var botWkg: Double?
        /// For bots: the cast member it plays, and a fill bot's race and place (`FieldFill`).
        var botCast: String?
        public var botFill: String?
        var botSlot: Int?
        /// Their reserve (W′), 0…1, as their state says.
        public var matches = 1.0
        /// Category points towards their next category, from their card (people on newer versions).
        public var categoryPoints: Int?
        /// Their gender and age band, if their card gives them (the age band for the age rankings).
        var gender: RiderGender?
        public var ageBand: AgeBand?
        /// Their weight (their card's rider-and-bike mass less the bike), for W/kg.
        var bodyKg: Double?
        /// Their world titles as this phone draws them: only those it saw them win (`WorldsBook.worn`).
        var worn = WornTitles.none
        public var isBot: Bool { kind == .bot }
        /// A bot's character: its cast member, its traits and the kind of racer they make.
        var cast: CastMember? { botCast.flatMap(BotCast.member) }
        public var traits: BotTraits? { isBot ? BotCast.traits(cast: botCast, key: key ?? Data(), style: botStyle ?? .allRounder) : nil }
        /// A bot's threshold, from its card (W/kg × weight).
        var botFTP: Double? { botWkg.flatMap { w in bodyKg.map { w * $0 } } }
        /// What a bot is doing, read off its state (`BotLook`).
        public var look: BotLook.State? { isBot ? BotLook.state(power: power, ftp: botFTP, flags: flags, matches: matches) : nil }
        /// W/kg right now: their power over their weight.
        public var wkgNow: Double? { bodyKg.map { Double(power) / max($0, 30) } }
        /// A rider on the network (a person or a bot), as opposed to the leader or your ghost.
        public var onNetwork: Bool { kind == .human || kind == .bot }
    }

    public struct Toast: Identifiable, Equatable {
        public let id = UUID()
        public var title: String
        public var detail: String?
        public var symbol: String
        public var color: UInt32
    }

    public let id = UUID()
    /// The ride's event. Fixed, but a practice race can be started early (`startNow`).
    public private(set) var event: EventSpec
    let lap: MapLap
    public let profile: RiderProfile
    public let settings: AppSettings
    public let kit: Kit
    let mp: MultiplayerProfile
    public let hub: TrainerHub
    /// The trainer's gears and the ride's record, shared with a ride on your own (`RideCore`).
    @ObservationIgnored let core: RideCore
    let net: NetworkService
    /// When the ride began: the record's date, and Strava's start time. A free ride or a ghost ride begins when its
    /// world shows (`worldReady`).
    private(set) var startedAt = Date()
    /// A free ride or a ghost ride, started and waiting for its world to show (`worldReady`, from the ride screen): you
    /// stay where you start and your clock waits. A race, a group ride and a group workout run on the shared clock from
    /// their fixed start, so they never wait: the loading screen shows until the world is ready.
    private(set) var awaitingWorld = false
    /// Ridden on the demo bike at any point: no result, lap record or best lap comes of it, a calendar race on it isn't
    /// seen by anyone else's (`outOfRace`), and nothing counts towards your races, wins, series or category points,
    /// rankings, XP or levels.
    @ObservationIgnored public private(set) var demoRide = false
    /// Your earned racing category (on your card, and the one you score points in).
    public let category: RiderCategory
    /// Where your declared FTP and weight alone would put you.
    let placement: RiderCategory
    /// Your racing record when the ride began (promotions and points, from your progress on every device).
    let racingRecord: RacingRecord
    /// Your gender and age band, from your profile (nil if not given): the age band is for the age rankings.
    let myGender: RiderGender?
    let myAgeBand: AgeBand?
    /// Which ranking the standings and results show: your race, or your age band's.
    public var ranking: Ranking = .race
    @ObservationIgnored public var crowdLevel = 0.0
    @ObservationIgnored let soundtrack = Soundtrack()
    /// Called when your thumbs-up and race tallies change, to save them.
    @ObservationIgnored var onProfileChange: ((MultiplayerProfile) -> Void)?

    public private(set) var phase: Phase = .riding
    public private(set) var you = LapRider()
    /// A group workout: the gantry across the road where its next stage begins (`WorkoutGantry`), on the shared clock;
    /// the changes it marks, and the one up now (yours alone: the scene places it on your road, `sceneGantry`).
    @ObservationIgnored private var gantry = WorkoutGantry()
    @ObservationIgnored private var gantryMarks: [WorkoutGantry.Mark]?
    @ObservationIgnored private(set) var gantryShown: WorkoutGantry.Shown?
    public private(set) var power3s = 0.0
    public private(set) var cadence = 0.0
    public private(set) var heartRate: Double?
    public private(set) var targetWatts = 0
    public private(set) var bias = 0.0
    private(set) var wbal: WPrimeBalance
    public var sitIn = true
    public private(set) var tucked = false
    private(set) var sprintUntil: Double?
    private(set) var laneTarget = 0
    private(set) var laneOffset: Float = 0
    @ObservationIgnored private var steady = SteadyLine(at: 0)
    public private(set) var draftSaving = 0.0
    public private(set) var crosswind = 0.0
    public private(set) var grade = 0.0
    public private(set) var elapsed = 0.0
    public private(set) var raceTime = 0.0
    /// When the race starts (network time, seconds since 1970): the event's start, or, for a private race that
    /// waits for its riders, nil until the pen agrees (`StartMsg`).
    private(set) var startAt: Double?
    /// You've pressed Ready in the pen of a race that waits for its riders.
    public private(set) var ready = false
    public private(set) var riders: [Rider] = []
    public private(set) var standings: [Standing] = []
    public private(set) var toasts: [Toast] = []
    public private(set) var finishTime: Double?
    public private(set) var eliminatedOnLap: Int?
    private(set) var lapTimes: [Double] = []
    public private(set) var thumbsFlash: [String: Double] = [:]
    public private(set) var outOfCategory = false
    public private(set) var powerUp: PowerUp?
    private(set) var activePowerUp: (kind: PowerUp, until: Double)?
    public private(set) var ascent = 0.0
    public var forkChoice: [Int: Bool] = [:]
    public var isPaused = false
    /// Paused with the pause button (not just stopped pedalling): stays paused until `resume()`.
    public private(set) var heldByRider = false
    private(set) var ended = false
    public private(set) var myPosition = 0
    /// Your finish in a calendar category race: what it's worth in category points.
    public private(set) var categoryFinish: ProgressStore.CategoryRaceFacts?
    /// The world title this ride won: you were the first person over the line in your category's Worlds, by this
    /// phone's standings when you left (`noteWorlds`).
    @ObservationIgnored private(set) var worldTitle: WorldTitle?

    // Internals.
    @ObservationIgnored private var myCrossings: [CrossingMsg] = []
    @ObservationIgnored private var crossingsByKey: [String: [CrossingMsg]] = [:]
    @ObservationIgnored private var resultsByKey: [String: ResultMsg] = [:]
    /// Riders seen in this race: only their crossings, results and start count (`RaceEntrants`).
    @ObservationIgnored private var raceRiders = RaceEntrants()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored private(set) var lastTickUptime: Double = 0
    @ObservationIgnored private var power3: [(Double, Double)] = []
    public var stats: RideStats { core.stats }
    public var samples: [RideSample] { core.samples }
    private var powerBests: [Int: Double] { core.powerBests }
    @ObservationIgnored private var thumbsSent: [String: Double] = [:]
    @ObservationIgnored private var thumbsReceivedAt: [String: Double] = [:]
    @ObservationIgnored private var thumbsMinute: [Double] = []
    @ObservationIgnored private var lastLaneChange: Double = 0
    @ObservationIgnored private var lapStartElapsed = 0.0
    @ObservationIgnored private var lapCleanSoFar = true
    /// Set down part way round (behind a bunch, or in a group ride under way): the road to the next lap line isn't a lap.
    @ObservationIgnored private var startedMidLap = false
    @ObservationIgnored private var lapTrace: [Double] = [0]
    @ObservationIgnored private var lastStandings: Double = 0
    @ObservationIgnored private var lastRecordShare: Double = 0
    @ObservationIgnored private var resultSent = false
    /// Joined after the start: riding along, not in the results.
    @ObservationIgnored private var notInRace = false
    /// Not in the race as far as anyone else knows: riding along, or in a calendar race on the demo bike. A private race's
    /// riders are friends who can see each other, so a demo bike rides those with them (and records nothing). The
    /// testers' self-riding demo bikes race each other on the test network.
    private var outOfRace: Bool {
        notInRace || (demoRide && isRace && !event.isPrivate && !(LaunchFlags.mpAutopilot && LaunchFlags.mpTestNetwork))
    }
    /// What went to the network, to send again if the node restarted (the app was in the background).
    @ObservationIgnored private var sentResult: ResultMsg?
    /// When it went (uptime): it's sent again if your place or points change, no more often than `resultSpacing`.
    @ObservationIgnored private var resultSentAt = 0.0
    @ObservationIgnored private var saidCategoryPoints = false
    private static let resultSpacing = 5.0
    @ObservationIgnored private var netWasRunning = true
    @ObservationIgnored private var countdownSaid: Set<Int> = []
    @ObservationIgnored private var leaderTrace: ScriptedTrace?
    @ObservationIgnored private var ghostTrace: ScriptedTrace?
    @ObservationIgnored private var gatesTaken: Set<Int> = []
    @ObservationIgnored private var forksTakenAlt = 0
    @ObservationIgnored private var powerUpsUsed = 0
    @ObservationIgnored private var idleSince: Double?
    /// Stopped pedalling: braking to a stop before putting a foot down.
    @ObservationIgnored private var braking = false
    /// A free ride starts behind the busiest bunch; if nobody was known yet, it moves there once riders show up.
    @ObservationIgnored private var joinedBunch = false
    @ObservationIgnored private var slots: [String?]
    @ObservationIgnored private var pendingSlots: [SceneSlotUpdate] = []
    @ObservationIgnored private var mpState: MultiplayerProfile
    @ObservationIgnored private var seq: UInt32 = 0
    @ObservationIgnored private var checks: [String: RiderCheck] = [:]
    /// Riders failing the plausibility checks now, and those the notice has been shown for.
    @ObservationIgnored private(set) var flagged: Set<String> = []
    @ObservationIgnored private var flagsSaid: Set<String> = []
    /// Everyone seen racing in this race, and what's settled in it (`RaceRoster`).
    @ObservationIgnored private var roster = RaceRoster()
    /// Riders' keys as hex, and their names as shown (`shownName`), worked out once rather than every tick.
    @ObservationIgnored private var hexes: [Data: String] = [:]
    @ObservationIgnored private var names: [String: ShownName] = [:]
    /// The network clock's offset as last read, and when (uptime).
    @ObservationIgnored private var clockOffset = 0.0
    @ObservationIgnored private var clockReadAt = -1e9

    static let poolSize = 24
    static let laneWidth: Float = 1.6

    init(event: EventSpec, profile: RiderProfile, settings: AppSettings, kit: Kit, mp: MultiplayerProfile, hub: TrainerHub, net: NetworkService) {
        placement = RiderCategory.of(ftp: profile.ftp, weightKg: profile.weightKg)
        racingRecord = RacingBook.record
        let earned = CategoryLadder.category(racingRecord, placement: placement)
        category = earned
        // A calendar race is one race per category: yours, unless you chose to race up. Never one below yours.
        var e = event
        if e.splitsByCategory, e.category.map({ $0 < earned }) ?? true { e = e.race(for: earned) }
        self.event = e
        race64 = e.mode == .freeRide || e.mode == .ghost ? 0 : e.race64
        let design = e.design ?? MapLibrary.all[0]
        lap = MapLap.of(design)
        self.profile = profile
        self.settings = settings
        self.kit = kit
        self.mp = mp
        mpState = mp
        self.hub = hub
        core = RideCore(hub: hub)
        self.net = net
        wbal = WPrimeBalance(ftp: profile.ftp)
        myGender = profile.gender
        myAgeBand = profile.ageBand()
        switch LaunchFlags.mpRanking {
        case "age": ranking = profile.ageBand().map(Ranking.age) ?? .race
        default: break
        }
        slots = [String?](repeating: nil, count: Self.poolSize)
        leaderTrace = RideLeader.trace(for: event)
        if event.mode == .ghost { ghostTrace = Self.loadGhost(design.id) }
        core.attach(target: { [weak self] in self?.targetWatts ?? 0 }, retarget: { [weak self] in self?.updateTarget() })
    }

    public var design: RouteDesign { lap.design }
    /// The map's number on the network: its own, or for a map a rider added, one worked out from its ID
    /// (`MapLibrary.wireIndex`; docs/protocol.md section 7).
    private var wireMap: UInt8 { UInt8(clamping: MapLibrary.wireIndex(of: design)) }
    /// A map a rider added: other added maps can share its number, so only riders in this race (whose ID covers the
    /// map's) are on it.
    private var onAddedMap: Bool { MapLibrary.isCustom(design.id) }
    /// What results and lap records call the map (an added map's route with its whole ID: records are per map ID).
    private var wireName: String { MapLibrary.wireName(of: design) }
    public var course: Course { lap.course }
    /// The race's number on the network (0 on a free ride or a ghost ride). The event's never changes: a practice race
    /// started early keeps it.
    public let race64: UInt64
    public var isRace: Bool { event.mode.isRace }
    public var speed: Double { you.speed }
    public var distance: Double { you.distance }
    /// The network's time. Each tick's snapshot brings the offset; a whole snapshot is only made for it before the first.
    var networkNow: Double {
        let up = ProcessInfo.processInfo.systemUptime
        if up - clockReadAt > 1 { readClock(net.liveSnapshot(), at: up) }
        return Date().timeIntervalSince1970 + clockOffset
    }

    private func readClock(_ snap: NetSnapshot, at uptime: Double) {
        clockOffset = snap.clockOffset
        clockReadAt = uptime
    }
    public var lapsDone: Int { you.lap }
    public var humansOnMap: Int { riders.filter { $0.kind == .human }.count }
    public var botsOnMap: Int { riders.filter(\.isBot).count }
    var activeLanes: ClosedRange<Int> { LaneDraft.lanes }
    public var matches: Double { wbal.fraction }
    public var isSprinting: Bool { (sprintUntil ?? 0) > elapsed }

    /// Distance this race runs to, in main-road metres.
    var raceDistance: Double? { event.raceDistance }

    /// Your own start, later than the event's for faster categories in a chase.
    public var myStartDelay: Double { event.startDelay(for: category) }

    /// The category race you're in (nil in an open race or ride).
    public var raceCategory: RiderCategory? { event.category }
    /// Riding a stronger category's race than your own.
    public var racingUp: Bool { raceCategory.map { $0 > category } ?? false }
    /// Your category's standing before this ride: "Cat C · 6/10 podium points to B · …".
    var categoryStatus: CategoryStatus { CategoryStatus(racingRecord, placement: placement, weightKg: profile.weightKg) }

    // MARK: Rankings within the race

    /// What the standings can switch between: your race, and your age band's.
    public var rankingChoices: [Ranking] { RaceRankings.choices(ageBand: myAgeBand) }
    /// "Cat B", "40–49".
    public func title(_ r: Ranking) -> String { r.title(category: raceCategory) }
    /// The standings in one ranking (positions counted within it). The race's own standings are `.race`'s.
    public func standings(in r: Ranking) -> [Standing] { RaceRankings.ranking(standings, r) }
    /// Your places: "4th Cat B · 1st 40–49".
    public var rankingSummary: String? {
        guard isRace else { return nil }
        return RaceRankings.summary(of: myStandingID, in: standings, category: raceCategory)
    }
    private var myStandingID: String {
        if let myHex { return myHex }
        guard let key = net.identity?.publicKey.hex else { return "you" }
        myHex = key
        return key
    }
    /// Your rider key as hex, once it's made: working it out takes the private key each time.
    @ObservationIgnored private var myHex: String?

    /// What saving this ride does to your category, by the same rules your progress applies when you save it
    /// (this ride's points, and its power with any recent records in `progress`).
    public func categoryOutcome(_ progress: Progress) -> (before: RiderCategory, after: RiderCategory, points: Int, have: Int) {
        let cutoff = Date().addingTimeInterval(-CategoryLadder.window)
        func recent(_ w: Int) -> Double {
            max(powerBests[w] ?? 0, progress.powerRecords[w].map { $0.date >= cutoff ? $0.watts : 0 } ?? 0)
        }
        let f = categoryFinish
        let r = CategoryLadder.apply(progress.racing, placement: placement, points: f?.points ?? 0, pointsIn: f?.category,
                                     best20: recent(1200), best5: recent(300), weightKg: profile.weightKg, on: Date())
        return (r.before, r.after, f?.points ?? 0, f.map { r.record.points[$0.category.rawValue] ?? 0 } ?? 0)
    }

    public var canTuck: Bool { grade < -3 && you.speed > 13.9 && phase != .waiting }
    /// The route choice ahead, on a free ride. A race or a group ride has one route for everyone: no choice.
    public var upcomingFork: CourseFork? {
        guard you.line < 0, !(event.mode.isRace || event.mode.keepsTogether) else { return nil }
        return lap.forks.first { $0.start > you.s && $0.start - you.s < 900 }
    }

    // MARK: Lifecycle

    func start() {
        lastTick = ProcessInfo.processInfo.systemUptime
        lastTickUptime = lastTick
        // Only a ride that starts when you do waits for its world; one on the shared clock can't.
        awaitingWorld = event.mode == .freeRide || event.mode == .ghost
        demoRide = hub.useDemo
        // The same roads the 3D view lays out for this course (`app.world(for: session.course)`).
        track = RideTrack(base: course, design: course.request.design)
        // The bike's hooks; a Wattbike that has said which gear it's in: start there. Otherwise it's told the app's (`RideCore`).
        core.start(race: isRace, onBikeTarget: { [weak self] w in self?.adoptBikeTarget(w) })
        net.onEvent = { [weak self] e in self?.handle(e) }
        voices.settings = settings
        voices.enabled = settings.voiceEnabled
        voices.volume = Float(settings.voiceVolume)
        voices.onSpeaking = { [weak self] speaking in self?.soundtrack.duck(speaking) }
        if settings.voiceEnabled, KokoroVoices.shared.state == .notDownloaded, KokoroVoices.shared.markDownloaded {
            Task { await KokoroVoices.shared.prepare() }
        }
        // Your card shows the category you've earned (a promotion since the network started included).
        net.refreshCard(profile: profile, mp: mp, kit: kit)
        if settings.music != .spotify {
            soundtrack.start(seed: UInt64(design.index) &* 977, volume: settings.music == .soundtrack ? settings.musicVolume : 0.5,
                             music: settings.music == .soundtrack)
        }
        startAt = event.waitFor == nil ? event.raceStart.timeIntervalSince1970 : nil
        // A race waiting for its riders hasn't started: into the pen (it may turn out to have started, `adoptStart`).
        let t = startAt.map { networkNow - $0 } ?? -3600
        // Just after the start is still in time (`EventSpec.joinsUntil`): off from the line at once, the clock running.
        if isRace && t < myStartDelay + EventSpec.joinsUntil {
            phase = .waiting
            placeInPen()
        } else if event.mode.keepsTogether {
            phase = t < 0 ? .waiting : .riding
            if t < 0 { placeInPen() } else if let lt = leaderTrace {
                let d = lt.at(t).distance
                you.lap = Int(d / lap.length)
                you.s = max(d.truncatingRemainder(dividingBy: lap.length) - 25, 0)
                startedMidLap = you.s > 0
            }
        } else {
            phase = isRace ? .finished : .riding
            notInRace = isRace
            if isRace { toast(tr("Race already started"), tr("Ride along, but you're not in the results"), symbol: "flag.slash", color: 0xFF8A3D) }
            if event.mode == .freeRide {
                // Start just behind a bunch on the map (people or bots), so there's a wheel to follow.
                if let skip = LaunchFlags.mpSkip {
                    you.s = skip.clamped(0, lap.length - 1)
                } else if let s = busiestSpot() {
                    you.s = max(s - 20, 0)
                    joinedBunch = true
                }
                startedMidLap = you.s > 0
            }
        }
        lapStartElapsed = 0
        updateTarget()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func shutdown() {
        loop?.cancel()
        loop = nil
        core.stop()
        net.onEvent = nil
        net.setLocal(nil)
        fillHost.stop()
        voices.enabled = false
        voices.stop()
        soundtrack.stop()
        hub.endERG()
        Task { await KokoroVoices.shared.unload() }
    }

    func end() {
        ended = true
        // Also when you've just finished (the delayed publish may not have run yet), and with your place as it stands
        // now: it only goes again if it has changed.
        if isRace {
            updateStandings()
            publishResult()
            settleResult()
        }
        noteWorlds()
    }

    /// A Worlds race (`Worlds`), as you leave it: who won it by this phone's standings (the same rules on every phone,
    /// from the signed crossings and results of riders seen in the race), kept so their card's claim to the title can be
    /// believed here; and the title, if it was you.
    ///
    /// A heat of it isn't it: the title is won in the category's race itself (docs/protocol.md section 7.4).
    private func noteWorlds() {
        guard let month = event.worlds, !event.isHeat, let cat = event.category, isRace, !standings.isEmpty,
              let champion = Worlds.champion(standings) else { return }
        let title = WorldTitle(month: month, category: cat)
        if champion.isYou {
            guard !notInRace, !demoRide, finishTime != nil, net.identity != nil else { return }
            worldTitle = title
        }
        if let key = champion.isYou ? net.identity?.publicKey.hex : champion.id, Data(hex: key)?.count == 32 {
            WorldsBook.note(title, winner: key)
        }
    }

    /// Your category's start pen, just before the line (the same spot every phone and bot works out for you).
    private func placeInPen() {
        let spot = EventSpec.penSpot(lapLength: lap.length, pen: event.pen(for: category), key: net.identity?.publicKey.hex ?? "x")
        you = LapRider()
        you.s = spot.s
        you.lap = -1
        laneTarget = spot.lane
        steady = SteadyLine(at: Float(laneTarget) * Self.laneWidth)
        laneOffset = steady.across
    }

    // MARK: Controls

    public func harder() { nudge(+settings.biasStep) }
    public func easier() { nudge(-settings.biasStep) }

    private func nudge(_ step: Double) {
        bias = (((bias + step) * 100).rounded() / 100).clamped(-0.4, 1.0)
        updateTarget()
    }

    /// The bike's own shifters (a Wattbike's) moved its target: a shift, up or down, into GEARS if you were in ERG.
    private func adoptBikeTarget(_ watts: Int) {
        guard canUseGears, let dir = VirtualGears.direction(from: targetWatts, to: watts) else { return }
        shift(dir)
    }

    // MARK: ERG or GEARS

    /// ERG or GEARS (`ResistanceMode`, kept from ride to ride). The gear shows in both. (`RideCore`.)
    public var resistanceMode: ResistanceMode { core.resistanceMode }
    public var gears: VirtualGears { core.gears }
    public var canUseGears: Bool { core.canUseGears }
    public var inGears: Bool { core.inGears }

    public func setResistance(_ m: ResistanceMode) { core.setResistance(m) }

    /// Up or down a gear (into GEARS if you were in ERG). A Wattbike is told, so its own gear stays with the app's.
    func shift(_ by: Int) { core.shift(by) }

    public func shiftUp() { shift(+1) }
    public func shiftDown() { shift(-1) }

    public func moveLane(_ dir: Int) {
        laneTarget = (laneTarget + dir).clamped(LaneDraft.lanes.lowerBound, LaneDraft.lanes.upperBound)
        lastLaneChange = elapsed
    }

    public func sprint() {
        guard phase != .waiting, !isSprinting, wbal.fraction > 0.15 else { return }
        sprintUntil = elapsed + 12
        tucked = false
    }

    public func toggleTuck() {
        if tucked { tucked = false } else if canTuck { tucked = true; sprintUntil = nil }
    }

    public func choose(_ f: CourseFork, alternative: Bool) {
        forkChoice[f.id] = alternative
        if alternative { you.alt.insert(f.id) } else { you.alt.remove(f.id) }
    }

    public func usePowerUp() {
        guard let p = powerUp else { return }
        powerUp = nil
        activePowerUp = (p, elapsed + 20)
        powerUpsUsed += 1
        lapCleanSoFar = false
        toast(p.title, p.blurb, symbol: p.symbol, color: 0xFFE45E)
    }

    public func thumbsUp(_ riderID: String) {
        guard let r = riders.first(where: { $0.id == riderID }) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let t = thumbsSent[riderID], now - t < 120 {
            toast(tr("Thumbs up already sent"), tr("One every two minutes per rider", comment: "Riding with others: you can send each rider one thumbs up every two minutes."), symbol: "hand.thumbsup", color: 0x8A8F9C)
            return
        }
        thumbsSent[riderID] = now
        if let key = r.key { net.sendThumbs(to: key, race: race64) }
        mpState.thumbsGiven += 1
        onProfileChange?(mpState)
        toast(tr("👍 to \(r.name)", comment: "Riding with others: you sent a thumbs up. %@ is the rider's name."), nil, symbol: "hand.thumbsup.fill", color: 0x3DFF9A)
    }

    // MARK: Tick

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let wall = now - lastTick
        guard wall >= 0.03 else { return }
        lastTick = now
        lastTickUptime = now
        let dt = min(wall, 2.0)
        let fresh = hub.isFresh
        if hub.useDemo { demoRide = true }
        var p = fresh ? hub.power : 0
        if LaunchFlags.mpAutopilot, demoRide, phase == .racing { p = autopilotPower() }
        cadence = fresh ? hub.cadence : 0
        heartRate = hub.heartRate
        power3.append((now, p))
        power3.removeAll { now - $0.0 > 3 }
        power3s = power3.map(\.1).reduce(0, +) / Double(max(power3.count, 1))
        raceTime = startAt.map { networkNow - $0 } ?? -3600

        if net.isRunning && !netWasRunning && !outOfRace {
            // The node stopped while the app was in the background, dropping anything published meanwhile.
            for c in myCrossings { net.publish(c) }
            if let r = sentResult { net.publish(r) }
        }
        netWasRunning = net.isRunning
        refreshRiders(now)
        if event.mode == .freeRide, !joinedBunch, elapsed < 20, LaunchFlags.mpSkip == nil, let s = busiestSpot() {
            // The network was still finding riders when the ride began: join the bunch now, early on.
            joinedBunch = true
            you.line = -1
            you.s = max(s - 20, 0)
            lapStartElapsed = elapsed
            lapTrace = [0]
            startedMidLap = you.s > 0
        }
        advancePhase()
        if awaitingWorld {
            braking = false
            idleSince = nil
        } else if !isRace || phase != .racing {
            // Auto-pause outside races.
            if p < 5 && cadence < 5 && phase != .waiting {
                if idleSince == nil { idleSince = now }
                // Stopped pedalling for 3 s: brake to a stop, then a foot down at the roadside until you pedal again.
                // Downhill you freewheel instead (`RideEngine.brakesWhenIdle`).
                if let s = idleSince, !isPaused, RideEngine.brakesWhenIdle(idleFor: now - s, grade: grade, speed: you.speed) {
                    braking = you.speed > 0.3
                    if !braking { isPaused = true }
                }
            } else {
                idleSince = nil
                braking = false
                if isPaused && !heldByRider && p > 15 { isPaused = false }
            }
        } else {
            braking = false
        }

        if phase != .waiting && !awaitingWorld && !(isPaused && (!isRace || heldByRider)) {
            move(dt, power: p)
            accumulate(dt, power: p)
        } else {
            you.speed = 0
        }
        if event.mode == .groupWorkout, phase == .riding {
            if gantryMarks == nil { gantryMarks = WorkoutGantry.marks(groupWorkout: event) }
            gantryShown = gantry.update(gantryMarks ?? [], clock: raceTime, distance: you.distance)
        }
        wbal.update(power: p, dt: dt)
        updateTarget()
        soundtrack.update(intensity: musicIntensity, cadence: settings.tempoFollowsCadence ? cadence : nil)
        soundtrack.crowd(crowdLevel)
        if now - lastStandings > 0.5 {
            lastStandings = now
            updateStandings()
        }
        logSecond()
        coach(dt)
        if now - lastRecordShare > 60 {
            lastRecordShare = now
            net.shareRecords(map: wireName)
        }
        sendState()
        assignSlots()
        // A calendar race the servers haven't filled: this device fills its share (`FillHost`).
        if isRace {
            fillHost.update(event: event, inPen: phase == .waiting && !notInRace, allowed: mp.hostsBots, net: net) { [self] in
                guard let id = net.identity, let card = net.card(profile: profile, mp: mp, kit: kit), var st = lastSent else { return nil }
                // Your own device's bots race you on the demo bike too, though nobody else sees you in the race.
                if !notInRace { st.race = race64 }
                return (id.publicKey, card, st)
            }
        }
    }

    @ObservationIgnored private let fillHost = FillHost()

    /// `-bikar-mp-autopilot` (testing and screenshots): the demo bike races like a person following wheels.
    private func autopilotPower() -> Double {
        let ftp = profile.ftp, mass = profile.systemMass
        let g = you.grade(lap)
        var w = ftp * (g > 0 ? 0.9 + min(g, 8) * 0.02 : 0.85)
        let mine = you.progress(lap)
        if let a = riders.filter({ $0.race == race64 && !$0.flags.contains(.finished) && $0.progress > mine + 1 && $0.progress - mine < 45 })
            .min(by: { $0.progress < $1.progress }) {
            let gap = a.progress - mine
            let v = max(a.speed + ((gap - 2.5) * 0.18).clamped(-0.8, 1.6), 1)
            let steady = Physics.resistance(v: v, grade: g, mass: mass, drag: 1 - draftSaving) * v / Physics.drivetrain
            let accel = mass * max(v - you.speed, 0) * 0.7 * max(you.speed, 3) / Physics.drivetrain
            w = min(max(steady + accel, ftp * 0.45), ftp * (wbal.fraction > 0.2 ? 1.35 : 1.02))
        }
        if raceTime < 20 { w = max(w, ftp * 1.15) }
        if let total = raceDistance, total - mine < 250 { w = ftp * 1.9 }
        return w
    }

    // MARK: Rivals, the race story and bots' lines

    /// What this device saw each second of the race, for the story after it (`RaceStory`).
    @ObservationIgnored private(set) var raceLog = RaceLog()
    @ObservationIgnored private var lastLogged = -1.0
    /// Your rivals (`RaceRivals.pick`), by rival id, and the cast member of every rider seen (for riders who left).
    @ObservationIgnored private lazy var rivalPicks = Set(RaceRivals.pick(RacingBook.rivals))
    @ObservationIgnored private var castByID: [String: String] = [:]
    @ObservationIgnored private var chatter: [String: (look: BotLook.State?, gap: Double, at: Double)] = [:]
    @ObservationIgnored private var lastChat = -1e9
    @ObservationIgnored let voices = VoiceBox()
    @ObservationIgnored private let coachVoice = CoachVoice()
    /// The practice race's lessons already given.
    @ObservationIgnored private var taught: Set<String> = []
    @ObservationIgnored private var draftingFor = 0.0

    /// A practice race: the coach explains each part of a race as it happens (once each).
    private func coach(_ dt: Double) {
        guard event.isPractice else { return }
        func teach(_ id: String, _ title: String, _ text: String.LocalizationValue, symbol: String) {
            guard !taught.contains(id) else { return }
            taught.insert(id)
            toast(title, tr(text), symbol: symbol, color: 0xFFE45E)
            // The coach's voice is English for now: it says the English, whatever language the screen is in.
            let english = String(localized: LocalizedStringResource(text, locale: Locale(identifier: "en"), bundle: .main))
            if settings.voiceEnabled { coachVoice.say(english, volume: Float(settings.voiceVolume)) }
        }
        switch phase {
        case .waiting:
            teach("pen", tr("Practice race", comment: "Practice race: the coach's first note, in the pen before the start."), "Bots only, nothing to lose. Races start fast: pedal hard when the clock hits zero.", symbol: "graduationcap.fill")
        case .racing:
            if raceTime > 3 { teach("go", tr("Go!", comment: "Practice race: the coach's note at the start."), "Everyone sprints off the line. Get up to speed, then find a wheel.", symbol: "flag.fill") }
            draftingFor = draftSaving > 0.1 ? draftingFor + dt : 0
            if draftingFor > 5 {
                teach("draft", tr("That's the draft", comment: "Practice race: the coach's note when you ride in another rider's slipstream."), "Right behind a rider you need about a quarter less power. Ease off until you just hold the wheel.", symbol: "wind")
            }
            if let g = raceLog.seconds.last?.gapAhead, g > 2, raceTime > 40 {
                teach("gap", tr("A gap's opening", comment: "Practice race: the coach's note when the rider ahead gets away from you."), "Close it now: a short effort to get back on saves a long chase alone.", symbol: "arrow.left.and.right")
            }
            if let a = riders.first(where: { $0.race == race64 && $0.look == .attacking && abs($0.gap) < 120 }), raceTime > 40 {
                teach("attack", tr("\(a.name) has attacked", comment: "Practice race: the coach's note. %@ is a rider's name."), "Follow if you have the matches, or let them go and let the others chase.", symbol: "bolt.fill")
            }
            if wbal.fraction < 0.3 {
                teach("matches", tr("Matches running low", comment: "Practice race: the coach's note. Matches are your reserve for hard efforts."), "Your reserve for hard efforts is nearly gone. Sit in and it refills.", symbol: "flame.fill")
            }
            if let total = raceDistance {
                let left = total - you.progress(lap)
                if left < 1000 { teach("1k", tr("One kilometre to go"), "Stay on a wheel near the front and save everything for the sprint.", symbol: "flag.checkered") }
                if left < 250 { teach("sprint", tr("Sprint now!"), inGears ? "Shift up, stand up and give it everything to the line." : "Tap SPRINT and give it everything to the line.", symbol: "bolt.circle.fill") }
            }
        case .finished:
            teach("done", tr("That's racing", comment: "Practice race: the coach's last note, at the finish."), "Your race story is on the results. Next: a real race on the calendar, against people and bots.", symbol: "trophy.fill")
        case .riding:
            break
        }
    }

    /// The rival id of a rider (its cast member for a bot, its key for a person).
    func rivalID(_ r: Rider) -> String { RaceRivals.id(cast: r.botCast, key: r.id) }
    /// One of your rivals: someone you keep meeting with a close record.
    public func isRival(_ r: Rider) -> Bool { rivalPicks.contains(rivalID(r)) }
    /// Your record against a rider, if you've raced them before.
    func record(against r: Rider) -> HeadToHead? { RacingBook.rivals[rivalID(r)] }
    /// "You lead Mara Bot 3–2".
    public func rivalLine(_ r: Rider) -> String? { record(against: r).map { RaceRivals.line($0, name: r.name) } }

    /// The race told back to you, once you've finished.
    public var story: RaceStory.Telling? {
        guard isRace, finishTime != nil || eliminatedOnLap != nil else { return nil }
        return RaceStory.tell(raceLog, standings: standings, me: myStandingID)
    }

    /// Your rivals in this race's results, with your record against each as it will be once this ride is saved.
    public var rivalsInResults: [(name: String, line: String)] {
        guard isRace, finishTime != nil else { return [] }
        let now = RaceRivals.outcomes(standings, me: myStandingID) { self.castByID[$0] }
        return standings.compactMap { row -> (String, String)? in
            let id = RaceRivals.id(cast: castByID[row.id], key: row.id)
            guard rivalPicks.contains(id), let beat = now[id] else { return nil }
            var h = RacingBook.rivals[id] ?? HeadToHead()
            if beat { h.wins += 1 } else { h.losses += 1 }
            return (row.name, RaceRivals.line(h, name: row.name))
        }
    }

    private func logSecond() {
        guard isRace, phase == .racing, raceTime - lastLogged >= 1 else { return }
        lastLogged = raceTime
        let mine = you.progress(lap)
        var field = riders.filter { $0.race == race64 && $0.onNetwork && !$0.flags.contains(.inPen) && !$0.flags.contains(.finished) }
            .map { RaceRead.Rider(key: $0.key ?? Data($0.id.utf8), progress: $0.progress, speed: $0.speed) }
        let meKey = net.identity?.publicKey ?? Data("you".utf8)
        field.append(RaceRead.Rider(key: meKey, progress: mine, speed: you.speed))
        let groups = RaceRead.groups(field)
        guard let gi = groups.firstIndex(where: { $0.contains(meKey) }) else { return }
        let g = groups[gi]
        let close = g.riders.contains { $0.key != meKey && $0.progress > mine && $0.progress - mine < 8 }
        let behind = g.riders.contains { $0.key != meKey && $0.progress < mine && mine - $0.progress < 10 }
        let ahead = gi > 0 ? RaceRead.seconds(groups[gi - 1].back - mine, at: max(you.speed, 5)) : nil
        raceLog.add(RaceLog.Second(t: raceTime, at: mine, matches: wbal.fraction, drafting: draftSaving > 0.05, front: !close && behind,
                                   group: g.count, lead: groups[0].count, gapAhead: ahead))
    }

    /// Bots near you say something now and then, in character: when they attack, crack, pass you or are passed.
    /// Each phone makes its own lines from what it sees (nothing extra goes over the network), shown in the chat and,
    /// with voices on, said in the bot's own voice.
    private func botChatter(_ list: [Rider]) {
        let now = ProcessInfo.processInfo.systemUptime
        let spacing: Double = switch settings.chat {
        case .quiet: 90
        case .normal: 40
        case .chatty: 18
        }
        for r in list where r.isBot {
            let look = r.look
            defer { chatter[r.id] = (look, r.gap, chatter[r.id]?.at ?? -1e9) }
            guard let before = chatter[r.id], abs(r.gap) < 150, phase != .waiting else { continue }
            var event: BanterEvent?
            if look == .attacking, before.look != .attacking, abs(r.gap) < 120 { event = .attack }
            else if look == .cracked, before.look != .cracked { event = .cracked }
            else if before.gap < 0, r.gap > 0, r.gap < 25 { event = .passedYou }
            else if before.gap > 0, r.gap < 0, r.gap > -25 { event = .youPassed }
            guard let e = event, now - lastChat > spacing, now - before.at > 120, let m = r.cast else { continue }
            let lines = BanterLines.lines(m.personality, e).filter { !$0.contains("{") || $0.contains("{user}") && !$0.replacingOccurrences(of: "{user}", with: "").contains("{") }
            guard var line = lines.randomElement() else { continue }
            line = line.replacingOccurrences(of: "{user}", with: NameRules.tidy(mp.name).isEmpty ? "you" : NameRules.tidy(mp.name))
            lastChat = now
            chatter[r.id] = (look, r.gap, now)
            toast(r.name, line, symbol: "bubble.left.fill", color: r.jersey)
            if settings.voiceEnabled { voices.speak(line, as: m.voice) }
            return
        }
    }
    @ObservationIgnored private(set) var lastSent: RiderState?
    /// Fill bots this device is running for this race.
    public var hostingBots: Int { fillHost.running }

    private func advancePhase() {
        switch phase {
        case .waiting:
            if startAt == nil { checkPen() }
            let t = raceTime - myStartDelay
            // One notice at a time: joining late, or after a hitch, skips those already past.
            let passed = [10, 5, 3, 2, 1].filter { t > -Double($0) && !countdownSaid.contains($0) }
            countdownSaid.formUnion(passed)
            if t < 0, let k = passed.last, k == 10 || k <= 3 { toast(Format.integer(k), nil, symbol: "timer", color: 0xFFE45E) }
            if t >= 0 {
                you = LapRider()
                you.alt = Set(forkChoice.filter(\.value).map(\.key))
                phase = isRace ? .racing : .riding
                lapStartElapsed = elapsed
                lapTrace = [0]
                lapCleanSoFar = true
                toast(isRace ? tr("GO!", comment: "Riding with others: the race has started. Very short.") : tr("Rolling out", comment: "Riding with others: a group ride has started. Short."), event.subtitle, symbol: "flag.fill", color: 0x3DFF9A)
            }
        case .racing:
            if let out = standings.first(where: { $0.isYou })?.eliminatedOnLap, eliminatedOnLap == nil {
                eliminatedOnLap = out
                phase = .finished
                toast(tr("Eliminated", comment: "An elimination race: you're out. Short."), tr("Out on lap \(out). Keep riding — you're still on the road.", comment: "An elimination race: %lld is the lap you went out on."), symbol: "xmark.circle.fill", color: 0xFF2E4D)
                publishResult()
            }
        case .riding:
            if event.mode.keepsTogether && event.minutes > 0 && raceTime > Double(event.minutes * 60) {
                phase = .finished
                toast(tr("Ride complete"), tr("Thanks for riding together"), symbol: "checkmark.seal.fill", color: 0x3DFF9A)
            }
        case .finished:
            break
        }
    }

    /// Moves you along the lap with the trainer's measured power, with drafting, tuck, power-ups and (in a
    /// group ride) the band that keeps everyone near the leader.
    private func move(_ dt: Double, power: Double) {
        grade = you.grade(lap)
        let heading = lap.heading(at: you.lapPosition(lap))
        crosswind = lap.crosswind(at: you.lapPosition(lap), heading: heading)
        // Across the road: the lane you steered to, or (if you follow wheels and haven't just steered) the wheel ahead,
        // on its sheltered side in a crosswind. Either way the bunch (`BunchLayout`) moves you to the nearest free
        // spot: out to the side in good time to pass a slower rider, alongside in a bunch, never through anyone.
        // Everyone else is where their own phone puts them. You hold your line while there's room on it (`SteadyLine`).
        let steered = elapsed - lastLaneChange <= 4
        let follow = mpState.followWheel && !steered
        var bunch = [BunchLayout.Rider(along: you.s, across: laneOffset, wants: Float(laneTarget) * Self.laneWidth, speed: you.speed,
                                       follows: follow, holding: steady.goal)]
        if phase != .waiting {
            for r in riders where r.line == you.line && abs(r.gap) < 40 {
                bunch.append(BunchLayout.Rider(along: you.s + r.gap, across: r.across, wants: r.across, speed: r.speed, fixed: true))
            }
        }
        let shelter = Float(LaneDraft.pocket(lane: 0, crosswind: crosswind)) * 0.5
        let half = Float(LaneDraft.lanes.upperBound) * Self.laneWidth + 0.4
        if phase != .waiting {
            steady.ride(to: BunchLayout.plan(bunch, half: half, shelter: shelter)[0], speed: you.speed, now: steered, dt: dt)
            laneOffset = steady.across
        }
        let myLane = Int((laneOffset / Self.laneWidth).rounded())

        var mass = profile.systemMass, dragMul = 1.0, boost = 1.0, draftBoost = 1.0
        if let a = activePowerUp {
            if elapsed > a.until { activePowerUp = nil } else {
                switch a.kind {
                case .feather: mass = max(mass - 15, 40)
                case .aero: dragMul = 0.75
                case .slipstream: draftBoost = 2
                case .nitro: boost = 1.12
                }
            }
        }
        if tucked {
            if canTuck { dragMul *= 0.88 } else { tucked = false }
        }
        var draft = 1.0
        if event.mode.drafting && phase != .waiting {
            let others = riders.filter { draftable($0) && $0.line == you.line }.map { (s: $0.s, lane: $0.lane) }
            draft = LaneDraft.drag(s: you.s, lane: myLane, others: others, crosswind: crosswind, lapLength: you.line < 0 ? lap.length : nil)
            draft = 1 - (1 - draft) * draftBoost
        }
        draftSaving = 1 - draft
        var band = 1.0
        if event.mode.keepsTogether, phase == .riding, let lt = leaderTrace {
            let leader = lt.at(raceTime).distance
            let gap = you.progress(lap) - leader
            if gap > 50 { band = max(0.7, 1 - (gap - 50) / 200) } else if gap < -50 { band = min(1.6, 1 + (-gap - 50) / 150) }
        }
        let beforeMain = you.lapPosition(lap)
        let beforeLap = you.lap
        let beforeLine = you.line
        let beforeElev = lap.course.elevation(at: beforeMain)
        if braking { you.speed = max(you.speed - 3.5 * dt, 0) }
        let lapped = you.step(lap, power: power * boost, mass: mass, dt: dt, drag: draft * dragMul, speedScale: band)
        elapsed += dt
        let afterMain = you.lapPosition(lap)
        let rise = lap.course.elevation(at: afterMain) - beforeElev
        if rise > 0 && rise < 5 { ascent += rise }
        if beforeLine < 0 && you.line >= 0 {
            forksTakenAlt += 1
            lapCleanSoFar = false
            if let f = lap.forks.first(where: { $0.id == you.line }) {
                // Made-up branches are "HILLS" and "FLATS"; on real maps a branch is a road with a name.
                let taking = f.altTitle == "HILLS" ? tr("Taking the hills", comment: "A fork in the road: you took the hilly way. Short.")
                    : f.altTitle == "FLATS" ? tr("Taking the flats", comment: "A fork in the road: you took the flat way. Short.")
                    : tr("Taking \(f.altTitle.capitalized)", comment: "A fork in the road: you took this road. %@ is the road's name. Short.")
                toast(taking, nil, symbol: "arrow.triangle.branch", color: 0xFFE45E)
            }
        }
        traceLap(afterMain)
        crossings(fromMain: beforeMain, toMain: afterMain, lapped: lapped, lapBefore: beforeLap)
        gates(fromMain: beforeMain, toMain: afterMain, lapped: lapped)
    }

    private func draftable(_ r: Rider) -> Bool {
        if r.kind == .ghost { return false }
        if r.kind == .leader { return true }
        // People and bots alike: in a race, only the riders in it.
        if isRace && phase == .racing { return r.race == race64 }
        return true
    }

    /// The main-road spot on this map with the most riders round it (within 150 m), from what the network sees.
    private func busiestSpot() -> Double? {
        let mapIndex = wireMap, ownRace = onAddedMap
        let spots = net.liveSnapshot().peers.compactMap { p -> Double? in
            guard p.card?.role == .rider, let st = p.state, st.map == mapIndex, !ownRace || st.race == race64, st.line < 0, p.stateAge < 6,
                  !st.flags.contains(.inPen), !st.flags.contains(.paused) else { return nil }
            return Double(st.s)
        }
        func near(_ s: Double) -> Int {
            spots.filter { o in
                let d = abs(o - s).truncatingRemainder(dividingBy: lap.length)
                return min(d, lap.length - d) < 150
            }.count
        }
        return spots.max { near($0) < near($1) }
    }

    private func wheelAhead() -> Rider? {
        riders.filter { draftable($0) && $0.line == you.line && $0.gap > 1 && $0.gap < 25 }.min { $0.gap < $1.gap }
    }

    /// Records the time at every 10 m of a lap, for your ghost.
    private func traceLap(_ main: Double) {
        let t = elapsed - lapStartElapsed
        while Double(lapTrace.count) * 10 <= main && lapTrace.count < 20_000 { lapTrace.append(t) }
    }

    private func crossings(fromMain a: Double, toMain b: Double, lapped: Bool, lapBefore: Int) {
        guard phase == .racing || phase == .riding || phase == .finished else { return }
        if lapped {
            let lapTime = elapsed - lapStartElapsed
            if lapBefore >= 0 {
                if !startedMidLap { lapTimes.append(lapTime) }
                finishLap(startedMidLap ? nil : lapTime)
            }
            startedMidLap = false
            lapStartElapsed = elapsed
            lapTrace = [0]
            lapCleanSoFar = activePowerUp == nil
            you.alt = Set(forkChoice.filter(\.value).map(\.key))
            if phase == .racing {
                record(CrossingMsg(race: race64, kind: .lap, index: you.lap, lap: you.lap, time: raceTime))
            }
        }
        guard phase == .racing else { return }
        // Sprint banners and summits (main road only), worked out the same way the bots do it.
        for c in LapBanners.crossed(lap, from: a, to: b, lapped: lapped, onMainRoad: you.line < 0, lapNow: you.lap) {
            record(CrossingMsg(race: race64, kind: c.segment.kind == .kom ? .kom : .sprint, index: c.segment.id, lap: c.lap, time: raceTime))
        }
        if let total = raceDistance, finishTime == nil, you.progress(lap) >= total {
            finishTime = raceTime
            record(CrossingMsg(race: race64, kind: .finish, index: 0, lap: you.lap, time: raceTime))
            phase = .finished
            updateStandings()
            let pos = standings.first { $0.isYou }?.position ?? 0
            toast(pos == 1 ? tr("YOU WIN!") : tr("Finished \(Format.ordinal(pos))", comment: "Riding with others: your place at the finish. %@ is an ordinal: 2nd, 3rd."), Format.clock(raceTime), symbol: "flag.checkered", color: pos <= 3 ? 0xFFE45E : 0x22E4FF)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.publishResult()
                self?.updateStandings()
            }
        }
    }

    /// A lap line crossed: `lapTime` is nil if the lap was joined part way round, which is no lap to time or record.
    private func finishLap(_ lapTime: Double?) {
        toast(tr("Lap \(you.lap)", comment: "A lap done: %lld is the lap's number. Short."), lapTime.map { Format.clock($0) }, symbol: "arrow.clockwise", color: 0x22E4FF)
        guard let lapTime, lapTime > 30, lapCleanSoFar, !event.mode.keepsTogether, !demoRide, let id = net.identity else { return }
        let msg = LapMsg(map: wireName, lapTime: lapTime, at: Date().timeIntervalSince1970, name: NameRules.tidy(mp.name), flag: mp.flag,
                         category: category.rawValue, avgPower: Int(stats.avgPower.rounded()))
        // A best lap comes back as the ledger record that was gossiped: that's the one kept.
        let raw = net.publishLap(msg) ?? PeerNode.signed(msg, map: wireMap, identity: id)
        net.noteRecord(key: id.publicKey.hex, msg, raw: raw)
        if Self.loadGhost(design.id).map({ lapTime < $0.duration }) ?? true, lapTrace.count > 10 {
            Self.saveGhost(design.id, ScriptedTrace(times: lapTrace))
            toast(tr("New best lap"), tr("Your ghost will ride it", comment: "Your fastest lap is recorded as a ghost rider you can race."), symbol: "figure.outdoor.cycle", color: 0xFF4FD8)
        }
    }

    private func gates(fromMain a: Double, toMain b: Double, lapped: Bool) {
        guard event.mode.powerUps, phase != .waiting, powerUp == nil, activePowerUp == nil else { return }
        let spacing = 2400.0
        let first = spacing / 2
        var g = first
        var i = 0
        while g < lap.length - 200 {
            let hit = lapped ? (a < g || b >= g) : (a < g && b >= g)
            if hit, !gatesTaken.contains(you.lap * 100 + i) {
                gatesTaken.insert(you.lap * 100 + i)
                let seed = "\(race64)|\(net.identity?.publicKey.hex ?? "")|\(you.lap)|\(i)".hashValueStable
                let p = PowerUp.allCases[seed % PowerUp.allCases.count]
                powerUp = p
                toast(tr("Power-up: \(p.title)", comment: "You picked up a power-up. %@ is its name."), tr("Tap to use it"), symbol: p.symbol, color: 0xFFE45E)
            }
            g += spacing
            i += 1
        }
    }

    private func record(_ c: CrossingMsg) {
        myCrossings.append(c)
        if !outOfRace { net.publish(c) }
    }

    /// Your result, to the network and your tallies: when you finish (or stop), and again whenever your place or points
    /// have changed since. In a points race or a crit a rider still out there can pass you, and in any race a crossing can
    /// arrive late; the newest result is the one that counts, here, on other phones and in the ledger.
    private func publishResult() {
        guard isRace, !notInRace else { return }
        let first = !resultSent
        resultSent = true
        // A demo-bike ride isn't a real result: nothing to the network, nothing to your tallies.
        guard !demoRide else { return }
        let me = standings.first { $0.isYou }
        let place = finishTime != nil ? me?.position : nil
        let r: ResultMsg
        if let sent = sentResult {
            guard let me, sent.place != place || sent.points != me.points else { return }
            var again = sent
            again.place = place
            again.points = me.points
            r = again
        } else {
            guard first else { return }
            r = ResultMsg(race: race64, map: wireName, mode: event.mode.wireName, name: NameRules.tidy(mp.name), flag: mp.flag,
                          category: category.rawValue, time: finishTime, laps: you.lap, place: place, points: me?.points ?? 0,
                          avgPower: Int(stats.avgPower.rounded()), best20: Int(powerBests[1200] ?? 0), best5: Int(powerBests[300] ?? 0),
                          series: event.series, ageBand: myAgeBand?.rawValue, gender: nil)
            mpState.races += 1
        }
        net.publish(r)
        if let key = net.identity?.publicKey.hex { net.noteSeries(r, key: key) }
        // The tallies move by the difference, so a place that changes counts once.
        func more(_ worth: (Int) -> Int) -> Int { (r.place.map(worth) ?? 0) - (sentResult?.place.map(worth) ?? 0) }
        mpState.wins += more { $0 == 1 ? 1 : 0 }
        mpState.podiums += more { $0 <= 3 ? 1 : 0 }
        if let s = event.series, r.place != nil { mpState.seriesPoints[s, default: 0] += more { max(0, 26 - $0) } }
        sentResult = r
        resultSentAt = ProcessInfo.processInfo.systemUptime
        if first, event.worlds != nil, !event.isHeat, finishTime != nil, Worlds.champion(standings)?.isYou == true {
            toast(tr("World champion!"), tr("The neon jersey is yours until the next Worlds", comment: "You won the world championship race (the Worlds); the champion wears a neon jersey."), symbol: "globe.europe.africa.fill", color: 0xFFE45E)
        }
        onProfileChange?(mpState)
    }

    /// After you've finished, each time the standings are worked out: your category points as your place now has them,
    /// and your result again if it has changed.
    private func settleResult() {
        guard sentResult != nil, let done = finishTime else { return }
        if ProcessInfo.processInfo.systemUptime - resultSentAt >= Self.resultSpacing { publishResult() }
        // Category points: your place in your category's race (or the one you raced up into), against everyone in
        // it, bots included. They're added to your progress when you save the ride.
        // Bots this device ran don't count (it could have made them ride soft): place and field without them.
        guard event.scoresCategoryPoints, let raced = event.category,
              let p = RaceRankings.pointsPlace(of: myStandingID, in: standings, ownHost: net.identity?.shortID) else { return }
        let f = ProgressStore.CategoryRaceFacts(category: category, raced: raced, place: p.place, field: p.field)
        if f != categoryFinish { categoryFinish = f }
        // Said once: in a race on points, when nobody still racing can change it, or after a minute.
        let decided = !event.mode.scoresPoints || raceTime - done > 60 || !riders.contains {
            $0.race == race64 && $0.onNetwork && !$0.flags.contains(.finished) && !$0.flags.contains(.inPen)
        }
        guard decided, !saidCategoryPoints else { return }
        saidCategoryPoints = true
        if f.points > 0 {
            toast(tr("+\(f.points) category points", comment: "After a race: points towards moving up a racing category. %lld is the points."),
                  tr("Cat \(category.rawValue) · \(f.points) for P\(p.place) of \(p.field)", comment: "After a race: %@ is the category letter, then the points, your place (P3 is third) and how many raced."),
                  symbol: "chevron.up.2", color: 0x3DFF9A)
        }
    }

    // MARK: Target power

    private var baselinePct: Double {
        if event.mode == .groupWorkout, phase == .riding, let pct = event.workoutPct(at: raceTime) { return pct }
        return CourseGenerator.pctForGrade(grade)
    }

    private func updateTarget() {
        var w: Double
        switch phase {
        case .waiting:
            w = profile.ftp * 0.5
        case .finished:
            w = profile.ftp * (0.55 + bias * 0.5)
        case .racing where inGears, .riding where inGears:
            // GEARS: what this gear at this cadence takes on this road, in the draft if you're in it (tucked, nothing).
            w = gears.target(cadence: cadence, grade: grade, mass: profile.systemMass, drag: max(1 - draftSaving, 0.4))
            if tucked { w = 20 }
        case .racing, .riding:
            w = profile.ftp * baselinePct * (1 + bias)
            if sitIn, draftSaving > 0.08, let ahead = wheelAhead(), ahead.gap < 6 {
                let hold = Physics.resistance(v: max(ahead.speed, 1), grade: grade, mass: profile.systemMass, drag: 1 - draftSaving)
                    * max(ahead.speed, 1) / Physics.drivetrain
                w = min(w, max(hold * 1.02, profile.ftp * 0.55))
            }
            if tucked { w = 20 }
            if isSprinting { w = profile.ftp * 2 }
            if wbal.fraction < 0.03 || (wbal.fraction < 0.3 && w > profile.ftp && !isSprinting && emptied) {
                emptied = true
                w = min(w, profile.ftp)
            }
            if wbal.fraction >= 0.3 { emptied = false }
        }
        targetWatts = max(Int(w.rounded()), 30)
        // GEARS on a Wattbike rides its own gears (`TrainerHub.hasOwnGears`); any other trainer, Bikar's, as a target.
        if inGears { core.sendGears(grade: grade, target: targetWatts) } else { hub.setTarget(targetWatts) }
    }

    @ObservationIgnored private var emptied = false

    /// The real street you're on, on maps that know their streets (London).
    public var roadName: String? { lap.roadName(at: you.s) }

    /// The pause button: your rider stops at the roadside until you resume. The ride goes on for everyone else
    /// (a race keeps its clock).
    public func pause() {
        heldByRider = true
        isPaused = true
    }

    public func resume() {
        heldByRider = false
        isPaused = false
        idleSince = nil
    }

    /// The world is on screen: a free ride or a ghost ride starts now (`awaitingWorld`).
    public func worldReady() {
        guard awaitingWorld else { return }
        awaitingWorld = false
        startedAt = Date()
        idleSince = nil
    }

    private var musicIntensity: Double {
        if isPaused { return 0.1 }
        if phase == .waiting { return 0.3 }
        let pct = Double(targetWatts) / max(profile.ftp, 1)
        var i = interpolate(pct, [(0.5, 0.3), (0.62, 0.42), (0.72, 0.55), (0.85, 0.66), (0.95, 0.8), (1.05, 0.9), (1.2, 1.0)])
        if let total = raceDistance, total - you.progress(lap) < 800, phase == .racing { i = max(i, 0.95) }
        return i
    }

    // MARK: Others

    /// Others as shown: carried on at their speed from one tick to the next and eased onto where the network says
    /// they are, not snapped there. A packet held up on the Wi-Fi arrives looking fresh but metres stale (3 m at 36
    /// km/h for 0.3 s), and snapping to each one would make the bunch lurch back and forth. Far off (a rider joining, a
    /// different road), they're put straight there.
    @ObservationIgnored private var shownAt: [String: (line: Int, s: Double, at: Double)] = [:]

    // MARK: Network log

    /// `-bikar-netlog`: how other riders' states really arrive, every 10 s, for working out a choppy bunch. For each
    /// (bots with their host): how often a new state came, how late it was (from its stamp: send to arrival), and
    /// how often what the network said was 3 m or more from where the rider was being shown.
    static let netLog = ProcessInfo.processInfo.arguments.contains("-bikar-netlog")

    private struct NetStat {
        var name: String
        var host: String
        var lastArrivedAge = Double.infinity
        var lastArrival: Double?
        var gaps: [Double] = []
        var late: [Double] = []
        var unstamped = 0
        var corrections: [Double] = []
    }

    @ObservationIgnored private var netStats: [String: NetStat] = [:]
    @ObservationIgnored private var netLogAt: Double = 0

    private func netLogNote(_ id: String, name: String, bot: Bool, host: String?, arrivedAge: Double, stampedAge: Double?, now: Double) {
        var s = netStats[id] ?? NetStat(name: name, host: bot ? "bot, hosted by \(host ?? "?")" : "rider")
        // A new state since the last tick: its time since arrival has started again.
        if arrivedAge < s.lastArrivedAge {
            let arrival = now - arrivedAge
            if let last = s.lastArrival { s.gaps.append(arrival - last) }
            s.lastArrival = arrival
            if let st = stampedAge { s.late.append(max(st - arrivedAge, 0)) } else { s.unstamped += 1 }
        }
        s.lastArrivedAge = arrivedAge
        netStats[id] = s
        if now - netLogAt >= 10 {
            netLogAt = now
            printNetLog()
        }
    }

    private func printNetLog() {
        func q(_ a: [Double], _ p: Double) -> Double {
            guard !a.isEmpty else { return 0 }
            let s = a.sorted()
            return s[min(s.count - 1, Int((Double(s.count - 1) * p).rounded()))]
        }
        func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        for id in netStats.keys.sorted(by: { netStats[$0]!.name < netStats[$1]!.name }) {
            guard var s = netStats[id], !s.gaps.isEmpty else { continue }
            let late = s.late.isEmpty ? "no stamps (an older version)"
                : String(format: "late by %.2f s (p95 %.2f, max %.2f)", mean(s.late), q(s.late, 0.95), s.late.max() ?? 0)
            print(String(format: "[net] %@ (%@): %d updates, every %.2f s (p95 %.2f, max %.2f) · %@ · %d corrections over 3 m (max %.1f m)",
                         s.name, s.host, s.gaps.count, mean(s.gaps), q(s.gaps, 0.95), s.gaps.max() ?? 0, late,
                         s.corrections.count, s.corrections.max() ?? 0))
            s.gaps.removeAll(); s.late.removeAll(); s.corrections.removeAll(); s.unstamped = 0
            netStats[id] = s
        }
    }

    private func shownS(_ id: String, line: Int, target: Double, speed: Double, now: Double) -> Double {
        guard let prev = shownAt[id], prev.line == line else {
            shownAt[id] = (line, target, now)
            return target
        }
        let dt = min(max(now - prev.at, 0), 0.5)
        let length = lap.length
        var s = prev.s + speed * dt
        var err = target - s
        // Round the lap's main road, the line is no gap: the error the short way round.
        if line < 0, length > 0 {
            if err > length / 2 { err -= length } else if err < -length / 2 { err += length }
        }
        if Self.netLog, abs(err) > 3 { netStats[id]?.corrections.append(abs(err)) }
        if abs(err) > 15 {
            s = target
        } else {
            s += err * (1 - exp(-dt / 0.5))
        }
        if line < 0, length > 0 {
            s = s.truncatingRemainder(dividingBy: length)
            if s < 0 { s += length }
        }
        shownAt[id] = (line, s, now)
        return s
    }

    private func refreshRiders(_ now: Double) {
        let snap = net.liveSnapshot()
        readClock(snap, at: now)
        let netNowHere = networkNow
        for e in raceRiders.note(snap.peers, race: race64) { handle(e) }
        var out: [Rider] = []
        let mapIndex = wireMap, ownRace = onAddedMap
        let myProgress = you.progress(lap)
        for p in snap.peers where p.card?.role == .rider {
            guard let card = p.card, let st = p.state, st.map == mapIndex, !ownRace || st.race == race64, p.stateAge < 6 else { continue }
            let id = hex(p.key)
            guard !net.moderation.isBarred(key: id) else { continue }
            // How old the state is: from its own stamp when it has one (a late packet is then known to be late),
            // otherwise from when it arrived.
            let stamped = st.sentAt.flatMap { RiderState.age(of: $0, at: netNowHere) }
            let age = min(stamped ?? (p.stateAge + (p.rtt ?? 0.1) / 2), 2)
            if Self.netLog { netLogNote(id, name: card.name, bot: card.isBot, host: card.botOperator, arrivedAge: p.stateAge, stampedAge: stamped, now: now) }
            let moving = !st.flags.contains(.paused) && !st.flags.contains(.inPen)
            let ds = moving ? Double(st.speed) * age : 0
            let line = Int(st.line)
            let pos = lap.advance(line: line, s: Double(st.s), by: ds, alt: line >= 0 ? [line] : [])
            let named = shownName(id, key: p.key, name: card.name)
            var r = Rider(id: id, key: p.key, name: named.text,
                          flag: FlagChoice.emoji(card.flag), category: card.category, jersey: card.jersey, accent: card.accent,
                          helmet: card.helmet, pattern: JerseyCatalogue.shared.drawn(JerseyPattern(rawValue: card.pattern) ?? .solid),
                          kind: card.isBot ? .bot : .human,
                          shorts: card.shorts, socks: card.socks, shoes: card.shoes, bike: card.bike, skin: card.skin)
            if card.isBot {
                r.botOperator = card.botOperator
                r.botStyle = card.botStyle.flatMap(BotStyle.init(rawValue:))
                r.botWkg = card.botWkg
                r.botCast = card.botCast
                r.botFill = card.botFill
                r.botSlot = card.botSlot
            }
            r.matches = Double(st.matches) / 255
            r.categoryPoints = card.categoryPoints.map { $0.clamped(0, CategoryLadder.pointsToPromotion - 1) }
            r.gender = card.riderGender
            r.ageBand = card.riderAgeBand
            if card.massKg > 9 { r.bodyKg = Double(card.massKg - 9) }
            r.line = pos.line
            r.s = pos.s
            r.lap = Int(st.lap)
            r.progress = Double(st.progress) + ds
            r.speed = moving ? Double(st.speed) : 0
            r.s = shownS(id, line: pos.line, target: pos.s, speed: r.speed, now: now)
            r.power = Int(st.power)
            r.cadence = Double(st.cadence)
            r.lane = st.laneIndex
            r.across = st.across
            r.flags = st.flags
            r.race = st.race
            r.ready = st.ready
            r.nameHidden = named.hidden
            check(id, st, received: now - p.stateAge, mass: Double(max(card.massKg, 40)))
            r.unverified = flagged.contains(id)
            r.worn = WorldsBook.worn(card: card, key: id)
            out.append(r)
            if phase != .waiting { mpState.ridden.insert(id) }
        }
        // The riders worked out here: the group ride's leader and your ghost.
        if let lt = leaderTrace, raceTime > 0 {
            let at = lt.at(raceTime)
            var r = Rider(id: "leader", key: nil, name: tr("Ride leader · \(Format.number(RideLeader.wkg, decimals: 1)) W/kg", comment: "A group ride's pace-setting leader. %@ is watts per kilogram, 2.5. Keep the ·: the words before it are shown on their own."), flag: "🚩",
                          category: "", jersey: 0xFFE45E, accent: 0x1A1A22, helmet: 0xFFE45E, pattern: .stripes, kind: .leader)
            r.lap = Int(at.distance / lap.length)
            r.s = at.distance.truncatingRemainder(dividingBy: lap.length)
            r.progress = at.distance
            r.speed = at.speed
            out.append(r)
        }
        if let g = ghostTrace, phase != .waiting {
            let T = max(g.duration, 1)
            let k = Int(elapsed / T)
            let at = g.at(elapsed - Double(k) * T)
            var r = Rider(id: "ghost", key: nil, name: tr("Your best lap", comment: "The ghost rider: your fastest lap, riding again beside you. Short."), flag: "👻", category: "", jersey: 0xB8C4FF, accent: 0xFFFFFF,
                          helmet: 0xFFFFFF, pattern: .solid, kind: .ghost)
            r.lap = k
            r.s = min(at.distance, lap.length - 0.1)
            r.progress = Double(k) * lap.length + r.s
            r.speed = at.speed
            r.lane = 1
            r.across = Self.laneWidth
            out.append(r)
        }
        // Gaps on the road, laps folded away.
        let mine = you.lapPosition(lap)
        for i in out.indices {
            var g = lap.mainEquivalent(line: out[i].line, s: out[i].s) - mine
            if g > lap.length / 2 { g -= lap.length } else if g < -lap.length / 2 { g += lap.length }
            out[i].gap = g
        }
        _ = myProgress
        riders = out.sorted { $0.gap > $1.gap }
        for r in out where r.botCast != nil { castByID[r.id] = r.botCast }
        botChatter(riders)
        thumbsFlash = thumbsFlash.filter { now - $0.value < 4 }
    }

    /// Plausibility (`RiderCheck`): a rider whose position or speed couldn't be is left out of this phone's standings,
    /// for as long as it doesn't add up.
    private func check(_ id: String, _ st: RiderState, received at: Double, mass: Double) {
        var c = checks[id] ?? RiderCheck()
        if st.flags.contains(.paused) || st.flags.contains(.inPen) {
            c.rest()
        } else {
            // In your race, the race's own rules; otherwise what they say they're riding.
            let mode = race64 != 0 && st.race == race64 ? event.mode : RideMode(rawValue: st.mode) ?? .freeRide
            let line = Int(st.line), s = Double(st.s)
            c.note(progress: Double(st.progress), speed: Double(st.speed), power: Double(st.power), mass: mass, mode: mode, at: at) { back in
                var at = s - back
                if line < 0 {
                    at = at.truncatingRemainder(dividingBy: lap.length)
                    if at < 0 { at += lap.length }
                }
                return lap.grade(line: line, s: at)
            }
        }
        checks[id] = c
        guard c.flagged else {
            flagged.remove(id)
            return
        }
        flagged.insert(id)
        if isRace, flagsSaid.insert(id).inserted {
            toast(tr("A rider's numbers don't add up", comment: "Riding with others: a rider's data looks impossible (cheating or a fault)."), tr("They're left out of your results"), symbol: "exclamationmark.shield", color: 0xFF8A3D)
        }
    }

    /// A rider's name as you see it, and what it was worked out from: the filter reads the whole word list, so it runs
    /// when a name or your hiding of names changes, not every tick.
    private struct ShownName {
        var from: String
        var revision: Int
        var met: Bool
        var text: String
        var hidden: Bool
    }

    private func shownName(_ id: String, key: Data, name: String) -> ShownName {
        let met = mp.showNames != .riddenWith || mpState.ridden.contains(id)
        let revision = net.moderationRevision
        if let n = names[id], n.from == name, n.revision == revision, n.met == met { return n }
        let hidden = mp.showNames == .nobody || !met || net.moderation.hidesName(key: id, name: name)
        let n = ShownName(from: name, revision: revision, met: met,
                          text: hidden ? tr("Rider \(Identity.shortID(key))", comment: "A rider whose name you've hidden: %@ is a short code from their rider ID.") : NameRules.tidy(name),
                          hidden: hidden)
        names[id] = n
        return n
    }

    private func hex(_ key: Data) -> String {
        if let h = hexes[key] { return h }
        let h = key.hex
        hexes[key] = h
        return h
    }

    private func updateStandings() {
        guard isRace else { standings = []; return }
        var entrants: [Entrant] = []
        let myID = myStandingID
        entrants.append(Entrant(id: myID, name: NameRules.tidy(mp.name).isEmpty ? tr("You") : NameRules.tidy(mp.name), flag: FlagChoice.emoji(mp.flag),
                                category: category.rawValue, isYou: true, isBot: false, progress: you.progress(lap), crossings: myCrossings,
                                gender: myGender, ageBand: myAgeBand))
        // An elimination counts riders seen racing, never one still in the pen (who may never set off).
        for r in riders where r.race == race64 && r.onNetwork && !r.unverified && !(event.mode == .elimination && r.flags.contains(.inPen)) {
            let genuine = FieldFill.isGenuine(fill: r.botFill, slot: r.botSlot, cast: r.botCast, style: r.botStyle?.rawValue, wkg: r.botWkg,
                                              isBot: r.isBot, race: event)
            entrants.append(Entrant(id: r.id, name: r.name, flag: r.flag, category: r.category, isYou: false, isBot: r.isBot,
                                    progress: r.progress, crossings: crossingsByKey[r.id] ?? [], gender: r.gender, ageBand: r.ageBand,
                                    host: r.isBot ? r.botOperator : nil, genuine: genuine))
        }
        // Riders who finished and left still count, through the same checks and name rules as riders still here.
        func leftOut(_ key: String) -> Bool { flagged.contains(key) || net.moderation.isBarred(key: key) }
        let here = Set(entrants.map(\.id))
        var left: [Entrant] = []
        for (key, res) in resultsByKey where !here.contains(key) {
            guard !leftOut(key), let keyData = Data(hex: key) else { continue }
            let name = shownName(key, key: keyData, name: res.name).text
            // A result without a time is a rider who stopped: they got as far as their laps, not the line.
            let total = raceDistance ?? 0
            let progress = res.time != nil ? total : min(Double(max(res.laps, 0)) * lap.length, total)
            left.append(Entrant(id: key, name: name, flag: FlagChoice.emoji(res.flag), category: res.category, isYou: false,
                                isBot: res.bot == true, progress: progress, crossings: crossingsByKey[key] ?? [],
                                gender: res.riderGender, ageBand: res.riderAgeBand))
        }
        standings = roster.standings(event, riding: entrants, left: left, crossings: { crossingsByKey[$0] ?? [] }, leavesOut: leftOut, now: raceTime)
        myPosition = standings.first { $0.isYou }?.position ?? 0
        if let b20 = powerBests[1200], let b5 = powerBests[300] {
            outOfCategory = category.isOutOf(best20: b20, best5: b5, weightKg: profile.weightKg)
        }
        settleResult()
    }

    // MARK: Network

    private func sendState() {
        seq &+= 1
        var st = RiderState()
        st.seq = seq
        st.sentAt = RiderState.stamp(networkNow)
        st.map = wireMap
        st.mode = event.mode.rawValue
        st.ready = ready && phase == .waiting
        // Riding along after the start, or a calendar race on the demo bike: not in the race, so other phones don't count
        // you as an entrant.
        st.race = outOfRace ? 0 : race64
        st.lap = UInt16(clamping: max(you.lap, 0))
        st.line = Int8(clamping: you.line)
        st.s = Float(you.s)
        st.progress = Float(you.progress(lap))
        st.speed = Float(you.speed)
        st.power = UInt16(clamping: Int(power3s.rounded()))
        st.cadence = UInt8(clamping: Int(cadence.rounded()))
        st.across = laneOffset
        var f: RiderState.Flags = []
        if draftSaving > 0.05 { f.insert(.drafting) }
        if sitIn && draftSaving > 0.05 { f.insert(.sittingIn) }
        if tucked { f.insert(.tucked) }
        if isSprinting { f.insert(.sprinting) }
        if finishTime != nil { f.insert(.finished) }
        if isPaused { f.insert(.paused) }
        if eliminatedOnLap != nil { f.insert(.eliminated) }
        if phase == .waiting { f.insert(.inPen) }
        st.flags = f
        st.matches = UInt8(clamping: Int((wbal.fraction * 255).rounded()))
        st.raceTime = Float(raceTime)
        lastSent = st
        net.setLocal(st)
    }

    private func handle(_ e: NetEvent) {
        // A race's crossings, results and start count only from riders seen in it; others wait until they are.
        guard raceRiders.admit(e, race: race64) else { return }
        switch e {
        case .crossing(let from, let m):
            guard m.race == race64, race64 != 0 else { return }
            RaceEntrants.keep(m, in: &crossingsByKey[from.hex, default: []])
        case .result(let from, let m):
            if m.race == race64 { resultsByKey[from.hex] = m }
        case .start(let from, let m):
            guard m.race == race64, race64 != 0, event.waitFor != nil else { return }
            // A race its organiser starts takes the start from them alone.
            if let tag = event.organiserTag, PrivateCode.organiserTag(from) != tag { return }
            adoptStart(m.at)
        case .thumbs(let from, _):
            let now = ProcessInfo.processInfo.systemUptime
            let id = from.hex
            thumbsMinute.removeAll { now - $0 > 60 }
            guard (thumbsReceivedAt[id].map { now - $0 > 120 } ?? true), thumbsMinute.count < 6 else { return }
            thumbsReceivedAt[id] = now
            thumbsMinute.append(now)
            let r = riders.first { $0.id == id }
            guard !(r?.nameHidden ?? false) || mp.showNames == .nobody else { return }
            thumbsFlash[id] = now
            mpState.thumbsReceived += 1
            onProfileChange?(mpState)
            toast(tr("👍 from \(r?.name ?? tr("a rider")) \(r?.flag ?? "")", comment: "Riding with others: someone sent you a thumbs up. %1$@ is their name, %2$@ their flag."), nil, symbol: "hand.thumbsup.fill", color: 0x3DFF9A)
        default:
            break
        }
    }

    // MARK: Waiting for riders

    /// The riders in this race's pen besides you.
    public var penRiders: [Rider] { riders.filter { $0.flags.contains(.inPen) && $0.race == race64 && !$0.isBot } }

    /// Still in the pen of a race that starts when its riders are ready.
    public var waitingForRiders: Bool { event.waitFor != nil && startAt == nil && phase == .waiting }

    /// Ready, or not: the race starts when everyone in the pen is ready (at least two of you).
    public func toggleReady() {
        guard waitingForRiders else { return }
        ready.toggle()
        sendState()
    }

    /// Whether the pen is set to go: everyone in it ready (two or more riders), or as many riders in as the race
    /// waits for. Then the start is 10 seconds away, and everyone is told.
    private func checkPen() {
        // A race its organiser starts doesn't start itself (`startRace`).
        guard let n = event.waitFor, !event.organiserStarts, isRace || event.mode.keepsTogether else { return }
        let others = penRiders
        let count = others.count + 1
        let allReady = ready && count >= 2 && others.allSatisfy(\.ready)
        guard allReady || (n >= 2 && count >= n) else { return }
        let at = networkNow + 10
        adoptStart(at)
        net.publish(StartMsg(race: race64, at: at))
    }

    /// A practice race is you and your device's bots, so there's nobody to wait for once they're in the pen: Start now
    /// skips the rest of the countdown (shown while there's more than 10 seconds of it left).
    public var canStartNow: Bool {
        guard event.isPractice, phase == .waiting, !notInRace, let at = startAt, at - networkNow > 10 else { return false }
        return riders.contains { $0.isBot && $0.flags.contains(.inPen) && $0.race == race64 }
    }

    /// Starts a practice race in five seconds, for you and the bots (`EventSpec.startedEarly`; they follow it through
    /// `FillHost`). The race keeps its ID, so the bots stay in its pen.
    public func startNow() {
        guard canStartNow else { return }
        let at = (networkNow + 5).rounded()
        event.startedEarly = Date(timeIntervalSince1970: at)
        startAt = at
        raceTime = networkNow - at
        toast(tr("Starting now"), tr("Go in 5 seconds"), symbol: "flag.fill", color: 0x3DFF9A)
    }

    /// You made this race and it's yours to start ("When I start it").
    public var isOrganiser: Bool {
        guard let tag = event.organiserTag, let key = net.identity?.publicKey else { return false }
        return PrivateCode.organiserTag(key) == tag
    }

    /// The organiser of a race they start, if they're in the pen (for "Waiting for Sam to start").
    public var organiserName: String? {
        guard let tag = event.organiserTag else { return nil }
        return penRiders.first { $0.key.map { PrivateCode.organiserTag($0) == tag } ?? false }?.name
    }

    /// The organiser starts the race: ten seconds from now, for everyone in the pen.
    public func startRace() {
        guard waitingForRiders, isOrganiser else { return }
        let at = networkNow + 10
        adoptStart(at)
        net.publish(StartMsg(race: race64, at: at))
    }

    /// The pen has agreed a start (ours or someone else's). The earliest anyone sent wins, so riders who saw the pen
    /// fill at slightly different moments all start together. One that arrives long after its start (we joined
    /// late, and are only now catching up on messages) means the race has gone: ride along, out of the results.
    private func adoptStart(_ at: Double) {
        guard phase == .waiting, at > networkNow - 3 * 3600, at < networkNow + 120 else { return }
        if let s = startAt, s <= at { return }
        startAt = at
        raceTime = networkNow - at
        if isRace, raceTime - myStartDelay > 20 {
            phase = .finished
            notInRace = true
            you = LapRider()
            toast(tr("Race already started"), tr("Ride along, but you're not in the results"), symbol: "flag.slash", color: 0xFF8A3D)
        } else if raceTime < -3 {
            let who = event.organiserStarts ? (isOrganiser ? tr("You've started the race") : tr("\(organiserName ?? tr("The organiser")) started the race", comment: "A private race: %@ is the organiser's name."))
                : tr("Everyone's ready", comment: "A private race: every rider has said they're ready, so it starts.")
            toast(who, tr("Starting in \(Int(-raceTime)) s", comment: "A private race: %lld is the seconds until the start. Short."), symbol: "flag.fill", color: 0x3DFF9A)
        }
    }

    // MARK: Recording

    /// Where you are on the Earth each second, for the track Strava draws (`RideTrack`).
    @ObservationIgnored private var track: RideTrack?

    private func accumulate(_ dt: Double, power: Double) {
        core.record(dt, power: power, cadence: cadence, heartRate: heartRate, sample: { p, c in
            var sample = RideSample(t: elapsed, p: Int(p.rounded()), c: Int(c.rounded()), hr: heartRate.map { Int($0.rounded()) },
                                    v: you.speed, d: you.distance, e: lap.course.elevation(at: you.lapPosition(lap)), tw: targetWatts)
            if let place = track?.coordinate(line: you.line, s: you.s) { (sample.lat, sample.lon) = (place.x, place.y) }
            return sample
        })
    }

    func makeRecord() -> RideRecord {
        let results = standings.map { s in
            ResultRow(id: s.id, name: s.name, emoji: s.flag, colorHex: s.isYou ? kit.colorHex : 0xA8B8D0, isUser: s.isYou, time: s.time, position: s.position,
                      helmet: s.isYou ? nil : riders.first { $0.id == s.id }.map { Self.helmet($0).rawValue })
        }
        let finished = isRace ? finishTime != nil : true
        // The age rankings stay on this device (`RankingBook`), not in the ride itself, so your age band
        // and gender never go further than riders on the network (the ride goes to Strava and into TCX files).
        if ended, isRace, !demoRide, !standings.isEmpty { RankingBook.save(standings, raceCategory: raceCategory, myAgeBand: myAgeBand, for: id) }
        return RideRecord(
            id: id, date: startedAt, courseName: raceCategory.map { tr("\(event.mode.title) · Cat \($0.rawValue) · \(design.name)", comment: "A race in your ride history: the kind of race, the category letter and the map's name. Keep the · between them.") }
                ?? "\(event.mode.title) · \(design.name)",
            courseSubtitle: event.subtitle + (event.series.map { " · \($0)" } ?? ""), courseType: design.suits.first ?? .rolling,
            movingTime: elapsed, distance: you.distance, ascent: ascent,
            avgPower: stats.avgPower, normalizedPower: stats.normalizedPower, maxPower: stats.maxPower,
            avgCadence: stats.avgCadence, avgHR: stats.avgHR, maxHR: stats.maxHR > 0 ? stats.maxHR : nil,
            kilojoules: stats.kilojoules, tss: stats.tss(ftp: profile.ftp), intensityFactor: stats.intensityFactor(ftp: profile.ftp), ftp: profile.ftp,
            placing: isRace && finishTime != nil ? myPosition : nil, fieldSize: max(standings.count, 1),
            raceTime: finishTime, results: results, completed: finished,
            segments: nil, intervals: nil, powerBests: powerBests, scenery: design.name, timeOfDay: nil, weather: nil,
            biomes: design.lockedTo.isEmpty ? nil : [design.lockedTo[0]], forksTakenAlt: forksTakenAlt, powerUpsUsed: powerUpsUsed,
            courseKey: "mp|\(design.id)", isGrandTour: false)
    }

    func rideFacts(_ record: RideRecord) -> ProgressStore.RideFacts {
        ProgressStore.RideFacts(record: record, segmentKeys: [:], courseKey: "mp|\(design.id)", biomes: design.lockedTo,
                                timeOfDay: .day, weather: .clear, isGrandTour: false, forksTakenAlt: forksTakenAlt,
                                powerUpsUsed: powerUpsUsed, powerBests: powerBests, segments: [], intervals: [],
                                categoryRace: categoryFinish, weightKg: profile.weightKg,
                                raceRivals: isRace && finishTime != nil && !demoRide
                                    ? RaceRivals.outcomes(standings, me: myStandingID) { self.castByID[$0] } : nil,
                                worldTitle: demoRide ? nil : worldTitle?.code,
                                seriesWon: demoRide ? nil : net.identity.map { SeriesTable.won(by: $0.publicKey.hex, in: net.seriesResults, now: Date()) },
                                // The laps timed lap line to lap line, for the course log.
                                designID: design.id, wholeLaps: lapTimes.count)
    }

    // MARK: Toasts

    func toast(_ title: String, _ detail: String?, symbol: String, color: UInt32) {
        let t = Toast(title: title, detail: detail, symbol: symbol, color: color)
        toasts.append(t)
        if toasts.count > 3 { toasts.removeFirst(toasts.count - 3) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.toasts.removeAll { $0.id == t.id }
        }
    }

    /// Closes a notice now (its × button).
    public func dismissToast(_ id: UUID) {
        toasts.removeAll { $0.id == id }
    }

    // MARK: Ghost storage

    public static func loadGhost(_ map: String) -> ScriptedTrace? {
        guard let d = UserDefaults.standard.data(forKey: "bikar.ghost.\(map)"), let t = try? JSONDecoder().decode([Double].self, from: d) else { return nil }
        // Versions up to 0.9.8 could keep the road from where a free ride set you down as a whole lap: no lap could beat it.
        let trace = ScriptedTrace(times: t)
        return trace.isRideable ? trace : nil
    }

    static func saveGhost(_ map: String, _ t: ScriptedTrace) {
        if let d = try? JSONEncoder().encode(t.times) { UserDefaults.standard.set(d, forKey: "bikar.ghost.\(map)") }
    }

    // MARK: Scene pool

    /// Gives the nearest riders the pooled 3D nodes, keeping riders on the node they already have.
    private func assignSlots() {
        let near = riders.filter { abs($0.gap) < 700 && $0.kind != .ghost || ($0.kind == .ghost && abs($0.gap) < 300) }
            // A rider with a node keeps it until another is clearly nearer: two trading the last place at every tick
            // would have it dressed again each time.
            .map { (rider: $0, reach: abs($0.gap) - (slots.contains($0.id) ? max(10, abs($0.gap) * 0.15) : 0)) }
            .sorted { $0.reach < $1.reach }.prefix(Self.poolSize).map(\.rider)
        let wanted = Set(near.map(\.id))
        for i in slots.indices { if let id = slots[i], !wanted.contains(id) { slots[i] = nil } }
        for r in near where !slots.contains(r.id) {
            guard let free = slots.firstIndex(where: { $0 == nil }) else { break }
            slots[free] = r.id
            pendingSlots.append(SceneSlotUpdate(slot: free, look: look(r), tag: tag(r)))
        }
    }

    /// The helmet a rider's drawn in, by their key (a ghost and the leader's marker have none: the road one).
    static func helmet(_ r: Rider) -> HelmetShape {
        r.key == nil ? .road : .of(id: r.id, style: r.isBot ? r.botStyle : nil)
    }

    func look(_ r: Rider) -> RiderLook {
        // On a map that dresses its riders, everyone wears one of its skins, unless you keep your own kit there: only how
        // this phone draws them (their name tag keeps their own colour).
        if settings.mapKit, let skin = design.skin(forRider: r.id) {
            var look = RideEngine.look(skin: skin, design: design)
            look.helmetShape = Self.helmet(r)
            look.build = .of(look.helmetShape)
            if r.key != nil { look.mount(id: r.id) }
            // A bot is still a robot under it, its visor its own.
            look.robot = r.isBot
            look.visor = r.traits?.archetype.visor
            return look
        }
        // Bots ride as robots (silver, with a red visor) in their own jersey, so you can tell them from people.
        var look = RiderLook(jersey: r.jersey, skin: r.skin ?? RiderLook.Plain.skin, helmet: r.helmet, robot: r.isBot, pattern: r.pattern, accent: r.accent)
        // A bot's visor says what kind of racer it is.
        if let t = r.traits { look.visor = t.archetype.visor }
        look.helmetShape = Self.helmet(r)
        look.build = .of(look.helmetShape)
        if r.key != nil { look.mount(id: r.id) }
        if let v = r.shorts { look.shorts = v }
        if let v = r.socks { look.socks = v }
        if let v = r.shoes { look.shoes = v }
        if let v = r.bike { look.bike = v }
        if r.isBot { look.wear(BotKits.shared.wear(r.botCast)) }
        // The world champion's neon jersey over their kit, and a former champion's cuffs: titles this phone saw won.
        if r.worn.neon != nil { look.overJersey = JerseyCatalogue.shared.worn(.worlds) }
        look.cuffs = r.worn.cuffs
        return r.isBot ? look.apart(from: RiderLook(kit)) : look
    }

    private func tag(_ r: Rider) -> RiderTag {
        RiderTag(emoji: r.flag, name: String(r.name.split(separator: "·").first ?? Substring(r.name)).trimmingCharacters(in: .whitespaces),
                 color: r.jersey)
    }
}

/// The age rankings of the races you've saved, kept on this device so a saved ride's results can
/// switch between them (the ride itself keeps your places, in its subtitle). Who is in which age band
/// is what their cards said; the most recent 100 races.
public enum RankingBook {
    public struct Entry: Codable, Equatable, Sendable {
        struct Row: Codable, Equatable, Sendable {
            var gender: RiderGender?
            var ageBand: AgeBand?
        }
        /// The race's category ("A"…"D"; nil for an open race).
        var category: String?
        public var myAgeBand: AgeBand?
        /// By standing (result row) ID.
        var rows: [String: Row]
        var saved: Date

        public var raceCategory: RiderCategory? { category.flatMap(RiderCategory.init(rawValue:)) }
        public var choices: [Ranking] { RaceRankings.choices(ageBand: myAgeBand) }

        /// Your places, if you're in more than the race's ranking: "4th Cat B · 1st 40–49".
        public func places(_ results: [ResultRow]) -> String? {
            guard let me = results.first(where: \.isUser) else { return nil }
            let standings = self.standings(results)
            guard RaceRankings.places(of: me.id, in: standings).count > 1 else { return nil }
            return RaceRankings.summary(of: me.id, in: standings, category: raceCategory)
        }

        private func standings(_ results: [ResultRow]) -> [Standing] {
            results.map { x in
                Standing(id: x.id, name: x.name, flag: x.emoji, category: category ?? "", isYou: x.isUser, isBot: false, position: x.position,
                         points: 0, time: x.time, progress: 0, eliminatedOnLap: nil, note: nil,
                         gender: rows[x.id]?.gender, ageBand: rows[x.id]?.ageBand)
            }
        }

        /// A saved ride's results in one ranking, numbered within it.
        public func results(_ results: [ResultRow], in r: Ranking) -> [ResultRow] {
            let standings = self.standings(results)
            let byID = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return RaceRankings.ranking(standings, r).compactMap { s in byID[s.id].map { var x = $0; x.position = s.position; return x } }
        }
    }

    private static let key = "bikar.rankings"

    static func save(_ standings: [Standing], raceCategory: RiderCategory?, myAgeBand: AgeBand?, for ride: UUID) {
        var all = load()
        all[ride.uuidString] = Entry(category: raceCategory?.rawValue, myAgeBand: myAgeBand,
                                     rows: Dictionary(standings.map { ($0.id, Entry.Row(gender: $0.gender, ageBand: $0.ageBand)) }, uniquingKeysWith: { a, _ in a }),
                                     saved: Date())
        if all.count > 100 {
            for k in all.sorted(by: { $0.value.saved < $1.value.saved }).prefix(all.count - 100).map(\.key) { all[k] = nil }
        }
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: key) }
    }

    public static func entry(for ride: UUID) -> Entry? { load()[ride.uuidString] }

    public static func remove(_ ride: UUID) {
        var all = load()
        guard all.removeValue(forKey: ride.uuidString) != nil else { return }
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: key) }
    }

    private static func load() -> [String: Entry] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }
}

extension MultiplayerSession: SceneFeed {
    public var sceneRiders: [SceneRiderSpec] {
        (0..<Self.poolSize).map { _ in SceneRiderSpec(look: RiderLook(jersey: 0x808080)) }
    }

    /// How near a sprint someone's riding (`SprintEffort`): the same sum for you and for everyone else, from what's sent of them.
    /// `kilos`: rider and bike, where they say. `at`: where they are round the lap; `ridden`: how far in all.
    private func sprint(power: Double, kilos: Double?, speed: Double, cadence: Double, at s: Double, ridden: Double, told: Bool) -> Double {
        let left = raceDistance.map { $0 - ridden } ?? 0
        return SprintEffort.of(perKilo: power / max(kilos ?? MapLap.referenceMass, 40), speed: speed, cadence: cadence,
                               here: isRace && left > 0 && left < SprintEffort.finish || lap.segments.contains { $0.kind == .sprint && s >= $0.start && s < $0.end }, told: told)
    }

    public func sceneFrames() -> SceneFrames {
        let byID = Dictionary(riders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let others: [RiderFrame] = slots.map { id in
            guard let id, let r = byID[id] else { return RiderFrame(distance: 0, speed: 0, cadence: 0, drafting: false, wrongWay: nil, visible: false) }
            // Stopped at the roadside or waiting in the pen: a foot down.
            let waiting = (r.flags.contains(.paused) || r.flags.contains(.inPen)) && r.speed < 0.5
            return RiderFrame(distance: r.progress, speed: waiting ? 0 : r.speed, cadence: r.cadence, drafting: r.flags.contains(.drafting), wrongWay: nil,
                              line: r.line, s: r.s, lane: r.across, visible: true, footDown: waiting,
                              reserve: r.isBot ? BotLook.reserveColor(r.matches) : nil, who: id.hashValue,
                              sprint: sprint(power: Double(r.power), kilos: r.bodyKg.map { $0 + 9 }, speed: r.speed, cadence: r.cadence, at: lap.mainEquivalent(line: r.line, s: r.s),
                                             ridden: r.progress, told: r.flags.contains(.sprinting)))
        }
        return SceneFrames(course: lap.course,
                           you: RiderFrame(distance: you.lapPosition(lap), speed: phase == .waiting ? 0 : you.speed, cadence: cadence,
                                           drafting: draftSaving > 0.03, wrongWay: nil, line: you.line, s: you.s, lane: laneOffset,
                                           footDown: (isPaused && you.speed < 0.5) || phase == .waiting,
                                           sprint: sprint(power: power3s, kilos: profile.systemMass, speed: you.speed, cadence: cadence, at: you.lapPosition(lap),
                                                          ridden: you.progress(lap), told: isSprinting)),
                           others: others, tickUptime: lastTickUptime, running: !isPaused && phase != .waiting)
    }

    public func sceneJersey(_ slot: Int) -> JerseyPattern? {
        guard event.mode.scoresPoints, let leader = standings.first, leader.points > 0 else { return nil }
        if slot < 0 { return leader.isYou ? .green : nil }
        return slots.indices.contains(slot) && slots[slot] == leader.id ? .green : nil
    }

    public func sceneSlotUpdates() -> [SceneSlotUpdate] {
        defer { pendingSlots = [] }
        return pendingSlots
    }

    /// Riding with others: the day comes from the (network-agreed) clock, so everyone on the map shares the sky.
    public var dayClock: DayClock? {
        guard settings.dayCycle else { return nil }
        if let m = LaunchFlags.dayClock { return DayClock(minute: DayCycle.wrap(m + Date().timeIntervalSince(startedAt) / 60), shared: true) }
        // A map that keeps to some times of day (the Neon Circuit's sunset and night) stays at the ride's own: the shared
        // day would take it through the others.
        if course.request.design.keepsTime { return nil }
        return DayClock(minute: DayCycle.sharedMinute(unixTime: networkNow), shared: true)
    }
}
