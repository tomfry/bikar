import Foundation
import simd
import BikarCore

/// How the ground lies under something level that's set down on it.
extension RouteDressing {
    /// The lowest and highest ground at `p` and round it, `points` of them `radius` metres out (the first at `turn`
    /// radians) and as many half way: what a level floor there would hang over, or be buried in.
    static func lie(_ ground: GroundAt, _ p: SIMD3<Float>, radius: Float, points: Int = 8, turn: Float = 0) -> (low: Float, high: Float) {
        var low = ground(p), high = low
        for k in 0..<points {
            let a = turn + Float(k) / Float(points) * 2 * .pi
            for r in [radius, radius / 2] {
                let h = ground(p + SIMD3(cos(a), 0, sin(a)) * r)
                low = min(low, h)
                high = max(high, h)
            }
        }
        return (low, high)
    }
}

/// What people have put beside the roads of a country nobody lives in (Mars), by rule: a habitat, a solar farm, a dish,
/// the road's marker lights. On a map whose crowd there gathers round a base (crowds.json's `gather`: `Gathering`), they
/// keep near that base, and beyond it there's one lone habitat and the open country; on any other map they come round at
/// their set distances all the way. `RouteDressing` builds them, and the roadside's scenes and the ground's scatter keep
/// off them, all from here, so they agree.
enum Outposts {
    /// What comes round: every `period` metres of road, first at `phase`; the ground it takes along the road before and
    /// after its spot, and across it from the road's edge.
    enum Piece: CaseIterable {
        case habitat, solarFarm, dish

        var period: Double { switch self { case .habitat: 1900; case .solarFarm: 2300; case .dish: 3100 } }
        var phase: Double { switch self { case .habitat: 600; case .solarFarm: 1400; case .dish: 300 } }
        var before: Double { switch self { case .habitat: 16; case .solarFarm: 34; case .dish: 4 } }
        var after: Double { switch self { case .habitat: 36; case .solarFarm: 34; case .dish: 4 } }
        // (The solar farm's clearing starts 1.5 m short of its first row: a rock is as wide as it's scaled, and one
        // whose middle stands just outside the row would reach into it.)
        var near: Float { switch self { case .habitat: 18; case .solarFarm: 9.5; case .dish: 36 } }
        var far: Float { switch self { case .habitat: 48; case .solarFarm: 47; case .dish: 44 } }
    }

    /// How near the base they stand, and how near it the road is lit as a street is.
    static let reach: Float = 1000, litReach: Float = 500

    /// Whether the road at `s` is within `within` metres of a base its country's crowd gathers round; true all the way on a
    /// map with no such rule.
    static func settled(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double, within: Float = reach) -> Bool {
        guard let rule = Gathering.rule(w, .mars) else { return true }
        let p = road.line.position(min(max(s, 0), road.line.length))
        return rule.sites.contains { simd_distance($0, p) <= within }
    }

    /// Whether one stands at its spot `s`: near the base, or the first habitat of a ridden road.
    static func stands(_ piece: Piece, _ w: WorldModel, _ road: RouteDressing.Road, _ s: Double) -> Bool {
        if settled(w, road, s) { return true }
        return piece == .habitat && s < piece.period && road.id < 1000
    }

    // MARK: The habitat's ground

    /// Where a habitat stands: along the road, its side, and its two domes' floors.
    struct Habitat: Sendable {
        var s: Double
        var side: Float
        var floors: (Float, Float)
    }

    private static let cache = LockedBox<(key: String, spots: [String: Habitat?])>(("", [:]))

    /// The habitat whose spot is `s`: on ground level enough for its domes, on either side of the road and up to 80 m
    /// either way of the spot (nil where there's none). The first of a road takes the most level there is.
    static func habitat(_ w: WorldModel, _ road: RouteDressing.Road, at s: Double) -> Habitat? {
        guard stands(.habitat, w, road, s) else { return nil }
        let key = "\(road.id)/\(Int(s))"
        if let hit = cache.withLock({ $0.key == w.key ? $0.spots[key] : nil }) { return hit }
        let found = find(w, road, s)
        cache.withLock {
            if $0.key != w.key { $0 = (w.key, [:]) }
            $0.spots[key] = .some(found)
        }
        return found
    }

