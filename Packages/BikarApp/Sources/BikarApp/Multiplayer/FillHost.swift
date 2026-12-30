import Foundation
import BikarCore

/// Your device's part in filling races (`FieldFill`). When you're in a calendar race's pen and no Bikar Server has
/// brought the field up to twelve, your device runs bots for the empty places (up to eight), in its turn with the
/// other riders in the pen who host. Only on Wi-Fi with links that don't go through relays: each bot is a rider on
/// the network, and on mobile data its traffic would take relay seats there are only a few of. The bots ride the
/// race like any rider, then go home. They never count towards your own category points (`RaceRankings.pointsPlace`).
@MainActor
final class FillHost {
    private var engine: BotEngine?
    private let view = LockedBox<NetSnapshot?>(nil)
    /// The ride's event as it is now (a practice race can be started early).
    private let current = LockedBox<EventSpec?>(nil)
    private var lastFeed = 0.0

    /// Whether this device can host now: running, on a network it would relay on (not mobile data), and not
    /// behind a router that makes every link a relayed one.
    static func canHost(_ snap: NetSnapshot) -> Bool {
        snap.running && snap.relay.seats > 0 && snap.health.nat != .strict
    }

    /// How many fill bots this device is running.
    var running: Int { engine?.statuses().filter(\.fill).count ?? 0 }

    /// Every tick of a ride: starts the bots' engine for a calendar race (while you're in its pen and hosting is
    /// allowed and possible), and keeps it seeing what your node sees, with you in it.
    func update(event: EventSpec, inPen: Bool, allowed: Bool, net: NetworkService, me: () -> (key: Data, card: PeerCard, state: RiderState)?) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFeed > 0.5 else { return }
        lastFeed = now
        current.withLock { $0 = event }
        let snap = net.liveSnapshot()
        if engine == nil {
            guard allowed, inPen, FieldFill.fills(event), Self.canHost(snap), let id = net.identity, let port = net.localPort else { return }
            start(event, operatorID: id.shortID, network: net.network, port: port, me: id.publicKey)
        }
        var s = snap
        if let me = me() {
            // The engine sees the network through this device's node, which doesn't list its own rider.
            s.peers.append(PeerSnapshot(key: me.key, card: me.card, state: me.state, stateAge: 0, connected: true, viaRelay: false,
                                        relay: nil, onLAN: false, endpoint: nil, rtt: nil, clockOffset: 0, lastHeardAge: 0, source: "self"))
        }
        view.withLock { $0 = s }
    }

    private func start(_ event: EventSpec, operatorID: String, network: String, port: UInt16, me: Data) {
        var settings = FleetSettings()
        settings.count = 0
        settings.network = network
        settings.useDHT = false
        settings.useLAN = false
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FillBots")
        var opts = BotEngine.Options(settings: settings, operatorID: operatorID, directory: dir)
        opts.fill = .device(me: me)
        let current = self.current
        opts.events = { _ in [current.withLock { $0 } ?? event] }
        opts.fillSeeds = [.local(port: port)]
        let view = self.view
        opts.watch = { view.withLock { $0 } }
        let e = BotEngine(opts)
        e.start()
        engine = e
    }

    /// The ride's over: the bots stop.
    func stop() {
        engine?.stop()
        engine = nil
    }
}
