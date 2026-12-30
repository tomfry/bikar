import Foundation

/// Handlebar shifters that change Bikar's gears: Zwift's controllers (Click, Play, Ride) and any controller that speaks
/// OpenBikeControl. What they send, read into shifts: +1 a gear harder, −1 easier. The radio side is `ShifterManager`.
public enum ShifterKind: String, Equatable, Sendable {
    case zwiftClick, zwiftClickV2, zwiftPlay, zwiftRide, openBikeControl

    /// Zwift locks these to its own app on current firmware: they may send nothing to Bikar.
    public var mayBeLocked: Bool { self == .zwiftClickV2 || self == .zwiftRide }
}

/// Zwift's controllers, in the plain mode any app can use: subscribe, write "RideOn" (and no key), and the buttons come
/// as protobuf, unencrypted. Click (v1), Play and Ride (v1) all do this on recent firmware; Click v2, and Ride from
/// firmware 1.3, only talk once Zwift's own app has unlocked them.
///
/// From the published descriptions of the protocol (makinolo.com's write-up), Incyclist (MIT, `src/ble/zwift/play/`)
/// and OpenBikeControl's notes, each checked against at least one other; the button bits re-derived, not copied.
/// - Advert: manufacturer data from company `0x094A` (`4A 09` as it comes), then the kind: `09` Click, `02`/`03` Play
///   right/left, `07`/`08` Ride, `0A`/`0B` Click v2, `0E` Play on firmware 2.
/// - Service `00000001-19CA-4651-86E5-FA29DCDD09D1` (or `FC82`): buttons on `…0002` (notify), commands to `…0003`
///   (write without response), the handshake's answer on `…0004` (indicate).
/// - A frame is a type byte and a protobuf message; in every one, 0 is pressed and 1 released:
///   - `37` (Click): field 1 plus, field 2 minus.
///   - `07` (Play, firmware 1): field 1 the side (0 right, 1 left), field 7 its side button, field 8 its paddle
///     (signed, ±100). The right side shifts up, the left down.
///   - `23` (Ride, Click v2, Play on firmware 2): field 1 a bitmask, a bit clear while its button's held: `0x100`/
///     `0x200` the left shifter's two buttons, `0x1000`/`0x2000` the right's; field 3 the paddles (field 1 where: 0
///     left, 1 right; field 2 the value). The right shifts harder, the left easier, as Click v2's plus (`0x1000`) and
///     minus (`0x100`).
///   - `15` (idle) and `19` (battery) carry no buttons.
public enum ZwiftShifters {
    public static let companyID: UInt16 = 0x094A
    public static let service: BluetoothUUID = "00000001-19CA-4651-86E5-FA29DCDD09D1"
    public static let shortService: BluetoothUUID = "FC82"
    public static let buttons: BluetoothUUID = "00000002-19CA-4651-86E5-FA29DCDD09D1"
    public static let commands: BluetoothUUID = "00000003-19CA-4651-86E5-FA29DCDD09D1"
    public static let answers: BluetoothUUID = "00000004-19CA-4651-86E5-FA29DCDD09D1"
    /// The handshake: "RideOn", no key, for the plain mode.
    public static let rideOn = Data("RideOn".utf8)

    /// Which controller an advert's manufacturer data says it is.
    public static func kind(manufacturerData d: Data?) -> ShifterKind? {
        guard let d, d.count >= 3, UInt16(d[d.startIndex]) | UInt16(d[d.startIndex + 1]) << 8 == companyID else { return nil }
        switch d[d.startIndex + 2] {
        case 0x09: return .zwiftClick
        case 0x02, 0x03, 0x0E: return .zwiftPlay
        case 0x07, 0x08: return .zwiftRide
        case 0x0A, 0x0B: return .zwiftClickV2
        default: return nil
        }
    }
}

/// OpenBikeControl (openbikecontrol.org, MIT): an open standard for controllers, over Bluetooth or the network, with no
/// handshake. Button states come as `01` and then pairs of a button and its state (`00` released, `01` pressed, `02`–`FF`
/// how far, for an analog one); `01` is shift up, `02` shift down. Over the network the same bytes come, and now and
/// then a status, `02 <battery> <connected>`.
public enum OpenBikeControl {
    public static let service: BluetoothUUID = "D273F680-D548-419D-B9D1-FA0472345229"
    public static let buttons: BluetoothUUID = "D273F681-D548-419D-B9D1-FA0472345229"
    public static let serviceType = "_openbikecontrol._tcp"
}

