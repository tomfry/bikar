import Foundation

/// Every trainer driver Bikar has: add yours to `all` (README.md in this folder).
@MainActor
public enum TrainerDrivers {
    public static let all: [any TrainerDriver.Type] = [
        WattbikeAtom.self,
    ]

    /// The driver for a trainer with these services: the first whose own service is one of them.
    static func driver(forServices services: [BluetoothUUID]) -> (any TrainerDriver.Type)? {
        all.first { services.contains($0.service) }
    }

    /// Whether an advertised name makes a device a trainer (a driver's `advertisedNames`), for the trainers whose advert
    /// lists neither FTMS nor Cycling Power.
    static func isTrainerName(_ name: String?) -> Bool {
        guard let lower = name?.lowercased(), !isNeverConnect(name) else { return false }
        return all.contains { $0.advertisedNames.contains(where: lower.contains) }
    }

    /// Whether a device is one of a trainer's accessories that Bikar must never list or connect to (`neverConnect`).
    static func isNeverConnect(_ name: String?) -> Bool {
        guard let lower = name?.lowercased() else { return false }
        return all.contains { $0.neverConnect.contains(where: lower.contains) }
    }
}