    private static func find(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double) -> Habitat? {
        let hw = RouteMap.halfWidth
        let ground = RouteDressing.groundAt(w), zones = RaceZones.of(w)
        // Its two sides in turn, the first set by where it is.
        let first: Float = (Int(s / Piece.habitat.period) + road.id) % 2 == 0 ? -1 : 1
        var best: (spread: Float, habitat: Habitat)?
        for ds in [0.0, 40, -40, 80, -80] {
            let at = s + ds
            guard at > 20, at < road.line.length - 40, !meetsOthers(w, road, at) else { continue }
            let f = road.frame(at)
            for side in [first, -first] {
                let (p, q) = RouteDressing.habitatDomes(f, side: side)
                guard RouteDressing.farFromKerbs(w, p, half: 10), RouteDressing.farFromKerbs(w, q, half: 7),
                      RouteDressing.clear(w, road, at, p, 10), RouteDressing.clear(w, road, at, q, 7),
                      !zones.blocks(road: road.id, s0: at - 12, s1: at + 32, side: side, inner: hw + 21) else { continue }
                let a = RouteDressing.lie(ground, p, radius: 9), b = RouteDressing.lie(ground, q, radius: 6)
                // (One floor for both: the lower dome's footings reach 4.5 m down.)
                let spread = max(a.high - a.low, b.high - b.low, abs(a.low - b.low))
                let habitat = Habitat(s: at, side: side, floors: (a.low - 0.3, b.low - 0.3))
                if spread <= 2 { return habitat }
                if spread < best?.spread ?? .infinity { best = (spread, habitat) }
            }
        }
        // Dug into a bank at most as deep as a dome's wall is high.
        guard s < Piece.habitat.period, let best, best.spread < 4 else { return nil }
        return best.habitat
    }

    /// Whether a habitat at `s` would share its stretch of road with a solar farm or a dish, on whichever side they are.
    private static func meetsOthers(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double) -> Bool {
        let mine = Piece.habitat
        for piece in [Piece.solarFarm, .dish] {
            for at in spot(piece, near: s, reach: 100) where stands(piece, w, road, at) {
                if s - mine.before < at + piece.after, s + mine.after > at - piece.before { return true }
            }
        }
        return false
    }

    // MARK: Their ground

    /// The spots of one piece within reach of `s`: where it stands and its own frame's distance along the road.
    private static func spot(_ piece: Piece, near s: Double, reach: Double) -> [Double] {
        let k = ((s - piece.phase) / piece.period).rounded()
        return [k - 1, k, k + 1].filter { $0 >= 0 }.map { piece.phase + $0 * piece.period }.filter { abs($0 - s) <= reach }
    }

    /// Whether a point beside `road` at `s`, `out` metres from its edge on `side`, is on ground one of them takes.
    static func takes(_ w: WorldModel, _ road: RouteDressing.Road, s: Double, out: Float, side: Float) -> Bool {
        for piece in Piece.allCases where out >= piece.near && out <= piece.far {
            for at in spot(piece, near: s, reach: 80 + piece.after) where stands(piece, w, road, at) {
                if piece == .habitat {
                    guard let h = habitat(w, road, at: at), h.side == side else { continue }
                    if s >= h.s - piece.before, s <= h.s + piece.after { return true }
                } else if s >= at - piece.before, s <= at + piece.after {
                    return true
                }
            }
        }
        return false
    }

    /// Whether a roadside scene `reach` metres long at `s` would stand on any of them, or on a rover.
    static func reserves(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double, reach: Float) -> Bool {
        let r = Double(reach)
        for piece in Piece.allCases {
            for at in spot(piece, near: s, reach: 80 + piece.after + r) where stands(piece, w, road, at) {
                let middle: Double
                if piece == .habitat {
                    guard let h = habitat(w, road, at: at) else { continue }
                    middle = h.s
                } else {
                    middle = at
                }
                if s > middle - piece.before - 2 - r, s < middle + piece.after + 2 + r { return true }
            }
        }
        return false
    }

    // MARK: Its rocks

    /// How thickly the ground's scatter lays its rocks (a share of its 7 m cells): in patches, and half as many again on
    /// scarps and crater rims, whose rock breaks up where it stands.
    static func rockDensity(clump: Float, slope: Float) -> Float {
        (0.05 + 0.12 * sstep(0.15, 0.5, clump)) * (1 + 0.5 * sstep(0.1, 0.18, slope))
    }

