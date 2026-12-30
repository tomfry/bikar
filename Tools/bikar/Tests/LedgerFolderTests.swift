import Foundation
import Testing
import BikarCore

/// One server to a ledger folder, and what's signed into one by hand.
struct LedgerFolderTests {
    @Test func aSecondServerIsRefusedUntilTheFirstStops() throws {
        let t = try TemporaryFolder()
        #expect(!LedgerClaim.isTaken(t.url))
        var first: LedgerClaim? = try LedgerClaim(t.url)
        #expect(first != nil && LedgerClaim.isTaken(t.url))
        #expect(throws: LedgerClaim.InUse.self) { try LedgerClaim(t.url) }
        #expect("\(LedgerClaim.InUse(folder: t.url))".contains(t.url.path), "it says which folder")
        first = nil
        #expect(!LedgerClaim.isTaken(t.url))
        _ = try LedgerClaim(t.url)
    }

    @Test func otherFoldersAreFree() throws {
        let t = try TemporaryFolder()
        let main = try LedgerClaim(t.file("main")), test = try LedgerClaim(t.file("test"))
        withExtendedLifetime((main, test)) {}
    }

    /// Killed, a server runs nothing on its way out: macOS lets go of its lock.
    @Test func aCrashLetsGo() async throws {
        let t = try TemporaryFolder()
        let server = Process(), out = Pipe()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        server.arguments = ["-e", "use Fcntl ':flock'; $| = 1; open(F, '>>', $ARGV[0]) or die; flock(F, LOCK_EX) or die; print \"held\\n\"; sleep 60;",
                            t.file("server.lock").path]
        server.standardOutput = out
        try server.run()
        #expect(try out.fileHandleForReading.read(upToCount: 5) == Data("held\n".utf8))
        #expect(throws: LedgerClaim.InUse.self) { try LedgerClaim(t.url) }
        kill(server.processIdentifier, SIGKILL)
        server.waitUntilExit()
        _ = try LedgerClaim(t.url)
    }

    /// An older server, which takes no claim, holds only the ledger's own lock.
    @Test func anOlderServerCountsToo() throws {
        let t = try TemporaryFolder()
        let log = try ArchiveLog(folder: t.url)
        #expect(LedgerClaim.isTaken(t.url))
        #expect(throws: LedgerClaim.InUse.self) { try LedgerClaim(t.url) }
        log.close()
        // And with the claim held, the node's log opens and takes its own lock.
        let claim = try LedgerClaim(t.url)
        let mine = try ArchiveLog(folder: t.url)
        #expect(ArchiveLog.inUse(t.url))
        withExtendedLifetime((claim, mine)) {}
    }

    private func day(_ n: Int) -> TallyMsg {
        .day(LedgerTally.tally([], witness: RatingWitness(), day: n).dayTally(prev: nil))
    }

    @Test func aSignedDayIsReadBack() throws {
        let t = try TemporaryFolder(), key = throwawayKey()
        #expect(try LedgerSigning.write([day(20_000)], to: t.url, by: key, now: 1_800_000_000) == 1)
        let held = LedgerRecord.live(ArchiveLog.read(folder: t.url).records)
        #expect(held.map(\.writer) == [key.publicKey], "signed by the key, and its signature checks out")
        #expect(!ArchiveLog.inUse(t.url), "and the log closed")
    }

    /// Half a record at the end of the log (a power cut, a full disk) mustn't swallow what's signed after it.
    @Test func aDaySignedAfterATornRecordIsKept() throws {
        let t = try TemporaryFolder(), key = throwawayKey()
        _ = try LedgerSigning.write([day(20_000)], to: t.url, by: key, now: 1_800_000_000)
        let h = try FileHandle(forWritingTo: t.file("records.log"))
        try h.seekToEnd()
        try h.write(contentsOf: Data([0, 0, 1, 0]) + Data(repeating: 7, count: 40))
        try h.close()
        #expect(try LedgerSigning.write([day(20_001)], to: t.url, by: key, now: 1_800_086_400) == 1)
        #expect(ArchiveLog.read(folder: t.url).records.count == 2, "the day before the tear and the one after")
        #expect(try ArchiveLog(folder: t.url).load().count == 2, "and a server starting on it keeps both")
    }

    @Test func aLogThatCantBeWrittenSaysSo() throws {
        let t = try TemporaryFolder()
        // A folder where the log should be.
        try FileManager.default.createDirectory(at: t.file("records.log"), withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try LedgerSigning.write([day(20_000)], to: t.url, by: throwawayKey(), now: 1_800_000_000) }
    }
}

/// What a server has seen of riders is saved when it changes, not each time it looks.
struct WitnessNoteTests {
    @Test func onlyAChangeCounts() {
        var w = RatingWitness()
        let key = throwawayKey().publicKey, noon = 20_000.5 * 86_400
        // Seen; the same day again; now it's a bot; another day.
        let changed = [(false, 0.0), (false, 60), (true, 120), (true, 86_400)].map { w.note(key, bot: $0.0, at: noon + $0.1) }
        #expect(changed == [true, false, true, true])
        #expect(w.seen(key)?.days == 2)
    }
}
