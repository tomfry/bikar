import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// Where a coast road looks out over the sea, and what may stand in the way (AGENTS.md, "structures.json", `sea`). Every
/// road of the world is walked once: where the sea is near on one side and nothing of the ground hides it from a rider,
/// that side is kept open. Nothing dense grows there above a wall's height (`hides`, asked by everything that plants),
/// the roadside's own things go to the hill side (`RoadsideScenes`), and the map's sea wall runs along it (`seaWall`).
/// Palms stand where they like: the sea shows between their trunks.
struct SeaViews: Sendable {
    let rule: StructureBook.Sea
    /// Each road line's open side every `step` metres: 1 its right, −1 its left, 0 no view.
    let sides: [Int: [Int8]]
    static let step = 20.0

    /// The open side of road `line` at `s`, if it has one.
    func side(_ line: Int, _ s: Double) -> Float? {
        guard let row = sides[line], !row.isEmpty else { return nil }
        let v = row[min(max(Int((s / Self.step).rounded()), 0), row.count - 1)]
        return v == 0 ? nil : Float(v)
    }

    /// Whether something dense standing up to `top` (world y) at `p` would hide the sea from a road by it: more than the
    /// rule's `low` above the road on its open side, and a little more further out, where a rider sees over it.
    /// (A vineyard's `rows` may stand a little higher: a rider sees over them.)
    func hides(_ w: WorldModel, _ p: SIMD2<Float>, top: Float, roadDist: Float, rows: Bool = false) -> Bool {
        let reach = Float(rule.reach)
        guard roadDist < reach + 12, let hit = w.index.nearest(p, within: reach + RouteMap.halfWidth),
              let open = side(hit.line, Double(hit.s)), hit.side * open > 0 else { return false }
        let out = hit.dist - RouteMap.halfWidth
        return top > hit.height + Float(rows ? rule.rows ?? rule.low : rule.low) + max(out - 25, 0) * 0.03
    }

    private static let cache = LockedBox<(key: String, views: SeaViews?)?>(nil)

    /// A world's sea views, found once; nil on a map whose book asks for none, or with no sea.
    static func of(_ w: WorldModel) -> SeaViews? {
        guard w.waterLevel != nil, w.city == nil, w.blocks == nil, let rule = RouteDressing.structures(w.design)?.sea else { return nil }
        // Made under the lock, so the tiles building at once wait for one rather than each making its own.
        return cache.withLock { hit in
            if let hit, hit.key == w.key { return hit.views }
            let made = SeaViews(rule: rule, sides: find(w, rule))
            hit = (w.key, made)
            return made
        }
    }

    private static func find(_ w: WorldModel, _ rule: StructureBook.Sea) -> [Int: [Int8]] {
        var out: [Int: [Int8]] = [:]
        let branches = w.route.branches.keys.sorted().compactMap { id in w.route.branches[id].map { (id, $0) } }
        let extras = w.route.extras.enumerated().map { (1000 + $0.offset, $0.element) }
        for (id, line) in [(-1, w.route.main)] + branches + extras {
            var row = (0...max(Int(line.length / step), 0)).map { look(w, id, line, min(Double($0) * step, line.length), rule) }
            guard row.contains(where: { $0 != 0 }) else { continue }
            // A few looks that miss between two that don't (a rock, a bank) don't break the view, nor the wall along it.
            for gap in 1...5 where row.count > gap + 1 {
                for i in 1..<(row.count - gap) where row[i] == 0 && row[i - 1] != 0 && row[i + gap] == row[i - 1] {
                    for k in i..<(i + gap) { row[k] = row[i - 1] }
                }
            }
            out[id] = row
        }
        return out
    }

    /// The side the sea shows on from the road at `s` (as `sides`).
    private static func look(_ w: WorldModel, _ id: Int, _ line: RoutePolyline, _ s: Double, _ rule: StructureBook.Sea) -> Int8 {
        guard rule.countries.contains(w.dominant(w.biomeWeights(line: id, s: s))), let sea = w.waterLevel else { return 0 }
        let p = line.position(s), r = line.right(s), shore = Float(rule.shore)
        guard w.shoreDistance(p, limit: shore + 1) <= shore, let side = RouteDressing.shoreSide(w, p, r) else { return 0 }
        // How far out the water starts, straight off the road, and whether the ground between hides it from a rider's eye.
        let eye = line.height(s) + 2.2
        var steepest = -Float.greatestFiniteMagnitude, o: Float = RouteMap.halfWidth + 6
        while o < shore * 1.4 {
            let q = p + r * (side * o), h = w.ground(q.x, q.y).h
            // (Open water a few hundred metres beyond the shore is enough: a flat verge hides only the water's edge.)
            if h <= sea { return (sea - eye) / (o + 400) > steepest ? Int8(side) : 0 }
            steepest = max(steepest, (h - eye) / o)
            o += 8
        }
        return 0
    }
}

