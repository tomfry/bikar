import Foundation
#if canImport(simd)
import simd
#endif

/// A split in a designed map: the main road runs from `u0` to `u1` (fractions of the whole route); the
/// alternative leaves at `u0`, follows `alt` (control points, same box as the map) and rejoins at `u1`.
public struct SplitDesign: Hashable, Sendable {
    public var u0: Double
    public var u1: Double
    public var alt: [SIMD2<Double>]
    /// The alternative's own profile, on maps whose roads are designed (Velora); empty means one is made up
    /// (hills where the main road is flat, flats where it climbs).
    public var altLegs: [Leg] = []
    /// What the alternative road is called, for the signs and the fork prompt.
    public var altName: String? = nil
    /// The junctions the alternative passes through, on a network map.
    public var altNodes: [String] = []

    public init(u0: Double, u1: Double, alt: [SIMD2<Double>], altLegs: [Leg] = [], altName: String? = nil, altNodes: [String] = []) {
        self.u0 = u0
        self.u1 = u1
        self.alt = alt
        self.altLegs = altLegs
        self.altName = altName
        self.altNodes = altNodes
    }
}

/// One stretch of a set map's lap profile: a length, a gradient, and a name if it's a climb or a sprint.
public struct Leg: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case road, sprint }
    public var metres: Double
    public var grade: Double
    public var name: String?
    public var kind: Kind = .road

    public static func flat(_ m: Double, _ g: Double = 0) -> Leg { Leg(metres: m, grade: g) }
    public static func up(_ m: Double, _ g: Double, _ name: String? = nil) -> Leg { Leg(metres: m, grade: g, name: name) }
    public static func down(_ m: Double, _ g: Double) -> Leg { Leg(metres: m, grade: -abs(g)) }
    public static func sprint(_ m: Double, _ name: String) -> Leg { Leg(metres: m, grade: 0, name: name, kind: .sprint) }
}

/// A stretch of road open to the wind (fractions of the lap), blowing from `fromDeg` (0 = map north, clockwise).
public struct WindZone: Hashable, Sendable {
    public var u0: Double
    public var u1: Double
    public var speed: Double
    public var fromDeg: Double

    public init(u0: Double, u1: Double, speed: Double, fromDeg: Double) {
        self.u0 = u0
        self.u1 = u1
        self.speed = speed
        self.fromDeg = fromDeg
    }
}

/// A real street along a true-scale map's lap: where it starts (fraction of the lap) and its name.
public struct StreetSpan: Hashable, Sendable {
    public var u: Double
    public var name: String

    public init(u: Double, name: String) {
        self.u = u
        self.name = name
    }
}

/// A lake from a map file: its shore (unit box) and its water level (metres above the sea), and how its bank falls:
/// the metres from its shore over which the ground dips under it (`bank`; nil: 8), how far under its level its bed lies
/// (`depth`; nil: 1.2), and the colour of a band round its edge (`shore`, 0xRRGGBB; nil: none).
public struct DesignLake: Hashable, Sendable {
    public var name: String?
    public var points: [SIMD2<Double>]
    public var level: Double
    public var bank: Double?
    public var depth: Double?
    public var shore: UInt32?
    public init(name: String? = nil, points: [SIMD2<Double>], level: Double, bank: Double? = nil, depth: Double? = nil, shore: UInt32? = nil) {
        self.name = name
        self.points = points
        self.level = level
        self.bank = bank
        self.depth = depth
        self.shore = shore
    }
}

/// A landmark the world builder draws at a spot on the map (same unit box as the route).
public struct LandmarkSpot: Hashable, Sendable {
    public var kind: String
    public var at: SIMD2<Double>
    /// Facing, degrees clockwise from map north.
    public var yaw: Double = 0

    public init(kind: String, at: SIMD2<Double>, yaw: Double = 0) {
        self.kind = kind
        self.at = at
        self.yaw = yaw
    }
}

