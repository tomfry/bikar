import SwiftUI
import SceneKit
import CryptoKit
import BikarCore
import BikarEngine

/// Look's Skins tab: the map's rider kits (`skins/<name>.json`). The list down the side; the chosen kit's name, jersey
/// design, colours, jersey pictures (the art and the tint) and armour beside it; and Bikar's rider wearing it on a
/// turntable, with the jersey's picture laid flat.
struct SkinsEditor: View {
    let project: MapProject
    let state: LookState
    @State private var adding = false
    @State private var newName = ""
    @State private var confirmDelete: String?

    private var ids: [String] {
        project.files.keys.compactMap { if case .skin(let n)? = MapWad.kind(of: $0) { n } else { nil } }.sorted()
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { state.skin }, set: { state.skin = $0 })) {
                    ForEach(ids, id: \.self) { id in SkinRow(project: project, id: id).tag(id) }
                }
                .listStyle(.sidebar)
                .contextMenu(forSelectionType: String.self) { sel in
                    if let id = sel.first {
                        Button("Duplicate") { duplicate(id) }.disabled(project.isReadOnly)
                        Button("Delete", role: .destructive) { confirmDelete = id }.disabled(project.isReadOnly)
                    }
                }
                .onKeyPress(.delete) {
                    guard !project.isReadOnly, let id = state.skin else { return .ignored }
                    confirmDelete = id
                    return .handled
                }
                .overlay {
                    if ids.isEmpty {
                        ContentUnavailableView {
                            Label("No skins yet", systemImage: "tshirt")
                        } description: {
                            Text("A skin is a rider's kit for this map: colours, a jersey design or pictures of its own, and armour. The cast's bots ride in them, and riders can wear one here.")
                        } actions: {
                            Button("Add a Skin") { newName = ""; adding = true }.buttonStyle(.borderedProminent).disabled(project.isReadOnly)
                        }
                    }
                }
                Divider()
                HStack(spacing: 4) {
                    Button { newName = ""; adding = true } label: { Image(systemName: "plus").accessibilityLabel("Add a skin") }
                        .buttonStyle(.borderless).help("Add a skin").disabled(project.isReadOnly)
                    Button { if let s = state.skin { confirmDelete = s } } label: { Image(systemName: "minus").accessibilityLabel("Delete the skin") }
                        .buttonStyle(.borderless).help("Delete the skin").disabled(project.isReadOnly || state.skin == nil)
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 210)
            Divider()
            if let id = state.skin, ids.contains(id) {
                SkinForm(project: project, state: state, id: id)
                    .frame(minWidth: 350, maxWidth: .infinity)
                Divider()
                SkinPreview(project: project, id: id)
                    .frame(minWidth: 270, idealWidth: 330, maxWidth: 420)
            } else {
                ContentUnavailableView("Choose a skin", systemImage: "tshirt", description: Text("Its colours, jersey and armour, on Bikar's rider."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .alert("Add a skin", isPresented: $adding) {
            TextField("Its name (e.g. Ash Legion)", text: $newName)
            Button("Add") { add(newName) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("2–40 characters, as a rider's kit would be called.") }
        .alert("Delete \(confirmDelete ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let s = confirmDelete { delete(s) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            let users = confirmDelete.map { SkinFacts.riders(wearing: $0, project) } ?? []
            Text(users.isEmpty ? "No bot wears it." : "Worn by \(users.joined(separator: ", ")): they'll ride in a colour of Bikar's.")
        }
    }

    private func add(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let id = LookPictures.unique(LookPictures.name(from: name), taken: Set(ids))
        let v: JSONValue = .object(["name": .string(name), "color": .string("#2e6bd8"), "accent": .string("#ffffff"), "pattern": .string("solid")])
        project.set("skins/\(id).json", v.prettyData, action: "Add Skin")
        state.skin = id
    }

    private func duplicate(_ id: String) {
        guard let d = project.data("skins/\(id).json"), var v = try? JSONValue.parse(d) else { return }
        let new = LookPictures.unique(id, taken: Set(ids))
        if let n = v[["name"]]?.stringValue { v.set(["name"], .string(String((n + " 2").prefix(40)))) }
        project.set("skins/\(new).json", v.prettyData, action: "Duplicate Skin")
        state.skin = new
    }

    private func delete(_ id: String) {
        var changes: [String: Data?] = ["skins/\(id).json": Data?.none]
        // Nothing may name a skin that's gone: the cast's riders and the kit riders wear here let it go.
        if var cast = project.json("cast.json"), let riders = cast[["riders"]]?.arrayValue {
            for (i, r) in riders.enumerated() where r[["skin"]]?.stringValue == id { cast.set(["riders", .index(i), "skin"], nil) }
            if cast != project.json("cast.json") { changes["cast.json"] = cast.prettyData }
        }
        if var theme = project.json("theme.json"), theme[["youWear"]]?.stringValue == id {
            theme.set(["youWear"], nil)
            changes["theme.json"] = theme.prettyData
        }
        project.set(changes, action: "Delete Skin")
        if state.skin == id { state.skin = nil }
    }
}

/// What Look works out about skins.
enum SkinFacts {
    /// The cast's riders who wear skin `id`.
    @MainActor static func riders(wearing id: String, _ project: MapProject) -> [String] {
        (project.json("cast.json")?[["riders"]]?.arrayValue ?? []).filter { $0[["skin"]]?.stringValue == id }.compactMap { $0[["name"]]?.stringValue }
    }

    /// The armour's triangles together, in full, far and distant versions.
    static func armourTriangles(_ attach: [String], files: [String: Data]) -> (near: Int, far: Int, distant: Int) {
        var t = (near: 0, far: 0, distant: 0)
        for m in attach {
            for (level, limits) in [(MapWad.ModelLevel.near, OBJLimits.model), (.far, .far), (.distant, .far)] {
                guard let d = files["models/" + LookModels.file(m, level)], let obj = try? OBJModel.read(d, limits: limits) else { continue }
                switch level {
                case .near: t.near += obj.triangles
                case .far: t.far += obj.triangles
                default: t.distant += obj.triangles
                }
            }
        }
        return t
    }
}

private struct SkinRow: View {
    let project: MapProject
    let id: String
    var body: some View {
        let v = project.json("skins/\(id).json")
        let colours = ["color", "accent", "helmet", "shorts"].compactMap { LookColour.parse(v?[[.key($0)]]) }
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Array(colours.enumerated()), id: \.offset) { _, c in Color(cgColor: LookColourRow.cg(c)) }
            }
            .frame(width: 28, height: 18)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator))
            VStack(alignment: .leading, spacing: 1) {
                Text(v?[["name"]]?.stringValue ?? id).lineLimit(1)
                Text(id).font(.caption).foregroundStyle(.secondary)
            }
            if v?[["attach"]] != nil { Image(systemName: "shield.lefthalf.filled").foregroundStyle(.secondary).help("Wears armour") }
        }
    }
}

