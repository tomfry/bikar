import Foundation

/// What a ride's heart-rate trace says, worked out from its per-second power and heart rate.
public enum HeartTrace {
    /// The heart-rate zones, as fractions of your maximum: under 60%, 60s, 70s, 80s, and 90% up.
    public static let zoneFloors = [0.0, 0.6, 0.7, 0.8, 0.9]

    /// The zone (1…5) a heart rate is in.
    public static func zone(_ bpm: Double, maxHR: Double) -> Int {
        let f = bpm / max(maxHR, 1)
        return (zoneFloors.lastIndex { f >= $0 } ?? 0) + 1
    }

    /// Seconds in each of the five zones (one reading a second; seconds without a reading aren't counted).
    public static func zoneSeconds(_ heart: [Int?], maxHR: Double) -> [Double] {
        var out = [Double](repeating: 0, count: 5)
        for case let bpm? in heart where bpm > 0 { out[zone(Double(bpm), maxHR: maxHR) - 1] += 1 }
        return out
    }

    /// How far your heart rate drifted up against the same power, as a percentage: the power you made for each
    /// beat in the first half of the ride against the second half (the opening tenth, the warm-up, is left out).
    /// Under about 5% on a steady ride means it was truly aerobic. Nil without twenty minutes of readings.
    public static func drift(power: [Int], heart: [Int?]) -> Double? {
        let n = min(power.count, heart.count)
        let from = n / 10
        var pairs: [(p: Double, h: Double)] = []
        pairs.reserveCapacity(n - from)
        for i in from..<max(n, from) {
            if let h = heart[i], h > 40, power[i] > 0 { pairs.append((Double(power[i]), Double(h))) }
        }
        guard pairs.count >= 1200 else { return nil }
        func ratio(_ s: ArraySlice<(p: Double, h: Double)>) -> Double {
            s.reduce(0) { $0 + $1.p } / max(s.reduce(0) { $0 + $1.h }, 1)
        }
        let first = ratio(pairs[..<(pairs.count / 2)]), second = ratio(pairs[(pairs.count / 2)...])
        guard first > 0 else { return nil }
        return (first - second) / first * 100
    }

    /// Whether drift means anything for a ride: a steady one, where normalised power is within 8% of the average.
    public static func isSteady(avgPower: Double, normalizedPower: Double) -> Bool {
        avgPower > 0 && normalizedPower / avgPower <= 1.08
    }

    /// How many beats your heart rate fell in the minute after an effort ended at `end` (seconds into the ride):
    /// the highest reading in the effort's last ten seconds against the reading a minute on. `times` are the
    /// samples' ride-clock seconds. Nil if either reading is missing.
    public static func recovery(times: [Double], heart: [Int?], end: Double, after: Double = 60) -> Double? {
        guard times.count == heart.count, !times.isEmpty else { return nil }
        var peak = 0
        var later: Int?
        for (i, t) in times.enumerated() {
            if t > end - 10, t <= end + 1, let h = heart[i] { peak = max(peak, h) }
            if later == nil, t >= end + after, t < end + after + 5 { later = heart[i] }
            if t > end + after + 5 { break }
        }
        guard peak > 0, let later, later > 0 else { return nil }
        return Double(peak - later)
    }
}
