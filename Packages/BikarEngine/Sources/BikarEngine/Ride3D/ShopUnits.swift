import Foundation
import simd
import BikarCore
import BikarModelKit

/// Whose shop each bay of a building's ground floor is. A shop on a street corner is one shop: the bays that meet there,
/// and the cut-off or rounded corner between them, are one unit, with one name, one window and one fascia, level all the
/// way round. It's worked out from the building alone, so it's the same from either street, on every phone and at every
/// graphics level.
extension Landmarks.CityBuild {
    /// One shop: which building it's in (`seed`), its number along the building's walls (a corner's bays share one) and
    /// where it stands (a corner shop's at its corner).
    struct ShopUnit: Equatable {
        var seed: UInt32
        var number: Int
        var at: SIMD2<Float>
        var corner = false
        /// How many shops on from the one its place gives it, so that it isn't its neighbour's double.
        var on = 0
    }

    /// The trade `unit` is in: which of the painted shops of its front's sheet (`look`) it shows. This is the one place that picks it, and
    /// it's asked once a unit, so whatever it goes by a corner has one shop.
    static func trade(_ unit: ShopUnit, on look: CityFacades.Look) -> Int {
        look.pick?(unit) ?? look.only.pick(Int(unit.seed >> 7) + unit.number) ?? (Int(unit.seed >> 7) + unit.number) % max(look.sheet, 1)
    }

    /// Two walls that meet at a corner of a building, each with a street in front of it: the walls (by where they start in
    /// the ring), the short ones of the cut-off corner between them, and how far the street turns.
    struct Corner {
        var before: Int
        var after: Int
        var cut: [Int]
        var at: SIMD2<Float>
        var turn: Float
    }

