import Foundation
import Testing
import BikarCore
@testable import BikarTrainers

/// A ride on the Wattbike Atom, through the hub the app rides with (`TrainerHub`): connecting, GEARS, ERG, switching
/// between them and reconnecting, as a rider would check them on the bike by hand. The hub, its control and the Atom's
/// driver are the real ones; the bike is a fake link (`HubOnFakeLink`) that records every write and keeps a clock the
/// test moves. The bike's messages are the ones in the Wattbike app's traces (PacketLogger): `seq 03 type data`, each
/// side counting its own seq; Bikar's seq starts at 0x41.
///
/// The ride's own choices (which gear it starts in, what's on show) are the app's `RideCore`; these tests call the hub
/// as `RideCore` does and check what reaches the bike and what the hub hands back.
@MainActor
struct WattbikeAtomRideTests {
    let rig = HubOnFakeLink()
    var hub: TrainerHub { rig.hub }
    var link: FakeTrainerLink { rig.link }
    var control: TrainerControl { rig.control }
    let toBike = WattbikeAtom.toBike, fromBike = WattbikeAtom.fromBike, controlPoint = StandardGATT.controlPoint

    /// The bike says something on its channel.
    private func bike(_ hex: String) { rig.trainer(hex, on: fromBike) }
    private func reply(_ hex: String) { rig.reply(hex) }

    /// Bikar setting the bike's gear: `seq 03 b5 gear`.
    private func gearWrite(_ seq: Int, _ gear: Int) -> String { String(format: "%02x 03 b5 %02x", UInt32(seq), UInt32(gear)) }
    /// The bike reporting its gear: confirming Bikar's (`01`) or from its shifter (`00`).
    private func gearReport(_ gear: Int, shifter: Bool = false, seq: Int = 0x0c) -> String {
        String(format: "%02x 03 b6 %02x %@ 00 00 00", UInt32(seq), UInt32(gear), shifter ? "00" : "01")
    }

    /// The Atom connects and, after the set-up, says which gear it's in, as it did in the capture (8).
    private func connect(inGear gear: Int = 8) {
        control.connectAtom()
        bike(gearReport(gear))
    }

    /// ERG at these watts, as the ride asks for it, the bike granting the control and taking the target.
    private func erg(_ watts: Int) {
        hub.setTarget(watts)
        reply("80 00 01")
        reply("80 07 01")
        reply("80 05 01")
    }

    /// A second of riding: the bike's power and cadence (Indoor Bike Data: 30 km/h, 90 rpm, 200 W).
    private func pedal() { rig.trainer("44 00 b8 0b b4 00 c8 00", on: StandardGATT.indoorBikeData) }

    // MARK: Connecting

    /// Tapping it connects, and the connection log doesn't say "ERG control granted": no FTMS control at connect on an
    /// Atom.
    @Test func connectingTakesNoFTMSControl() {
        control.connectAtom()
        #expect(link.sent(to: controlPoint).isEmpty)
        #expect(control.control == .none && !hub.ergReady)
        #expect(!rig.logged("ERG control granted"))
        #expect(hub.hasOwnGears && hub.gearsAvailable, "GEARS is ready without it: the bike's own gears")
    }

