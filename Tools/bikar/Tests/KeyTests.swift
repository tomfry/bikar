import CryptoKit
import Foundation
import Testing
import BikarCore

/// Identities and keys on disk: never lost, never readable by others.
struct IdentityFileTests {
    private let bits = 4

    @Test func madeOnceThenKept() throws {
        let t = try TemporaryFolder(), file = t.file("identity")
        let first = try IdentityFile.load(file, bits: bits), second = try IdentityFile.load(file, bits: bits)
        #expect(first.identity.exported == second.identity.exported)
        #expect(first.setAside == nil && second.setAside == nil)
        #expect(try mode(file) == 0o600)
        #expect(t.names == ["identity"], "nothing left behind")
    }

    @Test func aDamagedFileIsSetAsideNotLost() throws {
        for damaged in [Data(repeating: 9, count: 39), Data()] {
            let t = try TemporaryFolder(), file = t.file("identity")
            try damaged.write(to: file)
            let loaded = try IdentityFile.load(file, bits: bits)
            let aside = try #require(loaded.setAside)
            #expect(try Data(contentsOf: aside) == damaged)
            #expect(aside.lastPathComponent.hasPrefix("identity.unreadable-"))
            #expect(try IdentityFile.load(file, bits: bits).identity.exported == loaded.identity.exported, "the new one stays")
        }
    }

    /// A read that fails says nothing about the key: it's left where it is, and there's no new identity.
    @Test(.enabled(if: getuid() != 0)) func aFileThatWontReadIsLeftAlone() throws {
        let t = try TemporaryFolder(), file = t.file("identity")
        let id = Identity.generate(bits: bits)
        try writePrivate(id.exported, to: file)
        chmod(file.path, 0)
        #expect(throws: IdentityFile.Failure.self) { try IdentityFile.load(file, bits: bits) }
        #expect(t.names == ["identity"])
        chmod(file.path, 0o600)
        #expect(try IdentityFile.load(file, bits: bits).identity.exported == id.exported)
    }

    @Test func moreWorkKeepsTheKeyAndClosesTheFile() throws {
        let t = try TemporaryFolder(), file = t.file("identity")
        var old = Identity.generate(bits: 0)
        while old.meetsWork(bits: 8) { old = Identity.generate(bits: 0) }
        try old.exported.write(to: file)
        chmod(file.path, 0o644)
        let id = try IdentityFile.load(file, bits: 8).identity
        #expect(id.publicKey == old.publicKey && id.meetsWork(bits: 8))
        #expect(try Data(contentsOf: file) == id.exported)
        #expect(try mode(file) == 0o600)
    }

    @Test(.enabled(if: getuid() != 0)) func anIdentityThatCantBeSavedIsntUsed() throws {
        let t = try TemporaryFolder()
        chmod(t.url.path, 0o500)
        defer { chmod(t.url.path, 0o700) }
        #expect(throws: IdentityFile.Failure.self) { try IdentityFile.load(t.file("identity"), bits: bits) }
    }
}

struct KeyFileTests {
    @Test func replacingAKeyKeepsTheOldOne() throws {
        let t = try TemporaryFolder(), file = t.file("maintainer.key")
        let first = try KeyFile.make(at: file, replacing: false)
        #expect(first.kept == nil)
        let held = try Data(contentsOf: file)
        #expect(held == Data(first.key.rawRepresentation.hex.utf8))
        #expect(throws: ToolFailure.self) { try KeyFile.make(at: file, replacing: false) }
        #expect(try Data(contentsOf: file) == held)

        let second = try KeyFile.make(at: file, replacing: true)
        let kept = try #require(second.kept)
        #expect(try Data(contentsOf: kept) == held)
        #expect(try Data(contentsOf: file) == Data(second.key.rawRepresentation.hex.utf8))
        #expect(try mode(kept) == 0o600 && mode(file) == 0o600)
    }
}
