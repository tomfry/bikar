import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The rows of trees a map plants along its roads (`RouteDressing.avenues`): Velora's palms.
@Suite(.serialized)
struct AvenueTests {
    private static func planted(_ map: String, every n: Int = 1) -> (copies: [SIMD3<Float>], triangles: Int, metres: Double, world: WorldModel) {
        let w = FenceRunTests.world(map)
        var at: [SIMD3<Float>] = [], metres = 0.0
        let roads = RouteDressing.roads(w)
        for (i, job) in RouteDressing.jobs(w).enumerated() where i % n == 0 {
            var ch = RouteDressing.Chunk()
            RouteDressing.avenues(&ch, w, roads[job.road], job.a, job.b)
            at += ch.furniture.map(\.at)
            metres += job.b - job.a
        }
        let far = ModelLibrary.model("base:palm-tall", exactly: .far)?.triangles ?? 0
        return (at, far, metres, w)
    }

    /// Palms line the coast road, on dry ground clear of every carriageway, near the sea or in a town that has them.
    @Test func palmsLineTheCoastRoad() throws {
        let (at, triangles, metres, w) = Self.planted("corniche")
        for map in ["corniche", "harbour", "islands"] {
            // Where they are along the course's own road, for the pictures.
            let (at, _, _, w) = Self.planted(map)
            var kms: [Int: Int] = [:]
            for p in at {
                if let hit = w.index.nearest(SIMD2(p.x, p.z), within: 12), hit.line == -1 { kms[Int(hit.s / 250), default: 0] += 1 }
            }
            print("[avenues] \(map), palms every 250 m: \(kms.sorted { $0.key < $1.key }.map { "\($0.key * 250):\($0.value)" }.joined(separator: " "))")
        }
        print("[avenues] corniche: \(at.count) palms in \(Int(metres / 1000)) km, \(triangles) triangles each far off")
        #expect(at.count > 100, "only \(at.count) palms on \(Int(metres)) m of road")
        #expect(triangles > 0 && triangles <= 150)
        // No more triangles than 27 palms a km at 469 each.
        #expect(Double(at.count * triangles) / (metres / 1000) < 12_700)
        for p in at {
            let q = SIMD2(p.x, p.z)
            #expect(w.shoreDistance(q, limit: 320) < 230 || w.inVillage(q) || w.dominant(w.ground(q.x, q.y).weights) == .desert, "a palm away from the coast at \(q)")
            #expect(p.y > (w.waterLevel ?? -1000), "a palm in the sea at \(q)")
        }
        for road in RouteDressing.roads(w) {
            for p in at where road.line.length > 0 {
                var s = 0.0, least = Float.infinity
                while s < road.line.length { least = min(least, simd_distance(road.line.position(s), SIMD2(p.x, p.z))); s += 6 }
                #expect(least > RouteMap.halfWidth + 0.5, "a palm on a road at \(p)")
            }
        }
    }

    /// None in the cities built from data, which ask for none.
    @Test(arguments: ["hydepark", "richmond"]) func nowhereElse(_ map: String) {
        #expect(Self.planted(map).copies.isEmpty)
    }

    /// Nor in the mountains, the forest, the Neon Quarter or on Mars: every palm stands by the sea, in a town or in the desert.
    @Test(arguments: ["trefoil", "jezero"]) func noneInTheForest(_ map: String) {
        let (at, _, _, w) = Self.planted(map)
        for p in at {
            let country = w.dominant(w.ground(p.x, p.z).weights)
            #expect(country != .forest && country != .alpine && country != .snow && country != .mars && country != .grid || w.inVillage(SIMD2(p.x, p.z)), "a palm in \(country) at \(p)")
        }
    }
}
