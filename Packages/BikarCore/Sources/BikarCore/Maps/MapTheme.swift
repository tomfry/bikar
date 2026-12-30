import Foundation
#if canImport(simd)
import simd
#endif

/// A map's look: `theme.json` in a `.bikarwad` (AGENTS.md, "theme.json"). Every field is optional; what's left out
/// comes from the base scenery of the map's regions. Colours are kept as `0xRRGGBB` (sRGB), as written.
///
/// What the app draws from it: the fixed time of day and weather (`WorldPlan`); the sky, sun, ambient light, the fog's
/// colour (its own beside the horizon's), near edge and distance, and the water's colour, glow and pace (`apply(to:)`,
/// on the world's atmosphere); the ground's and road's colours (`WorldModel`), their textures and the road's edge line
/// (`MapPlacements.surfaces`, on the world's materials); `pixelArt` on all the map's textures; and the soundtrack's mood.
public struct MapTheme: Hashable, Sendable {
    /// The times of day the map is ridden at (`time`: one, or a list of them): empty, whichever the rider chooses (`any`).
    public var timesOfDay: [TimeOfDay] = []
    /// The weather it's ridden in (`weather`, one or a list): empty, whichever the rider chooses.
    public var weathers: [Weather] = []
    /// The one time of day it fixes, if it allows only one.
    public var time: TimeOfDay? {
        get { timesOfDay.count == 1 ? timesOfDay[0] : nil }
        set { timesOfDay = newValue.map { [$0] } ?? [] }
    }
    /// The one weather it fixes, if it allows only one.
    public var weather: Weather? {
        get { weathers.count == 1 ? weathers[0] : nil }
        set { weathers = newValue.map { [$0] } ?? [] }
    }
    public var pixelArt = false
    public var sky = Sky()
    public var sun = Sun()
    public var ambient = Light()
    public var fog = Fog()
    public var ground = Surface()
    public var road = Surface()
    public var water = Water()
    public var music: Music?
    /// Stretches of a route with a look of their own (`MapThemeZones.swift`).
    public var zones: [Zone] = []
    /// The skin (skins/<name>.json) the rider wears on this map, unless they keep their own kit.
    public var youWear: String?
    /// The ground's own scenery (the trees, plants and rocks Bikar scatters over the country), kind by kind: the map's
    /// own model in place of Bikar's, or nil for nothing there (`"none"`). Keyed by `Plants.kinds`; a kind left out is
    /// Bikar's own. The top level's only.
    public var plants: [String: String?] = [:]

    // Bikar's own look as data: the blocks Base/theme.json fills with the defaults every map falls back on, which a
    // map's theme may give too. The top level's only, each read in a file of its own. `textures`, `biomes`, `rain` and
    // `worlds` are empty blocks for now: nothing draws from them yet.
    /// The engine's own textures, slot by slot (`textures`: MapTheme+Textures.swift).
    public var textureSlots = TextureSlots()
    /// Each time of day's sky, light and fog (`times`), rain's (`rain`), the other worlds' skies (`worlds`) and the
    /// camera's post-processing (`post`): MapTheme+Times.swift.
    public var times = Times()
    public var rain = Rain()
    public var worlds = WorldPresets()
    public var post = Post()
    /// Each country's ground, verge and road colours (`biomes`: MapTheme+Biomes.swift).
    public var biomes = Biomes()
    /// The shaders' look numbers (`shading`: MapTheme+Shading.swift).
    public var shading = Shading()

    public struct Sky: Hashable, Sendable {
        public var zenith: UInt32?
        public var horizon: UInt32?
        public var stars: Bool?
        /// How much cloud drifts over (0–1); without it, the weather's.
        public var clouds: Double?
        /// A picture wrapped round the horizon (a painted skyline), by file name in textures/.
        public var texture: String?
        /// Degrees above the horizon its top row reaches (2–90).
        public var height: Double?
    }

    public struct Sun: Hashable, Sendable {
        public var color: UInt32?
        /// 0–2.
        public var strength: Double?
        /// Degrees above the horizon.
        public var height: Double?
        /// The direction it shines from, degrees clockwise from north.
        public var from: Double?
        /// A round sun or the arcade's striped one, with the skies that go with it (`SkyLook`; the top level's only).
        public var disc: Disc?
        /// The sun (and the moon) drawn square, as a block-built world's is (the top level's only).
        public var square = false
    }

