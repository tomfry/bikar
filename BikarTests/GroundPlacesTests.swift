import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What the ground is, by place: its height between roads near each other, the land a ride on Mars leaves out
/// (`WorldModel.ridden`), a town's edge, a village in the woods, a coast road's verge up in the hills, a mountain's snow
/// and a block-built farm's crops.
@Suite(.serialized)
struct GroundPlacesTests {
    private static func at(_ w: WorldModel, _ metres: SIMD2<Double>) -> SIMD2<Float> { w.route.world(w.course.request.design.unit(metres: metres)) }

    // MARK: Heights

    /// Where two roads cross or run close at different heights, the bank between them never stands over both the map's own
    /// ground and the roads' (it would stand up in a wall beside the lower road).
    @Test(arguments: ["orchard", "geant"]) func noBankStandsOverItsRoads(_ map: String) throws {
        let w = WarpGateTests.world(map)
        let land = try #require(w.land)
        var spots = 0
        var worst: Float = 0
        func look(_ p: SIMD2<Float>) {
            guard let hit = w.index.nearest(p, within: 60), hit.dist > RouteMap.halfWidth + 8, let grid = land.gridHeight(p),
                  let between = w.index.blended(p, within: 220) else { return }
            spots += 1
            worst = max(worst, w.ground(p.x, p.y).h - max(grid, max(hit.height, between.height)))
        }
        if map == "orchard" {
            for crossing in [SIMD2<Double>(2945, 545), SIMD2(2564, 544)] {
                let c = Self.at(w, crossing)
                for x in stride(from: Float(-60), through: 60, by: 3) { for z in stride(from: Float(-60), through: 60, by: 3) { look(c + SIMD2(x, z)) } }
            }
        } else {
            for s in stride(from: 0.0, to: w.route.main.length, by: 40) {
                let p = w.route.main.position(s), out = w.route.main.right(s)
                for d: Float in [-40, -28, -16, 16, 28, 40] { look(p + out * d) }
            }
        }
        #expect(spots > 300)
        #expect(worst < 0.6, "\(worst) m over its roads and its own ground")
    }

    /// Open parkland between roads ramps from one to the other: no step where the nearest road changes.
    @Test func aParksGroundHasNoSteps() throws {
        let w = WarpGateTests.world("richmond")
        let city = try #require(w.city)
        let line = w.route.main
        var pairs = 0, steps = 0
        for s in stride(from: 0.0, to: line.length, by: 60) {
            let p = line.position(s), out = line.right(s)
            for side: Float in [-1, 1] {
                for d in stride(from: Float(44), to: 160, by: 4) {
                    let a = p + out * (side * d), b = p + out * (side * (d + 4))
                    guard city.betweenRoads(a) > 0.99, city.betweenRoads(b) > 0.99, w.lakes.signedDistance(a, band: 60) >= 60,
                          let ha = w.index.nearest(a, within: 300), let hb = w.index.nearest(b, within: 300), min(ha.dist, hb.dist) > 40 else { continue }
                    pairs += 1
                    if abs(w.ground(a.x, a.y).h - w.ground(b.x, b.y).h) > 3 { steps += 1 }
                }
            }
        }
        #expect(pairs > 200)
        #expect(steps == 0, "\(steps) of \(pairs) spots step by over 3 m in 4 m")
    }

    /// A street's ground is its own: only parkland ramps.
    @Test func streetsKeepTheirGround() throws {
        let city = try #require(WarpGateTests.world("city").city)
        guard city.parkland.isEmpty else { return }
        #expect(city.betweenRoads(.zero) == 0)
    }

    // MARK: A ride on Mars

