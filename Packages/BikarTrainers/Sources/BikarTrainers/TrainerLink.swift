import Foundation

/// A Bluetooth service or characteristic by its UUID: the Bluetooth SIG's short form for the standard ones ("2AD9"), the
/// full 128-bit form for a maker's own ("B4CC1225-BC02-4CAE-ADB9-1217AD2860D1"). Plain text, as CoreBluetooth writes
/// it (upper case), so drivers and their tests don't need CoreBluetooth.
public struct BluetoothUUID: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let uuidString: String
    public init(_ uuidString: String) { self.uuidString = uuidString.uppercased() }
    public init(stringLiteral value: String) { self.init(value) }
    public var description: String { uuidString }
}

/// The trainer as the code that drives it sees it: the standard control (`TrainerControl`) and a trainer's driver
/// (`TrainerDriver`) write to it, and hand what it tells them to the app, through this. `BLEManager` has the real one
/// (CoreBluetooth, the connected trainer); tests use a fake that records the writes, and give the driver notifications
/// themselves (`TrainerControl.received(_:from:)` or `TrainerDriver.received(_:from:)`).
@MainActor
public protocol TrainerLink: AnyObject {
    /// Writes to one of the connected trainer's characteristics: with a response (a write request, which the trainer
    /// acknowledges) or without (a write command). Nothing happens if the trainer hasn't got it.
    func write(_ data: Data, to characteristic: BluetoothUUID, withResponse: Bool)
    /// Something the trainer said, for the app: its gear, a shifter press, a reading.
    func report(_ event: TrainerEvent)
    /// A line for the Bluetooth log (`-bikar-blelog`), made only when it's on.
    func log(_ line: @autoclosure () -> String)
    /// The time now, in seconds from any fixed moment: the system's uptime, unless a test keeps a clock of its own.
    var now: Double { get }
    /// Waits this long (a reply that's late, a driver's pause after an FTMS reset), on the same clock as `now`; throws
    /// if the task is cancelled.
    func sleep(for duration: Duration) async throws
}

public extension TrainerLink {
    var now: Double { ProcessInfo.processInfo.systemUptime }
    func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
}

/// What a driver tells the app about its trainer.
public enum TrainerEvent: Equatable, Sendable {
    /// The trainer's own gear, in Bikar's numbering (1 … `VirtualGears.count`): from its shifter, or confirming one Bikar
    /// set.
    case gear(Int, fromShifter: Bool)
    /// Its shifter pressed: how many gears, up (+) or down (-).
    case shift(Int)
    /// Power, cadence or heart rate that came on a channel of the trainer's own.
    case bikeData(BikeData)
}

/// Bytes as the Bluetooth log prints them: "41 03 b5 08", or "-" for nothing.
func hexBytes(_ d: Data?) -> String {
    guard let d, !d.isEmpty else { return "-" }
    return d.map { String(format: "%02x", $0) }.joined(separator: " ")
}
