import Foundation
import simd
import BikarCore
import BikarModelKit

/// Where the data's named shops go on their buildings' walls, a corner shop on both of its streets. The shop mapped nearest a
/// corner has it: its front is on the last bay of each wall and on the cut-off corner between them. Another shop mapped
/// there starts after it.
extension Landmarks.CityBuild {
    /// A named shop as it stands: one front, or a corner shop's two and more, side by side round the corner.
    struct ShopPlace {
        /// One stretch of its front: on the wall at `at`, facing `out`.
        struct Face {
            var at: SIMD2<Float>
            var out: SIMD2<Float>
            var width: Float
            /// How far it reaches past its ends to meet the next, per metre it stands out: on its left as you face it, and its right.
            var left: Float = 0
            var right: Float = 0
            /// Wide enough for the name and a door; a narrow piece of a cut-off corner has its window and fascia alone.
            var whole = true
        }
        /// As the map has it: where it is, its trade, its name.
        var shop: CityDetail.World.Shop
        /// The front the map puts it on first.
        var faces: [Face]
        /// Where the painted board of the bays behind it is, for its fascia to cover.
        var board: (low: Float, high: Float)?
        var corner: Bool { faces.count > 1 }
    }

    /// The bottom and top of the board painted over `bay` of a ground floor, as `walls` draws it: nil where there's none.
    static func board(_ line: ShopLine, _ bay: ShopLine.Bay, _ floor: GroundFloor, y0: Float, y1: Float, storey: Float,
                      sill: (SIMD2<Float>, SIMD2<Float>) -> Float) -> (low: Float, high: Float)? {
        guard let sign = line.parts[SIMD2(bay.edge, bay.part)]?.look.sign else { return nil }
        let ground = bay.ground ?? max(sill(bay.a, bay.b), y0)
        let y = foot(y1, over: ground, y0: y0, storey: storey, floor: floor.height), under = y < y1 - 0.05 ? y : y1
        guard under - ground > floor.height * 0.6 else { return nil }
        let head = min(bay.head ?? .greatestFiniteMagnitude, floor.head(ground, under: under))
        return (head - sign.y * (head - ground), head - sign.x * (head - ground))
    }

    final class NamedShops {
        private let floors: GroundFloors
        private let drawn: DrawnGround
        private var city: CityWorld { floors.city }
        private var look: CityLook { floors.look }
        /// Shops the map has at a corner with no room beside the one that's there.
        private(set) var crowded = 0

        init(_ floors: GroundFloors) {
            self.floors = floors
            drawn = DrawnGround(floors.w)
        }

        /// The shops `near` picks, in the data's order, each where it stands. Every shop on a building is looked at whichever
        /// are asked for, so a corner has the same one on every route.
        func places(_ near: (CityDetail.World.Shop) -> Bool = { _ in true }) -> [ShopPlace] {
            let all = city.detail?.shops ?? []
            var on: [Int: [Int]] = [:], wanted = Set<Int>()
            for (k, s) in all.enumerated() {
                guard let i = city.buildingsIndex.first(containing: s.at - s.out * 0.7) else { continue }
                on[i, default: []].append(k)
                if near(s) { wanted.insert(i) }
            }
            var out: [(Int, ShopPlace)] = []
            for i in wanted { out += place(on[i]!, all, on: i) }
            return out.sorted { $0.0 < $1.0 }.map(\.1).filter { near($0.shop) }
        }

        /// A building's ground floor as `walls` lays it, and where its bays' painted boards are.
        struct Line {
            var line: ShopLine
            var board: (ShopLine.Bay) -> (low: Float, high: Float)?
        }

        func line(_ i: Int) -> (ring: [SIMD2<Float>], line: Line?) {
            let b = city.buildings[i]
            var ring = b.ring
            if signedArea(ring) < 0 { ring.reverse() }
            let middle = centroid(ring), h = hash(middle), style = look.style(b.style)
            guard let floor = floors.of(b, ring), style?.windows ?? true else { return (ring, nil) }
            ring = straightened(ring)
            let ground = drawn.along(ring), top = ground.high + b.height, y0 = ground.low - footing
            let fronts = Fronts(floors.w, look, b, centre: middle, hash: h), facade = look.facade(style?.facade)
            let sections = ring.indices.map { k in
                let p = ring[k], q = ring[(k + 1) % ring.count]
                return fronts?.sections(p, q) ?? [Section(p, q, hash: h)]
            }
            let plain = facade?.storey ?? look.n("windows.storey", 3)
            func storey(_ s: Section) -> Float {
                rowHeight(b, s.front == nil ? plain : s.storey ?? s.facade?.storey ?? plain, top: top, ground: ground.high, floor: floor)
            }
            let on = ring.indices.map { simd_distance(ring[$0], ring[($0 + 1) % ring.count]) > 0.05 && floor.on(ring[$0], ring[($0 + 1) % ring.count]) }
            let line = shopLine(ring, on: on, sections: sections, floor: floor, hash: h, y0: y0, y1: top, storey: storey) { self.drawn.along($0, $1).high }
            return (ring, Line(line: line) { bay in
                board(line, bay, floor, y0: y0, y1: top, storey: storey(sections[bay.edge][bay.part])) { self.drawn.along($0, $1).high }
            })
        }

