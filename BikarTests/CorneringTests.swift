import SceneKit
import XCTest
@testable import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// How riders go round a bend (`Cornering`, `RoadBends`): real angles for real speeds, seen coming, and nobody through
/// anybody or the road.
@MainActor
final class CorneringTests: XCTestCase {
    private let degrees: Float = 180 / .pi

    /// A road by its curve: straights and bends, each so many metres long at so much curve (+ left).
    private struct Road {
        let pieces: [(length: Double, curve: Double)]
        func heading(_ s: Double) -> Double {
            var at = 0.0, way = 0.0
            for p in pieces {
                if s <= at { break }
                way += min(s - at, p.length) * p.curve
                at += p.length
            }
            return way
        }
        func way(_ s: Double) -> SIMD2<Float> { let a = heading(s); return SIMD2(-Float(sin(a)), -Float(cos(a))) }
        /// Points along its middle, every 0.1 m.
        func middle(to end: Double) -> [SIMD2<Double>] {
            var p = SIMD2<Double>.zero, out = [p]
            for i in 0..<Int(end * 10) { let a = heading((Double(i) + 0.5) / 10); p += SIMD2(-sin(a), -cos(a)) * 0.1; out.append(p) }
            return out
        }
    }

    private static let hairpin = Road(pieces: [(100, 0), (.pi * 10, 0.1), (200, 0)])
    private static let corner = Road(pieces: [(100, 0), (.pi / 2 * 25, 1 / 25), (200, 0)])
    private static let chicane = Road(pieces: [(100, 0), (30, 0.05), (30, -0.05), (30, 0.04), (200, 0)])

    func testTheLeanIsTheRealOne() {
        // 40 km/h round 25 m: half a g, 26.7 degrees, freewheeling; pedalling, no more than the pedals allow.
        let v: Float = 40 / 3.6, pull = v * v / 25 / 9.81
        XCTAssertEqual(Cornering.lean(pull: pull, limit: Cornering.freewheeling) * degrees, 26.7, accuracy: 0.2)
        XCTAssertEqual(Cornering.lean(pull: -pull, limit: Cornering.freewheeling) * degrees, -26.7, accuracy: 0.2)
        let turning = Cornering.lean(pull: pull, limit: Cornering.pedalling) * degrees
        XCTAssertTrue((22...25).contains(turning), "\(turning)")
        XCTAssertLessThanOrEqual(Cornering.lean(pull: 3, limit: Cornering.freewheeling) * degrees, 37.01)
        // A gentle bend at speed leans; a road's wiggles don't.
        XCTAssertEqual(Cornering.lean(pull: 16 * 16 / 150 / 9.81, limit: 0.6) * degrees, 9.9, accuracy: 0.2)
        XCTAssertLessThan(Cornering.lean(pull: 0.02, limit: 0.6) * degrees, 0.1)
        // More turn, more lean, all the way.
        var was: Float = 0
        for i in 1...300 { let a = Cornering.lean(pull: Float(i) / 100, limit: 0.6); XCTAssertGreaterThanOrEqual(a, was); was = a }
    }

    func testTheBarsTurnByTheWheelbase() {
        // Round 10 m, a bike 1.02 m long turns its wheel 5.8 degrees; into a left-hander the bars go right for a moment first.
        XCTAssertEqual(Cornering.steer(curve: 0.1, lean: 0, rate: 0, speed: 5) * degrees, 5.8, accuracy: 0.1)
        XCTAssertEqual(Cornering.steer(curve: 0.04, lean: 0.46, rate: 0, speed: 11) * degrees, 2.1, accuracy: 0.1)
        XCTAssertLessThan(Cornering.steer(curve: 0, lean: 0.02, rate: 0.5, speed: 11), -0.01)
        XCTAssertEqual(Cornering.steer(curve: 0, lean: 0, rate: 0, speed: 11), 0)
    }

