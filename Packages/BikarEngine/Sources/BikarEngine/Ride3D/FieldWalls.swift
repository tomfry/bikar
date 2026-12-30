import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// What runs along the fields beside a country road: dry-stone walls, post-and-rail fences and hedges, each for a stretch
/// of road, or nothing (Base/verges.json's `boundaries`, `walls` and `hedge`: `VergeBook`). Which a stretch has is a roll of
/// the road's and the stretch's own numbers against the shares of its country's flavour, never the roadside's dice, so
/// every chunk decides the same and a run carries on across a chunk's end.
extension RouteDressing {
    struct FieldBoundaries {
        enum Kind: Sendable { case wall, fence, hedge }

        let w: WorldModel
        let road: Road
        let zones: RaceZones
        let galleries: Galleries
        private let book = VergeLook.book?.boundaries
        /// What's been worked out, by the length's start and side: each is asked for by the lengths either side of it too.
        private var known: [Int: Kind?] = [:]

        init(_ w: WorldModel, _ road: Road, _ zones: RaceZones, _ galleries: Galleries) {
            self.w = w
            self.road = road
            self.zones = zones
            self.galleries = galleries
        }

        /// The stretch the road at `s` is in on `side`: the stretches start every `every` metres, each up to `wander`
        /// further on, in whole 4 m lengths.
        static func stretch(_ book: VergeBook.Boundaries, road: Int, side: Float, _ s: Double) -> Int {
            let i = Int((s / book.every).rounded(.down))
            let salt: UInt32 = side < 0 ? 611 : 612
            let roll = Double(Noise.cell(Int32(i), Int32(truncatingIfNeeded: road), salt))
            let on = (roll * (book.wander / 4)).rounded(.down) * 4
            return s < Double(i) * book.every + on ? i - 1 : i
        }

        /// What `shares` has for a stretch whose roll is `r` (0–1).
        static func pick(_ shares: VergeBook.Shares, _ r: Float) -> Kind? {
            if r < shares.wall { return .wall }
            if r < shares.wall + shares.fence { return .fence }
            return r < shares.wall + shares.fence + shares.hedge ? .hedge : nil
        }

        /// What the 4 m from `s` has on `side`: nil where the stretch is open, or the road isn't in farmland there, or
        /// something else is in the way (a junction, a bridge, a village, the race's furniture).
        mutating func kind(_ s: Double, _ side: Float) -> Kind? {
            let key = Int(s) * 2 + (side < 0 ? 0 : 1)
            if let hit = known[key] { return hit }
            let k = find(s, side)
            known[key] = .some(k)
            return k
        }

        private func find(_ s: Double, _ side: Float) -> Kind? {
            guard let book, s >= 0, s + 4 <= road.line.length else { return nil }
            let i = Self.stretch(book, road: road.id, side: side, s)
            let f = road.frame(s)
            let p = SIMD2(f.p.x, f.p.z)
            let flavour = (w.flavour(p) ?? .temperate).rawValue
            guard let shares = (side < 0 ? book.left : book.right)[flavour],
                  let kind = Self.pick(shares, Noise.cell(Int32(i), Int32(truncatingIfNeeded: road.id), side < 0 ? 613 : 614)) else { return nil }
            guard w.dominant(w.biomeWeights(line: road.id, s: s)) == .village, w.village(at: p) == nil, !inVillage(w, road.id, s),
                  !zones.blocks(road: road.id, s0: s, s1: s + 4, side: side, inner: RouteMap.halfWidth + 2),
                  clear(w, road, s, f.p, 8), !Self.kept(MapPlacements.plan(w), road, s, side), !onScene(s, side), galleries.side(s) == nil, span(w, road, s) == nil, tube(w, road, s) == nil else { return nil }
            return kind
        }

        /// Whether a roadside scene stands where the 4 m from `s` would.
        private func onScene(_ s: Double, _ side: Float) -> Bool {
            [0, 2, 4].contains { along in
                let q = off(road.frame(s + along), side, RouteMap.halfWidth + 2.6)
                return RoadsideScenes.blocks(w, SIMD2(q.x, q.z), margin: 0.4)
            }
        }

        /// Whether the map's own placements keep the verge clear where the 4 m from `s` would stand (props.json's `clear`: a wall
        /// of the map's own there, or a house whose front it would cross).
        static func kept(_ plan: MapPlacements.Plan, _ road: Road, _ s: Double, _ side: Float) -> Bool {
            [0, 2, 4].contains { along in
                let q = off(road.frame(s + along), side, RouteMap.halfWidth + 2.6)
                return plan.clears(SIMD2(q.x, q.z))
            }
        }

