import Foundation
#if canImport(simd)
import simd
#endif

/// Things a map stands on its own road (AGENTS.md, "props.json"): a placement `at` a spot is drawn where it says, and a
/// real junction's signpost, put where the real one is, stands in the tarmac of a ride's road, which is wider. The check
/// warns of each; it never moves one, for an arch, a door or a hall stands across the road on purpose. So it leaves be what
/// spans the road (at least `spans` metres wide), hangs over it or lies on or under it.
enum MapOnRoad {
    /// The drawn road's half width, and how much of the ground beside its edge is still the road's.
    static let halfWidth = 5.0, edge = 0.5
    /// At least this wide, a thing's made to stand across a road; over this height, it hangs over the riders.
    static let spans: Float = 9, over: Float = 3
    /// Bikar's own things that belong on a road or over it, by a word of their names (`base:sprint-arch`).
    static let ours: Set<String> = ["arch", "gantry", "portal", "line", "paving", "bridge", "banner", "bunting"]

    /// The routes' drawn roads in the map's metres, in 40 m squares.
    struct Roads {
        private static let cell = 40.0
        private var pieces: [SIMD2<Int32>: [(SIMD2<Double>, SIMD2<Double>)]] = [:]

        init(_ lines: [[SIMD2<Double>]]) {
            for line in lines {
                for (a, b) in zip(line, line.dropFirst()) {
                    // Filed square by square along it: a long straight's whole box would be millions of squares.
                    let d = b - a
                    let steps = max(Int(clamped: (max(abs(d.x), abs(d.y)) / Self.cell).rounded(.up)), 1)
                    var before: (SIMD2<Int32>, SIMD2<Int32>)?
                    for n in 0..<steps {
                        let p = a + d * (Double(n) / Double(steps)), q = a + d * (Double(n + 1) / Double(steps))
                        let lo = Self.key(simd_min(p, q)), hi = Self.key(simd_max(p, q))
                        for i in lo.x...hi.x {
                            for j in lo.y...hi.y {
                                if let (l, h) = before, i >= l.x, i <= h.x, j >= l.y, j <= h.y { continue }
                                pieces[SIMD2(i, j), default: []].append((a, b))
                            }
                        }
                        before = (lo, hi)
                    }
                }
            }
        }

        /// The squares a road is filed under.
        var squares: Int { pieces.count }

        private static func key(_ p: SIMD2<Double>) -> SIMD2<Int32> {
            SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)))
        }

        /// How far a spot is from the nearest road's middle, where that's within `reach` (at most 40 m).
        func distance(_ p: SIMD2<Double>, within reach: Double) -> Double? {
            let k = Self.key(p)
            var best = reach
            var found = false
            for i in (k.x - 1)...(k.x + 1) {
                for j in (k.y - 1)...(k.y + 1) {
                    for (a, b) in pieces[SIMD2(i, j)] ?? [] {
                        let d = b - a, l = simd_length_squared(d)
                        let t = l > 0 ? min(max(simd_dot(p - a, d) / l, 0), 1) : 0
                        let far = simd_distance(p, a + d * t)
                        if far < best { best = far; found = true }
                    }
                }
            }
            return found ? best : nil
        }
    }

    /// Whether a model (its shape, for the map's own) belongs beside a road rather than on, under or over it.
    static func standsBeside(_ ref: String, _ shape: ModelGround.Shape?, scale: Double, lift: Double) -> Bool {
        guard lift < Double(over) else { return false }
        guard let s = shape else {
            guard ref.hasPrefix(ModelMaterials.basePrefix) else { return false }
            return ours.isDisjoint(with: ref.dropFirst(ModelMaterials.basePrefix.count).split(separator: "-").map(String.init))
        }
        guard !s.ownGround, s.hi.y > 0.3 else { return false }
        return max(s.size.x, s.size.z) * Float(scale) < spans && s.lo.y * Float(scale) + Float(lift) < over
    }

    /// The warnings, one for each placement (a model, or a scene's first piece) with its origin on a road.
    static func issues(_ props: MapProps, scenes: [String: PropScene], shapes: [String: ModelGround.Shape], roads: Roads,
                       stop: MapCheckLimit = .none) -> [MapIssue] {
        var out: [MapIssue] = []
        var steps = 0
        /// Time's up (looked at now and then).
        func stopped() -> Bool {
            steps += 1
            return steps % 256 == 0 && stop.reached
        }
        func check(_ ref: String, at p: SIMD2<Double>, scale: Double, lift: Double, _ path: String) -> Bool {
            guard standsBeside(ref, shapes[ref], scale: scale, lift: lift), let d = roads.distance(p, within: halfWidth + edge) else { return false }
            out.append(.warning(path, "“\(ref)” stands on the road, \(ModelGround.metres(Float(d))) m from its middle (the road is \(Int(halfWidth)) m either side): "
                                + "move it \(Int(halfWidth) + 2) m or more from the middle"))
            return true
        }
        for (i, p) in props.props.enumerated() {
            guard case .at(let at) = p.place else { continue }
            if stopped() { return out }
            let path = "props.json props[\(i)].at"
            switch p.thing {
            case .model(let ref): _ = check(ref, at: at, scale: p.scale, lift: p.lift, path)
            case .scene(let name):
                let turn = p.yaw * .pi / 180
                for piece in scenes[name]?.pieces ?? [] where !piece.flat {
                    if stopped() { return out }
                    // Turned clockwise with its scene, x east and y south.
                    let q = SIMD2(Double(piece.at.x), Double(piece.at.y)) * p.scale
                    let spot = at + SIMD2(q.x * cos(turn) - q.y * sin(turn), q.x * sin(turn) + q.y * cos(turn))
                    if check(piece.model, at: spot, scale: p.scale * Double(piece.scale), lift: p.lift + Double(piece.lift), path) { break }
                }
            default: break
            }
        }
        return out
    }
}
