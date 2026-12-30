import Foundation
import XCTest
@testable import BikarCore

/// What a tally server signs and when (docs/ledger.md): the day before at 00:15, chained to its last day; others'
/// days checked and attested; nothing from a key nobody trusts. And what a ledger's survey and `ridden.json` make of it.
final class TallyDutyTests: XCTestCase {
    private typealias F = LedgerFixtures

    private let a = F.id(), b = F.id(), r1 = F.id(), r2 = F.id()
    private var trust: TallyTrust { TallyTrust(maintainers: [], tallies: [a.publicKey.hex, b.publicKey.hex]) }
    private var witness: RatingWitness { F.witness(full: [r1, r2]) }
    /// Twenty past midnight, the morning after the fixtures' day.
    private let morning = F.dayEnd + 1_200

    private var rides: [Data] {
        [F.signed(.ridden, F.ridden(), by: r1), F.signed(.ridden, F.ridden(rides: 2, laps: 4, metres: 24_000), by: r2),
         F.signed(.ridden, F.ridden(version: "fedcba9876543210", rides: 1, laps: 1, metres: 12_000), by: r1),
         F.signed(.result, F.result(), by: r1)]
    }

    private func work(_ raws: [Data], me: Identity, at now: Double, counts: [Int: TallyDuty.Count] = [:]) -> TallyDuty.Work {
        TallyDuty.work(records: raws, me: me.publicKey, trust: trust, now: now, witness: witness, counts: counts, ratingWorkBits: 8)
    }

    private func attests(_ w: TallyDuty.Work) -> [AttestTally] { w.records.compactMap { if case .attest(let x) = $0 { x } else { nil } } }

    func testTheDayBeforeIsDueAQuarterPastMidnight() {
        XCTAssertEqual(TallyDuty.dueDay(at: F.dayEnd + 900), F.day)
        XCTAssertEqual(TallyDuty.dueDay(at: F.dayEnd + 899), F.day - 1, "until then, the day before that (if it was missed)")
        XCTAssertEqual(TallyDuty.dueDay(at: F.noon), F.day - 1)
    }

    func testATallyServerAddsUpTheDayBeforeAndChainsItsDays() throws {
        let w = work(rides, me: a, at: morning)
        let tallied = try XCTUnwrap(w.tallied)
        XCTAssertEqual(tallied.day, F.day)
        XCTAssertEqual(tallied.counted.count, 4)
        XCTAssertEqual(w.records.count, tallied.tallies.count + 1, "the totals, then the day record")
        guard case .day(let day)? = w.records.last else { return XCTFail("no day record") }
        XCTAssertNil(day.prev, "its first")
        XCTAssertEqual(day.records, 4)
        XCTAssertEqual(w.counts[F.day], TallyDuty.Count(tallied))
        XCTAssertTrue(attests(w).isEmpty)

        // Signed into the ledger, there's nothing more to do that day, however often it looks.
        let signedA = w.records.map { F.signed($0, by: a, at: morning) }
        XCTAssert(work(rides + signedA, me: a, at: morning + 600).isEmpty)

        // The next day's is chained to it.
        let next = work(rides + signedA, me: a, at: morning + 86_400)
        guard case .day(let d2)? = next.records.last else { return XCTFail("no day record") }
        XCTAssertEqual(d2.day, F.day + 1)
        XCTAssertEqual(d2.prev, GossipStore.id(of: try XCTUnwrap(signedA.last)).hex)

        // A day before its latest isn't added up afterwards: it would break the chain.
        let signedNext = next.records.map { F.signed($0, by: a, at: morning + 86_400) }
        XCTAssertNil(TallyDuty.work(records: rides + signedA + signedNext, me: a.publicKey, trust: trust, now: morning + 86_500, witness: witness,
                                    day: F.day - 1, ratingWorkBits: 8).tallied)

        // A key nobody trusts signs nothing.
        XCTAssert(work(rides + signedA, me: r1, at: morning).isEmpty)
    }

    func testAnotherTallyKeyChecksTheDayAndSaysWhetherItAgrees() throws {
        let wa = work(rides, me: a, at: morning)
        let signedA = wa.records.map { F.signed($0, by: a, at: morning) }
        let aDay = GossipStore.id(of: try XCTUnwrap(signedA.last))

        // B adds the day up too, and checks A's against its own count.
        let wb = work(rides + signedA, me: b, at: morning + 300)
        XCTAssertNotNil(wb.tallied)
        let checks = attests(wb)
        XCTAssertEqual(checks.count, 1)
        XCTAssertEqual(checks.first?.agrees, true, "the same records and the same witness: the same totals")
        XCTAssertEqual(checks.first?.signer, String(a.publicKey.hex.prefix(16)))
        XCTAssertEqual(checks.first?.of, aDay.hex)
        XCTAssertEqual(wb.attested.first?.agrees, true)
        let signedB = wb.records.map { F.signed($0, by: b, at: morning + 300) }

        var book = TallyBook()
        for raw in signedA + signedB { book.take(raw: raw, trust: trust) }
        XCTAssert(book.isChecked(day: F.day), "a device shows A's day as checked")

        // A checks B's day with what it counted at the time: no counting again.
        let wa2 = work(rides + signedA + signedB, me: a, at: morning + 600, counts: wa.counts)
        XCTAssertNil(wa2.tallied)
        XCTAssertEqual(attests(wa2).map(\.agrees), [true])
        XCTAssert(wa2.counts.isEmpty, "it had the day's count already")
        let signedA2 = wa2.records.map { F.signed($0, by: a, at: morning + 600) }
        XCTAssert(work(rides + signedA + signedB + signedA2, me: a, at: morning + 900, counts: wa.counts).isEmpty, "checked once")

        // A server whose copy lacks a ride says it doesn't agree, and what it got.
        let short = work([rides[0], rides[2], rides[3]] + signedA, me: b, at: morning + 300)
        XCTAssertEqual(attests(short).map(\.agrees), [false])
        XCTAssertEqual(attests(short).first?.records, 3)
    }

