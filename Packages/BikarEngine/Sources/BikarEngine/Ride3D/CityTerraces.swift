import Foundation
import simd
import BikarModelKit

/// A city's period buildings, for the footprints the map gives no kind (`CityWorld.Building.period`, by its kit): terraces and
/// mansion blocks (the plain block, `building`, stays for offices, sheds and towers), and the shop parades'
/// single-storey extensions (`CityWorld.ShopParades`). Their colours, storeys and roofs are the building kit's
/// (`terrace.*`, `shop.*`); their chimney stacks and dormers its parts.
extension Landmarks.CityBuild {
    // MARK: Terraces and mansion blocks

    /// The most a terrace's ground may rise under one level run of its houses, and the shortest run it steps in.
    static let terraceStep: Float = 0.9, terraceRun: Float = 9

    /// A terrace on a hill steps down it a few houses at a time, as a street's do, each run level at the highest ground
    /// along its own walls (`high`, between two points), rather than one level block whose downhill end is a tall blank
    /// plinth. One on level ground, or whose footprint isn't a plain run (a crescent, a courtyard), is one block.
    static func terrace(_ kit: inout Landmarks.Kit, _ b: CityWorld.Building, ring: [SIMD2<Float>], gmin: Float, gmax: Float, hash h: UInt32, lite: Bool = false,
                        high: (SIMD2<Float>, SIMD2<Float>) -> Float, look: CityLook) {
        for run in terraceRuns(ring, gmax: gmax, rise: gmax - gmin, high: high) {
            terraceBlock(&kit, b, ring: run.ring, gmin: gmin, gmax: run.high, hash: h, lite: lite, look: look)
        }
    }

    /// The runs a terrace steps in: each one's footprint, and the highest ground along its walls.
    static func terraceRuns(_ ring: [SIMD2<Float>], gmax: Float, rise: Float, high: (SIMD2<Float>, SIMD2<Float>) -> Float) -> [(ring: [SIMD2<Float>], high: Float)] {
        let whole = [(ring: ring, high: gmax)]
        guard rise > terraceStep else { return whole }
        let box = obb(ring)
        let area = abs(signedArea(ring)), length = 2 * box.half.x
        guard length >= 2 * terraceRun, area / max(4 * box.half.x * box.half.y, 1) > 0.72 else { return whole }
        let count = min(Int((rise / terraceStep).rounded(.up)), Int(length / terraceRun))
        guard count > 1 else { return whole }
        func side(_ p: SIMD2<Float>, _ at: Float) -> Float { simd_dot(p - box.centre, box.axis) - at }
        /// What of `poly` lies beyond `at` along the terrace (`sign` 1) or short of it (−1).
        func cut(_ poly: [SIMD2<Float>], at: Float, sign: Float) -> [SIMD2<Float>] {
            var out: [SIMD2<Float>] = []
            for i in poly.indices {
                let p = poly[i], q = poly[(i + 1) % poly.count]
                let a = side(p, at) * sign, b = side(q, at) * sign
                if a >= 0 { out.append(p) }
                if (a >= 0) != (b >= 0) { out.append(p + (q - p) * (a / (a - b))) }
            }
            return out
        }
        var out: [(ring: [SIMD2<Float>], high: Float)] = []
        var covered: Float = 0
        for k in 0..<count {
            let from = -box.half.x + length * Float(k) / Float(count), to = from + length / Float(count)
            var part = ring
            if k > 0 { part = cut(part, at: from, sign: 1) }
            if k < count - 1 { part = cut(part, at: to, sign: -1) }
            guard part.count >= 3 else { return whole }
            var top = -Float.greatestFiniteMagnitude
            for i in part.indices { top = max(top, high(part[i], part[(i + 1) % part.count])) }
            covered += abs(signedArea(part))
            out.append((part, min(top, gmax)))
        }
        return abs(covered - area) < 0.02 * area ? out : whole
    }

