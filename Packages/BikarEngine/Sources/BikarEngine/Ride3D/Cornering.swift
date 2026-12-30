import Foundation
import simd
import BikarCore
import BikarWorld

/// How a rider goes round a bend, for looks alone: how far they lean, how far the bars turn, and where they look. Worked
/// out from the road's own curve ahead, so a lean starts just before the bend rather than after it, and the riders of a
/// bunch lean one after another as each comes to it. How fast anyone goes, and where the race has them, don't change.
enum Cornering {
    /// Between the wheels (metres), as the model has them.
    static let wheelbase: Float = 1.02
    /// The most a rider leans with the pedals turning (any further and the inside one would strike the road), and
    /// freewheeling with it held up (radians).
    static let pedalling: Float = 25 * .pi / 180, freewheeling: Float = 37 * .pi / 180
    /// How far over the riders nobody's told how to pedal stop, and where they start again; down a fast hill, sooner.
    static let stop: Float = 20 * .pi / 180, start: Float = 11 * .pi / 180, stopDownhill: Float = 14 * .pi / 180
    /// The steering's axis: a point on it (in the bike's frame), the way up it, and the way ahead of it.
    static let pivot = SIMD3<Float>(0, 0.75, -0.445)
    static let axis = simd_normalize(SIMD3<Float>(0, 0.11, 0.025))
    static let ahead = simd_normalize(SIMD3<Float>(0, 0.025, -0.11))

    /// The bend where a rider is. Left is positive throughout.
    struct Bend: Sendable, Equatable {
        /// The road's curve under them (1 over its radius, a metre).
        var curve: Float = 0
        /// How hard they're turning, against gravity: what the lean is for, a moment ahead of the wheels; and in the next moment.
        var pull: Float = 0, next: Float = 0
        /// How hard the road turns thereabouts, whichever way: from one bend straight into the next it doesn't fall to nothing.
        var size: Float?
        /// How far round the road goes in the next few metres (radians): where they look.
        var exit: Float = 0
    }

    /// The angle that balances a turn of `pull` g, no more than `limit`, coming up to it gently. A road's small wiggles
    /// are ridden upright (`size`: how hard it turns thereabouts, or as hard as this).
    static func lean(pull: Float, size: Float? = nil, limit: Float) -> Float {
        let g = abs(pull), x = min(max(((size ?? g) - 0.015) / 0.05, 0), 1)
        let angle = atan(g * x * x * (3 - 2 * x)), knee = limit * 0.82
        let held = angle <= knee ? angle : knee + (limit - knee) * (1 - exp(-(angle - knee) / (limit - knee)))
        return pull < 0 ? -held : held
    }

    /// The bars' turn (radians) round a bend: what the wheelbase and the road's curve ask for, less for the lean, and a touch
    /// the other way as the bike goes over (`rate`, radians a second).
    static func steer(curve: Float, lean: Float, rate: Float, speed: Float) -> Float {
        let fast = min(max((speed - 3) / 5, 0), 1)
        return (atan(wheelbase * curve) * cos(lean) - (rate * 0.035).clamped(-0.026, 0.026) * fast).clamped(-0.25, 0.25)
    }

    /// How far the shoulders go over the bike (metres, + right): the body a little more upright than the bike in a slow
    /// corner, with it at speed.
    static func shoulders(lean: Float, speed: Float) -> Float {
        let x = min(max((speed - 5) / 7, 0), 1)
        return lean * (0.10 - 0.115 * x * x * (3 - 2 * x))
    }

    /// The head's roll against the lean: most of the way to level.
    static let level: Float = -0.62
    /// How far the inside knee opens at the most (radians, about the line from hip to ankle).
    static let knee: Float = 0.34

    /// The rider's line within their own share of the road, −1 (outside) to 1 (inside), from how the road curves close by
    /// and further round: out before a bend, in at its middle, and out again after.
    static func line(near: Float, wide: Float) -> Float { tanh((near - wide) * 60) }
    /// How far that takes them (metres). Not you, nor anyone beside you: the picture is centred on you, and any line of
    /// your own is a slide across it. More and more of it up the road and back down it.
    static func reach(gap: Float) -> Float { 0.36 * sstep(2, 20, gap) }
}

/// The curve of the roads being ridden, worked out as they're come to and kept: a few numbers for every three metres.
/// Render thread.
final class RoadBends {
    typealias Heading = (Double) -> SIMD2<Float>
    static let step = 3.0
    /// How far either side a rider's line looks (metres), close by and wide.
    private static let near: Float = 20, wide: Float = 55
    private static let size = 8192
    private var keys = [Int](repeating: .min, count: size), curves = [Float](repeating: 0, count: size)
    private var softKeys = [Int](repeating: .min, count: size), softs = [Float](repeating: 0, count: size)
    private var lineKeys = [Int](repeating: .min, count: size), lines = [Float](repeating: 0, count: size)

    /// The roads have changed (another way taken at a fork).
    func forget() {
        for i in 0..<Self.size { keys[i] = .min; softKeys[i] = .min; lineKeys[i] = .min }
    }

    private static func slot(_ knot: Int, _ road: Int) -> (at: Int, key: Int) {
        ((knot &+ road &* 977) & (size - 1), (road &+ 2) << 40 | (knot &+ (1 << 24)))
    }

