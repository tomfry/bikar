import Metal
import SceneKit
import Testing
import UIKit
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What's finer than a pixel goes quietly: the road's grass and flowers into the ground (`WorldShaders.coverMark`), a wheel's
/// spokes to a haze (`RiderModel.bladeMaterial`).
@MainActor
struct FineDetailTests {
    /// How many pixels are lit above the level of the eye and under it.
    private func lit(_ node: SCNNode, _ mats: WorldMaterials?) throws -> (over: Int, under: Int, sum: Double) {
        let (w, h) = (300, 300)
        let device = try #require(MTLCreateSystemDefaultDevice()), scene = SCNScene(), eye = SCNNode()
        scene.background.contents = UIColor.black
        scene.rootNode.addChildNode(node)
        eye.camera = SCNCamera()
        eye.camera?.zNear = 0.2
        eye.camera?.zFar = 1000
        eye.camera?.fieldOfView = 20
        scene.rootNode.addChildNode(eye)
        mats?.update(head: .zero, dir: SIMD3(0, 0, -1), lamps: [], flash: 0, camera: .zero, coverReach: SIMD2(30, 45))
        let r = SCNRenderer(device: device, options: nil)
        r.scene = scene
        r.pointOfView = eye
        let px = try OwnNormalTests.bytes(r.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .none), colour: true)
        let light = stride(from: 0, to: px.count, by: 4).map { Double(px[$0 + 1]) }
        return (light.prefix(w * h / 2 - w).count { $0 > 8 }, light.suffix(w * h / 2 - w).count { $0 > 8 }, light.reduce(0, +) / 255)
    }

    @Test func grassSinksBeforeItIsFinerThanAPixel() throws {
        let mats = WorldMaterials(Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), fogBase: 0, grid: false)
        func tuft(_ away: Float, marked: Bool) throws -> (over: Int, under: Int, sum: Double) {
            var tuft = MeshData(), all = MeshData()
            tuft.box(SIMD3(0, 0.05, 0), SIMD3(1, 1, 0.1), SIMD3(0.4, 0.6, 0.2), uv: SIMD2(0, 1.2))
            all.append(tuft, .place(SIMD3(0, 0, -away), yaw: 0, scale: 1), phase: 1.5 + (marked ? WorldShaders.coverMark : 0))
            return try lit(try #require(all.makeGeometry()).node(mats.animated), mats)
        }
        let near = try tuft(20, marked: true), far = try tuft(60, marked: true), tree = try tuft(60, marked: false)
        #expect(near.over > 200 && near.under == 0, "stands near by: \(near)")
        #expect(far.over == 0 && far.under > 20, "is under the ground far off: \(far)")
        #expect(tree.over > 20 && tree.under == 0, "and only the road's cover does: \(tree)")
    }

    /// The pack's wheels are drawn without spokes; the near ones keep theirs.
    @Test func theLighterWheelsHaveNone() throws {
        let levels = try #require(RiderModel.levels)
        #expect(levels[0].blades != nil)
        #expect(levels.dropFirst().allSatisfy { $0.blades == nil && $0.spokes == 0 && $0.wheel != nil })
    }
}
