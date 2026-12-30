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
@testable import BikarUI
@testable import BikarWorld

/// What a whole ride costs the GPU at a graphics level, and what each part of its picture adds to it: the ride's own
/// scene at a spot, drawn off screen many times over, each part changed or left out by turns with the ride as it is, so
/// that a busy Mac slows both alike. `TEST_RUNNER_BIKAR_RIDE_COST=balanced` (or another level) runs it, a few minutes a
/// spot; `TEST_RUNNER_BIKAR_RIDE_SPOTS="london 2500,geant 500"` chooses the spots. It prints its figures and leaves the
/// pictures in the folder it names.
@MainActor
struct RideCostTests {
    private nonisolated static let env = ProcessInfo.processInfo.environment

    /// A change to the picture: to every material's fragment shader (the text back, or nil to leave it), to the camera, or
    /// the materials whose shader it leaves out.
    private struct Change {
        var name: String
        var shader: ((String) -> String?)?
        var camera: ((SCNCamera) -> Void)?
        var hides: ((String) -> Bool)?
        var sun: ((SCNLight) -> Void)?
        /// Its geometry shader's text, as `shader`.
        var geometry: ((String) -> String?)?
        /// Samples a pixel, the share of the level's pixels each way, and whether the edges are smoothed after (`EdgeSmoothing`).
        var samples: Int?
        var size: Double?
        var edges: Bool?
    }

    private static func swap(_ from: String, _ to: String) -> (String) -> String? {
        { $0.contains(from) ? $0.replacingOccurrences(of: from, with: to) : nil }
    }

    /// Everything between two marks of a shader (the first kept, the second kept), `to` in its place.
    private static func between(_ a: String, _ b: String, _ to: String) -> (String) -> String? {
        { s in
            guard let i = s.range(of: a), let j = s.range(of: b, range: i.upperBound..<s.endIndex) else { return nil }
            return s.replacingCharacters(in: i.upperBound..<j.lowerBound, with: to)
        }
    }

