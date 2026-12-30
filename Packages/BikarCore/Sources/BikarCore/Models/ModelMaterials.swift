import Foundation
#if canImport(simd)
import simd
#endif

/// A folder's `materials.json` (AGENTS.md): what each `usemtl` name means for the models beside it.
///
/// ```json
/// { "materials": {
///     "iron":  { "color": "#3a3a40", "roughness": 0.4 },
///     "flame": { "color": "#ffb030", "glow": 2.0 },
///     "paint": { "color": "#c8322e" },
///     "pickup/paint": { "color": "#2e5a8a" } } }
/// ```
///
/// A name `model/material` is that material for that one model only (its own colour where the folder's models
/// share a name, e.g. each car's own paint), and is used before the plain one.
///
/// A face's colour is its vertex colour (white without one) times its material's `color` (white if it has none), or
/// for a tint material, times the copy's tint the game sets (the material's `color` where it sets none). A face with
/// no material and no vertex colour is grey.
public struct ModelMaterials: Sendable, Equatable {
    public struct Material: Sendable, Equatable {
        /// `textures/<name>.png`.
        public var texture: String?
        /// Linear RGB; nil for white.
        public var color: SIMD3<Float>?
        /// As written, `#rrggbb`.
        public var hex: String?
        /// 0–1: how sharply it shines, 0.1 glass or a car's lacquer, 0.4 worn steel; from 0.8 up, or left out, it doesn't.
        public var roughness: Float?
        /// Bare metal (chrome, steel, gilt): with a `roughness`, it mirrors the sky in its own colour.
        public var metal = false
        /// 0–4: above 0 it gives light, its colour times this.
        public var glow: Float = 0
        public var doubleSided = false
        /// Built of one of the world's building materials (`BuildMaterial`): its courses, joints and grain drawn on it.
        public var build: Build?
        /// Its `texture` laid on by projection (`"project": "box"` or `"world"`) rather than by the file's `vt`; nil for `vt`.
        public var project: Projection?

        public init(texture: String? = nil, hex: String? = nil, roughness: Float? = nil, metal: Bool = false, glow: Float = 0, doubleSided: Bool = false,
                    build: Build? = nil, project: Projection? = nil) {
            self.texture = texture
            self.hex = hex
            self.color = hex.flatMap(ModelMaterials.colour)
            self.roughness = roughness
            self.metal = metal
            self.glow = glow
            self.doubleSided = doubleSided
            self.build = build
            self.project = project
        }
    }

    /// A texture laid on a model's faces by projection (docs/textures.md): in the model's own metres (`box`: each face
    /// takes the side of a box it faces most, `BoxProjection`) or the world's (`world`: laid as it's drawn), so a picture
    /// repeats at its real size whatever shape the faces are and whether or not the file has `vt`. The picture's detail
    /// is drawn over the faces' own colour (the picture over its average, as strong as `contrast` says), so a material's
    /// colour, and a copy's tint, stay what they were.
    public struct Projection: Sendable, Equatable {
        /// A model's axis: the way the picture's "along" (its height, up the picture) runs on the model.
        public enum Axis: String, Sendable, CaseIterable { case x, y, z }

        /// Where the picture is laid: `box`, in the model's own metres when it's read (each face the side of a box it
        /// faces most, so the picture follows the copy, turned, bent or scaled); `world`, in the world's metres as it's
        /// drawn (across each face level and up it, flat faces from above), the same size on every copy. `world` is for
        /// faces whose `vt` carry the game's own numbers (a tree's `sway` trunk: its corners' weights in the wind) and
        /// for what the game copies by the thousand (the ground's trees and rocks, the crowd).
        public enum Space: String, Sendable, CaseIterable { case box, world }

        /// Metres one copy of the picture covers: across (its width) and along (its height).
        public var tile: SIMD2<Float>
        /// The model's axis the picture's height runs along, where a face can take it (planks along a fence that runs
        /// along z: `z`; bark up a post, courses level on a wall: `y`, the default).
        public var grain: Axis
        /// Degrees the picture is turned on each face, anticlockwise as the face is seen.
        public var rotate: Float
        /// How strong the picture's detail is over the colour: 0 none, 1 as photographed, up to 3.
        public var contrast: Float
        /// The picture's own colours: the faces take its average colour (their vertex colours still shade it) rather
        /// than the material's `color`.
        public var own: Bool
        /// The picture's normal map (`textures/` or `base:`), DirectX's (green down); nil for none.
        public var normal: String?
        /// How deep the normal map's bumps are drawn: 0 flat, 1 as made, up to 3.
        public var bump: Float
        /// Laid in the model's metres (`box`, the default) or the world's (`world`).
        public var space: Space

