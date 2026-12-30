import Foundation

/// Which models line and cross the roads (`Base/furniture.json`): each country's street lamp, the race's arches, the
/// bunting and the warning sign.
///
/// ```json
/// { "lamps": { "city": { "model": "street-lamp-city", "foot": 1.12, "light": [0.88, 7.15], "color": "#ffb061", "strength": 3 } },
///   "arches": { "finish": { "model": "arch-finish" },
///               "sprint": { "model": "arch-sprint", "words": { "color": "#f6f5f1", "glow": 0.4 } } },
///   "livery": { "figures": "figure" }, "bunting": "bunting", "warning": "warning-sign" }
/// ```
///
/// - A lamp's front (−z) is over the road. `foot`: how far behind the model's origin its post stands. `light`: where its
///   light is, metres in front of the origin and up; its `color` times its `strength`.
///   `banner`: a model that hangs on its post, in the lamp's own frame.
/// - `livery`: the race's own signs, one family along every course (`Livery`).
/// - An arch with `words` has its lettering in a part named `words`, which the ride leaves out to write its own there (a
///   climb's name, a sprint's time): the top line in `color`, the one under it in `under` (`color` without it), shining
///   at night by `glow`. An arch without `words` says what its model says.
public struct FurnitureBook: Sendable, Equatable {
    public struct Lamp: Sendable, Equatable {
        public var model: String
        public var foot: Float
        public var out: Float
        public var up: Float
        public var color: UInt32
        public var strength: Float
        public var banner: String?
    }

    /// The race's livery: the pylon at each kilometre or mile, the paint on the road past it and at a climb's foot, and the
    /// boards round a sharp bend.
    ///
    /// ```json
    /// { "figures": "figure",
    ///   "distance": { "model": "distance-pylon", "out": 2.2, "number": [-0.3, 1.35, 0.7, 0.95], "unit": [-0.3, 0.85, 0.7, 0.3], "face": 0.168 },
    ///   "road": { "model": "road-stripes", "number": [-2.6, 4.6, 2, 6.4], "unit": [-2.6, 2, 2, 1.9], "digit": 1.1 },
    ///   "flash": { "model": "road-flash", "number": [-2.6, 4.2, 2, 6.4], "unit": [-2.6, 1.6, 2, 1.9], "digit": 1.1 },
    ///   "banners": 260, "streets": { "every": 1250, "length": 220 },
    ///   "bends": { "left": "bend-board-left", "right": "bend-board-right", "radius": 100, "turn": 16, "every": 8, "most": 6, "out": 1.9 } }
    /// ```
    ///
    /// - `figures`: the numerals' models, `<figures>-0` to `-9`, `-km`, `-mi` and `-percent`: each 1 m high, read from -z.
    /// - `number`, `unit`: the boxes they're written in, `[middle, foot, width, height]` in the model's own frame (x, and up a
    ///   pylon or, on the road, on along it). `face`: how far in front of the pylon's middle; `digit`: the widest one is drawn.
    /// - `road`: the paint where the race is made, past the start, before the finish and at a climb's foot. `flash`: the paint at
    ///   the other kilometres (`road`'s, without it).
    /// - `banners`: the lamps' banners hang only within so many metres of the start, the finish, and a climb's foot and top
    ///   (everywhere, without it).
    /// - `bends`: a bend tighter than `radius` metres that turns the road by `turn` degrees or more has a board every `every`
    ///   metres round its outside, `most` at the most, `out` metres from the road's edge.
    public struct Livery: Sendable, Equatable {
        public struct Box: Sendable, Equatable {
            public var middle: Float, foot: Float, width: Float, height: Float
        }

        public struct Sign: Sendable, Equatable {
            public var model: String
            public var number: Box
            public var unit: Box
            public var digit: Float
            public var out: Float
            public var face: Float
        }

        public struct Bends: Sendable, Equatable {
            public var left: String
            public var right: String
            public var radius: Float
            /// Degrees.
            public var turn: Float
            public var every: Float
            public var most: Int
            public var out: Float
        }

        public var figures: String
        public var distance: Sign?
        public var road: Sign?
        public var flash: Sign?
        public var banners: Float?
        /// In a real city, the lamps' banners also hang along a run of `length` metres in every `every`.
        public var streets: Streets?
        public struct Streets: Sendable, Equatable { public var every: Float, length: Float }
        public var bends: Bends?
    }

    public struct Words: Sendable, Equatable {
        public var color: UInt32
        public var under: UInt32
        public var glow: Float
    }

    public struct Arch: Sendable, Equatable {
        public var model: String
        public var words: Words?
    }

    /// What stands across a road (`arches`' names): a free ride's line, a workout's rep, and a race's arches.
    public enum ArchKind: String, Sendable, CaseIterable {
        case line, effort, rollOut = "roll-out", raceStart = "race-start", finish, flammeRouge = "flamme-rouge", summit = "king-of-the-hill", sprint

        /// Whether its words change from one course to the next (a route's, a climb's or a sprint's name, a workout's rep):
        /// the ride writes them, so its entry must have `words`.
        public var changes: Bool { [.line, .effort, .rollOut, .summit, .sprint].contains(self) }
    }

    /// By the country they stand in (map.json's biomes).
    public var lamps: [Biome: Lamp] = [:]
    public var arches: [ArchKind: Arch] = [:]
    public var livery: Livery?
    public var bunting: String?
    public var warning: String?

    public init() {}

