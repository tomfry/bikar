import Foundation

/// The World Championships: once a month, a race for each category on the public calendar, riding with others (bots fill
/// the field as in any calendar race). It's in the calendar's own rules (`EventCalendar.regular`), so every phone works
/// out the same race from the clock, and nothing in bikar.app's status file can make one, move one or take its slot.
///
/// - **When:** the last Saturday of every month, 18:00 UTC (the hour before the series stage).
/// - **What:** a scratch race of about 36 km on one of the home maps (`EventCalendar.homeMaps`), month by month in turn,
///   run as four category races like any calendar race. Its race ID ends `|worlds <month>` ("2026-11").
/// - **The title:** the first person over the line in each category's race (bots ride it, but a bot can't hold a title)
///   is that category's world champion and wears the neon jersey (Bikar's own, never the UCI's rainbow bands) until
///   the next Worlds starts. Former champions keep neon cuffs for life.
public enum Worlds {
    /// The hour (UTC) it starts, on the last Saturday of the month.
    public static let hour = 18
    /// About how far it is: laps of the map, rounded as the calendar rounds every race.
    public static let km = 36.0

    private static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    // MARK: Months

    /// "2026-11": the month (UTC) of a date.
    public static func month(of date: Date) -> String {
        let c = utc.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    static func parts(_ month: String) -> (year: Int, month: Int)? {
        let p = month.split(separator: "-")
        guard p.count == 2, p[0].count == 4, p[1].count == 2, let y = Int(p[0]), let m = Int(p[1]), (2000...9999).contains(y),
              (1...12).contains(m) else { return nil }
        return (y, m)
    }

    static func name(_ year: Int, _ month: Int) -> String { String(format: "%04d-%02d", year, month) }

    /// The month after.
    public static func after(_ month: String) -> String? {
        guard let (y, m) = parts(month) else { return nil }
        return m == 12 ? name(y + 1, 1) : name(y, m + 1)
    }

    /// The month before.
    public static func before(_ month: String) -> String? {
        guard let (y, m) = parts(month) else { return nil }
        return m == 1 ? name(y - 1, 12) : name(y, m - 1)
    }

    // MARK: When

    /// When a month's Worlds starts: its last Saturday, 18:00 UTC.
    public static func start(year: Int, month: Int) -> Date {
        let cal = utc
        let (ny, nm) = month == 12 ? (year + 1, 1) : (year, month + 1)
        let firstOfNext = cal.date(from: DateComponents(year: ny, month: nm, day: 1, hour: hour))!
        let lastDay = cal.date(byAdding: .day, value: -1, to: firstOfNext)!
        // Saturday is weekday 7: back from the month's last day to its last Saturday.
        let back = cal.component(.weekday, from: lastDay) % 7
        return cal.date(byAdding: .day, value: -back, to: lastDay)!
    }

    public static func start(month: String) -> Date? { parts(month).map { start(year: $0.year, month: $0.month) } }

    /// When the title won at a month's Worlds runs out: the next Worlds' start.
    public static func until(_ month: String) -> Date? { after(month).flatMap(start(month:)) }

    /// Whether a calendar slot starting at `start` is a Worlds.
    public static func isSlot(_ start: Date) -> Bool { Self.start(month: month(of: start)) == start }

    /// The month of the latest Worlds that has started by `date`.
    public static func latest(atOrBefore date: Date) -> String {
        let m = month(of: date)
        if let s = start(month: m), s <= date { return m }
        return before(m) ?? m
    }

    /// The first Worlds to start after `date`.
    public static func next(after date: Date) -> Date {
        let m = month(of: date)
        if let s = start(month: m), s > date { return s }
        return after(m).flatMap(start(month:)) ?? date
    }

    // MARK: The race

    /// The Worlds at `start` (a Worlds slot): open, so the calendar lists it once; it runs as a race per category
    /// (`EventSpec.race(for:)`).
    static func event(at start: Date) -> EventSpec {
        let m = month(of: start)
        let home = EventCalendar.homeMaps
        let index = parts(m).map { $0.year * 12 + $0.month - 1 } ?? 0
        var e = EventCalendar.race(.scratch, home[((index % home.count) + home.count) % home.count], km: km, start)
        e.worlds = m
        return e
    }

    /// A month's Worlds (open), as the calendar has it.
    public static func event(month: String) -> EventSpec? {
        start(month: month).map(event(at:))
    }

    /// Who takes a category's title from its Worlds race's standings: the first person over the line. Bots ride the
    /// Worlds and are placed like anyone, but a bot can't hold a title (a fill bot rides one race), so the title goes
    /// to the best-placed person who finished. Standings come from `RaceScoring.standings` over the signed crossings
    /// and results of riders seen in the race (`RaceEntrants`), as for any race, so every phone in it agrees.
    public static func champion(_ standings: [Standing]) -> Standing? {
        standings.sorted { $0.position < $1.position }.first { !$0.isBot && $0.time != nil }
    }
}

// MARK: - Titles

/// A world title: the month's Worlds and the category won, written "2026-11-B" on cards and in progress.
public struct WorldTitle: Hashable, Comparable, Sendable {
    public var month: String
    public var category: RiderCategory

