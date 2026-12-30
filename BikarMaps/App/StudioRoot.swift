import SwiftUI
import UIKit
import UniformTypeIdentifiers
import BikarCore

/// The window: the library in the sidebar, the open map's workspace beside it (or the welcome screen), and the sheets,
/// panels and notes the menus open.
struct StudioRoot: View {
    @Environment(Library.self) private var library
    @Environment(Studio.self) private var studio
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var renameText = ""
    @State private var dropTargeted = false

    var body: some View {
        @Bindable var studio = studio
        NavigationSplitView {
            LibrarySidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 320)
        } detail: {
            Group {
                if let project = studio.project {
                    Workspace(project: project)
                        .id(project.id)
                } else if let e = studio.opening {
                    OpeningView(name: e.name)
                } else {
                    WelcomeView()
                }
            }
            .overlay(alignment: .bottom) { NoticeBar() }
            .overlay { if let name = studio.packing { PackingView(name: name) } }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3)
                    .background(Color.accentColor.opacity(0.06))
                    .overlay(Label("Drop a map file, a map's folder or a GPX track", systemImage: "arrow.down.doc")
                        .font(.title3).padding(14).background(.regularMaterial, in: Capsule()))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $studio.showingNewFromGPX, onDismiss: { studio.pendingGPX = nil }) {
            NewMapFromGPXSheet(start: studio.pendingGPX) { folder in
                studio.showingNewFromGPX = false
                studio.pendingGPX = nil
                studio.openNewMap(at: folder)
            }
            // A sheet is a window of its own on the Mac: it needs the studio handed to it.
            .environment(library)
            .environment(studio)
        }
        .sheet(isPresented: $studio.showingNewMap) {
            NewBlankMapSheet { folder in
                studio.showingNewMap = false
                studio.openNewMap(at: folder)
            }
            .environment(library)
            .environment(studio)
        }
        .alert("Couldn't do that", isPresented: Binding(get: { studio.openError != nil }, set: { if !$0 { studio.openError = nil } })) {
            Button("OK") { studio.openError = nil }
        } message: {
            Text(studio.openError ?? "")
        }
        .alert("Rename Map", isPresented: Binding(get: { studio.renaming != nil }, set: { if !$0 { studio.renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let e = studio.renaming { studio.rename(e, to: renameText) }
                studio.renaming = nil
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { studio.renaming = nil }
        } message: {
            Text("The name riders see, 2–40 characters. The map's folder is renamed to match.")
        }
        .alert("Revert to Opened?", isPresented: $studio.confirmingRevert) {
            Button("Revert") { studio.project?.revertToOpened() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Puts “\(studio.project?.name ?? "the map")” back as it was when you opened it. You can undo this.")
        }
        .fileImporter(isPresented: $studio.showingOpenPanel, allowedContentTypes: [.bikarwad, .gpx, .folder], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { studio.openFile(url) }
        }
        .fileExporter(isPresented: Binding(get: { studio.exporting != nil }, set: { if !$0 { studio.exporting = nil } }),
                      document: studio.exporting, contentType: .bikarwad,
                      defaultFilename: studio.exporting?.fileName) { result in
            if case .success(let url) = result {
                studio.notice = StudioNotice("Exported “\(url.lastPathComponent)”.", undo: false)
            } else if case .failure(let error) = result {
                studio.openError = "The map couldn't be exported: \(error.localizedDescription)"
            }
            studio.exporting = nil
        }
        .onChange(of: studio.renaming) { _, e in renameText = e?.name ?? "" }
        .onChange(of: studio.showingSettings) { _, show in
            if show {
                openWindow(id: StudioSettingsView.windowID, value: StudioSettingsView.windowID)
                studio.showingSettings = false
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { studio.checkDisk() } else { studio.saveAll() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in studio.readyToQuit() }
        .task {
            QuitGuard.allows = { studio.readyToQuit() }
            QuitGuard.install()
            await studio.applyLaunchFlags()
            studio.lookForRecovered()
        }
        .modifier(QuitStoppedAlert())
        .sheet(isPresented: $studio.showingRecovered) {
            RecoveredMapsSheet().environment(studio)
        }
        // Resizable, and 1440 × 920 the first time (StudioWindow.swift).
        .background { StudioWindowSizer().frame(width: 0, height: 0) }
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls { studio.openFile(url) }
            return !urls.isEmpty
        } isTargeted: { dropTargeted = $0 }
    }
}

// MARK: The sidebar

struct LibrarySidebar: View {
    @Environment(Library.self) private var library
    @Environment(Studio.self) private var studio

    var body: some View {
        List(selection: Binding(get: { studio.selection }, set: { id in
            if let id, id != studio.selection, let e = library.entry(id: id) { studio.open(e) }
        })) {
            Section("My Maps") {
                ForEach(library.mine) { e in row(e) }
                if library.mine.isEmpty {
                    Text("Maps you make or copy appear here.")
                        .font(.callout).foregroundStyle(.secondary)
                        .selectionDisabled()
                }
            }
            Section("Bikar's Maps") {
                ForEach(library.builtIn) { e in row(e) }
            }
            if !library.examples.isEmpty {
                Section("Examples") {
                    ForEach(library.examples) { e in row(e) }
                }
            }
            if !library.opened.isEmpty {
                Section("Opened Files") {
                    ForEach(library.opened) { e in row(e) }
                }
            }
        }
        .listStyle(.sidebar)
        .environment(\.defaultMinListRowHeight, 26)
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("New Map from GPX…", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { studio.showingNewFromGPX = true }
                    Button("New Blank Map…", systemImage: "doc.badge.plus") { studio.showingNewMap = true }
                    Divider()
                    Button("Open…", systemImage: "folder") { studio.showingOpenPanel = true }
                } label: {
                    Label("New Map", systemImage: "plus")
                }
                .help("Make a new map, or open a map file")
            }
        }
    }

    private func row(_ e: Library.Entry) -> some View {
        HStack(spacing: 6) {
            Label {
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.name).lineLimit(1)
                    if e.kind == .mine, library.mine.filter({ $0.name == e.name }).count > 1 {
                        // Two of your maps with one name: their folders tell them apart.
                        Text(URL(fileURLWithPath: e.location).lastPathComponent)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
            } icon: {
                Image(systemName: e.symbol)
            }
            Spacer(minLength: 0)
            if e.id == studio.selection, let p = studio.project, !p.isReadOnly, p.dirty {
                Circle().fill(.secondary).frame(width: 6, height: 6).help("Changes not yet saved")
            }
        }
        .tag(e.id)
        .help(rowHelp(e))
        .contextMenu { EntryMenu(entry: e) }
    }

    private func rowHelp(_ e: Library.Entry) -> String {
        switch e.kind {
        case .mine: "Your map, in \(Library.displayPath(e.location))"
        case .builtIn: "One of Bikar's own maps: open it to look round, or Edit a Copy to change it"
        case .example: "An example map that comes with Bikar"
        case .opened: e.isEditable ? "A map's folder you opened: changes save there" : "A map file you opened: to test it, or Edit a Copy to change it"
        }
    }
}

/// What can be done to a map in the library: the sidebar's right-click menu, and the welcome screen's.
struct EntryMenu: View {
    let entry: Library.Entry
    @Environment(Studio.self) private var studio

    var body: some View {
        Button("Open") { studio.open(entry) }
        if entry.kind == .mine {
            Button("Rename…") { studio.renaming = entry }
            Button("Duplicate") { studio.duplicate(entry) }
        } else {
            Button("Edit a Copy") {
                if entry.id == studio.selection { studio.editCopy() } else { studio.duplicate(entry) }
            }
        }
        Divider()
        if entry.kind != .builtIn {
            Button("Show in Finder") { studio.revealInFinder(entry) }
        }
        Button("Export .bikarwad…") {
            if entry.id == studio.selection {
                studio.exportOpenMap()
            } else {
                studio.open(entry)
                Task { await studio.waitUntilOpen(); studio.exportOpenMap() }
            }
        }
        if entry.kind == .mine {
            Divider()
            Button("Move to Trash", role: .destructive) { studio.moveToTrash(entry) }
        } else if entry.kind == .opened {
            Divider()
            Button("Remove from List") { studio.removeFromList(entry) }
        }
    }
}

// MARK: The workspace

/// The open map: a mode picker in the toolbar, the mode's view below, and the map's status (its check, its ID, and
/// whether it's saved) in the toolbar and title bar.
struct Workspace: View {
    let project: MapProject
    @Environment(Studio.self) private var studio

    var body: some View {
        @Bindable var studio = studio
        Group {
            switch studio.mode {
            case .plan: PlanMode(project: project)
            case .street: StreetViewMode(project: project)
            case .look: LookMode(project: project)
            case .check: CheckMode(project: project)
            case .ride: RideRaceMode(project: project)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(project.name)
        .modifier(SaveTroubleAlert(project: project))
        .onChange(of: project.refusal) { _, why in
            guard let why else { return }
            studio.openError = why
            project.refusal = nil
        }
        .toolbarRole(.editor)
        .toolbar {
            // In the toolbar's middle (Mac Catalyst puts an editor's secondary actions there).
            ToolbarItem(placement: .secondaryAction) {
                ModePicker()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                SaveStateLabel(project: project)
                if project.isReadOnly {
                    Button {
                        studio.editCopy()
                    } label: {
                        Label("Edit a Copy", systemImage: "square.and.pencil")
                            .labelStyle(.titleAndIcon)
                    }
                    .help("This map is read-only. Copy it into My Maps to change it (⇧⌘S).")
                }
                CheckStatusButton(project: project)
                MapIDButton(project: project)
            }
        }
    }
}

/// The modes, as a segmented control (⌘1 to ⌘5).
struct ModePicker: View {
    @Environment(Studio.self) private var studio

    var body: some View {
        @Bindable var studio = studio
        Picker("Mode", selection: $studio.mode) {
            ForEach(WorkspaceMode.allCases) { m in
                Label(m.title, systemImage: m.symbol).tag(m)
                    .help("\(m.title) (⌘\((WorkspaceMode.allCases.firstIndex(of: m) ?? 0) + 1)): \(m.help)")
            }
        }
        .pickerStyle(.segmented)
        .labelStyle(.titleAndIcon)
        .fixedSize()
    }
}

/// Asks what to do when the map couldn't be saved: which version to keep where the folder's changed too, whether to
/// make a folder that's gone again, or just what went wrong. Nothing's lost by leaving it: the changes stay open.
struct SaveTroubleAlert: ViewModifier {
    let project: MapProject
    @Environment(Studio.self) private var studio

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { project.asksAboutTrouble && project.trouble != nil }, set: { if !$0 { project.asksAboutTrouble = false } }),
                      presenting: project.trouble) { trouble in
            switch trouble {
            case .conflict:
                Button("Keep Mine") { studio.settle { try project.keepMine() } }
                Button("Use the Folder's") { studio.settle { try project.takeDisk() } }
                Button("Not Now", role: .cancel) {}
            case .folderGone:
                Button("Save It Again") { studio.settle { try project.saveWhole() } }
                Button("Export .bikarwad…") { studio.exportOpenMap() }
                Button("Not Now", role: .cancel) {}
            case .other:
                Button("Export .bikarwad…") { studio.exportOpenMap() }
                Button("OK", role: .cancel) {}
            }
        } message: { trouble in
            switch trouble {
            case .conflict(let paths):
                Text("\(paths.joined(separator: ", ")): changed here, and in the map's folder by something else (a script, a text editor). The version you don't choose is kept in the map's folder, in \(MapProject.keptFolder).")
            case .folderGone:
                Text("“\(project.name)” can't be saved: its folder was moved, renamed or thrown away. The whole map is still open here, and can be saved again where it was.")
            case .other(let why):
                Text("“\(project.name)” couldn't be saved: \(why). Your changes are still open here, and it's tried again every so often. Export keeps a copy somewhere else.")
            }
        }
    }

    private var title: String {
        switch project.trouble {
        case .conflict: "The Map Changed in Two Places"
        case .folderGone: "The Map's Folder Is Gone"
        default: "Not Saved"
        }
    }
}

