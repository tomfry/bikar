import Foundation

/// Where the trainer is: over Bluetooth (`BLEManager`) or on the network (`DirectConnectManager`). Either way it's a
/// `TrainerControl` underneath; this is what `TrainerHub` and Bike & sensors need of it.
@MainActor
public protocol TrainerSource: AnyObject {
    var trainerControl: TrainerControl { get }
    var trainerLink: BLEManager.Link { get }
    var trainerName: String? { get }
    /// Closes the connection to the trainer and opens it again (one that's gone quiet).
    func restart()
}

public extension TrainerSource {
    var trainerReady: Bool { trainerLink == .ready }
    var ergReady: Bool { trainerControl.ergReady }
    var control: TrainerControl.Control { trainerControl.control }
    var powerRange: ClosedRange<Int>? { trainerControl.powerRange }
    var lastSentTarget: Int? { trainerControl.lastSentTarget }
    var makerName: String? { trainerControl.makerName }
    var hasOwnGears: Bool { trainerControl.hasOwnGears }
    var simulationUnsupported: Bool { trainerControl.simulationUnsupported }
    func setTargetPower(_ watts: Int) { trainerControl.setTargetPower(watts) }
    @discardableResult func setSimulation(grade: Double) -> Bool { trainerControl.setSimulation(grade: grade) }
    func releaseControl() { trainerControl.releaseControl() }
    func rideOwnGears(gear: Int) { trainerControl.rideOwnGears(gear: gear) }
    func setOwnGear(_ gear: Int) { trainerControl.setOwnGear(gear) }
}

extension DirectConnectManager: TrainerSource {}

/// When the trainer has gone quiet, and when to reconnect it. Bikar says so after 10 s without a reading, and after
/// 60 s reconnects it, once a minute at most: only in a ride that's using it, and only if the rider was pedalling
/// when it went quiet (a trainer may stop sending while its flywheel's still). Pure, so it's tested on its own.
struct SilenceWatch {
    static let quietAfter = 10.0
    static let restartAfter = 60.0

    private(set) var lastHeardAt = -1e9
    private(set) var moving = false
    private var readyAt: Double?
    private var lastRestartAt = -1e9

    /// A reading from the trainer.
    mutating func heard(at now: Double, moving: Bool) {
        lastHeardAt = now
        self.moving = moving
    }

    /// How long it's been quiet (nil under 10 s, or when it isn't connected), and whether to reconnect it now.
    mutating func check(at now: Double, ready: Bool, riding: Bool) -> (quietFor: Double?, restart: Bool) {
        guard ready else {
            readyAt = nil
            return (nil, false)
        }
        if readyAt == nil { readyAt = now }
        let silent = now - max(lastHeardAt, readyAt ?? now)
        guard silent >= Self.quietAfter else { return (nil, false) }
        let restart = silent >= Self.restartAfter && moving && riding && now - lastRestartAt >= Self.restartAfter
        if restart {
            lastRestartAt = now
            readyAt = nil
        }
        return (silent, restart)
    }
}
