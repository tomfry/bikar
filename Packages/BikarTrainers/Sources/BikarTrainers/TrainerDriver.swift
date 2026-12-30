import Foundation

/// A trainer that needs Bluetooth calls of its own, on top of the standard ones every trainer gets without a driver
/// (FTMS: power, ERG target power, simulation grade; Cycling Power; Heart Rate). One file per trainer in `Drivers/`,
/// listed in `TrainerDrivers.all`; `Drivers/README.md` says how to write one, and `Drivers/WattbikeAtom.swift` is one.
///
/// Bikar makes a trainer's driver the first time a connected trainer turns out to have its `service`, and keeps it
/// (so its counters run on across reconnects); on every connect it's told what Bikar finds, hears and wants. It talks
/// to the trainer only through its `TrainerLink`, so a test can run it with a fake link that records its writes.
@MainActor
public protocol TrainerDriver: AnyObject {
    /// The trainer's name, for the docs and the log ("Wattbike Atom").
    static var name: String { get }
    /// Pieces of an advertised name, in lower case, that make a device a trainer in Bike & sensors although its advert
    /// lists neither FTMS nor Cycling Power. Empty if the advert does.
    static var advertisedNames: [String] { get }
    /// Pieces of an advertised name, in lower case, of the trainer's accessories that Bikar must never list or connect
    /// to (a shifter that pairs to the trainer: connecting to it takes it from the trainer). They win over
    /// `advertisedNames` and over Bike & sensors' "show every device".
    static var neverConnect: [String] { get }
    /// The trainer's own service: a connected trainer that has it gets this driver. Bikar looks for it along with the
    /// standard services.
    static var service: BluetoothUUID { get }
    /// The characteristics Bikar subscribes to for the driver; what the trainer sends on them goes to
    /// `received(_:from:)`.
    static var notifies: [BluetoothUUID] { get }
    /// Whether Bikar asks for the standard (FTMS) control as soon as the trainer connects, as it does for a trainer with
    /// no driver. False leaves the trainer alone until a power target (ERG) is wanted.
    static var takesFTMSControlAtConnect: Bool { get }

    init(link: any TrainerLink)

    /// A characteristic found on the connected trainer, each in turn as Bikar finds them (any service's: a driver acts
    /// on its own and ignores the rest). Ones in `notifies` are subscribed to just before.
    func found(_ characteristic: BluetoothUUID)
    /// The trainer sent this on one of `notifies`.
    func received(_ data: Data, from characteristic: BluetoothUUID)
    /// The trainer has gone (disconnected, forgotten, another chosen, Bluetooth off): forget what was found on it.
    func disconnected()

    // MARK: Gears of its own

    /// The trainer has gears of its own that Bikar can set: GEARS rides them (`rideOwnGears`) instead of asking for
    /// Bikar's gears as a power target.
    var hasOwnGears: Bool { get }
    /// Sets its gear (Bikar's numbering, 1 … `VirtualGears.count`), so its display and shifter agree with the app.
    func setGear(_ gear: Int)
    /// GEARS: into its own gear mode, in this gear. Bikar has stopped sending power targets, and handed back the
    /// standard control (an FTMS reset) first if it held it, since an FTMS power target is what puts a trainer in ERG:
    /// `afterFTMSReset` says it just did.
    func rideOwnGears(gear: Int, afterFTMSReset: Bool)
    /// The ride has left the trainer's own gears for ERG (a power target or simulation is wanted): drop anything still
    /// to be sent for them, such as a gear waiting on an FTMS reset, so nothing lands after the target.
    func leaveOwnGears()
}

public extension TrainerDriver {
    static var advertisedNames: [String] { [] }
    static var neverConnect: [String] { [] }
    static var notifies: [BluetoothUUID] { [] }
    static var takesFTMSControlAtConnect: Bool { true }
    func found(_ characteristic: BluetoothUUID) {}
    func received(_ data: Data, from characteristic: BluetoothUUID) {}
    func disconnected() {}
    var hasOwnGears: Bool { false }
    func setGear(_ gear: Int) {}
    func rideOwnGears(gear: Int, afterFTMSReset: Bool) {}
    func leaveOwnGears() {}
}
