import Foundation
import Testing
import BikarCore
@testable import BikarTrainers

/// The Wattbike Atom's driver, byte for byte, on a fake link. The bike's messages are from Bluetooth traces of the
/// Wattbike app (PacketLogger): the app shifting 8 → 11 → 8 on screen, then the bike's shifter doing the same, with the
/// bike's display ending on gear 8. Every message is `seq 03 type data`, each side counting its own seq.
@MainActor
struct WattbikeAtomTests {
    let link = FakeTrainerLink()
    let control: TrainerControl
    let toBike = WattbikeAtom.toBike, fromBike = WattbikeAtom.fromBike, controlPoint = StandardGATT.controlPoint

    init() { control = TrainerControl(link: link) }

    /// The Atom connecting, as `BLEManager` tells the control what it finds (`TrainerControl.connectAtom`).
    private func connect() { control.connectAtom() }

    /// The bike says something on its channel.
    private func bike(_ hex: String) { control.received(bytes(hex), from: fromBike) }

    /// The bike answers the control point (`80 op result`).
    private func reply(_ hex: String) { control.received(bytes(hex), from: controlPoint) }

    /// Every message type Bikar has written to the bike's channel (the byte after `seq 03`).
    private var typesSent: [UInt8] { link.writes.filter { $0.to == toBike }.compactMap { $0.bytes.count > 2 ? $0.bytes[2] : nil } }

    // MARK: Connecting

