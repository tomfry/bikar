import Foundation
#if canImport(simd)
import simd
#endif
import XCTest
@testable import BikarCore

/// A model's feet on the ground (`ModelGround`): the check warns about a model whose lowest point is well under its
/// origin or over it, wherever the map stands it on the ground, says where and by how much, and leaves be what the
/// ground is for (footings, buried rocks, broad plots let into a slope), what hangs on something (signs, banners, a
/// lamp under an arch), what has ground of its own (`stand`, `footing`, `drape`) and what isn't placed on the ground.
final class ModelGroundTests: XCTestCase {
    // MARK: Models

    /// A box from `lo` to `hi` in `material`, as an OBJ's lines: its eight corners and six faces, numbered from the
    /// vertices before it (`base`).
    static func box(_ lo: SIMD3<Float>, _ hi: SIMD3<Float>, material: String = "stone", base: Int = 0) -> String {
        var s = "usemtl \(material)\n"
        for z in [lo.z, hi.z] { for y in [lo.y, hi.y] { for x in [lo.x, hi.x] { s += "v \(x) \(y) \(z)\n" } } }
        let f = [[1, 3, 4, 2], [5, 6, 8, 7], [1, 2, 6, 5], [3, 7, 8, 4], [1, 5, 7, 3], [2, 4, 8, 6]]
        for q in f { s += "f " + q.map { String($0 + base) }.joined(separator: " ") + "\n" }
        return s
    }

    static func obj(_ text: String) -> Data { Data(text.utf8) }

    /// A hunched creature 1.9 m wide, 3.72 m from its lowest point to its top: its feet 1.22 m under its origin.
    static let sunkCreature = obj(box(SIMD3(-0.95, -1.22, -0.6), SIMD3(0.95, 2.5, 0.6)))
    /// The same creature standing on its origin, its arms modelled round their shoulders (each part's own origin, its
    /// pivot): in their own frames they reach 1.22 m below 0, but they hang from shoulders 1.78 m up.
    static let creatureWithArms = obj(box(SIMD3(-0.5, 0, -0.6), SIMD3(0.5, 2.5, 0.6))
        + "o arm-left\n# pivot -0.66 1.78 -0.08\n" + box(SIMD3(-0.15, -1.22, -0.15), SIMD3(0.15, 0, 0.15), material: "skin", base: 8)
        + "o arm-right\n# pivot 0.66 1.78 -0.08\n" + box(SIMD3(-0.15, -1.22, -0.15), SIMD3(0.15, 0, 0.15), material: "skin", base: 16))

    /// A map with the template's loop and these files beside it, checked.
    func check(_ extra: [String: String]) throws -> MapReport {
        var files = try MapTemplate.make(id: "feet-test").files
        for (path, text) in extra { files[path] = Data(text.utf8) }
        return MapValidation.check(wad: MapWad(files: files))
    }

    func groundWarnings(_ r: MapReport) -> [MapIssue] { r.issues.filter { ModelGround.model(of: $0) != nil } }

    func shape(_ data: Data) throws -> ModelGround.Shape { try XCTUnwrap(ModelGround.shape(try OBJModel.read(data))) }

    static let along = #"{ "props": [{ "model": "creature", "along": { "route": "loop", "from": 0, "to": 0.2, "every": 40, "offset": 7 } }] }"#

    // MARK: The warning

    func testASunkModelWarnsWhereItsPlacedAndByHowMuch() throws {
        let r = try check(["models/creature.obj": String(decoding: Self.sunkCreature, as: UTF8.self), "props.json": Self.along])
        XCTAssertEqual(r.errors, [])
        let w = groundWarnings(r)
        XCTAssertEqual(w.count, 1, "\(r.issues)")
        XCTAssertEqual(w.first?.path, "models/creature.obj")
        XCTAssertEqual(w.first?.message, "its lowest point is 1.22 m under its origin, so it stands 1.22 m into the ground wherever it's placed (props.json props[0]): put its feet at y 0")
        XCTAssertEqual(try XCTUnwrap(r.offGround["creature"]), -1.22, accuracy: 1e-5)
        XCTAssertEqual(w.first.flatMap(ModelGround.model(of:)), "creature")
    }

    func testPartsStandWhereTheirPivotsPutThem() throws {
        // The cinderhulk's case: its arms' vertices go 1.22 m below their own origins, but its feet are at y 0.
        let s = try shape(Self.creatureWithArms)
        XCTAssertEqual(s.lo.y, 0, accuracy: 1e-6)
        XCTAssertEqual(s.hi.y, 2.5, accuracy: 1e-6)
        XCTAssertNil(ModelGround.footing(s))
        let r = try check(["models/creature.obj": String(decoding: Self.creatureWithArms, as: UTF8.self), "props.json": Self.along])
        XCTAssertEqual(groundWarnings(r), [])
        XCTAssertEqual(r.offGround, [:])
    }

