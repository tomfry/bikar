import Foundation
import os
import simd
import BikarCore
import BikarModelKit

/// What a map's landmarks are drawn with (`Maps/<its data>/landmarks.json`, `LandmarkBook`): a spot of a kind in the
/// map's data is drawn with that kind's model (or the one baked to its ground on this route), and its parts turn as
/// the book says.
enum LandmarkModels {
    private static let cache = OSAllocatedUnfairLock<[String: (library: String, book: LandmarkBook)?]>(initialState: [:])

    /// The book for a map's data folder (`london`, `velora`…), read once; nil if it has none.
    static func book(_ data: String?) -> (library: String, book: LandmarkBook)? {
        guard let data, ModelNames.isValid(data) else { return nil }
        if let hit = cache.withLock({ $0[data] }) { return hit }
        let url = Bundle.main.url(forResource: "landmarks", withExtension: "json", subdirectory: "Maps/" + data)
        var read: (String, LandmarkBook)?
        if let url, let d = try? Data(contentsOf: url) {
            do { read = (data, try LandmarkBook.read(d)) } catch { print("[landmarks] Maps/\(data)/landmarks.json doesn't read: \(error)") }
        }
        let loaded = read
        cache.withLock { $0[data] = .some(loaded) }
        return loaded
    }

    /// A model's reference in the book's library: a bare name is the map's own.
    static func ref(_ name: String, library: String) -> String { name.contains(":") ? name : library + ":" + name }

    /// A landmark drawn from a model: its body as a kit in its own frame (its turning parts left out unless `parts`), its
    /// falling water, a video board's screen, and the model.
    struct Drawn {
        var kit: Landmarks.Kit
        var falls: MeshData
        var screen: MeshData
        var model: ModelLibrary.Model
    }

    /// The landmark of `kind` from its model, or nil if the book has no such kind or its model isn't there. Read
    /// without keeping it: a landmark is built once.
    static func kit(_ kind: String, data: String?, parts: Bool = true) -> (kit: Landmarks.Kit, falls: MeshData, model: ModelLibrary.Model)? {
        guard let (library, book) = book(data), let lm = book.landmarks[kind], let model = lm.model else { return nil }
        return drawn(ref(model, library: library), turn: parts ? [:] : lm.turn).map { ($0.kit, $0.falls, $0.model) }
    }

    /// The model `ref` as a landmark's kit, the parts `turn` names left out (they're drawn turning).
    /// `far`: its far version (`<name>.far.obj`), or nil if it has none. `on`: the world it stands in, and where: its
    /// `drape` faces lie on the ground there, and its `stand` parts stand on their own.
    static func drawn(_ ref: String, turn: [String: LandmarkBook.Turn] = [:], far: Bool = false,
                      on: (world: WorldModel, at: simd_float4x4)? = nil) -> Drawn? {
        guard let model = far ? ModelLibrary.model(ref, exactly: .far) : ModelLibrary.model(ref) else { return nil }
        var body = model
        body.parts.removeAll { $0.name != nil && turn[$0.name!] != nil }
        var sink = ModelLibrary.Sink()
        let lie = on.flatMap { MapPlacements.drawnGround($0.world, for: model) }
        if let (w, t) = on, lie != nil || body.parts.contains(where: \.standsAlone) {
            let drawn = Landmarks.CityBuild.DrawnGround(w)
            func world(_ x: Float, _ z: Float) -> SIMD4<Float> { t * SIMD4(x, 0, z, 1) }
            let height = { (x: Float, z: Float) -> Float in let q = world(x, z); return drawn.at(SIMD2(q.x, q.z)) - q.y }
            body.add(to: &sink, matrix_identity_float4x4, ground: height, lie: lie.map { lie in
                DrapeFit.Ground(height: height, close: { let q = world($0, $1); return lie.close(q.x, q.z) })
            })
        } else {
            body.add(to: &sink, matrix_identity_float4x4)
        }
        return Drawn(kit: kit(sink), falls: sink.falls, screen: sink.screens, model: model)
    }

    /// A placed model's far version: the one the book names (`far`), and only where it names none its model's own
    /// (`<model>.far.obj`). Nil without either: in full at any distance.
    static func far(of placed: LandmarkBook.Placed, library: String) -> Drawn? {
        if let named = placed.far { return drawn(ref(named, library: library)) }
        return drawn(ref(placed.model, library: library), far: true)
    }

