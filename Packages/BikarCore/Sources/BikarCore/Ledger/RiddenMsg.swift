import Foundation

/// A rider's completions of one course (topic 9, `ridden`; docs/ledger.md): running totals since they started
/// counting, the days of their latest rides and the proof of the latest. Written by the rider's device after every
/// ride with a whole lap (`CourseLog`), it replaces the last one in its slot. Bots never write one.
///
/// ```json
/// { "map": "london", "course": "city", "version": "<16 hex>", "rides": 14, "laps": 37, "metres": 448200,
///   "days": [20407, 20405, 20401], "pow": 81234,
///   "proof": { "at": 1800000000, "distance": 12110.4, "duration": 1503.2, "laps": 1, "samples": "<64 hex>" } }
/// ```
public struct RiddenMsg: Codable, Sendable, Hashable {
    /// The map: one of Bikar's own packs (`velora`, `london`, `richmond`), or a map file by its ID (64 hex).
    public var map: String
    /// The course: a route on the map, by its id (`city`, `inferno-run`).
    public var course: String
    /// The course's physics hash (`MapLap.physicsHash`, 16 hex): a course whose riding changes starts counting again.
    public var version: String
    /// Rides on the course with at least one whole lap, whole laps, and metres ridden on it, in all.
    public var rides: Int
    public var laps: Int
    public var metres: Int
    /// The last 14 days (since 1970, UTC) the rider completed a lap here, newest first, each once: so a server that
    /// missed a record can still put each ride on its day.
    public var days: [Int]
    /// The latest such ride's proof (protocol 7.5).
    public var proof: RideProof
    /// The proof-of-work nonce of the key that signs it (its card's), as a rating carries (`RatingMsg.pow`): so a
    /// crowd of throwaway keys claiming rides costs what their cards would. `PeerNode.record(_:)` fills it in; the
    /// ledger refuses a record without it (`LedgerRules.keeps`).
    public var pow: UInt64?

    public static let maxDays = 14

    public init(map: String, course: String, version: String, rides: Int, laps: Int, metres: Int, days: [Int], proof: RideProof,
                pow: UInt64? = nil) {
        self.map = map
        self.course = course
        self.version = version
        self.rides = rides
        self.laps = laps
        self.metres = metres
        self.days = days
        self.proof = proof
        self.pow = pow
    }

    /// What it's about, `<map>:<course>:<version>`: the record's subject, and the tail of its course's tally
    /// (`TallySubject.course`).
    public var key: String { Self.key(map: map, course: course, version: version) }

    public static func key(map: String, course: String, version: String) -> String { LedgerWire.riddenKey(map: map, course: course, version: version) }

    /// A map's name on the ledger: a pack's (an identifier) or a map file's ID.
    public static func isMap(_ s: String) -> Bool { MapText.isIdentifier(s) || CustomMapNet.isMapID(s) }

    /// A course's version: 16 lower-case hex digits.
    public static func isVersion(_ s: String) -> Bool {
        s.utf8.count == 16 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// The map and course a route is, as the ledger names them: a built-in route's pack and id, a map file's ID and
    /// its route's id in map.json; any other map (one bikar.app offers) is a map of its own, named by the route.
    public static func names(of design: RouteDesign) -> (map: String, course: String) {
        if let mapID = MapLibrary.customMapID(of: design.id) { return (mapID, String(design.id.prefix { $0 != "@" })) }
        if let pack = BuiltInPacks.pack(of: design), MapLibrary.all.contains(where: { $0.id == design.id }) { return (pack.name, design.id) }
        return (design.id, design.id)
    }
}

extension RiddenMsg: Plausible {
    /// Well formed and consistent with itself: a map, a course and a version; at least one ride, at least as many laps
    /// as rides, and no more days than rides; the days newest first, each once, at most 14, the first the latest
    /// proof's day (a day either way, for a ride that ended at midnight); a proof of a whole lap or more, no more laps
    /// than the totals. Everything within what a real rider could reach.
    public var isPlausible: Bool {
        guard Self.isMap(map), MapText.isIdentifier(course), Self.isVersion(version),
              (1...100_000).contains(rides), (rides...10_000_000).contains(laps), (0...1_000_000_000).contains(metres),
              (1...Self.maxDays).contains(days.count), days.count <= rides,
              proof.isPlausible, proof.laps >= 1, proof.laps <= laps else { return false }
        for (i, d) in days.enumerated() {
            guard (0...1_000_000).contains(d) else { return false }
            if i > 0, d >= days[i - 1] { return false }
        }
        return abs(days[0] - LedgerDay.of(proof.at)) <= 1
    }
}
