import Foundation
import XCTest
@testable import BikarCore

/// A map's viewpoints and picnic spots (`viewpoints.json`, AGENTS.md): read strictly, as a map from anyone is.
final class RoadsideBoardsTests: XCTestCase {
    func testAMapsBoardsRead() throws {
        let json = """
        { "viewpoints": { "coast": { "model": "viewpoint", "names": ["The Point", "Old Harbour"] } },
          "picnics": { "forest": { "model": "base:picnic", "names": ["Lake Trail", "The Mill"] } } }
        """
        let b = try RoadsideBoards.read(Data(json.utf8))
        XCTAssertEqual(b.viewpoints[.coast], RoadsideBoards.Board(model: "viewpoint", names: ["The Point", "Old Harbour"]))
        XCTAssertEqual(b.picnics[.forest]?.model, "base:picnic")
        XCTAssertNil(b.viewpoints[.forest])
        XCTAssertEqual(try RoadsideBoards.read(Data("{}".utf8)), RoadsideBoards())
    }

    func testWhatsWrongIsSaid() {
        let bad: [(String, String)] = [
            (#"{ "viewpoints": { "seaside": { "model": "v", "names": ["A", "B"] } } }"#, "viewpoints.seaside"),
            (#"{ "viewpoints": { "coast": { "model": "v", "names": ["A"] } } }"#, "viewpoints.coast.names"),
            (#"{ "viewpoints": { "coast": { "model": "V!", "names": ["A", "B"] } } }"#, "viewpoints.coast.model"),
            (#"{ "viewpoints": { "coast": { "model": "v", "names": ["A", "http://x.example"] } } }"#, "viewpoints.coast.names[1]"),
            (#"{ "viewpoints": { "coast": { "model": "v", "names": ["A", "B"], "size": 2 } } }"#, "viewpoints.coast.size"),
            (#"{ "lookouts": {} }"#, "lookouts"),
        ]
        for (json, path) in bad {
            XCTAssertThrowsError(try RoadsideBoards.read(Data(json.utf8)), json) { e in
                XCTAssertEqual((e as? MapDecodeError)?.path, path, json)
            }
        }
    }

    /// Bikar's own Velora: a viewpoint by the coast, in the forest and in the mountains, and a picnic spot in the forest.
    func testTheIslandsBoards() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let b = try RoadsideBoards.read(Data(contentsOf: root.appendingPathComponent("Content/Maps/velora/viewpoints.json")))
        XCTAssertEqual(Set(b.viewpoints.keys), [.coast, .forest, .alpine])
        XCTAssertEqual(Set(b.picnics.keys), [.forest])
        XCTAssertTrue(b.viewpoints.values.allSatisfy { $0.model == "viewpoint" && $0.names.count == 2 })
    }
}
