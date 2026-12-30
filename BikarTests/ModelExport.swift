import Foundation
import SceneKit
import Testing
import UIKit
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Every model the game builds in code (the MeshData builders under Packages/BikarEngine/Sources/BikarEngine/Ride3D), each built on its own with fixed
/// parameters and written as a USDZ of its own for Bikar Models (Tools/ModelViewer), beside the authored ones. The
/// list of what's exported, and on which maps each appears, is ModelExportList.swift. Writes
/// Tools/ModelViewer/Generated/<file>.usdz (and <file>-far.usdz, <file>-distant.usdz where the game has lighter
/// versions) and Tools/ModelViewer/Generated/catalog.json, one entry per model. Only runs when asked, since it writes
/// into the repo:
///
///   TEST_RUNNER_BIKAR_MODELS="$PWD/Tools/ModelViewer/Generated" xcodebuild test -project Bikar.xcodeproj -scheme Bikar \
///     -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:BikarTests/ModelExport
///
/// Each file holds one UsdPreviewSurface material per flat colour (its diffuse colour linear, as `ModelAsset` reads it),
/// and the faces that glow at night in materials with that colour as their emission. Textures (window atlases, signs,
/// leaf cards) are left as their plain colours, and what's only light (halos, pools of lamplight, beams) is left out.
///
/// With `BIKAR_RESOURCES` (the repo's Content) it also writes every model that's a file (`ModelExportList.home`) as OBJ
/// into its folder: Base/models/ (the base, in its folders by kind: where the model was, or by its category if it's
/// new, `OBJFolders.kind`), Maps/london/models/ or Maps/velora/models/, as `<id>.obj` with
/// `<id>.far.obj` and `<id>.distant.obj` for the lighter versions (the USDZ's `-far` and `-distant`), each library's
/// materials in its materials.json; and the Blender-made models in Base/models/<kind>/*.usdz the same way, converted (their
/// `-mid` as `.mid.obj`). Either or both:
///
///   TEST_RUNNER_BIKAR_RESOURCES="$PWD/Content" xcodebuild test … -only-testing:BikarTests/ModelExport
private let modelsOut = ProcessInfo.processInfo.environment["BIKAR_MODELS"]
private let resourcesOut = ProcessInfo.processInfo.environment["BIKAR_RESOURCES"]

