import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Bakes Velora's relief into its map folder: the ground away from the roads as a height grid (heights.png, map.json's
/// `world.terrain.base`), with the islets and sea rocks it raises (`world.terrain.islets`, `rocks`). This is the source
/// of the island's relief, designed in code: the far hills, the sea bed (a shelf with sandbars and reefs), the islets,
/// the horns of the Alps with their cliff bands and gorge, the sea cliffs, the desert's buttes, each country's own
/// roughness, and the harbour's dredged basin. Change it here and bake again:
///
///   TEST_RUNNER_BIKAR_BAKE_TERRAIN=/tmp/bake xcodebuild test … -only-testing:BikarTests/TerrainBake
///
/// It writes heights.png and terrain.json into that folder: copy heights.png into Content/Maps/velora/, and
/// terrain.json's `base`, `islets` and `rocks` into that map.json's `world.terrain`. The island is laid out as the Tour
/// of Velora lays it, at the app's default seed (7): the generator's roughness moves with each route and seed, and the
/// baked island is one island, the same from every route.
/// The ground's last step, where it meets the roads and the lake, is the engine's (WorldModel.ground), so it isn't baked.
private let terrainOut = ProcessInfo.processInfo.environment["BIKAR_BAKE_TERRAIN"]

/// The grid the bake lays over the island: the land and a kilometre and more of the sea round it, in the map's metres.
enum TerrainBakeGrid {
    static let origin = SIMD2<Double>(-7800, -10600)
    static let cell: Double = 8
    static let width = 2300
    static let height = 2430
    /// The route the island is laid out from, and the seed.
    static let route = "tour"
    static let seed: UInt64 = 7
}

// MARK: - The relief's source

/// Velora's designed relief away from the roads (the engine's VeloraRelief until the bake): the sea bed, offshore
/// islets and sea rocks, the horns of the Velora Alps with their cliff bands and a gorge, and the sea cliffs of a few
/// headlands. Everything keeps off the roads: each lift is nothing within 40 m of a road.
struct IslandReliefSource: Sendable {
    struct Islet: Sendable { var centre: SIMD2<Float>; var radius: Float; var height: Float; var wooded: Bool; var seed: UInt32; var site: SIMD2<Float> }
    struct Rock: Sendable { var centre: SIMD2<Float>; var radius: Float; var height: Float; var seed: UInt64 }
    struct Peak: Sendable { var centre: SIMD2<Float>; var radius: Float; var height: Float; var s0: SIMD2<Float>; var s1: SIMD2<Float>; var s2: SIMD2<Float> }
    struct Cliff: Sendable { var centre: SIMD2<Float>; var radius: Float; var height: Float }

    let islets: [Islet]
    let rocks: [Rock]
    let peaks: [Peak]
    let cliffs: [Cliff]
    let gorgeA: SIMD2<Float>
    let gorgeB: SIMD2<Float>
    let gorgeWidth: Float
    let gorgeDepth: Float
    private let peakLo: SIMD2<Float>
    private let peakHi: SIMD2<Float>
    let origin: SIMD2<Float>
    let k: Float

    static let isletSites: [(x: Float, y: Float, r: Float, h: Float, wooded: Bool)] = [
        (6800, 975, 95, 30, true), (6850, -375, 70, 24, false), (6130, 2960, 85, 24, true), (5275, 3525, 60, 19, false),
        (3725, 4650, 65, 21, false), (2275, 4775, 80, 23, true), (1050, 4625, 90, 26, true), (-850, 4650, 60, 17, false),
        (-2750, 3425, 75, 24, true), (-4575, 5250, 70, 25, false), (-250, 6150, 85, 23, true), (-2050, 6950, 62, 19, false),
        (-950, 7000, 72, 21, true), (1350, -3950, 70, 22, false), (250, -3450, 78, 22, true), (-2375, -3600, 82, 26, true),
        (4525, -4300, 80, 34, false), (5875, -3875, 62, 26, false),
    ]
    static let peakSites: [(x: Float, y: Float, r: Float, h: Float)] = [
        (-5750, -650, 700, 400), (-5350, 500, 660, 330), (-5800, -1500, 800, 360), (-5350, -2450, 520, 300),
        (-5200, 1300, 600, 300), (-3750, -800, 450, 240),
        (-3360, 570, 560, 430), (-3300, -1080, 600, 380), (-3080, 950, 580, 380),
    ]
    static let cliffSites: [(x: Float, y: Float, r: Float, h: Float)] = [
        (6700, 150, 430, 34), (7350, -100, 720, 52), (4550, 3303, 330, 24), (3910, -3875, 450, 38),
        (-3754, 3990, 360, 28), (-6150, 300, 950, 60),
    ]

