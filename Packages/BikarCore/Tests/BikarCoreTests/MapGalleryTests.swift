#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// bikar.app's map gallery (docs/map-gallery.md): gallery.json's signed index and its separately signed ratings, the
/// entries `bikar gallery add` makes from a map, browsing, author pages, and what "Submit to gallery" sends. Every key
/// here is a throwaway, made for the test.
final class MapGalleryTests: XCTestCase {
    private let maintainer = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
    private let stranger = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
    private let curatorKey = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
    private let tally = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
    private var keys: [String] { [maintainer.publicKey.hex] }

    // MARK: Maps to list

    /// The template map at `scale` times its size: 2.8 km a lap at 1, about 5.6 km at 2. Signed by `signers`.
    private func map(_ id: String, scale: Double = 2, version: Int = 1, name: String? = nil, author: Identity? = nil,
                     signers: [Identity] = []) throws -> MapWad {
        let points: [SIMD2<Double>] = (0..<12).map { k in
            let a = Double(k) / 12 * 2 * .pi
            return SIMD2((520 * scale * cos(a)).rounded(), (340 * scale * sin(a)).rounded())
        }
        let box = MapFile.Box(origin: SIMD2(-1000 * scale, -1000 * scale), size: 2000 * scale)
        let title = name ?? id.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        var route = MapFile.Route(id: "loop", name: title, points: points, legs: [MapFile.Leg(length: 1000, grade: 0)])
        var file = MapFile(format: MapWad.format, id: id, name: title, author: MapFile.Author(name: "Ash", key: author?.publicKey.hex),
                           world: MapFile.World(box: box), routes: [route])
        let drawn = RouteDesign(file: file, route: route).polyline().cum.last ?? 0
        let lap = (drawn * box.size / 10).rounded() * 10
        route.legs = [MapFile.Leg(length: 600, grade: 0), MapFile.Leg(length: 500, grade: 5, name: "The Climb"), MapFile.Leg(length: 200, grade: 0),
                      MapFile.Leg(length: 500, grade: -5), MapFile.Leg(length: 250, grade: 0, name: "The Sprint", kind: "sprint"),
                      MapFile.Leg(length: lap - 2050, grade: 0)]
        file.routes = [route]
        file.version = version
        file.blurb = "A loop with a climb and a sprint."
        file.license = "CC-BY-4.0"
        file.world.regions = [MapFile.Region(name: "Countryside", biome: "village", centre: .zero, radius: 1500 * scale)]
        var wad = MapWad(files: [MapWad.mapEntry: file.json.prettyData, "preview.png": Self.png])
        for s in signers { wad = wad.countersigned(by: s) }
        return wad
    }

    /// The smallest PNG header a preview needs (64 × 64).
    private static let png: Data = {
        var d = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
        d += Data([0, 0, 0, 64, 0, 0, 0, 64, 8, 6, 0, 0, 0])
        return d
    }()

    private func entry(_ wad: MapWad, added: Double = 1_763_000_000, tags: [MapGallery.Tag]? = nil,
                       curators: [MapGallery.Curator] = []) throws -> MapGallery.Entry {
        let report = MapValidation.check(wad: wad)
        XCTAssertTrue(report.ok, "\(report.errors)")
        let url = URL(string: "https://www.bikar.app/hubfs/bikar/downloads/\(report.file!.id)-\(report.file!.version).bikarwad")!
        return try MapGallery.Entry.make(report: report, bytes: wad.zipped().count, urls: [url], preview: nil, tags: tags,
                                         added: Date(timeIntervalSince1970: added), maintainerKeys: keys, curators: curators)
    }

    private func document(_ entries: [MapGallery.Entry], curators: [MapGallery.Curator] = [], tallies: [String] = []) -> [String: JSONValue] {
        var doc = MapGallery.emptyDocument()
        doc["maps"] = .array(entries.map(\.json))
        doc["curators"] = .array(curators.map(\.json))
        doc["tallies"] = .array(tallies.map { .string($0) })
        return doc
    }

    private func data(_ doc: [String: JSONValue]) -> Data { JSONValue.object(doc).prettyData }

    // MARK: The listing rules

