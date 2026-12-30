import XCTest
@testable import BikarCore

/// Racing bots: the cast, fill bots and their places, how a pen settles, the race brain, and simulated races.
final class RacingBotTests: XCTestCase {

    // MARK: The cast

    func testTheCastIsSixtyFourDistinctNamedCharacters() {
        let cast = BotCast.all
        XCTAssertEqual(cast.count, 64)
        XCTAssertEqual(Set(cast.map(\.id)).count, 64, "ids are unique")
        XCTAssertEqual(Set(cast.map(\.name)).count, 64, "names are unique")
        for m in cast {
            XCTAssertNil(NameRules.check(m.name), m.name)
            XCTAssertTrue(m.name.hasSuffix(" Bot"), "\(m.name) says it's a bot")
            XCTAssertEqual(BotCast.find(m.id)?.name, m.name)
            XCTAssertEqual(BotCast.find(name: m.name)?.id, m.id)
            XCTAssertNotEqual(m.style, .pace, "the cast race")
            if m.id != "unit7" { XCTAssertNotNil(m.gender, m.name) }
            XCTAssertEqual(BotNames.gender(of: m.name), m.gender, m.name)
        }
        XCTAssertNil(BotCast.find("unit7")?.gender, "UNIT-7 is a robot")
        XCTAssertGreaterThanOrEqual(cast.filter { $0.gender == .woman }.count, 24, "women in every field")
        let types = Set(cast.map(\.archetype))
        XCTAssertGreaterThanOrEqual(types.count, 7, "most kinds of racer: \(types)")
        XCTAssertEqual(BotCast.find("rocco")?.archetype, .wheelSucker)
        XCTAssertEqual(BotCast.find("lotte")?.archetype, .terrier)
        XCTAssertEqual(BotCast.find("sven")?.archetype, .workhorse)
        XCTAssertEqual(BotCast.find("gus")?.archetype, .diesel)
    }

    func testTraitsComeFromTheCastOrTheKey() {
        let key = Identity.generate(bits: 2).publicKey
        XCTAssertEqual(BotTraits.seeded(key, style: .sprinter), BotTraits.seeded(key, style: .sprinter), "the same on every device")
        XCTAssertEqual(BotCast.traits(cast: "mara", key: key, style: .rouleur), BotCast.find("mara")!.traits)
        XCTAssertEqual(BotCast.traits(cast: nil, key: key, style: .rouleur), BotTraits.seeded(key, style: .rouleur))
        XCTAssertEqual(BotTraits.seeded(key, style: .pace).aggression, 0, "pace bots never attack")
        XCTAssertEqual(BotTraits("909090").aggression, 1)
        XCTAssertEqual(BotTraits("909090").patience, 0)
    }

    // MARK: Places

    private func race(_ minute: Int = 0, _ cat: RiderCategory? = .c) -> EventSpec {
        var e = EventCalendar.race(.scratch, "london", km: 20, Date(timeIntervalSince1970: 1_900_000_000 + Double(minute) * 1800))
        e.category = cat
        return e
    }

