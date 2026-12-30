import Foundation

/// Where riders go across the road, so a bunch rides like one: on a wheel or alongside, two or three abreast, nobody
/// inside anybody and nobody off the road.
///
/// Riders are seated from the front of the bunch back. Each takes the free spot nearest where it wants to be (its
/// own line, or the wheel just ahead of it, a little to the sheltered side in a crosswind, which makes echelons).
/// A spot is free if no rider already seated is alongside it (within a bike's length along the road and a pair of
/// shoulders across), and none is just ahead that it's closing on: a faster rider pulls out into the nearest gap
/// in good time, passes, and tucks back in.
///
/// Riders placed by someone else (other people's phones place their own riders) are `fixed`: seated first, where
/// they are, and ridden round. The layout is a pure function: the same riders give the same spots on every device.
public enum BunchLayout {
    public struct Rider: Sendable {
        /// Metres along the road: any origin, the same for everyone.
        public var along: Double
        /// Metres across the road from the middle (+ right), where the rider is now.
        public var across: Float
        /// Where it would ride with nobody in the way.
        public var wants: Float
        public var speed: Double
        /// It sits on the wheel just ahead when there is one.
        public var follows = true
        /// Placed elsewhere: it stays where it is, and the rest ride round it.
        public var fixed = false
        /// It holds its line and the rest make way, the riders it's catching too (you, in a solo ride).
        public var priority = false
        /// The line it's riding or already moving to (`SteadyLine`), kept while there's room on it.
        public var holding: Float?

        public init(along: Double, across: Float, wants: Float, speed: Double, follows: Bool = true, fixed: Bool = false,
                    priority: Bool = false, holding: Float? = nil) {
            self.along = along
            self.across = across
            self.wants = wants
            self.speed = speed
            self.follows = follows
            self.fixed = fixed
            self.priority = priority
            self.holding = holding
        }
    }

    /// Where a rider would go, and whether the line it's holding still has room.
    public struct Spot: Sendable {
        public var across: Float
        public var clear: Bool
    }

    /// A bike's length and a little: riders nearer than this along the road are side by side.
    public static let length = 2.0
    /// Shoulder to shoulder: the least room across the road between riders side by side.
    public static let width: Float = 0.8
    /// How far behind a wheel counts as on it.
    public static let wheelReach = 6.0
    /// Seconds of closing speed a rider looks ahead to pull out in time.
    public static let lookAhead = 2.5

    /// Where each rider heads for across the road, in the order given. `half`: how far from the middle a rider can
    /// ride; `shelter`: how far to the side of a wheel its follower sits (the crosswind's lee, + right).
    public static func targets(_ riders: [Rider], half: Float, shelter: Float = 0) -> [Float] {
        plan(riders, half: half, shelter: shelter).map(\.across)
    }

    /// `targets`, and whether each rider's held line is still clear. A rider whose line is clear is ridden round where
    /// it is, not where it would rather be.
    public static func plan(_ riders: [Rider], half: Float, shelter: Float = 0) -> [Spot] {
        var out = riders.map { Spot(across: $0.across, clear: true) }
        var seated: [(along: Double, across: Float, speed: Double, priority: Bool)] = []
        for r in riders where r.fixed || r.priority { seated.append((r.along, r.across, r.speed, r.priority)) }
        let order = riders.indices.filter { !riders[$0].fixed && !riders[$0].priority }.sorted { a, b in
            riders[a].along != riders[b].along ? riders[a].along > riders[b].along : a < b
        }
        for i in order {
            let r = riders[i]
            // The spot it wants: the wheel just ahead (if it follows one, and isn't closing on it), or its own line.
            var want = r.wants
            if r.follows, let wheel = seated.filter({ $0.along - r.along >= length && $0.along - r.along < wheelReach })
                .min(by: { $0.along < $1.along }), r.speed - wheel.speed < 0.3 {
                want = wheel.across + shelter
            }
            // Who's in the way: anyone alongside, and anyone just ahead it's closing on.
            let blockers = seated.filter { s in
                let gap = s.along - r.along
                if abs(gap) < length { return true }
                let closing = r.speed - s.speed
                if s.priority, gap < 0 { return closing < -0.3 && -gap < min(length - closing * lookAhead, 16) }
                return gap > 0 && closing > 0.3 && gap < min(length + closing * lookAhead, 16)
            }.map(\.across)
            let spot = nearestFree(to: want, now: r.across, blockers: blockers, half: half)
            let clear = r.holding.map { h in abs(h) <= half + 0.001 && blockers.allSatisfy { abs(h - $0) >= width - 0.05 } } ?? false
            out[i] = Spot(across: spot, clear: clear)
            seated.append((r.along, clear ? r.holding ?? spot : spot, r.speed, false))
        }
        return out
    }

