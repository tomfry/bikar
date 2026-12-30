import Foundation

/// How Bikar's woods grow (`Base/forests.json`): the recipe the ground's forest layers follow, one forest for each feel
/// of country (`mediterranean`, `alpine`, `temperate`, `other`: a region's `flavour`). The engine (the app's `Forests`)
/// only lays the layers out; what grows, how tall, how close and in what colours is here.
///
/// A wood is grown in layers, not one thing a cell:
/// - **stands**: broad patches, each of one kind (a beechwood, a sprucewood), its trees and its understorey drawn from
///   the kind's own lists, neighbouring stands mixing over `blend` metres;
/// - **canopy**: the tall trees, one a `spacing` cell where the wood is closed, thinning into glades by a noise
///   `clumps` metres across (below `open` a glade, above `closed` full), each tree of an age group (`ages`: a share and
///   its size, times the plant's full height) or a dead snag (`snags`); trees near the wood's edges (the road, a glade,
///   the forest's border) are drawn from `edges.trees`, by the water from `water.trees`;
/// - **understorey**: saplings, bushes and ferns between the trees, thicker where the canopy lets light in;
/// - **ground**: grass, flowers in drifts, ferns and litter (stumps, logs, rocks), close to the road only, each plant
///   (and the understorey's within the ground's reach) in a soft shade on the ground at its foot (`contact`);
/// - **roadside**: the designed edge: a grassy verge, then a band of shrubs, then the trunks, the nearest trees leaning
///   in a few degrees.
///
/// ```json
/// { "plants": { "beech": { "model": "forest-beech", "or": "broadleaf-tree", "height": 30 }, … },
///   "forests": { "temperate": { "stands": { "size": 170, "blend": 30, "kinds": [ { "share": 4,
///       "trees": [["beech", 85], ["oak", 8]], "under": [["sapling-beech", 4], ["fern", 3]] } ] }, … } } }
/// ```
///
/// A plant's `girth` (default 1) draws it that much wider for its height. An understorey's `clumps` gathers it in thickets
/// that many metres across, and a ground's `match` takes its grass towards the colour of the ground it stands on. A
/// plant's `leans` (0–1) tilts a low round one with the slope it's on, and `water.views` keeps a lake in sight of the
/// roads by it: `{ "road": 130, "every": 260, "length": 90, "keep": 0.12, "low": 1.5 }` (`Views`).
///
/// **Parks** (`park`, optional): a forest as `forests`' are, for a real city's mown lawns, where its own mapped trees are the
/// wood. **Open parkland** (`parkland`, optional): the same for a city's rough parkland, which grows its country's forest
/// without one; `meadows` may have a `parkland` too, its long grass, and a `desert`, what little grows on open sand. **The country** outside the woods (`scatter`, `hedges`,
/// `planted`, `stones`, `crowns`): ForestBook+Country.swift.
///
/// Lists of what grows are `[["name", weight], …]`, in order (so every phone grows the same wood); names are `plants`'.
///
/// **Meadows** (`meadows`, one for each feel of country too): grass and wild flowers on the open country's grass, outside
/// the woods: pastures and hay meadows, the grass margins of arable fields, verges, and a city's open parkland (its mown
/// lawns stay mown). Like the woods' ground layer it grows near the road and is drawn near the camera only: grass
/// (`grass`, in clumps, `gaps` how bare it is between them), with its flowers in drifts (`flowers.drifts` metres across, on `cover` of the ground), each
/// drift one of the `kinds` (by `weight`) in one of its palettes, and here and there (`dotted`) a lone flower between. `beside`
/// gives the drifts `within` metres of the road's edge a `cover`, `share`, `stems` and size (`drifts`) of their own, on bare
/// ground too.
///
/// ```json
/// "meadows": { "temperate": { "reach": 26, "spacing": 1, "fill": 0.9, "fade": 0.3, "clumps": 6, "tufts": 2,
///     "grass": [["meadow-grass", 6], ["grass", 2]], "flowers": { "drifts": 9, "cover": 0.45, "share": 0.75, "stems": 3,
///     "dotted": 0.05, "kinds": [{ "plant": "daisies", "weight": 3, "palettes": [["#f6f4ec"]] }] } } }
/// ```
public struct ForestBook: Sendable, Equatable {
    /// Something the woods grow: its model (`base:` unless it names its library), a model to use while that one
    /// isn't there (`or`), and how tall a full-grown one stands in metres (nil: the model's own size).
    public struct Plant: Sendable, Equatable {
        public var model: String
        public var or: String?
        public var height: Float?
        /// How much wider than its model it's drawn, in proportion to its height (a wood's trees close their canopy).
        public var girth: Float = 1
        /// How far a low round plant (a bush) leans with a slope it grows on: this share of the way from upright to square
        /// with the ground, so its downhill side isn't left in the air (0: it stands upright, as a tree does).
        public var leans: Float = 0
        /// How much of the ground's hue a meadow's plant takes (`Match`): 1 all of it, 0 only how light the ground is (straw
        /// stays straw in green grass).
        public var hue: Float = 1
    }

