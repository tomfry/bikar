import SwiftUI
import UIKit
import UniformTypeIdentifiers
import BikarCore
import BikarApp
import BikarUI

/// Bikar Maps: the map studio. One window lists your maps, Bikar's own and the files you've opened; the map you pick
/// opens in its workspace (Plan, Street View, Look, Check, Ride & Race). Settings (⌘,) opens in a window of its own.
@MainActor
struct BikarMapsApp: App {
    @State private var library: Library
    @State private var studio: Studio

    init() {
        // Bikar's own code, as Bikar Maps runs it: the maps that come with Bikar don't join the maker's.
        AppConfiguration.addsBundledMaps = false
        // The engine, and what Bikar's logic asks of the screens (`AppPlatform`), before anything uses them.
        AppShell.start()
        if !TestHost.running { Task.detached(priority: .background) { Leftovers.clear() } }
        let library = Library()
        _library = State(initialValue: library)
        _studio = State(initialValue: Studio(library: library))
    }

    var body: some Scene {
        WindowGroup {
            StudioRoot()
                .environment(library)
                .environment(studio)
                .onOpenURL { url in studio.openFile(url) }
        }
        .commands {
            StudioCommands(studio: studio, library: library)
            PlanCommands(studio: studio)
            RideRaceCommands(studio: studio)
        }

        WindowGroup("Settings", id: StudioSettingsView.windowID, for: String.self) { _ in
            StudioSettingsView()
                .environment(library)
                .environment(studio)
        }
        .defaultSize(width: 620, height: 560)
    }
}

/// The window's state: which map is open and in which mode, the sheets, and what the menus do. Every mode reads it
/// from the environment (`@Environment(Studio.self)`).
@MainActor @Observable
final class Studio {
    let library: Library
    var selection: Library.Entry.ID?
    var project: MapProject? {
        didSet {
            guard project?.id != oldValue?.id else { return }
            // What one map's modes were looking at means nothing in another's.
            selectedPlacement = nil
            focus = nil
            modelToPlace = nil
            if let r = routeID, project?.file.map({ f in f.routes.contains { $0.id == r } }) != true { routeID = nil }
        }
    }
    var mode: WorkspaceMode = .plan
    var showingNewMap = false
    var showingNewFromGPX = false
    var openError: String?

    /// The map being opened (a big one takes a moment): the window shows it's on its way.
    private(set) var opening: Library.Entry?
    /// Settings… asked for from anywhere (Ride & Race's "Make My Key", say): the window opens it.
    var showingSettings = false
    /// File > Open…
    var showingOpenPanel = false
    /// Export .bikarwad…: the packed map, ready for the save panel.
    var exporting: MapExportDocument?
    /// Packing a map for Export (with Cancel).
    private(set) var packing: String?
    @ObservationIgnored private var packTask: Task<Void, Never>?
    /// Rename…: the map being renamed.
    var renaming: Library.Entry?
    /// Revert to Opened…: asking first.
    var confirmingRevert = false
    /// A short note at the foot of the window ("Moved “Ember Loop” to the Trash", with Undo), gone after a few seconds.
    var notice: StudioNotice?
    /// The maps kept because they couldn't be saved, offered when the app opens.
    private(set) var recovered: [RecoveredMaps.Item] = []
    /// The kept map to be thrown away, while the window asks.
    var discarding: RecoveredMaps.Item?
    var showingRecovered = false
    /// Why the last thing asked of a kept map didn't work.
    private(set) var recoveredProblem: String?
    @ObservationIgnored private var lookedForRecovered = false
    /// A map that could be saved nowhere, so the app hasn't quit.
    struct QuitStopped { var why: String; var project: MapProject }
    var quitStopped: QuitStopped?
    @ObservationIgnored private var quitsAnyway = false

    init(library: Library? = nil) {
        self.library = library ?? Library()
        self.library.onTrashed = { [weak self] e in self?.wasTrashed(e) }
        self.library.says = { [weak self] text in self?.notice = StudioNotice(text, undo: false) }
        self.library.onRecovered = { [weak self] in self?.offerRecovered() }
    }

    /// The open map (or the one being opened) went to the Trash: nothing more can be saved in its folder.
    private func wasTrashed(_ entry: Library.Entry) {
        if opening?.id == entry.id { opening = nil }
        guard selection == entry.id else { return }
        project = nil
        selection = nil
    }

