import Foundation
import SceneKit
import simd
import BikarCore
import BikarModelKit

/// The doors on a map's placed copies (a model's parts named `door`: AGENTS.md, "Named parts"): each its own node at
/// its pivot, which opens as a rider comes within its reach and closes once none is, over `openTime` seconds, the way
/// its file says (`# opens up 4.2`: sliding up, down, left or right, or turning about its pivot's upright; without
/// one, up by its own height). Built on the main thread with the map's copies (`MapPlacements.node`); `update` runs on
/// the render thread.
final class MapDoors: @unchecked Sendable {
    let root = SCNNode()

    private struct Door {
        let node: SCNNode
        let base: simd_float4x4
        let pivot: SIMD3<Float>
        let opens: OBJModel.Opening
        var open: Float = 0
    }
    private var doors: [Door] = []
    static let openTime: Float = 1.5

    /// `material`: the world's material for each of a copy's slots (`MapPlacements.Slot`); `drawable`: whether a map
    /// texture can be drawn.
    @MainActor init(_ list: [ModelLibrary.Sink.Door], material: (MapPlacements.Slot) -> SCNMaterial, drawable: (String) -> Bool) {
        root.name = "#map-doors"
        // Each door's geometry once per model, part and tints, shared by its copies.
        var made: [String: [(MapPlacements.Slot, SCNGeometry)]] = [:]
        for d in list {
            guard let model = ModelLibrary.model(d.model), d.part < model.parts.count else { continue }
            let part = model.parts[d.part]
            let key = "\(d.model)#\(d.part)#\(d.tints.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })"
            if made[key] == nil {
                var sink = ModelLibrary.Sink()
                var lone = part
                lone.pivot = .zero
                ModelLibrary.Model(name: model.name, parts: [lone]).add(to: &sink, matrix_identity_float4x4, tints: d.tints)
                let textures = Set(sink.textured.keys.map(ModelLibrary.Sink.texture)).filter(drawable)
                made[key] = MapPlacements.slots(sink, around: .zero, drawable: textures)
                    .sorted { "\($0.key)" < "\($1.key)" }.map { ($0.key, $0.value.geometry) }
            }
            let node = SCNNode()
            for (slot, geometry) in made[key]! {
                geometry.materials = [material(slot)]
                node.addChildNode(SCNNode(geometry: geometry))
            }
            node.simdTransform = d.transform
            root.addChildNode(node)
            // Without `# opens`, up by its own height.
            var hi: Float = 0
            for piece in part.pieces { for p in piece.mesh.positions { hi = max(hi, p.y) } }
            let opens = part.opens ?? OBJModel.Opening(way: .up, amount: max(hi, 0.5))
            doors.append(Door(node: node, base: d.transform, pivot: SIMD3(d.transform.columns.3.x, d.transform.columns.3.y, d.transform.columns.3.z), opens: opens))
        }
    }

    var isEmpty: Bool { doors.isEmpty }

    /// Opens the doors riders are near and closes the rest (render thread). `riders`: where everyone drawn is.
    func update(riders: [SIMD3<Float>], dt: Double) {
        let step = Float(dt) / Self.openTime
        for k in doors.indices {
            let d = doors[k]
            let reach2 = d.opens.reach * d.opens.reach
            let wanted: Float = riders.contains { simd_distance_squared($0, d.pivot) < reach2 } ? 1 : 0
            guard wanted != d.open else { continue }
            let open = wanted > d.open ? min(d.open + step, 1) : max(d.open - step, 0)
            doors[k].open = open
            let e = open * open * (3 - 2 * open)
            let move: simd_float4x4
            switch d.opens.way {
            case .up: move = .place(SIMD3(0, d.opens.amount * e, 0))
            case .down: move = .place(SIMD3(0, -d.opens.amount * e, 0))
            case .left: move = .place(SIMD3(-d.opens.amount * e, 0, 0))
            case .right: move = .place(SIMD3(d.opens.amount * e, 0, 0))
            case .turn: move = .place(.zero, yaw: -d.opens.amount * e * .pi / 180)
            }
            d.node.simdTransform = d.base * move
        }
    }
}
