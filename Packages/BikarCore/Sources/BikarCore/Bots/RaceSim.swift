import Foundation

/// Races bots against each other, and against scripted riders standing in for people, with no network and no
/// screen: for tuning the race brain (`bikar race-sim`) and for the tests that hold the tuning. The bots are real
/// fill bots (`NetBot`, `FieldFill`), stepped by hand; their nodes are never ticked, so nothing goes anywhere.
public enum RaceSim {
    /// A rider standing in for a person: steady at the road's pace, on a wheel whenever there's one, chasing a gap
    /// that opens in front, and a sprint from `sprintFrom` metres out.
    public struct Person: Sendable {
        public var name: String
        public var wkg: Double
        public var massKg = 72.0
        public var sprintFrom = 200.0

        public init(name: String, wkg: Double, massKg: Double = 72.0, sprintFrom: Double = 200.0) {
            self.name = name
            self.wkg = wkg
            self.massKg = massKg
            self.sprintFrom = sprintFrom
        }
    }

    public struct Finisher: Sendable {
        public var name: String
        public var isPerson: Bool
        public var wkg: Double
        public var time: Double?
        public var place: Int
        public var archetype: BotArchetype?
    }

    public struct Report: Sendable {
        public var finishers: [Finisher]
        /// Times bots set off on each tactic.
        public var tactics: [RaceTactic: Int]
        /// Groups at the finish (a new group wherever there's 2 s between riders).
        public var finishGroups: Int
        /// The winner crossed the line 3 s or more clear of the next rider.
        public var wonAlone: Bool
        /// The strongest bot (by W/kg) won.
        public var strongestWon: Bool
        /// Seconds each person spent with nobody within 2 s of them.
        public var aloneSeconds: [String: Double]
        public var seconds: Double

        public var attacks: Int { tactics[.attack] ?? 0 }

        public var summary: String {
            var lines: [String] = []
            for f in finishers.prefix(14) {
                let t = f.time.map { Format.clock($0) } ?? "DNF"
                lines.append("  \(String(format: "%2d", f.place)). \(f.name.padding(toLength: 12, withPad: " ", startingAt: 0)) \(String(format: "%.2f", f.wkg)) W/kg  \(t)\(f.isPerson ? "  ← person" : "")\(f.archetype.map { "  " + $0.title } ?? "")")
            }
            let t = tactics.sorted { $0.value > $1.value }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ")
            lines.append("  tactics: \(t)")
            lines.append("  groups at the finish: \(finishGroups) · won alone: \(wonAlone) · strongest bot won: \(strongestWon)")
            for (n, s) in aloneSeconds.sorted(by: { $0.key < $1.key }) { lines.append("  \(n) rode alone for \(Int(s)) s") }
            return lines.joined(separator: "\n")
        }
    }

