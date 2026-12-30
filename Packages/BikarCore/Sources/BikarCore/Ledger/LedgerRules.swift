import Foundation

/// The ledger's rules for Bikar (docs/ledger.md, "The app's rules"): which topics are records, what each record is
/// about (its subject, which with its writer and topic gives its slot), and what a record's body must be for an archive
/// server to keep it. BikarNet knows nothing of cycling; this is the `ArchivePolicy` it's given.
///
/// | Topic | Subject |
/// |---|---|
/// | 5 result | the race id, 8 bytes big-endian |
/// | 6 lap | the course's name on the network (`LapMsg.map`: `city`, or `<route>@<map ID>`) |
/// | 8 rating | the map's ID |
/// | 9 ridden | `<map>:<course>:<version>` |
/// | 10 tally | the tally's subject (`course:…`, `map:…`, `rider:…`, `day:…`, `attest:…`) |
///
/// Subjects other than a result's are UTF-8. A body that doesn't decode, isn't plausible or doesn't add up has no
/// subject, so no server keeps it and no device writes it.
///
/// The subjects themselves are the protocol's (BikarWire's `LedgerWire.subject`), so a node without these rules
/// (`bikar-relay --archive`) files every record where this one does; these rules only say which records are worth
/// keeping, and refuse one whose subject by them isn't the protocol's.
public enum LedgerRules {
    /// Results, laps, ratings, rides and tallies.
    public static let topics: Set<UInt8> = LedgerWire.topics
    /// The most slots one writer may fill on a server: a rider has a few hundred (a course each, a race each).
    public static let perWriter = LedgerWire.perWriter
    /// A device's outbox keeps its newest 2,000 race results; older ones are still in the ride's history.
    public static let outboxResults = 2_000
    /// The largest body a record may carry, as gossip bodies are.
    public static let maxBody = TopicRule.defaultMaxBody
    /// The most any one figure of a tally may be: every version refuses a tally with more, so totals stop there.
    public static let mostCounted = 10_000_000_000

    /// The most slots a tally key may fill on a server: one per course, map and rider with results, one a day for its
    /// chain and its attestations. Far more than anyone else, but still a bound.
    public static let perTallyKey = LedgerWire.perTallyKey

    /// The policy a node is given (`PeerNode.Config.archive`). `ratingWorkBits` is the proof of work a rating's or a
    /// ride's key must show (`RatingBook.defaultWorkBits`, fixed so records signed before the figure rises still
    /// count; tests use less). `exempt` says which writers are tally keys (`TallyKeys.trusts`, kept current from the
    /// gallery), allowed `perTallyKey` slots instead of `perWriter`: a server keeps every one of their totals.
    public static func policy(ratingWorkBits: Int = RatingBook.defaultWorkBits, exempt: (@Sendable (Data) -> Bool)? = nil) -> ArchivePolicy {
        var p = ArchivePolicy(topics: topics) { topic, body, writer in
            subject(topic: topic, body: body, writer: writer, ratingWorkBits: ratingWorkBits)
        }
        p.limits.perWriter = perWriter
        p.limits.perExempt = perTallyKey
        p.limits.outboxPerTopic = [GameTopic.result.rawValue: outboxResults]
        p.exempt = exempt
        return p
    }

    // MARK: Subjects

    /// A record's subject from its topic, body and writer, if its body is one the ledger keeps. Called for every
    /// record a node is offered, hears or loads, so it does only what it must: decode the body and check it.
    public static func subject(topic: UInt8, body: Data, writer: Data, ratingWorkBits: Int = RatingBook.defaultWorkBits) -> Data? {
        // The protocol's subject (any node files the record there), and the same by these rules, or it isn't kept.
        guard let s = LedgerWire.subject(topic: topic, body: body),
              s == keptSubject(topic: topic, body: body, writer: writer, ratingWorkBits: ratingWorkBits) else { return nil }
        return s
    }

    /// The subject of a record these rules keep, from the record's own type.
    static func keptSubject(topic: UInt8, body: Data, writer: Data, ratingWorkBits: Int) -> Data? {
        guard body.count <= maxBody, writer.count == 32, let t = GameTopic(rawValue: topic) else { return nil }
        switch t {
        case .result:
            guard let m = JSONWire.decode(ResultMsg.self, body), keeps(m) else { return nil }
            return subject(race: m.race)
        case .lap:
            guard let m = JSONWire.decode(LapMsg.self, body), keeps(m) else { return nil }
            return subject(lap: m.map)
        case .rating:
            guard let m = JSONWire.decode(RatingMsg.self, body), keeps(m, writer: writer, workBits: ratingWorkBits) else { return nil }
            return subject(rating: m.map)
        case .ridden:
            guard let m = JSONWire.decode(RiddenMsg.self, body), keeps(m, writer: writer, workBits: ratingWorkBits) else { return nil }
            return subject(ridden: m)
        case .tally:
            guard let m = TallyMsg(body) else { return nil }
            return subject(tally: m.subject)
        case .crossing, .thumbs, .report, .hideList, .start:
            return nil
        }
    }

    public static func subject(race: UInt64) -> Data { LedgerWire.subject(race: race) }

    public static func subject(lap course: String) -> Data { Data(course.utf8) }
    public static func subject(rating map: String) -> Data { Data(map.utf8) }
    public static func subject(ridden m: RiddenMsg) -> Data { Data(m.key.utf8) }
    public static func subject(tally s: TallySubject) -> Data { Data(s.description.utf8) }

    /// A record's slot, for fetching it (`PeerNode.fetch`): a writer's record of a topic about a subject.
    public static func slot(writer: Data, topic: GameTopic, subject: Data) -> Data {
        MeshNode.slot(writer: writer, topic: topic.rawValue, subject: subject)
    }

    // MARK: What's kept

    /// A race result: plausible, of a race (not a free ride's id 0), and a person's (a bot's result counts for nothing
    /// in any tally, so the ledger doesn't keep it).
    public static func keeps(_ m: ResultMsg) -> Bool { m.isLedgerRecord }

    /// A lap record: a best lap (`LapMsg.best`: every lap is gossiped, and a slower one kept from the gossip would put
    /// the best out of its slot), plausible, of a course this version could name, and a real lap (the app keeps none
    /// under 30 s).
    public static func keeps(_ m: LapMsg) -> Bool {
        m.isLedgerRecord && (MapText.isIdentifier(m.map) || CustomMapNet.parse(m.map) != nil)
    }

    /// A rating, by the rules every phone applies (`RatingBook.admits`) that don't depend on when it was signed:
    /// plausible, a ride long enough to rate, and the proof of work of the key that signed it. A tally checks the rest
    /// (its age, and when its ride was) as of the day it adds up.
    public static func keeps(_ m: RatingMsg, writer: Data, workBits: Int = RatingBook.defaultWorkBits) -> Bool {
        m.isPlausible && m.proof.qualifies && Identity.checkWork(key: writer, nonce: m.pow, bits: workBits)
    }

    /// A rider's completions of a course: they add up (`RiddenMsg.isPlausible`), and the key that signed them shows
    /// its proof of work, as a rating's must. One without is refused.
    public static func keeps(_ m: RiddenMsg, writer: Data, workBits: Int = RatingBook.defaultWorkBits) -> Bool {
        guard m.isPlausible, let pow = m.pow else { return false }
        return Identity.checkWork(key: writer, nonce: pow, bits: workBits)
    }
}
