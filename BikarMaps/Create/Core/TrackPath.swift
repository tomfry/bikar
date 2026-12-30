import Foundation
import simd
import BikarCore

/// Latitude and longitude ↔ the map's metres (x east, y south) about `world.geo.origin`: the flat-earth step Bikar's
/// maps use (docs/map-format.md, "Real places"; `MapFile.Geo.metres`), so a ride's GPS track lands on the real roads.
struct GeoFrame: Sendable, Equatable {
    /// Latitude, longitude (degrees).
    let origin: SIMD2<Double>

    func metres(lat: Double, lon: Double) -> SIMD2<Double> {
        // The same arithmetic as MapFile.Geo.metres, in the same order, so the two agree to the bit.
        let east = (lon - origin.y) * cos(origin.x * .pi / 180) * 111_320
        let south = (origin.x - lat) * 110_574
        return SIMD2(east, south)
    }

    /// The inverse: latitude and longitude of a point in metres.
    func latLon(_ m: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2(origin.x - m.y / 110_574, origin.y + m.x / (cos(origin.x * .pi / 180) * 111_320))
    }

    /// The frame for a track: its bounds' middle, to 1/10,000 of a degree (about 11 m), so the map's numbers stay small.
    static func centred(on t: GPXTrack) -> GeoFrame {
        let b = t.bounds
        func r(_ v: Double) -> Double { (v * 10_000).rounded() / 10_000 }
        return GeoFrame(origin: SIMD2(r((b.south + b.north) / 2), r((b.west + b.east) / 2)))
    }
}

/// How a track that doesn't end where it started comes back to its start, to make the loop a lap needs.
enum WayBack: String, CaseIterable, Identifiable, Sendable, Codable {
    /// The track is ridden as it was recorded (it's already a loop: its end is joined to its start).
    case asRecorded = "loop"
    /// Back along the same road, the other way (the road ridden both ways is one road: `oneRoadBothWays`).
    case sameWay = "same"
    /// Back by the shortest roads (OpenStreetMap's), from its end to its start.
    case byRoads = "roads"
    /// A straight road from its end back to its start.
    case straight = "straight"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .asRecorded: "It's already a loop"
        case .sameWay: "Back the same way"
        case .byRoads: "Back by the shortest roads"
        case .straight: "A straight line back"
        }
    }
    var detail: String {
        switch self {
        case .asRecorded: "Ride it as recorded: its end joins its start."
        case .sameWay: "Turn round at the end and ride the same road back."
        case .byRoads: "Find the shortest way back on OpenStreetMap's roads."
        case .straight: "Draw a straight road from the end back to the start."
        }
    }
}

/// A GPX track on the map's metres: cleaned (repeats, glitches and stops taken out), evened out to a point every 5 m,
/// smoothed of the GPS's wobble, and read for its shape (a loop, out and back, or one way).
struct TrackAnalysis: Sendable {
    enum Shape: String, Sendable, Equatable {
        case loop, outAndBack, oneWay
        var title: String {
            switch self {
            case .loop: "a loop"
            case .outAndBack: "out and back"
            case .oneWay: "one way"
            }
        }
        /// As a label on its own: "Loop", "Out and back", "One way".
        var label: String {
            switch self {
            case .loop: "Loop"
            case .outAndBack: "Out and back"
            case .oneWay: "One way"
            }
        }
    }

    static let step = 5.0

    let track: GPXTrack
    let frame: GeoFrame
    /// The track every 5 m (metres), smoothed.
    let path: [SIMD2<Double>]
    /// The GPX file's heights at each point of `path` (nil where the file has none).
    let ele: [Double?]
    let length: Double
    let shape: Shape
    /// Out and back: the index in `path` where it turns.
    let turn: Int?
    /// How far its end is from its start (metres).
    let gap: Double
    /// Ascent by the GPX's own heights, smoothed (nil without heights).
    let ascent: Double?

