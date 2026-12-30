import Foundation
import Testing
import BikarCore
@testable import BikarTrainers

/// A ride on a smart trainer with nothing but the standards (FTMS and Cycling Power, no driver), through the hub the app
/// rides with: connecting, power and cadence, ERG, Bikar's gears as power targets, a free sprint, and reconnecting.
/// Bikar works with any trainer, and this is the path most of them take. The bytes are FTMS's (Bluetooth SIG Fitness
/// Machine Service 1.0): the control point `2AD9` (`00` request control, `07` start, `05 <watts>` target power, `11 …`
/// simulation, `01` reset, each answered `80 op result`), Indoor Bike Data `2AD2`, Fitness Machine Status `2ADA`.
@MainActor
struct FTMSTrainerRideTests {
    let rig = HubOnFakeLink()
    var hub: TrainerHub { rig.hub }
    var link: FakeTrainerLink { rig.link }
    var control: TrainerControl { rig.control }
    let controlPoint = StandardGATT.controlPoint

    private func reply(_ hex: String) { rig.reply(hex) }

    /// The trainer connects and grants the control it's asked for straight away.
    private func connect() {
        control.connectFTMSTrainer()
        reply("80 00 01")
        reply("80 07 01")
    }

    /// ERG at these watts, the trainer taking the target.
    private func erg(_ watts: Int) {
        hub.setTarget(watts)
        reply("80 05 01")
    }

    // MARK: Connecting

    /// On connecting, the log says "ERG control granted" straight away. A trainer without a driver is asked for the
    /// control as soon as its control point's notifications are on, and started.
    @Test func connectingAsksForTheControlStraightAway() {
        control.connectFTMSTrainer()
        #expect(control.driver == nil && !hub.hasOwnGears)
        #expect(link.sent(to: controlPoint) == ["00"])
        #expect(control.control == .requesting)
        reply("80 00 01")
        #expect(rig.logged("ERG control granted"))
        #expect(link.sent(to: controlPoint) == ["00", "07"])
        reply("80 07 01")
        #expect(hub.ergReady && hub.gearsAvailable, "ERG, and Bikar's gears as targets")
        #expect(link.writes.allSatisfy { $0.to == controlPoint && $0.withResponse })
    }

    /// A trainer that doesn't answer the request is asked again (every 2.5 s), and granted when it does.
    @Test func aRequestThatGoesUnansweredIsAskedAgain() async {
        control.connectFTMSTrainer()
        await link.advance(by: .milliseconds(2400))
        #expect(link.sent(to: controlPoint) == ["00"])
        await link.advance(by: .milliseconds(100))
        #expect(link.sent(to: controlPoint) == ["00", "00"])
        #expect(rig.logged("No reply to command 0x00"))
        reply("80 00 01")
        #expect(rig.logged("ERG control granted") && hub.ergReady)
    }

    // MARK: Riding

    /// Power and cadence read through a ride, from Indoor Bike Data, second by second.
    @Test func powerAndCadenceReadThroughARide() async {
        connect()
        // flags 0x0044: speed, cadence (rpm × 2), power (W).
        for (watts, rpm) in [(180, 85), (220, 92), (310, 101), (150, 78)] {
            let p = UInt32(watts), c = UInt32(rpm * 2)
            rig.trainer(String(format: "44 00 b8 0b %02x %02x %02x %02x", c & 0xff, c >> 8, p & 0xff, p >> 8),
                        on: StandardGATT.indoorBikeData)
            #expect(hub.power == Double(watts) && hub.cadence == Double(rpm) && hub.isFresh)
            await link.advance(by: .seconds(1))
        }
        await link.advance(by: .seconds(3))
        #expect(!hub.isFresh, "a trainer gone quiet isn't read as still riding")
    }

    /// A trainer that sends Cycling Power as well as FTMS is read from FTMS; its Cycling Power only when FTMS has no
    /// power for 3 s, the cadence then from its crank revolutions.
    @Test func cyclingPowerOnlyWhenFTMSIsQuiet() async {
        connect()
        rig.trainer("44 00 b8 0b b4 00 c8 00", on: StandardGATT.indoorBikeData)   // FTMS: 200 W, 90 rpm
        // Cycling Power with crank data (flags 0x0020): 250 W, 10 revs at 1 s, then 13 revs at 3 s: 90 rpm.
        rig.trainer("20 00 fa 00 0a 00 00 04", on: StandardGATT.powerMeasurement)
        #expect(hub.power == 200, "FTMS first")
        await link.advance(by: .seconds(4))
        rig.trainer("20 00 fa 00 0a 00 00 04", on: StandardGATT.powerMeasurement)
        await link.advance(by: .seconds(2))
        rig.trainer("20 00 fa 00 0d 00 00 0c", on: StandardGATT.powerMeasurement)
        #expect(hub.power == 250 && abs(hub.cadence - 90) < 0.01)
    }

