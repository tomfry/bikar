import BikarCore

/// The shape of a rider's helmet (its colour is the kit's). Each is a part of the rider's models by name
/// (Tools/models/rider.py's `HELMETS`: `helmet_road`…), at every level of detail. Which one a rider wears is
/// worked out from what every phone already knows of them, so they look the same on all of them and nothing is sent
/// or saved.
public enum HelmetShape: String, CaseIterable, Sendable {
    /// The everyday one, with long vents: anyone nothing's known about.
    case road
    /// Smooth and closed, with a pair of exhausts at the back.
    case aero
    /// Light, all ribs and slots.
    case climb
    /// Rounder and deeper, with short oval vents.
    case round

    /// A rider's, from their ID (a rider's key, a bot's name): the same on every device and every launch.
    public static func of(id: String) -> HelmetShape {
        // (The hash's middle bits: its lowest barely mix.)
        allCases[(id.hashValueStable >> 20) % allCases.count]
    }

    /// A bot's: what its racing asks for, else its own.
    public static func of(id: String, style: BotStyle?) -> HelmetShape {
        switch style {
        case .climber: .climb
        case .sprinter, .timeTrialist: .aero
        default: of(id: id)
        }
    }

    public static func of(_ bot: BotProfile) -> HelmetShape { of(id: bot.id, style: BotStyle(bot.specialty)) }
}
