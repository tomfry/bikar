import SwiftUI
import UniformTypeIdentifiers
import BikarCore
import BikarEngine

/// The file types Look reads models from.
extension UTType {
    static let objModel = UTType(filenameExtension: "obj") ?? .data
    static let mtlMaterials = UTType(filenameExtension: "mtl") ?? .data
}

/// Look's Models tab: the map's own models with their triangles (full, far, mid and distant) against the limits, a
/// turntable of the chosen one at any of its versions, where the map uses it, and Import, Add a Lighter Version,
/// Rename, Delete and "Place on the Map".
struct ModelsEditor: View {
    let project: MapProject
    let state: LookState
    @Environment(Studio.self) private var studio
    @State private var importing = false
    @State private var lighterFor: String?
    /// Replacing this model's file (and any versions chosen with it).
    @State private var replacingModel: String?
    @State private var plan: ImportPlan?
    @State private var confirmDelete: String?
    @State private var renaming: String?
    @State private var newName = ""
    @State private var dropHover = false

    struct ImportPlan: Identifiable {
        let id = UUID()
        var models: [LookModelImport.Planned]
        var mtl: [String: LookModelImport.MTLMaterial]
        /// Adding lighter versions to this model, rather than new models.
        var into: String?
        /// Replacing `into` (its full version too), rather than adding lighter versions to it.
        var replace = false
    }

