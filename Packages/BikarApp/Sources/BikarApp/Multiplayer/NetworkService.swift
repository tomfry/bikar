import Foundation
import Observation
import BikarCore

/// Who you are when you ride with others: the name and flag you chose, and how you see others' names.
public struct MultiplayerProfile: Codable, Equatable, Sendable {
    public enum ShowNames: String, Codable, CaseIterable, Identifiable, Sendable {
        case everyone, riddenWith, nobody
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .everyone: tr("Everyone", comment: "Riding with others › whose names you see: everyone's.")
            
            case .riddenWith: tr("Riders I've ridden with", comment: "Riding with others › whose names you see.")
            case .nobody: tr("Nobody (flags and IDs only)", comment: "Riding with others › whose names you see: nobody's.")
            }
        }
    }

    public var name = ""
    public var flag = ""
    public var nameSince: Double = 0
    public var showNames: ShowNames = .everyone
    public var followWheel = true
    /// Run bots for your races when no Bikar Server has filled them (`FillHost`). Optional, so profiles saved before
    /// still load; on unless turned off.
    public var hostBots: Bool? = nil
    /// Count my rides (Settings › Privacy): whether your rides on each course go to the ledger (`LedgerFeed`) for
    /// everyone's totals. Optional, so profiles saved before still load; on unless turned off.
    var countRides: Bool? = nil
    var ridden: Set<String> = []
    var thumbsGiven = 0
    public var thumbsReceived = 0
    public var races = 0
    public var podiums = 0
    var wins = 0
    public var seriesPoints: [String: Int] = [:]

    public var isSet: Bool { NameRules.isAcceptable(name) }
    public var hostsBots: Bool { hostBots ?? true }
    public var countsRides: Bool { countRides ?? true }
    public var canRename: Bool { nameSince == 0 || Date().timeIntervalSince1970 - nameSince > NameRules.renameInterval }

    /// A rider who hasn't chosen a name yet.
    public init() {}
}

/// A fastest lap someone set on a map, with the signed message that proves it.
public struct LapRecord: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var flag: String
    public var category: String
    public var lapTime: Double
    var at: Double
    var raw: Data
    public var id: String { "\(key)|\(lapTime)" }
}

/// The app's place on the network: its identity, its peer node, what it can see, and what it has learned
/// (reports, the hide list, lap records). The node runs only while you're in "Ride with others" and the
/// app is in the foreground.
@MainActor @Observable
public final class NetworkService {
    /// The network this build rides on (the test network only with -bikar-mp-testnet).
    let network = LaunchFlags.mpTestNetwork ? BikarNetwork.test : BikarNetwork.main
    public private(set) var identity: Identity?
    public private(set) var makingIdentity = false
    /// (Tests set their own, with no node running.)
    public internal(set) var snapshot = NetSnapshot()
    public private(set) var isRunning = false
    public var moderation: ModerationBook {
        didSet {
            moderationRevision &+= 1
            save(moderation, "moderation")
        }
    }
    /// Goes up whenever `moderation` changes, for what's worked out from it (`MultiplayerSession.shownName`).
    @ObservationIgnored private(set) var moderationRevision = 0
    /// Why riding with others is off, from bikar.app's status file (a version that's too old, or a pause); nil when
    /// it's open, as it is with no file at all. The node won't start while it's set.
    public var gate: AppStatus.NetworkGate?
    /// The maintainers' signed list of extra places to start finding riders, the newest seen (kept from launch to
    /// launch). It only adds to the built-in ones.
    private(set) var networkStart: NetworkStart? { didSet { save(networkStart, "networkStart") } }
    public private(set) var records: [String: [LapRecord]] = [:]
    public private(set) var seriesResults: [String: [String: ResultMsg]] = [:]
    /// Events for the ride in progress.
    @ObservationIgnored var onEvent: ((NetEvent) -> Void)?
    /// A newer hide list was taken (from the status file or the network): the maps it hides, by ID (`HideList.maps`).
    @ObservationIgnored var onHideList: ((Set<String>) -> Void)?
    /// Map ratings (`MapRatings`): kept from the network, handed on when the node starts and to peers as they link, and
    /// told who the node can see.
    @ObservationIgnored weak var ratings: MapRatings? { didSet { ratings?.ownKey = identity?.publicKey } }
    /// The ledger (docs/ledger.md): what the rider's records are written from when the node runs, and everyone's totals
    /// for the courses on screen, fetched while it's linked to an archive server.
    @ObservationIgnored let ledger: LedgerFeed
    @ObservationIgnored weak var tallies: CourseTallies?

