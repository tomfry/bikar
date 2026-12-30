import Foundation
import simd

/// The arithmetic behind Street View, kept apart from the views so it can be tested: the map's metres and the 3D
/// world's, the cameras' directions, flying and orbiting, and finding what a click points at.
///
/// The world's axes: x east, y up, z south (so north is −z). The map's metres: x east, y south. A heading is radians
/// clockwise from north; a pitch radians above the horizon.
enum StreetGeometry {
    // MARK: Directions

    /// The direction a camera with this heading and pitch looks.
    static func direction(heading: Float, pitch: Float) -> SIMD3<Float> {
        let c = cos(pitch)
        return SIMD3(sin(heading) * c, sin(pitch), -cos(heading) * c)
    }

    /// The heading of a direction on the ground (world x, z).
    static func heading(of d: SIMD2<Float>) -> Float { atan2(d.x, -d.y) }

    /// Radians clockwise from north as degrees, 0 up to 360.
    static func degrees(_ heading: Float) -> Double {
        let d = Double(heading) * 180 / .pi
        let r = d.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// A placement's turn as props.json writes it (degrees clockwise, 0 facing north) from the world's turn about y
    /// (`simd_float4x4.place`'s yaw), and back.
    static func propsYaw(fromWorld yaw: Float) -> Double { degrees(-yaw) }
    static func worldYaw(fromProps degrees: Double) -> Float { -Float(degrees * .pi / 180) }

    // MARK: Flying

    /// Keys held while flying.
    struct Keys: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let forward = Keys(rawValue: 1)
        static let back = Keys(rawValue: 2)
        static let left = Keys(rawValue: 4)
        static let right = Keys(rawValue: 8)
        static let up = Keys(rawValue: 16)
        static let down = Keys(rawValue: 32)
        static let fast = Keys(rawValue: 64)
        static let turnLeft = Keys(rawValue: 128)
        static let turnRight = Keys(rawValue: 256)

        var moving: Bool { !intersection([.forward, .back, .left, .right, .up, .down, .turnLeft, .turnRight]).isEmpty }
    }

    /// A flying camera: where it is and which way it looks.
    struct Fly: Equatable, Sendable {
        var eye: SIMD3<Float>
        var heading: Float
        var pitch: Float

        /// Metres a second flying, and with Shift held.
        static let speed: Float = 18
        static let fastSpeed: Float = 90

        var forward: SIMD3<Float> { StreetGeometry.direction(heading: heading, pitch: pitch) }

        /// Moves for `dt` seconds with `keys` held: W and S along the view, A and D across it, Q and E down and up,
        /// faster with Shift. `ground` keeps it at least a metre and a half above the ground.
        mutating func step(_ keys: Keys, dt: Float, ground: (Float, Float) -> Float) {
            let v = keys.contains(.fast) ? Self.fastSpeed : Self.speed
            let f = forward
            let right = SIMD3<Float>(cos(heading), 0, sin(heading))
            var move = SIMD3<Float>.zero
            if keys.contains(.forward) { move += f }
            if keys.contains(.back) { move -= f }
            if keys.contains(.right) { move += right }
            if keys.contains(.left) { move -= right }
            if keys.contains(.up) { move.y += 1 }
            if keys.contains(.down) { move.y -= 1 }
            if keys.contains(.turnLeft) { heading -= 1.4 * dt }
            if keys.contains(.turnRight) { heading += 1.4 * dt }
            if simd_length(move) > 1e-4 { eye += simd_normalize(move) * v * dt }
            clamp(ground: ground)
        }

        /// Moves along the view by `metres` (the scroll wheel).
        mutating func dolly(_ metres: Float, ground: (Float, Float) -> Float) {
            eye += forward * metres
            clamp(ground: ground)
        }

        /// Turns the view by a drag of the pointer (radians across and up).
        mutating func look(dx: Float, dy: Float) {
            heading += dx
            pitch = min(max(pitch + dy, -1.45), 1.45)
        }

        mutating func clamp(ground: (Float, Float) -> Float) {
            eye.y = max(eye.y, ground(eye.x, eye.z) + 1.5)
        }

