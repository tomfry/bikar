import Foundation
#if canImport(simd)
import simd
#endif

/// W/kg categories, as most racing platforms use them.
public enum RiderCategory: String, CaseIterable, Codable, Sendable {
    case a = "A", b = "B", c = "C", d = "D"

    public static func of(ftp: Double, weightKg: Double) -> RiderCategory {
        let wkg = ftp / max(weightKg, 1)
        if wkg >= 4.0 { return .a }
        if wkg >= 3.2 { return .b }
        if wkg >= 2.5 { return .c }
        return .d
    }

    /// The W/kg a category tops out at (A has no ceiling).
    public var ceiling: Double? {
        switch self {
        case .a: nil
        case .b: 4.0
        case .c: 3.2
        case .d: 2.5
        }
    }

    /// Too strong for the category: best 20 minutes over 105% of the ceiling, or best 5 minutes over 120%.
    public func isOutOf(best20: Double, best5: Double, weightKg: Double) -> Bool {
        guard let l20 = limit20, let l5 = limit5, weightKg > 0 else { return false }
        return best20 / weightKg > l20 || best5 / weightKg > l5
    }

    /// The best 20 minutes (W/kg) above which you're too strong for the category: 105% of its ceiling.
    public var limit20: Double? { ceiling.map { $0 * 1.05 } }
    /// The same for the best 5 minutes: 120% of the ceiling.
    public var limit5: Double? { ceiling.map { $0 * 1.2 } }

    /// 0 for D up to 3 for A: a higher rank is a stronger category.
    public var rank: Int {
        switch self {
        case .d: 0
        case .c: 1
        case .b: 2
        case .a: 3
        }
    }

    /// The next category up (none above A).
    public var up: RiderCategory? {
        switch self {
        case .d: .c
        case .c: .b
        case .b: .a
        case .a: nil
        }
    }

    /// The races you may ride: your own category's and any above it ("racing up"). Never one below.
    public var raceable: [RiderCategory] { RiderCategory.allCases.filter { $0 >= self }.sorted() }

    /// Chase races: slower categories set off first, by about the time they'd lose over the distance.
    public func chaseHeadStart(km: Double) -> Double {
        let perKm: Double = switch self {
        case .a: 0
        case .b: 9
        case .c: 18
        case .d: 28
        }
        return (perKm * km).rounded()
    }
}

/// Weaker to stronger: D < C < B < A, so `max` gives the stronger category.
extension RiderCategory: Comparable {
    public static func < (a: RiderCategory, b: RiderCategory) -> Bool { a.rank < b.rank }
}

/// Your earned racing category, kept with your progress and merged across your devices (`ProgressMerge`).
///
/// - `promoted`: every category you've been promoted into, with the date. Devices' sets are joined (the
///   earliest date kept), so the highest category on any device wins and a promotion is never undone.
/// - `points`: category points earned while you were in each category, summed over devices. Only your current
///   category's count towards the next promotion, so a promotion starts the next category at zero without
///   anything being reset, and two devices crossing 10 points at once still promote you only once.
public struct RacingRecord: Codable, Hashable, Sendable {
    public var promoted: [String: Date] = [:]
    public var points: [String: Int] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        promoted = ((try? c.decodeIfPresent([String: Date].self, forKey: .promoted)) ?? nil) ?? [:]
        points = ((try? c.decodeIfPresent([String: Int].self, forKey: .points)) ?? nil) ?? [:]
    }

    /// The highest category you've been promoted into.
    public var highestPromotion: RiderCategory? { promoted.keys.compactMap(RiderCategory.init(rawValue:)).max() }
}

/// Earning your way up the categories.
///
/// - **Placement:** you start in the category your declared FTP and weight put you in.
/// - **By results:** podiums in the calendar's category races earn points (3, 2, 1, fewer in small fields). Ten
///   points in a category moves you up to the next.
/// - **By performance:** a best 20 or 5 minutes in the last 60 days (from any ride, solo or with others) above
///   your category's limits (`RiderCategory.isOutOf`) moves you up after that ride.
/// - Nothing moves you down.
public enum CategoryLadder {
    public static let pointsToPromotion = 10
    /// Efforts this recent count towards promotion by performance.
    public static let window: TimeInterval = 60 * 86_400
    public static let podiumPoints = [3, 2, 1]
    /// XP for moving up, and for each category point.
    public static let promotionXP = 200
    public static let pointXP = 10

