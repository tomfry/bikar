import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// An avalanche gallery as it's built (`Galleries` says where): 2 m of it at a time, so it follows its road's bends and
/// its climb without a gap, in one of the base's designs (verges.json's `galleries.designs`, `GalleryDesign`). What holds
/// it up and closes it in is in the chunk's own meshes at every distance; its ribs, its cable tray, its icicles and the
/// rest that's too fine to see from far off are drawn only near you (`Chunk.fine`). Its ends are GalleryPortal.swift's, its
/// roof GalleryRoof.swift's.
extension RouteDressing {
    /// What one 2 m step of a gallery is built with.
    struct GalleryStep {
        let w: WorldModel
        let road: Road
        /// Where along the road it begins and ends, and its frames there.
        let s: Double, s1: Double
        let f: RoadFrame, g: RoadFrame
        let hill: Float
        let look: VergeBook.Galleries
        let d: GalleryDesign
        let run: Galleries.Run?
        /// Every detail (off on Smooth, whose galleries keep their shape, their bands and their lamps).
        let full: Bool
        /// What its concrete (or stone) is drawn as: its wall and ceiling, and its columns, beam and portal.
        let cast: SIMD2<Float>, frame: SIMD2<Float>
        /// Its colour out in the daylight; its wall's and its ceiling's.
        let concrete: SIMD3<Float>, inside: SIMD3<Float>, soffit: SIMD3<Float>
        let height = Galleries.height, wall = Galleries.wall, open = Galleries.open
        /// The beam's inner face, and how far it is from the wall to it.
        var inner: Float { open + d.thick }

        init?(_ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame, hill: Float) {
            guard let look = VergeLook.book?.galleries else { return nil }
            self.w = w; self.road = road; self.s = s; self.f = f; self.hill = hill; self.look = look
            s1 = min(s + 2, road.line.length)
            g = road.frame(s1)
            run = Galleries.run(w, road, s)
            d = run?.design ?? GalleryDesign(name: "plain")
            full = RoadsideScenes.level != .smooth
            let top = BuildMat.named(d.top ?? look.top) ?? .screed, wall = BuildMat.named(d.material ?? look.material) ?? .render
            cast = w.blocks == nil ? BuildMat.uv(wall: wall, roof: top, seed: 0.4) : .zero
            // (An arch is the same stone all the way round, where it's steep and where it's flat.)
            let stone = d.frame.flatMap(BuildMat.named) ?? wall
            frame = w.blocks == nil ? BuildMat.uv(wall: stone, roof: d.arched ? stone : top, seed: 0.7) : .zero
            concrete = d.concrete ?? look.concrete
            inside = concrete * look.wall
            soffit = concrete * look.soffit
        }

        /// The road's frame `along` metres on from the step's start.
        func at(_ along: Float) -> RoadFrame { along <= 0 ? f : along >= Float(s1 - s) ? g : road.frame(s + Double(along)) }

        /// `o` metres from the road's middle towards the hill (negative: towards the valley), `up` metres over the road.
        func point(_ fr: RoadFrame, _ o: Float, _ up: Float) -> SIMD3<Float> {
            fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (o * hill) + SIMD3(0, up, 0)
        }

        /// How much lighter it is `s` metres along: near a mouth.
        func day(_ s: Double) -> Float { Galleries.daylight(run, s) }

        /// How much the rain has darkened it at `s`, `up` metres over the road: streaks that run down from the top.
        func rain(_ s: Double, _ up: Float, salt: UInt32 = 0) -> Float {
            guard d.streaks > 0 else { return 1 }
            let n = Noise.gradient(Float(s) * 0.83 + 0.37, up * 0.11 + 0.21, 972 &+ salt)
            let broad = Noise.gradient(Float(s) * 0.17 + 0.61, 0.43, 975 &+ salt)
            return 1 - d.streaks * (min(max(n * 2.4 - 0.05, 0), 0.8) * (0.35 + 0.65 * min(up / height, 1)) + max(broad, 0) * 0.35)
        }

