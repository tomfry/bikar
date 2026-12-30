import Foundation
import simd
import BikarCore

/// A light that leaves a streak down the road at night (a street lamp, a shop's sign, its window): where it is, its own
/// colour, and half how wide it is. The road's shader draws the few nearest ahead (`WorldShaders.smears`): long and sharp on
/// a wet road, broad and faint on a dry one, each worked out from where the light is, with nothing drawn twice.
struct NightSmear: Sendable, Equatable {
    var at: SIMD3<Float>
    /// Linear, and how bright; nothing for a lamp in the sky's own lamp colour.
    var colour: SIMD3<Float>
    var half: Float
    /// How near it counts as when the road picks its few, against how near it is: under 1 for a sign, seen before a lamp.
    var pull: Float = 1

    /// How many the road draws, how far off the last can be, and how far ahead of the eye it looks for them.
    static let count = 8
    static let reach: Float = 80, ahead: Float = 26
    /// How many the main thread hands on, four times a second, for the render thread to choose from each frame.
    static let near = 24

    /// The streaks among `all` that could show from `eye` looking `forward`, nearest first.
    static func pick(_ all: [NightSmear], eye: SIMD3<Float>, forward: SIMD3<Float>) -> [NightSmear] {
        let focus = eye + forward * ahead
        return all.map { ($0.distance(focus), $0) }.filter { $0.0 < reach * 1.2 }.sorted { $0.0 < $1.0 }.prefix(near).map(\.1)
    }

    private func distance(_ focus: SIMD3<Float>) -> Float { simd_distance(at, focus) * pull }

    /// Two texels for each of the road's streaks: where it is and how bright, then its colour and half its width. One comes
    /// up from nothing as you near it and is gone again before another takes its place, so none pops.
    /// (`count`: how many there's room for, so the one that's next in line is always dark. Part of one: the last of them is on
    /// its way out, or in.)
    static func texels(_ near: [NightSmear], eye: SIMD3<Float>, forward: SIMD3<Float>, level: Float, count: Float = Float(count)) -> [SIMD4<Float>] {
        let focus = eye + forward * ahead
        return lay(near.map { ($0.distance(focus) + ease, $0) }, reach: reach + ease, eye: eye, forward: forward, level: level, count: count)
    }

    /// Added to how far each is, so that even the nearest take their time to fade.
    private static let ease: Float = 5

    private static func lay(_ near: [(d: Float, s: NightSmear)], reach: Float, eye: SIMD3<Float>, forward: SIMD3<Float>, level: Float, count: Float) -> [SIMD4<Float>] {
        let list = near.sorted { $0.d < $1.d }
        func next(_ n: Float) -> Float { list.count > Int(n) ? min(reach, list[Int(n)].d) : reach }
        let low = count.rounded(.down), edge = next(low) + (next(low + 1) - next(low)) * (count - low)
        let room = Int(count.rounded(.up))
        var out: [SIMD4<Float>] = []
        for (d, s) in list.prefix(room) {
            let k = (1 - sstep(edge * 0.75, edge, d)) * sstep(0, 6, simd_dot(s.at - eye, forward)) * level
            out += [SIMD4(s.at, k), SIMD4(s.colour, s.half)]
        }
        return out + Array(repeating: SIMD4(0, -1000, 0, 0), count: (room - out.count / 2) * 2)
    }

    /// How many of the road's `count` streaks are the lights ahead's and how many the bikes' own, off the lights at their
    /// backs: two, and two more in a neon country (`neon` 0 to 1), where every bike glows. The lights ahead give theirs up
    /// first, so there's never more than there's room for.
    static func share(of count: Int, neon: Float) -> (ahead: Float, tails: Float) {
        let own: Float = count < Self.count ? 1 : 2
        return (Float(count) - own - 2 * min(neon * 2, 1), own + 2 * max(neon * 2 - 1, 0))
    }
    private static let tailReach: Float = 30
    /// The same for the riders' tail lights (`at` in the rider's place, as `RiderNode`'s are): yours, the first, always, and
    /// the nearest to where you look. Steady, whatever the lamp does, and changing hands in the dark as the others do.
    static func tails(_ riders: [NightSmear], eye: SIMD3<Float>, forward: SIMD3<Float>, level: Float, count: Float) -> [SIMD4<Float>] {
        let focus = eye + forward * 11
        return lay(riders.enumerated().map { ($0.offset == 0 ? 0 : simd_distance($0.element.at, focus) + ease, $0.element) },
                   reach: tailReach + ease, eye: eye, forward: forward, level: level, count: count)
    }

    /// The light of a copy's pools on the ground (its `light` faces from `first` on, in fours): the brightest, taken as
    /// thrown by a sign over it.
    static func over(_ pools: MeshData, from first: Int) -> NightSmear? {
        var best: (sum: Float, at: SIMD3<Float>, colour: SIMD3<Float>, half: Float)?
        for i in stride(from: first, to: pools.positions.count - 3, by: 4) {
            let p = pools.positions[i..<(i + 4)], c = pools.colors[i]
            let lo = p.reduce(p[i], simd_min), hi = p.reduce(p[i], simd_max), sum = c.x + c.y + c.z
            guard hi.y - lo.y < 0.6, sum > 0.15, sum > (best?.sum ?? 0) else { continue }
            best = (sum, (lo + hi) / 2, SIMD3(c.x, c.y, c.z), max(min(hi.x - lo.x, hi.z - lo.z) * 0.2, 0.5))
        }
        guard let best else { return nil }
        let top = max(best.colour.x, best.colour.y, best.colour.z)
        return NightSmear(at: best.at + SIMD3(0, 3.4, 0), colour: best.colour / top * 1.7, half: best.half, pull: 0.7)
    }
}
