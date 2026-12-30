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

/// The ground in photographs by kind (`GroundPhotos`, Base/theme.json's `ground.kinds`): Bikar's own kinds read cleanly
/// and name pictures that exist; every graphics level's terrain shader compiles and draws more detail than the plain
/// ground's grain; and, with `TEST_RUNNER_BIKAR_GROUND_COST=1`, what each level costs the GPU (a strip of every kind seen
/// from the saddle at a phone's resolution) and the GPU memory its pictures take. Pictures of each level are written to
/// the test's temporary folder (`ground-photos-<level>.png`).
@MainActor
struct GroundPhotosTests {
    @Test func ordinaryTerrainFitsTheSamplerBudget() {
        let looks = Self.levels.map { $0.1.map(WorldShaders.terrainKinds) ?? WorldShaders.terrain }
        for shader in looks {
            let args = shader.components(separatedBy: "#pragma declaration")[0]
            #expect(args.contains("float4 wEnv;"))
            #expect(!args.contains("wLeaf"))
            #expect(!args.contains("wStoneTop"))
            #expect(args.components(separatedBy: "texture2d").count - 1 <= 8)
        }
    }

    @Test func bundledBuildingsLoadTheirPhotosAndRelief() throws {
        let build = try #require(MapTheme.bundledBase?.shading.build)
        let table = BuildPhotoAtlas.table
        #expect(table.photos == build.photos)
        #expect(!build.materials.isEmpty)
        #expect(table.photo.filter { $0.y > 0 }.count == build.materials.count)
        #expect(BuildPhotoAtlas.colour != nil)
        #expect(BuildPhotoAtlas.normals != nil)
    }

    /// `road`: the x of a road's edge, whose verge the photographs draw (`GroundPhotos.packed`), if there's one.
    /// Every kind, as a strip of ground running away from the camera: snow, sand, soil, grass, a road's shoulder in the
    /// middle, forest floor, paving, and a steep bank for rock, each in a country colour of its own.
    static func strips(mark: Float = 0, road: Float? = nil) -> MeshData {
        typealias Strip = (x0: Float, colour: SIMD3<Float>, surface: SIMD2<Float>)
        let strips: [Strip] = [
            (-60, SIMD3(0.86, 0.9, 0.95), SIMD2(-1, 0)),       // snow
            (-45, SIMD3(0.74, 0.58, 0.36), SIMD2(1, 0)),       // sand
            (-30, SIMD3(0.24, 0.14, 0.07), SIMD2(0.5, 0)),     // soil
            (-15, SIMD3(0.17, 0.36, 0.09), SIMD2(0, 0)),       // grass
            (-6, SIMD3(0.33, 0.3, 0.24), SIMD2(0, -0.5)),      // shoulder
            (6, SIMD3(0.05, 0.17, 0.05), SIMD2(0, 1)),         // forest floor
            (15, SIMD3(0.36, 0.36, 0.34), SIMD2(0.5, -1)),     // paving
            (30, SIMD3(0.17, 0.32, 0.09), SIMD2(0, 0)),        // a steep grassy bank: rock
        ]
        func height(_ x: Float, _ z: Float) -> Float { (x > 30 ? (x - 30) * 1.6 : 0) + sin(z * 0.11) * 0.4 + cos(x * 0.17) * 0.3 }
        var m = MeshData()
        let sp: Float = 2
        let nx = 60, nz = 110
        for j in 0...nz {
            for i in 0...nx {
                let x = -60 + Float(i) * sp, z = 10 - Float(j) * sp
                let s = strips.last { x >= $0.x0 } ?? strips[0]
                let e: Float = 0.5
                let dx = (height(x + e, z) - height(x - e, z)) / (2 * e), dz = (height(x, z + e) - height(x, z - e)) / (2 * e)
                m.normals.append(simd_normalize(SIMD3(-dx, 1, -dz)))
                let out = road.map { GroundPhotos.packed(abs(x - $0)) } ?? 1
                m.vertex(SIMD3(x, height(x, z), z), s.colour / out, uv: SIMD2(1, 1), alpha: out)
                m.uvs2.append(s.surface + SIMD2(mark, 0))
            }
        }
        for j in 0..<nz {
            for i in 0..<nx {
                let a = UInt32(j * (nx + 1) + i), b = a + 1, c = a + UInt32(nx + 1), d = c + 1
                m.tri(a, b, c); m.tri(b, d, c)
            }
        }
        return m
    }