        /// `colour` with the moss that grows `up` metres over the road.
        func mossed(_ colour: SIMD3<Float>, _ up: Float) -> SIMD3<Float> {
            guard let moss = d.moss, up < d.mossy else { return colour }
            return simd_mix(colour, moss, SIMD3(repeating: 0.62 * min(1 - max(up, 0) / d.mossy, 1)))
        }

        /// A face with a colour along each of its two long edges: `a`–`b` the first, `c`–`e` the other.
        func face(_ m: inout MeshData, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ e: SIMD3<Float>, _ low: SIMD3<Float>, _ high: SIMD3<Float>? = nil,
                  uv: SIMD2<Float>? = nil) {
            let uv = uv ?? cast
            let v = [(a, low), (b, low), (c, high ?? low), (e, high ?? low)].map { m.vertex($0.0, $0.1, uv: uv) }
            m.quad(v[0], v[1], v[2], v[3])
        }

        /// A face along the whole step, from `o0` across and `y0` up to `o1` and `y1`.
        func along(_ m: inout MeshData, _ o0: Float, _ y0: Float, _ o1: Float, _ y1: Float, _ low: SIMD3<Float>, _ high: SIMD3<Float>? = nil, uv: SIMD2<Float>? = nil) {
            face(&m, point(f, o0, y0), point(g, o0, y0), point(f, o1, y1), point(g, o1, y1), low, high, uv: uv)
        }

        /// The ceiling's places across, from the wall to the beam: how far, and how high.
        var ceiling: [SIMD2<Float>] { d.ceiling.map { SIMD2(wall + (inner - wall) * $0.x, height - $0.y) } }

        /// The ceiling's height `o` metres from the road's middle.
        func ceiling(_ o: Float) -> Float { height - d.ceilingDrop((wall - o) / (wall - inner)) }

        // MARK: Its parts

        func build(_ ch: inout Chunk) {
            var under = MeshData(), out = MeshData(), fine = MeshData()
            sides(&under)
            roof(&under, &out)
            columns(&out)
            floor(&under, &out)
            ribs(&fine)
            trim(&fine, &out)
            under.mark(as: WorldSurfaces.roofed)
            out.mark(as: WorldSurfaces.hewn)
            ch.props.append(under)
            ch.props.append(out)
            if !fine.isEmpty { ch.fine[CrowdMesh.block(f.p), default: MeshData()].append(fine) }
            lamps(&ch)
        }

        /// The wall against the hill: damp at its foot, streaked down from its top, its bands of paint.
        private func sides(_ m: inout MeshData) {
            let top = height - d.ceilingDrop(0), wet = look.walk + look.damp
            var cuts = [look.walk, wet, top] + d.bands.flatMap { [$0.from, $0.to] }
            cuts = Array(Set(cuts.filter { $0 >= look.walk && $0 <= top })).sorted()
            let n = full ? 2 : 1
            for i in 0..<n {
                let a0 = Float(i) * 2 / Float(n), a1 = Float(i + 1) * 2 / Float(n)
                let fa = at(a0), fb = at(a1), sa = s + Double(a0), sb = s + Double(a1)
                for (y0, y1) in zip(cuts, cuts.dropFirst()) {
                    let band = d.bands.first { $0.from <= y0 + 0.001 && $0.to >= y1 - 0.001 }
                    func shade(_ s: Double, _ y: Float) -> SIMD3<Float> {
                        let damp = look.foot + (1 - look.foot) * min((y - look.walk) / look.damp, 1)
                        let worn = band == nil ? 0 : 0.1 + 0.16 * max(Noise.gradient(Float(s) * 0.31 + 0.5, y * 1.7, 973), 0)
                        let paint = simd_mix(band?.colour ?? inside, inside, SIMD3(repeating: worn))
                        return mossed(paint * (damp * day(s) * (band == nil ? 1 - d.deep * 0.5 : 1)), y - look.walk) * rain(s, y)
                    }
                    let v = [m.vertex(point(fa, wall, y0), shade(sa, y0), uv: cast), m.vertex(point(fb, wall, y0), shade(sb, y0), uv: cast),
                             m.vertex(point(fa, wall, y1), shade(sa, y1), uv: cast), m.vertex(point(fb, wall, y1), shade(sb, y1), uv: cast)]
                    m.quad(v[0], v[1], v[2], v[3])
                }
            }
        }