    /// Places 1–20 are the ones a version before 2.7 works out, which has only 20: it still finds every fill bot in
    /// them genuine.
    func testTheFirstTwentyPlacesAreAsBefore() {
        for (minute, cat) in [(0, RiderCategory.c), (3, .a), (7, nil)] as [(Int, RiderCategory?)] {
            let e = race(minute, cat)
            // The places as 2.6 works them out: the same walk, stopped at 20.
            var rng = SeededRNG(seed: e.race64)
            func unit() -> Double { Double(rng.next() >> 11) / Double(UInt64(1) << 53) }
            var members = BotCast.all
            for i in stride(from: members.count - 1, to: 0, by: -1) { members.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
            let b = FieldFill.band(e.category), start = unit()
            let old = (0..<20).map { i -> (String, Double) in
                let f = (start + Double(i) * 0.618_033_988_75).truncatingRemainder(dividingBy: 1)
                return (members[i].id, ((b.lowerBound + (b.upperBound - b.lowerBound) * f) * 100).rounded() / 100)
            }
            let now = FieldFill.slots(e).prefix(20).map { ($0.member.id, $0.wkg) }
            XCTAssertEqual(now.map(\.0), old.map(\.0))
            XCTAssertEqual(now.map(\.1), old.map(\.1))
        }
    }

    func testARacesPlacesAreFixedByItsIDAndSpreadOverTheBand() {
        let e = race()
        let a = FieldFill.slots(e), b = FieldFill.slots(e)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.count, FieldFill.places)
        XCTAssertEqual(Set(a.map(\.member.id)).count, a.count, "no character twice")
        XCTAssertEqual(a.map(\.index), Array(1...FieldFill.places))
        XCTAssertNotEqual(FieldFill.slots(race(1)).map(\.member.id), a.map(\.member.id), "another race, another cast")
        let band = FieldFill.band(.c)
        for s in a {
            XCTAssertTrue(band.contains(s.wkg), "\(s.wkg)")
            XCTAssertEqual(s.category, .c)
            XCTAssertEqual(RiderCategory.of(ftp: s.wkg, weightKg: 1), .c, "never tips into the next category")
        }
        // Any first few places reach across the band: a wheel near every rider.
        for n in [3, 5, 8, 12] {
            let w = a.prefix(n).map(\.wkg)
            XCTAssertLessThan(w.min()!, band.lowerBound + (band.upperBound - band.lowerBound) * 0.45, "first \(n)")
            XCTAssertGreaterThan(w.max()!, band.lowerBound + (band.upperBound - band.lowerBound) * 0.55, "first \(n)")
        }
        // The chase is one open race: its places spread over every category.
        let chase = EventCalendar.race(.chase, "lakeside", km: 16, Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertEqual(Set(FieldFill.slots(chase).prefix(12).map(\.category)), Set(RiderCategory.allCases))
        XCTAssertTrue(FieldFill.fills(e))
        var p = e
        p.isPrivate = true
        XCTAssertFalse(FieldFill.fills(p), "private races aren't filled")
        XCTAssertFalse(FieldFill.fills(EventCalendar.social(.groupRide, "london", 45, Date())), "nor rides")
    }

    func testOnlyAnHonestFillBotIsInTheStandings() throws {
        let e = race()
        let slot = FieldFill.slots(e)[2]
        let id = Identity.generate(bits: 2)
        let record = NetBot.fillRecord(slot, identity: id)
        let card = NetBot.card(record, identity: id, wkg: slot.wkg, operatorID: "OP", network: BikarNetwork.test, fill: (e, slot))
        XCTAssertTrue(card.isFill)
        XCTAssertEqual(card.botCast, slot.member.id)
        XCTAssertEqual(card.name, slot.member.name)
        XCTAssertEqual(card.category, "C")
        XCTAssertTrue(FieldFill.isGenuine(card, race: e))
        // Round the wire and back.
        let back = try XCTUnwrap(JSONWire.decode(PeerCard.self, JSONWire.encode(card)))
        XCTAssertTrue(back.isPlausible)
        XCTAssertTrue(FieldFill.isGenuine(back, race: e))
        var soft = card
        soft.botWkg = slot.wkg - 0.3
        XCTAssertFalse(FieldFill.isGenuine(soft, race: e), "weaker than its place says")
        var other = card
        other.botSlot = 4
        XCTAssertFalse(FieldFill.isGenuine(other, race: e), "claims another rider's place")
        XCTAssertFalse(FieldFill.isGenuine(card, race: race(1)), "made for another race")
        var person = card
        person.bot = nil
        person.botFill = nil
        XCTAssertTrue(FieldFill.isGenuine(person, race: e), "riders who aren't fill bots pass")

        // The standings leave out the dishonest one.
        let fake = Entrant(id: "fake", name: "Soft Bot", flag: "", category: "C", isYou: false, isBot: true, progress: 9_000, crossings: [],
                           genuine: false)
        let me = Entrant(id: "me", name: "Me", flag: "", category: "C", isYou: true, isBot: false, progress: 8_000, crossings: [])
        XCTAssertEqual(RaceScoring.standings(e, [fake, me], now: 100).map(\.id), ["me"])
    }

    func testAPenSettlesAtItsField() {
        let e = race()
        func key(_ i: Int) -> Data { Data([UInt8(i)] + [UInt8](repeating: 0, count: 31)) }
        let person = FieldFill.PenRider(key: key(200), isPerson: true)
        let fleet = (0..<3).map { FieldFill.PenRider(key: key(100 + $0), isPerson: false, cast: FieldFill.slots(e)[$0 + 5].member.id) }
        // Nobody to race for: nothing to fill, and fill bots leave.
        XCTAssertTrue(FieldFill.open(e, pen: fleet, server: true).isEmpty)
        let lone = FieldFill.PenRider(key: key(1), isPerson: false, slot: 1, cast: "x")
        XCTAssertFalse(FieldFill.keeps(key: key(1), slot: 1, pen: fleet + [lone], race: e))

        // A person and three fleet bots: a server fills the category race to 24, a rider's device only to 12,
        // skipping characters already there.
        XCTAssertEqual(FieldFill.open(e, pen: [person] + fleet, server: true).count, 20)
        let open = FieldFill.open(e, pen: [person] + fleet, server: false)
        XCTAssertEqual(open.count, 8)
        XCTAssertFalse(open.contains { s in fleet.contains { $0.cast == s.member.id } })
        XCTAssertEqual(open.first?.index, 1)

        // Two devices filled the same places: the lower key keeps each, and the pen comes back to twelve; a server
        // can still take it to 24.
        let mine = open.map { FieldFill.PenRider(key: key(10 + $0.index), isPerson: false, slot: $0.index, cast: $0.member.id) }
        let theirs = open.map { FieldFill.PenRider(key: key(60 + $0.index), isPerson: false, slot: $0.index, cast: $0.member.id) }
        let pen = [person] + fleet + mine + theirs
        let kept = FieldFill.kept(pen, race: e)
        XCTAssertEqual(kept.count, 8)
        XCTAssertEqual(Set(kept.map(\.key)), Set(mine.map(\.key)))
        XCTAssertTrue(FieldFill.open(e, pen: pen, server: false).isEmpty, "full, for a device")
        let more = FieldFill.open(e, pen: pen, server: true)
        XCTAssertEqual(more.count, 12)

        // At a server's 24, a late person: the highest place leaves.
        let full = pen + more.map { FieldFill.PenRider(key: key(120 + $0.index), isPerson: false, slot: $0.index, cast: $0.member.id) }
        XCTAssertEqual(FieldFill.kept(full, race: e).count, 20)
        let late = full + [FieldFill.PenRider(key: key(201), isPerson: true)]
        XCTAssertEqual(FieldFill.kept(late, race: e).count, 19)
        let highest = more.last!
        XCTAssertFalse(FieldFill.keeps(key: key(120 + highest.index), slot: highest.index, pen: late, race: e))
        XCTAssertTrue(FieldFill.keeps(key: mine[0].key, slot: mine[0].slot!, pen: late, race: e))

        // An open race (the chase, every category) fills to 30.
        let chase = race(0, nil)
        XCTAssertEqual(FieldFill.open(chase, pen: [person], server: true).count, 29)
        XCTAssertEqual(FieldFill.open(chase, pen: [person], server: false).count, 11)

        // Riders' devices take turns, the lowest key first.
        XCTAssertEqual(FieldFill.deviceTurn(me: key(3), hosts: [key(9), key(3)]), FieldFill.deviceFrom)
        XCTAssertEqual(FieldFill.deviceTurn(me: key(9), hosts: [key(9), key(3)]), FieldFill.deviceFrom - FieldFill.deviceStep)
        XCTAssertNil(FieldFill.deviceTurn(me: key(4), hosts: [key(9), key(3)]))
    }

    func testPlacesAmongPeopleAndPointsLeaveOutYourOwnBots() {
        func row(_ id: String, _ pos: Int, bot: Bool, host: String? = nil) -> Standing {
            Standing(id: id, name: id, flag: "", category: "C", isYou: id == "me", isBot: bot, position: pos, points: 0, time: nil,
                     progress: 0, eliminatedOnLap: nil, note: nil, host: host)
        }
        let rows = [row("a", 1, bot: true, host: "MINE"), row("b", 2, bot: false), row("c", 3, bot: true, host: "SRV"), row("me", 4, bot: false),
                    row("d", 5, bot: true, host: "MINE")]
        XCTAssertEqual(RaceRankings.peoplePlace(of: "me", in: rows)?.place, 2)
        XCTAssertEqual(RaceRankings.peoplePlace(of: "me", in: rows)?.field, 2)
        let pts = RaceRankings.pointsPlace(of: "me", in: rows, ownHost: "MINE")
        XCTAssertEqual(pts?.place, 3)
        XCTAssertEqual(pts?.field, 3)
        XCTAssertEqual(RaceRankings.pointsPlace(of: "me", in: rows, ownHost: nil)?.field, 5)
        XCTAssertEqual(RaceRankings.placesLine(of: "me", in: rows), "2nd of 2 people · 4th of 5")
    }

    // MARK: Reading the race and the brain

    func testGroupsSplitWhereTheGapsAre() {
        func r(_ i: UInt8, _ p: Double) -> RaceRead.Rider { RaceRead.Rider(key: Data([i]), progress: p, speed: 10) }
        let g = RaceRead.groups([r(1, 1000), r(2, 997), r(3, 993), r(4, 960), r(5, 958), r(6, 800)])
        XCTAssertEqual(g.map(\.count), [3, 2, 1])
        XCTAssertEqual(g[0].riders.first?.key, Data([1]))
        XCTAssertEqual(RaceRead.seconds(40, at: 10), 4)
    }

    private func situation(t: Double = 300, toFinish: Double = 10_000, me: Double, field: [(UInt8, Double, Double)],
                           reserve: Double = 0.9, mode: RideMode = .scratch, wheel: Double? = nil) -> RaceBrain.Situation {
        RaceBrain.Situation(t: t, mode: mode, toFinish: toFinish, total: 20_000, reserve: reserve, cracked: false,
                            me: RaceRead.Rider(key: Data([0]), progress: me, speed: 11),
                            field: field.map { RaceRead.Rider(key: Data([$0.0]), progress: $0.1, speed: $0.2) }, wheelGap: wheel)
    }

    func testTheBrainSprintsCracksBridgesAndPulls() {
        let traits = BotTraits("555555")
        var b = RaceBrain(style: .sprinter, traits: traits, seed: 1)
        // The line.
        let p = b.plan(situation(toFinish: b.launch - 10, me: 19_800, field: [(1, 19_803, 11)], wheel: 3))
        XCTAssertEqual(p.tactic, .sprint)
        XCTAssertGreaterThan(p.floor ?? 0, 1.6)
        // Cracked.
        var c = RaceBrain(style: .climber, traits: traits, seed: 2)
        var s = situation(me: 5000, field: [(1, 5003, 11)], wheel: 3)
        s.cracked = true
        XCTAssertEqual(c.plan(s).tactic, .cracked)
        // On its own, the group just up the road: across to it.
        var d = RaceBrain(style: .rouleur, traits: traits, seed: 3)
        XCTAssertEqual(d.plan(situation(me: 5000, field: [(1, 5060, 11), (2, 5058, 11), (3, 5056, 11)])).tactic, .bridge)
        // Alone off the front of everyone with a gap: the break.
        var e = RaceBrain(style: .rouleur, traits: traits, seed: 4)
        XCTAssertEqual(e.plan(situation(me: 5200, field: [(1, 5000, 11), (2, 4998, 11)])).tactic, .breakaway)
        // On the front of a bunch: a turn.
        var f = RaceBrain(style: .rouleur, traits: BotTraits("209950"), seed: 5)
        XCTAssertEqual(f.plan(situation(me: 5000, field: [(1, 4997, 11), (2, 4994, 11), (3, 4992, 11)])).tactic, .pull)
        // Against the clock: an even effort, no tactics.
        var g = RaceBrain(style: .allRounder, traits: traits, seed: 6)
        let tt = g.plan(situation(me: 5000, field: [(1, 5100, 11)], mode: .timeTrial))
        XCTAssertEqual(tt.tactic, .tempo)
        XCTAssertGreaterThanOrEqual(tt.floor ?? 0, 0.98)
        // The start: everyone off the line hard.
        var h = RaceBrain(style: .climber, traits: traits, seed: 7)
        XCTAssertGreaterThanOrEqual(h.plan(situation(t: 5, me: 30, field: [(1, 32, 6)])).floor ?? 0, 1.1)
    }

    func testCraftlessBotsGoEarlyAndReactLate() {
        let sharp = RaceBrain(style: .sprinter, traits: BotTraits("559959"), seed: 9)
        let dull = RaceBrain(style: .sprinter, traits: BotTraits("559950"), seed: 9)
        XCTAssertLessThan(sharp.reaction, dull.reaction)
        XCTAssertLessThanOrEqual(sharp.launch, dull.launch)
        XCTAssertEqual(BotBrain.form(key: "k", day: 9), BotBrain.form(key: "k", day: 9))
        XCTAssertTrue((0.97...1.03).contains(BotBrain.form(key: "k", day: 9)))
    }

    // MARK: Simulated races

    /// Fill bots and two scripted people race London: everyone finishes, the bots use their tactics, the strongest
    /// doesn't always win, and the people always have company.
    func testSimulatedRacesLookLikeRaces() {
        var attacks = 0, strongest = 0, pulls = 0
        let people = [RaceSim.Person(name: "Top", wkg: 3.05), RaceSim.Person(name: "Mid", wkg: 2.8)]
        for seed in UInt64(1)...3 {
            // A device's field: the smaller pack, where company is hardest to find (and quicker to run).
            let r = RaceSim.run(map: "london", km: 20, category: .c, seed: seed, bots: FieldFill.deviceField, people: people)
            XCTAssertEqual(r.finishers.count, FieldFill.deviceField + 2)
            XCTAssertTrue(r.finishers.allSatisfy { $0.time != nil }, "everyone finishes")
            XCTAssertGreaterThanOrEqual(r.tactics[.sprint] ?? 0, 12, "every bot sprints for the line")
            attacks += r.attacks
            pulls += r.tactics[.pull] ?? 0
            strongest += r.strongestWon ? 1 : 0
            for (n, s) in r.aloneSeconds { XCTAssertLessThan(s, r.seconds / 3, "\(n) mostly had company") }
        }
        XCTAssertTrue((3...45).contains(attacks), "\(attacks) attacks in three races")
        XCTAssertGreaterThan(pulls, 60, "turns on the front")
        XCTAssertLessThan(strongest, 3, "the strongest bot doesn't always win")
    }

    // MARK: Servers filling a race

    /// A person waits in a calendar race's pen, and two Bikar Servers fill it at once: the pen settles at a server's
    /// field, 24 (the person and 23 fill bots, each place once), every fill bot honest.
    func testTwoServersFillOneRaceToItsField() throws {
        let q = DispatchQueue(label: "test.fill")
        let clock = BotClock()
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        let start = clock.t + 150
        let event = EventSpec(mode: .scratch, mapID: "lakeside", laps: 1, start: Date(timeIntervalSince1970: start))
        let raceC = event.race(for: .c)
        let lakeside = try XCTUnwrap(MapLibrary.find("lakeside"))

        // The person.
        let pt = net.makeTransport()
        pt.now = { clock.t }
        var pcfg = PeerNode.Config()
        pcfg.network = BikarNetwork.test
        pcfg.useDHT = false
        pcfg.useLAN = false
        pcfg.autoTick = false
        pcfg.powBits = 2
        pcfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
        let pid = Identity.generate(bits: 2)
        let card = PeerCard(name: "Pat", flag: "GB", role: .rider, jersey: 0xFF0000, accent: 0, helmet: 0, pattern: "solid", category: "C",
                            massKg: 80, app: BikarNetwork.appVersion, network: BikarNetwork.test, pow: pid.nonce, nameSince: 0)
        let person = try PeerNode(identity: pid, card: card, config: pcfg, transport: pt, queue: q, clock: { clock.t }, wall: { clock.t })
        var st = RiderState()
        st.map = UInt8(lakeside.index)
        st.mode = RideMode.scratch.rawValue
        st.race = raceC.race64
        st.s = 100
        st.lap = 0
        st.flags = [.inPen]
        person.setLocal(st)

        var engines: [BotEngine] = []
        let made = LockedBox<[Endpoint]>([pt.endpoint])
        for op in ["S1", "S2"] {
            var s = FleetSettings()
            s.count = 1
            s.maps = ["lakeside"]
            s.racing = false
            s.turnout = 0
            s.useLAN = false
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-fill-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
            var opts = BotEngine.Options(settings: s, operatorID: op, directory: dir, powBits: 2,
                                         makeNode: { id, card, cfg, _ in
                                             let t = net.makeTransport()
                                             t.now = { clock.t }
                                             var c = cfg
                                             c.seeds = made.withLock { $0 }
                                             made.withLock { $0.append(t.endpoint) }
                                             return try PeerNode(identity: id, card: card, config: c, transport: t, queue: q,
                                                                 clock: { clock.t }, wall: { clock.t })
                                         },
                                         wall: { clock.t }, events: { _ in [event] }, manual: true)
            opts.fill = .server(max: 24)
            let e = BotEngine(opts)
            try e.prepare()
            engines.append(e)
        }
        person.start()
        for e in engines { for n in e.nodes { n.start() } }
        // Fill identities are made in the background.
        let ready = Date().addingTimeInterval(30)
        while engines.contains(where: { $0.spareIdentities < FieldFill.serverField - 1 }) && Date() < ready { Thread.sleep(forTimeInterval: 0.05) }

        var most = 0
        while clock.t < start - 3 {
            clock.t += 0.1
            for e in engines { e.step(dt: 0.1) }
            q.sync {
                net.deliver(upTo: clock.t)
                person.tick()
                for e in engines { for n in e.nodes { n.tick() } }
            }
            let inPen = person.snapshot().peers.filter { $0.card?.isFill == true && $0.state?.race == raceC.race64 && $0.state?.flags.contains(.inPen) == true }
            most = max(most, inPen.count)
        }
        let fills = person.snapshot().peers.filter { $0.card?.isFill == true && $0.state?.race == raceC.race64 && $0.state?.flags.contains(.inPen) == true }
        XCTAssertEqual(fills.count, FieldFill.serverField - 1, "the person and 23 fill bots (at most \(most) at once)")
        XCTAssertEqual(Set(fills.compactMap { $0.card?.botSlot }).count, fills.count, "each place once")
        XCTAssertTrue(fills.allSatisfy { FieldFill.isGenuine($0.card!, race: raceC) })
        XCTAssertEqual(Set(fills.compactMap { $0.card?.category }), ["C"])
        for e in engines { e.stop(wait: true) }
        person.stop()
    }

    // MARK: The race story, rivals and practice

    private func row(_ id: String, _ pos: Int, _ time: Double?, bot: Bool = true, you: Bool = false) -> Standing {
        Standing(id: id, name: id == "me" ? "Me" : "\(id.capitalized) Bot", flag: "", category: "C", isYou: you, isBot: bot, position: pos,
                 points: 0, time: time, progress: 0, eliminatedOnLap: nil, note: nil)
    }

    func testTheStoryTellsWhereItSplitAndWhatToTry() {
        var log = RaceLog()
        for t in 0..<1200 {
            // In the front group, on the front a lot early; the split at 10 km with the matches gone.
            let split = t >= 700
            log.add(RaceLog.Second(t: Double(t), at: Double(t) * 14, matches: split ? 0.12 : (t > 650 ? 0.15 : 0.8), drafting: t % 3 != 0,
                                   front: t < 400 && t % 2 == 0, group: split ? 3 : 8, lead: split ? 5 : 8, gapAhead: split ? 12 : nil))
        }
        let rows = [row("mara", 1, 1700), row("sven", 2, 1704), row("me", 3, 1720, bot: false, you: true), row("pat", 4, 1730, bot: false)]
        let story = RaceStory.tell(log, standings: rows, me: "me")
        let text = story.lines.map(\.text).joined(separator: " | ")
        XCTAssertTrue(text.contains("The race split at 9.8 km and you were behind it, with your matches gone."), text)
        XCTAssertTrue(text.contains("You sat in the draft for 67%"), text)
        XCTAssertTrue(text.contains("You were on the front for 3 of the first 10 minutes"), text)
        XCTAssertTrue(text.contains("Mara Bot won alone, 4 s clear."), text)
        XCTAssertTrue(text.contains("You finished 1st of 2 people · 3rd of 4."), text)
        XCTAssertEqual(story.tip?.hasPrefix("Save a match"), true, story.tip ?? "")
        XCTAssertTrue(RaceStory.tell(RaceLog(), standings: rows, me: "me").lines.isEmpty, "nothing to tell from nothing")
    }

    /// Sat in all race, then just beaten in the sprint: the tip is about the sprint. Winning it gets no such tip.
    func testJustBeatenInTheSprintGetsASprintTip() {
        var log = RaceLog()
        for t in 0..<1200 {
            log.add(RaceLog.Second(t: Double(t), at: Double(t) * 14, matches: 0.7, drafting: true, front: false, group: 8, lead: 8))
        }
        let beaten = [row("mara", 1, 1700), row("me", 2, 1700.6, bot: false, you: true), row("sven", 3, 1701)]
        XCTAssertEqual(RaceStory.tell(log, standings: beaten, me: "me").tip?.hasPrefix("You were close in the sprint"), true)
        let won = [row("me", 1, 1700, bot: false, you: true), row("mara", 2, 1700.6), row("sven", 3, 1701)]
        XCTAssertNil(RaceStory.tell(log, standings: won, me: "me").tip)
    }

    func testRivalsAreTheClosestRecordsAndFollowTheCastMember() {
        let rows = [row("k1", 1, 1700), row("me", 2, 1710, bot: false, you: true), row("k2", 3, 1720), row("k3", 4, nil)]
        let cast = ["k1": "mara", "k2": "sven"]
        let o = RaceRivals.outcomes(rows, me: "me") { cast[$0] }
        XCTAssertEqual(o["race:cast:mara"], false, "Mara beat you")
        XCTAssertEqual(o["race:cast:sven"], true, "you beat Sven")
        XCTAssertEqual(o["race:k3"], true, "and k3, who didn't finish")
        XCTAssertTrue(RaceRivals.outcomes(rows.map { var r = $0; if r.isYou { r.time = nil }; return r }, me: "me") { cast[$0] }.isEmpty,
                      "no record from a race you didn't finish")
        let book: [String: HeadToHead] = ["race:cast:mara": HeadToHead(wins: 2, losses: 3), "race:cast:sven": HeadToHead(wins: 5, losses: 0),
                                          "race:abc": HeadToHead(wins: 1, losses: 1), "race:once": HeadToHead(wins: 1, losses: 0),
                                          "mara": HeadToHead(wins: 9, losses: 9)]
        XCTAssertEqual(RaceRivals.pick(book), ["race:abc", "race:cast:mara", "race:cast:sven"], "closest first; solo records and one-offs left out")
        XCTAssertEqual(RaceRivals.line(HeadToHead(wins: 3, losses: 2), name: "Mara Bot"), "You lead Mara Bot 3–2")
        XCTAssertEqual(RaceRivals.line(HeadToHead(wins: 2, losses: 3), name: "Mara Bot"), "Mara Bot leads you 3–2")
        XCTAssertEqual(RaceRivals.line(HeadToHead(wins: 2, losses: 2), name: "Mara Bot"), "All square with Mara Bot, 2–2")
    }

    func testAPracticeRaceIsFilledButNeverScores() {
        let p = EventSpec.practice(map: "lakeside", category: .b, now: Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertTrue(p.isPractice)
        XCTAssertTrue(p.isPrivate)
        XCTAssertTrue(FieldFill.fills(p), "bots fill it")
        XCTAssertFalse(p.scoresCategoryPoints, "it never scores")
        XCTAssertEqual(Set(FieldFill.slots(p).map(\.category)), [.b], "at your own category's strength")
        XCTAssertEqual(p.title, "Practice race · Cat B")
        XCTAssertGreaterThan(p.start.timeIntervalSince1970, 1_900_000_000 + 60, "a minute to warm up")
        XCTAssertNotEqual(p.race64, EventSpec.practice(map: "lakeside", category: .b, now: Date(timeIntervalSince1970: 1_900_000_600)).race64)
    }

    func testABotsLookReadsWhatItsDoing() {
        XCTAssertEqual(BotLook.state(power: 400, ftp: 250, flags: [], matches: 0.8), .attacking)
        XCTAssertEqual(BotLook.state(power: 500, ftp: 250, flags: [.sprinting], matches: 0.8), .sprinting)
        XCTAssertEqual(BotLook.state(power: 200, ftp: 250, flags: [.drafting, .sittingIn], matches: 0.8), .sittingIn)
        XCTAssertEqual(BotLook.state(power: 240, ftp: 250, flags: [], matches: 0.8), .onFront)
        XCTAssertEqual(BotLook.state(power: 210, ftp: 250, flags: [], matches: 0.03), .cracked)
        XCTAssertEqual(BotLook.reserveColor(1), 0x3DFF9A)
        XCTAssertEqual(BotLook.reserveColor(0), 0xFF2E4D)
        XCTAssertEqual(BotLook.reserveColor(0.5), 0xFFC43D)
    }
}
