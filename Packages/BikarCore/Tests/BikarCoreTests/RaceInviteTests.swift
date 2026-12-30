import Foundation
import XCTest
@testable import BikarCore

/// Private races on maps riders add (AGENTS.md, "Sharing it"): the longer code and how 0.9.0 reads it, the race's ID on
/// every device, the link, the map's number and name on the network, and downloading the map.
final class RaceInviteTests: XCTestCase {
    override func tearDown() {
        MapLibrary.removeDownloaded()
        super.tearDown()
    }

    /// A map from the template, checked and added to the library as the app adds one (`CustomMaps.install`).
    @discardableResult
    private func install(_ wad: MapWad) throws -> (id: String, designs: [RouteDesign]) {
        let r = MapValidation.check(wad: wad)
        XCTAssertTrue(r.ok, "\(r.errors)")
        let id = try XCTUnwrap(r.contentHash?.hex)
        MapLibrary.addCustom(r.wadDesigns, mapID: id)
        return (id, r.wadDesigns)
    }

    private let made = Date(timeIntervalSince1970: 1_790_000_040)

    // MARK: The code

    func testACustomCodeCarriesTheRaceAndTheMap() throws {
        let (id, designs) = try install(try MapTemplate.make(id: "race-loop"))
        let code = try XCTUnwrap(PrivateCode.makeCustom(mode: .points, mapID: id, route: 0, laps: 4, start: made, nonce: 0xBEEF, waitFor: 0))
        XCTAssertEqual(PrivateCode.letters(code).count, 31, code)
        XCTAssertEqual(code.split(separator: "-").map(\.count), [4, 4, 3, 5, 5, 5, 5], "the race's 11, then the map's 20 in fives")
        guard case .race(let e) = PrivateCode.read(code) else { return XCTFail("reads as a race: \(PrivateCode.read(code))") }
        XCTAssertEqual(e.mapID, designs[0].id)
        XCTAssertEqual(e.mapWad, id)
        XCTAssertEqual(e.design?.id, designs[0].id)
        XCTAssertEqual(e.mode, .points)
        XCTAssertEqual(e.laps, 4)
        XCTAssertEqual(e.start, made)
        XCTAssertEqual(e.waitFor, 0)
        XCTAssertTrue(e.isPrivate)
        XCTAssertEqual(PrivateCode.read(code.lowercased()), PrivateCode.read(code), "typed any case")
        XCTAssertEqual(PrivateCode.read(code.replacingOccurrences(of: "-", with: " ")), PrivateCode.read(code))

        // The invite keeps the ID's first 12 bytes.
        let invite = try XCTUnwrap(PrivateCode.invite(code))
        XCTAssertEqual(invite.map, .custom(prefix: Data(hex: String(id.prefix(24)))!, route: 0))

        // A race its organiser starts: their mark rides in the nonce, as on Bikar's own maps.
        let key = Data((0..<32).map { UInt8($0 * 7 & 0xFF) })
        let mine = try XCTUnwrap(PrivateCode.makeCustomOrganiserStarts(mode: .scratch, mapID: id, route: 0, laps: 2, made: made, organiserKey: key))
        guard case .race(let o) = PrivateCode.read(mine) else { return XCTFail() }
        XCTAssertTrue(o.organiserStarts)
        XCTAssertEqual(o.organiserTag, PrivateCode.organiserTag(key))

        XCTAssertNil(PrivateCode.makeCustom(mode: .scratch, mapID: "not-an-id", route: 0, laps: 1, start: made))
        XCTAssertNil(PrivateCode.makeCustom(mode: .scratch, mapID: id, route: 32, laps: 1, start: made))
    }

