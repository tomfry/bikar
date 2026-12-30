import Foundation
import BikarCore

/// A route's profile as Plan edits it: its legs, each a length and a gradient from the start line (AGENTS.md,
/// map.json's `legs`), and the three fixes the profile strip offers. Pure functions, so the tests can hold them to
/// the check's rules: the legs add up to the drawn road (within 5%), climb as much as they descend, and stay under 20%.
struct PlanLeg: Hashable, Sendable {
    var length: Double
    var grade: Double
    var name: String?
    /// `road` or `sprint`.
    var kind: String = "road"

    var isSprint: Bool { kind == "sprint" }
    var rise: Double { grade / 100 * length }
}

enum LegsMath {
    /// The check's limit: every gradient under this, as the lap is ridden (percent).
    static let limit = MapLimits.standard.maxGrade
    /// Where "Keep Under 20%" puts a leg that's too steep: a little under the limit, so the tilt that closes the
    /// loop can't push it over.
    static let safe = limit - 0.5
    /// How far the legs may be from the drawn road before the check warns (a fraction).
    static let lengthTolerance = 0.05

    static func total(_ legs: [PlanLeg]) -> Double { legs.reduce(0) { $0 + $1.length } }
    static func rise(_ legs: [PlanLeg]) -> Double { legs.reduce(0) { $0 + $1.rise } }
    static func ascent(_ legs: [PlanLeg]) -> Double { legs.reduce(0) { $0 + max($1.rise, 0) } }
    static func descent(_ legs: [PlanLeg]) -> Double { legs.reduce(0) { $0 + max(-$1.rise, 0) } }

    /// The gradients as the lap is ridden: stretched to the road, with the flats tilted to bring it back to the height
    /// it starts at (as the check and `MapLap` do).
    static func ridden(_ legs: [PlanLeg], lap: Double, closed: Bool = true) -> (lengths: [Double], grades: [Double]) {
        let sum = total(legs)
        let stretch = sum > 0 && lap > 0 ? lap / sum : 1
        let lengths = legs.map { $0.length * stretch }
        var g = legs.map(\.grade)
        // A fork's other road needn't come back to where it starts: it's ridden as it is.
        guard closed else { return (lengths, g) }
        let r = zip(g, lengths).reduce(0) { $0 + $1.0 / 100 * $1.1 }
        let flats = g.indices.filter { abs(g[$0]) < 1.5 && !legs[$0].isSprint }
        let flatLength = flats.reduce(0) { $0 + lengths[$1] }
        if flatLength > 0 {
            for i in flats { g[i] -= r / flatLength * 100 }
        } else if let i = lengths.indices.max(by: { lengths[$0] < lengths[$1] }), lengths[i] > 0 {
            g[i] -= r / lengths[i] * 100
        }
        return (lengths, g)
    }

    /// Heights along the lap as it's ridden, from the start line: each leg's start and the lap's end (metres along,
    /// metres above the start).
    static func profile(_ legs: [PlanLeg], lap: Double, startHeight: Double = 0, closed: Bool = true) -> [(s: Double, h: Double)] {
        let (lengths, grades) = ridden(legs, lap: lap, closed: closed)
        var out: [(Double, Double)] = [(0, startHeight)]
        var s = 0.0, h = startHeight
        for (l, g) in zip(lengths, grades) {
            s += l
            h += g / 100 * l
            out.append((s, h))
        }
        return out
    }

    static func steepest(_ legs: [PlanLeg], lap: Double, closed: Bool = true) -> Double {
        ridden(legs, lap: lap, closed: closed).grades.map(abs).max() ?? 0
    }

    // MARK: The fixes

    /// "Fit legs to the drawn length": every leg stretched by the same share so they add up to `lap`, in whole metres
    /// (what's left over from rounding goes on the longest). Gradients are kept.
    static func fit(_ legs: [PlanLeg], to lap: Double) -> [PlanLeg] {
        let sum = total(legs)
        guard sum > 0, lap > 0 else { return legs }
        let k = lap / sum
        var out = legs.map { var l = $0; l.length = max(($0.length * k).rounded(), 1); return l }
        let left = lap.rounded() - total(out)
        if let i = out.indices.max(by: { out[$0].length < out[$1].length }) {
            out[i].length = max(out[i].length + left, 1)
        }
        return out
    }

    /// "Balance climbing": the lap climbs as much as it descends. The bigger side is eased down to match the smaller
    /// (nothing gets steeper); where one side is missing altogether, the flats take the difference instead.
    static func balance(_ legs: [PlanLeg]) -> [PlanLeg] {
        var out = legs
        let up = ascent(legs), down = descent(legs)
        let r = up - down
        guard abs(r) > 0.05 else { return legs }
        if up > 0.05 && down > 0.05 {
            let k = r > 0 ? down / up : up / down
            for i in out.indices where (r > 0 ? out[i].grade > 0 : out[i].grade < 0) {
                out[i].grade = round2(out[i].grade * k)
            }
        } else {
            // All up or all down: put the way back on the flat legs, as gently as they allow.
            let flats = out.indices.filter { abs(out[$0].grade) < 1.5 && !out[$0].isSprint }
            let pool = flats.isEmpty ? Array(out.indices) : flats
            let length = pool.reduce(0) { $0 + out[$1].length }
            guard length > 0 else { return legs }
            let g = -r / length * 100
            for i in pool { out[i].grade = round2(out[i].grade + g) }
        }
        return settle(out)
    }