        public init(tile: SIMD2<Float> = SIMD2(1, 1), grain: Axis = .y, rotate: Float = 0, contrast: Float = 1, own: Bool = false,
                    normal: String? = nil, bump: Float = 1, space: Space = .box) {
            self.tile = tile
            self.grain = grain
            self.rotate = rotate
            self.contrast = contrast
            self.own = own
            self.normal = normal
            self.bump = bump
            self.space = space
        }

        /// The ranges `read` accepts.
        public static let tiles: ClosedRange<Float> = 0.05...100
        public static let contrasts: ClosedRange<Float> = 0...3
        public static let bumps: ClosedRange<Float> = 0...3
    }

    /// A face drawn in the world's building materials: `wall` where it stands upright, `roof` where it slopes or lies
    /// flat, the pattern shifted by `seed` (0–1) so two things built of the same don't line up.
    public struct Build: Sendable, Equatable {
        public var wall: String
        public var roof: String
        public var seed: Float
        public init(wall: String, roof: String, seed: Float = 0) {
            self.wall = wall
            self.roof = roof
            self.seed = seed
        }
    }

    /// The world's building materials, in the order the shader numbers them.
    public static let buildMaterials = ["brick", "flint", "ashlar", "rubble", "render", "limewash", "weatherboard", "logs", "battens", "adobe",
                                        "pantile", "slate", "shingle", "stone-slab", "plain-tile", "screed"]

    public var materials: [String: Material] = [:]

    public init(materials: [String: Material] = [:]) { self.materials = materials }

    /// What `name` means in `model` (its file's name without .obj, .far.obj…): `model/name` if the folder has one,
    /// else `name`.
    public func material(_ name: String, model: String? = nil) -> Material? {
        if let model, let m = materials[model + "/" + name] { return m }
        return materials[name]
    }

    /// The tints the game sets per copy (AGENTS.md "Colours the game sets"). `shorts` and `socks` are a rider's, on a
    /// skin's armour (its `shorts` and `socks`); elsewhere they're tints like the rest.
    public static let tints: Set<String> = ["kit", "accent", "skin", "hair", "clothes", "paint", "shorts", "socks"]

    /// Whether faces in this material are tinted per copy: one of `tints`, or one of them, a hyphen and a word
    /// (`clothes-legs`, `skin-hand`, `paint-sail`), a tint of its own of that kind, for a model that needs several.
    public static func isTint(_ name: String) -> Bool {
        if tints.contains(name) { return true }
        guard let dash = name.firstIndex(of: "-") else { return false }
        return tints.contains(String(name[..<dash])) && name.index(after: dash) < name.endIndex
    }

    /// How the game draws a material's faces (AGENTS.md, "Materials the game draws its own way"), by its name: one of
    /// these, or one of them, a hyphen and a word (`sway-crown`), as tints are named.
    public enum Look: String, Sendable, CaseIterable {
        /// Lit by the sun, in its colours.
        case plain
        /// Moves in the wind (a tree's trunk and crown, reeds): each corner by its `vt`'s third number, 0 (still, at
        /// the root) to 1 (the tips), and shaded round by its normals.
        case sway
        /// Leaf cards: flat cards showing the world's leaf texture through their `vt` (its four sprays in its
        /// quarters: dense broadleaf, light and open, a bush's spray, and a fourth), swaying as `sway` does, each
        /// card by its corners' third number.
        case leaves
        /// Windows: the world's window texture through their `vt` (panes and frames, lit from inside at night),
        /// tinted by their colour.
        case windows
        /// Still water (a pool, a basin), drawn as the world's lakes and rivers are.
        case water
        /// Falling water (a waterfall's sheet), streaming down.
        case falls
        /// A glow facing the camera wherever it's seen from (a lamp's halo, at night): each quad's four corners at
        /// the glow's middle, their `vt` the corner (0 0, 1 0, 0 1, 1 1) and its third number the glow's size in
        /// hundreds of metres (0.03 is 3 m).
        case halo
        /// Beats in the wind as a flag does (a flag's cloth, a gull's wing tips): each corner by its `vt`'s third
        /// number (0 still, at the pole or the body; 0.98 the most), `vt` u when it beats (corners with the same u
        /// beat together).
        case flutter
        /// A board: the world's sponsor-board texture through their `vt`.
        case board
        /// Light itself: a beam or a pool of light, added onto what's behind it, at night; its `vt` where in the light
        /// each corner is (0.5 0.5 its brightest).
        case light
        /// Lies on the ground wherever the model is placed (a lawn, paving, a path): each corner's height is its y
        /// above the ground under it.
        case drape
        /// A video board's screen: shows the pictures its landmark's board lists, in turn (`LandmarkBook.Board`),
        /// through its `vt` (u across, v up, the whole picture over the screen).
        case screen
        /// Where a lamp lights the road from at night (a bridge's lamp standards): a triangle with its three corners at
        /// the lamp. It isn't drawn; the ride lights the road round it as it does round its own street lamps.
        case lamplight
    }

