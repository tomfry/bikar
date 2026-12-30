import BikarCore
import Foundation
import simd

/// OpenStreetMap's water as the map's: lakes and ponds (`world.terrain.lakes`), each kept 15 m or more off the routes
/// and set a metre and a half under the lowest ground at its shore; and the sea's coastline closed into polygons of
/// land (`world.terrain.coasts`) round the map's box.
enum OSMWater {
    /// The river to draw (a map has one): the one with the most of its length in sight of the road. Its water falls with the
    /// ground, so it needs the map's own heights.
    static func river(_ w: OSMWorld, route: SegmentIndex, box: (lo: P2, hi: P2)) -> MapFile.River? {
        // Its ways joined end to end, name by name.
        var best: (score: Double, river: MapFile.River)?
        for (name, ways) in Dictionary(grouping: w.waterways.filter { $0.kind == "river" && $0.tags["tunnel"] == nil }, by: { $0.name ?? "" }).sorted(by: { $0.key < $1.key }) {
            for chain in chains(ways.map(\.pts)) {
                for piece in Geo2.clip(chain, lo: box.lo, hi: box.hi) {
                    let pts = Geo2.simplify(piece, tolerance: 2)
                    // What the rider can see of it: its length within 600 m of the road.
                    let near = Geo2.densify(pts, step: 50).reduce(0.0) { $0 + (route.distance($1, within: 600) < 600 ? 50 : 0) }
                    guard near >= 300, pts.count >= 2, pts.count <= 20_000 else { continue }
                    let widths = ways.compactMap { OSMBuildings.metres($0.tags["width"]) }.sorted()
                    let width = min(max(widths.isEmpty ? 14 : widths[widths.count / 2], 4), 200)
                    if near > best?.score ?? 0, let river = OSMScenery.Parts.river(name: OSMNames.label(name), points: pts, width: width) { best = (near, river) }
                }
            }
        }
        return best?.river
    }

    /// Lines joined end to end where they meet, whichever way each is drawn.
    static func chains(_ lines: [[P2]]) -> [[P2]] {
        var open = lines.filter { $0.count >= 2 }, out: [[P2]] = []
        while var chain = open.popLast() {
            var grew = true
            while grew {
                grew = false
                for (i, l) in open.enumerated() {
                    if simd_distance(chain[chain.count - 1], l[0]) < 0.5 { chain += l.dropFirst() }
                    else if simd_distance(chain[chain.count - 1], l[l.count - 1]) < 0.5 { chain += l.reversed().dropFirst() }
                    else if simd_distance(chain[0], l[l.count - 1]) < 0.5 { chain = l + chain.dropFirst() }
                    else if simd_distance(chain[0], l[0]) < 0.5 { chain = l.reversed() + chain.dropFirst() }
                    else { continue }
                    open.remove(at: i)
                    grew = true
                    break
                }
            }
            out.append(chain)
        }
        return out
    }