    func testAMapNeedsARouteOfFiveKilometres() throws {
        XCTAssertNil(MapGallery.listingProblem(lapLengths: [5_000]))
        XCTAssertNil(MapGallery.listingProblem(lapLengths: [2_100, 8_100]), "a short crit is fine beside a long route")
        XCTAssertNotNil(MapGallery.listingProblem(lapLengths: [4_900, 2_100]))
        XCTAssertNotNil(MapGallery.listingProblem(lapLengths: []))

        let short = try map("short-loop", scale: 1, signers: [maintainer])
        XCTAssertThrowsError(try entry(short)) { XCTAssertTrue("\($0)".contains("5 km"), "\($0)") }
    }

    func testCheckedCommunityOrNotListed() throws {
        // Signed by a maintainer: checked.
        let checked = try entry(try map("ember-loop", author: curatorKey, signers: [curatorKey, maintainer]))
        XCTAssertEqual(checked.status, .checked)
        XCTAssertNil(checked.reviewer)
        XCTAssertEqual(checked.author.key, curatorKey.publicKey.hex, "the author's key, from their own signature")

        // Countersigned by a curator the maintainer vouches for: community, with who reviewed it.
        let cert = MapGallery.Curator.signed(key: curatorKey.publicKey.hex, name: "Ash", by: maintainer)
        let community = try entry(try map("cinder-loop", signers: [curatorKey]), curators: [cert])
        XCTAssertEqual(community.status, .community)
        XCTAssertEqual(community.reviewer, curatorKey.publicKey.hex)

        // A curator the maintainer doesn't vouch for, or nobody: not listed.
        let forged = MapGallery.Curator.signed(key: curatorKey.publicKey.hex, name: "Ash", by: stranger)
        XCTAssertFalse(forged.isValid(trusting: keys))
        XCTAssertThrowsError(try entry(try map("cinder-loop", signers: [curatorKey])))
        XCTAssertThrowsError(try entry(try map("cinder-loop")))
    }

    func testAnEntryCarriesTheRoutesTheirProfileAndTheirBanners() throws {
        let e = try entry(try map("ember-loop", signers: [maintainer]))
        XCTAssertEqual(e.slug, "ember-loop")
        XCTAssertEqual(e.routes.count, 1)
        let r = try XCTUnwrap(e.routes.first)
        XCTAssertGreaterThan(r.length, 5_000)
        XCTAssertEqual(r.climb, 25, accuracy: 3, "500 m at 5%")
        XCTAssertEqual(r.profile.count, MapGallery.Entry.profilePoints)
        XCTAssertEqual(e.koms, ["The Climb"])
        XCTAssertEqual(e.sprints, ["The Sprint"])
        XCTAssertEqual(e.tags, [.flat], "25 m in 5.6 km is flat; a made-up village isn't fantasy, nor a real place")
        XCTAssertEqual(try entry(try map("ember-loop", signers: [maintainer]), tags: [.fantasy, .crit]).tags, [.fantasy, .crit])
    }

    // MARK: The signed index

    func testTheIndexReadsBackAsSigned() throws {
        let a = try entry(try map("ember-loop", signers: [maintainer]))
        let signed = MapGallery.published(document([a]), by: maintainer, at: Date(timeIntervalSince1970: 1_763_136_000))
        let g = try MapGallery.read(data(signed), trusting: keys)
        XCTAssertEqual(g.serial, 1)
        XCTAssertEqual(g.issued, 1_763_136_000)
        XCTAssertEqual(g.maps, [a])
        XCTAssertEqual(g.maintainer, maintainer.publicKey.hex)
        XCTAssertEqual(g.problems, [])
        // Laid out any way at all (canonical, pretty), it's the same signature.
        XCTAssertNoThrow(try MapGallery.read(JSONValue.object(signed).canonicalData, trusting: keys))
        // Published again: one serial up.
        XCTAssertEqual(try MapGallery.read(data(MapGallery.published(signed, by: maintainer)), trusting: keys).serial, 2)
    }

