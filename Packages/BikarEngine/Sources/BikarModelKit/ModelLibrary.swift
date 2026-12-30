import Foundation
import SceneKit
import os
import simd
import BikarCore

/// Models from files (AGENTS.md, "Models"): the base's, in `Base/models`' folders by kind (`base:man`, in `people/`), and
/// each map folder's, in `Maps/<map>/models/` (`london:phone-box`, `velora:starship`), every one OBJ text with its
/// library's materials.json.
/// A model is read once, through the bounded reader (`OBJModel`), and kept converted, so copies cost nothing more to
/// load and share their meshes.
///
/// Two ways to put a model in the world, chosen for draw calls and memory:
/// - **Many copies** (a crowd, street furniture along a road): `Model.append` copies its triangles into a chunk's
///   meshes, tinted per copy, as the code-built scenery is; a chunk is still one draw call per material,
///   however many copies it holds.
/// - **One thing that moves** (a landmark's sails, a vehicle): `node` makes an SCNNode with a child per part at its
///   pivot (so a part turns about it), its geometry shared by every copy of the model; a copy with tints gets its
///   own materials, one per tint colour, cached.
///
/// Tints: a material named `kit`, `accent`, `skin`, `hair`, `clothes` or `paint` (or one of those, a hyphen and a
/// word: `clothes-legs`) takes the colour the game gives that copy, times the faces' vertex colours (their shading);
/// without one, the material's own colour from materials.json (`model/name` before `name`).
public enum ModelLibrary {
    /// A model's level of detail: its full version, a lighter one in `<name>.mid.obj`, `.far.obj`, `.distant.obj`, or
    /// its most detailed in `<name>.hi.obj` (drawn on Ultra in the full version's place: `prefersHi`).
    public enum Level: String, Sendable, CaseIterable {
        case near = "", mid = ".mid", far = ".far", distant = ".distant", hi = ".hi"
    }

    /// Ultra (`GraphicsProfile.ultra`): a model's full version is its `.hi.obj` where it has one. Set as a ride's world
    /// is built.
    public static var prefersHi: Bool {
        get { hiPreferred.withLock { $0 } }
        set { hiPreferred.withLock { $0 = newValue } }
    }
    private static let hiPreferred = OSAllocatedUnfairLock(initialState: false)

    /// One part's faces in one material, ready for the world: positions in the part's frame, colours linear (the
    /// vertex colours, times the material's colour unless it's a tint), texture coordinates as the world's shaders
    /// read them (animation flags: `WorldShaders`; zero for a plain material, a `sway` one's weights, a `leaves`
    /// one's texture and weights), and normals only where the file gave them (otherwise faceted, as all the world's
    /// are).
    public struct Piece: Sendable {
        public var material: String
        /// The tint this material takes per copy, nil for a plain one.
        public var tint: String?
        /// How the world draws it, by the material's name (`sway`, `leaves`…).
        public var look: ModelMaterials.Look = .plain
        /// The material's colour: a tint's when the game sets none. Linear.
        public var colour: SIMD3<Float>
        /// Above 0 it gives light: its colour times this, drawn with the world's glow.
        public var glow: Float
        var doubleSided: Bool
        public var mesh: MeshData
        /// The material's texture (a file in its folder's textures/), for a plain or drape material: then the mesh's
        /// texture coordinates are the file's `vt` (v down, as the GPU reads a picture), not the shaders' flags.
        public var texture: String? = nil
        /// A projected texture's slot (`ModelTextures.key`): its texture coordinates laid on by projection
        /// (`BoxProjection`), drawn with its own material. Nil for the file's `vt`.
        public var surface: String? = nil
    }

    public struct Part: Sendable {
        public init(name: String? = nil, pivot: SIMD3<Float>, pieces: [Piece], opens: OBJModel.Opening? = nil) {
            self.name = name
            self.pivot = pivot
            self.pieces = pieces
            self.opens = opens
        }

        /// nil for the faces before any `o`.
        public var name: String?
        public var pivot: SIMD3<Float>
        public var pieces: [Piece]
        /// How a `door` opens (the file's `# opens`; nil: up by its own height).
        public var opens: OBJModel.Opening? = nil
        /// A part named `door` opens as riders come, on the copies a map places (`MapPlacements`, `MapDoors`).
        var isDoor: Bool { name == "door" }
        /// A part named `stand` (or `stand-<word>`) stands on the ground under its pivot wherever the model is placed:
        /// a scene's posts, crates and animals in one file, each on its own ground.
        var stands: Bool { name.map { $0 == "stand" || $0.hasPrefix("stand-") } ?? false }
        /// A part named `footing` (or `footing-<word>`) stands on the lowest ground under it (its pivot and the two ends
        /// of its extent along x, level with the pivot), so it doesn't float on a slope: a house, a barn.
        var footing: Bool { name.map { $0 == "footing" || $0.hasPrefix("footing-") } ?? false }
        /// Either: a part with ground of its own, for the packages that place models.
        public var standsAlone: Bool { stands || footing }
    }

    public struct Model: Sendable {
        public init(name: String, parts: [Part]) {
            self.name = name
            self.parts = parts
        }

        public var name: String
        public var parts: [Part]
        public var triangles: Int { parts.reduce(0) { $0 + $1.pieces.reduce(0) { $0 + $1.mesh.indices.count / 3 } } }

        public func part(_ name: String) -> Part? { parts.first { $0.name == name } }

        /// The tints its materials take.
        var tints: Set<String> { Set(parts.flatMap { $0.pieces.compactMap(\.tint) }) }