    // MARK: ERG

    /// ERG holds a target, and changes of target are followed. The target goes out once the control is granted, is
    /// clamped to the trainer's power range, isn't sent again every tick, and each change goes out (a big one at once,
    /// a small one on the next tick a second on).
    @Test func ergHoldsATargetAndFollowsChanges() async {
        control.connectFTMSTrainer()
        rig.trainer("00 00 e8 03 01 00", on: StandardGATT.powerRange)   // 0–1,000 W, 1 W steps
        #expect(rig.logged("Power range 0–1000 W"))
        hub.setTarget(200)
        #expect(link.sent(to: controlPoint) == ["00"], "waits for the control")
        reply("80 00 01")
        reply("80 07 01")
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00"])
        reply("80 05 01")
        #expect(control.lastSentTarget == 200)
        for _ in 0..<10 {
            hub.setTarget(200)
            await link.advance(by: .seconds(1))
        }
        #expect(link.sent(to: controlPoint).count == 3, "held, not sent again")
        hub.setTarget(230)
        #expect(link.sent(to: controlPoint).last == "05 e6 00", "a big change at once")
        reply("80 05 01")
        hub.setTarget(236)
        #expect(link.sent(to: controlPoint).last == "05 e6 00")
        await link.advance(by: .seconds(1))
        hub.setTarget(236)
        #expect(link.sent(to: controlPoint).last == "05 ec 00", "a small one a second on")
        reply("80 05 01")
        hub.setTarget(1400)
        #expect(link.sent(to: controlPoint).last == "05 e8 03", "within the trainer's range")
        reply("80 05 01")
        #expect(control.lastSentTarget == 1000)
    }

    // MARK: GEARS

    /// In GEARS the gear buttons change the resistance (Bikar's gears, sent as a power target). The ride asks for what
    /// the gear takes at the cadence on the road (`VirtualGears.target`, as `RideEngine.updateTarget` works it out),
    /// and the hub sends it as an ERG target: a gear up asks for more, a gear down less.
    @Test func gearsAreSentAsPowerTargets() async {
        connect()
        var gears = VirtualGears(gear: 11)
        func target() -> Int { Int(gears.target(cadence: 90, grade: 2, mass: 80).rounded()) }
        var sent: [Int] = []
        for press in [0, +1, +1, -1, -3] {
            gears.shift(press)
            hub.setTarget(target())   // `RideCore.sendGears` on a trainer without gears of its own
            await link.advance(by: .seconds(1))
            hub.setTarget(target())   // the next tick, for a change too small to go at once
            reply("80 05 01")
            sent.append(target())
        }
        #expect(sent[1] > sent[0] && sent[2] > sent[1] && sent[3] < sent[2] && sent[4] < sent[3])
        let targets = link.sent(to: controlPoint).dropFirst(2)
        #expect(Array(targets) == sent.map { String(format: "05 %02x %02x", UInt32($0 & 0xff), UInt32($0 >> 8)) })
        #expect(control.lastSentTarget == sent.last)
    }

