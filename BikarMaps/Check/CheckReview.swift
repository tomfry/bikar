import SwiftUI
import BikarCore

/// Reviewing a rider's map before it goes to riders: the checklist (Bikar's check, the text, the pictures, the models,
/// the gallery's rules, the signature, the size), then every picture in a grid and every piece of text with the name
/// filter's verdict.
struct CheckReview: View {
    let model: CheckModel
    @State private var search = ""
    @State private var showing: ReviewPicture?
    @State private var showAll = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    checklist
                    pictures.id(ReviewPart.pictures)
                    texts.id(ReviewPart.text)
                }
                .padding(16)
                .frame(maxWidth: 1100, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: model.reviewPart) { _, part in scroll(proxy, to: part) }
            .onAppear { scroll(proxy, to: model.reviewPart) }
        }
        .sheet(item: $showing) { p in
            PictureSheet(picture: p, data: model.project.data(p.path) ?? Data())
        }
    }

    // MARK: The checklist

    private var checklist: some View {
        CheckCard("Before it goes to riders", symbol: "checklist", trailing: AnyView(summaryButton)) {
            if let report = model.report, let a = model.analysis {
                let errors = report.errors.count
                let refused = a.texts.filter(\.verdict.refused).count
                let ruled = a.texts.filter { if case .rule = $0.verdict { true } else { false } }.count
                VStack(alignment: .leading, spacing: 10) {
                    row(errors == 0 ? .pass : .fail, "Bikar's check",
                        errors == 0 ? "No errors: every phone will open it\(report.warnings.isEmpty ? "" : " (\(report.warnings.count) warning\(report.warnings.count == 1 ? "" : "s") to read)")."
                                    : "\(errors) error\(errors == 1 ? "" : "s"): Bikar refuses the map until \(errors == 1 ? "it's" : "they're") fixed.") {
                        if !report.issues.isEmpty { Button("Show Issues") { model.tab = .issues } }
                    }
                    row(refused > 0 ? .fail : (ruled > 0 ? .warn : .pass), "Text",
                        refused > 0 ? "\(refused) of \(a.texts.count) pieces of text the name filter refuses: read them below."
                            : ruled > 0 ? "The filter passes all \(a.texts.count), but \(ruled) break\(ruled == 1 ? "s" : "") a rule of \(ruled == 1 ? "its" : "their") kind (length or characters)."
                            : a.texts.isEmpty ? "It has no text of its own." : "All \(a.texts.count) pieces pass the name filter. Read them anyway: the filter can't catch everything.") {
                        EmptyView()
                    }
                    row(a.pictures.isEmpty ? .pass : (model.picturesSeen ? .pass : .todo), "Pictures",
                        a.pictures.isEmpty ? "It has no pictures." : "\(a.pictures.count) picture\(a.pictures.count == 1 ? "" : "s"), below. The check can't judge pictures: look at every one.") {
                        if !a.pictures.isEmpty {
                            Toggle("I've looked at every picture", isOn: Binding(get: { model.picturesSeen }, set: { model.picturesSeen = $0 }))
                                .toggleStyle(TickBox())
                        }
                    }
                    let models = report.models.count
                    row(models == 0 ? .pass : (model.modelsSeen ? .pass : .todo), "Models",
                        models == 0 ? "It has no models of its own (it may place Bikar's)." : "\(models) model\(models == 1 ? "" : "s") of its own. Look at each in Look's turntable: shapes can offend too.") {
                        if models > 0 {
                            Button("Open Models in Look") { model.go(.look(StudioFocus(path: "models/\(report.models[0]).obj"))) }
                            Toggle("I've looked at the models", isOn: Binding(get: { model.modelsSeen }, set: { model.modelsSeen = $0 }))
                                .toggleStyle(TickBox())
                        }
                    }
                    row(model.ridden ? .pass : .todo, "Ride it",
                        "Ride every route once, with its bots, to see that it looks right and rides smoothly.") {
                        Button("Test Ride…") { model.studio?.mode = .ride }
                        Toggle("I've ridden it", isOn: Binding(get: { model.ridden }, set: { model.ridden = $0 }))
                            .toggleStyle(TickBox())
                    }
                    let gallery = model.verdict
                    row(gallery?.galleryReady == true ? .pass : .warn, "Gallery",
                        (gallery?.gallery ?? "") + " A maintainer or a curator rides it and signs it before it's listed.") {
                        EmptyView()
                    }
                    let sig = model.signatures ?? SignatureSummary.of(report, files: model.files)
                    row(sig.status == .checkedByBikar || sig.status == .builtIn ? .pass : .info, "Signature", "\(sig.title). \(sig.detail)") {
                        EmptyView()
                    }
                    row(a.packed > MapSubmission.maxBytes ? .info : .pass, "Size",
                        a.packed > MapSubmission.maxBytes
                            ? "\(bytesText(a.packed)): too big for “Submit to gallery” in Bikar (4 MB), so it would come by email to \(MapSubmission.email)."
                            : "\(bytesText(a.packed)): small enough to send from Bikar's “Submit to gallery”.") {
                        EmptyView()
                    }
                }
            } else {
                HStack { ProgressView(); Text("Checking…").foregroundStyle(.secondary) }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to part: ReviewPart?) {
        guard let part else { return }
        Task {
            // Once the pictures and text are in (they're worked out off the main thread).
            for _ in 0..<100 where model.analysis == nil { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation { proxy.scrollTo(part, anchor: .top) }
            model.reviewPart = nil
        }
    }

    /// Copies the review as text, to paste into a reply to the map's maker.
    private var summaryButton: some View {
        CopyButton(text: summaryText, label: "Copy Review")
            .disabled(model.verdict == nil)
            .help("Copy the verdict, the errors and the text the filter refuses, to send to the map's maker")
    }

    private var summaryText: String {
        guard let report = model.report, let verdict = model.verdict else { return "" }
        return ReviewSummary.text(report: report, verdict: verdict, texts: model.analysis?.texts ?? [], mapID: model.project.checkedID)
    }

    private enum Mark { case pass, fail, warn, todo, info }

    private func row<Actions: View>(_ mark: Mark, _ title: String, _ detail: String, @ViewBuilder actions: () -> Actions) -> some View {
        let (symbol, colour): (String, Color) = switch mark {
        case .pass: ("checkmark.circle.fill", .green)
        case .fail: ("xmark.circle.fill", .red)
        case .warn: ("exclamationmark.triangle.fill", .orange)
        case .todo: ("circle.dashed", .secondary)
        case .info: ("info.circle.fill", .blue)
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(colour).font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) { actions() }.controlSize(.small)
            }
            Spacer()
        }
    }

    // MARK: Pictures

    @ViewBuilder private var pictures: some View {
        let pics = model.analysis?.pictures ?? []
        CheckCard("Pictures (\(pics.count))", symbol: "photo.on.rectangle") {
            if pics.isEmpty {
                Text(model.analysis == nil ? "Looking for pictures…" : "This map has no pictures: no textures, billboards, card or drawn map.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Every picture in the map, as riders will see it. Click one to see it larger.")
                    .font(.callout).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 12)], alignment: .leading, spacing: 14) {
                    ForEach(pics) { p in pictureCell(p) }
                }
            }
        }
    }

    private func pictureCell(_ p: ReviewPicture) -> some View {
        Button {
            showing = p
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                PictureThumb(data: model.project.data(p.path) ?? Data(), key: "\(p.path)-\(p.bytes)", maxPixel: 320)
                    .frame(height: 140)
                    .frame(maxWidth: .infinity)
                Text(p.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Text("\(p.width) × \(p.height) · \(bytesText(p.bytes))").font(.caption).foregroundStyle(.secondary)
                Text(p.used ? (p.kind == .texture ? "Used by \(p.usedIn.joined(separator: ", "))" : p.kind.rawValue) : "Not used by anything")
                    .font(.caption)
                    .foregroundStyle(p.used ? Color.secondary : Color.orange)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(p.path)
        .contextMenu {
            Button("Show Larger") { showing = p }
            Button("Show File") { model.go(.files(p.path)) }
            if p.kind == .texture { Button("Show in Look") { model.go(.look(StudioFocus(path: p.path))) } }
            Button("Copy Path") { UIPasteboard.general.string = p.path }
        }
    }

    // MARK: Text

    @ViewBuilder private var texts: some View {
        let all = model.analysis?.texts ?? []
        let shown = all.filter { t in
            (!model.problemsOnly || !t.verdict.passes)
                && (search.isEmpty || t.text.localizedCaseInsensitiveContains(search) || t.group.localizedCaseInsensitiveContains(search)
                    || t.label.localizedCaseInsensitiveContains(search))
        }
        let groups = Dictionary(grouping: shown, by: \.group)
        let order = orderedGroups(shown)
        CheckCard("Text (\(all.count))", symbol: "text.quote",
                  trailing: AnyView(HStack {
                      TextField("Search the text", text: $search).textFieldStyle(.roundedBorder).frame(width: 200)
                      Toggle("Only problems", isOn: Binding(get: { model.problemsOnly }, set: { model.problemsOnly = $0 }))
                          .toggleStyle(TickBox())
                  })) {
            Text("Every name, blurb, bio and line a rider could read, with the name filter's verdict on each (the same filter as riders' names).")
                .font(.callout).foregroundStyle(.secondary)
            if shown.isEmpty {
                Text(all.isEmpty ? (model.analysis == nil ? "Reading the text…" : "This map has no text of its own.")
                     : model.problemsOnly && search.isEmpty ? "Nothing the filter refuses, and nothing breaks a rule." : "Nothing matches.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            // A big map (a city's streets) has thousands: the first few hundred, and the rest on request.
            let limit = showAll ? Int.max : 400
            let counts = order.map { groups[$0]?.count ?? 0 }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(order.enumerated()), id: \.element) { gi, g in
                    let before = counts[..<gi].reduce(0, +)
                    if before < limit {
                        Text(g).font(.subheadline.bold()).padding(.top, 8).padding(.bottom, 4)
                        ForEach((groups[g] ?? []).prefix(max(0, limit - before))) { t in
                            textRow(t)
                            Divider()
                        }
                    }
                }
            }
            if shown.count > limit {
                Button("Show All \(shown.count.formatted()) Pieces of Text") { showAll = true }
                    .padding(.top, 6)
            }
        }
    }

    /// The groups in a sensible order: the map, its routes, the world, the cast, the skins, then the rest.
    private func orderedGroups(_ texts: [ReviewText]) -> [String] {
        var seen: [String] = []
        for t in texts where !seen.contains(t.group) { seen.append(t.group) }
        func rank(_ g: String) -> Int {
            if g == "The map" { return 0 }
            if g.hasPrefix("Route: ") { return 1 }
            if g == "The world" { return 2 }
            if g.hasPrefix("Cast: ") { return 3 }
            if g == "Skins" { return 4 }
            return 5
        }
        return seen.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    private func textRow(_ t: ReviewText) -> some View {
        let (symbol, colour): (String, Color) = switch t.verdict {
        case .passes: ("checkmark.circle.fill", .green)
        case .refused: ("xmark.octagon.fill", .red)
        case .rule: ("exclamationmark.triangle.fill", .orange)
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(colour)
                .help(t.verdict.passes ? "The name filter passes it" : t.verdict.message)
            Text(t.label).font(.callout).foregroundStyle(.secondary).frame(width: 150, alignment: .leading).lineLimit(2)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !t.verdict.passes {
                    Text(t.verdict.message).font(.caption.weight(.medium)).foregroundStyle(colour)
                }
            }
            Spacer(minLength: 8)
            let target = model.target(.warning(t.issuePath, ""))
            if target != .none {
                Button { model.go(target) } label: { Image(systemName: target.symbol) }
                    .buttonStyle(.borderless)
                    .help(target.title)
            }
        }
        .padding(.vertical, 5)
        .contextMenu {
            Button("Copy Text") { UIPasteboard.general.string = t.text }
            Button("Copy Where It Is") { UIPasteboard.general.string = t.issuePath }
            Button("Show File") { model.go(.files(t.file)) }
        }
    }
}