        /// Copies the model into a chunk's meshes at `t` (its parts where they stand): lit faces into `props`, what
        /// sways (`sway`, `leaves`, `flutter`) into `sway`, glowing ones into `glow` (their colour times their
        /// strength), each tint in `tints`' colour for it (or the material's own). `phase` sets the world shader's
        /// phase, as `MeshData.append` does. (Windows, water, halos and boards need a `Sink`: here they're lit.)
        func append(_ props: inout MeshData, _ glow: inout MeshData, sway: inout MeshData, _ t: simd_float4x4,
                    tints: [String: SIMD3<Float>] = [:], phase: Float? = nil, ground: ((Float, Float) -> Float)? = nil,
                    builds: [String: SIMD2<Float>] = [:]) {
            var sink = Sink()
            add(to: &sink, t, tints: tints, phase: phase, ground: ground, builds: builds)
            props.append(sink.props)
            // Lit, without the textures' coordinates (in a lit mesh they'd read as the shaders' flags).
            for var m in [sink.windows, sink.water, sink.falls, sink.boards, sink.screens] {
                m.uvs = Array(repeating: .zero, count: m.positions.count)
                props.append(m)
            }
            glow.append(sink.glow)
            sway.append(sink.animated)
            // Textured faces in their material's colour (a vehicle's meshes take no texture).
            for (key, var m) in sink.textured {
                m.uvs = Array(repeating: .zero, count: m.positions.count)
                if Sink.glows(key) { glow.append(m) } else { props.append(m) }
            }
        }

        /// Copies the model into `sink` at `t`, each face into the mesh its look is drawn with (`Sink`). `ground`,
        /// for `drape` faces and `stand` parts: the ground's height at a world x, z (without it they stand as modelled).
        /// `lie`: the ground as it's drawn, which `drape` faces are fitted to instead (`DrapeFit`), cut where it bends.
        /// `builds`: building materials per copy, by material name (`BuildMat.uv`): a house's walls and roof in the
        /// stone, brick or tiles its place builds with (AGENTS.md, "villages.json"). `level`: the height that counts as the
        /// ground under the copy's origin for its `stand` and `footing` parts, where it isn't stood on the ground there (a
        /// house on a slope stands on its floor). `footings`: heights worked out for parts, by name.
        public func add(to sink: inout Sink, _ t: simd_float4x4, tints: [String: SIMD3<Float>] = [:], phase: Float? = nil,
                 ground: ((Float, Float) -> Float)? = nil, lie: DrapeFit.Ground? = nil, builds: [String: SIMD2<Float>] = [:], doors: Bool = false,
                 level: Float? = nil, footings: [String: Float] = [:]) {
            for (index, part) in parts.enumerated() {
                var at = part.pivot == .zero ? t : t * .place(part.pivot)
                // `doors`: a door part goes into the sink as a door, to be drawn as a node of its own that opens.
                if doors, part.isDoor {
                    sink.doors.append(Sink.Door(model: name, part: index, transform: at, tints: tints))
                    continue
                }
                // A `stand` part stands on the ground under its pivot: raised or lowered by how much the ground there
                // differs from the ground under the copy's origin (AGENTS.md, "Named parts").
                if !footings.isEmpty, let y = part.name.flatMap({ footings[$0] }) {
                    at.columns.3.y = y
                } else if let ground, part.stands {
                    let o = t.columns.3, p = at.columns.3
                    at.columns.3.y += ground(p.x, p.z) - (level ?? ground(o.x, o.z))
                } else if let ground, part.footing {
                    // The lowest of the ground under its pivot and under the two ends of its extent along x, level
                    // with the pivot (a house set into the slope it faces across, as its builders set it).
                    var lo = Float.greatestFiniteMagnitude, hi = -lo
                    for piece in part.pieces { for q in piece.mesh.positions { lo = min(lo, q.x); hi = max(hi, q.x) } }
                    let o = t.columns.3, p = at.columns.3
                    var low = ground(p.x, p.z)
                    if lo <= hi {
                        for x in [lo, hi] {
                            let w = at * SIMD4(x, 0, 0, 1)
                            low = min(low, ground(w.x, w.z))
                        }
                    }
                    at.columns.3.y += low - (level ?? ground(o.x, o.z))
                }
                for piece in part.pieces {
                    var tint = piece.tint.map { tints[$0] ?? piece.colour } ?? .one
                    switch piece.look {
                    case .plain where piece.texture != nil, .drape where piece.texture != nil:
                        // Its own texture: a mesh of its own per texture (and glowing or not), its texture coordinates
                        // kept (no phase written over them); a drape's corners on the ground as below.
                        let key = piece.glow > 0 ? Sink.key(piece.texture!, glow: true) : piece.surface ?? Sink.key(piece.texture!, glow: false)
                        // (Added to where it is: a mesh taken out of the dictionary and put back is copied whole each time.)
                        func lay(_ m: inout MeshData) {
                            if piece.look == .drape, let lie {
                                return m.append(DrapeFit.laid(piece.mesh, at, tint: piece.glow > 0 ? tint * piece.glow : tint, on: lie))
                            }
                            let start = m.positions.count
                            m.append(piece.mesh, at, tint: piece.glow > 0 ? tint * piece.glow : tint)
                            guard piece.look == .drape, let ground else { return }
                            for i in start..<m.positions.count {
                                m.positions[i].y = ground(m.positions[i].x, m.positions[i].z) + piece.mesh.positions[i - start].y * at.columns.1.y
                            }
                        }
                        lay(&sink.textured[key, default: MeshData()])
                    case .plain, .drape:
                        if piece.glow > 0 {
                            sink.glow.append(piece.mesh, at, tint: tint * piece.glow, phase: phase)
                        } else if piece.look == .drape, let lie {
                            var laid = DrapeFit.laid(piece.mesh, at, tint: tint, phase: phase, on: lie)
                            if let uv = builds[piece.material] { laid.uvs = Array(repeating: uv, count: laid.uvs.count) }
                            sink.props.append(laid)
                        } else if piece.look == .drape, let ground {
                            let start = sink.props.positions.count
                            sink.props.append(piece.mesh, at, tint: tint, phase: phase)
                            for i in start..<sink.props.positions.count {
                                let p = sink.props.positions[i], local = piece.mesh.positions[i - start]
                                sink.props.positions[i].y = ground(p.x, p.z) + local.y * (at.columns.1.y)
                            }
                            if let uv = builds[piece.material] { for i in start..<sink.props.uvs.count { sink.props.uvs[i] = uv } }
                        } else {
                            let start = sink.props.uvs.count
                            sink.props.append(piece.mesh, at, tint: tint, phase: phase)
                            if let uv = builds[piece.material] { for i in start..<sink.props.uvs.count { sink.props.uvs[i] = uv } }
                        }
                    case .sway, .leaves, .flutter: sink.animated.append(piece.mesh, at, tint: tint, phase: phase)
                    case .windows: sink.windows.append(piece.mesh, at, tint: tint)
                    case .water: sink.water.append(piece.mesh, at, tint: tint)
                    case .falls: sink.falls.append(piece.mesh, at, tint: tint)
                    case .board: sink.boards.append(piece.mesh, at, tint: tint)
                    case .light: sink.pools.append(piece.mesh, at, tint: tint)
                    case .halo:
                        if piece.glow > 0 { tint *= piece.glow }
                        sink.halos.append(piece.mesh, at, tint: tint)
                    case .screen: sink.screens.append(piece.mesh, at, tint: tint)
                    case .lamplight:
                        // Each triangle's middle is a lamp.
                        for t in stride(from: 0, to: piece.mesh.indices.count - 2, by: 3) {
                            var c = SIMD3<Float>.zero
                            for k in 0..<3 { c += piece.mesh.positions[Int(piece.mesh.indices[t + k])] }
                            let p = at * SIMD4(c / 3, 1)
                            sink.lamps.append(SIMD3(p.x, p.y, p.z))
                        }
                    }
                }
            }
        }

