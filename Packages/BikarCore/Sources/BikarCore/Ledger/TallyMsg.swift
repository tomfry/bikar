import Foundation

// A tally server's records (topic 10; docs/ledger.md, `tally`): everyone's totals, signed once a day, which any device
// can check. Each is a small JSON object (sorted keys, well under 1 KB) whose `subject` says what it totals. Riders are
// counted as ratings count them (`RatingWeight`): a sum of weights, to two decimal places, so a crowd of throwaway keys
// counts for little; `keys` is how many distinct keys that was.

/// Everyone's totals for one version of a course (`course:`).
public struct CourseTally: Sendable, Equatable {
    public var map: String
    public var course: String
    public var version: String
    /// Distinct riders, weighted; and how many keys.
    public var riders: Double
    public var keys: Int
    /// Rides (each rider's claim capped at `RatingTally.maxRides`), whole laps and metres (each rider's scaled down
    /// with their rides when those were capped).
    public var rides: Int
    public var laps: Int
    public var metres: Int
    /// Riders, weighted, with a lap here in the 30 days up to the tally's day.
    public var riders30: Double
    /// Riders, weighted, on each of the 14 days up to the tally's day that had any, newest first (from the records' `days`).
    public var days: [DayRiders]
    /// The moment it counts up to, seconds since 1970 (the end of its day).
    public var issued: Int

    public init(map: String, course: String, version: String, riders: Double = 0, keys: Int = 0, rides: Int = 0, laps: Int = 0,
                metres: Int = 0, riders30: Double = 0, days: [DayRiders] = [], issued: Int) {
        self.map = map
        self.course = course
        self.version = version
        self.riders = riders
        self.keys = keys
        self.rides = rides
        self.laps = laps
        self.metres = metres
        self.riders30 = riders30
        self.days = days
        self.issued = issued
    }
}

/// Riders on one day: `[day, riders]` in a record.
public struct DayRiders: Sendable, Equatable, Codable {
    public var day: Int
    public var riders: Double

    public init(day: Int, riders: Double) {
        self.day = day
        self.riders = riders
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        day = try c.decode(Int.self)
        riders = try c.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(day)
        try c.encode(riders)
    }
}

/// A map's totals over its courses, every version (`map:`), and for a map file its ratings.
public struct MapTally: Sendable, Equatable {
    public var map: String
    /// Courses with a ride counted.
    public var courses: Int
    /// As a course's, each rider once however many of the map's courses they rode.
    public var riders: Double
    public var keys: Int
    public var rides: Int
    public var laps: Int
    public var metres: Int
    public var riders30: Double
    /// The map's ratings (`RatingTally`), its author's own left out; nil with none counted.
    public var ratings: RatingFigures?
    public var issued: Int

    public init(map: String, courses: Int = 0, riders: Double = 0, keys: Int = 0, rides: Int = 0, laps: Int = 0, metres: Int = 0,
                riders30: Double = 0, ratings: RatingFigures? = nil, issued: Int) {
        self.map = map
        self.courses = courses
        self.riders = riders
        self.keys = keys
        self.rides = rides
        self.laps = laps
        self.metres = metres
        self.riders30 = riders30
        self.ratings = ratings
        self.issued = issued
    }
}

/// A map's ratings as a tally carries them: `RatingTally.Figures`, to two decimal places.
public struct RatingFigures: Sendable, Equatable, Codable {
    public var mean: Double
    public var score: Double
    public var count: Int
    public var weight: Double
    public var stars: [Int]
    public var rides: Int

    public init(mean: Double, score: Double, count: Int, weight: Double, stars: [Int], rides: Int) {
        self.mean = mean
        self.score = score
        self.count = count
        self.weight = weight
        self.stars = stars
        self.rides = rides
    }

    public init(_ f: RatingTally.Figures) {
        let r = RatingTally.rounded
        self.init(mean: r(f.mean), score: r(f.score), count: f.count, weight: r(f.weight), stars: f.stars, rides: f.rides)
    }
}

