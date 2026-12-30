import Foundation
import Testing
import BikarCore
@testable import BikarTrainers

/// ERG and a rider who isn't pedalling, through the whole hub: whatever happens (a long stop, a ride begun with the legs
/// still, the trainer away), a trainer that reports cadence is never asked for the full target until the pedals turn,
/// and then it comes back over a few seconds. A cadence sensor that has died can't hold the rider at the easy watts.
@MainActor
struct ErgStopTests {
    let rig = HubOnFakeLink()
    var hub: TrainerHub { rig.hub }

    private func connect() {
        rig.control.connectFTMSTrainer()
        rig.reply("80 00 01")
        rig.reply("80 07 01")
    }

    /// Indoor Bike Data with speed, cadence and power, or (`rpm` nil) speed and power.
    private func reading(_ watts: Int, _ rpm: Int?) {
        let p = String(format: "%02x %02x", watts & 0xff, watts >> 8)
        if let rpm {
            rig.trainer(String(format: "44 00 b8 0b %02x %02x ", (rpm * 2) & 0xff, (rpm * 2) >> 8) + p, on: StandardGATT.indoorBikeData)
        } else {
            rig.trainer("40 00 b8 0b " + p, on: StandardGATT.indoorBikeData)
        }
    }

    /// Every target written so far, in watts.
    private var targets: [Int] {
        rig.link.sent(to: StandardGATT.controlPoint).filter { $0.hasPrefix("05") }.map { hex in
            let b = [UInt8](bytes(hex))
            return Int(b[1]) | Int(b[2]) << 8
        }
    }

    /// A second of ERG at `target`: what the trainer says (nothing, if it's quiet), then the ride's tick, ten times.
    private func second(_ target: Int, says: (watts: Int, rpm: Int?)? = nil) async {
        if let says { reading(says.watts, says.rpm) }
        for _ in 0..<10 {
            hub.setTarget(target)
            if !rig.link.writes.isEmpty { rig.reply("80 05 01") }
            await rig.link.advance(by: .milliseconds(100))
        }
    }

    @Test func aLongStopStaysEasyUntilThePedalsTurn() async {
        connect()
        for _ in 0..<5 { await second(250, says: (250, 90)) }
        #expect(targets.last == 250)
        for _ in 0..<3 { await second(250, says: (0, 0)) }
        let stopped = targets.count
        #expect(targets.last == ErgStartGuard.rest && hub.ergResting)
        for _ in 0..<200 { await second(250, says: (0, 0)) }
        #expect(targets.count > stopped, "still sent now and then")
        #expect(targets.dropFirst(stopped).allSatisfy { $0 <= ErgStartGuard.rest }, "however long the stop")
        // Pedalling again: from easy, over six seconds.
        let before = targets.count
        for _ in 0..<8 { await second(250, says: (90, 80)) }
        let back = Array(targets.dropFirst(before))
        #expect(back.first.map { $0 < 80 } == true && back == back.sorted() && back.last == 250)
    }

    /// The trainer goes quiet, and away, for three minutes: what's kept for when it's back is the easy target.
    @Test func aTrainerBackAfterALongAbsenceStartsEasy() async {
        connect()
        for _ in 0..<5 { await second(250, says: (250, 90)) }
        rig.control.reset()
        for _ in 0..<180 { await second(250) }
        let before = targets.count
        connect()
        #expect(targets.dropFirst(before).allSatisfy { $0 <= ErgStartGuard.rest })
        await second(250, says: (0, 0))
        #expect(targets.last == ErgStartGuard.rest)
        for _ in 0..<8 { await second(250, says: (90, 80)) }
        #expect(targets.last == 250)
    }

    /// A ride begun before the pedals have turned: easy from the first send, and the ramp when they do.
    @Test func aColdStartIsEasyFromTheFirstSend() async {
        connect()
        reading(0, 0)
        for _ in 0..<130 { await second(250, says: (0, 0)) }
        #expect(!targets.isEmpty && targets.allSatisfy { $0 <= ErgStartGuard.rest })
        let before = targets.count
        for _ in 0..<8 { await second(250, says: (90, 80)) }
        let back = Array(targets.dropFirst(before))
        #expect(back.first.map { $0 < 80 } == true && back.last == 250)
    }

    /// Already pedalling as the ride begins: the target, at once.
    @Test func aStartAlreadyPedallingGetsTheTarget() async {
        connect()
        reading(120, 85)
        hub.setTarget(250)
        #expect(targets == [250])
    }

    /// The cadence dies and the rider coasts for a moment: the easy target lasts while no cadence could be a stop, and
    /// then the watts alone bring the target back, over the same ramp.
    @Test func aDeadCadenceSensorDoesntTrapTheRider() async {
        connect()
        for _ in 0..<5 { await second(250, says: (250, 90)) }
        for _ in 0..<3 { await second(250, says: (0, 0)) }
        #expect(targets.last == ErgStartGuard.rest)
        // The watts follow what the trainer's asked for, with no cadence.
        for _ in 0..<100 { await second(250, says: (targets.last ?? 0, 0)) }
        #expect(targets.last == ErgStartGuard.rest, "never sooner than before: it may be the wheel running down")
        let before = targets.count
        for _ in 0..<40 { await second(250, says: (targets.last ?? 0, 0)) }
        let back = Array(targets.dropFirst(before).drop { $0 <= ErgStartGuard.rest })
        #expect(back.first.map { $0 < 120 } == true && back.last == 250)
        // And a stop is still a stop.
        for _ in 0..<3 { await second(250, says: (0, 0)) }
        #expect(targets.last == ErgStartGuard.rest)
        for _ in 0..<200 { await second(250, says: (0, 0)) }
        #expect(targets.last == ErgStartGuard.rest)
    }

