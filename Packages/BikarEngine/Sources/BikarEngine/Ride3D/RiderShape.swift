import SceneKit
import simd
import BikarWorld

/// Bikar's rider in the other builds (`RiderBuild`): the one model with its corners moved out from the bones or in towards them,
/// once, as it's loaded. Every joint, the hands, the head and the bike stay where they are, so a leaner or a bigger rider pedals,
/// leans and is dressed just as the average one is. The rest of the mesh is shared: a build costs its corners' places alone.
enum RiderShape {
    /// How thick each part is against the average rider's: the trunk across at the chest and the waist, front to back, and across the seat; the
    /// upper arm, the forearm, the thigh and the calf.
    struct Girth {
        var chest: Float, waist: Float, deep: Float, seat: Float, upperArm: Float, forearm: Float, thigh: Float, calf: Float
        /// How wide the face is at the jaw (the head itself stays as it is, for what's worn on it).
        var jaw: Float
    }

    static func girth(_ b: RiderBuild) -> Girth? {
        switch b {
        case .average: nil
        case .lean: Girth(chest: 0.86, waist: 0.86, deep: 0.87, seat: 0.90, upperArm: 0.76, forearm: 0.83, thigh: 0.81, calf: 0.85, jaw: 0.89)
        case .sprinter: Girth(chest: 1.15, waist: 1.12, deep: 1.09, seat: 1.09, upperArm: 1.30, forearm: 1.20, thigh: 1.20, calf: 1.0, jaw: 1.07)
        }
    }

    // The rider's bones as the body has them (Tools/models/rider.py: SHOULDER, SPINE and `arm_joints`), the right arm's.
    static let spine = SIMD3<Float>(0, -0.46947, 0.88295)
    private static let shoulders = SIMD3<Float>(0, 1.37, -0.27), back = SIMD3<Float>(0, 0.88295, 0.46947)
    private static let shoulder = SIMD3<Float>(0.171, 1.352, -0.262), elbow = SIMD3<Float>(0.2434, 1.064, -0.3048), wrist = SIMD3<Float>(0.2267, 0.9531, -0.5504)

    /// Which way the back faces down on the drops.
    private static let sprintBack = RiderBones.chest.turn.act(back)

    private static func step(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = ((x - a) / (b - a)).clamped(0, 1)
        return t * t * (3 - 2 * t)
    }

