import SwiftUI
import BikarCore

/// The Check mode: is this map ready to ride? The verdict across the top, always; under it the map's overview (its ID,
/// signatures and routes), the review of a rider's map (every picture, every piece of text with the name filter's
/// verdict, the gallery's rules), the issues with a "Show" that goes where each is fixed, the budgets against the limits,
/// a browser of its files, and its details (name, blurb, author, version, licence, credits) to edit.
///
/// Launch flags for screenshots: `-maps-check-tab <overview|review|issues|budgets|files|details>` picks the tab, and
/// `-maps-check-file <path>` the file the Files tab shows.
struct CheckMode: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @State private var model: CheckModel

    init(project: MapProject) {
        self.project = project
        _model = State(initialValue: CheckModel(project: project))
    }

    var body: some View {
        VStack(spacing: 0) {
            VerdictBanner(model: model)
            Divider()
            HStack {
                Picker("Section", selection: $model.tab) {
                    ForEach(CheckTab.allCases) { t in
                        Text(model.tabTitle(t)).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if project.checking || model.analysing {
                    ProgressView().controlSize(.small)
                    Text("Checking…").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Divider()
            Group {
                switch model.tab {
                case .overview: CheckOverview(model: model)
                case .review: CheckReview(model: model)
                case .issues: CheckIssues(model: model)
                case .budgets: CheckBudgets(model: model)
                case .files: CheckFiles(model: model)
                case .details: CheckDetails(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .task(id: model.analysisKey) { await model.analyse() }
        .onAppear {
            model.studio = studio
            model.takeFocus()
        }
        .onChange(of: studio.focus) { _, _ in if studio.mode == .check { model.takeFocus() } }
        .onChange(of: model.tab) { _, t in CheckModel.lastTab[project.id] = t }
    }
}

/// Check's state: the tab, what's worked out beyond the report, and going where an issue is fixed.
@MainActor @Observable
final class CheckModel {
    let project: MapProject
    @ObservationIgnored weak var studio: Studio?
    var tab: CheckTab
    /// The Files tab's selection.
    var selectedFile: String?
    /// The Review tab's text list: only what the filter refuses or a rule breaks.
    var problemsOnly = false
    /// A part of the Review tab to scroll to.
    var reviewPart: ReviewPart?
    private(set) var analysis: CheckAnalysis?
    private(set) var analysing = false

    init(project: MapProject) {
        self.project = project
        // Where you were last time in this map's Check, or: a rider's map (a file opened to test) starts on its review,
        // one you're making on its overview.
        if let t = Self.lastTab[project.id] {
            tab = t
        } else if case .file = project.source {
            tab = .review
        } else {
            tab = .overview
        }
        // What was worked out last time, if the map hasn't changed since.
        if let c = Self.cache[project.id], c.key == analysisKey { analysis = c.analysis }
        applyLaunchFlags()
    }

    /// Each open map's tab, kept while you're in another mode.
    static var lastTab: [UUID: CheckTab] = [:]
    /// Each open map's latest analysis, by the revision it's of.
    private static var cache: [UUID: (key: String, analysis: CheckAnalysis)] = [:]

    var report: MapReport? { project.report }
    var isBuiltIn: Bool { if case .builtIn = project.source { true } else { false } }
    var signatures: SignatureSummary? { report.map { SignatureSummary.of($0, files: project.files, builtIn: isBuiltIn) } }
    var files: [String: Data] { project.files }

    // MARK: Working it out

    /// Changes when there's something new to work out: the files changed, or a check finished.
    var analysisKey: String { "\(project.revision)-\(project.checking)-\(project.report == nil)" }

    func analyse() async {
        guard !project.checking, let report = project.report else { return }
        if let c = Self.cache[project.id], c.key == analysisKey {
            analysis = c.analysis
            return
        }
        analysing = true
        let files = project.files, builtIn = isBuiltIn
        let a = await Task.detached(priority: .userInitiated) { CheckAnalysis.make(files: files, report: report, builtIn: builtIn) }.value
        guard !Task.isCancelled else { return }
        analysis = a
        analysing = false
        Self.cache[project.id] = (analysisKey, a)
    }

    var verdict: ReviewVerdict? {
        guard let report, let analysis else { return nil }
        let pictures = analysis.pictures.count
        return ReviewVerdict.make(report: report, texts: analysis.texts, pictures: pictures, picturesSeen: picturesSeen, packed: analysis.packed,
                                  builtIn: isBuiltIn)
    }

    func tabTitle(_ t: CheckTab) -> String {
        switch t {
        case .issues:
            let n = project.errors.count + project.warnings.count
            return n == 0 ? t.title : "\(t.title) (\(n))"
        default: return t.title
        }
    }

    // MARK: What the reviewer has looked at

    /// Kept by the map's ID, so a changed map (a new ID) is looked at again.
    private func seenKey(_ what: String) -> String { "check.seen.\(what).\(project.checkedID ?? "")" }

    var picturesSeen: Bool {
        get { _ = seenTick; return UserDefaults.standard.bool(forKey: seenKey("pictures")) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey("pictures")); seenTick += 1 }
    }
    var modelsSeen: Bool {
        get { _ = seenTick; return UserDefaults.standard.bool(forKey: seenKey("models")) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey("models")); seenTick += 1 }
    }
    var ridden: Bool {
        get { _ = seenTick; return UserDefaults.standard.bool(forKey: seenKey("ridden")) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey("ridden")); seenTick += 1 }
    }
    private var seenTick = 0

    // MARK: Going where things are fixed

    func target(_ issue: MapIssue) -> IssueTarget {
        IssueTarget.of(issue, file: report?.file, props: analysis?.props)
    }

    func go(_ target: IssueTarget) {
        guard let studio else { return }
        switch target {
        case .plan(let focus, let placement):
            if let placement { studio.selectedPlacement = placement }
            if let r = focus.route { studio.routeID = r }
            studio.show(focus, in: .plan)
        case .street(let focus):
            if let r = focus.route { studio.routeID = r }
            studio.show(focus, in: .street)
        case .look(let focus):
            studio.show(focus, in: .look)
        case .ride:
            studio.show(StudioFocus(path: MapWad.signaturesEntry), in: .ride)
        case .details:
            tab = .details
        case .files(let path):
            selectedFile = path
            tab = .files
        case .none:
            break
        }
    }

    func go(_ issue: MapIssue) { go(target(issue)) }

    /// Sets one of the map's details in map.json, tidied (spaces at the ends and doubled inside taken out), as one
    /// undoable step. The value kept, or nil if nothing changed (the same value, or a read-only map).
    @discardableResult
    func setDetail(_ f: MapDetails.Field, to value: String) -> String? {
        guard !project.isReadOnly else { return nil }
        let tidy = f == .blurb || f == .credits ? value.trimmingCharacters(in: .whitespacesAndNewlines) : NameRules.tidy(value)
        guard let data = MapDetails.changed(f, to: tidy, files: project.files) else { return nil }
        project.set(MapWad.mapEntry, data, action: "Change \(f.title)")
        return tidy
    }

    /// A line of the verdict: its tab, and the part of it.
    func show(_ line: ReviewVerdict.Line) {
        guard let t = line.tab else { return }
        tab = t
        if line.part == .text { problemsOnly = true }
        reviewPart = line.part
    }

    /// Another mode asked Check to look at a file (`studio.focus.path`): the Files tab, showing it.
    func takeFocus() {
        guard let studio, studio.mode == .check, let path = studio.focus?.path else { return }
        let file = path.split(separator: "#").first.map(String.init) ?? path
        if project.files[file] != nil {
            selectedFile = file
            tab = .files
        }
        studio.focus = nil
    }

    /// The launch flags are for the first time Check opens.
    private static var launched = false
    func applyLaunchFlags() {
        guard !Self.launched else { return }
        Self.launched = true
        let d = UserDefaults.standard
        if let t = d.string(forKey: "maps-check-tab").flatMap(CheckTab.init(rawValue:)) { tab = t }
        if let f = d.string(forKey: "maps-check-file") { selectedFile = f }
        if d.bool(forKey: "maps-check-problems") { problemsOnly = true }
        if let p = d.string(forKey: "maps-check-scroll").flatMap(ReviewPart.init(rawValue:)) { reviewPart = p }
    }
}

// MARK: - The verdict

/// Across the top of Check: the verdict, what stops the map, and whether the gallery can list it.
struct VerdictBanner: View {
    let model: CheckModel

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if let v = model.verdict {
                Image(systemName: v.level == .ready ? "checkmark.seal.fill" : "xmark.octagon.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(v.level == .ready ? Color.green : Color.red)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 6) {
                    Text(v.headline).font(.title2.bold())
                    Text(v.summary).foregroundStyle(.secondary)
                    if !v.problems.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(v.problems) { line in lineButton(line, tint: .red) }
                        }
                    }
                    FlowRow(spacing: 6) {
                        ForEach(v.notes) { line in noteChip(line) }
                    }
                }
                Spacer(minLength: 12)
                galleryBox(v)
            } else {
                ProgressView().frame(width: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Checking \(model.project.name)…").font(.title2.bold())
                    Text("Every file, the routes as phones ride them, the text and the pictures.").foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(16)
        .background(background)
    }

    private var background: some View {
        let tint: Color = switch model.verdict?.level {
        case .ready?: .green
        case .notReady?: .red
        case nil: .gray
        }
        return tint.opacity(0.07)
    }

    private func lineButton(_ line: ReviewVerdict.Line, tint: Color) -> some View {
        Button {
            model.show(line)
        } label: {
            Label(line.text, systemImage: line.symbol)
                .foregroundStyle(tint)
                .font(.callout.weight(.medium))
        }
        .buttonStyle(.plain)
        .help(line.tab.map { "Go to \($0.title)" } ?? "")
    }

    private func noteChip(_ line: ReviewVerdict.Line) -> some View {
        Button {
            model.show(line)
        } label: {
            Label(line.text, systemImage: line.symbol)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.secondary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help(line.tab.map { "Go to \($0.title)" } ?? "")
    }

    private func galleryBox(_ v: ReviewVerdict) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(v.galleryReady ? "Gallery: meets the rules" : "Gallery: not yet", systemImage: v.galleryReady ? "rectangle.stack.badge.plus" : "rectangle.stack")
                .font(.callout.weight(.semibold))
                .foregroundStyle(v.galleryReady ? Color.green : Color.orange)
            Text(v.gallery)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 250, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .secondarySystemBackground)))
        .help("The Map gallery lists maps with a route of 5 km or more that pass the check, once a maintainer or a curator has ridden and signed them.")
    }
}

/// Lays its children out in rows, wrapping to the next row when one is full.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
