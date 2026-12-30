import Foundation
import XCTest
@testable import BikarCore

/// A race's messages from the network: who they count from, how big they may be, and how long they count for.
final class RaceItemTests: XCTestCase {
    private let race: UInt64 = 0xB1CA_0001

    private func key(_ n: UInt8) -> Data { Data(repeating: n, count: 32) }

    private func peer(_ k: Data, race: UInt64, card: Bool = true) -> PeerSnapshot {
        var st = RiderState()
        st.map = 1
        st.race = race
        return PeerSnapshot(key: k, card: card ? .observer(name: "Rider", network: BikarNetwork.test, pow: 0) : nil, state: st, stateAge: 0,
                            connected: true, viaRelay: false, onLAN: false, lastHeardAge: 0, source: "test")
    }

    func testRaceMessagesCountOnlyFromRidersSeenInTheRace() {
        var entrants = RaceEntrants()
        let rider = key(1), stranger = key(2), elsewhere = key(3)
        _ = entrants.note([peer(rider, race: race), peer(elsewhere, race: 99), peer(key(4), race: race, card: false)], race: race)
        let crossing = CrossingMsg(race: race, kind: .lap, index: 1, lap: 1, time: 300)
        XCTAssert(entrants.admit(.crossing(from: rider, msg: crossing), race: race))
        XCTAssertFalse(entrants.admit(.crossing(from: stranger, msg: crossing), race: race), "a key never seen in the race")
        XCTAssertFalse(entrants.admit(.crossing(from: elsewhere, msg: crossing), race: race), "a rider seen in another race")
        XCTAssertFalse(entrants.admit(.crossing(from: key(4), msg: crossing), race: race), "a rider without a card")
        XCTAssertFalse(entrants.admit(.start(from: stranger, msg: StartMsg(race: race, at: 1e9)), race: race))
        let result = ResultMsg(race: race, map: "london", mode: "scratch", name: "X", flag: "", category: "C", laps: 3, points: 0,
                               avgPower: 200, best20: 210, best5: 250)
        XCTAssertFalse(entrants.admit(.result(from: stranger, msg: result), race: race))
        // Another race's messages, and other kinds, aren't held back here.
        XCTAssert(entrants.admit(.crossing(from: stranger, msg: CrossingMsg(race: 7, kind: .lap, index: 1, lap: 1, time: 1)), race: race))
        XCTAssert(entrants.admit(.thumbs(from: stranger, msg: ThumbsMsg(to: "x", race: race)), race: race))
        // Once the stranger is seen riding in the race, what it sent counts, in order.
        let released = entrants.note([peer(stranger, race: race)], race: race)
        XCTAssertEqual(released.count, 3)
        XCTAssert(entrants.admit(.crossing(from: stranger, msg: crossing), race: race))
        // A new race starts afresh.
        XCTAssertFalse(entrants.admit(.crossing(from: rider, msg: CrossingMsg(race: 5, kind: .lap, index: 1, lap: 1, time: 1)), race: 5))
    }

    func testARidersCrossingsAreKeptOnceAndBounded() {
        var kept: [CrossingMsg] = []
        for lap in 1...3 { for _ in 0..<2 { RaceEntrants.keep(CrossingMsg(race: 9, kind: .lap, index: lap, lap: lap, time: Double(lap) * 300), in: &kept) } }
        XCTAssertEqual(kept.map(\.lap), [1, 2, 3])
        for n in 0..<5_000 { RaceEntrants.keep(CrossingMsg(race: 9, kind: .sprint, index: n, lap: 1, time: 5), in: &kept) }
        XCTAssertEqual(kept.count, RaceEntrants.maxCrossingsEach)
    }

    func testWhatWaitsForARiderIsBounded() {
        var entrants = RaceEntrants()
        for i in 0..<10_000 {
            let k = Data(repeating: UInt8(i % 200), count: 31) + Data([UInt8(i / 200)])
            _ = entrants.admit(.crossing(from: k, msg: CrossingMsg(race: race, kind: .lap, index: i, lap: 1, time: 1)), race: race)
        }
        let all = (0..<10_000).map { Data(repeating: UInt8($0 % 200), count: 31) + Data([UInt8($0 / 200)]) }
        let released = entrants.note(all.map { peer($0, race: race) }, race: race)
        XCTAssertLessThanOrEqual(released.count, RaceEntrants.maxWaiting)
    }

    func testACrossingCantBeBeforeTheStart() {
        XCTAssertFalse(CrossingMsg(race: race, kind: .lap, index: 1, lap: 1, time: -5).isPlausible)
        XCTAssert(CrossingMsg(race: race, kind: .lap, index: 1, lap: 1, time: 0).isPlausible)
    }

