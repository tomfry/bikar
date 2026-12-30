import Foundation
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What the world's builders spend: each climb dressed once however many laps come round to it, a map's placed trees in
/// their lighter versions away from the road, a budget for all a map places, and the ground not built again because the
/// camera swung round.
@MainActor @Suite(.serialized) struct WorldBudgetTests {
    // MARK: Climbs

    private static func justRide(_ map: String, minutes: Int) -> WorldModel {
        var req = CourseRequest(type: .hilly, durationMin: minutes, seed: 7, mapID: map)
        var plan = SoloPlan()
        plan.mode = .justRide
        plan.rideMinutes = minutes
        req.solo = plan
        return WorldModel(course: CourseGenerator.make(req, ftp: 250, mass: 80), choice: SceneryChoice())
    }

    /// Everything of the race's (its crowds, barriers, boards and banners) along a world's main road.
    private static func furniture(_ w: WorldModel) -> [String: Int] {
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<[String: Int]>([:])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            box.withLock { all in for f in ch.footprints ?? [] where f.system == .race { all[f.kind, default: 0] += 1 } }
        }
        return box.withLock { $0 }
    }

    /// Harbour's climb has one crowd, one set of barriers and boards and one banner, whether a ride comes round to it twice
    /// or a dozen times. (Built once a lap, they'd stand in each other, seven boards deep.)
    @Test func aClimbIsDressedOnceHoweverManyLaps() throws {
        var first: [String: Int]?
        for minutes in [10, 45, 75] {
            let w = Self.justRide("harbour", minutes: minutes)
            let road = RouteDressing.roads(w)[0]
            let laps = w.course.totalLength / road.line.length
            let all = w.course.features.filter { $0.kind == .climb }
            let places = RouteDressing.climbs(w, road)
            #expect(laps > 1.5 && all.count > places.count, "\(minutes) min: \(laps) laps, \(all.count) climbs in \(places.count) places")
            let built = Self.furniture(w)
            print("[climbs] harbour \(String(format: "%.1f", laps)) laps: \(all.count) climbs, \(places.count) places; \(built.sorted { $0.key < $1.key })")
            let spans = RaceZones.of(w).spans(road: road.id)
            #expect(Set(spans.map { [$0.s0, $0.s1, Double($0.reach), Double($0.side)] }).count == spans.count, "a span kept clear twice")
            #expect((built["spectator"] ?? 0) > 50 && (built["barrier"] ?? 0) > 0 && (built["board"] ?? 0) > 0)
            // (An arch more or less, a sprint's start, is the course's own, and a spectator or two step aside for it.)
            if let first {
                for kind in ["barrier", "board", "banner", "post"] { #expect(built[kind] == first[kind], "\(minutes) min: \(kind)") }
                #expect(abs((built["spectator"] ?? 0) - (first["spectator"] ?? 0)) < 25, "\(minutes) min")
            } else {
                first = built
            }
        }
    }

    /// Two laps' climbs are one place by how much road they share: a last lap's cut short by the end, a first's without its
    /// foot, one over the line; and two climbs one after the other stay two.
    @Test func climbsAreMatchedByTheRoadTheyShare() {
        func climb(_ a: Double, _ b: Double) -> CourseFeature {
            CourseFeature(id: 0, kind: .climb, start: a, end: b, avgGrade: 5, estDuration: 60, name: nil, rep: nil, repCount: nil)
        }
        func places(_ list: [CourseFeature]) -> [[Double]] { RouteDressing.onceRound(list, lap: 1000).map { [$0.start, $0.end] } }
        #expect(places([climb(100, 400), climb(1100, 1400), climb(2100, 2400)]) == [[100, 400]])
        #expect(places([climb(100, 400), climb(1100, 1350)]) == [[100, 400]])
        #expect(places([climb(140, 400), climb(1100, 1400), climb(2100, 2400)]) == [[1100, 1400]])
        #expect(places([climb(800, 1100), climb(1800, 2100), climb(2800, 3050)]) == [[800, 1100]])
        #expect(places([climb(100, 400), climb(400, 700), climb(1100, 1400), climb(1400, 1700)]) == [[100, 400], [400, 700]])
    }

    /// The desert's telegraph poles stand every 55 m, where their wires hang to. (Every 110, each wire would end in the
    /// air half way.)
    @Test func theDesertsWiresMeetTheNextPole() throws {
        let w = Self.justRide("highway", minutes: 20)
        let roads = RouteDressing.roads(w), road = roads[0]
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<[SIMD2<Float>]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            let at = (ch.footprints ?? []).filter { $0.kind == "pole" && $0.system == .street }.map(\.centre)
            box.withLock { $0 += at }
        }
        let poles = box.withLock { $0 }
        let zones = RaceZones.of(w)
        func stands(_ s: Double) -> Bool {
            let q = RouteDressing.off(road.frame(s), -1, RouteDressing.poleOffset(zones, road.id, s))
            return poles.contains { simd_distance($0, SIMD2(q.x, q.z)) < 0.5 }
        }
        func desert(_ s: Double) -> Bool { w.dominant(w.biomeWeights(line: road.id, s: (s / 2).rounded(.down) * 2)) == .desert }
        var odd = 0, even = 0, spots = 0
        for k in 0..<Int(road.line.length / 55) where desert(Double(k) * 55) {
            spots += 1
            if stands(Double(k) * 55) { if k % 2 == 0 { even += 1 } else { odd += 1 } }
        }
        print("[poles] highway: \(spots) spots in the desert, \(even) even and \(odd) odd ones with a pole")
        #expect(spots > 20)
        #expect(odd > 0 && Double(odd) > Double(even) * 0.7, "\(odd) odd poles to \(even) even")
    }

    // MARK: Placements

    /// A map of its own from the template, with `props`, added as a rider adds one; its world.
    private func added(_ id: String, props: String, models: [String: String] = [:], _ body: (WorldModel) throws -> Void) throws {
        var files = try MapTemplate.make(id: id).files
        files["props.json"] = Data(props.utf8)
        for (name, obj) in models { files["models/\(name).obj"] = Data(obj.utf8) }
        let wad = MapWad(files: files)
        let report = MapValidation.check(wad: wad)
        #expect(report.errors.isEmpty, "\(report.errors)")
        let design = try #require(report.wadDesigns.first)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Maps").appendingPathComponent(wad.contentID)
        try wad.writeFolder(dir)
        MapLibrary.addCustom(report.wadDesigns)
        defer {
            try? FileManager.default.removeItem(at: dir)
            MapLibrary.removeCustom(ids: report.wadDesigns.map(\.id))
            ModelLibrary.prefersHi = false
            ModelLibrary.release()
        }
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 20, seed: 3, mapID: design.id), ftp: 250, mass: 80)
        try body(WorldModel(course: c, choice: SceneryChoice()))
    }

    private static let woods = #"{ "props": [ { "model": "base:broadleaf-tree", "scatter": { "centre": [0, 0], "radius": 900, "count": 2500, "seed": 2 } } ] }"#

    /// Trees a map places: in full only by the road, a cell's lighter still from far off; and on Ultra in their most
    /// detailed version only within `hiWithin` of a road.
    @Test func placedTreesGoByTheRoad() throws {
        try added("woods-test", props: Self.woods) { w in
            let copies = MapPlacements.plan(w).copies
            #expect(copies.count > 1500)
            let tree = try #require(MapPlacements.Kind("base:broadleaf-tree"))
            #expect(tree.plant && tree.far != nil && tree.distant != nil)
            func expected(_ near: Int) -> Int {
                copies.reduce(0) { sum, c in
                    let d = MapPlacements.roadDistance(w, c.at)
                    return sum + (d < MapPlacements.hiWithin ? near : d < 70 ? tree.near.triangles : d < 240 ? tree.far!.triangles : tree.distant!.triangles)
                }
            }
            let plain = MapPlacements.build(w)
            #expect(plain.triangles == expected(tree.near.triangles), "\(plain.triangles)")
            #expect(plain.triangles < copies.count * tree.near.triangles)
            #expect(plain.farSwaying > 0 && plain.farSwaying < plain.triangles)
            #expect(plain.cells.contains { $0.animatedFar != nil } && plain.cells.allSatisfy { $0.far == nil }, "nothing built twice that's the same")
            ModelLibrary.prefersHi = true
            let hi = try #require(ModelLibrary.model("base:broadleaf-tree", exactly: .hi))
            let ultra = MapPlacements.build(w, budget: MapPlacements.Budget(.ultra))
            #expect(ultra.triangles == expected(hi.triangles), "\(ultra.triangles)")
            // No more of them than their share, nearest the road first.
            let few = MapPlacements.fit(copies, try #require(MapPlacements.plan(w).content), w,
                                        budget: .init(triangles: 6_000_000, detailed: 10 * (hi.triangles - tree.near.triangles)))
            let chosen = copies.indices.filter { few.draws[$0] == .detailed }
            #expect(chosen.count == 10)
            let furthest = chosen.map { MapPlacements.roadDistance(w, copies[$0].at) }.max() ?? 0
            #expect(copies.indices.filter { MapPlacements.roadDistance(w, copies[$0].at) < furthest }.count < 10)
        }
    }

    /// A map that places more than the graphics level has room for: far versions furthest from the road first, then the
    /// furthest left out, and never over the budget; the same map within it is drawn whole.
    @Test func placementsKeepToTheirBudget() throws {
        let props = #"{ "props": [ { "model": "base:tractor", "scatter": { "centre": [0, 0], "radius": 900, "count": 400, "seed": 2 } } ] }"#
        try added("budget-test", props: props) { w in
            let plan = MapPlacements.plan(w), copies = plan.copies, content = try #require(plan.content)
            let road = copies.map { MapPlacements.roadDistance(w, $0.at) }
            let kind = try #require(MapPlacements.Kind("base:tractor"))
            let far = try #require(kind.far).triangles, full = kind.near.triangles + far
            let whole = MapPlacements.fit(copies, content, w, budget: .init(triangles: copies.count * full, detailed: 0))
            #expect(whole.draws.allSatisfy { $0 == .full })
            // Room for a quarter of them in full.
            let lean = min(2 * far, full)
            let some = MapPlacements.Budget(triangles: copies.count * lean + copies.count / 4 * (full - lean), detailed: 0)
            let thinned = MapPlacements.fit(copies, content, w, budget: some).draws
            #expect(thinned.filter { $0 == .full }.count == copies.count / 4 && !thinned.contains { $0 == nil })
            let nearest = copies.indices.filter { thinned[$0] == .full }.map { road[$0] }.max() ?? 0
            #expect(copies.indices.filter { thinned[$0] == .lean }.allSatisfy { road[$0] >= nearest })
            // Room for a tenth of them in their far versions.
            let little = MapPlacements.Budget(triangles: copies.count / 10 * lean, detailed: 0)
            let left = MapPlacements.fit(copies, content, w, budget: little).draws
            #expect(left.filter { $0 == .lean }.count == copies.count / 10 && left.filter { $0 == nil }.count == copies.count - copies.count / 10)
            for b in [some, little] {
                let built = MapPlacements.build(w, budget: b)
                #expect(built.triangles > 0 && built.triangles + built.farTriangles + built.farSwaying <= b.triangles, "\(built.triangles) + \(built.farTriangles) of \(b.triangles)")
            }
        }
    }

    /// A square of a town whose middle is far from the road but whose houses stand beside it is drawn in full before the
    /// things between: it's ranked by its edge.
    @Test func aWideModelIsRankedByItsEdge() throws {
        func slab(_ half: Double, _ faces: Int) -> String {
            (0..<faces).map { "v \(-half) \($0) \(-half)\nv \(half) \($0) \(-half)\nv \(half) \($0) \(half)\n" }.joined()
                + (0..<faces).map { "f \(3 * $0 + 1) \(3 * $0 + 2) \(3 * $0 + 3)\n" }.joined()
        }
        let props = #"{ "props": [ { "model": "town", "at": [0, 150] }, { "model": "base:tractor", "scatter": { "centre": [0, 0], "radius": 900, "count": 300, "seed": 2 } } ] }"#
        try added("town-test", props: props, models: ["town": slab(230, 40), "town.far": slab(230, 2)]) { w in
            let plan = MapPlacements.plan(w), copies = plan.copies, content = try #require(plan.content)
            let town = try #require(copies.firstIndex { $0.thing == .model("town") })
            let road = MapPlacements.roadDistance(w, copies[town].at)
            #expect(road > 60 && road < 230, "\(road)")
            let kind = try #require(MapPlacements.Kind("base:tractor"))
            let far = try #require(kind.far).triangles, full = kind.near.triangles + far, lean = min(2 * far, full)
            // Room for the town in full, and ten tractors.
            let tight = MapPlacements.Budget(triangles: 42 + (copies.count - 1) * lean + 10 * (full - lean), detailed: 0)
            let draws = MapPlacements.fit(copies, content, w, budget: tight).draws
            #expect(draws[town] == .full && draws.contains(.lean))
        }
    }

    /// A cell's swaying copies are shown near within `farFrom` of its middle and far beyond, and don't flip at the line.
    @Test func swayingCellsSwitchByDistance() {
        let cell = MapPlacements.Swaying(centre: .zero, near: SCNNode(), far: SCNNode())
        cell.far.isHidden = true
        func near(at d: Float) -> Bool {
            MapPlacements.show([cell], from: SIMD2(d, 0))
            #expect(cell.near.isHidden != cell.far.isHidden)
            return !cell.near.isHidden
        }
        let line = MapPlacements.farFrom
        #expect(near(at: 100) && near(at: line + 20) && !near(at: line + 60) && !near(at: line + 20) && near(at: line - 1))
    }

    /// An added map's folder is found again without listing the folder of maps, until it's gone or a working copy is shown.
    @Test func anAddedMapsFolderIsRemembered() throws {
        let maps = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Maps")
        let id = "abcdef012345", dir = maps.appendingPathComponent(id + String(repeating: "0", count: 52))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(MapPlacements.installedFolder("loop@" + id)?.path == dir.path)
        #expect(MapPlacements.installedFolder("loop@" + id)?.path == dir.path)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("working-copy")
        MapFolders.shown.withLock { $0[id] = copy }
        #expect(MapPlacements.installedFolder("loop@" + id) == copy)
        MapFolders.shown.withLock { $0[id] = nil }
        #expect(MapPlacements.installedFolder("loop@" + id)?.path == dir.path)
        try FileManager.default.removeItem(at: dir)
        #expect(MapPlacements.installedFolder("loop@" + id) == nil)
        #expect(MapPlacements.installedFolder("lakeside") == nil)
    }

    // MARK: Meshes

    /// Thousands of copies into one mesh take time in step with their number: the arrays grow by doubling.
    @Test func aMeshOfManyCopiesGrowsInStep() {
        var one = MeshData()
        one.prism(.zero, r0: 0.2, r1: 0.1, height: 3, sides: 28, .one)
        func time(_ n: Int) -> Double {
            var m = MeshData()
            let t = Date()
            for _ in 0..<n { m.append(one, matrix_identity_float4x4) }
            #expect(m.positions.count == n * one.positions.count && m.indices.count == n * one.indices.count)
            return Date().timeIntervalSince(t)
        }
        _ = time(200)
        let small = time(2_000), big = time(16_000)
        print(String(format: "[mesh] 2,000 copies %.1f ms, 16,000 %.1f ms", small * 1000, big * 1000))
        #expect(big < small * 30, "eight times as many took \(big / small) times as long")
    }

    // MARK: The ground's tiles

    /// The far country past the rings (`TerrainHorizon`): asking which of its tiles have land is cheap enough for the frame
    /// that asks, and a rider going along with the camera swinging builds few of them again.
    @Test(arguments: ["geant", "summits"])
    func theHorizonIsCheapAndHoldsStill(_ map: String) {
        let w = ClashTests.world(map, race: false)
        let gfx = GraphicsProfile(.ultra)
        guard let road = RouteDressing.roads(w).first(where: { $0.id < 1000 && $0.fork == nil }), gfx.terrainHorizon > 0 else { return }
        func ahead(_ a: Float) -> SIMD3<Float> { SIMD3(sin(a), 0, -cos(a)) }
        var asks: [Double] = []
        for k in 0..<8 {
            let p = road.line.position(road.line.length * Double(k) / 8)
            var horizon = TerrainHorizon(world: w, graphics: gfx)
            let t = Date()
            _ = horizon.plan(camera: SIMD3(p.x, 0, p.y), forward: ahead(0), ranges: gfx.terrainRanges, was: [:])
            asks.append(Date().timeIntervalSince(t) * 1000)
        }
        var horizon = TerrainHorizon(world: w, graphics: gfx)
        var was: [TileKey: Int] = [:], built = 0, most = 0, all = 0, slowest = 0.0
        for k in 0..<120 {
            let p = road.line.position(200 + Double(k) * 8)
            let t = Date()
            let now = horizon.plan(camera: SIMD3(p.x, 0, p.y), forward: ahead(sin(Float(k) * 0.9) * 0.9), ranges: gfx.terrainRanges, was: was)
            if k > 0 {
                slowest = max(slowest, Date().timeIntervalSince(t) * 1000)
                let n = now.filter { was[$0.key] != $0.value }.count
                built += n
                most = max(most, n)
            }
            was = now
            all = max(all, now.count)
        }
        print(String(format: "[horizon] %@: first plan %.1f ms (slowest %.1f), then %.2f ms at most; %d tiles, %d built again over 950 m, %d at once",
                     map, asks.sorted()[4], asks.max() ?? 0, slowest, all, built, most))
        #expect(built < all * 3, "\(built) tiles built again, of \(all)")
    }

    /// Every spot within the last ring is under one tile and no more, whatever the last plan was; and a camera that turns
    /// round on a hairpin and back changes few tiles.
    @Test func theGroundsPlanHoldsStill() {
        let ranges = GraphicsProfile(.spectacular).terrainRanges
        func ahead(_ a: Float) -> SIMD3<Float> { SIMD3(sin(a), 0, -cos(a)) }
        func changes(held: Bool) -> Int {
            var was: [TileKey: Int] = [:], n = 0
            for k in 0..<60 {
                // Climbing slowly, the camera swinging 50 degrees either side.
                let p = SIMD3<Float>(Float(k) * 4, 0, Float(k) * 1.5)
                let now = TerrainStreamer.plan(camera: p, forward: ahead(sin(Float(k) * 0.9) * 0.9), ranges: ranges, was: held ? was : [:])
                if k > 0 { n += now.filter { was[$0.key] != $0.value }.count }
                was = now
                for i in stride(from: Float(-2600), through: 2600, by: 97) {
                    for j in stride(from: Float(-2600), through: 2600, by: 101) where held && simd_length(SIMD2(i, j)) < ranges[3] / 1.7 - 280 {
                        let q = SIMD2(p.x + i, p.z + j)
                        let over = (0...2).filter { level in
                            let size = TileBuilder.size * Float(1 << level)
                            return now[TileKey(i: Int32((q.x / size).rounded(.down)), j: Int32((q.y / size).rounded(.down)), level: Int8(level))] != nil
                        }
                        if over.count != 1 { Issue.record("\(over.count) tiles over \(q)"); return n }
                    }
                }
            }
            return n
        }
        let before = changes(held: false), after = changes(held: true)
        print("[ground] tiles built over 60 turns of the camera: \(before) without holding, \(after) with")
        #expect(after * 3 < before, "\(after) of \(before)")
    }
}