/// One rider's racing (`rider:`): the races they finished, won and were on the podium in (`LedgerTally`, "Wins").
public struct RiderTally: Sendable, Equatable {
    /// The first 16 hex digits of their key.
    public var rider: String
    public var races: Int
    public var wins: Int
    public var podiums: Int
    public var issued: Int

    public init(rider: String, races: Int = 0, wins: Int = 0, podiums: Int = 0, issued: Int) {
        self.rider = rider
        self.races = races
        self.wins = wins
        self.podiums = podiums
        self.issued = issued
    }
}

/// The day's link in the chain (`day:`). Changing any past day changes its record's id, which the next day names.
public struct DayTally: Sendable, Equatable {
    public var day: Int
    /// The id (16 hex) of the previous day's record by the same server; nil for its first.
    public var prev: String?
    /// The Merkle root (64 hex, `LedgerMerkle`) of the ids of every record counted, in slot order, and how many.
    public var root: String
    public var records: Int
    /// The Merkle root of that day's other tally records' bodies, in subject order, and how many. The bodies, not
    /// the signed records: two servers that count the same records write the same bodies, so they can compare them.
    public var totals: String
    public var tallies: Int
    public var issued: Int

    public init(day: Int, prev: String?, root: String, records: Int, totals: String, tallies: Int, issued: Int) {
        self.day = day
        self.prev = prev
        self.root = root
        self.records = records
        self.totals = totals
        self.tallies = tallies
        self.issued = issued
    }
}

/// Another server's check of a tally server's day (`attest:`): it counted the day from its own copy of the ledger and
/// got the same records and totals (`agrees`), or didn't (and says what it got).
public struct AttestTally: Sendable, Equatable {
    public var day: Int
    /// The first 16 hex digits of the key whose day it checked, and the id (16 hex) of that day's record.
    public var signer: String
    public var of: String
    public var agrees: Bool
    /// What this server counted.
    public var root: String
    public var records: Int
    public var totals: String
    public var issued: Int

    public init(day: Int, signer: String, of: String, agrees: Bool, root: String, records: Int, totals: String, issued: Int) {
        self.day = day
        self.signer = signer
        self.of = of
        self.agrees = agrees
        self.root = root
        self.records = records
        self.totals = totals
        self.issued = issued
    }
}

/// A tally record's body, of any kind.
public enum TallyMsg: Sendable, Equatable {
    case course(CourseTally)
    case map(MapTally)
    case rider(RiderTally)
    case day(DayTally)
    case attest(AttestTally)

    public var subject: TallySubject {
        switch self {
        case .course(let t): .course(map: t.map, course: t.course, version: t.version)
        case .map(let t): .map(t.map)
        case .rider(let t): .rider(t.rider)
        case .day(let t): .day(t.day)
        case .attest(let t): .attest(day: t.day, signer: t.signer)
        }
    }

    public var issued: Int {
        switch self {
        case .course(let t): t.issued
        case .map(let t): t.issued
        case .rider(let t): t.issued
        case .day(let t): t.issued
        case .attest(let t): t.issued
        }
    }

    /// The body as it's signed: JSON with sorted keys, so the same totals are the same bytes on every server.
    public func encoded() -> Data { JSONWire.encode(wire) }

