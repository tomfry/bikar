import Foundation
import XCTest
@testable import BikarCore

/// The ledger's rules (docs/ledger.md): which topics are records, each record's subject, and what's refused.
final class LedgerRulesTests: XCTestCase {
    private typealias F = LedgerFixtures

    private func subject(_ topic: GameTopic, _ body: Data, by who: Identity) -> Data? {
        LedgerRules.subject(topic: topic.rawValue, body: body, writer: who.publicKey, ratingWorkBits: 8)
    }

    private func subject<T: Encodable>(_ topic: GameTopic, _ m: T, by who: Identity) -> Data? {
        subject(topic, JSONWire.encode(F.withPow(m, who)), by: who)
    }

    // MARK: Topics

    func testRidesAndTalliesNeverTravelAsGossip() {
        XCTAssertEqual(GameTopic.ridden.rawValue, 9)
        XCTAssertEqual(GameTopic.tally.rawValue, 10)
        for t in [GameTopic.ridden, .tally] {
            XCTAssertEqual(t.scope, [])
            XCTAssertEqual(GameTopic.rule(t.rawValue).maxBody, 0, "no body gets through as gossip")
            XCTAssertNil(t.freshFor)
            XCTAssert(t.isLedgerOnly)
        }
        // Results, laps and ratings keep their gossip rules.
        XCTAssertEqual(GameTopic.rule(GameTopic.result.rawValue), TopicRule(scope: [.durable]))
        XCTAssertEqual(GameTopic.rule(GameTopic.lap.rawValue), TopicRule(scope: []))
        XCTAssertEqual(GameTopic.rule(GameTopic.rating.rawValue), TopicRule(scope: [.everywhere]))
        XCTAssertEqual(LedgerRules.topics, [5, 6, 8, 9, 10])
    }

    func testThePolicyKeepsFiveThousandSlotsAWriterAndTwoThousandResults() {
        let p = LedgerRules.policy()
        XCTAssertEqual(p.topics, LedgerRules.topics)
        XCTAssertEqual(p.limits.perWriter, 5_000)
        XCTAssertEqual(p.limits.outboxPerTopic, [5: 2_000])
        XCTAssertEqual(p.limits.perExempt, 2_000_000)
        XCTAssertNil(p.exempt, "nobody is exempt unless the app says so")
        let who = F.id()
        let body = JSONWire.encode(F.withPow(F.ridden(), who))
        let light = LedgerRules.policy(ratingWorkBits: 8)
        XCTAssertEqual(light.subject(9, body, who.publicKey), Data("london:city:\(F.version)".utf8))
        XCTAssertNil(p.subject(9, body, who.publicKey), "a key without the real proof of work")
        XCTAssertNil(p.subject(1, JSONWire.encode(CrossingMsg(race: 1, kind: .lap, index: 1, lap: 1, time: 10)), who.publicKey),
                     "a crossing isn't a record")
    }

    func testTallyKeysAreExemptFromTheUsualAllowance() {
        let tally = F.id(), rider = F.id()
        let keys = TallyKeys(TallyTrust(maintainers: [], tallies: []))
        let p = keys.policy(ratingWorkBits: 8)
        XCTAssertEqual(p.exempt?(tally.publicKey), false)
        keys.trust = TallyTrust(maintainers: [], tallies: [tally.publicKey.hex])
        XCTAssertEqual(p.exempt?(tally.publicKey), true, "the policy asks the keys as they are now")
        XCTAssertEqual(p.exempt?(rider.publicKey), false)
        XCTAssert(keys.trusts(tally.publicKey))
    }

    func testARideCarriesItsKeysProofOfWork() {
        let who = F.id()
        // (At the tests' 8 bits, one stranger's nonce in 256 does for another key by chance: not one of those.)
        var other = F.id()
        while Identity.checkWork(key: who.publicKey, nonce: other.nonce, bits: 8) { other = F.id() }
        var m = F.ridden()
        XCTAssertNil(m.pow)
        XCTAssertNil(subject(.ridden, JSONWire.encode(m), by: who), "a ride without one is refused")
        XCTAssertFalse(LedgerRules.keeps(m, writer: who.publicKey, workBits: 8))
        m.pow = other.nonce
        XCTAssertNil(subject(.ridden, JSONWire.encode(m), by: who), "another key's nonce doesn't do")
        m.pow = who.nonce
        XCTAssertNotNil(subject(.ridden, JSONWire.encode(m), by: who))
        XCTAssertEqual(JSONWire.decode(RiddenMsg.self, JSONWire.encode(m))?.pow, who.nonce)
        XCTAssertNil(LedgerRecord.open(F.signed(.ridden, JSONWire.encode(F.ridden()), by: who), ratingWorkBits: 8))
        XCTAssertNotNil(LedgerRecord.open(F.signed(.ridden, F.ridden(), by: who), ratingWorkBits: 8))
    }

