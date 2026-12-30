import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// A map's theme zones in the world (theme.json's `zones`, `ThemeZones`; AGENTS.md, "Zones") and its sky pictures,
/// for any map. The sky, light and fog follow the rider being watched (`RideScene`); what this puts on the world's
/// materials once is what's drawn by place: the ground and the lakes in the zone of the road nearest them (a picture of
/// the map, `map`), the zones' roads (`WorldModel.roadSlot`), and the sky pictures.
enum ThemeZoneLook {
    /// The zones by place: a square picture of the map, `side` texels a side over `size` metres from `origin`, each
    /// texel's red, green, blue and alpha how much of each of the first four zones drawn by place (`ThemeZones.placing`)
    /// it has: those of the ridden road nearest it (sampled every 6 m), so the ground beside a stretch of road and
    /// the lakes beside it are in its zone, blending where the zones do along the road.
    struct Map: Sendable {
        var bytes: [UInt8]
        var side: Int
        var origin: SIMD2<Float>
        var size: Float
    }

    static func map(_ w: WorldModel) -> Map? {
        guard let zones = w.zones, !zones.placing.isEmpty else { return nil }
        var pts: [SIMD2<Float>] = [], weights: [SIMD4<Float>] = []
        var lines: [(Int, RoutePolyline)] = [(-1, w.route.main)]
        for k in w.route.branches.keys.sorted() { lines.append((k, w.route.branches[k]!)) }
        for (id, line) in lines where line.length > 1 {
            var s = 0.0
            while s <= line.length {
                pts.append(line.position(s))
                let pw = zones.placedWeights(at: w.lapS(line: id, s: s))
                weights.append(SIMD4((0..<4).map { $0 < pw.count ? pw[$0] : 0 }))
                s += 6
            }
        }
        guard !pts.isEmpty else { return nil }
        var lo = pts[0], hi = pts[0]
        for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let pad: Float = 900
        let size = max(hi.x - lo.x, hi.y - lo.y) + 2 * pad
        let origin = (lo + hi) / 2 - SIMD2(repeating: size / 2)
        let side = 512
        let cell = size / Float(side)
        // The nearest sample to every texel: seeded where the samples fall, then two raster passes (a chamfer
        // transform), each texel taking a neighbour's sample when that's nearer.
        var nearest = [Int32](repeating: -1, count: side * side)
        var dist = [Float](repeating: .greatestFiniteMagnitude, count: side * side)
        func centre(_ i: Int, _ j: Int) -> SIMD2<Float> { origin + SIMD2(Float(i) + 0.5, Float(j) + 0.5) * cell }
        for (k, p) in pts.enumerated() {
            let i = Int((p.x - origin.x) / cell), j = Int((p.y - origin.y) / cell)
            guard i >= 0, i < side, j >= 0, j < side else { continue }
            let d = simd_distance(p, centre(i, j))
            if d < dist[j * side + i] { dist[j * side + i] = d; nearest[j * side + i] = Int32(k) }
        }
        func relax(_ i: Int, _ j: Int, from ni: Int, _ nj: Int) {
            guard ni >= 0, ni < side, nj >= 0, nj < side else { return }
            let k = nearest[nj * side + ni]
            guard k >= 0 else { return }
            let d = simd_distance(pts[Int(k)], centre(i, j))
            if d < dist[j * side + i] { dist[j * side + i] = d; nearest[j * side + i] = k }
        }
        for j in 0..<side {
            for i in 0..<side {
                relax(i, j, from: i - 1, j); relax(i, j, from: i - 1, j - 1); relax(i, j, from: i, j - 1); relax(i, j, from: i + 1, j - 1)
            }
        }
        for j in stride(from: side - 1, through: 0, by: -1) {
            for i in stride(from: side - 1, through: 0, by: -1) {
                relax(i, j, from: i + 1, j); relax(i, j, from: i + 1, j + 1); relax(i, j, from: i, j + 1); relax(i, j, from: i - 1, j + 1)
            }
        }
        // Each texel the mean of the 3 × 3 round it, so where two stretches of road in different zones meet across the
        // ground, the change is soft.
        var raw = [SIMD4<Float>](repeating: .zero, count: side * side)
        for t in 0..<(side * side) where nearest[t] >= 0 { raw[t] = weights[Int(nearest[t])] }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for j in 0..<side {
            for i in 0..<side {
                var sum = SIMD4<Float>.zero, n: Float = 0
                for dj in -1...1 { for di in -1...1 {
                    let x = i + di, y = j + dj
                    guard x >= 0, x < side, y >= 0, y < side else { continue }
                    sum += raw[y * side + x]; n += 1
                } }
                let v = simd_clamp(sum / n, .zero, .one) * 255
                for c in 0..<4 { bytes[(j * side + i) * 4 + c] = UInt8(v[c].rounded()) }
            }
        }
        return Map(bytes: bytes, side: side, origin: origin, size: size)
    }

