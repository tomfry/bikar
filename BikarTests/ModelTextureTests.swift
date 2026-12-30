import Foundation
import Testing
import simd
import UIKit
import SceneKit
import Metal
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Models' projected textures (materials.json's `"project": "box"`, docs/textures.md): the reader lays the picture on
/// in the model's frame (`ModelLibrary.convert`), the faces keep their coordinates in a dressed chunk and a map's
/// placements, and the world's material for them builds and draws the picture's detail over the faces' colour
/// (`ModelTextureShader`).
@MainActor
struct ModelTextureTests {
    /// A rail 2 m long (along z), 0.1 m by 0.1 m, in the material `rail`; and a post in plain colour.
    static let obj = """
    v -0.05 0.5 0
    v 0.05 0.5 0
    v 0.05 0.6 0
    v -0.05 0.6 0
    v -0.05 0.5 -2
    v 0.05 0.5 -2
    v 0.05 0.6 -2
    v -0.05 0.6 -2
    usemtl rail
    f 1 2 3 4
    f 6 5 8 7
    f 2 6 7 3
    f 5 1 4 8
    f 4 3 7 8
    f 5 6 2 1
    usemtl post
    f 1 2 3
    """

    static let materials = """
    { "materials": {
        "rail": { "texture": "base:checker.png", "project": "box", "tile": [0.5, 1], "grain": "z", "color": "#8a6a4a" },
        "post": { "color": "#3a3a40" } } }
    """

    static func model(_ level: ModelLibrary.Level = .near, materials: String = materials) throws -> ModelLibrary.Model {
        let obj = try OBJModel.read(Data(Self.obj.utf8), limits: .model)
        return ModelLibrary.convert(obj, name: "test-rail", materials: try ModelMaterials.read(Data(materials.utf8)), level: level)
    }

    @Test func theReaderLaysThePictureOnInTheModelsFrame() throws {
        let m = try Self.model()
        let rail = try #require(m.parts.first?.pieces.first { $0.material == "rail" })
        let p = ModelMaterials.Projection(tile: SIMD2(0.5, 1), grain: .z)
        #expect(rail.surface == ModelTextures.key("base:checker.png", p))
        #expect(rail.texture == "base:checker.png")
        #expect(rail.mesh.uvs.count == rail.mesh.positions.count)
        #expect(rail.mesh.positions.count == 24, "each side of the rail its own corners")
        // Along the rail (2 m) is two copies of the picture's height.
        let vs = rail.mesh.uvs.map(\.y)
        #expect(abs((vs.max() ?? 0) - (vs.min() ?? 0) - 2) < 1e-4)
        #expect(rail.colour == Atmosphere.lin(0x8a6a4a), "the material's colour stays the faces' colour")
        let post = try #require(m.parts.first?.pieces.first { $0.material == "post" })
        #expect(post.surface == nil && post.texture == nil)
        #expect(post.mesh.uvs.allSatisfy { $0 == .zero }, "a plain face's coordinates are the shaders' flags, none")
    }

    @Test func farVersionsAreDrawnInTheirColours() throws {
        let rail = try #require(try Self.model(.far).parts.first?.pieces.first { $0.material == "rail" })
        #expect(rail.surface == nil && rail.texture == nil)
        #expect(rail.mesh.uvs.allSatisfy { $0 == .zero })
        #expect(rail.mesh.positions.count == 8, "as the file has it")
    }

    /// A material that takes the picture's own colour is coloured with the picture's average, near and far.
    @Test func ownTakesThePicturesAverage() throws {
        let own = try Self.model(materials: """
        { "materials": { "rail": { "texture": "base:checker.png", "project": "box", "own": true } } }
        """)
        let rail = try #require(own.parts.first?.pieces.first { $0.material == "rail" })
        let mean = try #require(MapTextures.mean("base", "base:checker.png"), "Base/textures/checker.png is in the app")
        #expect(rail.colour == mean)
        #expect(rail.mesh.colors.allSatisfy { SIMD3($0.x, $0.y, $0.z) == mean })
    }

    @Test func aDressedChunkKeepsProjectedFacesApart() throws {
        let m = try Self.model()
        var ch = RouteDressing.Chunk()
        RoadsideScenes.put(&ch, m, .place(SIMD3(10, 0, 20), yaw: 0.5), tints: [:]) { _, _ in 0 }
        let key = try #require(ch.textured.keys.first)
        #expect(ModelTextures.isProjected(key))
        #expect(ch.textured[key]?.indices.count == 36, "the rail's twelve triangles")
        #expect(ch.props.indices.count == 3, "the post in the props")
        #expect(ch.textured[key]?.uvs == m.parts[0].pieces.first { $0.material == "rail" }?.mesh.uvs, "its coordinates as the model's")
        // Placed on trial (a chunk of its own, taken in when it fits: `absorb`), it keeps them.
        var trial = RouteDressing.Chunk(), real = RouteDressing.Chunk()
        RoadsideScenes.put(&trial, m, .place(SIMD3(10, 0, 20), yaw: 0.5), tints: [:]) { _, _ in 0 }
        real.absorb(trial)
        #expect(real.textured[key]?.indices.count == 36, "the rail's twelve triangles, absorbed")
        ch.bake()
        #expect(ch.textured.isEmpty)
        #expect(ch.texturedGeos.map(\.key) == [key])
    }