    func testASurveyFollowsTheChainsAndPublishesTheTotals() throws {
        let wa = work(rides, me: a, at: morning)
        let signedA = wa.records.map { F.signed($0, by: a, at: morning) }
        let wb = work(rides + signedA, me: b, at: morning + 300)
        let signedB = wb.records.map { F.signed($0, by: b, at: morning + 300) }
        let next = work(rides + signedA + signedB, me: a, at: morning + 86_400, counts: wa.counts)
        let signedNext = next.records.map { F.signed($0, by: a, at: morning + 86_400) }
        let all = rides + signedA + signedB + signedNext

        let s = LedgerSurvey(all, trust: trust)
        XCTAssertEqual(s.records, all.count)
        XCTAssertEqual(s.byTopic[GameTopic.ridden.rawValue], 3)
        XCTAssertEqual(s.writers, 4)
        XCTAssertEqual(s.forged, 0)
        let chains = Dictionary(s.chains().map { ($0.writer, $0.links) }, uniquingKeysWith: { x, _ in x })
        XCTAssertEqual(chains[a.publicKey]?.map(\.day), [F.day, F.day + 1])
        XCTAssertEqual(chains[a.publicKey]?.allSatisfy(\.holds), true)
        XCTAssertEqual(chains[b.publicKey]?.map(\.holds), [true])
        let latest = try XCTUnwrap(s.latestDay)
        XCTAssertEqual(latest.writer, a.publicKey)
        XCTAssertFalse(s.isChecked(latest), "nobody has checked the newest day yet")
        let aFirst = try XCTUnwrap(s.days.first { $0.writer == a.publicKey })
        XCTAssert(s.isChecked(aFirst))

        // A day record that names the wrong day before breaks the chain.
        // (The next day's work also checked B's day: its day record comes before that attestation.)
        guard case .day(var bad)? = next.records.first(where: { if case .day = $0 { true } else { false } }) else { return XCTFail() }
        bad.day += 1
        bad.prev = String(repeating: "0", count: 16)
        let broken = LedgerSurvey(all + [F.signed(.day(bad), by: a, at: morning + 2 * 86_400)], trust: trust)
        let links = broken.chains().first { $0.writer == a.publicKey }?.links ?? []
        XCTAssertEqual(links.map(\.holds), [true, true, false])
        XCTAssertNotNil(links.last?.problem)

        // ridden.json: the course's two versions added up, the map's riders counted once.
        let summary = RiddenSummary(s, mapName: { $0 == "london" ? "London" : nil })
        XCTAssertEqual(summary.day, LedgerDay.name(F.day + 1))
        XCTAssertEqual(summary.signer, Identity.shortID(a.publicKey))
        XCTAssertFalse(summary.attested)
        let london = try XCTUnwrap(summary.maps.first)
        XCTAssertEqual(london.id, "london")
        XCTAssertEqual(london.name, "London")
        XCTAssertEqual(london.riders, 2)
        XCTAssertEqual(london.rides, 6)
        let city = try XCTUnwrap(london.courses.first)
        XCTAssertEqual(city.id, "city")
        XCTAssertEqual(city.versions, 2)
        XCTAssertEqual(city.rides, 6)
        XCTAssertEqual(city.laps, 11)
        XCTAssertEqual(city.metres, 72_000)
        XCTAssertEqual(city.riders, 2, "the most on one version: nobody twice")
        let decoded = try JSONDecoder().decode(RiddenSummary.self, from: summary.encoded())
        XCTAssertEqual(decoded, summary)
    }

    func testAForgedTallyRecordIsLeftOutOfASurvey() throws {
        let wa = work(rides, me: a, at: morning)
        var raw = F.signed(try XCTUnwrap(wa.records.last), by: a, at: morning)
        raw[raw.count - 1] ^= 1
        let s = LedgerSurvey(rides + [raw], trust: trust)
        XCTAssertEqual(s.forged, 1)
        XCTAssertNil(s.latestDay)
        XCTAssertNotNil(LedgerSurvey(rides + [raw], trust: trust, verify: false).latestDay, "a server's own ledger was checked on the way in")
    }
}