    /// The ride starts in the app's last gear. A trainer without gears of its own never reports one (`hub.bikeGear`
    /// stays nil), so it's the gear the app kept (`VirtualGears.saved`), and telling the trainer a gear sends nothing.
    @Test func theRideStartsInTheAppsLastGear() {
        connect()
        #expect(hub.bikeGear == nil && !hub.hasOwnGears)
        let writes = link.writes.count
        hub.setBikeGear(15)
        #expect(link.writes.count == writes, "no gear to set on an FTMS trainer")

        let key = "bikar.gear"
        let kept = UserDefaults.standard.object(forKey: key)
        defer { if let kept { UserDefaults.standard.set(kept, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(VirtualGears.saved == VirtualGears.start, "a first ride: the middle gear")
        VirtualGears.saved = 15
        #expect(VirtualGears.saved == 15, "the last gear ridden, kept for the next ride")
        UserDefaults.standard.set(40, forKey: key)
        #expect(VirtualGears.saved == VirtualGears.count, "never outside the gears")
    }

    // MARK: A free sprint

    /// A free sprint in a workout lets go of ERG (simulation mode), and ERG comes back after it. Simulation at a gentle
    /// 1.5% on the way in (sent again every 10 s, not every tick); after it the target goes out at once, even the same
    /// watts as before the sprint.
    @Test func aFreeSprintLetsGoOfERGAndERGComesBack() async {
        connect()
        erg(200)
        hub.setFree(guide: 600)
        // 11, wind 0, grade 150 (1.5% in 0.01%), rolling 40, drag 51.
        #expect(link.sent(to: controlPoint).last == "11 00 00 96 00 28 33")
        #expect(hub.targetWatts == nil && hub.isFree)
        reply("80 11 01")
        for _ in 0..<9 {
            await link.advance(by: .seconds(1))
            hub.setFree(guide: 600)
        }
        #expect(link.sent(to: controlPoint).filter { $0.hasPrefix("11") }.count == 1)
        await link.advance(by: .seconds(1))
        hub.setFree(guide: 600)
        #expect(link.sent(to: controlPoint).filter { $0.hasPrefix("11") }.count == 2, "again after 10 s")
        reply("80 11 01")
        hub.setTarget(200)
        #expect(link.sent(to: controlPoint).last == "05 c8 00", "ERG back at once")
        reply("80 05 01")
        #expect(control.lastSentTarget == 200 && hub.targetWatts == 200 && !hub.isFree)
    }

    /// A trainer without simulation mode refuses it, and its free sprints are held in ERG at the sprint's guide.
    @Test func aTrainerWithoutSimulationHoldsTheSprintInERG() {
        connect()
        erg(200)
        hub.setFree(guide: 600)
        reply("80 11 02")   // not supported
        #expect(rig.logged("Simulation mode: not supported"))
        hub.setFree(guide: 600)
        #expect(link.sent(to: controlPoint).last == "05 58 02", "600 W in ERG instead")
        reply("80 05 01")
        #expect(control.lastSentTarget == 600)
    }

    // MARK: Reconnecting

    /// Turned off and on mid-ride, it reconnects and ERG resumes. The trainer goes with a target unanswered; that reply
    /// is forgotten, and on the reconnect the control is asked for and the ride's target sent without the ride doing
    /// anything.
    @Test func turnedOffAndOnMidRideERGResumes() async {
        connect()
        erg(200)
        hub.setTarget(240)   // on its way when the trainer goes
        control.reset()
        #expect(!hub.ergReady)
        let before = link.writes.count
        await link.advance(by: .seconds(5))
        #expect(link.writes.count == before)
        #expect(!rig.logged("No reply to command 0x05"), "the reply that never came is forgotten")

        control.connectFTMSTrainer()
        #expect(link.sent(to: controlPoint).last == "00")
        reply("80 00 01")
        #expect(hub.ble.log.filter { $0.hasSuffix(" ERG control granted") }.count == 2)
        reply("80 07 01")
        #expect(link.sent(to: controlPoint).last == "05 f0 00", "the target held again")
        reply("80 05 01")
        #expect(hub.ergReady && control.lastSentTarget == 240)
    }

    /// A ride ends (the control handed back, `01`) and the next starts before the trainer has answered: the request
    /// queued behind the reset is still a request when the reset is answered, so the next target doesn't ask again.
    @Test func aNewRideJustAfterTheLastAsksForTheControlOnce() {
        connect()
        erg(200)
        hub.endERG()
        #expect(link.sent(to: controlPoint).last == "01")
        hub.setTarget(180)
        reply("80 01 01")
        #expect(control.control == .requesting)
        hub.setTarget(250)   // a big change while the control is asked for
        reply("80 00 01")
        reply("80 07 01")
        reply("80 05 01")
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00", "01", "00", "07", "05 fa 00"])
        #expect(hub.ergReady && control.lastSentTarget == 250)
    }

    /// Another app taking the control (status `FF`) mid-ride: asked for again, and the target sent again.
    @Test func controlTakenByAnotherAppIsAskedForAgain() {
        connect()
        erg(200)
        rig.trainer("ff", on: StandardGATT.machineStatus)
        #expect(rig.logged("Bike says another app took control"))
        #expect(link.sent(to: controlPoint).last == "00")
        reply("80 00 01")
        reply("80 07 01")
        #expect(link.sent(to: controlPoint).last == "05 c8 00")
    }
}
