import AppKit
import BikarCore
import ImageIO
import MetalKit
import SceneKit
import SwiftUI
import BikarModelKit

/// Bikar Models' material panel (docs/textures.md): lays a picture from Base/textures (or a map's textures/) on one of a
/// model's materials by projection (materials.json's `"project": "box"`), with its size (`tile`), the way its grain runs
/// (`grain`), its turn (`rotate`), how strong it is (`contrast`), its own colours (`own`) and its bumps (`normal`,
/// `bump`), shown live on the model as the app reads it (`ModelLibrary`, `ModelTextures`), and saves it to the model's
/// materials.json: Base/materials.json for Bikar's own, as `<model>/<material>` (that model only) or the plain name
/// (every model that uses it); Your Models' materials.json for yours (`YourModels`). In the app from bikar.app, Bikar's
/// own are inside the app and read-only: copy one to Your Models to change it. The checker (Base/textures/checker.png) shows a copy's size and which way is up.
///
/// Its own file, hooked into the window's views in three places (the inspector, the preview's node, its sync each
/// update). Launch with `-materials` to open it, `-materials-model <file>` and `-materials-material <name>` to open on
/// a model's material, `-checker` to show the checker, `-materials-zoom <factor>` to frame it closer (under 1) or further,
/// `-materials-height <metres>` to aim it at a height (a tree's trunk).
@MainActor @Observable
final class MaterialEditor {
    static let shared = MaterialEditor()

    /// The repository's Content.
    let resources: URL
    var open = CommandLine.arguments.contains("-materials")

    /// The model shown and edited: its file's name (`scene-trough-gate`, a map's `london:phone-box`, one of yours
    /// `your-models:oak`); nil until one is chosen (or the list's has an OBJ file).
    var model: String? { didSet { if model != oldValue { loadModel() } } }
    /// Its material being edited (a `usemtl` name).
    var material: String? { didSet { if material != oldValue { loadDraft() } } }
    /// Saved as `<model>/<material>` (this model only) rather than the plain name (every model that uses it).
    var thisModelOnly = true { didSet { if thisModelOnly != oldValue { loadDraft() } } }
    /// The draft: the picture (`base:timber.png`, "" for none) and how it's laid.
    var texture = "" { didSet { draftChanged() } }
    var across = 1.0 { didSet { draftChanged() } }
    var along = 1.0 { didSet { draftChanged() } }
    var grain = ModelMaterials.Projection.Axis.y { didSet { draftChanged() } }
    /// Laid in the model's metres (`box`) or the world's (`world`: a tree's bark, the ground's rocks, the crowd).
    var space = ModelMaterials.Projection.Space.box { didSet { draftChanged() } }
    var rotate = 0.0 { didSet { draftChanged() } }
    var contrast = 1.0 { didSet { draftChanged() } }
    var own = false { didSet { draftChanged() } }
    var bumps = true { didSet { draftChanged() } }
    var bump = 1.0 { didSet { draftChanged() } }
    /// Shows the checker in place of the picture (not saved).
    var checker = CommandLine.arguments.contains("-checker") { didSet { version += 1 } }
    var query = ""
    private(set) var status = ""

    /// The model's OBJ file and its library's materials.json, and the library (`base`, or the map's).
    private(set) var files: (obj: URL, materials: URL, library: String)?
    /// A material the model uses, with its triangles.
    struct Named: Hashable { let name: String; let triangles: Int }
    /// Its material names, in the file's order.
    private(set) var names: [Named] = []
    /// The materials as saved, and with the panel's changes.
    private(set) var saved = ModelMaterials()
    private(set) var working = ModelMaterials()
    /// Whether the open materials.json was there when it was read.
    @ObservationIgnored private var wasThere = false
    /// Changes not saved yet to a materials.json whose model isn't open now, kept for when one of its models is.
    private var unsaved: [URL: (saved: ModelMaterials, working: ModelMaterials, wasThere: Bool)] = [:]
    /// The material's own colour, kept while `own` takes its place.
    private var hex: String?
    /// The material's texture follows the file's `vt` (not projected): the panel leaves it alone.
    private(set) var followsVT = false
    private var loading = false
    /// Goes up whenever the preview should be built again.
    private(set) var version = 0
    @ObservationIgnored private var built = -1
    @ObservationIgnored private var framed: String?
    @ObservationIgnored private var followed: String?
    @ObservationIgnored private var pinned = false