    /// Category points for a place in a race's field (everyone in your category's race, bots included). A podium
    /// needs a field: full points with 8 or more riders, one fewer each with 5–7, two fewer with 2–4 (so winning
    /// a two-rider race is worth 1), and nothing for riding alone.
    public static func points(place: Int, field: Int) -> Int {
        // Last place never scores: you have to beat someone.
        guard field >= 2, place >= 1, place <= podiumPoints.count, place < field else { return 0 }
        let less = field >= 8 ? 0 : (field >= 5 ? 1 : 2)
        return max(0, podiumPoints[place - 1] - less)
    }

    /// Your category: placement, raised to your highest promotion, then up a category for every one where
    /// you've already earned the points.
    public static func category(_ r: RacingRecord, placement: RiderCategory) -> RiderCategory {
        var c = max(placement, r.highestPromotion ?? placement)
        while let up = c.up, (r.points[c.rawValue] ?? 0) >= pointsToPromotion { c = up }
        return c
    }

    /// The category your measured power puts you in at least, starting from `c`: the lowest one whose limits
    /// your best 20 and 5 minutes (watts) don't break.
    public static func byPower(from c: RiderCategory, best20: Double, best5: Double, weightKg: Double) -> RiderCategory {
        var c = c
        while c.isOutOf(best20: best20, best5: best5, weightKg: weightKg), let up = c.up { c = up }
        return c
    }

    /// What one ride does to your record: adds the category points (to `pointsIn`, the category you were in
    /// when you earned them), then promotes you if your power or your points say so. Pure, so the results screen
    /// can show it before the ride is saved, and every device gets the same answer.
    public static func apply(_ r: RacingRecord, placement: RiderCategory, points: Int, pointsIn: RiderCategory?,
                      best20: Double, best5: Double, weightKg: Double?, on date: Date) -> (record: RacingRecord, before: RiderCategory, after: RiderCategory) {
        var r = r
        let before = category(r, placement: placement)
        if points > 0, let cat = pointsIn { r.points[cat.rawValue, default: 0] += points }
        var after = category(r, placement: placement)
        if let w = weightKg, w > 0 { after = byPower(from: after, best20: best20, best5: best5, weightKg: w) }
        // Recorded, so the promotion holds whatever happens to placement or weight, with the day it happened.
        if after > before, r.promoted[after.rawValue] == nil { r.promoted[after.rawValue] = date }
        return (r, before, category(r, placement: placement))
    }
}

/// Where you stand: your category, and what moves you up. "Cat C · 6/10 podium points to B · or 20 min above 3.4 W/kg".
public struct CategoryStatus: Sendable, Equatable {
    public var category: RiderCategory
    /// Category points earned in it so far.
    public var points: Int
    /// The category above (none for A).
    public var next: RiderCategory?
    /// The 20 and 5 minute W/kg (and, with your weight, watts) above which you move up.
    public var wkg20: Double?
    public var wkg5: Double?
    public var watts20: Int?
    public var watts5: Int?

    public init(_ r: RacingRecord, placement: RiderCategory, weightKg: Double) {
        category = CategoryLadder.category(r, placement: placement)
        points = r.points[category.rawValue] ?? 0
        next = category.up
        wkg20 = category.limit20
        wkg5 = category.limit5
        watts20 = wkg20.map { Int(($0 * weightKg).rounded(.up)) }
        watts5 = wkg5.map { Int(($0 * weightKg).rounded(.up)) }
    }

    public var fraction: Double { Double(min(points, CategoryLadder.pointsToPromotion)) / Double(CategoryLadder.pointsToPromotion) }

    /// "6/10 podium points to Cat B" (nil in A, the top).
    public var pointsLine: String? {
        next.map { tr("\(points)/\(CategoryLadder.pointsToPromotion) podium points to Cat \($0.rawValue)",
                      comment: "Racing card: progress to the next category. Placeholders: points so far, points needed, the next category's letter (A–D).") }
    }

