import Foundation

/// A ride as a FIT activity file, the format bike computers record and Strava, Garmin and TrainingPeaks read natively.
///
/// Bikar sends rides to Strava this way, like other virtual worlds do: sport cycling, sub-sport virtual activity (so
/// Strava makes it a Virtual Ride, which it keeps off real-world segment leaderboards), a GPS track (`RideTrack`), the
/// heights and the second-by-second power, heart rate, cadence, speed and distance. With the track Strava draws the
/// map and counts the climbing; without one it shows neither.
///
/// One file: a file id, a start and a stop event, a record a second, one lap, one session and the activity. Every
/// message type has its own local number and is defined once, so the records all share one definition (fields with
/// no value, like heart rate without a strap, carry FIT's "invalid" value).
enum FIT {
    /// Seconds from the Unix epoch to FIT's (31 December 1989, 00:00 UTC).
    static let epochOffset: TimeInterval = 631_065_600

    static func activity(_ r: RideRecord, samples: [RideSample]) -> Data {
        var w = Writer()
        let start = time(r.date)
        let seconds = RideSample.seconds(samples)
        let end = max(time(r.date.addingTimeInterval(max(r.movingTime, samples.last?.t ?? 0))), start &+ UInt32(clamping: seconds.last ?? 0))
        let first = samples.first { $0.lat != nil && $0.lon != nil }
        let last = samples.last { $0.lat != nil && $0.lon != nil }

        w.message(local: 0, global: 0, [   // file_id
            (0, .enum8(4)),                // type: activity
            (1, .u16(255)),                // manufacturer: development
            (2, .u16(1)),                  // product
            (3, .u32z(serial(r.id))),      // serial_number
            (4, .u32(start)),              // time_created
            (8, .string("Bikar", 16)),     // product_name
        ])
        w.message(local: 2, global: 21, [(253, .u32(start)), (0, .enum8(0)), (1, .enum8(0))])   // event: timer start

        var maxSpeed = 0.0, descent = 0.0
        var previous: Double?
        for (s, second) in zip(samples, seconds) {
            maxSpeed = max(maxSpeed, s.v)
            if let p = previous, s.e < p { descent += p - s.e }
            previous = s.e
            w.message(local: 1, global: 20, [   // record
                (253, .u32(start &+ UInt32(clamping: second))),
                (0, .s32(s.lat.map(semicircles) ?? .max)),
                (1, .s32(s.lon.map(semicircles) ?? .max)),
                (5, .u32(UInt32(clamping: Int((max(s.d, 0) * 100).rounded())))),   // distance, cm
                (2, .u16(altitude(s.e))),
                (6, .u16(UInt16(clamping: Int((max(s.v, 0) * 1000).rounded())))),  // speed, mm/s
                (7, .u16(UInt16(clamping: max(s.p, 0)))),
                (3, .u8(s.hr.flatMap { $0 > 0 ? UInt8(clamping: $0) : nil } ?? 0xFF)),
                (4, .u8(UInt8(clamping: min(max(s.c, 0), 254)))),
            ])
        }
        w.message(local: 2, global: 21, [(253, .u32(end)), (0, .enum8(0)), (1, .enum8(4))])     // event: timer stop_all

        let ms = UInt32(clamping: Int((r.movingTime * 1000).rounded()))
        let distance = UInt32(clamping: Int((max(r.distance, 0) * 100).rounded()))
        let avgSpeed = UInt16(clamping: Int((r.movingTime > 0 ? r.distance / r.movingTime * 1000 : 0).rounded()))
        let topSpeed = UInt16(clamping: Int((maxSpeed * 1000).rounded()))
        let calories = UInt16(clamping: Int(r.kilojoules.rounded()))
        let avgHR = UInt8(clamping: Int((r.avgHR ?? 0).rounded())), maxHR = UInt8(clamping: Int((r.maxHR ?? 0).rounded()))
        let ascent = UInt16(clamping: Int(r.ascent.rounded())), down = UInt16(clamping: Int(descent.rounded()))
        let cadence = UInt8(clamping: Int(r.avgCadence.rounded()))
        let avgPower = UInt16(clamping: Int(r.avgPower.rounded())), maxPower = UInt16(clamping: Int(r.maxPower.rounded()))
        let np = UInt16(clamping: Int(r.normalizedPower.rounded()))
        let startLat = Value.s32(first?.lat.map(semicircles) ?? .max), startLon = Value.s32(first?.lon.map(semicircles) ?? .max)

        w.message(local: 3, global: 19, [   // lap
            (254, .u16(0)), (253, .u32(end)), (0, .enum8(9)), (1, .enum8(1)), (2, .u32(start)),
            (3, startLat), (4, startLon),
            (5, .s32(last?.lat.map(semicircles) ?? .max)), (6, .s32(last?.lon.map(semicircles) ?? .max)),
            (7, .u32(ms)), (8, .u32(ms)), (9, .u32(distance)), (11, .u16(calories)),
            (13, .u16(avgSpeed)), (14, .u16(topSpeed)),
            (15, .u8(avgHR > 0 ? avgHR : 0xFF)), (16, .u8(maxHR > 0 ? maxHR : 0xFF)), (17, .u8(cadence)),
            (19, .u16(avgPower)), (20, .u16(maxPower)), (21, .u16(ascent)), (22, .u16(down)),
            (24, .enum8(7)),                // lap_trigger: session_end
            (25, .enum8(2)), (39, .enum8(58)),   // cycling, virtual activity
            (33, .u16(np)),
        ])
        w.message(local: 4, global: 18, [   // session
            (254, .u16(0)), (253, .u32(end)), (0, .enum8(8)), (1, .enum8(1)), (2, .u32(start)),
            (3, startLat), (4, startLon),
            (5, .enum8(2)), (6, .enum8(58)),     // cycling, virtual activity
            (7, .u32(ms)), (8, .u32(ms)), (9, .u32(distance)), (11, .u16(calories)),
            (14, .u16(avgSpeed)), (15, .u16(topSpeed)),
            (16, .u8(avgHR > 0 ? avgHR : 0xFF)), (17, .u8(maxHR > 0 ? maxHR : 0xFF)), (18, .u8(cadence)),
            (20, .u16(avgPower)), (21, .u16(maxPower)), (22, .u16(ascent)), (23, .u16(down)),
            (25, .u16(0)), (26, .u16(1)),        // first_lap_index, num_laps
            (28, .enum8(0)),                     // trigger: activity_end
            (34, .u16(np)),
            (35, .u16(UInt16(clamping: Int((r.tss * 10).rounded())))),
            (36, .u16(UInt16(clamping: Int((r.intensityFactor * 1000).rounded())))),
            (45, .u16(UInt16(clamping: Int(r.ftp.rounded())))),
        ])
        let offset = UInt32(bitPattern: Int32(TimeZone.current.secondsFromGMT(for: r.date)))
        w.message(local: 5, global: 34, [   // activity
            (253, .u32(end)), (0, .u32(ms)), (1, .u16(1)), (2, .enum8(0)), (3, .enum8(26)), (4, .enum8(1)),
            (5, .u32(end &+ offset)),            // local_timestamp
        ])
        return w.file()
    }

