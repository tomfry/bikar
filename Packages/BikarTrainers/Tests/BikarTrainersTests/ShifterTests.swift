import Foundation
import Testing
@testable import BikarTrainers

/// Handlebar shifters read into shifts (`ShiftReader`): Zwift's Click, Play and Ride frames, OpenBikeControl's
/// messages, and the adverts that say which controller is which. A press shifts once, when it goes down.
struct ShifterTests {
    /// A varint, as protobuf writes it.
    private func varint(_ v: UInt64) -> [UInt8] {
        var v = v, out: [UInt8] = []
        repeat {
            var b = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { b |= 0x80 }
            out.append(b)
        } while v != 0
        return out
    }

    /// A Ride / Click v2 frame (`23`) with these buttons held (their bits clear), and paddles.
    private func ride(holding bits: UInt64 = 0, paddles: [(UInt64, Int64)] = []) -> Data {
        var b: [UInt8] = [0x23, 0x08] + varint(0xFFFF_FFFF & ~bits)
        for (at, value) in paddles {
            let zz = UInt64(bitPattern: (value << 1) ^ (value >> 63))
            let inner: [UInt8] = [0x08] + varint(at) + [0x10] + varint(zz)
            b += [0x1A, UInt8(inner.count)] + inner
        }
        return Data(b)
    }

    @Test func clickPressesShiftOnceEach() {
        var r = ShiftReader()
        #expect(r.zwift(bytes("37 08 01 10 01")) == 0, "idle")
        #expect(r.zwift(bytes("37 08 00 10 01")) == 1, "plus pressed")
        #expect(r.zwift(bytes("37 08 00 10 01")) == 0, "the same frame again, held")
        #expect(r.zwift(bytes("37 08 01 10 01")) == 0, "released")
        #expect(r.zwift(bytes("37 08 01 10 00")) == -1, "minus")
        #expect(r.zwift(bytes("15")) == 0 && r.zwift(bytes("19 08 5a")) == 0, "idle and battery frames")
    }

    @Test func rideAndClickV2ShiftRightHarderLeftEasier() {
        var r = ShiftReader()
        #expect(r.zwift(bytes("23 08 ff ff ff ff 0f")) == 0, "all released")
        #expect(r.zwift(ride(holding: 0x1000)) == 1, "right shifter: harder")
        #expect(r.zwift(ride(holding: 0x1000)) == 0)
        #expect(r.zwift(ride()) == 0)
        #expect(r.zwift(ride(holding: 0x100)) == -1, "left shifter (Click v2's minus): easier")
        #expect(r.zwift(ride(holding: 0x100 | 0x2000)) == 1, "the right's other button too, while the left's held")
        #expect(r.zwift(Data([0x23])) == 0, "no bitmask is all released")
        #expect(r.zwift(ride(paddles: [(1, 100)])) == 1, "right paddle")
        #expect(r.zwift(ride(paddles: [(0, -100)])) == -1, "left paddle, released right")
    }

    @Test func playShiftsUpOnTheRightDownOnTheLeft() {
        var r = ShiftReader()
        // Side 0 (right), its side button (field 7) pressed: 08 00 … 38 00.
        #expect(r.zwift(bytes("07 08 00 10 01 18 01 20 01 28 01 30 01 38 00")) == 1)
        #expect(r.zwift(bytes("07 08 00 10 01 18 01 20 01 28 01 30 01 38 01")) == 0)
        // Side 1 (left), its paddle pulled (field 8, zigzag 199 = −100).
        #expect(r.zwift(bytes("07 08 01 38 01 40 c7 01")) == -1)
    }

    @Test func openBikeControlButtons() {
        var r = ShiftReader()
        #expect(r.openBikeControl(bytes("01 01 01")) == 1, "shift up pressed")
        #expect(r.openBikeControl(bytes("01 01 01")) == 0, "held")
        #expect(r.openBikeControl(bytes("01 01 00 02 01")) == -1, "up released, down pressed")
        #expect(r.openBikeControl(bytes("01 02 00 01 ff")) == 1, "an analog button all the way")
        #expect(r.openBikeControl(bytes("02 64 01")) == 0, "a status")
    }

    /// Nothing a controller sends can stop the app: lengths and paddle values as large as they go, and nonsense.
    @Test func malformedFramesAreIgnored() {
        var r = ShiftReader()
        let huge = varint(UInt64.max), justUnder = varint(UInt64(Int64.max))
        for type: UInt8 in [0x23, 0x37, 0x07, 0x15] {
            #expect(r.zwift(Data([type, 0x1A] + huge)) == 0)
            #expect(r.zwift(Data([type, 0x1A] + justUnder)) == 0)
        }
        _ = r.zwift(Data([0x07, 0x08, 0x00, 0x40] + huge))                                      // Play's paddle
        let inner: [UInt8] = [0x08, 0x01, 0x10] + huge
        _ = r.zwift(Data([0x23, 0x08] + varint(0xFFFF_FFFF) + [0x1A, UInt8(inner.count)] + inner))   // Ride's
        var seed: UInt64 = 42
        for _ in 0..<20_000 {
            var frame: [UInt8] = []
            for _ in 0..<20 {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                frame.append(UInt8(truncatingIfNeeded: seed >> 33))
            }
            frame[0] = [0x23, 0x37, 0x07][Int(frame[0]) % 3]
            _ = r.zwift(Data(frame))
        }
    }

    /// Bluetooth off and on: a shifter that was connected is one to connect again.
    @MainActor @Test func bluetoothGoingOffLeavesTheShiftersToReconnect() {
        let key = ShifterManager.savedKey, kept = UserDefaults.standard.stringArray(forKey: key)
        defer { UserDefaults.standard.set(kept, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        let shifters = ShifterManager()
        let id = UUID().uuidString
        shifters.connect(.init(id: id, name: "Click", kind: .zwiftClick, onNetwork: false))
        shifters.bluetoothWentOff()
        #expect(shifters.connected[id] == .connecting)
        #expect(shifters.toReconnect == [id])
    }

    @Test func advertsSayWhichController() {
        #expect(ZwiftShifters.kind(manufacturerData: bytes("4a 09 09 01 02")) == .zwiftClick)
        #expect(ZwiftShifters.kind(manufacturerData: bytes("4a 09 03")) == .zwiftPlay)
        #expect(ZwiftShifters.kind(manufacturerData: bytes("4a 09 08")) == .zwiftRide)
        #expect(ZwiftShifters.kind(manufacturerData: bytes("4a 09 0a"))?.mayBeLocked == true)
        #expect(ZwiftShifters.kind(manufacturerData: bytes("4c 00 09")) == nil, "another company's")
        #expect(ZwiftShifters.rideOn == bytes("52 69 64 65 4f 6e"))
    }
}