    /// A terrace or mansion block: a plinth over the basement, a stucco ground floor with a string course over it, the
    /// floors above in its brick or stucco (taller storeys and wider-spaced windows than an office's) up to a deep
    /// cornice, and then the roof: a slate mansard with dormers and the party-wall chimney stacks on a block of four
    /// storeys or more (the attic storey most of London's grand terraces have, or were given), a hipped roof where the
    /// map says so on a plain rectangle, otherwise a parapet with the stacks along it. `lite` (the far version): the
    /// same walls and roof without dormers, stacks and string courses.
    static func terraceBlock(_ kit: inout Landmarks.Kit, _ b: CityWorld.Building, ring: [SIMD2<Float>], gmin: Float, gmax: Float, hash h: UInt32, lite: Bool = false,
                             look: CityLook) {
        let base = gmin - 0.4
        let top = gmax + b.height
        guard top > base + 4 else { return }
        let brick = tint(b.style, h, look)
        // Stucco-fronted (its style is the kit's `terrace.stucco`), and grand (as tall as `terrace.grand`).
        let stucco = b.style == Int(look.n("terrace.stucco", -1))
        let grand = b.height >= look.n("terrace.grand", 13)
        let dressing = look.c("terrace.dressing") * (look.n("terrace.dressing.from", 1) + Float(h % UInt32(max(look.n("terrace.dressing.steps", 1), 1))) / look.n("shade.per", 100))
        let slate = look.c("house.slate") * (look.n("shade.from", 1) + Float(h % UInt32(max(look.n("house.slate.steps", 1), 1))) / look.n("shade.per", 100))
        let bay = look.n("terrace.bay", 2.5)
        // The style's own windows for its terraces, drawn as tall as they are; without them the world's, with piers between.
        let sash = look.facade(look.style(b.style)?.house)
        let box = obb(ring)
        let fill = abs(signedArea(ring)) / max(4 * box.half.x * box.half.y, 1)

        // The roof decides where the walls stop: a mansard takes the top fifth (3.4 to 5.6 m) as its attic (unless the map
        // says the roof is hipped, which the survey has confirmed where it could).
        let rise = min(max(b.height * 0.2, 3.4), 5.6)
        var eaves = top
        var attic: [SIMD2<Float>]?
        if b.height >= look.n("terrace.mansard", 15), !(b.hipped && fill > 0.7), let inner = inset(ring, rise * 0.3) {
            attic = inner
            eaves = top - rise
        }
        let hipped = attic == nil && b.hipped && fill > 0.7 && min(box.half.x, box.half.y) > 2 && hips(box, look)

        // Walls: the plinth, the ground floor (one row of windows), and the rest in whole storeys up to the eaves.
        let plinth = gmax + (grand ? 1.0 : 0.45)
        let groundTop = min(plinth + (grand ? 3.7 : 3.2), eaves - 2.6)
        let groundTint = stucco || grand ? dressing * 0.97 : brick
        walls(&kit, ring, y0: base, y1: plinth, windows: false, tint: (stucco || grand ? dressing : brick) * 0.86, hash: h)
        if groundTop > plinth + 2.4 {
            walls(&kit, ring, y0: plinth, y1: groundTop, windows: true, tint: groundTint, hash: h &+ 5, bay: bay, storey: groundTop - plinth, facade: sash)
            // A grand terrace's storeys are tall (the drawing-room floor tallest of all); a plainer one's lower.
            let rows = max(1, ((eaves - groundTop) / (grand ? look.n("terrace.storey.grand", 3.75) : look.n("terrace.storey", 3.2))).rounded())
            walls(&kit, ring, y0: groundTop, y1: eaves, windows: true, tint: brick, hash: h, bay: bay, storey: (eaves - groundTop) / rows, facade: sash)
            if !lite {
                band(&kit, ring, y0: groundTop - 0.1, y1: groundTop + 0.22, out: 0.12, dressing)
                if sash == nil {
                    piers(&kit, ring, y0: plinth, y1: groundTop - 0.1, bay: bay, tint: groundTint, hash: h &+ 5)
                    piers(&kit, ring, y0: groundTop + 0.22, y1: eaves - 0.42, bay: bay, tint: brick, hash: h)
                }
            }
            // On a grand block, the first-floor balcony line (the piano nobile's continuous balcony).
            if !lite, grand, eaves - groundTop > 7 {
                let sill = groundTop + (eaves - groundTop) / rows
                band(&kit, ring, y0: sill - 0.06, y1: sill + 0.1, out: 0.08, dressing * 0.98)
            }
        } else {
            walls(&kit, ring, y0: plinth, y1: eaves, windows: true, tint: brick, hash: h, bay: bay, storey: look.n("terrace.storey", 3.2), facade: sash)
            if !lite, sash == nil { piers(&kit, ring, y0: plinth, y1: eaves - 0.42, bay: bay, tint: brick, hash: h) }
        }
        // The cornice.
        band(&kit, ring, y0: eaves - 0.42, y1: eaves + 0.22, out: grand ? 0.42 : 0.26, dressing)

        if let attic {
            mansard(&kit, ring, attic, eaves: eaves, top: top, slate: slate, dressing: dressing, brick: brick, hash: h, lite: lite, look: look)
            // A long grand terrace ends in pavilions under tall French roofs (the Cedars Terraces, Grosvenor Gardens).
            if grand, 2 * box.half.x >= 34, box.half.y >= 6, fill > 0.78 {
                for end: Float in [-1, 1] {
                    pavilion(&kit, box, end: end, eaves: eaves, top: top, slate: slate, dressing: dressing, lite: lite, look: look)
                }
            }
        } else if hipped {
            let roofRise = hipRise(box, look)
            kit.props.cap(ring, y: eaves - 0.02, slate * 0.9)
            Landmarks.hipRoof(&kit.props, SIMD3(box.centre.x, eaves, box.centre.y), w: 2 * box.half.x + 0.5, d: 2 * box.half.y + 0.5,
                              rise: roofRise, yaw: box.yaw, slate)
            if !lite { stacks(&kit, ring, inset: max(box.half.y * 0.5, 1.2), y: eaves + roofRise * 0.5, height: roofRise * 0.5 + 1.3, brick: brick, hash: h, look: look) }
        } else {
            // A parapet hiding a flat roof (or a shallow one), with the stacks rising behind it.
            band(&kit, ring, y0: eaves + 0.22, y1: eaves + 0.95, out: 0.02, (stucco ? dressing : brick) * 0.97)
            kit.props.cap(ring, y: eaves + 0.3, look.c("roof"))
            if !lite { stacks(&kit, ring, inset: 1.3, y: eaves + 0.3, height: 2.0, brick: brick, hash: h, look: look) }
        }
    }

