import simd
import BikarModelKit

/// The water of a river that falls with its valley (`GridRiver`): a ribbon along its line at its own level, a little wider
/// than its bed so the bank hides its edge. Two triangles every 10 m of river.
enum GridRiverWater {
    static func ribbon(_ w: WorldModel, into m: inout MeshData) {
        guard let river = w.gridRiver else { return }
        let n = river.line.count, reach = river.half + GridRiver.lap
        var last: (UInt32, UInt32)?
        for i in 0..<n {
            let a = river.line[max(i - 1, 0)], b = river.line[min(i + 1, n - 1)]
            let d = b - a, l = simd_length(d)
            guard l > 1e-3 else { continue }
            let right = SIMD2(-d.y, d.x) / l * reach
            let p = river.line[i], y = river.levels[i]
            let left = m.vertex(SIMD3(p.x - right.x, y, p.y - right.y), .one), other = m.vertex(SIMD3(p.x + right.x, y, p.y + right.y), .one)
            if let last { m.quad(last.0, last.1, left, other) }
            last = (left, other)
        }
    }
}
