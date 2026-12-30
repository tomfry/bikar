@preconcurrency import CoreBluetooth
import Foundation
import Observation

enum GATT {
    static let ftms = CBUUID(StandardGATT.ftms)
    static let cyclingPower = CBUUID(StandardGATT.cyclingPower)
    static let heartRate = CBUUID(StandardGATT.heartRate)
    static let indoorBikeData = CBUUID(StandardGATT.indoorBikeData)
    static let controlPoint = CBUUID(StandardGATT.controlPoint)
    static let machineStatus = CBUUID(StandardGATT.machineStatus)
    static let machineFeature = CBUUID(StandardGATT.machineFeature)
    static let powerRange = CBUUID(StandardGATT.powerRange)
    static let powerMeasurement = CBUUID(StandardGATT.powerMeasurement)
    static let hrMeasurement = CBUUID(StandardGATT.hrMeasurement)
}

extension CBUUID {
    convenience init(_ id: BluetoothUUID) { self.init(string: id.uuidString) }
}

extension BluetoothUUID {
    init(_ id: CBUUID) { self.init(id.uuidString) }
}

/// Talks to a smart trainer (FTMS, or a Cycling Power device, and its driver if it has one: `TrainerDrivers`) and an
/// optional heart-rate sensor. The CoreBluetooth side: scanning, connecting, finding services and characteristics, and
/// handing what the trainer sends to `TrainerControl`, which controls it through `radio`.
/// All CoreBluetooth callbacks arrive on the main queue, so the class is main-actor isolated.
@MainActor @Observable
public final class BLEManager: NSObject {
    public struct Device: Identifiable, Hashable {
        public let id: UUID
        public var name: String
        public var rssi: Int
        public var hasFTMS: Bool
        public var hasPower: Bool
        public var hasHR: Bool
        @MainActor public var isTrainer: Bool { hasFTMS || hasPower || TrainerDrivers.isTrainerName(name) }
    }

    public enum Link: Equatable { case idle, connecting, connected, ready }
    public typealias Control = TrainerControl.Control

    /// Bluetooth, as the screens show it: CoreBluetooth stays inside this package.
    public enum Bluetooth: Equatable, Sendable {
        /// Still starting up (or resetting).
        case starting
        case on, off
        /// The rider hasn't let Bikar use Bluetooth.
        case notAllowed
        /// No Bluetooth LE here (the simulator).
        case unsupported
    }

    private(set) var state: CBManagerState = .unknown
    public var bluetooth: Bluetooth {
        switch state {
        case .poweredOn: .on
        case .poweredOff: .off
        case .unauthorized: .notAllowed
        case .unsupported: .unsupported
        default: .starting
        }
    }
    public private(set) var isScanning = false
    /// It's been looking for 15 s (Bike & sensors says so if it's found no trainer).
    public private(set) var lookedAWhile = false
    @ObservationIgnored private var lookTimer: Task<Void, Never>?
    public private(set) var devices: [Device] = []
    public var showAllDevices = false
    /// The trainer, kept connected: connected again whenever it drops or fails to connect, until it's forgotten or
    /// another's chosen (`SensorConnection`). One gone quiet is the hub's to restart (`SilenceWatch`).
    let bike = SensorConnection(what: "bike")
    public var trainerLink: Link { bike.link }
    public var trainerName: String? { bike.name }
    /// The heart-rate strap, kept connected: connected again whenever it drops, fails to connect or goes quiet in a ride,
    /// until it's forgotten (`SensorConnection`).
    public let strap = SensorConnection(what: "heart-rate strap")
    public var hrLink: Link { strap.link }
    public var hrName: String? { strap.name }
    /// A power meter of its own (pedals, a crank), used for power and cadence while the trainer sends none. Kept connected
    /// as the strap is.
    let meter = SensorConnection(what: "power meter")
    public var meterLink: Link { meter.link }
    public var meterName: String? { meter.name }
    public var control: Control { trainerControl.control }
    public var hasFTMS: Bool { trainerControl.hasFTMS }
    public var powerRange: ClosedRange<Int>? { trainerControl.powerRange }
    public private(set) var log: [String] = []
    public var lastSentTarget: Int? { trainerControl.lastSentTarget }