        /// The ceiling, darker the nearer the hill; the beam along the open side, down at each column by the design's drop.
        private func roof(_ under: inout MeshData, _ out: inout MeshData) {
            let c = ceiling, vault = d.arched ? frame : cast
            let a = day(s), b = day(s1)
            for (p, q) in zip(c, c.dropFirst()) {
                func shade(_ o: Float, _ k: Float) -> SIMD3<Float> { soffit * (k * (1 - d.deep * min(max((o - inner) / (wall - inner), 0), 1))) }
                let v = [under.vertex(point(f, p.x, p.y), shade(p.x, a), uv: vault), under.vertex(point(g, p.x, p.y), shade(p.x, b), uv: vault),
                         under.vertex(point(f, q.x, q.y), shade(q.x, a), uv: vault), under.vertex(point(g, q.x, q.y), shade(q.x, b), uv: vault)]
                under.quad(v[0], v[1], v[2], v[3])
            }
            let cuts = beamCuts, top = c.last?.y ?? height, lid = height + 0.6
            let ring: Float = d.arched && full ? 0.42 : 0
            for (i, (a0, a1)) in zip(cuts, cuts.dropFirst()).enumerated() {
                let fa = at(a0), fb = at(a1)
                let y0 = d.beamFoot(Float(s) + a0, height: height), y1 = d.beamFoot(Float(s) + a1, height: height)
                let sa = s + Double(a0), sb = s + Double(a1)
                // The stones of an arch, a shade apart.
                let stone: Float = ring > 0 ? 1.06 + 0.1 * (Noise.cell(Int32(Int(s * 2) + i), Int32(road.id), 976) - 0.5) : 1
                let edge = concrete * d.column.shade
                face(&under, point(fa, inner, y0), point(fb, inner, y1), point(fa, inner, max(top, y0)), point(fb, inner, max(top, y1)), inside * day(s), uv: frame)
                let outer = ring > 0 ? open - 0.05 : open
                face(&under, point(fa, outer, y0), point(fb, outer, y1), point(fa, inner, y0), point(fb, inner, y1), soffit * stone, uv: frame)
                if ring > 0 {
                    let r0 = min(y0 + ring, lid), r1 = min(y1 + ring, lid)
                    face(&out, point(fa, open - 0.05, y0), point(fb, open - 0.05, y1), point(fa, open - 0.05, r0), point(fb, open - 0.05, r1), edge * stone * 1.05, uv: frame)
                    face(&out, point(fa, open, r0), point(fb, open, r1), point(fa, open - 0.05, r0), point(fb, open - 0.05, r1), edge * stone, uv: frame)
                }
                let v = [out.vertex(point(fa, open, y0), edge * rain(sa, 3.4, salt: 7), uv: frame), out.vertex(point(fb, open, y1), edge * rain(sb, 3.4, salt: 7), uv: frame),
                         out.vertex(point(fa, open, lid), edge * rain(sa, height, salt: 7), uv: frame), out.vertex(point(fb, open, lid), edge * rain(sb, height, salt: 7), uv: frame)]
                out.quad(v[0], v[1], v[2], v[3])
            }
        }