    /// A prop placed in trial and taken into the chunk (`Chunk.absorb`: the country's props, clear of what's there)
    /// keeps its projected faces; and a merged copy (the ground's bulk props) has them in their colours, with no
    /// coordinates to read as the shaders' flags.
    @Test func absorbedAndMergedCopiesKeepTheirFaces() throws {
        let m = try Self.model()
        var trial = RouteDressing.Chunk()
        RoadsideScenes.put(&trial, m, .place(SIMD3(10, 0, 20), yaw: 0.5), tints: [:]) { _, _ in 0 }
        var ch = RouteDressing.Chunk()
        ch.absorb(trial)
        #expect(ch.textured.values.reduce(0) { $0 + $1.indices.count } == 36, "the rail's twelve triangles")
        let merged = m.merged
        #expect(merged.indices.count == 39, "the rail and the post")
        #expect(merged.uvs.allSatisfy { $0 == .zero })
    }

    @Test func aMapsPlacementsDrawThemWithTheirOwnSlot() throws {
        var sink = ModelLibrary.Sink()
        try Self.model().add(to: &sink, matrix_identity_float4x4)
        let key = try #require(sink.textured.keys.first)
        #expect(ModelLibrary.Sink.texture(key) == "base:checker.png")
        #expect(!ModelLibrary.Sink.glows(key))
        let slots = MapPlacements.slots(sink, around: .zero, drawable: [ModelLibrary.Sink.texture(key)])
        #expect(slots[.textured(key)] != nil)
        #expect(MapPlacements.Slot.textured(key).solid)
    }

    /// A landmark's kit (a map's book draws it: `LandmarkModels.drawn`) and a parked vehicle (`VehicleModel`) keep a
    /// projected texture's faces apart, with their coordinates, so their cells draw the picture; where nothing draws it
    /// (a turning part, a far version, the map's table) they're folded into the lit faces in their colours, never lost.
    @Test func landmarksAndVehiclesKeepProjectedFaces() throws {
        let m = try Self.model()
        var sink = ModelLibrary.Sink()
        m.add(to: &sink, matrix_identity_float4x4)
        var kit = Landmarks.Kit()
        kit.props = sink.props
        kit.textured = LandmarkModels.projected(sink)
        let key = try #require(kit.textured.keys.first)
        #expect(ModelTextures.isProjected(key))
        #expect(kit.textured[key]?.indices.count == 36, "the rail's twelve triangles")
        var placed = Landmarks.Kit()
        placed.append(kit, .place(SIMD3(5, 0, 5), yaw: 1))
        #expect(placed.textured[key]?.indices.count == 36, "carried where it's placed")
        #expect(placed.textured[key]?.uvs == kit.textured[key]?.uvs, "its coordinates as laid on")
        var folded = placed
        folded.foldTextured()
        #expect(folded.textured.isEmpty)
        #expect(folded.props.indices.count == 3 + 36, "the post and the rail, lit")
        #expect(folded.props.uvs.allSatisfy { $0 == .zero }, "no coordinates read as the shaders' flags")

        // A vehicle: its rail into a chunk's projected faces, or into the lit faces when there's no chunk.
        var v = VehicleModel()
        v.props = sink.props
        v.textured = kit.textured
        var ch = RouteDressing.Chunk()
        v.place(&ch, SIMD3(1, 0, 2), yaw: 0.3)
        #expect(ch.textured[key]?.indices.count == 36)
        #expect(ch.props.indices.count == 3)
        var props = MeshData(), glow = MeshData()
        v.place(&props, &glow, SIMD3(1, 0, 2), yaw: 0.3)
        #expect(props.indices.count == 3 + 36)
        #expect(props.uvs.allSatisfy { $0 == .zero })
    }