    init(world: (SIMD2<Double>) -> SIMD2<Float>, k: Float) {
        self.k = k
        origin = world(SIMD2(0, 0))
        func w(_ x: Float, _ y: Float) -> SIMD2<Float> { world(SIMD2(Double(x), Double(y))) }
        var islets: [Islet] = [], rocks: [Rock] = []
        var rng = SeededRNG(seed: 0x15_1E75)
        for (i, s) in Self.isletSites.enumerated() {
            let c = w(s.x, s.y)
            islets.append(Islet(centre: c, radius: s.r * k, height: s.h, wooded: s.wooded, seed: 0x15E7 &+ UInt32(i) &* 131, site: SIMD2(s.x, s.y)))
            for _ in 0..<Int.random(in: 1...3, using: &rng) {
                let a = Float.random(in: 0...(2 * .pi), using: &rng)
                let d = (s.r * Float.random(in: 1.5...2.0, using: &rng) + 14) * k
                rocks.append(Rock(centre: c + SIMD2(cos(a), sin(a)) * d, radius: Float.random(in: 5...10, using: &rng),
                                  height: Float.random(in: 7...17, using: &rng), seed: rng.next()))
            }
        }
        self.islets = islets
        self.rocks = rocks
        var peaks: [Peak] = []
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for (i, s) in Self.peakSites.enumerated() {
            let c = w(s.x, s.y)
            let a0 = Float(Noise.hash(Int32(i), 7, 0xA2E7) & 0xFFFF) / 65536 * 2 * .pi
            let a1 = a0 + 2.0 + Float(Noise.hash(Int32(i), 8, 0xA2E7) & 0xFF) / 255 * 0.5
            let a2 = a1 + 1.9 + Float(Noise.hash(Int32(i), 9, 0xA2E7) & 0xFF) / 255 * 0.5
            peaks.append(Peak(centre: c, radius: s.r * k, height: s.h, s0: SIMD2(cos(a0), sin(a0)), s1: SIMD2(cos(a1), sin(a1)), s2: SIMD2(cos(a2), sin(a2))))
            lo = simd_min(lo, c - SIMD2(repeating: s.r * k)); hi = simd_max(hi, c + SIMD2(repeating: s.r * k))
        }
        self.peaks = peaks
        gorgeA = w(-3500, 780)
        gorgeB = w(-2760, 650)
        gorgeWidth = 120 * k
        gorgeDepth = 130
        lo = simd_min(lo, simd_min(gorgeA, gorgeB) - SIMD2(repeating: 200 * k))
        hi = simd_max(hi, simd_max(gorgeA, gorgeB) + SIMD2(repeating: 200 * k))
        peakLo = lo
        peakHi = hi
        cliffs = Self.cliffSites.map { Cliff(centre: w($0.x, $0.y), radius: $0.r * k, height: $0.h) }
    }

    @inline(__always) func shelf(_ q: SIMD2<Float>, offshore s: Float) -> Float {
        let wide = Noise.fbm(q.x / 1700, q.y / 1700, 0x5EA1, octaves: 2)
        return s / (k * (170 + 430 * sstep(-0.4, 0.45, wide)))
    }

    func reef(_ p: SIMD2<Float>, offshore s: Float) -> Float {
        guard s > 0 else { return 0 }
        let q = (p - origin) / k
        let u = shelf(q, offshore: s)
        guard u > 0.5, u < 1.5 else { return 0 }
        let n = Noise.fbm(q.x / 170, q.y / 170, 0x5EA3, octaves: 3)
        return sstep(0.12, 0.36, n) * sstep(0.5, 0.75, u) * (1 - sstep(1.1, 1.5, u))
    }

    func seaBed(_ p: SIMD2<Float>, offshore s: Float) -> Float {
        let q = (p - origin) / k
        let u = shelf(q, offshore: s)
        var bed = -2.6 - 4.4 * sstep(0, 1, u) - 40 * sstep(0.9, 1.9, u)
        let bar = Noise.ridged(q.x / 760 + 3, q.y / 760 - 7, 0x5EA2, octaves: 2)
        bed = mix(bed, -0.8, sstep(0.66, 0.84, bar) * sstep(0.14, 0.32, u) * (1 - sstep(0.8, 1.2, u)))
        return mix(bed, -1.7, reef(p, offshore: s) * 0.8)
    }

    func islet(_ p: SIMD2<Float>, bed: Float) -> Float {
        var out = bed
        for i in islets {
            let v = p - i.centre
            let d2 = simd_length_squared(v)
            let reach = i.radius * 1.85
            if d2 > reach * reach { continue }
            let n = Noise.gradient(v.x / i.radius * 1.3 + 11, v.y / i.radius * 1.3 - 5, i.seed)
            let rr = d2.squareRoot() / (i.radius * (1 + 0.3 * n))
            if rr >= 1.4 { continue }
            let rim: Float = -0.7
            if rr >= 1 {
                out = max(out, mix(rim, bed, sstep(1, 1.4, rr)))
                continue
            }
            let t = 1 - rr
            let crag = Noise.ridged(v.x / 46, v.y / 46, i.seed &+ 3, octaves: 2)
            let body = i.wooded ? sstep(0, 0.22, t) * 0.42 + sstep(0.1, 1, t) * 0.58 : sstep(0, 0.3, t) * 0.62 + sstep(0.2, 1, t) * 0.38
            out = rim + i.height * body * (i.wooded ? 0.8 + 0.3 * crag : 0.62 + 0.6 * crag)
        }
        return out
    }

