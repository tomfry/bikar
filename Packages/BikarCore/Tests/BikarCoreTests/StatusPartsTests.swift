#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// The parts of bikar.app's status file that the shared code reads (docs/status-file.md): specials on the calendar,
/// the signed starting points for the network, and maps to download. The app's own reading of the file is tested in
/// BikarTests/AppStatusTests and StatusPartsTests there.
final class StatusPartsTests: XCTestCase {
    override func tearDown() {
        EventCalendar.specials = []
        MapLibrary.removeDownloaded()
        super.tearDown()
    }

    /// The next slot an hour or more ahead that a special may take: not the series' 19:00 UTC, nor the World Championships'.
    private func freeSlot(hoursAhead: Double = 2) -> Date {
        var k = Int((Date().timeIntervalSince1970 + hoursAhead * 3600) / EventCalendar.slot)
        func start() -> Date { Date(timeIntervalSince1970: Double(k) * EventCalendar.slot) }
        while EventCalendar.isSeriesSlot(start()) || Worlds.isSlot(start()) { k += 1 }
        return start()
    }

    private func raw(_ id: String = "london-gp", start: Date, ride: String = "points", map: String = "london", laps: Int? = 6,
                     km: Double? = nil, minutes: Int? = nil) -> SpecialEvent.Raw {
        let f = ISO8601DateFormatter()
        return SpecialEvent.Raw(id: id, title: "London Grand Prix", about: "Six laps of London.", start: f.string(from: start), ride: ride,
                                map: map, laps: laps, km: km, minutes: minutes, workout: nil, link: "https://www.bikar.app/events")
    }

    // MARK: Specials

    func testASpecialTakesItsSlotAndNoOther() throws {
        let start = freeSlot()
        let k = Int(start.timeIntervalSince1970 / EventCalendar.slot)
        let regular = EventCalendar.event(slot: k)
        let neighbour = EventCalendar.event(slot: k + 1)
        let (list, problems) = SpecialEvent.read([raw(start: start)])
        XCTAssertEqual(problems, [])
        EventCalendar.specials = list

        let e = EventCalendar.event(slot: k)
        XCTAssertEqual(e.special?.id, "london-gp")
        XCTAssertEqual(e.title, "London Grand Prix")
        XCTAssertEqual(e.mode, .points)
        XCTAssertEqual(e.mapID, "london")
        XCTAssertEqual(e.laps, 6)
        XCTAssertNotEqual(e.raceID, regular.raceID)
        // Its own race id, and one per category like any calendar race, none of them a regular race's.
        XCTAssertEqual(e.categoryRaces.count, 4)
        XCTAssertTrue(e.categoryRaces.allSatisfy { $0.special?.id == "london-gp" && $0.title.hasPrefix("London Grand Prix · Cat") })
        XCTAssertTrue(e.scoresCategoryPoints == false && e.race(for: .c).scoresCategoryPoints, "category races score like the calendar's")
        // The same special without its id would be a plain points race: the id is in the race id.
        var plain = e
        plain.special = nil
        XCTAssertNotEqual(plain.raceID, e.raceID)
        XCTAssertEqual(EventCalendar.event(slot: k + 1), neighbour, "the next slot is the clock's")
        XCTAssertEqual(EventCalendar.regular(slot: k), regular)
        XCTAssertTrue(EventCalendar.events(around: start).contains(e))

        // Gone from the file: the slot is the clock's again.
        EventCalendar.specials = []
        XCTAssertEqual(EventCalendar.event(slot: k), regular)
    }

    func testEveryAppWorksOutTheSameRace() throws {
        let start = freeSlot()
        let a = SpecialEvent.read([raw(start: start, laps: nil, km: 30)]).specials
        let b = SpecialEvent.read([raw(start: start, laps: nil, km: 30)]).specials
        XCTAssertEqual(a, b)
        EventCalendar.specials = a
        let k = Int(start.timeIntervalSince1970 / EventCalendar.slot)
        let first = EventCalendar.event(slot: k)
        EventCalendar.specials = b
        XCTAssertEqual(EventCalendar.event(slot: k).raceID, first.raceID)
        // Km becomes laps the calendar's way.
        XCTAssertEqual(first.laps, EventCalendar.race(.points, "london", km: 30, start).laps)
    }