@MainActor struct ModelExport {
    @Test(.enabled(if: modelsOut != nil || resourcesOut != nil)) func exportEverything() throws {
        let out = modelsOut.map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let out { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        let objs = try resourcesOut.map { try OBJFolders(resources: URL(fileURLWithPath: $0, isDirectory: true)) }
        let t0 = Date()
        let srgb = try out.map { try Self.calibrate($0) } ?? true
        let atlas = Atlas()
        print(String(format: "[models] maps worked out in %.1f s", Date().timeIntervalSince(t0)))

        // Start clean: the files of models no longer in the list go.
        if let out {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? [] where name.hasSuffix(".usdz") {
                try? FileManager.default.removeItem(at: out.appendingPathComponent(name))
            }
        }
        var rows: [String] = []
        var seen = Set<String>()
        var bytes = 0
        let known = Set(atlas.all + ["*"])
        try ModelExportList.build(atlas) { e in
            #expect(!seen.contains(e.id), "\(e.id) twice")
            seen.insert(e.id)
            #expect(!e.id.hasPrefix("rider"), "\(e.id): ids starting with rider are the rider rigs'")
            #expect(e.id.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" }, "\(e.id): lower case, digits and hyphens only")
            #expect(e.maps.allSatisfy(known.contains), "\(e.id): \(e.maps) isn't every one a map")
            var lods: [String] = [], triangles: [Int] = []
            let place = ModelExportList.home(e)
            for (suffix, mesh) in ModelExportList.levels(e) {
                if let out {
                    let url = out.appendingPathComponent(e.file + suffix + ".usdz")
                    try USDZWriter.write(mesh, to: url, srgb: srgb)
                    bytes += ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
                    // Read back the way the app and the viewer read the authored models: every face there.
                    let back = try #require(ModelAsset.load(url), "\(e.id)\(suffix): unreadable")
                    let read = (back.props.indices.count + back.glow.indices.count) / 3
                    #expect(read == mesh.triangles, "\(e.id)\(suffix): wrote \(mesh.triangles) triangles, read \(read)")
                }
                if let objs, place.home != .generator {
                    let lod = suffix.isEmpty ? e.tints : [:]
                    let r = e.flags ? OBJExport.flagged(mesh.solid, id: e.id)
                        : mesh.kit.map { OBJExport.kit($0, falls: mesh.falls, parts: mesh.parts) }
                        ?? OBJExport.convert(mesh, id: e.id, tints: lod, palette: e.palette)
                    let file = e.id + ModelExportList.objLevel(suffix) + ".obj"
                    try objs.write(place.home, file: file, model: r.model, header: [
                        "\(e.name) (\(place.home.library):\(e.id)\(ModelExportList.objLevel(suffix))): \(r.model.triangles) triangles.",
                        "Exported from Bikar's code by BikarTests/ModelExport.swift; its materials are in the folder's materials.json.",
                    ], precision: .decimals(4), kind: OBJFolders.kind(e.category))
                    objs.add(place.home, model: e.id, materials: r.materials)
                    for note in r.notes { print("[obj] \(e.id)\(suffix): \(note)") }
                }
                lods.append(suffix)
                triangles.append(mesh.triangles)
            }
            #expect(!lods.isEmpty && lods[0] == "", "\(e.id): no model")
            guard !lods.isEmpty, lods[0] == "" else { return }
            rows.append(Self.row(e, lods: lods, triangles: triangles))
            let size = e.near.bounds.hi - e.near.bounds.lo
            print(String(format: "[models] %@ %@: %@ triangles, %.1f × %.1f × %.1f m; %@", e.category.rawValue, e.id,
                         triangles.map(String.init).joined(separator: " / "), size.x, size.y, size.z, e.maps.joined(separator: " ")))
            // A line of the models' inventory.
            print("[inventory]\t\(e.id)\t\(e.name)\t\(e.category.rawValue)\t\(e.maps.joined(separator: " "))\t\(place.home.rawValue)\t\(place.reason)\t\(place.places ?? "")\t\(triangles.map(String.init).joined(separator: "/"))")
        }
        if let out {
            let json = "[\n" + rows.joined(separator: ",\n") + "\n]\n"
            try json.write(to: out.appendingPathComponent("catalog.json"), atomically: true, encoding: .utf8)
        }
        if let objs {
            // The Blender-made models, converted from the files the app ships (in Models' folders by kind; the OBJ of
            // a base model goes in its USDZ's folder).
            let usdz = ModelFolder(BaseFolder.models(in: objs.resources)).files.filter { $0.key.hasSuffix(".usdz") }
            for (name, source) in usdz.sorted(by: { $0.key < $1.key }) {
                let file = String(name.dropLast(5))
                let (model, level) = USDZToOBJ.split(file)
                // The crowd's people write their OBJ themselves (Tools/models/people.py: with their normals, the face's
                // texture coordinates and the parts the crowd moves, which a conversion would lose).
                if USDZToOBJ.people.contains(model) { continue }
                let place = USDZToOBJ.home(file)
                let r = try #require(USDZToOBJ.convert(source, id: file), "\(name): unreadable")
                try objs.write(place.home, file: model + level + ".obj", model: r.model, header: [
                    "\(model)\(level) (\(place.home.library):\(model)\(level)): \(r.model.triangles) triangles.",
                    "Converted from \(name) (made in Blender by Tools/models) by BikarTests/ModelExport.swift; its materials are in the folder's materials.json.",
                ], precision: .exact, kind: source.deletingLastPathComponent().lastPathComponent)
                objs.add(place.home, model: model, materials: r.materials)
                print("[inventory-blender]\t\(name)\t\(model)\(level)\t\(place.home.rawValue)\t\(place.reason)\t\(r.model.triangles)\t\(r.model.parts.compactMap(\.name).joined(separator: " "))")
            }
            try objs.finish()
            let total = objs.written.reduce(0) { $0 + $1.bytes }
            for home in ModelHome.allCases where home != .generator {
                let w = objs.written.filter { $0.home == home }
                print(String(format: "[obj] %@: %d files, %.2f MB, %d triangles", home.rawValue, w.count, Double(w.reduce(0) { $0 + $1.bytes }) / 1e6, w.reduce(0) { $0 + $1.triangles }))
            }
            print(String(format: "[obj] %d files, %.2f MB of OBJ", objs.written.count, Double(total) / 1e6))
        }
        print(String(format: "[models] %d models, %.1f MB, in %.1f s", rows.count, Double(bytes) / 1e6, Date().timeIntervalSince(t0)))
    }

    /// One catalog entry, its keys in the agreed order.
    static func row(_ e: ModelExportList.Entry, lods: [String], triangles: [Int]) -> String {
        func q(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let maps = e.maps.map(q).joined(separator: ", ")
        return """
          { "id": \(q(e.id)), "name": \(q(e.name)), "category": \(q(e.category.rawValue)), "maps": [\(maps)], \
        "file": \(q(e.file)), "lods": [\(lods.map(q).joined(separator: ", "))], "source": "generated", \
        "triangles": [\(triangles.map(String.init).joined(separator: ", "))] }
        """
    }

    /// Works out how a colour has to be handed to SceneKit for the file to hold it linear, as `ModelAsset` reads it:
    /// writes one triangle each way and reads it back. True: hand it sRGB-encoded.
    static func calibrate(_ folder: URL) throws -> Bool {
        let want = SIMD3<Float>(0.2, 0.5, 0.8)
        var m = MeshData()
        m.tri(m.vertex(.zero, want), m.vertex(SIMD3(1, 0, 0), want), m.vertex(SIMD3(0, 1, 0), want))
        let url = folder.appendingPathComponent("calibrate.usdz")
        defer { try? FileManager.default.removeItem(at: url) }
        for srgb in [true, false] {
            try USDZWriter.write(ExportMesh(solid: m), to: url, srgb: srgb)
            guard let back = ModelAsset.load(url), let c = back.props.colors.first else { continue }
            let got = SIMD3(c.x, c.y, c.z)
            print("[models] colours handed over \(srgb ? "sRGB" : "linear") read back \(got)")
            if simd_distance(got, want) < 0.01 {
                // And what glows reads back as glowing, in its colour.
                try USDZWriter.write(ExportMesh(solid: MeshData(), glow: m), to: url, srgb: srgb)
                let lit = ModelAsset.load(url)
                let c = lit?.glow.colors.first.map { SIMD3($0.x, $0.y, $0.z) }
                print("[models] glow read back \(lit?.glow.indices.count ?? -1) indices lit, colour \(c.map { "\($0)" } ?? "none")")
                #expect(lit?.glow.indices.count == 3, "a glowing face doesn't read back as glowing")
                return srgb
            }
        }
        Issue.record("neither way of handing SceneKit a colour reads back as written")
        return true
    }
}

// MARK: - What a model is made of

/// A part of a model the game moves (a windmill's sails, a turbine's rotor): its faces in its own frame, turning about
/// its origin, which sits at `pivot` in the model (an OBJ's `o name` and `# pivot`).
struct ExportPart {
    var name: String
    var pivot: SIMD3<Float>
    var mesh: ExportMesh
}

/// A model's faces as they're written: what the sun lights, and what glows by itself, and the parts the game moves.
struct ExportMesh {
    var solid = MeshData()
    var glow = MeshData()
    var parts: [ExportPart] = []
    /// A landmark's kit as the world draws it (windows, halos, flags, water apart), for its OBJ (`OBJExport.kit`);
    /// `solid` and `glow` hold it flattened for the USDZ. Falling water beside it.
    var kit: Landmarks.Kit?
    var falls = MeshData()
    /// Light itself (a lighthouse's beam), in a part (`OBJExport.kit`).
    var light = MeshData()

    var triangles: Int { (solid.indices.count + glow.indices.count) / 3 + parts.reduce(0) { $0 + $1.mesh.triangles } }
    var isEmpty: Bool { solid.isEmpty && glow.isEmpty && parts.allSatisfy { $0.mesh.isEmpty } }

    /// Everything in the model's frame, the parts where they stand.
    var flattened: ExportMesh {
        var out = ExportMesh(solid: solid, glow: glow)
        for p in parts {
            let f = p.mesh.flattened
            out.solid.append(f.solid, .place(p.pivot))
            out.glow.append(f.glow, .place(p.pivot))
        }
        return out
    }

    init() {}
    init(solid: MeshData, glow: MeshData = MeshData()) { self.solid = solid; self.glow = glow }
    init(_ k: Landmarks.Kit, _ t: simd_float4x4 = matrix_identity_float4x4) {
        add(k, t)
        var whole = Landmarks.Kit()
        whole.append(k, t)
        kit = whole
    }
    init(_ ch: RouteDressing.Chunk, _ t: simd_float4x4 = matrix_identity_float4x4) { add(ch, t) }
    init(_ m: (props: MeshData, glow: MeshData), _ t: simd_float4x4 = matrix_identity_float4x4) {
        solid.append(m.props, t)
        glow.append(m.glow, t)
    }

    /// The colour still water is drawn in (its own material in the game).
    static let water = Atmosphere.lin(0x3C6E86)

    /// A landmark's kit: props, windows (in their tint), what sways and the water all lit; the glow glowing. The halos
    /// are camera-facing sprites of light, left out.
    mutating func add(_ k: Landmarks.Kit, _ t: simd_float4x4 = matrix_identity_float4x4) {
        for m in [k.props, k.windows, k.animated, k.paint] { solid.append(m, t) }
        solid.append(Self.painted(k.water, Self.water), t)
        glow.append(k.glow, t)
    }

    /// A road chunk's meshes: the solid ones lit (the road's paint with them), glow, neon and glowing paint glowing, the
    /// banners as plain panels in their colours. Halos and pools of lamplight are only light, and left out.
    mutating func add(_ ch: RouteDressing.Chunk, _ t: simd_float4x4 = matrix_identity_float4x4) {
        for m in [ch.road, ch.props, ch.animated, ch.windows, ch.boards, ch.paint] { solid.append(m, t) }
        for m in [ch.glow, ch.neon, ch.paintGlow] { glow.append(m, t) }
        for b in ch.banners {
            let (colour, lit) = Self.colour(of: b.art)
            var m = MeshData()
            let right = SIMD3<Float>(cos(b.yaw), 0, -sin(b.yaw)) * (b.width / 2), up = SIMD3<Float>(0, b.height / 2, 0)
            let p = b.position
            m.panel(p - right - up, p + right - up, p - right + up, p + right + up, colour)
            if lit { glow.append(m, t) } else { solid.append(m, t) }
        }
    }

    mutating func add(_ e: ExportMesh, _ t: simd_float4x4 = matrix_identity_float4x4) {
        solid.append(e.solid, t)
        glow.append(e.glow, t)
        light.append(e.light, t)
        // A part keeps its own frame: turned with the model, its pivot moved.
        var turn = t
        turn.columns.3 = SIMD4(0, 0, 0, 1)
        for p in e.parts {
            let at = t * SIMD4(p.pivot, 1)
            parts.append(ExportPart(name: p.name, pivot: SIMD3(at.x, at.y, at.z), mesh: p.mesh.moved(turn)))
        }
    }

    /// Adds `mesh` (in the model's frame) as a part turning about `pivot`.
    mutating func addPart(_ name: String, pivot: SIMD3<Float>, _ mesh: ExportMesh) {
        parts.append(ExportPart(name: name, pivot: pivot, mesh: mesh.moved(.place(-pivot))))
    }

    func moved(_ t: simd_float4x4) -> ExportMesh {
        var out = ExportMesh()
        out.add(self, t)
        return out
    }

    var bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        let f = parts.isEmpty ? self : flattened
        for p in f.solid.positions + f.glow.positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return lo.x > hi.x ? (.zero, .zero) : (lo, hi)
    }

    /// For what's built in place in the world: its footprint's middle moved to the origin, and its lowest point (or,
    /// with `floor`, that height) to y = 0.
    func centred(floor: Float? = nil) -> ExportMesh {
        let (lo, hi) = bounds
        let c = (lo + hi) / 2
        return moved(.place(SIMD3(-c.x, -(floor ?? lo.y), -c.z)))
    }

    /// A mesh in one colour.
    static func painted(_ m: MeshData, _ c: SIMD3<Float>) -> MeshData {
        var m = m
        m.colors = m.colors.map { SIMD4(c, $0.w) }
        return m
    }

    /// A banner's colour as a plain panel, and whether it glows (the neon ones).
    static func colour(of art: RouteDressing.Art) -> (SIMD3<Float>, Bool) {
        switch art {
        case let .neon(_, _, hex, _): (Atmosphere.lin(hex), true)
        case let .words(_, _, hex, _, _): (Atmosphere.lin(hex), false)
        case let .flat(_, _, fill, _): (Atmosphere.lin(fill), false)
        case .fork: (Atmosphere.lin(0x0D5C3A), false)
        case .sign: (Atmosphere.lin(0xDC241F), false)
        case .bend: (Atmosphere.lin(0xF4F1E8), false)
        }
    }
}

// MARK: - Writing a USDZ

enum USDZWriter {
    /// Writes the model: one mesh for what's lit and one for what glows, each face flat (its own corners and normal),
    /// one material per colour. Near-identical shades share a material (colours rounded to 64 levels a channel in sRGB,
    /// fewer if a model would still have more than 96 colours), in their mean colour.
    static func write(_ m: ExportMesh, to url: URL, srgb: Bool) throws {
        let scene = SCNScene()
        let m = m.flattened
        for (mesh, glow) in [(m.solid, false), (m.glow, true)] {
            guard let g = geometry(mesh, glow: glow, srgb: srgb) else { continue }
            let node = SCNNode(geometry: g)
            node.name = glow ? "glow" : "model"
            scene.rootNode.addChildNode(node)
        }
        try? FileManager.default.removeItem(at: url)
        guard scene.write(to: url, options: nil, delegate: nil, progressHandler: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
    }

    private static func encode(_ x: Float) -> Float {
        let v = min(max(x, 0), 1)
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    private static func key(_ c: SIMD3<Float>, levels: Float) -> UInt32 {
        let q = SIMD3(encode(c.x), encode(c.y), encode(c.z)) * (levels - 1)
        let r = SIMD3<UInt32>(UInt32(q.x.rounded()), UInt32(q.y.rounded()), UInt32(q.z.rounded()))
        return r.x << 16 | r.y << 8 | r.z
    }

    static func geometry(_ mesh: MeshData, glow: Bool, srgb: Bool) -> SCNGeometry? {
        let faces = mesh.indices.count / 3
        guard faces > 0 else { return nil }
        // Each face's colour: the mean of its corners' (a few shapes blend top and bottom colours up a side).
        var colour = [SIMD3<Float>](repeating: .zero, count: faces)
        for f in 0..<faces {
            var c = SIMD3<Float>.zero
            for k in 0..<3 {
                let v = mesh.colors[Int(mesh.indices[3 * f + k])]
                c += SIMD3(v.x, v.y, v.z)
            }
            colour[f] = c / 3
        }
        var groups: [UInt32: [Int]] = [:]
        for levels: Float in [64, 32, 16, 8] {
            groups = [:]
            for f in 0..<faces { groups[key(colour[f], levels: levels), default: []].append(f) }
            if groups.count <= 96 { break }
        }
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        positions.reserveCapacity(faces * 3)
        normals.reserveCapacity(faces * 3)
        var elements: [SCNGeometryElement] = [], materials: [SCNMaterial] = []
        for (_, list) in groups.sorted(by: { $0.key < $1.key }) {
            var indices: [UInt32] = []
            indices.reserveCapacity(list.count * 3)
            var sum = SIMD3<Float>.zero
            for f in list {
                let a = mesh.positions[Int(mesh.indices[3 * f])], b = mesh.positions[Int(mesh.indices[3 * f + 1])]
                let c = mesh.positions[Int(mesh.indices[3 * f + 2])]
                var n = simd_cross(b - a, c - a)
                let l = simd_length(n)
                n = l > 1e-12 ? n / l : SIMD3(0, 1, 0)
                let base = UInt32(positions.count)
                positions += [a, b, c]
                normals += [n, n, n]
                indices += [base, base + 1, base + 2]
                sum += colour[f]
            }
            elements.append(SCNGeometryElement(indices: indices, primitiveType: .triangles))
            materials.append(material(sum / Float(list.count), glow: glow, srgb: srgb))
        }
        let v = positions.withUnsafeBufferPointer { Data(buffer: $0) }
        let n = normals.withUnsafeBufferPointer { Data(buffer: $0) }
        let stride = MemoryLayout<SIMD3<Float>>.stride
        let sources = [
            SCNGeometrySource(data: v, semantic: .vertex, vectorCount: positions.count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride),
            SCNGeometrySource(data: n, semantic: .normal, vectorCount: normals.count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride),
        ]
        let g = SCNGeometry(sources: sources, elements: elements)
        g.materials = materials
        return g
    }

    private static func material(_ c: SIMD3<Float>, glow: Bool, srgb: Bool) -> SCNMaterial {
        let lin = simd_min(simd_max(c, .zero), .one)
        let e = srgb ? SIMD3(encode(lin.x), encode(lin.y), encode(lin.z)) : lin
        let colour = UIColor(red: CGFloat(e.x), green: CGFloat(e.y), blue: CGFloat(e.z), alpha: 1)
        let m = SCNMaterial()
        let hex = String(format: "%02x%02x%02x", Int(encode(lin.x) * 255 + 0.5), Int(encode(lin.y) * 255 + 0.5), Int(encode(lin.z) * 255 + 0.5))
        m.name = (glow ? "glow_" : "c_") + hex
        m.lightingModel = .physicallyBased
        m.diffuse.contents = colour
        m.metalness.contents = 0.0
        m.roughness.contents = 0.9
        if glow { m.emission.contents = colour }
        m.isDoubleSided = true
        return m
    }
}

// MARK: - Where each model appears

/// Which maps each kind of thing appears on, worked out from the maps themselves: the countries (biomes) each Velora
/// route's ridden roads pass through, the villages they run through, the landmarks within sight (1.3 km, as
/// `VeloraLandmarkTests` counts it), the roadside scenes along them, and the river and lake crossings of London's.
@MainActor final class Atlas {
    let all = MapLibrary.all.map(\.id)
    let london = MapLibrary.all.filter { $0.dataFile == "london" }.map(\.id)
    let velora = MapLibrary.all.filter(\.isVelora).map(\.id)
    private(set) var biomes: [String: Set<Biome>] = [:]
    private(set) var villages: [String: Set<String>] = [:]
    /// The regions (`VeloraWorld.regions`, the nearest by its reach) each route's ridden roads run through.
    private(set) var regions: [String: Set<String>] = [:]
    private(set) var sights: [String: Set<String>] = [:]
    private(set) var scenes: [String: Set<String>] = [:]
    private(set) var overpasses: Set<String> = []
    private(set) var bridges: [String: Set<String>] = [:]

    init() {
        for id in velora {
            guard let w = Self.world(id), let v = w.velora else { continue }
            var b = Set<Biome>(), names = Set<String>(), seen = Set<String>()
            var points: [SIMD2<Float>] = []
            for road in RouteDressing.roads(w) where road.id < 1000 {
                var s = 0.0
                while s < road.line.length {
                    b.insert(w.dominant(w.biomeWeights(line: road.id, s: s)))
                    points.append(road.line.position(s))
                    s += 40
                }
            }
            func near(_ q: SIMD2<Float>, _ r: Float) -> Bool { points.contains { simd_distance_squared($0, q) < r * r } }
            for village in v.villages where near(village.centre, village.radius) { names.insert(village.name) }
            var through = Set<String>()
            for q in points {
                if let r = v.regions.min(by: { simd_distance(q, $0.centre) / $0.radius < simd_distance(q, $1.centre) / $1.radius }) { through.insert(r.name) }
            }
            regions[id] = through
            for p in SetPieces.plan(w).pieces where near(SIMD2(p.origin.x, p.origin.z), 1300) { seen.insert(p.name) }
            biomes[id] = b
            villages[id] = names
            sights[id] = seen
            if w.route.crossings.contains(where: \.isBridge) { overpasses.insert(id) }
            // Its bridges between the islands, by name.
            for road in RouteDressing.roads(w) where road.id < 1000 {
                var s = 0.0
                while s < road.line.length {
                    if let bf = v.bridgeFrame(road.line.position(s)) { bridges[bf.name, default: []].insert(id) }
                    s += 10
                }
            }
            // The scenes along its ridden roads; each kind built the first time it's met (wherever it stands).
            var kinds = Set<String>()
            for site in RoadsideScenes.plan(w).sites where site.road < 1000 { kinds.insert(site.kind) }
            scenes[id] = kinds
        }
        // London's bridges are baked where they stand (BridgeBake), placed by its landmark book: not exported here.
    }

    /// The Velora routes whose ridden roads pass through any of these countries.
    func routes(_ countries: Set<Biome>) -> [String] { velora.filter { !(biomes[$0] ?? []).isDisjoint(with: countries) } }
    /// The routes through any of these villages.
    func routes(villages names: Set<String>) -> [String] { velora.filter { !(villages[$0] ?? []).isDisjoint(with: names) } }
    /// The routes through any of these regions that pass through any of these countries.
    func routes(regions names: Set<String>, countries: Set<Biome>) -> [String] {
        velora.filter { !(regions[$0] ?? []).isDisjoint(with: names) && !(biomes[$0] ?? []).isDisjoint(with: countries) }
    }
    /// The routes within sight of this Velora landmark.
    func routes(sight: String) -> [String] { velora.filter { sights[$0]?.contains(sight) ?? false } }
    /// The routes with this kind of scene by them.
    func routes(scene: String) -> [String] { velora.filter { scenes[$0]?.contains(scene) ?? false } }
    /// The routes over this island bridge.
    func routes(bridge: String) -> [String] { velora.filter { bridges[bridge]?.contains($0) ?? false } }

    /// The worlds the list builds in again and again (the island's whole tour, London), kept.
    private static var kept: [String: WorldModel] = [:]

    static func world(_ id: String, seed: UInt64 = 5) -> WorldModel? {
        if let w = kept[id] { return w }
        guard let d = MapLibrary.find(id) else { return nil }
        let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: seed, mapID: d.id), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        if ["tour", "london"].contains(id) { kept[id] = w }
        return w
    }
}

// MARK: - Building things on their own

/// A level patch of ground in a world, well clear of every road, and a straight road laid across it, for the builders
/// that stand things on the ground or along a road: what they build comes back in its own frame.
@MainActor struct Bench {
    let w: WorldModel
    /// The middle of the patch, on the ground.
    let o: SIMD3<Float>

