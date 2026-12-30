import Foundation
import XCTest
@testable import BikarCore

/// Tally records: their subjects, their bodies, the slots a device fetches, and whose a device believes.
final class TallyMsgTests: XCTestCase {
    private typealias F = LedgerFixtures

    // MARK: Days

    func testDaysAreNamedAsTheCalendarNamesThem() {
        XCTAssertEqual(LedgerDay.name(0), "1970-01-01")
        XCTAssertEqual(LedgerDay.name(11_016), "2000-02-29")
        XCTAssertEqual(LedgerDay.name(20_771), "2026-11-14")
        XCTAssertEqual(LedgerDay.parse("2026-11-14"), 20_771)
        XCTAssertEqual(LedgerDay.of(1_763_164_800), LedgerDay.parse("2025-11-15"))
        for d in stride(from: -800, to: 80_000, by: 37) { XCTAssertEqual(LedgerDay.parse(LedgerDay.name(d)), d) }
        for bad in ["2026-02-30", "2026-13-01", "2026-1-01", "26-11-14", "2026-11-14 ", "２０２６-11-14", ""] {
            XCTAssertNil(LedgerDay.parse(bad), bad)
        }
    }

    // MARK: Subjects

    func testSubjectsReadBackAsTheyAreWritten() {
        let key = F.id().publicKey
        let all: [TallySubject] = [
            .course(map: "london", course: "city", version: F.version), .course(map: F.mapFile, course: "inferno-run", version: F.version),
            .map("velora"), .map(F.mapFile), .rider(key: key), .day(20_771), .attest(day: 20_771, of: key),
        ]
        for s in all { XCTAssertEqual(TallySubject(s.description), s, s.description) }
        XCTAssertEqual(TallySubject.day(20_771).description, "day:2026-11-14")
        XCTAssertEqual(TallySubject.rider(key: key).description, "rider:\(key.hex.prefix(16))")
        XCTAssertEqual(TallySubject.course(map: "london", course: "city", version: F.version).description, "course:london:city:\(F.version)")
        for bad in ["course:london:city", "course:London:city:\(F.version)", "map:", "rider:XYZ", "rider:\(key.hex)", "day:yesterday",
                    "attest:2026-11-14", "map:london:extra", "", "tally"] {
            XCTAssertNil(TallySubject(bad), bad)
        }
    }

    // MARK: Bodies

    private var samples: [TallyMsg] {
        [
            .course(CourseTally(map: F.mapFile, course: String(repeating: "c", count: 40), version: F.version, riders: 123_456.78, keys: 150_000,
                                rides: 2_000_000, laps: 9_000_000, metres: 2_000_000_000, riders30: 9_999.99,
                                days: (0..<14).map { DayRiders(day: 20_771 - $0, riders: 1_234.56) }, issued: 1_794_700_800)),
            .map(MapTally(map: F.mapFile, courses: 4, riders: 12.5, keys: 14, rides: 40, laps: 90, metres: 400_000, riders30: 3.25,
                          ratings: RatingFigures(mean: 4.21, score: 3.9, count: 12, weight: 8.5, stars: [0, 1, 2, 4, 5], rides: 30), issued: 1_794_700_800)),
            .map(MapTally(map: "london", courses: 5, riders: 1, keys: 1, rides: 1, laps: 1, metres: 1, riders30: 1, issued: 1)),
            .rider(RiderTally(rider: F.version, races: 12, wins: 3, podiums: 5, issued: 1_794_700_800)),
            .day(DayTally(day: 20_771, prev: "00112233aabbccdd", root: String(repeating: "ab", count: 32), records: 12_345,
                          totals: String(repeating: "cd", count: 32), tallies: 3_000, issued: 1_794_700_800)),
            .day(DayTally(day: 20_771, prev: nil, root: String(repeating: "ab", count: 32), records: 0, totals: String(repeating: "cd", count: 32),
                          tallies: 0, issued: 1)),
            .attest(AttestTally(day: 20_771, signer: F.version, of: "00112233aabbccdd", agrees: true, root: String(repeating: "ab", count: 32),
                                records: 12_345, totals: String(repeating: "cd", count: 32), issued: 1_794_700_800)),
        ]
    }

