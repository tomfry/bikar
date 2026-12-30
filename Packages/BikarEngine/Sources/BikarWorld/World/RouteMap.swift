import Foundation
import simd
import BikarCore

/// One road on the map: its position and height every 5 m along its length.
extension RouteMap {
    /// Heights along a line with the stretches that run side by side (within 12 m, far apart along the line) brought
    /// to their shared mean, easing in as the two come together.
    ///
    /// Two kinds of meeting: the two directions of one street (an out-and-back, like Cedars Road on the Clapham loop)
    /// run parallel, and are levelled however far apart their heights are, because the course's profile for each
    /// direction is fitted separately and can disagree by metres, which would draw one carriageway as a wall beside and
    /// over the other. A crossing (one road over or under the other at an angle) is only levelled when it's already
    /// within 2.5 m, so a real bridge over the route keeps its height.
    static func levelled(_ xz: [SIMD2<Float>], _ h: [Float]) -> [Float] {
        let n = min(xz.count, h.count)
        guard n > 2 else { return h }
        let cell: Float = 12
        var grid: [SIMD2<Int32>: [Int]] = [:]
        func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down))) }
        for i in 0..<n { grid[key(xz[i]), default: []].append(i) }
        let apart = Int(150 / RoutePolyline.step)
        // The line's direction at each point, over ±10 m.
        let dir: [SIMD2<Float>] = (0..<n).map { i in
            let d = xz[min(i + 2, n - 1)] - xz[max(i - 2, 0)]
            let l = simd_length(d)
            return l > 0.001 ? d / l : SIMD2(1, 0)
        }
        var out = h
        for _ in 0..<2 {
            let from = out
            for i in 0..<n {
                let k = key(xz[i])
                var best: (d: Float, j: Int)?
                for dj in -1...1 {
                    for di in -1...1 {
                        for j in grid[k &+ SIMD2(Int32(di), Int32(dj))] ?? [] where abs(j - i) > apart && abs(j - i) < n - apart {
                            let d = simd_distance(xz[i], xz[j])
                            let parallel = abs(simd_dot(dir[i], dir[j])) > 0.9
                            if d < 12, abs(from[i] - from[j]) < (parallel ? 15 : 2.5), best == nil || d < best!.d { best = (d, j) }
                        }
                    }
                }
                guard let best else { continue }
                let t = min(max((12 - best.d) / 5, 0), 1)
                let w = t * t * (3 - 2 * t)
                out[i] = from[i] + ((from[i] + from[best.j]) / 2 - from[i]) * w
            }
        }
        return out
    }
}

public struct RoutePolyline: Sendable {
    public static let step = 5.0
    public let xz: [SIMD2<Float>]
    public let h: [Float]
    public let length: Double
    /// A lap whose end is its start: its direction there is the same from either side, so the road's last piece meets its
    /// first square on (each looking only its own way, they'd leave a wedge of the ground open across the start line).
    public private(set) var closed = false

    public var count: Int { xz.count }

    mutating func close() { closed = length > 20 && simd_distance(position(0), position(length)) < 0.5 }

    @inline(__always) private func at(_ s: Double) -> (Int, Float) {
        let x = (s / Self.step).clamped(0, Double(count - 1))
        let i = min(Int(x), count - 2)
        return (i, Float(x - Double(i)))
    }

    /// On a smooth curve through the points (straight from one to the next, a 16 m hairpin would be a few flat pieces,
    /// its edge a row of corners and its riders turning in jerks). Each point's direction is its neighbours'; the first
    /// point's is its own piece's, and the last piece, which runs on past the road's end, is straight.
    public func position(_ s: Double) -> SIMD2<Float> {
        let (i, f) = at(s)
        let a = xz[i], b = xz[i + 1], d = b - a, last = count - 2
        guard i < last else { return a + d * f }
        let ma = i > 0 ? (b - xz[i - 1]) / 2 : d, mb = i + 1 < last ? (xz[i + 2] - a) / 2 : xz[i + 2] - b
        // Hermite, as the straight piece and how far the curve leaves it.
        let k = f * (1 - f)
        return a + d * f + ((ma - d) * (1 - f) - (mb - d) * f) * k
    }

    /// How far the curve leaves the straight line between points `i` and `i + 1`, about its middle.
    func bow(_ i: Int) -> Float {
        guard i < count - 2 else { return 0 }
        return simd_distance(position((Double(i) + 0.5) * Self.step), (xz[i] + xz[i + 1]) / 2)
    }

    public func height(_ s: Double) -> Float {
        let (i, f) = at(s)
        return h[i] + (h[i + 1] - h[i]) * f
    }

    public func point(_ s: Double) -> SIMD3<Float> {
        let p = position(s)
        return SIMD3(p.x, height(s), p.y)
    }

    /// Unit direction of travel on the ground.
    public func direction(_ s: Double) -> SIMD2<Float> {
        func at(_ x: Double) -> SIMD2<Float> { position(closed ? (x < 0 ? x + length : x > length ? x - length : x) : x) }
        let d = at(s + 3) - at(s - 3)
        let l = simd_length(d)
        return l > 1e-4 ? d / l : SIMD2(0, -1)
    }

    /// Unit vector to the rider's right.
    public func right(_ s: Double) -> SIMD2<Float> {
        let d = direction(s)
        return SIMD2(-d.y, d.x)
    }
}

/// The course laid out on a map. Most courses are circuits that come back to where they started;
/// mountain and time-trial roads run point to point. Forks split off as their own roads and rejoin.
public struct RouteMap: Sendable {
    static let exaggeration = 2.2
    /// How many times taller than true the 3D world's hills are drawn on a real-scale map (every map): the roads, the
    /// ground, lakes, hills and the snowline, scaled up from sea level, while buildings, trees and riders keep their
    /// own size. It's only the look: riding (gradients, speed, the profile, Strava and every figure) stays true. Drawn
    /// true, a real 6% street looks all but flat on a screen. `-bikar-relief <n>` (1–3) overrides it, for comparisons;
    /// a world can be built at another (`WorldModel(course:choice:relief:)`: 1 for some of the tests' proofs).
    /// What's baked to the drawn ground (London's bridges, Velora's life proof) is baked at this relief, and
    /// `BikarTests/Fixtures/models-proved.json`'s `relief` says which: change this, and bake those again.
    public static let relief: Double = LaunchFlags.value("-bikar-relief").flatMap(Double.init).map { min(max($0, 1), 3) } ?? 2.0
    public static let halfWidth: Float = 5

