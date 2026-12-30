import Foundation
#if canImport(simd)
import simd
#endif

/// Builds a course as timed blocks (what the session should feel like), then turns each block into
/// road distance using the physics at target power, so a "4 minute climb" takes about 4 minutes in ERG.
public enum CourseGenerator {
    public struct Block {
        public var kind: Segment.Kind
        public var duration: Double
        public var grade: Double
        public var pct: Double
        public var label: String? = nil
        public var rep: Int? = nil
        public var repCount: Int? = nil
    }

    /// Target power for the terrain: flat is endurance, climbs climb the zones, descents recover.
    public static func pctForGrade(_ g: Double) -> Double {
        interpolate(g, [(-6, 0.48), (-3, 0.52), (-1, 0.60), (0, 0.70), (1, 0.74), (2, 0.80),
                        (3, 0.85), (4, 0.89), (5, 0.93), (6, 0.97), (7, 1.00), (8, 1.03), (10, 1.06)])
    }

    /// Interval efforts are drawn as ramps whose steepness matches the intensity.
    public static func gradeForPct(_ p: Double) -> Double {
        interpolate(p, [(0.45, -2.0), (0.55, -1.5), (0.65, -0.5), (0.75, 0.5), (0.85, 3.0),
                        (0.9, 4.0), (1.0, 5.5), (1.1, 7.0), (1.2, 8.5), (1.5, 11)])
    }

    public static func make(_ req: CourseRequest, ftp: Double, mass: Double) -> Course {
        if let plan = req.solo, !req.isLap { return makeSolo(req, plan: plan, ftp: ftp, mass: mass) }
        var rng = SeededRNG(seed: req.seed &* 31 &+ UInt64(CourseType.allCases.firstIndex(of: req.type) ?? 0) &* 1_000_003
                            &+ UInt64(IntervalStyle.allCases.firstIndex(of: req.intervalStyle) ?? 0))
        let total = Double(max(req.durationMin, 15)) * 60
        let warm: Double = total >= 2400 ? 480 : 300
        let cool: Double = total >= 2400 ? 300 : 180
        let main = total - warm - cool

        var blocks: [Block] = []
        let wuSteps: [(Double, Double)] = [(0.50, 0.0), (0.57, 0.3), (0.63, 0.5), (0.69, 0.6)]
        for (pct, grade) in wuSteps {
            blocks.append(Block(kind: .warmup, duration: warm / 4, grade: grade, pct: pct, label: "Neutral roll-out"))
        }

        var name = ""
        var subtitle = ""
        var mainBlocks: [Block]
        switch req.type {
        case .flat:
            mainBlocks = flat(main, &rng)
            name = pick(["Saltmarsh", "Fenland", "Brightwater", "Longmere", "Polder", "Causeway", "Sandbank", "Reedbed"], &rng)
                + " " + pick(["Flats", "Straight", "Levels", "Run"], &rng)
            subtitle = "Flat · tempo surges"
        case .rolling:
            mainBlocks = rolling(main, &rng)
            name = pick(["Chalk", "Hollow", "Briar", "Kestrel", "Thistle", "Wold", "Bramble", "Linnet"], &rng)
                + " " + pick(["Rollers", "Downs", "Ripples", "Switchback"], &rng)
            subtitle = "Rolling · short kickers"
        case .hilly:
            mainBlocks = hilly(main, &rng)
            name = "Tour of " + pick(["Ironridge", "Ashcombe", "Ravenmoor", "Carrick", "Stonebarrow", "Hawkspur", "Glenfarrow"], &rng)
            subtitle = "Hilly · repeated climbs"
        case .mountain:
            mainBlocks = mountain(main, &rng)
            name = pick(["Col de", "Passo", "Alto de", "Puerto de", "Montée de"], &rng) + " "
                + pick(["Brume", "Ventiera", "Sombra", "Cielo", "Fenestrelle", "Calma", "Ferro", "Nuvola"], &rng)
            subtitle = "Mountain · long climbs"
        case .timeTrial:
            mainBlocks = timeTrial(main, &rng)
            name = pick(["Race of Truth", "Against the Clock", "The Long Drag", "Chrono"], &rng) + ": "
                + pick(["Saltmarsh", "Causeway", "Polder", "Brightwater"], &rng)
            subtitle = "Time trial · steady sweet spot"
        case .crit:
            mainBlocks = crit(main, &rng)
            name = pick(["Neon", "Docklands", "Midnight", "Harbour", "Arcade"], &rng) + " " + pick(["Crit", "Circuit", "Criterium"], &rng)
            subtitle = "Crit · sprints every lap"
        case .hillRepeats:
            let (b, climb) = hillRepeats(main, &rng)
            mainBlocks = b
            name = climb
            subtitle = "Hill repeats · same climb, again"
        case .granFondo:
            mainBlocks = granFondo(main, &rng)
            name = "Gran Fondo " + pick(["Azzurra", "delle Nuvole", "Ferro", "del Sole", "Brezza"], &rng)
            subtitle = "Gran fondo · endurance, a bit of everything"
        case .recovery:
            mainBlocks = recovery(main, &rng)
            name = pick(["Café", "Bakery", "Canal", "Riverside"], &rng) + " " + pick(["Spin", "Loop", "Social"], &rng)
            subtitle = "Coffee ride · easy, chatty"
        case .intervals:
            let (b, label) = intervals(req.intervalStyle, main: main, scale: req.intensity.intervalScale)
            mainBlocks = b
            name = switch req.intervalStyle {
            case .sweetSpot: "The Honey Pot"
            case .threshold: "The Red Line"
            case .vo2: "The Furnace"
            case .overUnders: "The Seesaw"
            case .sprints: "Rocket Fuel"
            case .pyramid: "The Pyramid"
            case .tempo: "The Metronome"
            case .microBursts: "Pins and Needles"
            }
            subtitle = label
        }

        if req.type != .intervals {
            let scale = req.type == .recovery ? 1 : req.intensity.terrainScale
            mainBlocks = mainBlocks.map { var b = $0; b.pct = min(b.pct * scale, 1.25); return b }
        }
        blocks += mainBlocks
        blocks.append(Block(kind: .cooldown, duration: cool * 0.5, grade: -0.8, pct: 0.55, label: "Cool-down"))
        blocks.append(Block(kind: .cooldown, duration: cool * 0.5, grade: -0.3, pct: 0.45, label: "Cool-down"))

        let segments = blocks.map { toSegment($0, ftp: ftp, mass: mass) }
        if req.design.isTrueScale {
            return fitToLaps(name: name, subtitle: subtitle, req: req, segments: segments)
        }
        let forks = forkTypes.contains(req.type) ? makeForks(segments, req: req, ftp: ftp, mass: mass, &rng) : []
        return Course(name: name, subtitle: subtitle, request: req, segments: segments, forks: forks)
    }

