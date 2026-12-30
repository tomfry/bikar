import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Velora's landmarks stand clear of the roads, within sight of every route, inside their triangle budgets; and what
/// moves is a pure function of the clock.
@MainActor struct VeloraLandmarkTests {
    private func world(_ id: String) -> WorldModel? {
        guard let d = MapLibrary.find(id) else { return nil }
        let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: 5, mapID: d.id), ftp: 250, mass: 87)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    @Test func everyRouteSeesALandmark() throws {
        for id in ["lakeside", "eight", "trefoil", "corniche", "geant", "harbour", "highway", "grandtour", "neon", "jezero", "islands", "tour"] {
            let w = try #require(world(id), "\(id): no world")
            let plan = SetPieces.plan(w)
            if id == "lakeside" {
                #expect(plan.pieces.count >= 12, "only \(plan.pieces.count) landmarks placed: \(plan.pieces.map(\.name))")
                #expect(plan.triangles < 260_000)
                for p in plan.pieces {
                    #expect(p.triangles < 25_000, "\(p.name): \(p.triangles) triangles")
                    print("[velora] \(p.name): \(p.triangles) triangles, at (\(Int(p.origin.x)), \(Int(p.origin.y)), \(Int(p.origin.z)))")
                }
                for s in plan.spinners { #expect(s.mesh.indices.count / 3 < 2_100, "\(s.name)") }
                #expect(!plan.cableUp.isEmpty, "no cable car")
            }
            var seen: [String] = []
            for p in plan.pieces {
                let q = SIMD2(p.origin.x, p.origin.z)
                // Nothing stands on a road (the cable car strides over them on purpose; the harbour and wind farm are at sea).
                if !["cablecar", "harbour", "windfarm"].contains(p.name) {
                    #expect(w.index.nearest(q, within: 30) == nil, "\(id): \(p.name) is on a road")
                }
                var best = (d: Float.infinity, s: 0.0)
                var s = 0.0
                while s < w.route.main.length {
                    let dd = simd_distance(w.route.main.position(s), q)
                    if dd < best.d { best = (dd, s) }
                    s += 10
                }
                if best.d < 1300 {
                    seen.append(p.name)
                    print("[velora] \(id): \(p.name) is \(Int(best.d)) m from the route at \(Int(best.s)) m of \(Int(w.route.main.length))")
                }
            }
            #expect(!seen.isEmpty, "\(id): no landmark within sight of the route")
        }
    }

    @Test func lifeRunsOnTheClock() {
        // (What moves is MapLife's, from the map's life.json: MapLifeTests proves the island's.)
        let c = MapLife.Circuit(centre: .zero, radii: SIMD2(260, 120), period: 340, phase: 0.2)
        let a0 = c.pose(1_800_000_000), a1 = c.pose(1_800_000_000 + 340)
        #expect(simd_distance(a0.p, a1.p) < 2, "a circuit comes round in its period")
        #expect(abs(simd_length(a0.dir) - 1) < 1e-3)
        let t = MapLife.Track([SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(100, 0, 50)])
        #expect(t.length == 150)
        #expect(simd_distance(t.along(125).p, SIMD3(100, 0, 25)) < 0.01)
        #expect(MapLife.turn(15, period: 10, phase: 0) == 0.5)
    }
}
