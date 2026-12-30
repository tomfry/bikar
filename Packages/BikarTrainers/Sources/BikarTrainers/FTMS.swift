import Foundation

/// One reading from the bike or a sensor. Fields are nil when the packet didn't carry them.
public struct BikeData: Sendable, Equatable {
    public var power: Double?
    public var cadence: Double?
    public var speedKph: Double?
    public var heartRate: Double?
    public var distance: Double?

    public init(power: Double? = nil, cadence: Double? = nil, speedKph: Double? = nil, heartRate: Double? = nil, distance: Double? = nil) {
        self.power = power
        self.cadence = cadence
        self.speedKph = speedKph
        self.heartRate = heartRate
        self.distance = distance
    }
}

/// The standard services and characteristics Bikar uses (Bluetooth SIG assigned numbers).
enum StandardGATT {
    static let ftms: BluetoothUUID = "1826"
    static let cyclingPower: BluetoothUUID = "1818"
    static let heartRate: BluetoothUUID = "180D"
    static let indoorBikeData: BluetoothUUID = "2AD2"
    static let controlPoint: BluetoothUUID = "2AD9"
    static let machineStatus: BluetoothUUID = "2ADA"
    static let machineFeature: BluetoothUUID = "2ACC"
    static let powerRange: BluetoothUUID = "2AD8"
    static let powerMeasurement: BluetoothUUID = "2A63"
    static let hrMeasurement: BluetoothUUID = "2A37"
}

/// Bluetooth Fitness Machine Service (FTMS) and Cycling Power encoding/decoding.
/// Spec: Bluetooth SIG FTMS v1.0. The Wattbike Atom exposes FTMS for ERG control.
enum FTMS {
    enum OpCode: UInt8 {
        case requestControl = 0x00
        case reset = 0x01
        case setTargetPower = 0x05
        case setSimulation = 0x11
        case startOrResume = 0x07
        case stopOrPause = 0x08
        case response = 0x80
    }

    enum Result: UInt8 {
        case success = 0x01, notSupported = 0x02, invalidParameter = 0x03, failed = 0x04, controlNotPermitted = 0x05

        var text: String {
            switch self {
            case .success: "OK"
            case .notSupported: "not supported"
            case .invalidParameter: "invalid parameter"
            case .failed: "failed"
            case .controlNotPermitted: "control not permitted"
            }
        }
    }

    struct ControlResponse: Equatable { let requestOp: UInt8; let result: UInt8 }

    enum StatusEvent: Equatable {
        case reset, stoppedByUser, startedByUser, targetPowerChanged(Int), controlLost, other(UInt8)
    }

    static let requestControl = Data([OpCode.requestControl.rawValue])
    static let reset = Data([OpCode.reset.rawValue])
    static let start = Data([OpCode.startOrResume.rawValue])
    static let stop = Data([OpCode.stopOrPause.rawValue, 0x01])

    static func setTargetPower(_ watts: Int) -> Data {
        let v = UInt16(bitPattern: Int16(clamping: watts))
        return Data([OpCode.setTargetPower.rawValue, UInt8(v & 0xFF), UInt8(v >> 8)])
    }

    /// Indoor bike simulation: the trainer stops holding a power and resists like a road of this gradient, so
    /// the harder you push the more power you make (a free sprint). Wind 0, and a road bike's rolling and drag.
    static func setSimulation(grade: Double) -> Data {
        let g = UInt16(bitPattern: Int16(clamping: Int((grade * 100).rounded())))
        return Data([OpCode.setSimulation.rawValue, 0, 0, UInt8(g & 0xFF), UInt8(g >> 8), 40, 51])
    }

    static func parseControlResponse(_ data: Data) -> ControlResponse? {
        let b = [UInt8](data)
        guard b.count >= 3, b[0] == OpCode.response.rawValue else { return nil }
        return ControlResponse(requestOp: b[1], result: b[2])
    }

