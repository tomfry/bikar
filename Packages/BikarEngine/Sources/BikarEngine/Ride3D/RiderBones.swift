import SceneKit
import simd
import BikarCore
import BikarModelKit

/// The rider's bones in a sprint: the point each turns about on the hoods, where that goes on the drops, and the turn. The models
/// have every corner of the body there already (Tools/models/rider_sprint.py, which works these out and prints them:
/// `rider_sprint.swift()`); these are for what has to follow: a map skin's armour, and the lean and big riders' builds.
/// The right arm's; the left's are the same in a mirror.
struct RiderBones {
    var at: SIMD3<Float>, to: SIMD3<Float>, turn: simd_quatf

    static let pelvis = RiderBones(at: SIMD3(0.0000, 1.1000, 0.2450), to: SIMD3(0.0000, 1.1300, 0.0950), turn: simd_quatf(vector: SIMD4(-0.0436, -0.0000, -0.0000, 0.9990)))
    static let chest = RiderBones(at: SIMD3(0.0000, 1.2151, 0.0214), to: SIMD3(0.0000, 1.2251, -0.1378), turn: simd_quatf(vector: SIMD4(-0.1478, -0.0000, -0.0000, 0.9890)))
    static let neck = RiderBones(at: SIMD3(0.0000, 1.4100, -0.3700), to: SIMD3(0.0000, 1.2791, -0.5371), turn: simd_quatf(vector: SIMD4(0.0436, 0.0000, 0.0000, 0.9990)))
    static let upperArm = RiderBones(at: SIMD3(0.1710, 1.3520, -0.2620), to: SIMD3(0.1830, 1.2692, -0.4608), turn: simd_quatf(vector: SIMD4(-0.2832, 0.1083, 0.0601, 0.9510)))
    static let forearm = RiderBones(at: SIMD3(0.2434, 1.0640, -0.3048), to: SIMD3(0.2964, 1.0098, -0.3617), turn: simd_quatf(vector: SIMD4(-0.0938, 0.1603, -0.0160, 0.9825)))
    static let cuff = RiderBones(at: SIMD3(0.2434, 1.0640, -0.3048), to: SIMD3(0.2964, 1.0098, -0.3617), turn: simd_quatf(vector: SIMD4(-0.1337, 0.0617, -0.1811, 0.9724)))
    static let hand = RiderBones(at: SIMD3(0.2267, 0.9531, -0.5504), to: SIMD3(0.2023, 0.8579, -0.5642), turn: simd_quatf(vector: SIMD4(-0.0913, -0.1575, -0.0572, 0.9816)))

    /// Where a point goes, turned about this bone's joint: `k` of the way there from the way `before` turns.
    func place(_ p: SIMD3<Float>, from before: RiderBones? = nil, _ k: Float = 1) -> (at: SIMD3<Float>, turn: simd_quatf) {
        let q = before.map { simd_slerp($0.turn, turn, k) } ?? turn
        return (to + q.act(p - at), q)
    }

    private static func step(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = ((x - a) / (b - a)).clamped(0, 1)
        return t * t * (3 - 2 * t)
    }

    /// Where a corner of a piece of armour goes with the body under it (rider_sprint.py's `trunk` and `arm`), its turn, and which arm
    /// it goes down with (-1 the left … 1 the right).
    static func armour(_ p: SIMD3<Float>, on part: MapSkin.Part) -> (at: SIMD3<Float>, turn: simd_quatf, arm: Float) {
        let left = part == .shoulderLeft || part == .forearmLeft
        // (Worked out for the right arm.)
        let q = left ? SIMD3(-p.x, p.y, p.z) : p
        var out: (at: SIMD3<Float>, turn: simd_quatf), arm: Float = left ? -1 : 1
        switch part {
        case .helmet:
            out = neck.place(p)
            arm = 0
        case .shoulderLeft, .shoulderRight:
            out = upperArm.place(q)
            arm *= step(0, 0.24, simd_dot(q - upperArm.at, simd_normalize(forearm.at - upperArm.at)))
        case .forearmLeft, .forearmRight:
            let long = simd_distance(forearm.at, hand.at), way = (hand.at - forearm.at) / long, along = simd_dot(q - forearm.at, way)
            out = cuff.place(q, from: forearm, step(0.02, long - 0.03, along))
            let k = step(-0.030, 0.012, along - long)
            if k > 0 { out = (simd_mix(out.at, hand.place(q).at, SIMD3(repeating: k)), simd_slerp(out.turn, hand.turn, k)) }
        default:
            // The back bends at the waist.
            out = chest.place(p, from: pelvis, step(-0.17, 0.17, simd_dot(p - chest.at, -RiderShape.spine)))
            arm = 0
        }
        guard left else { return (out.at, out.turn, arm) }
        let v = out.turn.vector
        return (SIMD3(-out.at.x, out.at.y, out.at.z), simd_quatf(vector: SIMD4(v.x, -v.y, -v.z, v.w)), arm)
    }

    /// The three sets of coordinates `RiderPose.shader` reads a sprint from (`RiderModel.Mesh.Vertex.sprint`), after the picture's own
    /// and the cloth's, for corners that go to `to`, facing `ways` there.
    static func sources(_ to: [(at: SIMD3<Float>, turn: simd_quatf, arm: Float)], ways: [SIMD3<Float>]) -> [SCNGeometrySource] {
        var sets = [[SIMD2<Float>]](repeating: [], count: 4)
        for (c, n) in zip(to, ways) {
            let w = c.turn.act(n), s = max(abs(w.x) + abs(w.y) + abs(w.z), 1e-6)
            var o = SIMD2(w.x, w.y) / s
            if w.z < 0 { o = SIMD2((1 - abs(o.y)) * (o.x < 0 ? -1 : 1), (1 - abs(o.x)) * (o.y < 0 ? -1 : 1)) }
            sets[0].append(.zero)
            sets[1].append(SIMD2(c.at.x, c.at.y))
            sets[2].append(SIMD2(c.at.z, o.x))
            sets[3].append(SIMD2(o.y, c.arm))
        }
        return sets.map(source)
    }

    static func source(_ pairs: [SIMD2<Float>]) -> SCNGeometrySource {
        SCNGeometrySource(data: pairs.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .texcoord, vectorCount: pairs.count, usesFloatComponents: true,
                          componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
    }
}
