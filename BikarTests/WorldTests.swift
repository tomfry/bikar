import Foundation
import Testing
import simd
import UIKit
import SceneKit
import Metal
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld
@testable import BikarUI

struct ForkTests {
    private func course(_ type: CourseType, seed: UInt64, minutes: Int = 45, map: String = "trefoil") -> Course {
        CourseGenerator.make(CourseRequest(type: type, durationMin: minutes, seed: seed, mapID: map), ftp: 250, mass: 87)
    }

    @Test func forkingTypesGetForks() {
        for type in [CourseType.hilly, .rolling, .flat, .granFondo] {
            let c = course(type, seed: 11)
            #expect(!c.forks.isEmpty, "\(type) should offer a route choice")
            for f in c.forks {
                #expect(f.mainTitle != f.altTitle)
                let ratio = f.altLength / f.mainLength
                #expect(ratio > 0.5 && ratio < 1.65, "\(type) fork \(f.id) length ratio \(ratio)")
                #expect(f.start > c.raceStart && f.start + f.mainLength < c.raceFinish)
            }
        }
        // On the island the roads fork whatever the workout: a junction is a junction.
        #expect(!course(.intervals, seed: 3).forks.isEmpty)
        #expect(!course(.mountain, seed: 3).forks.isEmpty)
        // Two Summits' split through the warp tunnels to Mars is there whatever the workout.
        #expect(!course(.intervals, seed: 3, minutes: 90, map: "summits").forks.isEmpty)
        #expect(MapLap.of(MapLibrary.find("summits")!).forks.count == 1, "the warp tunnels to Mars")
    }

    @Test func alternativeRejoinsAtTheSameHeight() {
        for seed: UInt64 in [1, 5, 9, 23, 77] {
            for type in [CourseType.hilly, .flat, .rolling] {
                let base = course(type, seed: seed, minutes: 60)
                for f in base.forks {
                    let alt = base.resolving(f.id, alt: true)
                    let delta = f.altLength - f.mainLength
                    #expect(abs(alt.totalLength - (base.totalLength + delta)) < 0.01)
                    // 200 m after the rejoin both versions of the course are at the same height.
                    let d = f.start + f.mainLength + 200
                    let gap = abs(base.elevation(at: d) - alt.elevation(at: d + delta))
                    #expect(gap < 0.6, "\(type) seed \(seed) fork \(f.id) rejoins \(gap) m off")
                    #expect(alt.forks.first { $0.id == f.id }?.tookAlt == true)
                    // Later forks move with the road.
                    for g in base.forks where g.start > f.start {
                        #expect(abs((alt.forks.first { $0.id == g.id }!.start) - (g.start + delta)) < 0.01)
                    }
                }
            }
        }
    }
}

struct RouteTests {
    private func world(_ type: CourseType, seed: UInt64, minutes: Int = 45, map: String = "trefoil") -> WorldModel {
        let c = CourseGenerator.make(CourseRequest(type: type, durationMin: minutes, seed: seed, mapID: map), ftp: 250, mass: 87)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    @Test func circuitsCloseAndBranchesMeetTheMainRoad() {
        for seed: UInt64 in [2, 8, 31] {
            let w = world(.hilly, seed: seed)
            let r = w.route
            #expect(r.isLoop)
            #expect(simd_distance(r.main.position(0), r.main.position(r.main.length)) < 3)
            #expect(!r.lapForks(of: w.course).isEmpty)
            for f in r.lapForks(of: w.course) {
                guard let b = r.branches[f.id] else { Issue.record("no branch for fork \(f.id)"); continue }
                #expect(abs(b.length - f.altLength) < 0.01)
                #expect(simd_distance(b.position(0), r.main.position(f.start)) < 1.5)
                #expect(simd_distance(b.position(b.length), r.main.position(f.start + f.mainLength)) < 1.5)
                #expect(abs(b.height(b.length) - r.main.height(f.start + f.mainLength)) < 1.5)
                // The two branches actually go different ways.
                #expect(simd_distance(b.position(b.length / 2), r.main.position(f.start + f.mainLength / 2)) > 80)
            }
        }
        // Every map is a loop now, the mountain one included.
        let geant = world(.mountain, seed: 4, map: "geant")
        #expect(geant.route.isLoop)
        #expect(simd_distance(geant.route.main.position(0), geant.route.main.position(geant.route.main.length)) < 3)
        let allLoops = MapLibrary.all.allSatisfy { $0.isLoop }
        #expect(allLoops)
    }

    @Test func ridingTheAlternativeIsContinuous() {
        let w = world(.hilly, seed: 8)
        guard let f = w.course.forks.first else { Issue.record("no fork"); return }
        let alt = w.course.resolving(f.id, alt: true)
        for d in [f.start - 1, f.start + 1, f.start + f.altLength - 1, f.start + f.altLength + 1] {
            let a = w.route.point(d, in: alt), b = w.route.point(d + 0.5, in: alt)
            #expect(simd_distance(a, b) < 1.5, "jump at \(d)")
        }
        #expect(w.route.place(f.start + 10, in: alt).line == f.id)
        #expect(w.route.place(f.start + 10, in: w.course).line == -1)
    }

    @Test func groundIsFlatOnTheRoadAndFinite() {
        let w = world(.rolling, seed: 5)
        var worst: Float = 0, above: Float = 0
        var s = 0.0
        while s < w.route.main.length {
            let p = w.route.main.point(s)
            let g = w.ground(p.x, p.z)
            #expect(g.h.isFinite)
            // (Where a lower road runs within a verge of this one's edge, the ground keeps under that one.)
            let low = w.index.lowestPass(SIMD2(p.x, p.z), within: RouteMap.halfWidth + (w.hasHeightGrid ? WorldModel.gridVerge : WorldModel.verge)) ?? p.y
            let off = abs(g.h - (min(p.y, low) - 0.18))
            if abs(g.h - (p.y - 0.18)) > 0.5 * Float(w.route.relief) { print("[ground] at \(s): \(p.y - 0.18 - g.h) m under this road, \(off) m off the lowest near, \(p.y - low) m lower") }
            worst = max(worst, off)
            above = max(above, g.h - (p.y - 0.18))
            s += 97
        }
        // Never through the road; below it, within half a metre of true height, drawn `relief` times as deep as the
        // world is drawn taller (where it falls away below the road, the road's skirt runs down to it).
        #expect(above < 0.05, "ground pokes through the road by \(above) m")
        #expect(worst < 0.5 * Float(w.route.relief), "ground under the road is off by \(worst) m")
        let lo = w.route.lo, hi = w.route.hi
        for i in 0..<20 {
            let x = lo.x + (hi.x - lo.x) * Float(i) / 19
            let g = w.ground(x, (lo.y + hi.y) / 2)
            #expect(g.h.isFinite)
        }
    }

    @Test func worldBuildsQuickly() {
        let c = CourseGenerator.make(CourseRequest(type: .granFondo, durationMin: 120, seed: 3), ftp: 250, mass: 87)
        let (w, built) = BuildTimeTests.quickest(under: 5) { WorldModel(course: c, choice: SceneryChoice(world: .tour)) }
        var n = 0
        let t1 = Date()
        for i in 0..<20_000 {
            let s = Double(i % 2000) * 17
            let p = w.route.main.position(s) + SIMD2(Float(i % 37) * 9, Float(i % 23) * 13)
            if w.ground(p.x, p.y).h.isFinite { n += 1 }
        }
        let sampled = Date().timeIntervalSince(t1)
        print("[world] gran fondo \(Int(c.totalLength)) m built in \(String(format: "%.2f", built)) s; 20k ground samples in \(String(format: "%.3f", sampled)) s; grid \(w.fields.w)x\(w.fields.h)")
        #expect(n == 20_000)
        #expect(built < 5)
    }
}

struct CoastTests {
    @Test func coastHasSeaOnOneSide() {
        // The Corniche hugs Velora's east coast: along its seaward half the water is within a few hundred metres
        // on the right (the loop runs east along the south coast first), and never on the left.
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 7, mapID: "corniche"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice(world: .coast, time: .sunset, weather: .clear))
        guard let wl = w.waterLevel else { Issue.record("no water"); return }
        let lap = w.route.main.length
        var wetLeft = 0, wetRight = 0, n = 0
        var s = 0.0
        while s < lap * 0.55 {
            let p = w.route.main.position(s), r = w.route.main.right(s)
            for (side, o) in [(-1 as Float, 450 as Float), (1, 450)] {
                let q = p + r * side * o
                if w.ground(q.x, q.y).h < wl { if side < 0 { wetLeft += 1 } else { wetRight += 1 } }
            }
            n += 1
            s += 200
        }
        print("[sea] wet left \(wetLeft) right \(wetRight) of \(n)")
        #expect(wetRight > n / 2, "the sea is on the right along the Corniche")
        #expect(wetLeft == 0, "and never on the left")
        // Mars is land across the sea too (Jezero crater), and its floor stands above the water.
        let mars = WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 7, mapID: "jezero"), ftp: 250, mass: 87),
                              choice: SceneryChoice())
        #expect(mars.waterLevel == 0)
        #expect(mars.route.main.height(100) > 20)
        #expect(mars.plan.isMars, "the whole course is Martian, so the sky is too")
    }
}

struct RoadIndexTests {
    /// The nearest-road search must agree with brute force, including between fork branches.
    @Test func nearestRoadMatchesBruteForce() {
        // (On the Trefoil, which forks: Auto's pick for a seed changes whenever a map is added.)
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "trefoil"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice(world: .village, time: .day, weather: .clear))
        guard let f = c.forks.first, let b = w.route.branches[f.id] else { Issue.record("no fork"); return }
        for k in 1..<10 {
            let t = Double(k) / 10
            let pm = w.route.main.position(f.start + t * f.mainLength), pb = b.position(t * f.altLength)
            let q = pm + (pb - pm) * 0.12
            var best = Float.greatestFiniteMagnitude
            for (_, line) in w.route.lines { for p in line.xz { best = min(best, simd_distance(p, q)) } }
            guard best < 290 else { continue }
            let hit = w.index.nearest(q, within: 300)
            #expect(hit != nil)
            #expect(abs((hit?.dist ?? 0) - best) < 3, "probe \(k): index \(hit?.dist ?? -1) vs brute \(best)")
        }
    }
}

