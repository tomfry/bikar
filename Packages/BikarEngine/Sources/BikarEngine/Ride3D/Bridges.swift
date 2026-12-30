import Foundation
import simd
import BikarCore
import BikarModelKit

/// A bridge deck's frame, and a terrain's own bridges (the world's `bridgeFrame`): stone viaducts where its network
/// roads cross the sea, and the overpasses where a road crosses itself, built along the road a step at a time. A real
/// city's bridges are files, baked where they stand (BikarTests/BridgeBake.swift, with the builders in
/// BikarTests/BridgeTool.swift) and placed by its landmark book.

extension Landmarks {
    /// A bridge deck `s` metres along it: the middle of the roadway at road level, the right across it, the way along.
    struct DeckFrame {
        var p: SIMD3<Float>
        var r: SIMD3<Float>
        var d: SIMD2<Float>
        func at(_ o: Float, _ y: Float) -> SIMD3<Float> { SIMD3(p.x + r.x * o, y, p.z + r.z * o) }
        var along: SIMD3<Float> { SIMD3(d.x, 0, d.y) }
        var yaw: Float { yawFacing(d) }
        static func mix(_ a: DeckFrame, _ b: DeckFrame, _ u: Float) -> DeckFrame {
            DeckFrame(p: a.p + (b.p - a.p) * u, r: a.r + (b.r - a.r) * u, d: a.d + (b.d - a.d) * u)
        }
    }
}

// MARK: - The island's bridges

