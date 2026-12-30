import Foundation
import BikarCore

/// Wahoo's own trainer control, for a KICKR or KICKR SNAP whose firmware has no FTMS (Wahoo added FTMS in 2020; a
/// trainer on newer firmware is driven over FTMS instead, as every current KICKR is).
///
/// The bytes are as Incyclist sends them (github.com/incyclist/devices, MIT, `src/ble/wahoo/`), which match the
/// protocol as published by others who have traced Wahoo's app. Everything goes to one characteristic in the Cycling
/// Power service, `A026E005-0A7D-4AB3-97FA-F1500F9FEB8B`, written with a response; the trainer answers each write with
/// an indication on the same characteristic whose first byte is `01` for success (then the opcode).
/// - `20 EE FC`: unlock, before anything else (the answer can take a few seconds).
/// - `42 <watts, int16>`: ERG. The trainer needs 2 s between ERG targets: one sooner is held back and the latest sent
///   when the 2 s are up.
/// - `43 <mass × 100, int16> <rolling resistance × 10,000, int16> <wind resistance × 1,000, int16>`: into simulation,
///   then `46 <(1 + grade / 100) × 65,535 / 2, uint16>` for each gradient.
/// Every write but the unlock gives up after 0.8 s without an answer (a SNAP sometimes never answers a simulation
/// write), and the next goes.
///
/// The messages' sums and waits are adapted from Incyclist's `sensor.ts`, Copyright (c) 2021 Incyclist, MIT License
/// (the licence is in Bikar's NOTICE).
@MainActor
public final class WahooTrainer: MakerControl {
    public static let name = "Wahoo's own control"
    public static let trigger: BluetoothUUID = "A026E005-0A7D-4AB3-97FA-F1500F9FEB8B"
    public static let notifies: [BluetoothUUID] = [trigger]
    /// Wahoo's trainers advertise this beside Cycling Power.
    public static let advertisedServices: [BluetoothUUID] = ["A026EE0B-0A7D-4AB3-97FA-F1500F9FEB8B"]

    enum Op: UInt8 {
        case unlock = 0x20, erg = 0x42, simulation = 0x43, grade = 0x46
    }

    /// Between ERG targets.
    static let ergSpacing = 2.0
    /// How long a write waits for its answer (the unlock waits longer).
    static let replyWait = 0.8
    static let unlockWait = 10.0
    /// Rolling and wind resistance for the simulation: a road bike on tarmac, as FTMS's simulation has.
    static let rollingResistance = 0.004
    static let windResistance = 0.51

    public var events = MakerControlEvents()
    public var mass: Double = 83 {
        didSet { if mass != oldValue { inSimulation = false } }
    }

    private let link: any TrainerLink
    private var unlocked = false
    private var unlocking = false
    private var started = false
    private var queue: [Data] = []
    private var inFlight: Data?
    private var timer: Task<Void, Never>?
    private var inSimulation = false
    private var lastErgAt = -1e9
    private var heldTarget: Int?
    private var heldTimer: Task<Void, Never>?

    public init(link: any TrainerLink) { self.link = link }

    public func start() {
        started = true
        // Unlocked when the answers can be heard (`notifying`), or after a moment if that never says so.
        let link = link
        Task { [weak self] in
            try? await link.sleep(for: .seconds(1.5))
            guard let self, self.started, !self.unlocked, !self.unlocking else { return }
            self.unlock()
        }
    }

    public func notifying(_ characteristic: BluetoothUUID) {
        guard characteristic == Self.trigger, started, !unlocked, !unlocking else { return }
        unlock()
    }

    public func retry() {
        guard started, !unlocked, !unlocking else { return }
        unlock()
    }

    private func unlock() {
        unlocking = true
        queue.removeAll()
        send(Data([Op.unlock.rawValue, 0xEE, 0xFC]))
    }

    public func received(_ data: Data, from characteristic: BluetoothUUID) {
        guard characteristic == Self.trigger, let cmd = inFlight else { return }
        let ok = data.first == 0x01
        finish(cmd, ok: ok, answered: true)
    }

