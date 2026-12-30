import AppKit
import Foundation
import Observation
import BikarCore

/// One rider as the monitor shows them.
struct RiderRow: Identifiable, Hashable {
    var id: String { key }
    var key: String
    var shortID: String
    var name: String
    var flag: String
    var category: String
    /// The course they're on: its network number (the wire's `map`) and name (a course, not a map: MapGroups.swift).
    var mapIndex: Int
    var mapName: String
    var mode: RideMode
    var race: UInt64
    var lap: Int
    var line: Int
    var s: Double
    var progressKm: Double
    var speedKph: Double
    var power: Int
    var wkg: Double
    var cadence: Int
    var lane: Int
    var matches: Double
    var flags: RiderState.Flags
    var linked: Bool
    var viaRelay: Bool
    var onLAN: Bool
    var rttMs: Int?
    var seenAgo: Double
    var endpoint: String
    var app: String
    var nameHidden: Bool
    /// A bot (its card says so), who runs it, how it rides, and whether it's one of this Mac's.
    var isBot = false
    var botOperator: String?
    var botStyle: BotStyle?
    var botWkg: Double?
    var mine = false
    /// Their age band, if their card gives it (held in memory only, like the rest of the row).
    var ageBand: AgeBand? = nil
    /// Where they are on the lap in main-road metres (forks mapped onto the stretch they replace), the road's height
    /// there (metres above the start line) and its gradient (percent).
    var lapPos = 0.0
    var elevation = 0.0
    var grade = 0.0

    var status: String {
        var s: [String] = []
        if flags.contains(.inPen) { s.append("in pen") }
        if flags.contains(.finished) { s.append("finished") }
        if flags.contains(.eliminated) { s.append("out") }
        if flags.contains(.sprinting) { s.append("sprinting") }
        if flags.contains(.tucked) { s.append("tucked") }
        if flags.contains(.drafting) { s.append(flags.contains(.sittingIn) ? "sitting in" : "drafting") }
        if flags.contains(.paused) { s.append("paused") }
        return s.joined(separator: ", ")
    }

    static func == (a: RiderRow, b: RiderRow) -> Bool { a.key == b.key && a.s == b.s && a.lap == b.lap && a.power == b.power && a.seenAgo == b.seenAgo }
    func hash(into h: inout Hasher) { h.combine(key) }
}

struct LogLine: Identifiable {
    let id = UUID()
    let at: Date
    let symbol: String
    let text: String
}

/// A race the monitor can see: one category's race of a calendar event (or an open race, or a private race),
/// with its riders and standings.
struct RaceView: Identifiable {
    var id: UInt64
    var title: String
    var subtitle: String
    var event: EventSpec?
    var riders: [RiderRow]
    var standings: [Standing]
    var raceTime: Double?
    /// The calendar event it belongs to (the same for each of its category races), for grouping.
    var group: String
    var category: RiderCategory?
}

/// Bikar Server: this Mac's part in the network. It does three things, each with its own node:
/// - **Relays** (always, while the app runs, unless turned off): a relay node that riders who can't link directly
///   meet and talk through. This is what supports the network, and it's all that runs while the app sits in the
///   menu bar.
/// - **Watches** (while the window is open): an observer that links to everyone to show who's riding where. It
///   never announces itself and never relays.
/// - **Runs bots**, if you deploy them.
@MainActor @Observable
final class MonitorModel {
    /// The network saved last time, if it still exists. A name from an older version of the protocol ("bikar-test-1")
    /// means the same choice on today's network, not a network nobody is on any more.
    static func savedNetwork(_ saved: String? = UserDefaults.standard.string(forKey: "monitor.network")) -> String {
        guard let saved else { return BikarNetwork.main }
        if saved == BikarNetwork.main || saved == BikarNetwork.test { return saved }
        return saved.contains("test") ? BikarNetwork.test : BikarNetwork.main
    }

    var network = MonitorModel.savedNetwork() {
        didSet {
            guard network != oldValue else { return }
            UserDefaults.standard.set(network, forKey: "monitor.network")
            // Bots ride on the network the monitor watches: changing it brings them home.
            stopBots()
            stopRelay()
            startRelay()
            if windowOpen || node != nil { restart() }
        }
    }
    /// A change of network asked for while bots are riding: it would bring them home, so the window asks first.
    var networkAsked: String?
    /// Changes the network, asking first if bots are riding.
    func choose(network: String) {
        if botsRunning, network != self.network { networkAsked = network } else { self.network = network }
    }
    var paused = false
    private(set) var snap = NetSnapshot()
    private(set) var riders: [RiderRow] = []
    private(set) var log: [LogLine] = []
    private(set) var history: [(Date, Int)] = []
    /// Lap records and today's winners, kept between launches.
    private(set) var book = ServerFiles.load(RaceBook.self, "records.json") ?? RaceBook()
    /// What the relay has done for the network, kept between launches.
    private(set) var stats = ServerFiles.load(ServerStats.self, "server-stats.json") ?? ServerStats()
    /// Map ratings heard, and what this server has seen of riders' identities (how much each rating counts), kept in
    /// BikarMonitor/Ratings for `bikar gallery ratings --folder` (docs/protocol.md section 7.5).
    @ObservationIgnored private var ratings = MonitorModel.loadRatings()
    @ObservationIgnored private var ratingsSeenAt = Date.distantPast
    @ObservationIgnored private var ratingsDirty = false
    /// Riders seen that aren't in the saved witness yet, and when it was saved.
    @ObservationIgnored private var witnessDirty = false
    @ObservationIgnored private var witnessSavedAt = Date.distantPast
    /// The live commentary on each race, newest first.
    private(set) var commentary: [UInt64: [LogLine]] = [:]
    /// The race the Live pane follows (nil: the busiest), and whether it fills the screen.
    var broadcastRace: UInt64?
    var tvMode = false
    @ObservationIgnored private var callers: [UInt64: Caller] = [:]
    /// Each race's first times over its banners, by "kind|banner|lap".
    @ObservationIgnored private var firstOver: [UInt64: [String: Double]] = [:]
    @ObservationIgnored private var finishTimes: [UInt64: [String: Double]] = [:]
    @ObservationIgnored private var bookSavedAt = Date.distantPast
    @ObservationIgnored private var bookDirty = false
    @ObservationIgnored private var statsSavedAt = Date()
    @ObservationIgnored private var relayTickAt: Date?
    @ObservationIgnored private var relayBytesSeen = 0
    /// Each seat's bytes carried at the last tally, and when they last moved: a rider counts as carried while they do.
    @ObservationIgnored private var seatBytesSeen: [Data: Int] = [:]
    @ObservationIgnored private var seatMovedAt: [Data: Date] = [:]
    /// How long a seat counts as carrying after its bytes last moved: a rider on another map is sent to every 6 s.
    private static let carryingFor: TimeInterval = 15
    /// Names reported, newest first: once per reporter and rider, kept a day, at most `reportsKept`.
    private(set) var reports: [(at: Date, target: String, reporter: String, reason: String)] = []
    static let reportsKept = 200
    private(set) var hideListVersion: Int?
    private(set) var startedAt = Date()
    private(set) var status = "Starting"
    /// The pane on show (the sidebar's selection; launch arguments can pick it).
    var pane: Pane? = .overview

    // MARK: Relay and the menu bar