    public let main: RoutePolyline
    public let branches: [Int: RoutePolyline]
    public let isLoop: Bool
    let lo: SIMD2<Float>
    let hi: SIMD2<Float>
    public let minHeight: Float
    public let maxHeight: Float
    public var crossings: [Crossing] = []
    /// A lap of a set map: distances past the end come round to the start again.
    public var wraps = false
    /// How many forks one lap has; a course of several laps numbers its copies on from there.
    public var lapForkCount = 0
    /// The map's own lap forks (ids 0..<lapForkCount, lap distances), for junctions the course has no copy of.
    var lapForkTemplates: [CourseFork] = []
    /// Roads of the wider map that this course doesn't ride (Velora's other routes): drawn and carved like any
    /// road, but no one rides them. Ids 1000 and up in the road index.
    public var extras: [RoutePolyline] = []
    /// The country's bounds, when they reach beyond the course's roads (the whole island).
    var worldLo: SIMD2<Float>?
    var worldHi: SIMD2<Float>?
    /// Map box → world: world xz = unit point × scale − centre.
    public var scale: Double = 1
    public var centre = SIMD2<Double>.zero
    /// A river through the map (true-scale maps), every 20 m, and its half width.
    public var river: [SIMD2<Float>] = []
    public var riverHalfWidth: Float = 0
    /// How many times taller than true its heights are drawn (`RouteMap.relief`, or what the world was built at).
    public var relief: Double = 1

    /// A point in the map's unit box, in world coordinates.
    public func world(_ unit: SIMD2<Double>) -> SIMD2<Float> {
        let p = unit * scale - centre
        return SIMD2(Float(p.x), Float(p.y))
    }

    /// Every road, the main one first (id -1), then each fork's alternative by fork id, then the map's other roads.
    /// The lap and its forks' other roads.
    var ridden: [RoutePolyline] { [main] + branches.sorted { $0.key < $1.key }.map(\.value) }

    public var lines: [(id: Int, line: RoutePolyline)] {
        [(-1, main)] + branches.keys.sorted().map { ($0, branches[$0]!) } + extras.enumerated().map { (1000 + $0.offset, $0.element) }
    }

    /// The bounds the terrain should cover: the course's roads, or the whole island when there is one.
    public var boundsLo: SIMD2<Float> { worldLo.map { simd_min($0, lo) } ?? lo }
    public var boundsHi: SIMD2<Float> { worldHi.map { simd_max($0, hi) } ?? hi }

    /// One fork per junction on the map, placed on the first lap (its id is the branch's key). A lap course may
    /// have dropped some copies (a junction in the warm-up), so each junction is taken from whichever lap has it.
    public func lapForks(of course: Course) -> [CourseFork] {
        guard wraps, lapForkCount > 0, main.length > 0 else { return course.forks }
        var out: [CourseFork] = []
        for j in 0..<lapForkCount {
            if var f = course.forks.first(where: { $0.id % lapForkCount == j }) {
                let lap = (f.baseStart / main.length).rounded(.down)
                f.id = j
                f.start = f.baseStart - lap * main.length
                f.baseStart = f.start
                out.append(f)
            } else if let t = lapForkTemplates.first(where: { $0.id == j }) {
                out.append(t)
            }
        }
        return out
    }

    public func line(_ id: Int) -> RoutePolyline {
        if id < 0 { return main }
        if id >= 1000 { return id - 1000 < extras.count ? extras[id - 1000] : main }
        let key = lapForkCount > 0 ? id % lapForkCount : id
        return branches[key] ?? main
    }

    /// Which road, and how far along it, a course distance is, given the choices made so far. On a lap, each
    /// lap is the road's length plus whatever the alternatives taken in it added.
    public func place(_ d: Double, in course: Course) -> (line: Int, s: Double) {
        // A course on a lap road places itself (the same answer as below, from tables: the physics uses it too).
        if wraps, let road = course.road, abs(road.length - main.length) < 0.5 { return course.place(d) }
        // Usually already in order: then no sort (this runs several times a frame for every rider).
        var inOrder = true
        if course.forks.count > 1 {
            for i in 1..<course.forks.count where course.forks[i - 1].baseStart > course.forks[i].baseStart { inOrder = false; break }
        }
        let forks = inOrder ? course.forks : course.forks.sorted(by: { $0.baseStart < $1.baseStart })
        var d = d
        var lap = 0
        if wraps, main.length > 0 {
            var lapStart = 0.0
            while lap < 10_000 {
                var lapLen = main.length
                for f in forks where f.baseStart >= Double(lap) * main.length && f.baseStart < Double(lap + 1) * main.length && f.tookAlt == true {
                    lapLen += f.altLength - f.mainLength
                }
                if d < lapStart + lapLen { break }
                lapStart += lapLen
                lap += 1
            }
            d -= lapStart
        }
        let base = Double(lap) * (wraps ? main.length : 0)
        var shift = 0.0
        for f in forks {
            let fs = f.baseStart - base
            guard fs >= 0, !wraps || fs < main.length else { continue }
            if d < fs + shift { return (-1, d - shift) }
            if f.tookAlt == true {
                if d < fs + shift + f.altLength { return (f.id, d - fs - shift) }
                shift += f.altLength - f.mainLength
            }
        }
        return (-1, d - shift)
    }

    /// Behind the start line, and past a road's end, the road runs straight on. (Stopped at its end, a road has no way of its
    /// own there, and the camera, which looks along it, swung. Nor is it a lap's last metres, before its first lap: some
    /// come back to their line from another road.)
    func point(_ d: Double, in course: Course) -> SIMD3<Float> {
        if d < 0 {
            let from = main.point(0)
            return from + Self.way(from, main.point(1)) * Float(d)
        }
        let p = place(d, in: course), road = line(p.line)
        if !wraps, p.line < 0, road.length > 1, p.s > road.length {
            let to = road.point(road.length)
            return to + Self.way(road.point(road.length - 1), to) * Float(p.s - road.length)
        }
        return road.point(p.s)
    }

    private static func way(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        let d = b - a, l = simd_length(d)
        return l > 1e-4 ? d / l : SIMD3(0, 0, -1)
    }