struct BuildTimeTests {
    /// The quickest of up to three goes, stopping at the first under `limit`: other tests and builds share the machine, and a
    /// limit is on the work, not on them.
    static func quickest<T>(under limit: Double, _ work: () -> T) -> (T, Double) {
        var best: (T, Double)?
        for _ in 0..<3 {
            let t0 = Date()
            let made = work()
            let took = Date().timeIntervalSince(t0)
            if best.map({ took < $0.1 }) ?? true { best = (made, took) }
            if took < limit { break }
        }
        return best!
    }

    @Test func roadsideAndTilesBuildInGoodTime() {
        let c = CourseGenerator.make(CourseRequest(type: .granFondo, durationMin: 120, seed: 3), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice(world: .tour))
        let (chunks, dressing) = Self.quickest(under: 8) { RouteDressing.build(w, units: .metric) }
        let verts = chunks.reduce(0) { $0 + $1.road.vertexCount + $1.props.vertexCount + $1.animated.vertexCount + $1.windows.vertexCount }
        let t1 = Date()
        let p = w.route.main.position(5000)
        var tileVerts = 0
        for j in -2...2 {
            for i in -2...2 {
                let key = TileKey(i: Int32((p.x / TileBuilder.size).rounded(.down)) + Int32(i), j: Int32((p.y / TileBuilder.size).rounded(.down)) + Int32(j))
                let out = TileBuilder.build(w, key, lod: 0, props: true)
                tileVerts += out.ground.vertexCount + out.props.vertexCount + out.foliage.vertexCount
            }
        }
        let tiles = Date().timeIntervalSince(t1)
        print("[build] \(Int(c.totalLength)) m: dressing \(String(format: "%.2f", dressing)) s, \(chunks.count) chunks, \(verts) verts; 25 near tiles \(String(format: "%.2f", tiles)) s, \(tileVerts) verts")
        #expect(dressing < 8)
    }
}

struct MarsProbe {
    @Test func marsRoadsideHasAHabitat() {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 21), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice(world: .mars, time: .day, weather: .clear))
        let chunks = RouteDressing.build(w, units: .metric)
        for (i, ch) in chunks.prefix(6).enumerated() {
            print("[mars] chunk \(i) props \(ch.props.vertexCount) glow \(ch.glow.vertexCount) lamps \(ch.lamps.count) spinners \(ch.spinners.count) centre \(ch.centre)")
        }
        // The first stands 600 m into the lap, or at the first level ground after it (`Outposts`).
        #expect(chunks.prefix(6).contains { !$0.lamps.isEmpty }, "a habitat's airlock lamp in the first 2.4 km")
    }

    /// Mars has its rovers at set places, the Neon Quarter its light-cycles.
    @Test func veloraSetPiecesAreBuilt() {
        func chunks(_ map: String, relief: Double = RouteMap.relief) -> [RouteDressing.Chunk] {
            let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: map), ftp: 250, mass: 87)
            let w = WorldModel(course: c, choice: SceneryChoice(), relief: relief)
            return RouteDressing.build(w, units: .metric)
        }
        // Built chunks are baked: the meshes live in `geos` (road, glow, props, …), so count their vertices there.
        func verts(_ ch: RouteDressing.Chunk, _ i: Int) -> Int {
            guard i < ch.geos.count, let g = ch.geos[i] else { return 0 }
            return g.geometry.sources(for: .vertex).first?.vectorCount ?? 0
        }
        // What's lit: the props, and the faces in projected textures (ModelTextures: a rover's panels and wheels).
        func lit(_ ch: RouteDressing.Chunk) -> Int {
            verts(ch, 2) + ch.texturedGeos.reduce(0) { $0 + ($1.box.geometry.sources(for: .vertex).first?.vectorCount ?? 0) }
        }
        // The rovers stand at set distances, the big ones 1500 m into every 4.2 km, the small ones 3400 m: each where it's
        // built a footprint (`CountryProps.marsRover`, `smallRover`). Race furniture comes first (a group out on a climb
        // and its buggy: Kodiak Rise's top is 30 m past the first big rover's place, and it isn't built), so they're
        // counted over the lap. (By footprint: the vertices round them are the crowds' and the ground's.)
        let mars = chunks("jezero", relief: 1)
        for (i, ch) in mars.prefix(10).enumerated() { print("[mars] chunk \(i) props \(verts(ch, 2)) glow \(verts(ch, 1)) centre \(ch.centre)") }
        // (Footprints as the clash tests record them: a baked chunk keeps none.)
        let world = WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: "jezero"), ftp: 250, mass: 87),
                               choice: SceneryChoice(), relief: 1)
        let jobs = RouteDressing.jobs(world).filter { $0.road == 0 }
        let prints = jobs.map { RouteDressing.buildChunk(world, $0, units: .metric, record: true).footprints ?? [] }
        func rovers(big: Bool) -> [Int] {
            prints.indices.filter { i in prints[i].contains { $0.kind == "rover" && ($0.radius > 1.2) == big } }
        }
        print("[mars] big rovers in chunks \(rovers(big: true)), small in \(rovers(big: false))")
        #expect(mars.count > 9)
        #expect(rovers(big: true).count >= 2, "the big rovers, 1500 m into every 4.2 km")
        #expect(rovers(big: false).count >= 2, "the small rovers, 3400 m into every 4.2 km")
        #expect(rovers(big: true).allSatisfy { lit(mars[$0]) > 600 }, "a big rover's model, where it stands")
        let neon = chunks("neon")
        #expect(neon.count > 1)
        #expect(verts(neon[0], 1) > 600, "light-cycles' rims and strips glow in chunk 0")
        // (The vines are planted on the ground's own fields: PlantedRowsTests.)
    }

    /// The designed villages: Trefoglio stands on the Trefoil's hub, so its first chunk is streets of townhouses
    /// (tens of thousands of vertices of walls, roofs and windows) while a chunk out in the vineyards is bare by
    /// comparison; Porto Levante has a square with a chapel and a fountain.
    @Test func villagesAreBuilt() {
        func world(_ map: String) -> WorldModel {
            let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: map), ftp: 250, mass: 87)
            return WorldModel(course: c, choice: SceneryChoice())
        }
        func verts(_ ch: RouteDressing.Chunk, _ i: Int) -> Int {
            guard i < ch.geos.count, let g = ch.geos[i] else { return 0 }
            return g.geometry.sources(for: .vertex).first?.vectorCount ?? 0
        }
        let w = world("trefoil")
        guard let island = w.velora else { Issue.record("no island"); return }
        // Trefoglio's heart is on the First Leaf, 300 m out of the hub; the hub itself is the edge of the village.
        let heart = w.route.main.position(320)
        let hit = island.village(at: heart)
        #expect(hit?.village.name == "Trefoglio" && (hit?.t ?? 1) < 0.3, "the First Leaf runs through Trefoglio")
        #expect((island.village(at: w.route.main.position(0))?.t ?? 0) > 0.6, "the hub is at the village's edge")
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let first = RouteDressing.buildChunk(w, jobs[0], units: .metric)
        let country = RouteDressing.buildChunk(w, jobs[2], units: .metric)   // 800–1200 m: the First Leaf's climb between Trefoglio and San Vito
        let shops = first.banners.filter { if case .flat = $0.art { return true } else { return false } }.count
        print("[village] Trefoglio chunk props \(verts(first, 2)) windows \(verts(first, 4)) banners \(first.banners.count); country props \(verts(country, 2)) windows \(verts(country, 4)) banners \(country.banners.count)")
        // Its houses are kept by the square, each in its levels of detail (`VillageDetail`).
        func houses(_ ch: RouteDressing.Chunk) -> Int { ch.village.baked.reduce(0) { $0 + $1.triangles.near } }
        print("[village] houses: \(houses(first)) triangles, country \(houses(country))")
        #expect(houses(first) > 20_000 && houses(first) > 2 * houses(country), "streets of houses")
        #expect(first.village.baked.contains { $0.slots.contains { $0.slot == .windows && $0.near != nil } }, "windows in them")
        #expect(shops >= 5, "shop signs and the village's name")
        #expect(shops > country.banners.count + 3, "the country has far fewer boards")
        // Its name stands where the road leaves it (784 m); at the hub the start's own furniture has the verge.
        let edge = RouteDressing.buildChunk(w, jobs[1], units: .metric)
        #expect(edge.banners.contains { if case .flat(let t, _, _, _) = $0.art { return t == "TREFOGLIO" } else { return false } }, "the village's name sign")
        #expect(!first.crowd.isEmpty, "locals in the square")
    }
}


