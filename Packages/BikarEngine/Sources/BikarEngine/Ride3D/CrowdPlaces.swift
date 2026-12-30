import Foundation
import simd
import BikarCore
import BikarModelKit

/// Where the crowd stands and with whom. `RouteDressing.crowdZone` fills a stretch of road from here, and `RaceZones` keeps
/// the same stretches clear.
extension RouteDressing {
    // MARK: Underfoot

    /// How far under the road's level the ground a spectator stands on may be, and how far over it: beyond that they'd be down
    /// a bank or up a face. (Blocks fall away from a road by whole steps.)
    static let footingDrop: Float = 0.9, blockDrop: Float = 1.8, footingRise: Float = 2

    /// The height a spectator's feet are at, at `p` beside a road `road` high there (`across` it): the ground's as the terrain
    /// draws it, or nil where nobody could stand: too far below the road or above it, on a slope steeper than about 35
    /// degrees, or half over the edge of a block. (The drawn ground is flat between points a few metres apart, so on a bank it
    /// can be a good deal higher or lower than the ground itself: people would be buried to the chest, or hang over a
    /// drop.)
    static func footing(_ w: WorldModel, _ drawn: Landmarks.CityBuild.DrawnGround, _ p: SIMD3<Float>, road: Float, across: SIMD2<Float>) -> Float? {
        let q = SIMD2(p.x, p.z), y = drawn.at(q)
        guard y <= road + footingRise, y >= road - (w.blocks == nil ? footingDrop : blockDrop) else { return nil }
        if w.blocks == nil {
            guard abs(drawn.at(q + across * 0.5) - drawn.at(q - across * 0.5)) < 0.7 else { return nil }
        } else {
            for o in [SIMD2<Float>(0.25, 0.2), SIMD2(-0.25, 0.2), SIMD2(0.25, -0.2), SIMD2(-0.25, -0.2)] where abs(drawn.at(q + o) - y) > 0.1 { return nil }
        }
        return y - footingSink
    }

    /// How far into the ground they stand, so that no sole hangs over a slope.
    static let footingSink: Float = 0.03

    /// How the drawn ground slopes at `p`, for the shade at someone's feet; nil if they aren't standing on it (`footing`).
    static func slope(_ w: WorldModel, _ drawn: Landmarks.CityBuild.DrawnGround, _ p: SIMD3<Float>) -> SIMD2<Float>? {
        let q = SIMD2(p.x, p.z), y = drawn.at(q)
        guard abs(y - footingSink - p.y) < 0.01 else { return nil }
        return w.blocks != nil ? .zero : SIMD2(drawn.at(q + SIMD2(0.3, 0)) - y, drawn.at(q + SIMD2(0, 0.3)) - y) / 0.3
    }

    /// How far over the road's level what stands beside it is: a city street's raised pavement (`sidewalk`), but for its bridges
    /// and its roads through a park; 0 anywhere else.
    static func pavementLift(_ w: WorldModel, _ road: Road, _ s: Double) -> Float {
        guard w.dominant(w.biomeWeights(line: road.id, s: s)) == .city, !(road.site?.onBridge(s) ?? false) else { return 0 }
        if let city = w.city, city.inParkland(road.line.position(s)) { return 0 }
        return pavementHeight
    }

    /// The height a barrier's or a board's foot stands at, `p` beside the road (at the road's own height): a city's pavement, a
    /// bridge's deck, or the ground as it's drawn, which can be a step under the road's edge or a little over it.
    static func kerbside(_ w: WorldModel, _ road: Road, _ s: Double, _ drawn: Landmarks.CityBuild.DrawnGround, _ p: SIMD3<Float>) -> SIMD3<Float> {
        let lift = pavementLift(w, road, s)
        if lift > 0 { return p + SIMD3(0, lift, 0) }
        if road.site?.onBridge(s) ?? false { return p }
        return SIMD3(p.x, min(max(drawn.at(SIMD2(p.x, p.z)), p.y - 0.8), p.y + 0.5), p.z)
    }

    /// Where the front row's feet are behind a barrier: near enough to lean on it (`CrowdRig.railOut` behind its rail).
    static let behindRail = RouteMap.halfWidth + 1.1 + CrowdRig.railOut

    // MARK: Up a climb

