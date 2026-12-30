import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// A gallery's mouth: a portal of its own standing out in front of it, its opening splayed outwards, a cope along its top,
/// a ring of cut stones or a line of light round it where the design has one, the gallery's name over the road; and beside
/// it a wing wall that steps up into the slope and holds it back.
extension RouteDressing.GalleryStep {
    func portal(_ ch: inout RouteDressing.Chunk, first: Bool) {
        let p = d.portal, away: Double = first ? -1 : 1, s0 = first ? s : s1
        let len = road.line.length
        /// The frame `out` metres in front of the gallery's end.
        func front(_ out: Float) -> RouteDressing.RoadFrame { road.frame(min(max(s0 + away * Double(out), 0), len)) }
        let fr = first ? f : g, fo = front(p.proud)
        var m = MeshData(), under = MeshData()
        // (Behind cut blocks it's what shows in their joints.)
        let built = (p.colour ?? concrete) * p.shade, stone = built * (p.blocks > 0 ? 0.74 : 1), top = height + p.crown, low: Float = -0.8
        let x0 = open - p.jamb, x1 = wall + max(p.splay + p.stones, p.splay) + 0.7

        // Its mouth, from the foot of the wall over the ceiling to the foot of the open side; and the same opened out.
        let c = ceiling
        let mouth = [SIMD2(wall, low)] + c + [SIMD2(inner, low)]
        let wide = [SIMD2(wall + p.splay, low)] + c.enumerated().map { i, q in
            SIMD2(q.x + (i == 0 ? p.splay : i == c.count - 1 ? -p.splay : 0), q.y + p.splay)
        } + [SIMD2(inner - p.splay, low)]
        for i in 0..<(mouth.count - 1) {
            face(&under, point(fr, mouth[i].x, mouth[i].y), point(fr, mouth[i + 1].x, mouth[i + 1].y), point(fo, wide[i].x, wide[i].y), point(fo, wide[i + 1].x, wide[i + 1].y),
                 mossed(stone * 0.8, min(mouth[i].y, mouth[i + 1].y) + 0.3), stone * 0.94, uv: frame)
        }
        under.mark(as: WorldSurfaces.roofed)

        // Its face: over the mouth, and down either side of it.
        func plate(_ o0: Float, _ y0: Float, _ o1: Float, _ y1: Float, _ fr: RouteDressing.RoadFrame, _ k: Float = 1) {
            // In rows, so the rain and the moss have somewhere to show.
            let n = max(Int(((y1 - y0) / 1.6).rounded(.up)), 1)
            for i in 0..<n {
                let a = y0 + (y1 - y0) * Float(i) / Float(n), b = y0 + (y1 - y0) * Float(i + 1) / Float(n)
                func tone(_ o: Float, _ y: Float) -> SIMD3<Float> { mossed(stone * k, y) * rain(Double(o) * 1.7 + s0, y, salt: 11) }
                let v = [m.vertex(point(fr, o0, a), tone(o0, a), uv: frame), m.vertex(point(fr, o1, a), tone(o1, a), uv: frame),
                         m.vertex(point(fr, o0, b), tone(o0, b), uv: frame), m.vertex(point(fr, o1, b), tone(o1, b), uv: frame)]
                m.quad(v[0], v[1], v[2], v[3])
            }
        }
        for i in 1..<(wide.count - 2) {
            let a = wide[i], b = wide[i + 1]
            let n = max(Int((abs(a.x - b.x) / 1.7).rounded(.up)), 1)
            for k in 0..<n {
                let q0 = a + (b - a) * (Float(k) / Float(n)), q1 = a + (b - a) * (Float(k + 1) / Float(n))
                func tone(_ o: Float, _ y: Float) -> SIMD3<Float> { stone * rain(Double(o) * 1.7 + s0, y, salt: 11) }
                let v = [m.vertex(point(fo, q0.x, q0.y), tone(q0.x, 3), uv: frame), m.vertex(point(fo, q1.x, q1.y), tone(q1.x, 3), uv: frame),
                         m.vertex(point(fo, q0.x, top), tone(q0.x, top), uv: frame), m.vertex(point(fo, q1.x, top), tone(q1.x, top), uv: frame)]
                m.quad(v[0], v[1], v[2], v[3])
            }
        }
        plate(wide[0].x, low, x1, top, fo)
        plate(x0, low - 2.2, wide[wide.count - 1].x, top, fo)
        // Its open side, its back over the roof and beside the first column, and its end against the slope.
        face(&m, point(fr, x0, low - 2.2), point(fo, x0, low - 2.2), point(fr, x0, top), point(fo, x0, top), mossed(stone * 0.94, 0), stone * 0.94, uv: frame)
        face(&m, point(fr, x1, low), point(fo, x1, low), point(fr, x1, top), point(fo, x1, top), mossed(stone * 0.94, 0), stone * 0.94, uv: frame)
        plate(x0, height + 0.5, x1, top, fr, 0.92)
        plate(x0, low - 2.2, open, height + 0.5, fr, 0.92)
        /// The mouth's top over a place across the road.
        func mouthTop(_ o: Float) -> Float {
            for (a, b) in zip(wide.dropFirst(), wide.dropFirst(2)) where o <= a.x && o >= b.x && a.x > b.x { return a.y + (b.y - a.y) * (a.x - o) / (a.x - b.x) }
            return low
        }
        if p.blocks > 0 {
            let reach = p.stones * 0.5
            courses(&m, front(p.proud + 0.03), from: x0, to: x1, top: top) { o, y0, y1 in
                let c = min(max(o, wide[wide.count - 1].x), wide[0].x)
                return abs(o - c) >= reach || (y0 + y1) / 2 > max(mouthTop(c), wide[1].y) + reach
            } tone: { o, y in mossed(built, y) * rain(Double(o) * 1.7 + s0, y, salt: 11) }
        }
        /// A length of moulding across its face: from `d0` to `d1` metres out in front of the gallery's end.
        func bar(_ o0: Float, _ o1: Float, _ y0: Float, _ y1: Float, _ d0: Float, _ d1: Float, _ colour: SIMD3<Float>, slope: Float = 0) {
            let a = front(d0), b = front(d1)
            face(&m, point(b, o0, y0), point(b, o1, y0), point(b, o0, y1 - slope), point(b, o1, y1 - slope), colour, uv: frame)
            face(&m, point(b, o0, y1 - slope), point(b, o1, y1 - slope), point(a, o0, y1), point(a, o1, y1), colour * 1.06, uv: frame)
            face(&m, point(a, o0, y0), point(a, o1, y0), point(b, o0, y0), point(b, o1, y0), colour * 0.6, uv: frame)
            for o in [o0, o1] { face(&m, point(a, o, y0), point(b, o, y0), point(a, o, y1), point(b, o, y1 - slope), colour * 0.88, uv: frame) }
        }
        // Its top, stepped up over its name where the design has it, each step under a cope of its own.
        let lip: Float = 0.12, rise: Float = 0.24, cope = built * 1.08, mid = (wall + inner) / 2
        let cap = snowy.map { simd_mix($0, cope, SIMD3(repeating: 0.1)) } ?? cope * 1.06
        func coped(_ o0: Float, _ o1: Float, _ y: Float) {
            let ca = front(p.proud + lip), cb = front(-lip)
            bar(o0, o1, y - 0.02, y + rise, -lip, p.proud + lip, cope)
            face(&m, point(cb, o0, y - 0.02), point(cb, o1, y - 0.02), point(cb, o0, y + rise), point(cb, o1, y + rise), cope, uv: frame)
            face(&m, point(ca, o0, y + rise + 0.004), point(ca, o1, y + rise + 0.004), point(cb, o0, y + rise + 0.004), point(cb, o1, y + rise + 0.004), cap, uv: frame)
        }
        if p.raised > 0 {
            let step = p.raised / 2, half: [Float] = [4.4, 3.3]
            for (k, h) in half.enumerated() {
                bar(mid - h, mid + h, top + (k == 0 ? 0 : step), top + step * Float(k + 1), 0, p.proud, built)
                face(&m, point(fr, mid - h, top), point(fr, mid + h, top), point(fr, mid - h, top + step * Float(k + 1)), point(fr, mid + h, top + step * Float(k + 1)), built * 0.9, uv: frame)
            }
            coped(x0 - lip, mid - half[0], top)
            coped(mid + half[0], x1, top)
            for k: Float in [-1, 1] {
                let e = [mid + k * (half[0] + 0.05), mid + k * half[1]].sorted()
                coped(e[0], e[1], top + step)
            }
            coped(mid - half[1] - 0.05, mid + half[1] + 0.05, top + p.raised)
        } else {
            coped(x0 - lip, x1, top)
        }
        // A moulding under it, on brackets.
        if p.cornice > 0 {
            let y = top - 0.02, deep = p.cornice
            bar(x0 - 0.05, x1, y - deep * 0.45, y, p.proud, min(p.proud + 0.16, 0.78), built * 1.05)
            let n = max(Int((x1 - x0) / 0.95), 1)
            for i in 0...n where full || i % 2 == 0 {
                let o = x0 + 0.12 + (x1 - x0 - 0.24) * Float(i) / Float(n)
                bar(o - 0.13, o + 0.13, y - deep, y - deep * 0.45, p.proud, min(p.proud + 0.12, 0.76), built)
            }
        }
        // Buttresses either side of its mouth, their heads sloping back into it.
        if p.buttress > 0 {
            let out = min(p.proud + 0.34, 0.79), high = top - p.cornice - 0.35
            for (o0, o1) in [(x0 - 0.02, x0 + min(p.buttress, inner - p.splay - p.stones * 0.8 - x0)), (x1 - min(p.buttress, x1 - wall - p.splay - p.stones * 0.8), x1)] where o1 > o0 + 0.2 {
                bar(o0, o1, low - 2.2, high, p.proud, out, mossed(built * 1.02, 1.2), slope: 0.45)
                bar(o0 - 0.04, o1 + 0.04, low - 2.2, 0.75, p.proud, min(out + 0.04, 0.8), mossed(built * 0.98, 0.2), slope: 0.12)
            }
        }
        // The slope's turf, or its snow, over its shoulders.
        if p.turf {
            let half: Float = p.raised > 0 ? 4.45 : 0
            for (o0, o1) in half > 0 ? [(x0 - lip, mid - half), (mid + half, x1)] : [(x0 - lip, x1)] {
                turf(&ch.props, front(-lip - 0.05), front(p.proud + lip + 0.04), from: o0, to: o1) { _ in top + rise }
            }
        }

        // A ring of cut stones round the mouth, no two quite the same.
        let line = Self.spaced(wide, every: full ? 0.75 : 1.5)
        func outwards(_ i: Int) -> SIMD2<Float> {
            let a = line[max(i - 1, 0)], b = line[min(i + 1, line.count - 1)], t = simd_normalize(b - a)
            return SIMD2(t.y, -t.x) * (simd_dot(SIMD2(t.y, -t.x), line[i] - SIMD2(0, height * 0.45)) < 0 ? -1 : 1)
        }
        if p.stones > 0 {
            let out = front(p.proud + 0.07)
            for i in 0..<(line.count - 1) where max(line[i].y, line[i + 1].y) > low + 0.01 {
                let k = 1.14 + 0.34 * (Noise.cell(Int32(i), Int32(Int(s0)), 981) - 0.5), long = p.stones * (i % 2 == 0 ? 1 : 0.8)
                let a = line[i], b = line[i + 1], a1 = a + outwards(i) * long, b1 = b + outwards(i + 1) * long
                let gap = (b - a) * 0.025
                let tone = mossed(built * k, min(a.y, b.y))
                face(&m, point(out, a.x + gap.x, a.y + gap.y), point(out, b.x - gap.x, b.y - gap.y), point(out, a1.x + gap.x, a1.y + gap.y), point(out, b1.x - gap.x, b1.y - gap.y), tone, uv: frame)
                face(&m, point(out, a1.x, a1.y), point(out, b1.x, b1.y), point(fo, a1.x, a1.y), point(fo, b1.x, b1.y), tone * 0.7, uv: frame)
                face(&m, point(out, a.x, a.y), point(out, b.x, b.y), point(fo, a.x, a.y), point(fo, b.x, b.y), tone * 0.8, uv: frame)
            }
        }
        // The line of light round it.
        if let l = d.line, l.portal {
            let out = front(p.proud + (p.stones > 0 ? 0.1 : 0.04)), at = p.stones + 0.16, ring = Self.spaced(wide, every: 40)
            for i in 0..<(ring.count - 1) {
                func off(_ k: Int, _ by: Float) -> SIMD2<Float> {
                    let q = ring[k], corner = SIMD2<Float>(q.x > 0 ? 1 : -1, 1)
                    return k == 0 || k == ring.count - 1 ? SIMD2(q.x + corner.x * by, 0.35) : SIMD2(q.x + (k == 1 || k == ring.count - 2 ? corner.x * by : 0), q.y + by)
                }
                let v = [off(i, at), off(i + 1, at), off(i, at + l.width * 1.4), off(i + 1, at + l.width * 1.4)].map { ch.glow.vertex(point(out, $0.x, $0.y), l.colour * l.strength) }
                ch.glow.quad(v[0], v[1], v[2], v[3])
            }
        }
        // Its name and how long it is, over the road.
        if let b = d.board, let name = run?.name, let run {
            let crown = c.map(\.y).max() ?? height, y = p.cornice > 0 ? top - p.cornice - b.height / 2 - 0.02 : (crown + p.splay + p.stones * 0.5 + top) / 2 + (p.stones > 0 ? 0.12 : 0)
            let out = front(p.proud + 0.06), look = SIMD2(Float(away), Float(away)) * fr.d
            ch.banners.append(RouteDressing.Banner(art: .flat(name.uppercased(), "\(Int(run.to - run.from)) M", fill: b.fill, text: b.text), position: point(out, (wall + inner) / 2, y),
                                                   yaw: yawFacing(-look), width: b.width, height: b.height))
        }
        // The ends of its walkways, and of the kerb wall under the columns.
        for (o0, o1, y) in [(wall, RouteMap.halfWidth + 0.05, look.walk), (-RouteMap.halfWidth - 0.05, open + 0.35, look.walk), (open + 0.35, open - 0.15, d.sill)] {
            face(&m, point(fr, o0, -0.3), point(fr, o1, -0.3), point(fr, o0, y), point(fr, o1, y), inside * look.foot, inside, uv: cast)
        }
        m.mark(as: WorldSurfaces.hewn)
        wing(&m, &ch, fr, from: x1 - 0.02, at: s0, away: away)
        ch.props.append(under)
        m.mark(as: WorldSurfaces.hewn)
        ch.props.append(m)
    }