    /// Pasting a friend's whole message finds the race in it.
    func testTheRaceIsFoundInAPastedMessage() throws {
        let lakeside = try XCTUnwrap(MapLibrary.find("lakeside"))
        let found = PrivateCode.make(mode: .scratch, mapIndex: lakeside.index, laps: 3, start: made)
        let link = RaceLink.web(.init(code: found, mapID: nil, download: nil)).absoluteString
        XCTAssertEqual(PrivateCode.found(in: "  \(found)\n"), found)
        XCTAssertEqual(PrivateCode.found(in: "Race me tonight!\nCode: \(found)"), found)
        XCTAssertEqual(PrivateCode.found(in: "Race me tonight!\nCode: \(found)\n\(link)"), link, "the link says the most")
        XCTAssertEqual(PrivateCode.found(in: "see you at eight"), "see you at eight", "nothing found: as it was")
    }

    func testVersion090RefusesACustomCodeRatherThanMisreadingIt() throws {
        let (id, _) = try install(try MapTemplate.make(id: "race-loop"))
        // Every route number and mode: 0.9.0's reader (`decode`) takes 11 letters, or 12 ending in a category, and a
        // custom code is 31 whatever it holds.
        for route in [0, 1, 5, 31] {
            for mode in [RideMode.scratch, .points, .crit] {
                let code = try XCTUnwrap(PrivateCode.makeCustom(mode: mode, mapID: id, route: route, laps: 3, start: made, waitFor: 0))
                XCTAssertNil(PrivateCode.decode(code), "0.9.0 refuses \(code)")
                XCTAssertNil(PrivateCode.decode(code.lowercased()))
                // Its first 11 letters are a race part, as 0.9.0's codes are; the rest is what 0.9.0 refuses.
                XCTAssertGreaterThan(PrivateCode.letters(code).count, 12)
            }
        }
        // Bikar's own maps' codes: `read` finds the race that `decode` does.
        for i in 1...MapLibrary.all.count {
            let old = PrivateCode.make(mode: .scratch, mapIndex: i, laps: 2, start: made, nonce: 7, waitFor: 4)
            XCTAssertEqual(PrivateCode.read(old), PrivateCode.decode(old).map { .race($0) } ?? .invalid, old)
        }
        let withCategory = PrivateCode.make(mode: .scratch, mapIndex: 1, laps: 3, start: made, nonce: 77) + "-C"
        let decoded = try XCTUnwrap(PrivateCode.decode(withCategory))
        XCTAssertEqual(PrivateCode.read(withCategory), .race(decoded))
    }

    func testACodeFromANewerVersionAsksForAnUpdate() throws {
        let id = String(repeating: "ab", count: 32)
        let code = try XCTUnwrap(PrivateCode.makeCustom(mode: .scratch, mapID: id, route: 0, laps: 1, start: made))
        var l = PrivateCode.letters(code)
        // Version 2 (the 12th letter's top four bits) is one this version doesn't know.
        l[11] = PrivateCode.codeAlphabet[2 << 1]
        XCTAssertEqual(PrivateCode.read(String(l)), .needsNewerApp)
        XCTAssertEqual(PrivateCode.read(String(l) + "ABCDE"), .needsNewerApp, "whatever its length")
        XCTAssertNil(PrivateCode.decode(String(l)), "and 0.9.0 refuses it")
        // Version 0 has no letters past the 12th: a mistake, not a newer code.
        l[11] = PrivateCode.codeAlphabet[0]
        XCTAssertEqual(PrivateCode.read(String(l)), .invalid)
        // A custom code one letter short or long is a mistake too.
        XCTAssertEqual(PrivateCode.read(String(code.dropLast())), .invalid)
        XCTAssertEqual(PrivateCode.read(code + "7"), .invalid)
        XCTAssertFalse(PrivateCode.isComplete(String(code.prefix(20))), "still being typed")
        XCTAssertTrue(PrivateCode.isComplete(code))
        XCTAssertEqual(PrivateCode.read("nope"), .invalid)
    }