    /// A true-scale map (Velora, London) is ridden as laps of its real road: the workout keeps its length and its
    /// power targets, and its gradients are replaced by the map's real profile (cut at every change of grade and
    /// at every junction), so the ground you see is the ground you ride. The ride may end part way round.
    public static func fitToLaps(name: String, subtitle: String, req: CourseRequest, segments input: [Segment]) -> Course {
        let lap = MapLap.of(req.design)
        let lapSegs = lap.course.segments
        let lapStarts = lap.course.starts
        var out: [Segment] = []
        var at = 0.0
        guard lap.length > 1, !lapSegs.isEmpty else {
            return Course(name: name, subtitle: subtitle, request: req, segments: input, forks: [])
        }
        for s in input {
            var remaining = s.length
            var pos = at
            var first = true
            // Every pass cuts at least 5 cm, and nothing can take more than a few thousand pieces.
            while remaining > 1e-3, out.count < 20_000 {
                var m = pos.truncatingRemainder(dividingBy: lap.length)
                if m < 0 { m += lap.length }
                // A hair before the lap line counts as the lap line, so the next piece starts the next lap.
                if lap.length - m < 0.05 { m = 0; pos = (pos / lap.length).rounded() * lap.length }
                // The lap segment we're in: the first whose end is clearly ahead of us.
                var i = 0
                while i + 1 < lapStarts.count && lapStarts[i + 1] <= m + 1e-4 { i += 1 }
                let end = i + 1 < lapStarts.count ? lapStarts[i + 1] : lap.length
                let piece = max(min(remaining, end - m), min(remaining, 0.05))
                var ns = s
                ns.length = piece
                ns.grade = lapSegs[i].grade
                ns.estDuration = s.estDuration * piece / s.length
                if !first { ns.label = nil }
                if [.flat, .climb, .descent].contains(ns.kind) {
                    ns.kind = ns.grade > 1.5 ? .climb : (ns.grade < -1.5 ? .descent : .flat)
                }
                out.append(ns)
                remaining -= piece
                pos += piece
                first = false
            }
            at += s.length
        }
        let total = at
        let laps = total / lap.length
        // The lap's forks, once per lap within the race: each lap you choose afresh. Ids count on, so each
        // copy is its own fork; the world finds the road by id modulo the lap's fork count.
        let probe = Course(name: name, subtitle: subtitle, request: req, segments: out, forks: [], road: lap.road)
        var forks: [CourseFork] = []
        let m = lap.forks.count
        for k in 0...Int(laps.rounded(.up)) {
            for f in lap.forks {
                var c = f
                c.id = k * m + f.id
                c.start = f.start + Double(k) * lap.length
                c.baseStart = c.start
                c.tookAlt = nil
                guard c.start > probe.raceStart + 1, c.start + c.mainLength < probe.raceFinish - 1 else { continue }
                // The workout's intent carries onto the other road: its power targets are the main road's average.
                let mainPct = segmentsAverage(out, from: c.start, length: f.mainLength)
                c.altSegments = c.altSegments.map { var s = $0; s.targetPct = mainPct; return s }
                forks.append(c)
            }
        }
        let km = String(format: "%.1f", lap.length / 1000)
        let lapsText = abs(laps - 1) < 0.05 ? "1 lap" : String(format: "%.1f laps", laps)
        let sub = "\(subtitle) · \(lapsText) of \(km) km"
        return Course(name: name, subtitle: sub, request: req, segments: out, forks: forks, road: lap.road)
    }

