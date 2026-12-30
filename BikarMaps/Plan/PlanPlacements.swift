import SwiftUI
import simd
import BikarCore

/// The models a map can place: its own (models/), its scenes (scenes/) and Bikar's (`base:<name>`), for the picker.
struct PlanCatalogue {
    struct Item: Identifiable, Hashable {
        /// What props.json names it by: `gate`, `base:tractor`, a scene's name.
        var ref: String
        var title: String
        var group: String
        var scene: Bool
        var id: String { (scene ? "scene:" : "") + ref }
    }

    /// Bikar's own models, by kind (the folders of the app's Base/models), read once.
    @MainActor static let base: [Item] = {
        guard let root = Bundle.main.resourceURL.map({ BaseFolder.models(in: $0) }) else { return [] }
        let folder = ModelFolder(root)
        var titles: [String: String] = [:]
        if let d = try? Data(contentsOf: root.appendingPathComponent("catalog.json")),
           let rows = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            for r in rows { if let id = r["id"] as? String, let n = r["name"] as? String { titles[id] = n } }
        }
        var out: [Item] = []
        for (file, url) in folder.files where file.hasSuffix(".obj") {
            guard case .model(let name, let level)? = MapWad.kind(of: "models/" + file), level == .near else { continue }
            let kind = url.deletingLastPathComponent().lastPathComponent
            let group = kind.replacingOccurrences(of: "-", with: " ").planCapitalised
            out.append(Item(ref: "base:" + name, title: titles[name] ?? name.replacingOccurrences(of: "-", with: " ").planCapitalised,
                            group: group, scene: false))
        }
        // What's placed most often first: trees, rocks, street and country things; riders and houses last.
        let order = ["Trees and plants", "Rocks", "Street", "Country", "Race", "Buildings", "Vehicles", "Boats", "Animals",
                     "People", "Aircraft", "Scenes", "Houses", "Riders"]
        func rank(_ g: String) -> Int { order.firstIndex(of: g) ?? order.count }
        return out.sorted { (rank($0.group), $0.group, $0.title) < (rank($1.group), $1.group, $1.title) }
    }()

    /// The map's own models (not their lighter versions or route bakes) and scenes.
    @MainActor static func own(_ project: MapProject) -> [Item] {
        var out: [Item] = []
        for path in project.files.keys.sorted() {
            if case .model(let name, let level)? = MapWad.kind(of: path), level == .near, !name.contains("--") {
                out.append(Item(ref: name, title: name, group: "This Map's Models", scene: false))
            } else if path.hasPrefix("scenes/"), path.hasSuffix(".json") {
                let name = String(path.dropFirst(7).dropLast(5))
                out.append(Item(ref: name, title: name, group: "This Map's Scenes", scene: true))
            }
        }
        return out
    }
}