    init(_ w: WorldModel) {
        self.w = w
        var best = SIMD3<Float>.zero, bestScore = Float.infinity
        let wl = w.waterLevel ?? -1000
        var s = 300.0
        while s < w.route.main.length {
            let f = w.route.main.position(s), d = w.route.main.direction(s)
            for off: Float in [-260, -180, 180, 260] {
                let p = f + SIMD2(-d.y, d.x) * off
                let h = w.ground(p.x, p.y).h
                // Out in the country: what's built along a road stops where a town starts.
                guard h > wl + 4, w.index.nearest(p, within: 120) == nil, w.dominant(w.ground(p.x, p.y).weights) != .city || w.city != nil else { continue }
                if let v = w.velora, v.village(at: p) != nil || v.lake.contains(p) || v.shoreDistance(p, limit: 80) < 70 { continue }
                var rough: Float = 0
                for k in 0..<12 {
                    let a = Float(k) / 12 * 2 * .pi
                    for r: Float in [12, 30, 55] { rough = max(rough, abs(w.ground(p.x + cos(a) * r, p.y + sin(a) * r).h - h)) }
                }
                if rough < bestScore { bestScore = rough; best = SIMD3(p.x, h, p.y) }
            }
            s += 97
        }
        o = best
        print(String(format: "[models] bench in %@ at (%.0f, %.1f, %.0f), the ground within 55 m within %.2f m", w.course.request.design.id, o.x, o.y, o.z, bestScore))
    }

