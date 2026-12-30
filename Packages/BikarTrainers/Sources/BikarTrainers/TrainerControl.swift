import Foundation
import Observation
import BikarCore

/// The connected trainer, without the radio: the standard control (FTMS: taking control, ERG target power, simulation
/// grade, handing control back), reading what the trainer sends, and its driver (`TrainerDriver`) if it has one.
/// `BLEManager` tells it what CoreBluetooth finds and hears on the trainer, and it writes through a `TrainerLink`, so it
/// runs in tests with a fake link.
@MainActor @Observable
public final class TrainerControl {
    public enum Control: Equatable { case none, requesting, granted, unsupported, denied(String) }

    public private(set) var control: Control = .none
    public private(set) var hasFTMS = false
    public private(set) var powerRange: ClosedRange<Int>?
    public private(set) var lastSentTarget: Int?
    /// The trainer refused simulation mode: free steps stay in ERG at their target instead.
    public private(set) var simulationUnsupported = false
    /// The connected trainer's driver, when it has one (`TrainerDrivers`).
    @ObservationIgnored public private(set) var driver: (any TrainerDriver)?
    /// A trainer without FTMS: its maker's own control (`MakerControls`), when it has one Bikar knows.
    @ObservationIgnored public private(set) var maker: (any MakerControl)?
    /// Its name, for the docs and tests (never shown: no makers' names in the app); nil on FTMS.
    public private(set) var makerName: String?
    /// The rider and bike together, in kilograms, for a maker's control that simulates a road with them.
    public var mass: Double = 83 { didSet { maker?.mass = mass } }

    @ObservationIgnored var onBikeData: ((BikeData) -> Void)?
    /// The trainer reported a target we didn't send (e.g. from its own gear shifters).
    @ObservationIgnored var onBikeTargetChanged: ((Int) -> Void)?
    /// The trainer's been forgotten, or another chosen (not a drop).
    @ObservationIgnored var onForgotten: (() -> Void)?
    /// A line for the connection log in Bike & sensors.
    @ObservationIgnored var onNote: ((String) -> Void)?

    @ObservationIgnored private let link: any TrainerLink
    /// Each driver once made, kept for the next connect.
    @ObservationIgnored private var drivers: [ObjectIdentifier: any TrainerDriver] = [:]
    /// The trainer's FTMS control point has been found.
    @ObservationIgnored private var hasControlPoint = false
    /// The trainer has the Fitness Machine service: FTMS is its control, whatever else it has.
    @ObservationIgnored private var hasFTMSService = false
    /// When the trainer last sent a reading on its main channel (FTMS's Indoor Bike Data, or its maker's own), so its
    /// Cycling Power readings are left alone meanwhile.
    @ObservationIgnored private var lastMainPowerAt: Double = 0
    /// The same for its cadence: a main channel with power but no cadence has its Cycling Power's crank read for it.
    @ObservationIgnored private var lastMainCadenceAt: Double = 0
    @ObservationIgnored private var queue: [Data] = []
    @ObservationIgnored private var inFlight: Data?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var desiredTarget: Int?
    /// The gradient asked for in simulation mode (a free step), instead of a target power.
    @ObservationIgnored private var desiredGrade: Double?
    @ObservationIgnored private var controlAttempts = 0
    /// Times in a row the trainer has taken the control away, or refused what it was sent, with nothing carried out between.
    @ObservationIgnored private var refusals = 0
    /// What a trainer is ever asked for: at most this many watts, and a road no steeper than this (percent).
    static let mostWatts = 2000, steepest = 40.0
    /// The ride ended without the trainer hearing so (it was away, or didn't answer): it's handed back at the next grant,
    /// unless a target's wanted by then, so it isn't left holding the last watts.
    @ObservationIgnored private var handBackOwed = false
    /// Resets sent to hand the trainer back that it hasn't answered.
    @ObservationIgnored private var handBackTries = 0
    @ObservationIgnored private var lastControlRequestAt: Double = -1e9
    /// Targets written in the last few seconds, to tell the bike echoing them from its own shifters.
    @ObservationIgnored private var recentTargets: [(watts: Int, at: Double)] = []
    @ObservationIgnored private var crank = FTMS.CrankState()
    /// The ride is on the trainer's own gears (`rideOwnGears`), not ERG: the control isn't asked for, and a grant that
    /// answers a request made before the switch is handed straight back.
    @ObservationIgnored private var ridingOwnGears = false
    /// The trainer's own gear as last set (Bikar's numbering), for setting it again after handing back a late grant.
    @ObservationIgnored private var ownGear: Int?
    /// The trainer went while it had gears of its own (a drop, not a trainer forgotten or another chosen): they count as
    /// there until it's back, so the ride stays in GEARS meanwhile instead of falling back to ERG, whose target would
    /// take the FTMS control on the reconnect.
    @ObservationIgnored private var ownGearsWhileAway = false

