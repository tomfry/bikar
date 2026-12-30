import Foundation

/// One ledger record (docs/ledger.md, "Records") opened: who wrote it, when, its topic and body, and where it lives.
/// Opened through `LedgerRules`, so a record that opens is one an archive server would keep.
public struct LedgerRecord: Sendable, Hashable {
    /// The signed item, exactly as its writer signed it.
    public var raw: Data
    /// The writer's public key (32 bytes).
    public var writer: Data
    /// When the writer signed it, milliseconds since 1970: its version.
    public var time: UInt64
    public var topic: UInt8
    public var body: Data
    /// What it's about (`LedgerRules.subject`): with the writer and topic, its slot.
    public var subject: Data
    public var slot: ArchiveSlot
    /// The first 8 bytes of the SHA-256 of `raw`, as gossip ids are.
    public var id: Data

    /// When it was signed, seconds since 1970.
    public var signed: Double { Double(time) / 1000 }

    /// Its slot and version (24 bytes): what the network compares to tell whether two servers hold the same record
    /// (offers, and the digest tree's marks), and so what the day chain's root is made of.
    public var entry: Data {
        var d = slot.data
        d.appendBE(time)
        return d
    }

    /// A signed record opened and checked as an archive server checks it: no bigger than a record may be, of a ledger
    /// topic, with a body the app's rules accept, and (with `verify`) signed by its writer. A server's own ledger was
    /// checked as it came in, so adding it up can skip the signatures, which are the costly part.
    public static func open(_ raw: Data, verify: Bool = true, ratingWorkBits: Int = RatingBook.defaultWorkBits) -> LedgerRecord? {
        guard raw.count <= ArchiveLimits().maxRecord, let env = Wire.peek(raw), env.kind == .item, let item = GossipItem.peek(raw)?.item,
              LedgerRules.topics.contains(item.topic),
              let subject = LedgerRules.subject(topic: item.topic, body: item.body, writer: env.sender, ratingWorkBits: ratingWorkBits)
        else { return nil }
        if verify, !Wire.verify(env) { return nil }
        return LedgerRecord(raw: raw, writer: env.sender, time: env.time, topic: item.topic, body: item.body, subject: subject,
                            slot: ArchiveSlot(writer: env.sender, topic: item.topic, subject: subject), id: GossipStore.id(of: raw))
    }

    /// Newer than another record in the same slot: signed later, or at the same moment with the larger id. The same
    /// rule as the network's (`ArchiveStore.Record.isNewer`), so a tally keeps what every server keeps.
    public func isNewer(than other: LedgerRecord) -> Bool {
        time != other.time ? time > other.time : other.id.lexicographicallyPrecedes(id)
    }

    /// What a ledger's log holds, opened and checked (`open`): the newest record of each slot, in slot order. A log
    /// keeps old versions until it's rewritten; this is the ledger they make.
    public static func live(_ raws: [Data], verify: Bool = true, ratingWorkBits: Int = RatingBook.defaultWorkBits) -> [LedgerRecord] {
        newestBySlot(raws.compactMap { open($0, verify: verify, ratingWorkBits: ratingWorkBits) })
    }

    /// The newest record of each slot, in slot order: what a ledger holding these records holds.
    public static func newestBySlot(_ records: [LedgerRecord]) -> [LedgerRecord] {
        var best: [ArchiveSlot: LedgerRecord] = [:]
        for r in records where best[r.slot].map({ r.isNewer(than: $0) }) ?? true { best[r.slot] = r }
        return best.values.sorted { $0.slot < $1.slot }
    }
}

/// Days on the ledger: whole days since 1970 (UTC), as `RatingWitness` counts them, and their `yyyy-mm-dd` names in
/// the `day:` and `attest:` subjects. Worked out by hand rather than with a calendar, so every device names a day alike.
public enum LedgerDay {
    public static let seconds = 86_400.0

    /// The day a moment (seconds since 1970) falls on.
    public static func of(_ t: Double) -> Int { RatingWitness.day(t) }

    /// The moment a day starts, seconds since 1970.
    public static func start(_ day: Int) -> Double { Double(day) * seconds }

    /// `2026-11-14` for a day (the proleptic Gregorian calendar, as ISO 8601 has it).
    public static func name(_ day: Int) -> String {
        let (y, m, d) = civil(day)
        let year = String(y), pad = String(repeating: "0", count: max(0, 4 - year.count))
        return "\(pad)\(year)-\(m < 10 ? "0" : "")\(m)-\(d < 10 ? "0" : "")\(d)"
    }

    /// The day a `yyyy-mm-dd` name is, if it's a real date written exactly so.
    public static func parse(_ s: String) -> Int? {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]), (1...12).contains(m), (1...31).contains(d)
        else { return nil }
        let day = days(y, m, d)
        return name(day) == s ? day : nil
    }

    /// Howard Hinnant's `days_from_civil` and `civil_from_days`.
    private static func days(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func civil(_ z0: Int) -> (Int, Int, Int) {
        let z = z0 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }
}

/// The Merkle root the day chain carries (docs/ledger.md, `day:`): a binary tree of SHA-256 over the items in the
/// order given, each leaf `SHA-256(0x00 ‖ item)` and each node `SHA-256(0x01 ‖ left ‖ right)`, a lone last node
/// carried up a level as it is (never paired with itself, so two lists can't share a root). An empty list's root is
/// `SHA-256` of nothing.
public enum LedgerMerkle {
    public static func root(_ items: [Data]) -> Data {
        guard !items.isEmpty else { return Data().sha256() }
        var level = items.map { (Data([0]) + $0).sha256() }
        while level.count > 1 {
            var next: [Data] = []
            next.reserveCapacity((level.count + 1) / 2)
            var i = 0
            while i < level.count {
                next.append(i + 1 < level.count ? (Data([1]) + level[i] + level[i + 1]).sha256() : level[i])
                i += 2
            }
            level = next
        }
        return level[0]
    }
}
