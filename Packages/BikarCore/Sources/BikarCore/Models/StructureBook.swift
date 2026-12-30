import Foundation
#if canImport(simd)
import simd
#endif

/// A map's `structures.json` (AGENTS.md, "structures.json: what the roads build by rule"): what the engine builds along
/// a map's roads where the road's own shape calls for it. Numbered bends: a board on the outside of each hairpin of a
/// climb, counting down to the summit, at the bends listed (where the numbers must be exact) or found from the roads'
/// shape; and avalanche galleries: a roof over a mountain road cut into a steep slope, in the countries named, wherever
/// the ground rises on one side and falls on the other. And avenues: rows of a tree along the roads of the countries and
/// villages named (a promenade's palms). Read strictly, as every map file is.
///
/// ```json
/// { "bends": { "climbs": [{ "name": "Col du Géant", "bends": [[4210.5, -812.25], [4302, -760.5]], "routes": ["col"] }] },
///   "galleries": { "countries": ["alpine", "snow"] },
///   "avenues": [{ "model": "base:palm-tall", "countries": ["coast"], "villages": ["fishing"], "every": 20 }] }
/// ```
public struct StructureBook: Sendable, Equatable {
    /// A climb's numbered bends: their apexes, foot to summit (the last is bend 1), on the routes it lists (all, if
    /// none).
    public struct Climb: Sendable, Equatable {
        public var name: String?
        public var bends: [SIMD2<Double>]
        public var routes: [String] = []
    }

    /// Trees (or anything that stands alone) in a row beside the road.
    public struct Avenue: Sendable, Equatable {
        public enum Sides: String, Sendable, CaseIterable { case both, alternate, sea }
        public var model: String
        /// Where: the countries it runs through outside the villages, and the kinds of village it runs through.
        public var countries: [Biome]
        public var villages: [String]
        /// Metres from one to the next along the road, and from the road's edge to its trunk.
        public var every: Double
        public var out: Double
        /// Both sides abreast, one side and then the other, or the side the sea is on (both, where there's none near).
        public var sides: Sides
        /// How much of the road has one, in stretches of 300 m.
        public var share: Double
        /// No higher above the sea than this (metres, as drawn), nor further from it than `shore`.
        public var above: Double?
        public var shore: Double?
        /// The sizes its copies come in.
        public var scale: ClosedRange<Double>
        /// The most it leans out from the road, degrees.
        public var lean: Double = 0
    }

    /// A coast road's view: which countries' roads keep their seaward side open, and the wall along it.
    public struct Sea: Sendable, Equatable {
        public struct Wall: Sendable, Equatable {
            public var model: String
            /// Metres of it in one copy, and from the road's edge to its middle.
            public var length: Double
            public var out: Double
        }
        public var countries: [Biome]
        /// How near the sea is, how far out the ground is kept open, and how high above the road dense things may stand there.
        public var shore: Double
        public var reach: Double
        public var low: Double
        /// The same for a vineyard's rows, which a rider sees over; nil: `low`.
        public var rows: Double?
        public var wall: Wall?
    }

    public var climbs: [Climb] = []
    /// Number the hairpins found on the map's roads (each run of them up a climb, counting down to its top), where
    /// `climbs` doesn't list them.
    public var findBends = false
    /// The countries (biomes) where avalanche galleries are built; none: no galleries.
    public var galleries: [Biome] = []
    /// What they're called, each painted over the portals of some of them; none: their boards are left off.
    public var galleryNames: [String] = []
    /// The rows of trees along the roads; at any spot the first that suits it.
    public var avenues: [Avenue] = []
    /// The coast roads' view of the sea; nil: nothing is kept clear.
    public var sea: Sea?

    public init(climbs: [Climb] = [], findBends: Bool = false, galleries: [Biome] = [], avenues: [Avenue] = [], sea: Sea? = nil) {
        self.climbs = climbs
        self.findBends = findBends
        self.galleries = galleries
        self.avenues = avenues
        self.sea = sea
    }

    public static let maxBytes = 1 << 20

