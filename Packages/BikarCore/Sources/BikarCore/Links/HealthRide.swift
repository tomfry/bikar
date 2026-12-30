import Foundation

/// What a ride puts in Apple Health, and when Bikar offers Health's weight to the rider's profile, worked out away from
/// HealthKit so it can be tested. The app (Packages/BikarApp/Sources/BikarApp/Services/AppleHealth.swift) hands
/// HealthKit the result: an indoor cycling workout with its energy and distance, and heart rate, power, cadence and
/// speed as readings through it.
public enum HealthRide {
    /// How much of the energy a rider burns ends up as work on the pedals: about a quarter.
    public static let grossEfficiency = 0.24

    /// The energy burned for the work done on the pedals: kJ of work over 4.184 kJ a kilocalorie and over the gross
    /// efficiency. The two nearly cancel, so 1 kJ of work is about 1 kcal burned, the rule bike computers use.
    public static func kilocalories(workKJ: Double) -> Double {
        guard workKJ.isFinite, workKJ > 0 else { return 0 }
        return workKJ / 4.184 / grossEfficiency
    }

    /// One reading for Health: the average over a stretch of the ride, in seconds from its start.
    public struct Reading: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var value: Double
        public init(start: Double, end: Double, value: Double) {
            self.start = start
            self.end = end
            self.value = value
        }
    }

    /// A per-second trace as one reading every `every` seconds: the average of the values in that stretch. A value
    /// that's nil, not finite, or not above `floor` isn't a reading (no strap, or stopped), and a stretch with none is
    /// left out. Every reading lies within the ride (`duration`), each second counting as one second long, so a five
    /// second stretch makes about 720 readings an hour rather than 3,600.
    public static func readings(_ points: [(t: Double, value: Double?)], every: Double = 5, floor: Double = 0,
                                duration: Double) -> [Reading] {
        guard every > 0, duration > 0 else { return [] }
        var out: [Reading] = []
        var bucket = -1, sum = 0.0, n = 0, first = 0.0, last = 0.0
        func flush() {
            guard n > 0 else { return }
            let start = min(max(first, 0), duration), end = min(max(last + 1, start), duration)
            if end > start { out.append(Reading(start: start, end: end, value: sum / Double(n))) }
        }
        for p in points {
            guard p.t.isFinite, p.t >= 0, p.t < duration, let v = p.value, v.isFinite, v > floor else { continue }
            let b = Int(p.t / every)
            if b != bucket {
                flush()
                bucket = b; sum = 0; n = 0; first = p.t
            }
            sum += v; n += 1; last = p.t
        }
        flush()
        return out
    }

    // MARK: Weight

    /// The weight to offer the rider from Health, if it's worth asking: a reading from the last `within` days that's
    /// at least `step` kg from the profile's, and one the profile allows (`range`). Rounded to a tenth of a kilo.
    public static func weightOffer(profileKg: Double, healthKg: Double, measured: Date, now: Date = Date(),
                                   within days: Double = 90, step: Double = 0.3,
                                   range: ClosedRange<Double> = 35...160) -> Double? {
        guard healthKg.isFinite, profileKg.isFinite else { return nil }
        let kg = (healthKg * 10).rounded() / 10
        guard range.contains(kg), abs(kg - profileKg) >= step else { return nil }
        let age = now.timeIntervalSince(measured)
        guard age >= -3600, age <= days * 86_400 else { return nil }
        return kg
    }
}