    /// The road's curve at a knot (+ left).
    private func curve(_ k: Int, _ road: Int, _ heading: Heading) -> Float {
        let s = Self.slot(k, road)
        if keys[s.at] == s.key { return curves[s.at] }
        let a = heading((Double(k) - 0.5) * Self.step), b = heading((Double(k) + 0.5) * Self.step)
        // (x east, y south: a turn to the left takes −z towards −x.)
        let c = atan2(a.y * b.x - a.x * b.y, simd_dot(a, b)) / Float(Self.step)
        // (Two roads that meet at an angle aren't a bend.)
        let kept = c.clamped(-0.16, 0.16)
        keys[s.at] = s.key
        curves[s.at] = kept
        return kept
    }

    /// The road's curve about `s`, over `reach` metres either side: most of it from the middle, so it comes and goes
    /// smoothly however sharply the road's pieces join.
    func curve(at s: Double, over reach: Float, road: Int = -1, _ heading: Heading) -> Float {
        let x = s / Self.step, w = Double(reach) / Self.step
        var sum: Float = 0, all: Float = 0
        for k in Int((x - w).rounded(.up))...Int((x + w).rounded(.down)) {
            let c = cos(Float((Double(k) - x) / w) * .pi / 2), weight = c * c
            sum += curve(k, road, heading) * weight
            all += weight
        }
        return all > 0 ? sum / all : 0
    }

    /// The bend for a rider `lane` metres right of the road's middle. `most`: the hardest turn they'd lean for (g).
    /// `early`: how much sooner than most they lean (seconds).
    func bend(at s: Double, lane: Float, speed: Float, most: Float = 0.8, early: Float = 0, road: Int = -1, _ heading: Heading) -> Cornering.Bend {
        guard speed > 0.5 else { return .init() }
        let lead = 0.16 + early
        // (On the inside of a bend they go round a tighter one, slower by as much as it's shorter.)
        func own(_ c: Float) -> Float { c / max(1 + c * lane, 0.4) }
        // The turn over a second either side, each part of it no more than they lean for: a lean comes in, and
        // goes, over half a second or more, however hard and sudden the bend.
        func pull(_ after: Float) -> (turn: Float, size: Float) {
            let x = (s + Double(after * speed)) / Self.step, w = Double(max(5, speed)) / Self.step
            var sum: Float = 0, size: Float = 0, all: Float = 0
            for k in Int((x - w).rounded(.up))...Int((x + w).rounded(.down)) {
                let c = soft(k, road, heading), a = cos(Float((Double(k) - x) / w) * .pi / 2), weight = a * a
                let g = (speed * speed * c * max(1 + c * lane, 0.4) / 9.81).clamped(-most, most) * weight
                sum += g
                size += abs(g)
                all += weight
            }
            return all > 0 ? (sum / all, size / all) : (0, 0)
        }
        let look = min(max(speed * 1.1, 6), 16)
        let now = pull(lead)
        return .init(curve: own(curve(at: s, over: 4.5, road: road, heading)), pull: now.turn, next: pull(lead + 0.6).turn, size: now.size,
                     exit: (curve(at: s + Double(look), over: look, road: road, heading) * look * 1.3).clamped(-0.65, 0.65))
    }

    /// Where a rider's line is within their share of the road at `s` (−1…1, + to the right), and how fast it's going across
    /// (a metre). Everyone's is the same at the same place, so riders side by side stay as far apart.
    func line(at s: Double, road: Int = -1, _ heading: Heading) -> (across: Float, slope: Float) {
        let x = s / Self.step, k = Int(x.rounded(.down)), f = Float(x - Double(k)), g = 1 - f
        let a = line(k - 1, road, heading), b = line(k, road, heading), c = line(k + 1, road, heading), d = line(k + 2, road, heading)
        // A cubic B-spline: its curve is unbroken.
        let v = (g * g * g * a + (3 * f * f * f - 6 * f * f + 4) * b + (3 * g * g * g - 6 * g * g + 4) * c + f * f * f * d) / 6
        let slope = (-g * g * a + (3 * f * f - 4 * f) * b + (-3 * g * g + 4 * g) * c + f * f * d) / 2
        return (-v, -slope / Float(Self.step))
    }

    /// The road's curve about a knot, over five metres either side.
    private func soft(_ k: Int, _ road: Int, _ heading: Heading) -> Float {
        let s = Self.slot(k, road)
        if softKeys[s.at] == s.key { return softs[s.at] }
        let v = curve(at: Double(k) * Self.step, over: 5, road: road, heading)
        softKeys[s.at] = s.key
        softs[s.at] = v
        return v
    }

    private func line(_ k: Int, _ road: Int, _ heading: Heading) -> Float {
        let s = Self.slot(k, road)
        if lineKeys[s.at] == s.key { return lines[s.at] }
        let at = Double(k) * Self.step
        let v = Cornering.line(near: curve(at: at, over: Self.near, road: road, heading), wide: curve(at: at, over: Self.wide, road: road, heading))
        lineKeys[s.at] = s.key
        lines[s.at] = v
        return v
    }
}