struct MapLibraryTests {
    /// London is the real city: its data loads, the loop is ridden as whole laps at true scale, the Thames
    /// is where the map says, and the road crosses it on Chelsea Bridge and Waterloo Bridge.
    @Test func londonIsRealAndRiddenAsLaps() {
        guard let design = MapLibrary.find("london") else { Issue.record("no London map"); return }
        let lap = MapLap.of(design)
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: "london"), ftp: 250, mass: 87)
        #expect(c.totalLength > 1.5 * lap.length, "a 60-minute ride is more than a lap of \(Int(lap.length)) m")
        #expect(abs(c.estDuration - 3600) < 5, "the workout keeps its length")
        #expect(c.subtitle.contains("lap"))
        let w = WorldModel(course: c, choice: SceneryChoice())
        #expect(w.route.wraps)
        #expect(abs(w.route.main.length - lap.length) < 0.01, "the road is one lap")
        #expect(abs(w.route.scale - design.metresPerUnit!) / design.metresPerUnit! < 0.01, "drawn at true scale")
        guard let city = w.city else { Issue.record("London's data didn't load"); return }
        #expect(city.buildings.count > 3000)
        #expect(!city.river.isEmpty && city.riverField != nil)
        #expect(city.trees.count > 500)
        // Every tree is a surveyed one: a real height and spread, and a kind the game has a model for.
        #expect(city.treesSurveyed)
        #expect(city.trees.allSatisfy { $0.height >= 2 && $0.height <= 45 && $0.spread > 0.5 && (0...7).contains($0.kind) })
        #expect(Set(city.trees.map(\.kind)).count >= 5, "planes, limes, cherries, birches and the rest, not one kind of tree")
        // The Thames: water under Chelsea Bridge, dry land on the Palace forecourt.
        let chelsea = w.route.main.position(3_250)
        #expect(city.inRiver(chelsea), "Chelsea Bridge is over the water")
        #expect(w.riverDist(chelsea) < w.route.riverHalfWidth)
        let start = w.route.main.position(0)
        #expect(!city.inRiver(start))
        #expect(w.ground(start.x, start.y).h.isFinite)
        // Crossings found by the builder (Chelsea, Waterloo, the Lambeth Bridge approach), each with its bridge baked and
        // placed in London's landmark book (BikarTests/BridgeBake.swift).
        let site = Landmarks.Site.make(w)
        #expect(site != nil)
        #expect((site?.crossings.count ?? 0) >= 2)
        #expect((site?.book.placed.filter { $0.routes.contains("london") }.count ?? 0) >= (site?.crossings.count ?? 0))
        #expect(site?.hasBuildings == true)
        // Landmarks stand where the data puts them (nothing pushed more than a nudge).
        // (Battersea Power Station's tube station stands on the map's own footprint of it, so it isn't in the list.)
        for pl in site?.placed ?? [] {
            guard let spot = design.landmarks.first(where: { $0.kind == pl.kind }) else { continue }
            #expect(simd_distance(pl.at, w.route.world(spot.at)) < 25, "\(pl.kind) moved too far")
        }
        #expect(site?.placed.contains { $0.kind == "batterseaPowerStation" } == true)
        #expect(site?.placed.contains { $0.kind == "batterseaTube" } == true)
        // Street names follow the ride.
        #expect(design.roadName(atFraction: 6_500 / lap.length) == "Albert Embankment")
    }

    /// Velora: one island, nine routes. The other roads are laid out too, the country comes from the regions, the
    /// sea is beyond the coast, and a fork's other road is a real road of the island.
    @Test func threeIslandsAreBridged() {
        // Ponte Lungo, between Mezzo and Ponente: the road is a deck 12 m up with the sea bed under it.
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 50, seed: 4, mapID: "islands"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        guard let island = w.velora else { Issue.record("no island data"); return }
        #expect(island.bridges.count == 10, "four bridges join the Three Islands; a bridge and a causeway join each of Isola Bianca, Isola Lunga and Isola Corvo")
        let mid = w.route.world(w.course.request.design.unit(metres: SIMD2(-2475, 6250)))
        #expect(island.onBridge(mid, within: 30))
        #expect(island.coastFactor(mid) < 0, "the middle of the span is over the sea")
        #expect(w.ground(mid.x, mid.y).h < 0, "the sea bed stays under the deck")
        // The islands are land, villages on their shores.
        let levante = w.route.world(w.course.request.design.unit(metres: SIMD2(-2700, 4650)))
        #expect(island.coastFactor(levante) > 0.5)
        #expect(w.dominant(island.biome(levante)) == .village)
        #expect(w.ground(levante.x, levante.y).h > 40, "the top of Levante is a hill")
    }

    @Test func veloraIsOneIsland() {
        let lakeside = MapLibrary.find("lakeside")!
        #expect(lakeside.isVelora && lakeside.isTrueScale)
        let c = CourseGenerator.make(CourseRequest(type: .rolling, durationMin: 50, seed: 9, mapID: "lakeside"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        guard let island = w.velora else { Issue.record("no island data"); return }
        #expect(w.route.extras.count > 50, "the rest of the island's roads are there")
        #expect(w.route.boundsHi.x - w.route.boundsLo.x > 12_000, "the world is the whole island")
        #expect(w.waterLevel == 0)
        // Lakeside is forest country; the harbour is a city; the desert is desert.
        let lake = w.route.main.position(500)
        #expect(w.dominant(island.biome(lake)) == .forest)
        let harbour = w.route.world(w.course.request.design.unit(metres: SIMD2(200, 3700)))
        #expect(w.dominant(island.biome(harbour)) == .city)
        let desert = w.route.world(w.course.request.design.unit(metres: SIMD2(4600, -2500)))
        #expect(w.dominant(island.biome(desert)) == .desert)
        // Out to sea the ground is under the water; on the col it's high.
        let sea = w.route.world(w.course.request.design.unit(metres: SIMD2(-2000, -4900)))   // the channel to Mars
        #expect(w.ground(sea.x, sea.y).h < 0)
        let col = w.route.world(w.course.request.design.unit(metres: SIMD2(-4350, -200)))
        #expect(w.ground(col.x, col.y).h > 500)
        // The Lakeside Loop has no fork.
        #expect(w.route.lapForks(of: c).isEmpty && c.forks.isEmpty)
        // The Corniche's fork is Headland Hill Road, and every lap gets its own copy.
        let corniche = MapLibrary.find("corniche")!
        let cc = CourseGenerator.make(CourseRequest(type: .rolling, durationMin: 50, seed: 9, mapID: "corniche"), ftp: 250, mass: 87)
        let cw = WorldModel(course: cc, choice: SceneryChoice())
        let lapForks = cw.route.lapForks(of: cc)
        #expect(lapForks.count == 1 && lapForks[0].altTitle == "HEADLAND HILL ROAD")
        #expect(cc.forks.count >= 1 && cc.forks.count <= Int((cc.totalLength / MapLap.of(corniche).length).rounded(.up)))
        #expect(cc.forks.allSatisfy { cw.route.line($0.id).length > 100 && $0.start > cc.raceStart && $0.start + $0.mainLength < cc.raceFinish })
        // Later laps' forks sit a lap further on, on the same junction.
        if cc.forks.count >= 2 {
            #expect(abs(cc.forks[1].baseStart - cc.forks[0].baseStart - MapLap.of(corniche).length) < 1)
            let p0 = cw.route.place(cc.forks[0].baseStart + 50, in: cc), p1 = cw.route.place(cc.forks[1].baseStart + 50, in: cc)
            #expect(p0.line == -1 && p1.line == -1 && abs(p0.s - p1.s) < 1, "the same spot on the road, a lap apart")
        }
        // The route reads its street names and the zones follow the island.
        #expect(lakeside.roadName(atFraction: 0.1) == "Lakeside")
        #expect(w.plan.biomes.contains(.forest))
    }

    @Test func everyMapBuildsAWorld() {
        for d in MapLibrary.all {
            let type = d.suits.first ?? .hilly
            let c = CourseGenerator.make(CourseRequest(type: type, durationMin: 45, seed: 5, mapID: d.id), ftp: 250, mass: 87)
            let w = WorldModel(course: c, choice: SceneryChoice())
            let r = w.route
            #expect(r.isLoop == d.isLoop, "\(d.name)")
            if d.isLoop { #expect(simd_distance(r.main.position(0), r.main.position(r.main.length)) < 3, "\(d.name) should close") }
            // The road is the course, or one lap of it on true-scale maps ridden as laps.
            let lapLength = d.isTrueScale ? MapLap.of(d).length : c.totalLength
            #expect(abs(r.main.length - lapLength) < 0.01, "\(d.name)")
            if d.isTrueScale { #expect(r.wraps, "\(d.name) is ridden as laps") }
            // Forks only where the map designs splits, and only on roads that fork (a lap map copies them per lap).
            let canFork = CourseGenerator.forkTypes.contains(type) || d.isTrueScale
            let laps = d.isTrueScale ? max(Int((c.totalLength / lapLength).rounded()), 1) : 1
            #expect(c.forks.count <= d.splits.count * laps, "\(d.name)")
            // (Every course long enough to reach its first split gets it: Two Summits' warp tunnels are three-quarters of
            // the way round.)
            if canFork, let first = d.splits.map(\.u0).min(), c.totalLength > first * lapLength + 200 {
                #expect(!c.forks.isEmpty, "\(d.name) should get at least one of its \(d.splits.count) splits")
            }
            for f in r.lapForks(of: c) {
                guard let b = r.branches[f.id] else { Issue.record("\(d.name): no branch for fork \(f.id)"); continue }
                #expect(simd_distance(b.position(0), r.main.position(f.start)) < 1.5, "\(d.name) branch start")
                #expect(simd_distance(b.position(b.length), r.main.position(f.start + f.mainLength)) < 1.5, "\(d.name) branch end")
                #expect(simd_distance(b.position(b.length / 2), r.main.position(f.start + f.mainLength / 2)) > 60, "\(d.name) branch should go its own way")
            }
            // Locked maps bring their country with them.
            if let lock = d.lockedTo.first { #expect(w.plan.biomes.allSatisfy { d.allows($0) }, "\(d.name) should be \(lock.title)") }
            // Nothing silly in the geometry.
            var s = 0.0
            while s < r.main.length { #expect(w.ground(r.main.point(s).x, r.main.point(s).z).h.isFinite); s += 500 }
        }
    }

    @Test func figureOfEightCrosses() {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 5, mapID: "eight"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice(world: .village))
        if w.route.crossings.isEmpty {
            // Closest approach between far-apart points on the road, to see why no crossing was found.
            let line = w.route.main
            var best: (Float, Double, Double) = (1e9, 0, 0)
            var a = 0.0
            while a < line.length { var b = a + 400; while b < line.length { let d = simd_distance(line.position(a), line.position(b)); if d < best.0 { best = (d, a, b) }; b += 20 }; a += 20 }
            print("[map] eight: closest far-apart points \(best.0) m apart at \(Int(best.1)) and \(Int(best.2)) of \(Int(line.length)); loop \(w.route.isLoop)")
        }
        #expect(!w.route.crossings.isEmpty, "the figure of eight should cross itself")
        for x in w.route.crossings { print("[map] eight crossing at \(x.point) low \(x.lowHeight) high \(x.highHeight) bridge \(x.isBridge)") }
        // The Trefoil passes through its hub three times, which counts as the road meeting itself, but never
        // at different heights: no flyover there.
        let plain = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 5, mapID: "trefoil"), ftp: 250, mass: 87)
        #expect(!WorldModel(course: plain, choice: SceneryChoice()).route.crossings.contains { $0.isBridge })
    }

    @Test func autoPicksSomethingSuitable() {
        #expect(MapLibrary.auto(for: .mountain, world: .alpine, seed: 1).suits.contains(.mountain))
        let crit = MapLibrary.auto(for: .crit, world: .city, seed: 1).id
        #expect(["harbour", "london"].contains(crit), "a city crit gets one of the city circuits")
        #expect(MapLibrary.auto(for: .flat, world: .forest, seed: 3).allows(.forest))
        let scenery = SceneryChoice(world: .coast)
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 30, seed: 3, mapID: "geant"), ftp: 250, mass: 87)
        let plan = WorldPlan.make(course: c, choice: scenery)
        #expect(plan.biomes.contains(.alpine) && !plan.biomes.contains(.coast), "the Col du Géant is in the Alps whatever you pick")
        // Mars still bends to its lock.
        let mars = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 30, seed: 3, mapID: "jezero"), ftp: 250, mass: 87)
        #expect(WorldPlan.make(course: mars, choice: scenery).biomes == [.mars])
        // The Tour of Velora runs through the warp tunnels: lake country, then Mars, then back; the tunnels are under the sea.
        let warp = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 40, seed: 3, mapID: "tour"), ftp: 250, mass: 87)
        let ww = WorldModel(course: warp, choice: SceneryChoice())
        #expect(ww.plan.biomes.contains(.mars) && ww.plan.biomes.contains(.forest))
        var tunnelled = 0, wet = 0
        var s = 0.0
        while s < ww.route.main.length {
            let p = ww.route.main.position(s)
            if ww.velora?.inTunnel(p) == true {
                tunnelled += 1
                let r = ww.route.main.right(s)
                if ww.ground(p.x + r.x * 40, p.y + r.y * 40).h < 0 { wet += 1 }
            }
            s += 50
        }
        #expect(tunnelled > 40, "the Tour spends a good stretch in the warp tunnels")
        // (A third or more: the baked island's shore by the tunnels' ends is the Tour's, the same on every course.)
        #expect(wet * 10 >= tunnelled * 3, "with the sea either side of them for the middle stretch")
    }
}

