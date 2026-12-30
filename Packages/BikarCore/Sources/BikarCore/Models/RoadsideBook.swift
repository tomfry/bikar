import Foundation

/// A map's roadside scenes (`roadside.json` beside its scenes, AGENTS.md "roadside.json: scenes along every road"): the
/// small composed places the engine sets down along every road of the map, between its villages and landmarks. Each
/// kind of scene says how much ground it needs and where (its spec), which scene files draw it (its variants, chosen by
/// the country it stands in); each country's decks say which kinds it deals and how often, and how far apart they
/// stand; and the places that deserve one (junctions, the tops of climbs, the land end of each bridge, the edges of
/// each kind of village) name theirs. Read strictly, like props.json.
///
/// ```json
/// { "scenes": {
///     "farmstead": { "radius": 16, "setback": [5, 8], "rise": 3.6, "step": 3, "big": true,
///                    "variants": [ { "flavour": ["alpine"], "scenes": ["farmstead-alpine"] }, { "scenes": ["farmstead"] } ] } },
///   "decks": [ { "biome": ["village"], "big": [["farmstead", 3]], "small": [["well", 2]] } ],
///   "spacing": { "village": [320, 150] },
///   "villageEdges": { "hill": ["shrine", "well"] },
///   "junctions": "fingerpost", "summits": "summit", "bridgeheads": "bridgehead" }
/// ```
public struct RoadsideBook: Sendable, Equatable {
    /// Which side of the road a scene stands on.
    public enum Side: String, Sendable, Equatable, CaseIterable { case either, sea, inland, uphill, downhill }

    /// The water a scene stands at the edge of, and is built level with.
    public enum Water: String, Sendable, Equatable, CaseIterable { case sea, lake }

    /// A line of things running out from the road across the scene's ground (a lift's pylons, tracks into the dust):
    /// checked every `every` metres from `from` to `to` metres out, each point on dry ground, `clear` metres clear of
    /// every road and `margin` metres of any other scene, bent `curve` × x² / `bend` metres sideways (the variant's
    /// curve; straight when `bend` is 0). With `block`, each point keeps that many metres of ground round it (the trees
    /// and later scenes keep off); `climb`: the ground `climbAt` metres out must stand that much above the scene's
    /// middle; `end` [x, metres]: the point x out keeps that much ground.
    public struct Line: Sendable, Equatable {
        public var from: Double
        public var to: Double
        public var every: Double
        public var clear: Double
        public var margin: Double
        public var bend: Double = 0
        public var block: Double = 0
        public var climb: Double = 0
        public var climbAt: Double = 0
        public var end: SIMD2<Double>?
    }

    /// A post with an arm down each road that leaves the junction it stands at: the arm's model, turned down the
    /// road, its foot `first` metres up the post for the first arm and `step` lower for each after; `tints` colour
    /// the arms' tint materials in turn.
    public struct Arms: Sendable, Equatable {
        public var model: String
        public var first: Double
        public var step: Double
        public var most: Int
        public var tints: [String: [SIMD3<Float>]]
    }

    /// One way to draw a kind: for sites whose country matches (every filter left out matches), one of `scenes`.
    public struct Variant: Sendable, Equatable {
        public var flavours: [String]
        public var biomes: [Biome]
        public var snowy: Bool?
        public var scenes: [String]
        /// Which way its line bends (1 or -1), for the scenes of this variant.
        public var curve: Double
        public var arms: Arms?
        /// Only for sites on this side of the road (-1 left, 1 right); nil for both.
        public var side: Int?

        public func matches(flavour: String, biome: Biome, snowy s: Bool, side at: Int? = nil) -> Bool {
            (side == nil || at == nil || side == at) && (flavours.isEmpty || flavours.contains(flavour)) && (biomes.isEmpty || biomes.contains(biome)) && (snowy.map { $0 == s } ?? true)
        }
    }