    /// The strips drawn at `level` (nil: the plain ground), `frames` times at `w` × `h`: the last frame's pixels (BGRA),
    /// each frame's GPU time (ms) after the first ten, and what the pictures took.
    /// `marks`: the plain ground reads the countries' marks; `mark`: the ground's (4 Mars, −4 the grid country).
    static func render(_ level: GroundPhotos.Level?, _ w: Int, _ h: Int, marks: Bool = false, mark: Float = 0, road: Float? = nil, mars: GroundPhotos.Plan = [], kinds: GroundPhotos.Plan? = nil, frames: Int = 1, camera at: SIMD3<Float> = SIMD3(0, 3, 8),
                       look: SIMD3<Float> = SIMD3(0, 0, -40), shader: ((String) -> String)? = nil,
                       prepare: ((WorldMaterials) -> Void)? = nil) throws -> (pixels: [UInt8], times: [Double], walls: [Double], installed: GroundPhotos.Installed?) {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        let colour = try #require(device.makeTexture(descriptor: desc))
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dd.usage = .renderTarget
        dd.storageMode = .private
        let depth = try #require(device.makeTexture(descriptor: dd))
        let a = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false)
        let mats = WorldMaterials(a, fogBase: 0, grid: false)
        var installed: GroundPhotos.Installed?
        if let level { installed = GroundPhotos.install(kinds ?? GroundPhotos.basePlan, mats, level: level, mars: mars) } else if marks { GroundPhotos.markCountries(mats) }
        prepare?(mats)
        if let shader, let was = mats.terrain.shaderModifiers?[.fragment] { mats.terrain.shaderModifiers = [.fragment: shader(was)] }
        let scene = SCNScene()
        if let g = strips(mark: mark, road: road).makeGeometry() { scene.rootNode.addChildNode(g.node(mats.terrain)) }
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.2
        camera.camera?.zFar = 2000
        camera.camera?.fieldOfView = 60
        camera.simdPosition = at
        camera.simdLook(at: look, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        var times: [Double] = [], walls: [Double] = []
        for f in 0..<max(frames, 1) {
            let cb = try #require(queue.makeCommandBuffer())
            let t0 = CFAbsoluteTimeGetCurrent()
            renderer.render(atTime: Double(f) / 60, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: cb, passDescriptor: pass)
            cb.commit()
            cb.waitUntilCompleted()
            if f >= 10 {
                times.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
                walls.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
            }
        }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        colour.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return (px, times, walls, installed)
    }

