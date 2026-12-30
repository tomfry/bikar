import Foundation

/// The shaders' look numbers: the lighting, the ground's detail, built things' grain, the neon grid, the road's
/// patterns and lines, the water's shallows, the sky's stars and aurora, and the building materials' table and mortar,
/// spliced into the shaders' text when their materials are made. Base/theme.json fills it in place of the numbers
/// written in the shaders. So far it holds `build`, the building materials' photographs, `road`, the roads', `lake`, a lake's water, and
/// `tints`, some of the shaders' own colours; any other field in it is a warning, as any field this version doesn't know is.
extension MapTheme {
    public struct Shading: Hashable, Sendable {
        /// The building materials in photographs (`build`); nil without the field.
        public var build: BuildPhotos?
        /// The roads' surfaces in photographs (`road`); nil without the field.
        public var road: RoadPhotos?
        /// The body of a lake's water (`lake`), where it's marked as a lake's; nil: the sea's.
        public var lake: UInt32?
        /// Faces turned from the sun (`shade`), where the ride draws the sun's shadows.
        public var shade = Shade()
        public struct Shade: Hashable, Sendable {
            /// The share of the sky's light added to a face turned right away from a high clear sun: 0 none, 1 as much again.
            public var lift = 1.6
            /// How far that light is the ground's colour (what the bright ground in front of a wall throws at it), 0–1.
            public var bounce = 0.3
            /// How dark the sun's shadows are under a high clear sun: the share of the light they take, 0–0.95.
            public var strength = 0.54
            /// The same under a low sun. As `strength` without it.
            public var lowStrength: Double?
            /// How much of `lift` a face under a roof gets (a gallery's wall, a tunnel's): 0–1.
            public var cover = 0.0
            /// How much of the sky's light is laid in them (0–0.3): the blue of a shadow out of doors.
            public var sky = 0.03
            /// The same under a low sun (0–0.3): how violet a sunset's long shadows are. As `sky` without it.
            public var lowSky: Double?
            /// How soft their edges are, 0.5–8.
            public var soft = 2.5
            /// How much of the sun a hill takes from the ground in its shade, 0–1: under 1, its grass still reads as grass.
            public var hill = 1.0
            /// How much of the sky's blue the walls of a real city don't take in the shade under a high clear sun, 0–1: what lights
            /// them there is mostly the street and the walls across it (`Tint.wallShade`). As bright either way.
            public var walls = 0.0
            /// The same for what's built into a hillside out in the country (an avalanche gallery's concrete and stone), 0–1.
            public var hillside = 0.0
            public init(lift: Double = 1.6, bounce: Double = 0.3) { self.lift = lift; self.bounce = bounce }
        }
        /// How riders take the light (`riders`).
        public var riders = RiderShading()
        /// The street by night (`night`, MapTheme+Night.swift).
        public var night = NightShading()
        /// The shaders' own colours (`tints`), by name; one left out is as `Tint.standard` has it.
        public var tints: [Tint: [Double]] = [:]
        public init(build: BuildPhotos? = nil, lake: UInt32? = nil, tints: [Tint: [Double]] = [:]) { self.build = build; self.lake = lake; self.tints = tints }

        /// A tint's red, green and blue: linear light or multipliers, not screen colours, so they may be over 1 (or, for
        /// what's added or taken by how dry the turf is, under 0).
        public func tint(_ t: Tint) -> [Double] { tints[t] ?? t.standard }