    /// The lean begins before the bend does, is all there at its middle, and is gone soon after it.
    func testTheLeanSeesTheBendComing() {
        let bends = RoadBends(), road = Self.corner, v: Float = 40 / 3.6
        func lean(_ s: Double, _ lane: Float = 0) -> Float {
            Cornering.lean(pull: bends.bend(at: s, lane: lane, speed: v, road.way).pull, limit: Cornering.freewheeling) * degrees
        }
        XCTAssertEqual(lean(80), 0, accuracy: 0.01)
        XCTAssertGreaterThan(lean(99), 5, "leaning as it starts")
        XCTAssertLessThan(lean(99), 20)
        XCTAssertEqual(lean(118), 26.7, accuracy: 0.8)
        XCTAssertEqual(lean(155), 0, accuracy: 0.01)
        // On the inside of the bend it's tighter and shorter, on the outside wider and longer: a touch less lean, and more.
        XCTAssertLessThan(lean(118, -2), lean(118, 2))
    }

    func testAStraightRoadIsRiddenUpright() {
        let bends = RoadBends(), straight = Road(pieces: [(1000, 0)])
        // A road that wanders by a metre or so every 60 m.
        func wiggle(_ s: Double) -> SIMD2<Float> { let a = 0.004 * sin(s / 9.5); return SIMD2(-Float(sin(a)), -Float(cos(a))) }
        for s in stride(from: 100.0, to: 300, by: 1.7) {
            let b = bends.bend(at: s, lane: -1, speed: 14, road: 1, straight.way)
            XCTAssertEqual(b, .init(size: 0))
            XCTAssertEqual(bends.line(at: s, road: 1, straight.way).across, 0)
            let w = bends.bend(at: s, lane: -1, speed: 11, road: 2, wiggle)
            XCTAssertLessThan(abs(Cornering.lean(pull: w.pull, size: w.size, limit: 0.6)) * degrees, 0.3, "at \(s)")
            XCTAssertLessThan(abs(bends.line(at: s, road: 2, wiggle).across), 0.06)
        }
    }

    /// Ridden at 30, 60 and 120 frames a second, a rider's lean, bars and pedals go smoothly, and to the same place.
    func testEveryFrameFollowsTheLast() throws {
        for (name, road, speed) in [("corner", Self.corner, 11.0), ("hairpin", Self.hairpin, 9.0), ("fast hairpin", Self.hairpin, 16.0), ("chicane", Self.chicane, 13.0)] {
            var most: [Float] = []
            for hz in [30.0, 60, 120] {
                let r = RiderNode(look: .init(jersey: .red), label: nil), bends = RoadBends()
                var lean: Float = 0, steer: Float = 0, top: Float = 0
                for i in 0...Int(230 / speed * hz) {
                    let s = 20 + speed * Double(i) / hz, d = road.way(s)
                    let b = bends.bend(at: s, lane: 0, speed: Float(speed), most: r.most, road.way)
                    r.ride(position: .zero, forward: SIMD3(d.x, 0, d.y), speed: speed, cadence: nil, dt: 1 / hz, bend: b)
                    XCTAssertLessThan(abs(r.cornerLean - lean) * Float(hz), 2.61, "\(name) at \(hz) Hz, \(s) m: a jerk")
                    XCTAssertLessThan(abs(r.steer - steer) * Float(hz), 0.7, "\(name) at \(hz) Hz, \(s) m: the bars")
                    (lean, steer) = (r.cornerLean, r.steer)
                    top = max(top, abs(lean))
                }
                XCTAssertEqual(r.cornerLean, 0, "\(name): upright again")
                XCTAssertFalse(r.cornering)
                most.append(top * degrees)
            }
            XCTAssertLessThan(most.max()! - most.min()!, 1.5, "\(name): \(most)")
            print("[corners] \(name) at \(speed) m/s: \(most)")
        }
    }