    /// The way back that suits the track.
    var recommended: WayBack {
        switch shape {
        case .loop: .asRecorded
        case .outAndBack: .sameWay
        case .oneWay: gap < 600 ? .straight : .byRoads
        }
    }

    /// The ways back that make sense for it, in the wizard's order.
    var choices: [WayBack] {
        switch shape {
        case .loop: [.asRecorded, .sameWay]
        case .outAndBack: [.sameWay, .asRecorded]
        case .oneWay: [.byRoads, .sameWay, .straight]
        }
    }

    init(_ track: GPXTrack, frame: GeoFrame? = nil) throws {
        self.track = track
        let frame = frame ?? GeoFrame.centred(on: track)
        self.frame = frame
        var raw: [(p: SIMD2<Double>, e: Double?)] = track.points.map { (frame.metres(lat: $0.lat, lon: $0.lon), $0.ele) }
        raw = Self.clean(raw)
        guard raw.count >= 2 else { throw GPXError("The track doesn't go anywhere: all its points are in one spot.") }
        let (pts, heights) = Self.resample(raw, step: Self.step)
        guard pts.count >= 8 else { throw GPXError("The track is only \(Int(Self.pathLength(pts))) m long.") }
        var smooth = Self.smoothed(pts, sigma: 6 / Self.step)
        var ele = heights
        // A loop ridden on past its start (the recording left running): its end is cut back to where it passed the start.
        if let cut = Self.overshoot(smooth) {
            smooth.removeSubrange((cut + 1)...)
            ele.removeSubrange((cut + 1)...)
        }
        path = smooth
        self.ele = ele
        length = Self.pathLength(smooth)
        gap = simd_distance(smooth[0], smooth[smooth.count - 1])
        if let t = Self.outAndBackTurn(smooth, gap: gap) {
            shape = .outAndBack
            turn = t
        } else {
            shape = gap <= max(150, 0.03 * length) ? .loop : .oneWay
            turn = nil
        }
        if ele.allSatisfy({ $0 != nil }) {
            let h = ProfileFitter.smooth(ele.map { $0! }, sigma: 60 / Self.step, circular: false)
            ascent = zip(h, h.dropFirst()).reduce(0) { $0 + max($1.1 - $1.0, 0) }
        } else {
            ascent = nil
        }
    }

    // MARK: Cleaning

    /// Takes out repeated points (under a metre apart), lone glitches (a point that jumps away and straight back) and the
    /// shuffle of a stop (points that wander back on themselves within a few metres).
    static func clean(_ input: [(p: SIMD2<Double>, e: Double?)]) -> [(p: SIMD2<Double>, e: Double?)] {
        var out: [(p: SIMD2<Double>, e: Double?)] = []
        for q in input {
            if let last = out.last, simd_distance(last.p, q.p) < 1 { continue }
            out.append(q)
        }
        // Glitches: far from both neighbours, which are close to each other. (Each pass keeps what it doesn't drop, in
        // one go, so a long recording stays quick.)
        func pass(_ pts: [(p: SIMD2<Double>, e: Double?)], drop: (SIMD2<Double>, SIMD2<Double>, SIMD2<Double>) -> Bool) -> [(p: SIMD2<Double>, e: Double?)] {
            guard pts.count > 2 else { return pts }
            var kept = [pts[0]]
            for i in 1..<(pts.count - 1) where !drop(kept[kept.count - 1].p, pts[i].p, pts[i + 1].p) { kept.append(pts[i]) }
            kept.append(pts[pts.count - 1])
            return kept
        }
        out = pass(out) { a, b, c in
            let ab = simd_distance(a, b), bc = simd_distance(b, c)
            return ab > 60 && bc > 60 && simd_distance(a, c) < 0.4 * min(ab, bc)
        }
        // A stop's shuffle: a short step that turns straight back (a few passes, as each uncovers the next).
        for _ in 0..<3 {
            let before = out.count
            out = pass(out) { a, b, c in
                let d1 = b - a, d2 = c - b
                let l1 = simd_length(d1), l2 = simd_length(d2)
                return l1 < 12 && l2 < 12 && simd_dot(d1, d2) < -0.5 * l1 * l2
            }
            if out.count == before { break }
        }
        return out
    }