    /// A stretch of a climb's crowd, in metres from the climb's foot: how many stand along it (to every 10 m of a side),
    /// from `low` where it starts to `high` at its end, and on which sides.
    struct ClimbCrowd {
        var from: Double
        var to: Double
        var low: Float
        var high: Float
        var sides: [Float] = [-1, 1]
        /// Whether those who've camped here have their car parked behind them (`campCar`).
        var car = false

        /// A few people round one spot, rather than all along the road.
        var camp: Bool { sides.count == 1 }

        /// The most of them there can be together, thick and thin (`clumped`).
        var most: Float { max(low, high) * RouteDressing.thickest }
    }

    /// The crowd up a climb below the barriers at its top (`events` builds it, `RaceZones` keeps it clear): from a seventh
    /// of the way up, thickening to the barriers. A long climb's isn't an even trickle for miles: there's hardly anyone for
    /// most of it but where people have made a day of it, every few hundred metres on the outside of a bend, some with their
    /// car behind them, until the last 800 m.
    static func climbCrowds(_ w: WorldModel, _ road: Road, _ feat: CourseFeature) -> [ClimbCrowd] {
        let key = "\(w.key)|\(road.id)|\(feat.start)|\(feat.length)"
        if let hit = climbCrowdCache.withLock({ $0[key] }) { return hit }
        let list = planClimbCrowds(w, road, feat)
        climbCrowdCache.withLock { if $0.count > 64 { $0 = [:] }; $0[key] = list }
        return list
    }
    private static let climbCrowdCache = LockedBox<[String: [ClimbCrowd]]>([:])

    private static func planClimbCrowds(_ w: WorldModel, _ road: Road, _ feat: CourseFeature) -> [ClimbCrowd] {
        let start = feat.length * 0.15, end = feat.length - min(320, feat.length * 0.4)
        guard end > start else { return [] }
        let foot = feat.start - road.offset
        let gathers = Gathering.rule(w, road, lapped(foot + feat.length / 2, road, w)) != nil
        guard feat.length > 2000, !gathers else { return [ClimbCrowd(from: start, to: end, low: 0.4, high: 3.4)] }
        let last = max(end - 800, start)
        var out = [ClimbCrowd(from: last, to: end, low: 0.5, high: 3.4)]
        if last > start { out.append(ClimbCrowd(from: start, to: last, low: 0.3, high: 0.3)) }
        var rng = SeededRNG(seed: UInt64(w.seed) &* 31 &+ UInt64(bitPattern: Int64(lapped(foot, road, w).rounded())))
        let galleries = Galleries(w, road, max(foot + start - 200, 0), min(foot + feat.length, road.line.length)), drawn = Landmarks.CityBuild.DrawnGround(w)
        /// Whether people could stand along `side` for `half` metres either way of `d`: not under a gallery's roof, nor where
        /// the ground's too steep or too far from the road's level.
        func room(_ d: Double, _ side: Float, _ half: Double) -> Bool {
            [-0.7, 0, 0.7].filter { k in
                let s = lapped(foot + d + k * half, road, w), f = road.frame(s), p = off(f, side, RouteMap.halfWidth + 1.8)
                return galleries.side(s) == nil && footing(w, drawn, p, road: f.p.y, across: f.r) != nil
            }.count >= 2
        }
        func camp(_ d: Double, _ side: Float, _ half: Double, _ n: Float, car: Bool) {
            guard !out.contains(where: { $0.camp && abs(($0.from + $0.to) / 2 - d) < 60 }) else { return }
            out.append(ClimbCrowd(from: max(d - half, start), to: min(d + half, last), low: n, high: n, sides: [side], car: car))
        }
        // At a gallery's mouths, where everyone comes back out into the light.
        for d in stride(from: start + 40, to: last - 40, by: 10) {
            let here = galleries.side(lapped(foot + d, road, w)) != nil
            guard here != (galleries.side(lapped(foot + d + 10, road, w)) != nil) else { continue }
            let mouth = here ? d + 30 : d - 20, n = Float.random(in: 3.2...5, using: &rng), first: Float = Bool.random(using: &rng) ? 1 : -1
            if let side = [first, -first].first(where: { room(mouth, $0, 13) }) { camp(mouth, side, 13, n, car: false) }
        }
        var at = start + Double.random(in: 20...110, using: &rng)
        while at < last - 30 {
            // The sharpest bend within 60 m, and its outside; on a straight, either side.
            var best = (d: at, turn: Float(0))
            for d in stride(from: at - 60, through: at + 60, by: 10) {
                let a = road.line.direction(lapped(foot + d - 20, road, w)), b = road.line.direction(lapped(foot + d + 20, road, w))
                let turn = a.x * b.y - a.y * b.x
                if abs(turn) > abs(best.turn) + 0.03 { best = (d, turn) }
            }
            let coin: Float = Bool.random(using: &rng) ? 1 : -1
            // (The road's right is at a quarter turn on from its way: turning right, the outside is the left.)
            let side: Float = abs(best.turn) > 0.15 ? (best.turn > 0 ? -1 : 1) : coin
            let half = Double.random(in: 11...20, using: &rng), n = Float.random(in: 3.2...5, using: &rng)
            let car = Bool.random(using: &rng)
            // There, or the nearest place either side of the road with room for them.
            search: for along in [0.0, 30, -30, 60, -60, 90, -90] {
                for s in [side, -side] where best.d + along > start + half && best.d + along < last - half && room(best.d + along, s, half) {
                    camp(best.d + along, s, half, n, car: car)
                    break search
                }
            }
            at += Double.random(in: 180...320, using: &rng)
        }
        return out
    }

