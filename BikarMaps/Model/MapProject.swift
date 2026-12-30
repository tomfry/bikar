import Foundation
import Observation
import UIKit
import BikarCore

/// One map open in Bikar Maps: its files (the working copy, path → bytes, as in a `.bikarwad`), where they came from,
/// and the latest check of them. Every editor changes the map through `set(_:_:action:)` (or `setJSON`), which keeps
/// undo, marks it changed and saves it a moment later (autosave); `save()` writes the folder at once. Bikar's own maps
/// and opened `.bikarwad` files are read-only until `makeEditable` copies them into the library's folder.
@MainActor @Observable
final class MapProject: Identifiable {
    enum Source: Equatable, Sendable {
        /// A map's folder in the library (or anywhere): edits save here.
        case folder(URL)
        /// One of Bikar's own maps (a pack in the app's Maps folder): read-only.
        case builtIn(pack: String)
        /// A `.bikarwad` opened from a file (a rider's map to test): read-only.
        case file(URL)
    }

    /// Where the map's changes are, for the window's title bar.
    enum SaveState: Equatable, Sendable {
        /// Bikar's own map or an opened file: nothing to save ("Edit a Copy" makes it yours).
        case readOnly
        /// Everything is on disk.
        case saved
        /// Changed, and about to be saved.
        case edited
        case saving
        /// The last save didn't work; it's tried again in a while, with the next change, or with Save.
        case failed(String)
    }

    /// Why a save didn't work, where the maker has to choose what happens.
    enum Trouble: Equatable, Sendable {
        /// These files were changed in the folder by something else since the app last read or wrote them, and in the
        /// app too. Both versions are kept until one is chosen (`keepMine`, `takeDisk`).
        case conflict([String])
        /// The map's folder isn't there any more (renamed or moved in the Finder, or thrown away).
        case folderGone
        /// Anything else (a full disk, a folder that can't be written).
        case other(String)
    }

    let id = UUID()
    private(set) var source: Source
    /// The map's files, as they'll be packed.
    private(set) var files: [String: Data]
    /// The latest check (`MapValidation.check(wad:)`), made off the main thread a moment after each change; nil until
    /// the first is done.
    private(set) var report: MapReport?
    private(set) var checking = false
    /// Changed since it was opened or last saved (autosave clears it a moment after each change).
    private(set) var dirty = false
    private(set) var saveState: SaveState
    /// What's wrong, while a save hasn't worked.
    private(set) var trouble: Trouble?
    /// Whether `trouble` still has to be put to the maker (the window asks once, not after every try).
    var asksAboutTrouble = false
    /// Why the last change was refused (a file that doesn't read as JSON), for the window to say; nil once it's said.
    var refusal: String?
    /// When it was last written to its folder.
    private(set) var lastSaved: Date?
    /// Bumped on every change to the files: views that build something from them (the 3D world, the plan) rebuild when
    /// it moves.
    private(set) var revision = 0
    /// The files that changed in the latest revision (the 3D view rebuilds only what it must).
    private(set) var lastChanged: Set<String> = []
    /// When the files last changed (the Edit menu's Undo goes to whichever of the map and the library changed last).
    private(set) var lastChange: Date?

    let undo = UndoManager()

    /// Saves a moment after each change. Off for tests that want to see the unsaved state.
    @ObservationIgnored var autosaves = true
    @ObservationIgnored var autosaveDelay: Duration = .milliseconds(800)

    /// The files as they were when the map was opened (Revert to Opened).
    @ObservationIgnored private(set) var openedFiles: [String: Data]
    /// Paths changed since they were last written.
    @ObservationIgnored private var unsaved: Set<String> = []
    @ObservationIgnored private var autosaveTask: Task<Void, Never>?
    @ObservationIgnored private var savesInFlight = 0
    /// Every write to the folder goes through this one queue, in order: autosave's in the background, Save's waiting.
    private let writer = DispatchQueue(label: "BikarMaps.MapProject.save", qos: .utility)
    /// The folder's files as the app last read or wrote them, to tell when something else changes one. Used only on
    /// `writer`.
    private let disk: DiskCopy
    /// Files parsed as JSON, kept until they change (props.json from a GPX track is over a megabyte).
    @ObservationIgnored private var parsed: [String: JSONValue?] = [:]
    /// How long after a save that didn't work it's tried again.
    @ObservationIgnored var retryDelay: Duration = .seconds(15)
    /// The map's ID for a revision, worked out off the main thread with each check.
    @ObservationIgnored private var idCache: (revision: Int, id: String)?

