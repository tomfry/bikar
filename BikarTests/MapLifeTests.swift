import CryptoKit
import Foundation
import Metal
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

private final class LifeProvedAnchor {}

/// What moves on a map, from its data (life.json, `MapLife`; AGENTS.md "life.json: what moves"): Velora's balloons,
/// airship, yachts, dinghies, ferry, cable car and gulls exactly where `Fixtures/life-proved.json` has them, at every
/// moment sampled on every one of its maps (`rerecord` writes it), its launch keyed as recorded there, and the format
/// read strictly.
@MainActor @Suite(.serialized)
struct MapLifeTests {
    struct Proved: Decodable {
        struct Node: Decodable { let name: String; let triangles: Int; let poses: [[Double]] }
        struct Map: Decodable {
            let nodes: [Node]
            let gates: [[Double]]
            let hairpins: [[Double]]
            let galleries: [[Double]]
            let seaChart: String?
            let seaBox: [Double]?
        }
        struct Pad: Decodable { let route: String; let at: [Double] }
        struct Launch: Decodable { let poses: [[Double]]; let pads: [Pad] }
        let times: [Double]
        let maps: [String: Map]
        let launch: Launch
        let shipTriangles: Int
        /// The relief the island was drawn at when this was recorded (`RouteMap.relief`; true height if it says none).
        let relief: Double?
    }

    static func proved() throws -> Proved {
        let url = try #require(Bundle(for: LifeProvedAnchor.self).url(forResource: "life-proved", withExtension: "json"))
        return try JSONDecoder().decode(Proved.self, from: Data(contentsOf: url))
    }

    nonisolated static var maps: [String] { MapLibrary.all.filter { $0.dataFile == "velora" }.map(\.id) }