    /// A point every `step` metres along the path, with heights carried along (gaps in the heights filled from the
    /// nearest known ones).
    static func resample(_ input: [(p: SIMD2<Double>, e: Double?)], step: Double) -> ([SIMD2<Double>], [Double?]) {
        // Fill the heights' gaps first (linearly between known ones; the ends take the nearest).
        var e = input.map(\.e)
        let known = e.indices.filter { e[$0] != nil }
        if !known.isEmpty, known.count < e.count {
            for k in e.indices where e[k] == nil {
                let prev = known.last { $0 < k }, next = known.first { $0 > k }
                switch (prev, next) {
                case let (a?, b?): e[k] = e[a]! + (e[b]! - e[a]!) * Double(k - a) / Double(b - a)
                case let (a?, nil): e[k] = e[a]
                case let (nil, b?): e[k] = e[b]
                default: break
                }
            }
        }
        var pts: [SIMD2<Double>] = [input[0].p]
        var hs: [Double?] = [e[0]]
        var carry = 0.0
        for k in 1..<input.count {
            let a = input[k - 1].p, b = input[k].p
            let d = simd_distance(a, b)
            guard d > 0 else { continue }
            var t = step - carry
            while t <= d {
                let f = t / d
                pts.append(a + (b - a) * f)
                if let ea = e[k - 1], let eb = e[k] { hs.append(ea + (eb - ea) * f) } else { hs.append(nil) }
                t += step
            }
            carry = d - (t - step)
        }
        if let last = input.last, simd_distance(pts[pts.count - 1], last.p) > step * 0.3 {
            pts.append(last.p)
            hs.append(e[e.count - 1])
        }
        return (pts, hs)
    }

    /// Gaussian smoothing of positions (`sigma` in points), the ends held where they are.
    static func smoothed(_ p: [SIMD2<Double>], sigma: Double, circular: Bool = false) -> [SIMD2<Double>] {
        guard sigma > 0.3, p.count > 4 else { return p }
        let r = Int((3 * sigma).rounded(.up))
        let w = (-r...r).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let n = p.count
        var out = p
        for i in 0..<n {
            if !circular && (i == 0 || i == n - 1) { continue }
            var acc = SIMD2<Double>.zero, wsum = 0.0
            for k in -r...r {
                var j = i + k
                if circular { j = ((j % n) + n) % n } else if j < 0 || j >= n { continue }
                acc += p[j] * w[k + r]
                wsum += w[k + r]
            }
            out[i] = acc / wsum
        }
        return out
    }

