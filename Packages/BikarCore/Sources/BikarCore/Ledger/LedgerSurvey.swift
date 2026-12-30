import Foundation

/// What a ledger holds, read from its signed records (a server's, or a folder of one): how many of each topic and from
/// how many writers, the tally keys' latest totals for each course and map, and every day record and attestation, by
/// whoever wrote it. What Bikar Server's Ledger pane shows and `bikar ledger` prints.
///
/// Only the tally records are opened (a few thousand a day); the rest are counted from their envelopes, so a survey of
/// millions of records is quick.
public struct LedgerSurvey: Sendable {
    public var records = 0
    public var bytes = 0
    public var byTopic: [UInt8: Int] = [:]
    public var writers = 0
    /// The trusted keys' course, map, day and attestation records: the newest of each subject from each key.
    public var trusted = TallyBook()
    /// Every day record and every attestation, whoever signed them (`verify` checks the chains of untrusted keys too).
    public var days: [TallyRecord] = []
    public var attests: [TallyRecord] = []
    /// Tally records whose signature didn't check out (with `verify`).
    public var forged = 0
    public let trust: TallyTrust

    /// Surveys `raws`. `verify` checks the tally records' signatures (a folder read from disk); a server's own
    /// ledger was checked as it came in.
    public init(_ raws: [Data], trust: TallyTrust, verify: Bool = true) {
        self.trust = trust
        trusted.maxRecords = 1_000_000
        var keys = Set<Data>()
        for raw in raws {
            guard let (writer, time, item) = GossipItem.peek(raw) else { continue }
            records += 1
            bytes += raw.count
            byTopic[item.topic, default: 0] += 1
            keys.insert(writer)
            guard item.topic == GameTopic.tally.rawValue, let msg = TallyMsg(item.body) else { continue }
            switch msg {
            case .rider: continue
            default: break
            }
            if verify, GossipItem.open(raw) == nil {
                forged += 1
                continue
            }
            let r = TallyRecord(writer: writer, time: time, msg: msg, raw: raw)
            switch msg {
            case .day: days.append(r)
            case .attest: attests.append(r)
            default: break
            }
            if trust.trusts(writer) { trusted.take(r) }
        }
        writers = keys.count
        days.sort { ($0.dayNumber, $0.time) < ($1.dayNumber, $1.time) }
    }

    /// A topic's name, for listings.
    public static func topicName(_ t: UInt8) -> String { GameTopic(rawValue: t).map { "\($0)" } ?? "topic \(t)" }

    // MARK: Days

    /// The latest day a trusted key tallied, and its record (the newest signed, if two keys did).
    public var latestDay: TallyRecord? {
        days.filter { trust.trusts($0.writer) }.max { ($0.dayNumber, $0.time) < ($1.dayNumber, $1.time) }
    }

    /// The attestations of one day record, by whoever wrote them.
    public func attestations(of day: TallyRecord) -> [(record: TallyRecord, attest: AttestTally)] {
        let signer = String(day.writer.hex.prefix(16)), id = day.id.hex
        return attests.compactMap { r in
            guard r.writer != day.writer, case .attest(let a) = r.msg, a.day == day.dayNumber, a.signer == signer, a.of == id else { return nil }
            return (r, a)
        }
    }

    /// Whether a trusted key's day record has an agreeing attestation from another trusted key (`TallyBook`).
    public func isChecked(_ day: TallyRecord) -> Bool {
        attestations(of: day).contains { trust.trusts($0.record.writer) && $0.attest.agrees }
    }

    /// One link of a writer's day chain, and whether it holds.
    public struct Link: Sendable, Equatable {
        public var day: Int
        public var id: Data
        public var prev: String?
        /// `prev` names this writer's previous day record (none for the first), and no other record claims its day.
        public var holds: Bool
        public var problem: String?
    }

    /// Each writer's day records in day order, each checked against the one before.
    public func chains() -> [(writer: Data, links: [Link])] {
        let byWriter = Dictionary(grouping: days, by: \.writer)
        return byWriter.keys.sorted { $0.lexicographicallyPrecedes($1) }.map { w in
            let list = byWriter[w]!.sorted { ($0.dayNumber, $0.time) < ($1.dayNumber, $1.time) }
            var links: [Link] = []
            var before: TallyRecord?
            for r in list {
                guard case .day(let d) = r.msg else { continue }
                var problem: String?
                if let b = before {
                    if b.dayNumber == d.day {
                        problem = "a second record for this day"
                    } else if d.prev != b.id.hex {
                        problem = d.prev == nil ? "names no previous day, but \(LedgerDay.name(b.dayNumber)) came before"
                            : "names \(d.prev!) as the day before, not \(LedgerDay.name(b.dayNumber))'s \(b.id.hex)"
                    }
                } else if let p = d.prev {
                    problem = "names \(p) as the day before, which isn't here"
                }
                links.append(Link(day: d.day, id: r.id, prev: d.prev, holds: problem == nil, problem: problem))
                before = r
            }
            return (w, links)
        }
    }

    // MARK: Totals

    /// The latest trusted course and map totals.
    public var courses: [CourseTally] {
        trusted.records.compactMap { if case .course(let c) = $0.msg { c } else { nil } }.reduce(into: [String: CourseTally]()) { out, c in
            let k = TallySubject.course(map: c.map, course: c.course, version: c.version).description
            if out[k].map({ $0.issued < c.issued }) ?? true { out[k] = c }
        }.values.sorted { ($0.map, $0.course, $0.version) < ($1.map, $1.course, $1.version) }
    }

    public var maps: [MapTally] {
        trusted.records.compactMap { if case .map(let m) = $0.msg { m } else { nil } }.reduce(into: [String: MapTally]()) { out, m in
            if out[m.map].map({ $0.issued < m.issued }) ?? true { out[m.map] = m }
        }.values.sorted { $0.map < $1.map }
    }
}

extension TallyRecord {
    /// The day a day or attestation record is about (other kinds: the day they count up to).
    var dayNumber: Int {
        switch msg {
        case .day(let d): d.day
        case .attest(let a): a.day
        default: LedgerDay.of(Double(msg.issued) - 1)
        }
    }
}