private struct SkinForm: View {
    let project: MapProject
    let state: LookState
    let id: String

    var body: some View {
        let draft = state.draft(project, "skins/\(id).json")
        let t = LookTarget(draft: draft, base: [])
        let kit = Kit()
        let textures = LookAtmosphere.textureNames(project).sorted()
        let models = project.files.keys.compactMap { p -> String? in if case .model(let n, .near)? = MapWad.kind(of: p) { n } else { nil } }.sorted()
        let pixelArt = project.json("theme.json")?[["pixelArt"]]?.boolValue ?? false
        let youWear = project.json("theme.json")?[["youWear"]]?.stringValue == id
        Form {
            if project.isReadOnly || draft.parseError != nil {
                Section { LookBanner(project: project, parseError: draft.parseError, file: "skins/\(id).json") }
            }
            Section { LookIssueList(project: project, prefixes: ["skins/\(id).json"]) }
            Section("The kit") {
                LabeledContent("Name") {
                    VStack(alignment: .trailing, spacing: 2) {
                        TextField("Name", text: Binding(get: { t.text(["name"]) ?? "" }, set: { t.set(["name"], .string($0), "Rename Skin") }))
                            .multilineTextAlignment(.trailing)
                        LookVerdict(problem: MapText.problem(t.text(["name"]) ?? "", .title), okText: "A good name")
                    }
                }
                LabeledContent("File", value: "skins/\(id).json")
                Picker("Jersey design", selection: Binding(get: { t.text(["pattern"]) ?? "solid" }, set: { t.set(["pattern"], $0 == "solid" ? nil : .string($0), "Change Jersey Design") })) {
                    ForEach(JerseyCatalogue.shared.designs.filter(\.isChoosable), id: \.id) { d in Text(d.name).tag(d.id.rawValue) }
                }
                .help("Any jersey design in Bikar's kit, in the skin's colours (its jersey pictures, below, replace it)")
                Toggle(isOn: Binding(get: { youWear }, set: { on in
                    var theme = project.json("theme.json") ?? .object([:])
                    theme.set(["youWear"], on ? .string(id) : nil)
                    project.setJSON("theme.json", theme, action: on ? "Wear Skin on This Map" : "Keep Own Kit")
                })) {
                    Text("Riders wear it on this map").help("theme.json's youWear: riders ride in it here, unless they keep their own kit (Settings)")
                }
                .disabled(project.isReadOnly)
            }
            Section("Colours") {
                LookColourRow(title: "Jersey", value: t.colour(["color"]), inherited: 0x2E6BD8, required: true, set: t.setColour(["color"], "Jersey Colour"))
                LookColourRow(title: "Trim", help: "The jersey's second colour", value: t.colour(["accent"]), inherited: kit.accentHex, inheritedNote: "White",
                              set: t.setColour(["accent"], "Trim Colour"))
                LookColourRow(title: "Helmet", value: t.colour(["helmet"]), inherited: t.colour(["color"]), inheritedNote: "The jersey's", set: t.setColour(["helmet"], "Helmet Colour"))
                LookColourRow(title: "Shorts", value: t.colour(["shorts"]), inherited: kit.shortsHex, inheritedNote: "Bikar's", set: t.setColour(["shorts"], "Shorts Colour"))
                LookColourRow(title: "Socks", value: t.colour(["socks"]), inherited: kit.socksHex, inheritedNote: "Bikar's", set: t.setColour(["socks"], "Socks Colour"))
                LookColourRow(title: "Shoes", value: t.colour(["shoes"]), inherited: kit.shoesHex, inheritedNote: "Bikar's", set: t.setColour(["shoes"], "Shoes Colour"))
                LookColourRow(title: "Bike", value: t.colour(["bike"]), inherited: kit.bikeHex, inheritedNote: "Bikar's", set: t.setColour(["bike"], "Bike Colour"))
                LookColourRow(title: "Skin", value: t.colour(["skin"]), inherited: kit.skinHex, inheritedNote: "Bikar's", set: t.setColour(["skin"], "Skin Colour"))
            }
            Section {
                LookTextureRow(title: "Art", help: "Drawn over the cloth: opaque shows as drawn, clear shows the cloth", value: t.text(["jerseyTexture"]),
                               textures: textures, project: project, pixelArt: pixelArt, noneTitle: "None (the design)",
                               set: t.setText(["jerseyTexture"], "Change Jersey Art"), onAdd: { state.tab = .textures; state.importing = true })
                LookTextureRow(title: "Tint", help: "The cloth: red is the jersey colour, green the trim, blue white, the rest black",
                               value: t.text(["jerseyTint"]), textures: textures, project: project, pixelArt: pixelArt, noneTitle: "None (all jersey colour)",
                               set: t.setText(["jerseyTint"], "Change Jersey Tint"), onAdd: { state.tab = .textures; state.importing = true })
                Text("Both are 512 px squares wrapped round the jersey: across is round the body (0 the chest, 256 the back), down is collar to hem (353); the sleeves are rows 61–140. Put the sponsor on the back: that's what riders behind see.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Jersey pictures") }
            ArmourSection(project: project, target: t, models: models)
            Section("Ridden by") {
                let users = SkinFacts.riders(wearing: id, project)
                if users.isEmpty { Text("No bot in the cast wears it yet.").foregroundStyle(.secondary) }
                ForEach(users, id: \.self) { u in Text(u) }
            }
        }
        .formStyle(.grouped)
        .disabled(!draft.canEdit)
    }
}