    /// A corner of the body, in its own frame. `sprint`: where it goes on the drops, to have that moved the same way out from the bones there.
    static func body(_ p: SIMD3<Float>, _ g: Girth, sprint: SIMD3<Float>? = nil) -> SIMD3<Float> {
        // The neck and head as they are (the plane the head turns past: `RiderPose`), and the seat's middle, pressed on the saddle.
        let keep = (1 - step(-0.03, 0.03, simd_dot(SIMD2(p.y, p.z) - RiderPose.collar, RiderPose.above))) * step(1.00, 1.07, p.y)
        let d = p - shoulders, t = simd_dot(d, spine)
        let wide = g.chest + (g.waist - g.chest) * step(0.12, 0.33, t)
        let hip = SIMD3(p.x * (g.seat - 1) * step(0.05, 0.10, abs(p.x)) * (1 - step(1.00, 1.07, p.y)) * step(0.94, 0.99, p.y), 0, 0)
        let trunk = SIMD3(p.x * (wide - 1), 0, 0) + (sprint == nil ? back : sprintBack) * ((simd_dot(d, back) - 0.02) * (g.deep - 1))
        // The arms, out from their bones: thinning to nothing at the wrist.
        let q = SIMD3(abs(p.x), p.y, p.z)
        func off(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> (out: SIMD3<Float>, along: Float) {
            let ab = b - a, k = simd_dot(q - a, ab) / simd_length_squared(ab)
            return (q - a - ab * k.clamped(0, 1), k)
        }
        let upper = off(shoulder, elbow), fore = off(elbow, wrist)
        let bend = step(-0.12, 0.12, simd_length(upper.out) - simd_length(fore.out))
        var ways = (upper.out, fore.out)
        if let sprint {
            // (As far along each bone as before, and out from there.)
            let s = SIMD3(abs(sprint.x), sprint.y, sprint.z)
            ways = (s - simd_mix(RiderBones.upperArm.to, RiderBones.forearm.to, SIMD3(repeating: upper.along.clamped(0, 1))),
                    s - simd_mix(RiderBones.forearm.to, RiderBones.hand.to, SIMD3(repeating: fore.along.clamped(0, 1))))
        }
        var arm = ways.0 * ((g.upperArm - 1) * (1 - bend)) + ways.1 * ((g.forearm - 1) * bend * (1 - step(0.55, 0.92, fore.along)))
        if p.x < 0 { arm.x = -arm.x }
        // One runs into the other across the shoulder; below it, whatever's outside the ribs is arm.
        let on = max(step(0.13, 0.21, q.x) * step(1.24, 1.32, p.y), q.y < 1.32 ? step(0.165, 0.195, q.x) * (1 - step(-0.16, -0.10, p.z)) : 0)
        return (sprint ?? p) + (trunk * keep + hip) * (1 - on) + arm * (on * (1 - step(-0.03, 0.03, simd_dot(SIMD2(p.y, p.z) - RiderPose.collar, RiderPose.above))))
    }

    /// A corner of the face: narrower or wider from under the cheekbones down to the chin, by how far it is below the head's middle.
    /// `sprint`: where it goes on the drops, to have that moved by as much.
    static func face(_ p: SIMD3<Float>, _ g: Girth, sprint: SIMD3<Float>? = nil) -> SIMD3<Float> {
        let below = simd_dot(p - SIMD3(0, 1.505, -0.425), SIMD3(0, -0.976, 0.218))
        let head = step(0.02, 0.07, simd_dot(SIMD2(p.y, p.z) - RiderPose.collar, RiderPose.above))
        let at = sprint ?? p
        return SIMD3(at.x * (1 + (g.jaw - 1) * step(0.01, 0.10, below) * head), at.y, at.z)
    }

    /// A corner of a thigh or a shin, in its bone's frame (+y down it). `inside`: which way (x) the other leg is.
    static func leg(_ p: SIMD3<Float>, thigh: Bool, inside: Float, _ g: Girth) -> SIMD3<Float> {
        // (The two bones meet at the knee as thick as each other; the ankle goes in the shoe.)
        let knee = 1 + ((g.thigh + g.calf) / 2 - 1) * 0.45
        let k = thigh ? g.thigh + (knee - g.thigh) * step(0.26, 0.43, p.y)
            : p.y < 0.13 ? knee + (g.calf - knee) * step(0.02, 0.12, p.y) : g.calf + (1 - g.calf) * step(0.18, 0.40, p.y)
        var out = SIMD3(p.x, 0, p.z) * (k - 1)
        // No thicker against the saddle.
        if thigh, k > 1, p.x * inside > 0 { out.x *= step(0.20, 0.34, p.y) }
        return p + out
    }

    /// `g` with its corners moved by `place` (handed each and its own `u`), everything else about it shared.
    static func moved(_ g: SCNGeometry, _ place: (SIMD3<Float>, Float) -> SIMD3<Float>) -> SCNGeometrySource? {
        guard let at = g.sources(for: .vertex).first, let uv = g.sources(for: .texcoord).first, at.vectorCount == uv.vectorCount else { return nil }
        let places: [SIMD3<Float>] = at.data.withUnsafeBytes { p in
            uv.data.withUnsafeBytes { u in
                (0..<at.vectorCount).map { i in
                    let f = at.dataOffset + i * at.dataStride
                    let c = SIMD3(p.loadUnaligned(fromByteOffset: f, as: Float.self), p.loadUnaligned(fromByteOffset: f + 4, as: Float.self), p.loadUnaligned(fromByteOffset: f + 8, as: Float.self))
                    return place(c, u.loadUnaligned(fromByteOffset: uv.dataOffset + i * uv.dataStride, as: Float.self))
                }
            }
        }
        return SCNGeometrySource(data: places.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .vertex, vectorCount: places.count, usesFloatComponents: true,
                                 componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
    }

    private static func with(_ places: SCNGeometrySource, sprint: [SCNGeometrySource] = [], _ g: SCNGeometry) -> SCNGeometry {
        var maps = g.sources(for: .texcoord)
        for (i, s) in sprint.enumerated() { maps[2 + i] = s }
        return SCNGeometry(sources: [places] + g.sources.filter { $0.semantic != .vertex && $0.semantic != .texcoord } + maps, elements: g.elements)
    }

    /// Where the body's corners go in a sprint (`RiderModel.Mesh.Vertex.sprint`), moved as the corners themselves are: the first two
    /// of the sources that say so.
    private static func sprints(_ level: SCNGeometry, _ g: Girth) -> [SCNGeometrySource] {
        let maps = level.sources(for: .texcoord)
        guard maps.count > 3, let at = level.sources(for: .vertex).first else { return [] }
        func read(_ s: SCNGeometrySource, _ n: Int) -> [SIMD3<Float>] {
            s.data.withUnsafeBytes { p in
                (0..<s.vectorCount).map { i in
                    let f = s.dataOffset + i * s.dataStride
                    func k(_ j: Int) -> Float { j < n ? p.loadUnaligned(fromByteOffset: f + j * 4, as: Float.self) : 0 }
                    return SIMD3(k(0), k(1), k(2))
                }
            }
        }
        let own = read(at, 3)
        var a = read(maps[2], 2), b = read(maps[3], 2)
        for i in own.indices where a[i].y > 0.5 {
            let q = face(body(own[i], g), g, sprint: body(own[i], g, sprint: SIMD3(a[i].x, a[i].y, b[i].x)))
            a[i] = SIMD3(q.x, q.y, 0)
            b[i].x = q.z
        }
        return [a, b].map { RiderBones.source($0.map { SIMD2($0.x, $0.y) }) }
    }

    /// A level of the rider in another build.
    @MainActor static func shaped(_ level: RiderModel.Level, _ b: RiderBuild) -> RiderModel.Level {
        guard let g = girth(b), let statics = level.statics else { return level }
        var out = level
        // (The bike's corners are marked, u = -1: `RiderModel.level`.)
        guard let places = moved(statics, { p, u in u < -0.5 ? p : face(body(p, g), g) }) else { return level }
        let down = sprints(statics, g)
        out.frames = level.frames.mapValues { $0.mapValues { with(places, sprint: down, $0) } }
        out.statics = out.helmets[.road] ?? with(places, sprint: down, statics)
        for i in 0..<2 {
            let inside: Float = i == 0 ? 1 : -1
            if let t = level.thigh[i], let m = moved(t, { p, _ in leg(p, thigh: true, inside: inside, g) }) { out.thigh[i] = with(m, t) }
            if let s = level.shin[i], let m = moved(s, { p, _ in leg(p, thigh: false, inside: inside, g) }) { out.shin[i] = with(m, s) }
        }
        return out
    }
}
