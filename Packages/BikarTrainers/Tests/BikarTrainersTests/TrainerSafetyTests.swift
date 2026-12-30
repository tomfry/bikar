import Foundation
import Testing
@testable import BikarTrainers

/// What a trainer is never asked for, and what one that misbehaves can't do: a target left from the last trainer, a
/// target or a gradient past reason, a control it keeps taking away, a range that can't be right, broken packets.
@MainActor
struct TrainerSafetyTests {
    let rig = HubOnFakeLink()
    var hub: TrainerHub { rig.hub }
    var control: TrainerControl { rig.control }
    private var sent: [String] { rig.link.sent(to: StandardGATT.controlPoint) }

    private func connect() {
        control.connectFTMSTrainer()
        rig.reply("80 00 01")
        rig.reply("80 07 01")
    }

    // MARK: Targets

    @Test func anotherTrainerNeverStartsOnTheLastOnesTarget() {
        connect()
        control.setTargetPower(250)
        rig.reply("80 05 01")
        control.reset(forgetting: true)
        let before = sent.count
        connect()
        #expect(sent.dropFirst(before).elementsEqual(["00", "07"]), "no 250 W for whoever gets on")
        // One that only dropped still gets its target back.
        control.setTargetPower(200)
        rig.reply("80 05 01")
        control.reset()
        connect()
        #expect(sent.last == "05 c8 00")
    }

    @Test func aTargetPastReasonIsHeldToTheMost() {
        connect()
        control.setTargetPower(30_000)
        #expect(sent.last == "05 d0 07")
        rig.reply("80 05 01")
        control.setTargetPower(-50)
        #expect(sent.last == "05 00 00")
    }

    @Test func aPowerRangeThatCantBeRightIsLeftOut() {
        connect()
        for range in ["f4 01 e8 03 01 00", "00 80 00 00 01 00", "00 00 05 00 01 00"] {   // 500–1,000 W; up to 0 W; up to 5 W
            rig.trainer(range, on: StandardGATT.powerRange)
            #expect(control.powerRange == nil)
        }
        control.setTargetPower(120)
        #expect(sent.last == "05 78 00")
        rig.trainer("19 00 e8 03 01 00", on: StandardGATT.powerRange)
        #expect(control.powerRange == 25...1000)
    }

    @Test func aGradientPastReasonIsHeldToTheSteepest() {
        connect()
        for (grade, bytes) in [(Double.nan, "00 00"), (.infinity, "00 00"), (1e300, "a0 0f"), (-1e300, "60 f0"), (6.5, "8a 02"), (-3, "d4 fe")] {
            #expect(control.setSimulation(grade: grade))
            #expect(sent.last == "11 00 00 \(bytes) 28 33")
            rig.reply("80 11 01")
        }
    }

    @Test func aTargetTheTrainerReportsCountsOnlyWhileOneIsHeld() {
        connect()
        control.setTargetPower(200)
        rig.reply("80 05 01")
        rig.trainer("08 ff 7f", on: StandardGATT.machineStatus)   // 32,767 W
        #expect(rig.heard.targets.isEmpty && control.lastSentTarget == 200)
        // The ride lets go of ERG while a target's on its way: its late answer isn't a target held.
        control.setTargetPower(260)
        control.setSimulation(grade: 0)
        rig.reply("80 05 01")
        rig.trainer("08 2c 01", on: StandardGATT.machineStatus)
        #expect(rig.heard.targets.isEmpty && control.lastSentTarget == 200)
    }

    // MARK: The control taken away