extension RouteDressing {
    fileprivate static func vc(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// The bridge road `road` runs on at `s` (or comes ashore from, within a few metres of its end), or nil: the road
    /// follows the bridge's line, not just passes its end. A road that leaves a junction at a bridge's foot at a shallow
    /// angle is beside the bridge's line and points much the same way there, but a little further on it has left it.
    /// Only where it needs a deck: a bridge road's stretch over level ground (`WorldModel.deckInside`) is a road like any other,
    /// and its deck's end there is an end as the bridge's own are.
    static func span(_ w: WorldModel, _ road: Road, _ s: Double) -> (dir: SIMD2<Float>, toEnd: Float, name: String)? {
        guard var bf = bridgeLine(w, road, s), let inside = w.deckInside(road.line.position(s)) else { return nil }
        bf.toEnd = min(bf.toEnd, inside)
        return bf
    }

    /// The bridge road `road` runs along the line of at `s`, whether or not it has a deck there.
    static func bridgeLine(_ w: WorldModel, _ road: Road, _ s: Double) -> (dir: SIMD2<Float>, toEnd: Float, name: String)? {
        guard s >= 0, s <= road.line.length else { return nil }
        let d = road.line.direction(s)
        guard let bf = w.bridgeFrame(road.line.position(s)), abs(simd_dot(bf.dir, d)) > 0.8 else { return nil }
        func follows(_ x: Double) -> Bool {
            guard x >= 0, x <= road.line.length, let f = w.spanFrame(road.line.position(x)) else { return false }
            return f.off < 3.5 && abs(simd_dot(f.dir, road.line.direction(x))) > 0.8
        }
        return follows(s + 16) || follows(s - 16) || (follows(s - 8) && follows(s + 8)) ? bf : nil
    }

    /// One 2 m step of a bridge between islands: a stone viaduct of segmental arches every 30 m on piers with cutwaters
    /// down to the sea bed (or the ground, where the bridge comes ashore, so its ends are solid abutments), a cornice,
    /// a footway each side, a parapet with a coping, refuges over the piers, and lamps every 48 m.
    static func viaductStep(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double,
                            _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>), toEnd: Float, name: String) {
        let hw = RouteMap.halfWidth
        let stone = vc(0xC8B697), ring = vc(0xA8916F), cap = vc(0xE0D4BC), soffit = vc(0x6E6456), pave = vc(0xA9A296), kerb = vc(0xCFC8BA)
        let outer = hw + 1.7, walk = hw + 1.25
        let g = road.frame(min(s + 2, road.line.length))
        let fr0 = Landmarks.DeckFrame(p: f.p, r: SIMD3(f.r.x, 0, f.r.y), d: f.d)
        let fr1 = Landmarks.DeckFrame(p: g.p, r: SIMD3(g.r.x, 0, g.r.y), d: g.d)
        let span: Float = 30, pierHalf: Float = 2
        let sea = w.waterLevel ?? 0
        let first = ch.props.vertexCount
        // The intrados at `s` (nil over a pier): a segmental arch whose crown is just under the deck.
        func intrados(_ s: Double, deck: Float) -> Float? {
            var ph = Float(s.truncatingRemainder(dividingBy: Double(span)))
            if ph < 0 { ph += span }
            guard ph >= pierHalf - 0.01, ph <= span - pierHalf + 0.01 else { return nil }
            let c = span / 2 - pierHalf, x = ph - span / 2
            let crown = deck - 1.9
            let spring = max(crown - 7.5, sea + 1.6)
            let rise = crown - spring
            guard rise > 1.2 else { return nil }
            let big = (c * c + rise * rise) / (2 * rise)
            return spring + sqrt(max(big * big - x * x, 0)) - (big - rise)
        }
        func q(_ f: Landmarks.DeckFrame, _ o: Float, _ dy: Float) -> SIMD3<Float> { f.at(o, f.p.y + dy) }
        let bed = min(w.ground(f.p.x, f.p.z).h, sea - 2) - 3
        let i0 = intrados(s, deck: f.p.y), i1 = intrados(s + 2, deck: g.p.y)
        // Where the bridge leaves a junction, its footway and parapet stop at the mouth: they never cross another road.
        // (Another road that runs on the bridge itself, a fork's branch or the lap coming back, is no mouth.)
        func mouth(_ sd: Float, at x: Double) -> Bool {
            guard x >= 0, x <= road.line.length else { return false }
            let c = road.frame(x), side = c.r * sd, middle = SIMD2(c.p.x, c.p.z)
            guard let hit = w.index.otherRoadHit(middle + side * outer, within: hw + 2, line: road.id, s: Float(x)),
                  let other = hit.line == road.id ? road : Self.road(w, line: hit.line) else { return false }
            // (Nor is a road that passes under it; and one that ends in the middle of this one is on the side it comes from.)
            let q = other.frame(Double(hit.s)).p
            guard abs(q.y - c.p.y) < 3, simd_dot(SIMD2(q.x, q.z) - middle, side) > 1 else { return false }
            return Self.span(w, other, Double(hit.s)) == nil
        }
        // Between a mouth and the bridge's end just past it a few metres of wall would stand alone: none there either.
        func alone(_ sd: Float) -> Bool {
            guard toEnd < 10 else { return false }
            return [-8.0, -6, -4, -2, 2, 4, 6, 8].contains { mouth(sd, at: s + $0) }
        }
        for sd: Float in [-1, 1] {
            if mouth(sd, at: s) || alone(sd) {
                // Only the wall under the deck's edge, down to the ground.
                let o = sd * hw, e0 = fr0.at(o, 0), e1 = fr1.at(o, 0)
                let low0 = min(w.ground(e0.x, e0.z).h, f.p.y) - 0.4, low1 = min(w.ground(e1.x, e1.z).h, g.p.y) - 0.4
                let v = [fr0.at(o, low0), fr1.at(o, low1), q(fr0, o, -0.04), q(fr1, o, -0.04)].map { ch.props.vertex($0, stone) }
                ch.props.quad(v[0], v[1], v[2], v[3])
                continue
            }
            // Footway and parapet.
            ch.props.panel(q(fr0, sd * (hw + 0.05), 0.02), q(fr1, sd * (hw + 0.05), 0.02), q(fr0, sd * (hw + 0.05), 0.16), q(fr1, sd * (hw + 0.05), 0.16), kerb)
            ch.props.panel(q(fr0, sd * (hw + 0.05), 0.16), q(fr1, sd * (hw + 0.05), 0.16), q(fr0, sd * walk, 0.16), q(fr1, sd * walk, 0.16), pave)
            ch.props.panel(q(fr0, sd * walk, 0.16), q(fr1, sd * walk, 0.16), q(fr0, sd * walk, 1.05), q(fr1, sd * walk, 1.05), stone * 0.92)
            ch.props.panel(q(fr0, sd * (walk - 0.06), 1.05), q(fr1, sd * (walk - 0.06), 1.05), q(fr0, sd * (outer + 0.1), 1.12), q(fr1, sd * (outer + 0.1), 1.12), cap)
            // The face: down to the arch, or the pier's foot, or the ground where the bridge comes ashore.
            let o = sd * outer
            let gl0 = w.ground(fr0.at(o, 0).x, fr0.at(o, 0).z).h, gl1 = w.ground(fr1.at(o, 0).x, fr1.at(o, 0).z).h
            let b0 = max(i0 ?? bed, gl0 - 0.4), b1 = max(i1 ?? bed, gl1 - 0.4)
            if b0 < f.p.y - 0.3 || b1 < g.p.y - 0.3 {
                ch.props.panel(fr0.at(o, min(b0, f.p.y - 0.3)), fr1.at(o, min(b1, g.p.y - 0.3)), q(fr0, o, 1.05), q(fr1, o, 1.05), stone)
            } else {
                ch.props.panel(q(fr0, o, -0.3), q(fr1, o, -0.3), q(fr0, o, 1.05), q(fr1, o, 1.05), stone)
            }
            // A cornice under the parapet.
            let oc = sd * (outer + 0.12)
            ch.props.panel(q(fr0, oc, -0.5), q(fr1, oc, -0.5), q(fr0, oc, -0.2), q(fr1, oc, -0.2), cap * 0.95)
            // The arch ring.
            if let a0 = i0, let a1 = i1, a0 > gl0, a1 > gl1 {
                let orr = sd * (outer + 0.05)
                ch.props.panel(fr0.at(orr, a0), fr1.at(orr, a1), fr0.at(orr, a0 + 0.8), fr1.at(orr, a1 + 0.8), ring)
            }
        }
        // Where the deck begins or ends, its parapets and footways are closed across their ends.
        if toEnd < 4 {
            for (end, fr) in [(Self.span(w, road, s - 2) == nil, fr0), (Self.span(w, road, s + 2) == nil, fr1)] where end {
                for sd: Float in [-1, 1] where !mouth(sd, at: s) && !alone(sd) {
                    for (from, to, top) in [(hw + 0.05, walk, 0.16 as Float), (walk, outer, 1.08)] {
                        let v = [q(fr, sd * from, -0.5), q(fr, sd * to, -0.5), q(fr, sd * from, top), q(fr, sd * to, top)].map { ch.props.vertex($0, stone) }
                        ch.props.quad(v[0], v[1], v[2], v[3])
                    }
                }
            }
        }
        // The soffit under the arch.
        if let a0 = i0, let a1 = i1 {
            ch.props.panel(fr0.at(-outer, a0), fr0.at(outer, a0), fr1.at(-outer, a1), fr1.at(outer, a1), soffit)
        }
        // A pier: its body between the arches, cutwaters both sides and a refuge carried up to the parapet.
        let ph = Int(s.rounded()) % Int(span)
        if ph == 0 {
            let spring = max(f.p.y - 1.9 - 7.5, sea + 1.6)
            let groundHere = w.ground(f.p.x, f.p.z).h
            let foot = min(bed, groundHere - 0.5)
            if spring > groundHere + 0.5 {
                ch.props.box(SIMD3(f.p.x, foot, f.p.z), SIMD3(2 * outer - 0.2, spring - foot, 2 * pierHalf), yaw: yawFacing(f.d), stone * 0.94)
                let twist = atan2(f.r.y, f.r.x)
                for sd: Float in [-1, 1] {
                    let tip = fr0.at(sd * outer, foot)
                    let cutTop = spring + 0.4
                    ch.props.prism(tip, r0: pierHalf, r1: pierHalf, height: cutTop - foot, sides: 4, stone * 0.9, twist: twist)
                    ch.props.prism(tip + SIMD3(0, cutTop - foot, 0), r0: pierHalf, r1: 0, height: 1.4, sides: 4, cap * 0.9, twist: twist)
                    // The refuge: a pilaster from the cutwater to the parapet, its coping a step out.
                    let pil = fr0.at(sd * (outer + 0.5), cutTop + 1.2)
                    ch.props.box(pil, SIMD3(1.0, f.p.y + 1.05 - (cutTop + 1.2), 2.6), yaw: yawFacing(f.d), stone)
                    ch.props.box(fr0.at(sd * (outer + 0.5), f.p.y + 1.05), SIMD3(1.25, 0.14, 2.9), yaw: yawFacing(f.d), cap)
                }
            }
        }
        // All of it so far is stone (Stonework).
        Stonework.lay(&ch.props, from: first, Stonework.viaduct)
        // Lamps on the parapet every 48 m.
        if Int(s) % 48 == 24 {
            for sd: Float in [-1, 1] {
                let base = fr0.at(sd * (outer - 0.2), f.p.y + 1.12)
                ch.props.prism(base, r0: 0.14, r1: 0.09, height: 4.2, sides: 6, vc(0x2E3236))
                let head = base + SIMD3(0, 4.4, 0) - fr0.r * sd * 0.5
                ch.props.beam(base + SIMD3(0, 4.1, 0), head + SIMD3(0, 0.15, 0), width: 0.08, vc(0x2E3236))
                ch.glow.box(head - SIMD3(0, 0.3, 0), SIMD3(0.4, 0.5, 0.4), yaw: yawFacing(f.d), vc(0xFFE9B0, 1.8))
                ch.props.prism(head + SIMD3(0, 0.2, 0), r0: 0.34, r1: 0.04, height: 0.36, sides: 4, vc(0x2E3236), twist: -yawFacing(f.d) + .pi / 4)
                halo(&ch, head, color: vc(0xFFC878, 1.8), size: 0.7)
                ch.lamps.append(head)
            }
        }
        // Where the span lands, a marker post with the bridge's name (one at each end: the first step of the end).
        if toEnd < 1.0, (Self.span(w, road, s - 2)?.toEnd ?? 99) >= 1.0 {
            if LaunchFlags.perf, road.id == -1 {
                print(String(format: "[bridges] %@ comes ashore at %.0f m (%.0f %.1f %.0f, heading %.2f %.2f)", name, s, f.p.x, f.p.y, f.p.z, f.d.x, f.d.y))
            }
            let post = f.p + SIMD3(f.r.x, 0, f.r.y) * (outer + 1.4)
            ch.props.beam(post, post + SIMD3(0, 2.4, 0), width: 0.18, vc(0xE8E8EC))
            ch.banners.append(Banner(art: .flat(name.uppercased(), nil, fill: 0xF2EFE6, text: 0x1A3A6A),
                                     position: post + SIMD3(0, 2.9, 0), yaw: yawFacing(f.d), width: 2.6, height: 0.9))
        }
    }