        private func place(_ shops: [Int], _ all: [CityDetail.World.Shop], on i: Int) -> [(Int, ShopPlace)] {
            let (ring, floor) = line(i)
            var out: [(Int, ShopPlace)] = [], loose: [Int] = [], bays: [Int: [Int]] = [:]
            // On a block with shop fronts of its own, in one of their bays or as many as it's nearest.
            for s in shops {
                let c = all[s].at, n = all[s].out
                let hit = floor?.line.parts.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.lazy.compactMap { key -> [Int]? in
                    let part = floor!.line.parts[key]!, a = floor!.line.bays[part.first].a, b = floor!.line.bays[part.first + part.count - 1].b
                    let l = simd_distance(a, b)
                    guard l > 3 else { return nil }
                    let d = (b - a) / l, t = simd_dot(c - a, d)
                    guard t >= 0, t < l, simd_distance(a + d * t, c) < 0.8, simd_dot(SIMD2(d.y, -d.x), n) > 0.9 else { return nil }
                    let bay = l / Float(part.count), wide = min(max((all[s].width / bay).rounded(), 1), Float(part.count))
                    let first = Int(min(max((t / bay - wide / 2).rounded(), 0), Float(part.count) - wide))
                    return (first..<first + Int(wide)).map { part.first + $0 }
                }.first
                // (Or on the cut-off corner itself: it's the corner's.)
                let cut = floor?.line.cuts.sorted { $0.key < $1.key }.first { e, _ in
                    let a = ring[e], v = ring[(e + 1) % ring.count] - a, l = simd_length(v), t = simd_dot(c - a, v / l)
                    return t >= 0 && t <= l && simd_distance(a + v / l * t, c) < 0.8 && simd_dot(SIMD2(v.y, -v.x), n) > 0.9 * l
                }
                if let hit { bays[s] = hit } else if let cut { bays[s] = [cut.value.bay] } else { loose.append(s) }
            }
            out += self.loose(loose, all, ring, city.buildings[i])
            guard let floor, !bays.isEmpty else { return out }
            let line = floor.line
            var won: [Int: Set<Int>] = [:], half: [Int: (bay: Int, left: Bool)] = [:], gone = Set<Int>()
            let corner = Dictionary(grouping: line.bays.indices.filter { line.bays[$0].ground != nil }, by: { line.bays[$0].shop })
            let named = bays.keys.sorted()
            for (_, group) in corner.sorted(by: { $0.key < $1.key }) {
                let spots = group.map { line.bays[$0] }.flatMap { b in line.corners.filter { simd_distance($0.at, b.unit.at) < 0.01 }.map(\.at) }
                func far(_ s: Int) -> Float { spots.map { simd_distance($0, all[s].at) }.min() ?? 0 }
                let there = named.filter { !gone.contains($0) && !Set(bays[$0]!).isDisjoint(with: group) }
                guard let first = there.min(by: { (far($0), $0) < (far($1), $1) }) else { continue }
                won[first, default: []].formUnion(group)
                for s in there where s != first {
                    let lost = bays[s]!.first { group.contains($0) }!
                    bays[s]!.removeAll { group.contains($0) }
                    guard bays[s]!.isEmpty else { continue }
                    // It starts after the corner's: in the next bay along if that's free, or in half of this one.
                    let b = line.bays[lost], taken = Set(bays.values.flatMap { $0 })
                    let next = [lost - 1, lost + 1].first { line.bays.indices.contains($0) && line.bays[$0].edge == b.edge && line.bays[$0].ground == nil && !taken.contains($0) }
                    let ends = line.corners.filter { simd_distance($0.at, b.a) < 7.1 && $0.after == b.edge && b.k == 0 && b.part == 0
                        || $0.before == b.edge && simd_distance($0.at, b.b) < 7.1 && b.k == b.of - 1 }
                    if all[s].name == all[first].name {
                        gone.insert(s)
                    } else if let next {
                        bays[s] = [next]
                    } else if ends.count == 1, simd_distance(b.a, b.b) > 4.6, !half.values.contains(where: { $0.bay == lost }) {
                        half[s] = (lost, ends[0].after == b.edge)
                    } else {
                        gone.insert(s)
                        crowded += 1
                    }
                }
            }
            for s in named where !gone.contains(s) {
                var own = Set(bays[s]!)
                if half[s] == nil { own.formUnion(won[s] ?? []) }
                var faces: [ShopPlace.Face] = [], low = Float.greatestFiniteMagnitude, high = -low, used: [Range<Int>] = []
                func face(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ margin: Float = 0.06) -> ShopPlace.Face {
                    let l = simd_distance(a, b), d = (b - a) / l
                    return .init(at: (a + b) / 2 + SIMD2(d.y, -d.x) * 0.02, out: SIMD2(d.y, -d.x), width: l - margin)
                }
                func board(_ k: Int) { if let q = floor.board(line.bays[k]) { low = min(low, q.low); high = max(high, q.high) } }
                if let h = half[s] {
                    let b = line.bays[h.bay], m = (b.a + b.b) / 2
                    faces = [h.left ? face(m, b.b) : face(b.a, m)]
                    board(h.bay)
                } else {
                    for k in own.sorted() {
                        board(k)
                        if let last = used.last, last.upperBound == k, line.bays[k].edge == line.bays[k - 1].edge, line.bays[k].part == line.bays[k - 1].part {
                            used[used.count - 1] = last.lowerBound..<k + 1
                        } else { used.append(k..<k + 1) }
                    }
                    for u in used {
                        var a = line.bays[u.lowerBound].a, b = line.bays[u.upperBound - 1].b
                        if u.count == 1, let other = half.values.first(where: { $0.bay == u.lowerBound }) { if other.left { b = (a + b) / 2 } else { a = (a + b) / 2 } }
                        faces.append(face(a, b))
                    }
                    let cuts = line.cuts.filter { won[s]?.contains(line.bays[$0.value.bay].shop) ?? false || won[s]?.contains($0.value.bay) ?? false }
                    for (e, c) in cuts.sorted(by: { $0.key < $1.key }) {
                        var f = face(ring[e], ring[(e + 1) % ring.count], 0)
                        f.whole = c.t1 - c.t0 > 0.99 && c.long > 2.4
                        faces.append(f)
                    }
                }
                Self.join(&faces)
                // The front it's mapped on first.
                if let k = faces.indices.filter({ faces[$0].whole }).min(by: { simd_distance(faces[$0].at, all[s].at) < simd_distance(faces[$1].at, all[s].at) }) { faces.swapAt(0, k) }
                out.append((s, ShopPlace(shop: all[s], faces: faces, board: low < high ? (low, high) : nil)))
            }
            return out
        }

