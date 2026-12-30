import Foundation
import simd
import BikarCore
import BikarModelKit

/// The roadside's country props, each drawn from its model file: rovers on Mars, light-cycles at the Neon Quarter's
/// kerbs, a walkers' cairn, a boat drawn up on the shingle, a forester's cabin, a hide on its legs, a fallen trunk, a
/// row of beehives; and the generators that lay out what follows the ground and the roads (a vineyard's rows, bales in a
/// field, sea stacks off a coast), placing their pieces from files. A map's viewpoints and picnic spots are its own
/// (`viewpoints.json`: which model, and the places its board points to); a map without one has none.
///
/// Each takes a fixed number of draws from the roadside's dice, some of them unused (spare ones for a cairn's stones, a
/// rock's): the roadside is laid out from one seeded sequence, so changing how many a prop takes would move everything
/// after it in the chunk.
extension RouteDressing {
    private static func lin(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// A frame at `p` turned by `yaw`: x across, z along (forward is −z, as the roads run).
    private struct PropFrame {
        let p: SIMD3<Float>
        let cs: Float
        let sn: Float
        init(_ p: SIMD3<Float>, yaw: Float) { self.p = p; cs = cos(yaw); sn = sin(yaw) }
        func at(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { p + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        var right: SIMD3<Float> { SIMD3(cs, 0, -sn) }
        var along: SIMD3<Float> { SIMD3(sn, 0, cs) }
    }

    /// How far from the road a thing of the country's is drawn in its far version, metres (`putModel`).
    static let farFrom: Float = 40

    /// A model copied into the chunk's meshes at `t`: its lit, glowing, swaying and window faces, its halos and light,
    /// and the lamps it lights the road from; its `stand` parts and `drape` faces on the ground (`ground`: world x, z).
    /// `out` is how far from the road's middle it stands: the riders never come nearer, so past `farFrom` it's the far
    /// version (where the model has one), and never the most detailed one, which is for what stands by the riders.
    static func putModel(_ ch: inout Chunk, _ ref: String, _ t: simd_float4x4, out: Float? = nil, tints: [String: SIMD3<Float>] = [:],
                         ground: ((Float, Float) -> Float)? = nil) {
        let far = out.map { $0 > farFrom } ?? false ? ModelLibrary.model(ref, exactly: .far) : nil
        guard let model = far ?? (out == nil ? ModelLibrary.model(ref) : ModelLibrary.model(ref, exactly: .near)) else { return }
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, t, tints: tints, ground: ground)
        ch.props.append(sink.props)
        ch.glow.append(sink.glow)
        ch.animated.append(sink.animated)
        ch.windows.append(sink.windows)
        ch.halos.append(sink.halos)
        ch.pools.append(sink.pools)
        ch.boards.append(sink.boards)
        // Lit, without texture coordinates (in a lit mesh they'd read as the shaders' flags); a projected texture's faces
        // keep theirs (ModelTextures).
        for (key, m) in sink.textured where ModelTextures.isProjected(key) { ch.textured[key, default: MeshData()].append(m) }
        for var m in [sink.water, sink.falls, sink.screens] + sink.textured.filter({ !ModelTextures.isProjected($0.key) }).map(\.value) {
            m.uvs = Array(repeating: .zero, count: m.positions.count)
            ch.props.append(m)
        }
        ch.lamps += sink.lamps
    }

    // MARK: Mars

    /// A six-wheeled science rover at `p` (on the ground under its middle), facing `yaw`; each wheel on the dust where
    /// it stands (`ground`), its tracks in the dust behind it (`base:mars-rover`).
    static func marsRover(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, ground: @escaping (SIMD3<Float>) -> Float) {
        ch.note(.box(.country, "rover", p, SIMD3(2.9, 2.4, 3.3), yaw: yaw))
        putModel(&ch, "base:mars-rover", .place(p, yaw: yaw), out: RouteMap.halfWidth + 9) { x, z in ground(SIMD3(x, 0, z)) }
    }

    /// A small rover, a solar-topped box on six little wheels (`base:mars-rover-small`), on the ground at `p`.
    static func smallRover(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, ground: (SIMD3<Float>) -> Float) {
        let base = SIMD3(p.x, ground(p), p.z)
        ch.note(.box(.country, "rover", base, SIMD3(0.8, 0.85, 0.9), yaw: yaw))
        putModel(&ch, "base:mars-rover-small", .place(base, yaw: yaw), out: RouteMap.halfWidth + 6)
    }

    // MARK: Neon Quarter

    /// The light-cycles' colours and their models.
    static let lightCycles: [UInt32: String] = [0x22E4FF: "base:light-cycle-cyan", 0xFF2E88: "base:light-cycle-magenta", 0xFF8A3D: "base:light-cycle-orange"]

    /// A light-cycle parked at the kerb at `p` (the road's height), in one of its colours (`lightCycles`).
    static func lightCycle(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, hue: UInt32) {
        ch.note(.box(.country, "lightCycle", p, SIMD3(0.5, 1.3, 3.4), yaw: yaw))
        putModel(&ch, lightCycles[hue] ?? "base:light-cycle-cyan", .place(p, yaw: yaw), out: RouteMap.halfWidth)
    }

    // MARK: The country

    /// Which side of the road at `f` a vineyard goes on, `preferred` first: a field of vines if there's one either side,
    /// else a pasture, a hayfield or ploughed ground (never a crop, an olive grove or a wood); nil for none, or outside the
    /// Mediterranean country.
    static func vineyardSide(_ w: WorldModel, _ f: RoadFrame, preferred: Float) -> Float? {
        guard w.flavour(SIMD2(f.p.x, f.p.z)) ?? .mediterranean == .mediterranean else { return nil }
        let crops = [preferred, -preferred].map { side in
            let q = off(f, side, RouteMap.halfWidth + 20, along: 8)
            return (side: side, crop: w.fieldPlot(q.x, q.z).crop)
        }
        return (crops.first { $0.crop == .vineyard } ?? crops.first { [.pasture, .hay, .ploughed].contains($0.crop) })?.side
    }

    /// Rows of vines on posts and wire running away from the road (`line` at `s`; none for a vineyard on its own), the
    /// hills' crop, as Base/verges.json's `vines` has them: each post on the ground where it stands, the wires and the
    /// leaf along them between two posts following it. Each row stops short of another road and its roadside, of a village
    /// and of a town, of the shore, a lake or a wood, and where the ground gets too steep to work; and a vineyard with too
    /// few rows left to be one isn't planted.
    static func vineyard(_ ch: inout Chunk, _ w: WorldModel, line: Int = .min, s: Double = 0, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        guard let look = VergeLook.book?.vines, let leaf = plantModel(look.plant) else { return }
        // In full only at the end by the road: there are hundreds of them, and the rows run away from it.
        let light = ModelLibrary.model(look.plant, .far) ?? leaf, close: Float = 6
        let hw = RouteMap.halfWidth
        let wire = lin(0x9A9A9A)
        let r3 = SIMD3(f.r.x, 0, f.r.y), d3 = SIMD3(f.d.x, 0, f.d.y)
        // Clear of the telegraph poles at hw + 5 on the left (`pole`).
        let first = hw + (side < 0 ? 7 : 5.6)
        var rows: [(start: SIMD3<Float>, reach: Float)] = []
        for row in 0..<look.rows {
            let start = f.p + r3 * side * first + d3 * (Float(row) * look.row)
            // Only as far as the next road; and the rows' ends are a little ragged.
            var reach = look.length - 5 * spotRoll(start, 91)
            var probe: Float = 0, last: Float?
            while probe <= reach {
                let q = start + r3 * side * probe, q2 = SIMD2(q.x, q.z)
                let g = w.ground(q.x, q.z)
                let steep = last.map { abs(g.h - $0) > 2 * 0.7 } ?? false
                last = g.h
                // Short of another road and its roadside (its walls, poles and farmland cottages stand up to hw + 15.5
                // out, built with that road's chunk, which knows nothing of these rows), of a village (whose houses
                // stand further back still) and of the town.
                if steep || w.index.nearest(q2, within: hw + 4) != nil || w.index.otherRoad(q2, within: hw + 16, line: line, s: Float(s)) != nil
                    || w.nearVillage(q2, margin: 20) || w.dominant(g.weights) == .city || !dry(w, q2, shore: 25, above: 3)
                    || w.fieldPlot(q.x, q.z).crop == .wood { reach = probe - 2; break }
                probe += 2
            }
            rows.append((start, reach))
        }
        guard rows.filter({ $0.reach >= 15 }).count >= min(4, look.rows) else { return }
        for (start, reach) in rows where reach > 6 {
            let end = start + r3 * side * reach
            ch.note(.run(.country, "vines", from: SIMD2(start.x, start.z), to: SIMD2(end.x, end.z), thick: 0.45, y0: f.p.y - 2, y1: f.p.y + 4))
            var last: SIMD3<Float>?
            var t: Float = 0
            while t <= reach {
                let q = start + r3 * side * t
                let g = SIMD3(q.x, w.ground(q.x, q.z).h, q.z)
                putModel(&ch, look.post, .place(g), out: first + t)
                if let l = last {
                    ch.props.beam(l + SIMD3(0, 1.5, 0), g + SIMD3(0, 1.5, 0), width: 0.015, wire)
                    ch.props.beam(l + SIMD3(0, 0.9, 0), g + SIMD3(0, 0.9, 0), width: 0.015, wire)
                    // The vines: plants grown into each other along the wire, following it up the slope, none quite the
                    // same height or green.
                    for k in 0..<look.plants {
                        let v = l + (g - l) * ((Float(k) + 0.5) / Float(look.plants))
                        let size = 1 + look.vary * (2 * spotRoll(v, 92) - 1)
                        let tint = look.tints[Int(spotRoll(v, 93) * Float(look.tints.count))] * (0.88 + 0.24 * spotRoll(v, 94))
                        let turn: Float = spotRoll(v, 95) < 0.5 ? .pi : 0, scale = SIMD3(look.size.x, look.size.y * size, look.size.z)
                        putPlant(&ch, simd_distance(v, start) < close ? leaf : light, .place(v + SIMD3(0, look.from, 0), yaw: yawFacing(f.r * side) + turn, scale: scale), tint: tint)
                    }
                }
                last = g
                t += look.bay
            }
        }
    }

    /// Round bales left in a field after the cut (`base:round-bale`, lying on its side), three to six of them scattered
    /// 14 to 60 m out and up to 30 m either way, none on a road, in a wood or in a crop that isn't baled
    /// (`anywhere`: whatever grows there, for a picture of them).
    static func hayBales(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, anywhere: Bool = false,
                         rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let n = Int.random(in: 3...6, using: &rng)
        for _ in 0..<n {
            let o = hw + Float.random(in: 14...60, using: &rng), along = Float.random(in: -30...30, using: &rng)
            let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * o + SIMD3(f.d.x, 0, f.d.y) * along
            let g = w.ground(q.x, q.z).h, q2 = SIMD2(q.x, q.z)
            guard (w.index.nearest(q2, within: hw + 6)?.dist ?? 99) > hw + 5 else { continue }
            // Clear of another road's roadside (its houses and walls stand up to hw + 15.5 out, built with that road's
            // chunk), of a village (its houses stand to its edge and a little beyond) and of the town.
            guard w.index.nearest(q2, within: hw + 17).map({ $0.dist > o - 1 }) ?? true, !w.nearVillage(q2, margin: 20),
                  w.dominant(w.ground(q.x, q.z).weights) != .city else { continue }
            // The bale's axis lies along (cos a, 0, sin a): its own x turned to it.
            let a = Float.random(in: 0...Float.pi, using: &rng)
            guard dry(w, q2, shore: 15, above: 2), anywhere || PlantCountry.bales(w, q2) else { continue }
            ch.note(.round(.country, "hay", SIMD3(q.x, g, q.z), radius: 0.8, height: 1.5))
            putModel(&ch, "base:round-bale", .place(SIMD3(q.x, g, q.z), yaw: -a), out: o)
        }
    }

    /// A walkers' cairn (`base:cairn`), 5 to 9 m off the road.
    static func cairn(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + Float.random(in: 5...9, using: &rng))
        let g = w.ground(q.x, q.z).h
        ch.note(.round(.country, "cairn", SIMD3(q.x, g - 0.1, q.z), radius: 0.6, height: 1.4))
        putModel(&ch, "base:cairn", .place(SIMD3(q.x, g, q.z)), out: hw + 5)
        // Two unused draws a stone, so the rest of the roadside falls the same.
        var r: Float = 0.55
        while r > 0.12 {
            _ = Float.random(in: -0.06...0.06, using: &rng)
            _ = Float.random(in: -0.06...0.06, using: &rng)
            r *= 0.78
        }
    }

    /// A fishing boat pulled up on the shingle, mast and all (`base:beach-boat`, its hull in one of four paints), 9 to
    /// 16 m off the road, above the water.
    static func beachBoat(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + Float.random(in: 9...16, using: &rng))
        let g = w.ground(q.x, q.z).h
        guard g > w.waterLevel ?? -1 else { return }
        let yaw = yawFacing(f.d) + Float.random(in: -0.6...0.6, using: &rng)
        let hull = lin([0xD94A3A, 0x2E6FB8, 0xE8E0C8, 0x3A8A5A][Int.random(in: 0..<4, using: &rng)])
        // On a beach, not in a meadow above one.
        guard onBeach(w, q) else { return }
        ch.note(.box(.country, "boat", SIMD3(q.x, g, q.z), SIMD3(1.8, 4.6, 3.8), yaw: yaw))
        putModel(&ch, "base:beach-boat", .place(SIMD3(q.x, g, q.z), yaw: yaw), out: hw + 9, tints: ["paint": hull])
    }