    /// Position plus forward (following the slope) and right vectors.
    public func frame(_ d: Double, in course: Course) -> (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>) {
        let p = point(d, in: course)
        var f = point(d + 2.5, in: course) - point(d - 2.5, in: course)
        if simd_length(f) < 1e-4 { f = SIMD3(0, 0, -1) }
        f = simd_normalize(f)
        var r = SIMD3<Float>(-f.z, 0, f.x)
        r = simd_length(r) > 1e-4 ? simd_normalize(r) : SIMD3(1, 0, 0)
        return (p, f, r)
    }

    /// Position, forward and right at `s` metres along a road (-1 main, else a fork's alternative). On a lap
    /// the main road wraps; an alternative runs out onto the main road at its ends.
    public func frame(line id: Int, s: Double) -> (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>) {
        func pt(_ x: Double) -> SIMD3<Float> {
            let l = line(id)
            var v = x
            if id < 0 && wraps && l.length > 0 {
                v = v.truncatingRemainder(dividingBy: l.length)
                if v < 0 { v += l.length }
            }
            return l.point(v)
        }
        let p = pt(s)
        var f = pt(s + 2.5) - pt(s - 2.5)
        if simd_length(f) < 1e-4 { f = SIMD3(0, 0, -1) }
        f = simd_normalize(f)
        var r = SIMD3<Float>(-f.z, 0, f.x)
        r = simd_length(r) > 1e-4 ? simd_normalize(r) : SIMD3(1, 0, 0)
        return (p, f, r)
    }

    /// The way someone `lane` metres right of a road's middle goes, from the road's frames a little behind them (`back`), at
    /// them (`here`) and a little ahead (`on`): the road's own way, at the slope of their own path. On the inside of a bend
    /// they climb the same height in less road, so theirs is steeper (the middle's slope would sink a wheel in the
    /// road).
    public typealias Frame = (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>)
    public static func forward(lane: Float, back: Frame, here: Frame, on: Frame) -> SIMD3<Float> {
        let d = (on.pos + on.right * lane) - (back.pos + back.right * lane), f = here.forward
        let run = simd_length(SIMD2(d.x, d.z))
        guard run > 0.05 else { return f }
        return simd_normalize(SIMD3(f.x, d.y / run * simd_length(SIMD2(f.x, f.z)), f.z))
    }

    static func height(_ course: Course, _ d: Double, exaggeration: Double = exaggeration, above: Double = 0) -> Float {
        Float((course.elevation(at: d) - course.elevation(at: 0)) * exaggeration + above)
    }

    /// Where the road crosses itself: the lower road passes under a bridge carrying the higher one.
    public struct Crossing: Sendable {
        public var point: SIMD2<Float>
        var lowS: Double
        public var highS: Double
        var lowHeight: Float
        var highHeight: Float
        public var isBridge: Bool { highHeight - lowHeight > 4.5 }
        var drop: Float { highHeight - lowHeight }
        /// How far from the crossing the ground stays down at the lower road's level: a tall crossing needs
        /// a long viaduct, and the ground under it slopes up to meet the upper road beyond its ends.
        public var groundReach: Float { (drop * 1.6).clamped(42, 320) }
        /// Half the length of the deck the upper road rides on.
        public var deckHalf: Float { max(groundReach * 0.9, 24) }
    }

    // MARK: Layout