    /// The look a material's name gives its faces.
    public static func look(_ name: String) -> Look {
        let head = name.firstIndex(of: "-").map { String(name[..<$0]) } ?? name
        guard let look = Look(rawValue: head), look != .plain, head == name || name.index(after: name.firstIndex(of: "-")!) < name.endIndex else { return .plain }
        return look
    }

    public static let limits = (bytes: 16 << 20, materials: 4096)

    /// `#rrggbb` as linear RGB, as `Atmosphere.lin` makes it.
    public static func colour(_ hex: String) -> SIMD3<Float>? {
        let u = Array(hex.utf8)
        guard u.count == 7, u[0] == 0x23, let v = UInt32(String(decoding: u[1...], as: UTF8.self), radix: 16),
              u[1...].allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x46) || ($0 >= 0x61 && $0 <= 0x66) }) else { return nil }
        return Atmosphere.lin(v)
    }

    /// A key: a material's name, or `model/material`.
    private static func validKey(_ key: String) -> Bool {
        let halves = key.split(separator: "/", omittingEmptySubsequences: false)
        switch halves.count {
        case 1: return ModelNames.isValid(key)
        case 2: return ModelNames.isValid(Array(halves[0].utf8)) && ModelNames.isValid(Array(halves[1].utf8))
        default: return false
        }
    }

    /// A texture's name: a file in the folder's textures/ (`stone.png`), or one of Bikar's own (`base:timber.png`, in
    /// Base/textures).
    public static func validTexture(_ s: String) -> Bool {
        let file = s.hasPrefix(basePrefix) ? String(s.dropFirst(basePrefix.count)) : s
        guard file.hasSuffix(".png"), file.utf8.count <= 68 else { return false }
        return ModelNames.isValid(Array(file.dropLast(4).utf8)) && !file.hasPrefix(".")
    }

    /// What a texture of Bikar's own goes by (`base:timber.png`).
    public static let basePrefix = "base:"

    /// Reads a materials.json, strictly: unknown fields, colours that aren't `#rrggbb`, and values out of range are
    /// errors, each with where it is.
    public static func read(_ data: Data) throws -> ModelMaterials {
        guard data.count <= limits.bytes else {
            throw MapDecodeError(path: "", message: "materials.json is \(data.count) bytes; it may be \(limits.bytes)")
        }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 200_000, stringBytes: 4096)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        guard case .object(let list) = try top.need("materials") else {
            throw MapDecodeError(path: "materials", message: "expected an object { … } of materials by name")
        }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of materials.json") }
        guard list.count <= limits.materials else {
            throw MapDecodeError(path: "materials", message: "\(list.count) materials; a folder may have \(limits.materials)")
        }
        var out = ModelMaterials()
        for (name, value) in list {
            let path = "materials." + name
            guard validKey(name) else {
                throw MapDecodeError(path: path, message: "a material's name is 1–64 of A–Z a–z 0–9 _ - . (or model/material)")
            }
            var f = try JSONFields(value, path)
            var m = Material()
            if let t = try f.optString("texture") {
                guard validTexture(t) else { throw MapDecodeError(path: f.at("texture"), message: "a texture is a file in textures/ (name.png) or one of Bikar's (base:name.png)") }
                m.texture = t
            }
            if let h = try f.optString("color") {
                guard let c = colour(h) else { throw MapDecodeError(path: f.at("color"), message: "a colour is \"#rrggbb\"") }
                m.hex = h.lowercased()
                m.color = c
            }
            if f.value("roughness") != nil {
                let r = try f.number("roughness")
                guard r >= 0 && r <= 1 else { throw MapDecodeError(path: f.at("roughness"), message: "roughness is 0–1") }
                m.roughness = Float(r)
            }
            m.metal = try f.bool("metal", default: false)
            let g = try f.number("glow", default: 0)
            guard g >= 0 && g <= 4 else { throw MapDecodeError(path: f.at("glow"), message: "glow is 0–4") }
            m.glow = Float(g)
            m.doubleSided = try f.bool("doubleSided", default: false)
            if let b = f.value("build") {
                var g = try JSONFields(b, f.at("build"))
                let wall = try g.string("wall"), roof = try g.string("roof"), seed = try g.number("seed", default: 0)
                guard buildMaterials.contains(wall), buildMaterials.contains(roof) else {
                    throw MapDecodeError(path: g.at("wall"), message: "wall and roof are each one of \(buildMaterials.joined(separator: ", "))")
                }
                guard (0...1).contains(seed) else { throw MapDecodeError(path: g.at("seed"), message: "seed is 0–1") }
                if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of build (wall, roof, seed)") }
                m.build = Build(wall: wall, roof: roof, seed: Float(seed))
            }
            m.project = try readProjection(&f, m)
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a material") }
            out.materials[name] = m
        }
        return out
    }

    /// How a world projection's faces are drawn (`Projection.Space.world`): its picture, normal map, size, strength and
    /// bumps. Materials with the same look share it.
    public struct WorldLook: Hashable, Sendable {
        public var texture: String
        public var normal: String?
        public var tile: SIMD2<Float>
        public var contrast: Float
        public var bump: Float

        public init(texture: String, normal: String?, tile: SIMD2<Float>, contrast: Float, bump: Float) {
            self.texture = texture
            self.normal = normal
            self.tile = tile
            self.contrast = contrast
            self.bump = normal == nil ? 0 : bump
        }
    }

    /// How many world projections' looks a library (Bikar's own, or a map's) may have: a ride draws the base's and its
    /// map's, each in a place of its own (the app's `WorldSurfaces`).
    public static let worldLooksLimit = 16

    /// The world projections' looks, each once, in the order of their materials' names: the order the world gives them
    /// their places. Only the first `worldLooksLimit` are drawn.
    public var worldLooks: [WorldLook] {
        var out: [WorldLook] = []
        for (_, m) in materials.sorted(by: { $0.key < $1.key }) {
            guard let p = m.project, p.space == .world, let t = m.texture else { continue }
            let look = WorldLook(texture: t, normal: p.normal, tile: p.tile, contrast: p.contrast, bump: p.bump)
            if !out.contains(look) { out.append(look) }
        }
        return out
    }

    /// The place among `worldLooks` of a material's world projection; nil for any other material, or one past the limit.
    public func worldLook(_ m: Material) -> Int? {
        guard let p = m.project, p.space == .world, let t = m.texture else { return nil }
        let look = WorldLook(texture: t, normal: p.normal, tile: p.tile, contrast: p.contrast, bump: p.bump)
        return worldLooks.prefix(Self.worldLooksLimit).firstIndex(of: look)
    }

    /// The fields that say how a projected texture is laid (`Projection`), beside `"project": "box"`.
    public static let projectionFields = ["normal", "tile", "grain", "rotate", "contrast", "own", "bump"]

    /// A material's `project` and the fields that go with it, or nil without one (then none of them may be given).
    private static func readProjection(_ f: inout JSONFields, _ m: Material) throws -> Projection? {
        guard let how = try f.optString("project") else {
            for k in projectionFields where f.value(k) != nil {
                throw MapDecodeError(path: f.at(k), message: "goes with \"project\": \"box\" (a texture laid on by projection)")
            }
            return nil
        }
        guard let space = Projection.Space(rawValue: how) else {
            throw MapDecodeError(path: f.at("project"), message: "project is \"box\" (laid in the model's metres, each face the side of a box it faces most) or \"world\" (in the world's metres as it's drawn)")
        }
        guard m.texture != nil else { throw MapDecodeError(path: f.at("project"), message: "a projected material needs a texture to lay on") }
        guard m.build == nil else { throw MapDecodeError(path: f.at("project"), message: "a material is built of a building material (build) or takes a projected texture, not both") }
        var p = Projection(space: space)
        if space == .world {
            // A world projection lays the picture up each face as it's drawn: there's no model's axis to turn it by.
            for k in ["grain", "rotate"] where f.value(k) != nil {
                throw MapDecodeError(path: f.at(k), message: "\(k) goes with \"project\": \"box\" (a world projection lays the picture's height up each face)")
            }
        }
        if let n = try f.optString("normal") {
            guard validTexture(n) else { throw MapDecodeError(path: f.at("normal"), message: "a normal map is a file in textures/ (name.png) or one of Bikar's (base:name.png)") }
            p.normal = n
        }
        if let t = f.value("tile") {
            let path = f.at("tile")
            let pair: [Double]
            switch t {
            case .number(let d): pair = [d, d]
            case .array(let a) where a.count == 2: pair = try a.map { try JSONValue.number($0, path) }
            default: throw MapDecodeError(path: path, message: "tile is metres a copy covers: a number, or [across, along]")
            }
            guard pair.allSatisfy({ Projection.tiles.contains(Float($0)) }) else {
                throw MapDecodeError(path: path, message: "tile is \(Projection.tiles.lowerBound)–\(Projection.tiles.upperBound) m a copy")
            }
            p.tile = SIMD2(Float(pair[0]), Float(pair[1]))
        }
        if let g = try f.optString("grain") {
            guard let axis = Projection.Axis(rawValue: g) else { throw MapDecodeError(path: f.at("grain"), message: "grain is \"x\", \"y\" or \"z\": the model's axis the picture's height runs along") }
            p.grain = axis
        }
        let r = try f.number("rotate", default: 0)
        guard (-360...360).contains(r) else { throw MapDecodeError(path: f.at("rotate"), message: "rotate is degrees, −360 to 360") }
        p.rotate = Float(r)
        let c = try f.number("contrast", default: 1)
        guard Projection.contrasts.contains(Float(c)) else { throw MapDecodeError(path: f.at("contrast"), message: "contrast is 0–3") }
        p.contrast = Float(c)
        p.own = try f.bool("own", default: false)
        if p.own, m.hex != nil { throw MapDecodeError(path: f.at("own"), message: "own takes the picture's own colours: leave out color") }
        if f.value("bump") != nil {
            guard p.normal != nil else { throw MapDecodeError(path: f.at("bump"), message: "bump goes with a normal map (normal)") }
            let b = try f.number("bump")
            guard Projection.bumps.contains(Float(b)) else { throw MapDecodeError(path: f.at("bump"), message: "bump is 0–3") }
            p.bump = Float(b)
        }
        return p
    }

    /// The file, written the same way every time (sorted by name, colours in lower case).
    public func encoded() -> Data {
        var lines: [String] = []
        for name in materials.keys.sorted() {
            guard let m = materials[name] else { continue }
            var fields: [String] = []
            if let t = m.texture { fields.append("\"texture\": \"\(t)\"") }
            if let h = m.hex { fields.append("\"color\": \"\(h.lowercased())\"") }
            func n(_ x: Float) -> String { JSONValue.canonicalNumber((Double(x) * 1000).rounded() / 1000) }
            if let r = m.roughness { fields.append("\"roughness\": \(n(r))") }
            if m.metal { fields.append("\"metal\": true") }
            if m.glow > 0 { fields.append("\"glow\": \(n(m.glow))") }
            if m.doubleSided { fields.append("\"doubleSided\": true") }
            if let b = m.build { fields.append("\"build\": { \"wall\": \"\(b.wall)\", \"roof\": \"\(b.roof)\", \"seed\": \(JSONValue.canonicalNumber((Double(b.seed) * 10_000).rounded() / 10_000)) }") }
            if let p = m.project {
                fields.append("\"project\": \"\(p.space.rawValue)\"")
                if let normal = p.normal { fields.append("\"normal\": \"\(normal)\"") }
                fields.append(p.tile.x == p.tile.y ? "\"tile\": \(n(p.tile.x))" : "\"tile\": [\(n(p.tile.x)), \(n(p.tile.y))]")
                if p.grain != .y { fields.append("\"grain\": \"\(p.grain.rawValue)\"") }
                if p.rotate != 0 { fields.append("\"rotate\": \(n(p.rotate))") }
                if p.contrast != 1 { fields.append("\"contrast\": \(n(p.contrast))") }
                if p.own { fields.append("\"own\": true") }
                if p.normal != nil, p.bump != 1 { fields.append("\"bump\": \(n(p.bump))") }
            }
            lines.append("    \"\(name)\": { " + fields.joined(separator: ", ") + (fields.isEmpty ? "}" : " }"))
        }
        return Data(("{\n  \"materials\": {\n" + lines.joined(separator: ",\n") + "\n  }\n}\n").utf8)
    }
}