    static func pathLength(_ p: [SIMD2<Double>]) -> Double { zip(p, p.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }

    /// Where a loop that was ridden on past its start should end: the point in its last 15% nearest the start, if it
    /// passes within 40 m of it and everything after runs along the start of the track (within 30 m).
    static func overshoot(_ p: [SIMD2<Double>]) -> Int? {
        let n = p.count
        guard n > 200, simd_distance(p[0], p[n - 1]) > 20 else { return nil }
        let from = Int(Double(n) * 0.85)
        var best = n - 1, bd = Double.infinity
        for k in from..<n {
            let d = simd_distance(p[k], p[0])
            if d < bd { bd = d; best = k }
        }
        guard bd < 40, best < n - 2 else { return nil }
        let start = SpatialIndex(Array(p[0..<min(n / 5, n - best + 40)]), cell: 30)
        return p[(best + 1)...].allSatisfy({ start.nearest($0, within: 30) != nil }) ? best : nil
    }

    /// Whether the track rides out and back along one road: its end near its start, and its second half retracing its
    /// first (most of it within 30 m of the way out). Then the index where it turns.
    static func outAndBackTurn(_ p: [SIMD2<Double>], gap: Double) -> Int? {
        let n = p.count
        let length = pathLength(p)
        guard length > 400, gap < max(300, 0.1 * length) else { return nil }
        // The turn: the point farthest from the start, within the middle half of the track.
        var turn = n / 2, far = 0.0
        for i in (n / 4)...(3 * n / 4) {
            let d = simd_distance(p[i], p[0])
            if d > far { far = d; turn = i }
        }
        guard far > 150 else { return nil }
        let out = SpatialIndex(Array(p[0...turn]), cell: 30)
        var near = 0, total = 0
        for i in stride(from: turn, to: n, by: 4) {
            total += 1
            if out.nearest(p[i], within: 30) != nil { near += 1 }
        }
        return total > 0 && Double(near) / Double(total) >= 0.85 ? turn : nil
    }
}

/// The closed loop a route rides: the track, and its way back, every 5 m (metres), with the GPX's heights where it
/// has them, and whether some road is ridden twice.
struct LoopPath: Sendable {
    var points: [SIMD2<Double>]
    var ele: [Double?]
    /// Some stretch is ridden twice (out and back, or a shared stem): drawn as one road (`oneRoadBothWays`).
    var bothWays: Bool
    /// Which points came from the track itself (the rest are the way back).
    var fromTrack: [Bool]
    /// Ridden back the same way: the index of the point where it turns (the way out is `0...turn`, the way back its
    /// mirror).
    var turn: Int?

    var length: Double { TrackAnalysis.pathLength(points + [points[0]]) }

    /// The loop for a track and a way back. `roads` is the way back by the roads (from the track's end to its start,
    /// metres) for `.byRoads`.
    init(_ a: TrackAnalysis, wayBack: WayBack, roads: [SIMD2<Double>]? = nil) throws {
        var pts = a.path, ele = a.ele
        var from = [Bool](repeating: true, count: pts.count)
        var both = false
        var turnAt: Int?
        func join(_ line: [SIMD2<Double>]) {
            // The way back, every 5 m, from the track's end to its start (ends left off: they're the track's).
            var dense: [SIMD2<Double>] = []
            for (u, v) in zip(line, line.dropFirst()) {
                let d = simd_distance(u, v)
                let k = max(Int((d / TrackAnalysis.step).rounded()), 1)
                for j in 0..<k { dense.append(u + (v - u) * (Double(j) / Double(k))) }
            }
            dense = Array(dense.dropFirst())
            dense = dense.filter { simd_distance($0, pts[0]) > TrackAnalysis.step * 0.5 }
            pts += dense
            ele += [Double?](repeating: nil, count: dense.count)
            from += [Bool](repeating: false, count: dense.count)
        }
        switch wayBack {
        case .asRecorded:
            if a.shape == .outAndBack { both = true }
            join([pts[pts.count - 1], pts[0]])
        case .sameWay:
            let end = a.shape == .outAndBack ? (a.turn ?? pts.count - 1) : pts.count - 1
            let out = Array(pts[0...end]), outE = Array(ele[0...end])
            pts = out + out.dropFirst().dropLast().reversed()
            ele = outE + outE.dropFirst().dropLast().reversed()
            from = [Bool](repeating: true, count: out.count) + [Bool](repeating: false, count: max(out.count - 2, 0))
            both = true
            turnAt = out.count - 1
        case .straight:
            join([pts[pts.count - 1], pts[0]])
        case .byRoads:
            guard let roads, roads.count >= 2 else { throw MapMakerError("No way back by the roads was found.") }
            join([pts[pts.count - 1]] + roads + [pts[0]])
        }
        // A road ridden twice (a stem out to a loop and back, a stretch shared by the way back) is one road: the second
        // pass is laid exactly on the first.
        if wayBack != .sameWay, Self.snapRetraced(&pts) { both = true }
        guard pts.count >= 8 else { throw MapMakerError("The track is too short to make a lap.") }
        points = pts
        self.ele = ele
        bothWays = both
        fromTrack = from
        turn = turnAt
    }