    // MARK: Opening

    /// Opens a map from the library (off the main thread for a big one), keeping the mode you're in.
    func open(_ entry: Library.Entry, library: Library? = nil, mode newMode: WorkspaceMode? = nil) {
        selection = entry.id
        if let p = self.library.openProject(for: entry) {
            project = p
            if let newMode { mode = newMode }
            self.library.noteOpened(entry)
            p.asksAboutTrouble = p.trouble != nil
            checkDisk()
            return
        }
        opening = entry
        Task {
            do {
                let p = try await self.library.load(entry)
                guard self.opening?.id == entry.id else { return }
                self.project = p
                if let newMode { self.mode = newMode }
                self.library.noteOpened(entry)
            } catch {
                if self.opening?.id == entry.id {
                    self.project = nil
                    self.selection = nil
                    self.openError = "“\(entry.name)” couldn't be opened: \(error)"
                }
            }
            if self.opening?.id == entry.id { self.opening = nil }
        }
    }

    /// Waits until the map being opened is open (launch flags, tests).
    func waitUntilOpen() async {
        while opening != nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// A file from Finder, Open…, the welcome screen or a drop: a map file or a map's folder opens (and is remembered
    /// under Opened Files); a GPX track starts a new map from it.
    func openFile(_ url: URL, library: Library? = nil) {
        // A file from outside the sandbox stays readable while the app runs (the library keeps a map's access, and the
        // GPX sheet reads its track whenever it's ready).
        _ = url.startAccessingSecurityScopedResource()
        switch url.pathExtension.lowercased() {
        case MapWad.fileExtension:
            open(self.library.open(file: url))
        case "gpx":
            pendingGPX = url
            showingNewFromGPX = true
        default:
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(MapWad.mapEntry).path) {
                open(self.library.open(file: url))
            } else if Library.isFolder(url) {
                openError = "“\(url.lastPathComponent)” isn't a map's folder: a map's folder has a map.json at its top."
            } else {
                openError = "Bikar Maps opens map files (.bikarwad), map folders and GPX tracks (.gpx). “\(url.lastPathComponent)” isn't one of those."
            }
        }
    }

    /// A new map just written to the library (from GPX or blank): it opens in Plan.
    func openNewMap(at folder: URL) {
        library.reload()
        if let e = library.entry(forFolder: folder) {
            open(e, mode: .plan)
        } else {
            openError = "The new map was made in \(folder.path), but it couldn't be opened."
        }
    }

    /// Closes the open map (saving it first), back to the welcome screen.
    func close() {
        if let p = project {
            LookState.commit(p)
            if p.dirty { try? p.save() }
        }
        project = nil
        selection = nil
    }

    /// A GPX file dropped or opened, for the new-map sheet to start from.
    var pendingGPX: URL?

    /// The route being worked on (map.json's id), shared by Plan, Street View and Ride & Race.
    var routeID: String?
    /// The placement selected in Plan, Street View or Look: its index in props.json's `props`.
    var selectedPlacement: Int?
    /// Where another mode should look when it's switched to: Plan's "Show in Street View", Check's "Show" on an issue.
    var focus: StudioFocus?
    /// A model to place (props.json's "model": "base:tractor", or a bare name for the map's own models/): Plan and
    /// Street View start their "add a model" tool with it when switched to, and clear it once placed or cancelled.
    var modelToPlace: String?

