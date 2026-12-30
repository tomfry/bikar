import XCTest
@testable import BikarCore

/// A city kit's shop parades: the styles it marks `parades` get them, built to the measures it gives
/// (`CityKit.paradeNumbers`); a kit that asks for parades without saying how doesn't read.
final class CityKitTests: XCTestCase {
    static let content = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")

    /// London's and Richmond Park's kits build parades on their stucco and brick terraces (styles 0 and 1), to the same
    /// measures.
    func testLondonAndRichmondBuildParadesOnStuccoAndBrick() throws {
        for map in ["london", "richmond"] {
            let url = Self.content.appendingPathComponent("Maps/\(map)/city-kit.json")
            guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no \(url.path): run git submodule update --init") }
            let kit = try CityKit.read(Data(contentsOf: url))
            XCTAssertEqual(kit.styles.indices.filter { kit.styles[$0].parades }, [0, 1], map)
            XCTAssertEqual(kit.styles.filter(\.parades).map(\.name), ["stucco", "brick"], map)
            let measures: [String: Float] = ["parade.height": 4.3, "parade.pavement": 3.2, "parade.depth.min": 2.4, "parade.depth.max": 18.5,
                                             "parade.unit": 5.5, "parade.join": 4.5, "parade.run": 6.5, "parade.terrace.low": 6,
                                             "parade.terrace.high": 14.2]
            XCTAssertEqual(Set(measures.keys), Set(CityKit.paradeNumbers))
            for (name, value) in measures { XCTAssertEqual(kit.numbers[name], value, "\(map): \(name)") }
            // Period terraces and mansion blocks: stucco and brick, 7 to 30 m tall, at most 22 m deep, at least 9 m long.
            XCTAssertEqual(kit.styles.filter(\.period).map(\.name), ["stucco", "brick"], map)
            let period: [String: Float] = ["period.low": 7, "period.high": 30, "period.depth": 22, "period.length": 9]
            XCTAssertEqual(Set(period.keys), Set(CityKit.periodNumbers))
            for (name, value) in period { XCTAssertEqual(kit.numbers[name], value, "\(map): \(name)") }
        }
    }

    /// The styles the city files number keep their places (new ones go at the end), a style whose blocks have shops has a
    /// board for their signs to cover, and every building of London's and Richmond Park's wears a style its kit has.
    func testTheCitiesWearTheirKitsStyles() throws {
        struct City: Decodable { struct Building: Decodable { let s: Int; let h: Double; let n: String? }; let buildings: [Building] }
        for (map, file) in [("london", "London/london"), ("richmond", "Richmond/richmond")] {
            let url = Self.content.appendingPathComponent("Maps/\(map)/city-kit.json")
            guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no \(url.path): run git submodule update --init") }
            let kit = try CityKit.read(Data(contentsOf: url))
            XCTAssertEqual(kit.styles.prefix(12).map(\.name), ["stucco", "brick", "portland-stone", "glass", "concrete", "church-stone", "industrial-brick",
                                                               "station-brick", "new-apartments", "stone-office", "brick-office", "stock-office"], map)
            for s in kit.styles where s.ground.count > 1 { XCTAssertNotNil(kit.facades[s.ground[0]]?.sign, "\(map): \(s.name)'s shops") }
            let city = try JSONDecoder().decode(City.self, from: Data(contentsOf: Self.content.appendingPathComponent("Cities/\(file).json")))
            XCTAssertTrue(city.buildings.allSatisfy { kit.styles.indices.contains($0.s) }, map)
            if map == "london" {
                // The tall stone and brick blocks are offices, most of them.
                let tall = city.buildings.filter { $0.h >= 40 && [1, 2, 9, 10, 11].contains($0.s) }
                XCTAssertGreaterThan(tall.filter { $0.s >= 9 }.count * 10, tall.count * 6, "\(tall.count) tall blocks")
            } else {
                XCTAssertEqual(city.buildings.filter { $0.n == "The Star and Garter" }.map { kit.styles[$0.s].name }, ["dressed-brick"])
            }
        }
    }

