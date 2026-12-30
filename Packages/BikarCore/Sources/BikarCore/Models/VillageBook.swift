import Foundation

/// A map's `villages.json` (AGENTS.md, "villages.json: how the villages are built"): the ways of building (styles:
/// what walls and roofs are made of and in what colours, the roofs' forms and pitch), which style each village and
/// region builds in, and for each kind of village how its street is laid out: the houses at its heart, in its gardens
/// and at its edge (models, by share), its shops' names, its lamps, the furniture at its kerb, its square (a scene), and
/// whether it has a pier, a lake shore with jetties or a working quay. The villages themselves (a name, a kind, a centre
/// and a reach) are the map's own places; this says how each kind is built. Read strictly, as everything a map brings.
public struct VillageBook: Sendable, Equatable {
    /// A material and the colours it comes in (`#rrggbb`, kept as numbers).
    public struct Skin: Sendable, Equatable {
        /// A building material (`ModelMaterials.buildMaterials`: brick, ashlar, render, pantile…).
        public var material: String
        public var colours: [UInt32]
        public init(_ material: String, _ colours: [UInt32]) { self.material = material; self.colours = colours }
    }

    /// A way of building: most houses in `walls`, about `oddChance` of them in `odd`, under `roofs`; flat roofs finished
    /// in `flat`; a plinth of `socle` on `socleChance` of them; shutters, trim and (`surrounds`) window surrounds in
    /// those colours; the roof forms dealt (`hip`, `gable`, `flat`; list one twice to weight it), their pitch (the rise
    /// over half the span) and eaves; the chimney's own material; and `roof`, the family of house models whose roofs
    /// suit it (`low`, `steep`…: the models are `<house>-<form>-<roof>`).
    public struct Style: Sendable, Equatable {
        public var walls: [Skin]
        public var odd: [Skin] = []
        public var oddChance: Double = 0
        public var roofs: [Skin]
        public var flat: Skin
        public var socle: Skin?
        public var socleChance: Double = 0
        public var shutters: [UInt32] = []
        public var trim: [UInt32]
        public var surrounds = false
        public var forms: [String]
        public var pitch: ClosedRange<Double>
        public var eaves: Double
        public var chimney: Skin?
        public var roof: String
    }

    /// One choice of what stands on a plot: `share` of the plots (the shares of a zone's choices add up to at most 1;
    /// what's left is an empty plot), one of `houses` (model references without their roof's suffix), a shop with one
    /// of the kind's names over it when `shop`.
    public struct Choice: Sendable, Equatable {
        public var share: Double
        public var houses: [String]
        public var shop = false
        /// Only for a house whose walls are one of these materials (empty: any); the shares are counted among the
        /// choices that suit the house.
        public var walls: [String] = []
    }

    /// How a kind of village is laid out (each zone's choices: its heart, `core`; its gardens, `inner`; its edge).
    public struct Kind: Sendable, Equatable {
        public var core: [Choice] = []
        public var inner: [Choice] = []
        public var edge: [Choice] = []
        public var shops: [String] = []
        /// The street lamp (a model).
        public var lamp: String?
        /// What stands at the kerb in the heart of the village (a model: a bollard, a planter).
        public var kerb: String?
        /// Bunting across the street in its heart.
        public var bunting = true
        /// A string of lights across the street in its heart (a model, spanning the road as the bunting does).
        public var lights: String?
        /// What its shops light their fronts with at night: a tube under each sign and its light on the pavement, in one of
        /// these colours.
        public var neon: [UInt32] = []
        /// What runs along the kerb in its gardens: `wall` or `fence` (the roadside's own), on the right or left.
        public var lane: String?
        /// The scene laid out as its square where the road comes nearest the village's middle.
        public var square: String?
        /// A pier out over the sea where its road runs by the water; jetties where it runs by a lake; a working quay
        /// with its wall, bollards, boats, cranes and marina.
        public var pier = false
        public var jetties = false
        public var quay = false
        /// Boats on trailers among the cars at the kerb.
        public var boats = false
        /// The cars parked at the kerb (models with a `paint` tint), one picked for each.
        public var cars: [String] = []
        /// A quay's lighthouse, at its mole (a model).
        public var light: String?
        /// The scenes (of about 36 m each way) laid on a quay town's empty blocks near the road: a container yard, a lawn.
        public var yards: [String] = []
        /// Cars and the like at the kerb.
        public var streetLife = true
        /// Troughs of flowers at the houses' fronts, and washing on a line in their gardens.
        public var flowers = true
        public var washing = true
        /// What the houses in its heart that aren't shops set out before their fronts (models: a bench, a bicycle, a table).
        public var fronts: [String] = []
    }