    /// The lakes, the biggest and nearest first, at most `limit`.
    static func lakes(_ w: OSMWorld, route: SegmentIndex, routes: [[P2]], box: (lo: P2, hi: P2),
                      ground: (P2) -> Double?, limit: Int = 24) -> [MapFile.Lake] {
        var found: [(score: Double, lake: MapFile.Lake)] = []
        // Close enough together that no stream is stepped over.
        let routeSamples = routes.flatMap { Geo2.densify($0, step: 3) }
        for a in w.areas where a.kind == .water {
            // A river's water runs downhill: it can't lie level as a lake does (it's on the drawn map).
            if ["river", "canal", "stream", "ditch", "drain", "lock", "fish_pass", "wastewater", "rapids", "moat"].contains(a.tags["water"] ?? "")
                || a.tags["waterway"] == "riverbank" { continue }
            for ring in a.outers {
                let area = Geo2.area(ring)
                guard area >= 350 else { continue }
                let (lo, hi) = Geo2.bounds(ring)
                guard hi.x > box.lo.x, lo.x < box.hi.x, hi.y > box.lo.y, lo.y < box.hi.y else { continue }
                // A long thin water a river runs through is the river itself, drawn as an area: not a lake.
                let width = 2 * area / max(Geo2.length(ring + [ring[0]]), 1)
                if width < 45, w.waterways.contains(where: { r in
                    r.pts.contains { $0.x >= lo.x && $0.x <= hi.x && $0.y >= lo.y && $0.y <= hi.y && Geo2.contains(ring, $0) }
                }) { continue }
                // A route that runs over it (a causeway, a bridge) leaves it out.
                if routeSamples.contains(where: { $0.x >= lo.x && $0.x <= hi.x && $0.y >= lo.y && $0.y <= hi.y && Geo2.contains(ring, $0) }) { continue }
                var r = Geo2.simplifyRing(ring, tolerance: area > 200_000 ? 4 : 1.5)
                // Cut to the box (a lake running off the map ends at its edge).
                if lo.x < box.lo.x || lo.y < box.lo.y || hi.x > box.hi.x || hi.y > box.hi.y {
                    r = Geo2.anticlockwise(Geo2.clip(ring: r, lo: box.lo, hi: box.hi))
                    guard r.count >= 3, Geo2.area(r) >= 350 else { continue }
                }
                // Pushed back to 16 m from the road where it comes closer.
                let dense = Geo2.densify(r + [r[0]], step: 3).dropLast()
                var moved = false
                var pts: [P2] = []
                for p in dense {
                    if let hit = route.nearest(p, within: 16) {
                        var away = p - hit.point
                        let l = simd_length(away)
                        away = l > 1e-6 ? away / l : P2(-hit.direction.y, hit.direction.x)
                        pts.append(hit.point + away * 16.5)
                        moved = true
                    } else {
                        pts.append(p)
                    }
                }
                if moved {
                    r = Geo2.anticlockwise(Geo2.simplifyRing(pts, tolerance: 0.8))
                    if Geo2.area(r) < area * 0.35 || r.count < 3 { continue }
                } else {
                    r = Geo2.anticlockwise(r)
                }
                if r.count > 4000 { r = Geo2.anticlockwise(Geo2.simplifyRing(r, tolerance: 12)) }
                guard r.count >= 3, r.count <= 20_000 else { continue }
                // Its level: under the lowest of its shore. A lake whose shore climbs far (a river's water down a valley,
                // a dam) can't lie level, so it's left out.
                let step = max(1, r.count / 64)
                let shore = stride(from: 0, to: r.count, by: step).compactMap { ground(r[$0]) }
                var level = 0.0
                if !shore.isEmpty {
                    let lowest = shore.min()!, highest = shore.max()!
                    if highest - lowest > 9 { continue }
                    level = lowest - 1.5
                }
                let (bank, depth): (Double?, Double?) = area > 150_000 ? (14, 3) : (area > 20_000 ? (10, 1.8) : (nil, nil))
                guard let lake = OSMScenery.Parts.lake(name: OSMNames.label(a.tags["name:en"] ?? a.tags["name"]), points: r.map { ($0 * 10).rounded(.toNearestOrAwayFromZero) / 10 },
                                                       level: (level * 10).rounded() / 10, bank: bank, depth: depth) else { continue }
                let d = route.distance(Geo2.centroid(r), within: 5000)
                found.append((area / (1 + d / 400), lake))
            }
        }
        return found.sorted { $0.score > $1.score }.prefix(limit).map(\.lake)
    }