    /// Whether this Mac relays for riders who can't link directly. On by default: it's what the server is for.
    var relayEnabled = UserDefaults.standard.object(forKey: "server.relay") as? Bool ?? true {
        didSet {
            guard relayEnabled != oldValue else { return }
            UserDefaults.standard.set(relayEnabled, forKey: "server.relay")
            if relayEnabled { startRelay() } else { stopRelay() }
        }
    }
    /// Whether the relay keeps the ledger (docs/ledger.md): everyone's records kept for good and copied to other
    /// servers, and, if this Mac's key is a tally key, the daily totals signed. On by default; it needs the relay.
    var ledgerEnabled = UserDefaults.standard.object(forKey: "server.ledger") as? Bool ?? true {
        didSet {
            guard ledgerEnabled != oldValue else { return }
            UserDefaults.standard.set(ledgerEnabled, forKey: "server.ledger")
            if relay != nil {
                stopRelay()
                startRelay()
            }
        }
    }
    /// The relay's ledger, for the Ledger pane.
    let ledger = LedgerWatch()
    /// How much the relay carries for others, in megabits a second each way. Each rider carried gets a fixed share
    /// (about 64 kbit/s), so this sets how many it carries at once: 1 Mbit/s is 15 riders.
    var relayMbps = UserDefaults.standard.object(forKey: "server.relayMbps") as? Double ?? 1 {
        didSet {
            guard relayMbps != oldValue else { return }
            UserDefaults.standard.set(relayMbps, forKey: "server.relayMbps")
            relay?.setRelayBudget(relayBytes)
        }
    }
    static let relayChoices: [Double] = [0.5, 1, 2, 5, 10]
    /// The most riders the watcher links to. Each link sends it that rider's state and answers its crawl, so a Mac
    /// watching a big network watches part of it rather than drowning; the relay links to anyone either way.
    var watchLimit = UserDefaults.standard.object(forKey: "server.watchLimit") as? Int ?? 2000 {
        didSet {
            guard watchLimit != oldValue else { return }
            UserDefaults.standard.set(watchLimit, forKey: "server.watchLimit")
            if node != nil { restart() }
        }
    }
    static let watchChoices = [500, 1000, 2000, 5000]
    /// This server's own nodes, the watcher's and the relay's keys: never drawn or counted as anyone else.
    var ownKeys: Set<Data> { Set([node?.identity.publicKey, relay?.identity.publicKey].compactMap { $0 }) }
    /// Whether to ask the router to open the relay's port (UPnP, NAT-PMP or PCP), so nobody has to forward it by
    /// hand. On by default; the port closes again when the relay stops or the app quits.
    var opensPort = UserDefaults.standard.object(forKey: "server.openPort") as? Bool ?? true {
        didSet {
            guard opensPort != oldValue else { return }
            UserDefaults.standard.set(opensPort, forKey: "server.openPort")
            if opensPort, relay != nil { portMap.open(relayPort) } else { portMap.close() }
        }
    }
    /// What the router said about opening the port.
    private(set) var portState = PortMap.State.off
    @ObservationIgnored private let portMap = PortMap()
    private var relayBytes: Int { Int(relayMbps * 125_000) }
    /// "Carrying 3 of 15 riders": the relay's seats.
    var relaySeats: String {
        let r = relaySnap.relay
        return "Carrying \(r.taken) of \(r.seats) rider\(r.seats == 1 ? "" : "s")" + (r.refused > 0 ? " · \(r.refused) turned away" : "")
    }
    /// The relay node's view of the network: its links, what it has carried, whether the internet can reach it.
    private(set) var relaySnap = NetSnapshot()
    /// The relay's UDP port: the one to forward on the router so riders anywhere can reach it.
    private(set) var relayPort: UInt16 = 0
    /// Whether the window is open. Closed, the app sits in the menu bar and only the relay (and any bots) run.
    private(set) var windowOpen = false
    /// Start in the menu bar, with no window (for a Mac that opens the server when it starts up).
    var startInMenuBar = UserDefaults.standard.bool(forKey: "server.startInMenuBar") {
        didSet { UserDefaults.standard.set(startInMenuBar, forKey: "server.startInMenuBar") }
    }
    /// Whether macOS opens the server at login, and what went wrong if that couldn't be set.
    private(set) var opensAtLogin = LoginItem.isOn
    private(set) var loginError: String?
    @ObservationIgnored private var relay: PeerNode? { didSet { relayRuns = relay != nil } }
    @ObservationIgnored private var relayPoll: Task<Void, Never>?
    /// This server's hold on its ledger's folder while its relay runs: one server a folder.
    @ObservationIgnored private var claim: LedgerClaim?
    @ObservationIgnored private var relayRetry: Task<Void, Never>?
    /// Why the relay isn't running, when it should be.
    private(set) var relayProblem: String?
    /// Something about this server's identity that whoever runs it should know.
    private(set) var identityNotice: String?
    @ObservationIgnored private var relayKnowsBots = false
    static let defaultRelayPort: UInt16 = 46_881

    /// No window at launch: the setting, unless a launch argument wants to look at something.
    static var startsHidden: Bool {
        let args = CommandLine.arguments
        return UserDefaults.standard.bool(forKey: "server.startInMenuBar") && !args.contains("-snapshot") && !args.contains("-pane")
    }

    /// The internet can reach the relay unasked (or the router has opened its port): riders anywhere can use it.
    var relayReachable: Bool { relayRuns && (relaySnap.health.nat == .open || portState.isOpen) }
    /// The relay is up: switched on isn't enough, it may not have started. Watched by the window and the menu bar's icon,
    /// so a relay that starts at a later try (`relayCantStart`) shows.
    fileprivate(set) var relayRuns = false
    /// How the menu bar's icon is drawn.
    var relayLook: MenuBarIcon.Look {
        !relayEnabled || !relayRuns || relaySnap.health.isProblem ? .off : relayReachable ? .reachable : .local
    }
    /// The relay in a word or two, for the window's header.
    var relayWords: String {
        !relayEnabled ? "Relay off" : !relayRuns ? "Relay not running" : relaySnap.health.isProblem ? "Relay offline" : relayReachable ? "Relaying" : "Relaying nearby only"
    }
    /// Riders linked to the relay now.
    var relayRiders: Int { relaySnap.peers.filter { $0.connected && $0.card?.role == .rider }.count }

    /// One line on the relay, for the menu and the Network pane.
    var relayStatus: String {
        guard relayEnabled else { return "Relay off" }
        guard relayRuns else { return relayProblem ?? "Relay couldn't start" }
        if relaySnap.health.state == .offline { return "No internet connection" }
        if relaySnap.health.state == .blocked { return "This network is blocking Bikar" }
        if relayReachable { return "Relay reachable from the internet" }
        switch portState {
        case .asking: return "Relay starting: asking the router to open UDP \(relayPort)"
        case .doubleNAT(let a, _) where PortMap.isProviderShared(a): return "Relay not reachable from the internet: your provider's NAT is in the way"
        case .doubleNAT: return "Relay not reachable yet: open UDP \(relayPort) on the router in front of yours"
        case .refused: return "Relay not reachable yet: forward UDP \(relayPort) on your router"
        default: return opensPort ? "Relay not reachable yet" : "Relay not reachable yet: forward UDP \(relayPort) on your router"
        }
    }

    /// The menu is opening: "Open at login" as System Settings has it now (it can be changed there too).
    func readLoginItem() {
        let on = LoginItem.isOn
        guard on != opensAtLogin else { return }
        opensAtLogin = on
        loginError = nil
    }

    func setOpensAtLogin(_ on: Bool) {
        loginError = LoginItem.set(on)
        opensAtLogin = LoginItem.isOn
        // Opened by the Mac itself, it should keep out of the way.
        if on, loginError == nil { startInMenuBar = true }
    }

    /// The window opened: start watching.
    func windowOpened() {
        windowOpen = true
        if node == nil { start() }
    }

    /// The window closed: stop watching. The relay and any bots carry on, and nothing else does.
    func windowClosed() {
        windowOpen = false
        stop()
        riders = []
        races = []
        snap = NetSnapshot()
    }

    // MARK: Other servers

