import AppKit
import BikarCore
import simd
import SwiftUI
import BikarModelKit

/// The models (both catalogs, `Catalog`) and the one being looked at.
@MainActor @Observable
final class Library {
    /// The authored models (Blender's), and the app's own exported from code.
    let folder: URL
    let generated: URL?
    let repo: URL
    private(set) var entries: [Entry] = []
    /// The open model, by its catalog id, and which of its levels of detail ("" near, "-far", "-distant").
    var selected: String? { didSet { if selected != oldValue { lod = ""; load() } } }
    private(set) var lod = ""
    /// The list's filters: the world the models appear in (nil for every one), and words in their names.
    var world: World?
    var search = ""
    /// The list's sections folded away, by category.
    var folded: Set<String> = []
    private(set) var meshes: ModelAsset.Meshes?
    /// The rider and bike, which comes in moving parts rather than as one mesh.
    private(set) var rider: RiderRig?
    var current: Entry? { entries.first { $0.id == selected } }
    var isRider: Bool { current?.isRider ?? false }
    var pedalling = true
    var stopped = false
    var pattern = false
    var robot = false
    var mars = false

    /// Hoops across the jersey, for checking that a pattern lies properly over the trunk and sleeves. Its corner
    /// is the plain colour, which is what the parts without texture coordinates take.
    static let hoops: NSImage = NSImage(size: NSSize(width: 64, height: 256), flipped: true) { rect in
        NSColor(srgbRed: 0.13, green: 0.76, blue: 0.90, alpha: 1).setFill()
        rect.fill()
        NSColor.white.setFill()
        NSRect(x: 0, y: 70, width: 64, height: 26).fill()
        NSColor(srgbRed: 0.05, green: 0.10, blue: 0.30, alpha: 1).setFill()
        NSRect(x: 0, y: 96, width: 64, height: 14).fill()
        for k in 0..<4 { NSRect(x: 4 + 16 * k, y: 150, width: 8, height: 60).fill() }
        return true
    }
    /// Goes up every time `meshes` changes, so the view knows to redraw.
    private(set) var version = 0
    private(set) var info = ""
    private(set) var building = false
    var night = CommandLine.arguments.contains("-night")
    /// Show the model's OBJ file (where it has one) in place of its USDZ.
    var obj = CommandLine.arguments.contains("-obj") { didSet { if obj != oldValue { load() } } }
    var ground = true
    var figure = true
    var spin = false
    private var stamp: Date?
    @ObservationIgnored private var looking = false
    /// Something that didn't work, said over the view until it's dismissed.
    var problem: String?
    /// Whether the open model can go to Your Models (it has an OBJ file, and isn't there already).
    private(set) var canCopy = false

    /// Outfits and complexions for the people (outfits.json beside the models): which part takes which colour.
    struct Wardrobe: Decodable {
        struct Outfit: Decodable { let name: String; let colours: [String: String] }
        struct Person: Decodable { let skin: String; let hair: String }
        var outfits: [Outfit] = []
        var people: [Person] = []
    }
    private(set) var wardrobe = Wardrobe()
    var outfit = 0 { didSet { version += 1 } }
    var person = 1 { didSet { version += 1 } }
    var isPerson: Bool { ["man", "woman", "child"].contains(selected ?? "") && lod == "" }
    var outfitName: String { isPerson && !wardrobe.outfits.isEmpty ? wardrobe.outfits[outfit % wardrobe.outfits.count].name : "" }

    /// The colours (linear) the chosen outfit and complexion give each part of a person; nothing for other models.
    var colours: [String: SIMD3<Float>] {
        guard isPerson, !wardrobe.outfits.isEmpty, !wardrobe.people.isEmpty else { return [:] }
        let who = wardrobe.people[person % wardrobe.people.count]
        let skin = Self.linear(who.skin)
        var out: [String: SIMD3<Float>] = ["skin": skin, "arm_skin": skin, "arm_hand": skin, "hair": Self.linear(who.hair)]
        for (part, value) in wardrobe.outfits[outfit % wardrobe.outfits.count].colours {
            out[part] = value == "skin" ? skin : Self.linear(value)
        }
        return out
    }