    /// Lays the course out on its designed map. The main road is the map's spline scaled to the course's
    /// length, warped a touch so each fork's junctions land exactly on the map's split points; each
    /// alternative follows the branch the map draws, with the course's distances spread along it.
    public static func build(base: Course, design: RouteDesign, relief: Double = RouteMap.relief) -> RouteMap {
        let main = design.polyline()
        let mainDesignLen = max(main.cum.last ?? 1, 1e-9)
        // A true-scale map lays out one lap at its real length, with real heights; the course rides it as laps,
        // and only the first lap's forks are laid out (later laps reuse them by id).
        let trueScale = design.isTrueScale
        let lapModel = trueScale ? MapLap.of(design) : nil
        let lapLength = lapModel?.length ?? base.totalLength
        // On a lap map the forks (and the heights) come from the map's own lap, whatever the workout kept.
        let forks = lapModel?.forks ?? base.forks.sorted { $0.start < $1.start }
        let heightCourse = lapModel?.course ?? base
        let k = lapLength / mainDesignLen
        // Real heights, drawn `relief` times taller from sea level (the map's other heights are scaled the same way:
        // TerrainWorld's roads, lakes and grid, WorldModel's hills).
        let exaggeration = trueScale ? relief : Self.exaggeration
        let above = trueScale ? design.startHeight * relief : 0

        // Course distance → map fraction, piecewise through the fork junctions.
        var anchors: [(d: Double, u: Double)] = [(0, 0)]
        for f in forks where f.u1 > f.u0 && !trueScale {
            let rejoin = f.start + f.mainLength
            if f.start > anchors.last!.d + 1 && f.u0 > anchors.last!.u + 0.001 && rejoin < base.totalLength - 1 {
                anchors.append((f.start, f.u0))
                anchors.append((rejoin, f.u1))
            }
        }
        anchors.append((lapLength, 1))
        func warp(_ d: Double) -> Double {
            var i = 0
            while i < anchors.count - 2 && d > anchors[i + 1].d { i += 1 }
            let a = anchors[i], b = anchors[i + 1]
            let f = ((d - a.d) / max(b.d - a.d, 1e-9)).clamped(0, 1)
            return a.u + (b.u - a.u) * f
        }

        // Dense points along the map with their course distances (the inverse of the warp), then resampled
        // every 5 m. The last sample sits past the end, so interpolating at the exact end lands on it.
        func unwarp(_ u: Double) -> Double {
            var i = 0
            while i < anchors.count - 2 && u > anchors[i + 1].u { i += 1 }
            let a = anchors[i], b = anchors[i + 1]
            let f = ((u - a.u) / max(b.u - a.u, 1e-9)).clamped(0, 1)
            return a.d + (b.d - a.d) * f
        }
        let denseTotal = main.cum.last ?? 1
        var mainRaw: [SIMD2<Double>] = []
        var mainDist: [Double] = []
        for (i, p) in main.pts.enumerated() {
            mainRaw.append(p * k)
            mainDist.append(unwarp(main.cum[i] / denseTotal))
        }
        var centre = SIMD2<Double>.zero
        for p in mainRaw { centre += p }
        centre /= Double(max(mainRaw.count, 1))
        // Every corner ridable: a road no tighter than this anywhere (the map's `tightestBend`; real streets turn tighter
        // than country roads).
        let minRadius = Float(design.tightestBend ?? (design.streets.isEmpty ? 16 : 10))
        // (A course that rides its streets both ways turns back in the street itself, its two ways lying on each other.)
        let hairpins = !design.oneRoadBothWays
        let mainXZ = roundCorners(resample(mainRaw, mainDist, total: lapLength, centre: centre), minRadius: minRadius, hairpins: hairpins)
        var mainH = (0..<mainXZ.count).map { height(heightCourse, min(Double($0) * RoutePolyline.step, lapLength), exaggeration: exaggeration, above: above) }
        // A real street ridden both ways is one road: where the route runs alongside itself, both passes take the
        // same height, or one pass's tarmac lies a few centimetres over the other's lane and its riders ride sunk in it.
        if design.oneRoadBothWays { mainH = Self.levelled(mainXZ, mainH) }
        var mainLine = RoutePolyline(xz: mainXZ, h: mainH, length: lapLength)
        if design.isLoop, Self.levelCrossings(mainLine, &mainH) { mainLine = RoutePolyline(xz: mainXZ, h: mainH, length: lapLength) }

        var branches: [Int: RoutePolyline] = [:]
        for (i, f) in forks.enumerated() where i < design.splits.count {
            guard let split = design.splits.first(where: { abs($0.u0 - f.u0) < 1e-9 && abs($0.u1 - f.u1) < 1e-9 }) else { continue }
            var pts = design.branch(split, main: main).map { $0 * k }
            // Pin the ends to where the main road actually is at the junctions.
            if let first = pts.first, let lastP = pts.last {
                let a = SIMD2(Double(mainLine.position(f.start).x), Double(mainLine.position(f.start).y)) + centre
                let b = SIMD2(Double(mainLine.position(f.start + f.mainLength).x), Double(mainLine.position(f.start + f.mainLength).y)) + centre
                let n = pts.count
                for j in pts.indices {
                    let t = Double(j) / Double(max(n - 1, 1))
                    pts[j] += (a - first) * (1 - t) + (b - lastP) * t
                }
            }
            var cum = [0.0]
            for j in 1..<pts.count { cum.append(cum[j - 1] + simd_distance(pts[j], pts[j - 1])) }
            let total = max(cum.last ?? 1, 1e-6)
            let dist = cum.map { $0 / total * f.altLength }
            var xz = resample(pts, dist, total: f.altLength, centre: centre)
            // Leave and rejoin the main road along it, then turn (a branch drawn to leave at 130° would otherwise turn
            // on the spot at the junction), and round the branch's own corners.
            xz = easeOntoMain(xz, main: mainLine, start: f.start, rejoin: f.start + f.mainLength, length: f.altLength, minRadius: minRadius,
                              hairpins: hairpins)
            let alt = lapModel?.altCourses[f.id] ?? base.resolving(f.id, alt: true)
            var h = (0..<xz.count).map { height(alt, f.start + min(Double($0) * RoutePolyline.step, f.altLength), exaggeration: exaggeration, above: above) }
            // Profile smoothing differs a touch either side of a junction: ease the branch onto the main road.
            let e0 = mainLine.height(f.start) - h[0], e1 = mainLine.height(f.start + f.mainLength) - h[h.count - 1]
            for j in h.indices {
                let sd = min(Double(j) * RoutePolyline.step, f.altLength)
                h[j] += e0 * Float(1 - smooth01(sd / 150)) + e1 * Float(1 - smooth01((f.altLength - sd) / 150))
            }
            settle(&h, of: xz, onto: mainLine, start: f.start, rejoin: f.start + f.mainLength, length: f.altLength)
            branches[f.id] = RoutePolyline(xz: xz, h: h, length: f.altLength)
        }

        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = SIMD2<Float>(repeating: -.greatestFiniteMagnitude)
        var minH = Float.greatestFiniteMagnitude, maxH = -Float.greatestFiniteMagnitude
        for line in [mainLine] + Array(branches.values) {
            for p in line.xz { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            for hh in line.h { minH = min(minH, hh); maxH = max(maxH, hh) }
        }
        if base.request.isLap || trueScale { mainLine.close() }
        var map = RouteMap(main: mainLine, branches: branches, isLoop: design.isLoop, lo: lo, hi: hi, minHeight: minH, maxHeight: maxH,
                           crossings: findCrossings(mainLine))
        map.wraps = base.request.isLap || trueScale
        map.lapForkCount = forks.count
        map.lapForkTemplates = trueScale ? forks : []
        map.scale = k
        map.centre = centre
        map.relief = trueScale ? relief : 1
        if design.river.count >= 2 {
            let pts = design.catmullRomOpen(design.river).map { map.world($0) }
            var dense: [SIMD2<Float>] = []
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                let n = max(1, Int(simd_distance(a, b) / 20))
                for j in 0..<n { dense.append(a + (b - a) * Float(j) / Float(n)) }
            }
            if let last = pts.last { dense.append(last) }
            map.river = dense
            map.riverHalfWidth = Float(design.riverWidth / 2)
        }
        return map
    }