        /// A colour the shaders draw with, by its name in `shading.tints`.
        public enum Tint: String, CaseIterable, Hashable, Sendable {
            /// How open ground changes as it dries: bare ground, and turf.
            case dryGround = "dry-ground", dryTurf = "dry-turf"
            /// Steep rock turned from the sun, and to it.
            case rockShade = "rock-shade", rockSun = "rock-sun"
            /// And close by, where the sunlit ground before it lights its shade.
            case rockBounce = "rock-bounce"
            /// The red rock's beds, over the rock's own colour, and the stones and the turf of a slope that's some of each.
            case bedCream = "bed-cream", bedCoral = "bed-coral", bedRed = "bed-red", bedViolet = "bed-violet", scree, turf
            /// Open desert's sand, over its own colour: in the hollows, and on the crests.
            case sandDeep = "sand-deep", sandPale = "sand-pale"
            /// Snow, and what the sky makes of it where it's turned from the sun.
            case snow, snowShade = "snow-shade", snowSun = "snow-sun"
            /// Rock above the snow line, turned from the sun (the snow round it lights it) and to it.
            case highShade = "high-shade", highSun = "high-sun"
            /// The grid country's light: its lines, every fifth, and what runs along them.
            case gridLine = "grid-line", gridWide = "grid-wide", gridPulse = "grid-pulse"
            /// Its road's rails in the wet-black tarmac: the left one's and the right one's.
            case railLeft = "rail-left", railRight = "rail-right"
            /// The streets: the white of the paint on a road, what dust adds to tarmac at its edges, a pavement's flags, and
            /// its kerbstones over the flags' colour.
            case roadPaint = "road-paint", roadDust = "road-dust", pavement, kerbstone
            /// The leaves along a road under trees, a street's manhole covers, and the sand blown over a road by the sea.
            case roadLeaf = "road-leaf", roadIron = "road-iron", roadSand = "road-sand"
            /// What lights a city's walls in the shade in place of the sky's blue (`Shade.walls`; only its hue counts).
            case wallShade = "wall-shade"
            /// The aurora: its green, and the violet at the heart of a band.
            case aurora, auroraHeart = "aurora-heart"
            /// The drawn sun's bottom and top, over the sun's own colour.
            case discLow = "disc-low", discHigh = "disc-high"
            /// The sea by depth, over how bright its water is: its shelf, its sandbars and its reefs.
            case seaShelf = "sea-shelf", seaSand = "sea-sand", seaReef = "sea-reef"
            /// The leaves of a tree's cards: those in shade, and those in the light (multipliers of the crown's own colour).
            case leafShade = "leaf-shade", leafSun = "leaf-sun"
            /// The inside of a crown, and the sun's light through a leaf (multipliers of the leaf's own colour).
            case leafDeep = "leaf-deep", leafThrough = "leaf-through"
            /// The leaves among a flowering spray's blossoms.
            case leafAmongFlowers = "leaf-among-flowers"
            /// How far trees of a kind differ in colour from each other, either way, and their leaves high in the mountains.
            case leafOwn = "leaf-own", leafHigh = "leaf-high"
            /// What a leaf's grey is by night, when the eye loses its green.
            case leafNight = "leaf-night"
            /// A waxy leaf's shine, of the sun's and the sky's light.
            case leafGloss = "leaf-gloss"
            /// What the sun lights on far peaks shows through their haze (of the sun's light).
            case farSun = "far-sun"
            /// The shaded side of far peaks, haze and all (a multiplier).
            case farShade = "far-shade"
            /// A blade of grass at its root and at its tip (multipliers of its own colour).
            case bladeRoot = "blade-root", bladeTip = "blade-tip"

            /// Bikar's own.
            public var standard: [Double] {
                switch self {
                case .dryGround: [0.32, 0.32, 0.32]
                case .dryTurf: [1.22, 0.59, -0.44]
                case .rockShade: [0.78, 0.87, 1.08]
                case .rockSun: [1.12, 1.02, 0.96]
                case .rockBounce: [1, 0.96, 0.9]
                case .bedCream: [1.08, 1.6, 1.35]
                case .bedCoral: [1.02, 0.92, 0.82]
                case .bedRed: [0.62, 0.33, 0.32]
                case .bedViolet: [0.5, 0.52, 1.15]
                case .scree: [0.29, 0.255, 0.21]
                case .turf: [0.11, 0.19, 0.04]
                case .sandDeep: [0.86, 0.66, 0.56]
                case .sandPale: [1.1, 1.1, 1.02]
                case .snow: [0.89, 0.92, 0.96]
                case .snowShade: [1.2, 1.16, 1.12]
                case .snowSun: [0.62, 0.66, 0.74]
                case .highShade: [4, 3.6, 2.9]
                case .highSun: [0.86, 0.75, 0.62]
                case .gridLine: [1, 0.095, 0.52]
                case .gridWide: [0.055, 0.84, 1]
                case .gridPulse: [0.75, 0.95, 1]
                case .railLeft: [0.98, 0.025, 0.42]
                case .railRight: [0.025, 0.7, 1]
                case .roadPaint: [0.84, 0.84, 0.81]
                case .roadDust: [0.3, 0.19, 0.06]
                case .roadLeaf: [0.12, 0.062, 0.02]
                case .roadIron: [0.05, 0.05, 0.055]
                case .roadSand: [0.56, 0.43, 0.27]
                case .pavement: [0.31, 0.29, 0.262]
                case .kerbstone: [1.12, 1.16, 1.24]
                case .wallShade: [1, 1, 1]
                case .aurora: [0.08, 1, 0.5]
                case .auroraHeart: [0.7, 0.15, 1]
                case .discLow: [1, 0.42, 0.62]
                case .discHigh: [1, 0.98, 0.7]
                case .seaShelf: [0.006, 0.48, 0.67]
                case .seaSand: [0.29, 0.96, 0.87]
                case .seaReef: [0.08, 0.28, 0.27]
                case .leafShade, .leafSun, .leafDeep, .leafHigh, .leafNight, .bladeRoot, .bladeTip, .farShade: [1, 1, 1]
                case .leafThrough: [0.5, 0.5, 0.5]
                case .leafAmongFlowers: [0.13, 0.26, 0.07]
                case .leafOwn, .leafGloss, .farSun: [0, 0, 0]
                }
            }
        }
    }

