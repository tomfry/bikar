import Foundation
import Observation

/// How a `SensorConnection` reaches its sensor: CoreBluetooth in the app (`BLEManager`), a fake in the tests.
@MainActor
protocol SensorRadio: AnyObject {
    /// Connects to the sensor. Over Bluetooth this waits, without timing out, until the sensor's in range.
    func connect(_ id: UUID)
    /// Closes the connection to it, or stops waiting for one.
    func disconnect(_ id: UUID)
}

/// A device Bikar keeps connected over Bluetooth: the trainer, the power meter and the heart-rate strap. Once chosen, it's
/// connected again whenever it drops, fails to connect, or (the meter and the strap) goes quiet in a ride, for as long as
/// it's wanted: until it's forgotten or another is chosen. `ReconnectWatch` says when. `BLEManager` hands it what CoreBluetooth says about the sensor, and the hub checks
/// it once a second (`check`), so the waits run on the hub's clock and a test can drive the lot without a radio.
@MainActor @Observable
public final class SensorConnection {
    /// The link, as Bike & sensors and the ride show it: `.connecting` all the while it's away.
    public private(set) var link: BLEManager.Link = .idle
    public private(set) var name: String?
    /// The sensor kept connected: nil before one's chosen, and once it's forgotten.
    public private(set) var id: UUID?

    @ObservationIgnored var radio: (any SensorRadio)?
    /// The time now, in seconds: the hub's clock, which a test keeps.
    @ObservationIgnored var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    /// A line for the connection log (Bike & sensors).
    @ObservationIgnored var onNote: ((String) -> Void)?
    @ObservationIgnored private(set) var watch = ReconnectWatch()
    /// What the log calls it.
    @ObservationIgnored private let what: String

    init(what: String) { self.what = what }

    /// Connects to this sensor and keeps it connected: the rider chose it, or it's the one saved.
    func connect(_ id: UUID, name: String?) {
        if let old = self.id, old != id { radio?.disconnect(old) }
        self.name = name ?? (self.id == id ? self.name : nil)
        self.id = id
        link = .connecting
        watch = ReconnectWatch()
        radio?.connect(id)
    }

    /// Forgets it: disconnected, and not connected again unless it's chosen again.
    func forget() {
        let old = id
        id = nil
        name = nil
        link = .idle
        watch = ReconnectWatch()
        if let old { radio?.disconnect(old) }
    }

    /// Bluetooth went off: the link's gone, and nothing's tried until it's back on and the sensor's connected again
    /// (`connect`).
    func radioOff() {
        link = .idle
        watch = ReconnectWatch()
    }

    /// Connected: its services are being found.
    func connected(_ id: UUID, name: String?) {
        guard id == self.id, link != .idle else { return }
        link = .connected
        if let name { self.name = name }
        watch.connected(at: clock())
    }

    /// Its characteristics are found and subscribed to: readings can come.
    func ready(_ id: UUID) {
        guard id == self.id, link == .connected else { return }
        link = .ready
    }

    /// Something came from it: the connection works, whether it's a reading or not (a strap off the skin sends 0).
    func heard(from id: UUID) {
        guard id == self.id, link != .idle else { return }
        watch.heard(at: clock())
    }

    /// Closes the connection so it's opened again at once (a trainer gone quiet: `SilenceWatch` says when).
    func restart() {
        guard let id, link != .idle else { return }
        watch.restart()
        radio?.disconnect(id)
    }

    /// The connection dropped, or a connect failed: connected again at once if it was working, otherwise after a wait.
    func lost(_ id: UUID) {
        guard id == self.id, link != .idle else { return }
        link = .connecting
        let wait = watch.lost(at: clock())
        if wait == 0 {
            onNote?("The \(what) dropped: reconnecting")
            radio?.connect(id)
        } else {
            onNote?("The \(what) didn't connect: trying again in \(Int(wait)) s")
        }
    }