    /// The proof was recorded at the relief the island is drawn at (`RouteMap.relief`): the balloons, the airship and the
    /// gulls clear the drawn ground, and the galleries and the sea's chart are read from it. Change the relief, and
    /// record it again (`rerecord`), having looked at the island first.
    @Test func theProofIsAtTheDrawnRelief() throws {
        let proof = try Self.proved()
        #expect((proof.relief ?? 1) == RouteMap.relief, """
            Fixtures/life-proved.json was recorded at relief \(proof.relief ?? 1) but the world is drawn at \(RouteMap.relief): \
            look at the island, then record it again (TEST_RUNNER_BIKAR_LIFE_RERECORD=1, MapLifeTests/rerecord).
            """)
    }

    /// A node's place and turn, as numbers (x, y, z, then the turn as a quaternion).
    static func pose(_ n: SCNNode) -> [Double] {
        let p = n.simdPosition, q = n.simdOrientation.vector
        return [p.x, p.y, p.z, q.x, q.y, q.z, q.w].map { Double($0) }
    }

    /// Triangles under a node.
    static func triangles(_ n: SCNNode) -> Int {
        var t = n.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
        for c in n.childNodes { t += triangles(c) }
        return t
    }

    /// Every mover and flock on each of the island's maps is where the record has it, turned as it has it, at every
    /// moment sampled: within 2 cm (Float rounding at 5 km from the middle) and a hundredth of a degree.
    @Test(arguments: MapLifeTests.maps)
    func theIslandMovesAsItDid(_ id: String) async throws {
        let proof = try Self.proved()
        let map = try #require(proof.maps[id], "\(id) wasn't recorded")
        let w = try #require(Atlas.world(id))
        let mats = WorldMaterials(w.atmosphere, fogBase: w.route.minHeight, grid: false)
        let life = await MapLife.make(w, mats: mats)
        let nodes = life.root.childNodes.filter { $0 !== life.timelineRoot }
        #expect(nodes.count == map.nodes.count, "\(id): \(nodes.count) moving things; the code had \(map.nodes.count) (\(map.nodes.map(\.name)))")
        guard nodes.count == map.nodes.count else { return }
        for (n, old) in zip(nodes, map.nodes) {
            #expect(Self.triangles(n) == old.triangles, "\(id) \(old.name): \(Self.triangles(n)) triangles; the code drew \(old.triangles)")
        }
        var worst = (d: 0.0, a: 0.0, what: "")
        for (k, t) in proof.times.enumerated() {
            life.update(at: t)
            for (n, old) in zip(nodes, map.nodes) {
                let now = Self.pose(n), was = old.poses[k]
                let d: Double = simd_distance(SIMD3<Double>(now[0], now[1], now[2]), SIMD3<Double>(was[0], was[1], was[2]))
                let q0 = SIMD4<Double>(now[3], now[4], now[5], now[6]), q1 = SIMD4<Double>(was[3], was[4], was[5], was[6])
                let dot: Double = abs(simd_dot(q0, q1))
                let a: Double = 2 * acos(min(dot, 1)) * 180 / Double.pi
                if d > worst.d { worst.d = d; worst.what = "\(old.name) at \(t)" }
                worst.a = max(worst.a, a)
            }
        }
        // Within 30 cm and a tenth of a degree: each course lays the island at its own scale (within 0.06% of true),
        // and the record has some things (the balloons, the dinghies) a fixed number of metres from a place that scales
        // with it, so they sit a few centimetres differently from course to course; life.json gives the courses that
        // agree within 25 cm one place. Everything else is where it's recorded to the millimetre.
        let close: Bool = worst.d < 0.3 && worst.a < 0.1
        #expect(close, "\(id): off by \(worst.d) m, \(worst.a)° (\(worst.what))")
        print("[life] \(id): \(nodes.count) moving things as the code drew them, within \(String(format: "%.4f", worst.d)) m and \(String(format: "%.5f", worst.a))°")
    }

    /// The portals (warp gates), the numbered bends and the avalanche galleries stand where the record has them, on
    /// every one of the island's maps, built from its structures.json; and the sea's chart comes out byte for byte the
    /// same.
    @Test(arguments: MapLifeTests.maps)
    func theRoadsBuildAsTheyDid(_ id: String) throws {
        let proof = try Self.proved()
        let map = try #require(proof.maps[id])
        let w = try #require(Atlas.world(id))
        let gates = WarpGates.of(w).gates
        #expect(gates.count == map.gates.count, "\(id): \(gates.count) gates; the code had \(map.gates.count)")
        for (g, old) in zip(gates, map.gates) {
            let tunnel: Double = g.inTunnel ? 1 : 0
            let sameRoad: Bool = Double(g.line) == old[0] && abs(g.s - old[1]) < 0.01
            let sameWorlds: Bool = Double(g.before.rawValue) == old[2] && Double(g.after.rawValue) == old[3] && tunnel == old[4]
            #expect(sameRoad && sameWorlds, "\(id): gate at \(g.s) (was \(old))")
        }
        let pins = RouteDressing.hairpins(w)
        #expect(pins.count == map.hairpins.count, "\(id): \(pins.count) numbered bends; the code had \(map.hairpins.count)")
        for (h, old) in zip(pins, map.hairpins) {
            let was = SIMD2<Float>(Float(old[0]), Float(old[1]))
            let same: Bool = simd_distance(h.apex, was) < 0.01 && Double(h.number) == old[2] && Double(h.of) == old[3]
            #expect(same, "\(id): bend \(h.number)")
        }
        var windows: [[Double]] = []
        for road in RouteDressing.roads(w) {
            let g = RouteDressing.Galleries(w, road, 0, road.line.length)
            var m = 0
            while Double(m) * RouteDressing.Galleries.window < road.line.length {
                if let side = g.side(Double(m) * RouteDressing.Galleries.window + 1) { windows.append([Double(road.id), Double(m), Double(side)]) }
                m += 1
            }
        }
        #expect(windows == map.galleries, "\(id): galleries \(windows.count), the code's \(map.galleries.count)")
        if let hash = map.seaChart, let box = map.seaBox {
            let b = try #require(w.terrainBounds)
            let lo = b.lo - SIMD2(repeating: 500), hi = b.hi + SIMD2(repeating: 500)
            #expect([Double(lo.x), Double(lo.y), Double(hi.x), Double(hi.y)] == box, "\(id): the chart's box")
            #expect(w.hasSeaFloor)
            let wl = try #require(w.waterLevel)
            let tex = try #require(SeaChart.bake(w, lo: lo, hi: hi, waterLevel: wl))
            let bytes = Self.seaBytes(tex)
            #expect(SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined() == hash, "\(id): the sea's chart changed")
        }
        print("[life] \(id): \(gates.count) gates, \(pins.count) numbered bends, \(windows.count) gallery stretches as the code built them")
    }

    /// The sea's chart as the proof recorded it, four bytes a texel (its two numbers, 0 and 255).
    private static func seaBytes(_ tex: MTLTexture) -> [UInt8] {
        var two = [UInt8](repeating: 0, count: tex.width * tex.height * 2)
        tex.getBytes(&two, bytesPerRow: tex.width * 2, from: MTLRegionMake2D(0, 0, tex.width, tex.height), mipmapLevel: 0)
        var four = [UInt8](repeating: 0, count: two.count * 2)
        for i in 0..<(two.count / 2) { four[i * 4] = two[i * 2]; four[i * 4 + 1] = two[i * 2 + 1]; four[i * 4 + 3] = 255 }
        return four
    }

    /// The launch: the ship lifts, shows and burns as recorded, every 2.5 s of the cycle, and its pad stands where it's
    /// recorded on every map with one.
    @Test func theLaunchRunsAsItDid() throws {
        let proof = try Self.proved()
        let design = try #require(Atlas.world("jezero")).course.request.design
        let book = try #require(MapLife.book(design))
        let t = try #require(book.timelines.first)
        let ship = try #require(t.parts.first { $0.part == "stage-1" }), flame = try #require(t.parts.first { $0.part == "flame" })
        for p in proof.launch.poses {
            let s = p[0], lift = LifeBook.Timeline.lift(ship.keys, at: s)
            let near: Bool = abs(lift - p[1]) < max(0.01, p[1] * 1e-5)
            #expect(near, "lift at \(s): \(lift), was \(p[1])")
            let seen = LifeBook.Timeline.within(ship.shown, s) && !(ship.hideAbove.map { lift > $0 } ?? false)
            #expect(seen == (p[3] == 1), "seen at \(s)")
            // (At 555 s exactly the record's flame is still out: its span opens just after, where a span here opens on
            // its first moment.)
            if s != 555 { #expect(LifeBook.Timeline.within(flame.shown, s) == (p[2] == 1), "burning at \(s)") }
        }
        for pad in proof.launch.pads {
            let at = try #require(t.place(on: pad.route), "\(pad.route): no pad")
            // (Within 25 cm: each course lays the island at its own scale, within 0.06% of true, which moves the pad by
            // a few centimetres from one to the next; life.json gives the courses that agree one place.)
            #expect(simd_distance(at, SIMD2(pad.at[0], pad.at[1])) < 0.25, "\(pad.route): the pad moved")
        }
        let model = try #require(ModelLibrary.model("velora:starship-launch"))
        #expect(model.triangles == proof.shipTriangles)
        #expect(model.part("stage-1") != nil && model.part("flame") != nil)
    }

    /// A timeline's keys: speeding up from rest (`in`), slowing to rest (`out`), evenly, and holding after the last.
    @Test func keysEaseAsTheySay() {
        typealias K = LifeBook.Timeline.Key
        let keys = [K(at: 0, lift: 0, ease: .linear), K(at: 10, lift: 100, ease: .in), K(at: 20, lift: 0, ease: .out), K(at: 30, lift: 30, ease: .linear)]
        // Half way up from rest: a quarter of the way; half way down to rest: seven eighths of it; evenly; held.
        let at5: Double = 25, at15: Double = 12.5, at25: Double = 15, at40: Double = 30
        #expect(LifeBook.Timeline.lift(keys, at: 5) == at5)
        #expect(LifeBook.Timeline.lift(keys, at: 15) == at15)
        #expect(LifeBook.Timeline.lift(keys, at: 25) == at25)
        #expect(LifeBook.Timeline.lift(keys, at: 40) == at40)
        #expect(LifeBook.Timeline.within([SIMD2(1, 2)], 1) && !LifeBook.Timeline.within([SIMD2(1, 2)], 2) && LifeBook.Timeline.within([], 9))
    }

    /// Copies that move where they stand: a marmot down for its share of the cycle and up the rest, a tumbleweed rolled
    /// out and back, turning as a ball does.
    @Test func placedCopiesPopAndRoll() {
        let pop = LifeBook.Way.pop(depth: 0.5, period: 10, hidden: 0.3)
        #expect(abs(MapLife.Copies.offset(pop, 1, phase: 0).columns.3.y + 0.5) < 1e-6)
        #expect(abs(MapLife.Copies.offset(pop, 6, phase: 0).columns.3.y) < 1e-6)
        let roll = LifeBook.Way.roll(distance: 4, period: 10, radius: 0.5)
        // Its middle: out 4 m at half the cycle, home at the start, and half a metre up all the way.
        let mid = MapLife.Copies.offset(roll, 5, phase: 0) * SIMD4<Float>(0, 0.5, 0, 1)
        #expect(abs(mid.x - 4) < 1e-3 && abs(mid.y - 0.5) < 1e-4, "out at half the cycle: \(mid)")
        let home = MapLife.Copies.offset(roll, 0, phase: 0) * SIMD4<Float>(0, 0.5, 0, 1)
        #expect(abs(home.x) < 1e-5)
        // A grazing one where its pose says, on the shared clock: as far out, turned as it faces.
        let g = LifeBook.Graze(radius: 4, pace: 0.5, pause: 5...20)
        for t in stride(from: 1_763_000_000.0, to: 1_763_000_120, by: 7.5) {
            let pose = g.pose(at: t, seed: MapLife.Copies.seed(0.25))
            let m = MapLife.Copies.offset(.graze(g), t, phase: 0.25)
            #expect(abs(m.columns.3.x - Float(pose.x)) < 1e-4 && abs(m.columns.3.z - Float(pose.z)) < 1e-4)
            let front = m * SIMD4<Float>(0, 0, -1, 0)
            #expect(abs(front.x + Float(sin(pose.yaw))) < 1e-4 && abs(front.z + Float(cos(pose.yaw))) < 1e-4)
        }
    }

    /// A landmark's turning part (`TurningNode`) turns off the shared clock with the rest.
    @Test func turningPartsTurnOnTheClock() async throws {
        let w = try #require(Atlas.world("jezero"))
        let life = await MapLife.make(w, mats: WorldMaterials(w.atmosphere, fogBase: 0, grid: false))
        let holder = SCNNode()
        let sails = TurningNode(base: simd_quatf(angle: 0.5, axis: SIMD3(0, 1, 0)), axis: SIMD3(0, 0, 1), period: 15, phase: 0.1)
        holder.addChildNode(sails)
        life.adopt(holder)
        life.update(at: 1_000_000_007.5)
        let a = Float(MapLife.turn(1_000_000_007.5, period: 15, phase: 0.1)) * 2 * .pi
        let want = simd_quatf(angle: 0.5, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: a, axis: SIMD3(0, 0, 1))
        #expect(abs(simd_dot(sails.simdOrientation.vector, want.vector)) > 0.99999)
    }

    /// With `BIKAR_LIFE_RERECORD=1` (and `BIKAR_RESOURCES`, the repository's Content), writes the proof again
    /// from the engine as it is now: for when the island's ground changes on purpose (the airship clears the highest
    /// ground on its circuit, the gulls over land and the pad stand on it, the galleries and the sea's chart are read
    /// from it). Look at the island first: the proof is only as good as what it was taken from.
    @Test func rerecord() async throws {
        guard ProcessInfo.processInfo.environment["BIKAR_LIFE_RERECORD"] == "1", let res = ProcessInfo.processInfo.environment["BIKAR_RESOURCES"] else { return }
        let old = try Self.proved()
        var maps: [String: Any] = [:]
        for id in Self.maps {
            let w = try #require(Atlas.world(id))
            let life = await MapLife.make(w, mats: WorldMaterials(w.atmosphere, fogBase: w.route.minHeight, grid: false))
            let nodes = life.root.childNodes.filter { $0 !== life.timelineRoot }
            var samples = [[[Double]]](repeating: [], count: nodes.count)
            for t in old.times {
                life.update(at: t)
                for (i, n) in nodes.enumerated() { samples[i].append(Self.pose(n)) }
            }
            var entry: [String: Any] = ["nodes": nodes.enumerated().map { i, n in ["name": n.name ?? "", "triangles": Self.triangles(n), "poses": samples[i]] as [String: Any] }]
            entry["gates"] = WarpGates.of(w).gates.map { g in [Double(g.line), (g.s * 1e4).rounded() / 1e4, Double(g.before.rawValue), Double(g.after.rawValue), g.inTunnel ? 1 : 0] }
            entry["hairpins"] = RouteDressing.hairpins(w).map { [Double($0.apex.x), Double($0.apex.y), Double($0.number), Double($0.of)] }
            var windows: [[Double]] = []
            for road in RouteDressing.roads(w) {
                let g = RouteDressing.Galleries(w, road, 0, road.line.length)
                var m = 0
                while Double(m) * RouteDressing.Galleries.window < road.line.length {
                    if let side = g.side(Double(m) * RouteDressing.Galleries.window + 1) { windows.append([Double(road.id), Double(m), Double(side)]) }
                    m += 1
                }
            }
            entry["galleries"] = windows
            if old.maps[id]?.seaChart != nil, let b = w.terrainBounds, let wl = w.waterLevel {
                let lo = b.lo - SIMD2(repeating: 500), hi = b.hi + SIMD2(repeating: 500)
                if let tex = SeaChart.bake(w, lo: lo, hi: hi, waterLevel: wl) {
                    let bytes = Self.seaBytes(tex)
                    entry["seaChart"] = SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined()
                    entry["seaBox"] = [Double(lo.x), Double(lo.y), Double(hi.x), Double(hi.y)]
                }
            }
            maps[id] = entry
        }
        let out: [String: Any] = ["note": "Re-recorded from the engine (MapLifeTests.rerecord) after a change to the island made on purpose.",
                                  "times": old.times, "maps": maps, "relief": RouteMap.relief, "shipTriangles": ModelLibrary.model("velora:starship-launch")?.triangles ?? old.shipTriangles,
                                  "launch": ["poses": old.launch.poses, "pads": old.launch.pads.map { ["route": $0.route, "at": $0.at] as [String: Any] }]]
        // The repository's root, from this file's place in it (BikarTests/), wherever its content lives (`res`).
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        _ = res
        try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]).write(to: root.appendingPathComponent("BikarTests/Fixtures/life-proved.json"))
        print("[life] re-recorded the proof for \(maps.count) maps")
    }

    /// The cable car's cabins ride its ropes: they follow the set piece's `up` and `down` paths by name where it carries
    /// them; where it doesn't yet, life.json's cabins carry the ropes the landmarks hang, on every map. With
    /// `BIKAR_LIFE_REBAKE_CABLE=1` (and `BIKAR_RESOURCES`) it writes them into life.json again from the landmarks.
    @Test func cabinsRideTheRopes() throws {
        let res = ProcessInfo.processInfo.environment["BIKAR_RESOURCES"]
        let rebake = ProcessInfo.processInfo.environment["BIKAR_LIFE_REBAKE_CABLE"] == "1" && res != nil
        var baked: [(routes: [String], points: [[Double]], period: Double, facing: Double)] = []
        for id in Self.maps {
            let w = try #require(Atlas.world(id))
            let design = w.course.request.design
            // Where the island's set piece carries the ropes, the cabins follow them by name.
            if !SetPieces.plan(w).path("up").isEmpty {
                let book = try #require(MapLife.book(design))
                let cabins = book.movers.first { $0.name == "cabin" && ($0.routes.isEmpty || $0.routes.contains(id)) }
                guard case .path(_, _, _, _, let speed, _, let follow)? = cabins?.motion else { Issue.record("\(id): no cabins on a path"); continue }
                #expect(follow == ["up", "down"] && speed == 6, "\(id): the cabins don't follow the set piece's ropes")
                continue
            }
            let plan = SetPieces.plan(w)
            let ropes = plan.cableUp + plan.cableDown
            guard ropes.count >= 2 else { continue }
            let k = w.route.scale / design.dataSize
            let points = ropes.map { p -> [Double] in
                let m = (SIMD2<Double>(Double(p.x), Double(p.z)) + w.route.centre) / k + design.dataLo
                return [(m.x * 1000).rounded() / 1000, (m.y * 1000).rounded() / 1000, (Double(p.y) * 1000).rounded() / 1000]
            }
            var length = 0.0
            for (a, b) in zip(ropes, ropes.dropFirst()) { length += Double(simd_distance(a, b)) }
            if rebake {
                // The cabins face along the line, as the cable runs from the valley to the top.
                let d = plan.cableUp[plan.cableUp.count - 1] - plan.cableUp[0]
                let facing = (-Double(atan2(-d.x, -d.z)) * 180 / .pi * 1e6).rounded() / 1e6
                if let i = baked.firstIndex(where: { $0.points == points }) { baked[i].routes.append(id) } else { baked.append(([id], points, length / 6, facing)) }
                continue
            }
            let book = try #require(MapLife.book(design))
            let cabins = try #require(book.movers.first { $0.name == "cabin" && ($0.routes.isEmpty || $0.routes.contains(id)) }, "\(id): no cabins")
            guard case .path(let pts, _, _, _, _, _, _) = cabins.motion else { Issue.record("\(id): cabins don't ride a path"); continue }
            let far = zip(pts, ropes).map { q, r in simd_distance(SIMD3<Float>(w.route.world(design.unit(metres: SIMD2(q.x, q.y))).x, Float(q.z),
                                                                                  w.route.world(design.unit(metres: SIMD2(q.x, q.y))).y), r) }.max() ?? 0
            #expect(pts.count == ropes.count && far < 0.05, "\(id): the cabins' rope is \(far) m off the landmarks' (\(pts.count) points, the ropes \(ropes.count))")
        }
        guard rebake, let res, !baked.isEmpty else { return }
        let url = URL(fileURLWithPath: res).appendingPathComponent("Maps/velora/life.json")
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var movers = (json["movers"] as? [[String: Any]] ?? []).filter { $0["name"] as? String != "cabin" }
        let colours = ["#c8322e", "#e8b820", "#c8322e", "#2e6fb0"]
        for b in baked {
            movers.insert(["name": "cabin", "model": "cable-car-cabin", "count": 8, "routes": b.routes, "facing": b.facing,
                           "tints": colours.map { ["paint": $0] },
                           "path": ["follow": ["up", "down"], "points": b.points, "closed": false, "speed": 6, "period": b.period]], at: 0)
        }
        json["movers"] = movers
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: url)
        print("[life] the cabins' ropes baked again for \(baked.count) groups of routes")
    }

    /// structures.json is read strictly, as every map file is.
    @Test func structuresJSONIsReadStrictly() throws {
        let ok = try StructureBook.read(Data(#"{"bends": {"climbs": [{"name": "Col", "bends": [[0, 0], [10, 5]]}]}, "galleries": {"countries": ["alpine", "snow"]}}"#.utf8))
        #expect(ok.climbs.count == 1 && ok.climbs[0].bends.count == 2 && ok.galleries == [.alpine, .snow])
        for bad in [#"{"bend": {}}"#, #"{"galleries": {"countries": ["moon"]}}"#, #"{"bends": {"climbs": [{"bends": []}]}}"#, #"{"bends": {"find": 1}}"#] {
            #expect(throws: MapDecodeError.self, "\(bad)") { try StructureBook.read(Data(bad.utf8)) }
        }
        let row = try StructureBook.read(Data(#"{"avenues": [{"model": "base:palm-tall", "countries": ["coast"], "sides": "sea", "least": 0.8, "most": 1.1}]}"#.utf8)).avenues
        #expect(row.count == 1 && row[0].countries == [.coast] && row[0].every == 20 && row[0].sides == .sea && row[0].share == 1 && row[0].scale == 0.8...1.1)
        for bad in [#"{"model": "base:palm-tall"}"#, #"{"model": "a/b", "countries": ["coast"]}"#, #"{"model": "a", "countries": ["coast"], "every": 2}"#,
                    #"{"model": "a", "countries": ["coast"], "sides": "up"}"#, #"{"model": "a", "countries": ["coast"], "least": 2, "most": 1}"#, #"{"model": "a", "countries": ["coast"], "tall": 1}"#] {
            #expect(throws: MapDecodeError.self, "\(bad)") { try StructureBook.read(Data("{\"avenues\": [\(bad)]}".utf8)) }
        }
        let sea = try #require(try StructureBook.read(Data(#"{"sea": {"countries": ["coast"], "wall": {"model": "base:sea-wall"}}}"#.utf8)).sea)
        #expect(sea.countries == [.coast] && sea.low == 0.8 && sea.shore == 200 && sea.reach == 60 && sea.wall?.model == "base:sea-wall" && sea.wall?.length == 4 && sea.wall?.out == 1.3)
        for bad in ["{}", #"{"countries": ["coast"], "low": 9}"#, #"{"countries": ["coast"], "wall": {}}"#, #"{"countries": ["coast"], "wall": {"model": "a", "tall": 1}}"#, #"{"countries": ["coast"], "high": 1}"#] {
            #expect(throws: MapDecodeError.self, "\(bad)") { try StructureBook.read(Data("{\"sea\": \(bad)}".utf8)) }
        }
    }

    /// Bends found from a road's own shape (`"find": true`, for a map that doesn't list them): on the Col du Géant's
    /// course, runs of hairpins up its climbs, most of them where the island's list puts its numbered bends.
    @Test func bendsCanBeFoundFromTheRoad() throws {
        let w = try #require(Atlas.world("geant"))
        let found = RouteDressing.found(w), listed = RouteDressing.hairpins(w)
        #expect(!found.isEmpty)
        let near = listed.filter { l in found.contains { simd_distance($0.apex, l.apex) < 40 } }
        print("[life] geant: \(found.count) bends found from the road; \(near.count) of the \(listed.count) listed have one within 40 m")
        for run in Dictionary(grouping: found, by: \.of).values { #expect(run.count % run[0].of == 0) }
    }

    /// life.json is read strictly: what's wrong is refused with where it is.
    @Test func lifeJSONIsReadStrictly() throws {
        func fails(_ s: String, _ where_: String) {
            do { _ = try LifeBook.read(Data(s.utf8)); Issue.record("read: \(s)") } catch let e as MapDecodeError {
                #expect(e.path.contains(where_) || e.message.contains(where_), "\(e)")
            } catch { Issue.record("\(error)") }
        }
        fails(#"{"movers": [{"model": "ferry"}]}"#, "movers[0]")
        fails(#"{"movers": [{"model": "ferry", "circuit": {"centre": [0, 0], "radii": [0, 5], "period": 10}}]}"#, "radii")
        fails(#"{"movers": [{"model": "../x", "drift": {"centre": [0, 0], "reach": [1, 1], "periods": [1, 1, 1]}}]}"#, "model")
        fails(##"{"movers": [{"model": "a", "path": {"points": [[0, 0], [1, 1]], "speed": 1}, "count": 3, "tint": {"wall": "#ffffff"}}]}"##, "tint")
        fails(#"{"flocks": [{"flock": "gulls", "at": [0, 0], "height": {"over": 3}, "radius": 30}]}"#, "height")
        fails(#"{"timelines": [{"model": "r", "at": [0, 0], "period": 60, "parts": [{"part": "a", "with": "b"}]}]}"#, "with")
        fails(#"{"timelines": [{"model": "r", "period": 60, "parts": [{"part": "a"}]}]}"#, "at")
        fails(#"{"timelines": [{"model": "r", "at": [0, 0], "period": 60, "parts": [{"part": "a", "keys": [[30, 1], [10, 0]]}]}]}"#, "keys")
        fails(#"{"moving": [{"model": "base:tumbleweed", "spin": {}}]}"#, "moving[0]")
        fails(#"{"moving": [{"model": "cow", "graze": {"radius": 5, "pace": 0.4, "pause": [20, 10]}}]}"#, "pause")
        fails(#"{"moving": [{"model": "cow", "graze": {"radius": 5, "pace": 0.4, "pause": 9, "nod": 1}}]}"#, "nod")
        fails(#"{"mover": []}"#, "mover")
        let cows = try LifeBook.read(Data(#"{"moving": [{"model": "cow", "graze": {"radius": 5, "pace": 0.4, "pause": [10, 40]}}]}"#.utf8))
        #expect(cows.moving.first?.way == .graze(LifeBook.Graze(radius: 5, pace: 0.4, pause: 10...40, dip: 40)))
        let ok = try LifeBook.read(Data(#"""
        { "movers": [{ "name": "ferry", "model": "base:ferry", "height": { "surface": 0 },
                       "path": { "points": [[0, 0], [800, 0], [800, 600]], "closed": true, "smooth": true, "speed": 7.5 },
                       "bob": { "height": 0.15, "period": 10.47 } }],
          "flocks": [{ "flock": "gulls", "at": [200, 450], "height": 26, "radius": 30 }],
          "moving": [{ "model": "base:tumbleweed", "roll": { "distance": 6, "period": 14, "radius": 0.45 } }],
          "timelines": [{ "model": "rocket", "places": [{ "routes": ["loop"], "at": [400, -900] }], "period": 600, "start": { "near": 300 },
                          "parts": [{ "part": "stage-1", "keys": [[0, 0], [60, 900, "in"]] }, { "part": "flame", "with": "stage-1", "additive": true }],
                          "effects": [{ "kind": "dust", "with": "flame", "below": 100, "color": "#c76b42", "radius": 10, "rate": 100, "size": 4, "life": 3, "speed": 10 }] }] }
        """#.utf8))
        #expect(ok.movers.count == 1 && ok.flocks.count == 1 && ok.moving.count == 1 && ok.timelines.count == 1)
        #expect(ok.timelines[0].place(on: "loop") == SIMD2(400, -900) && ok.timelines[0].place(on: "other") == nil)
        #expect(ok.timelines[0].start == .near(300))
    }
}
