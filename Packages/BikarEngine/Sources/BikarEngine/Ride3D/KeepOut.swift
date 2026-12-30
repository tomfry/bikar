import Foundation
import simd
import BikarCore
import BikarModelKit

/// The ground nobody stands on beside the roads: everything solid the ride builds there that a chunk doesn't note as it
/// places it (`Chunk.solids`), wherever it was built: in another chunk, beside another road, from the map's own files.
/// Each builder says what ground it takes, by the measures it builds with: the avalanche galleries (`galleryGround`), the
/// warp tunnels and the island's bridges (`spanGround`), the overpasses where a lap crosses itself (`overpassGround`),
/// the map's own placements (props.json: `MapPlacements.ground`), its set pieces (`SetPieces.ground`) and the models its
/// landmark book places (`PlacedModels.ground`). The crowd keeps out of it as it keeps out of what its own chunk has
/// placed (`RouteDressing.crowdZone`), so nobody stands in a gallery's wall, on a span, in a parapet or in a crate.
/// Worked out once per world, from any thread.
struct KeepOut: Sendable {
    /// Footprints by 8 m cell, each in every cell it reaches.
    private var cells: [SIMD2<Int32>: [Footprint]] = [:]
    /// How many footprints it holds.
    private(set) var count = 0
    private static let cell: Float = 8
    private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down))) }

    var isEmpty: Bool { cells.isEmpty }

    mutating func add(_ f: Footprint) {
        var lo = f.centre - SIMD2(repeating: f.radius), hi = f.centre + SIMD2(repeating: f.radius)
        if !f.circle {
            let c = f.corners
            lo = c.dropFirst().reduce(c[0]) { simd_min($0, $1) }
            hi = c.dropFirst().reduce(c[0]) { simd_max($0, $1) }
        }
        let a = Self.key(lo), b = Self.key(hi)
        guard b.x - a.x < 64, b.y - a.y < 64 else { return }
        for j in a.y...b.y { for i in a.x...b.x { cells[SIMD2(i, j), default: []].append(f) } }
        count += 1
    }

    /// What of it something with footprint `f` would stand in, if anything.
    func first(_ f: Footprint) -> Footprint? {
        guard !cells.isEmpty else { return nil }
        let a = Self.key(f.centre - SIMD2(repeating: f.radius)), b = Self.key(f.centre + SIMD2(repeating: f.radius))
        for j in a.y...b.y {
            for i in a.x...b.x {
                if let hit = cells[SIMD2(i, j)]?.first(where: { $0.overlaps(f) }) { return hit }
            }
        }
        return nil
    }

    /// Whether something with footprint `f` would stand in any of it.
    func blocks(_ f: Footprint) -> Bool { first(f) != nil }

    /// A person standing with footprint `f`, from the knee up: what's underfoot (a quay's top, a floor, a step) is
    /// ground to stand on, not in the way.
    static func body(_ f: Footprint) -> Footprint {
        var b = f
        b.y0 = min(f.y0 + knee, f.y1)
        return b
    }

    // MARK: The world's

    private static let cache = LockedBox<(key: String, keep: KeepOut)?>(nil)
    /// One world's is worked out once, however many chunks ask for it at the same moment.
    private static let working = NSLock()

    /// `-bikar-crowd-anywhere` has the crowd keep out of the street's lamps and signs and nothing else (no record, no
    /// moving to clear ground), to see what it changes; so does `BIKAR_CROWD_ANYWHERE` in the environment, for a test
    /// run (`TEST_RUNNER_BIKAR_CROWD_ANYWHERE=1` with xcodebuild).
    static let enabled = !ProcessInfo.processInfo.arguments.contains("-bikar-crowd-anywhere")
        && ProcessInfo.processInfo.environment["BIKAR_CROWD_ANYWHERE"] == nil

    /// The world's: worked out once and kept for the latest world (any thread).
    static func of(_ w: WorldModel) -> KeepOut {
        guard enabled else { return KeepOut() }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.keep }
        working.lock()
        defer { working.unlock() }
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.keep }
        let t0 = Date()
        let keep = make(w)
        if LaunchFlags.perf { print(String(format: "[keep-out] %d footprints in %.0f ms", keep.count, Date().timeIntervalSince(t0) * 1000)) }
        cache.withLock { $0 = (w.key, keep) }
        return keep
    }

    static func make(_ w: WorldModel) -> KeepOut {
        var keep = KeepOut()
        let roads = RouteDressing.roads(w)
        let galleries = !(RouteDressing.structures(w.design)?.galleries ?? []).isEmpty
        // Each road as `RouteDressing.roadside` walks it, chunk by chunk in 2 m steps: a warp tunnel, else a bridge between
        // islands, else a gallery.
        for road in roads {
            var a = 0.0
            while a < road.line.length {
                let b = min(a + RouteDressing.chunkLength, road.line.length)
                let covered = galleries ? RouteDressing.Galleries(w, road, a, b) : nil
                var s = a
                while s < b {
                    defer { s += 2 }
                    if w.inSpan(road.line.position(s), within: 24) {
                        if RouteDressing.tube(w, road, s) != nil {
                            for f in RouteDressing.spanGround(w, road, s, "tunnel") { keep.add(f) }
                            continue
                        }
                        if RouteDressing.span(w, road, s) != nil {
                            for f in RouteDressing.spanGround(w, road, s, "bridge") { keep.add(f) }
                            continue
                        }
                    }
                    if let hill = covered?.side(s) {
                        for f in RouteDressing.galleryGround(w, road, s, hill: hill) { keep.add(f) }
                    }
                }
                a = b
            }
        }
        // The overpasses where the lap flies over itself (`RouteDressing.events`, on the main road).
        if let main = roads.first(where: { $0.id == -1 }) {
            let len = main.line.length
            for x in w.route.crossings where x.isBridge {
                var s = x.highS
                if w.route.wraps, len > 0 { s = s.truncatingRemainder(dividingBy: len); if s < 0 { s += len } }
                for f in RouteDressing.overpassGround(w, main, s, half: x.deckHalf) { keep.add(f) }
            }
        }
        for f in MapPlacements.ground(w) { keep.add(f) }
        for f in SetPieces.ground(w) { keep.add(f) }
        for f in PlacedModels.make(w)?.ground(w) ?? [] { keep.add(f) }
        return keep
    }

    // MARK: What a model takes

    /// A piece of what a model takes, in its own frame: what of one 0.5 m square its faces cover (x, z), and a band of
    /// heights they fill there (a square under a lamp on a post has two: the post's, and the lamp's above it).
    struct Square: Sendable {
        var lo: SIMD2<Float>
        var hi: SIMD2<Float>
        var y0: Float
        var y1: Float
        var mid: SIMD2<Float> { (lo + hi) / 2 }
    }

    static let square: Float = 0.5
    /// A person is in the way of what fills the heights from their knee to the top of their head (`body`): a wall, a
    /// post, a crate, a trunk, a bush, a lamp or a branch at head height; not what's underfoot (a floor, a kerb, a quay's
    /// top), nor what's overhead.
    static let knee: Float = 0.45
    /// Bands closer than this are one: a crate on a pallet is one thing.
    private static let gap: Float = 0.3
    /// What's kept of a model, by its height above the ground under each square of it: what a person standing there,
    /// or a little up or down a slope, could stand in (a tree's crown reaches out over the bank above it).
    static let kept: ClosedRange<Float> = 0.15...5

    private static let modelSquares = LockedBox<[String: [Square]]>([:])

    /// The squares a model takes, in its own frame (its parts at their pivots), its ground at y 0: every band of every
    /// face's square, whatever its height (a copy keeps what's within `kept` of the ground where it stands). Worked out
    /// once per model.
    static func squares(_ ref: String) -> [Square] {
        if let hit = modelSquares.withLock({ $0[ref] }) { return hit }
        guard let model = ModelLibrary.model(ref) else { return [] }
        var meshes: [MeshData] = []
        for part in model.parts {
            for piece in part.pieces where solid(piece.look) {
                var m = piece.mesh
                if part.pivot != .zero { for i in m.positions.indices { m.positions[i] += part.pivot } }
                meshes.append(m)
            }
        }
        let out = squares(meshes, ground: nil)
        modelSquares.withLock { $0[ref] = out }
        return out
    }

    /// Whether the crowd could reach a spot on the ground: within its furthest row of a road.
    static func reachable(_ w: WorldModel) -> (SIMD2<Float>) -> Bool {
        { p in w.index.nearest(p, within: RouteMap.halfWidth + 7.5) != nil }
    }

    /// Whether faces drawn this way are solid: not light, a lamp's place or a halo, nor a flag's cloth.
    private static func solid(_ look: ModelMaterials.Look) -> Bool {
        switch look {
        case .light, .halo, .lamplight, .flutter: false
        default: true
        }
    }

    /// The squares `meshes` take (in their frame): every 0.5 m square within a little of a face, and the bands of
    /// heights its faces fill there. With `ground` (meshes in the world's frame), only the bands within `kept` of the
    /// ground under each square.
    static func squares(_ meshes: [MeshData], ground: ((SIMD2<Float>) -> Float)?) -> [Square] {
        var taken: [SIMD2<Int32>: [Square]] = [:]
        var grounds: [SIMD2<Int32>: Float] = [:]
        let q = square
        for m in meshes {
            let n = m.indices.count / 3
            for t in 0..<n {
                let a = m.positions[Int(m.indices[3 * t])], b = m.positions[Int(m.indices[3 * t + 1])], c = m.positions[Int(m.indices[3 * t + 2])]
                let lo = min(a.y, b.y, c.y), hi = max(a.y, b.y, c.y)
                let a2 = SIMD2(a.x, a.z), b2 = SIMD2(b.x, b.z), c2 = SIMD2(c.x, c.z)
                let box0 = simd_min(simd_min(a2, b2), c2), box1 = simd_max(simd_max(a2, b2), c2)
                let i0 = Int32((box0.x / q).rounded(.down)), i1 = Int32((box1.x / q).rounded(.down))
                let j0 = Int32((box0.y / q).rounded(.down)), j1 = Int32((box1.y / q).rounded(.down))
                guard i1 - i0 < 400, j1 - j0 < 400 else { continue }
                let big = i1 - i0 > 1 || j1 - j0 > 1
                for j in j0...j1 {
                    for i in i0...i1 {
                        let k = SIMD2(i, j)
                        let cell0 = SIMD2(Float(i), Float(j)) * q, cell1 = cell0 + q
                        let mid = cell0 + q / 2
                        // A big face only where it passes over the square (a long wall's diagonal, not its whole box).
                        if big, distance(mid, a2, b2, c2) > q * 0.72 { continue }
                        if let ground {
                            let g: Float
                            if let hit = grounds[k] { g = hit } else { g = ground(mid); grounds[k] = g }
                            guard hi > g + kept.lowerBound, lo < g + kept.upperBound else { continue }
                        }
                        // What of the square it covers: its own box, cut to the square; one band with any it meets.
                        var band = Square(lo: simd_max(box0, cell0), hi: simd_min(box1, cell1), y0: lo, y1: hi)
                        var list = taken[k] ?? []
                        list.removeAll { other in
                            guard other.y0 < band.y1 + gap, band.y0 < other.y1 + gap else { return false }
                            band = Square(lo: simd_min(band.lo, other.lo), hi: simd_max(band.hi, other.hi),
                                          y0: min(band.y0, other.y0), y1: max(band.y1, other.y1))
                            return true
                        }
                        list.append(band)
                        taken[k] = list
                    }
                }
            }
        }
        return taken.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.flatMap { taken[$0]!.sorted { $0.y0 < $1.y0 } }
    }

    /// How far `p` is from the triangle `a`, `b`, `c` (on the ground): 0 inside it.
    private static func distance(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
        let d1 = cross(b - a, p - a), d2 = cross(c - b, p - b), d3 = cross(a - c, p - c)
        let area = abs(cross(b - a, c - a))
        if area > 1e-6, (d1 >= 0 && d2 >= 0 && d3 >= 0) || (d1 <= 0 && d2 <= 0 && d3 <= 0) { return 0 }
        func seg(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float {
            let d = v - u
            let t = min(max(simd_dot(p - u, d) / max(simd_dot(d, d), 1e-9), 0), 1)
            return simd_distance(p, u + d * t)
        }
        return min(seg(a, b), seg(b, c), seg(c, a))
    }

    /// The footprints of a model's squares where `point` puts its frame's points in the world: a copy turned and sized
    /// where it stands, a segment bent along the road. Each square keeps its size, `scale` times, turned as the model is
    /// there. Only the squares `near` says the crowd could reach, and with `ground`, only the bands within `kept` of the
    /// ground under them.
    static func footprints(_ squares: [Square], _ system: Footprint.System, _ kind: String, scale: Float,
                           ground: ((SIMD2<Float>) -> Float)? = nil, near: (SIMD2<Float>) -> Bool = { _ in true },
                           point: (SIMD3<Float>) -> SIMD3<Float>) -> [Footprint] {
        squares.compactMap { sq in
            let foot = point(SIMD3(sq.mid.x, 0, sq.mid.y))
            guard near(SIMD2(foot.x, foot.z)) else { return nil }
            let base = point(SIMD3(sq.mid.x, sq.y0, sq.mid.y)), top = point(SIMD3(sq.mid.x, sq.y1, sq.mid.y))
            let y0 = min(base.y, top.y), y1 = max(base.y, top.y)
            if let ground {
                let g = ground(SIMD2(foot.x, foot.z))
                if y1 < g + kept.lowerBound || y0 > g + kept.upperBound { return nil }
            }
            // The way the model's own z runs here (a footprint's z runs along (sin yaw, cos yaw)).
            let ahead = point(SIMD3(sq.mid.x, 0, sq.mid.y + 0.1)) - foot
            let yaw = simd_length(SIMD2(ahead.x, ahead.z)) > 1e-6 ? atan2(ahead.x, ahead.z) : 0
            let size = (sq.hi - sq.lo) * scale
            // Ground kept clear, nothing built: an oblong, not a box (`Footprint.oblong`).
            return .oblong(system, kind, SIMD3(foot.x, y0, foot.z), SIMD3(max(size.x, 0.05), y1 - y0, max(size.y, 0.05)), yaw: yaw)
        }
    }
}