    /// A rider key made when less proof of work was asked: kept (same key, same rider) and brought up to
    /// date by `ensureIdentity`.
    @ObservationIgnored private var staleIdentity: Identity?
    @ObservationIgnored private var node: PeerNode?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var card: PeerCard?
    /// Lap records and series results waiting to be saved (`scheduleSave`).
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    /// What's kept from the network: lap records on maps this app knows, for a year, each no bigger than a lap
    /// record is; and series results for the last few weeks' series, so many per series.
    nonisolated static let recordAge: Double = 365 * 86_400
    nonisolated static let maxRecordBytes = 1_024
    nonisolated static let seriesWeeks = 8
    nonisolated static let maxSeriesResults = 2_000

    init(ledger: LedgerFeed = LedgerFeed()) {
        self.ledger = ledger
        moderation = Self.load("moderation") ?? ModerationBook()
        networkStart = (Self.load("networkStart") as NetworkStart?).flatMap { $0.isValid(trusting: ModerationBook.maintainerKeys) ? $0 : nil }
        records = Self.keptRecords(Self.load("records") ?? [:], now: Date().timeIntervalSince1970)
        seriesResults = Self.keptSeries(Self.load("series") ?? [:], now: Date())
        if let s = Keychain.get("bikar.identity"), let d = Data(base64Encoded: s), let id = Identity(exported: d) {
            if id.meetsWork() { identity = id } else { staleIdentity = id }
            MyHelmet.use(id)
        }
    }

    var hasIdentity: Bool { identity != nil }

    /// Makes your rider key (about a second of proof of work, the first time), or brings an older one up to the
    /// proof of work the network now asks for, keeping the key.
    public func ensureIdentity() async {
        guard identity == nil, !makingIdentity else { return }
        makingIdentity = true
        let stale = staleIdentity
        let id = await Task.detached(priority: .userInitiated) { stale?.meetingWork() ?? Identity.generate() }.value
        staleIdentity = nil
        Keychain.set(id.exported.base64EncodedString(), "bikar.identity")
        identity = id
        MyHelmet.use(id)
        ratings?.ownKey = id.publicKey
        makingIdentity = false
    }

    /// Wipes your rider key and history on this phone. Signed results already shared can't be recalled.
    public func deleteIdentity() {
        stop()
        if let key = identity?.publicKey ?? staleIdentity?.publicKey { ledger.forget(key: key, network: network) }
        Keychain.set(nil, "bikar.identity")
        identity = nil
        staleIdentity = nil
        ratings?.ownKey = nil
        MyHelmet.use(nil)
        records = [:]
        seriesResults = [:]
        moderation = ModerationBook()
        save(records, "records")
        save(seriesResults, "series")
    }

    /// Your card. Its category is the one you've earned (`RacingBook`, kept up to date by your progress). Your age
    /// band goes on it only if you've given a year of birth (never your year of birth).
    func card(profile: RiderProfile, mp: MultiplayerProfile, kit: Kit) -> PeerCard? {
        guard let identity else { return nil }
        let cat = CategoryStatus(RacingBook.record, placement: RiderCategory.of(ftp: profile.ftp, weightKg: profile.weightKg),
                                 weightKg: profile.weightKg)
        return PeerCard(name: NameRules.tidy(mp.name), flag: mp.flag, role: .rider, jersey: kit.colorHex, accent: kit.accentHex,
                        helmet: kit.helmetHex, pattern: kit.pattern.rawValue, category: cat.category.rawValue,
                        massKg: Int((profile.systemMass / 2).rounded() * 2), app: BikarNetwork.appVersion, network: network,
                        pow: identity.nonce, nameSince: mp.nameSince, shorts: kit.shortsHex, socks: kit.socksHex,
                        shoes: kit.shoesHex, bike: kit.bikeHex, skin: kit.skinHex,
                        categoryPoints: cat.next == nil ? nil : min(cat.points, CategoryLadder.pointsToPromotion - 1),
                        ageBand: profile.ageBand()?.rawValue, gender: nil, hosts: mp.hostsBots ? true : nil,
                        worlds: WorldsBook.claims)
    }

    /// The port your node listens on, for bots this device runs to find riders through it (`FillHost`).
    var localPort: UInt16? { node?.port }

    /// Sends your card again if what it says has changed (a promotion, new points).
    public func refreshCard(profile: RiderProfile, mp: MultiplayerProfile, kit: Kit) {
        guard isRunning, let c = card(profile: profile, mp: mp, kit: kit), c != self.card else { return }
        update(card: c)
    }

