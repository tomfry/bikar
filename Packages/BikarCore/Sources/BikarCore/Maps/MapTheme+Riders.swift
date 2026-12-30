import Foundation

/// How riders take the light (theme.json's `shading.riders`): the lights on them, and the finish of what they wear and
/// ride, drawn on the nearest one or two on Spectacular and Ultra (`RiderFinish`). The amounts are shares, 0 none.
public struct RiderShading: Hashable, Sendable {
    /// The sky's and the ground's light all round, against what the world gets; the sky's from the side away from the sun;
    /// and the lamp at the camera, by day and by night.
    public var ambient = 1.0, back = 0.4, lamp = 0.1, lampNight = 0.45
    /// The lamp's extra after dark, for the rider you follow, and how far off it's gone by then (metres; 30 by day).
    public var lampOwn = 0.0, lampReach = 30.0
    /// How far that light all round takes on the sun's own hue, as bright as it was (0–1): at 0 a blue sky's shade
    /// turns skin pink beside its lit side's orange, and at 1 the shade is the same skin, darker.
    public var even = 0.0
    /// How much of what the world's faces are given back on the side turned from the sun (`Shade.lift`) a rider's are.
    public var fill = 0.25
    /// How much light the brightest dye, paint or skin gives back: no real cloth is a full 1, and under a noon sun one that is
    /// burns out, its folds and its shaded side with it. On every level.
    public var ink = 0.62
    /// Where cloth and skin start to round off towards full brightness rather than stop at it, keeping their hue.
    public var knee = 0.5
    /// How far the light falls off on what faces the road.
    public var under = 0.35
    /// A jersey's folds, how deep they are (millimetres), how dark it is down between them, and the sky's sheen on the turn of the cloth.
    public var folds = 2.4, crease = 0.2, sheen = 0.3
    /// Skin: its highlight, and the warmth where the light turns to shade, in `flush`; and what every
    /// complexion is multiplied by, for some blood in it (on every level).
    public var skinShine = 0.12, warmth = 0.25, flush: UInt32 = 0, blood: UInt32?
    /// How light black shorts and gloves are (a colour laid over theirs as light), and the neon suit's faint glow. On every level.
    public var charcoal: UInt32?, suitGlow: UInt32?
    /// The lenses of riders' glasses: each rider has one of them. On every level.
    public var lenses: [UInt32] = []
    /// The colours of riders' hair, from dark to fair: each rider has one of them. On every level.
    public var hairs: [UInt32] = []
    /// The sidewalls of a steel bike's tan tyres, round its silver rims. On every level.
    public var tanwall: UInt32?
    /// Paint, lacquered carbon and glass: how much of the sky they give back face on, and metal; and the sun's glint in them.
    public var lacquer = 0.07, metal = 0.55, glint = 3.0
    /// The low sun round a rider's edges, and how much of that bare skin takes (1: as much as cloth): all of it draws
    /// bright stripes down arms and calves.
    public var rim = 0.8, skinRim = 1.0
    public init() {}
}

extension MapTheme {
    /// `shading.riders`; what's left out is as `RiderShading` has it.
    static func readRiderShading(_ s: inout JSONFields, issues: inout [MapIssue]) throws -> RiderShading {
        var out = RiderShading()
        try s.object("riders", &issues) { r in
            for (key, path, most) in [("ambient", \RiderShading.ambient, 3.0), ("back", \.back, 3), ("even", \.even, 1), ("fill", \.fill, 1), ("lamp", \.lamp, 2), ("lampNight", \.lampNight, 2), ("lampOwn", \.lampOwn, 6), ("lampReach", \.lampReach, 100),
                                      ("ink", \.ink, 1), ("knee", \.knee, 1), ("under", \.under, 1), ("folds", \.folds, 10), ("crease", \.crease, 1), ("sheen", \.sheen, 2),
                                      ("skinShine", \.skinShine, 1), ("warmth", \.warmth, 1), ("lacquer", \.lacquer, 1), ("metal", \.metal, 1),
                                      ("glint", \.glint, 10), ("rim", \.rim, 3), ("skinRim", \.skinRim, 1)] as [(String, WritableKeyPath<RiderShading, Double>, Double)] {
                out[keyPath: path] = try r.ranged(key, 0, most) ?? out[keyPath: path]
            }
            out.flush = try r.colour("flush") ?? out.flush
            out.charcoal = try r.colour("charcoal") ?? out.charcoal
            out.suitGlow = try r.colour("suitGlow") ?? out.suitGlow
            out.blood = try r.colour("blood") ?? out.blood
            out.tanwall = try r.colour("tanwall") ?? out.tanwall
            for (key, path) in [("lenses", \RiderShading.lenses), ("hairs", \.hairs)] {
                for (i, s) in try r.strings(key).enumerated() {
                    guard let c = MapColour.parse(s) else { throw MapDecodeError(path: r.at("\(key)[\(i)]"), message: "“\(s)” isn't a colour: write it as \"#rrggbb\"") }
                    out[keyPath: path].append(c)
                }
            }
        }
        return out
    }
}