    /// A shop's sign on a house model: its middle (the model's frame) and size; and where its café table goes.
    public struct Shop: Sendable, Equatable {
        public var sign: SIMD3<Double>
        public var size: SIMD2<Double>
        public var table: SIMD2<Double>?
        /// The sign's colours: its board (or, by the house's wall material, `fills`) and its letters.
        public var fill: UInt32 = 0x2A2A2A
        public var fills: [String: UInt32] = [:]
        public var text: UInt32 = 0xF4EFE2
    }

    /// How a house model meets the ground, for the ride to seat it on a slope (its frame's metres; AGENTS.md,
    /// "villages.json"): the way its front faces (`front`), its front door (`door`, x and z), the ground its own steps take
    /// (`steps`, its corners) and how far under its door they come down (`reach`), and, from its origin's height, its door's
    /// sill (`floor`), its lowest window's (`sill`) and the foot of its walls (`footing`, down). `with` names another part
    /// of the model it moves up and down with. What's left out is read from the model.
    public struct Seat: Sendable, Equatable {
        public enum Front: String, Sendable, CaseIterable { case back = "+z", front = "-z", right = "+x", left = "-x" }
        public struct Steps: Sendable, Equatable {
            public var lo: SIMD2<Double>
            public var hi: SIMD2<Double>
        }
        public var front: Front = .front
        public var door: SIMD2<Double>?
        public var steps: Steps?
        public var reach: Double?
        public var floor: Double = 0
        public var sill: Double?
        public var footing: Double?
        public var with: String?
        public init() {}
    }

    public var styles: [String: Style] = [:]
    /// Which style each village (by name) and each region (by name) builds in, and the style anywhere else.
    public var villageStyles: [String: String] = [:]
    public var regionStyles: [String: String] = [:]
    public var otherwise: String = ""
    /// The style the roadside's chalets are built in, wherever they stand (else their place's).
    public var chalets: String?
    public var kinds: [String: Kind] = [:]
    /// A village of its own (by name): the scene its square is, if not its kind's.
    public var squares: [String: String] = [:]
    /// Shop signs, by house model reference (without the roof's suffix).
    public var shopSigns: [String: Shop] = [:]
    /// How each house meets the ground, by house model reference (without the roof's suffix); a building that is one part of
    /// a model by the model and the part's name (`scene-farmstead/footing-1`).
    public var seats: [String: Seat] = [:]
    /// What lies on the roofs above the snow line, on a house without a `<house>-snow` model of its own.
    public var snow: Skin?
    /// Houses that take each other's plots, by house model reference (without the roof's suffix): a plot dealt one may get
    /// another of its list, and now and then side on to the road, so a street isn't one house over and over.
    public var alike: [String: [String]] = [:]

    /// A sign a square carries (a diner's neon, a kiosk's board): its words, at a point of the square's frame (x across
    /// from the road, y up from the square's level, z along), its face turned `yaw` degrees clockwise from facing the road,
    /// its size and colours; `neon` lit in its colour.
    public struct Sign: Sendable, Equatable {
        public var text: String
        public var sub: String?
        public var at: SIMD3<Double>
        public var yaw: Double
        public var size: SIMD2<Double>
        public var fill: UInt32
        public var ink: UInt32
        public var neon: Bool
    }

    /// The signs each square's scene carries, by the scene's name.
    public var signs: [String: [Sign]] = [:]

    /// The map's own town (its generic city blocks off a real city's data): blocks lower than `below` metres washed in
    /// one of `colours` (six), `pitched` of those lower than `pitchedBelow` under a pitched roof.
    public struct Town: Sendable, Equatable {
        public var colours: [UInt32]
        public var below: Double
        public var pitched: Double
        public var pitchedBelow: Double
    }
    public var town: Town?

    /// The town behind its ridden roads, by country (`city`, `grid`): its back streets, and the blocks between them.
    public var backstreets: [String: BackstreetPlan] = [:]

    /// Which shops open where; nil where each village's are its kind's, by chance.
    public var zones: TownZones?