    /// Mars keeps its ground and the deserts; the rest is under the sea, with its roads, lakes, villages and landmarks.
    @Test func marsHasNoOtherCountry() throws {
        let whole = WarpGateTests.world("jezero"), w = whole.ridden()
        #expect(w !== whole && w.key != whole.key)
        #expect(w.ridden() === w)
        let wl = try #require(w.waterLevel)
        // The ridden road and its country are as they were.
        var same = 0
        for s in stride(from: 0.0, to: w.route.main.length, by: 90) {
            let p = w.route.main.position(s), out = w.route.main.right(s)
            for d: Float in [-150, -40, -9, 0, 9, 40, 150] {
                let q = p + out * d
                // (But where another country's road, gone now, had a say in it.)
                guard w.index.blended(q, within: 220)?.height == whole.index.blended(q, within: 220)?.height else { continue }
                same += 1
                #expect(abs(w.ground(q.x, q.y).h - whole.ground(q.x, q.y).h) < 0.01, "\(Int(s)) m, \(d) m out")
            }
        }
        #expect(same > 200)
        // Another country's mountains and landmarks are gone.
        for site in [SIMD2<Double>(-5178.9, -1614.4), SIMD2(520, -1156.7), SIMD2(200, 3700)] {
            let p = Self.at(w, site)
            #expect(!w.keeps(p) && whole.keeps(p))
            #expect(w.ground(p.x, p.y).h < wl - 20)
            #expect(whole.ground(p.x, p.y).h > wl - 5)
        }
        let kept = try #require(w.land), all = try #require(whole.land)
        #expect(kept.roads.count < all.roads.count)
        #expect(kept.lakes.count == kept.lakeInfo.count && w.lakes.polys.count == w.lakeLevels.count)
        #expect(kept.bridges.count == kept.bridgeNames.count)
        for road in kept.roads where road.kind != "tunnel" {
            #expect(road.pts.allSatisfy { w.keeps(SIMD2($0.x, $0.z)) }, "\(road.name) runs into the sea")
        }
        let pieces = SetPieces.plan(w).pieces.count
        #expect(pieces > 0 && pieces < SetPieces.plan(whole).pieces.count)
    }

    /// Every other ride has all of its map: the island's, and a map file's that's Mars all over.
    @Test(arguments: ["geant", "tour", "neon", "richmond"]) func otherRidesHaveTheirWholeMap(_ map: String) {
        let w = WarpGateTests.world(map)
        #expect(w.ridden() === w)
    }

    // MARK: Colours

    /// A town is paved as far as it's built, and grass past its edge and on slopes too steep to build on.
    @Test func aTownsPavingEndsWithItsBuildings() throws {
        let w = WarpGateTests.world("harbour")
        let grid = try #require(w.backstreets(.city))
        let middle = grid.built(weight: 0.7, slope: 0)
        #expect(middle.town == 1 && middle.level == 1)
        // One or the other: hardly any slope is half paved, which would be drawn as gravel.
        let halfway = stride(from: Float(0), to: 0.1, by: 0.001).filter { (0.25...0.75).contains(grid.built(weight: 0.9, slope: $0).level) }
        #expect(halfway.count < 5)
        #expect(grid.built(weight: 0.5, slope: 0).town == 0)
        #expect(grid.built(weight: 0.9, slope: 0.2).level == 0)
        let yard = try #require(grid.cells(near: Self.at(w, SIMD2(200, 3700)), within: 400).first { !grid.isPark($0) })
        for (town, level) in [(Float(0), Float(1)), (1, 0)] {
            let look = try #require(grid.look(at: grid.point(yard), n: 0.5, footprint: 6, town: town, level: level))
            #expect(look.surface == .zero, "paved with town \(town), level \(level)")
        }
        // Its trees follow: none in its yards, the farmland's past its edge.
        var weights = BiomeMix(repeating: 0)
        weights[Biome.city.rawValue] = 0.9
        #expect(Backstreets.density(w, grid.point(yard), weights, slope: 0, open: 0.3) == 0)
        #expect(Backstreets.density(w, grid.point(yard), weights, slope: 0.3, open: 0.3) == 0.3)
        weights[Biome.city.rawValue] = 0.4
        #expect(Backstreets.density(w, grid.point(yard), weights, slope: 0, open: 0.3) == 0.3)
    }

