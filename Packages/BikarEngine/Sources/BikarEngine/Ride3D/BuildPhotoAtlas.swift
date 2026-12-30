import Foundation
import Metal
import SceneKit
import simd
import BikarCore
import BikarModelKit

/// The building materials in photographs (Base/theme.json's `shading.build`; docs/textures.md, "Houses"): the atlas of
/// one photograph per material that `WorldShaders.vernacular` lays over walls and roofs in place of the drawn pattern,
/// each tinted by the house's own colour, and the numbers that say how. Bikar's own theme's, for every map (a map's
/// theme's `shading.build` is checked, not drawn yet).
enum BuildPhotoAtlas {
    /// Each material's numbers, in `BuildMat`'s order, as the shader takes them: its photograph's (contrast, metres a
    /// copy covers, chroma, bump), all 0 for a material that keeps its drawn pattern; and its photograph's average
    /// colour, linear (w: how weathered it is, `BuildPhoto.weather`).
    struct Table: Sendable {
        var photo = [SIMD4<Float>](repeating: .zero, count: 16)
        var mean = [SIMD4<Float>](repeating: SIMD4(0.5, 0.5, 0.5, 0), count: 16)
        var photos: String?
        var normals: String?
    }

    /// Read once, from the app's Base: its theme and its atlas's tiles' averages. Empty if either is missing.
    static let table: Table = read()

    private static func read() -> Table {
        var out = Table()
        // `-bikar-build-photos off`: every material keeps its drawn pattern (to compare).
        if LaunchFlags.value("-bikar-build-photos") == "off" { return out }
        defer { if LaunchFlags.perf { print("[build photos] \(out.photo.filter { $0.y > 0 }.count) materials in photographs") } }
        guard let b = MapTheme.bundledBase?.shading.build, let atlas = MapTextures.image("base", b.photos),
              atlas.width == BuildPhotoAtlasLayout.side, atlas.height == BuildPhotoAtlasLayout.side else { return out }
        out.photos = b.photos
        out.normals = b.normals
        for (i, name) in ModelMaterials.buildMaterials.enumerated() where i < 16 {
            guard let p = b.materials[name] else { continue }
            out.mean[i].w = Float(p.weather)
            out.photo[i] = SIMD4(Float(p.contrast), Float(p.tile), Float(p.chroma), Float(p.bump))
            let r = BuildPhotoAtlasLayout.repeatRect(i)
            if let tile = atlas.cropping(to: r) {
                let m = MapTextures.average(tile)
                out.mean[i] = SIMD4(m, Float(p.weather))
            }
        }
        return out
    }

    /// Main thread: the atlases on the GPU, uploaded once and kept (about 5.6 MB each with their mipmaps).
    @MainActor private static var colourTexture: MTLTexture??
    @MainActor private static var normalTexture: MTLTexture??

    /// The colour atlas as sRGB (the shader reads linear colour); nil without one.
    @MainActor static var colour: MTLTexture? {
        if let t = colourTexture { return t }
        let t = table.photos.flatMap { MapTextures.image("base", $0) }.flatMap { MapTextures.gpu($0, srgb: true) }
        colourTexture = .some(t)
        return t
    }

    /// The normal maps' atlas, as the numbers it holds; nil without one. Only asked for where bumps are drawn.
    @MainActor static var normals: MTLTexture? {
        if let t = normalTexture { return t }
        let t = table.normals.flatMap { MapTextures.image("base", $0) }.flatMap { MapTextures.gpu($0, srgb: false) }
        normalTexture = .some(t)
        return t
    }

    /// Binds the atlases to a lit material that reads them (`WorldShaders.vernacularArgs`): the colours always, the bumps
    /// when `bumps` (Spectacular and Ultra), otherwise a blank and `wBuildK.x` 0, so the shader skips them.
    @MainActor static func bind(_ m: SCNMaterial, bumps: Bool) {
        let blank = RetroTextures.white as Any
        m.setValue(SCNMaterialProperty(contents: colour.map { $0 as Any } ?? blank), forKey: "wBuildC")
        let n = bumps ? normals : nil
        m.setValue(SCNMaterialProperty(contents: n.map { $0 as Any } ?? blank), forKey: "wBuildN")
        m.setValue(NSValue(scnVector4: SCNVector4(n == nil ? 0 : 1, 0, 0, 0)), forKey: "wBuildK")
        if LaunchFlags.perf && bumps { print("[build photos] bumps \(n == nil ? "off: no normal maps" : "on")") }
    }
}

/// Where each material's photograph is in the atlas (`BuildPhotos`: 4 × 4 tiles of 256 px, a 240 px repeat
/// inside each).
enum BuildPhotoAtlasLayout {
    static let side = BuildPhotos.side
    /// Material `i`'s repeat, in the atlas's pixels from its top left.
    static func repeatRect(_ i: Int) -> CGRect {
        let g = BuildPhotos.grid, t = BuildPhotos.tile, p = BuildPhotos.pad
        return CGRect(x: (i % g) * t + p, y: (i / g) * t + p, width: BuildPhotos.inner, height: BuildPhotos.inner)
    }
}
