import Foundation
import Observation
import BikarCore

/// What the sidebar lists: the maps you're making (folders in ~/Documents/Bikar Maps), Bikar's own maps, the example
/// maps that come with Bikar, and the files and folders you've opened (riders' maps to test). It renames, duplicates
/// and moves your maps to the Trash (with undo), remembers what you've opened across launches, and which maps you
/// opened last.
@MainActor @Observable
final class Library {
    struct Entry: Identifiable, Hashable {
        enum Kind: Hashable { case mine, builtIn, example, opened }
        let kind: Kind
        let name: String
        /// A folder (mine), a pack's name (builtIn), or a `.bikarwad` or a map's folder (example, opened).
        let location: String
        var id: String { "\(kind):\(location)" }

        /// Whether edits save straight into it: your maps, and map folders you've opened.
        var isEditable: Bool {
            switch kind {
            case .mine: true
            case .builtIn, .example: false
            case .opened: Library.isFolder(URL(fileURLWithPath: location))
            }
        }
        var url: URL? { kind == .builtIn ? nil : URL(fileURLWithPath: location) }
        var symbol: String {
            switch kind {
            case .mine: "map"
            case .builtIn: "globe.europe.africa"
            case .example: "shippingbox"
            case .opened: isEditable ? "folder" : "doc"
            }
        }
    }

    private(set) var mine: [Entry] = []
    private(set) var builtIn: [Entry] = []
    private(set) var examples: [Entry] = []
    private(set) var opened: [Entry] = []
    /// The maps you opened last, newest first (the welcome screen's Recent Maps).
    private(set) var recent: [Entry] = []

    /// Undo for what's done to the maps themselves (Move to Trash, Duplicate), beside each map's own undo.
    let undo = UndoManager()
    /// When the library last changed something undoable (the Edit menu's Undo goes to whichever changed last).
    private(set) var lastChange: Date?

    /// The maps open in windows, by entry id, so opening one twice shows the same project.
    private var projects: [String: MapProject] = [:]
    /// Told when a map's folder goes to the Trash, so a window showing it closes it.
    @ObservationIgnored var onTrashed: ((Entry) -> Void)?
    /// Told something to say at the foot of the window.
    @ObservationIgnored var says: ((String) -> Void)?
    /// Told when a map closed for good couldn't be saved, and was kept in `recovered`.
    @ObservationIgnored var onRecovered: (() -> Void)?
    /// Where maps that can't be saved are kept.
    let recovered: RecoveredMaps
    /// Opened files' and folders' security-scoped access, kept for as long as the app runs.
    private var accessing: [String: URL] = [:]

    /// ~/Documents/Bikar Maps (the real home, not the sandbox's container: the app's entitlements let it in there).
    /// A test run has one of its own.
    static let folder: URL = TestHost.running ? TestHost.folder.appendingPathComponent("Bikar Maps", isDirectory: true)
        : URL(fileURLWithPath: home).appendingPathComponent("Documents/Bikar Maps", isDirectory: true)

    /// The real home folder (not the sandbox's container).
    static let home: String = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()

    /// Where the app keeps its opened files and recent maps; a test run's go when it ends.
    static let settings: UserDefaults = TestHost.running ? UserDefaults(suiteName: "bikar-maps-test-host")! : .standard

