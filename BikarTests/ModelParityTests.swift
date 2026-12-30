import Foundation
import ModelIO
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Every model that's a file matches what it was made from, read the way the app reads it (`ModelLibrary`: the app's
/// own copy of the file, through the bounded reader, with its folder's materials.json):
///
/// - the code-built ones (`ModelExportList`, each level) against the code that builds them;
/// - the Blender-made ones against the USDZ the app has shipped (`ModelAsset`).
///
/// Each must have the same triangles, the same extent to within a millimetre, the same colours face for face (lit
/// and glowing apart, every material at its colour: a tint at the colour the model was made with), and the same
/// moving parts by name. The files are written by `ModelExport` (BIKAR_RESOURCES).
@MainActor struct ModelParityTests {
    /// A face's colour, quantised: lit faces in 8-bit sRGB, glowing ones in twentieths (they go past 1, and their files hold them as an 8-bit colour times a strength).
    private static func key(_ c: SIMD3<Float>, glow: Bool) -> SIMD3<Int32> {
        if glow { return SIMD3(Int32((c.x * 20).rounded()), Int32((c.y * 20).rounded()), Int32((c.z * 20).rounded())) }
        let s = OBJWriter.srgb(c) * 255
        return SIMD3(Int32(s.x.rounded()), Int32(s.y.rounded()), Int32(s.z.rounded()))
    }