    /// A sink's faces as a kit, each into the mesh its look is drawn with; falling water and a video board's screen, which
    /// a kit has no meshes for, are the caller's to draw.
    static func kit(_ sink: ModelLibrary.Sink) -> Landmarks.Kit {
        var k = Landmarks.Kit()
        k.props = sink.props
        k.windows = sink.windows
        k.glow = sink.glow
        k.halos = sink.halos
        k.animated = sink.animated
        k.water = sink.water
        k.pools = sink.pools
        k.lamps = sink.lamps
        k.props.append(plain(sink.boards))
        // A projected texture's faces keep theirs (ModelTextures); a `vt` texture's are drawn in their colours, as a road
        // chunk draws them (`Chunk.put`).
        k.textured = projected(sink)
        for (key, m) in sink.textured.sorted(by: { $0.key < $1.key }) where !ModelTextures.isProjected(key) {
            if ModelLibrary.Sink.glows(key) { k.glow.append(plain(m)) } else { k.props.append(plain(m)) }
        }
        return k
    }

    /// A mesh drawn in its colours alone: without its texture coordinates, which a lit mesh would read as the shaders' flags.
    static func plain(_ m: MeshData) -> MeshData {
        var m = m
        m.uvs = Array(repeating: .zero, count: m.positions.count)
        return m
    }

    /// The boats a map's river carries (its book's `boats`), each as a kit in its own frame: the far version where it has
    /// one, since they're moored well clear of the road (`Landmarks.embankments`).
    static func boats(_ data: String?) -> [Landmarks.Kit] {
        guard let (library, book) = book(data) else { return [] }
        return book.boats.compactMap { name in
            let boat = ref(name, library: library)
            return (ModelLibrary.model(boat, exactly: .far) ?? ModelLibrary.model(boat)).map { model in
                var sink = ModelLibrary.Sink()
                model.add(to: &sink, matrix_identity_float4x4)
                return kit(sink)
            }
        }
    }

    /// The parts of a landmark that turn, each as lit and glowing meshes about its own pivot, with how it turns.
    static func turning(_ kind: String, data: String?, model: ModelLibrary.Model)
        -> [(name: String, pivot: SIMD3<Float>, props: MeshData, glow: MeshData, light: MeshData, turn: LandmarkBook.Turn, index: Int)] {
        guard let (_, book) = book(data), let lm = book.landmarks[kind] else { return [] }
        var seen: [String: Int] = [:], out: [(String, SIMD3<Float>, MeshData, MeshData, MeshData, LandmarkBook.Turn, Int)] = []
        for part in model.parts {
            guard let name = part.name, let turn = lm.turn[name] else { continue }
            let i = seen[name, default: 0]
            seen[name] = i + 1
            var sink = ModelLibrary.Sink()
            ModelLibrary.Model(name: name, parts: [ModelLibrary.Part(name: name, pivot: .zero, pieces: part.pieces)]).add(to: &sink, matrix_identity_float4x4)
            // What turns is drawn in its colours, projected textures too.
            var k = kit(sink)
            k.foldTextured()
            for m in [sink.windows, sink.water, sink.falls, sink.screens] { k.props.append(plain(m)) }
            out.append((name, part.pivot, k.props, k.glow, sink.pools, turn, i))
        }
        return out
    }

    /// A sink's faces in projected textures (ModelTextures), by their slot's key.
    static func projected(_ sink: ModelLibrary.Sink) -> [String: MeshData] { sink.textured.filter { ModelTextures.isProjected($0.key) } }
}

/// A city's landmark, or a bridge its book places, in the ride: in full near the camera, in its far version beyond
/// (`CityLOD`), each a node of its own. Its glow, halos and pools of light stay in the city's chunks, the same at any
/// distance.
struct LandmarkPiece: Sendable {
    /// What it covers of the ground (world x/z), with whatever turns on it.
    private(set) var lo: SIMD2<Float>, hi: SIMD2<Float>
    /// Its lit faces, what moves in the wind and its windows, in full and in its far version; and in full its faces in
    /// projected textures, by their slot's key (the far version's are in their colours).
    let full: [GeometryBox?], far: [GeometryBox?]
    let textured: [(key: String, box: GeometryBox)]
    let triangles: Int, farTriangles: Int

    init(_ kit: Landmarks.Kit, far: Landmarks.Kit, _ t: simd_float4x4) {
        func world(_ m: MeshData) -> MeshData {
            var out = MeshData()
            out.append(m, t)
            return out
        }
        var far = far
        far.foldTextured()
        let near = [kit.props, kit.animated, kit.windows].map(world), beyond = [far.props, far.animated, far.windows].map(world)
        let looks = kit.textured.sorted { $0.key < $1.key }.map { (key: $0.key, mesh: world($0.value)) }
        var a = SIMD2<Float>(repeating: .greatestFiniteMagnitude), b = -a
        for m in near + looks.map(\.mesh) {
            for p in m.positions { a = simd_min(a, SIMD2(p.x, p.z)); b = simd_max(b, SIMD2(p.x, p.z)) }
        }
        lo = a
        hi = b
        full = near.map { $0.makeGeometry() }
        self.far = beyond.map { $0.makeGeometry() }
        textured = looks.compactMap { look in look.mesh.makeGeometry().map { (look.key, $0) } }
        triangles = (near + looks.map(\.mesh)).reduce(0) { $0 + $1.indices.count / 3 }
        farTriangles = beyond.reduce(0) { $0 + $1.indices.count / 3 }
    }

