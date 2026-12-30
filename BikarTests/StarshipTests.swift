import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

// (The starship's launch is life.json's timeline: MapLifeTests.theLaunchRunsAsItDid checks its pad on every map with
// one, and its cycle.)

/// Rocks off the coast: the Corniche and the Tour pass a few clusters of sea stacks, not dozens.
@MainActor struct SeaStackTests {
    @Test func aFewClustersAlongTheCoastRoads() {
        for id in ["corniche", "tour"] {
            guard let d = MapLibrary.find(id) else { continue }
            let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: 5, mapID: d.id), ftp: 250, mass: 87)
            let w = WorldModel(course: c, choice: SceneryChoice())
            guard !w.coastlines.isEmpty else { continue }
            var rng = SeededRNG(seed: 3)
            var at: [Int] = []
            var last = -2000.0
            var s = 0.0
            while s < w.route.main.length {
                let stretch = Int(s / 1400)
                if Int(s) % 1400 < 600, s - last > 1400, (stretch &* 7919 &+ -1 &* 31) % 3 != 0 {
                    var ch = RouteDressing.Chunk()
                    let f = (w.route.main.point(s), w.route.main.direction(s), w.route.main.right(s))
                    if RouteDressing.seaStacks(&ch, w, f, rng: &rng) { at.append(Int(s)); last = s }
                }
                s += 40
            }
            print("[stacks] \(id): \(at.count) clusters at \(at) m")
            #expect(!at.isEmpty && at.count < Int(w.route.main.length / 1400) + 1, "\(id)")
        }
    }
}
