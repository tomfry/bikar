import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Reporting and hiding maps (AGENTS.md, "Hidden maps"), on the app's side: a rider hides a map and brings it back; a
/// hidden map is refused when its file is opened, when it's added, and when a race's link offers it; the maintainers'
/// hide list takes a map off the device with a note; a report is kept and written as an email. Uses a map that comes
/// with the app (Inferno Run), by its file alone.
@MainActor
@Suite(.serialized)
struct HiddenMapTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hidden-maps-\(UUID().uuidString)", isDirectory: true)
    }

    private var exampleFile: URL? {
        Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil)?.first { $0.lastPathComponent == "inferno-run.\(MapWad.fileExtension)" }
    }

    @Test func aRiderHidesAMapAndBringsItBack() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let source = try #require(exampleFile)
        let maps = CustomMaps(folder: dir, bundled: { [source] })
        await maps.addBundled()
        let m = try #require(maps.installed.first)
        let route = try #require(m.routes.first?.id)

        maps.hide(m.id, name: m.name, author: m.author)
        #expect(maps.installed.isEmpty, "out of Your maps")
        #expect(MapLibrary.find(route) == nil, "its routes are gone from the library")
        #expect(maps.isHidden(m.id))
        #expect(maps.hidden.map(\.id) == [m.id])
        #expect(maps.hidden.first?.name == m.name && maps.hidden.first?.author == m.author, "Settings can name it")
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(m.id).path), "its files are kept, to come back")
        maps.hide(m.id, name: m.name, author: m.author)
        #expect(maps.hidden.count == 1, "hidden once")

        // Next launch: still hidden, still not loaded, and not added again as a map that comes with Bikar.
        MapLibrary.removeDownloaded()
        let again = CustomMaps(folder: dir, bundled: { [source] })
        await again.loadInstalled()
        await again.addBundled()
        #expect(again.installed.isEmpty)
        #expect(again.hidden.map(\.id) == [m.id])
        #expect(MapLibrary.find(route) == nil)

        // Unhidden in Settings: back in Your maps as it was.
        again.unhide(m.id)
        #expect(again.hidden.isEmpty)
        for _ in 0..<200 where again.installed.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(again.installed.map(\.id) == [m.id])
        #expect(MapLibrary.find(route) != nil)
        #expect(!again.isHidden(m.id))
    }

    @Test func aHiddenMapIsRefusedWhenItsFileIsOpenedOrAdded() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let source = try #require(exampleFile)
        let report = MapValidation.check(wadData: try Data(contentsOf: source))
        let id = try #require(report.contentHash?.hex)
        let maps = CustomMaps(folder: dir, bundled: { [source] })
        // Hidden (from the gallery, say) before it was ever added.
        maps.hide(id, name: report.file?.name ?? "", author: report.file?.author.name ?? "")

        // Opened from Files, AirDrop or Mail: refused, nothing asked.
        maps.offer(fileAt: source)
        for _ in 0..<200 where maps.checking { try await Task.sleep(for: .milliseconds(50)) }
        #expect(maps.pending == nil)
        #expect(maps.failure?.contains("You've hidden") == true, "\(maps.failure ?? "")")
        maps.failure = nil
        // Not added as a map that comes with Bikar, nor through the install a race's download uses.
        await maps.addBundled()
        #expect(maps.installed.isEmpty)
        #expect(throws: (any Error).self) { try maps.install(report) }
        #expect(throws: (any Error).self) { try maps.install(report, from: URL(string: "https://maps.example.org/m.bikarwad")!) }
        #expect(maps.installed.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(id).path))
    }

    @Test func aHiddenMapIsRefusedWhenARaceLinkOffersIt() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let data = try Data(contentsOf: try #require(exampleFile))
        let report = MapValidation.check(wadData: data)
        let id = try #require(report.contentHash?.hex)
        let maps = CustomMaps(folder: dir, bundled: { [] })
        let m = try maps.install(report)
        let code = try #require(PrivateCode.makeCustom(mode: .scratch, mapID: id, route: 0, laps: 2, start: Date(), waitFor: 0))
        let get = try #require(URL(string: "https://maps.example.org/m.bikarwad"))
        // Before it's hidden, the link's race is joinable here.
        guard case .race(let e) = PrivateCode.read(link: RaceLink.Parts(code: code, mapID: id, download: get)) else {
            Issue.record("the race should be joinable with the map here")
            return
        }
        #expect(e.mapWad == id)
        #expect(maps.refusal(id) == nil)

        maps.hide(id, name: m.name, author: m.author)
        // Its routes are gone, so the link now asks for the map: refused, by the link's whole ID or the code's 12 bytes.
        guard case .needsMap(let invite) = PrivateCode.read(link: RaceLink.Parts(code: code, mapID: id, download: get)) else {
            Issue.record("a hidden map's race needs the map")
            return
        }
        #expect(maps.refusal(for: invite)?.contains("You've hidden") == true)
        guard case .needsMap(let typed) = PrivateCode.read(code) else {
            Issue.record("the code alone needs the map too")
            return
        }
        #expect(maps.refusal(for: typed) != nil)
        // Another map's race isn't.
        let other = String(repeating: "0f", count: 32)
        let otherCode = try #require(PrivateCode.makeCustom(mode: .scratch, mapID: other, route: 0, laps: 2, start: Date()))
        if case .needsMap(let o) = PrivateCode.read(otherCode) { #expect(maps.refusal(for: o) == nil) }
        // The race itself is never joined.
        #expect(maps.refusal(e.mapWad!) != nil)

        // Downloaded from the link (as the private race page does): the file checks out as the race's map, and is
        // refused before the rider is asked.
        let fetched = try await RaceMapDownload.fetch(get, wants: { invite.wants($0) }) { _ in
            let once = Once(data)
            return RaceMapDownload.Response(status: 200, declaredLength: Int64(data.count), next: { once.take() })
        }
        #expect(fetched.id == id)
        #expect(maps.refusal(fetched.id) != nil)
        #expect(throws: (any Error).self) { try maps.install(fetched.report, from: get) }
    }

    @Test func theMaintainersListTakesAMapOffWithANote() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let source = try #require(exampleFile)
        let report = MapValidation.check(wadData: try Data(contentsOf: source))
        let id = try #require(report.contentHash?.hex)
        let maps = CustomMaps(folder: dir, bundled: { [] })
        let m = try maps.install(report)

        let gone = maps.adoptMaintainersHidden([id])
        #expect(gone == m.routes.map(\.id), "the routes that went, to move a ride set up on one")
        #expect(maps.installed.isEmpty)
        #expect(MapLibrary.find(m.routes[0].id) == nil)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(id).path), "its files are deleted")
        #expect(maps.withdrawn.map(\.name) == [m.name], "a note under Your maps")
        #expect(maps.refusal(id) == CustomMaps.withdrawnMessage)
        #expect(maps.hidden.isEmpty, "not the rider's to bring back")
        maps.offer(fileAt: source)
        for _ in 0..<200 where maps.checking { try await Task.sleep(for: .milliseconds(50)) }
        #expect(maps.pending == nil && maps.failure == CustomMaps.withdrawnMessage)

        // The note stays until it's read.
        let again = CustomMaps(folder: dir, bundled: { [] })
        #expect(again.withdrawn.map(\.id) == [id])
        again.dismissWithdrawn()
        #expect(again.withdrawn.isEmpty)
        #expect(CustomMaps(folder: dir, bundled: { [] }).withdrawn.isEmpty)

        // A kept map named by a list the app already holds at launch: never loaded, its files deleted, with the note.
        let dir2 = folder()
        defer { try? FileManager.default.removeItem(at: dir2) }
        MapLibrary.removeDownloaded()
        _ = try CustomMaps(folder: dir2, bundled: { [] }).install(report)
        MapLibrary.removeDownloaded()
        let launch = CustomMaps(folder: dir2, bundled: { [] })
        launch.adoptMaintainersHidden([id])
        await launch.loadInstalled()
        #expect(launch.installed.isEmpty)
        #expect(launch.withdrawn.map(\.name) == [m.name])
        #expect(!FileManager.default.fileExists(atPath: dir2.appendingPathComponent(id).path))
    }

    @Test func aReportIsKeptAndWrittenAsAnEmail() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let id = String(repeating: "ab", count: 32)
        let maps = CustomMaps(folder: dir, bundled: { [] })
        let url = try #require(maps.report(id, name: "Ember Loop", author: "Ash", reason: .offensive))
        #expect(url.scheme == "mailto")
        #expect(url.absoluteString.hasPrefix("mailto:support@bikar.app?"))
        #expect(url.absoluteString.contains(id))
        #expect(maps.reports.map(\.reason) == [.offensive])
        #expect(!maps.isHidden(id), "reporting alone doesn't hide it")
        #expect(CustomMaps(folder: dir, bundled: { [] }).reports.map(\.id) == [id], "kept on this device")
        // Forgetting the maps (for tests) forgets what was hidden and reported too.
        maps.hide(id, name: "Ember Loop", author: "Ash")
        maps.removeAll()
        #expect(maps.hidden.isEmpty && maps.reports.isEmpty)
    }

    /// The status file's hide list, naming a map, is read with its maps and their signature.
    @Test func theStatusFilesHideListCarriesMaps() throws {
        let key = Identity.generate(bits: 0)
        let map = String(repeating: "cd", count: 32)
        let list = HideList(version: 0, issued: 0, entries: [], signature: "", maintainer: "")
            .next(adding: HideList.Entry(key: String(repeating: "ab", count: 32), action: .hideName), maps: [map], by: key)
        let json = String(decoding: JSONWire.encode(list), as: UTF8.self)
        let file = Data(#"{"format": "bikar-status", "version": 1, "latest": "1.2", "devices": {"mac": {"download": "https://www.bikar.app/hubfs/bikar/downloads/Bikar-1.2-mac.dmg"}, "iphone": {"download": ""}}, "hideList": \#(json)}"#.utf8)
        let s = try AppStatus.decode(file)
        #expect(s.problems.isEmpty, "\(s.problems)")
        #expect(s.hideList?.maps == [map])
        #expect(s.hideList?.hiddenMaps == [map])
        var book = ModerationBook()
        #expect(book.adopt(try #require(s.hideList), trusting: [key.publicKey.hex]))
        #expect(book.hiddenMaps == [map])
    }
}

/// A download's body, handed over once.
private final class Once: @unchecked Sendable {
    private var data: Data?
    private let lock = NSLock()
    init(_ d: Data) { data = d }
    func take() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        let d = data
        data = nil
        return d
    }
}
