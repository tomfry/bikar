import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Racing on maps riders add (AGENTS.md, "Sharing it"), on the app's side: a map downloaded for a race remembers where
/// it came from, its file can be shared with the same ID, and its lap records are kept by its whole ID.
@MainActor
@Suite(.serialized)
struct RaceMapTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("race-maps-\(UUID().uuidString)", isDirectory: true)
    }

    private var example: URL? {
        Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil)?.first { $0.lastPathComponent == "inferno-run.\(MapWad.fileExtension)" }
    }

    @Test func aMapFromARaceRemembersWhereItCameFromAndSharesAsItself() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let data = try Data(contentsOf: try #require(example))
        let report = MapValidation.check(wadData: data)
        let id = try #require(report.contentHash?.hex)
        let from = try #require(URL(string: "https://maps.example.org/inferno.bikarwad"))

        let maps = CustomMaps(folder: dir, bundled: { [] })
        let m = try maps.install(report, from: from)
        #expect(m.id == id)
        #expect(maps.origin(of: id) == from)
        #expect(MapLibrary.customMapID(of: m.routes[0].id) == id, "its routes know their map, for its races")

        // The next launch still knows.
        MapLibrary.removeDownloaded()
        let again = CustomMaps(folder: dir, bundled: { [] })
        await again.loadInstalled()
        #expect(again.origin(of: id) == from)
        #expect(MapLibrary.customMapID(of: m.routes[0].id) == id)

        // Its file, to share: the same map, with the same ID.
        let file = try #require(await again.shareableFile(id))
        #expect(file.pathExtension == MapWad.fileExtension)
        #expect(try MapWad.decode(Data(contentsOf: file)).contentID == id)

        // Deleted, it's forgotten.
        again.remove(id)
        #expect(again.origin(of: id) == nil)
        #expect(MapLibrary.customMapID(of: m.routes[0].id) == nil)
    }

    @Test func lapRecordsOnAnAddedMapAreKeptByItsWholeID() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let maps = CustomMaps(folder: dir, bundled: { [] })
        let m = try maps.install(MapValidation.check(wadData: Data(contentsOf: try #require(example))))
        let d = try #require(MapLibrary.find(m.routes[0].id))
        let name = MapLibrary.wireName(of: d)
        #expect(name == "\(d.id.prefix { $0 != "@" })@\(m.id)")
        let now = Date().timeIntervalSince1970
        let lap = LapMsg(map: name, lapTime: 400, at: now - 60, name: "Ann", flag: "GB", category: "C", avgPower: 220)
        #expect(NetworkService.keeps(lap, raw: Data(count: 300), now: now))
        // Another version of the map (another ID) isn't this one.
        var other = lap
        other.map = CustomMapNet.name(route: String(d.id.prefix { $0 != "@" }), mapID: String(repeating: "0", count: 64))
        #expect(!NetworkService.keeps(other, raw: Data(count: 300), now: now))
        // Kept from launch to launch, before the maps themselves load.
        let record = LapRecord(key: "k", name: "Ann", flag: "GB", category: "C", lapTime: 400, at: now - 60, raw: Data(count: 300))
        #expect(NetworkService.keptRecords([name: [record], "not a map": [record]], now: now).keys.sorted() == [name])
    }
}