    /// For screenshots and checks: `-maps-open <what>` opens a map at launch (`builtin:<pack>`, `example:<name>`, a
    /// map's folder or a `.bikarwad`), `-maps-mode <plan|street|look|check|ride>` picks the mode and `-maps-route <id>`
    /// the route. Studio's own: `-maps-sheet <new|gpx|settings|open>` opens a sheet or window, `-maps-notice <text>`
    /// shows a notice, `-maps-rename` starts renaming the open map.
    func applyLaunchFlags(_ library: Library? = nil) async {
        let d = UserDefaults.standard
        if let what = d.string(forKey: "maps-open") {
            if what.hasPrefix("builtin:") {
                let pack = String(what.dropFirst(8))
                if let e = self.library.builtIn.first(where: { $0.location == pack }) { open(e) }
            } else if what.hasPrefix("example:") {
                let name = String(what.dropFirst(8))
                if let e = self.library.examples.first(where: { URL(fileURLWithPath: $0.location).deletingPathExtension().lastPathComponent == name }) {
                    open(e)
                }
            } else {
                let path = (what as NSString).expandingTildeInPath
                let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : Library.folder.appendingPathComponent(path)
                if let e = self.library.entry(forFolder: url) { open(e) } else { openFile(url) }
            }
            await waitUntilOpen()
        }
        if let m = d.string(forKey: "maps-mode").flatMap(WorkspaceMode.init(rawValue:)) { mode = m }
        if let r = d.string(forKey: "maps-route") { routeID = r }
        switch d.string(forKey: "maps-sheet") {
        case "new": showingNewMap = true
        case "gpx": showingNewFromGPX = true
        case "settings": showingSettings = true
        case "open": showingOpenPanel = true
        default: break
        }
        if let n = d.string(forKey: "maps-notice") { notice = StudioNotice(n, undo: true, sticky: true) }
        if d.bool(forKey: "maps-rename"), let id = selection, let e = self.library.entry(id: id) { renaming = e }
    }

    /// Switches to `mode` looking at `focus`.
    func show(_ focus: StudioFocus, in mode: WorkspaceMode) {
        self.focus = focus
        self.mode = mode
    }

    // MARK: What the menus do

    /// The library's entry for the open map.
    var openEntry: Library.Entry? { selection.flatMap { library.entry(id: $0) } }

    /// Copies the open read-only map (Bikar's own, an example, an opened file) into your library and goes on editing it
    /// there, in the same mode, looking at the same place. Does nothing for a map that's already yours.
    func editCopy() {
        guard let p = project, p.isReadOnly else { return }
        do {
            let e = try library.makeEditable(p, from: openEntry)
            selection = e.id
            notice = StudioNotice("“\(p.name)” is now one of your maps: your changes save in My Maps.", undo: false)
        } catch {
            openError = "A copy of “\(p.name)” couldn't be made: \(error)"
        }
    }

    /// The same as `editCopy()` (the library is the studio's own).
    func editCopy(library: Library) { editCopy() }

    /// Duplicate: a copy of one of your maps (“<name> copy”), opened; for a read-only map, Edit a Copy.
    func duplicate(_ entry: Library.Entry) {
        if !entry.isEditable, entry.id == selection {
            editCopy()
            return
        }
        do {
            let made = try library.duplicate(entry)
            open(made)
            notice = StudioNotice("Made “\(made.name)”.", undo: entry.isEditable)
        } catch {
            openError = "“\(entry.name)” couldn't be copied: \(error)"
        }
    }

    func rename(_ entry: Library.Entry, to name: String) {
        do {
            let renamed = try library.rename(entry, to: name)
            if selection == entry.id { selection = renamed.id }
        } catch {
            openError = "\(error)"
        }
    }

    /// Moves one of your maps to the Trash (closing it if it's open); Undo puts it back.
    func moveToTrash(_ entry: Library.Entry) {
        if selection == entry.id { close() }
        do {
            try library.moveToTrash(entry)
            notice = StudioNotice("Moved “\(entry.name)” to the Trash.", undo: true)
        } catch {
            openError = "“\(entry.name)” couldn't be moved to the Trash: \(error)"
        }
    }

    func removeFromList(_ entry: Library.Entry) {
        do {
            try library.removeFromList(entry)
            if selection == entry.id { close() }
        } catch {
            openError = "“\(entry.name)” stays on the list: it has changes that couldn't be saved, or kept anywhere else: \(MapProject.reason(error))."
        }
    }

    /// Shows a map's folder (or file) in Finder.
    func revealInFinder(_ entry: Library.Entry) {
        guard let url = entry.kind == .builtIn ? nil : URL(fileURLWithPath: entry.location) else { return }
        Finder.reveal(url)
    }

    /// Packs the open map (off the main thread, with Cancel) and offers the save panel.
    func exportOpenMap() {
        if let project { export(project) }
    }

    func export(_ p: MapProject) {
        let name = p.name
        let fileName = (p.file?.id ?? Library.slug(name)) + "." + MapWad.fileExtension
        packing = name
        packTask?.cancel()
        packTask = Task {
            let data = await p.packed()
            guard !Task.isCancelled else { return }
            self.packing = nil
            self.exporting = MapExportDocument(data: data, fileName: fileName)
        }
    }