        /// Standing `back` metres from `point` and `up` above it, looking at it from the way `heading` faces.
        static func looking(at point: SIMD3<Float>, heading: Float, back: Float = 60, up: Float = 25) -> Fly {
            let flat = SIMD3<Float>(sin(heading), 0, -cos(heading))
            let eye = point - flat * back + SIMD3(0, up, 0)
            let d = point - eye
            return Fly(eye: eye, heading: heading, pitch: atan2(d.y, simd_length(SIMD2(d.x, d.z))))
        }
    }

    // MARK: Orbiting

    /// A camera going round a point: an overview.
    struct Orbit: Equatable, Sendable {
        var target: SIMD3<Float>
        var distance: Float
        var heading: Float
        /// Above the horizon, looking down at the target.
        var pitch: Float

        static let distances: ClosedRange<Float> = 8...3000

        var eye: SIMD3<Float> { target - StreetGeometry.direction(heading: heading, pitch: -pitch) * distance }

        mutating func turn(dx: Float, dy: Float) {
            heading += dx
            pitch = min(max(pitch + dy, 0.05), 1.5)
        }

        mutating func zoom(_ factor: Float) {
            distance = min(max(distance * factor, Self.distances.lowerBound), Self.distances.upperBound)
        }

        /// Moves the point it goes round across the ground, as the keys say (faster the further out it is).
        mutating func pan(_ keys: Keys, dt: Float, ground: (Float, Float) -> Float) {
            let fwd = SIMD3<Float>(sin(heading), 0, -cos(heading))
            let right = SIMD3<Float>(cos(heading), 0, sin(heading))
            var move = SIMD3<Float>.zero
            if keys.contains(.forward) { move += fwd }
            if keys.contains(.back) { move -= fwd }
            if keys.contains(.right) { move += right }
            if keys.contains(.left) { move -= right }
            if keys.contains(.up) { zoom(1 - 1.2 * dt) }
            if keys.contains(.down) { zoom(1 + 1.2 * dt) }
            if keys.contains(.turnLeft) { heading -= 1.2 * dt }
            if keys.contains(.turnRight) { heading += 1.2 * dt }
            if simd_length(move) > 1e-4 {
                let v = max(distance, 30) * (keys.contains(.fast) ? 2.4 : 0.8)
                target += simd_normalize(move) * v * dt
                target.y = ground(target.x, target.z)
            }
        }

        /// The eye kept above the ground.
        func eye(ground: (Float, Float) -> Float) -> SIMD3<Float> {
            var e = eye
            e.y = max(e.y, ground(e.x, e.z) + 2)
            return e
        }
    }

    // MARK: What a click points at

    /// Where a ray (origin, unit direction) first enters a box (`lo`…`hi`), as a distance along it; nil if it misses.
    static func rayBox(origin o: SIMD3<Float>, direction d: SIMD3<Float>, lo: SIMD3<Float>, hi: SIMD3<Float>) -> Float? {
        rayBoxSpan(origin: o, direction: d, lo: lo, hi: hi)?.enter
    }

    /// Where a ray enters a box and leaves it again (distances along it); nil if it misses.
    static func rayBoxSpan(origin o: SIMD3<Float>, direction d: SIMD3<Float>, lo: SIMD3<Float>, hi: SIMD3<Float>) -> (enter: Float, exit: Float)? {
        var t0: Float = 0, t1 = Float.greatestFiniteMagnitude
        for i in 0..<3 {
            if abs(d[i]) < 1e-8 {
                if o[i] < lo[i] || o[i] > hi[i] { return nil }
                continue
            }
            var a = (lo[i] - o[i]) / d[i], b = (hi[i] - o[i]) / d[i]
            if a > b { swap(&a, &b) }
            t0 = max(t0, a)
            t1 = min(t1, b)
            if t0 > t1 { return nil }
        }
        return (t0, t1)
    }

