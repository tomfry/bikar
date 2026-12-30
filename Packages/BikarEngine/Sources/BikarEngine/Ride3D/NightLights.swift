import Foundation
import simd
import BikarCore
import BikarModelKit

/// The towns' coloured light at night: strings of lights across a village's street, and the light its shops' and the
/// town's neon signs throw on the wall round them and the pavement under them. Which lights and what colours is the map's
/// data (villages.json's `lights` and `neon`; city-kit.json's `town.sign.glow`). It's all light (`light` and `halo`
/// faces and the strings' own models), so it's only there at night, and none of it throws the roadside's dice.
extension RouteDressing {
    /// A string of lights (`ref`) across the road at `s`, on a pole either side as the bunting is; none where a pole would
    /// stand in anything already there or in the race's furniture (the next place along is tried), or within `apart` metres of the last.
    static func streetLights(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame, _ ref: String, apart: Float = 24) {
        let hw = RouteMap.halfWidth, zones = RaceZones.of(w)
        let poles = [Float(-1), 1].map { side -> Footprint in
            let p = off(f, side, hw + 1.5)
            return .round(.street, "lights", SIMD3(p.x, min(groundY(w, p), f.p.y) - 0.3, p.z), radius: 0.06, height: 6.1)
        }
        guard !ch.solids.contains(where: { $0.kind == "lights" && simd_distance($0.centre, poles[0].centre) < apart }), roomFor(poles, in: ch, w, zones),
              [Float(-1), 1].allSatisfy({ !zones.blocks(road: road.id, s0: s - 0.3, s1: s + 0.3, side: $0, inner: hw + 1.3) }),
              furnish(&ch, ref, .place(f.p, yaw: yawFacing(-f.d))) else { return }
        for p in poles { ch.note(p) }
    }

    /// The light of a shop's sign at night, in one of `colours` by where it stands: over the sign and the wall round it,
    /// and on the pavement under it. `house` is where its model stands, its front to its north.
    static func shopNeon(_ ch: inout Chunk, _ colours: [UInt32], _ sign: VillageBook.Shop, on house: simd_float4x4) {
        guard !colours.isEmpty else { return }
        let o = house.columns.3
        let colour = Atmosphere.lin(colours[Int(Noise.hash(Int32(o.x * 4), Int32(o.z * 4), 0x4E30) % UInt32(colours.count))])
        func at(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { let q = house * SIMD4(x, y, z, 1); return SIMD3(q.x, q.y, q.z) }
        let x = Float(sign.sign.x), y = Float(sign.sign.y), z = Float(sign.sign.z), half = Float(sign.size.x) / 2
        signLight(&ch, wall: (at(x + half, y, z - 0.1), at(x - half, y, z - 0.1)), foot: at(x, 0.1, z - 1.6), colour, 1)
    }

    /// A lit sign's light, `strength` times: a wash over the wall from one end of the sign to the other and as far again
    /// above and below, and a pool under it at `foot`: laid on the ground there, or on a pavement (`paved`) that stands above it.
    static func signLight(_ ch: inout Chunk, wall: (a: SIMD3<Float>, b: SIMD3<Float>), foot: SIMD3<Float>, _ colour: SIMD3<Float>, _ strength: Float, paved: Bool = false) {
        let along = (wall.b - wall.a) * 0.2, up = SIMD3<Float>(0, max(simd_distance(wall.a, wall.b) * 0.28, 0.9), 0)
        let tint = colour * strength
        ch.smears.append(NightSmear(at: (wall.a + wall.b) / 2, colour: colour * 1.7, half: simd_distance(wall.a, wall.b) * 0.3, pull: 0.7))
        let a = ch.pools.vertex(wall.a - along - up, tint * 0.75, uv: SIMD2(0, 1))
        let b = ch.pools.vertex(wall.b + along - up, tint * 0.75, uv: SIMD2(1, 1))
        let d = ch.pools.vertex(wall.a - along + up, tint * 0.75, uv: SIMD2(0, 0))
        let e = ch.pools.vertex(wall.b + along + up, tint * 0.75, uv: SIMD2(1, 0))
        ch.pools.quad(a, b, d, e)
        guard paved else { return pool(&ch, foot, radius: 3.6, color: tint * 0.35) }
        // Over the pavement as it's drawn. (Round its middle, so it isn't taken for a pool to lay on the ground: `LightPools`.)
        let r: Float = 2, mid = ch.pools.vertex(foot + SIMD3(0, 0.03, 0), tint * 0.45, uv: SIMD2(0.5, 0.5))
        let rim = [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)].map {
            ch.pools.vertex(foot + SIMD3($0.x * r, 0.03, $0.y * r), tint * 0.45, uv: ($0 + 1) / 2)
        }
        for k in 0..<4 { ch.pools.tri(mid, rim[(k + 1) % 4], rim[k]) }
    }

    /// A real city's shops beside `road` from `a` to `b`: one in two lights the road, in its fascia's colour.
    static func shopSmears(_ ch: inout Chunk, _ road: Road, _ a: Double, _ b: Double) {
        guard road.id < 1000, let site = road.site, let shops = site.city?.detail?.shops else { return }
        let middle = road.line.position((a + b) / 2), reach = Float(b - a) / 2 + 30
        for shop in shops where simd_distance(shop.at, middle) < reach {
            let h = Landmarks.StreetDetail.hash(shop.at)
            guard h % 2 == 0 else { continue }
            let fill = Atmosphere.lin(Landmarks.StreetDetail.tile(shop.name, kind: shop.kind, hash: h, look: site.look).fill, 1), top = fill.max()
            guard top > 0.02, let s = road.nearest(shop.at, from: a, to: b, within: 16) else { continue }
            let at = shop.at + shop.out * 0.4
            ch.smears.append(NightSmear(at: SIMD3(at.x, road.frame(s).p.y + 2.9, at.y), colour: fill / top * 1.5, half: shop.width * 0.2, pull: 1.2))
        }
    }
}

extension RouteDressing.Road {
    /// How far along it, between `a` and `b`, a point beside it is (by the metre), if it's `reach` metres off or nearer.
    func nearest(_ p: SIMD2<Float>, from a: Double, to b: Double, within reach: Float) -> Double? {
        func far(_ s: Double) -> Float { simd_distance(line.position(s), p) }
        guard b > a, let coarse = stride(from: a, to: b, by: 8).min(by: { far($0) < far($1) }),
              let s = stride(from: max(coarse - 8, a), to: min(coarse + 8, b), by: 1).min(by: { far($0) < far($1) }), far(s) <= reach else { return nil }
        // Off the end of the stretch: the next one's.
        return (s <= a && a > 0) || s >= b - 1 && far(min(b, line.length)) < far(s) ? nil : s
    }
}
