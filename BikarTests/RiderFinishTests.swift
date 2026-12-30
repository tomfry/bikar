import SceneKit
import XCTest
import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// How the nearest riders take the light (`RiderFinish`).
@MainActor
final class RiderFinishTests: XCTestCase {
    override func setUp() async throws {
        await MainActor.run { RiderFinish.shown = true }
        try XCTSkipIf(RiderModel.levels == nil, "no authored rider in the bundle")
    }

    /// The costly part is yours and the nearest two others', however many ride close by.
    func testOnlyTheNearestHaveIt() {
        let riders = (0..<12).map { _ in RiderNode(look: .init(jersey: .red), label: nil) }
        for _ in 0..<40 { for (i, r) in riders.enumerated() { r.setCameraDistance(3 + Float(i) * 0.5) } }
        XCTAssertEqual(riders.filter { $0.finish > 0 }.count, 2)
        XCTAssertEqual(riders[0].finish, 1)
        XCTAssertEqual(RiderNode(look: .init(jersey: .red), label: nil).finish, 1, "yours, never told its distance")
    }

    /// The lower levels' riders have none of it.
    func testTheLowerLevelsGoWithout() {
        RiderFinish.shown = false
        defer { RiderFinish.shown = true }
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        r.eachLitMaterial { XCTAssertFalse(RiderFinish.has($0)); XCTAssertNil($0.shaderModifiers?[.surface]) }
    }

    /// Its shaders compile, and a jersey in one colour has light and shade across it.
    func testAJerseyHasFolds() throws {
        let with = try spread(finish: true), without = try spread(finish: false)
        XCTAssertGreaterThan(without, 0, "a rider is drawn")
        XCTAssertGreaterThan(with, without * 1.5)
    }

    /// How far a jersey's brightness rises and falls down its back, as a share of it (a slow turn of light to shade counts for
    /// nothing), from behind at noon.
    private func spread(finish: Bool) throws -> Double {
        RiderFinish.shown = finish
        // (The cloth's own picture has pockets and creases too, on any rider: not what this is about.)
        RiderModel.showsCloth = false
        defer { RiderFinish.shown = true; RiderModel.showsCloth = true }
        let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false), lights = RiderLights(a, cycling: false, shadows: nil)
        let mats = WorldMaterials(a, fogBase: 0, grid: false), scene = SCNScene()
        let r = RiderNode(look: .init(jersey: UIColor(red: 0, green: 0.7, blue: 0.8, alpha: 1)), label: nil)
        r.eachLitMaterial { mats.fog($0) }
        scene.rootNode.addChildNode(r.root)
        for n in [lights.ambient, lights.sun, lights.rim] { scene.rootNode.addChildNode(n) }
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 14
        camera.simdPosition = SIMD3(0.6, 2.2, 2.6)
        camera.simdLook(at: SIMD3(0, 1.24, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let picture = renderer.snapshot(atTime: 0, with: CGSize(width: 400, height: 400), antialiasingMode: .multisampling4X)
        if let folder = ProcessInfo.processInfo.environment["BIKAR_FINISH_PICTURES"] {
            try picture.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("finish-\(finish).png"))
        }
        let bitmap = try XCTUnwrap(JerseyArt.bitmap(try squared(picture)))
        var sum = 0.0, light = 0.0, count = 0.0
        func green(_ x: Int, _ y: Int) -> (Double, Bool) {
            let i = (y * bitmap.side + x) * 4, r = Double(bitmap.bytes[i]), g = Double(bitmap.bytes[i + 1])
            return (g, g > r * 1.5 && g > 30)
        }
        for y in 3..<bitmap.side - 3 { for x in 0..<bitmap.side {
            let (above, here, below) = (green(x, y - 3), green(x, y), green(x, y + 3))
            if above.1, here.1, below.1 { sum += abs(2 * here.0 - above.0 - below.0); light += here.0; count += 1 }
        } }
        return count > 500 ? sum / light : 0
    }

    private func squared(_ image: UIImage) throws -> CGImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let size = CGSize(width: 256, height: 256)
        return try XCTUnwrap(UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage)
    }
}
