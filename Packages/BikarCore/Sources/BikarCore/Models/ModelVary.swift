import Foundation
#if canImport(simd)
import simd
#endif

/// How each copy of a placed model differs from the next (AGENTS.md, props.json's `vary`): a size drawn from a range, and
/// for each tint material (`clothes`, `paint`…) a colour drawn from a palette. Any placement of many copies can carry
/// one: a crowd, a prop `along` a road or `scatter`ed.
///
/// ```json
/// "vary": { "scale": [0.92, 1.08], "tint": { "clothes": ["#edeae4", "#d8d4cc"], "skin": ["#e8b030"] } }
/// ```
public struct ModelVary: Sendable, Equatable {
    /// The range a copy's size is drawn from (1 is the model's own); nil for every copy at its own size.
    public var scale: ClosedRange<Float>?
    /// Each tint material's palette, linear; a copy takes one colour from each.
    public var tint: [String: [SIMD3<Float>]] = [:]

    public init(scale: ClosedRange<Float>? = nil, tint: [String: [SIMD3<Float>]] = [:]) {
        self.scale = scale
        self.tint = tint
    }

    /// One copy's size and colours, drawn from `rng` (the same draws every time for the same seed). The tints are
    /// drawn in their names' order.
    public func draw<R: RandomNumberGenerator>(_ rng: inout R) -> (scale: Float, tints: [String: SIMD3<Float>]) {
        let s = scale.map { $0.lowerBound == $0.upperBound ? $0.lowerBound : Float.random(in: $0, using: &rng) } ?? 1
        var tints: [String: SIMD3<Float>] = [:]
        for name in tint.keys.sorted() {
            guard let palette = tint[name], !palette.isEmpty else { continue }
            tints[name] = palette[palette.count == 1 ? 0 : Int.random(in: 0..<palette.count, using: &rng)]
        }
        return (s, tints)
    }

    /// Reads `{"scale": [a, b], "tint": {"name": ["#rrggbb", …]}}`, strictly: sizes 0.1–10 with a ≤ b, tints only
    /// on tint materials (`ModelMaterials.isTint`), palettes of 1–64 colours.
    public static func read(_ v: JSONValue, at path: String) throws -> ModelVary {
        var f = try JSONFields(v, path)
        var out = ModelVary()
        if let s = f.value("scale") {
            guard case .array(let a) = s, a.count == 2, case .number(let lo) = a[0], case .number(let hi) = a[1],
                  lo >= 0.1, hi <= 10, lo <= hi else {
                throw MapDecodeError(path: f.at("scale"), message: "scale is [smallest, largest], each 0.1–10")
            }
            out.scale = Float(lo)...Float(hi)
        }
        if let t = f.value("tint") {
            guard case .object(let list) = t else { throw MapDecodeError(path: f.at("tint"), message: "tint is { \"material\": [\"#rrggbb\", …] }") }
            for (name, value) in list {
                let at = f.at("tint") + "." + name
                guard ModelMaterials.isTint(name) else {
                    throw MapDecodeError(path: at, message: "only tint materials (kit, accent, skin, hair, clothes, paint, and those with a -word) vary")
                }
                guard case .array(let colours) = value, (1...64).contains(colours.count) else {
                    throw MapDecodeError(path: at, message: "a palette is 1–64 colours, \"#rrggbb\"")
                }
                out.tint[name] = try colours.map { c in
                    guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: at, message: "a colour is \"#rrggbb\"") }
                    return lin
                }
            }
        }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of vary (scale, tint)") }
        return out
    }
}

/// The crowds a country has in place of the authored people (`Base/crowds.json`): by country (a biome's name, as
/// `world.regions` names them), the models the crowd is made of (each with its arms as `arm-left` and `arm-right`, as
/// the people's are), how each copy varies, and how many wave a flag.
///
/// ```json
/// { "crowds": { "mars": { "models": ["spectator-mars-1", "spectator-mars-2"], "flags": 0.22,
///                         "vary": { "scale": [0.97, 1.03], "tint": { "clothes": ["#edeae4"] } } } } }
/// ```
///
/// A map's crowd can gather round its set pieces (`gather`: the people of Jezero's base, `Maps/velora/crowds.json`).
public struct CrowdBook: Sendable, Equatable {
    public struct Crowd: Sendable, Equatable {
        /// Model references (`base:<name>`, or a bare name for the base's).
        public var models: [String]
        public var vary: ModelVary
        /// The share of the crowd waving a flag, 0–1.
        public var flags: Float
        /// Where this country's crowd gathers, if it doesn't line every climb.
        public var gather: Gather? = nil
    }