        /// The faces that aren't glowing (lit and swaying) as one mesh in the model's frame, each in its own colour
        /// (tints in the material's), with the world shaders' flags. A texture's faces (the file's `vt`, or laid on in the
        /// model's frame, `box`) are in their colours here: their coordinates would read as the flags. One laid in the
        /// world's (`WorldSurfaces`) is drawn wherever the mesh goes: the ground's trees and rocks take it so.
        public var merged: MeshData {
            var out = MeshData()
            for part in parts {
                let at: simd_float4x4 = .place(part.pivot)
                for piece in part.pieces where piece.glow == 0 {
                    var mesh = piece.mesh
                    if piece.texture != nil { mesh.uvs = Array(repeating: .zero, count: mesh.positions.count) }
                    out.append(mesh, at, tint: piece.tint == nil ? .one : piece.colour)
                }
            }
            // (Plants, stones and the like: often drawn by the swaying things' shader, which knows no shine.)
            for i in out.colors.indices where WorldSurfaces.shine(alpha: out.colors[i].w) != nil { out.colors[i].w = 1 }
            return out
        }

        /// Whether any of it moves in the wind (it's drawn with the world's swaying things).
        public var sways: Bool { parts.contains { $0.pieces.contains { [.sway, .leaves, .flutter].contains($0.look) } } }

