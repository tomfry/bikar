import Foundation

/// The riders with you when you Just ride: a small bunch in two loose lines either side of yours, most of them within a dozen
/// metres and some of those ahead of you, where you can see them past you. Never in a race, a workout or a ride with other people.
///
/// They ride in places, no two pairs alike and none the same from ride to ride. Every minute or three one move is made up the
/// road: the front of a line peels off, drifts back outside it and falls in again while the rest move up, so whoever's round you
/// changes over a ride. Nobody's ever in your own line, so a move, or the whole bunch coming by, never crosses you.
///
/// They have legs of their own, all together. They ride as hard as you do between a soft pedal and what they've got, so in
/// ordinary riding the bunch stays round you. Ride harder than that for long enough and they drop back; ride easier, or stop
/// pedalling on the flat, and they go up the road without you. Either way they come together again once they can.
public struct RideCompany: Sendable {
    public struct Place: Sendable, Equatable {
        /// Metres ahead of you (behind, if negative).
        public var ahead: Double
        /// Metres to the right of your line (to the left, if negative).
        public var across: Double
    }

    /// Riders changing places: the first, from the front of a line, drops back to the last's place, and the others each move up one.
    struct Move: Sendable {
        /// The places, front first, and who set off from each.
        var places: [Int], riders: [Int]
        /// How far out the one dropping back goes.
        var outside: Double
        var t = 0.0, lasts: Double
    }

    /// How much each drifts to and fro on their place (metres either way).
    static let sway = 0.3
    /// Shoulder to shoulder and a little: the room left between a rider dropping back and the line they pass (metres).
    static let room = 0.8
    /// Seconds from one move to the next, and that a move sideways takes at each end of one.
    static let between = 60.0...180.0, sideways = 5.0
    /// The furthest anyone goes sideways at either end of a move (metres): with `sideways`, never faster than 0.35 m/s.
    static let furthestAcross = 1.15
    /// How much longer the bunch is on a climb than on the flat.
    static let strung = 0.35
    /// Seconds from the start line until those behind you have dropped into place.
    static let gather = 20.0
    /// The furthest they get from you, ahead or behind (metres): there they wait.
    public static let furthest = 150.0
    /// Within this of their places they're round you (metres).
    static let together = 15.0
    /// Their legs, as shares of your threshold: the least they ride at on the flat, their own threshold, a dig above it, and
    /// what's left when they're spent.
    public static let least = 0.35, threshold = 1.1, most = 1.5, spent = 1.0

    /// The bunch's places, and which rider is in each.
    public private(set) var places: [Place]
    public private(set) var holds: [Int]
    /// The places changing hands.
    private(set) var move: Move?
    /// How far the bunch has gone up the road from its place round you (metres; dropped back, if negative).
    public private(set) var gap = 0.0
    public private(set) var speed = 0.0
    /// The most of them within a dozen metres of you: fewer where the picture has to be cheaper.
    public private(set) var near: Int
    /// Where each rider is, in the bots' order.
    private var now: [Place]
    private let seed: UInt64
    private var dice: SeededRNG
    private var nextMove: Double
    /// How strung out the bunch is: 1 on the flat.
    private var length = 1.0
    private var legs: WPrimeBalance
    private var tired = false
    private var effort: Double?

    /// `seed`: a ride's own, for its places and moves. `order`: another, for who starts in which place (without it, as they're
    /// listed), so it isn't always the same rider beside you.
    public init(riders: Int, near: Int = 8, ftp: Double, seed: UInt64 = 0, order: UInt64? = nil) {
        self.near = near
        self.seed = seed
        places = Self.places(riders, near: near, seed: seed)
        holds = Array(0..<riders)
        now = places
        if let order {
            var dice = SeededRNG(seed: order)
            holds.shuffle(using: &dice)
            for (p, i) in holds.enumerated() { now[i] = places[p] }
        }
        dice = SeededRNG(seed: seed)
        nextMove = Double.random(in: Self.between, using: &dice)
        legs = WPrimeBalance(ftp: ftp * Self.threshold)
    }

    /// How far ahead of you the wheel you follow is (metres): what gives the shelter you'd have on average from the
    /// same number of riders coming and going (10% off the air's drag with 2 to 4 of them, 16% with 5 to 7, 19% with
    /// more). One rider alone keeps you company alongside and shelters nobody.
    public static func wheelAhead(_ riders: Int) -> Double { riders < 5 ? 6.66 : riders < 8 ? 5.2 : 4.63 }

    /// Where the shelter comes from: the wheel you'd follow, wherever its rider is in changing places, so it's steady. Metres ahead.
    public var shelter: Double? { places.count > 1 ? Self.wheelAhead(places.count) + gap : nil }

