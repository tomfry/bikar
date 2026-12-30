import Foundation
import simd
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarUI
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The status file's newer parts (docs/status-file.md): specials, riding with others (its own minimum, a pause), the
/// maintainers' signed lists, maps and the featured workout. Above all: the app needs none of it, and nothing in it
/// can stop a solo ride.
@Suite(.serialized)
struct StatusFilePartsTests {
    private static let mac = "https://www.bikar.app/hubfs/bikar/downloads/Bikar-1.2-mac.dmg"

    private static func v(_ s: String, _ b: String? = nil) -> AppVersion { AppVersion(s, build: b)! }

    /// A status file with the versions and Mac download every test needs, and these parts.
    private static func file(_ parts: String..., latest: String = #""1.2""#, minimum: String? = nil) -> Data {
        var all = [#""format": "bikar-status""#, #""version": 1"#, #""latest": \#(latest)"#,
                   #""devices": {"mac": {"download": "\#(mac)"}, "iphone": {"download": ""}}"#]
        if let minimum { all.append(#""minimum": \#(minimum)"#) }
        return Data("{\((all + parts).joined(separator: ", "))}".utf8)
    }

    private static func json<T: Encodable>(_ v: T) -> String { String(decoding: JSONWire.encode(v), as: UTF8.self) }

    private static func hideList(by key: Identity, version: Int = 1) -> HideList {
        var list = HideList(version: version, issued: 1_800_000_000,
                            entries: [HideList.Entry(key: String(repeating: "ab", count: 32), nameHash: nil, action: .hideName, note: nil)],
                            signature: "", maintainer: key.publicKey.hex)
        list.signature = key.sign(list.signedBytes).hex
        return list
    }

    // MARK: Reading

    @Test func theNewPartsAreRead() throws {
        let key = Identity.generate(bits: 0)
        let start = NetworkStart.signed(version: 2, routers: ["router.example.org:6881"], nodes: ["node.example.org:6881"], by: key)
        let data = Self.file(
            #""specials": [{"id": "london-gp", "title": "London Grand Prix", "about": "Six laps.", "start": "2026-11-21T14:00:00Z", "ride": "points", "map": "london", "laps": 6, "link": "https://www.bikar.app/"}]"#,
            #""network": {"minimum": "1.1", "paused": true, "message": {"title": "Back soon", "body": "We're fixing something."}, "start": \#(Self.json(start))}"#,
            #""hideList": \#(Self.json(Self.hideList(by: key)))"#,
            #""maps": [{"id": "\#(String(repeating: "ab", count: 32))", "url": "https://www.bikar.app/hubfs/bikar/maps/ring.bikarmap", "indexes": {"ring": 128}}]"#,
            #""featuredWorkout": {"id": "hill-repeats", "title": "Hill repeats", "about": "Five climbs.", "url": "https://www.bikar.app/hubfs/bikar/workouts/hill-repeats.json"}"#)
        let s = try AppStatus.decode(data)
        #expect(s.problems.isEmpty, "\(s.problems)")
        #expect(s.specials.map(\.id) == ["london-gp"])
        #expect(s.specials.first?.link?.host == "www.bikar.app")
        #expect(s.network.minimum == .value(Self.v("1.1")))
        #expect(s.network.paused)
        #expect(s.network.message == AppStatus.Message(title: "Back soon", body: "We're fixing something."))
        #expect(s.network.start == start)
        #expect(s.hideList?.version == 1)
        #expect(s.maps.map(\.indexes) == [["ring": 128]])
        #expect(s.featuredWorkout?.id == "hill-repeats")
    }

    @Test func badPartsAreLeftOutAndTheRestKept() throws {
        let key = Identity.generate(bits: 0)
        var forged = NetworkStart.signed(version: 2, routers: [], nodes: ["node.example.org:6881"], by: key)
        forged.nodes = ["evil.example.org:6881"]
        let data = Self.file(
            #""welcome": {"id": "w1", "title": "Hi", "body": "Ride on"}"#,
            #""specials": "Saturday""#,
            #""network": {"minimum": "soon", "message": {"title": "No body"}, "start": \#(Self.json(forged))}"#,
            #""hideList": [1, 2, 3]"#,
            #""maps": {"id": "x"}"#,
            #""featuredWorkout": {"id": "hill-repeats", "title": "Hill repeats", "url": "http://example.com/w.json"}"#)
        let s = try AppStatus.decode(data)
        #expect(s.welcome?.id == "w1", "the rest of the file still counts")
        #expect(s.specials.isEmpty && s.hideList == nil && s.maps.isEmpty && s.featuredWorkout == nil && s.network.start == nil)
        #expect(s.network.minimum == .unreadable)
        #expect(s.network.message == nil)
        for part in ["specials", "network.minimum", "network.message", "network.start", "hideList", "maps", "featuredWorkout.url"] {
            #expect(s.problems.contains { $0.hasPrefix(part) }, "\(part): \(s.problems)")
        }
        // An unreadable network minimum keeps nobody off the network.
        #expect(s.networkGate(for: .mac, current: Self.v("1.0")).gate == nil)
    }

    @Test func withNoFileTheAppIsAsBuilt() {
        let none = AppStatus()
        #expect(none.networkGate(for: .mac, current: Self.v("0.1")).gate == nil)
        #expect(none.specials.isEmpty && none.maps.isEmpty && none.hideList == nil && none.featuredWorkout == nil && none.network.start == nil)
    }

    // MARK: Riding with others

    @Test func ridingWithOthersHasItsOwnMinimum() throws {
        let s = try AppStatus.decode(Self.file(#""network": {"minimum": "1.1"}"#, minimum: #""1.0""#))
        let below = s.networkGate(for: .mac, current: Self.v("1.0", "3"))
        #expect(below.gate == .tooOld(minimum: Self.v("1.1"), download: URL(string: Self.mac)))
        // Solo riding goes on: below the network's minimum isn't below the app's.
        #expect(s.update(for: .mac, current: Self.v("1.0", "3"), fresh: true, dismissed: nil).prompt != .none)
        if case .required = s.update(for: .mac, current: Self.v("1.0", "3"), fresh: true, dismissed: nil).prompt { Issue.record("solo was blocked") }
        #expect(s.networkGate(for: .mac, current: Self.v("1.1")).gate == nil)
        #expect(s.networkGate(for: .mac, current: Self.v("1.2")).gate == nil)
        // On an iPhone, with no download link yet, the network still closes; the card says to update from where you got it.
        #expect(s.networkGate(for: .iphone, current: Self.v("1.0")).gate == .tooOld(minimum: Self.v("1.1"), download: nil))
    }

    @Test func belowTheAppsMinimumStaysOffTheNetwork() throws {
        let s = try AppStatus.decode(Self.file(minimum: #""1.1""#))
        // Even from the saved copy, and even with no download link: nothing else needs to hold for this.
        #expect(s.networkGate(for: .mac, current: Self.v("1.0")).gate == .appTooOld(minimum: Self.v("1.1"), download: URL(string: Self.mac)))
        #expect(s.networkGate(for: .iphone, current: Self.v("1.0")).gate == .appTooOld(minimum: Self.v("1.1"), download: nil))
        #expect(s.networkGate(for: .mac, current: Self.v("1.1")).gate == nil)
        // A minimum above the latest makes no sense, and is ignored here as it is for updates.
        let nonsense = try AppStatus.decode(Self.file(latest: #""1.0""#, minimum: #""2.0""#))
        #expect(nonsense.networkGate(for: .mac, current: Self.v("1.0")).gate == nil)
        // A build that can't read its own version is never kept off.
        #expect(s.networkGate(for: .mac, current: nil).gate == nil)
    }

    @Test func aPauseClosesTheNetworkForEveryone() throws {
        let paused = try AppStatus.decode(Self.file(#""network": {"paused": true}"#))
        #expect(paused.networkGate(for: .mac, current: Self.v("9.9")).gate == .paused(nil))
        let open = try AppStatus.decode(Self.file(#""network": {"paused": false, "message": {"title": "Sunday", "body": "The GP moved to 15:00."}}"#))
        #expect(open.networkGate(for: .mac, current: Self.v("1.0")).gate == nil)
    }

    // MARK: The saved copy

    private static func defaults() -> UserDefaults {
        let name = "bikar.tests.status-parts.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @MainActor @Test func theSavedCopyCountsFromLaunchUntilTheCheck() async throws {
        let defaults = Self.defaults()
        let setup = AppStatusService.Setup(source: URL(string: "https://status.example/status.json"), current: Self.v("1.0"), device: .mac)
        let data = Self.file(#""network": {"minimum": "1.1"}"#)
        let online = AppStatusService(setup: setup, defaults: defaults) { _ in data }
        await online.check()

        // Next launch, offline: the saved copy's parts are handed over at once, before the check has even run.
        var applied: [AppStatus] = []
        let offline = AppStatusService(setup: setup, defaults: defaults) { _ in throw URLError(.notConnectedToInternet) }
        offline.onApply = { applied.append($0) }
        offline.start()
        #expect(applied.count == 1)
        #expect(applied.first?.networkGate(for: .mac, current: Self.v("1.0")).gate != nil)
    }

    @MainActor @Test func withNoSourceNothingIsHandedOver() async {
        var applied = 0
        let setup = AppStatusService.Setup(source: nil, current: Self.v("1.0"), device: .mac)
        let s = AppStatusService(setup: setup, defaults: Self.defaults()) { _ in Self.file() }
        s.onApply = { _ in applied += 1 }
        s.start()
        await s.check()
        #expect(applied == 0)
    }

    // MARK: Signed lists

    @MainActor @Test func onlyAMaintainersListsAreTaken() {
        let net = NetworkService()
        defer { UserDefaults.standard.removeObject(forKey: "bikar.mp.networkStart") }
        let maintainer = Identity.generate(bits: 0), stranger = Identity.generate(bits: 0)
        let keys = [maintainer.publicKey.hex]
        let before = net.networkStart?.version ?? 0
        let v2 = NetworkStart.signed(version: before + 2, routers: ["router.example.org:6881"], nodes: [], by: maintainer)
        #expect(!net.adoptNetworkStart(NetworkStart.signed(version: before + 5, routers: [], nodes: ["evil.example.org:1"], by: stranger), trusting: keys))
        #expect(net.adoptNetworkStart(v2, trusting: keys))
        #expect(net.networkStart == v2)
        #expect(!net.adoptNetworkStart(NetworkStart.signed(version: before + 1, routers: [], nodes: [], by: maintainer), trusting: keys), "an older list")
        #expect(net.networkStart == v2)
        // A hide list signed by a key this build doesn't list is ignored, as it is from the network.
        if !ModerationBook.maintainerKeys.contains(stranger.publicKey.hex) {
            #expect(!net.adoptHideList(Self.hideList(by: stranger, version: 1_000_000)))
        }
    }

    // MARK: The featured workout

    private static func workoutFile(_ id: String) -> Data {
        Data(#"{ "format": "bikar-workout", "version": 1, "id": "\#(id)", "name": "Hill Repeats", "steps": [ { "type": "work", "duration": "5:00", "power": 90 } ] }"#.utf8)
    }

    @MainActor @Test func theFeaturedWorkoutIsAddedOnlyIfItsThatWorkout() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("featured-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = WorkoutStore(url: dir.appendingPathComponent("workouts.json"))
        let featured = AppStatus.FeaturedWorkout(id: "status-test-hills", title: "Hill repeats", about: "", url: URL(string: "https://www.bikar.app/w.json")!)
        #expect(store.has(featured) == nil)
        await #expect(throws: (any Error).self) { try await store.add(featured) { _ in Self.workoutFile("something-else") } }
        #expect(store.has(featured) == nil)
        let w = try await store.add(featured) { _ in Self.workoutFile("status-test-hills") }
        #expect(w.id == "status-test-hills")
        #expect(store.has(featured)?.id == "status-test-hills")
        #expect(FileManager.default.fileExists(atPath: store.folder.appendingPathComponent("status-test-hills.json").path))
    }

    // MARK: Maps

    /// A 5 km ring road on a 2 km box, signed by `author`: the smallest map that checks out.
    private static func ringPackage(author: Identity) throws -> MapPackage {
        let n = 40
        let pts = (0..<n).map { i -> SIMD2<Double> in
            let a = Double(i) / Double(n) * 2 * .pi
            return SIMD2(1000 + 800 * cos(a), 1000 + 800 * sin(a))
        }
        var route = MapFile.Route(id: "ring", name: "Ring Road", blurb: "Round and round.", scenery: ["village"], suits: ["rolling"],
                                  points: pts, legs: [], streets: [], nodes: [])
        var file = MapFile(id: "ring", name: "Ring", blurb: "A test.", author: MapFile.Author(name: "Tester"),
                           world: MapFile.World(box: MapFile.Box(origin: .zero, size: 2000)), routes: [route])
        let d = RouteDesign(file: file, route: route)
        let lap = ((d.polyline().cum.last ?? 0) * 2000 / 10).rounded() * 10
        route.legs = [MapFile.Leg(length: 0.5 * lap, grade: 2, name: "Ring Hill"), MapFile.Leg(length: 0.5 * lap, grade: -2)]
        file.routes = [route]
        return try MapPackage(file: file).signed(by: author)
    }

    @MainActor @Test func mapsAreKeptForTheNextLaunch() async throws {
        let maintainer = Identity.generate(bits: 0)
        let pkg = try Self.ringPackage(author: maintainer)
        let data = pkg.encoded()
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("maps-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: folder)
            MapLibrary.removeDownloaded()
        }
        let offer = MapOffer(id: pkg.contentID, url: URL(string: "https://maps.example/ring.bikarmap")!, indexes: ["ring": 200])
        let calls = Calls()
        let keys = [maintainer.publicKey.hex]

        let first = MapDownloads(folder: folder, trusting: keys) { _ in calls.add(); return data }
        first.offer([offer])
        for _ in 0..<250 where first.installed[offer.id] == nil && first.failures[offer.id] == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(first.failures[offer.id] == nil, "\(first.failures)")
        #expect(first.installed[offer.id] == ["Ring Road"])
        #expect(MapLibrary.find(index: 200)?.name == "Ring Road")
        #expect(calls.count == 1)

        // Next launch, with no file and no network: it loads from disk.
        MapLibrary.removeDownloaded()
        let second = MapDownloads(folder: folder, trusting: keys) { _ in calls.add(); throw URLError(.notConnectedToInternet) }
        await second.loadInstalled()
        #expect(second.installed[offer.id] == ["Ring Road"])
        #expect(MapLibrary.find(index: 200)?.name == "Ring Road")
        // Offered again as it was: nothing to fetch.
        second.offer([offer])
        try await Task.sleep(for: .milliseconds(200))
        #expect(calls.count == 1)

        // A build that doesn't trust the key leaves it out.
        MapLibrary.removeDownloaded()
        let third = MapDownloads(folder: folder, trusting: []) { _ in throw URLError(.notConnectedToInternet) }
        await third.loadInstalled()
        #expect(third.installed.isEmpty)
        #expect(third.failures[offer.id] != nil)
        #expect(MapLibrary.find(index: 200) == nil)
    }

    /// A map from the status file that the maintainers' hide list names goes, wherever it's got to: never fetched, not
    /// loaded at launch, and taken off a device that has it.
    @MainActor @Test func theHideListReachesMapsFromTheStatusFile() async throws {
        let maintainer = Identity.generate(bits: 0)
        let pkg = try Self.ringPackage(author: maintainer), data = pkg.encoded(), keys = [maintainer.publicKey.hex]
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("maps-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: folder)
            MapLibrary.removeDownloaded()
        }
        let offer = MapOffer(id: pkg.contentID, url: URL(string: "https://maps.example/ring.bikarmap")!, indexes: ["ring": 200])
        let package = folder.appendingPathComponent("\(offer.id).\(MapPackage.fileExtension)")
        func offered(_ m: MapDownloads) async throws {
            m.offer([offer])
            for _ in 0..<250 where m.installed[offer.id] == nil && m.failures[offer.id] == nil { try await Task.sleep(for: .milliseconds(20)) }
        }
        let calls = Calls()
        let refusing = MapDownloads(folder: folder, trusting: keys) { _ in calls.add(); return data }
        refusing.adoptHidden([offer.id])
        try await offered(refusing)
        #expect(calls.count == 0 && refusing.installed.isEmpty, "never fetched")

        // On the device already when a newer list names it.
        let having = MapDownloads(folder: folder, trusting: keys) { _ in data }
        try await offered(having)
        #expect(MapLibrary.find(index: 200) != nil && FileManager.default.fileExists(atPath: package.path))
        let route = try #require(MapLibrary.find(index: 200)?.id)
        #expect(having.adoptHidden([offer.id]) == [route])
        #expect(having.installed.isEmpty && MapLibrary.find(index: 200) == nil)
        #expect(!FileManager.default.fileExists(atPath: package.path))

        // Kept from before, and hidden by launch.
        try await offered(MapDownloads(folder: folder, trusting: keys) { _ in data })
        MapLibrary.removeDownloaded()
        let next = MapDownloads(folder: folder, trusting: keys) { _ in data }
        next.adoptHidden([offer.id])
        await next.loadInstalled()
        #expect(next.installed.isEmpty && MapLibrary.find(index: 200) == nil)
    }

    /// A private race's code has no room for a downloaded map's number (128 and up): the page picks one it can name.
    @MainActor @Test func aDownloadedMapIsntOfferedForAPrivateRace() throws {
        defer { MapLibrary.removeDownloaded() }
        let built = try #require(MapLibrary.all.first { $0.racing && $0.index > 0 })
        #expect(PrivateRacePage.canRace(built.id))
        let maintainer = Identity.generate(bits: 0)
        let pkg = try Self.ringPackage(author: maintainer)
        let offer = MapOffer(id: pkg.contentID, url: URL(string: "https://maps.example/ring.bikarmap")!, indexes: ["ring": 200])
        let ring = try #require(try MapDownload.check(pkg.encoded(), offer: offer, trusting: [maintainer.publicKey.hex]).designs.first)
        MapLibrary.addDownloaded([ring])
        #expect(MapLibrary.isMultiplayer(ring.id) && !PrivateRacePage.canRace(ring.id))
        MapLibrary.removeDownloaded()
        MapLibrary.addCustom([ring], mapID: String(repeating: "a", count: 64))
        #expect(PrivateRacePage.canRace(ring.id), "one the rider added goes by its ID")
        #expect(!PrivateRacePage.canRace("nowhere"))
    }

    /// A build with no maintainer key can't take any map, so it fetches none; and a download is read with a cap, not
    /// whole first.
    @MainActor @Test func noMaintainerKeyNoFetchAndDownloadsAreCapped() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("maps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let offer = MapOffer(id: String(repeating: "a", count: 64), url: URL(string: "https://www.bikar.app/x.bikarmap")!, indexes: [:])
        let calls = Calls()
        let none = MapDownloads(folder: folder, trusting: []) { _ in calls.add(); return Data() }
        none.offer([offer])
        for _ in 0..<100 where none.failures[offer.id] == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(calls.count == 0)
        #expect(none.failures[offer.id] != nil)

        let big = folder.appendingPathComponent("big.bin")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 300_000).write(to: big)
        await #expect(throws: URLError.self) { _ = try await URLSession.shared.data(for: URLRequest(url: big), limit: 100_000) }
        let (all, _) = try await URLSession.shared.data(for: URLRequest(url: big), limit: 400_000)
        #expect(all.count == 300_000)
    }
}

/// Counts calls from a fetch closure, which may run off the main actor.
private final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var count: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
}