    func testARaceOnAMapThisDeviceHasntGotNeedsTheMap() throws {
        let wad = try MapTemplate.make(id: "race-loop")
        let (id, _) = try install(wad)
        let code = try XCTUnwrap(PrivateCode.makeCustom(mode: .scratch, mapID: id, route: 0, laps: 2, start: made, waitFor: 0))
        MapLibrary.removeDownloaded()
        guard case .needsMap(let invite) = PrivateCode.read(code) else { return XCTFail("\(PrivateCode.read(code))") }
        XCTAssertNil(invite.event)
        XCTAssertTrue(invite.wants(id))
        XCTAssertFalse(invite.wants(String(repeating: "0", count: 64)))

        // The link carries the whole ID, which must be the code's, and where to download the map.
        let get = URL(string: "https://maps.example.org/files/race-loop.bikarwad?v=2&dl=1")!
        let link = RaceLink.Parts(code: code, mapID: id, download: get)
        guard case .needsMap(let linked) = PrivateCode.read(link: link) else { return XCTFail() }
        XCTAssertEqual(linked.mapID, id)
        XCTAssertEqual(linked.download, get)
        XCTAssertTrue(linked.wants(id))
        XCTAssertFalse(linked.wants(String(id.prefix(24)) + String(repeating: "0", count: 40)), "the whole ID, not just the code's part")
        var other = link
        other.mapID = String(repeating: "f", count: 64)
        XCTAssertEqual(PrivateCode.read(link: other), .invalid, "a link whose map isn't its code's")

        // Once it's added (here as AirDrop would bring it: the zip's bytes), the same link is a race.
        try install(try MapWad.decode(wad.zipped()))
        guard case .race(let e) = PrivateCode.read(link: link) else { return XCTFail() }
        XCTAssertEqual(e.mapWad, id)
    }

    // MARK: The race's ID