    /// A body read from a record, if it's a tally of a kind this version knows, with every figure it needs and each
    /// within reason.
    public init?(_ body: Data) {
        guard body.count <= LedgerRules.maxBody, let w = JSONWire.decode(TallyWire.self, body), let subject = TallySubject(w.subject),
              let issued = w.issued, (0...100_000_000_000).contains(issued) else { return nil }
        func count(_ n: Int?) -> Int? { n.flatMap { (0...LedgerRules.mostCounted).contains($0) ? $0 : nil } }
        func weight(_ x: Double?) -> Double? { x.flatMap { $0.isFinite && $0 >= 0 && $0 < 1e10 ? $0 : nil } }
        func hex(_ s: String?, _ n: Int) -> String? {
            s.flatMap { $0.utf8.count == n && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } ? $0 : nil }
        }
        switch subject {
        case .course(let map, let course, let version):
            guard let riders = weight(w.riders), let keys = count(w.keys), let rides = count(w.rides), let laps = count(w.laps),
                  let metres = count(w.metres), let riders30 = weight(w.riders30), let days = w.days, days.count <= 30,
                  days.allSatisfy({ (0...1_000_000).contains($0.day) && weight($0.riders) != nil }) else { return nil }
            self = .course(CourseTally(map: map, course: course, version: version, riders: riders, keys: keys, rides: rides, laps: laps,
                                       metres: metres, riders30: riders30, days: days, issued: issued))
        case .map(let map):
            guard let courses = count(w.courses), let riders = weight(w.riders), let keys = count(w.keys), let rides = count(w.rides),
                  let laps = count(w.laps), let metres = count(w.metres), let riders30 = weight(w.riders30) else { return nil }
            if let r = w.ratings {
                guard r.stars.count == 5, r.stars.allSatisfy({ count($0) != nil }), count(r.count) != nil, count(r.rides) != nil,
                      weight(r.weight) != nil, (0...5).contains(r.mean), (0...5).contains(r.score) else { return nil }
            }
            self = .map(MapTally(map: map, courses: courses, riders: riders, keys: keys, rides: rides, laps: laps, metres: metres,
                                 riders30: riders30, ratings: w.ratings, issued: issued))
        case .rider(let rider):
            guard let races = count(w.races), let wins = count(w.wins), let podiums = count(w.podiums), wins <= podiums, podiums <= races
            else { return nil }
            self = .rider(RiderTally(rider: rider, races: races, wins: wins, podiums: podiums, issued: issued))
        case .day(let day):
            guard let root = hex(w.root, 64), let records = count(w.records), let totals = hex(w.totals, 64), let tallies = count(w.tallies)
            else { return nil }
            if w.prev != nil, hex(w.prev, 16) == nil { return nil }
            self = .day(DayTally(day: day, prev: w.prev, root: root, records: records, totals: totals, tallies: tallies, issued: issued))
        case .attest(let day, let signer):
            guard let of = hex(w.of, 16), let agrees = w.agrees, let root = hex(w.root, 64), let records = count(w.records),
                  let totals = hex(w.totals, 64) else { return nil }
            self = .attest(AttestTally(day: day, signer: signer, of: of, agrees: agrees, root: root, records: records, totals: totals, issued: issued))
        }
    }

    private var wire: TallyWire {
        var w = TallyWire(subject: subject.description, issued: issued)
        switch self {
        case .course(let t):
            (w.riders, w.keys, w.rides, w.laps, w.metres, w.riders30, w.days) = (t.riders, t.keys, t.rides, t.laps, t.metres, t.riders30, t.days)
        case .map(let t):
            (w.courses, w.riders, w.keys, w.rides, w.laps, w.metres, w.riders30) = (t.courses, t.riders, t.keys, t.rides, t.laps, t.metres, t.riders30)
            w.ratings = t.ratings
        case .rider(let t):
            (w.races, w.wins, w.podiums) = (t.races, t.wins, t.podiums)
        case .day(let t):
            (w.prev, w.root, w.records, w.totals, w.tallies) = (t.prev, t.root, t.records, t.totals, t.tallies)
        case .attest(let t):
            (w.of, w.agrees, w.root, w.records, w.totals) = (t.of, t.agrees, t.root, t.records, t.totals)
        }
        return w
    }
}

/// Every field any tally record has: what's on the wire, each kind using its own few (the rest are left out).
private struct TallyWire: Codable {
    var subject: String
    var issued: Int?
    var riders: Double?
    var keys: Int?
    var rides: Int?
    var laps: Int?
    var metres: Int?
    var riders30: Double?
    var days: [DayRiders]?
    var courses: Int?
    var ratings: RatingFigures?
    var races: Int?
    var wins: Int?
    var podiums: Int?
    var prev: String?
    var root: String?
    var records: Int?
    var totals: String?
    var tallies: Int?
    var of: String?
    var agrees: Bool?

    init(subject: String, issued: Int) {
        self.subject = subject
        self.issued = issued
    }
}
