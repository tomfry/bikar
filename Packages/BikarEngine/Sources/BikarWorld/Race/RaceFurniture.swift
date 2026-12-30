import Foundation
import BikarCore

/// Everything along the roads. Here is the part of it that is the race's own, and no drawing: what a ride races for
/// and where its arches, gantries and power-up gates stand along the road. The engine builds on it (its
/// `RouteDressing`: tarmac and neon edges, the roadside of each biome and the furniture itself, as 400 m chunks).
public enum RouteDressing {
    // MARK: Race furniture

    /// What a ride races for, for the furniture over its road: where the racing starts and where it finishes, as
    /// distances along the world's course (on a lap, any lap's: they come round to the one road). Only a race with a
    /// finish has one: a solo race, a race with others (a private race, a calendar event, a practice race), a test ride
    /// raced in Bikar Maps. Every other ride (just riding, a workout, a free, group or ghost ride with others) is dressed
    /// as a free ride (nil): one neutral arch on the line with the route's name, as a permanent lap banner, and no
    /// FINISH, flamme rouge or RACE START anywhere. With no one riding (the map table, Street View) it's `preview`.
    public struct Race: Sendable, Hashable {
        public init(start: Double, finish: Double) {
            self.start = start
            self.finish = finish
        }

        public var start: Double
        public var finish: Double

        /// A race this long or longer has its flamme rouge, a kilometre before the finish.
        static let flammeFrom = 2500.0

        /// A course's own race: from the end of its warm-up (a solo race's neutral roll-out) to the start of its
        /// cool-down (`Course.raceStart`, `raceFinish`).
        static func own(_ c: Course) -> Race { Race(start: c.raceStart, finish: c.raceFinish) }

        /// How a solo ride on the course races (`RideEngine`): its own race in Race mode (and a course from before the
        /// modes, which races), none just riding or in a workout.
        public static func solo(_ c: Course) -> Race? { (c.request.solo?.mode ?? .race) == .race ? own(c) : nil }

        /// How a course is dressed with no one riding it (the map table, Street View): as a solo ride on it would be, and a
        /// map's lap, which riding with others shares, as a free ride.
        public static func preview(_ c: Course) -> Race? { c.request.isLap ? nil : solo(c) }

        /// Every way a ride can dress this course, for what's kept clear whichever it is (`RaceZones`, worked out once a
        /// world): a solo course as its mode says (`solo`); a map's lap, which free rides and races with others share, as
        /// a free ride, a race of whole laps to the line (as many as it takes to have its flamme rouge), or a hill climb
        /// to the top of its first timed climb (`EventSpec.raceDistance`). `preview` is always one of them.
        public static func possible(_ c: Course) -> [Race?] {
            guard c.request.isLap else { return [solo(c)] }
            var out: [Race?] = [nil]
            if let lap = c.road?.length, lap > 0 {
                let laps = max(((flammeFrom + c.raceStart + 1) / lap).rounded(.up), 1)
                out.append(Race(start: c.raceStart, finish: lap * laps))
            } else {
                out.append(own(c))
            }
            if let kom = c.raceSegments.first(where: { $0.kind == .kom }) { out.append(Race(start: c.raceStart, finish: kom.end)) }
            return out
        }
    }

