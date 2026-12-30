import XCTest
import SceneKit
import BikarWorld
import BikarCore
@testable import BikarEngine

/// Sprinting, riders are down on the drops: when they go, how, and where their hands end up.
@MainActor final class RiderSprintTests: XCTestCase {
    /// Where the right hand holds the bar (Tools/models/rider_sprint.py's `HOLDS`, on the rider).
    private static let hold = SIMD3<Float>(0.21, 0.834, -0.6555)

    // MARK: When

    func testWhatASprintIs() {
        XCTAssertGreaterThanOrEqual(SprintEffort.of(perKilo: 9, speed: 13, cadence: 105), 1)
        XCTAssertLessThan(SprintEffort.of(perKilo: 3.2, speed: 11, cadence: 92), 0.82, "a hard, steady effort")
        XCTAssertLessThan(SprintEffort.of(perKilo: 7, speed: 5, cadence: 90), 0.82, "stamping up a climb")
        XCTAssertLessThan(SprintEffort.of(perKilo: 7, speed: 12, cadence: 55), 0.82, "in too big a gear")
        XCTAssertGreaterThanOrEqual(SprintEffort.of(perKilo: 4.6, speed: 11, cadence: 95, here: true), 1, "for the line")
        XCTAssertLessThan(SprintEffort.of(perKilo: 4.6, speed: 11, cadence: 95), 0.82, "the same out on the road")
        XCTAssertGreaterThanOrEqual(SprintEffort.of(perKilo: 3, speed: 11, told: true), 1)
        XCTAssertLessThan(SprintEffort.of(perKilo: 3, speed: 4, told: true), 0.82, "hardly moving")
        XCTAssertEqual(SprintEffort.of(perKilo: 9, speed: 13, cadence: 0), SprintEffort.of(perKilo: 9, speed: 13), "no cadence sent")
    }

    private func ride(_ p: inout RiderPose, _ seconds: Float, grade: Float = 0, speed: Float = 12, cadence: Float = 100, effort: Float = 0, reach: Bool = true) {
        for _ in 0..<Int(seconds * 60) { p.move(grade: grade, speed: speed, cadence: cadence, footDown: false, effort: effort, reach: reach, dt: 1.0 / 60) }
    }

    func testSprintersGoDownOnTheDropsAndClimbersDont() {
        for seed in Int32(1)...8 {
            var p = RiderPose(seed: seed)
            ride(&p, 5, effort: 0.6)
            XCTAssertEqual(p.drop, 0, "riding along")
            ride(&p, 1.1, effort: 1.1)
            XCTAssertEqual(p.drop, 1, "a second after they go")
            XCTAssertEqual(p.drops.left, 1)
            XCTAssertEqual(p.drops.right, 1)
            ride(&p, 5, effort: 0.3)
            XCTAssertEqual(p.drop, 0, "back on the hoods")
            var fast = RiderPose(seed: seed)
            ride(&fast, 5, speed: 16, cadence: 110)
            XCTAssertEqual(fast.drop, 1, "by their speed and cadence alone")
            var climb = RiderPose(seed: seed), stood = false
            for _ in 0..<120 {
                ride(&climb, 1, grade: 0.08, speed: 5, cadence: 75, effort: 1.4)
                XCTAssertEqual(climb.drop, 0, "out of the saddle up a climb, on the hoods")
                stood = stood || climb.stand > 0.9
            }
            XCTAssertTrue(stood)
            var tucked = RiderPose(seed: seed)
            ride(&tucked, 3, effort: 1.2, reach: false)
            XCTAssertEqual(tucked.drop, 0, "nowhere to put their hands")
        }
    }

    /// One hand, then the other, and back: never both in mid change for long, and no quicker than a hand moves.
    func testTheHandsGoOneAfterTheOther() {
        var first = Set<Bool>()
        for seed in Int32(1)...6 {
            var p = RiderPose(seed: seed), was = p.drops, most: Float = 0, apart: Float = 0, frames = 0
            for f in 0..<600 {
                p.move(grade: 0, speed: 12, cadence: 100, footDown: false, effort: f < 300 ? 1.2 : 0, dt: 1.0 / 60)
                let now = p.drops
                most = max(most, abs(now.left - was.left), abs(now.right - was.right), abs(now.back - was.back))
                if abs(now.left - now.right) > 0.7 { apart = max(apart, abs(now.left - now.right)); first.insert(now.left > now.right) }
                if now.left > 0 && now.left < 1 || now.right > 0 && now.right < 1 { frames += 1 }
                was = now
            }
            XCTAssertLessThan(most, 0.08, "a snap")
            XCTAssertGreaterThan(apart, 0.7, "both at once")
            XCTAssertLessThan(frames, 110, "there and back in under a second each")
        }
        XCTAssertEqual(first.count, 2, "some lead with the left, some the right")
    }