    public init(link: any TrainerLink) {
        self.link = link
    }

    public var ergReady: Bool { control == .granted }

    // MARK: What's found on the trainer

    /// The trainer's services: if one is a driver's own, that driver is the trainer's.
    public func servicesFound(_ services: [BluetoothUUID]) {
        hasFTMSService = services.contains(StandardGATT.ftms)
        guard let kind = TrainerDrivers.driver(forServices: services) else {
            // Another kind of trainer, with no gears of its own.
            ownGearsWhileAway = false
            ridingOwnGears = false
            return
        }
        let key = ObjectIdentifier(kind)
        if let made = drivers[key] { driver = made } else {
            let made = kind.init(link: link)
            drivers[key] = made
            driver = made
        }
    }

    /// Whether Bikar subscribes to this characteristic for the trainer's driver, or (on a trainer without FTMS) for a
    /// maker's control.
    public func driverNotifies(_ characteristic: BluetoothUUID) -> Bool {
        if let driver, type(of: driver).notifies.contains(characteristic) { return true }
        return !hasFTMSService && MakerControls.notifies(characteristic)
    }

    /// Notifications are on for one of the trainer's characteristics.
    public func notifying(_ characteristic: BluetoothUUID) {
        if characteristic == StandardGATT.controlPoint { controlPointNotifying() }
        maker?.notifying(characteristic)
    }

    /// A characteristic found on the trainer, each in turn.
    public func found(_ characteristic: BluetoothUUID) {
        if characteristic == StandardGATT.controlPoint { hasControlPoint = true }
        driver?.found(characteristic)
        if !hasFTMSService, maker == nil, let kind = MakerControls.control(forTrigger: characteristic) { take(kind) }
    }

    /// A trainer without FTMS has a maker's control Bikar knows: it's the trainer's control from here.
    private func take(_ kind: any MakerControl.Type) {
        let made = kind.init(link: link)
        made.mass = mass
        var e = MakerControlEvents()
        e.ready = { [weak self] in
            guard let self else { return }
            control = .granted
            note("ERG control granted (the trainer's own control)")
            if let t = desiredTarget { maker?.setTargetPower(t) } else if let g = desiredGrade { _ = maker?.setSimulation(grade: g) }
        }
        e.refused = { [weak self] why in
            guard let self else { return }
            control = .denied(why)
            lastControlRequestAt = link.now
            note("The trainer's own control: \(why)")
        }
        e.data = { [weak self] d in
            guard let self else { return }
            if d.power != nil { lastMainPowerAt = link.now }
            if d.cadence != nil { lastMainCadenceAt = link.now }
            onBikeData?(d)
        }
        e.sentTarget = { [weak self] w in self?.lastSentTarget = w }
        e.note = { [weak self] s in self?.note(s) }
        made.events = e
        maker = made
        makerName = kind.name
        control = .requesting
        note("No FTMS: using the trainer's own control")
        made.start()
    }

    /// All of a service's characteristics have been found.
    public func serviceFound(_ service: BluetoothUUID) {
        if service == StandardGATT.ftms {
            hasFTMS = true
            if !hasControlPoint { control = .unsupported }
        }
        // Its driver's service is all found: from here the driver says whether the gears are there.
        if let driver, service == type(of: driver).service { ownGearsWhileAway = false }
    }

    /// The control point's notifications are on: the control is asked for, unless the trainer's driver leaves the
    /// trainer alone until a power target is wanted (`TrainerDriver.takesFTMSControlAtConnect`), or the ride is on the
    /// trainer's own gears.
    public func controlPointNotifying() {
        controlAttempts = 0
        let atConnect = driver.map { type(of: $0).takesFTMSControlAtConnect } ?? true
        if (atConnect && !ridingOwnGears) || desiredTarget != nil { requestControl() }
    }