    /// A distance along a road, brought round its lap where it's ridden round and round.
    private static func lapped(_ s: Double, _ road: Road, _ w: WorldModel) -> Double {
        let len = road.line.length
        guard w.route.wraps, road.fork == nil, len > 0 else { return min(max(s, 0), len) }
        let x = s.truncatingRemainder(dividingBy: len)
        return x < 0 ? x + len : x
    }

    /// How thick a crowd nobody's fenced in is at `s`, against its average: people gather, and leave gaps.
    static let thickest: Float = 1.9
    static func clumped(_ w: WorldModel, _ road: Road, _ s: Double, over wave: Double = 45, least: Float = 0.1, bare: Bool = false) -> Float {
        // (`bare`: together or not at all, with open verge between.)
        if bare {
            let n = 1 + 1.5 * Noise.gradient(Float(s / wave), Float(road.id) * 7.3, w.seed &+ 0xC0)
            return n < 0.95 ? 0 : min(1.2 + (n - 0.95) * 3, thickest)
        }
        return min(max(1 + 1.5 * Noise.gradient(Float(s / wave), Float(road.id) * 7.3, w.seed &+ 0xC0), least), thickest)
    }

    /// The car of people camped on a climb at `s`, parked out behind them, up the verge: none where the ground isn't fairly
    /// level with the road, or where it would stand on another road or in anything.
    static func campCar(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, side: Float) {
        let f = road.frame(s), out = RouteMap.halfWidth + 7.6
        let p = off(f, side, out)
        guard clear(w, road, s, p, 3), offTarmac(w, p, 3) else { return }
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        let corners = [(-1.1, -2.4), (1.1, -2.4), (-1.1, 2.4), (1.1, 2.4)].map { o -> Float in
            let q = off(f, side, out + Float(o.0), along: Float(o.1))
            return drawn.at(SIMD2(q.x, q.z))
        }
        let low = corners.min() ?? 0, high = corners.max() ?? 0
        guard high - low < 0.6, abs(low - f.p.y) < 1 else { return }
        let base = SIMD3(p.x, (low + high) / 2 - 0.03, p.z)
        let ref = Int(s) % 3 == 0 ? "base:pickup-rusty" : "base:pickup"
        let me = Footprint.oblong(.kerbside, "car", base, SIMD3(2.2, 1.8, 5.2), yaw: yawFacing(f.d))
        guard !KeepOut.of(w).blocks(me), !ch.standsInSolid(me), let model = ModelLibrary.model(ref, .far) ?? ModelLibrary.model(ref) else { return }
        // (Its far version: it's 13 m from the middle of the road, and the full one is a thousand people's triangles.)
        let t = onSlope(road, s, base, along: Int(s) % 2 == 0)
        RoadsideScenes.put(&ch, model, t, tints: [:], ground: { _, _ in base.y })
        ch.note(me)
    }

    // MARK: At a finish

