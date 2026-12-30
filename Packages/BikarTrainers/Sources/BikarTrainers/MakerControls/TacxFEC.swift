import Foundation
import BikarCore

/// Tacx's own control over Bluetooth, for a Tacx trainer whose firmware has no FTMS (a Flux, a Vortex, an older
/// Neo): ANT+ FE-C pages (`FEC`) carried in ANT messages over the "FE-C over BLE" service Tacx published.
///
/// - Service `6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E`; the trainer talks on `…FEC2` (notify) and listens on `…FEC3`
///   (write without response).
/// - Each message: `A4` (sync), `09` (length), `4F` (acknowledged data), `05` (channel), the 8-byte page, and an XOR of
///   all the bytes before it. What the trainer sends is framed the same way (with `4E`, broadcast data).
/// - At the start: the rider's weight (page 55) and a flat road (page 51). ERG is page 49; a gradient is page 51, after
///   page 50's wind resistance on the way into simulation.
/// - Power and cadence come in page 25, speed and heart rate in page 16. While they do, the trainer's Cycling Power
///   readings are left alone (`TrainerControl`), so the two never mix.
/// The layouts are the ANT+ FE-C profile's; Incyclist (github.com/incyclist/devices, MIT, `src/ble/tacx/`) frames them
/// the same way.
@MainActor
public final class TacxFEC: MakerControl {
    public static let name = "Tacx FE-C"
    public static let service: BluetoothUUID = "6E40FEC1-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let fromTrainer: BluetoothUUID = "6E40FEC2-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let toTrainer: BluetoothUUID = "6E40FEC3-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let trigger: BluetoothUUID = toTrainer
    public static let services: [BluetoothUUID] = [service]
    public static let notifies: [BluetoothUUID] = [fromTrainer]
    public static let advertisedServices: [BluetoothUUID] = [service]

    public var events = MakerControlEvents()
    public var mass: Double = 83 {
        didSet { if mass != oldValue, ready { sendRider() } }
    }

    private let link: any TrainerLink
    private var ready = false
    private var inSimulation = false

    public init(link: any TrainerLink) { self.link = link }

    /// A page as an ANT acknowledged-data message on channel 5, with its checksum.
    static func message(_ page: [UInt8]) -> Data {
        var b: [UInt8] = [0xA4, 0x09, 0x4F, 0x05] + page
        b.append(b.reduce(0, ^))
        return Data(b)
    }

    /// The page in a message from the trainer, if it's whole and its checksum is right.
    static func page(in data: Data) -> [UInt8]? {
        let b = [UInt8](data)
        guard b.count >= 13, b[0] == 0xA4, b[1] == 0x09, b[12] == b[0..<12].reduce(0, ^) else { return nil }
        return Array(b[4..<12])
    }

    public func start() {
        ready = true
        sendRider()
        send(FEC.trackResistance(grade: 0))
        events.ready()
    }

    private func sendRider() {
        send(FEC.userConfiguration(riderKg: max(mass - 8, 20), bikeKg: 8))
    }

    private func send(_ page: [UInt8]) {
        link.write(Self.message(page), to: Self.toTrainer, withResponse: false)
    }

    public func received(_ data: Data, from characteristic: BluetoothUUID) {
        guard characteristic == Self.fromTrainer, let page = Self.page(in: data), let d = FEC.reading(page) else { return }
        events.data(d)
    }

    public func setTargetPower(_ watts: Int) {
        guard ready else { return }
        inSimulation = false
        send(FEC.targetPower(watts))
        events.sentTarget(watts)
    }

    public func setSimulation(grade: Double) -> Bool {
        guard ready else { return false }
        if !inSimulation {
            inSimulation = true
            send(FEC.windResistance())
        }
        send(FEC.trackResistance(grade: grade))
        return true
    }

    public func release() {
        guard ready else { return }
        _ = setSimulation(grade: 0)
    }

    public func disconnected() {
        ready = false
        inSimulation = false
    }
}
