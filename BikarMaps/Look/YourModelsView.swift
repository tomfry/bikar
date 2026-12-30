import SwiftUI
import BikarCore

/// Your Models (`YourModels`: ~/Documents/Bikar Models), the folder Bikar Models and Bikar Maps share, as Look lists it:
/// read from disk every second and a half while it's showing, so a model copied there in Bikar Models, or saved from
/// Blender, shows up (and reloads) straight away.
@MainActor @Observable
final class YourModelsShelf {
    static let shared = YourModelsShelf()

    struct Item: Identifiable, Hashable {
        var id: String { name }
        var name: String
        /// The versions it has.
        var levels: [MapWad.ModelLevel]
        /// When any of its files last changed, so the view reloads it when one does.
        var modified: Date
    }

    private(set) var items: [Item] = []
    let folder = YourModels.folder

    func refresh() {
        let models = YourModels.models(in: folder)
        let files = ModelFolder(models).files
        let found = YourModels.list(models).map { name in
            let levels = MapWad.ModelLevel.allCases.filter { files[LookModels.file(name, $0)] != nil }
            let dates = levels.compactMap { l in files[LookModels.file(name, l)].flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate } }
            return Item(name: name, levels: levels, modified: dates.max() ?? .distantPast)
        }
        if found != items { items = found }
    }

    /// The folder's shown in the Finder (made first, so there's somewhere to put models).
    func reveal() {
        try? FileManager.default.createDirectory(at: YourModels.models(in: folder), withIntermediateDirectories: true)
        Finder.reveal(YourModels.models(in: folder))
    }

    /// Whether a folder of models' materials.json can be added to: it isn't there, or it reads. `ModelCopy` starts one
    /// that doesn't read again from nothing.
    nonisolated static func materialsRead(in folder: URL) -> Bool {
        let url = YourModels.materials(in: folder)
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        guard let data = try? Data(contentsOf: url), case .object? = try? JSONValue.parse(data) else { return false }
        return true
    }

    /// A model of yours at a level, read for a turntable, with its textures (its own; Bikar's are drawn in their colours).
    nonisolated static func load(_ folder: URL, name: String, level: MapWad.ModelLevel, key: String) -> LoadedModel {
        guard let data = try? Data(contentsOf: YourModels.models(in: folder).appendingPathComponent(LookModels.file(name, level))) else {
            return LoadedModel(model: nil, error: "Its file can't be read", key: key)
        }
        let materials = (try? Data(contentsOf: YourModels.materials(in: folder))).flatMap { try? ModelMaterials.read($0) } ?? ModelMaterials()
        do {
            let m = try LookModels.model(data, name: name, materials: materials, far: level == .far || level == .distant)
            var textures: [String: CGImage] = [:]
            for part in m.parts {
                for p in part.pieces {
                    guard let t = p.texture, textures[t] == nil, !t.hasPrefix(ModelMaterials.basePrefix),
                          let d = try? Data(contentsOf: YourModels.textures(in: folder).appendingPathComponent(t)), let image = LookPictures.image(d) else { continue }
                    textures[t] = image
                }
            }
            return LoadedModel(model: m, textures: textures, key: key)
        } catch {
            return LoadedModel(model: nil, error: "Doesn't read: \(error)", key: key)
        }
    }
}

/// Look's Your Models tab: the models in ~/Documents/Bikar Models, on a turntable, with **Copy into This Map** (and, for
/// one the map already has by that name, **Update the Map's Copy**). The map carries its copy, as it carries every model
/// of its own, so it goes to riders with the map.
struct YourModelsView: View {
    let project: MapProject
    let state: LookState
    @State private var shelf = YourModelsShelf.shared
    @State private var search = ""

