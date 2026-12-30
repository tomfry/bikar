import Foundation

/// The look of what the ride builds beside its roads by rule (`Base/verges.json`): the dry-stone walls, fences and hedges
/// along the fields, the rows of vines, the sea stacks off a coast, the avalanche galleries over a mountain road and the
/// outside of the warp tunnels. The engine only lays them along the ground (`RouteDressing`'s `FieldWalls`, `CountryProps`,
/// `SeaStacks`, `RoadGalleries` and `TunnelShell`); their colours, sizes and pieces are here.
///
/// ```json
/// { "walls": { "material": "rubble", "colours": { "temperate": ["#aeaa9c", "#989589"], … }, "foot": 0.7,
///              "height": 0.82, "wander": 0.07, "thick": 0.7, "batter": 0.08,
///              "cope": { "length": [0.26, 0.6], "height": [0.09, 0.24], "proud": 0.03, "shade": [0.84, 1.14] },
///              "ends": { "square": 0.45, "pier": 0.2, "low": 0.28, "stone": "base:rock", "stones": 4, "size": [0.12, 0.26] } },
///   "hedge": { "plant": "base:bush", "every": 0.8, "size": [0.95, 1.3], "tints": ["#ffffff"] },
///   "boundaries": { "every": 176, "wander": 84, "right": { "temperate": { "wall": 0.2, "fence": 0.18, "hedge": 0.4 }, … }, "left": { … } },
///   "vines": { … }, "stacks": { … }, "galleries": { … }, "tunnels": { … } }
/// ```
public struct VergeBook: Sendable, Equatable {
    /// A dry-stone wall: faces that lean in as they rise (`batter`), a row of uneven cope stones along the top, and ends
    /// that are either built square (a `pier` of bigger stones) or fallen away to a `low` heap with loose stones by it.
    public struct Walls: Sendable, Equatable {
        /// The building material its faces are drawn in (`ModelMaterials.buildMaterials`).
        public var material: String
        /// Its stones' colours by the country's flavour (linear), drifting from one to the next along a wall.
        public var colours: [String: [SIMD3<Float>]]
        /// How dark its foot is against its top, where damp and shade gather.
        public var foot: Float
        /// Its height without the cope, and how far that wanders up and down.
        public var height: Float
        public var wander: Float
        public var thick: Float
        public var batter: Float
        public var copeLength: ClosedRange<Float>
        public var copeHeight: ClosedRange<Float>
        /// How far the cope stands out either side.
        public var proud: Float
        public var copeShade: ClosedRange<Float>
        /// The share of ends built square, and how much taller than the wall their pier is.
        public var square: Float
        public var pier: Float
        public var low: Float
        /// The loose stones by a fallen end.
        public var stone: String
        public var stones: Int
        public var stoneSize: ClosedRange<Float>
    }

    /// A hedge: `plant`s every `every` metres.
    public struct Hedge: Sendable, Equatable {
        public var plant: String
        public var every: Float
        public var size: ClosedRange<Float>
        public var tints: [SIMD3<Float>]
    }

    /// The share of a country's stretches with each boundary; what's left is open.
    public struct Shares: Sendable, Equatable {
        public var wall: Float
        public var fence: Float
        public var hedge: Float
    }

    /// Where the fields' boundaries run: each side of a road cut into stretches about `every` metres long (their ends up
    /// to `wander` metres on), each of one kind.
    public struct Boundaries: Sendable, Equatable {
        public var every: Double
        public var wander: Double
        public var right: [String: Shares]
        public var left: [String: Shares]
    }

    /// Rows of vines: a `post` every `bay` metres, `plants` copies of `plant` between two, `size` across the row, up and
    /// along it, from `from` metres up.
    public struct Vines: Sendable, Equatable {
        public var post: String
        public var plant: String
        public var rows: Int
        public var row: Float
        public var bay: Float
        public var plants: Int
        public var length: Float
        public var from: Float
        public var size: SIMD3<Float>
        public var vary: Float
        public var tints: [SIMD3<Float>]
    }

    /// Sea stacks: one column of rock each, as wide as its `profile` says at each share of its height ([height, width]),
    /// `rough` with noise and stepped in `ledges`, dark (`wet`) at the water and grassed on top.
    public struct Stacks: Sendable, Equatable {
        /// The model whose `paint` faces its rock is drawn like (their projected texture).
        public var rock: String
        public var colours: [SIMD3<Float>]
        public var wet: SIMD3<Float>
        public var top: [SIMD3<Float>]
        public var rings: Int
        public var sides: Int
        public var profile: [SIMD2<Float>]
        public var rough: Float
        public var ledges: Float
        /// How deep it is for its width.
        public var oval: ClosedRange<Float>
        public var lean: Float