    /// How many stand along a finish at `s`, to every 10 m of a side: a scattering 330 m out, two to four deep and shoulder
    /// to shoulder over the last 150 m, thinning again past the line.
    static func finishCrowd(_ w: WorldModel, _ road: Road, _ s: Double, line: Double) -> Float {
        let len = road.line.length
        var out = line - s
        if w.route.wraps, len > 0 { out = (out + len / 2).truncatingRemainder(dividingBy: len); if out < 0 { out += len }; out -= len / 2 }
        let d = Float(out)
        if d < 0 { return max(28 + d * 0.3, 8) }
        return d < 150 ? 28 - 10 * d / 150 : max(18 - 14 * (d - 150) / 180, 4)
    }

    // MARK: At a sprint

    /// A timed sprint's last stretch, watched and boarded as a finish is: from `from` to `line`, the road's own distances.
    /// On the main road, each once however many laps come round to it; none where the race's start or finish already has its
    /// crowd (in any way the course can be ridden, `Race.possible`), nor in the neon grid's country, where nobody watches.
    /// `events` builds them and `RaceZones` keeps them clear.
    static func sprintStretches(_ w: WorldModel, _ road: Road) -> [(from: Double, line: Double)] {
        let len = road.line.length
        guard road.fork == nil, road.id < 0, len > 400 else { return [] }
        let wraps = w.route.wraps
        /// How far on from `a` round the lap `b` is.
        func on(_ a: Double, _ b: Double) -> Double { wraps ? lapped(b - a, road, w) : b - a }
        /// Whether two stretches of road, each from its start for its length, share any.
        func meet(_ a: Double, _ la: Double, _ b: Double, _ lb: Double) -> Bool {
            wraps ? on(a, b) < la || on(b, a) < lb : a < b + lb && b < a + la
        }
        let races = Race.possible(w.course)
        var out: [(from: Double, line: Double)] = []
        for seg in w.course.raceSegments where seg.kind == .sprint {
            let line = lapped(seg.end - road.offset, road, w), run = min(220, (seg.end - seg.start) * 0.7)
            // (Long enough for its boards and a few barriers.)
            guard run >= 75, wraps || (seg.end - road.offset <= len && line > run) else { continue }
            let from = lapped(line - run, road, w)
            if out.contains(where: { abs($0.line - line) < 40 }) { continue }
            if races.contains(where: { race in
                let start = lapped((race?.start ?? 0) - 70, road, w), finish = lapped((race?.finish ?? 0) - 330, road, w)
                return meet(from, run + 35, start, 200) || meet(from, run + 35, finish, 390)
            }) { continue }
            if w.dominant(w.biomeWeights(line: road.id, s: line)) == .grid { continue }
            out.append((from, line))
        }
        return out
    }

    // MARK: Out in the street

    /// How many of a place's own people are out along the 50 m of a road from `d` (to every 10 m of a side), or nil where
    /// nobody lives: a village's street, a town's, by the houses of a map that brings a real place's own, and in a real city
    /// more where there's more to come out of or to see.
    static func localCrowd(_ w: WorldModel, _ road: Road, _ d: Double) -> Float? {
        let mid = min(d + 25, road.line.length), q = road.line.position(d)
        if let city = w.city { return road.id < 1000 ? cityCrowd(w, city, road, mid) : nil }
        if let hit = w.village(at: q), hit.t < 0.55 { return hit.t < 0.3 ? 1.6 : 0.8 }
        let biome = w.dominant(w.biomeWeights(line: road.id, s: d))
        if biome == .city { return 1 }
        // A real place's own houses, rather than the villages the roadside makes up.
        let homes = Homes.of(w)
        if !homes.isEmpty { return homes.near(road.line.position(mid)) ? 0.9 : nil }
        return biome == .village && inVillage(w, road.id, d) ? 0.9 : nil
    }

    /// The same in a real city: crowds round its landmarks and down its avenue, the shops' and houses' streets busy, a park
    /// quieter, a bridge nearly empty; half as many where there's little memory.
    private static func cityCrowd(_ w: WorldModel, _ city: CityWorld, _ road: Road, _ s: Double) -> Float {
        let q = road.line.position(s), few: Float = MapMemory.tight ? 0.5 : 1
        // (The lightest level's streets stay quiet.)
        let more: Float = RoadsideScenes.level == .smooth ? 1 : 1.15
        if let site = road.site {
            if site.onBridge(s) { return 0.3 * few }
            if site.isMall(s) || site.placed.contains(where: { simd_distance($0.at, q) < 120 }) { return 4.5 * few }
        }
        if city.inParkland(q) { return (more > 1 ? 1.8 : 0.7) * few }
        let f = road.frame(s)
        let built = [Float(-1), 1].contains { side in
            [Float(4), 8, 13, 19].contains { o in let p = off(f, side, RouteMap.halfWidth + o); return city.buildingsIndex.contains(SIMD2(p.x, p.z)) }
        }
        return (built ? 2.8 : 1.2) * more * few
    }