/// A skin's armour: models worn on the rider, by part.
private struct ArmourSection: View {
    let project: MapProject
    let target: LookTarget
    let models: [String]

    var body: some View {
        let t = target
        let attached = MapSkin.Part.allCases.compactMap { t.text(["attach", .key($0.rawValue)]) }
        let tris = SkinFacts.armourTriangles(attached, files: project.files)
        Section {
            ForEach(MapSkin.Part.allCases, id: \.self) { part in
                Picker(part.rawValue.replacingOccurrences(of: "-", with: " ").capitalized,
                       selection: Binding(get: { t.text(["attach", .key(part.rawValue)]) ?? "" },
                                          set: { t.set(["attach", .key(part.rawValue)], $0.isEmpty ? nil : .string($0), "Change Armour") })) {
                    Text("Nothing").tag("")
                    ForEach(models, id: \.self) { Text($0).tag($0) }
                }
            }
            Toggle(isOn: Binding(get: { t.text(["hides"]) == "rider" }, set: { t.set(["hides"], $0 ? .string("rider") : nil, "Change Armour") })) {
                Text("Stands in for the rider").help("Bikar's rider isn't drawn where the armour covers it (the body under all six of helmet, torso, shoulders and forearms; each thigh or shin under its own)")
            }
            if t.text(["hides"]) == "rider" {
                ForEach(MapSkin.Gear.allCases, id: \.self) { piece in
                    Picker("Own " + piece.rawValue, selection: Binding(get: { t.text(["gear", .key(piece.rawValue)]) ?? "" },
                                                                       set: { t.set(["gear", .key(piece.rawValue)], $0.isEmpty ? nil : .string($0), "Change Bike") })) {
                        Text("Bikar's").tag("")
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            if !attached.isEmpty {
                LabeledContent("Triangles") {
                    Text("\(tris.near.formatted()) of \(MapSkin.maxAttachTriangles.formatted()) · far \(tris.far) of \(MapSkin.maxAttachFarTriangles) · distant \(tris.distant) of \(MapSkin.maxAttachDistantTriangles)")
                        .monospacedDigit()
                        .foregroundStyle(tris.near > MapSkin.maxAttachTriangles || tris.far > MapSkin.maxAttachFarTriangles || tris.distant > MapSkin.maxAttachDistantTriangles ? .red : .secondary)
                }
            }
        } header: {
            Text("Armour")
        } footer: {
            Text("Model each piece on Bikar's rider (base:rider): the helmet, torso, shoulders and forearms in the rider's own frame; thighs and shins in their bones' frames. Tints take the skin's colours (kit, accent, paint the helmet's, skin, shorts, socks).")
        }
    }
}

// MARK: - The preview

/// Bikar's rider in a skin on a turntable, and the jersey's picture laid flat.
private struct SkinPreview: View {
    let project: MapProject
    let id: String
    @State private var spin = true

    var body: some View {
        let skin = project.report?.skins[id] ?? SkinPreview.read(project, id)
        let pixelArt = project.json("theme.json")?[["pixelArt"]]?.boolValue ?? false
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("On the rider").font(.headline)
                Spacer()
                Toggle("Turn", isOn: $spin).toggleStyle(.button)
            }
            if let skin {
                SkinRiderView(project: project, skin: skin, pixelArt: pixelArt, spin: spin)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(minHeight: 280)
                Text("The jersey, laid flat").font(.headline)
                JerseyFlat(project: project, skin: skin, pixelArt: pixelArt)
                    .aspectRatio(512.0 / 353.0, contentMode: .fit)
                Text("Chest at the left and right edges, the back in the middle, collar at the top. The sleeves are the band near the top.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("Fix the skin to see it", systemImage: "exclamationmark.triangle",
                                       description: Text("It doesn't read yet: its issues are listed beside it."))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    static func read(_ project: MapProject, _ id: String) -> MapSkin? {
        guard let d = project.data("skins/\(id).json") else { return nil }
        return MapSkin.read(d, id: id, textures: LookAtmosphere.textureNames(project)).0
    }
}

/// The jersey's picture as a rider's would be drawn: the tint in the skin's colours, the art over it (or the design).
private struct JerseyFlat: View {
    let project: MapProject
    let skin: MapSkin
    let pixelArt: Bool
    var body: some View {
        let image = SkinLook.jerseyImage(project, skin)
        ZStack {
            LookCheckerboard()
            if let image {
                Image(uiImage: image).resizable().interpolation(pixelArt ? .none : .medium)
                    .scaledToFill()
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                Color(cgColor: LookColourRow.cg(skin.color))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
        .overlay(alignment: .top) {
            // The guides: chest, side, back.
            GeometryReader { g in
                ForEach([0.25, 0.5, 0.75], id: \.self) { x in
                    Rectangle().fill(.white.opacity(0.35)).frame(width: 1).offset(x: g.size.width * x)
                }
            }
        }
    }
}

/// How a skin is drawn on Bikar's rider in Look.
enum SkinLook {
    /// The jersey's composed picture (the tint in the skin's colours, the art over it), or the design's.
    @MainActor static func jerseyImage(_ project: MapProject, _ skin: MapSkin) -> UIImage? {
        var look = skin.kit.look
        look.jerseyImage = skin.jerseyTexture.flatMap { project.data("textures/" + $0) }.flatMap(LookPictures.image).map { UIImage(cgImage: $0) }
        look.jerseyTint = skin.jerseyTint.flatMap { project.data("textures/" + $0) }.flatMap(LookPictures.image).map { UIImage(cgImage: $0) }
        return look.jerseyContents() as? UIImage
    }

    /// The rider's look for a skin: its kit, its jersey's pictures and its armour (the models registered as a library of
    /// their own, named for what's in them, so a changed model is read afresh).
    @MainActor static func look(_ project: MapProject, _ skin: MapSkin, pixelArt: Bool) -> RiderNode.Look {
        var look = skin.kit.look
        look.pixelArt = pixelArt
        look.jerseyImage = skin.jerseyTexture.flatMap { project.data("textures/" + $0) }.flatMap(LookPictures.image).map { UIImage(cgImage: $0) }
        look.jerseyTint = skin.jerseyTint.flatMap { project.data("textures/" + $0) }.flatMap(LookPictures.image).map { UIImage(cgImage: $0) }
        if !skin.attach.isEmpty, let library = ArmourLibrary.register(project, models: Set(skin.attach.values).union(skin.gear.values)) {
            look.armour = skin.attach.mapValues { library + ":" + $0 }
            look.hidesRider = skin.hides == .rider
            look.gear = skin.gear.mapValues { library + ":" + $0 }
        }
        return look
    }
}

/// The armour's models written where the ride's model library can read them: a folder in the app's caches named for
/// the models' bytes (and the materials'), registered as a library of that name.
enum ArmourLibrary {
    @MainActor static func register(_ project: MapProject, models: Set<String>) -> String? {
        var files: [String: Data] = [:]
        for m in models { for level in MapWad.ModelLevel.allCases { if let d = project.data("models/" + LookModels.file(m, level)) { files["models/" + LookModels.file(m, level)] = d } } }
        guard !files.isEmpty else { return nil }
        if let mats = project.data("materials.json") { files["materials.json"] = mats }
        var h = SHA256()
        for k in files.keys.sorted() { h.update(data: Data(k.utf8)); h.update(data: files[k]!) }
        let hex = h.finalize().map { String(format: "%02x", $0) }.joined()
        let library = "look-" + hex.prefix(12)
        if ModelLibrary.folder(of: library) != nil { return library }
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent(Leftovers.armour, isDirectory: true).appendingPathComponent(library, isDirectory: true)
        do {
            for (path, d) in files {
                let u = dir.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try d.write(to: u)
            }
        } catch { return nil }
        ModelLibrary.register(library, folder: dir)
        return library
    }
}

/// Bikar's rider in a skin, turning slowly on a dark floor, as the Kit page shows yours.
private struct SkinRiderView: UIViewRepresentable {
    let project: MapProject
    let skin: MapSkin
    let pixelArt: Bool
    let spin: Bool

    final class Coordinator {
        var key = ""
        var turntable = SCNNode()
        var rider: RiderNode?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero)
        v.backgroundColor = UIColor(red: 0.04, green: 0.03, blue: 0.09, alpha: 1)
        v.antialiasingMode = .multisampling4X
        v.isPlaying = true
        v.allowsCameraControl = true
        v.defaultCameraController.interactionMode = .orbitTurntable
        let scene = SCNScene()
        let c = context.coordinator
        c.turntable.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 12)))
        scene.rootNode.addChildNode(c.turntable)
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = UIColor(red: 0.72, green: 0.71, blue: 0.8, alpha: 1)
        ambient.light?.intensity = 380
        scene.rootNode.addChildNode(ambient)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.color = UIColor(red: 1, green: 0.96, blue: 0.92, alpha: 1)
        key.light?.intensity = 1000
        key.simdLook(at: SIMD3(-0.4, -1, -0.3), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(key)
        let floor = SCNFloor()
        floor.reflectivity = 0.15
        floor.firstMaterial?.diffuse.contents = UIColor(white: 0.12, alpha: 1)
        scene.rootNode.addChildNode(SCNNode(geometry: floor))
        let cam = SCNCamera()
        cam.fieldOfView = 30
        cam.wantsHDR = true
        cam.wantsExposureAdaptation = false
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.simdPosition = SIMD3(2.4, 1.5, 3.2)
        camNode.simdLook(at: SIMD3(0, 0.9, 0))
        scene.rootNode.addChildNode(camNode)
        scene.background.contents = UIColor(red: 0.04, green: 0.03, blue: 0.09, alpha: 1)
        v.scene = scene
        v.pointOfView = camNode
        v.defaultCameraController.target = SCNVector3(0, 0.9, 0)
        dress(c)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        context.coordinator.turntable.isPaused = !spin
        dress(context.coordinator)
    }

    private func dress(_ c: Coordinator) {
        let files = (Array(skin.attach.values) + Array(skin.gear.values)).sorted().flatMap { m in MapWad.ModelLevel.allCases.map { project.data("models/" + LookModels.file(m, $0))?.hashValue ?? 0 } }
        let key = "\(skin.hashValue)|\(pixelArt)|\(files)|\(project.data("materials.json")?.hashValue ?? 0)|"
            + "\(skin.jerseyTexture.flatMap { project.data("textures/" + $0) }?.hashValue ?? 0)|\(skin.jerseyTint.flatMap { project.data("textures/" + $0) }?.hashValue ?? 0)"
        guard key != c.key else { return }
        c.key = key
        c.rider?.root.removeFromParentNode()
        let rider = RiderNode(look: SkinLook.look(project, skin, pixelArt: pixelArt), label: nil, scale: 1)
        rider.update(position: .zero, forward: SIMD3(0, 0, 1), speed: 0, cadence: 0, dt: 0)
        rider.setSun(SIMD3(0.4, 1, 0.3), night: 0)
        c.turntable.addChildNode(rider.root)
        c.rider = rider
    }
}