    /// Piers between the windows: a strip of plain wall over each pair of the atlas's window edges, so the windows read
    /// as tall sashes set in a wall rather than an office's glazing. They follow `walls`' own layout of the atlas round
    /// the ring (a window `bay` wide, the first starting where the hash says).
    private static func piers(_ kit: inout Landmarks.Kit, _ ring: [SIMD2<Float>], y0: Float, y1: Float, bay: Float, tint: SIMD3<Float>, hash h: UInt32) {
        guard y1 > y0 + 0.5 else { return }
        let n = ring.count
        let colour = tint * 0.845
        for i in 0..<n {
            let a = ring[i], b = ring[(i + 1) % n]
            let l = simd_distance(a, b)
            guard l > 0.05 else { continue }
            let d = (b - a) / l
            let o = SIMD2(d.y, -d.x) * 0.025
            guard l >= bay * 0.55 else { continue }
            let count = Int(Landmarks.facadeBays(l, spacing: bay))
            let spacing = l / Float(count)
            let half = min(0.68, spacing * 0.27)
            for index in 0...count {
                let s = Float(index) * spacing
                let s0 = max(s - half, 0), s1 = min(s + half, l)
                if s1 - s0 > 0.1 {
                    let p0 = a + d * s0 + o, p1 = a + d * s1 + o
                    kit.props.panel(SIMD3(p0.x, y0, p0.y), SIMD3(p1.x, y0, p1.y), SIMD3(p0.x, y1, p0.y), SIMD3(p1.x, y1, p1.y), colour)
                }
            }
        }
    }

