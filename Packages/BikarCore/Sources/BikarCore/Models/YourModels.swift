import Foundation

/// Your Models: the folder Bikar Models and Bikar Maps share, `~/Documents/Bikar Models`. It's laid out as a map's
/// folder is (`models/<name>.obj` with its lighter versions, `materials.json`, `textures/`), so a model in it is ready
/// to go into any map as it stands.
///
/// The way round: in Bikar Models, **Copy to Your Models** makes one of Bikar's models yours to change (in Blender, or
/// its materials in the material panel); in Bikar Maps, Look's **Your Models** puts it in a map (**Copy into This Map**),
/// and a map's own model goes the other way with **Add to Your Models**, for the next map. The map then carries its copy,
/// as every map carries its own models, and goes to riders as any map does (a `.bikarwad`, or the gallery).
public enum YourModels {
    /// The folder's name, in Documents.
    public static let name = "Bikar Models"
    /// What Bikar Models' material panel calls it as a library of models (beside `base` and the built-in packs).
    public static let library = "your-models"

    /// ~/Documents/Bikar Models, in the real home folder (a sandboxed app's own home is its container; Bikar Maps'
    /// entitlements let it in here).
    public static var folder: URL {
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Documents/" + name, isDirectory: true)
    }

    /// Its models' folder, its materials.json and its textures' folder, in `folder`.
    public static func models(in folder: URL) -> URL { folder.appendingPathComponent("models", isDirectory: true) }
    public static func materials(in folder: URL) -> URL { folder.appendingPathComponent("materials.json") }
    public static func textures(in folder: URL) -> URL { folder.appendingPathComponent("textures", isDirectory: true) }

    /// The models in a folder of models (their full versions' names: not the lighter versions, `.hi` or the bakes for
    /// routes), sorted.
    public static func list(_ models: URL) -> [String] {
        ModelFolder(models).files.keys.compactMap(ModelCopy.plainName).sorted()
    }

    /// Writes a copy's files into a folder on disk (path → bytes; nil removes the file), making the folders it needs.
    public static func write(_ files: [String: Data?], to folder: URL) throws {
        let fm = FileManager.default
        for (path, data) in files.sorted(by: { $0.key < $1.key }) {
            let url = folder.appendingPathComponent(path)
            if let data {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            } else if fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
        }
    }
}

/// A model copied from one folder of models into another (Bikar's own, a map's, Your Models), with everything it needs
/// to look the same there: every version of it (`.far`, `.mid`, `.distant`, `.hi`), the materials its faces name, and
/// the textures those materials use (Bikar's own, `base:`, are named, not copied: every map can use them).
///
/// A material is copied as it's written, every field of it (a projected picture's tile, grain and normal map too). One
/// of the model's own (`<model>/<material>`) comes across as the copy's own. A shared one (`stone`) comes across shared
/// if the other folder hasn't got it; if it has, and its is different, the copy gets the source's as its own
/// (`<name>/stone`), so the copy keeps its look and the folder's other models keep theirs. A texture whose name the other
/// folder already uses for a different picture comes across under a new name.
public enum ModelCopy {
    /// A folder of models laid out as a map's is (`models/`, `materials.json`, `textures/`), read through `file`.
    public struct Folder: Sendable {
        /// A file by its path in the folder (`models/pine.far.obj`, `materials.json`, `textures/bark.png`), if it's there.
        public var file: @Sendable (String) -> Data?
        /// Its models (their full versions' names).
        public var models: Set<String>

        public init(models: Set<String>, file: @escaping @Sendable (String) -> Data?) {
            self.models = models
            self.file = file
        }

        /// A folder on disk: a map's, Your Models, or Bikar's own (`BaseFolder`), whose models are in folders by kind
        /// under `models/` (found by name, `ModelFolder`). Its files are read when they're asked for.
        public static func disk(_ root: URL) -> Folder {
            let tree = ModelFolder(root.appendingPathComponent("models", isDirectory: true))
            return Folder(models: Set(tree.files.keys.compactMap(ModelCopy.plainName))) { path in
                let url = path.hasPrefix("models/") ? tree.files[String(path.dropFirst("models/".count))] : root.appendingPathComponent(path)
                return url.flatMap { try? Data(contentsOf: $0) }
            }
        }

        /// A map's working files (path → bytes), as Bikar Maps holds them.
        public static func files(_ files: [String: Data]) -> Folder {
            let models = Set(files.keys.compactMap { $0.hasPrefix("models/") ? ModelCopy.plainName(String($0.dropFirst("models/".count))) : nil })
            return Folder(models: models) { files[$0] }
        }
    }

    /// What to write into the other folder: the name the model has there, and its files (path → bytes; nil removes one).
    public struct Plan: Sendable, Equatable {
        public var name: String
        public var files: [String: Data?]
    }

    /// The folder copied into has a materials.json that doesn't read (a stray comma, a key twice, something other than
    /// materials in it): adding to it would lose what's there, so nothing is copied.
    public struct UnreadableMaterials: Error, Equatable, CustomStringConvertible, LocalizedError, Sendable {
        public var why: String
        public var description: String { "materials.json doesn't read (\(why)), and adding to it would lose what's in it" }
        public var errorDescription: String? { description }
    }

