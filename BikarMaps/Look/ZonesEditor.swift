import SwiftUI
import BikarCore

/// Look's Zones tab: theme.json's `zones`, stretches of a route with a look of their own, indoor stretches and gates.
/// The list down the side, each route's lap drawn as a bar with its zones on it; the chosen zone's stretch, indoors,
/// gate and look beside it; and the map in 3D from the middle of the zone.
struct ZonesEditor: View {
    let project: MapProject
    let state: LookState

    var body: some View {
        let draft = state.draft(project, "theme.json")
        let zones = draft.value[["zones"]]?.arrayValue ?? []
        let theme = LookAtmosphere.theme(draft.value, project: project)
        let mars = LookAtmosphere.isMars(project)
        let selected = state.zone.flatMap { zones.indices.contains($0) ? $0 : nil }
        HStack(spacing: 0) {
            ZoneList(project: project, state: state, draft: draft, zones: zones)
                .frame(width: 250)
            Divider()
            if let i = selected {
                VStack(spacing: 0) {
                    LookPresetStrip(draft: draft, zone: i).disabled(!draft.canEdit)
                    Divider()
                    Form {
                        if project.isReadOnly || draft.parseError != nil {
                            Section { LookBanner(project: project, parseError: draft.parseError, file: "theme.json") }
                        }
                        Section { LookIssueList(project: project, prefixes: ["theme.json zones[\(i)]"]) }
                        ZoneStretch(project: project, draft: draft, index: i, zones: zones)
                        ZoneIndoorsAndGate(draft: draft, index: i)
                        LookForm(project: project, target: LookTarget(draft: draft, base: ["zones", .index(i)]),
                                 inherited: LookAtmosphere.outside(theme, mars: mars), outsideTheme: theme,
                                 onAddTexture: { state.tab = .textures; state.importing = true })
                    }
                    .formStyle(.grouped)
                    .disabled(!draft.canEdit)
                }
                .frame(minWidth: 370, maxWidth: .infinity)
                Divider()
                let z = zones[i]
                LookPreview(project: project, route: z[["route"]]?.stringValue, lap: ZoneMath.middle(z), theme: theme, zone: i, mars: mars)
                    .frame(minWidth: 270, idealWidth: 340, maxWidth: 480)
            } else {
                ContentUnavailableView {
                    Label(zones.isEmpty ? "No zones yet" : "Choose a zone", systemImage: "square.split.diagonal.2x2")
                } description: {
                    Text("A zone gives a stretch of a route a look of its own (a desert that turns into a hellscape and back), makes it indoors, or stands a gate at its edges.")
                } actions: {
                    if zones.isEmpty, draft.canEdit, project.file?.routes.isEmpty == false {
                        Button("Add a Zone") { ZoneMath.add(draft: draft, state: state, route: project.file?.routes.first?.id) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// What the zones' editor works out.
enum ZoneMath {
    /// The middle of a zone, as a fraction of the lap (through the start line if it runs on past it).
    static func middle(_ z: JSONValue) -> Double {
        let from = z[["from"]]?.numberValue ?? 0, to = z[["to"]]?.numberValue ?? 1
        let span = from == 0 && to == 1 ? 1 : (to >= from ? to - from : to + 1 - from)
        let m = from + span / 2
        return m >= 1 ? m - 1 : m
    }

    /// A new zone on `route`, from 40% to 60% of the lap, selected.
    @MainActor static func add(draft: JSONDraft, state: LookState, route: String?) {
        guard let route else { return }
        let n = draft.value[["zones"]]?.arrayValue?.count ?? 0
        draft.update("Add Zone") { v in
            v.set(["zones", .index(n)], .object(["route": .string(route), "from": .number(0.4), "to": .number(0.6), "blend": .number(40)]))
        }
        draft.commit()
        state.zone = n
    }

    /// The parts of a lap a zone covers, as fractions: one stretch, or two where it runs on through the start line.
    static func stretches(from: Double, to: Double) -> [ClosedRange<Double>] {
        if from == 0 && to == 1 { return [0...1] }
        if to >= from { return [from...to] }
        return [from...1, 0...to]
    }

    /// The colour that stands for a zone on its lap: its sky's horizon, fog, road or ground colour, or the indoors'
    /// light.
    static func colour(_ z: JSONValue) -> UInt32? {
        for p: [LookStep] in [["sky", "horizon"], ["fog", "color"], ["indoors", "light"], ["road", "color"], ["ground", "color"], ["water", "color"]] {
            if let c = LookColour.parse(z[p]) { return c }
        }
        return nil
    }
}

private struct ZoneList: View {
    let project: MapProject
    let state: LookState
    let draft: JSONDraft
    let zones: [JSONValue]

    var body: some View {
        let routes = project.file?.routes ?? []
        VStack(spacing: 0) {
            List(selection: Binding(get: { state.zone }, set: { state.zone = $0 })) {
                ForEach(routes, id: \.id) { r in
                    let mine = zones.indices.filter { zones[$0][["route"]]?.stringValue == r.id }
                    Section {
                        LapBar(zones: zones, route: r.id, selected: state.zone)
                            .frame(height: 16)
                            .listRowSeparator(.hidden)
                            .selectionDisabled()
                        ForEach(mine, id: \.self) { i in ZoneRow(zone: zones[i], index: i).tag(i) }
                        if mine.isEmpty { Text("No zones on this route").font(.caption).foregroundStyle(.secondary).selectionDisabled() }
                    } header: {
                        Text(r.name)
                    }
                }
                let orphans = zones.indices.filter { i in !routes.contains { $0.id == zones[i][["route"]]?.stringValue } }
                if !orphans.isEmpty {
                    Section("On no route of this map") {
                        ForEach(orphans, id: \.self) { i in ZoneRow(zone: zones[i], index: i).tag(i) }
                    }
                }
            }
            .listStyle(.sidebar)
            .contextMenu(forSelectionType: Int.self) { sel in
                if let i = sel.first { menu(i) }
            }
            .onKeyPress(.delete) {
                guard draft.canEdit, let i = state.zone else { return .ignored }
                delete(i)
                return .handled
            }
            Divider()
            HStack(spacing: 4) {
                Menu {
                    ForEach(routes, id: \.id) { r in
                        Button("On \(r.name)") { ZoneMath.add(draft: draft, state: state, route: r.id) }
                    }
                } label: { Image(systemName: "plus").accessibilityLabel("Add a zone") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Add a zone")
                    .disabled(!draft.canEdit || routes.isEmpty)
                Button { if let i = state.zone { delete(i) } } label: { Image(systemName: "minus").accessibilityLabel("Delete the zone") }
                    .buttonStyle(.borderless)
                    .help("Delete the zone")
                    .disabled(!draft.canEdit || state.zone == nil)
                Spacer()
                Button { if let i = state.zone { move(i, by: -1) } } label: { Image(systemName: "arrow.up").accessibilityLabel("Move earlier") }
                    .buttonStyle(.borderless)
                    .help("Earlier in the list (where zones overlap, the later one wins)")
                    .disabled(!draft.canEdit || (state.zone ?? 0) == 0)
                Button { if let i = state.zone { move(i, by: 1) } } label: { Image(systemName: "arrow.down").accessibilityLabel("Move later") }
                    .buttonStyle(.borderless)
                    .help("Later in the list (where zones overlap, the later one wins)")
                    .disabled(!draft.canEdit || state.zone == nil || state.zone! >= zones.count - 1)
            }
            .padding(8)
        }
    }

    @ViewBuilder private func menu(_ i: Int) -> some View {
        Button("Duplicate") { duplicate(i) }.disabled(!draft.canEdit)
        Button("Delete", role: .destructive) { delete(i) }.disabled(!draft.canEdit)
    }

    private func duplicate(_ i: Int) {
        draft.update("Duplicate Zone") { v in
            guard var list = v[["zones"]]?.arrayValue, list.indices.contains(i) else { return }
            list.insert(list[i], at: i + 1)
            v.set(["zones"], .array(list))
        }
        state.zone = i + 1
    }

    private func delete(_ i: Int) {
        draft.update("Delete Zone") { v in
            guard var list = v[["zones"]]?.arrayValue, list.indices.contains(i) else { return }
            list.remove(at: i)
            v.set(["zones"], list.isEmpty ? nil : .array(list))
        }
        draft.commit()
        state.zone = zones.count > 1 ? min(i, zones.count - 2) : nil
    }

    private func move(_ i: Int, by d: Int) {
        draft.update("Move Zone") { v in
            guard var list = v[["zones"]]?.arrayValue, list.indices.contains(i), list.indices.contains(i + d) else { return }
            list.swapAt(i, i + d)
            v.set(["zones"], .array(list))
        }
        draft.commit()
        state.zone = i + d
    }
}

/// One zone in the list: where it runs and what it gives.
private struct ZoneRow: View {
    let zone: JSONValue
    let index: Int
    var body: some View {
        let from = zone[["from"]]?.numberValue ?? 0, to = zone[["to"]]?.numberValue ?? 1
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(ZoneMath.colour(zone).map { Color(cgColor: LookColourRow.cg($0)) } ?? Color.gray.opacity(0.4))
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text("Zone \(index + 1) · \(Self.pct(from)) → \(Self.pct(to))").font(.body.monospacedDigit())
                HStack(spacing: 5) {
                    ForEach(Self.gives(zone), id: \.0) { g in Image(systemName: g.1).help(g.0) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    static func pct(_ x: Double) -> String { String(format: "%.1f%%", x * 100) }

    /// What a zone gives, as (what, symbol).
    static func gives(_ z: JSONValue) -> [(String, String)] {
        var out: [(String, String)] = []
        let o = z.objectValue ?? [:]
        if o["indoors"] != nil { out.append(("Indoors", "house")) }
        if o["gate"] != nil { out.append(("Gate", "circle.circle")) }
        if o["sky"] != nil { out.append(("Sky", "cloud.sun")) }
        if o["sun"] != nil { out.append(("Sun", "sun.max")) }
        if o["ambient"] != nil { out.append(("Ambient light", "lightbulb")) }
        if o["fog"] != nil { out.append(("Fog", "cloud.fog")) }
        if o["ground"] != nil { out.append(("Ground", "square.bottomhalf.filled")) }
        if o["road"] != nil { out.append(("Road", "road.lanes")) }
        if o["water"] != nil { out.append(("Water", "drop")) }
        if o["music"] != nil { out.append(("Music", "music.note")) }
        return out
    }
}

/// A route's lap as a bar, its zones as coloured stretches on it (the chosen one outlined).
struct LapBar: View {
    let zones: [JSONValue]
    let route: String
    let selected: Int?

    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 2)
            ctx.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(.gray.opacity(0.2)))
            for (i, z) in zones.enumerated() where z[["route"]]?.stringValue == route {
                let from = z[["from"]]?.numberValue ?? 0, to = z[["to"]]?.numberValue ?? 1
                let c = ZoneMath.colour(z).map { Color(cgColor: LookColourRow.cg($0)) } ?? .gray
                for s in ZoneMath.stretches(from: from, to: to) {
                    let rect = CGRect(x: r.minX + r.width * s.lowerBound, y: r.minY, width: max(r.width * (s.upperBound - s.lowerBound), 2), height: r.height)
                    ctx.fill(Path(rect), with: .color(c.opacity(z[["indoors"]] != nil && z[["sky"]] == nil ? 0.55 : 0.9)))
                    if i == selected { ctx.stroke(Path(rect.insetBy(dx: -0.5, dy: -1.5)), with: .color(.accentColor), lineWidth: 2) }
                }
            }
            // The start line.
            ctx.fill(Path(CGRect(x: r.minX, y: 0, width: 2, height: size.height)), with: .color(.primary.opacity(0.6)))
        }
        .help("The lap from the start line (left) round to it again (right), with this route's zones on it")
    }
}

/// A zone's route and stretch.
private struct ZoneStretch: View {
    let project: MapProject
    let draft: JSONDraft
    let index: Int
    let zones: [JSONValue]

    var body: some View {
        let t = LookTarget(draft: draft, base: ["zones", .index(index)])
        let routes = project.file?.routes ?? []
        let route = t.text(["route"]) ?? ""
        let lap = project.report?.routes.first { $0.id == route }?.lapLength
        Section("Where") {
            Picker("Route", selection: Binding(get: { route }, set: { t.set(["route"], .string($0), "Change Zone's Route") })) {
                ForEach(routes, id: \.id) { r in Text(r.name).tag(r.id) }
            }
            if !routes.isEmpty, !routes.contains(where: { $0.id == route }) {
                Text("“\(route)” isn't one of the map's routes: choose one.").font(.caption).foregroundStyle(.red)
            }
            LapBar(zones: zones, route: route, selected: index).frame(height: 18)
            LookNumberRow(title: "From", help: "Where it starts, as a share of the lap from the start line", value: t.number(["from"]), range: 0...1, places: 4,
                          unit: lap.map { String(format: "%.2f km", (t.number(["from"]) ?? 0) * $0 / 1000) } ?? "", required: true,
                          set: { t.set(["from"], .number($0 ?? 0), "Change Zone's Start") })
            LookNumberRow(title: "To", help: "Where it ends; below ‘from' it runs on through the start line (0 to 1 is the whole lap)",
                          value: t.number(["to"]), range: 0...1, places: 4,
                          unit: lap.map { String(format: "%.2f km", (t.number(["to"]) ?? 1) * $0 / 1000) } ?? "", required: true,
                          set: { t.set(["to"], .number($0 ?? 1), "Change Zone's End") })
            LookNumberRow(title: "Blend", help: "Metres over which the world changes, centred on each edge (give a zone with gates a short one)",
                          value: t.number(["blend"]), inherited: 40, inheritedNote: "40 m", range: 0...2000, slider: 0...200, places: 0, unit: "m",
                          set: t.setNumber(["blend"], "Change Zone's Blend"))
            if let lap {
                let from = t.number(["from"]) ?? 0, to = t.number(["to"]) ?? 1
                let span = from == 0 && to == 1 ? 1 : (to >= from ? to - from : to + 1 - from)
                Text(String(format: "%.2f km of a %.2f km lap", span * lap / 1000, lap / 1000)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// A zone's indoor stretch and its gate.
private struct ZoneIndoorsAndGate: View {
    let draft: JSONDraft
    let index: Int

    var body: some View {
        let t = LookTarget(draft: draft, base: ["zones", .index(index)])
        let indoors = t.get(["indoors"]) != nil, gate = t.get(["gate"]) != nil
        Section {
            Toggle(isOn: Binding(get: { indoors }, set: { on in
                t.set(["indoors"], on ? .object(["light": .string("#b4b8bc"), "strength": .number(1), "ceiling": .number(6), "width": .number(14), "clear": .number(30)]) : nil,
                      on ? "Make Zone Indoors" : "Make Zone Outdoors")
            })) {
                Text("Indoors").help("Inside a building you've modelled round the road: no sky, sun or rain; its own light, the lamps on")
            }
            if indoors {
                let p: [LookStep] = ["indoors"]
                LookColourRow(title: "Light", value: t.colour(p + ["light"]), inherited: 0xB4B8BC, required: true, set: t.setColour(p + ["light"], "Indoor Light"))
                LookNumberRow(title: "Strength", value: t.number(p + ["strength"]), inherited: 1, range: 0...2, required: true, set: t.setNumber(p + ["strength"], "Indoor Light"))
                LookColourRow(title: "Lamps", help: "The colour of the lamps (the models' lamplight) and the riders' lights", value: t.colour(p + ["lamps"]),
                              inherited: 0xFFE6C4, inheritedNote: "Warm white", set: t.setColour(p + ["lamps"], "Indoor Lamps"))
                LookNumberRow(title: "Ceiling", help: "Metres above the road: the camera stays under it", value: t.number(p + ["ceiling"]), inherited: 6,
                              range: 2.5...40, places: 1, unit: "m", required: true, set: t.setNumber(p + ["ceiling"], "Ceiling Height"))
                LookNumberRow(title: "Wall to wall", help: "Metres: the camera stays between the walls", value: t.number(p + ["width"]), inherited: 14,
                              range: 4...100, places: 1, unit: "m", required: true, set: t.setNumber(p + ["width"], "Indoor Width"))
                LookNumberRow(title: "Kept clear", help: "Metres either side of the road kept clear of Bikar's own scenery (crowd, boards, trees)",
                              value: t.number(p + ["clear"]), inherited: 30, range: 0...200, places: 0, unit: "m", required: true,
                              set: t.setNumber(p + ["clear"], "Indoor Clearance"))
                Text("Give it a short fog (far 100–300 m) in the colour you want to see down a corridor.").font(.caption).foregroundStyle(.secondary)
            }
        } header: { Text("Indoors") }
        Section {
            Toggle(isOn: Binding(get: { gate }, set: { on in
                t.set(["gate"], on ? .object(["at": .string("both"), "color": .string("#ff6a20"), "accent": .string("#ffc040"), "look": .string("haze"),
                                             "radius": .number(6), "flash": .number(0.7)]) : nil, on ? "Add Gate" : "Remove Gate")
                if on, (t.number(["blend"]) ?? 40) > 10 { t.set(["blend"], .number(6), "Add Gate") }
            })) {
                Text("Gate").help("A portal across the road at the zone's edges: riding through it flashes, and the zone's look takes over")
            }
            if gate {
                let p: [LookStep] = ["gate"]
                Picker("Stands at", selection: Binding(get: { t.text(p + ["at"]) ?? "start" }, set: { t.set(p + ["at"], .string($0), "Change Gate") })) {
                    Text("The start").tag("start"); Text("The end").tag("end"); Text("Both ends").tag("both")
                }
                Picker("Look", selection: Binding(get: { t.text(p + ["look"]) ?? "haze" }, set: { t.set(p + ["look"], .string($0), "Change Gate") })) {
                    Text("Haze (rolling bands)").tag("haze"); Text("Grid").tag("grid")
                }
                LookColourRow(title: "Colour", value: t.colour(p + ["color"]), inherited: 0xFF6A20, required: true, set: t.setColour(p + ["color"], "Gate Colour"))
                LookColourRow(title: "Accent", value: t.colour(p + ["accent"]), inherited: 0xFFC040, required: true, set: t.setColour(p + ["accent"], "Gate Accent"))
                LookNumberRow(title: "Radius", help: "The ring's centre is 0.27 of it above the road: build that much room round it",
                              value: t.number(p + ["radius"]), inherited: 6, range: 3...12, places: 1, unit: "m", required: true, set: t.setNumber(p + ["radius"], "Gate Size"))
                LookNumberRow(title: "Flash", value: t.number(p + ["flash"]), inherited: 0.7, range: 0...1, required: true, set: t.setNumber(p + ["flash"], "Gate Flash"))
            }
        } header: { Text("Gate") }
    }
}