    func start(card: PeerCard) {
        guard node == nil, gate == nil, let identity else { return }
        var cfg = PeerNode.Config()
        cfg.network = network
        if let extra = networkStart, network == BikarNetwork.main {
            cfg.seedHosts += extra.nodes.filter { !cfg.seedHosts.contains($0) }
            cfg.routerHosts = extra.routers
        }
        cfg.cache = NetCacheStore.load("bikar.netCache")
        cfg.lapLength = { i in MapLap.of(index: Int(i)).map { Float($0.length) } }
        cfg.port = UInt16(exactly: UserDefaults.standard.integer(forKey: "bikar.port")) ?? 0
        // The ledger: the rider's records wait in an outbox on disk until archive servers take them. A device keeps
        // only its own (never others'), and isn't an archive server.
        cfg.archive = LedgerRules.policy()
        cfg.archives = false
        cfg.archiveDirectory = LedgerFeed.folder
        guard let n = (try? PeerNode(identity: identity, card: card, config: cfg))
            ?? (try? PeerNode(identity: identity, card: card, config: { var c = cfg; c.port = 0; return c }())) else { return }
        UserDefaults.standard.set(Int(n.port), forKey: "bikar.port")
        n.onEvent = { [weak self] e in Task { @MainActor in self?.handle(e) } }
        n.onCache = { NetCacheStore.save($0, "bikar.netCache") }
        n.start()
        // Ratings given while the node was off go out now (into the outbox too); then the rider's own ratings are
        // handed on as new, and a few others'.
        ratings?.sendUnsent { n.publish($0) }
        for r in ratings?.toShare(joining: false) ?? [] { n.reshare(r.raw, hops: r.hops) }
        // Rides counted and best laps set since the node last ran.
        ledger.catchUp(n, bestLaps: ownBestLaps)
        node = n
        self.card = card
        isRunning = true
        poll = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self, let node = self.node else { return }
                self.snapshot = node.snapshot()
                self.ratings?.saw(self.snapshot.peers)
                // Every few seconds, while an archive server is linked: the tallies the screens want.
                if tick % 10 == 0, let tallies = self.tallies, node.archiveStatus.archivePeers > 0 {
                    let slots = tallies.due()
                    if !slots.isEmpty { node.fetch(slots: slots) }
                }
                tick &+= 1
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Records whatever has changed since it was last recorded (a ride just counted, Count my rides turned on), if the
    /// node is running; otherwise it waits for the node to start.
    func catchUpLedger() {
        guard let node else { return }
        ledger.catchUp(node, bestLaps: ownBestLaps)
    }

    /// The rider's own fastest lap on each course, as the app keeps lap records (`records`).
    private var ownBestLaps: [LapRecord] {
        guard let me = identity?.publicKey.hex else { return [] }
        return records.values.compactMap { list in list.filter { $0.key == me }.min { $0.lapTime < $1.lapTime } }
    }

    public func stop() {
        flushSave()
        poll?.cancel()
        poll = nil
        node?.setLocal(nil)
        node?.stop()
        node = nil
        isRunning = false
        snapshot = NetSnapshot()
    }

    func update(card c: PeerCard) {
        card = c
        node?.updateCard(c)
    }

    // MARK: Riding

    func liveSnapshot() -> NetSnapshot { node?.snapshot() ?? snapshot }
    func setLocal(_ s: RiderState?) { node?.setLocal(s) }
    func publish(_ c: CrossingMsg) { node?.publish(c) }
    func publish(_ r: ResultMsg) { node?.publish(r) }
    func publish(_ s: StartMsg) { node?.publish(s) }
    func sendThumbs(to key: Data, race: UInt64) { node?.sendThumbs(to: key, race: race) }

    /// A lap. The rider's fastest yet on the course (faster than any of theirs the app keeps, or the ledger has) is a
    /// best lap: recorded in the ledger, and that very record gossiped. Returns its signed bytes (nil for any other lap,
    /// which is only gossiped).
    @discardableResult
    func publishLap(_ l: LapMsg) -> Data? {
        guard let node else { return nil }
        let me = node.identity.publicKey.hex
        let kept = records[l.map]?.filter { $0.key == me }.map(\.lapTime).min()
        let best = [kept, ledger.recordedBest(on: l.map, by: node)].compactMap { $0 }.min()
        guard best.map({ l.lapTime < $0 }) ?? true, let raw = node.publish(l, best: true) else {
            node.publish(l)
            return nil
        }
        ledger.recorded(best: l, by: node)
        return raw
    }

    /// Signs and sends a rating the rider has just given, when the node is running: as a new item, and into the
    /// outbox. Nil with the node off: the rating is signed on the phone and goes when the node next runs
    /// (`MapRatings.sendUnsent`).
    public func publishRating(_ m: RatingMsg) -> Data? { node?.publish(m) }

    public func report(key: Data, name: String, reason: ReportMsg.Reason) {
        moderation.hiddenByMe.insert(key.hex)
        node?.report(ReportMsg(target: key.hex, nameHash: ModerationBook.nameHash(name), reason: reason))
    }

    /// Takes the maintainers' hide list from the status file, if it's signed by a maintainer and newer than the one
    /// held (the same check as one that arrives from the network).
    @discardableResult
    func adoptHideList(_ list: HideList) -> Bool {
        guard list.isPlausible else { return false }
        var book = moderation
        guard book.adopt(list) else { return false }
        moderation = book
        node?.publish(list)
        onHideList?(book.hiddenMaps)
        return true
    }

    /// Takes a signed list of starting points, if a maintainer signed it and it's newer than the one held. It's used
    /// from the next time the node starts.
    @discardableResult
    func adoptNetworkStart(_ start: NetworkStart, trusting keys: [String] = ModerationBook.maintainerKeys) -> Bool {
        guard start.isValid(trusting: keys), start.version > (networkStart?.version ?? 0) else { return false }
        networkStart = start
        return true
    }

    public func hide(_ key: Data) { moderation.hiddenByMe.insert(key.hex) }
    public func unhide(_ key: String) { moderation.hiddenByMe.remove(key) }

    /// Passes the best few lap records for a map on to riders there.
    func shareRecords(map: String) {
        for r in (records[map] ?? []).prefix(5) { node?.reshare(r.raw) }
    }

    /// Riders on each map right now (by map index), from what the node can see.
    public func ridersByMap() -> [Int: Int] {
        var out: [Int: Int] = [:]
        for p in snapshot.peers where p.card?.role == .rider {
            if let st = p.state, st.map > 0, p.stateAge < 15 { out[Int(st.map), default: 0] += 1 }
        }
        return out
    }

    /// People and bots riding right now (on any map, or on one map by index), from what the node can see.
    public func counts(map: Int? = nil) -> (people: Int, bots: Int) {
        var people = 0, bots = 0
        for p in snapshot.peers where p.card?.role == .rider {
            guard let st = p.state, st.map > 0, p.stateAge < 15, map == nil || Int(st.map) == map else { continue }
            if p.card?.isBot == true { bots += 1 } else { people += 1 }
        }
        return (people, bots)
    }

    public func ridersIn(race: UInt64) -> Int {
        snapshot.peers.filter { $0.state?.race == race && $0.stateAge < 15 }.count
    }

    /// Riders in any of these races (an event's category races).
    public func ridersIn(races: [UInt64]) -> Int {
        let set = Set(races)
        return snapshot.peers.filter { ($0.state.map { set.contains($0.race) } ?? false) && $0.stateAge < 15 }.count
    }

    // MARK: Events

    private func handle(_ e: NetEvent) {
        switch e {
        case .lap(let from, let m, let raw):
            // Not kept (or passed on by `shareRecords`) when the name is unacceptable or the rider is barred.
            guard NameRules.isAcceptable(m.name), !moderation.isBarred(key: from.hex) else { break }
            noteRecord(key: from.hex, m, raw: raw)
        case .report(let from, let m):
            let origin = snapshot.peers.first { $0.key == from }.flatMap(ReportOrigin.of)
            moderation.noteReport(target: m.target, reporter: from.hex, origin: origin)
        case .hideList(let list):
            if moderation.adopt(list) { onHideList?(moderation.hiddenMaps) }
        case .rating(let from, let m, let raw, let time):
            // Not from a rider the maintainers bar.
            guard !moderation.isBarred(key: from.hex) else { break }
            ratings?.received(from: from, msg: m, raw: raw, signed: time)
        case .joined(let key):
            for r in ratings?.toShare(joining: true) ?? [] { node?.reshare(r.raw, to: key, hops: r.hops) }
        case .result(let from, let m):
            guard m.series != nil, !moderation.isBarred(key: from.hex) else { break }
            noteSeries(m, key: from.hex)
        case .archived(_, _, let raw, _):
            // On a device, only records it asked for: tallies (checked against the trusted keys there).
            tallies?.received(raw)
        default:
            break
        }
        onEvent?(e)
    }

    func noteRecord(key: String, _ m: LapMsg, raw: Data) {
        // Your own lap comes through here too, possibly with no name yet, so names are checked where laps arrive.
        // Only maps this app knows, laps from the last year, and records no bigger than a real one.
        guard m.lapTime > 30, Self.keeps(m, raw: raw, now: Date().timeIntervalSince1970) else { return }
        var list = (records[m.map] ?? []).filter { MapLap.isRideable($0.lapTime, on: m.map) }
        guard !list.contains(where: { $0.key == key && abs($0.lapTime - m.lapTime) < 0.01 }) else { return }
        list.append(LapRecord(key: key, name: m.name, flag: m.flag, category: m.category, lapTime: m.lapTime, at: m.at, raw: raw))
        // Best lap per rider, top 20.
        var best: [String: LapRecord] = [:]
        for r in list where best[r.key].map({ r.lapTime < $0.lapTime }) ?? true { best[r.key] = r }
        records[m.map] = Array(best.values.sorted { $0.lapTime < $1.lapTime }.prefix(20))
        scheduleSave()
    }

    func noteSeries(_ m: ResultMsg, key: String) {
        // Only the last few weeks' series, only their own stages, and so many results in each.
        guard let s = m.series, EventCalendar.isRecentSeries(s, now: Date(), weeks: Self.seriesWeeks) else { return }
        var table = seriesResults[s] ?? [:]
        guard SeriesTable.take(m, key: key, series: s, into: &table, limit: Self.maxSeriesResults) else { return }
        seriesResults[s] = table
        if seriesResults.count > Self.seriesWeeks + 2 { seriesResults = Self.keptSeries(seriesResults, now: Date()) }
        scheduleSave()
    }

    /// A map's records are kept by its name on the network (`MapLibrary.wireName`): a map you've added by its route and
    /// its whole ID, so records are kept per map ID, and only for an added map that's on this device. A lap quicker than
    /// anyone can ride isn't one (versions up to 0.9.8 sent part laps as whole ones).
    nonisolated static func keeps(_ m: LapMsg, raw: Data, now: Double) -> Bool {
        (MapLibrary.isMultiplayer(m.map) || MapLibrary.design(wireName: m.map) != nil)
            && raw.count <= maxRecordBytes && m.at > now - recordAge && m.at < now + 86_400
            && MapLap.isRideable(m.lapTime, on: m.map)
    }

    /// Records as they're kept: known maps (and added maps' records, kept before their maps load at launch), recent
    /// laps, the size of real ones.
    nonisolated static func keptRecords(_ all: [String: [LapRecord]], now: Double) -> [String: [LapRecord]] {
        var out: [String: [LapRecord]] = [:]
        for (map, list) in all where MapLibrary.isMultiplayer(map) || CustomMapNet.parse(map) != nil {
            let kept = list.filter { $0.raw.count <= maxRecordBytes && $0.at > now - recordAge && MapLap.isRideable($0.lapTime, on: map) }.prefix(20)
            if !kept.isEmpty { out[map] = Array(kept) }
        }
        return out
    }

    /// Series results as they're kept: the last few weeks' series, so many results each.
    nonisolated static func keptSeries(_ all: [String: [String: ResultMsg]], now: Date) -> [String: [String: ResultMsg]] {
        var out: [String: [String: ResultMsg]] = [:]
        for (s, table) in all where EventCalendar.isRecentSeries(s, now: now, weeks: seriesWeeks) {
            out[s] = table.count <= maxSeriesResults ? table : Dictionary(uniqueKeysWithValues: table.sorted { $0.key < $1.key }.prefix(maxSeriesResults).map { ($0.key, $0.value) })
        }
        return out
    }

    /// Saves lap records and series results a few seconds from now, at most once in that time, encoding off the main
    /// actor: in a busy race results arrive many a second, and each save writes them all.
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.pendingSave = nil
            let records = self.records, series = self.seriesResults
            await Task.detached(priority: .utility) {
                Self.store(records, "records")
                Self.store(series, "series")
            }.value
        }
    }

    /// Saves now anything `scheduleSave` is waiting to.
    private func flushSave() {
        guard let task = pendingSave else { return }
        task.cancel()
        pendingSave = nil
        Self.store(records, "records")
        Self.store(seriesResults, "series")
    }

    nonisolated private static func store<T: Encodable>(_ v: T, _ key: String) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: "bikar.mp.\(key)") }
    }

    // MARK: Storage

    private func save<T: Encodable>(_ v: T, _ key: String) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: "bikar.mp.\(key)") }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let d = UserDefaults.standard.data(forKey: "bikar.mp.\(key)") else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
}
