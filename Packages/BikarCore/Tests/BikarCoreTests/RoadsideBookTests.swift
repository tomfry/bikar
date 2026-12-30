import Foundation
import XCTest
@testable import BikarCore

/// roadside.json (AGENTS.md, "roadside.json: scenes along every road"): read strictly, and Bikar's island's own reads
/// with every scene it names in its folder.
final class RoadsideBookTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testAVariantCanBeForOneSideOfTheRoad() throws {
        func book(_ side: String) throws -> RoadsideBook {
            try RoadsideBook.read(Data("""
            { "scenes": { "board": { "radius": 5, "setback": [3, 5], "rise": 1.6, "step": 1.6,
                "variants": [ { "side": "\(side)", "scenes": ["board-right"] }, { "scenes": ["board"] } ] } } }
            """.utf8))
        }
        let board = try XCTUnwrap(book("right").scenes["board"])
        XCTAssertEqual(board.variant(flavour: "other", biome: .grid, snowy: false, side: 1)?.scenes, ["board-right"])
        XCTAssertEqual(board.variant(flavour: "other", biome: .grid, snowy: false, side: -1)?.scenes, ["board"])
        XCTAssertThrowsError(try book("middle"))
    }

    func testTheIslandsBookReadsWithItsScenes() throws {
        let folder = Self.root.appendingPathComponent("Content/Maps/velora")
        let data = try Data(contentsOf: folder.appendingPathComponent("roadside.json"))
        let book = try RoadsideBook.read(data)
        XCTAssertGreaterThan(book.scenes.count, 50)
        XCTAssertEqual(book.junctions, "fingerpost")
        for paddock in ["horses", "cow-pasture", "cows-meadow", "cows-alpine", "sheep-fold", "flock-hillside", "hay-cart"] {
            XCTAssertEqual(book.scenes[paddock]?.open, true, "\(paddock) isn't in a wood")
        }
        XCTAssertEqual(book.scenes["deer-glade"]?.open, false)
        XCTAssertNotNil(book.deck(biome: .village, flavour: "alpine", snowy: false)?.big.first { $0.0 == "hay-barn" })
        XCTAssertNil(book.deck(biome: .village, flavour: "temperate", snowy: false)?.big.first { $0.0 == "hay-barn" })
        XCTAssertEqual(book.deck(biome: .alpine, flavour: "alpine", snowy: true)?.big.first?.0, "avalanche-fences")
        // (Nor on green turf, where there's nothing to hold back.)
        XCTAssertNil(book.deck(biome: .alpine, flavour: "alpine", snowy: false)?.big.first { $0.0 == "avalanche-fences" })
        XCTAssertEqual(book.deck(biome: .snow, flavour: "alpine", snowy: true)?.small.first?.0, "way-sign")
        XCTAssertNil(book.deck(biome: .city, flavour: "other", snowy: false))
        XCTAssertEqual(book.scenes["shrine"]?.variant(flavour: "temperate", biome: .alpine, snowy: false)?.scenes, ["shrine-alpine"])
        XCTAssertEqual(book.scenes["shrine"]?.variant(flavour: "mediterranean", biome: .coast, snowy: false)?.scenes, ["shrine"])
        XCTAssertEqual(book.scenes["summit"]?.variant(flavour: "alpine", biome: .snow, snowy: true)?.scenes, ["summit-snow"])
        XCTAssertNotNil(book.scenes["fingerpost"]?.variant(flavour: "other", biome: .grid, snowy: false)?.arms)
        // Every scene it names is in the folder, and the map check is happy with it.
        let scenes = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("scenes").path)) ?? [])
            .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) })
        // (Until SceneBake has written the island's scene files, only the book itself is checked.)
        guard !scenes.isDisjoint(with: book.sceneFiles) else { return }
        let check = RoadsideBook.check(data, scenes: scenes)
        XCTAssertEqual(check.issues.map(\.description), [], "every scene roadside.json names is in scenes/")
        XCTAssertLessThanOrEqual(scenes.count, MapWadLimits.standard.scenes, "the island's scenes fit a map's limit")
    }

    func testASceneCanBeOneOfBikarsModels() throws {
        func json(_ s: String) -> Data { Data(#"{ "scenes": { "hut": { "radius": 3, "setback": [2, 4], "rise": 1, "step": 1, "variants": [ { "scenes": ["\#(s)", "a"] } ] } } }"#.utf8) }
        let (book, issues) = RoadsideBook.check(json("base:scene-well"), scenes: ["a"])
        XCTAssertEqual(issues.map(\.description), [])
        XCTAssertEqual(book?.sceneNames, ["base:scene-well", "a"])
        XCTAssertEqual(book?.sceneFiles, ["a"], "only a file's name needs a file")
        XCTAssertEqual(PropScene(model: "base:scene-well").pieces.map(\.model), ["base:scene-well"])
        for bad in ["base:", "base:Well", "other:well", "base:a:b"] {
            XCTAssertFalse(RoadsideBook.check(json(bad), scenes: ["a"]).issues.isEmpty, bad)
        }
    }

    func testItsReadStrictly() {
        func issues(_ json: String) -> [String] { RoadsideBook.check(Data(json.utf8), scenes: ["a"]).issues.map(\.description) }
        let ok = #"{ "scenes": { "hut": { "radius": 3, "setback": [2, 4], "rise": 1, "step": 1, "variants": [ { "scenes": ["a"] } ] } } }"#
        XCTAssertEqual(issues(ok), [])
        XCTAssertFalse(issues(ok.replacingOccurrences(of: "\"rise\"", with: "\"rize\"")).isEmpty, "an unknown field")
        XCTAssertFalse(issues(ok.replacingOccurrences(of: "\"step\": 1", with: "\"step\": 1, \"side\": \"left\"")).isEmpty, "a side that isn't one")
        XCTAssertFalse(issues(ok.replacingOccurrences(of: "[\"a\"]", with: "[\"b\"]")).isEmpty, "a scene that isn't in scenes/")
        XCTAssertFalse(issues(ok.replacingOccurrences(of: "} } }", with: "} }, \"decks\": [ { \"biome\": [\"village\"], \"big\": [[\"barn\", 2]] } ] }")).isEmpty,
                       "a deck dealing a kind that isn't there")
        XCTAssertFalse(issues(ok.replacingOccurrences(of: "[2, 4]", with: "[4, 2]")).isEmpty, "a setback the wrong way round")
        XCTAssertFalse(issues(ok.replacingOccurrences(of: "} } }", with: "} }, \"junctions\": \"barn\" }")).isEmpty, "a junction kind that isn't there")
    }
}
