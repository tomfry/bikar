import Foundation

/// One server's hold on a ledger folder (docs/ledger.md): Bikar Server and `bikar node` take it before they start, so two
/// copies on one Mac never write to the same ledger or go on the network with the same identity.
///
/// It's a lock (`flock`) on `server.lock` in the folder, held for as long as this object lives. macOS lets go of it when the
/// process ends, however it ends, so a crash never leaves a folder locked; the file itself stays and means nothing. The
/// ledger's own lock (`ArchiveLog.inUse`) is looked at too: an older build holds only that one.
final class LedgerClaim: Sendable {
    /// Another server has the folder.
    struct InUse: Error, CustomStringConvertible {
        let folder: URL
        var description: String { "Another Bikar server on this Mac is keeping the ledger in \(folder.path)" }
    }

    private let fd: Int32

    /// Takes the folder (made if it isn't there), or throws `InUse`. Where a lock can't be had at all (a disk that has none),
    /// the server runs without one rather than not at all.
    init(_ folder: URL) throws {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(Self.file(folder).path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        if fd >= 0, !Self.lock(fd) {
            close(fd)
            throw InUse(folder: folder)
        }
        if Self.isHeld(folder.appendingPathComponent("lock")) {
            if fd >= 0 { close(fd) }
            throw InUse(folder: folder)
        }
        self.fd = fd
    }

    deinit { if fd >= 0 { close(fd) } }

    /// Whether a server has the folder now. Changes nothing.
    static func isTaken(_ folder: URL) -> Bool { isHeld(file(folder)) || isHeld(folder.appendingPathComponent("lock")) }

    private static func file(_ folder: URL) -> URL { folder.appendingPathComponent("server.lock") }

    /// False only when someone else has it.
    private static func lock(_ fd: Int32) -> Bool { flock(fd, LOCK_EX | LOCK_NB) == 0 || errno != EWOULDBLOCK }

    private static func isHeld(_ file: URL) -> Bool {
        let fd = open(file.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return !lock(fd)
    }
}