    /// The network takes items up to `TopicRule.maxBody`: the biggest real messages and cards fit with room to spare.
    func testRealMessagesAndCardsFitWhatTheNetworkTakes() {
        let result = ResultMsg(race: .max, map: "richmond-park-loop", mode: "elimination", name: "Ångström-Ørsted J.", flag: "GB-WLS",
                               category: "A", time: 9_999_999.123456, laps: 63, place: 10_000, points: 1_000_000, avgPower: 5000,
                               best20: 5000, best5: 5000, series: "2026-W45", bot: true, ageBand: "70+", gender: "F")
        XCTAssertLessThan(JSONWire.encode(result).count, GameTopic.rule(GameTopic.result.rawValue).maxBody / 2)
        let lap = LapMsg(map: "richmond-park-loop", lapTime: 9_999_999.123456, at: 1_800_000_000.123, name: "Ångström-Ørsted J.", flag: "GB-WLS",
                         category: "A", avgPower: 5000)
        XCTAssertLessThan(JSONWire.encode(lap).count, GameTopic.rule(GameTopic.lap.rawValue).maxBody / 2)
        let crossing = CrossingMsg(race: .max, kind: .finish, index: 100_000, lap: 100_000, time: 9_999_999.123456)
        XCTAssertLessThan(JSONWire.encode(crossing).count, 256)
        let card = PeerCard(name: "Ångström-Ørsted J.", flag: "GB-WLS", role: .rider, jersey: 0xFFFFFF, accent: 0xFFFFFF, helmet: 0xFFFFFF,
                            pattern: "chevrons", category: "A", massKg: 500, app: BikarNetwork.appVersion, network: BikarNetwork.main,
                            pow: .max, nameSince: 1_800_000_000.123, shorts: 0xFFFFFF, socks: 0xFFFFFF, shoes: 0xFFFFFF, bike: 0xFFFFFF,
                            skin: 0xFFFFFF, bot: true, botOperator: "3F2A", botStyle: "time-trialist", botWkg: 4.567, categoryPoints: 9,
                            ageBand: "70+", gender: "F", botCast: "mara", botFill: "0123456789abcdef", botSlot: 20, hosts: true)
        XCTAssertLessThan(PeerNode.nodeCard(card).profile.count, 1024 * 3 / 4, "a card with every field fits a greeting's profile")
        // Topics carry only the scope they use.
        XCTAssertEqual(GameTopic.rule(GameTopic.crossing.rawValue).scope, [.durable])
        XCTAssertEqual(GameTopic.rule(GameTopic.thumbs.rawValue).scope, [])
        XCTAssertEqual(GameTopic.rule(200).scope, [], "an unknown topic is passed on, not kept")
    }

    /// A crossing signed two hours ago is a recording played back: it doesn't count. A lap record does (it's re-shared
    /// for good, and its own time says when it was ridden).
    func testOldSignedRaceMessagesDontCount() throws {
        let q = DispatchQueue(label: "test.replay")
        let clock = SimClock()
        clock.t = 1_800_000_000
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        func node(_ name: String, seeds: [Endpoint], behind: Double = 0) throws -> (PeerNode, MemoryTransport) {
            let t = net.makeTransport()
            t.now = { clock.t }
            let id = Identity.generate(bits: 8)
            var card = PeerCard.observer(name: name, network: BikarNetwork.test, pow: id.nonce)
            card.role = .rider
            var cfg = PeerNode.Config()
            cfg.network = BikarNetwork.test
            cfg.useDHT = false
            cfg.useLAN = false
            cfg.autoTick = false
            cfg.seeds = seeds
            cfg.powBits = 8
            cfg.lapLength = { _ in 12_600 }
            return (try PeerNode(identity: id, card: card, config: cfg, transport: t, queue: q, clock: { clock.t }, wall: { clock.t - behind }), t)
        }
        let (b, bt) = try node("B", seeds: [])
        let (old, _) = try node("Old", seeds: [bt.endpoint], behind: 7200)
        let (now, _) = try node("Now", seeds: [bt.endpoint])
        let got = LockedBox<[String]>([])
        b.onEvent = { e in
            switch e {
            case .crossing(_, let m): got.withLock { $0.append("crossing \(m.index)") }
            case .lap(_, let m, _): got.withLock { $0.append("lap \(m.name)") }
            default: break
            }
        }
        let all = [b, old, now]
        for n in all { n.start() }
        q.sync {}
        for (i, n) in all.enumerated() { n.setLocal({ var s = RiderState(); s.map = 1; s.progress = Float(100 + i * 10); return s }()) }
        func run(_ seconds: Double) {
            var t = 0.0
            while t < seconds {
                clock.t += 0.05
                t += 0.05
                q.sync {
                    net.deliver(upTo: clock.t)
                    for n in all { n.tick() }
                }
            }
            q.sync {}
        }
        run(5)
        old.publish(CrossingMsg(race: 9, kind: .sprint, index: 1, lap: 0, time: 12))
        old.publish(LapMsg(map: "london", lapTime: 900, at: clock.t - 7200, name: "Old", flag: "", category: "C", avgPower: 200))
        now.publish(CrossingMsg(race: 9, kind: .sprint, index: 2, lap: 0, time: 12))
        run(2)
        XCTAssertEqual(Set(got.withLock { $0 }), ["crossing 2", "lap Old"])
        for n in all { n.stop() }
    }

    func testOnlyRecentSeriesCount() {
        let now = Date(timeIntervalSince1970: 1_794_000_000) // November 2026
        let thisWeek = EventCalendar.series(at: now)
        XCTAssert(EventCalendar.isRecentSeries(thisWeek, now: now, weeks: 8))
        XCTAssert(EventCalendar.isRecentSeries(EventCalendar.series(at: now.addingTimeInterval(-50 * 86_400)), now: now, weeks: 8))
        XCTAssertFalse(EventCalendar.isRecentSeries(EventCalendar.series(at: now.addingTimeInterval(-70 * 86_400)), now: now, weeks: 8))
        XCTAssertFalse(EventCalendar.isRecentSeries("anything", now: now, weeks: 8))
        // The calendar's own stage names its series the same way.
        let stage = EventCalendar.events(around: now, before: 0, after: 48).first { $0.series != nil }
        XCTAssertEqual(stage?.series, EventCalendar.series(at: stage?.start ?? now))
    }
}
