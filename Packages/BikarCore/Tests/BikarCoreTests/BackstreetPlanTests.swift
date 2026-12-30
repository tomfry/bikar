import Foundation
import XCTest
@testable import BikarCore

/// villages.json's `backstreets` (AGENTS.md, "Behind the roads"): the base's plans read, and what's wrong is refused.
final class BackstreetPlanTests: XCTestCase {
    private static let style = ##""styles": { "s": { "walls": [{ "material": "brick", "colours": ["#aa5533"] }], "roofs": [{ "material": "slate", "colours": ["#445566"] }], "flat": { "material": "screed", "colours": ["#888888"] }, "trim": ["#ffffff"], "forms": ["gable"], "pitch": [0.3, 0.4], "eaves": 0.3, "roof": "low" } }"##

    private func read(_ backstreets: String) throws -> [String: BackstreetPlan] {
        try VillageBook.read(Data("{ \(Self.style), \"backstreets\": \(backstreets) }".utf8)).backstreets
    }

    func testTheBasesPlansRead() throws {
        let book = try VillageBook.read(Data(contentsOf: BaseFolder.book("houses.json", in: VillageBookTests.resources)))
        XCTAssertEqual(Set(book.backstreets.keys), Set(BackstreetPlan.countries))
        let city = try XCTUnwrap(book.backstreets["city"]), blocks = try XCTUnwrap(city.blocks)
        XCTAssertNotNil(city.ground, "a town paints its own ground")
        XCTAssertGreaterThanOrEqual(blocks.clear, 40, "behind the roadside's own row, up to 33 m deep")
        XCTAssertTrue(blocks.edges.isEmpty)
        let grid = try XCTUnwrap(book.backstreets["grid"]), towers = try XCTUnwrap(grid.blocks)
        XCTAssertNil(grid.ground, "the grid country's floor is its own")
        XCTAssertFalse(towers.edges.isEmpty)
        XCTAssertLessThan(towers.share.upperBound, 0.7, "a sparse skyline, not a full city")
    }

    func testDefaults() throws {
        let plan = try XCTUnwrap(try read(##"{ "city": { "block": 90, "blocks": { "height": [8, 20], "colours": ["#aabbcc"] } } }"##)["city"])
        XCTAssertEqual(plan.street, 12)
        XCTAssertEqual(plan.parks, 0)
        XCTAssertNil(plan.ground)
        XCTAssertNil(plan.trees)
        XCTAssertEqual(plan.blocks?.tallest, 20)
        XCTAssertEqual(plan.blocks?.share, 1...1)
    }

    /// A street tree of the map's own has to be in its models/.
    func testTheTreesModelIsInTheMap() {
        let data = Data(##"{ \##(Self.style), "backstreets": { "city": { "block": 90, "trees": { "model": "plane" } } } }"##.utf8)
        XCTAssertEqual(VillageBook.check(data, scenes: [], models: ["plane"]).issues, [])
        XCTAssertEqual(VillageBook.check(data, scenes: [], models: []).issues.map(\.path), ["villages.json backstreets.city.trees.model"])
    }

    func testWhatsWrongIsRefused() {
        func refuses(_ json: String, _ path: String, line: UInt = #line) {
            XCTAssertThrowsError(try read(json), json, line: line) { e in
                let at = (e as? MapDecodeError)?.path ?? ""
                XCTAssertTrue(at.hasPrefix("backstreets." + path), "\(at)", line: line)
            }
        }
        refuses(##"{ "forest": { "block": 90 } }"##, "forest")
        refuses(##"{ "city": { "block": 10 } }"##, "city.block")
        refuses(##"{ "city": { "block": 50, "street": 30 } }"##, "city.street")
        refuses(##"{ "city": { "block": 90, "rows": 3 } }"##, "city.rows")
        refuses(##"{ "city": { "block": 90, "blocks": { "height": [20, 8], "colours": ["#aabbcc"] } } }"##, "city.blocks.height")
        refuses(##"{ "city": { "block": 90, "blocks": { "height": [8, 20], "tallest": 10, "colours": ["#aabbcc"] } } }"##, "city.blocks.tallest")
        refuses(##"{ "city": { "block": 90, "blocks": { "height": [8, 20], "colours": ["grey"] } } }"##, "city.blocks.colours")
        refuses(##"{ "city": { "block": 90, "trees": { "model": "Not A Model" } } }"##, "city.trees.model")
    }
}
