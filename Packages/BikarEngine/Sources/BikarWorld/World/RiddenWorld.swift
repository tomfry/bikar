import Foundation
import simd
import BikarCore

/// The world as a ride has it, where that isn't all of the map: a ride that's Mars from start to finish, on a map whose
/// land is other countries too. Its far mountains, woods, lakes, roads and landmarks would stand on the Martian horizon, so
/// they're sunk under the sea there: Mars keeps its own ground and the deserts, whose mesas pass for its own, in its own
/// colours. The setup screen's map still shows the whole land (it's drawn from the world this is made from).
extension WorldModel {
    /// This world as the ride draws it: itself, but on such a map and such a ride. Made once, as the ride opens (a few
    /// tens of milliseconds: the roads that are left are indexed again, and the rest is shared).
    public func ridden() -> WorldModel {
        guard plan.isMars, !fields.sinks, waterLevel != nil, hasSeaFloor, let land, !land.regions.isEmpty,
              !land.regions.allSatisfy({ $0.biome == .mars || $0.biome == .desert }) else { return self }
        // Every road ridden keeps its own ground, 300 m either side of it: where the route itself leaves that country, the
        // land is all there.
        for (id, line) in route.lines where id < 1000 {
            var s = 0.0
            while s <= line.length {
                let p = line.position(s), out = line.right(s) * 300
                for q in [p, p + out, p - out] where FieldGrid.keep(fields.sample(q).weights) < 1 { return self }
                s += 40
            }
        }
        return WorldModel(self, land: land.keeping { FieldGrid.keep(fields.sample($0).weights) })
    }

    /// Whether what stands at `p` is there to see: false on the country `ridden` sank.
    public func keeps(_ p: SIMD2<Float>) -> Bool { !fields.sinks || fields.sample(p).keep >= 0.5 }

    /// Whether any of a square of ground is there: false where `ridden` sank all of it.
    public func keepsAny(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>) -> Bool {
        guard fields.sinks else { return true }
        return anywhere(lo, hi) { fields.sample($0).keep > 0 }
    }

    /// Whether any of a square of ground (its map's height grid, before the roads) stands over the snow line.
    public func risesIntoSnow(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>) -> Bool {
        guard let land, land.grid != nil, !fields.sinks else { return false }
        return anywhere(lo, hi) { land.gridHeight($0) ?? 0 > snowline }
    }

    private func anywhere(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>, _ test: (SIMD2<Float>) -> Bool) -> Bool {
        let n = max(Int(((hi.x - lo.x) / 96).rounded(.up)), 1)
        for j in 0...n { for i in 0...n where test(lo + (hi - lo) * SIMD2(Float(i), Float(j)) / Float(n)) { return true } }
        return false
    }

    /// All Mars, as a country's weights.
    static let allMars: BiomeMix = {
        var m = BiomeMix(repeating: 0)
        m[Biome.mars.rawValue] = 1
        return m
    }()

    /// How far under the sea sunk country lies (metres): enough that no tree or roof on it shows.
    static let sunk: Float = 40

    // MARK: What the ground is, by place

    /// How far the ground at a point in a village is its gardens and greens rather than its country's, 0–1: along its
    /// streets, thinning towards its edge.
    func villageGardens(_ g: Ground, _ p: SIMD2<Float>) -> Float {
        guard g.roadDist < 60, let hit = land?.village(at: p) else { return 0 }
        return (1 - sstep(38, 60, g.roadDist)) * (1 - sstep(0.8, 1.0, hit.t))
    }

    /// How far a coast road's verge is beach sand (1) rather than a hill road's gravel and dirt (0): by the shore, and
    /// within a few metres of the sea's own level. (A course on no map has no shore to be near: its height alone says.)
    func beachy(_ g: Ground, _ p: SIMD2<Float>) -> Float {
        guard let wl = waterLevel else { return 1 }
        let low = 1 - sstep(8, 18, (g.h - wl) / Float(route.relief))
        guard low > 0, !fields.shore.isEmpty else { return low }
        return low * (1 - sstep(120, 160, fields.sample(p).shore))
    }

    /// What a mountain's ribs and gullies add to its steepness (either way), where snow lies or not by it: a noise drawn out
    /// down the slope, four or five times as long as it's wide, so a face is streaked with bare rock and snow rather than
    /// all one. Nothing on gentle ground, nor on a map without heights of its own.
    func ribs(_ x: Float, _ z: Float, slope: Float, footprint: Float) -> Float {
        let share = sstep(0.06, 0.16, slope)
        guard share > 0, let land, let e = land.gridHeight(SIMD2(x + 16, z)), let w = land.gridHeight(SIMD2(x - 16, z)),
              let s = land.gridHeight(SIMD2(x, z + 16)), let n = land.gridHeight(SIMD2(x, z - 16)) else { return 0 }
        let fall = SIMD2(w - e, n - s), steep = simd_length(fall)
        guard steep > 1e-3 else { return 0 }
        // As wide as the ground drawn here can show.
        let wide = max(30, footprint * 1.2), step = fall / steep * wide * 0.9
        var sum: Float = 0
        for k in -2...2 {
            let q = (SIMD2(x, z) + step * Float(k)) / wide
            sum += Noise.gradient(q.x, q.y, seed &+ 1429)
        }
        return sum / 5 * 0.7 * share
    }
}

extension FieldGrid {
    /// How much of the land a ride on Mars keeps where the country is `w`: Mars's and the deserts', not the rest.
    static func keep(_ w: BiomeMix) -> Float { sstep(0.2, 0.5, w[Biome.mars.rawValue] + w[Biome.desert.rawValue]) }
}