    /// Courses of cut blocks laid on a wall's face, each `portal.blocks` high and about twice as long, half a block on from the
    /// course under it, no two quite the same shade. `clear`: whether the wall is there at a place across, between two heights.
    private func courses(_ m: inout MeshData, _ fr: RouteDressing.RoadFrame, from: Float, to: Float, top: Float,
                         clear: (Float, Float, Float) -> Bool, tone: (Float, Float) -> SIMD3<Float>) {
        let high = d.portal.blocks * (full ? 1 : 1.6), long = high * 2.1, gap: Float = 0.018, foot: Float = -0.7
        for row in 0..<max(Int(((top - foot) / high).rounded(.up)), 0) {
            let y0 = foot + Float(row) * high, y1 = min(y0 + high, top)
            guard y1 - y0 > 0.12 else { continue }
            var o = from - (row % 2 == 0 ? 0 : long / 2), i: Int32 = 0
            while o < to {
                i += 1
                var a = max(o, from), b = min(o + long, to)
                o += long
                // Cut short where the wall ends (its mouth, its top).
                while a < b, !clear(a, y0, y1) { a += 0.08 }
                while b > a, !clear(b, y0, y1) { b -= 0.08 }
                guard b - a > 0.14, clear((a + b) / 2, y0, y1) else { continue }
                let k = 1.02 + 0.2 * (Noise.cell(i, Int32(row) &+ Int32(Int(s)), 983) - 0.5)
                let v = [(a + gap, y0 + gap), (b - gap, y0 + gap), (a + gap, y1 - gap), (b - gap, y1 - gap)].map { m.vertex(point(fr, $0.0, $0.1), tone($0.0, $0.1) * k, uv: frame) }
                m.quad(v[0], v[1], v[2], v[3])
            }
        }
    }

