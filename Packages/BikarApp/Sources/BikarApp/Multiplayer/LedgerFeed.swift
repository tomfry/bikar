import Foundation
import BikarCore

/// What a node writes to the ledger for the rider (docs/ledger.md, "On the device"): `PeerNode`, or a stand-in in the
/// tests. Each record goes into the node's outbox (on disk, under `LedgerFeed.folder`) until archive servers take it.
protocol LedgerWriter: AnyObject {
    /// Whose outbox it is: the rider's key, on a network.
    var writer: Data { get }
    var ledgerNetwork: String { get }
    /// The rider's completions of a course (`CourseLog`): a record only, never gossiped.
    func record(_ ridden: RiddenMsg) -> Data?
    /// A best lap ridden before the ledger kept them: a record only (it was gossiped when it was ridden).
    func recordBest(_ lap: LapMsg) -> Data?
}

extension PeerNode: LedgerWriter {
    var writer: Data { identity.publicKey }
    var ledgerNetwork: String { config.network }

    func recordBest(_ lap: LapMsg) -> Data? {
        var l = lap
        l.best = true
        return record(GossipItem(topic: GameTopic.lap.rawValue, scope: GameTopic.lap.scope, channel: 0, body: JSONWire.encode(l)))
    }
}

/// Feeds the ledger from what the device keeps anyway. The network runs only while the rider rides with others, so
/// nothing can be signed on a solo ride: the rider's course log (`Progress.courses`) is the outbox's source instead.
/// Whenever the node starts (and after a ride with it running), each course whose entry has changed since it was last
/// recorded is recorded again, and so is any best lap of the rider's the ledger hasn't got; the node's own outbox then
/// holds them until servers take them.
///
/// What was recorded is marked here, per rider key and network (an outbox is one key's, on one network): a course by
/// its totals, a course's best lap by its time. A new key, or another network, starts with no marks and records it all
/// again, which is harmless: a newer record replaces the older in its slot.
@MainActor
final class LedgerFeed {
    /// The rider's course log, and whether they count their rides (Settings › Privacy › Count my rides). Off, no
    /// `ridden` record is made; the log still counts, for the rider's own numbers.
    var log: () -> CourseLog = { CourseLog() }
    var counting: () -> Bool = { true }

    /// A course version as last recorded.
    struct Mark: Codable, Equatable {
        var rides: Int
        var laps: Int
        var metres: Int
        /// The latest ride's end, seconds since 1970.
        var at: Double

        init(_ e: CourseLog.Entry) {
            rides = e.rides
            laps = e.laps
            metres = e.metres
            at = e.proof.at
        }
    }

    /// One outbox's marks.
    struct Marks: Codable, Equatable {
        /// By `CourseLog.Entry.key`.
        var courses: [String: Mark] = [:]
        /// The best lap recorded on each course, seconds, by `LapMsg.map`.
        var laps: [String: Double] = [:]

        /// The best lap recorded on a course, unless nobody could have ridden it (a part lap that a version up to 0.9.8
        /// recorded as a whole one): the rider's next real best then takes its slot.
        func best(on map: String) -> Double? { laps[map].flatMap { MapLap.isRideable($0, on: map) ? $0 : nil } }
    }

    /// By outbox (`owner`).
    private(set) var marks: [String: Marks]
    private let file: URL?

    /// Where the node keeps its outbox (`PeerNode.Config.archiveDirectory`: a folder for each network inside), and
    /// these marks beside it.
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Ledger", isDirectory: true)
    }

    /// `folder` nil keeps the marks in memory (tests).
    init(folder: URL? = LedgerFeed.folder) {
        file = folder?.appendingPathComponent("marks.json")
        marks = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Marks].self, from: $0) } ?? [:]
    }

    /// The outbox a writer's records go to.
    static func owner(_ w: any LedgerWriter) -> String { "\(w.ledgerNetwork):\(w.writer.hex)" }

    // MARK: Writing

    /// Records what has changed since it was last recorded: each course's entry (while counting), and each of `bestLaps`
    /// (the rider's own fastest on each course, as the app keeps them) faster than the best recorded there. Returns how
    /// many records were written.
    @discardableResult
    func catchUp(_ w: any LedgerWriter, bestLaps: [LapRecord] = []) -> Int {
        let owner = Self.owner(w)
        var m = marks[owner] ?? Marks()
        var written = 0
        if counting() {
            for e in log().entries.values.sorted(by: { $0.key < $1.key }) where m.courses[e.key] != Mark(e) {
                guard w.record(e.message) != nil else { continue }
                m.courses[e.key] = Mark(e)
                written += 1
            }
        }
        for r in bestLaps {
            guard var lap = r.lap, lap.lapTime < m.best(on: lap.map) ?? .infinity else { continue }
            lap.best = true
            guard w.recordBest(lap) != nil else { continue }
            m.laps[lap.map] = lap.lapTime
            written += 1
        }
        set(m, for: owner)
        return written
    }

    /// The best lap the ledger has from this writer on a course, if any.
    func recordedBest(on map: String, by w: any LedgerWriter) -> Double? { marks[Self.owner(w)]?.best(on: map) }

    /// A best lap was recorded as it was ridden (`PeerNode.publish(_:best:)`).
    func recorded(best lap: LapMsg, by w: any LedgerWriter) {
        let owner = Self.owner(w)
        var m = marks[owner] ?? Marks()
        guard lap.lapTime < m.best(on: lap.map) ?? .infinity else { return }
        m.laps[lap.map] = lap.lapTime
        set(m, for: owner)
    }

    /// Forgets a rider key that's been deleted (the node has stopped): its marks, and the records it signed that were
    /// waiting in the outbox. The rider's course log stays: it's the rider's, not the key's.
    func forget(key: Data, network: String) {
        set(nil, for: "\(network):\(key.hex)")
        guard let base = file?.deletingLastPathComponent() else { return }
        try? FileManager.default.removeItem(at: ArchiveLog.folder(base: base, network: network))
    }

    private func set(_ m: Marks?, for owner: String) {
        guard marks[owner] != m else { return }
        marks[owner] = m
        guard let file, let data = try? JSONEncoder().encode(marks) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

extension LapRecord {
    /// The lap as its rider signed it (the record's own bytes, checked when it was kept), with the course it's on.
    var lap: LapMsg? { GossipItem.peek(raw).flatMap { JSONWire.decode(LapMsg.self, $0.item.body) } }
}