    static func write(_ px: [UInt8], _ w: Int, _ h: Int, _ name: String) -> String? {
        var data = px
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let image = ctx.makeImage() else { return nil }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ground-photos-\(name).png")
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, nil)
        return CGImageDestinationFinalize(d) ? url.path : nil
    }

    /// How busy the picture is below the horizon: the mean difference between neighbouring pixels (0–255).
    static func detail(_ px: [UInt8], _ w: Int, _ h: Int) -> Double {
        var sum = 0.0, n = 0
        for y in (h / 2)..<(h - 1) {
            for x in 0..<(w - 1) {
                let i = (y * w + x) * 4
                for c in 0..<3 { sum += abs(Double(px[i + c]) - Double(px[i + 4 + c])) + abs(Double(px[i + c]) - Double(px[i + w * 4 + c])) }
                n += 6
            }
        }
        return sum / Double(max(n, 1))
    }

    static let levels: [(String, GroundPhotos.Level?)] = [("smooth", GraphicsProfile(.smooth).groundPhotos),
                                                          ("balanced", GraphicsProfile(.balanced).groundPhotos),
                                                          ("spectacular", GraphicsProfile(.spectacular).groundPhotos),
                                                          ("ultra", GraphicsProfile(.ultra).groundPhotos)]

    @Test func baseKindsReadCleanly() throws {
        let res = try #require(Bundle.main.resourceURL)
        let data = try Data(contentsOf: BaseFolder.book("theme.json", in: res))
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: res.appendingPathComponent(BaseFolder.textures).path))
        let (theme, issues) = MapTheme.read(data, textures: names, path: "Base/theme.json")
        #expect(issues.isEmpty, "\(issues)")
        let kinds = try #require(theme?.ground.kinds)
        #expect(Set(kinds.looks.keys) == Set(BikarCore.GroundKinds.Kind.allCases))
        for (kind, look) in kinds.looks {
            for p in look.pictures {
                #expect(names.contains(p.texture), "\(kind): \(p.texture)")
                #expect(p.normal.map(names.contains) ?? false, "\(kind): \(p.texture) has no normal map")
            }
        }
        #expect(GroundPhotos.basePlan.count == BikarCore.GroundKinds.Kind.allCases.count)
    }

    /// Smooth keeps the grain; every other level's shader compiles (SceneKit draws nothing, or its error colour, if it
    /// doesn't) and draws more detail than the grain.
    @Test func everyLevelDraws() throws {
        let (w, h) = (1280, 720)
        var plain = 0.0
        for (name, level) in Self.levels {
            let r = try Self.render(level, w, h)
            if let path = Self.write(r.pixels, w, h, name) { print("[ground photos] \(name): \(path)") }
            // The ground fills the lower half: not black, not SceneKit's magenta.
            var mean = SIMD3<Double>.zero
            for y in (h * 3 / 4)..<h { for x in 0..<w { let i = (y * w + x) * 4; mean += SIMD3(Double(px(r.pixels, i + 2)), Double(px(r.pixels, i + 1)), Double(px(r.pixels, i))) } }
            mean /= Double(w * (h / 4))
            #expect(mean.max() > 25, "\(name) drew no ground: \(mean)")
            #expect(!(mean.x > 150 && mean.z > 150 && mean.y < 60), "\(name) drew the error colour")
            let d = Self.detail(r.pixels, w, h)
            print(String(format: "[ground photos] %@: detail %.2f, %@", name, d,
                         r.installed.map { "\($0.pictures) pictures, \($0.size) px, normal maps \($0.normalSize) px, \(String(format: "%.1f", Double($0.bytes) / 1_048_576)) MB" } ?? "no pictures"))
            if level == nil { plain = d; #expect(r.installed == nil) } else {
                #expect(r.installed != nil, "\(name) installed nothing")
                #expect(d > plain * 1.15, "\(name) draws no more detail than the grain (\(d) against \(plain))")
            }
        }
    }

    private func px(_ a: [UInt8], _ i: Int) -> UInt8 { a[i] }

    /// Pixels where two pictures differ by more than 2 levels in any colour, as a share of all.
    private static func differing(_ a: [UInt8], _ b: [UInt8]) -> Double {
        var n = 0
        for i in stride(from: 0, to: a.count, by: 4) where (0..<3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > 2 }) { n += 1 }
        return Double(n) / Double(a.count / 4)
    }

    /// Ground marked as the grid country's (`GroundPhotos.country`) is drawn in its light, on a ride that isn't all grid,
    /// at every level; ground that isn't marked is drawn as it is without the marks being read.
    @Test func theGridIsDrawnWhereTheGroundIsItsOwn() throws {
        let (w, h) = (960, 540)
        /// Pixels far pinker or more cyan than any of the strips.
        func lit(_ a: [UInt8]) -> Int {
            stride(from: 0, to: a.count, by: 4).filter { i in
                let (b, g, r) = (Int(a[i]), Int(a[i + 1]), Int(a[i + 2]))
                return min(r, b) - g > 45 || min(g, b) - r > 60
            }.count
        }
        for (name, level) in Self.levels {
            let plain = try Self.render(level, w, h).pixels, read = try Self.render(level, w, h, marks: true).pixels
            let grid = try Self.render(level, w, h, marks: true, mark: -4).pixels
            print("[ground photos] \(name): lit pixels \(lit(plain)) plain, \(lit(grid)) in the grid country")
            // Not a pixel: a four-pixel square on a triangle's edge can read a mark that isn't there, from the pixel
            // off the edge, and sample the hills' noise at a wrong size (`WorldShaders.hillside`). (The two are
            // different programs, compiled apart, and round a last digit differently here and there: by 2 levels in 255
            // at most. A mark read wrongly is a speck far past that.)
            let off = zip(plain, read).filter { $0 != $1 }.count
            print("[ground photos] \(name): \(off) of \(plain.count) values differ without the marks, by \(zip(plain, read).map { abs(Int($0) - Int($1)) }.max() ?? 0) at most")
            #expect(plain.count == read.count && Self.differing(plain, read) == 0, "\(name): unmarked ground changed, \(Self.differing(plain, read)) of it by more than 2 levels")
            #expect(lit(grid) > lit(plain) + 4000, "\(name): no grid")
        }
    }

    /// The ground's shader without the rock's own fade and colour: its detail to 30 pixels a copy, in all its picture's hues.
    static func rockAsItWas(_ s: String) -> String {
        var out = s
        for (a, b) in [("smoothstep(p.w * 0.3333, p.w, px)", "smoothstep(10.0, 30.0, px)"), ("(1.0 - hue) * smoothstep(0.0, 0.3", "0.0 * smoothstep(0.0, 0.3")] {
            #expect(out.components(separatedBy: a).count == 2, "\(a)")
            out = out.replacingOccurrences(of: a, with: b)
        }
        return out
    }

    /// The ground's shader with its pictures' detail as light alone, none of their hues.
    static func rockInLightAlone(_ s: String) -> String {
        let a = "(1.0 - hue) * smoothstep(0.0, 0.3"
        #expect(s.components(separatedBy: a).count == 2)
        return s.replacingOccurrences(of: a, with: "1.0 + 0.0 * smoothstep(0.0, 0.3")
    }

    /// The ground's shader with a sheer face drawn as any other rock (none has the picture kept for one).
    static func rockWithoutASheerFace(_ s: String) -> String {
        let a = "wKinds.k[2].z > 0.5"
        #expect(s.contains(a))
        return s.replacingOccurrences(of: a, with: "false")
    }

    /// The middle of a bank of rock seen side on from `away` metres, its pictures without their bumps: how much its light
    /// differs from one pixel to the next (over its average), and each pixel's blue over its red.
    private static func bank(_ level: GroundPhotos.Level?, away: Float, _ shader: ((String) -> String)? = nil) throws -> (busy: Double, blue: [Double]) {
        let (w, h) = (480, 270)
        var level = level
        level?.bumps = SIMD2(0, 0.01)
        let p = try render(level, w, h, camera: SIMD3(52 - away * 0.85, 35 + away * 0.53, -60), look: SIMD3(52, 35, -60), shader: shader).pixels
        var busy = 0.0, light = 0.0, blue: [Double] = []
        for y in h * 2 / 5..<h * 3 / 5 {
            for x in w * 2 / 5..<w * 3 / 5 {
                let i = (y * w + x) * 4
                busy += abs(Double(p[i + 1]) - Double(p[i + 5]))
                light += Double(p[i + 1])
                blue.append(Double(p[i]) / max(Double(p[i + 2]), 1))
            }
        }
        return (busy / max(light, 1), blue)
    }

    /// Rock keeps its detail close to, loses it far off before its copies line up like cloth, and its picture's grey
    /// streaks don't come out blue: pixel by pixel, against the same rock drawn in light alone.
    @Test func rockIsNeitherWovenNorBlue() throws {
        for (name, level) in Self.levels where level?.full == true {
            let plain = try Self.bank(nil, away: 45), flat = Self.rockWithoutASheerFace
            for away in [Float(4), 12] {
                let now = try Self.bank(level, away: away, flat), was = try Self.bank(level, away: away) { flat(Self.rockAsItWas($0)) }, grey = try Self.bank(level, away: away) { flat(Self.rockInLightAlone($0)) }
                func bluer(_ a: [Double]) -> Double { zip(a, grey.blue).reduce(0) { $0 + max($1.0 / max($1.1, 0.01) - 1, 0) } / Double(a.count) }
                func share(_ a: [Double]) -> Double { Double(zip(a, grey.blue).filter { $0 > $1 * 1.1 }.count) / Double(a.count) }
                print("[ground photos] rock, \(name): at \(away) m busy \(now.busy), was \(was.busy); bluer by \(bluer(now.blue)), was \(bluer(was.blue)); a tenth bluer or more \(share(now.blue)), was \(share(was.blue))")
                #expect(now.busy > was.busy * 0.8, "\(name): \(away) m away has lost its detail")
                #expect(bluer(now.blue) < bluer(was.blue) * 0.5, "\(name): blue at \(away) m")
                // The few grey streaks are in the wider view; there's next to none in the closer one to begin with.
                if away == 12 { #expect(share(was.blue) > 0.02 && share(now.blue) < share(was.blue) * 0.1, "\(name): blue streaks at \(away) m") }
            }
            let far = try Self.bank(level, away: 45, flat), farWas = try Self.bank(level, away: 45) { flat(Self.rockAsItWas($0)) }
            print("[ground photos] rock, \(name): at 45 m \(far.busy), was \(farWas.busy), the plain ground \(plain.busy)")
            #expect(far.busy - plain.busy < (farWas.busy - plain.busy) * 0.5, "\(name): far off")
            // A sheer face's own picture the same.
            let near = try Self.bank(level, away: 12), nearGrey = try Self.bank(level, away: 12, Self.rockInLightAlone)
            let wall = try Self.bank(level, away: 45), wallWas = try Self.bank(level, away: 45, Self.rockAsItWas)
            let blue = Double(zip(near.blue, nearGrey.blue).filter { $0 > $1 * 1.1 }.count) / Double(near.blue.count)
            print("[ground photos] sheer rock, \(name): at 12 m busy \(near.busy), a tenth bluer or more \(blue); at 45 m \(wall.busy), was \(wallWas.busy)")
            #expect(near.busy > plain.busy * 0.1 && blue < 0.002, "\(name): a sheer face")
            #expect(wall.busy - plain.busy < (farWas.busy - plain.busy) * 0.6, "\(name): a sheer face far off")
        }
        #expect(GroundPhotos.hue(SIMD3(0.4, 0.4, 0.4)) == 1)
        #expect(GroundPhotos.hue(SIMD3(0.208, 0.088, 0.032)) < 0.2)
    }

    /// A forest floor told to be soft (`soften`) has no leaves the size of a giant's far off, only their blotches, at every
    /// level that draws the kinds; the ground beside it, and the forest close to on the full levels, are as they were.
    @Test func softenedKindsLoseTheirBigDetail() throws {
        let (w, h) = (960, 540)
        /// How much the light differs from one pixel to the next across the strip `x` either side, 30 to 60 m off.
        func busy(_ p: [UInt8], _ x: ClosedRange<Double>) -> Double {
            var sum = 0.0, n = 0.0
            for y in h / 2..<h {
                // The camera is 25 m up, looking level: a row's distance, and its strip's ends.
                let down = (Double(y) - Double(h) / 2) / (Double(h) / 2) * tan(.pi / 6), z = 25 / max(down, 1e-6)
                guard (45...75).contains(z) else { continue }
                func column(_ x: Double) -> Int { w / 2 + Int(x / z / tan(.pi / 6) * Double(h) / 2) }
                for c in column(x.lowerBound)..<column(x.upperBound) {
                    let i = (y * w + c) * 4
                    sum += abs(Double(p[i + 1]) - Double(p[i + 5])); n += 1
                }
            }
            return sum / max(n, 1)
        }
        for (name, level) in Self.levels where level != nil {
            func draw(_ soft: Double) throws -> [UInt8] {
                var plan = GroundPhotos.basePlan
                for i in plan.indices { plan[i].look.soften = plan[i].kind == .forest ? soft : 0 }
                return try Self.render(level, w, h, kinds: plan, camera: SIMD3(0, 25, 8), look: SIMD3(0, 25, -40)).pixels
            }
            let was = try draw(0), soft = try draw(1.0 / 24)
            let forest = (busy(was, 7.5...13.5), busy(soft, 7.5...13.5)), grass = (busy(was, -13.5 ... -7.5), busy(soft, -13.5 ... -7.5))
            print("[ground photos] softened, \(name): the forest's busyness \(forest.0) to \(forest.1), the grass's \(grass.0) to \(grass.1)")
            #expect(forest.1 < forest.0 * 0.85, "\(name): the big leaves are still there")
            #expect(grass.1 == grass.0, "\(name): the grass changed")
        }
    }

    /// A map's own ground picture is upright on a steep bank, as wide as it's tall, rather than stretched down it; on
    /// level ground it's drawn to the byte as if there were no steep banks.
    @Test func aMapsPictureIsntStretchedDownABank() throws {
        // Level lines, a dark one in every four.
        let side = 64
        var px = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side where (y / 8) % 2 == 0 { for x in 0..<side { for c in 0..<3 { px[(y * side + x) * 4 + c] = 60 } } }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                         space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let lines = try #require(ctx.makeImage())
        let (w, h) = (480, 270)
        for pixel in [false, true] {
            func draw(_ at: SIMD3<Float>, _ look: SIMD3<Float>, flat: Bool) throws -> [UInt8] {
                try Self.render(nil, w, h, camera: at, look: look, shader: flat ? { s in
                    let a = "float side = k.z > 0.5 ? step(N.y, 0.64) : 1.0 - smoothstep(0.61, 0.67, N.y);"
                    #expect(s.components(separatedBy: a).count == 2)
                    return s.replacingOccurrences(of: a, with: "float side = 0.0;")
                } : nil) { $0.setGround(lines, tile: 8, pixelArt: pixel) }.pixels
            }
            /// How much the light changes from one pixel to the one beside it, and to the one under it, in the middle.
            func change(_ p: [UInt8]) -> (across: Double, down: Double) {
                var a = 0.0, d = 0.0
                for y in h / 3..<h * 2 / 3 {
                    for x in w / 3..<w * 2 / 3 {
                        let i = (y * w + x) * 4 + 1
                        a += abs(Double(p[i]) - Double(p[i + 4])); d += abs(Double(p[i]) - Double(p[i + w * 4]))
                    }
                }
                return (a, d)
            }
            // The bank, looked at square on: its lines run along it, level, where they'd run down it.
            let at = SIMD3<Float>(20, 45, -60), look = SIMD3<Float>(50, 32, -60)
            let bank = change(try draw(at, look, flat: false)), was = change(try draw(at, look, flat: true))
            print("[ground photos] a map's lines on a bank\(pixel ? ", hard pixels" : ""): change across \(bank.across), down \(bank.down); laid flat \(was.across), \(was.down)")
            #expect(was.across > was.down * 2)
            #expect(bank.down > bank.across * 2)
            // Level ground alone (the strips left of the bank).
            let level = (SIMD3<Float>(-20, 12, 0), SIMD3<Float>(-50, 0, -20))
            let now = try draw(level.0, level.1, flat: false), flat = try draw(level.0, level.1, flat: true)
            let apart = zip(now, flat).map { abs(Int($0) - Int($1)) }
            print("[ground photos] level ground: \(apart.filter { $0 > 0 }.count) of \(apart.count) bytes changed, by \(apart.max() ?? 0) at most, first at \(apart.firstIndex { $0 > 0 } ?? -1)")
            _ = Self.write(now, w, h, "level-now"); _ = Self.write(flat, w, h, "level-flat")
            #expect(now == flat, "level ground changed")
        }
    }

    /// The photographs on a steep bank are laid from the side it faces, on the levels with photographs; level ground is
    /// drawn as it is without them.
    @Test func thePhotographsArentStretchedDownABank() throws {
        let (w, h) = (480, 270)
        for (name, level) in Self.levels where level != nil {
            // Without rock, so the steep strip is its own turf.
            let plan = GroundPhotos.basePlan.filter { $0.kind != .rock }
            func draw(_ at: SIMD3<Float>, _ look: SIMD3<Float>, above: Bool) throws -> [UInt8] {
                try Self.render(level, w, h, kinds: plan, camera: at, look: look, shader: { s in
                    let a = "int ax = k < 3 && side > an.y"
                    #expect(s.components(separatedBy: a).count > 1)
                    return above ? s.replacingOccurrences(of: a, with: "int ax = false") : s
                }).pixels
            }
            let bank = (SIMD3<Float>(20, 45, -60), SIMD3<Float>(50, 32, -60))
            let now = try draw(bank.0, bank.1, above: false), was = try draw(bank.0, bank.1, above: true)
            let changed = zip(now, was).filter { $0 != $1 }.count
            print("[ground photos] a steep bank, \(name): \(changed) of \(now.count) bytes changed")
            #expect(changed > now.count / 20, "\(name): the bank is still laid from above")
            let flat = (SIMD3<Float>(-20, 12, 0), SIMD3<Float>(-50, 0, -20))
            let apart = zip(try draw(flat.0, flat.1, above: false), try draw(flat.0, flat.1, above: true)).map { abs(Int($0) - Int($1)) }
            print("[ground photos] level ground, \(name): \(apart.filter { $0 > 0 }.count) bytes changed, by \(apart.max() ?? 0) at most")
            // (A level's rounding: the shader is compiled another way round.)
            #expect(apart.allSatisfy { $0 <= 1 }, "\(name): level ground changed")
        }
    }

    /// Every one of the world's shaders builds: SceneKit draws a material whose shader doesn't in flat magenta, and says
    /// nothing.
    @Test func everyShaderBuilds() throws {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let device = try #require(MTLCreateSystemDefaultDevice())
        func magenta(_ m: SCNMaterial) throws -> Bool {
            var mesh = MeshData()
            for (x, y) in [(Float(-9), Float(-9)), (9, -9), (9, 9), (-9, 9)] { mesh.vertex(SIMD3(x, y, 0), SIMD3(0.3, 0.3, 0.3)) }
            mesh.tri(0, 1, 2)
            mesh.tri(0, 2, 3)
            mesh.normals = Array(repeating: SIMD3(0, 0, 1), count: 4)
            mesh.uvs2 = Array(repeating: .zero, count: 4)
            let scene = SCNScene(), camera = SCNNode()
            scene.rootNode.addChildNode(try #require(mesh.makeGeometry()).node(m))
            camera.camera = SCNCamera()
            camera.simdPosition = SIMD3(0, 0, 6)
            scene.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device: device, options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let b = try OwnNormalTests.bytes(renderer.snapshot(atTime: 0, with: CGSize(width: 16, height: 16), antialiasingMode: .none), colour: true)
            return stride(from: 0, to: b.count, by: 4).contains { b[$0] > 200 && b[$0 + 1] < 30 && b[$0 + 2] > 200 }
        }
        for fine in [false, true] {
            let mats = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false, fine: fine)
            for (name, m) in [("terrain", mats.terrain), ("road", mats.road), ("props", mats.props), ("animated", mats.animated), ("glow", mats.glow), ("pools", mats.pools),
                              ("halos", mats.halos), ("water", mats.water), ("sky", mats.sky), ("windows", mats.windows), ("neon", mats.neon), ("boards", mats.boards),
                              ("paint", mats.paint), ("paintGlow", mats.paintGlow), ("wires", mats.wires)] {
                #expect(try !magenta(m), "\(name)'s shader doesn't build\(fine ? " (fine)" : "")")
            }
            // The road in photographs, as Spectacular and Ultra draw it.
            for quality in GraphicsQuality.allCases {
                let level = GraphicsProfile(quality).roadPictures
                #expect((level != nil) == GraphicsProfile(quality).full, "Smooth's and Balanced's roads are as light as they were")
                let own = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false, fine: fine)
                #expect((RoadPictures.install(on: own, level: level) != nil) == (level != nil))
                #expect(try !magenta(own.road), "the road's shader doesn't build on \(quality)")
                #expect(try !magenta(own.glow), "the edge lines' shader doesn't build on \(quality)")
            }
            // And one that can't build is seen.
            let broken = try #require(mats.road.copy() as? SCNMaterial)
            broken.shaderModifiers = [.fragment: "_output.color.rgb = float3(noSuchThing);"]
            #expect(try magenta(broken))
        }
    }

    /// Ground marked as Mars's is drawn in Mars's own rock and soil where there are any, and otherwise as any ground
    /// is.
    @Test func marsHasItsOwnRockAndSoil() throws {
        let (w, h) = (960, 540)
        let sand = try #require(GroundPhotos.basePlan.first { $0.kind == .sand }?.look)
        let own: GroundPhotos.Plan = [(.rock, sand, "base"), (.soil, sand, "base")]
        for (name, level) in Self.levels where level != nil {
            let earth = try Self.render(level, w, h).pixels
            #expect(Self.differing(earth, try Self.render(level, w, h, mars: own).pixels) < 0.001, "\(name): Earth's ground took Mars's looks")
            let bare = try Self.render(level, w, h, mark: 4).pixels, mars = try Self.render(level, w, h, mark: 4, mars: own).pixels
            let share = Self.differing(bare, mars)
            print("[ground photos] \(name): \(share) of the picture in Mars's own looks")
            #expect(share > 0.05, "\(name): Mars's looks aren't drawn")
        }
    }

    /// A country road's verge is drawn by how far the ground is from the road (the shoulder's `verge`), on every level with
    /// photographs: beside a road through the grass, and nowhere where the ground names no road.
    @Test func aVergeIsDrawnBesideTheRoad() throws {
        let (w, h) = (640, 360)
        let look = try #require(GroundPhotos.basePlan.first { $0.kind == .shoulder }?.look.verge)
        #expect(look.to > look.from)
        #expect(GroundPhotos.packed(nil) == 1)
        #expect(GroundPhotos.packed(-6) == 0.5)
        #expect(GroundPhotos.packed(40) == 1)
        for (name, level) in Self.levels where level != nil {
            // (On a line of the strips' corners, so the ground there is at the road's edge, not half a metre past it.)
            let at = SIMD3<Float>(-10, 2, 6), to = SIMD3<Float>(-10, 0, -8)
            let field = try Self.render(level, w, h, camera: at, look: to).pixels
            let beside = try Self.render(level, w, h, road: -10, camera: at, look: to).pixels
            // How green the ground is in the middle of the picture (the road's edge) and at its side (metres into the grass).
            func green(_ px: [UInt8], _ xs: Range<Int>) -> Double {
                var g = 0.0, all = 0.0
                for y in (h * 2 / 3)..<h { for x in xs { let i = (y * w + x) * 4; g += Double(px[i + 1]); all += Double(px[i]) + Double(px[i + 1]) + Double(px[i + 2]) } }
                return g / max(all, 1)
            }
            let middle = (w / 2 - 12)..<(w / 2 + 12)
            print("[ground photos] verge, \(name): green \(green(field, middle)) in the field, \(green(beside, middle)) at the road's edge")
            #expect(green(beside, middle) < green(field, middle) - 0.03, "\(name): no gravel by the road")
        }
    }

    /// Velora's Lakeside draws Bikar's kinds: its ground carries what it's made of (forest floor off the road, the
    /// shoulder beside it), and the kinds install on the world's terrain at every level but Smooth.
    @Test func lakesideDrawsTheKinds() throws {
        let c = CourseGenerator.make(CourseRequest(type: .rolling, durationMin: 30, seed: 9, mapID: "lakeside"), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let plan = try #require(GroundPhotos.plan(w))
        #expect(plan.count == BikarCore.GroundKinds.Kind.allCases.count)
        // Along the road: the shoulder beside it, and the country beyond.
        var shoulder = 0, wooded = 0
        for s in stride(from: 100.0, to: 2000, by: 50) {
            let f = w.route.frame(line: -1, s: s)
            for (off, check) in [(Float(6.5), 0), (Float(30), 1)] {
                let p = f.pos + f.right * off
                let g = w.ground(p.x, p.z)
                let look = w.groundLook(g, x: p.x, z: p.z, slope: 0.05)
                if check == 0, look.surface.y < -0.3 { shoulder += 1 }
                if check == 1, look.surface.y > 0.5 { wooded += 1 }
            }
        }
        print("[ground photos] lakeside: shoulder at 6.5 m \(shoulder)/38, forest floor at 30 m \(wooded)/38")
        #expect(shoulder > 30)
        #expect(wooded > 10)
        // A tile's ground carries the second channel.
        let f = w.route.frame(line: -1, s: 400)
        let key = TileKey(i: Int32((f.pos.x / TileBuilder.size).rounded(.down)), j: Int32((f.pos.z / TileBuilder.size).rounded(.down)))
        let out = TileBuilder.build(w, key, lod: 0, props: false)
        let geo = try #require(out.groundGeo?.geometry)
        #expect(geo.sources(for: .texcoord).count == 2)
        for (name, level) in Self.levels {
            let mats = WorldMaterials(w.atmosphere, fogBase: 0, grid: false)
            let installed = GroundPhotos.install(w, mats, level: level)
            print("[ground photos] lakeside \(name): \(installed.map { "\($0.pictures) pictures, \($0.bytes) bytes" } ?? "none")")
            #expect((installed != nil) == (level != nil), "\(name)")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_GROUND_COST"] != nil))
    func frameTimeByLevel() throws {
        let (w, h) = (2556, 1179)
        var report: [String] = []
        for round in 0..<2 {
            for (name, level) in Self.levels {
                // Looking down the strips from 6 m up, so the ground fills the picture.
                let r = try Self.render(level, w, h, frames: 130, camera: SIMD3(0, 6, 10), look: SIMD3(0, 0, -20))
                let t = r.times.sorted(), wall = r.walls.sorted()
                if round == 1 {
                    report.append(String(format: "%@: GPU %.2f ms, wall %.2f ms a frame (medians of %d; fastest %.2f, %.2f)%@", name,
                                         t[t.count / 2], wall[wall.count / 2], t.count, t[0], wall[0],
                                         r.installed.map { String(format: ", pictures %.1f MB", Double($0.bytes) / 1_048_576) } ?? ""))
                }
            }
        }
        print("[ground cost] a strip of every kind from the saddle, \(w) × \(h):\n  " + report.joined(separator: "\n  "))
    }
}