    /// The land as polygons round the box (`rect`, a little bigger than the map's box): the coastline's pieces inside
    /// it, each closed along the box's edge the way that keeps the land on the coastline's left; islands whole. Empty
    /// when there's no sea, or when the pieces don't make sense of the routes (most of them would be at sea).
    static func coasts(_ w: OSMWorld, rect: (lo: P2, hi: P2), routes: [[P2]], limit: Int = 8) -> [[P2]] {
        guard !w.coastline.isEmpty else { return [] }
        let lo = rect.lo, hi = rect.hi
        let W = hi.x - lo.x, H = hi.y - lo.y
        let perimeter = 2 * (W + H)
        // Anticlockwise round the box on a north-up map: along the south edge east, up the east edge, along the north
        // edge west, down the west edge.
        func param(_ p: P2) -> Double {
            let dS = abs(p.y - hi.y), dE = abs(p.x - hi.x), dN = abs(p.y - lo.y), dW = abs(p.x - lo.x)
            let m = min(dS, dE, dN, dW)
            if m == dS { return simd_clamp(p.x - lo.x, 0, W) }
            if m == dE { return W + simd_clamp(hi.y - p.y, 0, H) }
            if m == dN { return W + H + simd_clamp(hi.x - p.x, 0, W) }
            return 2 * W + H + simd_clamp(p.y - lo.y, 0, H)
        }
        func point(_ t: Double) -> P2 {
            let t = t.truncatingRemainder(dividingBy: perimeter)
            if t < W { return P2(lo.x + t, hi.y) }
            if t < W + H { return P2(hi.x, hi.y - (t - W)) }
            if t < 2 * W + H { return P2(hi.x - (t - W - H), lo.y) }
            return P2(lo.x, lo.y + (t - 2 * W - H))
        }
        let corners: [Double] = [0, W, W + H, 2 * W + H]
        func snap(_ p: P2) -> P2 { point(param(p)) }

        var islands: [[P2]] = []
        var pieces: [[P2]] = []
        for chain in w.coastline where chain.count >= 2 {
            let closed = simd_distance(chain.first!, chain.last!) < 1
            let (clo, chi) = Geo2.bounds(chain)
            guard chi.x > lo.x, clo.x < hi.x, chi.y > lo.y, clo.y < hi.y else { continue }
            if closed, clo.x > lo.x, chi.x < hi.x, clo.y > lo.y, chi.y < hi.y {
                // An island (anticlockwise: land); a ring the other way round is a lagoon in the land, left as land.
                if Geo2.signedArea(chain) < 0 { islands.append(Array(chain.dropLast())) }
                continue
            }
            for var piece in Geo2.clip(chain, lo: lo, hi: hi) {
                // A chain that stops inside the box (data cut short) is taken to the nearest edge.
                piece[0] = snap(piece[0])
                piece[piece.count - 1] = snap(piece[piece.count - 1])
                pieces.append(piece)
            }
        }
        var lands: [[P2]] = islands
        if !pieces.isEmpty {
            let starts = pieces.map { param($0.first!) }
            var used = Set<Int>()
            for first in pieces.indices where !used.contains(first) {
                var ring: [P2] = []
                var i = first
                var guardCount = 0
                while guardCount < pieces.count + 1 {
                    guardCount += 1
                    used.insert(i)
                    ring += pieces[i]
                    let exit = param(pieces[i].last!)
                    // The next piece's start, going on round the box from where this one leaves it.
                    var best = -1
                    var bestGap = Double.greatestFiniteMagnitude
                    for (j, s) in starts.enumerated() {
                        var gap = s - exit
                        if gap < -1e-6 { gap += perimeter }
                        if gap < bestGap { bestGap = gap; best = j }
                    }
                    guard best >= 0 else { break }
                    // The box's corners on the way, in the order the walk passes them.
                    var passed: [(Double, Double)] = []
                    for c in corners {
                        var g = c - exit
                        if g < 0 { g += perimeter }
                        if g > 1e-6 && g < bestGap { passed.append((g, c)) }
                    }
                    for (_, c) in passed.sorted(by: { $0.0 < $1.0 }) { ring.append(point(c)) }
                    if best == first || used.contains(best) { break }
                    i = best
                }
                if ring.count >= 3 { lands.append(ring) }
            }
        }
        lands = lands.map { Geo2.anticlockwise(Geo2.simplifyRing($0, tolerance: 4)) }.filter { $0.count >= 3 && Geo2.area($0) > 2_000 }
        lands.sort { Geo2.area($0) > Geo2.area($1) }
        lands = Array(lands.prefix(limit))
        // Sense: most of each route on land, or none of this.
        let samples = routes.flatMap { r in stride(from: 0, to: r.count, by: max(1, r.count / 200)).map { r[$0] } }
        if !samples.isEmpty {
            let onLand = samples.filter { p in lands.contains { Geo2.contains($0, p) } }.count
            if Double(onLand) < Double(samples.count) * 0.8 { return [] }
        }
        return lands
    }
}

/// Names from OpenStreetMap as the map's labels allow them (Latin letters, digits, spaces and a little punctuation;
/// 1–48 characters): transliterated where they're in another script, tidied, or nil.
enum OSMNames {
    static func label(_ raw: String?, max: Int = 48) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.unicodeScalars.contains(where: { $0.value > 0x24F }) {
            s = s.applyingTransform(.toLatin, reverse: false) ?? s
            s = s.applyingTransform(.stripCombiningMarks, reverse: false) ?? s
        }
        let extra = Set("-'’.&,()/")
        var out = ""
        for ch in s {
            if ch.unicodeScalars.allSatisfy({ u in
                let v = u.value
                return (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || ((0xC0...0x24F).contains(v) && v != 0xD7 && v != 0xF7) || (0x30...0x39).contains(v)
            }) || extra.contains(ch) {
                out.append(ch)
            } else if ch == " " || ch == "–" || ch == "—" || ch == "_" {
                out.append(ch == " " ? " " : "-")
            }
        }
        out = out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        if out.count > max { out = String(out.prefix(max)).trimmingCharacters(in: .whitespaces) }
        guard !out.isEmpty, MapText.problem(out, .label) == nil else { return nil }
        return out
    }
}
