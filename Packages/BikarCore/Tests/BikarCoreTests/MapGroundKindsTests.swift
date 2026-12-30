import Foundation
import XCTest
@testable import BikarCore

/// The ground in photographs by kind (theme.json's `ground.kinds`): read, held to their ranges, kept to the top level's
/// smooth ground, and laid over Bikar's own kind by kind.
final class MapGroundKindsTests: XCTestCase {
    private func read(_ json: String) -> (MapTheme?, [MapIssue]) {
        MapTheme.read(Data(json.utf8), textures: ["grass.png", "grass-n.png", "dry.png", "litter.png", "rock.png", "top.png"], routes: ["loop"])
    }

    func testTheKindsAreRead() throws {
        let (t, issues) = read(##"""
        {"ground":{"kinds":{
          "grass":{"pictures":[{"texture":"grass.png","normal":"grass-n.png","tile":1.6,"share":0.7},{"texture":"dry.png","tile":2.5,"share":0.3}],
                   "contrast":1.1,"patches":26,"tint":{"color":"#f2e4a6","amount":0.3}},
          "forest":{"texture":"litter.png","tile":2,"own":0.45},
          "rock":{"texture":"rock.png","from":40,"blend":6,"bump":1.5}}}}
        """##)
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        let k = try XCTUnwrap(t?.ground.kinds)
        XCTAssertFalse(k.none)
        XCTAssertEqual(k.looks.count, 3)
        let grass = try XCTUnwrap(k.looks[.grass])
        XCTAssertEqual(grass.pictures, [GroundKinds.Picture(texture: "grass.png", normal: "grass-n.png", tile: 1.6, share: 0.7),
                                        GroundKinds.Picture(texture: "dry.png", tile: 2.5, share: 0.3)])
        XCTAssertEqual(grass.contrast, 1.1)
        XCTAssertEqual(grass.patches, 26)
        XCTAssertEqual(grass.tint, 0xF2E4A6)
        XCTAssertEqual(grass.tintAmount, 0.3)
        // One picture's fields directly.
        let forest = try XCTUnwrap(k.looks[.forest])
        XCTAssertEqual(forest.pictures, [GroundKinds.Picture(texture: "litter.png", tile: 2)])
        XCTAssertEqual(forest.own, 0.45)
        XCTAssertNil(forest.tint)
        let rock = try XCTUnwrap(k.looks[.rock])
        XCTAssertEqual(rock.from, 40)
        XCTAssertEqual(rock.blend, 6)
        XCTAssertEqual(rock.bump, 1.5)
        // Every picture is a ground texture the theme names.
        for name in ["grass.png", "grass-n.png", "dry.png", "litter.png", "rock.png"] {
            XCTAssertTrue(t?.groundTextures.contains(name) ?? false, name)
            XCTAssertTrue(t?.textures.contains(name) ?? false, name)
        }
        // "none": the plain ground.
        XCTAssertEqual(read(#"{"ground":{"kinds":"none"}}"#).0?.ground.kinds, GroundKinds(none: true))
        XCTAssertNil(read(#"{"ground":{"texture":"grass.png"}}"#).0?.ground.kinds)
    }

    func testAMapsKindsReplaceBikarsKindByKind() {
        let base = GroundKinds(looks: [.grass: .init(pictures: [.init(texture: "base-grass.png")]),
                                       .sand: .init(pictures: [.init(texture: "base-sand.png")])])
        let map = GroundKinds(looks: [.grass: .init(pictures: [.init(texture: "grass.png")])])
        let both = map.over(base)
        XCTAssertEqual(both.looks[.grass]?.pictures.first?.texture, "grass.png")
        XCTAssertEqual(both.looks[.sand]?.pictures.first?.texture, "base-sand.png")
        XCTAssertTrue(GroundKinds(none: true).over(base).none)
        XCTAssertEqual(GroundKinds().over(base), base)
        XCTAssertEqual(GroundKinds().over(nil), GroundKinds())
    }

    /// Rock's picture for a sheer face: read, counted among its textures, and only rock's.
    func testASheerFaceHasAPictureOfItsOwn() throws {
        let t = read(#"{"ground":{"kinds":{"rock":{"texture":"rock.png","sheer":{"texture":"top.png","tile":8,"from":58}}}}}"#)
        let rock = try XCTUnwrap(t.0?.ground.kinds?.looks[.rock])
        XCTAssertEqual(rock.sheer?.texture, "top.png")
        XCTAssertEqual(rock.sheer?.tile, 8)
        XCTAssertEqual(rock.sheerFrom, 58)
        XCTAssertTrue(rock.textures.contains("top.png"))
        XCTAssertFalse(read(#"{"ground":{"kinds":{"grass":{"texture":"grass.png","sheer":{"texture":"top.png"}}}}}"#).1.isEmpty)
        XCTAssertNil(read(#"{"ground":{"kinds":{"rock":{"texture":"rock.png","sheer":{"tile":8}}}}}"#).0)
    }

    func testKindsOutOfRangeOrPlaceFailTheCheck() {
        for (json, phrase) in [
            (#"{"ground":{"kinds":"all"}}"#, "none"),
            (#"{"ground":{"kinds":[1]}}"#, "object of kinds"),
            (#"{"ground":{"kinds":{"grass":{"tile":2}}}}"#, "is needed"),
            (#"{"ground":{"kinds":{"grass":{"texture":"missing.png"}}}}"#, "isn't in textures/"),
            (#"{"ground":{"kinds":{"grass":{"pictures":[]}}}}"#, "1 to 3"),
            (#"{"ground":{"kinds":{"grass":{"pictures":[{"texture":"grass.png"},{"texture":"dry.png"},{"texture":"rock.png"},{"texture":"top.png"}]}}}}"#, "1 to 3"),
            (#"{"ground":{"kinds":{"grass":{"pictures":[{"texture":"grass.png","share":0}]}}}}"#, "share"),
            (#"{"ground":{"kinds":{"grass":{"texture":"grass.png","own":2}}}}"#, "outside"),
            (#"{"ground":{"kinds":{"grass":{"texture":"grass.png","tile":0.1}}}}"#, "outside"),
            (#"{"ground":{"kinds":{"rock":{"texture":"rock.png","from":95}}}}"#, "outside"),
            (#"{"ground":{"kinds":{"forest":{"texture":"litter.png","soften":0.5}}}}"#, "outside"),
            (#"{"ground":{"kinds":{"grass":{"texture":"grass.png","tint":{"amount":0.5}}}}}"#, "is needed"),
            (#"{"ground":{"texture":"top.png","kinds":{"grass":{"texture":"grass.png"}}}}"#, "texture, layers or blocks"),
            (#"{"ground":{"layers":[{"texture":"top.png"}],"kinds":{"grass":{"texture":"grass.png"}}}}"#, "texture, layers or blocks"),
            (#"{"zones":[{"route":"loop","from":0.2,"to":0.4,"ground":{"kinds":{"grass":{"texture":"grass.png"}}}}]}"#, "whole map's"),
        ] {
            let (t, issues) = read(json)
            XCTAssertNil(t, json)
            XCTAssertTrue(issues.contains { $0.isError && "\($0)".contains(phrase) }, "\(json): \(issues)")
        }
        // An unknown kind, or an unknown field in one, is a warning, as anywhere in the theme; "none" with a texture of
        // the map's own is fine (it says the same).
        for (json, word) in [(#"{"ground":{"kinds":{"lava":{"texture":"grass.png"}}}}"#, "lava"),
                             (#"{"ground":{"kinds":{"grass":{"texture":"grass.png","shine":1}}}}"#, "shine")] {
            let (t, issues) = read(json)
            XCTAssertNotNil(t, json)
            XCTAssertTrue(issues.contains { !$0.isError && "\($0)".contains(word) }, "\(issues)")
        }
        XCTAssertNotNil(read(#"{"ground":{"texture":"top.png","kinds":"none"}}"#).0)
    }

    /// How soft a kind's broad copies are (`soften`): read, and sharp without it.
    func testAKindsBroadCopiesCanBeSoft() {
        let k = read(#"{"ground":{"kinds":{"forest":{"texture":"litter.png","soften":0.042},"grass":{"texture":"grass.png"}}}}"#).0?.ground.kinds
        XCTAssertEqual(k?.looks[.forest]?.soften, 0.042)
        XCTAssertEqual(k?.looks[.grass]?.soften, 0)
    }

    /// A kind's clumps and the shoulder's verge: read, held to their ranges, and nothing without them.
    func testClumpsAndTheVergeAreRead() throws {
        let k = read(#"{"ground":{"kinds":{"grass":{"texture":"grass.png","clumps":{"thin":[1.2,1.1,0.9]}},"shoulder":{"texture":"dry.png","verge":{"from":0.4,"to":1.5,"own":0.7,"grass":[0.7,0.9,0.6]}}}}}"#).0?.ground.kinds
        XCTAssertEqual(k?.looks[.grass]?.clumps, GroundKinds.Clumps(thin: [1.2, 1.1, 0.9], thick: [1, 1, 1]))
        XCTAssertNil(k?.looks[.grass]?.verge)
        let verge = try XCTUnwrap(k?.looks[.shoulder]?.verge)
        XCTAssertEqual([verge.from, verge.to, verge.own], [0.4, 1.5, 0.7])
        XCTAssertEqual(verge.grass, [0.7, 0.9, 0.6])
        for bad in [#""clumps":{"thin":[1,1]}"#, #""clumps":{"thick":[1,1,9]}"#, #""verge":{"from":2,"to":1}"#, #""verge":{"own":3}"#] {
            let (t, issues) = read("{\"ground\":{\"kinds\":{\"shoulder\":{\"texture\":\"dry.png\",\(bad)}}}}")
            XCTAssertNil(t, bad)
            XCTAssertTrue(issues.contains(where: \.isError), bad)
        }
        // Only a shoulder has a verge.
        XCTAssertTrue(read(#"{"ground":{"kinds":{"grass":{"texture":"grass.png","verge":{"own":1}}}}}"#).1.contains { !$0.isError })
    }

    /// Grass's sheep tracks: optional, within limits, and grass's only.
    func testSheepTracksAreRead() throws {
        let t = try XCTUnwrap(read(#"{"ground":{"kinds":{"grass":{"texture":"grass.png","tracks":{"every":2,"amount":0.4,"from":15,"to":35}}}}}"#).0?.ground.kinds?.looks[.grass]?.tracks)
        XCTAssertEqual([t.every, t.amount, t.from, t.to], [2, 0.4, 15, 35])
        XCTAssertNil(read(#"{"ground":{"kinds":{"grass":{"texture":"grass.png"}}}}"#).0?.ground.kinds?.looks[.grass]?.tracks)
        for bad in [#"{"every":0.1}"#, #"{"amount":2}"#, #"{"from":40,"to":30}"#] {
            let (theme, issues) = read("{\"ground\":{\"kinds\":{\"grass\":{\"texture\":\"grass.png\",\"tracks\":\(bad)}}}}")
            XCTAssertNil(theme, bad)
            XCTAssertTrue(issues.contains(where: \.isError), bad)
        }
        XCTAssertTrue(read(#"{"ground":{"kinds":{"shoulder":{"texture":"dry.png","tracks":{"every":2}}}}}"#).1.contains { !$0.isError })
    }

    /// Mars's own rock and soil (`mars`): read as the kinds are, over the base's one by one, their pictures counted.
    func testMarsHasLooksOfItsOwn() throws {
        let t = read(#"{"ground":{"kinds":{"mars":{"rock":{"texture":"litter.png","tile":3,"own":0.15},"grass":{"texture":"grass.png"}}}}}"#)
        let k = try XCTUnwrap(t.0?.ground.kinds)
        XCTAssertTrue(k.looks.isEmpty)
        XCTAssertEqual(k.mars[.rock]?.own, 0.15)
        XCTAssertNil(k.mars[.grass], "Mars has only rock and soil of its own")
        XCTAssertEqual(k.textures, ["litter.png"])
        let base = GroundKinds(mars: [.rock: .init(pictures: [.init(texture: "a.png")]), .soil: .init(pictures: [.init(texture: "b.png")])])
        XCTAssertEqual(k.over(base).mars[.rock], k.mars[.rock])
        XCTAssertEqual(k.over(base).mars[.soil], base.mars[.soil])
    }
}