// MARK: - The roads' structures

extension RouteDressing {
    /// The ground between `o0` and `o1` metres across the road (to its right; negative, its left) from frame `f` to
    /// frame `g`: an oblong over all four corners, and `pad` metres more either way along the road.
    static func across(_ f: RoadFrame, _ g: RoadFrame, from o0: Float, to o1: Float, y0: Float, y1: Float, _ kind: String,
                       pad: Float = 0.1) -> Footprint {
        func at(_ fr: RoadFrame, _ o: Float) -> SIMD2<Float> { SIMD2(fr.p.x, fr.p.z) + fr.r * o }
        let a = (at(f, o0) + at(g, o0)) / 2, b = (at(f, o1) + at(g, o1)) / 2
        let along = max(simd_distance(at(f, o0), at(g, o0)), simd_distance(at(f, o1), at(g, o1)))
        return .run(.structure, kind, from: a, to: b, thick: along + 2 * pad, y0: y0, y1: y1)
    }

    /// The ground one 2 m step of a warp tunnel or a bridge between islands takes from `s` (`warpTunnel`, `viaductStep`):
    /// its tube, or its deck, parapets and the refuges over its piers; and either side, the sea or the drop under it,
    /// where there's nothing to stand on (not where it comes ashore, with the ground beside it at the road's level).
    static func spanGround(_ w: WorldModel, _ road: Road, _ s: Double, _ kind: String) -> [Footprint] {
        let hw = RouteMap.halfWidth
        let f = road.frame(s), g = road.frame(min(s + 2, road.line.length))
        // (A tunnel's to the foot of the bank against it: `tubeShell`.)
        let bank = kind == "tunnel" ? VergeLook.book?.tunnels.out ?? 0 : 0
        let deck = max(hw + 2.8, bank), reach = hw + 7, top = max(f.p.y, g.p.y) + 9
        var out = [across(f, g, from: -deck, to: deck, y0: -10_000, y1: top, kind)]
        for side: Float in [-1, 1] {
            let open = [f, g].contains { fr in
                let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (side * (hw + 5))
                let h = w.ground(q.x, q.z).h
                return h < fr.p.y - 1 || h < (w.waterLevel ?? -.greatestFiniteMagnitude) + 0.2
            }
            if open { out.append(across(f, g, from: side * deck, to: side * reach, y0: -10_000, y1: top, kind)) }
        }
        return out
    }

