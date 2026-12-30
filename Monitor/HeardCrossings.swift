import Foundation
import BikarCore

/// The crossings riders have sent, by race and rider, for working out standings. Anyone on the network can send them, so
/// it holds only so many: the same one heard again counts once, and one rider can fill neither a race nor the memory.
struct HeardCrossings {
    /// Far more than any race has: a hundred laps with nine banners and a line on each.
    static let perRider = 1_000
    /// Races one rider's crossings are kept for (between tidyings: `keep`).
    static let racesPerRider = 8

    private(set) var races: [UInt64: [String: [CrossingMsg]]] = [:]

    subscript(race: UInt64) -> [String: [CrossingMsg]] { races[race] ?? [:] }

    /// Whether it was taken (false for one heard before, or one too many).
    @discardableResult
    mutating func add(_ m: CrossingMsg, from rider: String) -> Bool {
        let had = races[m.race]?[rider] ?? []
        guard had.count < Self.perRider, !had.contains(m) else { return false }
        if had.isEmpty, races.values.count(where: { $0[rider] != nil }) >= Self.racesPerRider { return false }
        races[m.race, default: [:]][rider, default: []].append(m)
        return true
    }

    /// Forgets every race but these.
    mutating func keep(_ live: Set<UInt64>) { races = races.filter { live.contains($0.key) } }
}

/// The results riders have sent, by race and rider. A rider's newest `racesPerRider` are held: one more takes the place of
/// that rider's own oldest, never anyone else's.
struct HeardResults {
    /// Far more than anyone finishes before old races are forgotten (`keep`, once a minute, holds about three hours' races).
    static let racesPerRider = 32

    private var races: [UInt64: [String: ResultMsg]] = [:]
    /// Each rider's races, oldest first.
    private var order: [String: [UInt64]] = [:]

    subscript(race: UInt64) -> [String: ResultMsg] { races[race] ?? [:] }

    /// The same race again is that result put right.
    mutating func add(_ m: ResultMsg, from rider: String) {
        if races[m.race]?[rider] == nil {
            order[rider, default: []].append(m.race)
            if order[rider, default: []].count > Self.racesPerRider, let old = order[rider]?.removeFirst() {
                races[old]?[rider] = nil
                if races[old]?.isEmpty == true { races[old] = nil }
            }
        }
        races[m.race, default: [:]][rider] = m
    }

    /// Forgets every race but these.
    mutating func keep(_ live: Set<UInt64>) {
        races = races.filter { live.contains($0.key) }
        order = order.compactMapValues { let left = $0.filter(live.contains); return left.isEmpty ? nil : left }
    }
}
