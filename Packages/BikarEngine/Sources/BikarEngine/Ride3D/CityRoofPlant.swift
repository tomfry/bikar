import Foundation
import simd
import BikarCore
import BikarModelKit

/// What's on a city's flat roofs: each its own grey (the kit's `roof.0` to `roofs`), and on a big one near the road a
/// plant room set back from its edges with a unit or two beside it (the kit's part `roof-plant`, a metre each way, to the
/// `plant.*` measures).
extension Landmarks.CityBuild {
    /// A flat roof's colour, where its style has none: one of the kit's, by the building's hash.
    static func flatRoof(_ h: UInt32, _ look: CityLook) -> SIMD3<Float> {
        let n = UInt32(max(look.n("roofs", 0), 0))
        return n > 0 ? look.c("roof.\((h >> 13) % n)") : look.c("roof")
    }

    /// A box on a roof: its middle, its half extents along the building's axis and across it, and its height.
    struct RoofBox {
        var centre: SIMD2<Float>
        var half: SIMD2<Float>
        var height: Float
    }

    /// The plant on a roof (the plant room first): none on a small one, nor where every place for it is too near an edge
    /// (a courtyard's, a thin wing's). In the ring's own box, tried in the middle and then towards its ends and sides, then smaller.
    static func plantBoxes(_ ring: [SIMD2<Float>], hash h: UInt32, _ look: CityLook) -> (boxes: [RoofBox], yaw: Float) {
        let area = look.n("plant.area", 400)
        guard area > 0, abs(signedArea(ring)) > area else { return ([], 0) }
        let box = obb(ring), poly = GroundPolygon(ring), across = SIMD2(-box.axis.y, box.axis.x)
        let edge = look.n("plant.edge", 5)
        func fits(_ c: SIMD2<Float>, _ half: SIMD2<Float>, _ edge: Float) -> Bool {
            for (u, v) in [(-1, -1), (1, -1), (1, 1), (-1, 1), (0, 0)] as [(Float, Float)] {
                let p = c + box.axis * (u * half.x) + across * (v * half.y)
                guard poly.contains(p), poly.edgeDistance(p) >= edge else { return false }
            }
            return true
        }
        let high = look.n("plant.height", 2.8) * (0.9 + 0.05 * Float((h >> 3) % 5))
        let full = SIMD2(min(max(box.half.x * look.n("plant.length", 0.22), 2.5), 8), min(max(box.half.y * look.n("plant.width", 0.35), 1.5), 4))
        let way: Float = (h >> 17) % 2 == 0 ? 1 : -1
        let spots: [(Float, Float)] = [(0.15, 0), (-0.35, 0), (0.5, 0), (-0.5, 0), (0, 0.4), (0, -0.4)]
        for (size, u, v) in spots.map({ (Float(1), $0.0, $0.1) }) + spots.map({ (Float(0.6), $0.0, $0.1) }) {
            let half = full * size
            let c = box.centre + box.axis * (u * way * box.half.x) + across * (v * box.half.y)
            guard fits(c, half, edge) else { continue }
            var out = [RoofBox(centre: c, half: half, height: high)]
            let unit = look.n("plant.unit", 1.5)
            for k in 0..<Int((h >> 19) % 3) {
                let p = c + box.axis * ((k == 0 ? 1 : -1) * way * (half.x + unit * 1.6)) + across * (half.y * 0.4)
                if fits(p, SIMD2(repeating: unit / 2), edge * 0.8) { out.append(RoofBox(centre: p, half: SIMD2(repeating: unit / 2), height: unit * 0.8)) }
            }
            return (out, box.yaw)
        }
        return ([], 0)
    }

    /// Puts it there: on a plain block's flat roof at least `plant.least` over the ground, within `plant.reach` of the road
    /// you ride, with no other part standing on it. From far off, the plant room alone.
    static func plant(_ kit: inout Landmarks.Kit, _ far: inout Landmarks.Kit, _ w: WorldModel, _ s: Standing, hash h: UInt32, look: CityLook) {
        let b = s.building
        // (The road is asked for last: most of a city's roofs are too low or too small.)
        guard !b.hipped, !s.carries, b.height >= look.n("plant.least", 12), abs(signedArea(s.ring)) > look.n("plant.area", 400),
              look.parts["roof-plant"] != nil, w.index.nearest(s.centre, within: look.n("plant.reach", 150)) != nil else { return }
        let (boxes, yaw) = plantBoxes(s.ring, hash: h, look)
        let tints = ["paint": flatRoof(h &+ 0x2000, look) * 1.15]
        for (k, p) in boxes.enumerated() {
            let t = simd_float4x4.place(SIMD3(p.centre.x, s.high + b.height - 0.02, p.centre.y), yaw: yaw, scale: SIMD3(2 * p.half.x, p.height, 2 * p.half.y))
            look.put("roof-plant", &kit, t, tints: tints)
            if k == 0 { look.put("roof-plant", &far, t, tints: tints) }
        }
    }
}