        /// Its extent in its own frame (parts at their pivots).
        public var bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>) {
            var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
            for part in parts { for piece in part.pieces { for p in piece.mesh.positions { lo = simd_min(lo, p + part.pivot); hi = simd_max(hi, p + part.pivot) } } }
            return lo.x > hi.x ? (.zero, .zero) : (lo, hi)
        }
    }

    /// The meshes a model's faces go into, by how the world draws them (`ModelMaterials.Look`): lit, glowing, moving
    /// in the wind (swaying, leaves, fluttering), windows, still and falling water, halos, boards.
    public struct Sink: Sendable {
        public init() {}
        public var props = MeshData()
        public var glow = MeshData()
        public var animated = MeshData()
        public var windows = MeshData()
        public var water = MeshData()
        public var falls = MeshData()
        public var halos = MeshData()
        public var boards = MeshData()
        /// Light itself (beams, pools of light), added on at night.
        public var pools = MeshData()
        /// A video board's screen (`screen`): the pictures its landmark's board shows.
        public var screens = MeshData()
        /// Where lamps light the road from (`lamplight`).
        public var lamps: [SIMD3<Float>] = []
        /// The doors (a part named `door`), with `add(…, doors: true)`: which model (its reference, once the caller sets
        /// it) and part, where its pivot stands, and its tints.
        public struct Door: Sendable {
            public var model: String
            public var part: Int
            public var transform: simd_float4x4
            public var tints: [String: SIMD3<Float>]
        }
        public var doors: [Door] = []
        /// Faces with a texture of their own (a map's `textures/`), by `key(texture, glow:)`: lit, or glowing.
        public var textured: [String: MeshData] = [:]

        var isEmpty: Bool { [props, glow, animated, windows, water, falls, halos, boards, pools, screens].allSatisfy(\.isEmpty) && textured.values.allSatisfy(\.isEmpty) }
        public var triangles: Int {
            [props, glow, animated, windows, water, falls, halos, boards, pools, screens].reduce(0) { $0 + $1.indices.count / 3 }
                + textured.values.reduce(0) { $0 + $1.indices.count / 3 }
        }

        /// The key a texture's faces go under: lit (`lit:stone.png`) or glowing (`glow:runes.png`); a projected texture's
        /// are `ModelTextures.key`'s (`proj:base:timber.png|…`).
        public static func key(_ texture: String, glow: Bool) -> String { (glow ? "glow:" : "lit:") + texture }
        /// Whether a key's faces glow, and its texture's file name (`base:timber.png` too).
        public static func glows(_ key: String) -> Bool { key.hasPrefix("glow:") }
        public static func texture(_ key: String) -> String {
            String(key[key.index(after: key.firstIndex(of: ":")!)...].prefix { $0 != "|" })
        }
    }

    /// A reference split into its folder and name: `base:man`, `velora:starship`; a bare name is the base's.
    static func split(_ ref: String) -> (library: String, name: String) {
        guard let colon = ref.firstIndex(of: ":") else { return ("base", ref) }
        return (String(ref[..<colon]), String(ref[ref.index(after: colon)...]))
    }

    /// The bundle's folder for a library, where its materials.json is: `Base` for the base (`BaseFolder`), `Maps/<map>`
    /// for a map's.
    private static func folder(_ library: String) -> String { library == "base" ? BaseFolder.name : "Maps/" + library }

    /// Libraries outside the app: a map file's folder (`MapContent`), by the name its models go by.
    private static let folders = OSAllocatedUnfairLock<[String: URL]>(initialState: [:])

    /// Makes `folder` (a map's: `models/`, `materials.json`) the library `library`; nil, the app's own again.
    public static func register(_ library: String, folder: URL?) { folders.withLock { $0[library] = folder } }

    /// Where the model's file is in the app (or a registered map's folder), if it's there.
    static func url(_ ref: String, _ level: Level = .near) -> URL? {
        let (library, name) = split(ref)
        guard ModelNames.isValid(name), ModelNames.isValid(library) else { return nil }
        let file = name + level.rawValue
        if let dir = folders.withLock({ $0[library] }) {
            let url = dir.appendingPathComponent("models").appendingPathComponent(file + ".obj")
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        // The app's own: OBJ text in the checkout, compressed in the app (`.objz`: the build squeezes them, project.yml).
        if library == "base" {
            return baseFile(file + ".obj") ?? baseFile(file + ".objz") ?? Bundle.main.url(forResource: file, withExtension: "obj")
        }
        return Bundle.main.url(forResource: file, withExtension: "obj", subdirectory: "Maps/\(library)/models")
            ?? Bundle.main.url(forResource: file, withExtension: "objz", subdirectory: "Maps/\(library)/models")
    }

    /// A model file's text: an OBJ as written, or as the app carries its own, compressed (`.objz`, LZFSE: about a seventh
    /// of the size; the build compresses the app's Base/ and Maps/ as it copies them in, project.yml's "Compress the
    /// models"). Nil if it isn't there or doesn't unpack.
    static func data(_ url: URL) -> Data? {
        guard let raw = try? Data(contentsOf: url) else { return nil }
        guard url.pathExtension == "objz" else { return raw }
        return try? (raw as NSData).decompressed(using: .lzfse) as Data
    }

    /// The base's files in the app, by name: its models sit in folders by kind
    /// (`Base/models/trees-and-plants/pine.obj`), listed once.
    private static let base = Bundle.main.resourceURL.map { ModelFolder(BaseFolder.models(in: $0)) }

    /// A file of the base's by its name (`pine.far.obj`, `rider.usdz`), in whichever of its folders it sits.
    public static func baseFile(_ name: String) -> URL? { base?.files[name] }

    /// A library's materials.json (empty if it has none), read once.
    public static func materials(_ library: String) -> ModelMaterials {
        if let hit = materialCache.withLock({ $0[library] }) { return hit }
        let url = folders.withLock({ $0[library] }).map { $0.appendingPathComponent("materials.json") } ?? Bundle.main.url(forResource: "materials", withExtension: "json", subdirectory: folder(library))
        let loaded = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? ModelMaterials.read($0) } ?? ModelMaterials()
        materialCache.withLock { $0[library] = loaded }
        return loaded
    }

    private static let materialCache = OSAllocatedUnfairLock<[String: ModelMaterials]>(initialState: [:])
    private static let cache = OSAllocatedUnfairLock<[String: Model?]>(initialState: [:])

    /// The model `ref` at `level`, read once and kept; nil if there's no such file or it doesn't read. Safe from any
    /// thread.
    public static func model(_ ref: String, _ level: Level = .near) -> Model? {
        if level == .near, prefersHi, let hi = model(ref, exactly: .hi) { return hi }
        return model(ref, exactly: level)
    }

    /// The model `ref` at exactly `level`, whatever the graphics level (`prefersHi`): read once and kept.
    public static func model(_ ref: String, exactly level: Level) -> Model? {
        let key = ref + level.rawValue
        if let hit = cache.withLock({ $0[key] }) { return hit }
        let (library, name) = split(ref)
        let loaded = url(ref, level).flatMap { load($0, name: name, materials: materials(library), level: level, library: library) }
        cache.withLock { $0[key] = .some(loaded) }
        return loaded
    }

    /// The most triangles a model's most detailed version (`.hi.obj`) may have and still be drawn for every copy of a
    /// thing there are hundreds of (`many`): Bikar's own trees' and rocks' have up to about 1,000.
    public static let manyMost = 1_100

    /// The model `ref` in full for something copied by the hundred (a crowd, a forest's plants): on Ultra its most detailed
    /// version only where that's a light one (`manyMost`); a heavy one is for the few copies nearest the riders.
    public static func many(_ ref: String) -> Model? {
        if prefersHi, let hi = model(ref, exactly: .hi), hi.triangles <= manyMost { return hi }
        return model(ref, exactly: .near)
    }

    /// Reads a model's file and turns it into pieces for the world, with its folder's materials (`library`: whose
    /// textures a material's bare texture names are).
    public static func load(_ url: URL, name: String, materials: ModelMaterials, level: Level = .near, library: String = "base") -> Model? {
        guard let data = data(url),
              let obj = try? OBJModel.read(data, limits: level == .near || level == .mid || level == .hi ? .model : .far) else { return nil }
        return convert(obj, name: name, materials: materials, level: level, library: library)
    }

    /// `level`: a far or distant version draws a projected texture's faces in their colour, untextured
    /// (`ModelTextures.drawn`).
    public static func convert(_ obj: OBJModel, name: String, materials: ModelMaterials, level: Level = .near, library: String = "base") -> Model {
        var model = Model(name: name, parts: [])
        let grey = Atmosphere.lin(0x808080)
        // Which way the model's faces are wound (Bikar's bakes: clockwise), for a projected picture's outside; read once,
        // and only for a model with one.
        var wound: Float?
        func winding() -> Float {
            if let wound { return wound }
            let w = BoxProjection.winding(obj.parts.flatMap { $0.meshes.map { (positions: $0.positions, indices: $0.indices) } })
            wound = w
            return w
        }
        // (Bikar's rider comes with a choice of helmets: placed as a model, it wears the road one.)
        for part in obj.parts where !(library == "base" && part.name?.hasPrefix("helmet-") == true && part.name != "helmet-road") {
            var out = Part(name: part.name, pivot: part.pivot, pieces: [], opens: part.opens)
            for m in part.meshes {
                let mat = m.material.isEmpty ? nil : materials.material(m.material, model: name)
                let tint = ModelMaterials.isTint(m.material) ? m.material : nil
                let look = ModelMaterials.look(m.material)
                // A projected texture (docs/textures.md): in the model's frame (`box`) on a plain or drape face; in the
                // world's as it's drawn (`world`, WorldSurfaces) on a plain, drape or swaying one. Its picture's own colour
                // where it asks.
                let laidIn = look == .plain || look == .drape || look == .sway ? mat?.project?.space : nil
                let projection = laidIn == .box && look != .sway ? mat?.project : nil
                let world = laidIn == .world ? mat?.project : nil
                // No material and no vertex colour: grey.
                let own = (projection ?? world)?.own == true ? ModelTextures.mean(library, mat?.texture) : mat?.color ?? (m.material.isEmpty && m.colors.isEmpty ? grey : .one)
                let paint = tint == nil ? own : .one
                var mesh = MeshData()
                mesh.positions = m.positions
                // How it shines rides in the colours' alpha, on the faces the props' shader draws (not a picture laid by
                // the file's `vt`, nor a building material); a world projection's place instead (its far versions in
                // their colours, 1).
                let shine = projection != nil || ((look == .plain || look == .drape) && mat?.project == nil && mat?.texture == nil && mat?.build == nil)
                    ? WorldSurfaces.shine(mat) : 1
                let alpha = world != nil && ModelTextures.drawn(level) ? mat.flatMap { WorldSurfaces.place($0, in: materials, library: library) }.map(WorldSurfaces.alpha) ?? 1 : shine
                mesh.colors = m.colors.isEmpty ? Array(repeating: SIMD4(paint, alpha), count: m.positions.count) : m.colors.map { SIMD4($0 * paint, alpha) }
                if let projection, let texture = mat?.texture {
                    // Laid on in the model's frame before it's copied anywhere, so the picture follows each copy; its
                    // far versions in their colours.
                    guard ModelTextures.drawn(level) else {
                        mesh.uvs = flags(m, look)
                        if m.normalsFromFile { mesh.normals = m.normals }
                        mesh.indices = m.indices
                        if look != .sway { mesh.settleNormals() }
                        out.pieces.append(Piece(material: m.material, tint: tint, look: look, colour: own, glow: mat?.glow ?? 0,
                                                doubleSided: mat?.doubleSided ?? false, mesh: mesh))
                        continue
                    }
                    let laid = BoxProjection.apply(positions: m.positions, indices: m.indices, normals: m.normalsFromFile ? m.normals : [],
                                                   wound: winding(), offset: part.pivot, projection)
                    mesh.positions = laid.source.map { m.positions[$0] }
                    mesh.colors = laid.source.map { mesh.colors[$0] }
                    mesh.uvs = laid.uvs
                    if m.normalsFromFile { mesh.normals = laid.source.map { m.normals[$0] } }
                    mesh.indices = laid.indices
                    mesh.settleNormals()
                    out.pieces.append(Piece(material: m.material, tint: tint, look: look, colour: own, glow: mat?.glow ?? 0,
                                            doubleSided: mat?.doubleSided ?? false, mesh: mesh, texture: texture,
                                            surface: ModelTextures.key(texture, projection)))
                    continue
                }
                // A plain (or drape) material with a texture keeps the file's texture coordinates, v turned down (as a
                // screen's do); one built of a building material takes that material's coordinate (`BuildMat.uv`).
                let texture = (look == .plain || look == .drape) && world == nil ? mat?.texture : nil
                var built = false
                if texture != nil || look == .screen {
                    mesh.uvs = (0..<m.positions.count).map { i in i < m.uvs.count ? SIMD2(m.uvs[i].x, 1 - m.uvs[i].y) : .zero }
                } else if look == .plain, let b = mat?.build, let wall = BuildMat.named(b.wall), let roof = BuildMat.named(b.roof) {
                    mesh.uvs = Array(repeating: BuildMat.uv(wall: wall, roof: roof, seed: b.seed), count: m.positions.count)
                    built = true
                } else {
                    mesh.uvs = flags(m, look)
                }
                // A halo's size (the file's hundreds of metres) rides in its colour's alpha in tens, as the billboard
                // shader reads it.
                if look == .halo { for i in mesh.colors.indices { mesh.colors[i].w = i < m.sway.count ? m.sway[i] * 10 : 0.1 } }
                // (A building material's courses are laid on flat faces.)
                if m.normalsFromFile, !built { mesh.normals = m.normals }
                mesh.indices = m.indices
                if look == .plain || look == .drape { mesh.settleNormals() }
                out.pieces.append(Piece(material: m.material, tint: tint, look: look, colour: own, glow: mat?.glow ?? 0,
                                        doubleSided: mat?.doubleSided ?? false, mesh: mesh, texture: texture))
            }
            model.parts.append(out)
        }
        return model
    }

    /// The leaf cards that show the grasses' picture (Base/textures/grasses.png) rather than the trees' leaves.
    static let grassCards = "leaves-grass"
    /// The painted figures' material, which keeps its `vt`: v is 1 at a stroke's edge and 0 down its middle, for the road to scuff
    /// it from its edges in (`RouteDressing.roadPaint`).
    static let edged = "mark"

    /// The world shaders' flags for a mesh's vertices (`MeshData`'s texture coordinates: x the phase, y the kind and
    /// its weight; `WorldShaders.animate`): nothing for a plain material; for `sway`, kind 1 with the corner's weight
    /// (the file's `vt` third number) and its phase (u); for `leaves`, kind 6, its weight in sixteenths with the
    /// texture's v packed under it, and the texture's u (the copy's phase is added above it when it's placed:
    /// `MeshData.append`), or, for `leaves-grass`, the same from kind 8: a card of the grasses' picture; for `flutter`, kind 4 with its weight and phase; for windows, boards and halos the
    /// texture coordinates themselves.
    static func flags(_ m: OBJModel.Mesh, _ look: ModelMaterials.Look) -> [SIMD2<Float>] {
        let n = m.positions.count
        func w(_ i: Int) -> Float { i < m.sway.count ? m.sway[i] : 0 }
        func uv(_ i: Int) -> SIMD2<Float> { i < m.uvs.count ? m.uvs[i] : .zero }
        switch look {
        case .plain where m.material == edged: return (0..<n).map { uv($0) }
        case .plain, .water, .falls, .drape, .lamplight: return Array(repeating: .zero, count: n)
        case .screen: return (0..<n).map { SIMD2(uv($0).x, 1 - uv($0).y) }
        // Its phase in u (0 for the trees, whose copies take theirs as they're placed).
        case .sway: return (0..<n).map { SIMD2(uv($0).x, 1 + w($0) * 0.98) }
        case .flutter: return (0..<n).map { SIMD2(uv($0).x, 4 + min(w($0), 0.98)) }
        case .windows, .board, .halo, .light: return (0..<n).map { uv($0) }
        case .leaves:
            // Margins: u short of the next whole number, the weight's sixteenth short of the next level.
            let kind: Float = m.material.hasPrefix(grassCards) ? MeshData.grassKind : 6
            return (0..<n).map { i in SIMD2(uv(i).x * 0.99, kind + ((w(i) * 15).rounded() + uv(i).y * 0.98) / 16) }
        }
    }

    // MARK: Sizes

    /// An extent, its lowest corner and its highest.
    public typealias Extent = (lo: SIMD3<Float>, hi: SIMD3<Float>)
    private static let extentCache = OSAllocatedUnfairLock<[String: Extent]>(initialState: [:])

    /// The model `ref`'s extent in its own frame (`Model.bounds`), measured once however many copies ask.
    public static func extent(_ ref: String) -> Extent? {
        if let known = extentCache.withLock({ $0[ref] }) { return known }
        guard let made = model(ref)?.bounds else { return nil }
        extentCache.withLock { $0[ref] = made }
        return made
    }

    // MARK: Letting go

    /// Lets go of every model, material and geometry read so far (they're read again when next wanted): called
    /// when the app lets go of the worlds it kept (`AppModel.world`), so a map's models don't outlive it. What else a
    /// map keeps goes with them: whatever asked to (`onRelease`: the app's `MapTextures` and `MapPlacements`).
    public static func release() {
        cache.withLock { $0.removeAll() }
        materialCache.withLock { $0.removeAll() }
        geometryCache.withLock { $0.removeAll() }
        extentCache.withLock { $0.removeAll() }
        Task { @MainActor in tintCache.removeAll() }
        for hook in releaseHooks.withLock({ Array($0.values) }) { hook() }
    }

    private static let releaseHooks = OSAllocatedUnfairLock<[String: @Sendable () -> Void]>(initialState: [:])

    /// Lets go of something else a map keeps whenever its models are let go of (`release`), once per `key`.
    public static func onRelease(_ key: String, _ body: @escaping @Sendable () -> Void) {
        releaseHooks.withLock { if $0[key] == nil { $0[key] = body } }
    }

    /// The folder a map's library was registered with (`register`), if it was.
    public static func folder(of library: String) -> URL? { folders.withLock { $0[library] } }

    /// Whether the model `ref` (at `level`) is read and kept.
    static func isLoaded(_ ref: String, _ level: Level = .near) -> Bool { cache.withLock { $0[ref + level.rawValue] != nil } }

    // MARK: Nodes

    private static let geometryCache = OSAllocatedUnfairLock<[String: [GeometryBox]]>(initialState: [:])

    /// The model as a node: a child node per part, at its pivot (named as the part, so the game can turn `sails` or
    /// `crank` about it), its geometry shared by every copy of the model (one element per piece). `material` gives
    /// the world's material for a piece (lit or glowing); a copy with `tints` gets that material copied, once per
    /// tint colour, with the tint as its multiply colour. Main thread.
    @MainActor static func node(_ ref: String, _ level: Level = .near, tints: [String: SIMD3<Float>] = [:],
                                material: (Piece) -> SCNMaterial) -> SCNNode? {
        guard let model = model(ref, level) else { return nil }
        let key = ref + level.rawValue
        let boxes: [GeometryBox] = geometryCache.withLock { $0[key] } ?? {
            let made = model.parts.map { part -> GeometryBox in
                var sources = MeshData(), elements: [SCNGeometryElement] = []
                for piece in part.pieces {
                    let start = UInt32(sources.positions.count)
                    sources.append(piece.mesh)
                    let indices = piece.mesh.indices.map { $0 + start }
                    elements.append(SCNGeometryElement(indices: indices, primitiveType: .triangles))
                }
                let geometry = sources.makeGeometry()?.geometry ?? SCNGeometry()
                return GeometryBox(geometry: SCNGeometry(sources: geometry.sources, elements: elements))
            }
            geometryCache.withLock { $0[key] = made }
            return made
        }()
        let root = SCNNode()
        root.name = model.name
        for (part, box) in zip(model.parts, boxes) {
            // The shared geometry, with this copy's materials (a copy of the geometry shares its buffers).
            let g = box.geometry.copy() as! SCNGeometry
            g.materials = part.pieces.map { piece in
                let base = material(piece)
                guard let slot = piece.tint else { return base }
                return tinted(base, tints[slot] ?? piece.colour)
            }
            let n = SCNNode(geometry: g)
            n.name = part.name
            n.simdPosition = part.pivot
            root.addChildNode(n)
        }
        return root
    }

    @MainActor private static var tintCache: [String: SCNMaterial] = [:]

    /// `base` with `colour` (linear) multiplying it: one copy per material and colour, shared.
    @MainActor private static func tinted(_ base: SCNMaterial, _ colour: SIMD3<Float>) -> SCNMaterial {
        let key = "\(ObjectIdentifier(base).hashValue):\(colour.x),\(colour.y),\(colour.z)"
        if let hit = tintCache[key] { return hit }
        let m = base.copy() as! SCNMaterial
        if let space = CGColorSpace(name: CGColorSpace.linearSRGB) {
            m.multiply.contents = CGColor(colorSpace: space, components: [CGFloat(colour.x), CGFloat(colour.y), CGFloat(colour.z), 1])
        }
        tintCache[key] = m
        return m
    }
}

