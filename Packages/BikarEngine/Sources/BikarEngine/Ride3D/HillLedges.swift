import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// Ledges on the hills and cliffs (Base/hills.json, `HillBook`). The ground's own mesh is one smooth sheet, so however
/// its shader paints it a cliff hangs like cloth. These are laid on it along its contours, a bed apart: a flat top that
/// takes the sun, the turf or the snow, a broken upright face, and a foot that leans back into shade. They're part of
/// the tile's own ground mesh (no draw of their own), in the ground's own shader and colours. Only looks:
/// `WorldModel.ground`, which the road, the placements and the riding read, knows nothing of them, and none is near a
/// road.
enum HillLedges {
    /// The ground a tile lays them on, as it's drawn.
    struct Ground {
        /// The drawn height at a point of the tile.
        var surface: (SIMD2<Float>) -> Float
        /// How steep it is there (0 level, 1 sheer).
        var slope: (SIMD2<Float>) -> Float
        /// Whether a ledge may stand there.
        var open: (SIMD2<Float>, Float) -> Bool
        /// How far a point is beyond where a sheer wall's ledges may begin beside a road.
        var room: (SIMD2<Float>) -> Float
        /// The ground's colour and what it's made of (the mesh's second channel) at a point, were it this steep.
        var look: (SIMD2<Float>, Float) -> (colour: SIMD3<Float>, surface: SIMD2<Float>)
        /// How much of the sun reaches a point.
        var sun: (SIMD3<Float>) -> Float
    }

    /// Lays a tile's ledges, and gives back where scrub could stand on them. `alpha`: what the ground's mesh carries in its colours' fourth channel here.
    @discardableResult static func lay(_ book: HillBook.Ledges, lo: SIMD2<Float>, size: Float, sp: Float, lod: Int, seed: UInt32, on g: Ground, alpha: Float = 1, into m: inout MeshData) -> [SIMD3<Float>] {
        var stands: [SIMD3<Float>] = []
        guard lod < book.least.count else { return stands }
        let least = book.least[lod], hi = lo + SIMD2(repeating: size)
        let cell = book.cell
        // How far either side the lie of the ground is read: the drawn cells' own size, so a ledge lies on what's drawn.
        let own = max(3, sp * 0.5)
        func inside(_ p: SIMD2<Float>) -> Bool { p.x >= lo.x && p.x <= hi.x && p.y >= lo.y && p.y <= hi.y }
        func gradient(_ p: SIMD2<Float>, _ e: Float) -> SIMD2<Float> {
            let a = SIMD2(min(max(p.x - e, lo.x), hi.x), min(max(p.x + e, lo.x), hi.x)), b = SIMD2(min(max(p.y - e, lo.y), hi.y), min(max(p.y + e, lo.y), hi.y))
            return SIMD2((g.surface(SIMD2(a.y, p.y)) - g.surface(SIMD2(a.x, p.y))) / max(a.y - a.x, 0.1),
                         (g.surface(SIMD2(p.x, b.y)) - g.surface(SIMD2(p.x, b.x))) / max(b.y - b.x, 0.1))
        }
        let i0 = Int32((lo.x / cell).rounded(.down)), i1 = Int32((hi.x / cell).rounded(.down))
        let j0 = Int32((lo.y / cell).rounded(.down)), j1 = Int32((hi.y / cell).rounded(.down))
        for j in j0...j1 {
            for i in i0...i1 {
                let k0 = Noise.hash(i, j, seed &+ 7411)
                let rx = Float(k0 & 0xFFFF) / 65536, ry = Float(k0 >> 16) / 65536
                let c = SIMD2(Float(i) + 0.15 + 0.7 * rx, Float(j) + 0.15 + 0.7 * ry) * cell
                guard inside(c) else { continue }
                // In outcrops, with open slope between them, but on a cliff everywhere.
                let slope = g.slope(c), gather = Noise.fbm(c.x / 110, c.y / 110, seed &+ 7410, octaves: 2)
                let clump: Float = sstep(-0.12, 0.22, gather) * 1.5
                let share: Float = book.share(at: slope) * mix(clump, 1, sstep(0.3, 0.55, slope))
                guard share > 0.02 else { continue }
                // On a cliff they're bigger, and follow its broad face rather than each fold in it.
                let sheer = sstep(0.5, 0.72, slope), beside = 1 - sstep(25, 110, g.room(c))
                // (Beside a road they're a wall's courses: smaller, and never far out towards it.)
                let scale = 1 + (book.sheer - 1) * sheer * (1 - beside), flush = sstep(0.3, 0.5, slope), wide = max(own, 24 * sheer * (1 - 0.6 * beside))
                let y0 = g.surface(c), d0 = gradient(c, wide), fall = simd_length(d0)
                guard fall > 0.25, g.open(c, y0) else { continue }
                // The beds dip a little across the country.
                let dip = c.x * 0.021 - c.y * 0.034
                let reach = min(fall * cell * 0.5, 160)
                let first = Int32(((y0 - dip - reach) / book.bed).rounded(.up)), last = Int32(((y0 - dip + reach) / book.bed).rounded(.down))
                guard first <= last else { continue }
                for bed in first...last {
                    let k = Noise.hash(bed, Int32(truncatingIfNeeded: k0 >> 3), seed &+ 7412)
                    guard Float(k & 0xFFFF) / 65536 < share else { continue }
                    // Many short ones, a few long.
                    let r = Float(k >> 16) / 65536, long = (book.length.lowerBound + (book.length.upperBound - book.length.lowerBound) * r * r) * scale
                    guard long >= least else { continue }
                    let k1 = Noise.hash(Int32(truncatingIfNeeded: k >> 1), bed, seed &+ 7413)
                    let jog = Float(k1 & 0xFF) / 255 - 0.5, big = Float((k1 >> 8) & 0xFF) / 255
                    let y = (Float(bed) + jog * 0.5) * book.bed + dip
                    add(book, from: c - d0 / (fall * fall) * (y0 - y), y: y, long: long, face: (book.height.lowerBound + (book.height.upperBound - book.height.lowerBound) * (0.65 * r + 0.35 * big)) * scale,
                        most: min(book.proud * scale * mix(1, book.cliff, flush), 1.2 + 0.5 * max(g.room(c), 0)), beside: beside, flush: flush, lod: lod, key: k1, gradient: { gradient($0, wide) }, inside: inside, on: g, alpha: alpha, stands: &stands, into: &m)
                }
            }
        }
        return stands
    }