    private static func changes() -> [Change] {
        let t = WorldShaders.tint
        let oldRock = """
        if (steep > 0.0) {
            float2 layers = bed * float2(0.004, 0.017) + (fold.ba - 0.5) * float2(0.23, 0.12);
            float4 stone = wTex.sample(bkS, layers);
            float vein = smoothstep(0.30, 0.68, stone.a + (fold.b - 0.5) * 0.32);
            albedo *= mix(1.0, 0.74 + 0.44 * vein, steep);
            float facing = dot(bkGround, wSun.xyz);
            albedo *= mix(float3(1.0), mix(\(t(.rockShade)), \(t(.rockSun)), smoothstep(-0.32, 0.56, facing)), steep);
            aoK = mix(aoK, max(aoK, 0.9), steep);
        }

        """
        var out = [
            Change(name: "crag-old", shader: between("float bkRise = fwidth(P.y);", "if (bkOnGrid > 0.5) { albedo = bkBefore;", oldRock)),
            Change(name: "crag-none", shader: between("float bkRise = fwidth(P.y);", "if (bkOnGrid > 0.5) { albedo = bkBefore;", "")),
            Change(name: "road-streaks-none", shader: swap("pat.tone *= 1.0 + tarmac * (run * 0.8 - seam * 0.4);", "")),
            Change(name: "lines-by-day-none", shader: swap("if (byDay > 0.0) {", "if (false) {")),
            Change(name: "leaf-light-none", shader: { s in
                let o = s.replacingOccurrences(of: WorldShaders.leafLight, with: "").replacingOccurrences(of: WorldShaders.leafOwn, with: "")
                return o == s ? nil : o
            }),
            Change(name: "leaf-old-reading", shader: swap(", level(0.5 * log2(max(max(dot(tx, tx), dot(ty, ty)) * side * side, 1.0)))", "")),
            Change(name: "sky-plain-clouds", shader: swap("wCloudLit.w > 0.5", "false")),
            Change(name: "air-none", shader: swap("bkAir(V, wHorizon.rgb, wFog.w, fa)", "wHorizon.rgb")),
            Change(name: "camera-old", camera: { c in
                c.colorGrading.contents = nil
                c.exposureOffset = 0
                c.whitePoint = 1
                c.saturation = 1.115
                c.contrast = 0.085
            }),
            Change(name: "camera-no-table", camera: { $0.colorGrading.contents = nil }),
            Change(name: "camera-day-glow", camera: { $0.bloomIntensity = 0.315 }),
            Change(name: "camera-no-bloom", camera: { $0.bloomIntensity = 0 }),
            Change(name: "camera-no-hdr", camera: { $0.wantsHDR = false }),
            Change(name: "shadow-old-soft", sun: { $0.shadowRadius = 2.5 }),
            Change(name: "shadow-none", sun: { $0.castsShadow = false }),
            Change(name: "aa-1", samples: 1), Change(name: "aa-2", samples: 2), Change(name: "aa-4", samples: 4),
            Change(name: "edges", edges: true), Change(name: "edges-97", size: 0.97, edges: true),
            Change(name: "aa-4-95", samples: 4, size: 0.95),
            Change(name: "cover-all", geometry: swap("-= 1.6 * gone * gone", "-= 0.0")),
            Change(name: "ground-plain", shader: { $0.contains("bkMade") ? WorldShaders.terrain : nil }),
        ]
        let parts: [(String, (String) -> Bool)] = [
            ("terrain", { $0.contains("bkRise") }), ("leaves", { $0.contains(WorldShaders.leafLight) }), ("road", { $0.contains("bkJoint(") }),
            ("sky", { $0.contains("wCumulus") }), ("lines", { $0.contains("bkLine") }), ("facades", { $0.contains("fcWall") }), ("props", { $0 == WorldShaders.lit }),
            ("rest of the lit", { $0.contains("bkTurned") && !$0.contains("bkRise") && !$0.contains("bkLeafLight") && !$0.contains("fcWall") && !$0.contains("bkJoint(") && $0 != WorldShaders.lit }),
        ]
        for (n, f) in parts { out.append(Change(name: "without " + n, hides: f)) }
        if let only = env["BIKAR_RIDE_ONLY"]?.split(separator: ",").map(String.init) { out = out.filter { c in only.contains { c.name.hasPrefix($0) } } }
        return out
    }

    @Test(.enabled(if: env["BIKAR_RIDE_COST"] != nil))
    func partByPart() async throws {
        let level = GraphicsQuality.allCases.first { "\($0)" == Self.env["BIKAR_RIDE_COST"] } ?? .balanced
        for spot in (Self.env["BIKAR_RIDE_SPOTS"] ?? "corniche 6000,london 2500,geant 5000,lakeside 1200").split(separator: ",") {
            let p = spot.split(separator: " ")
            try await measure(String(p[0]), Double(p[1])!, level)
        }
    }