    private var names: [String] {
        project.files.keys.compactMap { if case .model(let n, .near)? = MapWad.kind(of: $0) { n } else { nil } }.sorted()
    }
    private static var flagTaken = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ModelsHeader(project: project).padding(10)
                Divider()
                List(selection: Binding(get: { state.model }, set: { state.model = $0 })) {
                    ForEach(names, id: \.self) { n in
                        ModelRow(project: project, name: n).tag(n)
                    }
                }
                .listStyle(.sidebar)
                .contextMenu(forSelectionType: String.self) { sel in
                    if let n = sel.first { menu(n) }
                }
                .onKeyPress(.delete) {
                    guard !project.isReadOnly, let n = state.model else { return .ignored }
                    confirmDelete = n
                    return .handled
                }
                .overlay {
                    if names.isEmpty {
                        ContentUnavailableView {
                            Label("No models yet", systemImage: "cube")
                        } description: {
                            Text("Import OBJ models (from Blender: File › Export › Wavefront OBJ), copy one in from Your Models, or copy one of Bikar's own from Bikar's Models to change it.")
                        } actions: {
                            Button("Import OBJ…") { importing = true }.buttonStyle(.borderedProminent).disabled(project.isReadOnly)
                        }
                    }
                }
                Divider()
                HStack(spacing: 4) {
                    Button { importing = true } label: { Image(systemName: "plus").accessibilityLabel("Import OBJ models") }
                        .buttonStyle(.borderless).help("Import OBJ models (choose a model's .far, .mid and .distant files and its .mtl with it)")
                        .disabled(project.isReadOnly)
                    Button { if let n = state.model { confirmDelete = n } } label: { Image(systemName: "minus").accessibilityLabel("Delete the model and its lighter versions") }
                        .buttonStyle(.borderless).help("Delete the model and its lighter versions")
                        .disabled(project.isReadOnly || state.model == nil)
                    Spacer()
                    Button("Your Models") { state.tab = .yours }.buttonStyle(.borderless).help("Models of yours, shared with Bikar Models, to copy in")
                    Button("Bikar's Models") { state.tab = .catalogue }.buttonStyle(.borderless).help("Models that come with Bikar")
                }
                .padding(8)
            }
            .frame(width: 260)
            .overlay { if dropHover { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).padding(4) } }
            .dropDestination(for: URL.self) { urls, _ in
                prepare(urls, into: nil)
                return !urls.isEmpty
            } isTargeted: { dropHover = $0 && !project.isReadOnly }
            Divider()
            if let n = state.model, names.contains(n) {
                ModelDetail(project: project, state: state, name: n,
                            addLighter: { lighterFor = n; importing = true },
                            replace: { replacingModel = n; importing = true },
                            rename: { renaming = n; newName = n },
                            delete: { confirmDelete = n })
            } else {
                ContentUnavailableView("Choose a model", systemImage: "cube", description: Text("It turns on a turntable here, with its triangles and where the map uses it."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.objModel, .mtlMaterials], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { prepare(urls, into: lighterFor ?? replacingModel, replace: replacingModel != nil) }
            lighterFor = nil
            replacingModel = nil
        }
        .onAppear {
            // For screenshots: `-maps-look-import <file.obj>` opens the import sheet with it (and its lighter versions and
            // .mtl beside it).
            if !Self.flagTaken, let path = UserDefaults.standard.string(forKey: "maps-look-import"), path.hasSuffix(".obj") {
                Self.flagTaken = true
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let dir = url.deletingLastPathComponent(), stem = url.deletingPathExtension().lastPathComponent
                let near = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
                prepare(near.filter { $0.hasPrefix(stem + ".") && ($0.hasSuffix(".obj") || $0.hasSuffix(".mtl")) }.map { dir.appendingPathComponent($0) }, into: nil)
            }
        }
        .sheet(item: $plan) { p in
            ModelImportSheet(project: project, plan: p) { added in
                plan = nil
                if let added { state.model = added }
            }
        }
        .alert("Delete \(confirmDelete ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let n = confirmDelete { delete(n) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            let uses = confirmDelete.map { LookPictures.uses(of: $0, in: project.files) } ?? []
            Text("Its file and its lighter versions go." + (uses.isEmpty ? "" : " The map names it in \(uses.count) place\(uses.count == 1 ? "" : "s") (\(uses.prefix(3).map(\.text).joined(separator: "; "))): those will need another model, or the check will fail."))
        }
        .alert("Rename \(renaming ?? "")", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let n = renaming { rename(n, to: newName) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Its lighter versions, and everything in the map that names it, are renamed too.") }
    }

    @ViewBuilder private func menu(_ n: String) -> some View {
        PlaceMenu(ref: n, disabled: project.isReadOnly)
        Divider()
        Button("Replace…") { replacingModel = n; importing = true }.disabled(project.isReadOnly)
        Button("Add a Lighter Version…") { lighterFor = n; importing = true }.disabled(project.isReadOnly)
        Button("Rename…") { renaming = n; newName = n }.disabled(project.isReadOnly)
        Button("Delete", role: .destructive) { confirmDelete = n }.disabled(project.isReadOnly)
    }

    /// Reads the chosen files and opens the import sheet with what they hold.
    private func prepare(_ urls: [URL], into: String?, replace: Bool = false) {
        guard !project.isReadOnly else { return }
        var sources: [LookModelImport.Source] = []
        var mtl: [String: LookModelImport.MTLMaterial] = [:]
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            switch url.pathExtension.lowercased() {
            case "obj":
                var name = url.lastPathComponent
                // A lighter version for a model: named for it whatever the file's called (with its level kept if given).
                if let into {
                    let (_, level) = LookModelImport.level(of: String(name.dropLast(4)))
                    name = into + (level == .near && !replace ? ".far" : level.rawValue) + ".obj"
                }
                sources.append(.init(name: name, data: data))
            case "mtl": mtl.merge(LookModelImport.mtl(data)) { a, _ in a }
            default: continue
            }
        }
        guard !sources.isEmpty else { return }
        let taken = into == nil ? Set(names) : []
        plan = ImportPlan(models: LookModelImport.plan(sources, taken: taken), mtl: mtl, into: into, replace: replace)
    }

    private func delete(_ n: String) {
        var changes: [String: Data?] = [:]
        for level in MapWad.ModelLevel.allCases { let p = "models/" + LookModels.file(n, level); if project.data(p) != nil { changes[p] = .some(nil) } }
        project.set(changes, action: "Delete Model")
        if state.model == n { state.model = nil }
    }

    private func rename(_ old: String, to raw: String) {
        let new = LookPictures.name(from: raw)
        guard new != old, MapWad.isName(new), LookRename.isFree(new, in: project.files) else { return }
        if project.set(LookRename.model(old, to: new, in: project.files), action: "Rename Model") { state.model = new }
    }
}