    /// A weighted choice: `[["beech", 85], ["oak", 8]]`.
    public struct Pick: Sendable, Equatable {
        public var name: String
        public var weight: Float
    }

    /// A kind of stand: how often it comes up, its trees and its understorey, and how far apart its trees stand where
    /// it's closed (its main tree's crown: wide beeches and oaks further apart than pines and spruces; nil, the canopy's).
    public struct Stand: Sendable, Equatable {
        public var share: Float
        public var trees: [Pick]
        public var under: [Pick]
        public var spacing: Float?
    }

    /// An age group: its share of the trees and their size, times the plant's full height.
    public struct Age: Sendable, Equatable {
        public var share: Float
        public var size: ClosedRange<Float>
    }

    public struct Canopy: Sendable, Equatable {
        /// Metres between trees where the wood is closed (one a cell of this side, jittered).
        public var spacing: Float
        /// The size of the clumps and glades, metres.
        public var clumps: Float
        /// The clump noise (−1…1) below which it's a glade, and above which the wood is closed.
        public var open: Float
        public var closed: Float
        /// The share of cells with a tree where it's closed.
        public var fill: Float
        /// The share of trees kept on the far rings (big tiles further out).
        public var far: Float
        /// Above this slope (0 level … 1 sheer, on the ground as drawn) the trees thin out, to two in five on the steepest
        /// ground they grow on.
        public var steep: Float
    }

    public struct Snags: Sendable, Equatable {
        public var plant: String
        public var share: Float
        public var size: ClosedRange<Float>
    }

    /// Trees drawn from their own list near something: the wood's edges, or the water.
    public struct Fringe: Sendable, Equatable {
        /// How far from it (metres) the fringe reaches.
        public var reach: Float
        /// At its edge, the share of trees drawn from `trees` (falling to none at `reach`).
        public var share: Float
        public var trees: [Pick]
        /// The water's only: ground this many metres above the sea counts as by it.
        public var above: Float
        /// The lakes' only: gaps left in the wood where a road runs by the water, so the lake is seen from it.
        public var views: Views? = nil
    }

    /// Views of a lake from the roads beside it: where a road runs within `road` metres of a shore it can see over, one
    /// opens every `every` metres of the road, `length` metres of it wide. In a view only `keep` of the trees grow between
    /// the road and the water (a few trunks to frame it), and no sapling or bush taller than `low` metres.
    public struct Views: Sendable, Equatable {
        public var road: Float
        public var every: Float
        public var length: Float
        public var keep: Float
        public var low: Float
    }

    public struct Understorey: Sendable, Equatable {
        public var spacing: Float
        /// The share of cells with something in them under a closed canopy, and in the open (glades, the wood's edge).
        public var fill: Float
        public var glades: Float
        /// The share of the plant's size each copy is drawn at.
        public var size: ClosedRange<Float>
        /// It gathers in thickets about this many metres across, with clearer floor between (0: evenly).
        public var clumps: Float = 0
    }

    public struct Lean: Sendable, Equatable {
        /// Trees within this many metres of the road's edge may lean in.
        public var reach: Float
        public var share: Float
        /// Degrees.
        public var angle: ClosedRange<Float>
    }

    /// The edge of the wood along a road, in metres beyond the road's edge.
    public struct Roadside: Sendable, Equatable {
        /// Grass and flowers only.
        public var verge: ClosedRange<Float>
        /// A band of shrubs and saplings, at `fill`.
        public var shrubs: ClosedRange<Float>
        public var fill: Float
        /// Where the trunks start.
        public var trees: Float
        public var lean: Lean
    }

    public struct Flowers: Sendable, Equatable {
        public var plant: String
        /// Drifts are about this many metres across.
        public var drifts: Float
        /// The share of the ground in a drift, and in a drift the share of the cover that's flowers.
        public var cover: Float
        public var share: Float
        /// How many stems stand together at a spot in a drift.
        public var stems: Int
        /// Each drift's colours (linear), one palette a drift: the flowers' `paint`.
        public var palettes: [[SIMD3<Float>]]
    }

