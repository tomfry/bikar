import Foundation
#if canImport(simd)
import simd
#endif

/// How big and how many: every limit a map file is checked against (docs/map-format.md, "Limits").
public struct MapLimits: Sendable {
    public var packageBytes = 24 << 20
    public var mapJSONBytes = 4 << 20
    public var lumpBytes = 16 << 20
    public var totalRawBytes = 40 << 20
    public var entries: UInt32 = 32
    public var routes = 32
    public var routePoints = 20_000
    public var legs = 2_000
    public var forks = 16
    public var forkPoints = 5_000
    public var forkLegs = 1_000
    public var windZones = 32
    public var streets = 1_000
    public var landmarks = 256
    public var regions = 64
    /// Islets in world.terrain.islets (and four times as many sea rocks).
    public var islets = 256
    public var hills = 256
    public var coasts = 16
    public var lakes = 32
    public var rivers = 8
    /// Points in one coast, lake or river.
    public var polygonPoints = 20_000
    public var nodes = 4_000
    public var roads = 4_000
    /// Points across every road of the network.
    public var roadPoints = 250_000
    public var cityBuildings = 60_000
    public var cityFeatures = 20_000
    /// A city's trees: every one a survey found, parks and back gardens included.
    public var cityTrees = 200_000
    public var minLap = 2_000.0
    public var maxLap = 300_000.0
    public var minBox = 200.0
    public var maxBox = 200_000.0
    /// The steepest any leg may be once the lap is closed, percent (the same rule as the built-in maps' tests): 20, for
    /// Jezero crater's rim (Velora's Mars: 13% legs up its north face, and a smart trainer's 20% at the most). Builds
    /// before 17 Nov 2026 refuse a map at 12% or more, and builds up to the 12 Nov 2026 release one at 9.5% or more.
    public var maxGrade = 20.0
    /// How far the legs may climb (or drop) net over the lap before the closing tilt, metres.
    public var closeTolerance = 10.0
    /// How differently a fork's two roads may climb before the other road is tilted to meet, metres.
    public var forkRiseTolerance = 10.0
    /// A route's closing step (last point back to the first) is an open loop when it's longer than this and three
    /// times longer than any other step.
    public var loopGap = 500.0

    public static let standard = MapLimits()
}

/// What a check found: the map, its ID, who signed it, its routes, and every problem.
public struct MapReport: Sendable {
    public var package: MapPackage?
    public var file: MapFile?
    /// The map's ID (SHA-256 of map.json as stored).
    public var contentHash: Data?
    /// Whether map.json is in canonical form (re-saving it wouldn't change the ID).
    public var canonical = false
    /// The author's key, when the author's signature checks out.
    public var signedBy: Data?
    /// Other good signatures (curators vouching for the map), and which of them are maintainers'.
    public var endorsedBy: [Data] = []
    public var issues: [MapIssue] = []
    public var routes: [MapRouteSummary] = []
    /// A `.bikarwad` (format 2): its files, and what they hold besides map.json (`MapValidation.check(wad:)`).
    public var wad: MapWad?
    public var theme: MapTheme?
    public var skins: [String: MapSkin] = [:]
    public var cast: [MapCastRider] = []
    /// Model names (models/<name>.obj), and each texture's side in pixels by file name.
    public var models: [String] = []
    public var textures: [String: Int] = [:]
    /// Each model's triangles, and its far version's (`models/<name>.far.obj`), by name.
    public var triangles: [String: Int] = [:]
    public var farTriangles: [String: Int] = [:]
    /// The mid and distant versions' triangles (`models/<name>.mid.obj`, `.distant.obj`), by name and version
    /// (`tree.mid`).
    public var lighterTriangles: [String: Int] = [:]
    /// Each model's most detailed version's triangles (`.hi.obj`, drawn on Ultra), by name.
    public var hiTriangles: [String: Int] = [:]
    /// How many models the map has as the limit counts them (`MapWad.family`).
    public var modelFamilies = 0
    /// The models the check warns stand sunk into the ground or float over it where the map places them
    /// (`ModelGround`), by name: each one's lowest point, in metres above its origin (negative: under it).
    public var offGround: [String: Float] = [:]
    /// The triangles of the map's own models that the busiest of its routes places, each copy in full
    /// (`MapPlacedTriangles`): against `MapWadLimits.placedTriangles`.
    public var placedTriangles = 0
    /// The check gave up (`MapCheckLimit`), so nothing here says the map is sound.
    public var stopped = false
    /// preview.png's side, if it has one.
    public var preview: Int?
    /// heights.png, if world.terrain.base is a grid: its samples, the memory they take, and how far it strays from the
    /// routes' own roads.
    public var heights: Heights?
    public struct Heights: Sendable {
        public var width: Int
        public var height: Int
        public var bytes: Int
        public var cell: Double
        public var roadGap: Double = 0
        public var roadGapAt = ""
    }
    /// Signed by a maintainer's key (`ModerationBook.maintainerKeys`): shown as **Checked by Bikar**.
    public var checkedByBikar = false

    public var ok: Bool { !issues.contains(where: \.isError) }
    public var errors: [MapIssue] { issues.filter(\.isError) }
    public var warnings: [MapIssue] { issues.filter { !$0.isError } }
    public var isSigned: Bool { signedBy != nil }
}

/// One route's set lap, as the app will ride it.
public struct MapRouteSummary: Sendable {
    public var id: String
    /// The id the app gives it (namespaced for community maps).
    public var designID: String
    public var name: String
    public var lapLength: Double
    public var ascent: Double
    public var forks: Int
    /// "KOM Constitution Hill 0.0–0.5 km" and so on.
    public var banners: [String]
    public var physicsHash: String
    public var multiplayer: Bool
    public var lap: MapLap
}

/// How long a map's check may go on. A map from anyone can be inside every limit and still slow to check, and someone
/// may be waiting for it: past its time, or once the task it runs in is cancelled, the check stops, and the map it was
/// checking doesn't pass.
public struct MapCheckLimit: Sendable {
    /// The most the app gives one map: several times what the biggest real map takes on the oldest phone.
    public static let most: Duration = .seconds(60)
    /// As long as it takes (the command line, the tests and Bikar's own maps).
    public static let none = MapCheckLimit(deadline: nil)

    private let deadline: ContinuousClock.Instant?