    /// The point within ±`half` nearest `want` that's at least `width` from every blocker; among equals, the one
    /// nearest where the rider is now (so riders don't flick from side to side). If the road's full, `want`.
    public static func nearestFree(to want: Float, now: Float, blockers: [Float], half: Float) -> Float {
        let w = max(-half, min(half, want))
        func free(_ x: Float) -> Bool { abs(x) <= half + 0.001 && blockers.allSatisfy { abs(x - $0) >= width - 0.001 } }
        if free(w) { return w }
        var candidates: [Float] = [-half, half]
        for b in blockers { candidates += [b - width, b + width] }
        let ok = candidates.filter(free)
        guard !ok.isEmpty else { return w }
        return ok.min { a, b in
            let da = abs(a - w), db = abs(b - w)
            return abs(da - db) > 0.05 ? da < db : abs(a - now) < abs(b - now)
        }!
    }
}

/// A rider's line across the road, ridden as a bike is: held while there's room on it, and changed by steering, never by
/// sliding sideways. A bunch's gaps open and close many times a second (`BunchLayout`); a rider following them as they
/// come would sweep from side to side.
public struct SteadyLine: Sendable {
    /// Where the rider is (metres from the middle, + right).
    public private(set) var across: Float
    /// The line they're riding, or moving to.
    public private(set) var goal: Float
    /// How fast they're moving across (m/s, + right).
    public private(set) var drift: Float = 0
    private var idea: Float
    private var since = 0.0

    /// Seconds a better line has to last before a rider with room where they are takes it, and one without.
    public static let patience = 3.0, reaction = 0.25
    /// The most sideways: this share of the speed along the road (about 6 degrees of steering), and never more than `fastest`.
    public static let steer: Float = 0.1, fastest: Float = 0.8
    /// How quickly a move across starts and ends (m/s per second).
    public static let ease: Float = 0.8

    public init(at across: Float) {
        self.across = across
        goal = across
        idea = across
    }

    /// Rides the line it's led along (metres from the middle), moving as it does.
    mutating func follow(_ line: Float, dt: Double) {
        let h = Float(max(dt, 1e-4)), step = ((line - across) * (1 - exp(-h * 8))).clamped(-0.35 * h, 0.35 * h)
        across += step
        drift = step / h
        make(for: line)
    }

    /// Makes for `line` from now on, however near it is.
    mutating func make(for line: Float) {
        goal = line
        idea = line
        since = 0
    }

    /// `now`: the rider chose the line (steering, or an attack), so there's no waiting.
    /// `fastest`: the most sideways, for a move there's no hurry about.
    public mutating func ride(to spot: BunchLayout.Spot, speed: Double, now: Bool = false, fastest: Float = Self.fastest, dt: Double) {
        if abs(spot.across - idea) > 0.3 {
            idea = spot.across
            since = 0
        }
        since += dt
        if abs(idea - goal) > 0.3, now || since >= (spot.clear ? Self.patience : Self.reaction) { goal = idea }
        // In short steps, so a slow tick moves a rider as a fast one does.
        var left = Float(min(max(dt, 0), 2))
        let most = min(Float(max(speed, 0)) * Self.steer, fastest)
        while left > 0 {
            let h = min(left, 0.05)
            left -= h
            let want = max(-most, min(most, (goal - across) * 0.9))
            drift += max(-Self.ease * h, min(Self.ease * h, want - drift))
            drift = max(-most, min(most, drift))
            across += drift * h
        }
    }
}

