import Foundation
import simd

/// The roofs of houses that aren't rectangles: the footprint taken apart into its wings, and a gabled roof over each, a
/// wing's ridge running back into the roof it joins.
extension OSMBuildings {
    struct Wing: Sendable, Equatable {
        var centre: P2
        /// Along its ridge.
        var axis: P2
        /// Half its length along the ridge (into the roof it joins, for a side wing), and half its width.
        var half: P2
        /// Its ridge over the eaves.
        var rise: Double
        /// Which of its ends show a gable: at −`axis`, and at +`axis`.
        var ends: [Bool]
        var gables: Int { ends.filter { $0 }.count }

        /// Its corners about a point, in a footprint's order: from (−along, −across), the ridge running beside the first side.
        func corners(about c: P2) -> [P2] {
            let box = Geo2.OrientedBox(centre: centre - c, axis: axis, half: half)
            return box.corners
        }
    }

    /// A footprint's wings, the main one first; none if a few rectangles square to its box don't make it.
    static func wings(_ ring: [P2], box: Geo2.OrientedBox, pitch: Double, most: Int = 4) -> [Wing] {
        let across = P2(-box.axis.y, box.axis.x)
        let local = ring.map { P2(simd_dot($0 - box.centre, box.axis), simd_dot($0 - box.centre, across)) }
        // The lines its corners stand on, those within half a metre as one.
        func lines(_ v: [Double]) -> [Double] {
            var out: [Double] = []
            for x in v.sorted() where x - (out.last ?? -.infinity) > 0.5 { out.append(x) }
            return out
        }
        let us = lines(local.map(\.x)), vs = lines(local.map(\.y))
        guard (2...14).contains(us.count), (2...14).contains(vs.count) else { return [] }
        let columns = us.count - 1, rows = vs.count - 1
        var open = (0..<columns).map { i in
            (0..<rows).map { j in Geo2.contains(local, P2((us[i] + us[i + 1]) / 2, (vs[j] + vs[j + 1]) / 2)) }
        }
        struct Block { var i0, i1, j0, j1: Int }
        /// The biggest block of what's left.
        func biggest() -> (Block, Double)? {
            var best: (Block, Double)?
            for i0 in 0..<columns {
                var height = [Bool](repeating: true, count: rows)
                for i1 in i0..<columns {
                    for j in 0..<rows { height[j] = height[j] && open[i1][j] }
                    var j0 = 0
                    while j0 < rows {
                        guard height[j0] else { j0 += 1; continue }
                        var j1 = j0
                        while j1 + 1 < rows, height[j1 + 1] { j1 += 1 }
                        let area = (us[i1 + 1] - us[i0]) * (vs[j1 + 1] - vs[j0])
                        if area > best?.1 ?? 0 { best = (Block(i0: i0, i1: i1, j0: j0, j1: j1), area) }
                        j0 = j1 + 1
                    }
                }
            }
            return best
        }
        var blocks: [(b: Block, alongU: Bool, rise: Double)] = [], out: [Wing] = [], covered = 0.0
        while out.count < most, let (b, area) = biggest() {
            let lo = P2(us[b.i0], vs[b.j0]), hi = P2(us[b.i1 + 1], vs[b.j1 + 1]), size = hi - lo
            guard area >= 5, min(size.x, size.y) >= 1.5 else { break }
            for i in b.i0...b.i1 { for j in b.j0...b.j1 { open[i][j] = false } }
            covered += area
            // What it's built against: its ridge runs into that, no higher than its own.
            var alongU = size.x >= size.y, from = lo, to = hi, ends = [true, true], limit = 6.0
            for m in blocks {
                let besideU = (b.i0 == m.b.i1 + 1 || b.i1 + 1 == m.b.i0) && b.j0 <= m.b.j1 && b.j1 >= m.b.j0
                let besideV = (b.j0 == m.b.j1 + 1 || b.j1 + 1 == m.b.j0) && b.i0 <= m.b.i1 && b.i1 >= m.b.i0
                guard besideU || besideV else { continue }
                alongU = besideU
                limit = m.rise
                let width = besideU ? size.y : size.x, rise = min(width / 2 * pitch, limit)
                // As far as its ridge reaches into a slope that faces it; none into a gable.
                let slope = m.alongU != alongU
                let half = (m.alongU ? vs[m.b.j1 + 1] - vs[m.b.j0] : us[m.b.i1 + 1] - us[m.b.i0]) / 2
                let into = slope ? half * rise / m.rise : 0
                let after = besideU ? b.i0 == m.b.i1 + 1 : b.j0 == m.b.j1 + 1
                if besideU { if after { from.x -= into } else { to.x += into } } else { if after { from.y -= into } else { to.y += into } }
                ends = after ? [false, true] : [true, false]
                break
            }
            let rise = min((alongU ? size.y : size.x) / 2 * pitch, limit)
            blocks.append((b, alongU, rise))
            let mid = (from + to) / 2, half = (to - from) / 2
            out.append(Wing(centre: box.centre + box.axis * mid.x + across * mid.y, axis: alongU ? box.axis : across,
                            half: alongU ? half : P2(half.y, half.x), rise: rise, ends: ends))
        }
        let area = Geo2.area(ring)
        return abs(covered / max(area, 1e-6) - 1) <= 0.12 ? out : []
    }

    /// The wings' slopes into the roof's mesh, and their gables onto the walls. `top`: the eaves' height.
    static func drawWings(_ s: Shape, top: Double, positions: inout [SIMD3<Double>], triangles: inout [Int], into obj: inout OBJText) {
        var gable: [SIMD3<Double>] = [], uvs: [SIMD2<Double>] = [], faces: [Int] = []
        for w in s.wings {
            let c = w.corners(about: s.centre), e = c.map { SIMD3($0.x, top, $0.y) }
            // Corners 1 and 2 are its far end, 3 and 0 its near one.
            func ridge(_ a: P2, _ b: P2) -> SIMD3<Double> { SIMD3((a.x + b.x) / 2, top + w.rise, (a.y + b.y) / 2) }
            let far = ridge(c[1], c[2]), near = ridge(c[3], c[0]), k = positions.count
            positions += [e[0], e[1], far, near, e[2], e[3], near, far]
            triangles += [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7].map { $0 + k }
            for (shown, a, b, r) in [(w.ends[0], e[3], e[0], near), (w.ends[1], e[1], e[2], far)] where shown {
                let g = gable.count, wide = simd_distance(a, b) / 35.2, up = (top - s.raise) / 48
                gable += [a, b, r]
                uvs += [SIMD2(0, up), SIMD2(wide, up), SIMD2(wide / 2, up + w.rise / 48)]
                faces += [g, g + 1, g + 2]
            }
        }
        obj.mesh(s.wallMaterial, positions: gable, colours: Array(repeating: s.wallColour, count: gable.count), uvs: uvs, triangles: faces)
    }
}
