import Foundation
import simd
import BikarCore

/// A lap's profile from real heights: the heights along the drawn road, smoothed, kept under the steepest a map may
/// be, fitted with legs (map.json's `legs`) that add up to the lap and climb as much as they descend, with the climbs
/// named and sprints laid on flat straights. Foundation only.
enum ProfileFitter {
    /// The steepest the smoothed road is kept to. Surveyed ground is trusted to what real roads keep up for a hundred metres
    /// (Cheddar Gorge's ramp is 13% smoothed so); a GPX file's own heights stray by metres beside a cliff, so a slope as
    /// steep as that in them is nearly always wrong.
    static func roadGrade(surveyed: Bool) -> Double { surveyed ? 15 : 11 }
    /// The steepest a fitted leg may be, with room for the lap's closing tilt (map.json's limit is 20%).
    static let maxGrade = 16.0

    /// A leg as fitted: its length (metres), gradient (percent), and name and kind if it's a climb's first leg or a sprint.
    struct Leg: Sendable, Equatable {
        var length: Double
        var grade: Double
        var name: String?
        var sprint = false

        var json: JSONValue {
            var o: [String: JSONValue] = ["length": .number(length), "grade": .number(grade)]
            if let name { o["name"] = .string(name) }
            if sprint { o["kind"] = .string("sprint") }
            return .object(o)
        }
    }

    /// A timed climb (a KOM: 500 m or more of climbing legs at 2.5% or more on average).
    struct Climb: Sendable, Equatable {
        /// The index of its first leg.
        var leg: Int
        var start: Double
        var end: Double
        var rise: Double
        var length: Double { end - start }
        var grade: Double { rise / max(length, 1) * 100 }
    }

    // MARK: Heights along the road

    /// Gaussian smoothing (`sigma` in samples); `circular` wraps the ends round (a lap).
    static func smooth(_ h: [Double], sigma: Double, circular: Bool) -> [Double] {
        guard sigma > 0.3, h.count > 3 else { return h }
        let r = min(Int((3 * sigma).rounded(.up)), h.count - 1)
        let w = (-r...r).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let n = h.count
        var out = h
        for i in 0..<n {
            var acc = 0.0, ws = 0.0
            for k in -r...r {
                var j = i + k
                if circular { j = ((j % n) + n) % n } else if j < 0 || j >= n { continue }
                acc += h[j] * w[k + r]
                ws += w[k + r]
            }
            out[i] = acc / ws
        }
        return out
    }

    /// For each point of the drawn road (in order round the lap), where it is on the loop's path, as a fractional index
    /// (`i + t` between path points `i` and `i + 1`, wrapping round). The search moves forward along the path, so a road
    /// ridden twice is followed pass by pass.
    static func follow(_ drawn: [SIMD2<Double>], along path: [SIMD2<Double>]) -> [Double] {
        let n = path.count
        guard n >= 2 else { return drawn.map { _ in 0 } }
        var cursor = 0
        var out: [Double] = []
        out.reserveCapacity(drawn.count)
        let ahead = max(Int(600 / TrackAnalysis.step), 40)
        for q in drawn {
            var best = Double.infinity, at = Double(cursor)
            for k in -3...ahead {
                let i = ((cursor + k) % n + n) % n, j = (i + 1) % n
                let a = path[i], b = path[j], ab = b - a
                let l2 = simd_length_squared(ab)
                let t = l2 > 1e-12 ? min(max(simd_dot(q - a, ab) / l2, 0), 1) : 0
                let d = simd_distance(q, a + ab * t)
                // Earlier stretches win ties (half a metre), so the search doesn't skip ahead onto a second pass.
                if d < best - 0.5 { best = d; at = Double(cursor + k) + t }
            }
            out.append(at)
            cursor = max(Int(at.rounded(.down)), cursor - 3)
        }
        return out.map { (($0.truncatingRemainder(dividingBy: Double(n))) + Double(n)).truncatingRemainder(dividingBy: Double(n)) }
    }

    /// A value from per-point values at a fractional index (wrapping round).
    static func value(_ v: [Double], at x: Double) -> Double {
        let n = v.count
        let i = Int(x.rounded(.down)) % n, j = (i + 1) % n
        let t = x - x.rounded(.down)
        return v[i] + (v[j] - v[i]) * t
    }

