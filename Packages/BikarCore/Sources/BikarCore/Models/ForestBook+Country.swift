import Foundation

/// The rest of what `forests.json` says of the country's plants: the trees outside the woods (`scatter`), the hedgerows
/// (`hedges`), the planted fields' rows (`planted`), the stones on Mars (`stones`) and how a wood looks from far off (`crowns`). Every section is optional.
///
/// ```json
/// "scatter": { "broadleaf-tree": { "height": 11, "most": 1.6, "tall": [["broadleaf-mid", 4], ["broadleaf-tall", 1]], "share": 0.4 } },
/// (a tree's `flavours`, `{ "mediterranean": { "share": 1, "size": [0.5, 0.7] } }`, gives one feel of country its own share
/// of the taller models and their size)
/// "hedges": { "spacing": 1.7, "far": 3.4, "across": [1.1, 1.5], "up": [0.9, 1.25], "gaps": 0.08, "near": 25, "trees": 45 },
/// "planted": { "olives": { "row": 9, "spacing": 7, "jitter": 0.4, "gaps": 0.05, "edge": 4.5, "near": 45 },
///              "vines": { "row": 2.6, "spacing": 2.2, "gaps": 0.02, "edge": 3.4, "near": 14, "thin": 45, "reach": 130, "posts": 3 } },
/// "forms": { "plane-tree": ["plane-tree-2", "plane-tree-3"] },
/// "stones": { "model": "mars-rock", "spacing": 2, "from": 1.2, "reach": [10, 40], "fill": 1, "fade": 0.12, "clumps": 24, "size": [0.05, 0.3], "sunk": [0.3, 0.5] },
/// "crowns": { "colours": ["#2e4a26", "#466633"], "cover": 0.8 }
/// ```
extension ForestBook {
    /// One of the ground's scattered trees (by its model's name in the base: `pine`, `broadleaf-tree`): how tall a grown
    /// one stands, and the taller models that take the place of a `share` of them where the base has them.
    public struct Grown: Sendable, Equatable {
        /// Metres. The model is drawn at this height, give or take a fifth, but never over `most` times its own size: a
        /// small tree blown up has a trunk like a barrel and a handful of leaves.
        public var height: Float
        public var most: Float
        /// Models drawn at their own height, by weight; one the base hasn't got is passed over.
        public var tall: [Pick]
        public var share: Float
        /// Where the country's feel (a region's `flavour`) has more or fewer of the taller models, or at another size: a
        /// dry coast's pines are all tall bare-trunked ones, none of them the cone of a mountain's.
        public var flavours: [String: Taller] = [:]
    }

    /// The share of a kind's trees that are its taller models in one feel of country, and their size, times their own.
    public struct Taller: Sendable, Equatable {
        public var share: Float
        public var size: ClosedRange<Float>
    }

    /// The hedgerows along the farmland's field boundaries.
    public struct Hedges: Sendable, Equatable {
        /// Metres between its bushes round the rider, and on the ground further out.
        public var spacing: Float
        public var far: Float
        /// The bush's size, times the model's, along the ground and upwards.
        public var across: ClosedRange<Float>
        public var up: ClosedRange<Float>
        /// The share of a hedge's length that's gaps (gateways, a thin stretch).
        public var gaps: Float
        /// Its bushes are drawn in full within this many metres of a road.
        public var near: Float
        /// Metres of hedge to each tree standing in it (0: none).
        public var trees: Float
        /// Up a hillside, where a whole one is a straight row of balls: the share of it gone, and how far a bush strays from the line (m).
        public var banks = Bank(gaps: 0, wander: 0)

        public struct Bank: Sendable, Equatable {
            public var gaps: Float
            public var wander: Float
        }
    }

    /// The rows of a planted field: `row` metres from one to the next, a plant every `spacing` metres along each.
    public struct Rows: Sendable, Equatable {
        public var row: Float
        public var spacing: Float
        /// How far a plant stands from its place in the row, at most; and the share of places with none.
        public var jitter: Float
        public var gaps: Float
        /// Metres kept clear inside the field's boundary (the headland).
        public var edge: Float
        /// Metres from a road within which its plants are drawn in full; beyond `thin`, every other one, twice as long (0: none
        /// thinned); and beyond `reach` none, only the ground's own colours (0: planted however far).
        public var near: Float
        public var thin: Float
        public var reach: Float
        /// A post at every so many plants, out to `thin` (0: none).
        public var posts: Int
    }