    public struct Litter: Sendable, Equatable {
        /// How far beyond the road's edge it lies, metres.
        public var reach: Float
        public var spacing: Float
        public var fill: Float
        public var kinds: [Pick]
    }

    /// The ground layer: close to the road, at the nearest detail only.
    public struct Ground: Sendable, Equatable {
        /// How far beyond the road's edge it grows, metres.
        public var reach: Float
        public var spacing: Float
        /// The share of cells with something on the verge, and at `reach` (`fade`), falling evenly between.
        public var fill: Float
        public var fade: Float
        /// On the verge, and under the trees beyond it.
        public var grass: [Pick]
        public var shade: [Pick]
        /// Each copy's size, times the plant's, and how light or dark it's drawn.
        public var size: ClosedRange<Float>
        public var tone: ClosedRange<Float>
        /// Grass grows in clumps about this many metres across, with gaps between (0: evenly), `tufts` together in a
        /// thick one.
        public var clumps: Float
        public var tufts: Int
        public var flowers: Flowers?
        public var litter: Litter?
        /// The shade on the ground at each plant's foot, so it stands in it rather than on the ground (nil: none).
        public var contact: Contact? = nil
        /// How the grass takes the ground's own colour (nil: it keeps its models').
        public var match: Match? = nil
    }

    /// Grass in the colour of the ground it grows from: each tuft's colour times the ground's there over `colour`, the
    /// ground its models are painted for, `amount` of the way (0–1).
    public struct Match: Sendable, Equatable {
        public var colour: SIMD3<Float>
        public var amount: Float
    }

    /// A soft dark patch on the ground under a plant: the ground there times 1 − `strength` over its middle half, fading
    /// to nothing at its rim, `size` times the plant's own spread (half its width, at its size) from its middle, and no
    /// more than `most` metres. Only plants no taller than `below` metres get one (grass, ferns, flowers, bushes): a
    /// sapling's crown is wide but high.
    public struct Contact: Sendable, Equatable {
        public var strength: Float
        public var size: Float
        public var most: Float
        public var below: Float
    }

    /// A kind of wild flower in a meadow: its plant, how often a drift is of it, and the drifts' palettes (linear), each
    /// drift one of them: the plant's `paint`.
    public struct Bloom: Sendable, Equatable {
        public var plant: String
        public var weight: Float
        public var palettes: [[SIMD3<Float>]]
    }

    /// A meadow (`meadows`): grass and wild flowers on the open country's grass, near the road.
    public struct Meadow: Sendable, Equatable {
        /// How far beyond the road's edge it grows, metres, and from how far (clear of the road's shoulder).
        public var reach: Float
        public var from: Float
        public var spacing: Float
        /// The share of cells with something at `from`, and at `reach` (`fade`), falling evenly between.
        public var fill: Float
        public var fade: Float
        public var grass: [Pick]
        public var size: ClosedRange<Float>
        public var tone: ClosedRange<Float>
        /// Grass grows in clumps about this many metres across, with thinner ground between, `tufts` together in a thick one.
        public var clumps: Float
        public var tufts: Int
        /// How bare the ground between the clumps is: 0 as thick as in them, 1 nothing there.
        public var gaps: Float = 0.45
        /// The flowers: drifts about `drifts` metres across on `cover` of the ground, in a drift `share` of the spots
        /// flowers (`stems` of them at a spot), and outside the drifts `dotted` of the spots a lone flower.
        public var blooms: [Bloom]
        public var drifts: Float
        public var cover: Float
        public var share: Float
        public var stems: Int
        public var dotted: Float
        /// The flowers' drifts within `within` metres of the road's edge, thicker or thinner than the rest, and on the bare
        /// ground between the grass's clumps too; nil: as they are everywhere.
        public struct Beside: Sendable, Equatable {
            public var within: Float
            public var cover: Float
            public var share: Float
            public var stems: Int
            /// How wide these drifts are, in metres.
            public var drifts: Float
        }
        public var beside: Beside?
        public var contact: Contact?
        public var match: Match? = nil
    }

    public struct Forest: Sendable, Equatable {
        public var standSize: Float
        public var standBlend: Float
        public var stands: [Stand]
        public var canopy: Canopy
        public var ages: [Age]
        public var snags: Snags?
        public var edges: Fringe?
        public var water: Fringe?
        public var understorey: Understorey
        public var roadside: Roadside
        public var ground: Ground
    }

    public static let flavours = ["mediterranean", "alpine", "temperate", "other"]

