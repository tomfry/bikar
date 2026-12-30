import Foundation

// MARK: - The race story

/// What your device saw each second of a race: enough to tell you afterwards how it unfolded.
public struct RaceLog: Codable, Sendable, Equatable {
    public struct Second: Codable, Sendable, Equatable {
        /// Race time, seconds, and race distance, metres.
        public var t: Double
        public var at: Double
        /// Your reserve, 0…1.
        public var matches: Double
        public var drafting: Bool
        /// On the front of your group (nobody just ahead of you in it, someone just behind).
        public var front: Bool
        /// Riders in your group (you included), and in the race's front group.
        public var group: Int
        public var lead: Int
        /// Seconds to the group ahead of yours (nil when yours is the front group).
        public var gapAhead: Double?

        public init(
            t: Double, at: Double, matches: Double, drafting: Bool, front: Bool, group: Int, lead: Int,
            gapAhead: Double? = nil) {
            self.t = t
            self.at = at
            self.matches = matches
            self.drafting = drafting
            self.front = front
            self.group = group
            self.lead = lead
            self.gapAhead = gapAhead
        }
    }
    public var seconds: [Second] = []

    public mutating func add(_ s: Second) { seconds.append(s) }

    public init(seconds: [Second] = []) {
        self.seconds = seconds
    }
}

/// Your race, told back to you: where it split and which side you were on, how much you sat in and how much work
/// you did, when you emptied the tank, how it was won, and one thing to try next time. A loss you can explain is a
/// problem you can solve next time.
public enum RaceStory {
    public struct Line: Sendable, Equatable, Identifiable {
        public var id: String { text }
        public var symbol: String
        public var text: String
    }

    public struct Telling: Sendable, Equatable {
        public var lines: [Line]
        /// One thing to try next time.
        public var tip: String?
    }

    public static func tell(_ log: RaceLog, standings: [Standing], me: String) -> Telling {
        let s = log.seconds
        guard s.count >= 30 else { return Telling(lines: [], tip: nil) }
        var lines: [Line] = []
        func km(_ m: Double) -> String { tr("\(Format.number(m / 1000, decimals: 1)) km", comment: "A distance in kilometres: %@ is the number (12.5).") }

        // The split: the first time you were behind a gap that lasted.
        var split: RaceLog.Second?
        var run = 0
        for (i, x) in s.enumerated() {
            if let g = x.gapAhead, g > 3 { run += 1 } else { run = 0 }
            if run == 45 { split = s[i - 44]; break }
        }
        if let sp = split {
            let text = sp.matches < 0.2
                ? tr("The race split at \(km(sp.at)) and you were behind it, with your matches gone.",
                     comment: "The race's story on the results: %@ is where (4.2 km). 'Matches' are your hard efforts left (the matches gauge).")
                : tr("The race split at \(km(sp.at)) and you were behind it.", comment: "The race's story on the results: %@ is where (4.2 km).")
            lines.append(Line(symbol: "scissors", text: text))
        } else if s.filter({ $0.gapAhead == nil }).count > s.count * 9 / 10 {
            lines.append(Line(symbol: "person.3.fill", text: tr("You stayed in the front group all race.")))
        }

        // Shelter and work.
        let draft = Double(s.filter(\.drafting).count) / Double(s.count)
        lines.append(Line(symbol: "wind", text: tr("You sat in the draft for \(Int((draft * 100).rounded()))% of the race.", comment: "The race's story: %lld is a percentage.")))
        let front = s.filter(\.front).count
        let early = s.prefix(600).filter(\.front).count
        if early >= 120 {
            lines.append(Line(symbol: "figure.outdoor.cycle", text: tr("You were on the front for \(early / 60) of the first \(min(s.count, 600) / 60) minutes.",
                                                                    comment: "The race's story: minutes on the front, then of how many minutes.")))
        } else if front >= 60 {
            lines.append(Line(symbol: "figure.outdoor.cycle", text: front / 60 == 1 ? tr("You did 1 minute on the front.")
                : tr("You did \(front / 60) minutes on the front.", comment: "The race's story: %lld is a number of minutes (2 or more).")))
        }

        // Emptying the tank.
        var empties: [Double] = []
        var low = false
        for x in s {
            if x.matches < 0.1 && !low { empties.append(x.at); low = true }
            if x.matches > 0.3 { low = false }
        }
        if !empties.isEmpty {
            let wheres = empties.prefix(3).map(km).joined(separator: ", ")
            lines.append(Line(symbol: "flame.fill", text: empties.count == 1
                ? tr("You emptied your matches once, at \(wheres).", comment: "The race's story: %@ is where (12.5 km). 'Matches' are your hard efforts left.")
                : tr("You emptied your matches \(empties.count) times (\(wheres)).", comment: "The race's story: how many times, then where (4.1 km, 9.8 km).")))
        }

        // How it was won.
        let times = standings.compactMap { r in r.time.map { (r, $0) } }.sorted { $0.1 < $1.1 }
        if let w = times.first {
            if times.count >= 2, times[1].1 - w.1 >= 3 {
                let clear = Int((times[1].1 - w.1).rounded())
                lines.append(Line(symbol: "trophy.fill", text: w.0.isYou
                    ? tr("You won alone, \(clear) s clear.", comment: "The race's story: %lld is seconds ahead of the next rider.")
                    : tr("\(w.0.name) won alone, \(clear) s clear.", comment: "The race's story: a rider's name, then seconds ahead of the next rider.")))
            } else {
                let group = times.filter { $0.1 - w.1 < 2 }.count
                lines.append(Line(symbol: "trophy.fill", text: w.0.isYou
                    ? tr("You won the sprint from a group of \(group).", comment: "The race's story: %lld is how many riders were in the group.")
                    : tr("\(w.0.name) won the sprint from a group of \(group).", comment: "The race's story: a rider's name, then how many were in the group.")))
            }
        }
        if let line = RaceRankings.placesLine(of: me, in: standings) {
            lines.append(Line(symbol: "flag.checkered", text: tr("You finished \(line).", comment: "The race's story: %@ is your place (2nd of 3 people · 5th of 12).")))
        }

        // One thing to try.
        var tip: String?
        let frontShare = Double(front) / Double(s.count)
        if let sp = split, sp.matches < 0.25 {
            tip = tr("Save a match: you were empty when the group went. Sit in for longer before you spend it.",
                     comment: "A tip after a race. 'A match' is a hard effort (the matches gauge); 'sit in' is riding in the draft.")
        } else if frontShare > 0.25 {
            tip = tr("Sit in more: you were on the front for \(Int((frontShare * 100).rounded()))% of the race. Let others do some of the work.",
                     comment: "A tip after a race: %lld is a percentage. 'Sit in' is riding in the draft behind others.")
        } else if draft < 0.5 {
            tip = tr("Find a wheel: you were out in the wind for most of it. Ride right behind someone and ease off until you hold the gap.",
                     comment: "A tip after a race. 'Find a wheel' means ride close behind another rider.")
        } else if let me = standings.first(where: { $0.isYou }), let mt = me.time, let w = times.first, !w.0.isYou, me.position <= 5, mt - w.1 < 2 {
            // Beaten in the sprint (someone else won it), but only just.
            tip = tr("You were close in the sprint: try going a few seconds earlier, from a wheel, next time.")
        } else if split != nil {
            tip = tr("Watch the front when the road changes: splits happen on climbs and after the sprints.")
        }
        return Telling(lines: lines, tip: tip)
    }
}