/// Street View (Packages/BikarApp/Sources/BikarUI/Home/StreetView.swift) stands on the solo course's own road.
@MainActor
struct StreetViewTests {
    @Test func streetViewRollsRoundTheLapWithoutAJump() {
        var r = CourseRequest(mapID: "lakeside")
        r.solo = SoloPlan()
        let c = CourseGenerator.make(r, ftp: 250, mass: 84)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let feed = StreetFeed(world: w, s: 0, settings: AppSettings(), kit: Kit())
        let len = w.route.main.length
        // The world's main road is one lap of the map, so places along it are places on the lap (street names, grades).
        #expect(abs(len - MapLap.of(r.design).length) < len * 0.02)
        feed.jump(to: len - 10)
        feed.move(by: 30)
        #expect(feed.s > len, "rolling on over the line carries on rather than jumping the camera back")
        #expect(abs(feed.lapPosition - 20) < 0.01)
        let f = feed.sceneFrames()
        #expect(f.you.line == -1 && f.others.isEmpty && !f.running, "you alone, on the main road, standing still")
        feed.jump(to: len * 5)
        #expect(feed.s <= len, "a jump stays on the lap")
    }
}

struct RideCameraRigTests {
    private func opacity(_ eye: SIMD3<Float>, _ bike: SIMD3<Float>, focus: SIMD3<Float>? = nil,
                         yaw: Float = 0) -> Float {
        RideCameraRig.opponentOpacity(eye: eye, focus: focus, bike: bike,
            orientation: simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)), distance: simd_distance(eye, bike))
    }

    @Test func lensClearsTheWholeBikeEvenWithoutAFollowTarget() {
        #expect(opacity(SIMD3(0, 1.66, -0.42), .zero) == 0)
        #expect(opacity(SIMD3(0, 0.35, -1.22), .zero) == 0)
        #expect(opacity(SIMD3(1.42, 0.7, 0), .zero, yaw: .pi / 2) == 0)
        let edge = opacity(SIMD3(1.2, 1.1, 0), .zero)
        #expect(edge > 0 && edge < 1)
        #expect(opacity(SIMD3(1.8, 1.1, 0), .zero) == 1)
    }

    @Test func noHelmetIsLeftOnItsOwnAtTheBottomOfThePicture() {
        // A camera 2.2 m up looking level; the road's riders come up from behind it.
        func drawn(_ ahead: Float, _ shown: Bool) -> Bool {
            RideCameraRig.framed(eye: SIMD3(0, 2.2, 0), forward: SIMD3(0, 0, -1), up: SIMD3(0, 1, 0),
                                 bike: SIMD3(1, 0, -ahead), halfTall: 0.374, shown: shown)
        }
        #expect(!drawn(-1, true))
        #expect(!drawn(2.2, true), "only a helmet in the picture")
        #expect(drawn(4, false) && drawn(20, false))
        // One holding their place at the edge keeps as they were.
        #expect(drawn(3, true) && !drawn(3, false))
    }

    @Test func onlyTheRiderBetweenLensAndPlayerFades() {
        let eye = SIMD3<Float>(0, 2.2, 6), focus = SIMD3<Float>(0, 1.1, 0)
        let crossing = SIMD3<Float>(0, 0, 3)
        let alpha = opacity(eye, crossing, focus: focus)
        #expect(alpha > 0 && alpha < 0.25)
        #expect(opacity(eye, crossing) == 1)
        #expect(opacity(eye, SIMD3(1, 0, 3), focus: focus) == 1)
        #expect(opacity(eye, SIMD3(0, 0, -1), focus: focus) == 1)
        #expect(opacity(eye, SIMD3(0, -5, 3), focus: focus) == 1)
        #expect(opacity(eye, crossing, focus: eye) == 1)
    }

    @Test(arguments: [30, 60, 120])
    func aTightTurnKeepsTheRiderInFrame(hz: Int) {
        // 7 m radius half-circle, including a 3 m lane change and a crest.
        var rig = RideCameraRig()
        let dt = 1 / Double(hz)
        var last: SIMD3<Float>?
        for i in 0...(hz * 2) {
            let t = Float(i) / Float(hz)
            let angle = t * .pi / 2
            let lane = 1.5 * sin(angle * 2)
            func point(_ delta: Float) -> SIMD3<Float> {
                let a = angle + delta / 7
                let r = 7 + lane
                return SIMD3(cos(a) * r, 1.2 * sin(a), -sin(a) * r)
            }
            let rider = point(0)
            _ = rig.begin(.chase, rider: rider)
            let (eye, aim) = rig.chase(rider: rider, behind: point(-RideFraming.chase(halfTall: 0.374).back), ahead: point(12),
                                        tangent: SIMD3(-sin(angle), 0, -cos(angle)), indoor: 0, bob: 0, halfTall: 0.374, dt: dt)
            let view = simd_normalize(aim - eye)
            let flat = simd_normalize(SIMD3(view.x, 0, view.z))
            if let last { #expect(simd_distance(flat, last) < 3.7 / Float(hz)) }
            last = flat
            let right = SIMD3(-flat.z, 0, flat.x)
            let up = simd_cross(right, view)
            for height: Float in [0, 1.7] {
                let p = rider + SIMD3(0, height, 0) - eye
                let depth = simd_dot(view, p)
                #expect(depth > 4.5)
                #expect(abs(simd_dot(p, right)) < depth * 0.15)
                #expect(abs(simd_dot(p, up)) < depth * 0.34)
            }
        }
    }

    /// Where the chase view puts things on a straight road of one slope, once it has settled: how far down the picture the
    /// horizon, the road's vanishing point, the rider's helmet and their wheels are (0 the top, 1 the bottom).
    private func picture(slope: Float, halfTall: Float, indoor: Float = 0, hz: Int = 60, seconds: Int = 4)
        -> (horizon: Float, road: Float, helmet: Float, wheels: Float) {
        var rig = RideCameraRig()
        let back = RideFraming.chase(halfTall: halfTall).back - RideCameraRig.indoorCloser * indoor
        var eye = SIMD3<Float>.zero, aim = eye
        for _ in 0...(hz * seconds) {
            (eye, aim) = rig.chase(rider: .zero, behind: SIMD3(0, -slope * back, back), ahead: SIMD3(0, slope * 12, -12),
                                   tangent: SIMD3(0, 0, -1), indoor: indoor, bob: 0, halfTall: halfTall, dt: 1 / Double(hz))
        }
        let view = simd_normalize(aim - eye), up = simd_cross(SIMD3(1, 0, 0), view)
        func down(_ d: SIMD3<Float>) -> Float { 0.5 - simd_dot(d, up) / simd_dot(d, view) / (2 * halfTall) }
        return (down(SIMD3(0, 0, -1)), down(SIMD3(0, slope, -1)), down(SIMD3(0, 1.7, 0) - eye), down(-eye))
    }

    /// The tangents of half the view's height: a phone on its side, an iPad on its side, a phone upright (over its
    /// numbers) and an iPad upright.
    private static let views: [Float] = [0.374, 0.445, 0.8, 0.95]

    @Test func theRoadGetsABottomThirdAndTheSkyRoom() {
        let phone = picture(slope: 0, halfTall: 0.374)
        #expect((0.36...0.42).contains(phone.horizon), "the horizon is at \(phone.horizon)")
        #expect(phone.helmet > phone.horizon - 0.02, "the rider doesn't stand over the road ahead")
        #expect(phone.wheels - phone.helmet > 0.38, "the rider is as large as they were")
        for (a, b) in zip(Self.views, Self.views.dropFirst()) {
            let less = picture(slope: 0, halfTall: a), more = picture(slope: 0, halfTall: b)
            #expect(more.horizon > less.horizon && more.horizon <= 0.511, "a taller view has its horizon lower")
        }
    }

    @Test(arguments: views)
    func theRiderAndTheRoadStayInThePictureOnAnySlope(halfTall: Float) {
        // Drawn slopes, twice the road's own: up to 17% each way.
        for slope: Float in stride(from: -0.34, through: 0.34, by: 0.04) {
            let p = picture(slope: slope, halfTall: halfTall)
            #expect(p.wheels < RideFraming.lowest + 0.01 && p.helmet > 0.2 && p.helmet < p.wheels, "slope \(slope): \(p)")
            #expect(p.road > 0.05 && p.road < 0.75, "slope \(slope): \(p)")
            if abs(slope) <= 0.12 { #expect((0.24...0.6).contains(p.horizon), "slope \(slope): \(p)") }
        }
    }

    @Test func aVeryWideWindowKeepsTheRidersWheels() {
        #expect(picture(slope: 0, halfTall: 0.25).wheels <= RideFraming.lowest + 0.01)
    }

    @Test(arguments: views)
    func indoorsTheCameraComesCloserAndKeepsTheRider(halfTall: Float) {
        let p = picture(slope: 0, halfTall: halfTall, indoor: 1), out = picture(slope: 0, halfTall: halfTall)
        #expect(p.wheels < RideFraming.lowest + 0.01 && p.helmet > 0.3, "\(p)")
        #expect(p.wheels - p.helmet > out.wheels - out.helmet, "closer, so larger")
        // Under the lowest ceiling a map may give (2.5 m), less the 0.6 m every camera keeps from it.
        #expect(RideFraming.chase(halfTall: halfTall).height - 0.3 <= 1.9)
    }

    @Test func theFramingDoesNotDependOnTheFrameRate() {
        let slow = picture(slope: 0.12, halfTall: 0.374, hz: 30, seconds: 1), fast = picture(slope: 0.12, halfTall: 0.374, hz: 120, seconds: 1)
        #expect(abs(slow.horizon - fast.horizon) < 0.005 && abs(slow.wheels - fast.wheels) < 0.005)
    }

    @Test func aRoadTippingOverTurnsTheCameraGently() {
        // From 8% up to 8% down (drawn, 16%) at once: the view tips over in its own time.
        var rig = RideCameraRig(), last: Float?
        let back = RideFraming.chase(halfTall: 0.374).back
        for i in 0..<240 {
            let slope: Float = i < 60 ? 0.16 : -0.16
            let (eye, aim) = rig.chase(rider: .zero, behind: SIMD3(0, -slope * back, back), ahead: SIMD3(0, 0, -12),
                                       tangent: SIMD3(0, 0, -1), indoor: 0, bob: 0, halfTall: 0.374, dt: 1.0 / 60)
            let v = simd_normalize(aim - eye), pitch = asin(v.y)
            if let last { #expect(abs(pitch - last) * 60 < 0.7) }
            last = pitch
        }
    }

    @Test(arguments: [30, 60, 120])
    func theCameraStaysPutWhileARiderDodges(hz: Int) {
        // A dodge out and back in the start's bunch, 0.8 m over: the camera moves less than the rider, slowly.
        var rig = RideCameraRig()
        let dt = 1 / Double(hz)
        var last = rig.lane(0, slack: 1, dt: dt), most: Float = 0
        for i in 0..<(hz * 2) {
            let t = Float(i) / Float(hz)
            let next = rig.lane(0.8 * sin(t * .pi / 2), slack: 1, dt: dt)
            #expect(abs(next - last) * Float(hz) < 0.6)
            most = max(most, abs(next))
            last = next
        }
        #expect(most < 0.55)
        // A real change of line is followed, the rider never more than `slack` off centre.
        for _ in 0..<(hz * 6) {
            last = rig.lane(3.2, slack: 1, dt: dt)
            #expect(abs(last - 3.2) <= 1.001)
        }
        #expect(abs(last - 3.2) < 0.05)
    }

    @Test func cameraCutsDiscardOldMotion() {
        var rig = RideCameraRig()
        for mode in CameraMode.allCases {
            let cut = rig.begin(mode, rider: .zero)
            let continued = rig.begin(mode, rider: SIMD3(0, 0, 0.1))
            #expect(cut && !continued)
            _ = rig.heading(SIMD3(1, 0, 0), dt: 0.016)
            let jumped = rig.begin(mode, rider: SIMD3(80, 0, 40))
            let heading = rig.heading(SIMD3(0, 0, -1), dt: 0.016)
            #expect(jumped)
            #expect(heading == SIMD3(0, 0, -1))
        }
        let f = SIMD3<Float>(0, 0, -1)
        #expect(RideCameraRig.bearing(.zero, tangent: f, limit: 0.5) == f)
        #expect(RideCameraRig.bearing(-f, tangent: f, limit: 0.5) == f)
    }

    @Test func sideCameraClearsTheFinishGantryAcrossLanes() {
        let right = SIMD3<Float>(1, 0, 0)
        var rig = RideCameraRig()
        for lane: Float in [-4.3, -1, 0, 1, 4.3] {
            for angle: Float in [-1.49, -0.6, 0, 0.6, 1.49] {
                let offset = SIMD3(sin(angle), 0, cos(angle))
                let boom = rig.sideBoom(offset, right: right, lane: lane, reach: 5.25, dt: 1.0 / 60)
                #expect(abs(lane + boom.x) < RouteMap.halfWidth)
                #expect(abs(simd_length(boom) - 5.25) < 0.001)
            }
        }
    }

    @Test(arguments: [30, 60, 120])
    func openingALaneCannotSnapTheSideViewBack(hz: Int) {
        var rig = RideCameraRig()
        let dt = 1 / Double(hz)
        let right = SIMD3<Float>(1, 0, 0)
        var last = rig.sideBoom(right, right: right, lane: 4.3, reach: 5.25, dt: dt)
        for _ in 0..<(hz * 3) {
            let next = rig.sideBoom(right, right: right, lane: -2, reach: 5.25, dt: dt)
            #expect(simd_distance(last, next) < 5.25 * 1.16 / Float(hz))
            last = next
        }
        #expect(last.x > 5.24)
    }

    @Test func lowBanksDoNotChangeSides() {
        var rig = RideCameraRig()
        let angle = rig.sideOffset(rightBank: 0, leftBank: 0, dt: 0.02)
        for _ in 0..<120 {
            let next = rig.sideOffset(rightBank: 2.6, leftBank: 0, dt: 0.02)
            #expect(next == angle)
        }
    }

    @Test func changingBanksMakesASmoothOrbit() {
        var rig = RideCameraRig()
        let dt = 1.0 / 60
        var angle = rig.sideOffset(rightBank: 0, leftBank: 10, dt: dt)
        for i in 1...180 {
            let next = rig.sideOffset(rightBank: 10, leftBank: 0, dt: dt)
            if i < 35 { #expect(next == angle) }
            #expect(abs(next - angle) < 0.049)
            angle = next
        }
        #expect(angle < -1.4)
    }
}

/// The rider's static parts are merged into a few nodes (fewer draw calls), and re-dressing still reaches them.
@MainActor struct RiderNodeTests {
    @Test func neonBikeKeepsItsRollingRadiusAndDetailLevels() throws {
        let levels = try #require(RiderModel.levels(for: .neon))
        #expect(RiderModel.hasOwnModel(.neon))
        #expect(levels.count == 3)
        for (level, budget) in zip(levels, [14000, 3000, 850]) {
            let wheel = try #require(level.wheel)
            let bounds = wheel.boundingBox
            #expect(abs(bounds.max.y - 0.34) < 0.001)
            #expect(abs(bounds.min.y + 0.34) < 0.001)
            #expect(bounds.max.x > 0.03 && bounds.max.x < 0.05)   // a slim hoop, not a disc
            #expect(level.triangles <= budget)
            #expect(wheel.elementCount == 1)
            #expect(level.statics?.elementCount == 1)
        }
    }

    @Test func neonTrailExpiresAndDoesNotBridgeAJump() {
        let trail = Slipstream()
        func move(_ x: Float, _ t: Double, _ moving: Bool = true) {
            trail.update(position: SIMD3(x, 0, 0), forward: SIMD3(0, 0, -1), active: true, speed: moving ? 13 : 0, now: t, dt: 0.1)
        }
        move(0, 0)
        move(0.6, 0.1)
        #expect(trail.node.geometry != nil)
        #expect(trail.node.geometry?.elements.first?.primitiveCount == 6)
        #expect(trail.node.geometry?.elementCount == 1)
        move(50, 0.2)
        #expect(trail.node.geometry == nil)
        move(51, 0.3)
        #expect(trail.node.geometry != nil)
        move(51, 4, false)
        #expect(trail.node.geometry == nil)
    }

    @Test func aRiderIsFewNodesAndStillChangesKit() {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        var nodes = 0
        r.root.enumerateHierarchy { _, _ in nodes += 1 }
        #expect(nodes < 25)
        r.setLook(.init(jersey: .blue))
        var blue = false
        r.root.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] where (m.diffuse.contents as? UIColor) == .blue { blue = true }
        }
        #expect(blue)
        // The merged parts are really there: the frame, body and head, both wheels and the crank have triangles.
        var triangles = 0
        r.root.enumerateHierarchy { n, _ in
            for e in n.geometry?.elements ?? [] where e.primitiveType == .triangles { triangles += e.primitiveCount }
        }
        #expect(triangles > 5000)
    }

    /// The authored model: full detail close to, lighter in the pack, lightest up the road, and no flicker on a threshold.
    @Test func anAuthoredRiderStepsDownWithDistance() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        guard r.isAuthored else { return }   // the model isn't in this bundle: the code-built rider has one level
        func triangles() -> Int {
            var t = 0
            r.root.enumerateHierarchy { n, _ in
                guard !n.isHidden, n.name != nil else { return }
                for e in n.geometry?.elements ?? [] { t += e.primitiveCount }
            }
            return t
        }
        func draws() -> Int {
            var d = 0
            r.root.enumerateHierarchy { n, _ in if !n.isHidden { d += n.geometry?.elements.count ?? 0 } }
            return d
        }
        #expect(r.shownDetail == 0, "a rider never told its distance stays at full detail")
        let near = triangles()
        #expect(near > 11000 && near < 15000, "the remodelled rider (8881a66) is about 13,000 triangles in full")
        #expect(draws() <= 14, "body and bike in two draws, a draw per moving part, and the shadow")
        r.setCameraDistance(30)
        let far = triangles()
        #expect(r.shownDetail == 1 && far < 3200)
        r.setCameraDistance(100)
        #expect(r.shownDetail == 2 && triangles() < 900)
        // Slack either side of a threshold: coming back to 58 m stays distant, 50 m is the pack's model again.
        r.setCameraDistance(58)
        #expect(r.shownDetail == 2)
        r.setCameraDistance(50)
        #expect(r.shownDetail == 1)
        r.setCameraDistance(15.5)
        #expect(r.shownDetail == 1)
        r.setCameraDistance(12)
        #expect(r.shownDetail == 0 && triangles() == near)
        // Every level wears the same two materials, so a change of kit reaches whichever is showing.
        r.setCameraDistance(100)
        r.setLook(.init(jersey: .blue))
        var blue = false
        r.root.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] where (m.diffuse.contents as? UIColor) == .blue { blue = true }
        }
        #expect(blue)
    }

    @Test func distantPoseCatchesUpWithoutLosingPedalPhase() throws {
        let near = RiderNode(look: .init(jersey: .blue), label: nil)
        let far = RiderNode(look: .init(jersey: .red), label: nil)
        guard near.isAuthored else { return }
        far.setCameraDistance(95)
        let nearShoe = try #require(near.root.childNode(withName: "shoeR", recursively: true))
        let farShoe = try #require(far.root.childNode(withName: "shoeR", recursively: true))
        let initial = farShoe.simdPosition
        for frame in 1...123 {
            if frame == 123 { far.setCameraDistance(5) }
            for rider in [near, far] {
                rider.update(position: SIMD3(0, 0, -Float(frame)), forward: SIMD3(0, 0, -1),
                             speed: 11, cadence: 93, dt: 1.0 / 60)
            }
            #expect(far.root.simdPosition.z == -Float(frame))
            if frame == 1 { #expect(farShoe.simdPosition == initial) }
            if frame.isMultiple(of: 2) || frame == 123 {
                #expect(simd_distance(nearShoe.simdWorldPosition, farShoe.simdWorldPosition) < 0.0001)
            }
        }
        let fixed = nearShoe.simdPosition
        for _ in 0..<60 {
            near.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 8, cadence: 0, dt: 1.0 / 60)
        }
        #expect(nearShoe.simdPosition == fixed)
    }

    @Test(arguments: [30, 60, 120]) func theBikeBanksAtSpeedAndStraightens(_ fps: Int) {
        let rider = RiderNode(look: .init(jersey: .red), label: nil)
        let dt = 1.0 / Double(fps)
        for direction: Float in [1, -1] {
            for frame in 0...fps * 2 {
                let angle = Float(frame) * Float(dt) * 0.25 * direction
                let forward = SIMD3<Float>(-sin(angle), 0, -cos(angle))
                rider.update(position: .zero, forward: forward, speed: 10, cadence: 0, dt: dt)
            }
            #expect(abs(rider.cornerLean - direction * atan(2.5 / 9.81)) < 0.003)
            rider.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 0, cadence: 0, dt: dt)
            #expect(rider.cornerLean == 0)
        }
    }

    /// Stopped, the rider leans left and puts the left foot on the road; pedalling again it goes back on its pedal.
    @Test func aStoppedRiderPutsAFootDown() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        guard r.isAuthored, let shoe = r.root.childNode(withName: "shoeL", recursively: true),
              let helmet = r.root.childNode(withName: "helmet", recursively: true) else { return }
        for _ in 0..<60 { r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 8, cadence: 90, dt: 1.0 / 60) }
        #expect(shoe.simdWorldPosition.y > 0.08, "on its pedal, clear of the road")
        for _ in 0..<120 { r.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 0, cadence: 0, dt: 1.0 / 60, footDown: true) }
        let p = shoe.simdWorldPosition
        #expect(abs(p.y - 0.036) < 0.01, "the ball of the foot just above the tarmac: \(p)")
        #expect(p.x < -0.2, "out to the rider's left, under the hip of the leaning bike: \(p)")
        #expect(helmet.isHidden)
        r.setSpaceHelmet(true)
        #expect(!helmet.isHidden)
    }
}