        /// Where along the step the beam's underside turns: an arch by equal angles, so it's as round at its springing as at its
        /// crown.
        private var beamCuts: [Float] {
            guard d.drop > 0 else { return [0, 2] }
            guard d.arched else { return full ? [0, 0.5, 1, 1.5, 2] : [0, 1, 2] }
            let bay = Float(d.bay), half = (bay - d.column.head) / 2, from = Float(Int(s) % d.bay)
            let turns = stride(from: 0, through: 6, by: full ? 1 : 2).flatMap { k -> [Float] in
                let x = half * sin(Float(k) * .pi / 12)
                return [bay / 2 - x, bay / 2 + x]
            }
            return [0] + Set(turns.map { $0 - from }.filter { $0 > 0.02 && $0 < 1.98 }).sorted() + [2]
        }

        /// The columns on their kerb wall, one astride the step's start (the portal's own jamb stands at the first).
        private func columns(_ m: inout MeshData) {
            guard Int(s) % d.bay == 0, s != run?.from else { return }
            let c = d.column, foot = d.sill - 0.05, head = d.beamFoot(0, height: height) + 0.05
            let mid = open + d.thick / 2 - 0.05, dir = SIMD3(f.d.x, 0, f.d.y)
            /// A row's corners, round it from the road's side.
            func ring(_ r: SIMD3<Float>) -> [SIMD3<Float>] {
                let a = r.y / 2, b = r.z / 2, k = full ? min(c.chamfer, a * 0.8, b * 0.8) : 0, o = mid - c.lean * (1 - r.x), y = foot + (head - foot) * r.x
                let q: [SIMD2<Float>] = k > 0.01 ? [SIMD2(a, b - k), SIMD2(a, k - b), SIMD2(a - k, -b), SIMD2(k - a, -b), SIMD2(-a, k - b), SIMD2(-a, b - k), SIMD2(k - a, b), SIMD2(a - k, b)]
                    : [SIMD2(a, b), SIMD2(a, -b), SIMD2(-a, -b), SIMD2(-a, b)]
                return q.map { point(f, o + $0.x, y) + dir * $0.y }
            }
            let colour = concrete * c.shade
            for (r, t) in zip(c.rows, c.rows.dropFirst()) {
                let low = ring(r), high = ring(t), y0 = (head - foot) * r.x, y1 = (head - foot) * t.x
                for k in low.indices {
                    let n = (k + 1) % low.count
                    face(&m, low[k], low[n], high[k], high[n], mossed(colour, y0) * rain(s, y0 + 1, salt: 9), mossed(colour, y1) * rain(s, y1 + 1, salt: 9), uv: frame)
                }
            }
            guard c.buttress > 0, let r = c.rows.first else { return }
            // Its foot, down the slope outside the kerb wall.
            let b = min(r.z, 1.2) / 2, o0 = open - 0.1, top = d.sill - 0.02
            let at0 = [point(f, o0, top) - dir * b, point(f, o0, top) + dir * b], at1 = [point(f, o0 - c.buttress, -3) - dir * b, point(f, o0 - c.buttress, -3) + dir * b]
            let back = [point(f, o0, -3) - dir * b, point(f, o0, -3) + dir * b]
            face(&m, at1[0], at1[1], at0[0], at0[1], mossed(colour, 0), colour, uv: frame)
            for k in 0..<2 {
                let v = [at1[k], back[k], at0[k]].map { m.vertex($0, colour * 0.9, uv: frame) }
                m.tri(v[0], v[1], v[2])
            }
        }

        /// The floor: the road, and a raised walkway either side of it, from the kerb to the wall and to the columns' own kerb
        /// wall, over the bare ground of the verge.
        private func floor(_ under: inout MeshData, _ out: inout MeshData) {
            let kerb = RouteMap.halfWidth + 0.05, a = day(s)
            for (from, to) in [(kerb, wall), (-kerb, open + 0.35)] {
                along(&under, from, -0.3, from, look.walk, inside * look.foot, inside)
                along(&under, from, look.walk, to, look.walk, inside * a)
            }
            let edge = concrete * d.column.shade
            along(&out, open + 0.35, look.walk, open + 0.35, d.sill, edge * 0.88)
            along(&out, open + 0.35, d.sill, open - 0.15, d.sill, edge * 1.1)
            along(&out, open - 0.15, -3, open - 0.15, d.sill, mossed(edge, 0) * 0.94, mossed(edge, d.sill))
        }

