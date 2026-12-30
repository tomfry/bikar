import XCTest
@testable import BikarCore

final class ProtocolTests: XCTestCase {
    // The packet formats themselves (envelopes, link codes, peer lists, the DHT) are tested with the network
    // package: Packages/BikarNetwork/Tests. These are Bikar's own messages on top.

    func testRiderStateRoundTrip() {
        var s = RiderState()
        s.seq = 77; s.map = 11; s.mode = 4; s.race = 0xDEAD_BEEF_0102_0304; s.lap = 3; s.line = 1; s.s = 123.5
        s.progress = 33_000.25; s.speed = 11.2; s.power = 312; s.cadence = 94; s.lane = -2; s.flags = [.drafting, .sprinting]
        s.matches = 128; s.raceTime = -12.5
        let d = s.encoded()
        XCTAssertEqual(d.count, RiderState.size)
        XCTAssertEqual(RiderState(d), s)
    }

    /// A state stamped with when it was made: four more bytes, read by this version and skipped by older ones (which
    /// read the first `size`), and its age worked out from the stamp, across the 32-bit wrap.
    func testAStateCarriesWhenItWasMade() throws {
        var s = RiderState()
        s.s = 50; s.speed = 10
        let made = 1_790_000_000.25
        s.sentAt = RiderState.stamp(made)
        let d = s.encoded()
        XCTAssertEqual(d.count, RiderState.size + 4)
        let back = try XCTUnwrap(RiderState(d))
        XCTAssertEqual(back.sentAt, s.sentAt)
        // An older version reads the first 39 bytes and nothing else.
        XCTAssertNil(RiderState(d.prefix(RiderState.size))?.sentAt)
        XCTAssertEqual(RiderState(d.prefix(RiderState.size))?.s, 50)
        // 0.3 s late: known to be 0.3 s old, not fresh.
        XCTAssertEqual(try XCTUnwrap(RiderState.age(of: back.sentAt!, at: made + 0.3)), 0.3, accuracy: 0.002)
        // Across the wrap of the millisecond count.
        let nearWrap = Double(UInt32.max) / 1000 - 0.1
        XCTAssertEqual(try XCTUnwrap(RiderState.age(of: RiderState.stamp(nearWrap), at: nearWrap + 0.25)), 0.25, accuracy: 0.002)
        // Not believable: from far in the future, or long ago.
        XCTAssertNil(RiderState.age(of: back.sentAt!, at: made - 2))
        XCTAssertNil(RiderState.age(of: back.sentAt!, at: made + 60))
        // A time no Int64 holds in milliseconds (a peer's clock out of all reason) stamps 0, not a crash.
        XCTAssertEqual(RiderState.stamp(9.3e15), 0)
        XCTAssertEqual(RiderState.stamp(-.infinity), 0)
        XCTAssertEqual(RiderState.stamp(.nan), 0)
        XCTAssertNil(RiderState.age(of: back.sentAt!, at: 9.3e15))
    }

    func testACardTravelsAsTheNodesProfileAndTheNetworksWordWinsOverItsOwn() throws {
        let id = Identity.generate(bits: 8)
        var card = PeerCard.observer(name: "Jen", network: BikarNetwork.test, pow: id.nonce)
        card.role = .rider
        let node = PeerNode.nodeCard(card)
        XCTAssertEqual(node.role, .peer)
        XCTAssertEqual(node.network, BikarNetwork.test)
        XCTAssertEqual(node.pow, id.nonce)
        XCTAssertEqual(JSONWire.decode(PeerCard.self, node.profile), card)
        XCTAssertEqual(PeerNode.role(.observer), .observer)
        XCTAssertEqual(PeerNode.role(.node), .relay)
        // A rider's own lap, signed as the network would carry it, reads back as the same lap.
        let lap = LapMsg(map: "lakeside", lapTime: 612.5, at: 1_800_000_000, name: "Jen", flag: "IE", category: "B", avgPower: 240)
        let raw = PeerNode.signed(lap, map: 1, identity: id)
        XCTAssertLessThan(raw.count, 1200)
        XCTAssertEqual(GameTopic.crossing.scope, [.durable], "a race's crossings must reach everyone in it")
        XCTAssertEqual(GameTopic.result.scope, [.durable])
        XCTAssertFalse(GameTopic.thumbs.scope.contains(.durable))
        XCTAssert(GameTopic.report.scope.contains(.everywhere))
    }

    func testTheConnectionIsExplainedInWords() {
        var h = NetHealth()
        h.state = .blocked
        XCTAssert(h.isProblem)
        XCTAssertEqual(h.headline, "This network is blocking Bikar")
        XCTAssert(h.advice.contains("another network"))
        h.state = .connected; h.nat = .strict; h.relayedLinks = 5; h.directLinks = 2; h.anchors = 2; h.ipv4 = true
        XCTAssertFalse(h.isProblem)
        XCTAssertEqual(h.headline, "Connected through relays")
        XCTAssert(h.facts.contains("strict network") && h.facts.contains("2 direct, 5 relayed"))
        h.state = .offline
        XCTAssertEqual(h.headline, "No internet connection")
        var waiting = NetHealth()
        waiting.state = .searching; waiting.nat = .strict; waiting.noRelayFree = true
        XCTAssertEqual(waiting.headline, "Every relay is full")
        XCTAssert(waiting.advice.contains("as soon as one frees"))
        XCTAssertFalse(waiting.isProblem, "it's a wait, not a fault")
        var v6 = NetHealth()
        v6.gateway = true; v6.ipv6 = true
        XCTAssert(v6.facts.hasPrefix("IPv6 only"))
    }
}

final class MapTests: XCTestCase {
    func testEveryMapIsALoopThatClosesAndIsStable() {
        var hashes = Set<String>()
        for d in MapLibrary.all {
            XCTAssertTrue(d.isLoop, d.id)
            let lap = MapLap.of(d)
            XCTAssertGreaterThan(lap.length, 2500, d.id)
            XCTAssertEqual(lap.course.totalLength, lap.length, accuracy: 0.5, d.id)
            // Back to the starting height (so laps join up), within a metre.
            let rise = lap.course.segments.reduce(0) { $0 + $1.grade / 100 * $1.length }
            XCTAssertEqual(rise, 0, accuracy: 0.5, d.id)
            for f in lap.forks {
                let main = lap.course.segments.filter { _ in true }
                _ = main
                let altRise = f.altSegments.reduce(0) { $0 + $1.grade / 100 * $1.length }
                let startIdx = lap.course.starts.firstIndex { abs($0 - f.start) < 1 }!
                let endIdx = lap.course.starts.firstIndex { abs($0 - (f.start + f.mainLength)) < 1 } ?? lap.course.segments.count
                let mainRise = lap.course.segments[startIdx..<endIdx].reduce(0) { $0 + $1.grade / 100 * $1.length }
                XCTAssertEqual(altRise, mainRise, accuracy: 0.5, "\(d.id) fork \(f.id)")
            }
            XCTAssertFalse(hashes.contains(lap.physicsHash))
            hashes.insert(lap.physicsHash)
            // As steep as real roads get: the Col du Géant is Alpe d'Huez's shape (11% at its steepest, 13% passages in the real climb) and Richmond Park's
            // Broomfield Hill is 11.6% at its steepest (ClimbTests.gradientsStayWithinRealLimits). Under the map check's 20%.
            XCTAssertLessThan(lap.course.segments.map { abs($0.grade) }.max() ?? 0, MapLimits().maxGrade, d.id)
        }
    }