    /// A French pavilion roof over one end of a long terrace (`end` ±1 along its box): steep slate sides from the
    /// cornice to a flat top above the mansard's, a cast-iron cresting round it, and a tall dormer in the middle of each
    /// face.
    private static func pavilion(_ kit: inout Landmarks.Kit, _ box: (centre: SIMD2<Float>, half: SIMD2<Float>, yaw: Float, axis: SIMD2<Float>), end: Float,
                                 eaves: Float, top: Float, slate: SIMD3<Float>, dressing: SIMD3<Float>, lite: Bool, look: CityLook) {
        let across = SIMD2(-box.axis.y, box.axis.x)
        let width = min(max(box.half.x * 0.32, 7), 11)
        let mid = box.centre + box.axis * (end * (box.half.x - width / 2))
        let hu = width / 2 + 0.15, hv = box.half.y + 0.15
        let peak = top + 2.4
        let inU = hu * 0.42, inV = hv * 0.42
        func p(_ u: Float, _ v: Float, _ y: Float) -> SIMD3<Float> {
            let q = mid + box.axis * u + across * v
            return SIMD3(q.x, y, q.y)
        }
        let corners: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        for k in 0..<4 {
            let (u0, v0) = corners[k], (u1, v1) = corners[(k + 1) % 4]
            let shade: Float = k % 2 == 0 ? 1 : 0.86
            kit.props.panel(p(u0 * hu, v0 * hv, eaves + 0.15), p(u1 * hu, v1 * hv, eaves + 0.15), p(u0 * inU, v0 * inV, peak), p(u1 * inU, v1 * inV, peak), slate * shade)
        }
        kit.props.cap([SIMD2(-inU, -inV), SIMD2(inU, -inV), SIMD2(inU, inV), SIMD2(-inU, inV)].map { mid + box.axis * $0.x + across * $0.y },
                      y: peak, slate * 0.75)
        guard !lite else { return }
        // The cresting along the flat top's edge.
        for k in 0..<4 {
            let (u0, v0) = corners[k], (u1, v1) = corners[(k + 1) % 4]
            kit.props.beam(p(u0 * inU, v0 * inV, peak + 0.55), p(u1 * inU, v1 * inV, peak + 0.55), width: 0.07, look.c("terrace.cresting"))
        }
        // A tall dormer on the faces along the street, front and back (the kit's `pavilion-dormer`, facing out).
        for v: Float in [-1, 1] {
            let c = mid + across * (v * (hv - 0.9))
            look.put("pavilion-dormer", &kit, .place(SIMD3(c.x, eaves + 0.5, c.y), yaw: v > 0 ? box.yaw + .pi : box.yaw),
                     tints: ["paint": dressing * 0.95, "paint-top": slate * 0.8])
        }
    }

    /// The attic: a slate slope from the cornice up and in to `attic` (the ring moved in), a leaded flat on top, dormers
    /// along the slopes in the bays below, and the chimney stacks standing up through it on the party walls.
    private static func mansard(_ kit: inout Landmarks.Kit, _ ring: [SIMD2<Float>], _ attic: [SIMD2<Float>], eaves: Float, top: Float, slate: SIMD3<Float>,
                                dressing: SIMD3<Float>, brick: SIMD3<Float>, hash h: UInt32, lite: Bool, look: CityLook) {
        let n = ring.count
        let rise = top - eaves
        for i in 0..<n {
            let a = ring[i], b = ring[(i + 1) % n], ia = attic[i], ib = attic[(i + 1) % n]
            let l = simd_distance(a, b)
            guard l > 0.05 else { continue }
            let d = (b - a) / l
            kit.props.panel(SIMD3(a.x, eaves + 0.2, a.y), SIMD3(b.x, eaves + 0.2, b.y), SIMD3(ia.x, top, ia.y), SIMD3(ib.x, top, ib.y),
                            slate * (0.84 + 0.16 * abs(d.x)))
            guard !lite, l > 4.2, rise > 3 else { continue }
            // Dormers, one to a bay of about 2.5 m, their faces upright a little in from the cornice (the kit's `dormer`).
            let inward = SIMD2(-d.y, d.x)
            let count = Int((l - 1.2) / look.n("terrace.bay", 2.5))
            guard count > 0 else { continue }
            let step = l / Float(count)
            let yaw = atan2(-d.y, d.x)
            for k in 0..<count {
                let c = a + d * (step * (Float(k) + 0.5)) + inward * 0.75
                look.put("dormer", &kit, .place(SIMD3(c.x, eaves + 0.45, c.y), yaw: yaw), tints: ["paint": dressing * 0.93, "paint-top": slate * 0.8])
            }
        }
        kit.props.cap(attic, y: top, slate * 0.78)
        if !lite { stacks(&kit, attic, inset: 0.7, y: top - 0.6, height: 2.1, brick: brick, hash: h, look: look) }
    }

