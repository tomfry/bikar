import Foundation

/// Where a threshold came from.
public enum FTPSource: String, Codable, Sendable, CaseIterable {
    /// A ramp test's result, made your threshold.
    case test
    /// Set by hand (Settings, the profile).
    case manual
    /// A rise Bikar spotted in your riding, which you confirmed.
    case detected
    /// Read back from your rides: the threshold a ride was ridden with, where nothing else says when it was set (rides
    /// from before the history was kept).
    case ridden

    /// Unknown sources (from a newer version) read as set by hand.
    public init(from decoder: Decoder) throws {
        self = FTPSource(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .manual
    }

    public var title: String {
        switch self {
        case .test: tr("Ramp test", comment: "Fitness page, threshold history: the threshold came from a ramp test. Under 16 characters.")
        case .manual: tr("Set by hand", comment: "Fitness page, threshold history: the rider typed the threshold in. Under 16 characters.")
        case .detected: tr("Spotted", comment: "Fitness page, threshold history: Bikar spotted a rise in the rider's efforts and the rider confirmed it. Under 16 characters.")
        case .ridden: tr("From your rides", comment: "Fitness page, threshold history: read back from old rides' saved threshold. Under 16 characters.")
        }
    }
}

/// A change of threshold: when, to what, and how.
public struct FTPChange: Codable, Hashable, Sendable, Identifiable {
    public var date: Date
    public var watts: Double
    public var source: FTPSource

    public init(date: Date, watts: Double, source: FTPSource) {
        self.date = date
        self.watts = watts
        self.source = source
    }

    /// Its key in the progress ledger (milliseconds since 1970): the same on every device, so two devices' copies of
    /// one change are one change.
    public var id: String { String(Int64((date.timeIntervalSince1970 * 1000).rounded())) }
}

/// What the history needs to know about a ride: when, the threshold it was ridden with, and a ramp test's result.
public struct FTPRideFact: Hashable, Sendable {
    public var date: Date
    public var ftp: Double
    public var rampEstimate: Double?

    public init(date: Date, ftp: Double, rampEstimate: Double? = nil) {
        self.date = date
        self.ftp = ftp
        self.rampEstimate = rampEstimate
    }
}

/// Your threshold over time: the changes made since the history was kept (tests, by hand, confirmed rises), with
/// earlier ones read back from your rides.
public struct FTPHistory: Hashable, Sendable {
    /// Oldest first.
    public private(set) var changes: [FTPChange]

    public init(_ changes: [FTPChange] = []) {
        self.changes = changes.sorted { $0.date < $1.date }
    }

    /// The changes kept (`set`), with what `rides` say about the rest. Each ride was ridden at the threshold set then,
    /// so where a ride's differs from the one in force (from `set`, or from the ride before), it was changed between
    /// the two: a `.ridden` change at the ride, or, where it's a ramp test's result from in between, a `.test` change
    /// at that test.
    public init(set: [FTPChange], rides: [FTPRideFact]) {
        var all = set.sorted { $0.date < $1.date }
        var inForce: Double?
        var lastRide: Date?
        var tests: [(date: Date, watts: Double)] = []
        for r in rides.sorted(by: { $0.date < $1.date }) where r.ftp > 0 {
            // A change kept between the last ride and this one is what was in force.
            if let kept = all.last(where: { $0.date <= r.date && $0.source != .ridden }), kept.date >= (lastRide ?? .distantPast) {
                inForce = kept.watts
            }
            if inForce.map({ abs($0 - r.ftp) >= 0.5 }) ?? true {
                if let test = tests.last(where: { abs($0.watts - r.ftp) < 1 }) {
                    all.append(FTPChange(date: test.date, watts: r.ftp, source: .test))
                } else {
                    all.append(FTPChange(date: r.date, watts: r.ftp, source: .ridden))
                }
                all.sort { $0.date < $1.date }
                tests.removeAll()
            }
            inForce = r.ftp
            lastRide = r.date
            // Tests since the last change: the next change to one's result was made from it.
            if let e = r.rampEstimate, e > 0 { tests.append((r.date, e)) }
        }
        changes = all
    }

    /// The latest change of any kind.
    public var latest: FTPChange? { changes.last }

    /// The latest change made on purpose: a test, by hand, or a confirmed rise (not one read back from rides).
    public var lastSet: FTPChange? { changes.last { $0.source != .ridden } }

    /// The threshold in force at `date`, if the history goes back that far.
    public func ftp(on date: Date) -> Double? { changes.last { $0.date <= date }?.watts }

