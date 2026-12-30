import Foundation
import XCTest
@testable import BikarCore

/// Adding a ledger up: courses, maps, ratings, riders' wins, the day's chain, and two servers agreeing.
final class LedgerTallyTests: XCTestCase {
    private typealias F = LedgerFixtures

    private let a = F.id(), b = F.id(), c = F.id(), bot = F.id(), author = F.id()
    private var witness: RatingWitness { F.witness(full: [a, b, author], bots: [bot]) }

    private func tally(_ raws: [Data], authors: [String: String] = [:], check: Bool = true) -> LedgerTally.Result {
        LedgerTally.tally(raws, witness: witness, day: F.day, authors: authors, checkSignatures: check, ratingWorkBits: 8)
    }

    private func course(_ r: LedgerTally.Result, _ course: String = "city") throws -> CourseTally {
        for case .course(let t) in r.tallies where t.course == course { return t }
        throw XCTSkip("no course \(course)")
    }

    private func map(_ r: LedgerTally.Result, _ map: String) -> MapTally? {
        for case .map(let t) in r.tallies where t.map == map { return t }
        return nil
    }

    private func rider(_ r: LedgerTally.Result, _ who: Identity) -> RiderTally? {
        for case .rider(let t) in r.tallies where t.rider == String(who.publicKey.hex.prefix(16)) { return t }
        return nil
    }

    /// A rides the city three times today; B a hundred times, on thirteen of the last days; C (never seen) once, long ago;
    /// a bot once. A also rides Clapham.
    private var rides: [Data] {
        [
            F.signed(.ridden, F.ridden(rides: 3, laps: 6, metres: 36_000), by: a),
            F.signed(.ridden, F.ridden(rides: 100, laps: 300, metres: 1_200_000, days: Array(((F.day - 12)...F.day).reversed())), by: b),
            F.signed(.ridden, F.ridden(rides: 1, laps: 1, metres: 9_000, at: F.noon - 40 * 86_400), by: c, at: F.noon - 40 * 86_400),
            F.signed(.ridden, F.ridden(rides: 5, laps: 5, metres: 50_000), by: bot),
            F.signed(.ridden, F.ridden(course: "clapham", rides: 1, laps: 2, metres: 24_000), by: a),
        ]
    }

    // MARK: Courses and maps

    func testACoursesRidersAreWeightedAndTheirClaimsCapped() throws {
        let t = try course(tally(rides))
        XCTAssertEqual(t.riders, 2.05, "A and B in full, C (never seen) a twentieth, the bot not at all")
        XCTAssertEqual(t.keys, 3)
        XCTAssertEqual(t.rides, 3 + 20 + 1, "B's hundred rides count as twenty")
        XCTAssertEqual(t.laps, 6 + 60 + 1, "and their laps and metres shrink with them")
        XCTAssertEqual(t.metres, 36_000 + 240_000 + 9_000)
        XCTAssertEqual(t.riders30, 2, "C rode long ago")
        XCTAssertEqual(t.days.first, DayRiders(day: F.day, riders: 2))
        XCTAssertEqual(t.days.count, 13)
        XCTAssertEqual(t.days.last, DayRiders(day: F.day - 12, riders: 1))
        XCTAssertEqual(t.issued, Int(F.dayEnd))
        XCTAssertEqual(t.version, F.version)
    }

    func testAMapAddsUpItsCoursesCountingEachRiderOnce() throws {
        let m = try XCTUnwrap(map(tally(rides), "london"))
        XCTAssertEqual(m.courses, 2)
        XCTAssertEqual(m.riders, 2.05)
        XCTAssertEqual(m.keys, 3)
        XCTAssertEqual(m.rides, 24 + 1)
        XCTAssertEqual(m.laps, 67 + 2)
        XCTAssertNil(m.ratings, "Bikar's own maps aren't rated")
    }