    func testEveryKindReadsBackAndIsSmall() throws {
        for m in samples {
            let body = m.encoded()
            XCTAssertEqual(TallyMsg(body), m, String(decoding: body, as: UTF8.self))
            XCTAssertNotNil(LedgerRules.subject(topic: 10, body: body, writer: F.id().publicKey))
            let raw = F.signed(m, by: F.id())
            XCTAssertLessThan(raw.count, 1_000, "a record, signed, well under a kilobyte: \(m.subject)")
        }
        // Sorted keys: the same totals are the same bytes.
        let body = String(decoding: samples[3].encoded(), as: UTF8.self)
        XCTAssertEqual(body, #"{"issued":1794700800,"podiums":5,"races":12,"subject":"rider:0123456789abcdef","wins":3}"#)
    }

    func testABodyMissingAFigureOrOutOfReasonIsRefused() {
        let bad = [
            #"{"subject":"rider:0123456789abcdef","races":1,"wins":0}"#,
            #"{"subject":"rider:0123456789abcdef","races":-1,"wins":0,"podiums":0,"issued":1}"#,
            #"{"subject":"course:london:city:0123456789abcdef","riders":-2,"keys":1,"rides":1,"laps":1,"metres":1,"riders30":0,"days":[],"issued":1}"#,
            #"{"subject":"day:2026-11-14","root":"ab","records":1,"totals":"cd","tallies":1,"issued":1}"#,
            #"{"subject":"map:london","courses":1,"riders":1,"keys":1,"rides":1,"laps":1,"metres":1,"riders30":1,"issued":1,"ratings":{"mean":9,"score":1,"count":1,"weight":1,"stars":[1,0,0,0,0],"rides":1}}"#,
        ]
        for s in bad { XCTAssertNil(TallyMsg(Data(s.utf8)), s) }
    }

    // MARK: Trust

    func testOnlyTrustedKeysTalliesCount() throws {
        let maintainer = F.id(), volunteer = F.id(), stranger = F.id()
        let trust = TallyTrust(maintainers: [maintainer.publicKey.hex], tallies: [volunteer.publicKey.hex.uppercased(), "not a key"])
        XCTAssertEqual(trust.keys.count, 2)
        let m = samples[3]
        XCTAssertEqual(try XCTUnwrap(trust.open(F.signed(m, by: maintainer))).msg, m)
        XCTAssertEqual(try XCTUnwrap(trust.open(F.signed(m, by: volunteer))).writer, volunteer.publicKey)
        XCTAssertNil(trust.open(F.signed(m, by: stranger)), "anyone can write one; nobody believes it")
        var forged = F.signed(m, by: volunteer)
        forged[forged.count - 3] ^= 4
        XCTAssertNil(trust.open(forged))
        XCTAssertNil(trust.open(F.signed(.ridden, F.ridden(), by: maintainer)), "not a tally")
        XCTAssertNil(TallyTrust(maintainers: [], tallies: []).open(F.signed(m, by: maintainer)))
        XCTAssertEqual(TallyTrust().keys.map(\.hex), ModerationBook.maintainerKeys, "the maintainers' keys by default")
    }

    func testTheGallerysTallyKeysAreTrusted() throws {
        let maintainer = Identity.generate(bits: 8), volunteer = F.id()
        var doc = MapGallery.emptyDocument()
        doc["tallies"] = .array([.string(volunteer.publicKey.hex)])
        let signed = MapGallery.signed(doc, by: maintainer)
        let gallery = try MapGallery.read(JSONValue.object(signed).canonicalData, trusting: [maintainer.publicKey.hex])
        let trust = TallyTrust(gallery: gallery, maintainers: [maintainer.publicKey.hex])
        XCTAssert(trust.trusts(volunteer.publicKey))
        XCTAssert(trust.trusts(maintainer.publicKey))
        XCTAssertFalse(TallyTrust(gallery: nil, maintainers: [maintainer.publicKey.hex]).trusts(volunteer.publicKey))
    }

    func testADeviceFetchesTheTrustedKeysSlotsForWhatItShows() {
        let a = F.id(), b = F.id()
        let trust = TallyTrust(maintainers: [a.publicKey.hex], tallies: [b.publicKey.hex])
        let subject = TallySubject.course(map: "london", course: "city", version: F.version)
        let slots = trust.slots(subject)
        XCTAssertEqual(Set(slots), Set([a, b].map { MeshNode.slot(writer: $0.publicKey, topic: 10, subject: Data(subject.description.utf8)) }))
        // The slot a tally server's record fills is one of them.
        let record = try? XCTUnwrap(LedgerRecord.open(F.signed(.course(CourseTally(map: "london", course: "city", version: F.version, issued: 1)), by: b)))
        XCTAssert(slots.contains(record?.slot.data ?? Data()))
    }

    // MARK: The book

    func testTheBookKeepsTheNewestAndKnowsWhenADayIsChecked() throws {
        let a = F.id(), b = F.id(), stranger = F.id()
        let trust = TallyTrust(maintainers: [a.publicKey.hex], tallies: [b.publicKey.hex])
        var book = TallyBook()
        let subject = TallySubject.rider(F.version)
        func rider(_ wins: Int, issued: Int) -> TallyMsg { .rider(RiderTally(rider: F.version, races: 9, wins: wins, podiums: wins, issued: issued)) }
        XCTAssert(book.take(raw: F.signed(rider(1, issued: 100), by: a, at: 1_000), trust: trust))
        XCTAssert(book.take(raw: F.signed(rider(2, issued: 200), by: a, at: 2_000), trust: trust))
        XCTAssertFalse(book.take(raw: F.signed(rider(0, issued: 50), by: a, at: 500), trust: trust), "older from the same key")
        XCTAssertFalse(book.take(raw: F.signed(rider(9, issued: 900), by: stranger), trust: trust))
        XCTAssert(book.take(raw: F.signed(rider(3, issued: 150), by: b, at: 3_000), trust: trust))
        XCTAssertEqual(book.count, 2)
        guard case .rider(let r) = book.latest(subject)?.msg else { return XCTFail("no rider record") }
        XCTAssertEqual(r.wins, 2, "the one counting up to the latest moment")

        // A day, and another key's check of it.
        let dayRaw = F.signed(.day(DayTally(day: 20_771, prev: nil, root: String(repeating: "ab", count: 32), records: 3,
                                           totals: String(repeating: "cd", count: 32), tallies: 1, issued: 1)), by: a)
        book.take(raw: dayRaw, trust: trust)
        XCTAssertFalse(book.isChecked(day: 20_771))
        func attest(_ by: Identity, of id: Data, agrees: Bool, at: Double) -> Data {
            F.signed(.attest(AttestTally(day: 20_771, signer: String(a.publicKey.hex.prefix(16)), of: id.hex, agrees: agrees,
                                         root: String(repeating: "ab", count: 32), records: 3, totals: String(repeating: "cd", count: 32), issued: 1)),
                     by: by, at: at)
        }
        book.take(raw: attest(a, of: GossipStore.id(of: dayRaw), agrees: true, at: 4_000), trust: trust)
        XCTAssertFalse(book.isChecked(day: 20_771), "a key can't check its own day")
        book.take(raw: attest(b, of: Data(repeating: 1, count: 8), agrees: true, at: 5_000), trust: trust)
        XCTAssertFalse(book.isChecked(day: 20_771), "a check of another record")
        book.take(raw: attest(b, of: GossipStore.id(of: dayRaw), agrees: false, at: 6_000), trust: trust)
        XCTAssertFalse(book.isChecked(day: 20_771), "a check that disagrees")
        book.take(raw: attest(b, of: GossipStore.id(of: dayRaw), agrees: true, at: 7_000), trust: trust)
        XCTAssert(book.isChecked(day: 20_771))

        let back = TallyBook(book.encoded(), trust: trust)
        XCTAssertEqual(back.count, book.count)
        XCTAssert(back.isChecked(day: 20_771))
        XCTAssertEqual(TallyBook(book.encoded(), trust: TallyTrust(maintainers: [a.publicKey.hex])).count, 3, "only what the trust believes")
        book.keep(trusted: TallyTrust(maintainers: [b.publicKey.hex]))
        XCTAssert(book.records.allSatisfy { $0.writer == b.publicKey })
    }
}