    public init() {}

    /// The style a village or region builds in: the village's own, else the region's, else `otherwise`.
    public func style(village: String?, region: String?) -> Style? {
        if let village, let s = villageStyles[village], let st = styles[s] { return st }
        if let region, let s = regionStyles[region], let st = styles[s] { return st }
        return styles[otherwise]
    }

    /// A house model's name without its roof's suffix (`townhouse-2-hip-low-plain` is a `townhouse-2`, `adobe-flat` an
    /// `adobe`): `-flat`, or `-hip-` or `-gable-` and the family of roofs.
    public static func house(_ model: String) -> String {
        if model.hasSuffix("-flat") { return String(model.dropLast(5)) }
        for form in ["-hip-", "-gable-"] { if let r = model.range(of: form, options: .backwards) { return String(model[..<r.lowerBound]) } }
        return model
    }

    // MARK: Reading

    static func hex(_ v: JSONValue, _ path: String) throws -> UInt32 {
        let s = try JSONValue.string(v, path)
        guard ModelMaterials.colour(s) != nil, let n = UInt32(s.dropFirst(), radix: 16) else {
            throw MapDecodeError(path: path, message: "a colour is \"#rrggbb\"")
        }
        return n
    }

    static func colours(_ v: JSONValue, _ path: String) throws -> [UInt32] {
        let list = try JSONValue.list(v, path, hex)
        guard (1...64).contains(list.count) else { throw MapDecodeError(path: path, message: "1–64 colours") }
        return list
    }

    static func skin(_ v: JSONValue, _ path: String) throws -> Skin {
        var f = try JSONFields(v, path)
        let m = try f.string("material")
        guard ModelMaterials.buildMaterials.contains(m) else {
            throw MapDecodeError(path: f.at("material"), message: "one of \(ModelMaterials.buildMaterials.joined(separator: ", "))")
        }
        let out = Skin(m, try colours(try f.need("colours"), f.at("colours")))
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a material (material, colours)") }
        return out
    }

    static func skins(_ v: JSONValue, _ path: String) throws -> [Skin] {
        let list = try JSONValue.list(v, path, skin)
        guard list.count <= 16 else { throw MapDecodeError(path: path, message: "at most 16 materials") }
        return list
    }

    static func share(_ f: inout JSONFields, _ key: String) throws -> Double {
        let d = try f.number(key, default: 0)
        guard (0...1).contains(d) else { throw MapDecodeError(path: f.at(key), message: "a share, 0–1") }
        return d
    }