    /// So long from now, or until its task is cancelled.
    public static func within(_ time: Duration = most) -> MapCheckLimit { MapCheckLimit(deadline: .now + time) }

    /// Whether it's time to stop.
    public var reached: Bool { deadline.map { $0 <= .now || Task.isCancelled } ?? false }
}

/// Checks map files from anyone. Never runs anything from a file: it reads numbers and strings, checks them
/// against `MapLimits` and the riding rules, and only then builds the set lap the app would ride.
public enum MapValidation {
    public static let roadKinds: Set<String> = ["tarmac", "dirt", "tunnel", "bridge"]
    /// What a network road may be paved with (`surface`).
    public static let surfaces: Set<String> = ["tarmac", "gravel", "cobbles", "boardwalk", "concrete"]
    /// The feels a region may have (`flavour`).
    public static let flavours: Set<String> = ["mediterranean", "alpine", "temperate", "other"]
    public static let lumpKinds: Set<String> = ["city"]

    /// A package's bytes, checked all the way through. `bundled` is for maps shipped inside the app (their ids
    /// and indexes are used as written, and the reserved author name is theirs).
    public static func check(data: Data, limits: MapLimits = .standard, bundled: Bool = false) -> MapReport {
        do {
            return check(package: try MapPackage.decode(data, limits: limits), limits: limits, bundled: bundled)
        } catch {
            return MapReport(issues: [.error("", "\(error)")])
        }
    }

    public static func check(package pkg: MapPackage, limits: MapLimits = .standard, bundled: Bool = false) -> MapReport {
        var report = MapReport(package: pkg, contentHash: pkg.contentHash)
        let file: MapFile
        do {
            let (f, warnings) = try pkg.file()
            file = f
            report.issues += warnings
        } catch let e as MapDecodeError {
            report.issues.append(.error(e.path, e.message))
            return report
        } catch {
            report.issues.append(.error("map.json", "\(error)"))
            return report
        }
        report.file = file
        guard file.format == 1 else {
            report.issues.append(.error("format", "a .bikarmap package holds a format 1 map; format \(file.format) maps are .bikarwad files (a zip of the map's folder: AGENTS.md)"))
            return report
        }
        report.canonical = file.canonicalData == pkg.mapJSON
        if !report.canonical {
            report.issues.append(.warning("map.json", "isn't in canonical form (RFC 8785). That's allowed, and the map's ID is the hash of the bytes as they are; but `bikar map pack` would re-save it, with a new ID."))
        }

        // The lumps: every one named, every one there, every hash right.
        let named = Dictionary(file.world.lumps.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for name in pkg.lumps.keys.sorted() where named[name] == nil {
            report.issues.append(.error(name, "is in the package but not named in world.lumps, so the map's ID doesn't cover it"))
        }
        for (i, lump) in file.world.lumps.enumerated() {
            let path = "world.lumps[\(i)]"
            guard let data = pkg.lumps[lump.name] else {
                report.issues.append(.error(path, "the package has no \(lump.name)"))
                continue
            }
            if data.count != lump.bytes || data.sha256().hex != lump.sha256.lowercased() {
                report.issues.append(.error(path, "\(lump.name) has been changed or damaged: its size or SHA-256 isn't what map.json says"))
                continue
            }
            if lump.kind == "city" { report.issues += cityIssues(data, lump.name, limits) }
        }

        // Signatures over the ID.
        let (good, bad) = pkg.signatureCheck()
        for s in bad {
            report.issues.append(.error(MapPackage.signaturesEntry, "the signature by \(Identity.shortID(s.key)) doesn't match this map: it was changed after it was signed"))
        }
        let authorKey = file.author.key.flatMap { Data(hex: $0) }
        if let authorKey, good.contains(where: { $0.key == authorKey }) {
            report.signedBy = authorKey
        } else if authorKey != nil {
            report.issues.append(.warning(MapPackage.signaturesEntry, "unsigned: map.json names the author's key, but there's no signature from it. Fine for trying it on your own device; sign it (`bikar map sign`) before sharing."))
        } else {
            report.issues.append(.warning("author.key", "unsigned: no author key. Fine for trying it on your own device; sign it (`bikar map sign`) before sharing."))
        }
        report.endorsedBy = good.map(\.key).filter { $0 != authorKey }

        let maintainer = good.contains { ModerationBook.maintainerKeys.contains($0.key.hex) }
        report.checkedByBikar = maintainer
        let (issues, routes) = validate(file, contentHash: pkg.contentHash, limits: limits, bundled: bundled, maintainerSigned: maintainer)
        report.issues += issues
        report.routes = routes
        return report
    }

    // MARK: The map

    /// Checks a map (everything but the package: hashes and signatures are `check`'s), and builds each route's
    /// lap if the route passes. `contentHash` namespaces community routes' ids (see `MapFile.designID`).
    /// `landmarkKinds`: the kinds of landmark the map's own landmark book has (its landmarks.json's, none without one),
    /// which its `world.landmarks` are drawn from; nil where the check can't see the book (a format 1 map's landmarks are
    /// drawn from the data it rides). `villageKinds` likewise: the kinds of village its villages.json builds.
    public static func validate(_ file: MapFile, contentHash: Data?, limits: MapLimits = .standard, bundled: Bool = false,
                         maintainerSigned: Bool = false, landmarkKinds: Set<String>? = nil,
                         villageKinds: Set<String>? = nil, stop: MapCheckLimit = .none) -> (issues: [MapIssue], routes: [MapRouteSummary]) {
        var v = Checker(file: file, limits: limits, bundled: bundled)
        v.checkHeader(maintainerSigned: maintainerSigned)
        v.checkWorld(landmarkKinds: landmarkKinds, villageKinds: villageKinds)
        var routes: [MapRouteSummary] = []
        if file.routes.isEmpty || file.routes.count > limits.routes {
            v.error("routes", "a map has 1 to \(limits.routes) routes; this one has \(file.routes.count)")
        } else {
            var ids = Set<String>(), indexes = Set<Int>()
            for (i, r) in file.routes.enumerated() {
                if stop.reached { break }
                let p = "routes[\(i)]"
                if !ids.insert(r.id).inserted { v.error(p + ".id", "\"\(r.id)\" is used by two routes") }
                if let x = r.index, !indexes.insert(x).inserted { v.error(p + ".index", "\(x) is used by two routes") }
                if let s = v.checkRoute(r, p, contentHash: contentHash) { routes.append(s) }
            }
        }
        return (v.issues, routes)
    }

    // MARK: City lumps

    /// A `city` lump: the shape CityData reads, within limits, with no links or abuse in its names.
    public static func cityIssues(_ data: Data, _ name: String, _ limits: MapLimits) -> [MapIssue] {
        var out: [MapIssue] = []
        let v: JSONValue
        do { v = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 8)) } catch {
            return [.error(name, "isn't valid JSON (\(error))")]
        }
        guard case .object(let o) = v else { return [.error(name, "expected an object { … }")] }
        func list(_ key: String) -> [JSONValue]? { if case .array(let a)? = o[key] { a } else { nil } }
        for key in ["route", "thames", "thamesCentre", "lakes", "buildings", "greens", "trees", "bridges", "rails", "footprints"] where list(key) == nil {
            out.append(.error("\(name).\(key)", "is missing or isn't a list"))
        }
        if case .number? = o["lap"] {} else { out.append(.error("\(name).lap", "is missing or isn't a number")) }
        if (list("buildings")?.count ?? 0) > limits.cityBuildings {
            out.append(.error("\(name).buildings", "more than \(limits.cityBuildings) buildings"))
        }
        if o["backdrop"] != nil && list("backdrop") == nil { out.append(.error("\(name).backdrop", "isn't a list")) }
        if (list("backdrop")?.count ?? 0) > limits.cityBuildings {
            out.append(.error("\(name).backdrop", "more than \(limits.cityBuildings) blocks"))
        }
        if o["stations"] != nil && list("stations") == nil { out.append(.error("\(name).stations", "isn't a list")) }
        for key in ["lakes", "greens", "bridges", "rails", "footprints", "stations"] where (list(key)?.count ?? 0) > limits.cityFeatures {
            out.append(.error("\(name).\(key)", "more than \(limits.cityFeatures)"))
        }
        if (list("trees")?.count ?? 0) > limits.cityTrees {
            out.append(.error("\(name).trees", "more than \(limits.cityTrees) trees"))
        }
        // Every name anyone might see. Links refuse the map; real place names can trip the word filter ("Cock Pond"
        // on Clapham Common), so those are flagged, and the app shows such a name blank rather than refusing a city.
        var links = 0, words = 0
        func scan(_ v: JSONValue, _ path: String) {
            switch v {
            case .string(let s) where MapText.hasLink(s):
                if links < 5 { out.append(.error(path, "“\(s)” has a link, address or handle")) }
                links += 1
            case .string(let s) where MapText.isOffensive(s, whole: s.count <= 48):
                if words < 5 { out.append(.warning(path, "“\(s)” is on the word filter, so the app shows it without its name")) }
                words += 1
            case .array(let a): for (i, x) in a.enumerated() { scan(x, "\(path)[\(i)]") }
            case .object(let d): for (k, x) in d { scan(x, "\(path).\(k)") }
            default: break
            }
        }
        scan(v, name)
        return out
    }
}

