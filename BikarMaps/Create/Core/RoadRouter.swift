import Foundation
import simd
import BikarCore

/// A road from OpenStreetMap, as the map maker uses it: its name, kind, junctions and shape in the map's metres.
struct RoadWay: Sendable, Equatable {
    var id: Int64
    var name: String?
    /// The road's number (`ref`: "A24", "D211").
    var ref: String?
    /// OSM's `highway` value (`residential`, `primary`, `track`…).
    var kind: String
    /// OSM's node ids, in order, as many as `points`.
    var nodes: [Int64]
    var points: [SIMD2<Double>]
    /// One way only, along its points (+1), against them (-1), or both ways (0), for a bike.
    var oneway: Int = 0
    /// Marked for bikes (`bicycle=yes` or `designated`).
    var bikesWelcome = false

    /// What a rider would call it: its name, or its number.
    var label: String? { name ?? ref }

    /// From OSM's tags (a way's `highway`, `name`, `ref`, `oneway`, `oneway:bicycle`, `junction`).
    init(id: Int64, tags: [String: String], nodes: [Int64], points: [SIMD2<Double>]) {
        self.id = id
        self.nodes = nodes
        self.points = points
        kind = tags["highway"] ?? "road"
        name = tags["name"].flatMap(RoadNames.clean)
        ref = tags["ref"].flatMap { RoadNames.clean($0.split(separator: ";").first.map(String.init) ?? $0) }
        bikesWelcome = tags["bicycle"] == "yes" || tags["bicycle"] == "designated"
        let bike = tags["oneway:bicycle"] ?? tags["cycleway"].flatMap { $0 == "opposite" || $0 == "opposite_lane" ? "no" : nil }
        switch bike ?? tags["oneway"] ?? (tags["junction"] == "roundabout" ? "yes" : "no") {
        case "yes", "true", "1": oneway = 1
        case "-1", "reverse": oneway = -1
        default: oneway = 0
        }
    }
}

/// The shortest way between two points on the roads (Dijkstra, A*-guided), for "back by the shortest roads".
enum RoadRouter {
    /// How much longer a kind of road counts than it is, for a bike: never on a motorway, rather not on a trunk road or
    /// a rough track.
    static func cost(_ kind: String, bikes: Bool = false) -> Double? {
        switch kind {
        case "motorway", "motorway_link", "construction", "proposed", "steps", "platform", "raceway", "bus_guideway", "escape": nil
        case "trunk", "trunk_link": 1.6
        case "primary", "primary_link": 1.15
        // Tracks and paths are often steep and rough: only when the roads go far round (or a bike's welcome on them).
        case "track": bikes ? 1.3 : 2.2
        case "path", "bridleway": bikes ? 1.3 : 4
        case "footway", "pedestrian": bikes ? 1.5 : 5
        case "cycleway": 0.95
        default: 1
        }
    }

