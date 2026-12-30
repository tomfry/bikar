import Foundation
import BikarCore

/// A model in Bikar Models' list, as the catalogs describe it: Content/Base/models/catalog.json for the
/// models built in Blender (Tools/models; their files in Models' folders by kind), Tools/ModelViewer/Generated/
/// catalog.json for the ones the app builds in code and exports for looking at here.
struct Entry: Identifiable, Hashable, Decodable {
    let id: String
    let name: String
    /// riders, people, animals, vehicles, boats, buildings, monuments, bridges, trees, props (or other).
    let category: String
    /// The maps it appears on, by MapLibrary id, "*" for every map; none if it isn't on any map yet.
    let maps: [String]
    /// Its file's name without ".usdz"; each level of detail adds its suffix to it.
    let file: String
    /// Its levels of detail by suffix: "-hi" Ultra's (the newest chips' most detailed: `.hi.obj`, a rider's
    /// `-hi.usdz`), "" near, "-far" for the pack, "-distant".
    var lods: [String]
    /// "authored" (built in Blender), "generated" (built by the app's code) or "yours" (in Your Models, the folder
    /// Bikar Maps reads too: `YourModels`).
    let source: String
    let triangles: [Int]?
    /// The Blender script that builds it (Tools/models/<script>.py), if not the file's own name.
    let script: String?
    /// The folder its files are in (set when the catalog is read).
    var folder = URL(fileURLWithPath: "/")

    enum CodingKeys: String, CodingKey { case id, name, category, maps, file, lods, source, triangles, script }

    /// A rider comes in moving parts and pedals.
    var isRider: Bool { id.hasPrefix("rider") }
    var isAuthored: Bool { source == "authored" }
    /// In Your Models (~/Documents/Bikar Models), as OBJ files: yours to change.
    var isYours: Bool { source == "yours" }

    func url(_ lod: String) -> URL { folder.appendingPathComponent(file + lod + ".usdz") }

    /// Whether it appears in `world` (nil: anywhere at all, or nowhere yet).
    func appears(in world: World?) -> Bool {
        guard let world, !isYours else { return true }
        return maps.contains("*") || maps.contains { World.of($0) == world }
    }

    /// Where it appears, for the info line: "in" the worlds' names ("in Velora and London").
    var mapsText: String {
        if isYours { return "in Your Models" }
        if maps.isEmpty { return "not on any map yet" }
        let worlds = World.all.filter { appears(in: $0) }
        return "in " + worlds.map(\.name).joined(separator: " and ")
    }

    static func lodName(_ lod: String) -> String {
        switch lod {
        case "-hi": "Ultra"
        case "": "Near"
        case "-far": "Far"
        case "-mid": "Mid"
        case "-distant": "Distant"
        default: String(lod.dropFirst()).capitalized
        }
    }
}

enum Catalog {
    /// The list's sections, in order; anything else goes under its own name after them.
    static let categories = [yours, "riders", "people", "animals", "vehicles", "boats", "buildings", "monuments", "bridges", "trees", "props"]
    private static let suffixes = ["-distant", "-far", "-hi"]
    /// Your Models' section.
    static let yours = "your models"

    /// The models in Your Models (`YourModels`): OBJ files, each with the versions it has, in a section of their own at
    /// the top of the list.
    static func yours(_ folder: URL) -> [Entry] {
        let models = YourModels.models(in: folder)
        let files = ModelFolder(models).files
        return YourModels.list(models).map { name in
            let lods = [("-hi", ".hi"), ("", ""), ("-far", ".far"), ("-mid", ".mid"), ("-distant", ".distant")]
                .filter { files[name + $0.1 + ".obj"] != nil }.map(\.0)
            return Entry(id: "yours:" + name, name: name, category: yours, maps: [], file: name, lods: lods, source: "yours",
                         triangles: nil, script: nil, folder: models)
        }
    }

    /// One folder's catalog.json, each entry pointed at the folder its files are in: the folder, or the one under it
    /// they sit in (the base's models are in folders by kind, `ModelFolder`).
    static func read(_ folder: URL, _ tree: ModelFolder? = nil) -> [Entry] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("catalog.json")),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        let tree = tree ?? ModelFolder(folder)
        return entries.map { var e = $0; e.folder = tree.files[e.file + ".usdz"]?.deletingLastPathComponent() ?? folder; return e }
    }

    /// Every model: both catalogs, then any file in either folder (or the folders under it) that neither lists (under
    /// "other"), so a new model shows up before anyone has catalogued it.
    static func entries(authored: URL, generated: URL?) -> [Entry] {
        var out: [Entry] = []
        var ids = Set<String>()
        let folders = [authored] + (generated.map { [$0] } ?? [])
        let trees = folders.map { ModelFolder($0) }
        var covered: [Set<String>] = []
        for (folder, tree) in zip(folders, trees) {
            let listed = read(folder, tree)
            covered.append(Set(listed.flatMap { e in e.lods.map { e.file + $0 } }))
            for e in listed where ids.insert(e.id).inserted { out.append(e) }
        }
        for (i, (folder, tree)) in zip(folders, trees).enumerated() {
            let usdz = tree.files.filter { $0.key.hasSuffix(".usdz") }
            let files = usdz.keys.map { String($0.dropLast(5)) }.filter { !covered[i].contains($0) }
            var bases: [String: [String]] = [:]
            for f in files {
                let suffix = suffixes.first { f.hasSuffix($0) && files.contains(String(f.dropLast($0.count))) } ?? ""
                bases[String(f.dropLast(suffix.count)), default: []].append(suffix)
            }
            for (base, found) in bases.sorted(by: { $0.key < $1.key }) where ids.insert(base).inserted {
                let lods = ["-hi", "", "-far", "-distant"].filter(found.contains)
                let dir = usdz[base + (lods.first ?? "") + ".usdz"]?.deletingLastPathComponent() ?? folder
                out.append(Entry(id: base, name: base, category: "other", maps: [], file: base, lods: lods,
                                 source: folder == authored ? "authored" : "generated", triangles: nil, script: nil, folder: dir))
            }
        }
        return out
    }

    /// `entries` in the list's sections, by category.
    static func sections(_ entries: [Entry]) -> [(category: String, entries: [Entry])] {
        let found = Set(entries.map(\.category))
        let order = categories.filter(found.contains) + found.subtracting(categories).sorted()
        return order.map { c in (c, entries.filter { $0.category == c }) }
    }
}

/// Bikar's worlds, for the filter and the info line: the map screen's worlds as the packs' index (Maps/maps.json)
/// groups the maps, each with its packs' route ids. Read from the checkout's packs (none if they can't be found).
struct World: Hashable, Identifiable {
    let name: String
    let maps: Set<String>

    var id: String { name }

    static let all: [World] = {
        guard let folder = BuiltInPacks.locate(), let read = try? BuiltInPacks.read(folder: folder) else { return [] }
        let (index, packs) = read
        return index.worlds.map { w in
            World(name: w.name, maps: Set(packs.filter { w.packs.contains($0.name) }.flatMap { $0.designs.map(\.id) }))
        }
    }()

    /// The world a map (a route id) is in; an id no pack has counts as the first world's.
    static func of(_ map: String) -> World? { all.first { $0.maps.contains(map) } ?? all.first }
}
