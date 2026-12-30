import Foundation
import BikarCore

/// What the server has seen riders do, kept between launches: every course's fastest laps (all time), and today's
/// winners: races, summits and sprints. It only sees what happens while its window is open (watching).
struct RaceBook: Codable {
    struct Lap: Codable, Hashable, Identifiable {
        var id: String { "\(name)|\(time)|\(at)" }
        var name: String
        var flag: String
        var category: String
        /// Lap time, seconds.
        var time: Double
        var avgPower: Int
        /// When (seconds since 1970).
        var at: Double
        var bot: Bool?
        /// The rider's key (hex), so a hide list can take them out (nil in laps kept before it was).
        var key: String?
    }

    struct Win: Codable, Hashable, Identifiable {
        enum Kind: String, Codable { case race, kom, sprint }
        /// race | kind | banner | lap: one per race, banner and lap.
        var id: String
        var kind: Kind
        var at: Double
        /// The event and category ("Lakeside Loop scratch · Cat B").
        var event: String
        /// The banner's name for summits and sprints, the course's for races.
        var place: String
        var lap: Int?
        var name: String
        var flag: String
        var category: String
        /// Race time at the line or banner.
        var time: Double?
        var bot: Bool?
        /// The rider's key, as a lap's.
        var key: String?
    }

    static let kept = 10
    /// Each course's fastest laps, by course id, fastest first.
    var laps: [String: [Lap]] = [:]
    /// The day `wins` are for (local date).
    var day = RaceBook.today()
    /// Today's winners, newest first.
    var wins: [Win] = []

    static func today(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// A new day: yesterday's winners go.
    mutating func rollDay() {
        let d = Self.today()
        if d != day { day = d; wins = [] }
    }

    /// Whether anyone could ride a lap of `length` metres in `time`: no faster on average than a ride's proof may claim
    /// (108 km/h). Anyone on the network can send a lap, and only a faster one would ever displace it.
    static func isPossible(_ time: Double, length: Double) -> Bool { time > 20 && length / time <= RideProof.maxSpeed }

    /// Takes out laps nobody could have ridden, kept before they were refused. Returns whether there were any.
    mutating func dropImpossible(length: (String) -> Double? = { MapLibrary.find($0).map { MapLap.of($0).length } }) -> Bool {
        let before = laps
        for (map, list) in laps {
            guard let metres = length(map) else { continue }
            laps[map] = list.filter { Self.isPossible($0.time, length: metres) }
        }
        return laps != before
    }

    /// Takes out every lap and win whose rider (key, if it's known, and name) `gone` says to. Returns whether there were any.
    mutating func drop(where gone: (String?, String) -> Bool) -> Bool {
        let before = (laps, wins)
        laps = laps.mapValues { $0.filter { !gone($0.key, $0.name) } }
        wins.removeAll { gone($0.key, $0.name) }
        return before != (laps, wins)
    }

    /// Adds a lap (the same lap heard twice counts once). Returns its place in the course's top ten, if it made it.
    mutating func add(_ lap: Lap, map: String) -> Int? {
        var list = laps[map] ?? []
        guard lap.time > 20, !list.contains(where: { $0.name == lap.name && abs($0.time - lap.time) < 0.01 }) else { return nil }
        list.append(lap)
        list.sort { $0.time < $1.time }
        list = Array(list.prefix(Self.kept))
        laps[map] = list
        return list.firstIndex(of: lap).map { $0 + 1 }
    }

    /// Adds a winner; a faster rider for the same race, banner and lap replaces the one heard first. Returns whether it
    /// changed anything.
    @discardableResult
    mutating func add(_ w: Win) -> Bool {
        rollDay()
        if let i = wins.firstIndex(where: { $0.id == w.id }) {
            guard let t = w.time, let old = wins[i].time, t < old - 0.01 else { return false }
            wins[i] = w
            return true
        }
        wins.insert(w, at: 0)
        if wins.count > 500 { wins.removeLast(wins.count - 500) }
        return true
    }
}

/// What this Mac's relay has done for the network, today and since it was installed: kept between launches.
struct ServerStats: Codable {
    struct Tally: Codable, Equatable {
        /// Bytes carried for riders who couldn't link directly.
        var bytes: Int64 = 0
        /// Riders carried × seconds: an hour of one rider's riding carried is 3,600. A rider counts while the relay is
        /// passing their traffic, not while they merely hold a seat.
        var riderSeconds = 0.0
        /// Seconds the relay has been up.
        var relaySeconds = 0.0
        /// Most riders carried at once (counted as `riderSeconds` is).
        var peak = 0
    }

    var since = Date()
    var all = Tally()
    var day = RaceBook.today()
    var today = Tally()
    /// Riders who've linked to the relay (the first 16 hex digits of their keys): today, and ever.
    var seenToday: Set<String> = []
    var seenEver: Set<String> = []

    var ridersToday: Int { seenToday.count }
    var ridersEver: Int { seenEver.count }

    /// `seconds` more of relaying: `bytes` carried in them, `carried` riders carried now, `riders` linked now.
    mutating func add(seconds: Double, bytes: Int, carried: Int, riders: [String]) {
        let d = RaceBook.today()
        if d != day { day = d; today = Tally(); seenToday = [] }
        // Nothing negative goes in (a clock stepping back), and a tally saved below nothing comes back to it.
        let seconds = seconds.isFinite ? max(0, seconds) : 0, bytes = max(0, bytes), carried = max(0, carried)
        for t in [\ServerStats.all, \ServerStats.today] {
            self[keyPath: t].bytes = max(0, self[keyPath: t].bytes) + Int64(bytes)
            self[keyPath: t].riderSeconds = max(0, self[keyPath: t].riderSeconds) + Double(carried) * seconds
            self[keyPath: t].relaySeconds = max(0, self[keyPath: t].relaySeconds) + seconds
            self[keyPath: t].peak = max(self[keyPath: t].peak, carried)
        }
        seenToday.formUnion(riders)
        if seenEver.count < 200_000 { seenEver.formUnion(riders) }
    }
}

extension Format {
    /// "1.2 GB", "340 MB", "12 KB".
    static func bytes(_ n: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f.string(fromByteCount: n)
    }

    /// "3 h 20 min", "12 min", "40 s".
    static func span(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s >= 3600 { return "\(s / 3600) h" + (s % 3600 >= 60 ? " \((s % 3600) / 60) min" : "") }
        if s >= 60 { return "\(s / 60) min" }
        return "\(s) s"
    }
}