    @ObservationIgnored var onBikeData: ((BikeData) -> Void)?
    @ObservationIgnored var onHeartRate: ((Double) -> Void)?
    /// The trainer reported a target we didn't send (e.g. from its own gear shifters).
    @ObservationIgnored var onBikeTargetChanged: ((Int) -> Void)?
    /// A trainer with gears of its own reported its gear (Bikar's numbering): from its shifter, or confirming one the app
    /// set.
    @ObservationIgnored var onBikeGear: ((_ gear: Int, _ fromShifter: Bool) -> Void)?
    /// A trainer's shifter was pressed: how many gears, up (+) or down (-).
    @ObservationIgnored var onBikeShift: ((Int) -> Void)?
    /// A reading from the power meter (`connectMeter`).
    @ObservationIgnored var onMeterData: ((BikeData) -> Void)?
    @ObservationIgnored private var strapBeatAt: Double = -1e9
    @ObservationIgnored private var meterCrank = FTMS.CrankState()

    /// The connected trainer, as its control and its driver write to it.
    @ObservationIgnored let radio: PeripheralLink
    /// The trainer's control (FTMS) and its driver, which talk to it through `radio`.
    @ObservationIgnored public let trainerControl: TrainerControl

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var trainer: CBPeripheral? { didSet { radio.peripheral = trainer } }

    override init() {
        let radio = PeripheralLink()
        self.radio = radio
        trainerControl = TrainerControl(link: radio)
        super.init()
        let central = CentralRadio(self)
        for sensor in [bike, meter, strap] {
            sensor.radio = central
            sensor.onNote = { [weak self] s in self?.note(s) }
        }
        trainerControl.onBikeData = { [weak self] d in self?.onBikeData?(d) }
        trainerControl.onBikeTargetChanged = { [weak self] w in self?.onBikeTargetChanged?(w) }
        trainerControl.onNote = { [weak self] s in self?.note(s) }
        radio.onReport = { [weak self] e in
            switch e {
            case .gear(let gear, let fromShifter): self?.onBikeGear?(gear, fromShifter)
            case .shift(let n): self?.onBikeShift?(n)
            case .bikeData(let d): self?.onBikeData?(d)
            }
        }
    }

    // MARK: Bluetooth log (`-bikar-blelog`)

    /// `-bikar-blelog`: everything the bike (and any shifter nearby) says, printed, for working out a trainer's own
    /// signals, such as which characteristic a Wattbike's shifters report a gear on. Every device seen once; on the
    /// bike, every service and characteristic, subscribed to all that notify; and every value that isn't the usual
    /// power, cadence or heart rate. A device whose name says it's a shifter is connected to and logged the same way.
    private static let logging = ProcessInfo.processInfo.arguments.contains("-bikar-blelog")
    private static let logShifterToo = ProcessInfo.processInfo.arguments.contains("-bikar-blelog-shifter")
    @ObservationIgnored private var logSeen: Set<UUID> = []
    @ObservationIgnored private var logShifters: [CBPeripheral] = []

    static func bleLog(_ line: @autoclosure () -> String) {
        guard logging else { return }
        print("[ble] " + line())
    }

    private func bleLog(_ line: @autoclosure () -> String) { Self.bleLog(line()) }

    private static func hex(_ d: Data?) -> String { hexBytes(d) }

    /// Whether the trainer has gears of its own that the app sets (a Wattbike's, through its driver).
    var hasOwnGears: Bool { trainerControl.hasOwnGears }

    /// The trainer rides its own gears from here, as its own app rides them (`TrainerControl.rideOwnGears`): no power
    /// target sent over FTMS until the next `setTargetPower`.
    func rideOwnGears(gear: Int) { trainerControl.rideOwnGears(gear: gear) }

    /// Sets the trainer's own gear (Bikar's numbering), as its app does.
    func setOwnGear(_ gear: Int) { trainerControl.setOwnGear(gear) }

    /// The trainer refused simulation mode: free steps stay in ERG at their target instead.
    var simulationUnsupported: Bool { trainerControl.simulationUnsupported }
    @ObservationIgnored private var wantsScan = false

    private static let trainerKey = "bikar.trainerID"
    private static let hrKey = "bikar.hrID"
    private static let meterKey = "bikar.meterID"

    public var hasSavedTrainer: Bool { UserDefaults.standard.string(forKey: Self.trainerKey) != nil }
    public var hasSavedHR: Bool { UserDefaults.standard.string(forKey: Self.hrKey) != nil }
    public var hasSavedMeter: Bool { UserDefaults.standard.string(forKey: Self.meterKey) != nil }
    public var meterID: UUID? { meter.id }
    public var meterReady: Bool { meterLink == .ready }
    public var trainerID: UUID? { bike.id }
    public var hrID: UUID? { strap.id }
    public var hrReady: Bool { hrLink == .ready }