    // MARK: Subjects

    func testEachTopicsSubject() throws {
        let who = F.id()
        XCTAssertEqual(subject(.result, F.result(race: 0x0102_0304_0506_0708), by: who), Data([1, 2, 3, 4, 5, 6, 7, 8]), "the race id")
        XCTAssertEqual(subject(.lap, F.lap(course: "city"), by: who), Data("city".utf8))
        let custom = CustomMapNet.name(route: "inferno-run", mapID: F.mapFile)
        XCTAssertEqual(subject(.lap, F.lap(course: custom), by: who), Data(custom.utf8), "a map file's course by its map's ID")
        XCTAssertEqual(subject(.rating, F.rating(who), by: who), Data(F.mapFile.utf8))
        XCTAssertEqual(subject(.ridden, F.ridden(), by: who), Data("london:city:\(F.version)".utf8))
        let tally = TallyMsg.rider(RiderTally(rider: String(who.publicKey.hex.prefix(16)), races: 3, wins: 1, podiums: 2, issued: 1))
        XCTAssertEqual(subject(.tally, tally.encoded(), by: who), Data("rider:\(who.publicKey.hex.prefix(16))".utf8))
    }

    /// The subjects are the protocol's (BikarWire's `LedgerWire`): a node without these rules (`bikar-relay --archive`)
    /// files every record they keep in the same slot, so its ledger and a game node's agree.
    func testANodeWithoutTheseRulesFilesEveryRecordTheyKeepInTheSameSlot() throws {
        let who = F.id()
        let tally = TallyMsg.rider(RiderTally(rider: String(who.publicKey.hex.prefix(16)), races: 3, wins: 1, podiums: 2, issued: 1))
        let records: [(GameTopic, Data)] = [
            (.result, JSONWire.encode(F.result())), (.lap, JSONWire.encode(F.lap(course: "city"))),
            (.lap, JSONWire.encode(F.lap(course: CustomMapNet.name(route: "inferno-run", mapID: F.mapFile)))),
            (.rating, JSONWire.encode(F.withPow(F.rating(who), who))), (.ridden, JSONWire.encode(F.withPow(F.ridden(), who))),
            (.tally, tally.encoded()),
        ]
        let network = LedgerWire.networkPolicy()
        for (topic, body) in records {
            let kept = try XCTUnwrap(subject(topic, body, by: who), "\(topic)")
            XCTAssertEqual(LedgerWire.subject(topic: topic.rawValue, body: body), kept, "\(topic)")
            XCTAssertEqual(network.subject(topic.rawValue, body, who.publicKey), kept, "\(topic)")
        }
        // What only the game's rules refuse, a node without them keeps; game nodes check it again before keeping it.
        let oddCourse = JSONWire.encode(F.lap(course: "Not A Course!"))
        XCTAssertNil(subject(.lap, oddCourse, by: who))
        XCTAssertNotNil(network.subject(GameTopic.lap.rawValue, oddCourse, who.publicKey))
        XCTAssertNil(network.subject(GameTopic.result.rawValue, JSONWire.encode(F.result(bot: true)), who.publicKey), "but not a bot's result")
    }

    func testAnOpenedRecordIsInTheSlotTheNetworkPutsItIn() throws {
        let who = F.id()
        let raw = F.signed(.ridden, F.ridden(), by: who)
        let r = try XCTUnwrap(LedgerRecord.open(raw, ratingWorkBits: 8))
        XCTAssertEqual(r.writer, who.publicKey)
        XCTAssertEqual(r.topic, 9)
        XCTAssertEqual(r.time, UInt64(F.noon * 1000))
        XCTAssertEqual(r.id, GossipStore.id(of: raw))
        XCTAssertEqual(r.slot.data, MeshNode.slot(writer: who.publicKey, topic: 9, subject: Data("london:city:\(F.version)".utf8)))
        XCTAssertEqual(r.slot.data, LedgerRules.slot(writer: who.publicKey, topic: .ridden, subject: LedgerRules.subject(ridden: F.ridden())))
        var forged = raw
        forged[forged.count - 1] ^= 1
        XCTAssertNil(LedgerRecord.open(forged, ratingWorkBits: 8), "a bad signature")
        XCTAssertNotNil(LedgerRecord.open(forged, verify: false, ratingWorkBits: 8), "unless told it was checked already")
        // The newer of two in a slot.
        let later = try XCTUnwrap(LedgerRecord.open(F.signed(.ridden, F.ridden(rides: 4, laps: 8), by: who, at: F.noon + 60), ratingWorkBits: 8))
        XCTAssertEqual(LedgerRecord.newestBySlot([later, r]).map(\.id), [later.id])
    }