    /// The frame of a road through the patch's middle running towards -z: its right towards +x.
    var frame: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>) { (o, SIMD2(0, -1), SIMD2(1, 0)) }

    /// A straight level road through the middle, running towards -z; `s` (half its length) is the middle.
    var road: RouteDressing.Road {
        let n = 161
        let xz = (0..<n).map { i in SIMD2(o.x, o.z + 400 - Float(i) * Float(RoutePolyline.step)) }
        let line = RoutePolyline(xz: xz, h: Array(repeating: o.y, count: n), length: Double(n - 1) * RoutePolyline.step)
        return RouteDressing.Road(id: -1, line: line, course: w.course, offset: 0, fork: nil, site: nil)
    }
    let s = 400.0

    /// Builds into a chunk; the result in the patch's frame (its middle at the origin, the road along z). With
    /// `spinners`, what turns on it (`ModelExportList.rotors`) comes as parts.
    func chunk(spinners: Bool = false, _ build: (inout RouteDressing.Chunk) -> Void) -> ExportMesh {
        var ch = RouteDressing.Chunk()
        build(&ch)
        var m = ExportMesh(ch)
        if spinners { m.parts += ModelExportList.rotors(ch) }
        return m.moved(.place(-o))
    }

    /// Something built beside the road on its left: turned so the side that faces the road faces -z, and centred on
    /// its own footprint, at the road's level.
    func roadside(spinners: Bool = false, _ build: (inout RouteDressing.Chunk) -> Void) -> ExportMesh {
        let m = chunk(spinners: spinners, build).moved(.place(.zero, yaw: .pi / 2))
        let (lo, hi) = m.bounds
        return m.moved(.place(SIMD3(-(lo.x + hi.x) / 2, 0, -(lo.z + hi.z) / 2)))
    }

    /// Something built across the road (an arch, a gate): the road along z through the origin.
    func overRoad(_ build: (inout RouteDressing.Chunk) -> Void) -> ExportMesh { chunk(build) }

    /// A thing built standing on `o` facing `yaw` 0 (its front towards -z), brought back to the origin.
    func standing(_ build: (inout RouteDressing.Chunk, SIMD3<Float>) -> Void) -> ExportMesh {
        chunk { build(&$0, o) }
    }
}
