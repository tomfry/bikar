import Foundation

/// The country's colours (`Base/country.json`): what the ground of each kind of country is painted before its
/// photographs go on it (`WorldModel.groundLook`), as `"name": ["#rrggbb", "#rrggbb"]`: the two colours a patch of it
/// ranges between, or one alone. They're the ground's own colours, duller than they look on a screen: the day's sun and
/// the camera's grade brighten them.
///
/// Every name is needed and no other is allowed, so a colour that's mistyped is refused rather than left grey.
///
/// And what its tarmac is like (`"roads"`, by country as map.json names them: `Road`), which is optional: a country left out
/// has the farmland's (`village`).
public struct CountryBook: Hashable, Sendable {
    /// The two colours (linear) a kind of ground ranges between.
    public struct Shade: Hashable, Sendable {
        public var a: SIMD3<Float>
        public var b: SIMD3<Float>
        public init(_ a: SIMD3<Float>, _ b: SIMD3<Float>) { self.a = a; self.b = b }
        /// The colour `t` of the way (0–1) from one to the other.
        @inlinable public func at(_ t: Float) -> SIMD3<Float> { a + (b - a) * t }
        static let plain = Shade(SIMD3(repeating: 0.18), SIMD3(repeating: 0.18))
    }

    /// A country's tarmac: its colour, and how it has worn (0–1 each; Spectacular and Ultra draw it, `RoadPictures`). Looks
    /// only: every road rides the same.
    public struct Road: Hashable, Sendable {
        public var tarmac: SIMD3<Float>
        /// The verge's sand or dust blown over it, and bleached patches; or cracked by frost, gravel eating into its edges.
        /// A road has one or the other.
        public var dust: Float
        public var frost: Float
        /// A town's repairs, trenches and manholes; or damp under trees, leaves along its edges. One or the other.
        public var street: Float
        public var leaves: Float
        public init(tarmac: SIMD3<Float>, dust: Float = 0, frost: Float = 0, street: Float = 0, leaves: Float = 0) {
            self.tarmac = tarmac; self.dust = dust; self.frost = frost; self.street = street; self.leaves = leaves
        }
        /// Its wear as two numbers, −1 to 1: a street's (+) or leaves (−), dust (+) or frost (−). Between two countries they
        /// pass through nothing, so each fades out before the other comes in.
        public var wear: SIMD2<Float> { SIMD2(street - leaves, dust - frost) }
    }

    /// The tarmac by country (`Biome.rawValue`).
    public var roads = Array(repeating: Road(tarmac: Shade.plain.a), count: Biome.count)

    /// The tarmac's colour and wear (`Road.wear`) where countries mix, each by its share.
    public func road(_ mix: BiomeMix) -> (tarmac: SIMD3<Float>, wear: SIMD2<Float>) {
        var c = SIMD3<Float>.zero, wear = SIMD2<Float>.zero, total: Float = 0
        for (i, r) in roads.enumerated() where mix[i] > 0 {
            c += r.tarmac * mix[i]; wear += r.wear * mix[i]; total += mix[i]
        }
        return total > 1e-6 ? (c / total, wear / total) : (roads[Biome.village.rawValue].tarmac, .zero)
    }