    /// Length-weighted average power target over a stretch of segments.
    private static func segmentsAverage(_ segs: [Segment], from start: Double, length: Double) -> Double {
        var at = 0.0, sum = 0.0, weight = 0.0
        for s in segs {
            let a = max(at, start), b = min(at + s.length, start + length)
            if b > a { sum += s.targetPct * (b - a); weight += b - a }
            at += s.length
            if at > start + length { break }
        }
        return weight > 0 ? sum / weight : 0.7
    }

    private static func toSegment(_ b: Block, ftp: Double, mass: Double) -> Segment {
        let watts = max(ftp * b.pct, 40)
        let v = Physics.steadySpeed(power: watts, grade: b.grade, mass: mass)
        return Segment(kind: b.kind, length: max(v * b.duration, 15), grade: b.grade, targetPct: b.pct,
                       estDuration: b.duration, label: b.label, rep: b.rep, repCount: b.repCount)
    }

    // MARK: Forks

    public static let forkTypes: Set<CourseType> = [.flat, .rolling, .hilly, .granFondo]

    /// Puts a fork at each split the map designs: the main road is the course as planned over that stretch,
    /// the alternative is a road of the opposite character (flats where the plan has hills, hills where it's
    /// flat), sized to the branch the map draws. Both climb or drop by the same amount overall.
    private static func makeForks(_ segs: [Segment], req: CourseRequest, ftp: Double, mass: Double, _ rng: inout SeededRNG) -> [CourseFork] {
        let design = req.design
        guard !design.splits.isEmpty else { return [] }
        var starts: [Double] = []
        var acc = 0.0
        for s in segs { starts.append(acc); acc += s.length }
        guard let warm = segs.lastIndex(where: { $0.kind == .warmup }),
              let last = segs.firstIndex(where: { $0.kind == .cooldown }) else { return [] }
        let first = warm + 1
        guard first < last else { return [] }
        let raceStart = starts[first], raceEnd = starts[last]
        let scale = req.intensity.terrainScale
        let main = design.polyline()
        let mainDesignLen = main.cum.last ?? 1

        var forks: [CourseFork] = []
        for split in design.splits {
            let targetStart = split.u0 * acc, targetEnd = split.u1 * acc
            // Snap to segment boundaries, keeping clear of the start and finish, and never splitting a climb.
            guard let a = ((first + 1)..<last).first(where: { i in
                starts[i] >= targetStart && starts[i] - raceStart >= 900 && (segs[i].kind != .climb || segs[i - 1].kind != .climb)
            }) else { continue }
            guard let b = ((a + 1)...last).last(where: { j in starts[j] <= targetEnd && segs[j - 1].kind != .climb }),
                  b > a, raceEnd - starts[b] >= 1400, starts[b] - starts[a] >= 800 else { continue }

            let mainSegs = Array(segs[a..<b])
            let mainLength = starts[b] - starts[a]
            let duration = mainSegs.reduce(0) { $0 + $1.estDuration }
            let rise = mainSegs.reduce(0) { $0 + $1.grade / 100 * $1.length }
            let ascent = mainSegs.reduce(0) { $0 + max($1.grade, 0) / 100 * $1.length }
            let climbTime = mainSegs.filter { $0.grade >= 3 }.reduce(0) { $0 + $1.estDuration }
            let hilly = climbTime / duration > 0.2 || ascent > 30

            // The branch the map draws, relative to the stretch it replaces.
            let branch = design.branch(split, main: main)
            var branchLen = 0.0
            for i in 1..<branch.count { branchLen += simd_distance(branch[i], branch[i - 1]) }
            let ratio = (branchLen / max((split.u1 - split.u0) * mainDesignLen, 1e-6)).clamped(0.6, 1.8)
            let targetAlt = mainLength * ratio

            var budget = duration * ratio
            var alt: [Segment] = []
            for _ in 0..<6 {
                var blocks = hilly ? altFlats(budget, &rng) : altHills(budget, &rng)
                blocks = blocks.map { var b = $0; b.pct = min(b.pct * scale, 1.25); return b }
                alt = balance(blocks.map { toSegment($0, ftp: ftp, mass: mass) }, rise: rise, flats: hilly, ftp: ftp, mass: mass, scale: scale)
                let altLength = alt.reduce(0) { $0 + $1.length }
                if abs(altLength / targetAlt - 1) < 0.03 { break }
                budget *= (targetAlt / max(altLength, 1)).clamped(0.5, 2)
            }
            let altLength = alt.reduce(0) { $0 + $1.length }

            // Which side the branch leaves on, from the map.
            let p0 = RouteDesign.point(main, at: split.u0), p1 = RouteDesign.point(main, at: min(split.u0 + 0.01, 1))
            let dir = p1 - p0
            let v = (split.alt.first ?? RouteDesign.point(main, at: (split.u0 + split.u1) / 2)) - p0
            let cross = dir.x * v.y - dir.y * v.x
            forks.append(CourseFork(
                id: forks.count, start: starts[a], baseStart: starts[a], mainLength: mainLength,
                altSegments: alt, altLength: altLength,
                mainTitle: hilly ? "HILLS" : "FLATS", altTitle: hilly ? "FLATS" : "HILLS",
                mainClimbs: climbCount(mainSegs), altClimbs: climbCount(alt),
                mainAscent: ascent, altAscent: alt.reduce(0) { $0 + max($1.grade, 0) / 100 * $1.length },
                altSide: cross > 0 ? 1 : -1, tookAlt: nil, u0: split.u0, u1: split.u1))
        }
        return forks
    }