    /// The profile kept to `maxGrade` from sample to sample (`step` metres apart, round the lap), as close to the real
    /// heights as that allows: too steep a stretch is spread over the road either side, half above the real road and
    /// half below it, so the ground beside the road strays as little as it can.
    static func limitSlopes(_ input: [Double], step: Double, maxGrade: Double) -> [Double] {
        var h = sweepSlopes(input, step: step, maxGrade: maxGrade)
        guard h != input else { return h }
        for _ in 0..<80 {
            var pulled = h
            for i in pulled.indices { pulled[i] += (input[i] - pulled[i]) * 0.5 }
            let next = sweepSlopes(pulled, step: step, maxGrade: maxGrade)
            let moved = zip(next, h).reduce(0) { max($0, abs($1.0 - $1.1)) }
            h = next
            if moved < 0.01 { break }
        }
        return h
    }

    /// One pass of slope limiting: forward and back round the lap until no step is too steep.
    static func sweepSlopes(_ input: [Double], step: Double, maxGrade: Double) -> [Double] {
        var h = input
        let n = h.count
        guard n > 2 else { return h }
        let m = step * maxGrade / 100
        for _ in 0..<12 {
            var changed = false
            for i in 0..<n {
                let j = (i + 1) % n
                let c = min(max(h[j], h[i] - m), h[i] + m)
                if c != h[j] { h[j] = c; changed = true }
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                let j = (i + 1) % n
                let c = min(max(h[i], h[j] - m), h[j] + m)
                if c != h[i] { h[i] = c; changed = true }
            }
            if !changed { break }
        }
        return h
    }

    // MARK: Legs

    /// Legs fitted to a lap's heights (`h[k]` at `k × step` metres, round the lap: the lap closes back on `h[0]`):
    /// straight runs between the profile's turning points, within `tolerance` metres of it, none shorter than `minLeg`.
    /// `closed: false` fits an open stretch (`h` from its first point to its last) instead of a lap.
    static func fit(_ h: [Double], step: Double, tolerance: Double = 1.5, minLeg: Double = 40, maxLegs: Int = 1_800, closed: Bool = true) -> [Leg] {
        let n = h.count
        guard n >= 2 else { return [Leg(length: Double(n) * step, grade: 0)] }
        let ring = closed ? h + [h[0]] : h
        var tol = tolerance
        var keep: [Int] = []
        repeat {
            keep = Self.dp(ring, tol)
            tol *= 1.4
        } while keep.count - 1 > maxLegs
        // Merge legs that are too short into their shorter neighbour.
        let minK = max(Int((minLeg / step).rounded()), 1)
        var changed = true
        while changed && keep.count > 2 {
            changed = false
            for k in 1..<keep.count where keep[k] - keep[k - 1] < minK {
                // Drop the vertex between this leg and its shorter neighbour (never the ends).
                if k == 1 { keep.remove(at: 1) }
                else if k == keep.count - 1 { keep.remove(at: k - 1) }
                else {
                    let before = keep[k - 1] - keep[k - 2], after = keep[k + 1] - keep[k]
                    keep.remove(at: before <= after ? k - 1 : k)
                }
                changed = true
                break
            }
        }
        var legs: [Leg] = []
        for (a, b) in zip(keep, keep.dropFirst()) {
            let len = Double(b - a) * step
            legs.append(Leg(length: len, grade: (ring[b] - ring[a]) / len * 100))
        }
        return legs
    }

    /// A ride there and back on one road: `half`'s legs out, then the same legs back in the other order, downhill where
    /// they were up.
    static func mirrored(_ half: [Leg]) -> [Leg] {
        half + half.reversed().map { Leg(length: $0.length, grade: -$0.grade) }
    }

    /// Climbs broken by a short easing joined both ways: the half's own climbs, and the climbs it makes ridden back.
    static func joinBothWays(_ half: [Leg]) -> [Leg] {
        let up = joinClimbs(half)
        return joinClimbs(up.map { Leg(length: $0.length, grade: -$0.grade) }).map { Leg(length: $0.length, grade: -$0.grade) }
    }

    /// The legs starting `d` metres in (the leg there cut in two): the same lap from another start line.
    static func rotated(_ legs: [Leg], by d: Double) -> [Leg] {
        let total = legs.reduce(0) { $0 + $1.length }
        guard total > 0 else { return legs }
        let cut = d.truncatingRemainder(dividingBy: total)
        guard cut > 0.05, cut < total - 0.05 else { return legs }
        var before: [Leg] = [], after: [Leg] = []
        var s = 0.0
        for l in legs {
            if s + l.length <= cut + 1e-9 { before.append(l) }
            else if s >= cut - 1e-9 { after.append(l) }
            else {
                before.append(Leg(length: cut - s, grade: l.grade))
                after.append(Leg(length: s + l.length - cut, grade: l.grade))
            }
            s += l.length
        }
        return after + before
    }