    /// By the sea: grass, the drier grass in broad drifts across it, and low dark scrub.
    public var coastGrass = Shade.plain, coastDry = Shade.plain, coastScrub = Shade.plain
    /// Farmland: a village's gardens and greens, the grass crops, the rough grass round an arable field and along a
    /// boundary with no hedge.
    public var gardens = Shade.plain, pasture = Shade.plain, hay = Shade.plain, greenCrop = Shade.plain
    public var fieldMargin = Shade.plain, fieldEdge = Shade.plain
    /// The forest: its floor where the light gets in, and the leaf litter under a closed canopy.
    public var forestFloor = Shade.plain, forestLitter = Shade.plain
    public var alpineGrass = Shade.plain, alpineDry = Shade.plain
    /// The crops, and what shows between their rows: standing corn and the tractor's wheel marks through it, dark ploughed
    /// earth, the soil in a green crop, sunflowers over their leaves, lavender over its stony ground, vines over theirs, the
    /// dry grass under olives, a wood in the fields, and the hedgerows and farm tracks along the boundaries.
    public var wheat = Shade.plain, barley = Shade.plain, tramlines = Shade.plain, plough = Shade.plain, cropSoil = Shade.plain
    public var rapeseed = Shade.plain, sunflowers = Shade.plain, sunflowerLeaves = Shade.plain
    public var lavender = Shade.plain, lavenderSoil = Shade.plain, vines = Shade.plain, vineSoil = Shade.plain
    public var oliveGround = Shade.plain, fieldWood = Shade.plain, hedgerow = Shade.plain, track = Shade.plain
    /// A country road's verge of gravel and dirt, and the sandier one by the sea.
    public var verge = Shade.plain, vergeCoast = Shade.plain
    /// Bare rock, by the country it breaks out of.
    public var rockCoast = Shade.plain, rockVillage = Shade.plain, rockForest = Shade.plain, rockAlpine = Shade.plain, rockSnow = Shade.plain
    /// The red rock countries': their rock (its beds are the shader's, `shading.tints`), the desert's sand, and Mars's
    /// soil, the dust that drifts over it, the dark violet basalt that shows through, and the palest dust, lying in the
    /// hollows and in a bed or two of its cliffs.
    public var rockDesert = Shade.plain, rockMars = Shade.plain, desertSand = Shade.plain, marsSoil = Shade.plain, marsDust = Shade.plain
    public var marsBasalt = Shade.plain, marsPale = Shade.plain
    /// A real city: its streets, parks (and their dry patches), open parkland and its bracken, gardens, yards, pavements,
    /// worn asphalt, kerb line, and the rough ground and hedges where its data has nothing.
    public var cityStreet = Shade.plain, cityLawn = Shade.plain, cityLawnDry = Shade.plain, cityParkland = Shade.plain, cityBracken = Shade.plain
    public var cityGarden = Shade.plain, cityYard = Shade.plain, cityPavement = Shade.plain, cityAsphalt = Shade.plain, cityKerb = Shade.plain
    public var cityRough = Shade.plain, cityHedge = Shade.plain

    /// Every colour a plain grey: what a build without the book draws.
    public init() {}

