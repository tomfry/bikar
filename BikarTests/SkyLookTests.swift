import Foundation
import Metal
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// What's drawn of the sky: the sun a real place has, and where the sea ends.
struct SkyLookTests {
    /// The sun is small and plain at every time of day, but for the grid country's and pixel art's, which has its own.
    @Test func aRealPlacesSunIsSmallAndPlain() {
        for t in TimeOfDay.allCases {
            let a = Atmosphere.make(t, .clear, azimuth: 0, snowy: false)
            let real = WorldMaterials.disc(a, drawn: false), drawn = WorldMaterials.disc(a, drawn: true)
            #expect(real.radius <= 0.02 && real.radius > 0 && real.style == (t == .night ? 2 : 0), "\(t)")
            #expect(drawn.radius == a.discRadius && drawn.style == a.discStyle, "\(t)")
            let mars = Atmosphere.make(t, .clear, azimuth: 0, snowy: false, mars: true)
            if mars.disc2Radius > 0 { #expect(WorldMaterials.disc(mars, drawn: false).radius == mars.discRadius) }
        }
        #expect(Atmosphere.make(.sunset, .clear, azimuth: 0, snowy: false).discStyle == 1)
        // Unless theme.json gives its size: Bikar's own sunset is a big one.
        let low = SkyLook(biomes: [.coast], mars: false, theme: nil).sky(.sunset, .clear, azimuth: 0, snowy: false, mars: false)
        #expect(WorldMaterials.disc(low, drawn: false).radius == low.discRadius && low.discRadius > 0.035)
    }

    /// Base's cumulus is in the app, at the size each level asks for, its numbers as they were drawn: all of it clear at the
    /// top, some of it solid lower down.
    @MainActor @Test func theCumulusIsReadAsNumbers() throws {
        #expect(SkyPicture.has)
        let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
        for w in [3072, 1536] {
            let t = try #require(SkyPicture.texture(width: w))
            #expect(t.width == w && t.height == w / 4 && t.mipmapLevelCount == 1)
            let out = try #require(device.makeBuffer(length: w * w, options: .storageModeShared))
            let cb = try #require(queue.makeCommandBuffer()), blit = try #require(cb.makeBlitCommandEncoder())
            blit.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: w / 4, depth: 1),
                      to: out, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * w)
            blit.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            let p = UnsafeBufferPointer(start: out.contents().assumingMemoryBound(to: UInt8.self), count: w * w)
            let blue = [.bgra8Unorm, .bgra8Unorm_srgb].contains(t.pixelFormat) ? 0 : 2
            func most(_ rows: Range<Int>) -> UInt8 { rows.map { y in (0..<w).map { p[(y * w + $0) * 4 + blue] }.max()! }.max()! }
            #expect(most(0..<w / 64) == 0 && most(w / 8..<w / 4) > 250)
            // Nothing crosses its ends, where it turns back.
            #expect((0..<w / 4).allSatisfy { p[$0 * w * 4 + blue] == 0 && p[($0 * w + w - 1) * 4 + blue] == 0 })
            // Clear sky's light, 0.7, comes through as it is (178), not turned from sRGB (115).
            #expect(abs(Int(p[1]) - 178) <= 3)
        }
    }

    /// A square sun (theme.json's `sun.square`): lit out in its corners, past where the round one ends.
    @MainActor @Test func aSquareSunHasCorners() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        a.sunDir = Atmosphere.direction(azimuth: 0, elevation: 0.5)
        a.clouds = 0
        func corner(square: Bool) throws -> Double {
            let mats = WorldMaterials(a, fogBase: 0, grid: false)
            if square { mats.setSquareSun() }
            let scene = SCNScene()
            let rig = SkyRig(scene: scene, materials: mats, waterLevel: 0, seaReach: 1000)
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.zNear = 0.3
            camera.camera?.zFar = 6000
            camera.camera?.fieldOfView = 20
            camera.simdPosition = SIMD3(0, 60, 0)
            camera.simdLook(at: camera.simdPosition + a.sunDir, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            scene.rootNode.addChildNode(camera)
            _ = rig.update(camera: camera.simdPosition, forward: a.sunDir, snowy: false, now: 0)
            let renderer = SCNRenderer(device: device, options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let side = 400
            let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .none).cgImage)
            let data = try #require(image.dataProvider?.data as Data?), bpp = image.bitsPerPixel / 8
            // 0.85 of the disc's radius out along both axes: 1.2 of it from the middle.
            let r = WorldMaterials.disc(a, drawn: false).radius
            let d = Int(0.85 * tan(r) / tan(Float(10) * .pi / 180) * Float(side) / 2)
            let i = (side / 2 - d) * image.bytesPerRow + (side / 2 + d) * bpp
            return (Double(data[i]) + Double(data[i + 1]) + Double(data[i + 2])) / 3
        }
        let square = try corner(square: true), round = try corner(square: false)
        #expect(square > 240 && square > round + 10, "\(square) against \(round)")
    }

    /// From up high by day over open water: how bright (0-255, the three channels' mean) each row is down one column,
    /// `across` of the way over (0-1).
    @MainActor private static func column(_ across: Double, reach: Float) throws -> [Double] {
        let device = try #require(MTLCreateSystemDefaultDevice())
        // (Without clouds, which now stand down to the horizon: a gap under one would read as a dark band.)
        var sky = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        sky.clouds = 0
        let mats = WorldMaterials(sky, fogBase: 0, grid: false)
        let scene = SCNScene()
        let rig = SkyRig(scene: scene, materials: mats, waterLevel: 0, seaReach: reach)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.3
        camera.camera?.zFar = 6000
        // Facing where a square sheet of sea would have its corner.
        camera.simdPosition = SIMD3(0, 60, 0)
        camera.simdLook(at: SIMD3(100, 60, -100), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        _ = rig.update(camera: camera.simdPosition, forward: SIMD3(0.7, 0, -0.7), snowy: false, now: 0)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let (w, h) = (640, 480)
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .none).cgImage)
        let data = try #require(image.dataProvider?.data as Data?), bpp = image.bitsPerPixel / 8
        let x = Int(across * Double(w - 1))
        return (0..<h).map { y in
            let i = y * image.bytesPerRow + x * bpp
            return (Double(data[i]) + Double(data[i + 1]) + Double(data[i + 2])) / 3
        }
    }

    /// The sea runs to the sky with no darker band between them, and its edge is as high at the picture's side as in its
    /// middle.
    @MainActor @Test func theSeaMeetsTheSky() throws {
        for reach in [Float(6000), 3600] {
            var edges: [Int] = [], dips: [Double] = []
            for across in [0.02, 0.5, 0.98] {
                let c = try Self.column(across, reach: reach)
                // Where the sea starts: the sharpest fall in the rows about the horizon (the middle of the picture).
                let rows = 230..<275
                let edge = try #require(rows.max { c[$0 - 1] - c[$0] < c[$1 - 1] - c[$1] })
                edges.append(edge)
                // The sky above it never gets darker than it is well above the horizon.
                dips.append(c[200] - (c[205..<(edge - 1)].min() ?? c[200]))
            }
            print("[sea] reach \(reach): the sea's edge at rows \(edges), the sky's darkest dip over it \(dips.map { $0.rounded() })")
            if reach == 6000 {
                #expect(try #require(edges.max()) - (try #require(edges.min())) <= 1)
                for d in dips { #expect(d < 4) }
            }
        }
    }

    /// A picture out over open water from 60 m up, facing `to` round from the north: (BGRA or RGBA) bytes.
    @MainActor private static func view(_ a: Atmosphere, to: Float, down: Float = 0, water: Float = 0, fogEnd: Float = 0, _ w: Int = 320, _ h: Int = 480,
                                        prepare: (WorldMaterials) -> Void = { _ in }) throws -> [UInt8] {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let mats = WorldMaterials(a, fogBase: 0, grid: false, fogEnd: fogEnd)
        prepare(mats)
        let scene = SCNScene(), rig = SkyRig(scene: scene, materials: mats, waterLevel: water, seaReach: 6000), camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.3
        camera.camera?.zFar = 9000
        camera.simdPosition = SIMD3(0, 60, 0)
        let f = SIMD3(sin(to), 0, -cos(to))
        camera.simdLook(at: camera.simdPosition + f * 100 - SIMD3(0, down, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        _ = rig.update(camera: camera.simdPosition, forward: f, snowy: false, now: 0)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        return try OwnNormalTests.bytes(renderer.snapshot(atTime: 0, with: CGSize(width: w, height: h), antialiasingMode: .none), colour: true)
    }

    /// `m`'s shader with `a` as `b`.
    @MainActor private static func swap(_ m: SCNMaterial, _ pairs: [(String, String)]) {
        guard var s = m.shaderModifiers?[.fragment] else { Issue.record("no shader"); return }
        for (a, b) in pairs {
            #expect(s.contains(a), "\(a)")
            s = s.replacingOccurrences(of: a, with: b)
        }
        m.shaderModifiers = [.fragment: s]
    }

    /// The sky turns into the ground's haze with no line ruled along the horizon: its light bends gently there rather
    /// than coming to a point. (The water is far below, out of these rows.)
    @MainActor @Test func theHorizonIsNoSharpLine() throws {
        let (w, h) = (320, 480)
        for t in [TimeOfDay.day, .sunset] {
            for mars in [false, true] {
                let a = Atmosphere.make(t, .clear, azimuth: 0, snowy: false, mars: mars)
                /// The sharpest bend in the light down the picture about its middle, rows averaged across.
                func bend(_ old: Bool) throws -> Double {
                    let p = try Self.view(a, to: .pi * 0.75, water: -5000, w, h) { mats in
                        if old {
                            Self.swap(mats.sky, [(" * smoothstep(0.0, 0.08, y)", ""), ("exp(-14.0 * (sqrt(y * y + 0.0009) - 0.03))", "exp(-abs(y) * 14.0)")])
                        }
                    }
                    var rows = [Double](repeating: 0, count: h), most = 0.0
                    for y in 0..<h {
                        for i in 0..<w * 4 where i % 4 < 3 { rows[y] += Double(p[y * w * 4 + i]) / Double(w * 3) }
                    }
                    for y in h / 2 - 12...h / 2 + 12 { most = max(most, abs(rows[y - 5] - 2 * rows[y] + rows[y + 5])) }
                    return most
                }
                let now = try bend(false), was = try bend(true)
                print("[sky] the bend at the horizon, \(t)\(mars ? " on Mars" : ""): \(now), was \(was)")
                #expect(now < was * 0.4, "\(t), Mars \(mars)")
            }
        }
    }

    /// Mars's sea is a plain of dust: it shows none of the sun, and less of it the further a ride is into Mars's sky.
    /// Any other water is drawn to the byte as if there were no such rule, and so is water that glows (lava) on Mars.
    @MainActor @Test func marsesSeaShowsNoSun() throws {
        func look(_ a: Atmosphere, old: Bool) throws -> [UInt8] {
            try Self.view(a, to: atan2(a.sunDir.x, -a.sunDir.z), down: 25) { if old { Self.swap($0.water, [(" * sunny", "")]) } }
        }
        func sum(_ p: [UInt8]) -> Double { p.reduce(0) { $0 + Double($1) } }
        for t in [TimeOfDay.day, .sunset, .night] {
            let earth = Atmosphere.make(t, .clear, azimuth: 0, snowy: false)
            #expect(try look(earth, old: false) == look(earth, old: true), "\(t): Earth's water changed")
            let mars = Atmosphere.make(t, .clear, azimuth: 0, snowy: false, mars: true)
            var half = mars
            half.mars = 0.5
            let lit = try sum(look(mars, old: true)), mid = try sum(look(half, old: false)), dark = try sum(look(mars, old: false))
            print("[sky] Mars's sea, \(t): \(lit) with the sun, \(mid) half way, \(dark) without")
            #expect(dark < mid && mid < lit, "\(t)")
            var lava = mars
            lava.waterGlow = 1.5
            #expect(try look(lava, old: false) == look(lava, old: true), "\(t): lava changed")
        }
        let earth = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false), mars = Atmosphere.make(.day, .rain, azimuth: 0, snowy: false, mars: true)
        #expect(earth.mars == 0 && mars.mars == 1 && abs(Atmosphere.mix(earth, mars, 0.25).mars - 0.25) < 1e-6)
    }

    /// By night the moon's path on the sea is broken and never clips to white, and far off the sea is the sky's own
    /// colour; by day, at dawn and at dusk it's drawn to the byte as if there were no moon.
    @MainActor @Test func theMoonsPathIsSoft() throws {
        let noMoon = ("float moon = wat.w > 0.0 ? 0.0 : wFlow.z * smoothstep(0.02, 0.2, wSun.y);", "float moon = 0.0;")
        let (w, h) = (320, 480)
        func look(_ a: Atmosphere, down: Float, old: Bool) throws -> [UInt8] {
            try Self.view(a, to: atan2(a.sunDir.x, -a.sunDir.z), down: down, w, h) { if old { Self.swap($0.water, [noMoon]) } }
        }
        for t in [TimeOfDay.day, .sunrise, .sunset] {
            let a = Atmosphere.make(t, .clear, azimuth: 0, snowy: false)
            #expect(try look(a, down: 25, old: false) == look(a, down: 25, old: true), "\(t)")
        }
        let night = Atmosphere.make(.night, .clear, azimuth: 0, snowy: false)
        /// The share of the picture that's clipped, and the step in the light over the sea's edge.
        func white(_ p: [UInt8]) -> Double {
            let clipped = stride(from: 0, to: p.count, by: 4).filter { min(p[$0], p[$0 + 1], p[$0 + 2]) > 245 }.count
            return Double(clipped) / Double(p.count / 4)
        }
        func step(_ p: [UInt8]) -> Double {
            func row(_ y: Int) -> Double {
                var sum = 0.0
                for x in 0..<w { sum += Double(p[(y * w + x) * 4 + 1]) }
                return sum / Double(w)
            }
            var most = 0.0
            for y in h / 2 - 8...h / 2 + 16 { most = max(most, abs(row(y) - row(y + 2))) }
            return most
        }
        let now = try look(night, down: 45, old: false)
        // (The path as bright as the moon's own disc and not softened: a white hole in a dark sea.)
        let was = try Self.view(night, to: atan2(night.sunDir.x, -night.sunDir.z), down: 45, w, h) {
            Self.swap($0.water, [noMoon, ("wDisc.rgb * (1.25 / max(", "wDisc.rgb * (6.0 / max("),
                                   ("exp(-path * 0.6)", "exp(-path * 0.9)"), ("spread = 0.012 +", "spread = 0.008 +")])
        }
        let edge = try step(look(night, down: 0, old: false)), edgeWas = try step(look(night, down: 0, old: true))
        print("[sky] the moon on the sea: \(white(now)) of the picture white, was \(white(was)); its edge a step of \(edge), was \(edgeWas)")
        #expect(white(was) > 0.005 && white(now) == 0)
        #expect(edgeWas > 10 && edge < 4)
        // The same where the mist closes at the end of the land (Balanced), where it's the glow's own colour by then.
        let close = GraphicsProfile(.balanced).fogEnd
        let late = ("if (wHorizon.w > 0.0) { off = max(", "if (false) { off = max(")
        func far(_ prepare: (WorldMaterials) -> Void = { _ in }) throws -> Double {
            try step(Self.view(night, to: atan2(night.sunDir.x, -night.sunDir.z), fogEnd: close, w, h, prepare: prepare))
        }
        let near = try far(), nearWas = try far { Self.swap($0.water, [late]) }
        print("[sky] the night sea's edge where the mist closes at \(close) m: a step of \(near), was \(nearWas)")
        #expect(near < 4 && near < nearWas * 0.6)
    }

    /// Open sea reaches the end of the view; a city river's water stops short of the last of the land.
    @MainActor @Test func howFarTheWaterReaches() throws {
        let g = GraphicsProfile(.spectacular)
        for (id, open) in [("corniche", true), ("city", false)] {
            let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 60, seed: 3, mapID: id), ftp: 250, mass: 87)
            #expect(c.request.mapID == id)
            let reach = SkyRig.seaReach(WorldModel(course: c, choice: SceneryChoice()), g)
            print("[sea] \(id): the water reaches \(reach) m")
            #expect(open ? reach == Float(g.zFar) : reach < g.terrainRanges[3], "\(id)")
        }
    }
}
