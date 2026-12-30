import Foundation
import os
import simd
import BikarCore
import BikarModelKit

/// A real city's surveyed trees as models: which of the base's trees stands for one of its height (the building kit's
/// `trees`, `CityKit.Tree.sizes`), so a 25 m plane is a plane of about that size and not a 6 m tree stretched four times,
/// trunk and all; and how much of it is drawn from the road. Chosen from the tree's own height and where it stands (`TreeForms`)
/// and nothing else, so its versions near and far are the same tree.
enum CityTrees {
    /// One of the base's trees at its three levels, with its height and its crown's reach from the trunk (the near one's).
    struct Model: Sendable {
        var near: MeshData
        var far: MeshData
        var distant: MeshData
        var height: Float
        var radius: Float

        func mesh(_ d: PropKit.Detail) -> MeshData {
            switch d {
            case .near: near
            case .far: far
            case .distant: distant
            }
        }
    }

    /// Whether a corner of a tree's merged mesh is a leaf card's (its kind in the texture coordinate: `ModelLibrary.flags`).
    @inline(__always) static func isLeaf(_ uv: SIMD2<Float>) -> Bool { uv.y >= 6 }

    /// How light a tree's bark is drawn, from its leaves' own `shade` (0.81–1.06): never much darker than its model.
    static func barkShade(_ shade: Float) -> Float { 0.95 + 0.15 * min(max((shade - 0.81) / 0.25, 0), 1) }

    private static let read = OSAllocatedUnfairLock<[String: Model?]>(initialState: [:])

    /// The base's tree `name`, read once; nil where there's no such model.
    static func model(_ name: String) -> Model? {
        let key = name + (ModelLibrary.prefersHi ? "+" : "")
        if let hit = read.withLock({ $0[key] }) { return hit }
        let ref = "base:" + name
        // There are hundreds beside a road: the most detailed version only where it's a light one (`many`).
        let made = ModelLibrary.many(ref).map { m -> Model in
            let near = m.merged
            let far = ModelLibrary.model(ref, exactly: .far)?.merged ?? near
            let size = near.positions.reduce(SIMD2<Float>(0.01, 0.01)) { s, p in
                SIMD2(max(s.x, p.y), max(s.y, (p.x * p.x + p.z * p.z).squareRoot()))
            }
            return Model(near: near, far: far, distant: ModelLibrary.model(ref, exactly: .distant)?.merged ?? far, height: size.x, radius: size.y)
        }
        read.withLock { $0[key] = .some(made) }
        return made
    }

    /// The tree the kit draws the data's kind `kind` as at `height` metres, and the tint of its leaves. `roll` (0–1): which
    /// of its forms (`TreeForms`).
    static func pick(_ kind: Int, height: Float, _ look: CityLook, roll: Float = 0) -> (model: Model, tint: SIMD3<Float>)? {
        let t = look.trees.indices.contains(kind) ? look.trees[kind] : look.trees.first ?? CityKit.Tree(model: "broadleaf-tree", tint: .one)
        for name in t.models(height: height) { if let m = model(TreeForms.pick(TreeForms.of(name), roll)) { return (m, t.tint) } }
        return nil
    }

    /// How far from the road `detail` needs to know a tree stands: further for a tall one, which shows across a park.
    static func reach(_ height: Float, keep: Float) -> Float {
        keep >= 1 && !MapMemory.tight && height >= 13 ? min(max(160, height * 14), 320) : 170
    }

    /// How much of a tree is drawn, `roadDist` metres from the nearest road: in full beside it (the kit's `trees.near`
    /// metres, less on the lighter graphics levels, where `keep` is the share of the trees kept, and with little memory),
    /// the simple tree through the middle distance, and the lightest beyond. A tall one keeps the simple tree further out:
    /// it's as big on the screen as a small one half as far. On the map's table none is in full.
    static func detail(_ roadDist: Float, height: Float, keep: Float, table: Bool, _ look: CityLook) -> PropKit.Detail {
        let near = look.n("trees.near", 16) * min(max(0.35 + 0.65 * keep, 0.5), 1) * (MapMemory.tight ? 0.7 : 1)
        if roadDist < near, !table { return .near }
        return roadDist < reach(height, keep: keep) - 10 ? .far : .distant
    }
}
