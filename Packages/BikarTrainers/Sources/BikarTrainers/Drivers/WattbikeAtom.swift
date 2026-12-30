import Foundation

/// The Wattbike Atom: a smart bike with 22 gears of its own and a shifter on the bars.
///
/// It speaks FTMS like any trainer (power, cadence, ERG), and its gears on a channel of its own, as Wattbike's app uses
/// it (read from Bluetooth traces of that app, with PacketLogger, and checked on the bike):
/// - It advertises as "WattbikeAtom…". Its shifter, a separate Bluetooth device, advertises as "AtomShifter…": Bikar
///   never connects to it (its presses are behind a handshake, and connecting takes it from the bike). The gear comes
///   from the bike instead.
/// - The channel is the service `service`: the bike's messages come on `fromBike` (notify), the app's go on `toBike`
///   (written with a response). Every message is a sequence number (each side counts its own), 0x03, a type, and its
///   data.
/// - Gears: the app sets one with `seq 03 B5 <gear>`, which the bike acknowledges `seq 03 B6 <gear> 01`; a press of its
///   shifter is announced `seq 03 B6 <gear> 00`. Gears 1 … 22, as its display numbers them (`EB` is answered 0x16 = 22,
///   the same as `VirtualGears.count`; Bikar doesn't ask). Gears 1–3 feel much the same on the bike, in the Wattbike app
///   too (seen in the traces): that's the bike, not Bikar.
/// - `seq 03 BA 02 <level>` is the bike's resistance level, not its shifter (it moves with the ERG target, and as the bike
///   holds it): taken for shifter presses, it gives a bogus +9 gears. A1, 9E and 9F are pedal-force data; CB and CE
///   carry the paired shifter's address and serial. None of them is used.
/// - GEARS on the Atom is the bike's own gear mode (`B5`), never FTMS ERG: any FTMS Set Target Power puts the bike in
///   ERG, where its gears do nothing and it sends no B6 reports. So Bikar takes the standard control only when ERG needs
///   it (not at connect), and hands it back (an FTMS reset) on the way into GEARS.
///
/// Debug launch arguments: `-bikar-blelog` (everything the bike says, `[ble]` lines), `-bikar-blelog-shifter` (with
/// `-bikar-blelog`, also connect to a shifter to log it: this takes it from the bike), `-bikar-wb-nosetup` (leave the
/// bike as it is at connect, for comparing), `-bikar-wb-sim` (GEARS on the Atom in FTMS simulation mode, the road's
/// gradient, instead of its own gear mode: `TrainerHub.ownGearsBySimulation`).
///
/// Known issues: the direction of a target change the bike reports (FTMS "target power changed", from its shifter in
/// ERG) is judged against the ride's ERG watts rather than the target actually sent (`RideEngine.adoptBikeTarget`,
/// `TrainerControl.handleStatus`). In ERG a ±5 W shifter nudge also updates, through its B6 report, the gear that GEARS
/// starts from; that's right, as it's the bike's real gear.
@MainActor
public final class WattbikeAtom: TrainerDriver {
    public static let name = "Wattbike Atom"
    /// Listed as a trainer in Bike & sensors by name: its advert doesn't always carry FTMS.
    public static let advertisedNames = ["wattbike", "atom"]
    /// The Atom's Bluetooth shifter ("AtomShifter…") pairs to the bike, and answers one device at a time: connecting
    /// to it takes it from the bike. Its presses come from the bike instead (`B6 g 00`).
    public static let neverConnect = ["atomshifter"]
    public static let service = BluetoothUUID("B4CC1223-BC02-4CAE-ADB9-1217AD2860D1")
    /// The bike's messages.
    public static let fromBike = BluetoothUUID("B4CC1224-BC02-4CAE-ADB9-1217AD2860D1")
    /// The app's messages, written with a response.
    public static let toBike = BluetoothUUID("B4CC1225-BC02-4CAE-ADB9-1217AD2860D1")
    public static let notifies = [fromBike]
    /// A Wattbike rides its own gears until a power target is wanted, as its own app leaves it (that app never takes the
    /// standard control): taken at connect, it makes the bike's gears misbehave (one shift sweeps the whole range).
    public static let takesFTMSControlAtConnect = false

    /// A Wattbike numbers its gears as Bikar does, 1 … 22 (its display on 8 sent 08). Bikar's gear = the bike's + this.
    public static let gearOffset = 0

    // MARK: Messages

    /// The gear the bike reports (its own numbering), and whether it was the bike's shifter.
    public struct GearReport: Equatable, Sendable {
        public let gear: Int
        public let fromShifter: Bool
        public init(gear: Int, fromShifter: Bool) { self.gear = gear; self.fromShifter = fromShifter }
    }

    /// A gear report in a message from the bike, if it is one.
    public static func gearReport(_ d: Data) -> GearReport? {
        let b = [UInt8](d)
        guard b.count >= 5, b[1] == 0x03, b[2] == 0xB6 else { return nil }
        return GearReport(gear: Int(b[3]), fromShifter: b[4] == 0x00)
    }

