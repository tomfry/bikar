import Foundation
import Synchronization

/// The app's side of an archive server (Bikar Server's relay node, `bikar node`), beyond what the network does: a
/// survey of what its ledger holds, for its screens, and, if its key is a tally key, the daily round (`TallyDuty`):
/// at 00:15 UTC the day before is added up and its totals and day record signed, and other tally keys' days are
/// checked and attested as they arrive. A server whose key isn't trusted still keeps and copies everyone's records;
/// it signs nothing.
///
/// The host calls `tick()` every few seconds and hands it the node's events (`take`); the counting runs on a queue of
/// its own, so neither the node nor the host's main thread waits for it.
public final class LedgerServer: Sendable {
    /// What it's doing, for the host's screens.
    public struct Status: Sendable, Equatable {
        /// This server's key is a tally key (the maintainers' or the gallery's `tallies`).
        public var trusted = false
        public var working = false
        /// Just started: catching up from other servers before it adds anything up (`settle`).
        public var settling = false
        /// The last day this server added up, when, how many totals it signed, and what it came to.
        public var lastDay: Int?
        public var lastRun: Double?
        public var lastTallies = 0
        public var lastRecords = 0
        /// Other tally keys' attestations of this server's latest day: those agreeing and those not (short IDs).
        public var agreedBy: [String] = []
        public var disagreedBy: [String] = []
        /// Others' days this server has checked, and how many it agreed with, since it started.
        public var attested = 0
        public var agreed = 0
        public var problem: String?
        public init() {}
    }

    public let node: PeerNode
    public let keys: TallyKeys
    /// Where this server keeps its counts of past days (to check others' days against), beside its ledger.
    public let folder: URL?
    private let witness: @Sendable () -> RatingWitness
    private let authors: @Sendable () -> [String: String]
    private let clock: @Sendable () -> Double
    private let ratingWorkBits: Int
    /// A server adds nothing up until it has been running this long (seconds): one just started, or back from time
    /// away, first catches up from the other servers, so it doesn't sign the totals of half a ledger.
    public let settle: Double
    private let startedAt: Double
    private let work = DispatchQueue(label: "bikar.ledger.tally", qos: .utility)

    private struct State {
        var status = Status()
        var survey: LedgerSurvey?
        var counts: [Int: TallyDuty.Count] = [:]
        var lastLook = -Double.infinity
        var lastSurvey = -Double.infinity
        var othersArrived = false
        var dueDone: Int?
    }

    private let state: Mutex<State>
    /// How often the ledger is looked over for work even when nothing says so (a day record missed in the events), and
    /// surveyed for the screens.
    public static let lookEvery = 1800.0
    public static let surveyEvery = 120.0

