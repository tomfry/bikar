import XCTest
@testable import BikarCore

/// The bunch: nobody inside anybody, nobody off the road, wheels followed, and riders passing round the side.
final class BunchTests: XCTestCase {
    private typealias R = BunchLayout.Rider

    /// No two riders within a bike's length along the road are closer than a pair of shoulders across it.
    private func assertNoOverlap(_ riders: [R], _ spots: [Float], file: StaticString = #filePath, line: UInt = #line) {
        for i in riders.indices {
            for j in riders.indices where j > i && abs(riders[i].along - riders[j].along) < BunchLayout.length {
                XCTAssertGreaterThanOrEqual(abs(spots[i] - spots[j]), BunchLayout.width - 0.01, "riders \(i) and \(j)", file: file, line: line)
            }
        }
    }

    func testAFasterRiderPullsOutToPassAndDoesntRideThrough() {
        // You at 12 m/s, 6 m behind a rider at 9 m/s in your line.
        let riders = [R(along: 100, across: -1, wants: -1, speed: 12), R(along: 106, across: -1, wants: -1, speed: 9)]
        let spots = BunchLayout.targets(riders, half: 4)
        XCTAssertGreaterThanOrEqual(abs(spots[0] - spots[1]), BunchLayout.width - 0.001, "out of their line before reaching them")
        XCTAssertEqual(spots[1], -1, "the rider being passed keeps its line")
    }

    func testAlongsideNobodyOverlapsAndEveryoneStaysOnTheRoad() {
        // Twelve riders bunched in 6 m, all wanting the same line.
        let riders = (0..<12).map { i in R(along: 100 + Double(i % 4) * 1.5, across: 0, wants: 0, speed: 10, follows: false) }
        let spots = BunchLayout.targets(riders, half: 4)
        assertNoOverlap(riders, spots)
        XCTAssert(spots.allSatisfy { abs($0) <= 4.001 })
    }

    func testAFollowerSitsOnTheWheelInItsShelter() {
        let riders = [R(along: 103, across: 1.2, wants: 1.2, speed: 10), R(along: 100, across: -2, wants: -2, speed: 10)]
        XCTAssertEqual(BunchLayout.targets(riders, half: 4)[1], 1.2, accuracy: 0.001, "on the wheel")
        XCTAssertEqual(BunchLayout.targets(riders, half: 4, shelter: 0.5)[1], 1.7, accuracy: 0.001, "a crosswind's echelon")
    }

    func testRidersPlacedElsewhereAreRiddenRound() {
        // Someone else's rider, alongside you, in the line you want: you move, they don't.
        let riders = [R(along: 100, across: 0, wants: 0, speed: 10, follows: false), R(along: 100.5, across: 0.3, wants: 0.3, speed: 10, fixed: true)]
        let spots = BunchLayout.targets(riders, half: 4)
        XCTAssertEqual(spots[1], 0.3)
        XCTAssertGreaterThanOrEqual(abs(spots[0] - 0.3), BunchLayout.width - 0.001)
    }

    func testAPackFormsRowsAndNobodyFlicksSideToSide() {
        // A long bunch at one speed: run the layout every step as riders drift towards their spots.
        var riders = (0..<10).map { i in R(along: 200 - Double(i) * 1.2, across: Float(i % 3) - 1, wants: 0, speed: 11) }
        var last = BunchLayout.targets(riders, half: 3)
        for _ in 0..<50 {
            for i in riders.indices { riders[i].across += (last[i] - riders[i].across) * 0.3 }
            let next = BunchLayout.targets(riders, half: 3)
            assertNoOverlap(riders, next)
            last = next
        }
        let moved = zip(BunchLayout.targets(riders, half: 3), last).map { abs($0 - $1) }.max() ?? 0
        XCTAssertLessThan(moved, 0.05, "the bunch settles")
    }

    // MARK: Holding a line