        /// Whether the length from `s` starts or ends its run.
        mutating func ends(_ s: Double, _ side: Float) -> (start: Bool, stop: Bool) {
            let k = kind(s, side)
            return (kind(s - 4, side) != k, kind(s + 4, side) != k)
        }
    }

    // MARK: Walls

    /// A length of dry-stone wall along the kerb, from the road's frame `f0` to `f1`, 0.7 m thick at its foot: two faces of
    /// stone leaning in a little, and a row of cope stones along the top, each its own length and height, about 0.95 m over
    /// the ground. Its ends are square to the road at each frame and everything about them comes from where they stand,
    /// so the next length (from `f1` on) meets it face to face: a run of lengths is one wall, round a bend and up a climb,
    /// with no gap or overlap where they meet. Its foot goes down to the lower of the ground at its faces (never in the air
    /// on a bank). Where a run `ends`, it's built square, in a pier of bigger stones, or has fallen away to a low heap
    /// with a few loose stones beside it. On a ground of blocks it's plain and level, as the blocks are.
    static func wall(_ ch: inout Chunk, _ w: WorldModel, _ f0: RoadFrame, _ f1: RoadFrame, side: Float, ends: (start: Bool, stop: Bool) = (false, false)) {
        guard let look = VergeLook.book?.walls else { return }
        let out = RouteMap.halfWidth + 2.4, half = look.thick / 2, top = half - look.batter
        let plain = w.blocks != nil
        let stone = plain ? nil : BuildMat.named(look.material)
        let uv = stone.map { BuildMat.uv(wall: $0, roof: $0, seed: 0.37) } ?? SIMD2<Float>.zero
        let palette = look.colours[(w.flavour(SIMD2(f0.p.x, f0.p.z)) ?? .temperate).rawValue] ?? [SIMD3(repeating: 0.4)]
        // Its stone, drifting through the palette along the wall, and a little lighter or darker by the spot.
        func shade(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let x = min(max(Noise.gradient(p.x / 9, p.z / 9, 71) * 0.7 + 0.5, 0), 0.999) * Float(palette.count - 1)
            let i = Int(x)
            let one = palette[i], next = palette[min(i + 1, palette.count - 1)]
            let c = one + (next - one) * (x - Float(i))
            return c * (0.94 + 0.12 * spotRoll(p, 72))
        }
        // At one end: its faces' feet nearer the road's left (−r) and right (+r), their tops, and its stone there.
        func end(_ f: RoadFrame, stops: Bool) -> WallEnd {
            let p = off(f, side, out)
            let y = groundY(w, p)
            let square = plain || spotRoll(p, 73) < look.square
            let uneven: Float = plain ? 0 : look.wander * Noise.gradient(p.x / 5, p.z / 5, 74)
            let rise: Float = stops && !square ? look.low : look.height + uneven
            func at(_ o: Float) -> SIMD3<Float> { off(f, side, out + side * o) }
            let feet = [at(-half), at(half)].map { q in SIMD3(q.x, min(groundY(w, q), y) - 0.2, q.z) }
            let tops = [at(-top), at(top)].map { SIMD3($0.x, y + rise, $0.z) }
            return WallEnd(p: SIMD3(p.x, y, p.z), r: SIMD3(f.r.x, 0, f.r.y), feet: feet, tops: tops, colour: shade(p), square: square)
        }
        let a = end(f0, stops: ends.start), b = end(f1, stops: ends.stop)
        block(&ch.props, lo: [b.feet[0], b.feet[1], a.feet[1], a.feet[0]], hi: [b.tops[0], b.tops[1], a.tops[1], a.tops[0]],
              low: [b.colour, b.colour, a.colour, a.colour].map { $0 * look.foot }, high: [b.colour, b.colour, a.colour, a.colour], uv: uv)
        cope(&ch.props, look, from: a, to: b, uv: uv, plain: plain)
        if !plain {
            for (e, other, stops) in [(a, b, ends.start), (b, a, ends.stop)] where stops {
                let way = simd_normalize(SIMD3(other.p.x - e.p.x, 0, other.p.z - e.p.z))
                if e.square { pier(&ch.props, look, e, way: way, uv: uv) } else { fallen(&ch, w, look, e, way: way) }
            }
        }
        ch.note(.run(.street, "wall", from: SIMD2(a.p.x, a.p.z), to: SIMD2(b.p.x, b.p.z), thick: look.thick,
                     y0: min(a.p.y, b.p.y) - 0.2, y1: max(a.p.y, b.p.y) + 0.95))
    }