    /// The road route from `from` to `to` (metres), the ends joined to the nearest junctions within `reach` metres; nil if
    /// the roads don't join them.
    static func route(from: SIMD2<Double>, to: SIMD2<Double>, ways: [RoadWay], reach: Double = 400) -> [SIMD2<Double>]? {
        var index: [Int64: Int] = [:]
        var at: [SIMD2<Double>] = []
        var edges: [[(to: Int, w: Double)]] = []
        func node(_ id: Int64, _ p: SIMD2<Double>) -> Int {
            if let i = index[id] { return i }
            index[id] = at.count
            at.append(p)
            edges.append([])
            return at.count - 1
        }
        for w in ways {
            guard let c = cost(w.kind, bikes: w.bikesWelcome), w.nodes.count == w.points.count, w.points.count >= 2 else { continue }
            for k in 1..<w.points.count {
                let a = node(w.nodes[k - 1], w.points[k - 1]), b = node(w.nodes[k], w.points[k])
                let d = simd_distance(w.points[k - 1], w.points[k]) * c
                if w.oneway >= 0 { edges[a].append((b, d)) }
                if w.oneway <= 0 { edges[b].append((a, d)) }
            }
        }
        guard !at.isEmpty else { return nil }
        // Only junctions that lead somewhere count as ends (not a dead end's tip on the wrong side).
        func nearest(_ p: SIMD2<Double>, outgoing: Bool) -> Int? {
            var best: (d: Double, i: Int)?
            for i in at.indices {
                let d = simd_distance(at[i], p)
                guard d <= reach, outgoing ? !edges[i].isEmpty : true else { continue }
                if best == nil || d < best!.d { best = (d, i) }
            }
            return best?.i
        }
        guard let s = nearest(from, outgoing: true), let g = nearest(to, outgoing: false) else { return nil }
        if s == g { return [at[s]] }
        var dist = [Double](repeating: .infinity, count: at.count)
        var prev = [Int](repeating: -1, count: at.count)
        var heap = MinHeap()
        dist[s] = 0
        heap.push(simd_distance(at[s], at[g]) * 0.95, s)
        while let (_, u) = heap.pop() {
            if u == g { break }
            let du = dist[u]
            for e in edges[u] {
                let nd = du + e.w
                if nd < dist[e.to] {
                    dist[e.to] = nd
                    prev[e.to] = u
                    heap.push(nd + simd_distance(at[e.to], at[g]) * 0.95, e.to)
                }
            }
        }
        guard dist[g].isFinite else { return nil }
        var path: [SIMD2<Double>] = []
        var u = g
        while u != -1 { path.append(at[u]); u = prev[u] }
        return path.reversed()
    }

    /// A binary min-heap of (key, node).
    struct MinHeap {
        private var a: [(Double, Int)] = []
        mutating func push(_ k: Double, _ v: Int) {
            a.append((k, v))
            var i = a.count - 1
            while i > 0 {
                let p = (i - 1) / 2
                guard a[i].0 < a[p].0 else { break }
                a.swapAt(i, p)
                i = p
            }
        }
        mutating func pop() -> (Double, Int)? {
            guard !a.isEmpty else { return nil }
            let top = a[0]
            let last = a.removeLast()
            if !a.isEmpty {
                a[0] = last
                var i = 0
                while true {
                    let l = 2 * i + 1, r = l + 1
                    var m = i
                    if l < a.count, a[l].0 < a[m].0 { m = l }
                    if r < a.count, a[r].0 < a[m].0 { m = r }
                    if m == i { break }
                    a.swapAt(i, m)
                    i = m
                }
            }
            return top
        }
    }
}