    /// Chimney stacks on the party walls: across the roof every 7 m or so along each long side, `inset` in from it,
    /// each a brick stack with a stone cap and a row of pots.
    /// The stack is the kit's `stack` sized to it (0.75 m through, `height` tall, 1.6 or 2.2 m wide), its `stack-cap`
    /// sized over it, and its `chimney-pot`s.
    private static func stacks(_ kit: inout Landmarks.Kit, _ ring: [SIMD2<Float>], inset: Float, y: Float, height: Float, brick: SIMD3<Float>, hash h: UInt32,
                               look: CityLook) {
        let poly = GroundPolygon(ring)
        let n = ring.count
        let every = look.n("terrace.stacks", 7.2)
        for i in 0..<n {
            let a = ring[i], b = ring[(i + 1) % n]
            let l = simd_distance(a, b)
            guard l > 7 else { continue }
            let d = (b - a) / l
            let inward = SIMD2(-d.y, d.x)
            let count = max(1, Int(l / every))
            let step = l / Float(count)
            let yaw = atan2(-d.y, d.x)
            for k in 0...count {
                let s = min(max(step * Float(k), 0.6), l - 0.6)
                let c = a + d * s + inward * inset
                // Inside the roof, and not where another side's stack already stands.
                guard poly.contains(c), poly.edgeDistance(c) > 0.45 else { continue }
                let wide: Float = (h &+ UInt32(k)) % 3 == 0 ? 2.2 : 1.6
                look.put("stack", &kit, .place(SIMD3(c.x, y, c.y), yaw: yaw, scale: SIMD3(0.75, height, wide)), tints: ["paint": brick * 0.9])
                look.put("stack-cap", &kit, .place(SIMD3(c.x, y + height, c.y), yaw: yaw, scale: SIMD3(0.9, 0.14, wide + 0.15)))
                let pots = wide > 2 ? 3 : 2
                for j in 0..<pots {
                    let o = (Float(j) - Float(pots - 1) / 2) * 0.55
                    let q = c + inward * o
                    look.put("chimney-pot", &kit, .place(SIMD3(q.x, y + height + 0.14, q.y), yaw: yaw))
                }
            }
        }
    }