/// The rider's hand-made merge sizes SceneKit's built-in shapes as they're drawn (their meshes are unit templates).
@MainActor struct RiderMergeTests {
    @Test func mergedShapesKeepTheirSize() {
        let shapes: [SCNGeometry] = [SCNTorus(ringRadius: 0.32, pipeRadius: 0.02), SCNBox(width: 1, height: 2, length: 3, chamferRadius: 0),
                                     SCNCylinder(radius: 0.05, height: 2), SCNTube(innerRadius: 0.25, outerRadius: 0.3, height: 0.02),
                                     SCNSphere(radius: 0.013), SCNCone(topRadius: 0.049, bottomRadius: 0.06, height: 0.2),
                                     SCNCapsule(capRadius: 0.05, height: 0.6)]
        for g in shapes {
            g.firstMaterial = SCNMaterial()
            let holder = SCNNode()
            let n = SCNNode(geometry: g)
            holder.addChildNode(n)
            let (a0, a1) = n.boundingBox
            let (b0, b1) = RiderNode.flattened(holder).boundingBox
            let err = max(abs(a0.x - b0.x), abs(a0.y - b0.y), abs(a0.z - b0.z), abs(a1.x - b1.x), abs(a1.y - b1.y), abs(a1.z - b1.z))
            #expect(err < 0.004, "\(type(of: g)): \(a0) \(a1) vs \(b0) \(b1)")
        }
    }
}