    /// The console shows the set-up written to the bike: `write Wattbike 41 03 c1 0f 00`, then `42 03 39 03 01 00` (the
    /// first byte counts up across reconnects), then `Wattbike gear <n> confirmed`: the gear the bike's display shows.
    @Test func theSetUpIsWrittenThenTheBikeSaysItsGear() {
        control.connectAtom()
        #expect(link.writes == [
            .init(bytes: bytes("41 03 c1 0f 00"), to: toBike, withResponse: true),
            .init(bytes: bytes("42 03 39 03 01 00"), to: toBike, withResponse: true),
        ])
        #expect(link.lines == ["write Wattbike 41 03 c1 0f 00", "write Wattbike 42 03 39 03 01 00"])
        #expect(hub.bikeGear == nil, "no gear until the bike says")
        bike("0c 03 b6 08 01 00 00 00")
        #expect(link.lines.last == "Wattbike gear 8 confirmed")
        #expect(hub.bikeGear == 8)
        #expect(rig.heard.gears.map(\.gear) == [8] && !rig.heard.gears[0].fromShifter)

        // Off and on again: the same set-up, the first byte counting on.
        control.reset()
        control.connectAtom()
        #expect(link.sent(to: toBike) == ["41 03 c1 0f 00", "42 03 39 03 01 00", "43 03 c1 0f 00", "44 03 39 03 01 00"])
        bike("0d 03 b6 0c 01 00 00 00")
        #expect(link.lines.last == "Wattbike gear 12 confirmed")
        #expect(hub.bikeGear == 12)
    }

    // MARK: GEARS

    /// A ride begun in GEARS starts in the gear the bike's display shows, without the bike changing gear. The ride
    /// starts from the gear the hub heard (`RideCore.start` takes `hub.bikeGear`), and its first GEARS send asks the
    /// bike for that same gear and nothing else.
    @Test func aRideInGearsStartsInTheBikesGearWithoutMovingIt() async {
        connect(inGear: 8)
        #expect(hub.bikeGear == 8)
        let before = link.writes.count
        hub.rideOwnGears(gear: hub.bikeGear!)
        await settle()
        #expect(link.writes.dropFirst(before).map(\.description) == ["43 03 b5 08 → \(toBike)"], "the gear it's in: no change")
        bike(gearReport(8, seq: 0x0d))
        #expect(hub.bikeGear == 8 && hub.onOwnGears)
        #expect(link.sent(to: controlPoint).isEmpty, "GEARS on the Atom is never FTMS")
        #expect(link.clock.waiting == 0, "no FTMS reset to wait for")
    }

    /// The on-screen gear buttons move the bike's gear one step each, both ways, and the bike's display agrees with the
    /// app's (`write Wattbike … 03 b5 <gear>`, then `Wattbike gear <gear> confirmed`).
    @Test func theGearButtonsMoveTheBikeOneStepEachWayAndItAgrees() async {
        connect(inGear: 8)
        hub.rideOwnGears(gear: 8)
        await settle()
        bike(gearReport(8, seq: 0x0d))
        var gears = VirtualGears(gear: 8)
        var seq = 0x44
        var bikeSeq = 0x0e
        for press in [+1, +1, -1, -1, -1] {
            let writes = link.writes.count
            gears.shift(press)   // a tap, as `RideCore.shift` does it: one step, then the bike is told
            hub.setBikeGear(gears.gear)
            #expect(link.writes.count == writes + 1, "one write a tap")
            #expect(link.sent(to: toBike).last == gearWrite(seq, gears.gear))
            #expect(link.lines.last == "write Wattbike \(gearWrite(seq, gears.gear))")
            bike(gearReport(gears.gear, seq: bikeSeq))
            #expect(link.lines.last == "Wattbike gear \(gears.gear) confirmed")
            #expect(hub.bikeGear == gears.gear)
            seq += 1
            bikeSeq += 1
        }
        #expect(rig.heard.gears.map(\.gear) == [8, 8, 9, 10, 9, 8, 7])
        #expect(rig.heard.gears.allSatisfy { !$0.fromShifter }, "confirmations of the app's gear, not the shifter")
        #expect(link.sent(to: controlPoint).isEmpty)
    }

    /// The shifter on the bike moves the ride's gear one step a press, both ways (`Wattbike gear <n> from its
    /// shifter`). (The resistance changing with it is the bike's own gear mode: not something Bikar sends.)
    @Test func theBikesShifterMovesTheRidesGearOneStepAPress() async {
        connect(inGear: 8)
        hub.rideOwnGears(gear: 8)
        await settle()
        let before = link.writes.count
        for (i, gear) in [9, 10, 9, 8, 7].enumerated() { bike(gearReport(gear, shifter: true, seq: 0x20 + i)) }
        #expect(Array(rig.heard.gears.dropFirst().map(\.gear)) == [9, 10, 9, 8, 7])
        #expect(rig.heard.gears.dropFirst().allSatisfy { $0.fromShifter })
        #expect(hub.bikeGear == 7)
        #expect(link.lines.contains("Wattbike gear 9 from its shifter") && link.lines.last == "Wattbike gear 7 from its shifter")
        #expect(link.writes.count == before, "the bike has shifted itself: nothing is written back")
        #expect(rig.heard.shifts.isEmpty, "the Atom reports the gear it's in, never bare presses")
    }

    /// Riding a minute in one gear, the bike doesn't change gear by itself. The ride sends GEARS on every tick
    /// (`RideCore.sendGears`) and the bike talks all the time (its power, its resistance level, its pedal data): the
    /// bike is asked for its gear once, and nothing it says is taken for a shift.
    @Test func aMinuteInOneGearTheBikeIsNeverMoved() async {
        connect(inGear: 8)
        for second in 0..<60 {
            for _ in 0..<10 { hub.rideOwnGears(gear: 8) }
            if second == 0 { await settle(); bike(gearReport(8, seq: 0x0d)) }
            pedal()
            bike(String(format: "%02x 03 ba 02 %02x 00 01 00", UInt32(0x40 + second), UInt32(60 + second % 7)))
            bike("f2 03 a1 00 c7 c7 00 00 00 00 3a 00")
            bike("f3 03 9e 00 10 00")
            bike("f4 03 9f 00 10 00")
            await link.advance(by: .seconds(1))
        }
        #expect(link.sent(to: toBike) == ["41 03 c1 0f 00", "42 03 39 03 01 00", "43 03 b5 08"], "the gear once, and only that")
        #expect(link.sent(to: controlPoint).isEmpty)
        #expect(rig.heard.gears.map(\.gear) == [8, 8], "the set-up's report and the confirmation, nothing else")
        #expect(hub.bikeGear == 8)
        #expect(hub.power == 200 && hub.cadence == 90 && hub.isFresh)
    }

    /// Entering GEARS from ERG and tapping a gear button straight away, the bike ends in the tapped gear, not the one
    /// before it. The tap goes at once; the gear sent once the FTMS reset has gone through (700 ms) is the tapped one.
    @Test(arguments: [[9], [7], [9, 10]])
    func aTapStraightAfterERGToGearsLandsInTheTappedGear(taps: [Int]) async {
        connect(inGear: 8)
        erg(200)
        hub.rideOwnGears(gear: 8)
        for gear in taps { hub.setBikeGear(gear) }
        let tapped = taps.last!
        #expect(Array(link.sent(to: toBike).dropFirst(2)) == taps.enumerated().map { gearWrite(0x43 + $0.offset, $0.element) },
                "each tap at once")
        reply("80 01 01")
        await link.advance(by: .milliseconds(700))
        #expect(link.sent(to: toBike).last == gearWrite(0x43 + taps.count, tapped), "the pause ends on the tapped gear")
        #expect(!link.sent(to: toBike).contains { $0.hasSuffix("b5 08") }, "never the gear from before the tap")
        bike(gearReport(tapped, seq: 0x30))
        #expect(hub.bikeGear == tapped)
    }

    // MARK: ERG

    /// On a switch to ERG the connection log says "ERG control granted", and the bike holds the target. Bikar's half of
    /// holding it: the target goes to the bike once the control is granted, isn't sent again every tick, and is sent
    /// again every 15 s in case a write was lost. (The watts the bike then makes are the bike's.) And in ERG nothing
    /// goes on the bike's own channel: no gear.
    @Test func ergTakesTheControlAndHoldsTheTarget() async {
        connect(inGear: 8)
        hub.setTarget(200)
        #expect(link.sent(to: controlPoint) == ["00"])
        reply("80 00 01")
        #expect(rig.logged("ERG control granted"))
        #expect(hub.ergReady)
        reply("80 07 01")
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00"])
        reply("80 05 01")
        #expect(control.lastSentTarget == 200 && hub.targetWatts == 200 && !hub.onOwnGears)

        for _ in 0..<14 {
            pedal()
            hub.setTarget(200)
            await link.advance(by: .seconds(1))
        }
        #expect(link.sent(to: controlPoint).count == 3, "held, not sent again every tick")
        await link.advance(by: .seconds(1))
        hub.setTarget(200)
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00", "05 c8 00"], "sent again after 15 s")
        reply("80 05 01")
        #expect(hub.power == 200 && hub.cadence == 90)
        #expect(link.sent(to: toBike).count == 2, "only the set-up: in ERG no gear goes to the bike")
    }

    /// Harder and Easier (or a workout step) change the target, and the bike follows within a couple of seconds. Harder
    /// and Easier move it 2% (the default step): a small change, which goes on the next tick a second on
    /// (`ErgSendPolicy`); a workout step's big change goes at once; and only the latest of several quick changes is
    /// sent.
    @Test func harderAndEasierChangeTheTarget() async {
        connect(inGear: 8)
        erg(200)
        hub.setTarget(204)   // Harder
        #expect(link.sent(to: controlPoint).last == "05 c8 00", "a small change waits for the second")
        await link.advance(by: .seconds(1))
        hub.setTarget(204)
        #expect(link.sent(to: controlPoint).last == "05 cc 00")
        reply("80 05 01")
        #expect(control.lastSentTarget == 204)
        await link.advance(by: .seconds(1))
        hub.setTarget(200)   // Easier
        #expect(link.sent(to: controlPoint).last == "05 c8 00")
        reply("80 05 01")
        hub.setTarget(300)   // a workout's next step
        #expect(link.sent(to: controlPoint).last == "05 2c 01", "at once")
        // Three more before the bike has answered: only the last is sent.
        hub.setTarget(320)
        hub.setTarget(340)
        hub.setTarget(360)
        reply("80 05 01")
        #expect(link.sent(to: controlPoint).suffix(2) == ["05 2c 01", "05 68 01"])
        reply("80 05 01")
        #expect(control.lastSentTarget == 360 && hub.targetWatts == 360)
    }

    /// In ERG the Atom's shifter moves its target 5 W a press and says so (FTMS status `08`): that's handed to the ride,
    /// but the bike repeating a target Bikar just sent isn't.
    @Test func inERGTheBikesOwnTargetChangeIsHandedOnButNotItsEcho() async {
        connect(inGear: 8)
        erg(200)
        hub.setTarget(230)
        rig.trainer("08 e4 00", on: StandardGATT.machineStatus)   // 228: the bike taking 230, before it has replied
        reply("80 05 01")
        rig.trainer("08 e6 00", on: StandardGATT.machineStatus)   // 230
        #expect(rig.heard.targets.isEmpty, "echoes of Bikar's own target")
        await link.advance(by: .seconds(5))
        rig.trainer("08 eb 00", on: StandardGATT.machineStatus)   // 235: its shifter, +5 W
        #expect(rig.heard.targets == [235])
    }

    // MARK: Switching

    /// ERG → GEARS: the bike lets go of the target (an FTMS reset in the log), then about a second later takes the gear
    /// on show (`03 b5 <gear>`); the gear buttons and the shifter work as above.
    @Test func ergToGearsLetsGoOfTheTargetThenTakesTheGear() async {
        connect(inGear: 8)
        erg(200)
        let before = link.writes.count
        hub.rideOwnGears(gear: 8)
        #expect(link.writes.dropFirst(before).map(\.description) == ["01 → \(controlPoint)"], "the reset at once")
        #expect(control.control == .none && !hub.ergReady && hub.targetWatts == nil)
        reply("80 01 01")
        await link.advance(by: .milliseconds(699))
        #expect(link.writes.count == before + 1, "the gear waits for the reset")
        await link.advance(by: .milliseconds(1))
        #expect(link.writes.dropFirst(before).map(\.description) == ["01 → \(controlPoint)", "43 03 b5 08 → \(toBike)"])
        bike(gearReport(8, seq: 0x10))

        // The buttons and the shifter, as in GEARS from the start.
        hub.setBikeGear(9)
        #expect(link.sent(to: toBike).last == "44 03 b5 09")
        bike(gearReport(9, seq: 0x11))
        bike(gearReport(10, shifter: true, seq: 0x12))
        #expect(hub.bikeGear == 10 && rig.heard.gears.last?.fromShifter == true)
        #expect(link.sent(to: toBike).count == 4, "nothing written back for the shifter")

        // The ride keeps sending GEARS every tick: nothing more goes to the bike.
        for _ in 0..<20 { hub.rideOwnGears(gear: 10) }
        await link.advance(by: .seconds(3))
        #expect(link.sent(to: toBike).count == 4)
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00", "01"], "no target in GEARS")
    }

    /// GEARS → ERG → GEARS → ERG, a few times mid-ride: each change is felt, and nothing sticks. Each ERG asks for the
    /// control and sends its target; each GEARS hands the control back and sends its gear; and the ride ends where it
    /// was last put.
    @Test func switchingBetweenGearsAndERGAFewTimesNothingSticks() async {
        connect(inGear: 8)
        for (i, watts) in [200, 250, 180].enumerated() {
            erg(watts)
            #expect(control.control == .granted && control.lastSentTarget == watts && hub.targetWatts == watts)
            hub.rideOwnGears(gear: 8 + i)
            reply("80 01 01")
            await link.advance(by: .seconds(1))
            #expect(control.control == .none && control.lastSentTarget == nil && !hub.ergReady && hub.onOwnGears)
            #expect(link.sent(to: toBike).last == gearWrite(0x43 + i, 8 + i))
        }
        erg(220)
        #expect(link.sent(to: controlPoint) == [
            "00", "07", "05 c8 00", "01",
            "00", "07", "05 fa 00", "01",
            "00", "07", "05 b4 00", "01",
            "00", "07", "05 dc 00",
        ])
        #expect(link.sent(to: toBike) == ["41 03 c1 0f 00", "42 03 39 03 01 00", "43 03 b5 08", "44 03 b5 09", "45 03 b5 0a"])
        await link.advance(by: .seconds(5))
        #expect(control.control == .granted && control.lastSentTarget == 220 && hub.ergReady && !hub.onOwnGears)
        #expect(link.writes.count == 20, "nothing late")
        #expect(!hub.ble.log.contains { $0.contains("No reply") })
    }

    /// GEARS and straight back to ERG inside the 700 ms pause: the gear waiting for the reset is dropped, so nothing
    /// lands after ERG's target (the Wattbike app never sends a gear after one).
    @Test func gearsThenStraightBackToERGSendsNoLateGear() async {
        connect(inGear: 8)
        erg(200)
        hub.rideOwnGears(gear: 8)
        reply("80 01 01")
        await link.advance(by: .milliseconds(200))
        erg(200)
        #expect(hub.ergReady && control.lastSentTarget == 200)
        await link.advance(by: .seconds(1))
        #expect(link.sent(to: toBike) == ["41 03 c1 0f 00", "42 03 39 03 01 00"], "no gear once ERG is back")
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00", "01", "00", "07", "05 c8 00"])
        #expect(link.clock.waiting == 0, "nothing left waiting")

        // And GEARS again: the reset, then its gear.
        hub.rideOwnGears(gear: 9)
        reply("80 01 01")
        await link.advance(by: .milliseconds(700))
        #expect(link.sent(to: toBike).last == "43 03 b5 09")
    }

    /// The bike dropping inside the 700 ms pause: the gear waiting for the reset doesn't land on the next connection
    /// (the bike says its gear after the set-up, and the ride follows it).
    @Test func aDropInsideTheResetsPauseSendsNoGearAfterTheReconnect() async {
        connect(inGear: 8)
        erg(200)
        hub.rideOwnGears(gear: 8)
        await link.advance(by: .milliseconds(200))
        control.reset()
        await link.advance(by: .milliseconds(100))
        control.connectAtom()
        await link.advance(by: .seconds(1))
        #expect(link.sent(to: toBike) == ["41 03 c1 0f 00", "42 03 39 03 01 00", "43 03 c1 0f 00", "44 03 39 03 01 00"])
        bike(gearReport(8, seq: 0x20))
        #expect(hub.bikeGear == 8 && control.control == .none)
    }

    // MARK: Reconnecting

    /// Turned off mid-ride and back on, the bike reconnects by itself, and the ride carries on in the mode it was in
    /// (in ERG it asks for the control again). The drop is what `BLEManager` does when the bike goes
    /// (`TrainerControl.reset`); the reconnect is the bike found again.
    @Test func aDropInERGReconnectsAndAsksForTheControlAgain() async {
        connect(inGear: 8)
        erg(200)
        hub.setTarget(230)   // a target on its way when the bike goes
        control.reset()
        #expect(!hub.ergReady && hub.hasOwnGears, "its gears stay on offer while it's away; ERG is what the ride is in")
        let before = link.writes.count
        for _ in 0..<5 {
            await link.advance(by: .seconds(1))
            hub.setTarget(230)   // the ride carries on asking
        }
        #expect(link.writes.count == before, "nothing goes anywhere while the bike's away")
        #expect(!hub.ble.log.contains { $0.contains("No reply") }, "the reply that never came is forgotten")

        control.connectAtom()
        #expect(link.sent(to: toBike).suffix(2) == ["43 03 c1 0f 00", "44 03 39 03 01 00"])
        #expect(link.sent(to: controlPoint).last == "00", "in ERG the control is asked for again, at connect")
        reply("80 00 01")
        #expect(hub.ble.log.filter { $0.hasSuffix(" ERG control granted") }.count == 2)
        reply("80 07 01")
        #expect(link.sent(to: controlPoint).last == "05 e6 00", "and the target held again")
        reply("80 05 01")
        bike(gearReport(8, seq: 0x21))
        #expect(hub.ergReady && control.lastSentTarget == 230 && !hub.onOwnGears)
        #expect(link.sent(to: toBike).count == 4, "in ERG the bike's gear report changes nothing on the bike")
    }

    /// In GEARS the ride follows the gear the bike reports after the set-up. While the bike is away its gears stay on
    /// offer (`hasOwnGears`, so `gearsAvailable`), so the ride stays in GEARS (`RideCore.canUseGears`) and carries on
    /// sending GEARS, which asks nothing of the bike: no ERG target to take the FTMS control on the reconnect. It comes
    /// back in its own gears, and the gear it reports is the ride's. (If the hub offered no gears while it's away, the
    /// ride would fall back to ERG, and that target would take the FTMS control at the reconnect.)
    @Test func aDropInGearsReconnectsInGearsAndFollowsTheBikesGear() async {
        connect(inGear: 8)
        hub.rideOwnGears(gear: 8)
        await settle()
        bike(gearReport(10, shifter: true, seq: 0x0d))
        control.reset()
        #expect(hub.hasOwnGears && hub.gearsAvailable, "while it's away its gears are still the ride's")
        for _ in 0..<5 {
            for _ in 0..<10 { hub.rideOwnGears(gear: 10) }   // the ride's ticks, in GEARS
            await link.advance(by: .seconds(1))
        }
        hub.setBikeGear(11)   // a tap while it's away: nowhere to go
        #expect(link.writes.count == 3, "nothing goes anywhere while the bike's away")
        control.connectAtom()
        #expect(link.sent(to: controlPoint).isEmpty, "no FTMS control at connect: GEARS stays the bike's own")
        #expect(link.sent(to: toBike) == ["41 03 c1 0f 00", "42 03 39 03 01 00", "43 03 b5 08", "44 03 c1 0f 00", "45 03 39 03 01 00"])
        bike(gearReport(10, seq: 0x20))
        #expect(hub.bikeGear == 10 && rig.heard.gears.last?.gear == 10)
        #expect(hub.hasOwnGears && hub.gearsAvailable && hub.onOwnGears)
        for _ in 0..<10 { hub.rideOwnGears(gear: 10) }
        await link.advance(by: .seconds(2))
        #expect(link.sent(to: toBike).count == 5 && link.sent(to: controlPoint).isEmpty, "nothing to put right")
        #expect(control.control == .none)
    }

    /// The rider picks ERG while the bike is away, then GEARS again as it comes back, before it has answered the
    /// request for the control that ERG asked for at the reconnect: the grant is handed straight back (a reset, no
    /// start), and the gear sent again once the reset has gone through, as any switch to GEARS. (Kept, the grant would
    /// hold the FTMS control in GEARS, and send `07`.)
    @Test func ergChosenWhileAwayThenGearsAgainComesBackWithoutTheFTMSControl() async {
        connect(inGear: 8)
        hub.rideOwnGears(gear: 8)
        await settle()
        control.reset()
        hub.setTarget(180)   // ERG, chosen while the bike is away
        let before = link.sent(to: controlPoint).count
        control.connectAtom()
        #expect(Array(link.sent(to: controlPoint).dropFirst(before)) == ["00"], "ERG asks for the control at connect")
        bike(gearReport(8, seq: 0x20))
        hub.rideOwnGears(gear: 8)   // GEARS again, before the bike has answered
        await settle()
        #expect(link.sent(to: toBike).last == "46 03 b5 08")
        reply("80 00 01")
        #expect(Array(link.sent(to: controlPoint).dropFirst(before)) == ["00", "01"], "handed straight back, no start")
        #expect(control.control == .none && !hub.ergReady)
        #expect(!rig.logged("ERG control granted") && rig.logged("Control granted after the switch to GEARS: handed back"))
        reply("80 01 01")
        await link.advance(by: .milliseconds(700))
        #expect(link.sent(to: toBike).last == "47 03 b5 08", "the gear again once the reset has gone through")
        await link.advance(by: .seconds(3))
        #expect(Array(link.sent(to: controlPoint).dropFirst(before)) == ["00", "01"])
        #expect(control.control == .none && hub.onOwnGears && hub.bikeGear == 8)
    }

    /// Forgetting the bike, or choosing another, takes its gears with it: a trainer with no gears of its own connected
    /// next is asked for the control at connect and keeps it, whatever the ride was on before.
    @Test func forgettingTheAtomTakesItsGearsWithIt() {
        connect(inGear: 8)
        hub.rideOwnGears(gear: 8)
        control.reset(forgetting: true)
        #expect(!hub.hasOwnGears && !hub.gearsAvailable)
        control.connectFTMSTrainer()
        reply("80 00 01")
        #expect(link.sent(to: controlPoint) == ["00", "07"])
        #expect(hub.ergReady && !hub.hasOwnGears && rig.logged("ERG control granted"))
    }

    /// A drop in GEARS and then another trainer found in its place (no driver): the gears don't carry over, and it's
    /// asked for the control at connect as any such trainer is.
    @Test func aDifferentTrainerAfterADropHasNoGearsOfItsOwn() {
        connect(inGear: 8)
        hub.rideOwnGears(gear: 8)
        control.reset()
        #expect(hub.hasOwnGears)
        control.connectFTMSTrainer()
        #expect(!hub.hasOwnGears)
        #expect(link.sent(to: controlPoint) == ["00"])
        reply("80 00 01")
        #expect(link.sent(to: controlPoint) == ["00", "07"] && hub.ergReady)
    }
}