    /// The other always-on nodes this server is linked to now, by what runs them (`PeerCard.nodeKind`), and how many of
    /// them keep the ledger. Its watcher links to everyone it finds and its relay to anyone who asks, so between them
    /// they see the network's servers; it costs nothing more than the links they already have.
    struct OtherNodes: Equatable {
        var servers = 0, relays = 0, tools = 0, others = 0, ledger = 0
        var total: Int { servers + relays + tools + others }
    }

    var otherNodes: OtherNodes {
        let mine = ownKeys
        var seen: [Data: (kind: String?, archives: Bool)] = [:]
        for p in snap.peers + relaySnap.peers where p.connected && !mine.contains(p.key) {
            guard let c = p.card, c.role == .node else { continue }
            seen[p.key] = (c.nodeKind, p.archives || seen[p.key]?.archives == true)
        }
        var o = OtherNodes()
        for v in seen.values {
            switch v.kind {
            case "server": o.servers += 1
            case "relay": o.relays += 1
            case "tool": o.tools += 1
            default: o.others += 1
            }
            if v.archives { o.ledger += 1 }
        }
        return o
    }

    /// "2 other Bikar Servers · 1 bikar-relay · 2 keep the ledger".
    var otherNodesText: String {
        let o = otherNodes
        guard o.total > 0 else { return "No other servers or relays linked" }
        func n(_ k: Int, _ one: String, _ many: String) -> String? { k == 0 ? nil : "\(k) \(k == 1 ? one : many)" }
        let parts = [n(o.servers, "other Bikar Server", "other Bikar Servers"), n(o.relays, "bikar-relay", "bikar-relays"),
                     n(o.tools, "bikar tool node", "bikar tool nodes"), n(o.others, "other node", "other nodes")].compactMap { $0 }
        return parts.joined(separator: " · ") + (o.ledger > 0 ? " · \(o.ledger) keep\(o.ledger == 1 ? "s" : "") the ledger" : "")
    }

    /// Starts the relay node: a volunteer node at a fixed port (so it can be forwarded on the router), linked to
    /// anyone who asks, carrying up to a megabit a second for riders who can't reach each other.
    func startRelay() {
        guard relayEnabled, relay == nil else { return }
        relayRetry?.cancel()
        relayRetry = nil
        // One relay to a ledger folder, ledger or no ledger: a second would write over the first's records, and share its
        // identity on the network.
        do { claim = try LedgerClaim(ArchiveLog.folder(base: LedgerWatch.directory, network: network)) } catch {
            relayCantStart("Relay off: another Bikar Server on this Mac is running it and keeping the ledger")
            return
        }
        guard let id = storedIdentity("relay-identity") else {
            relayCantStart("Relay off: its identity can't be read")
            return
        }
        var cfg = PeerNode.Config()
        cfg.network = network
        let saved = UInt16(exactly: UserDefaults.standard.integer(forKey: "server.relayPort")) ?? 0
        cfg.port = saved == 0 ? Self.defaultRelayPort : saved
        cfg.maxConnections = 1000
        cfg.relays = true
        cfg.relayBudget = relayBytes
        cfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
        cfg.cache = NetCacheStore.load("server.relayCache")
        if ledgerEnabled { ledger.configure(&cfg, network: network) }
        var card = PeerCard.observer(name: "Bikar Server \(id.shortID)", network: network, pow: id.nonce)
        card.role = .node
        card.node = "server"
        // The usual port may be taken (a server on the other network, say): any port is better than none.
        guard let n = (try? PeerNode(identity: id, card: card, config: cfg))
            ?? (try? PeerNode(identity: id, card: card, config: { var c = cfg; c.port = 0; return c }())) else {
            relayCantStart("Relay couldn't start: no UDP port")
            return
        }
        relayProblem = nil
        n.onCache = { NetCacheStore.save($0, "server.relayCache") }
        if ledgerEnabled { ledger.attach(n) }
        n.start()
        relay = n
        relayPort = n.port
        relayKnowsBots = false
        relayTickAt = nil
        relayBytesSeen = 0
        seatBytesSeen = [:]
        seatMovedAt = [:]
        note("arrow.triangle.swap", "Relaying on UDP \(n.port)")
        print("[relay] UDP \(n.port) on \(network)")
        if opensPort { portMap.open(n.port) }
        relayPoll = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshRelay()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        stayAwake()
    }

