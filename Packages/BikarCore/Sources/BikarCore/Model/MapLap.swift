#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
#if canImport(simd)
import simd
#endif

/// A set map's lap: a fixed length and profile built from the map's `legs`, identical on every device and
/// for every rider, so multiplayer riders share one road. Laps repeat forever; forks are chosen afresh each lap.
///
/// Positions on a lap are `(line, s)`: `line` -1 is the main road (0 ≤ s < length), otherwise it's the id
/// of the fork whose alternative road you're on (0 ≤ s < altLength).
public struct MapLap: Sendable {
    public let design: RouteDesign
    /// One lap as a course (its `request.isLap` is set, so the world wraps it into a circuit).
    public let course: Course
    public let length: Double
    public let forks: [CourseFork]
    /// For each fork, the lap with that fork's alternative taken.
    public let altCourses: [Int: Course]
    /// The lap's roads and their profiles: where every course on this map gets its heights and gradients.
    public let road: LapRoad
    public let segments: [RaceSegment]
    /// Hash of everything that affects riding (lengths, gradients, forks, banners): riders only race
    /// others whose hash matches.
    public let physicsHash: String
    /// The drawn road (unit box), for headings.
    public let drawn: (pts: [SIMD2<Double>], cum: [Double])

    /// Bump when the way laps are built changes (anything that would move a gradient or a banner).
    /// 2: races split by category (race IDs include it). 3: one road profile (`RoadProfile`): the lap is smoothed as a
    /// loop, so the gradients either side of the start line change; a fork's other road meets the main road's height.
    public static let rulesVersion = 3
    /// The reference rider used for estimated times and pace partners.
    public static let referenceMass = 84.0

    private static let cache = LockedBox<[String: MapLap]>([:])

    public static func of(_ design: RouteDesign) -> MapLap {
        if let hit = cache.withLock({ $0[design.id] }) { return hit }
        let lap = MapLap(design: design)
        cache.withLock { $0[design.id] = lap }
        return lap
    }

    public static func of(index: Int) -> MapLap? { MapLibrary.find(index: index).map(of) }

    /// The real street at a distance along the lap (true-scale maps only).
    public func roadName(at s: Double) -> String? {
        guard length > 0 else { return nil }
        return design.roadName(atFraction: s / length)
    }