/// Picks a model or scene to place, and how: one at a spot, a row along a road, or a scatter.
struct PlanModelPicker: View {
    let state: PlanState
    /// What to do with the pick (the default arms the map: the next click places it).
    var onPick: ((PlanCatalogue.Item, PlanAdd.How) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var how: PlanAdd.How = .at

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Place a Model").font(.headline)
                Picker("How", selection: $how) {
                    Text("One Here").tag(PlanAdd.How.at)
                    Text("Along a Road").tag(PlanAdd.How.along)
                    Text("Scattered").tag(PlanAdd.How.scatter)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                TextField("Search models", text: $search)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(12)
            Divider()
            List {
                ForEach(groups, id: \.0) { group, items in
                    Section(group) {
                        ForEach(items) { item in
                            Button {
                                pick(item)
                            } label: {
                                HStack {
                                    Image(systemName: item.scene ? "square.stack.3d.up" : item.ref.hasPrefix("base:") ? "cube" : "cube.fill")
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(item.title)
                                        if item.title != item.ref { Text(item.ref).font(.caption).foregroundStyle(.secondary) }
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if groups.isEmpty { ContentUnavailableView.search(text: search) }
            }
        }
        .frame(width: 340, height: 460)
    }

    private var groups: [(String, [PlanCatalogue.Item])] {
        let all = PlanCatalogue.own(state.project) + PlanCatalogue.base
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let hits = q.isEmpty ? all : all.filter { $0.title.lowercased().contains(q) || $0.ref.lowercased().contains(q) || $0.group.lowercased().contains(q) }
        var order: [String] = []
        var by: [String: [PlanCatalogue.Item]] = [:]
        for i in hits {
            if by[i.group] == nil { order.append(i.group) }
            by[i.group, default: []].append(i)
        }
        return order.map { ($0, by[$0]!) }
    }

    private func pick(_ item: PlanCatalogue.Item) {
        dismiss()
        if let onPick { onPick(item, how); return }
        if let at = state.pickModelAt {
            state.pickModelAt = nil
            state.addPlacement(ref: item.ref, scene: item.scene, how: how, at: at)
            return
        }
        let tool = PlanAdd.thing(ref: item.ref, scene: item.scene, how: how)
        state.tool = tool
        state.note = tool.prompt + " Hold ⇧ to place more than one; Esc to stop."
    }
}

/// The inspector's fields for one placement in props.json.
struct PlacementPanel: View {
    let state: PlanState
    let index: Int
    @State private var changing = false

    private var edit: Bool { state.editable }
    private var raw: JSONValue? { state.props?[plan: "props", .index(index)] }

    var body: some View {
        if let p = state.doc.placements[ifAny: index], let raw {
            let s = PlanSelection.placement(index)
            Section {
                HStack(spacing: 10) {
                    Image(systemName: icon(p)).font(.title2).foregroundStyle(.tint).frame(width: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(PlanOverlayView.shortName(p)).font(.headline)
                        Text(kindLine(p)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if edit, p.thing != .billboard {
                        Button("Change…") { changing = true }
                            .popover(isPresented: $changing) {
                                PlanModelPicker(state: state) { item, _ in
                                    state.changeProps("Change Model") { j in
                                        j[plan: "props", .index(index), "model"] = item.scene ? nil : .string(item.ref)
                                        j[plan: "props", .index(index), "scene"] = item.scene ? .string(item.ref) : nil
                                    }
                                }
                            }
                    }
                }
                Picker("Placed", selection: Binding(get: { how(p) }, set: { convert(to: $0) })) {
                    Text("At a spot").tag(PlanAdd.How.at)
                    Text("Along a road").tag(PlanAdd.How.along)
                    Text("Scattered").tag(PlanAdd.How.scatter)
                }
                .pickerStyle(.segmented)
                .disabled(!edit)
            }
            switch p.place {
            case .at(let at):
                Section("Where") {
                    PlanNumberField(title: "East", value: at.x, unit: "m", digits: 2, disabled: !edit) { v in set(["at"], .planMetres(SIMD2(v, at.y)), "Move") }
                    PlanNumberField(title: "South", value: at.y, unit: "m", digits: 2, disabled: !edit) { v in set(["at"], .planMetres(SIMD2(at.x, v)), "Move") }
                    yawRow(p, help: "Degrees clockwise: 0 faces its front north. Drag the round handle on the map, or ⌥-drag the model.")
                }
            case .along(let route, let from, let to, let every, let side, let offset, let bend):
                Section("Along") {
                    Picker("Route", selection: Binding(get: { route }, set: { set(["along", "route"], .string($0), "Change Route") })) {
                        ForEach(state.doc.routes, id: \.id) { Text($0.name.isEmpty ? $0.id : $0.name).tag($0.id) }
                    }
                    .disabled(!edit)
                    PlanNumberField(title: "From", value: from * 100, unit: "%", digits: 2, range: 0...100, disabled: !edit) { v in
                        set(["along", "from"], JSONValue.planRounded(v / 100, 4), "Change Stretch")
                    }
                    PlanNumberField(title: "To", value: to * 100, unit: "%", digits: 2, range: 0...100,
                                    help: "Below From, it runs on through the start line.", disabled: !edit) { v in
                        set(["along", "to"], JSONValue.planRounded(v / 100, 4), "Change Stretch")
                    }
                    Picker("Side", selection: Binding(get: { side }, set: { set(["along", "side"], .string($0), "Change Side") })) {
                        Text("Left").tag("left")
                        Text("Right").tag("right")
                        Text("Both").tag("both")
                    }
                    .pickerStyle(.segmented)
                    .disabled(!edit)
                    PlanNumberField(title: "From the middle", value: offset, unit: "m", digits: 1, range: 0...500,
                                    help: "Metres from the road's centre line. The road is 10 m wide and riders ride up to 4.5 m out: keep it over 6 (5.5 for something low).",
                                    disabled: !edit) { v in set(["along", "offset"], .number(v), "Change Offset") }
                    Toggle("Bent to the road", isOn: Binding(get: { bend }, set: { set(["along", "bend"], $0 ? .bool(true) : nil, "Bend") }))
                        .disabled(!edit)
                        .help("For a segment of something that follows the road (a wall, a barrier, a tunnel): copies end to end, each bent to the road's curve.")
                    PlanNumberField(title: bend ? "Every (or end to end)" : "Every", value: every ?? 0, unit: "m", digits: 1, range: 0...10_000,
                                    help: "Metres between copies, start to start.", disabled: !edit) { v in
                        set(["along", "every"], v > 0 ? .number(v) : nil, "Change Spacing")
                    }
                    yawRow(p, help: "Degrees turned further from facing the way riders go (180 faces them).")
                }
            case .scatter(let c, let r, let n):
                Section("Scattered") {
                    PlanNumberField(title: "Middle east", value: c.x, unit: "m", digits: 2, disabled: !edit) { v in set(["scatter", "centre"], .planMetres(SIMD2(v, c.y)), "Move") }
                    PlanNumberField(title: "Middle south", value: c.y, unit: "m", digits: 2, disabled: !edit) { v in set(["scatter", "centre"], .planMetres(SIMD2(c.x, v)), "Move") }
                    PlanNumberField(title: "Reach", value: r, unit: "m", digits: 0, range: 1...50_000, disabled: !edit) { v in set(["scatter", "radius"], .number(v), "Resize Scatter") }
                    PlanNumberField(title: "Copies", value: Double(n), digits: 0, range: 1...5000, disabled: !edit) { v in set(["scatter", "count"], .number(v), "Copies") }
                    PlanNumberField(title: "Seed", value: raw[plan: "scatter", "seed"]?.planNumber ?? 0, digits: 0, range: 0...4_294_967_295,
                                    help: "Any whole number: the same seed scatters them the same way every time.", disabled: !edit) { v in
                        set(["scatter", "seed"], .number(v), "Reshuffle")
                    }
                    let sc = raw[plan: "scatter", "scale"]?.planPoint ?? SIMD2(1, 1)
                    PlanNumberField(title: "Smallest", value: sc.x, unit: "×", digits: 2, range: 0.01...100, disabled: !edit) { v in
                        set(["scatter", "scale"], .array([.number(v), .number(max(v, sc.y))]), "Sizes")
                    }
                    PlanNumberField(title: "Largest", value: sc.y, unit: "×", digits: 2, range: 0.01...100, disabled: !edit) { v in
                        set(["scatter", "scale"], .array([.number(min(sc.x, v)), .number(v)]), "Sizes")
                    }
                    if edit {
                        Button("Shuffle", systemImage: "shuffle") { set(["scatter", "seed"], .number(Double(Int.random(in: 1...99_999))), "Reshuffle") }
                    }
                }
            case .unreadable:
                Section { Text("This placement can't be read: open props.json in Check to see why.").foregroundStyle(.secondary) }
            }
            Section("Size and Room") {
                PlanNumberField(title: "Scale", value: p.scale, unit: "×", digits: 2, range: 0.01...100, disabled: !edit) { v in set(["scale"], v == 1 ? nil : .number(v), "Scale") }
                PlanNumberField(title: "Lift", value: raw[plan: "lift"]?.planNumber ?? 0, unit: "m", digits: 2, range: -100...1000,
                                help: "Metres above the ground (or the road, for a segment bent to it).", disabled: !edit) { v in
                    set(["lift"], v == 0 ? nil : .number(v), "Lift")
                }
                PlanNumberField(title: "Keep clear", value: p.clear, unit: "m", digits: 0, range: 0...500,
                                help: "No trees, rocks, houses or crowd of Bikar's own within this many metres.", disabled: !edit) { v in
                    set(["clear"], v == 0 ? nil : .number(v), "Keep Clear")
                }
                if let vary = raw[plan: "vary"] {
                    LabeledContent("Varies", value: varyLine(vary))
                }
            }
            Section {
                Button("Show in Street View", systemImage: "binoculars") { state.showInStreetView(s) }
                if edit {
                    Button("Duplicate", systemImage: "plus.square.on.square") { state.duplicatePlacement(index) }
                    Button("Delete", systemImage: "trash", role: .destructive) { state.delete(s) }
                }
            }
            PlanIssues(issues: state.project.planIssues("props[\(index)]"))
        }
    }

    private func yawRow(_ p: PlanDoc.Placement, help: String) -> some View {
        PlanNumberField(title: "Turned", value: p.yaw, unit: "°", digits: 1, range: -3600...3600, help: help, disabled: !edit) { v in
            set(["yaw"], v == 0 ? nil : JSONValue.planRounded(v, 1), "Turn")
        }
    }

    private func set(_ key: [PlanStep], _ v: JSONValue?, _ verb: String) {
        let name = state.doc.placements[ifAny: index].map { PlanOverlayView.shortName($0).planCapitalised } ?? "Placement"
        state.setField(.placement(index), key, v, action: "\(verb) \(name)")
    }

    private func how(_ p: PlanDoc.Placement) -> PlanAdd.How {
        switch p.place {
        case .along: .along
        case .scatter: .scatter
        default: .at
        }
    }

    private func icon(_ p: PlanDoc.Placement) -> String {
        switch p.thing {
        case .model: "cube"
        case .scene: "square.stack.3d.up"
        case .billboard: "rectangle.on.rectangle"
        }
    }

    private func kindLine(_ p: PlanDoc.Placement) -> String {
        let what: String = switch p.thing {
        case .model(let n): n.hasPrefix("base:") ? "Bikar's model" : "This map's model"
        case .scene: "A scene"
        case .billboard: "A billboard"
        }
        switch p.place {
        case .at: return what + ", at a spot"
        case .along(let r, _, _, _, _, _, let bend): return what + (bend ? ", bent along " : ", along ") + r
        case .scatter(_, _, let n): return what + ", \(n) scattered"
        case .unreadable: return what
        }
    }

    private func varyLine(_ v: JSONValue) -> String {
        var bits: [String] = []
        if let s = v[plan: "scale"]?.planPoint { bits.append(String(format: "size %.2g–%.2g×", s.x, s.y)) }
        if let t = v[plan: "tint"]?.planObject { bits.append("tints " + t.keys.sorted().joined(separator: ", ")) }
        return bits.isEmpty ? "Yes" : bits.joined(separator: "; ")
    }

    /// Changes how it's placed, keeping what it is and where it is.
    private func convert(to how: PlanAdd.How) {
        guard let p = state.doc.placements[ifAny: index], self.how(p) != how, let spot = state.spot(of: .placement(index)) else { return }
        state.changeProps("Place Differently") { j in
            var o = j[plan: "props", .index(index)]?.planObject ?? [:]
            o["at"] = nil
            o["along"] = nil
            o["scatter"] = nil
            switch how {
            case .at:
                o["at"] = .planMetres(spot)
                o["vary"] = nil
            case .along:
                guard let (r, u) = state.nearestRoute(to: spot, within: .infinity), let c = state.curves[ifAny: r] else { return }
                let span = min(0.08, 400 / max(c.length, 1))
                o["along"] = .object(["route": .string(state.doc.routes[r].id), "from": JSONValue.planRounded(u, 4),
                                      "to": JSONValue.planRounded(RouteCurve.wrap(u + span), 4), "every": .number(40),
                                      "side": .string("both"), "offset": .number(8)])
            case .scatter:
                o["scatter"] = .object(["centre": .planMetres(spot), "radius": .number(150), "count": .number(30),
                                        "seed": .number(Double(Int.random(in: 1...9999))), "scale": .array([.number(0.8), .number(1.2)])])
            }
            j[plan: "props", .index(index)] = .object(o)
        }
    }
}
