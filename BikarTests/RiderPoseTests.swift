import SceneKit
import XCTest
@testable import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// How a rider moves on the bike (`RiderPose`), and what can't happen to one.
@MainActor
final class RiderPoseTests: XCTestCase {
    /// A clock put back (or a frame timed before the last) mustn't lean a rider past their foot-down lean, further
    /// every frame, until they lie in the road.
    func testAClockPutBackNeverLaysARiderDown() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        let body = try XCTUnwrap(r.root.childNodes.first)
        for (down, dt) in [(false, 1.0 / 60), (false, -5), (true, -5), (false, -0.4), (true, 1.0 / 60)] {
            for _ in 0..<20 {
                r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: down ? 0 : 8, cadence: down ? 0 : 85, dt: dt, footDown: down)
                XCTAssertLessThan(abs(body.eulerAngles.z), 0.3, "leaning \(body.eulerAngles.z) after a step of \(dt) s")
            }
        }
    }

    /// The clock held for a picture, a bunch is drawn riding: feet on the pedals, each at a point of the stroke of their own,
    /// leaning as the bend asks, and the same however long the picture takes. Really stopped after it, a foot goes down.
    func testABunchHeldForAPictureIsRiding() throws {
        let ahead = SIMD3<Float>(0, 0, -1), dt = 1.0 / 60
        let bunch = (0..<10).map { _ in RiderNode(look: .init(jersey: .red), label: nil) }
        func hold(_ pull: Float) { for (i, r) in bunch.enumerated() { r.hold(position: .zero, forward: ahead, speed: 9, bend: .init(pull: pull, next: pull), who: Int32(i)) } }
        // From a stop, as a ride is while its world is built.
        for r in bunch { for _ in 0..<120 { r.update(position: .zero, forward: ahead, speed: 0, cadence: 0, dt: dt, footDown: true) } }
        hold(0)
        let strokes = bunch.map(\.stroke)
        XCTAssertTrue(strokes.allSatisfy { $0.footDown == 0 })
        let round = Set(strokes.map { Int(((($0.crank / (2 * .pi)).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)) * 8) })
        XCTAssertGreaterThanOrEqual(round.count, 5, "legs in step: \(strokes.map(\.crank))")
        XCTAssertTrue(bunch.allSatisfy { abs($0.posedRoll) < 0.05 }, "upright on a straight road")
        for _ in 0..<200 { hold(0) }
        XCTAssertEqual(bunch.map(\.stroke.crank), strokes.map(\.crank), "a still is still")
        for r in bunch { r.hold(position: SIMD3(5, 0, 0), forward: ahead, speed: 9, bend: .init(pull: 0.3, next: 0.3), who: 1) }
        XCTAssertTrue(bunch.allSatisfy { abs($0.cornerLean - atan(0.3)) < 0.03 }, "leaning into a bend: \(bunch.map(\.cornerLean))")
        for r in bunch { for _ in 0..<120 { r.update(position: .zero, forward: ahead, speed: 0, cadence: 0, dt: dt, footDown: true) } }
        XCTAssertTrue(bunch.allSatisfy { $0.stroke.footDown == 1 && $0.posedRoll > 0.2 }, "stopped, a foot goes down")
    }

    /// In a pressure suit and on a light-cycle too, a rider leaning into a bend holds the head level; not on Smooth, where the
    /// shader that turns it isn't theirs.
    func testHeadsAreLevelInEveryWorld() throws {
        defer { RiderNode.levelsAll = true }
        for all in [true, false] {
            RiderNode.levelsAll = all
            for world in [Realm.home, .mars, .neon] {
                let r = RiderNode(look: .init(jersey: .red), label: nil)
                r.dress(for: [world])
                r.setDressing(.whole(world))
                for _ in 0..<240 { r.ride(position: .zero, forward: SIMD3(0, 0, -1), speed: 9, cadence: 85, dt: 1.0 / 60, bend: .init(pull: 0.35, next: 0.35)) }
                XCTAssertGreaterThan(r.cornerLean, 0.25)
                XCTAssertEqual(r.posedLow.z, all || world == .home ? Cornering.level * r.cornerLean : 0, accuracy: 0.01, "\(world), \(all)")
                XCTAssertTrue(world == .home || (r.posedBody.x == 0 && r.posedBody.y == 0), "a suit's body sits as it's made")
            }
        }
        // The neon rider's neck, where the tuck about the hips takes it.
        XCTAssertLessThan(simd_distance(RiderPose.tucked(RiderPose.neck), SIMD2(1.157, -0.441)), 0.005)
    }

    /// The pose reaches the shader through `PoseRow`, not a number on the rider's materials: the picture moves with the row alone,
    /// each rider's by their own, and a rider who's gone gives theirs back.
    func testThePoseIsDrawnFromTheRidersOwnRow() throws {
        let one = RiderNode(look: .init(jersey: .red), label: nil), other = RiderNode(look: .init(jersey: .red), label: nil)
        let scene = SCNScene(), camera = SCNNode(), ambient = SCNNode()
        scene.rootNode.addChildNode(one.root)
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        scene.rootNode.addChildNode(ambient)
        camera.camera = SCNCamera()
        camera.simdPosition = SIMD3(0, 1.2, 3)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        func drawn() throws -> [UInt8] {
            let image = try XCTUnwrap(renderer.snapshot(atTime: 0, with: CGSize(width: 160, height: 200), antialiasingMode: .none).cgImage)
            var bytes = [UInt8](repeating: 0, count: 160 * 200 * 4)
            try XCTUnwrap(CGContext(data: &bytes, width: 160, height: 200, bitsPerComponent: 8, bytesPerRow: 640, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)).draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 200))
            return bytes
        }
        func apart(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 24 ? 1 : 0) } }
        let still = try drawn()
        other.poseRow.put(SIMD4(0.1, 1, 0, 0), .zero)
        XCTAssertEqual(apart(still, try drawn()), 0, "another rider's pose moves this one")
        one.poseRow.put(SIMD4(0.1, 1, 0, 0), .zero)
        XCTAssertGreaterThan(apart(still, try drawn()), 300, "the pose isn't drawn")
        for _ in 0..<PoseRow.rows * 3 { XCTAssertNotNil(PoseRow().row, "rows aren't given back") }
    }

    /// Riders face the way they ride whichever way the road runs. Due south on the level (Pulse Avenue's sprint) is the
    /// hard case.
    func testRidersFaceTheWayTheyRide() {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        let ways: [SIMD3<Float>] = [SIMD3(0, 0, 1), SIMD3(0, 0, -1), SIMD3(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0.0001, 0, 1),
                                    SIMD3(0, 0.05, 1), SIMD3(0, -0.12, 1), SIMD3(0.7, 0.08, -0.7)]
        for way in ways {
            let forward = simd_normalize(way)
            r.update(position: SIMD3(40, 3, -20), forward: forward, speed: 8, cadence: 85, dt: 1.0 / 60)
            XCTAssertGreaterThan(simd_dot(r.root.simdWorldFront, forward), 0.9999, "riding \(way), facing \(r.root.simdWorldFront)")
            XCTAssertGreaterThan(r.root.simdWorldUp.y, 0.9, "riding \(way), leaning over")
            XCTAssertEqual(r.root.simdWorldRight.y, 0, accuracy: 0.0001, "riding \(way), leaning to one side")
        }
    }

    /// Out of the saddle for part of a climb, never on the flat or stopped; no two riders at once by rule.
    func testRidersStandOnClimbs() {
        func share(_ grade: Float, speed: Float = 4, cadence: Float = 75, seed: Int32 = 3) -> Float {
            var p = RiderPose(seed: seed), up = 0
            for _ in 0..<60_000 {
                p.move(grade: grade, speed: speed, cadence: cadence, footDown: false, dt: 1.0 / 30)
                if p.stand > 0.5 { up += 1 }
            }
            return Float(up) / 60_000
        }
        XCTAssertEqual(share(0), 0)
        XCTAssertEqual(share(0.03), 0)
        XCTAssertEqual(share(0.10, speed: 0), 0)
        let easy = share(0.06), steep = share(0.12)
        XCTAssertGreaterThan(easy, 0.08)
        XCTAssertLessThan(easy, 0.4)
        XCTAssertGreaterThan(steep, easy)
        XCTAssertLessThan(steep, 0.6)
        XCTAssertGreaterThan(share(0, speed: 16, cadence: 110), 0.95, "a sprint is out of the saddle")
    }

    /// Looks round now and then, not all the time.
    func testRidersLookRound() {
        var p = RiderPose(seed: 5), turned = 0, most: Float = 0
        for _ in 0..<60_000 {
            p.move(grade: 0, speed: 9, cadence: 85, footDown: false, dt: 1.0 / 30)
            if abs(p.look) > 0.1 { turned += 1 }
            most = max(most, abs(p.look))
        }
        let share = Double(turned) / 60_000
        XCTAssertGreaterThan(share, 0.03)
        XCTAssertLessThan(share, 0.2)
        XCTAssertGreaterThan(most, 0.2)
        XCTAssertLessThan(most, 0.8)
    }

    /// A live reading hovering at a sprint's speed and cadence, or a gradient at a climb's, doesn't bob a rider up and down.
    func testNoisyReadingsDontBobARiderUpAndDown() {
        func changes(_ seconds: Int, _ at: (Float) -> (grade: Float, speed: Float, cadence: Float)) -> Int {
            var p = RiderPose(seed: 3), n = 0, up = false, heading: Float = 0, was: Float = 0
            for f in 0..<seconds * 60 {
                let v = at(Noise.cell(Int32(f / 15), 7, 0x51) * 2 - 1)
                p.move(grade: v.grade, speed: v.speed, cadence: v.cadence, footDown: false, dt: 1.0 / 60)
                if p.stand != was { let h: Float = p.stand > was ? 1 : -1; if h != heading { n += 1; heading = h }; was = p.stand }
                up = up || p.stand > 0.5
            }
            XCTAssertTrue(up)
            return n
        }
        XCTAssertLessThanOrEqual(changes(60) { (0, 14.5 + 0.6 * $0, 100 + 5 * $0) }, 2, "hovering at a sprint")
        XCTAssertLessThanOrEqual(changes(94) { (0.045 + 0.004 * $0, 4, 75) }, 6, "hovering at a climb's gradient")
    }

    // MARK: Each their own way

    /// A bunch doesn't pedal in step: each solo bot starts somewhere of their own, at a cadence of their own that
    /// follows the road.
    func testABunchIsntInStep() {
        func cadence(_ seed: Int32, grade: Float, speed: Float) -> Float {
            var p = RiderPose(seed: seed), last: Float = 0
            for _ in 0..<20 * 60 {
                last = p.turn(grade: grade, speed: speed, dt: 1.0 / 60)
                p.move(grade: grade, speed: speed, cadence: last, footDown: false, dt: 1.0 / 60)
            }
            return last
        }
        let seeds = Array(Int32(1)...12)
        let flat = seeds.map { cadence($0, grade: 0, speed: 10) }
        XCTAssertGreaterThan(flat.max()! - flat.min()!, 6, "each their own: \(flat)")
        for (k, c) in zip(seeds, flat) {
            XCTAssertTrue((75...105).contains(c), "\(c) on the flat")
            XCTAssertLessThan(cadence(k, grade: 0.08, speed: 4), c - 8, "slower up a climb")
            XCTAssertGreaterThan(cadence(k, grade: 0, speed: 16), c + 5, "faster in a sprint")
            XCTAssertEqual(cadence(k, grade: -0.06, speed: 15), 0, "freewheeling down a fast hill")
            XCTAssertLessThan(cadence(k, grade: 0, speed: 1.2), 35, "off the line in the lowest gear")
        }
        let quarters = Set(seeds.map { Int(RiderPose(seed: $0).start / (.pi / 2)) })
        XCTAssertEqual(quarters, [0, 1, 2, 3], "their pedals start all round the stroke")
    }

    /// Freewheeling, the pedals come round level and stay there; and a rider told their cadence keeps to it.
    func testFreewheelingHoldsThePedalsLevel() throws {
        for _ in 0..<6 {
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            try XCTSkipUnless(r.isAuthored)
            let crank = try XCTUnwrap(r.root.childNode(withName: "crank", recursively: true))
            r.fallOutOfStep()
            let down = simd_normalize(SIMD3<Float>(0, -0.16, -1))
            for _ in 0..<120 { r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 14, cadence: nil, dt: 1.0 / 60) }
            XCTAssertGreaterThan(r.pose.turning, 60)
            var was = crank.eulerAngles.x
            for f in 0..<60 * 8 {
                r.update(position: .zero, forward: down, speed: 15, cadence: nil, dt: 1.0 / 60)
                let turned = remainder(crank.eulerAngles.x - was, 2 * .pi)
                XCTAssertLessThan(turned, 0.0001, "never backwards")
                if f > 60 * 6 { XCTAssertEqual(turned, 0, accuracy: 0.0001, "held still") }
                was = crank.eulerAngles.x
            }
            XCTAssertGreaterThan(abs(sin(was)), 0.99, "level: \(was)")
        }
    }

    /// Down over the bars at speed, sat up on a climb, each a little lower or higher than the next.
    func testRidersTuckAtSpeedAndSitUpOnClimbs() {
        func low(_ seed: Int32, grade: Float, speed: Float) -> Float {
            var p = RiderPose(seed: seed)
            for _ in 0..<15 * 60 { p.move(grade: grade, speed: speed, cadence: 70, footDown: false, dt: 1.0 / 60) }
            return p.low
        }
        let fast = (Int32(1)...10).map { low($0, grade: 0, speed: 14) }
        for (k, f) in fast.enumerated() {
            XCTAssertGreaterThan(f, 0.3)
            XCTAssertLessThanOrEqual(f, 1)
            XCTAssertLessThan(low(Int32(k + 1), grade: 0.04, speed: 5), 0)
        }
        XCTAssertGreaterThan(fast.max()! - fast.min()!, 0.15, "no two the same")
    }

    /// Each corner of the rider is lit by how open it is (rider.py's `shade_in`), in every world and at every level.
    func testTheRidersFoldsAreShaded() throws {
        for realm in [Realm.home, .mars, .neon] {
            let levels = try XCTUnwrap(RiderModel.levels(for: realm))
            for (i, level) in levels.enumerated() {
                let g = try XCTUnwrap(level.statics), s = try XCTUnwrap(g.sources(for: .color).first, "\(realm) \(i)")
                let open: [Float] = s.data.withUnsafeBytes { raw in
                    (0..<s.vectorCount).map { raw.loadUnaligned(fromByteOffset: s.dataOffset + $0 * s.dataStride, as: Float.self) }
                }
                XCTAssertLessThan(open.min()!, 0.8, "\(realm) \(i): nothing in shade")
                XCTAssertGreaterThanOrEqual(open.min()!, 0.45, "\(realm) \(i): too dark")
                XCTAssertGreaterThan(open.max()!, 0.97, "\(realm) \(i)")
            }
        }
    }

    /// The thighs give round the saddle rather than going through it: all round the stroke, and stopped with a foot down, in
    /// every world's kit. (Unmoved, they'd go 13 mm in, a pressure suit's as far.)
    func testThighsStayOutOfTheSaddle() throws {
        /// The saddle, nose to tail (rider.py's `SADDLE`): z, half its width, its top, how deep its sides are.
        let saddle: [SIMD4<Float>] = [
            SIMD4(0.0820, 0.0185, 1.0100, 0.0240), SIMD4(0.1200, 0.0200, 1.0118, 0.0260), SIMD4(0.1650, 0.0235, 1.0126, 0.0255),
            SIMD4(0.2050, 0.0325, 1.0135, 0.0245), SIMD4(0.2450, 0.0500, 1.0148, 0.0245), SIMD4(0.2800, 0.0660, 1.0160, 0.0240)]
        func inside(_ p: SIMD3<Float>) -> Float {
            guard let i = saddle.indices.dropLast().first(where: { saddle[$0].x <= p.z && p.z <= saddle[$0 + 1].x }) else { return 0 }
            let row = simd_mix(saddle[i], saddle[i + 1], SIMD4(repeating: (p.z - saddle[i].x) / (saddle[i + 1].x - saddle[i].x)))
            let u = abs(p.x) / row.y
            guard u < 1 else { return 0 }
            return max(min(row.y - abs(p.x), row.z - row.w * 0.55 * u * u * u - p.y, p.y - (row.z - row.w)), 0)
        }
        for realm in [Realm.home, .mars, .neon] {
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            try XCTSkipUnless(r.isAuthored)
            r.dress(for: [.home, .mars, .neon])
            r.setDressing(.whole(realm))
            r.setCameraDistance(5)
            let thighs = try ["thighL", "thighR"].map { try XCTUnwrap(r.root.childNode(withName: $0, recursively: true)) }
            let body = try XCTUnwrap(r.root.childNodes.first)
            let corners: [[SIMD3<Float>]] = try thighs.map { t in
                let s = try XCTUnwrap(t.geometry?.sources(for: .vertex).first)
                return s.data.withUnsafeBytes { raw in
                    (0..<s.vectorCount).map { i in
                        func at(_ k: Int) -> Float { raw.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + k * 4, as: Float.self) }
                        return SIMD3(at(0), at(1), at(2))
                    }
                }
            }
            func deepest() -> Float {
                zip(thighs, corners).map { t, list in list.map { inside(t.simdConvertPosition($0, to: body)) }.max()! }.max()!
            }
            var most: Float = 0
            for _ in 0..<60 {   // (a turn and a bit)
                r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 8, cadence: 70, dt: 1.0 / 60)
                most = max(most, deepest())
            }
            XCTAssertLessThan(most, 0.006, "\(realm), pedalling")
            for _ in 0..<120 { r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 0, cadence: 0, dt: 1.0 / 60, footDown: true) }
            XCTAssertLessThan(deepest(), 0.004, "\(realm), stopped")
        }
    }

    // MARK: Steady over the road

    /// Points on the rider, in their own frame: `rides` for the bike's, which the body's shader leaves alone.
    private static let points: [(name: String, at: SIMD3<Float>, rides: Bool)] = [
        ("head", SIMD3(0, 1.505, -0.425), false), ("shoulder", SIMD3(0.178, 1.352, -0.262), false),
        ("hip", SIMD3(0.088, 1.10, 0.245), false), ("hood", SIMD3(0.21, 0.92, -0.62), true)]

    /// Where `RiderPose.shader` puts a corner of the body (but for the head's own turn and nod).
    private static func posed(_ p: SIMD3<Float>, _ b: SIMD4<Float>) -> SIMD3<Float> {
        guard p.y > 0.93 else { return p }
        func step(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
        let seat = step(-0.12, 0.08, p.z), arm = step(0.98, 1.22, p.y)
        let sitting = arm * (1 - step(-0.25, 0.15, p.z)), standing = max(arm, seat)
        let yz = SIMD2<Float>(0.10, -0.16) + (SIMD2<Float>(0.045, -0.18) - SIMD2<Float>(0.10, -0.16)) * seat
        return p + SIMD3(b.x * (sitting + (standing - sitting) * b.y), b.y * standing * yz.x, b.y * standing * yz.y)
    }

    private enum Riding { case seated, climbing, sprinting }

    private func step(_ r: RiderNode, _ how: Riding) {
        let (up, speed, cadence): (Float, Double, Double) = switch how {
        case .seated: (0, 9, 85)
        case .climbing: (0.24, 4, 75)
        case .sprinting: (0, 16, 110)
        }
        r.update(position: .zero, forward: simd_normalize(SIMD3(0, up, -1)), speed: speed, cadence: cadence, dt: 1.0 / 120)
    }

    /// How far each point goes from side to side over the road (metres, end to end) over two turns of the pedals, once
    /// the rider's settled into it; the most the bike leans (radians); and which way it leans as the right foot pushes.
    private func travel(_ r: RiderNode, _ how: Riding) throws -> (across: [String: Float], lean: Float, onRight: Float) {
        let body = try XCTUnwrap(r.root.childNodes.first), foot = try XCTUnwrap(r.root.childNode(withName: "crank", recursively: true))
        // (From the start of a spell out of the saddle on a climb, not the end of one.)
        if how == .climbing { for _ in 0..<120 * 60 { step(r, how); if r.pose.stand == 0 { break } } }
        for _ in 0..<120 * 90 {
            step(r, how)
            if how == .seated ? r.pose.stand == 0 : r.pose.stand == 1 { break }
        }
        XCTAssertEqual(r.pose.stand, how == .seated ? 0 : 1)
        for _ in 0..<150 { step(r, how) }
        var least: [String: Float] = [:], most: [String: Float] = [:], lean: Float = 0, onRight: Float = 0
        for _ in 0..<190 {
            step(r, how)
            XCTAssertEqual(r.pose.stand, how == .seated ? 0 : 1, "still at it")
            let roll = body.eulerAngles.z
            lean = max(lean, abs(roll))
            if sin(foot.eulerAngles.x) < -0.98 { onRight = roll }   // (the right pedal level, forward)
            for p in Self.points {
                let x = r.root.simdConvertPosition(p.rides ? p.at : Self.posed(p.at, r.posedBody), from: body).x
                least[p.name] = min(least[p.name] ?? x, x)
                most[p.name] = max(most[p.name] ?? x, x)
            }
        }
        return (most.merging(least) { $0 - $1 }, lean, onRight)
    }

    /// The ankle holds together all round the stroke, in the saddle and out of it: the shin ends at the foot's own ankle joint (a leg
    /// too short for the bottom of the stroke would come away from it), and bends there no further than an ankle does. The foot's
    /// near enough level at the bottom, and its heel's higher over the top.
    func testTheAnkleHoldsAllRoundTheStroke() throws {
        for how in [Riding.seated, .climbing, .sprinting] {
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            try XCTSkipUnless(r.isAuthored)
            _ = try travel(r, how)
            func part(_ n: String) throws -> SCNNode { try XCTUnwrap(r.root.childNode(withName: n, recursively: true)) }
            let legs = [(try part("shinL"), try part("shoeL")), (try part("shinR"), try part("shoeR"))]
            var apart: Float = 0, bends: [Float] = [], top: Float = 0, bottom: Float = 0, high = -Float.infinity, low = Float.infinity
            for _ in 0..<95 {
                step(r, how)
                for (shin, shoe) in legs {
                    let end = shin.simdTransform * SIMD4(0, 0.44, 0, 1), ankle = shoe.simdTransform * SIMD4(0, 0.10, 0.135, 1)
                    apart = max(apart, simd_distance(end, ankle))
                    // The shin against the foot's own upright, forward positive; and how far the toes point down.
                    let up = -(shoe.simdTransform.inverse * shin.simdTransform.columns.1)
                    bends.append(atan2(-up.z, up.y) * 180 / .pi)
                    let toes = asin(shoe.simdTransform.columns.2.y) * 180 / .pi, height = shoe.simdTransform.columns.3.y
                    if height > high { (high, top) = (height, toes) }
                    if height < low { (low, bottom) = (height, toes) }
                }
            }
            XCTAssertLessThan(apart, 0.001, "\(how): the foot came off the leg")
            XCTAssertGreaterThan(bends.min()!, -20, "\(how)")
            XCTAssertLessThan(bends.max()!, 40, "\(how)")
            XCTAssertGreaterThan(top, bottom + 3, "\(how): the heel lifts over the top")
            if how == .seated { XCTAssertLessThan(bottom, 12, "all but level at the bottom") }
        }
    }

    /// The bike rocks a little under a rider whose head and shoulders stay over the road. The body goes against the
    /// bike: going with it, standing, a head would swing nearly 40 cm from side to side at every turn of the pedals.
    func testHeadAndShouldersStayOverTheRoad() throws {
        for _ in 0..<6 {   // (riders differ)
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            try XCTSkipUnless(r.isAuthored)
            let sat = try travel(r, .seated)
            XCTAssertLessThan(sat.across["head"]!, 0.02)
            XCTAssertLessThan(sat.across["shoulder"]!, 0.02)
            XCTAssertGreaterThan(sat.across["head"]!, 0.002, "not a statue")
            for how in [Riding.climbing, .sprinting] {
                let r = RiderNode(look: .init(jersey: .red), label: nil)
                let up = try travel(r, how)
                XCTAssertLessThan(up.across["head"]!, 0.02, "\(how)")
                XCTAssertLessThan(up.across["shoulder"]!, 0.025, "\(how)")
                XCTAssertGreaterThan(up.across["shoulder"]!, 0.004, "\(how): not a statue")
                XCTAssertLessThan(up.across["hip"]!, 0.05, "\(how)")
                XCTAssertGreaterThan(up.lean, 1.2 * .pi / 180, "\(how): the bike rocks")
                XCTAssertLessThan(up.lean, 2.3 * .pi / 180, "\(how)")
                XCTAssertGreaterThan(up.onRight, 0.015, "\(how): away from the foot that's pushing")
            }
        }
        // A body that goes with the bike, measured the same way with the pedals level: these checks see it.
        let r = RiderNode(look: .init(jersey: .red), label: nil), body = try XCTUnwrap(r.root.childNodes.first)
        for foot: Float in [-1, 1] {
            body.eulerAngles.z = -0.085 * foot
            for p in Self.points where p.name == "head" || p.name == "shoulder" {
                let x = r.root.simdConvertPosition(Self.posed(p.at, SIMD4(1.05 * 0.085 * foot, 1, 0, 0)), from: body).x - p.at.x
                XCTAssertGreaterThan(abs(x), 0.15, "the old \(p.name)")
                let still = r.root.simdConvertPosition(Self.posed(p.at, SIMD4(RiderPose.across(rock: -0.085 * foot, stand: 1), 1, 0, 0)), from: body).x - p.at.x
                XCTAssertLessThan(abs(still), 0.03, "even rocked that far, the \(p.name)")
            }
        }
        XCTAssertLessThan(RiderPose.rock(stand: 1, cadence: 140, style: 1), RiderPose.rock(stand: 1, cadence: 90, style: 1), "no shimmer")
    }

    /// Riders whose bodies don't give (another world's own model, or up the road) don't swing with the bike either.
    func testRigidRidersDontSwing() throws {
        for how in [Riding.climbing, .sprinting] {
            let far = RiderNode(look: .init(jersey: .red), label: nil)
            try XCTSkipUnless(far.isAuthored)
            far.setCameraDistance(120)
            let mars = RiderNode(look: .init(jersey: .red), label: nil)
            mars.dress(for: [.home, .mars, .neon])
            mars.setDressing(.whole(.mars))
            for r in [far, mars] {
                let went = try travel(r, how)
                // (Up the road nothing gives. In a suit the head alone turns to look, when it does: `poseBody`.)
                let b = r.posedBody
                XCTAssertEqual(SIMD3(b.x, b.y, b.w), .zero, "\(how)")
                XCTAssertLessThanOrEqual(abs(b.z), r === far ? 0 : 0.45, "\(how)")
                XCTAssertLessThan(went.across["head"]!, 0.035, "\(how)")
                XCTAssertLessThan(went.lean, 0.7 * .pi / 180, "\(how)")
            }
        }
    }

    /// A rider out of the saddle who changes level of detail, or rides into another world, sits down rather than jumping.
    func testNoJumpBetweenLevelsOrWorlds() throws {
        let changes: [(String, (RiderNode) -> Void)] = [
            ("up the road", { $0.setCameraDistance(120) }), ("nearer", { $0.setCameraDistance(30) }),
            ("closer still", { $0.setCameraDistance(5) }),
            ("into a gate", { $0.setDressing(.split(before: .home, after: .mars, plane: SIMD4(0, 0, -1, 0), glow: .one)) })]
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        try XCTSkipUnless(r.isAuthored)
        r.dress(for: [.home, .mars, .neon])
        let body = try XCTUnwrap(r.root.childNodes.first)
        for _ in 0..<600 { step(r, .sprinting) }
        XCTAssertEqual(r.posedBody.y, 1)
        for (name, change) in changes {
            change(r)
            for _ in 0..<120 {
                let was = Self.points.map { body.simdConvertPosition(Self.posed($0.at, r.posedBody), to: r.root) }
                step(r, .sprinting)
                for (k, p) in Self.points.enumerated() {
                    let now = body.simdConvertPosition(Self.posed(p.at, r.posedBody), to: r.root)
                    // (Every frame at 120 a second, or every fourth up the road, where that's under a pixel.)
                    XCTAssertLessThan(simd_distance(now, was[k]), name == "up the road" ? 0.03 : 0.022, "\(name): the \(p.name)")
                }
            }
        }
    }

    /// The hands stay on the hoods: nothing of the body near them moves with it.
    func testHandsStayOnTheHoods() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        try XCTSkipUnless(r.isAuthored)
        r.setCameraDistance(5)
        let g = try XCTUnwrap(r.root.childNode(withName: "statics", recursively: true)?.geometry)
        let source = try XCTUnwrap(g.sources(for: .vertex).first), uv = try XCTUnwrap(g.sources(for: .texcoord).first)
        func value(_ s: SCNGeometrySource, _ i: Int, _ k: Int) -> Float {
            s.data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + k * s.bytesPerComponent, as: Float.self) }
        }
        try XCTSkipUnless(source.usesFloatComponents && source.bytesPerComponent == 4 && uv.usesFloatComponents && uv.bytesPerComponent == 4)
        var hands = 0, most: Float = 0
        let b = SIMD4<Float>(RiderPose.across(rock: 0.04, stand: 1), 1, 0, 0)
        for i in 0..<source.vectorCount {
            let p = SIMD3(value(source, i, 0), value(source, i, 1), value(source, i, 2))
            guard value(uv, i, 0) > -0.5, abs(simd_length(SIMD2(p.y - 0.93, p.z + 0.64))) < 0.06, abs(abs(p.x) - 0.21) < 0.05 else { continue }
            hands += 1
            // (And tucked right in, which moves the arms above them alone.)
            let q = Self.posed(p, b), arm = simd_smoothstep(0.98, 1.22, p.y) * (1 - simd_smoothstep(-0.25, 0.15, p.z))
            most = max(most, simd_distance(p, q) + arm * simd_length(RiderPose.tuck))
        }
        XCTAssertGreaterThan(hands, 100)
        XCTAssertLessThan(most, 0.004)
    }

    /// Stopped, the left foot rests on the road at every level of detail, in every world's shoe, the leg a little bent; and
    /// it never goes through the road on its way down.
    func testTheFootRestsOnTheRoad() throws {
        for realm in [Realm.home, .mars, .neon] {
            for (level, distance) in [(0, Float(5)), (1, 30), (2, 120)] {
                let r = RiderNode(look: .init(jersey: .red), label: nil)
                try XCTSkipUnless(r.isAuthored)
                r.dress(for: [.home, .mars, .neon])
                r.setDressing(.whole(realm))
                r.setCameraDistance(distance)
                func part(_ n: String) throws -> SCNNode { try XCTUnwrap(r.root.childNode(withName: n, recursively: true)) }
                let shoe = try part("shoeL"), thigh = try part("thighL"), shin = try part("shinL")
                let source = try XCTUnwrap(shoe.geometry?.sources(for: .vertex).first)
                let corners: [SIMD3<Float>] = source.data.withUnsafeBytes { raw in
                    (0..<source.vectorCount).map { i in
                        func at(_ k: Int) -> Float { raw.loadUnaligned(fromByteOffset: source.dataOffset + i * source.dataStride + k * 4, as: Float.self) }
                        return SIMD3(at(0), at(1), at(2))
                    }
                }
                func lowest() -> Float { corners.map { shoe.simdConvertPosition($0, to: r.root).y }.min()! }
                for _ in 0..<60 { r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 6, cadence: 80, dt: 1.0 / 60) }
                for _ in 0..<120 {
                    r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 0, cadence: 0, dt: 1.0 / 60, footDown: true)
                    XCTAssertGreaterThan(lowest(), -0.001, "\(realm) \(level), on its way down")
                }
                XCTAssertLessThan(lowest(), 0.010, "\(realm) \(level): off the road")
                let bend = acos(simd_dot(thigh.simdWorldTransform.columns.1, shin.simdWorldTransform.columns.1)) * 180 / .pi
                XCTAssertGreaterThan(bend, 10, "\(realm) \(level): a locked knee")
                XCTAssertLessThan(bend, 45, "\(realm) \(level)")
            }
        }
    }

    /// Steering across the road and back isn't a corner: no leaning one way and the other for it. Bots steer by up to 0.1
    /// radians at up to 0.8 / speed a second, all at once as they pass 1 m/s; you and group rides by up to 0.25.
    func testSteeringAcrossDoesntRockARider() {
        func lean(_ speed: Double, seconds: Double = 8, _ yaw: (Double) -> Double) -> (most: Float, end: Float) {
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            var most: Float = 0
            for f in 0...Int(seconds * 60) {
                let a = yaw(Double(f) / 60)
                r.update(position: .zero, forward: SIMD3(-Float(sin(a)), 0, -Float(cos(a))), speed: speed, cadence: 0, dt: 1.0 / 60)
                most = max(most, abs(r.cornerLean))
            }
            return (most * 180 / .pi, r.cornerLean)
        }
        func ease(_ t: Double, _ over: Double) -> Double { let x = min(max(t / over, 0), 1); return x * x * (3 - 2 * x) }
        for speed in [4.0, 10, 16] {
            for over in [0.5, 1, 2] {
                let n = lean(speed) { 0.1 * (ease($0, over) - ease($0 - over - 1, over)) }
                XCTAssertLessThan(n.most, 1.2, "0.1 in \(over) s at \(speed) m/s")
            }
            let noise = lean(speed, seconds: 20) { t in 0.006 * (sin(1.9 * t) + sin(3.5 * t + 1) + sin(5.7 * t + 2) + sin(8.8 * t + 4)) }
            XCTAssertLessThan(noise.most, 0.5, "a bunch's shuffling at \(speed) m/s")
        }
        for speed in [3.0, 10, 16] {
            let rate = 0.8 / speed
            XCTAssertLessThan(lean(speed) { min(0.1, rate * $0) - min(0.1, rate * max($0 - 2, 0)) }.most, 0.5, "a bot at \(speed) m/s")
        }
        for yaw in [0.1, 0.25] { XCTAssertLessThan(lean(1.01) { $0 > 0.5 ? yaw : 0 }.most, 0.5, "\(yaw) in one frame") }
        // (0.25 is a metre a second across at 4 m/s; any faster than that and it's a swerve, which leans.)
        for speed in [3.0, 4] { XCTAssertLessThan(lean(speed) { 0.25 * (ease($0, 0.5) - ease($0 - 1.5, 0.5)) }.most, 0.8, "0.25 at \(speed) m/s") }
        // A group ride's place across, eased after a half-metre hop.
        for speed in [3.0, 6, 10] { XCTAssertLessThan(lean(speed) { $0 < 0.5 ? 0 : min(0.25, 0.5 / 0.3 * exp(-($0 - 0.5) / 0.3) / speed) }.most, 0.5) }
        // And corners lean as they did.
        for (speed, radius) in [(8.0, 15.0), (10, 40), (14, 60), (16, 150)] {
            let want = Float(atan(min(speed * speed / radius / 9.81, 0.43)))
            XCTAssertEqual(lean(speed) { speed / radius * $0 }.end, want, accuracy: 0.01, "round \(radius) m at \(speed) m/s")
        }
    }

    /// Told which way the road goes, a rider leans by that alone: not for a swerve, however fast, and into a gentle bend at
    /// speed from its start.
    func testTheRoadsOwnWayIsWhatARiderLeansBy() {
        func way(_ a: Double) -> SIMD3<Float> { SIMD3(-Float(sin(a)), 0, -Float(cos(a))) }
        for speed in [4.0, 10, 16] {
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            for f in 0...180 {
                let swerve = 0.25 * sin(min(Double(f) / 60, 1) * .pi)
                r.update(position: .zero, forward: way(swerve), speed: speed, cadence: 0, dt: 1.0 / 60, road: way(0))
                XCTAssertEqual(r.cornerLean, 0, accuracy: 0.0001, "a swerve at \(speed) m/s")
            }
        }
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        for f in 0...60 {
            let a = 16.0 / 150 * Double(f) / 60
            r.update(position: .zero, forward: way(a), speed: 16, cadence: 0, dt: 1.0 / 60, road: way(a))
        }
        XCTAssertGreaterThan(r.cornerLean * 180 / .pi, 8, "a 150 m bend at 16 m/s, a second in")
    }

    /// A strip of a standing rider from behind over a turn of the pedals, as they ride and, above that, with a body
    /// that goes with the bike, drawn by the real renderer: `TEST_RUNNER_BIKAR_RIDER_STRIP=<folder>`.
    func testDrawAStandingRider() throws {
        guard let path = ProcessInfo.processInfo.environment["BIKAR_RIDER_STRIP"] else { throw XCTSkip("no folder") }
        let folder = URL(fileURLWithPath: path)
        try drawStopped(to: folder)
        for (name, how) in [("climb", Riding.climbing), ("sprint", .sprinting), ("seated", .seated)] {
            for front in [false, true] {
                let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), lights = RiderLights(a, cycling: false, shadows: nil)
                let r = RiderNode(look: .init(jersey: .systemRed, helmet: .white), label: nil), scene = SCNScene()
                let body = try XCTUnwrap(r.root.childNodes.first)
                scene.background.contents = UIColor(white: 0.55, alpha: 1)
                scene.rootNode.addChildNode(r.root)
                scene.rootNode.addChildNode(lights.sun)
                let ambient = SCNNode()
                ambient.light = SCNLight()
                ambient.light?.type = .ambient
                ambient.light?.intensity = 500
                scene.rootNode.addChildNode(ambient)
                let line = SCNNode(geometry: SCNBox(width: 0.004, height: 2.2, length: 0.004, chamferRadius: 0))   // a plumb line, for the eye
                line.geometry?.firstMaterial?.lightingModel = .constant
                line.geometry?.firstMaterial?.diffuse.contents = UIColor.black
                line.simdPosition = SIMD3(0, 1.1, front ? 1.2 : -1.2)
                scene.rootNode.addChildNode(line)
                let camera = SCNNode()
                camera.camera = SCNCamera()
                camera.camera?.fieldOfView = 24
                camera.simdPosition = front ? SIMD3(0.9, 1.35, -4.6) : SIMD3(0, 1.25, 4.8)
                camera.simdLook(at: SIMD3(0, 0.95, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
                scene.rootNode.addChildNode(camera)
                let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                renderer.scene = scene
                renderer.pointOfView = camera
                let went = try travel(r, how)
                print("[rider] \(name): lean \(went.lean * 180 / .pi)° each way; across (cm) \(went.across.mapValues { ($0 * 1000).rounded() / 10 })")
                r.root.simdOrientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
                let size = CGSize(width: 300, height: 480), frames = 8
                let turn = how == .seated ? 85.0 : how == .climbing ? 75 : 110
                let picture = UIGraphicsImageRenderer(size: CGSize(width: size.width * CGFloat(frames), height: size.height * 2), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { _ in
                    for f in 0..<frames {
                        let (up, speed): (Float, Double) = how == .climbing ? (0.24, 4) : (0, how == .seated ? 9 : 16)
                        r.update(position: .zero, forward: simd_normalize(SIMD3(0, up, -1)), speed: speed, cadence: turn, dt: 60 / turn / Double(frames))
                        r.root.simdOrientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
                        let now = (r.posedBody, body.eulerAngles.z)
                        renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).draw(at: CGPoint(x: size.width * CGFloat(f), y: size.height))
                        // The bike rocking further, and the body going with it. (The legs stay as they are, so the hips
                        // part from them.)
                        let s = sin(r.root.childNode(withName: "crank", recursively: true)!.eulerAngles.x), e = Float(min(1, turn / 90)), up1 = r.pose.stand
                        let old = SIMD4(1.05 * (0.010 + 0.075 * up1) * e * s * up1 + 0.011 * s * e * (1 - up1), up1, now.0.z, now.0.w)
                        body.eulerAngles.z = -(0.010 + 0.075 * up1) * e * s
                        r.poseRow.put(old, r.posedLow)
                        renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).draw(at: CGPoint(x: size.width * CGFloat(f), y: 0))
                        r.poseRow.put(now.0, r.posedLow)
                        body.eulerAngles.z = now.1
                    }
                }
                try XCTUnwrap(picture.pngData()).write(to: folder.appendingPathComponent("\(name)-\(front ? "front" : "behind").png"))
            }
        }
    }

    /// The left foot on the road, from the left and from in front, at each level of detail.
    private func drawStopped(to folder: URL) throws {
        let size = CGSize(width: 480, height: 480), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 480 * 3, height: 960), format: format).image { _ in
            for (k, distance) in [Float(5), 30, 120].enumerated() {
                let r = RiderNode(look: .init(jersey: .systemRed, helmet: .white), label: nil), scene = SCNScene()
                r.setCameraDistance(distance)
                scene.background.contents = UIColor(white: 0.55, alpha: 1)
                scene.rootNode.addChildNode(r.root)
                let ambient = SCNNode(), road = SCNNode(geometry: SCNBox(width: 4, height: 0.02, length: 4, chamferRadius: 0))
                ambient.light = SCNLight()
                ambient.light?.type = .ambient
                scene.rootNode.addChildNode(ambient)
                scene.rootNode.addChildNode(RiderLights(Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), cycling: false, shadows: nil).sun)
                road.geometry?.firstMaterial?.lightingModel = .constant
                road.geometry?.firstMaterial?.diffuse.contents = UIColor(white: 0.35, alpha: 1)
                road.simdPosition.y = -0.01
                scene.rootNode.addChildNode(road)
                for _ in 0..<180 { r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 0, cadence: 0, dt: 1.0 / 60, footDown: true) }
                let camera = SCNNode(), renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                camera.camera = SCNCamera()
                camera.camera?.zNear = 0.05
                camera.camera?.fieldOfView = 24
                scene.rootNode.addChildNode(camera)
                renderer.scene = scene
                renderer.pointOfView = camera
                for (j, eye) in [SIMD3<Float>(-3, 0.45, 0.1), SIMD3(-0.9, 0.5, -3)].enumerated() {
                    camera.simdPosition = eye
                    camera.simdLook(at: SIMD3(-0.15, 0.45, 0.1), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
                    renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).draw(at: CGPoint(x: 480 * k, y: 480 * j))
                }
            }
        }
        try XCTUnwrap(picture.pngData()).write(to: folder.appendingPathComponent("foot-down.png"))
    }

    /// Ultra's most detailed rider is for the two nearest, and passes on when another comes clearly nearer.
    func testOnlyTheNearestTwoAreInFull() {
        let riders = (0..<5).map { _ in RiderNode(look: .init(jersey: .red), label: nil) }
        func held(_ d: [Float]) -> [Int] {
            var out: [Int] = []
            for _ in 0..<3 { out = riders.indices.filter { Nearest.claims(riders[$0], d[$0]) } }
            return out
        }
        XCTAssertEqual(held([3, 5, 7, 9, 11]), [0, 1])
        XCTAssertEqual(held([3, 5, 4.9, 9, 11]), [0, 1], "a hair nearer isn't enough")
        XCTAssertEqual(held([9, 8, 3, 4, 11]), [2, 3])
        XCTAssertEqual(held([.infinity, 50, 50, 50, 11]), [4])
    }

    /// The same parts show on a rider whatever they're wearing and however they're drawn: Ultra's nearest two, everyone else there,
    /// and every other level. (Nobody at home wears Mars's bubble helmet.)
    func testEveryoneWearsTheSameParts() throws {
        let was = ModelLibrary.prefersHi
        defer { ModelLibrary.prefersHi = was }
        let realms: [Realm] = [.home, .mars, .neon]
        /// The parts showing, by dressing, then level (and, close to, one of the nearest or not).
        func shown(hi: Bool, nearest: Bool) -> [String: Set<String>] {
            ModelLibrary.prefersHi = hi
            let others = (0..<2).map { _ in RiderNode(look: .init(jersey: .red), label: nil) }
            let r = RiderNode(look: .init(jersey: .red), label: nil)
            r.dress(for: Set(realms))
            var out: [String: Set<String>] = [:]
            for realm in realms {
                r.setDressing(.whole(realm))
                for (level, d) in [(0, Float(5)), (1, 30), (2, 120)] {
                    for (k, o) in others.enumerated() { o.setCameraDistance(nearest ? 500 : 0.5 + Float(k) * 0.1) }
                    for _ in 0..<2 { r.setCameraDistance(d) }
                    if hi, level == 0 { XCTAssertEqual(r.nearest, nearest) }
                    var parts = Set<String>()
                    for slot in RiderModel.Slot.allCases where r.root.childNode(withName: "\(slot)", recursively: true)?.geometry != nil { parts.insert("\(slot)") }
                    out["\(realm) \(level)"] = parts
                }
            }
            return out
        }
        let plain = shown(hi: false, nearest: true)
        for (k, v) in plain { XCTAssertTrue(v.contains("statics") && v.contains("frontWheel"), "\(k): \(v)") }
        // (Every world's own model has its helmet built in, so nobody wears the separate one.)
        for k in 0...2 { XCTAssertFalse(plain["home \(k)"]?.contains("helmet") ?? true) }
        XCTAssertEqual(shown(hi: true, nearest: true), plain)
        XCTAssertEqual(shown(hi: true, nearest: false), plain)
    }
}
