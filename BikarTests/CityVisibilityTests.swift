import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What the buildings hide (`CityVisibility`): a street's terraces hide what's behind them, and no building hides itself.
struct CityVisibilityTests {
    private static func rect(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float) -> [SIMD2<Float>] { [[x0, z0], [x1, z0], [x1, z1], [x0, z1]] }

    /// A block wider than the 175 m cell it's drawn in, seen from the end that reaches into the next cell: its cell is seen,
    /// and one behind it, lower, isn't.
    @Test func aWideBuildingIsSeenFromTheCellItReachesInto() {
        var grid = OccluderGrid(lo: [-200, -200], hi: [900, 400])
        // From x 100 to 340: its middle, at 220, is in the second cell (175 to 350); its near end in the first. It stands
        // across the whole view that way.
        let ring = Self.rect(100, -190, 340, 390)
        grid.add(ring, top: 29)
        let bare = CityVisibility(grid: grid, cells: [(SIMD2(87.5, 87.5), 0), (SIMD2(262.5, 87.5), 30), (SIMD2(612.5, 87.5), 12)], cellSize: 175,
                                  chunks: [(SIMD2(350, 350), 30)], chunkSize: 700)
        let eye = SIMD3<Float>(60, 7, 80)
        #expect(!bare.seen(from: [eye]).cells[1], "without its overhang it hid itself")
        grid.own(ring, cell: SIMD2(1, 0), size: 175, top: 30)
        #expect(grid.cells == [SIMD2(1, 0)])
        let v = CityVisibility(grid: grid, cells: [(SIMD2(87.5, 87.5), 0), (SIMD2(262.5, 87.5), 30), (SIMD2(612.5, 87.5), 12)], cellSize: 175,
                               chunks: [(SIMD2(350, 350), 30)], chunkSize: 700)
        let seen = v.seen(from: [eye])
        #expect(seen.cells[1] && seen.chunks[0])
        #expect(!seen.cells[2], "what's behind it and lower stays hidden")
    }

    /// A building inside its own cell needs no mark.
    @Test func aBuildingInsideItsCellMarksNothing() {
        var grid = OccluderGrid(lo: [0, 0], hi: [400, 400])
        grid.own(Self.rect(20, 20, 120, 60), cell: SIMD2(0, 0), size: 175, top: 20)
        #expect(grid.overhangs.isEmpty && grid.cells.isEmpty)
    }

    /// On London's courses, from the road every 400 m: every building a ray meets with its top over the horizon so far is in
    /// a cell that's seen.
    @Test(arguments: ["london", "hydepark", "city"]) func noBuildingHidesItself(_ map: String) throws {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: map), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let city = try #require(w.city), site = try #require(Landmarks.Site.make(w))
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for b in city.buildings { for p in b.ring { lo = simd_min(lo, p); hi = simd_max(hi, p) } }
        var grid = OccluderGrid(lo: lo - SIMD2(repeating: 8), hi: hi + SIMD2(repeating: 8))
        var stood: [(ring: [SIMD2<Float>], cell: SIMD2<Int32>, top: Float)] = []
        var cells: [(centre: SIMD2<Float>, top: Float)] = []
        Landmarks.CityBuild.blocks(w, site, city, occlude: { s, cell, top in
            grid.stand(s, cell: cell, top: top)
            stood.append((s.ring, cell, top))
        }) { kit, _, centre in
            let top = ([kit.props, kit.windows] + Array(kit.textured.values)).flatMap(\.positions).reduce(-Float.infinity) { max($0, $1.y) }
            cells.append((centre, top))
        }
        let place = Dictionary(uniqueKeysWithValues: cells.enumerated().map { (SIMD2(Int32(($1.centre.x / 175).rounded(.down)), Int32(($1.centre.y / 175).rounded(.down))), $0) })
        let v = CityVisibility(grid: grid, cells: cells, cellSize: 175, chunks: [], chunkSize: 700)
        let index = PolygonIndex(stood.map { GroundPolygon($0.ring) }, cell: 40)
        let line = w.route.main
        var hidden = Set<Int>(), met = Set<Int>()
        var s = 0.0
        while s < line.length {
            let p = line.position(s)
            let eye = SIMD3(p.x, w.ground(p.x, p.y).h + CityVisibility.eyeHeight, p.y)
            let seen = v.seen(from: [eye])
            for r in stride(from: 0, to: CityVisibility.rays, by: 6) {
                let a = Float(r) / Float(CityVisibility.rays) * 2 * .pi
                let dir = SIMD2(cos(a), sin(a))
                var horizon = -Float.infinity, d = OccluderGrid.cell * 0.5
                while d < 600 {
                    let q = p + dir * d
                    let k = grid.square(q)
                    if k < 0 { break }
                    // The building on this square's middle, as the grid has it.
                    let middle = grid.origin + (SIMD2(Float(k % grid.w), Float(k / grid.w)) + SIMD2(repeating: 0.5)) * OccluderGrid.cell
                    index.forEachCandidate(middle) { j in
                        let b = stood[Int(j)]
                        guard index.polys[Int(j)].contains(middle), (b.top - eye.y) / d > horizon, let n = place[b.cell] else { return }
                        met.insert(Int(j))
                        if !seen.cells[n] { hidden.insert(Int(j)) }
                    }
                    if d > 8, grid.tops[k] > -.infinity { horizon = max(horizon, (grid.tops[k] - eye.y) / d) }
                    d += OccluderGrid.cell
                }
            }
            s += 400
        }
        print("[city visibility] \(map): \(met.count) buildings met, \(hidden.count) hidden while in view")
        #expect(met.count > 100)
        #expect(hidden.isEmpty)
    }
}
