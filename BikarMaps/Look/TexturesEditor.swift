import SwiftUI
import UniformTypeIdentifiers
import BikarCore

/// Look's Textures tab: every picture in the map's textures/ as a grid, the budget they take (64 MB decoded, 128
/// files), and for the chosen one its picture, size, where the map uses it, and Replace, Rename, Make Pixel Art and
/// Delete. Pictures dropped on the grid, or added with Add Pictures, go through the import sheet, which fits them to
/// the rules (square, power-of-two sides; a sky picture a strip) and can make them pixel art.
struct TexturesEditor: View {
    let project: MapProject
    let state: LookState
    @Environment(Studio.self) private var studio
    @State private var choosing = false
    @State private var queue: [LookImport] = []
    @State private var replacing: String?
    @State private var confirmDelete: String?
    @State private var renaming: String?
    @State private var newName = ""
    @State private var dropHover = false
    @State private var importError: String?

    private var names: [String] {
        project.files.keys.compactMap { if case .texture(let n)? = MapWad.kind(of: $0) { n } else { nil } }.sorted()
    }
    private static var flagTaken = false
    private var pixelArt: Bool { (project.json("theme.json")?[["pixelArt"]]?.boolValue) ?? false }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TextureBudgetBar(project: project)
                    .padding(12)
                Divider()
                if names.isEmpty {
                    ContentUnavailableView {
                        Label("No textures yet", systemImage: "photo.on.rectangle")
                    } description: {
                        Text("Drop PNG or JPEG pictures here, or add them: for the ground, the road, a sky picture, models' materials and jerseys. Look fits each to the rules and can make it pixel art.")
                    } actions: {
                        Button("Add Pictures…") { choosing = true }.buttonStyle(.borderedProminent).disabled(project.isReadOnly)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 170), spacing: 12)], spacing: 12) {
                            ForEach(names, id: \.self) { n in
                                Button { state.texture = n } label: { TextureTile(project: project, name: n, selected: state.texture == n, pixelArt: pixelArt) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(n)
                                    .accessibilityAddTraits(state.texture == n ? .isSelected : [])
                                    .contextMenu { menu(n) }
                            }
                        }
                        .padding(12)
                    }
                }
                Divider()
                HStack {
                    Button("Add Pictures…", systemImage: "plus") { choosing = true }
                        .disabled(project.isReadOnly)
                        .help("Add PNG or JPEG pictures as textures (or drop them on the grid)")
                    Spacer()
                    Text("Textures are square, 16–1,024 px a side in powers of two (the ground's up to 2,048; a sky picture a strip).")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(8)
            }
            .overlay { if dropHover { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).padding(4) } }
            .dropDestination(for: URL.self) { urls, _ in
                add(urls)
                return !urls.isEmpty
            } isTargeted: { dropHover = $0 && !project.isReadOnly }
            .frame(minWidth: 320, maxWidth: .infinity)
            Divider()
            Group {
                if let n = state.texture, names.contains(n) {
                    TextureDetail(project: project, state: state, name: n, pixelArt: pixelArt,
                                  replace: { replacing = n; choosing = true },
                                  rename: { renaming = n; newName = String(n.dropLast(4)) },
                                  delete: { confirmDelete = n })
                } else {
                    ContentUnavailableView("Choose a texture", systemImage: "photo", description: Text("Its picture, size, and where the map uses it."))
                }
            }
            .frame(width: 300)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.png, .jpeg, .image], allowsMultipleSelection: replacing == nil) { result in
            if case .success(let urls) = result { add(urls, replacing: replacing) }
            replacing = nil
        }
        .onAppear {
            if state.importing { state.importing = false; choosing = true }
            // For screenshots: `-maps-look-import <picture>` opens the import sheet with it.
            if !Self.flagTaken, let path = UserDefaults.standard.string(forKey: "maps-look-import"), !path.hasSuffix(".obj") {
                Self.flagTaken = true
                add([URL(fileURLWithPath: (path as NSString).expandingTildeInPath)])
            }
        }
        .onChange(of: state.importing) { if state.importing { state.importing = false; choosing = true } }
        .sheet(item: Binding(get: { queue.first }, set: { if $0 == nil, !queue.isEmpty { queue.removeFirst() } })) { item in
            TextureImportSheet(project: project, item: item, pixelArtMap: pixelArt,
                               startPixelArt: UserDefaults.standard.bool(forKey: "maps-look-pixel")) { name in
                if let name { state.texture = name }
                queue.removeFirst()
            }
        }
        .alert("Delete \(confirmDelete ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let n = confirmDelete { delete(n) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            let uses = confirmDelete.map { LookPictures.uses(of: $0, in: project.files, texture: true) } ?? []
            Text(uses.isEmpty ? "Nothing in the map uses it." : "The map uses it in \(uses.count) place\(uses.count == 1 ? "" : "s"): " + uses.prefix(4).map(\.text).joined(separator: "; ") + ". Those will need another texture, or the check will fail.")
        }
        .alert("Rename \(renaming ?? "")", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let n = renaming { rename(n, to: newName) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything in the map that names it is changed too.")
        }
        .alert("Couldn't add that picture", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK") { importError = nil }
        } message: { Text(importError ?? "") }
    }

    @ViewBuilder private func menu(_ n: String) -> some View {
        Button("Replace…") { replacing = n; choosing = true }.disabled(project.isReadOnly)
        Button("Rename…") { renaming = n; newName = String(n.dropLast(4)) }.disabled(project.isReadOnly)
        Divider()
        Button("Delete", role: .destructive) { confirmDelete = n }.disabled(project.isReadOnly)
    }

    private func add(_ urls: [URL], replacing: String? = nil) {
        guard !project.isReadOnly else { return }
        var bad: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let image = LookPictures.image(data) else { bad.append(url.lastPathComponent); continue }
            queue.append(LookImport(source: url.deletingPathExtension().lastPathComponent, image: image, replacing: replacing))
        }
        if !bad.isEmpty { importError = "\(bad.joined(separator: ", ")) isn't a picture Look can read (PNG or JPEG)." }
    }

    private func delete(_ n: String) {
        project.set("textures/" + n, nil, action: "Delete Texture")
        if state.texture == n { state.texture = nil }
    }

    private func rename(_ old: String, to raw: String) {
        let stem = LookPictures.name(from: raw)
        let new = stem + ".png"
        guard new != old, MapWad.isName(stem), project.data("textures/" + new) == nil, project.data("textures/" + old) != nil else { return }
        if project.set(LookRename.texture(old, to: new, in: project.files), action: "Rename Texture") { state.texture = new }
    }
}

