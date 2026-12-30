import SwiftUI
import BikarCore

/// Look's Cast tab: the bots who ride the map (cast.json's `riders`, in the order they join a ride) and its own
/// crowd (crowds.json). Each rider's name, emoji, skin, specialty, personality, numbers, bio and lines, every piece
/// of text with the name filter's verdict beside it, as the map's check will judge it.
struct CastEditor: View {
    let project: MapProject
    let state: LookState

    var body: some View {
        let draft = state.draft(project, "cast.json")
        let riders = draft.value[["riders"]]?.arrayValue ?? []
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { state.showCrowd ? -1 : state.rider }, set: { v in
                    if v == -1 { state.showCrowd = true } else { state.showCrowd = false; state.rider = v }
                })) {
                    Section("Riders, in the order they join") {
                        ForEach(Array(riders.enumerated()), id: \.offset) { i, r in CastRow(project: project, rider: r).tag(i) }
                        if riders.isEmpty { Text("No riders yet").foregroundStyle(.secondary).selectionDisabled() }
                    }
                    Section("Spectators") {
                        Label("The crowd", systemImage: "person.3.sequence").tag(-1)
                    }
                }
                .listStyle(.sidebar)
                .contextMenu(forSelectionType: Int.self) { sel in
                    if let i = sel.first, i >= 0 {
                        Button("Duplicate") { duplicate(i, draft) }.disabled(!draft.canEdit)
                        Button("Delete", role: .destructive) { delete(i, draft) }.disabled(!draft.canEdit)
                    }
                }
                .onKeyPress(.delete) {
                    guard draft.canEdit, !state.showCrowd, let i = state.rider else { return .ignored }
                    delete(i, draft)
                    return .handled
                }
                Divider()
                HStack(spacing: 4) {
                    Button { add(draft) } label: { Image(systemName: "plus").accessibilityLabel("Add a rider") }
                        .buttonStyle(.borderless).help("Add a rider").disabled(!draft.canEdit || riders.count >= MapWadLimits.standard.castRiders)
                    Button { if let i = state.rider, !state.showCrowd { delete(i, draft) } } label: { Image(systemName: "minus").accessibilityLabel("Delete the rider") }
                        .buttonStyle(.borderless).help("Delete the rider").disabled(!draft.canEdit || state.rider == nil || state.showCrowd)
                    Spacer()
                    Button { if let i = state.rider { move(i, -1, draft) } } label: { Image(systemName: "arrow.up").accessibilityLabel("Move earlier") }
                        .buttonStyle(.borderless).help("Earlier: joins a ride sooner").disabled(!draft.canEdit || (state.rider ?? 0) == 0 || state.showCrowd)
                    Button { if let i = state.rider { move(i, 1, draft) } } label: { Image(systemName: "arrow.down").accessibilityLabel("Move later") }
                        .buttonStyle(.borderless).help("Later").disabled(!draft.canEdit || state.rider == nil || state.rider! >= riders.count - 1 || state.showCrowd)
                }
                .padding(8)
            }
            .frame(width: 230)
            Divider()
            if state.showCrowd {
                CrowdEditor(project: project, state: state)
            } else if let i = state.rider, riders.indices.contains(i) {
                RiderForm(project: project, state: state, draft: draft, index: i)
            } else {
                ContentUnavailableView {
                    Label(riders.isEmpty ? "No cast yet" : "Choose a rider", systemImage: "person.3")
                } description: {
                    Text("The cast are the bots who ride this map in solo rides: in this order, as many as the ride has room for. Each races as its specialty and strength say, and talks as its personality does, with lines of its own.")
                } actions: {
                    if riders.isEmpty { Button("Add a Rider") { add(draft) }.buttonStyle(.borderedProminent).disabled(!draft.canEdit) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func add(_ draft: JSONDraft) {
        let riders = draft.value[["riders"]]?.arrayValue ?? []
        let ids = Set(riders.compactMap { $0[["id"]]?.stringValue })
        var n = riders.count + 1
        while ids.contains("rider-\(n)") { n += 1 }
        let skin = project.files.keys.compactMap { if case .skin(let s)? = MapWad.kind(of: $0) { s } else { nil } }.sorted().first
        var r: [String: JSONValue] = ["id": .string("rider-\(n)"), "name": .string("Rider \(n)"), "emoji": .string("🚴"),
                                      "specialty": .string("all-rounder"), "personality": .string("friendly")]
        if let skin { r["skin"] = .string(skin) }
        draft.update("Add Rider") { $0.set(["riders", .index(riders.count)], .object(r)) }
        draft.commit()
        state.showCrowd = false
        state.rider = riders.count
    }

    private func duplicate(_ i: Int, _ draft: JSONDraft) {
        draft.update("Duplicate Rider") { v in
            guard var list = v[["riders"]]?.arrayValue, list.indices.contains(i), case .object(var r) = list[i] else { return }
            let ids = Set(list.compactMap { $0[["id"]]?.stringValue })
            r["id"] = .string(LookPictures.unique(r["id"]?.stringValue ?? "rider", taken: ids))
            list.insert(.object(r), at: i + 1)
            v.set(["riders"], .array(list))
        }
        draft.commit()
        state.rider = i + 1
    }

    private func delete(_ i: Int, _ draft: JSONDraft) {
        draft.update("Delete Rider") { v in
            guard var list = v[["riders"]]?.arrayValue, list.indices.contains(i) else { return }
            list.remove(at: i)
            v.set(["riders"], .array(list))
        }
        draft.commit()
        let n = draft.value[["riders"]]?.arrayValue?.count ?? 0
        state.rider = n == 0 ? nil : min(i, n - 1)
    }

    private func move(_ i: Int, _ d: Int, _ draft: JSONDraft) {
        draft.update("Move Rider") { v in
            guard var list = v[["riders"]]?.arrayValue, list.indices.contains(i), list.indices.contains(i + d) else { return }
            list.swapAt(i, i + d)
            v.set(["riders"], .array(list))
        }
        draft.commit()
        state.rider = i + d
    }
}

/// The text rules a rider's words are judged by (`MapCastRider`'s, as the map's check applies them).
enum CastText {
    static func nameProblem(_ s: String) -> String? { MapCastRider.riderNameProblem(s) }
    static func emojiProblem(_ s: String) -> String? {
        if !MapCastRider.isEmoji(s) { return "one emoji, nothing else" }
        if MapCastRider.isRude(s) { return "not an emoji a rider can have" }
        return nil
    }
    static func bioProblem(_ s: String) -> String? {
        if let p = MapText.problem(s, .blurb) { return p }
        if s.count > MapCastRider.bioLength { return "\(MapCastRider.bioLength) characters at most (this is \(s.count))" }
        return nil
    }
    static func lineProblem(_ s: String) -> String? { MapCastRider.lineProblem(s) }
    static func idProblem(_ s: String, others: Set<String>) -> String? {
        if !MapText.isIdentifier(s) { return "2–40 of a–z, 0–9 and hyphens" }
        if others.contains(s) { return "another rider has it" }
        return nil
    }

    /// The events a map's lines can be for, in the order a race meets them, with what each is.
    static let events: [(String, String)] = [
        ("warmup", "Warming up"), ("start", "At the start"), ("idle", "Chatting on the road"), ("climbAhead", "A climb ahead"),
        ("forkAhead", "A fork ahead"), ("attack", "Attacking"), ("coverAttack", "Covering your attack"), ("passedYou", "Passing you"),
        ("youPassed", "When you pass them"), ("leading", "Leading the race"), ("trailing", "Behind you"), ("cracked", "Cracking"),
        ("halfway", "Halfway"), ("powerUp", "Taking a power-up"), ("leadOut", "Leading out a sprint"), ("segmentTaken", "Taking a climb or sprint"),
        ("segmentLost", "Losing a climb or sprint"), ("finalKm", "The final kilometre"), ("beatYou", "Beating you"), ("lostToYou", "Losing to you"),
    ]
    static func title(_ e: String) -> String { events.first { $0.0 == e }?.1 ?? e }

    static let specialties: [(String, String)] = [
        ("climber", "Climber"), ("sprinter", "Sprinter"), ("rouleur", "Rouleur"), ("puncheur", "Puncheur"), ("all-rounder", "All-rounder"),
        ("time-trialist", "Time-trialist"), ("diesel", "Diesel"), ("breakaway", "Breakaway artist"),
    ]
    static let personalities: [(String, String)] = [
        ("roaster", "Roaster (teases you)"), ("friendly", "Friendly"), ("hype", "Show-off"), ("coach", "Coach (gives tips)"), ("deadpan", "Deadpan"),
        ("rival", "Rival"), ("chaotic", "Chaotic"), ("philosopher", "Philosopher"),
    ]
}

private struct CastRow: View {
    let project: MapProject
    let rider: JSONValue
    var body: some View {
        let name = rider[["name"]]?.stringValue ?? "?"
        let emoji = rider[["emoji"]]?.stringValue ?? ""
        let skin = rider[["skin"]]?.stringValue
        let colour = skin.flatMap { LookColour.parse(project.json("skins/\($0).json")?[["color"]]) }
        let bad = CastText.nameProblem(name) != nil || CastText.emojiProblem(emoji) != nil || CastText.bioProblem(rider[["bio"]]?.stringValue ?? "") != nil
        HStack(spacing: 8) {
            Text(emoji).font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
                Text([CastText.specialties.first { $0.0 == rider[["specialty"]]?.stringValue }?.1,
                      CastText.personalities.first { $0.0 == rider[["personality"]]?.stringValue }?.1.components(separatedBy: " (").first].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let colour { Circle().fill(Color(cgColor: LookColourRow.cg(colour))).frame(width: 10, height: 10).help("Rides in \(skin!)") }
            if bad { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).help("Some of its text isn't allowed") }
        }
    }
}

private struct RiderForm: View {
    let project: MapProject
    let state: LookState
    let draft: JSONDraft
    let index: Int

    var body: some View {
        let t = LookTarget(draft: draft, base: ["riders", .index(index)])
        let riders = draft.value[["riders"]]?.arrayValue ?? []
        let others = Set(riders.enumerated().filter { $0.offset != index }.compactMap { $0.element[["id"]]?.stringValue })
        let skins = project.files.keys.compactMap { if case .skin(let s)? = MapWad.kind(of: $0) { s } else { nil } }.sorted()
        let name = t.text(["name"]) ?? "", emoji = t.text(["emoji"]) ?? "", bio = t.text(["bio"]) ?? "", id = t.text(["id"]) ?? ""
        Form {
            if project.isReadOnly || draft.parseError != nil {
                Section { LookBanner(project: project, parseError: draft.parseError, file: "cast.json") }
            }
            Section { LookIssueList(project: project, prefixes: ["cast.json riders[\(index)]", "cast.json"]) }
            Section {
                RiderCard(project: project, rider: t.object)
            }
            Section("Who") {
                field("Name", text: Binding(get: { name }, set: { t.set(["name"], .string($0), "Rename Rider") }), problem: CastText.nameProblem(name), okText: "Passes the name filter")
                field("Emoji", text: Binding(get: { emoji }, set: { t.set(["emoji"], .string($0), "Change Emoji") }), problem: CastText.emojiProblem(emoji), okText: "One emoji")
                field("ID", text: Binding(get: { id }, set: { t.set(["id"], .string($0), "Change Rider's ID") }), problem: CastText.idProblem(id, others: others), okText: "Unique")
                Picker("Skin", selection: Binding(get: { t.text(["skin"]) ?? "" }, set: { t.set(["skin"], $0.isEmpty ? nil : .string($0), "Change Rider's Skin") })) {
                    Text("A colour of Bikar's").tag("")
                    ForEach(skins, id: \.self) { s in Text(project.json("skins/\(s).json")?[["name"]]?.stringValue ?? s).tag(s) }
                }
                if skins.isEmpty { Button("Make a skin in Skins…") { state.tab = .skins }.buttonStyle(.borderless).foregroundStyle(.tint) }
            }
            Section("How it rides") {
                Picker("Specialty", selection: Binding(get: { t.text(["specialty"]) ?? "all-rounder" }, set: { t.set(["specialty"], .string($0), "Change Specialty") })) {
                    ForEach(CastText.specialties, id: \.0) { Text($0.1).tag($0.0) }
                }
                Picker("Personality", selection: Binding(get: { t.text(["personality"]) ?? "friendly" }, set: { t.set(["personality"], .string($0), "Change Personality") })) {
                    ForEach(CastText.personalities, id: \.0) { Text($0.1).tag($0.0) }
                }
                LookNumberRow(title: "Strength", help: "1 is your match; 1.05 is 5% stronger", value: t.number(["strength"]), inherited: 1, inheritedNote: "Your match",
                              range: 0.8...1.2, places: 2, set: t.setNumber(["strength"], "Change Strength"))
                LookNumberRow(title: "Aggression", help: "How often it attacks", value: t.number(["aggression"]), inherited: 0.5, inheritedNote: "0.5",
                              range: 0...1, places: 2, set: t.setNumber(["aggression"], "Change Aggression"))
                LookNumberRow(title: "Chattiness", help: "How often it talks", value: t.number(["chattiness"]), inherited: 0.5, inheritedNote: "0.5",
                              range: 0...1, places: 2, set: t.setNumber(["chattiness"], "Change Chattiness"))
            }
            Section {
                TextEditor(text: Binding(get: { bio }, set: { t.set(["bio"], $0.isEmpty ? nil : .string($0), "Change Bio") }))
                    .frame(minHeight: 54)
                HStack {
                    LookVerdict(problem: CastText.bioProblem(bio), okText: "Passes the text rules")
                    Spacer()
                    Text("\(bio.count) of \(MapCastRider.bioLength)").font(.caption.monospacedDigit()).foregroundStyle(bio.count > MapCastRider.bioLength ? .red : .secondary)
                }
            } header: { Text("Bio") }
            LinesSection(target: t)
        }
        .formStyle(.grouped)
        .disabled(!draft.canEdit)
    }

    private func field(_ title: String, text: Binding<String>, problem: String?, okText: String) -> some View {
        LabeledContent(title) {
            VStack(alignment: .trailing, spacing: 2) {
                TextField(title, text: text).multilineTextAlignment(.trailing)
                LookVerdict(problem: problem, okText: okText)
            }
        }
    }
}

/// A rider as the ride introduces it.
private struct RiderCard: View {
    let project: MapProject
    let rider: JSONValue
    var body: some View {
        let skin = rider[["skin"]]?.stringValue
        let colour = skin.flatMap { LookColour.parse(project.json("skins/\($0).json")?[["color"]]) } ?? 0x2E6BD8
        let strength = rider[["strength"]]?.numberValue ?? 1
        HStack(spacing: 14) {
            Text(rider[["emoji"]]?.stringValue ?? "").font(.system(size: 40))
                .frame(width: 64, height: 64)
                .background(Color(cgColor: LookColourRow.cg(colour)).opacity(0.35), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(rider[["name"]]?.stringValue ?? "").font(.title3.bold())
                Text([CastText.specialties.first { $0.0 == rider[["specialty"]]?.stringValue }?.1,
                      CastText.personalities.first { $0.0 == rider[["personality"]]?.stringValue }?.1.components(separatedBy: " (").first].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                Text(strength == 1 ? "Your match" : strength > 1 ? String(format: "%.0f%% stronger than you", (strength - 1) * 100) : String(format: "%.0f%% weaker than you", (1 - strength) * 100))
                    .font(.caption).foregroundStyle(.secondary)
                if let bio = rider[["bio"]]?.stringValue { Text("“\(bio)”").font(.callout).italic().lineLimit(3) }
            }
        }
    }
}

/// A rider's own lines, by event, each with its verdict.
private struct LinesSection: View {
    let target: LookTarget

    var body: some View {
        let t = target
        let lines = t.get(["lines"])?.objectValue ?? [:]
        let events = CastText.events.map(\.0).filter { lines[$0] != nil } + lines.keys.filter { e in !CastText.events.contains { $0.0 == e } }.sorted()
        Section {
            Text("Said beside its personality's own (each twice as likely as one of those). Fill in {user} (the rider's name), {gap}, {grade}, {len}, {cad} or {left}. Up to 20 lines an event, 140 characters each.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(events, id: \.self) { e in
                let list = lines[e]?.arrayValue?.compactMap(\.stringValue) ?? []
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(CastText.title(e)).font(.headline)
                        Text(e).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Spacer()
                        Button("Add Line", systemImage: "plus") {
                            t.set(["lines", .key(e), .index(list.count)], .string("New line, {user}."), "Add Line")
                        }
                        .buttonStyle(.borderless).labelStyle(.iconOnly).help("Add a line").disabled(list.count >= MapCastRider.linesPerEvent)
                    }
                    if !MapCastRider.events.contains(e) { Text("Not an event this version knows: its lines are ignored.").font(.caption).foregroundStyle(.orange) }
                    ForEach(Array(list.enumerated()), id: \.offset) { i, line in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                TextField("A line", text: Binding(get: { line }, set: { t.set(["lines", .key(e), .index(i)], .string($0), "Change Line") }))
                                    .textFieldStyle(.roundedBorder)
                                Text("\(line.count)").font(.caption.monospacedDigit()).foregroundStyle(line.count > MapCastRider.lineLength ? .red : .secondary).frame(width: 28)
                                Button { remove(e, i, count: list.count) } label: { Image(systemName: "minus.circle").accessibilityLabel("Remove the line") }
                                    .buttonStyle(.borderless).help("Remove the line")
                            }
                            LookVerdict(problem: CastText.lineProblem(line), okText: "OK")
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            Menu("Add Lines For…") {
                ForEach(CastText.events.filter { lines[$0.0] == nil }, id: \.0) { e in
                    Button(e.1) { t.set(["lines", .key(e.0)], .array([.string("New line, {user}.")]), "Add Lines") }
                }
            }
        } header: { Text("Lines") }
    }

    private func remove(_ e: String, _ i: Int, count: Int) {
        if count <= 1 { target.set(["lines", .key(e)], nil, "Remove Line") } else { target.set(["lines", .key(e), .index(i)], nil, "Remove Line") }
    }
}

// MARK: - The crowd

/// crowds.json: the map's own crowd, by country: which models it's made of, how each copy varies, and the share
/// waving a flag.
private struct CrowdEditor: View {
    let project: MapProject
    let state: LookState
    @State private var country: String?

    static let countries = ["all", "coast", "village", "forest", "desert", "alpine", "snow", "city", "grid", "mars"]
    static let basePeople = ["base:man", "base:woman", "base:child", "base:spectator", "base:spectator-mars-1", "base:spectator-mars-2",
                             "base:spectator-mars-3", "base:spectator-mars-4", "base:spectator-mars-5", "base:spectator-mars-6"]

    var body: some View {
        let draft = state.draft(project, "crowds.json")
        let crowds = draft.value[["crowds"]]?.objectValue ?? [:]
        let mine = project.files.keys.compactMap { p -> String? in if case .model(let n, .near)? = MapWad.kind(of: p) { n } else { nil } }.sorted()
        let chosen = country.flatMap { crowds[$0] != nil ? $0 : nil } ?? crowds.keys.sorted().first
        Form {
            if project.isReadOnly || draft.parseError != nil {
                Section { LookBanner(project: project, parseError: draft.parseError, file: "crowds.json") }
            }
            Section { LookIssueList(project: project, prefixes: ["crowds.json"]) }
            Section {
                Text("The crowd stands where the ride puts its spectators (the climbs, the sprints, the start and the finish); this says who they are, country by country. Give each model arm-left and arm-right parts so it can cheer.")
                    .font(.callout).foregroundStyle(.secondary)
                Picker("Country", selection: Binding(get: { chosen ?? "" }, set: { country = $0 })) {
                    if crowds.isEmpty { Text("None yet").tag("") }
                    ForEach(crowds.keys.sorted(), id: \.self) { Text($0 == "all" ? "Every country" : $0.capitalized).tag($0) }
                }
                Menu("Add a Crowd For…") {
                    ForEach(Self.countries.filter { crowds[$0] == nil }, id: \.self) { c in
                        Button(c == "all" ? "Every country" : c.capitalized) {
                            draft.update("Add Crowd") { $0.set(["crowds", .key(c)], .object(["models": .array([.string("base:man"), .string("base:woman")])])) }
                            draft.commit()
                            country = c
                        }
                    }
                }
            }
            if let c = chosen {
                let t = LookTarget(draft: draft, base: ["crowds", .key(c)])
                let models = Set(t.get(["models"])?.arrayValue?.compactMap(\.stringValue) ?? [])
                Section("Who's in it") {
                    ForEach(mine.map { ($0, $0) } + Self.basePeople.map { ($0, $0) }, id: \.0) { ref, title in
                        Toggle(title, isOn: Binding(get: { models.contains(ref) }, set: { on in
                            var list = t.get(["models"])?.arrayValue?.compactMap(\.stringValue) ?? []
                            if on { list.append(ref) } else { list.removeAll { $0 == ref } }
                            t.set(["models"], .array(list.map { .string($0) }), "Change Crowd")
                        }))
                    }
                }
                Section("How they vary") {
                    LookNumberRow(title: "Waving a flag", help: "The share of the crowd with a flag", value: t.number(["flags"]), inherited: 0, inheritedNote: "None",
                                  range: 0...1, set: t.setNumber(["flags"], "Change Flags"))
                    LookNumberRow(title: "Smallest", value: t.get(["vary", "scale"])?.arrayValue?.first?.numberValue, inherited: 1, inheritedNote: "As modelled",
                                  range: 0.1...10, slider: 0.5...1.5, set: { x in setScale(t, lo: x) })
                    LookNumberRow(title: "Largest", value: t.get(["vary", "scale"])?.arrayValue?.last?.numberValue, inherited: 1, inheritedNote: "As modelled",
                                  range: 0.1...10, slider: 0.5...1.5, set: { x in setScale(t, hi: x) })
                    if let tints = t.get(["vary", "tint"])?.objectValue, !tints.isEmpty {
                        ForEach(tints.keys.sorted(), id: \.self) { k in
                            LabeledContent(k) {
                                HStack(spacing: 2) {
                                    ForEach(Array((tints[k]?.arrayValue ?? []).compactMap { LookColour.parse($0) }.enumerated()), id: \.offset) { _, col in
                                        RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: LookColourRow.cg(col))).frame(width: 14, height: 14)
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    Button("Remove This Crowd", role: .destructive) {
                        draft.update("Remove Crowd") { $0.set(["crowds", .key(c)], nil) }
                        draft.commit()
                        country = nil
                    }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(!draft.canEdit)
    }

    /// Sets one end of the crowd's size range (nil for both ends: as modelled).
    private func setScale(_ t: LookTarget, lo: Double? = nil, hi: Double? = nil) {
        guard lo != nil || hi != nil else { t.set(["vary", "scale"], nil, "Change Crowd Size"); return }
        let have = t.get(["vary", "scale"])?.arrayValue?.compactMap(\.numberValue) ?? []
        let a = lo ?? have.first ?? 1, b = hi ?? have.last ?? 1
        t.set(["vary", "scale"], .array([.number(min(a, b)), .number(max(a, b))]), "Change Crowd Size")
    }
}