    func cancelPacking() {
        packTask?.cancel()
        packing = nil
    }

    func save() {
        guard let p = project, !p.isReadOnly else { return }
        LookState.commit(p)
        // What's wrong is asked about by the window (`MapProject.trouble`).
        do { try p.save() } catch { p.asksAboutTrouble = true }
    }

    /// Takes in what changed in the open map's folder while the app wasn't looking (a script, a text editor), each time
    /// the app comes to the front or the map's opened again.
    func checkDisk() {
        guard let p = project, !p.isReadOnly else { return }
        LookState.commit(p)
        Task {
            guard let changed = try? await p.reloadFromDisk(), !changed.isEmpty, project === p else { return }
            notice = StudioNotice(Self.tookIn(changed), undo: true)
        }
    }

    private static func tookIn(_ changed: Set<String>) -> String {
        "Took in \(changed.count) changed file\(changed.count == 1 ? "" : "s") from disk."
    }

    func reloadFromDisk() {
        guard let p = project, !p.isReadOnly else { return }
        LookState.commit(p)
        Task {
            do {
                let changed = try await p.reloadFromDisk()
                if p.trouble != nil { p.asksAboutTrouble = true }
                if changed.isEmpty, p.trouble != nil { return }
                notice = StudioNotice(changed.isEmpty ? "Nothing changed on disk." : Self.tookIn(changed), undo: !changed.isEmpty)
            } catch {
                openError = "The map's folder couldn't be read: \(error)"
            }
        }
    }

    /// Saves every open map now (the app's going to the background).
    func saveAll() {
        for p in library.openProjects {
            LookState.commit(p)
            if p.dirty { try? p.save() }
        }
    }

    // MARK: Quitting, and maps that couldn't be saved

    /// Saves every open map before the app quits, or keeps it somewhere safe (`MapProject.keepSafe`: there's no one left
    /// to ask). Returns false, and says why, if a map's changes can be kept nowhere: the app mustn't quit then.
    @discardableResult
    func readyToQuit() -> Bool {
        var stuck: QuitStopped?
        for p in library.openProjects {
            LookState.commit(p)
            do {
                try p.keepSafe(in: library.recovered)
            } catch {
                let first = p.trouble.map(MapProject.words) ?? "it couldn't be written"
                stuck = stuck ?? QuitStopped(why: "“\(p.name)” couldn't be saved: \(first). A copy couldn't be kept in Application Support either: \(MapProject.reason(error)).", project: p)
            }
        }
        if quitsAnyway { return true }
        quitStopped = stuck
        guard stuck != nil else { return true }
        // Something to say it in, if every window's closed.
        if !UIApplication.shared.connectedScenes.contains(where: { $0 is UIWindowScene }) {
            UIApplication.shared.requestSceneSessionActivation(nil, userActivity: nil, options: nil)
        }
        return false
    }

    func quitWithoutSaving() {
        quitsAnyway = true
        QuitGuard.quit()
        // Still here: something else stopped it.
        quitsAnyway = false
    }

    /// Once a launch: offers any map that couldn't be saved last time.
    func lookForRecovered() {
        guard !lookedForRecovered else { return }
        lookedForRecovered = true
        offerRecovered()
    }

    private func offerRecovered() {
        recoveredProblem = nil
        recovered = library.recoveredMaps()
        showingRecovered = !recovered.isEmpty
    }

    /// Puts a kept map in My Maps and opens it.
    func openRecovered(_ item: RecoveredMaps.Item) {
        do {
            let made = try library.takeRecovered(item)
            offerRecovered()
            showingRecovered = false
            open(made)
        } catch {
            recoveredProblem = "“\(item.name)” couldn't be opened: \(MapProject.reason(error)). It's still kept."
        }
    }

    /// Throws a kept map away (the window asks first).
    func discardRecovered(_ item: RecoveredMaps.Item) {
        do {
            try library.recovered.discard(item.folder)
            offerRecovered()
        } catch {
            recoveredProblem = "“\(item.name)” couldn't be discarded: \(MapProject.reason(error))."
        }
    }

    /// Does one of the choices offered for a save that didn't work.
    func settle(_ choice: () throws -> Void) {
        do {
            try choice()
            library.reload()
        } catch {
            openError = "\(error)"
        }
    }