    /// Whether a way back (metres) is mostly the track's own road: 80% of it within 20 m of the track.
    static func retraces(_ back: [SIMD2<Double>], _ track: [SIMD2<Double>]) -> Bool {
        var dense: [SIMD2<Double>] = []
        for (u, v) in zip(back, back.dropFirst()) {
            let k = max(Int(simd_distance(u, v) / 10), 1)
            for j in 0..<k { dense.append(u + (v - u) * (Double(j) / Double(k))) }
        }
        guard dense.count >= 10 else { return false }
        let index = SpatialIndex(track, cell: 20)
        let near = dense.filter { index.nearest($0, within: 20) != nil }.count
        return Double(near) >= 0.8 * Double(dense.count)
    }

    /// Lays stretches that run within 10 m alongside an earlier stretch (either way, 200 m or more earlier round the
    /// loop, for 30 m or more) exactly onto it. Returns whether any did.
    static func snapRetraced(_ p: inout [SIMD2<Double>]) -> Bool {
        let n = p.count
        guard n > 100 else { return false }
        let index = SpatialIndex(p, cell: 12)
        let apart = Int(200 / TrackAnalysis.step)
        var target = [SIMD2<Double>?](repeating: nil, count: n)
        func dir(_ i: Int) -> SIMD2<Double> {
            let d = p[min(i + 2, n - 1)] - p[max(i - 2, 0)]
            let l = simd_length(d)
            return l > 1e-6 ? d / l : SIMD2(1, 0)
        }
        for i in 0..<n {
            guard let j = index.nearest(p[i], within: 10, where: { $0 < i - apart && !(i > n - apart && $0 < apart - (n - i)) }) else { continue }
            guard abs(simd_dot(dir(i), dir(j))) > 0.75 else { continue }
            target[i] = p[j]
        }
        // Only runs long enough to be a shared road (not a crossing).
        let minRun = Int(30 / TrackAnalysis.step)
        var any = false, i = 0
        while i < n {
            guard target[i] != nil else { i += 1; continue }
            var j = i
            while j < n && target[j] != nil { j += 1 }
            if j - i >= minRun {
                // Ease in and out over the run's first and last few points.
                for k in i..<j {
                    let edge = min(k - i, j - 1 - k)
                    let w = min(Double(edge + 1) / 4, 1)
                    p[k] = p[k] + (target[k]! - p[k]) * w
                }
                any = true
            }
            i = j
        }
        return any
    }

    /// The route's control points: the loop simplified (Douglas–Peucker, keeping every bend to within `tolerance`
    /// metres), no two more than 250 m apart, starting at `start` (an index of `points`). At most `limit` points.
    func controlPoints(start: Int = 0, tolerance: Double = 2, limit: Int = 15_000) -> [SIMD2<Double>] {
        let n = points.count
        let ring = (0..<n).map { points[(start + $0) % n] }
        var eps = tolerance
        var keep: [Int] = []
        repeat {
            keep = Self.douglasPeucker(ring + [ring[0]], eps).filter { $0 < n }
            eps *= 1.5
        } while keep.count > limit
        var out: [SIMD2<Double>] = []
        for (k, i) in keep.enumerated() {
            out.append(ring[i])
            let j = k + 1 < keep.count ? keep[k + 1] : n
            let b = ring[j % n]
            let d = simd_distance(ring[i], b)
            if d > 250 {
                let parts = Int((d / 200).rounded(.up))
                for m in 1..<parts { out.append(ring[i] + (b - ring[i]) * (Double(m) / Double(parts))) }
            }
        }
        if out.count < 6 { out = stride(from: 0, to: n, by: max(n / 8, 1)).map { ring[$0] } }
        return out
    }

