import CoreGraphics
import Metal
import SceneKit
import Testing
import UIKit
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What keeps the ride's picture sharp: walls seen along the street, and names that can be read.
@MainActor
struct AcuityTests {
    /// A pixel that covers a long, thin strip of a wall is read along the strip, as fine as it's thin; one that covers a
    /// square, or on a level that doesn't pay for it, once.
    @Test func aWallSeenAlongTheStreetIsReadAlongIt() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let library = try device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        \(WorldSurfaces.decl)
        inline float4 numbers(BkTaps t) { return float4(float(t.n), t.lod, bkTap(t, 0).x, bkTap(t, t.n - 1).x); }
        kernel void go(device float4 *out [[buffer(0)]]) {
            float2 thin = float2(0.0, 0.01), long_ = float2(0.03, 0.0);
            out[0] = numbers(bkTaps(float2(0.01, 0.0), thin, 240.0, 4.0));
            out[1] = numbers(bkTaps(long_, thin, 240.0, 4.0));
            out[2] = numbers(bkTaps(long_, thin, 240.0, 1.0));
            out[3] = numbers(bkTaps(float2(0.2, 0.0), thin, 240.0, 4.0));
            out[4] = numbers(bkTaps(float2(0.0), float2(0.0), 240.0, 4.0));
        }
        """, options: nil)
        let pipeline = try device.makeComputePipelineState(function: #require(library.makeFunction(name: "go")))
        let buffer = try #require(device.makeBuffer(length: 5 * 16, options: .storageModeShared))
        let cb = try #require(device.makeCommandQueue()?.makeCommandBuffer()), e = try #require(cb.makeComputeCommandEncoder())
        e.setComputePipelineState(pipeline)
        e.setBuffer(buffer, offset: 0, index: 0)
        e.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let out = Array(UnsafeBufferPointer(start: buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: 5), count: 5))
        #expect(out[0].x == 1 && abs(out[0].y - log2(2.4)) < 0.01 && out[0].z == 0, "square on: \(out[0])")
        #expect(out[1].x == 3 && abs(out[1].y - log2(2.4)) < 0.01, "three to one: as fine as it's thin, \(out[1])")
        #expect(abs(out[1].z + 0.01) < 1e-5 && abs(out[1].w - 0.01) < 1e-5, "its readings spread along the strip")
        #expect(out[2].x == 1 && abs(out[2].y - log2(7.2)) < 0.01 && out[2].z == 0, "one reading, as blurred as it's long: \(out[2])")
        #expect(out[3].x == 4 && abs(out[3].y - log2(12)) < 0.01, "no more than four: \(out[3])")
        #expect(out[4].x == 1 && out[4].y.isFinite)
    }

    /// A brick street either side of the road, as the world's own shader draws it, `forward` metres along it.
    private static func street(fine: Bool, forward: [Float], size: (w: Int, h: Int)) throws -> (pictures: [[UInt8]], gpu: [Double]) {
        var walls = MeshData()
        let uv = BuildMat.uv(wall: .brick, roof: .slate, seed: 0.3)
        for x: Float in [-6, 6] {
            let c = [SIMD3<Float>(x, 0, 5), SIMD3(x, 0, -90), SIMD3(x, 9, -90), SIMD3(x, 9, 5)].map { walls.vertex($0, SIMD3(0.45, 0.2, 0.14), uv: uv) }
            walls.indices += [c[0], c[1], c[2], c[0], c[2], c[3]]
        }
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        let mats = WorldMaterials(Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), fogBase: 0, grid: false, fine: fine)
        let scene = SCNScene(), camera = SCNNode()
        scene.rootNode.addChildNode(try #require(walls.makeGeometry()).node(mats.props))
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.2
        camera.camera?.zFar = 500
        scene.rootNode.addChildNode(camera)
        func texture(_ format: MTLPixelFormat, _ mode: MTLStorageMode, _ usage: MTLTextureUsage) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size.w, height: size.h, mipmapped: false)
            d.storageMode = mode
            d.usage = usage
            return try #require(device.makeTexture(descriptor: d))
        }
        let colour = try texture(.bgra8Unorm_srgb, .shared, [.renderTarget, .shaderRead]), depth = try texture(.depth32Float, .private, .renderTarget)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        var pictures: [[UInt8]] = [], gpu: [Double] = []
        for (i, z) in forward.enumerated() {
            camera.simdPosition = SIMD3(0, 2, -z)
            SCNTransaction.flush()
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = colour
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
            let cb = try #require(queue.makeCommandBuffer())
            renderer.render(atTime: Double(i) / 60, viewport: CGRect(x: 0, y: 0, width: size.w, height: size.h), commandBuffer: cb, passDescriptor: pass)
            cb.commit()
            cb.waitUntilCompleted()
            gpu.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
            var px = [UInt8](repeating: 0, count: size.w * size.h * 4)
            colour.getBytes(&px, bytesPerRow: size.w * 4, from: MTLRegionMake2D(0, 0, size.w, size.h), mipmapLevel: 0)
            pictures.append(px)
        }
        return (pictures, gpu)
    }

    /// How much the bricks show in the part of the left wall seen most nearly along it: its green's spread up each column.
    private static func bricks(_ px: [UInt8], _ size: (w: Int, h: Int)) -> Double {
        let spreads = (size.w * 36 / 100 ..< size.w * 44 / 100).map { x in
            let g = (size.h * 48 / 100 ..< size.h * 54 / 100).map { Double(px[($0 * size.w + x) * 4 + 1]) }
            let mean = g.reduce(0, +) / Double(g.count)
            return (g.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(g.count)).squareRoot()
        }
        return spreads.reduce(0, +) / Double(spreads.count)
    }

    /// Down a street, the bricks show on the finer levels where one reading blurs them away.
    @Test func bricksShowDownTheStreet() throws {
        let size = (w: 1200, h: 600)
        let plain = try Self.street(fine: false, forward: [0, 0], size: size), fine = try Self.street(fine: true, forward: [0, 0], size: size)
        let (a, b) = (Self.bricks(plain.pictures[1], size), Self.bricks(fine.pictures[1], size))
        #expect(b > a * 1.3 && b > 0.5, "one reading \(a), several \(b)")
    }

    /// A picture `k` times too big, averaged down: what the smaller one should show.
    private static func averaged(_ px: [UInt8], _ size: (w: Int, h: Int), by k: Int) -> [Double] {
        var out = [Double](repeating: 0, count: size.w * size.h)
        for y in 0..<size.h * k {
            for x in 0..<size.w * k { out[(y / k) * size.w + x / k] += Double(px[(y * size.w * k + x) * 4 + 1]) }
        }
        return out.map { $0 / Double(k * k) }
    }

    /// What it costs, and whether it shimmers at riding speed: each frame against the same view drawn 4 × 4 times as
    /// fine, how far off it is and how much that changes from one frame to the next. `TEST_RUNNER_BIKAR_ACUITY_COST=1`;
    /// prints.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_ACUITY_COST"] != nil))
    func streetCost() throws {
        let size = (w: 1864, h: 858), run = (0..<90).map { Float($0) * 10 / 60 }
        for fine in [false, true, false, true] {
            let times = try Self.street(fine: fine, forward: run, size: size).gpu.dropFirst(30).sorted()
            print(String(format: "[acuity] cost, %@: GPU %.2f ms median", fine ? "along the strip" : "one reading", times[times.count / 2]))
        }
        let small = (w: 932, h: 429), few = (0..<12).map { Float($0) * 10 / 60 }
        let truth = try Self.street(fine: true, forward: few, size: (small.w * 4, small.h * 4)).pictures.map { Self.averaged($0, small, by: 4) }
        for fine in [false, true] {
            let shown = try Self.street(fine: fine, forward: few, size: small).pictures
            var off = 0.0, flicker = 0.0, n = 0.0
            for f in 2..<few.count {
                for i in truth[f].indices where truth[f][i] > 0 && truth[f - 1][i] > 0 {
                    let now = Double(shown[f][i * 4 + 1]) - truth[f][i], was = Double(shown[f - 1][i * 4 + 1]) - truth[f - 1][i]
                    off += abs(now)
                    flicker += abs(now - was)
                    n += 1
                }
            }
            print(String(format: "[acuity] shimmer, %@: off by %.2f of 255, changing by %.2f a frame", fine ? "along the strip" : "one reading", off / n, flicker / n))
        }
    }

    /// The ground's shader with every picture read whether it shows or not. (Asked the same way, of what's never
    /// so: laid out without the question, the GPU rounds a piece's random number its own way, and lays it elsewhere.)
    nonisolated private static func readingAll(_ s: String) -> String {
        s.replacingOccurrences(of: "int r0 = f > 0.7501 ? 1 : 0, r1 = f < 0.2499 ? 1 : 2;", with: "int r0 = f > 2.0 ? 1 : 0, r1 = f < -1.0 ? 1 : 2;")
            .replacingOccurrences(of: "if (shows > 0.0)", with: "if (shows > -1.0)")
            .replacingOccurrences(of: "if (mk > 0.0)", with: "if (mk > -1.0)")
            .replacingOccurrences(of: "if (mt < 1.0)", with: "if (mt < 2.0)").replacingOccurrences(of: "if (mt > 0.0)", with: "if (mt > -1.0)")
    }

    /// The ground's pictures are read only where they show, and it looks the same for it.
    @Test func theGroundReadsOnlyWhatShows() throws {
        let level = try #require(GraphicsProfile(.spectacular).groundPhotos), (w, h) = (900, 420)
        var changed = false
        let all = try GroundPhotosTests.render(level, w, h, shader: { s in let t = Self.readingAll(s); changed = t != s; return t }).pixels
        let some = try GroundPhotosTests.render(level, w, h).pixels
        #expect(changed)
        let off = zip(all, some).map { abs(Int($0) - Int($1)) }.filter { $0 > 1 }
        #expect(off.isEmpty, "\(off.count) of \(all.count) numbers differ, by \(off.max() ?? 0) at most")
    }

    /// What the ground's filtering costs, how much detail it shows, and whether it shimmers as you ride (`streetCost`'s
    /// measures). `TEST_RUNNER_BIKAR_ACUITY_COST=1`; prints.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_ACUITY_COST"] != nil))
    func groundCost() throws {
        let base = try #require(GraphicsProfile(.spectacular).groundPhotos), small = (w: 932, h: 429), few = (0..<5).map { Float($0) * 10 / 60 }
        func at(_ z: Float) -> (SIMD3<Float>, SIMD3<Float>) { (SIMD3(0, 2.6, 8 - z), SIMD3(0, 0, -40 - z)) }
        let truth = try few.map { z in
            Self.averaged(try GroundPhotosTests.render(base, small.w * 4, small.h * 4, camera: at(z).0, look: at(z).1).pixels, small, by: 4)
        }
        func spread(_ v: [Double]) -> Double {
            // The strongest change from each pixel to the next across, over the ground from about 8 m to 60.
            var sum = 0.0, n = 0.0
            for y in small.h * 46 / 100 ..< small.h * 70 / 100 { for x in 1..<small.w { sum += abs(v[y * small.w + x] - v[y * small.w + x - 1]); n += 1 } }
            return sum / n
        }
        print(String(format: "[acuity] ground, 4 x 4 as fine: detail %.2f", spread(truth[0])))
        for (reads, crisp, all) in [(4, 1, true), (4, 1, false), (8, 1, false), (8, 0.85, false), (8, 0.75, false), (8, 0.6, false), (12, 0.8, false)] as [(Int, Float, Bool)] {
            var level = base
            level.anisotropy = reads
            level.crisp = crisp
            let shader: ((String) -> String)? = all ? { Self.readingAll($0) } : nil
            let times = try GroundPhotosTests.render(level, 1864, 858, frames: 70, camera: at(0).0, look: at(0).1, shader: shader).times.sorted()
            let shown = try few.map { z in try GroundPhotosTests.render(level, small.w, small.h, camera: at(z).0, look: at(z).1, shader: shader).pixels }
            var off = 0.0, flicker = 0.0, n = 0.0
            for f in 1..<few.count {
                for i in truth[f].indices {
                    let now = Double(shown[f][i * 4 + 1]) - truth[f][i], was = Double(shown[f - 1][i * 4 + 1]) - truth[f - 1][i]
                    off += abs(now)
                    flicker += abs(now - was)
                    n += 1
                }
            }
            print(String(format: "[acuity] ground, %d readings, crisp %.2f%@: GPU %.2f ms median, detail %.2f, off by %.2f of 255, changing by %.2f a frame", reads, crisp,
                         all ? ", every picture read" : "", times[times.count / 2], spread(shown[0].indices.filter { $0 % 4 == 1 }.map { Double(shown[0][$0]) }), off / n, flicker / n))
        }
    }

    /// The night sky's slow gradient is broken up on the finer levels, by no more than the screen's last step or two, and
    /// left alone on the others.
    @Test func theNightSkyDoesNotBand() throws {
        func row(fine: Bool) throws -> [Int] {
            let mats = WorldMaterials(Atmosphere.make(.night, .clear, azimuth: 0, snowy: false), fogBase: 0, grid: false, fine: fine)
            // No clouds, stars or northern lights: the gradient alone.
            mats.sky.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: "wFx")
            let scene = SCNScene(), rig = SkyRig(scene: scene, materials: mats, waterLevel: 0, seaReach: 6000), camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.zNear = 0.3
            camera.camera?.zFar = 6000
            camera.simdPosition = SIMD3(0, 60, 0)
            camera.simdLook(at: SIMD3(100, 90, 100), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            scene.rootNode.addChildNode(camera)
            _ = rig.update(camera: camera.simdPosition, forward: SIMD3(0.7, 0, 0.7), snowy: false, now: 0)
            let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let (w, h) = (640, 480)
            let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .none).cgImage)
            let data = try #require(image.dataProvider?.data as Data?), bpp = image.bitsPerPixel / 8
            return (0..<w).map { Int(data[(h / 4) * image.bytesPerRow + $0 * bpp + 1]) }
        }
        func changes(_ r: [Int]) -> Int { zip(r, r.dropFirst()).filter { $0 != $1 }.count }
        let plain = try row(fine: false), fine = try row(fine: true)
        #expect((plain.max() ?? 0) > 0, "the sky is drawn")
        #expect(changes(plain) < 40, "plain: \(changes(plain))")
        #expect(changes(fine) > 100, "broken up: \(changes(fine))")
        #expect(zip(plain, fine).allSatisfy { abs($0 - $1) <= 2 })
    }

    /// The longest name a rider may have is all on their tag, and every tag's letters are the same size.
    @Test func aTagIsAsWideAsItsName() {
        func tag(_ name: String) -> CGSize { RetroTextures.label(emoji: "🚴", name: name, color: .white).size }
        let short = tag("Al"), long = tag("Maximilian Watts")
        let words = ("MAXIMILIAN WATTS" as NSString).size(withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 44, weight: .black)])
        #expect(long.width >= 112 + words.width + 20)
        #expect(short.width < 260)
        #expect(short.height == long.height)
    }

    /// A tag is the size it is in the world close to, no smaller than it can be read further off, and then gone; it keeps
    /// its foot over the rider's head.
    @Test func aFarTagCanBeRead() throws {
        let size = CGSize(width: 844, height: 390), picture = CGSize(width: 360, height: 112)
        let focal = NameTagFrame(fov: 60).focalLength(in: size)
        func at(_ z: Float) -> (frame: CGRect, opacity: CGFloat)? {
            NameTagOverlay.place(SIMD3(0, 1, -z), picture: picture, focal: focal, in: size)
        }
        let near = try #require(at(4)), far = try #require(at(30)), going = try #require(at(55))
        #expect(abs(near.frame.height - RetroTextures.labelHeight * focal / 4) < 0.01)
        #expect(far.frame.height == NameTagOverlay.least && far.opacity == 1)
        #expect(abs(far.frame.width / far.frame.height - 360.0 / 112) < 0.001)
        let foot = 195 - (1 - RetroTextures.labelHeight / 2) * focal / 30
        #expect(abs(far.frame.maxY - foot) < 0.01)
        #expect(going.opacity > 0 && going.opacity < 1)
        #expect(at(61) == nil && at(-3) == nil)
    }

    /// A bunch's names don't pile up: the nearest is kept, one behind it goes, and none flickers at the line.
    @Test func namesInABunchGiveWay() {
        let front = CGRect(x: 0, y: 0, width: 60, height: 20)
        func behind(_ x: CGFloat) -> [CGRect] { [front, front.offsetBy(dx: x, dy: 0)] }
        #expect(NameTagOverlay.covered(behind(20), was: [false, false]) == [false, true])
        #expect(NameTagOverlay.covered(behind(45), was: [false, false]) == [false, false])
        #expect(NameTagOverlay.covered(behind(45), was: [false, true]) == [false, true], "on its way out, not back yet")
        #expect(NameTagOverlay.covered(behind(55), was: [false, true]) == [false, false])
        // One that's hidden hides nothing itself.
        let third = front.offsetBy(dx: 58, dy: 0)
        #expect(NameTagOverlay.covered([front, front.offsetBy(dx: 30, dy: 0), third], was: [false, false, false]) == [false, true, false])
        // Beside the camera, or far off, a tag is there or gone, and doesn't flicker between the two.
        #expect(!NameTagOverlay.stands(0.5, was: false))
        #expect(NameTagOverlay.stands(0.5, was: true))
        #expect(NameTagOverlay.stands(1, was: false))
        #expect(!NameTagOverlay.stands(0.2, was: true))
    }
}
