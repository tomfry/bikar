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

/// World projections (materials.json's `"project": "world"`, docs/textures.md, `WorldSurfaces`): the reader marks a
/// face with its look's place, the mark goes wherever the face is copied (merged into the ground's tiles, swaying in a
/// chunk), and the world's lit and foliage shaders lay the picture on, keeping the faces' colour.
@MainActor
struct WorldSurfaceTests {
    /// A trunk (two faces, swaying), a rock face and a post in plain colour.
    static let obj = """
    v -0.2 0 0
    v 0.2 0 0
    v 0.2 3 0
    v -0.2 3 0
    vt 0 0 0
    vt 0 0 0.5
    v 1 0 1
    v 2 0 1
    v 2 1 1
    usemtl sway
    f 1/1 2/1 3/2
    f 1/1 3/2 4/2
    usemtl rock
    f 5 6 7
    usemtl post
    f 5 6 7
    """

    static let materials = """
    { "materials": {
        "test-tree/sway": { "texture": "base:bark.png", "project": "world", "normal": "base:bark-n.png", "tile": 1.2 },
        "rock": { "texture": "base:rock.png", "project": "world", "tile": 2, "color": "#808080" },
        "post": { "color": "#3a3a40" } } }
    """

    static func model(_ level: ModelLibrary.Level = .near, library: String = "base") throws -> ModelLibrary.Model {
        let obj = try OBJModel.read(Data(Self.obj.utf8), limits: .model)
        return ModelLibrary.convert(obj, name: "test-tree", materials: try ModelMaterials.read(Data(materials.utf8)), level: level, library: library)
    }

    static func piece(_ m: ModelLibrary.Model, _ material: String) throws -> ModelLibrary.Piece {
        try #require(m.parts.flatMap(\.pieces).first { $0.material == material })
    }

    @Test func theReaderMarksEachFaceWithItsLooksPlace() throws {
        let m = try Self.model()
        let looks = WorldSurfaces.looks(try ModelMaterials.read(Data(Self.materials.utf8)))
        #expect(looks.map(\.texture) == ["base:rock.png", "base:bark.png"], "in the order of their materials' names")
        let rock = try Self.piece(m, "rock"), trunk = try Self.piece(m, "sway"), post = try Self.piece(m, "post")
        #expect(rock.mesh.colors.allSatisfy { $0.w == WorldSurfaces.alpha(0) })
        #expect(trunk.mesh.colors.allSatisfy { $0.w == WorldSurfaces.alpha(1) })
        #expect(post.mesh.colors.allSatisfy { $0.w == 1 }, "a plain material isn't marked")
        #expect(WorldSurfaces.place(alpha: WorldSurfaces.alpha(1)) == 1 && WorldSurfaces.place(alpha: 1) == nil)
        // Nothing else changes: no texture of its own, the face's colour and the shaders' flags as they were.
        #expect(rock.surface == nil && rock.texture == nil && trunk.surface == nil)
        #expect(SIMD3(rock.mesh.colors[0].x, rock.mesh.colors[0].y, rock.mesh.colors[0].z) == Atmosphere.lin(0x808080))
        #expect(rock.mesh.uvs.allSatisfy { $0 == .zero })
        #expect(trunk.mesh.uvs.map(\.y).max() ?? 0 > 1.4, "the trunk's corners keep their weights in the wind")
        #expect(trunk.mesh.positions.count == 4, "and its corners, shared")
    }

