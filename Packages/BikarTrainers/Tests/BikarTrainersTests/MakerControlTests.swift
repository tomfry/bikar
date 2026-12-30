import Foundation
import Testing
import BikarCore
@testable import BikarTrainers

/// Trainers without FTMS, on their makers' own controls (`MakerControl`): Wahoo's, Tacx's FE-C over Bluetooth and
/// Bkool's, through the hub the app rides with. And FTMS always winning on a trainer that has it.
@MainActor
struct MakerControlTests {
    let rig = HubOnFakeLink()
    var hub: TrainerHub { rig.hub }
    var link: FakeTrainerLink { rig.link }
    var control: TrainerControl { rig.control }

    // MARK: Wahoo

    /// An older KICKR: Cycling Power with Wahoo's characteristic in it, no Fitness Machine service.
    private func connectOldKickr() {
        control.servicesFound([StandardGATT.cyclingPower, StandardGATT.heartRate])
        #expect(control.driverNotifies(WahooTrainer.trigger), "subscribed to for its answers")
        control.found(StandardGATT.powerMeasurement)
        control.found(WahooTrainer.trigger)
        control.serviceFound(StandardGATT.cyclingPower)
        control.notifying(WahooTrainer.trigger)
    }

    private func wahoo(_ hex: String) { rig.trainer(hex, on: WahooTrainer.trigger) }

    @Test func anOlderKickrIsUnlockedAndTakesTargets() async {
        connectOldKickr()
        #expect(control.makerName == WahooTrainer.name)
        #expect(control.control == .requesting)
        #expect(link.sent(to: WahooTrainer.trigger) == ["20 ee fc"])
        #expect(link.writes.allSatisfy { $0.withResponse })
        wahoo("01 20")
        #expect(hub.ergReady)
        #expect(rig.logged("ERG control granted (the trainer's own control)"))

        hub.setTarget(200)
        #expect(link.sent(to: WahooTrainer.trigger).last == "42 c8 00")
        wahoo("01 42")
        #expect(control.lastSentTarget == 200)

        // A big step a second later: the trainer needs 2 s between targets, so it waits, and the latest goes.
        await link.advance(by: .seconds(1))
        hub.setTarget(260)
        await link.advance(by: .milliseconds(500))
        hub.setTarget(300)
        #expect(link.sent(to: WahooTrainer.trigger).count == 2, "held back")
        await link.advance(by: .milliseconds(600))
        #expect(link.sent(to: WahooTrainer.trigger).last == "42 2c 01", "300 W, the latest, once 2 s are up")
        #expect(link.sent(to: WahooTrainer.trigger).count == 3)
    }

    @Test func aKickrIntoSimulationGetsItsMassThenTheGradient() {
        connectOldKickr()
        wahoo("01 20")
        control.mass = 83
        #expect(control.setSimulation(grade: 5))
        // 83 kg × 100 = 8300 (6c 20), rolling 0.004 × 10,000 = 40 (28 00), wind 0.51 × 1,000 = 510 (fe 01).
        #expect(link.sent(to: WahooTrainer.trigger).last == "43 6c 20 28 00 fe 01")
        wahoo("01 43")
        // (1 + 5/100) × 65,535 / 2 = 34,406 (66 86).
        #expect(link.sent(to: WahooTrainer.trigger).last == "46 66 86")
        wahoo("01 46")
        #expect(control.setSimulation(grade: -3))
        #expect(link.sent(to: WahooTrainer.trigger).last == "46 28 7c", "only the gradient once in simulation")
        #expect(WahooTrainer.gradeMessage(0) == bytes("46 00 80"))
    }

    @Test func anUnansweredUnlockIsRefusedThenTriedAgain() async {
        connectOldKickr()
        await link.advance(by: .seconds(10))
        #expect(control.control == .denied("No reply from the trainer"))
        hub.setTarget(180)
        #expect(link.sent(to: WahooTrainer.trigger) == ["20 ee fc"], "not asked again straight away")
        await link.advance(by: .seconds(16))
        hub.setTarget(185)
        #expect(link.sent(to: WahooTrainer.trigger) == ["20 ee fc", "20 ee fc"])
        wahoo("01 20")
        #expect(control.control == .granted)
        #expect(link.sent(to: WahooTrainer.trigger).last == "42 b9 00", "the target waiting goes once it's granted")
    }

