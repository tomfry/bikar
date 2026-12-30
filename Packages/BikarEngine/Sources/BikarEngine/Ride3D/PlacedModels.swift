import Foundation
import simd
import BikarCore
import BikarModelKit

/// The models a map's landmark book places itself (`placed`: bridges baked where they stand, over the water and under
/// the road), on a map without a real city's data (a city's are drawn with its landmarks, `Landmarks.build`): which
/// stand on this route, each as a roadside chunk of its own (drawn and lit as the roadside is), and their lamps, which
/// light the road beside them (`lamplight`), by the road and the stretch of it they're beside.
struct PlacedModels: Sendable {
    struct Item: Sendable {
        var ref: String
        var transform: simd_float4x4
    }
    let items: [Item]
    /// Each lamp, and where it is along which road.
    let lamps: [(p: SIMD3<Float>, line: Int, s: Float)]

    private static let cache = LockedBox<(key: String, placed: PlacedModels?)?>(nil)

    /// The map's placed models on this route, or nil if its book places none (or the map has a city's data).
    static func make(_ w: WorldModel) -> PlacedModels? {
        guard w.city == nil else { return nil }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.placed }
        let placed = build(w)
        cache.withLock { $0 = (w.key, placed) }
        return placed
    }

    private static func build(_ w: WorldModel) -> PlacedModels? {
        let design = w.design
        guard let (library, book) = LandmarkModels.book(design.dataFile), !book.placed.isEmpty else { return nil }
        let route = String(design.id.split(separator: "@").first ?? Substring(design.id))
        var items: [Item] = []
        var lamps: [(p: SIMD3<Float>, line: Int, s: Float)] = []
        for pm in book.placed where pm.routes.isEmpty || pm.routes.contains(route) {
            let ref = LandmarkModels.ref(pm.model, library: library)
            guard let model = ModelLibrary.model(ref) else { continue }
            let t = Landmarks.Site.transform(pm, w, design)
            items.append(Item(ref: ref, transform: t))
            var sink = ModelLibrary.Sink()
            model.add(to: &sink, t)
            for p in sink.lamps {
                if let hit = w.index.nearest(SIMD2(p.x, p.z), within: 40) { lamps.append((p, hit.line, hit.s)) }
            }
        }
        return items.isEmpty ? nil : PlacedModels(items: items, lamps: lamps)
    }

    /// The lamps beside road `line` between `a` and `b` metres along it.
    func lamps(line: Int, from a: Double, to b: Double) -> [SIMD3<Float>] {
        lamps.filter { $0.line == line && Double($0.s) >= a && Double($0.s) < b }.map(\.p)
    }

    /// Each placed model as a roadside chunk of its own, built (off the main thread): drawn with the roadside's
    /// materials, every face as the roadside draws it (`Chunk.put`: its projected textures, its water and boards too), its
    /// pools and halos shown at night as the roadside's are. Its lamps light the road through the road's own chunks
    /// (`lamps`), not here.
    func chunks() -> [RouteDressing.Chunk] {
        items.compactMap { item in
            guard let model = ModelLibrary.model(item.ref) else { return nil }
            var ch = RouteDressing.Chunk()
            ch.put(model, item.transform)
            ch.lamps = []
            let at = item.transform.columns.3
            ch.centre = ch.props.positions.first ?? SIMD3(at.x, at.y, at.z)
            ch.bake()
            return ch
        }
    }
}