/// The FTMS control on the Atom, without the hub: the control and GEARS crossing on the way.
@MainActor
struct WattbikeAtomControlTests {
    let link = FakeTrainerLink()
    let control: TrainerControl
    init() { control = TrainerControl(link: link) }

    /// GEARS while the request for the control is on its way: the grant that answers it is let go as a switch to GEARS
    /// does (a reset, no start), and the gear sent again once the reset has gone through. (Kept, it would hold the
    /// control in GEARS, and send `07`, start.)
    @Test func gearsChosenWhileTheControlIsBeingAskedForDoesNotKeepIt() async {
        let cp = StandardGATT.controlPoint
        control.connectAtom()
        control.setTargetPower(200)   // ERG: the control asked for
        #expect(link.sent(to: cp) == ["00"])
        control.rideOwnGears(gear: 8)   // GEARS before the bike has answered
        await settle()
        #expect(link.sent(to: WattbikeAtom.toBike).last == "43 03 b5 08")
        control.received(bytes("80 00 01"), from: cp)   // the bike grants it now
        #expect(control.control == .none)
        #expect(link.sent(to: cp) == ["00", "01"], "a late grant handed straight back, no start")
        control.setOwnGear(9)   // a tap meanwhile
        control.received(bytes("80 01 01"), from: cp)
        await link.advance(by: .milliseconds(699))
        #expect(link.sent(to: WattbikeAtom.toBike).last == "44 03 b5 09")
        await link.advance(by: .milliseconds(1))
        #expect(link.sent(to: WattbikeAtom.toBike).last == "45 03 b5 09", "the gear once the reset has gone through")
        await link.advance(by: .seconds(5))
        #expect(link.sent(to: cp) == ["00", "01"] && control.control == .none)
    }