    public struct Light: Hashable, Sendable {
        public var color: UInt32?
        public var strength: Double?
    }

    public struct Fog: Hashable, Sendable {
        public var color: UInt32?
        public var near: Double?
        /// Where it's all but closed, metres.
        public var far: Double?
    }

    public struct Surface: Hashable, Sendable {
        public var color: UInt32?
        /// The road's edge line.
        public var edge: UInt32?
        /// The road's glowing lines along its edges (instead of the power zones' colours).
        public var lines: UInt32?
        /// A texture in textures/, by file name.
        public var texture: String?
        /// The metres one copy of the texture covers.
        public var tile: Double?
        /// The ground built of blocks (`ground.blocks`; the top level's only).
        public var blocks: Blocks?
        /// The ground drawn in photographs by steepness (`ground.layers`, MapTheme+GroundLayers.swift; the top level's only).
        public var layers: [GroundLayer]?
        /// The ground drawn in photographs by what it is (`ground.kinds`, MapTheme+GroundKinds.swift; the top level's
        /// only): Base/theme.json's for Bikar's own worlds, which a map's may replace kind by kind.
        public var kinds: GroundKinds?
    }

    /// The ground drawn as blocks (theme.json's `ground.blocks`): its heights held level over each square of `size`
    /// metres and snapped to steps of `step` (as the world draws them, so a cube's step is its size), each block with
    /// upright sides down to its neighbours, the texture on its top and `side` on its sides.
    public struct Blocks: Hashable, Sendable {
        /// Metres across a block, 2–32.
        public var size: Double = 4
        /// Metres between steps as drawn (the world draws heights twice as tall as they are), 0.25–64: `size` if nil.
        public var step: Double?
        /// The sides' texture in textures/ (the ground's own texture, on its side, if nil), and the metres a copy covers
        /// (`step`, if nil: one copy a block).
        public var side: String?
        public var sideTile: Double?
        /// The blocks' textures drawn in their own colours, each block a shade of `ground.color` (a mid grey without
        /// one), rather than times the country's colours.
        public var own = false
        /// Under `own`: how much of its fields' colours (wheat, plough, hay, the hedges between them) the farmland's turf
        /// takes, 0 (none: the turf all one) to 1.
        public var fields: Double = 0
        /// The map's own plants stand at their models' size, not a little larger or smaller each, so what's modelled in
        /// blocks keeps to the grid.
        public var whole = false
        /// Blocks of stone (on steep ground, and down a side from `deep` under its top), of sand (by the water, up to
        /// `above` over it) and of snow (above the snow line), each with textures of its own, in their own colours.
        public var stone: Kind?
        public var sand: Kind?
        public var snow: Kind?

        /// A kind of block: its top's texture, its sides' (the top's if nil) and the metres a copy covers (a block's
        /// `size`, if nil), and where it goes.
        public struct Kind: Hashable, Sendable {
            public var top: String
            public var side: String?
            public var tile: Double?
            /// Stone: the smooth ground's steepness from which a block is stone (0 level, 1 sheer), and the metres under
            /// a block's top from which its sides are stone (nil: only on steep ground).
            public var steep: Double?
            public var deep: Double?
            /// Sand: the metres over a lake's (or the sea's) water up to which a block beside it is sand.
            public var above: Double?

            public init(top: String, side: String? = nil, tile: Double? = nil, steep: Double? = nil, deep: Double? = nil, above: Double? = nil) {
                self.top = top; self.side = side; self.tile = tile; self.steep = steep; self.deep = deep; self.above = above
            }

            var textures: [String] { [top, side].compactMap { $0 } }
        }

        public init(size: Double = 4, step: Double? = nil, side: String? = nil, sideTile: Double? = nil) {
            self.size = size; self.step = step; self.side = side; self.sideTile = sideTile
        }

        /// Metres between steps.
        public var stepHeight: Double { step ?? size }

        /// Every texture the kinds name.
        var kindTextures: [String] { [stone, sand, snow].compactMap { $0 }.flatMap(\.textures) }
    }

    /// The kinds of the ground's own scenery a map can change (`plants`): Bikar's own models' names (`base:<kind>`).
    public enum Plants {
        public static let kinds = ["pine", "pine-snow", "fir", "broadleaf-tree", "autumn-tree", "birch", "poplar", "willow",
                                   "olive", "cypress", "palm", "cactus", "dead-tree", "bush", "fern", "reeds", "hay-bale",
                                   "rock", "boulder", "snow-rock", "mars-rock", "mars-boulder", "deer"]
    }