    /// The preview's node, beside the view's own model (which it hides while the panel is open).
    let node = SCNNode()

    init() {
        resources = ModelsSource.content
        // The model reader's own colours for a picture (`own`) come from the pictures here.
        let res = resources
        ModelTextures.means.withLock { $0 = { library, name in Self.mean(Self.pictureURL(library, name, resources: res)) } }
        func arg(_ flag: String) -> String? {
            CommandLine.arguments.firstIndex(of: flag).flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        }
        if let m = arg("-materials-model") { open = true; pinned = true; model = m; loadModel() }
        if let m = arg("-materials-material") { material = m; loadDraft() }
    }

    var dirty: Bool { working != saved }

    /// Every change that could be saved and isn't yet: the open materials.json's, and those left for another model's.
    var changes: [MaterialsSave.Change] {
        var out = unsaved.map { MaterialsSave.Change(file: $0.key, before: $0.value.wasThere ? $0.value.saved : nil, after: $0.value.working) }
        if dirty, let files { out.append(.init(file: files.materials, before: wasThere ? saved : nil, after: working)) }
        return out.filter { !Self.isReadOnly($0.file) }.sorted { $0.file.path < $1.file.path }
    }

    /// Saves them all. Returns why any weren't (they're kept), or nil.
    func saveAll() -> String? {
        let (done, failed) = MaterialsSave.saveAll(changes)
        for (file, now) in done {
            unsaved[file] = nil
            if file == files?.materials { saved = now; working = now; wasThere = true; loadDraft() }
        }
        return failed.isEmpty ? nil : failed.joined(separator: "\n")
    }

    // MARK: What there is

    /// Every model file the app reads: the base's by name, a map's as `<map>:<name>` (its full versions, not the
    /// lighter ones or the bakes for routes).
    var models: [String] { builtIn + YourModels.list(YourModels.models(in: ModelsSource.yours)).map { YourModels.library + ":" + $0 } }

    /// Whether the open model's materials can't be saved: Bikar's own, inside this app (the download from bikar.app).
    var readOnly: Bool { files.map { Self.isReadOnly($0.materials) } ?? false }
    private static func isReadOnly(_ file: URL) -> Bool { file.path.hasPrefix(Bundle.main.bundlePath + "/") }