    /// Round a fast bend a bot freewheels with its outside foot down and pedals again after; a rider whose cadence is
    /// known keeps to it, and leans no further than the pedals clear the road.
    func testTheOutsideFootGoesDown() throws {
        for left in [true, false] {
            let road = Road(pieces: [(100, 0), (50, left ? 0.04 : -0.04), (200, 0)])
            for cadence in [nil, 90.0, 0] {
                let r = RiderNode(look: .init(jersey: .red), label: nil), bends = RoadBends()
                try XCTSkipUnless(r.isAuthored)
                let crank = try XCTUnwrap(r.root.childNode(withName: "crank", recursively: true))
                var turned: Float = 0, was = crank.eulerAngles.x, most: Float = 0
                let speed = 13.0
                for i in 0...Int(300 / speed * 60) {
                    let s = 20 + speed * Double(i) / 60, d = road.way(s)
                    r.ride(position: .zero, forward: SIMD3(d.x, 0, d.y), speed: speed, cadence: cadence, dt: 1.0 / 60,
                           bend: bends.bend(at: s, lane: 0, speed: Float(speed), most: r.most, road.way))
                    let step = remainder(crank.eulerAngles.x - was, 2 * .pi)
                    turned += step
                    was = crank.eulerAngles.x
                    most = max(most, abs(r.cornerLean))
                    if cadence == 90 { XCTAssertEqual(step, i == 0 ? step : -3 * .pi / 60, accuracy: 0.001, "your legs are your own") }
                    if cadence != 90, (118..<140).contains(s) {
                        // The left pedal is at the bottom at 0.
                        XCTAssertLessThan(cos(was) * (left ? 1 : -1), -0.99, "\(left ? "left" : "right"), \(s) m: the inside foot's down")
                    }
                }
                if cadence == 90 { XCTAssertLessThanOrEqual(most, Cornering.pedalling) } else { XCTAssertGreaterThan(most * degrees, 30) }
                if cadence == nil { XCTAssertGreaterThan(r.pose.turning, 60, "pedalling again") }
                XCTAssertEqual(r.clear, 0)
            }
        }
    }

    /// As far over as they go, no pedal, shoe, tyre or knee is in the road, in every world's kit at every level of detail:
    /// pedalling all round the stroke at that lean, and freewheeling at the other.
    func testNothingGoesThroughTheRoad() throws {
        for realm in [Realm.home, .mars, .neon] {
            for distance: Float in [5, 30, 120] {
                for left in [true, false] {
                    for cadence in [80.0, 0] {
                        let r = RiderNode(look: .init(jersey: .red), label: nil)
                        try XCTSkipUnless(r.isAuthored)
                        r.dress(for: [.home, .mars, .neon])
                        r.setDressing(.whole(realm))
                        r.setCameraDistance(distance)
                        let bend = Cornering.Bend(curve: left ? 0.06 : -0.06, pull: left ? 3 : -3, next: left ? 3 : -3, exit: left ? 0.5 : -0.5)
                        var least: Float = 9
                        for i in 0..<150 {
                            r.ride(position: .zero, forward: SIMD3(0, 0, -1), speed: 14, cadence: cadence, dt: 1.0 / 60, bend: bend)
                            guard i > 100, i.isMultiple(of: 3) else { continue }
                            for name in ["shoeL", "shoeR", "crank", "frontWheel", "rearWheel", "shinL", "shinR"] {
                                guard let n = r.root.childNode(withName: name, recursively: true), let g = n.geometry?.sources(for: .vertex).first else { continue }
                                let t = n.simdWorldTransform, row = SIMD4(t.columns.0.y, t.columns.1.y, t.columns.2.y, t.columns.3.y)
                                g.data.withUnsafeBytes { raw in
                                    for k in 0..<g.vectorCount {
                                        func at(_ c: Int) -> Float { raw.loadUnaligned(fromByteOffset: g.dataOffset + k * g.dataStride + c * 4, as: Float.self) }
                                        least = min(least, simd_dot(row, SIMD4(at(0), at(1), at(2), 1)))
                                    }
                                }
                            }
                        }
                        XCTAssertEqual(abs(r.cornerLean) * degrees, cadence > 0 ? 25 : 37, accuracy: 0.2)
                        XCTAssertGreaterThan(least, -0.006, "\(realm) at \(distance) m, \(left ? "left" : "right"), cadence \(cadence)")
                    }
                }
            }
        }
    }