    /// Makes the alternative's net rise match the stretch it replaces: spread over a flat road as a
    /// gentle drag, or as a final climb or descent back to the main road.
    private static func balance(_ input: [Segment], rise: Double, flats: Bool, ftp: Double, mass: Double, scale: Double) -> [Segment] {
        var segs = input
        let length = segs.reduce(0) { $0 + $1.length }
        var delta = rise - segs.reduce(0) { $0 + $1.grade / 100 * $1.length }
        func retime(_ s: inout Segment) {
            let v = Physics.steadySpeed(power: max(ftp * s.targetPct, 40), grade: s.grade, mass: mass)
            s.estDuration = s.length / max(v, 0.5)
        }
        if flats && abs(delta) / length < 0.02 {
            let g = delta / length * 100
            for i in segs.indices {
                segs[i].grade += g
                segs[i].targetPct = min(pctForGrade(segs[i].grade) * scale, 1.25)
                retime(&segs[i])
            }
            delta = 0
        }
        if abs(delta) > 0.05 {
            var g = delta > 0 ? 4.0 : -4.5
            var len = abs(delta) / abs(g) * 100
            if len > 2500 { g = delta > 0 ? 7 : -7; len = abs(delta) / abs(g) * 100 }
            len = max(len, 40)
            g = delta / len * 100
            var s = Segment(kind: g > 1.5 ? .climb : (g < -1.5 ? .descent : .flat), length: len, grade: g,
                            targetPct: min(pctForGrade(g) * scale, 1.25), estDuration: 0, label: nil)
            retime(&s)
            segs.append(s)
        }
        return segs
    }

