import Foundation

/// Whose tally records a device believes (docs/ledger.md, `tally`): a maintainer's key (`ModerationBook.maintainerKeys`)
/// or one the map gallery's signed index names in `tallies`. Anyone can write a tally record and servers keep them all,
/// so a device takes no notice of one signed by any other key.
public struct TallyTrust: Sendable, Equatable {
    /// The trusted keys (32 bytes each), sorted, each once.
    public let keys: [Data]

    public init(maintainers: [String] = ModerationBook.maintainerKeys, tallies: [String] = []) {
        let all = (maintainers + tallies).compactMap { Data(hex: $0.lowercased()) }.filter { $0.count == 32 }
        keys = Array(Set(all)).sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// The maintainers' keys and the tally keys of a gallery index this device has read (`MapGallery.read` checked its
    /// signature); just the maintainers' without one.
    public init(gallery: MapGallery?, maintainers: [String] = ModerationBook.maintainerKeys) {
        self.init(maintainers: maintainers, tallies: gallery?.tallies ?? [])
    }

    public func trusts(_ writer: Data) -> Bool { keys.contains(writer) }

    /// The slots where the trusted keys' records of a subject live: what a device fetches (`PeerNode.fetch`) to show it.
    public func slots(_ subject: TallySubject) -> [Data] {
        keys.map { LedgerRules.slot(writer: $0, topic: .tally, subject: LedgerRules.subject(tally: subject)) }
    }

    /// A tally record from anywhere (a fetch, a file), opened: nil unless it's a tally record, its signature is its
    /// writer's, and its writer is trusted.
    public func open(_ raw: Data) -> TallyRecord? {
        guard raw.count <= ArchiveLimits().maxRecord, let (writer, time, item) = GossipItem.open(raw),
              item.topic == GameTopic.tally.rawValue, trusts(writer), let msg = TallyMsg(item.body) else { return nil }
        return TallyRecord(writer: writer, time: time, msg: msg, raw: raw)
    }
}

/// A trusted tally record: who signed it, when, and what it says.
public struct TallyRecord: Sendable, Equatable {
    public var writer: Data
    /// When it was signed, milliseconds since 1970.
    public var time: UInt64
    public var msg: TallyMsg
    /// The signed record, for keeping and checking again.
    public var raw: Data

    /// The record's id: the first 8 bytes of the SHA-256 of `raw` (a day record's `prev`, an attestation's `of`).
    public var id: Data { GossipStore.id(of: raw) }
}

/// The tally records a device has fetched, kept for next time: the newest from each trusted key for each subject.
/// Saved as the signed records themselves, each checked again on reading against the trust it's read with.
public struct TallyBook: Sendable, Equatable {
    private struct Slot: Hashable {
        var subject: String
        var writer: Data
    }

    private var held: [Slot: TallyRecord] = [:]
    /// The most records kept; past it, those signed longest ago go first.
    public var maxRecords = 2_000

    public init() {}

    public var count: Int { held.count }
    public var records: [TallyRecord] { held.values.sorted { ($0.msg.subject.description, $0.time) < ($1.msg.subject.description, $1.time) } }

    /// Takes a record (`TallyTrust.open` it first): true if it's new, or newer than what was held from its writer.
    @discardableResult
    public mutating func take(_ r: TallyRecord) -> Bool {
        let slot = Slot(subject: r.msg.subject.description, writer: r.writer)
        if let old = held[slot], !(r.time > old.time || (r.time == old.time && old.id.lexicographicallyPrecedes(r.id))) { return false }
        held[slot] = r
        while held.count > maxRecords, let oldest = held.min(by: { ($0.value.time, $0.key.subject) < ($1.value.time, $1.key.subject) }) {
            held[oldest.key] = nil
        }
        return held[slot] != nil
    }

    /// Opens and takes a record, if `trust` believes it.
    @discardableResult
    public mutating func take(raw: Data, trust: TallyTrust) -> Bool { trust.open(raw).map { take($0) } ?? false }

    /// What to show for a subject: of the trusted keys' records, the one counting up to the latest moment (the newest
    /// signed, if two say the same).
    public func latest(_ subject: TallySubject) -> TallyRecord? {
        let s = subject.description
        return held.values.filter { $0.msg.subject.description == s }.max { ($0.msg.issued, $0.time) < ($1.msg.issued, $1.time) }
    }

    /// Whether a day is checked: a trusted key's day record for it, and another trusted key's attestation that agrees
    /// with that very record.
    public func isChecked(day: Int) -> Bool {
        let days = held.values.filter { if case .day(let d) = $0.msg { d.day == day } else { false } }
        return days.contains { d in
            let signer = String(d.writer.hex.prefix(16)), id = d.id.hex
            return held.values.contains { r in
                guard r.writer != d.writer, case .attest(let a) = r.msg else { return false }
                return a.day == day && a.signer == signer && a.of == id && a.agrees
            }
        }
    }

    /// Lets go of records the trust no longer believes (a tally key the gallery dropped).
    public mutating func keep(trusted trust: TallyTrust) {
        held = held.filter { trust.trusts($0.key.writer) }
    }

    /// Saved as the signed records (`{"format": 1, "records": [base64…]}`).
    public func encoded() -> Data { JSONWire.encode(Saved(format: 1, records: records.map(\.raw))) }

    /// A saved book, each record opened again against `trust` (anything that doesn't is left out).
    public init(_ data: Data, trust: TallyTrust) {
        self.init()
        for raw in JSONWire.decode(Saved.self, data)?.records ?? [] { take(raw: raw, trust: trust) }
    }

    private struct Saved: Codable {
        var format: Int
        var records: [Data]
    }
}