    /// Indoor Bike Data (0x2AD2). Bit 0 is "More Data": when it is 0, instantaneous speed IS present.
    static func parseIndoorBikeData(_ data: Data) -> BikeData? {
        var r = ByteReader(data)
        guard let flags = r.u16() else { return nil }
        var out = BikeData()
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        if !has(0) { guard let v = r.u16() else { return out }; out.speedKph = Double(v) / 100 }
        if has(1) { guard r.skip(2) else { return out } }
        if has(2) { guard let v = r.u16() else { return out }; out.cadence = Double(v) / 2 }
        if has(3) { guard r.skip(2) else { return out } }
        if has(4) { guard let v = r.u24() else { return out }; out.distance = Double(v) }
        if has(5) { guard r.skip(2) else { return out } }
        if has(6) { guard let v = r.s16() else { return out }; out.power = Double(v) }
        if has(7) { guard r.skip(2) else { return out } }
        if has(8) { guard r.skip(5) else { return out } }
        if has(9) { guard let v = r.u8() else { return out }; out.heartRate = v > 0 ? Double(v) : nil }
        return out
    }

    struct CrankState: Equatable {
        var revs: UInt16?
        var eventTime: UInt16?
        var cadence: Double = 0
        var lastChange: Double = 0
    }

    /// Cycling Power Measurement (0x2A63), used when a bike offers power but no FTMS.
    static func parseCyclingPower(_ data: Data, crank: inout CrankState, now: Double) -> BikeData? {
        var r = ByteReader(data)
        guard let flags = r.u16(), let power = r.s16() else { return nil }
        var out = BikeData(power: Double(power))
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        if has(0) { guard r.skip(1) else { return out } }
        if has(2) { guard r.skip(2) else { return out } }
        if has(4) { guard r.skip(6) else { return out } }
        if has(5) {
            guard let revs = r.u16(), let time = r.u16() else { return out }
            if let lastRevs = crank.revs, let lastTime = crank.eventTime {
                let dRevs = revs &- lastRevs
                let dTime = time &- lastTime
                if dTime > 0 && dRevs > 0 && dRevs < 20 {
                    crank.cadence = Double(dRevs) / (Double(dTime) / 1024) * 60
                    crank.lastChange = now
                } else if now - crank.lastChange > 2.5 {
                    crank.cadence = 0
                }
            }
            crank.revs = revs
            crank.eventTime = time
            out.cadence = crank.cadence
        }
        return out
    }

    /// Heart Rate Measurement (0x2A37).
    static func parseHeartRate(_ data: Data) -> Int? {
        var r = ByteReader(data)
        guard let flags = r.u8() else { return nil }
        if flags & 0x01 != 0 { return r.u16().map(Int.init) }
        return r.u8().map(Int.init)
    }

    /// Fitness Machine Status (0x2ADA).
    static func parseStatus(_ data: Data) -> StatusEvent? {
        var r = ByteReader(data)
        guard let op = r.u8() else { return nil }
        switch op {
        case 0x01: return .reset
        case 0x02: return .stoppedByUser
        case 0x04: return .startedByUser
        case 0x08: return r.s16().map { .targetPowerChanged(Int($0)) } ?? .other(op)
        case 0xFF: return .controlLost
        default: return .other(op)
        }
    }

    /// Supported Power Range (0x2AD8): min, max, increment.
    static func parsePowerRange(_ data: Data) -> ClosedRange<Int>? {
        var r = ByteReader(data)
        guard let lo = r.s16(), let hi = r.s16(), hi > lo else { return nil }
        return Int(lo)...Int(hi)
    }
}

struct ByteReader {
    private let bytes: [UInt8]
    private var i = 0
    init(_ data: Data) { bytes = [UInt8](data) }

    mutating func u8() -> UInt8? {
        guard i < bytes.count else { return nil }
        defer { i += 1 }
        return bytes[i]
    }
    mutating func u16() -> UInt16? {
        guard i + 1 < bytes.count else { return nil }
        defer { i += 2 }
        return UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8
    }
    mutating func s16() -> Int16? { u16().map { Int16(bitPattern: $0) } }
    mutating func u24() -> UInt32? {
        guard i + 2 < bytes.count else { return nil }
        defer { i += 3 }
        return UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16
    }
    mutating func skip(_ n: Int) -> Bool {
        guard i + n <= bytes.count else { return false }
        i += n
        return true
    }
}