    /// GEARS while the request is still queued behind another command: it's withdrawn, never sent.
    @Test func gearsWithdrawARequestNotYetSent() async {
        let cp = StandardGATT.controlPoint
        control.connectAtom()
        control.setTargetPower(200)
        control.received(bytes("80 00 01"), from: cp)
        control.received(bytes("80 07 01"), from: cp)
        control.received(bytes("80 05 01"), from: cp)
        control.rideOwnGears(gear: 8)   // the reset sent
        control.setTargetPower(210)     // ERG: a request queued behind it
        control.rideOwnGears(gear: 8)   // and GEARS again before the reset is answered
        #expect(control.control == .none)
        control.received(bytes("80 01 01"), from: cp)
        await link.advance(by: .seconds(5))
        #expect(link.sent(to: cp) == ["00", "07", "05 c8 00", "01"], "no request, no target")
        #expect(link.sent(to: WattbikeAtom.toBike).last == "43 03 b5 08", "the one gear, once")
        #expect(link.sent(to: WattbikeAtom.toBike).count == 3)
    }

    /// GEARS while a request for the control goes unanswered: it isn't asked for again.
    @Test func anUnansweredRequestIsNotAskedAgainInGears() async {
        let cp = StandardGATT.controlPoint
        control.connectAtom()
        control.setTargetPower(200)
        control.rideOwnGears(gear: 8)
        await link.advance(by: .seconds(10))
        #expect(link.sent(to: cp) == ["00"])
        #expect(control.control == .none)
    }