/// Where the riders of a solo ride are drawn across the road: a bunch round you, as one really rides. Drawing only: how far along the
/// road each is, their drafting and their results are the ride's, and don't know about it.
///
/// The more riders there are round one, the wider they spread, up to five abreast, shoulder to shoulder with their wheels
/// staggered; strung out, or up a steep climb, they come down to one or two lines, each on a wheel. Everybody holds the
/// line they have. They leave it only for a rider in their way (one alongside, or one they're catching), or, one or two at a time
/// and slowly, because the bunch has drawn in and left them out on their own. You never move: the rest ride round you.
public struct RidingBunch: Sendable {
    public struct Rider: Sendable {
        /// Metres along the road.
        public var along: Double
        public var speed: Double
        /// The line they ride in a bunch that keeps its places (`RideCompany`), metres from the road's middle; nil for wherever there's room.
        public var home: Float?
        public init(along: Double, speed: Double, home: Float? = nil) {
            self.along = along
            self.speed = speed
            self.home = home
        }
    }

    /// The most from the road's middle anyone rides: well inside the edge line.
    public static let half: Float = 3.5
    /// From one rider's middle to the next's, shoulder to shoulder; a tight squeeze; and the least there may be before one makes way.
    public static let abreast: Float = 0.72, squeeze: Float = 0.55, touching: Float = 0.49
    /// Between lines of a bunch.
    static let row: Float = 0.78
    /// Riders nearer than this along the road are side by side (a bike is 1.7 m).
    public static let length = 1.95
    /// The most sideways (m/s): out of somebody's way, and for room to spare.
    public static let quick: Float = 0.6, gentle: Float = 0.25
    /// Seconds a rider rides out on their own before they come in, and between one who does and the next.
    static let patience = 6.0, apart = 2.0
    /// Seconds a rider keeps to a new line, whatever comes.
    static let settle = 1.5

    /// Each of the others' lines, in the order they were given.
    public private(set) var lines: [SteadyLine] = []
    private var last: [Double] = [], pace: [Double] = []
    /// How many ride round each (smoothed), and how long each has been out of the bunch.
    private var round: [Float] = [], lonely: [Double] = []
    /// The place a rider in somebody's way would take, if there were room beside them: those who are there move over.
    private var boxed: [Float?] = []
    /// How long each has had its line.
    private var held: [Double] = []
    private var sinceMove = 0.0

    public init() {}

    /// A number of each rider's own, −1…1: nobody rides to a ruler.
    private static func own(_ i: Int) -> Float { let x = Float(i + 1) * 0.618_034; return (x - x.rounded(.down)) * 2 - 1 }

    /// How far either side of its middle the bunch reaches, with `n` riders within a few metres.
    static func reach(_ n: Float, grade: Double) -> Float {
        let most: Float = grade > 9 ? 1 : grade > 6 ? 2 : 5
        return (min(max(n / 2.2, 1), most) - 1) / 2 * row
    }