    /// A race start as phones ride it: everyone from a pen a few metres deep, each placing itself round the others.
    private func start(steady: Bool, seconds: Double = 40) -> (turns: Int, fastest: Float, overlap: Double) {
        let n = 14, dt = 0.1
        var s = (0..<n).map { Double(($0 * 7) % 6) * 3 }
        var lines = (0..<n).map { SteadyLine(at: Float(($0 * 3) % 5 - 2) * 1.6) }
        var x = lines.map(\.across), lanes = x, way = [Float](repeating: 0, count: n)
        var turns = 0, fastest: Float = 0, over = 0, pairs = 0
        for step in 0..<Int(seconds / dt) {
            let t = Double(step) * dt
            let v = (0..<n).map { i in min(t * 1.1, 10.5) * (1 + 0.03 * sin(t / 3 + Double(i) * 1.7)) }
            let was = x
            for i in 0..<n {
                var bunch = [R(along: s[i], across: was[i], wants: lanes[i], speed: v[i], holding: steady ? lines[i].goal : nil)]
                for j in 0..<n where j != i { bunch.append(R(along: s[j], across: was[j], wants: was[j], speed: v[j], fixed: true)) }
                let spot = BunchLayout.plan(bunch, half: 3.6)[0]
                if steady {
                    lines[i].ride(to: spot, speed: v[i], dt: dt)
                    x[i] = lines[i].across
                } else {
                    x[i] += max(-0.18, min(0.18, spot.across - x[i]))
                }
                let moved = x[i] - was[i]
                fastest = max(fastest, abs(moved) / Float(dt))
                if abs(moved) > 0.02 {
                    if way[i] * moved < 0 { turns += 1 }
                    way[i] = moved
                }
            }
            for i in 0..<n { s[i] += v[i] * dt }
            for i in 0..<n { for j in (i + 1)..<n where abs(s[i] - s[j]) < 1.7 {
                pairs += 1
                if abs(x[i] - x[j]) < 0.5 { over += 1 }
            } }
        }
        lanes = []
        return (turns, fastest, Double(over) / Double(max(pairs, 1)))
    }

    func testARaceStartDoesntSweepRidersFromSideToSide() {
        let old = start(steady: false), new = start(steady: true)
        print("race start: following every gap \(old), holding a line \(new)")
        XCTAssertLessThan(Double(new.turns), Double(old.turns) * 0.4)
        XCTAssertLessThanOrEqual(new.fastest, SteadyLine.fastest + 0.001)
        XCTAssertLessThan(new.overlap, max(old.overlap * 1.5, 0.05), "and they still keep out of each other")
    }

    func testNobodyMovesAcrossStandingStillAndAMoveIsSteered() {
        var line = SteadyLine(at: 0)
        let over = BunchLayout.Spot(across: 1.6, clear: false)
        for _ in 0..<50 { line.ride(to: over, speed: 0, dt: 0.1) }
        XCTAssertEqual(line.across, 0)
        var last: Float = 0
        for _ in 0..<100 {
            line.ride(to: over, speed: 10, dt: 0.1)
            XCTAssertGreaterThanOrEqual(line.across, last - 0.005, "no swinging back")
            last = line.across
        }
        XCTAssertEqual(line.across, 1.6, accuracy: 0.05)
    }

    func testALineWithRoomIsHeldThroughPassingGaps() {
        var line = SteadyLine(at: 0)
        for i in 0..<300 {
            line.ride(to: BunchLayout.Spot(across: i / 10 % 2 == 0 ? 1.6 : -1.6, clear: true), speed: 10, dt: 0.1)
            XCTAssertEqual(line.across, 0)
        }
    }

    func testRidersMakeWayForTheOneWithPriority() {
        // You at 12 m/s, 5 m behind a rider at 9 m/s on your line: they move over in good time.
        let riders = [R(along: 100, across: -1, wants: -1, speed: 12, priority: true), R(along: 105, across: -1, wants: -1, speed: 9, holding: -1)]
        let spots = BunchLayout.plan(riders, half: 4)
        XCTAssertEqual(spots[0].across, -1)
        XCTAssertFalse(spots[1].clear)
        XCTAssertGreaterThanOrEqual(abs(spots[1].across + 1), BunchLayout.width - 0.001)
    }