    func mountains(_ p: SIMD2<Float>, far: Float, near: Float) -> Float {
        guard near > 40, p.x > peakLo.x, p.x < peakHi.x, p.y > peakLo.y, p.y < peakHi.y else { return 0 }
        var lift: Float = 0
        for pk in peaks {
            let v = p - pk.centre
            let d2 = simd_length_squared(v)
            if d2 >= pk.radius * pk.radius { continue }
            let d = max(d2.squareRoot(), 1)
            let n = v / d
            let a = max(max(simd_dot(n, pk.s0), simd_dot(n, pk.s1)), max(simd_dot(n, pk.s2), 0))
            let t = 1 - d / (pk.radius * (0.56 + 0.44 * a * a))
            if t <= 0 { continue }
            lift += pk.height * t * (0.35 + 0.65 * t)
        }
        let q = (p - origin) / k
        if lift > 0 {
            lift *= 0.84 + 0.3 * Noise.ridged(q.x / 240, q.y / 240, 0xA2E9, octaves: 3)
            let wob = Noise.gradient(q.x / 330, q.y / 330, 0xA2EA) * 34
            let b = (lift + wob) / 150
            let f = b.rounded(.down)
            let stepped = (f + sstep(0.3, 0.62, b - f)) * 150 - wob
            lift = mix(lift, max(stepped, 0), 0.72 * sstep(25, 110, lift))
            lift = min(lift, max(far - 90, 0) * 0.8)
        }
        if gorgeDepth > 0 {
            let ab = gorgeB - gorgeA
            let t = min(max(simd_dot(p - gorgeA, ab) / simd_dot(ab, ab), 0), 1)
            let side = simd_normalize(SIMD2(-ab.y, ab.x))
            let wander = Noise.gradient(t * 5.3, 0.37, 0xA2EB) * 70 * k
            let dist = abs(simd_dot(p - gorgeA, side) - wander)
            if dist < gorgeWidth, t > 0, t < 1 {
                let cut = gorgeDepth * (1 - sstep(gorgeWidth * 0.12, gorgeWidth, dist)) * sstep(0, 0.2, t) * (1 - sstep(0.8, 1, t))
                lift -= min(cut, max(far - 80, 0) * 0.9)
            }
        }
        return lift * sstep(40, 150, near)
    }

    func seaCliff(_ p: SIMD2<Float>, shore: Float, near: Float) -> Float {
        guard near > 40, shore > -12 else { return 0 }
        var top: Float = 0
        for c in cliffs {
            let d2 = simd_distance_squared(p, c.centre)
            if d2 < c.radius * c.radius { top = max(top, c.height * (1 - sstep(c.radius * 0.5, c.radius, d2.squareRoot()))) }
        }
        guard top > 0 else { return 0 }
        let q = (p - origin) / k
        let ragged = Noise.gradient(q.x / 55, q.y / 55, 0xC11F) * 7
        let lift = top * sstep(2, 19, shore + ragged) * (0.84 + 0.16 * Noise.gradient(q.x / 150, q.y / 150, 0xC120))
        return min(lift, (near - 40) * 0.6)
    }
}

// MARK: - The island's old ground

/// The island's ground as WorldModel.ground made it before the bake, step for step, up to (not including) the lake and
/// the road's own carve, which the engine still does. `ground` adds those two back, to prove the copy is the engine's.
struct IslandGroundSource: Sendable {
    let w: WorldModel
    let land: TerrainWorld
    let relief: IslandReliefSource
    private(set) var fields: FieldGrid
    /// Metres of world per metre of the map.
    let k: Float
    /// The far hills (world metres) and the plain's height.
    private let hills: [(centre: SIMD2<Float>, sx: Float, sy: Float, cosR: Float, sinR: Float, amp: Float)]
    private let base: Float

    init(_ w: WorldModel) throws {
        self.w = w
        land = try #require(w.land)
        let design = w.course.request.design
        let route = w.route
        func world(_ m: SIMD2<Double>) -> SIMD2<Float> { route.world(design.unit(metres: m)) }
        k = Float(route.scale / design.dataSize)
        relief = IslandReliefSource(world: world, k: k)
        let kk = k
        hills = Self.hillSites.map { h in
            let r = Float(h.rot) * .pi / 180
            return (world(SIMD2(h.x, h.y)), Float(h.sx) * kk, Float(h.sy) * kk, cos(r), sin(r), Float(h.height))
        }
        base = Self.plain
        fields = FieldGrid(cell: 1, origin: .zero, w: 2, h: 2, base: [0, 0, 0, 0], weights: [BiomeMix](repeating: BiomeMix(repeating: 0), count: 4),
                           sea: [0, 0, 0, 0], roadDist: [0, 0, 0, 0])
        fields = buildFields()
    }

    /// The island's far hills (map metres: centre, spread along its own axes, the axes' turn in degrees, height) and the
    /// plain's height, as the island was designed (map.json's old `world.terrain.hills` and `base`, which the grid replaces).
    static let plain: Float = 14
    static let hillSites: [(x: Double, y: Double, sx: Double, sy: Double, rot: Double, height: Double)] = [
        (-2700, -600, 900, 700, 0, 150),
        (-1300, -3600, 1500, 800, 10, 120),
        (-2500, -2400, 800, 600, 0, 90),
        (300, -900, 600, 500, 0, 120),
        (1400, -300, 550, 500, 0, 95),
        (600, 600, 650, 480, 0, 60),
        (-700, -500, 500, 450, 0, 110),
        (1750, 550, 420, 380, 0, 100),
        (3350, 550, 420, 380, 0, 110),
        (4300, -2600, 2000, 1300, 0, 50),
        (4900, -3300, 420, 340, 0, 95),
        (5950, 1000, 520, 420, 0, 100),
        (5200, 2550, 480, 380, 0, 70),
        (-200, 2500, 1200, 500, 0, 30),
        (-2700, 4650, 560, 400, 10, 95),
        (-1350, 6050, 430, 340, 0, 88),
        (-3750, 6250, 500, 400, -10, 100),
        (1000, -7100, 2000, 1450, 0, 105),
        (1000, -7100, 1000, 700, 0, -95),
        (7430, 1620, 300, 340, 20, 46),
        (-5300, -1100, 900, 1300, 15, 1155),
        (-4300, -2250, 1000, 450, 0, 594),
        (-4900, 1200, 700, 600, 0, 397),
        (-4650, -300, 600, 1100, 20, 216),
        (-3700, -1200, 550, 550, 0, 225),
    ]