    public struct Water: Hashable, Sendable {
        public var color: UInt32?
        /// Above 0, it gives light (lava), 0–4.
        public var glow: Double?
        public var flow: Double?
    }

    /// The generated soundtrack's mood.
    public enum Music: String, CaseIterable, Hashable, Sendable { case bright, driving, dark, spacey }

    public init() {}

    /// The rider can't choose the time of day (the map fixes it).
    public var fixesTime: Bool { time != nil }

    public static let maxBytes = 64 * 1024
}

// MARK: - Reading

extension MapTheme {
    /// A `time` or a `weather` (theme.json's, or a route's in map.json): one of them, `any` (or left out: empty, the rider
    /// chooses), or a list of those it may be (`["sunset", "night"]`).
    static func allowed<T: Equatable>(_ o: inout JSONFields, _ key: String, _ make: (String) -> T?, _ options: String) throws -> [T] {
        guard let v = o.value(key) else { return [] }
        if case .string(let s) = v {
            if s == "any" { return [] }
            guard let x = make(s) else { throw MapDecodeError(path: o.at(key), message: "“\(s)” isn't \(options)") }
            return [x]
        }
        let names = try JSONValue.list(v, o.at(key), JSONValue.string)
        var out: [T] = []
        for (i, s) in names.enumerated() {
            guard let x = make(s) else { throw MapDecodeError(path: "\(o.at(key))[\(i)]", message: "“\(s)” isn't \(options)") }
            if !out.contains(x) { out.append(x) }
        }
        guard !out.isEmpty else { throw MapDecodeError(path: o.at(key), message: "lists none (leave it out, or say \"any\")") }
        return out
    }