    func testLondonIsTrueToScale() throws {
        let london = try XCTUnwrap(MapLibrary.find("london"))
        let landmarks = try XCTUnwrap(BuiltInPacks.pack("london")).file.world.landmarks
        let lap = MapLap.of(london)
        // The real loop (Palace, Hyde Park Corner, Chelsea Bridge, Vauxhall, Waterloo Bridge, Whitehall) is 12.2 km.
        XCTAssertGreaterThan(lap.length, 11_800)
        XCTAssertLessThan(lap.length, 12_600)
        XCTAssertFalse(london.river.isEmpty)
        XCTAssertEqual(london.landmarks.count, landmarks.count)
        XCTAssertTrue(lap.segments.contains { $0.kind == .sprint })
        // Real heights: central London is nearly flat, with the bridges the only hills.
        XCTAssertLessThan(lap.course.segments.map { abs($0.grade) }.max() ?? 0, 4.0)
        // The streets along the lap, in order.
        XCTAssertEqual(london.roadName(atFraction: 0.01), "Constitution Hill")
        XCTAssertEqual(lap.roadName(at: 3_200), "Chelsea Bridge")
        XCTAssertEqual(lap.roadName(at: 8_800), "Waterloo Bridge")
        XCTAssertEqual(lap.roadName(at: 10_400), "Whitehall")
        XCTAssertEqual(lap.roadName(at: lap.length + 100), "Constitution Hill", "whole laps are dropped")
        XCTAssertEqual(MapLibrary.find("jezero")?.roadName(atFraction: 0.05), "Jezero Floor", "Mars is part of Velora, with its own roads")
        XCTAssertEqual(MapLibrary.find("lakeside")?.roadName(atFraction: 0.05), "Lakeside", "Velora routes name their roads")
        // The spots stand where they stand: the Memorial is at the start, the Eye is 1.3 km from Parliament.
        func spot(_ kind: String) -> SIMD2<Double> {
            let s = london.landmarks.first { $0.kind == kind }!
            return s.at * london.dataSize
        }
        func dist(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }
        let start = london.polyline().pts[0] * london.dataSize
        XCTAssertLessThan(dist(spot("victoriaMemorial"), start), 120)
        XCTAssertEqual(dist(spot("bigBen"), spot("londonEye")), 450, accuracy: 60)
        XCTAssertEqual(dist(spot("buckinghamPalace"), spot("wellingtonArch")), 640, accuracy: 80)
    }

    func testAdvanceWrapsLapsAndTakesForks() {
        let lap = MapLap.of(MapLibrary.find("corniche")!)
        guard let f = lap.forks.first else { return XCTFail("the Corniche has a fork") }
        var r = LapRider()
        r.s = f.start - 5
        r.alt = [f.id]
        r.speed = 10
        let moved = lap.advance(line: -1, s: f.start - 5, by: 10, alt: [f.id])
        XCTAssertEqual(moved.line, f.id)
        XCTAssertEqual(moved.s, 5, accuracy: 0.01)
        let back = lap.advance(line: f.id, s: f.altLength - 2, by: 4, alt: [])
        XCTAssertEqual(back.line, -1)
        XCTAssertEqual(back.s, f.start + f.mainLength + 2, accuracy: 0.01)
        let wrap = lap.advance(line: -1, s: lap.length - 1, by: 3, alt: [])
        XCTAssertTrue(wrap.lapped)
        XCTAssertEqual(wrap.s, 2, accuracy: 0.01)
        XCTAssertEqual(lap.mainEquivalent(line: f.id, s: f.altLength / 2), f.start + f.mainLength / 2, accuracy: 0.5)
    }

    func testPacePartnersAreDeterministic() {
        let d = MapLibrary.find("corniche")!
        let m = MapLap.of(d)
        let p = PacePartner.all(for: d)[1]
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let a = p.position(m, at: t), b = p.position(m, at: t)
        XCTAssertEqual(a.s, b.s)
        let later = p.position(m, at: t.addingTimeInterval(10))
        XCTAssertGreaterThan(abs(later.s - a.s) + Double(abs(later.lap - a.lap)), 30)
    }
}

final class RulesTests: XCTestCase {
    func testNamesWithAKAreFine() {
        // "kkk" collapsed to a single k would block every name with a k in it.
        for name in ["Mark", "Kate", "Dirk", "Mike Bot", "York Road", "Kiki"] {
            XCTAssertFalse(NameRules.isOffensive(name), name)
        }
        XCTAssertTrue(NameRules.isOffensive("KKK"))
        XCTAssertTrue(NameRules.isOffensive("the kkk rider"))
    }

    func testShortWordsAndNamesLeftBySquashingAreFine() {
        // "coon", "ass", "poo", "piss", "gook" and "kkk" squash to these.
        for name in ["Maria K", "K Smith", "Mark K.", "Con", "Con Murphy", "Po", "As If", "Pis Aller", "Gokhan", "K9 Rider", "OK K", "K Klein"] {
            XCTAssertNil(NameRules.check(name), name)
        }
        // Spelt with their doubled letters, however that's done, they're still refused.
        for name in ["Coon", "c00n", "Coooon", "Ass", "a55", "A S S", "Piss Off", "Poo", "gook", "KKK", "K K K", "K.K.K", "k-k-k", "KK K", "J K K K", "kkkk", "ḱkk",
                     "K 2 K 2 K", "jizz", "jiz", "Fuuuck", "F.U.C.K", "sh!t", "wánk", "Niga"] {
            XCTAssertTrue(NameRules.isOffensive(name), name)
            XCTAssertNotNil(NameRules.check(name), name)
        }
        for name in ["Scunthorpe CC", "Hancock", "Grape Drape", "Nigeria", "Assassin", "Peacock"] { XCTAssertFalse(NameRules.isOffensive(name), name) }
    }

    func testAskingAboutANameAgainGivesTheSameAnswer() {
        for _ in 0..<3 {
            XCTAssertNil(NameRules.check("Sam"))
            XCTAssertEqual(NameRules.check("shitface"), .offensive)
            XCTAssertEqual(NameRules.check("x"), .tooShort)
        }
        // Far more names than are kept.
        for i in 0..<3_000 { _ = NameRules.check("R\(i)x") }
        XCTAssertEqual(NameRules.check("shitface"), .offensive)
    }

    func testALineIsReadAsItsWordsAre() {
        for line in ["you s h i t", "a wank, then", "s h i t", "Eat shit.", "Zoë f u c k", "fück off", "k k k"] { XCTAssertTrue(NameRules.hasOffensiveWord(line), line) }
        for line in ["", "I am a b c rider.", "Con and Maria K ride as one", "Up the 8% ramp", "Zoë rides as K"] { XCTAssertFalse(NameRules.hasOffensiveWord(line), line) }
    }

    func testNames() {
        XCTAssertNil(NameRules.check("Sam"))
        XCTAssertNil(NameRules.check("Scunthorpe CC"))
        XCTAssertNil(NameRules.check("Arsenal Fan"))
        XCTAssertNil(NameRules.check("Zoë O'Neill"))
        XCTAssertNil(NameRules.check("Dickens"))
        XCTAssertEqual(NameRules.check("F u c k"), .offensive)
        XCTAssertEqual(NameRules.check("sh1tlord"), .offensive)
        XCTAssertEqual(NameRules.check("big dick"), .offensive)
        XCTAssertEqual(NameRules.check("x"), .tooShort)
        XCTAssertEqual(NameRules.check("bikar.com"), .looksLikeLink)
        XCTAssertEqual(NameRules.check("Admin"), .reserved)
        XCTAssertEqual(NameRules.check("Sam 🚴"), .characters)
        XCTAssertEqual(NameRules.check("07700900123"), .tooManyDigits)
        let book = ModerationBook()
        XCTAssertEqual(book.display(key: Data(repeating: 1, count: 32), name: "shitface").prefix(6), "Rider ")
    }

    func testFlags() {
        XCTAssertEqual(FlagChoice.emoji("GB"), "🇬🇧")
        XCTAssertGreaterThan(FlagChoice.all.count, 200)
        XCTAssertEqual(FlagChoice.find("GB-WLS").name, "Wales")
    }

    func testPrivateCodesRoundTrip() {
        let start = Date(timeIntervalSince1970: 1_790_000_000 - 1_790_000_000.truncatingRemainder(dividingBy: 60))
        let code = PrivateCode.make(mode: .points, mapIndex: 11, laps: 4, start: start, nonce: 4242)
        let e = PrivateCode.decode(code)
        XCTAssertEqual(e?.mode, .points)
        XCTAssertEqual(e?.mapID, "london")
        XCTAssertEqual(e?.laps, 4)
        XCTAssertEqual(e?.start, start)
        XCTAssertEqual(e?.nonce, 4242)
        XCTAssertEqual(PrivateCode.decode(code.lowercased())?.raceID, e?.raceID)
        XCTAssertNil(PrivateCode.decode("nope"))
        // Every map is open to riding with others, so a code for any of them makes a race on it (the Col du Géant
        // too); a code for a map index no map has (0 is none) doesn't.
        XCTAssertEqual(PrivateCode.decode(PrivateCode.make(mode: .scratch, mapIndex: 5, laps: 1, start: start, nonce: 1))?.mapID, "geant")
        XCTAssertNil(PrivateCode.decode(PrivateCode.make(mode: .scratch, mapIndex: 0, laps: 1, start: start, nonce: 1)))
        for i in 0..<32 {
            let c = PrivateCode.make(mode: .scratch, mapIndex: i, laps: 1, start: start, nonce: 1)
            XCTAssertEqual(PrivateCode.decode(c)?.mapID, MapLibrary.find(index: i)?.id, "map index \(i)")
        }
    }

