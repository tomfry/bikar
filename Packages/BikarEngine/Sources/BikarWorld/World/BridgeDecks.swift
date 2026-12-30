import Foundation
import simd
import BikarCore

/// Where a map's bridges need a deck. A network road drawn as a bridge often sets out from its junction inland and runs
/// hundreds of metres along level ground before it reaches the water: built as a viaduct all that way, its parapets
/// would stand in a meadow. So each bridge's line is looked at once, and it's a bridge (its deck, parapets and piers,
/// its concrete, the ground kept clear either side of it) only along the stretches where the ground beside it falls
/// away; the rest of it is a road like any other.
struct BridgeDecks: Sendable {
    struct Line: Sendable {
        let points: [SIMD2<Float>]
        let lo: SIMD2<Float>
        let hi: SIMD2<Float>
        let length: Float
        /// Its decks (metres along it). One that begins or ends at the bridge's own end runs on without limit there.
        let decks: [ClosedRange<Float>]
    }
    let lines: [Line]

    /// How far apart its line is looked at, and how far the ground beside the road (10 m from its middle, past the verge that
    /// keeps to the road's level) falls for a deck to be needed: this much somewhere, and then as far either way as it
    /// falls `low`.
    static let step: Float = 4
    static let drop: Float = 2.5
    static let low: Float = 1
    /// How far a deck runs on over the level ground at its ends (its abutments), and the least gap between two.
    static let pad: Float = 10
    static let gap: Float = 24

    /// The decks along a line `length` metres long, by how far the ground falls beside it every `step` metres from its start.
    static func decks(_ falls: [Float], length: Float) -> [ClosedRange<Float>] {
        var on = falls.map { $0 > drop }
        for i in on.indices.dropFirst() where on[i - 1] && falls[i] > low { on[i] = true }
        for i in on.indices.dropLast().reversed() where on[i + 1] && falls[i] > low { on[i] = true }
        var out: [ClosedRange<Float>] = []
        var i = 0
        while i < on.count {
            guard on[i] else { i += 1; continue }
            var j = i
            while j + 1 < on.count, on[j + 1] { j += 1 }
            let from = Float(i) * step - pad, to = Float(j) * step + pad
            if let last = out.last, from - last.upperBound < gap {
                out[out.count - 1] = last.lowerBound...to
            } else {
                out.append(from...to)
            }
            i = j + 1
        }
        // One that all but reaches the bridge's end takes it: no few metres of plain road before the junction.
        return out.map { d in
            (d.lowerBound < gap ? -Float.greatestFiniteMagnitude : d.lowerBound)...(d.upperBound > length - gap ? Float.greatestFiniteMagnitude : d.upperBound)
        }
    }

    /// The bridge nearest `p` within `reach` metres, and how far along it the nearest point of it is.
    func place(_ p: SIMD2<Float>, within reach: Float) -> (line: Int, at: Float)? {
        var best = reach * reach, found: (line: Int, at: Float)?
        for (i, l) in lines.enumerated() {
            guard p.x >= l.lo.x - reach, p.x <= l.hi.x + reach, p.y >= l.lo.y - reach, p.y <= l.hi.y + reach else { continue }
            var along: Float = 0
            for (a, b) in zip(l.points, l.points.dropFirst()) {
                let ab = b - a, long = simd_length(ab)
                let t = min(max(simd_dot(p - a, ab) / max(long * long, 1e-6), 0), 1)
                let d2 = simd_distance_squared(p, a + ab * t)
                if d2 < best { best = d2; found = (i, along + t * long) }
                along += long
            }
        }
        return found
    }

    /// How far inside a deck `p` is, in metres to the nearer end of the deck that isn't the bridge's own (0 within a couple of
    /// metres past it): nil where the bridge nearest it (within `reach`) has no deck there, or there is no bridge.
    func inside(_ p: SIMD2<Float>, within reach: Float) -> Float? {
        guard let q = place(p, within: reach) else { return nil }
        for d in lines[q.line].decks where q.at >= d.lowerBound - 2 && q.at <= d.upperBound + 2 {
            return max(min(q.at - d.lowerBound, d.upperBound - q.at), 0)
        }
        return nil
    }
}

extension WorldModel {
    /// The world's bridges' decks, worked out the first time they're asked for (about 4,000 looks at the ground for
    /// 8.6 km of bridges, ten to twenty milliseconds) and kept.
    private var decks: BridgeDecks {
        bridgeDecks.withLock { (known: inout BridgeDecks?) -> BridgeDecks in
            if let known { return known }
            let made = BridgeDecks(lines: (land?.bridges ?? []).map(deckLine))
            known = made
            return made
        }
    }

    private func deckLine(_ points: [SIMD2<Float>]) -> BridgeDecks.Line {
        let length = zip(points, points.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        let lo = points.dropFirst().reduce(points.first ?? .zero) { simd_min($0, $1) }
        let hi = points.dropFirst().reduce(points.first ?? .zero) { simd_max($0, $1) }
        var falls: [Float] = []
        var next: Float = 0, along: Float = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let long = simd_distance(a, b)
            guard long > 1e-4 else { continue }
            let way = (b - a) / long, right = SIMD2(-way.y, way.x)
            while next <= along + long {
                let p = a + way * (next - along)
                falls.append(fall(at: p, right: right))
                next += BridgeDecks.step
            }
            along += long
        }
        return BridgeDecks.Line(points: points, lo: lo, hi: hi, length: length, decks: BridgeDecks.decks(falls, length: length))
    }

    /// How far the ground falls below the road at `p` on the side where it falls further (water counts as a drop): a deck's
    /// worth where there's no road to measure from.
    private func fall(at p: SIMD2<Float>, right: SIMD2<Float>) -> Float {
        guard let road = index.nearest(p, within: 8)?.height else { return 100 }
        let out: Float = RouteMap.halfWidth + 5
        var fall: Float = 0
        for q in [p + right * out, p - right * out] {
            let h = ground(q.x, q.y).h
            fall = max(fall, h < (waterLevel ?? -.greatestFiniteMagnitude) + 0.2 ? 100 : road - h)
        }
        return fall
    }

    /// How far `p`, on a bridge's line, is from where its deck gives way to the land (`BridgeDecks`; without limit towards
    /// the bridge's own ends): nil where that stretch of it is a road on level ground, or it's on no bridge.
    public func deckInside(_ p: SIMD2<Float>) -> Float? {
        guard land?.bridges.isEmpty == false else { return nil }
        return decks.inside(p, within: 9)
    }

    /// Whether a point is on (or within `within` of) a bridge where it has a deck.
    public func onDeck(_ p: SIMD2<Float>, within: Float = 9) -> Bool {
        onBridge(p, within: within) && decks.inside(p, within: within) != nil
    }

    /// Whether a point is on (or within `within` of) a bridge road's stretch on level ground, with no deck.
    public func onApproach(_ p: SIMD2<Float>, within: Float = 9) -> Bool {
        onBridge(p, within: within) && decks.inside(p, within: within) == nil
    }
}