    private static func climbCount(_ segs: [Segment]) -> Int {
        var n = 0, run = 0.0, rise = 0.0
        func close() { if run >= 250 && rise / run >= 0.025 { n += 1 }; run = 0; rise = 0 }
        for s in segs {
            if s.kind == .climb { run += s.length; rise += s.grade / 100 * s.length } else { close() }
        }
        close()
        return n
    }

    private static func altFlats(_ total: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var left = total
        while left > 1 {
            let chunk = min(left, Double.random(in: 70...150, using: &rng))
            let g = Double.random(in: -0.6...0.9, using: &rng)
            out.append(Block(kind: .flat, duration: chunk, grade: g, pct: pctForGrade(g)))
            left -= chunk
        }
        return out
    }

    private static func altHills(_ total: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var t = 0.0
        func add(_ b: Block) { let d = min(b.duration, total - t); guard d > 1 else { return }; var b = b; b.duration = d; out.append(b); t += d }
        add(Block(kind: .flat, duration: Double.random(in: 40...80, using: &rng), grade: 0.8, pct: pctForGrade(0.8)))
        while total - t > 90 {
            let name = climbNameFor(&rng)
            let climb = min(total - t - 60, Double.random(in: 150...300, using: &rng))
            let base = Double.random(in: 4.5...7.5, using: &rng)
            var left = climb
            while left > 1 {
                let chunk = min(left, Double.random(in: 50...100, using: &rng))
                let g = (base + Double.random(in: -1.2...1.4, using: &rng)).clamped(3, 10)
                add(Block(kind: .climb, duration: chunk, grade: g, pct: pctForGrade(g), label: name))
                left -= chunk
            }
            let d = Double.random(in: -6.5 ... -3.5, using: &rng)
            add(Block(kind: .descent, duration: Double.random(in: 50...90, using: &rng), grade: d, pct: pctForGrade(d)))
        }
        if total - t > 1 { add(Block(kind: .flat, duration: total - t, grade: 0.3, pct: pctForGrade(0.3))) }
        return out
    }

    // MARK: Terrain courses

    private static func flat(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var t = 0.0
        let surges = ["Echelon", "Chase the break", "Pull at the front", "Headwind", "Tempo train", "Bridge the gap"]
        while main - t > 1 {
            let remaining = main - t
            if remaining < 210 {
                let lead = max(remaining - 60, 0)
                if lead > 0 { out.append(Block(kind: .flat, duration: lead, grade: 0.3, pct: 0.74)) }
                out.append(Block(kind: .effort, duration: min(60, remaining), grade: 1.0, pct: 1.05, label: "Sprint to the line"))
                break
            }
            let endurance = min(remaining - 150, Double.random(in: 200...380, using: &rng))
            var left = endurance
            while left > 1 {
                let chunk = min(left, Double.random(in: 60...130, using: &rng))
                let g = Double.random(in: -0.6...1.0, using: &rng)
                out.append(Block(kind: .flat, duration: chunk, grade: g, pct: pctForGrade(g)))
                left -= chunk
            }
            t += endurance
            if main - t > 330 {
                let surge = Double.random(in: 90...180, using: &rng)
                out.append(Block(kind: .effort, duration: surge, grade: Double.random(in: 0.3...1.2, using: &rng),
                                 pct: Double.random(in: 0.86...0.95, using: &rng), label: pick(surges, &rng)))
                t += surge
            }
        }
        return out
    }

