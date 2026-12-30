import Foundation
import simd
import BikarCore
import BikarModelKit

/// The railway through a real city, from its data (`CityWorld.rails`, `platforms`): every track on its ballast with
/// its two rails; brick viaducts with an arch in every bay where it's carried high; steel girder spans where it
/// crosses a street or the road you ride; grassy embankments where it's carried a little; station platforms with
/// their canopies. The river crossings themselves are left to the bridges (Grosvenor Bridge and the rest).
extension Landmarks.CityBuild {
    /// The top of the rails (world y) at each point of a line: the ground plus the line's height above it, eased
    /// along the line so it doesn't follow every hump of the street below; over the river, straight from bank to bank.
    static func railTops(_ w: WorldModel, _ city: CityWorld, _ r: CityWorld.Rail) -> [Float] {
        let n = r.line.count
        guard n > 0 else { return [] }
        var top = [Float](repeating: 0, count: n)
        var wet = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let p = r.line[i]
            wet[i] = city.bankDistance(p) < 2
            top[i] = w.ground(p.x, p.y).h + (i < r.rise.count ? r.rise[i] : 0) + Self.railHeight
        }
        if n > 2 {
            for _ in 0..<3 {
                var next = top
                for i in 1..<(n - 1) where !wet[i - 1] && !wet[i] && !wet[i + 1] {
                    next[i] = top[i - 1] * 0.25 + top[i] * 0.5 + top[i + 1] * 0.25
                }
                top = next
            }
        }
        var i = 0
        while i < n {
            guard wet[i] else { i += 1; continue }
            var j = i
            while j < n && wet[j] { j += 1 }
            let a = i - 1, b = j
            for k in i..<j {
                if a >= 0 && b < n {
                    let da = simd_distance(r.line[a], r.line[k]), db = simd_distance(r.line[k], r.line[b])
                    top[k] = top[a] + (top[b] - top[a]) * da / max(da + db, 1e-3)
                } else if a >= 0 {
                    top[k] = top[a]
                } else if b < n {
                    top[k] = top[b]
                }
            }
            i = j
        }
        return top
    }

    /// From the formation (the deck or the ground under the ballast) to the top of the rails.
    static let railHeight: Float = 0.5

    /// How near the ridden road a viaduct's arches are drawn round, with what fills them (`archBay`); further off each is
    /// a dark opening with straight shoulders.
    static let archReach: Float = 90

    static func rails(_ w: WorldModel, _ city: CityWorld, _ look: CityLook, clip: (lo: SIMD2<Float>, hi: SIMD2<Float>)? = nil, _ add: (Landmarks.Kit, Landmarks.Kit, SIMD2<Float>) -> Void) {
        let ballast = look.c("rail.ballast"), sleeperTint = look.c("rail.sleepers"), steel = look.c("rail.steel")
        let brick = look.c("rail.brick"), brickDark = look.c("rail.pier"), coping = look.c("rail.coping"), arch = look.c("rail.arch")
        let deckCol = look.c("rail.deck"), girder = look.c("rail.girder"), girderDark = look.c("rail.girder.dark")
        let bank = look.c("rail.bank"), bankDark = look.c("rail.bank.dark")
        // What its walls are built of (the kit's `build`).
        let brickwork = look.build("rail.brick"), pierwork = look.build("rail.pier"), stonework = look.build("rail.coping")
        let fronts = ArchFronts(look)
        let halfDeck: Float = 2.3, halfBed: Float = 1.55, gauge: Float = 0.72

        // Every raised piece of every line, bucketed, so a track can tell whether another runs alongside it (then
        // the side between them is inside one wide viaduct and gets no wall).
        struct Piece { var a: SIMD2<Float>; var b: SIMD2<Float>; var fa: Float; var fb: Float; var line: Int }
        var tops: [[Float]] = []
        var buckets: [SIMD2<Int32>: [Piece]] = [:]
        func bucket(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 30).rounded(.down)), Int32((p.y / 30).rounded(.down))) }
        for (li, r) in city.rails.enumerated() {
            let t = railTops(w, city, r)
            tops.append(t)
            guard r.line.count >= 2 else { continue }
            for i in 0..<(r.line.count - 1) {
                let pc = Piece(a: r.line[i], b: r.line[i + 1], fa: t[i] - railHeight, fb: t[i + 1] - railHeight, line: li)
                buckets[bucket((pc.a + pc.b) / 2), default: []].append(pc)
            }
        }
        /// Whether another track's formation runs within `r` of `q` at about height `f`.
        func neighbour(_ q: SIMD2<Float>, _ f: Float, line: Int, r: Float) -> Bool {
            let k = bucket(q)
            for dj in -1...1 {
                for di in -1...1 {
                    for pc in buckets[k &+ SIMD2(Int32(di), Int32(dj))] ?? [] where pc.line != line {
                        let ab = pc.b - pc.a
                        let t = min(max(simd_dot(q - pc.a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                        guard simd_distance(q, pc.a + ab * t) < r else { continue }
                        if abs(pc.fa + (pc.fb - pc.fa) * t - f) < 1.3 { return true }
                    }
                }
            }
            return false
        }
        /// What passes under a point: the road you ride, another street, or nothing.
        func under(_ p: SIMD2<Float>) -> (route: Bool, street: Bool) {
            if let hit = w.index.nearest(p, within: RouteMap.halfWidth + 2.5), hit.dist < RouteMap.halfWidth + 2 { return (true, true) }
            if let s = city.streets.nearest(p, within: 14), s.dist < s.halfWidth + 1.2, s.halfWidth > 2.2 { return (false, true) }
            return (false, false)
        }

        var cells: [SIMD2<Int32>: (kit: Landmarks.Kit, far: Landmarks.Kit, centre: SIMD2<Float>)] = [:]
        var pieces = 0, spans = 0, arches = 0
        for (li, r) in city.rails.enumerated() where r.line.count >= 2 {
            let t = tops[li]
            for i in 0..<(r.line.count - 1) {
                let a = r.line[i], b = r.line[i + 1]
                let l = simd_distance(a, b)
                guard l > 0.3 else { continue }
                let mid = (a + b) / 2
                // On the setup screen's table nothing runs off its edge.
                if let clip, any(simd_min(a, b) .< clip.lo) || any(simd_max(a, b) .> clip.hi) { continue }
                // The river crossing belongs to its bridge.
                if city.bankDistance(mid) < 3 || city.bankDistance(a) < 1 || city.bankDistance(b) < 1 { continue }
                let d = (b - a) / l
                let nrm = SIMD2(-d.y, d.x)
                let fa = t[i] - railHeight, fb = t[i + 1] - railHeight
                let ga = w.ground(a.x, a.y).h, gb = w.ground(b.x, b.y).h
                let clear = min(fa - ga, fb - gb)
                func q(_ p: SIMD2<Float>, _ o: Float, _ y: Float) -> SIMD3<Float> { SIMD3(p.x + nrm.x * o, y, p.y + nrm.y * o) }
                // What's below: a span wherever a street or the road passes under this piece.
                var overRoute = false, overStreet = false
                for s: Float in [0.1, 0.35, 0.65, 0.9] {
                    let u = under(a + (b - a) * s)
                    overRoute = overRoute || u.route
                    overStreet = overStreet || u.street
                }
                // Never a low railway across the road you ride: leave the piece out rather than wall the road off.
                if overRoute && clear < 5.2 { continue }
                let key = SIMD2(Int32((mid.x / 175).rounded(.down)), Int32((mid.y / 175).rounded(.down)))
                // (Taken out while it's added to, so its meshes aren't copied for every piece.)
                var cell = cells.removeValue(forKey: key) ?? (Landmarks.Kit(), Landmarks.Kit(), SIMD2(Float(key.x) * 175 + 87.5, Float(key.y) * 175 + 87.5))

                func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ colour: SIMD3<Float>, _ uv: SIMD2<Float> = .zero) {
                    cell.kit.props.panel(a, b, c, d, colour, uv: (uv, uv, uv, uv))
                }

                let bedA = fa + 0.35, bedB = fb + 0.35
                // Out of reach of every course (300 m and more), a railway is a line in the distance: the ballast, and
                // a plain brick or steel side where it's carried high. Six triangles a piece instead of sixty.
                // The same plain piece is every chunk's far version (CityLOD).
                func plain(_ k: inout Landmarks.Kit) {
                    let half = clear > 1.0 ? halfDeck : halfBed
                    k.props.panel(q(a, -half, bedA), q(b, -half, bedB), q(a, half, bedA), q(b, half, bedB), r.service ? ballast * 0.9 : ballast)
                    guard clear > 1.0 else { return }
                    for s: Float in [-1, 1] where !neighbour(mid + nrm * (s * 3.6), (fa + fb) / 2, line: li, r: 1.9) {
                        let o = s * halfDeck
                        let foot: (Float, Float) = overStreet ? (fa - 1.5, fb - 1.5) : (ga - 0.5, gb - 0.5)
                        let walled = !overStreet && (clear > 3.2 || r.bridge)
                        let uv = walled ? brickwork : .zero
                        k.props.panel(q(a, o, foot.0), q(b, o, foot.1), q(a, o, fa + 1.05), q(b, o, fb + 1.05),
                                      overStreet ? girder : (walled ? brick : bank), uv: (uv, uv, uv, uv))
                    }
                }
                plain(&cell.far)
                guard let road = w.index.nearest(mid, within: 300) else {
                    plain(&cell.kit)
                    pieces += 1
                    cells[key] = cell
                    continue
                }
                // The track: ballast, a hint of sleepers, two rails.
                face(q(a, -halfBed, bedA), q(b, -halfBed, bedB), q(a, halfBed, bedA), q(b, halfBed, bedB), r.service ? ballast * 0.9 : ballast)
                face(q(a, -0.95, bedA + 0.03), q(b, -0.95, bedB + 0.03), q(a, 0.95, bedA + 0.03), q(b, 0.95, bedB + 0.03), sleeperTint)
                for s: Float in [-1, 1] {
                    face(q(a, s * halfBed, fa), q(b, s * halfBed, fb), q(a, s * halfBed, bedA), q(b, s * halfBed, bedB), ballast * 0.8)
                    let o = s * gauge
                    face(q(a, o - 0.04, fa + railHeight), q(b, o - 0.04, fb + railHeight), q(a, o + 0.04, fa + railHeight), q(b, o + 0.04, fb + railHeight), steel)
                    face(q(a, o - 0.04 * s, bedA + 0.03), q(b, o - 0.04 * s, bedB + 0.03), q(a, o - 0.04 * s, fa + railHeight), q(b, o - 0.04 * s, fb + railHeight), steel * 0.6)
                }
                pieces += 1

                if clear > 1.0 {
                    // The deck under the ballast: the same colour everywhere, so where two tracks' decks overlap
                    // nothing shimmers.
                    face(q(a, -halfDeck, fa), q(b, -halfDeck, fb), q(a, halfDeck, fa), q(b, halfDeck, fb), deckCol)
                }
                for s: Float in [-1, 1] {
                    guard clear > 1.0 else { break }
                    // Inside a wide viaduct (another track alongside at the same height), no wall on this side.
                    if neighbour(mid + nrm * (s * 3.6), (fa + fb) / 2, line: li, r: 1.9) { continue }
                    let o = s * halfDeck
                    if overStreet {
                        // A steel span: deep girders either side, the deck's underside, no pier in the street.
                        face(q(a, o, fa - 1.5), q(b, o, fb - 1.5), q(a, o, fa + 1.1), q(b, o, fb + 1.1), girder)
                        face(q(a, o * 0.98, fa - 1.5), q(b, o * 0.98, fb - 1.5), q(a, 0, fa - 1.5), q(b, 0, fb - 1.5), girderDark)
                        face(q(a, o, fa + 1.1), q(b, o, fb + 1.1), q(a, o - s * 0.35, fa + 1.1), q(b, o - s * 0.35, fb + 1.1), girderDark)
                        // Stiffeners every couple of metres.
                        var u: Float = 1
                        while u < l - 0.5 {
                            let p = a + d * u, fy = fa + (fb - fa) * u / l
                            cell.kit.props.box(SIMD3(p.x + nrm.x * (o + s * 0.08), fy - 1.5, p.y + nrm.y * (o + s * 0.08)), SIMD3(0.18, 2.6, 0.12),
                                               yaw: yawFacing(d), girderDark)
                            u += 2.2
                        }
                        spans += 1
                    } else if clear > 3.2 || r.bridge {
                        // Brick viaduct: a pier at the start of the bay, then an arch.
                        let pier: Float = min(2.0, l * 0.25)
                        let p0 = a, p1 = a + d * pier
                        let g0 = ga, g1 = ga + (gb - ga) * pier / l
                        let f1 = fa + (fb - fa) * pier / l
                        face(q(p0, o, g0 - 0.5), q(p1, o, g1 - 0.5), q(p0, o, fa), q(p1, o, f1), brickDark, pierwork)
                        let crown = min(f1, fb) - 1.25
                        let spring = max(min(g1 + (crown - g1) * 0.62, crown - 0.6), g1 + 0.6)
                        if crown - max(g1, gb) > 1.8 {
                            let back = o - s * 0.7
                            if road.dist < archReach, simd_dot(road.foot - mid, nrm) * s > 0 {
                                // On the side you ride past, near enough to see: a round arch, and what's let into it.
                                let bay = ArchBay(width: l - pier, spring: spring, crown: crown, foot: (g1, gb), top: (f1, fb)) { u, set, y in
                                    q(p1 + d * u, o - s * (0.7 - set), y)
                                }
                                bay.draw(fronts, hash: hash(mid), brick: (brick, brickwork), reveal: (brickDark, pierwork), face)
                            } else {
                                // Spandrel over the arch, the arch's shoulders, and the dark opening set back under it.
                                face(q(p1, o, crown), q(b, o, crown), q(p1, o, f1), q(b, o, fb), brick, brickwork)
                                let w2 = (l - pier) * 0.32
                                let shoulderA = p1 + d * w2, shoulderB = b - d * w2
                                face(q(p1, o, spring), q(shoulderA, o, crown), q(p1, o, crown), q(shoulderA, o, crown), brick, brickwork)
                                face(q(shoulderB, o, crown), q(b, o, spring), q(shoulderB, o, crown), q(b, o, crown), brick, brickwork)
                                face(q(p1, back, g1 - 0.3), q(b, back, gb - 0.3), q(p1, back, crown), q(b, back, crown), arch)
                            }
                            for (e, ge) in [(p1, g1), (b, gb)] {
                                face(q(e, o, ge - 0.3), q(e, back, ge - 0.3), q(e, o, spring), q(e, back, spring), brickDark, pierwork)
                            }
                            arches += 1
                        } else {
                            face(q(p1, o, g1 - 0.5), q(b, o, gb - 0.5), q(p1, o, f1), q(b, o, fb), brick, brickwork)
                        }
                        // String course and parapet.
                        face(q(a, o + s * 0.12, fa - 0.45), q(b, o + s * 0.12, fb - 0.45), q(a, o + s * 0.12, fa - 0.15), q(b, o + s * 0.12, fb - 0.15), coping, stonework)
                        face(q(a, o, fa), q(b, o, fb), q(a, o, fa + 1.05), q(b, o, fb + 1.05), brick, brickwork)
                        face(q(a, o + s * 0.08, fa + 1.05), q(b, o + s * 0.08, fb + 1.05), q(a, o - s * 0.3, fa + 1.05), q(b, o - s * 0.3, fb + 1.05), coping, stonework)
                    } else {
                        // A low embankment: grass banks down to the ground.
                        let foot = o + s * (0.4 + 1.6 * max(clear, 0))
                        face(q(a, o, fa), q(b, o, fb), q(a, foot, ga - 0.2), q(b, foot, gb - 0.2), Int(mid.x + mid.y) % 2 == 0 ? bank : bankDark)
                    }
                }
                cells[key] = cell
            }
        }

        // Platforms: a slab at platform height beside the rails, its edge, and a canopy with columns.
        for pl in city.platforms where pl.ring.count >= 3 {
            var ring = pl.ring
            if signedArea(ring) < 0 { ring.reverse() }
            let c = centroid(ring)
            if city.bankDistance(c) < 4 { continue }
            if let clip, any(c .< clip.lo) || any(c .> clip.hi) { continue }
            let g = w.ground(c.x, c.y).h
            let rail = g + pl.rise + railHeight
            let top = rail + 0.9
            let key = SIMD2(Int32((c.x / 175).rounded(.down)), Int32((c.y / 175).rounded(.down)))
            var cell = cells.removeValue(forKey: key) ?? (Landmarks.Kit(), Landmarks.Kit(), SIMD2(Float(key.x) * 175 + 87.5, Float(key.y) * 175 + 87.5))
            let slab = look.c("platform.slab"), edge = look.c("platform.edge"), canopy = look.c("platform.canopy"), roof = look.c("platform.roof"), column = look.c("platform.column")
            cell.kit.props.cap(ring, y: top, slab)
            cell.far.props.cap(ring, y: top, slab)
            let bottom = pl.rise > 1 ? rail - railHeight - 0.2 : g - 0.3
            for i in ring.indices {
                let p = ring[i], q = ring[(i + 1) % ring.count]
                guard simd_distance(p, q) > 0.2 else { continue }
                cell.kit.props.panel(SIMD3(p.x, bottom, p.y), SIMD3(q.x, bottom, q.y), SIMD3(p.x, top, p.y), SIMD3(q.x, top, q.y), slab * 0.82)
                cell.kit.props.panel(SIMD3(p.x, top + 0.01, p.y), SIMD3(q.x, top + 0.01, q.y), SIMD3(p.x, top + 0.02, p.y), SIMD3(q.x, top + 0.02, q.y), edge)
            }
            let box = obb(ring)
            if box.half.y > 1.2 && box.half.x > 6 {
                let len = pl.covered ? box.half.x * 0.95 : min(box.half.x * 0.6, 45)
                let across = SIMD2(-box.axis.y, box.axis.x)
                let hw = box.half.y * 0.9
                let y0 = top + 3.4
                func pt(_ u: Float, _ v: Float, _ y: Float) -> SIMD3<Float> {
                    let p = box.centre + box.axis * u + across * v
                    return SIMD3(p.x, y, p.y)
                }
                // A shallow ridged roof, its pale underside and a valance along each edge.
                cell.kit.props.panel(pt(-len, -hw, y0), pt(len, -hw, y0), pt(-len, 0, y0 + 0.5), pt(len, 0, y0 + 0.5), roof)
                cell.kit.props.panel(pt(-len, hw, y0), pt(len, hw, y0), pt(-len, 0, y0 + 0.5), pt(len, 0, y0 + 0.5), roof * 0.9)
                cell.kit.props.panel(pt(-len, -hw, y0 - 0.05), pt(len, -hw, y0 - 0.05), pt(-len, hw, y0 - 0.05), pt(len, hw, y0 - 0.05), canopy)
                for v in [-hw, hw] {
                    cell.kit.props.panel(pt(-len, v, y0 - 0.55), pt(len, v, y0 - 0.55), pt(-len, v, y0), pt(len, v, y0), canopy * 0.92)
                }
                var u = -len + 2
                while u < len - 1 {
                    let p = pt(u, 0, top)
                    cell.kit.props.beam(p, p + SIMD3(0, 3.45, 0), width: 0.2, column)
                    u += 7.5
                }
                // A seat or two.
                cell.kit.props.box(pt(len * 0.3, 0, top), SIMD3(1.6, 0.45, 0.45), yaw: yawFacing(box.axis), look.c("platform.seat"))
            }
            cells[key] = cell
        }
        for (_, cell) in cells { add(cell.kit, cell.far, cell.centre) }
        if LaunchFlags.perf { print("[city] railway: \(pieces) track pieces, \(spans) girder spans, \(arches) arches, \(city.platforms.count) platforms") }
    }
}
