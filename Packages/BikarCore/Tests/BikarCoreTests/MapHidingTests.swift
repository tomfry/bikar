import Foundation
import XCTest
@testable import BikarCore

/// Reporting and hiding maps (AGENTS.md, "Hidden maps"): the maintainers' hide list naming maps, signed so that
/// versions before it still take the list; `bikar hide --map`'s list; the report's email; and the text rules for the
/// cast and skins.
final class MapHidingTests: XCTestCase {
    private let mapA = String(repeating: "a1", count: 32)
    private let mapB = String(repeating: "b2", count: 32)
    private let rider = String(repeating: "cd", count: 32)
    private let issued = Date(timeIntervalSince1970: 1_800_000_000)

    /// A list as `bikar hide` makes it: a rider's entry and a map, from nothing.
    private func list(by key: Identity, maps: [String]) -> HideList {
        HideList(version: 0, issued: 0, entries: [], signature: "", maintainer: "")
            .next(adding: HideList.Entry(key: rider, action: .hideName, note: "spam"), maps: maps, at: issued, by: key)
    }

    // MARK: The list

    func testAHideListNamesMapsSignedApart() throws {
        let key = Identity.generate(bits: 0)
        let l = list(by: key, maps: [mapA])
        XCTAssertEqual(l.version, 1)
        XCTAssertTrue(l.isValid(trusting: [key.publicKey.hex]))
        XCTAssertTrue(l.mapsAreSigned)
        XCTAssertEqual(l.hiddenMaps, [mapA])
        XCTAssertTrue(l.isPlausible)

        // Its JSON carries the maps, and reads back the same.
        let json = JSONWire.encode(l)
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual(o["maps"] as? [String], [mapA])
        XCTAssertNotNil(o["mapsSignature"])
        // (All but the maintainer's note, which is theirs alone and never sent.)
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("spam"))
        var sent = l
        sent.entries[0].note = nil
        XCTAssertEqual(JSONWire.decode(HideList.self, json), sent)

