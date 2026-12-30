import Foundation
import Observation
import BikarCore
import BikarTrainers
import BikarWorld

/// Runs one ride: reads the bike, moves you and the opponents along the course, sets ERG,
/// keeps the stats, and decides when the opponents talk.
@MainActor @Observable
public final class RideEngine: Identifiable {
    /// `riding` is a ride with no race: Just ride, or a workout.
    public enum Phase: Equatable { case neutral, racing, riding, cooldown, finished }

    public struct Standing: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let emoji: String
        public let colorHex: UInt32
        public let isUser: Bool
        public let distance: Double
        /// Seconds ahead of you (negative = behind). Nil before the race starts.
        public let gap: Double?
        let finishTime: Double?
        public var position: Int
        public var mode: BotRider.Mode? = nil
        public var jersey: JerseyPattern? = nil
        var drafting = false
        /// Points race: points so far.
        public var points: Int? = nil
        /// Elimination: out of the race.
        public var out = false
    }

    /// A short on-screen notice: power-up collected, record set, jersey taken.
    public struct Toast: Identifiable, Equatable {
        public var id = UUID()
        public let title: String
        public let detail: String?
        public let symbol: String
        public let colorHex: UInt32
        /// Notices of one kind (the camera's) replace each other instead of stacking; nil for the rest, which stack.
        var kind: Kind? = nil

        public enum Kind: Equatable { case camera }
    }

    public let id = UUID()
    /// The course as you're riding it: forks you've reached are decided, so it can change mid-ride.
    public private(set) var course: Course
    /// The course as generated, with every fork open: what the map and the 3D world are built from.
    public let baseCourse: Course
    public let profile: RiderProfile
    public let settings: AppSettings
    let difficulty: Difficulty
    /// When the ride began: when its world came up on screen (`worldReady`). The record's date, and Strava's start time.
    private(set) var startedAt = Date()
    /// Started, and waiting for the 3D world to be ready to show (`worldReady`, from the ride screen). Until then
    /// nothing moves: the clock, you and the bots, a workout's steps, a race's roll-out, auto-pause and the coach all
    /// wait, and only the trainer's numbers come through.
    private(set) var awaitingWorld = false
    public let bots: [BotRider]
    /// Today's scenery, for the record and the riders' chat.
    let plan: WorldPlan?
    public let kit: Kit
    @ObservationIgnored public let hub: TrainerHub
    /// The trainer's gears and the ride's record, shared with a ride with others (`RideCore`).
    @ObservationIgnored let core: RideCore
    /// Ridden on the demo bike at any point: never saved, so it earns no XP, levels, records or form.
    @ObservationIgnored public private(set) var demoRide = false
    @ObservationIgnored let banter: BanterEngine
    @ObservationIgnored let soundtrack = Soundtrack()
    @ObservationIgnored private let priorPower: [Int: Double]
    @ObservationIgnored private let priorSegments: [String: Double]
    /// What kind of solo ride this is, and its options. A course from before the modes races.
    public let mode: SoloMode
    let soloPlan: SoloPlan
    /// Workout mode: the session, which runs on the ride clock (`elapsed`), and its coach. It can change as you
    /// ride it: skip a step, stretch one, go again (see `skipStep`, `extendStep`, `repeatEffort`).
    public private(set) var workout: Workout?
    @ObservationIgnored private var coach: WorkoutCoach?
    /// The coach's live hints on top of the script: what's next, the cadence, pacing (`CoachHints`).
    @ObservationIgnored private var hints: CoachHints?
    /// Where on the lap the ride began. A workout starts where its climbs and sprints best meet the road
    /// (`WorkoutRoute`); everything else starts on the line.
    let startDistance: Double
    /// Workout mode: seconds added to the session so far by going again or stretching a step.
    private(set) var addedSeconds = 0.0
    /// Workout mode: the gantry across the road where the next stage begins (`WorkoutGantry`), the changes it marks
    /// (worked out again whenever the session changes), and the one up now.
    @ObservationIgnored private var gantry = WorkoutGantry()
    @ObservationIgnored private var gantryMarks: [WorkoutGantry.Mark] = []
    @ObservationIgnored private(set) var gantryShown: WorkoutGantry.Shown?
    /// The ramp test's result, once the ramp is over: your threshold from your best minute (nil if the test was
    /// too short to give one).
    public private(set) var ftpEstimate: Double?
    /// The ramp test's ramp has ended (you stopped, or couldn't hold the target).
    public private(set) var rampOver = false
    /// You've been struggling to hold the efforts: the screen offers to ease the rest of the session by 5%.
    public private(set) var easeOffered = false
    /// The heart-rate hold's factor on the target, 1 when it isn't holding you back.
    private(set) var hrFactor = 1.0
    @ObservationIgnored let coachVoice = CoachVoice()
    /// The map's lap length, for lap counts (nil on an old-style course).
    public let lapLength: Double?

    public struct Shout: Identifiable, Equatable {
        public let id = UUID()
        public let call: WorkoutCoach.Call
    }

    public private(set) var phase: Phase = .neutral
    /// The coach's latest call, shown big for a few seconds.
    public private(set) var shout: Shout?
    /// Points race: points by rider id ("you" for you).
    private(set) var points: [String: Int] = [:]
    /// Elimination: the riders who are out, with the place they finished in.
    public private(set) var eliminated: [String: Int] = [:]
    /// Elimination: where the checkpoints are, and the next one.
    public private(set) var eliminationPoints: [Double]
    public private(set) var nextElimination = 0
    public private(set) var isPaused = false
    public private(set) var isAutoPaused = false
    public private(set) var elapsed = 0.0
    public private(set) var raceTime = 0.0
    /// The clock a timed climb or sprint is ridden against: the race's in a race (the rivals' times are on it), and the
    /// ride's in Just ride, which has no race clock.
    public var segmentClock: Double { phase == .riding ? elapsed : raceTime }
    public private(set) var distance = 0.0
    public private(set) var speed = 0.0
    public private(set) var grade = 0.0
    public private(set) var bias = 0.0
    public private(set) var targetWatts = 0
    /// The ERG's own judgement, as a factor on the target it actually asks the trainer for: eased when your
    /// cadence collapses under the load (a trainer holding its watts at a crawl is the "spiral"), raised to follow
    /// a surge you're holding well above the target so the resistance doesn't fall away under you, and 1 when
    /// the plan's target stands as it is. In manual (you've shifted it) only the cadence easing applies.
    private(set) var ergAdjust = 1.0
    /// Why the ERG is off the target, for the HUD, or nil when it's on it.
    public var ergNote: String? {
        if isFreeStep { return nil }
        if ergAdjust < 0.97 { return tr("EASING FOR CADENCE", comment: "Ride screen: the trainer is lowering the power because your cadence dropped. Short.") }
        if ergAdjust > 1.03 { return tr("HOLDING YOUR SURGE", comment: "Ride screen: the trainer is letting you ride above the target for now. Short.") }
        if abs(hrFactor - 1) > 0.03, let z = workoutStep?.step.heartZone, heartZoneRange != nil {
            return tr("HOLDING HEART ZONE \(z)", comment: "Ride screen: the trainer is moving the power to keep your heart rate in this zone (1 to 5). Short.")
        }
        if hrFactor < 0.97, let cap = heartRateCap { return tr("HOLDING \(cap) BPM", comment: "Ride screen: the trainer is lowering the power to keep your heart rate under this many beats a minute. Short.") }
        return nil
    }
    /// The power to ride at, for the ride screen: the target, but in a workout ridden in GEARS the step's own watts (the
    /// target there is only what the gear takes on this road).
    public var aimWatts: Int { workout != nil && inGears && phase == .riding ? max(Int(plannedWatts.rounded()), 30) : targetWatts }
    /// The course's or the workout's own watts, whatever the gears are doing.
    private var plannedWatts: Double { profile.ftp * basePct * (1 + bias) * hrFactor }
    /// The watts the trainer is actually asked for.
    public var ergWatts: Int { max(Int((Double(targetWatts) * ergAdjust).rounded()), 30) }
    /// Whether you've shifted off the plan (the paddles); AUTO otherwise.
    var isManual: Bool { bias != 0 }
    @ObservationIgnored private var surgeSince: Double?
    public private(set) var power3s = 0.0
    public private(set) var cadence = 0.0
    public private(set) var heartRate: Double?
    public private(set) var ascent = 0.0
    public private(set) var userFinishTime: Double?
    public private(set) var standings: [Standing] = []
    public private(set) var message: ChatMessage?
    public var stats: RideStats { core.stats }
    public private(set) var endedEarly = false
    /// Which way you've said you'll go at each fork (true = the alternative). Unset means the default.
    private(set) var forkChoice: [Int: Bool] = [:]
    /// The last fork you passed and which way you went, for a moment on screen.
    public private(set) var lastFork: (fork: CourseFork, alt: Bool, at: Double)?
    /// How loud the roadside crowd is around you, set by the 3D view.
    @ObservationIgnored public var crowdLevel = 0.0

    // Racing extras: drafting, segments, jerseys, power-ups, intervals, records.
    /// How much drag the draft is saving you right now, 0…0.32.
    public private(set) var draftSaving = 0.0
    public private(set) var userAttacking = false
    public private(set) var activeSegment: (seg: RaceSegment, startTime: Double)?
    public private(set) var lastSegmentResult: (result: SegmentResult, at: Double)?
    /// "you" or a bot id: who is fastest on the latest climb / sprint.
    private(set) var komHolder: String?
    private(set) var sprintHolder: String?
    public private(set) var heldPowerUp: PowerUp?
    public private(set) var activePowerUp: (kind: PowerUp, until: Double)?
    private(set) var powerUpsUsed = 0
    public private(set) var toasts: [Toast] = []
    private(set) var intervalScores: [IntervalScore] = []
    /// Live fraction of the current rep spent within ±5% of target.
    public private(set) var repOnTarget: Double?
    var powerBests: [Int: Double] { core.powerBests }
    private(set) var forksTakenAlt = 0
    @ObservationIgnored private var segments: [RaceSegment] = []
    @ObservationIgnored private var segTimes: [Int: [String: Double]] = [:]
    @ObservationIgnored private var gates: [Double] = []
    @ObservationIgnored private var gateIndex = 0
    @ObservationIgnored private var botGateIndex: [String: Int] = [:]
    @ObservationIgnored private var botModes: [String: BotRider.Mode] = [:]
    @ObservationIgnored private var prAnnounced: Set<Int> = []
    @ObservationIgnored private var repAccum: [Int: RepTally] = [:]
    @ObservationIgnored private var lastRep: Int?
    @ObservationIgnored private var repEnds: [Int: Double] = [:]
    @ObservationIgnored private var attackSince: Double?
    @ObservationIgnored private var toastTasks: [UUID: Task<Void, Never>] = [:]

    @ObservationIgnored private(set) var lastTickUptime: Double = 0
    /// Ride time when the day started moving (after any fast-forward), for the day/night cycle.
    @ObservationIgnored private(set) var dayOrigin = 0.0
    public var samples: [RideSample] { core.samples }
    /// How fast ride time runs against the clock: 1, or more for testing (`-bikar-timescale`, or Bikar Maps' speed-up,
    /// which changes it mid-ride).
    @ObservationIgnored public var timeScale = LaunchFlags.timeScale
    /// Harder and Easier (the buttons, ↑ and ↓) come here first when it's set: a tool that takes them for itself
    /// returns true, and the ride's target stays as it is (Bikar Maps' simulated rider sets its watts with them).
    @ObservationIgnored public var takesNudge: ((_ step: Double) -> Bool)?
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var powerWindow: [(t: Double, p: Double)] = []
    @ObservationIgnored private var userTrail: [Double]
    @ObservationIgnored private var trailIndex = -1
    @ObservationIgnored private var idleSince: Double?
    /// Stopped pedalling for a few seconds: braking to a stop, before putting a foot down (auto-pause).
    @ObservationIgnored private var braking = false
    @ObservationIgnored private var aheadOf: [String: Bool] = [:]
    @ObservationIgnored private var lastPass: [String: Double] = [:]
    @ObservationIgnored private var announced: Set<Int> = []
    @ObservationIgnored private var currentEffort: Int?
    @ObservationIgnored private var flags: Set<String> = []
    @ObservationIgnored private var biasChangedAt: Double?
    @ObservationIgnored private var biasAtLastBanter = 0.0
    @ObservationIgnored private var lowCadenceSince: Double?
    @ObservationIgnored private var lastLowCadence: Double = -1000
    @ObservationIgnored private var clearMessage: Task<Void, Never>?
    @ObservationIgnored private var muted = false
    @ObservationIgnored private var bannerOrder: [Int: [String]] = [:]
    @ObservationIgnored private var finishOrder: [String] = []
    @ObservationIgnored private var lastCoachClock = 0.0
    /// Since when you've been well short of an effort's target, and the last time that counted as falling short.
    @ObservationIgnored private var offTargetSince: Double?
    @ObservationIgnored private var lastShortfall: Double = -1000
    @ObservationIgnored private var shoutTask: Task<Void, Never>?
    @ObservationIgnored private var rampWatch = RampWatch()
    /// The ramp's clock is waiting for a trainer that has gone quiet.
    @ObservationIgnored private var rampWaiting = false
    /// Ride-clock times you fell short of an effort, for spotting a session that's too hard.
    @ObservationIgnored private var digIns: [Double] = []
    @ObservationIgnored private var lastEaseOffer = -1000.0
    @ObservationIgnored private var easeTask: Task<Void, Never>?
    @ObservationIgnored private var banterStep = -1
    /// How far the bunch has drifted up the road while you're short of an effort's target, in metres.
    @ObservationIgnored private var bunchLead = 0.0
    /// The bunch round you when you Just ride.
    @ObservationIgnored private(set) var company: RideCompany?
    @ObservationIgnored var onFinished: (() -> Void)?

    public init(course: Course, profile: RiderProfile, settings: AppSettings, difficulty: Difficulty, opponents: [BotProfile], hub: TrainerHub,
         plan: WorldPlan? = nil, kit: Kit = Kit(), forms: [String: Double] = [:], priorPower: [Int: Double] = [:], priorSegments: [String: Double] = [:],
         seed: UInt64? = nil) {
        self.course = course
        self.baseCourse = course
        self.profile = profile
        self.settings = settings
        self.difficulty = difficulty
        self.hub = hub
        self.core = RideCore(hub: hub)
        self.plan = plan
        self.kit = kit
        self.priorPower = priorPower
        self.priorSegments = priorSegments
        self.banter = BanterEngine(settings: settings)
        let plan = course.request.solo ?? { var p = SoloPlan(); p.mode = .race; return p }()
        self.soloPlan = plan
        self.mode = plan.mode
        let workout = plan.workout?.ramped(ftp: profile.ftp)
        self.workout = workout
        self.coach = workout.map(WorkoutCoach.init)
        self.hints = self.coach.map { CoachHints($0) }
        self.gantryMarks = workout.map(WorkoutGantry.marks) ?? []
        let lap = course.request.solo == nil ? nil : MapLap.of(course.request.design)
        self.lapLength = lap?.length
        self.phase = plan.mode == .race ? .neutral : .riding
        // (A test launch that skips to a place on the road starts on the line, so the place is where it says.)
        let skipsByDistance = LaunchFlags.skipTo != nil || LaunchFlags.skipFraction != nil || LaunchFlags.skipToFork != nil
            || LaunchFlags.skipToGate != nil || LaunchFlags.skipToSegment != nil || LaunchFlags.skipToBridge != nil
        if let w = workout, let lap, !skipsByDistance {
            let at = WorkoutRoute.bestStart(w, lap: lap.course, lapLength: lap.length, ftp: profile.ftp, mass: profile.systemMass)
            self.startDistance = min(at, max(course.totalLength - 1000, 0))
        } else {
            self.startDistance = 0
        }
        self.distance = startDistance
        // The session a little easier or harder, as chosen with it (the test is ridden as it comes).
        if let w = plan.workout, !w.isTest { self.bias = ((plan.workoutBias * 100).rounded() / 100).clamped(-0.4, 0.4) }
        // n rivals: n - 1 checkpoints, evenly spaced, leaving two to sprint for the line.
        let field = opponents.count + 1
        if plan.mode == .race, plan.raceFormat == .elimination, field > 2 {
            let n = field - 1
            let a = course.raceStart, b = course.raceFinish
            self.eliminationPoints = (1..<n).map { a + (b - a) * Double($0) / Double(n) }
        } else {
            self.eliminationPoints = []
        }
        let offsets: [Double] = [-12, 9, -24, 18, -5, 28, -17, 13, -30, 22, -9, 33]
        self.bots = opponents.enumerated().map { i, p in
            BotRider(profile: p, formationOffset: LaunchFlags.bunch == nil ? offsets[i % offsets.count] : 4 + 1.15 * Double(i), courseLength: course.totalLength,
                     seed: UInt64(i + 1) &* 7919 &+ (seed ?? UInt64(Date().timeIntervalSince1970)), form: forms[p.id] ?? 0)
        }
        if plan.mode == .justRide, LaunchFlags.bunch == nil, !opponents.isEmpty {
            let own = seed ?? LaunchFlags.seed ?? UInt64(Date().timeIntervalSince1970)
            // (Another order on another map, the same seed or not.)
            company = RideCompany(riders: opponents.count, ftp: profile.ftp, seed: own, order: own &+ UInt64(course.request.design.id.hashValueStable))
        }
        self.userTrail = [Double](repeating: .nan, count: Int(course.totalLength / 10) + 2)
        segments = course.raceSegments
        gates = Self.makeGates(course)
        banter.onMessage = { [weak self] m in self?.show(m) }
        banter.holding = { [weak self] in self?.shout != nil }
        // Gears in any ride but the ramp test.
        core.attach(gearsAllowed: { [weak self] in self?.workout?.isTest != true },
                    target: { [weak self] in self?.targetWatts ?? 0 }, retarget: { [weak self] in self?.updateTarget() })
        // Forks behind a workout's start were never ridden up to: they're settled quietly, on the planned road.
        for f in course.forks where f.start < startDistance { self.course = self.course.resolving(f.id, alt: false) }
        if startDistance > 0 { segments = self.course.raceSegments }
        updateStandings()
    }

    /// Power-up gates every 2.5 km of racing (`RouteDressing.powerUpGates`).
    nonisolated static func makeGates(_ course: Course) -> [Double] { RouteDressing.powerUpGates(course) }

    var gatePositions: [Double] { gates }
    /// There are power-ups to pick up on this ride.
    public var hasPowerUps: Bool { !gates.isEmpty || heldPowerUp != nil || activePowerUp != nil }
    var raceSegments: [RaceSegment] { segments }
    public var powerUpRemaining: Double? { activePowerUp.map { max($0.until - elapsed, 0) } }

    /// Segment record key, for personal bests: by the segment's place on the lap and road (`Course.segmentRecordKey`),
    /// so a climb keeps its key whatever was taken at the forks before it.
    func segmentKey(_ id: Int) -> String {
        guard let seg = segments.first(where: { $0.id == id }) else { return "\(course.recordKey)|seg\(id)" }
        return course.segmentRecordKey(seg)
    }
    /// Your best time on a segment before this ride.
    public func segmentBestTime(_ id: Int) -> Double? { priorSegments[segmentKey(id)] }

    /// Shows a notice for a few seconds. One of a `kind` (the camera's) takes the place of the one of its kind on screen,
    /// with its few seconds from now, so pressing the camera button again and again shows only the latest view.
    public func toast(_ title: String, _ detail: String? = nil, symbol: String, color: UInt32, kind: Toast.Kind? = nil) {
        var t = Toast(title: title, detail: detail, symbol: symbol, colorHex: color, kind: kind)
        if let kind, let i = toasts.firstIndex(where: { $0.kind == kind }) {
            // The same notice, changed where it is (keeping its place, so it doesn't slide out and in again).
            t.id = toasts[i].id
            toastTasks[t.id]?.cancel()
            toasts[i] = t
        } else {
            toasts.append(t)
            if toasts.count > 3 { toasts.removeFirst() }
        }
        let id = t.id
        toastTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.toasts.removeAll { $0.id == id }
            self?.toastTasks[id] = nil
        }
    }

    /// Closes a notice now (its × button).
    public func dismissToast(_ id: UUID) {
        toastTasks[id]?.cancel()
        toastTasks[id] = nil
        toasts.removeAll { $0.id == id }
    }

    /// Closes the rider's message now (the × on the bubble), and stops them mid-sentence if they're speaking.
    /// Later lines still come through.
    public func dismissMessage() {
        clearMessage?.cancel()
        clearMessage = nil
        banter.voice.stop()
        message = nil
    }

    /// Fires the held power-up.
    public func usePowerUp() {
        guard let p = heldPowerUp, activePowerUp == nil, phase == .racing else { return }
        heldPowerUp = nil
        activePowerUp = (p, elapsed + p.duration)
        powerUpsUsed += 1
        toast(p.title.uppercased(), p.blurb, symbol: p.symbol, color: p.colorHex)
    }

    /// Who's wearing which jersey: the KOM leader in polka dots, the sprint leader in green.
    public func jersey(for id: String) -> JerseyPattern? {
        if komHolder == id { return .polka }
        if sprintHolder == id { return .green }
        return nil
    }

    public var fieldSize: Int { bots.count + 1 }
    public var position: Int { standings.first { $0.isUser }?.position ?? 1 }
    var currentSegment: Segment { course.segment(at: distance) }
    /// Time left: on the clock for a ride or workout; for a race, the plan's time to the end at your pace.
    public var remainingTime: Double {
        if let planned = plannedSeconds { return max(planned - elapsed, 0) }
        return course.remainingTime(from: distance) * paceFactor
    }
    /// How your pace compares with the course's plan (the road's pace at your FTP) over the last stretch: 1 on the plan,
    /// 1.2 taking a fifth longer. The countdowns to the top of a climb, to the next one and to the line are the plan's
    /// time scaled by it, so they come true whether you ride the target, ride harder or easier by hand, or ride a trainer
    /// that doesn't hold a target.
    private(set) var paceFactor = 1.0
    @ObservationIgnored private var paceMark: (t: Double, d: Double)?
    @ObservationIgnored private var rollingSince: Double?

    /// The plan's time between two distances, at your pace.
    public func timeAtYourPace(from a: Double, to b: Double) -> Double {
        max(course.remainingTime(from: a) - course.remainingTime(from: b), 0) * paceFactor
    }

    /// Every 10 s of riding: the time it took against the time the plan gives that stretch, eased in. Not in the first
    /// 20 s after setting off or after a stop: that's getting up to speed, which the plan doesn't count, and it would
    /// make the countdowns half as long again at the start of every ride.
    private func updatePace() {
        guard isRunning, speed > 0.5 else { paceMark = nil; rollingSince = nil; return }
        let since = rollingSince ?? elapsed
        rollingSince = since
        guard elapsed - since >= 20 else { return }
        guard let m = paceMark else { paceMark = (elapsed, distance); return }
        let took = elapsed - m.t
        guard took >= 10 else { return }
        let planned = course.remainingTime(from: m.d) - course.remainingTime(from: distance)
        if planned > 1 { paceFactor = Self.easedPace(paceFactor, took: took, planned: planned) }
        paceMark = (elapsed, distance)
    }

    /// One update of the pace factor. Pure, so it can be tested.
    nonisolated static func easedPace(_ current: Double, took: Double, planned: Double) -> Double {
        let now = (took / max(planned, 1e-6)).clamped(0.5, 2)
        return current + (now - current) * 0.5
    }

    /// How long a ride on the clock runs: the workout as it now stands, or the ride's length.
    var plannedSeconds: Double? { workout?.duration ?? soloPlan.plannedSeconds }
    /// How far you've ridden (a workout can start partway round the lap).
    public var ridden: Double { distance - startDistance }
    /// Whether this ride is a race (rivals, standings, a finish line).
    public var isRace: Bool { mode == .race }
    /// The lap you're on (from 1) and, for a race, how many there are.
    public var lap: Int? { lapLength.map { Int(distance / max($0, 1)) + 1 } }
    /// The country you're riding through is Mars (Jezero's courses, the Tour of Velora's Martian stretch), by today's
    /// scenery plan at your place on the lap; without one, by the course's own country.
    public var onMars: Bool {
        guard let plan else { return course.request.design.lockedTo == [.mars] }
        let lap = max(lapLength ?? baseCourse.totalLength, 1)
        return plan.dominant(at: min(distance.truncatingRemainder(dividingBy: lap), baseCourse.totalLength)) == .mars
    }
    public var lapCount: Int? { mode == .race && lapLength != nil ? soloPlan.raceLaps : nil }
    /// The effort asked for now, as a fraction of FTP, before your harder/easier bias. On the road it follows the
    /// gradient where you are (`Course.targetPct(at:)`), smoothly, as the physics and the HUD do.
    var basePct: Double { workout.map { $0.pct(at: elapsed) } ?? course.targetPct(at: distance) }
    /// Workout mode: the step running now, and how long it has left.
    public var workoutStep: (index: Int, step: WorkoutStep, left: Double)? {
        guard let w = workout, !w.steps.isEmpty else { return nil }
        let i = w.stepIndex(at: elapsed)
        return (i, w.steps[i], max(w.starts[i] + w.steps[i].seconds - elapsed, 0))
    }
    /// Workout mode: "3, 2, 1" into the next effort.
    public var workoutCountdown: Int? {
        guard let w = workout, phase == .riding, let next = w.nextWork(after: elapsed) else { return nil }
        let dt = w.starts[next] - elapsed
        return dt > 0 && dt <= 3 ? Int(dt.rounded(.up)) : nil
    }
    /// Workout mode: this step is ridden free, the trainer out of ERG: a free ride or a test's long effort always, a
    /// sprint (a short free effort) when free sprints are on.
    public var isFreeStep: Bool {
        guard phase == .riding, let s = workoutStep?.step else { return false }
        return s.isFree && (soloPlan.freeSprints || !s.isShortFree)
    }
    /// Workout mode: the heart rate being held, if one is set and this isn't the test.
    var heartRateCap: Int? { workout.flatMap { $0.isTest ? nil : soloPlan.hrCap } }
    /// Workout mode: the heart-rate zone the step you're in is ridden in, in beats a minute, if it has one.
    var heartZoneRange: ClosedRange<Int>? {
        guard workout?.isTest != true, let z = workoutStep?.step.heartZone, let zone = HeartZone(rawValue: z) else { return nil }
        return zone.bpm(maxHR: profile.maxHR)
    }
    /// Whether the session can be changed now: a workout under way, not the test (which runs as it's written).
    public var canEditWorkout: Bool { phase == .riding && workout != nil && workout?.isTest != true }
    /// Going again and stretching steps add up to half an hour to a session, no more (the road is that long).
    static let maxAddedSeconds = 1800.0
    public var canRepeatEffort: Bool {
        canEditWorkout && addedSeconds < Self.maxAddedSeconds - 60 && (workout?.canRepeat(at: elapsed) ?? false)
    }
    public var canExtendStep: Bool { canEditWorkout && addedSeconds <= Self.maxAddedSeconds - 60 }
    /// Elimination: the next checkpoint ahead.
    public var nextEliminationPoint: Double? { nextElimination < eliminationPoints.count ? eliminationPoints[nextElimination] : nil }
    var isRunning: Bool { phase != .finished && !isPaused && !isAutoPaused && !awaitingWorld }

    /// The fork ahead, once it's about nine seconds away (never a mile out), until you've chosen or passed it.
    /// The route choice ahead, in Just Ride and workouts. A race has one set route: the main road at every fork.
    public var upcomingFork: CourseFork? {
        guard !isRace, phase != .finished, let f = course.nextFork(after: distance), !dismissedForks.contains(f.id) else { return nil }
        let gap = f.start - distance
        let window = max(80, min(speed, 18) * 9)
        return gap < window ? f : nil
    }

    /// Whole seconds to the junction at the current speed.
    public func secondsToFork(_ f: CourseFork) -> Int { max(Int(ceil((f.start - distance) / max(speed, 3))), 0) }

    /// Forks whose prompt has been answered (the prompt goes as soon as you choose).
    private(set) var dismissedForks = Set<Int>()

    public func takesAlternative(_ f: CourseFork) -> Bool { forkChoice[f.id] ?? false }

    /// Picks a branch for a fork you haven't reached yet. You can change your mind until the junction.
    public func choose(_ f: CourseFork, alternative: Bool) {
        guard course.forks.first(where: { $0.id == f.id })?.tookAlt == nil else { return }
        forkChoice[f.id] = alternative
        dismissedForks.insert(f.id)
    }

    /// Distance for drawing, extrapolated between ticks so 3D motion stays smooth.
    func displayDistance(_ d: Double, speed v: Double, now: Double) -> Double {
        guard isRunning else { return d }
        return min(d + v * min(now - lastTickUptime, 0.25) * timeScale, course.totalLength)
    }

    // MARK: Lifecycle

    /// Starts the ride's machinery (the trainer, the music, the voices loading). The ride itself waits for its world:
    /// the screen showing it calls `worldReady` once the world is built.
    public func start() {
        lastTick = ProcessInfo.processInfo.systemUptime
        lastTickUptime = lastTick
        awaitingWorld = true
        demoRide = hub.useDemo
        track = RideTrack(base: baseCourse, design: baseCourse.request.design)
        hub.onSample = { [weak self] in self?.tick() }
        // The bike's hooks; a Wattbike that has said which gear it's in: start there, as its own app does (`RideCore`).
        core.start(race: isRace, onBikeTarget: { [weak self] w in self?.adoptBikeTarget(w) })
        if settings.music != .spotify {
            // With the music off the engine still runs, quietly, for the crowds at the roadside.
            soundtrack.start(seed: course.request.seed, volume: settings.music == .soundtrack ? settings.musicVolume : 0.5,
                             music: settings.music == .soundtrack,
                             mood: course.request.design.theme?.music.flatMap { SongPlan.Mood(rawValue: $0.rawValue) })
        }
        banter.voice.onSpeaking = { [weak self] speaking in self?.soundtrack.duck(speaking) }
        if settings.voiceEnabled {
            // Kokoro loads (or, the first time, downloads) while the world builds; until it's ready the riders' lines
            // show in the chat without being spoken.
            let profiles = bots.map(\.profile)
            Task {
                if !KokoroVoices.shared.isReady { await KokoroVoices.shared.prepare(preloading: profiles) }
                await KokoroVoices.shared.warm(profiles + [CoachVoice.profile])
            }
        }
        if let skip = LaunchFlags.skipTo { fastForward(to: skip) }
        if let frac = LaunchFlags.skipFraction { fastForward(to: course.raceFinish * frac) }
        if let t = LaunchFlags.skipTime { fastForward(seconds: t) }
        if let m = LaunchFlags.skipToFork, let f = course.forks.first { fastForward(to: f.start - m) }
        if let m = LaunchFlags.skipToGate, let g = gates.first { fastForward(to: g - m) }
        if let m = LaunchFlags.skipToSegment, let seg = segments.first { fastForward(to: seg.start - m) }
        if let m = LaunchFlags.skipToBridge {
            let route = RouteMap.build(base: baseCourse, design: baseCourse.request.design)
            if let x = route.crossings.first(where: \.isBridge) { fastForward(to: x.highS - m) }
        }
        dayOrigin = elapsed
        updateTarget()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// The world is on screen: the ride starts now. Its start time is now, and the clock, the bots, the workout and
    /// auto-pause all run from here (the seconds spent building the world aren't ridden).
    public func worldReady() {
        guard awaitingWorld else { return }
        awaitingWorld = false
        startedAt = Date()
        lastTick = ProcessInfo.processInfo.systemUptime
        lastTickUptime = lastTick
        idleSince = nil
        if let text = LaunchFlags.message, let b = bots.first?.profile {
            show(ChatMessage(botID: b.id, name: b.name, emoji: b.emoji, colorHex: b.colorHex, text: text, ai: false))
        }
    }

    /// How many of the riders on a Just ride keep close to you: the drawing's to say, by what the device can draw. It changes only
    /// where they ride, never the shelter you get or your speed.
    public func keepClose(_ riders: Int) { company?.keep(near: riders, atOnce: awaitingWorld || elapsed == 0) }

    public func togglePause() {
        isPaused.toggle()
        if !isPaused { isAutoPaused = false; idleSince = nil }
        lastTick = ProcessInfo.processInfo.systemUptime
    }

    /// Stops the ride. Keeps what you've ridden so far.
    public func end() {
        guard phase != .finished else { return }
        // In the cool-down the race is over and won or lost: stopping there isn't stopping early.
        endedEarly = phase != .cooldown
        finish()
    }

    /// The ride got to its end: the line in a race (its cool-down is a bonus), the last second of a workout. Not for a
    /// ride ended before that, nor a rider knocked out of an elimination race.
    public var reachedTheEnd: Bool { (phase == .finished || phase == .cooldown) && !endedEarly && !knockedOut }
    private var knockedOut: Bool { eliminated["you"] != nil }

    func shutdown() {
        loop?.cancel()
        loop = nil
        hub.onSample = nil
        core.stop()
        // A line still being written when the ride closes isn't said over what comes next.
        banter.voice.enabled = false
        banter.voice.stop()
        coachVoice.stop()
        soundtrack.stop()
        if phase != .finished { hub.endERG() }
        // The voices' models go with the ride (still downloaded: the next voiced ride loads them again).
        Task { await KokoroVoices.shared.unload() }
    }

    // MARK: Harder / easier

    public func harder() { nudge(+settings.biasStep) }
    public func easier() { nudge(-settings.biasStep) }

    // MARK: Changing the workout

    /// Ends the step you're in now and starts the next (on the cool-down, ends the workout).
    public func skipStep() {
        guard canEditWorkout, let w = workout, let info = workoutStep else { return }
        setWorkout(w.skipping(at: elapsed))
        toast(tr("SKIPPED", comment: "Ride screen notice: you skipped a workout step (its name follows). Short."), info.step.title, symbol: "forward.end.fill", color: 0x22E4FF)
    }

    /// A minute more of the step you're in: a longer warm-up, more recovery, a longer cool-down.
    public func extendStep() {
        guard canExtendStep, let w = workout, let info = workoutStep else { return }
        setWorkout(w.extending(at: elapsed, by: 60))
        addedSeconds += 60
        toast("+1:00", info.step.title, symbol: "plus.circle.fill", color: 0x22E4FF)
    }

    /// One more of the effort you're in (or have just done), with its recovery.
    public func repeatEffort() {
        guard canRepeatEffort, let w = workout, let next = w.repeating(at: elapsed) else { return }
        addedSeconds += next.duration - w.duration
        setWorkout(next)
        toast(tr("ONE MORE", comment: "Ride screen notice: you added one more effort to the workout. Short."), tr("Another effort added after this"), symbol: "arrow.clockwise.circle.fill", color: 0xFFE45E)
    }

    /// Eases the rest of the session by 5% (the answer to the coach's offer when you're struggling).
    public func acceptEase() {
        easeOffered = false
        easeTask?.cancel()
        nudge(-0.05)
        digIns.removeAll()
        toast(tr("EASED 5%", comment: "Ride screen notice: the rest of the workout is 5 percent easier. Short."), tr("Tap + to bring it back up"), symbol: "arrow.down.circle.fill", color: 0x22E4FF)
    }

    public func declineEase() {
        easeOffered = false
        easeTask?.cancel()
    }

    /// The workout changed under the clock: the coach's calls are worked out again from now on.
    private func setWorkout(_ w: Workout) {
        workout = w
        coach = WorkoutCoach(w)
        gantryMarks = WorkoutGantry.marks(w)
        hints = coach.map { CoachHints($0, lastSaid: elapsed) }
        lastCoachClock = elapsed - 0.01
        offTargetSince = nil
        if phase == .riding, elapsed >= w.duration { finish() } else { updateTarget() }
    }

    /// ERG or GEARS (`ResistanceMode`, kept from ride to ride). ERG holds the plan's watts, and Harder and Easier move
    /// them; GEARS lets you choose the gear (`VirtualGears`) and the trainer resists like the road at your cadence in
    /// it. The gear shows in both. (`RideCore`.)
    public var resistanceMode: ResistanceMode { core.resistanceMode }
    public var gears: VirtualGears { core.gears }
    /// Harder and Easier: in ERG, on a trainer that takes a power target, and not in a race (ridden on the legs, by
    /// riding over the target) or the ramp test (ridden as it's written).
    public var canChooseIntensity: Bool { hub.ergReady && !isRace && workout?.isTest != true && resistanceMode == .erg }
    /// Gears: any trainer that takes a power target, in any ride but the ramp test.
    public var canUseGears: Bool { core.canUseGears }
    public var inGears: Bool { core.inGears }

    public func setResistance(_ m: ResistanceMode) { core.setResistance(m) }

    /// Up or down a gear (into GEARS if you were in ERG: shifting is choosing the gears). A Wattbike is told, so its
    /// own gear (its display, its shifter) stays with the app's.
    func shift(_ by: Int) { core.shift(by) }

    public func shiftUp() { shift(+1) }
    public func shiftDown() { shift(-1) }

    /// Back to the plan's watts in ERG: any Harder or Easier let go.
    public func autoIntensity() {
        bias = 0
        biasChangedAt = ProcessInfo.processInfo.systemUptime
        updateTarget()
    }

    private func nudge(_ step: Double) {
        // The ramp test is ridden as it's written, or it measures nothing.
        guard workout?.isTest != true else { return }
        if let takesNudge, takesNudge(step) { return }
        bias = ((bias + step) * 100).rounded() / 100
        bias = bias.clamped(-0.4, 0.4)
        biasChangedAt = ProcessInfo.processInfo.systemUptime
        updateTarget()
    }

    /// The bike's own shifters (a Wattbike's) moved its target: that's a shift. Which way it moved is the gear change,
    /// and a shift takes you into GEARS if you were in ERG. Harder and Easier stay the app's own.
    private func adoptBikeTarget(_ watts: Int) {
        guard canUseGears else { return }
        let was = inGears ? targetWatts : ergWatts
        guard let dir = VirtualGears.direction(from: was, to: watts) else { return }
        shift(dir)
    }

    /// How hard the music should drive: follows the effort you're asked for, not the terrain picture.
    private var musicIntensity: Double {
        if isPaused || isAutoPaused { return 0.1 }
        switch phase {
        case .neutral:
            return 0.28 + 0.14 * min(distance / max(course.raceStart, 1), 1)
        case .cooldown, .finished:
            return 0.18
        case .racing, .riding:
            let pct = basePct * (1 + bias)
            var i = interpolate(pct, [(0.5, 0.3), (0.62, 0.42), (0.72, 0.55), (0.85, 0.66), (0.95, 0.8), (1.05, 0.9), (1.2, 1.0)])
            if phase == .racing && course.raceFinish - distance < 800 { i = max(i, 0.92) }
            return i
        }
    }

    private func updateTarget() {
        guard phase != .finished else { return }
        // GEARS: what this gear at this cadence takes on this road, in the draft if you're in it.
        if inGears {
            let g = gears.target(cadence: cadence, grade: grade, mass: profile.systemMass, drag: max(1 - draftSaving, 0.4))
            targetWatts = Int(g.rounded())
            // A Wattbike rides its own gears, its shifter and gears setting the resistance (the target shown is what the
            // gear would take). Any other trainer: Bikar's gears, as a target (`RideCore.sendGears`).
            core.sendGears(grade: grade, target: targetWatts)
            return
        }
        let w = Int(plannedWatts.rounded())
        targetWatts = max(w, 30)
        // A free step lets go of ERG: the target is what to aim for, and the trainer rides like a road.
        if isFreeStep { hub.setFree(guide: targetWatts) } else { hub.setTarget(ergWatts) }
    }

    /// Holds your heart rate at the cap through the steady and easy parts of a workout by easing the power: down
    /// quickly when you're over, back up slowly once you're well under (heart rate lags the legs by half a minute).
    private func updateHeartHold(dt: Double) {
        // A step ridden in a heart-rate zone: the power follows your heart rate, both ways (`CoachHints.zoneFactor`).
        if let zone = heartZoneRange, let hr = heartRate, isRunning, !isFreeStep {
            hrFactor = CoachHints.zoneFactor(current: hrFactor, heartRate: hr, zone: zone, dt: dt)
            return
        }
        guard let cap = heartRateCap, let step = workoutStep?.step, SoloPlan.holdsHeartRate(step), let hr = heartRate, isRunning else {
            hrFactor = min(1, hrFactor + dt * 0.01)
            return
        }
        hrFactor = Self.heartFactor(current: hrFactor, heartRate: hr, cap: Double(cap), dt: dt)
    }

    /// Whether a rider who has stopped pedalling starts braking to a stop (then puts a foot down and the ride waits).
    /// After 3 s, unless the road is taking them downhill at speed: then they freewheel, as anyone would, and the
    /// physics carries them (gravity against the air, to a terminal speed) until the road levels out and they slow, or
    /// they've stopped pedalling for 20 s and have probably got off. Pure, so it can be tested.
    nonisolated static func brakesWhenIdle(idleFor: Double, grade: Double, speed: Double) -> Bool {
        guard idleFor > 3 else { return false }
        let freewheeling = grade < -2 && speed > 3
        return !freewheeling || idleFor > 20
    }

    /// One tick of the heart-rate hold. Pure, so it can be tested.
    nonisolated static func heartFactor(current: Double, heartRate: Double, cap: Double, dt: Double) -> Double {
        let over = heartRate - cap
        var next = current
        if over > 0.5 { next -= min(0.003 + over * 0.0012, 0.015) * dt }
        else if over < -4 { next += 0.002 * dt }
        return next.clamped(0.5, 1)
    }

    /// One tick of the ERG's judgement (see `ergAdjust`). Pure, so it can be tested: `dt` in seconds.
    nonisolated static func ergFactor(current: Double, cadence: Double, power: Double, target: Double, manual: Bool,
                          surgeHeld: Bool, dt: Double) -> Double {
        guard target > 0 else { return 1 }
        var want = 1.0
        // Cadence floor: under 70 rpm with the power short of the target, the target backs off (to 55% at 45 rpm);
        // between 70 and 76 it holds where it is, so it doesn't spring back and start the spiral again.
        if cadence > 5, cadence < 70, power < target * 0.98 {
            want = min(want, max(0.55, 0.55 + 0.45 * (cadence - 45) / 25))
        } else if cadence > 5, cadence < 76, current < 1 {
            want = current
        }
        // Surge follow (auto only): held more than 20% over the target for a while, the target comes up to meet you
        // (to +40%), and eases back down once you stop pushing above it.
        if !manual {
            if surgeHeld, power > target * current * 1.08 {
                want = max(want, min(power / target * 0.96, 1.4))
            } else if current > 1 {
                want = max(want, current)   // hold; the decay below brings it down
            }
        }
        // Eased: quickly down when it's a relief, slowly back up, and a gentle slide down off a surge.
        let rate: Double
        if want < current { rate = want < 1 ? 1.2 : 0.14 } else { rate = current < 1 ? 0.25 : 0.6 }
        var next = current + (want - current) * min(1, dt * rate)
        if current > 1, !(surgeHeld && power > target * current * 1.08) { next = max(1, current - dt * 0.05) }
        if abs(next - 1) < 0.01 { next = 1 }
        return next
    }

    private func updateErgSmarts(dt: Double, now: Double, rawPower: Double) {
        guard phase != .finished, !isPaused, !isAutoPaused, targetWatts > 0, hub.isConnected else { ergAdjust = 1; return }
        // A free step has no load to adjust, and the ramp test must hold its target to the end.
        if isFreeStep || workout?.isTest == true || inGears { ergAdjust = 1; surgeSince = nil; return }
        let over = rawPower / Double(targetWatts)
        if over > 1.2 { if surgeSince == nil { surgeSince = now } } else if over < 1.08 { surgeSince = nil }
        let surgeHeld = surgeSince.map { now - $0 > 1.5 } ?? false
        ergAdjust = Self.ergFactor(current: ergAdjust, cadence: cadence, power: rawPower, target: Double(targetWatts),
                                   // A workout's targets hold: a recovery stays a recovery however hard you push.
                                   manual: isManual || workout != nil, surgeHeld: surgeHeld, dt: dt)
    }

    // MARK: Tick

    func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let wall = now - lastTick
        guard wall >= 0.03 else { return }
        lastTick = now
        lastTickUptime = now
        let dt = min(wall, 2.0) * timeScale
        if phase == .finished { soundtrack.update(intensity: 0.15, cadence: nil) }

        let fresh = hub.isFresh
        if hub.useDemo { demoRide = true }
        let rawPower = fresh ? hub.power : 0
        cadence = fresh ? hub.cadence : 0
        heartRate = hub.heartRate
        updatePower3s(now, rawPower)
        guard phase != .finished else { return }
        // The world is still being built: the trainer's numbers show, and nothing else moves (`awaitingWorld`).
        if awaitingWorld {
            speed = 0
            return
        }
        // Capped as the ride's own time is: a minute asleep in the background isn't a minute over the heart-rate limit.
        updateErgSmarts(dt: min(wall, 2), now: now, rawPower: rawPower)
        updateHeartHold(dt: min(wall, 2))
        checkRamp(now, rawPower: rawPower, fresh: fresh)
        guard phase != .finished else { return }

        if settings.autoPause && !isPaused {
            if rawPower < 5 && cadence < 5 {
                if idleSince == nil { idleSince = now }
                // Stopped pedalling for 3 s: brake to a stop, then the rider puts a foot down and the ride waits
                // (no pause screen; pedal again to carry on). Downhill you freewheel instead, as on the road.
                if let s = idleSince, !isAutoPaused, Self.brakesWhenIdle(idleFor: now - s, grade: course.grade(at: distance), speed: speed) {
                    braking = speed > 0.3
                    if !braking { isAutoPaused = true }
                }
            } else {
                idleSince = nil
                braking = false
                if isAutoPaused && rawPower > 15 { isAutoPaused = false }
            }
        } else {
            braking = false
        }

        updateTarget()
        soundtrack.update(intensity: musicIntensity, cadence: settings.tempoFollowsCadence ? cadence : nil)
        soundtrack.crowd(isRunning ? crowdLevel : crowdLevel * 0.4)
        if isPaused || isAutoPaused || rampWaiting {
            speed = 0
            return
        }

        let steps = max(1, Int((dt / 0.1).rounded(.up)))
        let h = dt / Double(steps)
        for _ in 0..<steps where phase != .finished { advance(h, power: rawPower) }
        grade = course.grade(at: distance)
        updatePace()
        if LaunchFlags.climbLog { logClimb(power: rawPower) }
        accumulate(dt, power: rawPower)
        // The gantry where the workout's next stage begins, forecast from the clock and how fast you're going.
        if workout != nil, phase == .riding { gantryShown = gantry.update(gantryMarks, clock: elapsed, distance: distance) }
        updateUserAttack(now)
        if let a = activePowerUp, elapsed >= a.until { activePowerUp = nil }
        updateStandings()
        if !muted { checkBanter(); coachCalls(now) }
    }

    /// Where you are on the Earth each second, for the track Strava draws (`RideTrack`).
    @ObservationIgnored private var track: RideTrack?
    @ObservationIgnored private var climbLogRoute: RouteMap?
    @ObservationIgnored private var climbLogAt = -1.0

    /// `-bikar-climblog`: once a ride second, the gradient the physics used, the one the HUD shows, the slope of the 3D road
    /// under you, the trainer's target and what was last sent to it, your power and speed: a climb measured end to end.
    private func logClimb(power: Double) {
        guard elapsed - climbLogAt >= 1 else { return }
        climbLogAt = elapsed
        if climbLogRoute == nil { climbLogRoute = RouteMap.build(base: baseCourse, design: baseCourse.request.design) }
        guard let route = climbLogRoute else { return }
        let p = route.place(distance, in: course)
        let line = route.line(p.line)
        func h(_ s: Double) -> Double {
            var v = s
            if p.line < 0, route.wraps, line.length > 0 { v = v.truncatingRemainder(dividingBy: line.length); if v < 0 { v += line.length } }
            return Double(line.height(v))
        }
        // The 3D road is drawn `relief` times as steep as it rides (`RouteMap.relief`): its gradient as ridden.
        let road = (h(p.s + 10) - h(p.s - 10)) / 20 * 100 / route.relief
        let physics = course.grade(at: distance)
        print(String(format: "[climb] t=%.0f d=%.1f line=%d s=%.1f physics=%.2f hud=%.2f road3d=%.2f target=%d sent=%@ power=%.0f speed=%.2f",
                     elapsed, distance, p.line, p.s, physics, grade, road, ergWatts, hub.sentWatts.map { String($0) } ?? "-", power, speed * 3.6))
    }

    /// You're attacking when you've been well over target for a few seconds.
    private func updateUserAttack(_ now: Double) {
        guard phase == .racing, targetWatts > 0 else { userAttacking = false; return }
        if power3s > Double(targetWatts) * 1.25 && power3s > profile.ftp * 0.95 {
            if attackSince == nil { attackSince = now }
            if let s = attackSince, now - s > 6 { userAttacking = true }
        } else if power3s < Double(targetWatts) * 1.1 {
            attackSince = nil
            userAttacking = false
        }
    }

    private func advance(_ h: Double, power: Double) {
        let g = course.grade(at: distance)
        let riders = [RiderPosition(id: "you", distance: distance, speed: speed)]
            + (company.map { c in c.shelter.map { [RiderPosition(id: "wheel", distance: distance + $0, speed: c.speed)] } ?? [] }
               ?? bots.map { RiderPosition(id: $0.id, distance: $0.distance, speed: $0.speed) })
        var mass = profile.systemMass, drag = 1.0, boost = 1.0, reach = 9.0, draftBoost = 1.0
        if let a = activePowerUp {
            switch a.kind {
            case .feather: mass = max(mass - 15, 40)
            case .aero: drag = 0.75
            case .slipstream: reach = 15; draftBoost = 2
            case .nitro: boost = 1.12
            }
        }
        // No drafting in a workout: it's ridden to its watts, whoever's alongside.
        let draft = phase == .neutral || bots.isEmpty || workout != nil ? 1 : Drafting.drag(for: "you", at: distance, among: riders, reach: reach, boost: draftBoost)
        draftSaving = 1 - draft
        let was = speed
        speed = Physics.step(v: speed, power: power * boost, grade: g, mass: mass, dt: h, drag: draft * drag)
        if braking { speed = max(speed - 3.5 * h, 0) }
        let before = distance
        distance = min(distance + speed * h, course.totalLength)
        let rise = course.elevation(at: distance) - course.elevation(at: before)
        if rise > 0 { ascent += rise }
        let clockBefore = elapsed
        elapsed += h
        if let f = course.forks.first(where: { $0.tookAlt == nil && distance >= $0.start }) { takeFork(f) }

        switch phase {
        case .neutral:
            // Riding together in formation until the flag drops.
            let ramp = min(elapsed / 20, 1)
            for b in bots {
                b.distance = max(distance + b.formationOffset * ramp, 0)
                b.speed = speed
            }
            if distance >= course.raceStart { startRace() }
        case .riding where company != nil:
            // Just riding: the bunch round you, on legs of its own (`RideCompany`).
            company!.ride(you: (was, speed), power: power * boost, ftp: profile.ftp, mass: mass, drag: draft * drag,
                          grade: course.grade(at: (distance + company!.gap).clamped(0, course.totalLength)), braking: braking,
                          straight: track?.isStraight(from: distance - 10, for: max(speed, 5) * 16 + 40, in: course) ?? false, dt: h)
            for (i, b) in bots.enumerated() {
                b.distance = max(distance + company!.ahead(i, at: elapsed), 0)
                b.speed = company!.speed
                // At a fork they go the way you do.
                b.wrongWay = nil
            }
            userCrossings(from: before)
            if let planned = plannedSeconds, clockBefore < planned, elapsed >= planned { finish() }
            if distance >= course.totalLength { finish() }
        case .riding:
            // A group ride: the bunch rides with you, drifting about in its formation, and nobody races.
            let ramp = min(elapsed / 20, 1)
            // In a workout the bunch rides the efforts too: fall short of one and they ease up the road until you're
            // back on it.
            let short = workout != nil && workoutStep?.step.role == .work && !isFreeStep && targetWatts > 0
                && power3s < Double(targetWatts) * 0.85
            bunchLead = (bunchLead + (short ? 1.2 : -2.5) * h).clamped(0, 18)
            for b in bots {
                let sway = (LaunchFlags.bunch == nil ? 7 : 1) * sin(elapsed / 41 + b.formationOffset)
                b.distance = max(distance + (b.formationOffset + sway) * ramp + bunchLead, 0)
                b.speed = speed
            }
            if mode == .justRide { userCrossings(from: before) }
            if let planned = plannedSeconds, clockBefore < planned, elapsed >= planned { finish() }
            if distance >= course.totalLength { finish() }
        case .racing, .cooldown:
            raceTime += h
            markTrail()
            var ctx = BotRider.StepContext(course: course, ftp: profile.ftp, mass: profile.systemMass,
                                           difficulty: difficulty, raceTime: raceTime, userDistance: distance,
                                           finalSprint: true)
            ctx.riders = riders
            ctx.userAttacking = userAttacking
            ctx.segments = segments
            for b in bots {
                ctx.teammateDistance = b.profile.leadsOut.flatMap { mate in bots.first { $0.id == mate && $0.finishTime == nil }?.distance }
                let was = b.distance
                let hadFinished = b.finishTime != nil
                let attacked = b.step(h, ctx)
                if !hadFinished, b.finishTime != nil { crossedFinish(b.id) }
                let near = abs(b.distance - distance) < 200
                if attacked && near && !muted { banter.say(.attack, from: b.profile, context(for: b)) }
                if b.takeCoverEvent() && !muted { banter.say(.coverAttack, from: b.profile, context(for: b), force: true) }
                if b.takeLeadOutEvent() && !muted { banter.say(.leadOut, from: b.profile, context(for: b), force: true) }
                if b.mode == .cracked && botModes[b.id] != .cracked && near && !muted { banter.say(.cracked, from: b.profile, context(for: b)) }
                botModes[b.id] = b.mode
                if let p = b.usePowerUpIfSensible(ctx) {
                    if near && !muted { banter.say(.powerUp, from: b.profile, context(for: b, boost: p.title)) }
                }
                botCrossings(b, from: was)
            }
            userCrossings(from: before)
            if phase == .racing && before < course.raceFinish && distance >= course.raceFinish {
                userFinishTime = raceTime - (distance - course.raceFinish) / max(speed, 0.1)
                phase = .cooldown
                activeSegment = nil
                crossedFinish("you")
                userCrossedLine()
            }
            if phase == .racing { checkElimination() }
            if distance >= course.totalLength { finish() }
        case .finished:
            break
        }
    }

    /// You've reached a junction: the course follows your choice. If you took the alternative, riders
    /// already up the other branch have to turn round and come after you.
    private func takeFork(_ f: CourseFork) {
        let alt = forkChoice[f.id] ?? false
        course = course.resolving(f.id, alt: alt)
        lastFork = (f, alt, elapsed)
        segments = course.raceSegments
        activeSegment = nil
        var turned: [BotRider] = []
        if alt {
            forksTakenAlt += 1
            let delta = f.altLength - f.mainLength
            gates = gates.map { $0 > f.start ? $0 + delta : $0 }
            eliminationPoints = eliminationPoints.map { $0 > f.start ? $0 + delta : $0 }
            for b in bots {
                if b.distance > f.start && b.distance < f.start + f.mainLength { turned.append(b) }
                b.reroute(fork: f, newLength: course.totalLength)
            }
            var trail = [Double](repeating: .nan, count: Int(course.totalLength / 10) + 2)
            for i in 0..<min(trail.count, userTrail.count) where Double(i) * 10 < f.start { trail[i] = userTrail[i] }
            userTrail = trail
            trailIndex = min(trailIndex, trail.count - 1)
            updateStandings()
        }
        guard !muted else { return }
        let title = alt ? f.altTitle : f.mainTitle
        let route = title == "HILLS" ? "the hills" : title == "FLATS" ? "the flats" : "the " + title.capitalized
        if let b = turned.randomElement() {
            banter.say(.turnAround, from: b.profile, context(for: b, route: route), force: true)
        } else if let b = pickBot() {
            banter.say(.routeChoice, from: b.profile, context(for: b, route: route))
        }
    }

    // MARK: Gates and segments

    private func userCrossings(from before: Double) {
        guard phase == .racing || (phase == .riding && mode == .justRide) else { return }
        // Power-up gates.
        while gateIndex < gates.count, distance >= gates[gateIndex] {
            gateIndex += 1
            if before < gates[gateIndex - 1] {
                let p = PowerUp.allCases.randomElement()!
                heldPowerUp = p
                toast(tr("POWER-UP: \(p.title.uppercased())", comment: "Ride screen notice: you picked up a power-up; its name follows. Short."),
                      tr("Tap the boost button to use it"), symbol: p.symbol, color: p.colorHex)
            }
        }
        // Segment entry and exit.
        for seg in segments {
            if phase == .racing && before < seg.end && distance >= seg.end { scoreBanner(seg, rider: "you") }
            if before < seg.start && distance >= seg.start {
                activeSegment = (seg, segmentClock - (distance - seg.start) / max(speed, 0.1))
            }
            if before < seg.end && distance >= seg.end, let a = activeSegment, a.seg.id == seg.id {
                let t = segmentClock - (distance - seg.end) / max(speed, 0.1) - a.startTime
                activeSegment = nil
                recordSegment(seg, rider: "you", time: t)
                let others = segTimes[seg.id]?.filter { $0.key != "you" } ?? [:]
                let leader = others.min { $0.value < $1.value }
                let prior = priorSegments[segmentKey(seg.id)]
                let result = SegmentResult(id: seg.id, kind: seg.kind, name: seg.name, time: t, previousBest: prior,
                                           leaderName: leader.flatMap { l in bots.first { $0.id == l.key }?.profile.short },
                                           leaderTime: leader?.value, wonOverall: leader.map { t < $0.value } ?? (mode == .race))
                lastSegmentResult = (result, elapsed)
                let pb = prior.map { t < $0 } ?? false
                toast(seg.kind == .kom ? tr("KOM · \(Format.clock(t))", comment: "Ride screen notice: your time on a timed climb (King of the Mountains). Short.")
                                       : tr("SPRINT · \(Format.clock(t))", comment: "Ride screen notice: your time on a timed sprint. Short."),
                      pb ? tr("New personal best!") : (prior.map { tr("PB \(Format.clock($0))", comment: "Segment card: your personal best (PB) time on this climb or sprint. Short.") } ?? seg.name),
                      symbol: seg.kind == .kom ? "mountain.2.fill" : "bolt.fill", color: pb ? 0xFFE45E : 0x22E4FF)
            }
        }
    }

    private func botCrossings(_ b: BotRider, from before: Double) {
        guard b.finishTime == nil || b.distance <= course.raceFinish + 50 else { return }
        var gi = botGateIndex[b.id] ?? 0
        while gi < gates.count, b.distance >= gates[gi] {
            if before < gates[gi], Bool.random() { b.give(PowerUp.allCases.randomElement()!) }
            gi += 1
        }
        botGateIndex[b.id] = gi
        for seg in segments where before < seg.end && b.distance >= seg.end {
            if eliminated[b.id] == nil { scoreBanner(seg, rider: b.id) }
            let entry = b.timeAt(seg.start)
            guard !entry.isNaN else { continue }
            recordSegment(seg, rider: b.id, time: raceTime - entry)
        }
    }

    private func recordSegment(_ seg: RaceSegment, rider: String, time: Double) {
        segTimes[seg.id, default: [:]][rider] = time
        // Leader's jerseys are won against rivals: a ride on your own just times your personal bests.
        guard mode == .race else { return }
        let wasKOM = komHolder, wasSprint = sprintHolder
        refreshHolders()
        for (kind, was, now) in [(RaceSegment.Kind.kom, wasKOM, komHolder), (.sprint, wasSprint, sprintHolder)] where seg.kind == kind && was != now {
            guard let now else { continue }
            if now == "you" {
                toast(kind == .kom ? tr("KOM JERSEY IS YOURS", comment: "Ride screen notice: you now wear the climbers' leader's jersey. Short.")
                                   : tr("SPRINT JERSEY IS YOURS", comment: "Ride screen notice: you now wear the sprinters' leader's jersey. Short."),
                      tr("Fastest on \(seg.name)", comment: "Ride screen notice: %@ is the name of a timed climb or sprint."), symbol: kind == .kom ? "mountain.2.fill" : "bolt.fill", color: kind == .kom ? 0xE0203A : 0x3DFF9A)
                if let was, let loser = bots.first(where: { $0.id == was }), !muted {
                    banter.say(.segmentLost, from: loser.profile, context(for: loser, segment: seg.name), force: true)
                }
            } else if let b = bots.first(where: { $0.id == now }) {
                toast(kind == .kom ? tr("\(b.profile.short.uppercased()) TAKES THE KOM JERSEY", comment: "Ride screen notice: a rival (their name) now wears the climbers' leader's jersey. Short.")
                                   : tr("\(b.profile.short.uppercased()) TAKES THE SPRINT JERSEY", comment: "Ride screen notice: a rival (their name) now wears the sprinters' leader's jersey. Short."),
                      seg.name, symbol: "tshirt.fill", color: UInt32(b.profile.colorHex))
                if was == "you", !muted { banter.say(.segmentTaken, from: b.profile, context(for: b, segment: seg.name), force: true) }
            }
        }
    }

    /// The leader for each jersey is the fastest rider on the most recent segment of that kind that has times.
    private func refreshHolders() {
        for kind in [RaceSegment.Kind.kom, .sprint] {
            let latest = segments.filter { $0.kind == kind && !(segTimes[$0.id]?.isEmpty ?? true) }.max { $0.start < $1.start }
            let holder = latest.flatMap { segTimes[$0.id]?.min { $0.value < $1.value }?.key }
            if kind == .kom { komHolder = holder } else { sprintHolder = holder }
        }
    }

    /// Final segment results, from everyone's times.
    var segmentResults: [SegmentResult] {
        segments.compactMap { seg in
            guard let mine = segTimes[seg.id]?["you"] else { return nil }
            let others = segTimes[seg.id]?.filter { $0.key != "you" } ?? [:]
            let leader = others.min { $0.value < $1.value }
            return SegmentResult(id: seg.id, kind: seg.kind, name: seg.name, time: mine, previousBest: priorSegments[segmentKey(seg.id)],
                                 leaderName: leader.flatMap { l in bots.first { $0.id == l.key }?.profile.short },
                                 leaderTime: leader?.value, wonOverall: leader.map { mine < $0.value } ?? (mode == .race))
        }
    }

    private func startRace() {
        phase = .racing
        raceTime = 0
        for b in bots { b.speed = speed; b.markTrail(raceTime: 0) }
        markTrail()
        if !muted, let b = bots.randomElement() { banter.say(.start, from: b.profile, context(for: b), force: true) }
    }

    private func userCrossedLine() {
        updateStandings()
        guard !muted else { return }
        if position == 1 {
            if let loser = bots.randomElement() { banter.say(.lostToYou, from: loser.profile, context(for: loser), force: true) }
        } else if let winner = bots.filter({ $0.finishTime != nil }).min(by: { $0.finishTime! < $1.finishTime! }) {
            banter.say(.beatYou, from: winner.profile, context(for: winner), force: true)
        }
    }

    private func finish() {
        guard phase != .finished else { return }
        closeRep()
        if workout?.isTest == true, ftpEstimate == nil, rampReached { ftpEstimate = rampEstimate() }
        phase = .finished
        hub.endERG()
        updateStandings()
        loop?.cancel()
        onFinished?()
    }

    private func markTrail() {
        let i = min(Int(distance / 10), userTrail.count - 1)
        guard i > trailIndex else { return }
        for k in max(trailIndex + 1, 0)...i { userTrail[k] = raceTime }
        trailIndex = i
    }

    private func updatePower3s(_ now: Double, _ p: Double) {
        powerWindow.append((now, p))
        powerWindow.removeAll { now - $0.t > 3 / timeScale }
        power3s = powerWindow.reduce(0) { $0 + $1.p } / Double(max(powerWindow.count, 1))
    }

    private func accumulate(_ dt: Double, power: Double) {
        core.record(dt, power: power, cadence: cadence, heartRate: heartRate, sample: { p, c in
            var sample = RideSample(t: elapsed, p: Int(p.rounded()), c: Int(c.rounded()),
                                    hr: heartRate.map { Int($0.rounded()) }, v: speed, d: ridden,
                                    e: course.elevation(at: distance), tw: targetWatts)
            if let place = track?.coordinate(distance: distance, in: course) { (sample.lat, sample.lon) = (place.x, place.y) }
            return sample
        }, second: { p, c, windows in
            trackRecords(windows)
            scoreInterval(p, cadence: c)
        })
    }

    private static let recordNames: [Int: String] = [5: "5 second", 30: "30 second", 60: "1 minute", 300: "5 minute", 1200: "20 minute", 3600: "1 hour"]

    /// A power record's length as the notice shows it, in the rider's language (`recordNames` are for the riders' lines).
    private static func recordTitle(_ w: Int) -> String {
        switch w {
        case 5: tr("5 SECOND", comment: "A power record's length, in NEW 5 SECOND RECORD. Short, in capitals.")
        case 30: tr("30 SECOND", comment: "A power record's length, in NEW 30 SECOND RECORD. Short, in capitals.")
        case 60: tr("1 MINUTE", comment: "A power record's length, in NEW 1 MINUTE RECORD. Short, in capitals.")
        case 300: tr("5 MINUTE", comment: "A power record's length, in NEW 5 MINUTE RECORD. Short, in capitals.")
        case 1200: tr("20 MINUTE", comment: "A power record's length, in NEW 20 MINUTE RECORD. Short, in capitals.")
        case 3600: tr("1 HOUR", comment: "A power record's length, in NEW 1 HOUR RECORD. Short, in capitals.")
        default: tr("\(w) S", comment: "A power record's length in seconds, in NEW 45 S RECORD. Very short, in capitals.")
        }
    }

    /// Shouts when you beat an old record: each window's average power ending this second (the bests are kept by
    /// `RideCore.record`).
    private func trackRecords(_ windows: [(window: Int, average: Double)]) {
        for (w, avg) in windows {
            if let prior = priorPower[w], avg > prior + 1, !prAnnounced.contains(w), !muted {
                prAnnounced.insert(w)
                let name = Self.recordNames[w] ?? "\(w) s"
                toast(tr("NEW \(Self.recordTitle(w)) RECORD", comment: "Ride screen notice: you beat a power record; %@ is how long it's over (5 SECOND, 20 MINUTE). Short."),
                      tr("\(Int(avg.rounded())) W, was \(Int(prior.rounded())) W", comment: "Ride screen notice: your new best average power in watts, and the old one."),
                      symbol: "bolt.heart.fill", color: 0xFFE45E)
                if let b = pickBot() { banter.say(.yourPR, from: b.profile, context(for: b, record: name)) }
            }
        }
    }

    /// One effort as it's ridden, second by second.
    struct RepTally {
        var on = 0.0, total = 0.0
        var power = 0.0, peak = 0.0
        var cadence = 0.0, cadenceSeconds = 0.0, cadenceOn = 0.0
        var heart = 0.0, heartSeconds = 0.0
        var target = 0.0
        var label: String?
        var planned: Double?
        var cadenceTarget: Int?
        var free = false

        /// The score, or nil for an effort abandoned almost at once (skipped as it began).
        func score(rep: Int) -> IntervalScore? {
            guard total > 0, free || total >= min(10, planned ?? 10) else { return nil }
            let avg = power / total, aim = target / total
            var s = IntervalScore(rep: rep, onTarget: free ? min(avg / max(aim, 1), 1) : on / total)
            s.label = label
            s.seconds = total
            s.target = aim
            s.avgPower = avg
            s.peakPower = peak
            s.avgCadence = cadenceSeconds > 0 ? cadence / cadenceSeconds : nil
            s.avgHR = heartSeconds > 0 ? heart / heartSeconds : nil
            s.cadenceTarget = cadenceTarget
            s.cadenceOn = cadenceTarget != nil && cadenceSeconds > 0 ? cadenceOn / cadenceSeconds : nil
            s.free = free ? true : nil
            return s
        }
    }

    /// Interval reps score by the share of seconds within ±5% of target; a free sprint, by its power against the
    /// power to aim for. A workout's efforts also keep their power, cadence and heart rate for the summary.
    private func scoreInterval(_ p: Double, cadence c: Double) {
        let rep: Int?
        var step: WorkoutStep?
        if let s = workoutStep?.step {
            // A workout scores each effort of half a minute or more, and every free sprint.
            rep = s.role == .work && (s.seconds >= 30 || s.isFree) ? s.work : nil
            step = s
        } else {
            rep = course.feature(containing: distance).flatMap { $0.kind == .effort ? $0.rep : nil }
        }
        if lastRep != rep { closeRep() }
        lastRep = rep
        guard let rep, phase == .racing || (phase == .riding && workout != nil), targetWatts > 0 else { repOnTarget = nil; return }
        var acc = repAccum[rep] ?? RepTally()
        let target = Double(targetWatts)
        acc.total += 1
        acc.power += p
        acc.peak = max(acc.peak, p)
        acc.target += target
        if abs(p - target) <= target * 0.05 { acc.on += 1 }
        if c > 0 {
            acc.cadence += c
            acc.cadenceSeconds += 1
            if let want = step?.cadence, abs(c - Double(want)) <= 8 { acc.cadenceOn += 1 }
        }
        if let hr = heartRate, hr > 0 { acc.heart += hr; acc.heartSeconds += 1 }
        if let step {
            acc.label = step.label
            acc.planned = step.seconds
            acc.cadenceTarget = step.cadence
            acc.free = isFreeStep
        }
        repAccum[rep] = acc
        repOnTarget = acc.free ? nil : acc.on / acc.total
    }

    /// The effort just ended (or the ride did): its score goes on the list.
    private func closeRep() {
        guard let last = lastRep, let acc = repAccum[last] else { return }
        intervalScores.removeAll { $0.rep == last }
        if var score = acc.score(rep: last) {
            // Kept from the first time the effort closes (this runs again when the ride ends).
            score.endedAt = repEnds[last] ?? elapsed
            repEnds[last] = score.endedAt
            intervalScores.append(score)
            intervalScores.sort { $0.rep < $1.rep }
        }
    }

    // MARK: The ramp test

    /// Whether the test got as far as the ramp.
    private var rampReached: Bool {
        guard let w = workout, let first = w.steps.firstIndex(where: { $0.role == .ramp }) else { return false }
        return elapsed > w.starts[first] + 60
    }

    /// Your threshold from the best minute so far, if there's a minute of riding to go on.
    private func rampEstimate() -> Double? {
        guard let best = powerBests[60], best >= 60 else { return nil }
        return Workout.rampThreshold(bestMinute: best)
    }

    /// The ramp ends when you stop, or can't hold the target: five seconds well under it (or under 50 rpm) is the end
    /// (`RampWatch`).
    private func checkRamp(_ now: Double, rawPower: Double, fresh: Bool) {
        rampWaiting = false
        guard let w = workout, w.isTest, phase == .riding, !isPaused, let info = workoutStep, info.step.role == .ramp, targetWatts > 0 else {
            rampWatch = RampWatch()
            return
        }
        switch rampWatch.check(at: now, fresh: fresh, power3s: power3s, power: rawPower, cadence: cadence,
                               target: Double(targetWatts), timeScale: timeScale) {
        case .riding: return
        case .waiting: rampWaiting = true; return
        case .over: break
        }
        rampWatch = RampWatch()
        rampOver = true
        ftpEstimate = rampReached ? rampEstimate() : nil
        isAutoPaused = false
        idleSince = nil
        setWorkout(w.endingRamp(at: elapsed))
        if let ftp = ftpEstimate {
            say(WorkoutCoach.Call(text: "THAT'S THE TEST", detail: "Your threshold: \(Int(ftp)) W · spin easy", style: .done,
                                  spoken: "That's the test. Your threshold is \(Int(ftp)) watts. Spin easy now."))
        } else {
            say(WorkoutCoach.Call(text: "TEST STOPPED", detail: "Too short to measure. Spin easy", style: .relax, spoken: "Test stopped. Spin easy."))
        }
    }

    // MARK: Standings

    private func gap(for b: BotRider) -> Double? {
        guard mode == .race, phase != .neutral else { return nil }
        if let bf = b.finishTime, let uf = userFinishTime { return uf - bf }
        if b.distance >= distance {
            let t = b.timeAt(distance)
            return t.isNaN ? nil : raceTime - t
        }
        let t = userTrail[min(Int(b.distance / 10), userTrail.count - 1)]
        return t.isNaN ? nil : -(raceTime - t)
    }

    private func updateStandings() {
        let scoring = mode == .race && soloPlan.raceFormat == .points
        var rows = bots.map { b in
            Standing(id: b.id, name: b.profile.short, emoji: b.profile.emoji, colorHex: b.profile.colorHex, isUser: false,
                     distance: b.distance, gap: gap(for: b), finishTime: b.finishTime, position: 0,
                     mode: b.mode, jersey: jersey(for: b.id), drafting: b.drafting,
                     points: scoring ? points[b.id, default: 0] : nil, out: eliminated[b.id] != nil)
        }
        rows.append(Standing(id: "you", name: profile.name.isEmpty ? "You" : profile.name, emoji: "🫵", colorHex: 0x22E4FF,
                             isUser: true, distance: distance, gap: mode != .race || phase == .neutral ? nil : 0,
                             finishTime: userFinishTime, position: 0, mode: nil, jersey: jersey(for: "you"), drafting: draftSaving > 0.03,
                             points: scoring ? points["you", default: 0] : nil, out: eliminated["you"] != nil))
        func onRoad(_ a: Standing, _ b: Standing) -> Bool {
            switch (a.finishTime, b.finishTime) {
            case let (x?, y?): return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.distance > b.distance
            }
        }
        rows.sort { a, b in
            // Elimination: riders still in, then the eliminated, last out first.
            if a.out != b.out { return !a.out }
            if a.out { return (eliminated[a.id] ?? 0) < (eliminated[b.id] ?? 0) }
            if scoring, a.points != b.points { return (a.points ?? 0) > (b.points ?? 0) }
            return onRoad(a, b)
        }
        for i in rows.indices { rows[i].position = i + 1 }
        standings = rows
    }

    // MARK: Race formats

    /// Points race: points for the first four over a sprint or summit line.
    private func scoreBanner(_ seg: RaceSegment, rider: String) {
        guard mode == .race, soloPlan.raceFormat == .points else { return }
        var order = bannerOrder[seg.id] ?? []
        guard !order.contains(rider) else { return }
        order.append(rider)
        bannerOrder[seg.id] = order
        let table = RaceFormat.bannerPoints
        guard order.count <= table.count else { return }
        let pts = table[order.count - 1]
        points[rider, default: 0] += pts
        if rider == "you", !muted {
            toast(seg.kind == .kom ? tr("+\(pts) POINTS · SUMMIT", comment: "Ride screen notice in a points race: the points you scored at the top of a climb. Short.")
                                   : tr("+\(pts) POINTS · SPRINT", comment: "Ride screen notice in a points race: the points you scored at a sprint. Short."),
                  tr("\(Format.ordinal(order.count)) over the line · \(points["you", default: 0]) points", comment: "Ride screen notice in a points race: your place over the line (3rd), then your points so far."),
                  symbol: "star.circle.fill", color: 0xFFE45E)
        }
    }

    /// Someone crossed the finish line: in a points race, the first four score double.
    private func crossedFinish(_ rider: String) {
        guard !finishOrder.contains(rider) else { return }
        finishOrder.append(rider)
        guard mode == .race, soloPlan.raceFormat == .points else { return }
        let table = RaceFormat.finishPoints
        if finishOrder.count <= table.count { points[rider, default: 0] += table[finishOrder.count - 1] }
    }

    /// Elimination: once all but one of the riders still in have passed the next checkpoint, the last one is out.
    private func checkElimination() {
        guard let mark = nextEliminationPoint else { return }
        let alive: [(id: String, d: Double)] = [("you", distance)] + bots.filter { eliminated[$0.id] == nil }.map { ($0.id, $0.distance) }
        guard alive.count > 2 else { return }
        let behind = alive.filter { $0.d < mark }
        guard behind.count <= 1 else { return }
        // Nobody behind: the whole bunch crossed together, and the last of them is out.
        guard let out = behind.first ?? alive.min(by: { $0.d < $1.d }) else { return }
        nextElimination += 1
        let place = alive.count
        eliminated[out.id] = place
        updateStandings()
        if out.id == "you" {
            userFinishTime = raceTime
            toast(tr("ELIMINATED", comment: "Ride screen notice: you're out of an elimination race. Short."),
                  tr("Out at checkpoint \(nextElimination) · \(Format.ordinal(place))", comment: "Ride screen notice: the checkpoint you were knocked out at, then your final place (5th)."), symbol: "person.fill.xmark", color: 0xFF3D8B)
            if !muted, let b = bots.filter({ eliminated[$0.id] == nil }).randomElement() {
                banter.say(.beatYou, from: b.profile, context(for: b), force: true)
            }
            finish()
        } else if let b = bots.first(where: { $0.id == out.id }) {
            let left = alive.count - 1
            toast(tr("\(b.profile.short.uppercased()) IS OUT", comment: "Ride screen notice: a rival (their name) is knocked out of an elimination race. Short."),
                  left > 2 ? tr("\(left) riders left", comment: "Ride screen notice in an elimination race: how many riders are still in.") : tr("Two left: sprint for the line!"),
                  symbol: "person.fill.xmark", color: UInt32(b.profile.colorHex))
            if !muted { banter.say(.cracked, from: b.profile, context(for: b), force: true) }
        }
    }

    // MARK: Workout coach

    /// The coach's calls that fell due since the last tick: the workout's script, and nothing else (it never shouts at
    /// you for being off the target). Underneath, it watches the efforts: fall well short of one for a while, twice
    /// inside ten minutes, and it offers to ease the session.
    private func coachCalls(_ now: Double) {
        guard let coach, phase == .riding else { return }
        for call in coach.calls(from: lastCoachClock, to: elapsed) { say(call) }
        lastCoachClock = elapsed
        coachHint()
        guard let info = workoutStep, workout?.isTest != true, targetWatts > 0, power3s > 0 else { offTargetSince = nil; return }
        let step = info.step
        let free = isFreeStep
        if step.role == .work && !free && power3s < Double(targetWatts) * 0.85 && info.left > 8 {
            if offTargetSince == nil { offTargetSince = now }
            if let since = offTargetSince, now - since > 8, now - lastShortfall > 30 {
                lastShortfall = now
                noteStruggle()
            }
        } else {
            offTargetSince = nil
        }
        // A cadence that has collapsed under the load is the other sign the session is too hard today.
        if step.role == .work, !free, ergAdjust < 0.8 { noteStruggle(weight: 2) }
    }

    /// You fell short of an effort: twice inside ten minutes and the screen offers to ease the rest by 5%.
    private func noteStruggle(weight: Int = 1) {
        guard !easeOffered, bias > -0.3, elapsed - lastEaseOffer > 300 else { return }
        digIns = digIns.filter { elapsed - $0 < 600 } + Array(repeating: elapsed, count: weight)
        guard digIns.count >= 2 else { return }
        digIns.removeAll()
        lastEaseOffer = elapsed
        easeOffered = true
        easeTask?.cancel()
        easeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled else { return }
            self?.easeOffered = false
        }
    }

    /// The coach's live hint, if one is due (`CoachHints`): what's next where the script is quiet, the cadence, and,
    /// when nothing holds the power for you, pacing. Rare by design, and never over the script.
    private func coachHint() {
        guard var h = hints, workout?.isTest != true else { return }
        let held = hub.ergReady && !inGears && !isFreeStep
        let hint = h.update(.init(clock: elapsed, power: power3s, cadence: cadence, target: plannedWatts, held: held))
        hints = h
        if let hint { say(hint.call) }
    }

    private func say(_ call: WorkoutCoach.Call) {
        hints?.heard(at: elapsed)
        let s = Shout(call: call)
        shout = s
        if let line = call.spoken, settings.voiceEnabled { coachVoice.say(line, volume: Float(settings.voiceVolume)) }
        shoutTask?.cancel()
        shoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(call.style == .done ? 6 : 3.5))
            guard !Task.isCancelled, self?.shout?.id == s.id else { return }
            self?.shout = nil
            // A rider's line that waited for the call follows it, after a breath.
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled, self?.shout == nil else { return }
            self?.banter.releaseWaiting()
        }
    }

    // MARK: Banter

    private func context(for b: BotRider?, route: String? = nil, segment: String? = nil, boost: String? = nil, record: String? = nil) -> BanterContext {
        let feature = course.nextFeature(after: distance)
        let place = plan.map { "\($0.dominant(at: min(distance, baseCourse.totalLength)).title.lowercased()) at \($0.time.rawValue)\($0.weather == .rain ? ($0.isMars ? " in a dust storm" : " in the rain") : "")" }
        return BanterContext(user: profile.name.isEmpty ? "mate" : profile.name, route: route, segmentName: segment, boost: boost, record: record, place: place,
                             gapSeconds: b.flatMap { gap(for: $0) },
                             grade: feature?.avgGrade ?? grade,
                             length: feature?.length,
                             cadence: Int(cadence.rounded()),
                             watts: Int(power3s.rounded()),
                             left: phase == .racing ? max(course.raceFinish - distance, 0) : nil,
                             position: position, field: fieldSize, units: settings.units, racing: phase == .racing)
    }

    /// Weighted pick: nearby riders and chatty personalities speak more.
    private func pickBot(_ weight: (BotRider) -> Double = { _ in 1 }) -> BotRider? {
        let weighted = bots.map { b -> (BotRider, Double) in
            let near = abs(b.distance - distance) < 300 ? 2.0 : 1.0
            return (b, max(weight(b), 0) * near * (0.3 + b.profile.chattiness))
        }
        let total = weighted.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return nil }
        var r = Double.random(in: 0..<total)
        for (b, w) in weighted { r -= w; if r <= 0 { return b } }
        return weighted.last?.0
    }

    private func checkBanter() {
        let now = ProcessInfo.processInfo.systemUptime

        if phase == .neutral || (phase == .riding && !bots.isEmpty) {
            if elapsed > 10 && flags.insert("w1").inserted, let b = pickBot() { banter.say(.warmup, from: b.profile, context(for: b), force: true) }
            if elapsed > 110 && flags.insert("w2").inserted, let b = pickBot() { banter.say(.warmup, from: b.profile, context(for: b)) }
        }

        // A workout with the bunch: they have something to say going into the big efforts and coming out of them.
        if phase == .riding, let w = workout, !w.isTest, !bots.isEmpty, let info = workoutStep, info.index != banterStep {
            let was = banterStep >= 0 && banterStep < w.steps.count ? w.steps[banterStep] : nil
            banterStep = info.index
            let s = info.step
            if s.role == .work, s.rep == 1 || s.seconds >= 180 || s.work == w.workCount,
               let b = pickBot({ $0.profile.specialty == .sprinter && s.cue == .sprint ? 3 : 1 }) {
                banter.say(.effortStart, from: b.profile, context(for: b))
            } else if let was, was.role == .work, s.role != .work, was.isLastRepOfSet || was.seconds >= 180, let b = pickBot() {
                banter.say(.effortEnd, from: b.profile, context(for: b))
            }
        }

        if phase == .racing {
            for b in bots where b.finishTime == nil {
                let diff = b.distance - distance
                let was = aheadOf[b.id] ?? (diff > 0)
                var isAhead = was
                if diff > 2 { isAhead = true } else if diff < -2 { isAhead = false }
                aheadOf[b.id] = isAhead
                if isAhead != was && now - (lastPass[b.id] ?? -1000) > 25 {
                    lastPass[b.id] = now
                    banter.say(isAhead ? .passedYou : .youPassed, from: b.profile, context(for: b))
                }
            }

            if let f = course.nextFeature(after: distance), f.kind == .climb, f.start - distance < 250,
               announced.insert(f.id).inserted,
               let b = pickBot({ [.climber, .puncheur].contains($0.profile.specialty) ? 3 : 1 }) {
                banter.say(.climbAhead, from: b.profile, context(for: b))
            }

            if let f = course.nextFork(after: distance), f.start - distance < 650, flags.insert("fork\(f.id)").inserted,
               let b = pickBot() {
                banter.say(.forkAhead, from: b.profile, context(for: b))
            }

            let effort = course.feature(containing: distance).flatMap { $0.kind == .effort ? $0.id : nil }
            if effort != currentEffort {
                if effort != nil, let b = pickBot({ $0.profile.specialty == .sprinter ? 2 : 1 }) {
                    banter.say(.effortStart, from: b.profile, context(for: b))
                } else if currentEffort != nil, let b = pickBot() {
                    banter.say(.effortEnd, from: b.profile, context(for: b))
                }
                currentEffort = effort
            }

            let raceLength = max(course.raceFinish - course.raceStart, 1)
            if (distance - course.raceStart) / raceLength >= 0.5 && flags.insert("half").inserted, let b = pickBot() {
                banter.say(.halfway, from: b.profile, context(for: b))
            }
            if course.raceFinish - distance < 1000 && raceLength > 3000 && flags.insert("final").inserted, let b = pickBot() {
                banter.say(.finalKm, from: b.profile, context(for: b))
            }

            if cadence > 0 && cadence < 65 && power3s > 60 {
                if lowCadenceSince == nil { lowCadenceSince = now }
                if let s = lowCadenceSince, now - s > 20, now - lastLowCadence > 180, let b = pickBot() {
                    lastLowCadence = now
                    banter.say(.lowCadence, from: b.profile, context(for: b))
                }
            } else {
                lowCadenceSince = nil
            }
        }

        if let changed = biasChangedAt, now - changed > 2.5 {
            biasChangedAt = nil
            let delta = bias - biasAtLastBanter
            biasAtLastBanter = bias
            if abs(delta) > 0.001, phase != .finished {
                let event: BanterEvent = delta > 0 ? .harder : .easier
                let mocking: Set<Personality> = [.roaster, .hype, .deadpan, .rival]
                if let b = pickBot({ event == .easier && mocking.contains($0.profile.personality) ? 3 : 1 }) {
                    banter.say(event, from: b.profile, context(for: b))
                }
            }
        }

        if banter.idleDue, phase != .finished, let b = pickBot() {
            var event = BanterEvent.idle
            if phase == .racing, let g = gap(for: b) {
                if g > 20 && Bool.random() { event = .leading } else if g < -20 && Bool.random() { event = .trailing }
            }
            if phase == .racing, jersey(for: "you") != nil, Double.random(in: 0...1) < 0.3 { event = .jerseyYou }
            if !banter.say(event, from: b.profile, context(for: b)) { banter.postponeIdle() }
        }
    }

    private func show(_ m: ChatMessage) {
        if let held = LaunchFlags.message, m.text != held { return }
        message = m
        clearMessage?.cancel()
        guard LaunchFlags.message == nil else { return }
        clearMessage = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled, self?.message?.id == m.id else { return }
            self?.message = nil
        }
    }

    // MARK: Testing

    /// Rides ahead at target power, quietly, so screenshots and tests can start mid-race.
    public func fastForward(to d: Double) {
        muted = true
        var guardCount = 0
        while distance < min(d, course.totalLength - 1) && guardCount < 200_000 {
            let p = profile.ftp * basePct
            // The target as the ride would have it, so the efforts ridden on the way are scored.
            targetWatts = max(Int((p * (1 + bias)).rounded()), 30)
            advance(0.5, power: p)
            accumulate(0.5, power: p)
            guardCount += 1
        }
        updateStandings()
        muted = false
    }

    /// Rides on for `seconds` of ride time at target power, quietly (a workout's clock).
    public func fastForward(seconds: Double) {
        muted = true
        let end = elapsed + seconds
        var guardCount = 0
        while elapsed < end && phase != .finished && guardCount < 200_000 {
            let p = profile.ftp * basePct
            // The target as the ride would have it, so the efforts ridden on the way are scored.
            targetWatts = max(Int((p * (1 + bias)).rounded()), 30)
            advance(0.5, power: p)
            accumulate(0.5, power: p)
            guardCount += 1
        }
        lastCoachClock = elapsed
        updateStandings()
        muted = false
    }

    // MARK: Record

    func makeRecord() -> RideRecord {
        // Only a race has results; a ride or a workout with the bunch has nobody to beat.
        let results = mode != .race ? [] : standings.map { s in
            ResultRow(id: s.id, name: s.name + (s.points.map { " · \($0) pts" } ?? "") + (s.out ? " · out" : ""),
                      emoji: s.emoji, colorHex: s.colorHex, isUser: s.isUser,
                      time: s.out ? nil : s.finishTime, position: s.position)
        }
        let type: CourseType = course.request.solo == nil ? course.request.type
            : (mode == .workout ? .intervals : (course.request.design.suits.first ?? .rolling))
        var record = RideRecord(
            id: id, date: startedAt, courseName: course.name, courseSubtitle: course.subtitle,
            courseType: type, movingTime: elapsed, distance: ridden, ascent: ascent,
            avgPower: stats.avgPower, normalizedPower: stats.normalizedPower, maxPower: stats.maxPower,
            avgCadence: stats.avgCadence, avgHR: stats.avgHR, maxHR: stats.maxHR > 0 ? stats.maxHR : nil,
            kilojoules: stats.kilojoules, tss: stats.tss(ftp: profile.ftp),
            intensityFactor: stats.intensityFactor(ftp: profile.ftp), ftp: profile.ftp,
            placing: mode == .race && userFinishTime != nil ? position : nil, fieldSize: mode == .race ? fieldSize : 1,
            // Knocked out isn't a finish: no time for the course, though the place stands.
            raceTime: knockedOut ? nil : userFinishTime, results: results, completed: !endedEarly && !knockedOut,
            segments: segmentResults, intervals: intervalScores, powerBests: powerBests,
            scenery: plan?.summary, timeOfDay: plan?.time, weather: plan?.weather, biomes: plan?.biomes,
            forksTakenAlt: forksTakenAlt, powerUpsUsed: powerUpsUsed, courseKey: course.recordKey,
            workoutID: workout?.id, ftpEstimate: ftpEstimate)
        // How many countries the ride went through (a badge for more than one).
        record.rodeThrough(countries: plan?.zones.count ?? 1)
        return record
    }

    /// What the progression store needs to score this ride.
    func rideFacts(_ record: RideRecord) -> ProgressStore.RideFacts {
        var keys: [Int: String] = [:]
        for seg in segments { keys[seg.id] = segmentKey(seg.id) }
        var record = record
        record.rodeThrough(countries: plan?.zones.count ?? 1)
        var facts = ProgressStore.RideFacts(record: record, segmentKeys: keys, courseKey: course.recordKey, biomes: plan?.biomes ?? [],
                                            timeOfDay: plan?.time ?? .day, weather: plan?.weather ?? .clear, forksTakenAlt: forksTakenAlt,
                                            powerUpsUsed: powerUpsUsed, powerBests: powerBests, segments: segmentResults, intervals: intervalScores)
        // A solo ride on a map rides its loop from the line (a workout may start part way round): its whole laps go in
        // the course log. A generated course isn't a map's.
        if let lapLength {
            facts.designID = course.request.design.id
            facts.wholeLaps = CourseCounting.wholeLaps(from: startDistance, to: distance, lapLength: lapLength)
        }
        return facts
    }
}