    /// The Mediterranean farms' planted fields, along each field's own rows: its olive groves, and its vineyards, whose vines
    /// are drawn as Base/verges.json's `vines` has them. (The ground's colours stripe a vineyard every 2.6 m: `row` is that.)
    public struct Planted: Sendable, Equatable {
        public var olives: Rows
        public var vines: Rows
    }

    /// Loose stones on Mars's ground, by the road.
    public struct Stones: Sendable, Equatable {
        public var model: String
        public var spacing: Float
        /// Metres beyond the road's edge: where they start, how far they lie at `fill`, and where they've thinned to `fade`.
        public var from: Float
        public var reach: ClosedRange<Float>
        public var fill: Float
        public var fade: Float
        /// They gather in patches about this many metres across.
        public var clumps: Float
        /// The model's size, small ones by far the most common; and how much of each is in the soil.
        public var size: ClosedRange<Float>
        public var sunk: ClosedRange<Float>
    }

    /// The ground's colour where a wood stands on it too far off for its trees to be drawn: the tops of the trees.
    public struct Crowns: Sendable, Equatable {
        public var light: SIMD3<Float>
        public var dark: SIMD3<Float>
        /// How much of the ground's own colour they cover where the wood is closed.
        public var cover: Float
    }

    /// Reads the sections above from the top of forests.json.
    mutating func readCountry(_ top: inout JSONFields) throws {
        if let v = top.value("scatter") {
            guard case .object(let list) = v, list.count <= 64 else {
                throw MapDecodeError(path: "scatter", message: "expected up to 64 trees { \"pine\": { \"height\": 15 }, … }")
            }
            for (name, value) in list {
                let at = "scatter." + name
                guard MapWad.isName(name) else { throw MapDecodeError(path: at, message: "a tree is one of the base's models, by its name") }
                var f = try JSONFields(value, at)
                let tall = try f.optList("tall") { item, path -> Pick in
                    let pair = try JSONValue.array(item, path)
                    guard pair.count == 2, case .string(let model) = pair[0], case .number(let w) = pair[1], w > 0, w <= 1000, MapWad.isName(model) else {
                        throw MapDecodeError(path: path, message: "expected [\"model\", weight]")
                    }
                    return Pick(name: model, weight: Float(w))
                }
                guard tall.count <= 8 else { throw MapDecodeError(path: f.at("tall"), message: "up to 8 models") }
                scatter[name] = Grown(height: try Self.size(&f, "height", 0.2...60), most: try Self.size(&f, "most", 0.2...4, default: 1.6),
                                      tall: tall, share: try Self.size(&f, "share", 0...1, default: tall.isEmpty ? 0 : 0.5))
                if let v = f.value("flavours") {
                    guard case .object(let feels) = v else { throw MapDecodeError(path: f.at("flavours"), message: "expected { \"mediterranean\": { \"share\": 1, \"size\": [0.5, 0.7] } }") }
                    for (flavour, value) in feels {
                        let at = f.at("flavours") + "." + flavour
                        guard Self.flavours.contains(flavour) else { throw MapDecodeError(path: at, message: "a flavour is one of \(Self.flavours.joined(separator: ", "))") }
                        guard !tall.isEmpty else { throw MapDecodeError(path: at, message: "it has no taller models (tall) to have a share of") }
                        var g = try JSONFields(value, at)
                        scatter[name]?.flavours[flavour] = Taller(share: try Self.size(&g, "share", 0...1), size: try Self.span(&g, "size", 0.1...3))
                        try Self.done(g, "share, size")
                    }
                }
                try Self.done(f, "height, most, tall, share, flavours")
            }
        }
        if let v = top.value("forms") {
            guard case .object(let list) = v, list.count <= 64 else {
                throw MapDecodeError(path: "forms", message: "expected up to 64 trees { \"plane-tree\": [\"plane-tree-2\", …] }")
            }
            for (name, value) in list {
                let at = "forms." + name
                guard MapWad.isName(name) else { throw MapDecodeError(path: at, message: "a tree is one of the base's models, by its name") }
                let models = try JSONValue.array(value, at).enumerated().map { i, item -> String in
                    guard case .string(let model) = item, MapWad.isName(model), model != name else {
                        throw MapDecodeError(path: "\(at)[\(i)]", message: "a form is another of the base's models, by its name")
                    }
                    return model
                }
                guard (1...8).contains(models.count), Set(models).count == models.count else { throw MapDecodeError(path: at, message: "1–8 other models, each once") }
                forms[name] = models
            }
        }
        if let v = top.value("hedges") {
            var f = try JSONFields(v, "hedges")
            hedges = Hedges(spacing: try Self.size(&f, "spacing", 0.8...10), far: try Self.size(&f, "far", 0.8...20),
                            across: try Self.span(&f, "across", 0.2...4), up: try Self.span(&f, "up", 0.2...4),
                            gaps: try Self.size(&f, "gaps", 0...1, default: 0), near: try Self.size(&f, "near", 0...200, default: 25),
                            trees: try Self.size(&f, "trees", 0...1000, default: 0))
            if let v = f.value("banks") {
                var b = try JSONFields(v, "hedges.banks")
                hedges?.banks = Hedges.Bank(gaps: try Self.size(&b, "gaps", 0...1), wander: try Self.size(&b, "wander", 0...6))
                try Self.done(b, "gaps, wander")
            }
            try Self.done(f, "spacing, far, across, up, gaps, near, trees, banks")
        }
        if let v = top.value("planted") {
            var f = try JSONFields(v, "planted")
            planted = Planted(olives: try Self.rows(f.need("olives"), "planted.olives"), vines: try Self.rows(f.need("vines"), "planted.vines"))
            try Self.done(f, "olives, vines")
        }
        if let v = top.value("stones") {
            var f = try JSONFields(v, "stones")
            let model = try f.string("model")
            guard MapWad.isName(model) else { throw MapDecodeError(path: f.at("model"), message: "a model is one of the base's, by its name") }
            stones = Stones(model: model, spacing: try Self.size(&f, "spacing", 0.5...20), from: try Self.size(&f, "from", 0...50, default: 1.2),
                            reach: try Self.span(&f, "reach", 0...200), fill: try Self.size(&f, "fill", 0...1), fade: try Self.size(&f, "fade", 0...1, default: 0),
                            clumps: try Self.size(&f, "clumps", 0...1000, default: 0), size: try Self.span(&f, "size", 0.01...3),
                            sunk: try Self.span(&f, "sunk", 0...0.9))
            try Self.done(f, "model, spacing, from, reach, fill, fade, clumps, size, sunk")
        }
        if let v = top.value("crowns") {
            var f = try JSONFields(v, "crowns")
            let colours = try f.list("colours") { c, path -> SIMD3<Float> in
                guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: path, message: "a colour is \"#rrggbb\"") }
                return lin
            }
            guard colours.count == 2 else { throw MapDecodeError(path: f.at("colours"), message: "two colours, the crowns' darkest and lightest") }
            crowns = Crowns(light: colours[1], dark: colours[0], cover: try Self.size(&f, "cover", 0...1))
            try Self.done(f, "colours, cover")
        }
    }

    private static func rows(_ v: JSONValue, _ at: String) throws -> Rows {
        var f = try JSONFields(v, at)
        let posts = try f.optInteger("posts") ?? 0
        guard (0...50).contains(posts) else { throw MapDecodeError(path: f.at("posts"), message: "posts is 0–50") }
        let rows = Rows(row: try size(&f, "row", 1.5...40), spacing: try size(&f, "spacing", 1...40), jitter: try size(&f, "jitter", 0...3, default: 0),
                        gaps: try size(&f, "gaps", 0...1, default: 0), edge: try size(&f, "edge", 0...30, default: 3), near: try size(&f, "near", 0...200),
                        thin: try size(&f, "thin", 0...1000, default: 0), reach: try size(&f, "reach", 0...1000, default: 0), posts: posts)
        try done(f, "row, spacing, jitter, gaps, edge, near, thin, reach, posts")
        return rows
    }

    private static func size(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: Double? = nil) throws -> Float {
        let v = try d.map { try f.number(key, default: $0) } ?? f.number(key)
        guard ok.contains(v) else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return Float(v)
    }

    private static func span(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>) throws -> ClosedRange<Float> {
        guard case .array(let a) = try f.need(key), a.count == 2, case .number(let lo) = a[0], case .number(let hi) = a[1], lo <= hi,
              ok.contains(lo), ok.contains(hi) else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is [least, most], within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return Float(lo)...Float(hi)
    }

    private static func done(_ f: JSONFields, _ fields: String) throws {
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't one of its fields (\(fields))") }
    }
}