    var body: some View {
        let words = search.lowercased().split(separator: " ")
        let shown = shelf.items.filter { i in words.allSatisfy { i.name.contains($0) } }
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TextField("Find a model", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .padding(8)
                List(selection: Binding(get: { state.yourModel }, set: { state.yourModel = $0 })) {
                    ForEach(shown) { i in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(i.name).lineLimit(1)
                            Text(i.levels.map { LookModelImport.label($0) }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .tag(i.name)
                    }
                }
                .listStyle(.sidebar)
                Divider()
                HStack {
                    Button("Show in Finder") { shelf.reveal() }
                        .help("~/Documents/Bikar Models: put models here in a map's layout (models/, materials.json, textures/)")
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 260)
            Divider()
            if let n = state.yourModel, let item = shelf.items.first(where: { $0.name == n }) {
                YourModelDetail(project: project, state: state, item: item)
            } else {
                ContentUnavailableView(shelf.items.isEmpty ? "Nothing in Your Models yet" : "Choose one of your models", systemImage: "tray.full",
                                       description: Text(shelf.items.isEmpty
                                           ? "In Bikar Models, choose one of Bikar's models and Copy to Your Models to change it; or add one of this map's own (Models › Add to Your Models). They're kept in ~/Documents/Bikar Models, for every map."
                                           : "Copy it into this map to place it."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            while !Task.isCancelled {
                shelf.refresh()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }
}

private struct YourModelDetail: View {
    let project: MapProject
    let state: LookState
    let item: YourModelsShelf.Item
    @State private var level: MapWad.ModelLevel = .near
    @State private var night = false
    @State private var loaded: LoadedModel?
    @State private var copied: String?
    @State private var failed: String?

    var body: some View {
        let inMap = project.files["models/" + LookModels.file(item.name, .near)] != nil
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                LookTurntable(model: loaded?.model, key: loaded?.key ?? "", textures: loaded?.textures ?? [:], night: night)
                HStack {
                    if item.levels.count > 1 {
                        Picker("Version", selection: $level) {
                            ForEach(item.levels, id: \.self) { Text(LookModelImport.label($0).capitalized).tag($0) }
                        }
                        .pickerStyle(.segmented).fixedSize()
                    }
                    Toggle("Night", isOn: $night).toggleStyle(.button)
                    Spacer()
                    Text("Drag to turn · scroll to zoom").font(.caption).foregroundStyle(.secondary)
                }
                .padding(8)
            }
            .frame(minWidth: 280, maxWidth: .infinity)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.name).font(.title3.bold()).textSelection(.enabled)
                    Text("~/Documents/Bikar Models/models/\(LookModels.file(item.name, .near))").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    Button("Copy into This Map") { copy(replace: false) }
                        .buttonStyle(.borderedProminent)
                        .disabled(project.isReadOnly)
                        .help(inMap ? "The map has a model of this name: the copy comes in under a new one" : "Its files, materials and textures become the map's own")
                    if inMap {
                        Button("Update the Map's Copy") { copy(replace: true) }
                            .disabled(project.isReadOnly)
                            .help("Put this version in place of the map's \(item.name), with its materials: wherever the map places it changes too")
                    }
                    if let copied {
                        Text("In the map as \(copied).").font(.callout)
                        PlaceMenu(ref: copied, disabled: project.isReadOnly)
                        Button("Show it in Models") { state.tab = .models; state.model = copied }.buttonStyle(.borderless).foregroundStyle(.tint)
                    }
                    if let failed { Text(failed).font(.callout).foregroundStyle(.red) }
                    if let e = loaded?.error { Text(e).font(.callout).foregroundStyle(.red) }
                    Divider()
                    if let m = loaded?.model {
                        let b = m.bounds
                        LabeledContent("Size", value: String(format: "%.1f × %.1f × %.1f m", b.hi.x - b.lo.x, b.hi.y - b.lo.y, b.hi.z - b.lo.z))
                    }
                    LabeledContent("Versions", value: item.levels.map { LookModelImport.label($0) }.joined(separator: ", "))
                    Text("Change it in Bikar Models, or its OBJ file in Blender: it reloads here, and Update the Map's Copy puts the new version in the map.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
            }
            .frame(width: 260)
        }
        .task(id: "\(item.name)|\(level.rawValue)|\(item.modified.timeIntervalSince1970)") {
            let name = item.name, lvl = item.levels.contains(level) ? level : .near, folder = YourModels.folder
            let key = "yours:\(name)|\(lvl.rawValue)|\(item.modified.timeIntervalSince1970)"
            loaded = await Task.detached(priority: .userInitiated) { YourModelsShelf.load(folder, name: name, level: lvl, key: key) }.value
        }
        .onChange(of: item.name) { level = .near; copied = nil; failed = nil }
    }

    /// Copies the model into the map (`ModelCopy`), or with `replace` puts it in place of the map's of the same name.
    private func copy(replace: Bool) {
        let made: ModelCopy.Plan?
        do {
            made = try ModelCopy.plan(item.name, from: .disk(YourModels.folder), into: .files(project.files), replace: replace)
        } catch {
            failed = "Not copied: the map's \(error)"
            return
        }
        guard let plan = made else {
            failed = "Its files can't be read"
            return
        }
        failed = nil
        // The window says why, if it won't have them (the map's materials.json doesn't read).
        guard project.set(plan.files, action: replace ? "Update \(item.name) from Your Models" : "Copy \(item.name) into Map") else { return }
        copied = plan.name
    }
}

/// A map's own model into Your Models (`ModelCopy`), for Bikar Models to show and any other map to copy in: as a new
/// model, or, for one Your Models already has by its name, in place of that one.
struct AddToYourModels: View {
    let project: MapProject
    let name: String
    @State private var there = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button(there ? "Add to Your Models as New" : "Add to Your Models") { add(replace: false) }
                    .help("Copy it to ~/Documents/Bikar Models (Your Models), with its materials and textures, for Bikar Models and your other maps")
                if there {
                    Button("Update Your Models' Copy") { add(replace: true) }
                        .help("Put this version in place of the \(name) in Your Models")
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .task(id: name) { check(); message = nil }
    }

    private func check() {
        there = YourModels.list(YourModels.models(in: YourModels.folder)).contains(name)
    }

    private func add(replace: Bool) {
        let folder = YourModels.folder
        guard YourModelsShelf.materialsRead(in: folder) else {
            message = "Your Models' materials.json doesn't read as JSON, so nothing was added: adding would lose what's in it. Fix it in a text editor first."
            return
        }
        do {
            guard let plan = try ModelCopy.plan(name, from: .files(project.files), into: .disk(folder), replace: replace) else { return }
            try YourModels.write(plan.files, to: folder)
            message = "In Your Models as \(plan.name)."
        } catch {
            message = "Couldn't add it: \(error.localizedDescription)"
        }
        check()
    }
}