    public init(month: String, category: RiderCategory) {
        self.month = month
        self.category = category
    }

    public init?(code: String) {
        guard code.utf8.count <= 16, let dash = code.lastIndex(of: "-"),
              let c = RiderCategory(rawValue: String(code[code.index(after: dash)...])) else { return nil }
        let m = String(code[..<dash])
        guard Worlds.parts(m) != nil else { return nil }
        month = m
        category = c
    }

    public var code: String { "\(month)-\(category.rawValue)" }
    /// When the Worlds it was won at started.
    public var start: Date? { Worlds.start(month: month) }
    /// When the next Worlds starts, and the neon jersey goes to its winner.
    public var until: Date? { Worlds.until(month) }
    /// The neon jersey is worn from the Worlds until the next one.
    public func isWorn(at now: Date) -> Bool {
        guard let s = start, let u = until else { return false }
        return now >= s && now < u
    }

    /// The race it was won in.
    public var race: EventSpec? { Worlds.event(month: month)?.race(for: category) }

    public static func < (a: WorldTitle, b: WorldTitle) -> Bool {
        a.month != b.month ? a.month < b.month : a.category.rawValue < b.category.rawValue
    }

    /// The most titles a card claims.
    public static let maxClaims = PeerCard.maxWorldClaims

    /// What a card says (`PeerCard.worlds`): the newest titles, up to `maxClaims`; nil with none.
    public static func claims(_ codes: some Sequence<String>) -> [String]? {
        let t = codes.compactMap(WorldTitle.init(code:)).sorted(by: >).prefix(maxClaims).map(\.code)
        return t.isEmpty ? nil : Array(t)
    }
}

/// What a rider wears for their world titles: the neon jersey while one is current, neon cuffs for any.
public struct WornTitles: Equatable, Sendable {
    /// The title whose neon jersey they wear now.
    public var neon: WorldTitle?
    /// Neon bands on the sleeves and collar, on any jersey: they've won a Worlds.
    public var cuffs: Bool

    public init(neon: WorldTitle? = nil, cuffs: Bool = false) {
        self.neon = neon
        self.cuffs = cuffs
    }

    public static let none = WornTitles()

    /// From the titles held: the current one's neon jersey, and cuffs for any.
    public static func of(_ titles: [WorldTitle], now: Date) -> WornTitles {
        WornTitles(neon: titles.filter { $0.isWorn(at: now) }.max(), cuffs: !titles.isEmpty)
    }

    /// Your own, from your progress (titles your own phone saw you win).
    public static func mine(_ codes: some Sequence<String>, now: Date) -> WornTitles {
        of(codes.compactMap(WorldTitle.init(code:)), now: now)
    }

    /// Another rider's, from their card's claims (`PeerCard.worlds`): only the titles this phone saw them win
    /// (`WorldsWitness`). A claim this phone can't check isn't drawn.
    public static func verified(claims: [String]?, key: String, witness: WorldsWitness, now: Date) -> WornTitles {
        let held = (claims ?? []).prefix(WorldTitle.maxClaims).compactMap(WorldTitle.init(code:)).filter { witness.saw($0, wonBy: key) }
        return of(held, now: now)
    }
}

/// The Worlds this phone has seen decided: for each race it rode, who won it by its own standings (`Worlds.champion`).
/// What lets it believe a card's claim to a title (`WornTitles.verified`). Kept on the device, the newest 96.
public struct WorldsWitness: Codable, Equatable, Sendable {
    /// By title ("2026-11-B"): the winner's key, as lower-case hex.
    public private(set) var winners: [String: String] = [:]
    public static let limit = 96

    public init() {}

