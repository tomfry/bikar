import simd
import BikarCore
import BikarModelKit

// MARK: - Islands in the city's lakes

/// The islands in a real city's lakes, each drawn from the map's outline of it as wooded land standing out of the water.
/// The bank comes down to a muddy waterline with reeds and shrubs along it, and dense trees grow inside. Where the map has
/// small buildings on an island, they're the kit's cottage (`parts["island.cottage"]`) and the rest low sheds. An
/// island's rect keeps the map's own trees and buildings off it, so nothing stands in the water. Its colours, trees and
/// cottage come from the map's building kit (`city-kit.json`: `island.*`).
extension Landmarks {
    /// One island (`islandKind`) per island the city's lakes hold, with an oriented rect round it and extra = [island
    /// index, lake index, the lake's water level].
    static func lakeIslands(_ w: WorldModel, _ city: CityWorld) -> [Placed] {
        var out: [Placed] = []
        for (i, isl) in city.islands.polys.enumerated() where isl.pts.count >= 3 {
            guard let lake = city.lakes.first(containing: isl.centre) ?? city.lakes.first(containing: isl.pts[0]),
                  lake < w.lakeLevels.count else { continue }
            let box = orientedBox(isl.pts)
            let level = w.lakeLevels[lake]
            let rect = Rect(centre: box.centre, half: box.half + SIMD2(repeating: 1.5), yaw: box.yaw)
            out.append(Placed(kind: islandKind, at: box.centre, y: level, low: level, yaw: box.yaw, rects: [rect],
                              extra: [Float(i), Float(lake), level]))
        }
        return out
    }

    /// The smallest box round a ring, along one of its edges: centre, half extents, and the yaw of a `Rect` on it.
    static func orientedBox(_ ring: [SIMD2<Float>]) -> (centre: SIMD2<Float>, half: SIMD2<Float>, yaw: Float) {
        var best: (area: Float, u: SIMD2<Float>, lo: SIMD2<Float>, hi: SIMD2<Float>)?
        for i in ring.indices {
            let d = ring[(i + 1) % ring.count] - ring[i]
            let l = simd_length(d)
            guard l > 0.3 else { continue }
            let u = d / l, v = SIMD2(-u.y, u.x)
            var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
            for p in ring {
                let q = SIMD2(simd_dot(p, u), simd_dot(p, v))
                lo = simd_min(lo, q)
                hi = simd_max(hi, q)
            }
            let area = (hi.x - lo.x) * (hi.y - lo.y)
            if best == nil || area < best!.area { best = (area, u, lo, hi) }
        }
        guard let b = best else { return (ring.first ?? .zero, .zero, 0) }
        let v = SIMD2(-b.u.y, b.u.x)
        let mid = (b.lo + b.hi) / 2
        return (b.u * mid.x + v * mid.y, (b.hi - b.lo) / 2, atan2(-b.u.y, b.u.x))
    }