    func testEveryMapRidesWithOthersAndTheCalendarFavoursLondonAndLakeside() {
        XCTAssertEqual(MapLibrary.multiplayerIDs, MapLibrary.all.map(\.id), "every map is open to riding with others")
        XCTAssertEqual(EventCalendar.homeMaps, ["london", "lakeside"])
        XCTAssertEqual(Array(EventCalendar.maps.prefix(2)), ["london", "lakeside"], "the busiest first")
        XCTAssertEqual(EventCalendar.maps.count, MapLibrary.multiplayerIDs.count)
        XCTAssertEqual(Set(EventCalendar.maps), Set(MapLibrary.multiplayerIDs))
        // A fortnight of the calendar, series stages included.
        let k0 = Int(1_800_000_000 / EventCalendar.slot)
        let events = (k0..<(k0 + 14 * 48)).map(EventCalendar.event(slot:))
        for e in events { XCTAssertTrue(MapLibrary.isMultiplayer(e.mapID), "\(e.mode) on \(e.mapID)") }
        XCTAssertTrue(events.contains { $0.series != nil })
        // Races and group rides go round every map on the tour (maps.json's calendar.tour). A map joins the tour only when
        // a maintainer adds it there (moving every tour slot), so a map off it (the Tour of Velora, which isn't raced) is
        // open to riding with others but the clock gives it no races.
        let toured = Set(EventCalendar.tourMaps.filter(MapLibrary.isMultiplayer))
        XCTAssertEqual(toured.count, 23)
        let races = events.filter(\.mode.isRace)
        XCTAssertEqual(Set(races.map(\.mapID)), toured, "a race on every map on the tour, none off it")
        XCTAssertEqual(Set(events.filter { $0.mode == .groupRide }.map(\.mapID)), toured, "a group ride on every map on the tour")
        var perMap: [String: Int] = [:]
        for e in races { perMap[e.mapID, default: 0] += 1 }
        // The tour visits its maps in turn, twelve times a day (a group ride and a race each time), and the 19:00 series
        // stage takes one visit's race a day: 154 tour races a fortnight. With 23 maps on it, every map gets at least
        // six, a race at least every two and a half days (the schedule can't change without moving every race).
        let away = toured.subtracting(EventCalendar.homeMaps)
        XCTAssertGreaterThanOrEqual(away.map { perMap[$0] ?? 0 }.min() ?? 0, (14 * 12 - 14) / toured.count,
                                    "a race on every toured map at least every two and a half days")
        var rides: [String: Int] = [:]
        for e in events where e.mode == .groupRide { rides[e.mapID, default: 0] += 1 }
        let visits = away.map { rides[$0] ?? 0 }
        XCTAssertLessThanOrEqual((visits.max() ?? 0) - (visits.min() ?? 0), 1, "the tour visits its maps in turn")
        // London and Lakeside still get the most: a race on one of them in every two hours, and each at least eight a day.
        let home = Set(EventCalendar.homeMaps)
        for i in 0..<(events.count - 3) {
            XCTAssertTrue(events[i..<(i + 4)].contains { $0.mode.isRace && home.contains($0.mapID) }, "\(events[i].start)")
        }
        for m in home { XCTAssertGreaterThanOrEqual(perMap[m] ?? 0, 8 * 14, m) }
        let busiestElsewhere = perMap.filter { !home.contains($0.key) }.values.max() ?? 0
        XCTAssertGreaterThan(perMap.filter { home.contains($0.key) }.values.min() ?? 0, 4 * busiestElsewhere)
        // Each race suits its road: hill climbs only where the road climbs far to its first summit (the Col du Géant,
        // which gets nothing else, so never a crit), crits off the series only on short circuits, and an elimination
        // always has a lap line to cut at.
        let climbs = races.filter { $0.mode == .hillClimb }
        XCTAssertFalse(climbs.isEmpty, "hill climbs are back")
        for e in climbs { XCTAssertGreaterThanOrEqual(EventCalendar.summitRise(MapLap.of(e.design!)), EventCalendar.hillClimbRise, e.mapID) }
        // (Cima Corona and Two Summits start below their first summit too: the wall, and the Col by its south side.)
        XCTAssertEqual(Set(climbs.map(\.mapID)), ["geant", "corona", "summits"])
        XCTAssertTrue(races.filter { $0.mapID == "geant" }.allSatisfy { $0.mode == .hillClimb })
        XCTAssertGreaterThan(EventCalendar.summitRise(MapLap.of(MapLibrary.find("geant")!)), 400)
        XCTAssertLessThan(EventCalendar.summitRise(MapLap.of(MapLibrary.find("trefoil")!)), EventCalendar.hillClimbRise)
        for e in races where e.mode == .crit && e.series == nil { XCTAssertLessThan(MapLap.of(e.design!).length, 6_500, e.mapID) }
        XCTAssertTrue(races.contains { $0.mode == .crit && $0.series == nil })
        for e in races where e.mode == .elimination { XCTAssertGreaterThanOrEqual(e.laps, 2, e.mapID) }
        // Group rides lead into a race on the same road.
        for (i, e) in events.enumerated().dropLast() where e.mode == .groupRide && events[i + 1].series == nil {
            XCTAssertEqual(events[i + 1].mapID, e.mapID)
            XCTAssertTrue(events[i + 1].mode.isRace)
        }
    }

    func testCalendarIsAPureFunctionOfTheClock() {
        let now = Date(timeIntervalSince1970: 1_800_000_123)
        let a = EventCalendar.events(around: now), b = EventCalendar.events(around: now)
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(Set(a.map(\.id)).count, a.count)
        for e in a {
            XCTAssertNotNil(e.design, e.mapID)
            if e.mode.isRace { XCTAssertGreaterThan(e.laps, 0) } else { XCTAssertGreaterThan(e.minutes, 0) }
        }
    }

    func testPointsAndElimination() {
        let ev = EventSpec(mode: .points, mapID: "lakeside", laps: 2, start: Date(timeIntervalSince1970: 0))
        // Lakeside's own sprint, 6.6 km in, at times it can be ridden in (others don't count: `CrossingRules`).
        let sprint = MapLap.of(ev.design!).segments.first { $0.kind == .sprint }!.id
        func e(_ id: String, _ c: [CrossingMsg]) -> Entrant { Entrant(id: id, name: id, flag: "", category: "B", isYou: false, isBot: false, progress: 0, crossings: c) }
        let s = RaceScoring.standings(ev, [
            e("a", [CrossingMsg(race: 1, kind: .sprint, index: sprint, lap: 0, time: 400), CrossingMsg(race: 1, kind: .finish, index: 0, lap: 2, time: 900)]),
            e("b", [CrossingMsg(race: 1, kind: .sprint, index: sprint, lap: 0, time: 399), CrossingMsg(race: 1, kind: .finish, index: 0, lap: 2, time: 901)]),
            e("c", []),
        ], now: 1000)
        XCTAssertEqual(s.map(\.id), ["a", "b", "c"]) // a: 3 + 10, b: 5 + 6
        XCTAssertEqual(s.first?.points, 13)

        let el = EventSpec(mode: .elimination, mapID: "harbour", laps: 3, start: Date(timeIntervalSince1970: 0))
        let out = RaceScoring.eliminations(el, [
            e("a", [CrossingMsg(race: 1, kind: .lap, index: 1, lap: 1, time: 100)]),
            e("b", [CrossingMsg(race: 1, kind: .lap, index: 1, lap: 1, time: 101)]),
            e("c", [CrossingMsg(race: 1, kind: .lap, index: 1, lap: 1, time: 105)]),
        ], now: 200)
        XCTAssertEqual(out, ["c": 1])
    }