/// Whether the map's changes are saved: Saved, Edited, Saving… or Read-only, as the title bar of a Mac document says.
struct SaveStateLabel: View {
    let project: MapProject

    var body: some View {
        // Something went wrong: a button, that asks again what to do about it.
        if project.trouble != nil {
            Button { project.asksAboutTrouble = true } label: { label }
                .buttonStyle(.plain)
                .help(SaveStatus.text(project))
                .accessibilityHint("Asks what to do about it")
        } else {
            label.help(SaveStatus.text(project))
        }
    }

    private var label: some View {
        HStack(spacing: 5) {
            switch project.saveState {
            case .saving: ProgressView().controlSize(.mini)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            case .readOnly: Image(systemName: "lock.fill")
            case .edited: Image(systemName: "circle.fill").font(.system(size: 6))
            case .saved: Image(systemName: "checkmark")
            }
            Text(SaveStatus.short(project))
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize()
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SaveStatus.short(project))
    }
}

/// Saved, edited, saving, or read-only, in words.
enum SaveStatus {
    /// A word or two, for the toolbar.
    @MainActor static func short(_ p: MapProject) -> String {
        switch p.saveState {
        case .readOnly: return "Read-only"
        case .saved: return "Saved"
        case .edited: return "Edited"
        case .saving: return "Saving…"
        case .failed: return "Not saved"
        }
    }