    // MARK: A solo ride's bunch, as it's drawn

    private struct Ridden {
        /// Pairs in each other (a bike's length, and less than a handlebar's width apart) over pairs side by side.
        var inside = 0.0
        var fastest: Float = 0
        /// Moves across of 30 cm or more, a rider a minute, and turns back the other way within 5 s.
        var moves = 0.0, wavers = 0
        var widest: Float = 0
        /// The least anyone's line comes to yours while alongside.
        var room: Float = 9
        /// Riders within 10 m of the middle of the bunch, and abreast there, to end with.
        var near = 0, across: Float = 0
    }

    /// Rides a bunch for `seconds`: where each is along the road, you first (at `lane`, always).
    private func ride(_ n: Int, seconds: Double, from: Double = 0, grade: Double = 0, dt: Double = 1.0 / 30, homes: ((Int, Double) -> Float)? = nil, _ along: (Int, Double) -> Double) -> Ridden {
        let you: Float = -1
        var bunch = RidingBunch(), out = Ridden(), beside = 0, over = 0, moves = 0
        var way = [(at: Double, sign: Float)](repeating: (-99, 0), count: n), rest = [Float](repeating: 0, count: n)
        var was: [Float] = []
        for step in 0..<Int(seconds / dt) {
            let t = from + Double(step) * dt
            func rider(_ i: Int) -> RidingBunch.Rider { .init(along: along(i, t), speed: (along(i, t + 0.05) - along(i, t - 0.05)) / 0.1) }
            let me = rider(0), others = (1...n).map { i in var r = rider(i); r.home = homes?(i, t); return r }
            bunch.ride(you: me, at: you, others: others, grade: grade, dt: dt)
            let x = bunch.lines.map(\.across)
            if was.isEmpty { rest = x }
            for i in 0..<n {
                out.widest = max(out.widest, abs(x[i]))
                if !was.isEmpty { out.fastest = max(out.fastest, abs(x[i] - was[i]) / Float(dt)) }
                if abs(bunch.lines[i].goal - rest[i]) > 0.3 {
                    let sign: Float = bunch.lines[i].goal > rest[i] ? 1 : -1
                    moves += 1
                    if sign == -way[i].sign, t - way[i].at < 5 { out.wavers += 1 }
                    way[i] = (t, sign)
                    rest[i] = bunch.lines[i].goal
                }
                if abs(others[i].along - me.along) < 1.7 { out.room = min(out.room, abs(x[i] - you)) }
                for j in 0..<i where abs(others[i].along - others[j].along) < 1.7 {
                    beside += 1
                    if abs(x[i] - x[j]) < 0.45 { over += 1 }
                }
            }
            was = x
            let mid = me.along + 9, packed = (0..<n).filter { abs(others[$0].along - mid) < 5 }
            out.near = packed.count
            out.across = (packed.map { x[$0] }.max() ?? 0) - (packed.map { x[$0] }.min() ?? 0)
        }
        out.inside = Double(over) / Double(max(beside, 1))
        out.moves = Double(moves) / Double(n) / (seconds / 60)
        return out
    }

    private func isSteady(_ r: Ridden, moves: Double, inside: Double = 0.005, wavers: Int = 0, _ what: String, line: UInt = #line) {
        print("\(what): \(r)")
        XCTAssertLessThanOrEqual(r.inside, inside, "\(what): riders in each other", line: line)
        XCTAssertLessThanOrEqual(r.fastest, 0.61, "\(what): sliding across the road", line: line)
        XCTAssertLessThan(r.moves, moves, "\(what): changes of place a rider a minute", line: line)
        XCTAssertLessThanOrEqual(r.widest, RidingBunch.half + 0.01, "\(what): off the road", line: line)
        XCTAssertLessThanOrEqual(r.wavers, wavers, "\(what): from side to side", line: line)
        XCTAssertGreaterThan(r.room, 0.45, "\(what): in you", line: line)
    }