    /// Through the tightest hairpin on their lines, a full bunch keeps its room: everyone moves over by the same at the same
    /// place, nobody goes off the road, and the line has no corners in it.
    func testTheBunchFlowsThroughAHairpin() {
        for road in [Self.hairpin, Self.chicane, Self.corner] {
            let bends = RoadBends(), middle = road.middle(to: 320)
            func at(_ s: Double, _ lane: Float, _ gap: Float) -> (p: SIMD2<Double>, across: Float) {
                let l = bends.line(at: s, road.way).across * Cornering.reach(gap: abs(gap)), d = road.way(s)
                let right = SIMD2(Double(-d.y), Double(d.x))
                return (middle[Int((s * 10).rounded())] + right * Double(lane + l), l)
            }
            var swing: (least: Float, most: Float) = (0, 0)
            for i in 0..<220 {
                let you = 60 + Double(i) * 0.7
                // Rows two metres apart, five abreast, from ten metres behind you to thirty ahead.
                for row in -5...15 {
                    let gap = Float(row) * 2, s = you + Double(gap)
                    let here = (-3...3).map { at(s, -0.4 + Float($0) * 0.72, gap) }
                    for (a, b) in zip(here, here.dropFirst()) { XCTAssertEqual(simd_distance(a.p, b.p), 0.72, accuracy: 0.001, "shoulder to shoulder") }
                    for h in here { XCTAssertLessThan(abs(h.across), 0.6) }
                    // The one behind on the same wheel is still behind, not beside.
                    let next = at(s + 2, -0.4, gap + 2)
                    XCTAssertGreaterThan(simd_distance(next.p, here[3].p), 1.75, "a length apart")
                    XCTAssertLessThan(abs(next.across - here[3].across), 0.16, "on the wheel")
                    swing = (min(swing.least, here[3].across), max(swing.most, here[3].across))
                }
            }
            XCTAssertGreaterThan(swing.most - swing.least, 0.25, "out, and in")
            XCTAssertEqual(at(116, -0.4, 0).across, 0, "you hold your lane")
            // As it's said to be going across, it goes; and how fast it turns has no jumps.
            var was: Float?
            for s in stride(from: 40.0, to: 260, by: 0.25) {
                let a = bends.line(at: s - 0.05, road.way), b = bends.line(at: s + 0.05, road.way), here = bends.line(at: s, road.way)
                XCTAssertEqual((b.across - a.across) / 0.1, here.slope, accuracy: 0.004)
                let turn = (b.slope - a.slope) / 0.1
                if let was { XCTAssertLessThan(abs(turn - was), 0.006, "at \(s) m") }
                was = turn
            }
        }
    }