    /// A few more people wherever a city lap's barriers have had nobody behind them for a while: a family here, two friends there,
    /// so the line of them is never bare for long. Not all at one distance from the next.
    static func fillBarriers(_ w: WorldModel, _ road: Road, _ a: Double, _ b: Double, _ ch: inout Chunk) {
        let smooth = RoadsideScenes.level == .smooth
        for side: Float in [-1, 1] {
            for d in stride(from: a, to: min(b, road.line.length), by: 8) {
                let f = road.frame(min(d + 4, road.line.length)), q = off(f, side, RouteMap.halfWidth + 1.1), at = SIMD2(q.x, q.z), out = f.r * side
                let apart = (smooth ? 13 : 8) + (smooth ? 14 : 9) * Noise.cell(Int32(d / 8), Int32(road.id), side > 0 ? 0xF1 : 0xF2)
                guard ch.rails.contains(where: { simd_distance(SIMD2($0.a.x, $0.a.z), at) < 3.5 }),
                      !ch.people.contains(where: { let v = SIMD2($0.p.x, $0.p.z) - at; return simd_length(v) < apart && simd_dot(v, out) > 0 }) else { continue }
                crowdZone(w, road, d, d + 8, a, b, &ch, density: { _ in 5 }, barrier: true, locals: true, sides: [side], company: true)
            }
        }
    }

    // MARK: In company

    /// The dice of whoever's drawn for a metre of a road's side: always the same there, whatever else the chunk holds.
    static func crowdDice(_ w: WorldModel, _ road: Road, _ s: Double, _ side: Float, locals: Bool) -> SeededRNG {
        let metre = UInt64(bitPattern: Int64(s.rounded(.down))), line = UInt64(bitPattern: Int64(road.id + 7))
        let whose: UInt64 = (side > 0 ? 0x51DE : 0) + (locals ? 0x1_0CA0 : 0)
        var rng = SeededRNG(seed: ((metre &* 0x9E37_79B9) ^ (line &* 1_000_003)) &+ (UInt64(w.seed) &* 7919) &+ whose)
        _ = rng.next()
        return rng
    }
}

/// People come out to watch in ones and twos, with friends and with the children: how many there are, how they stand to
/// each other and whether they've got to the front.
struct CrowdGroup {
    struct Member {
        /// From where the group stands, along the road and out from it (metres).
        var along: Float
        var out: Float
        /// Turned from square to the road (radians), towards where the riders come from.
        var turn: Float
        var child: Bool
    }

    var members: [Member] = []
    /// At the barrier, or the road's edge.
    var railed: Bool
    /// Behind those at the barrier.
    var behind: Bool
    /// How far back in the crowd's depth, 0 at the front, if they aren't.
    var depth: Float

    /// How many out of a hundred are out alone, in twos, threes, fours, fives and sixes; and of those who've come in company.
    static let sizes = [30, 34, 19, 12, 5, 0], company = [0, 12, 30, 28, 19, 11]
    static let mean = Float(sizes.enumerated().reduce(0) { $0 + ($1.offset + 1) * $1.element }) / Float(sizes.reduce(0, +))
    /// What a crowd in company is divided by, so there are as many people in it as if they came in threes on average:
    /// fewer groups, with room between them.
    static let companyShare = mean * Float(company.enumerated().reduce(0) { $0 + ($1.offset + 1) * $1.element }) / Float(company.reduce(0, +)) / 3.02
    /// Of those who came with someone, how many are children: one in ten of everyone.
    static let children: Float = 0.1 * mean / (mean - 1)