/// The sun's shadows (Detailed and Ultra): the world's own materials, lit in their shaders (`.constant` to SceneKit),
/// throw them and take them, and a rider's ground shadow gives way to the sun's own where that's drawn.
@MainActor struct SunShadowTests {
    /// A tower drawn the world's way throws its shadow on ground drawn the world's way. SceneKit fits the sun's shadow
    /// map round only what its lights light, so without the lights' `reach` round the camera nothing here (nor any
    /// building or tree in a ride) would throw one. In full (Detailed, Ultra) and in the light version (Moderate, and
    /// Automatic saving frames).
    @Test(arguments: [GraphicsProfile.Shadows.far, .full, .light]) func theWorldThrowsTheSunsShadow(_ shadows: GraphicsProfile.Shadows) throws {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let lights = RiderLights(a, cycling: false, shadows: shadows)
        let reach = try #require(lights.reach)
        #expect(!reach.castsShadow && reach.geometry?.firstMaterial?.colorBufferWriteMask == [], "it draws nothing and throws nothing")
        func constant(_ white: CGFloat) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = UIColor(white: white, alpha: 1)
            return m
        }
        let scene = SCNScene()
        let ground = SCNNode(geometry: SCNPlane(width: 200, height: 200))
        ground.geometry?.materials = [constant(0.8)]
        ground.eulerAngles.x = -.pi / 2
        ground.castsShadow = false
        let tower = SCNNode(geometry: SCNBox(width: 1, height: 6, length: 1, chamferRadius: 0))
        tower.geometry?.materials = [constant(0.3)]
        tower.simdPosition = SIMD3(0, 3, 0)
        for n in [ground, tower, lights.sun] { scene.rootNode.addChildNode(n) }
        // Looking straight down from 25 m, turned so that the shadow runs to the right of the picture's middle.
        let away = simd_normalize(SIMD3(-a.sunDir.x, 0, -a.sunDir.z))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.3
        camera.camera?.zFar = 6000
        camera.simdPosition = SIMD3(0, 25, 0)
        camera.simdLook(at: .zero, up: SIMD3(away.z, 0, -away.x), localFront: SIMD3(0, 0, -1))
        camera.addChildNode(reach)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let size = 256
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .none).cgImage)
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let c = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        #expect(drawn)
        // The middle of the shadow, half the tower's height times the sun's run over its rise from its foot, in pixels
        // (60° of view top to bottom: the ground 25 m below spans 2 × 25 × tan 30° across), and as far on the sunny side.
        let middle = 3 * simd_length(SIMD2(a.sunDir.x, a.sunDir.z)) / a.sunDir.y
        let offset = Int(middle / (25 * tan(Float.pi / 6)) * Float(size / 2))
        func grey(_ x: Int) -> Int { Int(pixels[(size / 2 * size + x) * 4 + 1]) }
        let shaded = grey(size / 2 + offset), sunny = grey(size / 2 - offset)
        #expect(offset > 12, "clear of the tower itself")
        #expect(Double(shaded) < Double(sunny) * 0.85, "in its shadow \(shaded), in the sun \(sunny)")
    }

    /// How much of the sun's shadow a sky has: all of it under a high clear sun, none at night.
    @Test func theSunsShadowFollowsTheSky() {
        #expect(RiderLights.sunShadow(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)) == 1)
        #expect(RiderLights.sunShadow(Atmosphere.make(.night, .clear, azimuth: 0, snowy: false)) == 0)
        let wet = RiderLights.sunShadow(Atmosphere.make(.day, .rain, azimuth: 0, snowy: false))
        #expect(wet < 0.35)
    }

    /// A golden evening's long shadows: through sunset, while the sun is up, they take a good part of the light; they come
    /// and go smoothly, and by moonlight there are none. Faces turned from the sun are given back no more than they take.
    @Test func aLowSunThrowsLongShadows() {
        let c = DayCycle(time: .day, weather: .clear, azimuth: 0.4, snowy: false, mars: false, shared: false,
                         bakedSun: Atmosphere.make(.day, .clear, azimuth: 0.4, snowy: false).sunDir)
        for m in stride(from: 45.0, through: 54, by: 0.5) { #expect(RiderLights.sunShadow(c.atmosphere(at: m)) > 0.35, "at \(m)") }
        for m in stride(from: 62.0, through: 73, by: 0.5) { #expect(RiderLights.sunShadow(c.atmosphere(at: m)) < 0.02, "at \(m)") }
        var last = RiderLights.sunShadow(c.atmosphere(at: 0))
        // (What a high clear sun's shadow takes, as a share of what's left.)
        let whole = 1 / (1 - RiderLights.shadowStrength) - 1
        for i in 1...3000 {
            let a = c.atmosphere(at: Double(i) * 0.025), k = RiderLights.sunShadow(a)
            #expect(abs(k - last) < 0.03, "jumps at \(Double(i) * 0.025)")
            #expect((1 + whole * RiderLights.shadeBack(a)) * (1 - RiderLights.shadowStrength * k) < 1.001)
            last = k
        }
    }

    /// A low sun's shadows are five to ten lengths long, along the line from the sun you see; a high one's are its own.
    @Test func aLowSunsShadowsLieAlongTheRoad() {
        for mars in [false, true] {
            let a = Atmosphere.make(.sunset, .clear, azimuth: 0.7, snowy: false, mars: mars), d = a.lightDir
            #expect(abs(simd_length(d) - 1) < 1e-4 && abs(d.x * a.sunDir.z - d.z * a.sunDir.x) < 1e-4)
            let lengths = simd_length(SIMD2(d.x, d.z)) / d.y
            #expect(lengths > 5 && lengths < 10, "\(lengths)")
        }
        #expect(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).lightDir == Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).sunDir)
        // It rises and sets with the sun, never the other way.
        var a = Atmosphere.make(.sunset, .clear, azimuth: 0, snowy: false), last: Float = -1
        for e in stride(from: Float(-0.2), through: 0.6, by: 0.005) {
            a.sunDir = Atmosphere.direction(azimuth: 0, elevation: e)
            #expect(a.lightDir.y > last)
            last = a.lightDir.y
        }
    }

    /// Close to the camera a rider's shadow is the sun's own, from the same sun as the buildings' and trees' beside it:
    /// its ground shadow fades by as much, and is back beyond the sun's shadows' reach.
    @Test func shadowAndTyresFollowSteepGrades() throws {
        let rider = RiderNode(look: .init(jersey: .red), label: nil)
        rider.addTyreContact()
        rider.setSun(simd_normalize(SIMD3<Float>(0.3, 0.4, -0.7)), night: 0)
        let forward = simd_normalize(SIMD3<Float>(0, 0.25, -1))
        rider.update(position: .zero, forward: forward, speed: 5, cadence: 80, dt: 1.0 / 60.0)
        let planes = rider.root.childNodes.filter { $0.geometry is SCNPlane && $0.renderingOrder < 0 }
        #expect(planes.count == 2)
        for node in planes {
            // (The shadow's is leaned over, so its way up is square to its two edges, not a turn's.)
            let m = node.simdWorldTransform
            let normal = simd_normalize(simd_cross(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z), SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z)))
            #expect(abs(simd_dot(forward, normal)) < 0.001)
        }
    }

    /// It starts under the wheels and falls away from the sun, whichever way the rider faces.
    @Test func aRidersGroundShadowFallsAwayFromTheSun() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        let plane = try #require(r.root.childNodes.first { $0.geometry is SCNPlane && $0.renderingOrder == -1 })
        let sun = simd_normalize(SIMD3<Float>(0.5, 0.6, 0))
        r.setSun(sun, night: 0)
        for a in stride(from: Float(0), to: 2 * .pi, by: 0.3) {
            let at = SIMD3<Float>(20, 3, -7)
            r.update(position: at, forward: SIMD3(cos(a), 0, sin(a)), speed: 5, cadence: 80, dt: 1.0 / 60)
            func place(_ u: Float, _ up: Float) -> SIMD3<Float> { let p = plane.simdWorldTransform * SIMD4(u, up - 0.8, 0, 1); return SIMD3(p.x, p.y, p.z) - at }
            #expect(simd_length(SIMD2(place(0, 0).x, place(0, 0).z)) < 0.01, "its foot is under the bike")
            #expect(place(0, 1.5).x < -0.6, "the sun's in the east: it falls to the west")
            #expect(abs(place(0, 1.5).y - 0.035) < 0.01, "flat on the road")
        }
    }

    /// Another rider keeps some dark under the wheels where the sun's shadow stands in for the drawn one, and has no second
    /// picture to draw where it doesn't (Smooth, night, far up the road).
    @Test func aPassingRidersTyresTouchTheRoad() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil), sun = simd_normalize(SIMD3<Float>(0.9, 0.2, -0.4))
        r.setSun(sun, night: 0)
        r.addTyreContact(always: false)
        let under = try #require(r.root.childNodes.first { $0.geometry is SCNPlane && $0.renderingOrder == -2 })
        #expect(under.isHidden, "no sun's shadows")
        r.setSun(sun, night: 0, sunShadow: 1)
        r.setCameraDistance(8)
        #expect(!under.isHidden && under.opacity > 0.9)
        r.setCameraDistance(RiderLights.shadowDistance + 5)
        #expect(under.isHidden)
    }

    @Test func aRidersGroundShadowGivesWayToTheSuns() throws {
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        let blob = try #require(r.root.childNodes.first { $0.geometry is SCNPlane && $0.renderingOrder == -1 })
        let sun = simd_normalize(SIMD3<Float>(0.5, 0.75, -0.4))
        r.setSun(sun, night: 0)
        let alone = blob.opacity
        #expect(alone > 0.5, "without the sun's shadows, the ground shadow is the rider's")
        r.setSun(sun, night: 0, sunShadow: 1)
        #expect(blob.opacity < 0.01)
        r.setCameraDistance(RiderLights.shadowDistance + 5)
        #expect(abs(blob.opacity - alone) < 0.01, "beyond the sun's shadows")
        r.setCameraDistance(20)
        #expect(blob.opacity < 0.01)
    }

    /// Under a low sun a rider throws one shadow: the drawn one, long and dark, and nothing in the sun's own shadow map;
    /// where the sun's shadows aren't drawn (Smooth) it's the drawn one alone, and a high sun gives them back.
    @Test func aRidersEveningShadowIsOne() throws {
        func casters(_ r: RiderNode) -> Int {
            var n = 0
            r.root.enumerateHierarchy { node, _ in if node.castsShadow, node.geometry != nil, !(node.geometry is SCNPlane) { n += 1 } }
            return n
        }
        let r = RiderNode(look: .init(jersey: .red), label: nil), evening = Atmosphere.make(.sunset, .clear, azimuth: 0.7, snowy: false).lightDir
        let blob = try #require(r.root.childNodes.first { $0.geometry is SCNPlane && $0.renderingOrder == -1 })
        let all = casters(r)
        #expect(all > 0)
        r.setSun(evening, night: 0.5)
        #expect(casters(r) == all && blob.opacity < 0.6, "no sun's shadows")
        r.setSun(evening, night: 0.5, sunShadow: 0.6)
        #expect(casters(r) == 0 && blob.opacity > 0.8)
        r.setSun(simd_normalize(SIMD3<Float>(0.5, 0.75, -0.4)), night: 0, sunShadow: 1)
        #expect(casters(r) == all && blob.opacity < 0.01)
    }
}