    public var plants: [String: Plant] = [:]
    public var forests: [String: Forest] = [:]
    public var meadows: [String: Meadow] = [:]
    /// What grows between a real city's mapped trees on its mown lawns, in place of its country's forest (`park`).
    public var park: Forest?
    /// The same in its open parkland (`parkland`), and the grass there (`meadows.parkland`).
    public var parkland: Forest?
    public var parklandMeadow: Meadow?
    /// What grows and lies about on open desert sand (`meadows.desert`).
    public var desertMeadow: Meadow?
    /// The country outside the woods (ForestBook+Country.swift).
    public var scatter: [String: Grown] = [:]
    /// Other trees of the same kind, by its model's name: the models that stand in for it here and there (`plane-tree`:
    /// `plane-tree-2`…), so no wood or avenue is one tree over and over.
    public var forms: [String: [String]] = [:]
    public var hedges: Hedges?
    public var planted: Planted?
    public var stones: Stones?
    public var crowns: Crowns?
    /// What grows on the banks beside a road through the woods, by flavour (ForestBook+Banks.swift).
    public var banks: [String: Bank] = [:]

    public init(plants: [String: Plant] = [:], forests: [String: Forest] = [:], meadows: [String: Meadow] = [:]) {
        self.plants = plants
        self.forests = forests
        self.meadows = meadows
    }

    // MARK: Reading