    /// The map's metres to this world.
    func world(_ m: SIMD2<Double>) -> SIMD2<Float> { w.route.world(w.course.request.design.unit(metres: m)) }

    func farHeight(_ p: SIMD2<Float>) -> Float {
        var h: Float = 0
        for hill in hills {
            let d = p - hill.centre
            let u = d.x * hill.cosR + d.y * hill.sinR, v = -d.x * hill.sinR + d.y * hill.cosR
            let e = u * u / (2 * hill.sx * hill.sx) + v * v / (2 * hill.sy * hill.sy)
            if e < 12 { h += hill.amp * exp(-e) }
        }
        let c = land.coastFactor(p)
        return c >= 0 ? (base + h) * c : 9 * c
    }

    /// The pre-bake ground at `p`, before the lake and the road's carve, and how much the harbour's basin let the water
    /// reach the quay (the carve it set).
    func preLake(_ p: SIMD2<Float>) -> (h: Float, quay: Float, roadH: Float, d: Float) {
        let x = p.x, z = p.y
        let c = fields.sample(p)
        var d = c.roadDist
        var roadH = c.base
        let overSea = land.inSpan(p, within: 60) && land.coastFactor(p) < 0
        let roadHit = overSea ? nil : w.index.nearest(p, within: 300)
        if let hit = roadHit {
            let blend = sstep(240, 300, hit.dist)
            d = mix(hit.dist, max(hit.dist, c.roadDist), blend)
            var h = hit.height
            if hit.dist < RouteMap.halfWidth + 0.8, let low = w.index.lowestHeight(p, within: RouteMap.halfWidth + 0.8), low < h - 0.05 {
                h = low
            }
            if hit.dist > 12, let blended = w.index.blended(p, within: 220)?.height {
                h = mix(hit.height, blended, sstep(12, 40, hit.dist))
            }
            roadH = mix(h, c.base, blend)
        } else {
            d = max(d, 300)
        }
        for x in w.route.crossings {
            let dc = simd_distance(p, x.point)
            let reach = x.groundReach
            if let hit = roadHit, hit.line == -1, abs(Double(hit.s) - x.lowS) < Double(reach) { continue }
            if dc < reach {
                let wt = 1 - sstep(reach * 0.3, reach, dc)
                roadH = min(roadH, mix(roadH, x.lowHeight, wt))
            }
        }
        let baseH = mix(roadH, c.base, sstep(30, 280, d))
        var r: Float = 0
        for b in 0..<Biome.count where c.weights[b] > 0.015 {
            r += c.weights[b] * roughness(Biome(rawValue: b)!, x, z, near: d, far: c.roadDist)
        }
        if c.sea > 0.001 { r *= 1 - 0.92 * sstep(0.2, 0.6, c.sea) }
        var h = baseH + r
        h += relief.mountains(p, far: c.roadDist, near: d)
        if c.shore < 900 { h += relief.seaCliff(p, shore: c.shore, near: d) }
        let wl: Float = 0
        if c.sea > 0.001 {
            let m = sstep(0.3, 0.62, c.sea + Noise.fbm(x / 320, z / 320, w.seed &+ 77) * 0.2) * sstep(16, 85, d)
            let bed = mix(-10, c.seaBed, sstep(40, 110, d))
            h = mix(h, wl + bed, m)
        }
        var quay: Float = 0
        if d > RouteMap.halfWidth + 4, let hit = land.village(at: p), hit.village.place == .harbour {
            let sd = land.shoreDistance(p, limit: 60)
            if sd < 2 {
                let dip = 1 - sstep(-5, 1.5, sd)
                h = min(h, mix(h, wl - 6, dip))
                quay = dip
            }
        }
        if c.sea > 0.8, d > 150 { h = wl + relief.islet(p, bed: h - wl) }
        return (h, quay, roadH, d)
    }

    /// The island's natural ground at `p`, for laying its roads afresh (docs/velora-terrain.md): the generated
    /// ground with the roads taken out of it. The broad shape is the coarse field's (the generator's roads' heights
    /// blended out over a kilometre and more, and the far hills), so the valleys the roads ran up are still valleys;
    /// but nothing of a road's own bench is left (no carve, no road heights near it), and each country's whole
    /// roughness is laid on, fading in from those roads only as the far relief did. No lake, no sea bed: the sea's
    /// cells carry the land's shape, for the coast to be drawn afresh over it.
    func natural(_ p: SIMD2<Float>) -> Float {
        let c = fields.sample(p)
        let open: Float = 1500
        var r: Float = 0
        for b in 0..<Biome.count where c.weights[b] > 0.015 {
            r += c.weights[b] * roughness(Biome(rawValue: b)!, p.x, p.y, near: open, far: c.roadDist)
        }
        if c.sea > 0.001 { r *= 1 - 0.92 * sstep(0.2, 0.6, c.sea) }
        var h = c.base + r
        h += relief.mountains(p, far: c.roadDist, near: open)
        if c.shore < 900 { h += relief.seaCliff(p, shore: c.shore, near: open) }
        return h
    }

    /// The whole of the generated ground at `p`: `preLake`, then the lake and the road's carve as the engine did them.
    func ground(_ p: SIMD2<Float>) -> Float {
        let pre = preLake(p)
        var h = pre.h
        let d = pre.d
        var carve = max(sstep(RouteMap.halfWidth + 0.8, RouteMap.halfWidth + 7.5, d), pre.quay)
        let rim: Float = 40
        w.lakes.forEachCandidate(p, margin: rim) { k in
            let lake = w.lakes.polys[Int(k)]
            guard lake.inBounds(p, margin: rim) else { return }
            let sd = lake.signedDistance(p)
            guard sd < rim, Int(k) < w.lakeLevels.count else { return }
            let level = w.lakeLevels[Int(k)]
            let dip = 1 - sstep(-rim * 0.75, rim, sd)
            h = min(h, mix(h, level - 6, dip))
            carve = max(carve, dip)
        }
        return mix(pre.roadH - 0.18, h, carve)
    }