    func testVelorasTownHasItsLooks() throws {
        let url = Self.content.appendingPathComponent("Maps/velora/city-kit.json")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no \(url.path): run git submodule update --init") }
        let kit = try CityKit.read(Data(contentsOf: url))
        let town = try XCTUnwrap(kit.styles.first { $0.name == "town" }), towers = kit.styles.filter { $0.name.hasPrefix("tower") }
        XCTAssertEqual(town.ground, ["shopfront", "lobby"])
        XCTAssertGreaterThan(towers.count, 1)
        for style in [town] + towers { for name in style.ground + [style.facade].compactMap({ $0 }) { XCTAssertNotNil(kit.facades[name], name) } }
        XCTAssertGreaterThan(town.fronts.count, 4)
        XCTAssertGreaterThan(Set(town.fronts.compactMap { kit.fronts[$0]?.middle }).count, 3, "its fronts are alike")
        for name in ["town.sign", "town.parapet", "town.roof", "quay.wall", "quay.cap", "quay.paving"] { XCTAssertNotNil(kit.colours[name], name) }
        for name in ["town.shops", "town.heart", "town.tower", "town.mast", "town.signs", "town.cars", "town.tree"] { XCTAssertNotNil(kit.numbers[name], name) }
    }

    func testAKitWithPeriodBlocksGivesTheirMeasures() throws {
        let styles = ##""styles": [ { "name": "stucco", "colors": ["#f1ece2"], "period": true } ]"##
        XCTAssertThrowsError(try CityKit.read(Data("{ \(styles) }".utf8)), "period blocks with no measures")
        let all = CityKit.periodNumbers.map { "\"\($0)\": 1" }.joined(separator: ", ")
        XCTAssertTrue(try CityKit.read(Data("{ \(styles), \"numbers\": { \(all) } }".utf8)).styles[0].period)
    }

