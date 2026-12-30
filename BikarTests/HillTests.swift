import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The hills' ledges, steps and drifts (`HillLedges`, `Hills.Steps`, `HillDrifts`): what they add to the ground, that the
/// level drawing none of them draws no more triangles than bare ground, and that nothing the ride reads has moved.
@MainActor @Suite(.serialized) struct HillTests {
    private static func world(_ map: String) -> WorldModel {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 30, seed: 9, mapID: map), ftp: 250, mass: 80)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    private static func count(_ g: GeometryBox?) -> Int { g?.geometry.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0 }

    /// The triangles of every tile round a spot, ground and what stands on it, at one of the hills' levels.
    private static func round(_ w: WorldModel, _ s: Double, lod: Int, reach: Float, level: (coarser: Int?, drifts: Float)) -> (ground: Int, props: Int, ms: Double) {
        let p = w.route.main.position(s), size = TileKey(i: 0, j: 0, level: Int8(lod)).size
        var out = (ground: 0, props: 0, ms: 0.0)
        let m = Int32((reach / size).rounded(.up)), i0 = Int32((p.x / size).rounded(.down)), j0 = Int32((p.y / size).rounded(.down))
        for j in -m...m {
            for i in -m...m {
                let key = TileKey(i: i0 + i, j: j0 + j, level: Int8(lod))
                guard simd_distance(key.origin + SIMD2(repeating: size / 2), p) < reach else { continue }
                let t0 = Date()
                let t = Hills.$forced.withValue(level) { TileBuilder.build(w, key, lod: lod, props: lod < 2) }
                out.ms += Date().timeIntervalSince(t0) * 1000
                out.ground += count(t.groundGeo); out.props += count(t.propsGeo) + count(t.foliageGeo) + count(t.quietPropsGeo) + count(t.quietFoliageGeo)
            }
        }
        return out
    }

    @Test func whatTheHillsAdd() {
        for (map, s) in [("geant", 5000.0), ("corniche", 6000), ("highway", 1820)] {
            let w = Self.world(map)
            for (lod, reach) in [(0, Float(430)), (1, 980)] {
                let bare = Self.round(w, s, lod: lod, reach: reach, level: (9, 0)), full = Self.round(w, s, lod: lod, reach: reach, level: (0, 1))
                let balanced = Self.round(w, s, lod: lod, reach: reach, level: (1, 0.5)), smooth = Self.round(w, s, lod: lod, reach: reach, level: (nil, 0))
                print("[hills] \(map) level \(lod) within \(Int(reach)) m: bare \(bare.ground) ground \(bare.props) standing, \(Int(bare.ms)) ms; "
                    + "full +\(full.ground - bare.ground) +\(full.props - bare.props), \(Int(full.ms)) ms; "
                    + "balanced +\(balanced.ground - bare.ground) +\(balanced.props - bare.props); smooth \(Int(smooth.ms)) ms")
                // (Nor has it the finer cells at a sheer bank's foot, which `bare` has.)
                #expect(smooth.ground <= bare.ground && smooth.props == bare.props, "\(map): the smooth level's steps are its own vertices")
                #expect(balanced.ground - bare.ground <= full.ground - bare.ground)
                // Seen a quarter at a time: a few tens of thousands at most in a view.
                #expect(full.ground + full.props - bare.ground - bare.props < 260_000, "\(map) level \(lod)")
            }
        }
    }

    /// Nothing throws a shadow down a slope the sun comes over: it would be drawn out to a streak. On the flat things do.
    @Test func aShadowThatWouldRunDownTheHillIsNotThrown() {
        let w = Self.world("geant"), sun = w.atmosphere.sunDir, size: Float = 12
        let p = w.route.main.position(5000)
        var steep = 0, streaked = 0, flat = 0, spared = 0
        for j in -30...30 {
            for i in -30...30 {
                let x = p.x + Float(i) * size, z = p.y + Float(j) * size
                func h(_ x: Float, _ z: Float) -> Float { w.ground(x, z).h }
                let up = SIMD2(h(x + 4, z) - h(x - 4, z), h(x, z + 4) - h(x, z - 4)) / 8
                let facing = simd_dot(simd_normalize(SIMD3(-up.x, 1, -up.y)), sun), streaks = Hills.streaks(w, SIMD3(x, h(x, z), z), up: up)
                if facing < 0 { steep += 1; streaked += streaks ? 1 : 0 }
                if simd_length(up) < 0.08, facing > sun.y * 0.9 { flat += 1; spared += streaks ? 0 : 1 }
            }
        }
        print("[hills] \(streaked) of \(steep) turned from the sun throw no shadow; \(spared) of \(flat) on the flat do")
        #expect(steep > 20 && streaked == steep)
        #expect(flat == 0 || Double(spared) > Double(flat) * 0.4)
    }

    @Test func theStepsKeepToTheSlope() {
        guard let book = Hills.book(Self.world("geant"))?.ledges else { Issue.record("no hills.json"); return }
        let steps = Hills.Steps(book: book, seed: 7)
        // Nothing by a road or on a gentle slope, and never up or down by more than a bed.
        #expect(steps.step(.zero, h: 100, fall: 2, slope: 0.6, roadDist: book.clear - 1, footprint: 6) == nil)
        #expect(steps.step(.zero, h: 100, fall: 0.3, slope: 0.1, roadDist: 300, footprint: 6) == nil)
        for h in stride(from: Float(0), to: 400, by: 3) {
            guard let s = steps.step(SIMD2(40, 90), h: h, fall: 2, slope: 0.55, roadDist: 300, footprint: 6) else { continue }
            #expect(abs(s.lift) < book.bed && s.turn > 0 && s.shade > 0.4)
        }
    }

    /// A sheer wall beside a road has ledges too, but none stands out over the road.
    @Test func aRoadsideWallsLedgesKeepOffTheRoad() {
        guard let book = Hills.book(Self.world("geant"))?.ledges else { Issue.record("no hills.json"); return }
        // The road at x 0, and a wall rising to the east from 12 m off.
        func h(_ p: SIMD2<Float>) -> Float { max(p.x - 12, 0) * 2.4 }
        var m = MeshData()
        HillLedges.lay(book, lo: .zero, size: 192, sp: 6, lod: 0, seed: 5, on: .init(
            surface: h, slope: { $0.x > 12 ? 0.62 : 0 }, open: { p, _ in p.x > book.near }, room: { $0.x - book.near },
            look: { _, _ in (.one, .zero) }, sun: { _ in 1 }), into: &m)
        #expect(m.indices.count > 300)
        #expect((m.positions.map(\.x).min() ?? 0) > RouteMap.halfWidth + 4)
    }
}
