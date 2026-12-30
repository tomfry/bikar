import Foundation
import Synchronization

/// What the app sees of one rider (or monitor, or relay node) on the network.
public struct PeerSnapshot: Sendable, Identifiable {
    public var id: Data { key }
    public var key: Data
    public var card: PeerCard?
    public var state: RiderState?
    /// Seconds since the state arrived.
    public var stateAge: Double
    public var connected: Bool
    /// Seconds since the link was made.
    public var linkedFor: Double = 0
    public var viaRelay: Bool
    /// The relay carrying its packets, if any.
    public var relay: Data?
    public var onLAN: Bool
    public var endpoint: Endpoint?
    public var rtt: Double?
    /// Their clock minus ours, seconds.
    public var clockOffset: Double?
    public var lastHeardAge: Double
    public var source: String
    /// It keeps the ledger (an archive server: greeting flag 32).
    public var archives = false
    /// The peers it says it reaches directly, as an observer's crawl heard (empty on any other node): who's linked to
    /// whom, for Bikar Server's map of the network.
    public var reaches: [Data] = []

    public init(
        key: Data, card: PeerCard? = nil, state: RiderState? = nil, stateAge: Double, connected: Bool,
        linkedFor: Double = 0, viaRelay: Bool, relay: Data? = nil, onLAN: Bool, endpoint: Endpoint? = nil,
        rtt: Double? = nil, clockOffset: Double? = nil, lastHeardAge: Double, source: String, archives: Bool = false, reaches: [Data] = []) {
        self.key = key
        self.card = card
        self.state = state
        self.stateAge = stateAge
        self.connected = connected
        self.linkedFor = linkedFor
        self.viaRelay = viaRelay
        self.relay = relay
        self.onLAN = onLAN
        self.endpoint = endpoint
        self.rtt = rtt
        self.clockOffset = clockOffset
        self.lastHeardAge = lastHeardAge
        self.source = source
        self.archives = archives
        self.reaches = reaches
    }
}

public struct NetSnapshot: Sendable {
    public var peers: [PeerSnapshot] = []
    public var publicEndpoint: Endpoint?
    public var localPort: UInt16 = 0
    public var dht = MainlineDHT.Stats()
    public var dhtEnabled = false
    public var probes = 0
    public var connected = 0
    public var bytesInPerSec = 0
    public var bytesOutPerSec = 0
    public var packetsInPerSec = 0
    public var packetsOutPerSec = 0
    public var relayedBytes = 0
    /// The median of linked peers' clocks and our own, as an offset: add to our clock to get the network's.
    public var clockOffset: Double = 0
    public var running = false
    public var network = BikarNetwork.main
    /// How the connection is doing, for telling the rider when something's wrong (`NetHealth`).
    public var health = NetHealth()
    /// This node as a relay: how many riders it carries at once, and how many it's carrying.
    public var relay = RelayStats()
    /// The ledger (docs/ledger.md): a device's outbox, or a server's ledger (`PeerNode.archiveStatus`).
    public var archive = ArchiveStatus()

    public init(
        peers: [PeerSnapshot] = [], publicEndpoint: Endpoint? = nil, localPort: UInt16 = 0,
        dht: MainlineDHT.Stats = MainlineDHT.Stats(), dhtEnabled: Bool = false, probes: Int = 0, connected: Int = 0,
        bytesInPerSec: Int = 0, bytesOutPerSec: Int = 0, packetsInPerSec: Int = 0, packetsOutPerSec: Int = 0,
        relayedBytes: Int = 0, clockOffset: Double = 0, running: Bool = false, network: String = BikarNetwork.main,
        health: NetHealth = NetHealth(), relay: RelayStats = RelayStats()) {
        self.peers = peers
        self.publicEndpoint = publicEndpoint
        self.localPort = localPort
        self.dht = dht
        self.dhtEnabled = dhtEnabled
        self.probes = probes
        self.connected = connected
        self.bytesInPerSec = bytesInPerSec
        self.bytesOutPerSec = bytesOutPerSec
        self.packetsInPerSec = packetsInPerSec
        self.packetsOutPerSec = packetsOutPerSec
        self.relayedBytes = relayedBytes
        self.clockOffset = clockOffset
        self.running = running
        self.network = network
        self.health = health
        self.relay = relay
    }
}

