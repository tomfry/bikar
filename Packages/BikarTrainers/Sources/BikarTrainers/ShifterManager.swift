@preconcurrency import CoreBluetooth
import Foundation
import Network
import Observation

/// Handlebar shifters for Bikar's gears (`Shifters.swift`): Zwift's controllers and OpenBikeControl ones over Bluetooth,
/// and OpenBikeControl ones on the network. Up to two at once (a Zwift Play is a pair), remembered and connected again
/// at launch and whenever one drops. Each press is a shift (`onShift`), which the ride takes as the trainer's own
/// shifter's.
@MainActor @Observable
public final class ShifterManager: NSObject {
    public struct Device: Identifiable, Hashable {
        public let id: String
        public var name: String
        public var kind: ShifterKind
        public var onNetwork: Bool
    }

    public enum Link: Equatable { case connecting, ready, quiet }

    public private(set) var devices: [Device] = []
    /// The shifters chosen, and how each is: connecting, ready, or connected but silent (a locked Zwift controller).
    public private(set) var connected: [String: Link] = [:]
    public private(set) var names: [String: String] = [:]
    public private(set) var kinds: [String: ShifterKind] = [:]
    public private(set) var isScanning = false

    @ObservationIgnored var onShift: ((Int) -> Void)?
    @ObservationIgnored var onNote: ((String) -> Void)?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var readers: [String: ShiftReader] = [:]
    @ObservationIgnored private var wantsScan = false
    @ObservationIgnored private var heardFrom: Set<String> = []
    /// Connects that have failed in a row, by shifter: each is tried again after a longer wait.
    @ObservationIgnored private var failures: [String: Int] = [:]
    @ObservationIgnored private let browser = BonjourBrowser(type: OpenBikeControl.serviceType)
    @ObservationIgnored private var endpoints: [String: NWEndpoint] = [:]
    @ObservationIgnored private var sockets: [String: NWConnection] = [:]

    static let savedKey = "bikar.shifters"
    static let most = 2

    private var saved: [String] {
        get { UserDefaults.standard.stringArray(forKey: Self.savedKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Self.savedKey) }
    }

    public var hasSaved: Bool { !saved.isEmpty }

    /// Starts Bluetooth (its permission prompt comes then) and looks for remembered shifters.
    public func activate() {
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }
        if saved.contains(where: { $0.hasPrefix("net:") }) { startBrowsing() }
    }

    public func startScan() {
        activate()
        wantsScan = true
        startBrowsing()
        guard let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        isScanning = true
    }

    public func stopScan() {
        wantsScan = false
        central?.stopScan()
        isScanning = false
        // The network is looked at on only for a shifter chosen from it.
        if !saved.contains(where: { $0.hasPrefix("net:") }) { browser.stop() }
    }

    public func connect(_ d: Device) {
        guard connected[d.id] == nil else { return }
        // Two at most: the oldest goes.
        if connected.count >= Self.most, let oldest = saved.first(where: { connected[$0] != nil }) { forget(oldest) }
        saved = saved.filter { $0 != d.id } + [d.id]
        names[d.id] = d.name
        kinds[d.id] = d.kind
        open(d.id)
    }

    public func forget(_ id: String) {
        saved = saved.filter { $0 != id }
        connected[id] = nil
        readers[id] = nil
        heardFrom.remove(id)
        failures[id] = nil
        if let uuid = UUID(uuidString: id), let p = peripherals[uuid] { central?.cancelPeripheralConnection(p) }
        sockets.removeValue(forKey: id)?.cancel()
    }

    private func open(_ id: String) {
        connected[id] = .connecting
        readers[id] = ShiftReader()
        if id.hasPrefix("net:") {
            if let e = endpoints[id] { openSocket(id, to: e) }
            return
        }
        guard let central, let uuid = UUID(uuidString: id) else { return }
        let p = peripherals[uuid] ?? central.retrievePeripherals(withIdentifiers: [uuid]).first
        guard let p else { return }
        peripherals[uuid] = p
        central.connect(p)
        // A Zwift controller that's connected but says nothing in 15 s is locked to Zwift's app.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, self.connected[id] == .ready, !self.heardFrom.contains(id) else { return }
            self.connected[id] = .quiet
            self.onNote?("\(self.names[id] ?? "The shifter") is connected but sends nothing: it may be locked to Zwift's app")
        }
    }

    /// The Bluetooth shifters chosen that aren't connected, whatever they were doing when Bluetooth went off.
    var toReconnect: [String] { saved.filter { !$0.hasPrefix("net:") && connected[$0] != .ready } }

    private func reconnectSaved() {
        for id in toReconnect { open(id) }
    }

    /// Bluetooth went off or reset: every link over it is gone, and the peripherals may be no good after it.
    func bluetoothWentOff() {
        isScanning = false
        peripherals.removeAll()
        failures.removeAll()
        for id in connected.keys where !id.hasPrefix("net:") {
            connected[id] = .connecting
            heardFrom.remove(id)
        }
    }

    // MARK: On the network (OpenBikeControl)

    private func startBrowsing() {
        browser.onResults = { [weak self] results in self?.foundOnNetwork(results) }
        browser.start()
    }

    private func foundOnNetwork(_ results: Set<NWBrowser.Result>) {
        for r in results {
            guard case .service(let name, _, _, _) = r.endpoint else { continue }
            let id = "net:" + name
            endpoints[id] = r.endpoint
            var shown = name
            if case .bonjour(let txt) = r.metadata, let n = txt["name"], !n.isEmpty { shown = n }
            if !devices.contains(where: { $0.id == id }) {
                devices.append(Device(id: id, name: shown, kind: .openBikeControl, onNetwork: true))
            }
            if saved.contains(id), connected[id] == nil {
                names[id] = shown
                kinds[id] = .openBikeControl
                open(id)
            }
        }
    }

    private func openSocket(_ id: String, to endpoint: NWEndpoint) {
        let c = NWConnection(to: endpoint, using: .tcp)
        sockets[id] = c
        // A button held as the last connection went isn't held now.
        readers[id] = ShiftReader()
        c.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.sockets[id] === c else { return }
                switch state {
                case .ready:
                    self.connected[id] = .ready
                    self.onNote?("Shifter \(self.names[id] ?? "") connected over the network")
                    self.receive(id, on: c)
                case .waiting:
                    // Refused, say: closed, and tried again as one that's failed.
                    c.cancel()
                case .failed, .cancelled:
                    self.sockets[id] = nil
                    if self.saved.contains(id) { self.retry(id) } else { self.connected[id] = nil }
                default: break
                }
            }
        }
        c.start(queue: .main)
    }

    private func retry(_ id: String) {
        connected[id] = .connecting
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.saved.contains(id), self.sockets[id] == nil, let e = self.endpoints[id] else { return }
            self.openSocket(id, to: e)
        }
    }

    private func receive(_ id: String, on c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated {
                guard let self, self.sockets[id] === c else { return }
                if let data { self.heardOnNetwork(id, data) }
                if complete || error != nil {
                    c.cancel()
                } else {
                    self.receive(id, on: c)
                }
            }
        }
    }

    /// What came on the network: button messages (`01 …`) and statuses (`02 battery connected`), which have no
    /// length; a button message runs to the end of what came, or to a status at a pair's boundary.
    private func heardOnNetwork(_ id: String, _ data: Data) {
        let b = [UInt8](data)
        var i = 0
        while i < b.count {
            if b[i] == 0x02, i + 3 <= b.count {
                i += 3
            } else if b[i] == 0x01 {
                var end = i + 1
                while end + 1 < b.count, !(b[end] == 0x02 && end + 3 == b.count) { end += 2 }
                shifted(id, readers[id]?.openBikeControl(Data(b[i ..< min(end, b.count)])) ?? 0)
                i = max(end, i + 1)
            } else {
                break
            }
        }
    }

    private func shifted(_ id: String, _ n: Int) {
        heardFrom.insert(id)
        if connected[id] == .quiet { connected[id] = .ready }
        guard n != 0 else { return }
        onShift?(n)
    }
}

