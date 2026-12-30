import XCTest
@testable import BikarCore

/// What the heart-rate trace gives the ride summary: zones, drift and recovery (`HeartTrace`).
final class HeartTraceTests: XCTestCase {
    func testZonesGoByFractionsOfYourMaximum() {
        XCTAssertEqual(HeartTrace.zone(100, maxHR: 190), 1)
        XCTAssertEqual(HeartTrace.zone(114, maxHR: 190), 2, "60% exactly is zone 2")
        XCTAssertEqual(HeartTrace.zone(140, maxHR: 190), 3)
        XCTAssertEqual(HeartTrace.zone(160, maxHR: 190), 4)
        XCTAssertEqual(HeartTrace.zone(185, maxHR: 190), 5)
        XCTAssertEqual(HeartTrace.zone(210, maxHR: 190), 5)
        let heart: [Int?] = Array(repeating: 100, count: 60) + Array(repeating: nil, count: 30) + Array(repeating: 150, count: 120) + [0, 0]
        XCTAssertEqual(HeartTrace.zoneSeconds(heart, maxHR: 190), [60, 0, 120, 0, 0], "gaps and zeros aren't counted")
    }

    func testDriftComparesPowerPerBeatBetweenTheHalves() throws {
        // An hour at 200 W: heart rate 140 for the first half and 147 for the second is 5% fewer watts a beat... about 4.8%.
        let power = [Int](repeating: 200, count: 3600)
        let heart: [Int?] = (0..<3600).map { $0 < 1980 ? 140 : 147 }
        let drift = try XCTUnwrap(HeartTrace.drift(power: power, heart: heart))
        XCTAssertEqual(drift, (1 - 140.0 / 147.0) * 100, accuracy: 0.05)
        // Flat heart rate: none. The warm-up tenth is left out, so a low start doesn't read as drift.
        let flat: [Int?] = (0..<3600).map { $0 < 360 ? 100 : 140 }
        XCTAssertEqual(try XCTUnwrap(HeartTrace.drift(power: power, heart: flat)), 0, accuracy: 0.001)
        // Too little to go on.
        XCTAssertNil(HeartTrace.drift(power: [Int](repeating: 200, count: 900), heart: [Int?](repeating: 140, count: 900)))
        XCTAssertNil(HeartTrace.drift(power: power, heart: [Int?](repeating: nil, count: 3600)))
        XCTAssert(HeartTrace.isSteady(avgPower: 200, normalizedPower: 208))
        XCTAssertFalse(HeartTrace.isSteady(avgPower: 200, normalizedPower: 240), "intervals: drift would mean nothing")
        XCTAssertFalse(HeartTrace.isSteady(avgPower: 0, normalizedPower: 0))
    }

    func testRecoveryIsTheDropInTheMinuteAfterAnEffort() {
        let times = (1...600).map(Double.init)
        // Climbing to 170 by the end of the effort at 300 s, then falling a beat every two seconds.
        let heart: [Int?] = times.map { t in t <= 300 ? Int(120 + t / 6) : max(Int(170 - (t - 300) / 2), 110) }
        XCTAssertEqual(HeartTrace.recovery(times: times, heart: heart, end: 300), 30)
        XCTAssertEqual(HeartTrace.recovery(times: times, heart: heart, end: 300, after: 30), 15)
        XCTAssertNil(HeartTrace.recovery(times: times, heart: heart, end: 580), "the ride ended before the minute was up")
        XCTAssertNil(HeartTrace.recovery(times: times, heart: [Int?](repeating: nil, count: 600), end: 300))
        XCTAssertNil(HeartTrace.recovery(times: [], heart: [], end: 300))
    }
}