        // Maps changed after signing aren't taken (the entries still are: their signature is their own).
        var added = l
        added.maps = [mapA, mapB]
        XCTAssertTrue(added.isValid(trusting: [key.publicKey.hex]))
        XCTAssertFalse(added.mapsAreSigned)
        XCTAssertEqual(added.hiddenMaps, [])
        // Nor moved to another list: the version and date are signed with them.
        var moved = l
        moved.version = 2
        moved.signature = key.sign(moved.signedBytes).hex
        XCTAssertTrue(moved.isValid(trusting: [key.publicKey.hex]))
        XCTAssertFalse(moved.mapsAreSigned)
        // Nor signed by someone else.
        var forged = l
        forged.mapsSignature = Identity.generate(bits: 0).sign(l.mapsSignedBytes).hex
        XCTAssertFalse(forged.mapsAreSigned)
        // Anything in `maps` that isn't a map ID is left out.
        var odd = l
        odd.maps = [mapA, "not-a-map", mapB.uppercased()]
        odd.sign(by: key)
        XCTAssertEqual(odd.hiddenMaps, [mapA])
        // A list without maps has neither field, so its JSON is what older versions write.
        let plain = HideList(version: 0, issued: 0, entries: [], signature: "", maintainer: "")
            .next(adding: HideList.Entry(key: rider, action: .bar), at: issued, by: key)
        let plainKeys = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONWire.encode(plain)) as? [String: Any]).keys
        XCTAssertEqual(Set(plainKeys), ["version", "issued", "entries", "signature", "maintainer"])
    }

    /// An older version (0.9.0's `HideList`, below) reads a list that names maps, ignores the maps, and finds the
    /// signature good: it takes the list.
    func testAnOlderVersionStillTakesAListThatNamesMaps() throws {
        let key = Identity.generate(bits: 0)
        let l = list(by: key, maps: [mapA, mapB])
        let old = try XCTUnwrap(JSONWire.decode(OldHideList.self, JSONWire.encode(l)))
        XCTAssertTrue(old.isValid(trusting: [key.publicKey.hex]))
        XCTAssertEqual(old.entries.map(\.key), [rider])
        XCTAssertEqual(old.signedBytes, l.signedBytes, "the signed message is unchanged")
    }

    /// A list written before maps could be named (by 0.9.0's `bikar hide`) is still read, checked and adopted.
    func testAnOlderFormatListIsStillAccepted() throws {
        let key = Identity.generate(bits: 0)
        var old = OldHideList(version: 3, issued: 1_790_000_000,
                              entries: [.init(key: rider, nameHash: "0011223344556677", action: .hideName, note: nil)],
                              signature: "", maintainer: key.publicKey.hex)
        old.signature = key.sign(old.signedBytes).hex
        let l = try XCTUnwrap(JSONWire.decode(HideList.self, JSONWire.encode(old)))
        XCTAssertNil(l.maps)
        XCTAssertTrue(l.isValid(trusting: [key.publicKey.hex]))
        XCTAssertTrue(l.isPlausible)
        XCTAssertEqual(l.hiddenMaps, [])
        var book = ModerationBook()
        XCTAssertTrue(book.adopt(l, trusting: [key.publicKey.hex]))
        XCTAssertTrue(book.hidesName(key: rider, name: "Anyone"))
        XCTAssertEqual(book.hiddenMaps, [])
    }

    func testTheBookAdoptsMapsAndAStrippedCopyNeverUndoesThem() throws {
        let key = Identity.generate(bits: 0)
        let trusted = [key.publicKey.hex]
        let full = list(by: key, maps: [mapA])
        // What a version before 2.3 passes on: the same list, without the fields it doesn't know.
        var stripped = full
        stripped.maps = nil
        stripped.mapsSignature = nil
        XCTAssertTrue(stripped.isValid(trusting: trusted))

        var book = ModerationBook()
        XCTAssertTrue(book.adopt(full, trusting: trusted))
        XCTAssertEqual(book.hiddenMaps, [mapA])
        XCTAssertFalse(book.adopt(stripped, trusting: trusted), "a copy without its maps doesn't replace the list")
        XCTAssertEqual(book.hiddenMaps, [mapA])
        XCTAssertFalse(book.adopt(full, trusting: trusted), "nor does the same list again")

        // The stripped copy first, then the whole list: the whole list wins.
        var other = ModerationBook()
        XCTAssertTrue(other.adopt(stripped, trusting: trusted))
        XCTAssertEqual(other.hiddenMaps, [])
        XCTAssertTrue(other.adopt(full, trusting: trusted))
        XCTAssertEqual(other.hiddenMaps, [mapA])

        // Kept from launch to launch.
        let again = try JSONDecoder().decode(ModerationBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(again.hiddenMaps, [mapA])

        // An older list never replaces a newer one, and nobody else's list is taken.
        let newer = full.next(maps: [mapB], at: issued.addingTimeInterval(60), by: key)
        XCTAssertTrue(book.adopt(newer, trusting: trusted))
        XCTAssertEqual(book.hiddenMaps, [mapA, mapB])
        XCTAssertFalse(book.adopt(full, trusting: trusted))
        let stranger = list(by: Identity.generate(bits: 0), maps: [mapB])
        var fresh = ModerationBook()
        XCTAssertFalse(fresh.adopt(stranger, trusting: trusted))
        if !ModerationBook.maintainerKeys.contains(key.publicKey.hex) {
            XCTAssertFalse(fresh.adopt(full), "only the maintainers' keys, by default")
        }
    }

    // MARK: `bikar hide`

    /// `bikar hide --map <id>` (Tools/bikar/main.swift) makes the next list with `HideList.next`: one version on, the
    /// map added once, the riders kept, both signatures good.
    func testBikarHideAddsAMapToTheNextList() throws {
        let key = Identity.generate(bits: 0)
        let trusted = [key.publicKey.hex]
        let v1 = HideList(version: 0, issued: 0, entries: [], signature: "", maintainer: "")
            .next(adding: HideList.Entry(key: rider, action: .hideName), at: issued, by: key)
        XCTAssertNil(v1.maps)
        let v2 = v1.next(maps: [mapA], at: issued.addingTimeInterval(10), by: key)
        XCTAssertEqual(v2.version, 2)
        XCTAssertEqual(v2.entries.map(\.key), [rider], "the riders are kept")
        XCTAssertEqual(v2.maps, [mapA])
        XCTAssertTrue(v2.isValid(trusting: trusted) && v2.mapsAreSigned)
        // The same map again stays once; a rider added later keeps the maps, signed again.
        let v3 = v2.next(maps: [mapA], at: issued.addingTimeInterval(20), by: key)
        XCTAssertEqual(v3.maps, [mapA])
        let other = String(repeating: "ef", count: 32)
        let v4 = v3.next(adding: HideList.Entry(key: other, action: .bar), at: issued.addingTimeInterval(30), by: key)
        XCTAssertEqual(v4.version, 4)
        XCTAssertEqual(v4.maps, [mapA])
        XCTAssertEqual(v4.entries.map(\.key), [rider, other])
        XCTAssertTrue(v4.isValid(trusting: trusted) && v4.mapsAreSigned)
        XCTAssertEqual(v4.issued, issued.addingTimeInterval(30).timeIntervalSince1970)
        // An entry for a key already on the list replaces it.
        let v5 = v4.next(adding: HideList.Entry(key: rider, action: .bar), at: issued.addingTimeInterval(40), by: key)
        XCTAssertEqual(v5.entries.filter { $0.key == rider }.map(\.action), [.bar])
        // A list with maps travels on the network like any: within its 8 KB, with room for a hundred maps.
        let many = v5.next(maps: (0..<100).map { String(format: "%064x", $0) }, at: issued.addingTimeInterval(50), by: key)
        XCTAssertLessThan(JSONWire.encode(many).count, 8 * 1024)
        XCTAssertEqual(many.hiddenMaps.count, 101)
    }

    // MARK: Reporting

    func testAReportIsAnEmailToSupportWithTheMapsDetails() throws {
        let url = try XCTUnwrap(MapReportMail.url(name: "Fire & Ice", author: "Ash", id: mapA, reason: .copied))
        XCTAssertEqual(url.scheme, "mailto")
        let c = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.path, "support@bikar.app")
        let items = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(Set(items.keys), ["subject", "body"], "the & in the name stays in the text")
        XCTAssertTrue(items["subject"]?.contains("Fire & Ice") ?? false)
        let body = try XCTUnwrap(items["body"])
        for part in ["Map: Fire & Ice", "By: Ash", "Map ID: \(mapA)", "Reason: Copied from elsewhere"] {
            XCTAssertTrue(body.contains(part), part)
        }
        XCTAssertEqual(MapReportReason.allCases.map(\.title), ["Offensive pictures or text", "Copied from elsewhere", "Broken"])
    }

    // MARK: Text rules for the cast and skins

    func testTheCastsLinesAndTheSkinsNamesGoThroughTheTextRules() {
        // Skins' names: the map-name rules.
        let (rude, issues) = MapSkin.read(Data(##"{"name":"Shit Kit","color":"#7a0c0c"}"##.utf8), id: "kit", textures: [])
        XCTAssertNil(rude)
        XCTAssertTrue(issues.contains { $0.isError && $0.message.contains("doesn't allow") }, "\(issues)")
        XCTAssertNil(MapSkin.read(Data(##"{"name":"Visit www.example.com","color":"#7a0c0c"}"##.utf8), id: "kit", textures: []).0)
        XCTAssertNotNil(MapSkin.read(Data(##"{"name":"Ember Host","color":"#7a0c0c"}"##.utf8), id: "kit", textures: []).0)

        // The cast: names, bios, lines and emoji.
        func castErrors(_ rider: String) -> [MapIssue] {
            MapCastRider.read(Data(#"{"riders":[{"id":"a1","specialty":"climber","personality":"deadpan",\#(rider)}]}"#.utf8), skins: []).1.filter(\.isError)
        }
        XCTAssertTrue(castErrors(#""name":"Ash","emoji":"🔥""#).isEmpty)
        XCTAssertFalse(castErrors(#""name":"Big Dick","emoji":"🔥""#).isEmpty, "a rider's name")
        XCTAssertFalse(castErrors(#""name":"Ash","emoji":"🔥","bio":"Rides like a twat.""#).isEmpty, "a bio")
        XCTAssertFalse(castErrors(#""name":"Ash","emoji":"🖕""#).isEmpty, "a rude emoji")
        XCTAssertFalse(castErrors(#""name":"Ash","emoji":"🔥","lines":{"attack":["Eat shit, {user}."]}"#).isEmpty, "a line")

        // Lines: the gaps closed here, and good lines still pass.
        XCTAssertNotNil(MapCastRider.lineProblem("Go fu{gap}ck yourself"), "a word split by a placeholder")
        XCTAssertNotNil(MapCastRider.lineProblem("f u c k off, {user}"), "a word spelt out")
        XCTAssertNotNil(MapCastRider.lineProblem("You s h i t"), "a word spelt out at the end")
        XCTAssertNotNil(MapCastRider.lineProblem("See bikar.example.org"), "a link")
        for good in ["Heat rising, {user}.", "A to B in {gap}.", "{gap} back. I see you.", "Up the {grade}% ramp, {len} to go.",
                     "Shift up a gear, {user}: it's flat for {left}.", "I am a b c rider."] {
            XCTAssertNil(MapCastRider.lineProblem(good), good)
        }
        XCTAssertNil(MapText.problem("A blurb with a T junction and an S bend.", .blurb))
    }
}

/// `HideList` as 0.9.0 has it: no maps, the same signed message.
private struct OldHideList: Codable {
    struct Entry: Codable {
        enum Action: String, Codable { case hideName, bar }
        var key: String
        var nameHash: String?
        var action: Action
        var note: String?
    }
    var version: Int
    var issued: Double
    var entries: [Entry]
    var signature: String
    var maintainer: String

    var signedBytes: Data {
        var s = "bikar-hidelist|\(version)|\(Int(issued))"
        for e in entries { s += "|\(e.key):\(e.nameHash ?? ""):\(e.action.rawValue)" }
        return Data(s.utf8)
    }

    func isValid(trusting keys: [String]) -> Bool {
        guard issued.isFinite, abs(issued) < 1e15 else { return false }
        guard keys.contains(maintainer), let key = Data(hex: maintainer), let sig = Data(hex: signature) else { return false }
        return Identity.verify(sig, signedBytes, key: key)
    }
}
