import CryptoKit
import Foundation
import Testing
import BikarCore
import BikarNet
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Ride & Race: private races' codes and links, signing with your key, the gallery's requirements and test rides' setup.
@MainActor
struct RideRaceTests {
    private func templateReport() throws -> (MapWad, MapReport) {
        let wad = try MapTemplate.make(id: "ride-test-loop")
        let report = MapValidation.check(wad: wad)
        #expect(report.ok, "the template should check out: \(report.errors)")
        return (wad, report)
    }

    // MARK: Private races

    @Test func aRaceOnAMapFileCarriesItsIDAndRoute() throws {
        let (_, report) = try templateReport()
        let route = try #require(report.routes.first)
        let map = try #require(RaceMaker.map(report, routeID: route.id, builtIn: false))
        let id = try #require(report.contentHash?.hex)
        #expect(map == .file(mapID: id, route: 0))

        var maker = RaceMaker()
        maker.mode = .points
        maker.laps = 5
        maker.start = .riders(6)
        let download = URL(string: "https://example.com/maps/ride-test-loop.bikarwad")!
        let race = try #require(maker.make(on: map, download: download))
        #expect(RaceMaker.verify(race))
        #expect(race.code.count == 37, "a code on a map file is 31 letters in groups: \(race.code)")

        // What a phone reads from the code before it has the map: this map, this route, the race asked for.
        let invite = try #require(PrivateCode.invite(race.code))
        guard case .custom(let prefix, let r) = invite.map else { Issue.record("not a map file's code"); return }
        #expect(id.hasPrefix(prefix.hex))
        #expect(r == 0)
        #expect(invite.mode == .points)
        #expect(invite.laps == 5)
        #expect(invite.waitFor == 6)

        // The links carry the whole ID and the download address, and read back.
        let app = try #require(RaceLink.parse(race.appLink))
        #expect(app.code == race.code && app.mapID == id && app.download == download)
        let web = try #require(RaceLink.parse(race.webLink))
        #expect(web.mapID == id && web.download == download)
        #expect(race.appLink.scheme == "bikar")
        #expect(race.webLink.host == RaceLink.webHost)

        // And once the map is on the phone (here, registered), the code is a race on its route.
        MapLibrary.addCustom(report.wadDesigns, mapID: id)
        defer { MapLibrary.removeCustom(ids: report.wadDesigns.map(\.id)) }
        guard case .race(let e) = PrivateCode.read(link: app) else { Issue.record("the link didn't read as a race"); return }
        #expect(e.mapWad == id)
        #expect(e.mapID == route.designID)
    }

    @Test func startsAndLapsAreWhatWasAskedFor() throws {
        let (_, report) = try templateReport()
        let map = try #require(RaceMaker.map(report, routeID: report.routes[0].id, builtIn: false))
        var maker = RaceMaker()
        maker.start = .ready
        let ready = try #require(maker.make(on: map, download: nil))
        #expect(RaceMaker.verify(ready))
        #expect(PrivateCode.invite(ready.code)?.waitFor == 0)
        #expect(ready.parts.download == nil)

        let at = Date().addingTimeInterval(7200)
        maker.start = .at(at)
        let timed = try #require(maker.make(on: map, download: nil))
        #expect(RaceMaker.verify(timed))
        let invite = try #require(PrivateCode.invite(timed.code))
        #expect(invite.waitFor == nil)
        #expect(abs(invite.start.timeIntervalSince(at)) < 60)

        // A ride, not a race, has no laps.
        maker.mode = .groupRide
        maker.laps = 9
        #expect(maker.make(on: map, download: nil)?.laps == 0)
        // A code that names another route doesn't verify as this race.
        let other = RaceMaker.Race(code: timed.code, parts: timed.parts, mode: timed.mode, laps: timed.laps, start: timed.start,
                                   map: .file(mapID: map.mapID!, route: 3))
        #expect(!RaceMaker.verify(other))
    }

    @Test func bikarsOwnRoutesRaceByTheirNetworkNumber() throws {
        let d = try #require(MapLibrary.multiplayer.first)
        let race = try #require(RaceMaker().make(on: .bikar(index: d.index, designID: d.id), download: nil))
        #expect(RaceMaker.verify(race))
        #expect(race.parts.mapID == nil)
        guard case .race(let e) = PrivateCode.read(race.code) else { Issue.record("Bikar's code didn't read"); return }
        #expect(e.mapID == d.id)
    }

    @Test func downloadAddressesMustBeHTTPS() {
        #expect(RaceMaker.addressProblem("") == nil)
        #expect(RaceMaker.addressProblem("https://example.com/m.bikarwad") == nil)
        #expect(RaceMaker.addressProblem("http://example.com/m.bikarwad") != nil)
        #expect(RaceMaker.addressProblem("example.com") != nil)
        #expect(RaceMaker.address("  https://example.com/a  ")?.host == "example.com")
    }

    @Test func theShareMessageHasTheLinkAndCode() throws {
        let (_, report) = try templateReport()
        let map = try #require(RaceMaker.map(report, routeID: report.routes[0].id, builtIn: false))
        let race = try #require(RaceMaker().make(on: map, download: nil))
        let m = RaceMaker.message(race, mapName: "Test Loop", routeName: "Loop")
        #expect(m.contains(race.code))
        #expect(m.contains(race.webLink.absoluteString))
        #expect(m.contains(race.appLink.absoluteString))
        #expect(m.contains("open its file"))
    }

    // MARK: Signing and the gallery

    @Test func signingWithYourKeyKeepsItsSignatureInTheProject() async throws {
        let (wad, _) = try templateReport()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-ride-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let p = MapProject(source: .folder(folder), files: wad.files)
        p.autosaves = false
        let me = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)

