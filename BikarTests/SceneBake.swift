import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The roadside scenes into files: each scene a map's roadside.json names is baked from the code that builds it into a
/// model in the base (`Base/models/scenes/scene-<name>.obj`: the scene's own faces, each thing that stood on the ground
/// at its own spot a `stand` part with its pivot there, faces between two such spots `drape`) and a scene file
/// (`Maps/<map>/scenes/<name>.json`: that model, and the models the scene placed whole, the animals, people, vehicles
/// and trees, each on the ground at its spot). Only runs when asked:
///
///   TEST_RUNNER_BIKAR_SCENE_BAKE="$PWD/Content" xcodebuild test … -only-testing:BikarTests/SceneBake
///
/// To find what stood where, each scene is built three times, on flat ground and on two sloping planes: how far each
/// corner rises with the ground says which spot's ground it stood on.
///
/// With TEST_RUNNER_BIKAR_SCENE_PROOF=1 as well it proves: (a) each model against its builder on flat ground
/// (triangles, extent, colours); (b) planned scenes' faces on their real ground against their builders there (the first
/// three of each kind on each of ten maps); (c) that the scene a site is drawn with is the one its country would have
/// built.
///
/// The builders are `SceneBuilders` (BikarTests/SceneBuilders.swift); to change a scene, change its builder there (or
/// its file directly) and bake again.
private let bakeOut = ProcessInfo.processInfo.environment["BIKAR_SCENE_BAKE"]
private let proofOn = ProcessInfo.processInfo.environment["BIKAR_SCENE_PROOF"] != nil

@MainActor struct SceneBake {
    typealias V3 = SIMD3<Float>
    static let slopeX: Float = 0.3, slopeZ: Float = 0.01

    static func kebab(_ s: String) -> String { s.reduce("") { $0 + ($1.isUppercase ? "-" + $1.lowercased() : String($1)) } }
    static let kinds: [String: SceneBuilders.Kind] = Dictionary(uniqueKeysWithValues: SceneBuilders.Kind.allCases.map { (kebab("\($0)"), $0) })

    /// What a scene file is built with.
    struct Params {
        var kind: SceneBuilders.Kind
        var flavour: TerrainWorld.Flavour
        var biome: Biome
        var snowy: Bool
        var seed: UInt64
        var roadDist: Float
        var water: Bool
    }

    static func flavour(_ s: String) -> TerrainWorld.Flavour {
        switch s {
        case "mediterranean": .mediterranean
        case "alpine": .alpine
        case "temperate": .temperate
        default: .other
        }
    }

    static func book() throws -> RoadsideBook {
        let url = try #require(Bundle.main.url(forResource: "roadside", withExtension: "json", subdirectory: "Maps/velora"))
        return try RoadsideBook.read(Data(contentsOf: url))
    }

    /// Every scene file the book names, once, with what it's built with: the first variant naming it, its country's
    /// first flavour and biome (the kind's own country where it names none), and a seed of its own (its place among
    /// the variant's scenes, which for a line's scenes is the way it bends).
    static func bakes(_ book: RoadsideBook) -> [(scene: String, kind: String, params: Params)] {
        var out: [(String, String, Params)] = []
        var done = Set<String>()
        for kind in book.scenes.keys.sorted() {
            guard let spec = book.scenes[kind], let k = kinds[kind] else { continue }
            let home = book.decks.first { $0.big.contains { $0.0 == kind } || $0.small.contains { $0.0 == kind } }?.biomes.first ?? .village
            for v in spec.variants {
                for (j, name) in v.scenes.enumerated() where done.insert(name).inserted {
                    var seed = UInt64(truncatingIfNeeded: name.utf8.reduce(1469598103934665603 as UInt64) { ($0 ^ UInt64($1)) &* 1099511628211 })
                    // A line's scenes bend in turn (the builder bends by its seed's last bit).
                    seed = (seed & ~1) | UInt64(j % 2)
                    let mid = Float(spec.setback.lowerBound + spec.setback.upperBound) / 2
                    out.append((name, kind, Params(kind: k, flavour: flavour(v.flavours.first ?? "temperate"), biome: v.biomes.first ?? home,
                                                    snowy: v.snowy ?? false, seed: seed, roadDist: RouteMap.halfWidth + mid + Float(spec.radius),
                                                    water: spec.water != nil)))
                }
            }
        }
        return out
    }

