import Foundation
import BikarCore

/// The standings of every race the server is watching, by the same rules as the phones in it: one `RaceRoster` a race, so in
/// an elimination a rider it has stopped hearing is still in the race, and nobody is put out in their place.
struct RaceBoard {
    private var rosters: [UInt64: RaceRoster] = [:]
    /// The races it's keeping.
    var races: Set<UInt64> { Set(rosters.keys) }

    /// A race's standings now. `riding` is everyone heard in it, each with whether they're still in the pen; `results` and
    /// `crossings` are what has arrived for it, by rider; `leavesOut` says who doesn't count (barred).
    mutating func standings(_ e: EventSpec, riding: [(entrant: Entrant, inPen: Bool)], results: [String: ResultMsg],
                            crossings: [String: [CrossingMsg]], leavesOut: (String) -> Bool, now raceTime: Double) -> [Standing] {
        // An elimination counts riders seen racing, never one still in the pen (who may never set off).
        let here = riding.filter { !(e.mode == .elimination && $0.inPen) && !leavesOut($0.entrant.id) }.map(\.entrant)
        let ids = Set(here.map(\.id)), total = e.raceDistance ?? 0
        let left = results.filter { !ids.contains($0.key) && !leavesOut($0.key) }.map { key, res in
            // A result without a time is a rider who stopped: as far as their laps, not the line (as phones have it).
            Entrant(id: key, name: NameRules.tidy(res.name), flag: FlagChoice.emoji(res.flag), category: res.category, isYou: false, isBot: res.bot == true,
                    progress: res.time != nil ? total : min(Double(max(res.laps, 0)) * total / Double(max(e.laps, 1)), total),
                    crossings: crossings[key] ?? [], gender: res.riderGender, ageBand: res.riderAgeBand)
        }
        return rosters[e.race64, default: RaceRoster()].standings(e, riding: here, left: left, crossings: { crossings[$0] ?? [] },
                                                                  leavesOut: leavesOut, now: raceTime)
    }

    /// Forgets every race but these.
    mutating func keep(_ live: Set<UInt64>) { rosters = rosters.filter { live.contains($0.key) } }
}
