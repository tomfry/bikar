import Foundation
import simd

/// A real city's footprints cut back from the road you ride. The road is drawn 10 m wide everywhere, and many a real street
/// is narrower: a hotel's arcade, a corner or a canopy that reaches the tarmac would have the whole building left out
/// (`CityBuild.standing`: nothing is ridden through) and a gap in the street where it stands. So a building that only
/// reaches in at its edge loses that edge and keeps the rest, before anything else reads the footprints; one that
/// stands across the road is left as it is here, and left out there.
extension CityWorld {
    enum RoadTrim {
        /// How near a wall comes to the road's middle before its building is left out, and how far back it's cut (the back of
        /// a narrow pavement).
        static let inside = RouteMap.halfWidth - 1.5, clear = RouteMap.halfWidth + 1.5
        /// The least of its ground a building keeps.
        static let least: Float = 0.7

        /// `ring` clear of the course's roads: itself where it was clear already, or where no cut leaves a sound building.
        static func trimmed(_ ring: [SIMD2<Float>], _ road: RoadIndex) -> [SIMD2<Float>] {
            guard ring.count >= 3 else { return ring }
            let whole = GroundPolygon(ring)
            let reach = simd_distance(whole.lo, whole.hi) / 2
            guard road.nearest(whole.centre, within: reach + clear) != nil else { return ring }
            var out = ring
            // A cut for each road it reaches (both passes of a street ridden both ways, two sides of a corner).
            for _ in 0..<6 {
                guard let hit = deepest(out, road) else {
                    guard abs(GroundPolygon(out).area) >= least * abs(whole.area), sound(out) else { return ring }
                    return out
                }
                let right = SIMD2(-hit.direction.y, hit.direction.x)
                let away = right * (simd_dot(middle(out) - hit.foot, right) < 0 ? -1 : 1)
                let next = clip(out, hit.foot + away * clear, away)
                // Nothing cut, or nothing left: it stands over the road.
                guard next.count >= 3, next != out, abs(GroundPolygon(next).area) >= least * abs(whole.area) else { return ring }
                out = next
            }
            return ring
        }

        /// The road at the point of the ring's walls furthest into it (every 2 m along them), if any comes in at all.
        private static func deepest(_ ring: [SIMD2<Float>], _ road: RoadIndex) -> RoadIndex.Hit? {
            var worst: RoadIndex.Hit?
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let steps = max(1, Int((simd_distance(a, b) / 2).rounded(.up)))
                for k in 0..<steps {
                    guard let hit = road.nearest(a + (b - a) * (Float(k) / Float(steps)), within: inside) else { continue }
                    if hit.dist < (worst?.dist ?? inside) { worst = hit }
                }
            }
            return worst
        }

        private static func middle(_ ring: [SIMD2<Float>]) -> SIMD2<Float> {
            var a: Float = 0, c = SIMD2<Float>.zero
            let o = ring[0]
            for i in ring.indices {
                let p = ring[i] - o, q = ring[(i + 1) % ring.count] - o
                let f = p.x * q.y - q.x * p.y
                a += f
                c += (p + q) * f
            }
            return abs(a) < 1e-3 ? GroundPolygon(ring).centre : o + c / (3 * a)
        }

        /// The part of the ring on `n`'s side of the line through `o`.
        private static func clip(_ ring: [SIMD2<Float>], _ o: SIMD2<Float>, _ n: SIMD2<Float>) -> [SIMD2<Float>] {
            var out: [SIMD2<Float>] = []
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let da = simd_dot(a - o, n), db = simd_dot(b - o, n)
                if da >= 0 { out.append(a) }
                if (da >= 0) != (db >= 0) { out.append(a + (b - a) * (da / (da - db))) }
            }
            return out
        }

        /// Whether the ring is still one building: no two of its walls cross or run back over each other, as they do where a
        /// cut went through a courtyard's arms.
        private static func sound(_ ring: [SIMD2<Float>]) -> Bool {
            func side(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
            let n = ring.count
            for i in 0..<n {
                let p = ring[i], q = ring[(i + 1) % n]
                let l = simd_distance(p, q)
                guard l > 0.01 else { continue }
                for j in 0..<n where j != i {
                    let s = ring[j], t = ring[(j + 1) % n]
                    if side(p, q, s) * side(p, q, t) < 0, side(s, t, p) * side(s, t, q) < 0 { return false }
                    // Along the same line, the other way, over the same ground.
                    let d = (q - p) / l
                    guard abs(side(p, q, s)) < 0.05 * l, abs(side(p, q, t)) < 0.05 * l, simd_dot(t - s, d) < 0 else { continue }
                    let from = max(simd_dot(t - p, d), 0), to = min(simd_dot(s - p, d), l)
                    if to - from > 0.5 { return false }
                }
            }
            return true
        }
    }
}