        /// Makes faces that meet at a corner reach each other there.
        private static func join(_ faces: inout [ShopPlace.Face]) {
            guard faces.count > 1 else { return }
            func end(_ f: ShopPlace.Face, left: Bool) -> SIMD2<Float> { f.at + SIMD2(-f.out.y, f.out.x) * (left ? f.width / 2 : -f.width / 2) }
            // (Seen from the street the right-hand face's left end meets the left-hand one's right end.)
            for i in faces.indices { for j in faces.indices where i != j && simd_distance(end(faces[i], left: true), end(faces[j], left: false)) < 0.2 {
                let a = faces[i].out, b = faces[j].out, turn = atan2(a.x * b.y - a.y * b.x, simd_dot(a, b))
                guard turn > 0.01, turn < 2.8 else { continue }
                // (With no gap between them, as there is between neighbours.)
                let along = SIMD2(-a.y, a.x), next = SIMD2(b.y, -b.x)
                (faces[i].left, faces[i].width, faces[i].at) = (tan(turn / 2), faces[i].width + 0.06, faces[i].at + along * 0.03)
                (faces[j].right, faces[j].width, faces[j].at) = (tan(turn / 2), faces[j].width + 0.06, faces[j].at + next * 0.03)
            } }
        }

        /// Shops on walls without a painted ground floor: on their own, but for one at the end of a parade whose window turns
        /// the corner, and for two at a corner of a building, where the nearer has both sides.
        private func loose(_ shops: [Int], _ all: [CityDetail.World.Shop], _ ring: [SIMD2<Float>], _ b: CityWorld.Building) -> [(Int, ShopPlace)] {
            var places = shops.map { ShopPlace(shop: all[$0], faces: [.init(at: all[$0].at, out: all[$0].out, width: all[$0].width)], board: nil) }
            let n = ring.count
            guard n >= 3, !shops.isEmpty else { return [] }
            func wall(_ e: Int) -> (a: SIMD2<Float>, d: SIMD2<Float>, l: Float) {
                let v = ring[(e + 1) % n] - ring[e], l = simd_length(v)
                return (ring[e], v / max(l, 0.001), l)
            }
            /// Which wall a shop's on, and from where to where along it.
            var spans: [(e: Int, lo: Float, hi: Float)?] = shops.map { s in
                for e in 0..<n {
                    let w = wall(e), t = simd_dot(all[s].at - w.a, w.d)
                    guard w.l > 1.5, t >= 0, t <= w.l, simd_distance(w.a + w.d * t, all[s].at) < 0.8, simd_dot(SIMD2(w.d.y, -w.d.x), all[s].out) > 0.9 else { continue }
                    return (e, t - all[s].width / 2, t + all[s].width / 2)
                }
                return nil
            }
            func face(_ e: Int, _ lo: Float, _ hi: Float, margin: Float = 0.03) -> ShopPlace.Face {
                let w = wall(e), out = SIMD2(w.d.y, -w.d.x)
                return .init(at: w.a + w.d * ((lo + hi) / 2) + out * 0.04, out: out, width: hi - lo - margin * 2)
            }
            let parade = b.kind == 3 ? paradeSides(floors.w, ring) : nil
            var gone = Set<Int>()
            for c in corners(ring, on: (0..<n).map { e in spans.contains { $0?.e == e } || parade?.sides[e] != nil }, most: 3) {
                let la = wall(c.before).l
                let before = spans.indices.filter { !gone.contains($0) && spans[$0]?.e == c.before && spans[$0]!.hi > la - 2.5 }.max { spans[$0]!.hi < spans[$1]!.hi }
                let after = spans.indices.filter { !gone.contains($0) && spans[$0]?.e == c.after && spans[$0]!.lo < 2.5 }.min { spans[$0]!.lo < spans[$1]!.lo }
                guard let first = [before, after].compactMap({ $0 }).min(by: { (simd_distance(all[shops[$0]].at, c.at), $0) < (simd_distance(all[shops[$1]].at, c.at), $1) }) else { continue }
                let round = first == before, e = round ? c.after : c.before, other = round ? after : before, l = wall(e).l
                // How much of the other wall is its own: a parade's side as far as its window goes, or beside another shop up to
                // half of the wall.
                guard other != nil || parade?.sides[e] != nil else { continue }
                let wide = min(parade?.sides[e] ?? 3, other == nil ? 5.5 : max(l / 2, 1.8), l)
                guard wide > 1.5 else { continue }
                if let other, var s = spans[other] {
                    let long = s.hi - s.lo
                    if round { s.lo = max(s.lo, wide); s.hi = min(max(s.hi, s.lo + long), l) } else { s.hi = min(s.hi, l - wide); s.lo = max(min(s.lo, s.hi - long), 0) }
                    if all[shops[other]].name == all[shops[first]].name { gone.insert(other) }
                    else if s.hi - s.lo < 1.8 { gone.insert(other); crowded += 1 }
                    else { spans[other] = s; places[other].faces[0] = face(s.e, s.lo, s.hi) }
                }
                // Its own front comes right up to the corner.
                var own = spans[first]!
                if round { own.hi = la } else { own.lo = 0 }
                spans[first] = own
                places[first].faces[0] = face(own.e, own.lo, own.hi)
                places[first].faces.append(round ? face(e, 0, wide) : face(e, l - wide, l))
                for q in c.cut { var f = face(q, 0, wall(q).l, margin: 0); f.whole = c.cut.count == 1 && wall(q).l > 2.4; places[first].faces.append(f) }
                Self.join(&places[first].faces)
            }
            return shops.indices.filter { !gone.contains($0) }.map { (shops[$0], places[$0]) }
        }
    }