// MARK: - The checks

private struct Checker {
    let file: MapFile
    let limits: MapLimits
    let bundled: Bool
    var issues: [MapIssue] = []
    var warnedIndex = false

    init(file: MapFile, limits: MapLimits, bundled: Bool) {
        self.file = file
        self.limits = limits
        self.bundled = bundled
    }

    mutating func error(_ path: String, _ message: String) { issues.append(.error(path, message)) }
    mutating func warning(_ path: String, _ message: String) { issues.append(.warning(path, message)) }

    var box: MapFile.Box { file.world.box }
    var nodeIDs: Set<String> { Set(file.world.network?.nodes.map(\.id) ?? []) }

    /// Whether a point is near enough the box (it may spill a quarter of the box over each side).
    func inBounds(_ p: SIMD2<Double>) -> Bool {
        let u = box.unit(p)
        return u.x >= -0.25 && u.x <= 1.25 && u.y >= -0.25 && u.y <= 1.25
    }

    mutating func points(_ pts: [SIMD2<Double>], _ path: String, min: Int, max: Int) {
        if pts.count < min || pts.count > max {
            error(path, "needs \(min) to \(max) points; it has \(pts.count)")
        }
        if let i = pts.firstIndex(where: { !inBounds($0) }) {
            error("\(path)[\(i)]", "[\(Int(clamped: pts[i].x)), \(Int(clamped: pts[i].y))] is far outside the world's box")
        }
    }

    mutating func text(_ s: String, _ path: String, _ kind: MapText.Kind) {
        if let problem = MapText.problem(s, kind) { error(path, problem) }
    }

    mutating func identifier(_ s: String, _ path: String) {
        if !MapText.isIdentifier(s) { error(path, "\"\(s)\" isn't allowed: 2–40 characters of a–z, 0–9 and hyphens, starting with a letter or digit") }
    }

    func range(_ x: Double, _ lo: Double, _ hi: Double) -> Bool { x >= lo && x <= hi }

    // MARK: Header

    mutating func checkHeader(maintainerSigned: Bool) {
        identifier(file.id, "id")
        text(file.name, "name", .title)
        text(file.blurb, "blurb", .blurb)
        if file.version < 1 { error("version", "starts at 1") }
        if let c = file.created, !MapText.isDate(c) { warning("created", "\"\(c)\" isn't an RFC 3339 date (2026-11-08 or 2026-11-08T19:00:00Z)") }
        if let l = file.license { text(l, "license", .credits) }
        if let c = file.credits { text(c, "credits", .credits) }
        switch NameRules.check(file.author.name) {
        case nil: break
        case .reserved?:
            if !bundled && !maintainerSigned {
                warning("author.name", "“\(file.author.name)” is reserved for the app's own maps, and this one isn't signed by a maintainer: show it as unverified")
            }
        case let problem?: error("author.name", problem.message)
        }
        if let k = file.author.key, Data(hex: k)?.count != 32 || k != k.lowercased() {
            error("author.key", "expected 64 lower-case hex characters (an Ed25519 public key)")
        }
    }

    // MARK: World