    /// Where the lap crosses itself on the level, both passes at the height between them: the two are a metre or so apart by
    /// the lap's own profile, no bridge, and one would be drawn as a step across the other. It eases out over 80 m
    /// either way.
    static func levelCrossings(_ line: RoutePolyline, _ h: inout [Float]) -> Bool {
        // Its two ends, where they leave the start line by the same side: one road there, at the height between them.
        var seam = false
        let last = Int(line.length / RoutePolyline.step)
        var k = 1
        while k < min(last / 4, 40), simd_distance(line.xz[k], line.xz[last - k]) < 2 * halfWidth + 1 { k += 1 }
        if k > 2 {
            seam = true
            let off = (0..<k).map { (h[last - $0] - h[$0]) / 2 }
            for i in 0..<min(k + 16, last / 2) {
                let o = i < k ? off[i] : off[k - 1] * Float(1 - smooth01(Double(i - k + 1) / 16))
                h[i] += o
                h[last - i] -= o
            }
            for i in (last + 1)..<max(h.count, last + 1) { h[i] = h[last] }
        }
        var level = findCrossings(line)
        // And where its start line stands on a road it rides again further round.
        let start = line.position(0), n = Int(line.length / RoutePolyline.step)
        if let i = (0..<n).filter({ let s = Double($0) * RoutePolyline.step; return s > 60 && line.length - s > 60 })
            .min(by: { simd_distance_squared(line.xz[$0], start) < simd_distance_squared(line.xz[$1], start) }), simd_distance(line.xz[i], start) < 2 * halfWidth {
            let s = Double(i) * RoutePolyline.step, a = line.h[0], b = line.h[i]
            level.append(a <= b ? Crossing(point: start, lowS: 0, highS: s, lowHeight: a, highHeight: b)
                                : Crossing(point: start, lowS: s, highS: 0, lowHeight: b, highHeight: a))
        }
        level = level.filter { $0.drop > 0.02 && $0.drop < 2.5 }
        for c in level {
            for (at, off) in [(c.lowS, c.drop / 2), (c.highS, -c.drop / 2)] {
                for i in h.indices {
                    var d = abs(Double(i) * RoutePolyline.step - at)
                    d = min(d, abs(line.length - d))
                    if d < 80 { h[i] += off * Float(1 - smooth01(max(d - 10, 0) / 70)) }
                }
            }
        }
        // Where it turns a corner on its start line, level through it.
        if simd_dot(simd_normalize(line.position(1.5) - start), simd_normalize(line.position(line.length) - line.position(line.length - 1.5))) < 0.9 {
            seam = true
            RoadsLevelled.flatEnds(&h, last: last)
        }
        return seam || !level.isEmpty
    }

    /// Self-intersections of the main road, sampled every 30 m.
    static func findCrossings(_ line: RoutePolyline) -> [Crossing] {
        let step = 30.0
        let n = Int(line.length / step)
        guard n > 8 else { return [] }
        let pts = (0...n).map { line.position(min(Double($0) * step, line.length)) }
        var out: [Crossing] = []
        for i in 0..<n {
            let a = pts[i], b = pts[i + 1]
            var j = i + 4
            while j < n {
                if !(i == 0 && j == n - 1) {
                    let c = pts[j], d = pts[j + 1]
                    if let t = Self.intersect(a, b, c, d) {
                        let sA = (Double(i) + Double(t.0)) * step, sB = (Double(j) + Double(t.1)) * step
                        let hA = line.height(sA), hB = line.height(sB)
                        let p = a + (b - a) * t.0
                        // One crossing per place: an endpoint hit can register on two neighbouring segments.
                        if out.contains(where: { simd_distance($0.point, p) < 40 }) { j += 1; continue }
                        out.append(hA <= hB ? Crossing(point: p, lowS: sA, highS: sB, lowHeight: hA, highHeight: hB)
                                            : Crossing(point: p, lowS: sB, highS: sA, lowHeight: hB, highHeight: hA))
                    }
                }
                j += 1
            }
        }
        return out
    }

    private static func intersect(_ p: SIMD2<Float>, _ p2: SIMD2<Float>, _ q: SIMD2<Float>, _ q2: SIMD2<Float>) -> (Float, Float)? {
        let r = p2 - p, s = q2 - q
        let denom = r.x * s.y - r.y * s.x
        guard abs(denom) > 1e-6 else { return nil }
        let qp = q - p
        let t = (qp.x * s.y - qp.y * s.x) / denom
        let u = (qp.x * r.y - qp.y * r.x) / denom
        guard t >= -0.002, t <= 1.002, u >= -0.002, u <= 1.002 else { return nil }
        return (t.clamped(0, 1), u.clamped(0, 1))
    }

    /// Resamples a dense polyline (with course distances) every 5 m. The final sample is extrapolated
    /// past the end along the last stretch, so `position(total)` interpolates to the exact end point.
    private static func resample(_ pts: [SIMD2<Double>], _ dist: [Double], total: Double, centre: SIMD2<Double>) -> [SIMD2<Float>] {
        let count = Int(ceil(total / RoutePolyline.step)) + 1
        var out: [SIMD2<Float>] = []
        out.reserveCapacity(count)
        var k = 0
        for j in 0..<count {
            let s = Double(j) * RoutePolyline.step
            while k < dist.count - 2 && dist[k + 1] < s { k += 1 }
            let span = max(dist[k + 1] - dist[k], 1e-9)
            let f = (s - dist[k]) / span
            // Within the data, interpolate; past the end, continue the last 20 m's direction.
            let p: SIMD2<Double>
            if f <= 1 {
                p = pts[k] + (pts[k + 1] - pts[k]) * max(f, 0)
            } else {
                var back = dist.count - 1
                while back > 0 && dist.last! - dist[back] < 20 { back -= 1 }
                let dir = (pts.last! - pts[back]) / max(dist.last! - dist[back], 1e-9)
                p = pts.last! + dir * (s - dist.last!)
            }
            out.append(SIMD2(Float(p.x - centre.x), Float(p.y - centre.y)))
        }
        return out
    }

    // MARK: Ridable corners

    /// Radius of the circle through three points (infinite when they're in a line).
    @inline(__always) static func circleRadius(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        let cross = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
        return cross < 1e-6 ? .infinity : simd_distance(a, b) * simd_distance(b, c) * simd_distance(c, a) / (2 * cross)
    }