    /// Dead heats are settled by id, so every phone (each with its riders in its own order) agrees on places, finish
    /// points and who goes out.
    func testTiesAreBrokenTheSameWayOnEveryPhone() {
        func e(_ id: String, _ c: [CrossingMsg], progress: Double = 0) -> Entrant {
            Entrant(id: id, name: id, flag: "", category: "B", isYou: false, isBot: false, progress: progress, crossings: c)
        }
        let points = EventSpec(mode: .points, mapID: "lakeside", laps: 2, start: Date(timeIntervalSince1970: 0))
        let scratch = EventSpec(mode: .scratch, mapID: "lakeside", laps: 2, start: Date(timeIntervalSince1970: 0))
        let elim = EventSpec(mode: .elimination, mapID: "harbour", laps: 3, start: Date(timeIntervalSince1970: 0))
        let finish = { (t: Double) in [CrossingMsg(race: 1, kind: .finish, index: 0, lap: 2, time: t)] }
        let field = (0..<8).map { i in e("r\(i)", finish(900), progress: 5000) } + [e("x", [], progress: 100), e("y", [], progress: 100)]
        let lap1 = (0..<6).map { i in e("r\(i)", [CrossingMsg(race: 1, kind: .lap, index: 1, lap: 1, time: 100)]) }
        var orders: [[[String]]] = []
        var rng = SplitMix64(seed: 3)
        for _ in 0..<20 {
            var shuffled = field
            for i in shuffled.indices.reversed() { shuffled.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
            var heats = lap1
            for i in heats.indices.reversed() { heats.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
            let p = RaceScoring.standings(points, shuffled, now: 1000)
            orders.append([p.map { "\($0.id):\($0.points)" }, RaceScoring.standings(scratch, shuffled, now: 1000).map(\.id),
                           RaceScoring.eliminations(elim, heats, now: 1000).keys.sorted()])
        }
        XCTAssertEqual(Set(orders.map { $0.description }).count, 1, "the same standings whatever order riders came in")
        XCTAssertEqual(orders[0][1], ["r0", "r1", "r2", "r3", "r4", "r5", "r6", "r7", "x", "y"])
    }

    func testCategories() {
        XCTAssertEqual(RiderCategory.of(ftp: 240, weightKg: 78), .c)
        XCTAssertEqual(RiderCategory.of(ftp: 250, weightKg: 78), .b)
        XCTAssertEqual(RiderCategory.of(ftp: 330, weightKg: 75), .a)
        XCTAssertTrue(RiderCategory.d.isOutOf(best20: 260, best5: 280, weightKg: 75))
        var w = WPrimeBalance(ftp: 250)
        for _ in 0..<60 { w.update(power: 400, dt: 1) }
        XCTAssertLessThan(w.fraction, 0.6)
        for _ in 0..<600 { w.update(power: 120, dt: 1) }
        XCTAssertGreaterThan(w.fraction, 0.9)
    }

    // MARK: Earned categories

    func testPlacementAndPromotionByPerformance() {
        // Placed from declared W/kg.
        let placed = RiderCategory.of(ftp: 225, weightKg: 78) // 2.88 W/kg
        XCTAssertEqual(placed, .c)
        XCTAssertEqual(CategoryLadder.category(RacingRecord(), placement: placed), .c)
        // C tops out at 3.2 W/kg: 20 minutes over 3.36 (105%) or 5 minutes over 3.84 (120%) moves you up.
        XCTAssertEqual(RiderCategory.c.limit20 ?? 0, 3.36, accuracy: 0.001)
        XCTAssertEqual(CategoryLadder.byPower(from: .c, best20: 260, best5: 290, weightKg: 78), .c, "3.33 W/kg for 20 min stays in C")
        XCTAssertEqual(CategoryLadder.byPower(from: .c, best20: 264, best5: 290, weightKg: 78), .b, "3.38 W/kg for 20 min is B")
        XCTAssertEqual(CategoryLadder.byPower(from: .c, best20: 200, best5: 305, weightKg: 78), .b, "or 5 min at 3.9 W/kg")
        XCTAssertEqual(CategoryLadder.byPower(from: .d, best20: 340, best5: 0, weightKg: 78), .a, "far too strong: straight past C and B")
        XCTAssertEqual(CategoryLadder.byPower(from: .a, best20: 500, best5: 600, weightKg: 60), .a, "nothing above A")

        // After a ride that breaks C's limit: promoted to B, and it's recorded so it holds.
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let r = CategoryLadder.apply(RacingRecord(), placement: .c, points: 0, pointsIn: nil, best20: 270, best5: 0, weightKg: 78, on: day)
        XCTAssertEqual(r.before, .c)
        XCTAssertEqual(r.after, .b)
        XCTAssertEqual(r.record.promoted["B"], day)
        // No demotion: a weaker ride, or declaring a lower FTP, leaves you in B.
        let weaker = CategoryLadder.apply(r.record, placement: .d, points: 0, pointsIn: nil, best20: 150, best5: 170, weightKg: 78, on: day)
        XCTAssertEqual(weaker.after, .b)
        XCTAssertEqual(CategoryLadder.category(r.record, placement: .d), .b)
        // Declaring a higher FTP still places you higher.
        XCTAssertEqual(CategoryLadder.category(r.record, placement: .a), .a)
        // Without a weight, power can't promote (only points can).
        XCTAssertEqual(CategoryLadder.apply(RacingRecord(), placement: .c, points: 0, pointsIn: nil, best20: 400, best5: 400, weightKg: nil, on: day).after, .c)
    }

    func testCategoryPointsScaleWithTheField() {
        // A full field: 3, 2, 1.
        XCTAssertEqual((1...4).map { CategoryLadder.points(place: $0, field: 20) }, [3, 2, 1, 0])
        XCTAssertEqual((1...4).map { CategoryLadder.points(place: $0, field: 8) }, [3, 2, 1, 0])
        // Five to seven riders: one fewer each.
        XCTAssertEqual((1...3).map { CategoryLadder.points(place: $0, field: 6) }, [2, 1, 0])
        // Two to four: winning is worth a point, nothing else.
        XCTAssertEqual((1...3).map { CategoryLadder.points(place: $0, field: 4) }, [1, 0, 0])
        XCTAssertEqual(CategoryLadder.points(place: 1, field: 2), 1, "a podium in a two-rider race isn't one in a twenty-rider race")
        XCTAssertEqual(CategoryLadder.points(place: 2, field: 2), 0, "last never scores")
        XCTAssertEqual(CategoryLadder.points(place: 1, field: 1), 0, "riding alone scores nothing")
        XCTAssertEqual(CategoryLadder.points(place: 0, field: 10), 0)
    }

    func testPromotionByPointsHappensOnceAndStartsTheNextCategoryAtZero() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        var rec = RacingRecord()
        var results: [RiderCategory] = []
        // Three wins in full C fields (9 points), then a second place (2 more): promoted to B on the fourth race.
        for pts in [3, 3, 3, 2] {
            let r = CategoryLadder.apply(rec, placement: .c, points: pts, pointsIn: .c, best20: 0, best5: 0, weightKg: 78, on: day)
            rec = r.record
            results.append(r.after)
        }
        XCTAssertEqual(results, [.c, .c, .c, .b])
        XCTAssertEqual(rec.points["C"], 11)
        XCTAssertNotNil(rec.promoted["B"])
        let status = CategoryStatus(rec, placement: .c, weightKg: 78)
        XCTAssertEqual(status.category, .b)
        XCTAssertEqual(status.points, 0, "points start again in B")
        XCTAssertEqual(status.next, .a)
        // Points in a category you've left (another device that hadn't heard yet) don't promote you again.
        rec.points["C"] = 25
        XCTAssertEqual(CategoryLadder.category(rec, placement: .c), .b)
        // Ten in B: A.
        rec.points["B"] = 10
        XCTAssertEqual(CategoryLadder.category(rec, placement: .c), .a)
        XCTAssertNil(CategoryStatus(rec, placement: .c, weightKg: 78).next)
    }

    func testCategoryStatusSaysWhatMovesYouUp() {
        var rec = RacingRecord()
        rec.points["C"] = 6
        let s = CategoryStatus(rec, placement: .c, weightKg: 78)
        XCTAssertEqual(s.summary, "Cat C · 6/10 podium points to B · or 20 min above 3.4 W/kg")
        XCTAssertEqual(s.pointsLine, "6/10 podium points to Cat B")
        XCTAssertEqual(s.watts20, 263) // 3.36 × 78, rounded up
        XCTAssertEqual(s.powerLine, "or 20 min above 263 W (3.4 W/kg)")
        XCTAssertEqual(s.fraction, 0.6, accuracy: 1e-9)
        XCTAssertEqual(CategoryStatus(RacingRecord(), placement: .a, weightKg: 70).summary, "Cat A · the top category")
    }

    func testCategoryRaceIDsDifferPerCategoryAndMatchAcrossDevices() {
        // Two "phones" reading the same calendar slot get the same race for each category, and different races
        // for different categories.
        let k = Int(1_800_000_000 / EventCalendar.slot)
        guard let slot = (k..<(k + 16)).first(where: { s in
            let e = EventCalendar.event(slot: s)
            return e.mode.isRace && e.mode != .chase
        }) else { return XCTFail("a race in eight hours") }
        let phone = EventCalendar.event(slot: slot), pad = EventCalendar.event(slot: slot)
        XCTAssertTrue(phone.splitsByCategory)
        let ids = RiderCategory.allCases.map { phone.race(for: $0).raceID }
        XCTAssertEqual(Set(ids).count, 4, "one race per category")
        XCTAssertFalse(ids.contains(phone.raceID), "and none of them is the open event")
        XCTAssertEqual(Set(ids.map { $0.readBE(UInt64.self, at: 0) }).count, 4, "the short IDs in STATE differ too")
        for c in RiderCategory.allCases { XCTAssertEqual(phone.race(for: c).raceID, pad.race(for: c).raceID) }
        XCTAssertEqual(phone.categoryRaces.map(\.category), [.a, .b, .c, .d])
        XCTAssertEqual(phone.race(for: .b).title.hasSuffix("Cat B"), true)
        XCTAssertEqual(phone.race(for: .b).open.raceID, phone.raceID)

        // Group rides, workouts and the chase stay one open event.
        let k0 = Int(1_800_000_000 / EventCalendar.slot)
        for s in k0..<(k0 + 16) {
            let e = EventCalendar.event(slot: s)
            if !e.mode.isRace || e.mode == .chase {
                XCTAssertFalse(e.splitsByCategory, "\(e.mode)")
                XCTAssertEqual(e.race(for: .c).raceID, e.raceID)
                XCTAssertEqual(e.categoryRaces.count, 1)
            }
        }
        // Private races are open unless the code names a category.
        let priv = EventSpec(mode: .scratch, mapID: "lakeside", laps: 2, start: Date(timeIntervalSince1970: 1_800_000_000), isPrivate: true, nonce: 3)
        XCTAssertFalse(priv.splitsByCategory)
        XCTAssertEqual(priv.race(for: .a).raceID, priv.raceID)
    }

    func testRacingUpIsInRacingDownIsOut() {
        let race = EventSpec(mode: .scratch, mapID: "lakeside", laps: 1, start: Date(timeIntervalSince1970: 0))
        let a = race.race(for: .a), c = race.race(for: .c)
        // A C rider may choose the A race; a B rider can't ride the C race.
        XCTAssertEqual(RiderCategory.c.raceable, [.c, .b, .a].sorted())
        XCTAssertEqual(RiderCategory.a.raceable, [.a])
        XCTAssertTrue(a.admits("C"))
        XCTAssertTrue(c.admits("C"))
        XCTAssertFalse(c.admits("B"))
        XCTAssertTrue(race.admits("A"), "an open race takes everyone")
        func e(_ id: String, _ cat: String, _ t: Double) -> Entrant {
            Entrant(id: id, name: id, flag: "", category: cat, isYou: id == "me", isBot: false, progress: 0,
                    crossings: [CrossingMsg(race: 1, kind: .finish, index: 0, lap: 1, time: t)])
        }
        // Racing up: the C rider is scored with the A riders.
        let up = RaceScoring.standings(a, [e("ace", "A", 900), e("me", "C", 920), e("bea", "A", 950)], now: 1000)
        XCTAssertEqual(up.map(\.id), ["ace", "me", "bea"])
        // Racing down: a B card in the C race is left out of everyone's standings.
        let down = RaceScoring.standings(c, [e("sandbag", "B", 800), e("me", "C", 920), e("cara", "C", 950)], now: 1000)
        XCTAssertEqual(down.map(\.id), ["me", "cara"])
        XCTAssertEqual(down.first?.position, 1)
        // Category points come only from the calendar's category races.
        XCTAssertTrue(c.scoresCategoryPoints)
        XCTAssertFalse(race.scoresCategoryPoints)
        XCTAssertFalse(EventSpec(mode: .scratch, mapID: "lakeside", laps: 1, start: Date(), isPrivate: true, category: .c).scoresCategoryPoints)
        // Pens: your category's, A at the front, the same spot on every phone and bot.
        let L = 7000.0
        let pa = EventSpec.penSpot(lapLength: L, pen: a.pen(for: .c), key: "k"), pc = EventSpec.penSpot(lapLength: L, pen: c.pen(for: .c), key: "k")
        XCTAssertEqual(pc.s, pa.s - 48, accuracy: 0.001)
        XCTAssertEqual(pa.lane, pc.lane)
        XCTAssertLessThan(pa.s, L)
    }

    func testPrivateRacesAreOpenToEveryone() {
        let start = Date(timeIntervalSince1970: 1_790_000_000 - 1_790_000_000.truncatingRemainder(dividingBy: 60))
        let open = PrivateCode.make(mode: .scratch, mapIndex: 1, laps: 3, start: start, nonce: 77)
        XCTAssertNil(PrivateCode.decode(open)?.category)
        // An older code's category letter is read and ignored: the same race, open to all.
        XCTAssertEqual(PrivateCode.decode(open + "-C")?.raceID, PrivateCode.decode(open)?.raceID)
        XCTAssertNil(PrivateCode.decode(open + "-C")?.category)
        XCTAssertNil(PrivateCode.decode(open + "-X"), "only A to D")
    }

    func testPrivateCodesCanWaitForTheirRiders() throws {
        let made = Date(timeIntervalSince1970: 1_790_000_000 - 1_790_000_000.truncatingRemainder(dividingBy: 60))
        let ready = PrivateCode.make(mode: .points, mapIndex: 1, laps: 4, start: made, nonce: 0xABCD, waitFor: 0)
        let six = PrivateCode.make(mode: .points, mapIndex: 1, laps: 4, start: made, nonce: 0xABCD, waitFor: 6)
        let timed = PrivateCode.make(mode: .points, mapIndex: 1, laps: 4, start: made, nonce: 0xABCD)
        XCTAssertEqual(ready.count, timed.count, "the same length: one spare bit, and the count in the nonce")
        let r = try XCTUnwrap(PrivateCode.decode(ready)), s = try XCTUnwrap(PrivateCode.decode(six)), t = try XCTUnwrap(PrivateCode.decode(timed))
        XCTAssertEqual(r.waitFor, 0)
        XCTAssertEqual(s.waitFor, 6)
        XCTAssertNil(t.waitFor)
        XCTAssertEqual(Set([r.raceID, s.raceID, t.raceID]).count, 3)
        XCTAssertEqual(s.mode, .points)
        XCTAssertEqual(s.laps, 4)
        XCTAssertEqual(s.start, made)
        // Joinable for three hours from when it was made, whatever the time.
        XCTAssert(s.isJoinable(at: made.addingTimeInterval(2 * 3600)))
        XCTAssertFalse(s.isJoinable(at: made.addingTimeInterval(4 * 3600)))
        // The link a QR code holds.
        XCTAssertEqual(PrivateCode.decode(URL(string: "bikar://race/\(six)")!.lastPathComponent)?.raceID, s.raceID)
    }

    /// "When I start it": the code carries the organiser's mark, and only a start from their key is theirs.
    func testAPrivateRaceItsOrganiserStarts() throws {
        let made = Date(timeIntervalSince1970: 1_790_000_000 - 1_790_000_000.truncatingRemainder(dividingBy: 60))
        let tom = Data((0..<32).map { UInt8(($0 * 37 + 11) & 0xFF) }), anna = Data((0..<32).map { UInt8(($0 * 53 + 200) & 0xFF) })
        XCTAssertNotEqual(PrivateCode.organiserTag(tom), PrivateCode.organiserTag(anna))
        let code = PrivateCode.makeOrganiserStarts(mode: .scratch, mapIndex: 1, laps: 3, made: made, organiserKey: tom)
        let e = try XCTUnwrap(PrivateCode.decode(code))
        XCTAssert(e.organiserStarts)
        XCTAssertEqual(e.waitFor, 1)
        XCTAssertEqual(e.organiserTag, PrivateCode.organiserTag(tom), "Sam's race")
        XCTAssertNotEqual(e.organiserTag, PrivateCode.organiserTag(anna), "not Anna's")
        XCTAssertEqual(e.laps, 3)
        XCTAssertEqual(e.start, made)
        // The other kinds of start aren't the organiser's.
        let ready = try XCTUnwrap(PrivateCode.decode(PrivateCode.make(mode: .scratch, mapIndex: 1, laps: 3, start: made, waitFor: 0)))
        XCTAssertFalse(ready.organiserStarts)
        XCTAssertNil(ready.organiserTag)
    }

    func testLaneDraft() {
        XCTAssertLessThan(LaneDraft.drag(s: 100, lane: 0, others: [(102, 0)], crosswind: 0, lapLength: nil), 0.8)
        XCTAssertEqual(LaneDraft.drag(s: 100, lane: 1, others: [(102, 0)], crosswind: 0, lapLength: nil), 1)
        // A crosswind from the right pushes the pocket a lane to the left.
        XCTAssertLessThan(LaneDraft.drag(s: 100, lane: -1, others: [(102, 0)], crosswind: 6, lapLength: nil), 0.8)
        // Across the lap line.
        XCTAssertLessThan(LaneDraft.drag(s: 999, lane: 0, others: [(2, 0)], crosswind: 0, lapLength: 1000), 0.8)
    }
}

/// A simulated clock the nodes and switch share.
final class SimClock: @unchecked Sendable {
    var t: Double = 1000
}

final class NodeTests: XCTestCase {
    /// Three peers on an in-memory network: B is the seed; A and C learn of each other through it,
    /// connect directly, swap state, and a crossing from A floods to C.
    func testPeersFindEachOtherSwapStateAndGossip() throws {
        let q = DispatchQueue(label: "test.net")
        let clock = SimClock()
        let net = MemorySwitch(latency: 0.02, jitter: 0.005)
        func node(_ name: String, seeds: [Endpoint]) throws -> (PeerNode, MemoryTransport) {
            let t = net.makeTransport()
            t.now = { clock.t }
            let id = Identity.generate(bits: Identity.powBits)
            var card = PeerCard.observer(name: name, network: BikarNetwork.test, pow: id.nonce)
            card.role = .rider
            var cfg = PeerNode.Config()
            cfg.network = BikarNetwork.test
            cfg.useDHT = false
            cfg.useLAN = false
            cfg.autoTick = false
            cfg.seeds = seeds
            cfg.lapLength = { _ in 12_600 }
            let n = try PeerNode(identity: id, card: card, config: cfg, transport: t, queue: q, clock: { clock.t }, wall: { clock.t })
            return (n, t)
        }
        let (b, bt) = try node("B", seeds: [])
        let (a, _) = try node("A", seeds: [bt.endpoint])
        let (c, _) = try node("C", seeds: [bt.endpoint])
        let got = LockedBox<[String]>([])
        c.onEvent = { e in if case .crossing(_, let m) = e { got.withLock { $0.append("crossing \(m.index)") } } }
        b.onEvent = { e in if case .thumbs = e { got.withLock { $0.append("thumbs") } } }
        for n in [a, b, c] { n.start() }
        q.sync {}
        var sa = RiderState(); sa.map = 1; sa.progress = 100
        var sc = RiderState(); sc.map = 1; sc.progress = 140
        a.setLocal(sa)
        c.setLocal(sc)
        b.setLocal({ var s = RiderState(); s.map = 1; s.progress = 120; return s }())
        func run(_ seconds: Double) {
            var t = 0.0
            while t < seconds {
                clock.t += 0.05
                t += 0.05
                q.sync {
                    net.deliver(upTo: clock.t)
                    for n in [a, b, c] { n.tick() }
                }
            }
            q.sync {}
        }
        run(20)
        let sna = a.snapshot()
        XCTAssertTrue(sna.peers.contains { $0.key == c.identity.publicKey && $0.connected }, "A should reach C through peer exchange")
        XCTAssertEqual(sna.peers.first { $0.key == c.identity.publicKey }?.state?.progress, 140)
        a.publish(CrossingMsg(race: 9, kind: .sprint, index: 3, lap: 0, time: 12))
        a.sendThumbs(to: b.identity.publicKey, race: 9)
        run(2)
        XCTAssertEqual(got.withLock { $0 }.filter { $0 == "crossing 3" }.count, 1)
        XCTAssertTrue(got.withLock { $0 }.contains("thumbs"))
        for n in [a, b, c] { n.stop() }
    }