/// A hand-designed route shape. Control points live in a unit box (x right, y down on the thumbnail;
/// y maps to world z). Every map is a loop you can lap.
///
/// Single-player rides stretch the spline to whatever length the day's workout needs. Multiplayer rides
/// the map's *set lap* (`legs`): a fixed length and profile that's identical for every rider, so everyone
/// on the map is on the same road. See `MapLap`.
public struct RouteDesign: Identifiable, Hashable, Sendable {
    public let id: String
    /// The map's number on the network (the rider's channel, and the map in a private race's code). Built-in maps
    /// have 1 to 31; downloaded maps get theirs from the status file (`MapLibrary.downloadIndexes`), or 0 (solo only).
    public var index: Int
    public let name: String
    public let blurb: String
    public let isLoop: Bool
    /// Scenery this map insists on (first is the default); empty means any.
    public let lockedTo: [Biome]
    /// Roads this map suits best, for Auto.
    public let suits: [CourseType]
    public let points: [SIMD2<Double>]
    public let splits: [SplitDesign]
    /// Where the lap begins, as a fraction round the loop (lets a loop start on its best straight).
    public var startAt: Double = 0
    /// The set lap's profile, in order from the start line. Multiplayer rides exactly this.
    public var legs: [Leg] = []
    public var wind: [WindZone] = []
    /// Real-world maps are drawn true to scale: metres per unit of the map box. The lap's length then comes
    /// from the drawn road, and the legs are stretched to fit it.
    public var metresPerUnit: Double? = nil
    /// A river's centreline (same box), for maps with one.
    public var river: [SIMD2<Double>] = []
    public var riverWidth: Double = 0
    public var landmarks: [LandmarkSpot] = []
    /// The name of its real-city data (buildings, water, parks, trees, bridges), if it has any, whose coordinates are
    /// metres east/south of the map's origin: `dataLo` and `dataSize` map them into the box.
    public var dataFile: String? = nil
    public var dataLo: SIMD2<Double> = .zero
    public var dataSize: Double = 1
    /// A real place's map: the latitude and longitude (degrees) its data's metres are measured from, so a ride's GPS
    /// track for Strava lands on the real roads (`MapGeo`). London's maps don't need it (they share london.json's
    /// origin); a made-up map leaves it nil and sits at sea.
    public var geoOrigin: SIMD2<Double>? = nil
    /// The real streets along the lap (true-scale maps), in order, each from its fraction of the lap.
    public var streets: [StreetSpan] = []
    /// On a network map (Velora), the junctions the route passes through, in order (the first repeated at the end).
    public var nodes: [String] = []
    /// Height of the start line above the sea, on maps whose heights are absolute (Velora).
    public var startHeight: Double = 0
    /// A map file's lakes (`world.terrain.lakes`), in the same unit box, with their levels (metres above the sea).
    /// Velora's lake and a city's come from their own data instead; this is for `.bikarwad` maps.
    public var lakes: [DesignLake] = []
    /// A `.bikarwad` map's theme.json: its sky, light, fog, water and music, and a time of day or weather it fixes.
    public var theme: MapTheme? = nil
    /// A `.bikarwad` map's hills (`world.terrain.hills`: centre and spread in the same unit box, height in metres) and
    /// coasts (land polygons in the unit box; the sea is outside them all).
    public var hills: [MapFile.Hill] = []
    public var coasts: [[SIMD2<Double>]] = []
    /// A `.bikarwad` map's snow line (`world.terrain.snowline`, metres above the sea), with a height grid or without;
    /// nil: worked out from the roads' heights.
    public var snowline: Double? = nil
    /// Whether it's raced: offered for a private race (and on the calendar where maps.json lists it). A set course for
    /// racing keeps to one country or the other (Mars, or the rest of a map), so a route that rides through both, as the
    /// Tour of Velora does Mars and the Neon Quarter, isn't (map.json's `racing`). It can still be ridden with others.
    public var racing: Bool = true
    /// The same route, not for racing (`racing`).
    public var notForRacing: RouteDesign { var d = self; d.racing = false; return d }
    /// A `.bikarwad` map's rider kits (skins/) and its bots (cast.json). A map with skins dresses every rider in their
    /// own kit everywhere on it (no pressure suit on Mars); its solo rides are ridden against its cast (`castBots`).
    public var skins: [MapSkin] = []
    public var cast: [MapCastRider] = []
    /// The map's country (`world.regions`, in metres of the same box as `dataLo` and `dataSize`), and whether the route's
    /// country follows them along its road (`world.followRegions`): then the zones are read off the regions where the
    /// road goes (`RegionField.zones`), not shared out evenly.
    public var regions: [MapRegion] = []
    public var followRegions: Bool = false
    /// The tightest corner the road is drawn round (radius, metres; `world.tightestBend`): nil for 10 on a route that
    /// names its streets, 16 on any other.
    public var tightestBend: Double? = nil
    /// Where the route runs along the same road twice, both passes are drawn at one height (`world.oneRoadBothWays`).
    public var oneRoadBothWays: Bool = false
    /// Its small maps (Bikar Server's map cards) name its landmarks and the riders on it (the route's `labels`).
    public var labels: Bool = false
    /// The times of day and the weather the route itself allows (map.json's route `time` and `weather`): empty, its
    /// theme's (`allowedTimes`, `allowedWeather`).
    public var routeTimes: [TimeOfDay] = []
    public var routeWeather: [Weather] = []
    /// The times of day it's ridden at: its own, or its theme's; empty, any the rider chooses.
    public var allowedTimes: [TimeOfDay] { routeTimes.isEmpty ? (theme?.timesOfDay ?? []) : routeTimes }
    /// Whether it keeps to some times of day: then the day doesn't move on as it's ridden, or it would leave them.
    public var keepsTime: Bool { !allowedTimes.isEmpty }
    /// The weather it's ridden in: its own, or its theme's; empty, any.
    public var allowedWeather: [Weather] { routeWeather.isEmpty ? (theme?.weathers ?? []) : routeWeather }
    /// An added map's height grid (`world.terrain.base` as an object): its samples are heights.png in the map's folder.
    /// A built-in map's comes from its pack.
    public var terrainBase: MapFile.TerrainBase? = nil
    /// And the roughness it carries on top (`world.terrain.roughness`).
    public var terrainRoughness: MapFile.TerrainRoughness? = nil