    /// Setting the gear (the bike's numbering).
    public static func setGear(_ gear: Int, seq: UInt8) -> Data { Data([seq, 0x03, 0xB5, UInt8(clamping: gear)]) }

    /// The bike's resistance level, `seq 03 BA 02 <level>` (not the shifter: it moves with the ERG target and as the bike
    /// holds it). Logged only.
    public static func resistanceLevel(_ d: Data) -> Int? {
        let b = [UInt8](d)
        guard b.count >= 5, b[1] == 0x03, b[2] == 0xBA, b[3] == 0x02 else { return nil }
        return Int(b[4])
    }
    /// Riding the bike's own gears, as the Wattbike app's gears mode does: nothing but the gear (`setGear`), never the
    /// standard (FTMS) control, whose power target is what puts the bike in ERG. (`B7 00 00 00 00` and `B9 01 64 00`,
    /// sent at the start of an ERG workout in the app, aren't part of it: with them the bike seemed to change gear by
    /// itself, in a trace of the app's gears mode.)
    static let ownGears: [[UInt8]] = []

    /// At connect: `C1 0F 00` (acknowledged; its meaning isn't known) and `39 03 01 00`, after which the bike reports
    /// the gear it's in (`B6 g 01`), so a ride starts in the bike's gear rather than moving it.
    static let setup: [[UInt8]] = [[0x03, 0xC1, 0x0F, 0x00], [0x03, 0x39, 0x03, 0x01, 0x00]]

    /// `-bikar-wb-nosetup`: leave a Wattbike as it is (for comparing).
    private static let noSetup = ProcessInfo.processInfo.arguments.contains("-bikar-wb-nosetup")

    // MARK: The driver

    private let link: any TrainerLink
    /// The bike's channel for the app's messages has been found (`toBike`).
    private var canWrite = false
    /// The app's sequence number, counted on from one connection to the next.
    private var seq: UInt8 = 0x40
    /// The gear last asked for. Entering GEARS sends it after the FTMS reset has gone through (700 ms), so a tap in
    /// that time isn't undone by the older gear landing after it.
    private var wantedGear: Int?
    /// GEARS on its way in: the gear waiting for the FTMS reset to go through. Cancelled if ERG is wanted again first,
    /// or the bike goes, so it never lands after a power target or on the next connection.
    private var enteringGears: Task<Void, Never>?

    public init(link: any TrainerLink) { self.link = link }

    /// Whether the bike is a Wattbike that takes its gears from the app.
    public var hasOwnGears: Bool { canWrite }

    public func found(_ characteristic: BluetoothUUID) {
        guard characteristic == Self.toBike else { return }
        canWrite = true
        // Without the Wattbike app's set-up the bike keeps its shifter's presses to itself (seen on the bike).
        if !Self.noSetup { for m in Self.setup { write(m) } }
    }

    public func received(_ data: Data, from characteristic: BluetoothUUID) {
        guard characteristic == Self.fromBike else { return }
        if let g = Self.gearReport(data) {
            link.log("Wattbike gear \(g.gear) \(g.fromShifter ? "from its shifter" : "confirmed")")
            link.report(.gear(g.gear + Self.gearOffset, fromShifter: g.fromShifter))
        } else if let level = Self.resistanceLevel(data) {
            // The bike's resistance level, not the shifter: in ERG it moves as the bike holds the watts (60 → 107 when
            // the target went to 185 W, then ±5 as the cadence varied). Logged only; the gear comes from `B6` reports.
            link.log("Wattbike resistance level \(level)")
        }
    }

    public func disconnected() {
        canWrite = false
        leaveOwnGears()
    }

    /// Sets a Wattbike's own gear, as its app does.
    public func setGear(_ gear: Int) {
        wantedGear = gear
        write(Array(Self.setGear(gear - Self.gearOffset, seq: 0).dropFirst()))
    }

    /// A Wattbike rides its own gears from here, as its app rides them (`ownGears`): Bikar has stopped sending power
    /// targets and handed back the standard control (`TrainerControl.rideOwnGears`): the Wattbike app never takes it,
    /// and holding it keeps the bike on its last ERG target (gear 1 doesn't feel like gear 1).
    public func rideOwnGears(gear: Int, afterFTMSReset: Bool) {
        wantedGear = gear
        // The gear mode after the reset has gone through, so the reset can't undo it; and the gear wanted by then, which a
        // tap in the meantime may have changed (it went at once, and the older one must not land after it).
        enteringGears?.cancel()
        enteringGears = Task { @MainActor in
            if afterFTMSReset { try? await link.sleep(for: .milliseconds(700)) }
            guard !Task.isCancelled else { return }
            for m in Self.ownGears { write(m) }
            setGear(wantedGear ?? gear)
        }
    }

    /// Back to ERG (or the bike gone): the gear still waiting to go isn't wanted.
    public func leaveOwnGears() {
        enteringGears?.cancel()
        enteringGears = nil
    }

    private func write(_ body: [UInt8]) {
        guard canWrite else { return }
        seq &+= 1
        let d = Data([seq] + body)
        link.log("write Wattbike \(hexBytes(d))")
        link.write(d, to: Self.toBike, withResponse: true)
    }
}