    /// A crowd that gathers round the map's set pieces of some kinds (landmarks.json's `sites`), as people would round a
    /// base in country nobody lives in: the race's crowds (the start's, the finish's, the climbs') stand only within
    /// `within` metres of one, and a crowd watches wherever a ridden road passes within `watch`; further out, each
    /// climb's crowd is `groups` small groups at its top, each beside one of the vehicles they came in (`parked`),
    /// coloured by `tints` in turn. `turnout` is the share of a full crowd that comes out within reach (the race's crowds
    /// and the watchers; the groups are as they are).
    ///
    /// ```json
    /// "gather": { "at": ["marsbase"], "within": 600, "watch": 220, "turnout": 0.35, "parked": ["mars-buggy"], "groups": 2,
    ///             "tints": [{ "paint": "#d8d4cc", "accent": "#2a2c32" }, { "paint": "#c8322e" }] }
    /// ```
    public struct Gather: Sendable, Equatable {
        /// The set pieces' kinds (1–8).
        public var at: [String]
        /// Metres from one that the race's crowds stand within (50–5,000).
        public var within: Float
        /// Metres from one that a crowd watches any ridden road within (0 to `within`; a third of it, left out).
        public var watch: Float
        /// The share of a full crowd that turns out within reach, 0–1 (all of it, left out).
        public var turnout: Float = 1
        /// The vehicles parked beside the groups out on the climbs: model references as `models` (0–8).
        public var parked: [String]
        /// How many groups watch a climb out of reach (0–4).
        public var groups: Int
        /// The parked vehicles' tint materials' colours (linear), one set for each in turn (0–16 sets); none, their own.
        public var tints: [[String: SIMD3<Float>]] = []

        static func read(_ v: JSONValue, at path: String) throws -> Gather {
            var f = try JSONFields(v, path)
            let at = try f.strings("at")
            guard (1...8).contains(at.count), at.allSatisfy(ModelNames.isValid) else {
                throw MapDecodeError(path: f.at("at"), message: "1–8 kinds of the map's set pieces (landmarks.json's sites)")
            }
            let within = try f.number("within", default: 600)
            guard (50...5000).contains(within) else { throw MapDecodeError(path: f.at("within"), message: "50–5,000 metres") }
            let watch = try f.number("watch", default: within / 3)
            guard (0...within).contains(watch) else { throw MapDecodeError(path: f.at("watch"), message: "0 to within's metres") }
            let turnout = try f.number("turnout", default: 1)
            guard (0...1).contains(turnout) else { throw MapDecodeError(path: f.at("turnout"), message: "a share, 0–1") }
            let parked = try f.strings("parked")
            guard parked.count <= 8, parked.allSatisfy({ ModelNames.isValid($0.split(separator: ":").last.map(String.init) ?? "") }) else {
                throw MapDecodeError(path: f.at("parked"), message: "0–8 vehicles, each its model's name (\"mars-buggy\") or \"base:<name>\"")
            }
            let groups = try f.optInteger("groups") ?? 2
            guard (0...4).contains(groups) else { throw MapDecodeError(path: f.at("groups"), message: "0–4 groups a climb") }
            let tints: [[String: SIMD3<Float>]] = try f.optList("tints") { v, at in
                guard case .object(let pairs) = v, (1...16).contains(pairs.count) else {
                    throw MapDecodeError(path: at, message: "a set of tints: { \"paint\": \"#rrggbb\", … }")
                }
                var set: [String: SIMD3<Float>] = [:]
                for (name, c) in pairs {
                    guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: at, message: "a colour is \"#rrggbb\"") }
                    set[name] = lin
                }
                return set
            }
            guard tints.count <= 16 else { throw MapDecodeError(path: f.at("tints"), message: "up to 16 sets of tints") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of gather (at, within, watch, turnout, parked, groups, tints)") }
            return Gather(at: at, within: Float(within), watch: Float(watch), turnout: Float(turnout), parked: parked, groups: groups, tints: tints)
        }
    }

    public var crowds: [String: Crowd] = [:]

    public init(crowds: [String: Crowd] = [:]) { self.crowds = crowds }

    public static func read(_ data: Data) throws -> CrowdBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "crowds.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 20_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        guard case .object(let list) = try top.need("crowds") else { throw MapDecodeError(path: "crowds", message: "expected { \"country\": { … } }") }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of crowds.json") }
        var out = CrowdBook()
        for (country, value) in list {
            let path = "crowds." + country
            var f = try JSONFields(value, path)
            guard case .array(let names) = try f.need("models"), (1...32).contains(names.count) else {
                throw MapDecodeError(path: f.at("models"), message: "1–32 model names")
            }
            let models: [String] = try names.map {
                guard case .string(let s) = $0, ModelNames.isValid(s.split(separator: ":").last.map(String.init) ?? "") else {
                    throw MapDecodeError(path: f.at("models"), message: "a model is its name (\"spectator-mars-1\") or \"base:<name>\"")
                }
                return s
            }
            let vary = try f.value("vary").map { try ModelVary.read($0, at: f.at("vary")) } ?? ModelVary()
            let flags = try f.number("flags", default: 0)
            guard (0...1).contains(flags) else { throw MapDecodeError(path: f.at("flags"), message: "flags is a share, 0–1") }
            let gather = try f.value("gather").map { try Gather.read($0, at: f.at("gather")) }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a crowd (models, vary, flags, gather)") }
            out.crowds[country] = Crowd(models: models, vary: vary, flags: Float(flags), gather: gather)
        }
        return out
    }
}

