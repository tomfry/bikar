import Foundation

// Wins (docs/ledger.md, "Wins"). A race's results are its finishers' own records: each says the rider's finish time,
// their points, and the place their phone gave them from everyone's signed crossings. The tally can't see the crossings,
// so it orders the results by the race's own rules and believes a result only where it agrees with the others:
//
// - A race is its id (which covers its category, so each category's race is its own). Its mode is the one most of its
//   results name (ties: the first by name); results naming another, and races that aren't races (a group ride), count
//   for nothing.
// - Only people count. Bots' results never reach the ledger (`LedgerRules`), and a key the witness saw as a bot is left out.
// - Finishers are ordered as `RaceScoring` orders them: on points first in a race that scores them, then by time, then
//   by key. Every finisher has finished a race.
// - The first three in that order are on the podium, the first wins, but only if their result is **consistent**: it
//   gives a place, and no other result contradicts it. Two results contradict each other when one claims a place no
//   worse than the other's yet is behind it in the race's order by more than a second (or on fewer points). A result
//   that's contradicted keeps its place in the order but counts for nothing: a made-up win, or a phone that missed the
//   crossings, credits nobody with that place rather than the wrong rider.
extension LedgerTally {
    /// How far apart two finishing times must be (seconds) before their order is taken as meant.
    static let sameTime = 1.0

    static func riderTallies(_ results: [(LedgerRecord, ResultMsg)], people: People, issued: Int) -> [RiderTally] {
        struct Counts {
            var races = 0
            var wins = 0
            var podiums = 0
        }
        var counts: [String: Counts] = [:]
        var byRace: [UInt64: [(writer: Data, msg: ResultMsg)]] = [:]
        for (r, m) in results where !people.isBot(r.writer) && m.bot != true { byRace[m.race, default: []].append((r.writer, m)) }

        for race in byRace.keys.sorted() {
            let list = byRace[race] ?? []
            guard let mode = raceMode(list.map(\.msg.mode)), mode.isRace else { continue }
            let finishers = list.filter { $0.msg.mode == mode.wireName && $0.msg.time != nil }.sorted { a, b in
                ahead(a.msg, of: b.msg, points: mode.scoresPoints, by: 0) || (!ahead(b.msg, of: a.msg, points: mode.scoresPoints, by: 0)
                    && a.writer.lexicographicallyPrecedes(b.writer))
            }
            for f in finishers { counts[rider(f.writer), default: Counts()].races += 1 }
            let msgs = finishers.map(\.msg)
            for (i, f) in finishers.prefix(3).enumerated() where consistent(i, among: msgs, points: mode.scoresPoints) {
                counts[rider(f.writer), default: Counts()].podiums += 1
                if i == 0 { counts[rider(f.writer), default: Counts()].wins += 1 }
            }
        }
        return counts.map { RiderTally(rider: $0.key, races: $0.value.races, wins: $0.value.wins, podiums: $0.value.podiums, issued: issued) }
    }

    private static func rider(_ key: Data) -> String { String(key.hex.prefix(16)) }

    /// The mode most of a race's results name, ties going to the first by name.
    static func raceMode(_ names: [String]) -> RideMode? {
        var n: [String: Int] = [:]
        for s in names { n[s, default: 0] += 1 }
        guard let top = n.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
        return RideMode(wireName: top.key)
    }

    /// Whether `a` finished ahead of `b` by the race's rules, by more than `by` seconds where it's down to time.
    static func ahead(_ a: ResultMsg, of b: ResultMsg, points: Bool, by: Double) -> Bool {
        if points, a.points != b.points { return a.points > b.points }
        guard let ta = a.time, let tb = b.time else { return a.time != nil && b.time == nil }
        return ta < tb - by
    }

    /// Whether the result at `index` gives a place that no other result contradicts: none claims a place no better
    /// than it while finishing ahead of it, nor a place no worse while finishing behind.
    static func consistent(_ index: Int, among all: [ResultMsg], points: Bool) -> Bool {
        let a = all[index]
        guard let pa = a.place else { return false }
        for (j, b) in all.enumerated() where j != index {
            guard let pb = b.place else { continue }
            if pb >= pa, ahead(b, of: a, points: points, by: sameTime) { return false }
            if pb <= pa, ahead(a, of: b, points: points, by: sameTime) { return false }
        }
        return true
    }
}
