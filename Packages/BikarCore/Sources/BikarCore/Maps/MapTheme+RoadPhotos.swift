import Foundation

/// The roads in photographs (theme.json's `shading.road`; docs/textures.md, "The roads"): each surface a road is made of
/// (`tarmac`, `gravel`, `cobbles`, `boardwalk`, `concrete`) one picture and its normal map, laid along the road in
/// metres, on Spectacular and Ultra. The road keeps its own colour (its country's, its zone's): the picture is its
/// detail over its own average, so far off, where the detail averages away, the road is its colour. A surface left out
/// keeps its drawn pattern.
///
/// `cracks` is what age does to tarmac, not a photograph: its red is how open a crack is there, its green the bitumen
/// one has been sealed with, its blue where the surface has lost its stone. Some stretches of every road have it.
public struct RoadPhotos: Hashable, Sendable {
    /// What has a picture, in the order the engine keeps them: the surfaces, then the tarmac's cracks.
    public enum Part: String, CaseIterable, Hashable, Sendable {
        case tarmac, gravel, cobbles, boardwalk, concrete, cracks
    }

    /// One part's picture and how it's laid.
    public struct Look: Hashable, Sendable {
        /// `base:<name>.png` (Bikar's own), or a texture in the map's textures/.
        public var texture: String
        /// Its normal map (DirectX's, green down); nil for none.
        public var normal: String?
        /// Metres a copy covers. It divides `RoadPhotos.repeats` evenly, so a road's pieces join without a seam.
        public var tile: Double
        /// How strongly its detail shows, 0–3; 1 as photographed.
        public var contrast: Double = 1
        /// How deep its normal map's bumps are, 0–3.
        public var bump: Double = 1
        /// Turned a quarter turn: its rows across the picture run along the road (boards up a picture lie across a deck).
        public var turned = false

        public init(texture: String, normal: String? = nil, tile: Double, contrast: Double = 1, bump: Double = 1, turned: Bool = false) {
            self.texture = texture; self.normal = normal; self.tile = tile
            self.contrast = contrast; self.bump = bump; self.turned = turned
        }
    }

    public var looks: [Part: Look]
    public init(looks: [Part: Look] = [:]) { self.looks = looks }

    /// The metres along a road after which its pictures start again: every `tile` goes into it a whole number of times.
    public static let repeats = 240.0
}

extension MapTheme {
    /// `shading.road`; nil without the field.
    static func readRoadPhotos(_ s: inout JSONFields, issues: inout [MapIssue]) throws -> RoadPhotos? {
        guard let v = s.value("road") else { return nil }
        var r = try JSONFields(v, s.at("road"))
        var out = RoadPhotos()
        for part in RoadPhotos.Part.allCases {
            guard let pv = r.value(part.rawValue) else { continue }
            var p = try JSONFields(pv, r.at(part.rawValue))
            func texture(_ key: String) throws -> String? {
                guard let tex = try p.optString(key) else { return nil }
                guard tex.hasPrefix(ModelMaterials.basePrefix) || MapWad.isName(tex.dropLast(4)) && tex.hasSuffix(".png") else {
                    throw MapDecodeError(path: p.at(key), message: "“\(tex)” isn't a texture: a .png in textures/, or one of Bikar's own (base:)")
                }
                return tex
            }
            guard let picture = try texture("texture") else { throw MapDecodeError(path: p.at("texture"), message: "is needed: the picture") }
            var look = RoadPhotos.Look(texture: picture, normal: try texture("normal"), tile: try p.ranged("tile", 0.25, 60) ?? 2)
            let copies = RoadPhotos.repeats / look.tile
            guard abs(copies - copies.rounded()) < 1e-6 else {
                throw MapDecodeError(path: p.at("tile"), message: "\(look.tile) m doesn't go into \(Int(RoadPhotos.repeats)) m a whole number of times, so the road would show a seam")
            }
            look.contrast = try p.ranged("contrast", 0, 3) ?? look.contrast
            look.bump = try p.ranged("bump", 0, 3) ?? look.bump
            look.turned = try p.bool("turned", default: false)
            for k in p.unknownKeys() { issues.append(.warning("theme.json \(p.at(k))", "isn't a field of a road's picture; it's ignored")) }
            out.looks[part] = look
        }
        for k in r.unknownKeys() { issues.append(.warning("theme.json \(r.at(k))", "isn't something a road's picture is for (\(RoadPhotos.Part.allCases.map(\.rawValue).joined(separator: ", "))); it's ignored")) }
        return out
    }
}
