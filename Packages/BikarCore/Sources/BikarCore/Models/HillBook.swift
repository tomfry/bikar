import Foundation

/// What stands on a map's hillsides (`Base/hills.json`): the ledges that step a steep slope or a cliff, flat on top and dark
/// underneath, and the drifts of scrub and stones that gather in the hollows, with the patches they make of the grass and each
/// country's own stone. The engine only finds the slopes and lays them there (`HillLedges`, `HillDrifts`); how many, how big and of what is here.
///
/// ```json
/// { "ledges": { "cell": 26, "bed": 21, "share": [[0.16, 0], [0.3, 0.5]], "length": [14, 62], "height": [3.5, 15],
///               "proud": 11, "undercut": 0.3, "sheer": 2.2, "broken": 0.35, "under": 0.5, "slant": [0.05, 0.4], "chip": 0.3, "shade": [0.86, 1.1], "top": 0.1, "clear": 34, "near": 15, "least": [0, 20] },
///   "patches": { "size": 60, "scrub": [0.66, 0.78, 0.62], "dry": [1.2, 1.08, 0.86], "slope": [0.02, 0.09] },
///   "drifts": { "cell": 38, "share": 0.5, "slope": [0.02, 0.5], "spread": [6, 15], "clear": 9,
///               "sizes": [{ "count": [1, 2], "scale": [0.7, 1.5], "beyond": 26, "of": { "other": ["base:boulder"] } }, … ] },
///   "stones": { "desert": { "tint": [3.2, 1.1, 0.62], "dust": 0.75 } } }
/// ```
public struct HillBook: Sendable, Equatable {
    /// Ledges of rock along a slope's contours, a bed apart.
    public struct Ledges: Sendable, Equatable {
        /// The country is looked at in squares this wide (metres), and a ledge may start at each bed that crosses one.
        public var cell: Float
        /// How far one bed is above the next (metres, as drawn).
        public var bed: Float
        /// The share of places with a ledge by steepness: [steepness, share], 0 level to 1 sheer.
        public var share: [SIMD2<Float>]
        public var length: ClosedRange<Float>
        /// How tall its face is.
        public var height: ClosedRange<Float>
        /// The furthest it stands out from the slope.
        public var proud: Float
        /// How much of that is left on a cliff, where a flat shelf out of the face is a flake stuck to it (all, if left out).
        public var cliff: Float
        /// How far its face leans in at the foot, a share of how far it stands out.
        public var undercut: Float
        /// How many times as big they are on a sheer cliff.
        public var sheer: Float
        /// How uneven its lip is, a share of how far it stands out.
        public var broken: Float
        /// The light left under it, against the open slope's.
        public var under: Float
        /// How far its lip falls below the bed, a share of its face, from place to place: nought is a box.
        public var slant: ClosedRange<Float>
        /// How much of its overhang is broken off below the lip, at most.
        public var chip: Float
        /// Each block of its face, lighter or darker.
        public var shade: ClosedRange<Float>
        /// The steepness its top is coloured as at most: level enough for turf or snow to lie.
        public var top: Float
        /// Metres kept clear of a road, and of a sheer wall beside one, where they're smaller too.
        public var clear: Float
        public var near: Float
        /// The shortest drawn at each level of detail (metres); past the list, none.
        public var least: [Float]

        /// The share of places with one at a steepness.
        public func share(at slope: Float) -> Float {
            guard let first = share.first, let last = share.last else { return 0 }
            if slope <= first.x { return first.y }
            for (a, b) in zip(share, share.dropFirst()) where slope <= b.x { return a.y + (b.y - a.y) * (slope - a.x) / max(b.x - a.x, 1e-4) }
            return last.y
        }
    }

    /// Drifts of things that gather in a hollow, at a ledge's foot or on its top: a few big ones, more of a middle size, and small.
    public struct Drifts: Sendable, Equatable {
        /// One size of thing: how many a drift has, how big, and which models, by country (a biome's name, or `other`).
        public struct Size: Sendable, Equatable {
            public var count: ClosedRange<Int>
            public var scale: ClosedRange<Float>
            public var of: [String: [String]]
            /// How far past a road's edge they keep (metres): the biggest stand well back.
            public var beyond: Float
        }
        /// Stones at a bank's foot: one may lie in each square `cell` metres wide where the ground goes on to rise `rise` metres
        /// more in the next three than it did coming to it, as thick as `share`, and `beyond` the road's edge.
        public struct Scree: Sendable, Equatable {
            public var cell: Float
            public var share: Float
            public var rise: Float
            public var beyond: Float
            public var scale: ClosedRange<Float>
            public var of: [String: String]
        }
        public var cell: Float
        /// The share of cells with one, in a hollow (on a ridge there's next to none).
        public var share: Float
        /// How steep the ground may be.
        public var slope: ClosedRange<Float>
        /// How far it spreads (metres), along the slope; across it, half as far.
        public var spread: ClosedRange<Float>
        public var clear: Float
        public var sizes: [Size]
        /// The stones fallen to the foot of a sheer bank by a road (none, if left out).
        public var scree: Scree?
    }