    /// A path as it's shown: under your home folder as `~/…`.
    static func displayPath(_ path: String) -> String {
        path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Where opened files' bookmarks and the recent maps are kept (UserDefaults keys), so a test can use its own.
    private let defaults: UserDefaults
    private let root: URL
    private static let openedKey = "maps.opened.bookmarks"
    private static let recentKey = "maps.recent"

    init(root: URL = Library.folder, defaults: UserDefaults = Library.settings, recovered: RecoveredMaps = .standard) {
        self.root = root
        self.recovered = recovered
        self.defaults = defaults
        restoreOpened()
        reload()
    }

    var all: [Entry] { mine + builtIn + examples + opened }
    func entry(id: String) -> Entry? { all.first { $0.id == id } }

    func reload() {
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        mine = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { fm.fileExists(atPath: $0.appendingPathComponent(MapWad.mapEntry).path) }
            .map { Entry(kind: .mine, name: Self.mapName($0.appendingPathComponent(MapWad.mapEntry)) ?? $0.lastPathComponent, location: $0.path) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        builtIn = BuiltInPacks.index.packs.map { pack in
            let name = BuiltInPacks.index.worlds.first { $0.packs == [pack] }?.name ?? pack.capitalized
            return Entry(kind: .builtIn, name: name, location: pack)
        }
        // The examples are inside the app, so they're listed once.
        if examples.isEmpty { listExamples() }
        // An opened map's name may have changed (an opened folder you edited).
        opened = opened.map { e in
            let u = URL(fileURLWithPath: e.location)
            let n = Self.isFolder(u) ? Self.mapName(u.appendingPathComponent(MapWad.mapEntry)) : nil
            return Entry(kind: .opened, name: n ?? e.name, location: e.location)
        }
        loadRecent()
    }

    private func listExamples() {
        let urls = Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil) ?? []
        examples = urls.map { Entry(kind: .example, name: Self.titled($0), location: $0.path) }.sorted { $0.name < $1.name }
        readNames(of: urls)
    }

    /// Reads map files' own names off the main thread (a file is unzipped whole for it, and some are tens of
    /// megabytes): they're listed by their files' names until then.
    private func readNames(of urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { [weak self] in
            for u in urls {
                guard let n = await Task.detached(priority: .utility, operation: { Self.wadName(u) }).value, let self else { continue }
                func named(_ e: Entry) -> Entry { e.location == u.path ? Entry(kind: e.kind, name: n, location: e.location) : e }
                self.examples = self.examples.map(named).sorted { $0.name < $1.name }
                self.opened = self.opened.map(named)
                self.loadRecent()
            }
        }
    }

    // MARK: Opening

    /// The project for an entry, opened once.
    func project(for entry: Entry) throws -> MapProject {
        if let p = projects[entry.id] { return p }
        let p: MapProject
        switch entry.kind {
        case .mine: p = try .open(folder: URL(fileURLWithPath: entry.location))
        case .builtIn: p = try .open(builtIn: entry.location)
        case .example, .opened:
            let u = URL(fileURLWithPath: entry.location)
            p = Self.isFolder(u) ? try .open(folder: u) : try .open(file: u)
        }
        projects[entry.id] = p
        return p
    }

    /// The project for an entry, read off the main thread (a big map takes a moment), or the one already open.
    func load(_ entry: Entry) async throws -> MapProject {
        if let p = projects[entry.id] { return p }
        let source: MapProject.Source
        switch entry.kind {
        case .mine: source = .folder(URL(fileURLWithPath: entry.location))
        case .builtIn: source = .builtIn(pack: entry.location)
        case .example, .opened:
            let u = URL(fileURLWithPath: entry.location)
            source = Self.isFolder(u) ? .folder(u) : .file(u)
        }
        let p = try await MapProject.load(source)
        // Thrown away while it was being read (Undo of a Duplicate just made).
        if case .folder(let u) = source, !Self.isFolder(u) { throw MapWadError("its folder isn't there any more") }
        if let have = projects[entry.id] { return have }
        projects[entry.id] = p
        return p
    }

    /// The project already open for an entry, if any.
    func openProject(for entry: Entry) -> MapProject? { projects[entry.id] }

    /// Every map open in this run (to save them all before quitting).
    var openProjects: [MapProject] { Array(projects.values) }

    /// A `.bikarwad` or a map's folder from anywhere (Finder, a download, Open…): listed under Opened Files and
    /// remembered across launches. A folder inside the library is just one of yours.
    @discardableResult
    func open(file url: URL) -> Entry {
        let url = url.standardizedFileURL
        if let mineEntry = entry(forFolder: url) { return mineEntry }
        let scoped = url.startAccessingSecurityScopedResource()
        if scoped { accessing[url.path] = url }
        let isFolder = Self.isFolder(url)
        let name = (isFolder ? Self.mapName(url.appendingPathComponent(MapWad.mapEntry)) : Self.wadName(url)) ?? Self.titled(url)
        let e = Entry(kind: .opened, name: name, location: url.path)
        opened.removeAll { $0.location == e.location }
        opened.insert(e, at: 0)
        saveOpened(adding: url)
        return e
    }

    /// Takes an opened file off the list (the file itself stays where it is). Throws, and leaves it, if it has changes
    /// that can't be kept anywhere.
    func removeFromList(_ entry: Entry) throws {
        guard entry.kind == .opened else { return }
        let kept = try projects[entry.id]?.keepSafe(in: recovered)
        opened.removeAll { $0.id == entry.id }
        projects[entry.id] = nil
        if kept != nil { onRecovered?() }
        if let u = accessing.removeValue(forKey: entry.location) { u.stopAccessingSecurityScopedResource() }
        var marks = defaults.array(forKey: Self.openedKey) as? [Data] ?? []
        marks.removeAll { Self.resolve($0)?.path == entry.location }
        defaults.set(marks, forKey: Self.openedKey)
        forgetRecent(entry.id)
    }

    /// The entry for a folder in the library, after `reload()`.
    func entry(forFolder url: URL) -> Entry? {
        let path = url.standardizedFileURL.path
        return mine.first { $0.location == path || URL(fileURLWithPath: $0.location).standardizedFileURL.path == path }
    }

    // MARK: Recent maps

    private struct Recent: Codable { var id: String; var date: Date }

    /// Notes that an entry was opened (the welcome screen lists the last few).
    func noteOpened(_ entry: Entry) {
        var list = recentList()
        list.removeAll { $0.id == entry.id }
        list.insert(Recent(id: entry.id, date: Date()), at: 0)
        saveRecent(Array(list.prefix(12)))
    }

    private func forgetRecent(_ id: String) { saveRecent(recentList().filter { $0.id != id }) }

    private func renameRecent(_ from: String, _ to: String) {
        saveRecent(recentList().map { $0.id == from ? Recent(id: to, date: $0.date) : $0 })
    }

    private func recentList() -> [Recent] {
        guard let d = defaults.data(forKey: Self.recentKey) else { return [] }
        return (try? JSONDecoder().decode([Recent].self, from: d)) ?? []
    }

    private func saveRecent(_ list: [Recent]) {
        defaults.set(try? JSONEncoder().encode(list), forKey: Self.recentKey)
        loadRecent()
    }

    private func loadRecent() {
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        recent = recentList().compactMap { byID[$0.id] }
    }

    // MARK: Changing the library

    /// A new folder in the library for a map called `name` (its id made from the name), not yet written.
    func newFolder(for name: String) -> URL {
        let base = Self.slug(name)
        var url = root.appendingPathComponent(base, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = root.appendingPathComponent("\(base.prefix(36))-\(n)", isDirectory: true)
            n += 1
        }
        return url
    }

    /// Moves a map just made, in a folder of its own somewhere out of the way, into the library as `name`. If its place
    /// was taken meanwhile it goes beside it, with an id to match its folder: nothing already there is touched.
    func takeIn(_ made: URL, name: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        while true {
            let to = newFolder(for: name)
            let map = made.appendingPathComponent(MapWad.mapEntry)
            let id = to.lastPathComponent
            if MapText.isIdentifier(id), case .object(var o) = try JSONValue.parse(Data(contentsOf: map)), o["id"] != .string(id) {
                o["id"] = .string(id)
                try JSONValue.object(o).prettyData.write(to: map, options: .atomic)
            }
            do {
                // Fails, and moves nothing, if something's there.
                try fm.moveItem(at: made, to: to)
                return to
            } catch {
                guard fm.fileExists(atPath: to.path), fm.fileExists(atPath: made.path) else { throw error }
            }
        }
    }

    /// A map id made from a name: lower case, a–z, 0–9 and single hyphens, 2–40 long.
    static func slug(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var s = folded.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        s = String(s.prefix(40))
        while s.hasSuffix("-") { s.removeLast() }
        return s.count >= 2 ? s : "map" + (s.isEmpty ? "" : "-" + s)
    }

    /// Renames one of your maps: its name (map.json's, what riders see) and its folder. Returns the entry it now is.
    @discardableResult
    func rename(_ entry: Entry, to newName: String) throws -> Entry {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = MapText.problem(name, .title) { throw MapWadError("“\(name)” can't be a map's name: \(problem)") }
        guard entry.isEditable else { throw MapWadError("Only your own maps can be renamed: use Edit a Copy first.") }
        let p = try project(for: entry)
        guard let data = p.data(MapWad.mapEntry), case .object(var o) = try JSONValue.parse(data) else {
            throw MapWadError("map.json isn't readable, so the map can't be renamed")
        }
        o["name"] = .string(name)
        p.setJSON(MapWad.mapEntry, .object(o), action: "Rename")
        try p.save()
        guard entry.kind == .mine, let from = p.folder else { reload(); return self.entry(id: entry.id) ?? entry }
        // The folder follows the name, if that's free.
        let to = newFolder(for: name)
        if Self.slug(name) != from.lastPathComponent, to.lastPathComponent.hasPrefix(Self.slug(name)) {
            try p.moveFolder(to: to)
            projects[entry.id] = nil
            let moved = Entry(kind: .mine, name: name, location: to.path)
            projects[moved.id] = p
            renameRecent(entry.id, moved.id)
            reload()
            return self.entry(id: moved.id) ?? moved
        }
        reload()
        return self.entry(id: entry.id) ?? entry
    }

    /// A copy of a map in your library, to change as you like: your maps as "<name> copy" with an id of its own; Bikar's
    /// and riders' maps (Edit a Copy) as they are, so the copy is the same map until you change it.
    @discardableResult
    func duplicate(_ entry: Entry) throws -> Entry {
        let p = try project(for: entry)
        if !p.isReadOnly { try p.save() }
        var files = p.files
        var name = p.name
        if entry.isEditable {
            name = Self.copyName(name)
        }
        let folder = newFolder(for: name)
        if entry.isEditable, case .object(var o)? = p.json(MapWad.mapEntry) {
            o["name"] = .string(name)
            o["id"] = .string(folder.lastPathComponent)
            files[MapWad.mapEntry] = JSONValue.object(o).prettyData
            files[MapWad.signaturesEntry] = nil
        }
        try MapProject.write(files, to: folder)
        // Your own scripts and sources come along.
        if let from = p.folder {
            let tools = from.appendingPathComponent(MapWad.makersFolder)
            if FileManager.default.fileExists(atPath: tools.path) {
                try? FileManager.default.copyItem(at: tools, to: folder.appendingPathComponent(MapWad.makersFolder))
            }
        }
        reload()
        let made = self.entry(forFolder: folder) ?? Entry(kind: .mine, name: name, location: folder.path)
        registerUndo("Duplicate") { lib in lib.undoDuplicate(made, asMade: files) }
        return made
    }

    /// Takes a copy away again, unless it's been worked on since: then it's a map like any other, and it's kept.
    private func undoDuplicate(_ made: Entry, asMade: [String: Data]) {
        let folder = URL(fileURLWithPath: made.location)
        guard Self.isFolder(folder) else { return }
        let p = projects[made.id]
        if let p, p.dirty { p.saveOrPutAside() }
        // Still with changes that aren't saved, or saved with changes.
        guard p?.dirty != true, (try? MapWad.read(folder: folder).files) == asMade else {
            says?("“\(made.name)” has been changed since it was copied, so it's kept.")
            return
        }
        try? moveToTrash(made, undoable: false)
    }

    /// The open read-only map (Bikar's own, an example, an opened file) copied into your library, and edited there from
    /// now on: the same project, so the window stays where it was. Returns its entry.
    @discardableResult
    func makeEditable(_ project: MapProject, from entry: Entry?) throws -> Entry {
        guard project.isReadOnly else { return entry ?? self.entry(forFolder: project.folder!)! }
        let folder = newFolder(for: project.name)
        try project.makeEditable(in: folder)
        if let entry { projects[entry.id] = nil }
        reload()
        let made = self.entry(forFolder: folder) ?? Entry(kind: .mine, name: project.name, location: folder.path)
        projects[made.id] = project
        noteOpened(made)
        return made
    }

    /// The maps kept because they couldn't be saved, but those still open here with their changes.
    func recoveredMaps() -> [RecoveredMaps.Item] {
        let open = Set(openProjects.compactMap { $0.recoveredFolder?.standardizedFileURL.path })
        return recovered.list().filter { !open.contains($0.folder.standardizedFileURL.path) }
    }

    /// Moves a kept map into the library, beside whatever's there, and returns its entry.
    func takeRecovered(_ item: RecoveredMaps.Item) throws -> Entry {
        let folder = newFolder(for: item.name)
        try recovered.take(item, to: folder)
        reload()
        return entry(forFolder: folder) ?? Entry(kind: .mine, name: item.name, location: folder.path)
    }

    /// Moves one of your maps to the Trash, with undo (Edit > Undo puts it back).
    func moveToTrash(_ entry: Entry, undoable: Bool = true) throws {
        guard entry.kind == .mine else { throw MapWadError("Only your own maps can be moved to the Trash.") }
        let url = URL(fileURLWithPath: entry.location)
        let safe = try projects[entry.id]?.keepSafe(in: recovered)
        // A copy kept in the app's own folder while the app runs (`Leftovers` clears old ones), so Undo can put it back even if the Trash is emptied
        // or the sandbox won't let the app take it back out (a clone on the same disk: it costs nothing).
        let keep = FileManager.default.temporaryDirectory.appendingPathComponent("\(Leftovers.deleted)/\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: keep.deletingLastPathComponent(), withIntermediateDirectories: true)
        let kept = (try? FileManager.default.copyItem(at: url, to: keep)) != nil
        var trashed: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        } catch {
            // No Trash for this disk: it's still kept for Undo.
            guard kept else { throw error }
            try FileManager.default.removeItem(at: url)
        }
        projects[entry.id] = nil
        onTrashed?(entry)
        reload()
        if safe != nil { onRecovered?() }
        if undoable {
            let fromTrash = trashed as URL?
            registerUndo("Move to Trash") { lib in
                lib.putBack(url, fromTrash: fromTrash, kept: kept ? keep : nil)
            }
        }
    }

    private func putBack(_ old: URL, fromTrash: URL?, kept: URL?) {
        let fm = FileManager.default
        // Something else has its place by now: beside it.
        let url = fm.fileExists(atPath: old.path) ? newFolder(for: old.lastPathComponent) : old
        if let fromTrash, (try? fm.moveItem(at: fromTrash, to: url)) != nil {
            if let kept { try? fm.removeItem(at: kept) }
        } else if let kept {
            try? fm.moveItem(at: kept, to: url)
        }
        reload()
        if let e = entry(forFolder: url) {
            registerUndo("Move to Trash") { lib in try? lib.moveToTrash(e) }
        }
    }

    private func registerUndo(_ action: String, _ body: @escaping @MainActor @Sendable (Library) -> Void) {
        undo.registerUndo(withTarget: self) { lib in MainActor.assumeIsolated { body(lib) } }
        undo.setActionName(action)
        lastChange = Date()
    }

    // MARK: Remembering opened files

    private func saveOpened(adding url: URL) {
        var marks = defaults.array(forKey: Self.openedKey) as? [Data] ?? []
        marks.removeAll { Self.resolve($0)?.path == url.path }
        if let d = Self.bookmark(url) { marks.insert(d, at: 0) }
        defaults.set(Array(marks.prefix(30)), forKey: Self.openedKey)
    }

    private func restoreOpened() {
        let marks = defaults.array(forKey: Self.openedKey) as? [Data] ?? []
        var kept: [Data] = [], files: [URL] = []
        for d in marks {
            var stale = false
            guard let u = Self.resolve(d, stale: &stale) else { continue }
            if u.startAccessingSecurityScopedResource() { accessing[u.path] = u }
            let isMap = Self.isFolder(u) ? FileManager.default.fileExists(atPath: u.appendingPathComponent(MapWad.mapEntry).path)
                                          : FileManager.default.fileExists(atPath: u.path)
            guard isMap else { continue }
            let folder = Self.isFolder(u)
            if !folder { files.append(u) }
            let name = (folder ? Self.mapName(u.appendingPathComponent(MapWad.mapEntry)) : nil) ?? Self.titled(u)
            opened.append(Entry(kind: .opened, name: name, location: u.path))
            kept.append(stale ? (Self.bookmark(u) ?? d) : d)
        }
        defaults.set(kept, forKey: Self.openedKey)
        readNames(of: files)
    }

    private static func bookmark(_ url: URL) -> Data? {
        (try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
    }

    private static func resolve(_ d: Data) -> URL? {
        var stale = false
        return resolve(d, stale: &stale)
    }

    private static func resolve(_ d: Data, stale: inout Bool) -> URL? {
        (try? URL(resolvingBookmarkData: d, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: d, options: [], relativeTo: nil, bookmarkDataIsStale: &stale))
    }

    // MARK: Names

    nonisolated static func isFolder(_ url: URL) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &dir) && dir.boolValue
    }

    /// "<name> copy", within a map name's 40 characters.
    static func copyName(_ name: String) -> String {
        let suffix = " copy"
        return String(name.prefix(40 - suffix.count)).trimmingCharacters(in: .whitespaces) + suffix
    }

    nonisolated private static func titled(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: " ").capitalized
    }

    private static func mapName(_ url: URL) -> String? {
        guard let d = try? Data(contentsOf: url), case .object(let o)? = try? JSONValue.parse(d), case .string(let n)? = o["name"] else { return nil }
        return n
    }

    /// The name inside a `.bikarwad` (its map.json's). Unzips and checks all of it: not for the main thread.
    nonisolated private static func wadName(_ url: URL) -> String? {
        guard let wad = try? MapWad.read(contentsOf: url), let d = wad.files[MapWad.mapEntry],
              case .object(let o)? = try? JSONValue.parse(d), case .string(let n)? = o["name"] else { return nil }
        return n
    }
}