    private func roughness(_ b: Biome, _ x: Float, _ z: Float, near d: Float, far: Float) -> Float {
        let r = sstep(RouteMap.halfWidth + 3, 150, d)
        let s = w.seed &+ UInt32(b.rawValue) &* 7919
        switch b {
        case .coast:
            let dunes = Noise.ridged(x / 140, z / 140, s &+ 1, octaves: 2) * 6
            return (Noise.fbm(x / 260, z / 260, s) * 14 + 9 + dunes) * r
        case .village:
            return (Noise.fbm(x / 520, z / 520, s) * 28 + Noise.fbm(x / 150, z / 150, s &+ 1) * 6) * r
        case .forest:
            return (Noise.fbm(x / 420, z / 420, s) * 46 + Noise.ridged(x / 300, z / 300, s &+ 2, octaves: 3) * 36) * r
        case .desert:
            let n = Noise.fbm(x / 760, z / 760, s, octaves: 3) * 1.7 + 0.4
            let lv = max(n, 0) * 3
            let fl = lv.rounded(.down)
            let terrace = fl + sstep(0.78, 1, lv - fl)
            let mesa = terrace * 46 * sstep(60, 420, far)
            let dunes = Noise.ridged(x / 95, z / 95, s &+ 3, octaves: 2) * 7
            return (mesa + dunes) * r + buttes(x, z, near: d)
        case .alpine:
            let m = Noise.ridged(x / 950, z / 950, s, octaves: 5)
            return (pow(m, 1.7) * 580 * sstep(40, 760, far) + Noise.fbm(x / 210, z / 210, s &+ 4) * 18) * r
        case .snow:
            let m = Noise.ridged(x / 860, z / 860, s, octaves: 4)
            return (pow(m, 1.5) * 470 * sstep(40, 660, far) + Noise.fbm(x / 240, z / 240, s &+ 5) * 22) * r
        case .city:
            return Noise.fbm(x / 600, z / 600, s) * 2 * r
        case .grid:
            let n = Noise.fbm(x / 380, z / 380, s, octaves: 3)
            return pow(abs(n), 1.15) * 150 * sstep(20, 320, far) * r
        case .mars:
            let roll = Noise.fbm(x / 380, z / 380, s) * 22 + Noise.fbm(x / 90, z / 90, s &+ 1) * 3
            let mesa = Noise.fbm(x / 900, z / 900, s &+ 2, octaves: 3)
            let mesas = pow(max(mesa - 0.15, 0), 0.9) * 170 * sstep(200, 700, far)
            let craters = WorldModel.craters(x, z, s, size: 420, depth: 16) * sstep(60, 260, far) + WorldModel.craters(x, z, s &+ 9, size: 130, depth: 5) * sstep(25, 110, far)
            return (roll + mesas + craters) * r
        }
    }

    /// The desert's buttes: flat-topped towers of rock with sheer sides and a skirt of scree, one in most 620 m squares.
    private func buttes(_ x: Float, _ z: Float, near d: Float) -> Float {
        guard d > 40 else { return 0 }
        let q = (SIMD2(x, z) - relief.origin) / k
        let size: Float = 620
        let cx = Int32((q.x / size - 0.5).rounded(.down)), cz = Int32((q.y / size - 0.5).rounded(.down))
        var lift: Float = 0
        for j in Int32(0)...1 {
            for i in Int32(0)...1 {
                let ci = cx &+ i, cj = cz &+ j
                let kh = Noise.hash(ci, cj, 0xB077E)
                guard kh % 100 < 62 else { continue }
                let radius = 48 + 62 * Float((kh >> 24) & 0xFF) / 255
                let centre = SIMD2((Float(ci) + 0.2 + 0.6 * Float((kh >> 8) & 0xFF) / 255) * size, (Float(cj) + 0.2 + 0.6 * Float((kh >> 16) & 0xFF) / 255) * size)
                let o = q - centre
                let d2 = simd_length_squared(o)
                guard d2 < radius * radius * 3.2 else { continue }
                let clear = fields.sample(centre * k + relief.origin).roadDist
                let amp = sstep(radius * 1.5 + 50, radius * 1.5 + 170, clear)
                guard amp > 0 else { continue }
                let rr = d2.squareRoot() / (radius * (1 + 0.22 * Noise.gradient(o.x / radius * 1.4, o.y / radius * 1.4, kh)))
                let height = 55 + 60 * Float((kh >> 4) & 0xFF) / 255
                lift += height * amp * (0.78 * (1 - sstep(0.62, 0.8, rr)) + 0.22 * (1 - sstep(0.75, 1.45, rr)))
            }
        }
        return lift * sstep(40, 90, d)
    }

