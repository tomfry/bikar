import Foundation
import XCTest
@testable import BikarCore

/// villages.json (AGENTS.md, "villages.json: how the villages are built"): Velora's and the base's read, every village
/// of Velora's has a style and a kind that's built, and what's wrong is refused with where it is.
final class VillageBookTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")

    func testVelorasVillagesRead() throws {
        let data = try Data(contentsOf: Self.resources.appendingPathComponent("Maps/velora/villages.json"))
        let book = try VillageBook.read(data)
        XCTAssertEqual(book.styles.count, 14)
        for v in try XCTUnwrap(BuiltInPacks.pack("velora")).file.world.villages {
            XCTAssertNotNil(book.villageStyles[v.name].flatMap { book.styles[$0] } ?? book.styles[book.otherwise], "\(v.name) has no style")
            XCTAssertNotNil(book.kinds[v.kind], "\(v.name)'s kind \(v.kind) isn't built")
        }
        for (name, kind) in book.kinds {
            for zone in [kind.core, kind.inner, kind.edge] { XCTAssertLessThanOrEqual(zone.filter(\.walls.isEmpty).reduce(0) { $0 + $1.share }, 1.0001, name) }
            if kind.core.contains(where: \.shop) { XCTAssertFalse(kind.shops.isEmpty, name) }
        }
        let scenes = Set(try FileManager.default.contentsOfDirectory(atPath: Self.resources.appendingPathComponent("Maps/velora/scenes").path)
            .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) })
        XCTAssertEqual(VillageBook.check(data, scenes: scenes).issues, [], "every square is a scene of the map's")
        XCTAssertEqual(book.town?.colours.count, 6)
        XCTAssertEqual(book.kinds["harbour"]?.yards.count, 3)
        // Every kind of town has its lights at night: a string that's one of the base's models, and its shops' neon.
        for (name, kind) in book.kinds {
            let lights = try XCTUnwrap(kind.lights, name)
            let file = lights.replacingOccurrences(of: "base:", with: "Base/models/street/") + ".obj"
            XCTAssertTrue(FileManager.default.fileExists(atPath: Self.resources.appendingPathComponent(file).path), "\(name): \(lights)")
            if !kind.shops.isEmpty { XCTAssertFalse(kind.neon.isEmpty, name) }
        }
    }

    func testTheBasesHousesRead() throws {
        let book = try VillageBook.read(Data(contentsOf: BaseFolder.book("houses.json", in: Self.resources)))
        XCTAssertNotNil(book.styles[book.otherwise], "the base's own way of building")
        XCTAssertNotNil(book.chalets.flatMap { book.styles[$0] })
        // Every house of the base's has a seat, by its name without its roof's.
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.resources.appendingPathComponent("Base/models/houses").path)
        for f in files where f.hasSuffix(".obj") && f.components(separatedBy: ".").count == 2 && !["plinth.obj", "door-steps.obj"].contains(f) {
            XCTAssertNotNil(book.seats[VillageBook.house(String(f.dropLast(4)))], "\(f) has no seat")
        }
        XCTAssertEqual(book.seats["cottage"]?.front, .right)
        XCTAssertEqual(book.snow?.material, "screed")
        for (house, others) in book.alike {
            XCTAssertNotNil(book.seats[house]); XCTAssertFalse(others.contains(house))
            for other in others { XCTAssertNotNil(book.seats[other], "\(house) is like \(other), which has no seat") }
        }
        XCTAssertEqual(book.seats["townhouse-2"]?.front, .front)
        XCTAssertEqual(book.seats["scene-farmstead/footing-1"]?.front, .left, "a farmyard's house faces the road")
    }

    /// Every village of Velora's has its zones or its own shops, the building kit has a row of shop fronts for each kind
    /// of zone a town can have, and what stands at a town's edge is in a zone for it.
    func testVelorasTownsHaveTheirZones() throws {
        let folder = Self.resources.appendingPathComponent("Maps/velora")
        let zones = try XCTUnwrap(try VillageBook.read(Data(contentsOf: folder.appendingPathComponent("villages.json"))).zones)
        let kit = try CityKit.read(Data(contentsOf: folder.appendingPathComponent("city-kit.json")))
        XCTAssertEqual(Set(kit.zones.map(\.name)), Set(zones.kinds.keys))
        let villages = try XCTUnwrap(BuiltInPacks.pack("velora")).file.world.villages
        XCTAssertTrue(Set(zones.places.keys).isSubset(of: villages.map(\.name)))
        for v in villages { XCTAssertNotNil(zones.places[v.name], "\(v.name) has no zones") }
        let props = try MapProps.read(Data(contentsOf: folder.appendingPathComponent("props.json")))
        var edges = 0
        for p in props.props {
            guard case .model(let m) = p.thing, case .at(let at) = p.place, let zone = ["base:garage": "works", "base:supermarket": "out-of-town"][m] else { continue }
            XCTAssertEqual(zones.zone(at: at), zone, "\(m) at \(at)")
            edges += 1
        }
        XCTAssertEqual(edges, 8)
    }

    /// A zone is the first circle that holds a spot, `otherwise` outside them all.
    func testZonesAreTheirCircles() throws {
        let style = ##""s": { "walls": [{ "material": "brick", "colours": ["#aa5533"] }], "roofs": [{ "material": "slate", "colours": ["#445566"] }], "flat": { "material": "screed", "colours": ["#888888"] }, "trim": ["#ffffff"], "forms": ["gable"], "pitch": [0.3, 0.4], "eaves": 0.3, "roof": "low" }"##
        func book(_ zones: String) -> Data { Data("{ \"styles\": { \(style) }, \"zones\": \(zones) }".utf8) }
        let kinds = #""kinds": { "parade": { "trades": ["baker"] }, "works": { "trades": ["garage"], "every": 30 } }, "otherwise": "works""#
        let area = #"{ "zone": "parade", "at": [10, 20], "radius": 50 }"#
        let zones = try XCTUnwrap(try VillageBook.read(book("{ \(kinds), \"places\": { \"Hillton\": { \"zones\": [\(area)], \"shops\": { \"baker\": [\"PANE\"] } } } }")).zones)
        XCTAssertEqual(zones.zone(at: [10, 60]), "parade")
        XCTAssertEqual(zones.zone(at: [10, 90]), "works")
        XCTAssertEqual(zones.kinds["parade"]?.every, 14)
        XCTAssertNil(try VillageBook.read(Data("{ \"styles\": { \(style) } }".utf8)).zones)
        for (bad, path) in [(##"{ "kinds": {} }"##, "zones.kinds"), (##"{ "kinds": { "a": { "trades": ["Ba ker"] } } }"##, "zones.kinds.a.trades"),
                            (##"{ "kinds": { "a": { "trades": ["b"], "every": 2 } } }"##, "zones.kinds.a.every"), ("{ \(kinds), \"wells\": 1 }", "zones.wells"),
                            ("{ \(kinds), \"places\": { \"H\": { \"zones\": [{ \"zone\": \"docks\", \"at\": [0, 0], \"radius\": 50 }] } } }", "zones.places.H.zones"),
                            ("{ \(kinds), \"places\": { \"H\": { \"shops\": { \"disco\": [\"X\"] } } } }", "zones.places.H.shops.disco"),
                            ("{ \(kinds), \"places\": { \"H\": { \"shops\": { \"baker\": [\"X\"], \"garage\": [\"X\"] } } } }", "zones.places.H.shops")] {
            XCTAssertThrowsError(try VillageBook.read(book(bad)), bad) { XCTAssertTrue((($0 as? MapDecodeError)?.path ?? "").hasPrefix(path), "\($0)") }
        }
    }

    func testWhatsWrongIsRefused() {
        func refuses(_ json: String, _ path: String, file: StaticString = #filePath, line: UInt = #line) {
            do {
                _ = try VillageBook.read(Data(json.utf8))
                XCTFail("read \(json)", file: file, line: line)
            } catch let e as MapDecodeError {
                XCTAssertTrue(e.path.hasPrefix(path), "\(e.path): \(e.message)", file: file, line: line)
            } catch {
                XCTFail("\(error)", file: file, line: line)
            }
        }
        let style = ##""s": { "walls": [{ "material": "brick", "colours": ["#aa5533"] }], "roofs": [{ "material": "slate", "colours": ["#445566"] }], "flat": { "material": "screed", "colours": ["#888888"] }, "trim": ["#ffffff"], "forms": ["gable"], "pitch": [0.3, 0.4], "eaves": 0.3, "roof": "low" }"##
        XCTAssertNoThrow(try VillageBook.read(Data("{ \"styles\": { \(style) } }".utf8)))
        refuses("{ \"styles\": { \(style.replacingOccurrences(of: "\"brick\"", with: "\"marble\"")) } }", "styles.s.walls")
        refuses("{ \"styles\": { \(style.replacingOccurrences(of: "\"gable\"", with: "\"dome\"")) } }", "styles.s.forms")
        refuses("{ \"styles\": { \(style) }, \"styleOf\": { \"villages\": { \"Hilltop\": \"nowhere\" } } }", "styleOf.villages")
        refuses("{ \"styles\": { \(style) }, \"kinds\": { \"hill\": { \"core\": [{ \"share\": 0.7, \"houses\": [\"a\"] }, { \"share\": 0.6, \"houses\": [\"b\"] }] } } }", "kinds.hill.core")
        refuses("{ \"styles\": { \(style) }, \"kinds\": { \"hill\": { \"core\": [{ \"share\": 0.3, \"houses\": [\"a\"], \"shop\": true }] } } }", "kinds.hill.shops")
        refuses("{ \"styles\": { \(style) }, \"kinds\": { \"hill\": { \"lane\": \"hedge\" } } }", "kinds.hill.lane")
        refuses("{ \"styles\": { \(style) }, \"kinds\": { \"hill\": { \"yards\": [\"A Yard\"] } } }", "kinds.hill.yards")
        let yards = Data("{ \"styles\": { \(style) }, \"kinds\": { \"hill\": { \"yards\": [\"lawn\"] } } }".utf8)
        XCTAssertEqual(VillageBook.check(yards, scenes: ["lawn"]).issues, [])
        XCTAssertEqual(VillageBook.check(yards, scenes: []).issues.count, 1)
        refuses("{ \"styles\": { \(style) }, \"town\": { \"colours\": [\"#ffffff\"], \"below\": 30 } }", "town.colours")
        refuses("{ \"styles\": { \(style) }, \"wells\": 3 }", "wells")
        XCTAssertNoThrow(try VillageBook.read(Data("{ \"styles\": { \(style) }, \"seats\": { \"hut\": {}, \"yard/footing-1\": { \"front\": \"-x\", \"footing\": 3 } } }".utf8)))
        for (seat, path) in [("\"front\": \"north\"", "front"), ("\"steps\": [1, 0, 0, 1]", "steps"), ("\"sill\": 0", "sill"), ("\"reach\": 11", "reach"), ("\"floor\": -1", "floor"), ("\"with\": \"stand-1\"", "with"), ("\"footing\": 50", "footing"), ("\"roof\": 1", "roof")] {
            refuses("{ \"styles\": { \(style) }, \"seats\": { \"hut\": { \(seat) } } }", "seats.hut.\(path)")
        }
        refuses("{ \"styles\": { \(style) }, \"seats\": { \"yard/roof\": {} } }", "seats.yard/roof")
        refuses("{ \"styles\": { \(style) }, \"alike\": { \"hut\": [] } }", "alike.hut")
        refuses("{ \"styles\": { \(style) }, \"snow\": { \"material\": \"icing\", \"colours\": [\"#ffffff\"] } }", "snow.material")
    }
}
