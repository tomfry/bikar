import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Velora's relief from its data (heights.png and `world.terrain`: the sea bed, islets, the Alps' horns, the gorge, the
/// sea cliffs and the buttes, baked by TerrainBake) must leave the roads alone: the routes' lengths and climbing are
/// fixed, and no road may end up in a cutting or floating.
struct ReliefTests {
    private func world(_ id: String) -> WorldModel? {
        guard let d = MapLibrary.find(id) else { return nil }
        let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: 5, mapID: d.id), ftp: 250, mass: 87)
        // The data at its own (true) heights; the world draws them `RouteMap.relief` times taller, roads and ground alike.
        return WorldModel(course: c, choice: SceneryChoice(), relief: 1)
    }

    /// The height grid meets every road of the island at the road's own height: along the whole Tour (which rides
    /// every country) and every other road of the network, the grid under the road is within a few centimetres of it
    /// almost everywhere, so the ground beside it needs no bank.
    @Test func theGridMeetsEveryRoad() throws {
        let w = try #require(world("tour"))
        let land = try #require(w.land)
        var gaps: [Float] = []
        for (_, line) in w.route.lines {
            var s = 0.0
            while s < line.length {
                let p = line.position(s)
                // (Out on a bridge or in a tunnel over the sea there is no ground under the road, only the sea bed; and
                // under any bridge or over any tunnel the ground is the country's, not the road's: the islands' bridges
                // leave the shore roads over the beach, and the warp tubes run across the land to the coast.)
                if !(w.inSpan(p, within: 60) && w.coastFactor(p) < 0), !w.inSpan(p, within: 12), let g = land.gridHeight(p) {
                    gaps.append(abs(g - line.height(s)))
                }
                s += 25
            }
        }
        gaps.sort()
        let p99 = gaps[Int(Double(gaps.count) * 0.99)]
        print("[relief] \(gaps.count) road samples: grid against road p50 \(gaps[gaps.count / 2]) p99 \(p99) max \(gaps.last ?? 0) m")
        #expect(p99 < 0.5)
    }

    /// Islets and sea rocks stand in open water, well clear of every road, bridge and tunnel and of the coast.
    @Test func isletsStandClearInOpenWater() throws {
        let w = try #require(world("tour"))
        let land = try #require(w.land)
        #expect(w.islets.count >= 12)
        for i in w.islets {
            #expect(w.index.nearest(i.centre, within: 300) == nil, "an islet within 300 m of a road")
            #expect(!w.inSpan(i.centre, within: 250), "an islet by a bridge or tunnel")
            #expect(w.shoreDistance(i.centre, limit: 400) < -(i.radius + 100), "an islet too near the coast")
            let g = w.ground(i.centre.x, i.centre.y)
            #expect(g.h > 5, "an islet that doesn't break the surface: h \(g.h) sea \(g.sea) roadDist \(g.roadDist)")
        }
        #expect(!land.rocks.isEmpty)
        for r in land.rocks {
            #expect(w.index.nearest(r.centre, within: 200) == nil && !w.inSpan(r.centre, within: 150), "a sea rock by a road or span")
            #expect(w.shoreDistance(r.centre, limit: 200) < -60, "a sea rock on the shore")
        }
    }

    /// The Alps stand above the snowline on both sides of the Col, and the sea is shallow round the coast and deep offshore.
    @Test func peaksAndShelf() throws {
        let w = try #require(world("geant"))
        let design = w.course.request.design
        let peaks = IslandReliefSource.peakSites.map { w.route.world(design.unit(metres: SIMD2(Double($0.x), Double($0.y)))) }
        let high = peaks.filter { w.ground($0.x, $0.y).h > w.snowline + 100 }
        print("[relief] peaks: \(peaks.map { Int(w.ground($0.x, $0.y).h) }) m, snowline \(Int(w.snowline))")
        #expect(high.count >= 5)
        var shelf = 0, deep = 0
        for c in w.coastlines.prefix(1) {
            for k in stride(from: 0, to: c.pts.count - 1, by: 6) {
                let a = c.pts[k], b = c.pts[k + 1]
                let out = simd_normalize(SIMD2(-(b.y - a.y), b.x - a.x))
                for side: Float in [-1, 1] {
                    let near = a + out * side * 90, far = a + out * side * 850
                    if w.shoreDistance(near, limit: 200) < -60, w.ground(near.x, near.y).h > -9 { shelf += 1 }
                    if w.shoreDistance(far, limit: 900) < -800, w.islet(at: far) == nil, w.ground(far.x, far.y).h < -25 { deep += 1 }
                }
            }
        }
        print("[relief] shelf \(shelf) deep \(deep)")
        #expect(shelf > 50 && deep > 10)
    }
}
