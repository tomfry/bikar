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

/// The shaders' own sums, run by themselves on the GPU: the helpers' text as the world's shaders have it, compiled into
/// a small kernel that writes down what they give.
@MainActor
struct ShaderMathTests {
    /// What `body` leaves in `out[0..<count]`, after the helpers in `decl`.
    static func run(_ decl: String, _ body: String, count: Int) throws -> [SIMD4<Float>] {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let library = try device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        \(decl)
        kernel void go(device float4 *out [[buffer(0)]]) {
        \(body)
        }
        """, options: nil)
        let pipeline = try device.makeComputePipelineState(function: #require(library.makeFunction(name: "go")))
        let buffer = try #require(device.makeBuffer(length: count * 16, options: .storageModeShared))
        let cb = try #require(device.makeCommandQueue()?.makeCommandBuffer()), e = try #require(cb.makeComputeCommandEncoder())
        e.setComputePipelineState(pipeline)
        e.setBuffer(buffer, offset: 0, index: 0)
        e.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return Array(UnsafeBufferPointer(start: buffer.contents().bindMemory(to: SIMD4<Float>.self, capacity: count), count: count))
    }

    /// A picture laid on the ground from the side isn't mirrored: its right is the world's +z on a face that looks along x
    /// and +x on one that looks along z, whichever way each looks, and a bump that leans right leans there.
    @Test func rocksBumpsLeanTheSameWayOnBothSidesOfACrag() throws {
        let level = try #require(GraphicsProfile(.spectacular).groundPhotos)
        let out = try Self.run(GroundPhotos.decl(level), """
            float3 t = normalize(float3(0.5, 0.0, 1.0));
            out[0] = float4(bkKBumps(t, float3(1.0, 0.0, 0.0), 0, 1.0), 0.0);
            out[1] = float4(bkKBumps(t, float3(-1.0, 0.0, 0.0), 0, 1.0), 0.0);
            out[2] = float4(bkKBumps(t, float3(0.0, 0.0, 1.0), 2, 1.0), 0.0);
            out[3] = float4(bkKBumps(t, float3(0.0, 0.0, -1.0), 2, 1.0), 0.0);
            """, count: 4)
        #expect(out[0].x > 0 && out[0].z > 0.3)
        #expect(out[1].x < 0 && out[1].z > 0.3)
        #expect(out[2].z > 0 && out[2].x > 0.3)
        #expect(out[3].z < 0 && out[3].x > 0.3)
    }

    /// The fog's colour under a high sun is the horizon's, exactly; under a low one, towards it, brighter.
    @Test func theMistHoldsNoSunUnderAHighOne() throws {
        let out = try Self.run(WorldShaders.fogDecl, """
            float3 h = float3(0.0, 1.0, 0.0), g = float3(1.0, 0.0, 0.0);
            float3 high = normalize(float3(0.6, 0.8, 0.0)), low = normalize(float3(1.0, 0.15, 0.0));
            out[0] = float4(bkFogColor(normalize(float3(1.0, 0.1, 0.0)), high, h, g), 0.0);
            out[1] = float4(bkFogColor(normalize(float3(1.0, 0.1, 0.0)), low, h, g), 0.0);
            """, count: 2)
        #expect(out[0] == SIMD4(0, 1, 0, 0))
        #expect(out[1].x > 0.5)
    }

    /// Far country goes the air's colour first and the horizon's where the fog has closed; a map whose fog is its own colour
    /// has only that. The fog's limit rides in the same number.
    @Test func theDistanceIsTheAirsColour() throws {
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        a.horizon = SIMD3(0.4, 0.7, 0.9)
        a.distance = SIMD3(0.1, 0.3, 0.7)
        a.fogMax = 0.92
        var own = a
        own.fogColor = SIMD3(0.5, 0.2, 0.1)
        own.distance = own.fogColor
        let k = WorldMaterials.fogPacked(a), plain = WorldMaterials.fogPacked(own)
        let out = try Self.run(WorldShaders.fogDecl, """
            float3 h = float3(0.4, 0.7, 0.9), level = float3(1.0, 0.0, 0.0);
            out[0] = float4(bkAir(level, h, \(k), 0.2), 0.0);
            out[1] = float4(bkAir(level, h, \(k), 1.0), 0.0);
            out[2] = float4(bkAir(normalize(float3(1.0, 0.5, 0.0)), h, \(k), 1.0), 0.0);
            out[3] = float4(bkAir(level, h, \(plain), 0.2), 0.0);
            out[4] = float4(bkFog(float3(0.0), level, 1e6, float4(0.001, 0.002, 0.0, \(k))), bkFog(float3(0.0), level, 1e6, float4(0.001, 0.002, 0.0, \(plain))), 0.0, 0.0);
            """, count: 5)
        let air = SIMD4<Float>(0.1, 0.3, 0.7, 0), horizon = SIMD4<Float>(0.4, 0.7, 0.9, 0)
        #expect(simd_distance(out[0], air) < 0.02)
        #expect(simd_distance(out[1], horizon) < 1e-5)
        #expect(simd_distance(out[2], air) < 0.02)
        #expect(simd_distance(out[3], horizon) < 1e-5)
        #expect(abs(out[4].x - 0.92) < 1e-4 && abs(out[4].y - 0.92) < 1e-4)
    }

    /// A grade as the shaders' text has it.
    private static func text(_ k: simd_float4x4) -> String {
        let c = [k.columns.0, k.columns.1, k.columns.2, k.columns.3]
        return "float4x4(" + c.map { "float4(\($0.x), \($0.y), \($0.z), \($0.w))" }.joined(separator: ", ") + ")"
    }

    /// What a grade makes of some colours.
    private static func graded(_ colours: [SIMD3<Float>], _ k: simd_float4x4) throws -> [SIMD3<Float>] {
        let body = colours.enumerated().map { "out[\($0)] = float4(bkGrade(float3(\($1.x), \($1.y), \($1.z)), \(text(k))), 0.0);" }
        return try run(WorldShaders.gradeDecl, body.joined(separator: "\n"), count: colours.count).map { SIMD3($0.x, $0.y, $0.z) }
    }

    /// The finish: a look that changes nothing leaves a colour as it was; a real one keeps a middling grey, deepens the darks
    /// without closing them, never goes back on itself, and ends in white without cutting anything off.
    @Test func theFinishDeepensTheDarksAndKeepsTheLights() throws {
        var grade = PostGrade()
        #expect(grade.basicMatrix == simd_float4x4(0), "Basic has none until the theme asks for it")
        let red = SIMD3<Float>(0.3, 0.1, 0.1)
        #expect(try Self.graded([red], grade.basicMatrix)[0] == red)
        grade.look = .none
        #expect(simd_distance(try Self.graded([red], grade.matrix)[0], red) < 1e-5)

        grade.look.contrast = 0.34
        grade.look.blacks = 0.25
        let steps = (0...200).map { Float($0) * 0.02 }
        let out = try Self.graded(steps.map { SIMD3(repeating: $0) }, grade.matrix).map(\.x)
        #expect(zip(out, out.dropFirst()).allSatisfy { $0 <= $1 + 1e-5 }, "it never goes back on itself")
        #expect(out[0] == 0 && out.max()! <= 1)
        let greys = try Self.graded([0.002, 0.02, 0.18, 0.5, 1].map { SIMD3(repeating: $0) }, grade.matrix).map(\.x)
        #expect(greys[0] > 0.0004 && greys[0] < 0.0008, "a quarter of black's light is kept: deep, not closed")
        #expect(greys[1] < 0.012)
        #expect(abs(greys[2] - 0.18) < 0.001)
        #expect(greys[3] > 0.58)
        #expect(greys[4] > 0.93 && greys[4] < 1, "there's room left over white")
    }

    /// A spectator's hand and cheek are one skin: a light one and a dark one, facing the sun, side on to it and turned from it,
    /// by day and at sunset, the finished picture's hand is within a few hundredths of the cheek, and neither goes orange.
    @Test func aHandIsTheSameSkinAsTheFace() throws {
        let theme = try #require(MapTheme.bundledBase?.post.grade)
        func screen(_ c: SIMD3<Float>) -> SIMD3<Float> { SIMD3((0..<3).map { c[$0] < 0.0031308 ? 12.92 * c[$0] : 1.055 * pow(min(c[$0], 1), 1 / 2.4) - 0.055 }) }
        // Corners as they face in the owner's frame (they look along -z): the cheeks; the palms and backs of hands that clap or hang.
        let cheeks: [SIMD3<Float>] = [SIMD3(0, 0, -1), SIMD3(0.6, 0.1, -0.8), SIMD3(-0.6, 0.1, -0.8)]
        let hands: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0.5, 0.8, -0.2), SIMD3(0, -0.4, -0.9)]
        for time in [TimeOfDay.day, .sunset] {
            let a = Atmosphere.make(time, .clear, azimuth: 0, snowy: false)
            let k = PostGrade(theme: theme, sky: a, morning: false).matrix
            let lift = Float(MapTheme.bundledBase?.shading.shade.lift ?? 0) * RiderLights.shadeBack(a)
            for hex in [UInt32(0xDEAA84), 0x74412B] {
                let own = Atmosphere.lin(hex)
                for (place, turn) in [("facing the sun", Float.pi), ("side on", .pi / 2), ("turned from it", 0)] {
                    // The sun where that puts it, as high as it is.
                    let up = a.sunDir.y, flat = (1 - up * up).squareRoot(), sun = SIMD3(flat * sin(turn), up, flat * cos(turn))
                    func f(_ v: SIMD3<Float>) -> String { "float3(\(v.x), \(v.y), \(v.z))" }
                    let body = (cheeks + hands).enumerated().map { i, n in """
                        {
                            float3 N = bkSkinFacing(normalize(\(f(n))));
                            float3 light = \(f(a.sunColor)) * bkSkinSun(dot(N, \(f(sun)))) + mix(\(f(a.ambGround)), \(f(a.ambSky)), N.y * 0.5 + 0.5);
                            out[\(i)] = float4(bkGrade(bkSkinTone(\(f(own)) * bkSkinLight(light) * (1.0 + \(lift) * bkSkinShade(dot(N, \(f(sun)))))), \(Self.text(k))), 0.0);
                        }
                        """ }.joined(separator: "\n")
                    let out = try Self.run(WorldShaders.gradeDecl + "\n" + CrowdRig.skinFacing + "\n" + CrowdRig.skinLight, body, count: 7).map { screen(SIMD3($0.x, $0.y, $0.z)) }
                    let cheek = out[..<3].reduce(.zero, +) / 3, hand = out[3...].reduce(.zero, +) / 4
                    print("skin \(time) \(String(hex, radix: 16)) \(place): cheek \(cheek * 255), hand \(hand * 255)")
                    #expect(simd_reduce_max(simd_abs(cheek - hand)) < 0.06, "\(time), \(place): cheek \(cheek), hand \(hand)")
                    for (i, c) in out.enumerated() {
                        #expect(simd_reduce_max(simd_abs(c - cheek)) < (place == "facing the sun" ? 0.05 : 0.12), "\(time), \(place), corner \(i): \(c) against \(cheek)")
                        // (In the near dark, a few steps out of 255, a hue is nothing the eye sees.)
                        #expect(c.x < 0.1 || c.z / c.x > 0.6 * screen(own).z / screen(own).x, "\(time), \(place), corner \(i) is orange: \(c)")
                    }
                }
            }
        }
    }

    /// Vibrance is for the dull colours: a strong one, a grey and skin hardly change, and no colour's hue is turned.
    @Test func vibranceIsForTheDullColours() throws {
        func strength(_ c: SIMD3<Float>) -> Float { (c.max() - c.min()) / c.max() }
        var grade = PostGrade()
        grade.look = .none
        grade.look.vibrance = 0.8
        let dullGreen = SIMD3<Float>(0.16, 0.2, 0.13), strong = SIMD3<Float>(0.04, 0.12, 0.5)
        let grey = SIMD3<Float>(0.2, 0.2, 0.2), skin = SIMD3<Float>(0.5, 0.29, 0.2), tarmac = SIMD3<Float>(0.05, 0.049, 0.052)
        let colours = [dullGreen, strong, grey, skin, tarmac]
        let out = try Self.graded(colours, grade.matrix)
        let gain = zip(out, colours).map { strength($0) / max(strength($1), 1e-4) }
        #expect(gain[0] > 1.35, "a dull green is made much stronger")
        #expect(gain[1] < 1.1)
        #expect(simd_distance(out[2], grey) < 1e-5)
        #expect(gain[3] < 1.22, "skin stays skin")
        #expect(strength(out[4]) < 0.09, "tarmac stays grey")
    }

    /// Brighter than the screen, an amber light eases towards white but stays amber: cut off a channel at a time it's yellow.
    @Test func theBrightestKeepTheirHue() throws {
        var grade = PostGrade()
        grade.look = .none
        let sun = SIMD3<Float>(2, 1, 0.3)
        grade.hue = 0
        let cut = try Self.graded([sun], grade.matrix)[0]
        grade.hue = 0.5
        let kept = try Self.graded([sun], grade.matrix)[0]
        #expect(cut.y > 0.88 && cut.x < 1)
        #expect(kept.y > 0.6 && kept.y < 0.75 && kept.x > 0.95 && kept.x < 1)
    }

    /// The levels with camera effects show the very curve Basic's shaders draw: SceneKit's tone mapping and its table, as
    /// `PostGrade.put` sets them, against `bkGrade`.
    @Test func theCameraShowsTheSameFinishAsBasic() throws {
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        var grade = PostGrade()
        grade.look.vibrance = 0.6
        grade.look.contrast = 0.3
        grade.look.blacks = 0.3
        grade.look.exposure = 1.1
        grade.look.warmth = 0.3
        let table = try #require(GradeTable(device)?.made(grade))
        let colours: [SIMD3<Float>] = [SIMD3(repeating: 0.02), SIMD3(repeating: 0.18), SIMD3(repeating: 0.8), SIMD3(0.1, 0.3, 0.05),
                                       SIMD3(0.1, 0.2, 0.6), SIMD3(0.5, 0.3, 0.2), SIMD3(1.6, 0.9, 0.3), SIMD3(0.05, 0.03, 0.04)]
        let want = try Self.graded(colours, grade.matrix)
        // A row of patches, 32 pixels each, one a colour.
        let scene = SCNScene(), camera = SCNNode(), cam = SCNCamera(), n = colours.count
        cam.usesOrthographicProjection = true
        cam.orthographicScale = 0.5
        cam.wantsHDR = true
        cam.wantsExposureAdaptation = false
        grade.put(on: cam, table: table)
        camera.camera = cam
        camera.simdPosition = SIMD3(Float(n) / 2, 0.5, 5)
        scene.rootNode.addChildNode(camera)
        for (i, c) in colours.enumerated() {
            let m = SCNMaterial(), patch = SCNNode(geometry: SCNPlane(width: 1, height: 1))
            m.lightingModel = .constant
            m.shaderModifiers = [.fragment: "_output.color = float4(\(c.x), \(c.y), \(c.z), 1.0);"]
            patch.geometry?.materials = [m]
            patch.simdPosition = SIMD3(Float(i) + 0.5, 0.5, 0)
            scene.rootNode.addChildNode(patch)
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 32 * n, height: 32, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let target = try #require(device.makeTexture(descriptor: d))
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        for frame in 0..<3 {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            let cb = try #require(queue.makeCommandBuffer())
            renderer.render(atTime: Double(frame), viewport: CGRect(x: 0, y: 0, width: 32 * n, height: 32), commandBuffer: cb, passDescriptor: pass)
            cb.commit()
            cb.waitUntilCompleted()
        }
        for (i, colour) in colours.enumerated() {
            var px = [Float16](repeating: 0, count: 4)
            target.getBytes(&px, bytesPerRow: 32 * n * 8, from: MTLRegionMake2D(i * 32 + 16, 16, 1, 1), mipmapLevel: 0)
            let got = SIMD3(Float(px[0]), Float(px[1]), Float(px[2]))
            #expect(simd_distance(got, want[i]) < 0.012, "\(colour) is \(got) on the camera, \(want[i]) in the shaders")
        }
    }

    /// A white line and a jersey by day are under what glows, however the table's exposure lifts them (`PostGrade.glow`).
    @Test func theTablesExposureMakesNothingGlow() throws {
        let day = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false), camera = SCNCamera()
        camera.wantsHDR = true
        PostGrade.glow(day, share: 0.5, on: camera)
        #expect(abs(camera.bloomThreshold - CGFloat(day.bloomThreshold)) < 1e-4)
        let table = try #require(GradeTable()?.made(PostGrade()))
        PostGrade().put(on: camera, table: table)
        PostGrade.glow(day, share: 0.5, on: camera)
        #expect(abs(camera.bloomThreshold - CGFloat(day.bloomThreshold) * exp2(camera.exposureOffset)) < 1e-3)
        // Balanced has none on a clear day, and all of it with a low sun, in rain and at night.
        #expect(!GraphicsProfile(.balanced).glowsByDay && GraphicsProfile(.spectacular).glowsByDay && GraphicsProfile(.ultra).glowsByDay)
        for (time, weather) in [(TimeOfDay.day, Weather.clear), (.sunrise, .clear), (.sunset, .clear), (.night, .clear), (.day, .rain)] {
            let sky = Atmosphere.make(time, weather, azimuth: 0, snowy: false)
            PostGrade.glow(sky, share: 0.5, byDay: false, on: camera)
            let whole = CGFloat(sky.bloomIntensity * 0.5)
            #expect(abs(camera.bloomIntensity - (time == .day && weather == .clear ? 0 : whole)) < 1e-4, "\(time) \(weather)")
        }
        #expect(abs(camera.bloomIntensity - CGFloat(day.bloomIntensity) * 0.5) < 1e-4)
    }

    /// Without a glow by day, it comes back as the evening does and goes with the dawn: a little at a time, never a jump.
    @Test func theGlowComesBackWithTheEvening() throws {
        let c = DayCycle(time: .day, weather: .clear, azimuth: 0, snowy: false, mars: false, shared: false,
                         bakedSun: Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).sunDir)
        let camera = SCNCamera()
        func glow(_ m: Double) -> CGFloat { PostGrade.glow(c.atmosphere(at: m), share: 0.5, byDay: false, on: camera); return camera.bloomIntensity }
        #expect(glow(25) == 0 && glow(53) > 0.2 && glow(65) > 0.2)
        // (The sky moves on five times a second, 0.0033 of a minute.)
        var last = glow(0), most: CGFloat = 0, starts = 0.0
        for i in 1...22_500 {
            let m = Double(i) / 300, now = glow(m)
            most = max(most, abs(now - last))
            if last == 0, now > 0, starts == 0 { starts = m }
            last = now
        }
        #expect(most < 0.004, "a step of \(most)")
        #expect(starts > 36 && starts < 50, "\(starts)")

        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        let scene = SCNScene(), eye = SCNNode()
        eye.camera = camera
        camera.wantsHDR = true
        scene.background.contents = UIColor.orange
        scene.rootNode.addChildNode(eye)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 1280, height: 590, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        let target = try #require(device.makeTexture(descriptor: d))
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        var took: [Double] = []
        for i in 0..<60 {
            _ = glow(i < 30 ? 25 : starts + Double(i - 30) / 300)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            let cb = try #require(queue.makeCommandBuffer()), from = CACurrentMediaTime()
            renderer.render(atTime: Double(i) / 60, viewport: CGRect(x: 0, y: 0, width: 1280, height: 590), commandBuffer: cb, passDescriptor: pass)
            cb.commit(); cb.waitUntilCompleted()
            took.append((CACurrentMediaTime() - from) * 1000)
        }
        print("[glow] starts at \(starts), steps \(most); ms before \(took[20..<30].max()!), first \(took[30...32].map { $0 }), after \(took[40...].max()!)")
    }

    /// The shaders' clock (`scn_frame.time`) counts from a renderer's first frame, not from when the device started: on one
    /// left on for days, a 32-bit clock counting from there couldn't tell one frame from the next.
    @Test func theShadersClockCountsFromTheFirstFrame() throws {
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        let scene = SCNScene(), camera = SCNNode(), wall = SCNNode(geometry: SCNPlane(width: 50, height: 50))
        camera.camera = SCNCamera()
        camera.simdPosition = SIMD3(0, 0, 5)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.shaderModifiers = [.fragment: "_output.color = float4(scn_frame.time, 0.0, 0.0, 1.0);"]
        wall.geometry?.materials = [m]
        scene.rootNode.addChildNode(wall)
        scene.rootNode.addChildNode(camera)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 4, height: 4, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let target = try #require(device.makeTexture(descriptor: d))
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let start = 1_000_000.0   // eleven and a half days
        for after in [0, 1.0 / 120, 2.0 / 120, 1] {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            let cb = try #require(queue.makeCommandBuffer())
            renderer.render(atTime: start + after, viewport: CGRect(x: 0, y: 0, width: 4, height: 4), commandBuffer: cb, passDescriptor: pass)
            cb.commit()
            cb.waitUntilCompleted()
            var px = [SIMD4<Float>](repeating: .zero, count: 16)
            target.getBytes(&px, bytesPerRow: 64, from: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0)
            #expect(abs(Double(px[5].x) - after) < 0.001, "\(after) s in, the shader reads \(px[5].x)")
        }
    }

    /// Nothing past `lampFar` can be lit by a lamp the ride picks.
    @Test func noLampReachesPastWhereTheyreWorkedOut() {
        #expect(WorldShaders.lampFar >= WorldShaders.lampPick + WorldShaders.lampAhead + WorldShaders.lampReach.squareRoot())
        #expect(WorldShaders.lampFar == 165)
    }

    /// The grade follows the sky: each time's own at its height, rain's over it, and the engine's own without a theme's.
    @Test func theGradeFollowsTheDay() {
        func sky(_ t: TimeOfDay, _ w: Weather = .clear) -> Atmosphere { Atmosphere.make(t, w, azimuth: 0, snowy: false) }
        #expect(PostGrade(theme: nil, sky: sky(.sunset), morning: false) == PostGrade())
        var g = MapTheme.Grade()
        #expect(PostGrade(theme: g, sky: sky(.night), morning: false).look.saturation == 1.115, "a grade that says nothing is today's")
        g.sunset.warmth = 0.5
        g.night.warmth = -0.4
        g.rain = MapTheme.Grade.Look()
        g.rain?.saturation = 0.9
        #expect(PostGrade(theme: g, sky: sky(.sunset), morning: false).look.warmth > 0.25)
        #expect(PostGrade(theme: g, sky: sky(.sunset), morning: true).look.warmth == 0, "sunrise has its own")
        #expect(PostGrade(theme: g, sky: sky(.night), morning: false).look.warmth < -0.3)
        #expect(PostGrade(theme: g, sky: sky(.night), morning: false, grid: true) == PostGrade(), "the grid country's is its own")
        g.grid = MapTheme.Grade.Look()
        g.grid?.vibrance = 0.3
        #expect(PostGrade(theme: g, sky: sky(.night), morning: false, grid: true).look == g.grid)
        #expect(abs(PostGrade(theme: g, sky: sky(.day), morning: false).look.warmth) < 0.01)
        #expect(PostGrade(theme: g, sky: sky(.day, .rain), morning: false).look.saturation < 1)
    }

    /// The spokes smear by as much as they turn in a frame, and no further than each other.
    @Test func spokesOpenIntoEachOther() throws {
        #expect(RiderModel.smear(speed: 0, radius: 0.34, spokes: 18) == 0)
        let slow = RiderModel.smear(speed: 2, radius: 0.34, spokes: 18)
        #expect(abs(slow - 2 / 0.34 / 120) < 1e-6)
        #expect(RiderModel.smear(speed: 12, radius: 0.34, spokes: 18) == .pi / 18)
        // The near model's blades are taken from its wheel; the pack's few aren't drawn.
        let levels = try #require(RiderModel.levels)
        #expect(levels[0].blades != nil)
        #expect((18...20).contains(levels[0].spokes))
        #expect(levels[1].blades == nil)
        let r = RiderNode(look: .init(jersey: .red), label: nil)
        var shown: [SCNNode] = []
        r.root.enumerateHierarchy { n, _ in if n.name == "spokes" { shown.append(n) } }
        #expect(shown.count == 2 && shown.allSatisfy { $0.geometry != nil && !$0.castsShadow })
        r.setCameraDistance(30)
        #expect(shown.allSatisfy { $0.geometry == nil })
    }

    /// The lower levels' riders step down sooner; Detailed's and Ultra's at 15 and 60 m.
    @Test func ridersStepDownSoonerOnLowerLevels() {
        #expect(GraphicsProfile(.ultra).riderRanges == [15, 60])
        #expect(RiderModel.detail(at: 10, current: 0) == 0)
        #expect(RiderModel.detail(at: 10, current: 0, ranges: GraphicsProfile(.smooth).riderRanges) == 1)
        #expect(RiderModel.detail(at: 45, current: 0, ranges: GraphicsProfile(.balanced).riderRanges) == 2)
    }
}