/// One picture waiting for the import sheet.
struct LookImport: Identifiable {
    let id = UUID()
    /// The file's name, without its extension.
    let source: String
    let image: CGImage
    /// The texture it replaces, if it's a Replace.
    var replacing: String?
}

/// Renaming a texture or a model: its files, and the fields of the map's JSON files that name one (AGENTS.md). Any other
/// text that happens to match is left alone: a model may be called `box`, `forest` or `loop`, and so are a projection, a
/// country and a route.
enum LookRename {
    enum Kind: Sendable { case texture, model }

    /// The changes that rename a texture (`lava.png` to `magma.png`).
    static func texture(_ old: String, to new: String, in files: [String: Data]) -> [String: Data?] {
        var out: [String: Data?] = ["textures/" + old: Data?.none, "textures/" + new: files["textures/" + old]]
        for (path, r) in renamed(.texture, old, new, in: files) { out[path] = r.prettyData }
        return out
    }

    /// The changes that rename a model: each version of it, its bakes for routes (`<name>--<route>`), and its own
    /// materials (`<name>/<material>`).
    static func model(_ old: String, to new: String, in files: [String: Data]) -> [String: Data?] {
        var out: [String: Data?] = [:]
        for (path, data) in files {
            guard case .model(let name, let level)? = MapWad.kind(of: path), let to = renamedModel(name, old, new) else { continue }
            out[path] = .some(nil)
            out["models/" + to + level.rawValue + ".obj"] = data
        }
        for (path, r) in renamed(.model, old, new, in: files) { out[path] = r.prettyData }
        return out
    }