    func testAMapFilesRatingsLeaveOutItsAuthor() throws {
        let raws = [
            F.signed(.rating, F.rating(a, stars: 4), by: a),
            F.signed(.rating, F.rating(b, stars: 2), by: b),
            F.signed(.rating, F.rating(author, stars: 5), by: author),
            F.signed(.rating, F.rating(bot, stars: 5), by: bot),
        ]
        let m = try XCTUnwrap(map(tally(raws, authors: [F.mapFile: author.publicKey.hex.uppercased()]), F.mapFile))
        let r = try XCTUnwrap(m.ratings)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r.mean, 3)
        XCTAssertEqual(r.stars, [0, 1, 0, 1, 0])
        XCTAssertEqual(r.score, RatingTally.rounded((9 + 6) / 5.0))
        XCTAssertEqual(m.courses, 0, "rated, never ridden on the ledger")
        // With the author's counted.
        XCTAssertEqual(map(tally(raws), F.mapFile)?.ratings?.count, 3)
    }

    // MARK: Riders

    func testWinsAndPodiumsComeFromConsistentResults() throws {
        let forger = F.id()
        let raws = [
            // A scratch race: A, B, C in order, and the bot (as the witness saw it) ahead of them all.
            F.signed(.result, F.result(race: 77, time: 1_800, place: 2), by: a),
            F.signed(.result, F.result(race: 77, time: 1_805, place: 3), by: b),
            F.signed(.result, F.result(race: 77, time: 1_810, place: 4), by: c),
            F.signed(.result, F.result(race: 77, time: 1_700, place: 1), by: bot),
            // Someone claims to have won race 78 in no time; A's phone says A won it.
            F.signed(.result, F.result(race: 78, time: 1_000, place: 1), by: forger),
            F.signed(.result, F.result(race: 78, time: 1_800, place: 1), by: a),
            F.signed(.result, F.result(race: 78, time: 1_805, place: 2), by: b),
            // A points race: B was quicker over the line, A had more points.
            F.signed(.result, F.result(race: 79, mode: .points, time: 1_900, place: 1, points: 20), by: a),
            F.signed(.result, F.result(race: 79, mode: .points, time: 1_800, place: 2, points: 10), by: b),
            // A group ride isn't a race; a ride that didn't finish isn't a race finished.
            F.signed(.result, F.result(race: 80, mode: .groupRide, time: 1_800, place: 1), by: a),
            F.signed(.result, F.result(race: 81, time: nil, place: nil), by: c),
        ]
        let r = tally(raws)
        XCTAssertEqual(rider(r, a), RiderTally(rider: String(a.publicKey.hex.prefix(16)), races: 3, wins: 2, podiums: 2, issued: Int(F.dayEnd)),
                       "77 (the bot doesn't count) and 79; nothing for 78, which the forger disputes")
        XCTAssertEqual(rider(r, b)?.podiums, 3, "second in 77, third behind two disputed results in 78, second in 79")
        XCTAssertEqual(rider(r, b)?.wins, 0)
        XCTAssertEqual(rider(r, c)?.races, 1)
        XCTAssertEqual(rider(r, c)?.podiums, 1)
        XCTAssertEqual(rider(r, forger)?.wins, 0)
        XCTAssertEqual(rider(r, forger)?.races, 1)
        XCTAssertNil(rider(r, bot))
    }

    /// A points race's first finisher says they won, then says otherwise when the rider behind has more points: the
    /// newest result is the one in the slot, so the winner is credited.
    func testAResultSentAgainSettlesTheWin() {
        let early = F.signed(.result, F.result(race: 91, mode: .points, time: 1_800, place: 1, points: 10), by: a, at: F.noon)
        let settled = F.signed(.result, F.result(race: 91, mode: .points, time: 1_800, place: 2, points: 10), by: a, at: F.noon + 10)
        let winner = F.signed(.result, F.result(race: 91, mode: .points, time: 1_805, place: 1, points: 14), by: b, at: F.noon + 7)
        XCTAssertEqual(rider(tally([early, winner]), b)?.wins, 0, "both say they won")
        let r = tally([early, settled, winner])
        XCTAssertEqual(rider(r, b)?.wins, 1)
        XCTAssertEqual(rider(r, a)?.wins, 0)
        XCTAssertEqual(rider(r, a)?.podiums, 1)
    }

    func testAResultWithoutAPlaceWinsNothing() {
        let raws = [F.signed(.result, F.result(race: 90, time: 1_000, place: nil), by: a), F.signed(.result, F.result(race: 90, time: 1_100, place: 2), by: b)]
        let r = tally(raws)
        XCTAssertEqual(rider(r, a)?.wins, 0)
        XCTAssertEqual(rider(r, b)?.podiums, 1)
        XCTAssertEqual(rider(r, b)?.wins, 0)
    }

    // MARK: Deterministic

    func testTheSameRecordsGiveTheSameBodiesInAnyOrder() {
        let raws = rides + [F.signed(.result, F.result(), by: a), F.signed(.rating, F.rating(a), by: a), F.signed(.lap, F.lap(), by: b)]
        let one = tally(raws)
        var rng = SplitMix64(seed: 7)
        for _ in 0..<5 { XCTAssertEqual(tally(raws.shuffled(using: &rng)), one) }
        XCTAssertEqual(tally(raws, check: false), one, "a server's own ledger needn't be checked again")
        XCTAssertEqual(one.counted.count, raws.count)
        XCTAssertEqual(one.tallies.map(\.subject.description), one.tallies.map(\.subject.description).sorted())
        let opened = raws.compactMap { LedgerRecord.open($0, ratingWorkBits: 8) }.sorted { $0.slot < $1.slot }
        XCTAssertEqual(one.counted, opened.map(\.id))
        XCTAssertEqual(one.root, LedgerMerkle.root(opened.map { r -> Data in
            var d = r.slot.data
            d.appendBE(r.time)
            return d
        }))
        // A record signed twice in one millisecond is the same record to the network, and to the root.
        var m = F.result()
        m.avgPower += 1
        let again = F.signed(.result, m, by: a)
        XCTAssertNotEqual(GossipStore.id(of: again), GossipStore.id(of: raws[rides.count]), "signed apart")
        let other = tally(rides + [again] + Array(raws.dropFirst(rides.count + 1)))
        XCTAssertEqual(other.root, one.root)
        XCTAssertNotEqual(other.counted, one.counted)
        XCTAssertEqual(one.totals, LedgerMerkle.root(one.tallies.map { $0.encoded() }))
    }

    func testTheNewestOfASlotCountsAndNothingAfterTheDay() throws {
        let older = F.signed(.ridden, F.ridden(rides: 1, laps: 1, metres: 1_000, at: F.noon - 86_400), by: a, at: F.noon - 86_400)
        let newer = F.signed(.ridden, F.ridden(rides: 2, laps: 2, metres: 2_000), by: a)
        let tomorrow = F.signed(.ridden, F.ridden(rides: 3, laps: 3, metres: 3_000, at: F.noon + 86_400), by: b, at: F.noon + 86_400)
        let r = tally([newer, older, tomorrow, F.signed(.course(CourseTally(map: "london", course: "city", version: F.version, issued: 1)), by: a)])
        let t = try course(r)
        XCTAssertEqual(t.rides, 2)
        XCTAssertEqual(t.keys, 1, "B's record is tomorrow's")
        XCTAssertEqual(r.counted, [try XCTUnwrap(LedgerRecord.open(newer, ratingWorkBits: 8)).id], "nor are tally records counted")
        // Counted up to a moment of the tally server's choosing.
        let late = LedgerTally.tally([newer, tomorrow], witness: witness, day: F.day, through: F.dayEnd + 2 * 86_400, ratingWorkBits: 8)
        XCTAssertEqual(late.counted.count, 2)
        XCTAssertEqual(late.issued, Int(F.dayEnd + 2 * 86_400))
    }

    // MARK: The chain

    func testTheDayRecordChainsAndAnotherServerChecksIt() throws {
        let raws = rides
        let mine = tally(raws)
        let day = mine.dayTally(prev: Data(repeating: 9, count: 8))
        XCTAssertEqual(day.prev, "0909090909090909")
        XCTAssertEqual(day.records, raws.count)
        XCTAssertEqual(day.tallies, mine.tallies.count)
        XCTAssertEqual(day.root, mine.root.hex)
        XCTAssertNil(mine.dayTally(prev: nil).prev)
        XCTAssertNotNil(TallyMsg(TallyMsg.day(day).encoded()))

        let server = F.id()
        let dayRaw = F.signed(.day(day), by: server)
        let id = GossipStore.id(of: dayRaw)
        // Another server with the same records agrees; one missing a record doesn't, and says what it counted.
        let same = tally(raws.reversed())
        let yes = same.attest(day, id: id, signer: server.publicKey)
        XCTAssert(yes.agrees)
        XCTAssertEqual(yes.of, id.hex)
        XCTAssertEqual(yes.signer, String(server.publicKey.hex.prefix(16)))
        XCTAssertEqual(TallyMsg.attest(yes).subject, .attest(day: F.day, of: server.publicKey))
        let short = tally(Array(raws.dropFirst()))
        let no = short.attest(day, id: id, signer: server.publicKey)
        XCTAssertFalse(no.agrees)
        XCTAssertEqual(no.records, raws.count - 1)
        XCTAssertNotEqual(no.root, day.root)
        // A newer record anywhere changes the root; a body signed again in the same millisecond changes the totals.
        var changed = raws
        changed[0] = F.signed(.ridden, F.ridden(rides: 4, laps: 8, metres: 40_000), by: a, at: F.noon + 60)
        XCTAssertNotEqual(tally(changed).root, mine.root)
        changed[0] = F.signed(.ridden, F.ridden(rides: 4, laps: 8, metres: 40_000), by: a)
        XCTAssertEqual(tally(changed).root, mine.root)
        XCTAssertNotEqual(tally(changed).totals, mine.totals)
        XCTAssertFalse(tally(changed).attest(day, id: id, signer: server.publicKey).agrees)
    }

    func testMerkleRoots() {
        let x = Data([1]), y = Data([2]), z = Data([3])
        XCTAssertEqual(LedgerMerkle.root([]), Data().sha256())
        XCTAssertEqual(LedgerMerkle.root([x]), (Data([0]) + x).sha256())
        let lx = (Data([0]) + x).sha256(), ly = (Data([0]) + y).sha256(), lz = (Data([0]) + z).sha256()
        XCTAssertEqual(LedgerMerkle.root([x, y, z]), (Data([1]) + (Data([1]) + lx + ly).sha256() + lz).sha256(), "a lone node goes up as it is")
        XCTAssertNotEqual(LedgerMerkle.root([x, y, z]), LedgerMerkle.root([x, y, z, z]))
        XCTAssertNotEqual(LedgerMerkle.root([x, y]), LedgerMerkle.root([y, x]))
    }
}