    /// Twenty-four riding together: a real bunch, shoulder to shoulder and wheels overlapping, everyone on a line of their own.
    func testABigBunchRidesShoulderToShoulder() {
        let r = ride(24, seconds: 120, from: 30) { i, t in 10 * t + (i == 0 ? 0 : 4 + 1.15 * Double(i - 1) + sin(t / 41 + 4 + 1.15 * Double(i - 1))) }
        isSteady(r, moves: 0.6, "a bunch of 24")
        XCTAssertGreaterThanOrEqual(r.near, 7)
        XCTAssertGreaterThan(r.across, 1.4)
        XCTAssertLessThan(r.across, 4.2)
    }

    /// Your twelve on an ordinary ride, from the start: they leave the line all abreast and drift out along the road.
    func testARideAndARaceStartHoldTheirLines() {
        let offsets: [Double] = [-12, 9, -24, 18, -5, 28, -17, 13, -30, 22, -9, 33]
        func road(_ t: Double) -> Double { t < 8 ? 0.65 * t * t : 41.6 + 10.4 * (t - 8) }
        isSteady(ride(12, seconds: 180) { i, t in
            road(t) + (i == 0 ? 0 : (offsets[i - 1] + 7 * sin(t / 41 + offsets[i - 1])) * min(t / 20, 1))
        }, moves: 1.2, "a ride from its start")
        isSteady(ride(12, seconds: 45) { i, t in road(t) + (i == 0 ? 0 : offsets[i - 1] * min(t / 20, 1)) }, moves: 1.7, "a race's roll-out")
    }

    /// A race: everyone at a pace of their own that comes and goes, passing and being passed.
    /// Now and then one is boxed in for a second as another comes by. (Following every gap instead, they'd be in each
    /// other 4 to 5 % of the time, with 5.5 changes of place a rider a minute, and back again 60 to 70 times.)
    func testARacePassesRoundNotThrough() {
        for seed in 0..<6 {
            func v(_ i: Int, _ t: Double) -> Double {
                let a = Double((i * 7 + seed * 5) % 13)
                return 10.5 * t + (i == 0 ? 0 : (a - 6) * 2.2 + 9 * sin(t / (17 + a) + a * 1.9 + Double(seed)) + 3 * sin(t / 7.3 + a))
            }
            isSteady(ride(12, seconds: 240, v), moves: 3, inside: 0.015, wavers: 15, "race \(seed)")
        }
    }

    /// Up a steep climb, and strung out, they're one or two lines rather than spread over the road.
    func testAClimbStringsThemOut() {
        func along(_ i: Int, _ t: Double) -> Double { 4 * t + (i == 0 ? 0 : 3 + 2.2 * Double(i - 1)) }
        let climb = ride(12, seconds: 60, grade: 10, along), flat = ride(12, seconds: 60, grade: 0, along)
        isSteady(climb, moves: 0.5, "a climb")
        XCTAssertLessThan(climb.across, 1.2)
        XCTAssertGreaterThan(flat.across, climb.across + 0.5)
    }

    // MARK: The bunch round you when you Just ride (`RideCompany`)

    private struct Company {
        var ridden = Ridden(), company: RideCompany, gaps = [0.0], close = 0.0
        /// The moves made: when each began, how long it took, and who.
        var moves: [(at: Double, took: Double, who: [Int])] = []
        /// Who's been beside you, or just ahead.
        var neighbours: Set<Int> = []
        /// The nearest any of them came to your front wheel (within 3 m ahead of you, metres to the side).
        var wheel: Float = 9
        /// How far ahead the front of the near bunch is, to end with.
        var reach = 0.0
    }

