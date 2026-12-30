@testable import BikarCore
import Metal
import SceneKit
import Testing
import simd
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The telegraph wires (`RouteDressing.wire`, `WorldShaders.wireShape`): thin ribbons turned to the camera, never narrower
/// than a pixel (which broke them into dashes), fainter as they're thinner, and gone far off.
@MainActor
struct WireTests {
    /// A wire across the view `away` metres off, over white: for each column of the picture, how much light it takes from
    /// it, in whole pixels of black.
    private func columns(_ away: Float) throws -> [Double] {
        let (w, h) = (400, 400)
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        let colour = try #require(device.makeTexture(descriptor: desc))
        let mats = WorldMaterials(Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), fogBase: 0, grid: false)
        var m = MeshData()
        // A little off level, so it crosses rows of pixels as a real one does.
        RouteDressing.wire(&m, [SIMD3(-away, -away * 0.03, -away), SIMD3(0, 0, -away), SIMD3(away, away * 0.03, -away)], SIMD3(repeating: 0.01))
        let scene = SCNScene()
        scene.rootNode.addChildNode(try #require(m.makeGeometry()).node(mats.wires))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.2
        camera.camera?.zFar = 2000
        camera.camera?.fieldOfView = 60
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 1, 1, 1)
        pass.colorAttachments[0].storeAction = .store
        let cb = try #require(queue.makeCommandBuffer())
        renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: cb, passDescriptor: pass)
        cb.commit()
        cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w * h * 4)
        colour.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return (0..<w).map { x in (0..<h).reduce(0.0) { $0 + 1 - Double(px[($1 * w + x) * 4 + 1]) / 255 } }
    }

    @Test func aWireIsWholeAndFadesOut() throws {
        var before = Double.infinity
        for away in [Float(5), 20, 60, 120, 170] {
            let c = try columns(away)
            let mean = c.reduce(0, +) / Double(c.count), least = c.min() ?? 0
            print(String(format: "[wires] %.0f m: %.3f of a pixel, at least %.3f", away, mean, least))
            // Unbroken from side to side, and lighter the further off.
            #expect(least > mean * 0.4 && mean > 0.004, "\(away) m: broken")
            #expect(mean < before, "\(away) m")
            before = mean
        }
        #expect(try columns(300).allSatisfy { $0 < 0.004 }, "still there at 300 m")
    }

    /// A stretch of Velora with poles: its wires are a mesh of their own, of fewer triangles than square beams would
    /// take (a box of ten for each of a wire's four lengths, against 16 for all of it).
    @Test func thePolesOfARoadCarryThem() throws {
        let c = CourseGenerator.make(CourseRequest(type: .rolling, durationMin: 60, seed: 9, mapID: "lakeside"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        var stretches = 0, triangles = 0
        var centres: [SIMD3<Float>] = []
        for job in RouteDressing.jobs(w) {
            let ch = RouteDressing.buildChunk(w, job, units: .metric)
            stretches += 1
            #expect(ch.geos.count == 12)
            if let g = ch.geos.last ?? nil { centres.append(ch.centre); triangles += g.geometry.elements.first?.primitiveCount ?? 0 }
        }
        // The most of them there can be round one place: a draw each at most, whichever way you look.
        for reach in [Float(700), 1200, 2000] {
            print("[wires] within \(reach) m of one place: \(centres.map { a in centres.count { simd_distance(a, $0) < reach } }.max() ?? 0)")
        }
        print("[wires] lakeside: \(centres.count) of \(stretches) stretches of road have wires, \(triangles) triangles")
        #expect(centres.count > 0)
    }
}