    /// The model's full version's name from a file in a folder of models (`pine.obj` → `pine`), or nil for anything
    /// else (its lighter versions, `.hi`, a bake for a route, a USDZ).
    public static func plainName(_ file: String) -> String? {
        guard file.hasSuffix(".obj") else { return nil }
        let name = String(file.dropLast(4))
        guard !name.isEmpty, !name.contains("."), !name.contains("--") else { return nil }
        return name
    }

    /// A name not in `taken`: `name`, or `name-2`, `name-3`… (kept within a map's 64 characters).
    public static func unique(_ name: String, taken: Set<String>) -> String {
        if !taken.contains(name) { return name }
        var i = 2
        while taken.contains("\(String(name.prefix(60)))-\(i)") { i += 1 }
        return "\(String(name.prefix(60)))-\(i)"
    }

    /// Copies `model` from `source` into `target`, as `name` (the model's own name if nil). Unless `replace`, a name
    /// the target already has gets a number (`pine-2`). With `replace` it takes the place of the target's model of that
    /// name: its versions the source hasn't got are removed, and its own materials (`<name>/…`) are the source's.
    /// Nil if the source hasn't got the model. Throws `UnreadableMaterials` if the target's materials.json doesn't read.
    public static func plan(_ model: String, from source: Folder, into target: Folder, as name: String? = nil, replace: Bool = false) throws -> Plan? {
        guard source.file("models/" + model + ".obj") != nil else { return nil }
        let wanted = name ?? model
        let name = replace ? wanted : unique(wanted, taken: target.models)
        var out: [String: Data?] = [:]
        var used = Set<String>()
        for level in MapWad.ModelLevel.allCases {
            let to = "models/" + name + level.rawValue + ".obj"
            if let data = source.file("models/" + model + level.rawValue + ".obj") {
                out[to] = data
                used.formUnion(usemtl(data))
            } else if replace, target.file(to) != nil {
                out[to] = .some(nil)
            }
        }

        let sourceMaterials = materialsObject(source.file("materials.json"))
        let targetRoot = try rootToAddTo(target.file("materials.json"))
        var materials: [String: JSONValue] = [:]
        if case .object(let m)? = targetRoot["materials"] { materials = m }
        let before = materials
        if replace { for key in materials.keys where key.hasPrefix(name + "/") { materials[key] = nil } }

        /// A texture in the target for a source texture's name: its own name if the target hasn't got one by that name
        /// or has the same picture; otherwise a new one. Copies it across when it isn't there.
        func texture(_ file: String) -> String {
            guard !file.hasPrefix(ModelMaterials.basePrefix), let picture = source.file("textures/" + file) else { return file }
            func have(_ f: String) -> Data? { out["textures/" + f].flatMap { $0 } ?? target.file("textures/" + f) }
            var f = file
            let stem = (file as NSString).deletingPathExtension, ext = (file as NSString).pathExtension
            var i = 2
            while let there = have(f), there != picture { f = "\(stem)-\(i).\(ext)"; i += 1 }
            if have(f) == nil { out["textures/" + f] = picture }
            return f
        }
        /// A material with its textures named as they are in the target.
        func carried(_ m: JSONValue) -> JSONValue {
            guard case .object(var o) = m else { return m }
            for field in ["texture", "normal"] { if case .string(let f)? = o[field] { o[field] = .string(texture(f)) } }
            return .object(o)
        }

        for m in used.sorted() {
            if let own = sourceMaterials[model + "/" + m] {
                materials[name + "/" + m] = carried(own)
            } else if let shared = sourceMaterials[m] {
                let copy = carried(shared)
                if materials[m] == nil { materials[m] = copy } else if materials[m] != copy { materials[name + "/" + m] = copy }
            }
        }
        if materials != before {
            var root = targetRoot
            root["materials"] = .object(materials)
            out["materials.json"] = JSONValue.object(root).prettyData
        }
        return Plan(name: name, files: out)
    }

    /// All of a materials.json that's to be added to (empty if there isn't one, or there's nothing in it).
    private static func rootToAddTo(_ data: Data?) throws -> [String: JSONValue] {
        guard let data, !data.isEmpty else { return [:] }
        let value: JSONValue
        do { value = try JSONValue.parse(data) } catch { throw UnreadableMaterials(why: "\(error)") }
        guard case .object(let root) = value else { throw UnreadableMaterials(why: "it isn't an object") }
        switch root["materials"] {
        case nil, .object?: return root
        default: throw UnreadableMaterials(why: "its materials aren't an object")
        }
    }

    /// The `materials` object of a materials.json (empty if it isn't there or doesn't read).
    static func materialsObject(_ data: Data?) -> [String: JSONValue] {
        guard let data, case .object(let root)? = try? JSONValue.parse(data), case .object(let m)? = root["materials"] else { return [:] }
        return m
    }

    /// The material names an OBJ file's `usemtl` lines give.
    public static func usemtl(_ data: Data) -> Set<String> {
        var out = Set<String>()
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let t = line.drop { $0 == " " || $0 == "\t" }
            guard t.hasPrefix("usemtl ") || t.hasPrefix("usemtl\t") else { continue }
            var name = t.dropFirst(7)
            if let hash = name.firstIndex(of: "#") { name = name[..<hash] }
            let n = name.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty { out.insert(n) }
        }
        return out
    }
}