    /// A rock's size, times its model's, for an even roll (0–1): from a third to over half as big again, small ones by far
    /// the most common. (The loose stones between are the forests' book's: `Hedgerows.stones`.)
    static func rockSize(_ roll: Float) -> Float { 0.35 + 1.25 * roll * roll }

    /// How much further than on the level a rock of Mars goes into ground this steep (`slope`, 1 less its normal's rise), so
    /// the ground on its downhill side doesn't fall away from under it: what the slope drops over half its width, less what
    /// the model already has under its foot; never so far that less than about half of it shows.
    static func rockSink(_ kind: PropKit.Kind, scale s: Float, slope: Float) -> Float {
        let rock: (half: Float, under: Float, most: Float)
        switch kind {
        case .marsRock: rock = (1, 0.47, 0.6)
        case .marsBoulder: rock = (2.2, 0.81, 1.05)
        default: return 0
        }
        let up = max(1 - slope, 0.1)
        return min(max((1 / (up * up) - 1).squareRoot() * rock.half - rock.under, 0), rock.most) * s
    }

    // MARK: The marker lights

    /// Whether the road has a marker light at `s` (a multiple of 20 m), on which side, and whether it's one of a street's
    /// two colours: every 20 m by the base; beyond it every 60 m, and every 20 m round the outside of a tight bend.
    static func marker(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double) -> (side: Float, blue: Bool)? {
        let k = Int(s / 20)
        if settled(w, road, s, within: litReach) { return (k % 2 == 0 ? -1 : 1, k % 2 == 0) }
        let a = road.line.direction(max(s - 10, 0)), b = road.line.direction(min(s + 10, road.line.length))
        let turn = simd_dot(b, SIMD2(-a.y, a.x))
        // (20 m of an 80 m bend turns the road a quarter of a radian.)
        if abs(turn) > 0.25 { return (turn > 0 ? -1 : 1, false) }
        guard k % 3 == 0 else { return nil }
        return (k % 6 == 0 ? -1 : 1, false)
    }
}

// MARK: - The grid country's pyramids

extension RouteDressing {
    /// A pyramid of light out in the grid country, `out` metres from the road's centre at `s`: seated on the lowest ground
    /// under its base, on ground level enough for it, clear of every road, scene, building and landmark. Where there's no room
    /// it tries four other spots, on dice of its own (so the rest of the chunk's fall the same), and then isn't built.
    static func placePyramid(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ zones: RaceZones, side: Float, out: Float, size: Float) {
        let f = road.frame(s), yaw = yawFacing(f.d), ground = groundAt(w)
        var dice = SeededRNG(seed: UInt64(bitPattern: Int64(road.id + 7)) &* 7_368_787 &+ UInt64(s))
        let landmarks = RoadsideScenes.landmarkSpots(w)
        var side = side, out = out
        for _ in 0..<5 {
            let p = off(f, side, out), at = SIMD2(p.x, p.z)
            // (Its corners stand `size` × 0.71 out, at its own turn: every other one of the eight.)
            let reach = size * 0.71
            let seat = lie(ground, p, radius: reach, turn: yaw + .pi / 4)
            if seat.high - seat.low <= size * 0.35, seat.low > (w.waterLevel ?? -100_000) + 0.5, clear(w, road, s, p, reach + 3),
               farFromKerbs(w, p, half: reach), !RoadsideScenes.blocks(w, at, margin: reach), !Backstreets.blocks(w, at, margin: reach),
               !landmarks.contains(where: { simd_distance($0, at) < reach + 70 }) {
                let base = SIMD3(p.x, seat.low - 0.5, p.z)
                if place(&ch, w, zones, {
                    pyramid(&$0, base, size: size, yaw: yaw)
                    $0.note(.oblong(.country, "pyramid", base, SIMD3(size, size, size), yaw: -yaw)) // (a prism turns the other way)
                }) { return }
            }
            side = Bool.random(using: &dice) ? 1 : -1
            out = RouteMap.halfWidth + Float.random(in: 60...260, using: &dice)
        }
    }
}