/// A model's lit and glowing faces as two meshes in its own frame (front towards -z), ready to copy into a chunk's
/// meshes wherever one stands.
public struct VehicleModel: Sendable {
    public var props = MeshData()
    public var glow = MeshData()
    /// Its faces in projected textures (ModelTextures), by their slot's key: drawn with their pictures where it's placed
    /// into a chunk, in their colours otherwise.
    public var textured: [String: MeshData] = [:]

    /// A model from its file (`ModelLibrary`), at `level` (or its full version if it has none), in its own frame.
    public static func file(_ ref: String, _ level: ModelLibrary.Level = .near) -> VehicleModel? {
        guard let m = ModelLibrary.model(ref, level) ?? ModelLibrary.model(ref) else { return nil }
        var v = VehicleModel(), sink = ModelLibrary.Sink()
        m.add(to: &sink, matrix_identity_float4x4)
        // As `Model.append` copies it in (what sways left out), but its projected textures kept.
        v.props = sink.props
        for var mesh in [sink.windows, sink.water, sink.falls, sink.boards, sink.screens] {
            mesh.uvs = Array(repeating: .zero, count: mesh.positions.count)
            v.props.append(mesh)
        }
        v.glow = sink.glow
        for (key, var mesh) in sink.textured.sorted(by: { $0.key < $1.key }) {
            if ModelTextures.isProjected(key) { v.textured[key] = mesh; continue }
            mesh.uvs = Array(repeating: .zero, count: mesh.positions.count)
            if ModelLibrary.Sink.glows(key) { v.glow.append(mesh) } else { v.props.append(mesh) }
        }
        return v
    }