        /// Ribs across the ceiling, each with a post down the wall where the design has them.
        private func ribs(_ m: inout MeshData) {
            guard let r = d.ribs, Int(s) % (full ? r.every : max(r.every, d.bay)) == 0, let run, s > run.from else { return }
            let fa = road.frame(max(s - Double(r.wide / 2), 0)), fb = road.frame(min(s + Double(r.wide / 2), road.line.length))
            var places = ceiling.map(\.x)
            if r.drop > 0 {
                let ends = min(r.reach, (wall - inner) / 2 - 0.1)
                places += [wall - ends, inner + ends]
            }
            places = Array(Set(places)).sorted(by: >)
            func low(_ o: Float) -> Float { ceiling(o) - r.deep - r.drop * max(0, 1 - min(wall - o, o - inner) / r.reach) }
            let from = m.colors.count, colour = soffit * (r.shade * day(s))
            func shade(_ o: Float) -> SIMD3<Float> { colour * (1 - d.deep * min(max((o - inner) / (wall - inner), 0), 1)) }
            for (p, q) in zip(places, places.dropFirst()) {
                let y0 = low(p), y1 = low(q), c0 = shade(p), c1 = shade(q)
                func side(_ fr: RoadFrame, _ k: Float) {
                    let v = [m.vertex(point(fr, p, y0), c0 * k, uv: frame), m.vertex(point(fr, p, ceiling(p) + 0.05), c0 * k * 0.85, uv: frame),
                             m.vertex(point(fr, q, y1), c1 * k, uv: frame), m.vertex(point(fr, q, ceiling(q) + 0.05), c1 * k * 0.85, uv: frame)]
                    m.quad(v[0], v[1], v[2], v[3])
                }
                side(fa, 1.12)
                side(fb, 1.12)
                let v = [m.vertex(point(fa, p, y0), c0, uv: frame), m.vertex(point(fb, p, y0), c0, uv: frame), m.vertex(point(fa, q, y1), c1, uv: frame), m.vertex(point(fb, q, y1), c1, uv: frame)]
                m.quad(v[0], v[1], v[2], v[3])
            }
            if r.post > 0 {
                let o = wall - r.post, top = low(wall - r.post) + 0.02, tone = inside * (r.shade * day(s))
                face(&m, point(fa, o, look.walk), point(fb, o, look.walk), point(fa, o, top), point(fb, o, top), tone * look.foot, tone * 1.08, uv: frame)
                for fr in [fa, fb] {
                    face(&m, point(fr, o, look.walk), point(fr, wall, look.walk), point(fr, o, top), point(fr, wall, top), tone * look.foot, tone, uv: frame)
                }
            }
            m.mark(from: from, as: WorldSurfaces.roofed)
        }

