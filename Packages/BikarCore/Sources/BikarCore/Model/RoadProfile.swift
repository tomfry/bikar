import Foundation

/// The height of one road along its length, every 5 m: the single source of every gradient in the game. The physics
/// (yours and the computer riders'), the trainer's target, the HUD's gradient, the profile strip and the 3D road all read
/// it, so the road you see, the effort the trainer asks for and the speed you go agree everywhere.
///
/// A map's road is a list of pieces of constant gradient (its legs). A real road doesn't change gradient in a step: it
/// eases from one to the next along a curve tens of metres long. So the heights are the pieces' exact rise, smoothed
/// twice with a 65 m running mean (a joint becomes a curve about 120 m long, steepest in the middle), and the gradient is
/// the slope over 20 m of that.
///
/// The smoothing reaches 80 m past each end, so it is told what road lies there (`before`, `after`): on a lap, the end
/// of the lap before the start line and its start after the finish; at a fork, the road you came along and the road
/// you rejoin. Without it the profile would bend at the ends, and the lap line would have a step of up to 0.8 m in the
/// road and a gradient up to 3% off what the physics uses.
public struct RoadProfile: Sendable, Hashable, Codable {
    /// A piece of road of constant gradient (percent).
    public struct Run: Sendable, Hashable, Codable {
        public var length: Double
        public var grade: Double
    }

    public static let step = 5.0
    /// How far the smoothing reaches beyond the road's ends.
    public static let reach = 80.0
    /// Samples kept past each end, so the gradient right at an end is still a 20 m slope.
    private static let margin = 4

    /// The road's length.
    public let length: Double
    /// A loop: past the end the road comes round to its start again (`elevation(at: length + s)` is `elevation(at: s)`
    /// plus the lap's rise, which is zero on a closed lap).
    public let isLoop: Bool
    /// Heights every `step` metres from `-margin` samples before the start to `margin` after the end.
    public let heights: [Double]
    /// A loop's net rise over one lap.
    public let rise: Double

    /// The road made of `runs`, with `before` and `after` the road beyond each end (nil: the road carries on at its
    /// first or last gradient). A loop finds its own: the end of the lap before the start, its start after the end.
    public init(_ runs: [Run], loop: Bool = false, before: [Run]? = nil, after: [Run]? = nil) {
        let total = runs.reduce(0) { $0 + $1.length }
        length = total
        isLoop = loop
        rise = runs.reduce(0) { $0 + $1.grade / 100 * $1.length }
        let step = Self.step
        let pad = Int((Self.reach / step).rounded(.up))
        let lead = loop ? Self.tail(of: runs, Self.reach) : before.map { Self.tail(of: $0, Self.reach) }
            ?? [Run(length: Self.reach, grade: runs.first?.grade ?? 0)]
        let trail = loop ? Self.head(of: runs, Self.reach) : after.map { Self.head(of: $0, Self.reach) }
            ?? [Run(length: Self.reach, grade: runs.last?.grade ?? 0)]
        let leadLength = lead.reduce(0) { $0 + $1.length }
        let all = lead + runs + trail
        // Exact rise at each sample, from `pad` samples before the start to `pad` after the last.
        let count = Int((total / step).rounded(.up)) + 1
        var raw = [Double](repeating: 0, count: count + 2 * pad)
        var k = 0, at = 0.0, h = 0.0
        for i in raw.indices {
            let x = leadLength + Double(i - pad) * step
            while k < all.count - 1 && x >= at + all[k].length { h += all[k].grade / 100 * all[k].length; at += all[k].length; k += 1 }
            raw[i] = h + all[k].grade / 100 * (x - at)
        }
        // Twice a 65 m running mean (13 samples).
        var smooth = raw
        for _ in 0..<2 {
            var prefix = [0.0]
            prefix.reserveCapacity(smooth.count + 1)
            for v in smooth { prefix.append(prefix[prefix.count - 1] + v) }
            let r = 6, n = smooth.count
            for i in 0..<n {
                let a = max(0, i - r), b = min(n - 1, i + r)
                smooth[i] = (prefix[b + 1] - prefix[a]) / Double(b - a + 1)
            }
        }
        // Keep the road and a margin either side, measured from the height at the start.
        let m = Self.margin
        let cut = Array(smooth[(pad - m)..<(pad + count + m)])
        let base = cut[m]
        heights = cut.map { $0 - base }
    }

    /// A profile from heights already worked out (every `step` metres from the start, with `margin` samples either side).
    private init(length: Double, heights: [Double], loop: Bool, rise: Double) {
        self.length = length
        self.heights = heights
        self.isLoop = loop
        self.rise = rise
    }

    /// The last `metres` of a road.
    private static func tail(of runs: [Run], _ metres: Double) -> [Run] {
        var out: [Run] = [], need = metres
        for r in runs.reversed() where need > 0 {
            let l = min(r.length, need)
            out.insert(Run(length: l, grade: r.grade), at: 0)
            need -= l
        }
        if need > 0 { out.insert(Run(length: need, grade: out.first?.grade ?? 0), at: 0) }
        return out
    }

    /// The first `metres` of a road.
    private static func head(of runs: [Run], _ metres: Double) -> [Run] {
        var out: [Run] = [], need = metres
        for r in runs where need > 0 {
            let l = min(r.length, need)
            out.append(Run(length: l, grade: r.grade))
            need -= l
        }
        if need > 0 { out.append(Run(length: need, grade: out.last?.grade ?? 0)) }
        return out
    }