    init(source: Source, files: [String: Data]) {
        self.source = source
        self.files = files
        self.openedFiles = files
        self.disk = DiskCopy(files)
        if case .folder = source { saveState = .saved } else { saveState = .readOnly }
        recheck(now: true)
    }

    // MARK: What it is

    var isReadOnly: Bool { if case .folder = source { false } else { true } }
    var folder: URL? { if case .folder(let u) = source { u } else { nil } }
    var wad: MapWad { MapWad(files: files) }
    /// The map's ID (64 hex digits): what races and ratings know it by. Changes with every edit.
    var mapID: String {
        if let c = idCache, c.revision == revision { return c.id }
        let id = wad.contentID
        idCache = (revision, id)
        return id
    }
    /// The ID as the latest check worked it out (it lags a change by a moment, and is never worked out on the main
    /// thread): for showing, not for racing.
    var checkedID: String? { report?.contentHash?.hex }
    var file: MapFile? { report?.file }
    var name: String {
        if let n = report?.file?.name { return n }
        if let json = json("map.json"), case .object(let o) = json, case .string(let n)? = o["name"] { return n }
        switch source {
        case .folder(let u), .file(let u): return u.deletingPathExtension().lastPathComponent
        case .builtIn(let p): return p.capitalized
        }
    }
    var errors: [MapIssue] { report?.issues.filter { $0.severity == .error } ?? [] }
    var warnings: [MapIssue] { report?.issues.filter { $0.severity == .warning } ?? [] }
    /// Whether anything changed since the map was opened (Revert to Opened).
    var changedSinceOpened: Bool { files != openedFiles }
    /// Whether it's signed (signatures.json): an edit drops the signatures, since they're over the old ID.
    var isSigned: Bool { files[MapWad.signaturesEntry] != nil }

    // MARK: Reading and changing files

    func data(_ path: String) -> Data? { files[path] }

    /// A file read as JSON (nil if it isn't there or doesn't read), parsed once for each change of it.
    func json(_ path: String) -> JSONValue? {
        guard let data = files[path] else { return nil }
        if let have = parsed[path] { return have }
        let v = try? JSONValue.parse(data)
        parsed[path] = .some(v)
        return v
    }

    /// Whether a file is there but isn't a JSON object, as every one of a map's JSON files is (a stray comma, a key
    /// twice): changing it would start it again from nothing, so no editor may write over it.
    func isUnreadable(_ path: String) -> Bool {
        guard path.hasSuffix(".json"), files[path]?.isEmpty == false else { return false }
        if case .object? = json(path) { return false }
        return true
    }

    /// Replaces (or with nil removes) one file, as one undoable step named `action` ("Move Brazier").
    @discardableResult
    func set(_ path: String, _ data: Data?, action: String) -> Bool {
        set([path: data], action: action)
    }

    /// Replaces several files as one undoable step. A change to any file but signatures.json drops signatures.json in
    /// the same step (its signatures were over the old ID), unless the change sets signatures.json too (signing).
    /// Changes nothing, and returns false, if the map is read-only or a JSON file it would write over doesn't read
    /// (`refusal` says which): what's in that file would be lost.
    @discardableResult
    func set(_ changes: [String: Data?], action: String) -> Bool {
        guard !isReadOnly else { return false }
        if let bad = changes.filter({ $0.key != MapWad.signaturesEntry && $0.value != nil && $0.value != files[$0.key] }).keys.sorted().first(where: isUnreadable) {
            refusal = "\(bad) doesn't read as JSON, so it can't be changed here without losing what's in it. Check says where it goes wrong: fix it in a text editor."
            return false
        }
        replace(changes, action: action)
        return true
    }

    /// `set`, whatever the files hold now: for putting back files as they were (undo, the disk's, Revert to Opened).
    private func replace(_ changes: [String: Data?], action: String) {
        var changes = changes
        if changes[MapWad.signaturesEntry] == nil, files[MapWad.signaturesEntry] != nil,
           changes.contains(where: { $0.key != MapWad.signaturesEntry && files[$0.key] != $0.value }) {
            changes[MapWad.signaturesEntry] = .some(nil)
        }
        var before: [String: Data?] = [:]
        for (path, data) in changes where files[path] != data {
            before[path] = files[path]
            files[path] = data
            parsed[path] = nil
        }
        guard !before.isEmpty else { return }
        undo.registerUndo(withTarget: self) { project in
            MainActor.assumeIsolated { project.replace(before, action: action) }
        }
        undo.setActionName(action)
        changed(Set(before.keys))
    }

