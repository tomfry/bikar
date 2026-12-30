import CryptoKit
import Foundation
import Testing
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The studio's own logic: saving and signatures in the project, the library's commands (rename, duplicate, Move to
/// Trash and Undo, opened files remembered), the looks, new blank maps and signing with your key.
@MainActor
struct StudioTests {
    private func tempFolder(_ name: String = "map") -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-studio-\(UUID().uuidString)").appendingPathComponent(name)
    }

    private func template(_ id: String = "test-loop") throws -> [String: Data] { try MapTemplate.make(id: id).files }

    // MARK: The project

    @Test func anEditDropsTheSignaturesButSigningKeepsThem() throws {
        let key = Identity(privateKey: .init(), nonce: 0)
        let signed = try AuthorKey.signed(MapWad(files: try template()), by: key)
        let report = MapValidation.check(wad: signed)
        let signer = report.signedBy
        #expect(signer == key.publicKey)
        let errors = report.issues.filter(\.isError)
        #expect(errors.isEmpty)

        let p = MapProject(source: .folder(tempFolder()), files: signed.files)
        p.autosaves = false
        #expect(p.isSigned)
        p.set("theme.json", Data(#"{"time":"night"}"#.utf8), action: "Night")
        #expect(!p.isSigned, "the signature was over the old ID")
        p.undo.undo()
        #expect(p.isSigned, "undo puts the signature back with the file")
        #expect(MapValidation.check(wad: p.wad).signedBy == key.publicKey)

        // Signing writes map.json and signatures.json in one step: both stay.
        p.set("theme.json", Data(#"{"time":"day"}"#.utf8), action: "Day")
        let again = try AuthorKey.signed(p.wad, by: key)
        p.set(again.files.mapValues { Optional($0) }, action: "Sign")
        #expect(p.isSigned)
        #expect(MapValidation.check(wad: p.wad).signedBy == key.publicKey)
    }

    @Test func autosaveWritesAMomentAfterAChange() async throws {
        let folder = tempFolder()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let files = try template()
        try MapProject.write(files, to: folder)
        let p = MapProject(source: .folder(folder), files: files)
        p.autosaveDelay = .milliseconds(30)
        #expect(p.saveState == .saved)
        p.set("theme.json", Data(#"{"time":"night"}"#.utf8), action: "Night")
        #expect(p.saveState == .edited)
        #expect(p.dirty)
        for _ in 0..<100 where p.dirty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!p.dirty)
        #expect(p.saveState == .saved)
        #expect(try Data(contentsOf: folder.appendingPathComponent("theme.json")) == Data(#"{"time":"night"}"#.utf8))
        // A removed file goes from the folder too, and a folder left empty with it.
        p.set("textures/a.png", Data([1, 2, 3]), action: "Add")
        try p.save()
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("textures/a.png").path))
        p.set("textures/a.png", nil, action: "Remove")
        try p.save()
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("textures").path))
    }

    @Test func revertToOpenedPutsItBackAndCanBeUndone() throws {
        let files = try template()
        let p = MapProject(source: .folder(tempFolder()), files: files)
        p.autosaves = false
        // Each its own step, as each click is in the app (a test has no run loop to close the groups).
        p.undo.groupsByEvent = false
        func step(_ body: () -> Void) { p.undo.beginUndoGrouping(); body(); p.undo.endUndoGrouping() }
        step { p.set("theme.json", Data("{}".utf8), action: "Clear") }
        step { p.set("props.json", Data(#"{"props":[]}"#.utf8), action: "Props") }
        #expect(p.changedSinceOpened)
        step { p.revertToOpened() }
        #expect(p.files == files)
        #expect(!p.changedSinceOpened)
        p.undo.undo()
        #expect(p.data("props.json") != nil)
        #expect(p.data("theme.json") == Data("{}".utf8))
    }

    @Test func reloadFromDiskTakesInWhatChangedThere() async throws {
        let folder = tempFolder()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let files = try template()
        try MapProject.write(files, to: folder)
        let p = MapProject(source: .folder(folder), files: files)
        p.autosaves = false
        try Data(#"{"time":"sunset"}"#.utf8).write(to: folder.appendingPathComponent("theme.json"))
        let changed = try await p.reloadFromDisk()
        #expect(changed == ["theme.json"])
        #expect(p.data("theme.json") == Data(#"{"time":"sunset"}"#.utf8))
        #expect(!p.dirty)
    }

    // MARK: The library

    private func library() -> (Library, URL, UserDefaults) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-library-\(UUID().uuidString)")
        let suite = "bikar-maps-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (Library(root: root, defaults: defaults), root, defaults)
    }

    @Test func renameChangesTheNameAndTheFolder() throws {
        let (lib, root, _) = library()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = lib.newFolder(for: "Ember Loop")
        try MapProject.write(try template("ember-loop"), to: folder)
        lib.reload()
        let e = try #require(lib.entry(forFolder: folder))
        #expect(e.name == "Ember Loop")
        let renamed = try lib.rename(e, to: "Cinder Climb")
        #expect(renamed.name == "Cinder Climb")
        #expect(URL(fileURLWithPath: renamed.location).lastPathComponent == "cinder-climb")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(lib.mine.map(\.name) == ["Cinder Climb"])
        // The open project follows its folder.
        let p = try lib.project(for: renamed)
        #expect(p.folder?.lastPathComponent == "cinder-climb")
        #expect(throws: (any Error).self) { try lib.rename(renamed, to: "x") }
    }

    @Test func duplicateMakesAMapOfItsOwn() throws {
        let (lib, root, _) = library()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = lib.newFolder(for: "Ember Loop")
        try MapProject.write(try template("ember-loop"), to: folder)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("tools"), withIntermediateDirectories: true)
        try Data("print(1)".utf8).write(to: folder.appendingPathComponent("tools/make.py"))
        lib.reload()
        let copy = try lib.duplicate(try #require(lib.entry(forFolder: folder)))
        #expect(copy.name == "Ember Loop copy")
        let p = try lib.project(for: copy)
        guard case .object(let o)? = p.json("map.json") else { Issue.record("map.json"); return }
        #expect(o["id"] == .string("ember-loop-copy"))
        #expect(o["name"] == .string("Ember Loop copy"))
        #expect(FileManager.default.fileExists(atPath: URL(fileURLWithPath: copy.location).appendingPathComponent("tools/make.py").path))
        #expect(lib.mine.count == 2)
        // Undo takes the copy away again.
        lib.undo.undo()
        #expect(lib.mine.count == 1)
    }

    @Test func moveToTrashCanBeUndone() throws {
        let (lib, root, _) = library()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = lib.newFolder(for: "Ash Run")
        try MapProject.write(try template("ash-run"), to: folder)
        lib.reload()
        let e = try #require(lib.entry(forFolder: folder))
        try lib.moveToTrash(e)
        #expect(lib.mine.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(lib.undo.canUndo)
        lib.undo.undo()
        #expect(lib.mine.map(\.name) == ["Ash Run"])
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("map.json").path))
        // And Redo moves it again.
        lib.undo.redo()
        #expect(lib.mine.isEmpty)
    }

    @Test func openedFilesAreRememberedAndRecentMapsListed() throws {
        let (lib, root, defaults) = library()
        defer { try? FileManager.default.removeItem(at: root) }
        let wadURL = root.appendingPathComponent("rider-map.bikarwad")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try MapTemplate.make(id: "rider-map").write(to: wadURL)
        let e = lib.open(file: wadURL)
        #expect(e.kind == .opened)
        #expect(e.name == "Rider Map")
        #expect(!e.isEditable)
        lib.noteOpened(e)
        #expect(lib.recent.first == e)
        // A new run finds it again.
        let again = Library(root: root, defaults: defaults)
        #expect(again.opened.map(\.location) == [wadURL.path])
        #expect(again.recent.first?.id == e.id)
        try again.removeFromList(again.opened[0])
        #expect(again.opened.isEmpty)
        #expect(Library(root: root, defaults: defaults).opened.isEmpty)
    }

    @Test func makeEditableCopiesAReadOnlyMapIntoTheLibrary() throws {
        let (lib, root, _) = library()
        defer { try? FileManager.default.removeItem(at: root) }
        let wadURL = root.appendingPathComponent("rider-map.bikarwad")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try MapTemplate.make(id: "rider-map").write(to: wadURL)
        let e = lib.open(file: wadURL)
        let p = try lib.project(for: e)
        #expect(p.isReadOnly)
        let id = p.mapID
        let made = try lib.makeEditable(p, from: e)
        #expect(made.kind == .mine)
        #expect(!p.isReadOnly)
        #expect(p.mapID == id, "the same map until it's changed")
        #expect(try lib.project(for: made) === p)
    }

    @Test func slugsAreMapIDs() {
        #expect(Library.slug("Ember Loop") == "ember-loop")
        #expect(Library.slug("Col du Géant!") == "col-du-geant")
        #expect(Library.slug("A") == "map-a")
        #expect(Library.slug("") == "map")
        #expect(Library.slug(String(repeating: "long ", count: 20)).count <= 40)
        for s in ["Ember Loop", "Col du Géant!", "A", "", String(repeating: "long ", count: 20)] {
            #expect(MapText.isIdentifier(Library.slug(s)))
        }
        #expect(Library.copyName(String(repeating: "x", count: 40)).count == 40)
    }

    // MARK: Looks and new maps

    @Test func everyLookChecksOutAndReplacesTheLastOne() throws {
        let base = try template()
        for look in LookPreset.all {
            var files = base
            files["theme.json"] = look.applied(to: nil).prettyData
            let report = MapValidation.check(wad: MapWad(files: files))
            let themeIssues = report.issues.filter { $0.path.hasPrefix("theme") }.map(\.description)
            #expect(themeIssues == [], "\(look.name)")
            let errors = report.issues.filter(\.isError).map(\.description)
            #expect(errors == [], "\(look.name)")
            #expect(LookPreset.matching(look.applied(to: nil)) == look)
            #expect(look.swatch.count == 3)
        }
        // From Hell to a sunny day: nothing of the lava or the red sky is left, but the zones and textures are kept.
        let hell = try #require(LookPreset.named("hell")).applied(to: .object([
            "zones": .array([]), "ground": .object(["texture": .string("g.png"), "tile": .number(8)]),
        ]))
        let day = try #require(LookPreset.named("sunny-day")).applied(to: hell)
        guard case .object(let o) = day else { Issue.record("not an object"); return }
        #expect(o["water"] == nil && o["fog"] == nil && o["sky"] == nil && o["sun"] == nil)
        #expect(o["zones"] == .array([]))
        #expect(o["ground"] == .object(["texture": .string("g.png"), "tile": .number(8)]))
        #expect(o["time"] == .string("day"))
    }

    @Test func blankMapsCheckOutInEveryCountryAndLook() throws {
        for country in BlankMap.Country.all {
            for look in [LookPreset.all[0], LookPreset.all.last!] {
                let wad = try BlankMap.make(name: "Ember Loop", id: "ember-loop", author: "Ash", country: country, look: look)
                let report = MapValidation.check(wad: wad)
                #expect(report.ok, "\(country.name), \(look.name): \(report.issues.filter(\.isError))")
                let file = try #require(report.file)
                #expect(file.name == "Ember Loop")
                #expect(file.author.name == "Ash")
                #expect(file.world.regions.first?.biome == country.biome)
                #expect(file.world.regions.first?.flavour == country.flavour)
                #expect(file.routes.first?.name == "Ember Loop")
            }
        }
    }

    @Test func theKeyIsKeptAndReplacedAndForgotten() throws {
        let account = "test-\(UUID().uuidString)"
        defer { try? SecretStore.set(nil, account) }
        #expect(SecretStore.get(account) == nil)
        #expect(SecretStore.place(of: account) == .nowhere)
        let hex = Curve25519.Signing.PrivateKey().rawRepresentation.hex
        try SecretStore.set(hex, account)
        #expect(SecretStore.get(account) == hex)
        switch SecretStore.place(of: account) {
        case .keychain: break
        case .privateFile(let url):
            // Only you can read it.
            let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
            #expect(perms == 0o600)
        case .nowhere: Issue.record("the key wasn't kept")
        }
        let other = Curve25519.Signing.PrivateKey().rawRepresentation.hex
        try SecretStore.set(other, account)
        #expect(SecretStore.get(account) == other, "replaced, not added twice")
        try SecretStore.set(nil, account)
        #expect(SecretStore.get(account) == nil)
        #expect(SecretStore.place(of: account) == .nowhere)
    }

    @Test func authorNamesAreCheckedAsTheMapCheckDoes() {
        #expect(StudioSettings.authorNameProblem("Ash") == nil)
        #expect(StudioSettings.authorNameProblem("") == nil)
        #expect(StudioSettings.authorNameProblem("A") != nil)
        #expect(StudioSettings.authorNameProblem(String(repeating: "x", count: 30)) != nil)
        #expect(StudioSettings.authorNameProblem("www.example.com") != nil)
    }

    // MARK: Undo across the map and the library

    @Test func undoGoesToWhicheverChangedLast() throws {
        let (lib, root, _) = library()
        defer { try? FileManager.default.removeItem(at: root) }
        let studio = Studio(library: lib)
        let a = lib.newFolder(for: "Map A")
        try MapProject.write(try template("map-a"), to: a)
        lib.reload()
        let p = try lib.project(for: try #require(lib.entry(forFolder: a)))
        p.autosaves = false
        studio.project = p
        p.undo.groupsByEvent = false
        lib.undo.groupsByEvent = false
        p.undo.beginUndoGrouping()
        p.set("theme.json", Data("{}".utf8), action: "Clear Theme")
        p.undo.endUndoGrouping()
        #expect(studio.undoTitle == "Undo Clear Theme")
        let b = lib.newFolder(for: "Map B")
        try MapProject.write(try template("map-b"), to: b)
        lib.reload()
        let entryB = try #require(lib.entry(forFolder: b))
        lib.undo.beginUndoGrouping()
        studio.moveToTrash(entryB)
        lib.undo.endUndoGrouping()
        #expect(studio.undoTitle == "Undo Move to Trash")
        studio.performUndo()
        #expect(lib.entry(forFolder: b) != nil)
        #expect(studio.undoTitle == "Undo Clear Theme")
    }
}
