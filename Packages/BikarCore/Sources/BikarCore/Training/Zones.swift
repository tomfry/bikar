import Foundation

/// Coggan-style power zones, as fractions of your threshold (FTP): recovery under 56%, endurance 56–75%, tempo
/// 76–90%, threshold 91–105%, VO₂ 106–120%, anaerobic 121–150% and sprint over 150%. The app colours them (Theme's
/// `Zone`, which splits power at the same places).
public enum PowerZone: Int, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case z1 = 1, z2, z3, z4, z5, z6, z7

    public var id: Int { rawValue }

    /// Where each zone starts, as a fraction of FTP.
    public static let floors: [Double] = [0, 0.56, 0.76, 0.91, 1.06, 1.21, 1.51]

    /// The zone a power is in, as a fraction of FTP.
    public static func of(fraction: Double) -> PowerZone {
        PowerZone(rawValue: (floors.lastIndex { fraction >= $0 } ?? 0) + 1) ?? .z1
    }

    /// The zone a power is in, for a threshold.
    public static func of(watts: Double, ftp: Double) -> PowerZone { of(fraction: watts / max(ftp, 1)) }

    /// Where the zone starts and where the next one does, as fractions of FTP (nil above the sprint zone's start).
    public var floor: Double { Self.floors[rawValue - 1] }
    public var ceiling: Double? { rawValue < Self.floors.count ? Self.floors[rawValue] : nil }

    /// The zone's watts for a threshold: its first whole watt and its last (nil for the sprint zone, which has no top).
    public func watts(ftp: Double) -> (low: Int, high: Int?) {
        // A hair under, so 56% of 200 W (112.00000000000001 in floating point) starts at 112, not 113.
        let low = rawValue == 1 ? 0 : Int((floor * ftp - 1e-6).rounded(.up))
        return (low, ceiling.map { Int(($0 * ftp - 1e-6).rounded(.up)) - 1 })
    }

    /// "Recovery", "Endurance"…: the zone's name, in the rider's language.
    public var title: String {
        switch self {
        case .z1: tr("Recovery", comment: "Power zone 1's name (Fitness page, ride results). Under 12 characters.")
        case .z2: tr("Endurance", comment: "Power zone 2's name (Fitness page, ride results). Under 12 characters.")
        case .z3: tr("Tempo", comment: "Power zone 3's name (Fitness page, ride results). Under 12 characters.")
        case .z4: tr("Threshold", comment: "Power zone 4's name (Fitness page, ride results). Under 12 characters.")
        case .z5: tr("VO2 max", comment: "Power zone 5's name (Fitness page, ride results). Under 12 characters.")
        case .z6: tr("Anaerobic", comment: "Power zone 6's name (Fitness page, ride results). Under 12 characters.")
        case .z7: tr("Sprint", comment: "Power zone 7's name (Fitness page, ride results). Under 12 characters.")
        }
    }

    /// Seconds in each zone, from a ride's power a second at a time (seven numbers, zone 1 first).
    public static func seconds(_ watts: [Double], ftp: Double) -> [Double] {
        var out = [Double](repeating: 0, count: allCases.count)
        guard ftp > 0 else { return out }
        for w in watts { out[of(watts: w, ftp: ftp).rawValue - 1] += 1 }
        return out
    }

    public static func < (a: PowerZone, b: PowerZone) -> Bool { a.rawValue < b.rawValue }
}

/// Heart-rate zones, as fractions of your maximum heart rate: under 60%, the 60s, 70s, 80s, and 90% up (the same
/// split as `HeartTrace`'s and the ride's heart-rate tile).
public enum HeartZone: Int, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case z1 = 1, z2, z3, z4, z5

    public var id: Int { rawValue }

    /// Where each zone starts, as a fraction of maximum heart rate.
    public static var floors: [Double] { HeartTrace.zoneFloors }

    /// The zone a heart rate is in.
    public static func of(bpm: Double, maxHR: Double) -> HeartZone {
        HeartZone(rawValue: HeartTrace.zone(bpm, maxHR: maxHR)) ?? .z1
    }

    public var floor: Double { Self.floors[rawValue - 1] }
    public var ceiling: Double? { rawValue < Self.floors.count ? Self.floors[rawValue] : nil }

    /// The zone's beats a minute for a maximum heart rate: its first whole beat and its last (zone 5 ends at the maximum;
    /// zone 1 starts at 0).
    public func bpm(maxHR: Double) -> ClosedRange<Int> {
        let low = rawValue == 1 ? 0 : Int((floor * maxHR - 1e-6).rounded(.up))
        let high = ceiling.map { Int(($0 * maxHR - 1e-6).rounded(.up)) - 1 } ?? Int(maxHR.rounded())
        return low...max(low, high)
    }

    /// The power that usually goes with the zone, as a fraction of FTP: about the middle of the matching power zone.
    /// For a workout block aimed at a heart-rate zone, as a starting point; heart rate lags power, so it's a guide.
    public var typicalPower: Double {
        switch self {
        case .z1: 0.45
        case .z2: 0.65
        case .z3: 0.82
        case .z4: 0.96
        case .z5: 1.10
        }
    }

    /// "Recovery", "Endurance"…: the zone's name, in the rider's language.
    public var title: String {
        switch self {
        case .z1: tr("Recovery", comment: "Heart-rate zone 1's name (Fitness page, ride results). Under 12 characters.")
        case .z2: tr("Endurance", comment: "Heart-rate zone 2's name (Fitness page, ride results). Under 12 characters.")
        case .z3: tr("Tempo", comment: "Heart-rate zone 3's name (Fitness page, ride results). Under 12 characters.")
        case .z4: tr("Threshold", comment: "Heart-rate zone 4's name (Fitness page, ride results). Under 12 characters.")
        case .z5: tr("Maximum", comment: "Heart-rate zone 5's name (Fitness page, ride results). Under 12 characters.")
        }
    }

    /// Seconds in each zone, from a ride's heart rate a second at a time (five numbers, zone 1 first; seconds without
    /// a reading aren't counted).
    public static func seconds(_ heart: [Int?], maxHR: Double) -> [Double] { HeartTrace.zoneSeconds(heart, maxHR: maxHR) }

    public static func < (a: HeartZone, b: HeartZone) -> Bool { a.rawValue < b.rawValue }
}
