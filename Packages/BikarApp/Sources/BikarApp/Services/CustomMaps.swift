import Foundation
import Observation
import UniformTypeIdentifiers
import BikarCore

extension UTType {
    /// A Bikar map: a `.bikarwad`, a zip of one folder of ordinary files (AGENTS.md). Declared in the app's Info.plist.
    public static let bikarMap = UTType(exportedAs: "org.bikar.bikarwad", conformingTo: .data)
}

/// The rider's own maps: `.bikarwad` files opened from Files, AirDrop, Mail or Safari, picked on the map screen, got
/// from the Map gallery or a race's link, and the maps that come with Bikar (`addBundled`).
///
/// A file is checked all the way through before anything is kept (`MapValidation.check(wad:)`: the zip's rules, every
/// file, the routes as every phone rides them). A map that a maintainer's key hasn't signed waits for the rider's yes
/// (`pending`), under a security warning. Then its files are written, as they are, to Application Support/Maps/<map
/// ID>/ (beside the maps `MapDownloads` keeps), and its routes join the map library like any map's: solo rides of every
/// kind, never the public calendar or riding with others. Each launch reads the kept maps again, off the main thread
/// (`loadInstalled`), so a map that's changed or no longer checks out stops loading, and one that stops Bikar as it
/// loads is set aside rather than stopping every launch.
@MainActor @Observable
public final class CustomMaps {
    /// A map the rider has added.
    public struct Installed: Identifiable, Equatable {
        /// The map's ID (64 hex digits): the SHA-256 of its list of files.
        public let id: String
        public let name: String
        public let blurb: String
        public let author: String
        /// map.json's `id` (`inferno-run`) and `version`, and its author's key: another version of the same map has the
        /// same `key`, author and key (`Kind`).
        let key: String
        let version: Int
        let authorKey: String?
        public let routes: [Route]
        /// Signed by a maintainer's key.
        public let checkedByBikar: Bool
        /// The same map as one that comes with Bikar (or the rider's copy of one, in another version).
        public var bundled: Bool
        /// Its preview.png, if it has one.
        public let preview: URL?
        let theme: MapTheme?

        var kind: Kind { Kind(key: key, author: author, authorKey: authorKey) }

        public static func == (a: Installed, b: Installed) -> Bool { a.id == b.id && a.bundled == b.bundled }
    }

    /// Which map a file is, whatever its version: map.json's `id`, its author's name and key. Two versions of a map
    /// share it; someone else's map with the same `id` doesn't (another author, or no key where the other has one).
    struct Kind: Hashable, Codable, Sendable {
        let key: String
        let author: String
        let authorKey: String?
    }

    /// One of a map's routes as the library has it.
    public struct Route: Identifiable, Equatable {
        /// The design's id (`<route>@<12 hex>`).
        public let id: String
        public let name: String
        public let length: Double
        public let ascent: Double
    }

    /// A checked map waiting for the rider's yes.
    public struct Pending: Identifiable {
        public let id: String
        public let name: String
        public let author: String
        public let routes: [Route]
        public let checkedByBikar: Bool
        public let signedByAuthor: Bool
        fileprivate let report: MapReport
    }

    /// The rider's maps, by name.
    public private(set) var installed: [Installed] = []
    public var pending: Pending?
    /// Why the last file couldn't be added, for the rider.
    public var failure: String?
    /// A file being read and checked.
    public private(set) var checking = false
    @ObservationIgnored private var offered: Task<Void, Never>?
    /// The maps kept from before have been read (or there are none): until then a course on one of them isn't in the map
    /// library yet. Each joins `installed` as soon as it's ready.
    public private(set) var loaded = false

    public let folder: URL
    /// The `.bikarwad` files that come with Bikar (its resources: `Content/ExampleMaps`).
    @ObservationIgnored private let bundledFiles: () -> [URL]
    /// The map IDs of the maps that come with Bikar, and of the rider's copies of them (`bundledCopies`).
    @ObservationIgnored private var bundledIDs: Set<String> = []

    /// The warning before a map a maintainer hasn't checked.
    public static var warning: String {
        tr("This map hasn't been checked by Bikar. Maps can't run code, and Bikar checks every file in it, but its pictures and text are whatever its maker put in. Only add maps from people you trust.")
    }