    /// "or 20 min above 262 W (3.4 W/kg)".
    public var powerLine: String? {
        guard let w = wkg20 else { return nil }
        let wkg = Format.number(w, decimals: 1)
        guard let watts = watts20 else {
            return tr("or 20 min above \(wkg) W/kg", comment: "Racing card: the other way up a category. %@ is the power in watts per kilogram (3.4).")
        }
        return tr("or 20 min above \(watts) W (\(wkg) W/kg)",
                  comment: "Racing card: the other way up a category. Placeholders: the power in watts (262), then in watts per kilogram (3.4).")
    }

    /// One line: "Cat C · 6/10 podium points to B · or 20 min above 3.4 W/kg".
    public var summary: String {
        guard let n = next, let w = wkg20 else {
            return tr("Cat \(category.rawValue) · the top category", comment: "Racing card, read by VoiceOver: %@ is the category's letter (A).")
        }
        return tr("Cat \(category.rawValue) · \(points)/\(CategoryLadder.pointsToPromotion) podium points to \(n.rawValue) · or 20 min above \(Format.number(w, decimals: 1)) W/kg",
                  comment: "Racing card, read by VoiceOver. Placeholders: the category's letter, points so far, points needed, the next category's letter, the power in W/kg.")
    }
}

/// The matches gauge: W′ balance (Skiba's differential model). Above your FTP you burn W′; below it you
/// get it back, faster the easier you ride.
public struct WPrimeBalance: Sendable {
    public var cp: Double
    public var capacity: Double
    public var balance: Double

    public init(ftp: Double, capacity: Double = 20_000) {
        cp = max(ftp, 50)
        self.capacity = capacity
        balance = capacity
    }

    public var fraction: Double { (balance / capacity).clamped(0, 1) }

    public mutating func update(power: Double, dt: Double) {
        if power > cp {
            balance -= (power - cp) * dt
        } else {
            balance += (capacity - balance) * (cp - power) / capacity * dt
        }
        balance = balance.clamped(0, capacity)
    }
}

/// Drafting with lanes: you only get the slipstream from the rider directly ahead in your lane (or, in a
/// crosswind, the lane the wind pushes their slipstream into).
public enum LaneDraft {
    public static let lanes = -2...2
    public static let laneWidth: Float = 0.9

    /// Which lane the pocket behind a rider in `lane` sits in, given a crosswind (+ from the right, m/s).
    public static func pocket(lane: Int, crosswind: Double) -> Int {
        if crosswind > 4 { return max(lane - 1, -2) }
        if crosswind < -4 { return min(lane + 1, 2) }
        return lane
    }

    /// Drag multiplier for a rider at `s` in `lane`, given the others on the same line (s, lane).
    public static func drag(s: Double, lane: Int, others: [(s: Double, lane: Int)], crosswind: Double, lapLength: Double?) -> Double {
        var best = 1.0
        for o in others where pocket(lane: o.lane, crosswind: crosswind) == lane {
            var gap = o.s - s
            if let L = lapLength, L > 0 {
                if gap < -L / 2 { gap += L } else if gap > L / 2 { gap -= L }
            }
            guard gap > 0.3, gap < 9 else { continue }
            best = min(best, Drafting.factor(gap: gap))
        }
        return max(best, 0.45)
    }
}

/// One rider's scoring record in a race, built from signed crossings.
public struct Entrant: Sendable, Identifiable {
    public var id: String
    public var name: String
    public var flag: String
    public var category: String
    public var isYou: Bool
    public var isBot: Bool
    public var progress: Double
    public var crossings: [CrossingMsg]
    /// What their card says, the age band for the age rankings (`RaceRankings`). Never used for the race itself.
    public var gender: RiderGender? = nil
    public var ageBand: AgeBand? = nil
    /// Who runs a bot (its card's operator), so a rider's own bots can be left out of their category points.
    public var host: String? = nil
    /// False for a fill bot that isn't what its race's place says (`FieldFill.isGenuine`): left out of the standings.
    public var genuine = true

    public init(
        id: String, name: String, flag: String, category: String, isYou: Bool, isBot: Bool, progress: Double,
        crossings: [CrossingMsg], gender: RiderGender? = nil, ageBand: AgeBand? = nil, host: String? = nil,
        genuine: Bool = true) {
        self.id = id
        self.name = name
        self.flag = flag
        self.category = category
        self.isYou = isYou
        self.isBot = isBot
        self.progress = progress
        self.crossings = crossings
        self.gender = gender
        self.ageBand = ageBand
        self.host = host
        self.genuine = genuine
    }
}