    /// Reads structures.json strictly: the first thing wrong throws, with where it is.
    public static func read(_ data: Data) throws -> StructureBook {
        guard data.count <= maxBytes else { throw MapDecodeError(path: "", message: "structures.json is \(data.count) bytes; it may be \(maxBytes)") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 100_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = StructureBook()
        if let b = top.value("bends") {
            var f = try JSONFields(b, "bends")
            out.findBends = try f.bool("find", default: false)
            out.climbs = try f.optList("climbs") { v, p in
                var c = try JSONFields(v, p)
                let name = try c.optString("name")
                if let name { guard name.count <= 60 else { throw MapDecodeError(path: c.at("name"), message: "a climb's name is up to 60 characters") } }
                let bends = try c.points("bends")
                guard (1...99).contains(bends.count) else { throw MapDecodeError(path: c.at("bends"), message: "a climb has 1–99 numbered bends") }
                for (i, q) in bends.enumerated() { try MapProps.within(q, c.at("bends") + "[\(i)]") }
                let routes = try c.strings("routes")
                for r in routes where !MapWad.isName(r) { throw MapDecodeError(path: c.at("routes"), message: "“\(r)” isn't a route's id") }
                if let extra = c.unknownKeys().first { throw MapDecodeError(path: c.at(extra), message: "isn't a field of a climb (name, bends, routes)") }
                return Climb(name: name, bends: bends, routes: routes)
            }
            guard out.climbs.count <= 64 else { throw MapDecodeError(path: "bends.climbs", message: "at most 64 climbs") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of bends (climbs, find)") }
        }
        if let g = top.value("galleries") {
            var f = try JSONFields(g, "galleries")
            out.galleries = try countries(&f)
            out.galleryNames = try f.strings("names")
            guard out.galleryNames.count <= 64 else { throw MapDecodeError(path: f.at("names"), message: "at most 64 names") }
            for (i, name) in out.galleryNames.enumerated() {
                if let wrong = MapText.problem(name, .label) { throw MapDecodeError(path: "\(f.at("names"))[\(i)]", message: wrong) }
            }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of galleries (countries, names)") }
        }
        out.avenues = try top.optList("avenues", avenue)
        guard out.avenues.count <= 16 else { throw MapDecodeError(path: "avenues", message: "at most 16 avenues") }
        if let v = top.value("sea") { out.sea = try sea(v, "sea") }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of structures.json (bends, galleries, avenues, sea)") }
        return out
    }

    private static func countries(_ f: inout JSONFields) throws -> [Biome] {
        try f.strings("countries").map { name in
            guard let b = Biome.allCases.first(where: { "\($0)" == name }) else {
                throw MapDecodeError(path: f.at("countries"), message: "“\(name)” isn't a country (coast, village, forest, desert, alpine, snow, city, grid, mars)")
            }
            return b
        }
    }

    private static func avenue(_ v: JSONValue, _ p: String) throws -> Avenue {
        var f = try JSONFields(v, p)
        func number(_ key: String, _ range: ClosedRange<Double>) throws -> Double? { try Self.number(&f, key, range) }
        let model = try f.string("model")
        let name = model.hasPrefix("base:") ? String(model.dropFirst(5)) : model
        guard ModelNames.isValid(name) else { throw MapDecodeError(path: f.at("model"), message: "“\(model)” isn't a model's name") }
        let countries = try Self.countries(&f), villages = try f.strings("villages")
        guard !countries.isEmpty || !villages.isEmpty else { throw MapDecodeError(path: p, message: "an avenue names its countries, its villages' kinds, or both") }
        for k in villages where !ModelNames.isValid(k) { throw MapDecodeError(path: f.at("villages"), message: "“\(k)” isn't a kind of village") }
        let every = try number("every", 8...500) ?? 20, out = try number("out", 1.5...30) ?? 3
        let side = try f.optString("sides") ?? "both"
        guard let sides = Avenue.Sides(rawValue: side) else { throw MapDecodeError(path: f.at("sides"), message: "“\(side)” isn't both, alternate or sea") }
        let share = try number("share", 0...1) ?? 1, above = try number("above", 0...2000), shore = try number("shore", 10...320)
        let least = try number("least", 0.3...3) ?? 1, most = try number("most", 0.3...3) ?? max(least, 1)
        guard least <= most else { throw MapDecodeError(path: f.at("least"), message: "is more than its most") }
        let lean = try number("lean", 0...20) ?? 0
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of an avenue (model, countries, villages, every, out, sides, share, above, shore, least, most, lean)")
        }
        return Avenue(model: model, countries: countries, villages: villages, every: every, out: out, sides: sides, share: share, above: above, shore: shore, scale: least...most, lean: lean)
    }

    private static func number(_ f: inout JSONFields, _ key: String, _ range: ClosedRange<Double>) throws -> Double? {
        guard let v = f.value(key) else { return nil }
        let x = try JSONValue.number(v, f.at(key))
        guard range.contains(x) else { throw MapDecodeError(path: f.at(key), message: "is \(x); it may be \(range.lowerBound) to \(range.upperBound)") }
        return x
    }

    private static func sea(_ v: JSONValue, _ p: String) throws -> Sea {
        var f = try JSONFields(v, p)
        let countries = try Self.countries(&f)
        guard !countries.isEmpty else { throw MapDecodeError(path: f.at("countries"), message: "sea names the countries whose roads keep their view") }
        var out = Sea(countries: countries, shore: try number(&f, "shore", 10...300) ?? 200, reach: try number(&f, "reach", 5...150) ?? 60, low: try number(&f, "low", 0.3...5) ?? 0.8)
        out.rows = try number(&f, "rows", 0.3...5)
        if let g = f.value("wall") {
            var g = try JSONFields(g, f.at("wall"))
            let model = try g.string("model")
            guard ModelNames.isValid(model.hasPrefix("base:") ? String(model.dropFirst(5)) : model) else { throw MapDecodeError(path: g.at("model"), message: "“\(model)” isn't a model's name") }
            out.wall = Sea.Wall(model: model, length: try number(&g, "length", 1...20) ?? 4, out: try number(&g, "out", 0.8...6) ?? 1.3)
            if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of the sea's wall (model, length, out)") }
        }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of sea (countries, shore, reach, low, rows, wall)") }
        return out
    }

    /// structures.json checked: read, with its issues (empty when it's all right).
    public static func check(_ data: Data) -> (book: StructureBook?, issues: [MapIssue]) {
        do { return (try read(data), []) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? "structures.json" : "structures.json \(e.path)", e.message)])
        } catch {
            return (nil, [.error("structures.json", "\(error)")])
        }
    }
}