    init(folder: URL? = nil, bundled: (() -> [URL])? = nil, build: String? = nil) {
        self.build = build ?? Self.appBuild
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Maps", isDirectory: true)
        bundledFiles = bundled ?? { Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil) ?? [] }
        loadOrigins()
        loadHiding()
        loadKnown()
        loadBundledCopies()
    }

    // MARK: Kept maps

    /// The maps added before, read again at launch, one at a time and off the main thread, each in the library as soon as
    /// it's ready. The map of the ride that's set up (`first`, a design's id) comes first.
    ///
    /// Each map's files are hashed again, so a changed one never loads. One this build of Bikar has checked in full
    /// before isn't gone through again beyond what a ride reads (`Known`); after an update, each is checked in full once.
    /// While a map is being read its ID is in `loadingFile`. Should Bikar close with it there twice running, that map is
    /// set aside, as if the rider had hidden it (Settings brings it back, and so does another build of Bikar), and they're
    /// told. Once isn't enough: anyone may close the app as it opens. That map is then the last to be read, so it can't
    /// keep the others out.
    func loadInstalled(first designID: String? = nil) async {
        defer { loaded = true }
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        // Folders left half written, should Bikar have closed as a map was being added.
        for name in names where name.hasPrefix(Self.incomingPrefix) { try? fm.removeItem(at: folder.appendingPathComponent(name)) }
        hiding.hidden.removeAll { $0.setAsideBy != nil && $0.setAsideBy != build }
        let last = (try? Data(contentsOf: loadingFile)).flatMap { try? JSONDecoder().decode(Loading.self, from: $0) }
        let chosen = designID.flatMap { id in id.lastIndex(of: "@").map { String(id[id.index(after: $0)...]) } }
        func turn(_ name: String) -> Int { name == last?.id ? 2 : chosen.map(name.hasPrefix) == true ? 0 : 1 }
        for name in names.filter(Self.isMapID).sorted(by: { (turn($0), $0) < (turn($1), $1) }) {
            // Hidden: the rider's own are kept as they are, to come back; the maintainers' go (`withdrawKept`).
            if maintainersHidden.contains(name) { withdrawKept(name); continue }
            if isHidden(name) || installed.contains(where: { $0.id == name }) { continue }
            let tries = name == last?.id ? last?.tries ?? 0 : 0
            if tries >= 2 { setAside(name) } else { await loadKept(name, tries: tries + 1) }
        }
    }

    /// Reads one kept map again, off the main thread, and adds its routes.
    private func loadKept(_ name: String, tries: Int = 1) async {
        let dir = folder.appendingPathComponent(name, isDirectory: true)
        if let d = try? JSONEncoder().encode(Loading(id: name, tries: tries)) { try? d.write(to: loadingFile, options: .atomic) }
        let checkedBefore = known[name]?.build == build
        let result = await Task.detached(priority: .userInitiated) { () -> Result<MapReport, MapWadError> in
            do {
                let wad = try MapWad.read(folder: dir)
                let hash = wad.contentHash
                guard hash.hex == name else { throw MapWadError("its files have changed since it was added") }
                return .success(MapValidation.check(wad: wad, hash: hash, kept: checkedBefore, stop: .within()))
            } catch {
                return .failure(MapWadError("\(error)"))
            }
        }.value
        try? FileManager.default.removeItem(at: loadingFile)
        // What's happened to it meanwhile comes first: hidden, by either list, or added again from its file.
        if maintainersHidden.contains(name) { return withdrawKept(name) }
        guard !isHidden(name), !installed.contains(where: { $0.id == name }) else { return }
        switch result {
        case .success(let report) where report.ok: register(report, folder: dir)
        case .success(let report):
            log("kept map \(name.prefix(12)) no longer loads: \(report.errors.first.map { "\($0)" } ?? "it doesn't check out")")
            if report.stopped { setAside(name) }
        case .failure(let e): log("kept map \(name.prefix(12)) no longer loads: \(e)")
        }
    }

    /// A map that stops Bikar as it loads, or never finishes: hidden, and the rider told. It's named as it was when it
    /// was added, since reading it again could be what does it.
    private func setAside(_ id: String) {
        let name = known[id]?.name ?? String(id.prefix(12))
        try? FileManager.default.removeItem(at: loadingFile)
        hiding.hidden.append(HiddenMap(id: id, name: name, author: known[id]?.author ?? "", setAsideBy: build))
        failure = tr("\(name) couldn't be loaded, so Bikar has set it aside. To try it again, bring it back in Settings, under Hidden maps.",
                     comment: "The map screen, at launch: a map the rider added stops Bikar as it opens. %@ is the map's name.")
        log("map \(id.prefix(12)) set aside: it didn't finish loading")
    }

    private static let incomingPrefix = ".incoming-"

    /// The map being read, and for how many launches running it hasn't finished (Maps/loading.json).
    private struct Loading: Codable {
        let id: String
        let tries: Int
    }

    private var loadingFile: URL { folder.appendingPathComponent("loading.json") }

    /// What's remembered of a kept map (Maps/checked.json): what to call it, and the build of Bikar that last checked it
    /// in full.
    private struct Known: Codable, Equatable {
        let name: String
        let author: String
        let build: String
    }

    private var known: [String: Known] = [:] {
        didSet { if known != oldValue { saveKnown() } }
    }
    /// This build of Bikar: another may check maps differently, so it checks each again.
    @ObservationIgnored private let build: String

    private static var appBuild: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    private var knownFile: URL { folder.appendingPathComponent("checked.json") }

    private func loadKnown() {
        guard let d = try? Data(contentsOf: knownFile), let k = try? JSONDecoder().decode([String: Known].self, from: d) else { return }
        known = k.filter { Self.isMapID($0.key) }
    }

    private func saveKnown() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(known) { try? d.write(to: knownFile, options: .atomic) }
    }

    /// Forgets every added map (`-bikar-forget-maps`, for tests), the maps the rider hid and reported, and which of
    /// the maps that come with Bikar were added or deleted: as a new install, they're added again (`addBundled`).
    func removeAll() {
        for m in installed { MapLibrary.removeCustom(ids: m.routes.map(\.id)) }
        installed = []
        origins = [:]
        hiding = Hiding()
        known = [:]
        bundledCopies = [:]
        bundledIDs = []
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where Self.isMapID(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// The added map a route belongs to.
    public func map(for designID: String) -> Installed? { installed.first { $0.routes.contains { $0.id == designID } } }

    static func isMapID(_ s: String) -> Bool { s.count == 64 && s.allSatisfy { $0.isHexDigit && !$0.isUppercase } }

    // MARK: Adding

    /// A file the rider opened or picked: read (with the file's own permission, outside the app's folders) and checked
    /// off the main thread, for so long at most (`MapCheckLimit.most`); then waiting for their yes in `pending`, or why
    /// not in `failure`. A file opened while another is being checked takes its place.
    public func offer(fileAt url: URL) {
        offered?.cancel()
        checking = true
        failure = nil
        offered = Task {
            let work = Task.detached(priority: .userInitiated) { () -> Result<MapReport, MapWadError> in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let wad = try MapWad.read(contentsOf: url)
                    return .success(MapValidation.check(wad: wad, stop: .within()))
                } catch let e as MapWadError {
                    return .failure(e)
                } catch {
                    return .failure(MapWadError((error as NSError).localizedDescription))
                }
            }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            // A copy handed over by AirDrop or Mail (Documents/Inbox) isn't needed once it's read.
            if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
            guard !Task.isCancelled else { return }
            checking = false
            switch result {
            case .success(let report): take(report)
            case .failure(let e): failure = tr("\(url.lastPathComponent) isn't a map Bikar can open: \(e.message)", comment: "Adding a map file: %1$@ is the file's name, %2$@ what's wrong with it (in English, for the map's maker).")
            }
        }
    }

    /// Gives up on the file being checked.
    public func stopChecking() {
        offered?.cancel()
        offered = nil
        checking = false
    }

    private func take(_ report: MapReport) {
        guard report.ok, let file = report.file, let id = report.contentHash?.hex else {
            let first = report.errors.prefix(3).map { $0.path.isEmpty ? $0.message : "\($0.path): \($0.message)" }
            let more = report.errors.count > 3 ? " " + tr("(and \(report.errors.count - 3) more)", comment: "Adding a map file: after the first three problems, %lld is how many more there are.") : ""
            failure = tr("It doesn't check out. \(first.joined(separator: " · "))", comment: "Adding a map file: %@ lists its problems (in English, for the map's maker).") + more
            return
        }
        // A hidden map is never offered again, whichever copy of its file this is.
        if let why = refusal(id) {
            failure = why
            return
        }
        pending = Pending(id: id, name: file.name, author: file.author.name, routes: Self.routes(report), checkedByBikar: report.checkedByBikar,
                          signedByAuthor: report.signedBy != nil, report: report)
    }

    /// Adds the map waiting for a yes. Returns its first route's design id, to ride.
    @discardableResult
    public func confirm() -> String? {
        guard let p = pending else { return nil }
        pending = nil
        do { return try install(p.report).routes.first?.id } catch {
            failure = tr("Couldn't add \(p.name): \(String(describing: error))", comment: "Adding a map: %1$@ is the map's name, %2$@ what went wrong.")
            return nil
        }
    }

    /// Writes a checked map's files to Maps/<ID>/ (a new folder moved into place, so a half-written map is never
    /// read) and adds its routes to the library. A folder left from before that isn't the map as it should be (a file
    /// changed or lost, which is why it isn't in Your maps) is replaced.
    @discardableResult
    public func install(_ report: MapReport) throws -> Installed {
        guard report.ok, let wad = report.wad, let id = report.contentHash?.hex else { throw MapWadError(tr("it doesn't check out", comment: "Adding a map: follows Couldn't add <map>: …")) }
        if let why = refusal(id) { throw MapWadError(why) }
        // One of the maps that come with Bikar, deleted and now added again (from its file, the gallery, a race): it's
        // the rider's again, and a newer version that comes with Bikar updates it.
        if let file = report.file, let copy = bundledCopies[file.id], copy.deleted,
           copy.kind == Kind(key: file.id, author: file.author.name, authorKey: file.author.key) {
            bundledCopies[file.id] = BundledCopy(id: id, version: file.version, kind: copy.kind)
            bundledIDs.insert(id)
        }
        if let have = installed.first(where: { $0.id == id }) { return have }
        let fm = FileManager.default
        let dir = folder.appendingPathComponent(id, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        // On the device a map's routes and its folder go by the first 12 digits of its ID (`MapFile.designID`), so two maps
        // that share them can't both be here. It never happens by chance.
        let kept = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter(Self.isMapID)
        if let other = kept.first(where: { $0 != id && $0.prefix(12) == id.prefix(12) }) {
            throw MapWadError("its ID starts as another of your maps' does (\(other.prefix(12))…), so Bikar couldn't tell them apart")
        }
        let there = fm.fileExists(atPath: dir.path)
        if !there || (try? MapWad.read(folder: dir)) != wad {
            let incoming = folder.appendingPathComponent(Self.incomingPrefix + UUID().uuidString, isDirectory: true)
            do {
                try wad.writeFolder(incoming)
                if there { _ = try fm.replaceItemAt(dir, withItemAt: incoming) } else { try fm.moveItem(at: incoming, to: dir) }
            } catch {
                try? fm.removeItem(at: incoming)
                throw error
            }
        }
        return register(report, folder: dir)
    }

    @discardableResult
    private func register(_ report: MapReport, folder dir: URL) -> Installed {
        let file = report.file!
        let id = report.contentHash!.hex
        MapLibrary.addCustom(report.wadDesigns, mapID: id)
        let preview = dir.appendingPathComponent("preview.png")
        let m = Installed(id: id, name: file.name, blurb: file.blurb, author: file.author.name, key: file.id, version: file.version,
                          authorKey: file.author.key, routes: Self.routes(report), checkedByBikar: report.checkedByBikar,
                          bundled: bundledIDs.contains(id),
                          preview: FileManager.default.fileExists(atPath: preview.path) ? preview : nil, theme: report.theme)
        known[id] = Known(name: file.name, author: file.author.name, build: build)
        installed.removeAll { $0.id == id }
        installed.append(m)
        installed.sort { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
        log("map \(id.prefix(12)) added: \(file.name), \(m.routes.map(\.name).joined(separator: ", "))")
        return m
    }

    /// Deletes an added map: its files and its routes. Rides on it stay in history. One of the maps that come with
    /// Bikar (any version of it) isn't added again (`addBundled`).
    public func remove(_ id: String) {
        guard let m = installed.first(where: { $0.id == id }) else { return }
        if var copy = bundledCopies[m.key], copy.kind == m.kind {
            copy.deleted = true
            bundledCopies[m.key] = copy
        }
        take(m)
        log("map \(id.prefix(12)) deleted: \(m.name)")
    }

    /// Takes a map off the device: its routes, its files, where it came from.
    private func take(_ m: Installed) {
        MapLibrary.removeCustom(ids: m.routes.map(\.id))
        installed.removeAll { $0.id == m.id }
        origins[m.id] = nil
        known[m.id] = nil
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(m.id, isDirectory: true))
    }

    // MARK: Racing on them

    /// Where each map came from, when it came from a race's link (map ID → the download address): offered as the
    /// address when its rider makes a race on it. Kept beside the maps (never in a map's own folder, whose files are
    /// its ID).
    private(set) var origins: [String: URL] = [:] {
        didSet { saveOrigins() }
    }

    private var originsFile: URL { folder.appendingPathComponent("origins.json") }

    private func loadOrigins() {
        guard let d = try? Data(contentsOf: originsFile), let raw = try? JSONDecoder().decode([String: String].self, from: d) else { return }
        origins = raw.reduce(into: [:]) { out, kv in
            if Self.isMapID(kv.key), let u = RaceLink.downloadAddress(kv.value) { out[kv.key] = u }
        }
    }

    private func saveOrigins() {
        let raw = origins.mapValues(\.absoluteString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(raw) { try? d.write(to: originsFile, options: .atomic) }
    }

    /// The download address a map came from, if it came from a race's link.
    public func origin(of id: String) -> URL? { origins[id] }

    /// Adds a map downloaded for a race (through the same install as any map), remembering where it came from.
    @discardableResult
    public func install(_ report: MapReport, from address: URL) throws -> Installed {
        let m = try install(report)
        origins[m.id] = address
        return m
    }

    /// The map as one `.bikarwad` file, to share (AirDrop it to a friend nearby): its files as they are, so it has the
    /// same ID. Written to a temporary folder, named after the map.
    public func shareableFile(_ id: String) async -> URL? {
        guard let m = installed.first(where: { $0.id == id }) else { return nil }
        let dir = folder.appendingPathComponent(id, isDirectory: true)
        let name = Self.fileName(m.name)
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let wad = try? MapWad.read(folder: dir), wad.contentID == id else { return nil }
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(id.prefix(12))", isDirectory: true)
            try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let url = out.appendingPathComponent("\(name).\(MapWad.fileExtension)")
            do { try wad.write(to: url) } catch { return nil }
            return url
        }.value
    }

    /// A file name from a map's name: "Inferno Run" → "inferno-run".
    public nonisolated static func fileName(_ name: String) -> String {
        let words = name.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
        let s = words.joined(separator: "-").filter { $0.isASCII }
        return s.isEmpty ? "map" : String(s.prefix(40))
    }

    private static func routes(_ report: MapReport) -> [Route] {
        let designs = Dictionary(report.wadDesigns.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return report.routes.compactMap { s in designs[s.designID].map { Route(id: $0.id, name: s.name, length: s.lapLength, ascent: s.ascent) } }
    }

    // MARK: The maps that come with Bikar

    /// The rider's copy of one of the maps that come with Bikar (kept in Maps/bundled.json, by map.json's id): the map
    /// ID and version of the one they have (added from Bikar, or a newer one they got themselves), or that they
    /// deleted it.
    struct BundledCopy: Codable, Equatable {
        var id: String
        var version: Int
        var kind: Kind
        var deleted = false
    }

    /// By map.json's id (`inferno-run`).
    private(set) var bundledCopies: [String: BundledCopy] = [:] {
        didSet { if bundledCopies != oldValue { saveBundledCopies() } }
    }

    private var bundledFile: URL { folder.appendingPathComponent("bundled.json") }

    private func loadBundledCopies() {
        guard let d = try? Data(contentsOf: bundledFile), let copies = try? JSONDecoder().decode([String: BundledCopy].self, from: d) else { return }
        bundledCopies = copies.filter { Self.isMapID($0.value.id) }
        bundledIDs = Set(bundledCopies.values.map(\.id))
    }

    private func saveBundledCopies() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(bundledCopies) { try? d.write(to: bundledFile, options: .atomic) }
    }

    /// A map that comes with Bikar, as its file says (read, not yet checked).
    private struct BundledFile: Sendable {
        let id: String
        let name: String
        let version: Int
        let kind: Kind
        let wad: MapWad
    }

    /// Adds the maps that come with Bikar (every `.bikarwad` in its resources: Inferno Run and Box Hill) to the rider's
    /// own maps, at launch, once the kept maps have loaded (`loadInstalled`), so they're under Your maps like any map
    /// the rider added:
    ///
    /// - each is added once: on a new install, or on the first launch of a version of Bikar that brings it (a rider who
    ///   has it already, the same file or this map in as new a version or newer, keeps theirs);
    /// - one the rider deleted, in any version, is never added again (unless they add it themselves);
    /// - nor one that's hidden: by the rider (any version of it, so a new version isn't pushed on them), or by the
    ///   maintainers' hide list (by its ID);
    /// - a newer version (map.json's `version`) replaces the rider's older copy, and a ride set up on one of its routes
    ///   moves to the same route on the new one: returned, as old design id → new.
    ///
    /// The files are read off the main thread, and only the ones to be added are checked (there too). Rides on a
    /// replaced version stay in history, as a deleted map's do.
    @discardableResult
    func addBundled() async -> [String: String] {
        let urls = bundledFiles().sorted { $0.lastPathComponent < $1.lastPathComponent }
        let files = await Task.detached(priority: .utility) { () -> [BundledFile] in
            urls.compactMap { url in
                guard let data = try? Data(contentsOf: url), let wad = try? MapWad.decode(data), let json = wad.files[MapWad.mapEntry] else { return nil }
                var warnings: [MapIssue] = []
                guard let file = try? MapFile(data: json, warnings: &warnings) else { return nil }
                return BundledFile(id: wad.contentID, name: file.name, version: file.version,
                                   kind: Kind(key: file.id, author: file.author.name, authorKey: file.author.key), wad: wad)
            }
        }.value
        bundledIDs.formUnion(files.map(\.id))

        // Which to add, and which of the rider's copies each replaces.
        var adding: [(file: BundledFile, replacing: [Installed])] = []
        for f in files {
            guard let replacing = bundledPlan(f) else { continue }
            adding.append((f, replacing))
        }
        let wads = adding.map(\.file.wad)
        let checked = await Task.detached(priority: .utility) { () -> [MapReport] in
            wads.map { MapValidation.check(wad: $0) }
        }.value

        var moved: [String: String] = [:]
        for ((f, replacing), report) in zip(adding, checked) {
            // Hidden or deleted while it was being checked: not now.
            guard refusal(f.id) == nil, bundledCopies[f.kind.key]?.deleted != true, !installed.contains(where: { $0.id == f.id }) else { continue }
            guard report.ok, report.contentHash?.hex == f.id else {
                log("bundled map \(f.name) doesn't check out: \(report.errors.prefix(3))")
                continue
            }
            // Its folder, if one is left from a copy that no longer loads, is written again.
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(f.id, isDirectory: true))
            let m: Installed
            do { m = try install(report) } catch {
                log("bundled map \(f.name) couldn't be added: \(error)")
                continue
            }
            for old in replacing where old.id != m.id {
                // The same route on the new version (by its id in map.json, before the "@"), or its first.
                for r in old.routes {
                    let same = m.routes.first { n in Self.routeKey(n.id) == Self.routeKey(r.id) } ?? m.routes.first
                    if let same { moved[r.id] = same.id }
                }
                take(old)
                log("map \(old.id.prefix(12)) (\(old.name) version \(old.version)) replaced by version \(m.version), which comes with Bikar")
            }
            bundledCopies[f.kind.key] = BundledCopy(id: m.id, version: m.version, kind: f.kind)
        }
        for i in installed.indices { installed[i].bundled = bundledIDs.contains(installed[i].id) }
        return moved
    }

    /// Whether a map that comes with Bikar is added now: nil if not, or the rider's copies (older versions) it replaces.
    /// Notes the rider's copy in `bundledCopies` either way, so deleting it later is remembered.
    private func bundledPlan(_ f: BundledFile) -> [Installed]? {
        let key = f.kind.key
        if let copy = bundledCopies[key], copy.deleted, copy.kind == f.kind { return nil }
        let note = { (id: String, version: Int) in
            self.bundledCopies[key] = BundledCopy(id: id, version: version, kind: f.kind)
            self.bundledIDs.insert(id)
        }
        if installed.contains(where: { $0.id == f.id }) {
            note(f.id, f.version)
            return nil
        }
        // Hidden: this file by its ID (the rider or the maintainers), or another version of it by the rider.
        let hiddenCopy = hiding.hidden.first { h in h.id == bundledCopies[key]?.id || keptKind(h.id) == f.kind }
        if isHidden(f.id) || hiddenCopy != nil {
            if bundledCopies[key] == nil { note(hiddenCopy?.id ?? f.id, f.version) }
            return nil
        }
        let copies = installed.filter { $0.kind == f.kind }
        if let newest = copies.max(by: { $0.version < $1.version }), newest.version >= f.version {
            note(newest.id, newest.version)
            return nil
        }
        return copies
    }

    /// A design id's route, as map.json names it: `inferno-run@304ee2ad6154` → `inferno-run`.
    nonisolated static func routeKey(_ designID: String) -> Substring { designID.prefix { $0 != "@" } }

    /// Which map a kept folder holds, from its map.json.
    private func keptKind(_ id: String) -> Kind? {
        let json = folder.appendingPathComponent(id, isDirectory: true).appendingPathComponent(MapWad.mapEntry)
        var warnings: [MapIssue] = []
        guard let d = try? Data(contentsOf: json), let file = try? MapFile(data: d, warnings: &warnings) else { return nil }
        return Kind(key: file.id, author: file.author.name, authorKey: file.author.key)
    }

    // MARK: Hiding and reporting (App Store rule 1.2; AGENTS.md, "Hidden maps")

    /// A map hidden by its ID (so every copy of its file is): what to call it in Settings, where it can come back.
    public struct HiddenMap: Codable, Identifiable, Equatable {
        public let id: String
        public let name: String
        public let author: String
        /// Not the rider's doing: it didn't finish loading, and this build of Bikar set it aside (`setAside`). Another
        /// build tries it again.
        var setAsideBy: String?
    }

    /// A report the rider made: kept on this device. The email is theirs to send; the app sends nothing by itself.
    struct Report: Codable, Equatable {
        let id: String
        let name: String
        let author: String
        let reason: MapReportReason
        let at: Date
    }

    /// What's kept in Maps/hidden.json.
    struct Hiding: Codable, Equatable {
        /// Maps the rider hid, oldest first.
        var hidden: [HiddenMap] = []
        /// Maps the maintainers' hide list took off this device, to say so under Your maps until the rider has read it.
        var withdrawn: [HiddenMap] = []
        var reports: [Report] = []

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            hidden = (try? c.decodeIfPresent([HiddenMap].self, forKey: .hidden)) ?? []
            withdrawn = (try? c.decodeIfPresent([HiddenMap].self, forKey: .withdrawn)) ?? []
            reports = (try? c.decodeIfPresent([Report].self, forKey: .reports)) ?? []
        }
    }

    private(set) var hiding = Hiding() {
        didSet { if hiding != oldValue { saveHiding() } }
    }
    /// Maps the maintainers' signed hide list names (`ModerationBook.hiddenMaps`): refused everywhere, never on this
    /// device. Set at launch, before the kept maps load, and each time a newer list is taken (`adoptMaintainersHidden`).
    public private(set) var maintainersHidden: Set<String> = []

    /// The maps the rider has hidden (Settings lists them, to bring one back).
    public var hidden: [HiddenMap] { hiding.hidden }
    /// Maps the maintainers took off this device, for the note under Your maps.
    public var withdrawn: [HiddenMap] { hiding.withdrawn }

    static var withdrawnMessage: String {
        tr("Bikar's maintainers have hidden this map from every phone, so Bikar won't add it or race on it.")
    }

    private var hidingFile: URL { folder.appendingPathComponent("hidden.json") }

    private func loadHiding() {
        guard let d = try? Data(contentsOf: hidingFile), var h = try? JSONDecoder().decode(Hiding.self, from: d) else { return }
        h.hidden = h.hidden.filter { Self.isMapID($0.id) }
        h.withdrawn = h.withdrawn.filter { Self.isMapID($0.id) }
        hiding = h
    }

    private func saveHiding() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(hiding) { try? d.write(to: hidingFile, options: .atomic) }
    }

    /// Whether a map is hidden, by the rider or by the maintainers.
    func isHidden(_ id: String) -> Bool { maintainersHidden.contains(id) || hiding.hidden.contains { $0.id == id } }

    /// Why a map can't be added or raced on, if it can't: it's hidden.
    public func refusal(_ id: String) -> String? {
        if maintainersHidden.contains(id) { return Self.withdrawnMessage }
        if let h = hiding.hidden.first(where: { $0.id == id }) {
            return tr("You've hidden \(h.name). To add it or race on it, bring it back in Settings, under Hidden maps.", comment: "%@ is the map's name.")
        }
        return nil
    }

    /// The same for a race's map, by its link's whole ID or its code's first 12 bytes (`RaceInvite.wants`).
    public func refusal(for invite: RaceInvite) -> String? {
        let ids = maintainersHidden.union(hiding.hidden.map(\.id))
        return ids.sorted().first { invite.wants($0) }.flatMap { refusal($0) }
    }

    /// Hide this map: out of Your maps, and never offered again, from any copy of its file or any race's link (and,
    /// for one that comes with Bikar, never added again in any version: `addBundled`). Its files are kept, so bringing
    /// it back (`unhide`) restores it as it was.
    public func hide(_ id: String, name: String, author: String) {
        guard Self.isMapID(id), !hiding.hidden.contains(where: { $0.id == id }) else { return }
        hiding.hidden.append(HiddenMap(id: id, name: name, author: author))
        if let m = installed.first(where: { $0.id == id }) {
            MapLibrary.removeCustom(ids: m.routes.map(\.id))
            installed.removeAll { $0.id == id }
        }
        if pending?.id == id { pending = nil }
        log("map \(id.prefix(12)) hidden: \(name)")
    }

    /// Brings back a map the rider hid: offered again, and in Your maps again, once it's been read, if its files are here
    /// (and the maintainers haven't hidden it).
    public func unhide(_ id: String) {
        guard hiding.hidden.contains(where: { $0.id == id }) else { return }
        hiding.hidden.removeAll { $0.id == id }
        log("map \(id.prefix(12)) unhidden")
        guard !maintainersHidden.contains(id), !installed.contains(where: { $0.id == id }),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent(id, isDirectory: true).path) else { return }
        Task { await loadKept(id) }
    }

    /// The maps the maintainers' signed hide list names, at launch and whenever a newer list is taken: refused from now
    /// on, and any on this device taken off it, with a note under Your maps. Returns the design ids of the routes that
    /// went (a ride set up on one moves to another).
    @discardableResult
    func adoptMaintainersHidden(_ ids: Set<String>) -> [String] {
        maintainersHidden = ids.filter(Self.isMapID)
        var gone: [String] = []
        for m in installed where maintainersHidden.contains(m.id) {
            gone += m.routes.map(\.id)
            MapLibrary.removeCustom(ids: m.routes.map(\.id))
            noteWithdrawn(HiddenMap(id: m.id, name: m.name, author: m.author))
            removeFiles(m.id)
        }
        installed.removeAll { maintainersHidden.contains($0.id) }
        // The files of maps the rider had hidden go too: they can't come back now.
        for h in hiding.hidden where maintainersHidden.contains(h.id) { removeFiles(h.id) }
        if let p = pending, maintainersHidden.contains(p.id) {
            pending = nil
            failure = Self.withdrawnMessage
        }
        return gone
    }

    /// The rider has read the note.
    public func dismissWithdrawn() { hiding.withdrawn = [] }

    /// A kept map the maintainers have hidden, found at launch: noted (by its map.json's name) and its files deleted.
    private func withdrawKept(_ id: String) {
        let json = folder.appendingPathComponent(id, isDirectory: true).appendingPathComponent(MapWad.mapEntry)
        var warnings: [MapIssue] = []
        if let d = try? Data(contentsOf: json), let file = try? MapFile(data: d, warnings: &warnings) {
            noteWithdrawn(HiddenMap(id: id, name: file.name, author: file.author.name))
        }
        removeFiles(id)
    }

    private func noteWithdrawn(_ m: HiddenMap) {
        guard !hiding.withdrawn.contains(where: { $0.id == m.id }) else { return }
        hiding.withdrawn.append(m)
        log("map \(m.id.prefix(12)) taken off this device: the maintainers' hide list names it")
    }

    private func removeFiles(_ id: String) {
        origins[id] = nil
        known[id] = nil
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id, isDirectory: true))
    }

    /// Report this map: noted on this device with its reason (the latest 200 kept), and the email to send it in, to
    /// Bikar's support address with the map's name, author and ID.
    public func report(_ id: String, name: String, author: String, reason: MapReportReason) -> URL? {
        hiding.reports.append(Report(id: id, name: name, author: author, reason: reason, at: Date()))
        if hiding.reports.count > 200 { hiding.reports.removeFirst(hiding.reports.count - 200) }
        log("map \(id.prefix(12)) reported: \(reason.rawValue)")
        return MapReportMail.url(name: name, author: author, id: id, reason: reason)
    }

    var reports: [Report] { hiding.reports }

    private func log(_ line: String) { print("[maps] \(line)") }
}