    public static func read(_ data: Data) throws -> FurnitureBook {
        guard data.count <= 1 << 16 else { throw MapDecodeError(path: "", message: "furniture.json is over 64 KB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 2_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        func model(_ s: String, _ path: String) throws -> String {
            guard MapProps.validRef(s) else { throw MapDecodeError(path: path, message: "a model is its name (\"bunting\") or \"base:<name>\"") }
            return s.contains(":") ? s : "base:" + s
        }
        func done(_ f: JSONFields, _ what: String) throws {
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of \(what)") }
        }
        var top = try JSONFields(json, "")
        var out = FurnitureBook()
        if case .object(let list)? = top.value("lamps") {
            for (country, value) in list {
                var f = try JSONFields(value, "lamps." + country)
                let biome = try RoadsideBook.biome(country, "lamps." + country)
                let light = try f.point("light"), foot = try f.number("foot", default: 0), strength = try f.number("strength", default: 1)
                guard abs(foot) <= 5, abs(light.x) <= 10, light.y > 0, light.y <= 20 else { throw MapDecodeError(path: f.at("light"), message: "a lamp's foot is within 5 m, its light within 10 m and up to 20 m high") }
                guard strength >= 0, strength <= 10 else { throw MapDecodeError(path: f.at("strength"), message: "strength is 0–10") }
                out.lamps[biome] = Lamp(model: try model(try f.string("model"), f.at("model")), foot: Float(foot), out: Float(light.x), up: Float(light.y),
                                          color: try VillageBook.hex(try f.need("color"), f.at("color")), strength: Float(strength),
                                          banner: try f.optString("banner").map { try model($0, f.at("banner")) })
                try done(f, "a lamp (model, foot, light, color, strength, banner)")
            }
        }
        if case .object(let list)? = top.value("arches") {
            for (name, value) in list {
                guard let kind = ArchKind(rawValue: name) else {
                    throw MapDecodeError(path: "arches." + name, message: "isn't an arch (\(ArchKind.allCases.map(\.rawValue).joined(separator: ", ")))")
                }
                var f = try JSONFields(value, "arches." + name)
                var arch = Arch(model: try model(try f.string("model"), f.at("model")))
                if let v = f.value("words") {
                    var g = try JSONFields(v, f.at("words"))
                    let color = try VillageBook.hex(try g.need("color"), g.at("color"))
                    let under = try g.value("under").map { try VillageBook.hex($0, g.at("under")) } ?? color, glow = try g.number("glow", default: 0.4)
                    guard glow >= 0, glow <= 4 else { throw MapDecodeError(path: g.at("glow"), message: "glow is 0–4") }
                    arch.words = Words(color: color, under: under, glow: Float(glow))
                    try done(g, "an arch's words (color, under, glow)")
                }
                guard arch.words != nil || !kind.changes else { throw MapDecodeError(path: f.at("words"), message: "is missing: what this arch says changes, so the ride writes it") }
                try done(f, "an arch (model, words)")
                out.arches[kind] = arch
            }
        }
        if let v = top.value("livery") {
            var f = try JSONFields(v, "livery")
            /// A number that must lie in `range`.
            func number(_ g: inout JSONFields, _ key: String, _ range: ClosedRange<Double>, default d: Double? = nil) throws -> Float {
                let x = try d.map { try g.number(key, default: $0) } ?? g.number(key)
                guard range.contains(x) else { throw MapDecodeError(path: g.at(key), message: "\(key) is \(range.lowerBound) to \(range.upperBound)") }
                return Float(x)
            }
            func box(_ g: inout JSONFields, _ key: String) throws -> Livery.Box {
                let n = try g.list(key) { try JSONValue.number($0, $1) }
                guard n.count == 4, n.allSatisfy({ abs($0) <= 50 }), n[2] > 0, n[3] > 0 else { throw MapDecodeError(path: g.at(key), message: "a box is [middle, foot, width, height], within 50 m") }
                return Livery.Box(middle: Float(n[0]), foot: Float(n[1]), width: Float(n[2]), height: Float(n[3]))
            }
            func sign(_ key: String) throws -> Livery.Sign? {
                guard let v = f.value(key) else { return nil }
                var g = try JSONFields(v, f.at(key))
                let sign = Livery.Sign(model: try model(try g.string("model"), g.at("model")), number: try box(&g, "number"), unit: try box(&g, "unit"),
                                       digit: try number(&g, "digit", 0...10, default: 10), out: try number(&g, "out", 0...20, default: 0), face: try number(&g, "face", 0...5, default: 0))
                try done(g, "a livery's sign (model, number, unit, digit, out, face)")
                return sign
            }
            var livery = Livery(figures: try model(try f.string("figures"), f.at("figures")), distance: try sign("distance"), road: try sign("road"), flash: try sign("flash"))
            if f.value("banners") != nil { livery.banners = try number(&f, "banners", 0...100_000) }
            if let v = f.value("streets") {
                var g = try JSONFields(v, f.at("streets"))
                let every = try number(&g, "every", 100...100_000), length = try number(&g, "length", 0...100_000)
                livery.streets = .init(every: every, length: length)
                try done(g, "a livery's streets (every, length)")
            }
            if let v = f.value("bends") {
                var g = try JSONFields(v, f.at("bends"))
                livery.bends = Livery.Bends(left: try model(try g.string("left"), g.at("left")), right: try model(try g.string("right"), g.at("right")),
                                            radius: try number(&g, "radius", 5...500), turn: try number(&g, "turn", 5...360), every: try number(&g, "every", 2...100),
                                            most: Int(try number(&g, "most", 1...20)), out: try number(&g, "out", 0.5...20))
                try done(g, "a livery's bends (left, right, radius, turn, every, most, out)")
            }
            try done(f, "the livery (figures, distance, road, flash, banners, streets, bends)")
            out.livery = livery
        }
        out.bunting = try top.optString("bunting").map { try model($0, "bunting") }
        out.warning = try top.optString("warning").map { try model($0, "warning") }
        try done(top, "furniture.json (lamps, arches, livery, bunting, warning)")
        return out
    }
}
