import simd

/// How often the map table is drawn: as fast as the screen while anything about the view changes, and at 60 once it's been
/// still a while (the lap's light still runs, and at 30 it visibly steps). At half that only on a device that needs the
/// map drawn lighter.
public struct MapPace: Sendable {
    /// Frames a second at rest, and for the home screen's turning card; 0 is SceneKit's own (the screen's).
    public static let resting = 60
    /// The same where the map's drawn lighter (`GraphicsProfile.lightMap`: Low Power Mode, a hot or an older device).
    public static let light = 30
    /// How long the view has to have been still, in seconds.
    public static let settles = 2.0

    /// What the view shows: any change in it is movement.
    public struct Pose: Equatable, Sendable {
        var yaw: Float, pitch: Float, dist: Float, vert: Float
        var target: SIMD3<Float>

        public init(yaw: Float, pitch: Float, dist: Float, vert: Float, target: SIMD3<Float>) {
            (self.yaw, self.pitch, self.dist, self.vert, self.target) = (yaw, pitch, dist, vert, target)
        }

        /// The same to look at: an ease that's all but there counts as there.
        func looksLike(_ o: Pose) -> Bool {
            let near = max(dist, 0.01) * 1e-4
            return abs(yaw - o.yaw) < 0.01 && abs(pitch - o.pitch) < 0.01 && abs(dist - o.dist) < near && abs(vert - o.vert) < 1e-4
                && simd_distance(target, o.target) < near
        }
    }

    private var pose: Pose?
    private var movedAt = 0.0

    public init() {}

    /// Something's about to move (a touch, a button): full speed from now.
    public mutating func wake(_ now: Double) { movedAt = now }

    /// Notes this frame's view, and gives how long it's been still. `busy`: a gesture or a held button is under way.
    public mutating func still(_ next: Pose, busy: Bool, now: Double) -> Double {
        if busy || !(pose?.looksLike(next) ?? false) {
            pose = next
            movedAt = max(movedAt, now)
        }
        return max(now - movedAt, 0)
    }

    /// The frames a second for a view that's been still so long.
    public static func rate(still: Double, light: Bool = false) -> Int { still < settles ? 0 : light ? self.light : resting }
}

extension MapScene {
    /// The height of the floor round the table.
    nonisolated static let floorY: Float = -1.25

    /// Whether the table fills the whole view, so none of the floor round it (nor the table's reflection in it, which is
    /// the whole scene drawn again) can be seen: every corner of the view looks down through the table. `halfWidth` and
    /// `halfHeight` are the view's half-angles, as tangents.
    public nonisolated static func tableFills(from eye: SIMD3<Float>, facing: simd_quatf, halfWidth: Float, halfHeight: Float) -> Bool {
        let edge = MapData.extent / 2 * 0.98
        for (sx, sy) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
            let d = facing.act(SIMD3(sx * halfWidth, sy * halfHeight, -1))
            guard d.y < -1e-4, eye.y > floorY else { return false }
            let p = eye + d * ((floorY - eye.y) / d.y)
            guard abs(p.x) < edge, abs(p.z) < edge else { return false }
        }
        return true
    }
}
