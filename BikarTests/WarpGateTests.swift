import Foundation
import Testing
import simd
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The warp gates (`WarpGates`): one at every change into or out of the Neon Quarter or Mars on every ridden road,
/// riders' looks changing exactly at a gate's plane, and both looks drawn only in a gate.
@Suite(.serialized)
struct WarpGateTests {
    static func world(_ map: String) -> WorldModel {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: map)
        var plan = SoloPlan()
        plan.mode = .justRide
        req.solo = plan
        return WorldModel(course: CourseGenerator.make(req, ftp: 250, mass: 80), choice: SceneryChoice())
    }

    /// Every ridden road of a world, as `WarpGates` reads them.
    static func roads(_ w: WorldModel) -> [(id: Int, line: RoutePolyline)] {
        [(-1, w.route.main)] + w.route.branches.keys.sorted().map { ($0, w.route.branches[$0]!) }
    }

    /// The course distance of a point on the main road, on the first lap (nil if the course never rides it there).
    static func courseDistance(_ w: WorldModel, s: Double) -> Double? {
        var d = max(s - 400, 0)
        while d < min(s + 2000, w.course.totalLength) {
            let p = w.route.place(d, in: w.course)
            if p.line == -1, abs(p.s - s) < 0.25 { return d }
            if p.line == -1, p.s > s { d -= max((p.s - s) - 0.1, 0.1) * 0.5 } else { d += 0.2 }
            if p.line == -1, p.s > s + 1 { return nil }
        }
        return nil
    }

    /// The worlds along a road as the scene's country says, every 10 m, with stretches shorter than `minimum` merged
    /// into their neighbours: the changes a rider sees in the scenery.
    static func sustained(_ w: WorldModel, _ id: Int, _ line: RoutePolyline, minimum: Double = 600) -> [Realm] {
        var runs: [(start: Double, realm: Realm)] = []
        var s = 0.0
        while s <= line.length {
            let r = Realm(w.dominant(w.biomeWeights(line: id, s: s)))
            if runs.last?.realm != r { runs.append((s, r)) }
            s += 10
        }
        while runs.count > 2 {
            guard let k = (1..<(runs.count - 1)).filter({ runs[$0 + 1].start - runs[$0].start < minimum })
                .min(by: { runs[$0 + 1].start - runs[$0].start < runs[$1 + 1].start - runs[$1].start }) else { break }
            runs.remove(at: k)
            var merged: [(start: Double, realm: Realm)] = []
            for r in runs where merged.last?.realm != r.realm { merged.append(r) }
            runs = merged
        }
        return runs.map(\.realm)
    }

    @Test(arguments: MapLibrary.all.map(\.id))
    func everyWorldChangeHasOneGate(_ map: String) {
        let w = Self.world(map)
        let g = WarpGates.of(w)
        var lines: [String] = []
        for (id, line) in Self.roads(w) {
            let mine = g.gates.filter { $0.line == id }.sorted { $0.s < $1.s }
            // The worlds a rider passes through, gate by gate, are the ones the scenery passes through.
            let expected = Self.sustained(w, id, line)
            var ridden: [Realm] = [g.realm(line: id, s: 0)]
            for gate in mine {
                #expect(gate.before == ridden.last, "\(map) road \(id): gate at \(Int(gate.s)) m comes from \(gate.before), not \(ridden.last!)")
                ridden.append(gate.after)
            }
            #expect(ridden == expected, "\(map) road \(id): gates give \(ridden), the country \(expected)")
            // One gate per change: never two gates in a row into the same world.
            for (a, b) in zip(mine, mine.dropFirst()) { #expect(a.after != b.after || a.before != b.before) }
            for gate in mine {
                let d = id == -1 ? Self.courseDistance(w, s: gate.s) : nil
                lines.append(String(format: "[gates] %@ road %d s %.0f (course %@) %@ → %@ %@ at (%.0f, %.0f)", map, id, gate.s,
                                    d.map { String(format: "%.1f", $0) } ?? "–", "\(gate.before)", "\(gate.after)",
                                    gate.inTunnel ? String(format: "in a tunnel, %.0f m from its end", w.velora?.tunnelFrame(SIMD2(gate.pos.x, gate.pos.z))?.toEnd ?? -1) : "on the road",
                                    gate.pos.x, gate.pos.z))
            }
        }
        print("[gates] \(map): start \(g.realm(line: -1, s: 0)), \(g.gates.count) gates, lap \(Int(w.route.main.length)) m")
        for l in lines { print(l) }
    }

    /// A rider's look changes exactly at a gate's plane, both ways along the road, in every lane.
    @Test(arguments: ["tour", "grandtour"])
    func looksChangeAtThePlane(_ map: String) {
        let w = Self.world(map)
        let g = WarpGates.of(w)
        #expect(!g.gates.isEmpty, "\(map) rides into another world")
        for gate in g.gates {
            #expect(g.realm(line: gate.line, s: gate.s - 0.05) == gate.before)
            #expect(g.realm(line: gate.line, s: gate.s + 0.05) == gate.after)
            #expect(gate.before != gate.after)
            for lane: Float in [-4.3, -1, 0, 2.5, 4.3] {
                for ds in [-1.5, -0.4, -0.05, 0.05, 0.4, 1.5] {
                    let f = w.route.frame(line: gate.line, s: gate.s + ds)
                    let p = f.pos + f.right * lane + SIMD3(0, 1, 0)
                    // The plane is where the road's distance says: behind it before the gate, past it after.
                    #expect((gate.side(p) > 0) == (ds > 0), "\(map) gate at \(Int(gate.s)) m, lane \(lane), \(ds) m")
                }
                // Out of a gate's reach a whole bike (a metre either way of its middle) is on one side of the plane, so
                // the look shown whole is the look the cut would show.
                for ds in [-WarpGateRig.splitReach, -3, -10, WarpGateRig.splitReach, 3, 10] {
                    let f = w.route.frame(line: gate.line, s: gate.s + ds)
                    let p = f.pos + f.right * lane + SIMD3(0, 1, 0)
                    for end: Float in [-1.05, 1.05] {
                        #expect((gate.side(p + f.forward * end) > 0) == (ds > 0), "\(map) gate at \(Int(gate.s)) m, lane \(lane), \(ds) m")
                    }
                }
            }
        }
    }

    /// Both looks are drawn only within reach of a gate's plane; everywhere else a rider is in one world's look.
    @Test(arguments: ["tour"])
    func bothLooksOnlyInAGate(_ map: String) {
        let w = Self.world(map)
        let g = WarpGates.of(w)
        for (id, line) in Self.roads(w) {
            let mine = g.gates.filter { $0.line == id }.map(\.s)
            var s = 0.0
            while s < line.length {
                let nearest = mine.map { abs($0 - s) }.min() ?? .infinity
                let hit = g.near(line: id, s: s, within: WarpGateRig.splitReach)
                #expect((hit != nil) == (nearest <= WarpGateRig.splitReach), "\(map) road \(id) at \(s) m")
                s += nearest < 30 ? 0.1 : 25
            }
        }
    }

    /// Rides that start in the Neon Quarter or on Mars start dressed for it, with no gate to go through first.
    @Test func ridesStartingInAnotherWorldStartDressedForIt() {
        #expect(WarpGates.of(Self.world("neon")).realm(line: -1, s: 0) == .neon)
        #expect(WarpGates.of(Self.world("jezero")).realm(line: -1, s: 0) == .mars)
        #expect(WarpGates.of(Self.world("lakeside")).realm(line: -1, s: 0) == .home)
        #expect(WarpGates.of(Self.world("lakeside")).isEmpty)
    }

    /// A rider draws the second look (and the cut materials) only while split at a gate, and is back in their own
    /// materials, drawing one look, as soon as they're out of it.
    @MainActor @Test func riderDrawsBothLooksOnlyInAGate() {
        let r = RiderNode(look: RiderNode.Look(jersey: UIColor(hex: 0xE0203A)), label: nil)
        guard r.isAuthored else { return }
        r.dress(for: [.home, .mars, .neon])
        func ghosts() -> Int {
            var n = 0
            r.root.enumerateHierarchy { node, _ in if node.name == "ghost", node.geometry != nil { n += 1 } }
            return n
        }
        func cutMaterials() -> Int {
            var n = 0
            r.root.enumerateHierarchy { node, _ in
                n += node.geometry?.materials.filter { $0.shaderModifiers?[.surface] == RiderNode.cutShader }.count ?? 0
            }
            return n
        }
        func drawn() -> Int {
            var n = 0
            r.root.enumerateHierarchy { node, _ in if node.geometry != nil, !node.isHidden { n += 1 } }
            return n
        }
        let alone = drawn()
        #expect(ghosts() == 0 && cutMaterials() == 0)
        for (b, a) in [(Realm.home, Realm.mars), (.mars, .home), (.home, .neon), (.neon, .home)] {
            r.setDressing(.split(before: b, after: a, plane: SIMD4(0, 0, -1, 0), glow: .one))
            #expect(ghosts() > 0, "\(b) → \(a): the look past the gate is drawn")
            #expect(cutMaterials() > 0, "\(b) → \(a): both looks are cut")
            r.setDressing(.whole(a))
            #expect(ghosts() == 0 && cutMaterials() == 0, "\(a): one look, in the rider's own materials")
            #expect(drawn() <= alone + 1)
        }
        r.setDressing(.whole(.home))
        #expect(drawn() == alone)
    }

    /// The neon bike's tail is lit at every level of detail, so riders behind always see it, and it's lit steadily: no lamp
    /// blinks on it. The road bike has its lamps back on the far side of the gate.
    @MainActor @Test func theNeonTailIsLitAndSteady() throws {
        let r = RiderNode(look: RiderNode.Look(jersey: UIColor(hex: 0xE0203A)), label: nil)
        guard r.isAuthored, let levels = RiderModel.levels(for: .neon) else { return }
        for (k, level) in levels.enumerated() {
            let g = try #require(level.statics), s = g.sources(for: .vertex)[0]
            let tail: [SIMD3<Float>] = s.data.withUnsafeBytes { raw in
                (0..<s.vectorCount).map { i in
                    func at(_ c: Int) -> Float { raw.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride + c * 4, as: Float.self) }
                    return SIMD3(at(0), at(1), at(2))
                }
            }.filter { $0.z > 1.030 }   // (the bars alone: the wedge ends at 1.020)
            let heights = tail.map(\.y)
            #expect(tail.count >= 8, "level \(k): no lit tail")
            #expect((heights.max() ?? 0) - (heights.min() ?? 0) > 0.07, "level \(k): the sun's too small to see")
        }
        #expect(levels.count == 3)
        r.addLights(night: 1, pool: true)
        r.dress(for: [.home, .neon])
        #expect(!r.lamps.isHidden && r.lamps.childNodes.count == 2)
        r.setDressing(.whole(.neon))
        #expect(r.lamps.isHidden)
        r.setDressing(.whole(.home))
        #expect(!r.lamps.isHidden)
    }

    /// Nothing else stands in a gate: build the roadside round each one (race and ride, with every footprint noted,
    /// as `ClashTests` does) and check nothing reaches into the gate's frame, across the road or at its feet.
    @Test(arguments: ["grandtour", "tour"])
    func nothingStandsInAGate(_ map: String) {
        for race in [true, false] {
            var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: map)
            var plan = SoloPlan()
            plan.mode = race ? .race : .justRide
            req.solo = plan
            let w = WorldModel(course: CourseGenerator.make(req, ftp: 250, mass: 80), choice: SceneryChoice())
            let gates = WarpGates.of(w)
            let roads = RouteDressing.roads(w)
            let jobs = RouteDressing.jobs(w).filter { job in
                gates.gates.contains { g in roads[job.road].id == g.line && g.s > job.a - 5 && g.s < job.b + 5 }
            }
            var all: [Footprint] = []
            for job in jobs { all += RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints ?? [] }
            for g in gates.gates {
                // Inside the tube, well in from the "WARP" arches at its mouth (one wherever the tunnel's line is within
                // a metre of its end).
                if g.inTunnel, let tf = w.velora?.tunnelFrame(SIMD2(g.pos.x, g.pos.z)) {
                    #expect(tf.toEnd >= 10, "\(map): the gate at \(Int(g.s)) m is \(tf.toEnd) m from the tunnel's end, among its arches")
                }
                let arch = WarpGateRig.arch(g)
                let gp = SIMD2(g.pos.x, g.pos.z), n = SIMD2(g.normal.x, g.normal.z), rt = SIMD2(g.right.x, g.right.z)
                // How far across the road the gate reaches (its ring, or inside it: the sheet) at heights y0…y1 above the road.
                func reach(_ y0: Float, _ y1: Float) -> Float {
                    var x: Float = 0
                    for k in 0...10 {
                        let y = y0 + (y1 - y0) * Float(k) / 10 - arch.centreUp
                        if abs(y) <= arch.radius { x = max(x, sqrt(arch.radius * arch.radius - y * y)) }
                    }
                    return x + 0.3
                }
                for f in all {
                    // The footprint's reach along the road and across it, by its own axes.
                    func extent(_ d: SIMD2<Float>) -> Float {
                        if f.circle { return f.half.x }
                        let c = cos(f.yaw), s = sin(f.yaw)
                        return f.half.x * abs(simd_dot(SIMD2(c, -s), d)) + f.half.y * abs(simd_dot(SIMD2(s, c), d))
                    }
                    let d = f.centre - gp
                    let along = abs(simd_dot(d, n)) - extent(n), across = abs(simd_dot(d, rt)) - extent(rt)
                    let y0 = max(f.y0 - g.pos.y, 0), y1 = f.y1 - g.pos.y
                    let clash = along < 0.45 && y1 > 0 && y0 < arch.centreUp + arch.radius && across < reach(y0, y1)
                    #expect(!clash, "\(map) \(race ? "race" : "ride"): \(f.system.rawValue)/\(f.kind) stands in the gate at \(Int(g.s)) m (\(along) m along, \(across) m across)")
                }
                // And nothing of the race's across the road (an arch, a power-up ring, a gantry) within a few metres.
                for sp in RaceZones.of(w).spans(road: g.line) where WarpGates.spansTheRoad(sp) && sp.s1 + 3 > g.s && sp.s0 - 3 < g.s {
                    Issue.record("\(map) \(race ? "race" : "ride"): race furniture at \(Int(sp.s0))–\(Int(sp.s1)) m (reach \(sp.reach)) by the gate at \(Int(g.s)) m")
                }
            }
            print("[gates] \(map) \(race ? "race" : "ride"): \(gates.gates.map { String(format: "%.0f", $0.s) }.joined(separator: ", ")); \(all.count) footprints near them")
        }
    }
}