    /// Creating the central triggers the Bluetooth permission prompt, so it waits until needed.
    public func activate() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: Scanning

    public func startScan() {
        activate()
        wantsScan = true
        guard let central, central.state == .poweredOn else { return }
        // Scan everything and filter here: some bikes don't put FTMS in the advert packet.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        isScanning = true
        if lookTimer == nil {
            lookTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self, self.isScanning else { return }
                self.lookedAWhile = true
            }
        }
        // A bike already connected to iOS (by another app) won't advertise.
        // Ask per service, so a heart-rate strap isn't listed as a trainer.
        for service in [GATT.ftms, GATT.cyclingPower, GATT.heartRate] {
            for p in central.retrieveConnectedPeripherals(withServices: [service]) {
                remember(p, name: p.name ?? "Connected device", rssi: 0, services: [service])
            }
        }
    }

    public func stopScan() {
        wantsScan = false
        central?.stopScan()
        isScanning = false
        lookTimer?.cancel()
        lookTimer = nil
        lookedAWhile = false
    }

    // MARK: Connecting

    public func connectTrainer(_ id: UUID) {
        guard central != nil, let p = peripherals[id] else { return }
        // The old trainer's disconnect is ignored once another's chosen, so clear its control state here.
        if let old = bike.id, old != id { resetControlState(forgetting: true) }
        if meter.id == id { forgetMeter() }
        trainer = p
        UserDefaults.standard.set(id.uuidString, forKey: Self.trainerKey)
        // Disconnects the old one.
        bike.connect(id, name: p.name ?? devices.first { $0.id == id }?.name)
        note("Connecting to \(trainerName ?? "bike")…")
    }

    public func connectHR(_ id: UUID) {
        guard central != nil, let p = peripherals[id] else { return }
        UserDefaults.standard.set(id.uuidString, forKey: Self.hrKey)
        strap.connect(id, name: p.name ?? devices.first { $0.id == id }?.name)
    }

    /// A power meter of its own, beside the trainer.
    public func connectMeter(_ id: UUID) {
        guard central != nil, let p = peripherals[id], p != trainer else { return }
        meterCrank = FTMS.CrankState()
        UserDefaults.standard.set(id.uuidString, forKey: Self.meterKey)
        meter.connect(id, name: p.name ?? devices.first { $0.id == id }?.name)
        note("Connecting to the power meter \(meterName ?? "")…")
    }

    public func forgetMeter() {
        meter.forget()
        UserDefaults.standard.removeObject(forKey: Self.meterKey)
    }

    /// Closes the connection to the trainer and opens it again (one that's gone quiet). Its disconnect is taken as a
    /// drop, so it's connected again at once.
    public func restart() {
        guard trainerLink != .idle else { return }
        note("No data from the bike for a minute: reconnecting")
        bike.restart()
    }

    public func forgetTrainer() {
        bike.forget()
        trainer = nil
        resetControlState(forgetting: true)
        UserDefaults.standard.removeObject(forKey: Self.trainerKey)
    }

    /// Forgets the heart-rate strap: disconnected, and no more tries to connect it.
    public func forgetHR() {
        strap.forget()
        UserDefaults.standard.removeObject(forKey: Self.hrKey)
    }

    /// The trainer has dropped, or a connect to it failed: its control starts afresh, and it's connected again.
    func trainerLost(_ id: UUID) {
        guard id == bike.id else { return }
        resetControlState()
        bike.lost(id)
    }

    private func meterLost(_ id: UUID) {
        guard id == meter.id else { return }
        meterCrank = FTMS.CrankState()
        meter.lost(id)
    }

    /// The devices' radio (`CentralRadio`): a connect waits, without timing out, until the device is in range.
    fileprivate func connectPeripheral(_ id: UUID) {
        guard let central, central.state == .poweredOn, let p = peripherals[id] else { return }
        central.connect(p)
    }

    fileprivate func cancelPeripheral(_ id: UUID) {
        guard let central, let p = peripherals[id] else { return }
        central.cancelPeripheralConnection(p)
    }

    private func reconnectSaved() {
        guard let central else { return }
        for (key, sensor) in [(Self.trainerKey, bike), (Self.hrKey, strap), (Self.meterKey, meter)] {
            guard let s = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: s),
                  let p = central.retrievePeripherals(withIdentifiers: [id]).first else { continue }
            // One tapped while Bluetooth was off is still "connecting", with no connect asked for.
            guard sensor.link == .idle || sensor.link == .connecting else { continue }
            peripherals[id] = p
            if sensor === bike { trainer = p }
            sensor.connect(id, name: p.name)
        }
    }

    // MARK: ERG

    /// Ask the bike to hold this many watts. Coalesces, so only the latest target is ever queued.
    func setTargetPower(_ watts: Int) { trainerControl.setTargetPower(watts) }

    /// Let go of ERG for a free step: the trainer resists like a road of this gradient until the next target power.
    /// False if the trainer can't (no control, or it has refused simulation before): the caller keeps ERG.
    @discardableResult
    func setSimulation(grade: Double) -> Bool { trainerControl.setSimulation(grade: grade) }

    /// Hand control back to the bike at the end of a ride.
    func releaseControl() { trainerControl.releaseControl() }

    /// The trainer's gone: dropped (it's connected again when it's back), or `forgetting` it, forgotten or another chosen.
    private func resetControlState(forgetting: Bool = false) {
        trainerControl.reset(forgetting: forgetting)
        radio.characteristics.removeAll()
    }

    // MARK: Helpers

    private func remember(_ p: CBPeripheral, name: String, rssi: Int, services: [CBUUID]) {
        peripherals[p.identifier] = p
        var d = Device(id: p.identifier, name: name, rssi: rssi,
                       hasFTMS: services.contains(GATT.ftms),
                       hasPower: services.contains(GATT.cyclingPower)
                           || MakerControls.isTrainer(advertising: services.map { BluetoothUUID($0) }),
                       hasHR: services.contains(GATT.heartRate))
        if let i = devices.firstIndex(where: { $0.id == p.identifier }) {
            d.hasFTMS = d.hasFTMS || devices[i].hasFTMS
            d.hasPower = d.hasPower || devices[i].hasPower
            d.hasHR = d.hasHR || devices[i].hasHR
            devices[i] = d
        } else {
            devices.append(d)
        }
        devices.sort { ($0.isTrainer ? 0 : 1, -$0.rssi) < ($1.isTrainer ? 0 : 1, -$1.rssi) }
    }

    func note(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date())) \(s)")
        if log.count > 40 { log.removeFirst(log.count - 40) }
    }
}

