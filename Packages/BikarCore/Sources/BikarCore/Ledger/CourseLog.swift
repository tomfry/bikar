import Foundation

/// A finished ride on one course, as the log takes it: which course (and its version), the whole laps ridden (lap line
/// to lap line), the metres ridden on it, the ride's proof, and when it ended.
public struct CourseRide: Sendable, Equatable {
    public var map: String
    public var course: String
    public var version: String
    public var laps: Int
    public var metres: Double
    public var proof: RideProof
    public var date: Date

    public init(map: String, course: String, version: String, laps: Int, metres: Double, proof: RideProof, date: Date) {
        self.map = map
        self.course = course
        self.version = version
        self.laps = laps
        self.metres = metres
        self.proof = proof
        self.date = date
    }

    /// A ride on a route the library has: its map and course as the ledger names them (`RiddenMsg.names`) and its lap's
    /// physics hash as the version.
    public init(design: RouteDesign, laps: Int, metres: Double, proof: RideProof, date: Date) {
        let (map, course) = RiddenMsg.names(of: design)
        self.init(map: map, course: course, version: MapLap.of(design).physicsHash, laps: laps, metres: metres, proof: proof, date: date)
    }
}

/// The rider's own completions, course by course, on the device (docs/ledger.md, "Records"): how many rides with a
/// whole lap, how many laps and how far, and the days of the latest. It's what "you've ridden the London Loop 14 times"
/// comes from, with or without a network, and what the `ridden` record says (`RiddenMsg`).
///
/// Synced through iCloud with the rest of the rider's progress: `merge` takes, for each course, the larger totals and
/// the union of the days, so merging is the same in any order and merging twice changes nothing. (Two devices riding
/// the same course between syncs count as the larger of the two until one rides it again; a rider has one log.)
///
/// Bots never keep one: only the rider's own device writes `ridden` records.
public struct CourseLog: Codable, Sendable, Hashable {
    /// One course version's totals.
    public struct Entry: Codable, Sendable, Hashable {
        public var map: String
        public var course: String
        public var version: String
        public var rides: Int
        public var laps: Int
        public var metres: Int
        /// Newest first, each once, at most `RiddenMsg.maxDays`.
        public var days: [Int]
        /// The latest ride's proof.
        public var proof: RideProof

        public init(map: String, course: String, version: String, rides: Int, laps: Int, metres: Int, days: [Int], proof: RideProof) {
            self.map = map
            self.course = course
            self.version = version
            self.rides = rides
            self.laps = laps
            self.metres = metres
            self.days = days
            self.proof = proof
        }

        /// `<map>:<course>:<version>`.
        public var key: String { RiddenMsg.key(map: map, course: course, version: version) }

        /// The record to write for it.
        public var message: RiddenMsg {
            RiddenMsg(map: map, course: course, version: version, rides: rides, laps: laps, metres: metres, days: days, proof: proof)
        }
    }

    /// By `Entry.key`.
    public private(set) var entries: [String: Entry] = [:]
    /// The most course versions kept; past it, those ridden longest ago go first.
    public static let maxEntries = 2_000

    public init() {}

    /// A log of these entries (one per course version: a later one with the same key replaces an earlier), the most
    /// recently ridden `maxEntries` of them.
    public init(entries list: [Entry]) {
        for e in list { entries[e.key] = e }
        trim()
    }

    /// The log with only the `count` course versions ridden most recently (by their latest proofs): a copy that has to
    /// fit somewhere smaller, such as a device's share of iCloud.
    public func keeping(_ count: Int) -> CourseLog {
        guard entries.count > count else { return self }
        let kept = entries.values.sorted { $0.proof.at != $1.proof.at ? $0.proof.at > $1.proof.at : $0.key < $1.key }.prefix(max(count, 0))
        return CourseLog(entries: Array(kept))
    }

    /// What a finished ride adds: the course's entry as it is now, and the record to write (`PeerNode.record`), which
    /// replaces the last one for that course. Nil, and nothing changed, for a ride without a whole lap, or one whose
    /// course or proof doesn't make sense.
    @discardableResult
    public mutating func apply(ride: CourseRide) -> (entry: Entry, message: RiddenMsg)? {
        guard ride.laps >= 1, ride.laps <= 100_000, ride.metres.isFinite, ride.metres >= 0, ride.proof.isPlausible, ride.proof.laps >= 1,
              RiddenMsg.isMap(ride.map), MapText.isIdentifier(ride.course), RiddenMsg.isVersion(ride.version) else { return nil }
        let day = LedgerDay.of(ride.date.timeIntervalSince1970)
        let metres = Int(min(ride.metres, 1e7).rounded())
        let key = RiddenMsg.key(map: ride.map, course: ride.course, version: ride.version)
        var e = entries[key] ?? Entry(map: ride.map, course: ride.course, version: ride.version, rides: 0, laps: 0, metres: 0, days: [], proof: ride.proof)
        e.rides += 1
        e.laps += ride.laps
        e.metres += metres
        e.days = Self.days(e.days + [day])
        if ride.proof.at >= e.proof.at { e.proof = ride.proof }
        let message = e.message
        guard message.isPlausible else { return nil }
        entries[key] = e
        trim()
        return (e, message)
    }

    /// Another copy of the log folded in (another device's, through iCloud): for each course the larger totals, the
    /// days of both, and the later proof.
    public mutating func merge(_ other: CourseLog) {
        for (key, theirs) in other.entries {
            guard var mine = entries[key] else {
                entries[key] = theirs
                continue
            }
            mine.days = Self.days(mine.days + theirs.days)
            // Each day is a ride at least, and each ride a lap: two devices' different days are different rides.
            mine.rides = max(mine.rides, theirs.rides, mine.days.count)
            mine.laps = max(mine.laps, theirs.laps, mine.rides)
            mine.metres = max(mine.metres, theirs.metres)
            if Self.later(theirs.proof, than: mine.proof) { mine.proof = theirs.proof }
            entries[key] = mine
        }
        trim()
    }

    public func merged(_ other: CourseLog) -> CourseLog {
        var m = self
        m.merge(other)
        return m
    }

    /// One course version's entry.
    public func entry(map: String, course: String, version: String) -> Entry? { entries[RiddenMsg.key(map: map, course: course, version: version)] }

    /// A course's totals over all its versions: what the rider has ridden there, however the course has changed.
    public func totals(map: String, course: String) -> (rides: Int, laps: Int, metres: Int) {
        entries.values.filter { $0.map == map && $0.course == course }.reduce((0, 0, 0)) { ($0.0 + $1.rides, $0.1 + $1.laps, $0.2 + $1.metres) }
    }

    /// The latest record for every course, to write again (a new device, or records the outbox let go).
    public var messages: [RiddenMsg] { entries.values.sorted { $0.key < $1.key }.map(\.message) }

    // MARK: Inside

    /// Days newest first, each once, the newest 14.
    static func days(_ list: [Int]) -> [Int] { Array(Set(list).sorted(by: >).prefix(RiddenMsg.maxDays)) }

    /// A proof of a later ride (the same moment: the one whose samples hash sorts higher, so every device keeps the same).
    static func later(_ a: RideProof, than b: RideProof) -> Bool { a.at != b.at ? a.at > b.at : a.samples > b.samples }

    private mutating func trim() {
        guard entries.count > Self.maxEntries else { return }
        let drop = entries.values.sorted { $0.proof.at != $1.proof.at ? $0.proof.at < $1.proof.at : $0.key < $1.key }.prefix(entries.count - Self.maxEntries)
        for e in drop { entries[e.key] = nil }
    }
}