    mutating func checkWorld(landmarkKinds: Set<String>?, villageKinds: Set<String>?) {
        let w = file.world
        if !range(w.box.size, limits.minBox, limits.maxBox) {
            error("world.box.size", "\(Int(clamped: w.box.size)) m: a world's box is \(Int(limits.minBox)) m to \(Int(limits.maxBox / 1000)) km across")
        }
        if !range(w.box.origin.x, -1e7, 1e7) || !range(w.box.origin.y, -1e7, 1e7) { error("world.box.origin", "is more than 10,000 km away") }
        if let g = w.geo, !range(g.origin.x, -85, 85) || !range(g.origin.y, -180, 180) {
            error("world.geo.origin", "expected [latitude, longitude] in degrees")
        }
        if let t = w.terrain {
            if !range(t.base, -500, 9000) { error("world.terrain.base", "a height from -500 to 9,000 m") }
            if t.hills.count > limits.hills { error("world.terrain.hills", "at most \(limits.hills) hills") }
            for (i, h) in t.hills.enumerated() {
                let p = "world.terrain.hills[\(i)]"
                if !inBounds(h.centre) { error(p + ".centre", "is far outside the world's box") }
                if !range(h.sigma.x, 1, 100_000) || !range(h.sigma.y, 1, 100_000) { error(p + ".sigma", "each from 1 m to 100 km") }
                if !range(h.height, -3000, 9000) { error(p + ".height", "from -3,000 to 9,000 m") }
            }
            if t.coasts.count > limits.coasts { error("world.terrain.coasts", "at most \(limits.coasts) coasts") }
            for (i, c) in t.coasts.enumerated() { points(c, "world.terrain.coasts[\(i)]", min: 3, max: limits.polygonPoints) }
            if t.lakes.count > limits.lakes { error("world.terrain.lakes", "at most \(limits.lakes) lakes") }
            for (i, l) in t.lakes.enumerated() {
                points(l.points, "world.terrain.lakes[\(i)].points", min: 3, max: limits.polygonPoints)
                if !range(l.level, -500, 9000) { error("world.terrain.lakes[\(i)].level", "a height from -500 to 9,000 m") }
                if let n = l.name { text(n, "world.terrain.lakes[\(i)].name", .label) }
                if let b = l.bank, !range(b, 1, 500) { error("world.terrain.lakes[\(i)].bank", "from 1 to 500 m") }
                if let d = l.depth, !range(d, 0.2, 200) { error("world.terrain.lakes[\(i)].depth", "from 0.2 to 200 m") }
                if let c = l.shore, MapColour.parse(c) == nil { error("world.terrain.lakes[\(i)].shore", "expected a colour, \"#rrggbb\"") }
            }
            // The height grid (AGENTS.md, "The ground's heights").
            if let g = t.grid {
                let p = "world.terrain.base"
                if !inBounds(g.origin) { error(p + ".origin", "is far outside the world's box") }
                if !range(g.cell, 1, 1000) { error(p + ".cell", "from 1 to 1,000 m between samples") }
                if !range(g.low, -12_000, 9000) || !range(g.high, -12_000, 9000) { error(p, "low and high are heights from -12,000 to 9,000 m") }
                if !(g.high > g.low) { error(p + ".high", "must be above low") }
            }
            if t.islets.count > limits.islets { error("world.terrain.islets", "at most \(limits.islets) islets") }
            for (i, l) in t.islets.enumerated() {
                let p = "world.terrain.islets[\(i)]"
                if !inBounds(l.at) { error(p + ".at", "is far outside the world's box") }
                if !range(l.radius, 1, 5000) { error(p + ".radius", "from 1 to 5,000 m") }
                if !range(l.height, 0, 2000) { error(p + ".height", "from 0 to 2,000 m") }
            }
            if t.rocks.count > limits.islets * 4 { error("world.terrain.rocks", "at most \(limits.islets * 4) rocks") }
            for (i, r) in t.rocks.enumerated() {
                let p = "world.terrain.rocks[\(i)]"
                if !inBounds(r.at) { error(p + ".at", "is far outside the world's box") }
                if !range(r.radius, 0.5, 100) { error(p + ".radius", "from 0.5 to 100 m") }
                if !range(r.height, 0.5, 300) { error(p + ".height", "from 0.5 to 300 m") }
                if r.seed < 0 || r.seed > 0xFFFF_FFFF { error(p + ".seed", "a whole number from 0 to 4,294,967,295") }
            }
            if let sl = t.snowline, !range(sl, -500, 9000) { error("world.terrain.snowline", "a height from -500 to 9,000 m") }
            if let r = t.roughness {
                if r.seed < 0 || r.seed > 0xFFFF_FFFF { error("world.terrain.roughness.seed", "a whole number from 0 to 4,294,967,295") }
                if !range(r.origin.x, -1e7, 1e7) || !range(r.origin.y, -1e7, 1e7) { error("world.terrain.roughness.origin", "is more than 10,000 km away") }
                if !range(r.scale, 0.5, 2) { error("world.terrain.roughness.scale", "from 0.5 to 2") }
                if t.grid == nil { warning("world.terrain.roughness", "only goes on top of a height grid (world.terrain.base as an object); without one the regions' roughness is drawn anyway") }
            }
        }
        if w.regions.count > limits.regions { error("world.regions", "at most \(limits.regions) regions") }
        for (i, r) in w.regions.enumerated() {
            let p = "world.regions[\(i)]"
            text(r.name, p + ".name", .label)
            if Biome(fileName: r.biome) == nil { warning(p + ".biome", "\"\(r.biome)\" isn't a biome this version knows; it's countryside here") }
            if !inBounds(r.centre) { error(p + ".centre", "is far outside the world's box") }
            if !range(r.radius, 1, 1_000_000) { error(p + ".radius", "from 1 m to 1,000 km") }
            if let f = r.flavour, !MapValidation.flavours.contains(f) {
                warning(p + ".flavour", "\"\(f)\" isn't a feel this version knows (\(MapValidation.flavours.sorted().joined(separator: ", ")))")
            }
        }
        if w.rivers.count > limits.rivers { error("world.rivers", "at most \(limits.rivers) rivers") }
        for (i, r) in w.rivers.enumerated() {
            points(r.points, "world.rivers[\(i)].points", min: 2, max: limits.polygonPoints)
            if !range(r.width, 1, 5000) { error("world.rivers[\(i)].width", "from 1 to 5,000 m") }
            if let n = r.name { text(n, "world.rivers[\(i)].name", .label) }
        }
        if w.rivers.count > 1 { warning("world.rivers", "this version draws the first river only") }
        if w.landmarks.count > limits.landmarks { error("world.landmarks", "at most \(limits.landmarks) landmarks") }
        for (i, l) in w.landmarks.enumerated() {
            let p = "world.landmarks[\(i)]"
            if !MapText.isNodeID(l.kind) { error(p + ".kind", "\"\(l.kind)\" isn't allowed: 1–40 letters, digits, '_' and '-'") }
            else if let kinds = landmarkKinds, !kinds.contains(l.kind) {
                warning(p + ".kind", kinds.isEmpty ? "\"\(l.kind)\" isn't drawn: the map has no landmarks.json to draw it from"
                        : "\"\(l.kind)\" isn't a kind of landmark in the map's landmarks.json, so it isn't drawn")
            }
            if !inBounds(l.at) { error(p + ".at", "is far outside the world's box") }
        }
        if let n = w.network { checkNetwork(n) }
        // The country, the roads' bends and the villages (AGENTS.md, map.json's world).
        if w.followRegions && w.regions.isEmpty { warning("world.followRegions", "has no regions to follow: add world.regions") }
        if w.regionsFollowGround && (w.regions.isEmpty || w.terrain?.grid == nil) {
            warning("world.regionsFollowGround", "needs world.regions and a height grid (world.terrain.base, heights.png) to follow")
        }
        if let b = w.tightestBend, !range(b, 5, 100) { error("world.tightestBend", "a radius from 5 to 100 m") }
        if w.villages.count > limits.regions { error("world.villages", "at most \(limits.regions) villages") }
        for (i, v) in w.villages.enumerated() {
            let p = "world.villages[\(i)]"
            text(v.name, p + ".name", .label)
            if let kinds = villageKinds, !kinds.contains(v.kind) {
                warning(p + ".kind", kinds.isEmpty ? "\"\(v.kind)\" isn't built: the map has no villages.json to build it from"
                        : "\"\(v.kind)\" isn't a kind of village in the map's villages.json (\(kinds.sorted().joined(separator: ", ")))")
            }
            if !inBounds(v.centre) { error(p + ".centre", "is far outside the world's box") }
            if !range(v.radius, 20, 5000) { error(p + ".radius", "from 20 to 5,000 m") }
            if let sq = v.square, !range(sq, 5, 1000) { error(p + ".square", "from 5 to 1,000 m") }
        }
        var lumpNames = Set<String>()
        for (i, l) in w.lumps.enumerated() {
            let p = "world.lumps[\(i)]"
            if !MapPackage.isEntryName(l.name) || l.name == MapPackage.mapEntry || l.name == MapPackage.signaturesEntry {
                error(p + ".name", "\"\(l.name)\" isn't allowed: 1–64 characters of a–z, 0–9, '.', '_' and '-', and not map.json or signatures.json")
            }
            if !lumpNames.insert(l.name).inserted { error(p + ".name", "\"\(l.name)\" is named twice") }
            if !MapValidation.lumpKinds.contains(l.kind) { warning(p + ".kind", "\"\(l.kind)\" isn't a kind of lump this version uses; it's carried but not read") }
            if Data(hex: l.sha256)?.count != 32 { error(p + ".sha256", "expected 64 hex characters") }
            if l.bytes < 0 || l.bytes > limits.lumpBytes { error(p + ".bytes", "from 0 to \(limits.lumpBytes.formatted())") }
        }
        // Several city lumps are fine (one per route, each clipped to its route); each route names its own then.
    }

