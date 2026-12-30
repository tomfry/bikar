import Foundation
import XCTest
@testable import BikarCore

/// The ledger end to end, on an in-memory network: a device keeps its records with no server about; linked to an
/// archive server, they arrive; the server tallies them and signs the totals; the device fetches them back and believes
/// them only when the signer is trusted.
final class LedgerNetworkTests: XCTestCase {
    private typealias F = LedgerFixtures

    private final class Net {
        let q = DispatchQueue(label: "test.ledger")
        let clock = SimClock()
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        var nodes: [PeerNode] = []
        let events = LockedBox<[(String, NetEvent)]>([])

        init() { clock.t = F.noon }

        /// The ledger's rules with the waits shrunk to seconds.
        static func policy() -> ArchivePolicy {
            var p = LedgerRules.policy(ratingWorkBits: 8)
            p.budgets.offerWait = 0.5...2
            p.budgets.offerGap = 1
            p.budgets.reofferAfter = 10
            p.budgets.inventoryEvery = 1
            p.budgets.firstSync = 1
            return p
        }

        func node(_ name: String, server: Bool = false, ledger: Bool = true, seeds: [Endpoint] = [], identity: Identity? = nil,
                  policy: ArchivePolicy? = nil) throws -> (PeerNode, MemoryTransport) {
            let t = net.makeTransport()
            let clock = clock
            t.now = { clock.t }
            let id = identity ?? Identity.generate(bits: 8)
            var card = PeerCard.observer(name: name, network: BikarNetwork.test, pow: id.nonce)
            card.role = server ? .node : .rider
            var cfg = PeerNode.Config()
            cfg.network = BikarNetwork.test
            cfg.useDHT = false
            cfg.useLAN = false
            cfg.autoTick = false
            cfg.seeds = seeds
            cfg.powBits = 8
            cfg.archive = ledger ? (policy ?? Self.policy()) : nil
            cfg.archives = server
            let n = try PeerNode(identity: id, card: card, config: cfg, transport: t, queue: q, clock: { clock.t }, wall: { clock.t })
            let events = events
            n.onEvent = { e in events.withLock { $0.append((name, e)) } }
            nodes.append(n)
            n.start()
            q.sync {}
            return (n, t)
        }

        func run(_ seconds: Double) {
            var t = 0.0
            while t < seconds {
                clock.t += 0.05
                t += 0.05
                q.sync {
                    net.deliver(upTo: clock.t)
                    for n in nodes { n.tick() }
                }
            }
            q.sync {}
        }

        /// The ledger records a node was handed (`.archived`), by topic.
        func archived(_ name: String, topic: GameTopic) -> [Data] {
            events.withLock { $0 }.compactMap { who, e in
                guard who == name, case .archived(_, let item, let raw, _) = e, item.topic == topic.rawValue else { return nil }
                return raw
            }
        }

        func delivered(_ name: String) -> [Data] {
            events.withLock { $0 }.flatMap { who, e -> [Data] in
                guard who == name, case .delivered(let ids, _) = e else { return [] }
                return ids
            }
        }

        func stop() { for n in nodes { n.stop() } }
    }

    /// A rider's result sent again once the race is decided is the one that counts, even if the first turns up after it.
    func testAnOlderResultNeverTakesTheNewersPlace() throws {
        let net = Net()
        defer { net.stop() }
        let (a, ta) = try net.node("a")
        _ = try net.node("b", seeds: [ta.endpoint])
        net.run(5)
        let rider = F.id()
        let first = F.signed(.result, F.result(race: 7, place: 1), by: rider, at: net.clock.t - 60)
        let second = F.signed(.result, F.result(race: 7, place: 2), by: rider, at: net.clock.t - 30)
        a.reshare(second)
        net.run(2)
        a.reshare(first)
        net.run(2)
        let heard = net.events.withLock { $0 }.compactMap { who, e -> Int? in
            guard who == "b", case .result(_, let m) = e else { return nil }
            return m.place
        }
        XCTAssertEqual(heard, [2])
    }

    func testWithNoServerADeviceKeepsItsOwnRecords() throws {
        let net = Net()
        defer { net.stop() }
        let (device, _) = try net.node("D")
        let raw = try XCTUnwrap(device.record(F.ridden()))
        XCTAssertNotNil(LedgerRecord.open(raw, ratingWorkBits: 8))
        XCTAssertNil(device.record(F.ridden(laps: 1)), "a record the rules refuse isn't written")
        net.run(3)
        let s = device.archiveStatus
        XCTAssert(s.enabled)
        XCTAssertFalse(s.server)
        XCTAssertEqual(s.stored, 1)
        XCTAssertEqual(s.outboxPending, 1, "waiting for a server, and nothing broken")
        XCTAssertEqual(s.archivePeers, 0)
        // A node without a ledger writes nothing.
        let (plain, _) = try net.node("P", ledger: false)
        XCTAssertNil(plain.record(F.ridden()))
        XCTAssertFalse(plain.keepsLedger)
    }

