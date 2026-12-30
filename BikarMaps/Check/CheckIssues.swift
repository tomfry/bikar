import SwiftUI
import BikarCore

/// Every issue the check found, grouped by the file it's in, errors first, each with a "Show" that goes to the mode
/// (or the part of Check) that fixes it.
struct CheckIssues: View {
    let model: CheckModel
    @State private var search = ""
    @State private var which: Which = .all

    enum Which: String, CaseIterable, Identifiable {
        case all = "All", errors = "Errors", warnings = "Warnings"
        var id: String { rawValue }
    }

    var body: some View {
        let issues = filtered
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Show", selection: $which) {
                    ForEach(Which.allCases) { w in Text(title(w)).tag(w) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                TextField("Search the issues", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                Spacer()
                if !all.isEmpty {
                    Button("Copy All") {
                        UIPasteboard.general.string = all.map(\.description).joined(separator: "\n")
                    }
                    .help("Copy every issue as text, as `bikar map check` prints them")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Divider()
            if model.report == nil {
                ProgressView("Checking…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if all.isEmpty {
                ContentUnavailableView {
                    Label("No issues", systemImage: "checkmark.seal")
                } description: {
                    Text("Bikar's check has nothing to say about this map: no errors and no warnings.")
                }
            } else if issues.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                List {
                    ForEach(groups(issues), id: \.0) { entry in
                        let group = entry.0, items = entry.1
                        Section {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, issue in
                                IssueRow(issue: issue, target: model.target(issue), project: model.project) { model.go($0) }
                            }
                        } header: {
                            HStack {
                                Image(systemName: icon(for: group))
                                Text(group)
                                Spacer()
                                Text(counts(items)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private var all: [MapIssue] { model.report?.issues ?? [] }

    private var filtered: [MapIssue] {
        all.filter { i in
            switch which {
            case .all: true
            case .errors: i.isError
            case .warnings: !i.isError
            }
        }.filter { i in
            search.isEmpty || i.message.localizedCaseInsensitiveContains(search) || i.path.localizedCaseInsensitiveContains(search)
        }
    }

    private func title(_ w: Which) -> String {
        switch w {
        case .all: "All (\(all.count))"
        case .errors: "Errors (\(all.filter(\.isError).count))"
        case .warnings: "Warnings (\(all.filter { !$0.isError }.count))"
        }
    }

    /// The issues by file: files with errors first, then map.json, then by name; errors first within each.
    private func groups(_ issues: [MapIssue]) -> [(String, [MapIssue])] {
        let by = Dictionary(grouping: issues) { IssueLocation.of($0.path).group }
        return by.map { ($0.key, $0.value.sorted { $0.isError && !$1.isError }) }
            .sorted { a, b in
                let ea = a.1.contains(where: \.isError), eb = b.1.contains(where: \.isError)
                if ea != eb { return ea }
                if (a.0 == MapWad.mapEntry) != (b.0 == MapWad.mapEntry) { return a.0 == MapWad.mapEntry }
                return a.0 < b.0
            }
    }

    private func counts(_ items: [MapIssue]) -> String {
        let e = items.filter(\.isError).count, w = items.count - e
        var bits: [String] = []
        if e > 0 { bits.append("\(e) error\(e == 1 ? "" : "s")") }
        if w > 0 { bits.append("\(w) warning\(w == 1 ? "" : "s")") }
        return bits.joined(separator: ", ")
    }

    private func icon(for group: String) -> String {
        if group.hasPrefix("models") { return "cube" }
        if group.hasPrefix("textures") || group.hasSuffix(".png") || group.hasSuffix(".jpg") { return "photo" }
        if group.hasPrefix("skins") { return "tshirt" }
        if group == "The whole map" { return "shippingbox" }
        if group == MapWad.signaturesEntry { return "signature" }
        return "doc.text"
    }
}

/// One issue: how bad, where, what, and the way to where it's fixed (and, for a model that stands sunk into the ground
/// or floats over it, the fix itself: Put Its Feet on the Ground).
struct IssueRow: View {
    let issue: MapIssue
    let target: IssueTarget
    /// The map, for an issue with a fix of its own.
    var project: MapProject? = nil
    let go: (IssueTarget) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: issue.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(issue.isError ? Color.red : Color.orange)
                .help(issue.isError ? "An error: Bikar refuses the map until it's fixed" : "A warning: worth reading, but the map still works")
            VStack(alignment: .leading, spacing: 2) {
                Text(sentence(issue.message)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                let inner = IssueLocation.of(issue.path).inner
                if !inner.isEmpty {
                    Text(inner).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Spacer(minLength: 8)
            if let project, let model = ModelGround.model(of: issue) {
                FeetOnTheGroundButton(project: project, model: model)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            if target != .none {
                Button(target.title) { go(target) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(help)
            }
        }
        .padding(.vertical, 3)
        .contextMenu {
            if let project, let model = ModelGround.model(of: issue), !project.isReadOnly {
                Button(ModelFeet.title) { try? ModelFeet.apply(model, to: project) }
            }
            if target != .none { Button(target.title) { go(target) } }
            Button("Copy") { UIPasteboard.general.string = issue.description }
            Button("Copy Where It Is") { UIPasteboard.general.string = issue.path }
        }
    }

    private var help: String {
        switch target {
        case .plan(let f, let p):
            if p != nil { return "Select this placement in Plan" }
            if let r = f.route { return "Show route “\(r)” in Plan" }
            return "Show it in Plan"
        case .street: return "Go there in Street View"
        case .look(let f): return f.path.map { "Open \($0.split(separator: "#").first ?? "") in Look" } ?? "Open Look"
        case .ride: return "Sign the map in Ride & Race"
        case .details: return "Edit the map's details here in Check"
        case .files(let p): return "Show \(p) in Files"
        case .none: return ""
        }
    }

    /// The check's messages start in lower case after their path ("is missing"); on their own, they read as sentences.
    private func sentence(_ s: String) -> String {
        let loc = IssueLocation.of(issue.path)
        guard let f = s.first, f.isLowercase else { return s }
        // "is missing" reads best with its subject: "name is missing", "lava.png isn't a PNG".
        if s.hasPrefix("is ") || s.hasPrefix("isn't ") || s.hasPrefix("has ") || s.hasPrefix("needs ") || s.hasPrefix("can't ") || s.hasPrefix("must ") {
            let subject: String
            if !loc.inner.isEmpty {
                subject = loc.inner.split(separator: ".").last.map(String.init) ?? loc.inner
            } else if let file = loc.file {
                subject = (file as NSString).lastPathComponent
            } else {
                subject = "The map"
            }
            return "\(subject) \(s)"
        }
        return f.uppercased() + s.dropFirst()
    }
}
