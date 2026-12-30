import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The town behind its ridden roads (`Backstreets`, `BackstreetGrid`), what stands on Mars (`Outposts`), the grid
/// country's pyramids, and Mars's sky on a ride that only crosses it (`CountrySky`).
@Suite(.serialized)
struct BackstreetTests {
    /// The plan lies the same on every route: the same blocks, parks and buildings at the same spots of the map.
    @Test func aTownIsTheSameOnEveryRoute() throws {
        let a = WarpGateTests.world("harbour"), b = WarpGateTests.world("terrace")
        let ga = try #require(a.backstreets(.city)), gb = try #require(b.backstreets(.city))
        // One spot of the map in each world.
        func at(_ w: WorldModel, _ p: SIMD2<Double>) -> SIMD2<Float> { w.route.world(w.course.request.design.unit(metres: p)) }
        for spot in [SIMD2<Double>(200, 3700), SIMD2(-300, 3400), SIMD2(700, 3900)] {
            let ca = ga.cell(at: at(a, spot)), cb = gb.cell(at: at(b, spot))
            #expect(ca.cell == cb.cell && simd_distance(ca.at, cb.at) < 0.2, "\(spot)")
            #expect(ga.isPark(ca.cell) == gb.isPark(cb.cell))
        }
        let lots = Backstreets.all(a, .city)
        #expect(lots.count > 200, "only \(lots.count) buildings")
        #expect(lots.count < 6000)
    }

