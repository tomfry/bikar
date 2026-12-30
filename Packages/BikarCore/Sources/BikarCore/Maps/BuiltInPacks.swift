import Foundation

/// Bikar's own maps, shipped as map folders in the app (`Content/Maps/<name>/`, the app's `Maps/` folder) and
/// read through the same door as anyone's: map.json by `MapFile`, its routes by `MapFile.rideDesigns`. Nothing about
/// them is code. Each pack's map.json is its source: the map tools (Content/tools: London's courses, Velora's roads)
/// change it in place (AGENTS.md, "Bikar's own maps").
///
/// `Maps/maps.json`, the index, lists the packs in order (their routes, each pack's in its map.json's order, are
/// `MapLibrary.all`, so a map's place in the list never moves) and the calendar's maps.
///
/// The world builder takes a built-in route's world from its pack: `pack(of: design)` (by the route's `dataFile`, the
/// folder's name), whose `file.world` is map.json's and `folder` holds everything else the map brings.
public enum BuiltInPacks {
    /// One built-in map: its folder, its map.json and its routes as the app rides them.
    public struct Pack: Sendable {
        /// The folder's name: its routes' `dataFile`, and the library its models go by (`london:<name>`).
        public let name: String
        public let folder: URL
        public let file: MapFile
        public let designs: [RouteDesign]
    }

    /// `Maps/maps.json`: which maps are built in, in what order, which the event calendar rides, and how the map screen
    /// groups them.
    public struct Index: Equatable, Sendable {
        public var packs: [String]
        /// The calendar's home maps (its everyday races), then the maps its tours visit in turn.
        public var calendarHome: [String] = []
        public var calendarTour: [String] = []
        /// The worlds the map screen offers, in order: each a tile of its own, with the packs' courses under it.
        public var worlds: [World] = []

        public init(packs: [String], calendarHome: [String] = [], calendarTour: [String] = [], worlds: [World] = []) {
            self.packs = packs
            self.calendarHome = calendarHome
            self.calendarTour = calendarTour
            self.worlds = worlds
        }
    }

    /// One world on the map screen: a name, a line about it and a symbol on its tile, a little chart of it, and the
    /// packs whose courses are its.
    public struct World: Equatable, Sendable, Identifiable {
        /// The tile's name in the app (`world_<id>`): a–z, 0–9, - and _.
        public var id: String
        public var name: String
        public var blurb: String
        /// The symbol beside its name (an SF Symbol's name).
        public var symbol: String
        public var packs: [String]
        /// Offers Auto (a course picked to suit the road) before its courses, and its tile chooses it; otherwise the tile
        /// chooses its first course.
        public var auto = false
        /// The tile's chart draws every course's road thin (`all`), or its first course's bright (`first`), over the packs'
        /// coasts, lakes and the first course's river.
        public var thumbnail = "first"

        public init(id: String, name: String, blurb: String, symbol: String, packs: [String], auto: Bool = false, thumbnail: String = "first") {
            self.id = id
            self.name = name
            self.blurb = blurb
            self.symbol = symbol
            self.packs = packs
            self.auto = auto
            self.thumbnail = thumbnail
        }
    }

    public static let indexEntry = "maps.json"
    public static let format = 1

    /// The packs, read once (the first time anything asks for a map).
    public static var packs: [Pack] { loaded.packs }
    public static var index: Index { loaded.index }
    /// Every built-in route, in the index's order.
    public static var designs: [RouteDesign] { loaded.packs.flatMap(\.designs) }

    public static func pack(_ name: String) -> Pack? { loaded.packs.first { $0.name == name } }
    /// The pack a route is on: the folder its `dataFile` names.
    public static func pack(of design: RouteDesign) -> Pack? { design.dataFile.flatMap(pack) }

    // MARK: Where they are

    private static let chosen = LockedBox<URL?>(nil)

    /// Reads the packs from this folder (the one holding maps.json) rather than finding them: for a host whose resources
    /// are somewhere of its own. Call it before anything asks for a map.
    public static func use(folder: URL) { chosen.withLock { $0 = folder } }

