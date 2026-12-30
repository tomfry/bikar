import CoreGraphics
import simd

/// The map table's camera as plain numbers: where it is, and what of the ground is under a point of the screen. The view's
/// own `unprojectPoint` answers from the last frame SceneKit was given, so a zoom worked out with it would hold the
/// ground where the camera has been, not where it's going.
public struct MapCamera: Equatable, Sendable {
    /// The point it looks at, its turn and tilt (degrees), and how far back it is.
    public var target: SIMD3<Float>
    public var yaw: Float
    public var pitch: Float
    public var dist: Float

    /// The view across the screen's narrow side (degrees).
    public static let view: Float = 36
    /// How far off a point may be to hold on to, in camera distances: near the horizon a hair's width is miles.
    static let grasp: Float = 5

    public init(target: SIMD3<Float>, yaw: Float, pitch: Float, dist: Float) {
        (self.target, self.yaw, self.pitch, self.dist) = (target, yaw, pitch, dist)
    }

    public var position: SIMD3<Float> {
        let p = pitch * .pi / 180, y = yaw * .pi / 180
        return target + SIMD3(sin(y) * cos(p), sin(p), cos(y) * cos(p)) * dist
    }

    public var orientation: simd_quatf {
        simd_quatf(angle: yaw * .pi / 180, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -pitch * .pi / 180, axis: SIMD3(1, 0, 0))
    }

    /// Where a screen point meets the level plane at `y` (the one the camera looks at, left out); nil above the ground's
    /// far edge.
    public func ground(at p: CGPoint, in size: CGSize, y: Float? = nil) -> SIMD3<Float>? {
        let narrow = Float(min(size.width, size.height))
        guard narrow > 1 else { return nil }
        let s = 2 * tan(Self.view * .pi / 360) / narrow
        let d = orientation.act(SIMD3((Float(p.x) - Float(size.width) / 2) * s, (Float(size.height) / 2 - Float(p.y)) * s, -1))
        let eye = position
        guard d.y < -1e-4 else { return nil }
        let t = ((y ?? target.y) - eye.y) / d.y
        guard t > 0, t * simd_length(d) < dist * Self.grasp else { return nil }
        return eye + d * t
    }

    /// Slides level over the ground until `anchor` is under the screen point `p`.
    public mutating func keep(_ anchor: SIMD3<Float>, under p: CGPoint, in size: CGSize) {
        guard let now = ground(at: p, in: size, y: anchor.y) else { return }
        target += SIMD3(anchor.x - now.x, 0, anchor.z - now.z)
    }

    /// Part of the way (0-1) from one distance to another, by ratio, so a zoom goes at one pace all the way, in as out.
    public static func zoomed(_ dist: Float, to goal: Float, by k: Float) -> Float {
        guard dist > 0, goal > 0, abs(log(goal / dist)) > 0.001 else { return goal }
        return dist * pow(goal / dist, k)
    }
}
