import Foundation
import BikarCore

/// What `bikar hide` was asked to add to the maintainers' hide list: a rider (by key) or a map (by ID).
struct HideRequest {
    static let usage = "usage: bikar hide --key <64 hex chars> [--name <name>] [--bar] [--note <text>]\n       bikar hide --map <a map's ID: 64 hex chars>"

    var entry: HideList.Entry?
    var map: String?

    /// Reads the command's options. Throws, with nothing signed, on anything it doesn't take.
    init(_ args: [String]) throws {
        let o: Options
        do { o = try Options(args, values: ["--key", "--map", "--name", "--note"], flags: ["--bar"]) } catch { throw ToolFailure("\(error)\n\(Self.usage)") }
        // Keys and map IDs are compared as lower-case hex everywhere (`Data.hex`), so upper case would hide nothing.
        let key = o["--key"]?.lowercased()
        map = o["--map"]?.lowercased()
        guard key != nil || map != nil else { throw ToolFailure(Self.usage) }
        if let key, Data(hex: key)?.count != 32 { throw ToolFailure(Self.usage) }
        if let map, !CustomMapNet.isMapID(map) {
            throw ToolFailure("\"\(map)\" isn't a map's ID (64 hex digits: `bikar map hash` prints it).\n\(Self.usage)")
        }
        if key == nil, o["--name"] != nil || o["--note"] != nil || o.has("--bar") {
            throw ToolFailure("--name, --note and --bar are for a rider's --key.\n\(Self.usage)")
        }
        entry = key.map { HideList.Entry(key: $0, nameHash: o["--name"].map(ModerationBook.nameHash), action: o.has("--bar") ? .bar : .hideName, note: o["--note"]) }
    }

    /// Adds it to the list in `file` (a new list if there's none) and signs the next version. Returns the list and its size.
    func add(to file: URL, by maintainer: Identity) throws -> (list: HideList, bytes: Int) {
        let held = (try? Data(contentsOf: file)).flatMap(Self.read)
        // A list that's there but won't read stops here: starting a fresh one would go back to v1, and every app holding the
        // newer list would ignore it (and its entries would be lost).
        if held == nil, FileManager.default.fileExists(atPath: file.path) {
            throw ToolFailure("\(file.path) can't be read as a hide list. Fix it or move it aside first: a fresh list would start again at v1.")
        }
        // The next version, signed: the entries as every version checks them, the maps (2.3) with a signature of their own.
        let list = (held ?? HideList(version: 0, issued: 0, entries: [], signature: "", maintainer: maintainer.publicKey.hex))
            .next(adding: entry, maps: map.map { [$0] } ?? [], by: maintainer)
        // Your own copy keeps your notes; what's sent (its size is what counts) leaves them out.
        let keep = JSONEncoder()
        keep.outputFormatting = [.sortedKeys]
        try keep.encode(list).write(to: file, options: .atomic)
        return (list, JSONWire.encode(list).count)
    }

    /// The list as kept on this Mac, its notes with it.
    static func read(_ data: Data) -> HideList? { try? JSONDecoder().decode(HideList.self, from: data) }
}
