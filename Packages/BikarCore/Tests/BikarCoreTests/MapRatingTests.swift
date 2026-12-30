import Foundation
import XCTest
@testable import BikarCore

/// Map ratings: the ride a rating needs, the signed item, the book that keeps them, whose rating counts for how much,
/// adding them up, the gallery's signed summary, and how ratings travel the network (old versions included).
final class MapRatingTests: XCTestCase {
    private let now = 1_800_000_000.0
    private let mapA = String(repeating: "a1", count: 32)
    private let mapB = String(repeating: "b2", count: 32)
    private let samples = String(repeating: "5e", count: 32)

    private func id() -> Identity { Identity.generate(bits: 8) }

    private func msg(_ who: Identity, map: String? = nil, stars: Int = 4, rides: Int = 1, route: String = "loop",
                     distance: Double = 6_000, laps: Int = 3, ended: Double? = nil) -> RatingMsg {
        RatingMsg(map: map ?? mapA, route: route, stars: stars, rides: rides, pow: who.nonce,
                  proof: RideProof(distance: distance, duration: 900, laps: laps, samples: samples, at: ended ?? now - 2_000))
    }

    private func signed(_ who: Identity, _ m: RatingMsg? = nil, at t: Double? = nil) -> Data {
        PeerNode.signed(m ?? msg(who), identity: who, at: Date(timeIntervalSince1970: t ?? now))
    }

    private func book() -> RatingBook { RatingBook(workBits: 8) }

    // MARK: The ride

    func testAProofNeedsFiveKilometresAndAWholeLap() {
        let p = RideProof.of(distance: 6_199.4, duration: 900, lapLength: 2_066.5, samples: Data("ride".utf8), at: Date(timeIntervalSince1970: now))
        XCTAssertEqual(p.laps, 3, "a metre's grace for the last lap")
        XCTAssertEqual(p.distance, 6_199.4)
        XCTAssertEqual(p.samples, RideProof.hash(Data("ride".utf8)))
        XCTAssertEqual(p.samples.count, 64)
        XCTAssert(p.qualifies)
        XCTAssertFalse(RideProof.of(distance: 4_900, duration: 900, lapLength: 1_000, samples: Data(), at: Date()).qualifies, "under 5 km")
        XCTAssertFalse(RideProof.of(distance: 9_000, duration: 1_200, lapLength: 12_000, samples: Data(), at: Date()).qualifies,
                       "5 km but not a whole lap of a long route")
        XCTAssertFalse(RideProof.of(distance: 6_000, duration: 100, lapLength: 1_000, samples: Data(), at: Date()).qualifies,
                       "faster than anyone rides")
        XCTAssertEqual(RideProof.of(distance: .infinity, duration: .nan, lapLength: 0, samples: Data(), at: Date()).laps, 0)
        XCTAssertFalse(RideProof(distance: 1e300, duration: 900, laps: 3, samples: samples, at: now).isPlausible)
        XCTAssertFalse(RideProof(distance: 6_000, duration: 900, laps: 3, samples: "not hex", at: now).isPlausible)
    }

    func testARatingIsSmallAndPlausible() {
        let who = id()
        let m = msg(who)
        XCTAssert(m.isPlausible)
        XCTAssertLessThan(JSONWire.encode(m).count, GameTopic.rule(GameTopic.rating.rawValue).maxBody / 2)
        XCTAssertLessThan(signed(who).count, RatingBook.maxRaw)
        var bad = m
        bad.stars = 6
        XCTAssertFalse(bad.isPlausible)
        bad = m
        bad.map = "inferno-run"
        XCTAssertFalse(bad.isPlausible, "a map's whole ID, 64 hex")
        bad = m
        bad.route = "Not a route!"
        XCTAssertFalse(bad.isPlausible)
        // It goes everywhere but isn't kept in the 20-minute store, and counts whenever it arrives.
        XCTAssertEqual(GameTopic.rule(GameTopic.rating.rawValue).scope, [.everywhere])
        XCTAssertNil(GameTopic.rating.freshFor)
    }

    // MARK: The book

