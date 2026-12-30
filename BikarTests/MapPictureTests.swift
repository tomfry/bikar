import Foundation
import Metal
import SceneKit
import Testing
@testable import BikarCore
@testable import BikarEngine

/// A map's own pictures (its ground's, road's, blocks' and sky's: theme.json's) reach the shaders as they're painted.
@MainActor
struct MapPictureTests {
    static let content = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")

    /// The bytes of a texture's largest copy, as they're stored.
    static func stored(_ t: MTLTexture) throws -> [UInt8] {
        let device = try #require(MTLCreateSystemDefaultDevice()), length = t.width * t.height * 4
        let b = try #require(device.makeBuffer(length: length, options: .storageModeShared))
        let cb = try #require(device.makeCommandQueue()?.makeCommandBuffer()), blit = try #require(cb.makeBlitCommandEncoder())
        blit.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1),
                  to: b, destinationOffset: 0, destinationBytesPerRow: t.width * 4, destinationBytesPerImage: length)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return Array(UnsafeRawBufferPointer(start: b.contents(), count: length))
    }

    /// A picture's colours on the GPU are the painted ones, read as sRGB. (MetalKit's loader, asked for sRGB, gives
    /// some pictures a plain format, every dark colour drawn far too light.)
    @Test func picturesAreReadAsPainted() throws {
        for name in ["hell-skyline", "crag-skyline", "floor-plate", "cracked-earth"] {
            let url = Self.content.appendingPathComponent("community/maps/inferno-run/textures/\(name).png")
            let data = try Data(contentsOf: url), size = try #require(PictureHeader.size(data))
            let image = try #require(MapTextures.decode(data, width: size.0, height: size.1))
            let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false), mats = WorldMaterials(a, fogBase: 0, grid: false)
            // The ground's, as the ride puts it there.
            mats.setGround(image, tile: 4, pixelArt: true)
            let ground = try #require((mats.terrain.value(forKey: "wGroundTex") as? SCNMaterialProperty)?.contents as? (any MTLTexture))
            #expect(ground.pixelFormat == .rgba8Unorm_srgb, "\(name)")
            #expect(ground.mipmapLevelCount > 1)
            // The opaque pixels are the file's own bytes.
            let bare = try #require(MapTextures.gpu(image, srgb: true)), plain = try Self.stored(bare), b = try Self.stored(ground)
            #expect(stride(from: 0, to: b.count, by: 4).allSatisfy { b[$0 + 3] < 255 || b[$0..<$0 + 3] == plain[$0..<$0 + 3] }, "\(name)")
        }
    }

    /// A half clear pixel keeps its painted colour: what's stored is its light times its alpha.
    @Test func softEdgesKeepTheirColour() throws {
        var px: [UInt8] = [100, 50, 25, 128]   // (200, 100, 50) at half, as CoreGraphics holds it
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(ctx.makeImage()), texture = try #require(MapTextures.gpu(image, srgb: true, soft: true))
        let b = try Self.stored(texture)
        func light(_ v: Double) -> Double { pow(v / 255, 2.2) }
        for (c, painted) in [200.0, 100, 50].enumerated() { #expect(abs(light(Double(b[c])) / (128.0 / 255) - light(painted)) < 0.02) }
    }

    /// A road with a picture of its own has it over its edges too, down the walls either side, rather than a plain strip
    /// of the road's colour beside it.
    @Test func aRoadsPictureCarriesOnOverItsEdge() throws {
        var px: [UInt8] = [], w = 64
        for _ in 0..<w * w { px += [150, 30, 20, 255] }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: &px, width: w, height: w, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let red = try #require(ctx.makeImage()), device = try #require(MTLCreateSystemDefaultDevice())
        let mats = WorldMaterials(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false), fogBase: 0, grid: false)
        mats.setRoad(red, tile: 4, pixelArt: false, edge: nil)
        // A white road from above, its wall laid out flat to its right.
        var m = MeshData()
        for (x0, x1, u0, u1) in [(-5, 5, -1, 1), (5, 9, 1.03, 1.1)] as [(Float, Float, Float, Float)] {
            var ids: [UInt32] = []
            for (x, u, z) in [(x0, u0, 10), (x1, u1, 10), (x1, u1, -10), (x0, u0, -10)] as [(Float, Float, Float)] {
                m.normals.append(SIMD3(0, 1, 0))
                ids.append(m.vertex(SIMD3(x, 0, z), .one, uv: SIMD2(u, -z)))
                m.uvs2.append(.zero)
            }
            m.tri(ids[0], ids[1], ids[2]); m.tri(ids[0], ids[2], ids[3])
        }
        let scene = SCNScene(), camera = SCNNode(), node: SCNNode? = m.makeGeometry()?.node(mats.road)
        scene.rootNode.addChildNode(try #require(node))
        camera.camera = SCNCamera()
        camera.simdPosition = SIMD3(0, 20, 0)
        camera.simdLook(at: .zero, up: SIMD3(0, 0, -1), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        w = 240
        let p = try OwnNormalTests.bytes(renderer.snapshot(atTime: 0, with: CGSize(width: w, height: w), antialiasingMode: .none), colour: true)
        /// How red the picture is `x` metres right of the middle: its strongest channel over its green.
        func redness(at x: Double) -> Double {
            let i = (w / 2 * w + w / 2 + Int(x / 20 / tan(.pi / 6) * Double(w) / 2)) * 4
            return Double(max(p[i], p[i + 2])) / Double(max(p[i + 1], 1))
        }
        print("[pictures] the road is \(redness(at: 2.5)) times as red as green, its wall \(redness(at: 7))")
        #expect(redness(at: 2.5) > 2 && redness(at: 7) > 2)
    }
}