/// The roads' names along a lap: for naming its climbs and sprints, and the street you're on (map.json's `streets`).
enum RoadNames {
    /// A name as a map may carry it (Latin letters, digits and a little punctuation, 1–48 characters: `MapText`), or nil.
    static func clean(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if MapText.problem(s, .label) == nil { return s }
        // Other scripts in Latin letters (Ελληνικά → Ellēniká), then without marks if those don't fit.
        if let latin = s.applyingTransform(.toLatin, reverse: false) { s = latin }
        let allowed = CharacterSet(charactersIn: "-'’.&,()/ ")
        func tidy(_ x: String) -> String {
            let kept = x.unicodeScalars.map { u -> String in
                let v = u.value
                let latin = (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || ((0xC0...0x24F).contains(v) && v != 0xD7 && v != 0xF7)
                return latin || (0x30...0x39).contains(v) || allowed.contains(u) ? String(u) : " "
            }.joined()
            return kept.split(separator: " ").joined(separator: " ")
        }
        s = tidy(s)
        if MapText.problem(s, .label) != nil, let plain = s.applyingTransform(.stripDiacritics, reverse: false) { s = tidy(plain) }
        if s.count > 48 {
            var cut = ""
            for w in s.split(separator: " ") where cut.count + w.count + 1 <= 48 { cut += cut.isEmpty ? String(w) : " " + w }
            s = cut
        }
        return MapText.problem(s, .label) == nil ? s : nil
    }

    /// The name of the road under each of `road`'s points (every few metres round the lap, in metres), or nil where
    /// there's no named road along it: the nearest way within 18 m that runs the same way.
    static func along(_ road: [SIMD2<Double>], ways: [RoadWay]) -> [String?] {
        struct Seg { var a: SIMD2<Double>; var b: SIMD2<Double>; var name: String }
        let cell = 25.0
        var grid: [SIMD2<Int32>: [Int]] = [:]
        var segs: [Seg] = []
        for w in ways {
            guard let name = w.label, w.points.count >= 2 else { continue }
            for k in 1..<w.points.count {
                let s = Seg(a: w.points[k - 1], b: w.points[k], name: name)
                let lo = simd_min(s.a, s.b), hi = simd_max(s.a, s.b)
                let k0 = SpatialIndex.key(lo, cell), k1 = SpatialIndex.key(hi, cell)
                guard (k1.x - k0.x + 1) * (k1.y - k0.y + 1) < 4000 else { continue }
                for y in k0.y...k1.y { for x in k0.x...k1.x { grid[SIMD2(x, y), default: []].append(segs.count) } }
                segs.append(s)
            }
        }
        let n = road.count
        return road.indices.map { i in
            let q = road[i]
            let d = road[min(i + 2, n - 1)] - road[max(i - 2, 0)]
            let dl = simd_length(d)
            let k = SpatialIndex.key(q, cell)
            var best: (d: Double, name: String)?
            for dy in -1...1 {
                for dx in -1...1 {
                    for si in grid[k &+ SIMD2(Int32(dx), Int32(dy))] ?? [] {
                        let s = segs[si]
                        let dist = LoopPath.segmentDistance(q, s.a, s.b)
                        guard dist <= 18 else { continue }
                        let sd = s.b - s.a, sl = simd_length(sd)
                        if dl > 1e-6, sl > 1e-6, abs(simd_dot(d / dl, sd / sl)) < 0.6 { continue }
                        if best == nil || dist < best!.d { best = (dist, s.name) }
                    }
                }
            }
            return best?.name
        }
    }

    /// Streets round the lap from the names under its points (`step` metres apart): runs under 120 m folded into their
    /// neighbours, unnamed stretches into the road before them. Each street's start is a fraction of the lap. Empty if
    /// less than `cover` of the lap has a name.
    static func streets(_ names: [String?], step: Double, cover: Double = 0.6) -> [(start: Double, name: String)] {
        let n = names.count
        guard n > 0 else { return [] }
        let named = names.filter { $0 != nil }.count
        guard Double(named) / Double(n) >= cover else { return [] }
        // Runs of one name (nil included).
        var runs: [(start: Int, count: Int, name: String?)] = []
        for (i, s) in names.enumerated() {
            if let last = runs.last, last.name == s { runs[runs.count - 1].count += 1 } else { runs.append((i, 1, s)) }
        }
        let minRun = max(Int((120 / step).rounded()), 1)
        var changed = true
        while changed && runs.count > 1 {
            changed = false
            for k in runs.indices where runs[k].name == nil || runs[k].count < minRun {
                // Fold it into the run before (or after, at the start).
                if k > 0 {
                    runs[k - 1].count += runs[k].count
                } else {
                    runs[1].start = runs[0].start
                    runs[1].count += runs[0].count
                }
                runs.remove(at: k)
                // Neighbours with the same name join.
                var j = 1
                while j < runs.count { if runs[j].name == runs[j - 1].name { runs[j - 1].count += runs[j].count; runs.remove(at: j) } else { j += 1 } }
                changed = true
                break
            }
        }
        return runs.compactMap { r in r.name.map { (Double(r.start) / Double(n), $0) } }
            .enumerated().map { $0.offset == 0 ? (0, $0.element.1) : $0.element }
    }
}