    func testRecordsReachAServerWhichTalliesThemAndADeviceFetchesTheTotals() throws {
        let net = Net()
        defer { net.stop() }
        let (server, st) = try net.node("S", server: true)
        let (device, _) = try net.node("D", seeds: [st.endpoint])
        // Written before it's linked, and kept until it is.
        let rideRaw = try XCTUnwrap(device.record(F.ridden()))
        net.run(30)
        XCTAssertEqual(net.archived("S", topic: .ridden), [rideRaw], "the server kept the very record the device signed")
        XCTAssertEqual(net.delivered("D"), [GossipStore.id(of: rideRaw)], "and the device knows it's taken")
        XCTAssertEqual(server.archiveStatus.stored, 1)
        XCTAssert(server.archiveStatus.server)

        // A result goes out as gossip, and into the outbox; the server keeps it either way.
        device.publish(F.result(race: 42))
        net.run(30)
        XCTAssertEqual(net.archived("S", topic: .result).compactMap { LedgerRecord.open($0)?.writer }.last, device.identity.publicKey)
        // One signature: the gossip the server heard and the record the device offered are the same bytes, so the server
        // kept it once, and the device holds it in its gossip store to fill others' gaps.
        let results = net.archived("S", topic: .result)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(device.mesh.snapshot().itemsHeld, 1)
        XCTAssertEqual(net.delivered("D").last, results.first.map(GossipStore.id(of:)), "and the device knows the server has it")
        // A bot's result isn't a record: it's only gossiped.
        device.publish(F.result(race: 43, bot: true))
        net.run(5)
        XCTAssertEqual(net.archived("S", topic: .result).count, 1)
        XCTAssertEqual(device.mesh.snapshot().itemsHeld, 2)

        // The server adds up what it holds and signs the totals.
        let held = net.archived("S", topic: .ridden) + net.archived("S", topic: .result)
        XCTAssertEqual(JSONWire.decode(RiddenMsg.self, try XCTUnwrap(GossipItem.open(rideRaw)).item.body)?.pow, device.identity.nonce,
                       "the device's ride carries its key's proof of work")
        let witness = { () -> RatingWitness in
            var w = RatingWitness()
            w.saw(device.identity.publicKey, bot: false, at: F.noon)
            return w
        }()
        let result = LedgerTally.tally(held, witness: witness, day: F.day, through: net.clock.t, ratingWorkBits: 8)
        guard case .course(let course)? = result.tallies.first(where: { if case .course = $0 { true } else { false } }) else {
            return XCTFail("no course tally")
        }
        XCTAssertEqual(course.keys, 1)
        XCTAssertEqual(course.rides, 3)
        let tallyRaw = try XCTUnwrap(server.record(.course(course)))
        XCTAssertNotNil(server.record(.day(result.dayTally(prev: nil))))

        // The device fetches it by slot, and believes it only if the server's key is a tally key.
        let subject = TallySubject.course(map: "london", course: "city", version: F.version)
        let trusted = TallyTrust(maintainers: [], tallies: [server.identity.publicKey.hex])
        device.fetch(slots: trusted.slots(subject))
        net.run(15)
        let fetched = net.archived("D", topic: .tally)
        XCTAssertEqual(fetched, [tallyRaw])
        let got = try XCTUnwrap(trusted.open(tallyRaw))
        XCTAssertEqual(got.msg, .course(course))
        XCTAssertNil(TallyTrust(maintainers: [], tallies: []).open(tallyRaw), "nobody else's key is believed")
        var book = TallyBook()
        XCTAssert(book.take(raw: fetched[0], trust: trusted))
        XCTAssertNotNil(book.latest(subject))
    }