    /// Whether a model called `new` could take the name: neither it nor a bake of it is there.
    static func isFree(_ new: String, in files: [String: Data]) -> Bool {
        !files.keys.contains { if case .model(let n, _)? = MapWad.kind(of: $0) { n == new || MapWad.family(n) == new } else { false } }
    }

    private static func renamedModel(_ name: String, _ old: String, _ new: String) -> String? {
        name == old ? new : name.hasPrefix(old + "--") ? new + name.dropFirst(old.count) : nil
    }

    /// The JSON files a rename changes, changed.
    private static func renamed(_ kind: Kind, _ old: String, _ new: String, in files: [String: Data]) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for (path, d) in files where path.hasSuffix(".json") {
            guard let v = try? JSONValue.parse(d) else { continue }
            var r = replace(v, [], kind, path, old, new)
            if kind == .model { r = keys(r, path, old, new) }
            if r != v { out[path] = r }
        }
        return out
    }

    private static func replace(_ v: JSONValue, _ at: [String], _ kind: Kind, _ file: String, _ old: String, _ new: String) -> JSONValue {
        switch v {
        case .string(let s):
            guard names(kind, at, in: file) else { return v }
            return (kind == .texture ? (s == old ? new : nil) : renamedModel(s, old, new)).map(JSONValue.string) ?? v
        case .array(let a): return .array(a.map { replace($0, at + ["[]"], kind, file, old, new) })
        case .object(let o): return .object(Dictionary(uniqueKeysWithValues: o.map { ($0.key, replace($0.value, at + [$0.key], kind, file, old, new)) }))
        default: return v
        }
    }

    /// The keys that are a model's name: materials.json's `<model>/<material>`, and villages.json's `shops`.
    private static func keys(_ v: JSONValue, _ file: String, _ old: String, _ new: String) -> JSONValue {
        guard case .object(var top) = v else { return v }
        func rename(_ field: String, _ change: (String) -> String) {
            guard case .object(let o)? = top[field] else { return }
            top[field] = .object(Dictionary(o.map { (change($0.key), $0.value) }, uniquingKeysWith: { a, _ in a }))
        }
        switch file {
        case "materials.json": rename("materials") { $0.hasPrefix(old + "/") ? new + $0.dropFirst(old.count) : $0 }
        case "villages.json": rename("shops") { $0 == old ? new : $0 }
        default: break
        }
        return .object(top)
    }

    /// Whether the text at a path in one of a map's JSON files names a texture or a model (`[]` for a list's place, as
    /// in `props`, `[]`, `model`).
    static func names(_ kind: Kind, _ at: [String], in file: String) -> Bool {
        let last = at.last { $0 != "[]" } ?? ""
        switch kind {
        case .texture:
            switch file {
            case "theme.json":
                return ["texture", "normal", "side", "top", "photos", "normals"].contains(last) || at.first == "textures"
            case "materials.json": return at.count == 3 && ["texture", "normal"].contains(last)
            case "landmarks.json": return last == "textures"
            case "signs.json": return at.first == "signs" && last == "plate"
            default: return file.hasPrefix("skins/") && ["jerseyTexture", "jerseyTint"].contains(last)
            }
        case .model:
            switch file {
            case "props.json": return at == ["props", "[]", "model"]
            case "theme.json": return at.count == 2 && at[0] == "plants"
            case "crowds.json": return at.count > 2 && at[0] == "crowds" && ["models", "parked"].contains(last)
            case "life.json": return at.count == 3 && ["movers", "moving", "timelines"].contains(at[0]) && last == "model"
            case "landmarks.json":
                if at.first == "boats" { return true }
                if at.first == "placed" { return ["model", "far"].contains(last) }
                return at.first == "landmarks" && at.count > 2 && (at[2] == "fitted" || at.count == 3 && ["model", "table"].contains(last))
            case "roadside.json": return last == "model"
            case "villages.json": return at.count > 2 && at[0] == "kinds" && ["houses", "lamp", "kerb", "light", "cars"].contains(last)
            case "city-kit.json": return at.count == 2 && ["parts", "traffic"].contains(at[0])
            case "viewpoints.json": return at.count == 3 && last == "model"
            default:
                if file.hasPrefix("scenes/") { return at == ["pieces", "[]", "model"] }
                return file.hasPrefix("skins/") && at.count == 2 && at[0] == "attach"
            }
        }
    }
}