    /// Where it stands: on `p` facing along `yaw` (the landmarks' convention: local x, z to world x·cos + z·sin,
    /// -x·sin + z·cos).
    public static func transform(_ p: SIMD3<Float>, yaw: Float) -> simd_float4x4 {
        let c = cos(yaw), s = sin(yaw)
        return simd_float4x4(columns: (SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(p, 1)))
    }

    /// Copies the model in, standing on `p` facing along `yaw`, its projected textures in their colours.
    func place(_ props: inout MeshData, _ glow: inout MeshData, _ p: SIMD3<Float>, yaw: Float) {
        let t = Self.transform(p, yaw: yaw)
        props.append(self.props, t)
        glow.append(self.glow, t)
        for (_, var m) in textured.sorted(by: { $0.key < $1.key }) {
            m.uvs = Array(repeating: .zero, count: m.positions.count)
            props.append(m, t)
        }
    }
}

/// Herds of animals grazing together (`Base/herds.json`, `HerdBook`), each placed round a spot a map gives by the
/// herd's kind.
public enum Herds {
    /// The base's herds, read once.
    public static let base: HerdBook = {
        guard let url = Bundle.main.url(forResource: "herds", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "herds", withExtension: "json"),
              let data = try? Data(contentsOf: url), let book = try? HerdBook.read(data) else { return HerdBook() }
        return book
    }()