    mutating func checkNetwork(_ n: MapFile.Network) {
        if n.nodes.count > limits.nodes { error("world.network.nodes", "at most \(limits.nodes) junctions") }
        if n.roads.count > limits.roads { error("world.network.roads", "at most \(limits.roads) roads") }
        var at: [String: MapFile.Node] = [:]
        for (i, node) in n.nodes.enumerated() {
            let p = "world.network.nodes[\(i)]"
            if !MapText.isNodeID(node.id) { error(p + ".id", "\"\(node.id)\" isn't allowed: 1–40 letters, digits, '_' and '-'") }
            if at[node.id] != nil { error(p + ".id", "\"\(node.id)\" is used twice") }
            at[node.id] = node
            if !inBounds(node.at) { error(p + ".at", "is far outside the world's box") }
            if !range(node.height, -500, 9000) { error(p + ".height", "from -500 to 9,000 m") }
        }
        let total = n.roads.reduce(0) { $0 + $1.points.count }
        if total > limits.roadPoints { error("world.network.roads", "\(total) points in all; at most \(limits.roadPoints)") }
        var steep = 0
        for (i, r) in n.roads.enumerated() {
            let p = "world.network.roads[\(i)]"
            text(r.name, p + ".name", .label)
            if !MapValidation.roadKinds.contains(r.kind) { warning(p + ".kind", "\"\(r.kind)\" isn't a kind of road this version knows; it's drawn as tarmac") }
            if let sf = r.surface, !MapValidation.surfaces.contains(sf) {
                warning(p + ".surface", "\"\(sf)\" isn't a surface this version draws (\(MapValidation.surfaces.sorted().joined(separator: ", "))); it's drawn as tarmac")
            }
            guard r.points.count >= 2 else { error(p + ".points", "a road needs at least 2 points"); continue }
            for (end, id, q) in [("from", r.from, r.points[0]), ("to", r.to, r.points[r.points.count - 1])] {
                guard let node = at[id] else { error("\(p).\(end)", "\"\(id)\" isn't a junction in world.network.nodes"); continue }
                if simd_distance(node.at, SIMD2(q.x, q.y)) > 25 {
                    warning("\(p).\(end)", "the road's end is \(Int(clamped: simd_distance(node.at, SIMD2(q.x, q.y)))) m from junction \(id)")
                }
            }
            if let j = r.points.firstIndex(where: { !inBounds(SIMD2($0.x, $0.y)) }) { error("\(p).points[\(j)]", "is far outside the world's box") }
            for j in 1..<r.points.count {
                let a = r.points[j - 1], b = r.points[j]
                let d = simd_distance(SIMD2(a.x, a.y), SIMD2(b.x, b.y))
                if d >= 5, abs(b.z - a.z) / d * 100 > 15 {
                    if steep == 0 { warning("\(p).points[\(j)]", "steeper than 15% (\(String(format: "%.0f", abs(b.z - a.z) / d * 100))%): the ground will look odd there") }
                    steep += 1
                }
            }
        }
    }