/// "Place on the Map": hands the model to Plan or Street View, whose "add a model" tool starts with it.
struct PlaceMenu: View {
    /// props.json's reference: `base:<name>`, or a bare name for the map's own.
    let ref: String
    var disabled = false
    @Environment(Studio.self) private var studio
    var body: some View {
        Menu {
            Button("In Plan (from above)") { place(.plan) }
            Button("In Street View (in 3D)") { place(.street) }
        } label: {
            Label("Place on the Map", systemImage: "mappin.and.ellipse")
        }
        .disabled(disabled)
        .help(disabled ? "This map is read-only: edit a copy to place models" : "Switch to Plan or Street View and click where it goes")
    }

    private func place(_ mode: WorkspaceMode) { Self.place(ref, in: mode, studio: studio) }

    /// Hands `ref` to Plan or Street View, whose "add a model" tool starts with it (`Studio.modelToPlace`).
    static func place(_ ref: String, in mode: WorkspaceMode, studio: Studio) {
        studio.modelToPlace = ref
        studio.show(StudioFocus(), in: mode)
    }
}

private struct ModelsHeader: View {
    let project: MapProject
    var body: some View {
        let families = Set(project.files.keys.compactMap { if case .model(let n, _)? = MapWad.kind(of: $0) { MapWad.family(n) } else { nil } }).count
        let tris = project.report?.triangles.values.reduce(0, +) ?? 0
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(families) of \(MapWadLimits.standard.models) models").font(.headline)
                Spacer()
                Text("\(tris.formatted()) triangles").foregroundStyle(.secondary)
            }
            ProgressView(value: min(Double(families) / Double(MapWadLimits.standard.models), 1))
        }
    }
}

private struct ModelRow: View {
    let project: MapProject
    let name: String
    var body: some View {
        let r = project.report
        let full = r?.triangles[name]
        let far = r?.farTriangles[name]
        let issues = (r?.issues ?? []).filter { $0.path.hasPrefix("models/\(name).") }
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1)
                Text(ModelCounts.line(full: full, far: far, mid: r?.lighterTriangles[name + ".mid"], distant: r?.lighterTriangles[name + ".distant"]))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !issues.isEmpty {
                Image(systemName: issues.contains(where: \.isError) ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(issues.contains(where: \.isError) ? .red : .orange)
                    .help(issues.map(\.message).joined(separator: "\n"))
            }
        }
    }
}

enum ModelCounts {
    static func line(full: Int?, far: Int?, mid: Int?, distant: Int?) -> String {
        var bits: [String] = []
        if let full { bits.append(full.formatted()) }
        if let far { bits.append("far \(far.formatted())") }
        if let mid { bits.append("mid \(mid.formatted())") }
        if let distant { bits.append("distant \(distant.formatted())") }
        if far == nil, (full ?? 0) > 1500 { bits.append("no far version") }
        return bits.joined(separator: " · ")
    }
}

/// The chosen model: its turntable, versions, numbers and uses.
private struct ModelDetail: View {
    let project: MapProject
    let state: LookState
    let name: String
    let addLighter: () -> Void
    var replace: () -> Void = {}
    let rename: () -> Void
    let delete: () -> Void
    @State private var level: MapWad.ModelLevel = .near
    @State private var night = false
    @State private var loaded: LoadedModel?

