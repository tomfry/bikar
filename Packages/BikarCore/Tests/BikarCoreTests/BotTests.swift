import XCTest
@testable import BikarCore

/// A clock the bots, their nodes and the in-memory switch share.
final class BotClock: @unchecked Sendable {
    var t: Double = 1_000_000
}

final class BotTests: XCTestCase {
    /// Each style answers the road its own way: climbers go harder uphill and rouleurs on the flat, sprinters
    /// surge at a sprint banner and fade on a long climb, puncheurs hit short rises, pace bots hold their W/kg.
    func testBotPowerFollowsTheRoadByStyle() {
        func k(_ style: BotStyle, _ g: Double, climb: Double = 0, done: Double = 0, sprint: Bool = false, racing: Bool = false) -> Double {
            BotBrain.intent(style, BotSituation(grade: g, climbLength: climb, climbDone: done, onSprint: sprint, racing: racing))
        }
        // Uphill against the flat: climbers rise, rouleurs sag.
        XCTAssertGreaterThan(k(.climber, 6, climb: 2000) / k(.climber, 0), 1.2)
        XCTAssertLessThan(k(.rouleur, 6, climb: 2000) / k(.rouleur, 0), 0.95)
        XCTAssertGreaterThan(k(.climber, 6, climb: 2000), k(.rouleur, 6, climb: 2000, done: 1000))
        XCTAssertGreaterThan(k(.rouleur, 0), k(.climber, 0))
        // Rouleurs suffer more the longer a climb goes on.
        XCTAssertLessThan(k(.rouleur, 5, climb: 3000, done: 1500), k(.rouleur, 5, climb: 3000, done: 0))
        // Sprinters: a surge at the banner (bigger in a race), and a fade on a long climb.
        XCTAssertGreaterThan(k(.sprinter, 0, sprint: true), k(.sprinter, 0) * 1.4)
        XCTAssertGreaterThan(k(.sprinter, 0, sprint: true, racing: true), k(.sprinter, 0, sprint: true))
        XCTAssertLessThan(k(.sprinter, 6, climb: 2000, done: 900), k(.sprinter, 0))
        // Puncheurs: hard up a short rise, ordinary on a long one.
        XCTAssertGreaterThan(k(.puncheur, 6, climb: 500), k(.puncheur, 6, climb: 3000) * 1.2)
        // Time-triallists barely change; pace bots hold exactly their W/kg on the flat.
        XCTAssertEqual(k(.timeTrialist, 4, climb: 2000), k(.timeTrialist, 0), accuracy: 0.05)
        XCTAssertEqual(k(.pace, 0), 1)
        var pace = BotBrain(style: .pace, ftp: 2.4 * 70, seed: 1)
        XCTAssertEqual(pace.power(BotSituation(grade: 0), dt: 1), 168, accuracy: 0.01)
        // Every style kicks for the line in a race.
        for s in BotStyle.allCases where s != .pace {
            XCTAssertGreaterThan(BotBrain.intent(s, BotSituation(grade: 0, toFinish: 100, racing: true)), k(s, 0, racing: true), s.rawValue)
        }
        // Attacks burn W′: a brain held over threshold empties and cracks, then rides below threshold.
        var b = BotBrain(style: .puncheur, ftp: 250, seed: 7)
        var p = 0.0
        for i in 0..<400 { p = b.power(BotSituation(grade: 0, toFinish: 200, racing: true, t: Double(i)), dt: 1) }
        XCTAssertLessThan(b.matches, 0.4)
        XCTAssertLessThan(p, 250)
    }