public struct Standing: Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var flag: String
    public var category: String
    public var isYou: Bool
    public var isBot: Bool
    public var position: Int
    public var points: Int
    public var time: Double?
    public var progress: Double
    public var eliminatedOnLap: Int?
    public var note: String?
    public var gender: RiderGender? = nil
    public var ageBand: AgeBand? = nil
    public var host: String? = nil

    public init(
        id: String, name: String, flag: String, category: String, isYou: Bool, isBot: Bool, position: Int, points: Int,
        time: Double? = nil, progress: Double, eliminatedOnLap: Int? = nil, note: String? = nil,
        gender: RiderGender? = nil, ageBand: AgeBand? = nil, host: String? = nil) {
        self.id = id
        self.name = name
        self.flag = flag
        self.category = category
        self.isYou = isYou
        self.isBot = isBot
        self.position = position
        self.points = points
        self.time = time
        self.progress = progress
        self.eliminatedOnLap = eliminatedOnLap
        self.note = note
        self.gender = gender
        self.ageBand = ageBand
        self.host = host
    }
}

public enum RaceScoring {
    public static let sprintPoints = [5, 3, 2, 1]
    public static let finishPoints = [10, 6, 4, 3, 2, 1]

    /// Standings for an event from everyone's crossings. Every phone runs the same function on the same
    /// signed records, so they agree. In a category race, a rider whose card says a stronger category is
    /// racing down and is left out (riders racing up are in). Crossings that couldn't have happened don't count
    /// (`CrossingRules`).
    public static func standings(_ event: EventSpec, _ entrants: [Entrant], now raceTime: Double) -> [Standing] {
        var record = EliminationRecord()
        return standings(event, entrants, now: raceTime, record: &record)
    }

    /// The same, for a race followed as it's ridden: `record` keeps an elimination's settled laps (`RaceRoster`).
    static func standings(_ event: EventSpec, _ entrants: [Entrant], now raceTime: Double, record: inout EliminationRecord) -> [Standing] {
        let rules = CrossingRules(event)
        let entrants = entrants.filter { event.admits($0.category) && $0.genuine }.map { e in
            var e = e
            if let rules { e.crossings = e.crossings.filter { rules.allows($0, now: raceTime) } }
            return e
        }
        // A rider who sent two finishes has the earlier, whichever arrived first.
        func finish(_ e: Entrant) -> Double? { e.crossings.filter { $0.kind == .finish }.map(\.time).min() }
        var points: [String: Int] = [:]
        if event.mode.scoresPoints {
            // One crossing per rider per banner (their earliest): a rider who sends several can't fill the podium.
            var groups: [String: [String: Double]] = [:]
            for e in entrants {
                for c in e.crossings where c.kind == .sprint || c.kind == .kom {
                    let banner = "\(c.kind.rawValue)|\(c.index)|\(c.lap)"
                    groups[banner, default: [:]][e.id] = min(groups[banner]?[e.id] ?? .infinity, c.time)
                }
            }
            for list in groups.values {
                for (i, x) in list.map({ ($0.key, $0.value) }).sorted(by: { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }).prefix(sprintPoints.count).enumerated() {
                    points[x.0, default: 0] += sprintPoints[i]
                }
            }
            var finishers: [(String, Double)] = []
            for e in entrants {
                if let t = finish(e) { finishers.append((e.id, t)) }
            }
            // Ties broken by id, as at the banners: every phone gets the same order whatever order riders came in.
            for (i, x) in finishers.sorted(by: { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }).prefix(finishPoints.count).enumerated() {
                points[x.0, default: 0] += finishPoints[i]
            }
        }
        let eliminated = event.mode == .elimination ? eliminations(event, entrants, now: raceTime, record: &record) : [:]

        var rows: [Standing] = entrants.map { e in
            Standing(id: e.id, name: e.name, flag: e.flag, category: e.category, isYou: e.isYou, isBot: e.isBot, position: 0,
                     points: points[e.id] ?? 0, time: finish(e), progress: e.progress,
                     eliminatedOnLap: eliminated[e.id], note: nil, gender: e.gender, ageBand: e.ageBand, host: e.host)
        }
        rows.sort { a, b in
            if event.mode.scoresPoints && a.points != b.points { return a.points > b.points }
            switch (a.eliminatedOnLap, b.eliminatedOnLap) {
            case (nil, .some): return true
            case (.some, nil): return false
            case let (x?, y?) where x != y: return x > y
            default: break
            }
            switch (a.time, b.time) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default:
                if a.progress != b.progress { return a.progress > b.progress }
                // A dead heat: by id, so every phone shows the same order.
                return a.id < b.id
            }
        }
        for i in rows.indices { rows[i].position = i + 1 }
        return rows
    }

    /// Elimination: at each lap line before the last, the last rider across is out (the last tenth in a big
    /// field). A lap is settled once everyone still in has crossed it, or 60 s after the first rider did.
    public static func eliminations(_ event: EventSpec, _ entrants: [Entrant], now: Double) -> [String: Int] {
        var record = EliminationRecord()
        return eliminations(event, entrants, now: now, record: &record)
    }

    static func eliminations(_ event: EventSpec, _ entrants: [Entrant], now: Double, record: inout EliminationRecord) -> [String: Int] {
        var out: [String: Int] = [:]
        guard event.laps > 1 else { return out }
        for lap in 1..<event.laps {
            if lap <= record.laps.count {
                for id in record.laps[lap - 1] { out[id] = lap }
                continue
            }
            let alive = entrants.filter { out[$0.id] == nil }
            guard alive.count > 1 else { break }
            var crossed: [(String, Double)] = []
            for e in alive {
                if let t = e.crossings.filter({ $0.kind == .lap && $0.lap == lap }).map(\.time).min() { crossed.append((e.id, t)) }
            }
            guard let first = crossed.map(\.1).min() else { break }
            let settled = crossed.count == alive.count || now - first > 60
            guard settled else { break }
            let cut = max(1, alive.count / 10)
            let missing = alive.filter { e in !crossed.contains { $0.0 == e.id } }.map(\.id)
            var losers = missing
            if losers.count < cut {
                losers += crossed.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(cut - losers.count).map(\.0)
            }
            for id in losers { out[id] = lap }
            record.note(lap: lap, out: Set(losers), now: now)
        }
        return out
    }
}