    /// The island's coarse fields as the engine built them before the bake: the roads' heights blended out, the far
    /// hills taking over away from them, the region map, the sea beyond the coast and the shelf's sea bed.
    private func buildFields() -> FieldGrid {
        let route = w.route, plan = w.plan, course = w.course
        let cell: Float = 40
        let margin = WorldModel.margin
        let origin = route.boundsLo - SIMD2(repeating: margin + 200)
        let span = route.boundsHi + SIMD2(repeating: margin + 200) - origin
        let gw = max(2, Int(span.x / cell) + 2), gh = max(2, Int(span.y / cell) + 2)
        struct S { var p: SIMD2<Float>; var h: Float; var w: BiomeMix }
        var samples: [S] = []
        for (id, line) in route.lines {
            var s = 0.0
            while s <= line.length {
                let weights: BiomeMix
                if id < 0 {
                    weights = plan.weights(at: s)
                } else if let f = course.forks.first(where: { $0.id == id }), let b = plan.branchBiome[f.id] {
                    var own = BiomeMix(repeating: 0)
                    own[b.rawValue] = 1
                    let t = Float(smooth01(min(s, f.altLength - s) / 500))
                    let end = s < f.altLength / 2 ? plan.weights(at: f.baseStart) : plan.weights(at: f.baseStart + f.mainLength)
                    weights = end + (own - end) * t
                } else {
                    weights = plan.weights(at: s)
                }
                let q = line.position(s)
                if !land.inSpan(q, within: 12) { samples.append(S(p: q, h: line.height(s), w: weights)) }
                s += 40
            }
        }
        let meanH = samples.reduce(Float(0)) { $0 + $1.h } / Float(max(samples.count, 1))
        var lengths = BiomeMix(repeating: 0)
        for s in samples { lengths += s.w }
        var background = BiomeMix(repeating: 0)
        var top = 0
        for i in 1..<Biome.count where lengths[i] > lengths[top] { top = i }
        background[top] = 1
        let R: Float = 1300
        let bucket: Float = 150
        let bw = Int(span.x / bucket) + 2, bh = Int(span.y / bucket) + 2
        var buckets = [[Int32]](repeating: [], count: bw * bh)
        for (i, s) in samples.enumerated() {
            let bx = min(max(Int((s.p.x - origin.x) / bucket), 0), bw - 1)
            let by = min(max(Int((s.p.y - origin.y) / bucket), 0), bh - 1)
            buckets[by * bw + bx].append(Int32(i))
        }
        var baseF = [Float](repeating: meanH, count: gw * gh)
        var weights = [BiomeMix](repeating: background, count: gw * gh)
        var sea = [Float](repeating: 0, count: gw * gh)
        var roadDist = [Float](repeating: 1500, count: gw * gh)
        var shore = [Float](repeating: 900, count: gw * gh)
        var seaBed = [Float](repeating: -10, count: gw * gh)
        let reachB = Int(ceil(R / bucket))
        let bgW: Float = 2.2e-7
        for j in 0..<gh {
            for i in 0..<gw {
                let p = origin + SIMD2(Float(i), Float(j)) * cell
                let bx = Int((p.x - origin.x) / bucket), by = Int((p.y - origin.y) / bucket)
                var sw = bgW, sh = bgW * meanH
                var minD: Float = 1500
                for y in max(by - reachB, 0)...min(by + reachB, bh - 1) {
                    for x in max(bx - reachB, 0)...min(bx + reachB, bw - 1) {
                        for k in buckets[y * bw + x] {
                            let s = samples[Int(k)]
                            let d = simd_distance(p, s.p)
                            guard d < R else { continue }
                            minD = min(minD, d)
                            let wt = 1 / (d * d + 3600) * (1 - sstep(0.65 * R, R, d))
                            sw += wt
                            sh += wt * s.h
                        }
                    }
                }
                let idx = j * gw + i
                baseF[idx] = sh / sw
                roadDist[idx] = minD
                weights[idx] = land.biome(p)
                let far = farHeight(p)
                let reach = max(minD - 90, 0)
                let sd = land.shoreDistance(p, limit: 900)
                let fall = 0.25 + 1.6 * (1 - sstep(60, 700, sd))
                let delta = min(max(far - baseF[idx], -fall * reach), 0.34 * reach)
                baseF[idx] += delta * sstep(90, 400, minD)
                let c = land.coastFactor(p)
                sea[idx] = c < 0 ? min(1, -c * 1.6 + 0.35) : 0
                shore[idx] = sd
                seaBed[idx] = sd < 0 ? relief.seaBed(p, offshore: -sd) : -2.6
            }
        }
        var grid = FieldGrid(cell: cell, origin: origin, w: gw, h: gh, base: baseF, weights: weights, sea: sea, roadDist: roadDist)
        grid.shore = shore
        grid.seaBed = seaBed
        return grid
    }
}

// MARK: - The bake

