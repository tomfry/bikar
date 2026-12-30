import Foundation
import Network
import Observation

/// Trainers on the local network, by Wahoo Direct Connect (`DirectConnect`): found by Bonjour, connected over TCP, and
/// then driven exactly as over Bluetooth, by a `TrainerControl` of its own that writes through `link`. For a trainer
/// with Wi-Fi or Ethernet, a Mac across the room or an iPad on a shelf stays connected where Bluetooth drops.
///
/// One trainer at a time, remembered (`bikar.dcTrainer`) and connected again whenever it's seen. A connection that
/// drops is tried again every 3 s until it's back or forgotten; one that connects but doesn't say what it has, after a
/// wait that doubles each time, up to a minute.
@MainActor @Observable
public final class DirectConnectManager {
    public struct Device: Identifiable, Hashable {
        /// Its Bonjour name, which is also how it's remembered.
        public var id: String { name }
        public var name: String
        public var services: [BluetoothUUID]
        var endpoint: NWEndpoint
        public var hasFTMS: Bool { services.contains(StandardGATT.ftms) }
    }

    public private(set) var devices: [Device] = []
    public private(set) var isBrowsing = false
    /// The system won't let Bikar look at the local network (Settings › Privacy & Security › Local Network).
    public private(set) var localNetworkDenied = false
    public private(set) var trainerLink: BLEManager.Link = .idle
    public private(set) var trainerName: String?

    @ObservationIgnored var onBikeData: ((BikeData) -> Void)?
    @ObservationIgnored var onHeartRate: ((Double) -> Void)?
    @ObservationIgnored var onBikeTargetChanged: ((Int) -> Void)?
    @ObservationIgnored var onNote: ((String) -> Void)?

    @ObservationIgnored let link: SocketLink
    @ObservationIgnored public let trainerControl: TrainerControl
    @ObservationIgnored private let browser = BonjourBrowser(type: DirectConnect.serviceType)
    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var framer = DirectConnect.Framer()
    @ObservationIgnored private var sequence: UInt8 = 0
    @ObservationIgnored private var pending: [(sequence: UInt8, bytes: Data, wait: Double, done: (DirectConnect.Frame?) -> Void)] = []
    @ObservationIgnored private var inFlight: (sequence: UInt8, done: (DirectConnect.Frame?) -> Void)?
    @ObservationIgnored private var replyTimer: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// Seconds to wait for an answer, and before trying a dropped connection again (tests wait less).
    @ObservationIgnored var replyWithin = 5.0
    @ObservationIgnored var retryAfter = 3.0
    /// Connections in a row that didn't say what the trainer has: its services, or one service's characteristics.
    @ObservationIgnored private var setUpFailures = 0
    /// After this many, a service that won't say is done without, as the rest may be all the ride needs.
    private static let mostSetUpFailures = 3
    /// The trainer wanted: connected to, and connected again if it drops.
    @ObservationIgnored private var wanted: (name: String, endpoint: NWEndpoint)?
    /// Each connection gets a number, so a late callback from an old one is ignored.
    @ObservationIgnored private var generation = 0

    static let savedKey = "bikar.dcTrainer"
    public var hasSavedTrainer: Bool { UserDefaults.standard.string(forKey: Self.savedKey) != nil }

    public init() {
        let link = SocketLink()
        self.link = link
        trainerControl = TrainerControl(link: link)
        link.send = { [weak self] data, characteristic, withResponse in
            self?.write(data, to: characteristic, withResponse: withResponse)
        }
        trainerControl.onBikeData = { [weak self] d in self?.onBikeData?(d) }
        trainerControl.onBikeTargetChanged = { [weak self] w in self?.onBikeTargetChanged?(w) }
        trainerControl.onNote = { [weak self] s in self?.onNote?(s) }
        link.onReport = { [weak self] e in
            if case .bikeData(let d) = e { self?.onBikeData?(d) }
        }
        browser.onState = { [weak self] state in self?.browserState(state) }
        browser.onResults = { [weak self] results in self?.found(results) }
    }

    // MARK: Finding trainers

    /// Starts looking (and connects the remembered trainer when it's seen).
    public func startBrowsing() {
        guard !isBrowsing else { return }
        isBrowsing = true
        browser.start()
    }

    public func stopBrowsing() {
        browser.stop()
        isBrowsing = false
    }

    private func browserState(_ state: NWBrowser.State) {
        switch state {
        case .waiting(let error), .failed(let error):
            if case .dns(let code) = error, code == -65570 || code == -65555 { localNetworkDenied = true }
        case .ready:
            localNetworkDenied = false
        default:
            break
        }
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        var list: [Device] = []
        for r in results {
            guard case .service(let name, _, _, _) = r.endpoint else { continue }
            var services: [BluetoothUUID] = []
            if case .bonjour(let txt) = r.metadata { services = DirectConnect.advertisedServices(txt["ble-service-uuids"]) }
            list.append(Device(name: name, services: services, endpoint: r.endpoint))
        }
        devices = list.sorted { $0.name < $1.name }
        // The remembered trainer, seen again.
        if trainerLink == .idle, wanted == nil, let saved = UserDefaults.standard.string(forKey: Self.savedKey),
           let d = devices.first(where: { $0.name == saved }) {
            connect(d)
        } else if let w = wanted, trainerLink == .connecting, let d = devices.first(where: { $0.name == w.name }) {
            wanted = (w.name, d.endpoint)
        }
    }

