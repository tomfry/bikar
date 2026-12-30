import Foundation

/// The town behind its ridden roads (villages.json's `backstreets`, by country: AGENTS.md; a map without its own has the
/// base's, `Base/houses.json`): a plan of square blocks between back streets, laid over the whole of a `city` or `grid`
/// country that no real city's data covers. It says how big the blocks are and which way the streets run, what the ground
/// is there (`ground`: tarmac, pavements, yards, the odd park), what stands on the blocks (`blocks`) and the street trees.
/// The engine's `BackstreetGrid` lays the plan out and `Backstreets` builds on it; everything they show is here.
public struct BackstreetPlan: Sendable, Equatable {
    /// The ground's colours (`#rrggbb`, each a pair a slow noise moves between), and how wide the pavements are.
    public struct Ground: Sendable, Equatable {
        public var street: [UInt32]
        public var pavement: [UInt32]
        public var yard: [UInt32]
        public var park: [UInt32]
        public var walk: Double
    }

    /// What stands on the blocks: buildings along two sides of each.
    public struct Blocks: Sendable, Equatable {
        /// The share of the plots built on, where the town is thinnest and thickest: a noise `clumps` metres across
        /// goes from one to the other, and within `centre` metres of a landmark it's the thickest.
        public var share: ClosedRange<Double>
        public var clumps: Double
        public var centre: Double
        /// Metres kept clear from the edge of any road to the nearest wall.
        public var clear: Double
        /// Their heights (metres; `tall` of them reach towards `tallest`), and the most the ground may fall across one.
        public var height: ClosedRange<Double>
        public var tall: Double
        public var tallest: Double
        public var fall: Double
        /// How deep and how wide each is.
        public var depth: ClosedRange<Double>
        public var width: ClosedRange<Double>
        /// Their walls' colours (a map's own `town` colours come first), and how many of those lower than
        /// `pitchedBelow` have a pitched roof.
        public var colours: [UInt32]
        public var pitched: Double
        public var pitchedBelow: Double
        /// Lit edges: a line of light up each corner and round the roof, `line` metres wide, in one of `edges`' colours
        /// (none without them), `glow` times as bright.
        public var edges: [UInt32]
        public var line: Double
        public var glow: Double
        /// How many of those buildings (0–1) shine that bright, the rest `dim` of it: a few seen first.
        public var heroes: Double
        public var dim: Double
    }

    /// The street trees: a model (`base:<name>`) every `every` metres along the pavements.
    public struct Trees: Sendable, Equatable {
        public var model: String
        public var every: Double
        public var size: ClosedRange<Double>
    }

    /// Metres from one street's centre to the next, a street's width, the degrees the plan is turned, and the share of the
    /// blocks that are parks.
    public var block: Double
    public var street: Double
    public var turn: Double
    public var parks: Double
    /// How many trees grow in a park, as the ground's scatter counts them (0–1: the share of its 7 m cells with one).
    public var parkTrees: Double
    public var ground: Ground?
    public var blocks: Blocks?
    public var trees: Trees?

    /// The countries a plan can be for.
    public static let countries = ["city", "grid"]

    // MARK: Reading

    static func read(_ v: JSONValue, _ path: String) throws -> [String: BackstreetPlan] {
        guard case .object(let d) = v else { throw MapDecodeError(path: path, message: "expected { \"city\": { … } }") }
        var out: [String: BackstreetPlan] = [:]
        for (country, value) in d {
            let at = path + "." + country
            guard countries.contains(country) else { throw MapDecodeError(path: at, message: "backstreets are for \(countries.joined(separator: " or "))") }
            out[country] = try plan(value, at)
        }
        return out
    }

    private static func number(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: Double? = nil) throws -> Double {
        let v = try d.map { try f.number(key, default: $0) } ?? f.number(key)
        guard ok.contains(v) else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return v
    }

    private static func range(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: ClosedRange<Double>? = nil) throws -> ClosedRange<Double> {
        if let d, f.value(key) == nil { return d }
        let p = try f.point(key)
        guard p.x <= p.y, ok.contains(p.x), ok.contains(p.y) else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is [least, most], within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return p.x...p.y
    }

    private static func colours(_ f: inout JSONFields, _ key: String) throws -> [UInt32] {
        try VillageBook.colours(try f.need(key), f.at(key))
    }

    private static func done(_ f: JSONFields, _ fields: String) throws {
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't one of its fields (\(fields))") }
    }

    private static func plan(_ v: JSONValue, _ path: String) throws -> BackstreetPlan {
        var f = try JSONFields(v, path)
        let block = try number(&f, "block", 40...400)
        let street = try number(&f, "street", 4...40, default: 12)
        guard street < block / 2 else { throw MapDecodeError(path: f.at("street"), message: "a street is under half its block") }
        var out = BackstreetPlan(block: block, street: street, turn: try number(&f, "turn", -90...90, default: 0),
                                 parks: try number(&f, "parks", 0...1, default: 0), parkTrees: try number(&f, "parkTrees", 0...1, default: 0.35))
        if let v = f.value("ground") {
            var g = try JSONFields(v, f.at("ground"))
            out.ground = Ground(street: try colours(&g, "street"), pavement: try colours(&g, "pavement"), yard: try colours(&g, "yard"),
                                park: try colours(&g, "park"), walk: try number(&g, "walk", 0...12, default: 3))
            try done(g, "street, pavement, yard, park, walk")
        }
        if let v = f.value("blocks") {
            var b = try JSONFields(v, f.at("blocks"))
            let height = try range(&b, "height", 3...300)
            let edges = try b.value("edges").map { try VillageBook.colours($0, b.at("edges")) } ?? []
            out.blocks = Blocks(share: try range(&b, "share", 0...1, default: 1...1), clumps: try number(&b, "clumps", 20...5000, default: 400),
                                centre: try number(&b, "centre", 0...5000, default: 0), clear: try number(&b, "clear", 6...300, default: 40),
                                height: height, tall: try number(&b, "tall", 0...1, default: 0),
                                tallest: try number(&b, "tallest", height.upperBound...300, default: height.upperBound),
                                fall: try number(&b, "fall", 0.5...20, default: 4),
                                depth: try range(&b, "depth", 4...60, default: 14...20), width: try range(&b, "width", 6...80, default: 18...34),
                                colours: try colours(&b, "colours"), pitched: try number(&b, "pitched", 0...1, default: 0),
                                pitchedBelow: try number(&b, "pitchedBelow", 0...300, default: 0),
                                edges: edges, line: try number(&b, "line", 0.05...3, default: 0.4),
                                glow: try number(&b, "glow", 0...4, default: 1.4),
                                heroes: try number(&b, "heroes", 0...1, default: 1), dim: try number(&b, "dim", 0...1, default: 1))
            try done(b, "share, clumps, centre, clear, height, tall, tallest, fall, depth, width, colours, pitched, pitchedBelow, edges, line, glow, heroes, dim")
        }
        if let v = f.value("trees") {
            var t = try JSONFields(v, f.at("trees"))
            let model = try t.string("model")
            guard MapProps.validRef(model) else { throw MapDecodeError(path: t.at("model"), message: "a model is its name or \"base:<name>\"") }
            out.trees = Trees(model: model, every: try number(&t, "every", 6...200, default: 24), size: try range(&t, "size", 0.1...5, default: 0.8...1.2))
            try done(t, "model, every, size")
        }
        try done(f, "block, street, turn, parks, parkTrees, ground, blocks, trees")
        return out
    }
}