    private static func rolling(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var t = 0.0
        func add(_ b: Block) { let d = min(b.duration, main - t); guard d > 1 else { return }; var b = b; b.duration = d; out.append(b); t += d }
        while main - t > 1 {
            let up = Double.random(in: 2.5...5.5, using: &rng)
            add(Block(kind: .climb, duration: Double.random(in: 45...150, using: &rng), grade: up, pct: pctForGrade(up) + 0.03))
            let down = Double.random(in: -4.5 ... -2.0, using: &rng)
            add(Block(kind: .descent, duration: Double.random(in: 40...90, using: &rng), grade: down, pct: pctForGrade(down)))
            let f = Double.random(in: 0...1, using: &rng)
            add(Block(kind: .flat, duration: Double.random(in: 45...140, using: &rng), grade: f, pct: pctForGrade(f)))
        }
        return out
    }

    private static func hilly(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var t = 0.0
        func add(_ b: Block) { let d = min(b.duration, main - t); guard d > 1 else { return }; var b = b; b.duration = d; out.append(b); t += d }
        while main - t > 1 {
            let f = Double.random(in: 0...1.5, using: &rng)
            add(Block(kind: .flat, duration: Double.random(in: 110...220, using: &rng), grade: f, pct: pctForGrade(f)))
            let climbName = climbNameFor(&rng)
            let climbTime = Double.random(in: 180...480, using: &rng)
            let base = Double.random(in: 4...7, using: &rng)
            var left = climbTime
            while left > 1 && main - t > 1 {
                let chunk = min(left, Double.random(in: 50...110, using: &rng))
                let g = (base + Double.random(in: -1.3...1.6, using: &rng)).clamped(2.5, 10)
                add(Block(kind: .climb, duration: chunk, grade: g, pct: pctForGrade(g), label: climbName))
                left -= chunk
            }
            let d = Double.random(in: -6 ... -3, using: &rng)
            add(Block(kind: .descent, duration: Double.random(in: 100...200, using: &rng), grade: d, pct: pctForGrade(d)))
        }
        return out
    }

    private static func mountain(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        let climbs = main < 2100 ? 1 : (main < 4200 ? 2 : 3)
        let share = main / Double(climbs)
        for _ in 0..<climbs {
            let approach = share * 0.10
            let climbTime = share * 0.68
            let descent = share - approach - climbTime
            out.append(Block(kind: .flat, duration: approach * 0.5, grade: 0.8, pct: pctForGrade(0.8)))
            out.append(Block(kind: .flat, duration: approach * 0.5, grade: 2.0, pct: pctForGrade(2.0)))
            let name = pick(["Col de", "Passo", "Alto de", "Puerto de"], &rng) + " "
                + pick(["Lune", "Ventoux-Petit", "Grigio", "Sombra", "Azur", "Ferro", "Cielo", "Brezza"], &rng)
            let base = Double.random(in: 5.8...7.4, using: &rng)
            var left = climbTime
            var chunkIndex = 0
            while left > 1 {
                let chunk = min(left, Double.random(in: 90...160, using: &rng))
                // A false flat about two-thirds up gives the legs a moment.
                let falseFlat = climbTime > 900 && abs(left / climbTime - 0.35) < 0.06 && chunkIndex > 2
                let g = falseFlat ? 2.5 : (base + Double.random(in: -1.5...1.8, using: &rng)).clamped(3.5, 10.5)
                out.append(Block(kind: .climb, duration: chunk, grade: g, pct: pctForGrade(g) * 0.94, label: name))
                left -= chunk
                chunkIndex += 1
            }
            out.append(Block(kind: .flat, duration: 30, grade: 0.5, pct: 0.6))
            let d1 = Double.random(in: -7 ... -5, using: &rng)
            out.append(Block(kind: .descent, duration: max(descent - 30, 30), grade: d1, pct: pctForGrade(d1)))
        }
        return out
    }

    private static func timeTrial(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        let finale = min(120.0, main * 0.1)
        var left = main - finale
        while left > 1 {
            let chunk = min(left, Double.random(in: 120...240, using: &rng))
            let g = Double.random(in: -0.5...1.6, using: &rng)
            out.append(Block(kind: .flat, duration: chunk, grade: g, pct: 0.9 + g * 0.012))
            left -= chunk
        }
        out.append(Block(kind: .effort, duration: finale, grade: 1.0, pct: 1.0, label: "Empty the tank"))
        return out
    }

