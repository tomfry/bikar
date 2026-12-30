import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// How big the trees outside the woods grow (`ForestBook.Grown`, Base/forests.json's `scatter`), for the ground's scatter
/// (`TileBuilder.scatter`) and the roadside's own trees (`RoadsideTrees`). A tree is drawn towards the height a grown one
/// stands at, and a share of a kind's are taller models where the base has them: a base without them draws the kind's own.
enum ScatterTrees {
    /// A taller model that stands in for some of a kind's trees, at its own size.
    struct Model: Sendable {
        let near: MeshData, far: MeshData, distant: MeshData
        let radius: Float
        let sways: Bool

        func mesh(_ d: PropKit.Detail) -> MeshData {
            switch d {
            case .near: near
            case .far: far
            case .distant: distant
            }
        }
    }

    private struct Entry: Sendable {
        let scale: Float
        let radius: Float
        /// Its own other forms (`TreeForms`), and the taller models, each with its forms, its own first.
        let forms: [Model]
        let tall: [[Model]]
        let cumulative: [Float]
        let share: Float
        /// The share and size of the taller ones where a feel of country has its own.
        let flavours: [String: ForestBook.Taller]
    }

    /// One tree: the taller model it is (nil: its kind's own, or one of that's other forms, `form`), its scale, and how far
    /// its crown reaches at it.
    struct Copy: Sendable {
        var tall: Model?
        var form: Model?
        var scale: Float
        var crown: Float
        /// The model it is where it isn't its kind's own.
        var model: Model? { tall ?? form }
    }

    /// One of the base's trees at its three levels. (In full it's the plain model on every level: there are too many of them
    /// for the most detailed one.)
    private static func load(_ name: String) -> Model? {
        let ref = "base:" + name
        guard let near = ModelLibrary.model(ref, exactly: .near) else { return nil }
        let far = ModelLibrary.model(ref, exactly: .far) ?? near
        return Model(near: near.merged, far: far.merged, distant: (ModelLibrary.model(ref, exactly: .distant) ?? far).merged,
                     radius: reach(near), sways: near.sways)
    }

    private static let table: [PropKit.Kind: Entry] = {
        var out: [PropKit.Kind: Entry] = [:]
        for (name, grown) in Forests.book?.scatter ?? [:] {
            guard let kind = PropKit.Kind.named(name), let own = ModelLibrary.model("base:" + name, exactly: .near), own.bounds.hi.y > 0.1 else { continue }
            var tall: [[Model]] = [], cumulative: [Float] = [], run: Float = 0
            for p in grown.tall {
                let models = TreeForms.of(p.name).compactMap(load)
                guard !models.isEmpty else { continue }
                run += p.weight
                tall.append(models)
                cumulative.append(run)
            }
            out[kind] = Entry(scale: min(grown.height / own.bounds.hi.y, grown.most), radius: reach(own),
                              forms: TreeForms.of(name).dropFirst().compactMap(load), tall: tall,
                              cumulative: cumulative.map { $0 / max(run, 1e-6) }, share: tall.isEmpty ? 0 : grown.share, flavours: grown.flavours)
        }
        return out
    }()

    private static func reach(_ m: ModelLibrary.Model) -> Float {
        let b = m.bounds
        return max(max(-b.lo.x, b.hi.x), max(-b.lo.z, b.hi.z))
    }

    /// A tree of `kind`: `roll` (0–1) says whether it's one of the taller models and which, `size` (0–1) how big it is for
    /// its kind, `flavour` the feel of the country there. Nil for a kind the book gives no height (a bush, a rock).
    static func grow(_ kind: PropKit.Kind, roll: Float, size: Float, flavour: TerrainWorld.Flavour? = nil) -> Copy? {
        guard let e = table[kind] else { return nil }
        let own = e.flavours.isEmpty ? nil : flavour.flatMap { e.flavours[$0.rawValue] }
        let share = own?.share ?? e.share
        if roll < share, !e.tall.isEmpty {
            let r = roll / share
            let m = TreeForms.pick(e.tall[e.cumulative.firstIndex { r < $0 } ?? e.tall.count - 1], TreeForms.again(roll))
            let s = own.map { mix($0.size.lowerBound, $0.size.upperBound, size) } ?? (0.82 + 0.3 * size)
            return Copy(tall: m, scale: s, crown: m.radius * s)
        }
        let s = e.scale * (0.8 + 0.4 * size)
        // Its kind's own model, or one of its other forms.
        let form = e.forms.isEmpty ? nil : TreeForms.pick([nil] + e.forms.map(Optional.some), TreeForms.again(roll))
        return Copy(tall: nil, form: form, scale: s, crown: (form?.radius ?? e.radius) * s)
    }

    /// The detail a tree of the scatter's is drawn at: a tall one in full only close to the road (it's several times a
    /// small one's triangles), and all of them in their far versions as far out as this ride's graphics level has them.
    static func detail(_ copy: Copy?, roadDist: Float, lod: Int, _ c: Forests.Config) -> PropKit.Detail {
        let d = PropKit.Detail.at(roadDist: roadDist, lod: lod, far: max(c.far, 240), outer: c.outer)
        return copy?.tall != nil && d == .near && roadDist > max(c.near, 20) ? .far : d
    }
}