    /// A trainer that never sends a cadence can't be judged by it: its target is as asked for.
    @Test func aTrainerWithoutCadenceHoldsItsTarget() async {
        connect()
        for _ in 0..<150 { await second(250, says: (0, nil)) }
        #expect(!hub.reportsCadence && targets.allSatisfy { $0 == 250 })
    }

    /// What's known of one trainer's cadence isn't taken for the next one's; a drop keeps it.
    @Test func anotherTrainerStartsAfresh() {
        connect()
        reading(200, 90)
        #expect(hub.reportsCadence && hub.cadence == 90)
        rig.control.reset()
        #expect(hub.reportsCadence)
        rig.control.reset(forgetting: true)
        #expect(!hub.reportsCadence && hub.cadence == 0)
    }

    // MARK: Cadence from the other channel

    /// FTMS with power but no cadence, and Cycling Power with crank data: the cadence is the crank's, the power FTMS's.
    @Test func aCadenceOnlyInCyclingPowerIsRead() async {
        connect()
        reading(200, nil)
        rig.trainer("20 00 fa 00 0a 00 00 04", on: StandardGATT.powerMeasurement)   // 10 revs at 1 s
        await rig.link.advance(by: .seconds(2))
        reading(205, nil)
        rig.trainer("20 00 fa 00 0d 00 00 0c", on: StandardGATT.powerMeasurement)   // 13 revs at 3 s: 90 rpm
        #expect(hub.power == 205 && abs(hub.cadence - 90) < 0.01 && !hub.powerFromMeter)
        // A main channel with a cadence of its own is still the one read.
        reading(210, 70)
        rig.trainer("20 00 fa 00 10 00 00 14", on: StandardGATT.powerMeasurement)
        #expect(hub.power == 210 && hub.cadence == 70)
    }

    /// The channel with the cadence goes quiet and another sends power alone: the last cadence isn't kept for ever.
    @Test func aCadenceWithNothingBehindItGoes() async {
        connect()
        reading(200, 90)
        for _ in 0..<4 {
            await rig.link.advance(by: .seconds(1))
            rig.trainer("00 00 c8 00", on: StandardGATT.powerMeasurement)   // Cycling Power, power only
        }
        #expect(hub.isFresh && hub.cadence == 0)
    }

    @Test func thePowerMetersCadenceFillsInForATrainerWithNone() {
        connect()
        reading(200, nil)
        hub.ble.onMeterData?(BikeData(power: 215, cadence: 91))
        #expect(hub.power == 200 && hub.cadence == 91 && !hub.powerFromMeter)
        reading(200, 85)
        hub.ble.onMeterData?(BikeData(power: 215, cadence: 91))
        #expect(hub.cadence == 85)
    }

    @Test func aCorruptReadingIsLeftOut() {
        connect()
        reading(200, 90)
        reading(32_767, 90)
        #expect(hub.power == 200)
        reading(210, 3000)
        #expect(hub.power == 210 && hub.cadence == 90)
    }

    // MARK: Handing the trainer back

    @Test func handingBackIsAskedAgainWhenItGoesUnanswered() async {
        connect()
        hub.setTarget(200)
        rig.reply("80 05 01")
        hub.endERG()
        func resets() -> Int { rig.link.sent(to: StandardGATT.controlPoint).filter { $0 == "01" }.count }
        #expect(resets() == 1)
        await rig.link.advance(by: .seconds(2.5))
        #expect(resets() == 2)
        await rig.link.advance(by: .seconds(30))
        #expect(resets() == 3, "three at most")
    }

    @Test func aRideThatEndsWithTheTrainerAwayHandsItBackWhenItsBack() {
        connect()
        hub.setTarget(200)
        rig.reply("80 05 01")
        rig.control.reset()
        hub.endERG()
        rig.control.connectFTMSTrainer()
        rig.reply("80 00 01")
        #expect(rig.link.sent(to: StandardGATT.controlPoint).last == "01")
        rig.reply("80 01 01")
        // The next ride takes the target.
        hub.setTarget(180)
        rig.reply("80 00 01")
        rig.reply("80 07 01")
        #expect(rig.link.sent(to: StandardGATT.controlPoint).last == "05 b4 00")
    }

    /// GEARS ends with the ride, so it isn't taken for a ride still on, and the next ride's first gear is sent.
    @Test func theBikesOwnGearsEndWithTheRide() async {
        rig.control.connectAtom()
        hub.rideOwnGears(gear: 8)
        await rig.link.advance(by: .seconds(1))
        hub.endERG()
        #expect(!hub.onOwnGears)
        let before = rig.link.sent(to: WattbikeAtom.toBike).count
        hub.rideOwnGears(gear: 8)
        await rig.link.advance(by: .seconds(1))
        #expect(rig.link.sent(to: WattbikeAtom.toBike).count > before)
    }
}
