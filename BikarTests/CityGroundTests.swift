import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A real city's buildings and streets on the ground as the terrain draws it (`Landmarks.CityBuild.DrawnGround`): no
/// building in the air, no row of windows running into the ground, and the streets laid on the ground and joined up to
/// the road you ride, on London's City Loop (the towers on Leadenhall Street, the slopes down to the river) and the
/// Clapham Common Loop (its houses and terraces).
struct CityGroundTests {
    private static func world(_ map: String) -> WorldModel {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: map), ftp: 250, mass: 87)
        return WorldModel(course: c, choice: SceneryChoice())
    }
    private static let city = world("city")
    private static let clapham = world("clapham")

    /// Every footprint the city raises stands on the drawn ground: its walls reach down below the lowest ground along
    /// them; a raised part (`minHeight`) with nothing under it comes down to the ground unless it bridges something.
    @Test(arguments: ["city", "clapham"]) func nothingStandsInTheAir(_ map: String) throws {
        let w = map == "city" ? Self.city : Self.clapham
        let city = try #require(w.city)
        let site = try #require(Landmarks.Site.make(w))
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var a = 0, b = 0, grounded = 0
        let standing = Landmarks.CityBuild.standing(w, site, city, clip: nil, drawn: drawn, inLandmark: &a, inRect: &b, grounded: &grounded)
        #expect(standing.count > 1000)
        var floating = 0, worst: Float = 0
        var stillRaised = 0
        for s in standing {
            let g = drawn.along(s.ring)
            #expect(s.low <= g.low + 0.001 && s.high >= g.high - 0.001)
            guard s.building.minHeight == 0 else { stillRaised += 1; continue }
            // The walls' foot, as `building`, `house`, `terraceBlock`, `church` and `shopExtension` start them.
            let foot = s.low - Landmarks.CityBuild.footing
            // Every metre round the walls, the drawn ground is above it.
            for i in s.ring.indices {
                let p = s.ring[i], q = s.ring[(i + 1) % s.ring.count]
                let n = max(1, Int(simd_distance(p, q).rounded(.up)))
                for k in 0...n {
                    let gap = foot - drawn.at(p + (q - p) * (Float(k) / Float(n)))
                    if gap > 0.001 { floating += 1; worst = max(worst, gap) }
                }
            }
        }
        print("[city ground] \(map): \(standing.count) footprints, \(grounded) raised parts brought down, \(stillRaised) still raised; \(floating) wall points over the ground, worst \(worst) m")
        #expect(floating == 0, "walls stopping \(worst) m over the ground")
        if map == "city" {
            // The City's towers the map has without their podiums (Leadenhall Street, Bishopsgate) stand on the ground.
            #expect(grounded >= 10)
        }
    }

    @Test func windowsEndAtWholeBaysAndSkipNarrowReturns() throws {
        // Non-integral dimensions, with two returns too thin to fit a window.
        let ring: [SIMD2<Float>] = [[0, 0], [8.3, 0], [8.3, 0.8], [0, 0.8]]
        var kit = Landmarks.Kit()
        Landmarks.CityBuild.walls(&kit, ring, y0: 0, y1: 8.8, windows: true, tint: SIMD3(repeating: 1), hash: 255)
        let uv = kit.windows.uvs
        try #require(uv.count == 8)
        #expect(kit.props.positions.count == 8)
        let cells = Float(RetroTextures.windowCells)
        for i in [0, 4] {
            #expect((uv[i + 1].x - uv[i].x) * cells == 4)
            #expect((uv[i].y - uv[i + 2].y) * cells == 3)
        }
        var box = MeshData()
        Landmarks.facade(&box, .zero, [8.3, 8.8, 6.5], tint: SIMD3(repeating: 1), seed: 255)
        #expect(box.uvs.count == 16)
        for point in uv + box.uvs {
            let edge = point * cells
            #expect(edge.x == edge.x.rounded() && edge.y == edge.y.rounded())
        }
    }

    /// A building's rows of windows stop at the last whole storey above the highest ground along each wall: no window
    /// quad reaches under the drawn ground anywhere along its foot.
    @Test(arguments: ["city", "clapham"]) func windowsStandAboveTheGround(_ map: String) throws {
        let w = map == "city" ? Self.city : Self.clapham
        let city = try #require(w.city)
        let site = try #require(Landmarks.Site.make(w))
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var kit = Landmarks.Kit()
        let t0 = Date()
        Landmarks.CityBuild.blocks(w, site, city) { k, _, _ in
            kit.windows.append(k.windows)
        }
        print("[city ground] \(map): buildings built in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        // `walls` lays each wall's windows as one quad: its foot from the first vertex to the second.
        let pos = kit.windows.positions
        #expect(pos.count > 4000)
        var buried = 0, quads = 0, worst: Float = 0
        var i = 0
        while i + 3 < pos.count {
            let a = pos[i], b = pos[i + 1]
            i += 4
            guard abs(a.y - b.y) < 0.001 else { continue }
            quads += 1
            let g = drawn.along(SIMD2(a.x, a.z), SIMD2(b.x, b.z)).high
            if a.y < g - 0.02 { buried += 1; worst = max(worst, g - a.y) }
        }
        print("[city ground] \(map): \(quads) walls of windows, \(buried) with their foot under the ground (worst \(worst) m)")
        #expect(buried == 0, "\(buried) walls' windows run \(worst) m into the ground")
    }

    /// The streets are drawn on the ground, not under it, and run on to the kerb of the road you ride.
    @Test(arguments: ["city", "clapham"]) func streetsLieOnTheGroundAndMeetTheRoad(_ map: String) throws {
        let w = map == "city" ? Self.city : Self.clapham
        let city = try #require(w.city)
        let site = try #require(Landmarks.Site.make(w))
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var props = MeshData()
        let t0 = Date()
        Landmarks.CityBuild.streets(w, city, site.look) { k, _ in props.append(k.props) }
        print("[city ground] \(map): streets built in \(Int(Date().timeIntervalSince(t0) * 1000)) ms, \(props.positions.count) vertices")
        let pos = props.positions
        #expect(pos.count > 10_000)
        // Every corner of the tarmac and kerb pieces, the middles of their sides and their middles: above the drawn ground.
        var under = 0, points = 0, worst: Float = 0
        let idx = props.indices
        var i = 0
        while i + 2 < idx.count {
            let t = [pos[Int(idx[i])], pos[Int(idx[i + 1])], pos[Int(idx[i + 2])]]
            i += 3
            for (u, v) in [(1, 0), (0, 1), (0, 0), (0.5, 0.5), (0.5, 0), (0, 0.5), (0.34, 0.33)] as [(Float, Float)] {
                let p = t[0] * u + t[1] * v + t[2] * (1 - u - v)
                points += 1
                let gap = drawn.at(SIMD2(p.x, p.z)) - p.y
                if gap > 0.005 { under += 1; worst = max(worst, gap) }
            }
        }
        print("[city ground] \(map): \(points) points of street, \(under) under the drawn ground (worst \(worst) m)")
        // (Laid flat across every 8 m, about one in a hundred would be under it, by up to 5 m; what's left is where the
        // ground has a step in it within a metre.)
        #expect(Float(under) < Float(points) * 0.001, "\(under) of \(points) points of the streets are under the ground, by up to \(worst) m")
        // Where a street meets the road you ride, its tarmac runs on to the kerb: the end nearest the road within a
        // metre and a half of the road's edge.
        var grid: [SIMD2<Int32>: [SIMD2<Float>]] = [:]
        for p in pos { grid[SIMD2(Int32((p.x / 10).rounded(.down)), Int32((p.z / 10).rounded(.down))), default: []].append(SIMD2(p.x, p.z)) }
        var ends = 0, short = 0, gapWorst: Float = 0
        for st in city.nearStreets where st.line.count >= 2 {
            for (end, next) in [(st.line[0], st.line[1]), (st.line[st.line.count - 1], st.line[st.line.count - 2])] {
                guard let hit = w.index.nearest(end, within: RouteMap.halfWidth + 1), hit.dist < RouteMap.halfWidth else { continue }
                // Its tarmac nearest the road: the nearest vertex of the street pieces round here, along the street. (Not
                // a street that runs on along the road, a slip road or the road's own other carriageway.)
                let dir = simd_normalize(next - end)
                guard abs(simd_dot(dir, hit.direction)) < 0.85 else { continue }
                var nearest = Float.greatestFiniteMagnitude
                let c = SIMD2(Int32((end.x / 10).rounded(.down)), Int32((end.y / 10).rounded(.down)))
                var close: [SIMD2<Float>] = []
                for dj in Int32(-4)...4 { for di in Int32(-4)...4 { close += grid[c &+ SIMD2(di, dj)] ?? [] } }
                for p in close {
                    let o = p - end
                    let along = simd_dot(o, dir), across = abs(simd_dot(o, SIMD2(-dir.y, dir.x)))
                    guard along > -1, along < 30, across <= st.halfWidth + 0.6 else { continue }
                    nearest = min(nearest, w.index.nearest(p, within: 40)?.dist ?? 40)
                }
                guard nearest < 40 else { continue }
                ends += 1
                if nearest > RouteMap.halfWidth + 1.5 { short += 1; gapWorst = max(gapWorst, nearest - RouteMap.halfWidth) }
            }
        }
        print("[city ground] \(map): \(ends) streets meeting the road, \(short) stopping short of its kerb (worst \(gapWorst) m)")
        #expect(ends > 20)
        // (Stopping at the first of every 8 m clear of the kerb, more than half would stop up to 25 m short of it.)
        #expect(short * 100 <= ends && gapWorst < 3, "\(short) streets stop up to \(gapWorst) m short of the road's edge")
    }
}
