import Foundation
#if canImport(simd)
import simd
#endif

/// A region of a map's country (map.json's `world.regions`): a biome round a centre, reaching about `radius` metres.
public struct MapRegion: Hashable, Sendable {
    public var name: String
    public var biome: Biome
    public var centre: SIMD2<Double>
    public var radius: Double

    public init(name: String, biome: Biome, centre: SIMD2<Double>, radius: Double) {
        self.name = name
        self.biome = biome
        self.centre = centre
        self.radius = radius
    }
}

/// Where in a map's country a point is, without a world: the regions blend by distance into a biome mix, and a route's
/// zones are read off the map along its road. Pure, so every target can use it. `lo` and `size` are the box a route's
/// unit coordinates live in (its design's `dataLo` and `dataSize`).
public struct RegionField: Sendable {
    public var regions: [MapRegion]
    public var lo: SIMD2<Double>
    public var size: Double

    public init(regions: [MapRegion], lo: SIMD2<Double>, size: Double) {
        self.regions = regions
        self.lo = lo
        self.size = size
    }

    /// Biome weights at a point of the map (metres).
    public func biome(atMetres p: SIMD2<Double>) -> BiomeMix {
        var mix = BiomeMix(repeating: 0)
        var total: Float = 0
        for r in regions {
            let d = simd_distance(p, r.centre) / r.radius
            let w = Float(exp(-d * d * 2.2))
            mix[r.biome.rawValue] += w
            total += w
        }
        if total > 1e-6 { return mix / total }
        var one = BiomeMix(repeating: 0)
        one[Biome.village.rawValue] = 1
        return one
    }

    public func dominantBiome(atMetres p: SIMD2<Double>) -> Biome {
        let m = biome(atMetres: p)
        var best = 0
        for i in 1..<Biome.count where m[i] > m[best] { best = i }
        return Biome(rawValue: best) ?? .village
    }

    /// The country a route passes through, as zones along one lap (fractions of the lap), merging stretches shorter
    /// than `minimum` metres into their neighbours.
    public func zones(of design: RouteDesign, lapLength: Double, minimum: Double = 700) -> [(u: Double, biome: Biome)] {
        let line = design.polyline()
        var out: [(u: Double, biome: Biome)] = []
        let steps = max(Int(lapLength / 150), 8)
        for i in 0..<steps {
            let u = Double(i) / Double(steps)
            let p = RouteDesign.point(line, at: u) * size + lo
            let b = dominantBiome(atMetres: p)
            if out.last?.biome != b { out.append((u, b)) }
        }
        // Merge the shortest stretches into their predecessors until none is shorter than the minimum.
        var changed = true
        while changed, out.count > 1 {
            changed = false
            for i in 1..<out.count {
                let end = i + 1 < out.count ? out[i + 1].u : 1
                if (end - out[i].u) * lapLength < minimum {
                    out.remove(at: i)
                    changed = true
                    break
                }
            }
            if out.count > 1, out[1].u * lapLength < minimum { out[0].biome = out[1].biome; out.remove(at: 1); changed = true }
        }
        // Neighbours of the same kind collapse.
        var merged: [(u: Double, biome: Biome)] = []
        for z in out where merged.last?.biome != z.biome { merged.append(z) }
        return merged
    }

    /// Where a split's other road goes: the biome at its middle.
    public func branchBiome(of split: SplitDesign) -> Biome? {
        guard !split.alt.isEmpty else { return nil }
        let mid = split.alt[split.alt.count / 2] * size + lo
        return dominantBiome(atMetres: mid)
    }
}
