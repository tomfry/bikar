import CoreBluetooth
import Foundation

/// What Bike & sensors tells a rider when something stands between them and riding: Bluetooth off or not allowed, no
/// trainer found, another app holding the control, a trainer gone quiet, no access to the network, a shifter locked to
/// another app. The words are the app's; this says which apply, most pressing first. Pure, so it's tested.
public enum PairingHint: Hashable, Sendable {
    case bluetoothOff, bluetoothDenied, noBluetooth
    /// Looked for a while and found no trainer.
    case nothingFound
    /// Another app holds the trainer's control, or it refused Bikar.
    case controlElsewhere
    /// The trainer only reports power: Bikar can't set its resistance.
    case powerOnly
    /// The trainer has sent nothing for this many seconds.
    case quiet(seconds: Int)
    /// Bikar can't look at the local network, so trainers and shifters on it can't be found.
    case localNetworkDenied
    /// A shifter is connected but sends nothing (Zwift's newer controllers only talk to Zwift's app).
    case shifterSilent(name: String)

    /// It's a permission, which the rider gives on Bikar's page of the device's Settings.
    public var isPermission: Bool { self == .bluetoothDenied || self == .localNetworkDenied }

    public struct Situation {
        public var bluetooth: CBManagerState
        public var lookedAWhile: Bool
        public var trainersFound: Int
        public var trainerConnected: Bool
        public var control: TrainerControl.Control
        public var quietFor: Double?
        public var localNetworkDenied: Bool
        public var silentShifters: [String]
        public var demo: Bool

        public init(bluetooth: CBManagerState, lookedAWhile: Bool, trainersFound: Int, trainerConnected: Bool,
                    control: TrainerControl.Control, quietFor: Double?, localNetworkDenied: Bool, silentShifters: [String], demo: Bool) {
            self.bluetooth = bluetooth
            self.lookedAWhile = lookedAWhile
            self.trainersFound = trainersFound
            self.trainerConnected = trainerConnected
            self.control = control
            self.quietFor = quietFor
            self.localNetworkDenied = localNetworkDenied
            self.silentShifters = silentShifters
            self.demo = demo
        }
    }

    public static func hints(_ s: Situation) -> [PairingHint] {
        var out: [PairingHint] = []
        switch s.bluetooth {
        case .poweredOff: out.append(.bluetoothOff)
        case .unauthorized: out.append(.bluetoothDenied)
        case .unsupported: if !s.demo { out.append(.noBluetooth) }
        default: break
        }
        if s.localNetworkDenied { out.append(.localNetworkDenied) }
        guard !s.demo else { return out }
        if s.trainerConnected {
            if case .denied = s.control { out.append(.controlElsewhere) }
            if s.control == .unsupported { out.append(.powerOnly) }
            if let q = s.quietFor { out.append(.quiet(seconds: Int(q))) }
        } else if s.lookedAWhile, s.trainersFound == 0, s.bluetooth == .poweredOn {
            out.append(.nothingFound)
        }
        out += s.silentShifters.map { .shifterSilent(name: $0) }
        return out
    }
}

public extension TrainerHub {
    /// The hints for Bike & sensors now.
    var pairingHints: [PairingHint] {
        let trainers = ble.devices.filter(\.isTrainer).count + dc.devices.count
        let silent = shifters.connected.filter { $0.value == .quiet }.map { shifters.names[$0.key] ?? "" }.sorted()
        return PairingHint.hints(.init(bluetooth: ble.state, lookedAWhile: ble.lookedAWhile, trainersFound: trainers,
                                       trainerConnected: trainer.trainerReady, control: trainer.control, quietFor: trainerQuietFor,
                                       localNetworkDenied: dc.localNetworkDenied, silentShifters: silent, demo: useDemo))
    }
}