public enum NetEvent: Sendable {
    case thumbs(from: Data, msg: ThumbsMsg)
    case crossing(from: Data, msg: CrossingMsg)
    case result(from: Data, msg: ResultMsg)
    case lap(from: Data, msg: LapMsg, raw: Data)
    case report(from: Data, msg: ReportMsg)
    case start(from: Data, msg: StartMsg)
    case hideList(HideList)
    /// A rider's stars for a map (2.5), with the signed packet that proves them: kept (`RatingBook`) and re-shared.
    /// `time` is when they signed it, seconds since 1970.
    case rating(from: Data, msg: RatingMsg, raw: Data, time: Double)
    case joined(Data)
    case left(Data)
    /// A ledger record (2.6, docs/ledger.md): on a device, one it asked for (`PeerNode.fetch`: a tally, which
    /// `TallyTrust.open` checks); on an archive server, every record it keeps. `time` is when it was signed, seconds
    /// since 1970; `raw` the signed record.
    case archived(writer: Data, item: GossipItem, raw: Data, time: Double)
    /// An archive server took records of this device's (by id): they're safe beyond the device now.
    case delivered(ids: [Data], by: Data)
}

/// One Bikar rider on the network: a `MeshNode` (BikarNet, in Packages/BikarNetwork) speaking Bikar's messages.
///
/// The mesh node does the networking and knows nothing about cycling. This puts the game on top: the map is the
/// node's channel and the rider's progress round it is their position; a rider's card is the node's profile; their
/// state is its presence; and crossings, results, laps, thumbs, reports and hide lists are its signed messages.
public final class PeerNode: @unchecked Sendable {
    public struct Config: Sendable {
        public var network = BikarNetwork.main
        public var port: UInt16 = 0
        public var useDHT = true
        public var useLAN = true
        public var maxConnections = 40
        public var seeds: [Endpoint] = []
        public var seedHosts = BikarNetwork.seedHosts
        /// DHT routers to ask as well as the public ones (from the signed list in bikar.app's status file).
        public var routerHosts: [String] = []
        /// What the node remembered from last time: DHT nodes and relay-capable peers to start from.
        public var cache = NetCache()
        /// Whether to relay for riders who can't link directly (nil: decided by the kind of network this device is on).
        public var relays: Bool?
        /// Bytes per second this peer will relay for others, in all, and for each rider it carries (the first
        /// divided by the second is how many it carries at once).
        public var relayBudget = 32_000
        public var relayAllowance = 8_000
        /// Lap length of a map (by index), so "near on the road" works across laps.
        public var lapLength: @Sendable (UInt8) -> Float? = { _ in nil }
        public var autoTick = true
        /// Proof of work required of peers' identities.
        public var powBits = Identity.powBits
        /// The ledger (docs/ledger.md): its rules (`LedgerRules.policy()`), or nil for a node that keeps none (a bot's).
        /// With it, a device keeps its own records in an outbox until archive servers take them.
        public var archive: ArchivePolicy?
        /// An archive server (Bikar Server's relay node, `bikar node`): keeps everyone's records, copies other servers'.
        public var archives = false
        /// Where the ledger or outbox is kept (a folder for each network is made inside); nil keeps it in memory.
        public var archiveDirectory: URL?

