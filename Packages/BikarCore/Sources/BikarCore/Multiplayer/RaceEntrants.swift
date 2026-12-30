import Foundation

/// Who this phone has seen riding in a race, and so whose crossings, results and start it counts.
///
/// Anyone can make a key and sign a CROSSING or a RESULT with it, so a race's messages count only from a rider seen
/// in that race: a card that passed the network's checks (its proof of work), with a state that said this race. A
/// message from a rider not seen yet waits (a few per rider, a few hundred in all) and counts once they're seen: a
/// late joiner often hears a rider's crossings before their state.
public struct RaceEntrants: Sendable {
    public private(set) var race: UInt64 = 0
    private var seen: Set<Data> = []
    private var waiting: [Data: [NetEvent]] = [:]
    private var waitingCount = 0

    public static let maxWaitingEach = 64
    public static let maxWaiting = 512

    /// More crossings than any race has for one rider (63 laps, each with its line and a banner or two for every
    /// climb and sprint). The standings go through them at every update, so a rider can't send them without end.
    public static let maxCrossingsEach = 1_024

    public init() {}

    /// Keeps a crossing of a rider's, once, as far as there's room.
    public static func keep(_ m: CrossingMsg, in list: inout [CrossingMsg]) {
        guard list.count < maxCrossingsEach, !list.contains(m) else { return }
        list.append(m)
    }

    /// Whether `key` has been seen riding in the race.
    public func contains(_ key: Data) -> Bool { seen.contains(key) }

    private mutating func use(_ race: UInt64) {
        guard race != self.race else { return }
        self = RaceEntrants()
        self.race = race
    }

    /// Notes the riders a snapshot shows in `race`. Returns the messages that were waiting for them, which count now.
    public mutating func note(_ peers: [PeerSnapshot], race: UInt64) -> [NetEvent] {
        use(race)
        guard race != 0 else { return [] }
        var released: [NetEvent] = []
        for p in peers where p.card != nil && p.state?.race == race && !seen.contains(p.key) {
            seen.insert(p.key)
            if let w = waiting.removeValue(forKey: p.key) {
                waitingCount -= w.count
                released += w
            }
        }
        return released
    }

    /// Whether a message counts now, for the race being ridden. A crossing, result or start for `race` from a rider not
    /// seen in it is held back (and handed back by `note` once they are); every other message counts as it is.
    public mutating func admit(_ e: NetEvent, race: UInt64) -> Bool {
        use(race)
        let from: Data
        switch e {
        case .crossing(let f, let m) where m.race == race && race != 0: from = f
        case .result(let f, let m) where m.race == race && race != 0: from = f
        case .start(let f, let m) where m.race == race && race != 0: from = f
        default: return true
        }
        guard !seen.contains(from) else { return true }
        if waitingCount < Self.maxWaiting, waiting[from, default: []].count < Self.maxWaitingEach {
            waiting[from, default: []].append(e)
            waitingCount += 1
        }
        return false
    }
}