    private func measure(_ map: String, _ at: Double, _ level: GraphicsQuality) async throws {
        var request = CourseRequest(mapID: map)
        request.solo = SoloPlan()
        let course = CourseGenerator.make(request, ftp: 250, mass: 84)
        var choice = SceneryChoice()
        choice.time = .day
        choice.weather = .clear
        let world = WorldModel(course: course, choice: choice)
        var settings = AppSettings()
        settings.graphicsAutomatic = false
        settings.graphics = level
        let status = SceneStatus()
        let ride = RideScene(feed: StreetFeed(world: world, s: at, settings: settings, kit: Kit()), world: world, status: status)
        let view = ride.makeView()
        view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
        view.layoutIfNeeded()
        for _ in 0..<2400 where !status.ready { try await Task.sleep(for: .milliseconds(100)) }
        print("[ride cost] \(map): built \(status.ready)")
        #expect(status.ready)
        view.isPlaying = false
        view.rendersContinuously = false
        let scene = try #require(view.scene), eye = try #require(view.pointOfView), camera = try #require(eye.camera)
        let delegate = view.delegate
        view.delegate = nil
        view.scene = nil

        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        // (`BIKAR_RIDE_FINER=2`: twice as fine each way, so that the shaders outweigh the rest.)
        let finer = Int(Self.env["BIKAR_RIDE_FINER"] ?? "") ?? 1
        let (w1, h1) = level == .smooth ? (1048, 482) : level == .balanced ? (1224, 563) : (1864, 858), (w, h) = (w1 * finer, h1 * finer)
        func texture(_ f: MTLPixelFormat, _ use: MTLTextureUsage) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = use
            d.storageMode = .private
            return try #require(device.makeTexture(descriptor: d))
        }
        // (`BIKAR_RIDE_SAMPLES=2`: the ride as it is drawn with two samples a pixel, as a phone's Balanced.)
        // (The simulator draws only 1 and 4.)
        let samples = Int(Self.env["BIKAR_RIDE_SAMPLES"] ?? "") ?? 1
        var drawn = Change(name: "")
        func targets(_ n: Int) throws -> (colour: MTLTexture, many: MTLTexture?, depth: MTLTexture) {
            func many(_ f: MTLPixelFormat) throws -> MTLTexture {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
                if n > 1 { d.textureType = .type2DMultisample; d.sampleCount = n }
                d.usage = .renderTarget
                d.storageMode = .private
                return try #require(device.makeTexture(descriptor: d))
            }
            return (try texture(.bgra8Unorm_srgb, [.renderTarget, .shaderRead]), n > 1 ? try many(.bgra8Unorm_srgb) : nil, try many(.depth32Float))
        }
        var sets: [Int: (colour: MTLTexture, many: MTLTexture?, depth: MTLTexture)] = [:]
        for n in [1, 2, 4] where device.supportsTextureSampleCount(n) { sets[n] = try targets(n) }
        let smoothed = try texture(.bgra8Unorm_srgb, [.renderTarget, .shaderRead])
        let smoothing = try #require(EdgeSmoothing.pipeline(device, .bgra8Unorm_srgb))
        let r = SCNRenderer(device: device, options: nil)
        r.scene = scene
        r.pointOfView = eye
        r.delegate = delegate
        var clock = 10.0
        /// `n` pictures one after another without a rest: the GPU's time for each, in milliseconds. (Each in a buffer of its
        /// own: SceneKit has three frames in hand at most, and waits for ever for a fourth in one that isn't sent.)
        func draw(_ n: Int) throws -> Double {
            var sent: [any MTLCommandBuffer] = []
            for _ in 0..<n {
                let cb = try #require(queue.makeCommandBuffer())
                let pass = MTLRenderPassDescriptor()
                let t = sets[drawn.samples ?? samples]!, size = drawn.size ?? 1
                pass.colorAttachments[0].texture = t.many ?? t.colour
                pass.colorAttachments[0].resolveTexture = t.many == nil ? nil : t.colour
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = t.many == nil ? .store : .multisampleResolve
                pass.depthAttachment.texture = t.depth
                pass.depthAttachment.loadAction = .clear
                pass.depthAttachment.storeAction = .dontCare
                clock += 1.0 / 60
                r.render(atTime: clock, viewport: CGRect(x: 0, y: 0, width: (Double(w) * size).rounded(), height: (Double(h) * size).rounded()), commandBuffer: cb, passDescriptor: pass)
                if drawn.edges == true { EdgeSmoothing.encode(smoothing, t.colour, into: smoothed, cb) }
                cb.commit()
                sent.append(cb)
            }
            for cb in sent { cb.waitUntilCompleted() }
            // (The middle one's: another program's work lands in some of them.)
            let times = sent.map { ($0.gpuEndTime - $0.gpuStartTime) * 1000 }.sorted()
            return times[times.count / 2]
        }
        // The camera to its place, what streams in come, then everything held still.
        print("[ride cost] \(map): first picture \(try draw(1)) ms")
        for _ in 0..<40 { _ = try draw(3); try await Task.sleep(for: .milliseconds(60)) }
        print("[ride cost] \(map): drawn")
        r.delegate = nil

