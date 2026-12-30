import SwiftUI
import BikarCore

/// The map's files: a list by folder with sizes, and a quick look at the one selected (a picture, a JSON file's text,
/// a model's facts and text), with the issues in it.
struct CheckFiles: View {
    let model: CheckModel
    @State private var search = ""

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 300)
            Divider()
            Group {
                if let path = model.selectedFile, let data = model.project.data(path) {
                    FilePreview(model: model, path: path, data: data)
                        .id(path)
                } else {
                    ContentUnavailableView("Pick a file", systemImage: "doc.text.magnifyingglass",
                                           description: Text("Choose one of the map's files on the left to look inside it."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var list: some View {
        let files = model.project.files
        let paths = files.keys.sorted().filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        let folders = ["", "models", "textures", "skins", "scenes", "billboards"]
        let issueFiles = Dictionary(grouping: model.report?.issues ?? []) { IssueLocation.of($0.path).file ?? "" }
        return VStack(spacing: 0) {
            TextField("Filter the files", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(8)
            ScrollViewReader { proxy in
            List(selection: Binding(get: { model.selectedFile }, set: { model.selectedFile = $0 })) {
                ForEach(folders, id: \.self) { folder in
                    let inFolder = paths.filter { folder.isEmpty ? !$0.contains("/") : $0.hasPrefix(folder + "/") }
                    if !inFolder.isEmpty {
                        Section {
                            ForEach(inFolder, id: \.self) { p in
                                FileRow(path: p, bytes: files[p]?.count ?? 0, issues: issueFiles[p] ?? [])
                                    .tag(p)
                                    .id(p)
                                    .contextMenu {
                                        Button("Copy Path") { UIPasteboard.general.string = p }
                                        if let target = editTarget(p) { Button(target.title) { model.go(target) } }
                                    }
                            }
                        } header: {
                            let total = inFolder.reduce(0) { $0 + (files[$1]?.count ?? 0) }
                            HStack {
                                Text(folder.isEmpty ? "The map" : folder + "/")
                                Spacer()
                                Text("\(inFolder.count) · \(bytesText(total))").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .onAppear {
                // A file chosen elsewhere ("Show File"): bring it into view.
                if let f = model.selectedFile { Task { try? await Task.sleep(for: .milliseconds(300)); proxy.scrollTo(f, anchor: .center) } }
            }
            .onChange(of: model.selectedFile) { _, f in if let f { withAnimation { proxy.scrollTo(f, anchor: .center) } } }
            }
            Divider()
            HStack {
                Text("\(files.count) files · \(bytesText(files.values.reduce(0) { $0 + $1.count }))")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(8)
        }
    }

    /// Where a file is changed, when another mode changes it.
    private func editTarget(_ p: String) -> IssueTarget? {
        switch IssueTarget.of(.warning(p, ""), file: model.report?.file, props: model.analysis?.props) {
        case .files, .none: return nil
        case let t: return t
        }
    }
}

struct FileRow: View {
    let path: String
    let bytes: Int
    let issues: [MapIssue]

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            if issues.contains(where: \.isError) {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red).help("\(issues.filter(\.isError).count) error(s) in this file")
            } else if !issues.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("\(issues.count) warning(s) in this file")
            }
            Text(bytesText(bytes)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private var symbol: String {
        if path.hasSuffix(".obj") { return "cube" }
        if path.hasSuffix(".png") || path.hasSuffix(".jpg") { return "photo" }
        if path == MapWad.signaturesEntry { return "signature" }
        if path.hasPrefix("skins/") { return "tshirt" }
        return "curlybraces"
    }
}

/// A quick look inside one file.
struct FilePreview: View {
    let model: CheckModel
    let path: String
    let data: Data
    @State private var text: String?
    @State private var obj: OBJSummary?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            let issues = (model.report?.issues ?? []).filter { IssueLocation.of($0.path).file == path }
            if !issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(issues.prefix(6).enumerated()), id: \.offset) { _, i in
                        IssueRow(issue: i, target: model.target(i), project: model.project) { model.go($0) }
                    }
                    if issues.count > 6 {
                        Button("All \(issues.count) issues in this file…") { model.tab = .issues }.buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider()
            }
            content
        }
        .task(id: path) { await load() }
    }

    private var isPicture: Bool { path.hasSuffix(".png") || path.hasSuffix(".jpg") }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(path).font(.title3.bold()).textSelection(.enabled)
                Text(facts).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if let target = editTarget {
                Button(target.title) { model.go(target) }
            }
            CopyButton(text: path, label: "Copy Path")
        }
        .padding(16)
    }

    private var editTarget: IssueTarget? {
        switch IssueTarget.of(.warning(path, ""), file: model.report?.file, props: model.analysis?.props) {
        case .files, .none: return nil
        case let t: return t
        }
    }

    private var facts: String {
        var bits = [bytesText(data.count), kindName]
        if isPicture, let (w, h) = PictureHeader.size(data) { bits.append("\(w) × \(h) px") }
        if let obj { bits.append("\(obj.triangles.formatted()) triangles") }
        return bits.joined(separator: " · ")
    }

    private var kindName: String {
        switch MapWad.kind(of: path) {
        case .map?: "The map: its world and routes"
        case .theme?: "The look: sky, light, fog, ground, road, water, music"
        case .props?: "Where the models go"
        case .materials?: "How models are drawn"
        case .cast?: "The bots who ride the map"
        case .preview?: "The map's card"
        case .signatures?: "Who signed it"
        case .heights?: "The ground's heights"
        case .roadside?: "Scenes along every road"
        case .villages?: "How the villages are built"
        case .life?: "What moves"
        case .structures?: "What the roads build by rule"
        case .landmarks?: "The landmarks"
        case .cityKit?: "How the city is raised"
        case .signs?: "How the signs are drawn"
        case .viewpoints?: "Viewpoints and picnic spots"
        case .chart?: "The drawn map"
        case .chartPicture?: "The drawn map's picture"
        case .crowds?: "The map's own crowd"
        case .model(_, let level)?: level == .near ? "A model" : "A model's \(level.rawValue.dropFirst()) version"
        case .texture?: "A texture"
        case .skin?: "A rider kit"
        case .scene?: "A scene: models laid out together"
        case .billboard?: "A billboard's picture"
        case nil: "Not part of a map"
        }
    }

    @ViewBuilder private var content: some View {
        if isPicture {
            PictureThumb(data: data, key: path + "-files-\(data.count)", maxPixel: 1600)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if path.hasSuffix(".obj") {
            VStack(alignment: .leading, spacing: 0) {
                if let obj { objFacts(obj).padding(.horizontal, 16).padding(.bottom, 10) }
                Divider()
                textView
            }
        } else {
            textView
        }
    }

    @ViewBuilder private var textView: some View {
        if let text {
            FileTextView(text: text)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func objFacts(_ o: OBJSummary) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
            GridRow {
                Text("Size").foregroundStyle(.secondary)
                Text(String(format: "%.1f m across × %.1f m up × %.1f m front to back", o.size.x, o.size.y, o.size.z))
            }
            GridRow {
                Text("Parts").foregroundStyle(.secondary)
                Text(o.parts.isEmpty ? "One piece" : o.parts.joined(separator: ", ")).lineLimit(2)
            }
            GridRow {
                Text("Materials").foregroundStyle(.secondary)
                Text(o.materials.isEmpty ? "Vertex colours only" : o.materials.joined(separator: ", ")).lineLimit(2)
            }
            if let error = o.error {
                GridRow {
                    Text("Problem").foregroundStyle(.secondary)
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .font(.callout)
    }

    /// A file's text, decoded off the main thread (a big map.json is megabytes).
    private func load() async {
        guard !isPicture else { return }
        let d = data, isOBJ = path.hasSuffix(".obj"), isPNG = path.hasSuffix(".png")
        let (t, o) = await Task.detached(priority: .userInitiated) { () -> (String, OBJSummary?) in
            let text = isPNG ? "" : (String(data: d, encoding: .utf8) ?? "This file isn't text (UTF-8).")
            return (text, isOBJ ? OBJSummary.of(d) : nil)
        }.value
        text = t
        obj = o
    }
}

/// A model's facts for the quick look.
struct OBJSummary: Sendable {
    var triangles = 0
    var size = SIMD3<Float>(0, 0, 0)
    var parts: [String] = []
    var materials: [String] = []
    var error: String?

    static func of(_ data: Data) -> OBJSummary {
        var s = OBJSummary()
        do {
            let m = try OBJModel.read(data)
            s.triangles = m.triangles
            let b = m.bounds
            s.size = b.hi - b.lo
            s.parts = m.parts.compactMap(\.name)
            s.materials = m.materials
        } catch {
            s.error = "\(error)"
        }
        return s
    }
}