    /// The open grass of a hillside in patches: scrubby and dark where the drifts gather, dry and pale between them.
    public struct Patches: Sendable, Equatable {
        /// About how far across one is (metres).
        public var size: Float
        /// What the grass's own colour is multiplied by, at most.
        public var scrub: SIMD3<Float>
        public var dry: SIMD3<Float>
        /// From how steep on: nothing on the level, all of it from the second.
        public var slope: ClosedRange<Float>
        /// Broader patches over them, each one of a few greens (none, if left out).
        public var broad: Broad? = nil
    }

    /// The big hills' own patches, so a mound seen whole isn't one green.
    public struct Broad: Sendable, Equatable {
        /// About how far across one is (metres).
        public var size: Float
        /// What the grass's own colour is multiplied by in each, 2–6 of them.
        public var tones: [SIMD3<Float>]
        /// The same where the ground dips below what's round it, at most.
        public var hollow: SIMD3<Float>
        /// How much of all this shows on the level (0–1; all of it on a slope).
        public var level: Float
    }

    /// Animals at grass on the open hillsides: a few of one kind together, well off the road.
    public struct Stock: Sendable, Equatable {
        /// The country is looked at in squares this wide (metres), `share` of them with some.
        public var cell: Float
        public var share: Float
        public var slope: ClosedRange<Float>
        public var count: ClosedRange<Int>
        /// How far they spread (metres).
        public var spread: Float
        /// How far past a road's edge they are, at least and at most.
        public var beyond: ClosedRange<Float>
        public var of: [String: [String]]
    }

    /// Dry-stone walls running up the open hillsides, each a row of one model's lengths.
    public struct Walls: Sendable, Equatable {
        public var cell: Float
        public var share: Float
        public var slope: ClosedRange<Float>
        public var model: String
        /// How long that model is (metres, along its z), and how many of them a wall is.
        public var length: Float
        public var run: ClosedRange<Int>
        public var beyond: ClosedRange<Float>
        /// The countries that have them.
        public var countries: Set<String>
    }

    /// How a country's loose rocks lie in it, where they aren't simply grey: what their colour is multiplied by, and how
    /// thickly its ground has blown over their feet (0–1).
    public struct Stone: Sendable, Equatable {
        public var tint: SIMD3<Float>
        public var dust: Float
    }

    public var ledges: Ledges
    public var patches: Patches
    public var drifts: Drifts
    public var stones: [String: Stone]
    public var stock: Stock? = nil
    public var walls: Walls? = nil

    public static let fileName = "hills.json"

    // MARK: Reading

