import SwiftUI
import BikarCore

/// Bikar's own models, as a map places them (`"model": "base:<name>"`), listed once from the app's Models folder.
@MainActor @Observable
final class BaseCatalogue {
    static let shared = BaseCatalogue()

    struct Item: Identifiable, Hashable {
        var id: String { name }
        var name: String
        /// The catalogue's name for it, if it has one.
        var title: String?
        /// Its kind: the folder it's in (`trees-and-plants`, `vehicles`…).
        var category: String
        var triangles: [MapWad.ModelLevel: Int]
        var tints: [String]
        var parts: [String]
        var size: SIMD3<Float>

        static func == (a: Item, b: Item) -> Bool { a.name == b.name }
        func hash(into h: inout Hasher) { h.combine(name) }
    }

    private(set) var items: [Item] = []
    private(set) var loading = false
    private var started = false

    func load() {
        guard !started, let folder = LookModels.baseFolder else { return }
        started = true
        loading = true
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> [Item] in
                let tree = ModelFolder(folder)
                let listed = (try? ModelListing.list(folder: folder)) ?? []
                return listed.filter { $0.triangles[.near] != nil }.map { l in
                    let dir = tree.folder(of: l.name)?.lastPathComponent ?? ""
                    return Item(name: l.name, title: l.title, category: dir == folder.lastPathComponent || dir.isEmpty ? "other" : dir,
                                triangles: l.triangles, tints: l.tints, parts: l.parts.map { $0.count > 1 ? "\($0.name) ×\($0.count)" : $0.name }, size: l.size)
                }
            }.value
            items = found
            loading = false
        }
    }

    /// A base model's file at a level, if it has one.
    nonisolated static func data(_ name: String, _ level: MapWad.ModelLevel) -> Data? {
        LookModels.baseFiles?.files[LookModels.file(name, level)].flatMap { try? Data(contentsOf: $0) }
    }
}

/// Look's Bikar's Models tab: every model that comes with Bikar, by kind, searchable, on a turntable, with "Place on
/// the Map" (as `base:<name>`) and "Copy into This Map" (to change it: its file and materials become the map's own).
struct CatalogueView: View {
    let project: MapProject
    let state: LookState
    @State private var catalogue = BaseCatalogue.shared
    @State private var search = ""

    var body: some View {
        let words = search.lowercased().split(separator: " ")
        let shown = catalogue.items.filter { i in words.allSatisfy { i.name.contains($0) || (i.title?.lowercased().contains($0) ?? false) || i.category.contains($0) } }
        let groups = Dictionary(grouping: shown, by: \.category)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TextField("Find a model", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .padding(8)
                List(selection: Binding(get: { state.baseModel }, set: { state.baseModel = $0 })) {
                    ForEach(groups.keys.sorted(), id: \.self) { cat in
                        Section("\(cat.replacingOccurrences(of: "-", with: " ").capitalized) (\(groups[cat]!.count))") {
                            ForEach(groups[cat]!.sorted { $0.name < $1.name }) { i in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(i.title ?? i.name).lineLimit(1)
                                    Text("base:\(i.name) · \((i.triangles[.near] ?? 0).formatted()) triangles").font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .tag(i.name)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .overlay { if catalogue.loading { ProgressView("Reading Bikar's models…") } }
            }
            .frame(width: 260)
            Divider()
            if let n = state.baseModel, let item = catalogue.items.first(where: { $0.name == n }) {
                BaseModelDetail(project: project, state: state, item: item)
            } else {
                ContentUnavailableView("Choose one of Bikar's models", systemImage: "shippingbox",
                                       description: Text("Place it on the map as it is (base:<name>), or copy it into the map to change it."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { catalogue.load() }
    }
}

private struct BaseModelDetail: View {
    let project: MapProject
    let state: LookState
    let item: BaseCatalogue.Item
    @State private var level: MapWad.ModelLevel = .near
    @State private var night = false
    @State private var loaded: LoadedModel?
    @State private var copied: String?

    var body: some View {
        let levels = MapWad.ModelLevel.allCases.filter { item.triangles[$0] != nil }
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                LookTurntable(model: loaded?.model, key: loaded?.key ?? "", night: night)
                HStack {
                    if levels.count > 1 {
                        Picker("Version", selection: $level) {
                            ForEach(levels, id: \.self) { Text(LookModelImport.label($0).capitalized).tag($0) }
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
                    Text(item.title ?? item.name).font(.title3.bold())
                    Text("base:\(item.name)").font(.body.monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
                    PlaceMenu(ref: "base:" + item.name, disabled: project.isReadOnly)
                    Button("Copy into This Map") { copy() }
                        .disabled(project.isReadOnly)
                        .help("Its file (and lighter versions) and its materials become the map's own, to change")
                    if let copied {
                        Button("Copied as \(copied): show it in Models") { state.tab = .models; state.model = copied }.buttonStyle(.borderless).foregroundStyle(.tint)
                    }
                    Divider()
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                        ForEach(levels, id: \.self) { l in
                            GridRow { Text(LookModelImport.label(l).capitalized); Text((item.triangles[l] ?? 0).formatted()).monospacedDigit(); Text("triangles").foregroundStyle(.secondary) }
                        }
                    }
                    LabeledContent("Size", value: String(format: "%.1f × %.1f × %.1f m", item.size.x, item.size.y, item.size.z))
                    if !item.tints.isEmpty {
                        LabeledContent("Tints", value: item.tints.joined(separator: ", "))
                        Text("Colour each copy with props.json's vary (or a scene's tint).").font(.caption).foregroundStyle(.secondary)
                    }
                    if !item.parts.isEmpty { LabeledContent("Parts", value: item.parts.joined(separator: ", ")) }
                    LabeledContent("Kind", value: item.category.replacingOccurrences(of: "-", with: " "))
                }
                .padding(14)
            }
            .frame(width: 260)
        }
        .task(id: "\(item.name)|\(level.rawValue)") {
            let name = item.name, lvl = levels.contains(level) ? level : .near
            loaded = await Task.detached(priority: .userInitiated) { () -> LoadedModel? in
                guard let data = BaseCatalogue.data(name, lvl) else { return nil }
                do {
                    let m = try LookModels.model(data, name: name, materials: LookModels.baseMaterials, far: lvl == .far || lvl == .distant)
                    return LoadedModel(model: m, key: "base:\(name)|\(lvl.rawValue)")
                } catch { return LoadedModel(model: nil, error: "\(error)", key: name) }
            }.value
        }
        .onChange(of: item) { level = .near; copied = nil }
    }

    /// Copies the model into the map: every version of it, the base's materials it uses (whole: a projected picture's
    /// tile and normal map too) and any textures of theirs that aren't Bikar's own (`ModelCopy`). Materials the map
    /// already has are kept; where the map's differs, the copy gets the base's as its own.
    private func copy() {
        guard let base = LookModels.baseRoot else { return }
        let made: ModelCopy.Plan?
        do { made = try ModelCopy.plan(item.name, from: .disk(base), into: .files(project.files)) } catch {
            project.refusal = "Not copied: the map's \(error)."
            return
        }
        guard let plan = made else { return }
        guard project.set(plan.files, action: "Copy \(item.title ?? item.name) into Map") else { return }
        copied = plan.name
    }
}

