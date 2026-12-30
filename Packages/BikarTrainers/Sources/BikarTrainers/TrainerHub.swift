import Foundation
import Observation
import BikarCore

/// The single source of live riding data for the app, whether it comes from the smart trainer or the demo bike.
@MainActor @Observable
public final class TrainerHub {
    public let ble = BLEManager()
    /// Trainers on the network (Wahoo Direct Connect).
    public let dc = DirectConnectManager()
    /// Handlebar shifters for Bikar's gears (Zwift's controllers, OpenBikeControl).
    public let shifters = ShifterManager()
    /// The trainer the ride uses: the one on the network if one's chosen, otherwise Bluetooth's.
    public var trainer: any TrainerSource { dc.trainerName != nil ? dc : ble }
    @ObservationIgnored private let demo = DemoTrainer()
    /// The time now, in seconds: the system's uptime (tests give a clock of their own).
    @ObservationIgnored var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }

    public private(set) var power: Double = 0
    /// The cadence last sent; `cadence` drops it once it is old.
    private var lastCadence: Double = 0
    /// The cadence now: 0 once nothing has said one for 3 s, so a cadence whose source has gone quiet isn't read as still
    /// pedalling while the power comes from elsewhere.
    public var cadence: Double { clock() - lastCadenceAt < 3 ? lastCadence : 0 }
    @ObservationIgnored private var lastCadenceAt: Double = -1e9
    /// The last heart rate received; `heartRate` drops it once it is old.
    private(set) var lastHeartRate: Double?
    /// The heart rate now, or nil when nothing has arrived for 5 s (strap flat or off the skin), so a dead
    /// strap shows "--" and isn't written into the ride as its last value.
    public var heartRate: Double? { clock() - lastHRAt < 5 ? lastHeartRate : nil }
    public private(set) var targetWatts: Int?
    @ObservationIgnored private(set) var lastSample: Double = 0
    @ObservationIgnored private var lastStrapHR: Double = 0
    @ObservationIgnored private var lastHRAt: Double = -1e9
    @ObservationIgnored private var lastSentAt: Double = 0
    /// The ERG target last sent to the trainer (the demo bike follows the same sends).
    @ObservationIgnored public private(set) var sentWatts: Int?
    private var lastSent: Int? {
        get { sentWatts }
        set { sentWatts = newValue }
    }
    /// The trainer is out of ERG for a free step (see `setFree`).
    private(set) var isFree = false
    @ObservationIgnored private var lastFreeAt: Double = 0

    /// Called on every sample so the ride keeps ticking when the app is in the background.
    @ObservationIgnored public var onSample: (() -> Void)?
    /// Called when the bike itself changes the ERG target (Atom shifters).
    @ObservationIgnored public var onBikeTarget: ((Int) -> Void)?
    /// A Wattbike's gear, in Bikar's numbering (1 … 22), from its shifter or confirming one Bikar set.
    @ObservationIgnored public var onBikeGear: ((Int, _ fromShifter: Bool) -> Void)?
    /// A Wattbike's shifter pressed: gears up (+) or down (-).
    @ObservationIgnored public var onBikeShift: ((Int) -> Void)?
    /// The gear a Wattbike last reported (at connect it says which it's in), nil until it has.
    @ObservationIgnored public private(set) var bikeGear: Int?

    /// A bike with gears of its own (a Wattbike) rides them in GEARS: simulation mode with the road's gradient, its own
    /// 22 gears and shifter setting the resistance, and the app showing the gear it reports. In ERG it holds the watts,
    /// its shifter only nudging its target 5 W a press (seen on the bike), which is why GEARS mustn't be ERG on it.
    public var hasOwnGears: Bool {
        guard !useDemo, trainer.hasOwnGears else { return false }
        return Self.ownGearsBySimulation ? !trainer.simulationUnsupported && trainer.ergReady : true
    }

    /// GEARS can be ridden: a trainer that takes a power target (Bikar's gears), or a bike with gears of its own, which
    /// rides them with the standard control handed back (so not `ergReady` meanwhile).
    public var gearsAvailable: Bool { ergReady || hasOwnGears }

    /// Riding a Wattbike's own gears (`rideOwnGears`), not a target.
    @ObservationIgnored public private(set) var onOwnGears = false
    /// `-bikar-wb-sim`: GEARS on a Wattbike in FTMS simulation mode (the road's gradient) instead of its own gear mode.
    public static let ownGearsBySimulation = ProcessInfo.processInfo.arguments.contains("-bikar-wb-sim")

    /// GEARS on a Wattbike, as its own app rides it: no power target, the bike's gear mode, and this gear. Done once on
    /// the way in; the gear changes after go by `setBikeGear`, and the next `setTarget` (ERG) takes the bike back.
    public func rideOwnGears(gear: Int) {
        guard !onOwnGears else { return }
        onOwnGears = true
        trainer.rideOwnGears(gear: gear)
        isFree = false
        targetWatts = nil
        lastSent = nil
    }

    @ObservationIgnored private var lastGrade: Double?
    @ObservationIgnored private var lastGradeAt: Double = 0

    /// GEARS on a bike with its own gears: the road's gradient in simulation mode, sent when it moves by 0.2% or more
    /// (and every 10 s in case a write was lost); the bike's gears do the rest.
    public func setGrade(_ grade: Double) {
        onOwnGears = false
        let now = clock()
        let g = (grade * 10).rounded() / 10
        let due = !isFree || (lastGrade.map { abs($0 - g) >= 0.2 } ?? true) || now - lastGradeAt >= 10
        if due, trainer.setSimulation(grade: g) {
            lastGrade = g
            lastGradeAt = now
        }
        isFree = true
        targetWatts = nil
        lastSent = nil
    }

    /// Sets a Wattbike's own gear to Bikar's, so its display and shifter agree with the app.
    public func setBikeGear(_ gear: Int) {
        guard !useDemo, trainer.hasOwnGears else { return }
        trainer.setOwnGear(gear)
    }

    public var useDemo = false {
        didSet {
            guard useDemo != oldValue else { return }
            useDemo ? demo.start() : demo.stop()
            if !useDemo { power = 0; lastHeartRate = nil; forgetCadence() }
        }
    }

    public var demoFTP: Double {
        get { demo.ftp }
        set { demo.ftp = newValue }
    }

    /// How fast the demo bike's time runs (nil: `-bikar-timescale`'s, normally 1), set with a ride's own speed-up (Bikar
    /// Maps' test rides) so its power keeps up with the ride.
    public var demoTimeScale: Double? {
        get { demo.timeScale }
        set { demo.timeScale = newValue }
    }

    /// The demo bike's own power, and whether it follows the course's ERG targets or holds that power.
    public func configureDemo(power: Double, followsTargets: Bool) {
        demo.hold = power
        demo.followsTargets = followsTargets
    }

    public var isConnected: Bool { useDemo || trainer.trainerReady }
    public var ergReady: Bool { useDemo || trainer.ergReady }
    public var isFresh: Bool { clock() - lastSample < 3 }

    public var sourceName: String {
        if useDemo { return "Demo bike" }
        return trainer.trainerName ?? "Smart trainer"
    }

    /// The rider's weight, for a trainer that simulates a road with the rider's mass (a maker's own control).
    public var riderWeightKg: Double = 75 {
        didSet {
            ble.trainerControl.mass = riderWeightKg + 8
            dc.trainerControl.mass = riderWeightKg + 8
        }
    }

    /// Chooses a trainer on the network, forgetting a Bluetooth one: one trainer at a time.
    public func connectNetworkTrainer(_ device: DirectConnectManager.Device) {
        ble.forgetTrainer()
        dc.connect(device)
    }

    /// Chooses a Bluetooth trainer, forgetting one on the network.
    public func connectBluetoothTrainer(_ id: UUID) {
        if dc.trainerName != nil { dc.forgetTrainer() }
        ble.connectTrainer(id)
    }

    // MARK: A trainer gone quiet

    @ObservationIgnored private var silence = SilenceWatch()
    /// How long the trainer has sent nothing, once it's 10 s or more (Bike & sensors and the ride say so).
    public private(set) var trainerQuietFor: Double?
    @ObservationIgnored private var watching: Task<Void, Never>?

    /// A ride is using the trainer: a target, a free step or its own gears.
    private var riding: Bool { targetWatts != nil || isFree || onOwnGears }

    /// Once a second: has the trainer gone quiet, and is it time to reconnect it (`SilenceWatch`)?
    func checkSilence() {
        guard !useDemo else { trainerQuietFor = nil; return }
        let r = silence.check(at: clock(), ready: trainer.trainerReady, riding: riding)
        let quiet = r.quietFor.map { ($0 / 5).rounded(.down) * 5 }
        if quiet != trainerQuietFor { trainerQuietFor = quiet }
        if r.restart { trainer.restart() }
    }

    // MARK: The heart-rate strap

    /// Once a second: the strap's connected again when a wait's over, at any time, and one gone quiet is reconnected in a
    /// ride (`SensorConnection`). Meanwhile `heartRate` is nil, so the ride shows "--" and records nothing.
    func checkStrap() { ble.strap.check(riding: riding) }

    /// Once a second: the trainer and the power meter connected again when a wait's over, as the strap is. A meter gone
    /// quiet in a ride is reconnected; a quiet trainer is `checkSilence`'s, which knows whether the rider was pedalling.
    func checkConnections() {
        ble.bike.check(riding: false)
        ble.meter.check(riding: riding)
        checkStrap()
    }

    // MARK: A power meter of its own

    /// When the trainer last sent power: the power meter stands in once it's 3 s ago.
    @ObservationIgnored private var lastTrainerPowerAt: Double = -1e9
    /// When the trainer last sent a cadence: the power meter's stands in for it, too, once it's 3 s ago.
    @ObservationIgnored private var lastTrainerCadenceAt: Double = -1e9
    /// The power and cadence shown come from the power meter: it's preferred, or the trainer has gone quiet.
    public private(set) var powerFromMeter = false
    /// Use the power meter's power and cadence rather than the trainer's whenever it's sending them. The trainer still
    /// holds the targets by its own measure.
    @ObservationIgnored public var prefersMeter = false
    /// When the power meter last sent power: preferred, it gives way to the trainer once it's 3 s ago.
    @ObservationIgnored private var lastMeterPowerAt: Double = -1e9
    @ObservationIgnored private var lastMeterCadenceAt: Double = -1e9
    /// The meter is preferred and sending, so the trainer's own power and cadence are left out.
    private var meterLeads: Bool { prefersMeter && !useDemo && clock() - lastMeterPowerAt <= 3 }

    /// The most a rider can do, with room to spare: a reading past these is a corrupt one, left out.
    private static let mostWatts = 3000.0, mostRPM = 250.0, mostBPM = 250.0

    private static func withoutSpikes(_ d: BikeData) -> BikeData {
        var d = d
        if let p = d.power, p > mostWatts { d.power = nil }
        if let c = d.cadence, c > mostRPM { d.cadence = nil }
        if let h = d.heartRate, h > mostBPM { d.heartRate = nil }
        return d
    }

    private func hearCadence(_ rpm: Double, at now: Double) {
        lastCadence = max(rpm, 0)
        lastCadenceAt = now
        reportsCadence = true
    }

    /// Another trainer, or none: what was known of the last one's cadence goes.
    private func forgetCadence() {
        lastCadence = 0
        lastCadenceAt = -1e9
        lastTrainerCadenceAt = -1e9
        reportsCadence = false
        startGuard = ErgStartGuard()
    }

    private func ingestMeter(_ reading: BikeData) {
        let now = clock()
        let d = Self.withoutSpikes(reading)
        guard !useDemo else { return }
        if d.power != nil { lastMeterPowerAt = now }
        if d.cadence != nil { lastMeterCadenceAt = now }
        guard meterLeads || now - lastTrainerPowerAt > 3 else {
            // The trainer's power, but no cadence with it: the meter's.
            if let c = d.cadence, now - lastTrainerCadenceAt > 3 { hearCadence(c, at: now) }
            return
        }
        if !powerFromMeter { powerFromMeter = true }
        if let p = d.power { power = max(p, 0); lastSample = now }
        if let c = d.cadence { hearCadence(c, at: now) }
        onSample?()
    }

    public init() {
        // The sensors' waits run on the hub's clock (a test's own).
        for sensor in [ble.bike, ble.meter, ble.strap] {
            sensor.clock = { [weak self] in self?.clock() ?? ProcessInfo.processInfo.systemUptime }
        }
        for control in [ble.trainerControl, dc.trainerControl] { control.onForgotten = { [weak self] in self?.forgetCadence() } }
        ble.onBikeData = { [weak self] d in self?.ingest(d, fromStrap: false) }
        ble.onHeartRate = { [weak self] bpm in self?.ingest(BikeData(heartRate: bpm), fromStrap: true) }
        ble.onBikeTargetChanged = { [weak self] w in self?.onBikeTarget?(w) }
        // The driver reports the gear in Bikar's numbering (a Wattbike's offset is in `WattbikeAtom`).
        ble.onBikeGear = { [weak self] gear, fromShifter in
            guard let self else { return }
            bikeGear = gear
            onBikeGear?(gear, fromShifter)
        }
        ble.onBikeShift = { [weak self] n in self?.onBikeShift?(n) }
        demo.onSample = { [weak self] d in self?.ingest(d, fromStrap: false) }
        ble.onMeterData = { [weak self] d in self?.ingestMeter(d) }
        dc.onBikeData = { [weak self] d in self?.ingest(d, fromStrap: false) }
        dc.onHeartRate = { [weak self] bpm in
            guard let self, !ble.strapBeating else { return }
            ingest(BikeData(heartRate: bpm), fromStrap: true)
        }
        dc.onBikeTargetChanged = { [weak self] w in self?.onBikeTarget?(w) }
        dc.onNote = { [weak self] s in self?.ble.note(s) }
        // A shifter's press is a shift, as a trainer's own shifter's is.
        shifters.onShift = { [weak self] n in self?.onBikeShift?(n) }
        shifters.onNote = { [weak self] s in self?.ble.note(s) }
    }

    public func start() {
        if useDemo { demo.start() }
        // Reconnect a saved bike, heart-rate sensor (e.g. Polar Verity Sense) or power meter at launch.
        if ble.hasSavedTrainer || ble.hasSavedHR || ble.hasSavedMeter { ble.activate() }
        // A trainer on the network is connected when it's seen.
        if dc.hasSavedTrainer { dc.startBrowsing() }
        if shifters.hasSaved { shifters.activate() }
        watching?.cancel()
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.checkSilence()
                self?.checkConnections()
            }
        }
    }

    private func ingest(_ reading: BikeData, fromStrap: Bool) {
        let now = clock()
        let d = Self.withoutSpikes(reading)
        if !fromStrap, !useDemo, d.power != nil || d.cadence != nil {
            silence.heard(at: now, moving: (d.power ?? 0) > 0 || (d.cadence ?? 0) > 0)
            if trainerQuietFor != nil { trainerQuietFor = nil }
        }
        if let p = d.power {
            if !useDemo { lastTrainerPowerAt = now }
            if !meterLeads {
                if powerFromMeter { powerFromMeter = false }
                power = max(p, 0)
                lastSample = now
            }
        }
        if let c = d.cadence {
            if !useDemo { lastTrainerCadenceAt = now }
            // The meter's cadence goes with its power; a meter without one leaves it to the trainer.
            if !(meterLeads && now - lastMeterCadenceAt <= 3) { hearCadence(c, at: now) }
        }
        if let hr = d.heartRate {
            // A chest strap wins over HR relayed by the bike.
            if fromStrap { lastHeartRate = hr; lastStrapHR = now; lastHRAt = now }
            else if now - lastStrapHR > 5 { lastHeartRate = hr; lastHRAt = now }
        }
        if !fromStrap { onSample?() }
    }

    /// Set the ERG target. Rate-limited so small wobbles don't flood the control point (`ErgSendPolicy`). The demo bike
    /// gets the same sends a trainer would, so a demo ride feels the targets as the bike would.
    public func setTarget(_ requested: Int) {
        // ERG beginning: a ride starting, or back from a free step or the bike's own gears.
        let beginning = targetWatts == nil
        // Back from the bike's own gears: the target goes out at once.
        if onOwnGears { onOwnGears = false; lastSent = nil; lastSentAt = 0 }
        targetWatts = requested
        // Coming back from a free step, the target goes out at once.
        if isFree { isFree = false; lastSent = nil; lastSentAt = 0; demo.free = false }
        let now = clock()
        // Stopped, ERG asks for almost nothing for as long as the stop lasts, and starting again it comes back gently
        // (`ErgStartGuard`). Only on a trainer that reports cadence: without it every moment would look like a stop.
        let rpm = isFresh ? cadence : 0, pushed = isFresh ? power : 0
        let wasResting = startGuard.stopped
        var watts = requested
        if reportsCadence {
            // Beginning with the legs still, it's easy from the first send, not once the stop's been noticed.
            if beginning || !guarding, !startGuard.isPedalling(requested, cadence: rpm, power: pushed) { startGuard.rest() }
            watts = startGuard.watts(requested, cadence: rpm, power: pushed, now: now)
        }
        guarding = reportsCadence
        if startGuard.stopped != wasResting, Self.logsErg {
            print(String(format: "[erg] %@: cadence %.0f rpm, power %.0f W, target %d W", startGuard.stopped ? "stopped, easing off" : "pedalling again",
                         rpm, pushed, requested))
        }
        guard ErgSendPolicy.shouldSend(watts, last: lastSent, sinceLast: now - lastSentAt, ready: useDemo || trainer.ergReady) else { return }
        if useDemo { demo.target = watts } else { trainer.setTargetPower(watts) }
        lastSent = watts
        lastSentAt = now
    }

    @ObservationIgnored private var startGuard = ErgStartGuard()
    /// With `-bikar-blelog` or `-bikar-memlog`, the stop guard says when it eases off and why.
    private static let logsErg = ProcessInfo.processInfo.arguments.contains { $0 == "-bikar-blelog" || $0 == "-bikar-memlog" }
    /// This trainer (or the power meter beside it) sends a cadence, even if it's 0 now: known from its first reading with
    /// one until another trainer's chosen, however long the rider stops or the trainer's away.
    @ObservationIgnored private(set) var reportsCadence = false
    /// The last target went through `startGuard`.
    @ObservationIgnored private var guarding = false
    /// Stopped (under 25 rpm for a moment): ERG is easing off so the trainer doesn't wind up.
    public var ergResting: Bool { startGuard.stopped }

    /// A free step: the trainer lets go of ERG and resists like a gentle rise, so you can sprint as hard as you
    /// like. `guide` is the power to aim for (the demo bike rides to it). A trainer without simulation mode stays in
    /// ERG at the guide instead.
    public func setFree(guide: Int) {
        if useDemo {
            isFree = true
            targetWatts = nil
            demo.free = true
            demo.target = guide
            return
        }
        let now = clock()
        guard !trainer.simulationUnsupported, trainer.ergReady else {
            // No ERG at all, or no simulation mode: hold the guide as a target if the trainer can.
            setTarget(guide)
            return
        }
        // Sent on the way in, and again now and then in case a write was lost.
        if !isFree || now - lastFreeAt >= 10 {
            trainer.setSimulation(grade: 1.5)
            lastFreeAt = now
        }
        isFree = true
        targetWatts = nil
        lastSent = nil
    }

    public func endERG() {
        targetWatts = nil
        lastSent = nil
        isFree = false
        // Off the bike's own gears too, or it still counts as a ride, and the next one's first gear wouldn't be sent.
        onOwnGears = false
        demo.free = false
        demo.target = nil
        trainer.releaseControl()
    }
}