    /// Turf (or snow) lying along a wall's top and hanging over its front, its edge ragged: `behind` and `ahead`, the frames at
    /// its back and at its overhang.
    private func turf(_ m: inout MeshData, _ behind: RouteDressing.RoadFrame, _ ahead: RouteDressing.RoadFrame, from: Float, to: Float, top: (Float) -> Float) {
        guard to - from > 0.3 else { return }
        let n = max(Int(((to - from) / (full ? 0.45 : 1.2)).rounded(.up)), 1), q = point(f, Galleries.back, 0), ground = w.ground(q.x, q.z)
        let colour = w.groundLook(ground, x: q.x, z: q.z, slope: 0.1).colour
        let rows = (0...n).map { i -> [UInt32] in
            let o = from + (to - from) * Float(i) / Float(n), y = top(o), roll = Noise.gradient(o * 0.9 + Float(s), 0.4, 984)
            let hang = 0.16 + 0.34 * abs(Noise.gradient(o * 1.7 + Float(s), 0.7, 985)) + 0.1 * Noise.gradient(o * 5.1, 0.2, 986)
            let k = 1 + 0.14 * roll
            return [m.vertex(point(behind, o, y - 0.05), colour * k), m.vertex(point(behind, o, y + 0.2 + 0.1 * roll), colour * k), m.vertex(point(ahead, o, y + 0.12 + 0.08 * roll), colour * k * 0.96),
                    m.vertex(point(ahead, o, y - hang), colour * 0.6)]
        }
        for (a, b) in zip(rows, rows.dropFirst()) { for k in 0..<3 { m.quad(a[k], b[k], a[k + 1], b[k + 1]) } }
    }