    /// Adds a change. A change by hand within `merge` of the last one, also by hand, replaces it (the steppers in
    /// Settings change the threshold five watts at a time). Returns the change it replaced, if it did.
    @discardableResult
    public mutating func add(_ change: FTPChange, merge: TimeInterval = 15 * 60) -> FTPChange? {
        var replaced: FTPChange?
        if change.source == .manual, let last = changes.last, last.source == .manual,
           change.date.timeIntervalSince(last.date) < merge, change.date >= last.date {
            replaced = changes.removeLast()
        }
        changes.append(change)
        changes.sort { $0.date < $1.date }
        return replaced
    }
}

// MARK: - Spotting a rise

/// A ride's best average power over each length of effort, in seconds.
public struct RideBests: Hashable, Sendable {
    public var date: Date
    public var bests: [Int: Double]
    /// The ride's id, for finding it again.
    public var id: String?

    public init(date: Date, bests: [Int: Double], id: String? = nil) {
        self.date = date
        self.bests = bests
        self.id = id
    }
}

/// A higher threshold, spotted in your hard efforts, for you to confirm.
public struct FTPRise: Hashable, Sendable {
    /// The threshold it suggests, in whole watts.
    public var watts: Double
    /// The effort it comes from: its length in seconds, its average power, and when it was ridden.
    public var duration: Int
    public var effort: Double
    public var date: Date

    public init(watts: Double, duration: Int, effort: Double, date: Date) {
        self.watts = watts
        self.duration = duration
        self.effort = effort
        self.date = date
    }
}

/// Spots a rise in threshold from your hard efforts: your best 20 minutes is worth 95% of it as a threshold, and your
/// best hour all of it. Only efforts ridden since the threshold was last set count (an effort from before it had its
/// chance then), and only from the last 90 days. A rise is suggested when it's at least 2% above the threshold you
/// have, and above any you turned down by as much; efforts can show you've got stronger, never weaker.
public enum FTPDetector {
    /// How much of each effort's power counts as threshold.
    public static let factors: [Int: Double] = [1200: 0.95, 3600: 1.0]
    public static let margin = 0.02
    public static let window: TimeInterval = 90 * 86_400

    /// `since`: when the threshold was last set (efforts before it don't count). `declined`: a rise turned down.
    public static func rise(ftp: Double, rides: [RideBests], since: Date? = nil, declined: Double? = nil,
                            now: Date = Date()) -> FTPRise? {
        let from = max(since ?? .distantPast, now.addingTimeInterval(-window))
        var best: FTPRise?
        for r in rides where r.date > from && r.date <= now {
            for (duration, factor) in factors {
                guard let watts = r.bests[duration], watts > 0 else { continue }
                let rise = FTPRise(watts: (watts * factor).rounded(), duration: duration, effort: watts, date: r.date)
                if best.map({ rise.watts > $0.watts || (rise.watts == $0.watts && rise.date > $0.date) }) ?? true { best = rise }
            }
        }
        guard let best, best.watts >= (ftp * (1 + margin)).rounded(.up) else { return nil }
        if let declined, best.watts < (declined * (1 + margin)).rounded(.up) { return nil }
        return best
    }
}

// MARK: - Tests in the library

/// Tests that are ordinary library workouts rather than the ramp test: the twenty-minute test (`test-20`), whose main
/// effort is twenty minutes ridden free, worth 95% of its average power as a threshold.
public enum FTPTest {
    public static let twentyMinuteID = "test-20"
    public static let twentyMinuteFactor = 0.95

    /// The threshold a ride of the twenty-minute test measured: from its free effort of (nearly) twenty minutes. Nil
    /// for any other ride, or one stopped before the effort was nearly done.
    public static func estimate(workoutID: String?, intervals: [IntervalScore]?) -> Double? {
        guard workoutID == twentyMinuteID,
              let effort = intervals?.first(where: { $0.free == true && ($0.seconds ?? 0) >= 1140 }),
              let watts = effort.avgPower, watts > 0 else { return nil }
        return (watts * twentyMinuteFactor).rounded()
    }

    /// The effort's average power, for saying where the result came from.
    public static func effort(workoutID: String?, intervals: [IntervalScore]?) -> Double? {
        guard workoutID == twentyMinuteID else { return nil }
        return intervals?.first(where: { $0.free == true && ($0.seconds ?? 0) >= 1140 })?.avgPower
    }
}