    public static func read(_ data: Data) throws -> HillBook {
        guard data.count <= 64 << 10 else { throw MapDecodeError(path: "", message: "hills.json is over 64 KB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 4_000, stringBytes: 128)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var book = HillBook(ledges: try ledges(&top), patches: try patches(&top), drifts: try drifts(&top), stones: try stones(&top))
        book.stock = try stock(&top)
        book.walls = try walls(&top)
        try done(top, "ledges, patches, drifts, stones, stock, walls")
        return book
    }

    private static func done(_ f: JSONFields, _ fields: String) throws {
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't one of its fields (\(fields))") }
    }

    private static func outside(_ path: String, _ key: String, _ ok: ClosedRange<Double>) -> MapDecodeError {
        MapDecodeError(path: path, message: "\(key) is within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
    }

    private static func number(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>) throws -> Float {
        let v = try f.number(key)
        guard ok.contains(v) else { throw outside(f.at(key), key, ok) }
        return Float(v)
    }

    /// `[least, most]`.
    private static func range(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>) throws -> ClosedRange<Float> {
        let p = try f.point(key)
        guard ok.contains(p.x), ok.contains(p.y), p.x <= p.y else { throw outside(f.at(key), "\(key), [least, most],", ok) }
        return Float(p.x)...Float(p.y)
    }

    private static func ledges(_ top: inout JSONFields) throws -> Ledges {
        var f = try JSONFields(top.need("ledges"), top.at("ledges"))
        let share = try f.points("share").map { SIMD2(Float($0.x), Float($0.y)) }
        guard (2...16).contains(share.count), zip(share, share.dropFirst()).allSatisfy({ $0.x < $1.x }), share.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else {
            throw MapDecodeError(path: f.at("share"), message: "2–16 points [steepness, share], rising, each 0–1")
        }
        let path = f.at("least")
        let least = try JSONValue.list(try f.need("least"), path) { v, p in
            guard case .number(let n) = v, (0...400).contains(n) else { throw MapDecodeError(path: p, message: "0–400 metres") }
            return Float(n)
        }
        guard least.count <= 8 else { throw MapDecodeError(path: path, message: "8 levels of detail at most") }
        let out = Ledges(cell: try number(&f, "cell", 12...96), bed: try number(&f, "bed", 6...80), share: share, length: try range(&f, "length", 4...200),
                         height: try range(&f, "height", 1...40), proud: try number(&f, "proud", 1...30), cliff: f.value("cliff") == nil ? 1 : try number(&f, "cliff", 0.1...1), undercut: try number(&f, "undercut", 0...0.8), sheer: try number(&f, "sheer", 1...5),
                         broken: try number(&f, "broken", 0...0.8), under: try number(&f, "under", 0.1...1),
                         slant: try range(&f, "slant", 0...0.8), chip: try number(&f, "chip", 0...0.8), shade: try range(&f, "shade", 0.3...1.6),
                         top: try number(&f, "top", 0...0.5), clear: try number(&f, "clear", 20...400), near: try number(&f, "near", 12...400), least: least)
        try done(f, "cell, bed, share, length, height, proud, cliff, undercut, sheer, broken, under, slant, chip, shade, top, clear, near, least")
        return out
    }

    private static func stones(_ top: inout JSONFields) throws -> [String: Stone] {
        var f = try JSONFields(top.need("stones"), top.at("stones"))
        var out: [String: Stone] = [:]
        for name in Biome.allCases.map({ "\($0)" }) {
            guard let v = f.value(name) else { continue }
            var g = try JSONFields(v, f.at(name))
            let t = try JSONValue.point3(try g.need("tint"), g.at("tint"))
            guard t.min() >= 0.1, t.max() <= 6 else { throw outside(g.at("tint"), "tint, [red, green, blue],", 0.1...6) }
            out[name] = Stone(tint: SIMD3(Float(t.x), Float(t.y), Float(t.z)), dust: try number(&g, "dust", 0...1))
            try done(g, "tint, dust")
        }
        try done(f, "a country's name")
        return out
    }

    private static func patches(_ top: inout JSONFields) throws -> Patches {
        var f = try JSONFields(top.need("patches"), top.at("patches"))
        func times(_ key: String) throws -> SIMD3<Float> {
            let v = try JSONValue.point3(try f.need(key), f.at(key))
            guard v.min() >= 0.2, v.max() <= 2 else { throw outside(f.at(key), "\(key), [red, green, blue],", 0.2...2) }
            return SIMD3(Float(v.x), Float(v.y), Float(v.z))
        }
        var out = Patches(size: try number(&f, "size", 10...400), scrub: try times("scrub"), dry: try times("dry"), slope: try range(&f, "slope", 0...1))
        if let v = f.value("broad") {
            var g = try JSONFields(v, f.at("broad"))
            func colour(_ v: JSONValue, _ path: String) throws -> SIMD3<Float> {
                let c = try JSONValue.point3(v, path)
                guard c.min() >= 0.2, c.max() <= 2 else { throw outside(path, "[red, green, blue]", 0.2...2) }
                return SIMD3(Float(c.x), Float(c.y), Float(c.z))
            }
            let tones = try JSONValue.list(try g.need("tones"), g.at("tones")) { try colour($0, $1) }
            guard (2...6).contains(tones.count) else { throw MapDecodeError(path: g.at("tones"), message: "2–6 colours") }
            out.broad = Broad(size: try number(&g, "size", 20...1000), tones: tones, hollow: try colour(try g.need("hollow"), g.at("hollow")), level: try number(&g, "level", 0...1))
            try done(g, "size, tones, hollow, level")
        }
        try done(f, "size, scrub, dry, slope, broad")
        return out
    }

    private static let countries = Biome.allCases.map { "\($0)" }

    /// `[least, most]`, whole numbers.
    private static func whole(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>) throws -> ClosedRange<Int> {
        let r = try range(&f, key, ok)
        return Int(r.lowerBound)...Int(r.upperBound)
    }

    private static func stock(_ top: inout JSONFields) throws -> Stock? {
        guard let v = top.value("stock") else { return nil }
        var f = try JSONFields(v, top.at("stock")), of = try JSONFields(f.need("of"), f.at("of")), models: [String: [String]] = [:]
        for name in countries {
            guard let list = of.value(name) else { continue }
            models[name] = try JSONValue.list(list, of.at(name)) { v, p in
                guard case .string(let m) = v, MapProps.validRef(m) else { throw MapDecodeError(path: p, message: "a model is \"base:<name>\"") }
                return m
            }
        }
        try done(of, countries.joined(separator: ", "))
        let out = Stock(cell: try number(&f, "cell", 20...1000), share: try number(&f, "share", 0...1), slope: try range(&f, "slope", 0...1),
                        count: try whole(&f, "count", 1...20), spread: try number(&f, "spread", 1...80), beyond: try range(&f, "beyond", 4...400), of: models)
        try done(f, "cell, share, slope, count, spread, beyond, of")
        return out
    }

    private static func walls(_ top: inout JSONFields) throws -> Walls? {
        guard let v = top.value("walls") else { return nil }
        var f = try JSONFields(v, top.at("walls"))
        let model = try f.string("model")
        guard MapProps.validRef(model) else { throw MapDecodeError(path: f.at("model"), message: "a model is \"base:<name>\"") }
        let names = try JSONValue.list(try f.need("countries"), f.at("countries")) { v, p -> String in
            guard case .string(let m) = v, countries.contains(m) else { throw MapDecodeError(path: p, message: "a country is one of \(countries.joined(separator: ", "))") }
            return m
        }
        let out = Walls(cell: try number(&f, "cell", 40...1000), share: try number(&f, "share", 0...1), slope: try range(&f, "slope", 0...1), model: model,
                        length: try number(&f, "length", 1...20), run: try whole(&f, "run", 1...40), beyond: try range(&f, "beyond", 4...400), countries: Set(names))
        try done(f, "cell, share, slope, model, length, run, beyond, countries")
        return out
    }

    private static func drifts(_ top: inout JSONFields) throws -> Drifts {
        var f = try JSONFields(top.need("drifts"), top.at("drifts"))
        let countries = Biome.allCases.map { "\($0)" } + ["other"]
        let sizes = try JSONValue.list(try f.need("sizes"), f.at("sizes")) { v, path -> Drifts.Size in
            var g = try JSONFields(v, path)
            let count = try g.point("count")
            guard (0...40).contains(count.x), (0...40).contains(count.y), count.x <= count.y else { throw outside(g.at("count"), "count, [least, most],", 0...40) }
            var of = try JSONFields(g.need("of"), g.at("of"))
            var models: [String: [String]] = [:]
            for name in countries {
                guard let list = of.value(name) else { continue }
                models[name] = try JSONValue.list(list, of.at(name)) { v, p in
                    guard case .string(let m) = v, MapProps.validRef(m) else { throw MapDecodeError(path: p, message: "a model is \"base:<name>\"") }
                    return m
                }
            }
            try done(of, countries.joined(separator: ", "))
            let size = Drifts.Size(count: Int(count.x)...Int(count.y), scale: try range(&g, "scale", 0.05...12), of: models, beyond: try number(&g, "beyond", 0...200))
            try done(g, "count, scale, of, beyond")
            return size
        }
        guard (1...6).contains(sizes.count) else { throw MapDecodeError(path: f.at("sizes"), message: "1–6 sizes") }
        var scree: Drifts.Scree?
        if f.value("scree") != nil {
            var g = try JSONFields(f.need("scree"), f.at("scree"))
            var of = try JSONFields(g.need("of"), g.at("of")), models: [String: String] = [:]
            for name in countries {
                guard let v = of.value(name) else { continue }
                guard case .string(let m) = v, MapProps.validRef(m) else { throw MapDecodeError(path: of.at(name), message: "a model is \"base:<name>\"") }
                models[name] = m
            }
            try done(of, countries.joined(separator: ", "))
            scree = Drifts.Scree(cell: try number(&g, "cell", 1...40), share: try number(&g, "share", 0...1), rise: try number(&g, "rise", 0.5...20),
                                 beyond: try number(&g, "beyond", 2...60), scale: try range(&g, "scale", 0.05...6), of: models)
            try done(g, "cell, share, rise, beyond, scale, of")
        }
        let out = Drifts(cell: try number(&f, "cell", 12...200), share: try number(&f, "share", 0...1), slope: try range(&f, "slope", 0...1),
                         spread: try range(&f, "spread", 1...60), clear: try number(&f, "clear", 6...200), sizes: sizes, scree: scree)
        try done(f, "cell, share, slope, spread, clear, sizes, scree")
        return out
    }
}