    /// One builder run: the scene at `origin` turned `yaw`, on `ground`, its whole models noted rather than drawn.
    static func run(_ p: Params, ground: @escaping (Float, Float) -> Float, water: Float?, lake: Float?, look: @escaping (V3) -> HouseLook,
                    origin: SIMD2<Float> = .zero, yaw: Float = 0) -> (RouteDressing.Chunk, [SceneBuilders.Placed]) {
        let site = SceneBuilders.Site(kind: p.kind, p: origin, yaw: yaw, radius: 1, roadDist: p.roadDist, seed: p.seed, road: 0, s: 0, side: 1,
                                     biome: p.biome, snowy: p.snowy, flavour: p.flavour)
        var k = SceneBuilders.Kit(site, ground: ground, water: water, lake: lake, look: look)
        var ch = RouteDressing.Chunk()
        let rec = SceneBuilders.Recorder()
        SceneBuilders.$recording.withValue(rec) { SceneBuilders.build(&ch, &k) }
        return (ch, rec.placed)
    }

    /// How the farmsteads' houses are built for each flavour: as at a real farmstead of that flavour on the island.
    static func looks(_ w: WorldModel) -> [TerrainWorld.Flavour: SIMD2<Float>] {
        var out: [TerrainWorld.Flavour: SIMD2<Float>] = [:]
        for s in RoadsideScenes.plan(w).sites where s.kind == "farmstead" {
            let f = TerrainWorld.Flavour.allNamed[s.flavour] ?? .other
            if out[f] == nil { out[f] = s.p }
        }
        return out
    }

    static func lookAt(_ w: WorldModel, _ reps: [TerrainWorld.Flavour: SIMD2<Float>], _ f: TerrainWorld.Flavour) -> (V3) -> HouseLook {
        let rep = reps[f] ?? reps[.temperate] ?? reps.values.first ?? .zero
        return { p in HouseStyles.look(w, at: V3(rep.x + p.x, p.y, rep.y + p.z)) }
    }

    // MARK: Baking

    struct Baked {
        var model = OBJModel()
        var materials: [String: ModelMaterials.Material] = [:]
        var pieces: [PropScene.Piece] = []
        var notes: [String] = []
        var stands = 0
        var footings = 0
        var draped = 0
        var clamped = 0
    }

    static func glowName(_ k: Float) -> String { k <= 1 ? "glow" : "glow-" + OBJWriter.fixed(k, 1) }

    /// A building material's coordinate (`BuildMat.uv`) back to its wall, roof and seed.
    static func build(_ uv: SIMD2<Float>) -> ModelMaterials.Build? {
        guard uv.y < -16 else { return nil }
        let wall = Int(uv.x.rounded(.down)), roof = Int((-uv.y - 16.5).rounded())
        let names = ModelMaterials.buildMaterials
        guard names.indices.contains(wall), names.indices.contains(roof) else { return nil }
        let seed = min(max((uv.x - Float(wall) - 0.25) / 0.5, 0), 1)
        return ModelMaterials.Build(wall: names[wall], roof: names[roof], seed: (seed * 1000).rounded() / 1000)
    }

