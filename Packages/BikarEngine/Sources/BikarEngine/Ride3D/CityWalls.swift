import Foundation
import simd
import BikarWorld

/// Where a real city's mapped walls (`StreetDetail.barriers`) give way to the walled grounds' own (`CityBuild.walls`):
/// the map has some garden walls twice, as the ground's edge and as a wall a few metres off it, and the two would stand
/// one behind the other.
extension GroundPolygon {
    /// The nearest edge: how far it is, its nearest point and which way it runs.
    func nearestEdge(_ p: SIMD2<Float>) -> (dist: Float, point: SIMD2<Float>, dir: SIMD2<Float>)? {
        var best: (dist: Float, point: SIMD2<Float>, dir: SIMD2<Float>)?
        for i in pts.indices {
            let a = pts[i], ab = pts[(i + 1) % pts.count] - a
            let l2 = simd_dot(ab, ab)
            guard l2 > 1e-6 else { continue }
            let q = a + ab * min(max(simd_dot(p - a, ab) / l2, 0), 1)
            let d = simd_distance(p, q)
            if d < best?.dist ?? .greatestFiniteMagnitude { best = (d, q, ab / l2.squareRoot()) }
        }
        return best
    }
}

extension Landmarks.StreetDetail.Builder {
    /// How far from a walled ground's edge a mapped wall that runs along it is the same wall (metres).
    static let sameWall: Float = 6.5

    /// Whether a walled ground's own wall already stands where this piece of a mapped barrier would: anything within 3 m of
    /// the ground's edge, and a wall (kinds 0 and 4) that runs along it up to `sameWall` off, wherever the ground's wall is
    /// built there (it's open where the ridden road passes: `CityBuild.wallPieces`). A side wall that meets it stays.
    func walledAlready(_ mid: SIMD2<Float>, _ dir: SIMD2<Float>, kind: Int) -> Bool {
        let wall = kind == 0 || kind == 4
        let reach = wall ? Self.sameWall : 3
        for ring in wallRings where ring.inBounds(mid, margin: reach) {
            guard let edge = ring.nearestEdge(mid), edge.dist < reach else { continue }
            if edge.dist < 3 { return true }
            if abs(simd_dot(edge.dir, dir)) > 0.9, ridden(edge.point) >= hw + 3.5 { return true }
        }
        return false
    }
}
