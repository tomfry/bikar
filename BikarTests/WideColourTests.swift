import CoreGraphics
import Metal
import SceneKit
import Testing
import UIKit
import simd
import BikarCore
@testable import BikarApp
@testable import BikarEngine
@testable import BikarWorld

/// The ride in Display P3 (`WideColour`): what's believable stays as it was, strong colours go on past sRGB in their own
/// hue and never past P3, and a picture of it is right in other apps.
@MainActor
struct WideColourTests {
    /// Linear sRGB from a colour's hex.
    private func linear(_ hex: UInt32) -> SIMD3<Float> {
        func light(_ b: UInt32) -> Float { let v = Float(b & 255) / 255; return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
        return SIMD3(light(hex >> 16), light(hex >> 8), light(hex))
    }

    /// Linear extended sRGB as linear P3 (each space's own primaries, one white).
    private func p3(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let r: Float = 0.8224621 * c.x + 0.1775380 * c.y
        let g: Float = 0.0331941 * c.x + 0.9668058 * c.y
        let b: Float = 0.0170827 * c.x + 0.0723974 * c.y + 0.9105199 * c.z
        return SIMD3<Float>(r, g, b)
    }

    /// OKLab's lightness, chroma and hue (degrees).
    private func look(_ c: SIMD3<Float>) -> (light: Float, chroma: Float, hue: Float) {
        let l: Float = cbrtf(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z)
        let m: Float = cbrtf(0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z)
        let s: Float = cbrtf(0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z)
        let light: Float = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a: Float = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let b: Float = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return (light, hypotf(a, b), atan2f(b, a) * 180 / Float.pi)
    }

    /// Each as `bkWide` has it: in extended sRGB, or in P3.
    private func wide(_ colours: [SIMD3<Float>], _ to: WideColour.Numbers = .extended) throws -> [SIMD3<Float>] {
        var body = ""
        for (i, c) in colours.enumerated() { body += "out[\(i)] = float4(bkWide(float3(\(c.x), \(c.y), \(c.z)), \(to.rawValue)), 0.0);\n" }
        return try ShaderMathTests.run(WideColour.decl, body, count: colours.count).map { SIMD3($0.x, $0.y, $0.z) }
    }

    @Test func whatsBelievableStaysPut() throws {
        // White, grey, tarmac, black, four complexions, sandstone, brick, a dull green, a pale sky.
        let hexes: [UInt32] = [0xffffff, 0x808080, 0x3a3b3e, 0x000000, 0xf0c8a8, 0xc88a6a, 0x8a5a3c, 0x4a2c1e, 0xd9bf8e, 0xa8604a, 0x6f8a3c, 0xa8ccee]
        let colours: [SIMD3<Float>] = hexes.map(linear)
        for (c, w) in zip(colours, try wide(colours)) {
            #expect(simd_reduce_max(simd_abs(w - c)) < 0.004, "\(c) became \(w)")
        }
    }

    /// In SceneKit's own shaders too, which are compiled in an older Metal than a library's: they'd be its error colour.
    @Test func sceneKitCompilesIt() throws {
        let scene = SCNScene(), plane = SCNPlane(width: 4, height: 4), camera = SCNNode()
        let material = try #require(plane.firstMaterial)
        material.lightingModel = .constant
        material.shaderModifiers = [.fragment: """
        #pragma declaration
        \(WorldShaders.gradeDecl)
        #pragma body
        float4x4 k = float4x4(0.0);
        k[3].x = 2.0;
        _output.color = float4(bkGrade(float3(0.0, 0.5, 0.0), k), 1.0);
        """]
        scene.rootNode.addChildNode(SCNNode(geometry: plane))
        camera.camera = SCNCamera()
        camera.position.z = 2
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let shot = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: 32, height: 32), antialiasingMode: .none).cgImage)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(shot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let px = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        #expect(px[1] > 150 && px[0] < 100 && px[2] < 60, "\(px[0]) \(px[1]) \(px[2])")
    }

    @Test func strongColoursGoOnInTheirOwnHueAndStayInP3() throws {
        // A cobalt sky, a turquoise sea, a deep one, coral, hot pink, cyan, amber, red, yellow, green.
        let hexes: [UInt32] = [0x2f6fd0, 0x28a8b4, 0x0a5a90, 0xff6b5a, 0xff2e88, 0x22e4ff, 0xffb000, 0xd8342e, 0xffd820, 0x20b040]
        let colours: [SIMD3<Float>] = hexes.map(linear)
        for (c, w) in zip(colours, try wide(colours)) {
            let was = look(c), now = look(w)
            #expect(now.chroma > was.chroma * 1.02, "\(c): stronger")
            #expect(abs(now.light - was.light) < 0.03, "\(c): as light")
            let turn = abs(remainderf(now.hue - was.hue, 360))
            #expect(turn < 4, "\(c): \(turn)° of hue")
        }
        // Every colour there is, on a grid: none outside P3, and the same colour whichever numbers it's in.
        let all: [SIMD3<Float>] = (0..<216).map { (i: Int) -> SIMD3<Float> in
            let r = Float(i % 6), g = Float(i / 6 % 6), b = Float(i / 36)
            return SIMD3<Float>(r, g, b) / 5
        }
        for (w, p) in zip(try wide(all), try wide(all, .p3)) {
            #expect(p.min() >= 0 && p.max() < 1.0005, "\(p)")
            #expect(simd_reduce_max(simd_abs(p3(w) - p)) < 0.001, "the same colour either way: \(w), \(p)")
        }
    }

    /// The finish draws it only when it's asked to, so an sRGB screen's picture is exactly what it was.
    @Test func theFinishIsWideOnlyWhenAsked() throws {
        var grade = PostGrade()
        grade.basic = 1
        let plain = grade.basicMatrix
        grade.numbers = .extended
        let wide = grade.basicMatrix
        #expect(plain.columns.3 == SIMD4<Float>(repeating: 0))
        #expect(wide.columns.3.x == 1)
        #expect(wide.columns.0 == plain.columns.0)
        #expect(wide.columns.2 == plain.columns.2)
        func text(_ k: simd_float4x4) -> String {
            let columns: [SIMD4<Float>] = [k.columns.0, k.columns.1, k.columns.2, k.columns.3]
            let each: [String] = columns.map { "float4(\($0.x), \($0.y), \($0.z), \($0.w))" }
            return "float4x4(" + each.joined(separator: ", ") + ")"
        }
        let out = try ShaderMathTests.run(WorldShaders.gradeDecl, """
            float3 sea = float3(0.02, 0.39, 0.46), grey = float3(0.3);
            out[0] = float4(bkGrade(sea, \(text(plain))), 0.0);
            out[1] = float4(bkGrade(sea, \(text(wide))), 0.0);
            out[2] = float4(bkGrade(grey, \(text(plain))), 0.0);
            out[3] = float4(bkGrade(grey, \(text(wide))), 0.0);
            """, count: 4)
        #expect(out[0].min() >= 0 && out[1].x < -0.01, "\(out[0]) \(out[1])")
        #expect(simd_distance(out[2], out[3]) < 1e-5)
    }

    /// A picture drawn in P3 says so, and so does its JPEG; an sRGB one's stays sRGB.
    @Test func aSavedPictureSaysItsP3() throws {
        func picture(_ range: UIGraphicsImageRendererFormat.Range) -> UIImage {
            let f = UIGraphicsImageRendererFormat()
            f.preferredRange = range
            f.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: f).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        }
        func jpeg(_ i: UIImage) throws -> CGImage {
            try #require(ScenePhoto(image: i).jpeg(longestSide: 64).flatMap { UIImage(data: $0)?.cgImage })
        }
        let plain = picture(.standard), wide = plain.readAsP3
        #expect(wide.cgImage?.colorSpace?.name == CGColorSpace.displayP3)
        #expect(try jpeg(plain).colorSpace?.isWideGamutRGB == false)
        let back = try jpeg(wide)
        #expect(back.colorSpace?.name == CGColorSpace.displayP3, "\(String(describing: back.colorSpace))")
        // P3's whole red, as P3 reads it: not sRGB's.
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let ctx = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: p3, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(back, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let px = try #require(ctx.data?.assumingMemoryBound(to: UInt8.self))
        #expect(px[0] >= 250 && px[1] <= 6 && px[2] <= 6, "\(px[0]) \(px[1]) \(px[2])")
    }

    /// SceneKit's own view (no MetalFX: this simulator, a Mac on Automatic) draws P3 where the screen shows it, on a layer
    /// or in pixels that hold it, and goes back to sRGB.
    @Test func theRidesViewTakesItsScreensColours() throws {
        let view = BudgetedSCNView(frame: CGRect(x: 0, y: 0, width: 200, height: 100)), screen = UIScreen.main.traitCollection
        let numbers = view.colourNumbers
        print("[colour] gamut \(screen.displayGamut.rawValue), pixel format \(view.colorPixelFormat.rawValue), layer \(type(of: view.layer)): \(numbers)")
        #expect((numbers != .srgb) == (screen.displayGamut == .P3))
        #expect(!WideColour.shown(on: UITraitCollection(displayGamut: .SRGB)))
        #expect(WideColour.shown(on: UITraitCollection(displayGamut: .P3)))
        guard let layer = view.layer as? CAMetalLayer, !WideColour.holds(layer.pixelFormat) else { return }
        view.tag(.p3)
        #expect(view.inP3 && layer.colorspace?.name == CGColorSpace.displayP3)
        view.tag(.srgb)
        #expect(!view.inP3 && layer.colorspace?.name == CGColorSpace.sRGB)
    }

    /// Drawn through MetalFX, a P3 picture is as many bytes as an sRGB one and says what it is.
    @Test(.enabled(if: SceneUpscalerTests.canUpscale)) func theUpscalersLayerSaysWhatItsNumbersAre() throws {
        let u = try #require(SceneUpscaler())
        defer { u.stop() }
        let layer = u.display.metalLayer
        #expect(layer.pixelFormat == .bgra8Unorm_srgb && layer.colorspace?.name == CGColorSpace.sRGB)
        u.setP3(true)
        #expect(layer.pixelFormat == .bgra8Unorm_srgb && layer.colorspace?.name == CGColorSpace.displayP3)
    }
}