    /// A zone's surface laid over the theme's (what it leaves out stays the theme's; a texture of its own comes with
    /// its own tile and white unless it gives a colour).
    static func merged(_ base: MapTheme.Surface, _ zone: MapTheme.Surface, defaultTile: Double) -> MapTheme.Surface {
        var s = base
        if let t = zone.texture {
            s.texture = t
            s.tile = zone.tile ?? defaultTile
            s.color = zone.color
        } else {
            if let c = zone.color { s.color = c }
            if let t = zone.tile { s.tile = t }
        }
        if let e = zone.edge { s.edge = e }
        if let l = zone.lines { s.lines = l }
        return s
    }

    /// Puts the zones drawn by place (the ground and water, from `map`), the zones' roads and the sky pictures on the
    /// world's materials, and returns which sky picture is in which of the sky's slots.
    @MainActor static func install(_ w: WorldModel, mats: WorldMaterials, map: Map?) -> [String] {
        let design = w.design
        guard let theme = design.theme, let library = MapPlacements.library(design) else { return [] }
        let pixelArt = theme.pixelArt
        if let zones = w.zones {
            if let map {
                let baseTint = theme.ground.color.map { Atmosphere.lin($0) } ?? .one
                let base = mats.atmosphere
                let ground = zones.placing.map { k -> (image: CGImage?, tile: Float, tint: SIMD3<Float>) in
                    let g = merged(theme.ground, zones.zones[k].look.ground, defaultTile: 16)
                    let image = g.texture.flatMap { MapTextures.image(library, $0, ground: true) }
                    let tint = (g.color.map { Atmosphere.lin($0) } ?? .one) / simd_max(baseTint, SIMD3(repeating: 0.02))
                    return (image, Float(g.tile ?? 16), tint)
                }
                let water = zones.placing.map { k -> (colour: SIMD3<Float>, glow: Float, flow: Float) in
                    let z = zones.zones[k].look.water
                    return (z.color.map { Atmosphere.lin($0) } ?? base.water, Float(z.glow ?? Double(base.waterGlow)), Float(z.flow ?? Double(base.waterFlow)))
                }
                mats.setZones(map: map.bytes, side: map.side, origin: map.origin, size: map.size, ground: ground, water: water, pixelArt: pixelArt)
            }
            if !zones.roads.isEmpty {
                let roads = zones.roads.map { road -> (image: CGImage?, tile: Float, edge: SIMD3<Float>?) in
                    let r = merged(theme.road, road, defaultTile: 8)
                    return (r.texture.flatMap { MapTextures.image(library, $0) }, Float(r.tile ?? 8), r.edge.map { Atmosphere.lin($0) })
                }
                mats.setRoadZones(roads, pixelArt: pixelArt)
            }
        }
        if theme.sun.square { mats.setSquareSun() }
        // The sky pictures: the theme's and its zones', in slots.
        let names = Array((w.zones?.allSkyPictures ?? theme.sky.texture.map { [$0] } ?? []).prefix(4))
        guard !names.isEmpty else { return [] }
        var heights: [String: Double] = [:]
        if let t = theme.sky.texture { heights[t] = theme.sky.height ?? 20 }
        for z in w.zones?.zones ?? [] { if let t = z.look.sky.texture { heights[t] = z.look.sky.height ?? heights[t] ?? 20 } }
        var pics: [(image: CGImage, height: Float)] = []
        var slots: [String] = []
        for n in names {
            guard let image = MapTextures.image(library, n, sky: true) else { continue }
            pics.append((image, Float(heights[n] ?? 20)))
            slots.append(n)
        }
        mats.setSkyPictures(pics, pixelArt: pixelArt, weights: slots.first == theme.sky.texture ? SIMD4(1, 0, 0, 0) : .zero)
        return slots
    }

    /// How much of each sky picture slot shows, from the zones' weights where the watched rider is.
    static func pictureWeights(_ zones: ThemeZones?, _ w: [Double], slots: [String], theme: MapTheme?) -> SIMD4<Float> {
        var out = SIMD4<Float>.zero
        let shown = zones?.skyPictures(w) ?? (theme?.sky.texture.map { [$0: 1.0] } ?? [:])
        for (i, n) in slots.prefix(4).enumerated() { out[i] = Float(shown[n] ?? 0) }
        return out
    }
}