    /// Indices kept by Douglas–Peucker (first and last always), in order.
    static func douglasPeucker(_ p: [SIMD2<Double>], _ eps: Double) -> [Int] {
        guard p.count > 2 else { return Array(p.indices) }
        var keep = [Bool](repeating: false, count: p.count)
        keep[0] = true
        keep[p.count - 1] = true
        var stack = [(0, p.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            let u = p[a], v = p[b]
            var best = -1.0, at = a
            for i in (a + 1)..<b {
                let d = Self.segmentDistance(p[i], u, v)
                if d > best { best = d; at = i }
            }
            if best > eps {
                keep[at] = true
                stack.append((a, at))
                stack.append((at, b))
            }
        }
        return keep.indices.filter { keep[$0] }
    }

    static func segmentDistance(_ q: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let ab = b - a
        let l2 = simd_length_squared(ab)
        guard l2 > 1e-12 else { return simd_distance(q, a) }
        let t = min(max(simd_dot(q - a, ab) / l2, 0), 1)
        return simd_distance(q, a + ab * t)
    }

    /// Where the lap should start: the track's own start; for a road ridden there and back, a little way out along it
    /// (so the lap doesn't begin on the turn).
    func startIndex() -> Int {
        guard bothWays, fromTrack.first == true else { return 0 }
        let k = Int(min(250, length * 0.04) / TrackAnalysis.step)
        return min(max(k, 4), points.count - 1)
    }

    /// The tightest real bend (metres of radius) round the loop, ignoring turns back on itself, for `tightestBend`:
    /// 8 to 16 m.
    func tightestBend() -> Double {
        let n = points.count
        guard n > 10 else { return 16 }
        var tight = Double.infinity
        for i in 0..<n {
            let a = points[(i - 2 + n) % n], b = points[i], c = points[(i + 2) % n]
            let ab = simd_distance(a, b), bc = simd_distance(b, c), ca = simd_distance(c, a)
            guard ab > 1, bc > 1, ca > 4 else { continue }   // a turn straight back isn't a bend
            let cross = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
            guard cross > 1e-6 else { continue }
            tight = min(tight, ab * bc * ca / (2 * cross))
        }
        return min(max(tight.rounded(), 8), 16)
    }
}

/// Points on a grid of cells, for "what's near here" over long tracks.
struct SpatialIndex: Sendable {
    let points: [SIMD2<Double>]
    let cell: Double
    private let grid: [SIMD2<Int32>: [Int]]

    init(_ points: [SIMD2<Double>], cell: Double) {
        self.points = points
        self.cell = cell
        var g: [SIMD2<Int32>: [Int]] = [:]
        for (i, p) in points.enumerated() { g[Self.key(p, cell), default: []].append(i) }
        grid = g
    }

    static func key(_ p: SIMD2<Double>, _ cell: Double) -> SIMD2<Int32> {
        SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)))
    }

    /// Every point within `r` metres.
    func within(_ q: SIMD2<Double>, _ r: Double) -> [Int] {
        let k = Self.key(q, cell)
        let reach = Int32((r / cell).rounded(.up))
        var out: [Int] = []
        for dy in -reach...reach {
            for dx in -reach...reach {
                for i in grid[k &+ SIMD2(dx, dy)] ?? [] where simd_distance_squared(points[i], q) <= r * r { out.append(i) }
            }
        }
        return out
    }

    /// The nearest point within `r` metres (r ≤ cell) that passes `filter`.
    func nearest(_ q: SIMD2<Double>, within r: Double, where filter: (Int) -> Bool = { _ in true }) -> Int? {
        let k = Self.key(q, cell)
        var best: (d: Double, i: Int)?
        let reach = Int32((r / cell).rounded(.up))
        for dy in -reach...reach {
            for dx in -reach...reach {
                for i in grid[k &+ SIMD2(dx, dy)] ?? [] where filter(i) {
                    let d = simd_distance(points[i], q)
                    if d <= r, best == nil || d < best!.d { best = (d, i) }
                }
            }
        }
        return best?.i
    }
}

/// Something that stops a map being made, said so the maker knows what to do.
struct MapMakerError: Error, CustomStringConvertible, Sendable, Equatable {
    var description: String
    init(_ s: String) { description = s }
}
