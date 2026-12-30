import Foundation
import simd
import BikarCore
import BikarModelKit

/// A long wall along a street as the houses it's really made of (city-kit.json's `fronts`): divided every dozen metres or so,
/// each with its own colour, windows and height of storey, and, along the road you ride, its sills, courses, bay windows,
/// balconies, cornice and roof standing out from it. What each looks like is the kit's; where the lines fall and which front
/// goes between them comes from the building's own hash, so it's the same on every phone.
extension Landmarks.CityBuild {
    /// One stretch of a wall, from its right-hand end as you face it: a whole wall, or one front of a divided one.
    struct Section {
        var a: SIMD2<Float>
        var b: SIMD2<Float>
        var hash: UInt32 = 0
        var front: CityKit.Front?
        var facade: CityFacades.Look?
        var storey: Float?
        var tint: SIMD3<Float>?
        /// One of several along its wall, rather than all of it.
        var divided = false

        init(_ a: SIMD2<Float>, _ b: SIMD2<Float>, hash: UInt32 = 0) { (self.a, self.b, self.hash) = (a, b, hash) }

        /// The kind of windows on storey `k` of `n`, counted from the foot.
        func kind(_ k: Int, of n: Int, _ look: CityFacades.Look, floored: Bool, between: Bool = false) -> CityKit.Facade.Kind? {
            guard let front else { return look.kinds.first }
            if between, k < n - 1 || n <= 2 { return look.kind(front.between[Int((hash >> 13) % UInt32(front.between.count))]) }
            let list = k == 0 && floored ? front.first : (k == n - 1 && n > 2 ? front.top : front.middle)
            return look.kind(list.isEmpty ? nil : list[Int((hash >> 9) % UInt32(list.count))])
        }

        /// `n` storeys as runs of the sheet's rows, from the foot up: how many storeys up each starts, how many it has, and its
        /// top row.
        func storeys(_ n: Int, _ look: CityFacades.Look, floored: Bool, between: Bool = false) -> [(from: Int, count: Int, row: Int)] {
            var out: [(from: Int, count: Int, row: Int)] = []
            var k = 0
            while k < n {
                guard let kind = kind(k, of: n, look, floored: floored, between: between) else { break }
                var count = 1
                while count < kind.rows.count, k + count < n, self.kind(k + count, of: n, look, floored: floored, between: between) == kind { count += 1 }
                // (One storey of a kind with several rows takes any of them.)
                let spare = kind.rows.count - count
                out.append((k, count, kind.rows.lowerBound + (spare > 0 ? Int(hash >> 5) % (spare + 1) : 0)))
                k += count
            }
            return out
        }

        /// Whether bay `i` of `n` is one of its front's `between` ones: never at an end.
        func between(_ i: Int, of n: Int) -> Bool {
            guard let front, front.every > 1, !front.between.isEmpty, n > 2, i > 0, i < n - 1 else { return false }
            return (i + ((n - 1) % front.every + 1) / 2) % front.every == front.every - 1
        }

        /// The bays from share `t0` to `t1` of a wall of `n` in runs alike: where each starts and ends, in shares of the wall.
        func runs(_ n: Int, _ t0: Float, _ t1: Float) -> [(t0: Float, t1: Float, between: Bool)] {
            guard let front, front.every > 1, !front.between.isEmpty, n > 2 else { return [(t0, t1, false)] }
            var out: [(t0: Float, t1: Float, between: Bool)] = []
            for i in 0..<n {
                let a = max(Float(i) / Float(n), t0), b = min(Float(i + 1) / Float(n), t1), own = between(i, of: n)
                guard b > a + 0.0001 else { continue }
                if let last = out.last, last.between == own { out[out.count - 1].t1 = b } else { out.append((a, b, own)) }
            }
            return out
        }
    }

    /// A stretch as `walls` laid it: where its windows start and how many there are, for what's put on it.
    struct Laid {
        var section: Section
        var edge = 0
        var foot: Float
        var pavement: Float
        var storey: Float
        var storeys: Int
        var bays: Int
        /// It has a ground floor under its windows.
        var floored: Bool
        var divided: Bool { section.divided }

        init(section: Section, foot: Float, pavement: Float, storey: Float, storeys: Int, bays: Int, floored: Bool) {
            (self.section, self.foot, self.pavement, self.storey, self.storeys, self.bays, self.floored) = (section, foot, pavement, storey, storeys, bays, floored)
        }
    }