/// When a new ERG target goes to the trainer. A step of 15 W or more goes at once (a sprint, the race starting, a tap of
/// harder or easier); smaller changes, such as the road easing into a climb, go at most once a second, so the trainer
/// follows the gradient in small steps without its control point being flooded; and the target is sent again every 15 s
/// in case a write was lost. Pure, so it can be tested.
enum ErgSendPolicy {
    static let bigStep = 15
    static let interval = 1.0
    static let refresh = 15.0

    static func shouldSend(_ watts: Int, last: Int?, sinceLast: Double, ready: Bool) -> Bool {
        let changed = watts != last
        let big = abs(watts - (last ?? 0)) >= bigStep
        let due = sinceLast >= interval
        return (changed && (big || due)) || sinceLast >= refresh || (!ready && due)
    }
}

/// A pretend smart trainer for the simulator and for trying the app without one.
/// Follows the ERG target with a realistic lag and wobble, and fakes cadence and heart rate.
@MainActor
final class DemoTrainer {
    var target: Int?
    var ftp: Double = 250
    /// The power it holds when there's no target to follow (or it's told not to follow them).
    var hold: Double = 180
    var followsTargets = true
    /// How fast its time runs, if not as `-bikar-timescale` says (`TrainerHub.demoTimeScale`).
    var timeScale: Double?
    /// Out of ERG for a free step: it sprints to the target at once, with a sprinter's ragged power.
    var free = false
    var onSample: ((BikeData) -> Void)?

