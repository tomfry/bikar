import Foundation
import os
import simd
import BikarCore

/// Projected textures on models (materials.json's `"project": "box"`, docs/textures.md): what the model reader needs
/// (`ModelLibrary.convert`), here so Bikar Models reads models exactly as the app does. The picture is laid on in the
/// model's own frame when the model is read (`BoxProjection`), so its texture coordinates ride along wherever the model
/// is copied; the world draws those faces with a material of their own (`ModelTextureShader`), the picture's detail
/// over their colour.
public enum ModelTextures {
    /// How a projected texture's faces are drawn, which is what their material is made from (the projection itself is
    /// in their texture coordinates): its picture, its normal map, how strong the picture's detail is and how deep its
    /// bumps.
    public struct Look: Hashable, Sendable {
        public var texture: String
        public var normal: String?
        public var contrast: Float
        public var bump: Float
    }

    /// The prefix of a projected texture's slot key (`ModelLibrary.Sink.key`'s `lit:` and `glow:` are a `vt`
    /// texture's).
    static let prefix = "proj:"

    /// The slot key a projected texture's faces go under (`proj:base:timber.png|base:timber-n.png|1|1`): faces with the
    /// same look share a mesh and a material, whatever model or material they're from. `Sink.texture` reads its
    /// picture's name back.
    static func key(_ texture: String, _ p: ModelMaterials.Projection) -> String {
        func n(_ x: Float) -> String { String(format: "%.3g", x) }
        return prefix + texture + "|" + (p.normal ?? "") + "|" + n(p.contrast) + "|" + n(p.normal == nil ? 0 : p.bump)
    }

    /// Whether a slot key is a projected texture's.
    public static func isProjected(_ key: String) -> Bool { key.hasPrefix(prefix) }

    /// A projected texture's look from its slot key; nil for any other key.
    public static func look(_ key: String) -> Look? {
        guard isProjected(key) else { return nil }
        let fields = key.dropFirst(prefix.count).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 4, !fields[0].isEmpty, let c = Float(fields[2]), let b = Float(fields[3]) else { return nil }
        return Look(texture: fields[0], normal: fields[1].isEmpty ? nil : fields[1], contrast: c, bump: b)
    }

    /// Whether a model's level of detail draws its projected textures: its far and distant versions are in their
    /// colours (the picture's average where it's the picture's own), with nothing to load or sample.
    static func drawn(_ level: ModelLibrary.Level) -> Bool { level != .far && level != .distant }

    /// The average colour (linear) of `texture`, as `library`'s materials name it: what a projected material that takes
    /// the picture's own colour (`own`) is coloured with, its detail laid over it near, and alone far off. White where
    /// it can't be read.
    static func mean(_ library: String, _ texture: String?) -> SIMD3<Float> {
        guard let texture else { return .one }
        return means.withLock { $0 }?(library, texture) ?? .one
    }

    /// Where a texture's average comes from: the engine's pictures (`Engine.start`, BikarEngine's `MapTextures.mean`),
    /// or Bikar Models', which reads its pictures itself.
    public static let means = OSAllocatedUnfairLock<(@Sendable (String, String) -> SIMD3<Float>?)?>(initialState: nil)
}
