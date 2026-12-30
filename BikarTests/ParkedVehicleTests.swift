import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Every parked car, van, tractor and scooter of Bikar's own maps stands with its wheels on the ground: none sunk in a bank,
/// none hanging off one.
struct ParkedVehicleTests {
    static let routes = BuiltInPacks.designs.map(\.id)

    @Test(arguments: routes)
    func wheelsStandOnTheGround(_ id: String) throws {
        let w = WorldModel(course: CourseGenerator.make(CourseRequest(type: .flat, durationMin: 30, seed: 7, mapID: id), ftp: 250, mass: 87), choice: SceneryChoice())
        guard let content = RoadsideScenes.content(w) else { return }
        let drawn = Landmarks.CityBuild.DrawnGround(w), ground: (Float, Float) -> Float = { drawn.at(SIMD2($0, $1)) }
        var worst: [(Float, String)] = [], count = 0
        func look(_ ref: String, _ t: simd_float4x4, _ what: String) {
            let g = SlopeSeating.gaps(ref, t, ground: ground), most = max(g.sunk, g.off)
            count += 1
            if most > 0.1 { worst.append((most, "\(what) \(ref) sunk \(g.sunk) off \(g.off) at \(Int(t.columns.3.x)), \(Int(t.columns.3.z))")) }
        }
        for site in RoadsideScenes.plan(w).sites {
            let cs = cos(site.yaw), sn = sin(site.yaw)
            for p in content.scenes[site.scene]?.pieces ?? [] where p.slope {
                let lx = Float(p.at.x), lz = Float(p.at.y), ref = RoadsideScenes.ref(p.model, content)
                let q = site.p + SIMD2(lx * cs + lz * sn, lz * cs - lx * sn)
                look(ref, SlopeSeating.lean(ref, at: q, yaw: site.yaw - Float(p.yaw * .pi / 180), scale: Float(p.scale), lift: 0, ground: ground), site.kind)
            }
        }
        print("[parked] \(id): \(count) vehicles, \(RoadsideScenes.plan(w).sites.count) scenes; out: \(worst.count)")
        for x in worst.sorted(by: { $0.0 > $1.0 }).prefix(8) { print("[parked]   \(x.1)") }
        #expect(worst.isEmpty)
    }

    /// Those parked by rule along the roads (a village's cars and trailers, a city's buses and cabs, the camps' pickups, Mars's
    /// buggies), by the ground they take.
    @Test(arguments: routes)
    func theStreetsVehiclesStandOnTheGround(_ id: String) {
        let w = ClashTests.world(id, race: true)
        let jobs = ClashTests.sample(w), box = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            box.withLock { $0 += (ch.footprints ?? []).filter { Footprint.vehicles.contains($0.kind) } }
        }
        let drawn = Landmarks.CityBuild.DrawnGround(w), roads = RouteDressing.roads(w)
        var by: [String: (n: Int, sunk: Float, off: Float, out: Int)] = [:], worst: [(Float, String)] = []
        for f in box.withLock({ $0 }) {
            // What's laid over the ground there: a city's raised pavement, a quay's paving.
            var paved: Float?
            if let near = w.index.nearest(f.centre, within: 9), let road = roads.first(where: { $0.id == near.line }) {
                let lift = RouteDressing.pavementLift(w, road, Double(near.s)), y = near.height
                if lift > 0 { paved = y + RouteDressing.pavementHeight }
                if abs(f.y0 - y - 0.35) < 0.08 { paved = y + 0.35 }
            }
            // The wheels' ground against a plane through the vehicle's base, pitched to the ground's rise along it.
            let h = f.circle ? SIMD2<Float>(0.8, 1.3) : f.half * SIMD2(0.8, 0.62), c = cos(f.yaw), s = sin(f.yaw)
            func g(_ x: Float, _ z: Float) -> Float { paved ?? drawn.at(f.centre + SIMD2(x * c + z * s, z * c - x * s)) }
            let a = g(-h.x, -h.y), b = g(h.x, -h.y), d = g(-h.x, h.y), e = g(h.x, h.y), pitch = (d + e - a - b) / 4
            let up = [a + pitch, b + pitch, d - pitch, e - pitch].map { f.y0 - $0 }
            let sunk = max(-(up.min() ?? 0), 0), off = max(up.max() ?? 0, 0), k = "\(f.system) \(f.kind)"
            var t = by[k] ?? (0, 0, 0, 0)
            t = (t.n + 1, max(t.sunk, sunk), max(t.off, off), t.out + (max(sunk, off) > 0.15 ? 1 : 0))
            by[k] = t
            // (The big rover's wheels stand each on its own ground.)
            if max(sunk, off) > 0.15, !(f.kind == "rover" && f.half.x > 1.2) { worst.append((max(sunk, off), "\(k) sunk \(sunk) off \(off) at \(Int(f.centre.x)), \(Int(f.centre.y))")) }
        }
        for (k, t) in by.sorted(by: { $0.key < $1.key }) { print("[streets] \(id): \(k) \(t.n), sunk to \(t.sunk), off to \(t.off), out \(t.out)") }
        for x in worst.sorted(by: { $0.0 > $1.0 }).prefix(6) { print("[streets]   \(x.1)") }
        // (A few centimetres of a wide one's lean isn't in the ground it takes.)
        #expect(worst.allSatisfy { $0.0 < 0.2 }, "\(id): \(worst.map(\.1).prefix(6))")
    }
}
