import Foundation
#if canImport(simd)
import simd
#endif

/// A map's building kit (`city-kit.json` beside its models): how the engine raises a city from its footprints (the
/// map's city data) and dresses it. The engine's city generator knows walls, roofs, terraces, houses, churches, shop
/// fronts, trees, streets, river walls and islands; the kit says what they look like in this place.
///
/// ```json
/// { "styles": [ { "name": "brick", "colors": ["#a8604a", "#b8926a", "#b8926a"] },
///               { "name": "church", "colors": ["#c6bfb0"], "windows": false } ],
///   "colours": { "roof": "#5a5c62", "slate": "#4d555f", "house.slate": "#4a525c" },
///   "numbers": { "shade.from": 0.92, "shade.steps": 17, "shade.step": 0.01, "windows.bay": 2.2, "windows.storey": 3.0 },
///   "parts": { "house-stack": "house-stack", "dormer": "dormer" },
///   "trees": [ { "model": "broadleaf-tree", "tint": [1, 1, 1] } ],
///   "traffic": { "bus": "routemaster", "cab": "black-cab" },
///   "bridges": [ { "name": "Ponte Vecchio", "half": 9 } ] }
/// ```
///
/// - `styles`: what the city data's building styles (by number, in this order) are built of: each a list of wall colours
///   (a building takes one by its hash, so a colour listed twice comes up twice as often), whether its walls have the
///   window atlas (`windows`, default true), its own `roof` and `slate` colours where they differ from the kit's, and
///   whether its terraces' shops are built out as a shop parade (`parades`, default false; the parade's measures are the
///   `numbers` `parade.*`, `CityKit.paradeNumbers`), and whether its plain blocks can be period terraces and mansion
///   blocks (`period`, default false; which ones are the `numbers` `period.*`, `CityKit.periodNumbers`). Its walls'
///   storeys, its plain blocks' ground floors and its houses' fronts can each be one of the kit's `facades` (`facade`,
///   `ground`, `front`), and so can its houses' and period blocks' storeys (`house`).
/// - `facades`: how a storey of a wall is drawn, by name (`CityKit.Facade`).
/// - `colours` and `numbers`: the generator's colours (`#rrggbb`) and measures (metres, or shares) by name (AGENTS.md
///   lists them).
/// - `parts`: the models the generator places again and again (chimney stacks and pots, dormers, a tall block's mast,
///   a cottage on an island), by the part's name; a model's tint materials (`paint`, `paint-top`) take the
///   building's colours.
/// - `trees`: the city data's tree kinds (by number, in this order): which of the base's trees, a tint for its leaves,
///   and which other trees the taller ones are (`sizes`).
/// - `traffic`: the models parked at the kerb.
/// - `bridges`: how wide the bridges in the city data are, by (part of) their name.
/// - `palettes`: lists of colours and names the generator picks from (the fascias' colours by trade, the chains').
public struct CityKit: Sendable, Equatable {
    public struct Style: Sendable, Equatable {
        public var name: String
        /// Linear RGB.
        public var colors: [SIMD3<Float>]
        public var windows: Bool
        public var roof: SIMD3<Float>?
        public var slate: SIMD3<Float>?
        /// Its terraces' shops are built out over the old front gardens, a single storey to the back of the pavement
        /// (the engine's `ShopParades`): a Victorian high street's.
        public var parades = false
        /// Its plain blocks of a terrace's height and depth are period terraces and mansion blocks, drawn as one with
        /// gardens round them (the engine's `CityTerraces`): a Victorian or Edwardian street's.
        public var period = false
        /// The facade its plain blocks' walls wear; nil for the world's sash windows.
        public var facade: String?
        /// The facades of its plain blocks' ground floors along the streets: the first on a block with a shop of the data's
        /// on it, one of all but the last (each block its own) where there are shops round about, the last elsewhere.
        /// Empty: their windows run down to the pavement.
        public var ground: [String] = []
        static let mostGrounds = 4
        /// The facade of its houses' ground floors, on the side facing the street; nil for windows like the rest.
        public var front: String?
        /// The facade its houses' and period blocks' walls wear; nil for the world's sash windows.
        public var house: String?
        /// Its walls are a castle's: the kit's part `merlon` stands every so many metres along their tops; nil for none.
        public var battlements: Double?
        /// The kit's `fronts` its long walls along the streets are divided into; empty for one plain wall.
        public var fronts: [String] = []
    }