    /// The trainer has gone: dropped (out of range, turned off, Bluetooth off), or, `forgetting` it, forgotten or another
    /// chosen. A dropped trainer that had gears of its own keeps them (`hasOwnGears`) until it's back.
    public func reset(forgetting: Bool = false) {
        ownGearsWhileAway = !forgetting && hasOwnGears
        // The reset that hands it back was still on its way when it went.
        if !wantsControl, ([inFlight].compactMap { $0 } + queue).contains(FTMS.reset) { handBackOwed = true }
        if forgetting {
            handBackOwed = false
            ridingOwnGears = false
            ownGear = nil
            // The next trainer never starts on this one's target: a ride still on sends it again within a second.
            desiredTarget = nil
        }
        refusals = 0
        hasControlPoint = false
        hasFTMSService = false
        driver?.disconnected()
        driver = nil
        maker?.disconnected()
        maker = nil
        makerName = nil
        queue.removeAll()
        inFlight = nil
        watchdog?.cancel()
        control = .none
        hasFTMS = false
        powerRange = nil
        lastSentTarget = nil
        controlAttempts = 0
        simulationUnsupported = false
        desiredGrade = nil
        recentTargets.removeAll()
        crank = FTMS.CrankState()
        lastMainPowerAt = 0
        lastMainCadenceAt = 0
        if forgetting { onForgotten?() }
    }

    /// A target, a gradient or the trainer's own gears are being ridden.
    private var wantsControl: Bool { desiredTarget != nil || desiredGrade != nil || ridingOwnGears }

    // MARK: What the trainer sends

    /// A notification or a value read from the trainer.
    public func received(_ data: Data, from characteristic: BluetoothUUID) {
        let now = link.now
        switch characteristic {
        case StandardGATT.indoorBikeData:
            if let d = FTMS.parseIndoorBikeData(data) {
                if d.power != nil { lastMainPowerAt = now }
                if d.cadence != nil { lastMainCadenceAt = now }
                onBikeData?(d)
            }
        case StandardGATT.powerMeasurement:
            // Prefer FTMS (or the maker's own readings) when the bike sends both.
            let powerToo = now - lastMainPowerAt > 3
            guard powerToo || now - lastMainCadenceAt > 3 else { return }
            guard let d = FTMS.parseCyclingPower(data, crank: &crank, now: now) else { return }
            if powerToo { onBikeData?(d) } else if let c = d.cadence { onBikeData?(BikeData(cadence: c)) }
        case StandardGATT.controlPoint:
            if let r = FTMS.parseControlResponse(data) { handleResponse(r) }
        case StandardGATT.machineStatus:
            if let e = FTMS.parseStatus(data) { handleStatus(e) }
        case StandardGATT.powerRange:
            guard let r = FTMS.parsePowerRange(data) else { break }
            // A range no trainer has (a misread one, a least of 500 W) would hold the rider far over their target.
            powerRange = r.lowerBound <= 300 && r.upperBound >= 100 ? max(r.lowerBound, 0)...r.upperBound : nil
            note("Power range \(r.lowerBound)–\(r.upperBound) W" + (powerRange == nil ? ", left out: it can't be right" : ""))
        default:
            if let driver, type(of: driver).notifies.contains(characteristic) { driver.received(data, from: characteristic) }
            if let maker, type(of: maker).notifies.contains(characteristic) { maker.received(data, from: characteristic) }
        }
    }

    /// A write to the control point failed.
    public func controlPointWriteFailed(_ error: String) {
        note("Write failed: \(error)")
        inFlight = nil
        watchdog?.cancel()
        if control == .requesting { control = .denied(error) }
        pump()
    }

    // MARK: ERG

    /// Ask the bike to hold this many watts. Coalesces, so only the latest target is ever queued.
    public func setTargetPower(_ watts: Int) {
        var w = watts.clamped(0, Self.mostWatts)
        if let r = powerRange { w = w.clamped(r.lowerBound, r.upperBound) }
        leaveOwnGears()
        handBackOwed = false
        desiredTarget = w
        desiredGrade = nil
        if let maker {
            switch control {
            case .granted: maker.setTargetPower(w)
            case .denied where link.now - lastControlRequestAt > 15:
                control = .requesting
                maker.retry()
            default: break
            }
            return
        }
        switch control {
        case .granted:
            enqueueTarget(w)
        case .none:
            if hasControlPoint { requestControl() }
        case .denied:
            // Another app holds control, or the bike said no: ask again now and then, not every second.
            if hasControlPoint, link.now - lastControlRequestAt > 15 { requestControl() }
        case .requesting, .unsupported:
            break
        }
    }

    /// Let go of ERG for a free step: the trainer resists like a road of this gradient until the next target power.
    /// False if the trainer can't (no control, or it has refused simulation before): the caller keeps ERG.
    @discardableResult
    public func setSimulation(grade: Double) -> Bool {
        guard control == .granted, !simulationUnsupported else { return false }
        leaveOwnGears()
        handBackOwed = false
        desiredTarget = nil
        let grade = grade.isFinite ? grade.clamped(-Self.steepest, Self.steepest) : 0
        desiredGrade = grade
        if let maker { return maker.setSimulation(grade: grade) }
        queue.removeAll { $0.first == FTMS.OpCode.setTargetPower.rawValue || $0.first == FTMS.OpCode.setSimulation.rawValue }
        enqueue(FTMS.setSimulation(grade: grade))
        return true
    }