    /// Every field, in order (public, for the tools that write maps' sources).
    public init(id: String, index: Int, name: String, blurb: String, isLoop: Bool, lockedTo: [Biome], suits: [CourseType],
                points: [SIMD2<Double>], splits: [SplitDesign], startAt: Double = 0, legs: [Leg] = [], wind: [WindZone] = [],
                metresPerUnit: Double? = nil, river: [SIMD2<Double>] = [], riverWidth: Double = 0, landmarks: [LandmarkSpot] = [],
                dataFile: String? = nil, dataLo: SIMD2<Double> = .zero, dataSize: Double = 1, geoOrigin: SIMD2<Double>? = nil,
                streets: [StreetSpan] = [], nodes: [String] = [], startHeight: Double = 0, lakes: [DesignLake] = [],
                theme: MapTheme? = nil, hills: [MapFile.Hill] = [], coasts: [[SIMD2<Double>]] = [], skins: [MapSkin] = [],
                cast: [MapCastRider] = [], regions: [MapRegion] = [], followRegions: Bool = false, tightestBend: Double? = nil,
                oneRoadBothWays: Bool = false) {
        self.id = id
        self.index = index
        self.name = name
        self.blurb = blurb
        self.isLoop = isLoop
        self.lockedTo = lockedTo
        self.suits = suits
        self.points = points
        self.splits = splits
        self.startAt = startAt
        self.legs = legs
        self.wind = wind
        self.metresPerUnit = metresPerUnit
        self.river = river
        self.riverWidth = riverWidth
        self.landmarks = landmarks
        self.dataFile = dataFile
        self.dataLo = dataLo
        self.dataSize = dataSize
        self.geoOrigin = geoOrigin
        self.streets = streets
        self.nodes = nodes
        self.startHeight = startHeight
        self.lakes = lakes
        self.theme = theme
        self.hills = hills
        self.coasts = coasts
        self.skins = skins
        self.cast = cast
        self.regions = regions
        self.followRegions = followRegions
        self.tightestBend = tightestBend
        self.oneRoadBothWays = oneRoadBothWays
    }

    /// Metres east/south of the data origin to the map box.
    public func unit(metres m: SIMD2<Double>) -> SIMD2<Double> { (m - dataLo) / dataSize }
    /// Drawn true to scale, with the lap the real length of the drawn road (and ridden as laps).
    public var isTrueScale: Bool { metresPerUnit != nil }

    /// The street you're on at a fraction of the lap (any whole laps are dropped), on maps that know.
    public func roadName(atFraction u: Double) -> String? {
        guard !streets.isEmpty else { return nil }
        var f = u.truncatingRemainder(dividingBy: 1)
        if f < 0 { f += 1 }
        var name = streets.last?.name
        for s in streets where s.u <= f { name = s.name }
        return name
    }

