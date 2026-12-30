import Foundation

/// What a tally record totals (docs/ledger.md, `tally`): its subject, written as a string in the record and hashed into
/// its slot. A device works out the subjects of what it shows, and so the slots to fetch (`TallyTrust.slots`).
public enum TallySubject: Hashable, Sendable, CustomStringConvertible {
    /// Everyone's totals for one version of a course: `course:<map>:<course>:<version>`.
    case course(map: String, course: String, version: String)
    /// A map's totals over its courses, and a map file's ratings: `map:<map>`.
    case map(String)
    /// One rider's races, wins and podiums: `rider:<the first 16 hex of their key>`.
    case rider(String)
    /// The day's link in the chain: `day:<yyyy-mm-dd>`.
    case day(Int)
    /// Another server's check of a tally server's day: `attest:<yyyy-mm-dd>:<the first 16 hex of the key whose day it checks>`.
    case attest(day: Int, signer: String)

    /// The subject for a rider's key.
    public static func rider(key: Data) -> TallySubject { .rider(String(key.hex.prefix(16))) }
    /// The subject for a check of a tally key's day.
    public static func attest(day: Int, of key: Data) -> TallySubject { .attest(day: day, signer: String(key.hex.prefix(16))) }

    public var description: String {
        switch self {
        case .course(let map, let course, let version): "course:\(RiddenMsg.key(map: map, course: course, version: version))"
        case .map(let map): "map:\(map)"
        case .rider(let key): "rider:\(key)"
        case .day(let day): "day:\(LedgerDay.name(day))"
        case .attest(let day, let signer): "attest:\(LedgerDay.name(day)):\(signer)"
        }
    }

    /// A subject read from a record, if it's one written exactly as `description` writes it.
    public init?(_ s: String) {
        guard s.utf8.count <= 256 else { return nil }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch (parts.first, parts.count) {
        case ("course", 4):
            guard RiddenMsg.isMap(parts[1]), MapText.isIdentifier(parts[2]), RiddenMsg.isVersion(parts[3]) else { return nil }
            self = .course(map: parts[1], course: parts[2], version: parts[3])
        case ("map", 2):
            guard RiddenMsg.isMap(parts[1]) else { return nil }
            self = .map(parts[1])
        case ("rider", 2):
            guard Self.isShortKey(parts[1]) else { return nil }
            self = .rider(parts[1])
        case ("day", 2):
            guard let day = LedgerDay.parse(parts[1]) else { return nil }
            self = .day(day)
        case ("attest", 3):
            guard let day = LedgerDay.parse(parts[1]), Self.isShortKey(parts[2]) else { return nil }
            self = .attest(day: day, signer: parts[2])
        default:
            return nil
        }
    }

    /// The first 16 hex digits of a key, in lower case.
    public static func isShortKey(_ s: String) -> Bool { RiddenMsg.isVersion(s) }
}