    /// Behind every road's own row, on dry land level enough for them, and never in each other.
    @Test(arguments: [("harbour", Biome.city), ("neon", .grid)])
    func buildingsStandClear(_ map: String, _ country: Biome) throws {
        let w = WarpGateTests.world(map)
        let spec = try #require(w.backstreets(country)?.plan.blocks)
        let lots = Backstreets.all(w, country)
        #expect(!lots.isEmpty)
        for lot in lots {
            let deep = SIMD2(-lot.along.y, lot.along.x)
            for k in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
                let p = lot.centre + lot.along * (lot.half.x * k.x) + deep * (lot.half.y * k.y)
                let road = w.index.nearest(p, within: 200)?.dist ?? 200
                #expect(road >= RouteMap.halfWidth + Float(spec.clear) - 0.01, "\(road) m from a road")
                #expect(w.ground(p.x, p.y).h >= lot.low - 0.01, "a corner in the air")
            }
            #expect(lot.high - lot.low <= Float(spec.fall))
            #expect(Backstreets.blocks(w, lot.centre, margin: 0))
        }
        // Each is built once, by one chunk of one road.
        var built = 0
        for job in RouteDressing.jobs(w) {
            let road = RouteDressing.roads(w)[job.road]
            let last = job.b >= road.line.length - 0.01
            built += lots.filter { $0.line == road.id && $0.s >= job.a && ($0.s < job.b || last) }.count
        }
        #expect(built == lots.count, "\(built) of \(lots.count) built")
    }

    /// No chequerboard: a town's yards are close in tone, its streets darker, and a park's grass is grass.
    @Test func aTownsGround() throws {
        let w = WarpGateTests.world("harbour")
        let grid = try #require(w.backstreets(.city))
        let middle = w.route.world(w.course.request.design.unit(metres: SIMD2(200, 3700)))
        var yards: [Float] = []
        for cell in grid.cells(near: middle, within: 500) {
            let look = try #require(grid.look(at: grid.point(cell), n: 0.5, footprint: 6))
            let light = simd_dot(look.colour, SIMD3(0.2126, 0.7152, 0.0722))
            if grid.isPark(cell) { #expect(look.surface.y > -0.2) } else { yards.append(light); #expect(look.surface.y == -1) }
            let street = try #require(grid.look(at: grid.point(cell, SIMD2(Float(grid.plan.block / 2), 0)), n: 0.5, footprint: 6))
            #expect(simd_dot(street.colour, SIMD3(0.2126, 0.7152, 0.0722)) < light)
        }
        #expect(yards.count > 40)
        #expect(yards.max()! < yards.min()! * 1.7)
    }

    /// Mars's outposts keep near its base: past it one lone habitat, on ground level enough for its domes, and the marker
    /// lights thinned out. A world of Mars with no base has them all the way.
    @Test func marsIsNearlyEmpty() throws {
        let w = WarpGateTests.world("jezero")
        let road = try #require(RouteDressing.roads(w).first { $0.id == -1 })
        let away = stride(from: 0.0, to: road.line.length, by: 20).filter { !Outposts.settled(w, road, $0) }
        #expect(Double(away.count) > road.line.length / 20 * 0.3, "most of the lap is open country")
        let lit = away.filter { Outposts.marker(w, road, $0) != nil }.count
        #expect(Double(lit) < Double(away.count) * 0.7)
        #expect(lit > away.count / 4, "enough to show the road at night")
        for s in stride(from: 600.0, to: road.line.length, by: 1900) {
            guard let h = Outposts.habitat(w, road, at: s) else { continue }
            #expect(s == 600 || Outposts.settled(w, road, s))
            let (p, q) = RouteDressing.habitatDomes(road.frame(h.s), side: h.side)
            for (dome, radius, floor) in [(p, Float(9), h.floors.0), (q, 6, h.floors.1)] {
                let lie = RouteDressing.lie(RouteDressing.groundAt(w), dome, radius: radius)
                #expect(floor < lie.low, "a dome in the air at \(h.s) m")
                #expect(lie.high - floor < 5.5, "a dome buried at \(h.s) m")
            }
        }
    }

    /// Every pyramid's corners are in the ground, and none stands on a street.
    @Test func pyramidsAreSeated() {
        let w = WarpGateTests.world("neon")
        var count = 0
        for job in RouteDressing.jobs(w) {
            let chunk = RouteDressing.buildChunk(w, job, units: .metric, record: true)
            for f in chunk.footprints ?? [] where f.kind == "pyramid" {
                count += 1
                for c in f.corners {
                    #expect(w.ground(c.x, c.y).h > f.y0 - 0.5, "a corner hangs \(f.y0 - w.ground(c.x, c.y).h) m up")
                    #expect(w.index.nearest(c, within: RouteMap.halfWidth) == nil, "on a street")
                }
            }
        }
        #expect(count > 0)
    }

    /// The Tour's sky is Mars's on Mars and nowhere else, changing over 40 m at each gate; a ride all on Mars, or that never
    /// goes there, has none of it.
    @Test func marsHasItsOwnSky() throws {
        let w = WarpGateTests.world("tour")
        let sky = try #require(CountrySky(w, clock: nil))
        let gates = WarpGates.of(w)
        #expect(gates.gates.contains { $0.realm == .mars })
        for g in gates.gates where (g.before == .mars) != (g.after == .mars) {
            let into = g.after == .mars
            #expect(sky.share(line: g.line, s: g.s - 25) == (into ? 0 : 1))
            #expect(abs(sky.share(line: g.line, s: g.s) - 0.5) < 0.01)
            #expect(sky.share(line: g.line, s: g.s + 25) == (into ? 1 : 0))
        }
        let home = w.atmosphere
        #expect(sky.over(home, minute: nil, share: 0).horizon == home.horizon)
        let mars = sky.over(home, minute: nil, share: 1)
        #expect(mars.horizon != home.horizon)
        #expect(mars.sunDir == home.sunDir, "the ground's shadows are worked out for one sun")
        #expect(CountrySky(WarpGateTests.world("jezero"), clock: nil) == nil)
        #expect(CountrySky(WarpGateTests.world("harbour"), clock: nil) == nil)
    }

    @Test("Mars's rocks go further into a slope, never on the level nor out of sight") func rocksSinkIntoSlopes() {
        #expect(Outposts.rockSink(.marsBoulder, scale: 1, slope: 0) == 0)
        #expect(Outposts.rockSink(.rock, scale: 1, slope: 0.4) == 0)
        let gentle = Outposts.rockSink(.marsBoulder, scale: 1, slope: 0.1), steep = Outposts.rockSink(.marsBoulder, scale: 1, slope: 0.4)
        #expect(gentle > 0.2 && steep >= gentle && steep <= 1.05)
    }
}