// MARK: - Rivals

/// Your record against one rival: solo rivals by their id, riders you've raced with others by `RaceRivals.id`.
public struct HeadToHead: Codable, Hashable, Sendable {
    public var wins = 0
    public var losses = 0

    public init(wins: Int = 0, losses: Int = 0) {
        self.wins = wins
        self.losses = losses
    }
}

/// The riders you keep meeting: your record against each (kept with your progress and synced, as the solo rivals'
/// is), and the two or three closest to you. A bot rival is its cast member, so it's the same rival whoever's machine
/// rides it; a person is their key.
public enum RaceRivals {
    public static let prefix = "race:"

    public static func id(cast: String?, key: String) -> String { cast.map { "\(prefix)cast:\($0)" } ?? "\(prefix)\(key)" }

    /// Who you beat and who beat you in a race you finished (only riders who finished, or who you finished ahead of).
    public static func outcomes(_ standings: [Standing], me: String, cast: (String) -> String?) -> [String: Bool] {
        guard let mine = standings.first(where: { $0.id == me }), mine.time != nil else { return [:] }
        var out: [String: Bool] = [:]
        for r in standings where r.id != me {
            let beat = r.position > mine.position
            guard beat || r.time != nil else { continue }
            out[id(cast: cast(r.id), key: r.id)] = beat
        }
        return out
    }

    /// Your rivals: riders you've met at least twice, the closest records first, then the most meetings.
    public static func pick(_ records: [String: HeadToHead], count: Int = 3) -> [String] {
        records.filter { $0.key.hasPrefix(prefix) && $0.value.wins + $0.value.losses >= 2 }
            .sorted {
                let a = abs($0.value.wins - $0.value.losses), b = abs($1.value.wins - $1.value.losses)
                if a != b { return a < b }
                let m = $0.value.wins + $0.value.losses, n = $1.value.wins + $1.value.losses
                return m != n ? m > n : $0.key < $1.key
            }
            .prefix(count).map(\.key)
    }

    /// "You lead Mara Bot 3–2", "Mara Bot leads you 3–2", "All square with Mara Bot, 2–2".
    public static func line(_ h: HeadToHead, name: String) -> String {
        if h.wins > h.losses {
            return tr("You lead \(name) \(h.wins)–\(h.losses)", comment: "Head to head with a rival: their name, then your wins–their wins.")
        }
        if h.losses > h.wins {
            return tr("\(name) leads you \(h.losses)–\(h.wins)", comment: "Head to head with a rival: their name, then their wins–your wins.")
        }
        return tr("All square with \(name), \(h.wins)–\(h.losses)", comment: "Head to head with a rival, level: their name, then the score.")
    }
}