    /// An island, built in world coordinates: the land on a 3 m grid over its outline, a bank rising from just under the
    /// water to a gently rolling top, never below the terrain; reeds at the waterline and shrubs along the bank; dense
    /// trees inside, willows leaning out over the water; and the cottage and sheds where the map has small buildings.
    /// `keep` thins the trees on the lighter graphics levels.
    static func lakeIsland(_ k: inout Kit, _ w: WorldModel, _ city: CityWorld, _ pl: Placed, look: CityLook, keep: Float = 1) {
        guard pl.extra.count >= 3, Int(pl.extra[0]) < city.islands.polys.count else { return }
        let index = Int(pl.extra[0])
        let isl = city.islands.polys[index]
        let level = pl.extra[2]
        let seed = UInt32(index) &* 7919 &+ 2027

        /// How far in from the shore (negative out in the water).
        func inland(_ p: SIMD2<Float>) -> Float { -isl.signedDistance(p) }
        /// The island's surface: from half a metre under the water at the shore up the bank to 1.4 m above it, rolling a
        /// little further in; never under the terrain itself.
        func height(_ p: SIMD2<Float>, _ d: Float) -> Float {
            var y: Float
            if d >= 0 {
                y = level - 0.45 + 1.85 * sstep(0, 7, d) + Noise.fbm(p.x / 28, p.y / 28, seed, octaves: 2) * 0.6 * sstep(5, 14, d)
            } else {
                y = level - 0.45 + d * 0.4
            }
            return max(y, w.ground(p.x, p.y).h + 0.12)
        }
        func surface(_ p: SIMD2<Float>) -> Float { height(p, inland(p)) }

        // The land.
        let cell: Float = 3
        let lo = isl.lo - SIMD2(repeating: 4), hi = isl.hi + SIMD2(repeating: 4)
        let nx = Int(((hi.x - lo.x) / cell).rounded(.up)), nz = Int(((hi.y - lo.y) / cell).rounded(.up))
        var ds = [Float](repeating: 0, count: (nx + 1) * (nz + 1)), hs = ds
        for j in 0...nz {
            for i in 0...nx {
                let p = lo + SIMD2(Float(i), Float(j)) * cell
                let d = inland(p)
                ds[j * (nx + 1) + i] = d
                hs[j * (nx + 1) + i] = height(p, d)
            }
        }
        let mud = look.c("island.mud"), bank = look.c("island.bank"), floorA = look.c("island.floor"), floorB = look.c("island.floor2"),
            litter = look.c("island.litter")
        for j in 0..<nz {
            for i in 0..<nx {
                let ids = [j * (nx + 1) + i, j * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i, (j + 1) * (nx + 1) + i + 1]
                guard ids.contains(where: { ds[$0] > -2.5 }) else { continue }
                let v = ids.map { id -> SIMD3<Float> in
                    let p = lo + SIMD2(Float(id % (nx + 1)), Float(id / (nx + 1))) * cell
                    return SIMD3(p.x, hs[id], p.y)
                }
                let above = ids.map { hs[$0] }.reduce(0, +) / 4 - level
                let p = lo + SIMD2(Float(i) + 0.5, Float(j) + 0.5) * cell
                let n = Noise.gradient(p.x / 9, p.y / 9, seed &+ 5) * 0.5 + 0.5
                var col: SIMD3<Float>
                if above < 0.2 {
                    col = mud
                } else if above < 0.7 {
                    col = bank + (floorB - bank) * sstep(0.2, 0.7, above)
                } else {
                    col = floorA + (floorB - floorA) * n
                    if n > 0.8 { col = col + (litter - col) * 0.6 }
                }
                k.props.panel(v[0], v[1], v[2], v[3], col)
            }
        }

        // Along the shore: reeds at the waterline, shrubs on the bank.
        var rng = SeededRNG(seed: UInt64(index) &+ 4111)
        func kind(_ part: String, _ fallback: PropKit.Kind) -> PropKit.Kind { look.parts[part].flatMap(PropKit.Kind.named) ?? fallback }
        let reed = kind("island.reeds", .reed), shrub = kind("island.shrub", .bush), willow = kind("island.willow", .willow),
            birch = kind("island.birch", .birch), tree = kind("island.tree", .oak)
        func put(_ kind: PropKit.Kind, _ p: SIMD2<Float>, y: Float, scale: Float, tint: SIMD3<Float> = .one) {
            let phase = Float.random(in: 0...1, using: &rng)
            k.animated.append(PropKit.library.mesh(kind, far: true), .place(SIMD3(p.x, y, p.y), yaw: phase * 6.28, scale: scale),
                              tint: tint, phase: phase)
        }
        let pts = isl.pts
        let clockwise = isl.area < 0
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            let l = simd_distance(a, b)
            guard l > 0.5 else { continue }
            let t = (b - a) / l
            // Inward is to the left of a counter-clockwise ring (in x/z as stored).
            let inward = clockwise ? SIMD2(t.y, -t.x) : SIMD2(-t.y, t.x)
            var s = Float.random(in: 0...2, using: &rng)
            while s < l {
                let p = a + t * s
                if Float.random(in: 0...1, using: &rng) < 0.45 {
                    let q = p + inward * Float.random(in: -0.8...0.3, using: &rng)
                    put(reed, q, y: level - 0.25, scale: Float.random(in: 0.9...1.3, using: &rng))
                }
                let q = p + inward * Float.random(in: 1.4...3.2, using: &rng)
                if inland(q) > 0.8 {
                    let g = Float.random(in: 0.85...1.15, using: &rng)
                    put(shrub, q, y: surface(q) - 0.15, scale: Float.random(in: 1.1...2.1, using: &rng), tint: SIMD3(g, g * 1.04, g))
                }
                s += Float.random(in: 2.6...4.2, using: &rng)
            }
        }