    static func places(_ riders: Int, near: Int, seed: UInt64) -> [Place] {
        let w = wheelAhead(riders)
        // From the camera behind you, each of those just ahead shows in a gap of its own: past you, and past one another.
        let beside = Place(ahead: -0.6, across: -1.1), first = Place(ahead: w, across: 0.82), second = Place(ahead: w + 0.9, across: -1.28)
        let third = Place(ahead: w + 3.1, across: 1.7), fourth = Place(ahead: w + 4.6, across: -1.02), fifth = Place(ahead: w + 6.6, across: 1.35)
        let back = Place(ahead: -8.2, across: -1.2), last = Place(ahead: -10.9, across: 0.95)
        // (With few of them close by, nobody's alongside: that's the rider nearest the camera, and the dearest to draw.)
        let close = riders == 1 ? [beside] : near >= 8 ? [beside, first, second, third, fourth, back, fifth, last]
            : near >= 6 ? [beside, first, second, third, fourth, back] : [first, second, back, last]
        // The rest up the road, and two behind.
        let rest = [Place(ahead: 17.6, across: -1.2), Place(ahead: -18.4, across: 1.1), Place(ahead: 20.9, across: 1.2), Place(ahead: 24.3, across: -1),
                    Place(ahead: -22.3, across: -1.1), Place(ahead: 28.2, across: 1), Place(ahead: 31.6, across: -1.2), Place(ahead: 35.4, across: 1.1)]
        var all = close + rest
        while all.count < riders { all.append(Place(ahead: all[all.count - 1].ahead + 3.3, across: all.count % 2 == 0 ? -1.1 : 1.1)) }
        // This ride's own: a little nearer or further than the last one's, and those further off a little more.
        var dice = SeededRNG(seed: seed &+ 101)
        return all.prefix(riders).enumerated().map { i, p in
            let far = i >= close.count, on = Double.random(in: -1...1, using: &dice), over = Double.random(in: -1...1, using: &dice)
            return Place(ahead: p.ahead + on * (far ? 0.6 : p == first || p == beside ? 0.2 : 0.35), across: p.across + over * (far ? 0.25 : 0.05))
        }
    }

    /// Fewer or more of them close by. Before the start they're simply there; on the road they ride to their new places.
    public mutating func keep(near: Int, atOnce: Bool) {
        guard near != self.near else { return }
        self.near = near
        finishMove()
        places = Self.places(places.count, near: near, seed: seed)
        if atOnce { for (p, i) in holds.enumerated() { now[i] = places[p] } }
    }

    /// The bunch rides on for `dt` seconds beside you. `drag`: the air's on you, the draft and all; `grade`: the road's where the
    /// bunch is; `you`: your speed before and after the same `dt`. `straight`: no sharp bend for the next quarter of a minute (asked
    /// only when a move is due).
    public mutating func ride(you: (was: Double, now: Double), power: Double, ftp: Double, mass: Double, drag: Double, grade: Double,
                              braking: Bool, straight: @autoclosure () -> Bool = true, dt: Double) {
        // You're setting off, or have just stopped and gone again: they wait for you.
        if you.was <= 0 { speed = 0 }
        let steady = effort.map { $0 + (power - $0) * (1 - exp(-dt / 5)) } ?? power
        effort = steady
        // A short surge carries them along: it's the last few seconds' effort that counts. Off the back or the front they work to
        // come together, without hurrying.
        let help = (-gap * 6 - (speed - you.was) * 60).clamped(-0.25 * ftp, 0.25 * ftp)
        let least = Self.least * ftp * interpolate(grade, [(-3, 0), (0, 1)])
        let limits = least...((tired ? Self.spent : Self.most) * ftp)
        let theirs = max(power - steady + (steady + help).clamped(limits.lowerBound, limits.upperBound), 0)
        legs.cp = max(ftp, 50) * Self.threshold
        legs.update(power: theirs, dt: dt)
        if legs.fraction < 0.05 { tired = true } else if legs.fraction > 0.5 { tired = false }
        if abs(gap) < Self.together, abs(speed - you.now) < 1.5, limits.contains(steady) {
            // Round you and within their legs: they hold their places, easing onto them if they're a little off.
            let ease = you.now + (-gap * 0.2).clamped(-1, 1)
            speed = abs(gap) < 0.01 ? ease : speed + (ease - speed) * (1 - exp(-dt / 0.6))
        } else {
            // Round you, they've your shelter; away from you, their own.
            let air = abs(gap) < 1 ? drag : Drafting.factor(gap: Self.wheelAhead(places.count))
            speed = Physics.step(v: speed, power: theirs, grade: grade, mass: mass, dt: dt, drag: air)
            if braking { speed = max(speed - 3.5 * dt, 0) }
        }
        gap += (speed - you.now) * dt
        if abs(gap) > Self.furthest {
            gap = gap.clamped(-Self.furthest, Self.furthest)
            speed = you.now
        }
        length += ((1 + Self.strung * interpolate(grade, [(3, 0), (6, 1)])) - length) * (1 - exp(-dt / 12))
        changePlaces(straight, dt: dt)
        for (p, i) in holds.enumerated() where move?.riders.contains(i) != true {
            let to = spot(p)
            now[i].ahead += (to.ahead - now[i].ahead).clamped(-0.5 * dt, 0.5 * dt)
            now[i].across += (to.across - now[i].across).clamped(-0.3 * dt, 0.3 * dt)
        }
    }