    /// Bikar's own and the built-in maps', listed once.
    @ObservationIgnored private lazy var builtIn: [String] = {
        func plain(_ f: String) -> Bool {
            f.hasSuffix(".obj") && ![".far.", ".mid.", ".distant.", ".hi."].contains { f.contains($0) } && !f.contains("--")
        }
        var out = ModelFolder(BaseFolder.models(in: resources)).files.keys.filter(plain).map { String($0.dropLast(4)) }.sorted()
        let maps = resources.appendingPathComponent("Maps")
        for map in ((try? FileManager.default.contentsOfDirectory(atPath: maps.path)) ?? []).sorted() {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: maps.appendingPathComponent(map).appendingPathComponent("models").path)) ?? []
            out += files.filter(plain).map { map + ":" + $0.dropLast(4) }.sorted()
        }
        return out
    }()

    /// The pictures a material may take: Bikar's own (`base:`, in Base/textures) and, for a map's model, the map's;
    /// not the normal maps (`-n.png`, paired with their picture) or the checker.
    var pictures: [String] {
        func list(_ dir: URL, _ prefix: String) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
                .filter { $0.hasSuffix(".png") && !$0.hasSuffix("-n.png") && $0 != "checker.png" }.sorted().map { prefix + $0 }
        }
        var out = list(BaseFolder.url(in: resources).appendingPathComponent("textures"), ModelMaterials.basePrefix)
        if let f = files, f.library != "base" { out += list(f.materials.deletingLastPathComponent().appendingPathComponent("textures"), "") }
        return out
    }

    /// A picture's normal map: `<name>-n.png` beside it, if there is one.
    func normal(of picture: String) -> String? {
        guard picture.hasSuffix(".png") else { return nil }
        let n = String(picture.dropLast(4)) + "-n.png"
        return files.flatMap { FileManager.default.fileExists(atPath: Self.pictureURL($0.library, n, resources: resources).path) ? n : nil }
    }

    // MARK: Loading

    private func loadModel() {
        status = ""
        if dirty, let left = files?.materials { unsaved[left] = (saved, working, wasThere) }
        saved = ModelMaterials()
        working = saved
        guard let model else { files = nil; names = []; return }
        let (library, name) = model.contains(":") ? (String(model.split(separator: ":")[0]), String(model.split(separator: ":")[1])) : ("base", model)
        let obj: URL?, materials: URL
        if library == "base" {
            obj = ModelFolder(BaseFolder.models(in: resources)).files[name + ".obj"]
            materials = BaseFolder.book("materials.json", in: resources)
        } else if library == YourModels.library {
            obj = YourModels.models(in: ModelsSource.yours).appendingPathComponent(name + ".obj")
            materials = YourModels.materials(in: ModelsSource.yours)
        } else {
            let dir = resources.appendingPathComponent("Maps").appendingPathComponent(library)
            obj = dir.appendingPathComponent("models").appendingPathComponent(name + ".obj")
            materials = dir.appendingPathComponent("materials.json")
        }
        guard let obj, let data = try? Data(contentsOf: obj), let read = try? OBJModel.read(data, limits: .model) else {
            files = nil; names = []; status = "Couldn't read \(model)'s OBJ file"; return
        }
        files = (obj, materials, library)
        var counts: [String: Int] = [:], order: [String] = []
        for part in read.parts { for m in part.meshes {
            if counts[m.material] == nil { order.append(m.material) }
            counts[m.material, default: 0] += m.triangles
        } }
        names = order.filter { !$0.isEmpty }.map { Named(name: $0, triangles: counts[$0] ?? 0) }
        if let left = unsaved.removeValue(forKey: materials) {
            (saved, working, wasThere) = left
            status = "With changes not saved yet"
        } else {
            readMaterials(materials)
        }
        let keep = material
        material = names.contains { $0.name == keep } ? keep : names.first?.name
        loadDraft()
        version += 1
    }

    private func readMaterials(_ url: URL) {
        do {
            let read = try MaterialsSave.read(url)
            wasThere = read != nil
            saved = read ?? ModelMaterials()
        } catch {
            // Nothing's saved over it (`MaterialsSave`).
            wasThere = true
            saved = ModelMaterials()
            status = "\(error)"
        }
        working = saved
    }

    /// The model's file name (without its map).
    private var fileName: String? { model.map { $0.contains(":") ? String($0.split(separator: ":")[1]) : $0 } }

    /// The key the draft is saved under.
    private var key: String? {
        guard let material, let fileName else { return nil }
        return thisModelOnly ? fileName + "/" + material : material
    }

    /// The draft from what the material is now (its own key, else what the model reads for it).
    private func loadDraft() {
        guard let material, let key else { return }
        loading = true
        defer { loading = false }
        let m = working.materials[key] ?? working.material(material, model: fileName)
        hex = m?.hex
        followsVT = m?.texture != nil && m?.project == nil
        let p = m?.project ?? ModelMaterials.Projection()
        texture = m?.project != nil ? (m?.texture ?? "") : ""
        across = Double(p.tile.x)
        along = Double(p.tile.y)
        grain = p.grain
        space = p.space
        rotate = Double(p.rotate)
        contrast = Double(p.contrast)
        own = p.own
        bumps = m?.project == nil || p.normal != nil
        bump = Double(p.bump)
        version += 1
    }

    /// The draft into the working materials, and the preview built again.
    private func draftChanged() {
        guard !loading, !followsVT, let material, let key else { return }
        var m = working.materials[key] ?? working.material(material, model: fileName) ?? ModelMaterials.Material()
        if texture.isEmpty {
            m.texture = nil
            m.project = nil
            m.hex = hex
        } else {
            m.texture = texture
            m.build = nil
            let box = space == .box
            m.project = ModelMaterials.Projection(tile: SIMD2(Float(across), Float(along)), grain: box ? grain : .y, rotate: box ? Float(rotate) : 0,
                                                  contrast: Float(contrast), own: own, normal: bumps ? normal(of: texture) : nil, bump: Float(bump),
                                                  space: space)
            m.hex = own ? nil : hex
        }
        m.color = m.hex.flatMap(ModelMaterials.colour)
        working.materials[key] = m
        version += 1
    }

    /// Writes the panel's changes into the model's materials.json as it is now (`MaterialsSave`), as
    /// `ModelMaterials.encoded` writes it (sorted, so only the lines that changed change).
    func save() {
        guard let files, !readOnly else { return }
        do {
            saved = try MaterialsSave.save(before: wasThere ? saved : nil, after: working, to: files.materials)
            working = saved
            wasThere = true
            loadDraft()
            status = "Saved \(files.materials.lastPathComponent)"
        } catch {
            status = "Not saved: \(error)"
        }
    }

    /// Lets the panel's changes go, for what the file says now.
    func revert() {
        status = ""
        if let files { readMaterials(files.materials) } else { working = saved }
        loadDraft()
    }

    // MARK: The preview

    /// Called as the view updates: shows the preview in place of the view's own model while the panel is open, built
    /// again whenever the model, the draft or the checker change, and follows the list to a model with an OBJ file.
    func sync(_ library: Library, holder: SCNNode, view: ZoomingSceneView) {
        let open = self.open, version = self.version
        if open, let entry = library.current, entry.id != followed {
            followed = entry.id
            // After this update, not during it.
            let file = entry.isYours ? YourModels.library + ":" + entry.file : entry.file
            // A model given at launch stays until the list's selection changes.
            if pinned { pinned = false } else if models.contains(file) { DispatchQueue.main.async { self.model = file } }
        }
        holder.isHidden = open && files != nil
        node.isHidden = !(open && files != nil)
        guard open, files != nil, built != version else { return }
        built = version
        rebuild(view)
    }

    private func rebuild(_ view: ZoomingSceneView) {
        node.childNodes.forEach { $0.removeFromParentNode() }
        guard let files, let fileName else { return }
        var shown = working
        // The checker on the material as the model reads it: its own key's, or a shared name's (every scene's `stone`).
        if checker, let key, let material, let m = working.materials[key] ?? working.material(material, model: fileName), m.project != nil {
            var c = m, p = m.project ?? ModelMaterials.Projection()
            c.texture = ModelMaterials.basePrefix + "checker.png"
            p.normal = nil
            p.contrast = max(p.contrast, 1)
            c.project = p
            shown.materials[key] = c
        }
        // A lighter or Ultra's version (`pine.hi`) is read as the app reads it: by its model's name, at its level.
        let level = ModelLibrary.Level.allCases.first { !$0.rawValue.isEmpty && fileName.hasSuffix($0.rawValue) } ?? .near
        let name = level == .near ? fileName : String(fileName.dropLast(level.rawValue.count))
        guard let model = ModelLibrary.load(files.obj, name: name, materials: shown, level: level, library: files.library) else {
            status = "Couldn't read \(fileName)"
            return
        }
        var props = MeshData(), glow = MeshData(), laid: [String: MeshData] = [:], world: [Int: MeshData] = [:]
        for part in model.parts {
            let at = simd_float4x4.place(part.pivot)
            for piece in part.pieces {
                let tint = piece.tint == nil ? SIMD3<Float>.one : piece.colour
                // A world projection's place rides in its colours' alpha (WorldSurfaces): a mesh of its own here, opaque.
                var mesh = piece.mesh
                let place = mesh.colors.first.flatMap { WorldSurfaces.place(alpha: $0.w) }
                for i in mesh.colors.indices { mesh.colors[i].w = 1 }
                if piece.glow > 0 { glow.append(mesh, at, tint: piece.colour * piece.glow) }
                else if let key = piece.surface { laid[key, default: MeshData()].append(mesh, at, tint: tint) }
                else if let place { world[place, default: MeshData()].append(mesh, at, tint: tint) }
                else { props.append(mesh, at, tint: tint) }
            }
        }
        if let n = props.node(Self.painted) { n.castsShadow = true; node.addChildNode(n) }
        if let n = glow.node(Self.lit) { node.addChildNode(n) }
        for (key, mesh) in laid.sorted(by: { $0.key < $1.key }) {
            if let n = mesh.node(material(key, library: files.library)) { n.castsShadow = true; node.addChildNode(n) }
        }
        if !world.isEmpty {
            let atlas = worldAtlas(shown, library: files.library)
            for (place, mesh) in world.sorted(by: { $0.key < $1.key }) {
                if let n = mesh.node(worldMaterial(place, atlas)) { n.castsShadow = true; node.addChildNode(n) }
            }
        }
        // A model the list didn't open is framed as the view frames its own.
        guard framed != self.model else { return }
        framed = self.model
        let all = props.positions + glow.positions + laid.values.flatMap(\.positions) + world.values.flatMap(\.positions)
        guard !all.isEmpty else { return }
        let lo = all.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let hi = all.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        var centre = (lo + hi) / 2
        let reach = simd_length(hi - lo)
        let distance = max(reach * 1.45, (hi.y - lo.y) * 1.3 / (2 * tan(16 * .pi / 180)))
        func number(_ flag: String) -> Double? {
            CommandLine.arguments.firstIndex(of: flag).flatMap { $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil }
        }
        // `-materials-height <metres>`: the view aimed at that height (a tree's trunk under its crown).
        if let h = number("-materials-height") { centre.y = Float(h) }
        let eye = centre + simd_normalize(SIMD3<Float>(0.62, 0.22, -0.75)) * distance
        // After the view's own update, which frames the list's model.
        let zoom = number("-materials-zoom")
        DispatchQueue.main.async {
            view.home = (eye, centre)
            view.reset()
            if let zoom { view.zoom(by: zoom) }
        }
    }

    // MARK: Materials for the preview

    /// Flat facets, as the world draws its props (ModelView's), under SceneKit's light.
    @MainActor private static let painted: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = NSColor.white
        m.isDoubleSided = true
        m.shaderModifiers = [.surface: """
        #pragma body
        float3 facet = normalize(cross(dfdx(_surface.position), dfdy(_surface.position)));
        _surface.normal = facet.z < 0.0 ? -facet : facet;
        """]
        return m
    }()

    @MainActor private static let lit: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.white
        m.isDoubleSided = true
        return m
    }()

    /// A projected look as the world draws it (`ModelTextureShader`): the picture's detail (over its average, from its
    /// smallest mipmap) times the faces' colour, its normal map bending the facets, under SceneKit's light. The picture
    /// rides in `multiply` too, only so SceneKit hands the shader the faces' texture coordinates (its multiply is undone).
    private static let surface = """
    #pragma arguments
    texture2d<float> pTex;
    texture2d<float> pNrm;
    float4 pK;
    #pragma body
    constexpr sampler sLin(address::repeat, filter::linear, mip_filter::linear);
    float2 uv = _surface.multiplyTexcoord;
    _surface.multiply = float4(1.0);
    float4 c = pTex.sample(sLin, uv);
    float3 m = pTex.sample(sLin, float2(0.5), level(16.0)).rgb;
    float lo = 0.004, hi = 4.0;
    float3 d = clamp(c.rgb / max(m, float3(lo)), float3(0.0), float3(hi));
    _surface.diffuse.rgb *= mix(float3(1.0), d, pK.x);
    float3 p = _surface.position;
    float3 facet = normalize(cross(dfdx(p), dfdy(p)));
    float3 N = facet.z < 0.0 ? -facet : facet;
    if (pK.y > 0.0) {
        float3 tn = pNrm.sample(sLin, uv).xyz * 2.0 - 1.0;
        tn.xy *= pK.y;
        float3 dp1 = dfdx(p), dp2 = dfdy(p);
        float2 du1 = dfdx(uv), du2 = dfdy(uv);
        float3 c1 = cross(dp2, N), c2 = cross(N, dp1);
        float3 T = c1 * du1.x + c2 * du2.x;
        float3 B = c1 * du1.y + c2 * du2.y;
        // The frame's handedness: Metal's screen y runs down (GLSL's up), so without this sign every bump would be lit
        // from below.
        float pSide = dot(dp1, c1) < 0.0 ? -1.0 : 1.0;
        T *= pSide; B *= pSide;
        T *= rsqrt(max(dot(T, T), 1e-20));
        B *= rsqrt(max(dot(B, B), 1e-20));
        N = normalize(T * tn.x + B * tn.y + N * abs(tn.z));
    }
    _surface.normal = N;
    """

    @ObservationIgnored private var textures: [URL: MTLTexture] = [:]

    private func gpu(_ url: URL, srgb: Bool) -> MTLTexture? {
        if let hit = textures[url] { return hit }
        guard let device = MTLCreateSystemDefaultDevice(),
              let t = Self.grey(url, srgb: srgb, device: device)
                ?? (try? MTKTextureLoader(device: device).newTexture(URL: url, options: [.SRGB: srgb, .generateMipmaps: true])) else { return nil }
        textures[url] = t
        return t
    }

    /// A grey picture (one channel, or grey and alpha) as RGBA, its grey in red, green and blue, as the app has it
    /// (`MapTextures.decode`): the texture loader would make it one channel, which the shader reads as red. Nil for any
    /// other picture.
    nonisolated static func grey(_ url: URL, srgb: Bool, device: MTLDevice) -> MTLTexture? {
        guard let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data), rep.bitsPerSample == 8, !rep.isPlanar,
              rep.samplesPerPixel <= 2, let src = rep.bitmapData else { return nil }
        let w = rep.pixelsWide, h = rep.pixelsHigh, n = rep.samplesPerPixel, row = rep.bytesPerRow
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let s = src[y * row + x * n], o = (y * w + x) * 4
                bytes[o] = s
                bytes[o + 1] = s
                bytes[o + 2] = s
                if n == 2 { bytes[o + 3] = src[y * row + x * n + 1] }
            }
        }
        // The same bytes as an RGBA picture, which the loader takes as it is (sRGB for a colour picture).
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: srgb ? CGColorSpace.sRGB : CGColorSpace.linearSRGB),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: n == 2 ? CGImageAlphaInfo.last.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(cgImage: image, options: [.SRGB: srgb, .generateMipmaps: true])
    }

    private func material(_ key: String, library: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = NSColor.white
        m.isDoubleSided = true
        m.shaderModifiers = [.surface: Self.surface]
        let look = ModelTextures.look(key)
        let picture = look.flatMap { gpu(Self.pictureURL(library, $0.texture, resources: resources), srgb: true) }
        let normal = look?.normal.flatMap { gpu(Self.pictureURL(library, $0, resources: resources), srgb: false) }
        m.multiply.contents = picture
        m.multiply.wrapS = .repeat
        m.multiply.wrapT = .repeat
        m.setValue(SCNMaterialProperty(contents: picture as Any), forKey: "pTex")
        m.setValue(SCNMaterialProperty(contents: (normal ?? picture) as Any), forKey: "pNrm")
        let k = SCNVector4(CGFloat(picture == nil ? 0 : look?.contrast ?? 0), CGFloat(normal == nil ? 0 : look?.bump ?? 0), 0, 0)
        m.setValue(NSValue(scnVector4: k), forKey: "pK")
        return m
    }

    /// A world projection as the world draws it (`WorldSurfaces`: its maths, `decl`), laid in the model's own metres
    /// (the preview's world turns on its turntable), under SceneKit's light: one material a place.
    private static let worldSurface = """
    #pragma arguments
    \(WorldSurfaces.args)float4 wSurfI;
    #pragma declaration
    \(WorldSurfaces.decl)
    #pragma body
    float3 Pv = _surface.position;
    float3 facet = normalize(cross(dfdx(Pv), dfdy(Pv)));
    float3 Nv = facet.z < 0.0 ? -facet : facet;
    float4x4 inv = scn_node.inverseModelViewTransform;
    float3 Pm = (inv * float4(Pv, 1.0)).xyz;
    float3 Nm = normalize((inv * float4(Nv, 0.0)).xyz);
    float3 N = Nm;
    float3 d = bkSurfLay(wSurf, wSurfP, wSurfK, int(wSurfI.x), Pm, Nm, N, length(Pv));
    _surface.diffuse.rgb *= d;
    _surface.normal = normalize((scn_node.modelViewTransform * float4(N, 0.0)).xyz);
    """

    /// The world projections' atlas for the preview (the model's library's looks, as the panel has them now), with its
    /// normal maps; nil when none has a picture.
    private func worldAtlas(_ materials: ModelMaterials, library: String) -> (texture: MTLTexture, params: MTLTexture, atlas: WorldSurfaces.Atlas)? {
        let first = library == "base" ? 0 : WorldSurfaces.perLibrary
        let sources = WorldSurfaces.looks(materials).enumerated().map { i, look in
            WorldSurfaces.Source(place: first + i, look: look, picture: Self.image(Self.pictureURL(library, look.texture, resources: resources)),
                                 normal: look.normal.flatMap { Self.image(Self.pictureURL(library, $0, resources: resources)) })
        }
        guard let device = MTLCreateSystemDefaultDevice(), let a = WorldSurfaces.atlas(sources, normals: true),
              let t = WorldSurfaces.gpu(a, device: device), let p = WorldSurfaces.gpu(params: a.params, device: device) else { return nil }
        return (t, p, a)
    }

    private static func image(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func worldMaterial(_ place: Int, _ atlas: (texture: MTLTexture, params: MTLTexture, atlas: WorldSurfaces.Atlas)?) -> SCNMaterial {
        guard let atlas else { return Self.painted }
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = NSColor.white
        m.isDoubleSided = true
        m.shaderModifiers = [.surface: Self.worldSurface]
        m.setValue(SCNMaterialProperty(contents: atlas.texture), forKey: "wSurf")
        func v(_ x: SIMD4<Float>) -> NSValue { NSValue(scnVector4: SCNVector4(CGFloat(x.x), CGFloat(x.y), CGFloat(x.z), CGFloat(x.w))) }
        m.setValue(v(SIMD4(1, 1, Float(atlas.atlas.rows), 0)), forKey: "wSurfK")
        m.setValue(v(SIMD4(Float(place), 0, 0, 0)), forKey: "wSurfI")
        m.setValue(SCNMaterialProperty(contents: atlas.params), forKey: "wSurfP")
        return m
    }

    /// Where a material's picture is: Bikar's own (`base:`) in Base/textures, a map's in its textures/.
    nonisolated static func pictureURL(_ library: String, _ name: String, resources: URL) -> URL {
        if name.hasPrefix(ModelMaterials.basePrefix) {
            return BaseFolder.url(in: resources).appendingPathComponent("textures").appendingPathComponent(String(name.dropFirst(ModelMaterials.basePrefix.count)))
        }
        if library == YourModels.library { return YourModels.textures(in: ModelsSource.yours).appendingPathComponent(name) }
        return resources.appendingPathComponent("Maps").appendingPathComponent(library).appendingPathComponent("textures").appendingPathComponent(name)
    }

    /// A picture's average colour, linear (every fourth pixel each way), as the app works it out (`MapTextures.mean`).
    nonisolated static func mean(_ url: URL) -> SIMD3<Float>? {
        guard let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data), rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return nil }
        func linear(_ c: CGFloat) -> Float {
            let v = Float(c)
            return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
        }
        var sum = SIMD3<Float>.zero, n: Float = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 4) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                sum += SIMD3(linear(c.redComponent), linear(c.greenComponent), linear(c.blueComponent))
                n += 1
            }
        }
        return n > 0 ? sum / n : nil
    }
}