    var body: some View {
        let levels = MapWad.ModelLevel.allCases.filter { project.data("models/" + LookModels.file(name, $0)) != nil }
        let data = project.data("models/" + LookModels.file(name, levels.contains(level) ? level : .near))
        let matsData = project.data("materials.json")
        let pixelArt = project.json("theme.json")?[["pixelArt"]]?.boolValue ?? false
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    LookTurntable(model: loaded?.model, key: loaded?.key ?? "", textures: loaded?.textures ?? [:], pixelArt: pixelArt, night: night)
                    if let e = loaded?.error {
                        Label(e, systemImage: "exclamationmark.triangle").padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding(10)
                    }
                }
                HStack {
                    if levels.count > 1 {
                        Picker("Version", selection: $level) {
                            ForEach(levels, id: \.self) { Text(LookModelImport.label($0).capitalized).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                        .help("The full model, or the lighter versions drawn further off")
                    }
                    Toggle("Night", isOn: $night).toggleStyle(.button).help("Darken the scene to see what glows")
                    Spacer()
                    Text("Drag to turn · scroll to zoom").font(.caption).foregroundStyle(.secondary)
                }
                .padding(8)
            }
            .frame(minWidth: 280, maxWidth: .infinity)
            Divider()
            ModelInfo(project: project, state: state, name: name, levels: levels, addLighter: addLighter, replace: replace, rename: rename, delete: delete)
                .frame(width: 280)
        }
        .task(id: "\(name)|\(level.rawValue)|\(data?.hashValue ?? 0)|\(matsData?.hashValue ?? 0)") {
            guard let data else { loaded = nil; return }
            let files = project.files
            let lvl = levels.contains(level) ? level : .near
            let key = "\(name)|\(lvl.rawValue)|\(data.hashValue)"
            loaded = await Task.detached(priority: .userInitiated) { LoadedModel.load(data, name: name, level: lvl, files: files, key: key) }.value
        }
        .onChange(of: name) { level = .near }
    }
}

/// A model converted for a turntable, with its textures decoded.
struct LoadedModel: @unchecked Sendable {
    var model: ModelLibrary.Model?
    var textures: [String: CGImage] = [:]
    var error: String?
    var key: String

    static func load(_ data: Data, name: String, level: MapWad.ModelLevel, files: [String: Data], key: String) -> LoadedModel {
        let mats = LookModels.materials(files)
        do {
            let m = try LookModels.model(data, name: name, materials: mats, far: level == .far || level == .distant)
            var tex: [String: CGImage] = [:]
            for part in m.parts { for p in part.pieces { if let t = p.texture, tex[t] == nil, let d = files["textures/" + t], let img = LookPictures.image(d) { tex[t] = img } } }
            return LoadedModel(model: m, textures: tex, key: key)
        } catch {
            return LoadedModel(model: nil, error: "Doesn't read: \(error)", key: key)
        }
    }
}

private struct ModelInfo: View {
    let project: MapProject
    let state: LookState
    let name: String
    let levels: [MapWad.ModelLevel]
    let addLighter: () -> Void
    let replace: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    /// Where the map uses it, worked out off the main thread (every JSON file is read for it).
    @State private var uses: [LookPictures.Use] = []