        public init(
            network: String = BikarNetwork.main, port: UInt16 = 0, useDHT: Bool = true, useLAN: Bool = true,
            maxConnections: Int = 40, seeds: [Endpoint] = [], seedHosts: [String] = BikarNetwork.seedHosts,
            routerHosts: [String] = [], cache: NetCache = NetCache(), relays: Bool? = nil, relayBudget: Int = 32_000,
            relayAllowance: Int = 8_000, lapLength: @escaping @Sendable (UInt8) -> Float? = { _ in nil },
            autoTick: Bool = true, powBits: Int = Identity.powBits, archive: ArchivePolicy? = nil, archives: Bool = false,
            archiveDirectory: URL? = nil) {
            self.network = network
            self.port = port
            self.useDHT = useDHT
            self.useLAN = useLAN
            self.maxConnections = maxConnections
            self.seeds = seeds
            self.seedHosts = seedHosts
            self.routerHosts = routerHosts
            self.cache = cache
            self.relays = relays
            self.relayBudget = relayBudget
            self.relayAllowance = relayAllowance
            self.lapLength = lapLength
            self.autoTick = autoTick
            self.powBits = powBits
            self.archive = archive
            self.archives = archives
            self.archiveDirectory = archiveDirectory
        }

        public var mesh: MeshConfig {
            var m = MeshConfig(network: network)
            m.port = port
            m.useDHT = useDHT
            m.useLAN = useLAN
            m.maxLinks = maxConnections
            m.seeds = seeds
            m.seedHosts = seedHosts
            m.routerHosts = routerHosts
            m.cache = cache
            m.relays = relays
            m.relayBudget = relayBudget
            m.relayAllowance = relayAllowance
            m.loopLength = lapLength
            m.autoTick = autoTick
            m.powBits = powBits
            m.topicRule = GameTopic.rule
            m.archive = archive
            m.archives = archives && archive != nil
            m.archiveDirectory = archiveDirectory
            return m
        }
    }

    public let identity: Identity
    public let config: Config
    public let mesh: MeshNode
    public var queue: DispatchQueue { mesh.queue }
    public var onEvent: (@Sendable (NetEvent) -> Void)?
    /// What's worth keeping for the next launch (see `Config.cache`).
    public var onCache: (@Sendable (NetCache) -> Void)? {
        get { mesh.onCache }
        set { mesh.onCache = newValue }
    }

    /// Cards already read, by the bytes they arrived as: a card is read once, however often its rider is looked at.
    private let cards = Mutex<[Data: PeerCard]>([:])
    /// When the newest RESULT heard from each rider for each race was signed (ms): a rider may send another once the race
    /// is decided, and gossip can bring the first one after it.
    private let newestResults = Mutex<[ResultSlot: UInt64]>([:])
    private struct ResultSlot: Hashable {
        var from: Data
        var race: UInt64
    }
    /// The node's clock (seconds since 1970), for telling a fresh message from one played back.
    private let wall: @Sendable () -> Double
    /// The map the rider is on (`setLocal`): the channel of the items this node signs itself.
    private let channel = Mutex<UInt8>(0)