    public mutating func note(_ title: WorldTitle, winner key: String) {
        winners[title.code] = key.lowercased()
        if winners.count > Self.limit {
            for old in winners.keys.sorted().prefix(winners.count - Self.limit) { winners[old] = nil }
        }
    }

    public func winner(of title: WorldTitle) -> String? { winners[title.code] }
    public func saw(_ title: WorldTitle, wonBy key: String) -> Bool { winners[title.code] == key.lowercased() }
}

// MARK: - The weekly series' table

/// A weekly series' points table, from the signed results a phone has seen (as the series card shows it): 26 less the
/// place for each stage finished, from 0.
public enum SeriesTable {
    /// Points by rider key. `results` is keyed `<key>|<race>` (`NetworkService.seriesResults`). People only: a bot can't
    /// win a series any more than a title.
    public static func points(_ results: [String: ResultMsg]) -> [String: Int] {
        var t: [String: Int] = [:]
        for (k, r) in results where r.bot != true {
            guard let place = r.place else { continue }
            t[String(k.split(separator: "|").first ?? ""), default: 0] += max(0, 26 - place)
        }
        return t
    }

    /// Which of a series' stages (1 Monday to 7 Sunday) a race is: one of the stage's category races, or a heat of one
    /// (`EventSpec.heat`). Nil for any other race: a result can name a series and a race that never was.
    public static func stage(of race: UInt64, in series: String) -> Int? {
        if let hit = stagesBox.withLock({ $0[series] }) { return hit[race] }
        let made = stages(of: series)
        stagesBox.withLock {
            if $0.count >= 16 { $0.removeAll() }
            $0[series] = made
        }
        return made[race]
    }

    private static let stagesBox = LockedBox<[String: [UInt64: Int]]>([:])
    /// How long after a stage its heats are looked for: they run until the calendar's next race, never this long.
    static let heatMinutes = 120

    private static func stages(of series: String) -> [UInt64: Int] {
        let p = series.components(separatedBy: "-W")
        guard p.count == 2, let year = Int(p[0]), let week = Int(p[1]), (2000...9999).contains(year), (1...53).contains(week) else { return [:] }
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        guard let monday = cal.date(from: DateComponents(hour: 19, weekday: 2, weekOfYear: week, yearForWeekOfYear: year)) else { return [:] }
        var out: [UInt64: Int] = [:]
        for day in 0..<7 {
            let start = monday.addingTimeInterval(Double(day) * 86_400)
            let e = EventCalendar.regular(slot: Int(start.timeIntervalSince1970 / EventCalendar.slot))
            guard e.series == series, let stage = e.stage else { continue }
            for race in e.categoryRaces {
                out[race.race64] = stage
                for m in 1...heatMinutes { out[race.heat(at: start.addingTimeInterval(Double(m) * 60)).race64] = stage }
            }
        }
        return out
    }

    /// Takes a rider's result into a series' table (keyed `<key>|<race>`), if it's from one of the series' stages: one
    /// row a rider a stage, their newest result of a race, and the better placed of two races of the same stage. So one
    /// rider can't fill the table or score a stage twice, and every phone keeps the same row whichever came first.
    /// Returns whether the table changed; a full table (`limit`) takes no new rows.
    public static func take(_ m: ResultMsg, key: String, series: String, into table: inout [String: ResultMsg], limit: Int) -> Bool {
        guard let stage = stage(of: m.race, in: series) else { return false }
        let id = "\(key)|\(m.race)"
        if table[id] == nil {
            let other = table.first { $0.key.hasPrefix(key + "|") && $0.key != id && Self.stage(of: $0.value.race, in: series) == stage }
            if let other {
                let mine = (m.place ?? .max, m.race), held = (other.value.place ?? .max, other.value.race)
                guard mine < held else { return false }
                table[other.key] = nil
            }
            guard table.count < limit else { return false }
        }
        guard table[id] != m else { return false }
        table[id] = m
        return true
    }

    /// Whether a series ("2026-W45") is over at `now`: its week has ended.
    public static func isOver(_ series: String, now: Date) -> Bool { series < EventCalendar.series(at: now) }

    /// The series over by `now` that `key` won: top of the table, alone.
    public static func won(by key: String, in all: [String: [String: ResultMsg]], now: Date) -> [String] {
        all.compactMap { s, results -> String? in
            guard isOver(s, now: now) else { return nil }
            let t = points(results)
            guard let mine = t[key], mine > 0, t.allSatisfy({ $0.key == key || $0.value < mine }) else { return nil }
            return s
        }.sorted()
    }
}
