import Foundation
import Testing
import UIKit
import BikarCore
@testable import Bikar_Maps

/// A map that can't be saved when the app quits, or when it's closed for good, is kept whole somewhere else, or the app
/// doesn't quit. Everything here is in folders of its own.
@MainActor
struct RecoveryTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-recovery-\(UUID().uuidString)")
    private var shelf: RecoveredMaps { RecoveredMaps(root: root.appendingPathComponent("Recovered Maps")) }

    private func studio() throws -> Studio {
        let maps = root.appendingPathComponent("Maps")
        try MapProject.write(try MapTemplate.make(id: "ember-loop").files, to: maps.appendingPathComponent("ember-loop"))
        return Studio(library: Library(root: maps, defaults: UserDefaults(suiteName: "bikar-maps-tests-\(UUID().uuidString)")!, recovered: shelf))
    }

    /// The studio's map open with a change that isn't saved.
    private func changed(_ s: Studio) async throws -> MapProject {
        s.open(try #require(s.library.mine.first))
        await s.waitUntilOpen()
        let p = try #require(s.project)
        p.autosaves = false
        p.set("theme.json", Data(#"{"time":"night"}"#.utf8), action: "Night")
        return p
    }

    private func lock(_ url: URL, _ locked: Bool) throws {
        try FileManager.default.setAttributes([.posixPermissions: locked ? 0o555 : 0o755], ofItemAtPath: url.path)
    }

    private func clean(_ locked: [URL] = []) {
        for u in locked { try? lock(u, false) }
        try? FileManager.default.removeItem(at: root)
    }

    @Test func quittingWithTheFolderGoneKeepsTheWholeMap() async throws {
        defer { clean() }
        let s = try studio(), p = try await changed(s)
        let mine = p.files, folder = try #require(p.folder)
        try FileManager.default.removeItem(at: folder)
        #expect(s.readyToQuit())
        #expect(s.readyToQuit(), "asked again as it goes")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let kept = shelf.list()
        #expect(kept.count == 1)
        let item = try #require(kept.first)
        #expect(item.name == p.name && item.folder.lastPathComponent.hasPrefix(p.name + " 20"))
        #expect(item.from == folder.path && item.why?.isEmpty == false)
        #expect(try MapWad.read(folder: item.folder).files == mine)
        // Still open with its changes, so it isn't offered until the app opens again.
        #expect(s.library.recoveredMaps().isEmpty)

        // The next launch.
        let next = Studio(library: Library(root: root.appendingPathComponent("Maps"), defaults: UserDefaults(suiteName: "bikar-maps-tests-\(UUID().uuidString)")!, recovered: shelf))
        next.lookForRecovered()
        #expect(next.showingRecovered && next.recovered.map(\.id) == [item.id])
        next.openRecovered(item)
        await next.waitUntilOpen()
        #expect(!next.showingRecovered && next.recovered.isEmpty)
        let back = try #require(next.project)
        #expect(back.files == mine && !back.isReadOnly)
        #expect(next.library.mine.count == 1 && shelf.list().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: try #require(back.folder).appendingPathComponent("tools").path))
    }

    @Test func quittingWithAFolderThatCantBeWrittenKeepsTheWholeMap() async throws {
        let s = try studio(), p = try await changed(s)
        let folder = try #require(p.folder)
        defer { clean([folder]) }
        let before = try MapWad.read(folder: folder).files
        try lock(folder, true)
        #expect(s.readyToQuit())
        #expect(try MapWad.read(folder: folder).files == before)
        #expect(try MapWad.read(folder: try #require(shelf.list().first).folder).files == p.files)
        // A change since is kept too, in place of the first.
        p.set("theme.json", Data(#"{"time":"day"}"#.utf8), action: "Day")
        #expect(s.readyToQuit())
        #expect(shelf.list().count == 1)
        #expect(try MapWad.read(folder: try #require(shelf.list().first).folder).files == p.files)
        // It didn't quit after all, and now it saves: there's nothing to offer.
        try lock(folder, false)
        try p.save()
        #expect(shelf.list().isEmpty && p.recoveredFolder == nil)
    }

    @Test func aVersionThatCantBePutAsideInTheFolderIsKeptElsewhere() async throws {
        let s = try studio(), p = try await changed(s)
        let folder = try #require(p.folder)
        defer { clean([folder]) }
        try Data(#"{"time":"sunset"}"#.utf8).write(to: folder.appendingPathComponent("theme.json"))
        try lock(folder, true)
        #expect(s.readyToQuit())
        #expect(try MapWad.read(folder: try #require(shelf.list().first).folder).files == p.files)
    }

    @Test func theAppDoesntQuitIfNothingCanBeKept() async throws {
        let s = try studio(), p = try await changed(s)
        defer { clean() }
        try FileManager.default.removeItem(at: try #require(p.folder))
        // Where the kept maps' folder goes there's a file.
        try Data("in the way".utf8).write(to: shelf.root)
        #expect(!s.readyToQuit())
        #expect(s.quitStopped?.project === p && s.quitStopped?.why.contains(p.name) == true)
        // Out of the way, it can.
        try FileManager.default.removeItem(at: shelf.root)
        #expect(s.readyToQuit())
        #expect(s.quitStopped == nil && shelf.list().count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shelf.root.path).count == 1, "no half-written ones")
    }

    /// AppKit's own Quit, as ⌘Q, the Dock and logging out ask it: if the guard didn't hold, these tests would end here.
    @Test func sayingNoStopsTheAppQuitting() {
        QuitGuard.install()
        let before = QuitGuard.allows
        defer { QuitGuard.allows = before }
        var asked = 0
        QuitGuard.allows = { asked += 1; return false }
        QuitGuard.quit()
        #expect(asked == 1)
    }

    @Test func aMapTakenOffTheListIsKeptAndOfferedAtOnce() async throws {
        let s = try studio()
        let folder = root.appendingPathComponent("Elsewhere")
        defer { clean([folder]) }
        try MapProject.write(try MapTemplate.make(id: "far-loop").files, to: folder)
        let e = s.library.open(file: folder)
        s.open(e)
        await s.waitUntilOpen()
        let p = try #require(s.project)
        p.autosaves = false
        p.set("theme.json", Data(#"{"time":"night"}"#.utf8), action: "Night")
        try lock(folder, true)
        // Nowhere to keep it: it stays.
        try Data("in the way".utf8).write(to: shelf.root)
        s.removeFromList(e)
        #expect(s.library.opened.count == 1 && s.project === p && s.openError != nil)
        try FileManager.default.removeItem(at: shelf.root)
        s.removeFromList(e)
        #expect(s.library.opened.isEmpty && s.project == nil)
        #expect(s.showingRecovered && s.recovered.count == 1)
        #expect(try MapWad.read(folder: try #require(s.recovered.first).folder).files == p.files)
        // Discarded.
        s.discardRecovered(try #require(s.recovered.first))
        #expect(s.recovered.isEmpty && !s.showingRecovered && shelf.list().isEmpty)
    }
}