    /// Hand control back to the bike at the end of a ride.
    public func releaseControl() {
        let held = desiredTarget != nil || desiredGrade != nil
        desiredTarget = nil
        desiredGrade = nil
        if let maker {
            maker.release()
            lastSentTarget = nil
            return
        }
        guard hasControlPoint, control == .granted else {
            if held { handBackOwed = true }
            return
        }
        queue.removeAll()
        handBackOwed = false
        handBackTries = 0
        enqueue(FTMS.reset)
        control = .none
        lastSentTarget = nil
    }

    // MARK: Gears of the trainer's own

    /// Whether the trainer has gears of its own that Bikar sets (its driver's): also while a trainer that had them has
    /// dropped and is on its way back.
    public var hasOwnGears: Bool { (driver?.hasOwnGears ?? false) || ownGearsWhileAway }

    /// The trainer rides its own gears from here, as its own app rides them: no power target sent over FTMS until the
    /// next `setTargetPower`.
    public func rideOwnGears(gear: Int) {
        desiredTarget = nil
        desiredGrade = nil
        ridingOwnGears = true
        ownGear = gear
        // No target, no simulation, and no request for the control that hasn't gone yet.
        queue.removeAll {
            [FTMS.OpCode.setTargetPower, .setSimulation, .requestControl].map(\.rawValue).contains($0.first ?? 0xFF)
        }
        lastSentTarget = nil
        // Hand the standard control back, as if the app weren't there: the Wattbike app never takes it, and holding it
        // keeps the bike on its last ERG target (gear 1 doesn't feel like gear 1). The next target takes it again. A
        // request already on its way is answered later: that grant is handed back too (`handleResponse`).
        let handingBack = control == .granted
        // A reset from a switch a moment ago may not have gone through yet: the gear waits for it all the same.
        let resetOnItsWay = ([inFlight].compactMap { $0 } + queue).contains { $0.first == FTMS.OpCode.reset.rawValue }
        if handingBack {
            enqueue(FTMS.reset)
            control = .none
        } else if control == .requesting, inFlight?.first != FTMS.OpCode.requestControl.rawValue {
            control = .none
        }
        driver?.rideOwnGears(gear: gear, afterFTMSReset: handingBack || resetOnItsWay)
    }

    /// Sets the trainer's own gear (Bikar's numbering).
    public func setOwnGear(_ gear: Int) {
        ownGear = gear
        driver?.setGear(gear)
    }

    /// ERG or simulation is wanted: the ride is off the trainer's own gears, and the driver drops anything it still had
    /// to send for them (the gear waiting on a reset).
    private func leaveOwnGears() {
        guard ridingOwnGears else { return }
        ridingOwnGears = false
        driver?.leaveOwnGears()
    }

    // MARK: The control point

    private func requestControl() {
        guard hasControlPoint else { return }
        control = .requesting
        controlAttempts += 1
        lastControlRequestAt = link.now
        queue.removeAll { $0.first == FTMS.OpCode.requestControl.rawValue }
        queue.insert(FTMS.requestControl, at: 0)
        pump()
    }

    /// The trainer let go of the control while it's wanted: asked for again at once, but after four times with nothing
    /// carried out between, only now and then (`setTargetPower`), not as fast as it can refuse.
    private func askAgain() {
        refusals += 1
        guard refusals >= 4 else { return requestControl() }
        lastControlRequestAt = link.now
        control = .denied(FTMS.Result.controlNotPermitted.text)
        note("The trainer keeps letting go of the control: asking again every 15 s")
    }

    private func enqueueTarget(_ w: Int) {
        queue.removeAll { $0.first == FTMS.OpCode.setTargetPower.rawValue }
        enqueue(FTMS.setTargetPower(w))
    }

    private func enqueue(_ cmd: Data) {
        queue.append(cmd)
        pump()
    }

    private func pump() {
        guard inFlight == nil, hasControlPoint, !queue.isEmpty else { return }
        let cmd = queue.removeFirst()
        inFlight = cmd
        if cmd.first == FTMS.OpCode.setTargetPower.rawValue, cmd.count >= 3 {
            let now = link.now
            recentTargets.removeAll { now - $0.at > 4 }
            recentTargets.append((Int(Int16(bitPattern: UInt16(cmd[1]) | UInt16(cmd[2]) << 8)), now))
        }
        link.write(cmd, to: StandardGATT.controlPoint, withResponse: true)
        watchdog?.cancel()
        let link = link
        watchdog = Task { [weak self] in
            try? await link.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.commandTimedOut(cmd)
        }
    }