    /// Reads theme.json. Values out of range, colours that aren't `#rrggbb` and textures not in the map are errors;
    /// unknown fields are warnings. `textures` is the map's texture file names (`ground.png`); `routes`, its routes'
    /// ids, which every zone's `route` must be (not checked when nil).
    public static func read(_ data: Data, textures: Set<String>, routes: Set<String>? = nil, path: String = "theme.json") -> (MapTheme?, [MapIssue]) {
        var issues: [MapIssue] = []
        guard data.count <= maxBytes else { return (nil, [.error(path, "is \(data.count.formatted()) bytes; at most \(maxBytes.formatted())")]) }
        let v: JSONValue
        do { v = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 8, values: 6000, stringBytes: 256)) } catch {
            return (nil, [.error(path, "isn't valid JSON (\(error))")])
        }
        var t = MapTheme()
        do {
            var o = try JSONFields(v, "")
            t.timesOfDay = try allowed(&o, "time", TimeOfDay.init(rawValue:), "sunrise, day, sunset, night or any")
            t.weathers = try allowed(&o, "weather", Weather.init(rawValue:), "clear, rain or any")
            t.pixelArt = try o.bool("pixelArt", default: false)
            if let you = try o.optString("youWear") {
                guard MapWad.isName(you) else { throw MapDecodeError(path: "youWear", message: "“\(you)” isn't a skin's name") }
                t.youWear = you
            }
            try readLook(&o, into: &t, textures: textures, issues: &issues)
            try readPlants(&o, into: &t, issues: &issues)
            try readZones(&o, into: &t, textures: textures, routes: routes, issues: &issues)
            // The blocks Bikar's own theme fills, each in its own file.
            try readTextureSlots(&o, into: &t, issues: &issues)
            try readTimes(&o, into: &t, issues: &issues)
            try readBiomes(&o, into: &t, issues: &issues)
            try readShading(&o, into: &t, issues: &issues)
            if t.zones.contains(where: { $0.look.ground.blocks != nil }) {
                throw MapDecodeError(path: "zones", message: "ground.blocks is the whole map's: give it at the top level, not in a zone")
            }
            if t.zones.contains(where: { $0.look.sun.disc != nil }) {
                throw MapDecodeError(path: "zones", message: "sun.disc is the whole map's: give it at the top level, not in a zone")
            }
            if t.zones.contains(where: { $0.look.sun.square }) {
                throw MapDecodeError(path: "zones", message: "sun.square is the whole map's: give it at the top level, not in a zone")
            }
            if t.zones.contains(where: { $0.look.ground.layers != nil }) {
                throw MapDecodeError(path: "zones", message: "ground.layers is the whole map's: give it at the top level, not in a zone")
            }
            if t.ground.layers != nil && t.ground.blocks != nil {
                throw MapDecodeError(path: "ground.layers", message: "is the smooth ground's: a ground of blocks has its own kinds (blocks.stone, sand, snow)")
            }
            if t.zones.contains(where: { $0.look.ground.kinds != nil }) {
                throw MapDecodeError(path: "zones", message: "ground.kinds is the whole map's: give it at the top level, not in a zone")
            }
            if let k = t.ground.kinds, !k.none, t.ground.texture != nil || t.ground.layers != nil || t.ground.blocks != nil {
                throw MapDecodeError(path: "ground.kinds", message: "is the smooth ground's own photographs: a ground with a texture, layers or blocks of its own doesn't draw them")
            }
            for k in o.unknownKeys() { issues.append(.warning("\(path) \(k)", "isn't a field this version of Bikar knows; it's ignored")) }
        } catch let e as MapDecodeError {
            issues.append(.error("\(path) \(e.path)".trimmingCharacters(in: .whitespaces), e.message))
            return (nil, issues)
        } catch {
            issues.append(.error(path, "\(error)"))
            return (nil, issues)
        }
        return (t, issues)
    }

    /// The look's fields (the top level's, or a zone's): sky, sun, ambient, fog, ground, road, water and music.
    static func readLook(_ o: inout JSONFields, into t: inout MapTheme, textures: Set<String>, issues: inout [MapIssue]) throws {
        if let s = try o.optString("music") {
            guard let m = Music(rawValue: s) else { throw MapDecodeError(path: o.at("music"), message: "“\(s)” isn't bright, driving, dark or spacey") }
            t.music = m
        }
        func texture(_ f: inout JSONFields, _ key: String) throws -> String? {
            guard let tex = try f.optString(key) else { return nil }
            guard textures.contains(tex) else { throw MapDecodeError(path: f.at(key), message: "“\(tex)” isn't in textures/") }
            return tex
        }
        try o.object("sky", &issues) { f in
            t.sky.zenith = try f.colour("zenith")
            t.sky.horizon = try f.colour("horizon")
            t.sky.stars = try f.value("stars").map { try JSONValue.bool($0, f.at("stars")) }
            t.sky.clouds = try f.ranged("clouds", 0, 1)
            t.sky.texture = try texture(&f, "texture")
            t.sky.height = try f.ranged("height", 2, 90)
        }
        try o.object("sun", &issues) { f in
            t.sun.color = try f.colour("color")
            t.sun.strength = try f.ranged("strength", 0, 2)
            t.sun.height = try f.ranged("height", 0, 90)
            t.sun.from = try f.ranged("from", 0, 360)
            t.sun.disc = try readDisc(&f)
            t.sun.square = try f.bool("square", default: false)
        }
        try o.object("ambient", &issues) { f in
            t.ambient.color = try f.colour("color")
            t.ambient.strength = try f.ranged("strength", 0, 2)
        }
        try o.object("fog", &issues) { f in
            t.fog.color = try f.colour("color")
            t.fog.near = try f.ranged("near", 0, 20_000)
            t.fog.far = try f.ranged("far", 20, 50_000)
            if let n = t.fog.near, let x = t.fog.far, n >= x { throw MapDecodeError(path: f.at("near"), message: "must be nearer than far") }
        }
        for key in ["ground", "road"] {
            var s = Surface()
            // The blocks' own issues, and their kinds', kept apart while the surface's are being gathered.
            var inner: [MapIssue] = []
            var kindIssues: [MapIssue] = []
            try o.object(key, &issues) { f in
                s.color = try f.colour("color")
                if key == "road" {
                    s.edge = try f.colour("edge")
                    s.lines = try f.colour("lines")
                }
                s.texture = try texture(&f, "texture")
                s.tile = try f.ranged("tile", 0.25, 1000)
                if key == "ground" {
                    s.layers = try readGroundLayers(&f, textures: textures, issues: &inner)
                    s.kinds = try readGroundKinds(&f, textures: textures, issues: &inner)
                    try f.object("blocks", &inner) { b in
                        var k = Blocks()
                        k.size = try b.ranged("size", 2, 32) ?? k.size
                        k.step = try b.ranged("step", 0.25, 64)
                        k.side = try texture(&b, "side")
                        k.sideTile = try b.ranged("sideTile", 0.25, 1000)
                        k.own = try b.bool("own", default: false)
                        k.fields = try b.ranged("fields", 0, 1) ?? 0
                        k.whole = try b.bool("whole", default: false)
                        // A kind of block: its textures, and where it goes (`steep` and `deep` for stone, `above` for sand).
                        func kind(_ name: String, _ read: (inout JSONFields, inout Blocks.Kind) throws -> Void) throws -> Blocks.Kind? {
                            var out: Blocks.Kind?
                            try b.object(name, &kindIssues) { g in
                                guard let top = try texture(&g, "top") else { throw MapDecodeError(path: g.at("top"), message: "is needed: the texture on its blocks' tops") }
                                var c = Blocks.Kind(top: top, side: try texture(&g, "side"), tile: try g.ranged("tile", 0.25, 1000))
                                try read(&g, &c)
                                out = c
                            }
                            return out
                        }
                        k.stone = try kind("stone") { g, c in
                            c.steep = try g.ranged("steep", 0, 1) ?? 0.5
                            c.deep = try g.ranged("deep", 0.5, 200)
                        }
                        k.sand = try kind("sand") { g, c in c.above = try g.ranged("above", 0, 20) ?? 2 }
                        k.snow = try kind("snow") { _, _ in }
                        s.blocks = k
                    }
                }
            }
            issues += inner + kindIssues
            if key == "ground" { t.ground = s } else { t.road = s }
        }
        try o.object("water", &issues) { f in
            t.water.color = try f.colour("color")
            t.water.glow = try f.ranged("glow", 0, 4)
            t.water.flow = try f.ranged("flow", 0, 4)
        }
    }

    /// `plants`: each of the ground's own kinds of scenery (`Plants.kinds`) it changes, to a model in models/ (by name)
    /// or `"none"`.
    static func readPlants(_ o: inout JSONFields, into t: inout MapTheme, issues: inout [MapIssue]) throws {
        guard let v = o.value("plants") else { return }
        guard case .object(let pairs) = v else { throw MapDecodeError(path: "plants", message: "must be an object: a kind and its model") }
        for (kind, value) in pairs.sorted(by: { $0.key < $1.key }) {
            guard Plants.kinds.contains(kind) else {
                issues.append(.warning("theme.json plants.\(kind)", "isn't a kind of the ground's scenery (\(Plants.kinds.joined(separator: ", "))); it's ignored"))
                continue
            }
            let model = try JSONValue.string(value, "plants.\(kind)")
            if model == "none" {
                t.plants[kind] = .some(nil)
            } else {
                guard MapWad.isName(model) else { throw MapDecodeError(path: "plants.\(kind)", message: "“\(model)” isn't a model's name in models/ (or \"none\")") }
                t.plants[kind] = .some(model)
            }
        }
    }

    /// Every texture the theme names (its sky's, ground's and road's, and its zones').
    public var textures: Set<String> {
        var out = Set([sky.texture, ground.texture, ground.blocks?.side, road.texture].compactMap { $0 })
        out.formUnion(ground.blocks?.kindTextures ?? [])
        out.formUnion(ground.layers?.flatMap(\.textures) ?? [])
        out.formUnion(ground.kinds?.textures ?? [])
        for z in zones { out.formUnion(z.look.textures) }
        return out
    }

    /// The textures it draws as ground (they may be 2048 px) and as sky pictures (strips round the horizon).
    public var groundTextures: Set<String> {
        Set(([ground.texture, ground.blocks?.side] + zones.map(\.look.ground.texture)).compactMap { $0 } + (ground.blocks?.kindTextures ?? [])
            + (ground.layers?.flatMap(\.textures) ?? []) + (ground.kinds?.textures ?? []))
    }

    /// The models in models/ its `plants` name.
    public var plantModels: Set<String> { Set(plants.values.compactMap { $0 }) }
    public var skyTextures: Set<String> { Set(([sky.texture] + zones.map(\.look.sky.texture)).compactMap { $0 }) }
}