    var body: some View {
        let listing = ModelInfoFacts.facts(project.data("models/\(name).obj"))
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(name).font(.title3.bold()).textSelection(.enabled)
                PlaceMenu(ref: name, disabled: project.isReadOnly)
                AddToYourModels(project: project, name: name)
                LookIssueList(project: project, prefixes: levels.map { "models/" + LookModels.file(name, $0) })
                if project.report?.offGround[name] != nil {
                    FeetOnTheGroundButton(project: project, model: name)
                }
                Text("Triangles").font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                    ForEach(MapWad.ModelLevel.allCases, id: \.self) { l in
                        GridRow {
                            Text(LookModelImport.label(l).capitalized)
                            if let t = triangles(l) {
                                Text(t.formatted()).monospacedDigit()
                                Text("of \((l == .near || l == .hi ? 50_000 : 5_000).formatted())").foregroundStyle(.secondary)
                            } else {
                                Text("—").foregroundStyle(.tertiary)
                                Text(l == .far ? "Drawn in full far off" : "").foregroundStyle(.secondary).font(.caption)
                            }
                        }
                    }
                }
                Button("Add a Lighter Version…", action: addLighter)
                    .help("A .far version (a tenth of the full one's triangles) is drawn from about 400 m off; .mid and .distant where Bikar draws many (crowds, trees)")
                if let f = listing {
                    Divider()
                    LabeledContent("Size", value: String(format: "%.1f × %.1f × %.1f m", f.size.x, f.size.y, f.size.z))
                    if !f.tints.isEmpty { LabeledContent("Tints", value: f.tints.joined(separator: ", ")) }
                    if !f.parts.isEmpty { LabeledContent("Parts", value: f.parts.joined(separator: ", ")) }
                    if !f.materials.isEmpty {
                        Text("Materials").font(.headline)
                        FlowLinks(items: f.materials) { m in state.tab = .materials; state.material = m }
                    }
                }
                Divider()
                Text("Used by").font(.headline)
                if uses.isEmpty {
                    Text("Nothing places it yet.").foregroundStyle(.secondary).font(.callout)
                } else {
                    ForEach(uses.prefix(12)) { u in Text(u.text).font(.callout).foregroundStyle(.secondary) }
                    if uses.count > 12 { Text("and \(uses.count - 12) more").font(.caption).foregroundStyle(.tertiary) }
                }
                Divider()
                HStack {
                    Button("Replace…", action: replace).help("Put another OBJ in its place, under the same name (choose its lighter versions with it)")
                    Button("Rename…", action: rename)
                    Spacer()
                    Button("Delete", role: .destructive, action: delete)
                }
                .disabled(project.isReadOnly)
            }
            .padding(14)
        }
        .task(id: "\(project.revision)|\(name)") {
            let files = project.files, name = name
            let found = await Task.detached(priority: .userInitiated) { LookPictures.uses(of: name, in: files) }.value
            if !Task.isCancelled { uses = found }
        }
    }

    private func triangles(_ l: MapWad.ModelLevel) -> Int? {
        let r = project.report
        switch l {
        case .near: return r?.triangles[name]
        case .far: return r?.farTriangles[name]
        case .mid: return r?.lighterTriangles[name + ".mid"]
        case .distant: return r?.lighterTriangles[name + ".distant"]
        case .hi: return r?.hiTriangles[name]
        }
    }
}

/// A model's size, tints, named parts and materials, from its file.
enum ModelInfoFacts {
    struct Facts {
        var size: SIMD3<Float>
        var tints: [String]
        var parts: [String]
        var materials: [String]
    }
    static func facts(_ data: Data?) -> Facts? {
        guard let data, let obj = try? OBJModel.read(data) else { return nil }
        let b = obj.bounds
        var counts: [String: Int] = [:]
        for p in obj.parts { if let n = p.name { counts[n, default: 0] += 1 } }
        return Facts(size: b.hi - b.lo, tints: obj.materials.filter(ModelMaterials.isTint).sorted(),
                     parts: counts.keys.sorted().map { counts[$0]! > 1 ? "\($0) ×\(counts[$0]!)" : $0 },
                     materials: obj.materials.sorted())
    }
}

/// A wrapping row of link buttons.
struct FlowLinks: View {
    let items: [String]
    let action: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(items, id: \.self) { m in Button(m) { action(m) }.buttonStyle(.borderless).foregroundStyle(.tint) }
        }
    }
}

// MARK: - The import sheet

private struct ModelImportSheet: View {
    let project: MapProject
    let plan: ModelsEditor.ImportPlan
    let done: (String?) -> Void
    @State private var models: [LookModelImport.Planned] = []
    @State private var addMaterials = true

