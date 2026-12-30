import Foundation
import Testing
@testable import BikarTrainers

struct FTMSTests {
    @Test func indoorBikeDataWithSpeedCadencePower() {
        // flags 0x0044: speed present (bit 0 clear), cadence (bit 2), power (bit 6)
        let d = Data([0x44, 0x00, 0xB8, 0x0B, 0xB4, 0x00, 0xFA, 0x00])
        let out = FTMS.parseIndoorBikeData(d)
        #expect(out?.speedKph == 30)
        #expect(out?.cadence == 90)
        #expect(out?.power == 250)
    }

    @Test func indoorBikeDataMoreDataFlagSkipsSpeed() {
        // flags 0x0041: more data (no speed) + power
        let d = Data([0x41, 0x00, 0x2C, 0x01])
        let out = FTMS.parseIndoorBikeData(d)
        #expect(out?.speedKph == nil)
        #expect(out?.power == 300)
    }

    @Test func indoorBikeDataAllFieldsToHeartRate() {
        // speed, avg speed, cadence, avg cadence, distance, resistance, power, avg power, energy, HR
        var bytes: [UInt8] = [0xFE, 0x03]
        bytes += [0x10, 0x27]           // speed 100.00
        bytes += [0x00, 0x00]           // avg speed
        bytes += [0xAA, 0x00]           // cadence 85
        bytes += [0x00, 0x00]           // avg cadence
        bytes += [0x10, 0x27, 0x00]     // distance 10000
        bytes += [0x05, 0x00]           // resistance
        bytes += [0xC8, 0x00]           // power 200
        bytes += [0x00, 0x00]           // avg power
        bytes += [0, 0, 0, 0, 0]        // energy
        bytes += [0x8C]                 // HR 140
        let out = FTMS.parseIndoorBikeData(Data(bytes))
        #expect(out?.cadence == 85)
        #expect(out?.distance == 10000)
        #expect(out?.power == 200)
        #expect(out?.heartRate == 140)
    }

    @Test func truncatedPacketKeepsWhatItHas() {
        let out = FTMS.parseIndoorBikeData(Data([0x44, 0x00, 0xB8, 0x0B, 0xB4]))
        #expect(out?.speedKph == 30)
        #expect(out?.power == nil)
    }

    @Test func commands() {
        #expect(FTMS.setTargetPower(250) == Data([0x05, 0xFA, 0x00]))
        #expect(FTMS.setTargetPower(1000) == Data([0x05, 0xE8, 0x03]))
        #expect(FTMS.requestControl == Data([0x00]))
        #expect(FTMS.parseControlResponse(Data([0x80, 0x05, 0x01])) == .init(requestOp: 0x05, result: 0x01))
        #expect(FTMS.parseControlResponse(Data([0x05, 0x01])) == nil)
    }

    @Test func statusTargetChanged() {
        #expect(FTMS.parseStatus(Data([0x08, 0x2C, 0x01])) == .targetPowerChanged(300))
        #expect(FTMS.parseStatus(Data([0xFF])) == .controlLost)
    }

    @Test func heartRate() {
        #expect(FTMS.parseHeartRate(Data([0x00, 0x8C])) == 140)
        #expect(FTMS.parseHeartRate(Data([0x01, 0x2C, 0x01])) == 300)
    }

    @Test func cyclingPowerCadenceFromCrankRevs() {
        var crank = FTMS.CrankState()
        // flags 0x20: crank revolution data present
        _ = FTMS.parseCyclingPower(Data([0x20, 0x00, 0xC8, 0x00, 0x0A, 0x00, 0x00, 0x04]), crank: &crank, now: 0)
        // +1.5 revs worth: 3 revs in 2 s (2048 ticks) = 90 rpm
        let out = FTMS.parseCyclingPower(Data([0x20, 0x00, 0xC8, 0x00, 0x0D, 0x00, 0x00, 0x0C]), crank: &crank, now: 2)
        #expect(out?.power == 200)
        #expect(abs((out?.cadence ?? 0) - 90) < 0.01)
    }
}