        /// What's fixed to it: the lamps' housings, the cable tray along the wall; and the ice along its open edge.
        private func trim(_ m: inout MeshData, _ out: inout MeshData) {
            guard full else { return }
            let from = m.colors.count
            if let t = d.tray {
                let o = wall - 0.28
                along(&m, o, t.height, o, t.height + 0.09, t.colour)
                along(&m, wall, t.height, o, t.height, t.colour * 0.7)
                along(&m, wall - 0.02, t.height + 0.16, wall - 0.1, t.height + 0.16, t.colour * 0.5)
            }
            if let h = d.lamps.housing, let (a, b) = lit(over: 0.12) {
                let l = d.lamps, fa = at(a), fb = at(b), y = ceiling(l.out) - l.under, half = l.wide / 2 + 0.06
                for o in [l.out - half, l.out + half] { face(&m, point(fa, o, y - 0.05), point(fb, o, y - 0.05), point(fa, o, y + 0.12), point(fb, o, y + 0.12), h) }
                for (fr, end) in [(fa, a), (fb, b)] where end > 0.001 && end < 1.999 {
                    face(&m, point(fr, l.out - half, y - 0.05), point(fr, l.out + half, y - 0.05), point(fr, l.out - half, y + 0.12), point(fr, l.out + half, y + 0.12), h)
                }
                face(&m, point(fa, l.out - half, y + 0.12), point(fb, l.out - half, y + 0.12), point(fa, l.out + half, y + 0.12), point(fb, l.out + half, y + 0.12), h * 0.8)
                // Its two rods up to the ceiling.
                if l.under > 0.2 {
                    let mid = (a + b) / 2, fm = at(mid), dir = SIMD3(fm.d.x, 0, fm.d.y) * 0.03
                    face(&m, point(fm, l.out, y) - dir, point(fm, l.out, y) + dir, point(fm, l.out, ceiling(l.out) + 0.05) - dir, point(fm, l.out, ceiling(l.out) + 0.05) + dir, h)
                }
            }
            m.mark(from: from, as: WorldSurfaces.roofed)
            if let ice = d.icicles {
                let dir = SIMD3(f.d.x, 0, f.d.y), across = SIMD3(f.r.x, 0, f.r.y)
                let n = Int((2 / ice.every).rounded())
                for k in 0..<max(n, 1) {
                    let i = Int32(Int(s) / 2 * 16 + k), roll = Noise.cell(i, Int32(road.id), 977)
                    // (In clumps, with bare edge between.)
                    guard Noise.gradient(Float(s) * 0.21 + Float(k) * 0.05, 0.7, 978) > -0.18 else { continue }
                    let a = (Float(k) + Noise.cell(i, Int32(road.id), 979)) * 2 / Float(max(n, 1)), fr = at(a)
                    let long = ice.length.lowerBound + (ice.length.upperBound - ice.length.lowerBound) * roll * roll, r = 0.025 + long * 0.055
                    let top = point(fr, open + 0.02, d.beamFoot(Float(s) + a, height: height) + 0.06), tip = top - SIMD3(0, long + 0.06, 0)
                    let ring = [top + dir * r, top - dir * r * 0.5 + across * r * 0.87, top - dir * r * 0.5 - across * r * 0.87]
                    for q in 0..<3 {
                        let v = [m.vertex(ring[q], ice.colour * 0.86, alpha: WorldSurfaces.shineFrom + 0.004), m.vertex(ring[(q + 1) % 3], ice.colour * 0.86, alpha: WorldSurfaces.shineFrom + 0.004),
                                 m.vertex(tip, ice.colour, alpha: WorldSurfaces.shineFrom + 0.004)]
                        m.tri(v[0], v[1], v[2])
                    }
                }
            }
        }

        /// The stretch of the step under a lamp (metres on from its start), each lamp in the middle of its own length of the gallery
        /// and `over` longer at both ends; nil under none.
        private func lit(over: Float = 0) -> (Float, Float)? {
            let every = Float(d.lamps.every), long = min(d.lamps.long + 2 * over, every)
            let from = Float(Int(s) % d.lamps.every), a = max((every - long) / 2 - from, 0), b = min((every + long) / 2 - from, Float(s1 - s))
            return b - a > 0.01 ? (a, b) : nil
        }