    // MARK: Routes

    mutating func checkRoute(_ r: MapFile.Route, _ p: String, contentHash: Data?) -> MapRouteSummary? {
        let before = issues.filter(\.isError).count
        identifier(r.id, p + ".id")
        text(r.name, p + ".name", .title)
        text(r.blurb, p + ".blurb", .blurb)
        if let x = r.index {
            if !(1...31).contains(x) { error(p + ".index", "built-in indexes are 1 to 31") }
            else if !bundled && !warnedIndex {
                warning(p + ".index", "only maps bundled with the app use an index; it's ignored here (and on any other route)")
                warnedIndex = true
            }
        }
        for (i, s) in r.scenery.enumerated() where Biome(fileName: s) == nil {
            warning("\(p).scenery[\(i)]", "\"\(s)\" isn't a biome this version knows; it's left out")
        }
        for (i, s) in r.suits.enumerated() where CourseType(rawValue: s) == nil {
            warning("\(p).suits[\(i)]", "\"\(s)\" isn't a road type this version knows; it's left out")
        }
        points(r.points, p + ".points", min: 4, max: limits.routePoints)
        if r.points.count >= 3 {
            // The loop closes itself from the last point to the first; a closing step far longer than any other means
            // the points stopped part of the way round.
            let gap = simd_distance(r.points[0], r.points[r.points.count - 1])
            let longest = zip(r.points, r.points.dropFirst()).map { simd_distance($0, $1) }.max() ?? 0
            if gap > limits.loopGap && gap > 3 * longest {
                error(p + ".points", "the route doesn't come back to where it starts: its last point is \(Int(clamped: gap)) m from its first, and no other step is longer than \(Int(clamped: longest)) m. Routes are loops: take the points all the way round (if the straight back is meant, put points along it).")
            }
        }
        if !(r.startAt >= 0 && r.startAt < 1) { error(p + ".startAt", "a fraction from 0 up to (not including) 1") }
        if !range(r.startHeight, -500, 9000) { error(p + ".startHeight", "from -500 to 9,000 m") }
        if let b = r.box {
            if !range(b.size, limits.minBox, limits.maxBox) { error(p + ".box.size", "\(Int(clamped: b.size)) m: a box is \(Int(limits.minBox)) m to \(Int(limits.maxBox / 1000)) km across") }
            if !range(b.origin.x, -1e7, 1e7) || !range(b.origin.y, -1e7, 1e7) { error(p + ".box.origin", "is more than 10,000 km away") }
        }
        let cities = file.world.lumps.filter { $0.kind == "city" }.map(\.name)
        if let c = r.city {
            if !cities.contains(c) { error(p + ".city", "\"\(c)\" isn't a city lump in world.lumps") }
        } else if cities.count > 1 {
            error(p + ".city", "the world has \(cities.count) city lumps; say which this route uses")
        }
        legs(r.legs, p + ".legs", max: limits.legs)

        for (i, w) in r.wind.enumerated() {
            let q = "\(p).wind[\(i)]"
            if !(w.start >= 0 && w.start < w.end && w.end <= 1) { error(q, "start and end are fractions of the lap, 0 ≤ start < end ≤ 1") }
            if !range(w.speed, 0, 30) { error(q + ".speed", "from 0 to 30 m/s") }
            if !range(w.from, -360, 720) { error(q + ".from", "degrees clockwise from north, 0 to 360") }
        }
        if r.wind.count > limits.windZones { error(p + ".wind", "at most \(limits.windZones) wind zones") }
        if r.streets.count > limits.streets { error(p + ".streets", "at most \(limits.streets) streets") }
        for (i, s) in r.streets.enumerated() {
            if !(s.start >= 0 && s.start < 1) { error("\(p).streets[\(i)].start", "a fraction of the lap, 0 up to 1") }
            if i > 0, s.start < r.streets[i - 1].start { warning("\(p).streets[\(i)]", "streets should be in order round the lap") }
            text(s.name, "\(p).streets[\(i)].name", .label)
        }
        nodePath(r.nodes, p + ".nodes")

        if r.forks.count > limits.forks { error(p + ".forks", "at most \(limits.forks) forks") }
        for (i, f) in r.forks.enumerated() {
            let q = "\(p).forks[\(i)]"
            if !(f.start >= 0 && f.start < f.end && f.end < 1) { error(q, "start and end are fractions of the lap, 0 ≤ start < end < 1") }
            if i > 0, f.start < r.forks[i - 1].end { error(q, "forks must be in order round the lap and mustn't overlap") }
            points(f.points, q + ".points", min: 0, max: limits.forkPoints)
            legs(f.legs, q + ".legs", max: limits.forkLegs)
            if let n = f.name { text(n, q + ".name", .label) }
            nodePath(f.nodes, q + ".nodes", path: false)
        }
        guard issues.filter(\.isError).count == before else { return nil }

        // The profile, before the app builds the lap: length, closing the loop, gradients, forks meeting.
        let design = RouteDesign(file: file, route: r, id: bundled ? nil : contentHash.map { MapFile.designID(route: r.id, contentHash: $0) })
        let drawn = design.polyline().cum.last ?? 0
        let rbox = r.unitBox(in: file.world)
        let target = (drawn * rbox.size / 10).rounded() * 10
        if !range(target, limits.minLap, limits.maxLap) {
            error(p + ".points", "the lap is \(km(target)) long; a lap is \(km(limits.minLap)) to \(km(limits.maxLap))")
            return nil
        }
        let sum = r.legs.reduce(0) { $0 + $1.length }
        let stretch = target / sum
        if !range(stretch, 0.5, 2) {
            error(p + ".legs", "the legs add up to \(km(sum)) but the road is \(km(target)) long. True-scale legs are stretched to the road; make them add up to its length.")
            return nil
        }
        if abs(stretch - 1) > 0.05 {
            warning(p + ".legs", "the legs add up to \(km(sum)) but the road is \(km(target)) long, so they're stretched by \(String(format: "%+.0f", (stretch - 1) * 100))%")
        }
        let lengths = r.legs.map { $0.length * stretch }
        let rise = zip(r.legs, lengths).reduce(0) { $0 + $1.0.grade / 100 * $1.1 }
        if abs(rise) > limits.closeTolerance {
            error(p + ".legs", "the lap doesn't come back to the height it starts at: it \(rise > 0 ? "climbs" : "drops") \(Int(clamped: abs(rise).rounded())) m net (at most \(Int(limits.closeTolerance)) m, which the flats are tilted to take up)")
        }
        let grades = Self.closed(r.legs, lengths)
        var at = 0.0
        for (i, g) in grades.enumerated() {
            if abs(g) >= limits.maxGrade {
                error("\(p).legs[\(i)]", "\(String(format: "%.1f", abs(g)))% at \(km(at)) is steeper than the \(limits.maxGrade)% limit")
            }
            at += lengths[i]
        }
        for (i, f) in r.forks.enumerated() {
            let a = (f.start * target).rounded(), b = (f.end * target).rounded()
            if b - a < 100 { error("\(p).forks[\(i)]", "the main road between the junctions is only \(Int(clamped: b - a)) m; at least 100 m"); continue }
            var mainRise = 0.0, s = 0.0
            for (k, len) in lengths.enumerated() {
                let lo = max(s, a), hi = min(s + len, b)
                if hi > lo { mainRise += grades[k] / 100 * (hi - lo) }
                s += len
            }
            let branch = design.branch(design.splits[i], main: design.polyline())
            let drawnAlt = zip(branch, branch.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } * rbox.size
            let altSum = f.legs.reduce(0) { $0 + $1.length }
            if !range(altSum / max(drawnAlt, 1), 0.8, 1.25) {
                warning("\(p).forks[\(i)].legs", "the other road's legs add up to \(km(altSum)) but it's drawn \(km(drawnAlt)) long; riders' positions on it will look stretched")
            }
            let altRise = f.legs.reduce(0) { $0 + $1.grade / 100 * $1.length }
            if abs(altRise - mainRise) > limits.forkRiseTolerance {
                error("\(p).forks[\(i)].legs", "the other road \(altRise >= 0 ? "climbs" : "drops") \(Int(clamped: abs(altRise).rounded())) m but the main road \(mainRise >= 0 ? "climbs" : "drops") \(Int(clamped: abs(mainRise).rounded())) m between the junctions: they must meet again at the same height (within \(Int(limits.forkRiseTolerance)) m)")
            }
        }
        guard issues.filter(\.isError).count == before else { return nil }

        // The lap itself, as every phone builds it.
        let lap = MapLap.of(design)
        if lap.forks.count != r.forks.count {
            error(p + ".forks", "\(r.forks.count - lap.forks.count) fork(s) couldn't be placed on the lap: keep junctions more than a few metres from each other and from the start line")
        }
        let steepest = (lap.course.segments + lap.forks.flatMap(\.altSegments)).map { abs($0.grade) }.max() ?? 0
        if steepest >= limits.maxGrade {
            error(p, "the lap reaches \(String(format: "%.1f", steepest))% once its forks are tilted to meet; the limit is \(limits.maxGrade)%")
        }
        for f in lap.forks {
            let altRise = f.altSegments.reduce(0) { $0 + $1.grade / 100 * $1.length }
            let mainRise = lap.course.segments.indices.filter { lap.course.starts[$0] >= f.start - 1 && lap.course.starts[$0] < f.start + f.mainLength - 1 }
                .reduce(0) { $0 + lap.course.segments[$1].grade / 100 * lap.course.segments[$1].length }
            if abs(altRise - mainRise) > 0.5 { error("\(p).forks[\(f.id)]", "the two roads don't meet at the same height") }
        }
        return MapRouteSummary(id: r.id, designID: design.id, name: r.name, lapLength: lap.length, ascent: lap.course.ascent,
                               forks: lap.forks.count, banners: lap.segments.map { s in
                                   "\(s.kind == .kom ? "KOM" : "Sprint") \(s.name) \(String(format: "%.1f–%.1f km", s.start / 1000, s.end / 1000))"
                               }, physicsHash: lap.physicsHash, multiplayer: r.multiplayer, lap: lap)
    }

