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

/// How a crown takes the light (`WorldShaders.leafLight`, `leafOwn`): dark and cool inside, glowing with the sun behind it,
/// each tree a shade of its own, on every graphics level.
@MainActor
struct LeafCrownTests {
    /// The colour (0-255) a leaf card standing before the camera is drawn, its crown's normal `normal`, under a sun at `sun`.
    /// `phase`: its tree's, a whole number (`MeshData.append`).
    private static func leaf(_ normal: SIMD3<Float>, sun: SIMD3<Float>, phase: Float = 0, colour: SIMD3<Float> = SIMD3(0.08, 0.16, 0.03),
                             fine: Bool = false) throws -> SIMD3<Double> {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        a.sunDir = simd_normalize(sun)
        a.clouds = 0
        let mats = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false, fine: fine)
        var m = MeshData()
        for p in [SIMD3<Float>(-0.4, 0.4, 0), SIMD3(0.4, 0.4, 0), SIMD3(0.4, 1.2, 0), SIMD3(-0.4, 1.2, 0)] {
            m.normals.append(simd_normalize(normal))
            m.vertex(p, colour, uv: SIMD2(phase + 0.25, 6.01))
        }
        m.tri(0, 1, 2); m.tri(0, 2, 3)
        // Every leaf solid: only the light is measured.
        let white = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let solid = try #require(device.makeTexture(descriptor: white))
        solid.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 255, count: 4), bytesPerRow: 4)
        mats.animated.setValue(SCNMaterialProperty(contents: solid), forKey: "wLeaf")
        let scene = SCNScene()
        scene.rootNode.addChildNode(try #require(m.makeGeometry()).node(mats.animated))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.1
        camera.simdPosition = SIMD3(0, 0.8, 2)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let side = 32
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .none).cgImage)
        let data = try #require(image.dataProvider?.data as Data?)
        let i = side / 2 * image.bytesPerRow + side / 2 * image.bitsPerPixel / 8
        // (The simulator hands its pictures over blue first.)
        let blueFirst = image.bitmapInfo.contains(.byteOrder32Little)
        return SIMD3(Double(data[i + (blueFirst ? 2 : 0)]), Double(data[i + 1]), Double(data[i + (blueFirst ? 0 : 2)]))
    }

    @Test(arguments: [false, true]) func theInsideOfACrownIsDarkAndCool(_ fine: Bool) throws {
        // The sun square to neither: only the side of the crown they're on differs.
        let sun = SIMD3<Float>(1, 0.3, 0)
        let out = try Self.leaf(SIMD3(0, 0, 1), sun: sun, fine: fine), inside = try Self.leaf(SIMD3(0, 0, -1), sun: sun, fine: fine)
        print("[leaves] outside \(out), inside \(inside)")
        #expect(inside.y < out.y * 0.85)
        #expect(inside.y > 8, "never black")
        #expect(inside.z / inside.x > out.z / out.x, "and cooler")
    }

    @Test(arguments: [false, true]) func leavesGlowWithTheSunBehindThem(_ fine: Bool) throws {
        // The crown's edge, the sun as high in front of it as behind.
        let edge = SIMD3<Float>(1, 0, 0)
        let lit = try Self.leaf(edge, sun: SIMD3(0, 0.3, 1), fine: fine), through = try Self.leaf(edge, sun: SIMD3(0, 0.3, -1), fine: fine)
        print("[leaves] sun behind you \(lit), behind the leaf \(through)")
        #expect(through.y > lit.y * 1.2)
        #expect(through.x / through.z > lit.x / lit.z, "and warmer")
        #expect(through.max() < 250)
    }

    @Test func neighboursDiffer() throws {
        let seen = try (0..<8).map { try Self.leaf(SIMD3(0, 0.4, 1), sun: SIMD3(0.3, 1, 0.5), phase: Float($0)) }
        let hue = seen.map { $0.x / $0.y }
        print("[leaves] eight trees: \(seen)")
        #expect((hue.max() ?? 0) - (hue.min() ?? 0) > 0.05)
        // All still green.
        #expect(seen.allSatisfy { $0.y > $0.x && $0.y > $0.z })
    }
}
