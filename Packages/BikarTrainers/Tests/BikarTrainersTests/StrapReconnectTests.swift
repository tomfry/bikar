import Foundation
import Testing
@testable import BikarTrainers

/// The heart-rate strap kept connected through a ride (`SensorConnection`, `ReconnectWatch`): connected again when it
/// drops, fails to connect or goes quiet, with waits that grow rather than spin, and never again once it's forgotten.
/// The radio's a fake (`FakeSensorRadio`); what's said about the strap here is what `BLEManager` hands on from
/// CoreBluetooth (connected, its characteristics found, a drop or a failed connect, its Heart Rate Measurements).
@MainActor
struct StrapReconnectTests {
    let rig = HubOnFakeLink()
    let radio: FakeSensorRadio
    let strap = UUID()
    var hub: TrainerHub { rig.hub }
    var connection: SensorConnection { rig.hub.ble.strap }
    var now: Double { rig.link.clock.now }

    init() {
        radio = FakeSensorRadio(clock: rig.link.clock)
        rig.hub.ble.strap.radio = radio
    }

    /// The rider chooses the strap in Bike & sensors.
    func choose() { connection.connect(strap, name: "Polar H10 A1B2C3D4") }

    /// It connects: CoreBluetooth's didConnect, then its characteristics found.
    func connects() {
        connection.connected(strap, name: nil)
        connection.ready(strap)
    }

    /// A Heart Rate Measurement from the strap (flags 0: an 8-bit heart rate; 0 when it's off the skin).
    func beat(_ bpm: UInt8) { hub.ble.heartRateMeasured(Data([0x00, bpm]), from: strap) }

    /// `seconds` of riding: each second the clock moves on, the strap beats (if it's `beating`), and the hub checks it.
    func ride(_ seconds: Int, beating bpm: UInt8? = nil) async {
        for _ in 0..<seconds {
            await rig.link.advance(by: .seconds(1))
            if let bpm { beat(bpm) }
            hub.checkStrap()
        }
    }

    // MARK: Dropping out

    @Test func aStrapThatDropsIsConnectedAgainAndItsReadingsCarryOn() async {
        hub.setTarget(200)   // a ride's on
        choose()
        #expect(radio.calls.map(\.call) == [.connect(strap)])
        connects()
        await ride(5, beating: 140)
        #expect(hub.heartRate == 140 && connection.link == .ready)

        // It drops (out of range, flat): connected again at once, a connect that waits for it.
        connection.lost(strap)
        #expect(radio.connects == [radio.connects[0], now])
        #expect(connection.link == .connecting && hub.ble.hrName == "Polar H10 A1B2C3D4")
        // Meanwhile the heart rate goes, so the ride shows "--" and records nothing (`TrainerHub.heartRate`).
        await ride(6)
        #expect(hub.heartRate == nil)

        // It's back in range but the connect fails: tried again after 2 s, then, failing again, after 4 s.
        connection.lost(strap)
        let failed = now
        await ride(1)
        #expect(radio.connects.count == 2)
        await ride(1)
        #expect(radio.connects.last == failed + 2)
        connection.lost(strap)
        let failedAgain = now
        await ride(3)
        #expect(radio.connects.count == 3)
        await ride(1)
        #expect(radio.connects.last == failedAgain + 4)

        // It connects, and its readings carry on.
        connects()
        await ride(3, beating: 152)
        #expect(hub.heartRate == 152 && connection.link == .ready)
        #expect(connection.watch.tries == 0, "back to the start")
        #expect(radio.disconnects.isEmpty)
    }

    // MARK: Going quiet

    @Test func aStrapThatGoesQuietInARideIsTakenAsADropOut() async {
        hub.setTarget(200)
        choose()
        connects()
        await ride(10, beating: 138)
        let lastBeat = now
        // Asleep, or off the chest: still connected, but nothing comes.
        await ride(19)
        #expect(radio.disconnects.isEmpty)
        #expect(hub.heartRate == nil, "not its last beat, frozen")
        await ride(1)
        #expect(radio.disconnects == [lastBeat + 20])
        // The disconnect goes through, and it's connected again at once.
        connection.lost(strap)
        #expect(radio.connects.last == now && connection.link == .connecting)
        connects()
        let back = now

        // Still quiet: the next time is after 40 s, then 80 s.
        await ride(39)
        #expect(radio.disconnects.count == 1)
        await ride(1)
        #expect(radio.disconnects.last == back + 40)
        connection.lost(strap)
        connects()
        let backAgain = now
        await ride(79)
        #expect(radio.disconnects.count == 2)
        await ride(1)
        #expect(radio.disconnects.last == backAgain + 80)

        // A beat puts it back to 20 s.
        connection.lost(strap)
        connects()
        beat(141)
        #expect(hub.heartRate == 141)
        let beatAt = now
        await ride(20)
        #expect(radio.disconnects.last == beatAt + 20)
    }

