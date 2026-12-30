@testable import BikarCore
import Metal
import SceneKit
import Testing
import simd
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Faces that lie on the ground (`WorldMaterials.draped`): the ground poking a little through them far off doesn't tear
/// them, and near to they're drawn exactly as the props are.
@MainActor
struct DrapedTests {
    /// A pale strip `away` metres off on dark ground that stands `proud` metres over it, from a rider's height.
    private func picture(_ away: Float, proud: Float, draped: Bool) throws -> [UInt8] {
        let (w, h) = (320, 240)
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        func texture(_ f: MTLPixelFormat, _ usage: MTLTextureUsage, _ mode: MTLStorageMode) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = usage
            d.storageMode = mode
            return try #require(device.makeTexture(descriptor: d))
        }
        let colour = try texture(.bgra8Unorm, [.renderTarget, .shaderRead], .shared), depth = try texture(.depth32Float, .renderTarget, .private)
        let mats = WorldMaterials(Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), fogBase: 0, grid: false)
        func flat(_ x: Float, _ z0: Float, _ z1: Float, _ y: Float, _ c: Float) throws -> GeometryBox {
            var m = MeshData()
            m.quad(m.vertex(SIMD3(-x, y, z1), SIMD3(repeating: c)), m.vertex(SIMD3(x, y, z1), SIMD3(repeating: c)),
                   m.vertex(SIMD3(-x, y, z0), SIMD3(repeating: c)), m.vertex(SIMD3(x, y, z0), SIMD3(repeating: c)))
            return try #require(m.makeGeometry())
        }
        let scene = SCNScene()
        scene.rootNode.addChildNode(try flat(200, 0, -600, proud, 0.02).node(mats.props))
        scene.rootNode.addChildNode(try flat(away / 4, -away * 0.8, -away * 1.2, 0, 0.8).node(draped ? mats.draped() : mats.props))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.2
        camera.camera?.zFar = 2000
        camera.camera?.fieldOfView = 40
        camera.simdPosition = SIMD3(0, 8, 0)
        camera.simdLook(at: SIMD3(0, 0, -away), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        let cb = try #require(queue.makeCommandBuffer())
        renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: cb, passDescriptor: pass)
        cb.commit()
        cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w * h * 4)
        colour.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return px
    }

    private func pale(_ px: [UInt8]) -> Int { stride(from: 1, to: px.count, by: 4).filter { px[$0] > 120 }.count }

    @Test func theGroundDoesNotCutThroughFarOff() throws {
        let whole = pale(try picture(200, proud: -0.1, draped: true))
        let cut = pale(try picture(200, proud: 0.05, draped: false)), kept = pale(try picture(200, proud: 0.05, draped: true))
        print("[draped] a strip at 200 m under 5 cm of ground: \(cut) px as a prop, \(kept) draped, of \(whole)")
        #expect(whole > 100 && cut == 0)
        #expect(Double(kept) > Double(whole) * 0.95)
        // Close to it's a prop like any other.
        #expect(try picture(9, proud: -0.1, draped: true) == picture(9, proud: -0.1, draped: false))
    }
}