extension RouteDressing {
    /// The sea wall along the open side of the stretch from `a` to `b`, laid in lengths that meet end to end from one
    /// stretch into the next. Junctions, bridges, tunnels, the villages' streets, the race's furniture and what already stands
    /// there leave gaps.
    static func seaWall(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ a: Double, _ b: Double) {
        guard road.site == nil, let views = SeaViews.of(w), let wall = views.rule.wall else { return }
        let zones = RaceZones.of(w), junctions = RoadJunctions.of(w).marks(road.id), galleries = Galleries(w, road, a, b)
        let ref = LandmarkModels.ref(wall.model, library: MapPlacements.library(w.design) ?? "base")
        let long = wall.length, o = RouteMap.halfWidth + Float(wall.out)
        // The lengths are counted from the road's start, each built by the stretch it starts in.
        for k in Int((a / long).rounded(.up))..<max(Int((b / long).rounded(.up)), Int((a / long).rounded(.up))) {
            let s0 = Double(k) * long, s1 = s0 + long, mid = (s0 + s1) / 2
            guard s1 < road.line.length, let side = views.side(road.id, s0), views.side(road.id, s1) == side,
                  junctions.kerbside(side, s0 - 1, s1 + 1), galleries.side(mid) == nil else { continue }
            let f0 = road.frame(s0), f1 = road.frame(s1)
            let p0 = off(f0, side, o), p1 = off(f1, side, o)
            let stands = [(s0, f0, p0), (s1, f1, p1)].allSatisfy { s, f, p in
                tube(w, road, s) == nil && span(w, road, s) == nil && (w.village(at: SIMD2(f.p.x, f.p.z)).map { $0.t > 0.75 } ?? true)
                    && clear(w, road, s, p, 0.6) && !w.inTunnel(SIMD2(p.x, p.z), within: 6) && !w.onDeck(SIMD2(p.x, p.z), within: 6)
                    && abs(groundY(w, p) - f.p.y) < 1.2
            }
            // (At a village's edge, not over the stretch's ends: what the next one parks at the kerb isn't known here.)
            if s0 < a + 4 || s1 > b - 4, w.village(at: SIMD2(f0.p.x, f0.p.z)) != nil || w.village(at: SIMD2(f1.p.x, f1.p.z)) != nil { continue }
            guard stands, !raced(zones, road, s0, s1, side, o) else { continue }
            let run = Footprint.run(.street, "wall", from: SIMD2(p0.x, p0.z), to: SIMD2(p1.x, p1.z), thick: 0.3, y0: min(f0.p.y, f1.p.y) - 0.2, y1: max(f0.p.y, f1.p.y) + 0.75)
            guard !ch.standsInSolid(run), ![p0, (p0 + p1) / 2, p1].contains(where: { RoadsideScenes.blocks(w, SIMD2($0.x, $0.z), margin: 0.16) }) else { continue }
            furnish(&ch, ref, length(SIMD3(p0.x, f0.p.y, p0.z), SIMD3(p1.x, f1.p.y, p1.z), across: f0.r, side: side, long: Float(long)), row: true)
            ch.note(run)
        }
    }

    /// Whether the race stands something where the wall would: its barriers and boards, a crowd, or an arch's or a gantry's
    /// foot. Its other posts stand behind the wall or over it, and the wall runs on past them.
    private static func raced(_ zones: RaceZones, _ road: Road, _ s0: Double, _ s1: Double, _ side: Float, _ o: Float) -> Bool {
        if zones.blocks(road: road.id, s0: s0, s1: s1, side: side, inner: o - 0.25, only: [.line, .crowd]) { return true }
        let feet = (RouteMap.halfWidth + 1)...(RouteMap.halfWidth + 2)
        return zones.spans(road: road.id).contains { $0.kind == .point && feet.contains($0.reach) && s1 > $0.s0 - 0.3 && s0 < $0.s1 + 0.3 }
    }
}