    /// Something the race's furniture stands over the road: an inflatable arch, or a fork's steel gantry.
    public struct Overhead: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            /// A free ride's line: the route's name, a permanent lap banner.
            case line
            /// A race's line where the racing starts further on (a solo race's neutral roll-out).
            case rollOut
            case raceStart, finish, flammeRouge
            /// The top of a climb and the start of a sprint or a rep, by their index in `Course.features`.
            case summit(Int), effort(Int)
            /// The gantry ahead of a fork (by its id on the lap), saying where each road goes.
            case fork(Int)
        }
        public var kind: Kind
        /// Where it stands along its road (the road's own distance).
        public var s: Double
        public var isGantry: Bool { if case .fork = kind { true } else { false } }
    }

    /// Where the line's own arch stands (a free ride's, or a race's start): just past the line, so a ride starting on it
    /// sees it ahead. A finish on the line stands on it, in its place.
    static let lineArchAt = 4.0

    /// No two things over the road stand closer than this. Where two would, the lesser goes (a finish on the line takes
    /// the roll-out's place; a summit's arch gives way to a finish on top of it), and a fork's gantry moves.
    static let overheadGap = 50.0

    /// The same for a road `length` metres long that starts `offset` metres into `course` (a fork's other road), or that
    /// every course distance comes round to (`wraps`, a lap). The main road (`main`) has the line, the race's arches and
    /// the forks' gantries (`forks`, one per junction); a fork's other road only the climbs and efforts that start on it.
    ///
    /// Each has its rank, and the higher stays where two are within the gap: a race's finish, its start, its line, a
    /// summit, a sprint or a rep, a free ride's line, the flamme rouge. A fork's gantry stands 170 m before its junction,
    /// or as near that as is clear of the rest.
    public static func overheads(_ course: Course, length len: Double, offset: Double = 0, wraps: Bool, main: Bool,
                          forks: [CourseFork], race: Race?) -> [Overhead] {
        guard len > 0 else { return [] }
        /// Where a course distance stands on this road, or nil off it.
        func place(_ d: Double) -> Double? {
            var x = d - offset
            if wraps {
                x = x.truncatingRemainder(dividingBy: len)
                if x < 0 { x += len }
                return x
            }
            guard x >= 0, x <= len else { return nil }
            // At the very end of a road that stops there, just short of it, so the last chunk builds it.
            return min(x, len - 0.5)
        }
        func apart(_ a: Double, _ b: Double) -> Double {
            let g = abs(a - b)
            return wraps ? min(g, len - g) : g
        }
        var wanted: [(o: Overhead, rank: Int)] = []
        func want(_ kind: Overhead.Kind, _ d: Double, _ rank: Int) {
            if let s = place(d) { wanted.append((Overhead(kind: kind, s: s), rank)) }
        }
        if main {
            if let race {
                want(.finish, race.finish, 100)
                if race.start > 10 { want(.raceStart, race.start, 90) }
                // The line: where the racing starts, or a neutral roll-out to it. A finish on the line (a lap's) is the one there.
                want(race.start > 10 ? .rollOut : .raceStart, lineArchAt, 80)
                if race.finish - race.start > Race.flammeFrom { want(.flammeRouge, race.finish - 1000, 30) }
            } else {
                want(.line, lineArchAt, 40)
            }
        }
        for (i, feat) in course.features.enumerated() {
            // The main road shows the planned course; a branch only what starts on it.
            guard main || (feat.start >= offset && feat.start < offset + len) else { continue }
            if feat.kind == .climb {
                if feat.length >= 500 { want(.summit(i), feat.end, 60) }
            } else if feat.rep == nil || feat.repCount != nil {
                want(.effort(i), feat.start, 50)
            }
        }
        // Highest rank first, then along the road, then the first lap's (each lap's climbs and sprints come round to the
        // same place: one arch for all of them).
        let order = wanted.indices.sorted { i, j in
            let x = wanted[i], y = wanted[j]
            if x.rank != y.rank { return x.rank > y.rank }
            return x.o.s != y.o.s ? x.o.s < y.o.s : i < j
        }
        var out: [Overhead] = []
        for i in order where !out.contains(where: { apart($0.s, wanted[i].o.s) < overheadGap }) { out.append(wanted[i].o) }
        for f in forks {
            for back in [170.0, 220, 130, 270, 100, 320] {
                guard let s = place(f.start - back), !out.contains(where: { apart($0.s, s) < overheadGap }) else { continue }
                out.append(Overhead(kind: .fork(f.id), s: s))
                break
            }
        }
        return out.sorted { $0.s < $1.s }
    }

    /// Power-up gates every 2.5 km of racing, skipping the stretches a fork might swap out, each moved on a little
    /// where it would stand within `RouteDressing.overheadGap` of an arch or a gantry over the road (a ring under the RACE
    /// START, or just past the line). Only races have them, and a solo race only when power-ups are on.
    public static func powerUpGates(_ course: Course) -> [Double] {
        if let plan = course.request.solo, plan.mode != .race || !plan.powerUps { return [] }
        // What stands over the road in the race (on a lap road, the lap's: every lap comes round to it).
        let lap = course.road?.length ?? 0
        let forks = lap > 0 ? MapLap.of(course.request.design).forks : course.forks
        let arches = overheads(course, length: lap > 0 ? lap : course.totalLength, wraps: lap > 0, main: true,
                                             forks: forks, race: Race.solo(course)).map(\.s)
        func clear(_ d: Double) -> Bool {
            let x = lap > 0 ? d.truncatingRemainder(dividingBy: lap) : d
            return !arches.contains { a in
                let g = abs(a - x)
                return (lap > 0 ? min(g, lap - g) : g) < overheadGap
            }
        }
        var out: [Double] = []
        var d = course.raceStart + 1200
        while d < course.raceFinish - 700 {
            var g = d, tries = 0
            while !clear(g), tries < 4 { g += 60; tries += 1 }
            let inFork = course.forks.contains { g > $0.start - 50 && g < $0.start + $0.mainLength + 50 }
            if !inFork, g < course.raceFinish - 700 { out.append(g) }
            d += 2500
        }
        return out
    }
}
