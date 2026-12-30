import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// The picture as a ride starts and rolls along: the camera stays behind the rider on every map, and moves evenly.
struct RideStartTests {
    private static func degrees(_ v: SIMD3<Float>) -> Float { atan2(v.x, -v.z) * 180 / .pi }
    private static func turn(_ a: Float, _ b: Float) -> Float { (a - b).remainder(dividingBy: 360) }

    @Test func theCameraStaysBehindYouOffTheLine() {
        for d in MapLibrary.all {
            let lap = MapLap.of(d), route = RouteMap.build(base: lap.course, design: d)
            var rig = RideCameraRig(), s = 0.0, v = 0.0, ridden: Float = 0, last: Float?, most: Float = 0, fastest: Float = 0, from: Float = 0, far: Float = 0
            let lane: Float = -1, dt = 1.0 / 60
            for i in 0..<(60 * 11) {
                // A second stood on the line, then away.
                if i > 60 { v = min(9, v + 1.6 * dt); ridden += Float(dt) }
                s += v * dt
                func at(_ m: Double) -> SIMD3<Float> { let f = route.frame(s + m, in: lap.course); return f.pos + f.right * lane }
                let here = route.frame(s, in: lap.course), back = Double(RideFraming.chase(halfTall: 0.445).back)
                _ = rig.begin(.chase, rider: at(0))
                let still = 1 - sstep(RideCameraRig.stillFor.lowerBound, RideCameraRig.stillFor.upperBound, ridden)
                let (eye, aim) = rig.chase(rider: at(0), behind: at(-back), ahead: at(7 + 0.35 * v), tangent: here.forward,
                                           indoor: 0, held: still, halfTall: 0.445, dt: dt)
                let view = Self.degrees(aim - eye), road = Self.degrees(at(0) - at(-back))
                if last == nil { from = view }
                most = max(most, abs(Self.turn(view, road)))
                if let last { fastest = max(fastest, abs(Self.turn(view, last)) * 60) }
                if ridden < 3 { far = max(far, abs(Self.turn(view, from))) }
                last = view
            }
            print(String(format: "START %@: off the road's way %.1f°, fastest %.0f°/s, in the first 3 s %.1f°", d.id, most, fastest, far))
            #expect(most < 9, "\(d.id): the view is \(most)° off the road behind you")
            #expect(fastest < 40, "\(d.id): the view turns at \(fastest)° a second")
        }
    }

    @Test func theRoadGoesOnBehindTheStartLine() throws {
        for d in MapLibrary.all {
            let lap = MapLap.of(d), route = RouteMap.build(base: lap.course, design: d)
            for m in stride(from: -12.0, through: 4, by: 1) {
                let a = route.frame(m, in: lap.course), b = route.frame(m + 0.5, in: lap.course)
                #expect(abs(simd_distance(a.pos, b.pos) - 0.5) < 0.2, "\(d.id): \(m) m")
                #expect(simd_dot(a.right, b.right) > 0.97, "\(d.id): the road turns round at \(m) m")
            }
        }
    }

    @Test func theCameraDriftsBackGentlyAndSettles() {
        var rig = RideCameraRig(), most: Float = 0, least: Float = 0, jump: Float = 0, last: Float = 0
        // Steady, a hard sprint, steady again, then braking to a stop.
        func ride(from: Double, to: Double, over: Double, then: Double) {
            for i in 0..<Int((over + then) * 60) {
                last = { let d = rig.drift(speed: from + (to - from) * min(1, Double(i) / (over * 60)), on: true, dt: 1.0 / 60); jump = max(jump, abs(d - last)); return d }()
                most = max(most, last); least = min(least, last)
            }
        }
        ride(from: 8, to: 8, over: 1, then: 2)
        #expect(last == 0, "steady, it stays put")
        ride(from: 8, to: 15, over: 5, then: 0)
        #expect(last > 0.1 && last < 0.4)
        ride(from: 15, to: 15, over: 1, then: 14)
        #expect(abs(last) < 0.01 && least >= 0, "it settles without bouncing")
        ride(from: 15, to: 0, over: 4, then: 0)
        #expect(last < -0.1 && least >= -0.3)
        #expect(most <= 0.45 && jump < 0.02, "never a jolt: \(jump) m in a frame")

        var off = RideCameraRig()
        #expect((0..<300).allSatisfy { off.drift(speed: Double($0) / 20, on: false, dt: 1.0 / 60) == 0 }, "off, it never moves")
    }

    @Test func theCameraSettingIsKept() throws {
        var s = AppSettings()
        #expect(s.cameraDrift, "on unless you turn it off")
        s.cameraDrift = false
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)).cameraDrift == false)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).cameraDrift, "settings saved before it had one")
    }

    @Test(arguments: [60, 120])
    func aRiderMovesOnEvenlyWhenFramesWaver(rate: Int) {
        let step = 1 / Double(rate)
        var clock = FrameClock(), steps: [Double] = []
        for i in 0..<(rate * 20) {
            // Drawn up to a sixth of a step early or late, on a screen a thousandth slower than it says.
            let time = 100 + Double(i) * step * 1.001 + sin(Double(i) * 2.4) * step / 6
            let dt = clock.tick(time, step: step)
            if i > rate { steps.append(dt) }
            #expect(abs(clock.now - time) < step * 0.4)
        }
        #expect(steps.max()! - steps.min()! < step * 0.02)
    }

    @Test func aMissedFrameIsMadeUpAndAPauseIsNotRaced() {
        var clock = FrameClock()
        for i in 0..<120 { _ = clock.tick(50 + Double(i) / 60, step: 1.0 / 60) }
        let missed = clock.tick(50 + 121.0 / 60, step: 1.0 / 60)
        #expect(abs(missed - 2.0 / 60) < 1e-4)
        let paused = clock.tick(90, step: 1.0 / 60)
        #expect(paused == 0.1 && clock.now == 90)
        #expect(clock.tick(90, step: 1.0 / 60) >= 0)
    }
}