    /// A wall's cross-section where one length meets the next.
    private struct WallEnd {
        /// The ground at its middle, and the road's right there.
        var p: SIMD3<Float>
        var r: SIMD3<Float>
        var feet: [SIMD3<Float>]
        var tops: [SIMD3<Float>]
        var colour: SIMD3<Float>
        /// Built square where the run ends here, rather than fallen.
        var square: Bool
    }

    /// Four faces and a top between a ring of four corners and the ring over it, in `MeshData.box`'s order (far left, far
    /// right, near right, near left, seen along the road), each face wound as a box's.
    static func block(_ m: inout MeshData, lo: [SIMD3<Float>], hi: [SIMD3<Float>], low: [SIMD3<Float>], high: [SIMD3<Float>], uv: SIMD2<Float>,
                      far: Bool = true, near: Bool = true) {
        for (i, j) in [(0, 1), (1, 2), (2, 3), (3, 0)] where (i != 0 || far) && (i != 2 || near) {
            let v0 = m.vertex(lo[i], low[i], uv: uv), v1 = m.vertex(lo[j], low[j], uv: uv)
            let v2 = m.vertex(hi[i], high[i], uv: uv), v3 = m.vertex(hi[j], high[j], uv: uv)
            m.quad(v0, v1, v2, v3)
        }
        let t = [0, 1, 3, 2].map { m.vertex(hi[$0], high[$0], uv: uv) }
        m.quad(t[0], t[1], t[2], t[3])
    }