    /// A trainer that grants the control and refuses every target: a few tries, then one every 15 s.
    @Test func aTrainerThatKeepsRefusingIsntAskedInALoop() async {
        control.connectFTMSTrainer()
        control.setTargetPower(200)
        func answerAll() {
            for _ in 0..<200 {
                guard let last = sent.last else { return }
                let before = sent.count
                rig.reply(last.hasPrefix("05") ? "80 05 05" : "80 \(last.prefix(2)) 01")
                if sent.count == before { return }
            }
        }
        answerAll()
        #expect(sent.filter { $0.hasPrefix("05") }.count == 4)
        #expect(control.control == .denied("control not permitted"))
        let before = sent.count
        control.setTargetPower(200)
        #expect(sent.count == before, "not at once")
        await rig.link.advance(by: .seconds(16))
        control.setTargetPower(200)
        answerAll()
        #expect(sent.dropFirst(before).elementsEqual(["00", "07", "05 c8 00"]))
        // It lets go at last: from then on it's as any other.
        await rig.link.advance(by: .seconds(16))
        control.setTargetPower(210)
        for r in ["80 00 01", "80 07 01", "80 05 01"] { rig.reply(r) }
        #expect(control.lastSentTarget == 210)
        rig.trainer("ff", on: StandardGATT.machineStatus)
        #expect(sent.last == "00", "asked again at once")
    }

    // MARK: Heart rate

    @Test func aBeatingStrapWinsOverTheTrainersOwnHeartRate() async {
        let strap = UUID()
        hub.ble.strap.radio = FakeSensorRadio(clock: rig.link.clock)
        hub.ble.strap.connect(strap, name: "Strap")
        hub.ble.heartRateMeasured(Data([0, 150]), from: strap)
        hub.ble.heartRateMeasured(Data([0, 90]), from: UUID())
        #expect(hub.heartRate == 150)
        hub.ble.heartRateMeasured(Data([1, 0xFF, 0xFF]), from: strap)
        #expect(hub.heartRate == 150, "65,535 bpm is a corrupt reading")
        await rig.link.advance(by: .seconds(6))
        hub.ble.heartRateMeasured(Data([0, 120]), from: UUID())
        #expect(hub.heartRate == 120, "it stands in once the strap's quiet")
    }

    // MARK: Broken packets

    /// Anything at all from the trainer: never a trap, and never a reading past reason in the ride.
    @Test func brokenPacketsNeverStopTheRide() {
        var random = Seeded(state: 7)
        let channels: [BluetoothUUID] = [StandardGATT.indoorBikeData, StandardGATT.powerMeasurement, StandardGATT.controlPoint, StandardGATT.machineStatus,
                                         StandardGATT.powerRange, WattbikeAtom.fromBike]
        for atom in [false, true] {
            if atom { control.reset(forgetting: true); control.connectAtom() } else { control.connectFTMSTrainer() }
            for i in 0..<6000 {
                let data = Data((0..<Int.random(in: 0...24, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) })
                control.received(data, from: channels[i % channels.count])
                hub.ble.heartRateMeasured(data)
                _ = FEC.reading([UInt8](data))
                if i % 50 == 0 { hub.setTarget(200) }
                #expect((0...3000).contains(hub.power) && (0...250).contains(hub.cadence) && (hub.heartRate ?? 0) <= 250)
            }
        }
    }

    @Test func theFramerCopesWithAnythingInAnyPieces() {
        var random = Seeded(state: 11)
        var stream = Data(), whole: [DirectConnect.Frame] = []
        for i in 0..<400 {
            let body = Data((0..<Int.random(in: 0...40, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) })
            stream += Data([1, 6, UInt8(i & 0xFF), 0, 0, UInt8(body.count)]) + body
            whole.append(DirectConnect.Frame(message: 6, sequence: UInt8(i & 0xFF), response: 0, body: body))
        }
        var f = DirectConnect.Framer(), got: [DirectConnect.Frame] = [], i = 0
        while i < stream.count {
            let n = min(Int.random(in: 1...90, using: &random), stream.count - i)
            got += f.append(stream[i ..< i + n])
            i += n
        }
        #expect(got == whole)
        // Many small messages at once: read in a moment.
        var g = DirectConnect.Framer()
        let start = ContinuousClock.now
        #expect(g.append(Data(repeating: 0, count: 6 * 100_000)).count == 100_000)
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}

/// The same numbers every run.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
