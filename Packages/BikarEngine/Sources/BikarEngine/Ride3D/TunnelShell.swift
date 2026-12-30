import Foundation
import simd
import BikarCore
import BikarModelKit

/// The outside of a warp tunnel (`warpTunnel`, whose panels are its dark inside): a panelled skin round the tube with a
/// collar every so often, closed to the inside in a ring at each mouth; and, where it runs along the ground, a bank of the
/// ground's own earth against each side, so it lies in the land rather than on it. Over the sea there's no bank. Its
/// colours and measures are the base's (verges.json's `tunnels`).
extension RouteDressing {
    /// Its measures: the tube's middle over the road, as `warpTunnel` has it; the skin round it; and how far from the
    /// road's middle its sides come straight down, outside the road's own edges.
    enum TunnelShell {
        static let centre: Float = 3.2
        static let radius: Float = 6
        static let side: Float = 5.67
        /// The inside's radius at a mouth's ring, a little within its panels.
        static let mouth: Float = 5.45
        /// How far down its sides go, under the ground beside the road.
        static let foot: Float = -1
        /// How long a piece is, as the inside's are.
        static let length = 4.0
        private static let faces = 8

        /// Its section, `proud` metres out: across the road (to its right) and up from it, from the left side's foot over the
        /// crown to the right's.
        static func section(_ proud: Float = 0) -> [SIMD2<Float>] {
            let r = radius + proud, from = acos(side / radius)
            let arc = (0...faces).map { k -> SIMD2<Float> in
                let a = Float.pi + from - (Float.pi + 2 * from) * Float(k) / Float(faces)
                return SIMD2(cos(a) * r, centre + sin(a) * r)
            }
            return [SIMD2(arc[0].x, foot)] + arc + [SIMD2(arc[faces].x, foot)]
        }

        /// How far across from the road's middle the skin is, `up` metres over the road (below its widest).
        static func across(_ up: Float) -> Float {
            let d = centre - up
            return max(side, max(radius * radius - d * d, 0).squareRoot())
        }
    }

    /// How high the bank beside a warp tunnel lies on the tube at `s`, on `side` (1 the road's right): as the book has it on
    /// level ground, and down to nothing where the ground falls away (the sea, a slope) or another road comes near.
    static func tunnelBank(_ w: WorldModel, _ road: Road, _ s: Double, side: Float) -> Float {
        guard let look = VergeLook.book?.tunnels else { return 0 }
        let f = road.frame(s), p = SIMD2(f.p.x, f.p.z), q = p + f.r * (side * (RouteMap.halfWidth + 5))
        let ground = w.ground(q.x, q.y).h
        var high = look.bank * (1 - sstep(2, 5, f.p.y - ground))
        if let sea = w.waterLevel { high *= sstep(0, 1, ground - sea) }
        guard high > 0.05 else { return 0 }
        if let near = w.index.otherRoad(p, within: 22, line: road.id, s: Float(s)) { high *= sstep(16, 22, near) }
        return high > 0.05 ? high : 0
    }

