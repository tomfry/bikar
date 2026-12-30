import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld
@testable import BikarCore

/// The meadows: grass and wild flowers on the countryside's grass (its pastures and hay meadows, the grass margins of its
/// fields and its verges) and in parkland.
@Suite(.serialized)
struct MeadowTests {
    /// The meadows' grass is cards of the grasses' picture (kind 8), each card one weight in the wind: it's packed over the
    /// picture's place, so a card whose corners differ would run through the picture many times over.
    @Test @MainActor func theGrassIsCardsOfItsPicture() throws {
        for name in ["meadow-grass", "meadow-grass-tall", "meadow-grass-dry", "sage"] {
            let model = try #require(ModelLibrary.model("base:" + name, exactly: .near), "no \(name)")
            let m = model.merged
            #expect(!m.indices.isEmpty && m.uvs.allSatisfy { $0.y >= 8 && $0.y < 9 }, "\(name) isn't all grass cards")
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let weights = Set((0..<3).map { Int((m.uvs[Int(m.indices[t + $0])].y - 8) * 16) })
                #expect(weights.count == 1, "\(name): a card of \(weights)")
            }
        }
        // Both pictures in the one texture, the grasses' under the leaves'.
        let t = try #require(LeafPicture.texture(side: 512))
        #expect(t.width == 512 && t.height == 1024)
    }

    /// Where each route runs beside a meadow for 150 m or more (TEST_RUNNER_MEADOW_SPOTS=1): the places to take
    /// screenshots.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEADOW_SPOTS"] != nil, "a report, run when asked for")) func spots() {
        for id in ["lakeside", "trefoil", "orchard", "saddle", "terrace", "corona", "geant", "bianca", "harbour", "corniche"] {
            let w = ClashTests.world(id, race: true)
            let line = w.route.main
            var run: (s0: Double, side: Float)?
            var found: [String] = []
            var s = 0.0
            while s < line.length, found.count < 4 {
                let f = line.point(s), r = line.right(s)
                var meadow: Float?
                for side: Float in [-1, 1] {
                    let q = SIMD2(f.x, f.z) + r * side * 14
                    let g = w.ground(q.x, q.y)
                    if g.weights[Biome.village.rawValue] > 0.6, [.pasture, .hay].contains(w.fieldPlot(q.x, q.y).crop) { meadow = side }
                }
                if let m = meadow { if run == nil { run = (s, m) } } else if let r = run {
                    if s - r.s0 >= 150 { found.append("\(Int(r.s0))-\(Int(s)) m (\(String(format: "%.3f", r.s0 / line.length))) side \(Int(r.side))") }
                    run = nil
                }
                s += 25
            }
            print("[meadow] \(id) (\(Int(line.length)) m): \(found.joined(separator: "; "))")
        }
    }
}
