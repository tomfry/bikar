import Foundation
import XCTest
@testable import BikarCore

/// Copies that vary (AGENTS.md, props.json's `vary`), the crowds that use them, and the material looks and sway
/// weights the world's models carry (AGENTS.md, "Materials the game draws its own way").
final class ModelVaryTests: XCTestCase {
    func testVaryReadsAndDrawsTheSameEveryTime() throws {
        let json = try JSONValue.parse(Data(##"{"scale": [0.9, 1.1], "tint": {"clothes": ["#ff0000", "#00ff00"], "skin": ["#e8b030"]}}"##.utf8))
        let v = try ModelVary.read(json, at: "vary")
        XCTAssertEqual(v.scale, 0.9...1.1)
        XCTAssertEqual(v.tint["clothes"]?.count, 2)
        var a = SeededRNG(seed: 5), b = SeededRNG(seed: 5)
        for _ in 0..<50 {
            let x = v.draw(&a), y = v.draw(&b)
            XCTAssertEqual(x.scale, y.scale)
            XCTAssertEqual(x.tints, y.tints)
            XCTAssertTrue((0.9...1.1).contains(x.scale))
            XCTAssertEqual(x.tints["skin"], ModelMaterials.colour("#e8b030"))
        }
        // No vary: every copy as it is.
        var r = SeededRNG(seed: 1)
        XCTAssertEqual(ModelVary().draw(&r).scale, 1)
    }

    func testVaryRefusesWhatIsntAllowed() {
        for bad in [##"{"scale": [1.2, 0.8]}"##, ##"{"scale": [0, 1]}"##, ##"{"tint": {"stone": ["#ffffff"]}}"##,
                    ##"{"tint": {"paint": []}}"##, ##"{"tint": {"paint": ["red"]}}"##, ##"{"size": 2}"##] {
            XCTAssertThrowsError(try ModelVary.read(try JSONValue.parse(Data(bad.utf8)), at: "vary"), bad)
        }
    }

    /// The base's crowds.json, as the app ships it.
    func testTheBasesCrowdsRead() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/\(BaseFolder.name)/crowds.json")
        let book = try CrowdBook.read(Data(contentsOf: url))
        let mars = try XCTUnwrap(book.crowds["mars"])
        XCTAssertEqual(mars.models.count, 6)
        XCTAssertEqual(mars.flags, 0.22, accuracy: 1e-6)
        XCTAssertNotNil(mars.vary.scale)
        XCTAssertThrowsError(try CrowdBook.read(Data(##"{"crowds": {"mars": {"models": []}}}"##.utf8)))
    }

    /// Velora's crowds.json: Mars's crowd gathers round Jezero's base, and out on the climbs by their buggies.
    func testACrowdGathers() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/Maps/velora/crowds.json")
        let gather = try XCTUnwrap(CrowdBook.read(Data(contentsOf: url)).crowds["mars"]?.gather)
        XCTAssertEqual(gather.at, ["marsbase"])
        XCTAssertEqual(gather.within, 600)
        XCTAssertEqual(gather.watch, 180)
        XCTAssertEqual(gather.turnout, 0.35, accuracy: 1e-6)
        XCTAssertEqual(gather.parked, ["mars-buggy"])
        XCTAssertEqual(gather.groups, 2)
        XCTAssertEqual(gather.tints.count, 5)
        XCTAssertEqual(Set(gather.tints[0].keys), ["paint", "accent"])
        // Left out, `watch` is a third of `within` and there are two groups; out of range, it's refused.
        let plain = try CrowdBook.read(Data(##"{"crowds": {"mars": {"models": ["a"], "gather": {"at": ["base"], "within": 300}}}}"##.utf8))
        XCTAssertEqual(plain.crowds["mars"]?.gather?.watch, 100)
        XCTAssertEqual(plain.crowds["mars"]?.gather?.groups, 2)
        XCTAssertEqual(plain.crowds["mars"]?.gather?.turnout, 1)
        XCTAssertEqual(plain.crowds["mars"]?.gather?.parked, [])
        for bad in [#""at": []"#, #""at": ["base"], "within": 20"#, #""at": ["base"], "within": 300, "watch": 400"#,
                    #""at": ["base"], "groups": 5"#, #""at": ["base"], "spare": 1"#, #""at": ["base"], "tints": [{"paint": "red"}]"#,
                    #""at": ["base"], "tints": [{}]"#,
                    #""at": ["base"], "turnout": 1.5"#] {
            XCTAssertThrowsError(try CrowdBook.read(Data(#"{"crowds": {"mars": {"models": ["a"], "gather": {\#(bad)}}}}"#.utf8)), bad)
        }
    }

    /// The base's herds.json: Richmond Park's deer, by their numbers.
    func testTheBasesHerdsRead() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/\(BaseFolder.name)/herds.json")
        let deer = try XCTUnwrap(HerdBook.read(Data(contentsOf: url)).herds["deer"])
        XCTAssertEqual(deer.count, 7)
        XCTAssertEqual(deer.spread, 14)
        XCTAssertEqual(deer.vary.scale, 0.88...1.18)
        XCTAssertThrowsError(try HerdBook.read(Data(##"{"herds": {"deer": {"model": "deer", "count": 0, "spread": 14}}}"##.utf8)))
        XCTAssertThrowsError(try HerdBook.read(Data(##"{"herds": {"deer": {"model": "deer", "count": 3, "spread": 14, "legs": 4}}}"##.utf8)))
    }

    /// `vt u v w`: the third number is the corner's sway, written back as it was read.
    func testSwayWeightsRoundTrip() throws {
        let text = """
        v 0 0 0
        v 1 0 0
        v 0 2 0
        vt 0 0 0
        vt 0 0 0.25
        vt 0.5 0.5 1
        usemtl sway
        f 1/1 2/2 3/3
        """
        let m = try OBJModel.read(Data(text.utf8))
        let mesh = try XCTUnwrap(m.parts.first?.meshes.first)
        XCTAssertEqual(mesh.sway, [0, 0.25, 1])
        XCTAssertEqual(ModelMaterials.look(mesh.material), .sway)
        let back = try OBJModel.read(Data(OBJWriter.write(m).utf8))
        XCTAssertEqual(back.parts.first?.meshes.first?.sway, [0, 0.25, 1])
        XCTAssertThrowsError(try OBJModel.read(Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nvt 0 0 2\nf 1/1 2/1 3/1\n".utf8)))
    }

    func testMaterialLooksByName() {
        XCTAssertEqual(ModelMaterials.look("sway"), .sway)
        XCTAssertEqual(ModelMaterials.look("sway-crown"), .sway)
        XCTAssertEqual(ModelMaterials.look("leaves"), .leaves)
        XCTAssertEqual(ModelMaterials.look("swaying"), .plain)
        XCTAssertEqual(ModelMaterials.look("sway-"), .plain)
        XCTAssertEqual(ModelMaterials.look("stone"), .plain)
        XCTAssertEqual(ModelMaterials.look("plain"), .plain)
    }
}