    func testASpecialOnAMapThisAppDoesntHaveLeavesTheSlotAlone() {
        let start = freeSlot()
        let k = Int(start.timeIntervalSince1970 / EventCalendar.slot)
        let regular = EventCalendar.event(slot: k)
        EventCalendar.specials = SpecialEvent.read([raw(start: start, map: "ring@0123456789ab")]).specials
        XCTAssertEqual(EventCalendar.specials.count, 1, "kept: the map may be downloaded later")
        XCTAssertEqual(EventCalendar.event(slot: k), regular)
        XCTAssertTrue(EventCalendar.upcomingSpecials(after: Date()).isEmpty)
    }

    func testSpecialsThatDontMakeSenseAreLeftOut() {
        let start = freeSlot()
        let series = { () -> Date in
            var cal = Calendar(identifier: .iso8601)
            cal.timeZone = TimeZone(identifier: "UTC")!
            return cal.nextDate(after: Date(), matching: DateComponents(hour: 19, minute: 0), matchingPolicy: .nextTime)!
        }()
        func problem(_ r: SpecialEvent.Raw) -> String {
            let (list, problems) = SpecialEvent.read([r])
            XCTAssertTrue(list.isEmpty)
            return problems.first ?? ""
        }
        XCTAssertTrue(problem(raw("Bad ID", start: start)).contains("id"))
        XCTAssertTrue(problem(raw(start: start.addingTimeInterval(600))).contains("on the hour or half past"))
        XCTAssertTrue(problem(raw(start: series)).contains("series"))
        XCTAssertTrue(problem(raw(start: start, ride: "ghost")).contains("ghost"))
        XCTAssertTrue(problem(raw(start: start, laps: nil)).contains("laps"))
        XCTAssertTrue(problem(raw(start: start, laps: 0)).contains("laps"))
        XCTAssertTrue(problem(raw(start: start, ride: "groupRide", laps: nil)).contains("minutes"))
        XCTAssertTrue(problem(raw(start: start, ride: "groupWorkout", laps: nil, minutes: 45)).contains("workout"))
        var noTitle = raw(start: start)
        noTitle.title = "  "
        XCTAssertTrue(problem(noTitle).contains("title"))
        var http = raw(start: start)
        http.link = "http://example.com"
        XCTAssertTrue(problem(http).contains("https"))
        var badDate = raw(start: start)
        badDate.start = "Saturday at two"
        XCTAssertTrue(problem(badDate).contains("date"))

        // One bad entry doesn't spoil the rest, and two can't share an id or a slot.
        let (list, problems) = SpecialEvent.read([raw(start: start), nil, raw(start: start.addingTimeInterval(1800)),
                                                  raw("other", start: start)])
        XCTAssertEqual(list.map(\.id), ["london-gp"])
        XCTAssertEqual(problems.count, 3, "\(problems)")

        // Without seconds, and with an offset, both read.
        XCTAssertEqual(SpecialEvent.parseDate("2026-11-21T14:00Z"), SpecialEvent.parseDate("2026-11-21T14:00:00Z"))
        XCTAssertEqual(SpecialEvent.parseDate("2026-11-21T15:00:00+01:00"), SpecialEvent.parseDate("2026-11-21T14:00:00Z"))
    }

