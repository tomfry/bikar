import Foundation

/// What a ride's training stress was worked out from.
public enum StressSource: String, Codable, Sendable {
    /// Power: normalised power against your threshold.
    case power
    /// Heart rate, for a ride without power.
    case heart
    /// Neither: no stress counted.
    case none

    public init(from decoder: Decoder) throws {
        self = StressSource(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

/// How hard a ride was: normalised power, intensity (its share of your threshold), training stress and work.
///
/// Training stress (TSS) is an hour at threshold for 100: `hours × intensity² × 100`. Without power it's worked out
/// from heart rate instead (`heart`), a second at a time.
public struct RideStress: Codable, Hashable, Sendable {
    public var seconds: Double
    /// Normalised power, W: the fourth-power mean of 30-second averages (0 from heart rate).
    public var normalizedPower: Double
    /// Intensity factor: normalised power over threshold (or its heart-rate equivalent).
    public var intensity: Double
    public var tss: Double
    /// Work, kJ (0 from heart rate).
    public var kilojoules: Double
    public var source: StressSource

    public init(seconds: Double, normalizedPower: Double, intensity: Double, tss: Double, kilojoules: Double, source: StressSource) {
        self.seconds = seconds
        self.normalizedPower = normalizedPower
        self.intensity = intensity
        self.tss = tss
        self.kilojoules = kilojoules
        self.source = source
    }

    public static let none = RideStress(seconds: 0, normalizedPower: 0, intensity: 0, tss: 0, kilojoules: 0, source: .none)

    /// Normalised power from power a second at a time, as the ride works it out (`RideStats`): the mean of each full
    /// 30-second average to the fourth power, then its fourth root; under 30 seconds, the plain average.
    public static func normalizedPower(_ watts: [Double]) -> Double {
        guard !watts.isEmpty else { return 0 }
        guard watts.count >= 30 else { return watts.reduce(0, +) / Double(watts.count) }
        var sum = watts[0..<30].reduce(0, +)
        var fourth = pow(sum / 30, 4)
        for i in 30..<watts.count {
            sum += watts[i] - watts[i - 30]
            fourth += pow(max(sum, 0) / 30, 4)
        }
        return pow(fourth / Double(watts.count - 29), 0.25)
    }

    /// From power a second at a time and the threshold the ride was ridden at.
    public static func power(_ watts: [Double], ftp: Double) -> RideStress {
        let seconds = Double(watts.count)
        let np = normalizedPower(watts)
        let intensity = ftp > 0 ? np / ftp : 0
        return RideStress(seconds: seconds, normalizedPower: np, intensity: intensity,
                          tss: ftp > 0 ? seconds * np * intensity / (ftp * 3600) * 100 : 0,
                          kilojoules: watts.reduce(0, +) / 1000, source: .power)
    }

    /// Threshold heart rate as a share of maximum, and the resting heart rate assumed, for stress from heart rate.
    public static let thresholdHeart = 0.9
    public static let restingHeart = 60.0

    /// From heart rate a second at a time, for a ride without power. Each second's intensity is how far the heart rate
    /// is from resting to threshold (90% of maximum), capped at 1.3; its square adds to the stress as power's does, so
    /// an hour at threshold heart rate is 100. Seconds without a reading count as resting.
    public static func heart(_ heart: [Int?], maxHR: Double) -> RideStress {
        let threshold = maxHR * thresholdHeart
        guard !heart.isEmpty, threshold > restingHeart + 10 else { return .none }
        var squares = 0.0, readings = 0
        for case let bpm? in heart where bpm > 0 {
            let i = min(max((Double(bpm) - restingHeart) / (threshold - restingHeart), 0), 1.3)
            squares += i * i
            readings += 1
        }
        guard readings > 0 else { return .none }
        let seconds = Double(heart.count)
        return RideStress(seconds: seconds, normalizedPower: 0, intensity: (squares / seconds).squareRoot(),
                          tss: squares / 3600 * 100, kilojoules: 0, source: .heart)
    }

    /// Power when the ride has it (a tenth of its seconds or more with some), heart rate when it doesn't but has a
    /// minute of readings, otherwise none.
    public static func of(power watts: [Double], heart: [Int?], ftp: Double, maxHR: Double) -> RideStress {
        let pedalled = watts.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
        if !watts.isEmpty, pedalled * 10 >= watts.count { return power(watts, ftp: ftp) }
        if heart.reduce(0, { $0 + (($1 ?? 0) > 0 ? 1 : 0) }) >= 60 { return self.heart(heart, maxHR: maxHR) }
        return .none
    }
}

/// Your best average power for each length of effort.
public enum PowerCurve {
    /// The lengths the curve is drawn at, in seconds: 1 s to 2 hours.
    public static let durations = [1, 5, 10, 15, 30, 60, 120, 180, 300, 480, 600, 900, 1200, 1800, 2700, 3600, 5400, 7200]
    /// The five the Fitness page names: 5 seconds, 1, 5, 20 and 60 minutes.
    public static let headline = [5, 60, 300, 1200, 3600]

    /// A ride's best average power over each of `durations` (only those no longer than the ride), from its power a
    /// second at a time.
    public static func bests(_ watts: [Double], durations: [Int] = durations) -> [Int: Double] {
        var prefix = [Double](repeating: 0, count: watts.count + 1)
        for (i, w) in watts.enumerated() { prefix[i + 1] = prefix[i] + w }
        var out: [Int: Double] = [:]
        for d in durations where d > 0 && d <= watts.count {
            var best = 0.0
            for end in d...watts.count { best = max(best, prefix[end] - prefix[end - d]) }
            out[d] = best / Double(d)
        }
        return out
    }

    /// One length's best: its power, and the ride and day it was ridden.
    public struct Point: Hashable, Sendable {
        public var duration: Int
        public var watts: Double
        public var date: Date
        public var rideID: String?
    }

    /// The best of `rides` at each length, ridden on or after `since` (nil: all of them) and before `until`.
    public static func best(_ rides: [RideBests], since: Date? = nil, until: Date? = nil) -> [Int: Point] {
        var out: [Int: Point] = [:]
        for r in rides where r.date >= (since ?? .distantPast) && r.date < (until ?? .distantFuture) {
            for (d, w) in r.bests where w > 0 {
                if let o = out[d], o.watts >= w { continue }
                out[d] = Point(duration: d, watts: w, date: r.date, rideID: r.id)
            }
        }
        return out
    }

    /// "5 s", "1 min", "20 min", "1 h": a length of effort, short.
    public static func label(_ seconds: Int) -> String {
        if seconds < 60 { return tr("\(seconds) s", comment: "Power curve: an effort's length in seconds, short (\"5 s\"). %lld is the seconds.") }
        if seconds < 3600 || seconds % 3600 != 0 {
            return tr("\(seconds / 60) min", comment: "Power curve: an effort's length in minutes, short (\"20 min\"). %lld is the minutes.")
        }
        return tr("\(seconds / 3600) h", comment: "Power curve: an effort's length in hours, short (\"1 h\"). %lld is the hours.")
    }
}

/// A ride as training: its stress, time in each power and heart-rate zone, and its best efforts. Worked out from its
/// power and heart rate a second at a time, at the threshold it was ridden with and your maximum heart rate.
public struct RideAnalysis: Codable, Hashable, Sendable {
    /// Bumped when the analysis changes, so saved ones are worked out again.
    public static let version = 1

    public var stress: RideStress
    /// Seconds in power zones 1–7 (`PowerZone`).
    public var powerZones: [Double]
    /// Seconds in heart-rate zones 1–5 (`HeartZone`); all zero without heart rate.
    public var heartZones: [Double]
    /// Best average power over each of `PowerCurve.durations` the ride was long enough for.
    public var bests: [Int: Double]
    /// What it was worked out with.
    public var ftp: Double
    public var maxHR: Double

    public init(stress: RideStress, powerZones: [Double], heartZones: [Double], bests: [Int: Double], ftp: Double, maxHR: Double) {
        self.stress = stress
        self.powerZones = powerZones
        self.heartZones = heartZones
        self.bests = bests
        self.ftp = ftp
        self.maxHR = maxHR
    }

    public static func of(power: [Double], heart: [Int?], ftp: Double, maxHR: Double) -> RideAnalysis {
        RideAnalysis(stress: RideStress.of(power: power, heart: heart, ftp: ftp, maxHR: maxHR),
                     powerZones: power.contains { $0 > 0 } ? PowerZone.seconds(power, ftp: ftp) : [Double](repeating: 0, count: 7),
                     heartZones: HeartZone.seconds(heart, maxHR: maxHR),
                     bests: PowerCurve.bests(power), ftp: ftp, maxHR: maxHR)
    }

    public var hasHeart: Bool { heartZones.contains { $0 > 0 } }
    public var hasPower: Bool { powerZones.contains { $0 > 0 } && stress.source == .power }
}

// MARK: - How closely the efforts were ridden

/// How closely a workout's efforts were ridden to their targets.
public struct IntervalAccuracy: Hashable, Sendable {
    public struct Effort: Hashable, Sendable, Identifiable {
        public var rep: Int
        /// Average power against the target: +0.04 is 4% over (nil for a free effort or one without a target).
        public var deviation: Double?
        /// The share of the effort within 5% of its target.
        public var onTarget: Double
        public var seconds: Double
        public var id: Int { rep }
    }

    public enum Verdict: String, Sendable {
        /// Within 3% on average.
        case spotOn
        /// Within 7%.
        case close
        /// Further off.
        case off

        public var title: String {
            switch self {
            case .spotOn: tr("Spot on", comment: "Ride results: the efforts were ridden within 3% of their targets on average. Under 14 characters.")
            case .close: tr("Near target", comment: "Ride results: how well the efforts held their targets; this one means within 7% of them on average (between Spot on and Off target). Not the Close button. Under 14 characters.")
            case .off: tr("Off target", comment: "Ride results: the efforts were more than 7% off their targets on average. Under 14 characters.")
            }
        }
    }

    public var efforts: [Effort]
    /// Over the efforts held to a target, weighted by their length: how far off the average power was (always
    /// positive), and the share of the time within 5%.
    public var meanDeviation: Double
    public var onTarget: Double
    public var verdict: Verdict { meanDeviation <= 0.03 ? .spotOn : (meanDeviation <= 0.07 ? .close : .off) }
    /// The effort furthest from its target.
    public var worst: Effort? { efforts.filter { $0.deviation != nil }.max { abs($0.deviation ?? 0) < abs($1.deviation ?? 0) } }

    /// Nil when no effort had a target and a power to compare (road intervals, older rides).
    public static func of(_ intervals: [IntervalScore]) -> IntervalAccuracy? {
        let efforts = intervals.map { i -> Effort in
            var dev: Double?
            if i.free != true, let t = i.target, t > 0, let p = i.avgPower { dev = p / t - 1 }
            return Effort(rep: i.rep, deviation: dev, onTarget: i.onTarget, seconds: i.seconds ?? 0)
        }
        let held = efforts.filter { $0.deviation != nil }
        guard !held.isEmpty else { return nil }
        let weight = held.reduce(0.0) { $0 + max($1.seconds, 1) }
        let mean = held.reduce(0.0) { $0 + abs($1.deviation ?? 0) * max($1.seconds, 1) } / weight
        let on = held.reduce(0.0) { $0 + $1.onTarget * max($1.seconds, 1) } / weight
        return IntervalAccuracy(efforts: efforts, meanDeviation: mean, onTarget: on)
    }
}