    /// The ground an overpass takes (`overpass`, its deck `half` either way from `s`): the deck, its parapets and the air
    /// beside them, down to the girder's foot, or to the ground where the approach is low and walled.
    static func overpassGround(_ w: WorldModel, _ road: Road, _ s: Double, half: Float) -> [Footprint] {
        let reach = RouteMap.halfWidth + 7, edge = RouteMap.halfWidth + 1.3
        var out: [Footprint] = []
        var t = max(s - Double(half), 0)
        let end = min(s + Double(half), road.line.length)
        while t < end - 0.01 {
            let t1 = min(t + 3, end)
            let f = road.frame(t), g = road.frame(t1)
            var lowest = Float.greatestFiniteMagnitude
            for fr in [f, g] {
                for sd: Float in [-1, 1] {
                    let e = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (sd * edge)
                    lowest = min(lowest, w.ground(e.x, e.z).h)
                }
            }
            let deck = min(f.p.y, g.p.y)
            let foot = deck - lowest < 6 ? lowest - 0.5 : deck - 1.6
            out.append(across(f, g, from: -reach, to: reach, y0: foot, y1: max(f.p.y, g.p.y) + 1.2, "overpass"))
            t = t1
        }
        return out
    }
}

// MARK: - The map's own

extension MapPlacements {
    /// The ground the map's own placements take near its roads (props.json: `KeepOut`): each model's squares where the
    /// copy stands, or bent along the road; a scene's pieces; a billboard on its stand. Not the copies of the map's moving
    /// models (life.json's `moving`), which walk about.
    static func ground(_ w: WorldModel) -> [Footprint] {
        let placed = Self.plan(w)
        guard let content = placed.content, !placed.copies.isEmpty else { return [] }
        let moving = MapLife.movingModels(w.design)
        let hw = RouteMap.halfWidth
        // Only what's within the crowd's reach of a road.
        func near(_ p: SIMD2<Float>, _ r: Float) -> Bool { w.index.nearest(p, within: hw + 8 + r) != nil }
        let reachable = KeepOut.reachable(w)
        let under: (SIMD2<Float>) -> Float = { p in w.ground(p.x, p.y).h }
        func reach(_ squares: [KeepOut.Square]) -> Float { squares.reduce(0) { max($0, simd_length($1.mid)) } + 1 }
        var out: [Footprint] = []
        for c in placed.copies {
            switch c.thing {
            case .model(let name):
                let r = Self.ref(name, content)
                guard !moving.contains(r) else { continue }
                let squares = KeepOut.squares(r)
                guard !squares.isEmpty else { continue }
                if let b = c.bend, let model = ModelLibrary.model(r) {
                    let box = model.bounds
                    out += KeepOut.footprints(squares, .placed, name, scale: c.scale, ground: under, near: reachable) { v in
                        bentPoint(v, road: w.route.main, bend: b, z: box.lo.z...box.hi.z, scale: c.scale, lift: c.lift)
                    }
                } else {
                    guard near(c.at, reach(squares) * c.scale) else { continue }
                    let (at, yaw) = HouseSeating.entrance(r, at: c.at, yaw: c.yaw, scale: c.scale, w)
                    let t = simd_float4x4.place(SIMD3(at.x, HouseSeating.height(r, at: at, yaw: yaw, scale: c.scale, w).y + c.lift, at.y), yaw: yaw, scale: c.scale)
                    out += KeepOut.footprints(squares, .placed, name, scale: c.scale, ground: under, near: reachable) { v in let q = t * SIMD4(v, 1); return SIMD3(q.x, q.y, q.z) }
                }
            case .scene(let name):
                guard let scene = content.scenes[name] else { continue }
                let base = w.ground(c.at.x, c.at.y).h + c.lift
                let cs = cos(c.yaw), sn = sin(c.yaw)
                for p in scene.pieces {
                    // As `add` stands each piece.
                    let lx = Float(p.at.x) * c.scale, lz = Float(p.at.y) * c.scale
                    let q = c.at + SIMD2<Float>(lx * cs + lz * sn, lz * cs - lx * sn)
                    let r = Self.ref(p.model, content)
                    guard !moving.contains(r) else { continue }
                    let squares = KeepOut.squares(r)
                    let scale = c.scale * Float(p.scale)
                    guard !squares.isEmpty, near(q, reach(squares) * scale) else { continue }
                    let y = (p.flat ? base : HouseSeating.height(r, at: q, yaw: c.yaw - Float(p.yaw * .pi / 180), scale: scale, w).y + c.lift) + Float(p.lift) * c.scale
                    let t = simd_float4x4.place(SIMD3(q.x, y, q.y), yaw: c.yaw - Float(p.yaw * .pi / 180), scale: scale)
                    out += KeepOut.footprints(squares, .placed, p.model, scale: scale, ground: under, near: reachable) { v in let q = t * SIMD4(v, 1); return SIMD3(q.x, q.y, q.z) }
                }
            case .billboard(let b):
                // On its own legs: the board's width, from the ground to its top. On a wall or a bridge, the wall's.
                guard b.mount == .stand, near(c.at, Float(b.size.x) * c.scale) else { continue }
                let y = w.ground(c.at.x, c.at.y).h
                out.append(.oblong(.placed, "billboard", SIMD3(c.at.x, y, c.at.y),
                                   SIMD3(Float(b.size.x) * c.scale, c.lift + Float(b.size.y) * c.scale, 0.6), yaw: c.yaw))
            }
        }
        return out
    }
}