    /// The whole story, for its tooltip.
    @MainActor static func text(_ p: MapProject) -> String {
        switch p.saveState {
        case .readOnly:
            switch p.source {
            case .builtIn: return "One of Bikar's own maps, so it's read-only. Edit a Copy (⇧⌘S) to change it."
            case .file: return "A map file you opened, so it's read-only. Edit a Copy (⇧⌘S) to change it."
            case .folder: return "Read-only."
            }
        case .saved: return "Every change is saved, in \(p.folder.map { Library.displayPath($0.path) } ?? "its folder")."
        case .edited: return "Changed: it saves itself in a moment."
        case .saving: return "Saving…"
        case .failed(let why): return "Not saved: \(why). Click to choose what to do. It's tried again with your next change, or File › Save (⌘S)."
        }
    }
}

/// The check's verdict, always in view: errors and warnings (or "Checks out"); a click opens Check.
struct CheckStatusButton: View {
    let project: MapProject
    @Environment(Studio.self) private var studio

    var body: some View {
        Button {
            studio.mode = .check
        } label: {
            HStack(spacing: 8) {
                if project.report == nil {
                    ProgressView().controlSize(.small)
                    Text("Checking…")
                } else {
                    let e = project.errors.count, w = project.warnings.count
                    if e == 0 && w == 0 {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                        Text("Checks out")
                    } else {
                        if e > 0 {
                            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                            Text("\(e)").monospacedDigit()
                        }
                        if w > 0 {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                            Text("\(w)").monospacedDigit()
                        }
                    }
                    if project.checking { ProgressView().controlSize(.mini) }
                }
            }
            .padding(.horizontal, 4)
        }
        .help(help)
    }