    /// One place along a ledge: where the slope is at its height, and which way it falls.
    private struct Station { var p: SIMD2<Float>; var out: SIMD2<Float>; var fall: Float }

    private static func add(_ book: HillBook.Ledges, from start: SIMD2<Float>, y: Float, long: Float, face: Float, most: Float, beside: Float, flush: Float, lod: Int, key: UInt32,
                            gradient: (SIMD2<Float>) -> SIMD2<Float>, inside: (SIMD2<Float>) -> Bool, on g: Ground, alpha: Float, stands: inout [SIMD3<Float>], into m: inout MeshData) {
        /// The place near `q` where the drawn ground is at the ledge's height, or nil where there's none (a hollow, a brow).
        func settle(_ q: SIMD2<Float>, _ turns: Int) -> Station? {
            var p = q
            for _ in 0..<turns {
                guard inside(p) else { return nil }
                let d = gradient(p), f = simd_length(d)
                guard f > 0.3 else { return nil }
                let step = (y - g.surface(p)) / f
                p += d / f * min(max(step, -12), 12)
            }
            guard inside(p) else { return nil }
            let d = gradient(p), f = simd_length(d)
            guard f > 0.3, abs(g.surface(p) - y) < 1.5 + f, g.open(p, y) else { return nil }
            return Station(p: p, out: -d / f, fall: f)
        }
        guard let middle = settle(start, 3) else { return }
        let steps = min((lod == 0 ? 5 : (lod == 1 ? 3 : 2)) + (long > 80 ? 1 : 0), 6), step = long / Float(steps * 2)
        var line = [middle]
        for way: Float in [1, -1] {
            var at = middle, side: [Station] = []
            for _ in 0..<steps {
                guard let next = settle(at.p + SIMD2(-at.out.y, at.out.x) * way * step, 2), simd_dot(next.out, at.out) > 0.2 else { break }
                side.append(next); at = next
            }
            line = way > 0 ? line + side : side.reversed() + line
        }
        guard line.count >= 3 else { return }
        let n = line.count
        func roll(_ i: Int, _ salt: Int32) -> Float { Float(Noise.hash(Int32(i), salt, key) & 0xFFFF) / 65536 }
        // How far its lip stands out at each place: nothing at the ends, and never one even curve. On a cliff it still stands
        // out by a good part of the most, or it would be a line.
        func edge(_ i: Int) -> Float { let t = abs(Float(i) / Float(n - 1) * 2 - 1); return t * t * t }
        let least = most * (0.35 + 0.4 * roll(0, 6))
        var proud: [Float] = (0..<n).map { i in
            guard i > 0, i < n - 1 else { return 0 }
            // (On a gentler slope it's a step, not a table.)
            let t = Float(i) / Float(n - 1), whole = min(max(face / (line[i].fall * 0.75), least), most) * min(0.3 + 0.45 * line[i].fall, 1)
            let end = min(t, 1 - t) * 2
            return whole * sqrt(end * (2 - end)) * (1 - book.broken + book.broken * 1.5 * roll(i, 1))
        }
        // It runs straight across a gully rather than in and out of it, as beds do: that's what breaks a cliff's folds.
        for _ in 0..<2 {
            let was = proud
            for i in 1..<(n - 1) {
                let a = line[i - 1].p + line[i - 1].out * was[i - 1], b = line[i + 1].p + line[i + 1].out * was[i + 1]
                proud[i] = min(max(was[i], simd_dot((a + b) / 2 - line[i].p, line[i].out)), was[i] + most)
            }
        }
        let mid = line[n / 2], out3 = SIMD3(mid.out.x, 0, mid.out.y)
        let lit = g.sun(SIMD3(mid.p.x, y + 1, mid.p.y) + out3 * proud[n / 2])
        // (On a cliff, and far off, its top is the rock's: turf and snow there are bright scraps. Beside a road grass grows on it.)
        let steep = g.slope(mid.p), top = g.look(mid.p, mix(lod < 2 ? min(book.top, steep) : 0.55 * steep, 0.75, sstep(0.3, 0.46, steep) * (1 - beside))), rock = g.look(mid.p, 0.75)
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ look: (colour: SIMD3<Float>, surface: SIMD2<Float>), shade: Float,
                  sky: (Float, Float), sun: Float, lean: SIMD3<Float>) {
            var normal = simd_cross(b - a, c - a) + simd_cross(d - b, c - b)
            guard simd_length_squared(normal) > 1e-6 else { return }
            normal = simd_normalize(simd_normalize(normal) + lean)
            let i = (a, b, c, d)
            var v: [UInt32] = []
            for (p, s) in [(i.0, sky.0), (i.1, sky.0), (i.2, sky.1), (i.3, sky.1)] {
                v.append(m.vertex(p, look.colour * shade, uv: SIMD2(sun, s), alpha: alpha))
                m.normals.append(normal)
                m.uvs2.append(look.surface)
            }
            m.quad(v[0], v[1], v[2], v[3])
        }
        func spot(_ i: Int, _ d: Float, _ y: Float) -> SIMD3<Float> { SIMD3(line[i].p.x + line[i].out.x * d, y, line[i].p.y + line[i].out.y * d) }
        // How far down the slope would take it, and how far its lip falls: chipped lower here and there, down into the slope at the ends.
        let down: [Float] = (0..<n).map { min(proud[$0] * line[$0].fall * (1 - book.undercut), face * 1.7) }
        let drop: [Float] = (0..<n).map { i in
            min(face * (book.slant.lowerBound + (book.slant.upperBound - book.slant.lowerBound) * roll(i, 3) + 0.4 * edge(i)), max(down[i] * 0.62, 0))
        }
        if lod < 2, steep < 0.5 || beside > 0.5 {
            for i in 1..<(n - 1) where proud[i] > 1.2 { stands.append(spot(i, proud[i] * 0.4, y - drop[i] * 0.4)) }
        }
        /// Halfway down its face, chipped back from the lip but never so far that the slope behind shows through it.
        func waist(_ i: Int) -> SIMD3<Float> {
            let h = y - drop[i] - max(down[i] - drop[i], 0) * 0.55, whole = proud[i]
            for k in [1 - book.chip * roll(i, 4), 1 - 0.4 * book.chip * roll(i, 4)] {
                let p = spot(i, whole * k, h)
                if g.surface(SIMD2(p.x, p.z)) < h - 0.12 * face { return p }
            }
            return spot(i, whole, h)
        }
        // The blocks along its face, each stepped in or out from the next, between the places' own.
        for i in 0..<(n - 1) {
            let a = proud[i], b = proud[i + 1]
            let shade = book.shade.lowerBound + (book.shade.upperBound - book.shade.lowerBound) * roll(i, 2)
            let dropA = drop[i], dropB = drop[i + 1]
            let lipA = spot(i, a, y - dropA), lipB = spot(i + 1, b, y - dropB)
            // Its top, from inside the slope to the lip. (On a cliff it's lit with the face it's part of, not as a table.)
            quad(spot(i, -0.8, y + 0.25), spot(i + 1, -0.8, y + 0.25), lipA, lipB, top, shade: 0.5 + 0.5 * shade, sky: (0.9, 1), sun: lit, lean: SIMD3(0, 0.6 * (1 - flush), 0) + out3 * flush)
            // Its face, down to where it meets the slope again: leaning in, and under a lip that stands well out, an overhang.
            let downA = down[i], downB = down[i + 1]
            let footA = spot(i, downA / line[i].fall * 0.97, y - downA - 0.8), footB = spot(i + 1, downB / line[i + 1].fall * 0.97, y - downB - 0.8)
            if lod < 2 {
                let waistA = waist(i), waistB = waist(i + 1)
                quad(lipA, lipB, waistA, waistB, rock, shade: shade, sky: (1, 0.9), sun: lit, lean: .zero)
                quad(waistA, waistB, footA, footB, rock, shade: shade, sky: (0.8, book.under), sun: lit * 0.6, lean: .zero)
            } else {
                quad(lipA, lipB, footA, footB, rock, shade: shade, sky: (1, book.under), sun: lit, lean: .zero)
            }
        }
    }
}
