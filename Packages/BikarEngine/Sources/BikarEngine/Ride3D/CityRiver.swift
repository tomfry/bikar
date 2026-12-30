import Foundation
import simd
import BikarCore
import BikarModelKit

// MARK: - The river

/// A real city's river: walls along both banks with a paved walk on top, lamps with strings of lights between them,
/// and the boats the map's landmark book moors on the water. Its colours are the map's building kit's (`river.*`).
extension Landmarks {
    /// The river walls and the boats, handed out in pieces of river so they cull.
    static func embankments(_ w: WorldModel, _ site: Site, _ river: River, _ add: (Kit, SIMD2<Float>) -> Void) {
        guard let wl = w.waterLevel else { return }
        let hw = RouteMap.halfWidth
        let pts = river.pts
        let n = pts.count
        guard n >= 2 else { return }
        let look = site.look
        let stone = look.c("river.wall"), capCol = look.c("river.coping"), pave = look.c("river.walk"), post = look.c("river.post")
        let lampCol = look.c("river.halo", look.n("river.halo.glow", 1))
        var kit = Kit()
        var pieceStart = pts[0]
        func tangent(_ i: Int) -> SIMD2<Float> { simd_normalize(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]) }
        // Wall stations along each bank: a point on the water's edge and the landward normal. With real bank
        // data the stations walk the river polygon; otherwise they sit either side of the centreline. Every
        // 20 m along the river, every 2 m where a road crosses so the walls meet the abutments.
        typealias Station = (p: SIMD2<Float>, nrm: SIMD2<Float>, piece: Int)
        var tracks: [[Station]] = []
        if let polys = w.city?.river, !polys.isEmpty {
            for poly in polys {
                let outwardSign: Float = poly.area > 0 ? 1 : -1
                let bank = smoothBank(poly.pts, every: 2)
                guard bank.count > 8 else { continue }
                var track: [Station] = []
                var piece = 0
                var run: Float = 0, since: Float = .greatestFiniteMagnitude
                for i in bank.indices {
                    let p = bank[i], ab = bank[(i + 1) % bank.count] - bank[(i + bank.count - 1) % bank.count]
                    let l = simd_length(ab)
                    guard l > 0.01 else { continue }
                    let nrm = SIMD2(ab.y, -ab.x) / l * outwardSign
                    let near = w.index.nearest(p, within: RouteMap.halfWidth + 40) != nil || (w.city?.nearBridge(p, within: 40) ?? false)
                    guard near || since >= 10 else { since += 2; continue }
                    track.append((p, nrm, piece))
                    run += min(since, 12)
                    since = 2
                    if run > 300 { run = 0; piece += 1 }
                }
                if let first = track.first { track.append((first.p, first.nrm, piece)) }
                tracks.append(track)
            }
        } else {
            var stations: [(p: SIMD2<Float>, t: SIMD2<Float>, piece: Int)] = []
            for i in 0..<(n - 1) {
                let a = pts[i], b = pts[i + 1]
                let near = w.index.nearest((a + b) / 2, within: river.half + 40) != nil
                let m = near ? max(Int(simd_distance(a, b) / 2), 1) : 1
                let t = simd_normalize(b - a)
                for j in 0..<m { stations.append((a + (b - a) * (Float(j) / Float(m)), t, i / 40)) }
            }
            stations.append((pts[n - 1], tangent(n - 1), (n - 1) / 40))
            for side: Float in [-1, 1] {
                tracks.append(stations.map { st in
                    let nrm = SIMD2(-st.t.y, st.t.x) * side
                    return (st.p + nrm * river.half, nrm, st.piece)
                })
            }
        }
        for stations in tracks {
            var prev: (wall: SIMD3<Float>, inner: SIMD3<Float>, land: SIMD3<Float>, top: Float)?
            var lastLamp: SIMD3<Float>?
            var run: Float = 0
            pieceStart = stations.first?.p ?? pieceStart
            // The walk's level: the ground behind the wall, its dips filled and its bumps evened out along the bank.
            let ground = stations.map { w.ground(($0.p + $0.nrm * 4).x, ($0.p + $0.nrm * 4).y).h }
            func along(_ h: [Float], _ of: (ArraySlice<Float>) -> Float) -> [Float] {
                h.indices.map { of(h[max($0 - 3, 0)...min($0 + 3, h.count - 1)]) }
            }
            let level = along(along(ground) { $0.max() ?? 0 }) { $0.reduce(0, +) / Float($0.count) }
            for (k, st) in stations.enumerated() {
                let nrm = st.nrm
                let wall2 = st.p - nrm * 3
                let land2 = st.p + nrm * 4
                let top = level[k] + 0.06
                // The walls stop at the bridges: the ridden road's, and the abutments of the ones you don't ride.
                let skip = w.index.nearest(wall2, within: hw + 4.7) != nil || w.index.nearest(land2, within: hw + 4.7) != nil
                    || (w.city.map { underBridge($0, look, wall2) || underBridge($0, look, land2) } ?? false)
                let wall = SIMD3(wall2.x, top, wall2.y)
                let inner = wall + SIMD3(nrm.x, 0, nrm.y) * 0.8
                let land = SIMD3(land2.x, top, land2.y)
                if let p = prev, !skip {
                    let up = SIMD3<Float>(0, 1.05, 0)
                    kit.props.panel(SIMD3(p.wall.x, wl - 6, p.wall.z), SIMD3(wall.x, wl - 6, wall.z), p.wall + up, wall + up, stone)
                    kit.props.panel(p.wall + up, wall + up, p.inner + up, inner + up, capCol)
                    kit.props.panel(p.inner + up, inner + up, p.inner, inner, stone * 1.08)
                    kit.props.panel(p.inner, inner, p.land, land, pave)
                    run += simd_distance(p.wall, wall)
                    if run > 30 {
                        run = 0
                        let base = (wall + inner) / 2 + up
                        kit.props.beam(base, base + SIMD3(0, 3.9, 0), width: 0.22, post)
                        kit.props.box(base - SIMD3(0, 0.4, 0), SIMD3(0.6, 0.6, 0.6), post)
                        let head = base + SIMD3(0, 4.15, 0)
                        kit.glow.box(head - SIMD3(0, 0.25, 0), SIMD3(0.45, 0.5, 0.45), look.c("river.lamp", look.n("river.lamp.glow", 1)))
                        kit.halo(head, lampCol * 0.45, size: 1.4)
                        if let l = lastLamp, simd_distance(l, head) < 45 {
                            for b in 1..<7 {
                                let f = Float(b) / 7
                                let q = l + (head - l) * f - SIMD3(0, sin(f * .pi) * 0.9 + 0.35, 0)
                                kit.halo(q, look.c("river.string", look.n("river.string.glow", 1)), size: 0.45)
                            }
                        }
                        lastLamp = head
                    }
                } else if skip {
                    lastLamp = nil
                }
                prev = skip ? nil : (wall, inner, land, top)
                if k == stations.count - 1 || stations[k + 1].piece != st.piece {
                    add(kit, (pieceStart + st.p) / 2)
                    kit = Kit()
                    pieceStart = st.p
                }
            }
        }
        // Boats: river buses, tour boats and barges, clear of the bridges and the cruiser.
        var rng = SeededRNG(seed: 777)
        var cum: [Float] = [0]
        for i in 1..<n { cum.append(cum[i - 1] + simd_distance(pts[i], pts[i - 1])) }
        let total = cum[n - 1]
        var boats = Kit()
        let fleet: [Kit] = LandmarkModels.boats(w.design.dataFile)
        var d: Float = 150
        var kind = 0
        while d < total - 150 {
            var i = 1
            while i < n - 1 && cum[i] < d { i += 1 }
            let p2 = pts[i - 1] + (pts[i] - pts[i - 1]) * ((d - cum[i - 1]) / max(cum[i] - cum[i - 1], 0.01))
            let t = tangent(i)
            let lateral = Float.random(in: -0.55...0.55, using: &rng) * river.half
            let q = p2 + SIMD2(-t.y, t.x) * lateral
            let nearBridge = w.index.nearest(q, within: 120) != nil
            let nearShip = site.placed.contains { site.book.landmarks[$0.kind]?.place == .ship && simd_distance($0.at, q) < 140 }
            if !nearBridge && !nearShip {
                let at = SIMD3(q.x, wl, q.y), yaw = yawFacing(Float.random(in: 0...1, using: &rng) < 0.5 ? t : -t)
                // The river's boats in turn, from the map's landmark book.
                if !fleet.isEmpty { boats.append(fleet[kind % fleet.count], .place(at, yaw: yaw)) }
                kind += 1
            }
            d += Float.random(in: 380...620, using: &rng)
        }
        add(boats, pts[n / 2])
    }

    /// A bank's outline as a wall follows it: a point every `step` metres, its small steps (a city's data traces its
    /// river from a grid, so its banks come as stairs) averaged away over a few metres either side.
    static func smoothBank(_ pts: [SIMD2<Float>], every step: Float) -> [SIMD2<Float>] {
        guard pts.count >= 3 else { return pts }
        var out: [SIMD2<Float>] = []
        var carry: Float = 0
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count], l = simd_distance(a, b)
            guard l > 0.001 else { continue }
            var s = carry
            while s < l { out.append(a + (b - a) * (s / l)); s += step }
            carry = s - l
        }
        let n = out.count
        guard n > 8 else { return out }
        for _ in 0..<3 {
            let was = out
            for i in 0..<n { out[i] = (was[(i + n - 2) % n] + was[(i + n - 1) % n] + was[i] + was[(i + 1) % n] + was[(i + 2) % n]) / 5 }
        }
        return out
    }

    /// Whether a river wall at `p` would stand in an unridden bridge's abutment (it gives way to it there): within the
    /// bridge's half width (the kit's `bridges`, by name) and a little more of its line.
    static func underBridge(_ city: CityWorld, _ look: CityLook, _ p: SIMD2<Float>) -> Bool {
        for br in city.bridges where !br.ridden && br.line.count >= 2 {
            let half = (look.bridges.first { br.name.contains($0.name) }?.half ?? look.n("bridge.half", 6.4)) + 1.4
            for i in 0..<(br.line.count - 1) {
                let a = br.line[i], ab = br.line[i + 1] - a
                let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                if simd_distance_squared(p, a + ab * t) < half * half { return true }
            }
        }
        return false
    }
}