// MARK: - Age bands, gender and the rankings within a race

/// Ten-year age bands, for the age rankings in every race. By racing age: the age you turn this year, as masters
/// racing counts it, so everyone born in the same year is in the same band all year. Only the band goes on the
/// network (`PeerCard.ageBand`), never a year of birth.
public enum AgeBand: String, CaseIterable, Codable, Sendable {
    case under30 = "U30"
    case thirties = "30-39"
    case forties = "40-49"
    case fifties = "50-59"
    case sixties = "60-69"
    case over70 = "70+"

    public static func of(age: Int) -> AgeBand {
        switch age {
        case ..<30: .under30
        case 30..<40: .thirties
        case 40..<50: .forties
        case 50..<60: .fifties
        case 60..<70: .sixties
        default: .over70
        }
    }

    /// Racing age: the age you turn in `year`.
    public static func racingAge(birthYear: Int, in year: Int) -> Int { year - birthYear }

    public static func of(birthYear: Int, in year: Int) -> AgeBand { of(age: racingAge(birthYear: birthYear, in: year)) }

    /// "U30", "30–39" … "70+" (the wire value has a plain hyphen).
    public var title: String {
        self == .under30 ? tr("U30", comment: "Age band: riders under 30. Very short.") : rawValue.replacingOccurrences(of: "-", with: "–")
    }

    /// 0 for U30 up to 5 for 70+.
    public var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// Youngest first.
extension AgeBand: Comparable {
    public static func < (a: AgeBand, b: AgeBand) -> Bool { a.rank < b.rank }
}

/// A rider's gender. No ranking uses it. Always optional: "Prefer not to say" is no value at
/// all, and then nothing goes on the network. On the wire it's "F" or "M".
public enum RiderGender: String, CaseIterable, Codable, Sendable {
    case woman = "F"
    case man = "M"