    /// The cope along a wall's top from one end to the other: stones laid across it end to end, each its own length,
    /// height and shade, its top a little tilted and narrower than its foot. Two that meet share their feet; the taller
    /// one's end shows over the other.
    private static func cope(_ m: inout MeshData, _ look: VergeBook.Walls, from a: WallEnd, to b: WallEnd, uv: SIMD2<Float>, plain: Bool) {
        var rng = SeededRNG(seed: UInt64(Noise.hash(Int32((a.p.x * 8).rounded()), Int32((a.p.z * 8).rounded()), 75)))
        let length = simd_distance(a.p, b.p)
        guard length > 0.05 else { return }
        // Where each stone ends, as a share of the way along.
        var marks: [Float] = [0]
        if !plain {
            let times = VergeLook.detail.stones
            var run: Float = 0
            while true {
                run += Float.random(in: look.copeLength, using: &rng) * times
                if run > length - look.copeLength.lowerBound * times * 0.7 { break }
                marks.append(run / length)
            }
        }
        marks.append(1)
        // A stone's foot at a mark: the wall's top there, a little proud of its faces and sunk into it.
        func foot(_ t: Float) -> [SIMD3<Float>] {
            // (The ends' own corners as they are, so the next length's meet them exactly.)
            func part(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> SIMD3<Float> { t <= 0 ? p : (t >= 1 ? q : p + (q - p) * t) }
            let out = part(a.r, b.r) * look.proud, sunk = SIMD3<Float>(0, 0.02, 0)
            return [part(a.tops[0], b.tops[0]) - out - sunk, part(a.tops[1], b.tops[1]) + out - sunk]
        }
        let level = (look.copeHeight.lowerBound + look.copeHeight.upperBound) / 2
        var stones: [(start: Float, stop: Float, shade: Float)] = []
        for _ in marks.dropFirst() {
            let h = plain ? level : Float.random(in: look.copeHeight, using: &rng), tilt = plain ? 0 : Float.random(in: -0.18...0.18, using: &rng)
            stones.append((h * (1 + tilt), h * (1 - tilt), plain ? 1 : Float.random(in: look.copeShade, using: &rng)))
        }
        for (k, stone) in stones.enumerated() {
            let t0 = marks[k], t1 = marks[k + 1]
            let f0 = foot(t0), f1 = foot(t1)
            func over(_ f: [SIMD3<Float>], _ h: Float) -> [SIMD3<Float>] {
                let inset = plain ? .zero : (f[1] - f[0]) * 0.06
                return [f[0] + inset + SIMD3(0, h, 0), f[1] - inset + SIMD3(0, h, 0)]
            }
            let h0 = over(f0, stone.start), h1 = over(f1, stone.stop)
            let c0 = (a.colour + (b.colour - a.colour) * t0) * stone.shade, c1 = (a.colour + (b.colour - a.colour) * t1) * stone.shade
            block(&m, lo: [f1[0], f1[1], f0[1], f0[0]], hi: [h1[0], h1[1], h0[1], h0[0]],
                  low: [c1, c1, c0, c0].map { $0 * 0.8 }, high: [c1, c1, c0, c0], uv: uv,
                  far: k == stones.count - 1 || stones[k + 1].start < stone.stop, near: k == 0 || stones[k - 1].stop <= stone.start)
        }
    }

    /// The pier a square end is built up in: bigger stones, upright, a little taller than the wall. `way` runs back along
    /// the wall from its end.
    private static func pier(_ m: inout MeshData, _ look: VergeBook.Walls, _ e: WallEnd, way: SIMD3<Float>, uv: SIMD2<Float>) {
        let deep: Float = 0.42, half = look.thick / 2 + 0.02
        let foot = min(e.feet[0].y, e.feet[1].y), high = e.p.y + look.height + look.pier
        // In the block's order whichever way the wall runs from here: its far side is the way the road goes.
        let ahead = simd_cross(SIMD3(0, 1, 0), e.r)
        let on = simd_dot(ahead, way) > 0
        let farAt = on ? e.p + way * deep : e.p, nearAt = on ? e.p : e.p + way * deep
        func ring(_ h: Float, _ y: Float) -> [SIMD3<Float>] {
            [farAt - e.r * h, farAt + e.r * h, nearAt + e.r * h, nearAt - e.r * h].map { SIMD3($0.x, y, $0.z) }
        }
        let c = e.colour * 1.06
        block(&m, lo: ring(half, foot), hi: ring(half - 0.03, high), low: Array(repeating: c * look.foot, count: 4), high: Array(repeating: c, count: 4), uv: uv)
    }

    /// The loose stones by an end that has fallen: a few of the book's, at the wall's foot and on what's left of it.
    private static func fallen(_ ch: inout Chunk, _ w: WorldModel, _ look: VergeBook.Walls, _ e: WallEnd, way: SIMD3<Float>) {
        // (A stone the size of a fist is never drawn from its most detailed version.)
        guard let stone = ModelLibrary.model(look.stone, exactly: .near) else { return }
        var rng = SeededRNG(seed: UInt64(Noise.hash(Int32((e.p.x * 8).rounded()), Int32((e.p.z * 8).rounded()), 76)))
        for _ in 0..<look.stones {
            let size = Float.random(in: look.stoneSize, using: &rng)
            let q = e.p + way * Float.random(in: -0.35...1.1, using: &rng) + e.r * Float.random(in: -0.5...0.5, using: &rng)
            let turn = Float.random(in: 0...6.28, using: &rng), flat = Float.random(in: 0.6...1, using: &rng)
            RoadsideScenes.put(&ch, stone, .place(SIMD3(q.x, groundY(w, q), q.z), yaw: turn, scale: SIMD3(size, size * flat, size)), tints: [:]) { _, _ in q.y }
        }
    }

    // MARK: Hedges

    /// A length of hedge along the kerb, from the road's frame `f0` to `f1`: the book's bushes close enough to grow into
    /// each other, each on its own ground, its own size and shade by where it stands.
    static func hedge(_ ch: inout Chunk, _ w: WorldModel, _ f0: RoadFrame, _ f1: RoadFrame, side: Float) {
        guard let look = VergeLook.book?.hedge, let plant = plantModel(look.plant) else { return }
        let a = off(f0, side, RouteMap.halfWidth + 2.95), b = off(f1, side, RouteMap.halfWidth + 2.95)
        let n = max(Int((simd_distance(a, b) / look.every).rounded()), 1)
        for k in 0..<n {
            let q = a + (b - a) * ((Float(k) + 0.5) / Float(n))
            let r = spotRoll(q, 81), size = look.size.lowerBound + (look.size.upperBound - look.size.lowerBound) * r
            let tint = look.tints[Int(spotRoll(q, 82) * Float(look.tints.count))]
            // A trimmed hedge is narrower than its bushes grow wild: no wider than what `note` keeps for it.
            let turn: Float = spotRoll(q, 83) < 0.5 ? .pi : 0, shade = 0.9 + 0.2 * spotRoll(q, 84)
            putPlant(&ch, plant, .place(SIMD3(q.x, groundY(w, q) - 0.12, q.z), yaw: yawFacing(f0.d) + turn, scale: SIMD3(size * 0.5, size, size)),
                     tint: tint * shade)
        }
        let ya = groundY(w, a), yb = groundY(w, b)
        ch.note(.run(.street, "hedge", from: SIMD2(a.x, a.z), to: SIMD2(b.x, b.z), thick: 1.1, y0: min(ya, yb) - 0.2, y1: max(ya, yb) + 1.5))
    }
}