    /// On three real roads, as they're ridden: your tyres stay where they were in the picture without any of this, a lean
    /// comes in and goes out over a natural time, and the riders of a line lean one after another.
    func testTheViewHoldsThroughRealBends() throws {
        for (id, from, to, speed) in [("geant", 16_900.0, 17_110.0, 15.0), ("corniche", 5_715, 5_960, 12), ("london", 10_080, 10_330, 9)] {
            let d = try XCTUnwrap(MapLibrary.all.first { $0.id == id })
            let route = RouteMap.build(base: MapLap.of(d).course, design: d), bends = RoadBends()
            let way: RoadBends.Heading = { s in let f = route.frame(line: -1, s: s).forward; return simd_normalize(SIMD2(f.x, f.z)) }
            func ridden(_ mine: Bool) -> (tyres: [Float], hips: [Float], roll: Float, leans: [Float]) {
                let r = RiderNode(look: .init(jersey: .red), label: nil), tall: Float = 0.374, wide: Float = 0.374 * 2.17
                var rig = RideCameraRig(), roll: Float = 0, most: Float = 0, tyres: [Float] = [], hips: [Float] = [], leans: [Float] = []
                for i in 0..<Int((to - from + 60) / speed * 60) {
                    let s = from - 60 + speed * Double(i) / 60, f = route.frame(line: -1, s: s), lane: Float = -1, dt = 1.0 / 60
                    let l = bends.line(at: s, way), k = mine ? Cornering.reach(gap: 0) : 0
                    let place = f.pos + f.right * (lane + l.across * k)
                    r.ride(position: place, forward: simd_normalize(f.forward + f.right * (l.slope * k)), speed: speed, cadence: 88, dt: dt,
                           bend: mine ? bends.bend(at: s, lane: lane + l.across * k, speed: Float(speed), most: r.most, way) : nil)
                    // The ride's own camera: it's told your lane, and nothing of the line or the lean.
                    let back = route.frame(line: -1, s: s - Double(RideFraming.chase(halfTall: tall).back)), on = route.frame(line: -1, s: s + 7 + 0.35 * speed)
                    let rider = f.pos + f.right * lane
                    if rig.begin(.chase, rider: rider) { roll = 0 }
                    let (eye, look) = rig.chase(rider: rider, behind: back.pos + back.right * lane, ahead: on.pos + on.right * lane,
                                                tangent: f.forward, indoor: 0, bob: 0, halfTall: tall, dt: dt)
                    roll += (rig.lead * 0.46 * sstep(1, 7, Float(speed)) - roll) * Float(1 - exp(-dt * 4))
                    guard s >= from else { continue }
                    let ahead = simd_normalize(look - eye), up = simd_quatf(angle: roll, axis: ahead).act(SIMD3(0, 1, 0))
                    let right = simd_normalize(simd_cross(ahead, up))
                    /// How far across the picture, from its middle (0.5 its edge).
                    func x(_ p: SIMD3<Float>) -> Float { simd_dot(p - eye, right) / simd_dot(p - eye, ahead) / wide / 2 }
                    tyres.append(x(place))
                    hips.append(x(place + f.right * (-0.95 * sin(r.cornerLean)) + SIMD3(0, 0.95 * cos(r.cornerLean), 0)))
                    most = max(most, abs(roll))
                    leans.append(r.cornerLean)
                }
                return (tyres, hips, most, leans)
            }
            let was = ridden(false), now = ridden(true)
            func off(_ v: [Float]) -> Float { v.map(abs).max()! * 100 }
            func quick(_ v: [Float]) -> Float { zip(v, v.dropFirst()).map { abs($1 - $0) }.max()! * 6000 }
            // How long the swing to the most lean takes, and the one away from it, from a tenth to nine tenths of the way: from
            // upright, or from the other side where one bend runs into the next.
            func swing(_ v: [Float]) -> Double {
                let m = v[0]
                var far = v.firstIndex { abs($0) < 0.9 * abs(m) } ?? v.count - 1
                while far + 1 < v.count, (v[far + 1] - v[far]) * m < 0 { far += 1 }
                let a = v.firstIndex { ($0 - m) / (v[far] - m) > 0.1 } ?? 0, b = v.firstIndex { ($0 - m) / (v[far] - m) > 0.9 } ?? 0
                return Double(b - a) / 60
            }
            func times(_ v: [Float]) -> (into: Double, out: Double) {
                let top = v.indices.max { abs(v[$0]) < abs(v[$1]) }!
                return (swing(v[...top].reversed()), swing(Array(v[top...])))
            }
            // The quickest lean anywhere (degrees a second).
            func rush(_ v: [Float]) -> Float { zip(v, v.dropFirst()).map { abs($1 - $0) }.max()! * 60 * degrees }
            let t = times(now.leans), old = times(was.leans)
            print(String(format: "[view] %@ %.0f m/s: tyres off the middle %.2f%% was %.2f%%; hips %.2f%% was %.2f%%; tyres' quickest %.2f%%/s was %.2f; hips' quickest %.1f%%/s was %.1f; roll %.2f was %.2f degrees; lean %.1f was %.1f; in %.2f s was %.2f, out %.2f s was %.2f; quickest %.0f was %.0f degrees/s",
                         id, speed, off(now.tyres), off(was.tyres), off(now.hips), off(was.hips), quick(now.tyres), quick(was.tyres), quick(now.hips), quick(was.hips),
                         now.roll * degrees, was.roll * degrees, (now.leans.map(abs).max() ?? 0) * degrees, (was.leans.map(abs).max() ?? 0) * degrees, t.into, old.into, t.out, old.out, rush(now.leans), rush(was.leans)))
            XCTAssertEqual(now.roll, was.roll, "the camera doesn't know")
            XCTAssertLessThanOrEqual(off(now.tyres), off(was.tyres) + 0.05, "your place in the picture")
            XCTAssertGreaterThan(t.into, 0.45, "no snap in"); XCTAssertGreaterThan(t.out, 0.45, "or out"); XCTAssertLessThan(rush(now.leans), 75)
            // A line of riders, five metres apart: each is furthest over as they come to the same place, so later the further back.
            let peaks = (0..<5).map { row -> Double in
                let r = RiderNode(look: .init(jersey: .red), label: nil)
                var best = (lean: Float(0), at: 0.0)
                for i in 0..<Int((to - from + 60) / speed * 60) {
                    let time = Double(i) / 60, s = from - 60 + speed * time - Double(row) * 5
                    r.ride(position: .zero, forward: SIMD3(0, 0, -1), speed: speed, cadence: nil, dt: 1.0 / 60, bend: bends.bend(at: s, lane: -1, speed: Float(speed), most: r.most, way))
                    if abs(r.cornerLean) > best.lean { best = (abs(r.cornerLean), time) }
                }
                return best.at
            }
            print("[view] \(id) furthest over, row by row: \(peaks.map { String(format: "%.2f", $0) })")
            for (a, b) in zip(peaks, peaks.dropFirst()) { XCTAssertEqual(b - a, 5 / speed, accuracy: 0.35 * 5 / speed, "one after another") }
        }
    }