    func testAChangedOrUntrustedIndexIsRefused() throws {
        let a = try entry(try map("ember-loop", signers: [maintainer]))
        var signed = MapGallery.published(document([a]), by: maintainer)

        XCTAssertThrowsError(try MapGallery.read(data(signed), trusting: [stranger.publicKey.hex]), "a key this build doesn't trust")
        XCTAssertThrowsError(try MapGallery.read(data(MapGallery.published(document([a]), by: stranger)), trusting: keys))
        XCTAssertThrowsError(try MapGallery.read(data(document([a])), trusting: keys), "never signed")

        // Someone with the host's password moves a download to their own server: the signature no longer checks out.
        var moved = a
        moved.urls = [URL(string: "https://evil.example/ember.bikarwad")!]
        var tampered = signed
        tampered["maps"] = .array([moved.json])
        XCTAssertThrowsError(try MapGallery.read(data(tampered), trusting: keys))
        // …or lowers the serial to put an old file back: also part of what's signed.
        signed["serial"] = .number(0)
        XCTAssertThrowsError(try MapGallery.read(data(signed), trusting: keys))

        XCTAssertThrowsError(try MapGallery.read(Data("not json".utf8), trusting: keys))
        var wrongVersion = MapGallery.published(document([a]), by: maintainer)
        wrongVersion["version"] = .number(2)
        XCTAssertThrowsError(try MapGallery.read(data(MapGallery.signed(wrongVersion, by: maintainer)), trusting: keys))
    }

    func testFieldsANewerVersionAddsAreSignedAndIgnored() throws {
        var e = try entry(try map("ember-loop", signers: [maintainer])).json
        if case .object(var o) = e {
            o["videos"] = .array([.string("https://www.bikar.app/v.mp4")])
            o["tags"] = .array([.string("climbing"), .string("gravel")])
            e = .object(o)
        }
        var doc = document([])
        doc["maps"] = .array([e])
        doc["featured"] = .string("ember-loop")
        let g = try MapGallery.read(data(MapGallery.published(doc, by: maintainer)), trusting: keys)
        XCTAssertEqual(g.maps.count, 1)
        XCTAssertEqual(g.maps[0].tags, [.climbing], "a tag this version doesn't know is skipped")
    }

    func testAnEntryThatDoesntMakeSenseIsLeftOutAndTheRestRead() throws {
        let good = try entry(try map("ember-loop", signers: [maintainer]))
        var noLink = try entry(try map("cinder-loop", signers: [maintainer]))
        noLink.urls = []
        var doc = document([good])
        doc["maps"] = .array([good.json, noLink.json, .object(["id": .string("nope")]), good.json])
        let g = try MapGallery.read(data(MapGallery.published(doc, by: maintainer)), trusting: keys)
        XCTAssertEqual(g.maps.map(\.id), [good.id])
        XCTAssertEqual(g.problems.count, 3, "\(g.problems)")
    }

    func testCuratorsCertificates() throws {
        let cert = MapGallery.Curator.signed(key: curatorKey.publicKey.hex, name: "Ash", by: maintainer)
        let forged = MapGallery.Curator.signed(key: stranger.publicKey.hex, name: "Mallory", by: stranger)
        var renamed = cert
        renamed.name = "Someone Else"
        let g = try MapGallery.read(data(MapGallery.published(document([], curators: [cert, forged, renamed]), by: maintainer)), trusting: keys)
        XCTAssertEqual(g.curators, [cert])
        XCTAssertEqual(g.curator(curatorKey.publicKey.hex)?.name, "Ash")
        XCTAssertEqual(g.problems.count, 2)
    }

    // MARK: Ratings

    private func ratings(_ maps: [String: GalleryRatings.Map], by key: Identity, issued: Double = 1_763_100_000) -> GalleryRatings {
        GalleryRatings(issued: issued, maps: maps).signed(by: key)
    }

    func testRatingsAreSignedOnTheirOwnByAMaintainerOrATally() throws {
        let a = try entry(try map("ember-loop", signers: [maintainer]))
        let summary = GalleryRatings.Map(mean: 4.31, score: 4.05, count: 21, weight: 15.2, stars: [0, 1, 2, 8, 10], rides: 140,
                                         routes: ["loop": .init(mean: 4.4, count: 15, weight: 11.5)])
        var doc = MapGallery.published(document([a], tallies: [tally.publicKey.hex]), by: maintainer)

        // A tally node writes its part later: the index's signature still holds, and the part is taken.
        doc["ratings"] = ratings([a.id: summary], by: tally).json
        var g = try MapGallery.read(data(doc), trusting: keys)
        XCTAssertEqual(g.ratings?.maps[a.id], summary)
        XCTAssertEqual(g.ratings?.by, tally.publicKey.hex)

        // A maintainer may sign it too.
        doc["ratings"] = ratings([a.id: summary], by: maintainer).json
        XCTAssertNotNil(try MapGallery.read(data(doc), trusting: keys).ratings)

        // Anyone else's is left out, and so is one changed after signing; the index still reads.
        doc["ratings"] = ratings([a.id: summary], by: stranger).json
        g = try MapGallery.read(data(doc), trusting: keys)
        XCTAssertNil(g.ratings)
        XCTAssertEqual(g.maps.count, 1)
        var inflated = ratings([a.id: summary], by: tally)
        inflated.maps[a.id]?.mean = 5
        doc["ratings"] = inflated.json
        XCTAssertNil(try MapGallery.read(data(doc), trusting: keys).ratings)
    }