    /// One house, or one bay of a big block, in a long wall along a street (`fronts`, by name; the engine's `CityFronts`): which
    /// windows each storey has, and what stands out from it.
    public struct Front: Sendable, Equatable {
        /// Its storeys' facade (its style's without one), and how high they are, in metres.
        public var facade: String?
        public var storey: Double?
        /// Its own wall colours; its style's without any.
        public var colors: [SIMD3<Float>] = []
        /// The colour of its stone or stucco dressings (the parts' `accent`).
        public var accent: SIMD3<Float>?
        /// The kinds of window (its facade's `kinds`) on its first storey over the ground floor, those between, and its top one:
        /// each front takes one of each list.
        public var first: [String] = []
        public var middle: [String] = []
        public var top: [String] = []
        /// Every `every` bays, a bay whose storeys but the top one are of one of these kinds instead, one over another (a
        /// stack of balconies); 0 for none.
        public var between: [String] = []
        public var every = 0
        /// The kit's parts that stand out from it, by where they go (`Front.slots`).
        public var parts: [String: String] = [:]
        /// Every so many bays, a bay window up its storeys; 0 for none.
        public var oriels = 0
        /// How wide each `crown` is at most (one as wide as the front without it), and how deep a building must be to carry it.
        public var crownWidth: Double?
        public var crownDepth = 1.0

        /// Where a front's parts go: `course` over its ground floor, `pier` down its party walls, `sill` and `hood` at its
        /// windows, `balcony` across its first storey, `cornice` along its top, `crown` on its roof's edge with a `dormer` a bay
        /// in it, `stack` on the party walls and `top` behind it on the roof; `foot` and `cap` under and over a bay window.
        public static let slots = ["course", "pier", "sill", "hood", "balcony", "cornice", "crown", "dormer", "stack", "top", "foot", "cap"]
        public static let most = 32
    }

    /// The measures a kit with fronts gives (`numbers`): the shortest wall that's divided, a front's usual width, and how far
    /// from the road you ride walls are divided and have parts (metres); the share of buildings that are one block of two
    /// kinds of bay rather than separate houses; and a bay window's: how far it stands out (metres), the share of its width
    /// each canted side takes, and the share of its picture each side shows.
    public static let frontNumbers = ["front.least", "front.width", "front.reach", "front.near", "front.block", "front.oriel.out", "front.oriel.cant", "front.oriel.light"]

    /// The measures a kit with parades gives (`numbers`), in metres: a unit's height; the pavement in front of it; how
    /// far a unit comes forward, at least and at most; a plain unit's width where the data has no shop; the widest gap
    /// between shops one run spans; how far a run carries on past its end shops; and the terraces' heights that get one.
    public static let paradeNumbers = ["parade.height", "parade.pavement", "parade.depth.min", "parade.depth.max", "parade.unit",
                                       "parade.join", "parade.run", "parade.terrace.low", "parade.terrace.high"]

    /// The measures a kit with period blocks gives (`numbers`), in metres: the heights a period block stands between, at
    /// least and at most; how deep it is at most (its footprint's area over its length, so a row of houses or a mansion
    /// block, not a deep office block); and how long it is at least.
    public static let periodNumbers = ["period.low", "period.high", "period.depth", "period.length"]

    public struct Tree: Sendable, Equatable {
        public var model: String
        public var tint: SIMD3<Float>
        /// The models that stand in for it from a height up (metres), lowest first: a tree of 25 m is a model of about that
        /// size, not a small one stretched, trunk and all.
        public var sizes: [Size] = []
        public struct Size: Sendable, Equatable {
            public var from: Float
            public var model: String
        }
        public init(model: String, tint: SIMD3<Float>, sizes: [Size] = []) {
            self.model = model
            self.tint = tint
            self.sizes = sizes
        }
        /// The models for a tree `height` metres tall, the best first (the others for where it isn't there).
        public func models(height: Float) -> [String] { sizes.filter { $0.from <= height }.reversed().map(\.model) + [model] }
    }

    public var styles: [Style] = []
    public var colours: [String: SIMD3<Float>] = [:]
    public var numbers: [String: Float] = [:]
    public var parts: [String: String] = [:]
    public var trees: [Tree] = []
    public var traffic: [String: String] = [:]
    /// The city data's bridges by (part of) their name, with how far the deck reaches either side of its line (metres):
    /// the river's walls give way to their abutments (`numbers["bridge.half"]` for one not listed).
    public var bridges: [(name: String, half: Float)] = []
    /// Lists by name, each entry a few strings (colours as `#rrggbb`, names): the fascias' colours by trade and the
    /// chains', a bus shelter's posters.
    public var palettes: [String: [[String]]] = [:]
    public var facades: [String: Facade] = [:]
    public var fronts: [String: Front] = [:]