    /// How one building's walls are divided; nil for a style without `fronts`.
    struct Fronts {
        let w: WorldModel
        let look: CityLook
        let height: Float
        let centre: SIMD2<Float>
        let hash: UInt32
        /// Another part of the building stands on its roof.
        let carries: Bool
        private let fronts: [CityKit.Front]
        private let facades: [CityFacades.Look?]
        private let colours: [SIMD3<Float>]
        private let tint: SIMD3<Float>
        /// Its walls as already divided: the near and the far copy have the same.
        private final class Divided { var walls: [SIMD4<Float>: [Section]] = [:] }
        private let divided = Divided()

        init?(_ w: WorldModel, _ look: CityLook, _ b: CityWorld.Building, centre: SIMD2<Float>, hash: UInt32, carries: Bool = false) {
            guard b.kind == 0, !b.period, let style = look.style(b.style), style.windows, !style.fronts.isEmpty else { return nil }
            (self.w, self.look, self.centre, self.hash, self.carries, height) = (w, look, centre, hash, carries, b.height)
            fronts = style.fronts.compactMap { look.kit.fronts[$0] }
            facades = fronts.map { look.facade($0.facade ?? style.facade) }
            colours = style.colors
            tint = Landmarks.CityBuild.tint(b.style, hash, look)
        }

        /// How far the wall from `a` to `b` is from the road you ride, if it looks towards it; nil beyond `within`.
        private func road(_ a: SIMD2<Float>, _ b: SIMD2<Float>, within: Float) -> Float? {
            let m = (a + b) / 2, d = b - a
            var best: Float?
            for p in [m, a + d * 0.1, b - d * 0.1] {
                guard let hit = w.index.nearest(p, within: within), simd_dot(hit.foot - p, SIMD2(d.y, -d.x)) > 0 else { continue }
                best = min(best ?? hit.dist, hit.dist)
            }
            return best
        }

        /// Whether a long wall square to the road you ride looks out along it, with nothing close in front: the end of a block
        /// at a crossing or a bridge, seen all the way up to it.
        private func seenAlong(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
            let l = simd_distance(a, b), reach = look.n("front.near")
            guard RoadsideScenes.level != .smooth, l >= look.n("front.least") else { return false }
            let m = (a + b) / 2, d = (b - a) / l, out = SIMD2(d.y, -d.x)
            guard w.index.nearest(m, within: reach) != nil, let ahead = w.index.nearest(m + out * reach, within: reach) else { return false }
            return simd_dot(ahead.foot - m, out) > reach / 3 && ![Float(1), 10, 20].contains { w.city?.buildingsIndex.contains(m + out * $0) ?? false }
        }