    /// Douglas–Peucker on a profile, by height: the indices kept.
    static func dp(_ h: [Double], _ eps: Double) -> [Int] {
        var keep = [Bool](repeating: false, count: h.count)
        keep[0] = true
        keep[h.count - 1] = true
        var stack = [(0, h.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            var best = -1.0, at = a
            for i in (a + 1)..<b {
                let line = h[a] + (h[b] - h[a]) * Double(i - a) / Double(b - a)
                let d = abs(h[i] - line)
                if d > best { best = d; at = i }
            }
            if best > eps { keep[at] = true; stack.append((a, at)); stack.append((at, b)) }
        }
        return keep.indices.filter { keep[$0] }
    }

    /// The legs stretched to add up to `target` metres exactly (tenths of a metre), gradients to hundredths of a
    /// percent and under `maxGrade`, climbing as much as they descend (to within a few centimetres).
    static func finish(_ input: [Leg], target: Double) -> [Leg] {
        var legs = input
        let sum = legs.reduce(0) { $0 + $1.length }
        guard sum > 0 else { return legs }
        let k = target / sum
        for i in legs.indices {
            let rise = legs[i].grade / 100 * legs[i].length
            legs[i].length = (legs[i].length * k * 10).rounded() / 10
            legs[i].grade = rise / max(legs[i].length, 0.1) * 100
        }
        // The lengths' rounding goes to the longest leg.
        let total = legs.reduce(0) { $0 + $1.length }
        if let longest = legs.indices.max(by: { legs[$0].length < legs[$1].length }) {
            let rise = legs[longest].grade / 100 * legs[longest].length
            legs[longest].length = ((legs[longest].length + target - total) * 10).rounded() / 10
            legs[longest].grade = rise / legs[longest].length * 100
        }
        // Gradients kept under the limit; the height that takes away is put back on the legs with room, the same way.
        for _ in 0..<6 {
            var excess = 0.0
            for i in legs.indices where abs(legs[i].grade) > maxGrade {
                let g = legs[i].grade
                legs[i].grade = g > 0 ? maxGrade : -maxGrade
                excess += (g - legs[i].grade) / 100 * legs[i].length
            }
            guard abs(excess) > 0.01 else { break }
            let room = legs.indices.filter { excess > 0 ? (legs[$0].grade > 0 && legs[$0].grade < maxGrade - 0.5) : (legs[$0].grade < 0 && legs[$0].grade > -maxGrade + 0.5) }
            let roomLength = room.reduce(0) { $0 + legs[$1].length }
            if roomLength > 0 {
                for i in room { legs[i].grade += excess / roomLength * 100 }
            } else {
                let flats = legs.indices.filter { abs(legs[$0].grade) < maxGrade - 0.5 }
                let fl = flats.reduce(0) { $0 + legs[$1].length }
                for i in flats where fl > 0 { legs[i].grade += excess / fl * 100 }
            }
        }
        for i in legs.indices { legs[i].grade = (legs[i].grade * 100).rounded() / 100 }
        // Whatever the rounding left climbing or falling goes to the longest leg that's nearly flat (or the longest).
        let rise = legs.reduce(0) { $0 + $1.grade / 100 * $1.length }
        let flat = legs.indices.filter { abs(legs[$0].grade) < 1.2 && !legs[$0].sprint }
        if let i = (flat.isEmpty ? Array(legs.indices) : flat).max(by: { legs[$0].length < legs[$1].length }) {
            legs[i].grade = ((legs[i].grade - rise / legs[i].length * 100) * 100).rounded() / 100
        }
        return legs
    }

    /// The legs' heights at their ends (from 0 at the start line).
    static func heights(_ legs: [Leg]) -> (s: [Double], h: [Double]) {
        var s = [0.0], h = [0.0]
        for l in legs {
            s.append(s.last! + l.length)
            h.append(h.last! + l.grade / 100 * l.length)
        }
        return (s, h)
    }

    /// The legs' height at a distance round the lap.
    static func height(_ legs: [Leg], at d: Double) -> Double {
        var s = 0.0, h = 0.0
        for l in legs {
            if d <= s + l.length { return h + l.grade / 100 * (d - s) }
            s += l.length
            h += l.grade / 100 * l.length
        }
        return h
    }

    // MARK: Climbs

    /// The lap's timed climbs: runs of climbing legs (over 1.5%) 500 m or longer that average 2.5% or more, as the
    /// ride finds them.
    static func climbs(_ legs: [Leg]) -> [Climb] {
        var out: [Climb] = []
        var s = 0.0, i = 0
        var starts: [Double] = []
        for l in legs { starts.append(s); s += l.length }
        while i < legs.count {
            guard legs[i].grade > 1.5, !legs[i].sprint else { i += 1; continue }
            var j = i, rise = 0.0
            while j < legs.count, legs[j].grade > 1.5, !legs[j].sprint { rise += legs[j].grade / 100 * legs[j].length; j += 1 }
            let c = Climb(leg: i, start: starts[i], end: starts[j - 1] + legs[j - 1].length, rise: rise)
            if c.length >= 500 && c.grade >= 2.5 { out.append(c) }
            i = j
        }
        return out
    }

    /// Climbs broken by a short easing (a hairpin, a flat bridge, a dip) joined into one: the legs between two climbing
    /// runs, if together they're 400 m or less and drop less than 10 m, are tilted up to 1.6% so the ride times the whole
    /// climb as one; the height that adds is taken off the climbing legs either side, so the heights at the climb's two
    /// ends don't change.
    static func joinClimbs(_ input: [Leg]) -> [Leg] {
        var legs = input
        func climbing(_ i: Int) -> Bool { legs[i].grade > 1.5 && !legs[i].sprint }
        var i = 0
        while i < legs.count {
            // The end of a climbing run, then the gap after it, then the next run.
            guard climbing(i) else { i += 1; continue }
            var runStart = i
            while runStart > 0, climbing(runStart - 1) { runStart -= 1 }
            var a = i
            while a + 1 < legs.count, climbing(a + 1) { a += 1 }
            var b = a + 1, gapLength = 0.0, gapRise = 0.0
            while b < legs.count, !climbing(b), !legs[b].sprint, gapLength <= 400 {
                gapLength += legs[b].length
                gapRise += legs[b].grade / 100 * legs[b].length
                b += 1
            }
            guard b < legs.count, b > a + 1, climbing(b), gapLength <= 400, gapRise > -10 else { i = a + 1; continue }
            var runEnd = b
            while runEnd + 1 < legs.count, climbing(runEnd + 1) { runEnd += 1 }
            // Tilt the gap up, and take the height it adds off the climbing legs either side.
            var added = 0.0
            for k in (a + 1)..<b where legs[k].grade < 1.6 {
                added += (1.6 - legs[k].grade) / 100 * legs[k].length
            }
            // Off the climbing legs either side of the gap if they can take it (so the climb's heights stay near the
            // real ones), else off the whole climb's steeper legs (over 3%), so no climbing leg eases out of the climb.
            var climbs = [a, b]
            var climbLength = legs[a].length + legs[b].length
            var cut = added / max(climbLength, 1) * 100
            if !climbs.allSatisfy({ legs[$0].grade - cut > 2 }) {
                climbs = (runStart...runEnd).filter { ($0 <= a || $0 >= b) && legs[$0].grade > 3 }
                climbLength = climbs.reduce(0) { $0 + legs[$1].length }
                cut = added / max(climbLength, 1) * 100
            }
            guard climbLength > 0, climbs.allSatisfy({ legs[$0].grade - cut > 2 }) else { i = a + 1; continue }
            for k in (a + 1)..<b where legs[k].grade < 1.6 { legs[k].grade = 1.6 }
            for k in climbs { legs[k].grade -= cut }
            i = runStart
        }
        return legs
    }

    // MARK: Sprints

    /// Where sprints go: flat straights (`length` metres of road under 2.5% that runs straight), spread round the lap,
    /// clear of the climbs: a finishing sprint to the line if the end of the lap is one, and then the best of the rest,
    /// `count` at most. `drawn` is the road every `step` metres round the lap (as `h` is).
    static func sprintSpans(legs: [Leg], drawn: [SIMD2<Double>], step: Double, count: Int, length: Double) -> [ClosedRange<Double>] {
        let lap = legs.reduce(0) { $0 + $1.length }
        guard lap > length * 3, count > 0, drawn.count > 4 else { return [] }
        let climbs = climbs(legs)
        func pos(_ d: Double) -> SIMD2<Double> {
            let x = d / lap * Double(drawn.count)
            let i = min(Int(x), drawn.count - 1), j = (i + 1) % drawn.count
            return drawn[i] + (drawn[j] - drawn[i]) * (x - Double(i))
        }
        func score(_ a: Double, relax: Bool) -> Double? {
            let b = a + length
            guard b <= lap + 0.1 else { return nil }
            // Clear of every climb by 150 m.
            if climbs.contains(where: { a < $0.end + 150 && b > $0.start - 150 }) { return nil }
            // Flat: every 25 m under 2.5% (3.5% relaxed).
            var worst = 0.0, d = a
            while d < b - 1 {
                let e = min(d + 25, b)
                worst = max(worst, abs(height(legs, at: e) - height(legs, at: d)) / (e - d) * 100)
                d = e
            }
            if worst > (relax ? 3.5 : 2.5) { return nil }
            // Straight: no point more than 6 m (12 m relaxed) off the line from its start to its end.
            let p = pos(a), q = pos(b)
            var off = 0.0
            d = a
            while d <= b { off = max(off, LoopPath.segmentDistance(pos(d), p, q)); d += 10 }
            if off > (relax ? 12 : 6) || simd_distance(p, q) < length * 0.9 { return nil }
            return off + worst * 2
        }
        for relax in [false, true] {
            var spans: [ClosedRange<Double>] = []
            // A finishing sprint first.
            if score(lap - length, relax: relax) != nil { spans.append((lap - length)...lap) }
            var options: [(a: Double, s: Double)] = []
            var a = max(400, step)
            while a + length < lap - length {
                if let s = score(a, relax: relax) { options.append((a, s)) }
                a += 50
            }
            let spacing = max(lap / Double(count + 1), 2 * length)
            for o in options.sorted(by: { $0.s < $1.s }) where spans.count < count {
                let r = o.a...(o.a + length)
                if spans.allSatisfy({ abs($0.lowerBound - r.lowerBound) >= spacing && (r.upperBound < $0.lowerBound - 200 || r.lowerBound > $0.upperBound + 200) }) {
                    spans.append(r)
                }
            }
            if !spans.isEmpty { return spans.sorted { $0.lowerBound < $1.lowerBound } }
        }
        return []
    }

    /// The legs with a sprint leg laid over each span: the legs it covers are cut at its ends and joined into one leg of
    /// their average gradient, so the lap's heights either side don't change.
    static func insertSprints(_ legs: [Leg], _ spans: [ClosedRange<Double>], names: [String]) -> [Leg] {
        var out = legs
        let total = legs.reduce(0) { $0 + $1.length }
        let eps = 0.05
        for (k, span) in spans.enumerated() {
            let lo = span.lowerBound, hi = span.upperBound
            var cut: [Leg] = []
            var s = 0.0, rise = 0.0
            var at: Int?
            for l in out {
                let a = s, b = s + l.length
                s = b
                if b <= lo + eps || a >= hi - eps { cut.append(l); continue }
                if a < lo - eps {
                    var before = l
                    before.length = lo - a
                    cut.append(before)
                }
                rise += l.grade / 100 * (min(b, hi) - max(a, lo))
                if at == nil {
                    at = cut.count
                    cut.append(Leg(length: hi - lo, grade: 0, name: k < names.count ? names[k] : nil, sprint: true))
                }
                if b > hi + eps {
                    var after = l
                    after.length = b - hi
                    after.name = nil
                    cut.append(after)
                }
            }
            if let at { cut[at].grade = rise / cut[at].length * 100 }
            out = cut
        }
        // Lengths back to tenths of a metre, gradients to hundredths, and the lap's length kept to the tenth.
        out = out.filter { $0.length >= 0.05 }
        for i in out.indices {
            let rise = out[i].grade / 100 * out[i].length
            out[i].length = max((out[i].length * 10).rounded() / 10, 0.1)
            out[i].grade = ((rise / out[i].length * 100) * 100).rounded() / 100
        }
        let now = out.reduce(0) { $0 + $1.length }
        if let i = out.indices.filter({ !out[$0].sprint }).max(by: { out[$0].length < out[$1].length }) {
            out[i].length = ((out[i].length + total - now) * 10).rounded() / 10
        }
        return out
    }
}