    // MARK: Undo, for the map and the library together

    /// Edit > Undo undoes whichever changed last: the open map, or the library (Move to Trash, Duplicate).
    private var undoTarget: UndoManager? {
        let p = project?.undo, l = library.undo
        switch (p?.canUndo == true, l.canUndo) {
        case (true, true): return (project?.lastChange ?? .distantPast) >= (library.lastChange ?? .distantPast) ? p : l
        case (true, false): return p
        case (false, true): return l
        default: return nil
        }
    }
    private var redoTarget: UndoManager? {
        if project?.undo.canRedo == true { return project?.undo }
        return library.undo.canRedo ? library.undo : nil
    }
    var canUndo: Bool { undoTarget != nil }
    var canRedo: Bool { redoTarget != nil }
    var undoTitle: String { undoTarget?.undoMenuItemTitle ?? "Undo" }
    var redoTitle: String { redoTarget?.redoMenuItemTitle ?? "Redo" }
    func performUndo() { notice = nil; undoTarget?.undo() }
    func performRedo() { redoTarget?.redo() }
}

/// A short note at the foot of the window, with Undo when what it says can be undone.
struct StudioNotice: Equatable, Identifiable {
    let id = UUID()
    var text: String
    var undo: Bool
    /// Stays until it's dismissed (otherwise it goes after a few seconds).
    var sticky = false
    init(_ text: String, undo: Bool, sticky: Bool = false) {
        self.text = text
        self.undo = undo
        self.sticky = sticky
    }
}

/// A place in the map for a mode to show: any of a spot, a route and where round its lap, a heading, or a file.
struct StudioFocus: Equatable {
    /// A spot in the map's metres (x east, y south).
    var point: SIMD2<Double>?
    var route: String?
    /// A fraction of the route's lap (0–1).
    var lap: Double?
    /// Degrees clockwise from north.
    var heading: Double?
    /// One of the map's files (`textures/lava.png`, `props.json`), for Look and Check.
    var path: String?
}

/// The workspace's modes, in the toolbar's order (⌘1…⌘5).
enum WorkspaceMode: String, CaseIterable, Identifiable {
    case plan, street, look, check, ride
    var id: String { rawValue }
    var title: String {
        switch self {
        case .plan: "Plan"
        case .street: "Street View"
        case .look: "Look"
        case .check: "Check"
        case .ride: "Ride & Race"
        }
    }
    var symbol: String {
        switch self {
        case .plan: "map"
        case .street: "binoculars"
        case .look: "paintpalette"
        case .check: "checkmark.seal"
        case .ride: "bicycle"
        }
    }
    /// What the mode is for, for its tooltip.
    var help: String {
        switch self {
        case .plan: "The map from above: routes, their profiles, the country, and where things go"
        case .street: "The map in 3D: ride along a route or fly round, and move what's placed"
        case .look: "Sky, light, ground, textures, models, kit and the bots"
        case .check: "What's wrong, what it weighs, its files, and its details"
        case .ride: "Test rides, private races, signing and sharing"
        }
    }
}

extension UTType {
    /// A Bikar map file (Bikar declares it; this app opens and edits it).
    static let bikarwad = UTType(importedAs: "org.bikar.bikarwad", conformingTo: .data)
    static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
}

/// A packed map for the save panel (Export .bikarwad…).
struct MapExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.bikarwad]
    var data: Data
    var fileName: String
    init(data: Data, fileName: String) {
        self.data = data
        self.fileName = fileName
    }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        fileName = configuration.file.filename ?? "map.\(MapWad.fileExtension)"
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Finder, from a Mac Catalyst app (AppKit's workspace, reached by name: UIKit has no "show in Finder").
@MainActor enum Finder {
    /// Shows `url` selected in a Finder window.
    static func reveal(_ url: URL) {
        if let cls = NSClassFromString("NSWorkspace") as? NSObject.Type,
           let ws = cls.value(forKey: "sharedWorkspace") as? NSObject {
            let sel = NSSelectorFromString("activateFileViewerSelectingURLs:")
            if ws.responds(to: sel) {
                ws.perform(sel, with: [url] as NSArray)
                return
            }
        }
        UIApplication.shared.open(url.deletingLastPathComponent())
    }
}