    /// `shading`, the top level's only.
    static func readShading(_ o: inout JSONFields, into t: inout MapTheme, issues: inout [MapIssue]) throws {
        var found: [MapIssue] = []
        try o.object("shading", &issues) { s in
            var out = Shading()
            out.build = try readBuildPhotos(&s, issues: &found)
            out.road = try readRoadPhotos(&s, issues: &found)
            out.lake = try s.colour("lake")
            try s.object("shade", &found) { c in
                out.shade.lift = try c.ranged("lift", 0, 4) ?? out.shade.lift
                out.shade.bounce = try c.ranged("bounce", 0, 1) ?? out.shade.bounce
                out.shade.strength = try c.ranged("strength", 0, 0.95) ?? out.shade.strength
                out.shade.lowStrength = try c.ranged("lowStrength", 0, 0.95) ?? out.shade.lowStrength
                out.shade.cover = try c.ranged("cover", 0, 1) ?? out.shade.cover
                out.shade.sky = try c.ranged("sky", 0, 0.3) ?? out.shade.sky
                out.shade.lowSky = try c.ranged("lowSky", 0, 0.3) ?? out.shade.lowSky
                out.shade.hill = try c.ranged("hill", 0, 1) ?? out.shade.hill
                out.shade.walls = try c.ranged("walls", 0, 1) ?? out.shade.walls
                out.shade.hillside = try c.ranged("hillside", 0, 1) ?? out.shade.hillside
                out.shade.soft = try c.ranged("soft", 0.5, 8) ?? out.shade.soft
            }
            out.riders = try readRiderShading(&s, issues: &found)
            out.night = try readNightShading(&s, issues: &found)
            try s.object("tints", &found) { c in
                for t in Shading.Tint.allCases {
                    guard let v = c.value(t.rawValue) else { continue }
                    let path = c.at(t.rawValue), list = try JSONValue.array(v, path)
                    let numbers = list.compactMap { n -> Double? in if case .number(let d) = n, (-4...4).contains(d) { d } else { nil } }
                    guard list.count == 3, numbers.count == 3 else { throw MapDecodeError(path: path, message: "must be three numbers from -4 to 4: red, green, blue") }
                    out.tints[t] = numbers
                }
            }
            t.shading = out
        }
        issues += found
    }
}

/// The building materials drawn from photographs (theme.json's `shading.build`; docs/textures.md): the walls and roofs a
/// house is built of (`"build": { "wall": "brick", "roof": "slate" }` in materials.json, and every village's houses)
/// take the photograph of their material instead of the drawn pattern, laid on in metres as the pattern is, courses
/// level. The house keeps its own colour (its village's style): the photograph is its detail over its own average
/// colour, as a ground layer's is, so far off, where the detail averages away, the house is its colour.
///
/// The photographs are one atlas, `photos`, of 4 × 4 tiles of 256 px, in the materials' order
/// (`ModelMaterials.buildMaterials`, brick at the top left, then across): each tile a 240 px repeat with 8 px of the same
/// picture wrapped round it, so its mipmaps never bleed into its neighbour's. `normals` is the same atlas of their
/// normal maps (DirectX's, green down). `Tools/textures/build_atlas.swift` lays both out. A material not in
/// `materials` keeps its drawn pattern.
public struct BuildPhotos: Hashable, Sendable {
    /// The colour atlas: `base:<name>.png` (Bikar's own), or a texture in the map's textures/.
    public var photos: String
    /// The normal maps' atlas, laid out the same; nil for none.
    public var normals: String?
    /// The materials that have a photograph, by name (`brick`, `stone-slab`…).
    public var materials: [String: BuildPhoto]