    /// The country the course runs through, when it's set by the course: "Countryside", "Alps and Countryside".
    public var sceneryTitle: String? {
        guard !lockedTo.isEmpty else { return nil }
        let titles = lockedTo.map(\.title)
        if let locale = Localizer.shared.formatLocale, titles.count > 1 { return titles.formatted(.list(type: .and).locale(locale)) }
        return titles.count > 1 ? titles.dropLast().joined(separator: ", ") + " and " + titles.last! : titles[0]
    }

    public func allows(_ biome: Biome) -> Bool { lockedTo.isEmpty || lockedTo.contains(biome) }

    // MARK: Geometry

    /// Dense points along the designed route (unit box), with cumulative length, in travel order.
    public func polyline(samples: Int = 1600) -> (pts: [SIMD2<Double>], cum: [Double]) {
        var pts = Self.catmullRom(points, closed: isLoop, samples: samples)
        if isLoop, startAt > 0 {
            let k = Int(Double(pts.count) * startAt) % pts.count
            pts = Array(pts[k...] + pts[..<k])
        }
        if isLoop, let first = pts.first { pts.append(first) }
        var cum = [0.0]
        for i in 1..<pts.count { cum.append(cum[i - 1] + simd_distance(pts[i], pts[i - 1])) }
        return (pts, cum)
    }

    /// Dense points along an alternative branch, from the main road at `u0` to the main road at `u1`.
    public func branch(_ s: SplitDesign, main: (pts: [SIMD2<Double>], cum: [Double])) -> [SIMD2<Double>] {
        let a = Self.point(main, at: s.u0), b = Self.point(main, at: s.u1)
        return Self.catmullRom([a] + s.alt + [b], closed: false, samples: 500)
    }

    /// A smooth open curve through points (rivers).
    public func catmullRomOpen(_ p: [SIMD2<Double>]) -> [SIMD2<Double>] { Self.catmullRom(p, closed: false, samples: max(p.count * 24, 48)) }

    public static func point(_ line: (pts: [SIMD2<Double>], cum: [Double]), at u: Double) -> SIMD2<Double> {
        let total = line.cum.last ?? 1
        let target = (u.clamped(0, 1)) * total
        var lo = 0, hi = line.cum.count - 1
        while lo < hi - 1 {
            let mid = (lo + hi) / 2
            if line.cum[mid] <= target { lo = mid } else { hi = mid }
        }
        let span = max(line.cum[hi] - line.cum[lo], 1e-9)
        let f = (target - line.cum[lo]) / span
        return line.pts[lo] + (line.pts[hi] - line.pts[lo]) * f
    }

    /// Centripetal Catmull-Rom through the control points: smooth, no loops between points.
    public static func catmullRom(_ p: [SIMD2<Double>], closed: Bool, samples: Int) -> [SIMD2<Double>] {
        guard p.count >= 2 else { return p }
        let n = p.count
        var out: [SIMD2<Double>] = []
        let segments = closed ? n : n - 1
        let per = max(samples / segments, 4)
        func pt(_ i: Int) -> SIMD2<Double> {
            closed ? p[((i % n) + n) % n] : p[min(max(i, 0), n - 1)]
        }
        for i in 0..<segments {
            let p0 = pt(i - 1), p1 = pt(i), p2 = pt(i + 1), p3 = pt(i + 2)
            func t(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ prev: Double) -> Double { prev + pow(max(simd_distance(a, b), 1e-9), 0.5) }
            let t0 = 0.0, t1 = t(p0, p1, t0), t2 = t(p1, p2, t1), t3 = t(p2, p3, t2)
            for k in 0..<per {
                let tt = t1 + (t2 - t1) * Double(k) / Double(per)
                func lerp2(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ ta: Double, _ tb: Double) -> SIMD2<Double> {
                    tb - ta < 1e-9 ? a : a + (b - a) * ((tt - ta) / (tb - ta))
                }
                let a1 = lerp2(p0, p1, t0, t1), a2 = lerp2(p1, p2, t1, t2), a3 = lerp2(p2, p3, t2, t3)
                let b1 = lerp2(a1, a2, t0, t2), b2 = lerp2(a2, a3, t1, t3)
                out.append(lerp2(b1, b2, t1, t2))
            }
        }
        if !closed { out.append(p[n - 1]) }
        return out
    }
}

