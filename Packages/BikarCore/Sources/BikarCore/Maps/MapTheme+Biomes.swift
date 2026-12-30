import Foundation

/// Each country's own colours: its ground by height and slope, its verge, tarmac, gravel, setts, boardwalk and
/// concrete, the desert's strata, the fields' crops, a city's paving, and the house a map without a style gets.
/// Base/theme.json fills it in place of `WorldModel`'s and `RoadSurface`'s numbers. An empty block for now: nothing
/// draws from it yet, and every field in it is a warning, as any field this version doesn't know is.
extension MapTheme {
    public struct Biomes: Hashable, Sendable {
        public init() {}
    }

    /// `biomes`, the top level's only.
    static func readBiomes(_ o: inout JSONFields, into t: inout MapTheme, issues: inout [MapIssue]) throws {
        try o.object("biomes", &issues) { _ in t.biomes = Biomes() }
    }
}