    /// A bench looking out and a fingerpost beside it (the map's `board`: its model, and the two places its arms
    /// name), facing away from the road.
    static func viewpoint(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float,
                          board: RoadsideBoards.Board, library: String) {
        let hw = RouteMap.halfWidth
        let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + 3.2)
        let g = w.ground(q.x, q.z).h
        let yaw = yawFacing(f.r * -side)
        let fr = PropFrame(SIMD3(q.x, g, q.z), yaw: yaw)
        ch.note(.box(.country, "bench", fr.at(0, 0, -0.05), SIMD3(1.7, 1.0, 0.5), yaw: yaw))
        ch.note(.round(.country, "sign", fr.at(2.2, 0, 0), radius: 0.1, height: 2.4))
        putModel(&ch, ref(board.model, library), .place(SIMD3(q.x, g, q.z), yaw: yaw), out: hw + 3.2)
        // The fingerpost's two arms, a little way along.
        let post = fr.at(2.2, 0, 0)
        ch.banners.append(Banner(art: .flat(board.names[0].uppercased(), nil, fill: 0xF2EEE2, text: 0x1A1A1A), position: post + SIMD3(0, 2.1, 0) + fr.right * 0.7, yaw: yaw + .pi / 2, width: 1.3, height: 0.26))
        ch.banners.append(Banner(art: .flat(board.names[1].uppercased(), nil, fill: 0xF2EEE2, text: 0x1A1A1A), position: post + SIMD3(0, 1.75, 0) - fr.right * 0.7, yaw: yaw - .pi / 2, width: 1.3, height: 0.26))
    }

    // MARK: The forest

    /// A forester's cabin set back in the trees, its porch to the road, with its woodpile, a sawhorse and a lantern on
    /// the porch (`base:forest-cabin`, or `base:forest-cabin-right` on the road's right).
    static func forestCabin(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let out = Float.random(in: 14...22, using: &rng)
        let yaw = yawFacing(f.d) + Float.random(in: -0.3...0.3, using: &rng)
        let ref = side < 0 ? "base:forest-cabin" : "base:forest-cabin-right"
        guard let facts = HouseSeating.facts(ref) else { return }
        // Seated as a house is (`HouseSeating`), as far back from the road as the dice say or, where the slope won't have it
        // there, a little nearer or further in its clearing; none where nowhere will.
        let ground = HouseSeating.Ground(w)
        for o in [out, 14, 18, 22] {
            let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + o)
            guard let seat = HouseSeating.seat(facts, at: SIMD2(q.x, q.z), yaw: yaw, on: ground), seat.low > (w.waterLevel ?? -1e9) + 1 else { continue }
            let fr = PropFrame(SIMD3(q.x, seat.low - 0.3, q.z), yaw: yaw)
            let wd: Float = 6.5, dp: Float = 5.5
            ch.note(.box(.country, "cabin", fr.at(-side * 0.5, 0, 0), SIMD3(wd + 3, seat.y - seat.low + 5.4, dp + 0.6), yaw: yaw))
            ch.note(.box(.country, "cabin", fr.at(0, 0, dp / 2 + 2.6), SIMD3(wd + 2.6, 1.4, 3.4), yaw: yaw))
            let t: simd_float4x4 = .place(SIMD3(q.x, seat.y, q.z), yaw: yaw)
            ch.village.put(ref, t, ground: { w.ground($0, $1).h }, level: seat.y)
            for (ref, t) in HouseSeating.under(facts, seat, t) { ch.village.put(ref, t) }
            return
        }
    }

    /// A picnic table in a clearing with a fire ring and a trail fingerpost (the map's `board`: its model, and the
    /// two trails its arms name), 5 to 8 m off the road; the ring and the post each on their own ground. Without a
    /// board, nothing (its dice still fall).
    static func picnicSpot(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float,
                           board: RoadsideBoards.Board?, library: String, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + Float.random(in: 5...8, using: &rng))
        let yaw = yawFacing(f.d) + Float.random(in: -0.4...0.4, using: &rng)
        guard let board else { return }
        let g = w.ground(q.x, q.z).h
        let fr = PropFrame(SIMD3(q.x, g, q.z), yaw: yaw)
        ch.note(.box(.country, "table", SIMD3(q.x, g, q.z), SIMD3(2.0, 0.8, 1.9), yaw: yaw))
        ch.note(.round(.country, "fire", fr.at(0, 0, 3.0), radius: 0.8, height: 0.4))
        ch.note(.round(.country, "sign", fr.at(-1.8, 0, -1.5), radius: 0.1, height: 2.3))
        putModel(&ch, ref(board.model, library), .place(SIMD3(q.x, g, q.z), yaw: yaw), out: hw + 5) { x, z in w.ground(x, z).h }
        // The trail fingerpost's arms.
        let post = fr.at(-1.8, 0, -1.5)
        let gp = w.ground(post.x, post.z).h
        ch.banners.append(Banner(art: .flat(board.names[0].uppercased(), nil, fill: 0xE8DCC0, text: 0x2A2A1A), position: SIMD3(post.x, gp + 2.0, post.z) + fr.right * 0.65, yaw: yaw + .pi / 2, width: 1.2, height: 0.24))
        ch.banners.append(Banner(art: .flat(board.names[1].uppercased(), nil, fill: 0xE8DCC0, text: 0x2A2A1A), position: SIMD3(post.x, gp + 1.7, post.z) - fr.right * 0.65, yaw: yaw - .pi / 2, width: 1.2, height: 0.24))
    }

    /// A wooden watchtower (a hunters' hide) on four legs, 16 m off the road, its ladder down the road side
    /// (`base:watchtower`, or `base:watchtower-right` on the road's right).
    static func watchtower(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float) {
        let hw = RouteMap.halfWidth
        let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + 16)
        let g = w.ground(q.x, q.z).h
        let yaw = yawFacing(f.d)
        let fr = PropFrame(SIMD3(q.x, g - 0.2, q.z), yaw: yaw)
        ch.note(.box(.country, "tower", fr.at(-side * 0.2, 0, 0), SIMD3(3.4, 9, 2.9), yaw: yaw))
        putModel(&ch, side < 0 ? "base:watchtower" : "base:watchtower-right", .place(SIMD3(q.x, g, q.z), yaw: yaw), out: hw + 16)
    }

    /// A fallen trunk by the road, moss on top and a bracket of fungus (`base:fallen-trunk`: 8 m long, drawn out to
    /// the 6 to 10 m each one is).
    static func fallenTrunk(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + Float.random(in: 4...7, using: &rng))
        let g = w.ground(q.x, q.z).h
        let a = yawFacing(f.d) + Float.random(in: -0.5...0.5, using: &rng)
        let len = Float.random(in: 6...10, using: &rng)
        ch.note(.box(.country, "trunk", SIMD3(q.x, g, q.z), SIMD3(1.0, 1.0, len + 0.8), yaw: a))
        putModel(&ch, "base:fallen-trunk", .place(SIMD3(q.x, g, q.z), yaw: a, scale: SIMD3(1, 1, len / 8)), out: hw + 4)
    }

    /// Three to five beehives in a row at the edge of a wood, 9 m off the road, each its own colour (`base:beehive`).
    static func beehives(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), side: Float, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let colors: [UInt32] = [0xF4EFE2, 0xF4D03A, 0x6FB0D8, 0xE07A3A, 0x8EE07A]
        for k in 0..<Int.random(in: 3...5, using: &rng) {
            let q = f.p + SIMD3(f.r.x, 0, f.r.y) * side * (hw + 9) + SIMD3(f.d.x, 0, f.d.y) * (Float(k) * 1.6 - 3)
            let g = w.ground(q.x, q.z).h
            let yaw = yawFacing(f.d)
            ch.note(.box(.country, "hive", SIMD3(q.x, g, q.z), SIMD3(0.7, 1.15, 0.7), yaw: yaw))
            putModel(&ch, "base:beehive", .place(SIMD3(q.x, g, q.z), yaw: yaw), out: hw + 9, tints: ["paint": lin(colors[k % colors.count])])
        }
    }

    // MARK: Rocks off the coast

    /// A rock's fixed count of draws, the first of them returned, -1…1, to turn the rock by; the rest are unused, so
    /// what comes after falls the same.
    private static func rockDraws(_ rng: inout SeededRNG, jitter: Float) -> Float {
        var first: Float = 0
        for i in 0..<12 {
            let j = Float.random(in: -jitter...jitter, using: &rng)
            if i == 0 { first = j / jitter }
        }
        for _ in 0..<20 { _ = Float.random(in: -0.09...0.09, using: &rng) }
        return first
    }

    /// A rock (`base:sea-rock`) round `centre`, `radius` each way, in `colour` with its top in `top`.
    private static func rock(_ ch: inout Chunk, _ centre: SIMD3<Float>, radius: SIMD3<Float>, _ colour: SIMD3<Float>, top: SIMD3<Float>? = nil,
                             rng: inout SeededRNG, jitter: Float) {
        let turn = rockDraws(&rng, jitter: jitter) * .pi
        putModel(&ch, "base:sea-rock", .place(centre, yaw: turn, scale: radius), out: RouteMap.halfWidth, tints: ["paint": colour, "paint-top": top ?? colour])
    }

    /// Sea stacks off a coast road: one or two columns of rock (`SeaStack`) standing in the water a stone's throw out, tall
    /// enough to see as you ride past, the second smaller, with boulders round their feet and along the shore. Only
    /// where a road runs within a couple of hundred metres of the sea (a map with coasts); the caller spaces them out.
    /// Returns whether it placed any.
    static func seaStacks(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>),
                          rng: inout SeededRNG) -> Bool {
        guard let wl = w.waterLevel else { return false }
        let here = SIMD2(f.p.x, f.p.z)
        let shore = w.shoreDistance(here, limit: 260)
        guard shore > 30, shore < 220 else { return false }
        // Which side the sea is: the side where the shore is nearer.
        let probe: Float = shore + 60
        let left = w.shoreDistance(here - f.r * probe, limit: 400), right = w.shoreDistance(here + f.r * probe, limit: 400)
        guard min(left, right) < -20 else { return false }
        let side: Float = left < right ? -1 : 1
        let out = SIMD2(f.r.x, f.r.y) * side
        let stone = lin(0x857C70), dark = lin(0x5E5850)
        let count = Int.random(in: 2...4, using: &rng)
        // Two at most, the second at 0.6 of its height; the draws of any more are still made.
        var built = 0
        var placed = false
        for k in 0..<count {
            let along = Float(k - count / 2) * Float.random(in: 22...40, using: &rng)
            let reach = shore + Float.random(in: 40...130, using: &rng)
            let q = here + out * reach + f.d * along
            let bed = w.ground(q.x, q.y).h
            // In the water, and clear of every road and bridge.
            guard bed < wl - 1.5, w.index.nearest(q, within: 30) == nil else { continue }
            let height = Float.random(in: 12...34, using: &rng)
            let radius = Float.random(in: 5...10, using: &rng)
            // Unused draws, so the rest of the roadside falls the same.
            for _ in 0..<2 { _ = Float.random(in: -0.08...0.08, using: &rng) }
            for _ in 0..<(Int((wl + height - bed) / (radius * 0.9)) + 2) {
                _ = Float.random(in: 0.85...1.1, using: &rng)
                _ = Float.random(in: 0.8...1.1, using: &rng)
                _ = rockDraws(&rng, jitter: 0.22)
            }
            let stands = built < 2 && w.index.nearest(q, within: 60) == nil
            if stands, let look = VergeLook.book?.stacks {
                SeaStack.add(&ch.props, look, at: q, bed: bed, sea: wl, height: height * (built == 0 ? 1 : 0.6), radius: radius * (built == 0 ? 1 : 0.75),
                             seed: UInt64(Noise.hash(Int32(q.x), Int32(q.y), 951)))
                built += 1
            }
            // Boulders round its foot, breaking the water.
            for _ in 0..<Int.random(in: 2...4, using: &rng) {
                let a = Float.random(in: 0...(2 * .pi), using: &rng), d = radius * Float.random(in: 1.1...1.8, using: &rng)
                let r = Float.random(in: 1.5...3.5, using: &rng)
                if stands {
                    rock(&ch, SIMD3(q.x + cos(a) * d, wl - r * 0.4, q.y + sin(a) * d), radius: SIMD3(r, r * 0.7, r), dark, rng: &rng, jitter: 0.25)
                } else { _ = rockDraws(&rng, jitter: 0.25) }
            }
            placed = placed || stands
        }
        // A few boulders where the land meets the sea, nearer the road.
        if placed {
            for _ in 0..<Int.random(in: 3...6, using: &rng) {
                let q = here + out * (shore + Float.random(in: -6...12, using: &rng)) + f.d * Float.random(in: -60...60, using: &rng)
                guard w.index.nearest(q, within: RouteMap.halfWidth + 4) == nil else { continue }
                let r = Float.random(in: 1.2...3.2, using: &rng)
                rock(&ch, SIMD3(q.x, w.ground(q.x, q.y).h - r * 0.3, q.y), radius: SIMD3(r, r * 0.65, r * 1.2), stone, rng: &rng, jitter: 0.25)
            }
        }
        return placed
    }

    // MARK: A map's viewpoints and picnic spots

    /// A model's reference as a map's folder has it: a bare name is the map's own.
    private static func ref(_ name: String, _ library: String) -> String { name.contains(":") ? name : library + ":" + name }

    private static let boardCache = LockedBox<[String: (RoadsideBoards, String)?]>([:])

    /// The world's map's viewpoints and picnic spots (`viewpoints.json` in its folder) and the library its models go
    /// by; nil for a map without the file (it has none).
    static func boards(_ w: WorldModel) -> (boards: RoadsideBoards, library: String)? {
        let design = w.design
        if let hit = boardCache.withLock({ $0[design.id] }) { return hit.map { ($0.0, $0.1) } }
        var found: (RoadsideBoards, String)?
        if let library = MapPlacements.library(design) {
            var url: URL?
            if let dir = MapPlacements.installedFolder(design.id) {
                url = dir.appendingPathComponent("viewpoints.json")
            } else if let data = design.dataFile {
                url = Bundle.main.url(forResource: "viewpoints", withExtension: "json", subdirectory: "Maps/" + data)
            }
            if let url, let data = try? Data(contentsOf: url) {
                do { found = (try RoadsideBoards.read(data), library) } catch { print("[props] \(library): viewpoints.json doesn't read: \(error)") }
            }
        }
        boardCache.withLock { $0[design.id] = .some(found) }
        return found.map { ($0.0, $0.1) }
    }
}