/// The maps you can ride: designed, not random, and every one a loop.
public enum MapLibrary {
    /// Every map built into the app: the routes of its packs (`BuiltInPacks`, Content/Maps), in the index's
    /// order. Their order, ids and network numbers never change: riders on every version race by them.
    public static let all: [RouteDesign] = BuiltInPacks.designs

    public static func find(_ id: String) -> RouteDesign? {
        all.first { $0.id == id } ?? downloads.withLock { list in list.first { $0.id == id } }
    }
    /// The map with this network number: a built-in map's, or a downloaded map's (128 and up).
    public static func find(index: Int) -> RouteDesign? {
        if let d = all.first(where: { $0.index == index }) { return d }
        guard downloadIndexes.contains(index) else { return nil }
        return downloads.withLock { list in list.first { $0.index == index } }
    }

    /// The built-in maps open for riding with others: the event calendar, private races and the bots stay on these,
    /// so every version of the app has the same schedule. Every built-in map is open; the calendar and the bots share
    /// them out.
    public static let multiplayerIDs = all.map(\.id)
    public static var multiplayer: [RouteDesign] { multiplayerIDs.compactMap { find($0) } }
    /// Whether riders can ride this map together: a built-in map, or a downloaded one with a network number.
    public static func isMultiplayer(_ id: String) -> Bool {
        multiplayerIDs.contains(id) || downloads.withLock { list in list.contains { $0.id == id && downloadIndexes.contains($0.index) } }
    }

    // MARK: Downloaded maps

    /// Network numbers for downloaded maps, given by the status file; the built-in maps keep everything below.
    public static let downloadIndexes = 128...255

    private static let downloads = LockedBox<[RouteDesign]>([])
    private static let dataFolders = LockedBox<[String: URL]>([:])

    /// Maps downloaded from bikar.app (the status file's `maps`, each signed by a maintainer), in the order they were
    /// added. They're ridden solo, in free rides and in specials, never in the regular calendar.
    public static var downloaded: [RouteDesign] { downloads.withLock { $0 }.filter { !isCustom($0.id) } }
    public static func isDownloaded(_ id: String) -> Bool { downloads.withLock { list in list.contains { $0.id == id } } }
    /// Every map: the built-in ones, then the downloaded ones.
    public static var everything: [RouteDesign] { all + downloaded }
    /// The maps for riding with others outside the calendar (free rides, specials): the built-in ones, then the
    /// downloaded ones that have a network number.
    public static var rideWithOthers: [RouteDesign] { multiplayer + downloaded.filter { downloadIndexes.contains($0.index) } }

    /// Adds a downloaded map's routes (replacing any with the same ids). `dataFolder` holds its data lumps, which its
    /// routes name as `maps/<id>/<lump>` (`dataURL`).
    public static func addDownloaded(_ designs: [RouteDesign], dataKey: String? = nil, dataFolder: URL? = nil) {
        let ids = Set(designs.map(\.id))
        downloads.withLock { list in
            list.removeAll { ids.contains($0.id) }
            // A built-in map's id or number always wins: a download never stands in for one.
            list += designs.filter { d in !all.contains { $0.id == d.id } && !(d.index > 0 && all.contains { $0.index == d.index }) }
        }
        if let dataKey, let dataFolder { dataFolders.withLock { $0[dataKey] = dataFolder } }
    }

    /// Forgets every downloaded map (tests).
    public static func removeDownloaded() {
        downloads.withLock { $0 = [] }
        dataFolders.withLock { $0 = [:] }
        customIDs.withLock { $0 = [] }
        customMaps.withLock { $0 = [:] }
    }

    // MARK: Maps riders add

    private static let customIDs = LockedBox<Set<String>>([])
    /// Each added map's ID (64 hex digits) and its routes' design ids, in map.json's order.
    private static let customMaps = LockedBox<[String: [String]]>([:])

    /// Adds the routes of a map a rider added (a `.bikarwad`): found by id like any map, ridden solo, never on the
    /// calendar or in free rides (no network number). With its map's ID (`mapID`), its routes can be raced in private
    /// races (`PrivateCode.makeCustom`), on a network number of their own (`wireIndex`).
    public static func addCustom(_ designs: [RouteDesign], mapID: String? = nil) {
        let solo = designs.map { d -> RouteDesign in
            var d = d
            d.index = 0
            return d
        }
        addDownloaded(solo)
        customIDs.withLock { $0.formUnion(solo.map(\.id)) }
        if let mapID { customMaps.withLock { $0[mapID] = solo.map(\.id) } }
    }