    /// The folder holding maps.json: the one given to `use(folder:)`, `BIKAR_MAPS`, the app's own `Maps` folder, or (in
    /// a build made from a checkout: tools, tests) the checkout's `Content/Maps`.
    public static func locate() -> URL? {
        let fm = FileManager.default
        func ok(_ u: URL?) -> URL? { u.flatMap { fm.fileExists(atPath: $0.appendingPathComponent(indexEntry).path) ? $0 : nil } }
        if let u = ok(chosen.withLock { $0 }) { return u }
        if let env = ProcessInfo.processInfo.environment["BIKAR_MAPS"], let u = ok(URL(fileURLWithPath: env)) { return u }
        for b in [Bundle.main] + Bundle.allBundles {
            if let u = ok(b.resourceURL?.appendingPathComponent("Maps")) { return u }
        }
        var starts = [URL(fileURLWithPath: fm.currentDirectoryPath), URL(fileURLWithPath: CommandLine.arguments.first ?? "/").deletingLastPathComponent()]
        #if DEBUG
        // A build from a checkout (the CLI, `swift test`): this file is in it.
        starts.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent())
        #endif
        for start in starts {
            var dir = start.standardizedFileURL
            for _ in 0..<12 {
                if let u = ok(dir.appendingPathComponent("Content/Maps")) { return u }
                let up = dir.deletingLastPathComponent()
                if up == dir { break }
                dir = up
            }
        }
        return nil
    }

    private struct Loaded: Sendable {
        var index: Index
        var packs: [Pack]
    }

    private static let loaded: Loaded = {
        guard let folder = locate() else {
            fatalError("Bikar's own maps (Maps/maps.json) aren't in this build: bundle Content/Maps, run inside the checkout, or set BIKAR_MAPS")
        }
        do {
            let (index, packs) = try read(folder: folder)
            return Loaded(index: index, packs: packs)
        } catch {
            fatalError("Bikar's own maps in \(folder.path) don't read: \(error)")
        }
    }()

    // MARK: Reading

    /// The index and every pack it lists, from the folder holding maps.json. Throws on the first thing that doesn't read.
    public static func read(folder: URL) throws -> (Index, [Pack]) {
        let index = try readIndex(Data(contentsOf: folder.appendingPathComponent(indexEntry)))
        var packs: [Pack] = []
        for name in index.packs {
            let dir = folder.appendingPathComponent(name, isDirectory: true)
            var warnings: [MapIssue] = []
            let file = try MapFile(data: Data(contentsOf: dir.appendingPathComponent(MapWad.mapEntry)), warnings: &warnings)
            packs.append(Pack(name: name, folder: dir, file: file, designs: file.rideDesigns(.builtIn(pack: name))))
        }
        // Each route's id and network number once, across every pack.
        var ids = Set<String>(), numbers = Set<Int>()
        for d in packs.flatMap(\.designs) {
            guard ids.insert(d.id).inserted else { throw MapDecodeError(path: "maps.json", message: "the route \(d.id) is in two packs") }
            guard d.index > 0, numbers.insert(d.index).inserted else {
                throw MapDecodeError(path: "maps.json", message: "the route \(d.id) has no network number of its own (index \(d.index))")
            }
        }
        return (index, packs)
    }

    /// maps.json: `{"format": 1, "packs": [names], "calendar": {"home": [route ids], "tour": [route ids]}, "worlds": [{"id",
    /// "name", "blurb", "symbol", "packs": [names], "auto", "thumbnail"}]}`.
    public static func readIndex(_ data: Data) throws -> Index {
        var o = try JSONFields(JSONValue.parse(data), "")
        let f = try o.integer("format")
        guard f == format else { throw MapDecodeError(path: "format", message: "maps.json is format \(format); this one says \(f)") }
        var index = Index(packs: try o.strings("packs"))
        guard !index.packs.isEmpty, index.packs.allSatisfy(MapWad.isName) else {
            throw MapDecodeError(path: "packs", message: "expected the packs' folder names (a–z, 0–9, - and _)")
        }
        if let c = o.value("calendar") {
            var cal = try JSONFields(c, "calendar")
            index.calendarHome = try cal.strings("home")
            index.calendarTour = try cal.strings("tour")
        }
        index.worlds = try o.optList("worlds") { v, p in
            var w = try JSONFields(v, p)
            let world = World(id: try w.string("id"), name: try w.string("name"), blurb: try w.string("blurb"), symbol: try w.string("symbol"),
                              packs: try w.strings("packs"), auto: try w.bool("auto", default: false),
                              thumbnail: try w.optString("thumbnail") ?? "first")
            guard MapWad.isName(world.id) else { throw MapDecodeError(path: w.at("id"), message: "a–z, 0–9, - and _") }
            if let problem = MapText.problem(world.name, .title) { throw MapDecodeError(path: w.at("name"), message: problem) }
            if let problem = MapText.problem(world.blurb, .blurb) { throw MapDecodeError(path: w.at("blurb"), message: problem) }
            guard ChartBook.isSymbol(world.symbol) else { throw MapDecodeError(path: w.at("symbol"), message: "an SF Symbol's name") }
            guard !world.packs.isEmpty, world.packs.allSatisfy(index.packs.contains) else {
                throw MapDecodeError(path: w.at("packs"), message: "one or more of the packs this index lists")
            }
            guard ["first", "all"].contains(world.thumbnail) else { throw MapDecodeError(path: w.at("thumbnail"), message: "first or all") }
            if let extra = w.unknownKeys().first {
                throw MapDecodeError(path: w.at(extra), message: "isn't a field of a world (id, name, blurb, symbol, packs, auto, thumbnail)")
            }
            return world
        }
        guard Set(index.worlds.map(\.id)).count == index.worlds.count else { throw MapDecodeError(path: "worlds", message: "each world's id once") }
        if let extra = o.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of maps.json (format, packs, calendar, worlds)") }
        return index
    }

    /// The world a route is in on the map screen: the first whose packs hold its pack.
    public static func world(of design: RouteDesign) -> World? {
        guard let pack = design.dataFile else { return nil }
        return index.worlds.first { $0.packs.contains(pack) }
    }
}