    /// Bot cards carry the bot fields both ways, a card from before bots decodes with none, and a version that
    /// doesn't know the fields reads a bot's card anyway.
    func testBotCardsRoundTripAndOldCardsStillWork() throws {
        let id = Identity.generate(bits: 4)
        let record = BotRecord(key: id.exported.base64EncodedString(), name: "Mara Bot", flag: "CH", style: .climber, seed: 0.5, profile: "mara")
        let card = NetBot.card(record, identity: id, wkg: 3.6, operatorID: "3F2A", network: BikarNetwork.test)
        XCTAssertTrue(card.isBot)
        XCTAssertNil(NameRules.check(card.name))
        let json = JSONWire.encode(card)
        let text = String(decoding: json, as: UTF8.self)
        for key in ["\"bot\":true", "\"botOperator\":\"3F2A\"", "\"botStyle\":\"climber\"", "\"botWkg\":3.6"] {
            XCTAssertTrue(text.contains(key), key)
        }
        let back = try XCTUnwrap(JSONWire.decode(PeerCard.self, json))
        XCTAssertEqual(back, card)
        XCTAssertEqual(back.botStyle.flatMap(BotStyle.init(rawValue:)), .climber)

        // A card from a version before bots (and before the extra kit colours).
        let old = """
        {"accent":16777215,"app":"bikar/1.0","category":"B","flag":"GB","helmet":16053498,"jersey":2286847,"massKg":84,
         "name":"Sam","nameSince":0,"network":"bikar-test-1","pattern":"solid","pow":42,"role":"rider"}
        """
        let oldCard = try XCTUnwrap(JSONWire.decode(PeerCard.self, Data(old.utf8)))
        XCTAssertFalse(oldCard.isBot)
        XCTAssertNil(oldCard.botOperator)
        XCTAssertNil(oldCard.shorts)

        // An older version's card type, without the new fields, still reads a bot's card.
        struct CardV1: Decodable {
            var name: String; var flag: String; var role: String; var jersey: UInt32; var accent: UInt32; var helmet: UInt32
            var pattern: String; var category: String; var massKg: Int; var app: String; var network: String; var pow: UInt64; var nameSince: Double
        }
        let v1 = try XCTUnwrap(JSONWire.decode(CardV1.self, JSONWire.encode(card)))
        XCTAssertEqual(v1.name, "Mara Bot")
        XCTAssertEqual(v1.pow, id.nonce)

        // Results say they're from a bot, and older results without the field still decode.
        let r = ResultMsg(race: 1, map: "lakeside", mode: "Scratch race", name: "Mara Bot", flag: "CH", category: "B", time: 100, laps: 1,
                          place: 1, points: 0, avgPower: 250, best20: 0, best5: 0, series: nil, bot: true)
        XCTAssertEqual(JSONWire.decode(ResultMsg.self, JSONWire.encode(r))?.bot, true)
        let oldResult = #"{"avgPower":200,"best20":0,"best5":0,"category":"C","flag":"GB","laps":1,"map":"london","mode":"Scratch race","name":"Sam","points":0,"race":7}"#
        XCTAssertNil(JSONWire.decode(ResultMsg.self, Data(oldResult.utf8))?.bot)
    }