    /// Takes a rider's map's routes out of the library (they deleted it).
    public static func removeCustom(ids: [String]) {
        let gone = Set(ids)
        downloads.withLock { list in list.removeAll { gone.contains($0.id) } }
        customIDs.withLock { $0.subtract(gone) }
        customMaps.withLock { maps in maps = maps.filter { !$0.value.contains(where: gone.contains) } }
    }

    /// The ID (64 hex digits) of the added map a route belongs to.
    public static func customMapID(of designID: String) -> String? {
        guard isCustom(designID) else { return nil }
        return customMaps.withLock { maps in maps.first { $0.value.contains(designID) }?.key }
    }

    /// An added map's routes, in map.json's order (a private race's code names one by its place here).
    public static func customRoutes(map mapID: String) -> [RouteDesign] {
        let ids = customMaps.withLock { $0[mapID] } ?? []
        return ids.compactMap { id in downloads.withLock { list in list.first { $0.id == id } } }
    }

    /// The added map whose ID starts with these bytes (a private race's code carries the first 12).
    public static func customMap(prefix: Data) -> String? {
        guard !prefix.isEmpty else { return nil }
        let hex = prefix.hex
        return customMaps.withLock { maps in maps.keys.sorted().first { $0.hasPrefix(hex) } }
    }

    // MARK: On the network

    /// The map's number on the network (the rider's channel, and RiderState's map): a built-in or downloaded map's own;
    /// for an added map's route, one in `CustomMapNet.channels` from its map's ID; 0 for a map that has neither.
    public static func wireIndex(of d: RouteDesign) -> Int {
        if d.index > 0 { return d.index }
        return customMapID(of: d.id).map { Int(CustomMapNet.channel(mapID: $0)) } ?? 0
    }

    /// What results (`ResultMsg.map`) and lap records (`LapMsg.map`) call the map: a built-in or downloaded map's id;
    /// an added map's route as `<route>@<its map's whole ID>` (`CustomMapNet.name`), so records are kept per map ID.
    public static func wireName(of d: RouteDesign) -> String {
        guard let mapID = customMapID(of: d.id) else { return d.id }
        return CustomMapNet.name(route: String(d.id.prefix { $0 != "@" }), mapID: mapID)
    }

    /// The added map's route that a wire name (`wireName`) is, if this device has it.
    public static func design(wireName: String) -> RouteDesign? {
        guard let (route, mapID) = CustomMapNet.parse(wireName) else { return nil }
        return customRoutes(map: mapID).first { $0.id.prefix { $0 != "@" } == route }
    }

    /// Whether a route is from a map a rider added.
    public static func isCustom(_ id: String) -> Bool { customIDs.withLock { $0.contains(id) } }
    /// The routes of maps riders added, in the order they were added.
    public static var custom: [RouteDesign] { downloads.withLock { list in list }.filter { isCustom($0.id) } }

    /// Where a downloaded map's data file is: `name` is a route's `dataFile`, "maps/<key>/<lump>" (without ".json").
    public static func dataURL(_ name: String, suffix: String = "") -> URL? {
        let parts = name.split(separator: "/", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "maps", let folder = dataFolders.withLock({ $0[parts[1]] }) else { return nil }
        let file = parts[2] + suffix + ".json"
        guard !file.contains("/"), !file.hasPrefix(".") else { return nil }
        return folder.appendingPathComponent(file)
    }

    /// The map Auto picks: one that suits the road and allows the scenery, by index order.
    public static func auto(for type: CourseType, world: WorldChoice, seed: UInt64) -> RouteDesign {
        // With Auto or Grand Tour scenery, only maps that take any country; a locked map only when you chose its country.
        // Routes whose country follows the map's regions bring their own, so Auto can take any of them; a chosen country
        // narrows them to the routes that pass through it. A city's or Mars's only when their country is chosen.
        let biome = world.biome
        let fits = all.filter { d in
            d.suits.contains(type) && (biome.map { d.allows($0) } ?? (d.followRegions || d.lockedTo.isEmpty))
        }
        var pool = fits.isEmpty ? all.filter { $0.followRegions || $0.lockedTo.isEmpty } : fits
        if pool.isEmpty { pool = all }
        // A stable pick per seed, so "new road" can change the map too.
        return pool[Int(seed % UInt64(pool.count))]
    }
}