    private static func crit(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var t = 0.0
        var lap = 1
        while main - t > 150 {
            let lapTime = min(Double.random(in: 120...170, using: &rng), main - t)
            let sprint = 25.0, kicker = 40.0
            let cruise = max(lapTime - sprint - kicker, 20)
            out.append(Block(kind: .flat, duration: cruise * 0.6, grade: 0.2, pct: 0.74))
            out.append(Block(kind: .effort, duration: sprint, grade: 1.0, pct: 1.3, label: "Lap \(lap) sprint"))
            out.append(Block(kind: .flat, duration: cruise * 0.4, grade: -0.3, pct: 0.62))
            out.append(Block(kind: .climb, duration: kicker, grade: 6.5, pct: 1.12))
            t += cruise + sprint + kicker
            lap += 1
        }
        if main - t > 1 {
            out.append(Block(kind: .flat, duration: max(main - t - 30, 1), grade: 0.2, pct: 0.75))
            out.append(Block(kind: .effort, duration: min(30, main - t), grade: 1.0, pct: 1.5, label: "Bell lap sprint"))
        }
        return out
    }

    private static func hillRepeats(_ main: Double, _ rng: inout SeededRNG) -> ([Block], String) {
        let name = climbNameFor(&rng)
        let grade = Double.random(in: 5.5...7.5, using: &rng)
        let up = main >= 2700 ? 360.0 : 270.0
        let down = 150.0
        let reps = max(1, Int((main + down) / (up + down)))
        var out: [Block] = []
        let used = Double(reps) * up + Double(reps - 1) * down
        let pad = max(main - used, 0)
        if pad > 5 { out.append(Block(kind: .flat, duration: pad, grade: 0.8, pct: pctForGrade(0.8))) }
        for r in 1...reps {
            for half in 0..<2 {
                let g = grade + (half == 0 ? -0.6 : 0.8)
                out.append(Block(kind: .climb, duration: up / 2, grade: g, pct: pctForGrade(g), label: "\(name) · \(r)/\(reps)"))
            }
            if r < reps { out.append(Block(kind: .descent, duration: down, grade: -grade, pct: 0.5)) }
        }
        return (out, "\(name) ×\(reps)")
    }

    private static func granFondo(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var t = 0.0
        while main - t > 1 {
            let part = min(main - t, Double.random(in: 480...900, using: &rng))
            let kind = Int.random(in: 0..<3, using: &rng)
            var blocks = kind == 0 ? flat(part, &rng) : (kind == 1 ? rolling(part, &rng) : hilly(part, &rng))
            blocks = blocks.map { var b = $0; b.pct *= 0.93; if b.kind == .effort { b.kind = .flat; b.label = nil }; return b }
            out += blocks
            t += part
        }
        return out
    }

    private static func recovery(_ main: Double, _ rng: inout SeededRNG) -> [Block] {
        var out: [Block] = []
        var left = main
        while left > 1 {
            let chunk = min(left, Double.random(in: 120...300, using: &rng))
            let g = Double.random(in: -1.0...0.8, using: &rng)
            out.append(Block(kind: .flat, duration: chunk, grade: g, pct: Double.random(in: 0.5...0.6, using: &rng)))
            left -= chunk
        }
        return out
    }

    // MARK: Intervals