    @Test func connectingSendsTheSetUpAndNoFTMS() {
        connect()
        // C1 0F 00, then 39 03 01 00, written with a response, Bikar's seq starting at 0x41.
        #expect(link.writes == [
            .init(bytes: bytes("41 03 c1 0f 00"), to: toBike, withResponse: true),
            .init(bytes: bytes("42 03 39 03 01 00"), to: toBike, withResponse: true),
        ])
        #expect(link.sent(to: controlPoint).isEmpty, "no FTMS control request at connect on an Atom")
        #expect(control.control == .none)
        #expect(control.hasOwnGears)
        #expect(control.driverNotifies(fromBike) && !control.driverNotifies(toBike))
        #expect(!typesSent.contains(0xEB), "Bikar doesn't ask the gear count")
    }

    @Test func afterTheSetUpTheBikeSaysWhichGearItsIn() {
        connect()
        bike("0c 03 b6 08 01 00 00 00")
        #expect(link.events == [.gear(8, fromShifter: false)])
    }

    @Test func aTrainerWithNoDriverIsAskedForControlAtConnect() {
        control.servicesFound([StandardGATT.ftms])
        for c in [StandardGATT.indoorBikeData, controlPoint, StandardGATT.machineStatus] { control.found(c) }
        control.serviceFound(StandardGATT.ftms)
        control.controlPointNotifying()
        #expect(control.driver == nil && !control.hasOwnGears)
        #expect(link.writes == [.init(bytes: bytes("00"), to: controlPoint, withResponse: true)])
        #expect(control.control == .requesting)
    }

    @Test func withoutItsSetUpCharacteristicTheAtomHasNoGearsToSet() {
        control.servicesFound([StandardGATT.ftms, WattbikeAtom.service])
        control.found(fromBike)
        control.setOwnGear(8)
        #expect(!control.hasOwnGears)
        #expect(link.writes.isEmpty)
    }

    // MARK: Gears

    @Test func settingTheGearIsB5WithBikarsOwnSequence() {
        connect()
        control.setOwnGear(9)
        control.setOwnGear(10)
        #expect(link.sent(to: toBike).suffix(2) == ["43 03 b5 09", "44 03 b5 0a"])
        #expect(link.writes.allSatisfy { $0.withResponse })
    }

    @Test func theSequenceWrapsAndRunsOnAcrossReconnects() {
        connect()
        control.setOwnGear(9)
        control.reset()
        control.setOwnGear(10)
        #expect(link.sent(to: toBike).count == 3, "nothing written while the bike's away")
        connect()
        #expect(link.sent(to: toBike).suffix(2) == ["44 03 c1 0f 00", "45 03 39 03 01 00"])
        for _ in 0..<(0xFF - 0x45) { control.setOwnGear(11) }
        #expect(link.sent(to: toBike).last == "ff 03 b5 0b")
        control.setOwnGear(12)
        #expect(link.sent(to: toBike).last == "00 03 b5 0c")
    }

    @Test func b6AcksBikarsGearAndAnnouncesTheShifter() {
        connect()
        control.setOwnGear(9)
        bike("e4 03 b6 09 01 00 00 00")   // the bike confirming Bikar's 9
        bike("0b 03 b6 0a 00 00 00 00")   // its shifter, up to 10
        bike("0c 03 b6 09 00 00 00 00")   // and down to 9
        #expect(link.events == [.gear(9, fromShifter: false), .gear(10, fromShifter: true), .gear(9, fromShifter: true)])
    }

    @Test func gearsOneToTwentyTwoAsTheDisplayNumbersThem() {
        connect()
        bike("10 03 b6 01 00 00 00 00")
        bike("11 03 b6 16 00 00 00 00")
        #expect(link.events == [.gear(1, fromShifter: true), .gear(22, fromShifter: true)])
        #expect(WattbikeAtom.gearOffset == 0)
        // EB is answered 0x16: 22 gears, Bikar's own count, so the numbers pass straight through.
        #expect(VirtualGears.count == 0x16)
        control.setOwnGear(22)
        #expect(link.sent(to: toBike).last == "43 03 b5 16")
    }

    @Test func theResistanceLevelIsNotAShift() {
        connect()
        bike("ef 03 ba 02 3c 00 01 00")
        bike("f0 03 ba 02 6b 00 01 00")
        #expect(link.events.isEmpty, "BA 02 n is the bike's resistance level, never shifter presses")
        #expect(link.lines.contains("Wattbike resistance level 60") && link.lines.contains("Wattbike resistance level 107"))
        #expect(link.writes.count == 2, "only the set-up")
    }

    @Test func pedalForceAndShifterDetailsAreIgnored() {
        connect()
        for m in ["f2 03 a1 00 c7 c7 00 00 00 00 3a 00", "f3 03 9e 00 10 00", "f4 03 9f 00 10 00",
                  "f5 03 cb 01 02 03 04 05 06", "f6 03 ce 01 31 32 33", "f7 03 eb 16", "ed 03 c1 04 00 00 00 00"] {
            bike(m)
        }
        #expect(link.events.isEmpty)
        #expect(link.writes.count == 2)
    }

    // MARK: GEARS and ERG

    @Test func ergTakesTheFTMSControlOnlyThen() {
        connect()
        #expect(link.sent(to: controlPoint).isEmpty)
        control.setTargetPower(200)
        #expect(link.sent(to: controlPoint) == ["00"])
        reply("80 00 01")
        #expect(control.control == .granted)
        reply("80 07 01")
        #expect(link.sent(to: controlPoint) == ["00", "07", "05 c8 00"])
    }

    @Test func enteringGearsHandsTheControlBackThenSendsOnlyTheGear() async {
        connect()
        control.setTargetPower(200)
        reply("80 00 01")
        reply("80 07 01")
        reply("80 05 01")
        #expect(control.lastSentTarget == 200)
        let before = link.writes.count
        control.rideOwnGears(gear: 8)
        // The FTMS reset at once; the gear 700 ms later, once the bike has taken the reset.
        #expect(link.writes.dropFirst(before).map(\.description) == ["01 → \(controlPoint)"])
        #expect(control.control == .none && control.lastSentTarget == nil)
        await link.advance(by: .milliseconds(699))
        #expect(link.sent(to: toBike).count == 2, "not yet")
        await link.advance(by: .milliseconds(1))
        #expect(link.writes.dropFirst(before).map { hexBytes($0.bytes) } == ["01", "43 03 b5 08"])
        #expect(!typesSent.contains(0xB7) && !typesSent.contains(0xB9), "never B7 or B9")
        #expect(!link.sent(to: controlPoint).dropFirst(3).contains { $0.hasPrefix("05") }, "no target power in GEARS")
    }

    /// A tap in the 700 ms after the reset goes at once, and the delayed gear is the one wanted by then. An older gear
    /// landing after the tap would move the bike back (and its ack would take the app's gear back too).
    @Test func aTapWhileEnteringGearsIsNotUndone() async {
        connect()
        control.setTargetPower(200)
        reply("80 00 01")
        reply("80 07 01")
        reply("80 05 01")
        control.rideOwnGears(gear: 8)
        control.setOwnGear(9)
        #expect(link.sent(to: toBike).last == "43 03 b5 09", "the tap goes at once")
        await link.advance(by: .milliseconds(700))
        #expect(link.sent(to: toBike).count == 4)
        #expect(link.sent(to: toBike).last == "44 03 b5 09", "the delayed gear is the tapped one, not 8")
        #expect(!link.sent(to: toBike).contains { $0.hasSuffix("b5 08") })
    }

    @Test func enteringGearsWithoutTheControlSendsJustTheGear() async {
        connect()
        control.rideOwnGears(gear: 12)
        await settle()
        #expect(link.sent(to: toBike).count == 3, "no reset to wait for: the gear goes as soon as the task runs")
        #expect(link.clock.waiting == 0)
        #expect(link.sent(to: toBike).last == "43 03 b5 0c")
        #expect(link.sent(to: controlPoint).isEmpty)
    }

    @Test func aTargetBeforeAReconnectAsksForControlAgainAtConnect() {
        connect()
        control.setTargetPower(200)
        reply("80 00 01")
        control.reset()
        connect()
        // The target is still wanted (ERG mid-ride), so the control is asked for at connect even on an Atom.
        #expect(link.sent(to: controlPoint).suffix(1) == ["00"])
        #expect(control.control == .requesting)
    }

    // MARK: Scanning

    @Test func theAtomIsATrainerByName() {
        #expect(TrainerDrivers.isTrainerName("WattbikeAtom 12345"))
        #expect(TrainerDrivers.isTrainerName("Wattbike Atom"))
        #expect(!TrainerDrivers.isTrainerName("Polar Verity Sense"))
        #expect(!TrainerDrivers.isTrainerName(nil))
    }

    @Test func theDriverGoesOnlyToATrainerWithItsService() {
        #expect(TrainerDrivers.driver(forServices: [StandardGATT.ftms, StandardGATT.cyclingPower]) == nil)
        #expect(TrainerDrivers.driver(forServices: [StandardGATT.ftms, WattbikeAtom.service]) == WattbikeAtom.self)
    }

    /// The AtomShifter is never listed or connected to (connecting would take it from the bike): its name has "atom" in
    /// it, which on its own would make Bike & sensors list it as a smart trainer a rider could tap.
    @Test func theShifterIsNeverATrainer() {
        #expect(!TrainerDrivers.isTrainerName("AtomShifter87654321"))
        #expect(TrainerDrivers.isNeverConnect("AtomShifter87654321"))
        #expect(!TrainerDrivers.isNeverConnect("WattbikeAtom12345678"))
        #expect(TrainerDrivers.isTrainerName("WattbikeAtom12345678"))
    }

    // MARK: The messages themselves

    @Test func aShiftOnTheBikesShifterIsAGearReport() {
        let r = WattbikeAtom.gearReport(bytes("0b 03 b6 09 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00"))
        #expect(r == .init(gear: 9, fromShifter: true))
        #expect(WattbikeAtom.gearReport(bytes("83 03 b6 08 00 00 00 00"))?.gear == 8, "the display read 8")
    }

    @Test func confirmingAGearTheAppSetIsNotTheShifter() {
        #expect(WattbikeAtom.gearReport(bytes("e4 03 b6 09 01 00 00 00")) == .init(gear: 9, fromShifter: false))
    }

    @Test func pedalDataAndOtherMessagesAreNotGears() {
        #expect(WattbikeAtom.gearReport(bytes("f2 03 a1 00 c7 c7 00 00 00 00 3a 00")) == nil)
        #expect(WattbikeAtom.gearReport(bytes("ed 03 c1 04 00 00 00 00")) == nil)
        #expect(WattbikeAtom.gearReport(bytes("ef 03 ba 01 64 00 01 00")) == nil)
        #expect(WattbikeAtom.gearReport(bytes("0b 03 b6")) == nil, "too short")
    }

    @Test func settingAGearIsWhatTheWattbikeAppSends() {
        // The app's own write: 14 03 b5 08 (sequence 0x14, gear 8).
        #expect(WattbikeAtom.setGear(8, seq: 0x14) == bytes("14 03 b5 08"))
    }
}
