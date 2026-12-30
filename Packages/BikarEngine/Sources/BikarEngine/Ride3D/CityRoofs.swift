import Foundation
import simd
import BikarCore
import BikarModelKit

/// Roofs over a city's wide buildings. A single hip suits a house or a terrace; over a supermarket or a hall it made a
/// pyramid three times the height of its walls. So a hip is only for a footprint no wider than the kit says (`hip.max`,
/// half its width) and climbs no higher than `hip.rise`; a wider one is flat behind its parapet, and a low, wide shed has
/// a row of ridges on it, as sheds and markets do.
extension Landmarks.CityBuild {
    typealias Box = (centre: SIMD2<Float>, half: SIMD2<Float>, yaw: Float, axis: SIMD2<Float>)

    /// Whether one hipped roof goes over a footprint this wide.
    static func hips(_ box: Box, _ look: CityLook) -> Bool { min(box.half.x, box.half.y) <= look.n("hip.max", 9) }

    /// How high it climbs.
    static func hipRise(_ box: Box, _ look: CityLook) -> Float { min(min(box.half.x, box.half.y) * 0.6 + 0.6, look.n("hip.rise", 5.5)) }

    /// A low, wide building's roof: ridges side by side along it, each bay about `ridge.bay` metres and climbing up to
    /// `ridge.rise`, standing on its flat roof at `y` just inside the parapet, their ends in the walls' colour. The same
    /// near and far. None where a single hip goes, or where the footprint leaves a corner of its box empty.
    static func ridges(_ kit: inout Landmarks.Kit, _ ring: [SIMD2<Float>], _ box: Box, y: Float, slate: SIMD3<Float>, wall: SIMD3<Float>, _ look: CityLook) {
        guard !hips(box, look) else { return }
        let across = SIMD2(-box.axis.y, box.axis.x)
        let hu = box.half.x - 0.4, hv = box.half.y - 0.4
        let poly = GroundPolygon(ring)
        for (u, v) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
            guard poly.contains(box.centre + box.axis * (u * hu) + across * (v * hv)) else { return }
        }
        let bays = max((2 * hv / look.n("ridge.bay", 12)).rounded(), 1), width = 2 * hv / bays
        let rise = min(width * 0.25, look.n("ridge.rise", 3))
        func p(_ u: Float, _ v: Float, _ h: Float) -> SIMD3<Float> {
            let q = box.centre + box.axis * u + across * v
            return SIMD3(q.x, y + h, q.y)
        }
        func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ colour: SIMD3<Float>) {
            let i = [a, b, c, d].map { kit.props.vertex($0, colour) }
            kit.props.quad(i[0], i[1], i[2], i[3])
        }
        for k in 0..<Int(bays) {
            let v0 = -hv + width * Float(k), v1 = v0 + width, m = (v0 + v1) / 2
            face(p(-hu, v0, 0), p(hu, v0, 0), p(-hu, m, rise), p(hu, m, rise), slate)
            face(p(-hu, v1, 0), p(hu, v1, 0), p(-hu, m, rise), p(hu, m, rise), slate * 0.86)
            for u in [-hu, hu] {
                let i = [p(u, v0, 0), p(u, v1, 0), p(u, m, rise)].map { kit.props.vertex($0, wall * 0.9) }
                kit.props.tri(i[0], i[1], i[2])
            }
        }
    }
}
