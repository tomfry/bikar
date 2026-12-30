import XCTest
@testable import BikarCore

/// Who you ride with and race by default: all twelve of Bikar's riders.
final class RideSetupTests: XCTestCase {
    func testTheDefaultFieldIsAllTwelveRiders() {
        let setup = RideSetup()
        XCTAssertEqual(setup.opponentIDs.count, 12)
        XCTAssertEqual(setup.opponentIDs, BotProfile.roster.map(\.id))
        XCTAssertEqual(Set(setup.opponentIDs).count, 12, "each rider once")
    }

    /// A setup saved on the old default (the four) is taken as never chosen, and gets everyone; one the rider chose keeps
    /// its riders, even the same four in another order, or fewer.
    func testASavedSetupOnTheOldDefaultGetsEveryone() throws {
        func decode(_ ids: [String]?) throws -> RideSetup {
            let json = ids.map { "{\"opponentIDs\": [\($0.map { "\"\($0)\"" }.joined(separator: ","))]}" } ?? "{}"
            return try JSONDecoder().decode(RideSetup.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try decode(["mara", "sven", "rocco", "camille"]).opponentIDs, RideSetup.everyone)
        XCTAssertEqual(try decode(nil).opponentIDs, RideSetup.everyone)
        XCTAssertEqual(try decode(["sven", "mara", "rocco", "camille"]).opponentIDs, ["sven", "mara", "rocco", "camille"])
        XCTAssertEqual(try decode(["mara"]).opponentIDs, ["mara"])
        XCTAssertEqual(try decode([]).opponentIDs, [])
    }
}