    // MARK: Units

    static func time(_ d: Date) -> UInt32 { UInt32(clamping: Int((d.timeIntervalSince1970 - epochOffset).rounded(.down))) }

    /// Degrees to FIT's semicircles (2³¹ to 180°).
    static func semicircles(_ degrees: Double) -> Int32 {
        Int32(clamping: Int((degrees * 2_147_483_648 / 180).rounded()))
    }

    /// Metres to FIT's altitude: fifths of a metre above 500 m below the sea.
    static func altitude(_ m: Double) -> UInt16 { UInt16(clamping: Int(((m + 500) * 5).rounded())) }

    /// A serial number for the file id, from the ride's id (never 0, FIT's "none" for this type).
    static func serial(_ id: UUID) -> UInt32 {
        let u = id.uuid
        let n = UInt32(u.0) << 24 | UInt32(u.1) << 16 | UInt32(u.2) << 8 | UInt32(u.3)
        return n == 0 ? 1 : n
    }

    // MARK: Writing

    enum Value {
        case enum8(UInt8), u8(UInt8), u16(UInt16), u32(UInt32), u32z(UInt32), s32(Int32)
        /// A string in a field of fixed size, nul-padded.
        case string(String, Int)

        var baseType: UInt8 {
            switch self {
            case .enum8: 0x00
            case .u8: 0x02
            case .u16: 0x84
            case .u32: 0x86
            case .u32z: 0x8C
            case .s32: 0x85
            case .string: 0x07
            }
        }

        var size: Int {
            switch self {
            case .enum8, .u8: 1
            case .u16: 2
            case .u32, .u32z, .s32: 4
            case .string(_, let n): n
            }
        }

        func append(to d: inout Data) {
            switch self {
            case .enum8(let v), .u8(let v): d.append(v)
            case .u16(let v): withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
            case .u32(let v), .u32z(let v): withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
            case .s32(let v): withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) }
            case .string(let s, let n):
                var bytes = Array(s.utf8.prefix(n - 1))
                bytes += Array(repeating: 0, count: n - bytes.count)
                d.append(contentsOf: bytes)
            }
        }
    }

    struct Writer {
        private var body = Data()
        /// Each local message number's definition so far: (global, [(field, size, base type)]).
        private var defined: [UInt8: (UInt16, [[UInt8]])] = [:]

        /// A data message, after its definition if this local number doesn't have that one yet.
        mutating func message(local: UInt8, global: UInt16, _ fields: [(UInt8, Value)]) {
            let layout = fields.map { [$0.0, UInt8($0.1.size), $0.1.baseType] }
            if defined[local].map({ $0.0 != global || $0.1 != layout }) ?? true {
                body.append(0x40 | local)            // definition message
                body.append(0)                       // reserved
                body.append(0)                       // little-endian
                withUnsafeBytes(of: global.littleEndian) { body.append(contentsOf: $0) }
                body.append(UInt8(fields.count))
                for f in layout { body.append(contentsOf: f) }
                defined[local] = (global, layout)
            }
            body.append(local)                       // data message
            for f in fields { f.1.append(to: &body) }
        }

        /// The 14-byte header, the messages and the file's CRC.
        func file() -> Data {
            var h = Data([14, 0x10])                 // header size, protocol 1.0
            withUnsafeBytes(of: UInt16(2132).littleEndian) { h.append(contentsOf: $0) }   // profile 21.32
            withUnsafeBytes(of: UInt32(body.count).littleEndian) { h.append(contentsOf: $0) }
            h.append(contentsOf: Array(".FIT".utf8))
            withUnsafeBytes(of: FIT.crc(h).littleEndian) { h.append(contentsOf: $0) }
            var out = h + body
            withUnsafeBytes(of: FIT.crc(out).littleEndian) { out.append(contentsOf: $0) }
            return out
        }
    }

    /// FIT's CRC-16, a nibble at a time.
    static func crc(_ data: Data) -> UInt16 {
        let table: [UInt16] = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
                               0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]
        var crc: UInt16 = 0
        for byte in data {
            var t = table[Int(crc & 0xF)]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ t ^ table[Int(byte & 0xF)]
            t = table[Int(crc & 0xF)]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ t ^ table[Int((byte >> 4) & 0xF)]
        }
        return crc
    }
}