    /// Once a second: connects again when a wait's over, gives up a connection that never got ready, and in a ride
    /// disconnects one that's gone quiet, so it's connected again afresh.
    func check(riding: Bool) {
        guard let id, link != .idle else { return }
        let quietLimit = watch.quietLimit
        switch watch.check(at: clock(), riding: riding, ready: link != .connected) {
        case .none:
            break
        case .connect:
            radio?.connect(id)
        case .giveUp:
            onNote?("The \(what) connected but didn't say what it has: trying again")
            radio?.disconnect(id)
        case .restart:
            onNote?("Nothing from the \(what) for \(Int(quietLimit)) s: reconnecting")
            radio?.disconnect(id)
        }
    }
}

/// When to connect a sensor again (`SensorConnection`). Pure, so it's tested on its own, as `SilenceWatch` is.
/// - One that drops after sending something is connected again at once: Bluetooth's connect waits, without timing
///   out, until it's back in range.
/// - A connect that fails, or a connection that drops before the sensor's sent anything, is tried again after a wait
///   that doubles each time, 2 s, 4 s, 8 s … up to a minute: one that won't connect is asked once a minute, never in a
///   tight loop.
/// - In a ride, one that's connected but has sent nothing for 20 s (a strap asleep or off the chest, or its
///   notifications stuck) counts as a drop: it's disconnected and connected again at once. Still quiet, the next time
///   is after 40 s, then 80 s and 160 s, and then every 5 minutes.
/// - A connection whose services and characteristics aren't found in 15 s counts as a failed connect.
/// Anything it sends puts the waits back to the start.
struct ReconnectWatch {
    enum Action: Equatable { case none, connect, giveUp, restart }

    static let firstWait = 2.0
    static let longestWait = 60.0
    static let quietAfter = 20.0
    static let readyWithin = 15.0
    static let longestQuiet = 300.0

    /// Connects tried since it last sent anything: ones that failed, or dropped before it sent anything.
    private(set) var tries = 0
    /// Times it's been disconnected for going quiet since it last sent anything.
    private(set) var restarts = 0
    /// When to connect again, once a wait's over.
    private(set) var retryAt: Double?
    private var connectedAt: Double?
    private var lastHeardAt = -1e9
    private var heardSinceConnected = false
    /// Disconnected for going quiet: the drop that follows is connected again at once.
    private var restarting = false

    /// How long a connection that sends nothing is left before it counts as a drop.
    var quietLimit: Double { min(Self.quietAfter * pow(2, Double(restarts)), Self.longestQuiet) }

    mutating func connected(at now: Double) {
        connectedAt = now
        heardSinceConnected = false
        retryAt = nil
    }

    /// Something from it.
    mutating func heard(at now: Double) {
        lastHeardAt = now
        heardSinceConnected = true
        tries = 0
        restarts = 0
    }

    /// It's being disconnected on purpose: the drop that follows is connected again at once.
    mutating func restart() { restarting = true }

    /// It dropped, or a connect failed: how long to wait before connecting again (0: at once).
    mutating func lost(at now: Double) -> Double {
        let atOnce = heardSinceConnected || restarting
        connectedAt = nil
        heardSinceConnected = false
        restarting = false
        if atOnce {
            retryAt = nil
            return 0
        }
        let wait = min(Self.firstWait * pow(2, Double(tries)), Self.longestWait)
        tries += 1
        retryAt = now + wait
        return wait
    }

    /// Whether to connect again now (a wait's over), disconnect one that isn't `ready` in time or, in a ride, one gone
    /// quiet.
    mutating func check(at now: Double, riding: Bool, ready: Bool = true) -> Action {
        if let at = retryAt {
            guard now >= at else { return .none }
            retryAt = nil
            return .connect
        }
        if !ready, !restarting, let since = connectedAt, now - since >= Self.readyWithin {
            connectedAt = nil   // once: the drop that follows is a failed connect's
            return .giveUp
        }
        guard riding, !restarting, let since = connectedAt, now - max(lastHeardAt, since) >= quietLimit else { return .none }
        restarts += 1
        restarting = true
        return .restart
    }
}