        /// The wall from `a` to `b` divided: whole if it's short or not in sight of the road. The lines fall at the same places
        /// along the street for every part of a building, so a tower's fronts stand over its podium's.
        func sections(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> [Section] {
            let key = SIMD4(a.x, a.y, b.x, b.y)
            if let done = divided.walls[key] { return done }
            let made = divide(a, b)
            divided.walls[key] = made
            return made
        }

        private func divide(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> [Section] {
            let whole = Section(a, b, hash: hash), l = simd_distance(a, b)
            guard l > 0.05, road(a, b, within: look.n("front.reach")) != nil || seenAlong(a, b) else { return [whole] }
            let d = (b - a) / l, wide = look.n("front.width"), s0 = simd_dot(a - centre, d)
            func line(_ k: Int) -> Float { (Float(k) + (Float(Noise.hash(Int32(k), Int32(bitPattern: hash >> 1), 977) % 100) / 100 - 0.5) * 0.6) * wide }
            guard l >= look.n("front.least") else { return [fitted(whole, Int(((s0 + l / 2) / wide).rounded(.down)), divided: false)] }
            var cuts: [(t: Float, k: Int)] = [], k = Int((s0 / wide).rounded(.down)) - 1
            while line(k + 1) < s0 + wide * 0.4 { k += 1 }
            cuts.append((0, k))
            while line(k + 1) < s0 + l - wide * 0.4 {
                k += 1
                cuts.append((line(k) - s0, k))
            }
            return cuts.indices.map { i in
                let t1 = i + 1 < cuts.count ? cuts[i + 1].t : l
                return fitted(Section(i == 0 ? a : a + d * cuts[i].t, i + 1 < cuts.count ? a + d * t1 : b, hash: hash), cuts[i].k, divided: true)
            }
        }

        /// The stretch `s` as front `k` along its street: separate houses, no two neighbours alike, or one block of two kinds of
        /// bay in one colour (`front.block` of buildings).
        private func fitted(_ s: Section, _ k: Int, divided: Bool) -> Section {
            var s = s
            let n = fronts.count, q = k & 0xFFFF, block = Float((hash >> 12) % 100) < look.n("front.block") * 100
            let step = n > 1 ? 1 + Int(hash >> 20) % (n - 1) : 0
            let i = (Int(hash >> 8 & 0xFFF) + (block ? q % 2 : q) * step) % n, front = fronts[i]
            s.front = front
            s.facade = facades[i]
            s.storey = front.storey.map(Float.init)
            s.divided = divided
            s.hash = Noise.hash(Int32(k), Int32(bitPattern: hash >> 1), 4243)
            if divided, !block {
                let list = front.colors.isEmpty ? colours : front.colors
                let shade = look.n("shade.from", 1) + Float(s.hash % UInt32(max(look.n("shade.steps", 1), 1))) / look.n("shade.per", 100)
                s.tint = list[(Int(hash >> 5 & 0xFFF) + q) % list.count] * shade
            } else {
                s.tint = tint
            }
            return s
        }

        // MARK: What stands out from them

        /// Puts the fronts' parts on the walls just laid: beyond `front.near` only the cornice's band and the roofs' outlines,
        /// and from far off and on the lowest graphics level nothing (`plain`: one band round the building, as any block's).
        func dress(_ kit: inout Landmarks.Kit, _ laid: [Laid], _ ring: [SIMD2<Float>], top: Float, flat: Bool) {
            let poly = GroundPolygon(ring)
            for l in laid {
                guard let front = l.section.front else { continue }
                let s = l.section, width = simd_distance(s.a, s.b), d = (s.b - s.a) / width, out = SIMD2(d.y, -d.x), yaw = yawFacing(out)
                let wall = s.tint ?? tint, accent = front.accent ?? wall
                let tints = ["paint": wall, "accent": accent, "paint-top": look.c("house.slate")]
                func put(_ kit: inout Landmarks.Kit, _ slot: String, _ x: Float, _ y: Float, in depth: Float = 0, scale: SIMD3<Float> = .one) {
                    guard let part = front.parts[slot] else { return }
                    let p = s.a + d * x - out * depth
                    look.put(part, &kit, .place(SIMD3(p.x, y, p.y), yaw: yaw, scale: scale), tints: tints)
                }
                let near = road(s.a, s.b, within: look.n("front.near")) != nil && !(w.city?.buildingsIndex.contains((s.a + s.b) / 2 + out * 0.8) ?? false)
                if flat {
                    if near, front.parts["cornice"] != nil {
                        put(&kit, "cornice", width / 2, top, scale: SIMD3(width, 1, 1))
                    } else if l.divided {
                        strip(&kit, s.a, s.b, y0: top - 0.5, y1: top + 0.45, out: 0.18, wall * look.n("cornice.shade", 1))
                    }
                    if l.divided, !carries { roof(&kit, l, front, width, poly, top: top, near: near, put) }
                }
                guard near, l.storeys > 0 else { continue }
                if l.floored { put(&kit, "course", width / 2, l.foot, scale: SIMD3(width, 1, 1)) }
                if l.divided { for x in [Float(0), width] { put(&kit, "pier", x == 0 ? 0.25 : x - 0.25, l.floored ? l.foot : l.pavement, scale: SIMD3(1, top - (l.floored ? l.foot : l.pavement), 1)) } }
                let bay = width / Float(l.bays)
                let oriel = orielBays(l, front, bay, out, d)
                if let facade = s.facade {
                    for n in oriel { self.oriel(&kit, l, facade, at: s.a + d * (Float(n) + 0.5) * bay, d, out, bay, wall, put, x: (Float(n) + 0.5) * bay) }
                    guard !facade.kinds.isEmpty else { continue }
                    // The sills and hoods, as high up as they can be told from the picture's.
                    for k in 0..<min(l.storeys, 3) {
                        guard let kind = s.kind(k, of: l.storeys, facade, floored: l.floored) else { continue }
                        let at = SIMD4<Float>(kind.at), y = l.foot + Float(k) * l.storey, w = (at.z - at.x) * bay + 0.24
                        for n in 0..<l.bays where !oriel.contains(n) {
                            // (The picture runs from the left, the wall from the right.)
                            let x = (Float(n) + 1 - (at.x + at.z) / 2) * bay
                            put(&kit, "sill", x, y + (1 - at.w) * l.storey, scale: SIMD3(w, 1, 1))
                            if k == 0 { put(&kit, "hood", x, y + (1 - at.y) * l.storey, scale: SIMD3(w, 1, 1)) }
                        }
                    }
                }
                if l.floored, oriel.isEmpty, clear(s.a, s.b, out) {
                    for n in 0..<l.bays { put(&kit, "balcony", (Float(n) + 0.5) * bay, l.foot, scale: SIMD3(bay, 1, 1)) }
                }
            }
        }

        /// Nothing over the road, or in another building, a metre or so out from the wall.
        private func clear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ out: SIMD2<Float>) -> Bool {
            [a, (a + b) / 2, b].allSatisfy { w.index.nearest($0 + out * 1.2, within: RouteMap.halfWidth + 1) == nil && !(w.city?.buildingsIndex.contains($0 + out) ?? false) }
        }

        private func orielBays(_ l: Laid, _ front: CityKit.Front, _ bay: Float, _ out: SIMD2<Float>, _ d: SIMD2<Float>) -> [Int] {
            guard front.oriels > 0, l.floored, l.storeys > 1, l.bays > 1, let look = l.section.facade, look.kinds.contains(where: { $0.name == "wide" }), clear(l.section.a, l.section.b, out) else { return [] }
            let first = front.oriels / 2 + (l.bays % front.oriels) / 2
            return Array(stride(from: min(first, l.bays - 1), to: l.bays, by: front.oriels))
        }

        /// A canted bay window up a front's storeys but its top one, a bay of the picture's widest windows folded round its three
        /// sides, between the kit's `foot` and `cap`.
        private func oriel(_ kit: inout Landmarks.Kit, _ l: Laid, _ facade: CityFacades.Look, at c: SIMD2<Float>, _ d: SIMD2<Float>, _ out: SIMD2<Float>, _ bay: Float,
                           _ wall: SIMD3<Float>, _ put: (inout Landmarks.Kit, String, Float, Float, Float, SIMD3<Float>) -> Void, x: Float) {
            guard let kind = facade.kinds.first(where: { $0.name == "wide" }) else { return }
            let half = min(bay, 3) / 2, deep = look.n("front.oriel.out"), cant = look.n("front.oriel.cant"), light = look.n("front.oriel.light")
            let floors = max(l.storeys - 1, 1), scale = SIMD3(half * 2, 1, deep)
            let corners = [c - d * half, c - d * half * (1 - 2 * cant) + out * deep, c + d * half * (1 - 2 * cant) + out * deep, c + d * half]
            let shares: [Float] = [1, 1 - light, light, 0]
            for k in 0..<floors {
                let y = l.foot + Float(k) * l.storey, col = Float((Int(l.section.hash >> 4 & 7) + k * 3) % 8), row = Float(kind.rows.lowerBound)
                for n in 0..<3 {
                    pane(&kit, facade, corners[n], corners[n + 1], y, y + l.storey, wall, SIMD2(col + shares[n], row + 1) / facade.cells, SIMD2(col + shares[n + 1], row) / facade.cells)
                }
            }
            put(&kit, "foot", x, l.foot, 0, scale)
            put(&kit, "cap", x, l.foot + Float(floors) * l.storey, 0, scale)
        }

        /// A front's crown along the roof's edge, where the building's deep enough behind it, its dormers, the chimney stack on
        /// its party wall and what stands on the roof behind.
        private func roof(_ kit: inout Landmarks.Kit, _ l: Laid, _ front: CityKit.Front, _ width: Float, _ poly: GroundPolygon, top: Float, near: Bool,
                          _ put: (inout Landmarks.Kit, String, Float, Float, Float, SIMD3<Float>) -> Void) {
            let s = l.section, d = (s.b - s.a) / width, inward = SIMD2(-d.y, d.x), deep = Float(front.crownDepth)
            func inside(_ x: Float, _ y: Float) -> Bool { let p = s.a + d * x + inward * y; return poly.contains(p) && poly.edgeDistance(p) > 0.2 }
            guard inside(0.5, deep + 0.3), inside(width - 0.5, deep + 0.3), inside(width / 2, deep + 0.3) else { return }
            if front.parts["crown"] != nil {
                let count = front.crownWidth.map { max(Int((width / Float($0)).rounded(.up)), 1) } ?? 1, each = width / Float(count)
                for n in 0..<count { put(&kit, "crown", (Float(n) + 0.5) * each, top, 0, SIMD3(each, 1, 1)) }
            }
            guard near else { return }
            let dormers = Int((width - 1) / 2.8)
            for n in 0..<max(dormers, 0) { put(&kit, "dormer", (Float(n) + 0.5) * width / Float(dormers), top + 0.45, 0.75, .one) }
            if inside(0.6, 2) { put(&kit, "stack", 0.6, top, 1.9, .one) }
            if inside(width / 2, 7), s.hash >> 7 & 1 == 0 { put(&kit, "top", width / 2, top, 5, .one) }
        }

        /// A strip along one wall, a little proud of it, with its top.
        private func strip(_ kit: inout Landmarks.Kit, _ a: SIMD2<Float>, _ b: SIMD2<Float>, y0: Float, y1: Float, out: Float, _ colour: SIMD3<Float>) {
            band(&kit, [a, b], y0: y0, y1: y1, out: out, colour, but: [1])
        }
    }
}