    public static func intervals(_ style: IntervalStyle, main: Double, scale: Double) -> ([Block], String) {
        let restPct = 0.55
        let restGrade = gradeForPct(restPct)
        // One rep is a list of (seconds, pct of FTP).
        var reps: [[(Double, Double)]] = []
        var rests: [Double] = []

        func fitRepeated(work: [(Double, Double)], rest: Double, minReps: Int = 1, maxReps: Int = 20) {
            let repTime = work.reduce(0) { $0 + $1.0 }
            var n = Int((main + rest) / (repTime + rest))
            n = n.clamped(minReps, maxReps)
            var w = work
            // Too short for even one full rep: shrink the efforts.
            if Double(n) * repTime + Double(n - 1) * rest > main {
                let f = max((main - Double(n - 1) * rest) / (Double(n) * repTime), 0.3)
                w = work.map { ($0.0 * f, $0.1) }
            }
            reps = Array(repeating: w, count: n)
            rests = Array(repeating: rest, count: max(n - 1, 0))
        }

        var label = ""
        switch style {
        case .sweetSpot:
            fitRepeated(work: [(600, 0.90)], rest: 240)
            label = "\(reps.count) × 10 min @ 90%"
        case .threshold:
            let len: Double = main >= 3000 ? 720 : 480
            fitRepeated(work: [(len, 1.00)], rest: 240)
            label = "\(reps.count) × \(Int(len / 60)) min @ 100%"
        case .vo2:
            fitRepeated(work: [(180, 1.15)], rest: 180, maxReps: 8)
            label = "\(reps.count) × 3 min @ 115%"
        case .overUnders:
            let block: [(Double, Double)] = [(120, 0.95), (60, 1.08), (120, 0.95), (60, 1.08), (120, 0.95), (60, 1.08)]
            fitRepeated(work: block, rest: 240, maxReps: 5)
            label = "\(reps.count) × 9 min over-unders"
        case .sprints:
            fitRepeated(work: [(30, 1.40)], rest: 150, maxReps: 12)
            label = "\(reps.count) × 30 s @ 140%"
        case .tempo:
            fitRepeated(work: [(900, 0.85)], rest: 180, maxReps: 6)
            label = "\(reps.count) × 15 min @ 85%"
        case .microBursts:
            // Sets of ten 40/20s, each burst is its own rep so the countdown is per burst.
            let setTime = 600.0, setRest = 300.0
            let sets = max(1, Int((main + setRest) / (setTime + setRest)))
            reps = []
            rests = []
            for s in 0..<sets {
                for b in 0..<10 {
                    reps.append([(40, 1.2)])
                    rests.append(b < 9 ? 20 : (s < sets - 1 ? setRest : 0))
                }
            }
            if rests.last == 0 { rests.removeLast() }
            label = "\(sets) × 10 × 40/20 s @ 120%"
        case .pyramid:
            let ladders: [[Double]] = [[1, 2, 3, 4, 3, 2, 1], [1, 2, 3, 2, 1], [1, 2, 1], [1]]
            for ladder in ladders {
                let work = ladder.reduce(0, +) * 60
                let rest = ladder.dropLast().reduce(0) { $0 + max($1 * 45, 60) }
                if work + rest <= main || ladder == [1] {
                    reps = ladder.map { [($0 * 60, 1.08)] }
                    rests = ladder.dropLast().map { max($0 * 45, 60) }
                    label = ladder.map { String(Int($0)) }.joined(separator: "-") + " min @ 108%"
                    break
                }
            }
        }

        let used = reps.flatMap { $0 }.reduce(0) { $0 + $1.0 } + rests.reduce(0, +)
        let pad = max(main - used, 0)
        var out: [Block] = []
        if pad * 0.5 > 5 { out.append(Block(kind: .flat, duration: pad * 0.5, grade: 0.5, pct: 0.68, label: "Settle in")) }
        for (i, rep) in reps.enumerated() {
            for (secs, pct) in rep {
                let p = pct * scale
                out.append(Block(kind: .effort, duration: secs, grade: gradeForPct(p), pct: p,
                                 label: "Rep \(i + 1)", rep: i + 1, repCount: reps.count))
            }
            if i < rests.count {
                out.append(Block(kind: .recovery, duration: rests[i], grade: restGrade, pct: restPct, label: "Recover"))
            }
        }
        if pad * 0.5 > 5 { out.append(Block(kind: .flat, duration: pad * 0.5, grade: 0.3, pct: 0.66, label: "Endurance")) }
        return (out, label)
    }

    // MARK: Names

    private static func climbNameFor(_ rng: inout SeededRNG) -> String {
        let place = pick(["Raven", "Ashcombe", "Hollin", "Carrow", "Blackthorn", "Penmark", "Wether", "Stagsden", "Kettle", "Morrow"], &rng)
        return pick(["Côte de \(place)", "Mur de \(place)", "\(place) Hill", "\(place) Bank", "The \(place) Wall"], &rng)
    }

    private static func pick(_ items: [String], _ rng: inout SeededRNG) -> String {
        items[Int.random(in: 0..<items.count, using: &rng)]
    }
}