    /// The fleet's styles follow the mix, adding bots keeps the ones already out, every name passes the filter and
    /// says it's a bot, and the roster brings the same bots back.
    func testFleetMixNamesAndRoster() throws {
        var s = FleetSettings()
        s.count = 60
        s.mix = [BotStyle.climber.rawValue: 3, BotStyle.sprinter.rawValue: 1, BotStyle.pace.rawValue: 0]
        let styles = s.styles()
        XCTAssertEqual(styles.count, 60)
        XCTAssertEqual(styles.filter { $0 == .climber }.count, 45)
        XCTAssertEqual(styles.filter { $0 == .sprinter }.count, 15)
        XCTAssertFalse(styles.contains(.pace))
        var bigger = s
        bigger.count = 90
        XCTAssertEqual(Array(bigger.styles().prefix(60)), styles)
        // W/kg stays in the range; pace bots hold a round figure.
        XCTAssertEqual(s.wkg(seed: 0, style: .climber), s.wkgLow)
        XCTAssertEqual(s.wkg(seed: 1, style: .climber), s.wkgHigh)
        XCTAssertEqual(s.wkg(seed: 0.33, style: .pace), 2.7)

        var taken = Set<String>()
        for style in BotStyle.allCases {
            for _ in 0..<40 {
                let n = BotNames.next(for: style, taken: taken)
                XCTAssertNil(NameRules.check(n.name), n.name)
                XCTAssertTrue(n.name.contains("Bot"), n.name)
                XCTAssertFalse(taken.contains(n.name))
                taken.insert(n.name)
            }
        }
        XCTAssertTrue(taken.contains("Mara Bot"))
        XCTAssertTrue(taken.contains("Unit-7 Bot"))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-roster-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var roster = BotRoster.load(from: dir)
        let first = roster.assign(Array(styles.prefix(8)), bits: 2)
        roster.save(to: dir)
        var again = BotRoster.load(from: dir)
        let second = again.assign(Array(styles.prefix(8)), bits: 2)
        XCTAssertEqual(first.map(\.key), second.map(\.key))
        XCTAssertEqual(first.map(\.name), second.map(\.name))
        XCTAssertEqual(Set(first.map(\.name)).count, 8)
        // The roster holds the bots' private keys: readable by this user only, also when it's saved over an older file.
        let file = dir.appendingPathComponent(BotRoster.fileName)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        again.save(to: dir)
        let mode = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber).intValue
        XCTAssertEqual(mode & 0o777, 0o600)
        XCTAssertEqual(BotRoster.load(from: dir).bots.map(\.key), again.bots.map(\.key))
    }

    /// The roster holds the bots' keys: one that can't be read is set aside, never saved over.
    func testADamagedRosterIsNeverSavedOver() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("bikar-roster-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent(BotRoster.fileName), damaged = Data(#"{"bots": [{"key": "AAAA""#.utf8)
        XCTAssertNil(BotRoster.load(from: dir).problem, "no file yet is no problem")
        try damaged.write(to: file)
        var roster = BotRoster.load(from: dir)
        XCTAssertNotNil(roster.problem)
        XCTAssertTrue(roster.bots.isEmpty)
        let aside = try XCTUnwrap(fm.contentsOfDirectory(atPath: dir.path).first { $0.hasPrefix("bots.unreadable-") })
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(aside)), damaged)
        _ = roster.assign([.climber], bits: 1)
        roster.save(to: dir)
        XCTAssertEqual(BotRoster.load(from: dir).bots.map(\.key), roster.bots.map(\.key), "the new bots are kept")
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(aside)), damaged)
        // One that can't be opened (here a folder of that name) stays where it is, and nothing is saved in its place.
        try fm.removeItem(at: file)
        try fm.createDirectory(at: file, withIntermediateDirectories: false)
        var other = BotRoster.load(from: dir)
        XCTAssertNotNil(other.problem)
        _ = other.assign([.climber], bits: 1)
        other.save(to: dir)
        var isFolder: ObjCBool = false
        XCTAssertTrue(fm.fileExists(atPath: file.path, isDirectory: &isFolder) && isFolder.boolValue)
    }

    /// Two bots on an in-memory network: they go to an event's start pen, wait for the start, ride a one-lap race,
    /// send their crossings and results like phones do, then go back to free riding. A watcher hears it all.
    func testBotsRideARaceFromThePenToTheResult() throws {
        let q = DispatchQueue(label: "test.bots")
        let clock = BotClock()
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        let wt = net.makeTransport()
        wt.now = { clock.t }
        var wcfg = PeerNode.Config()
        wcfg.network = BikarNetwork.test
        wcfg.useDHT = false
        wcfg.useLAN = false
        wcfg.autoTick = false
        wcfg.powBits = 2
        wcfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
        let wid = Identity.generate(bits: 2)
        let watcher = try PeerNode(identity: wid, card: PeerCard.observer(name: "Watcher", network: BikarNetwork.test, pow: wid.nonce),
                                   config: wcfg, transport: wt, queue: q, clock: { clock.t }, wall: { clock.t })

        let event = EventSpec(mode: .scratch, mapID: "lakeside", laps: 1, start: Date(timeIntervalSince1970: clock.t + 60), isPrivate: true, nonce: 99)
        var s = FleetSettings()
        s.count = 2
        s.maps = ["lakeside"]
        s.mix = [BotStyle.sprinter.rawValue: 1, BotStyle.rouleur.rawValue: 1]
        s.wkgLow = 3.0
        s.wkgHigh = 3.6
        s.turnout = 1
        s.useLAN = false
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-bots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let made = LockedBox<[Endpoint]>([])
        let opts = BotEngine.Options(settings: s, operatorID: "TEST", directory: dir, powBits: 2,
                                     makeNode: { id, card, cfg, _ in
                                         let t = net.makeTransport()
                                         t.now = { clock.t }
                                         var c = cfg
                                         // The watcher, and the bots made before this one (in memory, not on 127.0.0.1).
                                         c.seeds = [wt.endpoint] + made.withLock { $0 }
                                         made.withLock { $0.append(t.endpoint) }
                                         return try PeerNode(identity: id, card: card, config: c, transport: t, queue: q, clock: { clock.t }, wall: { clock.t })
                                     },
                                     wall: { clock.t }, events: { _ in [event] }, manual: true)
        let engine = BotEngine(opts)
        try engine.prepare()
        let nodes = engine.nodes
        XCTAssertEqual(nodes.count, 2)
        let heard = LockedBox<(finishes: Set<Data>, results: [Data: ResultMsg], laps: Int)>(([], [:], 0))
        watcher.onEvent = { e in
            switch e {
            case .crossing(let from, let m) where m.race == event.race64:
                heard.withLock {
                    if m.kind == .finish { $0.finishes.insert(from) }
                    if m.kind == .lap { $0.laps += 1 }
                }
            case .result(let from, let m) where m.race == event.race64:
                heard.withLock { $0.results[from] = m }
            default: break
            }
        }
        watcher.start()
        for n in nodes { n.start() }
        q.sync {}

        var sawPen = false, sawRacing = false, backToFree = false
        var elapsed = 0.0
        while elapsed < 2400 {
            clock.t += 0.1
            elapsed += 0.1
            engine.step(dt: 0.1)
            q.sync {
                net.deliver(upTo: clock.t)
                watcher.tick()
                for n in nodes { n.tick() }
            }
            if Int(elapsed * 10) % 10 == 0 {
                let states = watcher.snapshot().peers.compactMap(\.state)
                if states.contains(where: { $0.flags.contains(.inPen) && $0.race == event.race64 }) {
                    sawPen = true
                    XCTAssertLessThan(clock.t, event.start.timeIntervalSince1970 + 3, "in the pen only before the start")
                }
                if states.contains(where: { !$0.flags.contains(.inPen) && $0.race == event.race64 && $0.speed > 5 }) { sawRacing = true }
                let done = heard.withLock { $0.results.count }
                if done == 2, states.count == 2, states.allSatisfy({ $0.race == 0 && $0.speed > 3 }) {
                    backToFree = true
                    break
                }
            }
        }
        q.sync {}
        let h = heard.withLock { $0 }
        XCTAssertTrue(sawPen, "the watcher saw bots in the start pen")
        XCTAssertTrue(sawRacing, "and then racing")
        XCTAssertEqual(h.finishes.count, 2, "both bots crossed the finish")
        XCTAssertGreaterThanOrEqual(h.laps, 2)
        XCTAssertEqual(h.results.count, 2, "both bots sent a result")
        for r in h.results.values {
            XCTAssertEqual(r.bot, true)
            XCTAssertNotNil(r.time)
            XCTAssertGreaterThan(r.time ?? 0, 600)
            XCTAssertEqual(r.map, "lakeside")
            XCTAssertGreaterThan(r.avgPower, 100)
        }
        XCTAssertEqual(Set(h.results.values.compactMap(\.place)), [1, 2], "the bots agree on who won")
        XCTAssertTrue(backToFree, "after the cool-down they ride laps again")
        engine.stop(wait: true)
        watcher.stop()
    }

    /// A fleet shared evenly over the categories, and a calendar race: each bot lines up in its own category's
    /// pen, races its own category's race (its own race ID), and is scored only against that category, so two
    /// bots of different categories both win.
    func testBotsRideTheirOwnCategorysRace() throws {
        // Spread evenly from 2.0 to 4.6 W/kg, two bots on one map are a D and a C.
        var s = FleetSettings()
        s.count = 2
        s.maps = ["lakeside"]
        s.mix = [BotStyle.rouleur.rawValue: 1]
        s.wkgLow = FleetSettings.everyCategory.low
        s.wkgHigh = FleetSettings.everyCategory.high
        s.evenCategories = true
        s.turnout = 1
        s.useLAN = false
        s.womenShare = 0.5
        XCTAssertEqual(s.mapIDs, ["lakeside"])
        XCTAssertEqual(s.categoryPreview(), [.d: 1, .c: 1])
        var eight = s
        eight.count = 8
        XCTAssertEqual(eight.categoryPreview(), [.a: 2, .b: 2, .c: 2, .d: 2], "every category gets the same share")
        for slot in 0..<8 {
            let w = eight.wkg(seed: 0.999, style: .pace, slot: slot)
            XCTAssertEqual(RiderCategory.of(ftp: w, weightKg: 1), eight.categoryBands[slot % 4].category, "rounding never tips a bot over")
        }
        // With every map ticked, the fleet isn't spread a bot or two to a map (most category races would be empty):
        // it rides as many maps as it can give three bots in every category, the calendar's busiest first. Eight
        // bots all ride London; 24 (the default) fill London and Lakeside; a full fleet reaches every map.
        var fleet = eight
        fleet.maps = MapLibrary.multiplayerIDs
        XCTAssertEqual(fleet.botsPerMap, 12)
        XCTAssertEqual(fleet.mapIDs, ["london"])
        XCTAssertEqual(fleet.categoryPreview(map: "london"), [.a: 2, .b: 2, .c: 2, .d: 2])
        XCTAssertEqual(fleet.categoryPreview(map: "lakeside"), [:])
        fleet.count = 24
        XCTAssertEqual(fleet.mapIDs, ["london", "lakeside"])
        for m in fleet.mapIDs { XCTAssertEqual(fleet.categoryPreview(map: m), [.a: 3, .b: 3, .c: 3, .d: 3], m) }
        XCTAssertEqual(FleetSettings().mapIDs, ["london", "lakeside"], "the default fleet")
        fleet.count = FleetSettings.maxBots
        XCTAssertEqual(fleet.mapIDs, EventCalendar.maps, "a full fleet rides every map")
        for m in MapLibrary.multiplayerIDs {
            let p = fleet.categoryPreview(map: m)
            XCTAssertEqual(Set(p.keys), Set(RiderCategory.allCases), m)
            XCTAssertTrue(p.values.allSatisfy { $0 >= FleetSettings.botsPerCategory }, "\(m): \(p)")
        }
        // Ticking fewer maps keeps the fleet to them; a narrower range needs fewer bots to fill a map.
        fleet.maps = ["geant", "neon"]
        XCTAssertEqual(fleet.mapIDs, ["geant", "neon"])
        var narrow = fleet
        narrow.wkgLow = 3.0
        narrow.wkgHigh = 3.6
        XCTAssertEqual(narrow.categoryBands.map(\.category), [.c, .b])
        XCTAssertEqual(narrow.botsPerMap, 6)

        let q = DispatchQueue(label: "test.bots.cats")
        let clock = BotClock()
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        let wt = net.makeTransport()
        wt.now = { clock.t }
        var wcfg = PeerNode.Config()
        wcfg.network = BikarNetwork.test
        wcfg.useDHT = false
        wcfg.useLAN = false
        wcfg.autoTick = false
        wcfg.powBits = 2
        wcfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
        let wid = Identity.generate(bits: 2)
        let watcher = try PeerNode(identity: wid, card: PeerCard.observer(name: "Watcher", network: BikarNetwork.test, pow: wid.nonce),
                                   config: wcfg, transport: wt, queue: q, clock: { clock.t }, wall: { clock.t })
        // A calendar race (not private), so it splits by category, on the map the fleet puts its bots on.
        let event = EventSpec(mode: .scratch, mapID: s.mapIDs[0], laps: 1, start: Date(timeIntervalSince1970: clock.t + 60))
        XCTAssertTrue(event.splitsByCategory)
        let dRace = event.race(for: .d).race64, cRace = event.race(for: .c).race64
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-bots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let made = LockedBox<[Endpoint]>([])
        let opts = BotEngine.Options(settings: s, operatorID: "TEST", directory: dir, powBits: 2,
                                     makeNode: { id, card, cfg, _ in
                                         let t = net.makeTransport()
                                         t.now = { clock.t }
                                         var c = cfg
                                         c.seeds = [wt.endpoint] + made.withLock { $0 }
                                         made.withLock { $0.append(t.endpoint) }
                                         return try PeerNode(identity: id, card: card, config: c, transport: t, queue: q, clock: { clock.t }, wall: { clock.t })
                                     },
                                     wall: { clock.t }, events: { _ in [event] }, manual: true)
        let engine = BotEngine(opts)
        try engine.prepare()
        let nodes = engine.nodes
        let heard = LockedBox<[Data: ResultMsg]>([:])
        watcher.onEvent = { e in
            if case .result(let from, let m) = e { heard.withLock { $0[from] = m } }
        }
        watcher.start()
        for n in nodes { n.start() }
        q.sync {}

        var penRaces = Set<UInt64>(), penSpots: [UInt64: Float] = [:]
        var elapsed = 0.0
        while elapsed < 2400 {
            clock.t += 0.1
            elapsed += 0.1
            engine.step(dt: 0.1)
            q.sync {
                net.deliver(upTo: clock.t)
                watcher.tick()
                for n in nodes { n.tick() }
            }
            if Int(elapsed * 10) % 10 == 0 {
                for p in watcher.snapshot().peers {
                    guard let st = p.state, st.flags.contains(.inPen) else { continue }
                    penRaces.insert(st.race)
                    penSpots[st.race] = st.s
                }
                if heard.withLock({ $0.count }) == 2 { break }
            }
        }
        q.sync {}
        let cats = Set(engine.statuses().map(\.category))
        XCTAssertEqual(cats, ["C", "D"])
        XCTAssertEqual(penRaces, [dRace, cRace], "each bot waited for its own category's race")
        if let d = penSpots[dRace], let c = penSpots[cRace] { XCTAssertLessThan(d, c, "the D pen is behind the C pen") }
        let results = heard.withLock { $0 }
        XCTAssertEqual(results.count, 2)
        for r in results.values {
            XCTAssertEqual(r.race, r.category == "D" ? dRace : cRace, "the result is for its own category's race")
            XCTAssertEqual(r.place, 1, "scored only against its own category, where it rode alone")
            XCTAssertNotNil(r.time)
            XCTAssertNotNil(r.riderAgeBand, "results carry the bot's age band")
        }
        // Half of them women (their build), but no result says so: rankings don't use gender.
        XCTAssertTrue(results.values.allSatisfy { $0.riderGender == nil })
        XCTAssertEqual(Set(engine.statuses().compactMap(\.gender)), [.woman, .man])
        engine.stop(wait: true)
        watcher.stop()
    }

    /// Bots have a gender and an age band: the fleet's women share spread over every map and category, names to
    /// match, a gender kept for good, an age fixed by the bot's ID, all on their cards (UNIT-7 has no gender).
    func testBotsHaveAGenderAndAnAgeBand() throws {
        var s = FleetSettings()
        s.count = 40
        s.maps = ["london", "lakeside"]
        s.wkgLow = FleetSettings.everyCategory.low
        s.wkgHigh = FleetSettings.everyCategory.high
        s.evenCategories = true
        XCTAssertEqual(s.womenFraction, 0.3, "30% women unless the settings say otherwise")
        let women = s.women()
        XCTAssertEqual(women.count, 40)
        XCTAssertTrue((11...13).contains(women.filter { $0 }.count), "\(women.filter { $0 }.count) women of 40")
        var more = s
        more.count = 80
        XCTAssertEqual(Array(more.women().prefix(40)), women, "adding bots keeps the ones already out")
        // Bots go to the maps in turn and, shared evenly, to the categories in turn: the women fall in every
        // category race on every map (five bots in each here, one or two of them women).
        let maps = s.mapIDs.count
        for m in 0..<maps {
            for c in 0..<4 {
                let here = women.indices.filter { $0 % maps == m && ($0 / maps) % 4 == c }
                XCTAssertTrue((1...2).contains(here.filter { women[$0] }.count), "map \(m), category \(c)")
            }
        }
        var none = s
        none.womenShare = 0
        XCTAssertFalse(none.women().contains(true))
        var all = s
        all.womenShare = 1
        XCTAssertFalse(all.women().contains(false))

        // Ages: in the range, fixed by the bot's key, spread over the bands.
        XCTAssertEqual(s.youngest, 20)
        XCTAssertEqual(s.oldest, 75)
        XCTAssertEqual(s.age(seed: 0), 20)
        XCTAssertEqual(s.age(seed: 1), 75)
        XCTAssertEqual(s.age(seed: 0.5), 48)
        let preview = s.agePreview()
        XCTAssertEqual(preview.values.reduce(0, +), 40)
        XCTAssertEqual(Set(preview.keys), Set(AgeBand.allCases), "20 to 75 reaches every band")
        var narrow = s
        narrow.ageLow = 45
        narrow.ageHigh = 40
        XCTAssertEqual(narrow.youngest, 40, "a range the wrong way round still works")
        XCTAssertEqual(Set(narrow.agePreview().keys), [.forties])
        let key = Identity.generate(bits: 2).publicKey
        XCTAssertEqual(FleetSettings.ageSeed(key), FleetSettings.ageSeed(key))
        // A settings file from before has none of this, and takes the defaults.
        let old = try JSONDecoder().decode(FleetSettings.self, from: JSONEncoder().encode(FleetSettings()))
        XCTAssertNil(old.womenShare)
        XCTAssertEqual(old.womenFraction, FleetSettings.defaultWomenShare)
        XCTAssertEqual(old.youngest...old.oldest, FleetSettings.defaultAges)

        // Names to match the gender; UNIT-7 is never a man or a woman.
        var taken = Set<String>()
        for style in BotStyle.allCases {
            for g in RiderGender.allCases {
                for _ in 0..<5 {
                    let n = BotNames.next(for: style, gender: g, taken: taken)
                    XCTAssertEqual(BotNames.gender(of: n.name), g, n.name)
                    XCTAssertNil(NameRules.check(n.name), n.name)
                    taken.insert(n.name)
                }
            }
        }
        XCTAssertTrue(taken.contains("Mara Bot"))
        XCTAssertTrue(taken.contains("Sven Bot"))
        XCTAssertFalse(taken.contains("Unit-7 Bot"))

        // A bot's gender: the one it was made with, else its name's, else a coin its key tosses.
        func rec(_ name: String, _ profile: String? = nil, _ g: RiderGender? = nil) -> BotRecord {
            BotRecord(key: Identity.generate(bits: 2).exported.base64EncodedString(), name: name, flag: "GB", style: .climber, seed: 0.5,
                      profile: profile, gender: g)
        }
        XCTAssertEqual(rec("Mara Bot", "mara").resolvedGender, .woman)
        XCTAssertEqual(rec("Hal Bot", "hal").resolvedGender, .man)
        XCTAssertNil(rec("Unit-7 Bot", "unit7").resolvedGender)
        XCTAssertEqual(rec("Ava Bot 2").resolvedGender, .woman)
        XCTAssertEqual(rec("Ben Bot").resolvedGender, .man)
        XCTAssertNotNil(rec("Sam Bot").resolvedGender, "a name that could be either: its key decides")
        XCTAssertEqual(rec("Sam Bot", nil, .woman).resolvedGender, .woman)
        let oldRecord = #"{"key":"x","name":"Lotte Bot","flag":"NL","style":"rouleur","seed":0.4,"profile":"lotte"}"#
        let decoded = try JSONDecoder().decode(BotRecord.self, from: Data(oldRecord.utf8))
        XCTAssertNil(decoded.gender, "bots kept from before")
        XCTAssertEqual(decoded.resolvedGender, .woman, "go by their name")

        // The roster hands out bots to fit each slot's gender, and keeps the ones that still fit.
        var roster = BotRoster()
        let styles = Array(s.styles().prefix(10)), w = Array(women.prefix(10))
        let first = roster.assign(styles, women: w, bits: 2)
        XCTAssertEqual(first.map { $0.resolvedGender == .woman }, w)
        for b in first { XCTAssertEqual(BotNames.gender(of: b.name), b.resolvedGender, b.name) }
        var moreWomen = s
        moreWomen.womenShare = 0.6
        let w2 = Array(moreWomen.women().prefix(10))
        let second = roster.assign(styles, women: w2, bits: 2)
        XCTAssertEqual(second.map { $0.resolvedGender == .woman }, w2)
        let unchanged = zip(w, w2).filter { $0 == $1 }.count
        XCTAssertEqual(zip(first, second).filter { $0.key == $1.key }.count, unchanged, "every slot that still fits keeps its bot")

        // Cards: the age band (never an age), and no gender (rankings don't use it). Women bots are a little lighter
        // than men of the same style; the same W/kg puts them in the same category.
        let id = Identity.generate(bits: 2)
        let mara = BotRecord(key: id.exported.base64EncodedString(), name: "Mara Bot", flag: "CH", style: .climber, seed: 0.5, profile: "mara")
        let card = NetBot.card(mara, identity: id, wkg: 3.6, operatorID: "3F2A", network: BikarNetwork.test, age: 44)
        XCTAssertNil(card.riderGender)
        XCTAssertEqual(card.riderAgeBand, .forties)
        XCTAssertEqual(card.category, "B")
        XCTAssertEqual(Double(card.massKg), NetBot.bodyMass(.climber, id, woman: true) + 9, accuracy: 1)
        XCTAssertEqual(NetBot.bodyMass(.climber, id, woman: true), NetBot.bodyMass(.climber, id) - 8)
        let unit = BotRecord(key: id.exported.base64EncodedString(), name: "Unit-7 Bot", flag: "DE", style: .timeTrialist, seed: 0.5, profile: "unit7")
        let unitCard = NetBot.card(unit, identity: id, wkg: 3.0, operatorID: "3F2A", network: BikarNetwork.test, age: 30)
        XCTAssertNil(unitCard.gender)
        XCTAssertEqual(unitCard.riderAgeBand, .thirties)
        // A greeting with everything on a bot's card still fits in one packet (the card is its profile; the rest of
        // a greeting is under 250 bytes).
        XCTAssertLessThan(PeerNode.nodeCard(card).profile.count, Wire.maxPacket - 250)
    }
}