    /// The colour the snow lies in on what's level, up where it lies; nil below.
    var snowy: SIMD3<Float>? {
        guard f.p.y > w.snowline - 60 else { return nil }
        let q = point(f, Galleries.back, 0), ground = w.ground(q.x, q.z)
        return w.groundLook(ground, x: q.x, z: q.z, slope: 0).colour
    }
    private typealias Galleries = RouteDressing.Galleries

    /// The wing wall from the portal to where the hillside comes up to the roof: cast in lengths, a joint between each two,
    /// their tops stepping up over the slope behind them (or running up it), moss at their feet.
    private func wing(_ m: inout MeshData, _ ch: inout RouteDressing.Chunk, _ fr: RouteDressing.RoadFrame, from: Float, at s0: Double, away: Double) {
        let far = Galleries.reach(w, road, s0, hill: hill), back = Galleries.roofBack(w, fr, reach: far, hill: hill)
        guard far > from + 0.3 else { return }
        let p = d.portal, built = (p.colour ?? concrete) * (p.shade * 0.95), colour = built * (p.blocks > 0 ? 0.74 : 1)
        let rise = (back.y - fr.p.y - height - 0.9) / max(far - wall, 1)
        func slope(_ o: Float) -> Float { height + 0.9 + rise * (o - wall) }
        let into = SIMD3(fr.d.x, 0, fr.d.y) * Float(-away) * p.cope, out = SIMD3(fr.d.x, 0, fr.d.y) * (0.03 * Float(away))
        // (The bank behind bellies up a little over the straight line between its two ends.)
        let over: Float = 0.42, long = min(look.joint, p.steps ? 4 : look.joint)
        /// How high the slope in front of it is, for the moss at its foot.
        func ground(_ o: Float) -> Float {
            let q = point(fr, o, 0)
            return w.ground(q.x, q.z).h - q.y
        }
        func topped(_ o: Float) -> Float {
            guard p.steps else { return slope(o) + over }
            let k = ((o - from) / long).rounded(.down), a = from + k * long
            return max(slope(a), slope(min(a + long, far))) + over
        }
        if p.blocks > 0 {
            let face = road.frame(min(max(s0 + away * 0.03, 0), road.line.length))
            courses(&m, face, from: from, to: far, top: max(topped(from), topped(far - 0.01))) { o, _, y1 in y1 <= topped(min(o, far - 0.01)) + 0.02 && y1 > ground(o) - 0.1 } tone: { o, y in
                mossed(built, y - max(ground(o), 0)) * rain(Double(o) * 1.3 + s0, min(y, height), salt: 13)
            }
        }
        if p.turf {
            let a = road.frame(min(max(s0 - away * Double(p.cope), 0), road.line.length)), b = road.frame(min(max(s0 + away * 0.12, 0), road.line.length))
            turf(&ch.props, a, b, from: from, to: far) { topped(min($0, far - 0.01)) }
        }
        var o = from, last: Float?
        while o < far - 0.05 {
            let e = min(o + long, far)
            let y0 = p.steps ? max(slope(o), slope(e)) + over : slope(o) + over, y1 = p.steps ? y0 : slope(e) + over
            // Three rows: its foot in the damp, its face, its streaked top.
            let rows: [(Float, Float)] = [(-0.8, -0.8), (1.1, 1.1), (y0 * 0.6, y1 * 0.6), (y0, y1)]
            // What's painted along the wall inside runs out along it, into the slope.
            if p.bands {
                for band in d.bands where band.to < min(y0, y1) {
                    let v = [point(fr, o, band.from) + out, point(fr, e, band.from) + out, point(fr, o, band.to) + out, point(fr, e, band.to) + out]
                    face(&m, v[0], v[1], v[2], v[3], band.colour * 0.94, uv: frame)
                }
            }
            for (a, b) in zip(rows, rows.dropFirst()) {
                func tone(_ o: Float, _ y: Float) -> SIMD3<Float> { mossed(colour, y - max(ground(o), 0)) * rain(Double(o) * 1.3 + s0, min(y, height), salt: 13) * (y < 0.3 ? 0.85 : 1) }
                let n = full ? max(Int((e - o).rounded(.up)), 1) : 1
                for k in 0..<n {
                    let t0 = Float(k) / Float(n), t1 = Float(k + 1) / Float(n), p0 = o + (e - o) * t0, p1 = o + (e - o) * t1
                    let v = [(p0, a.0 + (a.1 - a.0) * t0), (p1, a.0 + (a.1 - a.0) * t1), (p0, b.0 + (b.1 - b.0) * t0), (p1, b.0 + (b.1 - b.0) * t1)]
                        .map { m.vertex(point(fr, $0.0, $0.1), tone($0.0, $0.1), uv: cast) }
                    m.quad(v[0], v[1], v[2], v[3])
                }
            }
            let cap = snowy ?? colour * 1.12
            face(&m, point(fr, o, y0), point(fr, e, y1), point(fr, o, y0) + into, point(fr, e, y1) + into, cap, uv: frame)
            // The step up to it, and the joint beside it.
            if let last, abs(y0 - last) > 0.02 {
                face(&m, point(fr, o, min(last, y0)), point(fr, o, min(last, y0)) + into, point(fr, o, max(last, y0)), point(fr, o, max(last, y0)) + into, colour * 0.9, uv: frame)
            }
            if last != nil, p.blocks == 0 {
                let high = min(last ?? y0, y0)
                face(&m, point(fr, o - 0.05, -0.8) + out * 1.5, point(fr, o + 0.05, -0.8) + out * 1.5, point(fr, o - 0.05, high) + out * 1.5, point(fr, o + 0.05, high) + out * 1.5, colour * look.foot * 0.9)
            }
            last = y1
            o = e
        }
    }

    /// A line of places with more between them, none further than `every` apart.
    static func spaced(_ line: [SIMD2<Float>], every: Float) -> [SIMD2<Float>] {
        var out = Array(line.prefix(1))
        for (a, b) in zip(line, line.dropFirst()) {
            let n = max(Int((simd_distance(a, b) / every).rounded()), 1)
            for k in 1...n { out.append(a + (b - a) * (Float(k) / Float(n))) }
        }
        return out
    }
}
