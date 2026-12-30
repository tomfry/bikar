import Foundation
#if canImport(simd)
import simd
#endif

/// One model in a library's folder, as `bikar map models` lists it: what a map maker needs to place it by name
/// (`"model": "base:<name>"`, AGENTS.md): its versions' triangles, the tint materials a copy can be coloured by, its
/// named parts (the ones the game moves among them), its size, and its name and kind from the folder's catalogue
/// (`catalog.json`, the Blender-made models') where it's there.
public struct ModelListing: Sendable, Equatable {
    /// The name it's placed by.
    public var name: String
    /// What the catalogue calls it, and its kind (`people`, `vehicles`…).
    public var title: String?
    public var category: String?
    /// Triangles by version (near, far, mid, distant), for the versions the folder has.
    public var triangles: [MapWad.ModelLevel: Int] = [:]
    /// Tint materials (`ModelMaterials.isTint`: `paint`, `clothes`, `paint-sail`…), sorted.
    public var tints: [String] = []
    /// Named parts, sorted, each once, with how many there are (a wind farm's three `rotor`s).
    public var parts: [(name: String, count: Int)] = []
    /// Its extent, metres: across (x), up (y), front to back (z).
    public var size: SIMD3<Float> = .zero
    /// Why a version of it doesn't read, if one doesn't.
    public var problem: String?

    public static func == (a: ModelListing, b: ModelListing) -> Bool {
        a.name == b.name && a.title == b.title && a.category == b.category && a.triangles == b.triangles && a.tints == b.tints
            && a.parts.map(\.name) == b.parts.map(\.name) && a.parts.map(\.count) == b.parts.map(\.count) && a.size == b.size
            && a.problem == b.problem
    }

    /// Every model in `folder` (its `<name>.obj` files and their `.far`, `.mid` and `.distant` versions, in whichever
    /// of its folders they sit: `ModelFolder`), each read through the bounded OBJ reader as a map's models are, sorted
    /// by name.
    public static func list(folder: URL) throws -> [ModelListing] {
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path])
        }
        let tree = ModelFolder(folder)
        let files = tree.files.keys.filter { $0.hasSuffix(".obj") }.sorted()
        var catalogue: [String: (title: String, category: String)] = [:]
        if let d = try? Data(contentsOf: folder.appendingPathComponent("catalog.json")),
           let rows = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            for r in rows {
                if let id = r["id"] as? String, let title = r["name"] as? String { catalogue[id] = (title, r["category"] as? String ?? "") }
            }
        }
        var byName: [String: ModelListing] = [:]
        for file in files {
            guard case .model(let name, let level)? = MapWad.kind(of: "models/" + file) else { continue }
            var m = byName[name] ?? ModelListing(name: name, title: catalogue[name]?.title, category: catalogue[name]?.category)
            do {
                let obj = try OBJModel.read(Data(contentsOf: tree.files[file]!), limits: level == .near || level == .hi ? .model : .far)
                m.triangles[level] = obj.triangles
                if level == .near {
                    m.tints = obj.materials.filter(ModelMaterials.isTint).sorted()
                    var counts: [String: Int] = [:]
                    for p in obj.parts { if let n = p.name { counts[n, default: 0] += 1 } }
                    m.parts = counts.keys.sorted().map { ($0, counts[$0]!) }
                    let b = obj.bounds
                    m.size = b.hi - b.lo
                }
            } catch {
                m.problem = "\(file): \(error)"
            }
            if tree.twice.contains(file) { m.problem = "\(file) is in more than one folder" }
            byName[name] = m
        }
        return byName.keys.sorted().map { byName[$0]! }
    }

    /// One line of the listing: `base:tractor  1,204 / 120 triangles · 2.1 × 2.6 × 4.3 m · tints paint · parts …`.
    public func line(library: String) -> String {
        let levels = MapWad.ModelLevel.allCases.filter { triangles[$0] != nil }
        let tris = levels.map { (level: MapWad.ModelLevel) -> String in
            let n = triangles[level]!.formatted()
            return level == .near ? n : "\(n) \(level.rawValue.dropFirst())"
        }.joined(separator: " / ")
        var bits = ["\(tris) triangles", String(format: "%.1f × %.1f × %.1f m", size.x, size.y, size.z)]
        if !tints.isEmpty { bits.append("tints " + tints.joined(separator: ", ")) }
        if !parts.isEmpty { bits.append("parts " + parts.map { $0.count > 1 ? "\($0.name) ×\($0.count)" : $0.name }.joined(separator: ", ")) }
        if let title { bits.append("“\(title)”" + (category.map { $0.isEmpty ? "" : " (\($0))" } ?? "")) }
        if let problem { bits.append("doesn't read: \(problem)") }
        return "\(library):\(name)  " + bits.joined(separator: " · ")
    }
}

/// A folder of models and the folders under it, its files found by name. The base's models (`BaseFolder`:
/// Content/Base/models) sit in folders by kind (`trees-and-plants/pine.obj`, `people/man.mid.obj`,
/// `scenes/scene-well.obj`), with `catalog.json` at the top; a map's `models/` is flat. A model is named the same wherever
/// its folder is (`base:pine`), so each file name is in the tree once. Listed once when made: a snapshot.
public struct ModelFolder: Sendable {
    public let root: URL
    /// Every file under `root` by its name (`pine.far.obj`), hidden ones left out; where a name is in two folders, the
    /// first by path.
    public let files: [String: URL]
    /// Names in more than one folder: a mistake (`bikar map models` reports it, and the tests).
    public let twice: Set<String>

    public init(_ root: URL) {
        self.root = root
        var found: [(path: String, url: URL)] = []
        if let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                found.append((url.path, url))
            }
        }
        var files: [String: URL] = [:], twice = Set<String>()
        for f in found.sorted(by: { $0.path < $1.path }) {
            let name = f.url.lastPathComponent
            if files[name] == nil { files[name] = f.url } else { twice.insert(name) }
        }
        self.files = files
        self.twice = twice
    }

    /// The folder a model's files are in (its full version's, OBJ or USDZ), if it has any here.
    public func folder(of model: String) -> URL? {
        (files[model + ".obj"] ?? files[model + ".usdz"])?.deletingLastPathComponent()
    }

    /// Where a file of `model` goes (`pine.far.obj`): beside the model's other files, or in the folder `kind` under the
    /// root (the root itself for no kind) if it has none yet. The caller makes the folder.
    public func place(_ file: String, model: String, kind: String) -> URL {
        (folder(of: model) ?? (kind.isEmpty ? root : root.appendingPathComponent(kind, isDirectory: true))).appendingPathComponent(file)
    }
}