    var body: some View {
        let existing = Set((project.json("materials.json")?[["materials"]]?.objectValue ?? [:]).keys)
        let mats = LookModelImport.materials(for: models, mtl: plan.mtl, existing: existing)
        let taken = Set(project.files.keys.compactMap { if case .model(let n, .near)? = MapWad.kind(of: $0) { n } else { nil } })
        VStack(alignment: .leading, spacing: 14) {
            Text(plan.into == nil ? "Import Models" : plan.replace ? "Replace \(plan.into!)" : "Add a Lighter Version to \(plan.into!)").font(.title2.bold())
            List {
                ForEach($models) { $m in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: m.ok || plan.into != nil ? "cube" : "xmark.octagon.fill").foregroundStyle(m.problems.isEmpty ? Color.secondary : .red)
                            if plan.into == nil {
                                TextField("Name", text: $m.name).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                                if !MapWad.isName(m.name) { Text("a–z, 0–9, - and _").font(.caption).foregroundStyle(.red) }
                                else if taken.contains(m.name) { Text("already in the map").font(.caption).foregroundStyle(.red) }
                            } else {
                                Text(m.name).font(.headline)
                            }
                        }
                        Text(MapWad.ModelLevel.allCases.compactMap { l in m.triangles[l].map { "\(LookModelImport.label(l)) \($0.formatted()) triangles" } }.joined(separator: " · "))
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        if m.size != .zero { Text(String(format: "%.1f × %.1f × %.1f m (x across, y up, z front to back)", m.size.x, m.size.y, m.size.z)).font(.caption).foregroundStyle(.secondary) }
                        ForEach(m.problems, id: \.self) { Text($0).font(.caption).foregroundStyle(.red) }
                        ForEach(m.notes, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                    }
                    .padding(.vertical, 4)
                }
            }
            .frame(minHeight: 180)
            if !mats.isEmpty {
                Toggle("Add \(mats.count) material\(mats.count == 1 ? "" : "s") from the .mtl file (\(mats.keys.sorted().prefix(5).joined(separator: ", "))\(mats.count > 5 ? "…" : ""))", isOn: $addMaterials)
            }
            Text("Models are in metres, +y up, their front facing −z (north at yaw 0), their origin on the ground. Blender's OBJ export writes this.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { done(nil) }.keyboardShortcut(.cancelAction)
                Button(plan.into == nil ? "Import" : plan.replace ? "Replace" : "Add") { save(mats) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave(taken))
            }
        }
        .padding(20)
        .frame(width: 560, height: 480)
        .onAppear { models = plan.models }
    }

    private func canSave(_ taken: Set<String>) -> Bool {
        if plan.replace { return models.contains(where: \.ok) }
        if plan.into != nil { return models.contains { !$0.versions.isEmpty && $0.problems.filter { !$0.hasPrefix("Only lighter") }.isEmpty } }
        let good = models.filter(\.ok)
        return !good.isEmpty && good.allSatisfy { MapWad.isName($0.name) && !taken.contains($0.name) } && Set(good.map(\.name)).count == good.count
    }

    private func save(_ mats: [String: JSONValue]) {
        var changes: [String: Data?] = [:]
        if let into = plan.into {
            // Lighter versions only: the full model stays.
            for m in models { for (level, data) in m.versions where level != .near || plan.replace { changes["models/" + LookModels.file(into, level)] = data } }
        } else {
            for m in models where m.ok { for (path, data) in m.files(named: m.name) { changes[path] = data } }
        }
        if addMaterials, !mats.isEmpty {
            var v = project.json("materials.json") ?? .object(["materials": .object([:])])
            for (k, m) in mats { v.set(["materials", .key(k)], m) }
            changes["materials.json"] = v.prettyData
        }
        guard !changes.isEmpty else { done(nil); return }
        guard project.set(changes, action: plan.into == nil ? "Import Models" : plan.replace ? "Replace Model" : "Add Lighter Version") else { done(nil); return }
        done(plan.into ?? models.first(where: \.ok)?.name)
    }
}
