import Foundation
import Metal
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What's far off, and the water: the country drawn on past the detail rings (`TerrainHorizon`), the haze that closes over
/// it, the lakes deep in the sea's chart, and their shores worn natural (`LakeOutline`).
@MainActor @Suite(.serialized) struct HorizonTests {
    private static let camera = SIMD3<Float>(130, 60, -90), forward = SIMD3<Float>(0.3, 0, -1)

    /// Whether no two tiles share ground: no tile, and none of the bigger ones that hold it, is there twice.
    private static func nests(_ tiles: [TileKey: Int]) -> Bool {
        tiles.keys.allSatisfy { key in
            var k = key
            while k.level < 4 {
                k = k.parent
                if tiles[k] != nil { return false }
            }
            return true
        }
    }

    /// The far country fills every place out to its reach that the rings leave, once each, and changes none of theirs.
    @Test func theFarCountryNestsRoundTheRings() {
        for q in [GraphicsQuality.ultra, .spectacular] {
            let g = GraphicsProfile(q)
            var h = TerrainHorizon(reach: g.terrainHorizon) { _ in true }
            var was: [TileKey: Int] = [:], rings: [TileKey: Int] = [:]
            // Riding on, and turning back at a hairpin.
            for step in 0..<12 {
                let cam = Self.camera + SIMD3(0, 0, -140) * Float(step), way = step < 8 ? Self.forward : -Self.forward
                rings = TerrainStreamer.plan(camera: cam, forward: way, ranges: g.terrainRanges, was: rings)
                was = h.plan(camera: cam, forward: way, ranges: g.terrainRanges, was: was)
                #expect(rings.allSatisfy { was[$0.key] == $0.value }, "\(q) \(step): the rings' own tiles are as they'd be without it")
                #expect(Self.nests(was), "\(q) \(step)")
                #expect(was.allSatisfy { $0.value < TileBuilder.spacing.count })
                for a in 0..<48 {
                    let t = Float(a) / 48 * 2 * .pi
                    for d in stride(from: Float(50), to: g.terrainHorizon - 10, by: 370) {
                        let p = SIMD2(cam.x + cos(t) * d, cam.z + sin(t) * d)
                        #expect(was.keys.contains { $0.distance(to: p) == 0 }, "\(q) \(step): a hole \(Int(d)) m off")
                    }
                }
            }
            #expect(was.count - rings.count < 260, "\(q): \(was.count - rings.count) far tiles")
        }
    }

    /// The lower levels' fog closes at their last ring, so they have none; the full ones' haze closes by the far plane.
    @Test func theHazeClosesBeforeTheLandEnds() {
        for q in GraphicsQuality.allCases {
            let g = GraphicsProfile(q)
            #expect(g.hazeEnd > 0 && Double(g.hazeEnd) < g.zFar)
            #expect(g.hazeEnd <= max(g.terrainHorizon, g.terrainRanges[3]), "\(q)")
            #expect((g.terrainHorizon > 0) == g.full)
        }
    }

    /// Open sea has no ground built under it; the land and its shelf do.
    @Test func openSeaIsntBuilt() throws {
        let w = try #require(Atlas.world("lakeside"))
        let b = try #require(w.terrainBounds)
        let out = TileKey(i: Int32(((b.lo.x - 9000) / 1536).rounded(.down)), j: 0, level: 3)
        #expect(!TerrainHorizon.hasLand(w, out))
        let p = w.route.main.position(0)
        #expect(TerrainHorizon.hasLand(w, TileKey(i: Int32((p.x / 1536).rounded(.down)), j: Int32((p.y / 1536).rounded(.down)), level: 3)))
    }

