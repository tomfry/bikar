#if DEBUG
import Foundation
import BikarCore

/// Testing and screenshots only (debug builds): sixteen weeks of made-up rides, so the Fitness page and the ride
/// results have something to show on a simulator with no riding in it.
///
/// - `-bikar-fitness-demo`: fills an empty (or nearly empty) ride history with them: endurance rides, sweet spot,
///   VO2 and threshold workouts, a ramp test and a few races, five a week, ridden 22 W under today's threshold, then
///   12 W under (from the test), then at it, with races hard enough to show a rise. Saved like any ride, but not
///   sent to iCloud.
/// - `-bikar-last-ride`: opens the newest ride's results at launch (`-bikar-last-ride efforts`: the newest workout's).
@MainActor
enum FitnessDemo {
    static let fill = LaunchFlags.arguments.contains("-bikar-fitness-demo")
    static let openLast = LaunchFlags.arguments.contains("-bikar-last-ride")

    static func apply(_ app: AppModel) {
        if fill, app.history.rides.count < 10 { make(app) }
        // `-bikar-last-ride efforts`: the newest workout with efforts to score.
        let efforts = LaunchFlags.value("-bikar-last-ride") == "efforts"
        if openLast, let last = app.history.rides.first(where: { !efforts || !($0.intervals ?? []).isEmpty }) { app.summary = last }
    }

    private enum Kind { case endurance, sweetSpot, vo2, threshold, race, recovery, ramp }