/// The map's textures against their budget: decoded megabytes (the billboards' pictures count too) and files.
struct TextureBudgetBar: View {
    let project: MapProject
    var body: some View {
        let used = LookPictures.decodedBytes(project.files), limit = MapWadLimits.standard.textureBytes
        let count = project.files.keys.filter { if case .texture? = MapWad.kind(of: $0) { true } else { false } }.count
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Textures: \(LookPictures.mb(used)) of \(limit >> 20) MB once decoded").font(.headline)
                Spacer()
                Text("\(count) of \(MapWadLimits.standard.textures) files").foregroundStyle(.secondary)
            }
            ProgressView(value: min(Double(used) / Double(limit), 1))
                .tint(used > limit ? .red : used > limit * 3 / 4 ? .orange : .accentColor)
            if used > limit {
                Text("Over the budget: the app won't draw the textures past it. Make some smaller (a 1,024 px texture takes 4 MB; 512 px takes 1 MB).")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }
}

private struct TextureTile: View {
    let project: MapProject
    let name: String
    let selected: Bool
    let pixelArt: Bool
    var body: some View {
        let data = project.data("textures/" + name)
        let size = data.flatMap(PictureHeader.size)
        let issues = (project.report?.issues ?? []).filter { $0.path.hasPrefix("textures/" + name) }
        VStack(spacing: 4) {
            LookTextureThumb(data: data, pixelArt: pixelArt)
                .aspectRatio(1, contentMode: .fit)
            Text(name).font(.callout).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 4) {
                if let size { Text("\(size.width)×\(size.height)") }
                if !issues.isEmpty { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(issues.contains(where: \.isError) ? .red : .orange) }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(6)
        .background(selected ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .help(name)
    }
}

private struct TextureDetail: View {
    let project: MapProject
    let state: LookState
    let name: String
    let pixelArt: Bool
    let replace: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    @Environment(Studio.self) private var studio
    @State private var pixelSheet = false
    /// Where the map uses it, worked out off the main thread (every JSON file and model is read for it).
    @State private var uses: [LookPictures.Use] = []

    var body: some View {
        let data = project.data("textures/" + name)
        let size = data.flatMap(PictureHeader.size)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LookTextureThumb(data: data, pixelArt: pixelArt || (size?.width ?? 999) <= 128)
                    .aspectRatio(CGFloat(size?.width ?? 1) / CGFloat(max(size?.height ?? 1, 1)), contentMode: .fit)
                    .frame(maxWidth: .infinity)
                Text(name).font(.title3.bold()).textSelection(.enabled)
                if let size {
                    LabeledContent("Size", value: "\(size.width) × \(size.height) px")
                    LabeledContent("Once decoded", value: LookPictures.mb(size.width * size.height * 4))
                }
                LabeledContent("File", value: ByteCountFormatter.string(fromByteCount: Int64(data?.count ?? 0), countStyle: .file))
                LookIssueList(project: project, prefixes: ["textures/" + name])
                Divider()
                Text("Used by").font(.headline)
                if uses.isEmpty {
                    Text("Nothing in the map uses it yet. Choose it for the ground or road in Theme, a material in Materials, or a jersey in Skins.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(uses) { u in
                        Button { go(u) } label: {
                            Label(u.text, systemImage: icon(u.file)).font(.callout).multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.borderless).foregroundStyle(.tint)
                        .help("Show it")
                    }
                }
                Divider()
                HStack {
                    Button("Replace…", action: replace).help("Put another picture in its place, under the same name")
                    Button("Rename…", action: rename)
                }
                HStack {
                    Button("Make Pixel Art…") { pixelSheet = true }.help("Redraw it with fewer, bigger pixels and fewer colours")
                    Spacer()
                    Button("Delete", role: .destructive, action: delete)
                }
            }
            .disabled(project.isReadOnly)
            .padding(14)
        }
        .task(id: "\(project.revision)|\(name)") {
            let files = project.files, name = name
            let found = await Task.detached(priority: .userInitiated) { LookPictures.uses(of: name, in: files, texture: true) }.value
            if !Task.isCancelled { uses = found }
        }
        .sheet(isPresented: $pixelSheet) {
            if let data, let image = LookPictures.image(data) {
                TextureImportSheet(project: project, item: LookImport(source: String(name.dropLast(4)), image: image, replacing: name),
                                   pixelArtMap: pixelArt, startPixelArt: true) { _ in pixelSheet = false }
            }
        }
    }

