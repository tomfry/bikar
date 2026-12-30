import Foundation
import Metal
import SceneKit
import Synchronization
import Testing
import BikarCore
import UIKit
@testable import BikarApp
@testable import BikarEngine
@testable import BikarWorld

/// The ride's picture brought up to the screen's resolution with MetalFX (`SceneUpscaler`): the ride view finds where a
/// point lands on screen as SceneKit's own view does, hands its scene to the upscaler and keeps answering for it, and
/// the upscaler draws the scene with its delegate at the screen's pixels and snapshots what it shows.
@MainActor
struct SceneUpscalerTests {
    /// Whether this GPU can run the spatial scaler (not the simulator's, nor an Intel Mac's).
    nonisolated static let canUpscale = SceneUpscaler.supports(MTLCreateSystemDefaultDevice())

    /// The ride's camera: its near and far planes, looking along a road from beside it.
    private func camera() -> SCNNode {
        let c = SCNCamera()
        c.zNear = 0.3
        c.zFar = 3000
        c.fieldOfView = 48
        let node = SCNNode()
        node.camera = c
        node.simdPosition = SIMD3(12, 4, 30)
        node.simdLook(at: SIMD3(0, 1, -40))
        return node
    }

    /// Counts the frames SceneKit asks the delegate to move the scene for.
    final class Frames: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
        let count = Mutex(0)
        func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) { count.withLock { $0 += 1 } }
    }

    #if targetEnvironment(macCatalyst)
    @Test func automaticPacesTheMacWindowDirectly() {
        let automatic = GraphicsProfile(.ultra, adaptive: true)
        #expect(automatic.frameRate == 60)
        if !ProcessInfo.processInfo.arguments.contains("-bikar-pixels") {
            #expect(automatic.pixelBudget == GraphicsProfile.macPixels(gpu: MTLCreateSystemDefaultDevice()?.name ?? ""))
            #expect(GraphicsProfile(.ultra).pixelBudget >= automatic.pixelBudget)
        }
        if LaunchFlags.metalFX == nil { #expect(!automatic.upscaled) }
    }
    #endif

    @Test func labelProjectionMatchesTheCameraInBothOrientations() throws {
        let node = camera()
        let lens = try #require(node.camera)
        for size in [CGSize(width: 840, height: 450), CGSize(width: 450, height: 840)] {
            lens.projectionDirection = size.width > size.height ? .vertical : .horizontal
            let projection = simd_float4x4(lens.projectionTransform(withViewportSize: size))
            let clip = projection * SIMD4<Float>(1.2, 0.7, -9, 1)
            let points = NameTagFrame(fov: lens.fieldOfView).focalLength(in: size) / 9
            #expect(abs(CGFloat(clip.x / clip.w) * size.width / 2 - 1.2 * points) < 0.01)
            #expect(abs(CGFloat(clip.y / clip.w) * size.height / 2 - 0.7 * points) < 0.01)
        }
    }

    @Test func theRideViewProjectsAsSceneKitDoes() {
        let scene = SCNScene()
        let cam = camera()
        scene.rootNode.addChildNode(cam)
        let view = SCNView(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
        view.scene = scene
        view.pointOfView = cam
        SCNTransaction.flush()
        for p in [SIMD3<Float>(0, 1, -40), SIMD3(-6, 0, 10), SIMD3(20, 8, -300), SIMD3(3, 2, 25), SIMD3(-1500, 30, -1800)] {
            let theirs = SIMD3<Float>(view.projectPoint(SCNVector3(p)))
            let ours = BudgetedSCNView.project(p, pov: cam, size: view.bounds.size)
            #expect(abs(theirs.x - ours.x) < 0.01, "x of \(p)")
            #expect(abs(theirs.y - ours.y) < 0.01, "y of \(p)")
            #expect(abs(theirs.z - ours.z) < 1e-4, "depth of \(p)")
            // And back: the ray through a point of the view (Bikar Maps' Street View picks what's under the pointer).
            let back = BudgetedSCNView.unproject(ours, pov: cam, size: view.bounds.size)
            #expect(simd_distance(back, p) < 0.01 + 0.001 * simd_distance(p, cam.simdPosition), "back to \(p)")
            let theirsBack = SIMD3<Float>(view.unprojectPoint(SCNVector3(ours)))
            #expect(simd_distance(back, theirsBack) < 0.01 + 0.001 * simd_distance(p, cam.simdPosition), "as SceneKit unprojects \(p)")
        }
    }

    /// A Mac's Automatic draws a full-screen ride on a 14-inch MacBook Pro (1512 × 982 points) at 1.7 pixels a point or more on
    /// a Pro chip and 1.4 on a plain one, never down at 1.2.
    @Test func aPictureIsDrawnAtNearTheScreensPixels() {
        func scale(_ w: CGFloat, _ h: CGFloat, _ screen: CGFloat, _ most: CGFloat, _ budget: CGFloat) -> CGFloat {
            BudgetedSCNView.scale(points: w * h, screen: screen, maxScale: most, budget: budget)
        }
        for gpu in ["Apple M3 Pro", "Apple M5 Pro", "Apple M4 Max", "Apple M3 Ultra"] {
            #expect(scale(1512, 982, 2, GraphicsProfile(.ultra).maxScale, GraphicsProfile.macPixels(gpu: gpu)) > 1.7, "\(gpu)")
        }
        #expect(scale(1512, 982, 2, GraphicsProfile(.ultra).maxScale, GraphicsProfile.macPixels(gpu: "Apple M4")) > 1.4)
    }

    /// A white board across a dark ground at a slant, through the ride's HDR camera: how hard its steepest steps are (the
    /// share of pixels along its edge that are nearly all board or all ground), plain and with the edges smoothed.
    @Test func edgesAreSmoothedInTheFinishedPicture() throws {
        let device = try #require(MTLCreateSystemDefaultDevice()), (w, h) = (480, 320)
        func draw(_ smooth: Bool) throws -> [UInt8] {
            let scene = SCNScene(), lens = SCNCamera(), eye = SCNNode(), board = SCNNode(geometry: SCNPlane(width: 3, height: 1))
            scene.background.contents = UIColor.black
            board.geometry?.firstMaterial?.lightingModel = .constant
            board.eulerAngles.z = 0.17
            scene.rootNode.addChildNode(board)
            lens.wantsHDR = true
            lens.wantsExposureAdaptation = false
            eye.camera = lens
            eye.simdPosition = SIMD3(0, 0, 3)
            scene.rootNode.addChildNode(eye)
            let r = SCNRenderer(device: device, options: nil)
            r.scene = scene
            r.pointOfView = eye
            if smooth { r.technique = try #require(EdgeSmoothing.technique(device)) }
            let cg = try #require(r.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .multisampling2X).cgImage)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            var px = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return px
        }
        func between(_ p: [UInt8]) -> Int { stride(from: 1, to: p.count, by: 4).filter { p[$0] > 40 && p[$0] < 215 }.count }
        func bright(_ p: [UInt8]) -> Int { stride(from: 1, to: p.count, by: 4).filter { p[$0] >= 215 }.count }
        let plain = try draw(false), smooth = try draw(true)
        #expect(bright(plain) > 5000, "the board is drawn")
        #expect(abs(bright(plain) - bright(smooth)) < bright(plain) / 20, "and is as big and as bright: \(bright(plain)), \(bright(smooth))")
        #expect(between(smooth) > between(plain) * 5 / 4, "more steps between the board and the ground: \(between(plain)), \(between(smooth))")
        for level in GraphicsQuality.allCases { #expect(GraphicsProfile(level).smoothsEdges == (level != .smooth)) }
    }

    /// (4× only where there are no sun's shadows: SceneKit doesn't draw them with it.)
    @Test func anUpscaledPictureIsAntiAliased() {
        for level in GraphicsQuality.allCases where GraphicsProfile(level).upscaledAntialiasing == .multisampling4X {
            #expect(GraphicsProfile(level).sunShadows == nil)
        }
        #expect(GraphicsProfile(.smooth).upscaledAntialiasing == .multisampling4X)
        #expect(GraphicsProfile(.balanced).upscaledAntialiasing == .multisampling2X)
        for level in [GraphicsQuality.spectacular, .ultra] {
            #expect(GraphicsProfile(level).upscaledAntialiasing == GraphicsProfile(level).antialiasing)
        }
    }

    @Test(.enabled(if: canUpscale)) func theRideViewHandsItsSceneToTheUpscaler() throws {
        let view = BudgetedSCNView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        let u = try #require(SceneUpscaler())
        defer { u.stop() }
        view.upscale(with: u)
        let scene = SCNScene()
        let cam = camera()
        scene.rootNode.addChildNode(cam)
        let frames = Frames()
        view.show(scene, delegate: frames, camera: cam)
        // SceneKit's own view draws nothing: the upscaler's renderer has the scene, its delegate and its camera.
        #expect(view.scene == nil)
        #expect(!view.isPlaying)
        #expect(u.renderer.scene === scene)
        #expect(u.renderer.pointOfView === cam)
        #expect(u.renderer.delegate === frames)
        #expect(u.display.superview === view)
        // What others ask of the view.
        #expect(view.pointOfView === cam)
        view.drawnAntialiasing = .multisampling2X
        #expect(view.drawnAntialiasing == .multisampling2X)
        #expect(u.samples == 2)
        view.drawnFramesPerSecond = 30
        #expect(u.framesPerSecond == 30)
        view.showsStatistics = true
        #expect(u.renderer.showsStatistics)
        let p = SIMD3<Float>(1, 1, -20)
        #expect(SIMD3<Float>(view.projectPoint(SCNVector3(p))) == BudgetedSCNView.project(p, pov: cam, size: view.bounds.size))
    }

    @Test(.enabled(if: canUpscale)) func theUpscalerDrawsTheSceneAtTheScreensPixels() async throws {
        let u = try #require(SceneUpscaler())
        defer { u.stop() }
        let scene = SCNScene()
        scene.background.contents = UIColor(red: 1, green: 0, blue: 0, alpha: 1)
        let cam = camera()
        scene.rootNode.addChildNode(cam)
        // A white board filling the middle of the view.
        let board = SCNNode(geometry: SCNPlane(width: 4, height: 2))
        board.geometry?.firstMaterial?.lightingModel = .constant
        board.geometry?.firstMaterial?.diffuse.contents = UIColor(white: 1, alpha: 1)
        board.simdPosition = cam.simdPosition + cam.simdWorldFront * 6
        board.simdOrientation = cam.simdOrientation
        scene.rootNode.addChildNode(board)
        let frames = Frames()
        u.renderer.scene = scene
        u.renderer.pointOfView = cam
        u.renderer.delegate = frames
        u.setSamples(2)
        // 320 × 180 points drawn at 1× and shown on a 2.5× screen.
        u.resize(points: CGSize(width: 320, height: 180), scale: 1, screen: 2.5)
        #expect(u.sizes.input == SIMD2(320, 180))
        #expect(u.sizes.output == SIMD2(800, 450))
        u.setShown(true)
        var shot: CGImage?
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if frames.count.withLock({ $0 }) > 3, let image = u.snapshot()?.cgImage {
                shot = image
                break
            }
        }
        let image = try #require(shot, "the upscaler drew frames and snapshotted one")
        #expect(image.width == 800)
        #expect(image.height == 450)
        let data = try #require(image.dataProvider?.data as Data?)
        func pixel(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            let i = y * image.bytesPerRow + x * 4
            return (data[i + 2], data[i + 1], data[i])
        }
        // The board in the middle, the sky's red in the corner.
        let middle = pixel(400, 225), corner = pixel(10, 10)
        #expect(middle.r > 240 && middle.g > 240 && middle.b > 240, "the board: \(middle)")
        #expect(corner.r > 240 && corner.g < 16 && corner.b < 16, "the sky: \(corner)")
        // A ride's picture knows its size at once, and is waited for and encoded off the main thread.
        let photo = ScenePhoto(try #require(u.capture()))
        let size = photo.size(longestSide: 2048)
        #expect(size.width == 800 && size.height == 450)
        let jpeg = await Task.detached { photo.jpeg(longestSide: 400, overlay: nil) }.value
        let encoded = try #require(jpeg)
        let small = try #require(UIImage(data: encoded))
        #expect(small.cgImage?.width == 400)
        // Once off screen, it draws no more.
        u.setShown(false)
        try await Task.sleep(for: .milliseconds(100))
        let stopped = frames.count.withLock { $0 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(frames.count.withLock { $0 } == stopped)
    }
}