    /// The ring moved `d` in (every edge parallel, the corners mitred), or nil where that would fold it over itself:
    /// too sharp a corner, an edge that would turn round, or a part too narrow to take it.
    static func inset(_ ring: [SIMD2<Float>], _ d: Float) -> [SIMD2<Float>]? {
        // Drop the near-duplicate and the straight-through points first: they only make sliver edges.
        var r: [SIMD2<Float>] = []
        for p in ring where r.last.map({ simd_distance($0, p) > 0.3 }) ?? true { r.append(p) }
        if let f = r.first, let l = r.last, r.count > 1, simd_distance(f, l) <= 0.3 { r.removeLast() }
        var changed = true
        while changed && r.count > 3 {
            changed = false
            for i in r.indices {
                let a = r[(i + r.count - 1) % r.count], b = r[i], c = r[(i + 1) % r.count]
                let ab = b - a, bc = c - b
                let cross = ab.x * bc.y - ab.y * bc.x
                if abs(cross) < 0.02 * simd_length(ab) * simd_length(bc) + 0.02 {
                    r.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        let n = r.count
        guard n >= 3, signedArea(r) > 0 else { return nil }
        var out: [SIMD2<Float>] = []
        for i in 0..<n {
            let a = r[(i + n - 1) % n], b = r[i], c = r[(i + 1) % n]
            let e0 = simd_normalize(b - a), e1 = simd_normalize(c - b)
            let n0 = SIMD2(-e0.y, e0.x), n1 = SIMD2(-e1.y, e1.x)
            let k = 1 + simd_dot(n0, n1)
            guard k > 0.25 else { return nil }
            out.append(b + (n0 + n1) * (d / k))
        }
        // Every edge still runs the way it did, and no two cross.
        for i in 0..<n {
            let e = r[(i + 1) % n] - r[i], f = out[(i + 1) % n] - out[i]
            guard simd_dot(e, f) > 0.2 * simd_dot(e, e) else { return nil }
        }
        func crosses(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ s: SIMD2<Float>, _ t: SIMD2<Float>) -> Bool {
            func side(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
            return side(p, q, s) * side(p, q, t) < 0 && side(s, t, p) * side(s, t, q) < 0
        }
        for i in 0..<n {
            for j in (i + 2)..<(i + n - 1) where j < n {
                if crosses(out[i], out[(i + 1) % n], out[j], out[(j + 1) % n]) { return nil }
            }
        }
        guard signedArea(out) > 0.3 * signedArea(r) else { return nil }
        // The slope's foot must follow the walls, so the mansard is drawn from the same simplified ring.
        return out.count == ring.count ? out : (r.count == out.count ? remap(ring, r, out) : nil)
    }

    /// `ring`'s points carried to the inset ring: a point the simplification dropped goes where its edge went.
    private static func remap(_ ring: [SIMD2<Float>], _ kept: [SIMD2<Float>], _ moved: [SIMD2<Float>]) -> [SIMD2<Float>]? {
        let n = kept.count
        var out: [SIMD2<Float>] = []
        for p in ring {
            if let i = kept.firstIndex(where: { simd_distance($0, p) < 1e-4 }) {
                out.append(moved[i])
                continue
            }
            // On (or nearly on) one of the kept edges: the same fraction along the moved one.
            var best: (Float, SIMD2<Float>)?
            for i in 0..<n {
                let a = kept[i], b = kept[(i + 1) % n]
                let ab = b - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                let dist = simd_distance(a + ab * t, p)
                let q = moved[i] + (moved[(i + 1) % n] - moved[i]) * t
                if best == nil || dist < best!.0 { best = (dist, q) }
            }
            guard let best, best.0 < 1.5 else { return nil }
            out.append(best.1)
        }
        return out
    }

    // MARK: Shop parades

    /// A shop parade's single-storey extension (`CityWorld.ShopParades`): its front to the pavement, painted, with the
    /// stall riser, the glass, the fascia band, a cornice over it and a parapet hiding the flat roof; its sides in the
    /// house's brick, except that on a corner the shop window turns it; nothing against the house. The shop fronts themselves, names and doors and awnings, are
    /// `StreetDetail`'s, hung on this front; the plain bands here are what shows from further off.
    static func shopExtension(_ kit: inout Landmarks.Kit, _ w: WorldModel, _ b: CityWorld.Building, ring: [SIMD2<Float>], gmin: Float, gmax: Float,
                              hash h: UInt32, lite: Bool = false, look: CityLook) {
        guard ring.count == 4 else { return }
        // The front is the side nearest the road; the side opposite stands against the house.
        let (front, sides) = paradeSides(w, ring)
        let back = (front + 2) % 4
        let base = gmin - 0.4, top = gmax + b.height
        let brick = tint(b.style, h, look)
        let paints = max(Int(look.n("shop.paints", 1)), 1)
        let paint = look.c("shop.paint.\(Int(h % UInt32(paints)))") * (0.95 + Float((h >> 3) % 7) / 100)
        let glass = look.c("shop.glass"), riser = look.c("shop.riser"), fascia = look.c("shop.fascia") * (0.85 + Float((h >> 5) % 5) / 10)
        func wall(_ a: SIMD2<Float>, _ c: SIMD2<Float>, _ y0: Float, _ y1: Float, _ colour: SIMD3<Float>) {
            kit.props.panel(SIMD3(a.x, y0, a.y), SIMD3(c.x, y0, c.y), SIMD3(a.x, y1, a.y), SIMD3(c.x, y1, c.y), colour)
        }
        // A shop front's layers from `a` to `c` (outward to the right of a→c), bottom to top, and the cornice over the
        // fascia: a ledge standing out, its face, its top and (close to) its underside.
        func shopFront(_ a: SIMD2<Float>, _ c: SIMD2<Float>) {
            let l = simd_distance(a, c)
            guard l > 0.05 else { return }
            let d = (c - a) / l
            wall(a, c, base, gmax + 0.5, riser)
            if let pane = lite ? nil : look.facade("shop-window").map({ TownPlan.window($0, of: 0, look) }) {
                CityFacades.lay(&kit, pane, SIMD3(a.x, gmax + 0.5, a.y), SIMD3(c.x, gmax + 0.5, c.y), height: 2.12, hash: h)
            } else {
                wall(a, c, gmax + 0.5, gmax + 2.62, glass)
            }
            wall(a, c, gmax + 2.62, gmax + 3.32, fascia)
            wall(a, c, gmax + 3.32, top, paint)
            let o = SIMD2(d.y, -d.x)
            let a1 = a + o * 0.3, c1 = c + o * 0.3
            kit.props.panel(SIMD3(a1.x, gmax + 3.32, a1.y), SIMD3(c1.x, gmax + 3.32, c1.y), SIMD3(a1.x, gmax + 3.56, a1.y), SIMD3(c1.x, gmax + 3.56, c1.y), paint * 1.04)
            kit.props.panel(SIMD3(a1.x, gmax + 3.56, a1.y), SIMD3(c1.x, gmax + 3.56, c1.y), SIMD3(a.x, gmax + 3.56, a.y), SIMD3(c.x, gmax + 3.56, c.y), paint * 0.97)
            if !lite {
                kit.props.panel(SIMD3(a1.x, gmax + 3.32, a1.y), SIMD3(c1.x, gmax + 3.32, c1.y), SIMD3(a.x, gmax + 3.32, a.y), SIMD3(c.x, gmax + 3.32, c.y), paint * 0.6)
            }
        }
        for i in 0..<4 where i != back {
            let a = ring[i], c = ring[(i + 1) % 4]
            let l = simd_distance(a, c)
            guard l > 0.05 else { continue }
            let d = (c - a) / l
            if i == front {
                shopFront(a, c)
                continue
            }
            // A side: brick against a neighbour; on a corner (open ground beside it) the shop's window turns the corner
            // and runs back along the side street for up to 7 m, brick behind that.
            let aFront = i == (front + 1) % 4
            let corner = aFront ? a : c, rear = aFront ? c : a
            let along = (rear - corner) / l
            let glazed = sides[i] ?? 0
            guard glazed > 1.5 else {
                wall(a, c, base, top, brick * (0.86 + 0.14 * abs(d.x)))
                continue
            }
            let q = corner + along * glazed
            if aFront {
                shopFront(a, q)
                wall(q, c, base, top, brick * (0.86 + 0.14 * abs(d.x)))
            } else {
                wall(a, q, base, top, brick * (0.86 + 0.14 * abs(d.x)))
                shopFront(q, c)
            }
        }
        // The flat roof a little down behind the parapet, and the coping along the parapet's top.
        kit.props.cap(ring, y: top - 0.45, look.c("shop.roof"))
        if !lite {
            for i in 0..<4 where i != back {
                let a = ring[i], c = ring[(i + 1) % 4]
                let l = simd_distance(a, c)
                guard l > 0.05 else { continue }
                let d = (c - a) / l
                let o = SIMD2(d.y, -d.x) * 0.06
                kit.props.panel(SIMD3(a.x + o.x, top, a.y + o.y), SIMD3(c.x + o.x, top, c.y + o.y), SIMD3(a.x - o.x * 4, top, a.y - o.y * 4),
                                SIMD3(c.x - o.x * 4, top, c.y - o.y * 4), look.c("shop.coping"))
            }
        }
    }
}
