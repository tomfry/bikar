import Foundation

/// The street by night (theme.json's `shading.night`): how far the road's edge lines stand back, so a sign is seen before
/// them, and how the light of lamps, signs and shop windows lies along the road.
public struct NightShading: Hashable, Sendable {
    /// How bright the road's edge lines are in the dark, against how they'd glow (1).
    public var line = 1.0
    /// How much of their light falls on the road beside them.
    public var spill = 0.0
    /// The streaks of light the lamps, signs and shop windows ahead leave on the road, each in its own colour: on a wet one,
    /// on a dry one, and on a neon country's dark glass (the last two not on Smooth).
    public var wet = 1.0, dry = 0.0, glass = 0.0
    /// How fast the lamps' light fades up a wall above them, by the metre.
    public var rise = 0.0
    /// A neon country's walls in its two colours, one from each side: how strong.
    public var form = 0.0
    /// The riders' headlights (white without one), and how bright the pool each other rider's throws on the road is.
    public var head: UInt32 = .max >> 8
    public var pool = 0.45
    /// The glows round lights (`halo` faces) in a theme's indoor stretches, against how they're drawn outdoors: how bright,
    /// and how big. A hall is a row of them close by, one behind another, and in full they'd hide its walls.
    public var indoors = 1.0, indoorsSize = 1.0
    public init() {}
}

extension MapTheme {
    /// `shading.night`; what's left out is as `NightShading` has it.
    static func readNightShading(_ s: inout JSONFields, issues: inout [MapIssue]) throws -> NightShading {
        var out = NightShading()
        try s.object("night", &issues) { r in
            for (key, path, most) in [("line", \NightShading.line, 1.0), ("spill", \.spill, 1), ("wet", \.wet, 3), ("dry", \.dry, 3), ("glass", \.glass, 3),
                                      ("rise", \.rise, 1), ("form", \.form, 1), ("pool", \.pool, 1),
                                      ("indoors", \.indoors, 1), ("indoorsSize", \.indoorsSize, 1)] as [(String, WritableKeyPath<NightShading, Double>, Double)] {
                out[keyPath: path] = try r.ranged(key, 0, most) ?? out[keyPath: path]
            }
            out.head = try r.colour("head") ?? out.head
        }
        return out
    }
}