    /// One piece of it, from `s` (every 4 m, where `warpTunnel` lays the inside).
    static func tubeShell(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: RoadFrame) {
        guard Int(s) % Int(TunnelShell.length) == 0, let look = VergeLook.book?.tunnels else { return }
        let s1 = min(s + TunnelShell.length, road.line.length), g = road.frame(s1)
        func at(_ fr: RoadFrame, _ q: SIMD2<Float>) -> SIMD3<Float> { fr.p + SIMD3(fr.r.x, 0, fr.r.y) * q.x + SIMD3(0, q.y, 0) }
        func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ colour: SIMD3<Float>) {
            let v = [a, b, c, d].map { ch.props.vertex($0, colour) }
            ch.props.quad(v[0], v[1], v[2], v[3])
        }
        // Lightest along the crown, darkest at its sides' feet, and every other length a shade apart, as panels are.
        let panel = look.panelColour("\(w.dominant(w.biomeWeights(line: road.id, s: s)))") * (Int(s / TunnelShell.length) % 2 == 0 ? 1 : 0.95)
        let skin = TunnelShell.section()
        func shade(_ k: Int) -> Float {
            let up = (skin[k].y + skin[k + 1].y) / 2 / (TunnelShell.centre + TunnelShell.radius)
            return look.low + (1 - look.low) * min(max(up, 0), 1)
        }
        for k in 0..<(skin.count - 1) { face(at(f, skin[k]), at(g, skin[k]), at(f, skin[k + 1]), at(g, skin[k + 1]), panel * shade(k)) }
        // A collar, its two faces sloping up to a ridge round the tube.
        if Int(s) % look.every == 0 {
            let ridge = TunnelShell.section(look.proud), half = Double(look.width) / 2
            let m = road.frame(min(s + half, road.line.length)), e = road.frame(min(s + 2 * half, road.line.length))
            for k in 0..<(skin.count - 1) {
                let colour = panel * shade(k) * look.collar
                face(at(f, skin[k]), at(m, ridge[k]), at(f, skin[k + 1]), at(m, ridge[k + 1]), colour)
                face(at(m, ridge[k]), at(e, skin[k]), at(m, ridge[k + 1]), at(e, skin[k + 1]), colour)
            }
        }
        // A mouth's ring, from the inside's edge to the skin.
        let opens = tube(w, road, s - TunnelShell.length) == nil, closes = tube(w, road, s + TunnelShell.length) == nil
        let inside = skin.map { q -> SIMD2<Float> in
            let up = max(q.y, -0.3) - TunnelShell.centre, r = TunnelShell.mouth
            return q.y < 0 ? SIMD2((r * r - up * up).squareRoot() * (q.x < 0 ? -1 : 1), q.y)
                : SIMD2(0, TunnelShell.centre) + simd_normalize(q - SIMD2(0, TunnelShell.centre)) * r
        }
        for (end, fr) in [(opens, f), (closes, g)] where end {
            for k in 0..<(skin.count - 1) { face(at(fr, inside[k]), at(fr, inside[k + 1]), at(fr, skin[k]), at(fr, skin[k + 1]), panel * look.collar) }
        }
        // The banks.
        for side: Float in [-1, 1] {
            let h0 = tunnelBank(w, road, s, side: side), h1 = tunnelBank(w, road, s1, side: side)
            guard h0 > 0 || h1 > 0 else { continue }
            let a = bank(w, f, high: h0, side: side, out: look.out), b = bank(w, g, high: h1, side: side, out: look.out)
            for k in 0..<(a.count - 1) {
                let v = [a[k], b[k], a[k + 1], b[k + 1]].map { ch.props.vertex($0.p, $0.colour) }
                ch.props.quad(v[0], v[1], v[2], v[3])
            }
            // Its end at a mouth, down to the ground in front of the tube's side.
            for (end, fr, row) in [(opens, f, a), (closes, g, b)] where end {
                let low = ch.props.vertex(at(fr, SIMD2(side * TunnelShell.side, -0.4)), row[0].colour * 0.85)
                let v = row.map { ch.props.vertex($0.p, $0.colour * 0.85) }
                for k in 0..<(v.count - 1) { ch.props.tri(low, v[k], v[k + 1]) }
            }
        }
    }

    /// A bank's section at one frame: from the tube's side down to the ground, bellied a little, each corner with the
    /// colour of the ground at its foot.
    private static func bank(_ w: WorldModel, _ fr: RoadFrame, high: Float, side: Float, out: Float) -> [(p: SIMD3<Float>, colour: SIMD3<Float>)] {
        func point(_ o: Float) -> SIMD2<Float> { SIMD2(fr.p.x, fr.p.z) + fr.r * (side * o) }
        let foot = point(out), ground = w.ground(foot.x, foot.y), y0 = ground.h - 0.12, y1 = max(fr.p.y + high, y0)
        let colour = w.groundLook(ground, x: foot.x, z: foot.y, slope: 0.12).colour
        let inner = TunnelShell.across(high) - 0.1
        let rows: [(t: Float, up: Float)] = [(0, 1), (0.45, 0.62), (1, 0)]
        return rows.map { row -> (p: SIMD3<Float>, colour: SIMD3<Float>) in
            let q = point(inner + (out - inner) * row.t)
            let mottle = 0.93 + 0.14 * (Noise.gradient(q.x / 3, q.y / 3, 967) * 0.5 + 0.5)
            return (p: SIMD3(q.x, y0 + (y1 - y0) * row.up, q.y), colour: colour * mottle)
        }
    }
}
