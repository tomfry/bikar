import Foundation
import simd
import BikarCore
import BikarModelKit

/// The ground's scenery (trees, plants, rocks, hay bales, a deer), each a model in the base (`Base/models/…/<file>.obj`, with
/// its `.far.obj` and `.distant.obj`), read once and baked into tile meshes in bulk. A tree's file carries what the
/// world's foliage shader needs (AGENTS.md, "Materials the game draws its own way"): its trunk and crown in `sway`
/// with each corner's weight, its leaf cards in `leaves`, and normals that shade it round.
enum PropKit {
    enum Kind: Int, CaseIterable, Sendable {
        case pine, pineSnow, oak, autumn, birch, palm, cactus, rock, boulder, bush, deadTree, haybale, reed, snowRock, marsRock, marsBoulder
        case cypress, olive, fir, willow, poplar, fern, deer
    }

    /// Stable colour shifts from the instance seed. Keep tint independent
    /// of LOD so a stand of trees never changes colour as a tile streams in.
    static func woodlandTint(_ seed: Float) -> SIMD3<Float> {
        let warm = seed * 2 - 1
        return SIMD3(1 + 0.17 * warm, 1 + 0.035 * warm, 1 - 0.14 * warm)
    }

    /// Change proportions within the original footprint. Never move the base
    /// or enlarge clearance bounds. Rocks look bedded in, trees vary in age.
    static func vary(_ kind: Kind, _ t: inout simd_float4x4, seed: Float) -> SIMD3<Float> {
        switch kind {
        case .rock, .snowRock, .boulder, .marsRock, .marsBoulder:
            t.columns.1 *= 0.65 + 0.46 * seed
            t.columns.2 *= 0.96 - 0.21 * seed
            return SIMD3(0.92 + seed * 0.13, 0.96 + seed * 0.07, 1.04 - seed * 0.10)
        case .pine, .fir, .oak, .birch, .autumn, .willow, .bush, .olive, .palm, .poplar, .cypress, .cactus:
            t.columns.0 *= 0.82 + 0.18 * seed
            t.columns.1 *= 1.12 - 0.22 * seed
            return woodlandTint(seed)
        default:
            return .one
        }
    }

    /// How much of a prop is drawn. The rider is always on a road, so how far a tree stands from the nearest road is
    /// the closest it's ever seen from: `near` beside the road, `far` in the middle distance, `distant` beyond (a
    /// handful of triangles with the same height, spread and colour, which is all a tree is at that range).
    enum Detail: Int, Sendable {
        case near, far, distant

        /// The level for something `roadDist` metres from the nearest road, on ground whose own detail is `lod` (0 is
        /// the ring round the rider; further rings are at least 400 m away, whatever the road distance). `far` is how far
        /// from a road the far version is drawn round the rider, and `outer` on the rings beyond: further on the graphics
        /// levels that can (`Forests.Config`), for a hillside facing the road is in plain view however far its trees stand.
        static func at(roadDist: Float, lod: Int = 0, far: Float = 240, outer: Float = 70) -> Detail {
            if lod > 0 { return roadDist < outer ? .far : .distant }
            return roadDist < 70 ? .near : (roadDist < far ? .far : .distant)
        }
    }

    struct Library: Sendable {
        /// Three detail levels per kind.
        let near: [MeshData]
        let far: [MeshData]
        let distant: [MeshData]
        /// Each kind's height and reach from its foot (the near mesh), so a prop can be scaled to a real size.
        let sizes: [SIMD2<Float>]
        /// Whether each kind moves in the wind (its file has `sway` or `leaves` faces).
        let sways: [Bool]
        func size(_ k: Kind) -> (height: Float, radius: Float) { (sizes[k.rawValue].x, sizes[k.rawValue].y) }
        func mesh(_ k: Kind, far f: Bool) -> MeshData { (f ? far : near)[k.rawValue] }
        func mesh(_ k: Kind, _ d: Detail) -> MeshData {
            switch d {
            case .near: near[k.rawValue]
            case .far: far[k.rawValue]
            case .distant: distant[k.rawValue]
            }
        }
    }

    /// Each kind's model in the base, and whether it's drawn in the distance at all (reeds and ferns, too small to
    /// see from there, aren't). A level a file doesn't have is the next nearer one.
    static let models: [Kind: (file: String, distant: Bool)] = [
        .pine: ("pine", true), .pineSnow: ("pine-snow", true), .oak: ("broadleaf-tree", true), .autumn: ("autumn-tree", true),
        .birch: ("birch", true), .palm: ("palm", true), .cactus: ("cactus", true), .rock: ("rock", true), .boulder: ("boulder", true),
        .bush: ("bush", true), .deadTree: ("dead-tree", true), .haybale: ("hay-bale", true), .reed: ("reeds", false),
        .snowRock: ("snow-rock", true), .marsRock: ("mars-rock", true), .marsBoulder: ("mars-boulder", true),
        .cypress: ("cypress", true), .olive: ("olive", true), .fir: ("fir", true), .willow: ("willow", true),
        .poplar: ("poplar", true), .fern: ("fern", false), .deer: ("deer", true),
    ]

    /// The ride's library: Ultra's (`ModelLibrary.prefersHi`) has each kind's most detailed model (`.hi.obj`) near the
    /// road where it has one; the far and distant versions are the same.
    static var library: Library { ModelLibrary.prefersHi ? hiLibrary : plainLibrary }
    private static let plainLibrary = make(hi: false)
    private static let hiLibrary = make(hi: true)

    private static func make(hi: Bool) -> Library {
        var near: [MeshData] = [], far: [MeshData] = [], distant: [MeshData] = [], sways: [Bool] = []
        for k in Kind.allCases {
            let (file, drawn) = models[k] ?? ("", false)
            let ref = "base:" + file
            let model = (hi ? ModelLibrary.model(ref, exactly: .hi) : nil) ?? ModelLibrary.model(ref, exactly: .near)
            let n = model?.merged ?? MeshData()
            let f = ModelLibrary.model(ref, exactly: .far)?.merged ?? n
            near.append(n)
            far.append(f)
            distant.append(drawn ? ModelLibrary.model(ref, exactly: .distant)?.merged ?? f : MeshData())
            sways.append(model?.sways ?? false)
        }
        let sizes = near.map { m in
            m.positions.reduce(SIMD2<Float>(0.01, 0.01)) { s, p in SIMD2(max(s.x, p.y), max(s.y, (p.x * p.x + p.z * p.z).squareRoot())) }
        }
        if ProcessInfo.processInfo.arguments.contains("-bikar-perf") {
            let line = Kind.allCases.map { k in "\(k) \(near[k.rawValue].indices.count / 3)/\(far[k.rawValue].indices.count / 3)/\(distant[k.rawValue].indices.count / 3)" }
            print("[perf] prop triangles near/far/distant\(hi ? " (Ultra)" : ""): " + line.joined(separator: ", "))
        }
        return Library(near: near, far: far, distant: distant, sizes: sizes, sways: sways)
    }

    /// Whether a kind sways (goes in the foliage mesh) or stays still.
    static func sways(_ k: Kind) -> Bool { library.sways[k.rawValue] }
}
