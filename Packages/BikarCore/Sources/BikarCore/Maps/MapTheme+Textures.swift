import Foundation

/// The engine's own textures, slot by slot: which picture each texture the engine draws with is read from,
/// `"textures": { "noise": "base:noise.png", … }` in Base/theme.json, and a map's theme may name its own for any slot.
/// An empty block for now: nothing draws from it yet, and every field in it is a warning, as any field this version
/// doesn't know is.
extension MapTheme {
    public struct TextureSlots: Hashable, Sendable {
        public init() {}
    }

    /// `textures`, the top level's only.
    static func readTextureSlots(_ o: inout JSONFields, into t: inout MapTheme, issues: inout [MapIssue]) throws {
        try o.object("textures", &issues) { _ in t.textureSlots = TextureSlots() }
    }
}