    /// "#RRGGBB" (sRGB) as linear RGB.
    static func linear(_ hex: String) -> SIMD3<Float> {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        func f(_ shift: UInt32) -> Float {
            let c = Float((v >> shift) & 255) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return SIMD3(f(16), f(8), f(0))
    }

    private func readWardrobe() {
        // The base's outfits.json is at the top of Base, beside its models' folder.
        guard let data = [folder, folder.deletingLastPathComponent()].lazy.compactMap({ try? Data(contentsOf: $0.appendingPathComponent("outfits.json")) }).first,
              let read = try? JSONDecoder().decode(Wardrobe.self, from: data) else { return }
        wardrobe = read
    }

    init() {
        repo = ModelsSource.repo
        let args = CommandLine.arguments.dropFirst()
        // A folder given on its own, not one that's a flag's value (`-yours <folder>`).
        let values = Set(zip(args, args.dropFirst()).filter { $0.0 == "-yours" }.map(\.1))
        if let path = args.first(where: { !$0.hasPrefix("-") && !values.contains($0) && FileManager.default.fileExists(atPath: $0) && !$0.hasSuffix(".png") }) {
            folder = URL(fileURLWithPath: path)
        } else {
            folder = BaseFolder.models(in: ModelsSource.content)
        }
        // The app's own models, exported from its code: the repo's, else the copy built into this app.
        let fromRepo = repo.appendingPathComponent("Tools/ModelViewer/Generated")
        generated = FileManager.default.fileExists(atPath: fromRepo.path) ? fromRepo : Bundle.main.resourceURL?.appendingPathComponent("Generated")
        entries = ModelFiles.entries(authored: folder, generated: generated)
        readWardrobe()
        FileHandle.standardError.write(Data("Bikar Models: \(entries.count) models\n".utf8))
        stopped = CommandLine.arguments.contains("-stopped")
        pattern = CommandLine.arguments.contains("-pattern")
        robot = CommandLine.arguments.contains("-robot")
        mars = CommandLine.arguments.contains("-mars")
        if let i = CommandLine.arguments.firstIndex(of: "-outfit"), i + 1 < CommandLine.arguments.count { outfit = Int(CommandLine.arguments[i + 1]) ?? 0 }
        if let i = CommandLine.arguments.firstIndex(of: "-model"), i + 1 < CommandLine.arguments.count { open(CommandLine.arguments[i + 1]) }
        if selected == nil { selected = sections.first?.entries.first?.id }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Opens a model by its catalog id or by a file's name ("rider-neon-far" opens the neon rider, far).
    func open(_ name: String) {
        if entries.contains(where: { $0.id == name }) { selected = name; return }
        for e in entries {
            for lod in e.lods where e.file + lod == name {
                selected = e.id
                show(lod)
                return
            }
        }
    }

    /// Shows the open model at another level of detail.
    func show(_ level: String) {
        guard level != lod else { return }
        lod = level
        load()
    }

    /// The list as it stands: the models in the chosen world whose names hold the search, in their sections.
    var sections: [(category: String, entries: [Entry])] {
        let words = search.lowercased().split(separator: " ")
        return Catalog.sections(entries.filter { e in
            e.appears(in: world) && words.allSatisfy { e.name.lowercased().contains($0) || e.id.contains($0) }
        })
    }

    /// A model read from its OBJ file as the app reads it, in the shape the view draws.
    private static func meshes(_ m: ModelLibrary.Model) -> ModelAsset.Meshes {
        var out = ModelAsset.Meshes()
        for part in m.parts {
            let at = simd_float4x4.place(part.pivot)
            for piece in part.pieces {
                // In SceneKit's light here, a world projection's place (its colours' alpha: WorldSurfaces) would draw
                // see-through: this view shows the colours (the material panel shows the pictures).
                var mesh = piece.mesh
                for i in mesh.colors.indices { mesh.colors[i].w = 1 }
                if piece.glow > 0 {
                    out.glow.append(mesh, at, tint: piece.colour * piece.glow)
                    out.lit.insert(piece.material)
                } else {
                    out.props.append(mesh, at, tint: piece.tint == nil ? .one : piece.colour)
                }
                out.parts[piece.material, default: MeshData()].append(mesh, at, tint: piece.tint == nil ? .one : piece.colour)
            }
        }
        return out
    }

    /// New models appear in the list; the open one reloads when it's rewritten. The folders are walked off the main thread
    /// (there are hundreds of files, once a second), one walk at a time.
    private func refresh() {
        guard !looking else { return }
        looking = true
        let folder = folder, generated = generated, open = current, lod = lod, obj = obj
        Task { [weak self] in
            let (found, written) = await Task.detached(priority: .utility) {
                (ModelFiles.entries(authored: folder, generated: generated), ModelFiles.modified(open.flatMap { ModelFiles.url($0, lod: lod, obj: obj) }))
            }.value
            guard let self else { return }
            looking = false
            if found != entries { entries = found }
            // Another model may have been opened meanwhile: the next look is about that one.
            if let open, open.id == selected, lod == self.lod, obj == self.obj, written != stamp { load() }
        }
    }

    private func load() {
        canCopy = current.map { ModelFiles.copySource($0) != nil } ?? false
        guard let entry = current else { meshes = nil; rider = nil; info = ""; version += 1; return }
        let url = ModelFiles.url(entry, lod: lod, obj: obj)
        stamp = ModelFiles.modified(url)
        let file = url.lastPathComponent
        let detail = entry.lods.count > 1 ? Entry.lodName(lod).lowercased() + " · " : ""
        if entry.isRider {
            meshes = nil
            rider = RiderRig(url: url)
            version += 1
            info = rider.map { "\(detail)\($0.triangles) triangles, both wheels counted · pedalling at 90 rpm · \(entry.mapsText)" } ?? "Couldn't read \(file)"
            return
        }
        rider = nil
        if url.pathExtension == "obj", let twin = ModelFiles.twin(entry, lod: lod) {
            let materials = (try? Data(contentsOf: twin.materials)).flatMap { try? ModelMaterials.read($0) } ?? ModelMaterials()
            let level: ModelLibrary.Level = lod == "-hi" ? .hi : (lod.isEmpty ? .near : .far)
            meshes = ModelLibrary.load(url, name: entry.file, materials: materials, level: level).map(Self.meshes)
        } else {
            meshes = ModelAsset.load(url)
        }
        version += 1
        guard let meshes else { info = "Couldn't read \(file)"; return }
        let all = meshes.props.positions + meshes.glow.positions
        let lo = all.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let hi = all.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        let size = hi - lo
        let triangles = (meshes.props.indices.count + meshes.glow.indices.count) / 3
        info = (url.pathExtension == "obj" ? "OBJ · " : "") + detail + String(format: "%d triangles (%d lit) · %.2f m long, %.2f m wide, %.2f m high",
                               triangles, meshes.glow.indices.count / 3, size.z, size.x, size.y) + " · " + entry.mapsText
    }

    /// Whether the open model is one Blender builds (the app's own come from its code).
    var canRebuild: Bool { ModelsSource.inCheckout && (current?.isAuthored ?? false) }

    /// Runs Tools/models/build.sh for the open model (Blender writes the file; the timer picks it up).
    func rebuild() {
        guard let entry = current, entry.isAuthored, !building else { return }
        building = true
        problem = nil
        let process = Process(), name = entry.name
        process.executableURL = repo.appendingPathComponent("Tools/models/build.sh")
        process.arguments = [entry.script ?? entry.file.replacingOccurrences(of: "-", with: "_")]
        // What it says goes to a file, for the end of it to be shown if it fails.
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-models-build.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        if let out = try? FileHandle(forWritingTo: log) { process.standardOutput = out; process.standardError = out }
        process.terminationHandler = { ended in
            let failed = BuildReport.failure(name, status: ended.terminationStatus, log: (try? String(contentsOf: log, encoding: .utf8)) ?? "")
            Task { @MainActor in
                self.building = false
                self.problem = failed
            }
        }
        do { try process.run() } catch { building = false; problem = "Couldn't run Tools/models/build.sh: \(error.localizedDescription)" }
    }

    /// Opens the model before or after the open one in the list (`by` -1 or 1).
    func step(_ by: Int) {
        let ids = sections.filter { !folded.contains($0.category) }.flatMap(\.entries).map(\.id)
        guard !ids.isEmpty else { return }
        let at = selected.flatMap(ids.firstIndex(of:)) ?? (by > 0 ? -1 : ids.count)
        selected = ids[min(max(at + by, 0), ids.count - 1)]
    }

    /// Copies the open model into Your Models (every version, its materials and their textures: `ModelCopy`), under a
    /// new name if one of yours has its name, and opens the copy.
    func copyToYours() {
        guard let entry = current, let source = ModelFiles.copySource(entry) else { return }
        let yours = ModelsSource.yours
        // `ModelCopy` starts a materials.json that doesn't read again from nothing.
        do { _ = try MaterialsSave.read(YourModels.materials(in: yours)) } catch {
            problem = "Not copied: Your Models' \(error)"
            return
        }
        let plan: ModelCopy.Plan
        do {
            guard let made = try ModelCopy.plan(entry.file, from: source, into: .disk(yours)) else { problem = "Couldn't read \(entry.file)'s OBJ file"; return }
            plan = made
            try YourModels.write(plan.files, to: yours)
        } catch {
            problem = "Couldn't copy it to Your Models: \(error.localizedDescription)"
            return
        }
        entries = ModelFiles.entries(authored: folder, generated: generated)
        selected = "yours:" + plan.name
    }

    /// Shows the open model's OBJ file (one of yours) in the Finder, to open in Blender or a text editor.
    func revealInFinder() {
        guard let entry = current, entry.isYours else { return }
        NSWorkspace.shared.activateFileViewerSelecting([entry.folder.appendingPathComponent(entry.file + ".obj")])
    }
}
