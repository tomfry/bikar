import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit

/// How a face shines (materials.json's `roughness` and `metal`, `WorldSurfaces.shine`): the reader puts it in the face's
/// colour's alpha at every level of detail, and the props' shaders divide it out and lay the sun and sky on the face.
@MainActor
struct ShineTests {
    static let obj = "v 0 0 0\nv 1 0 0\nv 1 1 0\nvt 0 0\n" + ["chrome", "lacquer", "dull", "bare", "lamp", "picture", "crate", "brick"]
        .map { "usemtl \($0)\nf 1/1 2/1 3/1\n" }.joined()
    static let materials = """
    { "materials": {
        "chrome": { "color": "#808080", "roughness": 0.15, "metal": true },
        "lacquer": { "color": "#c83020", "roughness": 0.3 },
        "dull": { "roughness": 0.9 }, "bare": { "color": "#3a3a40" },
        "lamp": { "roughness": 0.1, "glow": 2 },
        "picture": { "texture": "base:rock.png", "roughness": 0.2 },
        "crate": { "texture": "base:painted-metal.png", "roughness": 0.4, "project": "box" },
        "brick": { "roughness": 0.4, "build": { "wall": "brick", "roof": "slate" } } } }
    """

    static func model(_ level: ModelLibrary.Level) throws -> ModelLibrary.Model {
        ModelLibrary.convert(try OBJModel.read(Data(obj.utf8), limits: .model), name: "test-shine", materials: try ModelMaterials.read(Data(materials.utf8)), level: level)
    }

    @Test(arguments: [ModelLibrary.Level.near, .far]) func roughnessReachesTheFaces(_ level: ModelLibrary.Level) throws {
        let pieces = try Self.model(level).parts.flatMap(\.pieces)
        func alpha(_ name: String) throws -> Float { try #require(pieces.first { $0.material == name }?.mesh.colors.first?.w) }
        let chrome = try #require(WorldSurfaces.shine(alpha: try alpha("chrome"))), lacquer = try #require(WorldSurfaces.shine(alpha: try alpha("lacquer")))
        #expect(chrome.metal && abs(chrome.roughness - 0.15) < 0.001)
        #expect(!lacquer.metal && abs(lacquer.roughness - 0.3) < 0.001)
        #expect(WorldSurfaces.shine(alpha: try alpha("crate")) != nil, "a projected picture's faces too")
        for name in ["dull", "bare", "lamp", "picture", "brick"] { #expect(try alpha(name) == 1, "\(name) doesn't shine") }
        // The face's own colour isn't touched: the shader divides the alpha out.
        let c = try #require(pieces.first { $0.material == "lacquer" }?.mesh.colors.first)
        #expect(SIMD3(c.x, c.y, c.z) == Atmosphere.lin(0xC83020))
    }

    @Test func theMarksDontMeet() {
        for metal in [false, true] {
            for r in stride(from: Float(0), to: WorldSurfaces.dull, by: 0.05) {
                let a = WorldSurfaces.shine(.init(roughness: r, metal: metal))
                #expect(WorldSurfaces.shine(alpha: a)?.metal == metal && abs((WorldSurfaces.shine(alpha: a)?.roughness ?? 9) - r) < 0.001)
                #expect(WorldSurfaces.place(alpha: a) == nil && a > 0.9, "neither a world look's place nor a covered face")
            }
        }
        #expect(WorldSurfaces.shine(alpha: 1) == nil && WorldSurfaces.shine(alpha: WorldSurfaces.covered) == nil)
    }

    @Test func plantsAndBirdsAreStillDrawnInTheirColours() throws {
        #expect(try Self.model(.near).merged.colors.allSatisfy { $0.w == 1 }, "the swaying things' shader knows no shine")
    }

    @Test func thePropsShadersReadIt() {
        for s in [WorldShaders.props, WorldShaders.lit, WorldShaders.projected] { #expect(s.contains("bkRough = saturate(") && s.contains("if (bkRough < 0.999)")) }
        for s in [WorldShaders.foliage, WorldShaders.terrain, WorldShaders.textured] { #expect(!s.contains("bkRough = saturate(")) }
    }

    @Test func bikarsCarsShine() throws {
        for car in ["coupe-80s", "saloon-80s", "convertible-80s"] {
            let pieces = try #require(ModelLibrary.model("base:" + car, exactly: .near)).parts.flatMap(\.pieces)
            func shine(_ m: String) -> (roughness: Float, metal: Bool)? { pieces.first { $0.material == m }?.mesh.colors.first.flatMap { WorldSurfaces.shine(alpha: $0.w) } }
            #expect((shine("paint")?.roughness ?? 1) < 0.3 && shine("hub")?.metal == true && shine("tyre") == nil, "\(car)")
        }
    }
}