        /// How wide it is at `t` of its height (0–1).
        public func width(_ t: Float) -> Float {
            guard let first = profile.first, let last = profile.last else { return 1 }
            if t <= first.x { return first.y }
            for (a, b) in zip(profile, profile.dropFirst()) where t <= b.x {
                return a.y + (b.y - a.y) * (t - a.x) / max(b.x - a.x, 1e-4)
            }
            return last.y
        }
    }

    /// An avalanche gallery: concrete cast in lengths, its shares of light and dark, and the raised walkway either side of
    /// the road under its roof.
    public struct Galleries: Sendable, Equatable {
        /// The concrete's colour (linear), and what it's drawn as: `material` where it stands upright, `top` where it lies
        /// flat (`ModelMaterials.buildMaterials`).
        public var concrete: SIMD3<Float>
        public var material: String
        public var top: String
        /// How light the wall against the hill and the ceiling are against the concrete out in the daylight, and how dark
        /// the wall's foot is against the wall, where the damp gathers up to `damp` metres.
        public var wall: Float
        public var soffit: Float
        public var foot: Float
        public var damp: Float
        /// How high the walkways stand over the road (metres).
        public var walk: Float
        /// How far apart the joints between two lengths of a wing wall are (metres).
        public var joint: Float
        /// How light the road under the roof is against the same road outside.
        public var floor: Float
        /// How light that road is by the hill, against its open side, where the daylight comes in.
        public var away: Float = 1
        /// The kinds of gallery built (`GalleryDesign`), of which each takes one that suits where it stands; none: all plain.
        public var designs: [GalleryDesign] = []
    }

    /// The outside of a warp tunnel: panels round its tube with a raised collar every so often, and, where it runs along
    /// the ground, a bank of the ground's own earth against each side.
    public struct Tunnels: Sendable, Equatable {
        /// The panels' colour (linear) by country (a biome's name), and `other` for every country not given.
        public var panels: [String: SIMD3<Float>]
        /// How dark the lowest panels are against the top ones.
        public var low: Float
        /// The collars: how light against the panels, how far apart along the tube, how wide and how proud of it (metres).
        public var collar: Float
        public var every: Int
        public var width: Float
        public var proud: Float
        /// The bank: how high up the tube it lies over the road, and how far from the road's middle its foot is (metres).
        public var bank: Float
        public var out: Float

        public func panelColour(_ country: String) -> SIMD3<Float> { panels[country] ?? panels["other"] ?? .one }
    }

    public var walls: Walls
    public var hedge: Hedge
    public var boundaries: Boundaries
    public var vines: Vines
    public var stacks: Stacks
    public var galleries: Galleries
    public var tunnels: Tunnels

    public static let fileName = "verges.json"

    // MARK: Reading