    private var help: String {
        guard project.report != nil else { return "Checking the map…" }
        let e = project.errors.count, w = project.warnings.count
        if e == 0 && w == 0 { return "The map checks out: no errors or warnings. Click for Check." }
        var parts: [String] = []
        if e > 0 { parts.append("\(e) error\(e == 1 ? "" : "s") (to fix before it can be ridden)") }
        if w > 0 { parts.append("\(w) warning\(w == 1 ? "" : "s")") }
        return parts.joined(separator: " and ") + ". Click for Check."
    }
}

/// The map's ID, short, with a click to copy it whole.
struct MapIDButton: View {
    let project: MapProject
    @Environment(Studio.self) private var studio

    var body: some View {
        let id = project.checkedID
        Button {
            guard let id else { return }
            UIPasteboard.general.string = id
            studio.notice = StudioNotice("Copied the map's ID: \(id.prefix(12))…", undo: false)
        } label: {
            Label {
                Text(id.map { String($0.prefix(8)) } ?? "········").font(.body.monospaced())
            } icon: {
                Image(systemName: "number")
            }
            .labelStyle(.titleAndIcon)
        }
        .disabled(id == nil)
        .help(id.map { "The map's ID, \($0). Click to copy it. It changes with every edit: races know the map by it." } ?? "Working out the map's ID…")
    }
}