    // MARK: Reading

    /// Height at `s` metres along the road, relative to its start. A loop wraps round; anything else carries on past
    /// its ends at its end gradients.
    public func elevation(at s: Double) -> Double {
        var x = s, laps = 0.0
        if isLoop, length > 0 {
            laps = (x / length).rounded(.down)
            x -= laps * length
        }
        let m = Double(Self.margin)
        let f = x / Self.step + m
        let last = Double(heights.count - 1)
        if f <= 0 { return heights[0] + (heights[1] - heights[0]) * f + laps * rise }
        if f >= last { return heights[heights.count - 1] + (heights[heights.count - 1] - heights[heights.count - 2]) * (f - last) + laps * rise }
        let i = Int(f)
        let t = f - Double(i)
        return heights[i] + (heights[i + 1] - heights[i]) * t + laps * rise
    }

    /// Gradient (percent) at `s`: the slope over the 20 m round it.
    public func grade(at s: Double) -> Double {
        (elevation(at: s + Self.halfSpan) - elevation(at: s - Self.halfSpan)) / (2 * Self.halfSpan) * 100
    }

    /// Half the span a gradient is measured over.
    public static let halfSpan = 10.0

    // MARK: Forks

    /// The other road at a fork: `runs`, from the main road at its junction (`main`, at `start`) back onto it at
    /// `rejoin`, in the main road's datum. Beyond its ends it *is* the main road (the road you came along, the road you
    /// rejoin). At each junction it leaves the main road at the main road's height and gradient, so neither the 3D road
    /// nor the physics has a step or a kink there: the two profiles are each rounded with their own road beyond the
    /// junction, so they differ there by a few tenths of a metre and up to 2% of gradient, and that difference is eased
    /// out over the branch's first and last 150 m (heights by a smoothstep, the gradient by a gentle cubic).
    public static func branch(_ runs: [Run], main mainRuns: [Run], profile main: RoadProfile, start: Double, rejoin: Double) -> RoadProfile {
        let before = Self.runs(mainRuns, from: start - Self.reach, to: start)
        let after = Self.runs(mainRuns, from: rejoin, to: rejoin + Self.reach)
        let own = RoadProfile(runs, before: before, after: after)
        let length = own.length
        let base = main.elevation(at: start)
        let e1 = main.elevation(at: rejoin) - (own.elevation(at: length) + base)
        // Gradient (as a fraction) each road has at the junctions.
        let d0 = (main.grade(at: start) - own.grade(at: 0)) / 100
        let d1 = (main.grade(at: rejoin) - own.grade(at: length)) / 100
        let r = min(150, length / 2)
        /// A bump that starts with slope 1 and settles to nothing, flat, at `r`.
        func lean(_ x: Double) -> Double { x <= 0 || x >= r ? 0 : x * (1 - x / r) * (1 - x / r) }
        let m = Self.margin
        let count = own.heights.count
        let h = (0..<count).map { i -> Double in
            let s = Double(i - m) * Self.step
            if s < 0 { return main.elevation(at: start + s) }
            if s > length { return main.elevation(at: rejoin + (s - length)) }
            return own.heights[i] + base + e1 * (1 - smooth01((length - s) / 150)) + d0 * lean(s) - d1 * lean(length - s)
        }
        return RoadProfile(length: length, heights: h, loop: false, rise: 0)
    }

    /// The runs of a loop of road between two distances along it (wrapping round).
    public static func runs(_ runs: [Run], from a: Double, to b: Double) -> [Run] {
        guard b > a, !runs.isEmpty else { return [] }
        var out: [Run] = []
        var x = a
        let total = runs.reduce(0) { $0 + $1.length }
        while x < b - 1e-9 {
            var m = total > 0 ? x.truncatingRemainder(dividingBy: total) : 0
            if m < 0 { m += total }
            var at = 0.0
            var i = 0
            while i < runs.count - 1 && at + runs[i].length <= m + 1e-9 { at += runs[i].length; i += 1 }
            let piece = min(at + runs[i].length - m, b - x)
            guard piece > 1e-9 else { x += 1e-6; continue }
            out.append(Run(length: piece, grade: runs[i].grade))
            x += piece
        }
        return out
    }
}

/// The roads of a set map as ridden: the main road round the lap and each fork's other road, with their profiles.
/// Every course on the map reads its heights and gradients from here, so a ride, the lap the multiplayer riders share
/// and the 3D road are one road.
public struct LapRoad: Sendable, Hashable, Codable {
    /// The lap's length.
    public let length: Double
    public let main: RoadProfile
    /// Each fork's other road, by the lap's fork id (0..<forkCount).
    public let branches: [Int: RoadProfile]
    public let forkCount: Int

    /// The profile of a road: -1 the main road, otherwise a fork's id (a course's copies of a fork, one per lap, are
    /// numbered on from the lap's own: id modulo the lap's fork count).
    public func profile(_ line: Int) -> RoadProfile {
        guard line >= 0, forkCount > 0 else { return main }
        return branches[line % forkCount] ?? main
    }

    /// Height at `s` metres along a road, in the main road's datum (0 at the start line).
    public func elevation(line: Int, s: Double) -> Double { profile(line).elevation(at: s) }
}