        // The wood: trees on a jittered 7 m grid, a few clearings, willows near the water, birches and oaks within,
        // and an understorey of shrubs.
        let step: Float = 7
        let tx = Int((isl.hi.x - isl.lo.x) / step) + 1, tz = Int((isl.hi.y - isl.lo.y) / step) + 1
        for j in 0...tz {
            for i in 0...tx {
                let h = Noise.hash(Int32(i), Int32(j), seed)
                let jx = Float(h & 0xFF) / 255 - 0.5, jz = Float((h >> 8) & 0xFF) / 255 - 0.5
                let p = isl.lo + SIMD2(Float(i) + 0.5 + jx * 0.8, Float(j) + 0.5 + jz * 0.8) * step
                let d = inland(p)
                guard d > 1.8 else { continue }
                if keep < 1 && Float((h >> 16) & 0xFF) / 255 >= keep { continue }
                if Noise.fbm(p.x / 45, p.y / 45, seed &+ 9, octaves: 2) > 0.42 { continue }
                let r = Float((h >> 24) & 0xFF) / 255
                let y = surface(p) - 0.2
                if d < 5 && r < 0.4 {
                    put(willow, p, y: y, scale: 1.2 + r * 1.2)
                } else if r < 0.18 {
                    put(birch, p, y: y, scale: 1.4 + r * 2)
                } else {
                    put(tree, p, y: y, scale: 1.5 + r * 1.1)
                }
                let q = p + SIMD2(jz, -jx) * step * 0.7
                if r > 0.35, inland(q) > 2 { put(shrub, q, y: surface(q) - 0.15, scale: 1.4 + r) }
            }
        }

        // The buildings the map has on the island: the small one (with any it adjoins) is the kit's cottage, the rest sheds.
        guard let rect = pl.rects.first else { return }
        var parts: [(ring: [SIMD2<Float>], centre: SIMD2<Float>, height: Float)] = []
        for id in city.buildingsIndex.candidates(rect.centre, margin: max(rect.half.x, rect.half.y)) {
            let b = city.buildings[Int(id)]
            guard b.ring.count >= 3 else { continue }
            let c = b.ring.reduce(SIMD2<Float>.zero, +) / Float(b.ring.count)
            guard rect.contains(c, margin: 1) else { continue }
            parts.append((b.ring, c, b.height))
        }
        guard !parts.isEmpty else { return }
        let small = parts.filter { $0.height <= look.n("island.small", 7.5) }
        var cottage: [SIMD2<Float>] = []
        var sheds: [[SIMD2<Float>]] = []
        for part in parts {
            if small.contains(where: { simd_distance($0.centre, part.centre) < 10 }) { cottage += part.ring } else { sheds.append(part.ring) }
        }
        if !cottage.isEmpty, let library = look.library {
            // The kit's cottage (`island.cottage`, and any `island.cottage.<word>`): the one nearest the buildings' size,
            // by the size the kit gives it (`<part>.x`, `<part>.z`), else by its model's.
            let box = orientedBox(cottage)
            let want = box.half * 2
            var best: (name: String, miss: Float)?
            for (key, name) in look.parts.sorted(by: { $0.key < $1.key }) where key == "island.cottage" || key.hasPrefix("island.cottage.") {
                var size = SIMD2(look.n(key + ".x", -1), look.n(key + ".z", -1))
                if size.x < 0 || size.y < 0 {
                    guard let model = LandmarkModels.drawn(LandmarkModels.ref(name, library: library)), !model.kit.props.positions.isEmpty else { continue }
                    var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
                    for p in model.kit.props.positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
                    size = SIMD2(hi.x - lo.x, hi.z - lo.z)
                }
                let miss = abs(size.x - want.x) + abs(size.y - want.y)
                if best == nil || miss < best!.miss { best = (name, miss) }
            }
            if let best, let model = LandmarkModels.drawn(LandmarkModels.ref(best.name, library: library)) {
                k.append(model.kit, .place(SIMD3(box.centre.x, surface(box.centre), box.centre.y), yaw: box.yaw))
            }
        }
        for ring in sheds {
            let box = orientedBox(ring)
            let y = surface(box.centre)
            let timber = look.c("island.timber"), felt = look.c("island.felt")
            let size = SIMD2(max(box.half.x * 2 - 0.6, 2), max(box.half.y * 2 - 0.6, 2))
            k.props.box(SIMD3(box.centre.x, y - 0.4, box.centre.y), SIMD3(size.x, 3.0, size.y), yaw: box.yaw, timber)
            k.props.gable(SIMD3(box.centre.x, y + 2.6, box.centre.y), width: size.x, depth: size.y, rise: min(size.y * 0.25, 1.2),
                          yaw: box.yaw, felt, gableColor: timber * 1.1)
        }
    }
}

extension PropKit.Kind {
    /// The kind of the base's model of that name (`broadleaf-tree`), if the ground scatters it.
    static func named(_ file: String) -> PropKit.Kind? { PropKit.models.first { $0.value.file == file }?.key }
}