    /// One race: `bots` fill bots from the race's places (as a server would fill it) plus `people`, on `map`.
    public static func run(map: String, mode: RideMode = .scratch, km: Double = 20, category: RiderCategory = .c, seed: UInt64,
                    bots: Int = FieldFill.serverField, people: [Person] = [], dt: Double = 0.2,
                    trace: ((String) -> Void)? = nil) -> Report {
        let startAt = 1_800_000_000.0 + Double(seed % 100_000) * 1800
        var event = EventCalendar.race(mode, map, km: km, Date(timeIntervalSince1970: startAt))
        if event.splitsByCategory { event = event.race(for: category) }
        let lap = MapLap.of(event.design ?? MapLibrary.all[0])
        let total = event.raceDistance ?? 20_000
        let net = MemorySwitch(latency: 0.02, jitter: 0, seed: seed)
        var rng = SeededRNG(seed: seed &* 0x2545_F491_4F6C_DD1D)
        func identity() -> Identity {
            var d = Data((0..<32).map { _ in UInt8(truncatingIfNeeded: rng.next()) })
            d.append(Data(count: 8))
            return Identity(exported: d)!
        }

        var made: [NetBot] = []
        for slot in FieldFill.slots(event).prefix(bots) {
            let id = identity()
            let record = NetBot.fillRecord(slot, identity: id)
            let fill = (event: event, slot: slot)
            let card = NetBot.card(record, identity: id, wkg: slot.wkg, operatorID: "SIM", network: BikarNetwork.test, fill: fill)
            var cfg = PeerNode.Config()
            cfg.network = BikarNetwork.test
            cfg.useDHT = false
            cfg.useLAN = false
            cfg.autoTick = false
            cfg.powBits = 0
            guard let node = try? PeerNode(identity: id, card: card, config: cfg, transport: net.makeTransport()) else { continue }
            made.append(NetBot(record: record, identity: id, node: node, wkg: slot.wkg, homeMap: event.mapID, card: card,
                               now: Date(timeIntervalSince1970: startAt - 5), fill: fill))
        }

        // The people.
        struct P {
            var spec: Person
            var key: Data
            var rider = LapRider()
            var wbal: WPrimeBalance
            var lane = 0
            var crossings: [CrossingMsg] = []
            var finish: Double?
            var alone = 0.0
        }
        var ps: [P] = people.map { spec in
            let id = identity()
            var p = P(spec: spec, key: id.publicKey, wbal: WPrimeBalance(ftp: spec.wkg * spec.massKg))
            let spot = EventSpec.penSpot(lapLength: lap.length, pen: event.pen(for: event.category ?? .c), key: id.publicKey.hex)
            p.rider.s = spot.s
            p.rider.lap = -1
            p.lane = spot.lane
            return p
        }

        var crossings: [String: [CrossingMsg]] = [:]
        var standings: [Standing] = []
        var tactics: [RaceTactic: Int] = [:]
        var last: [Data: RaceTactic] = [:]
        var t = startAt - 5
        let limit = startAt + total / 5 + 600 // slower than 18 km/h is a DNF
        var lastStandings = -1e9

        while t < limit {
            t += dt
            let raceTime = t - startAt
            // Everyone on the road, as each rider sees them.
            var field = made.filter { !$0.retired }.map(\.asField)
            for p in ps {
                field.append(FieldRider(key: p.key, line: p.rider.line, s: p.rider.s, lane: p.lane, across: Float(p.lane) * RiderState.laneWidth,
                                        speed: p.rider.speed, race: event.race64, inPen: raceTime < 0, isPerson: true,
                                        progress: p.rider.progress(lap), finished: p.finish != nil))
            }
            if t - lastStandings >= 1 {
                lastStandings = t
                var entrants = made.map { b in
                    Entrant(id: b.keyHex, name: b.name, flag: b.record.flag, category: b.category.rawValue, isYou: false, isBot: true,
                            progress: b.rider.progress(b.lap), crossings: crossings[b.keyHex] ?? [])
                }
                for p in ps {
                    entrants.append(Entrant(id: p.key.hex, name: p.spec.name, flag: "", category: (event.category ?? .c).rawValue, isYou: false,
                                            isBot: false, progress: p.rider.progress(lap), crossings: p.crossings))
                }
                standings = RaceScoring.standings(event, entrants, now: raceTime)
            }
            for b in made {
                for c in b.step(dt: dt, netNow: t, field: field, standings: standings) { crossings[b.keyHex, default: []].append(c) }
                if let tac = b.tactic, last[b.key] != tac {
                    last[b.key] = tac
                    tactics[tac, default: 0] += 1
                }
            }
            if let trace, let w = ProcessInfo.processInfo.environment["BIKAR_SIM_DETAIL"]?.split(separator: "-").compactMap({ Double($0) }), w.count == 2,
               raceTime > w[0], raceTime < w[1], Int(raceTime / dt) % Int(10 / dt) == 0 {
                let lead = field.map(\.progress).max() ?? 0
                let rows = made.sorted { $0.rider.progress($0.lap) > $1.rider.progress($1.lap) }.map { b in
                    String(format: "%@ %@ -%.0fm %.1f %.2f r%.0f", b.cast?.first ?? "?", b.tactic?.rawValue ?? "-", lead - b.rider.progress(b.lap),
                           b.speed, b.power / max(b.ftp, 1), b.matches * 100)
                }
                trace("t\(Int(raceTime)) " + rows.joined(separator: " | "))
            }
            if let trace, raceTime > 0, Int(raceTime / dt) % Int(60 / dt) == 0 {
                let riders = field.filter { !$0.inPen && !$0.finished }.map { RaceRead.Rider(key: $0.key, progress: $0.progress, speed: $0.speed) }
                let gs = RaceRead.groups(riders)
                let lead = gs.first?.front ?? 0
                let desc = gs.map { "\($0.count)@\(Int(RaceRead.seconds(lead - $0.front, at: max($0.speed, 5))))s" }.joined(separator: " ")
                let who = made.filter { $0.activity == .racing }.map { "\($0.cast?.first ?? "?"):\($0.tactic?.rawValue ?? "-")/\(Int($0.matches * 100))" }
                trace("\(Int(raceTime / 60)) min, \(Int(lead)) m: groups \(desc) · \(who.joined(separator: " "))")
            }
            // The people ride.
            guard raceTime >= 0 else { continue }
            if raceTime < dt * 1.5 {
                for i in ps.indices {
                    ps[i].rider = LapRider()
                }
            }
            for i in ps.indices where ps[i].finish == nil {
                var p = ps[i]
                let ftp = p.spec.wkg * p.spec.massKg
                let mass = p.spec.massKg + 9
                let g = p.rider.grade(lap)
                let others = field.filter { $0.key != p.key && $0.line == p.rider.line && !$0.inPen && !$0.finished }
                let ahead = others.map { ($0, $0.s - p.rider.s) }.filter { $0.1 > 1 && $0.1 < 40 }.min { $0.1 < $1.1 }
                if let a = ahead { p.lane = a.0.lane }
                let draft = mode.drafting
                    ? LaneDraft.drag(s: p.rider.s, lane: p.lane, others: others.map { (s: $0.s, lane: $0.lane) }, crosswind: 0, lapLength: lap.length)
                    : 1
                let toFinish = total - p.rider.progress(lap)
                // Racing pace on its own: near threshold, harder uphill, easing downhill.
                var w = ftp * (g > 0 ? 0.88 + min(g, 8) * 0.02 : max(0.6, 0.88 + g * 0.05))
                if let a = ahead {
                    // On the wheel (the app's sit-in), or chasing it with what it takes to close and get up to speed.
                    let close: Double = ((a.1 - 2.5) * 0.18).clamped(-0.8, 1.6)
                    let v: Double = max(a.0.speed + close, 1)
                    let steady: Double = Physics.resistance(v: v, grade: g, mass: mass, drag: draft) * v / Physics.drivetrain
                    let accel: Double = mass * max(v - p.rider.speed, 0) * 0.7 * max(p.rider.speed, 3) / Physics.drivetrain
                    w = min(max(steady + accel, ftp * 0.45), ftp * (p.wbal.fraction > 0.2 ? 1.3 : 1.02))
                }
                // Off the line hard, as everyone does.
                if raceTime < 20 { w = max(w, ftp * 1.1) }
                if toFinish < p.spec.sprintFrom { w = ftp * 1.9 }
                if p.wbal.fraction < 0.03 { w = min(w, ftp * 0.95) }
                p.wbal.update(power: w, dt: dt)
                let before = p.rider.lapPosition(lap)
                let lapped = p.rider.step(lap, power: w, mass: mass, dt: dt, drag: draft)
                if lapped { p.crossings.append(CrossingMsg(race: event.race64, kind: .lap, index: p.rider.lap, lap: p.rider.lap, time: raceTime)) }
                for b in LapBanners.crossed(lap, from: before, to: p.rider.lapPosition(lap), lapped: lapped, onMainRoad: p.rider.line < 0, lapNow: p.rider.lap) {
                    p.crossings.append(CrossingMsg(race: event.race64, kind: b.segment.kind == .kom ? .kom : .sprint, index: b.segment.id, lap: b.lap, time: raceTime))
                }
                if p.rider.progress(lap) >= total {
                    p.finish = raceTime
                    p.crossings.append(CrossingMsg(race: event.race64, kind: .finish, index: 0, lap: p.rider.lap, time: raceTime))
                }
                // Alone: nobody racing within two seconds either way.
                let near = field.contains { $0.key != p.key && !$0.inPen && !$0.finished && abs($0.progress - p.rider.progress(lap)) < max(p.rider.speed, 5) * 2 }
                if !near { p.alone += dt }
                ps[i] = p
            }
            let botsDone = made.allSatisfy { $0.finishTime != nil || $0.eliminatedOnLap != nil || $0.retired }
            if botsDone && ps.allSatisfy({ $0.finish != nil }) { break }
        }

        // The result.
        var entrants = made.map { b in
            Entrant(id: b.keyHex, name: b.name, flag: "", category: b.category.rawValue, isYou: false, isBot: true,
                    progress: b.rider.progress(b.lap), crossings: crossings[b.keyHex] ?? [])
        }
        for p in ps {
            entrants.append(Entrant(id: p.key.hex, name: p.spec.name, flag: "", category: (event.category ?? .c).rawValue, isYou: false,
                                    isBot: false, progress: p.rider.progress(lap), crossings: p.crossings))
        }
        let rows = RaceScoring.standings(event, entrants, now: t - startAt)
        let wkgByID = Dictionary(uniqueKeysWithValues: made.map { ($0.keyHex, ($0.wkg, $0.traits.archetype)) } + ps.map { ($0.key.hex, ($0.spec.wkg, BotArchetype?.none)) })
        let finishers = rows.map { r in
            Finisher(name: r.name, isPerson: !r.isBot, wkg: wkgByID[r.id]?.0 ?? 0, time: r.time, place: r.position, archetype: wkgByID[r.id]?.1 ?? nil)
        }
        let times = rows.compactMap(\.time).sorted()
        var groups = times.isEmpty ? 0 : 1
        for i in times.indices.dropFirst() where times[i] - times[i - 1] > 2 { groups += 1 }
        let strongest = made.max { $0.wkg < $1.wkg }?.keyHex
        return Report(finishers: finishers, tactics: tactics, finishGroups: groups,
                      wonAlone: times.count >= 2 && times[1] - times[0] >= 3, strongestWon: rows.first?.id == strongest,
                      aloneSeconds: Dictionary(uniqueKeysWithValues: ps.map { ($0.spec.name, $0.alone) }), seconds: t - startAt)
    }
}