    @Test func farVersionsAndAMapsLooks() throws {
        let far = try Self.model(.far)
        #expect(try Self.piece(far, "rock").mesh.colors.allSatisfy { $0.w == 1 }, "a far version is drawn in its colours")
        let map = try Self.model(library: "map-test")
        #expect(try Self.piece(map, "rock").mesh.colors.allSatisfy { $0.w == WorldSurfaces.alpha(WorldSurfaces.perLibrary) },
                "a map's looks take the places after Bikar's own")
    }

    /// The mark goes where the faces go: merged into the ground's tiles (`PropKit`), copied into a chunk.
    @Test func theMarkGoesWhereverTheFacesGo() throws {
        let merged = try Self.model().merged
        #expect(merged.colors.filter { $0.w < 0.5 }.count == 7, "the trunk's corners and the rock's")
        var chunk = MeshData()
        chunk.append(merged, .place(SIMD3(10, 0, 4), yaw: 1, scale: 1.3), tint: SIMD3(repeating: 0.9), phase: 0.4)
        #expect(chunk.colors.filter { $0.w < 0.5 }.count == 7)
        #expect(chunk.colors.contains { $0.w == WorldSurfaces.alpha(1) })
    }

    @Test func theAtlasLaysEachPictureInACellOfItsDetail() throws {
        let checker = try #require(MapTextures.image("base", "base:checker.png"))
        let look = ModelMaterials.WorldLook(texture: "base:checker.png", normal: nil, tile: SIMD2(2, 1), contrast: 0.8, bump: 1)
        let a = try #require(WorldSurfaces.atlas([WorldSurfaces.Source(place: 3, look: look, picture: checker, normal: nil),
                                                  WorldSurfaces.Source(place: 20, look: look, picture: checker, normal: nil)], normals: false))
        #expect(a.width == 1024 && a.height == 256 && a.rows == 1 && a.filled == 2)
        #expect(a.params[3] == SIMD4(0.5, 1, 0.8, 0), "one over its tile, its strength, cell 0 and no bumps")
        #expect(a.params[20] == a.params[3], "two places with one picture share its cell")
        #expect(a.params[0] == .zero)
        // The cell holds the picture's detail: its average is the plain colour (a quarter of 255), its gutter the copies
        // round it.
        var sum = 0
        for y in 8..<248 { for x in 8..<248 { sum += Int(a.bytes[(y * a.width + x) * 4 + 1]) } }
        #expect(abs(Double(sum) / Double(240 * 240) - 255 / Double(WorldSurfaces.detailScale)) < 1)
        #expect(a.bytes[(0 * a.width + 0) * 4] == a.bytes[(240 * a.width + 240) * 4], "the gutter wraps round")
    }

    /// Bikar's own looks: within their places, each picture (and normal map) in Base/textures.
    @Test func bikarsOwnLooksAreAllThere() throws {
        let looks = ModelLibrary.materials("base").worldLooks
        #expect(!looks.isEmpty && looks.count <= WorldSurfaces.perLibrary, "\(looks.count) looks")
        for l in looks {
            #expect(MapTextures.image("base", l.texture) != nil, "\(l.texture)")
            if let n = l.normal { #expect(MapTextures.image("base", n) != nil, "\(n)") }
        }
    }

    // MARK: Drawing

    /// A 4 m wall facing the camera, its colour `colour`, marked with `place` (nil: none), with `uv` as its flags.
    static func wall(_ colour: SIMD3<Float>, place: Int?, uv: SIMD2<Float> = .zero) -> MeshData {
        var m = MeshData()
        m.positions = [SIMD3(-2, 0, 0), SIMD3(2, 0, 0), SIMD3(2, 4, 0), SIMD3(-2, 4, 0)]
        m.colors = Array(repeating: SIMD4(colour, place.map(WorldSurfaces.alpha) ?? 1), count: 4)
        m.uvs = Array(repeating: uv, count: 4)
        m.indices = [0, 1, 2, 0, 2, 3]
        return m
    }

    /// The green channel down the middle of the view (the wall fills it): its mean and its spread.
    static func column(_ mesh: MeshData, _ material: SCNMaterial) throws -> (mean: Double, spread: Double) {
        let size = 128
        let scene = SCNScene()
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
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size), antialiasingMode: .none).cgImage)
        var px = [UInt8](repeating: 0, count: size * size * 4)
        px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        // Its spread down the middle column; its mean over the middle of the view (a column of a photograph needn't
        // average to the picture's average).
        let values = (size / 4..<size * 3 / 4).map { Double(px[($0 * size + size / 2) * 4 + 1]) }
        let mid = values.reduce(0, +) / Double(values.count)
        var area = 0.0
        for y in size / 4..<size * 3 / 4 { for x in size / 8..<size * 7 / 8 { area += Double(px[(y * size + x) * 4 + 1]) } }
        let mean = area / Double(size / 2 * size * 3 / 4)
        return (mean, (values.map { ($0 - mid) * ($0 - mid) }.reduce(0, +) / Double(values.count)).squareRoot())
    }

    /// SceneKit hands the shader a vertex colour times its alpha: a marked face keeps its colour all the same, its looks
    /// drawn or not.
    @Test func aMarkedFaceKeepsItsColour() throws {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let mats = WorldMaterials(a, fogBase: 0, grid: false)
        let grey = SIMD3<Float>(repeating: 0.3)
        let plain = try Self.column(Self.wall(grey, place: nil), mats.props)
        let marked = try Self.column(Self.wall(grey, place: 0), mats.props)
        #expect(plain.mean > 10, "the wall is drawn")
        #expect(abs(marked.mean - plain.mean) < 2, "marked \(marked.mean), plain \(plain.mean)")
        let sway = SIMD2<Float>(0, 1)
        let foliage = try Self.column(Self.wall(grey, place: 0, uv: sway), mats.animated)
        let still = try Self.column(Self.wall(grey, place: nil, uv: sway), mats.animated)
        #expect(abs(foliage.mean - still.mean) < 2, "swaying, marked \(foliage.mean), plain \(still.mean)")
    }

    /// With the world's looks installed, a marked face shows its picture's detail over its colour, no brighter or darker
    /// on the whole; the props' and the foliage's materials alike.
    @Test func theShaderLaysThePicture() throws {
        let a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let mats = WorldMaterials(a, fogBase: 0, grid: false)
        let installed = try #require(WorldSurfaces.install(mats, library: nil, normals: true), "Bikar's own looks")
        #expect(installed.looks == ModelLibrary.materials("base").worldLooks.count)
        let looks = WorldSurfaces.looks(ModelLibrary.materials("base"))
        let rock = try #require(looks.firstIndex { $0.texture == "base:rock.png" })
        let bark = try #require(looks.firstIndex { $0.texture == "base:bark-oak.png" })
        let grey = SIMD3<Float>(repeating: 0.3)
        for (material, uv, place) in [(mats.props, SIMD2<Float>.zero, rock), (mats.animated, SIMD2<Float>(0, 1), bark)] {
            let plain = try Self.column(Self.wall(grey, place: nil, uv: uv), material)
            let laid = try Self.column(Self.wall(grey, place: place, uv: uv), material)
            #expect(laid.spread > max(plain.spread * 3, plain.spread + 4), "the picture shows: \(laid.spread) against \(plain.spread)")
            #expect(abs(laid.mean - plain.mean) < plain.mean * 0.08, "brightness \(laid.mean) against \(plain.mean) (place \(place))")
        }
    }
}
