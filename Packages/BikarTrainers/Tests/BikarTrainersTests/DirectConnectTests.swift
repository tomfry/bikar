import Foundation
import Network
import Synchronization
import Testing
import BikarCore
@testable import BikarTrainers

/// Wahoo Direct Connect: the messages (`DirectConnect`), and a whole connection (`DirectConnectManager`) to a fake
/// trainer on this Mac's loopback that answers as a KICKR does over the network: its services, FTMS control, power
/// readings, and a dropped connection that's made again.
@MainActor
struct DirectConnectTests {
    // MARK: The messages

    @Test func requestsHaveTheHeaderThenTheBody() {
        #expect(DirectConnect.request(.discoverServices, sequence: 7) == bytes("01 01 07 00 00 00"))
        #expect(DirectConnect.enableNotifications("2AD2", sequence: 2)
                == bytes("01 05 02 00 00 11 00 00 2a d2 00 00 10 00 80 00 00 80 5f 9b 34 fb 01"))
        #expect(DirectConnect.write(bytes("05 c8 00"), to: "2AD9", sequence: 9)
                == bytes("01 04 09 00 00 13 00 00 2a d9 00 00 10 00 80 00 00 80 5f 9b 34 fb 05 c8 00"))
    }

    @Test func uuidsGoBothWays() {
        #expect(DirectConnect.uuid(DirectConnect.bytes(of: "2AD2")) == "2AD2", "a standard one comes back short")
        let wahoo: BluetoothUUID = "A026E005-0A7D-4AB3-97FA-F1500F9FEB8B"
        #expect(DirectConnect.bytes(of: wahoo) == bytes("a0 26 e0 05 0a 7d 4a b3 97 fa f1 50 0f 9f eb 8b"))
        #expect(DirectConnect.uuid(DirectConnect.bytes(of: wahoo)) == wahoo)
        #expect(DirectConnect.advertisedServices("0x1826,0x1818") == ["1826", "1818"])
        #expect(DirectConnect.advertisedServices("a026ee0b0a7d4ab397faf1500f9feb8b") == ["A026EE0B-0A7D-4AB3-97FA-F1500F9FEB8B"])
    }

    @Test func theFramerWaitsForAWholeMessage() {
        var f = DirectConnect.Framer()
        let note = bytes("01 06 00 00 00 13 00 00 2a d2 00 00 10 00 80 00 00 80 5f 9b 34 fb 44 02 c8")
        #expect(f.append(note.prefix(10)).isEmpty)
        let two = f.append(note.dropFirst(10) + bytes("01 01 03 00 00 00"))
        #expect(two.count == 2)
        #expect(two[0].message == 6 && DirectConnect.value(in: two[0].body)?.characteristic == "2AD2")
        #expect(two[1] == DirectConnect.Frame(message: 1, sequence: 3, response: 0, body: Data()))
    }

    @Test func repliesAreRead() throws {
        let body = DirectConnect.bytes(of: "1826") + DirectConnect.bytes(of: "2AD2") + Data([0x04]) + DirectConnect.bytes(of: "2AD9") + Data([0x06])
        let found = try #require(DirectConnect.characteristics(in: body))
        #expect(found.service == "1826")
        #expect(found.characteristics.map(\.0) == ["2AD2", "2AD9"])
        #expect(found.characteristics[1].1 == [.write, .notify])
        #expect(DirectConnect.services(in: DirectConnect.bytes(of: "1826") + DirectConnect.bytes(of: "1818")) == ["1826", "1818"])
    }

    // MARK: A trainer on the network

    @Test func aTrainerOnTheNetworkIsDrivenOverFTMS() async throws {
        let kickr = try FakeNetworkTrainer()
        let dc = DirectConnectManager()
        var readings: [BikeData] = []
        dc.onBikeData = { readings.append($0) }
        dc.connect(host: "127.0.0.1", port: kickr.port, name: "KICKR TEST")
        #expect(dc.trainerName == "KICKR TEST")

        // Found, subscribed to, its power range read, and the control asked for, granted and started.
        #expect(await eventually { dc.trainerReady && dc.ergReady })
        #expect(dc.powerRange == 0...2000)
        #expect(await eventually { kickr.controlPointWrites.contains("07") })
        #expect(kickr.controlPointWrites.prefix(2) == ["00", "07"])
        #expect(kickr.subscribed.isSuperset(of: ["2AD2", "2AD9", "2ADA", "2A63"]))

        dc.setTargetPower(200)
        #expect(await eventually { kickr.controlPointWrites.last == "05 c8 00" })
        #expect(await eventually { dc.lastSentTarget == 200 })

        // Indoor Bike Data: speed, cadence 90 rpm (180 half-rpm), power 210 W.
        kickr.notify("2AD2", bytes("44 00 00 0a b4 00 d2 00"))
        #expect(await eventually { readings.last?.power == 210 })
        #expect(readings.last?.cadence == 90)

        // The trainer drops the connection: it's made again, and the control asked for again.
        let before = kickr.controlPointWrites.filter { $0 == "00" }.count
        kickr.dropConnections()
        #expect(await eventually(timeout: 10) { kickr.controlPointWrites.filter { $0 == "00" }.count > before && dc.ergReady })
        dc.forgetTrainer()
        #expect(dc.trainerName == nil && !dc.trainerReady)
        kickr.stop()
    }

    /// A trainer that takes the connection but doesn't say what it has (still starting up) is connected to again.
    @Test(arguments: [DirectConnect.Message.discoverServices, .discoverCharacteristics])
    func aTrainerThatDoesntAnswerAtFirstIsTriedAgain(unanswered: DirectConnect.Message) async throws {
        let kickr = try FakeNetworkTrainer()
        kickr.ignore(unanswered, times: 1)
        let dc = DirectConnectManager()
        dc.replyWithin = 0.3
        dc.retryAfter = 0.2
        dc.connect(host: "127.0.0.1", port: kickr.port, name: "KICKR TEST")
        #expect(await eventually { dc.trainerReady && dc.ergReady })
        #expect(kickr.accepted == 2)
        dc.forgetTrainer()
        kickr.stop()
    }

    /// One service that never says is done without after three tries, as the rest may be all the ride needs.
    @Test func aServiceThatNeverAnswersDoesntKeepTheTrainerAway() async throws {
        let kickr = try FakeNetworkTrainer()
        kickr.ignore(.discoverCharacteristics, of: "1818", times: 100)
        let dc = DirectConnectManager()
        dc.replyWithin = 0.2
        dc.retryAfter = 0.1
        dc.connect(host: "127.0.0.1", port: kickr.port, name: "KICKR TEST")
        #expect(await eventually(timeout: 10) { dc.trainerReady && dc.ergReady })
        #expect(kickr.accepted == 4)
        dc.forgetTrainer()
        kickr.stop()
    }

    @Test func aHubWithANetworkTrainerRidesIt() async throws {
        let kickr = try FakeNetworkTrainer()
        let hub = TrainerHub()
        hub.dc.connect(host: "127.0.0.1", port: kickr.port, name: "KICKR TEST")
        #expect(hub.trainer === hub.dc)
        #expect(await eventually { hub.isConnected && hub.ergReady })
        hub.setTarget(250)
        #expect(await eventually { kickr.controlPointWrites.last == "05 fa 00" })
        kickr.notify("2AD2", bytes("44 00 00 0a b4 00 f0 00"))
        #expect(await eventually { hub.power == 240 })
        hub.dc.forgetTrainer()
        #expect(hub.trainer === hub.ble)
        kickr.stop()
    }
}