    func testAReadingAtTheEdgeOfASprintDoesntFlickTheHands() {
        func changes(_ effort: (Float) -> Float) -> Int {
            var p = RiderPose(seed: 3), n = 0, was = false
            for f in 0..<60 * 60 {
                p.move(grade: 0, speed: 11, cadence: 95, footDown: false, effort: effort(Noise.cell(Int32(f / 15), 7, 0x51) * 2 - 1), dt: 1.0 / 60)
                if p.sprinting != was { n += 1; was = p.sprinting }
            }
            XCTAssertGreaterThan(n, 0)
            return n
        }
        XCTAssertLessThanOrEqual(changes { 1 + 0.12 * $0 }, 2)
        XCTAssertLessThanOrEqual(changes { 0.95 + 0.4 * $0 }, 60 / 5 + 1, "wild readings: never sooner than every 2½ seconds, and mostly held")
        XCTAssertLessThanOrEqual(changes { $0 < 0.6 ? 1.1 : 0.2 }, 6, "a power meter that drops out")
    }

    // MARK: Where

    /// Every corner of a rider's body: where it is on the hoods, where in a sprint, and which arm it's on.
    private func corners(_ g: SCNGeometry) throws -> [(at: SIMD3<Float>, to: SIMD3<Float>, arm: Float)] {
        let maps = g.sources(for: .texcoord), at = try XCTUnwrap(g.sources(for: .vertex).first)
        guard maps.count >= 5 else { return [] }
        func value(_ s: SCNGeometrySource, _ i: Int, _ k: Int) -> Float {
            s.data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + k * s.bytesPerComponent, as: Float.self) }
        }
        return (0..<at.vectorCount).compactMap { i in
            guard value(maps[2], i, 1) > 0.5 else { return nil }
            return (SIMD3(value(at, i, 0), value(at, i, 1), value(at, i, 2)), SIMD3(value(maps[2], i, 0), value(maps[2], i, 1), value(maps[3], i, 0)), value(maps[4], i, 1))
        }
    }

    private func rider(_ look: RiderNode.Look, _ distance: Float, _ realm: Realm = .home) throws -> RiderNode {
        let r = RiderNode(look: look, label: nil)
        try XCTSkipUnless(r.isAuthored)
        r.dress(for: [.home, .mars, .neon])
        r.setDressing(.whole(realm))
        r.setCameraDistance(distance)
        return r
    }

    private func statics(_ r: RiderNode) throws -> SCNGeometry { try XCTUnwrap(r.root.childNode(withName: "statics", recursively: true)?.geometry) }

    /// At every level, in kit and in a Mars suit, both hands close round the drops, and neither goes through the bar.
    func testASprintersHandsAreOnTheDrops() throws {
        for realm in [Realm.home, .mars] {
            for distance in [Float(5), 30, 120] {
                let all = try corners(statics(rider(.init(jersey: .red), distance, realm)))
                XCTAssertGreaterThan(all.count, 50, "\(realm) at \(distance) m")
                for side: Float in [-1, 1] {
                    let hold = Self.hold * SIMD3(side, 1, 1), palm = RiderBones.hand.at * SIMD3(side, 1, 1)
                    // (What's past the wrist on the hoods.)
                    let hand = all.filter { $0.arm * side > 0.99 && $0.at.z < palm.z - 0.03 }
                    XCTAssertGreaterThan(hand.count, distance > 100 ? 2 : 6)
                    let far = hand.map { simd_distance($0.to, hold) }
                    XCTAssertLessThan(far.max()!, 0.115, "\(realm) at \(distance) m: a hand left behind")
                    XCTAssertLessThan(simd_distance(hand.reduce(.zero) { $0 + $1.to } / Float(hand.count), hold), 0.05, "\(realm) at \(distance) m: round the bar")
                }
                let middle = all.map(\.to.x).reduce(0, +) / Float(all.count)
                XCTAssertEqual(middle, 0, accuracy: 0.01, "over the bike")
                XCTAssertLessThan(all.map(\.to.y).max()!, all.map(\.at.y).max()! - 0.06, "lower")
            }
        }
        XCTAssertTrue(try corners(statics(rider(.init(jersey: .red), 5, .neon))).isEmpty, "a light-cycle's rider is always tucked")
    }

    /// The bones the armour goes by are those the model was baked with: a corner of the arm or back goes the same way by either.
    func testArmourGoesWhereTheBodyDoes() throws {
        let all = try corners(statics(rider(.init(jersey: .red), 5)))
        var most: [MapSkin.Part: Float] = [:]
        for c in all {
            let q = SIMD3(abs(c.at.x), c.at.y, c.at.z), b = RiderBones.forearm.at, w = RiderBones.hand.at
            let t = simd_dot(q - b, w - b) / simd_length_squared(w - b), part: MapSkin.Part
            if abs(c.arm) > 0.99, t > 0.25, t < 0.8, simd_distance(q, simd_mix(b, w, SIMD3(repeating: t))) < 0.06 { part = c.arm < 0 ? .forearmLeft : .forearmRight }
            else if c.arm == 0, c.at.y > 1.12, c.at.y < 1.34, c.at.z > -0.2, abs(c.at.x) < 0.12 { part = .torso } else { continue }
            most[part] = max(most[part] ?? 0, simd_distance(RiderBones.armour(c.at, on: part).at, c.to))
        }
        XCTAssertEqual(Set(most.keys), [.forearmLeft, .forearmRight, .torso])
        for (part, m) in most { XCTAssertLessThan(m, 0.012, "\(part)") }
    }

    /// Lean and big riders' arms are as thick on the drops as on the hoods, and their hands on the same bar.
    func testEveryBuildReachesTheDrops() throws {
        for build in RiderBuild.allCases {
            var look = RiderNode.Look(jersey: .red)
            look.build = build
            let all = try corners(statics(rider(look, 5)))
            let hand = all.filter { $0.arm > 0.99 && $0.at.z < RiderBones.hand.at.z - 0.03 }
            XCTAssertLessThan(simd_distance(hand.reduce(.zero) { $0 + $1.to } / Float(hand.count), Self.hold), 0.05, "\(build)")
            // (The head goes down with the neck and no other way, so a build's jaw is as wide there.)
            let face = all.filter { $0.arm == 0 && $0.at.y > 1.42 && $0.at.z < -0.45 }
            XCTAssertGreaterThan(face.count, 50)
            for c in face { XCTAssertEqual(c.to.x, c.at.x, accuracy: 0.0005, "\(build)'s face") }
        }
    }

    /// Going for it, they stay where they are on the road, and the bike rocks no further than it did.
    func testSprintingDoesntMoveARiderOnTheRoad() throws {
        let r = try rider(.init(jersey: .red), 5), body = try XCTUnwrap(r.root.childNodes.first)
        let at = SIMD3<Float>(3, 1, -7)
        var lean: Float = 0
        for f in 0..<900 {
            r.ride(position: at, forward: SIMD3(0, 0, -1), speed: 13, cadence: 108, dt: 1.0 / 60, bend: nil, sprint: f > 120 && f < 600 ? 1.3 : 0)
            XCTAssertEqual(r.root.simdPosition, at)
            // (The shoulders, as the shader has them, over the leaning bike.)
            let roll = body.eulerAngles.z, high = RiderBones.upperArm.to.y
            XCTAssertLessThan(abs(r.posedBody.x * cos(roll) - high * sin(roll)), 0.025, "swinging from side to side")
            lean = max(lean, abs(body.eulerAngles.z))
            if f == 300 { XCTAssertEqual(r.posedDrop.x, 1) }
            // (Two seconds on: 1.2 to be sure it is over, 0.8 to come up.)
            if f == 730 { XCTAssertEqual(r.posedDrop.x, 0) }
        }
        XCTAssertEqual(r.posedDrop, .zero)
        XCTAssertLessThan(lean * 180 / .pi, 2.4)
    }

    /// With TEST_RUNNER_BIKAR_RIDER_STRIP=<folder>: eight frames through the change, from behind, the side and in
    /// front; and, to compare, out of the saddle with their hands on the hoods, as on a climb.
    func testDrawTheChange() throws {
        guard let path = ProcessInfo.processInfo.environment["BIKAR_RIDER_STRIP"] else { throw XCTSkip("no folder") }
        let views: [(eye: SIMD3<Float>, at: SIMD3<Float>)] = [(SIMD3(0, 1.45, 4.4), SIMD3(0, 0.88, 0)), (SIMD3(4.4, 1.15, -0.1), SIMD3(0, 0.88, -0.05)), (SIMD3(1.3, 1.25, -4.2), SIMD3(0, 0.88, 0))]
        let size = CGSize(width: 260, height: 330), frames = 8
        for drops in [false, true] {
            let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), lights = RiderLights(a, cycling: false, shadows: nil), scene = SCNScene()
            let r = RiderNode(look: .init(jersey: .systemTeal, helmet: .white), label: nil)
            r.setCameraDistance(4)
            scene.background.contents = UIColor(white: 0.55, alpha: 1)
            scene.rootNode.addChildNode(r.root)
            scene.rootNode.addChildNode(lights.sun)
            let ambient = SCNNode(), camera = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 500
            scene.rootNode.addChildNode(ambient)
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 26
            scene.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let up = simd_normalize(SIMD3<Float>(0, drops ? 0 : 0.16, -1))
            func step(_ dt: Double, _ sprint: Double) {
                r.ride(position: .zero, forward: up, speed: drops ? 12 : 5, cadence: 100, dt: dt, bend: nil, sprint: sprint)
            }
            for _ in 0..<240 { step(1.0 / 60, 0) }
            for _ in 0..<7200 where !drops && r.pose.stand == 0 { step(1.0 / 60, 0) }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let picture = UIGraphicsImageRenderer(size: CGSize(width: size.width * CGFloat(frames), height: size.height * 3), format: format).image { _ in
                for f in 0..<frames {
                    for _ in 0..<8 { step(1.0 / 60, 1.3) }
                    r.root.simdOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
                    for (k, v) in views.enumerated() {
                        camera.simdPosition = v.eye
                        camera.simdLook(at: v.at, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
                        renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).draw(at: CGPoint(x: size.width * CGFloat(f), y: size.height * CGFloat(k)))
                    }
                }
            }
            try XCTUnwrap(picture.pngData()).write(to: URL(fileURLWithPath: path).appendingPathComponent("change-\(drops ? "after" : "before").png"))
        }
    }

    /// With the same folder: what a rider's meshes hold at each level of detail, how much of it is for the drops, and what a frame of
    /// riding along and of sprinting takes (costs.txt).
    func testWriteWhatItCosts() throws {
        guard let path = ProcessInfo.processInfo.environment["BIKAR_RIDER_STRIP"] else { throw XCTSkip("no folder") }
        var lines: [String] = []
        let r = try rider(.init(jersey: .red), 5)
        for metres in [Float(4), 40, 200] {
            r.setCameraDistance(metres)
            var all = 0, drops = 0, seen: Set<ObjectIdentifier> = []
            r.root.enumerateHierarchy { n, _ in
                for source in n.geometry?.sources ?? [] where seen.insert(ObjectIdentifier(source)).inserted { all += source.data.count }
                for source in n.geometry?.sources(for: .texcoord).dropFirst(2) ?? [] { drops += source.data.count }
            }
            lines.append("\(Int(metres)) m: \(all) bytes of corners, \(drops) of them for the drops")
        }
        r.setCameraDistance(4)
        for sprint in [0, 1.3, 0, 1.3] {
            let from = CACurrentMediaTime()
            for _ in 0..<20_000 { r.ride(position: .zero, forward: SIMD3(0, 0, -1), speed: 13, cadence: 105, dt: 1.0 / 60, bend: nil, sprint: sprint) }
            lines.append("sprint \(sprint): \((CACurrentMediaTime() - from) / 20_000 * 1e6) µs a frame")
        }
        try lines.joined(separator: "\n").write(to: URL(fileURLWithPath: path).appendingPathComponent("costs.txt"), atomically: true, encoding: .utf8)
    }
}
