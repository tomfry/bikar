import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarEngine

/// What Street View draws over the world: boxes round the selected placement's copies, and a ghost of a model being
/// placed or moved, drawn in the world's own materials.
@MainActor enum StreetMarks {
    /// Bikar's yellow.
    static let selection = UIColor(red: 1, green: 0.85, blue: 0.16, alpha: 1)

    /// Line boxes (each a frame into the world and its extent in that frame), seen through whatever's in front.
    static func boxes(_ boxes: [(simd_float4x4, SIMD3<Float>, SIMD3<Float>)], colour: UIColor) -> SCNNode? {
        guard !boxes.isEmpty else { return nil }
        var verts: [SCNVector3] = []
        var idx: [UInt32] = []
        let edges: [(UInt32, UInt32)] = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4), (0, 4), (1, 5), (2, 6), (3, 7)]
        for (t, lo, hi) in boxes {
            let base = UInt32(verts.count)
            for c in StreetGeometry.corners(lo: lo, hi: hi) {
                let w = t * SIMD4(c, 1)
                verts.append(SCNVector3(w.x, w.y, w.z))
            }
            for (a, b) in edges { idx += [base + a, base + b] }
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .line)])
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = colour
        m.emission.contents = colour
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.renderingOrder = 1000
        n.castsShadow = false
        return n
    }

    /// A model (or a scene's models) as the world draws it, at its own origin, a little see-through.
    static func ghost(_ thing: StreetThing, stage: StreetStage) -> SCNNode? {
        var sink = ModelLibrary.Sink()
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        func put(_ name: String, _ t: simd_float4x4) {
            guard let m = ModelLibrary.model(stage.ref(name)) else { return }
            m.add(to: &sink, t)
            let b = StreetGeometry.worldBox(lo: m.bounds.lo, hi: m.bounds.hi, t)
            lo = simd_min(lo, b.lo)
            hi = simd_max(hi, b.hi)
        }
        switch thing {
        case .model(let name):
            put(name, matrix_identity_float4x4)
        case .scene(let name):
            guard let d = stage.files["scenes/\(name).json"], let scene = try? PropScene.read(d) else { return nil }
            for p in scene.pieces {
                put(p.model, .place(SIMD3(Float(p.at.x), Float(p.lift), Float(p.at.y)), yaw: -Float(p.yaw * .pi / 180), scale: Float(p.scale)))
            }
        }
        let root = SCNNode()
        root.name = "ghost"
        let pixelArt = stage.theme?.pixelArt ?? false
        for n in MapPlacements.nodes(sink, library: stage.library, pixelArt: pixelArt, mats: stage.scene.studioMaterials) {
            n.castsShadow = false
            root.addChildNode(n)
        }
        if lo.x > hi.x { lo = SIMD3(-0.5, 0, -0.5); hi = SIMD3(0.5, 1, 0.5) }
        if let box = boxes([(matrix_identity_float4x4, lo, hi)], colour: selection.withAlphaComponent(0.8)) { root.addChildNode(box) }
        root.opacity = 0.85
        return root
    }
}

/// What can be placed: the map's own models and scenes, and Bikar's models by kind.
enum StreetCatalog {
    /// The map's own models (`models/<name>.obj`, not their lighter versions or route bakes), by name.
    static func models(_ files: [String: Data]) -> [String] {
        files.keys.compactMap { path -> String? in
            guard case .model(let name, let level)? = MapWad.kind(of: path), level == .near, !name.contains("--") else { return nil }
            return name
        }.sorted()
    }

    static func scenes(_ files: [String: Data]) -> [String] {
        files.keys.compactMap { path -> String? in
            guard case .scene(let name)? = MapWad.kind(of: path) else { return nil }
            return name
        }.sorted()
    }

    struct Kind: Sendable, Identifiable {
        var name: String
        var models: [(ref: String, title: String)]
        var id: String { name }
    }

    /// Bikar's own models (`base:<name>`), by the folder they're kept in (people, vehicles, trees and plants…), with
    /// their catalogue names where they have them.
    static let base: [Kind] = {
        guard let root = Bundle.main.resourceURL.map({ BaseFolder.models(in: $0) }) else { return [] }
        let tree = ModelFolder(root)
        var titles: [String: String] = [:]
        if let d = try? Data(contentsOf: root.appendingPathComponent("catalog.json")),
           let rows = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            for r in rows { if let id = r["id"] as? String, let t = r["name"] as? String { titles[id] = t } }
        }
        var kinds: [String: [(String, String)]] = [:]
        for (file, url) in tree.files where file.hasSuffix(".obj") {
            guard case .model(let name, let level)? = MapWad.kind(of: "models/" + file), level == .near, !name.contains("--") else { continue }
            let kind = url.deletingLastPathComponent().lastPathComponent
            guard kind != "riders", kind != root.lastPathComponent else { continue }
            kinds[kind, default: []].append(("base:" + name, titles[name] ?? name.replacingOccurrences(of: "-", with: " ").capitalized))
        }
        return kinds.keys.sorted().map { k in
            Kind(name: k.replacingOccurrences(of: "-", with: " ").capitalized, models: kinds[k]!.sorted { $0.1 < $1.1 }.map { (ref: $0.0, title: $0.1) })
        }
    }()
}