    func testATrustedServerTalliesTheDayAndAnotherWritesNothing() throws {
        let net = Net()
        defer { net.stop() }
        let tallyID = Identity.generate(bits: 8)
        let keys = TallyKeys(TallyTrust(maintainers: [], tallies: [tallyID.publicKey.hex]))
        var policy = Net.policy()
        policy.exempt = { keys.trusts($0) }
        let (server, st) = try net.node("S", server: true, identity: tallyID, policy: policy)
        let (other, ot) = try net.node("O", server: true, policy: policy)
        let (device, _) = try net.node("D", seeds: [st.endpoint, ot.endpoint])
        let rideRaw = try XCTUnwrap(device.record(F.ridden()))
        net.run(30)
        XCTAssertEqual(net.archived("S", topic: .ridden), [rideRaw])

        let seen = F.witness(full: [])
        // Just started, it catches up before it adds anything up; it still surveys what it holds.
        let early = LedgerServer(node: server, keys: keys, folder: nil, witness: { seen }, ratingWorkBits: 8, settle: 600, clock: { F.dayEnd + 1_200 })
        early.tick()
        let deadline = Date().addingTimeInterval(10)
        while early.survey == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        XCTAssert(early.status.settling)
        XCTAssertNil(early.status.lastDay)
        XCTAssertEqual(early.survey?.records, 1)

        let ledger = LedgerServer(node: server, keys: keys, folder: nil, witness: { seen }, ratingWorkBits: 8)
        let untrusted = LedgerServer(node: other, keys: keys, folder: nil, witness: { seen }, ratingWorkBits: 8)
        // A quarter past midnight: yesterday is due.
        ledger.runNow(at: F.dayEnd + 1_200)
        untrusted.runNow(at: F.dayEnd + 1_200)
        XCTAssert(ledger.status.trusted)
        XCTAssertEqual(ledger.status.lastDay, F.day)
        XCTAssertEqual(ledger.status.lastRecords, 1, "the one ride")
        XCTAssertGreaterThan(ledger.status.lastTallies, 0)
        XCTAssertNil(ledger.status.problem)
        let survey = try XCTUnwrap(ledger.survey)
        XCTAssertEqual(survey.courses.first?.keys, 1)
        XCTAssertEqual(survey.latestDay?.writer, tallyID.publicKey)
        XCTAssertFalse(untrusted.status.trusted)
        XCTAssertNil(untrusted.status.lastDay, "an untrusted server signs nothing")
        // Looked at again the same morning: nothing new to sign.
        net.run(1)
        let held = server.archiveStatus.stored
        XCTAssertEqual(held, 1 + ledger.status.lastTallies + 1, "the ride, the totals and the day record")
        ledger.runNow(at: F.dayEnd + 1_800)
        net.run(1)
        XCTAssertEqual(server.archiveStatus.stored, held)

        // The other server copies the totals; the device fetches them by slot.
        net.run(30)
        XCTAssertEqual(other.archiveStatus.byTopic[GameTopic.tally.rawValue], server.archiveStatus.byTopic[GameTopic.tally.rawValue])
        let subject = TallySubject.course(map: "london", course: "city", version: F.version)
        device.fetch(slots: keys.trust.slots(subject))
        net.run(15)
        let fetched = net.archived("D", topic: .tally).compactMap { keys.trust.open($0) }
        XCTAssertEqual(fetched.map(\.msg.subject), [subject])
    }

    func testARatingSignedOfflineIsKeptAsItIsAndTheSnapshotSaysSo() throws {
        let net = Net()
        defer { net.stop() }
        let (device, _) = try net.node("D")
        let raw = PeerNode.signed(F.rating(device.identity), identity: device.identity, at: Date(timeIntervalSince1970: F.noon - 3_600))
        XCTAssert(device.keep(raw: raw))
        XCTAssertFalse(device.keep(raw: PeerNode.signed(F.rating(device.identity), identity: F.id())), "not this node's")
        net.run(1)
        XCTAssertEqual(device.snapshot().archive.stored, 1)
        XCTAssertEqual(device.snapshot().archive, device.archiveStatus)
        let got = LockedBox<[ArchiveStore.Entry]>([])
        let done = expectation(description: "entries")
        device.archivedEntries { list in
            got.withLock { $0 = list }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        let r = try XCTUnwrap(LedgerRecord.open(raw, ratingWorkBits: 8))
        XCTAssertEqual(got.withLock { $0 }, [ArchiveStore.Entry(slot: r.slot, version: r.time)])
    }

    func testABestLapIsOneRecordAndOneMessage() throws {
        let net = Net()
        defer { net.stop() }
        let (server, st) = try net.node("S", server: true)
        let (device, _) = try net.node("D", seeds: [st.endpoint])
        net.run(5)
        var s = RiderState()
        s.map = 1
        device.setLocal(s)
        XCTAssertNil(device.publish(F.lap(time: 400, best: nil)), "a lap that isn't a best is only gossiped")
        let best = try XCTUnwrap(device.publish(F.lap(time: 300, best: nil), best: true))
        XCTAssertEqual(GossipItem.open(best).flatMap { JSONWire.decode(LapMsg.self, $0.item.body) }?.best, true)
        let rating = device.publish(F.rating(device.identity))
        XCTAssertNotNil(RatingBook.open(rating))
        net.run(30)
        XCTAssertEqual(net.archived("S", topic: .lap), [best], "the best lap, the same bytes as the gossip; the other isn't a record")
        XCTAssert(net.archived("S", topic: .rating).contains(rating))
        XCTAssertEqual(server.archiveStatus.stored, 2)
    }
}