    /// Writes a JSON file pretty-printed (sorted keys), as one undoable step.
    @discardableResult
    func setJSON(_ path: String, _ value: JSONValue, action: String) -> Bool {
        set(path, value.prettyData, action: action)
    }

    /// Puts the map back as it was when it was opened, as one step you can undo.
    func revertToOpened() {
        var changes: [String: Data?] = [:]
        for path in Set(files.keys).union(openedFiles.keys) where files[path] != openedFiles[path] { changes[path] = openedFiles[path] }
        // As it was, signatures and all.
        if changes.isEmpty { return }
        if changes[MapWad.signaturesEntry] == nil { changes[MapWad.signaturesEntry] = .some(files[MapWad.signaturesEntry]) }
        replace(changes, action: "Revert to Opened")
    }

    /// Reads the map's folder again and takes in what changed there (a file you changed in another app, a script), as
    /// one step you can undo. Returns the paths that changed. A file changed both there and here is left as each has it,
    /// and asked about (`trouble`). Off the main thread; does nothing for a read-only map.
    @discardableResult
    func reloadFromDisk() async throws -> Set<String> {
        guard let folder else { return [] }
        // After any save under way, so what the app wrote itself isn't taken for a change.
        let (now, known): ([String: Data], [String: Data]) = try await withCheckedThrowingContinuation { c in
            writer.async { [disk] in
                c.resume(with: Result { (try MapWad.read(folder: folder).files, disk.files) })
            }
        }
        guard self.folder == folder else { return [] }
        var changes: [String: Data?] = [:], both: [String] = []
        for path in Set(known.keys).union(now.keys) where now[path] != known[path] {
            if files[path] == now[path] || files[path] == known[path] {
                changes[path] = now[path]
            } else if now[path] != nil {
                both.append(path)
            }
        }
        if !both.isEmpty {
            unsaved.formUnion(both)
            trouble(.conflict(both.sorted()))
        }
        guard !changes.isEmpty else { return [] }
        // That's what's in the folder now: a save knows it.
        writer.async { [disk, changes] in for (path, data) in changes { disk.settle(path, data) } }
        let differ = changes.filter { files[$0.key] != $0.value }
        let settled = Set(changes.keys)
        if !differ.isEmpty {
            var step = differ
            // As the folder has it, signatures and all.
            if step[MapWad.signaturesEntry] == nil { step[MapWad.signaturesEntry] = .some(files[MapWad.signaturesEntry]) }
            replace(step, action: "Changes on Disk")
        }
        // They're on disk already: nothing to write back.
        unsaved.subtract(settled)
        settleState()
        return Set(differ.keys)
    }

    private func changed(_ paths: Set<String>) {
        dirty = true
        lastChanged = paths
        lastChange = Date()
        revision += 1
        unsaved.formUnion(paths)
        if folder != nil { saveState = .edited }
        recheck()
        scheduleAutosave()
    }

    // MARK: Checking

    @ObservationIgnored private var checkTask: Task<Void, Never>?
    /// The check under way: a newer one stops it, and waits until it has rather than running beside it.
    @ObservationIgnored private var underway: Task<MapReport, Never>?

    /// Checks the map again a moment after the last change (or now), off the main thread.
    func recheck(now: Bool = false) {
        checkTask?.cancel()
        underway?.cancel()
        let wad = self.wad
        let rev = revision
        checking = true
        checkTask = Task { [weak self] in
            if !now { try? await Task.sleep(for: .milliseconds(350)) }
            _ = await self?.underway?.value
            guard !Task.isCancelled else { return }
            let check = Task.detached(priority: .userInitiated) { MapValidation.check(wad: wad, stop: .within()) }
            self?.underway = check
            let report = await check.value
            guard !Task.isCancelled, let self else { return }
            self.report = report
            if let h = report.contentHash, rev == self.revision { self.idCache = (rev, h.hex) }
            self.checking = false
        }
    }

    // MARK: Saving

