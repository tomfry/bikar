import SwiftUI
import BikarCore

/// Look's Materials tab: materials.json, what each `usemtl` name in the map's models means. The list holds the file's
/// materials and the names the models use that it doesn't have yet (drawn in their vertex colours until it does);
/// the chosen one's colour, texture, glow, roughness, sides and building material beside it, with the models that use it.
struct MaterialsEditor: View {
    let project: MapProject
    let state: LookState
    @State private var adding = false
    @State private var newName = ""

    var body: some View {
        let draft = state.draft(project, "materials.json")
        let defined = draft.value[["materials"]]?.objectValue ?? [:]
        let usedBy = MaterialUse.byMaterial(project.files)
        let undefined = usedBy.keys.filter { m in defined[m] == nil && !usedBy[m]!.contains { defined["\($0)/\(m)"] != nil } }.sorted()
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { state.material }, set: { state.material = $0 })) {
                    Section("In materials.json") {
                        ForEach(defined.keys.sorted(), id: \.self) { name in
                            MaterialRow(name: name, value: defined[name]!, project: project, uses: MaterialUse.models(of: name, usedBy)).tag(name)
                        }
                        if defined.isEmpty { Text("None yet").foregroundStyle(.secondary).selectionDisabled() }
                    }
                    if !undefined.isEmpty {
                        Section("Used by models, not in materials.json") {
                            ForEach(undefined, id: \.self) { name in
                                HStack {
                                    MaterialRow(name: name, value: nil, project: project, uses: usedBy[name] ?? [])
                                    Spacer()
                                    Button("Add") { add(name, draft: draft) }
                                        .buttonStyle(.borderless)
                                        .disabled(!draft.canEdit)
                                        .help("Add it to materials.json, to give it a colour, texture or glow")
                                }
                                .tag(name)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .contextMenu(forSelectionType: String.self) { sel in
                    if let n = sel.first, defined[n] != nil {
                        Button("Delete", role: .destructive) { delete(n, draft: draft) }.disabled(!draft.canEdit)
                    }
                }
                .onKeyPress(.delete) {
                    guard draft.canEdit, let n = state.material, defined[n] != nil else { return .ignored }
                    delete(n, draft: draft)
                    return .handled
                }
                Divider()
                HStack(spacing: 4) {
                    Button { newName = ""; adding = true } label: { Image(systemName: "plus").accessibilityLabel("Add a material") }
                        .buttonStyle(.borderless).help("Add a material").disabled(!draft.canEdit)
                    Button { if let n = state.material { delete(n, draft: draft) } } label: { Image(systemName: "minus").accessibilityLabel("Delete the material") }
                        .buttonStyle(.borderless).help("Delete the material")
                        .disabled(!draft.canEdit || state.material.map { defined[$0] == nil } ?? true)
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 260)
            Divider()
            Group {
                if let n = state.material, defined[n] != nil {
                    MaterialForm(project: project, state: state, draft: draft, name: n, uses: MaterialUse.models(of: n, usedBy))
                } else if let n = state.material, undefined.contains(n) {
                    ContentUnavailableView {
                        Label(n, systemImage: "swatchpalette")
                    } description: {
                        Text("\(MaterialUse.kindText(n))\n\nIt isn't in materials.json, so its faces are drawn in their vertex colours (or grey). Used by \((usedBy[n] ?? []).joined(separator: ", ")).")
                    } actions: {
                        Button("Add to materials.json") { add(n, draft: draft) }.buttonStyle(.borderedProminent).disabled(!draft.canEdit)
                    }
                } else {
                    ContentUnavailableView("Choose a material", systemImage: "swatchpalette",
                                           description: Text("A material gives the faces of the models that use it (by `usemtl` in their OBJ) a colour, a texture, a glow."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .alert("Add a material", isPresented: $adding) {
            TextField("Name (e.g. iron, or gate/iron for one model)", text: $newName)
            Button("Add") { add(newName.trimmingCharacters(in: .whitespaces), draft: draft) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name a model's faces use (usemtl). A name model/material is that material for one model only.")
        }
    }

    private func add(_ name: String, draft: JSONDraft) {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(parts.count), parts.allSatisfy(ModelNames.isValid) else { return }
        draft.update("Add Material") { $0.set(["materials", .key(name)], .object(["color": .string("#ffffff")])) }
        draft.commit()
        state.material = name
    }

    private func delete(_ name: String, draft: JSONDraft) {
        draft.update("Delete Material") { $0.set(["materials", .key(name)], nil) }
        draft.commit()
        if state.material == name { state.material = nil }
    }
}

/// Which models use which materials.
enum MaterialUse {
    /// Material name → the models (full versions) whose faces use it.
    static func byMaterial(_ files: [String: Data]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (model, mats) in LookPictures.modelMaterials(files) { for m in mats { out[m, default: []].append(model) } }
        return out
    }

    /// The models a materials.json key covers: `name` for every model using it (that has no `model/name` of its own),
    /// `model/name` for that one.
    static func models(of key: String, _ byMaterial: [String: [String]]) -> [String] {
        let halves = key.split(separator: "/").map(String.init)
        if halves.count == 2 { return (byMaterial[halves[1]] ?? []).filter { $0 == halves[0] } }
        return byMaterial[key] ?? []
    }

    /// What the game does with a material by its name.
    static func kindText(_ key: String) -> String {
        let name = key.split(separator: "/").last.map(String.init) ?? key
        if ModelMaterials.isTint(name) {
            return "A tint: each copy takes the colour the game gives it (a rider's kit, a spectator's clothes, a car's paint, or props.json's `vary`). Its colour here is used where the game gives none."
        }
        switch ModelMaterials.look(name) {
        case .plain: return "A plain material: lit by the sun in its colour (times the faces' vertex colours), or its texture."
        case .sway: return "Sways in the wind (trunks, crowns, reeds), each corner by its vt's third number."
        case .leaves: return "Leaf cards: the world's leaf texture through their vt, swaying."
        case .windows: return "Windows: the world's window texture, lit from inside at night."
        case .water: return "Still water, drawn as the world's lakes are."
        case .falls: return "Falling water, streaming down."
        case .halo: return "A glow round a light at night that always faces you."
        case .flutter: return "Beats in the wind as a flag does."
        case .board: return "A hoarding: the world's sponsor-board texture."
        case .light: return "Light itself, added on at night (a pool of lamplight, a beam)."
        case .drape: return "Lies on the ground wherever the model is placed (a lawn, paving, a path)."
        case .screen: return "A video board's screen: shows its landmark's pictures in turn."
        case .lamplight: return "Where a lamp lights the road from at night: not drawn."
        }
    }
}

private struct MaterialRow: View {
    let name: String
    let value: JSONValue?
    let project: MapProject
    let uses: [String]
    var body: some View {
        HStack(spacing: 8) {
            MaterialSwatch(value: value, project: project).frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
                Text(uses.isEmpty ? "No model uses it" : uses.count == 1 ? uses[0] : "\(uses.count) models")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// A material's colour (times its texture), glowing if it glows.
struct MaterialSwatch: View {
    let value: JSONValue?
    let project: MapProject
    var body: some View {
        let colour = LookColour.parse(value?[["color"]]) ?? (value == nil ? 0x9A9A9A : 0xFFFFFF)
        let tex = value?[["texture"]]?.stringValue
        let glow = value?[["glow"]]?.numberValue ?? 0
        ZStack {
            if let tex {
                LookTextureThumb(data: project.data("textures/" + tex))
                Color(cgColor: LookColourRow.cg(colour)).blendMode(.multiply)
            } else {
                Color(cgColor: LookColourRow.cg(colour))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
        .shadow(color: glow > 0 ? Color(cgColor: LookColourRow.cg(colour)).opacity(0.9) : .clear, radius: glow > 0 ? 4 : 0)
    }
}

private struct MaterialForm: View {
    let project: MapProject
    let state: LookState
    let draft: JSONDraft
    let name: String
    let uses: [String]

    var body: some View {
        let t = LookTarget(draft: draft, base: ["materials", .key(name)])
        let textures = LookAtmosphere.textureNames(project).sorted()
        let build = t.get(["build"]) != nil
        Form {
            if project.isReadOnly || draft.parseError != nil {
                Section { LookBanner(project: project, parseError: draft.parseError, file: "materials.json") }
            }
            Section { LookIssueList(project: project, prefixes: ["materials.json"]) }
            Section {
                HStack(alignment: .top, spacing: 14) {
                    MaterialSwatch(value: t.object, project: project).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.title3.bold()).textSelection(.enabled)
                        Text(MaterialUse.kindText(name)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Section("How it's drawn") {
                LookColourRow(title: "Colour", help: "Tints the texture, or is the colour with none (times the faces' vertex colours)",
                              value: t.colour(["color"]), inherited: 0xFFFFFF, inheritedNote: "White", set: t.setColour(["color"], "Material Colour"))
                LookTextureRow(title: "Texture", help: "The faces' vt say which part of the picture each corner shows (repeating outside 0–1)",
                               value: t.text(["texture"]), textures: textures, project: project, set: t.setText(["texture"], "Material Texture"),
                               onAdd: { state.tab = .textures; state.importing = true })
                LookNumberRow(title: "Glow", help: "Above 0 it gives light: its colour times this (with a texture, the picture shines)",
                              value: t.number(["glow"]), inherited: 0, inheritedNote: "None", range: 0...4, set: t.setNumber(["glow"], "Material Glow"))
                LookNumberRow(title: "Roughness", help: "How sharply it shines: 0.1 glass or lacquer, 0.4 worn paint; from 0.8 up it doesn't", value: t.number(["roughness"]), inherited: nil, inheritedNote: "Doesn't shine", range: 0...1,
                              set: t.setNumber(["roughness"], "Material Roughness"))
                Toggle("Metal", isOn: Binding(get: { t.flag(["metal"]) ?? false }, set: { t.set(["metal"], $0 ? .bool(true) : nil, "Change Material Metal") }))
                    .help("Bare metal, with a roughness: it mirrors the sky in its own colour (chrome, steel, gilt)")
                Toggle("Both sides", isOn: Binding(get: { t.flag(["doubleSided"]) ?? false }, set: { t.set(["doubleSided"], $0 ? .bool(true) : nil, "Change Material Sides") }))
                    .help("Draw the back of each face too: flags, leaves, signs")
            }
            Section("Built of") {
                Toggle(isOn: Binding(get: { build }, set: { on in
                    t.set(["build"], on ? .object(["wall": .string("ashlar"), "roof": .string("slate"), "seed": .number(0)]) : nil, on ? "Build of Stone" : "Remove Building Material")
                })) {
                    Text("A building material").help("Its courses, joints and grain drawn on the faces as Bikar's villages are: the wall where a face stands upright, the roof where it slopes")
                }
                if build {
                    Picker("Walls", selection: Binding(get: { t.text(["build", "wall"]) ?? "ashlar" }, set: { t.set(["build", "wall"], .string($0), "Change Walls") })) {
                        ForEach(ModelMaterials.buildMaterials, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Roofs", selection: Binding(get: { t.text(["build", "roof"]) ?? "slate" }, set: { t.set(["build", "roof"], .string($0), "Change Roofs") })) {
                        ForEach(ModelMaterials.buildMaterials, id: \.self) { Text($0).tag($0) }
                    }
                    LookNumberRow(title: "Pattern shift", help: "So two things built of the same don't line up", value: t.number(["build", "seed"]), inherited: 0,
                                  range: 0...1, required: true, set: t.setNumber(["build", "seed"], "Change Pattern"))
                }
            }
            Section("Used by") {
                if uses.isEmpty {
                    Text("No model's faces use it.").foregroundStyle(.secondary)
                } else {
                    ForEach(uses, id: \.self) { m in
                        Button(m) { state.tab = .models; state.model = m }.buttonStyle(.borderless).foregroundStyle(.tint)
                    }
                }
                if !name.contains("/"), uses.count > 1 {
                    Menu("Give One Model Its Own…") {
                        ForEach(uses, id: \.self) { m in
                            Button(m) {
                                let copy = t.object
                                draft.update("Add Material for \(m)") { $0.set(["materials", .key("\(m)/\(name)")], copy) }
                                draft.commit()
                                state.material = "\(m)/\(name)"
                            }
                        }
                    }
                    .help("A material model/name is used for that model before the plain one: its own colour where the others share")
                }
            }
        }
        .formStyle(.grouped)
        .disabled(!draft.canEdit)
    }
}