    func testTheBookTakesGenuineRatingsAndTheLatestReplaces() throws {
        var b = book()
        let who = id()
        XCTAssert(b.take(raw: signed(who, msg(who, stars: 2), at: now - 100), now: now))
        XCTAssertFalse(b.take(raw: signed(who, msg(who, stars: 5), at: now - 200), now: now), "an older one changes nothing")
        XCTAssertEqual(b.rating(by: who.publicKey, map: mapA)?.rating.stars, 2)
        XCTAssert(b.take(raw: signed(who, msg(who, stars: 5), at: now - 10), now: now), "a newer one replaces it")
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b.rating(by: who.publicKey, map: mapA)?.rating.stars, 5)
        XCTAssert(b.take(raw: signed(who, msg(who, map: mapB)), now: now), "another map is another rating")
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b.maps, [mapA, mapB])
    }

    func testTheBookRefusesWhatIsntARealRating() {
        var b = book()
        let who = id(), other = id()
        var forged = signed(who)
        forged[forged.count - 1] ^= 1
        XCTAssertFalse(b.take(raw: forged, now: now), "a bad signature")
        XCTAssertFalse(b.take(raw: signed(who, msg(other)), now: now), "someone else's proof of work")
        XCTAssertFalse(b.take(raw: signed(who, msg(who, distance: 3_000, laps: 1)), now: now), "too short a ride")
        XCTAssertFalse(b.take(raw: signed(who, msg(who, laps: 0)), now: now), "no whole lap")
        XCTAssertFalse(b.take(raw: signed(who, msg(who, ended: now - 40 * 86_400)), now: now), "a ride long before the rating")
        XCTAssertFalse(b.take(raw: signed(who, at: now + 3_600), now: now), "dated an hour ahead")
        XCTAssertFalse(b.take(raw: signed(who, msg(who, ended: now - 400 * 86_400), at: now - 400 * 86_400), now: now), "over a year old")
        let lap = PeerNode.signed(LapMsg(map: "london", lapTime: 900, at: now, name: "X", flag: "", category: "C", avgPower: 200),
                                  map: 1, identity: who, at: Date(timeIntervalSince1970: now))
        XCTAssertFalse(b.take(raw: lap, now: now), "another topic")
        XCTAssertFalse(b.take(raw: Data(repeating: 0xB1, count: 300), now: now))
        XCTAssertEqual(b.count, 0)
        // The real proof of work is asked by default (a key made with 8 bits doesn't have it).
        var strict = RatingBook()
        XCTAssertFalse(strict.take(raw: signed(who), now: now))
    }

    func testTheBookStaysBounded() {
        var b = RatingBook(maxEntries: 50, workBits: 8)
        b.maxPerRider = 5
        let busy = id()
        for i in 0..<12 {
            let map = String(format: "%064x", i + 1)
            XCTAssert(b.take(raw: signed(busy, msg(busy, map: map), at: now - Double(100 - i)), now: now))
        }
        XCTAssertEqual(b.ratings(by: busy.publicKey).count, 5, "one rider takes at most so many maps, the newest kept")
        XCTAssertEqual(b.ratings(by: busy.publicKey).first?.rating.map, String(format: "%064x", 12))
        for i in 0..<80 {
            let who = id()
            b.take(raw: signed(who, at: now - Double(1_000 - i)), now: now)
        }
        XCTAssertEqual(b.count, 50, "the oldest go first")
        XCTAssert(b.entries.allSatisfy { $0.signed >= now - 1_000 + 35 })
        b.prune(now: now + RatingBook.maxAge)
        XCTAssertEqual(b.count, 0, "and every rating goes after a year")
    }

    func testTheBookIsSavedAsTheSignedRatings() throws {
        var b = book()
        let riders = (0..<5).map { _ in id() }
        for (i, r) in riders.enumerated() { b.take(raw: signed(r, msg(r, stars: i + 1)), now: now) }
        let data = try JSONEncoder().encode(b)
        let back = try JSONDecoder().decode(RatingBook.self, from: data)
        XCTAssertEqual(Set(back.entries), Set(b.entries))
        // A saved book that's been tampered with or is garbage reads what it can.
        XCTAssertEqual(try JSONDecoder().decode(RatingBook.self, from: Data(#"{"format":1,"ratings":["AAAA"]}"#.utf8)).count, 0)
        XCTAssertEqual(try JSONDecoder().decode(RatingBook.self, from: Data("{}".utf8)).count, 0)
    }

    func testPicksToHandOnLeaveOutTheDevicesOwn() {
        var b = book()
        let me = id()
        b.take(raw: signed(me), now: now)
        for _ in 0..<10 { let r = id(); b.take(raw: signed(r), now: now) }
        var rng = SplitMix64(seed: 3)
        let picks = b.picks(4, now: now, excluding: me.publicKey, using: &rng)
        XCTAssertEqual(picks.count, 4)
        XCTAssertFalse(picks.contains { $0.key == me.publicKey })
        XCTAssertEqual(b.picks(4, within: 10, now: now + 100, using: &rng).count, 0, "only recent ones")
    }

    // MARK: Weight

    func testAThrowawayIdentityCountsForLittle() {
        var w = RatingWitness()
        let veteran = id(), fresh = id(), bot = id()
        let day = 86_400.0
        for d in 0..<40 where d % 4 == 0 { w.saw(veteran.publicKey, bot: false, at: now - Double(40 - d) * day) }
        w.saw(fresh.publicKey, bot: false, at: now)
        w.saw(bot.publicKey, bot: true, at: now - 60 * day)
        w.saw(bot.publicKey, bot: false, at: now)
        XCTAssertEqual(w.seen(veteran.publicKey)?.days, 10)
        XCTAssertEqual(w.weight(of: veteran.publicKey, now: now), 1, accuracy: 1e-9)
        XCTAssertEqual(w.weight(of: fresh.publicKey, now: now), RatingWeight.least, accuracy: 1e-9)
        XCTAssertEqual(w.weight(of: id().publicKey, now: now), RatingWeight.least, "never seen")
        XCTAssertEqual(w.weight(of: bot.publicKey, now: now), 0, "a key that was ever a bot")
        // Half the age and half the days: a quarter of the way up.
        let half = id()
        for d in 0..<4 { w.saw(half.publicKey, bot: false, at: now - 15 * day + Double(d) * day) }
        XCTAssertEqual(w.weight(of: half.publicKey, now: now), RatingWeight.least + (1 - RatingWeight.least) * 0.25, accuracy: 1e-9)
        // Seeing a key many times in a day is one day.
        for i in 0..<50 { w.saw(fresh.publicKey, bot: false, at: now + Double(i)) }
        XCTAssertEqual(w.seen(fresh.publicKey)?.days, 1)
    }

    func testTheWitnessStaysBoundedAndMerges() {
        var w = RatingWitness(maxKeys: 100)
        for i in 0..<500 { w.saw(id().publicKey, bot: false, at: now + Double(i) * 86_400) }
        XCTAssertLessThanOrEqual(w.keys.count, 100)
        var a = RatingWitness(), b = RatingWitness()
        let k = id().publicKey
        a.saw(k, bot: false, at: now)
        b.saw(k, bot: false, at: now - 20 * 86_400)
        b.saw(k, bot: false, at: now - 19 * 86_400)
        a.merge(b)
        XCTAssertEqual(a.seen(k)?.first, RatingWitness.day(now - 20 * 86_400))
        XCTAssertEqual(a.seen(k)?.days, 2)
    }

    // MARK: Adding up

    func testTheTallyWeighsRidersAndStartsFromPhantomVotes() {
        var b = book()
        let a = id(), c = id(), d = id()
        b.take(raw: signed(a, msg(a, stars: 5, rides: 3, route: "loop")), now: now)
        b.take(raw: signed(c, msg(c, stars: 3, rides: 50, route: "short")), now: now)
        b.take(raw: signed(d, msg(d, stars: 1)), now: now)
        let weights = [a.publicKey: 1.0, c.publicKey: 0.5, d.publicKey: 0]
        let f = RatingTally.tally(b.ratings(map: mapA)) { weights[$0] ?? 0 }
        XCTAssertEqual(f.all.count, 2, "a weight of 0 doesn't count")
        XCTAssertEqual(f.all.weight, 1.5)
        XCTAssertEqual(f.all.mean, (5 + 1.5) / 1.5, accuracy: 1e-9)
        XCTAssertEqual(f.all.score, (9 + 6.5) / 4.5, accuracy: 1e-9)
        XCTAssertEqual(f.all.stars, [0, 0, 1, 0, 1])
        XCTAssertEqual(f.all.rides, 3 + RatingTally.maxRides, "each rider's rides capped")
        XCTAssertEqual(Set(f.routes.keys), ["loop", "short"])
        XCTAssertEqual(f.routes["short"]?.mean, 3)
        // One 5-star rating doesn't outrank forty 4.6s.
        var one = RatingTally.Figures()
        one.add(stars: 5, weight: 1, rides: 1)
        var many = RatingTally.Figures()
        for i in 0..<40 { many.add(stars: i % 5 == 0 ? 3 : 5, weight: 1, rides: 1) }
        XCTAssertGreaterThan(many.score, one.score)
        XCTAssertEqual(RatingTally.Figures().score, RatingTally.phantomStars)
    }

    func testABotFleetOfFreshIdentitiesCantSinkAWellRatedMap() {
        var b = book()
        var w = RatingWitness()
        for _ in 0..<12 {
            let r = id()
            for d in 0..<10 { w.saw(r.publicKey, bot: false, at: now - Double(60 - d * 5) * 86_400) }
            b.take(raw: signed(r, msg(r, stars: 5)), now: now)
        }
        for _ in 0..<100 {
            let r = id()
            w.saw(r.publicKey, bot: false, at: now)
            b.take(raw: signed(r, msg(r, stars: 1)), now: now)
        }
        let f = RatingTally.tally(b.ratings(map: mapA)) { w.weight(of: $0, now: now) }
        XCTAssertEqual(f.all.count, 112)
        XCTAssertGreaterThan(f.all.mean, 3.5, "a hundred new identities weigh less than a dozen real riders")
    }

    func testTheSignedSummaryCarriesTheTallyAndAddsToNewerRatings() throws {
        var b = book()
        let riders = (0..<6).map { _ in id() }
        for (i, r) in riders.enumerated() { b.take(raw: signed(r, msg(r, stars: 2 + i % 4), at: now - 1_000 + Double(i)), now: now) }
        let other = id()
        b.take(raw: signed(other, msg(other, map: mapB, stars: 5)), now: now)
        let tallier = Identity.generate(bits: 8)
        let summary = RatingTally.summary(b, maps: [mapA], issued: now - 500.5, weight: { _ in 0.5 }).signed(by: tallier)
        XCTAssertEqual(summary.issued, now - 501)
        XCTAssertEqual(Set(summary.maps.keys), [mapA], "only the gallery's maps")
        let m = try XCTUnwrap(summary.maps[mapA])
        XCTAssertEqual(m.count, 6)
        XCTAssertEqual(m.weight, 3)
        XCTAssertEqual(m.stars, [0, 2, 2, 1, 1])
        XCTAssertEqual(m.mean, RatingTally.rounded((2 + 3 + 4 + 5 + 2 + 3) / 6.0))
        XCTAssert(summary.isValid(trusting: [tallier.publicKey.hex]))
        XCTAssertFalse(summary.isValid(trusting: [id().publicKey.hex]))
        // A map's author doesn't rate it.
        let withoutAuthor = RatingTally.summary(b, maps: [mapA], issued: now - 500.5, authors: [mapA: riders[0].publicKey.hex.uppercased()]) { _ in 0.5 }
        XCTAssertEqual(withoutAuthor.maps[mapA]?.count, 5)
        // Read back from gallery.json, it still checks out.
        let back = try GalleryRatings(json: JSONValue.parse(summary.json.canonicalData))
        XCTAssert(back.isValid(trusting: [tallier.publicKey.hex]))
        // A phone adds the ratings it holds signed after the summary to it, at their weights.
        let late = id()
        b.take(raw: signed(late, msg(late, stars: 5), at: now - 10), now: now)
        let merged = try XCTUnwrap(RatingTally.merged(summary: back, book: b, map: mapA) { $0 == late.publicKey ? 1 : 0.5 })
        XCTAssertEqual(merged.all.count, 7)
        XCTAssertEqual(merged.all.weight, 4, accuracy: 0.01)
        XCTAssertEqual(merged.all.mean, (m.mean * 3 + 5) / 4, accuracy: 0.01)
        XCTAssertEqual(merged.all.stars, [0, 2, 2, 1, 2])
        // With no summary, the phone's own tally; with nothing counted, nothing.
        XCTAssertEqual(RatingTally.merged(summary: nil, book: b, map: mapA) { _ in 1 }?.all.count, 7)
        XCTAssertNil(RatingTally.merged(summary: nil, book: b, map: String(repeating: "c", count: 64)) { _ in 1 })
        XCTAssertEqual(RatingTally.merged(summary: back, book: RatingBook(), map: mapA) { _ in 1 }?.all.mean ?? 0, m.mean, accuracy: 1e-9)
    }

    // MARK: Hostile input

    func testHostileRatingsNeverStopTheApp() {
        var b = book()
        let who = id()
        let good = JSONWire.encode(msg(who))
        var rng = SplitMix64(seed: 99)
        let hostile = [
            #"{"map":"\#(mapA)","route":"loop","stars":4,"rides":1,"pow":1,"proof":{"distance":1e308,"duration":-1,"laps":-5,"samples":"x","at":1e300}}"#,
            #"{"map":"\#(mapA)","route":"loop","stars":9223372036854775807,"rides":-9223372036854775808,"pow":18446744073709551615,"proof":{"distance":6000,"duration":900,"laps":3,"samples":"\#(samples)","at":1800000000}}"#,
            #"{"stars":4}"#, "[]", "null", String(repeating: "[", count: 10_000),
        ]
        var bodies = hostile.map { Data($0.utf8) }
        for _ in 0..<300 {
            var d = good
            for _ in 0..<Int.random(in: 1...6, using: &rng) {
                d[Int.random(in: 0..<d.count, using: &rng)] = UInt8.random(in: 0...255, using: &rng)
            }
            bodies.append(d)
        }
        for body in bodies {
            let item = GossipItem(topic: GameTopic.rating.rawValue, scope: [.everywhere], channel: 0, body: body)
            let raw = MeshNode.sign(item, identity: who, time: UInt64(now * 1000))
            _ = b.take(raw: raw, now: now)
            if let m = JSONWire.decode(RatingMsg.self, body) {
                _ = RatingBook.admits(m, writer: who.publicKey, signed: now, raw: raw, now: now, workBits: 8)
            }
        }
        XCTAssert(b.entries.allSatisfy { $0.key == who.publicKey && $0.rating.isPlausible && $0.rating.proof.qualifies },
                  "only the rider's own plausible ratings of real rides")
        _ = RatingBook.admits(msg(who), writer: who.publicKey, signed: .nan, raw: Data(), now: now)
        _ = RatingBook.admits(msg(who), writer: who.publicKey, signed: now, raw: Data(), now: .infinity)
    }

    // MARK: On the network

    private final class Net {
        let q = DispatchQueue(label: "test.ratings")
        let clock = SimClock()
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        var nodes: [PeerNode] = []
        var meshes: [MeshNode] = []

        init(start: Double) { clock.t = start }

        func peer(_ name: String, seeds: [Endpoint] = [], map: UInt8) throws -> (PeerNode, MemoryTransport) {
            let t = net.makeTransport()
            let clock = clock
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
            let n = try PeerNode(identity: id, card: card, config: cfg, transport: t, queue: q, clock: { clock.t }, wall: { clock.t })
            nodes.append(n)
            n.start()
            q.sync {}
            if map > 0 { n.setLocal({ var s = RiderState(); s.map = map; s.progress = Float(nodes.count * 10); return s }()) }
            return (n, t)
        }

        /// A 0.9.0–0.9.2 phone, as the network sees it: a mesh node whose topics stop at 7, so it passes a rating on as
        /// a topic it doesn't know (once, on the writer's map) and never keeps it.
        func older(seeds: [Endpoint], map: UInt8) throws -> (MeshNode, Box<[UInt8]>) {
            let t = net.makeTransport()
            let clock = clock
            t.now = { clock.t }
            let id = Identity.generate(bits: 8)
            var cfg = MeshConfig(network: BikarNetwork.test)
            cfg.useDHT = false
            cfg.useLAN = false
            cfg.autoTick = false
            cfg.seeds = seeds
            cfg.powBits = 8
            cfg.topicRule = { $0 <= 7 ? GameTopic.rule($0) : TopicRule(scope: []) }
            var card = PeerCard.observer(name: "Older", network: BikarNetwork.test, pow: id.nonce)
            card.role = .rider
            let m = try MeshNode(identity: id, card: PeerNode.nodeCard(card), config: cfg, transport: t, queue: q, clock: { clock.t },
                                 wall: { clock.t })
            let topics = Box<[UInt8]>([])
            m.onEvent = { e in if case .item(_, let item, _, _) = e { topics.with { $0.append(item.topic) } } }
            meshes.append(m)
            m.start()
            q.sync {}
            if map > 0 { m.setLocal(channel: map, position: 50, presence: { var s = RiderState(); s.map = map; return s.encoded() }()) }
            return (m, topics)
        }

        func run(_ seconds: Double) {
            var t = 0.0
            while t < seconds {
                clock.t += 0.05
                t += 0.05
                q.sync {
                    net.deliver(upTo: clock.t)
                    for n in nodes { n.tick() }
                    for m in meshes { m.tick() }
                }
            }
            q.sync {}
        }

        func stop() {
            for n in nodes { n.stop() }
            for m in meshes { m.stop() }
        }
    }

    /// Thread-safe storage for what callbacks collect.
    private final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: T
        init(_ value: T) { self.value = value }
        func with<R>(_ body: (inout T) -> R) -> R {
            lock.lock()
            defer { lock.unlock() }
            return body(&value)
        }
        var get: T { with { $0 } }
    }

    private func collect(_ n: PeerNode) -> Box<[(Data, RatingMsg, Data)]> {
        let got = Box<[(Data, RatingMsg, Data)]>([])
        n.onEvent = { e in if case .rating(let from, let m, let raw, _) = e { got.with { $0.append((from, m, raw)) } } }
        return got
    }

    func testARatingSignedOfflineReachesRidersOnEveryMapAndOlderPhonesLetItBe() throws {
        let sim = Net(start: now)
        defer { sim.stop() }
        let (hub, ht) = try sim.peer("Hub", map: 1)
        let (rater, _) = try sim.peer("Rater", seeds: [ht.endpoint], map: 0)
        let (elsewhere, _) = try sim.peer("Elsewhere", seeds: [ht.endpoint], map: 2)
        let (older, olderTopics) = try sim.older(seeds: [ht.endpoint], map: 1)
        let atHub = collect(hub), atElsewhere = collect(elsewhere)
        sim.run(6)
        // Signed when the rider gave it, before the node ran; sent once it does, as a new item goes.
        let raw = PeerNode.signed(msg(rater.identity, stars: 5, ended: sim.clock.t - 600), identity: rater.identity,
                                  at: Date(timeIntervalSince1970: sim.clock.t - 300))
        rater.reshare(raw, hops: 3)
        sim.run(2)
        XCTAssertEqual(atHub.get.map(\.1.stars), [5])
        XCTAssertEqual(atElsewhere.get.map(\.0), [rater.identity.publicKey], "everywhere, not only the writer's map")
        XCTAssertEqual(atHub.get.first?.2, raw, "the signed rating itself, to keep and hand on")
        XCTAssertEqual(olderTopics.get.filter { $0 == GameTopic.rating.rawValue }.count, 1, "an older phone gets it once")
        let o = older.snapshot()
        XCTAssertEqual(o.itemsHeld, 0, "and doesn't keep it")
        XCTAssertEqual(o.defence.peersBanned, 0)
        XCTAssertEqual(o.defence.itemsRefused, 0)
        XCTAssert(o.peers.contains { $0.key == hub.identity.publicKey && $0.linked }, "nor drops anyone over it")
        for n in [hub, elsewhere] { XCTAssertEqual(n.mesh.snapshot().itemsHeld, 0, "ratings aren't kept in the 20-minute store") }
        // Re-shared later by someone else (once the network has forgotten passing it on), it arrives again and is taken
        // as the same rating.
        sim.run(240)
        hub.reshare(raw)
        sim.run(2)
        XCTAssertEqual(atElsewhere.get.count, 2)
        var b = book()
        for (from, m, raw) in atElsewhere.get {
            b.take(RatingBook.Entry(key: from, signed: sim.clock.t - 300, rating: m, raw: raw), now: sim.clock.t)
        }
        XCTAssertEqual(b.count, 1)
    }

    func testAForgedOrUnrideableRatingIsNotPassedToTheApp() throws {
        let sim = Net(start: now)
        defer { sim.stop() }
        let (hub, ht) = try sim.peer("Hub", map: 1)
        let (rater, _) = try sim.peer("Rater", seeds: [ht.endpoint], map: 1)
        let got = collect(hub)
        sim.run(6)
        let other = Identity.generate(bits: 8)
        // Someone else's proof of work, and a ride too short, each signed genuinely.
        rater.reshare(PeerNode.signed(msg(other, ended: sim.clock.t - 60), identity: rater.identity, at: Date(timeIntervalSince1970: sim.clock.t)))
        rater.reshare(PeerNode.signed(msg(rater.identity, distance: 2_000, ended: sim.clock.t - 60), identity: rater.identity,
                                      at: Date(timeIntervalSince1970: sim.clock.t)))
        sim.run(2)
        XCTAssert(got.get.isEmpty)
        XCTAssertEqual(hub.mesh.snapshot().defence.peersBanned, 0, "a genuine item the app doesn't want isn't the link's fault")
    }
}
