import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Houses on slopes (`HouseSeating`): wherever the rule stands a house on Velora's mountains, its front is over the ground,
/// its back no deeper than its windows allow, its door within reach of its steps and its footings under the lowest
/// ground; every house a chunk builds and every village's square keeps to it; and a hill terrace steps down its hill.
@Suite(.serialized)
@MainActor struct HouseSeatingTests {
    static func world(_ map: String) -> WorldModel {
        WorldModel(course: CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: map), ftp: 250, mass: 80), choice: SceneryChoice())
    }

    @Test func everyHouseHasASeat() throws {
        for (house, front) in [("townhouse-2-hip-low-plain", SIMD2<Float>(0, -1)), ("cottage-b-flat", SIMD2(1, 0)), ("chalet-gable-wide", SIMD2(1, 0)), ("villa-flat", SIMD2(0, -1))] {
            let f = try #require(HouseSeating.facts("base:" + house))
            #expect(f.front == front, "\(house) faces \(f.front)")
            #expect(f.steps != nil && f.footing == 4.5 && f.forward > 0.5, "\(house): \(f)")
        }
        // Read from the model where nothing is said of it: a hall's front is its −z.
        let hall = try #require(HouseSeating.facts("velora:town-hall"))
        #expect(hall.front == SIMD2(0, -1) && hall.frontage > 15)
        // A farmyard's house and barn, each one part of its model, face the road (−x).
        let w = Self.world("geant")
        let yard = try #require(ModelLibrary.model("base:scene-farmstead", exactly: .near))
        #expect(HouseSeating.footings("base:scene-farmstead", yard, matrix_identity_float4x4, yaw: 0, scale: 1, w).levels.count == 2)
        // A hay barn's back stones keep level with the store on its front ones.
        let barn = try #require(ModelLibrary.model("base:scene-hay-barn", exactly: .near))
        let stones = HouseSeating.footings("base:scene-hay-barn", barn, .place(SIMD3(w.route.main.position(3000).x, 0, w.route.main.position(3000).y + 25), yaw: 0), yaw: 0, scale: 1, w).levels
        #expect(stones.count == 2 && Set(stones.values).count == 1)
        // One nothing is said of keeps to the lowest ground (`ModelLibrary`).
        let mill = try #require(ModelLibrary.model("base:scene-sawmill", exactly: .near))
        #expect(HouseSeating.footings("base:scene-sawmill", mill, matrix_identity_float4x4, yaw: 0, scale: 1, w).levels.isEmpty)
    }

    @Test func theRuleHoldsOnTheMountains() throws {
        let w = Self.world("geant"), ground = HouseSeating.Ground(w)
        var rng = SeededRNG(seed: 11), stood = 0, refused = 0
        for name in ["base:chalet-gable-wide", "base:alpine-house-gable-wide", "base:cottage-gable-low", "base:barn-timber-gable-wide"] {
            let f = try #require(HouseSeating.facts(name))
            for _ in 0..<400 {
                let s = Double.random(in: 50..<(w.route.main.length - 50), using: &rng)
                let p = w.route.main.position(s) + w.route.main.right(s) * Float.random(in: -40...40, using: &rng)
                let yaw = Float.random(in: 0..<(2 * .pi), using: &rng)
                guard let seat = HouseSeating.seat(f, at: p, yaw: yaw, on: ground) else { refused += 1; continue }
                stood += 1
                let cs = cos(yaw), sn = sin(yaw)
                func at(_ q: SIMD2<Float>) -> SIMD2<Float> { p + SIMD2(q.x * cs + q.y * sn, q.y * cs - q.x * sn) }
                let c = f.corners(f.lo, f.hi).map(at)
                #expect(seat.y == seat.floor && seat.floor >= ground.along(c[0], c[1]).high + 0.149, "the front in the ground")
                let ring = ground.along(c)
                #expect(ring.high <= seat.floor + min(0.8, f.sill - 0.15) + 0.001, "a window in the ground")
                #expect(seat.floor - f.footing <= ring.low - 0.099, "its footings in the air")
                #expect(seat.floor - ground.at(at(f.door)) <= 1.801, "its door out of reach")
                #expect(!seat.needsPlinth && !seat.needsSteps, "Bikar's own have footings and steps")
            }
        }
        print("[seats] \(stood) stood, \(refused) refused")
        #expect(stood > 200 && refused > 50)
        // A map's own placement always stands somewhere, with a plinth where its footings don't reach.
        let f = try #require(HouseSeating.facts("base:chalet-gable-wide"))
        for s in stride(from: 100.0, to: w.route.main.length, by: 700) {
            let p = w.route.main.position(s) + w.route.main.right(s) * 20
            let seat = try #require(HouseSeating.seat(f, at: p, yaw: 0, on: ground, anyhow: true))
            #expect(seat.drop <= 1.81 || seat.floor <= ground.along(f.corners(f.lo, f.hi).map { $0 + p }).high + 0.16)
        }
    }

    /// A farmyard's house on ground falling away behind it and on ground rising behind it: its door over the ground and
    /// within its steps' reach both ways, where the lowest ground under it (the rule for a part without a seat) would
    /// sink it.
    @Test func farmhousesUphillAndDown() throws {
        let w = Self.world("geant"), ground = HouseSeating.Ground(w)
        let seat = try #require(HouseStyles.base.seats["scene-farmstead/footing-1"])
        let model = try #require(ModelLibrary.model("base:scene-farmstead", exactly: .near)), part = try #require(model.part("footing-1"))
        let f = try #require(HouseSeating.read([(part, .zero)], seat: seat, front: .front, houseWalls: false))
        #expect(f.front == SIMD2(-1, 0) && f.floor == 0.45 && abs((f.reach ?? 0) - 1.98) < 0.01)
        var up = 0, down = 0, sank: Float = 0
        for s in stride(from: 100.0, to: w.route.main.length - 100, by: 60) {
            for side: Float in [-1, 1] {
                let r = w.route.main.right(s) * side, p = w.route.main.position(s) + r * 16
                // Its own +x away from the road.
                let yaw = yawFacing(w.route.main.direction(s)) + (side < 0 ? .pi : 0)
                guard let at = HouseSeating.seat(f, at: p, yaw: yaw, on: ground) else { continue }
                let cs = cos(yaw), sn = sin(yaw)
                func world(_ q: SIMD2<Float>) -> SIMD2<Float> { p + SIMD2(q.x * cs + q.y * sn, q.y * cs - q.x * sn) }
                let c = f.corners(f.lo, f.hi).map(world), front = ground.along(c[0], c[1]), back = ground.along(c[2], c[3])
                #expect(at.floor >= front.high + 0.149 && at.floor - ground.at(world(f.door)) <= 1.99)
                #expect(back.high <= at.y + f.sill - 0.149, "a window in the ground")
                if back.low > front.high + 0.5 { up += 1 } else if back.high < front.low - 0.5 { down += 1; sank = max(sank, front.high - ground.along(c).low - 0.45) }
            }
        }
        print("[seats] farmhouses: \(up) with the ground rising behind, \(down) falling; the lowest ground would have sunk a door by up to \(sank) m")
        #expect(up > 3 && down > 3)
    }

    /// The villages' and lanes' houses along the mountain routes: how many, and how each stands (`[houses]` lines).
    @Test(arguments: ["geant", "corona", "summits"]) func housesAlong(_ map: String) {
        let w = Self.world(map)
        let main = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<(town: Int, village: Int, near: Int, far: Int, lit: Int)>((0, 0, 0, 0, 0))
        DispatchQueue.concurrentPerform(iterations: main.count) { i in
            let ch = RouteDressing.buildChunk(w, main[i], units: .metric, record: true)
            let homes = (ch.footprints ?? []).filter { $0.kind == "house" }
            let tris = ch.village.baked.reduce((0, 0)) { ($0.0 + $1.triangles.near, $0.1 + $1.triangles.far) }
            box.withLock {
                $0.town += homes.filter { $0.system == .town }.count
                $0.village += homes.filter { $0.system == .village }.count
                $0.near += tris.0; $0.far += tris.1
            }
        }
        let n = box.withLock { $0 }
        print("[houses] \(map): \(n.town) on the lanes, \(n.village) in villages over \(Int(w.route.main.length)) m; \(n.near) triangles near, \(n.far) far")
        #expect(n.town > 0 && n.village > 10)
        #expect(n.far * 3 < n.near)
    }

    /// A village's street at each level of detail, by its houses' choices alone.
    @Test func aStreetInLevelsOfDetail() {
        let w = Self.world("geant")
        ModelLibrary.prefersHi = true
        let job = RouteDressing.jobs(w).first { $0.road == 0 }!
        let hi = RouteDressing.buildChunk(w, job, units: .metric)
        ModelLibrary.prefersHi = false
        let ch = RouteDressing.buildChunk(w, job, units: .metric)
        for (name, c) in [("Ultra", hi), ("other levels", ch)] {
            let t = c.village.baked.reduce((0, 0, 0)) { ($0.0 + $1.triangles.hi, $0.1 + $1.triangles.near, $0.2 + $1.triangles.far) }
            print("[detail] Valle's first 400 m, \(name): \(c.village.baked.count) squares, close \(t.0), near \(t.1), far \(t.2) triangles")
            #expect(t.1 > 3 * t.2)
        }
        #expect(hi.village.baked.contains { $0.hasHi } && !ch.village.baked.contains { $0.hasHi })
    }

    /// Every village house keeps its porch, steps and shopfront off the road and out of the plots either side.
    @Test(arguments: ["geant", "lakeside", "trefoil", "highway", "corniche"]) func porchesKeepOffTheRoad(_ map: String) throws {
        for (house, least) in [("base:timber-house-gable-steep", Float(2.4)), ("base:townhouse-2-shop-hip-low", 1.0), ("base:cottage-gable-low", 0.9)] {
            #expect(try #require(HouseSeating.facts(house)).forward > least, "\(house)")
        }
        let w = Self.world(map)
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<[(Int, Footprint)]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let homes = (RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true).footprints ?? []).filter { $0.kind == "house" || $0.kind == "steps" }
            box.withLock { $0 += homes.map { (i, $0) } }
        }
        let homes = box.withLock { $0 }
        var least = Float.greatestFiniteMagnitude
        for (i, h) in homes {
            for p in h.corners { if let hit = w.index.nearest(p, within: RouteMap.halfWidth + 6) { least = min(least, hit.dist - RouteMap.halfWidth) } }
            #expect(!homes.contains { $0.0 == i && $0.1.kind == "house" && h.kind == "house" && $0.1.centre != h.centre && $0.1.overlaps(h, slack: 0.15) }, "two houses in one plot")
        }
        print("[porches] \(map): \(homes.count) houses, the nearest \(least) m from the tarmac")
        #expect(least > 0.9)
    }

    /// A village without a style of its own builds as its region does (the high villages in timber and stone, never the hill
    /// country's pantiles), under snow above the snow line and nowhere else.
    @Test func theHighVillagesAreAlpine() throws {
        let w = Self.world("geant"), book = HouseStyles.styles(w)
        for name in ["Ronco", "Pradella", "Pian del Géant", "Valle"] {
            let v = try #require(w.villages.first { $0.name == name })
            #expect(HouseStyles.style(w, at: v.centre).0 == book.styles["alpine"], "\(name)")
        }
        func look(_ s: Double) -> HouseLook {
            let f = w.route.main.position(s), p = SIMD3(f.x, 0, f.y)
            return HouseStyles.snowed(HouseStyles.look(w, at: p), w, at: p)
        }
        #expect(look(14536).snow != nil && look(9226).snow != nil && look(60).snow == nil && look(3877).snow == nil)
        let paints = look(14536).paints(["paint-roof", "paint-roof-rr", "paint-wall"])
        #expect(paints.tints["paint-roof"]!.min() > 0.7 && paints.tints["paint-roof-rr"]!.max() < 0.5)
    }

    /// No two roofs of a village cut into each other, eaves and all; a street isn't one house over and over, and has some
    /// side on to it.
    @Test(arguments: ["geant", "corona", "trefoil", "islands"]) func roofsKeepApart(_ map: String) {
        let w = Self.world(map), jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let roofs = RouteDressing.buildChunk(w, jobs[i], units: .metric).village.roofs
            box.withLock { $0 += roofs }
        }
        let roofs = box.withLock { $0 }
        var cut = 0
        for (i, a) in roofs.enumerated() { for b in roofs[(i + 1)...] where a.overlaps(b, slack: 0) { cut += 1 } }
        let sizes = Set(roofs.map { SIMD2(Int($0.half.x * 10), Int($0.half.y * 10)) })
        print("[roofs] \(map): \(roofs.count) roofs of \(sizes.count) outlines, \(cut) pairs cutting into each other")
        #expect(roofs.count > 10 && sizes.count >= 4)
        #expect(cut == 0)
        // Along a street each way: how many of each outline, and the longest run of one.
        for s in [60.0, 3877, 9226, 14536] where map == "geant" {
            let f = RouteDressing.roads(w).first { $0.id < 1000 && $0.fork == nil }!.frame(s)
            let near = roofs.filter { simd_distance($0.centre, SIMD2(f.p.x, f.p.z)) < 200 }
            let left = near.filter { simd_dot($0.centre - SIMD2(f.p.x, f.p.z), f.r) < 0 }.count
            print("[roofs] \(Int(s)) m: \(left) left, \(near.count - left) right, \(Set(near.map { Int($0.half.x * $0.half.y * 10) }).count) sizes")
        }
    }

    /// A scene's plants stand still in the material that cuts out their leaf cards: their weights 0, their texture and
    /// normals kept, at every level and in the far version of a piece well back from the road; none among the lit faces.
    @Test func stillPlantsKeepTheirLeaves() throws {
        let ref = "base:broadleaf-tree", model = try #require(ModelLibrary.model(ref, exactly: .near))
        var swaying = ModelLibrary.Sink()
        model.add(to: &swaying, matrix_identity_float4x4)
        func weights(_ m: MeshData) -> Set<Float> {
            Set(m.uvs.map { $0.y >= 6 ? (($0.y - 6) * 16).rounded(.down) : $0.y - $0.y.rounded(.down) })
        }
        func leaves(_ m: MeshData) -> Int { m.uvs.count { $0.y >= 6 && $0.y < 7 } }
        #expect(leaves(swaying.animated) > 50 && weights(swaying.animated).count > 1, "a model of leaf cards that sway")
        for farOnly in [false, true] {
            var village = VillageDetail()
            village.put(ref, matrix_identity_float4x4, farOnly: farOnly, still: true)
            let square = try #require(village.squares.values.first)
            for level in [square.near, square.far] {
                #expect(leaves(level.plants) > 0 && weights(level.plants) == [0])
                #expect(leaves(level.props) == 0)
            }
            if !farOnly {
                #expect(square.near.plants.positions.count == swaying.animated.positions.count && square.near.plants.normals == swaying.animated.normals)
                for (a, b) in zip(square.near.plants.uvs, swaying.animated.uvs) where b.y >= 6 {
                    let v = ((b.y - 6) * 16).truncatingRemainder(dividingBy: 1)
                    #expect(a.x == b.x && abs((a.y - 6) * 16 - v) < 1e-4, "the leaves' texture moved")
                }
            }
            // Nothing of it is left among what sways with the chunk.
            var ch = RouteDressing.Chunk()
            village.handOver(&ch.animated, &ch.halos, &ch.pools, &ch.lamps)
            #expect(ch.animated.isEmpty)
        }
        var ch = RouteDressing.Chunk()
        RoadsideScenes.put(&ch, model, matrix_identity_float4x4, tints: [:]) { _, _ in 0 }
        #expect(leaves(ch.animated) == leaves(swaying.animated) && weights(ch.animated) == [0] && leaves(ch.props) == 0)
    }

    /// A house a map places by name is built as its country builds, but for the colours its placement gives; and on a bank
    /// too steep for its steps it turns its front uphill, on the same ground.
    @Test func placedHousesBuildAsTheirCountryDoes() throws {
        let w = Self.world("geant"), ref = "base:farmhouse-gable-low"
        let p = w.route.main.position(3877), look = try #require(HouseStyles.placed(ref, w, at: SIMD3(p.x, 0, p.y)))
        let own = HouseStyles.dressed(ref, look, ["paint-wall": SIMD3(1, 0, 0)])
        #expect(own.tints["paint-wall"] == SIMD3(1, 0, 0) && own.tints["paint-roof"] == look.roof && own.builds["paint-wall"] == look.uv)
        #expect(HouseStyles.placed("base:tractor", w, at: .zero) == nil)
        let f = try #require(HouseSeating.facts(ref)), ground = HouseSeating.Ground(w)
        var turned = 0, before: Float = 0, after: Float = 0
        for s in stride(from: 100.0, to: w.route.main.length - 100, by: 60) {
            for side: Float in [-1, 1] {
                let at = w.route.main.position(s) + w.route.main.right(s) * side * 18
                let yaw = RouteDressing.facing(w.route.main.direction(s), side: side, f)
                let e = HouseSeating.entrance(ref, at: at, yaw: yaw, scale: 1, w)
                let a = try #require(HouseSeating.seat(f, at: at, yaw: yaw, on: ground, anyhow: true))
                guard e.yaw != yaw else { continue }
                let b = try #require(HouseSeating.seat(f, at: e.at, yaw: e.yaw, on: ground, anyhow: true))
                func middle(_ p: SIMD2<Float>, _ yaw: Float) -> SIMD2<Float> {
                    let m = (f.lo + f.hi) / 2
                    return p + SIMD2(m.x * cos(yaw) + m.y * sin(yaw), m.y * cos(yaw) - m.x * sin(yaw))
                }
                #expect(b.drop < a.drop - 0.49 && simd_distance(middle(at, yaw), middle(e.at, e.yaw)) < 0.01)
                turned += 1; before = max(before, a.drop); after = max(after, b.drop)
            }
        }
        print("[seats] \(turned) farmhouses by the road turned uphill, doors up to \(before) m over the ground, now \(after)")
        #expect(turned > 0)
    }

    /// A square's building behind its paving: how far the ground falls under its floor, on every course that builds it, so
    /// that its model's own footings (3.5 m for the fishing villages' chapel) reach it.
    @Test func squaresBuildingsReachTheGround() {
        var worst: [String: (Float, String)] = [:]
        for map in ["lakeside", "eight", "trefoil", "corniche", "geant", "harbour", "highway", "grandtour", "neon", "jezero", "islands", "tour", "corona", "bianca", "saddle", "orchard", "terrace", "summits", "lunga", "corvo"] {
            let w = Self.world(map), ground = HouseSeating.Ground(w), book = HouseStyles.styles(w)
            for q in VillageSquares.plan(w) {
                guard let scene = VillageScenes.scene(w.course.request.design, q.scene) else { continue }
                for piece in scene.pieces.dropFirst() where !piece.flat {
                    let ref = VillageSquares.ref(piece.model, w), at = q.plot.at(Float(piece.at.x), 0, Float(piece.at.y))
                    guard let m = ModelLibrary.model(ref, exactly: .near), VillageSquares.isBuilding(m), let f = HouseSeating.facts(ref, book: book),
                          let seat = HouseSeating.seat(f, at: SIMD2(at.x, at.z), yaw: q.plot.yaw - Float(piece.yaw * .pi / 180), scale: Float(piece.scale),
                                                       on: ground, level: q.plot.p.y + 0.15) else { continue }
                    let fall = seat.y - seat.low
                    print(String(format: "[building] %@ %@ %@: %.2f m from its floor to the lowest ground, plinth %@", map, q.village, piece.model, fall, "\(seat.needsPlinth)"))
                    if fall > worst[piece.model]?.0 ?? -1 { worst[piece.model] = (fall, map + " " + q.village) }
                    #expect(fall <= -m.bounds.lo.y || seat.needsPlinth, "\(map) \(q.village): \(piece.model) hangs \(fall) m over the ground")
                }
            }
        }
        for (model, w) in worst.sorted(by: { $0.key < $1.key }) { print(String(format: "[building] worst %@: %.2f m, %@", model, w.0, w.1)) }
        #expect(worst["village-chapel"] != nil)
    }

    /// On Box Hill's banks too, where the map says where its houses stand and the rule only says how high: none on more than
    /// a storey and a half of bare wall. (`better`: the nearest spot that would do, for whoever moves one.)
    @Test func theMapsHousesKeepToTheirGround() throws {
        try CrowdKeepOutTests.withMap("box-hill") { design in
            let w = ClashTests.world(design.id, race: false), ground = HouseSeating.Ground(w)
            let plan = MapPlacements.plan(w), content = try #require(plan.content)
            var checked = 0, high: [String] = []
            func wall(_ r: String, _ c: PropCopy, _ p: SIMD2<Float>) -> Float? {
                let (at, yaw) = HouseSeating.entrance(r, at: p, yaw: c.yaw, scale: c.scale, w)
                return HouseSeating.height(r, at: at, yaw: yaw, scale: c.scale, w).seat.map { $0.y - $0.low }
            }
            for c in plan.copies {
                guard case .model(let name) = c.thing, c.bend == nil else { continue }
                let r = MapPlacements.ref(name, content)
                guard let deep = wall(r, c, c.at) else { continue }
                checked += 1
                guard deep > HouseSeating.deepest else { continue }
                var better: (p: SIMD2<Float>, deep: Float)?
                search: for reach in stride(from: Float(3), through: 24, by: 3) {
                    for k in 0..<12 {
                        let a = Float(k) / 12 * 2 * .pi, p = c.at + SIMD2(cos(a), sin(a)) * reach
                        guard w.index.nearest(p, within: 14) == nil, ground.at(p).isFinite, let d = wall(r, c, p), d < 3 else { continue }
                        better = (p, d)
                        break search
                    }
                }
                high.append(String(format: "%@ at [%.1f, %.1f] on %.1f m of wall", name, c.at.x, c.at.y, deep)
                    + (better.map { String(format: ", better at [%.1f, %.1f] (%.1f m)", $0.p.x, $0.p.y, $0.deep) } ?? ", nowhere near is better"))
            }
            for h in high { print("[seat] \(h)") }
            print("[seat] box-hill: \(checked) houses, \(high.count) on too much wall")
            #expect(checked > 100)
            #expect(high.isEmpty, "\(high.count) of \(checked) houses stand on too high a wall: \(high.prefix(3))")
        }
    }

    @Test func squaresStandLevel() {
        for map in ["trefoil", "geant", "lakeside", "corniche"] {
            let w = Self.world(map), ground = HouseSeating.Ground(w)
            let sites = VillageSquares.plan(w)
            #expect(Set(sites.map(\.village)).count == sites.count)
            for q in sites {
                var most = -Float.greatestFiniteMagnitude
                for x in stride(from: -q.halfAcross, through: q.halfAcross, by: 1.5) {
                    for z in stride(from: -q.halfAlong, through: q.halfAlong, by: 1.5) { let p = q.plot.at(x, 0, z); most = max(most, ground.at(SIMD2(p.x, p.z))) }
                }
                #expect(most < q.plot.p.y + 0.15, "\(q.village): the ground is \(most - q.plot.p.y) m over its square's level")
                print(String(format: "[squares] %@ %@: %.1f m of slope, wall %.1f m", map, q.village, q.high - q.low, q.plot.p.y - q.low))
            }
        }
    }

    @Test func aHillTerraceSteps() {
        // 40 m of terrace, 10 m deep, on a street that climbs 4 m along it.
        let ring: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(40, 0), SIMD2(40, 10), SIMD2(0, 10)]
        let high: (SIMD2<Float>, SIMD2<Float>) -> Float = { max($0.x, $1.x) * 0.1 }
        let runs = Landmarks.CityBuild.terraceRuns(ring, gmax: 4, rise: 4, high: high)
        #expect(runs.count == 4 && zip(runs, runs.dropFirst()).allSatisfy { $0.high < $1.high })
        #expect(abs(runs.reduce(0) { $0 + abs(Landmarks.CityBuild.signedArea($1.ring)) } - 400) < 0.1)
        #expect(runs.allSatisfy { Landmarks.CityBuild.signedArea($0.ring) > 0 } == (Landmarks.CityBuild.signedArea(ring) > 0))
        #expect(Landmarks.CityBuild.terraceRuns(ring, gmax: 0.5, rise: 0.5, high: high).count == 1, "level ground")
        let crescent: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(40, 0), SIMD2(40, 30), SIMD2(34, 30), SIMD2(34, 6), SIMD2(0, 6)]
        #expect(Landmarks.CityBuild.terraceRuns(crescent, gmax: 4, rise: 4, high: high).count == 1, "not a plain run")
    }
}