    public init(node: PeerNode, keys: TallyKeys, folder: URL?, witness: @escaping @Sendable () -> RatingWitness,
                authors: @escaping @Sendable () -> [String: String] = { [:] }, ratingWorkBits: Int = RatingBook.defaultWorkBits,
                settle: Double = 600, clock: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }) {
        self.node = node
        self.keys = keys
        self.folder = folder
        self.witness = witness
        self.authors = authors
        self.clock = clock
        self.ratingWorkBits = ratingWorkBits
        self.settle = settle
        startedAt = clock()
        var s = State()
        s.counts = Self.loadCounts(folder)
        state = Mutex(s)
    }

    public var status: Status { state.withLock { $0.status } }
    /// The latest survey of the ledger (nil until the first is done, a few seconds after starting).
    public var survey: LedgerSurvey? { state.withLock { $0.survey } }

    /// A node event: a tally record from another key means there may be a day to check.
    public func take(_ e: NetEvent) {
        guard case .archived(let writer, let item, _, _) = e, item.topic == GameTopic.tally.rawValue, writer != node.identity.publicKey else { return }
        state.withLock { $0.othersArrived = true }
    }

    /// Every few seconds: the tally if one's due, a check of others' days if any arrived, a fresh survey now and then.
    public func tick() {
        let now = clock()
        let trusted = keys.trusts(node.identity.publicKey)
        let due = TallyDuty.dueDay(at: now)
        let go: (look: Bool, survey: Bool) = state.withLock { s in
            s.status.trusted = trusted
            s.status.settling = trusted && now - startedAt < settle
            guard !s.status.working else { return (false, false) }
            // Others' records come in batches: look at most once a minute for them.
            let others = s.othersArrived && now - s.lastLook >= 60
            let look = trusted && now - startedAt >= settle && (s.dueDone != due || others || now - s.lastLook >= Self.lookEvery)
            let survey = now - s.lastSurvey >= Self.surveyEvery
            guard look || survey else { return (false, false) }
            s.status.working = true
            if look {
                s.othersArrived = false
                s.lastLook = now
            }
            s.lastSurvey = now
            return (look, survey)
        }
        guard go.look || go.survey else { return }
        node.archivedRecords { [self] raws in work.async { self.run(raws, now: now, look: go.look, due: due) {} } }
    }

    /// Looks the ledger over now, as `tick` would at `now`, and waits until it's done and surveyed (for tests and
    /// tools; never from the node's queue).
    public func runNow(at now: Double) {
        let done = DispatchSemaphore(value: 0)
        state.withLock { $0.status.working = true }
        node.archivedRecords { [self] raws in
            work.async {
                self.run(raws, now: now, look: self.keys.trusts(self.node.identity.publicKey), due: TallyDuty.dueDay(at: now)) { done.signal() }
            }
        }
        done.wait()
    }

    private func run(_ raws: [Data], now: Double, look: Bool, due: Int, done: @escaping @Sendable () -> Void) {
        let me = node.identity.publicKey
        let trust = keys.trust
        var signed = 0
        if look {
            let counts = state.withLock { $0.counts }
            let w = TallyDuty.work(records: raws, me: me, trust: trust, now: now, witness: witness(), authors: authors(), counts: counts,
                                   ratingWorkBits: ratingWorkBits)
            var failed = 0
            for m in w.records where node.record(m) == nil { failed += 1 }
            signed = w.records.count - failed
            state.withLock { s in
                for (d, c) in w.counts { s.counts[d] = c }
                s.counts = s.counts.filter { $0.key > due - 30 }
                s.dueDone = due
                if let r = w.tallied {
                    s.status.lastDay = r.day
                    s.status.lastRun = now
                    s.status.lastTallies = r.tallies.count
                    s.status.lastRecords = r.counted.count
                }
                s.status.attested += w.attested.count
                s.status.agreed += w.attested.filter(\.agrees).count
                s.status.problem = failed > 0 ? "\(failed) of \(w.records.count) records couldn't be signed" : nil
            }
            if !w.counts.isEmpty { saveCounts() }
        }
        // What was just signed is in the ledger once the node has kept it: survey after it.
        let finish: @Sendable ([Data]) -> Void = { [self] all in
            let survey = LedgerSurvey(all, trust: trust, verify: false)
            state.withLock { s in
                s.survey = survey
                s.status.trusted = trust.trusts(me)
                if let mine = survey.days.filter({ $0.writer == me }).max(by: { $0.dayNumber < $1.dayNumber }) {
                    s.status.lastDay = s.status.lastDay.map { max($0, mine.dayNumber) } ?? mine.dayNumber
                    let checks = survey.attestations(of: mine).filter { trust.trusts($0.record.writer) }
                    s.status.agreedBy = checks.filter(\.attest.agrees).map { Identity.shortID($0.record.writer) }.sorted()
                    s.status.disagreedBy = checks.filter { !$0.attest.agrees }.map { Identity.shortID($0.record.writer) }.sorted()
                }
                s.status.working = false
            }
            done()
        }
        if signed > 0 {
            node.archivedRecords { [self] all in work.async { finish(all) } }
        } else {
            finish(raws)
        }
    }

    // MARK: Counts kept

    private static func countsURL(_ folder: URL?) -> URL? { folder?.appendingPathComponent("tally-counts.json") }

    private static func loadCounts(_ folder: URL?) -> [Int: TallyDuty.Count] {
        guard let url = countsURL(folder), let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([TallyDuty.Count].self, from: data) else { return [:] }
        return Dictionary(list.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func saveCounts() {
        guard let url = Self.countsURL(folder) else { return }
        let list = state.withLock { $0.counts.values.sorted { $0.day < $1.day } }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONWire.encode(list).write(to: url, options: .atomic)
    }
}

extension PeerNode {
    /// Every record this node's ledger holds, as signed (`MeshNode.archivedRecords`): `done` runs on the node's queue.
    public func archivedRecords(_ done: @escaping @Sendable ([Data]) -> Void) { mesh.archivedRecords(done) }

    /// The slot and version of every record it holds: on a device, its own records in the outbox
    /// (`MeshNode.archivedEntries`). `done` runs on the node's queue.
    public func archivedEntries(_ done: @escaping @Sendable ([ArchiveStore.Entry]) -> Void) { mesh.archivedEntries(done) }

    /// Puts a record this node signed earlier (a rating signed offline) into its outbox unchanged
    /// (`MeshNode.keep(signed:)`), so it needn't be signed again. False if it isn't one of this node's records.
    @discardableResult
    public func keep(raw: Data) -> Bool { mesh.keep(signed: raw) }
}