    private var task: Task<Void, Never>?
    private var power = 0.0
    private var cadence = 0.0
    private var hr = 72.0
    private var t = 0.0

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.step(0.25)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func step(_ dt: Double) {
        let scale = timeScale ?? LaunchFlags.timeScale
        t += dt * scale
        let goal = followsTargets ? Double(target ?? Int(hold)) : hold
        var wobble = 1 + 0.025 * sin(t * 1.7) + 0.015 * sin(t * 4.3) + Double.random(in: -0.02...0.02)
        if free { wobble += 0.06 * sin(t * 2.9) + Double.random(in: -0.05...0.05) }
        power += (goal * wobble - power) * (1 - exp(-dt * scale / (free ? 0.5 : 1.1)))
        let load = goal / max(ftp, 100)
        let cadenceGoal = 89 + 5 * sin(t / 37) - max(0, load - 1) * 22 + Double.random(in: -1.5...1.5)
        cadence += (cadenceGoal - cadence) * (1 - exp(-dt * scale / 2))
        let hrGoal = 64 + 112 * min(1.3, power / max(ftp, 100))
        hr += (hrGoal - hr) * (1 - exp(-dt * scale / 30))
        if LaunchFlags.demoIdle && t > 8 {
            // Testing: the rider has stopped pedalling.
            onSample?(BikeData(power: 0, cadence: 0, heartRate: hr))
            return
        }
        onSample?(BikeData(power: max(power, 0), cadence: max(cadence, 0), heartRate: hr))
    }
}