    @Test func aWriteWithNoAnswerDoesntHoldUpTheNext() async {
        connectOldKickr()
        wahoo("01 20")
        _ = control.setSimulation(grade: 2)
        #expect(link.sent(to: WahooTrainer.trigger).count == 2)
        await link.advance(by: .milliseconds(900))
        #expect(link.sent(to: WahooTrainer.trigger).count == 3, "the gradient goes after 0.8 s without an answer")
        #expect(rig.logged("No reply to 0x43"))
    }

    /// Every KICKR and Neo since 2020: FTMS wins, so Wahoo's own control is never used beside it.
    @Test func aTrainerWithFTMSIsDrivenOverFTMS() {
        control.servicesFound([StandardGATT.ftms, StandardGATT.cyclingPower])
        #expect(!control.driverNotifies(WahooTrainer.trigger))
        for c in [StandardGATT.indoorBikeData, StandardGATT.controlPoint, StandardGATT.machineStatus] { control.found(c) }
        control.serviceFound(StandardGATT.ftms)
        control.found(WahooTrainer.trigger)
        control.found(TacxFEC.toTrainer)
        #expect(control.maker == nil && control.makerName == nil)
        control.notifying(StandardGATT.controlPoint)
        #expect(link.sent(to: StandardGATT.controlPoint) == ["00"])
        #expect(link.sent(to: WahooTrainer.trigger).isEmpty && link.sent(to: TacxFEC.toTrainer).isEmpty)
    }

    @Test func goingForgetsTheMakersControl() {
        connectOldKickr()
        wahoo("01 20")
        control.reset()
        #expect(control.maker == nil && control.control == .none)
        hub.setTarget(200)
        #expect(link.sent(to: WahooTrainer.trigger) == ["20 ee fc"], "nothing goes to a trainer that's gone")
    }

    // MARK: Tacx FE-C over Bluetooth

    private func connectFlux() {
        control.servicesFound([StandardGATT.cyclingPower, TacxFEC.service])
        control.found(StandardGATT.powerMeasurement)
        control.serviceFound(StandardGATT.cyclingPower)
        #expect(control.driverNotifies(TacxFEC.fromTrainer))
        control.found(TacxFEC.fromTrainer)
        control.found(TacxFEC.toTrainer)
        control.serviceFound(TacxFEC.service)
    }

    /// A message from the trainer, framed as it frames them (`4E`, broadcast data).
    private func fromFlux(_ page: String) -> Data {
        var b: [UInt8] = [0xA4, 0x09, 0x4E, 0x05] + [UInt8](bytes(page))
        b.append(b.reduce(0, ^))
        return Data(b)
    }