    func testAFloatingModelWarnsButPanelsAndHungThingsDont() throws {
        let crate = Self.box(SIMD3(-0.6, 0.4, -0.6), SIMD3(0.6, 1.6, 0.6))
        // A sign over a door, and a banner on a wall: thin, upright, hung on something placed with them.
        let sign = Self.box(SIMD3(-4.8, 9.2, -0.05), SIMD3(4.8, 11.4, 0.05))
        let banner = Self.box(SIMD3(-1.4, 1.2, -0.06), SIMD3(1.4, 6.15, 0.06))
        // A lantern hung under an arch: higher than it's tall.
        let lantern = Self.box(SIMD3(-0.2, 5, -0.2), SIMD3(0.2, 5.5, 0.2))
        // Within a few centimetres.
        let near = Self.box(SIMD3(-0.6, 0.03, -0.6), SIMD3(0.6, 1.2, 0.6))
        var props: [String] = []
        for m in ["crate", "sign", "banner", "lantern", "near"] { props.append(#"{ "model": "\#(m)", "at": [\#(props.count * 20), -400] }"#) }
        let r = try check(["models/crate.obj": crate, "models/sign.obj": sign, "models/banner.obj": banner, "models/lantern.obj": lantern,
                           "models/near.obj": near, "props.json": #"{ "props": [\#(props.joined(separator: ","))] }"#])
        XCTAssertEqual(r.errors, [])
        let w = groundWarnings(r)
        XCTAssertEqual(w.map(\.path), ["models/crate.obj"])
        XCTAssertEqual(w.first?.message, "its lowest point is 0.40 m above its origin, so it floats 0.40 m over the ground wherever it's placed (props.json props[0]): "
                       + "put its feet at y 0 (and give those placements a lift if it stands on something)")
        XCTAssertEqual(try XCTUnwrap(r.offGround["crate"]), 0.4, accuracy: 1e-5)
    }

    func testWhatTheGroundIsForIsLeftBe() throws {
        func footing(_ text: String) throws -> ModelGround.Footing? { ModelGround.footing(try shape(Self.obj(text))) }
        // A hall 1.5 m into the ground, a boulder half buried, a plot let into a slope, a jetty's piles: what the ground is for.
        XCTAssertNil(try footing(Self.box(SIMD3(-6, -1.5, -8), SIMD3(6, 10, 8))))
        XCTAssertNil(try footing(Self.box(SIMD3(-1.2, -0.38, -1.1), SIMD3(1.2, 1.7, 1.1))))
        XCTAssertNil(try footing(Self.box(SIMD3(-6.4, -0.6, -6.4), SIMD3(6.4, 0.7, 6.4))))
        XCTAssertNil(try footing(Self.box(SIMD3(-1.5, -4, -9), SIMD3(1.5, 1.4, 9))))
        // A small thing a little into the ground (under 0.25 m), however big a share of it.
        XCTAssertNil(try footing(Self.box(SIMD3(-0.3, -0.2, -0.3), SIMD3(0.3, 0.4, 0.3))))
        // A marker wholly under the ground, out of sight on purpose.
        XCTAssertNil(try footing(Self.box(SIMD3(-0.1, -0.6, -0.1), SIMD3(0.1, -0.6, 0.1))))
        // Centred on its origin: half of it in the ground.
        XCTAssertEqual(try footing(Self.box(SIMD3(-0.5, -1, -0.5), SIMD3(0.5, 1, 0.5))), .sunk(1))
        // Knee-deep: a 1.8 m figure 0.5 m into the ground.
        XCTAssertEqual(try footing(Self.box(SIMD3(-0.3, -0.5, -0.2), SIMD3(0.3, 1.3, 0.2))), .sunk(0.5))
    }

    func testDrapedFacesAndPartsOnTheirOwnGroundDontCount() throws {
        // A statue on a lawn that drapes over the ground: the lawn's corners are heights above the ground wherever it's
        // placed, so its y −1 isn't a lowest point.
        let lawn = Self.box(SIMD3(-0.4, 0, -0.4), SIMD3(0.4, 2, 0.4)) + Self.box(SIMD3(-5, -1, -5), SIMD3(5, -0.9, 5), material: "drape", base: 8)
        XCTAssertEqual(try shape(Self.obj(lawn)).lo.y, 0, accuracy: 1e-6)
        // Light pools and lamps aren't things.
        let lamp = Self.box(SIMD3(-0.1, 0, -0.1), SIMD3(0.1, 4, 0.1)) + Self.box(SIMD3(-3, -2, -3), SIMD3(3, -1.9, 3), material: "light", base: 8)
        XCTAssertNil(ModelGround.footing(try shape(Self.obj(lamp))))
        // A yard: each thing a `stand` part on its own ground.
        let yard = "o stand-hen\n# pivot 2 0 3\n" + Self.box(SIMD3(-0.2, -1, -0.2), SIMD3(0.2, 0.3, 0.2))
        let s = try shape(Self.obj(yard))
        XCTAssertTrue(s.ownGround)
        XCTAssertNil(ModelGround.footing(s))
        // Only drape: nothing stands.
        XCTAssertNil(ModelGround.shape(try OBJModel.read(Self.obj(Self.box(SIMD3(-1, -1, -1), SIMD3(1, 0, 1), material: "drape-lawn")))))
    }

    func testOnlyWhereTheMapStandsItOnTheGround() throws {
        let creature = String(decoding: Self.sunkCreature, as: UTF8.self)
        func warned(_ files: [String: String], _ line: UInt = #line) throws -> [String] {
            var f = files
            f["models/creature.obj"] = creature
            let r = try check(f)
            XCTAssertEqual(r.errors, [], line: line)
            return groundWarnings(r).map(\.message)
        }
        // A lift is the maker's own height for it; a bent segment follows the road.
        XCTAssertEqual(try warned(["props.json": #"{ "props": [{ "model": "creature", "at": [0, -400], "lift": 1.22 }] }"#]), [])
        XCTAssertEqual(try warned(["props.json": #"{ "props": [{ "model": "creature", "along": { "route": "loop", "from": 0, "to": 0.1, "offset": 7, "bend": true } }] }"#]), [])
        // Scattered, it stands on the ground.
        XCTAssertEqual(try warned(["props.json": #"{ "props": [{ "model": "creature", "scatter": { "centre": [0, 0], "radius": 100, "count": 5 } }] }"#]).count, 1)
        // A scene's pieces: on the ground unless flat (on another piece) or lifted, or the scene itself is lifted.
        let scene = #"{ "pieces": [{ "model": "creature", "at": [0, 0] }, { "model": "creature", "at": [2, 0], "flat": true }, { "model": "creature", "at": [4, 0], "lift": 1 }] }"#
        let onGround = try warned(["scenes/yard.json": scene, "props.json": #"{ "props": [{ "scene": "yard", "at": [0, -400] }] }"#])
        XCTAssertEqual(onGround.count, 1)
        XCTAssertTrue(onGround.first?.contains("(scenes/yard.json pieces[0])") == true, "\(onGround)")
        XCTAssertEqual(try warned(["scenes/yard.json": scene, "props.json": #"{ "props": [{ "scene": "yard", "at": [0, -400], "lift": 3 }] }"#]), [])
        // A scene nothing places yet: its pieces stand on the ground when it is.
        XCTAssertEqual(try warned(["scenes/yard.json": scene]).count, 1)
        // The map's crowd stands on the ground.
        let crowd = try warned(["crowds.json": #"{ "crowds": { "all": { "models": ["creature"] } } }"#])
        XCTAssertTrue(crowd.first?.contains("(crowds.json crowds.all)") == true, "\(crowd)")
        // A plant (the ride sinks plants itself), a mover (in the air) and armour (on a rider) don't.
        XCTAssertEqual(try warned(["theme.json": #"{ "plants": { "pine": "creature" } }"#]), [])
        XCTAssertEqual(try warned(["life.json": #"{ "movers": [{ "model": "creature", "height": 60, "drift": { "centre": [0, 0], "reach": [50, 50], "periods": [100, 90, 80] } }] }"#]), [])
        XCTAssertEqual(try warned(["skins/plate.json": ##"{ "name": "Plate Iron", "color": "#3a3e44", "attach": { "torso": "creature" } }"##]), [])
    }

    func testTheMessageListsTheFirstPlacesAndHowManyMore() throws {
        let six = (0..<6).map { #"{ "model": "creature", "at": [\#($0 * 30), -400] }"# }.joined(separator: ",")
        let r = try check(["models/creature.obj": String(decoding: Self.sunkCreature, as: UTF8.self), "props.json": #"{ "props": [\#(six)] }"#,
                           "crowds.json": #"{ "crowds": { "all": { "models": ["creature"] } } }"#])
        let m = try XCTUnwrap(groundWarnings(r).first?.message)
        XCTAssertTrue(m.contains("(props.json props[0], props[1], props[2], props[3] and 3 more)"), m)
        XCTAssertEqual(ModelGround.placesText(["props.json props[2]", "scenes/a.json pieces[1]", "props.json props[7]"]),
                       "props.json props[2], props[7]; scenes/a.json pieces[1]")
    }

    // MARK: The maps in the repository

    /// Bikar's own maps and the community maps stand their models on the ground: a model sunk into it or floating over
    /// it fails here before anyone rides past it.
    func testTheRepositorysMapsStandTheirModelsOnTheGround() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        var folders = BuiltInPacks.packs.map(\.folder)
        let community = repo.appendingPathComponent("Content/community/maps")
        folders += ((try? FileManager.default.contentsOfDirectory(atPath: community.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
            .map { community.appendingPathComponent($0) }
        for folder in folders {
            let r = MapValidation.check(wad: try MapWad.read(folder: folder))
            let w = groundWarnings(r)
            print("[feet] \(folder.lastPathComponent): \(r.models.count) models, \(w.count) off the ground\(w.isEmpty ? "" : ": " + w.map { "\($0.path) \($0.message)" }.joined(separator: " | "))")
            XCTAssertEqual(w, [], folder.lastPathComponent)
        }
    }
}