    public func setTargetPower(_ watts: Int) {
        guard unlocked else { return }
        inSimulation = false
        queue.removeAll { [Op.erg, .grade, .simulation].map(\.rawValue).contains($0.first ?? 0) }
        let wait = lastErgAt + Self.ergSpacing - link.now
        guard wait > 0 else {
            heldTarget = nil
            heldTimer?.cancel()
            heldTimer = nil
            sendErg(watts)
            return
        }
        // Too soon after the last: the latest goes when the 2 s are up.
        heldTarget = watts
        guard heldTimer == nil else { return }
        let link = link
        heldTimer = Task { [weak self] in
            try? await link.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.heldTimer = nil
            if let w = self.heldTarget { self.heldTarget = nil; self.sendErg(w) }
        }
    }

    private func sendErg(_ watts: Int) {
        lastErgAt = link.now
        var d = Data([Op.erg.rawValue])
        d.appendLE(Int16(clamping: watts))
        enqueue(d)
        events.sentTarget(watts)
    }

    public func setSimulation(grade: Double) -> Bool {
        guard unlocked else { return false }
        heldTarget = nil
        heldTimer?.cancel()
        heldTimer = nil
        queue.removeAll { [Op.erg, .grade].map(\.rawValue).contains($0.first ?? 0) }
        if !inSimulation {
            inSimulation = true
            var d = Data([Op.simulation.rawValue])
            d.appendLE(Int16(clamping: Int((mass * 100).rounded())))
            d.appendLE(Int16(clamping: Int((Self.rollingResistance * 10_000).rounded())))
            d.appendLE(Int16(clamping: Int((Self.windResistance * 1_000).rounded())))
            enqueue(d)
        }
        enqueue(Self.gradeMessage(grade))
        return true
    }

    /// `46` and the gradient as Wahoo writes it: −100 % at 0, flat at half way, +100 % at 65,535.
    static func gradeMessage(_ grade: Double) -> Data {
        let g = min(max(grade, -100), 100)
        let v = UInt16(min(((1 + g / 100) * 65_535 / 2).rounded(), 65_535))
        var d = Data([Op.grade.rawValue])
        d.appendLE(v)
        return d
    }

    public func release() {
        guard unlocked else { return }
        _ = setSimulation(grade: 0)
    }

    public func disconnected() {
        started = false
        unlocked = false
        unlocking = false
        inSimulation = false
        queue.removeAll()
        inFlight = nil
        timer?.cancel()
        heldTimer?.cancel()
        heldTimer = nil
        heldTarget = nil
        lastErgAt = -1e9
    }

    // MARK: One write at a time

    private func enqueue(_ cmd: Data) {
        queue.append(cmd)
        pump()
    }

    private func send(_ cmd: Data) {
        queue.insert(cmd, at: 0)
        pump()
    }

    private func pump() {
        guard inFlight == nil, !queue.isEmpty else { return }
        let cmd = queue.removeFirst()
        inFlight = cmd
        link.write(cmd, to: Self.trigger, withResponse: true)
        let wait = cmd.first == Op.unlock.rawValue ? Self.unlockWait : Self.replyWait
        timer?.cancel()
        let link = link
        timer = Task { [weak self] in
            try? await link.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.finish(cmd, ok: false, answered: false)
        }
    }

    private func finish(_ cmd: Data, ok: Bool, answered: Bool) {
        guard inFlight == cmd else { return }
        inFlight = nil
        timer?.cancel()
        if cmd.first == Op.unlock.rawValue {
            unlocking = false
            if ok {
                unlocked = true
                events.note("Unlocked")
                events.ready()
            } else {
                events.refused(answered ? "The trainer refused" : "No reply from the trainer")
            }
        } else if !answered {
            events.note("No reply to 0x\(String(format: "%02X", cmd.first ?? 0))")
        } else if !ok, cmd.first == Op.simulation.rawValue {
            inSimulation = false
        }
        pump()
    }
}