    public var title: String {
        self == .woman ? tr("Woman", comment: "Profile: gender choice. Short.") : tr("Man", comment: "Profile: gender choice. Short.")
    }
}

/// The rankings inside a race. Everyone races, scores and earns category points in their race (`.race`: their
/// category's race, or an open one); within it, each age band also has an order of its own. Categories and rankings
/// don't depend on gender: everyone races everyone. They're pure functions of the race's standings and what riders'
/// cards say, so every phone agrees, and they never change the race itself, anyone's place in it or their category
/// points.
public enum Ranking: Hashable, Sendable {
    case race
    case age(AgeBand)

    public func includes(ageBand: AgeBand?) -> Bool {
        switch self {
        case .race: true
        case .age(let b): ageBand == b
        }
    }

    /// "Cat B" (or "Overall" in an open race), "40–49".
    public func title(category: RiderCategory?) -> String {
        switch self {
        case .race: category.map { tr("Cat \($0.rawValue)", comment: "A race's category: %@ is its letter (A–D). Very short.") }
            ?? tr("Overall", comment: "The ranking of an open race (no category). Short.")
        case .age(let b): b.title
        }
    }
}

public enum RaceRankings {
    /// One ranking of a race: only the riders in it, in the race's order, numbered from 1.
    public static func ranking(_ standings: [Standing], _ r: Ranking) -> [Standing] {
        var rows = standings.sorted { $0.position < $1.position }.filter { r.includes(ageBand: $0.ageBand) }
        for i in rows.indices { rows[i].position = i + 1 }
        return rows
    }

    /// The rankings a rider is in, with their place and the field in each: their race, then their age band.
    public static func places(of id: String, in standings: [Standing]) -> [(ranking: Ranking, place: Int, field: Int)] {
        guard let me = standings.first(where: { $0.id == id }) else { return [] }
        var list: [Ranking] = [.race]
        if let b = me.ageBand { list.append(.age(b)) }
        return list.compactMap { r in
            let rows = ranking(standings, r)
            return rows.first { $0.id == id }.map { (r, $0.position, rows.count) }
        }
    }

    /// "4th Cat B · 1st 40–49" (nil if the rider isn't in the standings).
    public static func summary(of id: String, in standings: [Standing], category: RiderCategory?) -> String? {
        let p = places(of: id, in: standings)
        guard !p.isEmpty else { return nil }
        return p.map { tr("\(Format.ordinal($0.place)) \($0.ranking.title(category: category))",
                          comment: "A place in a ranking: the ordinal (4th), then the ranking (Cat B, 40–49).") }.joined(separator: " · ")
    }

    /// Your place among the people in a race, bots left out, and how many people raced: "2nd of 3 people".
    public static func peoplePlace(of id: String, in standings: [Standing]) -> (place: Int, field: Int)? {
        let people = standings.sorted { $0.position < $1.position }.filter { !$0.isBot }
        guard let i = people.firstIndex(where: { $0.id == id }) else { return nil }
        return (i + 1, people.count)
    }

    /// Your place and field for category points: everyone in the race except bots your own device runs (a rider
    /// could make those ride soft). Server bots and other riders' bots count.
    public static func pointsPlace(of id: String, in standings: [Standing], ownHost: String?) -> (place: Int, field: Int)? {
        let rows = standings.sorted { $0.position < $1.position }.filter { !$0.isBot || ownHost == nil || $0.host != ownHost }
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return nil }
        return (i + 1, rows.count)
    }

    /// "2nd of 3 people · 5th of 12".
    public static func placesLine(of id: String, in standings: [Standing]) -> String? {
        guard let me = standings.first(where: { $0.id == id }) else { return nil }
        let all = tr("\(Format.ordinal(me.position)) of \(standings.count)", comment: "A place in a race: the ordinal (5th), then the number of riders.")
        guard standings.contains(where: \.isBot), let p = peoplePlace(of: id, in: standings) else { return all }
        let people = p.field == 1
            ? tr("\(Format.ordinal(p.place)) of 1 person", comment: "Your place among the people in a race (bots left out), when you were the only person: the ordinal (1st).")
            : tr("\(Format.ordinal(p.place)) of \(p.field) people", comment: "Your place among the people in a race (bots left out): the ordinal (2nd), then how many people.")
        return "\(people) · \(all)"
    }

    /// What a rider can switch the standings between: the race, and their own age band (if they've given a year of
    /// birth).
    public static func choices(ageBand: AgeBand?) -> [Ranking] { [.race] + (ageBand.map { [.age($0)] } ?? []) }
}