    /// The material builds, and draws: the checker's squares over the rail's colour, where the plain props material
    /// draws one flat colour.
    @Test func theMaterialBuildsAndDrawsThePicture() throws {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let mats = WorldMaterials(a, fogBase: 0, grid: false)
        mats.modelNormals = true
        let key = ModelTextures.key("base:checker.png", ModelMaterials.Projection(tile: SIMD2(4, 4)))
        let m = ModelTextureShader.material(key, library: nil, pixelArt: false, mats: mats)
        #expect(m.shaderModifiers?[.fragment] == WorldShaders.projected)
        #expect(ModelTextureShader.material(key, library: nil, pixelArt: false, mats: mats) === m, "made once")
        #expect((m.value(forKey: "wProjC") as? SCNMaterialProperty)?.contents is MTLTexture, "the picture on the GPU")

        // A 4 m wall facing the camera, its picture laid on as a model's would be.
        var wall = MeshData()
        let (q, i): ([SIMD3<Float>], [UInt32]) = ([SIMD3(-2, 0, 0), SIMD3(2, 0, 0), SIMD3(2, 4, 0), SIMD3(-2, 4, 0)], [0, 1, 2, 0, 2, 3])
        let laid = BoxProjection.apply(positions: q, indices: i, ModelMaterials.Projection(tile: SIMD2(4, 4)))
        wall.positions = laid.source.map { q[$0] }
        wall.colors = Array(repeating: SIMD4(0.5, 0.5, 0.5, 1), count: wall.positions.count)
        wall.uvs = laid.uvs
        wall.indices = laid.indices
        var means: [Double] = []
        func spread(_ material: SCNMaterial, laid: Bool) throws -> Double {
            let scene = SCNScene()
            var mesh = wall
            // The props read a face's coordinates as what it's built of: plain faces have none.
            if !laid { mesh.uvs = Array(repeating: .zero, count: mesh.positions.count) }
            let box = try #require(mesh.makeGeometry())
            scene.rootNode.addChildNode(box.node(material))
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.zNear = 0.1
            camera.camera?.zFar = 100
            camera.simdPosition = SIMD3(0, 2, 3)
            camera.simdLook(at: SIMD3(0, 2, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            scene.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let size = 128
            let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .none).cgImage)
            var px = [UInt8](repeating: 0, count: size * size * 4)
            px.withUnsafeMutableBytes { b in
                CGContext(data: b.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                    .draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            }
            // The green channel down the middle column, where the wall fills the view.
            let column = (size / 4..<size * 3 / 4).map { Double(px[($0 * size + size / 2) * 4 + 1]) }
            let mean = column.reduce(0, +) / Double(column.count)
            #expect(mean > 10, "the wall is drawn (the shader built)")
            means.append(mean)
            return (column.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(column.count)).squareRoot()
        }
        let textured = try spread(m, laid: true), plain = try spread(mats.props, laid: false)
        // The checker's greys (110 and 160) under the day's light are about 15 apart in the picture; the plain wall's
        // grain about 1.
        #expect(textured > max(plain * 4, plain + 6), "the checker's squares show: \(textured) against \(plain)")
        // The detail is the picture over its own average, so the wall keeps its colour: no brighter or darker on the whole
        // (a picture read in one colour space and averaged in another drifts by much more).
        #expect(abs(means[0] - means[1]) < means[1] * 0.08, "the textured wall's brightness \(means[0]) against the plain one's \(means[1])")
    }

    /// A grey PNG (one channel, as ambientCG's Fabric036 comes) laid on as a projected texture is drawn grey, not red:
    /// it's decoded into sRGB RGBA (`MapTextures.decode`) before it goes up (`MapTextures.gpu`), so every pixel on the GPU
    /// has its grey in red, green and blue alike, and its average is neutral.
    @Test func aGreyPictureIsDrawnGreyNotRed() throws {
        let side = 16
        var grey = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side { for x in 0..<side { grey[y * side + x] = UInt8(40 + (x * 11 + y * 3) % 180) } }
        let provider = try #require(CGDataProvider(data: Data(grey) as CFData))
        let image = try #require(CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                                         space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let png = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(png as CFMutableData, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))

        let decoded = try #require(MapTextures.decode(png as Data, side: side), "a grey PNG decodes")
        let texture = try #require(MapTextures.gpu(decoded, srgb: true), "and goes up")
        #expect(texture.pixelFormat == .rgba8Unorm_srgb)
        var px = [UInt8](repeating: 0, count: side * side * 4)
        // (The GPU's own memory: copied back to read it.)
        let back = try #require(texture.device.makeBuffer(length: px.count, options: .storageModeShared))
        let cb = try #require(texture.device.makeCommandQueue()?.makeCommandBuffer()), blit = try #require(cb.makeBlitCommandEncoder())
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: side, height: side, depth: 1),
                  to: back, destinationOffset: 0, destinationBytesPerRow: side * 4, destinationBytesPerImage: px.count)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        px.withUnsafeMutableBytes { $0.copyMemory(from: UnsafeRawBufferPointer(start: back.contents(), count: $0.count)) }
        var spread = 0
        for i in 0..<(side * side) {
            let (r, g, b) = (Int(px[i * 4]), Int(px[i * 4 + 1]), Int(px[i * 4 + 2]))
            spread = max(spread, abs(r - g), abs(g - b), abs(r - b))
        }
        #expect(spread <= 1, "every pixel neutral, its grey in red, green and blue: \(spread) apart at most")
        #expect(px.enumerated().contains { $0.offset % 4 == 0 && $0.element > 100 }, "and not black")
        let mean = MapTextures.average(decoded)
        #expect(abs(mean.x - mean.y) < 0.01 && abs(mean.y - mean.z) < 0.01, "its average neutral: \(mean)")
    }
}