    /// Rides twelve round you on the engine's own steps, `power` watts at each second, on a road of `grade` percent.
    private func company(_ riders: Int = 12, near: Int = 8, seed: UInt64 = 1, seconds: Double, grade: Double = 0, straight: Bool = true, settled: Double = 0, _ power: @escaping (Double) -> Double) -> Company {
        let ftp = 250.0, mass = 84.0, h = 0.1
        var c = RideCompany(riders: riders, near: near, ftp: ftp, seed: seed), v = 0.0, d = 0.0
        var out = Company(company: c), you = [0.0], rows = [(0..<riders).map { _ in 0.0 }], sides = [(0..<riders).map { Float(c.across($0)) - 1 }], began: Double?, who: [Int] = []
        for k in 1...Int(seconds / h) {
            let t = Double(k) * h, was = v, p = power(t)
            let drag = c.shelter.map { Drafting.drag(for: "you", at: d, among: [RiderPosition(id: "wheel", distance: d + $0, speed: v)]) } ?? 1
            v = Physics.step(v: v, power: p, grade: grade, mass: mass, dt: h, drag: drag)
            d += v * h
            c.ride(you: (was, v), power: p, ftp: ftp, mass: mass, drag: drag, grade: grade, braking: false, straight: straight, dt: h)
            you.append(d)
            rows.append((0..<riders).map { max(d + c.ahead($0, at: t), 0) })
            sides.append((0..<riders).map { Float(c.across($0)) - 1 })
            out.gaps.append(c.gap)
            out.close += Double(rows[k].count { abs($0 - d) <= 12 }) / (seconds / h)
            if let m = c.move, began == nil { began = t; who = m.riders }
            if c.move == nil, let from = began { out.moves.append((from, t - from, who)); began = nil }
            if c.move == nil, t > 30 { for i in 0..<riders where rows[k][i] - d > -2 && rows[k][i] - d < 7 { out.neighbours.insert(i) } }
            for i in 0..<riders where rows[k][i] - d > 0 && rows[k][i] - d < 3 && t > 30 { out.wheel = min(out.wheel, abs(sides[k][i] + 1)) }
        }
        func mid(_ t: Double, _ value: (Int) -> Double) -> Double {
            let x = min(max(t / h, 0), Double(you.count - 1)), k = min(Int(x), you.count - 2), f = x - Double(k)
            return value(k) + (value(k + 1) - value(k)) * f
        }
        out.ridden = ride(riders, seconds: seconds - 1 - settled, from: settled, grade: grade, homes: { i, t in Float(mid(t) { Double(sides[$0][i - 1]) }) }) { i, t in
            mid(t) { i == 0 ? you[$0] : rows[$0][i - 1] }
        }
        out.company = c
        out.reach = (0..<riders).map { c.ahead($0, at: seconds) }.sorted().last { $0 < 16.5 } ?? 0
        return out
    }

    /// Up and down with the road's targets and a wobble in the legs, they stay round you.
    func testCompanyKeepsRoundYou() {
        for (near, least) in [(8, 7.0), (6, 5.5), (4, 3.6)] {
            let r = company(near: near, seconds: 300) { 175 + 30 * sin($0 / 9) + 25 * sin($0 / 2.3) }
            isSteady(r.ridden, moves: 1, inside: 0, "company of \(near)")
            XCTAssertGreaterThan(r.close, least)
            XCTAssertLessThan(r.gaps.map(abs).max()!, 1, "they ride as you do")
        }
        for n in [1, 2, 3, 7] { isSteady(company(n, seconds: 120) { _ in 180 }.ridden, moves: 1.5, inside: 0, "company of \(n) riders") }
    }

    /// Up a climb they string out a little, and on the flat they close up again.
    func testCompanyStringsOutOnAClimb() {
        let up = company(seconds: 300, grade: 8, straight: false) { _ in 1.03 * 250 }, flat = company(seconds: 300, straight: false) { _ in 180 }
        isSteady(up.ridden, moves: 0.4, inside: 0, "company up a climb")
        XCTAssertLessThan(up.gaps.map(abs).max()!, 1, "the climb's own target is within their legs")
        print("strung out: the front \(up.reach) m ahead up a climb, \(flat.reach) m on the flat")
        XCTAssertGreaterThan(up.reach, flat.reach + 1.5)
        XCTAssertTrue(up.moves.isEmpty, "no moves where the road isn't straight")
    }

