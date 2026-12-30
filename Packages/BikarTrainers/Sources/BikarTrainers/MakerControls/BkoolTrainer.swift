import Foundation
import BikarCore

/// Bkool's own control, for a Bkool Smart Pro (1, 2 or 3) without FTMS: bare ANT+ FE-C pages (`FEC`), with no ANT
/// framing, written without a response to `F03EE002-4910-473C-BE46-960948C2F59C` in Bkool's service
/// `F03EEE01-4910-473C-BE46-960948C2F59C`. Power and cadence come over the standard Cycling Power service.
///
/// From Incyclist (github.com/incyclist/devices, MIT, `src/ble/bkool/`), whose notes say the UUIDs were confirmed
/// against real trainers: the service is only found after connecting (the advert has Cycling Power and the name,
/// "BkoolSmartPro…"), and the second byte of every page but the rider's is `25` rather than ANT's reserved `FF`, as
/// in every write Incyclist saw. Bikar's own version hasn't been tried on a real trainer yet.
@MainActor
public final class BkoolTrainer: MakerControl {
    public static let name = "Bkool's own control"
    public static let service: BluetoothUUID = "F03EEE01-4910-473C-BE46-960948C2F59C"
    public static let control: BluetoothUUID = "F03EE002-4910-473C-BE46-960948C2F59C"
    public static let trigger: BluetoothUUID = control
    public static let services: [BluetoothUUID] = [service]
    public static let notifies: [BluetoothUUID] = []
    static let marker: UInt8 = 0x25

    public var events = MakerControlEvents()
    public var mass: Double = 83

    private let link: any TrainerLink
    private var ready = false

    public init(link: any TrainerLink) { self.link = link }

    public func start() {
        ready = true
        send(FEC.userConfiguration(riderKg: max(mass - 8, 20), bikeKg: 8))
        events.ready()
    }

    private func send(_ page: [UInt8]) {
        link.write(Data(page), to: Self.control, withResponse: false)
    }

    public func received(_ data: Data, from characteristic: BluetoothUUID) {}

    public func setTargetPower(_ watts: Int) {
        guard ready else { return }
        send(FEC.targetPower(watts, marker: Self.marker))
        events.sentTarget(watts)
    }

    public func setSimulation(grade: Double) -> Bool {
        guard ready else { return false }
        send(FEC.trackResistance(grade: grade, marker: Self.marker))
        return true
    }

    public func release() {
        guard ready else { return }
        _ = setSimulation(grade: 0)
    }

    public func disconnected() { ready = false }
}
