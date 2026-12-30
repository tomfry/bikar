import Foundation
import Testing
import simd
import SceneKit
import Metal
import ImageIO
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What world projections cost the GPU (`WorldSurfaces`, docs/textures.md "What it costs"): a dense forest from the
/// ride's own tree and rock meshes (`PropKit`, as the ground's tiles bake them), seen from a road through it at a
/// phone's resolution, drawn with the looks off, on, and on with their normal maps; each frame's GPU time from Metal.
/// Run with `TEST_RUNNER_BIKAR_SURFACE_COST=1` (it takes a minute); it prints its numbers and checks nothing else.
@MainActor
struct WorldSurfaceCostTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_SURFACE_COST"] != nil))
    func forestFrameTime() throws {
        let lib = PropKit.library
        var rng = SeededRNG(seed: 7)
        var foliage = MeshData(), props = MeshData()
        // A forest's mix (TileBuilder.pick's forest), a tree every 7 m cell where the forest is thick, either side of a
        // road along z through the middle, 300 m long and 140 m wide.
        let kinds: [(PropKit.Kind, Float)] = [(.pine, 0.3), (.fir, 0.16), (.oak, 0.14), (.birch, 0.08), (.autumn, 0.08), (.fern, 0.18), (.bush, 0.03), (.rock, 0.03)]
        var trees = 0
        for i in 0..<20 {
            for j in 0..<43 {
                let x = (Float(i) - 10 + Float.random(in: 0..<1, using: &rng)) * 7
                let z = -Float(j) * 7 - Float.random(in: 0..<1, using: &rng) * 7
                guard abs(x) > 9, Float.random(in: 0..<1, using: &rng) < 0.85 else { continue }
                var r = Float.random(in: 0..<1, using: &rng), kind = PropKit.Kind.pine
                for (k, share) in kinds { if r < share { kind = k; break }; r -= share }
                let d = abs(x) < 70 ? PropKit.Detail.near : .far
                let t = simd_float4x4.place(SIMD3(x, 0, z), yaw: Float.random(in: 0..<6.28, using: &rng), scale: Float.random(in: 0.72...1.37, using: &rng))
                if PropKit.sways(kind) { foliage.append(lib.mesh(kind, d), t, tint: .one, phase: Float.random(in: 0..<7.3, using: &rng)) }
                else { props.append(lib.mesh(kind, d), t, tint: .one) }
                trees += 1
            }
        }
        var ground = MeshData()
        ground.box(SIMD3(0, -1, -150), SIMD3(400, 1, 400), SIMD3(0.2, 0.35, 0.12))
        let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false)
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        let (w, h) = (2556, 1179)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        let colour = try #require(device.makeTexture(descriptor: desc))
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dd.usage = .renderTarget
        dd.storageMode = .private
        let depth = try #require(device.makeTexture(descriptor: dd))
        func frameTimes(_ mode: Int) throws -> [Double] {
            let mats = WorldMaterials(a, fogBase: 0, grid: false)
            if mode > 0 { #expect(WorldSurfaces.install(mats, library: nil, normals: mode == 2) != nil) }
            // (The looks on, without how leaves take the light, to see what that costs.)
            if mode == 3 {
                let plain = WorldShaders.foliage.replacingOccurrences(of: WorldShaders.leafLight, with: "").replacingOccurrences(of: WorldShaders.leafOwn, with: "")
                #expect(plain.count < WorldShaders.foliage.count)
                mats.animated.shaderModifiers?[.fragment] = plain
            }
            let scene = SCNScene()
            for (m, mat) in [(foliage, mats.animated), (props, mats.props), (ground, mats.props)] {
                if let g = m.makeGeometry() { scene.rootNode.addChildNode(g.node(mat)) }
            }
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.zNear = 0.2
            camera.camera?.zFar = 2000
            camera.camera?.fieldOfView = 60
            camera.simdPosition = SIMD3(1.5, 1.8, 6)
            camera.simdLook(at: SIMD3(-4, 1.5, -40), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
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
            pass.depthAttachment.storeAction = .dontCare
            var times: [Double] = [], walls: [Double] = []
            for f in 0..<90 {
                let cb = try #require(queue.makeCommandBuffer())
                let t0 = CFAbsoluteTimeGetCurrent()
                renderer.render(atTime: Double(f) / 60, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: cb, passDescriptor: pass)
                cb.commit()
                cb.waitUntilCompleted()
                if f >= 30 {
                    times.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
                    walls.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                }
            }
            // What was drawn, read back and written out (the test's temporary folder) to look at.
            let rd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
            rd.storageMode = .shared
            let back = try #require(device.makeTexture(descriptor: rd))
            let cb = try #require(queue.makeCommandBuffer()), blit = try #require(cb.makeBlitCommandEncoder())
            blit.copy(from: colour, to: back)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            var px = [UInt8](repeating: 0, count: w * h * 4)
            back.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            if let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                   bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
               let image = ctx.makeImage() {
                let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("surface-cost-\(mode).png")
                if let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(d, image, nil)
                    CGImageDestinationFinalize(d)
                    drawn.append(url.path)
                }
            }
            return times.sorted() + [-1] + walls.sorted()
        }
        var drawn: [String] = []
        var report: [String] = []
        for round in 0..<2 {
            for (mode, name) in [(0, "off"), (1, "on"), (2, "on, normal maps"), (3, "on, plain leaves")] {
                let all = try frameTimes(mode)
                let split = all.firstIndex(of: -1)!
                let t = Array(all[..<split]), wall = Array(all[(split + 1)...])
                if round == 1 {
                    report.append(String(format: "%@: GPU median %.2f ms (p90 %.2f), wall median %.2f ms (p90 %.2f)", name, t[t.count / 2], t[t.count * 9 / 10],
                                         wall[wall.count / 2], wall[wall.count * 9 / 10]))
                }
            }
        }
        print("[surface-cost] " + drawn.joined(separator: "; "))
        print("[surface-cost] \(trees) trees and plants, \((foliage.indices.count + props.indices.count) / 3) triangles, \(w)×\(h): " + report.joined(separator: "; "))
    }
}