    /// Says why the relay isn't running, and tries again every so often: another copy may be on its way out, as when the
    /// server is replaced by a new version.
    private func relayCantStart(_ why: String) {
        claim = nil
        if relayProblem != why {
            relayProblem = why
            note("exclamationmark.triangle", why)
            print("[relay] \(why)")
        }
        relayRetry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.startRelay()
        }
    }

    func stopRelay() {
        relayRetry?.cancel()
        relayRetry = nil
        relayProblem = nil
        relayPoll?.cancel()
        relayPoll = nil
        portMap.close()
        if relay != nil { saveStats() }
        relay?.stop()
        relay = nil
        claim = nil
        ledger.detach()
        relaySnap = NetSnapshot()
        stayAwake()
    }

    @ObservationIgnored private var awake: NSObjectProtocol?

    /// Whether an idle Mac stays awake while the relay or the bots run. Off by default: it's the owner's electricity.
    var keepsMacAwake = UserDefaults.standard.bool(forKey: "server.keepAwake") {
        didSet {
            guard keepsMacAwake != oldValue else { return }
            UserDefaults.standard.set(keepsMacAwake, forKey: "server.keepAwake")
            if let a = awake { ProcessInfo.processInfo.endActivity(a) }
            awake = nil
            stayAwake()
        }
    }

    /// No App Nap while the relay or the bots run. In the menu bar the server has no window open, which is when macOS
    /// naps an app: its timers are bunched up and run late, so the bots' 10 Hz ticks and the network's 20 Hz would come
    /// in bursts, and riders would see the bots (and anyone relayed) lurch. The Mac can still sleep when it's idle,
    /// unless it's been asked not to (`keepsMacAwake`).
    private func stayAwake() {
        let needed = relay != nil || engine != nil
        if needed, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [keepsMacAwake ? .userInitiated : .userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                          reason: "Relaying riders and riding bots")
        } else if !needed, let a = awake {
            ProcessInfo.processInfo.endActivity(a)
            awake = nil
        }
    }

    /// Every few seconds, window or no window: the relay's state for the menu, and the bots' for their count. The
    /// relay is told where this Mac's bots are, so riders outside can be introduced to them through it.
    private func refreshRelay() {
        guard let relay else { return }
        relaySnap = relay.snapshot()
        tallyRelay()
        ledger.refresh()
        // The relay sees riders too: with the window closed, it's all the server sees (the tally weighs them by it).
        if !windowOpen { keepRatings() }
        if let e = engine {
            botState = e.state
            if !windowOpen { myBots = e.statuses() }
            if case .running = botState, !relayKnowsBots {
                let hubs = e.hubs()
                if !hubs.isEmpty { relay.connect(to: hubs); relayKnowsBots = true }
            }
        }
    }

    /// Adds the last few seconds of relaying to the server's tally (bytes carried, riders carried, riders linked).
    private func tallyRelay() {
        let now = Date()
        defer { relayTickAt = now }
        guard let last = relayTickAt else { relayBytesSeen = relaySnap.relayedBytes; return }
        // Never less than nothing: the clock can step back (a time sync), and that mustn't take time off the tally.
        let seconds = max(0, min(now.timeIntervalSince(last), 30))
        // The relay's count starts again when it restarts.
        let b = relaySnap.relayedBytes
        let bytes = b >= relayBytesSeen ? b - relayBytesSeen : b
        relayBytesSeen = b
        let riders = relaySnap.peers.filter { $0.connected && $0.card?.role == .rider }.map { String($0.key.hex.prefix(16)) }
        stats.add(seconds: seconds, bytes: bytes, carried: ridersCarried(now), riders: riders)
        // The tally moves all the time and can hold 200,000 riders' keys: every ten minutes, and on stopping.
        if now.timeIntervalSince(statsSavedAt) > 600 { saveStats() }
    }

    /// How many riders the relay is carrying now: riders (not observers, other relays or peers we haven't a card for)
    /// holding a seat whose traffic has moved in the last `carryingFor` seconds. A seat that's only kept, with nothing
    /// passing through it, carries nobody.
    private func ridersCarried(_ now: Date) -> Int {
        let held = relaySnap.relay.carriedBy
        for (key, bytes) in held where bytes != seatBytesSeen[key] {
            // A seat seen for the first time moved if it's carried anything since it was given.
            if seatBytesSeen[key] != nil || bytes > 0 { seatMovedAt[key] = now }
            seatBytesSeen[key] = bytes
        }
        seatBytesSeen = seatBytesSeen.filter { held[$0.key] != nil }
        seatMovedAt = seatMovedAt.filter { held[$0.key] != nil && now.timeIntervalSince($0.value) <= Self.carryingFor }
        let riders = Set(relaySnap.peers.filter { $0.card?.role == .rider }.map(\.key))
        return seatMovedAt.keys.filter { riders.contains($0) }.count
    }

    private func saveStats() {
        ServerFiles.save(stats, "server-stats.json")
        statsSavedAt = Date()
    }

    private func saveBook(force: Bool = false) {
        guard bookDirty, force || Date().timeIntervalSince(bookSavedAt) > 10 else { return }
        bookSavedAt = Date()
        bookDirty = false
        ServerFiles.save(book, "records.json") { [weak self] saved in
            if !saved { Task { @MainActor in self?.bookDirty = true } }
        }
    }

    // MARK: Bots

    /// What the Bots pane asks for, kept between launches.
    var fleet: FleetSettings = MonitorModel.loadFleet() {
        didSet { if fleet != oldValue { saveFleet() } }
    }
    private(set) var botState: BotEngine.State = .stopped
    private(set) var myBots: [BotStatus] = []
    private(set) var botLog: [LogLine] = []
    @ObservationIgnored private var engine: BotEngine?
    @ObservationIgnored private var hubsLinked = false
    @ObservationIgnored private var cachedIdentity: Identity?

    @ObservationIgnored private var node: PeerNode?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var crossings = HeardCrossings()
    @ObservationIgnored private var results = HeardResults()
    /// Each race's standings, and what's settled in them.
    @ObservationIgnored private var board = RaceBoard()
    /// The cards of the riders on show, by key.
    @ObservationIgnored private var cards: [String: PeerCard] = [:]
    @ObservationIgnored private var names: [String: (String, String)] = [:]
    @ObservationIgnored private var moderation = ModerationBook()
    @ObservationIgnored private var lastPrune = Date.distantPast

    /// `running` false makes one that does nothing at all, for the tests' pictures: no relay, no watching, nothing asked of
    /// the router or the network.
    init(running: Bool = true) {
        guard running else { return }
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-bots"), i + 1 < args.count, let n = Int(args[i + 1]) { fleet.count = n.clamped(1, FleetSettings.maxBots) }
        followSpecials(args.firstIndex(of: "-status").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "live")
        portMap.onChange = { [weak self] s in
            guard let self else { return }
            self.portState = s
            if s != .off { self.note("network", s.text) }
            print("[port] \(s.text)")
        }
        // Everything the server does goes by its identities: read before the relay, the bots and the watcher want them.
        cachedIdentity = storedIdentity("identity")
        for p in ServerFiles.problems() { note("exclamationmark.triangle", p) }
        if book.dropImpossible() { bookDirty = true }
        startRelay()
        // Watching starts with the window. Started in the menu bar, there's no window and nothing to watch for.
        if !Self.startsHidden { start() }
        if let i = args.firstIndex(of: "-pane"), i + 1 < args.count {
            pane = Pane(named: args[i + 1]) ?? .overview
        }
        if args.contains("-deploy-bots") || (botsComeBack && UserDefaults.standard.bool(forKey: Self.botsWereRiding)) {
            deployBots()
        } else {
            UserDefaults.standard.set(false, forKey: Self.botsWereRiding)
        }
        // The menu is opening.
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readLoginItem() }
        }
        // Quitting takes the bots off the road properly: each says goodbye to its peers.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            // Only wait for bots that are riding: while their IDs are still being made (proof of work, possibly
            // minutes) the engine's queue is busy and waiting would hang the quit, and there are no peers to tell.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.portMap.close()
                self.saveStats()
                self.saveBook(force: true)
                self.saveRatings(all: true)
                ServerFiles.finish()
                self.relay?.stop()
                guard let e = self.engine else { return }
                e.stop(wait: e.state == .running)
            }
        }
        MonitorSnapshot.scheduleIfAsked(self)
    }

    static var supportDirectory: URL { ServerFiles.directory }

    /// The identity kept in the server's folder under `name` (`IdentityFile`), or nil if it's there and can't be read: then
    /// whatever wanted it stays off, rather than going on under another. Either way, and if a damaged one had to be set
    /// aside, the menu and the log say so: the relay's may be a tally key.
    private func storedIdentity(_ name: String) -> Identity? {
        func say(_ text: String) {
            guard identityNotice != text else { return }
            identityNotice = text
            note("key.slash", text)
            print("[identity] \(text)")
        }
        do {
            let loaded = try IdentityFile.load(Self.supportDirectory.appendingPathComponent(name))
            if let aside = loaded.setAside {
                say("This server's \(name) file was damaged. It's kept as \(aside.lastPathComponent), and a new identity was made: \(loaded.identity.shortID)")
            }
            return loaded.identity
        } catch {
            say("\(error)")
            return nil
        }
    }

    /// The watcher's identity, read again if it couldn't be before.
    private func identity() -> Identity? {
        if cachedIdentity == nil { cachedIdentity = storedIdentity("identity") }
        return cachedIdentity
    }

    /// This Mac's operator ID: the monitor's short ID, sent in every bot it runs.
    var operatorID: String { cachedIdentity?.shortID ?? "unknown" }

    /// Whether bots that were riding when the server last stopped (a crash, a restart of the Mac) are deployed again when it
    /// opens. Off by default.
    var botsComeBack = UserDefaults.standard.bool(forKey: "server.botsComeBack") {
        didSet { UserDefaults.standard.set(botsComeBack, forKey: "server.botsComeBack") }
    }
    private static let botsWereRiding = "server.botsWereRiding"

    private static func loadFleet() -> FleetSettings {
        ServerFiles.load(FleetSettings.self, "fleet.json") ?? FleetSettings()
    }

    private func saveFleet() {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(fleet).write(to: Self.supportDirectory.appendingPathComponent("fleet.json"), options: .atomic)
    }

    var botsRunning: Bool {
        switch botState {
        case .running, .preparing: true
        default: false
        }
    }

    /// Puts the fleet on the road: on the network the monitor is watching.
    func deployBots() {
        stopBots()
        guard let id = identity() else {
            noteBot("The bots can't ride: this server's identity can't be read")
            return
        }
        var s = fleet
        s.count = s.count.clamped(1, FleetSettings.maxBots)
        s.network = network
        var opts = BotEngine.Options(settings: s, operatorID: id.shortID, directory: Self.supportDirectory.appendingPathComponent("Bots"))
        // Fill races' empty places, as a server does: first, from three minutes before the start.
        if s.fills { opts.fill = .server(max: s.fillLimit) }
        let e = BotEngine(opts)
        e.onLog = { [weak self] line in Task { @MainActor in self?.noteBot(line) } }
        e.start()
        engine = e
        hubsLinked = false
        relayKnowsBots = false
        botState = e.state
        UserDefaults.standard.set(true, forKey: Self.botsWereRiding)
        noteBot("Deploying \(s.count) bot\(s.count == 1 ? "" : "s") on \(s.network)")
        stayAwake()
    }

    func stopBots() {
        guard let e = engine else { return }
        UserDefaults.standard.set(false, forKey: Self.botsWereRiding)
        e.stop()
        engine = nil
        myBots = []
        botState = .stopped
        stayAwake()
    }

    private func noteBot(_ text: String) {
        botLog.insert(LogLine(at: Date(), symbol: "cpu", text: text), at: 0)
        if botLog.count > 300 { botLog.removeLast(botLog.count - 300) }
        note("cpu", text)
    }

    /// Keeps the calendar's specials up to date from bikar.app's status file (`-status <file|url|off>` to try one out),
    /// so the bots ride the same events as the app's riders: at launch, then every 15 minutes, as the app's copy changes.
    private func followSpecials(_ source: String) {
        guard source != "off" else { return }
        Task.detached(priority: .utility) {
            while !Task.isCancelled {
                print("[status] specials: \(await SpecialsFeed.refresh(from: source))")
                try? await Task.sleep(for: .seconds(15 * 60))
            }
        }
    }

    func start() {
        guard node == nil else { return }
        guard let id = identity() else {
            status = "Not watching: this server's identity can't be read"
            return
        }
        var cfg = PeerNode.Config()
        cfg.network = network
        cfg.maxConnections = watchLimit
        cfg.relayBudget = 0
        cfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
        cfg.cache = NetCacheStore.load("monitor.netCache")
        // Developer option: `-seed host:port` to watch a swarm directly.
        if let i = CommandLine.arguments.firstIndex(of: "-seed"), i + 1 < CommandLine.arguments.count, let ep = Endpoint(CommandLine.arguments[i + 1]) {
            cfg.seeds = [ep]
        }
        // The relay on this Mac is the watcher's first way in: it already knows everyone linked to it.
        if relay != nil, relayPort != 0 { cfg.seeds.append(.local(port: relayPort)) }
        let card = PeerCard.observer(name: "Bikar Server", network: network, pow: id.nonce)
        guard let n = try? PeerNode(identity: id, card: card, config: cfg) else {
            status = "Couldn't open a UDP socket"
            return
        }
        n.onEvent = { [weak self] e in Task { @MainActor in self?.handle(e) } }
        n.onCache = { NetCacheStore.save($0, "monitor.netCache") }
        n.start()
        node = n
        startedAt = Date()
        status = "Watching \(network)"
        note("antenna.radiowaves.left.and.right", "Watching \(network) on UDP \(n.port)")
        poll = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        poll?.cancel()
        poll = nil
        node?.stop()
        node = nil
    }

    func restart() {
        stop()
        riders = []
        races = []
        board = RaceBoard()
        crossings = HeardCrossings()
        results = HeardResults()
        history = []
        start()
    }

    private func refresh() {
        if let e = engine {
            botState = e.state
            myBots = e.statuses()
            if case .running = botState, !hubsLinked, let node {
                // Say hello to our own bots straight away (they'd be found anyway, through Wi-Fi or other peers).
                let hubs = e.hubs()
                if !hubs.isEmpty { node.connect(to: hubs); hubsLinked = true }
            }
        }
        // Paused, crossings, results and reports still come in: forget old ones all the same.
        guard !paused, let node else {
            pruneRaces()
            saveBook()
            keepRatings()
            return
        }
        snap = node.snapshot()
        let mineKeys = Set(myBots.map(\.id))
        var rows: [RiderRow] = []
        cards = [:]
        for p in snap.peers {
            guard let c = p.card, c.role == .rider, let st = p.state, st.map > 0, p.stateAge < 30 else { continue }
            let design = MapLibrary.find(index: Int(st.map))
            let hidden = moderation.hidesName(key: p.key.hex, name: c.name)
            let mass = Double(max(c.massKg - 9, 30))
            var row = RiderRow(
                key: p.key.hex, shortID: Identity.shortID(p.key), name: hidden ? "Rider \(Identity.shortID(p.key))" : NameRules.tidy(c.name),
                flag: FlagChoice.emoji(c.flag), category: c.category, mapIndex: Int(st.map), mapName: design?.name ?? MapGroups.place(index: Int(st.map)),
                mode: RideMode(rawValue: st.mode) ?? .freeRide, race: st.race, lap: Int(st.lap), line: Int(st.line), s: Double(st.s),
                progressKm: Double(st.progress) / 1000, speedKph: Double(st.speed) * 3.6, power: Int(st.power), wkg: Double(st.power) / mass,
                cadence: Int(st.cadence), lane: st.laneIndex, matches: Double(st.matches) / 255, flags: st.flags, linked: p.connected,
                viaRelay: p.viaRelay, onLAN: p.onLAN, rttMs: p.rtt.map { Int($0 * 1000) }, seenAgo: p.stateAge,
                endpoint: p.endpoint?.description ?? "—", app: c.app, nameHidden: hidden,
                isBot: c.isBot, botOperator: c.botOperator, botStyle: c.botStyle.flatMap(BotStyle.init(rawValue:)), botWkg: c.botWkg,
                mine: mineKeys.contains(p.key.hex), ageBand: c.riderAgeBand)
            if let design {
                // Where they are on the lap's profile (a fork's other road has its own heights).
                let lap = MapLap.of(design)
                row.lapPos = lap.mainEquivalent(line: row.line, s: row.s)
                row.elevation = lap.road.elevation(line: row.line, s: row.s)
                row.grade = lap.road.profile(row.line).grade(at: row.s)
            }
            rows.append(row)
            cards[row.key] = c
            names[p.key.hex] = (row.name, row.flag)
        }
        let before = Set(riders.map(\.key))
        let after = Set(rows.map(\.key))
        for r in rows where !before.contains(r.key) { note("person.fill.badge.plus", "\(r.flag) \(r.name) is riding \(r.mapName) (\(r.mode.title.lowercased()))") }
        for k in before.subtracting(after) { if let n = names[k] { note("person.fill.badge.minus", "\(n.1) \(n.0) left") } }
        riders = MapGroups.sorted(rows)
        history.append((Date(), rows.count))
        if history.count > 1800 { history.removeFirst(history.count - 1800) }
        pruneRaces()
        races = findRaces()
        commentate()
        saveBook()
        keepRatings()
    }

    // MARK: Ratings

    static var ratingsDirectory: URL {
        let dir = supportDirectory.appendingPathComponent("Ratings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func loadRatings() -> (book: RatingBook, witness: RatingWitness) {
        // A server hears everyone: room for far more than a phone keeps.
        var book: RatingBook = ServerFiles.load(RatingBook.self, "book.json", in: ratingsDirectory) ?? RatingBook()
        book.maxEntries = 100_000
        book.prune(now: Date().timeIntervalSince1970)
        var witness: RatingWitness = ServerFiles.load(RatingWitness.self, "witness.json", in: ratingsDirectory) ?? RatingWitness()
        witness.maxKeys = 200_000
        return (book, witness)
    }

    /// Once a minute: the riders in sight (the watcher's and the relay's) noted as seen, the ledger's tally told, and
    /// the ratings saved if anything changed.
    private func keepRatings() {
        guard Date().timeIntervalSince(ratingsSeenAt) > 60 else { return }
        ratingsSeenAt = Date()
        let now = Date().timeIntervalSince1970
        // Paused, the watcher's picture stands still: only who the relay sees is here now.
        for p in (paused ? [] : snap.peers) + relaySnap.peers where p.card?.role == .rider {
            if ratings.witness.note(p.key, bot: p.card?.isBot == true, at: now) { witnessDirty = true }
        }
        ledger.see(ratings.witness)
        saveRatings()
    }

    /// Saves what has changed: the ratings now, the riders seen every ten minutes, or now with `all` (on quitting). What
    /// couldn't be written is tried again next time.
    private func saveRatings(all: Bool = false) {
        let dir = Self.ratingsDirectory
        if ratingsDirty {
            ratingsDirty = false
            ServerFiles.save(ratings.book, "book.json", in: dir) { [weak self] saved in
                if !saved { Task { @MainActor in self?.ratingsDirty = true } }
            }
        }
        if witnessDirty, all || Date().timeIntervalSince(witnessSavedAt) >= RatingWitness.savedEvery {
            witnessDirty = false
            witnessSavedAt = Date()
            ServerFiles.save(ratings.witness, "witness.json", in: dir) { [weak self] saved in
                if !saved { Task { @MainActor in self?.witnessDirty = true } }
            }
        }
    }

    // MARK: Commentary

    /// What the commentator remembers about a race between looks.
    struct Caller {
        /// The break that's been called, and one that might be (who, since when): a break has to hold its gap
        /// for a while before it's called, and be gone a while before it's caught, so a rider hovering on the
        /// edge of the gap isn't called clear and caught every few seconds.
        var breakKeys: Set<String> = []
        var maybeBreak: Set<String> = []
        var maybeSince = Date.distantPast
        var goneSince: Date?
        /// The gap last called, so only a real change is called again.
        var lastGap = 0.0
        var lastGapLine = Date.distantPast
        var leadLap = -1
        var lastSprintLine = Date.distantPast
    }

    /// How long a break must hold (and how big its gap must be) before it's called, and how long it must be gone
    /// before it's caught.
    static let breakHolds = 10.0
    static let breakGap = 3.0
    /// A gap is called again only once it has moved this much (or a sixth of itself), and no more than once a minute.
    static let gapMoves = 20.0
    static let gapEvery = 60.0

    /// Looks at every race's groups each second and says what's changed: a break going clear, its lead growing or
    /// shrinking (when it moves by a fair amount), the catch, the last lap, a sprint opening.
    private func commentate() {
        let now = Date()
        for race in races where race.event != nil {
            // Those who've crossed the line are out of it (their finish arrives before their state says so).
            let done = finishTimes[race.id] ?? [:]
            let groups = RoadGroups.make(race.riders.filter { done[$0.key] == nil }, circular: nil)
            guard !groups.isEmpty else { continue }
            var c = callers[race.id] ?? Caller()
            // The break has reached the finish: it wasn't caught, and there's nothing more to say about it.
            if c.breakKeys.contains(where: { done[$0] != nil }) { c.breakKeys = []; c.goneSince = nil }
            let front = groups[0]
            let bunch = groups.max { $0.riders.count < $1.riders.count }!
            // A chase starts the categories apart, so the early starters are clear from the gun: no "go clear" call.
            let chase = race.event?.mode == .chase
            if front.isBreak, bunch.behindLeaders >= Self.breakGap {
                let keys = Set(front.riders.map(\.key))
                c.goneSince = nil
                if c.breakKeys.isEmpty || c.breakKeys.isDisjoint(with: keys) {
                    // A new break: called once it has held for a while.
                    if keys != c.maybeBreak { c.maybeBreak = keys; c.maybeSince = now }
                    if now.timeIntervalSince(c.maybeSince) >= Self.breakHolds {
                        if !chase {
                            say(race.id, "bolt.horizontal.fill", front.riders.count == 1 ? "\(who(front.riders)) attacks and goes clear"
                                : "\(who(front.riders)) go clear")
                        }
                        c.breakKeys = keys
                        c.lastGap = bunch.behindLeaders
                        c.lastGapLine = now
                    }
                } else {
                    // The same break (riders may bridge up to it or drop out of it): how its lead is doing.
                    c.breakKeys = keys
                    // Called when it has moved by a fair amount (20 s, or a sixth of it), and at most once a minute.
                    let gap = bunch.behindLeaders
                    let change = gap - c.lastGap
                    if abs(change) >= max(Self.gapMoves, c.lastGap / 6), now.timeIntervalSince(c.lastGapLine) >= Self.gapEvery {
                        let text = change > 0
                            ? (chase ? "The leaders are holding them off: \(Format.clock(gap)) now" : "The break's lead is up to \(Format.clock(gap))")
                            : (chase ? "The bunch is reeling them in: \(Format.clock(gap)) to close" : "The bunch is closing in: \(Format.clock(gap))")
                        say(race.id, "stopwatch", text)
                        c.lastGap = gap
                        c.lastGapLine = now
                    }
                }
            } else {
                c.maybeBreak = []
                if !c.breakKeys.isEmpty, Set(front.riders.map(\.key)).isSubset(of: c.breakKeys) {
                    // Still the break at the front, only no longer a break by numbers (the bunch behind has split up).
                    c.goneSince = nil
                } else if !c.breakKeys.isEmpty {
                    if c.goneSince == nil { c.goneSince = now }
                    if let gone = c.goneSince, now.timeIntervalSince(gone) >= Self.breakHolds {
                        let caught = chase ? "The leaders are caught" : "The break is caught"
                        say(race.id, "arrow.triangle.merge", groups.count == 1 ? "\(caught): they're all together" : caught)
                        c.breakKeys = []
                        c.lastGap = 0
                        c.goneSince = nil
                    }
                }
            }
            if let laps = race.event?.laps, laps > 1, let lead = front.riders.first?.lap {
                if lead > c.leadLap, c.leadLap >= 0 {
                    say(race.id, lead == laps - 1 ? "bell.fill" : "arrow.clockwise", lead == laps - 1 ? "Last lap!" : "Lap \(lead + 1) of \(laps)")
                }
                c.leadLap = max(c.leadLap, lead)
            }
            // Who opens a sprint: the first of the front group to go, once per sprint, with the numbers only once
            // they're a sprint's (the flag goes up a moment before the power does).
            if let r = front.riders.first(where: { $0.flags.contains(.sprinting) }), now.timeIntervalSince(c.lastSprintLine) > 45 {
                say(race.id, "bolt.fill", "\(r.flag) \(r.name) opens the sprint" + (r.wkg >= 5 ? ": \(r.power) W, \(String(format: "%.1f", r.wkg)) W/kg" : ""))
                c.lastSprintLine = now
            }
            callers[race.id] = c
        }
        // Races that have gone: forget them.
        let live = Set(races.map(\.id))
        callers = callers.filter { live.contains($0.key) }
        commentary = commentary.filter { live.contains($0.key) || ($0.value.first.map { now.timeIntervalSince($0.at) < 1800 } ?? false) }
    }

    private func say(_ race: UInt64, _ symbol: String, _ text: String) {
        var lines = commentary[race] ?? []
        lines.insert(LogLine(at: Date(), symbol: symbol, text: text), at: 0)
        if lines.count > 40 { lines.removeLast(lines.count - 40) }
        commentary[race] = lines
    }

    /// "🇬🇧 Sam", "🇬🇧 Sam and 🇫🇷 Anne", "Sam, Anne and Jo", or "5 riders".
    private func who(_ rs: [RiderRow]) -> String {
        switch rs.count {
        case 1: return "\(rs[0].flag) \(rs[0].name)"
        case 2: return "\(rs[0].flag) \(rs[0].name) and \(rs[1].flag) \(rs[1].name)"
        case 3: return "\(rs[0].name), \(rs[1].name) and \(rs[2].name)"
        default: return "\(rs.count) riders"
        }
    }

    /// The calendar race a race id belongs to (any category's), if it's one of the calendar's.
    private func event(for race: UInt64) -> EventSpec? {
        let now = Date()
        if abs(now.timeIntervalSince(calendar.at)) > 10 {
            let all = EventCalendar.events(around: now, before: 3, after: 2).flatMap(\.categoryRaces)
            calendar = (now, Dictionary(all.map { ($0.race64, $0) }, uniquingKeysWith: { a, _ in a }))
        }
        return calendar.races[race]
    }
    /// The calendar's races by id, worked out at most every ten seconds: it's asked for every crossing and result heard.
    @ObservationIgnored private var calendar: (at: Date, races: [UInt64: EventSpec]) = (.distantPast, [:])

    /// A crossing heard: the first over each summit and sprint banner on each lap goes in today's winners and the
    /// commentary, and so does each finisher, in order.
    private func called(_ from: Data, _ m: CrossingMsg) {
        // Barred riders aren't called, and a time that isn't one would stop records.json saving (JSON has no NaN).
        guard m.kind != .lap, !moderation.isBarred(key: from.hex), m.time.isFinite, m.time >= 0 else { return }
        let row = riders.first { $0.key == from.hex }
        // Names come from riders' cards, already hidden if they should be (`refresh`).
        let name = names[from.hex] ?? (Identity.shortID(from), "")
        let rider = "\(name.1) \(name.0)".trimmingCharacters(in: .whitespaces)
        let e = event(for: m.race)
        let design = e?.design ?? row.flatMap { MapLibrary.find(index: $0.mapIndex) }
        let title = e.map { "\($0.title) · \($0.design?.name ?? $0.mapID)" } ?? "Private race"
        switch m.kind {
        case .kom, .sprint:
            // Only a banner the map has, on a lap that could be one.
            guard (0..<1000).contains(m.lap),
                  let banner = design.flatMap({ d in MapLap.of(d).segments.first { $0.id == m.index }?.name }) else { return }
            let over = "\(m.kind.rawValue)|\(m.index)|\(m.lap)"
            guard firstOver[m.race]?[over].map({ m.time < $0 - 0.01 }) ?? true else { return }
            let first = firstOver[m.race]?[over] == nil
            firstOver[m.race, default: [:]][over] = m.time
            bookDirty = book.add(RaceBook.Win(id: "\(m.race)|\(over)", kind: m.kind == .kom ? .kom : .sprint, at: Date().timeIntervalSince1970,
                                              event: title, place: banner, lap: m.lap + 1, name: name.0, flag: name.1,
                                              category: Self.category(row?.category ?? ""), time: m.time, bot: row?.isBot, key: from.hex)) || bookDirty
            if first {
                say(m.race, m.kind == .kom ? "mountain.2.fill" : "bolt.fill",
                    m.kind == .kom ? "\(rider) is first over \(banner)" : "\(rider) takes the sprint at \(banner)")
            }
        case .finish:
            var times = finishTimes[m.race] ?? [:]
            guard times[from.hex] == nil else { return }
            times[from.hex] = m.time
            finishTimes[m.race] = times
            let place = times.values.filter { $0 < m.time }.count + 1
            let best = times.values.min() ?? m.time
            say(m.race, "flag.checkered", place == 1 ? "\(rider) crosses the line first in \(Format.clock(m.time))"
                : "\(rider) finishes \(Self.ordinal(place)), +\(Format.clock(m.time - best))")
        case .lap:
            break
        }
    }

    static func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
        return "\(n)\(suffix)"
    }

    /// Forgets crossings and results of races nobody is riding and the calendar no longer shows, so a monitor left
    /// running for days doesn't keep every race it ever saw.
    private func pruneRaces() {
        let now = Date()
        guard now.timeIntervalSince(lastPrune) > 60 else { return }
        lastPrune = now
        var live = Set(riders.map(\.race))
        for event in EventCalendar.events(around: now, before: 3, after: 2) {
            live.insert(event.race64)
            for e in event.categoryRaces { live.insert(e.race64) }
        }
        crossings.keep(live)
        results.keep(live)
        board.keep(live)
        firstOver = firstOver.filter { live.contains($0.key) }
        finishTimes = finishTimes.filter { live.contains($0.key) }
        let keys = Set(riders.map(\.key))
        names = names.filter { keys.contains($0.key) }
        let dayAgo = now.addingTimeInterval(-86_400)
        reports.removeAll { $0.at < dayAgo }
    }

    /// A rider's name as the records and the log may show it: nil if it's unacceptable or hidden, or the rider is
    /// barred (the checks the app makes before keeping a lap record, and the hide list's).
    private func recordName(_ key: Data, _ name: String) -> String? {
        guard NameRules.isAcceptable(name), !moderation.isBarred(key: key.hex), !moderation.hidesName(key: key.hex, name: name) else { return nil }
        return NameRules.tidy(name)
    }

    /// Takes a lap out of the records (the Records pane's Remove).
    func remove(_ lap: RaceBook.Lap, map: String) {
        book.laps[map]?.removeAll { $0 == lap }
        bookDirty = true
        saveBook(force: true)
    }

    /// A category as the records keep it: one of A–D, or none.
    static func category(_ s: String) -> String { RiderCategory(rawValue: s)?.rawValue ?? "" }

    private func handle(_ e: NetEvent) {
        switch e {
        case .crossing(let from, let m):
            guard crossings.add(m, from: from.hex) else { break }
            called(from, m)
            let who = names[from.hex].map { "\($0.1) \($0.0)" } ?? Identity.shortID(from)
            switch m.kind {
            case .finish: note("flag.checkered", "\(who) finished in \(Format.clock(m.time))")
            case .kom, .sprint: note(m.kind == .kom ? "mountain.2.fill" : "bolt.fill", "\(who) crossed a \(m.kind == .kom ? "summit" : "sprint banner") (lap \(m.lap + 1))")
            case .lap: break
            }
        case .result(let from, let m):
            results.add(m, from: from.hex)
            // Into today's winners and the log only on a map this server knows, under a name it may show.
            guard let design = MapLibrary.find(m.map), let name = recordName(from, m.name) else { break }
            let mode = RideMode(wireName: m.mode)?.title ?? "Race"
            let flag = FlagChoice.emoji(m.flag)
            if m.place == 1, m.time.map({ $0.isFinite && $0 >= 0 }) ?? true {
                // The winner, as their phone placed them (from everyone's signed crossings).
                let e = event(for: m.race)
                let title = e.map { "\($0.title) · \($0.design?.name ?? $0.mapID)" } ?? "Private \(mode.lowercased())"
                bookDirty = book.add(RaceBook.Win(id: "\(m.race)|race", kind: .race, at: Date().timeIntervalSince1970, event: title,
                                                  place: design.name, lap: nil, name: name, flag: flag,
                                                  category: Self.category(m.category), time: m.time, bot: m.bot, key: from.hex)) || bookDirty
            }
            note("trophy.fill", "\(flag) \(name): \(mode) on \(design.name)" + (m.place.map { ", P\($0)" } ?? ""))
        case .lap(let from, let m, _):
            // The app's own checks before it keeps a lap record, and only maps this server knows.
            guard let design = MapLibrary.find(m.map), let name = recordName(from, m.name), m.lapTime.isFinite, m.at.isFinite else { break }
            let bot = riders.first { $0.key == from.hex }?.isBot
            let lap = RaceBook.Lap(name: name, flag: FlagChoice.emoji(m.flag), category: Self.category(m.category), time: m.lapTime,
                                   avgPower: max(0, m.avgPower), at: m.at, bot: bot, key: from.hex)
            guard RaceBook.isPossible(lap.time, length: MapLap.of(design).length) else { break }
            if let place = book.add(lap, map: design.id) {
                bookDirty = true
                if place == 1 { note("trophy.fill", "Lap record on \(design.name): \(lap.flag) \(lap.name), \(Format.clock(m.lapTime))") }
            }
            note("stopwatch", "\(lap.flag) \(name) lapped \(design.name) in \(Format.clock(m.lapTime))")
        case .report(let from, let m):
            // A rider's key, once per reporter (one peer can't run the count up), the newest `reportsKept`.
            guard m.target.count == 64, m.target.allSatisfy(\.isHexDigit),
                  !reports.contains(where: { $0.target == m.target && $0.reporter == from.hex }) else { break }
            reports.insert((Date(), m.target, from.hex, m.reason.rawValue), at: 0)
            if reports.count > Self.reportsKept { reports.removeLast(reports.count - Self.reportsKept) }
            note("exclamationmark.bubble", "A name was reported (\(m.reason.rawValue))")
        case .hideList(let h):
            // Only a maintainer-signed list that's newer than the one we hold (anyone can send one).
            guard moderation.adopt(h) else { break }
            hideListVersion = h.version
            // Records already kept go by the new list too.
            if book.drop(where: { key, name in moderation.isBarred(key: key ?? "") || moderation.hidesName(key: key ?? "", name: name) }) { bookDirty = true }
            note("eye.slash", "Hide list v\(h.version) is circulating (\(h.entries.count) entries)")
        case .rating(let from, let m, let raw, let time):
            guard ratings.book.take(RatingBook.Entry(key: from, signed: time, rating: m, raw: raw), now: Date().timeIntervalSince1970) else { break }
            ratingsDirty = true
            note("star.fill", "A map was rated \(m.stars) star\(m.stars == 1 ? "" : "s") (\(m.map.prefix(12)))")
        case .joined, .left, .thumbs, .start, .archived, .delivered:
            // The watcher keeps no ledger: the relay does, and its events go to its tally (`LedgerWatch`).
            break
        }
    }

    private func note(_ symbol: String, _ text: String) {
        log.insert(LogLine(at: Date(), symbol: symbol, text: text), at: 0)
        if log.count > 600 { log.removeLast(log.count - 600) }
    }

    // MARK: Derived

    func riders(onCourse index: Int) -> [RiderRow] { riders.filter { $0.mapIndex == index } }

    var coursesInUse: Int { Set(riders.map(\.mapIndex)).count }

    /// People on the app (riders whose card doesn't say bot).
    var people: [RiderRow] { riders.filter { !$0.isBot } }
    var bots: [RiderRow] { riders.filter(\.isBot) }

    /// Bots on the network by who runs them, most first; yours marked.
    var botsByOperator: [(id: String, count: Int, mine: Bool)] {
        let groups = Dictionary(grouping: bots) { $0.botOperator ?? "?" }
        return groups.map { (id: $0.key, count: $0.value.count, mine: $0.key == operatorID) }
            .sorted { ($0.mine ? 1 : 0, $0.count) > ($1.mine ? 1 : 0, $1.count) }
    }

    /// Races in progress or about to start, from the calendar (each of its races split into one per category, A
    /// first) plus any private races riders are in. Worked out once a second with the riders (`refresh`), not when it's
    /// read: the standings remember what they've settled, and mustn't go on settling with the riders paused.
    private(set) var races: [RaceView] = []

    private func findRaces() -> [RaceView] {
        let now = Date()
        let calendar = EventCalendar.events(around: now, before: 2, after: 2).filter { $0.mode.isRace }
        let byRace = Dictionary(grouping: riders, by: \.race)
        var out: [RaceView] = []
        var seen = Set<UInt64>()
        for event in calendar {
            for e in event.categoryRaces {
                // Read once: the ID is a hash worked out each time it's asked for.
                let id = e.race64
                let rs = byRace[id] ?? []
                let rt = now.timeIntervalSince(e.start)
                guard !rs.isEmpty || (rt > -600 && rt < 3600 && !results[id].isEmpty) else { continue }
                seen.insert(id)
                out.append(RaceView(id: id, title: e.title, subtitle: e.subtitle, event: e, riders: rs, standings: standings(e, id, rs, rt),
                                    raceTime: rt, group: event.id, category: e.category))
            }
        }
        // Group rides and workouts carry a race id too, but they aren't races.
        let social = Set(EventCalendar.events(around: now, before: 3, after: 2).filter { !$0.mode.isRace }.map(\.race64))
        let others = Dictionary(grouping: riders.filter { $0.race != 0 && !seen.contains($0.race) && !social.contains($0.race) && $0.mode.isRace },
                                by: \.race)
        for (race, rs) in others {
            let mode = rs.first?.mode ?? .scratch
            out.append(RaceView(id: race, title: "Private \(mode.title.lowercased())", subtitle: "\(rs.first?.mapName ?? "") · \(String(format: "%016llx", race).prefix(8))",
                                event: nil, riders: rs, standings: [], raceTime: nil, group: "private-\(race)", category: nil))
        }
        return out
    }

    /// The races grouped by calendar event: each event with its category races, A first.
    var raceGroups: [(id: String, title: String, subtitle: String, raceTime: Double?, races: [RaceView])] {
        var order: [String] = []
        var by: [String: [RaceView]] = [:]
        for r in races {
            if by[r.group] == nil { order.append(r.group) }
            by[r.group, default: []].append(r)
        }
        return order.map { g in
            let rs = by[g]!.sorted { ($0.category?.rank ?? 9) > ($1.category?.rank ?? 9) }
            let e = rs.first?.event?.open
            return (g, e?.title ?? rs[0].title, e?.subtitle ?? rs[0].subtitle, rs.first?.raceTime, rs)
        }
    }

    private func standings(_ e: EventSpec, _ id: UInt64, _ rs: [RiderRow], _ raceTime: Double) -> [Standing] {
        let theirs = crossings[id]
        let riding = rs.map { r in
            let card = cards[r.key]
            return (entrant: Entrant(id: r.key, name: r.name, flag: r.flag, category: r.category, isYou: false, isBot: r.isBot,
                                     progress: r.progressKm * 1000, crossings: theirs[r.key] ?? [], gender: card?.riderGender, ageBand: r.ageBand,
                                     host: r.isBot ? r.botOperator : nil, genuine: card.map { FieldFill.isGenuine($0, race: e) } ?? true),
                    inPen: r.flags.contains(.inPen))
        }
        var out = board.standings(e, riding: riding, results: results[id], crossings: theirs,
                                  leavesOut: { moderation.isBarred(key: $0) }, now: raceTime)
        // Riders who have left go by the name they had: hidden as the riders' list would hide it now.
        let here = Set(rs.map(\.key))
        for i in out.indices where !here.contains(out[i].id) && moderation.hidesName(key: out[i].id, name: out[i].name) {
            out[i].name = "Rider \(Data(hex: out[i].id).map(Identity.shortID) ?? "")"
        }
        return out
    }

    /// Riders online by age band, people and bots counted apart (from their cards; "not given" for riders who
    /// haven't said, or whose version doesn't send it). Races don't rank by gender, so the server doesn't count it.
    var ageGroups: [(label: String, people: Int, bots: Int)] {
        func count(_ rows: [RiderRow]) -> (Int, Int) { (rows.filter { !$0.isBot }.count, rows.filter(\.isBot).count) }
        var a: [(String, Int, Int)] = []
        for b in AgeBand.allCases {
            let c = count(riders.filter { $0.ageBand == b })
            a.append((b.title, c.0, c.1))
        }
        let na = count(riders.filter { $0.ageBand == nil })
        a.append(("Not given", na.0, na.1))
        return a
    }
}

#if DEBUG
extension MonitorModel {
    /// Made-up riders, races and records, for the tests' pictures of the panes.
    func pose(riders: [RiderRow], races: [RaceView], book: RaceBook, stats: ServerStats, snap: NetSnapshot, relay: NetSnapshot,
              history: [(Date, Int)], log: [LogLine], commentary: [UInt64: [LogLine]]) {
        self.riders = MapGroups.sorted(riders)
        self.races = races
        self.book = book
        self.stats = stats
        self.snap = snap
        self.relaySnap = relay
        relayRuns = true
        self.history = history
        self.log = log
        self.commentary = commentary
    }
}
#endif