        // Every material drawn, and the nodes each of them is on.
        var materials: [ObjectIdentifier: (m: SCNMaterial, mods: [SCNShaderModifierEntryPoint: String])] = [:]
        var nodes: [(node: SCNNode, shaders: [String])] = []
        var suns: [(light: SCNLight, radius: CGFloat, casts: Bool)] = []
        func lightFront(_ l: SCNLight) -> SIMD3<Float> { scene.rootNode.childNodes(passingTest: { n, _ in n.light === l }).first?.simdWorldFront ?? SIMD3(0, -1, 0) }
        scene.rootNode.enumerateHierarchy { n, _ in
            if let l = n.light, l.castsShadow { suns.append((l, l.shadowRadius, true)) }
            guard let g = n.geometry, !n.isHidden else { return }
            for m in g.materials { materials[ObjectIdentifier(m)] = (m, m.shaderModifiers ?? [:]) }
            nodes.append((n, g.materials.map { $0.shaderModifiers?[.fragment] ?? "" }))
        }
        let was = (table: camera.colorGrading.contents, exposure: camera.exposureOffset, white: camera.whitePoint, saturation: camera.saturation,
                   contrast: camera.contrast, bloom: camera.bloomIntensity, hdr: camera.wantsHDR)
        func put(_ c: Change?) -> Int {
            var touched = 0
            drawn = c ?? Change(name: "")
            if drawn.samples != nil || drawn.size != nil || drawn.edges != nil { touched += 1 }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            for (_, e) in materials {
                var mods = e.mods
                if let f = mods[.fragment], let new = c?.shader?(f) { mods[.fragment] = new; touched += 1 }
                if let f = mods[.geometry], let new = c?.geometry?(f) { mods[.geometry] = new; touched += 1 }
                if (e.m.shaderModifiers ?? [:]) != mods { e.m.shaderModifiers = mods }
            }
            for n in nodes {
                let hide = c?.hides.map { f in n.shaders.contains(where: f) } ?? false
                if n.node.isHidden != hide { n.node.isHidden = hide }
                if hide { touched += 1 }
            }
            camera.colorGrading.contents = was.table
            camera.exposureOffset = was.exposure
            camera.whitePoint = was.white
            camera.saturation = was.saturation
            camera.contrast = was.contrast
            camera.bloomIntensity = was.bloom
            camera.wantsHDR = was.hdr
            if let f = c?.camera { f(camera); touched += 1 }
            for s in suns {
                s.light.shadowRadius = s.radius
                s.light.castsShadow = s.casts
                if let f = c?.sun { f(s.light); touched += 1 }
            }
            SCNTransaction.commit()
            SCNTransaction.flush()
            return touched
        }
        func save(_ name: String) throws {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
            d.storageMode = .shared
            let back = try #require(device.makeTexture(descriptor: d))
            let cb = try #require(queue.makeCommandBuffer()), blit = try #require(cb.makeBlitCommandEncoder())
            blit.copy(from: drawn.edges == true ? smoothed : sets[drawn.samples ?? samples]!.colour, to: back)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            var px = [UInt8](repeating: 0, count: w * h * 4)
            back.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
            let image = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage())
            let folder = Self.env["BIKAR_RIDE_PICTURES"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
            let url = folder.appendingPathComponent("cost-\(map)-\(name.replacingOccurrences(of: " ", with: "-")).png")
            let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(out, image, nil)
            CGImageDestinationFinalize(out)
        }

