import Foundation
import Metal
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Porto Velora's nightlife and the towns' lights at night: real fronts that three courses ride past, clear of the road and
/// light enough for every phone, whose light never blinks.
@Suite struct NightLightsTests {
    static let fronts = ["club-marea", "night-cinema", "night-arcade", "roller-disco", "bar-palma", "hotel-bahia", "record-shop", "night-diner"]

    @Test(arguments: ["harbour", "terrace", "grandtour"]) func theNightlifeIsByTheRoadAndOffIt(_ map: String) throws {
        let w = ClashTests.world(map, race: true)
        let plan = MapPlacements.plan(w)
        for name in Self.fronts {
            let copy = try #require(plan.copies.first { $0.thing == .model(name) }, "\(name) isn't on \(map)")
            let model = try #require(ModelLibrary.model("velora:" + name, exactly: .near))
            let near = try #require(w.index.nearest(copy.at, within: 40), "\(map) doesn't pass \(name)")
            // What's solid of its front reaches out from its middle: never over the tarmac.
            let front = model.parts.flatMap { part in part.pieces.filter { $0.look != .light }.flatMap { $0.mesh.positions.map { $0.z + part.pivot.z } } }.min() ?? 0
            #expect(near.dist + front > RouteMap.halfWidth + 1, "\(name): \(near.dist) m from the road's middle, its front \(-front) m out")
        }
    }

    @Test func itsLight() throws {
        var near = 0, far = 0
        for name in Self.fronts + ["deco-front-pink", "deco-front-cyan"] {
            let full = try #require(ModelLibrary.model("velora:" + name, exactly: .near)), light = try #require(ModelLibrary.model("velora:" + name, exactly: .far))
            #expect(full.triangles < 2600 && light.triangles < 1200, "\(name): \(full.triangles) and \(light.triangles) triangles")
            near += full.triangles; far += light.triangles
        }
        print("[nightlife] the fronts: \(near) triangles, \(far) far off")
    }

    /// A shop's light and a town sign's are there only where the map asks for them, and all of it is light: nothing solid.
    @Test func aSignsLight() {
        var ch = RouteDressing.Chunk()
        let sign = VillageBook.Shop(sign: SIMD3(0, 3, -4), size: SIMD2(5, 0.6))
        RouteDressing.shopNeon(&ch, [], sign, on: matrix_identity_float4x4)
        #expect(ch.pools.isEmpty)
        RouteDressing.shopNeon(&ch, [0xFF2E88], sign, on: matrix_identity_float4x4)
        #expect(ch.pools.indices.count == 12 && ch.props.isEmpty && ch.glow.isEmpty)
        // On a pavement it stays over it, where the ground's own pools are laid on the ground.
        var paved = RouteDressing.Chunk()
        RouteDressing.signLight(&paved, wall: (SIMD3(-2, 3, 0), SIMD3(2, 3, 0)), foot: SIMD3(0, 0.16, -2), SIMD3(1, 0, 0), 1, paved: true)
        let laid = LightPools.lay(paved.pools) { _, _ in 0 }
        #expect(laid.positions.filter { $0.y < 1 }.allSatisfy { abs($0.y - 0.19) < 1e-4 })
    }

    /// Pools of light and halos are drawn at night, and not by day. (With no alpha they'd never be drawn at all.)
    @MainActor @Test func lightIsDrawnAtNight() throws {
        func shine(_ time: TimeOfDay, _ pick: (WorldMaterials) -> SCNMaterial) throws -> Int {
            let mats = WorldMaterials(Atmosphere.make(time, .clear, azimuth: 0, snowy: false), fogBase: 0, grid: false, cloudShadows: false)
            var m = MeshData()
            // (A halo's corners are at its middle, its size in its alpha; the same faces do for a pool.)
            for (x, y) in [(Float(-1), Float(-1)), (1, -1), (-1, 1), (1, 1)] {
                _ = m.vertex(SIMD3(x, y, 0), SIMD3(repeating: 0.9), uv: SIMD2((x + 1) / 2, (y + 1) / 2), alpha: 0.1)
            }
            m.quad(0, 1, 2, 3)
            let device = try #require(MTLCreateSystemDefaultDevice()), scene = SCNScene(), camera = SCNNode()
            scene.background.contents = UIColor.black
            scene.rootNode.addChildNode(try #require(m.makeGeometry()).node(pick(mats)))
            camera.camera = SCNCamera()
            camera.camera?.zNear = 0.1
            camera.simdPosition = SIMD3(0, 0, 3)
            scene.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device: device, options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: 64, height: 64), antialiasingMode: .none).cgImage)
            let data = try #require(image.dataProvider?.data as Data?)
            return Int(data[32 * image.bytesPerRow + 32 * image.bitsPerPixel / 8 + 1])
        }
        for (what, pick) in [("pools", { $0.pools }), ("halos", { $0.halos })] as [(String, (WorldMaterials) -> SCNMaterial)] {
            let night = try shine(.night, pick), day = try shine(.day, pick)
            print("[nightlife] \(what): \(night) at night, \(day) by day")
            #expect(night > 60 && day < 8, "\(what): \(night) at night, \(day) by day")
        }
    }
}