    mutating func legs(_ legs: [MapFile.Leg], _ p: String, max: Int) {
        if legs.isEmpty || legs.count > max { error(p, "needs 1 to \(max) legs; it has \(legs.count)") }
        for (i, l) in legs.enumerated() {
            let q = "\(p)[\(i)]"
            if !range(l.length, 1, 100_000) { error(q + ".length", "from 1 m to 100 km") }
            if !range(l.grade, -50, 50) { error(q + ".grade", "\(l.grade)% isn't a road (and the limit is \(limits.maxGrade)%)") }
            if l.leg == nil { error(q + ".kind", "\"\(l.kind)\" isn't a kind of leg this version knows (road or sprint)") }
            if let n = l.name { text(n, q + ".name", .label) }
        }
    }

    /// Junction names: they must be junctions of the network; on a route, each step should be a road.
    mutating func nodePath(_ nodes: [String], _ p: String, path: Bool = true) {
        guard !nodes.isEmpty else { return }
        guard let n = file.world.network else { warning(p, "names junctions, but the world has no road network"); return }
        let ids = nodeIDs
        if let i = nodes.firstIndex(where: { !ids.contains($0) }) {
            error("\(p)[\(i)]", "\"\(nodes[i])\" isn't a junction in world.network.nodes")
            return
        }
        guard path else { return }
        let roads = Set(n.roads.map { $0.from < $0.to ? "\($0.from)|\($0.to)" : "\($0.to)|\($0.from)" })
        for (a, b) in zip(nodes, nodes.dropFirst()) where !roads.contains(a < b ? "\(a)|\(b)" : "\(b)|\(a)") {
            warning(p, "no road joins \(a) and \(b) in world.network.roads")
            break
        }
    }

    /// The legs' gradients once the lap's flats are tilted to bring it back to its start height (as MapLap does).
    static func closed(_ legs: [MapFile.Leg], _ lengths: [Double]) -> [Double] {
        var g = legs.map(\.grade)
        let rise = zip(g, lengths).reduce(0) { $0 + $1.0 / 100 * $1.1 }
        let flats = g.indices.filter { abs(g[$0]) < 1.5 && legs[$0].kind == "road" }
        let flatLength = flats.reduce(0) { $0 + lengths[$1] }
        if flatLength > 0 {
            for i in flats { g[i] -= rise / flatLength * 100 }
        } else if let i = lengths.indices.max(by: { lengths[$0] < lengths[$1] }) {
            g[i] -= rise / lengths[i] * 100
        }
        return g
    }