    /// A coast road's verge is sand by the sea, and not up on the hills behind it.
    @Test func onlyAShoreRoadHasABeach() throws {
        let w = WarpGateTests.world("orchard")
        let wl = try #require(w.waterLevel)
        var hills = 0
        for s in stride(from: 0.0, to: w.route.main.length, by: 25) {
            let p = w.route.main.position(s) + w.route.main.right(s) * (RouteMap.halfWidth + 1.5)
            var g = w.ground(p.x, p.y)
            if g.h > wl + 20 * Float(w.route.relief) { hills += 1; #expect(w.beachy(g, p) == 0, "sand at \(Int(s)) m") }
            g.h = wl + 1
            if w.fields.sample(p).shore < 100 { #expect(w.beachy(g, p) == 1) }
        }
        #expect(hills > 10)
    }

    /// A village in the woods has gardens along its streets, thinning to its edge.
    @Test func aVillageHasGardens() throws {
        let w = WarpGateTests.world("lakeside")
        let village = try #require(w.land?.villages.first)
        var g = w.ground(village.centre.x, village.centre.y)
        g.roadDist = 20
        #expect(w.villageGardens(g, village.centre) == 1)
        g.roadDist = 70
        #expect(w.villageGardens(g, village.centre) == 0)
    }

    /// Snow lies in streaks on a mountain's face, not at all differently on gentle ground.
    @Test func aMountainHasRibs() {
        let w = WarpGateTests.world("geant")
        let p = Self.at(w, SIMD2(-5000, -2000))
        var least: Float = 1, most: Float = -1
        for x in stride(from: Float(-400), to: 400, by: 20) {
            for z in stride(from: Float(-400), to: 400, by: 20) {
                #expect(w.ribs(p.x + x, p.y + z, slope: 0.05, footprint: 12) == 0)
                let r = w.ribs(p.x + x, p.y + z, slope: 0.3, footprint: 12)
                least = min(least, r); most = max(most, r)
            }
        }
        #expect(least < -0.06 && most > 0.06 && least > -0.6 && most < 0.6, "\(least)...\(most)")
    }

    /// Wheat over a bright green turf comes out gold, not lime: more red than green, and no more than half as bright again.
    @Test func aBlockFieldOfWheatIsGold() {
        let turf = SIMD3<Float>(0.087, 0.297, 0.029), pasture = SIMD3<Float>(0.138, 0.258, 0.058), wheat = SIMD3<Float>(0.67, 0.48, 0.10)
        let k = WorldModel.cropTurf(wheat, over: turf, pasture: pasture), drawn = turf * k
        #expect(drawn.x > drawn.y && drawn.y > drawn.z * 2)
        let light = SIMD3<Float>(0.2126, 0.7152, 0.0722)
        #expect(simd_dot(drawn, light) < simd_dot(turf, light) * 1.5)
    }

    // MARK: Far land

    /// A far tile that rises into the snow is drawn a level finer, and never as finely as the ground by the road.
    @MainActor @Test func farPeaksAreDrawnFiner() {
        let ranges = GraphicsProfile(.ultra).terrainRanges, reach = GraphicsProfile(.ultra).terrainHorizon
        var plain = TerrainHorizon(reach: reach) { _ in true }
        var peaks = TerrainHorizon(reach: reach, high: { _ in true }, land: { _ in true })
        let camera = SIMD3<Float>(130, 60, -90), ahead = SIMD3<Float>(0, 0, -1)
        let a = plain.plan(camera: camera, forward: ahead, ranges: ranges, was: [:]), b = peaks.plan(camera: camera, forward: ahead, ranges: ranges, was: [:])
        #expect(a.keys == b.keys)
        #expect(b.allSatisfy { $0.value == a[$0.key] || $0.value == a[$0.key]! - 1 })
        #expect(b.contains { $0.value != a[$0.key] })
    }
}