    /// Makes every corner of a road (points every 5 m) ridable: nowhere tighter than `minRadius`, and a road that
    /// doubles back on itself (a turn at a dead end) opens into a loop of that radius instead of reversing on the spot.
    /// Only the drawn road moves: the points keep their course distances, so rides, banners and multiplayer positions
    /// are unchanged. The first `pinHead` and last `pinTail` points stay put (a loop's start, a junction). `hairpins`: a
    /// hairpin drawn too tight opens where it stands (`openHairpins`).
    static func roundCorners(_ input: [SIMD2<Float>], minRadius R: Float, pinHead: Int = 3, pinTail: Int = 3,
                             hairpins: Bool = true) -> [SIMD2<Float>] {
        var p = input
        let n = p.count
        guard n > 16 else { return p }
        let lo = min(pinHead, n - 1), hi = max(n - 1 - pinTail, lo)
        func movable(_ i: Int) -> Bool { i >= lo && i <= hi }

        if hairpins { openHairpins(&p, minRadius: R, from: lo, to: hi) }

        // 1. Reversals: the two legs part either side of the old line and meet round a half circle.
        var i = lo + 3
        while i <= hi - 3 {
            let din = p[i] - p[i - 3], dout = p[i + 3] - p[i]
            guard simd_length(din) > 1, simd_length(dout) > 1, simd_dot(simd_normalize(din), simd_normalize(dout)) < -0.85 else { i += 1; continue }
            // The sharpest point nearby is the apex.
            var apex = i, best: Float = 2
            for j in max(lo + 1, i - 3)...min(hi - 1, i + 3) {
                let a = p[j] - p[j - 1], b = p[j + 1] - p[j]
                guard simd_length(a) > 1e-3, simd_length(b) > 1e-3 else { continue }
                let d = simd_dot(simd_normalize(a), simd_normalize(b))
                if d < best { best = d; apex = j }
            }
            let along = simd_normalize(p[apex] - p[max(apex - 3, 0)])
            let left = SIMD2(-along.y, along.x)
            let K = min(Int(ceil(4 * R / 5)), apex - lo, hi - apex)
            guard K >= 3 else { i += 1; continue }
            // The new shape, densely: out along the first leg (easing left), round the end, back along the second.
            var path: [SIMD2<Float>] = []
            for k in stride(from: K, through: 1, by: -1) {
                let t = Float(k) / Float(K), w = 1 - t * t * (3 - 2 * t)
                path.append(p[apex - k] + left * (R * w))
            }
            let c = p[apex]
            for m in 0...12 {
                let a = Float(m) / 12 * .pi
                path.append(c + left * (R * cos(a)) + along * (R * sin(a)))
            }
            for k in 1...K {
                let t = Float(k) / Float(K), w = 1 - t * t * (3 - 2 * t)
                path.append(p[apex + k] - left * (R * w))
            }
            let placed = spread(path, count: 2 * K + 1)
            for k in 0..<placed.count { p[apex - K + k] = placed[k] }
            i = apex + K + 1
        }

        // 2. Corners: ease each point that sits on too tight a curve towards its neighbours, a little at a time, until
        // the curve is at least `R` everywhere (the corner moves inside, as a rider's line does).
        var tight = Array(repeating: false, count: n)
        // A road can also turn back in a straight line (three points in a row, the middle one beyond the others), which a
        // circle through them doesn't show: so the turn from step to step and over 10 m is checked too.
        let stepTurn = cos(Float(RoutePolyline.step) / (0.8 * R)), wideTurn = cos(2 * Float(RoutePolyline.step) / R)
        func turnsTooHard(_ j: Int) -> Bool {
            let a = p[j] - p[j - 1], b = p[j + 1] - p[j], a2 = p[j] - p[j - 2], b2 = p[j + 2] - p[j]
            guard simd_length(a) > 1e-3, simd_length(b) > 1e-3, simd_length(a2) > 1e-3, simd_length(b2) > 1e-3 else { return false }
            return simd_dot(simd_normalize(a), simd_normalize(b)) < stepTurn || simd_dot(simd_normalize(a2), simd_normalize(b2)) < wideTurn
        }
        for pass in 0..<2 {
            for _ in 0..<2000 {
                var any = false
                for j in max(lo - 1, 2)...min(hi + 1, n - 3) {
                    // Over 10 m either side, and step to step (so no zigzag hides inside a smooth-looking curve).
                    guard circleRadius(p[j - 2], p[j], p[j + 2]) < R || circleRadius(p[j - 1], p[j], p[j + 1]) < R * 0.8 || turnsTooHard(j)
                    else { continue }
                    any = true
                    tight[j] = true
                    if movable(j) {
                        for (k, wgt) in [(j, Float(0.5)), (j - 1, 0.25), (j + 1, 0.25)] where movable(k) && k > 0 && k < n - 1 {
                            p[k] += ((p[k - 1] + p[k + 1]) * 0.5 - p[k]) * wgt
                        }
                    } else if movable(j + 1) {
                        // A fixed point (a junction): the free side carries straight on from it, then turns.
                        p[j + 1] += (p[j] * 2 - p[j - 1] - p[j + 1]) * 0.25
                    } else if movable(j - 1) {
                        p[j - 1] += (p[j] * 2 - p[j + 1] - p[j - 1]) * 0.25
                    }
                }
                if !any { break }
            }
            // 3. Even spacing again where points moved, so 5 m of riding is still about 5 m of road.
            var j = lo
            while j <= hi {
                guard simd_distance(p[j], input[j]) > 0.02 || tight[j] else { j += 1; continue }
                var e = j
                while e < hi && (simd_distance(p[e + 1], input[e + 1]) > 0.02 || tight[e + 1]) { e += 1 }
                let a = max(j - 6, lo), b = min(e + 6, hi)
                if b - a >= 2 {
                    let placed = spread(Array(p[a...b]), count: b - a + 1)
                    for k in 0..<placed.count { p[a + k] = placed[k] }
                }
                j = e + 1
            }
            if pass == 0 { tight = Array(repeating: false, count: n) }
        }
        return p
    }