    func km(_ m: Double) -> String { String(format: "%.2f km", m / 1000) }
}

// MARK: - Text

/// What text a map may carry. Names and blurbs are shown to every rider who meets the map, so they get the same
/// treatment as rider names (`NameRules`): Latin letters, no links, nothing on the filter.
public enum MapText {
    public enum Kind {
        /// Map and route names: 2–40 characters.
        case title
        /// Roads, streets, climbs, sprints, regions, lakes, rivers: 1–48 characters.
        case label
        /// Up to 600 characters of sentences.
        case blurb
        /// Licence and credits: up to 200 characters.
        case credits
    }

    public static func problem(_ s: String, _ kind: Kind) -> String? {
        let (lo, hi, extra): (Int, Int, String) = switch kind {
        case .title: (2, 40, "-'’.&,()!")
        case .label: (1, 48, "-'’.&,()/")
        case .blurb: (0, 600, ".,;:!?'’\"“”()-–—/&%+°")
        case .credits: (0, 200, ".,;:!?'’\"“”()-–—/&%+°©")
        }
        if s.count < lo { return lo == 1 ? "can't be empty" : "at least \(lo) characters" }
        if s.count > hi { return "\(hi) characters at most (this is \(s.count))" }
        for u in s.unicodeScalars {
            let v = u.value
            let latin = (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || ((0xC0...0x24F).contains(v) && v != 0xD7 && v != 0xF7)
            if !(latin || (0x30...0x39).contains(v) || v == 0x20 || extra.unicodeScalars.contains(u)) {
                return "“\(Character(u))” isn't allowed: Latin letters, digits, spaces and \(extra) only"
            }
        }
        if s != NameRules.tidy(s) { return "has extra spaces (at the ends, or two in a row)" }
        if hasLink(s) { return "no links, addresses or handles" }
        if isOffensive(s, whole: kind == .title || kind == .label) { return "has a word Bikar doesn't allow" }
        return nil
    }

    /// A link or abuse, in any string (lumps' names).
    public static func isAbusive(_ s: String) -> Bool { hasLink(s) || isOffensive(s, whole: s.count <= 48) }

    /// What the check says of words it would rather a map didn't carry (`isAbusive`), where they aren't refused.
    static func abuse(_ s: String) -> String { "“\(s)” has a link, or a word Bikar doesn't allow" }

    /// A web address, a handle or an email address: "://", "www.", "@", or a name, a dot and an ending of 2 to 6 letters
    /// that finishes the word or starts a path or a port ("example.com/page", "example.com:80"). An ending of 7 to 24
    /// letters counts too ("example.photography"), unless it's a sentence's first word with its space missing
    /// ("the climb.Through").
    public static func hasLink(_ s: String) -> Bool {
        guard s.utf8.contains(where: { $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "@") || $0 == UInt8(ascii: ":") }) else { return false }
        let all = Array(s.unicodeScalars)
        return all.split(separator: " ").contains { word in
            guard let lo = word.firstIndex(where: { !wrapping.contains($0) }), let hi = word.lastIndex(where: { !wrapping.contains($0) }) else { return false }
            let w = word[lo...hi]
            if w.contains("@") { return true }
            if w.count >= 4, String(String.UnicodeScalarView(w.prefix(4))).lowercased() == "www." { return true }
            for i in w.indices {
                if w[i] == ":", i + 2 <= hi, w[i + 1] == "/", w[i + 2] == "/" { return true }
                guard w[i] == ".", i > lo, isLetter(w[i - 1]) || w[i - 1].properties.numericType != nil else { continue }
                var end = i + 1
                while end <= hi, isLetter(w[end]) { end += 1 }
                let ending = w[(i + 1)..<end]
                // The ending is over: at the word's end, or at anything but a digit, a hyphen, an apostrophe or another dot.
                if end <= hi, w[end].properties.numericType != nil || "-'’.".unicodeScalars.contains(w[end]) { continue }
                if (2...6).contains(ending.count) { return true }
                if (7...24).contains(ending.count) {
                    let sentence = ending[i + 1].properties.isUppercase && ending[i + 2].properties.isLowercase
                    if !sentence { return true }
                }
            }
            return false
        }
    }

    /// The punctuation left off a word's ends before it's looked at.
    private static let wrapping = Set(".,;:!?)(\"'’”“".unicodeScalars)

    private static func isLetter(_ u: Unicode.Scalar) -> Bool {
        u.isASCII ? (0x61...0x7A).contains(u.value | 0x20) : u.properties.isAlphabetic
    }

    /// The rider-name filter, word by word (and over the whole of a short name, to catch words split by spaces). In
    /// longer text, a word spelt out a letter at a time ("f u c k") is read as one word too.
    public static func isOffensive(_ s: String, whole: Bool) -> Bool {
        (whole && NameRules.isOffensive(s)) || NameRules.hasOffensiveWord(s)
    }

    /// Text from someone else's map or note, safe to print in a terminal: control characters (which can recolour, hide
    /// or rewrite what's on screen) and the marks that turn text round are "?", and it's cut at `most` characters.
    public static func printable(_ s: String, most: Int = 1_000) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate: out.append("?")
            default: out.append(u)
            }
        }
        let text = String(out)
        return text.count > most ? text.prefix(most) + "…" : text
    }

    /// Map and route ids: 2–40 of a–z, 0–9 and '-', starting with a letter or digit.
    public static func isIdentifier(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard (2...40).contains(b.count), b[0] != UInt8(ascii: "-") else { return false }
        return b.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == UInt8(ascii: "-") }
    }

    /// Junction ids and landmark kinds: 1–40 of letters, digits, '_' and '-'.
    public static func isNodeID(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard (1...40).contains(b.count) else { return false }
        return b.allSatisfy { (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-") }
    }

    /// `2026-11-08`, or `2026-11-08T19:00:00Z` (seconds and an offset optional).
    public static func isDate(_ s: String) -> Bool {
        s.range(of: #"^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2}(\.\d{1,9})?)?(Z|[+-]\d{2}:\d{2}))?$"#, options: .regularExpression) != nil
    }
}