    private func icon(_ file: String) -> String {
        switch MapWad.kind(of: file) {
        case .theme?: "sun.haze"
        case .materials?: "swatchpalette"
        case .skin?: "tshirt"
        case .model?: "cube"
        default: "doc"
        }
    }

    /// Opens where a use is.
    private func go(_ u: LookPictures.Use) {
        switch MapWad.kind(of: u.file) {
        case .theme?:
            if u.at.hasPrefix("zones["), let close = u.at.firstIndex(of: "]"), let i = Int(u.at[u.at.index(u.at.startIndex, offsetBy: 6)..<close]) {
                state.tab = .zones; state.zone = i
            } else { state.tab = .theme }
        case .materials?:
            state.tab = .materials
            if u.at.hasPrefix("materials.") { state.material = String(u.at.dropFirst(10).split(separator: ".").first ?? "") }
        case .skin(let n)?: state.tab = .skins; state.skin = n
        case .model(let n, _)?: state.tab = .models; state.model = n
        default: studio.show(StudioFocus(path: u.file), in: .check)
        }
    }
}

// MARK: - The import sheet

/// Fits a picture to a map's rules and adds it: a name, what it's for (a texture, the ground's, a sky picture), its
/// size, how a picture that isn't square is made square, and pixel art; the result beside the original, and what it
/// takes from the budget.
struct TextureImportSheet: View {
    let project: MapProject
    let item: LookImport
    var pixelArtMap = false
    var startPixelArt = false
    let done: (String?) -> Void

    enum Use: String, CaseIterable, Identifiable {
        case texture, ground, sky
        var id: String { rawValue }
        var title: String {
            switch self {
            case .texture: "A texture (models, road, jerseys)"
            case .ground: "The ground's texture (up to 2,048 px)"
            case .sky: "A sky picture (a strip round the horizon)"
            }
        }
    }

    @State private var name = ""
    @State private var use: Use = .texture
    @State private var side = 512
    @State private var skyWidth = 1024
    @State private var skyHeight = 128
    @State private var fit: LookPictures.Fit = .crop
    @State private var pixel = false
    @State private var pixels = 64
    @State private var colours = 16
    @State private var turnOnPixelArt = true
    @State private var result: CGImage?
    @State private var resultPNG: Data?
    @State private var working = false
    /// Goes up with each picture made, so an earlier, slower one can't take a later one's place.
    @State private var renders = 0