    /// Whether two lists of face colours are the same multiset, a step of quantisation either way allowed.
    static func sameColours(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>], glow: Bool) -> Bool {
        guard a.count == b.count else { return false }
        var left: [SIMD3<Int32>: Int] = [:]
        for c in a { left[key(c, glow: glow), default: 0] += 1 }
        var unmatched: [SIMD3<Int32>] = []
        for c in b {
            let k = key(c, glow: glow)
            if let n = left[k], n > 0 { left[k] = n - 1 } else { unmatched.append(k) }
        }
        outer: for k in unmatched {
            for dx: Int32 in -1...1 { for dy: Int32 in -1...1 { for dz: Int32 in -1...1 {
                let j = k &+ SIMD3(dx, dy, dz)
                if let n = left[j], n > 0 { left[j] = n - 1; continue outer }
            } } }
            return false
        }
        return true
    }

    /// The faces of a file's model, each in the colour it's drawn in (its vertex colours times its material's, a
    /// tint at the model's own), lit and glowing apart.
    /// The crowd's people are at their materials' colours alone: their files shade each corner too (Tools/models/people.py),
    /// which their USDZ, a colour a material, can't hold.
    static func faces(_ obj: OBJModel, _ mats: ModelMaterials, model: String) -> (lit: [SIMD3<Float>], glow: [SIMD3<Float>], missing: Set<String>) {
        var lit: [SIMD3<Float>] = [], glow: [SIMD3<Float>] = [], missing = Set<String>()
        let shaded = !USDZToOBJ.people.contains(model)
        for part in obj.parts {
            for m in part.meshes {
                let mat = m.material.isEmpty ? nil : mats.material(m.material, model: model)
                if !m.material.isEmpty && mat == nil { missing.insert(m.material) }
                let k = (mat?.glow ?? 0) > 0 ? mat!.glow : 1
                let colour = (mat?.color ?? .one) * k
                for t in stride(from: 0, to: m.indices.count, by: 3) {
                    var c = SIMD3<Float>.zero
                    for j in 0..<3 { c += m.colors.isEmpty || !shaded ? .one : m.colors[Int(m.indices[t + j])] }
                    let face = c / 3 * colour
                    if (mat?.glow ?? 0) > 0 { glow.append(face) } else { lit.append(face) }
                }
            }
        }
        return (lit, glow, missing)
    }

    private static func faces(_ m: MeshData) -> [SIMD3<Float>] {
        stride(from: 0, to: m.indices.count, by: 3).map { t in
            var c = SIMD3<Float>.zero
            for j in 0..<3 { let v = m.colors[Int(m.indices[t + j])]; c += SIMD3(v.x, v.y, v.z) }
            return c / 3
        }
    }

    /// The moving parts the code's model has: those its builders name, and the crowd figure's arms and flags (by the
    /// crowd shader's flags in their texture coordinates).
    static func parts(_ e: ExportMesh) -> [String] {
        var names = e.parts.map(\.name)
        var found = Set<String>()
        for m in [e.solid, e.glow] {
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let kind = Int((m.uvs[Int(m.indices[t])].y + 0.001).rounded(.down))
                if kind == 4 || kind == 5 { found.insert("flag") }
                if kind == 3 {
                    let x = (0..<3).reduce(Float(0)) { $0 + m.positions[Int(m.indices[t + $1])].x }
                    found.insert(x < 0 ? "arm-left" : "arm-right")
                }
            }
        }
        names += found
        return names.sorted()
    }

    /// What's wrong with a file against what it was made from (nothing: it matches).
    static func compare(_ obj: OBJModel, _ mats: ModelMaterials, model: String, triangles: Int, bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>),
                        lit: [SIMD3<Float>], glow: [SIMD3<Float>], parts: [String]) -> [String] {
        var problems: [String] = []
        if obj.triangles != triangles { problems.append("\(obj.triangles) triangles, not \(triangles)") }
        let b = obj.bounds
        let off = max(simd_reduce_max(abs(b.lo - bounds.lo)), simd_reduce_max(abs(b.hi - bounds.hi)))
        if off > 0.001 { problems.append(String(format: "its extent is %.4f m out", off)) }
        let f = faces(obj, mats, model: model)
        if !f.missing.isEmpty { problems.append("materials not in materials.json: \(f.missing.sorted())") }
        if !sameColours(f.lit, lit, glow: false) { problems.append("lit colours differ (\(f.lit.count) faces against \(lit.count))") }
        if !sameColours(f.glow, glow, glow: true) { problems.append("glowing colours differ (\(f.glow.count) faces against \(glow.count))") }
        let names = obj.parts.compactMap(\.name).sorted()
        if names != parts { problems.append("parts \(names), not \(parts)") }
        return problems
    }

    /// A mesh the world draws with its shaders' flags (`OBJExport.flagged`) against the same read from its file through
    /// `ModelLibrary`, face for face: the code's faces taken in the file's order (by material, each in the order met),
    /// and every corner's position, colour, flags (sway weight, leaf card) and normal the same to within what the
    /// file's decimals hold.
    static func sameWorldMesh(_ code: MeshData, _ file: MeshData) -> [String] {
        func group(_ uv: SIMD2<Float>) -> Int {
            let k = Int((uv.y + 0.001).rounded(.down))
            return k == 6 ? 2 : (k == 1 ? 1 : (k == 4 ? 3 : 0))
        }
        var seen: [Int] = [], byGroup: [Int: [Int]] = [:]
        for t in 0..<(code.indices.count / 3) {
            // A face with a corner that beats beats (OBJExport.flagged).
            let gs = (0..<3).map { group(code.uvs[Int(code.indices[3 * t + $0])]) }
            let g = gs.contains(3) ? 3 : gs[0]
            if byGroup[g] == nil { seen.append(g) }
            byGroup[g, default: []].append(t)
        }
        let faces = seen.flatMap { byGroup[$0] ?? [] }
        guard faces.count == file.indices.count / 3 else { return ["world mesh: \(file.indices.count / 3) triangles, not \(faces.count)"] }
        let normals = code.normals.count == code.positions.count
        guard normals == (file.normals.count == file.positions.count) else { return ["world mesh: normals \(normals ? "missing" : "there")"] }
        var p: Float = 0, c: Float = 0, a: Float = 0, uv: Float = 0, n: Float = 0, over: Float = 0
        for (k, t) in faces.enumerated() {
            for j in 0..<3 {
                let x = Int(code.indices[3 * t + j]), y = Int(file.indices[3 * k + j])
                p = max(p, simd_reduce_max(abs(code.positions[x] - file.positions[y])))
                // A file's lit colours stop at 1 (what's brighter says so with glow), so the code's are held at 1
                // too: a snowy rock's brightest face, the only one, is 4.6% over in its blue.
                let cx = code.colors[x], cy = file.colors[y]
                c = max(c, simd_reduce_max(abs(simd_clamp(SIMD3(cx.x, cx.y, cx.z), .zero, .one) - SIMD3(cy.x, cy.y, cy.z))))
                over = max(over, simd_reduce_max(SIMD3(cx.x, cx.y, cx.z)) - 1)
                a = max(a, abs(cx.w - cy.w))
                func still(_ u: SIMD2<Float>) -> SIMD2<Float> { u.y >= 4 && u.y < 4.0002 ? SIMD2(u.x, 0) : u }
                uv = max(uv, simd_reduce_max(abs(still(code.uvs[x]) - still(file.uvs[y]))))
                if normals { n = max(n, simd_reduce_max(abs(code.normals[x] - file.normals[y]))) }
            }
        }
        var out: [String] = []
        if p > 1.5e-4 { out.append(String(format: "world mesh: a corner %.5f m out", p)) }
        if c > 4e-4 || a > 1e-6 { out.append(String(format: "world mesh: a colour %.5f out (alpha %.3f)", c, a)) }
        if uv > 2e-4 { out.append(String(format: "world mesh: a flag %.5f out", uv)) }
        if n > 2e-4 { out.append(String(format: "world mesh: a normal %.5f out", n)) }
        if over > 0.001 { print(String(format: "[parity] a lit colour %.3f over 1 in the code, held at 1 in the file", over)) }
        return out
    }

    /// A landmark's kit (`ExportMesh.kit`) against its file as the world reads it (`ModelLibrary.Model.add`): its
    /// lit faces, windows, glows, halos, what moves in the wind, water and falling water, each mesh face for face
    /// (corners, colours, the shaders' flags and the texture coordinates), the parts where they stand. Lit colours
    /// over 1 are held at 1 in a file, so the code's are too.
    static func sameKit(_ e: ExportMesh, _ file: ModelLibrary.Model, at t: simd_float4x4 = matrix_identity_float4x4) -> [String] {
        guard let k = e.kit else { return ["no kit"] }
        var sink = ModelLibrary.Sink()
        file.add(to: &sink, t)
        var props = k.props, glow = k.glow
        for p in e.parts {
            let f = p.mesh.flattened
            props.append(f.solid, .place(p.pivot))
            glow.append(f.glow, .place(p.pivot))
        }
        func lit(_ m: MeshData) -> MeshData {
            var m = m
            var moved = MeshData()
            moved.append(m, t)
            m = moved
            m.colors = m.colors.map { SIMD4(simd_clamp(SIMD3($0.x, $0.y, $0.z), .zero, .one), $0.w) }
            return m
        }
        func placed(_ m: MeshData) -> MeshData {
            var moved = MeshData()
            moved.append(m, t)
            return moved
        }
        var out: [String] = []
        let pairs: [(String, MeshData, MeshData)] = [("lit", lit(props), sink.props), ("windows", lit(k.windows), sink.windows), ("glow", placed(glow), sink.glow),
                                                     ("halos", placed(k.halos), sink.halos), ("moving", lit(k.animated), sink.animated),
                                                     ("water", lit(k.water), sink.water), ("falls", lit(e.falls), sink.falls)]
        for (name, code, f) in pairs {
            if let problem = ModelSwitchTests.sameFaces(code, f) { out.append("\(name): \(problem)") }
        }
        return out
    }

    @Test func codeBuiltModelsMatchTheirFiles() throws {
        let t0 = Date()
        let atlas = Atlas()
        var checked = 0, worlds = 0, models = Set<String>(), failed: [String] = []
        try ModelExportList.build(atlas) { e in
            let place = ModelExportList.home(e)
            guard place.home != .generator else { return }
            models.insert(e.id)
            for (suffix, mesh) in ModelExportList.levels(e) {
                let level = try #require(ModelLibrary.Level(rawValue: ModelExportList.objLevel(suffix)))
                let ref = "\(place.home.library):\(e.id)"
                guard let url = ModelLibrary.url(ref, level) else { failed.append("\(ref)\(level.rawValue): no file"); continue }
                let obj = try OBJModel.read(try #require(ModelLibrary.data(url)), limits: level == .near ? .model : .far)
                // A landmark's kit: face for face in every mesh the world draws it with, read through the library.
                if mesh.kit != nil {
                    let file = try #require(ModelLibrary.model(ref, level), "\(ref)\(level.rawValue): doesn't read")
                    let problems = Self.sameKit(mesh, file)
                    checked += 1
                    worlds += 1
                    if !problems.isEmpty { failed.append("\(ref)\(level.rawValue): " + problems.joined(separator: "; ")) }
                    continue
                }
                // Tints at the colour the model was made with (its own, in materials.json).
                let flat = mesh.flattened
                // What beats in a flagged model (a gull's wing tips) is a material (`flutter`), not a part.
                var problems = Self.compare(obj, ModelLibrary.materials(place.home.library), model: e.id, triangles: mesh.triangles,
                                            bounds: mesh.bounds, lit: Self.faces(flat.solid), glow: Self.faces(flat.glow),
                                            parts: e.flags ? mesh.parts.map(\.name).sorted() : Self.parts(mesh))
                // What the world draws with its flags (the trees and plants): the very mesh, through the library.
                if e.flags {
                    let file = try #require(ModelLibrary.model(ref, level), "\(ref)\(level.rawValue): doesn't read")
                    problems += Self.sameWorldMesh(mesh.solid, file.merged)
                    worlds += 1
                }
                checked += 1
                if checked % 50 == 0 { print(String(format: "[parity] %d files checked, %.1f s", checked, Date().timeIntervalSince(t0))) }
                if !problems.isEmpty { failed.append("\(ref)\(level.rawValue): " + problems.joined(separator: "; ")) }
            }
        }
        for f in failed { print("[parity] \(f)") }
        print(String(format: "[parity] code-built: %d models, %d files (%d of them face for face with the world's flags): %d match, %d don't, in %.0f s",
                     models.count, checked, worlds, checked - failed.count, failed.count, Date().timeIntervalSince(t0)))
        // What's still drawn in code, each a file too: Harbour City's three blocks. The rest are drawn from their files (the
        // roadside's, the race's and London's street furniture; the church, windmill, beach huts, motel, turbine, pickups and
        // rowing boats adapted from open models, Tools/models/adapted.json): one leaving code takes this down, and nothing
        // else may.
        #expect(checked >= 3)
        // Those three have newer models in their files than the code that still draws them, until the city's kit draws them from
        // those: each is named here, so nothing else may stray from its code.
        let waiting: Set = ["velora:city-block", "velora:city-tower", "velora:harbour-block"]
        let strays = failed.filter { f in !waiting.contains { f.hasPrefix($0 + ":") } }
        #expect(strays.isEmpty, "\(strays.count) files don't match their code: \(strays.prefix(5))")
        withKnownIssue("their files are newer than the code that draws them", isIntermittent: true) {
            #expect(failed.count == strays.count, "\(failed.count - strays.count) are still drawn in code")
        }
    }

    @Test func blenderModelsMatchTheirFiles() throws {
        let folder = try #require(Bundle.main.resourceURL.map { BaseFolder.models(in: $0) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil },
                                 "no \(BaseFolder.models) folder in the app")
        // In the base's folders by kind (`ModelFolder`).
        let files = ModelFolder(folder).files
        let usdz = files.keys.filter { $0.hasSuffix(".usdz") }.sorted()
        var failed: [String] = []
        for name in usdz {
            let file = String(name.dropLast(5))
            let (model, level) = USDZToOBJ.split(file)
            let place = USDZToOBJ.home(file)
            let lod = try #require(ModelLibrary.Level(rawValue: level))
            guard let url = ModelLibrary.url("\(place.home.library):\(model)", lod) else { failed.append("\(file): no file"); continue }
            let obj = try OBJModel.read(try #require(ModelLibrary.data(url)))
            let source = files[name]!
            let back = try #require(ModelAsset.load(source, leavingOut: USDZToOBJ.spare))
            var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
            for p in back.props.positions + back.glow.positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            // The parts: a rider's meshes by name; a person's arms.
            var parts: [String] = []
            if model.hasPrefix("rider") {
                let asset = MDLAsset(url: source)
                parts = asset.childObjects(of: MDLMesh.self).compactMap { $0 as? MDLMesh }.filter { !USDZToOBJ.spare($0.name) }.map { USDZToOBJ.partName($0.name) }
            } else if USDZToOBJ.people.contains(model) {
                // The parts the crowd moves (Tools/models/people.py, CrowdRig); the far version's arms only.
                parts = level == ".far" ? ["arm-left", "arm-right"] : ["arm-left", "arm-right", "forearm-left", "forearm-right", "head"]
            }
            let problems = Self.compare(obj, ModelLibrary.materials(place.home.library), model: model,
                                        triangles: (back.props.indices.count + back.glow.indices.count) / 3, bounds: (lo, hi),
                                        lit: Self.faces(back.props), glow: Self.faces(back.glow), parts: parts.sorted())
            if !problems.isEmpty { failed.append("\(file): " + problems.joined(separator: "; ")) }
        }
        for f in failed { print("[parity] \(f)") }
        print("[parity] Blender-made: \(usdz.count) files: \(usdz.count - failed.count) match, \(failed.count) don't")
        // The riders (10), which the ride reads from their USDZ, and the crowd's people (9). The boats, the bus, the cab,
        // the car and the starship are OBJ files alone now (Tools/models/gen).
        #expect(usdz.count == 19)
        #expect(failed.isEmpty, "\(failed.count) files don't match their USDZ: \(failed.prefix(5))")
    }

    /// The models the crowd stands up, read through the library: in the bundle, posed, and with the tints the crowd
    /// sets (and nothing it sets missing from the files).
    @Test func theCrowdsModelsAreFiles() throws {
        for name in ["man", "woman", "child"] {
            for level in [ModelLibrary.Level.near, .mid] {
                let m = try #require(ModelLibrary.model("base:" + name, level), "\(name)\(level.rawValue)")
                #expect(m.part("arm-left") != nil && m.part("arm-right") != nil)
                #expect(Set(RouteDressing.outfitSlots.values).isSubset(of: m.tints), "\(name): \(m.tints)")
            }
        }
        let flag = try #require(ModelLibrary.model("base:crowd-flag"))
        #expect(flag.part("flag")?.pieces.first?.tint == "paint")
        #expect(ModelLibrary.model("base:dog") != nil)
        #expect(RouteDressing.crowdFlagPieces != nil)
    }

    /// A model as nodes: a child per part at its pivot, the geometry shared by every copy (one element a piece), and a
    /// tint's material made once per colour.
    @Test func nodesKeepPartsAndShareGeometry() throws {
        let plain = SCNMaterial()
        let red = SIMD3<Float>(1, 0, 0), blue = SIMD3<Float>(0, 0, 1)
        let a = try #require(ModelLibrary.node("base:man", tints: ["clothes": red]) { _ in plain })
        let b = try #require(ModelLibrary.node("base:man", tints: ["clothes": blue]) { _ in plain })
        let c = try #require(ModelLibrary.node("base:man", tints: ["clothes": red]) { _ in plain })
        let model = try #require(ModelLibrary.model("base:man"))
        for name in ["arm-left", "arm-right"] {
            let arm = try #require(a.childNode(withName: name, recursively: false))
            #expect(arm.simdPosition == model.part(name)?.pivot)
            #expect(arm.geometry?.elements.count == model.part(name)?.pieces.count)
        }
        let body = try #require(a.childNodes.first?.geometry), bodyB = try #require(b.childNodes.first?.geometry)
        let bodyC = try #require(c.childNodes.first?.geometry)
        // The same vertex buffers under every copy.
        #expect(body !== bodyB)
        #expect(body.sources.first?.data == bodyB.sources.first?.data)
        // The shirt in each copy's colour; copies in the same colour share the material.
        let shirt = try #require(model.parts.first?.pieces.firstIndex { $0.tint == "clothes" })
        #expect(body.materials[shirt] !== bodyB.materials[shirt])
        #expect(body.materials[shirt] === bodyC.materials[shirt])
        // An untinted piece keeps the world's material (the man is all tints: a spacesuit's plain trim).
        let suit = try #require(ModelLibrary.node("base:spectator-mars-1", tints: ["clothes": red]) { _ in plain })
        let suitModel = try #require(ModelLibrary.model("base:spectator-mars-1"))
        let trim = try #require(suitModel.parts.first?.pieces.firstIndex { $0.tint == nil })
        #expect(suit.childNodes.first?.geometry?.materials[trim] === plain)
    }
}