    public struct Scene: Sendable, Equatable {
        public var radius: Double
        /// Clear ground between the road's edge and the scene.
        public var setback: ClosedRange<Double>
        /// The most the ground may rise or fall across it.
        public var rise: Double
        /// The most its middle may stand above or below the road.
        public var step: Double
        public var side: Side = .either
        /// With `side` sea: it may stand on either side where no sea is near.
        public var anySide = false
        /// It stands on the beach: closer to the water than other scenes may.
        public var beach = false
        /// Needs the road straight this far either way (a wall or a pipe run that follows it).
        public var straight: Double = 0
        /// A larger scene (a yard, a clearing) rather than something on the verge.
        public var big = false
        /// It needs open ground (a paddock, a pasture): it never stands in a wood.
        public var open = false
        /// Whether it throws a shadow: slats on a steep bank would lay a net of dark lines down the hill below them.
        public var shadow = true
        /// It stands at the water's edge, built level with it.
        public var water: Water?
        /// The ground must rise this much above the road across it (avalanche fences want a slope above them).
        public var slopeAbove: Double?
        /// Its middle must stand this much above the road.
        public var aboveRoad: Double?
        /// Metres kept from a landmark's site (beyond its radius).
        public var landmarks: Double = 55
        public var line: Line?
        public var variants: [Variant] = []

        /// The variant for a site's country and side of the road (-1 left, 1 right), if any matches.
        public func variant(flavour: String, biome: Biome, snowy: Bool, side: Int? = nil) -> Variant? {
            variants.first { $0.matches(flavour: flavour, biome: biome, snowy: snowy, side: side) }
        }
    }

    /// What a country deals: its larger scenes and its small ones, each with how often (in order).
    public struct Deck: Sendable, Equatable {
        public var biomes: [Biome]
        public var flavours: [String]
        public var snowy: Bool?
        public var big: [(String, Int)]
        public var small: [(String, Int)]

        public static func == (a: Deck, b: Deck) -> Bool {
            a.biomes == b.biomes && a.flavours == b.flavours && a.snowy == b.snowy
                && a.big.map(\.0) == b.big.map(\.0) && a.big.map(\.1) == b.big.map(\.1)
                && a.small.map(\.0) == b.small.map(\.0) && a.small.map(\.1) == b.small.map(\.1)
        }

        public func matches(biome: Biome, flavour: String, snowy s: Bool) -> Bool {
            biomes.contains(biome) && (flavours.isEmpty || flavours.contains(flavour)) && (snowy.map { $0 == s } ?? true)
        }
    }

    public var scenes: [String: Scene] = [:]
    public var decks: [Deck] = []
    /// Metres between a country's larger scenes and between its small ones, on average.
    public var spacing: [Biome: SIMD2<Double>] = [:]
    /// The kinds tried, in turn, at the edge of a village of each kind.
    public var villageEdges: [String: [String]] = [:]
    public var junctions: String?
    public var summits: String?
    public var bridgeheads: String?
    /// Metres from the road's edge beyond which a scene's pieces are drawn in their far versions.
    public var farDetail: Double = 25

    public init() {}

    /// The deck for a country: the first that matches, or none.
    public func deck(biome: Biome, flavour: String, snowy: Bool) -> Deck? { decks.first { $0.matches(biome: biome, flavour: flavour, snowy: snowy) } }

    /// Every scene the book names: a file in scenes/, or one of Bikar's models (`base:<name>`) standing for a scene of just it.
    public var sceneNames: Set<String> { Set(scenes.values.flatMap { $0.variants.flatMap(\.scenes) }) }
    /// Every scene file the book names.
    public var sceneFiles: Set<String> { sceneNames.filter { !$0.hasPrefix("base:") } }

    public static let flavours: Set<String> = ["mediterranean", "alpine", "temperate", "other"]

    static func biome(_ name: String, _ path: String) throws -> Biome {
        guard let b = Biome.allCases.first(where: { "\($0)" == name }) else {
            throw MapDecodeError(path: path, message: "a country is one of \(Biome.allCases.map { "\($0)" }.joined(separator: ", "))")
        }
        return b
    }