    func testAKitWithParadesGivesTheirMeasures() throws {
        let styles = ##""styles": [ { "name": "brick", "colors": ["#a8604a"], "parades": true } ]"##
        XCTAssertThrowsError(try CityKit.read(Data("{ \(styles) }".utf8)), "parades with no measures")
        let some = CityKit.paradeNumbers.dropLast().map { "\"\($0)\": 1" }.joined(separator: ", ")
        XCTAssertThrowsError(try CityKit.read(Data("{ \(styles), \"numbers\": { \(some) } }".utf8)), "one measure missing")
        let all = CityKit.paradeNumbers.map { "\"\($0)\": 1" }.joined(separator: ", ")
        XCTAssertTrue(try CityKit.read(Data("{ \(styles), \"numbers\": { \(all) } }".utf8)).styles[0].parades)
        // A kit without parades needs none of them, and its styles have none.
        let plain = try CityKit.read(Data(##"{ "styles": [ { "name": "brick", "colors": ["#a8604a"] } ] }"##.utf8))
        XCTAssertFalse(plain.styles[0].parades)
    }

    /// A front names its facade's own kinds of storey and slots there are, and a kit with fronts gives their measures.
    func testFrontsAreChecked() throws {
        let numbers = CityKit.frontNumbers.map { "\"\($0)\": 1" }.joined(separator: ", ")
        func kit(_ front: String, rows: String = "[0, 1]", numbers n: String? = nil) -> Data {
            Data(##"{ "styles": [ { "name": "brick", "colors": ["#a8604a"], "fronts": ["tall"] } ], "numbers": { \##(n ?? numbers) }, "fronts": { "tall": \##(front) }, "facades": { "sheet": { "bay": 3, "storey": 3, "cells": 4, "wall": ["#ffffff"], "picture": "a.png", "kinds": [{ "name": "sash", "rows": \##(rows), "at": [0.2, 0.2, 0.8, 0.8] }], "parts": [{ "at": [0.2, 0.2, 0.8, 0.8], "colors": ["#ffffff"], "glass": true, "rows": \##(rows), "arch": 0.3 }] } } }"##.utf8)
        }
        let read = try CityKit.read(kit(##"{ "facade": "sheet", "first": ["sash"], "parts": { "sill": "a.sill" }, "oriels": 3, "crown-width": 6 }"##))
        XCTAssertEqual(read.styles[0].fronts, ["tall"])
        XCTAssertEqual(read.fronts["tall"]?.parts, ["sill": "a.sill"])
        XCTAssertEqual(read.facades["sheet"]?.kinds.first?.rows, 0...1)
        XCTAssertEqual(read.facades["sheet"]?.parts[0].arch, 0.3)
        let stacked = try CityKit.read(kit(##"{ "facade": "sheet", "between": ["sash"], "every": 3 }"##))
        XCTAssertEqual(stacked.fronts["tall"]?.between, ["sash"])
        XCTAssertEqual(stacked.fronts["tall"]?.every, 3)
        XCTAssertEqual(read.fronts["tall"]?.every, 0)
        for bad in [##"{ "facade": "sheet", "between": ["round"], "every": 3 }"##, ##"{ "facade": "sheet", "every": 21 }"##, ##"{ "facade": "other" }"##, ##"{ "facade": "sheet", "top": ["round"] }"##, ##"{ "parts": { "chimney": "a" } }"##, ##"{ "storey": 9 }"##, ##"{ "wide": 3 }"##] {
            XCTAssertThrowsError(try CityKit.read(kit(bad)), bad)
        }
        for bad in ["[0, 4]", "[2, 1]", "[]"] { XCTAssertThrowsError(try CityKit.read(kit("{}", rows: bad)), bad) }
        XCTAssertThrowsError(try CityKit.read(kit("{}", numbers: "")), "fronts with no measures")
        XCTAssertTrue(CityKit.check(kit(##"{ "parts": { "sill": "a.sill" } }"##), models: []).issues.contains { $0.path.contains("fronts.tall.parts.sill") })
    }

    /// A style's facades are the kit's own, whole and within limits; a tree's sizes run from the lowest up.
    func testFacadesAndTreeSizesAreChecked() throws {
        let facade = ##"{ "bay": 3, "storey": 3.2, "wall": ["#dcdad5"], "parts": [{ "at": [0, 0.2, 1, 0.8], "colors": ["#8fa3af"], "foot": "#4c5d69", "glass": true, "bars": [2, 0] }] }"##
        func kit(_ style: String = "", facades: String? = nil, trees: String = "[]") -> Data {
            Data(##"{ "styles": [ { "name": "brick", "colors": ["#a8604a"]\##(style) } ], "facades": { "ribbon": \##(facades ?? facade) }, "trees": \##(trees) }"##.utf8)
        }
        let read = try CityKit.read(kit(##", "facade": "ribbon", "ground": ["ribbon"], "front": "ribbon""##))
        XCTAssertEqual(read.styles[0].facade, "ribbon")
        let f = try XCTUnwrap(read.facades["ribbon"])
        XCTAssertEqual(f.cells, 16)
        XCTAssertEqual(f.parts[0].bars, SIMD2(2, 0))
        XCTAssertFalse(f.own)
        XCTAssertThrowsError(try CityKit.read(kit(##", "facade": "curtain""##)), "a facade the kit hasn't got")
        XCTAssertEqual(try CityKit.read(kit(##", "ground": ["ribbon", "ribbon", "ribbon"]"##)).styles[0].ground.count, 3)
        XCTAssertThrowsError(try CityKit.read(kit(##", "ground": ["ribbon", "ribbon", "ribbon", "ribbon", "ribbon"]"##)), "five ground floors")
        XCTAssertNil(f.sign)
        XCTAssertNil(f.fine)
        XCTAssertEqual(f.depth, 0.12)
        XCTAssertFalse(f.parts[0].own || f.parts[0].inside || f.parts[0].round)
        XCTAssertEqual(f.parts[0].grid, SIMD2(1, 1))
        XCTAssertEqual(f.parts[0].share, 1)
        XCTAssertEqual(try CityKit.read(kit(##", "house": "ribbon""##)).styles[0].house, "ribbon")
        XCTAssertThrowsError(try CityKit.read(kit(##", "house": "sash""##)), "a house's facade the kit hasn't got")
        func part(_ more: String, _ sheet: String = "") -> String {
            ##"{ "bay": 3, "storey": 3, "wall": ["#ffffff"]\##(sheet), "parts": [{ "at": [0, 0, 1, 1], "colors": ["#ffffff"], \##(more) }] }"##
        }
        let goods = try XCTUnwrap(CityKit.read(kit(facades: part(##""own": true, "inside": true, "grid": [8, 2], "gap": 0.3, "uneven": 0.5, "round": true, "share": 0.4, "key": 7"##, ##", "fine": 1024, "depth": 0.2"##))).facades["ribbon"])
        XCTAssertEqual(goods.fine, 1024)
        XCTAssertEqual(goods.parts[0].grid, SIMD2(8, 2))
        XCTAssertEqual(goods.parts[0].key, 7)
        XCTAssertFalse(goods.greys)
        XCTAssertThrowsError(try CityKit.read(kit(facades: part(##""own": true"##, ##", "greys": true"##))), "greys with no picture")
        XCTAssertTrue(goods.parts[0].own && goods.parts[0].inside && goods.parts[0].round)
        for bad in [##""grid": [0, 2]"##, ##""grid": [20, 20]"##, ##""share": 1.2"##, ##""gap": 1"##, ##""key": -1"##] {
            XCTAssertThrowsError(try CityKit.read(kit(facades: part(bad))), bad)
        }
        XCTAssertThrowsError(try CityKit.read(kit(facades: part(##""own": true"##, ##", "fine": 256"##))), "finer than its pixels, not coarser")
        func signed(_ sign: String) -> String { ##"{ "bay": 5.5, "storey": 4.2, "wall": ["#ffffff"], "sign": \##(sign) }"## }
        XCTAssertEqual(try CityKit.read(kit(facades: signed("[0.2, 0.36]"))).facades["ribbon"]?.sign, SIMD2(0.2, 0.36))
        for bad in ["[0.36, 0.2]", "[0.2]", "[0.2, 1.4]", "0.2"] { XCTAssertThrowsError(try CityKit.read(kit(facades: signed(bad))), bad) }
        XCTAssertThrowsError(try CityKit.read(kit(facades: ##"{ "bay": 3, "storey": 3, "wall": ["#ffffff"], "parts": [{ "at": [0.5, 0, 0.2, 1], "colors": ["#ffffff"] }] }"##)), "right before left")
        XCTAssertThrowsError(try CityKit.read(kit(facades: ##"{ "bay": 3, "storey": 3, "wall": ["#ffffff"], "cells": 5 }"##)), "a sheet of 5 bays")
        XCTAssertThrowsError(try CityKit.read(kit(facades: ##"{ "bay": 3, "storey": 3, "wall": ["#ffffff"], "colour": "#ffffff" }"##)), "a field it hasn't got")
        let trees = try CityKit.read(kit(trees: ##"[{ "model": "birch", "sizes": [{ "from": 13, "model": "birch-tall" }] }]"##)).trees
        XCTAssertEqual(trees[0].models(height: 20), ["birch-tall", "birch"])
        XCTAssertEqual(trees[0].models(height: 8), ["birch"])
        XCTAssertThrowsError(try CityKit.read(kit(trees: ##"[{ "model": "birch", "sizes": [{ "from": 13, "model": "a" }, { "from": 9, "model": "b" }] }]"##)), "out of order")
    }
}