    func testEveryoneInTheRaceHasTheSameIDAndTheSameMap() throws {
        let wad = try MapTemplate.make(id: "race-loop")
        let (id, designs) = try install(wad)
        let code = try XCTUnwrap(PrivateCode.makeCustom(mode: .elimination, mapID: id, route: 0, laps: 3, start: made, nonce: 99, waitFor: 4))
        guard case .race(let maker) = PrivateCode.read(code) else { return XCTFail() }

        // Another device: a fresh library, the map from the file, the code from a QR code (the link's whole ID).
        MapLibrary.removeDownloaded()
        try install(try MapWad.decode(wad.zipped()))
        guard case .race(let friend) = PrivateCode.read(link: RaceLink.parse(RaceLink.app(.init(code: code, mapID: id)))!) else { return XCTFail() }
        XCTAssertEqual(friend.raceID, maker.raceID)
        XCTAssertEqual(friend.race64, maker.race64)
        XCTAssertEqual(friend.design.map { MapLap.of($0).physicsHash }, maker.design.map { MapLap.of($0).physicsHash })

        // The ID covers the map's whole ID: the same route on another map (or another version) is another race.
        var elsewhere = maker
        elsewhere.mapWad = String(id.prefix(24)) + String(repeating: "0", count: 40)
        XCTAssertNotEqual(elsewhere.raceID, maker.raceID)
        XCTAssertNil(elsewhere.design, "and isn't ridden on this map")
        // Made without saying the map (an EventSpec for the route alone), it's still the map's race.
        // (A race that waits keeps its riders' count in the nonce's low bits, so the nonce is the code's.)
        var plain = EventSpec(mode: .elimination, mapID: designs[0].id, laps: 3, start: made, isPrivate: true, nonce: maker.nonce)
        plain.waitFor = 4
        XCTAssertEqual(plain.raceID, maker.raceID)

        // A new version of the map is a new race.
        let v2 = wad.replacing("theme.json", with: Data(#"{"time":"night"}"#.utf8))
        MapLibrary.removeDownloaded()
        let (id2, _) = try install(v2)
        XCTAssertNotEqual(id2, id)
        let code2 = try XCTUnwrap(PrivateCode.makeCustom(mode: .elimination, mapID: id2, route: 0, laps: 3, start: made, nonce: 99, waitFor: 4))
        guard case .race(let newer) = PrivateCode.read(code2) else { return XCTFail() }
        XCTAssertNotEqual(newer.raceID, maker.raceID)
    }

    func testBikarsOwnMapsKeepTheirRaceIDs() throws {
        let e = EventSpec(mode: .scratch, mapID: "lakeside", laps: 3, start: made, isPrivate: true, nonce: 5)
        let lap = MapLap.of(try XCTUnwrap(e.design)).physicsHash
        let s = "bikar-race|\(BikarNetwork.main)|\(MapLap.rulesVersion)|lakeside|\(lap)|3|3|\(Int(made.timeIntervalSince1970))|0|-|5|-|open"
        XCTAssertEqual(e.raceID, Data(s.utf8).sha256(), "no map ID added to a built-in map's race")
        XCTAssertNil(e.mapWad)
    }

    // MARK: The link

    func testTheLinkRoundTrips() throws {
        let id = String(repeating: "3f", count: 32)
        let get = URL(string: "https://example.com/a b/map.bikarwad?x=1&y=2#top".replacingOccurrences(of: " ", with: "%20"))!
        let p = RaceLink.Parts(code: "BK4Q-7MZ9-H2X-2ABCD-EFGHJ-KMNPQ-RSTVW", mapID: id, download: get)
        let web = RaceLink.web(p), app = RaceLink.app(p)
        XCTAssertTrue(web.absoluteString.hasPrefix("https://www.bikar.app/race?code=BK4Q-7MZ9-H2X-2ABCD-EFGHJ-KMNPQ-RSTVW&map=\(id)&get=https%3A%2F%2Fexample.com"))
        XCTAssertTrue(app.absoluteString.hasPrefix("bikar://race/BK4Q-7MZ9-H2X-2ABCD"))
        XCTAssertEqual(RaceLink.parse(web), p)
        XCTAssertEqual(RaceLink.parse(app), p)
        XCTAssertEqual(RaceLink.parse(URL(string: "https://bikar.app/race/BK4Q-7MZ9-H2X")!), RaceLink.Parts(code: "BK4Q-7MZ9-H2X"))
        XCTAssertEqual(RaceLink.parse(URL(string: "bikar://race/BK4Q-7MZ9-H2X")!), RaceLink.Parts(code: "BK4Q-7MZ9-H2X"), "0.9.0's links")
        XCTAssertEqual(RaceLink.web(.init(code: "BK4Q-7MZ9-H2X")).absoluteString, "https://www.bikar.app/race?code=BK4Q-7MZ9-H2X")
        // The code in the path (0.9.0's web links, typed ones) still reads, and the query form with everything.
        XCTAssertEqual(RaceLink.parse(URL(string: "https://www.bikar.app/race/BK4Q-7MZ9-H2X?map=\(id)")!), RaceLink.Parts(code: "BK4Q-7MZ9-H2X", mapID: id))
        XCTAssertNil(RaceLink.parse(URL(string: "https://www.bikar.app/race")!), "no code")
        // Only https downloads, and only a map ID that is one.
        XCTAssertNil(RaceLink.parse(URL(string: "bikar://race/X?get=http%3A%2F%2Fexample.com%2Fm.bikarwad")!)?.download)
        XCTAssertNil(RaceLink.parse(URL(string: "bikar://race/X?get=file%3A%2F%2F%2Fetc%2Fhosts")!)?.download)
        XCTAssertNil(RaceLink.parse(URL(string: "bikar://race/X?map=1234")!)?.mapID)
        XCTAssertNil(RaceLink.parse(URL(string: "https://evil.example/race/X")!))
        XCTAssertNil(RaceLink.parse(URL(string: "bikar://spotify-callback/X")!))
        XCTAssertNil(RaceLink.downloadAddress("https://user:pw@example.com/m.bikarwad"))
        XCTAssertNotNil(RaceLink.downloadAddress(" https://example.com/m.bikarwad "))
    }

    // MARK: On the network

    func testAnAddedMapsNumberAndNameCantBeABuiltInMaps() throws {
        let (id, designs) = try install(try MapTemplate.make(id: "race-loop"))
        for d in MapLibrary.all { XCTAssertFalse(CustomMapNet.channels.contains(d.index), "\(d.id) is #\(d.index)") }
        XCTAssertFalse(CustomMapNet.channels.overlaps(MapLibrary.downloadIndexes), "nor a downloaded map's")
        let d = designs[0]
        let n = MapLibrary.wireIndex(of: d)
        XCTAssertTrue(CustomMapNet.channels.contains(n))
        XCTAssertEqual(n, Int(CustomMapNet.channel(mapID: id)))
        XCTAssertNil(MapLibrary.find(index: n), "apps that don't know it (and Bikar Server) find no map by it")
        XCTAssertEqual(d.index, 0, "the route itself still has no network number: no calendar, no free rides")
        XCTAssertFalse(MapLibrary.isMultiplayer(d.id))

        let name = MapLibrary.wireName(of: d)
        XCTAssertEqual(name, "loop@\(id)")
        XCTAssertNotNil(CustomMapNet.parse(name))
        XCTAssertEqual(MapLibrary.design(wireName: name)?.id, d.id)
        XCTAssertNil(MapLibrary.find(name), "nobody's map is called that")
        for b in MapLibrary.all { XCTAssertNil(CustomMapNet.parse(b.id)); XCTAssertEqual(MapLibrary.wireName(of: b), b.id) }
        // The longest such name still makes a plausible result and lap record.
        let longest = CustomMapNet.name(route: String(repeating: "r", count: 40), mapID: id)
        XCTAssertTrue(LapMsg(map: longest, lapTime: 300, at: 1_790_000_000, name: "Ann", flag: "GB", category: "C", avgPower: 200).isPlausible)
        XCTAssertTrue(ResultMsg(race: 1, map: longest, mode: "Scratch race", name: "Ann", flag: "GB", category: "C", laps: 2, points: 0,
                                avgPower: 200, best20: 0, best5: 0).isPlausible)
        // A rider's state on it carries that number.
        var st = RiderState()
        st.map = UInt8(n)
        XCTAssertEqual(RiderState(st.encoded())?.map, UInt8(n))
    }

    // MARK: Downloading the map

    /// A fetcher that serves bytes a piece at a time, counting what's read.
    private final class Server: @unchecked Sendable {
        let pieces: [Data]
        let declared: Int64?
        let status: Int
        let pause: Duration?
        private let lock = NSLock()
        private var served = 0
        private(set) var calls = 0
        private(set) var cancelled = false

        init(_ data: Data, piece: Int = 1024, declared: Int64? = nil, status: Int = 200, pause: Duration? = nil) {
            pieces = stride(from: 0, to: data.count, by: piece).map { data.subdata(in: $0..<min($0 + piece, data.count)) }
            self.declared = declared
            self.status = status
            self.pause = pause
        }

        var read: Int { lock.withLock { served } }

        var fetcher: RaceMapDownload.Fetcher {
            { [self] _ in
                lock.withLock { calls += 1 }
                return RaceMapDownload.Response(status: status, declaredLength: declared, next: { [self] in
                    if let pause { try await Task.sleep(for: pause) }
                    return lock.withLock { () -> Data? in
                        guard served < pieces.count else { return nil }
                        served += 1
                        return pieces[served - 1]
                    }
                }, cancel: { [self] in lock.withLock { cancelled = true } })
            }
        }
    }

    private let address = URL(string: "https://maps.example.org/race-loop.bikarwad")!

    func testTheRightMapDownloads() async throws {
        let wad = try MapTemplate.make(id: "race-loop")
        let id = wad.contentID
        let server = Server(wad.zipped())
        let got = try await RaceMapDownload.fetch(address, wants: { $0 == id }, fetcher: server.fetcher)
        XCTAssertEqual(got.id, id)
        XCTAssertEqual(got.host, "maps.example.org")
        XCTAssertEqual(got.bytes, wad.zipped().count)
        XCTAssertTrue(got.report.ok)
        XCTAssertFalse(got.report.wadDesigns.isEmpty)
    }

    func testOnlyHTTPS() async throws {
        let server = Server(Data(count: 10))
        for s in ["http://maps.example.org/m.bikarwad", "file:///tmp/m.bikarwad", "ftp://maps.example.org/m"] {
            do {
                _ = try await RaceMapDownload.fetch(URL(string: s)!, wants: { _ in true }, fetcher: server.fetcher)
                XCTFail("\(s) downloaded")
            } catch let f as RaceMapDownload.Failure {
                XCTAssertTrue(f.message.contains("https"), f.message)
            }
        }
        XCTAssertEqual(server.calls, 0, "nothing was fetched")
    }

    func testTheSizeLimitStopsADownloadPartWay() async throws {
        // A body that never says its length and runs to 10 MB, against a 64 KB limit.
        let server = Server(Data(repeating: 0x41, count: 10 << 20), piece: 1024)
        do {
            _ = try await RaceMapDownload.fetch(address, wants: { _ in true }, limit: 64 * 1024, fetcher: server.fetcher)
            XCTFail("it downloaded")
        } catch let f as RaceMapDownload.Failure {
            XCTAssertTrue(f.message.contains("more than a map can be"), f.message)
        }
        XCTAssertLessThanOrEqual(server.read, 65, "stopped as soon as it passed the limit, not after reading it all")
        XCTAssertTrue(server.cancelled, "and gave up the rest")

        // One that says it's too big isn't read at all.
        let declared = Server(Data(count: 4096), declared: 1 << 30)
        do {
            _ = try await RaceMapDownload.fetch(address, wants: { _ in true }, fetcher: declared.fetcher)
            XCTFail("it downloaded")
        } catch is RaceMapDownload.Failure {}
        XCTAssertEqual(declared.read, 0)
    }

    func testAnotherMapIsRefused() async throws {
        let race = try MapTemplate.make(id: "race-loop")
        let other = try MapTemplate.make(id: "other-loop")
        let server = Server(other.zipped())
        let wanted = race.contentID
        do {
            _ = try await RaceMapDownload.fetch(address, wants: { $0 == wanted }, fetcher: server.fetcher)
            XCTFail("the wrong map was taken")
        } catch let f as RaceMapDownload.Failure {
            XCTAssertTrue(f.message.contains("different map"), f.message)
        }
        // So is something that isn't a map at all, and an answer that isn't the file.
        do {
            _ = try await RaceMapDownload.fetch(address, wants: { _ in true }, fetcher: Server(Data("<html>".utf8)).fetcher)
            XCTFail()
        } catch is RaceMapDownload.Failure {}
        do {
            _ = try await RaceMapDownload.fetch(address, wants: { _ in true }, fetcher: Server(race.zipped(), status: 404).fetcher)
            XCTFail()
        } catch let f as RaceMapDownload.Failure {
            XCTAssertTrue(f.message.contains("404"), f.message)
        }
    }

    func testASlowDownloadIsStopped() async throws {
        let server = Server(Data(count: 8192), pause: .seconds(30))
        let clock = ContinuousClock(), began = clock.now
        do {
            _ = try await RaceMapDownload.fetch(address, wants: { _ in true }, timeLimit: .milliseconds(300), fetcher: server.fetcher)
            XCTFail("it waited")
        } catch let f as RaceMapDownload.Failure {
            XCTAssertTrue(f.message.contains("too long"), f.message)
        }
        XCTAssertLessThan(clock.now - began, .seconds(5))
        XCTAssertTrue(server.cancelled)
    }
}
