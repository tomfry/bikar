import SwiftUI
import BikarCore

/// The map's details in map.json: its name, blurb, author, version, licence and credits, checked as you type with the
/// same rules as Bikar's check. Each change is saved when you press Return or leave the field, as one undoable step.
struct CheckDetails: View {
    let model: CheckModel
    @Environment(Studio.self) private var studio
    @State private var drafts: [MapDetails.Field: String] = [:]
    @FocusState private var focused: MapDetails.Field?

    private var project: MapProject { model.project }

    var body: some View {
        Form {
            if project.isReadOnly {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary)
                        Text(readOnlyNote).foregroundStyle(.secondary)
                        Spacer()
                        Button("Edit a Copy") { studio.editCopy() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else if project.isSigned {
                Section {
                    Label("It's signed. Changing anything here makes it a new map, and its signatures come off: sign it again in Ride & Race.",
                          systemImage: "signature")
                        .foregroundStyle(.secondary)
                }
            }
            Group {
            Section("The map") {
                field(.name, prompt: "Ember Loop")
                VStack(alignment: .leading, spacing: 4) {
                    caption(.blurb)
                    TextField("Blurb", text: binding(.blurb), prompt: Text("What riding it is like, in a sentence or three"), axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused, equals: .blurb)
                        .onSubmit { commit(.blurb) }
                    note(.blurb, extra: "\(value(.blurb).count) of 600 characters")
                }
            }
            Section("Who made it") {
                field(.author, prompt: "A rider's name, 2–16 characters")
                if let key = model.report?.file?.author.key {
                    LabeledContent("Signing key") {
                        HStack {
                            Text(Data(hex: key).map(Identity.shortID) ?? "?").font(.body.monospaced())
                            Text(key.prefix(16) + "…").font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                    .help("The author's key in map.json (author.key), set when the map is signed")
                }
            }
            Section {
                LabeledContent("Version") {
                    HStack(spacing: 10) {
                        Text(value(.version)).font(.title3.monospacedDigit().weight(.semibold))
                        Button("New Version (\(MapDetails.next(value(.version))))") {
                            let next = String(MapDetails.next(value(.version)))
                            drafts[.version] = next
                            commit(.version)
                        }
                        .disabled(project.isReadOnly)
                        .help("Add one each time you share a new version: the gallery shows the newest, and starts its ratings afresh")
                    }
                }
            } header: {
                Text("Sharing it")
            } footer: {
                Text("One more each time you share a changed map. Riders racing each other need the same version.")
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    caption(.license)
                    HStack {
                        TextField("Licence", text: binding(.license), prompt: Text("CC-BY-4.0"))
                            .focused($focused, equals: .license)
                            .onSubmit { commit(.license) }
                        Menu("Choose") {
                            ForEach(MapDetails.licences) { l in
                                Button("\(l.id): \(l.title)") {
                                    drafts[.license] = l.id
                                    commit(.license)
                                }
                            }
                        }
                        .fixedSize()
                        .disabled(project.isReadOnly)
                    }
                    note(.license, extra: nil)
                }
                VStack(alignment: .leading, spacing: 4) {
                    caption(.credits)
                    TextField("Credits", text: binding(.credits), prompt: Text("Anyone and anything to credit"), axis: .vertical)
                        .lineLimit(2...5)
                        .focused($focused, equals: .credits)
                        .onSubmit { commit(.credits) }
                    note(.credits, extra: "\(value(.credits).count) of 200 characters")
                }
                if usesOSM && (value(.license) != "ODbL-1.0" || !value(.credits).contains("OpenStreetMap")) {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("This map is a real place. If it uses OpenStreetMap's data, its licence must be ODbL-1.0 and its credits must say “\(MapDetails.osmCredit)”")
                            .font(.callout)
                        Spacer()
                        Button("Use OpenStreetMap's") { useOSM() }.disabled(project.isReadOnly)
                    }
                }
            } header: {
                Text("Licence and credits")
            } footer: {
                Text("Say where anything you didn't make comes from, under a licence that allows it.")
            }
            }
            .disabled(project.isReadOnly)
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
        .onChange(of: project.revision) { _, _ in reload() }
        .onChange(of: focused) { old, _ in if let old { commit(old) } }
        .onDisappear { if let f = focused { commit(f) } }
    }

    private var readOnlyNote: String {
        switch project.source {
        case .builtIn: "This is one of Bikar's own maps, so it can't be changed here. Edit a copy to make your own version of it."
        case .file: "This is a map file you opened, so it can't be changed here. Edit a copy to change it in your library."
        case .folder: ""
        }
    }

    /// A real place's map (on the globe, or with OpenStreetMap's licence already).
    private var usesOSM: Bool { model.report?.file?.world.geo != nil }

    // MARK: Fields

    private func caption(_ f: MapDetails.Field) -> some View {
        Text(f.title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
    }

    private func field(_ f: MapDetails.Field, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            caption(f)
            TextField(f.title, text: binding(f), prompt: Text(prompt))
                .focused($focused, equals: f)
                .onSubmit { commit(f) }
            note(f, extra: nil)
        }
    }

    @ViewBuilder private func note(_ f: MapDetails.Field, extra: String?) -> some View {
        if let p = MapDetails.problem(f, value(f)) {
            Label(p, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red)
        } else if let extra {
            Text(extra).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func value(_ f: MapDetails.Field) -> String { drafts[f] ?? "" }

    private func binding(_ f: MapDetails.Field) -> Binding<String> {
        Binding(get: { drafts[f] ?? "" }, set: { if !project.isReadOnly { drafts[f] = $0 } })
    }

    // MARK: Reading and writing map.json

    private func reload() {
        guard let map = project.json(MapWad.mapEntry) else { return }
        for f in MapDetails.Field.allCases where f != focused {
            drafts[f] = MapDetails.read(f, map)
        }
    }

    private func commit(_ f: MapDetails.Field) {
        guard let v = drafts[f], let kept = model.setDetail(f, to: v) else { return }
        drafts[f] = kept
    }

    private func useOSM() {
        guard !project.isReadOnly, let d = project.data(MapWad.mapEntry), let map = try? JSONValue.parse(d) else { return }
        var m = MapDetails.setting(.license, to: "ODbL-1.0", in: map)
        var credits = MapDetails.read(.credits, m)
        if !credits.contains("OpenStreetMap") { credits = credits.isEmpty ? MapDetails.osmCredit : credits + " " + MapDetails.osmCredit }
        m = MapDetails.setting(.credits, to: credits, in: m)
        project.set(MapWad.mapEntry, m.prettyData, action: "Use OpenStreetMap's Licence")
        reload()
    }
}
