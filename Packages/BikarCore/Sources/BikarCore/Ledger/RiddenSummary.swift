import Foundation

/// The tally keys' latest totals as a small file for bikar.app (`ridden.json`, written by `bikar ledger publish`):
/// for each map, its riders, rides, laps and metres and its riders in the last 30 days, and the same for each of its
/// courses; which day they count up to, and whether another tally key checked that day.
///
/// A map's figures are its `map:` tally's (each rider once, however many of its courses they rode). A course's add
/// up its versions (`course:` tallies are per version, and a course whose riding changes starts counting again):
/// rides, laps and metres summed, riders and riders30 the most on any one version, so nobody is counted twice.
public struct RiddenSummary: Codable, Sendable, Equatable {
    public var format = "bikar-ridden"
    public var version = 1
    /// The latest day a tally key added up (`yyyy-mm-dd`), the moment its totals count up to, the key's short ID, and
    /// whether another tally key's attestation agrees with it.
    public var day: String?
    public var issued: Int?
    public var signer: String?
    public var attested = false
    public var maps: [Map] = []

    public struct Map: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var riders: Double
        public var rides: Int
        public var laps: Int
        public var metres: Int
        public var riders30: Double
        public var courses: [Course]
    }

    public struct Course: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var riders: Double
        public var rides: Int
        public var laps: Int
        public var metres: Int
        public var riders30: Double
        /// How many versions of the course were counted.
        public var versions: Int
    }

    /// From a survey of a ledger. `mapName` and `courseName` name what they can (a map file by the gallery, say);
    /// anything left unnamed goes by the names Bikar's own maps have, or its id.
    public init(_ survey: LedgerSurvey, mapName: (String) -> String? = { _ in nil }, courseName: (_ map: String, _ course: String) -> String? = { _, _ in nil }) {
        if let d = survey.latestDay, case .day(let t) = d.msg {
            day = LedgerDay.name(t.day)
            issued = t.issued
            signer = Identity.shortID(d.writer)
            attested = survey.isChecked(d)
        }
        let byMap = Dictionary(grouping: survey.courses, by: \.map)
        let mapTallies = Dictionary(survey.maps.map { ($0.map, $0) }, uniquingKeysWith: { a, _ in a })
        for id in Set(byMap.keys).union(mapTallies.keys) {
            let courses = Dictionary(grouping: byMap[id] ?? [], by: \.course).map { course, versions in
                Course(id: course, name: courseName(id, course) ?? Self.courseName(map: id, course: course),
                       riders: versions.map(\.riders).max() ?? 0, rides: versions.map(\.rides).reduce(0, +),
                       laps: versions.map(\.laps).reduce(0, +), metres: versions.map(\.metres).reduce(0, +),
                       riders30: versions.map(\.riders30).max() ?? 0, versions: versions.count)
            }.sorted { ($0.riders, $1.name) > ($1.riders, $0.name) }
            let m = mapTallies[id]
            maps.append(Map(id: id, name: mapName(id) ?? Self.mapName(id), riders: m?.riders ?? courses.map(\.riders).max() ?? 0,
                            rides: m?.rides ?? courses.map(\.rides).reduce(0, +), laps: m?.laps ?? courses.map(\.laps).reduce(0, +),
                            metres: m?.metres ?? courses.map(\.metres).reduce(0, +), riders30: m?.riders30 ?? courses.map(\.riders30).max() ?? 0,
                            courses: courses))
        }
        maps.sort { ($0.riders, $1.name) > ($1.riders, $0.name) }
    }

    /// A map's name: one of Bikar's own packs' (`London`), or its id.
    public static func mapName(_ id: String) -> String { BuiltInPacks.pack(id)?.file.name ?? id }

    /// A course's name on one of Bikar's own maps, or its id.
    public static func courseName(map: String, course: String) -> String {
        guard let pack = BuiltInPacks.pack(map) else { return course }
        return pack.designs.first { $0.id == course }?.name ?? course
    }

    /// As the file is written: JSON with sorted keys, indented.
    public func encoded() -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)) ?? Data()
    }
}