    private func commandTimedOut(_ cmd: Data) {
        guard inFlight == cmd else { return }
        inFlight = nil
        note("No reply to command 0x\(String(format: "%02X", cmd.first ?? 0))")
        if cmd.first == FTMS.OpCode.requestControl.rawValue {
            if ridingOwnGears {
                control = .none   // asked for before the switch to GEARS: not asked again
            } else if controlAttempts < 4 { requestControl() } else { control = .denied("No reply from the bike") }
        } else if cmd == FTMS.reset, !wantsControl, handBackTries < 2 {
            // Handing the trainer back: asked again, or it could go on holding the last watts.
            handBackTries += 1
            queue.append(FTMS.reset)
        }
        pump()
    }

    private func handleResponse(_ r: FTMS.ControlResponse) {
        guard let cmd = inFlight, cmd.first == r.requestOp else {
            note("Unexpected reply for 0x\(String(format: "%02X", r.requestOp))")
            return
        }
        inFlight = nil
        watchdog?.cancel()
        let result = FTMS.Result(rawValue: r.result)
        switch (FTMS.OpCode(rawValue: r.requestOp), result) {
        case (.requestControl, .success) where ridingOwnGears:
            // Asked for before the ride went to the trainer's own gears: let go of it as a switch to GEARS does, with no
            // start, and the gear again once the reset has gone through.
            controlAttempts = 0
            control = .none
            note("Control granted after the switch to GEARS: handed back")
            enqueue(FTMS.reset)
            if let gear = ownGear { driver?.rideOwnGears(gear: gear, afterFTMSReset: true) }
        case (.requestControl, .success) where handBackOwed && !wantsControl:
            controlAttempts = 0
            control = .none
            handBackOwed = false
            handBackTries = 0
            note("Control granted after the ride: handed back")
            enqueue(FTMS.reset)
        case (.requestControl, .success):
            control = .granted
            controlAttempts = 0
            note("ERG control granted")
            enqueue(FTMS.start)
            if let t = desiredTarget { enqueueTarget(t) } else if let g = desiredGrade { setSimulation(grade: g) }
        case (.requestControl, _):
            control = .denied(result?.text ?? "refused")
            note("Bike refused control: \(result?.text ?? "unknown")")
        case (.setTargetPower, .success):
            refusals = 0
            // A late answer, after the ride has let go of ERG, isn't a target held.
            if desiredTarget != nil, cmd.count >= 3 {
                lastSentTarget = Int(Int16(bitPattern: UInt16(cmd[1]) | UInt16(cmd[2]) << 8))
            }
        case (.setTargetPower, .controlNotPermitted):
            note("Control lost, asking again")
            control = .none
            askAgain()
        case (.setTargetPower, _):
            note("Target power: \(result?.text ?? "error")")
        case (.setSimulation, .success):
            refusals = 0
        case (.setSimulation, .controlNotPermitted):
            control = .none
            askAgain()
        case (.setSimulation, _):
            // No simulation mode on this trainer: free steps are held in ERG from here on.
            note("Simulation mode: \(result?.text ?? "error")")
            simulationUnsupported = true
            desiredGrade = nil
        case (.reset, _):
            // Let go, unless the control has been asked for again behind the reset (a switch straight back to ERG).
            if !queue.contains(where: { $0.first == FTMS.OpCode.requestControl.rawValue }) { control = .none }
        default:
            break
        }
        pump()
    }

    private func handleStatus(_ e: FTMS.StatusEvent) {
        switch e {
        case .controlLost:
            note("Bike says another app took control")
            control = .none
            if desiredTarget != nil { askAgain() }
        case .reset:
            control = .none
            if desiredTarget != nil { askAgain() }
        case .targetPowerChanged(let w):
            // Only while a target's held, and never one no rider was asked for.
            guard desiredTarget != nil, (0...Self.mostWatts).contains(w) else { break }
            let now = link.now
            // Ignore echoes of anything we wrote in the last few seconds; react only when the bike's shifters changed
            // it. (Matching by value rather than waiting for a quiet spell, so shifts aren't lost while targets move.)
            let echo = recentTargets.contains { now - $0.at < 4 && abs($0.watts - w) < 5 }
            if let mine = lastSentTarget, abs(w - mine) >= 5, !echo {
                lastSentTarget = w
                desiredTarget = w
                onBikeTargetChanged?(w)
            }
        default:
            break
        }
    }

    private func note(_ s: String) { onNote?(s) }
}