extension BLEManager: TrainerSource {}

// MARK: - CBCentralManagerDelegate

extension BLEManager: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        if central.state == .poweredOn {
            reconnectSaved()
            // Logging, the scan stays on throughout, so a shifter that wakes mid-ride is seen.
            if wantsScan || Self.logging { startScan() }
        } else {
            isScanning = false
            // Bluetooth went off or reset: the links are gone, and CoreBluetooth may not say so per device. Mark
            // them idle so `reconnectSaved` connects them again when it's back on, instead of a stale "ready".
            if trainerLink != .idle { resetControlState() }
            for sensor in [bike, strap, meter] { sensor.radioOff() }
            meterCrank = FTMS.CrankState()
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        if Self.logging, !logSeen.contains(peripheral.identifier) {
            logSeen.insert(peripheral.identifier)
            let maker = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
            bleLog("seen \"\(name ?? "?")\" \(peripheral.identifier.uuidString.prefix(8)) rssi \(RSSI) services \(services.map(\.uuidString)) maker \(Self.hex(maker))")
            let lower = (name ?? "").lowercased()
            // Connecting to a shifter takes it from the bike (it answers one at a time), so only with `-bikar-blelog-shifter`.
            if Self.logShifterToo, ["shift", "click", "play", "ride"].contains(where: lower.contains), peripheral != trainer {
                bleLog("connecting to \"\(name ?? "?")\" to log it")
                logShifters.append(peripheral)
                peripheral.delegate = self
                central.connect(peripheral)
            }
        }
        let standard = services.contains(GATT.ftms) || services.contains(GATT.cyclingPower) || services.contains(GATT.heartRate)
            || MakerControls.isTrainer(advertising: services.map { BluetoothUUID($0) })
        guard Self.lists(name: name, advertisesStandardService: standard, showAll: showAllDevices) else { return }
        remember(peripheral, name: name ?? "Unknown", rssi: RSSI.intValue, services: services)
    }

    /// Whether Bike & sensors lists a device it hears advertising: trainers by their standard services (FTMS, Cycling
    /// Power) or by name for those a driver knows (`TrainerDriver.advertisedNames`), heart-rate sensors by theirs, and
    /// with "show every device" anything with a name; never a trainer's accessory (`TrainerDriver.neverConnect`).
    static func lists(name: String?, advertisesStandardService: Bool, showAll: Bool) -> Bool {
        let relevant = advertisesStandardService || TrainerDrivers.isTrainerName(name)
        return (relevant || (showAll && name != nil)) && !TrainerDrivers.isNeverConnect(name)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.delegate = self
        if peripheral == trainer {
            bike.connected(peripheral.identifier, name: peripheral.name)
            note("Connected to \(trainerName ?? "bike")")
            // Logging, every service the bike has; otherwise just the ones the app reads, and every driver's own.
            peripheral.discoverServices(Self.logging ? nil : [GATT.ftms, GATT.cyclingPower, GATT.heartRate]
                                        + TrainerDrivers.all.map { CBUUID($0.service) } + MakerControls.services.map { CBUUID($0) })
        } else if peripheral.identifier == strap.id {
            strap.connected(peripheral.identifier, name: peripheral.name)
            peripheral.discoverServices([GATT.heartRate])
        } else if peripheral.identifier == meter.id {
            meter.connected(peripheral.identifier, name: peripheral.name)
            peripheral.discoverServices([GATT.cyclingPower])
        } else if logShifters.contains(peripheral) {
            bleLog("connected to \"\(peripheral.name ?? "?")\"")
            peripheral.discoverServices(nil)
        }
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        note("Couldn't connect: \(error?.localizedDescription ?? "unknown")")
        lost(peripheral, central)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        lost(peripheral, central)
    }

    /// A drop or a failed connect. The device it was connects itself again (`SensorConnection`), at once or after a wait if
    /// it wasn't working; one that's been forgotten, or had another chosen in its place, isn't any of them by now.
    private func lost(_ peripheral: CBPeripheral, _ central: CBCentralManager) {
        let id = peripheral.identifier
        // Bluetooth has gone off: `centralManagerDidUpdateState` puts them all to idle until it's back.
        guard central.state == .poweredOn else { return }
        if id == bike.id { trainerLost(id) } else if id == meter.id { meterLost(id) } else { strap.lost(id) }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        // A trainer with a driver's own service gets that driver (`TrainerDrivers`).
        if peripheral == trainer { trainerControl.servicesFound((peripheral.services ?? []).map { BluetoothUUID($0.uuid) }) }
        for s in peripheral.services ?? [] { peripheral.discoverCharacteristics(nil, for: s) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if Self.logging {
            for c in service.characteristics ?? [] {
                bleLog("\"\(peripheral.name ?? "?")\" service \(service.uuid.uuidString) characteristic \(c.uuid.uuidString) properties \(c.properties.rawValue)")
                let known: Set<CBUUID> = [GATT.indoorBikeData, GATT.powerMeasurement, GATT.hrMeasurement, GATT.machineStatus, GATT.controlPoint]
                if !known.contains(c.uuid), !c.properties.isDisjoint(with: [.notify, .indicate]) { peripheral.setNotifyValue(true, for: c) }
                if !known.contains(c.uuid), c.properties.contains(.read) { peripheral.readValue(for: c) }
            }
            if logShifters.contains(peripheral) { return }
        }
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case GATT.indoorBikeData, GATT.powerMeasurement, GATT.hrMeasurement, GATT.machineStatus:
                peripheral.setNotifyValue(true, for: c)
            case GATT.controlPoint where peripheral == trainer:
                peripheral.setNotifyValue(true, for: c)
            case GATT.powerRange, GATT.machineFeature:
                peripheral.readValue(for: c)
            default:
                break
            }
            if peripheral == trainer {
                // The trainer's control and its driver write to what's found here (`radio`); the driver hears on its own.
                let id = BluetoothUUID(c.uuid)
                radio.characteristics[id] = c
                if trainerControl.driverNotifies(id) { peripheral.setNotifyValue(true, for: c) }
                trainerControl.found(id)
            }
        }
        if peripheral == trainer {
            trainerControl.serviceFound(BluetoothUUID(service.uuid))
            bike.ready(peripheral.identifier)
        } else if peripheral.identifier == strap.id {
            strap.ready(peripheral.identifier)
        } else if peripheral.identifier == meter.id {
            meter.ready(peripheral.identifier)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error { note("Subscribe failed for \(characteristic.uuid): \(error.localizedDescription)"); return }
        if peripheral == trainer, characteristic.isNotifying {
            trainerControl.notifying(BluetoothUUID(characteristic.uuid))
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        if Self.logging, ![GATT.indoorBikeData, GATT.powerMeasurement, GATT.hrMeasurement].contains(characteristic.uuid) {
            bleLog("\"\(peripheral.name ?? "?")\" \(characteristic.service?.uuid.uuidString ?? "?")/\(characteristic.uuid.uuidString) = \(Self.hex(data))")
        }
        if logShifters.contains(peripheral) { return }
        if peripheral == trainer { bike.heard(from: peripheral.identifier) }
        if peripheral.identifier == meter.id {
            meter.heard(from: peripheral.identifier)
            if characteristic.uuid == GATT.powerMeasurement, let d = FTMS.parseCyclingPower(data, crank: &meterCrank, now: radio.now) {
                onMeterData?(d)
            }
            return
        }
        // One that was let go of can still have a reading on its way: it isn't from the trainer or the strap in use.
        guard peripheral == trainer || peripheral.identifier == strap.id else { return }
        if characteristic.uuid == GATT.hrMeasurement {
            heartRateMeasured(data, from: peripheral.identifier)
            return
        }
        guard peripheral == trainer else { return }
        trainerControl.received(data, from: BluetoothUUID(characteristic.uuid))
    }

    /// A Heart Rate Measurement (a strap's, or a trainer's own heart-rate service): the beats per minute, for the app.
    /// Anything from the strap, a beat or not, shows its connection's working (`SensorConnection.heard`).
    /// The trainer's own stands in only while the strap is quiet.
    func heartRateMeasured(_ data: Data, from id: UUID? = nil) {
        if let id { strap.heard(from: id) }
        guard let bpm = FTMS.parseHeartRate(data), bpm > 0 else { return }
        if let id, id == strap.id { strapBeatAt = radio.now } else if strapBeating { return }
        onHeartRate?(Double(bpm))
    }

    /// The strap has sent a beat in the last 5 s.
    var strapBeating: Bool { radio.now - strapBeatAt < 5 }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == GATT.controlPoint, let error else { return }
        trainerControl.controlPointWriteFailed(error.localizedDescription)
    }
}