// MARK: Notes and progress

/// The note at the foot of the window, with Undo where it can be undone.
struct NoticeBar: View {
    @Environment(Studio.self) private var studio

    var body: some View {
        if let n = studio.notice {
            HStack(spacing: 12) {
                Text(n.text).lineLimit(2)
                if n.undo {
                    Button("Undo") { studio.performUndo() }
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                }
                Button {
                    studio.notice = nil
                } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Dismiss")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.bottom, 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: n.id) {
                guard !n.sticky else { return }
                try? await Task.sleep(for: .seconds(n.undo ? 10 : 5))
                if studio.notice?.id == n.id { withAnimation { studio.notice = nil } }
            }
        }
    }
}

/// A big map on its way in.
struct OpeningView: View {
    let name: String
    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text("Opening “\(name)”…").font(.title3).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Packing a map for Export, with Cancel.
struct PackingView: View {
    let name: String
    @Environment(Studio.self) private var studio
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Packing “\(name)”…").font(.headline)
            Button("Cancel") { studio.cancelPacking() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(radius: 20)
    }
}

// MARK: The menus

/// The menus: File (new, open, save, export, the library's commands), Edit (undo for the map and the library), View
/// (the modes) and Settings… (⌘,).
@MainActor struct StudioCommands: Commands {
    let studio: Studio
    let library: Library
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { openWindow(id: StudioSettingsView.windowID, value: StudioSettingsView.windowID) }
                .keyboardShortcut(",", modifiers: [.command])
        }
        CommandGroup(replacing: .newItem) {
            Button("New Map from GPX…") { studio.showingNewFromGPX = true }
                .keyboardShortcut("n", modifiers: [.command])
            Button("New Blank Map…") { studio.showingNewMap = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Open…") { studio.showingOpenPanel = true }
                .keyboardShortcut("o", modifiers: [.command])
            Menu("Open Recent") {
                ForEach(library.recent) { e in
                    Button(e.name) { studio.open(e) }
                }
            }
            .disabled(library.recent.isEmpty)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Close Map") { studio.close() }
                .disabled(studio.project == nil)
            Button("Save") { studio.save() }
                .keyboardShortcut("s", modifiers: [.command])
                .disabled(studio.project?.isReadOnly ?? true)
            if studio.project?.isReadOnly == true {
                Button("Edit a Copy") { studio.editCopy() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            } else {
                Button("Duplicate") { if let e = studio.openEntry { studio.duplicate(e) } }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(studio.openEntry == nil)
            }
            Button("Rename…") { studio.renaming = studio.openEntry }
                .disabled(studio.openEntry?.kind != .mine)
            Button("Revert to Opened…") { studio.confirmingRevert = true }
                .disabled(!(studio.project?.changedSinceOpened ?? false) || (studio.project?.isReadOnly ?? true))
            Button("Reload from Disk") { studio.reloadFromDisk() }
                .disabled(studio.project?.isReadOnly ?? true)
            Divider()
            Button("Export .bikarwad…") { studio.exportOpenMap() }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(studio.project == nil)
            Button("Show in Finder") { if let e = studio.openEntry { studio.revealInFinder(e) } }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(studio.openEntry == nil || studio.openEntry?.kind == .builtIn)
            Divider()
            // No ⌘⌫: it would take the map while you're deleting a word in a text field.
            Button("Move to Trash") { if let e = studio.openEntry { studio.moveToTrash(e) } }
                .disabled(studio.openEntry?.kind != .mine)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(studio.undoTitle) { studio.performUndo() }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(!studio.canUndo)
            Button(studio.redoTitle) { studio.performRedo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!studio.canRedo)
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(WorkspaceMode.allCases.enumerated()), id: \.element) { i, m in
                Button(m.title) { studio.mode = m }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command])
                    .disabled(studio.project == nil)
            }
            Divider()
        }
    }
}