    // MARK: Connecting

    public func connect(_ device: Device) {
        UserDefaults.standard.set(device.name, forKey: Self.savedKey)
        connect(name: device.name, to: device.endpoint)
    }

    /// Connects straight to an address (tests, and a trainer typed in by hand).
    public func connect(host: String, port: UInt16 = 36866, name: String? = nil) {
        connect(name: name ?? host, to: .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 36866))
    }

    private func connect(name: String, to endpoint: NWEndpoint) {
        close(forgetting: true)
        setUpFailures = 0
        wanted = (name, endpoint)
        trainerName = name
        open()
    }

    private func open() {
        guard let w = wanted else { return }
        generation += 1
        let gen = generation
        trainerLink = .connecting
        let params = NWParameters.tcp
        (params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options)?.noDelay = true
        let c = NWConnection(to: w.endpoint, using: params)
        c.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, gen == self.generation else { return }
                self.connectionState(state)
            }
        }
        connection = c
        onNote?("Connecting to \(w.name) over the network…")
        c.start(queue: .main)
    }

    private func connectionState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            trainerLink = .connected
            onNote?("Connected to \(trainerName ?? "the trainer") over the network")
            receive()
            discover()
        case .failed(let error), .waiting(let error):
            onNote?("Network connection: \(error.localizedDescription)")
            dropped()
        case .cancelled:
            break
        default:
            break
        }
    }

    /// Forgets the trainer: disconnects and doesn't connect again.
    public func forgetTrainer() {
        close(forgetting: true)
        trainerName = nil
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
    }

    /// Closes the connection and opens it again (a trainer that's gone quiet).
    public func restart() {
        guard wanted != nil, trainerLink != .idle else { return }
        onNote?("Reconnecting over the network")
        dropped()
    }

    /// The trainer didn't answer, or refused, while saying what it has (still starting up, or busy with another app): as
    /// good as a drop, and tried again less and less often.
    private func setUpFailed() {
        let wait = min(retryAfter * pow(2, Double(setUpFailures)), 60)
        setUpFailures += 1
        dropped(retryIn: wait)
    }

    /// The connection went: the control forgets the trainer, and it's tried again in 3 s.
    private func dropped(retryIn wait: Double? = nil) {
        let wait = wait ?? retryAfter
        close(forgetting: false)
        guard wanted != nil else { return }
        trainerLink = .connecting
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.wanted != nil, self.connection == nil else { return }
            self.open()
        }
    }

    private func close(forgetting: Bool) {
        generation += 1
        connection?.cancel()
        connection = nil
        framer = DirectConnect.Framer()
        replyTimer?.cancel()
        // What was still waiting is dropped unanswered: the trainer it was for has gone.
        pending.removeAll()
        inFlight = nil
        trainerControl.reset(forgetting: forgetting)
        if forgetting {
            retry?.cancel()
            wanted = nil
        }
        trainerLink = .idle
    }

    // MARK: Requests, one at a time

    private func nextSequence() -> UInt8 {
        sequence &+= 1
        return sequence
    }

    private func request(_ make: (UInt8) -> Data, within: Double? = nil, done: @escaping (DirectConnect.Frame?) -> Void = { _ in }) {
        let seq = nextSequence()
        pending.append((seq, make(seq), within ?? replyWithin, done))
        pump()
    }

    /// Runs `done` once everything asked for before it has been answered.
    private func barrier(_ done: @escaping () -> Void) {
        pending.append((0, Data(), 0, { _ in done() }))
        pump()
    }

    private func pump() {
        guard inFlight == nil, let c = connection, !pending.isEmpty else { return }
        let next = pending.removeFirst()
        if next.bytes.isEmpty {
            next.done(nil)
            pump()
            return
        }
        inFlight = (next.sequence, next.done)
        c.send(content: next.bytes, completion: .contentProcessed { _ in })
        replyTimer?.cancel()
        let gen = generation
        replyTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next.wait))
            guard !Task.isCancelled, let self, gen == self.generation, self.inFlight?.sequence == next.sequence else { return }
            self.onNote?("No reply over the network")
            self.answered(nil)
        }
    }

    private func answered(_ frame: DirectConnect.Frame?) {
        let done = inFlight?.done
        inFlight = nil
        replyTimer?.cancel()
        done?(frame)
        pump()
    }

    private func receive() {
        let gen = generation
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated {
                guard let self, gen == self.generation else { return }
                if let data, !data.isEmpty {
                    for frame in self.framer.append(data) { self.handle(frame) }
                }
                if complete || error != nil {
                    self.onNote?("The trainer closed the network connection")
                    self.dropped()
                } else {
                    self.receive()
                }
            }
        }
    }

    private func handle(_ frame: DirectConnect.Frame) {
        if frame.message == DirectConnect.Message.notification.rawValue {
            guard let (c, data) = DirectConnect.value(in: frame.body) else { return }
            heard(data, from: c)
        } else if inFlight?.sequence == frame.sequence {
            answered(frame)
        }
    }

    private func heard(_ data: Data, from characteristic: BluetoothUUID) {
        if characteristic == StandardGATT.hrMeasurement {
            if let bpm = FTMS.parseHeartRate(data), bpm > 0 { onHeartRate?(Double(bpm)) }
            return
        }
        trainerControl.received(data, from: characteristic)
    }

    // MARK: Finding what the trainer has

    /// Services Bikar reads on a trainer over the network: the standard ones, the drivers' and the makers'.
    private var wantedServices: Set<BluetoothUUID> {
        Set([StandardGATT.ftms, StandardGATT.cyclingPower, StandardGATT.heartRate] + TrainerDrivers.all.map { $0.service } + MakerControls.services)
    }

    private func discover() {
        request({ DirectConnect.request(.discoverServices, sequence: $0) }) { [weak self] frame in
            guard let self, let frame, frame.response == 0 else {
                self?.onNote?("The trainer didn't list its services")
                self?.setUpFailed()
                return
            }
            let services = DirectConnect.services(in: frame.body)
            trainerControl.servicesFound(services)
            let wanted = wantedServices
            let mine = services.filter { wanted.contains($0) }
            // FTMS last, so its control is asked for once everything else is found (as over Bluetooth).
            let ordered = mine.filter { $0 != StandardGATT.ftms } + mine.filter { $0 == StandardGATT.ftms }
            for s in ordered { discoverCharacteristics(of: s) }
            // Once every service's characteristics are in, the trainer's ready, as over Bluetooth.
            barrier { [weak self] in
                guard let self, self.trainerLink == .connected else { return }
                self.trainerLink = .ready
                if self.setUpFailures < Self.mostSetUpFailures { self.setUpFailures = 0 }
            }
        }
    }

    private func discoverCharacteristics(of service: BluetoothUUID) {
        request({ DirectConnect.discoverCharacteristics(of: service, sequence: $0) }) { [weak self] frame in
            guard let self else { return }
            guard let frame, frame.response == 0, let found = DirectConnect.characteristics(in: frame.body) else {
                onNote?("The trainer didn't say what its service \(service) has")
                if setUpFailures < Self.mostSetUpFailures { setUpFailed() }
                return
            }
            for (c, props) in found.characteristics {
                switch c {
                case StandardGATT.indoorBikeData, StandardGATT.powerMeasurement, StandardGATT.hrMeasurement,
                     StandardGATT.machineStatus, StandardGATT.controlPoint:
                    subscribe(c)
                case StandardGATT.powerRange, StandardGATT.machineFeature:
                    if props.contains(.read) { read(c) }
                default:
                    if trainerControl.driverNotifies(c), props.contains(.notify) { subscribe(c) }
                }
                trainerControl.found(c)
            }
            trainerControl.serviceFound(found.service)
        }
    }

    private func subscribe(_ c: BluetoothUUID) {
        request({ DirectConnect.enableNotifications(c, sequence: $0) }) { [weak self] frame in
            guard let self, let frame, frame.response == 0 else {
                self?.onNote?("Couldn't subscribe to \(c)")
                return
            }
            trainerControl.notifying(c)
        }
    }

    private func read(_ c: BluetoothUUID) {
        request({ DirectConnect.read(c, sequence: $0) }) { [weak self] frame in
            guard let self, let frame, frame.response == 0, let (id, data) = DirectConnect.value(in: frame.body) else { return }
            trainerControl.received(data, from: id)
        }
    }

    /// How long the socket waits for a control write to be acknowledged: less than `TrainerControl` waits for the trainer's
    /// answer (2.5 s), so a lost one doesn't hold up the next.
    private static let controlReplyWithin = 2.0

    /// The control's writes. One the trainer refuses on the control point is handed back as over Bluetooth; one that isn't
    /// acknowledged is left to the control's own wait, or its failure would come after the next command had gone and be
    /// taken for that one's.
    private func write(_ data: Data, to c: BluetoothUUID, withResponse: Bool) {
        guard connection != nil else { return }
        let toControl = c == StandardGATT.controlPoint
        request({ DirectConnect.write(data, to: c, sequence: $0) }, within: toControl ? min(Self.controlReplyWithin, replyWithin) : nil) { [weak self] frame in
            guard let self, toControl, let frame, frame.response != 0 else { return }
            trainerControl.controlPointWriteFailed("Refused (code \(frame.response))")
        }
    }
}

/// The trainer on the network as a `TrainerLink`: its control's writes go to `DirectConnectManager`.
@MainActor
final class SocketLink: TrainerLink {
    var send: ((Data, BluetoothUUID, Bool) -> Void)?
    var onReport: ((TrainerEvent) -> Void)?

    func write(_ data: Data, to characteristic: BluetoothUUID, withResponse: Bool) {
        send?(data, characteristic, withResponse)
    }

    func report(_ event: TrainerEvent) { onReport?(event) }

    func log(_ line: @autoclosure () -> String) { BLEManager.bleLog("[dc] " + line()) }
}