extension JSONFields {
    /// A nested object, if present, read by `body`; its unknown keys are warnings.
    mutating func object(_ key: String, _ issues: inout [MapIssue], _ body: (inout JSONFields) throws -> Void) throws {
        guard let v = value(key) else { return }
        var f = try JSONFields(v, at(key))
        try body(&f)
        for k in f.unknownKeys() { issues.append(.warning("theme.json \(f.at(k))", "isn't a field this version of Bikar knows; it's ignored")) }
    }

    /// `"#rrggbb"`, as 0xRRGGBB.
    mutating func colour(_ key: String) throws -> UInt32? {
        guard let s = try optString(key) else { return nil }
        guard let c = MapColour.parse(s) else { throw MapDecodeError(path: at(key), message: "“\(s)” isn't a colour: write it as \"#rrggbb\"") }
        return c
    }

    /// A number in a range, if present.
    mutating func ranged(_ key: String, _ lo: Double, _ hi: Double) throws -> Double? {
        guard let v = value(key) else { return nil }
        let x = try JSONValue.number(v, at(key))
        guard x >= lo && x <= hi else {
            throw MapDecodeError(path: at(key), message: "\(JSONValue.canonicalNumber(x)) is outside \(JSONValue.canonicalNumber(lo))–\(JSONValue.canonicalNumber(hi))")
        }
        return x
    }
}

