import CryptoKit
import Foundation
import Security
import Testing
import simd
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Nothing a maker has made is lost: files that don't read, files changed by something else, folders that go, a key that
/// can't be read, and numbers no map should have. Everything here is in folders of its own.
@MainActor
struct SafetyTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-safety-\(UUID().uuidString)")

    private func data(_ s: String) -> Data { Data(s.utf8) }
    private func onDisk(_ folder: URL, _ path: String) -> Data? { try? Data(contentsOf: folder.appendingPathComponent(path)) }
    private func write(_ s: String, _ folder: URL, _ path: String) throws { try data(s).write(to: folder.appendingPathComponent(path)) }
    private func kept(_ folder: URL) -> [Data] {
        let dir = folder.appendingPathComponent(MapProject.keptFolder)
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap { try? Data(contentsOf: $0) }
    }

    /// A map in a folder, open, saving only when told.
    private func project(_ extra: [String: String] = [:]) throws -> (MapProject, URL) {
        let folder = root.appendingPathComponent("map")
        var files = try MapTemplate.make(id: "test-loop").files
        for (p, s) in extra { files[p] = data(s) }
        try MapProject.write(files, to: folder)
        let p = MapProject(source: .folder(folder), files: files)
        p.autosaves = false
        return (p, folder)
    }

    private func library() -> Library {
        Library(root: root, defaults: UserDefaults(suiteName: "bikar-maps-tests-\(UUID().uuidString)")!)
    }

    // MARK: Files that don't read

    @Test func noEditorWritesOverAFileThatDoesntRead() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        // A stray comma; a key twice; a list where an object goes.
        for broken in [#"{"props":[{"model":"gate","at":[0,0]}],}"#, #"{"props":[],"props":[]}"#, "[1, 2]"] {
            let (p, folder) = try project(["props.json": broken, "theme.json": broken, "materials.json": broken])
            let s = PlanState(project: p)
            s.addPlacement(ref: "gate", scene: false, how: .at, at: SIMD2(1, 2))
            s.addZone(route: 0, at: 0.5)
            #expect(p.refusal?.contains("theme.json") == true)
            #expect(!p.setJSON("materials.json", .object([:]), action: "Copy"))
            // One file that doesn't read stops the whole step.
            #expect(!p.set(["props.json": data("{}"), "models/a.obj": data("v 0 0 0")], action: "Import"))
            #expect(p.data("models/a.obj") == nil)
            for path in ["props.json", "theme.json", "materials.json"] { #expect(p.data(path) == data(broken)) }
            #expect(!p.dirty && !p.undo.canUndo)
            try p.save()
            #expect(onDisk(folder, "props.json") == data(broken))
        }
    }

    @Test func aBrokenMapJSONKeepsItsRoutes() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let broken = #"{"routes":[{"id":"a"}],,}"#
        let (p, _) = try project(["map.json": broken])
        let s = PlanState(project: p)
        s.addRegion(at: .zero)
        s.addRoute(at: .zero)
        #expect(p.data("map.json") == data(broken))
        #expect(s.selection == nil && s.active == 0)
    }

    @Test func aFileThatDoesntReadCanStillBePutBackByUndoAndReload() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project(["theme.json": #"{"time":"day"}"#])
        try write("{ broken", folder, "theme.json")
        #expect(try await p.reloadFromDisk() == ["theme.json"])
        #expect(p.data("theme.json") == data("{ broken"))
        p.undo.undo()
        #expect(p.data("theme.json") == data(#"{"time":"day"}"#))
    }

    @Test func yourModelsMaterialsMustReadBeforeAnythingsAdded() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(YourModelsShelf.materialsRead(in: root))
        try write(#"{"materials":{}}"#, root, "materials.json")
        #expect(YourModelsShelf.materialsRead(in: root))
        try write(#"{"materials":{},}"#, root, "materials.json")
        #expect(!YourModelsShelf.materialsRead(in: root))
    }

    // MARK: Plan while a big map's being read

    @Test func anEditMadeWhileABigMapIsReadKeepsWhatCameBefore() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let many = (0..<9000).map { #"{"at":[\#($0),0],"model":"base:pine","yaw":10.5}"# }.joined(separator: ",")
        let (p, _) = try project(["props.json": #"{"props":[\#(many)]}"#])
        #expect(try #require(p.data("props.json")).count > 300_000)
        let s = PlanState(project: p)
        #expect(s.loading)
        // At once, before it's read.
        s.addPlacement(ref: "first", scene: false, how: .at, at: SIMD2(1, 1))
        // Another mode's change, then Plan's on top before it's taken in.
        p.setJSON("props.json", StreetEdits.added(p.json("props.json"), model: "second", at: SIMD2(2, 2)).0, action: "Add")
        s.reload()
        s.addPlacement(ref: "third", scene: false, how: .at, at: SIMD2(3, 3))
        func names() -> [String] { StreetEdits.placements(p.json("props.json")).suffix(3).compactMap { $0[plan: "model"]?.planString } }
        #expect(names() == ["first", "second", "third"])
        #expect(StreetEdits.placements(p.json("props.json")).count == 9003)
        // And the reading that was under way doesn't come in late over it.
        try await Task.sleep(for: .milliseconds(400))
        #expect(s.doc.placements.count == 9003)
        s.addPlacement(ref: "fourth", scene: false, how: .at, at: SIMD2(4, 4))
        #expect(names() == ["second", "third", "fourth"])
    }

    // MARK: Files something else changed

    @Test func aFileChangedInBothPlacesIsNeverWrittenOver() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project(["theme.json": #"{"time":"day"}"#])
        try write(#"{"time":"sunset"}"#, folder, "theme.json")
        p.set(["theme.json": data(#"{"time":"night"}"#), "props.json": data(#"{"props":[]}"#)], action: "Night")
        #expect(throws: (any Error).self) { try p.save() }
        #expect(p.trouble == .conflict(["theme.json"]) && p.asksAboutTrouble && p.dirty)
        #expect(onDisk(folder, "theme.json") == data(#"{"time":"sunset"}"#))
        #expect(onDisk(folder, "props.json") == data(#"{"props":[]}"#), "the rest is saved")
        // Mine: the folder's version is kept beside it.
        try p.keepMine()
        #expect(onDisk(folder, "theme.json") == data(#"{"time":"night"}"#))
        #expect(kept(folder) == [data(#"{"time":"sunset"}"#)])
        #expect(p.trouble == nil && !p.dirty && p.saveState == .saved)
        // It's still a map: what's kept is no part of it.
        #expect(try MapWad.read(folder: folder).files == p.files)
    }

    @Test func takingTheFoldersVersionKeepsMineAndCanBeUndone() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project(["theme.json": #"{"time":"day"}"#])
        try write(#"{"time":"sunset"}"#, folder, "theme.json")
        p.set("theme.json", data(#"{"time":"night"}"#), action: "Night")
        try? p.save()
        try p.takeDisk()
        #expect(p.data("theme.json") == data(#"{"time":"sunset"}"#))
        #expect(kept(folder) == [data(#"{"time":"night"}"#)])
        #expect(p.trouble == nil && !p.dirty)
        p.undo.undo()
        #expect(p.data("theme.json") != data(#"{"time":"sunset"}"#))
        try p.save()
        #expect(onDisk(folder, "theme.json") == p.data("theme.json"), "undoing it is the maker's choice, so it saves")
    }

    @Test func quittingWithTwoVersionsKeepsBoth() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project(["theme.json": #"{"time":"day"}"#])
        try write(#"{"time":"sunset"}"#, folder, "theme.json")
        p.set("theme.json", data(#"{"time":"night"}"#), action: "Night")
        // Autosave has tried, and the window hasn't heard yet.
        p.saveInBackground()
        p.saveOrPutAside()
        p.saveOrPutAside()
        #expect(onDisk(folder, "theme.json") == data(#"{"time":"sunset"}"#))
        #expect(kept(folder) == [data(#"{"time":"night"}"#)], "once")
    }

    @Test func reloadTakesInTheFoldersChangesWithoutSavingOverThem() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project(["theme.json": #"{"time":"day"}"#, "props.json": #"{"props":[]}"#])
        try write(#"{"time":"sunset"}"#, folder, "theme.json")
        try write(#"{"props":[{"model":"base:pine","at":[1,1]}]}"#, folder, "props.json")
        // The app has changed one of the two, and not saved.
        p.set("theme.json", data(#"{"time":"night"}"#), action: "Night")
        #expect(try await p.reloadFromDisk() == ["props.json"])
        #expect(StreetEdits.placements(p.json("props.json")).count == 1)
        #expect(p.data("theme.json") == data(#"{"time":"night"}"#))
        #expect(p.trouble == .conflict(["theme.json"]))
        #expect(onDisk(folder, "theme.json") == data(#"{"time":"sunset"}"#))
    }

    @Test func theAppsOwnSavesArentTakenForChanges() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project()
        for time in ["day", "night", "sunset"] {
            p.set("theme.json", data(#"{"time":"\#(time)"}"#), action: "Time")
            p.saveInBackground()
        }
        #expect(try await p.reloadFromDisk().isEmpty)
        #expect(onDisk(folder, "theme.json") == data(#"{"time":"sunset"}"#))
        p.set("theme.json", nil, action: "Remove")
        try p.save()
        #expect(p.trouble == nil && onDisk(folder, "theme.json") == nil)
    }

    // MARK: Checks

    @Test func aCheckStopsWhenNobodysWaiting() async throws {
        let wad = try MapTemplate.make(id: "test-loop")
        #expect(await MapValidation.checkInBackground(wad).ok)
        let waiting = Task { () -> MapReport in
            withUnsafeCurrentTask { $0?.cancel() }
            return await MapValidation.checkInBackground(wad)
        }
        let report = await waiting.value
        #expect(report.stopped && !report.ok)
    }

    @Test func theLastOfManyQuickChangesIsTheOneChecked() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, _) = try project()
        for i in 0..<20 {
            p.set("theme.json", data(#"{"fog":{"far":\#(300 + i)}}"#), action: "Fog")
            p.recheck(now: true)
        }
        for _ in 0..<500 where p.checking { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!p.checking && p.report?.stopped == false)
        #expect(p.checkedID == p.wad.contentID)
    }

    // MARK: Folders that go

    @Test func aFolderThatsGoneIsntMadeAgainWithOnlyWhatChanged() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (p, folder) = try project()
        try FileManager.default.removeItem(at: folder)
        p.set("theme.json", data(#"{"time":"night"}"#), action: "Night")
        #expect(throws: (any Error).self) { try p.save() }
        #expect(p.trouble == .folderGone)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try p.saveWhole()
        #expect(try MapWad.read(folder: folder).files == p.files)
        #expect(p.trouble == nil && !p.dirty)
    }

    @Test func undoingADuplicateClosesTheCopy() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let lib = library(), studio = Studio(library: lib)
        try MapProject.write(try MapTemplate.make(id: "ember-loop").files, to: root.appendingPathComponent("ember-loop"))
        lib.reload()
        studio.duplicate(try #require(lib.mine.first))
        await studio.waitUntilOpen()
        let copy = try #require(studio.project)
        studio.performUndo()
        #expect(studio.project == nil && studio.selection == nil)
        #expect(lib.mine.count == 1)
        #expect(!FileManager.default.fileExists(atPath: try #require(copy.folder).path))
    }

    @Test func undoingADuplicateKeepsACopyThatsBeenWorkedOn() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let lib = library(), studio = Studio(library: lib)
        try MapProject.write(try MapTemplate.make(id: "ember-loop").files, to: root.appendingPathComponent("ember-loop"))
        lib.reload()
        studio.duplicate(try #require(lib.mine.first))
        await studio.waitUntilOpen()
        let copy = try #require(studio.project)
        copy.autosaves = false
        copy.set("theme.json", data(#"{"time":"night"}"#), action: "Night")
        lib.undo.undo()
        #expect(studio.project === copy)
        #expect(lib.mine.count == 2)
        #expect(onDisk(try #require(copy.folder), "theme.json") == data(#"{"time":"night"}"#))
        #expect(studio.notice?.text.contains("kept") == true)
    }

    // MARK: Making maps

    @Test func aMapMadeNeverTakesAnothersPlace() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let lib = library(), wizard = GPXWizardModel()
        wizard.load(MapMakerTests.fixtures.appendingPathComponent("fens-loop.gpx"))
        for _ in 0..<500 where wizard.phase != .options { try await Task.sleep(for: .milliseconds(20)) }
        #expect(wizard.phase == .options)
        wizard.name = "Fens Loop"
        wizard.wayBack = .asRecorded
        wizard.heights = .gpx
        wizard.layers = []
        wizard.nameRoads = false
        var made: URL?
        wizard.make(library: lib, author: "Test Rider") { folder, _ in made = folder }
        // Something else makes a map of that name meanwhile.
        let other = root.appendingPathComponent("fens-loop")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try write("mine", other, "map.json")
        for _ in 0..<3000 where wizard.phase == .making && made == nil { try await Task.sleep(for: .milliseconds(20)) }
        if case .done(let url, _) = wizard.phase { made = url }
        let folder = try #require(made, "\(wizard.phase)")
        #expect(folder.lastPathComponent == "fens-loop-2")
        #expect(onDisk(other, "map.json") == data("mine"))
        let map = try JSONValue.parse(try #require(onDisk(folder, "map.json")))
        #expect(map[plan: "id"] == .string("fens-loop-2"))

        // Stopped: what's in the library stays.
        wizard.make(library: lib, author: "Test Rider") { _, _ in }
        wizard.cancel()
        for _ in 0..<3000 where wizard.phase == .making { try await Task.sleep(for: .milliseconds(20)) }
        #expect(onDisk(other, "map.json") == data("mine"))
        #expect(onDisk(folder, "map.json") != nil)
    }

    @Test func aDamagedOrLongerFileIsSaid() throws {
        let points = (0..<6).map { #"<trkpt lat="51.2\#($0)" lon="-0.3"><ele>10</ele></trkpt>"# }.joined()
        let cut = try GPXTrack(data: data("<gpx><trk><name>Ride</name><trkseg>\(points)<trkpt lat="))
        #expect(cut.points.count == 6 && cut.notes.count == 1)
        #expect(cut.notes[0].contains("damaged"))
        let two = try GPXTrack(data: data("<gpx><trk><name>Empty</name></trk><trk><name>Day 1</name><trkseg>\(points)</trkseg></trk><trk><name>Day 2</name><trkseg>\(points)</trkseg></trk></gpx>"))
        #expect(two.name == "Day 1" && two.points.count == 6)
        #expect(two.notes == ["The file has 2 tracks: only the first is used."])
        #expect(try GPXTrack(data: data("<gpx><trk><trkseg>\(points)</trkseg></trk></gpx>")).notes.isEmpty)
    }

    // MARK: Your key

    /// A Keychain that answers every reading with `status`, and counts what's written to it.
    private func keychain(_ status: OSStatus, _ writes: Counter) -> KeychainStore.Calls {
        var c = KeychainStore.Calls()
        c.copy = { _, _ in status }
        c.add = { _ in writes.up(); return errSecSuccess }
        c.update = { _, _ in writes.up(); return errSecSuccess }
        c.delete = { _ in errSecSuccess }
        return c
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func up() { lock.withLock { n += 1 } }
        var count: Int { lock.withLock { n } }
    }

    @Test func aKeyThatCantBeReadIsntReplaced() throws {
        let account = "test-\(UUID().uuidString)"
        for status in [errSecAuthFailed, errSecInteractionNotAllowed, errSecUserCanceled] {
            let writes = Counter()
            KeychainStore.$calls.withValue(keychain(status, writes)) {
                #expect(AuthorKey.state(account).problem != nil)
                #expect(throws: (any Error).self) { try AuthorKey.make(account) }
            }
            #expect(writes.count == 0)
        }
        // Only when there's surely none is one made.
        let writes = Counter()
        try KeychainStore.$calls.withValue(keychain(errSecItemNotFound, writes)) {
            #expect(AuthorKey.state(account).problem == nil && AuthorKey.state(account).identity == nil)
            _ = try AuthorKey.make(account)
        }
        #expect(writes.count == 1)
    }

    // MARK: Numbers no map should have

    @Test func numbersTooBigForAnIntDontStopTheApp() throws {
        #expect(Int(clamped: 1e300) > 0 && Int(clamped: -Double.infinity) < 0 && Int(clamped: Double.nan) == 0 && Int(clamped: 41.0) == 41)
        let scatter = try JSONValue.parse(data(#"{"model":"rock","scatter":{"centre":[0,0],"radius":10,"count":1e300}}"#))
        #expect(PlanDoc.placement(scatter).title == "rock")
        let map = try JSONValue.parse(data(#"{"version":1e300}"#))
        #expect(!MapDetails.read(.version, map).isEmpty)
        #expect(MapDetails.next(String(Int.max)) > 0)
        #expect(MapDetails.next("3") == 4)
        let legs = [PlanLeg(length: 1e300, grade: 1e300)]
        #expect(Int(clamped: LegsMath.ascent(legs)) > 0)
        #expect(PlanInspector.km(-1e300).hasSuffix(" m"))
        let square = [SIMD2(0.0, 0), SIMD2(1000, 0), SIMD2(1000, 1000), SIMD2(0, 1000)]
        #expect(RouteCurve(points: square, startAt: 1e300).pts.count == RouteCurve(points: square, startAt: 0).pts.count)
        #expect(RouteCurve(points: square, startAt: 1).rotation == 0)
    }

    @Test func aRoadOfAnyLengthIsMarkedInAFewSteps() {
        #expect(RouteCurve.steps(1000, every: 100, from: 50) == stride(from: 50.0, through: 950, by: 100).map { $0 })
        #expect(RouteCurve.steps(1000, every: 250) == [0, 250, 500, 750, 1000])
        #expect(RouteCurve.steps(1e12, every: 1).count <= 2001)
        #expect(RouteCurve.steps(.infinity, every: 1).isEmpty && RouteCurve.steps(.nan, every: 1).isEmpty)
        #expect(ProfileEditor.marks(from: -3, to: 23, step: 5) == [0, 5, 10, 15, 20])
        // Steps too small to move numbers this big.
        #expect(ProfileEditor.marks(from: 1e17, to: 1e17, step: 5).isEmpty)
        #expect(ProfileEditor.marks(from: 0, to: .infinity, step: 5).isEmpty)
    }
}

/// Overpass, stood in for: each server answers with nothing, or with a road.
@Suite(.serialized)
struct OverpassAgreementTests {
    private final class Stub: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var asked: [String] = []
        nonisolated(unsafe) static var requests: [URLRequest] = []
        nonisolated(unsafe) static var bodies: [String] = []
        static let lock = NSLock()
        override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasSuffix(".overpass.test") == true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let host = request.url!.host!
            var sent = Data()
            if let s = request.httpBodyStream {
                s.open()
                var some = [UInt8](repeating: 0, count: 4096)
                while case let n = s.read(&some, maxLength: some.count), n > 0 { sent.append(contentsOf: some[..<n]) }
                s.close()
            }
            Self.lock.withLock { Self.asked.append(host); Self.requests.append(request); Self.bodies.append(String(decoding: sent, as: UTF8.self)) }
            if host.hasPrefix("busy") {
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": host.hasPrefix("busy-hour") ? "3600" : "1"])!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            let body = host.hasPrefix("road") ? #"{"osm3s":{"timestamp_osm_base":"2026-01-02T03:04:05Z"},"elements":[{"type":"way","id":1}]}"# : #"{"elements":[]}"#
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private func ask(_ servers: [String], cache: URL? = nil, gap: Double = 0, tries: Int = 4, age: OSMAge? = nil) async throws -> (OSMData, [String]) {
        URLProtocol.registerClass(Stub.self)
        defer { URLProtocol.unregisterClass(Stub.self) }
        Stub.lock.withLock { Stub.asked = []; Stub.requests = []; Stub.bodies = [] }
        var c = OverpassClient(cache: cache, age: age)
        c.pace = OverpassPace(gap: gap)
        c.endpoints = servers.map { "https://\($0).overpass.test/api" }
        c.firstWait = 0.01
        c.tries = tries
        let d = try await c.fetch("way;", mustHave: "\"way\"")
        return (d, Stub.lock.withLock { Stub.asked })
    }

    @Test func nothingIsTakenOnceASecondServerSaysSo() async throws {
        let (d, asked) = try await ask(["none-a", "none-b", "none-c"])
        #expect(d.ways.isEmpty)
        #expect(asked == ["none-a.overpass.test", "none-b.overpass.test"])
    }

    @Test func oneServersNothingIsStillAskedAbout() async throws {
        let (d, _) = try await ask(["none-a", "road-b"])
        #expect(d.ways.count == 1)
        // The same server again isn't a second opinion.
        await #expect(throws: OverpassClient.Failure.self) { _ = try await ask(["none-a"]) }
    }

    @Test func aServerIsAskedOnceInAWhile() async throws {
        let pace = OverpassPace(gap: 0.2), a = URL(string: "https://a.overpass.test")!, b = URL(string: "https://b.overpass.test")!
        let start = Date()
        try await withThrowingTaskGroup(of: Void.self) { g in
            for _ in 0..<4 { g.addTask { _ = try await pace.turn([a]) } }
            try await g.waitForAll()
        }
        #expect(Date().timeIntervalSince(start) >= 0.58)
        // Another server has a turn of its own.
        let other = Date()
        #expect(try await pace.turn([b]) == b)
        #expect(Date().timeIntervalSince(other) < 0.15)
    }

    @Test func aServerThatSaysWhenIsLeftAloneTillThen() async throws {
        // Another's asked meanwhile, never the busy one again.
        let (d, asked) = try await ask(["busy-hour", "road-b"])
        #expect(d.ways.count == 1 && asked == ["busy-hour.overpass.test", "road-b.overpass.test"])
        // On its own, it's asked again when it said.
        let start = Date()
        await #expect(throws: OverpassClient.Failure.self) { _ = try await ask(["busy"], tries: 2) }
        #expect(Date().timeIntervalSince(start) >= 0.95)
        // And the wait for it can be stopped.
        let waiting = Task { try await ask(["busy-hour"], tries: 2) }
        try await Task.sleep(for: .milliseconds(300))
        let stopped = Date()
        waiting.cancel()
        await #expect(throws: CancellationError.self) { _ = try await waiting.value }
        #expect(Date().timeIntervalSince(stopped) < 5)
    }

    @Test func retryAfterReadsSecondsAndDatesAndIsCapped() {
        let now = Date(timeIntervalSince1970: 1_445_412_480)  // Wed, 21 Oct 2015 07:28:00 GMT
        #expect(OverpassPace.retryAfter("30", now: now) == 30)
        #expect(OverpassPace.retryAfter("3600", now: now) == OverpassPace.longest)
        #expect(OverpassPace.retryAfter(String(repeating: "9", count: 400), now: now) == OverpassPace.longest)
        #expect(OverpassPace.retryAfter("Wed, 21 Oct 2015 07:28:45 GMT", now: now) == 45)
        #expect(OverpassPace.retryAfter("Wed, 21 Oct 2015 07:00:00 GMT", now: now) == 0)
        for bad in [nil, "", "soon", "-5", "nan"] { #expect(OverpassPace.retryAfter(bad, now: now) == nil) }
    }

    @Test func keptAnswersAreUsedForAMonthAndTheirAgeIsSaid() async throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-osm-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cache) }
        #expect(try await ask(["road-a"], cache: cache).1.count == 1)
        let age = OSMAge()
        #expect(try await ask(["road-a"], cache: cache, age: age).1.isEmpty)
        #expect(age.oldest == ISO8601DateFormatter().date(from: "2026-01-02T03:04:05Z"), "the data's own date, not the file's")
        let file = try #require(OverpassClient(cache: cache).cacheFile("way;"))
        for (days, asks) in [(29.0, 0), (31, 1)] {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-days * 86_400)], ofItemAtPath: file.path)
            #expect(try await ask(["road-a"], cache: cache).1.count == asks)
        }
        // Asked again, it's new.
        #expect(try await ask(["road-a"], cache: cache).1.isEmpty)
        let now = Date()
        #expect(OSMAge.words(now, now: now).hasSuffix("from today."))
        #expect(OSMAge.words(now.addingTimeInterval(-1.5 * 86_400), now: now).hasSuffix("a day old."))
        #expect(OSMAge.words(now.addingTimeInterval(-12.5 * 86_400), now: now).hasSuffix("12 days old."))
    }

    @Test func aRequestSaysNothingOfTheMapOrItsMaker() async throws {
        URLProtocol.registerClass(Stub.self)
        defer { URLProtocol.unregisterClass(Stub.self) }
        Stub.lock.withLock { Stub.asked = []; Stub.requests = []; Stub.bodies = [] }
        var c = OverpassClient(cache: nil)
        c.endpoints = ["https://road-a.overpass.test/api"]
        c.pace = OverpassPace(gap: 0)
        let ql = "way(1,2,3,4);"
        _ = try await c.fetch(ql)
        let (request, body) = try Stub.lock.withLock { (try #require(Stub.requests.first), try #require(Stub.bodies.first)) }
        #expect(body == "data=" + OverpassClient.formEncode(ql))
        #expect(request.url?.query == nil && !request.httpShouldHandleCookies)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Bikar Maps")
        #expect(request.value(forHTTPHeaderField: "From") == nil && request.value(forHTTPHeaderField: "Referer") == nil)
    }

    // MARK: What's left behind

    /// Clones kept for Undo, shared files and half-made maps don't stay in the temporary folder for good.
    @Test func oldLeftoversGo() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("bikar-maps-leftovers-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let ours = ["\(Leftovers.deleted)/one", "share-0123", "New Map 1", "\(Leftovers.armour)/look-0"], others = ["something-else"]
        for n in ours + others { try fm.createDirectory(at: dir.appendingPathComponent(n), withIntermediateDirectories: true) }
        func there(_ names: [String]) -> [String] { names.filter { fm.fileExists(atPath: dir.appendingPathComponent($0).path) } }
        Leftovers.clear(dir, caches: dir)
        #expect(there(ours) == ours, "just put there: Undo may still want them")
        Leftovers.clear(dir, caches: dir, now: Date().addingTimeInterval(Leftovers.age * 2))
        #expect(there(ours).isEmpty)
        #expect(there(others) == others)
    }
}