    /// The water reads the sea's chart wherever it lies: a lake's is deep there, not a sandbar, and dry land still nothing.
    @Test func lakesAreDeepInTheSeasChart() throws {
        let w = try #require(Atlas.world("lakeside"))
        let b = try #require(w.terrainBounds), wl = try #require(w.waterLevel)
        let lo = b.lo - SIMD2(repeating: 500), hi = b.hi + SIMD2(repeating: 500)
        let tex = try #require(SeaChart.bake(w, lo: lo, hi: hi, waterLevel: wl))
        let each = tex.pixelFormat == .rg8Unorm ? 2 : 4
        func depth(_ p: SIMD2<Float>) -> UInt8 {
            let q = (p - lo) / (hi - lo) * Float(tex.width)
            var px = [UInt8](repeating: 0, count: each)
            tex.getBytes(&px, bytesPerRow: tex.width * each, from: MTLRegionMake2D(Int(q.x), Int(q.y), 1, 1), mipmapLevel: 0)
            return px[0]
        }
        #expect(!w.lakes.polys.isEmpty)
        for lake in w.lakes.polys {
            var inside = 0
            for i in 1..<12 { for j in 1..<12 {
                let p = lake.lo + (lake.hi - lake.lo) * SIMD2(Float(i), Float(j)) / 12
                guard lake.signedDistance(p) < -5, w.fields.sample(p).shore > 80 else { continue }
                inside += 1
                #expect(depth(p) == 255, "\(lake.name) at \(p)")
            } }
            #expect(inside > 0, "\(lake.name)")
        }
        let p = w.route.main.position(0)
        if w.lakes.polys.allSatisfy({ $0.signedDistance(p) > 80 }), w.fields.sample(p).shore > 100 { #expect(depth(p) == 0) }
    }

    /// A shore's corners are worn round, close to the map's own line, off the roads, and without a crowd of points.
    @Test func aShoreIsWornNatural() {
        // A saw-tooth lake, a corner every 60 m, a road by its west side.
        var ring: [SIMD2<Float>] = []
        for i in 0..<40 {
            let a = Float(i) / 40 * 2 * .pi, r: Float = i % 2 == 0 ? 400 : 350
            ring.append(SIMD2(cos(a), sin(a)) * r)
        }
        let road = [SIMD2<Float>(-416, -500), SIMD2(-416, 500)]
        let out = LakeOutline.natural(ring, roads: [road])
        let was = GroundPolygon(ring), now = GroundPolygon(out)
        func sharpest(_ p: [SIMD2<Float>]) -> Float {
            p.indices.map { i in
                let a = simd_normalize(p[i] - p[(i + p.count - 1) % p.count]), b = simd_normalize(p[(i + 1) % p.count] - p[i])
                return acos(min(max(simd_dot(a, b), -1), 1))
            }.max() ?? 0
        }
        #expect(sharpest(out) < sharpest(ring) * 0.85)
        #expect(out.allSatisfy { was.edgeDistance($0) <= LakeOutline.leeway + 0.01 })
        #expect(abs(now.area - was.area) < abs(was.area) * 0.05)
        #expect(out.count <= 200)
        let near = ring.map { $0.x + 416 }.min()!
        #expect(out.allSatisfy { $0.x + 416 >= min(near, LakeOutline.clear) - 0.5 })
        #expect(LakeOutline.natural(ring, roads: [road]) == out, "the same every time")
        // A pool drawn square stays square.
        let pool = [SIMD2<Float>(0, 0), SIMD2(20, 0), SIMD2(20, 10), SIMD2(0, 10)]
        #expect(LakeOutline.natural(pool) == pool)
    }

    /// A viaduct is drawn as stone; what's marked as something else stays so.
    @Test func stoneworkMarksOnlyWhatsNew() {
        var m = MeshData()
        m.vertex(.zero, .one)
        m.vertex(.zero, .one, uv: SIMD2(0, 1))
        m.vertex(.zero, .one)
        Stonework.lay(&m, from: 1, Stonework.viaduct)
        #expect(m.uvs == [.zero, SIMD2(0, 1), Stonework.viaduct])
    }
}