    private func scheduleAutosave(after wait: Duration? = nil) {
        autosaveTask?.cancel()
        guard autosaves, folder != nil else { return }
        let delay = wait ?? autosaveDelay
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.saveInBackground()
        }
    }

    /// The changes not yet written, taken to be written now.
    private func takeUnsaved() -> [String: Data?] {
        var out: [String: Data?] = [:]
        for p in unsaved { out[p] = .some(files[p]) }
        unsaved.removeAll()
        return out
    }

    /// Writes what changed to the map's folder in the background (autosave).
    func saveInBackground() {
        autosaveTask?.cancel()
        guard let folder else { return }
        let changes = takeUnsaved()
        guard !changes.isEmpty else { settleState(); return }
        savesInFlight += 1
        saveState = .saving
        writer.async { [disk] in
            let done = disk.write(changes, to: folder)
            Task { @MainActor [weak self] in
                self?.savesInFlight -= 1
                self?.finishedSave(done)
            }
        }
    }

    /// Writes what changed to the map's folder now (after any save already under way). Throws if any of it couldn't be
    /// written: the rest was.
    func save() throws {
        autosaveTask?.cancel()
        guard let folder else { return }
        let changes = takeUnsaved()
        let done = writer.sync { disk.write(changes, to: folder) }
        finishedSave(done)
        if let t = done.trouble { throw MapWadError(Self.words(t)) }
    }

    private func finishedSave(_ done: Saved) {
        unsaved.formUnion(done.left)
        if let t = done.trouble {
            trouble(t)
            return
        }
        lastSaved = Date()
        settleState()
    }

    /// Says a save didn't work, and tries again later where trying again can help.
    private func trouble(_ t: Trouble) {
        if trouble != t { trouble = t; asksAboutTrouble = true }
        saveState = .failed(Self.words(t))
        if case .conflict = t { return }
        scheduleAutosave(after: retryDelay)
    }

    /// Whether everything's on disk now, for the title bar.
    private func settleState() {
        if case .conflict(let paths)? = trouble, !unsaved.isDisjoint(with: paths) { return }
        guard unsaved.isEmpty, savesInFlight == 0 else { return }
        trouble = nil
        asksAboutTrouble = false
        dirty = false
        if folder != nil { saveState = .saved }
        // It's where it belongs after all (the app didn't quit).
        if let r = recovered { try? r.shelf.discard(r.folder); recovered = nil }
    }

    /// Why something failed, to go in a sentence (the system's own reasons end with a full stop).
    nonisolated static func reason(_ error: any Error) -> String {
        let s = (error as? MapWadError)?.message ?? error.localizedDescription
        return s.hasSuffix(".") ? String(s.dropLast()) : s
    }

    static func words(_ t: Trouble) -> String {
        switch t {
        case .conflict(let paths): "\(paths.joined(separator: ", ")) changed in the map's folder as well as here"
        case .folderGone: "the map's folder isn't there any more"
        case .other(let why): why
        }
    }

    // MARK: When both changed

    /// Settles a conflict with the app's version: the folder's is put aside first (`keptFolder`), then written over.
    func keepMine() throws {
        guard case .conflict(let paths)? = trouble, let folder else { return }
        try writer.sync {
            for path in paths {
                let now = try? Data(contentsOf: folder.appendingPathComponent(path))
                if let now { try Self.putAside(now, path, in: folder) }
                disk.settle(path, now)
            }
        }
        unsaved.formUnion(paths)
        try save()
    }

    /// Settles a conflict with the folder's version, as one step you can undo. The app's is put aside first.
    func takeDisk() throws {
        guard case .conflict(let paths)? = trouble, let folder else { return }
        var changes: [String: Data?] = [:]
        let mine = files
        try writer.sync {
            for path in paths {
                let now = try? Data(contentsOf: folder.appendingPathComponent(path))
                if let m = mine[path], m != now { try Self.putAside(m, path, in: folder) }
                disk.settle(path, now)
                changes[path] = .some(now)
            }
        }
        if changes[MapWad.signaturesEntry] == nil { changes[MapWad.signaturesEntry] = .some(files[MapWad.signaturesEntry]) }
        trouble = nil
        asksAboutTrouble = false
        replace(changes, action: "Take the Folder's Version")
        unsaved.subtract(paths)
        settleState()
        if !unsaved.isEmpty { scheduleAutosave() }
    }

    /// Saves, and if a file can't be written because the folder's changed too, puts the app's version aside in the
    /// folder: for when there's no one to ask (the app quitting, the map closing for good). Returns whether every change
    /// is now in the folder, one way or the other.
    @discardableResult
    func saveOrPutAside() -> Bool {
        do { try save(); return true } catch {}
        guard case .conflict(let paths)? = trouble, let folder else { return false }
        let mine = files
        return writer.sync {
            var all = true
            for path in paths {
                guard let m = mine[path] else { continue }
                do { try Self.putAside(m, path, in: folder) } catch { all = false }
            }
            return all
        }
    }

    /// The whole map as it was kept because it couldn't be saved, until it is saved.
    @ObservationIgnored private var recovered: (revision: Int, folder: URL, shelf: RecoveredMaps)?
    /// Where it's kept, if it is.
    var recoveredFolder: URL? { recovered?.folder }

    /// Makes sure nothing's lost if the map goes now: saves it, or puts a version aside in its folder, or, where neither
    /// can be done, writes the whole map to `shelf` (and returns where). Throws if even that can't be: it's then only here.
    @discardableResult
    func keepSafe(in shelf: RecoveredMaps) throws -> URL? {
        guard let folder, dirty, !saveOrPutAside() else { return nil }
        if let r = recovered, r.revision == revision, Library.isFolder(r.folder) { return r.folder }
        let why = trouble.map(Self.words) ?? "it couldn't be written"
        let kept = try shelf.keep(files, name: name, from: folder, why: why)
        if let old = recovered { try? old.shelf.discard(old.folder) }
        recovered = (revision, kept, shelf)
        return kept
    }

    /// Writes the whole map again where its folder was.
    func saveWhole() throws {
        guard let folder else { return }
        let all = files
        try writer.sync {
            try Self.write(all, to: folder)
            disk.files = all
            disk.left = [:]
        }
        unsaved.removeAll()
        lastSaved = Date()
        settleState()
    }

    /// Where the version of a file that wasn't chosen goes, in the map's folder (in tools/, which is never part of the
    /// map).
    nonisolated static let keptFolder = MapWad.makersFolder + "/kept"

    /// Keeps `data` as `tools/kept/<file> <when>.<ext>`, unless the same bytes are kept there already.
    nonisolated static func putAside(_ data: Data, _ path: String, in folder: URL) throws {
        let fm = FileManager.default
        let dir = folder.appendingPathComponent(keptFolder, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let flat = path.replacingOccurrences(of: "/", with: "-") as NSString
        let have = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix(flat.deletingPathExtension) }
        if have.contains(where: { (try? Data(contentsOf: $0)) == data }) { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stem = "\(flat.deletingPathExtension) \(f.string(from: Date()))"
        var url = dir.appendingPathComponent("\(stem).\(flat.pathExtension)")
        var n = 2
        while fm.fileExists(atPath: url.path) { url = dir.appendingPathComponent("\(stem) \(n).\(flat.pathExtension)"); n += 1 }
        try data.write(to: url, options: .atomic)
    }

    /// The map as one `.bikarwad`.
    func pack(to url: URL) throws {
        try wad.write(to: url)
    }

    /// The map as one `.bikarwad`'s bytes, packed off the main thread.
    func packed() async -> Data {
        let wad = self.wad
        return await Task.detached(priority: .userInitiated) { wad.zipped() }.value
    }

    /// Copies a read-only map (Bikar's own, or an opened file) into `folder` and edits it there from now on.
    func makeEditable(in folder: URL) throws {
        let all = files
        try writer.sync {
            try Self.write(all, to: folder)
            disk.files = all
            disk.left = [:]
        }
        source = .folder(folder)
        unsaved.removeAll()
        dirty = false
        saveState = .saved
        lastSaved = Date()
    }

    /// The map's folder moved (renamed in the library): saves go there from now on. Moves it, after any save under way.
    func moveFolder(to url: URL) throws {
        guard let from = folder, from != url else { return }
        var failure: Error?
        writer.sync {
            do { try FileManager.default.moveItem(at: from, to: url) } catch { failure = error }
        }
        if let failure { throw failure }
        source = .folder(url)
    }

    /// Writes every file to `folder`, and removes what's no longer in the map (but never the maker's own tools/ folder
    /// or previews).
    nonisolated static func write(_ files: [String: Data], to folder: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let e = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let u as URL in e {
                let rel = u.path.replacingOccurrences(of: folder.path + "/", with: "")
                if rel.hasPrefix(MapWad.makersFolder + "/") || MapWad.toolFiles.contains(rel) || MapWad.isSkipped(rel) { continue }
                if (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, files[rel] == nil {
                    try? fm.removeItem(at: u)
                }
            }
        }
        for (path, data) in files {
            let u = folder.appendingPathComponent(path)
            if (try? Data(contentsOf: u)) == data { continue }
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: u, options: .atomic)
        }
    }

    /// What a save did: the changes it couldn't write, and why.
    struct Saved: Sendable {
        var left: Set<String> = []
        var trouble: Trouble?
    }

    /// Writes the files that changed (nil: removed) to `folder`, removing a folder (models/, textures/) left empty.
    /// A file something else changed since the app last read or wrote it (`disk`) is left as it is, and so is a folder
    /// that's gone: making it again would leave a map with only the changed files in it. On the project's writer queue.
    nonisolated static func apply(_ changes: [String: Data?], to folder: URL, disk: DiskCopy) -> Saved {
        guard !changes.isEmpty else { return Saved() }
        let fm = FileManager.default
        guard Library.isFolder(folder) else { return Saved(left: Set(changes.keys), trouble: .folderGone) }
        var out = Saved(), conflicts: [String] = [], failure: String?
        for (path, data) in changes {
            let u = folder.appendingPathComponent(path)
            let there = fm.fileExists(atPath: u.path)
            do {
                let now = there ? try Data(contentsOf: u) : nil
                if now == data { disk.files[path] = data; continue }
                // The same as it was: only the folder's changed (Reload from Disk takes that in).
                if data == disk.files[path], now != nil { continue }
                // A file that's gone from the folder has nothing to lose.
                if let now, now != disk.files[path] { conflicts.append(path); out.left.insert(path); continue }
                if let data {
                    try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: u, options: .atomic)
                } else if there {
                    try fm.removeItem(at: u)
                    let dir = u.deletingLastPathComponent()
                    if dir.standardizedFileURL != folder.standardizedFileURL,
                       (try? fm.contentsOfDirectory(atPath: dir.path))?.allSatisfy({ $0 == ".DS_Store" }) == true {
                        try? fm.removeItem(at: dir)
                    }
                }
                disk.files[path] = data
            } catch {
                failure = Self.reason(error)
                out.left.insert(path)
            }
        }
        if let failure { out.trouble = .other(failure) } else if !conflicts.isEmpty { out.trouble = .conflict(conflicts.sorted()) }
        return out
    }

    // MARK: Opening

    static func open(folder: URL) throws -> MapProject {
        MapProject(source: .folder(folder), files: try MapWad.read(folder: folder).files)
    }

    static func open(file: URL) throws -> MapProject {
        MapProject(source: .file(file), files: try MapWad.read(contentsOf: file).files)
    }

    static func open(builtIn pack: String) throws -> MapProject {
        guard let maps = BuiltInPacks.locate() else { throw MapWadError("Bikar's maps aren't in this build") }
        return MapProject(source: .builtIn(pack: pack), files: try MapWad.read(folder: maps.appendingPathComponent(pack)).files)
    }

    /// Opens a map off the main thread (Velora's files are tens of megabytes): reading them, then the first check.
    static func load(_ source: Source) async throws -> MapProject {
        let files: [String: Data] = try await Task.detached(priority: .userInitiated) {
            switch source {
            case .folder(let u): return try MapWad.read(folder: u).files
            case .file(let u): return try MapWad.read(contentsOf: u).files
            case .builtIn(let pack):
                guard let maps = BuiltInPacks.locate() else { throw MapWadError("Bikar's maps aren't in this build") }
                return try MapWad.read(folder: maps.appendingPathComponent(pack)).files
            }
        }.value
        return MapProject(source: source, files: files)
    }
}