        #expect(MapSignature.of(MapValidation.check(wad: p.wad), files: p.files, builtIn: false, yourKey: me.publicKey) == .unsigned)
        let signed = try AuthorKey.signed(p.wad, by: me)
        let changes = SignChanges.between(p.files, signed.files)
        #expect(changes.keys.contains(MapWad.signaturesEntry))
        #expect(changes.keys.contains(MapWad.mapEntry))
        p.set(changes, action: "Sign")
        #expect(p.files[MapWad.signaturesEntry] != nil)
        let report = MapValidation.check(wad: p.wad)
        #expect(report.signedBy == me.publicKey)
        #expect(MapSignature.of(report, files: p.files, builtIn: false, yourKey: me.publicKey) == .signedByYou)
        let someoneElse = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
        if case .signedBy = MapSignature.of(report, files: p.files, builtIn: false, yourKey: someoneElse.publicKey) {} else {
            Issue.record("another key's signature should read as someone else's")
        }

        // A change afterwards leaves a signature over the old map: it's no longer signed.
        let stale = signed.files.merging(["theme.json": Data(#"{"time":"night"}"#.utf8)]) { $1 }
        let staleReport = MapValidation.check(wad: MapWad(files: stale))
        #expect(MapSignature.of(staleReport, files: stale, builtIn: false, yourKey: me.publicKey) == .changedSinceSigned)
        #expect(!MapSignature.changedSinceSigned.publicRaces)
        #expect(MapSignature.checkedByBikar.publicRaces)
        #expect(MapSignature.of(nil, files: [:], builtIn: true, yourKey: nil) == .bikarsOwn)
    }

    @Test func theGallerysRequirements() throws {
        let (_, report) = try templateReport()
        let items = GalleryCheck.items(report, bytes: 12_000, signature: .unsigned)
        let length = try #require(items.first { $0.id == "length" })
        let longest = report.routes.map(\.lapLength).max() ?? 0
        #expect(length.state == (longest >= 5000 ? .met : .missing))
        #expect(items.first { $0.id == "check" }?.state == .met)
        #expect(items.first { $0.id == "signed" }?.state == .advice)
        #expect(items.first { $0.id == "size" }?.state == .met)
        #expect(GalleryCheck.items(report, bytes: MapSubmission.maxBytes + 1, signature: .signedByYou).first { $0.id == "size" }?.state == .advice)
        #expect(GalleryCheck.ready(items) == (longest >= 5000))
        let checked = GalleryCheck.items(report, bytes: nil, signature: .checkedByBikar).first { $0.id == "signed" }
        #expect(checked?.state == .met && checked?.title == "Signed")
        #expect(GalleryCheck.items(nil, bytes: nil, signature: .unsigned).first { $0.id == "check" }?.state == .missing)
        let body = GalleryEmail.body(report: report, mapID: report.contentHash!.hex)
        #expect(body.contains(report.contentHash!.hex))
    }

    // MARK: Test rides

    @Test func optionsStayInRange() throws {
        let junk = Data(#"{"speed": 3, "bots": 99, "watts": 5000, "laps": 0, "startAt": 2, "kind": "nonsense"}"#.utf8)
        let o = try JSONDecoder().decode(TestRideOptions.self, from: junk)
        #expect(o.speed == 1)
        #expect(o.bots == TestRideOptions.maxBots)
        #expect(o.watts == TestRideOptions.wattsRange.upperBound)
        #expect(o.laps == 1)
        #expect(o.startAt == 0.95)
        #expect(o.kind == .justRide)
        #expect(TestRideOptions.nudged(200, step: 0.02) == 210)
        #expect(TestRideOptions.nudged(200, step: -0.02) == 190)
        #expect(TestRideOptions.nudged(TestRideOptions.wattsRange.lowerBound, step: -1) == TestRideOptions.wattsRange.lowerBound)
        var race = TestRideOptions()
        race.kind = .race
        race.laps = 3
        #expect(race.soloPlan.mode == .race && race.soloPlan.raceLaps == 3)
    }

    @Test func theBotsAreTheMapsCastOrBikarsOwn() throws {
        // Inferno Run, the example map that comes with the app, has a cast.
        let url = try #require(Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil)?
            .first { $0.lastPathComponent.hasPrefix("inferno-run") })
        let report = MapValidation.check(wad: try MapWad.read(contentsOf: url))
        let design = try #require(report.wadDesigns.first)
        #expect(!report.cast.isEmpty)
        let riders = TestRide.riders(design, count: 2)
        #expect(riders.map(\.name) == report.cast.prefix(2).map(\.name))
        #expect(TestRide.riders(design, count: 0).isEmpty)
        #expect(TestRide.maxBots(report.cast.count) == report.cast.count)

        let (_, plain) = try templateReport()
        let plainDesign = try #require(plain.wadDesigns.first)
        let own = TestRide.riders(plainDesign, count: 6)
        #expect(own.count == 6)
        #expect(own.map(\.id) == Array(RideSetup().opponentIDs.prefix(6)), "Bikar's own riders, in the default field's order")
        #expect(TestRide.riders(plainDesign, count: 12).count == 12, "all twelve")
        #expect(TestRideOptions().bots == 12)
    }

    @Test func aMapIsWrittenForRidingOnlyOnce() async throws {
        let (wad, report) = try templateReport()
        let id = try #require(report.contentHash?.hex)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-installs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await TestRide.writeInstalled(wad, id: id, into: folder)
        try await TestRide.writeInstalled(wad, id: id, into: folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names == [id])
        #expect(try MapWad.read(folder: folder.appendingPathComponent(id)).contentID == id)
    }
}
