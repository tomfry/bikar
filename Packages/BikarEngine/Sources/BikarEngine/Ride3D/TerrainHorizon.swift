import Foundation
import simd
import BikarCore
import BikarWorld

/// The country past the last detail ring (`GraphicsProfile.terrainRanges`), out to where the haze closes
/// (`GraphicsProfile.terrainHorizon`): without it a mountain 5 km off would be cut off sheer, and its lake and the hut
/// on top hang in the sky. It's the streamer's own ground carried on: tiles of 1,536 m at one point every 96 m (some
/// 640 triangles each, no plants), and where one of those would lie over a nearer tile, its quarters, and theirs, so
/// everything still nests exactly. Open sea past the shelf has none: the water covers it. A tile that rises into the
/// snow is drawn a level finer: a peak against the sky at one point every 96 m is a paper triangle.
@MainActor
struct TerrainHorizon {
    /// The biggest tiles, and the detail each size of tile has here (`TileBuilder.spacing`).
    static let level: Int8 = 3
    static let lods = [1, 2, 3, 4]
    /// A tile that's there stays until it's this many times further out than it came in at.
    private static let slack: Float = 1.06

    /// How far it goes (metres); 0 for no further than the rings.
    private(set) var reach: Float
    /// How far the graphics level has it go, and the share of that while the view is drawn in (`ViewReach`).
    private let ownReach: Float
    mutating func setReach(_ share: Float) { reach = ownReach * share }
    /// Whether a tile has any land in it: worked out once each.
    private let land: (TileKey) -> Bool
    /// Whether a tile stands against the sky, and is drawn a level finer: asked with the other.
    private let high: (TileKey) -> Bool
    /// The detail each tile asked of is drawn in; nil without land.
    private var asked: [TileKey: Int?] = [:]
    /// The tiles of the last plan that are this one's, not the rings'.
    private var far: Set<TileKey> = []

    init(reach: Float, high: @escaping (TileKey) -> Bool = { _ in false }, land: @escaping (TileKey) -> Bool) {
        self.reach = reach
        ownReach = reach
        self.land = land
        self.high = high
    }

    init(world: WorldModel, graphics: GraphicsProfile) {
        self.init(reach: graphics.terrainHorizon,
                  high: { world.risesIntoSnow($0.origin, $0.origin + SIMD2(repeating: $0.size)) },
                  land: { TerrainHorizon.hasLand(world, $0) })
    }

    /// The rings' tiles (`TerrainStreamer.plan`, which hears only of its own from the last plan), and the country past them.
    mutating func plan(camera: SIMD3<Float>, forward: SIMD3<Float>, ranges: [Float], was: [TileKey: Int]) -> [TileKey: Int] {
        let near = TerrainStreamer.plan(camera: camera, forward: forward, ranges: ranges, was: far.isEmpty ? was : was.filter { !far.contains($0.key) })
        guard reach > ranges.last ?? 0 else { return near }
        let out = beyond(near, camera: SIMD2(camera.x, camera.z))
        far = Set(out.keys)
        return near.merging(out) { ring, _ in ring }
    }

    /// The tiles that fill the ground out to `reach` round the ones there are.
    private mutating func beyond(_ near: [TileKey: Int], camera: SIMD2<Float>) -> [TileKey: Int] {
        // Every bigger tile that holds one of the rings'.
        var holds = Set<TileKey>()
        for key in near.keys {
            var k = key
            while k.level < Self.level {
                k = k.parent
                guard holds.insert(k).inserted else { break }
            }
        }
        var out: [TileKey: Int] = [:]
        let size = TileBuilder.size * Float(1 << Int(Self.level))
        let r = Int32((reach * Self.slack / size).rounded(.up)) + 1
        let ci = Int32((camera.x / size).rounded(.down)), cj = Int32((camera.y / size).rounded(.down))
        var todo: [TileKey] = []
        for j in (cj - r)...(cj + r) { for i in (ci - r)...(ci + r) { todo.append(TileKey(i: i, j: j, level: Self.level)) } }
        while let key = todo.popLast() {
            if near[key] != nil { continue }
            if key.level > 0, holds.contains(key) {
                for dj: Int32 in 0...1 { for di: Int32 in 0...1 { todo.append(TileKey(i: key.i * 2 + di, j: key.j * 2 + dj, level: key.level - 1)) } }
                continue
            }
            guard key.distance(to: camera) < (far.contains(key) ? reach * Self.slack : reach) else { continue }
            let lod: Int?
            if let hit = asked[key] {
                lod = hit
            } else {
                lod = land(key) ? max(Self.lods[Int(key.level)] - (high(key) ? 1 : 0), 1) : nil
                asked.updateValue(lod, forKey: key)
            }
            if let lod { out[key] = lod }
        }
        return out
    }

    /// Whether a tile has land in it, or the shelf round it: on a map with coasts, all but the open sea.
    nonisolated static func hasLand(_ w: WorldModel, _ key: TileKey) -> Bool {
        guard w.hasSeaFloor, let land = w.land, let all = w.terrainBounds else { return true }
        let lo = key.origin, hi = lo + SIMD2(repeating: key.size)
        guard w.keepsAny(lo, hi) else { return false }
        func meets(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool { a.x < hi.x && b.x > lo.x && a.y < hi.y && b.y > lo.y }
        if w.islets.contains(where: { meets($0.centre - $0.radius * 2, $0.centre + $0.radius * 2) }) { return true }
        guard meets(all.lo, all.hi) else { return false }
        let across = key.size * 0.7072
        return land.shoreDistance(key.centre, limit: across + 60) > -(across + 50)
    }
}