/// The window's inspector holding the panel, and the toolbar's button that opens it.
struct MaterialInspector: ViewModifier {
    @Bindable var editor = MaterialEditor.shared

    func body(content: Content) -> some View {
        content
            .inspector(isPresented: $editor.open) { MaterialPanel().inspectorColumnWidth(min: 280, ideal: 330) }
            .toolbar {
                Toggle("Materials", systemImage: "paintpalette", isOn: $editor.open)
                    .help("Projected textures on the model's materials")
            }
    }
}

/// The panel itself, in the window's inspector.
struct MaterialPanel: View {
    @Bindable var editor = MaterialEditor.shared

    var body: some View {
        Form {
            Section("Model") {
                TextField("Find a model file", text: $editor.query)
                let words = editor.query.lowercased().split(separator: " ")
                if !words.isEmpty {
                    ForEach(editor.models.filter { m in words.allSatisfy { m.contains($0) } }.prefix(12), id: \.self) { m in
                        Button(m) { editor.model = m; editor.query = "" }
                            .buttonStyle(.link)
                    }
                }
                Text(editor.model ?? "Choose a model with an OBJ file")
                    .font(.headline)
            }
            if !editor.names.isEmpty {
                Section("Material") {
                    Picker("Material", selection: $editor.material) {
                        ForEach(editor.names, id: \.name) { n in Text("\(n.name) (\(n.triangles) triangles)").tag(Optional(n.name)) }
                    }
                    Toggle("This model only", isOn: $editor.thisModelOnly)
                        .help("Save as <model>/<material>, for this model alone; off, for every model with a material of this name")
                }
                if editor.followsVT {
                    Section { Text("This material's texture follows the file's texture coordinates (vt): the panel leaves it as it is.") }
                } else {
                    Section("Picture") {
                        Picker("Texture", selection: $editor.texture) {
                            Text("None").tag("")
                            ForEach(editor.pictures, id: \.self) { Text($0).tag($0) }
                        }
                        Toggle("Checker (size and direction)", isOn: $editor.checker)
                            .help("Shows Base/textures/checker.png in its place: a square a copy, the arrows up the picture. Not saved.")
                    }
                    if !editor.texture.isEmpty {
                        Section("Laid") {
                            LabeledContent("Across, metres a copy") { Stepper(value: $editor.across, in: 0.05...100, step: 0.05) { Text(String(format: "%.2f", editor.across)) } }
                            Slider(value: $editor.across, in: 0.05...6)
                            LabeledContent("Along, metres a copy") { Stepper(value: $editor.along, in: 0.05...100, step: 0.05) { Text(String(format: "%.2f", editor.along)) } }
                            Slider(value: $editor.along, in: 0.05...6)
                            Picker("Laid in", selection: $editor.space) {
                                Text("The model").tag(ModelMaterials.Projection.Space.box)
                                Text("The world").tag(ModelMaterials.Projection.Space.world)
                            }
                            .pickerStyle(.segmented)
                            .help("The model: laid when it's read, turning with it (box). The world: laid as it's drawn, in metres, up each face (world): a tree's bark, the ground's rocks, the crowd")
                            if editor.space == .box {
                                Picker("Grain along", selection: $editor.grain) {
                                    ForEach(ModelMaterials.Projection.Axis.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }
                                .pickerStyle(.segmented)
                                .help("The model's axis the picture's height runs along: x across it, y up, z front to back")
                                LabeledContent("Turn, degrees") { Text(String(format: "%.0f", editor.rotate)) }
                                Slider(value: $editor.rotate, in: -180...180, step: 15)
                            }
                            LabeledContent("Contrast") { Text(String(format: "%.2f", editor.contrast)) }
                            Slider(value: $editor.contrast, in: 0...3)
                            Toggle("The picture's own colours", isOn: $editor.own)
                                .help("The faces take the picture's average colour rather than the material's colour")
                            if editor.normal(of: editor.texture) != nil {
                                Toggle("Bumps (its normal map)", isOn: $editor.bumps)
                                if editor.bumps {
                                    LabeledContent("Depth") { Text(String(format: "%.2f", editor.bump)) }
                                    Slider(value: $editor.bump, in: 0...3)
                                }
                            }
                        }
                    }
                }
                Section {
                    if editor.readOnly {
                        Text("Bikar's own models are part of this app and can't be changed here: Copy to Your Models (in the toolbar) and change the copy.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Save to materials.json") { editor.save() }
                            .disabled(!editor.dirty || editor.readOnly)
                        Button("Revert") { editor.revert() }
                            .disabled(!editor.dirty)
                    }
                }
            }
            if !editor.status.isEmpty { Text(editor.status).font(.callout) }
        }
        .formStyle(.grouped)
    }
}