    public var zones: [Zone] = []

    /// The shop fronts of one kind of place (TownZones; in a city, by what the data has round about): the first of the
    /// kit's zones a block suits is its zone, and one with no conditions suits any.
    public struct Zone: Sendable, Equatable {
        public var name: String
        /// A pictured facade whose `shops` give their trades, and those that open here.
        public var ground: String
        public var trades: [String]
        /// How many of its blocks have shops, and of its pavements people (`town.people` without it).
        public var share = 1.0
        public var people: Double?
        /// Where the data's shops of these kinds (`shopKinds`) are at least this share of those within `ground.near`.
        public var near: [String] = []
        public var nearShare = 0.5
        /// Within so many metres of a railway up on its arches.
        public var rails: Double?

        /// The kinds of shop a city's data has, by number.
        public static let shopKinds = ["shop", "pub", "cafe", "restaurant", "bar", "takeaway", "bank", "chemist"]
        public static let most = 16
    }

    /// The bays of a zone's sheet that open in it.
    public func bays(_ zone: Zone) -> [Int] {
        (facades[zone.ground]?.shops ?? []).enumerated().filter { $1.trade.map(zone.trades.contains) ?? false }.map(\.offset)
    }

    public init() {}

    public static func == (a: CityKit, b: CityKit) -> Bool {
        a.styles == b.styles && a.colours == b.colours && a.numbers == b.numbers && a.parts == b.parts && a.trees == b.trees
            && a.traffic == b.traffic && a.bridges.map(\.name) == b.bridges.map(\.name) && a.bridges.map(\.half) == b.bridges.map(\.half)
            && a.palettes == b.palettes && a.facades == b.facades && a.fronts == b.fronts && a.zones == b.zones
    }

    /// A colour by name, linear; grey where the kit hasn't got it.
    public func c(_ name: String) -> SIMD3<Float> { colours[name] ?? Atmosphere.lin(0x808080) }
    /// A colour by name times `k`.
    public func c(_ name: String, _ k: Float) -> SIMD3<Float> { c(name) * k }
    /// A number by name, `fallback` where the kit hasn't got it.
    public func n(_ name: String, _ fallback: Float = 0) -> Float { numbers[name] ?? fallback }
    /// The style `i` (the last for one out of range).
    public func style(_ i: Int) -> Style? { styles.isEmpty ? nil : styles[min(max(i, 0), styles.count - 1)] }