    init(fenced: Bool, locals: Bool, company: Bool = false, _ rng: inout SeededRNG) {
        func roll(_ r: ClosedRange<Float>) -> Float { Float.random(in: r, using: &rng) }
        var pick = Int.random(in: 0..<100, using: &rng), n = 1
        for k in company ? Self.company : Self.sizes { if pick < k { break }; pick -= k; n += 1 }
        n = min(n, Self.sizes.count)
        railed = roll(0...1) < (fenced ? 0.7 : 0.3)
        behind = fenced
        let back = roll(0...1)
        depth = back * back
        // One in four of a street's own people stand back from the road, turned along the pavement or to each other.
        let apart = locals && !railed && roll(0...1) < 0.5
        if apart { depth = max(depth, 0.7) }
        // Talking among themselves, more to each other than to the road.
        let chatting = n > 1 && !railed && roll(0...1) < (locals ? 0.5 : 0.2)
        // Mostly square to the road or up it, where the riders come from; now and then down it.
        let heading = railed ? roll(-0.25...0.65) : (apart && n == 1 ? roll(0.9...1.5) * (roll(0...1) < 0.5 ? -1 : 1) : roll(-0.3...0.65))
        // Three or more who've come a long way to be there stand round, not in a line: every other one a step back.
        let round = company && n > 2
        let gap = roll(0.58...0.74) * (round ? 0.72 : 1), inward = chatting ? roll(0.7...1.15) : roll(0.12...0.5)
        for k in 0..<n {
            let at = Float(k) - Float(n - 1) / 2
            let child = k > 0 && roll(0...1) < Self.children
            // (Not all of the front row are right up against the barrier.)
            var out = railed ? max(roll(-0.3...0.25), 0) : roll(-0.24...0.24)
            if round, k % 2 == 1 { out += 0.75 }
            // Children get to the front.
            if child, !railed { out -= 0.35 }
            // Those at the ends turn in towards the middle (up the road, for those further along it).
            let toMiddle = at == 0 ? 0 : (at > 0 ? 1 : -1) * inward * min(abs(at) + 0.4, 1)
            members.append(Member(along: at * gap + roll(-0.06...0.06), out: out, turn: heading * (chatting ? 0.4 : 1) + toMiddle + roll(-0.12...0.12), child: child))
        }
    }
}

extension RouteDressing.Chunk {
    private static func metre(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32(p.x.rounded(.down)), Int32(p.y.rounded(.down))) }

    /// Whether there's room to stand at `p`: nobody else within a body's width, nor a barrier's foot under theirs.
    func room(for p: SIMD2<Float>, child: Bool) -> Bool {
        if feet.contains(where: { simd_distance_squared($0, p) < 0.29 * 0.29 }) { return false }
        let near: Float = child ? 0.42 : 0.52, k = Self.metre(p)
        for j in -1...1 {
            for i in -1...1 {
                for q in standing[k &+ SIMD2(Int32(i), Int32(j))] ?? [] where simd_distance_squared(p, q) < near * near { return false }
            }
        }
        return true
    }

    /// Whether nobody else stands within `far` (up to 1.4 m) of someone already standing at `p`.
    func alone(at p: SIMD2<Float>, within far: Float) -> Bool {
        let k = Self.metre(p)
        for j in -2...2 {
            for i in -2...2 {
                for q in standing[k &+ SIMD2(Int32(i), Int32(j))] ?? [] where q != p && simd_distance_squared(p, q) < far * far { return false }
            }
        }
        return true
    }

    mutating func stand(_ p: SIMD2<Float>) { standing[Self.metre(p), default: []].append(p) }

    /// Whether a barrier or a board is right in front of someone standing at `p` with their feet at `height`, its foot level
    /// with theirs, so that they can lean on it.
    func rail(near p: SIMD2<Float>, height: Float) -> Bool {
        rails.contains { r in
            guard abs(r.a.y - height) < 1.5 else { return false }
            let a = SIMD2(r.a.x, r.a.z), d = SIMD2(r.b.x, r.b.z) - a, l = max(simd_length(d), 0.01)
            // (With both hands on this length of it.)
            let t = simd_dot(p - a, d) / l
            guard t > 0.2, t < l - 0.2 else { return false }
            let across = simd_distance(p, a + d / l * t)
            // (Its top may be a little higher against them than its own height, on a verge that falls away: never lower, or their
            // hands would be in the air.)
            let over = r.a.y + (r.b.y - r.a.y) * t / l - height
            return across > 0.28 && across < 0.5 && over > -0.1 && over < 0.32
        }
    }

    /// Whether someone at `p` has a board between them and the road.
    func behindBoard(_ p: SIMD2<Float>) -> Bool {
        boarded.contains { r in
            let d = r.b - r.a, l = max(simd_length(d), 0.01), t = simd_dot(p - r.a, d) / l
            return t > -0.15 && t < l + 0.15 && simd_distance(p, r.a + d / l * t) < 5
        }
    }

    /// Whether `p` is at a gap in a run of boards.
    func betweenBoards(_ p: SIMD2<Float>) -> Bool { boarded.contains { min(simd_distance($0.a, p), simd_distance($0.b, p)) < 4 } && !behindBoard(p) }

    /// `p`, or a step back from the barrier or board it's too close to: one is straight where the road bends.
    func behindRail(_ p: SIMD3<Float>) -> SIMD3<Float> {
        for r in rails where abs(r.a.y - p.y) < 1.5 {
            let a = SIMD2(r.a.x, r.a.z), d = SIMD2(r.b.x, r.b.z) - a, l = max(simd_length(d), 0.01), q = SIMD2(p.x, p.z)
            let t = simd_dot(q - a, d) / l
            guard t > -0.3, t < l + 0.3 else { continue }
            let v = q - (a + d / l * t), across = simd_length(v)
            if across < CrowdRig.railOut, across > 0.05 {
                let to = q + v / across * (CrowdRig.railOut - across)
                return SIMD3(to.x, p.y, to.y)
            }
        }
        return p
    }
}

