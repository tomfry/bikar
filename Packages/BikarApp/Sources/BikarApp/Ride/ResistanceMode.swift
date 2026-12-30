import Foundation

/// ERG or GEARS: how the trainer resists. ERG holds the watts you're asked for (Harder and Easier move the target);
/// GEARS lets you choose the gear, and the trainer resists like the road at your cadence in it (`VirtualGears`).
public enum ResistanceMode: String, Codable, Sendable {
    case erg, gears

    /// The choice is kept from ride to ride.
    static var saved: ResistanceMode {
        get { UserDefaults.standard.string(forKey: "bikar.resistanceMode").flatMap(ResistanceMode.init(rawValue:)) ?? .erg }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "bikar.resistanceMode") }
    }
}