    /// Opens each hairpin whose legs are drawn too close for a bend of radius `R` between them: the legs part, no more
    /// than they must, and a half circle joins them, its far side where the drawn tip was. Easing the points alone
    /// (`roundCorners`' last step) can only pull the tip back until the legs are far enough apart, which on a mountain road
    /// drawn with its legs 12 m apart is a hundred metres short of the bend, off the shelf its ground is graded to.
    static func openHairpins(_ p: inout [SIMD2<Float>], minRadius R: Float, from lo: Int, to hi: Int) {
        // A little wider than it must be, so the easing after finds nothing to do; how many points of each leg move, and
        // how far back the legs' distance apart is judged.
        let radius = R * 1.15
        let K = Int(ceil(5.5 * R / Float(RoutePolyline.step))), judged = Int(ceil(4 * R / Float(RoutePolyline.step)))
        func unit(_ v: SIMD2<Float>) -> SIMD2<Float> { let l = simd_length(v); return l > 1e-6 ? v / l : .zero }
        var i = lo + 11
        while i <= hi - 11 {
            // Too tight here, and turning back on itself (by 140° or more) over no more than 40 m either side.
            let tight = circleRadius(p[i - 1], p[i], p[i + 1]) < 0.7 * R || circleRadius(p[i - 2], p[i], p[i + 2]) < 0.7 * R
                || simd_dot(unit(p[i] - p[i - 3]), unit(p[i + 3] - p[i])) < -0.85
            guard tight else { i += 1; continue }
            var ways: (into: SIMD2<Float>, out: SIMD2<Float>)?
            for m in 3...8 {
                let u = unit(p[i - m] - p[i - m - 3]), v = unit(p[i + m + 3] - p[i + m])
                if simd_dot(u, v) < -0.766 { ways = (u, v); break }
            }
            guard let ways else { i += 1; continue }
            // The way the hairpin points, and its tip.
            let ahead = unit(ways.into - ways.out)
            var apex = i
            for j in max(lo + 1, i - 8)...min(hi - 1, i + 8) where simd_dot(p[j], ahead) > simd_dot(p[apex], ahead) { apex = j }
            guard apex - lo >= K, hi - apex >= K, simd_distance(p[apex - judged], p[apex + judged]) < 3.2 * R else { i += 1; continue }
            // To the side the road comes in on.
            var side = SIMD2(-ahead.y, ahead.x)
            if simd_dot(p[apex - judged] - p[apex + judged], side) < 0 { side = -side }
            let middle = (p[apex - 3] + p[apex + 3]) / 2
            let centre = middle + ahead * (simd_dot(p[apex] - middle, ahead) - radius)
            /// A leg's point moved out to clear the bend, less the further back it is; nil once past the bend's middle.
            func leg(_ q: SIMD2<Float>, _ side: SIMD2<Float>) -> SIMD2<Float>? {
                let r = q - centre
                let back = -simd_dot(r, ahead)
                guard back > 0 else { return nil }
                let t = min(back / (4.5 * R), 1)
                return q + side * (max(0, radius - simd_dot(r, side)) * (1 - t * t * (3 - 2 * t)))
            }
            var path: [SIMD2<Float>] = [], out: [SIMD2<Float>] = []
            for k in stride(from: K, to: 0, by: -1) { if let q = leg(p[apex - k], side) { path.append(q) } else { break } }
            for m in 0...12 {
                let a = Float(m) / 12 * .pi
                path.append(centre + side * (radius * cos(a)) + ahead * (radius * sin(a)))
            }
            for k in stride(from: K, to: 0, by: -1) { if let q = leg(p[apex + k], -side) { out.append(q) } else { break } }
            path += out.reversed()
            let placed = spread(path, count: 2 * K + 1)
            for k in placed.indices { p[apex - K + k] = placed[k] }
            i = apex + K + 1
        }
    }

    /// `count` points evenly spaced along a path, from its first point to its last.
    static func spread(_ path: [SIMD2<Float>], count: Int) -> [SIMD2<Float>] {
        guard path.count >= 2, count >= 2 else { return path }
        var cum: [Float] = [0]
        for k in 1..<path.count { cum.append(cum[k - 1] + simd_distance(path[k], path[k - 1])) }
        let total = cum[cum.count - 1]
        var out: [SIMD2<Float>] = []
        out.reserveCapacity(count)
        var seg = 0
        for k in 0..<count {
            let target = total * Float(k) / Float(count - 1)
            while seg < path.count - 2 && cum[seg + 1] < target { seg += 1 }
            let span = max(cum[seg + 1] - cum[seg], 1e-6)
            let f = min(max((target - cum[seg]) / span, 0), 1)
            out.append(path[seg] + (path[seg + 1] - path[seg]) * f)
        }
        return out
    }

    /// A fork's branch leaves the main road along it and turns away, and comes back onto it the same way: over the
    /// first and last stretch it eases from the main road's line onto its own, so there's no turn on the spot at a
    /// junction. The junction points themselves stay exactly on the main road.
    static func easeOntoMain(_ xz: [SIMD2<Float>], main: RoutePolyline, start: Double, rejoin: Double, length: Double,
                             minRadius R: Float, hairpins: Bool = true) -> [SIMD2<Float>] {
        var p = xz
        let n = p.count
        guard n > 8 else { return p }
        // Long enough for a branch drawn heading back the way you came to swing round in a loop of its own.
        let ease = min(Int(ceil(7 * R / Float(RoutePolyline.step))), n / 3)
        let mainLength = main.length
        func onMain(_ s: Double) -> SIMD2<Float> { main.position(s.clamped(0, mainLength)) }
        // Each point eases towards the main road at the same distance from the junction (the last point sits a little
        // past the branch's end, so its partner is a little past the rejoin).
        for k in 0...ease {
            let t = Float(k) / Float(ease), w = t * t * (3 - 2 * t)
            let d = Double(k) * RoutePolyline.step
            p[k] = onMain(start + d) * (1 - w) + p[k] * w
            let back = length - Double(n - 1 - k) * RoutePolyline.step
            p[n - 1 - k] = onMain(rejoin - back) * (1 - w) + p[n - 1 - k] * w
        }
        // Rounded with 30 m of the main road either side (fixed), so the bend through each junction counts too.
        let m = 6
        let past = Double(n - 1) * RoutePolyline.step - length
        let before = (1...m).reversed().map { onMain(start - Double($0) * RoutePolyline.step) }
        let after = (1...m).map { onMain(rejoin + past + Double($0) * RoutePolyline.step) }
        let round = roundCorners(before + p + after, minRadius: R, pinHead: m + 1, pinTail: m + 1, hairpins: hairpins)
        var out = Array(round[m..<(m + n)])
        // It leaves the main road once, to the side it's going: rounding its bend could swing it a metre or two out over the
        // other edge first, or out and back in again before it turned. Up to the last place it's still as good as on the
        // main road, it peels away from it evenly.
        func peel(_ index: (Int) -> Int, _ along: (Int) -> Double) {
            func foot(_ k: Int) -> SIMD2<Float> { main.position(nearest(main, out[index(k)], around: along(k))) }
            var last = 0
            for k in 1...min(ease + 6, n / 2) where simd_distance(out[index(k)], foot(k)) < 2 { last = k }
            // (Not so far that it then turns tighter than a road may: one leaving at a sharp angle bends away sooner.)
            let feet = (0...last).map { foot($0) }
            while last > 1 {
                let off = out[index(last)] - feet[last]
                var to = out
                for k in 1..<last {
                    let t = Float(k) / Float(last)
                    to[index(k)] = feet[k] + off * (t * t * t)
                }
                func bends(_ line: [SIMD2<Float>]) -> Float {
                    (2...min(last + 2, n - 3)).map { radius(line[index($0 - 2)], line[index($0)], line[index($0 + 2)]) }.min() ?? .infinity
                }
                if bends(to) >= min(0.95 * R, bends(out)) { out = to; return }
                last -= 1
            }
        }
        peel({ $0 }, { start + Double($0) * RoutePolyline.step })
        peel({ n - 1 - $0 }, { rejoin + past - Double($0) * RoutePolyline.step })
        return out
    }