    public static func read(_ data: Data) throws -> ForestBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "forests.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 12, values: 50_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        guard case .object(let plantList) = try top.need("plants"), (1...128).contains(plantList.count) else {
            throw MapDecodeError(path: "plants", message: "expected 1–128 plants { \"name\": { \"model\": … } }")
        }
        guard case .object(let forestList) = try top.need("forests"), !forestList.isEmpty else {
            throw MapDecodeError(path: "forests", message: "expected { \"temperate\": { … }, … }")
        }
        let meadowList: [String: JSONValue]
        if let m = top.value("meadows") {
            guard case .object(let list) = m else { throw MapDecodeError(path: "meadows", message: "expected { \"temperate\": { … }, … }") }
            meadowList = list
        } else {
            meadowList = [:]
        }
        let park = top.value("park"), parkland = top.value("parkland"), bankList = top.value("banks")
        var out = ForestBook()
        try out.readCountry(&top)
        if let extra = top.unknownKeys().first {
            throw MapDecodeError(path: extra, message: "isn't a field of forests.json (plants, forests, meadows, park, parkland, scatter, forms, hedges, planted, stones, crowns, banks)")
        }
        for (name, value) in plantList {
            let at = "plants." + name
            guard MapWad.isName(name) else { throw MapDecodeError(path: at, message: "a plant's name is 1–64 of a–z 0–9 - _") }
            var f = try JSONFields(value, at)
            let model = try f.string("model")
            guard MapProps.validRef(model) else { throw MapDecodeError(path: f.at("model"), message: "a model is its name (\"forest-beech\") or \"base:<name>\"") }
            let or = try f.optString("or")
            if let or, !MapProps.validRef(or) { throw MapDecodeError(path: f.at("or"), message: "a model is its name (\"broadleaf-tree\") or \"base:<name>\"") }
            let height = try f.value("height").map { try JSONValue.number($0, f.at("height")) }
            if let height, !(0.05...120).contains(height) { throw MapDecodeError(path: f.at("height"), message: "height is 0.05–120 m") }
            let girth = try f.number("girth", default: 1)
            guard (0.5...2).contains(girth) else { throw MapDecodeError(path: f.at("girth"), message: "girth is 0.5–2") }
            let leans = try f.number("leans", default: 0)
            guard (0...1).contains(leans) else { throw MapDecodeError(path: f.at("leans"), message: "leans is 0–1") }
            let hue = try f.number("hue", default: 1)
            guard (0...1).contains(hue) else { throw MapDecodeError(path: f.at("hue"), message: "hue is 0–1") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a plant (model, or, height, girth, leans, hue)") }
            out.plants[name] = Plant(model: model, or: or, height: height.map(Float.init), girth: Float(girth), leans: Float(leans), hue: Float(hue))
        }
        for (flavour, value) in forestList {
            let at = "forests." + flavour
            guard flavours.contains(flavour) else { throw MapDecodeError(path: at, message: "a forest is for a flavour: \(flavours.joined(separator: ", "))") }
            out.forests[flavour] = try forest(value, at, plants: out.plants)
        }
        for (flavour, value) in meadowList {
            let at = "meadows." + flavour
            if flavour == "parkland" {
                out.parklandMeadow = try meadow(value, at, plants: out.plants)
                continue
            }
            if flavour == "desert" {
                out.desertMeadow = try meadow(value, at, plants: out.plants)
                continue
            }
            guard flavours.contains(flavour) else { throw MapDecodeError(path: at, message: "a meadow is for a flavour (\(flavours.joined(separator: ", "))), parkland or desert") }
            out.meadows[flavour] = try meadow(value, at, plants: out.plants)
        }
        out.park = try park.map { try forest($0, "park", plants: out.plants) }
        out.parkland = try parkland.map { try forest($0, "parkland", plants: out.plants) }
        if let bankList { out.banks = try readBanks(bankList, plants: out.plants) }
        return out
    }

    /// `match`: `{ "colour": "#rrggbb", "amount": 0.6 }`.
    private static func match(_ g: inout JSONFields) throws -> Match? {
        guard let v = g.value("match") else { return nil }
        var m = try JSONFields(v, g.at("match"))
        guard let colour = ModelMaterials.colour(try m.string("colour")) else { throw MapDecodeError(path: m.at("colour"), message: "a colour is \"#rrggbb\"") }
        let amount = try m.number("amount")
        guard (0...1).contains(amount) else { throw MapDecodeError(path: m.at("amount"), message: "amount is 0–1") }
        if let extra = m.unknownKeys().first { throw MapDecodeError(path: m.at(extra), message: "isn't one of its fields (colour, amount)") }
        return Match(colour: colour, amount: Float(amount))
    }

    private static func meadow(_ value: JSONValue, _ at: String, plants: [String: Plant]) throws -> Meadow {
        var g = try JSONFields(value, at)
        func number(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: Double? = nil) throws -> Float {
            let v = try d.map { try f.number(key, default: $0) } ?? f.number(key)
            guard ok.contains(v) else { throw MapDecodeError(path: f.at(key), message: "\(key) is \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))") }
            return Float(v)
        }
        func range(_ f: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: ClosedRange<Float>? = nil) throws -> ClosedRange<Float> {
            guard let v = f.value(key) else {
                if let d { return d }
                throw MapDecodeError(path: f.at(key), message: "is missing (it's required)")
            }
            guard case .array(let a) = v, a.count == 2, case .number(let lo) = a[0], case .number(let hi) = a[1], lo <= hi, ok.contains(lo), ok.contains(hi) else {
                throw MapDecodeError(path: f.at(key), message: "\(key) is [least, most], within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
            }
            return Float(lo)...Float(hi)
        }
        func object(_ f: inout JSONFields, _ key: String) throws -> JSONFields { try JSONFields(f.need(key), f.at(key)) }
        func done(_ f: JSONFields, _ fields: String) throws {
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't one of its fields (\(fields))") }
        }
        func known(_ name: String, _ path: String) throws -> String {
            guard plants[name] != nil else { throw MapDecodeError(path: path, message: "“\(name)” isn't one of plants") }
            return name
        }
        func palettes(_ f: inout JSONFields) throws -> [[SIMD3<Float>]] {
            let list: [[SIMD3<Float>]] = try f.list("palettes") { v, path in
                let colours = try JSONValue.list(v, path) { c, cp -> SIMD3<Float> in
                    guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: cp, message: "a colour is \"#rrggbb\"") }
                    return lin
                }
                guard (1...16).contains(colours.count) else { throw MapDecodeError(path: path, message: "1–16 colours a palette") }
                return colours
            }
            guard (1...32).contains(list.count) else { throw MapDecodeError(path: f.at("palettes"), message: "1–32 palettes") }
            return list
        }
        let reach = try number(&g, "reach", 1...200)
        let from = try number(&g, "from", 0...50, default: 1.2)
        let spacing = try number(&g, "spacing", 0.4...20)
        let fill = try number(&g, "fill", 0...1)
        let fade = try number(&g, "fade", 0...1, default: 0)
        let grass: [Pick] = try g.list("grass") { item, path -> Pick in
            let pair = try JSONValue.array(item, path)
            guard pair.count == 2, case .string(let name) = pair[0], case .number(let w) = pair[1], w > 0, w <= 1000 else {
                throw MapDecodeError(path: path, message: "expected [\"plant\", weight]")
            }
            return Pick(name: try known(name, path), weight: Float(w))
        }
        guard (1...32).contains(grass.count) else { throw MapDecodeError(path: g.at("grass"), message: "1–32 plants") }
        let size = try range(&g, "size", 0.05...5, default: 0.8...1.2)
        let tone = try range(&g, "tone", 0.2...2, default: 0.85...1.15)
        let clumps = try number(&g, "clumps", 0...100, default: 0)
        let tufts = try g.optInteger("tufts") ?? 1
        guard (1...6).contains(tufts) else { throw MapDecodeError(path: g.at("tufts"), message: "tufts is 1–6") }
        var fl = try object(&g, "flowers")
        let blooms: [Bloom] = try fl.list("kinds") { v, path in
            var k = try JSONFields(v, path)
            let plant = try known(try k.string("plant"), k.at("plant"))
            let weight = try number(&k, "weight", 0.001...1000, default: 1)
            let bloom = Bloom(plant: plant, weight: weight, palettes: try palettes(&k))
            try done(k, "plant, weight, palettes")
            return bloom
        }
        guard (1...16).contains(blooms.count) else { throw MapDecodeError(path: fl.at("kinds"), message: "1–16 kinds") }
        let stems = try fl.optInteger("stems") ?? 1
        guard (1...8).contains(stems) else { throw MapDecodeError(path: fl.at("stems"), message: "stems is 1–8") }
        let drifts = try number(&fl, "drifts", 2...500), cover = try number(&fl, "cover", 0...1), share = try number(&fl, "share", 0...1)
        let dotted = try number(&fl, "dotted", 0...1, default: 0)
        var beside: Meadow.Beside?
        if fl.value("beside") != nil {
            var b = try object(&fl, "beside")
            beside = Meadow.Beside(within: try number(&b, "within", 0.5...100), cover: try number(&b, "cover", 0...1),
                                   share: try number(&b, "share", 0...1), stems: try b.optInteger("stems") ?? stems,
                                   drifts: try number(&b, "drifts", 2...500, default: Double(drifts)))
            guard (1...8).contains(beside!.stems) else { throw MapDecodeError(path: b.at("stems"), message: "stems is 1–8") }
            try done(b, "within, cover, share, stems, drifts")
        }
        try done(fl, "drifts, cover, share, stems, dotted, beside, kinds")
        var contact: Contact?
        if g.value("contact") != nil {
            var c = try object(&g, "contact")
            contact = Contact(strength: try number(&c, "strength", 0...1), size: try number(&c, "size", 0.2...4),
                              most: try number(&c, "most", 0.1...10, default: 1), below: try number(&c, "below", 0.1...10, default: 1.5))
            try done(c, "strength, size, most, below")
        }
        let blend = try Self.match(&g)
        let gaps = try number(&g, "gaps", 0...1, default: 0.45)
        try done(g, "reach, from, spacing, fill, fade, grass, size, tone, clumps, gaps, tufts, flowers, contact, match")
        return Meadow(reach: reach, from: from, spacing: spacing, fill: fill, fade: fade, grass: grass, size: size, tone: tone, clumps: clumps,
                      tufts: tufts, gaps: gaps, blooms: blooms, drifts: drifts, cover: cover, share: share, stems: stems, dotted: dotted,
                      beside: beside, contact: contact, match: blend)
    }

    private static func forest(_ value: JSONValue, _ at: String, plants: [String: Plant]) throws -> Forest {
        var f = try JSONFields(value, at)
        func picks(_ g: inout JSONFields, _ key: String, optional: Bool = false) throws -> [Pick] {
            guard let v = g.value(key) else {
                if optional { return [] }
                throw MapDecodeError(path: g.at(key), message: "is missing (it's required)")
            }
            let list = try JSONValue.list(v, g.at(key)) { item, path -> Pick in
                let pair = try JSONValue.array(item, path)
                guard pair.count == 2, case .string(let name) = pair[0], case .number(let w) = pair[1] else {
                    throw MapDecodeError(path: path, message: "expected [\"plant\", weight]")
                }
                guard plants[name] != nil else { throw MapDecodeError(path: path, message: "“\(name)” isn't one of plants") }
                guard w > 0, w <= 1000 else { throw MapDecodeError(path: path, message: "a weight is over 0, at most 1,000") }
                return Pick(name: name, weight: Float(w))
            }
            guard (optional && list.isEmpty) || (1...32).contains(list.count) else { throw MapDecodeError(path: g.at(key), message: "1–32 plants") }
            return list
        }
        func number(_ g: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: Double? = nil) throws -> Float {
            let v = try d.map { try g.number(key, default: $0) } ?? g.number(key)
            guard ok.contains(v) else { throw MapDecodeError(path: g.at(key), message: "\(key) is \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))") }
            return Float(v)
        }
        func range(_ g: inout JSONFields, _ key: String, _ ok: ClosedRange<Double>, default d: ClosedRange<Float>? = nil) throws -> ClosedRange<Float> {
            guard let v = g.value(key) else {
                if let d { return d }
                throw MapDecodeError(path: g.at(key), message: "is missing (it's required)")
            }
            guard case .array(let a) = v, a.count == 2, case .number(let lo) = a[0], case .number(let hi) = a[1], lo <= hi, ok.contains(lo), ok.contains(hi) else {
                throw MapDecodeError(path: g.at(key), message: "\(key) is [least, most], within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
            }
            return Float(lo)...Float(hi)
        }
        func object(_ g: inout JSONFields, _ key: String) throws -> JSONFields { try JSONFields(g.need(key), g.at(key)) }
        func done(_ g: JSONFields, _ fields: String) throws {
            if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't one of its fields (\(fields))") }
        }
        func plant(_ g: inout JSONFields, _ key: String) throws -> String {
            let name = try g.string(key)
            guard plants[name] != nil else { throw MapDecodeError(path: g.at(key), message: "“\(name)” isn't one of plants") }
            return name
        }

        // Stands.
        var s = try object(&f, "stands")
        let standSize = try number(&s, "size", 20...5000)
        let blend = try number(&s, "blend", 0...500, default: 0)
        let stands: [Stand] = try s.list("kinds") { v, path in
            var k = try JSONFields(v, path)
            let share = try number(&k, "share", 0.001...1000)
            var spacing: Float?
            if k.value("spacing") != nil { spacing = try number(&k, "spacing", 2...100) }
            let stand = Stand(share: share, trees: try picks(&k, "trees"), under: try picks(&k, "under"), spacing: spacing)
            try done(k, "share, trees, under, spacing")
            return stand
        }
        guard (1...16).contains(stands.count) else { throw MapDecodeError(path: s.at("kinds"), message: "1–16 kinds of stand") }
        try done(s, "size, blend, kinds")

        // The canopy.
        var c = try object(&f, "canopy")
        let canopy = Canopy(spacing: try number(&c, "spacing", 2...100), clumps: try number(&c, "clumps", 10...5000),
                            open: try number(&c, "open", -1...1), closed: try number(&c, "closed", -1...1),
                            fill: try number(&c, "fill", 0...1), far: try number(&c, "far", 0...1, default: 0.7),
                            steep: try number(&c, "steep", 0...1, default: 0.45))
        guard canopy.open < canopy.closed else { throw MapDecodeError(path: c.at("open"), message: "open is below closed") }
        try done(c, "spacing, clumps, open, closed, fill, far, steep")

        let ages: [Age] = try f.list("ages") { v, path in
            var a = try JSONFields(v, path)
            let age = Age(share: try number(&a, "share", 0.001...1000), size: try range(&a, "size", 0.05...3))
            try done(a, "share, size")
            return age
        }
        guard (1...8).contains(ages.count) else { throw MapDecodeError(path: f.at("ages"), message: "1–8 age groups") }

        var snags: Snags?
        if f.value("snags") != nil {
            var g = try object(&f, "snags")
            snags = Snags(plant: try plant(&g, "plant"), share: try number(&g, "share", 0...1), size: try range(&g, "size", 0.05...3, default: 1...1))
            try done(g, "plant, share, size")
        }
        func fringe(_ key: String, above: Bool) throws -> Fringe? {
            guard f.value(key) != nil else { return nil }
            var g = try object(&f, key)
            var out = Fringe(reach: try number(&g, "reach", 0...500), share: try number(&g, "share", 0...1), trees: try picks(&g, "trees"),
                             above: above ? try number(&g, "above", 0...100, default: 0) : 0)
            if above, g.value("views") != nil {
                var v = try object(&g, "views")
                out.views = Views(road: try number(&v, "road", 0...300), every: try number(&v, "every", 50...5000), length: try number(&v, "length", 10...500),
                                  keep: try number(&v, "keep", 0...1), low: try number(&v, "low", 0...10, default: 1.5))
                try done(v, "road, every, length, keep, low")
            }
            try done(g, above ? "reach, share, trees, above, views" : "reach, share, trees")
            return out
        }
        let edges = try fringe("edges", above: false)
        let water = try fringe("water", above: true)

        var u = try object(&f, "understorey")
        let understorey = Understorey(spacing: try number(&u, "spacing", 1...50), fill: try number(&u, "fill", 0...1),
                                      glades: try number(&u, "glades", 0...1), size: try range(&u, "size", 0.05...5, default: 0.75...1.25),
                                      clumps: try number(&u, "clumps", 0...500, default: 0))
        try done(u, "spacing, fill, glades, size, clumps")

        var r = try object(&f, "roadside")
        var l = try object(&r, "lean")
        let lean = Lean(reach: try number(&l, "reach", 0...100), share: try number(&l, "share", 0...1), angle: try range(&l, "angle", 0...30))
        try done(l, "reach, share, angle")
        let roadside = Roadside(verge: try range(&r, "verge", 0...50), shrubs: try range(&r, "shrubs", 0...100), fill: try number(&r, "fill", 0...1),
                                trees: try number(&r, "trees", 0...100), lean: lean)
        try done(r, "verge, shrubs, fill, trees, lean")

        var g = try object(&f, "ground")
        let reach = try number(&g, "reach", 0...200)
        let spacing = try number(&g, "spacing", 0.5...20)
        let fill = try number(&g, "fill", 0...1)
        let fade = try number(&g, "fade", 0...1, default: 0)
        let grass = try picks(&g, "grass")
        let shade = try picks(&g, "shade", optional: true)
        let size = try range(&g, "size", 0.05...5, default: 0.8...1.2)
        let tone = try range(&g, "tone", 0.2...2, default: 0.85...1.15)
        let clumps = try number(&g, "clumps", 0...100, default: 0)
        let tufts = try g.optInteger("tufts") ?? 1
        guard (1...6).contains(tufts) else { throw MapDecodeError(path: g.at("tufts"), message: "tufts is 1–6") }
        var flowers: Flowers?
        if g.value("flowers") != nil {
            var fl = try object(&g, "flowers")
            let palettes: [[SIMD3<Float>]] = try fl.list("palettes") { v, path in
                let colours = try JSONValue.list(v, path) { c, cp -> SIMD3<Float> in
                    guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: cp, message: "a colour is \"#rrggbb\"") }
                    return lin
                }
                guard (1...16).contains(colours.count) else { throw MapDecodeError(path: path, message: "1–16 colours a palette") }
                return colours
            }
            guard (1...32).contains(palettes.count) else { throw MapDecodeError(path: fl.at("palettes"), message: "1–32 palettes") }
            let stems = try fl.optInteger("stems") ?? 1
            guard (1...8).contains(stems) else { throw MapDecodeError(path: fl.at("stems"), message: "stems is 1–8") }
            flowers = Flowers(plant: try plant(&fl, "plant"), drifts: try number(&fl, "drifts", 2...500), cover: try number(&fl, "cover", 0...1),
                              share: try number(&fl, "share", 0...1), stems: stems, palettes: palettes)
            try done(fl, "plant, drifts, cover, share, stems, palettes")
        }
        var litter: Litter?
        if g.value("litter") != nil {
            var li = try object(&g, "litter")
            litter = Litter(reach: try number(&li, "reach", 0...500), spacing: try number(&li, "spacing", 1...100), fill: try number(&li, "fill", 0...1),
                            kinds: try picks(&li, "kinds"))
            try done(li, "reach, spacing, fill, kinds")
        }
        var contact: Contact?
        if g.value("contact") != nil {
            var c = try object(&g, "contact")
            contact = Contact(strength: try number(&c, "strength", 0...1), size: try number(&c, "size", 0.2...4),
                              most: try number(&c, "most", 0.1...10, default: 1), below: try number(&c, "below", 0.1...10, default: 1.5))
            try done(c, "strength, size, most, below")
        }
        let sward = try Self.match(&g)
        try done(g, "reach, spacing, fill, fade, grass, shade, size, tone, clumps, tufts, flowers, litter, contact, match")
        let ground = Ground(reach: reach, spacing: spacing, fill: fill, fade: fade, grass: grass, shade: shade, size: size, tone: tone,
                            clumps: clumps, tufts: tufts, flowers: flowers, litter: litter, contact: contact, match: sward)
        try done(f, "stands, canopy, ages, snags, edges, water, understorey, roadside, ground")
        return Forest(standSize: standSize, standBlend: blend, stands: stands, canopy: canopy, ages: ages, snags: snags, edges: edges, water: water,
                      understorey: understorey, roadside: roadside, ground: ground)
    }
}

extension ForestBook.Pick {
    /// The choice `r` (0…1) lands on in `list`, by weight.
    public static func choose(_ list: [ForestBook.Pick], _ r: Float) -> String? {
        let total = list.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return nil }
        var t = r * total
        for p in list {
            t -= p.weight
            if t < 0 { return p.name }
        }
        return list.last?.name
    }
}