    /// An overpass where the road flies over itself: a concrete girder deck with a cornice and a solid parapet (its
    /// coping lit with the road's neon), footways, round piers with hammerhead caps clear of the road below, and
    /// retaining walls down to the ground where the approaches are low. Built per chunk, so a long deck is split where
    /// the chunks are.
    static func overpass(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, half: Float, chunk: (Double, Double)) {
        let hw = RouteMap.halfWidth
        let concrete = vc(0xA8A49C), dark = vc(0x5E5A55), face = vc(0x9A968F), pave = vc(0x9E9A92), neon = vc(0x22E4FF, 1.4)
        let outer = hw + 1.3, walk = hw + 1.0, depth: Float = 1.5
        let from = max(s - Double(half), chunk.0, 0), to = min(s + Double(half), chunk.1, road.line.length)
        guard to > from else { return }
        if LaunchFlags.perf, road.id == -1, s >= chunk.0, s < chunk.1 {
            let f = road.frame(s)
            print(String(format: "[bridges] overpass at %.0f m (%.0f %.1f %.0f, heading %.2f %.2f)", s, f.p.x, f.p.y, f.p.z, f.d.x, f.d.y))
        }
        func frame(_ t: Double) -> Landmarks.DeckFrame {
            let f = road.frame(t)
            return Landmarks.DeckFrame(p: f.p - SIMD3(0, 0.05, 0), r: SIMD3(f.r.x, 0, f.r.y), d: f.d)
        }
        func q(_ f: Landmarks.DeckFrame, _ o: Float, _ dy: Float) -> SIMD3<Float> { f.at(o, f.p.y + dy) }
        var t = from
        while t < to - 0.01 {
            let t1 = min(t + 3, to)
            let f0 = frame(t), f1 = frame(t1)
            var walled = true
            for sd: Float in [-1, 1] {
                ch.props.panel(q(f0, sd * (hw + 0.05), 0.0), q(f1, sd * (hw + 0.05), 0.0), q(f0, sd * (hw + 0.05), 0.14), q(f1, sd * (hw + 0.05), 0.14), concrete)
                ch.props.panel(q(f0, sd * (hw + 0.05), 0.14), q(f1, sd * (hw + 0.05), 0.14), q(f0, sd * walk, 0.14), q(f1, sd * walk, 0.14), pave)
                ch.props.panel(q(f0, sd * walk, 0.14), q(f1, sd * walk, 0.14), q(f0, sd * walk, 1.0), q(f1, sd * walk, 1.0), concrete * 0.92)
                ch.props.panel(q(f0, sd * (walk - 0.05), 1.0), q(f1, sd * (walk - 0.05), 1.0), q(f0, sd * (outer + 0.08), 1.0), q(f1, sd * (outer + 0.08), 1.0), concrete * 1.08)
                ch.glow.beam(q(f0, sd * (outer - 0.15), 1.04), q(f1, sd * (outer - 0.15), 1.04), width: 0.09, neon)
                // The outer face: the girder, or a retaining wall down to the ground where the approach is low and
                // nothing passes under.
                let o = sd * outer
                let e0 = f0.at(o, 0), e1 = f1.at(o, 0)
                let g0 = w.ground(e0.x, e0.z).h, g1 = w.ground(e1.x, e1.z).h
                let low = f0.p.y - g0 < 6 && f1.p.y - g1 < 6 && clear(w, road, t, e0, 2)
                walled = walled && low
                let b0 = low ? g0 - 0.3 : f0.p.y - depth, b1 = low ? g1 - 0.3 : f1.p.y - depth
                ch.props.panel(f0.at(o, b0), f1.at(o, b1), q(f0, o, 1.0), q(f1, o, 1.0), face)
                let oc = sd * (outer + 0.12)
                ch.props.panel(q(f0, oc, -0.4), q(f1, oc, -0.4), q(f0, oc, 0.05), q(f1, oc, 0.05), concrete * 1.05)
            }
            if !walled {
                ch.props.panel(q(f0, -outer, -depth), q(f0, outer, -depth), q(f1, -outer, -depth), q(f1, outer, -depth), dark)
            }
            t = t1
        }
        // Piers every 28 m wherever the deck is well clear of the ground: one round column under the middle with a
        // hammerhead cap, or a pair either side of the road below.
        var pierAt = (from / 28).rounded(.up) * 28
        while pierAt <= to {
            let f = frame(pierAt)
            let capTop = f.p.y - depth
            let mid = SIMD3(f.p.x, capTop, f.p.z)
            let g = w.ground(mid.x, mid.z).h
            if capTop - g > 3.2 {
                if clear(w, road, pierAt, mid, 1.6) {
                    ch.props.prism(SIMD3(mid.x, g - 0.4, mid.z), r0: 1.0, r1: 0.9, height: capTop - 0.9 - g + 0.4, sides: 10, concrete * 0.95)
                    ch.props.box(SIMD3(mid.x, capTop - 1.0, mid.z), SIMD3(2 * hw + 0.6, 1.0, 2.2), yaw: f.yaw, concrete, top: dark)
                } else {
                    for sd: Float in [-1, 1] {
                        let top = f.at(sd * (hw - 0.6), capTop)
                        let gs = w.ground(top.x, top.z).h
                        if top.y - gs > 2.5 && clear(w, road, pierAt, top, 0.9) {
                            ch.props.prism(SIMD3(top.x, gs - 0.4, top.z), r0: 0.75, r1: 0.7, height: top.y - gs + 0.4, sides: 10, concrete * 0.95)
                        }
                    }
                }
            }
            pierAt += 28
        }
    }
}