    /// A strap off the skin that still sends (a heart rate of 0, which isn't a reading) is working: it's left
    /// connected, and the heart rate shows nothing.
    @Test func aStrapOffTheSkinThatStillSendsIsLeftConnected() async {
        hub.setTarget(200)
        choose()
        connects()
        await ride(5, beating: 130)
        await ride(120, beating: 0)
        #expect(radio.disconnects.isEmpty)
        #expect(hub.heartRate == nil)
    }

    @Test func outsideARideAQuietStrapIsLeftAlone() async {
        choose()
        connects()
        await ride(5, beating: 70)
        await ride(600)
        #expect(radio.disconnects.isEmpty)
        // The ride over, the same.
        hub.setTarget(200)
        hub.endERG()
        await ride(600)
        #expect(radio.disconnects.isEmpty)
    }

    /// The trainer's heart rate stands in while the strap's quiet, but doesn't count as the strap's: the strap's
    /// connection is still taken as dropped, and the trainer's own Heart Rate service doesn't keep it either.
    @Test func theTrainersHeartRateStandsInButTheQuietStrapIsStillReconnected() async {
        rig.control.connectFTMSTrainer()
        hub.setTarget(200)
        choose()
        connects()
        await ride(5, beating: 150)
        let lastBeat = now
        let trainerID = UUID()
        for _ in 0..<20 {
            await rig.link.advance(by: .seconds(1))
            rig.trainer("44 02 b8 0b b4 00 c8 00 78", on: StandardGATT.indoorBikeData)   // Indoor Bike Data: 120 bpm
            hub.ble.heartRateMeasured(Data([0x00, 121]), from: trainerID)                // its Heart Rate service
            hub.checkStrap()
        }
        // Its Heart Rate service is read as a strap's would be, winning over the heart rate in its Indoor Bike Data.
        #expect(hub.heartRate == 121)
        #expect(radio.disconnects == [lastBeat + 20])
    }

    // MARK: Forgetting it

    @Test func forgettingTheStrapStopsTheTries() async {
        hub.setTarget(200)
        choose()
        connects()
        await ride(3, beating: 120)
        connection.lost(strap)   // it drops: a connect waits for it
        connection.lost(strap)   // and fails: tried again in 2 s
        hub.ble.forgetHR()
        #expect(radio.calls.last?.call == .disconnect(strap), "the connect waiting for it is called off")
        #expect(connection.link == .idle && hub.ble.hrName == nil && hub.ble.hrID == nil)
        let calls = radio.calls.count
        // CoreBluetooth's late word on it changes nothing.
        connection.lost(strap)
        connection.connected(strap, name: nil)
        connection.ready(strap)
        beat(120)
        await ride(600)
        #expect(radio.calls.count == calls)
        #expect(connection.link == .idle)
    }

    @Test func choosingAnotherStrapStopsTheFirstsTries() async {
        hub.setTarget(200)
        choose()
        connects()
        connection.lost(strap)   // dropped before it sent anything: tried again in 2 s
        let other = UUID()
        connection.connect(other, name: "TICKR 1234")
        #expect(Array(radio.calls.map(\.call).suffix(2)) == [.disconnect(strap), .connect(other)])
        connection.lost(strap)
        await ride(120)
        #expect(radio.calls.map(\.call).filter { $0 == .connect(strap) }.count == 1, "only the first")
        #expect(hub.ble.hrID == other && hub.ble.hrName == "TICKR 1234")
    }

    @Test func withBluetoothOffNothingsTriedUntilItsBack() async {
        hub.setTarget(200)
        choose()
        connects()
        connection.lost(strap)   // dropped before it sent anything: tried again in 2 s
        connection.radioOff()
        let calls = radio.calls.count
        connection.lost(strap)
        await ride(120)
        #expect(radio.calls.count == calls && connection.link == .idle)
        // Bluetooth's back: `BLEManager.reconnectSaved` connects it again.
        choose()
        #expect(radio.calls.last?.call == .connect(strap) && connection.link == .connecting)
    }

