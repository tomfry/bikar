import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// At night the lamps light the road and the ground round them: their pools of light (`LightPools`) lie over what they
/// fall on, and the road faces the way it slopes (`RouteDressing.roadUp`), so up a steep climb neither the pools nor
/// your own lamp's light break up into the road's and the ground's triangles.
@Suite struct LightPoolTests {
    /// A pool as the roadside lays one: a flat square of light at `y`, `r` metres round `c`.
    private static func pool(_ c: SIMD2<Float>, y: Float, r: Float = 7.5) -> MeshData {
        var m = MeshData()
        let col = SIMD3<Float>(0.1, 0.08, 0.05)
        let a = m.vertex(SIMD3(c.x - r, y, c.y - r), col, uv: SIMD2(0, 0))
        let b = m.vertex(SIMD3(c.x + r, y, c.y - r), col, uv: SIMD2(1, 0))
        let cc = m.vertex(SIMD3(c.x - r, y, c.y + r), col, uv: SIMD2(0, 1))
        let d = m.vertex(SIMD3(c.x + r, y, c.y + r), col, uv: SIMD2(1, 1))
        m.quad(a, b, cc, d)
        return m
    }

    /// The lowest a laid pool comes to the surface under it, and the highest it stands over it, sampled across every
    /// triangle (5 × 5 points of each, their corners and edges too).
    private static func clearance(_ m: MeshData, _ top: (Float, Float) -> Float) -> (low: Float, high: Float) {
        var low = Float.greatestFiniteMagnitude, high = -low
        for t in stride(from: 0, to: m.indices.count, by: 3) {
            let p = (0..<3).map { m.positions[Int(m.indices[t + $0])] }
            for i in 0...4 {
                for j in 0...(4 - i) {
                    let u = Float(i) / 4, v = Float(j) / 4
                    let q = p[0] + (p[1] - p[0]) * u + (p[2] - p[0]) * v
                    let gap = q.y - top(q.x, q.z)
                    low = min(low, gap); high = max(high, gap)
                }
            }
        }
        return (low, high)
    }

    @Test func aLevelPoolStaysOneQuad() {
        let laid = LightPools.lay(Self.pool(SIMD2(10, 20), y: 3.06)) { _, _ in 3 }
        #expect(laid.indices.count == 6)
        #expect(laid.positions.allSatisfy { abs($0.y - 3.06) < 1e-4 })
    }

    @Test func aPoolUpASteadyClimbLiesOnItAsOneQuad() {
        // 21.6 % as drawn (a 10.8 % climb), rising to the north (−z).
        let top: (Float, Float) -> Float = { _, z in -z * 0.216 }
        let laid = LightPools.lay(Self.pool(SIMD2(0, 0), y: 0.06)) { top($0, $1) }
        #expect(laid.indices.count == 6)
        let c = Self.clearance(laid, top)
        #expect(abs(c.low - LightPools.lift) < 1e-3 && abs(c.high - LightPools.lift) < 1e-3, "\(c)")
    }

    @Test func aPoolOverTheKerbFollowsTheRoadAndTheBank() {
        // A climb (as above), its road's edge 3.7 m east of the lamp (between the cells' corners); past the edge the
        // ground drops 0.18 m under the verge and then rises in a bank, 0.4 m a metre, from 5 m out.
        let top: (Float, Float) -> Float = { x, z in
            let road = -z * 0.216
            let out = x - 3.7
            if out <= 0 { return road }
            let verge = road - 0.18 * min(out / LightPools.verge, 1)
            return verge + max(out - 5, 0) * 0.4
        }
        let laid = LightPools.lay(Self.pool(SIMD2(0, 0), y: 0.06)) { top($0, $1) }
        #expect(laid.indices.count > 6)
        let c = Self.clearance(laid, top)
        // Never under the road or the ground (some of the lift may go at the kerb's edge), and nowhere far over them.
        #expect(c.low > 0.015, "\(c)")
        #expect(c.high < 0.35, "\(c)")
        // The picture's middle still at the lamp's foot.
        let mid = laid.positions.indices.min { simd_length(laid.uvs[$0] - 0.5) < simd_length(laid.uvs[$1] - 0.5) }!
        #expect(simd_distance(SIMD2(laid.positions[mid].x, laid.positions[mid].z), SIMD2(0, 0)) < 0.01)
    }