/// Where the houses of a map of a real place stand near its roads, for its people to come out of: its props.json's own
/// houses (`base:cottage-gable-low`; AGENTS.md, "villages.json": a house model's name ends in its form and roof) and the
/// buildings `bikar map from-gpx` bakes into tiles (`osm-4995-5003`). Empty for a map that isn't of a real place or hasn't
/// any.
struct Homes: Sendable {
    private var cells = Set<SIMD2<Int32>>()
    static let reach: Float = 38
    private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 12).rounded(.down)), Int32((p.y / 12).rounded(.down))) }

    var isEmpty: Bool { cells.isEmpty }

    /// Whether there's a house within `reach` of `p` (a point on a road).
    func near(_ p: SIMD2<Float>) -> Bool {
        let k = Self.key(p), n = Int32(Self.reach / 12)
        for j in -n...n { for i in -n...n where cells.contains(k &+ SIMD2(i, j)) { return true } }
        return false
    }

    private static let cache = LockedBox<(key: String, homes: Homes)?>(nil)

    static func of(_ w: WorldModel) -> Homes {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.homes }
        let homes = make(w)
        cache.withLock { $0 = (w.key, homes) }
        return homes
    }

    /// One of Bikar's houses, by the form and roof every house model's name ends in (AGENTS.md, "villages.json").
    static func isHouse(_ name: String) -> Bool {
        name.hasPrefix("base:") && (name.hasSuffix("-flat") || name.contains("-gable-") || name.contains("-hip-"))
    }
    /// A tile of a real place's buildings (`osm-roads-…` are its side roads and `osm-clear` the ground kept for them).
    static func isTile(_ name: String) -> Bool { name.hasPrefix("osm-") && !name.hasPrefix("osm-roads") && name != "osm-clear" }

    private static func make(_ w: WorldModel) -> Homes {
        var out = Homes()
        guard w.design.geoOrigin != nil else { return out }
        let plan = MapPlacements.plan(w)
        guard let content = plan.content else { return out }
        func add(_ p: SIMD2<Float>) { if w.index.nearest(p, within: RouteMap.halfWidth + Self.reach) != nil { out.cells.insert(key(p)) } }
        for c in plan.copies {
            guard case .model(let name) = c.thing else { continue }
            if isHouse(name) {
                add(c.at)
            } else if isTile(name) {
                // (A tile's own frame: what stands higher than a person in it.)
                let t = simd_float4x4.place(SIMD3(c.at.x, 0, c.at.y), yaw: c.yaw, scale: c.scale)
                var seen = Set<SIMD2<Int32>>()
                for sq in KeepOut.squares(MapPlacements.ref(name, content)) where sq.y1 - sq.y0 > 2 {
                    let q = t * SIMD4(sq.mid.x, 0, sq.mid.y, 1), p = SIMD2(q.x, q.z)
                    if seen.insert(key(p)).inserted { add(p) }
                }
            }
        }
        return out
    }
}