    func testRatingsReadOverWhatWasSignedIncludingNewFields() throws {
        let id = String(repeating: "ab", count: 32)
        var part = ratings([id: .init(mean: 4, score: 3.6, count: 3, weight: 2.5, stars: [0, 0, 1, 1, 1], rides: 9)], by: tally).json
        // A newer tally adds a field and signs over it: this version keeps the signature, and ignores the field.
        if case .object(var o) = part {
            o["window"] = .number(90)
            o["signature"] = nil
            let signed = Data(GalleryRatings.signedPrefix.utf8) + JSONValue.object(o).canonicalData
            o["signature"] = .string(tally.sign(signed).hex)
            part = .object(o)
        }
        let r = try GalleryRatings(json: part)
        XCTAssertTrue(r.isValid(trusting: [tally.publicKey.hex]))
        XCTAssertEqual(r.maps[id]?.weight, 2.5)
    }

    /// The ratings are read before their signature is checked, so a number no count could be mustn't stop the app.
    func testRatingsWithImpossibleCountsAreLeftOut() throws {
        let a = try entry(try map("ember-loop", signers: [maintainer]))
        var doc = MapGallery.published(document([a], tallies: [tally.publicKey.hex]), by: maintainer)
        var part = ratings([a.id: .init(mean: 4, score: 3.6, count: 3, weight: 2.5, stars: [0, 0, 1, 1, 1], rides: 9)], by: tally).json
        if case .object(var o) = part {
            o["maps"] = .object([a.id: .object(["count": .number(1e300), "rides": .number(-1e300), "mean": .number(4)])])
            part = .object(o)
        }
        doc["ratings"] = part
        let g = try MapGallery.read(data(doc), trusting: keys)
        XCTAssertNil(g.ratings)
        XCTAssertTrue(g.problems.contains { $0.hasPrefix("ratings") })
        XCTAssertEqual(try GalleryRatings(json: part).maps[a.id]?.count, 1_000_000_000)
        XCTAssertEqual(try GalleryRatings(json: part).maps[a.id]?.rides, 0)
    }

    // MARK: Browsing

    private func gallery() throws -> MapGallery {
        let author = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
        let ember = try entry(try map("ember-loop", name: "Ember Loop", author: author, signers: [author, maintainer]), added: 1_000, tags: [.climbing, .fantasy])
        let cote = try entry(try map("cote-de-cafe", name: "Côte de Café", signers: [maintainer]), added: 3_000, tags: [.realPlace])
        let flats = try entry(try map("salt-flats", name: "Salt Flats", author: author, signers: [author, maintainer]), added: 2_000, tags: [.flat, .crit])
        var doc = MapGallery.published(document([ember, cote, flats], tallies: [tally.publicKey.hex]), by: maintainer)
        doc["ratings"] = ratings([
            ember.id: .init(mean: 4.6, score: 4.2, count: 12, weight: 9, stars: [0, 0, 1, 3, 8], rides: 30),
            flats.id: .init(mean: 3.9, score: 3.7, count: 40, weight: 30, stars: [1, 2, 8, 15, 14], rides: 300),
        ], by: tally).json
        return try MapGallery.read(data(doc), trusting: keys)
    }