    /// Takes in a part that turns about `hub`, reaching `radius` from it.
    mutating func cover(_ hub: SIMD3<Float>, radius: Float) {
        lo = simd_min(lo, SIMD2(hub.x, hub.z) - radius)
        hi = simd_max(hi, SIMD2(hub.x, hub.z) + radius)
    }
}

extension MapKits {
    /// The building kit for a map's data folder, as the city's generator reads it (with the library its parts are in).
    static func city(_ data: String?) -> CityLook? { kit(data).map { CityLook(kit: $0, library: data) } }
}

/// A map's building kit as the city's generator uses it: its colours, measures and styles by name, and its parts as
/// models from the map's library.
struct CityLook: Sendable {
    var kit = CityKit()
    var library: String?

    func c(_ name: String) -> SIMD3<Float> { kit.c(name) }
    func c(_ name: String, _ k: Float) -> SIMD3<Float> { kit.c(name, k) }
    func n(_ name: String, _ fallback: Float = 0) -> Float { kit.n(name, fallback) }
    func style(_ i: Int) -> CityKit.Style? { kit.style(i) }
    var parts: [String: String] { kit.parts }
    var trees: [CityKit.Tree] { kit.trees }
    var bridges: [(name: String, half: Float)] { kit.bridges }
    func palette(_ name: String) -> [[String]] { kit.palettes[name] ?? [] }
    /// What a thing the generator builds is built of, as the building shader's coordinate: the kit's `build` palette, a list
    /// of a colour's name and one of the world's building materials (`["grounds.wall", "brick"]`); plain when it isn't in it.
    func build(_ name: String) -> SIMD2<Float> {
        guard let row = palette("build").first(where: { $0.count > 1 && $0[0] == name }), let k = ModelMaterials.buildMaterials.firstIndex(of: row[1]),
              let m = BuildMat(rawValue: k) else { return .zero }
        return BuildMat.uv(wall: m, roof: m, seed: 0.37)
    }
    /// `#rrggbb` as a number (0 if it isn't one).
    func hex(_ s: String) -> UInt32 { UInt32(s.dropFirst(), radix: 16) ?? 0 }
    /// A colour as `#rrggbb`, or as a number, linear.
    func colour(_ s: String) -> SIMD3<Float> { ModelMaterials.colour(s) ?? Atmosphere.lin(0x808080) }
    func colour(_ v: UInt32) -> SIMD3<Float> { Atmosphere.lin(v) }

    /// The part `name`'s model (`parts`), read once.
    func part(_ name: String) -> ModelLibrary.Model? {
        guard let ref = kit.parts[name], let library else { return nil }
        return ModelLibrary.model(LandmarkModels.ref(ref, library: library))
    }

    /// The vehicle the kit parks at the kerb as `kind` (`traffic`: `bus`, `cab`): its model's reference, if it's there.
    func vehicle(_ kind: String) -> String? {
        guard let name = kit.traffic[kind], let library else { return nil }
        let ref = LandmarkModels.ref(name, library: library)
        return ModelLibrary.model(ref) == nil ? nil : ref
    }

    /// Copies the part `name` into a road chunk's meshes at `t`.
    func put(_ name: String, _ ch: inout RouteDressing.Chunk, _ t: simd_float4x4, phase: Float? = nil) {
        var k = Landmarks.Kit()
        put(name, &k, t, phase: phase)
        ch.props.append(k.props)
        ch.glow.append(k.glow)
        ch.halos.append(k.halos)
        ch.animated.append(k.animated)
    }

    /// Copies the part `name` into `k` at `t`, its tint materials in `tints`' colours: its lit faces into `props`, glowing
    /// into `glow`, halos into `halos`, windows into `windows`.
    func put(_ name: String, _ k: inout Landmarks.Kit, _ t: simd_float4x4, tints: [String: SIMD3<Float>] = [:], phase: Float? = nil) {
        guard let model = part(name) else { return }
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, t, tints: tints, phase: phase)
        // The city's parts in their colours, textures too.
        var parts = LandmarkModels.kit(sink)
        parts.foldTextured()
        k.props.append(parts.props)
        k.glow.append(parts.glow)
        k.halos.append(parts.halos)
        k.windows.append(parts.windows)
        k.animated.append(parts.animated)
    }
}
