import Foundation

/// Adding a ledger up (docs/ledger.md, `tally`): what a tally server signs once a day. From the records it holds and
/// what it has seen of riders' identities (`RatingWitness`), the totals for every course, map and rider, and the day's
/// link in the chain.
///
/// Pure and deterministic: everything is taken in slot or subject order and rounded the same way, so two servers
/// holding the same records (and the same witness) write byte-for-byte the same bodies, and can check each other's
/// day (`Result.attest`).
public enum LedgerTally {
    /// What a day's tally comes to.
    public struct Result: Sendable, Equatable {
        public var day: Int
        /// The moment it counts up to (seconds since 1970): the end of the day, unless told otherwise.
        public var issued: Int
        /// The course, map and rider records to sign, in subject order.
        public var tallies: [TallyMsg]
        /// The ids of every record counted, in slot order.
        public var counted: [Data]
        /// The Merkle roots (`LedgerMerkle`) of the records counted, each by its slot and version
        /// (`LedgerRecord.entry`) in slot order, and of the tallies' bodies in subject order.
        ///
        /// By slot and version rather than by id, because that's what the network compares: two servers holding a
        /// record signed twice in one millisecond (a result's gossip and its ledger copy) hold "the same" record to
        /// the digest tree, and never swap one for the other, so a root of ids could differ between them forever.
        public var root: Data
        public var totals: Data

        /// The day's record, once the server knows its previous day record's id (nil for its first).
        public func dayTally(prev: Data?) -> DayTally {
            DayTally(day: day, prev: prev?.hex, root: root.hex, records: counted.count, totals: totals.hex, tallies: tallies.count, issued: issued)
        }

        /// This server's check of another tally server's day record (`id`, signed by `signer`): agreed if it counted the
        /// same records and came to the same totals.
        public func attest(_ theirs: DayTally, id: Data, signer: Data) -> AttestTally {
            let agrees = theirs.day == day && theirs.root == root.hex && theirs.records == counted.count && theirs.totals == totals.hex
            return AttestTally(day: day, signer: String(signer.hex.prefix(16)), of: id.hex, agrees: agrees, root: root.hex,
                               records: counted.count, totals: totals.hex, issued: issued)
        }
    }

    /// Adds up `raws` (signed records, in any order, as a server's ledger holds them) for `day` (days since 1970).
    ///
    /// - Records signed after `through` (default: the end of the day) are left out, and so are tally records: a slot
    ///   whose newest record came later drops out of this day and is counted the next.
    /// - Of two records in one slot, the newer counts, as the ledger keeps it.
    /// - `witness` weighs riders as ratings are weighed, as of `through`; a key it saw as a bot isn't counted at all.
    /// - `authors` gives a map file's author key (hex) by its ID: their own rating of it is left out.
    /// - `checkSignatures` false trusts that the records were checked on the way in (a server's own ledger), which
    ///   is most of the cost.
    public static func tally(_ raws: [Data], witness: RatingWitness, day: Int, through: Double? = nil, authors: [String: String] = [:],
                             checkSignatures: Bool = true, ratingWorkBits: Int = RatingBook.defaultWorkBits) -> Result {
        let end = through ?? LedgerDay.start(day + 1)
        let cutoff = end.isFinite ? UInt64(max(0, min(end, 1e15)) * 1000) : 0
        let opened = raws.compactMap { LedgerRecord.open($0, verify: checkSignatures, ratingWorkBits: ratingWorkBits) }
            .filter { $0.time <= cutoff && $0.topic != GameTopic.tally.rawValue }
        let records = LedgerRecord.newestBySlot(opened)
        let issued = Int(end.rounded(.down))
        let people = People(witness: witness, now: end)

        let courses = Courses(day: day, people: people)
        var ratings: [String: [RatingBook.Entry]] = [:]
        var results: [(LedgerRecord, ResultMsg)] = []
        for r in records {
            switch GameTopic(rawValue: r.topic) {
            case .ridden: if let m = JSONWire.decode(RiddenMsg.self, r.body) { courses.add(m, writer: r.writer) }
            case .rating:
                if let m = JSONWire.decode(RatingMsg.self, r.body) {
                    ratings[m.map, default: []].append(RatingBook.Entry(key: r.writer, signed: r.signed, rating: m, raw: r.raw))
                }
            case .result: if let m = JSONWire.decode(ResultMsg.self, r.body) { results.append((r, m)) }
            default: break
            }
        }

        var tallies: [TallyMsg] = courses.courseTallies(issued: issued).map { .course($0) }
        tallies += mapTallies(courses, ratings: ratings, authors: authors, people: people, now: end, workBits: ratingWorkBits, issued: issued).map { .map($0) }
        tallies += riderTallies(results, people: people, issued: issued).map { .rider($0) }
        tallies.sort { $0.subject.description < $1.subject.description }
        return Result(day: day, issued: issued, tallies: tallies, counted: records.map(\.id), root: LedgerMerkle.root(records.map(\.entry)),
                      totals: LedgerMerkle.root(tallies.map { $0.encoded() }))
    }