    /// "Keep Under 20%": every leg steeper than the limit eased to 19.5%, the height it loses given to the legs either
    /// side going the same way (so a climb keeps its summit), then balanced.
    /// `rise`: for a fork's other road, the climb it must keep (the main road's between the junctions); nil for a lap,
    /// which must come back to where it starts.
    static func keepUnder(_ legs: [PlanLeg], rise target: Double? = nil) -> [PlanLeg] {
        var out = legs
        for i in out.indices where abs(out[i].grade) >= safe {
            let sign: Double = out[i].grade > 0 ? 1 : -1
            var lost = (abs(out[i].grade) - safe) / 100 * out[i].length
            out[i].grade = sign * safe
            // Before it first, then after it, nearest first.
            var order: [Int] = []
            for d in 1..<max(out.count, 2) {
                if i - d >= 0 { order.append(i - d) }
                if i + d < out.count { order.append(i + d) }
            }
            for j in order where lost > 0.01 {
                guard out[j].grade * sign >= -0.5, !out[j].isSprint || abs(out[j].grade) > 0 else { continue }
                let room = (safe - out[j].grade * sign) / 100 * out[j].length
                guard room > 0 else { continue }
                let take = min(room, lost)
                out[j].grade = round2(out[j].grade + sign * take / out[j].length * 100)
                lost -= take
            }
        }
        out = out.map { var l = $0; l.grade = round2(l.grade); return l }
        if let target {
            out = match(out, rise: target)
        } else if abs(rise(out)) > 0.5 {
            out = balance(out)
        }
        // Balancing only eases; one last pass catches anything left over by rounding.
        return out.map { var l = $0; l.grade = min(max(l.grade, -safe), safe); return l }
    }

    /// "Match the Main Road" (a fork's other road): it climbs `target` metres in all, the difference shared out over its
    /// legs by length, none past 19.5%.
    static func match(_ legs: [PlanLeg], rise target: Double) -> [PlanLeg] {
        var out = legs
        for _ in 0..<6 {
            let diff = target - rise(out)
            guard abs(diff) > 0.05 else { break }
            let free = out.indices.filter { diff > 0 ? out[$0].grade < safe : out[$0].grade > -safe }
            let length = free.reduce(0) { $0 + out[$1].length }
            guard length > 0 else { break }
            let g = diff / length * 100
            for i in free { out[i].grade = min(max(round2(out[i].grade + g), -safe), safe) }
        }
        return out
    }

    /// Takes up what rounding left of the climb on the longest flat leg, to the hundredth of a percent.
    private static func settle(_ legs: [PlanLeg]) -> [PlanLeg] {
        var out = legs
        let r = rise(out)
        guard abs(r) > 0.01 else { return out }
        let flats = out.indices.filter { abs(out[$0].grade) < 1.5 && !out[$0].isSprint }
        guard let i = (flats.isEmpty ? Array(out.indices) : flats).max(by: { out[$0].length < out[$1].length }),
              out[i].length > 0 else { return out }
        out[i].grade = round2(out[i].grade - r / out[i].length * 100)
        return out
    }

    static func round2(_ x: Double) -> Double {
        let r = (x * 100).rounded() / 100
        return r == 0 ? 0 : r
    }

    // MARK: Editing

    /// Splits leg `i` in two at its middle, the same gradient on both.
    static func split(_ legs: [PlanLeg], at i: Int) -> [PlanLeg] {
        guard legs.indices.contains(i), legs[i].length >= 2 else { return legs }
        var out = legs
        let a = (legs[i].length / 2).rounded()
        var first = legs[i], second = legs[i]
        first.length = a
        second.length = legs[i].length - a
        second.name = nil
        out[i] = first
        out.insert(second, at: i + 1)
        return out
    }

    /// Joins leg `i` with the next: their lengths added, the gradient that keeps the same climb.
    static func join(_ legs: [PlanLeg], at i: Int) -> [PlanLeg] {
        guard legs.indices.contains(i), legs.indices.contains(i + 1) else { return legs }
        var out = legs
        let a = legs[i], b = legs[i + 1]
        var joined = a
        joined.length = a.length + b.length
        joined.grade = joined.length > 0 ? round2((a.rise + b.rise) / joined.length * 100) : 0
        joined.name = a.name ?? b.name
        joined.kind = a.isSprint || b.isSprint ? "sprint" : "road"
        out[i] = joined
        out.remove(at: i + 1)
        return out
    }

    /// Where each leg starts and ends, as fractions of the lap (for drawing it on the road).
    static func spans(_ legs: [PlanLeg]) -> [(from: Double, to: Double)] {
        let sum = total(legs)
        guard sum > 0 else { return legs.map { _ in (0, 0) } }
        var s = 0.0
        return legs.map { l in
            defer { s += l.length }
            return (s / sum, (s + l.length) / sum)
        }
    }
}