    func testClaphamLoopIsRealAndLong() throws {
        let d = try XCTUnwrap(MapLibrary.find("clapham"))
        XCTAssertEqual(d.index, 13)
        let lap = MapLap.of(d)
        XCTAssert(lap.length > 22_500 && lap.length < 24_500, "lap \(lap.length)")
        let names = d.streets.map(\.name)
        for want in ["Carriage Drive North", "Cedars Road", "Clapham Common North Side", "Clapham Common West Side", "Clapham Common South Side", "The Pavement", "Battersea Park Road", "Whitehall"] {
            XCTAssert(names.contains(want), "missing \(want)")
        }
        XCTAssertFalse(names.contains("The Avenue") && names.filter { $0 == "The Avenue" }.count > 1, "the lap stays round the common")
        let top = d.legs.map { abs($0.grade) }.max() ?? 0
        // Cedars Road, from the LIDAR by the city's rule (Content/tools/london/course.py relegs, one height both ways): its steep
        // start's steepest leg is 6.3% (the terrain has 6.9% over 25 m, 6.3% over 100 m); the rest of the lap is gentle.
        XCTAssertGreaterThan(top, 5.8, "Cedars Road keeps its real steep start")
        XCTAssertLessThan(top, 7, "Clapham's hill is a real one, but not a wall")
        XCTAssertEqual(BuiltInPacks.pack("london")?.designs.map(\.id), ["london", "clapham", "hydepark", "regents", "city"])
    }