    /// Moves everyone on by `dt`; the first time, or with a different number of riders, puts them straight in place.
    /// `lane`: yours, metres from the road's middle (+ right). `grade`: the road's, in percent.
    public mutating func ride(you: Rider, at lane: Float, others: [Rider], grade: Double, moving: Bool = true, dt: Double) {
        let n = others.count
        /// Riders round this one, along the road.
        func crowd(_ i: Int) -> Float {
            var k: Float = abs(you.along - others[i].along) < 7 ? 1 : 0
            for o in others where abs(o.along - others[i].along) < 7 { k += 1 }
            return k
        }
        // The bunch's middle: yours, and in towards the road's.
        let middle = lane * 0.4
        if lines.count != n {
            round = others.indices.map(crowd)
            lonely = [Double](repeating: 0, count: n)
            boxed = [Float?](repeating: nil, count: n)
            held = [Double](repeating: 60, count: n)
            last = others.map(\.along)
            pace = others.map(\.speed)
            lines = seats(you, lane, others, grade: grade, middle: middle).map { SteadyLine(at: $0) }
            return
        }
        guard moving, dt > 0 else { return }
        sinceMove += dt
        let ease = Float(1 - exp(-dt / 6)), quickly = 1 - exp(-dt / 0.6)
        for i in others.indices {
            round[i] += (crowd(i) - round[i]) * ease
            // How fast they really come and go: a formation's riders drift along it whatever their speed says.
            let v = (others[i].along - last[i]) / dt
            if abs(v - others[i].speed) < 6 { pace[i] += (v - pace[i]) * quickly } else { pace[i] = others[i].speed }
            last[i] = others[i].along
        }
        let order = others.indices.sorted { others[$0].along != others[$1].along ? others[$0].along > others[$1].along : $0 < $1 }
        for (place, i) in order.enumerated() {
            let me = others[i], goal = lines[i].goal, at = lines[i].across
            held[i] += dt
            if let home = me.home, abs(at - home) < 0.12 {
                // On their own line, which keeps clear of everyone else's (`RideCompany`): they ride along it.
                lines[i].follow(home, dt: dt)
                boxed[i] = nil
                lonely[i] = 0
                continue
            }
            // Whose lines they keep off: yours, always, in good time; and those of whoever's ahead of them, alongside or caught soon.
            var near: [Float] = []
            // Those they don't go through to a place beyond.
            var beside: [Float] = []
            let closing = me.along < you.along ? pace[i] - you.speed : you.speed - pace[i]
            if abs(you.along - me.along) < Self.length + max(closing, 0) * 5 + 0.3 {
                near.append(lane)
                beside.append(lane)
            }
            for j in order[..<place] {
                let gap = others[j].along - me.along, closing = pace[i] - pace[j]
                if gap < Self.length || (closing > 0.15 && gap < min(Self.length + closing * 3, 14)) { near.append(lines[j].goal) }
                // (One still on their way across is in the way where they are, too.)
                if gap < Self.length, abs(lines[j].goal - lines[j].across) > 0.2, abs(lines[j].across - goal) >= Self.touching { near.append(lines[j].across) }
            }
            for j in others.indices where j != i && abs(others[j].along - me.along) < Self.length {
                if let wants = boxed[j] { near.append(wants) }
                beside.append(lines[j].across)
            }
            if held[i] < Self.settle {
                // Just moved: they see it through.
            } else if near.contains(where: { abs($0 - goal) < Self.touching }) {
                let round = beside + near.filter { abs($0 - at) > 0.2 }
                let to = Self.free(near: goal, now: at, near, round) ?? Self.free(near: goal, now: at, near, round, abreast: Self.squeeze)
                    ?? Self.free(near: goal, now: at, near, beside) ?? Self.free(near: goal, now: at, near, beside, abreast: Self.squeeze)
                if let to {
                    lines[i].make(for: to)
                    lonely[i] = 0
                    held[i] = 0
                }
                boxed[i] = to != nil ? nil : Self.free(near: goal, now: at, near.filter { abs($0 - goal) < Self.touching })
            } else {
                boxed[i] = nil
                if let home = me.home {
                    // Off their own line since somebody was in the way of it: back to it, in their own time, one after another.
                    lonely[i] = abs(goal - home) > 0.05 ? lonely[i] + dt : 0
                    if lonely[i] > Self.patience + Double(2 + 2 * Self.own(i)), sinceMove > Self.apart {
                        if let to = Self.free(near: home, now: at, near, beside), abs(to - home) < abs(goal - home) - 0.04 {
                            lines[i].make(for: to)
                            sinceMove = 0
                        }
                        lonely[i] = 0
                    }
                    lines[i].ride(to: .init(across: lines[i].goal, clear: true), speed: me.speed, fastest: near.isEmpty ? Self.gentle : Self.quick, dt: dt)
                    continue
                }
                // Out beyond the bunch as it is now: back in to its edge, in their own time, when nobody else is moving.
                let reach = Self.reach(round[i], grade: grade)
                lonely[i] = abs(goal - middle) - reach > 0.8 ? lonely[i] + dt : 0
                if lonely[i] > Self.patience + Double(2 + 2 * Self.own(i)), sinceMove > Self.apart {
                    let edge = middle + (goal > middle ? reach : -reach) + Self.own(i) * 0.15
                    if let to = Self.free(near: edge, now: at, near, beside), abs(to - middle) < abs(goal - middle) - 0.5 {
                        lines[i].make(for: to)
                        sinceMove = 0
                    }
                    lonely[i] = 0
                }
            }
            lines[i].ride(to: .init(across: lines[i].goal, clear: true), speed: me.speed, fastest: near.isEmpty ? Self.gentle : Self.quick, dt: dt)
        }
    }