    public static func read(_ data: Data) throws -> VergeBook {
        guard data.count <= 64 << 10 else { throw MapDecodeError(path: "", message: "verges.json is over 64 KB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 4_000, stringBytes: 128)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        let book = VergeBook(walls: try walls(&top), hedge: try hedge(&top), boundaries: try boundaries(&top), vines: try vines(&top), stacks: try stacks(&top),
                             galleries: try galleries(&top), tunnels: try tunnels(&top))
        try done(top, "walls, hedge, boundaries, vines, stacks, galleries, tunnels")
        return book
    }

    private static func done(_ f: JSONFields, _ fields: String) throws {
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't one of its fields (\(fields))") }
    }

    private static func object(_ f: inout JSONFields, _ key: String) throws -> JSONFields { try JSONFields(f.need(key), f.at(key)) }

    private static func number(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>) throws -> Float {
        let v = try f.number(key)
        guard ok.contains(v) else { throw outside(f.at(key), key, ok) }
        return Float(v)
    }

    private static func outside(_ path: String, _ key: String, _ ok: ClosedRange<Double>) -> MapDecodeError {
        MapDecodeError(path: path, message: "\(key) is \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
    }

    private static func whole(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Int>) throws -> Int {
        let v = try f.integer(key)
        guard ok.contains(v) else { throw MapDecodeError(path: f.at(key), message: "\(key) is \(ok.lowerBound)–\(ok.upperBound)") }
        return v
    }

    /// `[least, most]`.
    private static func range(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>) throws -> ClosedRange<Float> {
        let p = try f.point(key)
        guard ok.contains(p.x), ok.contains(p.y), p.x <= p.y else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is [least, most], within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return Float(p.x)...Float(p.y)
    }

    private static func colour(_ v: JSONValue, _ path: String) throws -> SIMD3<Float> {
        guard case .string(let hex) = v, let c = ModelMaterials.colour(hex) else { throw MapDecodeError(path: path, message: "a colour is \"#rrggbb\"") }
        return c
    }

    private static func colours(_ v: JSONValue, _ path: String) throws -> [SIMD3<Float>] {
        let list = try JSONValue.list(v, path, colour)
        guard (1...16).contains(list.count) else { throw MapDecodeError(path: path, message: "1–16 colours") }
        return list
    }

    private static func model(_ f: inout JSONFields, _ key: String) throws -> String {
        let name = try f.string(key)
        guard MapProps.validRef(name) else { throw MapDecodeError(path: f.at(key), message: "a model is \"base:<name>\"") }
        return name
    }

    /// One value for each flavour of country (`ForestBook.flavours`), all of them given.
    private static func byFlavour<T>(_ v: JSONValue, _ path: String, _ read: (JSONValue, String) throws -> T) throws -> [String: T] {
        var f = try JSONFields(v, path)
        var out: [String: T] = [:]
        for flavour in ForestBook.flavours { out[flavour] = try read(try f.need(flavour), f.at(flavour)) }
        try done(f, ForestBook.flavours.joined(separator: ", "))
        return out
    }

    private static func material(_ f: inout JSONFields, _ key: String) throws -> String {
        let name = try f.string(key)
        guard ModelMaterials.buildMaterials.contains(name) else {
            throw MapDecodeError(path: f.at(key), message: "isn't a building material (\(ModelMaterials.buildMaterials.joined(separator: ", ")))")
        }
        return name
    }

    private static func walls(_ top: inout JSONFields) throws -> Walls {
        var f = try object(&top, "walls")
        let material = try Self.material(&f, "material")
        let tints = try byFlavour(try f.need("colours"), f.at("colours"), colours)
        var cope = try object(&f, "cope"), ends = try object(&f, "ends")
        let out = Walls(
            material: material, colours: tints, foot: try number(&f, "foot", 0...1), height: try number(&f, "height", 0.3...3),
            wander: try number(&f, "wander", 0...0.3), thick: try number(&f, "thick", 0.2...0.8), batter: try number(&f, "batter", 0...0.2),
            copeLength: try range(&cope, "length", 0.1...4), copeHeight: try range(&cope, "height", 0.02...0.6),
            proud: try number(&cope, "proud", 0...0.1), copeShade: try range(&cope, "shade", 0.2...2),
            square: try number(&ends, "square", 0...1), pier: try number(&ends, "pier", 0...1), low: try number(&ends, "low", 0.05...3),
            stone: try model(&ends, "stone"), stones: try whole(&ends, "stones", 0...12), stoneSize: try range(&ends, "size", 0.02...1))
        try done(cope, "length, height, proud, shade")
        try done(ends, "square, pier, low, stone, stones, size")
        try done(f, "material, colours, foot, height, wander, thick, batter, cope, ends")
        return out
    }

    private static func hedge(_ top: inout JSONFields) throws -> Hedge {
        var f = try object(&top, "hedge")
        let out = Hedge(plant: try model(&f, "plant"), every: try number(&f, "every", 0.3...4), size: try range(&f, "size", 0.2...3),
                        tints: try colours(try f.need("tints"), f.at("tints")))
        try done(f, "plant, every, size, tints")
        return out
    }

    private static func boundaries(_ top: inout JSONFields) throws -> Boundaries {
        var f = try object(&top, "boundaries")
        func shares(_ v: JSONValue, _ path: String) throws -> Shares {
            var g = try JSONFields(v, path)
            func share(_ key: String) throws -> Float {
                let n = try g.number(key, default: 0)
                guard (0...1).contains(n) else { throw outside(g.at(key), key, 0...1) }
                return Float(n)
            }
            let s = Shares(wall: try share("wall"), fence: try share("fence"), hedge: try share("hedge"))
            guard s.wall + s.fence + s.hedge <= 1.0001 else { throw MapDecodeError(path: path, message: "the shares come to 1 at most") }
            try done(g, "wall, fence, hedge")
            return s
        }
        // The roadside lays them a 4 m length at a time, so the stretches start on whole lengths.
        let every = try whole(&f, "every", 40...1000), wander = try whole(&f, "wander", 0...996)
        guard every % 4 == 0, wander % 4 == 0, wander < every else {
            throw MapDecodeError(path: f.at("every"), message: "every and wander are whole numbers of 4 m lengths, wander the shorter")
        }
        let out = Boundaries(every: Double(every), wander: Double(wander),
                             right: try byFlavour(try f.need("right"), f.at("right"), shares), left: try byFlavour(try f.need("left"), f.at("left"), shares))
        try done(f, "every, wander, right, left")
        return out
    }

    private static func vines(_ top: inout JSONFields) throws -> Vines {
        var f = try object(&top, "vines")
        let size = try JSONValue.point3(try f.need("size"), f.at("size"))
        guard size.min() > 0.05, size.max() < 5 else { throw MapDecodeError(path: f.at("size"), message: "size is [across, up, along], each 0.05–5") }
        let out = Vines(post: try model(&f, "post"), plant: try model(&f, "plant"), rows: try whole(&f, "rows", 1...24), row: try number(&f, "row", 0.8...8),
                        bay: try number(&f, "bay", 1...20), plants: try whole(&f, "plants", 1...12), length: try number(&f, "length", 6...60),
                        from: try number(&f, "from", 0...3), size: SIMD3(Float(size.x), Float(size.y), Float(size.z)),
                        vary: try number(&f, "vary", 0...0.6), tints: try colours(try f.need("tints"), f.at("tints")))
        // The roadside keeps 17 m of the road for a vineyard (`RouteDressing.roadside`).
        guard Float(out.rows - 1) * out.row <= 17 else { throw MapDecodeError(path: f.at("rows"), message: "the rows come to 17 m across at most") }
        try done(f, "post, plant, rows, row, bay, plants, length, from, size, vary, tints")
        return out
    }

    private static func stacks(_ top: inout JSONFields) throws -> Stacks {
        var f = try object(&top, "stacks")
        let profile = try f.points("profile").map { SIMD2(Float($0.x), Float($0.y)) }
        guard (2...32).contains(profile.count), profile[0].x == 0, profile[profile.count - 1].x == 1, zip(profile, profile.dropFirst()).allSatisfy({ $0.x < $1.x }),
              profile.allSatisfy({ (0.05...4).contains($0.y) }) else {
            throw MapDecodeError(path: f.at("profile"), message: "2–32 points [share of the height, width], rising from 0 to 1, each 0.05–4 wide")
        }
        let out = Stacks(rock: try model(&f, "rock"), colours: try colours(try f.need("colours"), f.at("colours")), wet: try colour(try f.need("wet"), f.at("wet")),
                         top: try colours(try f.need("top"), f.at("top")), rings: try whole(&f, "rings", 4...40), sides: try whole(&f, "sides", 6...48),
                         profile: profile, rough: try number(&f, "rough", 0...0.5), ledges: try number(&f, "ledges", 0...0.4),
                         oval: try range(&f, "oval", 0.3...2), lean: try number(&f, "lean", 0...0.4))
        try done(f, "rock, colours, wet, top, rings, sides, profile, rough, ledges, oval, lean")
        return out
    }

    private static func galleries(_ top: inout JSONFields) throws -> Galleries {
        var f = try object(&top, "galleries")
        var out = Galleries(concrete: try colour(try f.need("concrete"), f.at("concrete")), material: try material(&f, "material"), top: try material(&f, "top"),
                            wall: try number(&f, "wall", 0.1...1.5), soffit: try number(&f, "soffit", 0.1...1.5), foot: try number(&f, "foot", 0.1...1),
                            damp: try number(&f, "damp", 0.1...3), walk: try number(&f, "walk", 0.1...0.5), joint: try number(&f, "joint", 2...40),
                            floor: try number(&f, "floor", 0.1...1.5))
        let away = try f.number("away", default: 1)
        guard (0.1...1).contains(away) else { throw outside(f.at("away"), "away", 0.1...1) }
        out.away = Float(away)
        out.designs = try f.optList("designs", GalleryDesign.read)
        guard out.designs.count <= 12, Set(out.designs.map(\.name)).count == out.designs.count else { throw MapDecodeError(path: f.at("designs"), message: "at most 12 designs, each with a name of its own") }
        try done(f, "concrete, material, top, wall, soffit, foot, damp, walk, joint, floor, away, designs")
        return out
    }

    private static func tunnels(_ top: inout JSONFields) throws -> Tunnels {
        var f = try object(&top, "tunnels")
        var p = try object(&f, "panels"), c = try object(&f, "collar"), b = try object(&f, "bank")
        let countries = Biome.allCases.map { "\($0)" }
        var panels = ["other": try colour(try p.need("other"), p.at("other"))]
        for name in countries { if let v = p.value(name) { panels[name] = try colour(v, p.at(name)) } }
        try done(p, (countries + ["other"]).joined(separator: ", "))
        let every = try whole(&c, "every", 8...200)
        // The tube is laid 4 m at a time.
        guard every % 4 == 0 else { throw MapDecodeError(path: c.at("every"), message: "every is a whole number of 4 m lengths") }
        let out = Tunnels(panels: panels, low: try number(&f, "low", 0.1...1), collar: try number(&c, "shade", 0.1...2), every: every,
                          width: try number(&c, "width", 0.1...3), proud: try number(&c, "proud", 0.02...0.6),
                          bank: try number(&b, "height", 0...3), out: try number(&b, "out", 6.5...8.5))
        try done(c, "shade, every, width, proud")
        try done(b, "height, out")
        try done(f, "panels, low, collar, bank")
        return out
    }
}