extension SetPieces {
    /// The ground the world's set pieces take near its roads (`KeepOut`): the squares under each one's faces, by the
    /// ground under each (its parts stand on their own ground: `stand`).
    static func ground(_ w: WorldModel) -> [Footprint] {
        var out: [Footprint] = []
        for piece in plan(w).pieces {
            let t = piece.transform
            var meshes = [piece.kit.props, piece.kit.windows, piece.kit.glow, piece.kit.animated, piece.kit.water, piece.falls]
            meshes += piece.kit.textured.keys.sorted().compactMap { piece.kit.textured[$0] }
            // In the world's frame, so each square is judged by the ground under it.
            let world = meshes.map { m in
                var m = m
                for i in m.positions.indices { let q = t * SIMD4(m.positions[i], 1); m.positions[i] = SIMD3(q.x, q.y, q.z) }
                return m
            }
            let near = world.contains { m in
                stride(from: 0, to: m.positions.count, by: 97).contains { i in
                    w.index.nearest(SIMD2(m.positions[i].x, m.positions[i].z), within: RouteMap.halfWidth + 40) != nil
                }
            }
            guard near else { continue }
            let squares = KeepOut.squares(world) { p in w.ground(p.x, p.y).h }
            out += KeepOut.footprints(squares, .landmark, piece.name, scale: 1, near: KeepOut.reachable(w)) { $0 }
        }
        return out
    }
}

extension PlacedModels {
    /// The ground the models the map's landmark book places take (`KeepOut`), by the ground under each square.
    func ground(_ w: WorldModel) -> [Footprint] {
        var out: [Footprint] = []
        for item in items {
            guard let model = ModelLibrary.model(item.ref) else { continue }
            var sink = ModelLibrary.Sink()
            model.add(to: &sink, item.transform)
            let meshes = [sink.props, sink.windows, sink.glow, sink.animated, sink.water, sink.boards] + sink.textured.keys.sorted().compactMap { sink.textured[$0] }
            let squares = KeepOut.squares(meshes) { p in w.ground(p.x, p.y).h }
            out += KeepOut.footprints(squares, .landmark, item.ref, scale: 1, near: KeepOut.reachable(w)) { $0 }
        }
        return out
    }
}