    private init(design: RouteDesign) {
        self.design = design
        let main = design.polyline()
        self.drawn = main
        let drawn = main.cum.last ?? 1
        var legs = design.legs.isEmpty ? [Leg.flat(8000)] : design.legs
        // True-scale maps take their length from the drawn road; the legs stretch to fit it.
        if let mpu = design.metresPerUnit {
            let target = (drawn * mpu / 10).rounded() * 10
            let sum = legs.reduce(0) { $0 + $1.metres }
            legs = legs.map { var l = $0; l.metres *= target / sum; return l }
        }
        legs = Self.close(legs)
        let total = legs.reduce(0) { $0 + $1.metres }
        self.length = total

        // Cut the legs at every fork's junctions so each fork starts and ends on a segment boundary.
        var cuts = Set<Double>()
        for s in design.splits { cuts.insert((s.u0 * total).rounded()); cuts.insert((s.u1 * total).rounded()) }
        var segs: [Segment] = []
        var at = 0.0
        for leg in legs {
            var pieces: [Double] = [at]
            for c in cuts.sorted() where c > at + 1 && c < at + leg.metres - 1 { pieces.append(c) }
            pieces.append(at + leg.metres)
            for i in 0..<(pieces.count - 1) {
                segs.append(Self.segment(leg, length: pieces[i + 1] - pieces[i], first: i == 0))
            }
            at += leg.metres
        }

        var starts: [Double] = []
        var acc = 0.0
        for s in segs { starts.append(acc); acc += s.length }

        // A climb none of whose legs has a name is called by the street it's on (half way up, or else at the top; never
        // a tunnel's name), so every climb is announced by name, never just "Climb". Done here, from the map's own
        // streets, so a map read from a file names its climbs the same; every course on the map copies these labels.
        if !design.streets.isEmpty {
            var i = 0
            while i < segs.count {
                guard segs[i].kind == .climb else { i += 1; continue }
                var j = i
                while j < segs.count && segs[j].kind == .climb { j += 1 }
                if segs[i..<j].allSatisfy({ $0.label == nil }) {
                    let a = starts[i], b = starts[j - 1] + segs[j - 1].length
                    segs[i].label = [(a + b) / 2, b - 20, a + 20].lazy.compactMap { d -> String? in
                        guard let name = design.roadName(atFraction: d / total), !name.contains("Tunnel") else { return nil }
                        return name
                    }.first
                }
                i = j
            }
        }

        var forks: [CourseFork] = []
        for split in design.splits {
            let a0 = (split.u0 * total).rounded(), b0 = (split.u1 * total).rounded()
            guard let a = starts.firstIndex(where: { abs($0 - a0) < 1.5 }),
                  let b = starts.firstIndex(where: { abs($0 - b0) < 1.5 }), b > a else { continue }
            let mainSegs = Array(segs[a..<b])
            let mainLength = starts[b] - starts[a]
            let rise = mainSegs.reduce(0) { $0 + $1.grade / 100 * $1.length }
            let ascent = mainSegs.reduce(0) { $0 + max($1.grade, 0) / 100 * $1.length }
            let hilly = ascent > 25
            let branch = design.branch(split, main: main)
            var branchLen = 0.0
            for i in 1..<branch.count { branchLen += simd_distance(branch[i], branch[i - 1]) }
            let altLength = ((branchLen * total / drawn) / 10).rounded() * 10
            let alt = split.altLegs.isEmpty
                ? Self.alternative(length: max(altLength, 400), rise: rise, hills: !hilly, seed: design.index * 31 + forks.count)
                : Self.designed(split.altLegs, rise: rise)
            // Designed roads are called by their names; made-up ones by their character.
            let altHilly = alt.reduce(0) { $0 + max($1.grade, 0) / 100 * $1.length } > 25
            let mainTitle = split.altLegs.isEmpty ? (hilly ? "HILLS" : "FLATS") : (design.roadName(atFraction: split.u0 + 0.002) ?? (hilly ? "HILLS" : "FLATS")).uppercased()
            let altTitle = split.altLegs.isEmpty ? (hilly ? "FLATS" : "HILLS") : (split.altName ?? (altHilly ? "HILLS" : "FLATS")).uppercased()
            let p0 = RouteDesign.point(main, at: split.u0), p1 = RouteDesign.point(main, at: min(split.u0 + 0.01, 1))
            let dir = p1 - p0
            let v = (split.alt.first ?? RouteDesign.point(main, at: (split.u0 + split.u1) / 2)) - p0
            let cross = dir.x * v.y - dir.y * v.x
            forks.append(CourseFork(
                id: forks.count, start: starts[a], baseStart: starts[a], mainLength: mainLength,
                altSegments: alt, altLength: alt.reduce(0) { $0 + $1.length },
                mainTitle: mainTitle, altTitle: altTitle,
                mainClimbs: Self.climbs(mainSegs), altClimbs: Self.climbs(alt),
                mainAscent: ascent, altAscent: alt.reduce(0) { $0 + max($1.grade, 0) / 100 * $1.length },
                altSide: cross > 0 ? 1 : -1, tookAlt: nil, u0: split.u0, u1: split.u1))
        }

        // The roads' profiles: the lap is a loop (the road before the start line is the end of the lap), and each fork's
        // other road leaves the main road and rejoins it at its height there.
        let runs = segs.map { RoadProfile.Run(length: $0.length, grade: $0.grade) }
        let mainProfile = RoadProfile(runs, loop: true)
        var branches: [Int: RoadProfile] = [:]
        for f in forks {
            branches[f.id] = RoadProfile.branch(f.altSegments.map { RoadProfile.Run(length: $0.length, grade: $0.grade) },
                                                main: runs, profile: mainProfile, start: f.start, rejoin: f.start + f.mainLength)
        }
        let road = LapRoad(length: total, main: mainProfile, branches: branches, forkCount: forks.count)
        self.road = road

        let req = CourseRequest(type: design.suits.first ?? .rolling, durationMin: 0, intensity: .moderate,
                                seed: UInt64(design.index) &* 7919 &+ 17, mapID: design.id, isLap: true)
        let km = tr("\(Format.number(total / 1000, decimals: 1)) km", comment: "A distance in kilometres: %@ is the number (12.5).")
        let course = Course(name: design.name, subtitle: tr("Lap · \(km)", comment: "A map's lap and its length (8.2 km). Short."),
                            request: req, segments: segs, forks: forks, road: road)
        self.course = course
        self.forks = forks
        var alts: [Int: Course] = [:]
        for f in forks { alts[f.id] = course.resolving(f.id, alt: true) }
        altCourses = alts
        segments = course.raceSegments

        var h = "v\(Self.rulesVersion)|\(design.id)|"
        for s in segs { h += String(format: "%.2f,%.3f;", s.length, s.grade) }
        for f in forks {
            h += String(format: "f%.2f,%.2f:", f.start, f.mainLength)
            for s in f.altSegments { h += String(format: "%.2f,%.3f;", s.length, s.grade) }
        }
        for s in segments { h += "\(s.kind.rawValue)\(Int(s.start))-\(Int(s.end));" }
        for w in design.wind { h += String(format: "w%.3f-%.3f@%.1f/%.0f;", w.u0, w.u1, w.speed, w.fromDeg) }
        physicsHash = Data(h.utf8).sha256().prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Building

    /// Makes the lap come back to the height it started at, by tilting the flat legs a touch.
    private static func close(_ input: [Leg]) -> [Leg] {
        var legs = input
        let rise = legs.reduce(0) { $0 + $1.grade / 100 * $1.metres }
        let flats = legs.indices.filter { abs(legs[$0].grade) < 1.5 && legs[$0].kind == .road }
        let flatLength = flats.reduce(0) { $0 + legs[$1].metres }
        if flatLength > 0 {
            let g = -rise / flatLength * 100
            for i in flats { legs[i].grade += g }
        } else if let i = legs.indices.max(by: { legs[$0].metres < legs[$1].metres }) {
            legs[i].grade -= rise / legs[i].metres * 100
        }
        return legs
    }

    private static func segment(_ leg: Leg, length: Double, first: Bool) -> Segment {
        let kind: Segment.Kind
        var pct = CourseGenerator.pctForGrade(leg.grade)
        switch leg.kind {
        case .sprint:
            kind = .effort
            pct = 1.3
        case .road:
            kind = leg.grade > 1.5 ? .climb : (leg.grade < -1.5 ? .descent : .flat)
        }
        let v = Physics.steadySpeed(power: 250 * pct, grade: leg.grade, mass: referenceMass)
        return Segment(kind: kind, length: length, grade: leg.grade, targetPct: pct, estDuration: length / max(v, 0.5),
                       label: first ? leg.name : (leg.kind == .road && leg.grade > 1.5 ? leg.name : nil))
    }

    /// The other road at a fork: hills where the main road is flat, or flats where it climbs, with the same
    /// net rise so the two meet again at the same height.
    private static func alternative(length: Double, rise: Double, hills: Bool, seed: Int) -> [Segment] {
        var legs: [Leg]
        if hills {
            let climb = length * 0.36
            let g = 5.5 + Double(seed % 3) * 0.6
            legs = [.flat(length * 0.12), .up(climb, g, "The Shortcut"), .flat(length * 0.08), .down(length * 0.32, g * climb / (length * 0.32))]
            legs.append(.flat(length - legs.reduce(0) { $0 + $1.metres }))
        } else {
            legs = [.flat(length * 0.5), .flat(length * 0.5)]
        }
        // Match the main road's net rise across the flat stretches.
        let have = legs.reduce(0) { $0 + $1.grade / 100 * $1.metres }
        let flats = legs.indices.filter { abs(legs[$0].grade) < 1.5 }
        let flatLength = flats.reduce(0) { $0 + legs[$1].metres }
        if flatLength > 0 { for i in flats { legs[i].grade += (rise - have) / flatLength * 100 } }
        return legs.map { segment($0, length: $0.metres, first: true) }
    }

    /// A designed alternative (its own legs), its flats tilted a touch so it meets the main road at the same height.
    private static func designed(_ legs: [Leg], rise: Double) -> [Segment] {
        var legs = legs
        let have = legs.reduce(0) { $0 + $1.grade / 100 * $1.metres }
        let flats = legs.indices.filter { abs(legs[$0].grade) < 1.5 && legs[$0].kind == .road }
        let flatLength = flats.reduce(0) { $0 + legs[$1].metres }
        if flatLength > 0 {
            for i in flats { legs[i].grade += (rise - have) / flatLength * 100 }
        } else if let i = legs.indices.max(by: { legs[$0].metres < legs[$1].metres }) {
            legs[i].grade += (rise - have) / legs[i].metres * 100
        }
        return legs.map { segment($0, length: $0.metres, first: true) }
    }

    private static func climbs(_ segs: [Segment]) -> Int {
        var n = 0, run = 0.0, rise = 0.0
        func close() { if run >= 250 && rise / run >= 0.025 { n += 1 }; run = 0; rise = 0 }
        for s in segs {
            if s.grade > 1.5 { run += s.length; rise += s.grade / 100 * s.length } else { close() }
        }
        close()
        return n
    }

    // MARK: Positions

    public func lineLength(_ line: Int) -> Double {
        line < 0 ? length : (forks.first { $0.id == line }?.altLength ?? length)
    }

    /// Gradient at a position, from the road's profile (what you see is what you ride, and what a solo ride rides).
    public func grade(line: Int, s: Double) -> Double {
        if line >= 0, let f = forks.first(where: { $0.id == line }) {
            return road.profile(line).grade(at: s.clamped(0, f.altLength))
        }
        return road.main.grade(at: s)
    }

    /// Where a position is on the main road's scale: alternatives map proportionally onto the stretch they replace.
    public func mainEquivalent(line: Int, s: Double) -> Double {
        if line >= 0, let f = forks.first(where: { $0.id == line }) {
            return f.start + (s / max(f.altLength, 1)).clamped(0, 1) * f.mainLength
        }
        return s
    }

    /// Direction of travel on the map at a lap position (unit vector, map north = -y).
    public func heading(at s: Double) -> SIMD2<Double> {
        let u = (s / length).truncatingRemainder(dividingBy: 1)
        let a = RouteDesign.point(drawn, at: max(u - 0.002, 0)), b = RouteDesign.point(drawn, at: min(u + 0.002, 1))
        let d = b - a
        let l = simd_length(d)
        return l > 1e-9 ? d / l : SIMD2(0, -1)
    }

    /// Wind along the road at a lap position: the speed of the crosswind, and its sign (+ from the right).
    public func crosswind(at s: Double, heading: SIMD2<Double>) -> Double {
        let u = s / length
        for w in design.wind where u >= w.u0 && u <= w.u1 {
            let a = w.fromDeg * .pi / 180
            let from = SIMD2(sin(a), -cos(a))
            let right = SIMD2(-heading.y, heading.x)
            return w.speed * simd_dot(from, right)
        }
        return 0
    }

    /// Moves a rider `ds` metres along the lap, taking the alternative at forks listed in `alt`.
    /// Returns the new position and whether the lap line was crossed.
    public func advance(line: Int, s: Double, by ds: Double, alt: Set<Int>) -> (line: Int, s: Double, lapped: Bool) {
        let pos = s + ds
        if line >= 0, let f = forks.first(where: { $0.id == line }) {
            guard pos >= f.altLength else { return (line, pos, false) }
            // Off the alternative and back onto the main road where it rejoins.
            let rejoin = f.start + f.mainLength
            return onMain(from: rejoin, to: rejoin + (pos - f.altLength), alt: alt)
        }
        return onMain(from: s, to: pos, alt: alt)
    }

    private func onMain(from prev: Double, to pos: Double, alt: Set<Int>) -> (line: Int, s: Double, lapped: Bool) {
        var prev = prev, pos = pos, lapped = false
        if pos >= length {
            lapped = true
            prev -= length
            pos -= length
        }
        for f in forks where alt.contains(f.id) && prev < f.start && pos >= f.start {
            return (f.id, pos - f.start, lapped)
        }
        return (-1, pos, lapped)
    }
}

/// A tiny lock-protected box, for caches shared across threads.
public final class LockedBox<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    public init(_ v: Value) { value = v }
    public func withLock<T>(_ f: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return f(&value)
    }
}