@MainActor struct TerrainBake {
    /// The island as the bake lays it out: the reference route at the default seed, at true height (heights.png holds
    /// the real heights; the world draws them `RouteMap.relief` times taller), as the code it was baked from had it.
    static func world(_ id: String = TerrainBakeGrid.route, seed: UInt64 = TerrainBakeGrid.seed) -> WorldModel? {
        guard let d = MapLibrary.find(id) else { return nil }
        let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: seed, mapID: d.id), ftp: 250, mass: 87)
        return WorldModel(course: c, choice: SceneryChoice(), relief: 1)
    }

    @Test(.enabled(if: terrainOut != nil)) func bake() throws {
        let out = URL(fileURLWithPath: terrainOut!, isDirectory: true)
        let w = try #require(Self.world())
        let src = try IslandGroundSource(w)
        let g = TerrainBakeGrid.self
        let n = g.width * g.height
        var heights = [Float](repeating: 0, count: n)
        let t0 = Date()
        heights.withUnsafeMutableBufferPointer { buf in
            let base = UncheckedF32(p: buf.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: g.height) { j in
                for i in 0..<g.width {
                    let m = g.origin + SIMD2(Double(i), Double(j)) * g.cell
                    // The grid is the smooth part: the generated ground less the roughness the engine lays on top of
                    // it.
                    let p = src.world(m), pre = src.preLake(p)
                    base.p[j * g.width + i] = pre.h - w.roughness(w.fields.sample(p), near: pre.d, seed: w.seed, frame: p)
                }
            }
        }
        // The 16 bits span the island's lowest to its highest, in whole metres.
        let low = Double((heights.min() ?? 0).rounded(.down)) - 1, high = Double((heights.max() ?? 0).rounded(.up)) + 1
        let samples = heights.map { UInt16(min(max(((Double($0) - low) / (high - low) * 65535).rounded(), 0), 65535)) }
        print(String(format: "[bake] %d × %d heights in %.0f s, %.0f…%.0f m, a step of %.1f mm", g.width, g.height, Date().timeIntervalSince(t0),
                     low, high, (high - low) / 65535 * 1000))
        let png = HeightGrid.encodePNG(width: g.width, height: g.height, samples: samples)
        try png.write(to: out.appendingPathComponent("heights.png"))
        // The islets and rocks, in the map's metres.
        func metres(_ p: SIMD2<Float>) -> SIMD2<Double> {
            let design = w.course.request.design
            let u = (SIMD2<Double>(Double(p.x), Double(p.y)) + w.route.centre) / w.route.scale
            return u * design.dataSize + design.dataLo
        }
        func num(_ x: Double) -> String { JSONValue.canonicalNumber((x * 100).rounded() / 100) }
        let islets = src.relief.islets.map { i in
            "{ \"at\": [\(num(Double(i.site.x))), \(num(Double(i.site.y)))], \"radius\": \(num(Double(i.radius / src.k))), \"height\": \(num(Double(i.height))), \"wooded\": \(i.wooded) }"
        }
        let rocks = src.relief.rocks.map { r in
            let m = metres(r.centre)
            return "{ \"at\": [\(num(m.x)), \(num(m.y))], \"radius\": \(num(Double(r.radius))), \"height\": \(num(Double(r.height))), \"seed\": \(r.seed & 0xFFFF_FFFF) }"
        }
        // The roughness's frame is the Tour's world (the generator's noise is laid out in it): map metres m go to
        // (m − origin) × scale = k m + (the map's origin in that world).
        let land = try #require(w.land)
        let rOrigin = -SIMD2<Double>(Double(land.origin.x), Double(land.origin.y)) / Double(land.k)
        func fine(_ x: Double) -> String { JSONValue.canonicalNumber((x * 1_000_000).rounded() / 1_000_000) }
        print("[bake] roughness: seed \(w.seed), origin \(rOrigin), scale \(land.k)")
        let json = """
        {
          "base": { "origin": [\(num(g.origin.x)), \(num(g.origin.y))], "cell": \(num(g.cell)), "low": \(num(low)), "high": \(num(high)) },
          "roughness": { "seed": \(w.seed), "origin": [\(fine(rOrigin.x)), \(fine(rOrigin.y))], "scale": \(fine(Double(land.k))) },
          "islets": [
            \(islets.joined(separator: ",\n    "))
          ],
          "rocks": [
            \(rocks.joined(separator: ",\n    "))
          ]
        }

        """
        try json.write(to: out.appendingPathComponent("terrain.json"), atomically: true, encoding: .utf8)
        print("[bake] wrote heights.png (\(png.count) bytes) and terrain.json to \(out.path)")
    }

    /// The island's natural ground (`IslandGroundSource.natural`), every cell of the grid, as raw little-endian 32-bit
    /// floats (metres), row by row from the north-west corner: natural.f32 in the folder given, for
    /// Content/tools/velora/land to shape into the new island.
    ///
    ///   TEST_RUNNER_BIKAR_BAKE_NATURAL=/tmp/natural xcodebuild test … -only-testing:BikarTests/TerrainBake/bakeNatural
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_BAKE_NATURAL"] != nil)) func bakeNatural() throws {
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BIKAR_BAKE_NATURAL"]!, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let w = try #require(Self.world())
        let src = try IslandGroundSource(w)
        let g = TerrainBakeGrid.self
        var heights = [Float](repeating: 0, count: g.width * g.height)
        // And the roughness the engine lays on the grid, cell by cell (what the bake takes out of it): the places
        // whose ground is kept carry it in their grid, once the map stops asking the engine for it.
        var rough = [Float](repeating: 0, count: g.width * g.height)
        let t0 = Date()
        heights.withUnsafeMutableBufferPointer { buf in
            rough.withUnsafeMutableBufferPointer { rb in
                let base = UncheckedF32(p: buf.baseAddress!), r = UncheckedF32(p: rb.baseAddress!)
                DispatchQueue.concurrentPerform(iterations: g.height) { j in
                    for i in 0..<g.width {
                        let p = src.world(g.origin + SIMD2(Double(i), Double(j)) * g.cell)
                        base.p[j * g.width + i] = src.natural(p)
                        r.p[j * g.width + i] = w.roughness(w.fields.sample(p), near: src.preLake(p).d, seed: w.seed, frame: p)
                    }
                }
            }
        }
        let data = heights.withUnsafeBufferPointer { Data(buffer: $0) }
        try data.write(to: out.appendingPathComponent("natural.f32"))
        try rough.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: out.appendingPathComponent("rough.f32"))
        print(String(format: "[natural] %d × %d in %.0f s, %.0f…%.0f m", g.width, g.height, Date().timeIntervalSince(t0),
                     heights.min() ?? 0, heights.max() ?? 0))
    }

    /// This source's ground against the engine's: the same heights everywhere on the island. (`TerrainProof` compares
    /// the baked ground with it more closely.)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_BAKE_CHECK"] != nil)) func theSourceIsTheEngine() throws {
        let w = try #require(Self.world())
        let src = try IslandGroundSource(w)
        var worst: Float = 0, n = 0
        var at = SIMD2<Float>.zero
        let lo = w.land!.lo, hi = w.land!.hi
        var y = lo.y
        while y < hi.y {
            var x = lo.x
            while x < hi.x {
                let a = src.ground(SIMD2(x, y)), b = w.ground(x, y).h
                if abs(a - b) > worst { worst = abs(a - b); at = SIMD2(x, y) }
                n += 1
                x += 37
            }
            y += 37
        }
        print("[bake] source against engine: \(n) samples, worst \(worst) m at \(at)")
        #expect(worst < 0.001)
    }
}