    // MARK: What's refused

    func testResultsMustBeAPersonsAndOfARace() {
        let who = F.id()
        XCTAssertNotNil(subject(.result, F.result(), by: who))
        XCTAssertNil(subject(.result, F.result(bot: true), by: who), "a bot's result counts for nothing, so it isn't kept")
        XCTAssertNil(subject(.result, F.result(race: 0), by: who), "not a race")
        XCTAssertNil(subject(.result, F.result(time: 1e300), by: who), "implausible")
        XCTAssertNil(subject(.result, Data("not json".utf8), by: who))
    }

    func testLapsMustBeRealAndOfACourse() {
        let who = F.id()
        XCTAssertNil(subject(.lap, F.lap(time: 12), by: who), "under 30 s")
        XCTAssertNil(subject(.lap, F.lap(course: "Not A Course!"), by: who))
        XCTAssertNil(subject(.lap, F.lap(best: nil), by: who), "only a best lap: every lap is gossiped, and the newest fills the slot")
        XCTAssertNil(subject(.lap, F.lap(best: false), by: who))
        XCTAssertFalse(String(decoding: JSONWire.encode(F.lap(best: nil)), as: UTF8.self).contains("best"), "older versions' bytes as they were")
    }

    func testRatingsKeepTheirRules() {
        let who = F.id()
        var m = F.rating(who)
        m.pow = m.pow &+ 1
        if !Identity.checkWork(key: who.publicKey, nonce: m.pow, bits: 8) { XCTAssertNil(subject(.rating, m, by: who), "no proof of work") }
        m = F.rating(who)
        m.proof.distance = 1_000
        XCTAssertNil(subject(.rating, m, by: who), "a ride too short to rate")
        m = F.rating(who)
        m.stars = 9
        XCTAssertNil(subject(.rating, m, by: who))
    }

    func testRidesMustAddUp() {
        let who = F.id()
        let good = F.ridden()
        XCTAssert(good.isPlausible)
        func refused(_ change: (inout RiddenMsg) -> Void, _ why: String) {
            var m = good
            change(&m)
            XCTAssertFalse(m.isPlausible, why)
            XCTAssertNil(subject(.ridden, m, by: who), why)
        }
        refused({ $0.laps = 2 }, "fewer laps than rides")
        refused({ $0.rides = 0 }, "no ride")
        refused({ $0.days = [] }, "no day")
        refused({ $0.days = [F.day, F.day - 1, F.day - 2, F.day - 3] }, "more days than rides")
        refused({ $0.rides = 20; $0.laps = 40; $0.days = Array((F.day - 14)...F.day).reversed() }, "more than 14 days")
        refused({ $0.days = [F.day - 2, F.day] }, "days newest first")
        refused({ $0.days = [F.day, F.day] }, "each day once")
        refused({ $0.days = [F.day - 5] }, "the first day is the latest proof's")
        refused({ $0.proof.laps = 0 }, "the proof of a whole lap")
        refused({ $0.proof.laps = 7 }, "more laps in the proof than in all")
        refused({ $0.proof.samples = "nope" }, "an implausible proof")
        refused({ $0.version = "ABC" }, "a version is 16 hex")
        refused({ $0.map = "Not A Map" }, "a map is a pack's name or a map file's ID")
        refused({ $0.course = "" }, "a course")
        var custom = good
        custom.map = F.mapFile
        custom.course = "inferno-run"
        XCTAssertNotNil(subject(.ridden, custom, by: who), "a map file's course")
        // A day either side, for a ride that ended at midnight.
        custom.days = [F.day + 1]
        XCTAssert(custom.isPlausible)
    }

    func testTallyRecordsMustBeWellFormed() {
        let who = F.id()
        XCTAssertNil(subject(.tally, Data(#"{"subject":"course:london:city:nothex","issued":1}"#.utf8), by: who))
        XCTAssertNil(subject(.tally, Data(#"{"subject":"rider:0123456789abcdef","issued":1,"races":1,"wins":2,"podiums":2}"#.utf8), by: who),
                     "more wins than races")
        XCTAssertNil(subject(.tally, Data(#"{"subject":"weather:today","issued":1}"#.utf8), by: who), "a kind this version doesn't know")
    }

    func testABodyTooBigForARecordIsRefused() {
        let who = F.id()
        var m = F.result()
        m.series = String(repeating: "x", count: 150)
        m.name = String(repeating: "y", count: 60)
        XCTAssertNotNil(subject(.result, m, by: who))
        XCTAssertNil(subject(.result, Data(repeating: 32, count: 1_025), by: who))
    }
}