    /// A shop parade's unit (`shopExtension`): which of its four walls is the front, the one nearest the road, and how far the
    /// shop's window runs back along each side that's on a corner, with open ground beside it.
    static func paradeSides(_ w: WorldModel, _ ring: [SIMD2<Float>]) -> (front: Int, sides: [Int: Float]) {
        var front = 0, nearest = Float.greatestFiniteMagnitude
        for i in ring.indices {
            let m = (ring[i] + ring[(i + 1) % ring.count]) / 2, d = w.index.nearest(m, within: 80)?.dist ?? 80
            if d < nearest { (nearest, front) = (d, i) }
        }
        var sides: [Int: Float] = [:]
        guard ring.count == 4 else { return (front, sides) }
        for i in [(front + 1) % 4, (front + 3) % 4] {
            let a = ring[i], c = ring[(i + 1) % 4], l = simd_distance(a, c)
            guard l > 0.05 else { continue }
            let d = (c - a) / l, corner = i == (front + 1) % 4 ? a : c, along = i == (front + 1) % 4 ? d : -d
            let probe = corner + along * min(1.5, l * 0.3) + SIMD2(d.y, -d.x) * 1.5
            let glazed = min(l * 0.65, 7)
            if !(w.city?.buildingsIndex.contains(probe) ?? true), glazed > 1.5 { sides[i] = glazed }
        }
        return (front, sides)
    }
}