    /// The scene's runs on flat ground and the two slopes, made into a model and its pieces.
    static func bake(_ name: String, _ p: Params, look: @escaping (V3) -> HouseLook) -> Baked {
        var out = Baked()
        let model = "scene-" + name
        let flat: RouteDressing.Chunk, placed: [SceneBuilders.Placed]
        var anchors: [[SIMD2<Float>]] = [[], []]
        // Corners that stood on the lowest of several spots (a house set into a slope): the spot they stood on differs
        // with the way the ground slopes.
        var lowest: [[Bool]] = [[], []]
        if p.water {
            // Built level with the water (its surface at 0), on a bed a little under it.
            let r = run(p, ground: { _, _ in -0.4 }, water: 0, lake: 0, look: look)
            flat = r.0
            placed = r.1
            anchors = [flat.props.positions.map { _ in .zero }, flat.glow.positions.map { _ in .zero }]
            lowest = [flat.props.positions.map { _ in false }, flat.glow.positions.map { _ in false }]
        } else {
            let sx = slopeX, sz = slopeZ
            let r = run(p, ground: { _, _ in 0 }, water: nil, lake: nil, look: look)
            flat = r.0
            placed = r.1
            let (a, pa) = run(p, ground: { x, _ in sx * x }, water: nil, lake: nil, look: look)
            let (b, pb) = run(p, ground: { x, z in sx * x + sz * z }, water: nil, lake: nil, look: look)
            // And sloping the other way.
            let (a2, _) = run(p, ground: { x, _ in -sx * x }, water: nil, lake: nil, look: look)
            let (b2, _) = run(p, ground: { x, z in -sx * x - sz * z }, water: nil, lake: nil, look: look)
            for (i, (m0, m1, m2, m3, m4)) in [(flat.props, a.props, b.props, a2.props, b2.props), (flat.glow, a.glow, b.glow, a2.glow, b2.glow)].enumerated() {
                guard [m1, m2, m3, m4].allSatisfy({ $0.positions.count == m0.positions.count && $0.indices == m0.indices }) else {
                    out.notes.append("\(name): built differently on a slope; drawn as on flat ground")
                    anchors[i] = m0.positions.map { _ in .zero }
                    lowest[i] = m0.positions.map { _ in false }
                    continue
                }
                anchors[i] = m0.positions.indices.map { j in
                    let d1 = m1.positions[j].y - m0.positions[j].y, d2 = m2.positions[j].y - m1.positions[j].y
                    return SIMD2(d1 / sx, d2 / sz)
                }
                lowest[i] = m0.positions.indices.map { j in
                    let d3 = m3.positions[j].y - m0.positions[j].y, d4 = m4.positions[j].y - m3.positions[j].y
                    return simd_distance(SIMD2(-d3 / sx, -d4 / sz), anchors[i][j]) > 0.01
                }
            }
            if pa.count != placed.count || pb.count != placed.count { out.notes.append("\(name): places different models on a slope") }
        }
        // The faces into parts (by the spot they stood on) and materials.
        struct Key: Hashable { var part: SIMD2<Int32>?; var footing = false; var material: String }
        var order: [Key] = []
        var meshes: [Key: OBJModel.Mesh] = [:]
        var builds: [String: String] = [:]
        func spot(_ a: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((a.x * 500).rounded()), Int32((a.y * 500).rounded())) }
        for (which, m) in [flat.props, flat.glow].enumerated() {
            let glow = which == 1
            for t in stride(from: 0, to: m.indices.count - 2, by: 3) {
                let ids = (0..<3).map { Int(m.indices[t + $0]) }
                let a = ids.map { anchors[which][$0] }
                let same = a.allSatisfy { simd_distance($0, a[0]) < 0.004 }
                let low = same && ids.contains { lowest[which][$0] }
                let origin = same && !low && simd_length(a[0]) < 0.004
                var part: SIMD2<Int32>? = same && !origin ? spot(a[0]) : nil
                var material: String
                var k: Float = 1
                if glow {
                    var top: Float = 0
                    for i in ids { top = max(top, m.colors[i].x, m.colors[i].y, m.colors[i].z) }
                    k = top <= 1.0001 ? 1 : min((top * 10).rounded(.up) / 10, 4)
                    material = glowName(k)
                    // A glowing face between two spots stands on its first corner's (glowing faces don't drape).
                    if !same, simd_length(a[0]) >= 0.004 { part = spot(a[0]) }
                } else if !same {
                    material = "drape"
                    out.draped += 1
                } else if ids[0] < m.uvs.count, let b = build(m.uvs[ids[0]]) {
                    let bk = "\(b.wall)|\(b.roof)|\(b.seed)"
                    if let n = builds[bk] { material = n } else {
                        material = "build-\(builds.count + 1)"
                        builds[bk] = material
                        out.materials[model + "/" + material] = ModelMaterials.Material(build: b)
                    }
                } else {
                    material = "plain"
                }
                let key = Key(part: part, footing: low, material: material)
                if meshes[key] == nil { meshes[key] = OBJModel.Mesh(material: material); order.append(key) }
                let pivot = part.map { V3(Float($0.x) / 500, 0, Float($0.y) / 500) } ?? .zero
                for i in ids {
                    let n = UInt32(meshes[key]!.positions.count)
                    meshes[key]!.positions.append(m.positions[i] - pivot)
                    var c = SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z) / k
                    if simd_reduce_max(c) > 1.002 { out.clamped += 1 }
                    c = simd_clamp(c, .zero, .one)
                    meshes[key]!.colors.append(c)
                    meshes[key]!.indices.append(n)
                }
                if glow, k > 1 { out.materials[material] = ModelMaterials.Material(glow: k) }
            }
        }
        var parts: [OBJModel.Part] = [OBJModel.Part(name: nil)]
        struct PartKey: Hashable { var spot: SIMD2<Int32>; var footing: Bool }
        var index: [PartKey: Int] = [:]
        for key in order {
            guard let mesh = meshes[key] else { continue }
            if let s = key.part {
                let pk = PartKey(spot: s, footing: key.footing)
                if let i = index[pk] { parts[i].meshes.append(mesh); continue }
                index[pk] = parts.count
                parts.append(OBJModel.Part(name: (key.footing ? "footing-" : "stand-") + "\(parts.count)", pivot: V3(Float(s.x) / 500, 0, Float(s.y) / 500), meshes: [mesh]))
            } else {
                parts[0].meshes.append(mesh)
            }
        }
        out.model.parts = parts.filter { !$0.meshes.isEmpty }
        out.stands = index.keys.filter { !$0.footing }.count
        out.footings = index.keys.filter(\.footing).count
        // The scene: the model at its middle, and each whole model on the ground at its spot.
        out.pieces = [PropScene.Piece(model: "base:" + model, at: .zero, flat: p.water)]
        for q in placed {
            var deg = Double(-q.yaw * 180 / .pi).truncatingRemainder(dividingBy: 360)
            if deg > 180 { deg -= 360 }
            if deg <= -180 { deg += 360 }
            out.pieces.append(PropScene.Piece(model: q.ref, at: SIMD2(Double(q.at.x), Double(q.at.z)), yaw: (deg * 1000).rounded() / 1000,
                                              scale: (Double(q.scale) * 10_000).rounded() / 10_000, lift: (Double(q.at.y) * 10_000).rounded() / 10_000,
                                              flat: p.water, tint: q.tints))
        }
        return out
    }

    /// A scene file's text.
    static func json(_ scene: PropScene) -> String {
        func n(_ d: Double) -> String { OBJWriter.fixed(Float(d), 4) }
        var lines: [String] = []
        for p in scene.pieces {
            var f = ["\"model\": \"\(p.model)\"", "\"at\": [\(n(p.at.x)), \(n(p.at.y))]"]
            if p.yaw != 0 { f.append("\"yaw\": \(n(p.yaw))") }
            if p.scale != 1 { f.append("\"scale\": \(n(p.scale))") }
            if p.lift != 0 { f.append("\"lift\": \(n(p.lift))") }
            if p.flat { f.append("\"flat\": true") }
            if !p.tint.isEmpty { f.append("\"tint\": { " + p.tint.sorted { $0.key < $1.key }.map { "\"\($0.key)\": \"\(OBJWriter.hex($0.value))\"" }.joined(separator: ", ") + " }") }
            lines.append("    { " + f.joined(separator: ", ") + " }")
        }
        return "{ \"pieces\": [\n" + lines.joined(separator: ",\n") + "\n] }\n"
    }

    /// The arms of the junctions' fingerposts, one model each: the arm and its tip, pointing down -z, its foot at 0.
    static func arms() -> [(name: String, model: OBJModel, materials: [String: ModelMaterials.Material])] {
        func c(_ hex: UInt32) -> V3 { Atmosphere.lin(hex) }
        let signs: [(String, UInt32, UInt32, Float, Float)] = [
            ("fingerpost-arm-mars", 0xE6E4DE, 0xE8A040, 1.1, 0.24), ("fingerpost-arm-alpine", 0xF4D03A, 0xF2F2EE, 0.95, 0.18),
            ("fingerpost-arm-forest", 0x8A6A48, 0xF4D03A, 1.0, 0.2), ("fingerpost-arm-desert", 0x2E6A4A, 0xF2F2EE, 1.3, 0.3),
            ("fingerpost-arm-coast", 0xF2F2EE, 0x2E6FB8, 1.0, 0.2), ("fingerpost-arm", 0xF2F2EE, 0x1E1E22, 1.0, 0.2),
        ]
        func model(_ m: MeshData, material: String) -> OBJModel {
            var mesh = OBJModel.Mesh(material: material)
            mesh.positions = m.positions
            mesh.colors = m.colors.map { simd_clamp(SIMD3($0.x, $0.y, $0.z), .zero, .one) }
            mesh.indices = m.indices
            return OBJModel(parts: [OBJModel.Part(name: nil, meshes: [mesh])])
        }
        var out: [(String, OBJModel, [String: ModelMaterials.Material])] = []
        for (name, arm, tip, length, deep) in signs {
            var m = MeshData()
            SceneBuilders.signArm(&m, .zero, yaw: 0, arm: c(arm), tip: c(tip), length: length, deep: deep)
            out.append((name, model(m, material: "plain"), [:]))
        }
        // The tumbleweed (it rolls: the map's life moves every copy): one rough ball half a metre round, its foot at 0.
        var weed = MeshData(), rng = SeededRNG(seed: 0x7E3B)
        weed.blob(V3(0, 0.425, 0), radius: V3(0.5, 0.45, 0.5), .one, rng: &rng, jitter: 0.34)
        out.append(("tumbleweed", model(weed, material: "paint"), ["tumbleweed/paint": ModelMaterials.Material(hex: "#a8905a")]))
        var neon = MeshData()
        SceneBuilders.neonArm(&neon, .zero, yaw: 0, .one)
        out.append(("fingerpost-arm-neon", model(neon, material: "paint"), ["fingerpost-arm-neon/paint": ModelMaterials.Material(glow: 1.7)]))
        return out
    }

    // MARK: The bake

    @Test(.enabled(if: bakeOut != nil)) func bakeTheScenes() throws {
        let root = URL(fileURLWithPath: bakeOut!, isDirectory: true)
        let w = try #require(Atlas.world("tour"))
        let book = try Self.book()
        let reps = Self.looks(w)
        let models = BaseFolder.models(in: root), scenes = root.appendingPathComponent("Maps/velora/scenes")
        // The base's models are in folders by kind (`ModelFolder`): the scenes' in scenes/, each file back where it was.
        let tree = ModelFolder(models)
        try FileManager.default.createDirectory(at: scenes, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: models.appendingPathComponent("scenes"), withIntermediateDirectories: true)
        var materials: [String: ModelMaterials.Material] = [:]
        var triangles = 0, bytes = 0, stands = 0, footings = 0, draped = 0, clamped = 0, pieces = 0
        for (name, kind, params) in Self.bakes(book) {
            let baked = Self.bake(name, params, look: Self.lookAt(w, reps, params.flavour))
            for note in baked.notes { print("[bake] " + note) }
            let header = ["Scene \(name) (\(kind)) (base:scene-\(name)): \(baked.model.triangles) triangles, \(baked.stands) standing parts.",
                          "Baked from Bikar's code by BikarTests/SceneBake.swift; its scene is Maps/velora/scenes/\(name).json."]
            let text = OBJWriter.write(baked.model, header: header)
            try text.write(to: tree.place("scene-\(name).obj", model: "scene-\(name)", kind: "scenes"), atomically: true, encoding: .utf8)
            try Self.json(PropScene(pieces: baked.pieces)).write(to: scenes.appendingPathComponent("\(name).json"), atomically: true, encoding: .utf8)
            materials.merge(baked.materials) { a, _ in a }
            triangles += baked.model.triangles
            bytes += text.utf8.count
            stands += baked.stands
            footings += baked.footings
            draped += baked.draped
            clamped += baked.clamped
            pieces += baked.pieces.count - 1
            print("[bake] \(name): \(baked.model.triangles) triangles, \(baked.stands) stands, \(baked.draped) draped, \(baked.pieces.count - 1) whole models")
        }
        for (name, model, mats) in Self.arms() {
            let url = tree.place(name + ".obj", model: name, kind: name == "tumbleweed" ? "trees-and-plants" : "street")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try OBJWriter.write(model, header: ["base:\(name), for the roadside scenes (RoadsideScenes): \(model.triangles) triangles.",
                                               "Baked from Bikar's code by BikarTests/SceneBake.swift."]).write(to: url, atomically: true, encoding: .utf8)
            materials.merge(mats) { a, _ in a }
        }
        // The base's materials.json, with what the scenes need added (glows, the houses' building materials).
        let matURL = BaseFolder.book("materials.json", in: root)
        var all = try ModelMaterials.read(Data(contentsOf: matURL))
        var added = 0
        for (k, m) in materials where all.materials[k] == nil { all.materials[k] = m; added += 1 }
        try all.encoded().write(to: matURL)
        print(String(format: "[bake] %d scenes, %d triangles, %.2f MB of OBJ, %d standing parts, %d footings, %d faces draped, %d colours clamped, %d whole models placed, %d materials added",
                     Self.bakes(book).count, triangles, Double(bytes) / 1_048_576, stands, footings, draped, clamped, pieces, added))
    }

    // MARK: The proofs

    static func readBaked(_ root: URL, _ name: String) throws -> ModelLibrary.Model {
        let mats = try ModelMaterials.read(Data(contentsOf: BaseFolder.book("materials.json", in: root)))
        let url = try #require(ModelFolder(BaseFolder.models(in: root)).files["scene-\(name).obj"], "scene-\(name): no file")
        return try #require(ModelLibrary.load(url, name: "scene-\(name)", materials: mats), "scene-\(name)")
    }

    /// A model's faces at `t` on `ground` (lit and glowing together), as corner triples.
    static func faces(_ model: ModelLibrary.Model, _ t: simd_float4x4, ground: @escaping (Float, Float) -> Float) -> [[V3]] {
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, t, ground: ground)
        return [sink.props, sink.glow, sink.animated].flatMap { Self.faces($0) }
    }

    static func faces(_ m: MeshData) -> [[V3]] {
        stride(from: 0, to: m.indices.count - 2, by: 3).map { t in (0..<3).map { m.positions[Int(m.indices[t + $0])] } }
    }

    /// For each face of `a`, how far its corners are from the nearest face of `b` with corners near them (any turn):
    /// the largest and the 99th percentile, and how many found none within `reach`.
    static func distance(_ a: [[V3]], _ b: [[V3]], reach: Float = 1.5) -> (max: Float, p99: Float, lost: Int) {
        var cells: [SIMD3<Int32>: [Int]] = [:]
        func cell(_ p: V3) -> SIMD3<Int32> { SIMD3(Int32((p.x / reach).rounded(.down)), Int32((p.y / reach).rounded(.down)), Int32((p.z / reach).rounded(.down))) }
        for (i, f) in b.enumerated() { cells[cell((f[0] + f[1] + f[2]) / 3), default: []].append(i) }
        var worst: [Float] = [], lost = 0
        matched = []
        for f in a {
            let c = cell((f[0] + f[1] + f[2]) / 3)
            var best = Float.infinity, bestJ = -1
            for dx: Int32 in -1...1 { for dy: Int32 in -1...1 { for dz: Int32 in -1...1 {
                for j in cells[c &+ SIMD3(dx, dy, dz)] ?? [] {
                    let g = b[j]
                    for r in 0..<3 {
                        var d: Float = 0
                        for k in 0..<3 { d = max(d, simd_distance(f[k], g[(k + r) % 3])) }
                        if d < best { best = d; bestJ = j }
                    }
                }
            } } }
            if best.isFinite { worst.append(best) } else { lost += 1 }
            matched.append(bestJ)
        }
        all = worst
        worst.sort()
        return (worst.last ?? 0, worst.isEmpty ? 0 : worst[min(worst.count - 1, Int(Float(worst.count) * 0.99))], lost)
    }

    /// Every face's distance from the last `distance` call (its order), and the face of `b` it matched, for the tallies.
    nonisolated(unsafe) static var all: [Float] = []
    nonisolated(unsafe) static var matched: [Int] = []

    /// A model's faces at `t` on `ground`, each tagged by how it stands: `origin`, `stand`, `footing`, `drape`.
    static func taggedFaces(_ model: ModelLibrary.Model, _ t: simd_float4x4, ground: @escaping (Float, Float) -> Float) -> (faces: [[V3]], tags: [String]) {
        var out: [[V3]] = [], tags: [String] = []
        for part in model.parts {
            let kind = part.name == nil ? "origin" : (part.stands ? "stand" : (part.footing ? "footing" : "part"))
            for piece in part.pieces {
                var one = part
                one.pieces = [piece]
                var sink = ModelLibrary.Sink()
                ModelLibrary.Model(name: model.name, parts: [one]).add(to: &sink, t, ground: ground)
                let f = [sink.props, sink.glow, sink.animated].flatMap { Self.faces($0) }
                out += f
                tags += Array(repeating: piece.look == .drape ? "drape" : kind, count: f.count)
            }
        }
        return (out, tags)
    }

    @Test(.enabled(if: bakeOut != nil && proofOn)) func proveTheScenes() throws {
        let root = URL(fileURLWithPath: bakeOut!, isDirectory: true)
        let book = try Self.book()
        let tour = try #require(Atlas.world("tour"))
        let reps = Self.looks(tour)
        let bakes = Self.bakes(book)
        let byName = Dictionary(uniqueKeysWithValues: bakes.map { ($0.scene, $0) })
        var models: [String: ModelLibrary.Model] = [:]
        var sceneFiles: [String: PropScene] = [:]
        for b in bakes {
            models[b.scene] = try Self.readBaked(root, b.scene)
            sceneFiles[b.scene] = try PropScene.read(Data(contentsOf: root.appendingPathComponent("Maps/velora/scenes/\(b.scene).json")))
        }

        // (a) Each model on flat ground against its builder there.
        var aBad = 0, aTris = 0
        for (name, _, params) in bakes {
            let level: Float = params.water ? -0.4 : 0
            let (flat, _) = Self.run(params, ground: { _, _ in level }, water: params.water ? 0 : nil,
                                     lake: params.water ? 0 : nil, look: Self.lookAt(tour, reps, params.flavour))
            let built = Self.faces(flat.props) + Self.faces(flat.glow)
            let file = Self.faces(models[name]!, matrix_identity_float4x4, ground: { _, _ in params.water ? -0.4 : 0 })
            let d = Self.distance(built, file, reach: 2)
            aTris += built.count
            // Their colours face for face, lit and glowing apart (a lit colour past white is held at white in the file).
            var sink = ModelLibrary.Sink()
            models[name]!.add(to: &sink, matrix_identity_float4x4, ground: { _, _ in 0 })
            func colours(_ m: MeshData, clamp: Bool) -> [SIMD3<Float>] {
                stride(from: 0, to: m.indices.count - 2, by: 3).map { t in
                    var c = SIMD3<Float>.zero
                    for j in 0..<3 { let v = m.colors[Int(m.indices[t + j])]; c += clamp ? simd_clamp(SIMD3(v.x, v.y, v.z), .zero, .one) : SIMD3(v.x, v.y, v.z) }
                    return c / 3
                }
            }
            let litSame = ModelParityTests.sameColours(colours(flat.props, clamp: true), colours(sink.props, clamp: false) + colours(sink.animated, clamp: false), glow: false)
            let glowSame = ModelParityTests.sameColours(colours(flat.glow, clamp: false), colours(sink.glow, clamp: false), glow: true)
            if built.count != file.count || d.max > 0.002 || d.lost > 0 || !litSame || !glowSame {
                aBad += 1
                print("[proof a] \(name): built \(built.count) faces, file \(file.count), worst \(d.max) m, lost \(d.lost), colours \(litSame ? "same" : "differ") lit, \(glowSame ? "same" : "differ") glowing")
            }
        }
        print("[proof a] \(bakes.count) models, \(aTris) faces: \(aBad) differ from their builders on flat ground")
        #expect(aBad == 0)

        // (b) and (c) on the maps.
        var cIn1 = 0, cIn5 = 0, cIn25 = 0
        var byTag: [String: (Int, Int, Float)] = [:]
        var worstSites: [(Float, String)] = []
        var cSites = 0, bSites = 0, bBad = 0, cWorst: Float = 0, cFaces = 0, cOver5 = 0, cOver25 = 0, cLost = 0, pWorst: Float = 0, dBad = 0
        var perKind: [String: Float] = [:]
        for id in ["tour", "lakeside", "corniche", "geant", "highway", "neon", "jezero", "islands", "eight", "bianca"] {
            let w = try #require(Atlas.world(id))
            let new = RoadsideScenes.plan(w).sites
            let content = try #require(RoadsideScenes.content(w))
            var tried: [String: Int] = [:]
            for site in new {
                guard let b = byName[site.scene], let model = models[site.scene] else { continue }
                let bp = b.params
                // (c) for every site; (b) for the first three of each kind on each map (face for face is slow).
                tried[site.kind, default: 0] += 1
                let sample = tried[site.kind]! <= 3
                // (b) On its real ground: the file placed there against its builder built there with the file's own
                // makings.
                let spec = content.book.scenes[site.kind]
                cSites += sample ? 1 : 0
                let y0 = RoadsideScenes.base(w, site, spec)
                // Both unturned: some of the builders' things keep the world's axes (a ring of posts, a dish's aim) where the
                // file turns everything with the scene, so the ground's part of the difference is measured with no turn.
                let yaw: Float = 0
                let t = simd_float4x4.place(V3(site.p.x, y0, site.p.y), yaw: yaw)
                let tagged: (faces: [[V3]], tags: [String]) = sample ? Self.taggedFaces(model, t, ground: { w.ground($0, $1).h }) : ([], [])
                let file = tagged.faces
                let params = bp
                let water: Float? = spec?.water == .sea ? (w.waterLevel ?? y0) : (bp.water ? y0 : w.waterLevel)
                let lake: Float? = spec?.water == .lake ? y0 : w.lakeLevels.first
                let look = Self.lookAt(tour, reps, bp.flavour)
                let (built, placed) = bp.water
                    ? Self.run(params, ground: { _, _ in y0 - 0.4 }, water: y0, lake: y0, look: look, origin: site.p, yaw: yaw)
                    : Self.run(params, ground: { w.ground($0, $1).h }, water: water, lake: lake, look: look, origin: site.p, yaw: yaw)
                let a = sample ? Self.faces(built.props) + Self.faces(built.glow) : []
                let d = Self.distance(a, file, reach: 2)
                cFaces += a.count
                for e in Self.all { if e <= 0.01 { cIn1 += 1 } else if e <= 0.05 { cIn5 += 1 } else if e <= 0.25 { cIn25 += 1 } }
                for (i, e) in Self.all.enumerated() where i < Self.matched.count && Self.matched[i] >= 0 {
                    let tag = tagged.tags[Self.matched[i]]
                    var b = byTag[tag] ?? (0, 0, 0)
                    b.0 += 1
                    if e > 0.25 { b.1 += 1 }
                    b.2 = max(b.2, e)
                    byTag[tag] = b
                }
                if sample, d.max > (worstSites.last?.0 ?? 0) || worstSites.count < 6, let i = Self.all.indices.max(by: { Self.all[$0] < Self.all[$1] }) {
                    let cs = cos(yaw), sn = sin(yaw)
                    func local(_ q: V3) -> String {
                        let x = q.x - site.p.x, z = q.z - site.p.y
                        return String(format: "(%.2f, %.2f, %.2f)", x * cs - z * sn, q.y - y0, x * sn + z * cs)
                    }
                    let tag = Self.matched[i] >= 0 ? tagged.tags[Self.matched[i]] : "none"
                    let line = "\(id) \(site.kind) [\(site.scene)] face " + a[i].map(local).joined(separator: " ") + " vs \(tag) " + (Self.matched[i] >= 0 ? file[Self.matched[i]].map(local).joined(separator: " ") : "")
                    worstSites.append((d.max, line))
                    worstSites.sort { $0.0 > $1.0 }
                    if worstSites.count > 6 { worstSites.removeLast() }
                }
                cLost += d.lost
                cWorst = max(cWorst, d.max)
                perKind[site.kind] = max(perKind[site.kind] ?? 0, d.max)
                // How many of its faces are more than 5 cm and 25 cm out.
                if d.max > 0.05 { cOver5 += 1 }
                if d.max > 0.25 { cOver25 += 1 }
                // Its whole models: where the scene file stands each against where the builder did.
                let scene = sceneFiles[site.scene]
                for (q, piece) in zip(placed, (scene?.pieces ?? []).dropFirst()) {
                    let cs = cos(yaw), sn = sin(yaw)
                    let lx = Float(piece.at.x), lz = Float(piece.at.y)
                    let at = site.p + SIMD2(lx * cs + lz * sn, lz * cs - lx * sn)
                    let y = (piece.flat ? y0 : w.ground(at.x, at.y).h) + Float(piece.lift)
                    pWorst = max(pWorst, simd_distance(V3(at.x, y, at.y), q.at))
                }
                // (c) The scene its country would have built: the site's own flavour, country and snow, at the file's
                // seed.
                var own = bp
                own.flavour = TerrainWorld.Flavour.allNamed[site.flavour] ?? .other
                own.biome = site.biome
                own.snowy = site.snowy
                let bed: Float = bp.water ? -0.4 : 0
                let g: (Float, Float) -> Float = { _, _ in bed }
                let (x, _) = Self.run(own, ground: g, water: bp.water ? 0 : nil, lake: bp.water ? 0 : nil, look: look)
                let (y, _) = Self.run(bp, ground: g, water: bp.water ? 0 : nil, lake: bp.water ? 0 : nil, look: look)
                if x.props.positions != y.props.positions || x.glow.positions != y.glow.positions || x.props.colors != y.props.colors {
                    dBad += 1
                    if dBad < 12 { print("[proof d] \(id): \(site.kind) (\(site.flavour), \(site.biome), snowy \(site.snowy)) drawn with \(site.scene)") }
                }
            }
        }
        print("[proof c] \(cSites) sites (the first three of each kind on each of the 10 maps)")
        print(String(format: "[proof c] %d faces on their real ground: worst %.3f m; sites with a face over 5 cm: %d, over 25 cm: %d; faces unmatched: %d; whole models within %.3f m",
                     cFaces, cWorst, cOver5, cOver25, cLost, pWorst))
        print(String(format: "[proof c] faces within 1 cm: %.2f%%, within 5 cm: %.2f%%, within 25 cm: %.2f%%", 100 * Double(cIn1) / Double(max(cFaces, 1)),
                     100 * Double(cIn1 + cIn5) / Double(max(cFaces, 1)), 100 * Double(cIn1 + cIn5 + cIn25) / Double(max(cFaces, 1))))
        print("[proof c] by how a face stands (faces, over 25 cm, worst m): " + byTag.sorted { $0.key < $1.key }.map { String(format: "%@ %d, %d, %.3f", $0.key, $0.value.0, $0.value.1, $0.value.2) }.joined(separator: "; "))
        for (_, line) in worstSites { print("[proof c] worst: " + line) }
        print("[proof c] worst by kind: " + perKind.sorted { $0.value > $1.value }.map { String(format: "%@ %.3f", $0.key, $0.value) }.joined(separator: ", "))
        print("[proof d] sites drawn with a scene their country wouldn't have built: \(dBad)")
        #expect(dBad == 0)
    }
}

extension TerrainWorld.Flavour {
    static let allNamed: [String: TerrainWorld.Flavour] = ["mediterranean": .mediterranean, "alpine": .alpine, "temperate": .temperate, "other": .other]
}