    /// The corners of a ring (its building to the left) between walls that are `on` a street, no more than `most` metres of
    /// cut-off corner between them.
    static func corners(_ ring: [SIMD2<Float>], on: [Bool], most: Float = 7) -> [Corner] {
        let n = ring.count
        func edge(_ i: Int) -> SIMD2<Float> { ring[(i + 1) % n] - ring[i % n] }
        func angle(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { atan2(a.x * b.y - a.y * b.x, simd_dot(a, b)) }
        var out: [Corner] = []
        for i in 0..<n where on[i] {
            var cut: [Int] = [], long: Float = 0, j = (i + 1) % n
            while j != i, !on[j], long <= most {
                let l = simd_length(edge(j))
                if l > 0.05 { cut.append(j); long += l }
                j = (j + 1) % n
            }
            guard j != i, long <= most else { continue }
            let turn = angle(edge(i), edge(j))
            // (Round the outside of a corner, each short wall turning the same way: not in and out of a doorway.)
            guard turn > 0.42, turn < 2.75, cut.allSatisfy({ (-0.12...turn + 0.12).contains(angle(edge(i), edge($0))) }) else { continue }
            let a = ring[(i + 1) % n], b = ring[j]
            out.append(Corner(before: i, after: j, cut: cut, at: (a + b) / 2, turn: turn))
        }
        return out
    }

    /// A building's ground floor bay by bay.
    struct ShopLine {
        /// One bay, from its right-hand end as you face it: bay `k` of `of` on part `part` of the wall `edge`.
        struct Bay {
            var edge: Int
            var part: Int
            var k: Int
            var of: Int
            var a: SIMD2<Float>
            var b: SIMD2<Float>
            /// The first bay of its shop: its own number, but for a corner's.
            var shop: Int
            /// The pavement's height and its head, where it's a corner's: the same for all of them.
            var ground: Float?
            var head: Float?
            var unit = ShopUnit(seed: 0, number: 0, at: .zero)
        }

        /// A short wall between a corner's bays: the shares of the whole cut from `t0` to `t1`, how long the cut is, and one of
        /// the bays whose shop it is.
        struct Cut {
            var t0: Float
            var t1: Float
            var long: Float
            var bay: Int
        }

        var bays: [Bay] = []
        /// Each part of each wall's facade and first bay.
        var parts: [SIMD2<Int>: (look: CityFacades.Look, first: Int, count: Int)] = [:]
        var cuts: [Int: Cut] = [:]
        var corners: [Corner] = []

        /// The bays of the wall `edge`'s part `part`.
        func bays(_ edge: Int, _ part: Int) -> ArraySlice<Bay> {
            guard let p = parts[SIMD2(edge, part)] else { return [] }
            return bays[p.first..<p.first + p.count]
        }
    }

    /// The ground floor of the walls of `ring` that are `on` a street, each wall in its `sections`, from `y0` up to `y1`:
    /// `storey` a section's height of storey, `sill` the ground along a wall.
    static func shopLine(_ ring: [SIMD2<Float>], on: [Bool], sections: [[Section]], floor: GroundFloor, hash h: UInt32, y0: Float, y1: Float,
                         storey: (Section) -> Float, sill: ((SIMD2<Float>, SIMD2<Float>) -> Float)?) -> ShopLine {
        var out = ShopLine()
        out.corners = corners(ring, on: on)
        // The parts of the walls that meet at a corner have one kind of front between them.
        var kin: [SIMD2<Int>: SIMD2<Int>] = [:]
        func root(_ p: SIMD2<Int>) -> SIMD2<Int> { var p = p; while let q = kin[p] { p = q }; return p }
        for c in out.corners {
            let a = root(SIMD2(c.before, sections[c.before].count - 1)), b = root(SIMD2(c.after, 0))
            if a != b { if (a.x, a.y) < (b.x, b.y) { kin[b] = a } else { kin[a] = b } }
        }
        for i in ring.indices where on[i] {
            for (k, s) in sections[i].enumerated() {
                let r = root(SIMD2(i, k)), look = floor.one(sections[r.x][r.y].hash), first = out.bays.count
                let l = simd_distance(s.a, s.b), n = max(Int(Landmarks.facadeBays(l, spacing: look.bay)), 1)
                func point(_ q: Int) -> SIMD2<Float> { q <= 0 ? s.a : (q >= n ? s.b : s.a + (s.b - s.a) * (Float(q) / Float(n))) }
                for q in 0..<n { out.bays.append(.init(edge: i, part: k, k: q, of: n, a: point(q), b: point(q + 1), shop: first + q)) }
                out.parts[SIMD2(i, k)] = (look, first, n)
            }
        }
        // A corner's bays are one shop, on the higher of their pavements and no taller than the lower of their heads.
        func shop(_ k: Int) -> Int { var k = k; while out.bays[k].shop != k { k = out.bays[k].shop }; return k }
        var met = Set<Int>(), spots: [Int: SIMD2<Float>] = [:]
        for c in out.corners {
            let p = out.parts[SIMD2(c.before, sections[c.before].count - 1)]!, q = out.parts[SIMD2(c.after, 0)]!
            guard p.look.byBay else { continue }
            let a = p.first + p.count - 1, b = q.first, lead = min(shop(a), shop(b))
            out.bays[shop(a)].shop = lead
            out.bays[shop(b)].shop = lead
            met.formUnion([a, b])
            spots[a] = c.at
            spots[b] = spots[b] ?? c.at
            let long = c.cut.reduce(Float(0)) { $0 + simd_distance(ring[$1], ring[($1 + 1) % ring.count]) }
            var t: Float = 0
            for e in c.cut {
                let l = simd_distance(ring[e], ring[(e + 1) % ring.count]) / long
                out.cuts[e] = .init(t0: t, t1: t + l, long: long, bay: a)
                t += l
            }
        }
        for k in out.bays.indices { out.bays[k].shop = shop(k) }
        var level: [Int: (ground: Float, head: Float)] = [:]
        for k in met {
            let g = max(sill?(out.bays[k].a, out.bays[k].b) ?? y0, y0), s = out.bays[k].shop
            level[s] = (max(level[s]?.ground ?? g, g), .greatestFiniteMagnitude)
        }
        for k in met {
            let b = out.bays[k], g = level[b.shop]!.ground, y = foot(y1, over: g, y0: y0, storey: storey(sections[b.edge][b.part]), floor: floor.height)
            level[b.shop]!.head = min(level[b.shop]!.head, floor.head(g, under: y < y1 - 0.05 ? y : y1))
        }
        // Numbered along the walls, on round a corner, so next door is always another shop.
        var numbers: [Int: Int] = [:], number = 0, edge = -1
        for k in out.bays.indices {
            let b = out.bays[k], corner = met.contains(k)
            if b.edge != edge {
                edge = b.edge
                if numbers[b.shop] == nil { number = max(edge * 5, 0) }
            }
            let own = numbers[b.shop] ?? number
            numbers[b.shop] = own
            number = own + 1
            out.bays[k].unit = ShopUnit(seed: h, number: own, at: corner ? spots[b.shop] ?? spots[k]! : (b.a + b.b) / 2, corner: corner)
            if corner { (out.bays[k].ground, out.bays[k].head) = (level[b.shop]!.ground, level[b.shop]!.head) }
        }
        // (Where the walls come back round to the first shop, the last one before it isn't its double.)
        for k in out.bays.indices.dropFirst() where met.contains(k) && !met.contains(k - 1) && out.bays[k - 1].edge == out.bays[k].edge {
            if let p = out.parts[SIMD2(out.bays[k].edge, out.bays[k].part)], trade(out.bays[k].unit, on: p.look) == trade(out.bays[k - 1].unit, on: p.look) {
                out.bays[k - 1].unit.number += 1
            }
        }
        // (Nor, where a shop goes by its place, is any the double of the one before it.)
        for k in out.bays.indices.dropFirst() where out.bays[k].edge == out.bays[k - 1].edge && out.bays[k].shop != out.bays[k - 1].shop {
            guard let p = out.parts[SIMD2(out.bays[k].edge, out.bays[k].part)], p.look.pick != nil else { continue }
            let j = met.contains(k) ? k - 1 : k
            func double(_ i: Int) -> Bool {
                i > 0 && i < out.bays.count && out.bays[i].edge == out.bays[i - 1].edge && trade(out.bays[i].unit, on: p.look) == trade(out.bays[i - 1].unit, on: p.look)
            }
            for _ in 0..<3 where !met.contains(j) && double(k) { out.bays[j].unit.on += 1; if j < k, double(j) { out.bays[j].unit.on += 1 } }
        }
        return out
    }

    /// Where a wall's windows start: whole storeys down from its top, the lowest at or above the ground and the ground floor.
    static func foot(_ y1: Float, over ground: Float, y0: Float, storey: Float, floor: Float) -> Float {
        let whole = ((y1 - ground - floor) / storey + 0.002).rounded(.down)
        return max(y1 - max(whole, 0) * storey, y0)
    }

    /// A corner shop's front carried across the cut-off corner `cut`, from `p` to `q`: the whole of it where there's room, or
    /// its window with its fascia's colour over it.
    static func turn(_ kit: inout Landmarks.Kit, _ look: CityFacades.Look, cell c: Int, _ cut: ShopLine.Cut, _ p: SIMD2<Float>, _ q: SIMD2<Float>, _ ground: Float, _ head: Float, _ tint: SIMD3<Float>) {
        let uv = look.uvs(c)
        func piece(_ x0: Float, _ x1: Float, _ v0: Float, _ v1: Float) {
            // (Shares across the bay from its right-hand end as you face it, and up it from its foot.)
            func at(_ x: Float, _ v: Float) -> SIMD2<Float> { SIMD2(uv.foot.x + (uv.head.x - uv.foot.x) * x, uv.foot.y + (uv.head.y - uv.foot.y) * v) }
            pane(&kit, look, p, q, ground + (head - ground) * v0, ground + (head - ground) * v1, tint, at(x0, v0), at(x1, v1))
        }
        guard cut.long < look.bay * 0.45 else { return piece(cut.t0, cut.t1, 0, 1) }
        let door = c < look.shops.count ? Float(look.shops[c].door) : 0.5, window: SIMD2<Float> = door < 0.4 ? [0.12, 0.34] : [0.66, 0.88]
        let x = SIMD2(window.x + (window.y - window.x) * cut.t0, window.x + (window.y - window.x) * cut.t1), sill = 1 - (look.sign?.y ?? 0)
        piece(x.x, x.y, 0, sill)
        if sill < 1 { piece(0.922, 0.934, sill, 1) }
    }
}

extension CityFacades.Look {
    /// A sheet of a few wide bays, each a shop of its own.
    var byBay: Bool { !(cells > 4 || bay < 4) }
    /// How many shops it has.
    var sheet: Int { Int(cells * cells) }
}
