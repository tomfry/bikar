import Foundation
import BikarCore

/// A ready-made look for a map: the theme.json fields it sets, with a name, a symbol and a swatch. The new-map sheets
/// offer them, and Look applies them over a map's own theme (`applied(to:)`), keeping what isn't a matter of look
/// (zones, plants, the kit riders wear, textures and blocks).
struct LookPreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let symbol: String
    /// One line saying what it looks like.
    let summary: String
    /// theme.json's fields this look sets.
    let theme: [String: JSONValue]
    /// Three colours for a swatch: the sky's top, its horizon, the ground.
    let swatch: [UInt32]

    /// theme.json with this look over `existing` (nil: a map with no theme yet). Every field a look sets (the time,
    /// weather, sky colours, sun, light, fog, water, music, pixel art, and the ground's and road's colours) is cleared
    /// first, so changing from one look to another leaves nothing of the old one behind; the rest is kept.
    func applied(to existing: JSONValue?) -> JSONValue {
        var o: [String: JSONValue] = [:]
        if case .object(let old)? = existing { o = old }
        for k in ["time", "weather", "sun", "ambient", "fog", "water", "music", "pixelArt"] { o[k] = nil }
        // Keep the sky's picture and the ground's and road's textures; drop their colours.
        o["sky"] = Self.keeping(o["sky"], ["texture", "height"])
        o["ground"] = Self.keeping(o["ground"], ["texture", "tile", "blocks"])
        o["road"] = Self.keeping(o["road"], ["texture", "tile"])
        for (k, v) in theme {
            if case .object(let add) = v, case .object(var have)? = o[k] {
                for (kk, vv) in add { have[kk] = vv }
                o[k] = .object(have)
            } else {
                o[k] = v
            }
        }
        return .object(o)
    }

    /// The look `theme` (theme.json, parsed) matches, if it's exactly one of these (its look fields and nothing else
    /// of the look).
    static func matching(_ theme: JSONValue?) -> LookPreset? {
        all.first { $0.applied(to: theme) == (theme ?? .object([:])) }
    }

    static func named(_ id: String) -> LookPreset? { all.first { $0.id == id } }

    private static func keeping(_ v: JSONValue?, _ keys: Set<String>) -> JSONValue? {
        guard case .object(let o)? = v else { return nil }
        let kept = o.filter { keys.contains($0.key) }
        return kept.isEmpty ? nil : .object(kept)
    }

    private static func c(_ hex: String) -> JSONValue { .string(hex) }
    private static func n(_ x: Double) -> JSONValue { .number(x) }

    /// The looks, in the pickers' order. The first is the default: the rider chooses the time and the weather.
    static let all: [LookPreset] = [
        LookPreset(id: "riders-choice", name: "Rider's choice", symbol: "sparkles",
                   summary: "The rider picks the time of day and the weather.",
                   theme: ["time": .string("any"), "weather": .string("any"), "music": .string("driving")],
                   swatch: [0x3F7FD0, 0xBFDDF2, 0x6E9A4E]),
        LookPreset(id: "sunny-day", name: "Sunny day", symbol: "sun.max",
                   summary: "Midday sun and a clear blue sky.",
                   theme: ["time": .string("day"), "weather": .string("clear"), "music": .string("bright")],
                   swatch: [0x2F72D8, 0xCDE7F7, 0x6FA24C]),
        LookPreset(id: "sunrise", name: "Sunrise", symbol: "sunrise",
                   summary: "Low, cool morning light.",
                   theme: ["time": .string("sunrise"), "weather": .string("clear"), "music": .string("bright")],
                   swatch: [0x5A7FC0, 0xF6C9A0, 0x5E8048]),
        LookPreset(id: "golden-hour", name: "Golden hour", symbol: "sun.horizon",
                   summary: "A warm evening sun, low in the west.",
                   theme: ["time": .string("sunset"), "weather": .string("clear"), "music": .string("driving"),
                           "sun": .object(["color": c("#ffb468"), "strength": n(1.15), "height": n(9), "from": n(250)])],
                   swatch: [0x6A5A9A, 0xFFB468, 0x7A7A3E]),
        LookPreset(id: "misty-morning", name: "Misty morning", symbol: "cloud.fog",
                   summary: "Early light through a soft fog.",
                   theme: ["time": .string("sunrise"), "weather": .string("clear"), "music": .string("spacey"),
                           "fog": .object(["color": c("#c8d0d6"), "near": n(30), "far": n(900)])],
                   swatch: [0x9AA8B4, 0xD6DCE0, 0x7D8F72]),
        LookPreset(id: "rain", name: "Rain", symbol: "cloud.rain",
                   summary: "A grey, wet day.",
                   theme: ["time": .string("day"), "weather": .string("rain"), "music": .string("driving")],
                   swatch: [0x55606C, 0x9AA4AC, 0x4E6A44]),
        LookPreset(id: "night", name: "Night", symbol: "moon.stars",
                   summary: "Moonlight, stars and the street lamps on.",
                   theme: ["time": .string("night"), "weather": .string("clear"), "music": .string("dark")],
                   swatch: [0x0A1024, 0x24345A, 0x1E2A22]),
        LookPreset(id: "neon-night", name: "Neon night", symbol: "light.beacon.max",
                   summary: "A violet night with glowing road lines.",
                   theme: ["time": .string("night"), "weather": .string("clear"), "music": .string("spacey"),
                           "sky": .object(["zenith": c("#0e0628"), "horizon": c("#8c3b86")]),
                           "fog": .object(["color": c("#3a1653"), "near": n(200), "far": n(2500)]),
                           "road": .object(["lines": c("#22e4ff"), "edge": c("#ff2e9a")])],
                   swatch: [0x0E0628, 0x8C3B86, 0x211046]),
        LookPreset(id: "red-planet", name: "Red planet", symbol: "globe.americas",
                   summary: "A dusty orange sky over rust-red ground.",
                   theme: ["time": .string("day"), "weather": .string("clear"), "music": .string("spacey"),
                           "sky": .object(["zenith": c("#6b3a2a"), "horizon": c("#d9a07a")]),
                           "fog": .object(["color": c("#c98a60"), "near": n(150), "far": n(3000)]),
                           "ground": .object(["color": c("#b0623a")])],
                   swatch: [0x6B3A2A, 0xD9A07A, 0xB0623A]),
        LookPreset(id: "hell", name: "Hell", symbol: "flame",
                   summary: "A blood-red night over glowing lava.",
                   theme: ["time": .string("night"), "weather": .string("clear"), "music": .string("dark"),
                           "sky": .object(["zenith": c("#140404"), "horizon": c("#7a1a08"), "stars": .bool(false)]),
                           "sun": .object(["color": c("#ff8040"), "strength": n(0.6), "height": n(12), "from": n(220)]),
                           "ambient": .object(["color": c("#401812"), "strength": n(0.5)]),
                           "fog": .object(["color": c("#2a0806"), "near": n(120), "far": n(900)]),
                           "ground": .object(["color": c("#3b2a22")]),
                           "water": .object(["color": c("#ff5a00"), "glow": n(1.5), "flow": n(0.3)])],
                   swatch: [0x140404, 0x7A1A08, 0x3B2A22]),
        LookPreset(id: "pixel-retro", name: "Pixel retro", symbol: "square.grid.3x3",
                   summary: "Hard-edged pixel textures, the 90s look, on a sunny day.",
                   theme: ["time": .string("day"), "weather": .string("clear"), "music": .string("bright"),
                           "pixelArt": .bool(true)],
                   swatch: [0x3C78E0, 0xA8D8F8, 0x58A040]),
    ]
}