/// Herds (`Base/herds.json`): animals grazing together, placed wherever a map puts a landmark of the herd's kind (a
/// `deer` spot in Richmond Park's data). Each herd is a model, how many, how far they spread from the spot (a circle's
/// radius), how close two may stand, how far each sinks into the grass, and how the copies vary.
///
/// ```json
/// { "herds": { "deer": { "model": "deer", "count": 7, "spread": 14, "spacing": 2.2, "sink": 0.05,
///                        "vary": { "scale": [0.88, 1.18] } } } }
/// ```
public struct HerdBook: Sendable, Equatable {
    public struct Herd: Sendable, Equatable {
        public var model: String
        public var count: Int
        public var spread: Float
        public var spacing: Float
        public var sink: Float
        public var vary: ModelVary
    }

    public var herds: [String: Herd] = [:]

    public init(herds: [String: Herd] = [:]) { self.herds = herds }

    public static func read(_ data: Data) throws -> HerdBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "herds.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 20_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        guard case .object(let list) = try top.need("herds") else { throw MapDecodeError(path: "herds", message: "expected { \"kind\": { … } }") }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of herds.json") }
        var out = HerdBook()
        for (kind, value) in list {
            var f = try JSONFields(value, "herds." + kind)
            guard case .string(let model) = try f.need("model"), ModelNames.isValid(model.split(separator: ":").last.map(String.init) ?? "") else {
                throw MapDecodeError(path: f.at("model"), message: "a model is its name (\"deer\") or \"base:<name>\"")
            }
            let count = try f.number("count"), spread = try f.number("spread")
            let spacing = try f.number("spacing", default: 0), sink = try f.number("sink", default: 0)
            guard (1...200).contains(count), count == count.rounded() else { throw MapDecodeError(path: f.at("count"), message: "1–200 animals") }
            guard spread > 0, spread <= 2000 else { throw MapDecodeError(path: f.at("spread"), message: "spread is 0–2000 m") }
            guard spacing >= 0, spacing <= 100, abs(sink) <= 5 else { throw MapDecodeError(path: f.at("spacing"), message: "spacing is 0–100 m, sink within 5 m") }
            let vary = try f.value("vary").map { try ModelVary.read($0, at: f.at("vary")) } ?? ModelVary()
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a herd (model, count, spread, spacing, sink, vary)") }
            out.herds[kind] = Herd(model: model, count: Int(count), spread: Float(spread), spacing: Float(spacing), sink: Float(sink), vary: vary)
        }
        return out
    }
}