    static func style(_ v: JSONValue, _ path: String) throws -> Style {
        var f = try JSONFields(v, path)
        let walls = try skins(try f.need("walls"), f.at("walls"))
        let roofs = try skins(try f.need("roofs"), f.at("roofs"))
        guard !walls.isEmpty, !roofs.isEmpty else { throw MapDecodeError(path: path, message: "a style has walls and roofs") }
        let flat = try skin(try f.need("flat"), f.at("flat"))
        let forms = try f.strings("forms")
        guard !forms.isEmpty, forms.count <= 8, forms.allSatisfy({ ["hip", "gable", "flat"].contains($0) }) else {
            throw MapDecodeError(path: f.at("forms"), message: "1–8 roof forms, each hip, gable or flat")
        }
        let pitch = try LandmarkBook.numbers(try f.need("pitch"), f.at("pitch"), count: 2)
        guard pitch[0] >= 0, pitch[1] <= 3, pitch[0] <= pitch[1] else { throw MapDecodeError(path: f.at("pitch"), message: "[lowest, highest], 0–3") }
        let eaves = try f.number("eaves")
        guard (0...3).contains(eaves) else { throw MapDecodeError(path: f.at("eaves"), message: "eaves are 0–3 m") }
        let roof = try f.string("roof")
        guard MapWad.isName(roof) else { throw MapDecodeError(path: f.at("roof"), message: "a name (low, steep…)") }
        var out = Style(walls: walls, roofs: roofs, flat: flat, trim: try colours(try f.need("trim"), f.at("trim")), forms: forms,
                        pitch: pitch[0]...pitch[1], eaves: eaves, roof: roof)
        out.odd = try f.value("odd").map { try skins($0, f.at("odd")) } ?? []
        out.oddChance = try share(&f, "oddChance")
        out.socle = try f.value("socle").map { try skin($0, f.at("socle")) }
        out.socleChance = try share(&f, "socleChance")
        out.shutters = try f.value("shutters").map { v -> [UInt32] in
            let list = try JSONValue.list(v, f.at("shutters"), hex)
            guard list.count <= 64 else { throw MapDecodeError(path: f.at("shutters"), message: "at most 64 colours") }
            return list
        } ?? []
        out.surrounds = try f.bool("surrounds", default: false)
        out.chimney = try f.value("chimney").map { try skin($0, f.at("chimney")) }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a style (walls, odd, oddChance, roofs, flat, socle, socleChance, shutters, trim, surrounds, forms, pitch, eaves, chimney, roof)")
        }
        return out
    }

    static func choices(_ v: JSONValue, _ path: String) throws -> [Choice] {
        let list = try JSONValue.list(v, path) { v, p -> Choice in
            var f = try JSONFields(v, p)
            let houses = try f.strings("houses")
            guard (1...16).contains(houses.count), houses.allSatisfy(MapProps.validRef) else {
                throw MapDecodeError(path: f.at("houses"), message: "1–16 house models, each its name or \"library:name\"")
            }
            var out = Choice(share: try share(&f, "share"), houses: houses, shop: try f.bool("shop", default: false))
            out.walls = try f.strings("walls")
            guard out.walls.allSatisfy(ModelMaterials.buildMaterials.contains) else {
                throw MapDecodeError(path: f.at("walls"), message: "building materials (\(ModelMaterials.buildMaterials.joined(separator: ", ")))")
            }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a choice (share, houses, shop, walls)") }
            return out
        }
        guard list.count <= 16 else { throw MapDecodeError(path: path, message: "at most 16 choices") }
        // The shares of the choices that suit any one house add up to at most 1.
        let materials = Set(list.flatMap(\.walls))
        for m in materials.isEmpty ? [""] : Array(materials) {
            let sum = list.filter { $0.walls.isEmpty || $0.walls.contains(m) }.reduce(0) { $0 + $1.share }
            guard sum <= 1.0001 else { throw MapDecodeError(path: path, message: "the shares for a house add up to more than 1") }
        }
        return list
    }

    static func ref(_ f: inout JSONFields, _ key: String) throws -> String? {
        guard let s = try f.optString(key) else { return nil }
        guard MapProps.validRef(s) else { throw MapDecodeError(path: f.at(key), message: "a model's name or \"library:name\"") }
        return s
    }

    static func kind(_ v: JSONValue, _ path: String) throws -> Kind {
        var f = try JSONFields(v, path)
        var k = Kind()
        k.core = try f.value("core").map { try choices($0, f.at("core")) } ?? []
        k.inner = try f.value("inner").map { try choices($0, f.at("inner")) } ?? []
        k.edge = try f.value("edge").map { try choices($0, f.at("edge")) } ?? []
        k.shops = try f.strings("shops")
        guard k.shops.count <= 64, k.shops.allSatisfy({ (1...32).contains($0.count) }) else {
            throw MapDecodeError(path: f.at("shops"), message: "at most 64 names, each 1–32 characters")
        }
        if k.core.contains(where: \.shop) || k.inner.contains(where: \.shop), k.shops.isEmpty {
            throw MapDecodeError(path: f.at("shops"), message: "a kind with shops names them")
        }
        k.lamp = try ref(&f, "lamp")
        k.kerb = try ref(&f, "kerb")
        k.bunting = try f.bool("bunting", default: true)
        k.lights = try ref(&f, "lights")
        k.neon = try f.value("neon").map { try colours($0, f.at("neon")) } ?? []
        k.lane = try f.optString("lane")
        if let l = k.lane, !["wall", "fence"].contains(l) { throw MapDecodeError(path: f.at("lane"), message: "wall or fence") }
        k.square = try f.optString("square")
        if let s = k.square, !MapWad.isName(s) { throw MapDecodeError(path: f.at("square"), message: "a scene's name in scenes/") }
        k.pier = try f.bool("pier", default: false)
        k.jetties = try f.bool("jetties", default: false)
        k.quay = try f.bool("quay", default: false)
        k.boats = try f.bool("boats", default: false)
        k.cars = try f.strings("cars")
        guard k.cars.count <= 16, k.cars.allSatisfy(MapProps.validRef) else { throw MapDecodeError(path: f.at("cars"), message: "up to 16 models, each its name or \"library:name\"") }
        k.light = try ref(&f, "light")
        k.yards = try f.strings("yards")
        guard k.yards.count <= 16, k.yards.allSatisfy(MapWad.isName) else { throw MapDecodeError(path: f.at("yards"), message: "up to 16 scenes' names in scenes/") }
        k.streetLife = try f.bool("streetLife", default: true)
        k.flowers = try f.bool("flowers", default: true)
        k.washing = try f.bool("washing", default: true)
        k.fronts = try f.strings("fronts")
        guard k.fronts.count <= 16, k.fronts.allSatisfy(MapProps.validRef) else { throw MapDecodeError(path: f.at("fronts"), message: "up to 16 models, each its name or \"library:name\"") }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a kind of village (core, inner, edge, shops, lamp, kerb, bunting, lights, neon, lane, square, pier, jetties, quay, boats, cars, light, yards, streetLife, flowers, washing, fronts)")
        }
        return k
    }

    static func names(_ v: JSONValue, _ path: String, _ styles: [String: Style]) throws -> [String: String] {
        guard case .object(let d) = v else { throw MapDecodeError(path: path, message: "expected { \"name\": \"style\" }") }
        var out: [String: String] = [:]
        for (name, s) in d {
            let st = try JSONValue.string(s, path + "." + name)
            guard styles[st] != nil else { throw MapDecodeError(path: path + "." + name, message: "“\(st)” isn't one of the styles") }
            out[name] = st
        }
        return out
    }

    /// Reads villages.json strictly: the first thing wrong throws, with where it is.
    public static func read(_ data: Data) throws -> VillageBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "villages.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 10, values: 100_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = VillageBook()
        guard case .object(let styles) = try top.need("styles"), (1...64).contains(styles.count) else {
            throw MapDecodeError(path: "styles", message: "expected { \"name\": { … } }, 1–64 styles")
        }
        for (name, v) in styles {
            guard MapWad.isName(name) else { throw MapDecodeError(path: "styles." + name, message: "a style's name is 1–64 of a–z 0–9 - _") }
            out.styles[name] = try style(v, "styles." + name)
        }
        if let v = top.value("styleOf") {
            var f = try JSONFields(v, "styleOf")
            out.villageStyles = try f.value("villages").map { try names($0, f.at("villages"), out.styles) } ?? [:]
            out.regionStyles = try f.value("regions").map { try names($0, f.at("regions"), out.styles) } ?? [:]
            out.otherwise = try f.optString("otherwise") ?? ""
            if !out.otherwise.isEmpty, out.styles[out.otherwise] == nil {
                throw MapDecodeError(path: f.at("otherwise"), message: "“\(out.otherwise)” isn't one of the styles")
            }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of styleOf (villages, regions, otherwise)") }
        }
        if let c = try top.optString("chalets") {
            guard out.styles[c] != nil else { throw MapDecodeError(path: "chalets", message: "“\(c)” isn't one of the styles") }
            out.chalets = c
        }
        if let v = top.value("kinds") {
            guard case .object(let kinds) = v, kinds.count <= 64 else { throw MapDecodeError(path: "kinds", message: "expected { \"kind\": { … } }, at most 64") }
            for (name, k) in kinds {
                guard MapWad.isName(name) else { throw MapDecodeError(path: "kinds." + name, message: "a kind's name is 1–64 of a–z 0–9 - _") }
                out.kinds[name] = try kind(k, "kinds." + name)
            }
        }
        if let v = top.value("squares") {
            guard case .object(let d) = v else { throw MapDecodeError(path: "squares", message: "expected { \"village\": \"scene\" }") }
            for (name, s) in d {
                let scene = try JSONValue.string(s, "squares." + name)
                guard MapWad.isName(scene) else { throw MapDecodeError(path: "squares." + name, message: "a scene's name in scenes/") }
                out.squares[name] = scene
            }
        }
        if let v = top.value("shops") {
            guard case .object(let d) = v, d.count <= 256 else { throw MapDecodeError(path: "shops", message: "expected { \"house\": { \"sign\": … } }") }
            for (house, s) in d {
                let path = "shops." + house
                guard MapProps.validRef(house) else { throw MapDecodeError(path: path, message: "a house model's name or \"library:name\"") }
                var f = try JSONFields(s, path)
                let sign = try JSONValue.point3(try f.need("sign"), f.at("sign"))
                let size = try f.point("size")
                guard size.x > 0, size.y > 0, size.x <= 20, size.y <= 5 else { throw MapDecodeError(path: f.at("size"), message: "[width, height], up to 20 × 5 m") }
                let table = try f.value("table").map { try JSONValue.point($0, f.at("table")) }
                var shop = Shop(sign: sign, size: size, table: table)
                if let v = f.value("fill") { shop.fill = try hex(v, f.at("fill")) }
                if let v = f.value("text") { shop.text = try hex(v, f.at("text")) }
                if let v = f.value("fills") {
                    guard case .object(let d) = v else { throw MapDecodeError(path: f.at("fills"), message: "expected { \"material\": \"#rrggbb\" }") }
                    for (m, c) in d {
                        guard ModelMaterials.buildMaterials.contains(m) else { throw MapDecodeError(path: f.at("fills") + "." + m, message: "a building material") }
                        shop.fills[m] = try hex(c, f.at("fills") + "." + m)
                    }
                }
                out.shopSigns[house] = shop
                if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a shop (sign, size, table, fill, fills, text)") }
            }
        }
        if let v = top.value("seats") {
            guard case .object(let d) = v, d.count <= 256 else { throw MapDecodeError(path: "seats", message: "expected { \"house\": { \"door\": … } }, at most 256") }
            for (house, s) in d {
                let path = "seats." + house
                let halves = house.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
                guard halves.count <= 2, MapProps.validRef(halves[0]), halves.count == 1 || ModelGround.ownGround(part: halves[1]) else {
                    throw MapDecodeError(path: path, message: "a house model's name or \"library:name\", or that, a slash and one of its stand or footing parts")
                }
                var f = try JSONFields(s, path)
                var seat = Seat()
                if let v = try f.optString("front") {
                    guard let front = Seat.Front(rawValue: v) else { throw MapDecodeError(path: f.at("front"), message: "-z, +x, -x or +z") }
                    seat.front = front
                }
                if f.value("door") != nil { seat.door = try f.point("door") }
                if let v = f.value("steps") {
                    let n = try LandmarkBook.numbers(v, f.at("steps"), count: 4)
                    guard n[0] < n[2], n[1] < n[3] else { throw MapDecodeError(path: f.at("steps"), message: "[least x, least z, most x, most z]") }
                    seat.steps = .init(lo: SIMD2(n[0], n[1]), hi: SIMD2(n[2], n[3]))
                }
                if f.value("sill") != nil {
                    let sill = try f.number("sill")
                    guard (0.1...10).contains(sill) else { throw MapDecodeError(path: f.at("sill"), message: "a sill is 0.1–10 m up") }
                    seat.sill = sill
                }
                if f.value("footing") != nil {
                    let footing = try f.number("footing")
                    guard (0...20).contains(footing) else { throw MapDecodeError(path: f.at("footing"), message: "footings are 0–20 m deep") }
                    seat.footing = footing
                }
                if f.value("reach") != nil {
                    let reach = try f.number("reach")
                    guard (0...10).contains(reach) else { throw MapDecodeError(path: f.at("reach"), message: "steps come down 0–10 m") }
                    seat.reach = reach
                }
                seat.floor = try f.number("floor", default: 0)
                guard (0...5).contains(seat.floor) else { throw MapDecodeError(path: f.at("floor"), message: "a door's sill is 0–5 m up") }
                seat.with = try f.optString("with")
                if let with = seat.with, halves.count == 1 || !ModelGround.ownGround(part: with) { throw MapDecodeError(path: f.at("with"), message: "another stand or footing part of the same model") }
                if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a seat (front, door, steps, reach, floor, sill, footing, with)") }
                out.seats[house] = seat
            }
        }
        out.snow = try top.value("snow").map { try skin($0, "snow") }
        if let v = top.value("alike") {
            guard case .object(let d) = v, d.count <= 256 else { throw MapDecodeError(path: "alike", message: "expected { \"house\": [ \"house\", … ] }, at most 256") }
            for (house, list) in d {
                let others = try JSONValue.list(list, "alike." + house, JSONValue.string)
                guard MapProps.validRef(house), (1...16).contains(others.count), others.allSatisfy(MapProps.validRef) else {
                    throw MapDecodeError(path: "alike." + house, message: "a house and 1–16 others, each a model's name or \"library:name\"")
                }
                out.alike[house] = others
            }
        }
        if let v = top.value("town") {
            var f = try JSONFields(v, "town")
            let colours = try colours(try f.need("colours"), f.at("colours"))
            guard colours.count == 6 else { throw MapDecodeError(path: f.at("colours"), message: "six colours") }
            let t = Town(colours: colours, below: try f.number("below"), pitched: try share(&f, "pitched"), pitchedBelow: try f.number("pitchedBelow", default: 0))
            guard (0...500).contains(t.below), (0...500).contains(t.pitchedBelow) else { throw MapDecodeError(path: "town", message: "heights are 0–500 m") }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of the town (colours, below, pitched, pitchedBelow)") }
            out.town = t
        }
        if let v = top.value("backstreets") { out.backstreets = try BackstreetPlan.read(v, "backstreets") }
        out.zones = try top.value("zones").map { try TownZones.read($0, "zones") }
        if let v = top.value("signs") {
            guard case .object(let d) = v, d.count <= 64 else { throw MapDecodeError(path: "signs", message: "expected { \"scene\": [ … ] }") }
            for (scene, list) in d {
                let path = "signs." + scene
                guard MapWad.isName(scene) else { throw MapDecodeError(path: path, message: "a scene's name") }
                out.signs[scene] = try JSONValue.list(list, path) { v, p -> Sign in
                    var f = try JSONFields(v, p)
                    let text = try f.string("text")
                    guard (1...32).contains(text.count) else { throw MapDecodeError(path: f.at("text"), message: "1–32 characters") }
                    let sub = try f.optString("sub")
                    let size = try f.point("size")
                    guard size.x > 0, size.y > 0, size.x <= 30, size.y <= 10 else { throw MapDecodeError(path: f.at("size"), message: "[width, height], up to 30 × 10 m") }
                    let sign = Sign(text: text, sub: sub, at: try JSONValue.point3(try f.need("at"), f.at("at")), yaw: try f.number("yaw", default: 0), size: size,
                                    fill: try f.value("fill").map { try hex($0, f.at("fill")) } ?? 0x2A2A2A,
                                    ink: try f.value("ink").map { try hex($0, f.at("ink")) } ?? 0xFFFFFF, neon: try f.bool("neon", default: false))
                    if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a sign (text, sub, at, yaw, size, fill, ink, neon)") }
                    return sign
                }
            }
        }
        if let extra = top.unknownKeys().first {
            throw MapDecodeError(path: extra, message: "isn't a field of villages.json (styles, styleOf, chalets, kinds, squares, shops, seats, signs, town, backstreets, zones)")
        }
        return out
    }

    /// villages.json checked against its map: read, and every square it names one of the map's scenes.
    public static func check(_ data: Data, scenes: Set<String>, models: Set<String>? = nil) -> (book: VillageBook?, issues: [MapIssue]) {
        do {
            let book = try read(data)
            let named = Set(book.kinds.values.compactMap(\.square) + book.kinds.values.flatMap(\.yards) + book.squares.values + book.signs.keys)
            // The words over its shops and squares, for when a map file's villages are built.
            let words = book.kinds.flatMap(\.value.shops) + (book.zones?.places.values.flatMap { $0.shops.values.joined() } ?? []) + book.signs.values.joined().flatMap { [$0.text, $0.sub].compactMap { $0 } }
            var issues: [MapIssue] = named.subtracting(scenes).sorted().map { .error("villages.json", "“\($0)” isn't in scenes/") }
            // The back streets' trees, where they're the map's own.
            if let models {
                for (country, plan) in book.backstreets.sorted(by: { $0.key < $1.key }) {
                    guard let model = plan.trees?.model, !model.contains(":"), !models.contains(model) else { continue }
                    issues.append(.error("villages.json backstreets.\(country).trees.model", "“\(model)” isn't in models/"))
                }
            }
            issues += Set(words).filter(MapText.isAbusive).sorted().map { .warning("villages.json", MapText.abuse($0)) }
            return (book, issues)
        } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? "villages.json" : "villages.json \(e.path)", e.message)])
        } catch {
            return (nil, [.error("villages.json", "\(error)")])
        }
    }
}
