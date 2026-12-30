import XCTest
@testable import BikarCore

/// Virtual gears: 22 of them, evenly spaced; the target follows the gear, the cadence and the road; a trainer's own
/// shifters read as up or down.
final class GearTests: XCTestCase {
    func testTwentyTwoEvenGears() {
        let d = VirtualGears.development
        XCTAssertEqual(d.count, 22)
        XCTAssertEqual(d.first!, 2.1, accuracy: 0.01)
        XCTAssertEqual(d.last!, 9.9, accuracy: 0.01)
        for i in 1..<d.count { XCTAssertEqual(d[i] / d[i - 1], 1.0766, accuracy: 0.001, "even steps, like a cassette") }
        var g = VirtualGears()
        XCTAssertEqual(g.gear, VirtualGears.start)
        for _ in 0..<40 { g.up() }
        XCTAssertEqual(g.gear, 22)
        XCTAssertTrue(g.isHardest)
        g.shift(-30)
        XCTAssertEqual(g.gear, 1)
        XCTAssertTrue(g.isEasiest)
    }

    func testTheTargetIsWhatTheGearsSpeedTakes() {
        var g = VirtualGears()
        g.gear = 14
        let flat = g.target(cadence: 90, grade: 0, mass: 80)
        // Gear 14 at 90 rpm: about 30 km/h on the flat, which takes 110–260 W (about 140 for 80 kg in this physics).
        XCTAssertEqual(g.speed(cadence: 90) * 3.6, 30.5, accuracy: 1.5)
        XCTAssertTrue((110...260).contains(flat), "\(flat) W")
        XCTAssertGreaterThan(g.target(cadence: 100, grade: 0, mass: 80), flat, "spin faster, more watts")
        XCTAssertGreaterThan(g.target(cadence: 90, grade: 6, mass: 80), flat * 2, "uphill, much more")
        XCTAssertLessThan(g.target(cadence: 90, grade: 0, mass: 80, drag: 0.7), flat, "less in the draft")
        var up = g
        up.up()
        XCTAssertGreaterThan(up.target(cadence: 90, grade: 0, mass: 80), flat, "a harder gear asks for more")
        XCTAssertEqual(g.target(cadence: 0, grade: 0, mass: 80), 30, "stopped: the floor, never slack")
        XCTAssertEqual(g.target(cadence: 90, grade: -10, mass: 80), 30, "steep downhill: the floor")
        g.gear = 22
        XCTAssertEqual(g.target(cadence: 130, grade: 15, mass: 90), 1500, "the ceiling")
    }

    func testABikesShiftersReadAsUpOrDown() {
        XCTAssertEqual(VirtualGears.direction(from: 200, to: 210), 1)
        XCTAssertEqual(VirtualGears.direction(from: 200, to: 190), -1)
        XCTAssertNil(VirtualGears.direction(from: 200, to: 203), "a wobble isn't a shift")
    }
}

/// ERG and a stopped rider: no winding up while the legs are still, and an easy start again.
final class ErgStartGuardTests: XCTestCase {
    func testStoppingAndStartingAgain() {
        var g = ErgStartGuard()
        XCTAssertEqual(g.watts(220, cadence: 90, now: 0), 220, "riding: the target")
        XCTAssertEqual(g.watts(220, cadence: 10, now: 0.5), 220, "a moment's dip isn't a stop")
        XCTAssertEqual(g.watts(220, cadence: 0, now: 1.6), ErgStartGuard.rest, "stopped: almost nothing")
        XCTAssertTrue(g.stopped)
        XCTAssertEqual(g.watts(220, cadence: 0, now: 30), ErgStartGuard.rest, "and it stays easy however long you stop")
        let first = g.watts(220, cadence: 60, now: 31)
        XCTAssertEqual(first, ErgStartGuard.rest, "pedalling again starts easy")
        let mid = g.watts(220, cadence: 80, now: 34)
        XCTAssertTrue((100...160).contains(mid), "and comes back over a few seconds: \(mid)")
        XCTAssertEqual(g.watts(220, cadence: 85, now: 37.1), 220, "then the full target")
        XCTAssertEqual(g.watts(30, cadence: 0, now: 40), 30, "never more than the target")
    }

    /// A Wattbike's cadence can drop out mid-ride with the rider still pushing 180 W: with the watts still there, it
    /// isn't a stop, and the guard mustn't ease it to 40 W.
    func testACadenceDropOutUnderPowerIsNotAStop() {
        var g = ErgStartGuard()
        XCTAssertEqual(g.watts(182, cadence: 88, power: 180, now: 0), 182)
        XCTAssertEqual(g.watts(182, cadence: 0, power: 178, now: 0.5), 182)
        XCTAssertEqual(g.watts(182, cadence: 0, power: 176, now: 2.5), 182, "no cadence, but the watts are there: riding")
        XCTAssertFalse(g.stopped)
        // Stopping for real: the cadence and the watts both go.
        XCTAssertEqual(g.watts(182, cadence: 0, power: 12, now: 3), 182)
        XCTAssertEqual(g.watts(182, cadence: 0, power: 0, now: 4.2), ErgStartGuard.rest, "stopped: almost nothing")
    }

    /// ERG beginning with the legs still is easy from the first moment, and comes back as after a stop.
    func testRestingFromTheStart() {
        var g = ErgStartGuard()
        g.rest()
        XCTAssertEqual(g.watts(250, cadence: 0, power: 0, now: 0), ErgStartGuard.rest)
        XCTAssertEqual(g.watts(250, cadence: 0, power: 0, now: 500), ErgStartGuard.rest)
        XCTAssertEqual(g.watts(250, cadence: 60, power: 30, now: 501), ErgStartGuard.rest)
        XCTAssertEqual(g.watts(250, cadence: 80, power: 200, now: 507.1), 250)
    }

    /// No cadence for two minutes, and watts for three seconds: the sensor's dead, and the watts speak for the rider.
    /// Neither on its own is enough.
    func testWattsAloneOnlyOnceTheCadenceIsDead() {
        var g = ErgStartGuard()
        XCTAssertEqual(g.watts(250, cadence: 90, power: 250, now: 0), 250)
        for t in 1...119 { _ = g.watts(250, cadence: 0, power: t < 5 ? 0 : 45, now: Double(t)) }
        XCTAssertTrue(g.stopped, "45 W with no cadence may be the wheel running down")
        _ = g.watts(250, cadence: 0, power: 0, now: 200)
        _ = g.watts(250, cadence: 0, power: 45, now: 201)
        XCTAssertEqual(g.watts(250, cadence: 0, power: 45, now: 203), ErgStartGuard.rest, "two seconds of watts")
        XCTAssertEqual(g.watts(250, cadence: 0, power: 45, now: 204), ErgStartGuard.rest, "three: from easy")
        XCTAssertFalse(g.stopped)
        XCTAssertEqual(g.watts(250, cadence: 0, power: 60, now: 210.1), 250)
        _ = g.watts(250, cadence: 0, power: 0, now: 211)
        XCTAssertEqual(g.watts(250, cadence: 0, power: 0, now: 212.1), ErgStartGuard.rest, "and none is a stop")
    }
}
