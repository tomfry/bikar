import Foundation
import XCTest
@testable import BikarCore

/// The ground drawn in photographs by steepness (theme.json's `ground.layers`): read, held to their ranges and their
/// order, and kept to the top level's smooth ground.
final class MapGroundLayersTests: XCTestCase {
    private func read(_ json: String) -> (MapTheme?, [MapIssue]) {
        MapTheme.read(Data(json.utf8), textures: ["grass.png", "grass-n.png", "scree.png", "rock.png", "rock-n.png", "top.png"], routes: ["loop"])
    }

    func testTheLayersAreRead() throws {
        let (t, issues) = read(##"""
        {"ground":{"layers":[
          {"texture":"grass.png","normal":"grass-n.png","tile":2.2,"contrast":0.9},
          {"texture":"scree.png","tile":2.5,"from":30,"blend":4,"own":true},
          {"texture":"rock.png","normal":"rock-n.png","tile":7,"from":42,"own":true,"color":"#b9b4aa","bump":1.5}]}}
        """##)
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        let l = try XCTUnwrap(t?.ground.layers)
        XCTAssertEqual(l.count, 3)
        XCTAssertEqual(l[0], GroundLayer(texture: "grass.png", normal: "grass-n.png", tile: 2.2, contrast: 0.9))
        XCTAssertEqual(l[1].from, 30)
        XCTAssertEqual(l[1].blend, 4)
        XCTAssertTrue(l[1].own)
        XCTAssertNil(l[1].normal)
        XCTAssertEqual(l[2].color, 0xB9B4AA)
        XCTAssertEqual(l[2].bump, 1.5)
        XCTAssertEqual(l[2].blend, 5)
        // Every layer's pictures are ground textures (they may be 2048 px) the theme names.
        for name in ["grass.png", "grass-n.png", "scree.png", "rock.png", "rock-n.png"] {
            XCTAssertTrue(t?.groundTextures.contains(name) ?? false, name)
            XCTAssertTrue(t?.textures.contains(name) ?? false, name)
        }
        // Without layers, none.
        XCTAssertNil(read(#"{"ground":{"texture":"grass.png"}}"#).0?.ground.layers)
    }

    func testLayersOutOfRangeOrOrderOrPlaceFailTheCheck() {
        for (json, phrase) in [
            (#"{"ground":{"layers":[]}}"#, "1 to 3"),
            (#"{"ground":{"layers":[{"texture":"grass.png"},{"texture":"scree.png","from":20},{"texture":"rock.png","from":30},{"texture":"rock.png","from":40}]}}"#, "1 to 3"),
            (#"{"ground":{"layers":[{"tile":2}]}}"#, "is needed"),
            (#"{"ground":{"layers":[{"texture":"missing.png"}]}}"#, "isn't in textures/"),
            (#"{"ground":{"layers":[{"texture":"grass.png","from":10}]}}"#, "no from"),
            (#"{"ground":{"layers":[{"texture":"grass.png"},{"texture":"rock.png"}]}}"#, "is needed"),
            (#"{"ground":{"layers":[{"texture":"grass.png"},{"texture":"scree.png","from":40},{"texture":"rock.png","from":30}]}}"#, "steeper"),
            (#"{"ground":{"layers":[{"texture":"grass.png"},{"texture":"rock.png","from":95}]}}"#, "outside"),
            (##"{"ground":{"layers":[{"texture":"grass.png","color":"#ffffff"}]}}"##, "own"),
            (#"{"ground":{"layers":[{"texture":"grass.png","bump":5}]}}"#, "outside"),
            (#"{"ground":{"blocks":{"size":4},"layers":[{"texture":"grass.png"}]}}"#, "blocks"),
            (#"{"zones":[{"route":"loop","from":0.2,"to":0.4,"ground":{"layers":[{"texture":"grass.png"}]}}]}"#, "whole map's"),
        ] {
            let (t, issues) = read(json)
            XCTAssertNil(t, json)
            XCTAssertTrue(issues.contains { $0.isError && "\($0)".contains(phrase) }, "\(json): \(issues)")
        }
        // An unknown field in a layer is a warning, as anywhere in the theme.
        let (t, issues) = read(#"{"ground":{"layers":[{"texture":"grass.png","shine":1}]}}"#)
        XCTAssertNotNil(t)
        XCTAssertTrue(issues.contains { !$0.isError && "\($0)".contains("shine") }, "\(issues)")
    }
}