    public init(photos: String, normals: String? = nil, materials: [String: BuildPhoto] = [:]) {
        self.photos = photos; self.normals = normals; self.materials = materials
    }

    /// Tiles a side, and each tile's texels: its repeat and the picture wrapped round it.
    public static let grid = 4, tile = 256, pad = 8
    public static var inner: Int { tile - 2 * pad }
    /// The atlas's side, in texels.
    public static var side: Int { grid * tile }
}

/// One material's photograph: how big a copy is, and how it's laid over the house's colour.
public struct BuildPhoto: Hashable, Sendable {
    /// Metres one copy of the photograph covers, across the wall and up it.
    public var tile: Double = 2
    /// How strongly the photograph's detail shows: 0 none, 1 as photographed, up to 3.
    public var contrast: Double = 1
    /// How much of the photograph's own colour variation comes through (0: its light and shade only, in the house's
    /// colour; 1: its colours' differences too, a red brick's grey mortar).
    public var chroma: Double = 0.5
    /// How deep its normal map's bumps are, 0–3; 1 as made.
    public var bump: Double = 1
    /// How weathered it is: sun-faded patches and the rain's streaks down it, 0 (none) to 1.
    public var weather: Double = 0

    public init(tile: Double = 2, contrast: Double = 1, chroma: Double = 0.5, bump: Double = 1, weather: Double = 0) {
        self.tile = tile; self.contrast = contrast; self.chroma = chroma; self.bump = bump; self.weather = weather
    }
}

extension MapTheme {
    /// `shading.build`; nil without the field. Textures are Bikar's own (`base:`) or the map's (`textures`).
    static func readBuildPhotos(_ s: inout JSONFields, issues: inout [MapIssue]) throws -> BuildPhotos? {
        guard let v = s.value("build") else { return nil }
        var b = try JSONFields(v, s.at("build"))
        func texture(_ key: String) throws -> String? {
            guard let tex = try b.optString(key) else { return nil }
            guard tex.hasPrefix(ModelMaterials.basePrefix) || MapWad.isName(tex.dropLast(4)) && tex.hasSuffix(".png") else {
                throw MapDecodeError(path: b.at(key), message: "“\(tex)” isn't a texture: a .png in textures/, or one of Bikar's own (base:)")
            }
            return tex
        }
        guard let photos = try texture("photos") else {
            throw MapDecodeError(path: b.at("photos"), message: "is needed: the atlas of the materials' photographs")
        }
        var out = BuildPhotos(photos: photos, normals: try texture("normals"))
        if let mv = b.value("materials") {
            let mpath = b.at("materials")
            guard case .object(let d) = mv else { throw MapDecodeError(path: mpath, message: "expected an object { … }, found \(mv.kindName)") }
            for name in d.keys.sorted() {
                guard ModelMaterials.buildMaterials.contains(name) else {
                    throw MapDecodeError(path: "\(mpath).\(name)", message: "isn't a building material (\(ModelMaterials.buildMaterials.joined(separator: ", ")))")
                }
                var m = try JSONFields(d[name]!, "\(mpath).\(name)")
                var p = BuildPhoto()
                p.tile = try m.ranged("tile", 0.1, 50) ?? p.tile
                p.contrast = try m.ranged("contrast", 0, 3) ?? p.contrast
                p.chroma = try m.ranged("chroma", 0, 1) ?? p.chroma
                p.bump = try m.ranged("bump", 0, 3) ?? p.bump
                p.weather = try m.ranged("weather", 0, 1) ?? p.weather
                for k in m.unknownKeys() { issues.append(.warning("theme.json \(m.at(k))", "isn't a field of a building material's photograph; it's ignored")) }
                out.materials[name] = p
            }
        }
        for k in b.unknownKeys() { issues.append(.warning("theme.json \(b.at(k))", "isn't a field of shading.build; it's ignored")) }
        return out
    }
}