/// The devices' radio in the app: BLEManager's central.
@MainActor
private final class CentralRadio: SensorRadio {
    private weak var ble: BLEManager?
    init(_ ble: BLEManager) { self.ble = ble }
    func connect(_ id: UUID) { ble?.connectPeripheral(id) }
    func disconnect(_ id: UUID) { ble?.cancelPeripheral(id) }
}

/// The connected trainer as a `TrainerLink`: the trainer's control and its driver write to its characteristics (as
/// `BLEManager` finds them), and what the driver reports goes to the app.
@MainActor
final class PeripheralLink: TrainerLink {
    var peripheral: CBPeripheral?
    var characteristics: [BluetoothUUID: CBCharacteristic] = [:]
    var onReport: ((TrainerEvent) -> Void)?
    /// Tests only (nil in the app): a link that sees every write, report and log line, connected or not, and keeps the
    /// time, so a test can drive the whole hub (`TrainerHub`) without a radio.
    var tap: (any TrainerLink)?

    func write(_ data: Data, to characteristic: BluetoothUUID, withResponse: Bool) {
        tap?.write(data, to: characteristic, withResponse: withResponse)
        guard let peripheral, let c = characteristics[characteristic] else { return }
        peripheral.writeValue(data, for: c, type: withResponse ? .withResponse : .withoutResponse)
    }

    func report(_ event: TrainerEvent) {
        tap?.report(event)
        onReport?(event)
    }

    func log(_ line: @autoclosure () -> String) {
        if let tap { tap.log(line()) }
        BLEManager.bleLog(line())
    }

    var now: Double { tap?.now ?? ProcessInfo.processInfo.systemUptime }

    func sleep(for duration: Duration) async throws {
        if let tap { try await tap.sleep(for: duration) } else { try await Task.sleep(for: duration) }
    }
}