    public static func read(_ data: Data) throws -> CityKit {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "city-kit.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 50_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = CityKit()
        func colour(_ v: JSONValue, _ path: String) throws -> SIMD3<Float> {
            let s = try JSONValue.string(v, path)
            guard let c = ModelMaterials.colour(s) else { throw MapDecodeError(path: path, message: "a colour is \"#rrggbb\"") }
            return c
        }
        func name(_ s: String, _ path: String) throws {
            guard (1...64).contains(s.utf8.count), s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }) else {
                throw MapDecodeError(path: path, message: "a name is 1–64 letters, digits, dots and hyphens")
            }
        }
        out.styles = try top.list("styles") { v, path in
            var f = try JSONFields(v, path)
            let battlements = try f.value("battlements").map { try JSONValue.number($0, f.at("battlements")) }
            if let battlements, !(1...20).contains(battlements) { throw MapDecodeError(path: f.at("battlements"), message: "1–20 metres from one to the next") }
            let s = Style(name: try f.string("name"), colors: try f.list("colors", colour), windows: try f.bool("windows", default: true),
                          roof: try f.value("roof").map { try colour($0, f.at("roof")) }, slate: try f.value("slate").map { try colour($0, f.at("slate")) },
                          parades: try f.bool("parades", default: false), period: try f.bool("period", default: false),
                          facade: try f.optString("facade"), ground: try f.strings("ground"), front: try f.optString("front"), house: try f.optString("house"), battlements: battlements, fronts: try f.strings("fronts"))
            guard s.ground.count <= Style.mostGrounds else { throw MapDecodeError(path: f.at("ground"), message: "1–\(Style.mostGrounds) facades: where there are shops (one of them a building), and the last elsewhere") }
            guard (1...16).contains(s.colors.count) else { throw MapDecodeError(path: f.at("colors"), message: "1–16 colours") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a style (name, colors, windows, roof, slate, parades, period, facade, ground, front, house, battlements, fronts)") }
            return s
        }
        guard (1...64).contains(out.styles.count) else { throw MapDecodeError(path: "styles", message: "1–64 styles") }
        if let v = top.value("facades") {
            guard case .object(let d) = v, d.count <= Facade.most else { throw MapDecodeError(path: "facades", message: "expected up to \(Facade.most) facades by name, { \"name\": { … } }") }
            for (k, f) in d {
                guard MapWad.isName(k) else { throw MapDecodeError(path: "facades." + k, message: "a name is 1–64 of a–z 0–9 - _") }
                out.facades[k] = try Facade.read(f, "facades." + k)
            }
        }
        for (i, s) in out.styles.enumerated() {
            for (field, names) in [("facade", s.facade.map { [$0] } ?? []), ("ground", s.ground), ("front", s.front.map { [$0] } ?? []), ("house", s.house.map { [$0] } ?? [])] {
                if let missing = names.first(where: { out.facades[$0] == nil }) {
                    throw MapDecodeError(path: "styles[\(i)].\(field)", message: "“\(missing)” isn't one of the kit's facades")
                }
            }
        }
        if let v = top.value("fronts") {
            guard case .object(let d) = v, d.count <= Front.most else { throw MapDecodeError(path: "fronts", message: "expected up to \(Front.most) fronts by name, { \"name\": { … } }") }
            for (k, v) in d {
                let path = "fronts." + k
                guard MapWad.isName(k) else { throw MapDecodeError(path: path, message: "a name is 1–64 of a–z 0–9 - _") }
                var f = try JSONFields(v, path), s = Front()
                s.facade = try f.optString("facade")
                let kinds = s.facade.flatMap { out.facades[$0]?.kinds.map(\.name) }
                if let name = s.facade, kinds == nil { throw MapDecodeError(path: f.at("facade"), message: "“\(name)” isn't one of the kit's facades") }
                s.storey = try f.value("storey").map { try JSONValue.number($0, f.at("storey")) }
                s.colors = try f.optList("colors", colour)
                s.accent = try f.value("accent").map { try colour($0, f.at("accent")) }
                s.first = try f.strings("first"); s.middle = try f.strings("middle"); s.top = try f.strings("top"); s.between = try f.strings("between"); s.every = try f.optInteger("every") ?? 0
                for (key, list) in [("first", s.first), ("middle", s.middle), ("top", s.top), ("between", s.between)] {
                    if let kinds, let missing = list.first(where: { !kinds.contains($0) }) { throw MapDecodeError(path: f.at(key), message: "“\(missing)” isn't one of its facade's kinds") }
                }
                if let v = f.value("parts") {
                    guard case .object(let d) = v else { throw MapDecodeError(path: f.at("parts"), message: "expected { \"course\": \"part\" }") }
                    for (slot, p) in d {
                        guard Front.slots.contains(slot) else { throw MapDecodeError(path: f.at("parts.") + slot, message: "isn't where a front has a part (\(Front.slots.joined(separator: ", ")))") }
                        s.parts[slot] = try JSONValue.string(p, f.at("parts.") + slot)
                    }
                }
                s.oriels = try f.optInteger("oriels") ?? 0
                s.crownWidth = try f.value("crown-width").map { try JSONValue.number($0, f.at("crown-width")) }
                s.crownDepth = try f.number("crown-depth", default: 1)
                guard s.colors.count <= 16, (0...20).contains(s.oriels), (0...20).contains(s.every), (2...6).contains(s.storey ?? 3), (1...50).contains(s.crownWidth ?? 1), (0...30).contains(s.crownDepth) else {
                    throw MapDecodeError(path: path, message: "up to 16 colors, a storey of 2–6 m, oriels and every 0–20, a crown-width of 1–50 m and a crown-depth of 0–30 m")
                }
                if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a front (facade, storey, colors, accent, first, middle, top, between, every, parts, oriels, crown-width, crown-depth)") }
                out.fronts[k] = s
            }
        }
        for (i, s) in out.styles.enumerated() {
            if let missing = s.fronts.first(where: { out.fronts[$0] == nil }) { throw MapDecodeError(path: "styles[\(i)].fronts", message: "“\(missing)” isn't one of the kit's fronts") }
        }
        if let v = top.value("colours") {
            guard case .object(let d) = v else { throw MapDecodeError(path: "colours", message: "expected { \"name\": \"#rrggbb\" }") }
            for (k, c) in d {
                try name(k, "colours." + k)
                out.colours[k] = try colour(c, "colours." + k)
            }
        }
        if let v = top.value("numbers") {
            guard case .object(let d) = v else { throw MapDecodeError(path: "numbers", message: "expected { \"name\": number }") }
            for (k, x) in d {
                try name(k, "numbers." + k)
                let n = try JSONValue.number(x, "numbers." + k)
                guard n.isFinite, abs(n) <= 10_000 else { throw MapDecodeError(path: "numbers." + k, message: "a number within ±10,000") }
                out.numbers[k] = Float(n)
            }
        }
        if out.styles.contains(where: \.parades), let missing = CityKit.paradeNumbers.first(where: { out.numbers[$0] == nil }) {
            throw MapDecodeError(path: "numbers", message: "a kit with parades gives their measures: \(missing) is missing")
        }
        if out.styles.contains(where: \.period), let missing = CityKit.periodNumbers.first(where: { out.numbers[$0] == nil }) {
            throw MapDecodeError(path: "numbers", message: "a kit with period blocks gives their measures: \(missing) is missing")
        }
        if out.styles.contains(where: { !$0.fronts.isEmpty }), let missing = CityKit.frontNumbers.first(where: { out.numbers[$0] == nil }) {
            throw MapDecodeError(path: "numbers", message: "a kit with fronts gives their measures: \(missing) is missing")
        }
        for (key, slot) in [("parts", \CityKit.parts), ("traffic", \CityKit.traffic)] as [(String, WritableKeyPath<CityKit, [String: String]>)] {
            guard let v = top.value(key) else { continue }
            guard case .object(let d) = v else { throw MapDecodeError(path: key, message: "expected { \"name\": \"model\" }") }
            for (k, m) in d {
                try name(k, key + "." + k)
                let ref = try JSONValue.string(m, key + "." + k)
                guard MapProps.validRef(ref) else { throw MapDecodeError(path: key + "." + k, message: "a model is its name, or \"library:name\"") }
                out[keyPath: slot][k] = ref
            }
        }
        out.trees = try top.optList("trees") { v, path in
            var f = try JSONFields(v, path)
            let model = try f.string("model")
            guard MapWad.isName(model) else { throw MapDecodeError(path: f.at("model"), message: "one of the base's trees, by name") }
            var tint = SIMD3<Float>.one
            if let t = f.value("tint") {
                let n = try JSONValue.list(t, f.at("tint"), JSONValue.number)
                guard n.count == 3, n.allSatisfy({ (0...4).contains($0) }) else { throw MapDecodeError(path: f.at("tint"), message: "three numbers, 0–4") }
                tint = SIMD3(Float(n[0]), Float(n[1]), Float(n[2]))
            }
            let sizes = try f.optList("sizes") { v, path in
                var z = try JSONFields(v, path)
                let size = Tree.Size(from: Float(try z.number("from")), model: try z.string("model"))
                guard MapWad.isName(size.model), (0...100).contains(size.from) else { throw MapDecodeError(path: path, message: "a height from 0 to 100 m, and one of the base's trees by name") }
                if let extra = z.unknownKeys().first { throw MapDecodeError(path: z.at(extra), message: "isn't a field of a tree's size (from, model)") }
                return size
            }
            guard sizes.count <= 8, zip(sizes, sizes.dropFirst()).allSatisfy({ $0.from < $1.from }) else { throw MapDecodeError(path: f.at("sizes"), message: "up to 8, lowest first") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a tree (model, tint, sizes)") }
            return Tree(model: model, tint: tint, sizes: sizes)
        }
        out.bridges = try top.optList("bridges") { v, path in
            var f = try JSONFields(v, path)
            let b = (name: try f.string("name"), half: Float(try f.number("half")))
            guard !b.name.isEmpty, b.name.count <= 64, (0...100).contains(b.half) else { throw MapDecodeError(path: path, message: "a name, and a half width of 0–100 m") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a bridge (name, half)") }
            return b
        }
        if let v = top.value("palettes") {
            guard case .object(let d) = v else { throw MapDecodeError(path: "palettes", message: "expected { \"name\": [[\"#rrggbb\", …], …] }") }
            for (k, list) in d {
                try name(k, "palettes." + k)
                let rows = try JSONValue.list(list, "palettes." + k) { row, path in try JSONValue.list(row, path, JSONValue.string) }
                guard rows.count <= 256, rows.allSatisfy({ (1...8).contains($0.count) && $0.allSatisfy { (1...64).contains($0.utf8.count) } }) else {
                    throw MapDecodeError(path: "palettes." + k, message: "up to 256 entries of 1–8 short strings")
                }
                for row in rows { for c in row where c.hasPrefix("#") && ModelMaterials.colour(c) == nil { throw MapDecodeError(path: "palettes." + k, message: "\(c) isn't a colour") } }
                out.palettes[k] = rows
            }
        }
        out.zones = try top.optList("zones") { v, path in
            var f = try JSONFields(v, path)
            var z = Zone(name: try f.string("name"), ground: try f.string("ground"), trades: try f.strings("trades"))
            guard MapWad.isName(z.name) else { throw MapDecodeError(path: f.at("name"), message: "a zone's name is 1–64 of a–z 0–9 - _") }
            guard let facade = out.facades[z.ground], facade.picture != nil else { throw MapDecodeError(path: f.at("ground"), message: "“\(z.ground)” isn't one of the kit's facades with a picture") }
            guard !out.bays(z).isEmpty else { throw MapDecodeError(path: f.at("trades"), message: "none of the shops of “\(z.ground)” has one of these trades") }
            z.share = try f.number("share", default: 1)
            z.people = try f.value("people").map { try JSONValue.number($0, f.at("people")) }
            guard (0...1).contains(z.share), (0...1).contains(z.people ?? 0) else { throw MapDecodeError(path: path, message: "shares are 0–1") }
            z.near = try f.strings("near")
            guard z.near.allSatisfy(Zone.shopKinds.contains) else { throw MapDecodeError(path: f.at("near"), message: "kinds of shop: " + Zone.shopKinds.joined(separator: ", ")) }
            z.nearShare = try f.number("nearShare", default: 0.5)
            guard (0...1).contains(z.nearShare) else { throw MapDecodeError(path: f.at("nearShare"), message: "0–1") }
            z.rails = try f.value("rails").map { try JSONValue.number($0, f.at("rails")) }
            guard (0...200).contains(z.rails ?? 0) else { throw MapDecodeError(path: f.at("rails"), message: "0–200 m") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a zone (name, ground, trades, share, people, near, nearShare, rails)") }
            return z
        }
        guard out.zones.count <= Zone.most else { throw MapDecodeError(path: "zones", message: "at most \(Zone.most)") }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of city-kit.json (styles, facades, fronts, colours, numbers, parts, trees, traffic, bridges, palettes, zones)") }
        return out
    }
}

extension CityKit {
    /// The parts that are the base's plants by name (`reeds`, `bush`, `willow`, `birch`, `broadleaf-tree`…), not
    /// models: the lake islands' reeds, shrubs and trees.
    public static let plantParts: Set<String> = ["island.reeds", "island.shrub", "island.willow", "island.birch", "island.tree"]

    /// city-kit.json checked against a map: read, then every part and parked model it names is in `models` (or a
    /// library's, `library:name`), but the plants (`plantParts`), which are the base's by name.
    public static func check(_ data: Data, models: Set<String>, textures: Set<String>? = nil) -> (kit: CityKit?, issues: [MapIssue]) {
        let path = "city-kit.json"
        let kit: CityKit
        do { kit = try read(data) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
        var out: [MapIssue] = []
        for (key, list) in [("parts", kit.parts), ("traffic", kit.traffic)] {
            for (name, m) in list.sorted(by: { $0.key < $1.key }) where !m.contains(":") && !models.contains(m) && !(key == "parts" && plantParts.contains(name)) {
                out.append(.error("\(path) \(key).\(name)", "“\(m)” isn't in models/ (or a library's, \"library:name\")"))
            }
        }
        for (name, f) in kit.facades.sorted(by: { $0.key < $1.key }) {
            for (key, t) in [("picture", f.picture), ("night", f.night)] {
                if let t, let textures, !textures.contains(t) { out.append(.error("\(path) facades.\(name).\(key)", "“\(t)” isn't in textures/")) }
            }
            for part in Set(f.shops.compactMap(\.outside)).sorted() where kit.parts[part] == nil {
                out.append(.error("\(path) facades.\(name).shops", "“\(part)” isn't one of the kit's parts"))
            }
        }
        for (name, f) in kit.fronts.sorted(by: { $0.key < $1.key }) {
            for (slot, part) in f.parts.sorted(by: { $0.key < $1.key }) where kit.parts[part] == nil {
                out.append(.error("\(path) fronts.\(name).parts.\(slot)", "“\(part)” isn't one of the kit's parts"))
            }
        }
        return (kit, out)
    }
}