extension ShifterManager: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            reconnectSaved()
            if wantsScan { startScan() }
        } else {
            bluetoothWentOff()
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let maker = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let kind = ZwiftShifters.kind(manufacturerData: maker)
            ?? (services.contains(CBUUID(OpenBikeControl.service)) ? .openBikeControl : nil)
        guard let kind else { return }
        peripherals[peripheral.identifier] = peripheral
        let id = peripheral.identifier.uuidString
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Controller"
        if !devices.contains(where: { $0.id == id }) { devices.append(Device(id: id, name: name, kind: kind, onNetwork: false)) }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.delegate = self
        let id = peripheral.identifier.uuidString
        failures[id] = nil
        if names[id] == nil { names[id] = peripheral.name }
        peripheral.discoverServices([CBUUID(ZwiftShifters.service), CBUUID(ZwiftShifters.shortService), CBUUID(OpenBikeControl.service)])
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier.uuidString
        guard saved.contains(id) else { connected[id] = nil; return }
        connected[id] = .connecting
        heardFrom.remove(id)
        readers[id] = ShiftReader()
        if central.state == .poweredOn { central.connect(peripheral) }
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier.uuidString
        guard saved.contains(id), central.state == .poweredOn else { return }
        let failed = failures[id, default: 0]
        failures[id] = failed + 1
        let wait = min(ReconnectWatch.firstWait * pow(2, Double(failed)), ReconnectWatch.longestWait)
        Task { [weak self, weak central] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, let central, central.state == .poweredOn, self.saved.contains(id), self.connected[id] == .connecting else { return }
            central.connect(peripheral)
        }
    }
}

extension ShifterManager: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] { peripheral.discoverCharacteristics(nil, for: s) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            switch BluetoothUUID(c.uuid) {
            case ZwiftShifters.buttons, ZwiftShifters.answers, OpenBikeControl.buttons:
                peripheral.setNotifyValue(true, for: c)
            default:
                break
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let id = peripheral.identifier.uuidString
        guard error == nil, characteristic.isNotifying else { return }
        switch BluetoothUUID(characteristic.uuid) {
        case ZwiftShifters.answers:
            // Both Zwift channels on: the handshake, "RideOn" with no key, for the plain mode.
            if let rx = characteristic.service?.characteristics?.first(where: { BluetoothUUID($0.uuid) == ZwiftShifters.commands }) {
                peripheral.writeValue(ZwiftShifters.rideOn, for: rx, type: .withoutResponse)
            }
            connected[id] = .ready
            onNote?("Shifter \(names[id] ?? peripheral.name ?? "") connected")
        case OpenBikeControl.buttons:
            connected[id] = .ready
            onNote?("Shifter \(names[id] ?? peripheral.name ?? "") connected")
        default:
            break
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let id = peripheral.identifier.uuidString
        switch BluetoothUUID(characteristic.uuid) {
        case ZwiftShifters.buttons:
            shifted(id, readers[id]?.zwift(data) ?? 0)
        case OpenBikeControl.buttons:
            shifted(id, readers[id]?.openBikeControl(data) ?? 0)
        default:
            break
        }
    }
}