    private static func make(_ app: AppModel, now: Date = Date()) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var seed: UInt64 = 7
        func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 31) - 0.5
        }
        // A week's riding: day of the week (0 Monday) and what kind.
        let week: [(Int, Kind)] = [(1, .sweetSpot), (2, .endurance), (3, .vo2), (5, .endurance), (6, .race)]
        let weeks = 16
        let maxHR = app.profile.maxHR
        // The threshold now is the last one ridden; a test in week 6 set the one before.
        let final = app.profile.ftp
        for w in 0..<weeks {
            for (day, kind0) in week {
                var kind = kind0
                // An easier week every fourth; a ramp test in week 6; a threshold session now and then.
                if w % 4 == 3, kind == .vo2 || kind == .race { kind = .recovery }
                if w == 6, day == 1 { kind = .ramp }
                if w % 3 == 2, kind == .sweetSpot { kind = .threshold }
                let daysAgo = (weeks - 1 - w) * 7 + (6 - day) - 2
                guard daysAgo >= 0 else { continue }
                let date = cal.date(byAdding: .day, value: -daysAgo, to: today)!.addingTimeInterval(18 * 3600)
                // The test itself is ridden at the threshold before it.
                let ftp: Double = w < 6 || kind == .ramp ? final - 22 : (w < 11 ? final - 12 : final)
                let ride = Self.ride(kind, ftp: ftp, maxHR: maxHR, noise: noise)
                var stats = RideStats()
                var samples: [RideSample] = []
                var distance = 0.0
                for (t, s) in ride.seconds.enumerated() {
                    stats.addSecond(power: s.p, cadence: 88, heartRate: s.hr)
                    let v = 6 + s.p / 40
                    distance += v
                    samples.append(RideSample(t: Double(t + 1), p: Int(s.p.rounded()), c: s.p > 0 ? 86 + Int(noise() * 8) : 0,
                                              hr: Int(s.hr.rounded()), v: v, d: distance, e: 20 + 15 * sin(Double(t) / 400),
                                              tw: Int((s.target).rounded())))
                }
                var bests: [Int: Double] = [:]
                for (d, wts) in PowerCurve.bests(ride.seconds.map { $0.p }, durations: Progress.powerWindows) { bests[d] = wts }
                let record = RideRecord(
                    id: UUID(), date: date, courseName: ride.name, courseSubtitle: ride.subtitle,
                    courseType: kind == .race ? .rolling : .intervals, movingTime: Double(ride.seconds.count),
                    distance: distance, ascent: Double(ride.seconds.count) / 12, avgPower: stats.avgPower,
                    normalizedPower: stats.normalizedPower, maxPower: stats.maxPower, avgCadence: stats.avgCadence,
                    avgHR: stats.avgHR, maxHR: stats.maxHR, kilojoules: stats.kilojoules, tss: stats.tss(ftp: ftp),
                    intensityFactor: stats.intensityFactor(ftp: ftp), ftp: ftp, placing: kind == .race ? 1 + (w * 3) % 5 : nil,
                    fieldSize: kind == .race ? 8 : 1, raceTime: nil, results: [], completed: true, stravaActivityID: nil,
                    intervals: ride.intervals.isEmpty ? nil : ride.intervals, powerBests: bests,
                    workoutID: ride.workoutID, ftpEstimate: kind == .ramp ? final - 12 : nil)
                guard app.history.add(record, samples: samples, sync: false) else { return }
                app.fitness.analyse(record, samples: samples)
            }
        }
    }

    private struct Made {
        var name: String
        var subtitle: String
        var workoutID: String?
        var seconds: [(p: Double, hr: Double, target: Double)]
        var intervals: [IntervalScore]
    }

    /// A ride of a kind, a second at a time: power with a little wobble, heart rate following it.
    private static func ride(_ kind: Kind, ftp: Double, maxHR: Double, noise: () -> Double) -> Made {
        // Blocks of (seconds, fraction of threshold, an effort to score).
        var blocks: [(Int, Double, Bool)] = []
        var name = "", sub = "", id: String?
        switch kind {
        case .endurance:
            name = "Velora coast"; sub = "Just ride · 1 lap"
            blocks = [(600, 0.55, false), (3600, 0.68, false), (600, 0.5, false)]
        case .recovery:
            name = "Recovery spin"; sub = "Workout"; id = "recovery-30"
            blocks = [(1800, 0.5, false)]
        case .sweetSpot:
            name = "Sweet spot 2 × 20"; sub = "Workout"; id = "ss-60"
            blocks = [(600, 0.55, false), (1200, 0.9, true), (300, 0.5, false), (1200, 0.9, true), (300, 0.5, false)]
        case .threshold:
            name = "Threshold 3 × 10"; sub = "Workout"; id = "thr-45"
            blocks = [(600, 0.55, false), (600, 1.0, true), (300, 0.5, false), (600, 1.0, true), (300, 0.5, false), (600, 1.0, true), (300, 0.5, false)]
        case .vo2:
            name = "VO2 5 × 4"; sub = "Workout"; id = "vo2-60"
            blocks = [(600, 0.55, false)]
            for _ in 0..<5 { blocks += [(240, 1.15, true), (240, 0.5, false)] }
            blocks.append((600, 0.5, false))
        case .race:
            name = "Points race · London"; sub = "Race · 3 laps"
            // Raced hard: the last weeks' twenty minutes show a rise in threshold for the Fitness page to offer.
            blocks = [(300, 0.6, false), (1200, 0.95, false), (60, 1.6, false), (1200, 1.10, false), (30, 2.4, false), (300, 0.5, false)]
        case .ramp:
            name = "Ramp test"; sub = "Workout"; id = "ramp-test"
            blocks = [(300, 0.5, false)]
            for step in 0..<18 { blocks.append((60, 0.5 + 0.06 * Double(step), false)) }
        }
        var secs: [(p: Double, hr: Double, target: Double)] = []
        var intervals: [IntervalScore] = []
        var hr = maxHR * 0.5
        for (n, f, scored) in blocks {
            var sum = 0.0, beats = 0.0
            // Efforts ridden a touch over or under, so the accuracy has something to say.
            let bias = scored ? 1 + noise() * 0.08 : 1
            for _ in 0..<n {
                let p = max(ftp * f * bias * (1 + noise() * 0.1), 0)
                let want = maxHR * min(0.5 + 0.36 * f, 0.98)
                hr += (want - hr) / 30
                secs.append((p, hr + noise() * 2, ftp * f))
                sum += p; beats += hr
            }
            if scored {
                let avg = sum / Double(n)
                let off = abs(avg / (ftp * f) - 1)
                intervals.append(IntervalScore(rep: intervals.count + 1, onTarget: max(0, 1 - off * 6), label: "Effort",
                                               seconds: Double(n), target: ftp * f, avgPower: avg, peakPower: avg * 1.1,
                                               avgCadence: 88, avgHR: beats / Double(n), endedAt: Double(secs.count)))
            }
        }
        return Made(name: name, subtitle: sub, workoutID: id, seconds: secs, intervals: intervals)
    }
}
#endif