    @Test func aFluxIsReadyAtOnceAndTakesTargetsAsFECPages() {
        control.mass = 83
        connectFlux()
        #expect(control.makerName == TacxFEC.name && hub.ergReady)
        // The rider (75 kg, a 8 kg bike, 700 mm wheel) and a flat road, each an acknowledged message on channel 5.
        #expect(link.sent(to: TacxFEC.toTrainer) == [
            "a4 09 4f 05 37 4c 1d ff 00 0a 46 00 \(check("a4 09 4f 05 37 4c 1d ff 00 0a 46 00"))",
            "a4 09 4f 05 33 ff ff ff ff 20 4e 50 \(check("a4 09 4f 05 33 ff ff ff ff 20 4e 50"))",
        ])
        #expect(link.writes.allSatisfy { !$0.withResponse })
        hub.setTarget(200)
        // 200 W in quarter watts: 800 (20 03).
        #expect(link.sent(to: TacxFEC.toTrainer).last == "a4 09 4f 05 31 ff ff ff ff ff 20 03 0a")
        #expect(control.lastSentTarget == 200)
        #expect(control.setSimulation(grade: 5))
        let last2 = link.sent(to: TacxFEC.toTrainer).suffix(2)
        #expect(Array(last2) == ["a4 09 4f 05 32 ff ff ff ff 33 7f 64 \(check("a4 09 4f 05 32 ff ff ff ff 33 7f 64"))",
                                 "a4 09 4f 05 33 ff ff ff ff 14 50 50 \(check("a4 09 4f 05 33 ff ff ff ff 14 50 50"))"])
    }

    private func check(_ hex: String) -> String { String(format: "%02x", [UInt8](bytes(hex)).reduce(0, ^)) }

    @Test func aFluxsReadingsComeFromItsPagesNotItsCyclingPower() {
        var heard: [BikeData] = []
        control.onBikeData = { heard.append($0) }
        connectFlux()
        // Page 25: event 5, 90 rpm, accumulated power, 200 W (c8, and 0 in the low half of the next byte).
        control.received(fromFlux("19 05 5a 10 27 c8 30 30"), from: TacxFEC.fromTrainer)
        #expect(heard.last == BikeData(power: 200, cadence: 90))
        // Its Cycling Power reading a moment later is left alone.
        control.received(bytes("00 00 2c 01"), from: StandardGATT.powerMeasurement)
        #expect(heard.count == 1)
        // A page with a bad checksum is dropped.
        var bad = [UInt8](fromFlux("19 06 5a 10 27 c8 30 30"))
        bad[12] ^= 0xFF
        control.received(Data(bad), from: TacxFEC.fromTrainer)
        #expect(heard.count == 1)
        // Page 16: 8.333 m/s is 30 km/h, heart rate 142.
        control.received(fromFlux("10 19 00 00 8d 20 8e 34"), from: TacxFEC.fromTrainer)
        #expect(heard.last?.heartRate == 142)
        #expect(abs((heard.last?.speedKph ?? 0) - 30) < 0.01)
    }

    // MARK: Bkool

    @Test func aBkoolTakesBareFECPages() {
        control.servicesFound([StandardGATT.cyclingPower, BkoolTrainer.service])
        control.found(StandardGATT.powerMeasurement)
        control.found(BkoolTrainer.control)
        #expect(control.makerName == BkoolTrainer.name && hub.ergReady)
        #expect(link.sent(to: BkoolTrainer.control) == ["37 4c 1d ff 00 0a 46 00"])
        hub.setTarget(200)
        #expect(link.sent(to: BkoolTrainer.control).last == "31 25 ff ff ff ff 20 03")
        _ = control.setSimulation(grade: -2)
        // (−2 + 200) / 0.01 = 19,800 (58 4d), rolling resistance 0.004 / 0.00005 = 80 (50).
        #expect(link.sent(to: BkoolTrainer.control).last == "33 25 ff ff ff 58 4d 50")
        control.releaseControl()
        #expect(link.sent(to: BkoolTrainer.control).last == "33 25 ff ff ff 20 4e 50", "a flat road when the ride ends")
    }

    // MARK: The pages themselves

    @Test func fecPages() {
        #expect(FEC.userConfiguration(riderKg: 75, bikeKg: 8, wheelMetres: 0.7) == [UInt8](bytes("37 4c 1d ff 00 0a 46 00")))
        // A 9.5 kg bike is 190 (0xbe): its low half in the top of byte 4, the rest in byte 5; a 622 mm wheel's 2 mm too.
        #expect(FEC.userConfiguration(riderKg: 60.5, bikeKg: 9.5, wheelMetres: 0.622) == [UInt8](bytes("37 a2 17 ff e2 0b 3e 00")))
        #expect(FEC.trackResistance(grade: -3.5) == [UInt8](bytes("33 ff ff ff ff c2 4c 50")))
        #expect(FEC.targetPower(-5) == [UInt8](bytes("31 ff ff ff ff ff 00 00")), "never a negative target")
        #expect(FEC.reading([UInt8](bytes("19 05 ff 10 27 ff 3f 30"))) == nil, "no power, no cadence")
    }
}
