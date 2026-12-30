import Foundation

/// The ground drawn in photographs (theme.json's `ground.layers`): up to three textures laid over the smooth ground by
/// how steep it is, each taking over from its `from` (degrees, as the world draws the ground: twice as tall as it is) over
/// `blend` degrees either side: a meadow on the level, scree on the banks, limestone on the cliffs. The first lies flat
/// (a copy every `tile` metres across the map), the others are laid on from the three sides (triplanar), so a cliff shows
/// its rock rather than a smear. Each has an optional normal map (`normal`: its bumps, as DirectX writes them, green
/// down), lit by the sun.
///
/// A layer is the country's own colours (its fields, its turf, its snow) with the photograph's detail, unless it's `own`:
/// then it's the photograph's own colour, or `color` with the photograph's detail. The detail is the photograph over its
/// average colour, so far off, where it's averaged away, the ground keeps its colours.
public struct GroundLayer: Hashable, Sendable {
    public var texture: String
    public var normal: String?
    /// Metres a copy covers.
    public var tile: Double = 4
    /// Degrees of steepness (as drawn) from which it takes over; the first layer's is 0.
    public var from: Double = 0
    /// Degrees either side of `from` over which it blends in.
    public var blend: Double = 5
    /// The photograph's own colours (or `color`), rather than the country's.
    public var own = false
    public var color: UInt32?
    /// How strongly the photograph's detail shows, 0 (none) to 3; 1 as photographed.
    public var contrast: Double = 1
    /// How deep its normal map's bumps are, 0–3; 1 as made.
    public var bump: Double = 1

    public init(texture: String, normal: String? = nil, tile: Double = 4, from: Double = 0, blend: Double = 5, own: Bool = false,
                color: UInt32? = nil, contrast: Double = 1, bump: Double = 1) {
        self.texture = texture; self.normal = normal; self.tile = tile; self.from = from; self.blend = blend; self.own = own
        self.color = color; self.contrast = contrast; self.bump = bump
    }

    var textures: [String] { [texture, normal].compactMap { $0 } }

    /// At most this many layers.
    public static let most = 3
}

extension MapTheme {
    /// `ground.layers`: 1–3 layers, the first on the level ground, each next steeper. nil without the field.
    static func readGroundLayers(_ f: inout JSONFields, textures: Set<String>, issues: inout [MapIssue]) throws -> [GroundLayer]? {
        guard let v = f.value("layers") else { return nil }
        let path = f.at("layers")
        let list = try JSONValue.array(v, path)
        guard (1...GroundLayer.most).contains(list.count) else {
            throw MapDecodeError(path: path, message: "has \(list.count) layers; 1 to \(GroundLayer.most)")
        }
        var out: [GroundLayer] = []
        for (i, item) in list.enumerated() {
            var g = try JSONFields(item, "\(path)[\(i)]")
            func texture(_ key: String) throws -> String? {
                guard let tex = try g.optString(key) else { return nil }
                guard textures.contains(tex) else { throw MapDecodeError(path: g.at(key), message: "“\(tex)” isn't in textures/") }
                return tex
            }
            guard let tex = try texture("texture") else { throw MapDecodeError(path: g.at("texture"), message: "is needed: the layer's picture") }
            var l = GroundLayer(texture: tex, normal: try texture("normal"))
            l.tile = try g.ranged("tile", 0.25, 1000) ?? l.tile
            if i == 0 {
                if g.value("from") != nil { throw MapDecodeError(path: g.at("from"), message: "the first layer is the level ground's: it has no from") }
            } else {
                guard let from = try g.ranged("from", 0, 90) else {
                    throw MapDecodeError(path: g.at("from"), message: "is needed: the steepness (degrees) from which this layer takes over")
                }
                guard from > out[i - 1].from else {
                    throw MapDecodeError(path: g.at("from"), message: "must be steeper than the layer before's (\(out[i - 1].from.formatted())°)")
                }
                l.from = from
            }
            l.blend = try g.ranged("blend", 0.5, 30) ?? l.blend
            l.own = try g.bool("own", default: false)
            l.color = try g.colour("color")
            if l.color != nil && !l.own { throw MapDecodeError(path: g.at("color"), message: "is an own layer's colour: give \"own\": true too") }
            l.contrast = try g.ranged("contrast", 0, 3) ?? l.contrast
            l.bump = try g.ranged("bump", 0, 3) ?? l.bump
            for k in g.unknownKeys() { issues.append(.warning("theme.json \(g.at(k))", "isn't a field of a ground layer; it's ignored")) }
            out.append(l)
        }
        return out
    }
}