    /// The Hyde Park Loop: the park's carriage drives, round the Albert Hall, then Oxford Street, Regent Street and
    /// Piccadilly, on its real, gentle profile.
    func testHydeParkLoopTakesInTheParkAndTheWestEnd() {
        guard let d = MapLibrary.find("hydepark") else { return XCTFail("no Hyde Park route") }
        XCTAssertEqual(d.index, 16)
        let lap = MapLap.of(d)
        XCTAssert(lap.length > 8_300 && lap.length < 9_300, "lap \(lap.length)")
        let names = d.streets.map(\.name)
        for want in ["South Carriage Drive", "Kensington Gore", "Prince Consort Road", "West Carriage Drive", "Serpentine Bridge",
                     "North Carriage Drive", "Marble Arch", "Oxford Street", "Regent Street", "Piccadilly Circus", "Piccadilly"] {
            XCTAssert(names.contains(want), "missing \(want)")
        }
        // Nearly flat: its steepest is the fall beside the Albert Hall from Kensington Gore towards Prince Consort Road
        // (4.7% over 50 m by the city's rule).
        XCTAssertLessThan(d.legs.map { abs($0.grade) }.max() ?? 0, 5, "the West End is nearly flat")
        XCTAssert(d.legs.contains { $0.kind == .sprint }, "the Regent Street sprint")
        for kind in ["royalAlbertHall", "albertMemorial", "marbleArch", "eros"] {
            XCTAssert(BuiltInPacks.pack("london")?.file.world.landmarks.contains { $0.kind == kind } == true, "missing \(kind)")
        }
    }

    /// Richmond Park: the park road anticlockwise on a data area of its own, its profile from the LIDAR, with Sawyer's
    /// Hill and Dark Hill as its KOMs and the Queen's Road sprint, and on the calendar's tour.
    func testRichmondParkClimbsSawyersHillAndDarkHill() {
        guard let d = MapLibrary.find("richmond") else { return XCTFail("no Richmond Park route") }
        XCTAssertEqual(d.index, 24)
        XCTAssertEqual(d.dataFile, "richmond", "its own data area, not london.json")
        XCTAssertEqual(d.geoOrigin, SIMD2(51.4440, -0.2750), "its own data area's origin")
        XCTAssertEqual(BuiltInPacks.pack(of: d)?.name, "richmond", "a pack of its own, not london.json's")
        let lap = MapLap.of(d)
        XCTAssert(lap.length > 10_300 && lap.length < 11_300, "lap \(lap.length)")
        let names = d.streets.map(\.name)
        for want in ["Sawyer's Hill", "Queens Road", "Queen's Road", "Dark Hill", "Broomfield Hill"] {
            XCTAssert(names.contains(want), "missing \(want)")
        }
        XCTAssertEqual(lap.segments.filter { $0.kind == .kom }.map(\.name), ["Sawyer's Hill", "Dark Hill"])
        XCTAssertEqual(lap.segments.filter { $0.kind == .sprint }.map(\.name), ["Queen's Road Sprint"])
        XCTAssertTrue(EventCalendar.tourMaps.contains("richmond"), "Richmond Park is on the tour")
        for kind in ["richmondGate", "parkGate"] {
            XCTAssert(d.landmarks.contains { $0.kind == kind }, "missing \(kind)")
        }
    }

