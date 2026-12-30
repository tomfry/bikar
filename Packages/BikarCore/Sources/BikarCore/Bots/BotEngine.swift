import Foundation

/// One of your bots, as the Mac app and `bikar swarm` show it.
public struct BotStatus: Identifiable, Sendable, Hashable {
    public var id: String
    public var shortID: String
    public var name: String
    public var flag: String
    public var style: BotStyle
    public var wkg: Double
    public var category: String
    public var mapID: String
    public var mapName: String
    public var activity: BotActivity
    /// The event it's in or heading for.
    public var event: String?
    public var speedKph: Double
    public var power: Int
    public var lap: Int
    public var matches: Double
    public var links: Int
    public var place: Int?
    /// As its card says (UNIT-7 has no gender).
    public var gender: RiderGender? = nil
    public var ageBand: AgeBand? = nil
    /// A fill bot, made for one race.
    public var fill = false
    /// What it's doing in a race, and the kind of racer it is.
    public var tactic: RaceTactic? = nil
    public var archetype: BotArchetype? = nil
}

/// Runs a fleet of bots: makes (or reloads) their identities, gives each a peer node, and rides them all ten
/// times a second on one queue. Each bot is a real peer: phones, the monitor and other bots see it exactly as
/// they'd see a person, with its card saying it's a bot. Shared by the Mac app and `bikar swarm`.
public final class BotEngine: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case stopped
        case preparing(String)
        case running
        case failed(String)
    }

    public struct Options: Sendable {
        public var settings: FleetSettings
        /// The operator's short ID (from their Mac's identity), sent in every bot's card.
        public var operatorID: String
        /// Where the roster of bot identities lives.
        public var directory: URL
        /// Identities to use before making new ones.
        public var spare: [Identity] = []
        public var powBits = Identity.powBits
        /// Builds a bot's peer node; the default opens a UDP socket. Tests pass an in-memory one.
        public var makeNode: (@Sendable (Identity, PeerCard, PeerNode.Config, Int) throws -> PeerNode)?
        /// Seconds since 1970; tests pass a simulated clock.
        public var wall: @Sendable () -> Double = { Date().timeIntervalSince1970 }
        /// What's on: the public calendar unless a test says otherwise.
        public var events: @Sendable (Date) -> [EventSpec] = { EventCalendar.events(around: $0, before: 1, after: 1) }
        /// Drive with `step(dt:)` by hand instead of a timer (tests).
        public var manual = false
        /// Filling races' empty places (`FieldFill`): as a Bikar Server (from three minutes before the start), as a
        /// rider's device (a few seconds before, if no server has), or not at all.
        public var fill: FillMode = .off
        /// More of the network to watch than the bots' own nodes see (a rider's own node, the monitor's): a device
        /// running fill bots has no bots to see through until it makes some.
        public var watch: (@Sendable () -> NetSnapshot?)?
        /// Where new fill bots start looking for riders, besides the fleet's own bots (a rider's own node).
        public var fillSeeds: [Endpoint] = []

        public init(
            settings: FleetSettings, operatorID: String, directory: URL, spare: [Identity] = [],
            powBits: Int = Identity.powBits,
            makeNode: (@Sendable (Identity, PeerCard, PeerNode.Config, Int) throws -> PeerNode)? = nil,
            wall: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 },
            events: @escaping @Sendable (Date) -> [EventSpec] = { EventCalendar.events(around: $0, before: 1, after: 1) },
            manual: Bool = false, fill: FillMode = .off, watch: (@Sendable () -> NetSnapshot?)? = nil,
            fillSeeds: [Endpoint] = []) {
            self.settings = settings
            self.operatorID = operatorID
            self.directory = directory
            self.spare = spare
            self.powBits = powBits
            self.makeNode = makeNode
            self.wall = wall
            self.events = events
            self.manual = manual
            self.fill = fill
            self.watch = watch
            self.fillSeeds = fillSeeds
        }
    }

    public enum FillMode: Sendable, Equatable {
        case off
        /// A server: up to this many fill bots at once.
        case server(max: Int)
        /// A rider's device, as the person with this key (it fills in turn with the other hosts in the pen).
        case device(me: Data)

        public var isOn: Bool { self != .off }
    }

    public let options: Options
    public var onLog: (@Sendable (String) -> Void)?

    private let queue = DispatchQueue(label: "bikar.bots", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var bots: [NetBot] = []
    private var ownKeys = Set<Data>()
    private let inbox = LockedBox<[(from: Data, event: NetEvent)]>([])
    private let out = LockedBox<(state: State, statuses: [BotStatus], hubs: [Endpoint])>((.stopped, [], []))
    private var crossings: [UInt64: [String: [CrossingMsg]]] = [:]
    private var results: [UInt64: [String: ResultMsg]] = [:]
    private var remote: [Data: (state: RiderState, card: PeerCard, at: Double)] = [:]
    private var standings: [UInt64: [Standing]] = [:]
    /// Everyone seen in each race, and what's settled in it (`RaceRoster`).
    private var rosters: [UInt64: RaceRoster] = [:]
    private var links: [Data: Int] = [:]
    private var clockOffset = 0.0
    private var lastRemote = -1e9
    private var lastStandings = -1e9
    private var lastStatus = -1e9
    private var lastPlan = -1e9
    private var lastFill = -1e9
    private var stopped = false
    /// Remote riders' cards, for checking fill bots and who hosts.
    private var cards: [Data: PeerCard] = [:]
    /// When filling first saw a person in each race's pen (a server waits a little, by its key, so two servers
    /// don't fill the same gap at once).
    private var penSince: [UInt64: Double] = [:]
    /// Identities made ahead of time for fill bots (proof of work takes a moment).
    private let spareIDs = LockedBox<[Identity]>([])
    private let makingIDs = LockedBox(false)
    /// Riders who finished ahead of each bot (by cast member, or key) last time: the bots with a grudge mark them.
    private var beatenBy: [String: Set<Data>] = [:]

    public init(_ options: Options) {
        self.options = options
    }

    public var state: State { out.withLock { $0.state } }
    public func statuses() -> [BotStatus] { out.withLock { $0.statuses } }
    /// Addresses of the first few bots on this machine, for a monitor here to say hello to.
    public func hubs() -> [Endpoint] { out.withLock { $0.hubs } }

    // MARK: Start and stop

    /// Makes the identities and nodes in the background, then rides.
    public func start() {
        set(.preparing("Getting ready"))
        queue.async {
            do {
                try self.prepare()
                guard !self.halt.withLock({ $0 }) else { return }
                for b in self.bots { b.node.start() }
                self.set(.running)
                self.log("\(self.bots.count) bots riding on \(self.options.settings.network)")
                if !self.options.manual { self.startTimer() }
            } catch {
                self.set(.failed("\(error)"))
            }
        }
    }

    /// Builds the bots without starting anything (tests call this, then start the nodes and step by hand).
    public func prepare() throws {
        // A device that only fills races has no fleet of its own.
        if case .device = options.fill {
            topUpSpareIDs()
            return
        }
        let s = options.settings
        let styles = s.styles()
        var roster = BotRoster.load(from: options.directory)
        if let problem = roster.problem { log(problem) }
        // Bots made when the network asked for less proof of work keep their keys and get new nonces.
        if roster.bots.contains(where: { $0.identity.map { !$0.meetsWork(bits: options.powBits) } ?? false }) {
            set(.preparing("Updating bot IDs (proof of work)"))
            if roster.meetWork(bits: options.powBits) { roster.save(to: options.directory) }
        }
        let needNew = max(0, styles.count - roster.bots.count)
        if needNew > 0 { set(.preparing("Making \(needNew) bot IDs (proof of work)")) }
        let records = roster.assign(styles, women: s.women(), bits: options.powBits, spare: options.spare) { [weak self] done, total in
            if done % 5 == 0 || done == total { self?.set(.preparing("Making bot IDs: \(done) of \(total)")) }
        }
        guard !halt.withLock({ $0 }) else { return }
        roster.save(to: options.directory)
        let maps = s.mapIDs
        let pool = (0..<min(8, max(records.count, 1))).map { DispatchQueue(label: "bikar.bots.net.\($0)", qos: .userInitiated) }
        var hub: [Endpoint] = []
        var made: [NetBot] = []
        // Lap lengths up front: nodes ask for them on every packet, and the shared map cache takes a lock.
        let lengths = Dictionary(uniqueKeysWithValues: MapLibrary.all.map { (UInt8(clamping: $0.index), Float(MapLap.of($0).length)) })
        let now = Date(timeIntervalSince1970: options.wall())
        for (i, r) in records.enumerated() {
            guard let id = r.identity else { continue }
            // Its place among its map's bots (bots go to the maps in turn), for spreading them over the categories.
            let wkg = s.wkg(seed: r.seed, style: r.style, slot: i / max(maps.count, 1))
            let card = NetBot.card(r, identity: id, wkg: wkg, operatorID: options.operatorID, network: s.network,
                                   age: s.age(seed: FleetSettings.ageSeed(id.publicKey)))
            var cfg = PeerNode.Config()
            cfg.network = s.network
            cfg.useDHT = s.useDHT
            // Bonjour from a few bots only: they introduce the rest (two hundred adverts would flood the Wi-Fi).
            cfg.useLAN = s.useLAN && i < 3
            cfg.maxConnections = 30
            cfg.seeds = hub
            cfg.lapLength = { lengths[$0] }
            cfg.autoTick = !options.manual
            cfg.powBits = options.powBits
            let node: PeerNode
            if let make = options.makeNode {
                node = try make(id, card, cfg, i)
            } else {
                node = try PeerNode(identity: id, card: card, config: cfg, queue: pool[i % pool.count])
            }
            if hub.count < 2 { hub.append(.local(port: node.port)) }
            let bot = NetBot(record: r, identity: id, node: node, wkg: wkg, homeMap: maps[i % maps.count], card: card, now: now)
            let key = id.publicKey
            node.onEvent = { [weak self] e in self?.inbox.withLock { $0.append((key, e)) } }
            made.append(bot)
        }
        bots = made
        ownKeys = Set(made.map(\.key))
        out.withLock { $0.hubs = hub }
        if options.fill.isOn { topUpSpareIDs() }
    }

    /// The nodes, for tests that drive them by hand.
    public var nodes: [PeerNode] { bots.map(\.node) }

    /// Says goodbye to every peer and closes the bots' sockets. With `wait`, returns once that's done; otherwise
    /// straight away (the Mac app doesn't hang while bots that are still being made finish).
    public func stop(wait: Bool = false) {
        halt.withLock { $0 = true }
        let work: @Sendable () -> Void = {
            self.stopped = true
            self.timer?.cancel()
            self.timer = nil
            for b in self.bots { b.node.stop() }
            self.bots = []
            self.ownKeys = []
            self.out.withLock { $0 = (.stopped, [], []) }
            self.log("Bots stopped")
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    private let halt = LockedBox(false)

    private func startTimer() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1, leeway: .milliseconds(10))
        var last = options.wall()
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let now = self.options.wall()
            self.tick(dt: min(max(now - last, 0.01), 1))
            last = now
        }
        t.resume()
        timer = t
    }

    /// One step of every bot (on the engine's queue, or by hand in tests).
    public func step(dt: Double) {
        tick(dt: dt)
    }

    // MARK: Tick

    private func tick(dt: Double) {
        // A device that only fills races has no bots until it makes some, but still watches its pens.
        guard !stopped, !bots.isEmpty || options.fill.isOn else { return }
        let now = options.wall()
        drainInbox(now)
        if now - lastRemote >= 1 {
            lastRemote = now
            refreshRemote(now)
        }
        let netNow = now + clockOffset
        if now - lastPlan >= 2 {
            lastPlan = now
            let evs = options.events(Date(timeIntervalSince1970: netNow))
            for b in bots { b.plan(events: evs, netNow: netNow, racing: options.settings.racing, turnout: options.settings.turnout) }
        }
        // A practice race started early: its bots (on its rider's device, so the events are just that race) start with it.
        if bots.contains(where: { $0.fill != nil && $0.event.isPractice }) {
            for e in options.events(Date(timeIntervalSince1970: netNow)) where e.startedEarly != nil {
                for b in bots where b.fill != nil { b.adoptEarlyStart(e) }
            }
        }
        // Everyone on each map: the bots exactly, people and others' bots extrapolated from their last state.
        var field: [String: [FieldRider]] = [:]
        for b in bots { field[b.mapID, default: []].append(b.asField) }
        for (key, r) in remote {
            guard let lap = laps[r.state.map] else { continue }
            let d = lap.design
            let age = min(now - r.at, 3)
            let moving = !r.state.flags.contains(.paused) && !r.state.flags.contains(.inPen)
            let line = Int(r.state.line)
            let ds = moving ? Double(r.state.speed) * age : 0
            let pos = lap.advance(line: line, s: Double(r.state.s), by: ds, alt: line >= 0 ? [line] : [])
            let f = r.state.flags
            field[d.id, default: []].append(FieldRider(key: key, line: pos.line, s: pos.s, lane: r.state.laneIndex, across: r.state.across, speed: Double(r.state.speed),
                                                       race: r.state.race, inPen: f.contains(.inPen),
                                                       isPerson: !r.card.isBot && r.card.app.hasPrefix("bikar/"),
                                                       progress: Double(r.state.progress) + ds, finished: f.contains(.finished) || f.contains(.eliminated),
                                                       sprinting: f.contains(.sprinting), slot: r.card.isFill ? r.card.botSlot : nil,
                                                       cast: r.card.isBot ? r.card.botCast : nil))
        }
        if now - lastStandings >= 0.5 {
            lastStandings = now
            updateStandings(netNow)
        }
        if options.fill.isOn, now - lastFill >= 1 {
            lastFill = now
            fillRaces(netNow, field: field)
        }
        for b in bots {
            let race = b.inRace
            let wasRacing = b.activity == .racing
            let published = b.step(dt: dt, netNow: netNow, field: field[b.mapID] ?? [], standings: race != 0 ? standings[race] : nil)
            for c in published { note(c, from: b.keyHex) }
            if wasRacing, b.activity == .finished, let rows = standings[race] { remember(b, rows) }
            if let to = b.maybeThumbs(field[b.mapID] ?? [], netNow: netNow) {
                let name = remote[to].map { NameRules.tidy($0.card.name) } ?? Identity.shortID(to)
                log("👍 \(b.name) gave \(name) a thumbs up")
            }
            if b.activity == .finished, let place = b.place, let t = b.finishTime, !loggedFinish.contains(b.keyHex + "\(b.event.race64)") {
                loggedFinish.insert(b.keyHex + "\(b.event.race64)")
                log("🏁 \(b.name) finished \(b.event.title) on \(b.lap.design.name): \(ordinal(place)) in \(Format.clock(t))")
            }
        }
        retire()
        if now - lastStatus >= 0.5 {
            lastStatus = now
            publishStatuses(netNow)
        }
    }

    // MARK: Filling races

    /// Fills the empty places in races about to start, and takes fill bots out of pens that have enough riders.
    private func fillRaces(_ netNow: Double, field: [String: [FieldRider]]) {
        // Fill bots in a pen that no longer need them leave (after `settle`, as riders' states come and go).
        for b in bots where b.fill != nil && b.activity == .pen {
            let pen = penRiders(race: b.inRace, field: field[b.mapID] ?? [])
            if FieldFill.keeps(key: b.key, slot: b.fill!.slot.index, pen: pen, race: b.fill!.event) {
                b.unwantedSince = nil
            } else if let since = b.unwantedSince {
                if netNow - since > FieldFill.settle {
                    b.withdraw()
                    log("↩︎ \(b.name) left the pen of \(b.event.title): the field is full")
                }
            } else {
                b.unwantedSince = netNow
            }
        }
        var room: Int
        switch options.fill {
        case .off: return
        case .server(let max): room = max - bots.filter { $0.fill != nil && !$0.retired }.count
        case .device: room = FieldFill.perDevice - bots.filter { $0.fill != nil && !$0.retired }.count
        }
        guard room > 0 else { return }
        let now = Date(timeIntervalSince1970: netNow)
        // The calendar's races, and the heats of those under way that riders who joined late are about to start.
        let calendar = options.events(now)
        for e in calendar + calendar.flatMap({ EventCalendar.heats(of: $0, around: now) }) where FieldFill.fills(e) {
            let toStart = e.raceStart.timeIntervalSince1970 - netNow
            guard toStart > 2, toStart < FieldFill.serverFrom else { continue }
            for race in e.categoryRaces {
                guard room > 0 else { return }
                let riders = field[race.mapID] ?? []
                let pen = penRiders(race: race.race64, field: riders)
                guard pen.contains(where: \.isPerson) else {
                    penSince[race.race64] = nil
                    continue
                }
                let since = penSince[race.race64] ?? netNow
                penSince[race.race64] = since
                // When this host may fill: a server after a short wait of its own; a device in its turn.
                switch options.fill {
                case .server:
                    let wait = Double(abs("\(options.operatorID)|\(race.id)".hashValueStable) % 15)
                    guard netNow - since >= wait else { continue }
                case .device(let me):
                    let hosts = pen.filter(\.isPerson).map(\.key).filter { cards[$0]?.hosts == true || $0 == me }
                    guard let from = FieldFill.deviceTurn(me: me, hosts: hosts), toStart < from else { continue }
                case .off: return
                }
                let server: Bool = if case .server = options.fill { true } else { false }
                for slot in FieldFill.open(race, pen: pen, server: server).prefix(room) {
                    guard let id = takeSpareID() else { return }
                    do {
                        try addFillBot(race, slot, identity: id, netNow: netNow)
                        room -= 1
                    } catch {
                        log("Couldn't make a fill bot: \(error)")
                    }
                }
            }
        }
        penSince = penSince.filter { netNow - $0.value < 900 }
        topUpSpareIDs()
    }

    /// Everyone in a race's pen, as filling counts them: people, fleet bots, fill bots (each with its place).
    private func penRiders(race: UInt64, field: [FieldRider]) -> [FieldFill.PenRider] {
        field.filter { $0.inPen && $0.race == race }.map {
            FieldFill.PenRider(key: $0.key, isPerson: $0.isPerson, slot: $0.slot, cast: $0.cast)
        }
    }

    private func addFillBot(_ race: EventSpec, _ slot: FieldFill.Slot, identity id: Identity, netNow: Double) throws {
        let s = options.settings
        let record = NetBot.fillRecord(slot, identity: id)
        let fill = (event: race, slot: slot)
        let card = NetBot.card(record, identity: id, wkg: slot.wkg, operatorID: options.operatorID, network: s.network,
                               age: NetBot.fillAge(slot.member), fill: fill)
        var cfg = PeerNode.Config()
        cfg.network = s.network
        if case .device = options.fill {
            // A rider's device: its bots find riders through the rider's own node, not the DHT or the Wi-Fi.
            cfg.useDHT = false
            cfg.useLAN = false
            cfg.relays = false
        } else {
            cfg.useDHT = s.useDHT
            cfg.useLAN = false
        }
        cfg.maxConnections = 30
        cfg.seeds = options.fillSeeds + out.withLock { $0.hubs }
        cfg.lapLength = { [laps] i in laps[i].map { Float($0.length) } }
        cfg.autoTick = !options.manual
        cfg.powBits = options.powBits
        let node: PeerNode
        if let make = options.makeNode {
            node = try make(id, card, cfg, bots.count)
        } else {
            node = try PeerNode(identity: id, card: card, config: cfg, queue: DispatchQueue(label: "bikar.bots.fill", qos: .userInitiated))
        }
        let bot = NetBot(record: record, identity: id, node: node, wkg: slot.wkg, homeMap: race.mapID, card: card,
                         now: Date(timeIntervalSince1970: netNow), fill: fill)
        bot.mark(beatenBy[slot.member.id] ?? [])
        let key = id.publicKey
        node.onEvent = { [weak self] e in self?.inbox.withLock { $0.append((key, e)) } }
        node.start()
        bots.append(bot)
        ownKeys.insert(key)
        log("➕ \(bot.name) (\(String(format: "%.2f", slot.wkg)) W/kg, place \(slot.index)) is filling \(race.title) on \(bot.lap.design.name)")
    }

    /// Fill bots that are done stop and go.
    private func retire() {
        let gone = bots.filter(\.retired)
        guard !gone.isEmpty else { return }
        for b in gone {
            b.node.stop()
            ownKeys.remove(b.key)
        }
        bots.removeAll(where: \.retired)
    }

    /// Who beat a bot: the next time it races, a bot with a grudge marks them.
    private func remember(_ b: NetBot, _ rows: [Standing]) {
        guard let mine = rows.first(where: { $0.id == b.keyHex }) else { return }
        let ahead = rows.filter { $0.position < mine.position && $0.position >= mine.position - 3 }.compactMap { Data(hex: $0.id) }
        let id = b.cast?.id ?? b.keyHex
        beatenBy[id] = Set(ahead)
        if b.fill == nil { b.mark(Set(ahead)) }
    }

    private func takeSpareID() -> Identity? {
        spareIDs.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }

    /// Keeps a few identities ready for fill bots, made in the background.
    private func topUpSpareIDs() {
        let want: Int = switch options.fill {
        case .off: 0
        case .device: FieldFill.perDevice
        case .server: FieldFill.openField
        }
        let have = spareIDs.withLock { $0.count }
        guard have < want, !makingIDs.withLock({ $0 }) else { return }
        makingIDs.withLock { $0 = true }
        let n = want - have, bits = options.powBits
        DispatchQueue.global(qos: .utility).async { [spareIDs, makingIDs] in
            var made: [Identity] = []
            for _ in 0..<n { made.append(Identity.generate(bits: bits)) }
            spareIDs.withLock { $0 += made }
            makingIDs.withLock { $0 = false }
        }
    }

    /// Fill identities ready now (tests wait for them).
    public var spareIdentities: Int { spareIDs.withLock { $0.count } }

    private var loggedFinish = Set<String>()
    private let laps = Dictionary(uniqueKeysWithValues: MapLibrary.multiplayer.map { (UInt8(clamping: $0.index), MapLap.of($0)) })

    private func drainInbox(_ now: Double) {
        let items = inbox.withLock { box -> [(from: Data, event: NetEvent)] in
            let x = box
            box.removeAll()
            return x
        }
        for (to, e) in items {
            switch e {
            case .crossing(let from, let m):
                note(m, from: from.hex)
            case .result(let from, let m):
                results[m.race, default: [:]][from.hex] = m
            case .thumbs(let from, _):
                guard let b = bots.first(where: { $0.key == to }) else { continue }
                let who = remote[from].map { NameRules.tidy($0.card.name) } ?? Identity.shortID(from)
                log("👍 \(b.name) got a thumbs up from \(who)")
            default:
                break
            }
        }
    }

    private func note(_ c: CrossingMsg, from key: String) {
        guard c.race != 0 else { return }
        var list = crossings[c.race]?[key] ?? []
        if !list.contains(c) { list.append(c) }
        crossings[c.race, default: [:]][key] = list
    }

    /// Everyone the bots can see who isn't one of them, from every bot's node.
    private func refreshRemote(_ now: Double) {
        var seen: [Data: (RiderState, PeerCard, Double)] = [:]
        var offsets: [Double] = []
        func take(_ snap: NetSnapshot) {
            for p in snap.peers where !ownKeys.contains(p.key) {
                guard let card = p.card, card.role == .rider, let st = p.state, st.map > 0, p.stateAge < 6 else { continue }
                let at = now - p.stateAge
                if let old = seen[p.key], old.2 >= at { continue }
                seen[p.key] = (st, card, at)
            }
        }
        for b in bots {
            let snap = b.node.snapshot()
            links[b.key] = snap.connected
            if snap.connected > 0 { offsets.append(snap.clockOffset) }
            take(snap)
        }
        if let w = options.watch?() {
            if w.connected > 0 { offsets.append(w.clockOffset) }
            take(w)
        }
        cards = seen.mapValues(\.1)
        remote = seen.mapValues { (state: $0.0, card: $0.1, at: $0.2) }
        offsets.sort()
        if !offsets.isEmpty { clockOffset = offsets[offsets.count / 2] }
        // Forget races long gone.
        let live = Set(bots.map(\.inRace)).union(remote.values.map(\.state.race))
        crossings = crossings.filter { live.contains($0.key) }
        results = results.filter { live.contains($0.key) }
        rosters = rosters.filter { live.contains($0.key) }
    }

    /// Standings for every race a bot is in, by the same rules every phone uses, from everyone's crossings.
    private func updateStandings(_ netNow: Double) {
        var events: [UInt64: EventSpec] = [:]
        for b in bots where b.inRace != 0 && b.event.mode.isRace { events[b.inRace] = b.event }
        var out: [UInt64: [Standing]] = [:]
        for (race, e) in events {
            var entrants: [Entrant] = []
            let theirs = crossings[race] ?? [:]
            for b in bots where b.inRace == race && b.activity != .pen {
                entrants.append(Entrant(id: b.keyHex, name: b.name, flag: b.record.flag, category: b.category.rawValue, isYou: false, isBot: true,
                                        progress: b.rider.progress(b.lap), crossings: theirs[b.keyHex] ?? [],
                                        gender: b.gender, ageBand: b.ageBand, host: options.operatorID))
            }
            for (key, r) in remote where r.state.race == race && !r.state.flags.contains(.inPen) {
                entrants.append(Entrant(id: key.hex, name: r.card.name, flag: r.card.flag, category: r.card.category, isYou: false,
                                        isBot: r.card.isBot, progress: Double(r.state.progress), crossings: theirs[key.hex] ?? [],
                                        gender: r.card.riderGender, ageBand: r.card.riderAgeBand,
                                        host: r.card.isBot ? r.card.botOperator : nil, genuine: FieldFill.isGenuine(r.card, race: e)))
            }
            var left: [Entrant] = []
            for (key, res) in results[race] ?? [:] where !entrants.contains(where: { $0.id == key }) {
                // A result without a time is a rider who stopped: as far as their laps, not the line (as phones have it).
                let total = e.raceDistance ?? 0
                let progress = res.time != nil ? total : min(Double(max(res.laps, 0)) * total / Double(max(e.laps, 1)), total)
                left.append(Entrant(id: key, name: res.name, flag: res.flag, category: res.category, isYou: false, isBot: res.bot == true,
                                    progress: progress, crossings: theirs[key] ?? [],
                                    gender: res.riderGender, ageBand: res.riderAgeBand))
            }
            out[race] = rosters[race, default: RaceRoster()].standings(e, riding: entrants, left: left, crossings: { theirs[$0] ?? [] },
                                                                       leavesOut: { _ in false }, now: netNow - e.raceStart.timeIntervalSince1970)
        }
        standings = out
    }

    private func publishStatuses(_ netNow: Double) {
        let list = bots.map { b in
            let race = b.inRace
            let place = b.place ?? (race != 0 ? standings[race]?.first { $0.id == b.keyHex }?.position : nil)
            let heading = b.activity == .freeRide ? b.plannedEvent.map { "Going to \($0.title.lowercased())" } : b.event.title
            return BotStatus(id: b.keyHex, shortID: b.identity.shortID, name: b.name, flag: b.record.flag, style: b.style, wkg: b.wkg,
                             category: b.category.rawValue, mapID: b.mapID, mapName: b.lap.design.name, activity: b.activity,
                             event: heading, speedKph: b.speed * 3.6, power: Int(b.power.rounded()), lap: b.lapNumber,
                             matches: b.matches, links: links[b.key] ?? 0, place: place,
                             gender: b.gender, ageBand: b.ageBand, fill: b.fill != nil, tactic: b.tactic, archetype: b.traits.archetype)
        }
        out.withLock { $0.statuses = list }
    }

    private func set(_ s: State) { out.withLock { $0.state = s } }
    private func log(_ s: String) { onLog?(s) }

    private func ordinal(_ n: Int) -> String {
        let s = n % 100 >= 11 && n % 100 <= 13 ? "th" : (["th", "st", "nd", "rd"] + Array(repeating: "th", count: 6))[n % 10]
        return "\(n)\(s)"
    }
}

extension NetBot {
    public var plannedEvent: EventSpec? { planned?.event }
}