    @Test func lightOffAnEdgeDoesNotHangInTheAir() {
        // A deck ending 2 m east of the lamp, with nothing under it for 10 m.
        let top: (Float, Float) -> Float = { x, _ in x <= 2 ? 0 : -10 }
        let laid = LightPools.lay(Self.pool(SIMD2(0, 0), y: 0.06)) { top($0, $1) }
        for t in stride(from: 0, to: laid.indices.count, by: 3) {
            let p = (0..<3).map { laid.positions[Int(laid.indices[t + $0])] }
            let n = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]))
            #expect(abs(n.y) >= 0.5, "a pool's triangle stands upright: \(p)")
        }
    }

    @Test func beamsAndRaisedPoolsAreKept() {
        // An upright quad (a beam) and a pool on a floor 4 m over the ground.
        var m = MeshData()
        let col = SIMD3<Float>(0.2, 0.2, 0.2)
        let a = m.vertex(SIMD3(0, 0, 0), col), b = m.vertex(SIMD3(1, 0, 0), col)
        let c = m.vertex(SIMD3(0, 6, 0), col), d = m.vertex(SIMD3(1, 6, 0), col)
        m.quad(a, b, c, d)
        m.append(Self.pool(SIMD2(30, 0), y: 4.06))
        let laid = LightPools.lay(m) { _, z in -z * 0.216 }
        // The same triangles, corner for corner.
        #expect(laid.indices.map { laid.positions[Int($0)] } == m.indices.map { m.positions[Int($0)] })
    }

    /// The ground's height where the nearest terrain tiles draw it (`TerrainStreamer`: the ground every 6 m, each cell
    /// two triangles, the diagonal alternating).
    private static func drawnGround(_ w: WorldModel, _ x: Float, _ z: Float) -> Float {
        let sp: Float = 6
        let i = (x / sp).rounded(.down), j = (z / sp).rounded(.down)
        let u = x / sp - i, v = z / sp - j
        let a = w.ground(i * sp, j * sp).h, b = w.ground((i + 1) * sp, j * sp).h
        let c = w.ground(i * sp, (j + 1) * sp).h, d = w.ground((i + 1) * sp, (j + 1) * sp).h
        if (Int(i) + Int(j)) % 2 == 0 {
            // Triangles a, c, b and b, c, d: the diagonal b–c.
            return u + v <= 1 ? a + (b - a) * u + (c - a) * v : d + (c - d) * (1 - u) + (b - d) * (1 - v)
        }
        // Triangles a, c, d and a, d, b: the diagonal a–d.
        return v >= u ? a + (d - c) * u + (c - a) * v : a + (b - a) * u + (d - b) * v
    }

    /// Up the Col du Géant (21.6 % as drawn): the ground beside the road rises with it smoothly, with no step each time
    /// another 5 m of the road below comes within reach (`RoadIndex.lowestPass`), and the ground the tiles draw stays
    /// under the road, round its hairpins too.
    @Test func theGroundBesideASteepRoadHasNoSteps() throws {
        let req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "geant")
        let c = CourseGenerator.make(req, ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let road = try #require(RouteDressing.roads(w).first)
        var worstStep: Float = 0, worstPoke = -Float.greatestFiniteMagnitude
        var stepAt = (s: 0.0, across: Float(0)), pokeAt = (s: 0.0, across: Float(0))
        var s = 1000.0
        while s < 2600 {
            let f = road.frame(s), g = road.frame(s + 0.25)
            // On the steady climb below the first hairpin, wherever the nearest road moves on with the point (inside a
            // bend the ground meets whichever piece of the road is nearer, and can step where that changes).
            if s > 1200, s < 1800 {
                for across: Float in [8, 11.4, 16, -8, -11.4, -16] {
                    let p = SIMD2(f.p.x, f.p.z) + f.r * across, q = SIMD2(g.p.x, g.p.z) + g.r * across
                    guard let hp = w.index.nearest(p, within: 40), let hq = w.index.nearest(q, within: 40),
                          hp.line == hq.line, abs(hq.s - hp.s - 0.25) < 0.2 else { continue }
                    let step = abs(w.ground(q.x, q.y).h - w.ground(p.x, p.y).h)
                    if step > worstStep { worstStep = step; stepAt = (s, across) }
                }
            }
            for across in stride(from: Float(-4.5), through: 4.5, by: 1.5) {
                let p = SIMD2(f.p.x, f.p.z) + f.r * across
                guard let hit = w.index.nearest(p, within: RouteMap.halfWidth) else { continue }
                let poke = Self.drawnGround(w, p.x, p.y) - hit.height
                if poke > worstPoke { worstPoke = poke; pokeAt = (s, across) }
            }
            s += 0.25
        }
        print("[ground] worst step beside the road \(worstStep) m at \(stepAt); the drawn ground at most \(worstPoke) m from the road's surface, at \(pokeAt)")
        // Along the road the ground rises with it, about a twentieth of a metre a quarter-metre: a step is anything more
        // than twice that.
        #expect(worstStep < 0.12)
        #expect(worstPoke < -0.02, "the ground shows through the road")
    }

    /// Up the Col du Géant's steepest stretch: a street lamp's pool lies on the road and the ground round it, and the
    /// road's rows face up its slope.
    @Test func onASteepClimbThePoolsAndTheRoadFollowTheSlope() throws {
        let req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "geant")
        let c = CourseGenerator.make(req, ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let road = try #require(RouteDressing.roads(w).first)
        var steepest = (s: 0.0, grade: Float(0))
        var s = 200.0
        while s < min(road.line.length - 200, 6000) {
            let g = (road.line.point(s + 10).y - road.line.point(s - 10).y) / 20
            if abs(g) > abs(steepest.grade) { steepest = (s, g) }
            s += 10
        }
        print("[pools] steepest drawn grade \(steepest.grade * 100)% at \(Int(steepest.s)) m")
        #expect(abs(steepest.grade) > 0.15)

        // The road's rows face up their slope: square to the road along it, as well as across it.
        var ch = RouteDressing.Chunk()
        RouteDressing.surface(w, road, steepest.s - 40, steepest.s + 40, &ch)
        #expect(ch.road.normals.count == ch.road.positions.count)
        let f = road.frame(steepest.s)
        let along = simd_normalize(road.line.point(steepest.s + 2.5) - road.line.point(steepest.s - 2.5))
        let nearest = ch.road.positions.indices.min { simd_distance(ch.road.positions[$0], f.p) < simd_distance(ch.road.positions[$1], f.p) }!
        let n = ch.road.normals[nearest]
        #expect(abs(simd_dot(n, along)) < 0.05 && n.y > 0.9, "the road's up \(n) against its way \(along)")
        #expect(abs(n.y - 1) > 0.005, "a steep road faces straight up")

        // A street lamp there: its pool on the road and the verge, never in them.
        var lit = RouteDressing.Chunk()
        RouteDressing.lamp(&lit, f, side: 1, try #require(Furniture.book.lamps[.village]))
        let flat = lit.pools
        let laid = LightPools.lay(flat, on: w)
        let top: (Float, Float) -> Float = { LightPools.surface(w, $0, $1) }
        let before = Self.clearance(flat, top), after = Self.clearance(laid, top)
        print("[pools] laid flat: \(before.low)…\(before.high) m over the surface; laid on it: \(after.low)…\(after.high) m")
        #expect(before.low < -0.5, "the flat pool wasn't cut by the climb")
        #expect(after.low > 0.01, "\(after)")
        #expect(after.high < 0.4, "\(after)")
    }
}