        let changes = Self.changes().filter { $0.samples.map { sets[$0] != nil } ?? true }, rounds = Int(Self.env["BIKAR_RIDE_ROUNDS"] ?? "") ?? 6
        /// How much the picture flickers as the camera moves on by exactly the same steps for each change (a fifth of a metre, 12 m/s
        /// at 60 a second; all else held still): each pixel against the middle of itself, the frame before and the one after.
        func shimmer() throws {
            let from = eye.simdWorldPosition, step = eye.simdWorldFront * 0.2, bytes = w * 4
            for c in [Change(name: "now")] + changes + [Change(name: "now")] {
                _ = put(c.name == "now" ? nil : c)
                var last: [[UInt8]] = [], sum = 0, over = 0, moved = 0, seen = 0
                for k in 0..<26 {
                    SCNTransaction.begin()
                    SCNTransaction.animationDuration = 0
                    eye.simdWorldPosition = from + step * Float(k)
                    SCNTransaction.commit()
                    SCNTransaction.flush()
                    _ = try draw(k == 0 ? 8 : 1)
                    let back = try #require(device.makeBuffer(length: bytes * h, options: .storageModeShared))
                    let cb = try #require(queue.makeCommandBuffer()), blit = try #require(cb.makeBlitCommandEncoder())
                    blit.copy(from: drawn.edges == true ? smoothed : sets[drawn.samples ?? samples]!.colour, sourceSlice: 0, sourceLevel: 0,
                              sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: w, height: h, depth: 1),
                              to: back, destinationOffset: 0, destinationBytesPerRow: bytes, destinationBytesPerImage: bytes * h)
                    blit.endEncoding()
                    cb.commit()
                    cb.waitUntilCompleted()
                    let p = back.contents().assumingMemoryBound(to: UInt8.self)
                    last.append((0..<w * h).map { p[$0 * 4 + 1] })
                    if last.count > 3 { last.removeFirst() }
                    guard last.count == 3 else { continue }
                    for i in 0..<w * h {
                        let a = Int(last[0][i]), b = Int(last[1][i]), d = Int(last[2][i])
                        let off = abs(b - max(min(a, b), min(max(a, b), d)))
                        sum += off
                        over += off > 16 ? 1 : 0
                        moved += abs(b - a)
                        seen += 1
                    }
                }
                let n = Double(max(seen, 1))
                #expect(Double(moved) / n > 0.3, "the camera moves on: \(Double(moved) / n)")
                print("[ride cost] shimmer \(map) \(level) \(c.name): \(String(format: "%.4f a pixel, %.3f%% of them over 16 levels; moved %.3f", Double(sum) / n, 100 * Double(over) / n, Double(moved) / n))")
            }
            eye.simdWorldPosition = from
            _ = put(nil)
        }

        var plain: [Double] = [], ratios: [String: [Double]] = [:], times: [String: [Double]] = [:], touched: [String: Int] = [:]
        for k in 0..<rounds {
            print("[ride cost] \(map): round \(k)")
            for c in changes {
                // By turns with the ride as it is, and the other way about every second time.
                var got: [Double] = [0, 0]
                for side in k % 2 == 0 ? [0, 1] : [1, 0] {
                    let n = put(side == 0 ? nil : c)
                    if side == 1 { touched[c.name] = n }
                    _ = try draw(3)
                    _ = try draw(4)
                    got[side] = min(try draw(8), try draw(8))
                    if k == 0 { try save(side == 0 ? "now" : c.name) }
                }
                plain.append(got[0])
                times[c.name, default: []].append(got[1])
                ratios[c.name, default: []].append(got[1] / got[0])
            }
        }
        _ = put(nil)
        // Towards the sun, whose own glow is the brightest there is: as it is, and with a day's glow.
        if let sun = suns.first {
            eye.simdWorldOrientation = simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(-lightFront(sun.light) - SIMD3(0, 0.25, 0)))
            _ = put(nil)
            _ = try draw(6)
            try save("sun")
            _ = put(Change(name: "", camera: { $0.bloomIntensity = 0.315 }))
            _ = try draw(6)
            try save("sun-day-glow")
            _ = put(nil)
        }
        func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        print("[ride cost] \(map) \(Int(at)) \(level): \(String(format: "%.3f", middle(plain))) ms (least \(String(format: "%.3f", plain.min() ?? 0))), \(materials.count) materials, \(nodes.count) nodes")
        for c in changes {
            let r = ratios[c.name]!.sorted()
            print("[ride cost]   \(c.name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(String(format: "%+6.1f%% (%+.1f to %+.1f)  %.3f ms", (middle(r) - 1) * 100, (r[r.count / 4] - 1) * 100, (r[r.count * 3 / 4] - 1) * 100, middle(times[c.name]!)))  on \(touched[c.name] ?? 0)")
        }
        if Self.env["BIKAR_RIDE_SHIMMER"] != nil { try shimmer() }
        ride.stop()
        withExtendedLifetime((delegate, view)) {}
    }
}