/// A map's files as its folder last had them, by the app's own reads and writes. Used only on its project's writer queue.
final class DiskCopy: @unchecked Sendable {
    var files: [String: Data]
    /// Changes the last save couldn't write, which the next takes with it: a save in the background may have failed
    /// before the project hears of it, and the app may be quitting.
    var left: [String: Data?] = [:]

    init(_ files: [String: Data]) { self.files = files }

    func write(_ changes: [String: Data?], to folder: URL) -> MapProject.Saved {
        let all = left.merging(changes) { _, new in new }
        let done = MapProject.apply(all, to: folder, disk: self)
        left = all.filter { done.left.contains($0.key) }
        return done
    }

    /// The folder has `data` for `path`, and there's nothing of the app's to write there.
    func settle(_ path: String, _ data: Data?) {
        files[path] = data
        left[path] = nil
    }
}

extension MapValidation {
    /// Checks a map off the main thread, for as long as anyone's waiting (cancelling the task stops the check) and no
    /// longer than the app gives a map (`MapCheckLimit.most`; `stopped` then says it gave up).
    static func checkInBackground(_ wad: MapWad) async -> MapReport {
        let check = Task.detached(priority: .userInitiated) { MapValidation.check(wad: wad, stop: .within()) }
        return await withTaskCancellationHandler { await check.value } onCancel: { check.cancel() }
    }
}