    public static func read(_ data: Data) throws -> CountryBook {
        guard data.count <= 64 << 10 else { throw MapDecodeError(path: "", message: "country.json is over 64 KB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 6, values: 1_000, stringBytes: 64)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var f = try JSONFields(top.need("colours"), "colours")
        let roads = try top.value("roads").map { try readRoads($0) }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of country.json (colours, roads)") }
        func shade(_ key: String) throws -> Shade {
            func colour(_ v: JSONValue) throws -> SIMD3<Float> {
                guard case .string(let hex) = v, let c = ModelMaterials.colour(hex) else {
                    throw MapDecodeError(path: f.at(key), message: "expected \"#rrggbb\", or two of them")
                }
                return c
            }
            let v = try f.need(key)
            guard case .array(let pair) = v else {
                let c = try colour(v)
                return Shade(c, c)
            }
            guard pair.count == 2 else { throw MapDecodeError(path: f.at(key), message: "expected \"#rrggbb\", or two of them") }
            return Shade(try colour(pair[0]), try colour(pair[1]))
        }
        var out = CountryBook()
        out.coastGrass = try shade("coast-grass")
        out.coastDry = try shade("coast-dry")
        out.coastScrub = try shade("coast-scrub")
        out.gardens = try shade("gardens")
        out.pasture = try shade("pasture")
        out.hay = try shade("hay")
        out.greenCrop = try shade("green-crop")
        out.fieldMargin = try shade("field-margin")
        out.fieldEdge = try shade("field-edge")
        out.forestFloor = try shade("forest-floor")
        out.forestLitter = try shade("forest-litter")
        out.alpineGrass = try shade("alpine-grass")
        out.alpineDry = try shade("alpine-dry")
        out.wheat = try shade("wheat")
        out.barley = try shade("barley")
        out.tramlines = try shade("tramlines")
        out.plough = try shade("plough")
        out.cropSoil = try shade("crop-soil")
        out.rapeseed = try shade("rapeseed")
        out.sunflowers = try shade("sunflowers")
        out.sunflowerLeaves = try shade("sunflower-leaves")
        out.lavender = try shade("lavender")
        out.lavenderSoil = try shade("lavender-soil")
        out.vines = try shade("vines")
        out.vineSoil = try shade("vine-soil")
        out.oliveGround = try shade("olive-ground")
        out.fieldWood = try shade("field-wood")
        out.hedgerow = try shade("hedgerow")
        out.track = try shade("track")
        out.verge = try shade("verge")
        out.vergeCoast = try shade("verge-coast")
        out.rockCoast = try shade("rock-coast")
        out.rockVillage = try shade("rock-village")
        out.rockForest = try shade("rock-forest")
        out.rockAlpine = try shade("rock-alpine")
        out.rockSnow = try shade("rock-snow")
        out.rockDesert = try shade("rock-desert")
        out.rockMars = try shade("rock-mars")
        out.desertSand = try shade("desert-sand")
        out.marsSoil = try shade("mars-soil")
        out.marsDust = try shade("mars-dust")
        out.marsBasalt = try shade("mars-basalt")
        out.marsPale = try shade("mars-pale")
        out.cityStreet = try shade("city-street")
        out.cityLawn = try shade("city-lawn")
        out.cityLawnDry = try shade("city-lawn-dry")
        out.cityParkland = try shade("city-parkland")
        out.cityBracken = try shade("city-bracken")
        out.cityGarden = try shade("city-garden")
        out.cityYard = try shade("city-yard")
        out.cityPavement = try shade("city-pavement")
        out.cityAsphalt = try shade("city-asphalt")
        out.cityKerb = try shade("city-kerb")
        out.cityRough = try shade("city-rough")
        out.cityHedge = try shade("city-hedge")
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't one of the country's colours") }
        if let roads { out.roads = roads }
        return out
    }

    private static func readRoads(_ json: JSONValue) throws -> [Road] {
        var all = try JSONFields(json, "roads")
        func road(_ name: String) throws -> Road? {
            guard let v = all.value(name) else { return nil }
            var f = try JSONFields(v, all.at(name))
            guard let colour = ModelMaterials.colour(try f.string("tarmac")) else { throw MapDecodeError(path: f.at("tarmac"), message: "expected \"#rrggbb\"") }
            func share(_ key: String) throws -> Float {
                let x = try f.number(key, default: 0)
                guard (0...1).contains(x) else { throw MapDecodeError(path: f.at(key), message: "must be 0 to 1") }
                return Float(x)
            }
            let r = Road(tarmac: colour, dust: try share("dust"), frost: try share("frost"), street: try share("street"), leaves: try share("leaves"))
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a country's road (tarmac, dust, frost, street, leaves)") }
            guard r.dust * r.frost == 0, r.street * r.leaves == 0 else {
                throw MapDecodeError(path: all.at(name), message: "a road is dusty or frosted, and a street or under leaves, not both")
            }
            return r
        }
        guard let plain = try road("\(Biome.village)") else { throw MapDecodeError(path: "roads", message: "needs the farmland's road (village)") }
        let out = try Biome.allCases.map { try road("\($0)") ?? plain }
        if let extra = all.unknownKeys().first { throw MapDecodeError(path: all.at(extra), message: "isn't a country") }
        return out
    }
}
