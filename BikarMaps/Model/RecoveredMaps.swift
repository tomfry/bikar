import Foundation
import BikarCore

/// Maps kept whole because they couldn't be saved where they belong (the folder's gone, the disk's full, there's no
/// permission) when the app quit or the map was closed for good: a folder each, in Application Support, named by the map
/// and the time. The window offers them when the app next opens.
struct RecoveredMaps: Sendable {
    let root: URL

    static let standard = RecoveredMaps(root: (TestHost.running ? TestHost.folder
        : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support"))
        .appendingPathComponent("Recovered Maps", isDirectory: true))

    /// A map kept, as the window lists it.
    struct Item: Identifiable, Equatable, Sendable {
        var folder: URL
        var name: String
        var date: Date
        /// The folder it couldn't be saved in, and why.
        var from: String?
        var why: String?
        var id: String { folder.path }
    }

    /// What's written beside the map about it, in `tools/` (never part of the map).
    private struct About: Codable {
        var name: String
        var date: Date
        var from: String
        var why: String
    }
    private static let about = MapWad.makersFolder + "/recovered.json"

    /// Writes a whole map into a folder of its own, and returns it. It takes its name only once every file is written, so
    /// half a map is never taken for one. Throws, leaving nothing, if it can't.
    func keep(_ files: [String: Data], name: String, from: URL, why: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let part = root.appendingPathComponent(".unfinished-\(UUID().uuidString)", isDirectory: true)
        do {
            try MapProject.write(files, to: part)
            let now = Date()
            let note = part.appendingPathComponent(Self.about)
            try fm.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(About(name: name, date: now, from: from.path, why: why)).write(to: note, options: .atomic)
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let plain = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            let stem = "\(plain.isEmpty ? "Map" : plain) \(f.string(from: now))"
            var url = root.appendingPathComponent(stem, isDirectory: true)
            var n = 2
            while fm.fileExists(atPath: url.path) { url = root.appendingPathComponent("\(stem) \(n)", isDirectory: true); n += 1 }
            try fm.moveItem(at: part, to: url)
            return url
        } catch {
            try? fm.removeItem(at: part)
            throw error
        }
    }

    /// The maps kept, newest first.
    func list() -> [Item] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? [])
            .filter(Library.isFolder)
            .map { folder in
                let a = (try? Data(contentsOf: folder.appendingPathComponent(Self.about))).flatMap { try? JSONDecoder().decode(About.self, from: $0) }
                let made = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                return Item(folder: folder, name: a?.name ?? folder.lastPathComponent, date: a?.date ?? made ?? .distantPast, from: a?.from, why: a?.why)
            }
            .sorted { $0.date > $1.date }
    }

    /// Moves a kept map to `folder` (which mustn't exist), as an ordinary map's folder.
    func take(_ item: Item, to folder: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: item.folder.appendingPathComponent(MapWad.mapEntry).path) else {
            throw MapWadError("it has no \(MapWad.mapEntry), so it can't be opened as a map. Show in Finder has its files")
        }
        try fm.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: item.folder, to: folder)
        try? fm.removeItem(at: folder.appendingPathComponent(Self.about))
        let tools = folder.appendingPathComponent(MapWad.makersFolder)
        if (try? fm.contentsOfDirectory(atPath: tools.path))?.isEmpty == true { try? fm.removeItem(at: tools) }
    }

    func discard(_ folder: URL) throws {
        try FileManager.default.removeItem(at: folder)
    }
}
