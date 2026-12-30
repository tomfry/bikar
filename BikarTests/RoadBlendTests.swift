import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Where a road's surface changes (tarmac into a village's setts, onto a bridge's planks, a back road's gravel), the two
/// blend over `RouteDressing.roadBlend` metres rather than meeting in a line across the road.
@Suite struct RoadBlendTests {
    /// What a road vertex carries in uv.x: the band's second surface (256 × its kind), then the zone slot and surface.
    private static func code(_ u: Float) -> (other: Int, kind: Int) {
        let other = ((u + 2) / 256).rounded(.down)
        let rest = u - other * 256
        return (Int(other), Int(((rest + 2) * 0.25).rounded(.down)))
    }

    @Test func surfacesBlendWhereTheyChange() throws {
        let req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "trefoil")
        let c = CourseGenerator.make(req, ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        var changes = 0, bands = 0
        for road in RouteDressing.roads(w) where changes < 8 {
            // Where this road's surface changes, scanned every 2 m.
            var last: RoadSurface?
            var s = 0.0
            while s < road.line.length, changes < 8 {
                let p = road.frame(s).p
                let k = w.roadSurface(at: SIMD2(p.x, p.z), height: p.y)
                defer { last = k; s += 2 }
                guard let old = last, old != k, s > 40, s < road.line.length - 40 else { continue }
                changes += 1
                var ch = RouteDressing.Chunk()
                RouteDressing.surface(w, road, s - 30, s + 30, &ch)
                let m = ch.road
                // No triangle mixes two codes: a band starts and ends on rows of its own.
                for t in stride(from: 0, to: m.indices.count, by: 3) {
                    let cs = (0..<3).map { Self.code(m.uvs[Int(m.indices[t + $0])].x) }
                    #expect(cs.allSatisfy { $0.other == cs[0].other && $0.kind == cs[0].kind },
                            "road \(road.id) at \(Int(s)) m: a triangle mixes \(cs)")
                }
                // Rows partway into the next surface name two different surfaces, and all of it by the band's end.
                var blended = false
                for (i, col) in m.colors.enumerated() where col.w < 0.999 {
                    let cd = Self.code(m.uvs[i].x)
                    #expect(cd.other != cd.kind % 8, "a blending row names one surface")
                    // Its alpha runs from 1 to a half (`bandAlpha`), never near nothing: SceneKit multiplies the colour by it.
                    #expect(col.w >= 0.499)
                    #expect(max(col.x, col.y, col.z) * col.w < 1.2, "its colour once that's done is a road's")
                    if col.w < 0.505 { blended = true }
                }
                if blended { bands += 1 }
                print("[roads] road \(road.id) at \(Int(s)) m: \(old) → \(k), blended: \(blended)")
            }
        }
        print("[roads] trefoil: \(changes) changes, \(bands) blended")
        #expect(changes > 0)
        // Every change blends, but where it meets a zone's own road (none on Trefoil) or another change within metres.
        #expect(bands == changes)
    }

    /// A city street's pavement is part of the road's mesh, in the road shader's kind 5: every corner with a normal and a
    /// verge of its own (one short, and the whole road's slip by one), its flags' place across it from the kerb to the back.
    @Test func pavementsAreLaidInTheRoadsMesh() throws {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 30, seed: 7, mapID: "city"), ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let road = try #require(RouteDressing.roads(w).first), marks = RoadJunctions.of(w).marks(road.id)
        var ch = RouteDressing.Chunk()
        RouteDressing.surface(w, road, 0, 400, &ch)
        let before = ch.road.positions.count
        for s in stride(from: 0.0, to: 400, by: 2) { RouteDressing.sidewalk(&ch, road, s, s + 2, marks) }
        let m = ch.road
        #expect(m.positions.count > before + 800)
        #expect(m.normals.count == m.positions.count && m.uvs2.count == m.positions.count)
        #expect(ch.props.positions.isEmpty)
        for i in before..<m.positions.count {
            let u = m.uvs[i].x - 20
            #expect(u >= -1.1 && u <= 1.001 && Self.code(m.uvs[i].x).kind == 5)
            #expect(m.uvs[i].y >= 0 && Double(m.uvs[i].y) <= RoadPhotos.repeats + 10)
        }
    }

    /// The road's edge lines are paint by day and light by night, but in the grid country they glow all day: every corner
    /// says which, no triangle is half of each, and each one's inner corner says how far in it moves as the line narrows
    /// (`WorldShaders.lineShape`: painted ones by day and near you, glowing ones only near you at night), its outer none.
    @Test func edgeLinesArePaintedByDay() throws {
        for (map, glowing) in [("corniche", false), ("neon", true)] {
            let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 30, seed: 7, mapID: map), ftp: 250, mass: 80)
            let w = WorldModel(course: c, choice: SceneryChoice())
            let road = try #require(RouteDressing.roads(w).first)
            var painted = 0, lit = 0
            for a in stride(from: 0.0, to: min(road.line.length - 400, 4000), by: 400) {
                var ch = RouteDressing.Chunk()
                RouteDressing.surface(w, road, a, a + 400, &ch)
                let m = ch.glow
                #expect(m.normals.count == m.positions.count)
                for t in stride(from: 0, to: m.indices.count, by: 3) {
                    let glows = (0..<3).map { m.uvs[Int(m.indices[t + $0])].x > 1500 }
                    #expect(Set(glows).count == 1)
                    if glows[0] { lit += 1 } else { painted += 1 }
                }
                let inner = 0.37 - RouteDressing.lineByDay
                let odd = m.normals.filter { let n = simd_length($0); return n > 1e-6 && abs(n - inner) > 1e-4 }.count
                #expect(odd == 0, "\(map): \(odd) corners of \(m.normals.count) move by neither nothing nor \(inner) m")
                #expect(m.normals.contains { simd_length($0) > 1e-6 }, "\(map): no line narrows")
            }
            print("[lines] \(map): \(painted) painted, \(lit) glowing")
            #expect(glowing ? lit > painted : painted > lit)
        }
    }
}