    /// Wide in, close at the middle, wide out.
    func testTheLineIsARidersLine() {
        let bends = RoadBends(), road = Self.corner   // a left-hander: the inside is to the left
        XCTAssertGreaterThan(bends.line(at: 88, road.way).across, 0.15, "wide in")
        XCTAssertLessThan(bends.line(at: 119.6, road.way).across, -0.3, "close at the middle")
        XCTAssertGreaterThan(bends.line(at: 152, road.way).across, 0.15, "wide out")
    }

    /// The shader turns the bars about the same axis as the front wheel.
    func testTheShaderSteersWithTheWheel() {
        for v in [Cornering.pivot, Cornering.axis, Cornering.ahead] { XCTAssertTrue(RiderPose.shader.contains("float3(\(v.x), \(v.y), \(v.z))")) }
        XCTAssertEqual(Cornering.pivot, SIMD3(0, 0.75, -0.445))
        XCTAssertLessThan(simd_distance(Cornering.axis, SIMD3(0, 0.97513, 0.22162)), 0.0001)
        XCTAssertLessThan(simd_distance(Cornering.ahead, SIMD3(0, 0.22162, -0.97513)), 0.0001)
    }

    // MARK: How hard the roads are taken (`TEST_RUNNER_BIKAR_CORNER_SPEEDS=<file>`)

