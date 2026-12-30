import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The maps that come with Bikar (Box Hill, Cheddar Gorge, Inferno Run and The Blocklands, `Content/ExampleMaps`) join
/// the rider's own maps
/// (`CustomMaps.addBundled`): once, on a new install or for a rider who's been riding a while; never again once deleted
/// or hidden (by the rider, any version; by the maintainers' list, by its ID); and a newer version replaces the rider's
/// older copy, a ride set up on it moving with it. Each "launch" is a new `CustomMaps` on the same folder, as the app
/// makes at launch (`loadInstalled`, then `addBundled`).
@MainActor
@Suite(.serialized)
struct BundledMapTests {
    /// The maps Bikar comes with, by key (their files' names), in the order Your maps lists them (by name).
    static let keys = ["box-hill", "cheddar-gorge", "inferno-run", "blocklands"]
    static let names = ["Box Hill Circuit", "Cheddar Gorge", "Inferno Run", "The Blocklands"]

    private func ids() throws -> [String] { try Self.keys.map { try id(try appFile($0)) } }

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("bundled-maps-\(UUID().uuidString)", isDirectory: true)
    }

    /// A launch: the kept maps, then the bundled ones.
    @discardableResult
    private func launch(_ dir: URL, bundled: [URL]? = nil, hiddenByMaintainers: Set<String> = []) async -> (CustomMaps, [String: String]) {
        MapLibrary.removeDownloaded()
        let maps = bundled.map { files in CustomMaps(folder: dir, bundled: { files }) } ?? CustomMaps(folder: dir)
        maps.adoptMaintainersHidden(hiddenByMaintainers)
        await maps.loadInstalled()
        let moved = await maps.addBundled()
        return (maps, moved)
    }

    private func keptFolders(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter(CustomMaps.isMapID).sorted()
    }

    private var appFiles: [URL] { Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil) ?? [] }

    /// One of the app's files, by its name (`inferno-run`).
    private func appFile(_ name: String) throws -> URL {
        try #require(appFiles.first { $0.deletingPathExtension().lastPathComponent == name }, "the app carries \(name).bikarwad")
    }

    /// A small map of the tests' own, as a map that comes with Bikar would be: Bikar's template, `version` as given, and
    /// `blurb` to make another file of the same version.
    private func versioned(_ version: Int, blurb: String = "A loop for the tests.", in dir: URL) throws -> URL {
        var files = try MapTemplate.make(id: "bundle-loop").files
        guard case .object(var o) = try JSONValue.parse(try #require(files["map.json"])) else { throw MapWadError("no map.json") }
        o["version"] = .number(Double(version))
        o["blurb"] = .string(blurb)
        files["map.json"] = JSONValue.object(o).prettyData
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("bundle-loop-\(version)-\(UUID().uuidString.prefix(6)).\(MapWad.fileExtension)")
        try MapWad(files: files).write(to: url)
        #expect(MapValidation.check(wad: MapWad(files: files)).ok)
        return url
    }

    private func id(_ url: URL) throws -> String { try MapWad.decode(Data(contentsOf: url)).contentID }

    // MARK: Added once

    @Test func aNewInstallHasEveryMapBikarComesWithUnderYourMaps() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let ids = try ids()
        let (maps, moved) = await launch(dir)
        #expect(moved.isEmpty)
        #expect(Set(maps.installed.map(\.id)) == Set(ids))
        #expect(maps.installed.map(\.name) == Self.names, "by name")
        for m in maps.installed {
            #expect(m.checkedByBikar, "\(m.name): signed by the maintainer, so Checked by Bikar")
            #expect(m.bundled, "\(m.name): comes with Bikar")
            #expect(!m.routes.isEmpty && m.routes.allSatisfy { MapLibrary.find($0.id) != nil && MapLibrary.isCustom($0.id) })
            #expect(!m.routes.contains { MapLibrary.isMultiplayer($0.id) }, "never on the calendar or with others")
            #expect(try MapWad.read(folder: dir.appendingPathComponent(m.id)).contentID == m.id, "kept under its ID, as any added map")
        }
        for (key, id) in zip(Self.keys, ids) { #expect(maps.bundledCopies[key]?.id == id, "\(key)'s copy is noted") }

        // The next launch reads them as kept maps, and adds nothing more.
        let (again, movedAgain) = await launch(dir)
        #expect(movedAgain.isEmpty)
        #expect(Set(again.installed.map(\.id)) == Set(ids))
        #expect(keptFolders(dir) == ids.sorted())
    }

    @Test func aRiderWhoHadInfernoRunKeepsItAndGetsTheOthers() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        // Added from the old example card, before Bikar kept a note of the maps that come with it.
        let report = MapValidation.check(wadData: try Data(contentsOf: try appFile("inferno-run")))
        let had = try CustomMaps(folder: dir, bundled: { [] }).install(report)
        #expect(!had.bundled)
        let (maps, _) = await launch(dir)
        #expect(maps.installed.count == Self.keys.count)
        #expect(maps.installed.contains { $0.id == had.id && $0.bundled }, "the same map, now known as one that comes with Bikar")
        #expect(keptFolders(dir).count == Self.keys.count)
    }

    @Test func forgettingTheMapsIsANewInstall() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let (maps, _) = await launch(dir)
        let inferno = try #require(maps.installed.first { $0.key == "inferno-run" })
        maps.remove(inferno.id)
        maps.removeAll()   // -bikar-forget-maps
        #expect(maps.installed.isEmpty && keptFolders(dir).isEmpty && maps.bundledCopies.isEmpty)
        let (again, _) = await launch(dir)
        #expect(again.installed.count == Self.keys.count, "they all come back, as on a new install")
    }

    // MARK: Deleted or hidden

    @Test func aDeletedMapIsNeverAddedBackInAnyVersion() async throws {
        let dir = folder(), files = folder()
        defer { for d in [dir, files] { try? FileManager.default.removeItem(at: d) }; MapLibrary.removeDownloaded() }
        let (maps, _) = await launch(dir)
        let inferno = try #require(maps.installed.first { $0.key == "inferno-run" })
        maps.remove(inferno.id)
        #expect(maps.bundledCopies["inferno-run"]?.deleted == true)
        let (again, _) = await launch(dir)
        #expect(again.installed.map(\.key) == Self.keys.filter { $0 != "inferno-run" }, "deleted: not added back")
        #expect(!keptFolders(dir).contains(inferno.id))

        // Nor a newer version of it.
        let v1 = try versioned(1, in: files), v2 = try versioned(2, in: files)
        let (first, _) = await launch(dir, bundled: [v1])
        let loop = try #require(first.installed.first { $0.key == "bundle-loop" })
        first.remove(loop.id)
        let (later, _) = await launch(dir, bundled: [v2])
        #expect(!later.installed.contains { $0.key == "bundle-loop" }, "a newer version of a deleted map isn't added")

        // Unless the rider adds it again themselves: then it's theirs, and the next version updates it.
        let mine = try later.install(MapValidation.check(wadData: Data(contentsOf: v2)))
        #expect(later.bundledCopies["bundle-loop"]?.deleted == false && later.bundledCopies["bundle-loop"]?.id == mine.id)
        let v3 = try versioned(3, in: files)
        let (updated, _) = await launch(dir, bundled: [v3])
        #expect(updated.installed.filter { $0.key == "bundle-loop" }.map(\.version) == [3])
    }

    @Test func aHiddenMapIsNotAddedBackAndComesBackWhenUnhidden() async throws {
        let dir = folder(), files = folder()
        defer { for d in [dir, files] { try? FileManager.default.removeItem(at: d) }; MapLibrary.removeDownloaded() }
        let (maps, _) = await launch(dir)
        let inferno = try #require(maps.installed.first { $0.key == "inferno-run" })
        maps.hide(inferno.id, name: inferno.name, author: inferno.author)
        let (again, _) = await launch(dir)
        #expect(again.installed.map(\.key) == Self.keys.filter { $0 != "inferno-run" }, "hidden: not added back")
        #expect(again.isHidden(inferno.id))
        again.unhide(inferno.id)
        for _ in 0..<200 where !again.installed.contains(where: { $0.id == inferno.id }) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(again.installed.contains { $0.id == inferno.id }, "unhidden, it's back as it was")
        let (after, _) = await launch(dir)
        #expect(after.installed.count == Self.keys.count)

        // A version the rider hid keeps a newer one from being pushed on them.
        let v1 = try versioned(1, in: files), v2 = try versioned(2, in: files)
        let (first, _) = await launch(dir, bundled: [v1])
        let loop = try #require(first.installed.first { $0.key == "bundle-loop" })
        first.hide(loop.id, name: loop.name, author: loop.author)
        let (later, _) = await launch(dir, bundled: [v2])
        #expect(!later.installed.contains { $0.key == "bundle-loop" }, "a newer version of a hidden map isn't added")
        let v2ID = try id(v2)
        #expect(!keptFolders(dir).contains(v2ID))
    }

    @Test func aMapOnTheMaintainersHideListIsNotAdded() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir); MapLibrary.removeDownloaded() }
        let boxHill = try id(try appFile("box-hill"))
        let (maps, _) = await launch(dir, hiddenByMaintainers: [boxHill])
        #expect(maps.installed.map(\.key) == Self.keys.filter { $0 != "box-hill" })
        #expect(!keptFolders(dir).contains(boxHill))
        #expect(maps.refusal(boxHill) == CustomMaps.withdrawnMessage)
    }

    // MARK: Newer versions

    @Test func aNewerVersionReplacesTheRidersCopyAndTheRideMovesWithIt() async throws {
        let dir = folder(), files = folder()
        defer { for d in [dir, files] { try? FileManager.default.removeItem(at: d) }; MapLibrary.removeDownloaded() }
        let v1 = try versioned(1, in: files), v2 = try versioned(2, in: files)
        let v2ID = try id(v2)
        let (first, _) = await launch(dir, bundled: [v1])
        let old = try #require(first.installed.first)
        #expect(old.version == 1 && old.bundled)
        let oldRoute = try #require(old.routes.first?.id)

        let (later, moved) = await launch(dir, bundled: [v2])
        let new = try #require(later.installed.first)
        #expect(later.installed.count == 1, "replaced, not beside it")
        #expect(new.version == 2 && new.id == v2ID)
        #expect(keptFolders(dir) == [new.id], "the old version's files are gone")
        let newRoute = try #require(new.routes.first?.id)
        #expect(moved == [oldRoute: newRoute], "a ride set up on its route moves to the same route on the new version")
        #expect(CustomMaps.routeKey(oldRoute) == CustomMaps.routeKey(newRoute))
        #expect(MapLibrary.find(oldRoute) == nil && MapLibrary.find(newRoute) != nil)
        #expect(later.bundledCopies["bundle-loop"]?.id == new.id && later.bundledCopies["bundle-loop"]?.version == 2)

        // The same version again (another file) doesn't replace it, nor an older one.
        let again = try versioned(2, blurb: "The same version, packed again.", in: files)
        let (same, _) = await launch(dir, bundled: [again])
        #expect(same.installed.map(\.id) == [new.id])
        let (older, _) = await launch(dir, bundled: [v1])
        #expect(older.installed.map(\.id) == [new.id], "never downgraded")
    }

    @Test func aRiderWithANewerVersionKeepsItAndAnOlderCopyIsUpdated() async throws {
        let dir = folder(), files = folder()
        defer { for d in [dir, files] { try? FileManager.default.removeItem(at: d) }; MapLibrary.removeDownloaded() }
        let v1 = try versioned(1, in: files), v2 = try versioned(2, in: files), v3 = try versioned(3, in: files)
        // Got version 3 from the gallery: version 2, coming with Bikar, isn't added beside it.
        let gallery = CustomMaps(folder: dir, bundled: { [] })
        let mine = try gallery.install(MapValidation.check(wadData: Data(contentsOf: v3)))
        let (maps, _) = await launch(dir, bundled: [v2])
        #expect(maps.installed.map(\.id) == [mine.id])
        // Deleting that copy is remembered too: the bundled version doesn't step in.
        maps.remove(mine.id)
        let (after, _) = await launch(dir, bundled: [v2])
        #expect(after.installed.isEmpty)

        // A copy from before Bikar kept its notes (version 1, added as an example once) is updated to version 2.
        let dir2 = folder()
        defer { try? FileManager.default.removeItem(at: dir2) }
        MapLibrary.removeDownloaded()
        _ = try CustomMaps(folder: dir2, bundled: { [] }).install(MapValidation.check(wadData: Data(contentsOf: v1)))
        let (updated, moved) = await launch(dir2, bundled: [v2])
        #expect(updated.installed.map(\.version) == [2])
        #expect(moved.count == 1)
    }

    /// Someone else's map with the same id in map.json isn't the one that comes with Bikar: it stays, and Bikar's is added.
    @Test func anotherAuthorsMapWithTheSameIDIsLeftAlone() async throws {
        let dir = folder(), files = folder()
        defer { for d in [dir, files] { try? FileManager.default.removeItem(at: d) }; MapLibrary.removeDownloaded() }
        var other = try MapTemplate.make(id: "bundle-loop").files
        guard case .object(var o) = try JSONValue.parse(try #require(other["map.json"])) else { throw MapWadError("no map.json") }
        o["version"] = .number(9)
        o["author"] = .object(["name": .string("Someone")])
        other["map.json"] = JSONValue.object(o).prettyData
        let theirs = try CustomMaps(folder: dir, bundled: { [] }).install(MapValidation.check(wad: MapWad(files: other)))
        let (maps, moved) = await launch(dir, bundled: [try versioned(1, in: files)])
        #expect(moved.isEmpty)
        #expect(maps.installed.count == 2)
        #expect(maps.installed.contains { $0.id == theirs.id && !$0.bundled })
    }
}