    public init(identity: Identity, card: PeerCard, config: Config, transport: PacketTransport? = nil, queue: DispatchQueue? = nil,
         clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
         wall: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }) throws {
        self.identity = identity
        self.config = config
        self.wall = wall
        mesh = try MeshNode(identity: identity, card: Self.nodeCard(card), config: config.mesh, transport: transport, queue: queue,
                            clock: clock, wall: wall)
        mesh.onEvent = { [weak self] e in self?.handle(e) }
        mesh.onArchive = { [weak self] e in self?.handle(e) }
    }

    public var port: UInt16 { mesh.port }

    public func start() { mesh.start() }
    public func stop() { mesh.stop() }
    public func tick() { mesh.tick() }
    public func connect(to eps: [Endpoint]) { mesh.connect(to: eps) }
    /// Changes how much this node relays for others, while it runs.
    public func setRelayBudget(_ bytesPerSecond: Int) { mesh.setRelayBudget(bytesPerSecond) }

    /// A new card (a rename, new kit) goes to every linked peer straight away.
    public func updateCard(_ c: PeerCard) { mesh.updateCard(Self.nodeCard(c)) }

    /// The local rider's latest state (nil when not riding). Sent to peers at rates set by distance on the road.
    public func setLocal(_ s: RiderState?) {
        channel.withLock { $0 = s?.map ?? 0 }
        mesh.setLocal(channel: s?.map ?? 0, position: s?.progress ?? 0, presence: s.flatMap { $0.map > 0 ? $0.encoded() : nil })
    }

    public func sendThumbs(to key: Data, race: UInt64) { send(.thumbs, ThumbsMsg(to: key.hex, race: race), to: key) }
    public func publish(_ c: CrossingMsg) { send(.crossing, c) }
    public func report(_ r: ReportMsg) { send(.report, r) }
    public func publish(_ s: StartMsg) { send(.start, s) }
    public func publish(_ h: HideList) { send(.hideList, h) }

    /// A race result: gossiped to the race, and with a ledger, kept in the outbox too. One signature does both: the
    /// record is signed, then published as gossip (`MeshNode.publish(signed:)`), which keeps it in the node's 20-minute
    /// store like any durable item it sends, so it fills others' gaps and is never asked for again. A result the ledger
    /// doesn't keep (a bot's, a free ride's) is only gossiped.
    public func publish(_ r: ResultMsg) {
        guard keepsLedger, let raw = mesh.record(item(.result, r)) else { return send(.result, r) }
        mesh.publish(signed: raw)
    }

    /// A lap. A new best on the course (`best`) says so (`LapMsg.best`), and with a ledger it's recorded and the very
    /// record is what's gossiped, so the lap record and the message are one; the signed bytes come back. Any other lap
    /// is only gossiped: only best laps are ledger records.
    @discardableResult
    public func publish(_ l: LapMsg, best: Bool = false) -> Data? {
        var l = l
        if best { l.best = true }
        guard best, keepsLedger, let raw = mesh.record(item(.lap, l)) else {
            send(.lap, l)
            return nil
        }
        mesh.forward(raw, hops: Self.newHops)
        return raw
    }

    /// The rider's stars for a map, signed now and sent to everyone as a new item; with a ledger, kept in the outbox
    /// too (the same bytes). Returns the signed rating, for the rider's own `RatingBook`.
    @discardableResult
    public func publish(_ rating: RatingMsg) -> Data {
        let item = GossipItem(topic: GameTopic.rating.rawValue, scope: GameTopic.rating.scope, channel: 0, body: JSONWire.encode(rating))
        let raw = (keepsLedger ? mesh.record(item) : nil) ?? MeshNode.sign(item, identity: identity, time: UInt64(max(wall(), 0) * 1000))
        mesh.forward(raw, hops: Self.newHops)
        return raw
    }

    /// The hops a new item travels (as `MeshNode` floods its own).
    static let newHops: UInt8 = 3

    private func item<T: Encodable>(_ topic: GameTopic, _ message: T) -> GossipItem {
        GossipItem(topic: topic.rawValue, scope: topic.scope, channel: channel.withLock { $0 }, body: JSONWire.encode(message))
    }

    private func send<T: Encodable>(_ topic: GameTopic, _ message: T, to key: Data? = nil) {
        mesh.publish(topic: topic.rawValue, body: JSONWire.encode(message), scope: topic.scope, to: key)
    }

    // MARK: The ledger

    /// Whether this node keeps a ledger (`Config.archive`): an outbox on a device, everyone's records on a server.
    public var keepsLedger: Bool { config.archive != nil }

    /// Signs an item as this node and keeps it as a record (`MeshNode.record`): in a device's outbox until archive
    /// servers take it, or in a server's ledger. The signed record, or nil without a ledger or if the rules refuse it.
    @discardableResult
    public func record(_ item: GossipItem) -> Data? { mesh.record(item) }

    /// The rider's completions of a course (`CourseLog.apply`'s message): a record only, never gossiped. It carries
    /// the key's proof of work (`RiddenMsg.pow`, the nonce the node's card shows), filled in here if it hasn't one.
    @discardableResult
    public func record(_ ridden: RiddenMsg) -> Data? {
        var m = ridden
        if m.pow == nil { m.pow = identity.nonce }
        return mesh.record(item(.ridden, m))
    }

    /// A tally server's totals or the day's chain (`LedgerTally`): a record only.
    @discardableResult
    public func record(_ tally: TallyMsg) -> Data? {
        mesh.record(GossipItem(topic: GameTopic.tally.rawValue, scope: [], channel: 0, body: tally.encoded()))
    }

    /// Asks for the records in these slots (`TallyTrust.slots`): each arrives as `NetEvent.archived`, from this node's
    /// own ledger at once if it holds it, otherwise from a linked archive server.
    public func fetch(slots: [Data]) { mesh.fetch(slots: slots) }

    /// What the ledger is doing, as of the last tick.
    public var archiveStatus: ArchiveStatus { mesh.archiveStatus }

    /// Re-sends a signed message someone else made (a lap record) to peers, unchanged. `hops` above 0 passes it further,
    /// as a new message goes: for the rider's own rating, signed when they gave it and sent when the node first runs.
    public func reshare(_ raw: Data, to key: Data? = nil, hops: UInt8 = 0) { mesh.forward(raw, to: key, hops: hops) }

    /// A lap record as it goes on the network, signed: what `NetEvent.lap` gives as `raw`, for a rider's own lap.
    public static func signed(_ lap: LapMsg, map: UInt8, identity: Identity, at time: Date = Date()) -> Data {
        let item = GossipItem(topic: GameTopic.lap.rawValue, scope: GameTopic.lap.scope, channel: map, body: JSONWire.encode(lap))
        return MeshNode.sign(item, identity: identity, time: UInt64(time.timeIntervalSince1970 * 1000))
    }

    /// A rating as it goes on the network, signed by the rider when they give it (online or not): kept, and handed to
    /// peers with `reshare` whenever the node runs. Its channel is 0: it belongs to no map's riders.
    public static func signed(_ rating: RatingMsg, identity: Identity, at time: Date = Date()) -> Data {
        let item = GossipItem(topic: GameTopic.rating.rawValue, scope: GameTopic.rating.scope, channel: 0, body: JSONWire.encode(rating))
        return MeshNode.sign(item, identity: identity, time: UInt64(time.timeIntervalSince1970 * 1000))
    }

    // MARK: Cards

    public static func role(_ r: PeerCard.Role) -> NodeRole {
        switch r {
        case .rider: .peer
        case .observer: .observer
        case .node: .relay
        }
    }

    public static func nodeCard(_ c: PeerCard) -> NodeCard {
        NodeCard(role: role(c.role), network: c.network, app: c.app, pow: c.pow, profile: JSONWire.encode(c))
    }

    /// The rider's card from a node's. What the network itself checked (the role, the network, the proof of work)
    /// is taken from the node's card, whatever the profile inside claims.
    private func card(_ n: NodeCard) -> PeerCard? {
        if let known = cards.withLock({ $0[n.profile] }) { return known }
        guard var c = JSONWire.decode(PeerCard.self, n.profile), c.isPlausible else { return nil }
        c.role = switch n.role {
        case .peer: .rider
        case .observer: .observer
        case .relay: .node
        }
        c.network = n.network
        c.pow = n.pow
        cards.withLock {
            if $0.count > 4000 { $0.removeAll() }
            $0[n.profile] = c
        }
        return c
    }

    // MARK: What the app sees

    public func snapshot() -> NetSnapshot {
        let m = mesh.snapshot()
        var s = NetSnapshot()
        s.publicEndpoint = m.publicEndpoint
        s.localPort = m.localPort
        s.dht = m.dht
        // The two DHTs (IPv4 and IPv6) as one, for the status line.
        s.dht.nodes += m.dht6.nodes
        s.dht.lookupsDone += m.dht6.lookupsDone
        s.dht.peersFound += m.dht6.peersFound
        s.dht.announces += m.dht6.announces
        s.dht.bootstrapped = m.dht.bootstrapped || m.dht6.bootstrapped
        s.dhtEnabled = m.dhtEnabled
        s.probes = m.probes
        s.connected = m.linked
        s.bytesInPerSec = m.bytesInPerSec
        s.bytesOutPerSec = m.bytesOutPerSec
        s.packetsInPerSec = m.packetsInPerSec
        s.packetsOutPerSec = m.packetsOutPerSec
        s.relayedBytes = m.relayedBytes
        s.clockOffset = m.clockOffset
        s.running = m.running
        s.network = config.network
        s.health = m.health
        s.relay = m.relay
        s.archive = m.archive
        s.peers = m.peers.compactMap { p in
            guard let card = p.card.flatMap(card) else { return nil }
            let state = p.presence.flatMap(RiderState.init)
            return PeerSnapshot(key: p.key, card: card, state: state, stateAge: state == nil ? .infinity : p.presenceAge,
                                connected: p.linked, linkedFor: p.linkedFor, viaRelay: p.viaRelay, relay: p.relay, onLAN: p.onLAN,
                                endpoint: p.endpoint, rtt: p.rtt,
                                clockOffset: p.clockOffset, lastHeardAge: p.lastHeardAge, source: p.source, archives: p.archives, reaches: p.reaches)
        }
        return s
    }

    private func handle(_ e: MeshEvent) {
        switch e {
        case .joined(let key): onEvent?(.joined(key))
        case .left(let key): onEvent?(.left(key))
        case .item(let from, let item, let time, let raw):
            guard let topic = GameTopic(rawValue: item.topic) else { return }
            // Signed long ago (or far ahead): a recording played back, not news.
            if let fresh = topic.freshFor {
                let age = wall() - Double(time) / 1000
                guard age < fresh, age > -120 else { return }
            }
            func read<T: Decodable & Plausible>(_ type: T.Type) -> T? { JSONWire.decode(type, item.body).flatMap { $0.isPlausible ? $0 : nil } }
            switch topic {
            case .crossing: if let m = read(CrossingMsg.self) { onEvent?(.crossing(from: from, msg: m)) }
            case .thumbs: if let m = read(ThumbsMsg.self) { onEvent?(.thumbs(from: from, msg: m)) }
            case .report: if let m = read(ReportMsg.self) { onEvent?(.report(from: from, msg: m)) }
            case .start: if let m = read(StartMsg.self) { onEvent?(.start(from: from, msg: m)) }
            case .hideList: if let m = read(HideList.self) { onEvent?(.hideList(m)) }
            case .result: if let m = read(ResultMsg.self), isNewest(m, from: from, signed: time) { onEvent?(.result(from: from, msg: m)) }
            case .lap: if let m = read(LapMsg.self) { onEvent?(.lap(from: from, msg: m, raw: raw)) }
            case .rating:
                // Checked as the book checks it (`RatingBook.admits`): a real ride, a key with its proof of work.
                if let m = read(RatingMsg.self), RatingBook.admits(m, writer: from, signed: Double(time) / 1000, raw: raw, now: wall(),
                                                                    workBits: min(config.powBits, RatingBook.defaultWorkBits)) {
                    onEvent?(.rating(from: from, msg: m, raw: raw, time: Double(time) / 1000))
                }
            case .ridden, .tally:
                // Ledger records only (their topic rule lets no body through as gossip): they come as `.archived`.
                return
            }
        }
    }

    /// Whether a RESULT is the newest from its rider for its race (the latest signed counts, whichever arrives last).
    private func isNewest(_ m: ResultMsg, from: Data, signed time: UInt64) -> Bool {
        newestResults.withLock {
            let slot = ResultSlot(from: from, race: m.race)
            if let held = $0[slot], held > time { return false }
            if $0[slot] == nil, $0.count >= 4000 { $0.removeAll() }
            $0[slot] = time
            return true
        }
    }

    private func handle(_ e: ArchiveEvent) {
        switch e {
        case .archived(let raw, let item, let writer, let time): onEvent?(.archived(writer: writer, item: item, raw: raw, time: Double(time) / 1000))
        case .delivered(let ids, let by): onEvent?(.delivered(ids: ids, by: by))
        }
    }
}
