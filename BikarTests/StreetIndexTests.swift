import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// London's streets index: every OSM road in the box, so the ground is tarmac where the roads run.
struct StreetIndexTests {
    @Test func syntheticStreetsAreFound() {
        let idx = StreetIndex([(line: [SIMD2<Float>(0, 0), SIMD2(100, 0)], halfWidth: 4), (line: [SIMD2<Float>(0, 50), SIMD2(0, 150)], halfWidth: 3)])
        let a = idx.nearest(SIMD2(50, 2), within: 14)
        #expect(a != nil && abs((a?.dist ?? 9) - 2) < 0.01 && a?.halfWidth == 4)
        let b = idx.nearest(SIMD2(-1, 100), within: 14)
        #expect(b != nil && abs((b?.dist ?? 9) - 1) < 0.01 && b?.halfWidth == 3)
        #expect(idx.nearest(SIMD2(500, 500), within: 14) == nil)
    }

    @Test func victoriaStreetIsTarmac() {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: "london"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        guard let city = w.city else { Issue.record("no city"); return }
        // Victoria Street east of Westminster Cathedral (on the two-way carriageway, clear of the piazza's paths):
        // not on either course, but a real street.
        guard let m = c.request.design.metres(latitude: 51.49732, longitude: -0.13675) else { Issue.record("London has no place on the Earth"); return }
        let p = w.route.world(c.request.design.unit(metres: m))
        let hit = city.streets.nearest(p, within: 14)
        print("[streets] Victoria Street probe \(String(describing: hit)); roadDist \(w.ground(p.x, p.y).roadDist)")
        #expect(hit != nil && (hit?.dist ?? 99) < (hit?.halfWidth ?? 0), "Victoria Street should be under the probe")
        let g = w.ground(p.x, p.y)
        let col = w.groundColor(g, x: p.x, z: p.y, slope: 0)
        #expect(col.x < 0.08 && col.y < 0.08, "tarmac is dark: \(col)")
    }
}
