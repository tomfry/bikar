import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// What the roadside builds by rule beside its roads is drawn from Base/verges.json (`VergeBook`): this reads it, keeps
/// the graphics level's share of its detail, and answers the questions the roadside asks before it builds something of
/// its own: which side the sea is on, whether a spot is dry, and whether the map brings a real place's buildings.
enum VergeLook {
    /// The base's book, read once.
    static let book: VergeBook? = {
        guard let url = Bundle.main.url(forResource: "verges", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "verges", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        do { return try VergeBook.read(data) } catch {
            print("[verges] \(VergeBook.fileName): \(error)")
            return nil
        }
    }()

    /// How fine a level draws the roadside's walls and leaves.
    struct Detail: Sendable, Equatable {
        /// A wall's cope stones, this many times as long as the book's (so there are that many times fewer).
        var stones: Float = 1
        /// Hedges and vines in their plants' far versions.
        var farPlants = false
    }

    private static let current = LockedBox(Detail())
    static var detail: Detail { current.withLock { $0 } }

    /// The graphics level of the ride whose roadside is about to be built (`TerrainStreamer`).
    static func configure(_ g: GraphicsProfile) {
        let d = g.vergeDetail
        current.withLock { $0 = d }
    }

    // MARK: Real places

    private static let real = LockedBox<(key: String, brings: Bool)?>(nil)

    /// Whether the map is a real place that brings its own buildings (`world.geo`, and houses or baked building tiles in
    /// props.json, as `bikar map from-gpx` writes them): its villages are where they really are, so the roadside
    /// invents none, nor cottages, bunting or vines, between them.
    static func bringsBuildings(_ w: WorldModel) -> Bool {
        if let hit = real.withLock({ $0 }), hit.key == w.key { return hit.brings }
        let found = w.design.geoOrigin != nil && brings(MapPlacements.plan(w).copies.lazy.compactMap { c -> String? in
            if case .model(let name) = c.thing { return name } else { return nil }
        })
        real.withLock { $0 = (w.key, found) }
        return found
    }

    /// The same from the names of the models placed: a tile of buildings, or enough houses to be the place's own.
    static func brings(_ models: some Sequence<String>) -> Bool {
        var houses = 0
        for name in models {
            if Homes.isTile(name) { return true }
            if Homes.isHouse(name) { houses += 1 }
            if houses >= 20 { return true }
        }
        return false
    }
}

extension GraphicsProfile {
    /// The roadside's walls, hedges and vines: every cope stone on Spectacular and Ultra, half as many on Balanced, and a
    /// third on Smooth, with its plants in their far versions.
    var vergeDetail: VergeLook.Detail {
        switch quality {
        case .ultra, .spectacular: VergeLook.Detail()
        case .balanced: VergeLook.Detail(stones: 2)
        case .smooth: VergeLook.Detail(stones: 3.2, farPlants: true)
        }
    }
}

extension RouteDressing {
    // MARK: The shore

    /// The side of the road the sea is on (1 its right, −1 its left): the nearer shore, or nil with no shore near.
    /// `r` is the road's right at `p`.
    static func shoreSide(_ w: WorldModel, _ p: SIMD2<Float>, _ r: SIMD2<Float>) -> Float? {
        let a = w.shoreDistance(p + r * 45, limit: 320), b = w.shoreDistance(p - r * 45, limit: 320)
        guard min(a, b) < 300, abs(a - b) > 6 else { return nil }
        return a < b ? 1 : -1
    }

    /// Whether a spot is on a beach: a few metres to a few dozen from the water's edge, and little above it.
    static func onBeach(_ w: WorldModel, _ p: SIMD3<Float>) -> Bool {
        guard let sea = w.waterLevel else { return false }
        let shore = w.shoreDistance(SIMD2(p.x, p.z), limit: 60)
        return shore > 6 && shore < 45 && groundY(w, p) < sea + 5
    }

    /// Whether the road at `s` is within reach of a village or the town, where a coast road has street lamps.
    static func inhabited(_ w: WorldModel, _ road: Road, _ s: Double) -> Bool {
        if w.nearVillage(road.line.position(s), margin: 400) { return true }
        return [-300.0, 0, 300].contains { d in
            w.dominant(w.biomeWeights(line: road.id, s: min(max(s + d, 0), road.line.length))) == .city
        }
    }

    /// Whether a spot is dry land: `shore` metres or more from the sea, `above` metres or more over its level, and in no
    /// lake.
    static func dry(_ w: WorldModel, _ p: SIMD2<Float>, shore: Float, above: Float) -> Bool {
        if !w.lakes.isEmpty, w.lakes.contains(p) { return false }
        guard let sea = w.waterLevel else { return true }
        return w.ground(p.x, p.y).h > sea + above && w.shoreDistance(p, limit: shore + 20) > shore
    }

    /// Where a wind turbine stands by the road at `f`: the highest of `out` metres from its middle on `side` and four more
    /// spots further along the same line, on dry land well back from the shore and clear of every road; nil if none is.
    static func turbineSpot(_ w: WorldModel, _ f: RoadFrame, side: Float, out: Float) -> SIMD3<Float>? {
        let turn = Noise.cell(Int32(f.p.x), Int32(f.p.z), 941)
        let further: [Float] = (0..<4).map { 110 + (Float($0) + turn) * 50 }
        return ([out] + further).map { off(f, side, $0) }.filter { q in
            let p = SIMD2(q.x, q.z)
            return dry(w, p, shore: 40, above: 8) && w.index.nearest(p, within: 40) == nil
        }.max { groundY(w, $0) < groundY(w, $1) }
    }

    // MARK: Leaves

    /// A plant's copy standing at `t`, its colours times `tint`: a hedge's bush, a vine's leaf along its wire.
    static func putPlant(_ ch: inout Chunk, _ plant: ModelLibrary.Model, _ t: simd_float4x4, tint: SIMD3<Float>) {
        var sink = ModelLibrary.Sink()
        // Each moves in the wind in its own time, not a whole hedge at once.
        let at = SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
        plant.add(to: &sink, t, phase: spotRoll(at, 96) * 7)
        let k = SIMD4(tint, 1)
        for i in sink.animated.colors.indices { sink.animated.colors[i] *= k }
        for i in sink.props.colors.indices { sink.props.colors[i] *= k }
        ch.animated.append(sink.animated)
        ch.props.append(sink.props)
    }

    /// The model a hedge or a vine is drawn with at the ride's level: there are hundreds of them, so never a heavy most
    /// detailed version (`ModelLibrary.many`).
    static func plantModel(_ ref: String) -> ModelLibrary.Model? {
        (VergeLook.detail.farPlants ? ModelLibrary.model(ref, .far) : nil) ?? ModelLibrary.many(ref)
    }

    /// A number from 0 to 1 that belongs to a spot on the ground, whichever chunk asks (`salt` for another).
    static func spotRoll(_ p: SIMD3<Float>, _ salt: UInt32) -> Float {
        Noise.cell(Int32((p.x * 4).rounded(.down)), Int32((p.z * 4).rounded(.down)), salt)
    }
}