/// A ride closed while its world is still being built stops building it, and lets it go.
@MainActor struct RideSceneTeardownTests {
    @Test func closingARideWhileItLoadsStopsBuildingTheWorld() async throws {
        var r = CourseRequest(mapID: "lakeside")
        r.solo = SoloPlan()
        let c = CourseGenerator.make(r, ftp: 250, mass: 84)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let status = SceneStatus()
        weak var gone: RideScene?
        do {
            let scene = RideScene(feed: StreetFeed(world: w, s: 0, settings: AppSettings(), kit: Kit()), world: w, status: status)
            gone = scene
            scene.stop()
        }
        for _ in 0..<600 where gone != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(gone == nil, "the world is let go")
        #expect(!status.ready, "and was never finished: building stopped when the ride closed")
    }
}

/// The full-screen map shows the same drawn map as the card: it shares the card's copy on the GPU, not a second.
@MainActor struct FullMapTextureTests {
    @Test func theFullMapReusesTheCardsDrawnMap() throws {
        var r = CourseRequest(mapID: "london")
        r.solo = SoloPlan()
        let c = CourseGenerator.make(r, ftp: 250, mass: 84)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let card = MapData.build(w, full: false)
        let shared = try #require(card.fabricTexture, "a city's card draws its map on the GPU")
        let full = MapData.build(w, full: true, card: card)
        #expect(full.fabricTexture?.texture === shared.texture)
    }
}

/// The worlds kept between screens: on a 4 GB device a ride keeps only its own, and a build nobody waits for is let go.
struct WorldCacheTests {
    @Test func aRideOnASmallDeviceKeepsOnlyItsOwnWorld() {
        let worlds = ["lakeside": 1, "london": 2, "harbour": 3]
        #expect(AppModel.worldsDuringRide(worlds, rideKey: "london", tight: true) == ["london": 2])
        #expect(AppModel.worldsDuringRide(worlds, rideKey: "london", tight: false) == worlds, "with room to spare, all stay")
        #expect(AppModel.worldsDuringRide(worlds, rideKey: nil, tight: true) == worlds, "no ride, nothing goes")
        // A world built for another screen while riding isn't kept on a small device; the ride's own is.
        #expect(!AppModel.keepsWorld("lakeside", rideKey: "london", tight: true, cancelled: false))
        #expect(AppModel.keepsWorld("london", rideKey: "london", tight: true, cancelled: false))
        #expect(AppModel.keepsWorld("lakeside", rideKey: "london", tight: false, cancelled: false))
        #expect(AppModel.keepsWorld("lakeside", rideKey: nil, tight: true, cancelled: false))
        // Nobody waiting any more: not kept, wherever.
        #expect(!AppModel.keepsWorld("london", rideKey: nil, tight: false, cancelled: true))
    }
}

/// What stands over the road (`RouteDressing.overheads`): a race's FINISH, RACE START and flamme rouge only in a race
/// with a finish; a free ride's neutral arch with the route's name on the line instead (never a FINISH); and never two
/// arches or gantries within `overheadGap` of each other.
struct RaceArchTests {
    typealias Overhead = RouteDressing.Overhead
    typealias Race = RouteDressing.Race
    static let gap = RouteDressing.overheadGap

    /// How far apart two places on a road are (round the line, on a lap).
    static func apart(_ a: Double, _ b: Double, _ len: Double, wraps: Bool = true) -> Double {
        let g = abs(a - b)
        return wraps ? min(g, len - g) : g
    }