/// `#rrggbb` colours in map files.
public enum MapColour {
    public static func parse(_ s: String) -> UInt32? {
        let b = Array(s.utf8)
        guard b.count == 7, b[0] == UInt8(ascii: "#") else { return nil }
        guard b.dropFirst().allSatisfy({ (48...57).contains($0) || (97...102).contains($0) || (65...70).contains($0) }) else { return nil }
        return UInt32(String(s.dropFirst()), radix: 16)
    }

    public static func hex(_ c: UInt32) -> String { String(format: "#%06x", c & 0xFF_FFFF) }
}

// MARK: - Drawing it

extension MapTheme {
    /// Puts the theme's sky, light, fog and water on a world's atmosphere (made for its time of day and weather).
    public func apply(to a: inout Atmosphere) {
        let lin = { (c: UInt32) in Atmosphere.lin(c) }
        if let z = sky.zenith { a.zenith = lin(z) }
        if let h = sky.horizon ?? fog.color { a.horizon = lin(h); a.ground = lin(h) * 0.35 }
        // A fog colour of its own beside the horizon's: the world fades into it, and the sky does too, just above the
        // horizon (so the far ground and the sky meet without a line).
        if sky.horizon != nil, let f = fog.color { a.fogColor = lin(f); a.ground = lin(f) * 0.35 }
        // Its own colours blend evenly: the band between was drawn for Bikar's.
        if sky.zenith != nil || sky.horizon != nil || fog.color != nil { a.bow = .zero }
        // A sky or a fog of its own: the world fades straight into it.
        if sky.horizon != nil || fog.color != nil { a.distance = a.fogColor ?? a.horizon }
        if let n = fog.near { a.fogNear = Float(n) } else if fog.far != nil { a.fogNear = 0 }
        if let f = water.flow { a.waterFlow = Float(f) }
        if let stars = sky.stars { a.stars = stars ? max(a.stars, 1) : 0 }
        if let c = sky.clouds { a.clouds = Float(c) }
        if sun.color != nil || sun.strength != nil {
            let base = sun.color.map(lin) ?? a.sunColor / max(a.sunColor.max(), 1e-4)
            a.sunColor = base * Float(sun.strength ?? 1)
            // The disc takes its colour; so does the sky's glow round it, kept as soft as the built-in skies' (it tints
            // the fog toward the sun too).
            if let c = sun.color { a.disc = lin(c) * 3; a.glow = lin(c) * Float(0.25 * min(sun.strength ?? 1, 1)) }
        }
        if sun.height != nil || sun.from != nil {
            let current = a.sunDir
            let elevation = sun.height.map { Float($0 * .pi / 180) } ?? asin(min(max(current.y, -1), 1))
            let azimuth = sun.from.map { Float($0 * .pi / 180) } ?? atan2(current.x, -current.z)
            a.sunDir = Atmosphere.direction(azimuth: azimuth, elevation: elevation)
        }
        if ambient.color != nil || ambient.strength != nil {
            let base = ambient.color.map(lin) ?? a.ambSky / max(a.ambSky.max(), 1e-4)
            let k = Float(ambient.strength ?? 1)
            a.ambSky = base * k
            a.ambGround = base * k * 0.6
        }
        if let far = fog.far {
            // The fog is about 95% closed at `far` metres (the shader's fog is 1 − e^(−density × distance) near the
            // ground), counted from where it begins (`near`).
            a.fogDensity = Float(3 / max(far - (fog.near ?? 0), 10))
            a.fogMax = max(a.fogMax, 0.98)
        }
        if let c = water.color { a.water = lin(c) }
        if let g = water.glow { a.waterGlow = Float(g) }
    }
}