        /// The lamps under the roof, the line of light along the wall, the reflectors, and the light they throw at night.
        private func lamps(_ ch: inout Chunk) {
            let l = d.lamps, y = { (o: Float) in ceiling(o) - l.under }
            if let (a, b) = lit() {
                let fa = at(a), fb = at(b), half = l.wide / 2, low = y(l.out) - 0.06, colour = l.colour * l.strength
                func strip(_ o0: Float, _ y0: Float, _ o1: Float, _ y1: Float) {
                    let v = [point(fa, o0, y0), point(fb, o0, y0), point(fa, o1, y1), point(fb, o1, y1)].map { ch.glow.vertex($0, colour) }
                    ch.glow.quad(v[0], v[1], v[2], v[3])
                }
                strip(l.out - half, low, l.out + half, low)
                strip(l.out - half, low, l.out - half, low + 0.1)
                strip(l.out + half, low, l.out + half, low + 0.1)
                for (fr, end) in [(fa, a), (fb, b)] where end > 0.001 && end < Float(s1 - s) - 0.001 {
                    let v = [point(fr, l.out - half, low), point(fr, l.out + half, low), point(fr, l.out - half, low + 0.1), point(fr, l.out + half, low + 0.1)].map { ch.glow.vertex($0, colour) }
                    ch.glow.quad(v[0], v[1], v[2], v[3])
                }
            }
            if Int(s) % l.every == l.every / 4 * 2 {
                let m = at(l.every % 4 == 0 ? 0 : 1), head = point(m, l.out, y(l.out) - 0.1)
                if l.halo > 0 { halo(&ch, head - SIMD3(0, 0.12, 0), color: l.colour * 0.5, size: l.halo) }
                if l.pool > 0 { pool(&ch, SIMD3(head.x, m.p.y + LightPools.lift, head.z), radius: l.pool, color: l.colour * l.light) }
            }
            if Int(s) % d.lights == d.lights / 4 * 2 { ch.lamps.append(point(f, l.out, min(y(l.out), height - 0.1) - 0.4)) }
            if let line = d.line {
                let v = [point(f, wall - 0.03, line.height), point(g, wall - 0.03, line.height), point(f, wall - 0.03, line.height + line.width), point(g, wall - 0.03, line.height + line.width)]
                    .map { ch.glow.vertex($0, line.colour * line.strength) }
                ch.glow.quad(v[0], v[1], v[2], v[3])
            }
            if let studs = d.studs, Int(s) % studs.every == 0 {
                let dir = SIMD3(f.d.x, 0, f.d.y) * 0.05
                for (o, inwards, colour) in [(RouteMap.halfWidth + 0.03, Float(-0.03), studs.wall), (open + 0.33, 0.03, studs.open)] {
                    let y0 = o > 0 ? look.walk - 0.17 : d.sill - 0.17
                    let v = [point(f, o + inwards, y0) - dir, point(f, o + inwards, y0) + dir, point(f, o + inwards, y0 + 0.1) - dir, point(f, o + inwards, y0 + 0.1) + dir].map { ch.glow.vertex($0, colour) }
                    ch.glow.quad(v[0], v[1], v[2], v[3])
                    for k: Float in [-1, 1] {
                        let e = [point(f, o, y0) + dir * k, point(f, o + inwards, y0) + dir * k, point(f, o, y0 + 0.1) + dir * k, point(f, o + inwards, y0 + 0.1) + dir * k].map { ch.glow.vertex($0, colour) }
                        ch.glow.quad(e[0], e[1], e[2], e[3])
                    }
                }
            }
            // (Between two ribs' posts.)
            if let n = d.niche, let run, Int(s) % n.every == n.every / 4 * 2 + 2, s - run.from > 14, run.to - s > 14 {
                furnish(&ch, n.model, .place(point(f, wall, look.walk), yaw: yawFacing(f.r * -hill)), covered: true)
            }
        }
    }

    /// One 2 m step of a gallery: `first` and `last`, the ones its two mouths are at.
    static func galleryStep(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame, hill: Float, first: Bool, last: Bool) {
        guard let step = GalleryStep(w, road, s, f, hill: hill) else { return }
        step.build(&ch)
        galleryRoof(&ch, step)
        if first { step.portal(&ch, first: true) }
        if last { step.portal(&ch, first: false) }
    }
}
