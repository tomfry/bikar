import Foundation

/// What a tally server signs, and when (docs/ledger.md, "Who does what"): at 00:15 UTC it adds up the day before and
/// records the totals and the day's link in its chain; whenever another tally key's day record arrives, it checks
/// that day against its own count and records an attestation. Pure: from the records the server holds and what it
/// has counted before, the records to sign now. `LedgerServer` runs it on a live server, `bikar ledger tally` on a
/// folder.
public enum TallyDuty {
    /// When the day's tally runs: a quarter of an hour into the next day, so records signed just before midnight
    /// have reached the server, and few riders have ridden again since.
    public static let after = 900.0
    /// Others' days are checked as far back as this (days).
    public static let attestWithin = 7

    /// What this server counted for a day: all it needs to check another server's day record (`attest`).
    public struct Count: Codable, Sendable, Equatable {
        public var day: Int
        public var root: String
        public var records: Int
        public var totals: String
        public var issued: Int

        public init(_ r: LedgerTally.Result) {
            day = r.day
            root = r.root.hex
            records = r.counted.count
            totals = r.totals.hex
            issued = r.issued
        }

        /// This server's check of another key's day record (`id`, signed by `signer`).
        public func attest(_ theirs: DayTally, id: Data, signer: Data) -> AttestTally {
            let agrees = theirs.day == day && theirs.root == root && theirs.records == records && theirs.totals == totals
            return AttestTally(day: day, signer: String(signer.hex.prefix(16)), of: id.hex, agrees: agrees, root: root, records: records,
                               totals: totals, issued: issued)
        }
    }

    /// What to sign now.
    public struct Work: Sendable {
        /// The day just added up, if one was due, and what it came to.
        public var tallied: LedgerTally.Result?
        /// The records to sign, in order: the totals, then the day record, then any attestations.
        public var records: [TallyMsg] = []
        /// Counts made this time (to keep for checking others' days later).
        public var counts: [Int: Count] = [:]
        /// Others' day records this checks, and whether it agrees with each.
        public var attested: [(signer: Data, day: Int, agrees: Bool)] = []

        public var isEmpty: Bool { records.isEmpty }
    }

    /// The day due at `now`: the day before, once it's a quarter past midnight (UTC).
    public static func dueDay(at now: Double) -> Int {
        let today = LedgerDay.of(now)
        return now - LedgerDay.start(today) >= after ? today - 1 : today - 2
    }

    /// What `me` (a trusted tally key) should sign now, from every record its ledger holds (`raws`, in any order).
    ///
    /// - The due day (`day`, or the one due at `now`) is added up if `me` has no day record for it or any later day
    ///   yet; its `prev` is the id of `me`'s latest earlier day record in the ledger, so the chain survives restarts
    ///   with nothing kept on the side.
    /// - Each day record by another trusted key, in the last `attestWithin` days, that `me` hasn't attested at that
    ///   very record's id, is checked against `counts[day]` (what `me` counted that day), or a count made now.
    /// - Nothing at all if `trust` doesn't trust `me`: untrusted servers keep and copy records but sign no totals.
    public static func work(records raws: [Data], me: Data, trust: TallyTrust, now: Double, witness: RatingWitness,
                            authors: [String: String] = [:], counts: [Int: Count] = [:], day: Int? = nil, checkSignatures: Bool = false,
                            ratingWorkBits: Int = RatingBook.defaultWorkBits) -> Work {
        var work = Work()
        guard trust.trusts(me) else { return work }
        let held = tallyRecords(raws)
        let mine = held.filter { $0.writer == me }
        var myDays: [Int: TallyRecord] = [:]
        var myAttests: Set<String> = []
        for r in mine {
            switch r.msg {
            case .day(let d): if myDays[d.day].map({ $0.time < r.time }) ?? true { myDays[d.day] = r }
            case .attest(let a): myAttests.insert(a.of)
            default: break
            }
        }

        var known = counts
        func count(_ day: Int) -> Count {
            if let c = known[day] { return c }
            let r = LedgerTally.tally(raws, witness: witness, day: day, authors: authors, checkSignatures: checkSignatures,
                                      ratingWorkBits: ratingWorkBits)
            let c = Count(r)
            known[day] = c
            work.counts[day] = c
            return c
        }

        let due = day ?? dueDay(at: now)
        // A day already added up isn't added up again, and nor is one before this key's latest day: its record would
        // have to name a later day's as the one before, and the chain would break.
        if myDays[due] == nil, !myDays.keys.contains(where: { $0 > due }) {
            let r = LedgerTally.tally(raws, witness: witness, day: due, authors: authors, checkSignatures: checkSignatures,
                                      ratingWorkBits: ratingWorkBits)
            let prev = myDays.filter { $0.key < due }.max { $0.key < $1.key }?.value.id
            work.tallied = r
            work.records = r.tallies + [.day(r.dayTally(prev: prev))]
            let c = Count(r)
            known[due] = c
            work.counts[due] = c
        }

        let theirs = held.filter { r in
            guard r.writer != me, trust.trusts(r.writer), case .day(let d) = r.msg else { return false }
            return d.day <= due && d.day > due - attestWithin && !myAttests.contains(r.id.hex)
        }
        // The newest of each key's records for a day (a key that signed its day twice is checked on the later).
        let latest = Dictionary(grouping: theirs) { "\($0.writer.hex):\($0.dayNumber)" }.values.compactMap { $0.max { $0.time < $1.time } }
        for r in latest.sorted(by: { ($0.dayNumber, $0.writer.hex) < ($1.dayNumber, $1.writer.hex) }) {
            guard case .day(let d) = r.msg else { continue }
            let a = count(d.day).attest(d, id: r.id, signer: r.writer)
            work.records.append(.attest(a))
            work.attested.append((r.writer, d.day, a.agrees))
        }
        return work
    }

    /// The day and attestation records among `raws` (their signatures were checked on the way in).
    static func tallyRecords(_ raws: [Data]) -> [TallyRecord] {
        raws.compactMap { raw in
            guard let (writer, time, item) = GossipItem.peek(raw), item.topic == GameTopic.tally.rawValue, let msg = TallyMsg(item.body) else { return nil }
            switch msg {
            case .day, .attest: return TallyRecord(writer: writer, time: time, msg: msg, raw: raw)
            default: return nil
            }
        }
    }
}