    /// The herd scattered round the origin of `g`'s frame (ground height at local x, z): `count` animals at random in
    /// a circle of radius `spread`, none closer than `spacing` to another (a dozen tries an animal), each standing
    /// `sink` into the grass, turned at random, its size and colours drawn as the herd's `vary` says. The same herd
    /// every time for a `seed`.
    public static func place(_ herd: HerdBook.Herd, _ props: inout MeshData, _ g: (Float, Float) -> Float, seed: UInt64) {
        let ref = herd.model.contains(":") ? herd.model : "base:" + herd.model
        guard let model = ModelLibrary.many(ref) else { return }
        var rng = SeededRNG(seed: seed)
        var placed: [SIMD2<Float>] = []
        var tries = 0, glow = MeshData(), sway = MeshData()
        while placed.count < herd.count && tries < herd.count * 12 {
            tries += 1
            let a = Float.random(in: 0..<(2 * .pi), using: &rng), r = herd.spread * sqrt(Float.random(in: 0...1, using: &rng))
            let p = SIMD2(cos(a) * r, sin(a) * r)
            if placed.contains(where: { simd_distance($0, p) < herd.spacing }) { continue }
            placed.append(p)
            let (scale, tints) = herd.vary.draw(&rng)
            model.append(&props, &glow, sway: &sway, .place(SIMD3(p.x, g(p.x, p.y) - herd.sink, p.y), yaw: Float.random(in: 0..<(2 * .pi), using: &rng), scale: scale),
                         tints: tints)
        }
    }
}