    static func range(_ v: JSONValue, _ path: String) throws -> ClosedRange<Double> {
        let p = try JSONValue.point(v, path)
        guard p.x.isFinite, p.y.isFinite, p.x >= 0, p.x <= p.y, p.y <= 1000 else { throw MapDecodeError(path: path, message: "[least, most] metres, 0–1,000") }
        return p.x...p.y
    }

    static func positive(_ f: inout JSONFields, _ key: String, most: Double = 10_000) throws -> Double {
        let d = try f.number(key)
        guard d.isFinite, d >= 0, d <= most else { throw MapDecodeError(path: f.at(key), message: "0–\(Int(most))") }
        return d
    }

    static func cards(_ v: JSONValue, _ path: String, _ kinds: Set<String>) throws -> [(String, Int)] {
        try JSONValue.list(v, path) { c, p in
            let a = try JSONValue.array(c, p)
            guard a.count == 2 else { throw MapDecodeError(path: p, message: "a card is [\"kind\", how often]") }
            let kind = try JSONValue.string(a[0], p + "[0]"), n = try JSONValue.integer(a[1], p + "[1]")
            guard kinds.contains(kind) else { throw MapDecodeError(path: p + "[0]", message: "“\(kind)” isn't one of the scenes") }
            guard (0...100).contains(n) else { throw MapDecodeError(path: p + "[1]", message: "how often is 0–100") }
            return (kind, n)
        }
    }

    static func flavourList(_ f: inout JSONFields, _ key: String) throws -> [String] {
        let list = try f.strings(key)
        for (i, s) in list.enumerated() where !flavours.contains(s) {
            throw MapDecodeError(path: f.at(key) + "[\(i)]", message: "a flavour is one of \(flavours.sorted().joined(separator: ", "))")
        }
        return list
    }