    func testBrowsingByTagSearchAndSort() throws {
        let g = try gallery()
        XCTAssertEqual(g.browse(sort: .rating).map(\.name), ["Ember Loop", "Salt Flats", "Côte de Café"], "unrated counts as the prior, 3")
        XCTAssertEqual(g.browse(sort: .newest).map(\.name), ["Côte de Café", "Salt Flats", "Ember Loop"])
        XCTAssertEqual(g.browse(sort: .mostRidden).map(\.name), ["Salt Flats", "Ember Loop", "Côte de Café"])
        XCTAssertEqual(g.browse(tag: .fantasy).map(\.name), ["Ember Loop"])
        XCTAssertEqual(g.browse(tag: .crit).map(\.name), ["Salt Flats"])
        XCTAssertEqual(g.browse(search: "cote cafe").map(\.name), ["Côte de Café"], "accents and case don't matter")
        XCTAssertEqual(g.browse(search: "EMBER ash").map(\.name), ["Ember Loop"], "every word, in the name or the author")
        XCTAssertEqual(g.browse(search: "ash").count, 3)
        XCTAssertEqual(g.browse(search: "zzz"), [])
        // Hidden maps (the rider's, the maintainers' list) are never shown.
        let ember = try XCTUnwrap(g.maps.first { $0.name == "Ember Loop" })
        XCTAssertFalse(g.browse(hidden: [ember.id]).contains(ember))
        // The phone's own tally can stand in for the summary.
        XCTAssertEqual(g.browse(sort: .rating, rating: { $0 == ember.id ? .init(mean: 1, score: 1, count: 50, weight: 50, stars: [50, 0, 0, 0, 0], rides: 50) : nil })
            .last?.name, "Ember Loop")
    }

    func testAuthorPagesGoByKeyOrByName() throws {
        let g = try gallery()
        let ember = try XCTUnwrap(g.maps.first { $0.name == "Ember Loop" })
        XCTAssertEqual(g.maps(by: ember.author).map(\.name), ["Salt Flats", "Ember Loop"], "both signed with the same key, newest first")
        let cote = try XCTUnwrap(g.maps.first { $0.name == "Côte de Café" })
        XCTAssertNil(cote.author.key)
        XCTAssertEqual(g.maps(by: cote.author).map(\.name), ["Côte de Café"], "an unsigned author by name alone, never with a signed Ash")
    }

    // MARK: Submitting

    func testWhatSubmittingNeeds() throws {
        let short = MapValidation.check(wad: try map("short-loop", scale: 1))
        XCTAssertEqual(MapSubmission.problems(report: short, bytes: 10_000).count, 1, "under 5 km")
        let long = MapValidation.check(wad: try map("ember-loop"))
        XCTAssertEqual(MapSubmission.problems(report: long, bytes: 10_000), [])
        XCTAssertEqual(MapSubmission.problems(report: long, bytes: MapSubmission.maxBytes + 1).count, 1, "too big for the function")
    }

    func testTheSubmissionsBodyAndReplies() throws {
        let file = Data((0..<1000).map { UInt8($0 & 0xFF) })
        let body = MapSubmission.body(file: file, id: String(repeating: "0", count: 64), name: "Ember Loop", author: "Ash", version: 2,
                                      note: "  First map!\u{0007} Thanks \n", app: "0.9.3 (7)")
        guard case .object(let o) = try JSONValue.parse(body) else { return XCTFail() }
        XCTAssertEqual(o["file"], .string(file.base64EncodedString()))
        XCTAssertEqual(o["note"], .string("First map! Thanks"))
        XCTAssertEqual(o["bytes"], .number(1000))
        XCTAssertEqual(MapSubmission.cleanNote(String(repeating: "a", count: 900)).count, MapSubmission.maxNote)

        XCTAssertEqual(try MapSubmission.read(status: 200, body: Data(#"{"status":"queued","ticket":"20261114-ab12"}"#.utf8)).get(),
                       MapSubmission.Receipt(ticket: "20261114-ab12", already: false))
        XCTAssertEqual(try MapSubmission.read(status: 200, body: Data(#"{"status":"already","ticket":"t"}"#.utf8)).get().already, true)
        for (status, email) in [(413, true), (429, true), (400, false), (500, true), (200, true)] {
            guard case .failure(let f) = MapSubmission.read(status: status, body: Data(#"{"from":"helper","message":"No."}"#.utf8)) else {
                return XCTFail("\(status) isn't a receipt")
            }
            XCTAssertEqual(f.tryEmail, email, "\(status)")
        }
    }
}