    /// Now and then one move, slowly, between people who pass each other with room, and never across you: you get to know a few of them.
    func testCompanyChangesPlaces() {
        for seconds in [20.0, 180, 1800] { for seed in 0..<(seconds > 1000 ? 6 : 12) as Range<UInt64> {
            let r = company(seed: seed, seconds: seconds + 41, settled: 40) { _ in 185 }
            // (From the start line they sort themselves out first: the 20 s and the 3 minutes are a settled bunch's.)
            print("\(Int(seconds)) s, seed \(seed): \(r.moves.count) moves, sideways \(r.ridden.fastest) m/s, beside you \(r.ridden.room) m, neighbours \(r.neighbours.count), wheel \(r.wheel)")
            XCTAssertEqual(r.ridden.inside, 0)
            XCTAssertLessThan(r.ridden.fastest, 0.355)
            XCTAssertGreaterThan(r.ridden.room, 0.7)
            XCTAssertGreaterThan(r.wheel, 0.6, "across your front wheel")
            XCTAssertLessThanOrEqual(r.ridden.widest, RidingBunch.half + 0.01)
            XCTAssertTrue(r.moves.allSatisfy { $0.took >= 8 && $0.took <= 15.2 })
            for (a, b) in zip(r.moves, r.moves.dropFirst()) { XCTAssertTrue((60...200).contains(b.at - a.at - a.took), "\(b.at - a.at)") }
            if seconds == 1800 {
                XCTAssertTrue((8...25).contains(r.moves.count), "\(r.moves.count)")
                XCTAssertGreaterThanOrEqual(r.neighbours.count, 5)
            }
        } }
    }

    /// Once they're in their places, nobody ever moves sideways faster than 0.35 m/s, or comes nearer another than shoulder to shoulder.
    func testChangingPlacesIsSlowAndClear() {
        var fastest = 0.0, room = 9.0, along = 9.0
        for seed in 0..<40 as Range<UInt64> {
            var c = RideCompany(riders: 12, ftp: 250, seed: seed)
            var was = (0..<12).map { c.across($0) }
            for k in 1...12_000 {
                c.ride(you: (10, 10), power: 180, ftp: 250, mass: 84, drag: 0.81, grade: 0, braking: false, dt: 0.1)
                let x = (0..<12).map { c.across($0) }, y = (0..<12).map { c.ahead($0, at: 100 + Double(k) / 10) }
                for i in 0..<12 {
                    fastest = max(fastest, abs(x[i] - was[i]) / 0.1)
                    XCTAssertGreaterThan(abs(x[i]), 0.6, "in your line")
                    for j in 0..<i {
                        if abs(y[i] - y[j]) < 1.7 { room = min(room, abs(x[i] - x[j])) }
                        if abs(x[i] - x[j]) < 0.6 { along = min(along, abs(y[i] - y[j])) }
                    }
                }
                was = x
            }
        }
        print("changing places: sideways \(fastest) m/s at most, \(room) m between those side by side, \(along) m from one to the next in a line")
        XCTAssertLessThan(fastest, 0.351)
        XCTAssertGreaterThan(room, 0.6)
        XCTAssertGreaterThan(along, 1.7)
    }

