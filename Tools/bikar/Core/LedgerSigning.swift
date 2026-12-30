import Foundation
import BikarCore

/// Signing a day's totals into a ledger folder no server is keeping (`bikar ledger tally --sign`; the caller holds its
/// `LedgerClaim`).
enum LedgerSigning {
    /// Signs `messages` and adds them to the folder's log, then reads the log back to see that they're there. Returns how many.
    static func write(_ messages: [TallyMsg], to folder: URL, by id: Identity, now: Double) throws -> Int {
        let log = try ArchiveLog(folder: folder)
        defer { log.close() }
        // Reading the log cuts off half a record left by a power cut or a full disk. Written after one, these would be read as
        // part of it, and lost.
        _ = log.load()
        var signed: [Data] = []
        for m in messages {
            let item = GossipItem(topic: GameTopic.tally.rawValue, scope: [], channel: 0, body: m.encoded())
            let raw = MeshNode.sign(item, identity: id, time: UInt64(now * 1000))
            guard LedgerRecord.open(raw) != nil else { continue }
            log.append(raw)
            signed.append(raw)
        }
        log.flush()
        let held = Set(ArchiveLog.read(folder: folder).records)
        guard !log.failed, signed.allSatisfy(held.contains) else {
            throw ToolFailure("The records couldn't all be written to \(folder.path): is the disk full? Sign the day again once there's room.")
        }
        return signed.count
    }
}