    private var stem: String { LookPictures.name(from: name) }
    private var fileName: String { item.replacing ?? stem + ".png" }
    private var taken: Bool { item.replacing == nil && project.data("textures/" + fileName) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.replacing == nil ? "Add a Texture" : "Replace \(item.replacing!)").font(.title2.bold())
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 6) {
                    pictureView(item.image, pixel: false).frame(width: 170, height: 170)
                    Text("Original, \(item.image.width) × \(item.image.height) px").font(.caption).foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.right").font(.title2).foregroundStyle(.secondary).padding(.top, 75)
                VStack(spacing: 6) {
                    ZStack {
                        if let result { pictureView(result, pixel: pixel || side <= 128) } else { ProgressView() }
                    }
                    .frame(width: 170, height: 170)
                    Text(outputSize).font(.caption).foregroundStyle(.secondary)
                }
            }
            Form {
                if item.replacing == nil {
                    LabeledContent("Name") { TextField("Name", text: $name).multilineTextAlignment(.trailing) }
                    if taken { Text("A texture called \(fileName) is already in the map: choose another name.").font(.caption).foregroundStyle(.red) }
                    else { Text("Saved as textures/\(fileName)").font(.caption).foregroundStyle(.secondary) }
                }
                Picker("For", selection: $use) { ForEach(Use.allCases) { Text($0.title).tag($0) } }
                if use == .sky {
                    Picker("Width", selection: $skyWidth) { ForEach([256, 512, 1024, 2048], id: \.self) { Text("\($0) px").tag($0) } }
                    Picker("Height", selection: $skyHeight) { ForEach([16, 32, 64, 128, 256, 512, 1024].filter { $0 <= skyWidth }, id: \.self) { Text("\($0) px").tag($0) } }
                } else {
                    Picker("Size", selection: $side) {
                        ForEach([16, 32, 64, 128, 256, 512, 1024] + (use == .ground ? [2048] : []), id: \.self) { s in
                            Text("\(s) × \(s) px").tag(s)
                        }
                    }
                    if item.image.width != item.image.height {
                        Picker("Not square", selection: $fit) { ForEach(LookPictures.Fit.allCases) { Text($0.title).tag($0) } }
                    }
                }
                Toggle("Make it pixel art", isOn: $pixel)
                if pixel {
                    Picker("Pixels across", selection: $pixels) { ForEach([16, 24, 32, 48, 64, 96, 128], id: \.self) { Text("\($0)").tag($0) } }
                    Picker("Colours", selection: $colours) {
                        Text("All of them").tag(0)
                        ForEach([4, 8, 12, 16, 24, 32, 64], id: \.self) { Text("\($0)").tag($0) }
                    }
                    if !pixelArtMap {
                        Toggle("Turn on Pixel art for the whole map (hard pixels close to)", isOn: $turnOnPixelArt)
                    }
                }
                LabeledContent("Takes") { Text(budgetText).foregroundStyle(overBudget ? .red : .secondary) }
            }
            .formStyle(.grouped)
            .frame(minHeight: 380)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { done(nil) }.keyboardShortcut(.cancelAction)
                Button(item.replacing == nil ? "Add" : "Replace") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(resultPNG == nil || taken || stem.isEmpty || working)
            }
        }
        .padding(20)
        .frame(width: 580, height: 720)
        .onAppear {
            name = item.replacing.map { String($0.dropLast(4)) } ?? LookPictures.unique(LookPictures.name(from: item.source), taken: Set(project.files.keys.compactMap {
                if case .texture(let n)? = MapWad.kind(of: $0) { String(n.dropLast(4)) } else { nil }
            }))
            side = LookPictures.powerOfTwo(near: max(item.image.width, item.image.height))
            if item.image.width >= item.image.height * 3 {
                use = .sky
                skyWidth = LookPictures.powerOfTwo(near: item.image.width, cap: 2048)
                skyHeight = max(16, min(LookPictures.powerOfTwo(near: item.image.height), skyWidth / 2))
            }
            if let r = item.replacing, let d = project.data("textures/" + r), let s = PictureHeader.size(d) {
                if s.width != s.height { use = .sky; skyWidth = s.width; skyHeight = s.height } else { side = s.width; if s.width > 1024 { use = .ground } }
            }
            pixel = startPixelArt
            if startPixelArt { pixels = min(64, side); colours = 16 }
            render()
        }
        .onChange(of: settings) { render() }
    }

    private var settings: [Int] { [Use.allCases.firstIndex(of: use)!, side, skyWidth, skyHeight, LookPictures.Fit.allCases.firstIndex(of: fit)!, pixel ? 1 : 0, pixels, colours] }

    private var outSize: (Int, Int) { use == .sky ? (skyWidth, skyHeight) : (side, side) }
    private var outputSize: String { "\(outSize.0) × \(outSize.1) px" + (pixel ? ", \(pixels) pixels across" : "") }

    private var newBytes: Int { outSize.0 * outSize.1 * 4 }
    private var total: Int {
        var t = LookPictures.decodedBytes(project.files) + newBytes
        if let r = item.replacing, let d = project.data("textures/" + r), let s = PictureHeader.size(d) { t -= s.width * s.height * 4 }
        return t
    }
    private var overBudget: Bool { total > MapWadLimits.standard.textureBytes }
    private var budgetText: String {
        "\(LookPictures.mb(newBytes)) once decoded; the map's textures come to \(LookPictures.mb(total)) of \(MapWadLimits.standard.textureBytes >> 20) MB"
    }

    private func pictureView(_ image: CGImage, pixel: Bool) -> some View {
        ZStack {
            LookCheckerboard()
            Image(uiImage: UIImage(cgImage: image)).resizable().interpolation(pixel ? .none : .medium).aspectRatio(contentMode: .fit)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }

    private func render() {
        working = true
        renders += 1
        let render = renders
        let image = item.image, (w, h) = outSize, fit = self.fit, pixel = self.pixel, pixels = self.pixels, colours = self.colours, sky = use == .sky
        Task {
            let out = await Task.detached(priority: .userInitiated) { () -> (CGImage?, Data?) in
                var img: CGImage?
                if pixel {
                    if sky {
                        // A strip: as many pixels across as its shape allows.
                        let across = max(16, pixels * w / max(h, 1))
                        if let small = LookPictures.resize(image, width: across, height: pixels, fit: .stretch) {
                            var px = LookPictures.rgba(small)
                            if colours > 0 { LookPictures.quantise(&px, colours: colours) }
                            img = LookPictures.makeImage(px, width: across, height: pixels).flatMap { LookPictures.resize($0, width: w, height: h, fit: .stretch, smooth: false) }
                        }
                    } else if let square = LookPictures.resize(image, width: max(w, pixels), height: max(w, pixels), fit: fit) {
                        img = LookPictures.pixelArt(square, pixels: min(pixels, w), colours: colours, side: w)
                    }
                } else {
                    img = LookPictures.resize(image, width: w, height: h, fit: sky ? .stretch : fit)
                }
                return (img, img.flatMap(LookPictures.png))
            }.value
            guard render == renders else { return }
            result = out.0
            resultPNG = out.1
            working = false
        }
    }

    private func save() {
        guard let png = resultPNG, !project.isReadOnly else { return }
        var changes: [String: Data?] = ["textures/" + fileName: png]
        if pixel, !pixelArtMap, turnOnPixelArt {
            var theme = project.json("theme.json") ?? .object([:])
            theme.set(["pixelArt"], .bool(true))
            changes["theme.json"] = theme.prettyData
        }
        guard project.set(changes, action: item.replacing == nil ? "Add Texture" : "Replace Texture") else { done(nil); return }
        done(fileName)
    }
}
