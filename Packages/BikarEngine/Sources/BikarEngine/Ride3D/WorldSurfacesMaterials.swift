import Foundation
import ImageIO
import SceneKit
import simd
import BikarCore
import BikarModelKit

// World projections on the world's own materials (`WorldMaterials`): the engine's side of `WorldSurfaces`.
extension WorldSurfaces {
    /// The world's materials that draw world projections: the props' (lit) and the foliage's.
    @MainActor static func materials(_ mats: WorldMaterials) -> [SCNMaterial] { [mats.props, mats.animated] }

    /// A lit or foliage material with no world projections drawn (the shader's arguments bound, and off): every one is
    /// made so (`WorldMaterials`), and `install` turns them on. `carries`: its meshes carry marked faces (the props', the
    /// foliage's), which keep their colour (the shader divides SceneKit's alpha out of it).
    @MainActor static func off(_ m: SCNMaterial, carries: Bool = false) {
        let blank = SCNMaterialProperty(contents: RetroTextures.white as Any)
        m.setValue(blank, forKey: "wSurf")
        m.setValue(blank, forKey: "wSurfP")
        m.set("wSurfK", SIMD4<Float>(0, 0, carries ? 1 : 0, 0))
    }

    /// What a world's atlas holds once it's installed: how many places have a look, its size and its GPU bytes.
    struct Installed: Sendable {
        var looks: Int
        var width: Int
        var height: Int
        var bytes: Int
    }

    /// Puts the world's looks on its materials (`materials`): Bikar's own and those of `library` (the ride's map; nil
    /// for none), with their normal maps when `normals` (the Spectacular and Ultra settings). Loads the pictures the
    /// looks name, once a world, and nothing when no material is laid in the world. Nil when there's no atlas (the faces
    /// stay in their colours).
    @MainActor @discardableResult
    static func install(_ mats: WorldMaterials, library: String?, normals: Bool) -> Installed? {
        let start = Date()
        var sources: [Source] = []
        var libraries = [("base", 0)]
        if let library, library != "base" { libraries.append((library, perLibrary)) }
        for (lib, first) in libraries {
            for (i, look) in looks(ModelLibrary.materials(lib)).enumerated() {
                sources.append(Source(place: first + i, look: look, picture: picture(lib, look.texture),
                                      normal: normals ? look.normal.flatMap { picture(lib, $0) } : nil))
            }
        }
        guard !sources.isEmpty, let device = MTLCreateSystemDefaultDevice(), let a = atlas(sources, normals: normals),
              let t = gpu(a, device: device), let p = gpu(params: a.params, device: device) else { return nil }
        // The foliage's wind, so a swaying face is laid where it stands at rest (`body`).
        let wind = mats.windStrength
        let property = SCNMaterialProperty(contents: t), looks = SCNMaterialProperty(contents: p)
        for m in materials(mats) {
            m.setValue(property, forKey: "wSurf")
            m.setValue(looks, forKey: "wSurfP")
            m.set("wSurfK", SIMD4(1, a.normals ? 1 : 0, Float(a.rows), wind))
        }
        let made = Installed(looks: a.filled, width: a.width, height: a.height, bytes: gpuBytes(a))
        if LaunchFlags.perf {
            print(String(format: "[perf] world surfaces: %d looks, atlas %d×%d, %.1f MB on the GPU, made in %.0f ms", made.looks, made.width,
                         made.height, Double(made.bytes) / 1_048_576, Date().timeIntervalSince(start) * 1000))
        }
        return made
    }

    /// A picture for the atlas: Bikar's own read from the app and let go of once the atlas is made (the 9 of its own
    /// would otherwise stay decoded all ride, about 10 MB); a map's through `MapTextures`, within its budget.
    static func picture(_ library: String, _ name: String) -> CGImage? {
        guard name.hasPrefix(ModelMaterials.basePrefix) else { return MapTextures.image(library, name) }
        let file = String(name.dropFirst(ModelMaterials.basePrefix.count))
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard file.hasSuffix(".png"), ModelNames.isValid(Array(file.dropLast(4).utf8)),
              let url = Bundle.main.url(forResource: String(file.dropLast(4)), withExtension: "png", subdirectory: BaseFolder.textures),
              let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }
}