    /// A place as it is now: further from the wheel you follow, and from you, the more the bunch is strung out.
    private func spot(_ p: Int) -> Place {
        var at = places[p]
        let w = Self.wheelAhead(places.count)
        at.ahead = at.ahead > w ? w + (at.ahead - w) * length : at.ahead < -2 ? at.ahead * length : at.ahead
        return at
    }

    private mutating func changePlaces(_ straight: () -> Bool, dt: Double) {
        if var m = move {
            m.t += dt
            move = m
            let front = spot(m.places[0]), back = spot(m.places[m.places.count - 1])
            func eased(_ from: Double, _ to: Double) -> Double { let x = ((m.t - from) / (to - from)).clamped(0, 1); return x * x * (3 - 2 * x) }
            let along = eased(2, m.lasts - 3)
            // Out, back past the line, and in behind it.
            let out = front.across + (m.outside - front.across) * eased(0, Self.sideways)
            now[m.riders[0]] = Place(ahead: front.ahead + (back.ahead - front.ahead) * along,
                                     across: out + (back.across - m.outside) * eased(m.lasts - Self.sideways, m.lasts))
            for k in 1..<m.riders.count {
                let from = spot(m.places[k]), to = spot(m.places[k - 1])
                now[m.riders[k]] = Place(ahead: from.ahead + (to.ahead - from.ahead) * along,
                                         across: from.across + (to.across - from.across) * eased(m.lasts - Self.sideways, m.lasts))
            }
            if m.t >= m.lasts { finishMove() }
            return
        }
        nextMove -= dt
        guard nextMove <= 0 else { return }
        // Only when they're settled round you, and the road's straight enough; or a little later.
        guard abs(gap) < 1, speed > 3, holds.indices.allSatisfy({ abs(now[holds[$0]].ahead - spot($0).ahead) < 0.3 && abs(now[holds[$0]].across - places[$0].across) < 0.1 }),
              straight() else { nextMove = 4; return }
        nextMove = Double.random(in: Self.between, using: &dice)
        // One of the two lines, from its front to beside you, and two or three neighbours in it.
        var ways: [[Int]] = []
        for left in [true, false] {
            let line = places.indices.filter { (places[$0].across < 0) == left && places[$0].ahead > -2 }.sorted { places[$0].ahead > places[$1].ahead }
            for n in [2, 3] where line.count >= n {
                for k in 0...(line.count - n) where places[line[k]].ahead - places[line[k + n - 1]].ahead < 12 { ways.append(Array(line[k..<(k + n)])) }
            }
        }
        // Those whose back is near enough to see, and who needn't hurry across.
        ways = ways.filter { way in
            let out = outside(of: way)
            return places[way[way.count - 1]].ahead < 12 && abs(out - places[way[0]].across) < Self.furthestAcross
                && abs(out - places[way[way.count - 1]].across) < Self.furthestAcross
                && zip(way, way.dropFirst()).allSatisfy { abs(places[$0].across - places[$1].across) < Self.furthestAcross }
        }
        guard let way = ways.randomElement(using: &dice) else { return }
        let back = places[way[0]].ahead - places[way[way.count - 1]].ahead
        move = Move(places: way, riders: way.map { holds[$0] }, outside: outside(of: way), lasts: back > 5 ? 15 : 13)
    }

    /// How far out the front of a line goes to drop back past the rest of it.
    private func outside(of way: [Int]) -> Double {
        let others = way.dropFirst().map { places[$0].across }, mine = places[way[0]].across
        return mine < 0 ? min(mine, (others.min() ?? mine) - Self.room) : max(mine, (others.max() ?? mine) + Self.room)
    }

    private mutating func finishMove() {
        guard let m = move else { return }
        holds[m.places[m.places.count - 1]] = m.riders[0]
        for k in 1..<m.riders.count { holds[m.places[k - 1]] = m.riders[k] }
        move = nil
    }

    /// How far ahead of you rider `i` is, `t` seconds into the ride.
    public func ahead(_ i: Int, at t: Double) -> Double {
        let sway = Self.sway * sin(t / (23 + 2.3 * Double(i % 5)) + Double(i) * 2.4)
        // From the line those ahead are there already, and those behind fall in.
        let place = (now[i].ahead + sway) * (now[i].ahead < 0 ? min(t / Self.gather, 1) : 1)
        return place + gap
    }

    /// How far to the right of your line rider `i` is.
    public func across(_ i: Int) -> Double { now[i].across }
}