extension TerrainBake {
    /// How much the generated island differs from route to route (each lays out its roughness from its own centre, and
    /// from the ride's seed): the generated ground of other routes against the Tour's, at the same places of the map,
    /// near the roads and away from them.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_BAKE_CHECK"] != nil)) func theOldIslandMovedWithTheRoute() throws {
        let tour = try IslandGroundSource(try #require(Self.world()))
        for id in ["lakeside", "geant", "islands"] {
            let other = try IslandGroundSource(try #require(Self.world(id)))
            var near: [Float] = [], far: [Float] = []
            let g = TerrainBakeGrid.self
            var j = 0
            while j < g.height {
                var i = 0
                while i < g.width {
                    let m = g.origin + SIMD2(Double(i), Double(j)) * g.cell
                    let a = tour.ground(tour.world(m)), b = other.ground(other.world(m))
                    let d = tour.w.index.nearest(tour.world(m), within: 60)?.dist ?? 99
                    if d < 40 { near.append(abs(a - b)) } else { far.append(abs(a - b)) }
                    i += 23
                }
                j += 23
            }
            near.sort(); far.sort()
            func q(_ a: [Float], _ f: Double) -> Float { a.isEmpty ? 0 : a[min(Int(Double(a.count) * f), a.count - 1)] }
            print(String(format: "[bake] old %@ against old tour: within 40 m of a road p50 %.2f p99 %.2f max %.2f m (%d); further p50 %.2f p99 %.2f max %.2f m (%d)",
                         id, q(near, 0.5), q(near, 0.99), near.last ?? 0, near.count, q(far, 0.5), q(far, 0.99), far.last ?? 0, far.count))
        }
    }
}

/// A pointer the bake's rows write through (each row its own part).
struct UncheckedF32: @unchecked Sendable { let p: UnsafeMutablePointer<Float> }

extension RouteDesign {
    /// A route on the velora pack (for the tests that pick the island's routes).
    var isVelora: Bool { dataFile == "velora" }
}

/// Short names for the island's own things, for the tests (the app uses TerrainWorld's).
extension WorldModel {
    var velora: TerrainWorld? { hasNetwork ? land : nil }
}

extension TerrainWorld {
    /// The island's one lake and its level.
    var lake: GroundPolygon { lakes.first ?? GroundPolygon([]) }
    var lakeLevel: Float { lakeInfo.first?.level ?? 0 }
}

extension PlaceKind {
    static let harbour = PlaceKind(rawValue: "harbour")
    static let hill = PlaceKind(rawValue: "hill")
    static let market = PlaceKind(rawValue: "market")
    static let alpine = PlaceKind(rawValue: "alpine")
    static let lakeside = PlaceKind(rawValue: "lakeside")
    static let fishing = PlaceKind(rawValue: "fishing")
    static let desert = PlaceKind(rawValue: "desert")
}

extension TerrainBake {
    /// The roads as the engine draws them, for the natural island's last press (Content/tools/velora/natural: the grid
    /// meets each road where it's drawn, at its drawn height, as the first island's bake did): the Tour's world (it
    /// rides every country, and draws every other road of the network too), each line every 4 m in the map's metres,
    /// in runs broken wherever the line is on a bridge or in a tunnel. JSON: {"lines": [[[x, y, height], …], …]}.
    ///
    ///   TEST_RUNNER_BIKAR_BAKE_LINES=/tmp/lines.json xcodebuild test … -only-testing:BikarTests/TerrainBake/bakeLines
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_BAKE_LINES"] != nil)) func bakeLines() throws {
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BIKAR_BAKE_LINES"]!)
        guard let d = MapLibrary.find("tour") else { Issue.record("no Tour"); return }
        let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: 5, mapID: d.id), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice(), relief: 1)
        let land = try #require(w.land)
        var runs: [[[Double]]] = []
        var samples = 0
        for (_, line) in w.route.lines {
            var run: [[Double]] = []
            var s = 0.0
            while s <= line.length {
                let p = line.position(s)
                if w.inSpan(p, within: 12) {
                    if run.count >= 2 { runs.append(run) }
                    run = []
                } else {
                    let m: SIMD2<Float> = (p - land.origin) / land.k
                    let x = (Double(m.x) * 10).rounded() / 10, y = (Double(m.y) * 10).rounded() / 10
                    let h = (Double(line.height(s)) * 100).rounded() / 100
                    run.append([x, y, h])
                    samples += 1
                }
                s += 4
            }
            if run.count >= 2 { runs.append(run) }
        }
        let data = try JSONSerialization.data(withJSONObject: ["lines": runs])
        try data.write(to: out)
        print("[lines] \(w.route.lines.count) lines, \(runs.count) runs, \(samples) samples to \(out.path)")
    }
}