/// Flocks (`Base/flocks.json`): birds wheeling round a spot a map gives, in rings. Each flock is a model (one bird,
/// its front towards −z, its wings along x), and for each ring how many, how wide (a share of the radius the map gives),
/// how high above the spot and how fast it turns (seconds a turn; below 0, the other way); each bird is spread
/// round its ring (`spread`: a share of the ring's radius), up and down (`height`, metres), sized (`size`), banked into
/// the turn (`bank`: how far its wings tilt up on the outside), and the whole ring rises and falls by `bob` metres.
///
/// ```json
/// { "flocks": { "gulls": { "model": "gull", "rings": [ { "count": 8, "radius": 1, "period": 27 },
///                                                      { "count": 5, "radius": 0.55, "period": -18, "lift": 7 } ],
///                          "spread": [0.75, 1.2], "height": [-5, 5], "size": [1.3, 1.8], "bank": 0.22, "bob": 3 } } }
/// ```
public struct FlockBook: Sendable, Equatable {
    public struct Ring: Sendable, Equatable {
        public var count: Int
        public var radius: Float
        public var period: Double
        public var lift: Float
    }

    public struct Flock: Sendable, Equatable {
        public var model: String
        public var rings: [Ring]
        public var spread: ClosedRange<Float>
        public var height: ClosedRange<Float>
        public var size: ClosedRange<Float>
        public var bank: Float
        public var bob: Float
    }

    public var flocks: [String: Flock] = [:]

    public init(flocks: [String: Flock] = [:]) { self.flocks = flocks }

    public static func read(_ data: Data) throws -> FlockBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "flocks.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 20_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        guard case .object(let list) = try top.need("flocks") else { throw MapDecodeError(path: "flocks", message: "expected { \"kind\": { … } }") }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of flocks.json") }
        var out = FlockBook()
        for (kind, value) in list {
            var f = try JSONFields(value, "flocks." + kind)
            let model = try f.string("model")
            guard MapProps.validRef(model) else { throw MapDecodeError(path: f.at("model"), message: "a model is its name (\"gull\") or \"base:<name>\"") }
            let rings: [Ring] = try f.list("rings") { v, path in
                var r = try JSONFields(v, path)
                let count = try r.integer("count"), radius = try r.number("radius", default: 1)
                let period = try r.number("period"), lift = try r.number("lift", default: 0)
                guard (1...200).contains(count) else { throw MapDecodeError(path: r.at("count"), message: "1–200 birds a ring") }
                guard radius > 0, radius <= 10 else { throw MapDecodeError(path: r.at("radius"), message: "radius is a share of the flock's, 0–10") }
                guard abs(period) >= 1, abs(period) <= 3600 else { throw MapDecodeError(path: r.at("period"), message: "period is 1–3,600 seconds a turn (below 0 the other way)") }
                guard abs(lift) <= 500 else { throw MapDecodeError(path: r.at("lift"), message: "lift is within 500 m") }
                if let extra = r.unknownKeys().first { throw MapDecodeError(path: r.at(extra), message: "isn't a field of a ring (count, radius, period, lift)") }
                return Ring(count: count, radius: Float(radius), period: period, lift: Float(lift))
            }
            guard (1...8).contains(rings.count) else { throw MapDecodeError(path: f.at("rings"), message: "1–8 rings") }
            func range(_ key: String, _ d: ClosedRange<Float>, _ ok: ClosedRange<Double>) throws -> ClosedRange<Float> {
                guard let v = f.value(key) else { return d }
                guard case .array(let a) = v, a.count == 2, case .number(let lo) = a[0], case .number(let hi) = a[1], lo <= hi, ok.contains(lo), ok.contains(hi) else {
                    throw MapDecodeError(path: f.at(key), message: "\(key) is [least, most], within \(ok.lowerBound)–\(ok.upperBound)")
                }
                return Float(lo)...Float(hi)
            }
            let flock = Flock(model: model, rings: rings, spread: try range("spread", 1...1, 0...10), height: try range("height", 0...0, -500...500),
                              size: try range("size", 1...1, 0.05...20), bank: Float(try f.number("bank", default: 0)), bob: Float(try f.number("bob", default: 0)))
            guard abs(flock.bank) <= 2, abs(flock.bob) <= 100 else { throw MapDecodeError(path: f.at("bank"), message: "bank is within 2, bob within 100 m") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a flock (model, rings, spread, height, size, bank, bob)") }
            out.flocks[kind] = flock
        }
        return out
    }
}