    func testTheFeedReadsOnlyAStatusFile() throws {
        let start = ISO8601DateFormatter().string(from: freeSlot())
        let file = #"{"format": "bikar-status", "version": 1, "specials": [{"id": "a", "title": "A", "start": "\#(start)", "ride": "crit", "map": "neon", "laps": 8}, 7]}"#
        let read = try XCTUnwrap(SpecialsFeed.read(Data(file.utf8)))
        XCTAssertEqual(read.specials.map(\.id), ["a"])
        XCTAssertEqual(read.problems.count, 1)
        XCTAssertNil(SpecialsFeed.read(Data(#"{"format": "something-else", "version": 1}"#.utf8)))
        XCTAssertNil(SpecialsFeed.read(Data(#"{"format": "bikar-status", "version": 2}"#.utf8)))
    }

    // MARK: Signed starting points

    func testStartingPointsCountOnlyWhenAMaintainerSignedThem() {
        let maintainer = Identity.generate(bits: 0), stranger = Identity.generate(bits: 0)
        let s = NetworkStart.signed(version: 3, routers: ["router.example.org:6881"], nodes: ["203.0.113.5:6881"], by: maintainer)
        XCTAssertTrue(s.isValid(trusting: [maintainer.publicKey.hex]))
        XCTAssertFalse(s.isValid(trusting: [stranger.publicKey.hex]), "a key the app doesn't trust")
        XCTAssertFalse(s.isValid(trusting: []), "no maintainer keys: nothing is trusted")

        var changed = s
        changed.nodes.append("evil.example.org:6881")
        XCTAssertFalse(changed.isValid(trusting: [maintainer.publicKey.hex]), "changed after signing")
        var older = s
        older.version = 2
        XCTAssertFalse(older.isValid(trusting: [maintainer.publicKey.hex]), "the version is signed too")
        var forged = s
        forged.maintainer = stranger.publicKey.hex
        XCTAssertFalse(forged.isValid(trusting: [stranger.publicKey.hex]))

        for bad in ["no-port.example.org", "a.example.org:0", "a.example.org:99999", "[2001:db8::1]:6881", "-x.org:1", "a b:1", ""] {
            let list = NetworkStart.signed(version: 1, routers: [bad], nodes: [], by: maintainer)
            XCTAssertFalse(list.isValid(trusting: [maintainer.publicKey.hex]), bad)
        }
        let tooMany = NetworkStart.signed(version: 1, routers: (0...NetworkStart.maxEntries).map { "r\($0).example.org:1" }, nodes: [], by: maintainer)
        XCTAssertFalse(tooMany.isValid(trusting: [maintainer.publicKey.hex]))
        // It survives the trip through JSON.
        let back = JSONWire.decode(NetworkStart.self, JSONWire.encode(s))
        XCTAssertEqual(back, s)
        XCTAssertTrue(back?.isValid(trusting: [maintainer.publicKey.hex]) ?? false)
    }

    // MARK: Maps

    func testMapOffersAreReadOrLeftOut() {
        let id = String(repeating: "ab", count: 32)
        let (offers, problems) = MapOffer.read([
            MapOffer.Raw(id: id, url: "https://www.bikar.app/hubfs/bikar/maps/ring.bikarmap", indexes: ["ring": 128, "other": 20]),
            MapOffer.Raw(id: "short", url: "https://x.example/a.bikarmap", indexes: nil),
            MapOffer.Raw(id: String(repeating: "cd", count: 32), url: "http://x.example/a.bikarmap", indexes: nil),
            MapOffer.Raw(id: id.uppercased(), url: "https://x.example/again.bikarmap", indexes: nil),
            MapOffer.Raw(id: String(repeating: "ef", count: 32), url: "https://x.example/b.bikarmap", indexes: ["loop": 128, "hill": 129]),
            nil,
        ])
        XCTAssertEqual(offers.map(\.id), [id, String(repeating: "ef", count: 32)])
        XCTAssertEqual(offers[0].indexes, ["ring": 128], "20 is a built-in map's number")
        XCTAssertEqual(offers[1].indexes, ["hill": 129], "128 is taken")
        XCTAssertEqual(problems.count, 6, "\(problems)")
    }

    func testADownloadedMapNeedsAMaintainersSignature() throws {
        let author = Identity.generate(bits: 0), maintainer = Identity.generate(bits: 0)
        let pkg = try MapFileTests.samplePackage().signed(by: author)
        let offer = MapOffer(id: pkg.contentID, url: URL(string: "https://www.bikar.app/hubfs/bikar/maps/ring.bikarmap")!, indexes: ["ring": 130])
        let keys = [maintainer.publicKey.hex]

        XCTAssertThrowsError(try MapDownload.check(pkg.encoded(), offer: offer, trusting: keys)) { e in
            XCTAssertTrue("\(e)".contains("no maintainer has signed it"), "\(e)")
        }
        let vouched = pkg.countersigned(by: maintainer)
        let checked = try MapDownload.check(vouched.encoded(), offer: offer, trusting: keys)
        XCTAssertEqual(checked.designs.count, 1)
        let d = try XCTUnwrap(checked.designs.first)
        XCTAssertEqual(d.id, MapFile.designID(route: "ring", contentHash: pkg.contentHash))
        XCTAssertEqual(d.index, 130)
        XCTAssertEqual(d.dataFile, "maps/\(offer.id.prefix(12))/city", "its data is the app's copy, never a resource")

        // The wrong map, or one changed on the way.
        var wrong = offer
        wrong.id = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try MapDownload.check(vouched.encoded(), offer: wrong, trusting: keys))
        var bytes = [UInt8](vouched.encoded())
        bytes[bytes.count / 2] ^= 0xFF
        XCTAssertThrowsError(try MapDownload.check(Data(bytes), offer: offer, trusting: keys))
        XCTAssertThrowsError(try MapDownload.check(Data("not a map".utf8), offer: offer, trusting: keys))

        // A map with terrain is refused: this version would ride it on flat ground.
        var withTerrain = try MapFileTests.sampleFile()
        withTerrain.world.terrain = MapFile.Terrain(base: 5)
        let hilly = try MapPackage(file: withTerrain, lumps: ["city.json": MapFileTests.cityLump]).signed(by: author).countersigned(by: maintainer)
        var hillyOffer = offer
        hillyOffer.id = hilly.contentID
        XCTAssertThrowsError(try MapDownload.check(hilly.encoded(), offer: hillyOffer, trusting: keys)) { e in
            XCTAssertTrue("\(e)".contains("terrain"), "\(e)")
        }
    }

    func testDownloadedMapsJoinTheLibraryButNotTheCalendar() throws {
        let author = Identity.generate(bits: 0)
        let pkg = try MapFileTests.samplePackage().signed(by: author)
        let offer = MapOffer(id: pkg.contentID, url: URL(string: "https://x.example/ring.bikarmap")!, indexes: ["ring": 140])
        let checked = try MapDownload.check(pkg.encoded(), offer: offer, trusting: [author.publicKey.hex])
        let calendarBefore = EventCalendar.events(around: Date(), before: 0, after: 48)
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("maps-\(UUID().uuidString)")
        MapLibrary.addDownloaded(checked.designs, dataKey: checked.dataKey, dataFolder: folder)

        let d = try XCTUnwrap(checked.designs.first)
        XCTAssertEqual(MapLibrary.find(d.id)?.name, "Ring Road")
        XCTAssertEqual(MapLibrary.find(index: 140)?.id, d.id)
        XCTAssertTrue(MapLibrary.isMultiplayer(d.id))
        XCTAssertTrue(MapLibrary.isDownloaded(d.id))
        XCTAssertTrue(MapLibrary.rideWithOthers.contains { $0.id == d.id })
        XCTAssertTrue(MapLibrary.everything.contains { $0.id == d.id })
        XCTAssertFalse(MapLibrary.multiplayerIDs.contains(d.id), "the calendar and the bots stay on the built-in maps")
        XCTAssertEqual(EventCalendar.events(around: Date(), before: 0, after: 48), calendarBefore)
        XCTAssertEqual(MapLibrary.dataURL(d.dataFile!), folder.appendingPathComponent("city.json"))
        XCTAssertNil(MapLibrary.dataURL("maps/\(checked.dataKey)/../../etc/passwd"))
        XCTAssertNil(MapLibrary.dataURL("london"))
        XCTAssertNil(MapLibrary.find(index: 20).flatMap { MapLibrary.isDownloaded($0.id) ? $0 : nil }, "built-in numbers stay built-in")

        // A download can never stand in for a built-in map, by id or by number.
        var fake = d
        fake.index = MapLibrary.all[0].index
        MapLibrary.addDownloaded([fake])
        XCTAssertEqual(MapLibrary.find(index: MapLibrary.all[0].index)?.id, MapLibrary.all[0].id)
        XCTAssertFalse(MapLibrary.isDownloaded(d.id), "replaced by the copy, which was refused")

        // A route without a number is solo only.
        var solo = d
        solo.index = 0
        MapLibrary.addDownloaded([solo])
        XCTAssertTrue(MapLibrary.isDownloaded(d.id))
        XCTAssertFalse(MapLibrary.isMultiplayer(d.id))
        XCTAssertFalse(MapLibrary.rideWithOthers.contains { $0.id == d.id })
        XCTAssertNil(MapLibrary.find(index: 0).flatMap { MapLibrary.isDownloaded($0.id) ? $0 : nil })
    }
}