    // MARK: Not spinning

    /// A strap that won't connect (every connect fails, or connects and drops before it sends anything) for ten
    /// minutes of a ride is asked less and less often, and then once a minute: never in a loop.
    @Test(arguments: [false, true])
    func aStrapThatWontConnectIsAskedLessAndLessOften(connectsFirst: Bool) async {
        hub.setTarget(200)
        choose()
        var answered = 0
        for _ in 0..<600 {
            if radio.connects.count > answered {
                answered = radio.connects.count
                if connectsFirst { connects() }
                connection.lost(strap)
            }
            await ride(1)
        }
        let gaps = zip(radio.connects.dropFirst(), radio.connects).map { $0 - $1 }
        #expect(Array(gaps.prefix(7)) == [2, 4, 8, 16, 32, 60, 60])
        #expect(gaps.allSatisfy { $0 >= 2 && $0 <= 60 })
        #expect(radio.connects.count == 14, "0, 2, 6, 14, 30, 62 s, then once a minute to 542 s")
        #expect(radio.disconnects.isEmpty)
    }
}

/// When to connect again, on its own (`ReconnectWatch`).
struct ReconnectWatchTests {
    @Test func aWorkingConnectionThatDropsIsConnectedAgainAtOnce() {
        var w = ReconnectWatch()
        w.connected(at: 0)
        w.heard(at: 1)
        #expect(w.lost(at: 5) == 0)
        #expect(w.check(at: 6, riding: true) == .none, "the connect's already waiting")
    }

    @Test func failedConnectsWaitLongerEachTimeUpToAMinute() {
        var w = ReconnectWatch()
        var t = 0.0
        var waits: [Double] = []
        for _ in 0..<9 {
            let wait = w.lost(at: t)
            waits.append(wait)
            #expect(w.check(at: t + wait - 0.5, riding: false) == .none)
            t += wait
            #expect(w.check(at: t, riding: false) == .connect, "in a ride or not")
            #expect(w.check(at: t + 1, riding: false) == .none, "once")
        }
        #expect(waits == [2, 4, 8, 16, 32, 60, 60, 60, 60])
        // Anything from it puts it back to the start.
        w.connected(at: t)
        w.heard(at: t + 1)
        #expect(w.lost(at: t + 2) == 0)
        #expect(w.lost(at: t + 3) == 2)
    }

    @Test func quietInARideIsADropOutLessAndLessOften() {
        var w = ReconnectWatch()
        var t = 0.0
        var limits: [Double] = []
        for _ in 0..<7 {
            w.connected(at: t)
            #expect(w.check(at: t + 10_000, riding: false) == .none, "only in a ride")
            var s = t
            while s < t + 1_000, w.check(at: s, riding: true) != .restart { s += 1 }
            limits.append(s - t)
            #expect(w.check(at: s + 100, riding: true) == .none, "not again before the drop it asked for")
            #expect(w.lost(at: s) == 0, "connected again at once")
            t = s
        }
        #expect(limits == [20, 40, 80, 160, 300, 300, 300])
        w.connected(at: t)
        w.heard(at: t)
        #expect(w.quietLimit == 20)
    }
}

/// A radio that only records what's asked of it, and when.
@MainActor
final class FakeSensorRadio: SensorRadio {
    enum Call: Equatable { case connect(UUID), disconnect(UUID) }
    struct Asked {
        let call: Call
        let at: Double
    }
    private(set) var calls: [Asked] = []
    let clock: FakeClock

    init(clock: FakeClock) { self.clock = clock }

    func connect(_ id: UUID) { calls.append(Asked(call: .connect(id), at: clock.now)) }
    func disconnect(_ id: UUID) { calls.append(Asked(call: .disconnect(id), at: clock.now)) }

    /// When each connect was asked for.
    var connects: [Double] { calls.filter { if case .connect = $0.call { true } else { false } }.map(\.at) }
    /// When each disconnect was asked for.
    var disconnects: [Double] { calls.filter { if case .disconnect = $0.call { true } else { false } }.map(\.at) }
}