    /// A total no higher than a tally may carry: a few riders' false claims can't make a map's whole tally unreadable.
    static func total(_ n: Int) -> Int { min(n, LedgerRules.mostCounted) }

    /// Figures as records carry them: two decimal places.
    static func round2(_ x: Double) -> Double { RatingTally.rounded(x) }

    // MARK: Maps

    private static func mapTallies(_ courses: Courses, ratings: [String: [RatingBook.Entry]], authors: [String: String], people: People,
                                   now: Double, workBits: Int, issued: Int) -> [MapTally] {
        var out: [String: MapTally] = [:]
        for (map, m) in courses.maps {
            out[map] = MapTally(map: map, courses: m.courses.count, riders: round2(m.riders), keys: m.writers.count, rides: total(m.rides),
                                laps: total(m.laps), metres: total(m.metres), riders30: round2(m.riders30), issued: issued)
        }
        for (map, list) in ratings {
            let author = authors[map]?.lowercased()
            let counted = list.filter { e in
                e.key.hex != author && RatingBook.admits(e.rating, writer: e.key, signed: e.signed, raw: e.raw, now: now, workBits: workBits)
            }.sorted { $0.key.lexicographicallyPrecedes($1.key) }
            let f = RatingTally.tally(counted, weight: people.weight).all
            guard f.count > 0 else { continue }
            out[map, default: MapTally(map: map, issued: issued)].ratings = RatingFigures(f)
        }
        return Array(out.values)
    }
}

/// Who counts, and for how much: a person's weight as ratings weigh them; a bot (as the witness saw it) not at all.
struct People {
    let witness: RatingWitness
    let now: Double

    func isBot(_ key: Data) -> Bool { witness.seen(key)?.bot == true }
    func weight(_ key: Data) -> Double { isBot(key) ? 0 : witness.weight(of: key, now: now) }
}

/// Every course's and map's totals from the `ridden` records, added up in slot order.
final class Courses {
    struct Course {
        var map: String
        var course: String
        var version: String
        var riders = 0.0
        var keys = 0
        var rides = 0
        var laps = 0
        var metres = 0
        var riders30 = 0.0
        var days: [Int: Double] = [:]
    }

    struct Map {
        var courses: Set<String> = []
        var writers: Set<Data> = []
        var recent: Set<Data> = []
        var riders = 0.0
        var riders30 = 0.0
        var rides = 0
        var laps = 0
        var metres = 0
    }

    let day: Int
    let people: People
    private(set) var courses: [String: Course] = [:]
    private(set) var maps: [String: Map] = [:]

    init(day: Int, people: People) {
        self.day = day
        self.people = people
    }

    /// One rider's record of one course version.
    func add(_ m: RiddenMsg, writer: Data) {
        guard !people.isBot(writer) else { return }
        let w = people.weight(writer)
        // A rider's claim counts for as many rides as a rating's does at most; their laps and metres shrink with it.
        let rides = min(m.rides, RatingTally.maxRides)
        let scale = Double(rides) / Double(max(m.rides, 1))
        let laps = max(Int((Double(m.laps) * scale).rounded()), rides), metres = Int((Double(m.metres) * scale).rounded())
        let days = m.days.filter { $0 <= day }
        let recent = days.contains { $0 > day - 30 }

        var c = courses[m.key] ?? Course(map: m.map, course: m.course, version: m.version)
        c.riders += w
        c.keys += 1
        c.rides += rides
        c.laps += laps
        c.metres += metres
        if recent { c.riders30 += w }
        for d in days where d > day - RiddenMsg.maxDays { c.days[d, default: 0] += w }
        courses[m.key] = c

        var map = maps[m.map] ?? Map()
        map.courses.insert(m.course)
        if map.writers.insert(writer).inserted { map.riders += w }
        if recent, map.recent.insert(writer).inserted { map.riders30 += w }
        map.rides += rides
        map.laps += laps
        map.metres += metres
        maps[m.map] = map
    }

    func courseTallies(issued: Int) -> [CourseTally] {
        courses.values.map { c in
            CourseTally(map: c.map, course: c.course, version: c.version, riders: LedgerTally.round2(c.riders), keys: c.keys, rides: LedgerTally.total(c.rides),
                        laps: LedgerTally.total(c.laps), metres: LedgerTally.total(c.metres), riders30: LedgerTally.round2(c.riders30),
                        days: c.days.sorted { $0.key > $1.key }.map { DayRiders(day: $0.key, riders: LedgerTally.round2($0.value)) }, issued: issued)
        }
    }
}