    /// Two loose lines, none in another's place, no two alike; and one alone gives no shelter.
    func testCompanysPlaces() {
        for n in 1...12 { for near in [8, 6, 4] { for seed in 0..<20 as Range<UInt64> {
            let c = RideCompany(riders: n, near: near, ftp: 250, seed: seed), p = c.places
            XCTAssertEqual(p.count, n)
            for i in p.indices {
                for j in 0..<i where abs(p[i].across - p[j].across) < 0.7 { XCTAssertGreaterThan(abs(p[i].ahead - p[j].ahead), 1.95 + 0.6, "\(n), \(near)") }
                XCTAssertGreaterThan(abs(p[i].across), 0.72, "your own line's yours")
                XCTAssertLessThan(p[i].across, 2, "the road's open on your right")
            }
            XCTAssertEqual(c.shelter, n == 1 ? nil : RideCompany.wheelAhead(n), "the same shelter however many are drawn close")
        } } }
    }

    /// From the camera (5.8 m behind you) at least four of those ahead show past you and past each other on a straight road.
    func testYouSeeThemPastYou() {
        for seed in 0..<50 as Range<UInt64> {
            let places = RideCompany(riders: 12, ftp: 250, seed: seed).places.filter { $0.ahead > 0 && $0.ahead < 12 }.sorted { $0.ahead < $1.ahead }
            // How far across the picture each reaches, half a rider wide either way (24 cm, and 30 for you, nearest).
            func span(_ x: Double, _ d: Double, _ half: Double) -> ClosedRange<Double> { (x - half) / d...(x + half) / d }
            var before = [span(0, 5.8, 0.3)], seen = 0
            for p in places {
                let s = span(p.across, p.ahead + 5.8, 0.24), steps = (0..<40).map { s.lowerBound + (s.upperBound - s.lowerBound) * (Double($0) + 0.5) / 40 }
                if steps.count(where: { x in before.allSatisfy { !$0.contains(x) } }) >= 28 { seen += 1 }
                before.append(s)
            }
            XCTAssertGreaterThanOrEqual(seen, 4, "seed \(seed): \(places)")
        }
    }

    /// Stronger than they are, you leave them; ease, and they come back up round you, through nobody.
    func testYouCanLeaveThemAndTheyComeBack() {
        let r = company(seconds: 900) { $0 < 60 ? 180 : $0 < 500 ? 340 : 150 }
        let left = r.gaps.firstIndex { $0 < -40 }
        print("left them: 40 m clear after \(left.map { Double($0) / 10 - 60 } ?? -1) s at 136%, furthest \(r.gaps.min()!), at the end \(r.gaps.last!)")
        XCTAssertNotNil(left)
        XCTAssertLessThan(abs(r.gaps.last!), 3)
        isSteady(r.ridden, moves: 1, inside: 0, "left and caught")
        let sprint = company(seconds: 40) { $0 < 25 ? 200 : 700 }
        XCTAssertLessThan(sprint.gaps.last!, -8, "a real sprint leaves them at once: \(sprint.gaps.last!)")
    }

    /// Weaker than they are, they leave you; ride again and they let you back.
    func testTheyCanLeaveYou() {
        let r = company(seconds: 700) { $0 < 60 ? 180 : $0 < 200 ? 50 : 190 }
        print("dropped at 50 W: furthest \(r.gaps.max()!), at the end \(r.gaps.last!)")
        XCTAssertGreaterThan(r.gaps.max()!, 25)
        XCTAssertLessThan(abs(r.gaps.last!), 3)
        isSteady(r.ridden, moves: 1, inside: 0, "dropped and back")
        XCTAssertLessThan(company(seconds: 120, grade: -5) { $0 < 60 ? 150 : 0 }.gaps.map(abs).max()!, 6, "freewheeling down a hill they roll with you")
    }

    func testABunchStoppedStandsStill() {
        var b = RidingBunch()
        let others = (0..<8).map { RidingBunch.Rider(along: Double($0), speed: 0) }
        b.ride(you: .init(along: 0, speed: 0), at: -1, others: others, grade: 0, dt: 0.1)
        let was = b.lines.map(\.across)
        for _ in 0..<200 { b.ride(you: .init(along: 0, speed: 0), at: -1, others: others, grade: 0, moving: false, dt: 0.1) }
        XCTAssertEqual(b.lines.map(\.across), was)
    }
}