/// Flocks of birds wheeling in rings (`Base/flocks.json`, `FlockBook`): a ring of a flock round a spot a map gives,
/// each bird a copy of the flock's model, spread round the ring, up and down, sized and banked into the turn, and
/// beating its wings in its own time. The same ring every time for a seed; the ring turns as a whole (its node).
public enum Flocks {
    /// The base's flocks, read once.
    public static let base: FlockBook = {
        guard let url = Bundle.main.url(forResource: "flocks", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "flocks", withExtension: "json"),
              let data = try? Data(contentsOf: url), let book = try? FlockBook.read(data) else { return FlockBook() }
        return book
    }()

    /// Ring `ring` of `flock` round the origin, `radius` metres across (times the ring's own share), as one mesh for
    /// the world's moving things (the bodies still, the wings beating).
    public static func ring(_ flock: FlockBook.Flock, _ ring: Int, radius: Float, seed: UInt64) -> MeshData {
        let ref = flock.model.contains(":") ? flock.model : "base:" + flock.model
        guard ring < flock.rings.count, let model = ModelLibrary.model(ref) else { return MeshData() }
        let rg = flock.rings[ring]
        let r0 = radius * rg.radius
        var rng = SeededRNG(seed: seed &+ 77)
        var sink = ModelLibrary.Sink()
        for i in 0..<rg.count {
            // Spaced evenly round the ring, each a little early or late.
            let a = (Float(i) + Float.random(in: -0.3...0.3, using: &rng)) / Float(rg.count) * 2 * .pi
            let r = r0 * Float.random(in: flock.spread, using: &rng)
            let p = SIMD3<Float>(cos(a) * r, Float.random(in: flock.height, using: &rng), sin(a) * r)
            // Flying along the ring, banked into the turn: its front along the tangent, its wings out and up.
            let fwd = SIMD3<Float>(-sin(a), 0, cos(a)), out = SIMD3<Float>(cos(a), flock.bank, sin(a))
            let phase = Float.random(in: 0...1, using: &rng)
            let s = Float.random(in: flock.size, using: &rng)
            let t = simd_float4x4(columns: (SIMD4(out * s, 0), SIMD4(0, s, 0, 0), SIMD4(-fwd * s, 0), SIMD4(p, 1)))
            model.add(to: &sink, t, phase: phase)
        }
        var out = sink.props
        out.append(sink.animated)
        // A texture's faces in their colours (its coordinates would read as the shaders' flags).
        for (_, var m) in sink.textured.sorted(by: { $0.key < $1.key }) {
            m.uvs = Array(repeating: .zero, count: m.positions.count)
            out.append(m)
        }
        // They're drawn by the moving things' shader, which knows no shine (`WorldSurfaces.shine`).
        for i in out.colors.indices where WorldSurfaces.shine(alpha: out.colors[i].w) != nil { out.colors[i].w = 1 }
        return out
    }
}

extension BuildMat {
    /// A building material by the name a materials.json gives it (`ModelMaterials.buildMaterials`: `stone-slab`).
    public static func named(_ name: String) -> BuildMat? { ModelMaterials.buildMaterials.firstIndex(of: name).flatMap(BuildMat.init(rawValue:)) }
}