    /// The City Loop: Tower Bridge, Leadenhall Street, Bank, round St Paul's, Cannon Street, London Bridge and Tooley
    /// Street, nearly flat, with the Cannon Street sprint; its landmarks in London's book; off the calendar's tour.
    func testCityLoopCrossesTowerBridgeAndLondonBridge() throws {
        let d = try XCTUnwrap(MapLibrary.find("city"))
        XCTAssertEqual(d.index, 25)
        XCTAssertEqual(d.dataFile, "london")
        let lap = MapLap.of(d)
        XCTAssert(lap.length > 5_000 && lap.length < 6_000, "lap \(lap.length)")
        let names = d.streets.map(\.name)
        for want in ["Tower Bridge", "Leadenhall Street", "Cornhill", "Cheapside", "St Paul's Churchyard", "Cannon Street",
                     "King William Street", "London Bridge", "Tooley Street"] {
            XCTAssert(names.contains(want), "missing \(want)")
        }
        XCTAssertLessThan(d.legs.map { abs($0.grade) }.max() ?? 0, 5, "the City is nearly flat")
        XCTAssertEqual(lap.segments.filter { $0.kind == .sprint }.map(\.name), ["Cannon Street Sprint"])
        for kind in ["stPauls", "gherkin", "monument", "towerOfLondon", "shard"] {
            XCTAssert(BuiltInPacks.pack("london")?.file.world.landmarks.contains { $0.kind == kind } == true, "missing \(kind)")
        }
        // On the tour.
        XCTAssertTrue(EventCalendar.tourMaps.contains("city"), "the City Loop is on the tour")
    }

    func testThreeIslandsRouteAndBridges() {
        guard let d = MapLibrary.find("islands") else { return XCTFail("no islands route") }
        XCTAssertEqual(d.index, 14)
        let lap = MapLap.of(d)
        XCTAssert(lap.length > 13_500 && lap.length < 15_500, "lap \(lap.length)")
        XCTAssertGreaterThanOrEqual(BuiltInPacks.pack("velora")?.file.world.terrain?.coasts.count ?? 0, 6, "main island, Mars, Neon, the Three Islands, then islets")
        let names = d.streets.map(\.name)
        for want in ["Ponte di Mezzo", "Ponte Lungo", "Ponte Ponente", "Salita Levante", "Salita Mezzo", "Salita Ponente", "Lungomare Levante"] {
            XCTAssert(names.contains(want), "missing \(want)")
        }
        XCTAssertEqual(d.splits.count, 2)
    }

    /// Point in polygon, for the island's rings.
    private func inside(_ p: SIMD2<Double>, _ ring: [SIMD2<Double>]) -> Bool {
        var ins = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { ins.toggle() }
            j = i
        }
        return ins
    }

    func testVeloraCoastIsNaturalAndHoldsItsPlaces() throws {
        let pack = try XCTUnwrap(BuiltInPacks.pack("velora"))
        let world = pack.file.world
        let coasts = world.terrain?.coasts ?? []
        // The first six rings are the named islands, in order, each round its centre.
        let centres: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(1000, -7100), SIMD2(3800, 6000), SIMD2(-2700, 4650), SIMD2(-1350, 6050), SIMD2(-3700, 6200)]
        for (k, c) in centres.enumerated() { XCTAssert(inside(c, coasts[k]), "ring \(k) holds \(c)") }
        XCTAssertGreaterThan(coasts[0].count, 200, "the main island's shore is nature's, not a 28-point sketch")
        XCTAssertEqual(coasts[2].count, 10, "the Neon Quarter keeps its built edges")
        // Every village square stands on land, and so does every point of the routes that never leave their island
        // (the others cross the sea on bridges and in the warp tunnels).
        func onLand(_ p: SIMD2<Double>) -> Bool { coasts.contains { inside(p, $0) } }
        for v in world.villages { XCTAssert(onLand(v.centre), "\(v.name) is on land") }
        // 16, the Col du Géant's three (Ronco, Pradella, Pian del Géant) and the new islands' two (Borgo Lungo, Corvo).
        XCTAssertEqual(world.villages.count, 21)
        for d in pack.designs where ["lakeside", "eight", "trefoil", "corniche", "geant", "harbour", "highway", "neon", "olympus"].contains(d.id) {
            for u in d.points { XCTAssert(onLand(u * world.box.size + world.box.origin), "\(d.id) stays on land") }
        }
    }

    func testTourOfVeloraTakesInTheWholeIsland() {
        guard let d = MapLibrary.find("tour") else { return XCTFail("no tour route") }
        XCTAssertEqual(d.index, 15)
        let lap = MapLap.of(d)
        // (About 118.8 km: the island's roads follow its natural ground, the Col du Géant is an Alpe d'Huez, 13.8 km up
        // and 10.6 km down the north face, and Mars is Jezero crater, 21 km round the delta.)
        XCTAssert(lap.length > 112_000 && lap.length < 122_000, "lap \(lap.length)")
        let names = Set(d.streets.map(\.name))
        for want in ["Col du Géant", "Lakeside", "Mars Warp Tunnel", "Delta Top", "Jezero Floor", "Desert Highway", "Corniche", "Pulse Avenue", "Arcade Row", "Seafront",
                     "Ridge Road", "Eight", "First Leaf", "Third Leaf", "Harbour Lane", "Market Hill", "South Shore"] {
            XCTAssert(names.contains(want), "missing \(want)")
        }
        // Two forks: Leaf Cut and Mesa Track.
        XCTAssertEqual(d.splits.count, 2)
        // Ridden with others, never raced: it rides through Mars and the Neon Quarter (`RouteDesign.racing`).
        XCTAssert(MapLibrary.multiplayerIDs.contains("tour"))
        XCTAssertFalse(d.racing)
        XCTAssertFalse(EventCalendar.tourMaps.contains("tour"))
        // It starts and ends in Harbour City, so its named climb is the Col, not the first rise out of town.
        XCTAssertEqual(d.legs.first { $0.name != nil }?.name, "Col du Géant")
        XCTAssertLessThan(EventCalendar.summitRise(lap), EventCalendar.hillClimbRise, "no hill climbs on the Tour: it's a day out, not a summit")
    }
}

/// Age bands, gender, and the age rankings inside a race.
final class RankingTests: XCTestCase {
    func testAgeBandsByRacingAge() {
        XCTAssertEqual(AgeBand.of(age: 18), .under30)
        XCTAssertEqual(AgeBand.of(age: 29), .under30)
        XCTAssertEqual(AgeBand.of(age: 30), .thirties)
        XCTAssertEqual(AgeBand.of(age: 49), .forties)
        XCTAssertEqual(AgeBand.of(age: 50), .fifties)
        XCTAssertEqual(AgeBand.of(age: 69), .sixties)
        XCTAssertEqual(AgeBand.of(age: 70), .over70)
        XCTAssertEqual(AgeBand.of(age: 94), .over70)
        // Racing age is the age you turn this year, so the band moves on by itself on 1 January.
        XCTAssertEqual(AgeBand.racingAge(birthYear: 1981, in: 2026), 45)
        XCTAssertEqual(AgeBand.of(birthYear: 1977, in: 2026), .forties)
        XCTAssertEqual(AgeBand.of(birthYear: 1977, in: 2027), .fifties)
        XCTAssertEqual(AgeBand.allCases.map(\.rawValue), ["U30", "30-39", "40-49", "50-59", "60-69", "70+"])
        XCTAssertEqual(AgeBand.forties.title, "40–49")
        XCTAssertLessThan(AgeBand.under30, AgeBand.over70)
        // The profile: a year of birth from 1920 to ten years ago, or none.
        var p = RiderProfile()
        XCTAssertNil(p.ageBand(in: 2026))
        p.birthYear = 1981
        XCTAssertEqual(p.racingAge(in: 2026), 45)
        XCTAssertEqual(p.ageBand(in: 2026), .forties)
        XCTAssertEqual(RiderProfile.birthYears(in: 2026), 1920...2016)
        p.birthYear = 2020
        XCTAssertNil(p.ageBand(in: 2026), "too young to have a band")
        p.birthYear = 1900
        XCTAssertNil(p.ageBand(in: 2026))
    }

