import BikarModelKit
import simd

/// How a scene's piece on wheels (`"slope": true`) stands on a hillside: pitched with the ground from its front wheels
/// to its back ones, and, unless it's as narrow as a bike or a scooter (which stands upright across a slope), rolled
/// with the ground from side to side, a car or a van only so far (`steepest`).
enum SlopeSeating {
    /// How far out from a model's middle its wheels are, as a share of its half length and half width.
    static let wheels: Float = 0.7
    /// The narrowest that's rolled, in metres.
    static let twoTracks: Float = 1
    /// The steepest a car or a van leans, end to end and side to side (rise over run: 7°). Hills are drawn twice as tall as
    /// they are: leant all the way with one, it looks about to roll down it.
    static let steepest: Float = 0.12

    /// The most a wheel may be sunk in the ground or stand off it, in metres: where a car or a van would be out by more, leant as
    /// far as it may, a scene stands somewhere more level (`sits`).
    static let most: Float = 0.07

    /// How far the model `ref`'s wheels, placed by `t`, are sunk in the ground and how far they stand off it, the worst of each.
    static func gaps(_ ref: String, _ t: simd_float4x4, ground: (Float, Float) -> Float) -> (sunk: Float, off: Float) {
        guard let box = ModelLibrary.extent(ref) else { return (0, 0) }
        let mid = (box.lo + box.hi) / 2, half = (box.hi - box.lo) / 2 * wheels
        let wide = (box.hi.x - box.lo.x) * simd_length(t.columns.0) >= twoTracks
        var out: (sunk: Float, off: Float) = (0, 0)
        for x in wide ? [-half.x, half.x] : [0] { for z in [-half.z, half.z] {
            let p = t * SIMD4(mid.x + x, 0, mid.z + z, 1), up = p.y - ground(p.x, p.z)
            out = (max(out.sunk, -up), max(out.off, up))
        } }
        return out
    }

    /// Whether all the model's wheels stand on the ground where it's put.
    static func sits(_ ref: String, at p: SIMD2<Float>, yaw: Float, scale: Float, ground: (Float, Float) -> Float) -> Bool {
        let g = gaps(ref, lean(ref, at: p, yaw: yaw, scale: scale, lift: 0, ground: ground), ground: ground)
        return max(g.sunk, g.off) <= most
    }

    /// How the model `ref` stands with every wheel on the ground as it's drawn, or nil where that's too uneven for it.
    static func seat(_ w: WorldModel, _ ref: String, at p: SIMD2<Float>, yaw: Float) -> simd_float4x4? {
        let drawn = Landmarks.CityBuild.DrawnGround(w), ground: (Float, Float) -> Float = { drawn.at(SIMD2($0, $1)) }
        let t = lean(ref, at: p, yaw: yaw, scale: 1, lift: 0, ground: ground), g = gaps(ref, t, ground: ground)
        return max(g.sunk, g.off) <= most ? t : nil
    }

    /// Whether the ground as it's drawn is level enough for the model `ref`, which stands upright on it.
    static func level(_ w: WorldModel, _ ref: String, at p: SIMD3<Float>, yaw: Float) -> Bool {
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        let g = gaps(ref, .place(SIMD3(p.x, drawn.at(SIMD2(p.x, p.z)), p.z), yaw: yaw), ground: { drawn.at(SIMD2($0, $1)) })
        return max(g.sunk, g.off) <= most * 2
    }

    static func lean(_ ref: String, at p: SIMD2<Float>, yaw: Float, scale: Float, lift: Float, ground: (Float, Float) -> Float) -> simd_float4x4 {
        let level = simd_float4x4.place(SIMD3(p.x, ground(p.x, p.y) + lift, p.y), yaw: yaw, scale: scale)
        guard let box = ModelLibrary.extent(ref) else { return level }
        /// The ground under a point of the model's own frame.
        func under(_ x: Float, _ z: Float) -> SIMD3<Float> {
            let q = level * SIMD4(x, 0, z, 1)
            return SIMD3(q.x, ground(q.x, q.z), q.z)
        }
        let mid = (box.lo + box.hi) / 2, half = (box.hi - box.lo) / 2 * wheels
        guard half.z > 0.05 else { return level }
        let wide = (box.hi.x - box.lo.x) * scale >= twoTracks
        /// The way from one side's wheels to the other's, up or down the ground between them, no steeper than it may lean.
        func along(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
            var d = b - a
            let run = simd_length(SIMD2(d.x, d.z)), most = steepest * run
            if wide { d.y = min(max(d.y, -most), most) }
            return simd_normalize(d)
        }
        let front = under(mid.x, mid.z - half.z), back = under(mid.x, mid.z + half.z)
        let z = along(front, back)
        var x = simd_normalize(SIMD3(level.columns.0.x, 0, level.columns.0.z)), centre = (front + back) / 2
        if wide {
            let left = under(mid.x - half.x, mid.z), right = under(mid.x + half.x, mid.z)
            x = along(left, right)
            centre = (centre + (left + right) / 2) / 2
        }
        let y = simd_normalize(simd_cross(z, x))
        x = simd_cross(y, z)
        // Turned about the ground under its middle, so its origin goes where its wheels put it.
        let o = centre - (x * mid.x + z * mid.z) * scale + SIMD3(0, lift, 0)
        return simd_float4x4(columns: (SIMD4(x * scale, 0), SIMD4(y * scale, 0), SIMD4(z * scale, 0), SIMD4(o, 1)))
    }
}
