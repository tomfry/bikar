import Foundation
import Testing
import simd
import BikarCore
import BikarWorld
@testable import BikarEngine
@testable import Bikar

/// A coast road's view of the sea (`SeaViews`): kept open on its seaward side, along every coast road and not one spot,
/// with the map's wall unbroken beside it.
@Suite(.serialized)
struct SeaViewTests {
    /// (The Harbour course's front is the city's, which the island's rule doesn't name.)
    static let routes = ["corniche", "islands", "lunga", "corvo", "bianca"]

    @Test(arguments: routes)
    func nothingStandsBetweenTheRoadAndTheSea(_ id: String) throws {
        let w = WarpGateTests.world(id)
        let views = try #require(SeaViews.of(w))
        let line = w.route.main
        let open = stride(from: 0, to: line.length, by: SeaViews.step).filter { views.side(-1, $0) != nil }
        #expect(Double(open.count) * SeaViews.step > 800, "\(id): only \(open.count) places look over the sea")
        // The side is the sea's.
        for s in open where RouteDressing.shoreSide(w, line.position(s), line.right(s)) != nil {
            #expect(views.side(-1, s) == RouteDressing.shoreSide(w, line.position(s), line.right(s)), "\(id) at \(s) m")
        }
        // Nothing of the scatter's or the woods' that's taller than a bush, but palms and a road's own slim cypresses.
        var keys = Set<TileKey>()
        for s in open.enumerated().filter({ $0.offset % 6 == 0 }).map(\.element) {
            let p = line.position(s) + line.right(s) * ((views.side(-1, s) ?? 1) * 25)
            keys.insert(TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)), j: Int32((p.y / TileBuilder.size).rounded(.down))))
        }
        let low: Set<String> = ["bush", "fern", "reed", "palm", "cypress", "rock", "boulder", "snowRock", "haybale"]
        let tiles = Array(keys), bad = LockedBox<[String]>([])
        DispatchQueue.concurrentPerform(iterations: tiles.count) { i in
            for f in TileBuilder.build(w, tiles[i], lod: 0, props: true, record: true).footprints ?? [] where !low.contains(f.kind) && f.y1 - f.y0 > 2 {
                let near = w.index.nearest(f.centre, within: 80)?.dist ?? 80
                if views.hides(w, f.centre, top: f.y0 + 5, roadDist: near) { bad.withLock { $0.append("\(f.kind) at \(f.centre)") } }
            }
        }
        #expect(bad.withLock { $0 }.isEmpty, "\(id): \(bad.withLock { $0.prefix(5) })")
        // Nor a scene that could as well be on the hill's side. (A junction's fingerpost stands at its corner.)
        if let book = RoadsideScenes.content(w)?.book {
            for site in RoadsideScenes.plan(w).sites where site.kind != book.junctions {
                guard let spec = book.scenes[site.kind], spec.side == .either, spec.water == nil, let side = views.side(site.road, site.s) else { continue }
                #expect(site.side == -side, "\(id): a \(site.kind) on the sea's side at \(site.s) m")
            }
        }
    }

    /// The wall's lengths meet: each starts where the one before it ended, and most of the open road has it.
    @Test func theSeaWallRunsOn() throws {
        let w = WarpGateTests.world("corniche")
        let views = try #require(SeaViews.of(w)), wall = try #require(views.rule.wall)
        let jobs = RouteDressing.jobs(w).filter { RouteDressing.roads(w)[$0.road].id == -1 }
        // (Round the inside of a tight bend a length is drawn shorter than its 4 m.)
        let runs = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            runs.withLock { $0 += (ch.footprints ?? []).filter { $0.kind == "wall" && $0.system == .street && $0.half.max() > 1 && $0.half.max() < 2.6 && $0.y1 - $0.y0 < 1.6 } }
        }
        let laid = runs.withLock { $0 }
        let line = w.route.main
        let open = Double(stride(from: 0, to: line.length, by: SeaViews.step).filter { views.side(-1, $0) != nil }.count) * SeaViews.step
        let share = Double(laid.count) * wall.length / open
        print("[sea wall] \(laid.count) lengths along \(Int(open)) m of open road (\(Int(share * 100))%)")
        #expect(share > 0.6)
        // No holes: between two lengths near each other there's a road's mouth, a street, a bridge, the race's, or no wall missing.
        let zones = RaceZones.of(w), junctions = RoadJunctions.of(w).marks(-1), road = try #require(RouteDressing.roads(w).first { $0.id == -1 })
        var holes: [Int] = [], last = -1000.0, side: Float = 0
        for s in stride(from: 0, to: line.length - wall.length, by: wall.length) {
            guard let now = views.side(-1, s), views.side(-1, s + wall.length) == now else { continue }
            let f = road.frame(s + wall.length / 2), mid = RouteDressing.off(f, now, RouteMap.halfWidth + Float(wall.out))
            guard laid.contains(where: { simd_distance($0.centre, SIMD2(mid.x, mid.z)) < 1 }) else { continue }
            if now == side, s - last > wall.length + 0.1, s - last < 40 {
                let a = last + wall.length, b = s
                let why = !junctions.kerbside(side, a - 1, b + 1) || zones.blocks(road: -1, s0: a, s1: b, side: side, inner: RouteMap.halfWidth + 1, only: [.line, .crowd])
                    || zones.spans(road: -1).contains { $0.kind == .point && $0.reach < RouteMap.halfWidth + 2 && $0.reach > RouteMap.halfWidth + 1 && b > $0.s0 - 1 && a < $0.s1 + 1 }
                    || stride(from: a, through: b, by: 1).contains { w.village(at: line.position($0)) != nil || w.inSpan(line.position($0), within: 8) }
                if !why { holes.append(Int(a)) }
            }
            last = s
            side = now
        }
        #expect(holes.isEmpty, "holes in the wall at \(holes) m")
        // A length with neither neighbour is a stray: a wall is a run.
        let alone = laid.filter { a in !laid.contains { b in a.centre != b.centre && simd_distance(a.centre, b.centre) < Float(wall.length) * 1.3 } }
        #expect(alone.count <= 6, "\(alone.count) lengths stand alone")
    }
}