    /// The place nearest `want` that's shoulder to shoulder or more with everyone in `near`, and not past anyone in `beside`; nil
    /// if there's none.
    private static func free(near want: Float, now: Float, _ near: [Float], _ beside: [Float] = [], abreast: Float = Self.abreast) -> Float? {
        let half = Self.half
        var best: Float?, away = Float.infinity
        for x in [min(max(want, -half), half), -half, half] + near.flatMap({ [$0 - abreast, $0 + abreast] })
        where abs(x) <= half + 0.001 && near.allSatisfy({ abs(x - $0) >= abreast - 0.001 }) && !beside.contains(where: { ($0 - now) * ($0 - x) < 0 }) {
            let d = abs(x - want) + 0.2 * abs(x - now)
            if d < away { away = d; best = x }
        }
        return best
    }

    /// Everyone's place to begin with: from the front back, each where the bunch round them has room, not behind you
    /// where the camera is; closer together where they'd be too many abreast for the road (all on one line at a race's start).
    private func seats(_ you: Rider, _ lane: Float, _ others: [Rider], grade: Double, middle: Float) -> [Float] {
        // Where in the bunch's width each comes, over and over: never next to the one before.
        let turn: [Float] = [0.55, -0.9, 0.05, 1, -0.45, 0.75, -0.7, 0.3, -1, 0.95, -0.2]
        let order = others.indices.sorted { others[$0].along != others[$1].along ? others[$0].along > others[$1].along : $0 < $1 }
        var out = [Float](repeating: 0, count: others.count)
        for width in [Self.abreast, 0.62, 0.55, 0.5, 0.45, 0.4, 0.3, 0.2, 0.1] as [Float] {
            var seated: [(along: Double, across: Float)] = [(you.along, lane)], fits = true
            // Squeezed up, places as even as a start's lanes, counted from yours, so none's lost between two riders.
            let lanes = (-80...80).map { lane + Float($0) * width }.filter { abs($0) <= Self.half + 0.001 }
            for (k, i) in order.enumerated() {
                let near = seated.filter { abs($0.along - others[i].along) < Self.length }.map(\.across)
                var want = middle + Self.reach(round[i], grade: grade) * turn[k % turn.count] + Self.own(i) * 0.12
                let back = you.along - others[i].along
                if let home = others[i].home {
                    want = home
                } else if back > 0, back < 9, abs(want - lane) < 1.2 { want = lane + (want > lane ? 1.2 : -1.2) }
                let x = width == Self.abreast ? Self.free(near: want, now: want, near)
                    : lanes.filter { l in near.allSatisfy { abs(l - $0) > width - 0.01 } }.min { abs($0 - want) < abs($1 - want) }
                guard let x else { fits = false; break }
                out[i] = x
                seated.append((others[i].along, x))
            }
            if fits { break }
        }
        return out
    }
}
