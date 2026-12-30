import XCTest
import BikarCore
@testable import BikarUI

/// The home screen's layouts by the window's size, and the line on the start button that says what it starts.
final class HomeLayoutTests: XCTestCase {
    func testAnIPhoneOnItsSideGetsTheTwoColumns() {
        XCTAssertFalse(Room.isWide(CGSize(width: 393, height: 759)), "an iPhone upright: one column")
        XCTAssertTrue(Room.isWide(CGSize(width: 734, height: 372)), "on its side, less the notch's margins: two")
        XCTAssertTrue(Room.isShort(CGSize(width: 734, height: 372)))
        XCTAssertFalse(Room.isWide(CGSize(width: 744, height: 1089)), "an iPad mini upright: one")
        XCTAssertTrue(Room.isWide(CGSize(width: 834, height: 1150)))
        XCTAssertFalse(Room.isShort(CGSize(width: 1133, height: 700)), "an iPad on its side isn't short")
        XCTAssertTrue(Room.oneHeaderRow(CGSize(width: 734, height: 372)))
        XCTAssertFalse(Room.oneHeaderRow(CGSize(width: 834, height: 1150)), "the switch gets a row of its own on an iPad upright")
        XCTAssertTrue(Room.oneHeaderRow(CGSize(width: 1194, height: 790)))
        // Both columns have room for their cards on the narrowest.
        XCTAssertGreaterThan(734 - Room.sideColumn(734), 340)
        XCTAssertLessThan(Room.mapHeight(372), 372 / 2)
    }

    func testTheStartButtonSaysWhatItStarts() throws {
        let course = try XCTUnwrap(MapLibrary.find("lakeside"))
        let name = course.name.uppercased()
        var plan = SoloPlan()
        plan.mode = .justRide
        plan.rideMinutes = 30
        XCTAssertEqual(plan.startLine(on: course), "JUST RIDE · 30 MIN · \(name)")
        plan.mode = .race
        plan.raceLaps = 3
        XCTAssertEqual(plan.startLine(on: course), "RACE · 3 LAPS · \(name)")
        plan.raceLaps = 1
        XCTAssertEqual(plan.startLine(on: course), "RACE · 1 LAP · \(name)")
        plan.mode = .workout
        XCTAssertEqual(plan.startLine(on: course), "WORKOUT · \(plan.chosenWorkout.title.uppercased()) · \(name)")
    }
}