    static func variant(_ v: JSONValue, _ path: String) throws -> Variant {
        var f = try JSONFields(v, path)
        let flavours = try flavourList(&f, "flavour")
        let biomes = try f.strings("biome").enumerated().map { try biome($0.element, f.at("biome") + "[\($0.offset)]") }
        let snowy = try f.value("snowy").map { try JSONValue.bool($0, f.at("snowy")) }
        let scenes = try f.strings("scenes")
        guard !scenes.isEmpty, scenes.count <= 64, scenes.allSatisfy({ MapWad.isName($0) || ($0.hasPrefix("base:") && MapProps.validRef($0)) }) else {
            throw MapDecodeError(path: f.at("scenes"), message: "1–64 scenes, each its name in scenes/ or one of Bikar's models, \"base:<name>\"")
        }
        let curve = try f.number("curve", default: 1)
        guard curve == 1 || curve == -1 else { throw MapDecodeError(path: f.at("curve"), message: "curve is 1 or -1") }
        var out = Variant(flavours: flavours, biomes: biomes, snowy: snowy, scenes: scenes, curve: curve)
        if let side = f.value("side") {
            switch try JSONValue.string(side, f.at("side")) {
            case "left": out.side = -1
            case "right": out.side = 1
            default: throw MapDecodeError(path: f.at("side"), message: "side is \"left\" or \"right\"")
            }
        }
        if let a = f.value("arms") {
            var g = try JSONFields(a, f.at("arms"))
            let model = try g.string("model")
            guard MapProps.validRef(model) else { throw MapDecodeError(path: g.at("model"), message: "a model is its name in models/ or \"base:<name>\"") }
            let first = try positive(&g, "first", most: 50), step = try positive(&g, "step", most: 10)
            let most = try g.optInteger("most") ?? 4
            guard (1...8).contains(most) else { throw MapDecodeError(path: g.at("most"), message: "most is 1–8 arms") }
            var tints: [String: [SIMD3<Float>]] = [:]
            if let t = g.value("tints") {
                guard case .object(let o) = t else { throw MapDecodeError(path: g.at("tints"), message: "tints is { \"paint\": [\"#rrggbb\", …] }") }
                for (name, list) in o {
                    guard ModelMaterials.isTint(name) else { throw MapDecodeError(path: g.at("tints") + "." + name, message: "only tint materials") }
                    tints[name] = try JSONValue.list(list, g.at("tints") + "." + name) { c, p in
                        guard let lin = ModelMaterials.colour(try JSONValue.string(c, p)) else { throw MapDecodeError(path: p, message: "a colour is \"#rrggbb\"") }
                        return lin
                    }
                }
            }
            if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of arms (model, first, step, most, tints)") }
            out.arms = Arms(model: model, first: first, step: step, most: most, tints: tints)
        }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a variant (flavour, biome, snowy, side, scenes, curve, arms)")
        }
        return out
    }

    static func scene(_ v: JSONValue, _ path: String) throws -> Scene {
        var f = try JSONFields(v, path)
        let radius = try positive(&f, "radius", most: 200)
        guard radius > 0.1 else { throw MapDecodeError(path: f.at("radius"), message: "radius is 0.1–200 m") }
        var s = Scene(radius: radius, setback: try range(try f.need("setback"), f.at("setback")),
                      rise: try positive(&f, "rise", most: 1000), step: try positive(&f, "step", most: 1000))
        if let side = try f.optString("side") {
            guard let sd = Side(rawValue: side) else { throw MapDecodeError(path: f.at("side"), message: "side is either, sea, inland, uphill or downhill") }
            s.side = sd
        }
        s.anySide = try f.bool("anySide", default: false)
        s.beach = try f.bool("beach", default: false)
        s.straight = try f.number("straight", default: 0)
        guard (0...200).contains(s.straight) else { throw MapDecodeError(path: f.at("straight"), message: "straight is 0–200 m") }
        s.big = try f.bool("big", default: false)
        s.open = try f.bool("open", default: false)
        s.shadow = try f.bool("shadow", default: true)
        if let w = try f.optString("water") {
            guard let water = Water(rawValue: w) else { throw MapDecodeError(path: f.at("water"), message: "water is sea or lake") }
            s.water = water
        }
        s.slopeAbove = try f.value("slopeAbove").map { try JSONValue.number($0, f.at("slopeAbove")) }
        s.aboveRoad = try f.value("aboveRoad").map { try JSONValue.number($0, f.at("aboveRoad")) }
        s.landmarks = try f.number("landmarks", default: 55)
        guard (0...5000).contains(s.landmarks) else { throw MapDecodeError(path: f.at("landmarks"), message: "landmarks is 0–5,000 m") }
        if let l = f.value("line") {
            var g = try JSONFields(l, f.at("line"))
            var line = Line(from: try positive(&g, "from", most: 2000), to: try positive(&g, "to", most: 2000), every: try positive(&g, "every", most: 500),
                            clear: try positive(&g, "clear", most: 500), margin: try positive(&g, "margin", most: 500))
            line.bend = try g.number("bend", default: 0)
            line.block = try g.number("block", default: 0)
            line.climb = try g.number("climb", default: 0)
            line.climbAt = try g.number("climbAt", default: 0)
            line.end = try g.value("end").map { try JSONValue.point($0, g.at("end")) }
            guard line.every >= 1, line.from <= line.to, (0...100_000).contains(line.bend), (0...500).contains(line.block), abs(line.climb) <= 1000,
                  (0...2000).contains(line.climbAt) else {
                throw MapDecodeError(path: g.at("every"), message: "every at least 1 m, from up to to, bend 0–100,000, block 0–500, climbAt 0–2,000")
            }
            if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of a line (from, to, every, clear, margin, bend, block, climb, climbAt, end)") }
            s.line = line
        }
        s.variants = try f.list("variants", variant)
        guard !s.variants.isEmpty, s.variants.count <= 64 else { throw MapDecodeError(path: f.at("variants"), message: "1–64 variants") }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a scene (radius, setback, rise, step, side, anySide, beach, straight, big, open, shadow, water, slopeAbove, aboveRoad, landmarks, line, variants)")
        }
        return s
    }

    /// Reads roadside.json strictly: the first thing wrong throws, with where it is.
    public static func read(_ data: Data) throws -> RoadsideBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "roadside.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 10, values: 100_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = RoadsideBook()
        guard case .object(let list) = try top.need("scenes") else { throw MapDecodeError(path: "scenes", message: "expected { \"kind\": { … } }") }
        guard list.count <= 256 else { throw MapDecodeError(path: "scenes", message: "at most 256 kinds of scene") }
        for (kind, v) in list {
            guard MapWad.isName(kind) else { throw MapDecodeError(path: "scenes." + kind, message: "a kind is a name (a–z 0–9 - _)") }
            out.scenes[kind] = try scene(v, "scenes." + kind)
        }
        let kinds = Set(out.scenes.keys)
        out.decks = try top.optList("decks") { v, path in
            var f = try JSONFields(v, path)
            let biomes = try f.strings("biome").enumerated().map { try biome($0.element, f.at("biome") + "[\($0.offset)]") }
            guard !biomes.isEmpty else { throw MapDecodeError(path: f.at("biome"), message: "a deck is for one or more countries") }
            let flavours = try flavourList(&f, "flavour")
            let snowy = try f.value("snowy").map { try JSONValue.bool($0, f.at("snowy")) }
            let big = try f.value("big").map { try cards($0, f.at("big"), kinds) } ?? []
            let small = try f.value("small").map { try cards($0, f.at("small"), kinds) } ?? []
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a deck (biome, flavour, snowy, big, small)") }
            return Deck(biomes: biomes, flavours: flavours, snowy: snowy, big: big, small: small)
        }
        if let s = top.value("spacing") {
            guard case .object(let o) = s else { throw MapDecodeError(path: "spacing", message: "expected { \"country\": [big, small] }") }
            for (name, v) in o {
                let p = try JSONValue.point(v, "spacing." + name)
                guard p.x >= 10, p.y >= 10, p.x <= 100_000, p.y <= 100_000 else { throw MapDecodeError(path: "spacing." + name, message: "[big, small] metres, 10–100,000") }
                out.spacing[try biome(name, "spacing." + name)] = p
            }
        }
        if let e = top.value("villageEdges") {
            guard case .object(let o) = e else { throw MapDecodeError(path: "villageEdges", message: "expected { \"kind of village\": [\"scene\", …] }") }
            for (place, v) in o {
                let list = try JSONValue.list(v, "villageEdges." + place, JSONValue.string)
                for (i, k) in list.enumerated() where !kinds.contains(k) { throw MapDecodeError(path: "villageEdges.\(place)[\(i)]", message: "“\(k)” isn't one of the scenes") }
                out.villageEdges[place] = list
            }
        }
        for key in ["junctions", "summits", "bridgeheads"] {
            guard let k = try top.optString(key) else { continue }
            guard kinds.contains(k) else { throw MapDecodeError(path: key, message: "“\(k)” isn't one of the scenes") }
            switch key {
            case "junctions": out.junctions = k
            case "summits": out.summits = k
            default: out.bridgeheads = k
            }
        }
        out.farDetail = try top.number("farDetail", default: 25)
        guard (0...10_000).contains(out.farDetail) else { throw MapDecodeError(path: "farDetail", message: "farDetail is 0–10,000 m") }
        if let extra = top.unknownKeys().first {
            throw MapDecodeError(path: extra, message: "isn't a field of roadside.json (scenes, decks, spacing, villageEdges, junctions, summits, bridgeheads, farDetail)")
        }
        return out
    }

    /// roadside.json checked against a map: read, then every scene file it names is among `scenes`.
    public static func check(_ data: Data, scenes: Set<String>) -> (book: RoadsideBook?, issues: [MapIssue]) {
        do {
            let book = try read(data)
            let missing = book.sceneFiles.subtracting(scenes).sorted()
            return (book, missing.map { .error("roadside.json", "“\($0)” isn't in scenes/") })
        } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? "roadside.json" : "roadside.json \(e.path)", e.message)])
        } catch {
            return (nil, [.error("roadside.json", "\(error)")])
        }
    }
}