    /// Every built-in route's bends at a typical bot's and a strong rider's power: where they're taken harder than a rider could.
    func testMeasureCornerSpeeds() throws {
        guard let path = ProcessInfo.processInfo.environment["BIKAR_CORNER_SPEEDS"] else { throw XCTSkip("no file") }
        let began = Date()
        var out = "route,rider,km,bends,over04,over06,over08,worst_g,worst_m,worst_kmh,worst_radius,worst_grade,fast,seconds06,seconds04,lap\n", list = ""
        for d in MapLibrary.all {
            let lap = MapLap.of(d), route = RouteMap.build(base: lap.course, design: d), bends = RoadBends()
            let way: RoadBends.Heading = { s in let f = route.frame(line: -1, s: s).forward; return simd_normalize(SIMD2(f.x, f.z)) }
            // Every five metres: the road's curve over six metres either side, and its slope. Everything below is a pass or
            // two over these, so it ends however slowly anyone climbs.
            let step = 5.0, n5 = Int(lap.length / step)
            XCTAssertLessThan(n5, 40_000)
            XCTAssertLessThan(Date().timeIntervalSince(began), 60, "too slow: stopping")
            guard Date().timeIntervalSince(began) < 60 else { return }
            let curves = (0..<n5).map { bends.curve(at: Double($0) * step, over: 6, way) }
            let grades = (0..<n5).map { lap.grade(line: -1, s: Double($0) * step) }
            for (name, power, mass, drag) in [("bot 2.2 W/kg", 187.0, 84.0, 0.8), ("strong 3.6 W/kg", 300, 84, 0.8)] {
                /// Their speed five metres on: one step of the ride's own physics, never under walking pace.
                func on(_ v: Double, _ i: Int) -> Double { max(Physics.step(v: v, power: power, grade: grades[i], mass: mass, dt: step / max(v, 1.5), drag: drag), 1.5) }
                /// A lap, no faster anywhere than `top`: the second time round, so they come to the line at speed.
                func ride(_ top: [Double]) -> [Double] {
                    var v = 8.0, out = [Double](repeating: 0, count: n5)
                    for _ in 0..<2 { for i in 0..<n5 { v = min(v, top[i]); out[i] = v; v = on(v, i) } }
                    return out
                }
                let speeds = ride([Double](repeating: Physics.maxSpeed, count: n5))
                // The seconds a lap would take longer with bends taken at no more than `g`, braking for them at 0.35 g.
                func time(_ g: Double) -> (lap: Double, more: Double) {
                    var top = curves.map { min(sqrt(g * 9.81 / max(Double(abs($0)), 1e-5)), Physics.maxSpeed) }
                    for _ in 0..<2 { for i in top.indices.reversed() { let n = top[(i + 1) % n5]; top[i] = min(top[i], sqrt(n * n + 2 * 0.35 * 9.81 * step)) } }
                    let a = speeds.reduce(0) { $0 + step / $1 }
                    return (a, ride(top).reduce(0) { $0 + step / $1 } - a)
                }
                // Bends: stretches that would lean a rider 0.1 g or more, one way.
                var n = 0, over = [0, 0, 0], worst = (g: 0.0, i: 0), k = 0
                while k < curves.count {   // (k goes up every time round)
                    let sign: Float = curves[k] < 0 ? -1 : 1
                    func g(_ i: Int) -> Double { Double(curves[i] * sign) * speeds[i] * speeds[i] / 9.81 }
                    guard abs(curves[k]) > 1 / 200, g(k) > 0.1 else { k += 1; continue }
                    var best = (g(k), k)
                    k += 1
                    while k < curves.count, curves[k] * sign > 1 / 250 { if g(k) > best.0 { best = (g(k), k) }; k += 1 }
                    n += 1
                    for (j, limit) in [0.4, 0.6, 0.8].enumerated() where best.0 > limit { over[j] += 1 }
                    if best.0 > worst.g { worst = best }
                    if best.0 > 1 { list += "\(d.id),\(name),\(best.1 * 5),\(String(format: "%.2f", best.0)),\(Int(speeds[best.1] * 3.6)),\(Int(1 / abs(curves[best.1]))),\(String(format: "%.1f", lap.grade(line: -1, s: Double(best.1) * step)))\n" }
                }
                let i = worst.i, dry = time(0.6), wet = time(0.4)
                out += "\(d.id),\(name),\(String(format: "%.1f", lap.length / 1000)),\(n),\(over[0]),\(over[1]),\(over[2]),\(String(format: "%.2f", worst.g)),\(i * 5),\(Int(speeds[i] * 3.6)),\(Int(1 / max(abs(curves[i]), 1e-4))),\(String(format: "%.1f", lap.grade(line: -1, s: Double(i) * step))),\(Int((speeds.max() ?? 0) * 3.6)),\(Int(dry.more)),\(Int(wet.more)),\(Int(dry.lap))\n"
            }
        }
        try (out + "\nroute,rider,m,g,kmh,radius,grade\n" + list).write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: Pictures (`TEST_RUNNER_BIKAR_CORNER_STRIP=<folder>`)

    /// Riders round a bend on a plain road, from behind, the side and in front: every world's, and a map's in armour.
    func testDrawCorners() throws {
        guard let path = ProcessInfo.processInfo.environment["BIKAR_CORNER_STRIP"] else { throw XCTSkip("no folder") }
        let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false)
        for realm in [Realm.home, .mars, .neon] {
            for (view, eye) in [("behind", SIMD3<Float>(0, 1.5, 5)), ("side", SIMD3(5, 1.2, 0.5)), ("front", SIMD3(0.8, 1.4, -5))] {
                let r = RiderNode(look: .init(jersey: .systemRed, helmet: .white), label: nil), scene = SCNScene()
                r.dress(for: [.home, .mars, .neon])
                r.setDressing(.whole(realm))
                r.setCameraDistance(5)
                let lights = RiderLights(a, cycling: false, shadows: nil)
                r.setSun(simd_normalize(SIMD3(0.4, 0.9, 0.3)), night: 0)
                scene.background.contents = UIColor(white: 0.6, alpha: 1)
                scene.rootNode.addChildNode(r.root)
                scene.rootNode.addChildNode(lights.sun)
                let ambient = SCNNode(), ground = SCNNode(geometry: SCNPlane(width: 40, height: 40)), camera = SCNNode()
                ambient.light = SCNLight(); ambient.light?.type = .ambient; ambient.light?.intensity = 500
                ground.geometry?.firstMaterial?.lightingModel = .constant
                ground.geometry?.firstMaterial?.diffuse.contents = UIColor(white: 0.45, alpha: 1)
                ground.eulerAngles.x = -.pi / 2
                camera.camera = SCNCamera(); camera.camera?.fieldOfView = 26; camera.simdPosition = eye
                camera.simdLook(at: SIMD3(0, 0.85, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
                for n in [ambient, ground, camera] { scene.rootNode.addChildNode(n) }
                let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                renderer.scene = scene
                renderer.pointOfView = camera
                let size = CGSize(width: 330, height: 400), rows: [(Road, Double, Double?)] = [(Self.corner, 11.1, nil), (Self.hairpin, 14, nil), (Self.corner, 11.1, 90)]
                let picture = UIGraphicsImageRenderer(size: CGSize(width: size.width * 8, height: size.height * 3), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { _ in
                    for (row, (road, speed, cadence)) in rows.enumerated() {
                        let bends = RoadBends(), from = 90.0, every = (road.pieces[1].length + 24) / 7
                        var s = 20.0, shot = 0
                        while shot < 8 {
                            r.ride(position: .zero, forward: SIMD3(0, 0, -1), speed: speed, cadence: cadence, dt: 1.0 / 60, bend: bends.bend(at: s, lane: 0, speed: Float(speed), most: r.most, road.way))
                            s += speed / 60
                            if s >= from + every * Double(shot) {
                                renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).draw(at: CGPoint(x: size.width * CGFloat(shot), y: size.height * CGFloat(row)))
                                shot += 1
                            }
                        }
                    }
                }
                try XCTUnwrap(picture.jpegData(compressionQuality: 0.9)).write(to: URL(fileURLWithPath: path).appendingPathComponent("corner-\(realm)-\(view).jpg"))
            }
        }
    }
}