/// Waits (up to `timeout` seconds) until `condition` holds, letting the network and the main actor run meanwhile.
@MainActor
func eventually(timeout: Double = 5, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

/// A KICKR on the network, as far as Direct Connect goes: FTMS (Indoor Bike Data, the control point, status, power
/// range) and Cycling Power, answering every request and granting the control point's commands with an indication,
/// as the trainer does. Listens on the loopback on a port of its own.
final class FakeNetworkTrainer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "fake-dircon")
    private let listener: NWListener
    private var connections: [NWConnection] = []
    private var framers: [ObjectIdentifier: DirectConnect.Framer] = [:]
    private let state = Mutex(State())
    struct State {
        var writes: [String] = []
        var subscribed: Set<String> = []
        var accepted = 0
        var ignoring: (message: DirectConnect.Message, service: BluetoothUUID?, times: Int)?
    }

    let port: UInt16

    var controlPointWrites: [String] { state.withLock { $0.writes } }
    var subscribed: Set<String> { state.withLock { $0.subscribed } }
    /// Connections taken so far.
    var accepted: Int { state.withLock { $0.accepted } }

    /// Leaves the next requests of this kind (for this service, if one's given) unanswered.
    func ignore(_ message: DirectConnect.Message, of service: BluetoothUUID? = nil, times: Int) {
        state.withLock { $0.ignoring = (message, service, times) }
    }

    private static let services: [(BluetoothUUID, [(BluetoothUUID, UInt8)])] = [
        ("1826", [("2ACC", 0x01), ("2AD2", 0x04), ("2AD8", 0x01), ("2AD9", 0x06), ("2ADA", 0x04)]),
        ("1818", [("2A63", 0x04)]),
    ]

    init() throws {
        let l = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        let box = AcceptBox()
        l.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        // A listener needs its handler before it starts; it hands connections on once this trainer is made.
        l.newConnectionHandler = { c in box.accept?(c) }
        l.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
        listener = l
        port = l.port?.rawValue ?? 0
        box.accept = { [weak self] c in self?.accept(c) }
    }

    private final class AcceptBox: @unchecked Sendable { var accept: ((NWConnection) -> Void)? }

    func stop() {
        queue.sync {
            listener.cancel()
            connections.forEach { $0.cancel() }
            connections.removeAll()
        }
    }

    /// Closes every connection, as a trainer that's been switched off and on does.
    func dropConnections() {
        queue.sync {
            connections.forEach { $0.cancel() }
            connections.removeAll()
        }
    }

    /// The trainer notifies a value.
    func notify(_ c: BluetoothUUID, _ data: Data) {
        queue.async { self.connections.forEach { self.send(.notification, 0, DirectConnect.bytes(of: c) + data, on: $0) } }
    }

    private func accept(_ c: NWConnection) {
        connections.append(c)
        state.withLock { $0.accepted += 1 }
        framers[ObjectIdentifier(c)] = DirectConnect.Framer()
        c.start(queue: queue)
        receive(on: c)
    }

    private func receive(on c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data {
                var f = self.framers[ObjectIdentifier(c)] ?? DirectConnect.Framer()
                let frames = f.append(data)
                self.framers[ObjectIdentifier(c)] = f
                for frame in frames { self.answer(frame, on: c) }
            }
            if !complete && error == nil { self.receive(on: c) }
        }
    }

    private func send(_ m: DirectConnect.Message, _ seq: UInt8, _ body: Data, on c: NWConnection) {
        var d = Data([1, m.rawValue, seq, 0, UInt8(body.count >> 8), UInt8(body.count & 0xFF)])
        d.append(body)
        c.send(content: d, completion: .contentProcessed { _ in })
    }

    private func answer(_ f: DirectConnect.Frame, on c: NWConnection) {
        guard let m = DirectConnect.Message(rawValue: f.message) else { return }
        let ignored = state.withLock { s -> Bool in
            guard let i = s.ignoring, i.times > 0, i.message == m,
                  i.service == nil || i.service == DirectConnect.uuid(f.body.prefix(16)) else { return false }
            s.ignoring?.times -= 1
            return true
        }
        if ignored { return }
        switch m {
        case .discoverServices:
            send(m, f.sequence, Self.services.reduce(Data()) { $0 + DirectConnect.bytes(of: $1.0) }, on: c)
        case .discoverCharacteristics:
            guard let s = DirectConnect.uuid(f.body.prefix(16)), let chars = Self.services.first(where: { $0.0 == s })?.1 else { return }
            send(m, f.sequence, chars.reduce(DirectConnect.bytes(of: s)) { $0 + DirectConnect.bytes(of: $1.0) + Data([$1.1]) }, on: c)
        case .read:
            guard let ch = DirectConnect.uuid(f.body.prefix(16)) else { return }
            let value = ch == "2AD8" ? bytes("00 00 d0 07 01 00") : bytes("00 00 00 00")
            send(m, f.sequence, DirectConnect.bytes(of: ch) + value, on: c)
        case .enableNotifications:
            guard let ch = DirectConnect.uuid(f.body.prefix(16)) else { return }
            state.withLock { _ = $0.subscribed.insert(ch.uuidString) }
            send(m, f.sequence, DirectConnect.bytes(of: ch), on: c)
        case .write:
            guard let (ch, value) = DirectConnect.value(in: f.body) else { return }
            send(m, f.sequence, DirectConnect.bytes(of: ch), on: c)
            if ch == "2AD9", let op = value.first {
                state.withLock { $0.writes.append(hexBytes(value)) }
                send(.notification, 0, DirectConnect.bytes(of: ch) + Data([0x80, op, 0x01]), on: c)
            }
        case .notification:
            break
        }
    }
}