    static func expectSpaced(_ list: [Overhead], _ len: Double, wraps: Bool = true, _ what: String) {
        for i in list.indices {
            for j in list.indices where j > i {
                #expect(apart(list[i].s, list[j].s, len, wraps: wraps) >= gap,
                        "\(what): \(list[i].kind) at \(Int(list[i].s)) m and \(list[j].kind) at \(Int(list[j].s)) m")
            }
        }
    }

    /// A race's own arches, which a free ride never has.
    static func racing(_ k: Overhead.Kind) -> Bool { [.finish, .flammeRouge, .raceStart, .rollOut].contains(k) }

    static func solo(_ map: String, _ mode: SoloMode, laps: Int = 2) -> Course {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: map)
        var plan = SoloPlan()
        plan.mode = mode
        plan.raceLaps = laps
        req.solo = plan
        return CourseGenerator.make(req, ftp: 250, mass: 80)
    }

    /// The titles of the arches and signs built in the main road's chunks at the line (its first and its last).
    static func lineTitles(_ w: WorldModel, race: Race?) throws -> [String] {
        let len = w.route.main.length
        var out: [String] = []
        for job in RouteDressing.jobs(w) where job.road == 0 && (job.a == 0 || job.b >= len - 1) {
            let chunk = RouteDressing.buildChunk(w, job, units: .metric, race: race)
            // An arch whose words are its model's own (the finish's): what that model says.
            for far in chunk.furnitureFar where far.copy.arch && far.copy.without == nil && !far.faces.isEmpty { out.append(try FurnitureTests.reads(far.copy)) }
            for b in chunk.banners {
                switch b.art {
                case let .neon(t, _, _, _), let .flat(t, _, _, _), let .words(t, _, _, _, _): out.append(t)
                default: break
                }
            }
        }
        return out
    }

    /// Richmond Park's lap (no two gantries all but touching on the line, no FINISH unless racing). Just riding: one
    /// neutral arch on the line with the park's name, and nowhere a race's arch. Racing: the FINISH alone on the line
    /// (no ROLL OUT 4 m behind it), the RACE START after the roll-out, the flamme rouge a kilometre before the line.
    @Test func richmondFreeRideAndRace() throws {
        let free = WorldModel(course: Self.solo("richmond", .justRide), choice: SceneryChoice())
        #expect(Race.solo(free.course) == nil, "just riding has no finish")
        let road = try #require(RouteDressing.roads(free).first)
        let len = road.line.length
        let open = RouteDressing.overheads(free, road, race: nil)
        print("[arches] richmond ride: " + open.map { "\($0.kind)@\(Int($0.s))" }.joined(separator: ", "))
        #expect(open.filter { $0.kind == .line }.map(\.s) == [RouteDressing.lineArchAt])
        #expect(!open.contains { Self.racing($0.kind) })
        Self.expectSpaced(open, len, "richmond ride")
        let openTitles = try Self.lineTitles(free, race: nil)
        #expect(openTitles.contains("RICHMOND PARK"))
        #expect(!openTitles.contains("FINISH") && !openTitles.contains("ROLL OUT"), "\(openTitles)")

        let raced = WorldModel(course: Self.solo("richmond", .race), choice: SceneryChoice())
        let race = try #require(Race.solo(raced.course))
        let rroad = try #require(RouteDressing.roads(raced).first)
        let arches = RouteDressing.overheads(raced, rroad, race: race)
        print("[arches] richmond race: " + arches.map { "\($0.kind)@\(Int($0.s))" }.joined(separator: ", "))
        #expect(arches.filter { Self.apart($0.s, 0, len) < Self.gap }.map(\.kind) == [.finish], "one gantry on the line: the finish")
        #expect(arches.contains { $0.kind == .raceStart && abs($0.s - race.start) < 1 })
        #expect(arches.contains { $0.kind == .flammeRouge && abs($0.s - (len - 1000)) < 1 })
        #expect(!arches.contains { $0.kind == .line || $0.kind == .rollOut })
        Self.expectSpaced(arches, len, "richmond race")
        let raceTitles = try Self.lineTitles(raced, race: race)
        #expect(raceTitles.contains("FINISH"))
        #expect(!raceTitles.contains("ROLL OUT") && !raceTitles.contains("RICHMOND PARK"), "\(raceTitles)")
        // Street life keeps clear of both (the zones are the world's, whoever rides it).
        let spans = RaceZones.of(raced).spans(road: -1)
        for o in arches { #expect(spans.contains { $0.s0 <= o.s && $0.s1 >= o.s }, "\(o.kind) at \(Int(o.s)) m has no zone") }
    }

    /// A course that is its own road (a warm-up, the race, a cool-down; not a lap): racing, the ROLL OUT on the line, the
    /// RACE START at the end of the warm-up, the flamme rouge and the FINISH at the start of the cool-down; free, only the
    /// line's neutral arch.
    @Test func pointToPointWithAWarmUp() {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 7), ftp: 250, mass: 80)
        #expect(c.raceStart > 100 && c.raceFinish < c.totalLength - 100)
        let len = c.totalLength
        let race = Race.own(c)
        let arches = RouteDressing.overheads(c, length: len, wraps: false, main: true, forks: c.forks, race: race)
        print("[arches] point to point race: " + arches.map { "\($0.kind)@\(Int($0.s))" }.joined(separator: ", "))
        #expect(arches.first.map { $0.kind == .rollOut && $0.s == RouteDressing.lineArchAt } == true)
        #expect(arches.contains { $0.kind == .raceStart && abs($0.s - c.raceStart) < 1 })
        #expect(arches.contains { $0.kind == .finish && abs($0.s - c.raceFinish) < 1 })
        #expect(arches.contains { $0.kind == .flammeRouge && abs($0.s - (c.raceFinish - 1000)) < 1 })
        Self.expectSpaced(arches, len, wraps: false, "point to point race")
        let open = RouteDressing.overheads(c, length: len, wraps: false, main: true, forks: c.forks, race: nil)
        #expect(open.filter { $0.kind == .line }.map(\.s) == [RouteDressing.lineArchAt])
        #expect(!open.contains { Self.racing($0.kind) })
        Self.expectSpaced(open, len, wraps: false, "point to point ride")
        // A finish at the very end of a road that stops there is still on it.
        let toTheEnd = RouteDressing.overheads(c, length: len, wraps: false, main: true, forks: [], race: Race(start: 0, finish: len))
        #expect(toTheEnd.contains { $0.kind == .finish && $0.s < len && $0.s > len - 1 })
    }

    /// Every map's lap as it's ridden with others (a free ride, a race of three laps, a hill climb to its first timed
    /// climb's top) and as a solo race: no two within the gap; a free ride never has a race's arch and has its neutral
    /// one on the line (or a sprint's or a summit's there); a race has its FINISH alone on the line, or at a hill
    /// climb's summit in the summit arch's place.
    @Test func everyMapsLap() {
        for design in MapLibrary.all {
            let lap = MapLap.of(design)
            let c = lap.course, len = lap.length
            func plan(_ course: Course, _ race: Race?) -> [Overhead] {
                RouteDressing.overheads(course, length: len, wraps: true, main: true, forks: lap.forks, race: race)
            }
            let open = plan(c, nil)
            #expect(!open.contains { Self.racing($0.kind) }, "\(design.id): a free ride has a race's arch")
            #expect(open.contains { Self.apart($0.s, 0, len) < Self.gap && !$0.isGantry }, "\(design.id): nothing on a free ride's line")
            Self.expectSpaced(open, len, "\(design.id) ride")

            let laps = plan(c, Race(start: 0, finish: len * 3))
            #expect(laps.filter { Self.apart($0.s, 0, len) < Self.gap }.map(\.kind) == [.finish], "\(design.id): the line in a race")
            #expect(!laps.contains { $0.kind == .line || $0.kind == .rollOut })
            Self.expectSpaced(laps, len, "\(design.id) race")

            if let kom = c.raceSegments.first(where: { $0.kind == .kom }) {
                let climb = plan(c, Race(start: 0, finish: kom.end))
                let top = kom.end.truncatingRemainder(dividingBy: len)
                #expect(climb.filter { Self.apart($0.s, top, len) < Self.gap }.map(\.kind) == [.finish], "\(design.id): a hill climb's top")
                Self.expectSpaced(climb, len, "\(design.id) hill climb")
            }

            let solo = Self.solo(design.id, .race)
            let soloRace = plan(solo, Race.solo(solo))
            #expect(soloRace.filter { Self.apart($0.s, 0, len) < Self.gap }.map(\.kind) == [.finish], "\(design.id): the line in a solo race")
            Self.expectSpaced(soloRace, len, "\(design.id) solo race")
            // The power-up rings stand clear of them too (`RideEngine.makeGates`: a solo race's, and the lap's as riding
            // with others draws them).
            for (course, arches) in [(solo, soloRace), (c, plan(c, Race.solo(c)))] {
                for g in RideEngine.makeGates(course) {
                    let x = g.truncatingRemainder(dividingBy: len)
                    #expect(!arches.contains { Self.apart($0.s, x, len) < Self.gap }, "\(design.id): a power-up ring at \(Int(x)) m among the arches")
                }
            }
            print("[arches] \(design.id) ride: " + open.map { "\($0.kind)@\(Int($0.s))" }.joined(separator: ", "))
            print("[arches] \(design.id) solo race: " + soloRace.map { "\($0.kind)@\(Int($0.s))" }.joined(separator: ", "))
        }
    }

    /// Who gets a race's arches: a solo race and a course from before the modes; not just riding or a workout. With
    /// others, every way a lap can be ridden is kept clear (free, raced, a hill climb).
    @Test func whichRidesRace() {
        #expect(Race.solo(Self.solo("richmond", .race)) != nil)
        #expect(Race.solo(Self.solo("richmond", .justRide)) == nil)
        #expect(Race.solo(Self.solo("richmond", .workout)) == nil)
        #expect(Race.solo(CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 7), ftp: 250, mass: 80)) != nil)
        guard let design = MapLibrary.find("richmond") else { Issue.record("no Richmond"); return }
        let lap = MapLap.of(design)
        let possible = Race.possible(lap.course)
        #expect(possible.contains { $0 == nil })
        #expect(possible.contains { $0.map { $0.finish.truncatingRemainder(dividingBy: lap.length) < 1 && $0.finish - $0.start > Race.flammeFrom } ?? false })
        #expect(Race.possible(Self.solo("richmond", .justRide)).compactMap { $0 }.isEmpty)
        // With no one riding (the map table, Street View): a lap as a free ride, a solo course as its ride would be.
        #expect(Race.preview(lap.course) == nil)
        #expect(Race.preview(Self.solo("richmond", .race)) != nil)
        #expect(Race.preview(Self.solo("richmond", .justRide)) == nil)
    }
}
