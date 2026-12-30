import Foundation
import Testing
@testable import BikarTrainers

/// The trainer and the power meter kept connected as the strap is (`SensorConnection`): a connect that fails is tried
/// again, one that never says what it has is given up and tried again, and the ride carries on when it's back.
@MainActor
struct TrainerReconnectTests {
    let rig = HubOnFakeLink()
    let radio: FakeSensorRadio
    let id = UUID()
    var hub: TrainerHub { rig.hub }
    var bike: SensorConnection { rig.hub.ble.bike }
    var meter: SensorConnection { rig.hub.ble.meter }
    var now: Double { rig.link.clock.now }

    init() {
        radio = FakeSensorRadio(clock: rig.link.clock)
        rig.hub.ble.bike.radio = radio
        rig.hub.ble.meter.radio = radio
    }

    private func pass(_ seconds: Int) async {
        for _ in 0..<seconds {
            await rig.link.advance(by: .seconds(1))
            hub.checkConnections()
        }
    }

    /// CoreBluetooth's didConnect, what's found on the trainer, and the control granted.
    private func connects() {
        bike.connected(id, name: nil)
        rig.control.connectFTMSTrainer()
        bike.ready(id)
        rig.reply("80 00 01")
        rig.reply("80 07 01")
    }

    @Test func aFailedConnectMidRideIsTriedAgainAndERGResumes() async {
        bike.connect(id, name: "KICKR")
        connects()
        #expect(hub.ble.trainerLink == .ready && hub.ble.trainerName == "KICKR" && hub.ble.trainerID == id)
        hub.setTarget(210)
        rig.reply("80 05 01")
        bike.heard(from: id)
        // It drops: connected again at once. Then that connect fails, twice.
        hub.ble.trainerLost(id)
        #expect(radio.connects.count == 2 && hub.ble.trainerLink == .connecting && !hub.ergReady)
        for wait in [2, 4] {
            hub.ble.trainerLost(id)
            let failed = now
            #expect(hub.ble.trainerLink == .connecting, "never idle while it's wanted")
            await pass(wait)
            #expect(radio.connects.last == failed + Double(wait))
        }
        let before = rig.link.writes.count
        connects()
        let sent = rig.link.sent(to: StandardGATT.controlPoint).dropFirst(before)
        #expect(sent.first == "00" && sent.last == "05 d2 00", "the control asked for, and the ride's target")
    }

    @Test func aConnectionThatNeverGetsReadyIsGivenUp() async {
        bike.connect(id, name: "KICKR")
        bike.connected(id, name: nil)
        await pass(14)
        #expect(radio.disconnects.isEmpty)
        await pass(1)
        #expect(radio.disconnects.count == 1)
        hub.ble.trainerLost(id)
        await pass(2)
        #expect(radio.connects.count == 2)
    }

    /// A trainer that's quiet is left to `SilenceWatch`, and its restart connects at once, even one that never spoke.
    @Test func onlyTheSilenceWatchRestartsAQuietTrainer() async {
        bike.connect(id, name: "KICKR")
        connects()
        hub.setTarget(200)
        await pass(120)
        #expect(radio.disconnects.isEmpty)
        hub.ble.restart()
        #expect(radio.disconnects.count == 1)
        hub.ble.trainerLost(id)
        #expect(radio.connects.count == 2, "at once")
    }

    @Test func forgettingTheTrainerStopsTheTries() async {
        bike.connect(id, name: "KICKR")
        hub.ble.trainerLost(id)
        let key = "bikar.trainerID", kept = UserDefaults.standard.string(forKey: key)
        defer { if let kept { UserDefaults.standard.set(kept, forKey: key) } }
        hub.ble.forgetTrainer()
        #expect(radio.calls.last?.call == .disconnect(id) && hub.ble.trainerID == nil && hub.ble.trainerLink == .idle)
        let calls = radio.calls.count
        hub.ble.trainerLost(id)
        await pass(120)
        #expect(radio.calls.count == calls)
    }

    @Test func thePowerMeterIsKeptConnectedToo() async {
        hub.setTarget(200)
        meter.connect(id, name: "Pedals")
        meter.lost(id)
        await pass(2)
        #expect(radio.connects.count == 2 && hub.ble.meterLink == .connecting)
        meter.connected(id, name: nil)
        meter.ready(id)
        #expect(hub.ble.meterReady && hub.ble.meterID == id)
        // Connected but silent in a ride: opened again.
        await pass(20)
        #expect(radio.disconnects.count == 1)
    }
}
