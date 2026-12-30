import Foundation
import XCTest
@testable import BikarCore

/// A map built of blocks (theme.json's `ground.blocks`) and a map's own plants (theme.json's `plants`), as AGENTS.md
/// gives them: read, held to their ranges, and kept to the top level.
final class MapBlocksTests: XCTestCase {
    private func read(_ json: String, textures: Set<String> = ["top.png", "side.png"]) -> (MapTheme?, [MapIssue]) {
        MapTheme.read(Data(json.utf8), textures: textures, routes: ["loop"])
    }

    func testTheGroundsBlocksAreRead() throws {
        let (t, issues) = read(#"{"ground":{"texture":"top.png","tile":4,"blocks":{"size":4,"step":2,"side":"side.png","sideTile":2}}}"#)
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        let b = try XCTUnwrap(t?.ground.blocks)
        XCTAssertEqual(b.size, 4)
        XCTAssertEqual(b.step, 2)
        XCTAssertEqual(b.stepHeight, 2)
        XCTAssertEqual(b.side, "side.png")
        XCTAssertEqual(b.sideTile, 2)
        // The sides' texture is a ground texture (it may be 2048 px) and one the theme names.
        XCTAssertTrue(t?.groundTextures.contains("side.png") ?? false)
        XCTAssertTrue(t?.textures.contains("side.png") ?? false)

        // Without a step, a block is a cube: its step is its size.
        let (cube, _) = read(#"{"ground":{"blocks":{"size":6}}}"#)
        XCTAssertEqual(cube?.ground.blocks?.stepHeight, 6)
        XCTAssertNil(cube?.ground.blocks?.side)
        // And without blocks, the ground is smooth.
        let (smooth, _) = read(#"{"ground":{"texture":"top.png"}}"#)
        XCTAssertNil(smooth?.ground.blocks)
    }

    /// How much of its fields' colours a map's turf takes: none unless it asks.
    func testTheFieldsOnBlocks() throws {
        XCTAssertEqual(read(#"{"ground":{"blocks":{"own":true}}}"#).0?.ground.blocks?.fields, 0)
        let (t, issues) = read(#"{"ground":{"blocks":{"own":true,"fields":0.8}}}"#)
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        XCTAssertEqual(t?.ground.blocks?.fields, 0.8)
        XCTAssertNil(read(#"{"ground":{"blocks":{"fields":2}}}"#).0)
    }

    /// Plants left at their models' size, and a square sun: off unless asked for; the sun's never a zone's.
    func testWholePlantsAndASquareSun() throws {
        let (plain, _) = read(#"{"sun":{"height":40},"ground":{"blocks":{"size":4}}}"#)
        XCTAssertEqual(plain?.ground.blocks?.whole, false)
        XCTAssertEqual(plain?.sun.square, false)
        let (t, issues) = read(#"{"sun":{"square":true},"ground":{"blocks":{"size":4,"whole":true}}}"#)
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        XCTAssertEqual(t?.ground.blocks?.whole, true)
        XCTAssertEqual(t?.sun.square, true)
        XCTAssertNil(read(#"{"zones":[{"route":"loop","from":0.2,"to":0.4,"sun":{"square":true}}]}"#).0)
    }

    func testBlocksOutOfRangeOrInAZoneFailTheCheck() {
        for (json, phrase) in [
            (#"{"ground":{"blocks":{"size":1}}}"#, "outside"),
            (#"{"ground":{"blocks":{"size":64}}}"#, "outside"),
            (#"{"ground":{"blocks":{"step":0.1}}}"#, "outside"),
            (#"{"ground":{"blocks":{"side":"missing.png"}}}"#, "isn't in textures/"),
            (#"{"zones":[{"route":"loop","from":0.2,"to":0.4,"ground":{"blocks":{"size":4}}}]}"#, "whole map's"),
        ] {
            let (t, issues) = read(json)
            XCTAssertNil(t, json)
            XCTAssertTrue(issues.contains { $0.isError && "\($0)".contains(phrase) }, "\(json): \(issues)")
        }
        // An unknown field in blocks is a warning, as anywhere in the theme.
        let (t, issues) = read(##"{"ground":{"blocks":{"size":4,"colour":"#ffffff"}}}"##)
        XCTAssertNotNil(t)
        XCTAssertTrue(issues.contains { !$0.isError && "\($0)".contains("colour") }, "\(issues)")
    }

    func testTheMapsOwnPlants() throws {
        let (t, issues) = read(#"{"plants":{"pine":"cube-pine","broadleaf-tree":"cube-oak","deer":"none","cactus":"none","palm-tree":"x"}}"#)
        let theme = try XCTUnwrap(t)
        XCTAssertEqual(theme.plants["pine"], .some("cube-pine"))
        XCTAssertEqual(theme.plants["broadleaf-tree"], .some("cube-oak"))
        // "none": nothing of that kind grows.
        XCTAssertEqual(theme.plants["deer"], .some(nil))
        // Kinds left out are Bikar's own.
        XCTAssertNil(theme.plants["birch"])
        XCTAssertEqual(theme.plantModels, ["cube-pine", "cube-oak"])
        // A kind Bikar hasn't got is a warning, and left out.
        XCTAssertNil(theme.plants["palm-tree"])
        XCTAssertTrue(issues.contains { !$0.isError && "\($0)".contains("palm-tree") }, "\(issues)")
        // Every kind is one of Bikar's own models.
        XCTAssertEqual(Set(MapTheme.Plants.kinds).count, MapTheme.Plants.kinds.count)

        // A model's name must be a name.
        let (bad, badIssues) = read(#"{"plants":{"pine":"Big Pine"}}"#)
        XCTAssertNil(bad)
        XCTAssertTrue(badIssues.contains { $0.isError }, "\(badIssues)")
    }

    // MARK: Kinds of block

    func testKindsOfBlockAreRead() throws {
        let textures: Set<String> = ["top.png", "side.png", "rock.png", "rock-side.png", "sand.png", "snow.png"]
        let (t, issues) = read(#"""
            {"ground":{"texture":"top.png","blocks":{"size":4,"side":"side.png","own":true,
              "stone":{"top":"rock.png","side":"rock-side.png","steep":0.4,"deep":6,"tile":4},
              "sand":{"top":"sand.png","above":3},
              "snow":{"top":"snow.png"}}}}
            """#, textures: textures)
        XCTAssertTrue(issues.isEmpty, "\(issues)")
        let b = try XCTUnwrap(t?.ground.blocks)
        XCTAssertTrue(b.own)
        XCTAssertEqual(b.stone, MapTheme.Blocks.Kind(top: "rock.png", side: "rock-side.png", tile: 4, steep: 0.4, deep: 6))
        XCTAssertEqual(b.sand?.top, "sand.png")
        XCTAssertNil(b.sand?.side, "a kind's sides take its top's texture unless it gives its own")
        XCTAssertEqual(b.sand?.above, 3)
        XCTAssertEqual(b.snow?.top, "snow.png")
        // Every kind's texture is a ground texture (it may be 2048 px) and one the theme names.
        XCTAssertTrue(t?.groundTextures.isSuperset(of: textures) ?? false)
        XCTAssertTrue(t?.textures.isSuperset(of: textures) ?? false)

        // Defaults: stone from a steepness of 0.5 and only on steep ground; sand up to 2 m over the water; own off.
        let (d, _) = read(#"{"ground":{"blocks":{"stone":{"top":"rock.png"},"sand":{"top":"sand.png"}}}}"#, textures: textures)
        XCTAssertEqual(d?.ground.blocks?.stone?.steep, 0.5)
        XCTAssertNil(d?.ground.blocks?.stone?.deep)
        XCTAssertEqual(d?.ground.blocks?.sand?.above, 2)
        XCTAssertEqual(d?.ground.blocks?.own, false)
        XCTAssertNil(d?.ground.blocks?.snow)

        // A kind needs its top's texture, and the texture must be the map's; values in range.
        for (json, phrase) in [
            (#"{"ground":{"blocks":{"stone":{"side":"rock.png"}}}}"#, "is needed"),
            (#"{"ground":{"blocks":{"sand":{"top":"beach.png"}}}}"#, "isn't in textures/"),
            (#"{"ground":{"blocks":{"stone":{"top":"rock.png","steep":2}}}}"#, "outside"),
            (#"{"ground":{"blocks":{"sand":{"top":"sand.png","above":50}}}}"#, "outside"),
        ] {
            let (x, issues) = read(json, textures: textures)
            XCTAssertNil(x, json)
            XCTAssertTrue(issues.contains { $0.isError && "\($0)".contains(phrase) }, "\(json): \(issues)")
        }
    }

    // MARK: A map file's lakes, and its plants' models

    func testAMapFilesSnowlineNeedsNoGrid() throws {
        var files = try MapWadTests.sample().files
        var v = try JSONValue.parse(files["map.json"]!)
        guard case .object(var o) = v, case .object(var world)? = o["world"] else { throw XCTSkip("no world") }
        world["terrain"] = .object(["snowline": .number(320)])
        o["world"] = .object(world)
        v = .object(o)
        files["map.json"] = v.prettyData
        let r = MapValidation.check(wad: MapWad(files: files))
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(r.wadDesigns.first?.snowline, 320)
        // Left out, it's nil: worked out from the roads.
        XCTAssertNil(MapValidation.check(wad: try MapWadTests.sample()).wadDesigns.first?.snowline)
    }

    private func wad(theme: String? = nil, lake: [String: JSONValue]? = nil, models: [String] = []) throws -> MapWad {
        var files = try MapWadTests.sample().files
        if let lake {
            var v = try JSONValue.parse(files["map.json"]!)
            guard case .object(var o) = v, case .object(var world)? = o["world"], case .object(let box)? = world["box"],
                  case .array(let origin)? = box["origin"], case .number(let size)? = box["size"],
                  case .number(let ox) = origin[0], case .number(let oy) = origin[1] else { throw XCTSkip("no box") }
            // A small square lake in a corner of the box, well off the road.
            let pts: [[Double]] = [[0.04, 0.04], [0.1, 0.04], [0.1, 0.1], [0.04, 0.1]]
            var l = lake
            l["name"] = .string("Test Mere")
            l["level"] = .number(0)
            l["points"] = .array(pts.map { .array([.number(ox + $0[0] * size), .number(oy + $0[1] * size)]) })
            world["terrain"] = .object(["lakes": .array([.object(l)])])
            o["world"] = .object(world)
            v = .object(o)
            files["map.json"] = v.prettyData
        }
        if let theme { files["theme.json"] = Data(theme.utf8) }
        for m in models { files["models/\(m).obj"] = Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".utf8) }
        return MapWad(files: files)
    }

    func testAMapFilesLakesKeepTheirBanks() throws {
        let r = MapValidation.check(wad: try wad(lake: ["bank": .number(14), "depth": .number(3), "shore": .string("#e8d8a0")]))
        let lake = try XCTUnwrap(r.wadDesigns.first?.lakes.first)
        XCTAssertEqual(lake.bank, 14)
        XCTAssertEqual(lake.depth, 3)
        XCTAssertEqual(lake.shore, 0xE8D8A0)
        // Left out, they're the defaults (nil: 8 m, 1.2 m, no band).
        let plain = try XCTUnwrap(MapValidation.check(wad: try wad(lake: [:])).wadDesigns.first?.lakes.first)
        XCTAssertNil(plain.bank)
        XCTAssertNil(plain.depth)
        XCTAssertNil(plain.shore)
    }

    func testThePlantsModelsMustBeTheMaps() throws {
        // A plant that names a model the map hasn't got fails the check.
        let missing = MapValidation.check(wad: try wad(theme: #"{"plants":{"pine":"block-pine"}}"#))
        XCTAssertFalse(missing.ok)
        XCTAssertTrue(missing.errors.contains { $0.path == "theme.json plants.pine" && $0.message.contains("block-pine") }, "\(missing.errors)")
        // With the model there it passes, and the plants count as placing it (no "nothing places these models").
        let there = MapValidation.check(wad: try wad(theme: #"{"plants":{"pine":"block-pine","deer":"none"}}"#, models: ["block-pine"]))
        XCTAssertTrue(there.ok, "\(there.errors)")
        XCTAssertFalse(there.warnings.contains { $0.path == "models" }, "\(there.warnings)")
    }

    /// A fence bent along the road (`bend`) with its copies further apart than a segment is long is a length, a gap, a
    /// length: the check says so. End to end (no `every`, or every as long as a segment) it says nothing.
    func testABentFenceWithGapsIsWarnedOf() throws {
        var files = try MapWadTests.sample().files
        // A segment 4 m long along z.
        files["models/fence.obj"] = Data("v -0.1 0 0\nv 0.1 0 0\nv 0 1.2 4\nf 1 2 3\n".utf8)
        func gaps(_ every: String) -> [MapIssue] {
            files["props.json"] = Data(#"{"props":[{"model":"fence","along":{"route":"loop","from":0,"to":1,"side":"left","offset":8,"bend":true\#(every)}}]}"#.utf8)
            return MapValidation.check(wad: MapWad(files: files)).warnings.filter { $0.path == "props.json props[0].along.every" }
        }
        let gapped = gaps(#","every":6"#)
        XCTAssertEqual(gapped.count, 1)
        XCTAssertTrue(gapped.first?.message.contains("2 m gap") == true, "\(gapped)")
        XCTAssertTrue(gaps("").isEmpty)
        XCTAssertTrue(gaps(#","every":4"#).isEmpty)
    }
}