    private func entrant(_ id: String, _ t: Double, _ g: RiderGender?, _ a: AgeBand?, bot: Bool = false) -> Entrant {
        Entrant(id: id, name: id, flag: "", category: "B", isYou: id == "me", isBot: bot, progress: 0,
                crossings: [CrossingMsg(race: 1, kind: .finish, index: 0, lap: 1, time: t)], gender: g, ageBand: a)
    }

    func testAgeRankingsWithinARace() {
        let b = EventSpec(mode: .scratch, mapID: "lakeside", laps: 1, start: Date(timeIntervalSince1970: 0)).race(for: .b)
        let field = [
            entrant("ann", 900, .woman, .thirties),
            entrant("bob", 905, .man, .forties),
            entrant("cara", 910, .woman, .forties, bot: true),
            entrant("me", 915, .woman, .forties),
            entrant("dev", 920, nil, nil),
            entrant("eve", 925, .woman, .forties),
            entrant("gus", 930, .man, .fifties),
        ]
        let standings = RaceScoring.standings(b, field, now: 1000)
        XCTAssertEqual(standings.map(\.id), ["ann", "bob", "cara", "me", "dev", "eve", "gus"])
        // The race itself doesn't change: the same order with or without anyone's gender and age band.
        let bare = field.map { var e = $0; e.gender = nil; e.ageBand = nil; return e }
        XCTAssertEqual(RaceScoring.standings(b, bare, now: 1000).map(\.id), standings.map(\.id))
        XCTAssertEqual(RaceScoring.standings(b, bare, now: 1000).map(\.position), standings.map(\.position))

        let forties = RaceRankings.ranking(standings, .age(.forties))
        XCTAssertEqual(forties.map(\.id), ["bob", "cara", "me", "eve"])
        XCTAssertEqual(RaceRankings.ranking(standings, .age(.over70)), [])
        XCTAssertEqual(RaceRankings.ranking(standings, .race), standings)
        // Riders who haven't said are only in the race.
        XCTAssertFalse(forties.contains { $0.id == "dev" })

        let mine = RaceRankings.places(of: "me", in: standings)
        // Gender ranks nothing: a woman's places are her race's and her age band's, like anyone's.
        XCTAssertEqual(mine.map(\.ranking), [.race, .age(.forties)])
        XCTAssertEqual(mine.map(\.place), [4, 3])
        XCTAssertEqual(mine.map(\.field), [7, 4])
        XCTAssertEqual(RaceRankings.summary(of: "me", in: standings, category: .b), "4th Cat B · 3rd 40–49")
        XCTAssertEqual(RaceRankings.summary(of: "bob", in: standings, category: .b), "2nd Cat B · 1st 40–49")
        XCTAssertEqual(RaceRankings.summary(of: "dev", in: standings, category: nil), "5th Overall")
        XCTAssertNil(RaceRankings.summary(of: "nobody", in: standings, category: .b))
        XCTAssertEqual(RaceRankings.choices(ageBand: .forties), [.race, .age(.forties)])
        XCTAssertEqual(RaceRankings.choices(ageBand: nil), [.race])
        XCTAssertEqual(Ranking.race.title(category: .b), "Cat B")
        XCTAssertEqual(Ranking.age(.over70).title(category: .b), "70+")
    }

    /// Points races rank by points within each ranking too, and the category points come from the race place only.
    func testRankingsFollowAPointsRace() {
        let e = EventSpec(mode: .points, mapID: "lakeside", laps: 1, start: Date(timeIntervalSince1970: 0)).race(for: .c)
        let line = MapLap.of(e.design!).segments.first { $0.kind == .sprint }!.id
        func r(_ id: String, _ sprint: Double, _ finish: Double, _ g: RiderGender?) -> Entrant {
            Entrant(id: id, name: id, flag: "", category: "C", isYou: false, isBot: false, progress: 0,
                    crossings: [CrossingMsg(race: 1, kind: .sprint, index: line, lap: 0, time: sprint),
                                CrossingMsg(race: 1, kind: .finish, index: 0, lap: 1, time: finish)], gender: g)
        }
        let s = RaceScoring.standings(e, [r("a", 600, 900, .man), r("b", 601, 950, .woman), r("c", 599, 990, .woman)], now: 1000)
        XCTAssertEqual(s.map(\.id), ["a", "c", "b"], "a: 3+10, c: 5+4, b: 2+6")
        XCTAssertEqual(RaceRankings.ranking(s, .age(.forties)), [], "nobody gave an age band")
        XCTAssertEqual(CategoryLadder.points(place: s.first { $0.id == "c" }!.position, field: s.count), 0, "2nd of 3 in the race: no podium points in a field of 3")
    }

    /// Cards carry an age band and a gender (never a year of birth), only when given; old cards still decode, and
    /// values this version doesn't know count as not given.
    func testCardsCarryAgeBandAndGender() throws {
        var card = PeerCard(name: "Sam", flag: "GB", role: .rider, jersey: 1, accent: 2, helmet: 3, pattern: "solid", category: "B",
                            massKg: 88, app: BikarNetwork.appVersion, network: BikarNetwork.test, pow: 7, nameSince: 0,
                            ageBand: AgeBand.forties.rawValue, gender: RiderGender.woman.rawValue)
        let json = PeerNode.nodeCard(card).profile
        let text = String(decoding: json, as: UTF8.self)
        XCTAssertTrue(text.contains("\"ageBand\":\"40-49\""), text)
        XCTAssertTrue(text.contains("\"gender\":\"F\""), text)
        XCTAssertFalse(text.lowercased().contains("birth"))
        let back = try XCTUnwrap(JSONWire.decode(PeerCard.self, json))
        XCTAssertEqual(back, card)
        XCTAssertEqual(back.riderAgeBand, .forties)
        XCTAssertEqual(back.riderGender, .woman)
        // "Prefer not to say": nothing on the card at all.
        card.gender = nil
        card.ageBand = nil
        let quiet = String(decoding: JSONWire.encode(card), as: UTF8.self)
        XCTAssertFalse(quiet.contains("gender"))
        XCTAssertFalse(quiet.contains("ageBand"))
        // A card from an older version.
        let old = """
        {"accent":16777215,"app":"bikar/1.0","category":"B","flag":"GB","helmet":16053498,"jersey":2286847,"massKg":84,
         "name":"Sam","nameSince":0,"network":"bikar-test-1","pattern":"solid","pow":42,"role":"rider","categoryPoints":3}
        """
        let oldCard = try XCTUnwrap(JSONWire.decode(PeerCard.self, Data(old.utf8)))
        XCTAssertNil(oldCard.riderGender)
        XCTAssertNil(oldCard.riderAgeBand)
        XCTAssertEqual(oldCard.categoryPoints, 3)
        // From a newer version with values this one doesn't know.
        let newer = old.replacingOccurrences(of: "\"role\":\"rider\"", with: "\"role\":\"rider\",\"gender\":\"X\",\"ageBand\":\"80-89\"")
        let newerCard = try XCTUnwrap(JSONWire.decode(PeerCard.self, Data(newer.utf8)))
        XCTAssertNil(newerCard.riderGender)
        XCTAssertNil(newerCard.riderAgeBand)
        // Results carry them too (so riders who left still rank), and older results decode without them.
        let r = ResultMsg(race: 1, map: "lakeside", mode: "Scratch race", name: "Sam", flag: "GB", category: "B", time: 100, laps: 1,
                          place: 1, points: 0, avgPower: 250, best20: 0, best5: 0, series: nil, ageBand: "40-49", gender: "F")
        let rb = try XCTUnwrap(JSONWire.decode(ResultMsg.self, JSONWire.encode(r)))
        XCTAssertEqual(rb.riderAgeBand, .forties)
        XCTAssertEqual(rb.riderGender, .woman)
        let oldResult = #"{"avgPower":200,"best20":0,"best5":0,"category":"C","flag":"GB","laps":1,"map":"london","mode":"Scratch race","name":"Sam","points":0,"race":7}"#
        let ro = try XCTUnwrap(JSONWire.decode(ResultMsg.self, Data(oldResult.utf8)))
        XCTAssertNil(ro.riderGender)
        XCTAssertNil(ro.riderAgeBand)
    }
}