    /// The radius of the circle through three points (infinite when they're in a line).
    static func radius(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        let cross = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
        return cross < 1e-6 ? .infinity : simd_distance(a, b) * simd_distance(b, c) * simd_distance(c, a) / (2 * cross)
    }

    /// How far along `main` is nearest `p`, looking within 40 m of `s`.
    static func nearest(_ main: RoutePolyline, _ p: SIMD2<Float>, around s: Double) -> Double {
        var best = (d: Float.greatestFiniteMagnitude, s: s.clamped(0, main.length))
        func look(_ from: Double, _ to: Double, _ step: Double) {
            var x = from
            while x <= to {
                let at = x.clamped(0, main.length), d = simd_distance(main.position(at), p)
                if d < best.d { best = (d, at) }
                x += step
            }
        }
        look(s - 40, s + 40, 2)
        look(best.s - 2, best.s + 2, 0.25)
        return best.s
    }

    /// A branch's heights where it's still on the main road, or beside it with their edges touching, are the main road's
    /// there: the two climb at gradients of their own from the junction on, and would stand up to half a metre apart
    /// where they part. Beyond, the difference eases out over 60 m.
    static func settle(_ h: inout [Float], of xz: [SIMD2<Float>], onto main: RoutePolyline, start: Double, rejoin: Double, length: Double) {
        let n = h.count, reach = 2 * halfWidth + 1, ease = 60.0
        guard n > 8 else { return }
        let past = Double(n - 1) * RoutePolyline.step - length
        for (index, along) in [({ $0 }, { start + Double($0) * RoutePolyline.step }),
                               ({ n - 1 - $0 }, { rejoin + past - Double($0) * RoutePolyline.step })] as [((Int) -> Int, (Int) -> Double)] {
            var off: Float = 0, last = 0
            for k in 0..<(n / 2) {
                let i = index(k), s = nearest(main, xz[i], around: along(k))
                guard simd_distance(main.position(s), xz[i]) < reach else { break }
                off = main.height(s) - h[i]
                h[i] += off
                last = k
            }
            for k in (last + 1)..<max(n / 2, last + 1) {
                h[index(k)] += off * Float(1 - smooth01(Double(k - last) * RoutePolyline.step / ease))
            }
        }
    }

    /// Pushes a stretch of road sideways in a smooth plateau until it is `target` metres long.
    private static func bend(_ pts: [SIMD2<Double>], _ normals: [SIMD2<Double>], side: Double, target: Double) -> [SIMD2<Double>] {
        let n = pts.count
        let us = (0..<n).map { Double($0) / Double(n - 1) }
        func s5(_ x: Double) -> Double { let t = x.clamped(0, 1); return t * t * t * (t * (t * 6 - 15) + 10) }
        let shape = us.map { s5($0 / 0.3) * s5((1 - $0) / 0.3) }
        func make(_ h: Double) -> [SIMD2<Double>] { (0..<n).map { pts[$0] + normals[$0] * (side * h * shape[$0]) } }
        func length(_ a: [SIMD2<Double>]) -> Double {
            var l = 0.0
            for i in 1..<a.count { l += simd_distance(a[i], a[i - 1]) }
            return l
        }
        let chord = length(pts)
        var lo = 0.0, hi = 0.0
        var found = false
        var prev = 0.0
        for k in 1...48 {
            let h = chord * 0.9 * Double(k) / 48
            if length(make(h)) >= target { lo = prev; hi = h; found = true; break }
            prev = h
        }
        guard found else { return make(chord * 0.9) }
        for _ in 0..<30 {
            let mid = (lo + hi) / 2
            if length(make(mid)) < target { lo = mid } else { hi = mid }
        }
        return make(hi)
    }

    /// The underlying road shape from a turning function: a circuit closes on itself, a point-to-point
    /// road meanders across the map. Curves stay gentle enough (radius > ~400 m) for a racing road.
    static func baseCurve(length total: Double, loop: Bool, seed: UInt64, ds: Double) -> [SIMD2<Double>] {
        var rng = SeededRNG(seed: seed &* 0x9E37_79B9 &+ 0x51)
        let n = max(8, Int((total / ds).rounded()))
        let step = total / Double(n)
        func phi() -> Double { Double.random(in: 0...(2 * .pi), using: &rng) }
        var terms: [(a: Double, k: Double, p: Double)] = []
        if loop {
            terms.append((Double.random(in: 0.12...0.3, using: &rng), 2, phi()))
            terms.append((Double.random(in: 0.04...0.14, using: &rng), 3, phi()))
            terms.append((0.2, max(3, (total / 1400).rounded()), phi()))
            terms.append((0.07, max(5, (total / 640).rounded()), phi()))
        } else {
            terms.append((0.55, 0.85, phi()))
            terms.append((0.2, total / 1400, phi()))
            terms.append((0.07, total / 640, phi()))
        }
        let offset = terms.reduce(0) { $0 + $1.a * sin($1.p) }
        func theta(_ u: Double) -> Double {
            var t = loop ? 2 * .pi * u : 0
            for term in terms { t += term.a * sin(2 * .pi * term.k * u + term.p) }
            return t - offset
        }
        var pts = [SIMD2<Double>](repeating: .zero, count: n + 1)
        for i in 0..<n {
            let th = theta((Double(i) + 0.5) / Double(n))
            pts[i + 1] = pts[i] + SIMD2(sin(th), -cos(th)) * step
        }
        if loop {
            let err = pts[n]
            for i in 0...n { pts[i] -= err * (Double(i) / Double(n)) }
        }
        return pts
    }
}