    /// Where a ray first meets the ground (`ground` gives its height at x, z), within `reach` metres: stepping along it,
    /// then narrowing down on the crossing. Nil if it never comes down to the ground in reach.
    static func rayGround(origin o: SIMD3<Float>, direction d: SIMD3<Float>, reach: Float = 4000,
                          ground: (Float, Float) -> Float) -> SIMD3<Float>? {
        func above(_ t: Float) -> Float { let p = o + d * t; return p.y - ground(p.x, p.z) }
        guard above(0) > -50 else { return nil }
        var t: Float = 0
        if above(0) <= 0 { return o }
        while t < reach {
            // Small steps near the camera, longer further out.
            let next = t + max(0.5, t * 0.01)
            if above(next) <= 0 {
                var a = t, b = next
                for _ in 0..<24 {
                    let m = (a + b) / 2
                    if above(m) > 0 { a = m } else { b = m }
                }
                return o + d * b
            }
            t = next
        }
        return nil
    }

    /// A box (in a model's own frame) turned into the world by `t`: the box round its eight corners.
    static func worldBox(lo: SIMD3<Float>, hi: SIMD3<Float>, _ t: simd_float4x4) -> (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var a = SIMD3<Float>(repeating: .greatestFiniteMagnitude), b = -a
        for c in corners(lo: lo, hi: hi) {
            let w = t * SIMD4(c, 1)
            a = simd_min(a, SIMD3(w.x, w.y, w.z))
            b = simd_max(b, SIMD3(w.x, w.y, w.z))
        }
        return (a, b)
    }

    static func corners(lo: SIMD3<Float>, hi: SIMD3<Float>) -> [SIMD3<Float>] {
        [SIMD3(lo.x, lo.y, lo.z), SIMD3(hi.x, lo.y, lo.z), SIMD3(hi.x, lo.y, hi.z), SIMD3(lo.x, lo.y, hi.z),
         SIMD3(lo.x, hi.y, lo.z), SIMD3(hi.x, hi.y, lo.z), SIMD3(hi.x, hi.y, hi.z), SIMD3(lo.x, hi.y, hi.z)]
    }

    // MARK: Along a road

    /// The distance along a road (sampled every `step` metres by `position`) nearest a point on the ground, searched
    /// coarsely then finely.
    static func nearest(_ p: SIMD2<Float>, length: Double, step: Double = 8, position: (Double) -> SIMD2<Float>) -> Double {
        guard length > 0 else { return 0 }
        var best = 0.0, bestD = Float.greatestFiniteMagnitude
        var s = 0.0
        while s <= length {
            let d = simd_distance_squared(position(s), p)
            if d < bestD { bestD = d; best = s }
            s += step
        }
        var lo = max(best - step, 0), hi = min(best + step, length)
        for _ in 0..<20 {
            let a = lo + (hi - lo) / 3, b = hi - (hi - lo) / 3
            if simd_distance_squared(position(a), p) < simd_distance_squared(position(b), p) { hi = b } else { lo = a }
        }
        return (lo + hi) / 2
    }

    /// A distance round a lap of `length`, wrapped into 0 up to it.
    static func wrap(_ s: Double, _ length: Double) -> Double {
        guard length > 0 else { return 0 }
        let r = s.truncatingRemainder(dividingBy: length)
        return r < 0 ? r + length : r
    }
}

/// The map's metres and the 3D world's ground (x, z), for one route's world: the world is the route's unit box
/// (`dataLo`, `dataSize`) times `scale`, less `centre` (`RouteMap.world`).
struct StreetMapFrame: Equatable, Sendable {
    var dataLo: SIMD2<Double>
    var dataSize: Double
    var scale: Double
    var centre: SIMD2<Double>

    func world(_ metres: SIMD2<Double>) -> SIMD2<Float> {
        let unit = (metres - dataLo) / max(dataSize, 1e-9)
        let p = unit * scale - centre
        return SIMD2(Float(p.x), Float(p.y))
    }

    func metres(_ world: SIMD2<Float>) -> SIMD2<Double> {
        let unit = (SIMD2<Double>(Double(world.x), Double(world.y)) + centre) / max(scale, 1e-9)
        return unit * dataSize + dataLo
    }

    /// World metres per map metre (1 on a true-scale map).
    var worldPerMetre: Double { scale / max(dataSize, 1e-9) }
}