/// Reads what a shifter sends into shifts, a press at a time: a button counts when it goes down, not while it's held,
/// so a frame sent again (Zwift's are, often) or one with nothing new shifts nothing.
struct ShiftReader {
    private var held: Set<String> = []

    /// The shifts in a Zwift frame (type byte and protobuf).
    mutating func zwift(_ frame: Data) -> Int {
        let b = [UInt8](frame)
        // Only the frames with buttons are read at all.
        guard let type = b.first, [0x37, 0x07, 0x23].contains(type) else { return 0 }
        let fields = Protobuf.fields(Array(b.dropFirst()))
        switch type {
        case 0x37:
            // Click: field 1 plus, field 2 minus, 0 while pressed.
            return press("plus", down: fields.varint(1) == 0, by: 1) + press("minus", down: fields.varint(2) == 0, by: -1)
        case 0x07:
            // Play: one frame per side; its side button and paddle.
            let left = fields.varint(1) == 1
            let side = left ? "L" : "R", by = left ? -1 : 1
            let paddle = Protobuf.zigzag(fields.varint(8) ?? 0).magnitude
            return press("side" + side, down: fields.varint(7) == 0, by: by)
                + press("paddle" + side, down: paddle >= 50, by: by)
        case 0x23:
            // Ride, Click v2, Play on firmware 2: the bitmask (all released when it's missing), then the paddles.
            let mask = fields.varint(1) ?? 0xFFFF_FFFF
            func down(_ bit: UInt64) -> Bool { mask & bit == 0 }
            var n = press("Lup", down: down(0x100), by: -1) + press("Ldown", down: down(0x200), by: -1)
                + press("Rup", down: down(0x1000), by: 1) + press("Rdown", down: down(0x2000), by: 1)
            var paddles: [UInt64: Int64] = [:]
            for p in fields.messages(3) {
                let pf = Protobuf.fields(p)
                paddles[pf.varint(1) ?? 9] = Protobuf.zigzag(pf.varint(2) ?? 0)
            }
            n += press("paddleL", down: (paddles[0] ?? 0).magnitude >= 50, by: -1)
            n += press("paddleR", down: (paddles[1] ?? 0).magnitude >= 50, by: 1)
            return n
        default:
            return 0
        }
    }

    /// The shifts in an OpenBikeControl button message (`01`, then button and state pairs).
    mutating func openBikeControl(_ message: Data) -> Int {
        let b = [UInt8](message)
        guard b.first == 0x01 else { return 0 }
        var n = 0
        var i = 1
        while i + 1 < b.count {
            let id = b[i], state = b[i + 1]
            // An analog button counts as pressed past half way.
            let down = state == 0x01 || state >= 0x80
            if id == 0x01 { n += press("obcUp", down: down, by: 1) }
            if id == 0x02 { n += press("obcDown", down: down, by: -1) }
            i += 2
        }
        return n
    }

    private mutating func press(_ button: String, down: Bool, by: Int) -> Int {
        if down { return held.insert(button).inserted ? by : 0 }
        held.remove(button)
        return 0
    }
}

/// Just enough protobuf for the controllers: each field's varint, or its bytes (a message inside).
enum Protobuf {
    struct Fields {
        var varints: [UInt64: UInt64] = [:]
        var bytes: [UInt64: [[UInt8]]] = [:]
        func varint(_ n: UInt64) -> UInt64? { varints[n] }
        func messages(_ n: UInt64) -> [[UInt8]] { bytes[n] ?? [] }
    }

    static func fields(_ b: [UInt8]) -> Fields {
        var out = Fields()
        var i = 0
        func varint() -> UInt64? {
            var v: UInt64 = 0, shift: UInt64 = 0
            while i < b.count, shift < 64 {
                let byte = b[i]
                i += 1
                v |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return v }
                shift += 7
            }
            return nil
        }
        while i < b.count {
            guard let key = varint() else { break }
            let field = key >> 3
            switch key & 7 {
            case 0:
                guard let v = varint() else { return out }
                out.varints[field] = v
            case 2:
                // Compared before it's an Int: a length of nonsense would overflow one.
                guard let len = varint(), len <= UInt64(b.count - i) else { return out }
                out.bytes[field, default: []].append(Array(b[i ..< i + Int(len)]))
                i += Int(len)
            case 1: i += 8
            case 5: i += 4
            default: return out
            }
        }
        return out
    }

    /// A signed value as protobuf's `sint` writes it.
    static func zigzag(_ v: UInt64) -> Int64 { Int64(bitPattern: v >> 1) ^ -Int64(bitPattern: v & 1) }
}
