import Foundation
import Synchronization
@testable import BikarTrainers

/// A trainer with no radio: records what's written to it, what's reported to the app and what's logged, and keeps a
/// clock the test moves itself (`clock`), so waits (a driver's pause after an FTMS reset, a late reply) take no real
/// time. Notifications are handed to the code under test directly (`TrainerControl.received(_:from:)` or
/// `TrainerDriver.received(_:from:)`).
@MainActor
final class FakeTrainerLink: TrainerLink {
    struct Write: Equatable, CustomStringConvertible {
        let bytes: Data
        let to: BluetoothUUID
        let withResponse: Bool
        var description: String { "\(hexBytes(bytes)) → \(to)\(withResponse ? "" : " (no response)")" }
    }

    private(set) var writes: [Write] = []
    private(set) var events: [TrainerEvent] = []
    private(set) var lines: [String] = []
    let clock = FakeClock()

    func write(_ data: Data, to characteristic: BluetoothUUID, withResponse: Bool) {
        writes.append(Write(bytes: data, to: characteristic, withResponse: withResponse))
    }

    func report(_ event: TrainerEvent) { events.append(event) }

    func log(_ line: @autoclosure () -> String) { lines.append(line()) }

    var now: Double { clock.now }

    func sleep(for duration: Duration) async throws { try await clock.sleep(for: duration) }

    /// What's been written to one characteristic, as hex ("41 03 c1 0f 00").
    func sent(to characteristic: BluetoothUUID) -> [String] {
        writes.filter { $0.to == characteristic }.map { hexBytes($0.bytes) }
    }

    /// Moves the clock on (`FakeClock.advance(by:)`).
    func advance(by duration: Duration) async { await clock.advance(by: duration) }
}

/// A clock for tests: it stands still until the test moves it (`advance(by:)`), and wakes whatever is waiting on it
/// (`sleep(for:)`) when its time comes. It starts at 1,000 s, as a phone's uptime is well past the waits the code
/// compares with. Everything waiting on it runs on the main actor, as the trainer code does, so moving it is
/// deterministic.
final class FakeClock: Sendable {
    private struct Sleeper: Sendable {
        let id: Int
        let until: Duration
        let wake: CheckedContinuation<Void, any Error>
    }

    private struct State: Sendable {
        var elapsed: Duration = .seconds(1000)
        var next = 0
        var sleepers: [Sleeper] = []
        /// Sleeps cancelled before they began waiting.
        var cancelled: Set<Int> = []
    }

    private let state = Mutex(State())

    var now: Double { state.withLock { $0.elapsed.seconds } }

    @MainActor
    func sleep(for duration: Duration) async throws {
        let id = state.withLock { s -> Int in
            s.next += 1
            return s.next
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
                let cancelled = state.withLock { s -> Bool in
                    if s.cancelled.remove(id) != nil { return true }
                    s.sleepers.append(Sleeper(id: id, until: s.elapsed + duration, wake: c))
                    return false
                }
                if cancelled { c.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let c = state.withLock { s -> CheckedContinuation<Void, any Error>? in
                if let i = s.sleepers.firstIndex(where: { $0.id == id }) { return s.sleepers.remove(at: i).wake }
                s.cancelled.insert(id)
                return nil
            }
            c?.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock on by `duration`, waking each sleeper as its time comes (earliest first) and letting what it
    /// wakes run before going on. Tasks just made get to start (and begin their waits) first.
    @MainActor
    func advance(by duration: Duration) async {
        await settle()
        let end = state.withLock { $0.elapsed } + duration
        while let due = state.withLock({ s -> Sleeper? in
            guard let next = s.sleepers.min(by: { ($0.until, $0.id) < ($1.until, $1.id) }), next.until <= end else { return nil }
            s.sleepers.removeAll { $0.id == next.id }
            s.elapsed = max(s.elapsed, next.until)
            return next
        }) {
            due.wake.resume()
            await settle()
        }
        state.withLock { $0.elapsed = max($0.elapsed, end) }
        await settle()
    }

    /// How many waits are pending.
    var waiting: Int { state.withLock { $0.sleepers.count } }
}

/// Lets tasks already on the main actor run (a task just made, one just woken), as they would between two Bluetooth
/// callbacks.
@MainActor
func settle() async {
    for _ in 0..<20 { await Task.yield() }
}

extension Duration {
    var seconds: Double {
        let c = components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }
}

/// Bytes from hex as a trace prints them: "41 03 b5 08".
func bytes(_ hex: String) -> Data { Data(hex.split(separator: " ").map { UInt8($0, radix: 16)! }) }

// MARK: Connecting, as BLEManager does it

extension TrainerControl {
    /// A Wattbike Atom connecting, as `BLEManager` tells the control what it finds: its services, then each service's
    /// characteristics, then the control point's notifications coming on.
    func connectAtom() {
        servicesFound([StandardGATT.ftms, StandardGATT.cyclingPower, StandardGATT.heartRate, WattbikeAtom.service])
        for c in [StandardGATT.machineFeature, StandardGATT.indoorBikeData, StandardGATT.powerRange, StandardGATT.controlPoint,
                  StandardGATT.machineStatus] {
            found(c)
        }
        serviceFound(StandardGATT.ftms)
        for c in [WattbikeAtom.fromBike, WattbikeAtom.toBike] { found(c) }
        serviceFound(WattbikeAtom.service)
        controlPointNotifying()
    }

    /// A smart trainer with nothing but the standards (FTMS and Cycling Power, no driver) connecting.
    func connectFTMSTrainer() {
        servicesFound([StandardGATT.ftms, StandardGATT.cyclingPower])
        for c in [StandardGATT.machineFeature, StandardGATT.indoorBikeData, StandardGATT.powerRange, StandardGATT.controlPoint,
                  StandardGATT.machineStatus] {
            found(c)
        }
        serviceFound(StandardGATT.ftms)
        found(StandardGATT.powerMeasurement)
        serviceFound(StandardGATT.cyclingPower)
        controlPointNotifying()
    }
}

/// The hub the app rides with (`TrainerHub`), its trainer on a fake link: every write the hub's control and driver make
/// is recorded, and the hub, the control and the driver all keep the link's clock.
@MainActor
struct HubOnFakeLink {
    let hub = TrainerHub()
    let link = FakeTrainerLink()
    var control: TrainerControl { hub.ble.trainerControl }
    /// What the hub passed on to the ride: gears the bike reported, targets it changed.
    final class Heard {
        var gears: [(gear: Int, fromShifter: Bool)] = []
        var shifts: [Int] = []
        var targets: [Int] = []
    }
    let heard = Heard()

    init() {
        hub.ble.radio.tap = link
        let clock = link.clock
        hub.clock = { clock.now }
        let heard = heard
        hub.onBikeGear = { heard.gears.append(($0, $1)) }
        hub.onBikeShift = { heard.shifts.append($0) }
        hub.onBikeTarget = { heard.targets.append($0) }
    }

    /// The trainer says something.
    func trainer(_ hex: String, on characteristic: BluetoothUUID) { control.received(bytes(hex), from: characteristic) }
    /// The trainer answers the control point (`80 op result`).
    func reply(_ hex: String) { trainer(hex, on: StandardGATT.controlPoint) }
    /// Whether the connection log (Bike & sensors) has this line.
    func logged(_ note: String) -> Bool { hub.ble.log.contains { $0.hasSuffix(" " + note) } }
}
