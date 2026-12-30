import Foundation

/// Wahoo Direct Connect ("DIRCON"): a trainer's Bluetooth services, characteristics and notifications carried over a
/// TCP connection on the local network, for trainers with Wi-Fi or Ethernet (KICKR v6, KICKR MOVE, KICKR BIKE SHIFT,
/// KICKR CORE 2 and others). It finds them by Bonjour (`_wahoo-fitness-tnp._tcp`, port 36866 by default), and once
/// connected everything is FTMS (or the trainer's own control) as it is over Bluetooth, so `TrainerControl` drives it
/// unchanged through a `TrainerLink` that writes here (`DirectConnectManager`).
///
/// Every message has a 6-byte header (version 1, the message, a sequence number, a response code, and the body's
/// length, big-endian) and a body. UUIDs go as 16 bytes, a standard one in the Bluetooth base UUID. A request is
/// answered with the same message and sequence number; notifications (`06`) come whenever the trainer has one.
/// Incyclist (github.com/incyclist/devices, MIT, `src/direct-connect/`) reads and writes it the same way.
enum DirectConnect {
    static let serviceType = "_wahoo-fitness-tnp._tcp"
    static let defaultPort: UInt16 = 36866
    static let version: UInt8 = 1

    enum Message: UInt8 {
        case discoverServices = 0x01, discoverCharacteristics = 0x02, read = 0x03, write = 0x04
        case enableNotifications = 0x05, notification = 0x06
    }

    /// A characteristic's properties, as Direct Connect lists them.
    struct Properties: OptionSet, Equatable {
        let rawValue: UInt8
        static let read = Properties(rawValue: 0x01)
        static let write = Properties(rawValue: 0x02)
        static let notify = Properties(rawValue: 0x04)
    }

    struct Frame: Equatable {
        var message: UInt8
        var sequence: UInt8
        var response: UInt8
        var body: Data
    }

    /// A request: the header, then the body.
    static func request(_ message: Message, sequence: UInt8, body: Data = Data()) -> Data {
        var d = Data([version, message.rawValue, sequence, 0, UInt8((body.count >> 8) & 0xFF), UInt8(body.count & 0xFF)])
        d.append(body)
        return d
    }

    static func discoverCharacteristics(of service: BluetoothUUID, sequence: UInt8) -> Data {
        request(.discoverCharacteristics, sequence: sequence, body: bytes(of: service))
    }

    static func read(_ characteristic: BluetoothUUID, sequence: UInt8) -> Data {
        request(.read, sequence: sequence, body: bytes(of: characteristic))
    }

    static func write(_ data: Data, to characteristic: BluetoothUUID, sequence: UInt8) -> Data {
        request(.write, sequence: sequence, body: bytes(of: characteristic) + data)
    }

    static func enableNotifications(_ characteristic: BluetoothUUID, sequence: UInt8) -> Data {
        request(.enableNotifications, sequence: sequence, body: bytes(of: characteristic) + Data([1]))
    }

    // MARK: UUIDs

    private static let baseSuffix = "-0000-1000-8000-00805F9B34FB"

    /// A UUID as 16 bytes: a short one ("2AD2") in the Bluetooth base UUID.
    static func bytes(of id: BluetoothUUID) -> Data {
        var s = id.uuidString
        if s.count == 4 { s = "0000" + s + baseSuffix } else if s.count == 8 { s += baseSuffix }
        let hex = Array(s.replacingOccurrences(of: "-", with: ""))
        var out = Data()
        var i = 0
        while i + 1 < hex.count {
            out.append(UInt8(String(hex[i...i + 1]), radix: 16) ?? 0)
            i += 2
        }
        return out
    }

    /// 16 bytes as a UUID, in the short form for a standard one, as CoreBluetooth gives them.
    static func uuid(_ bytes: Data) -> BluetoothUUID? {
        guard bytes.count == 16 else { return nil }
        let h = bytes.map { String(format: "%02X", $0) }.joined()
        let full = "\(h.prefix(8))-\(h.dropFirst(8).prefix(4))-\(h.dropFirst(12).prefix(4))-\(h.dropFirst(16).prefix(4))-\(h.dropFirst(20))"
        if full.hasPrefix("0000"), full.hasSuffix(baseSuffix) { return BluetoothUUID(String(full.dropFirst(4).prefix(4))) }
        return BluetoothUUID(full)
    }

    // MARK: Replies

    /// A Discover Services reply: the trainer's services.
    static func services(in body: Data) -> [BluetoothUUID] {
        stride(from: 0, to: body.count - 15, by: 16).compactMap { uuid(body.subdata(in: body.startIndex + $0 ..< body.startIndex + $0 + 16)) }
    }

    /// A Discover Characteristics reply: the service, and each characteristic with its properties.
    static func characteristics(in body: Data) -> (service: BluetoothUUID, characteristics: [(BluetoothUUID, Properties)])? {
        let b = Data(body)
        guard b.count >= 16, let service = uuid(b.prefix(16)) else { return nil }
        var out: [(BluetoothUUID, Properties)] = []
        var i = 16
        while i + 17 <= b.count {
            if let c = uuid(b.subdata(in: i ..< i + 16)) { out.append((c, Properties(rawValue: b[i + 16]))) }
            i += 17
        }
        return (service, out)
    }

    /// A notification, or a Read reply: the characteristic and its value.
    static func value(in body: Data) -> (characteristic: BluetoothUUID, data: Data)? {
        let b = Data(body)
        guard b.count >= 16, let c = uuid(b.prefix(16)) else { return nil }
        return (c, b.subdata(in: 16 ..< b.count))
    }

    /// The services a trainer advertises in its Bonjour TXT record (`ble-service-uuids`: "0x1826,0x1818" or full UUIDs).
    static func advertisedServices(_ txt: String?) -> [BluetoothUUID] {
        guard let txt else { return [] }
        return txt.split(separator: ",").compactMap { part in
            var s = part.trimmingCharacters(in: .whitespaces).uppercased()
            if s.hasPrefix("0X") { s = String(s.dropFirst(2)) }
            guard !s.isEmpty else { return nil }
            if s.count == 32 { return uuid(Data(hexPairs: s) ?? Data()) }
            if s.count == 36 { return uuid(bytes(of: BluetoothUUID(s))) }
            return BluetoothUUID(s)
        }
    }

    /// Splits what arrives on the connection into whole messages, keeping a part message for the next read.
    struct Framer {
        private var pending = Data()

        mutating func append(_ data: Data) -> [Frame] {
            pending.append(data)
            var frames: [Frame] = []
            let b = pending
            var i = b.startIndex
            while b.endIndex - i >= 6 {
                let end = i + 6 + (Int(b[i + 4]) << 8 | Int(b[i + 5]))
                guard end <= b.endIndex else { break }
                frames.append(Frame(message: b[i + 1], sequence: b[i + 2], response: b[i + 3], body: b.subdata(in: i + 6 ..< end)))
                i = end
            }
            pending = b.subdata(in: i ..< b.endIndex)
            return frames
        }
    }
}

extension Data {
    /// "0000180D…" as bytes.
    init?(hexPairs s: String) {
        let c = Array(s)
        guard c.count.isMultiple(of: 2) else { return nil }
        var out = Data()
        for i in stride(from: 0, to: c.count, by: 2) {
            guard let v = UInt8(String(c[i...i + 1]), radix: 16) else { return nil }
            out.append(v)
        }
        self = out
    }
}