    /// GEARS, then straight back to ERG before the bike has answered the reset: the control asked for is queued behind
    /// the reset, and the reset's answer mustn't mark the control as none while it's asked for. (Marked none, the
    /// ride's next target would ask for the control a second time, and the bike would get `00 00 07 07`.)
    @Test func aResetsAnswerLeavesARequestQueuedBehindItAlone() {
        let cp = StandardGATT.controlPoint
        func reply(_ hex: String) { control.received(bytes(hex), from: cp) }
        control.connectAtom()
        control.setTargetPower(200)
        reply("80 00 01")
        reply("80 07 01")
        reply("80 05 01")
        control.rideOwnGears(gear: 8)   // GEARS: the reset sent
        control.setTargetPower(210)     // and straight back to ERG: the request queued behind it
        #expect(control.control == .requesting)
        reply("80 01 01")               // the reset answered
        #expect(control.control == .requesting, "still asking")
        #expect(link.sent(to: cp).last == "00")
        control.setTargetPower(220)     // the ride's next target while the bike hasn't answered
        reply("80 00 01")
        reply("80 07 01")
        reply("80 05 01")
        #expect(link.sent(to: cp) == ["00", "07", "05 c8 00", "01", "00", "07", "05 dc 00"])
        #expect(control.control == .granted && control.lastSentTarget == 220)
    }
}
