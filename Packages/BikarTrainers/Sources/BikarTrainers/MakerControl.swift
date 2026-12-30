import Foundation
import BikarCore

/// The control of a trainer whose firmware has no FTMS: its maker's own way of taking an ERG target and a simulated
/// gradient, from before the standard (an older Wahoo KICKR or SNAP, a Tacx Flux or Vortex, a Bkool). One class per
/// maker in `MakerControls/`, listed in `MakerControls.all`.
///
/// FTMS always wins: a trainer that has the Fitness Machine service is driven over FTMS (`TrainerControl`), whatever
/// else it has, as current KICKRs and Neos are. Only a trainer without it gets a maker's control, when Bikar finds
/// the control's `trigger` characteristic on it. `TrainerControl` then hands it the ride's targets and gradients and
/// passes on what it hears; it talks to the trainer only through its `TrainerLink`, so it's tested with a fake link.
@MainActor
public protocol MakerControl: AnyObject {
    /// For the docs and tests ("Wahoo's own control"). Never shown in the app, which names no makers.
    static var name: String { get }
    /// The characteristic that, found on a trainer without FTMS, makes this its control.
    static var trigger: BluetoothUUID { get }
    /// Services Bikar looks for on a trainer as well as the standard ones (its control's, if it isn't in one of them).
    static var services: [BluetoothUUID] { get }
    /// The characteristics Bikar subscribes to for it, on a trainer without FTMS.
    static var notifies: [BluetoothUUID] { get }
    /// Services in an advert that make a device a trainer in Bike & sensors, when the advert has no standard one.
    static var advertisedServices: [BluetoothUUID] { get }

    init(link: any TrainerLink)

    /// What the control tells `TrainerControl`: it's ready for targets, or it can't be, what the trainer measured, a
    /// target it sent, a line for the connection log.
    var events: MakerControlEvents { get set }
    /// The rider and bike together, in kilograms, for the trainer's simulation of a road.
    var mass: Double { get set }

    /// Its trigger has been found on the trainer; the characteristics it subscribes to may not be on yet.
    func start()
    /// Notifications are on for one of `notifies`.
    func notifying(_ characteristic: BluetoothUUID)
    /// The trainer sent this on one of `notifies`.
    func received(_ data: Data, from characteristic: BluetoothUUID)
    /// Hold this many watts.
    func setTargetPower(_ watts: Int)
    /// Resist like a road of this gradient (percent) instead of holding a power. False if it can't.
    func setSimulation(grade: Double) -> Bool
    /// The ride is over: leave the trainer on a flat road rather than holding the last target.
    func release()
    /// Try again to take the control after it was refused or went unanswered.
    func retry()
    /// The trainer has gone: forget everything, drop anything waiting to be sent.
    func disconnected()
}

/// What a maker's control tells `TrainerControl`.
public struct MakerControlEvents {
    public var ready: () -> Void = {}
    public var refused: (String) -> Void = { _ in }
    public var data: (BikeData) -> Void = { _ in }
    public var sentTarget: (Int) -> Void = { _ in }
    public var note: (String) -> Void = { _ in }
    public init() {}
}

public extension MakerControl {
    static var services: [BluetoothUUID] { [] }
    static var advertisedServices: [BluetoothUUID] { [] }
    func notifying(_ characteristic: BluetoothUUID) {}
    func retry() {}
}

/// Every maker's control Bikar has.
@MainActor
public enum MakerControls {
    public static let all: [any MakerControl.Type] = [
        WahooTrainer.self,
        TacxFEC.self,
        BkoolTrainer.self,
    ]

    /// The control whose trigger this is.
    static func control(forTrigger characteristic: BluetoothUUID) -> (any MakerControl.Type)? {
        all.first { $0.trigger == characteristic }
    }

    /// Whether Bikar subscribes to this characteristic for one of the makers' controls.
    static func notifies(_ characteristic: BluetoothUUID) -> Bool {
        all.contains { $0.notifies.contains(characteristic) }
    }

    /// The makers' own services, for Bikar to look for on a trainer.
    static var services: [BluetoothUUID] { all.flatMap { $0.services } }

    /// Whether an advert's services make a device a trainer.
    static func isTrainer(advertising services: [BluetoothUUID]) -> Bool {
        all.contains { kind in kind.advertisedServices.contains(where: services.contains) }
    }
}

/// Bytes into a Data, little-endian, for the makers' messages.
extension Data {
    mutating func appendLE(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func appendLE(_ v: Int16) { appendLE(UInt16(bitPattern: v)) }
}
