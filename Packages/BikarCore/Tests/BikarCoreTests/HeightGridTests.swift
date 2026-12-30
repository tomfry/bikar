import Foundation
import XCTest
@testable import BikarCore

/// A map's own heights (map.json's `world.terrain.base` as an object, heights.png): the PNG reader, the grid's sampling
/// and the format's fields.
final class HeightGridTests: XCTestCase {
    /// A 16-bit greyscale PNG round-trips, and the grid samples it bilinearly in the map's metres.
    func testPNGRoundTripsAndSamples() throws {
        let w = 5, h = 4
        var s = [UInt16](repeating: 0, count: w * h)
        for j in 0..<h { for i in 0..<w { s[j * w + i] = UInt16(i * 1000 + j * 10_000 + (i * j) % 7) } }
        let png = HeightGrid.encodePNG(width: w, height: h, samples: s)
        XCTAssertEqual(HeightGrid.pngHeader(png)?.depth, 16)
        let (dw, dh, ds) = try HeightGrid.decodePNG(png)
        XCTAssertEqual(dw, w)
        XCTAssertEqual(dh, h)
        XCTAssertEqual(ds, s)
        let base = MapFile.TerrainBase(origin: SIMD2(100, -50), cell: 10, low: -10, high: 65_525)
        let grid = try HeightGrid(base, png: png)
        // Sample (i, j) is at origin + (i, j) × cell; its height is low + v × (high − low) / 65535 = v − 10.
        XCTAssertEqual(grid.height(atMetres: SIMD2(100, -50)), Double(s[0]) - 10, accuracy: 0.01)
        XCTAssertEqual(grid.height(atMetres: SIMD2(120, -40)), Double(s[1 * w + 2]) - 10, accuracy: 0.01)
        // Halfway between two samples, halfway between their heights; beyond the grid, its edge.
        XCTAssertEqual(grid.height(atMetres: SIMD2(105, -50)), (Double(s[0]) + Double(s[1])) / 2 - 10, accuracy: 0.01)
        XCTAssertEqual(grid.height(atMetres: SIMD2(-500, -500)), Double(s[0]) - 10, accuracy: 0.01)
        XCTAssertEqual(grid.bytes, w * h * 2)
    }

    /// What isn't a greyscale PNG the rules allow is refused, with a reason.
    func testBadPNGsAreRefused() throws {
        XCTAssertThrowsError(try HeightGrid.decodePNG(Data("not a png".utf8)))
        let png = HeightGrid.encodePNG(width: 3, height: 3, samples: [UInt16](repeating: 7, count: 9))
        var damaged = png
        damaged[damaged.count - 20] ^= 0xFF
        XCTAssertThrowsError(try HeightGrid.decodePNG(damaged))
        XCTAssertThrowsError(try HeightGrid.decodePNG(png, maxSide: 2), "a side over the limit")
    }

    /// `base` is a number (a plain) or an object (a grid), and the grid's companions parse and write back the same.
    func testTerrainFieldsReadAndWrite() throws {
        let json = """
        {"box": {"origin": [0, 0], "size": 1000},
         "terrain": {"base": {"origin": [-10, -20], "cell": 8, "low": -48, "high": 1720},
                     "lakes": [{"name": "Lake", "points": [[0, 0], [100, 0], [100, 100]], "level": 38, "bank": 40, "depth": 6, "shore": "#8a8070"}],
                     "islets": [{"at": [500, 500], "radius": 90, "height": 26, "wooded": true}],
                     "rocks": [{"at": [600, 500], "radius": 6, "height": 12, "seed": 77}],
                     "snowline": 560},
         "regions": [{"name": "Alps", "biome": "alpine", "centre": [0, 0], "radius": 500, "flavour": "alpine"}],
         "villages": [{"name": "Valle", "kind": "alpine", "centre": [10, 10], "radius": 300, "square": 120}],
         "network": {"nodes": [{"id": "A", "at": [0, 0], "height": 10}, {"id": "B", "at": [100, 0], "height": 10}],
                     "roads": [{"name": "Lane", "kind": "tarmac", "from": "A", "to": "B", "points": [[0, 0, 10], [100, 0, 10]], "surface": "gravel"}]}}
        """
        var warnings: [MapIssue] = []
        let world = try MapFile.World(JSONValue.parse(Data(json.utf8)), "world", &warnings)
        XCTAssertEqual(warnings.map(\.description), [])
        let t = try XCTUnwrap(world.terrain)
        XCTAssertEqual(t.grid, MapFile.TerrainBase(origin: SIMD2(-10, -20), cell: 8, low: -48, high: 1720))
        XCTAssertEqual(t.lakes.first?.bank, 40)
        XCTAssertEqual(t.lakes.first?.depth, 6)
        XCTAssertEqual(t.lakes.first?.shore, "#8a8070")
        XCTAssertEqual(t.islets.first?.wooded, true)
        XCTAssertEqual(t.rocks.first?.seed, 77)
        XCTAssertEqual(t.snowline, 560)
        XCTAssertEqual(world.regions.first?.flavour, "alpine")
        XCTAssertEqual(world.villages.first?.square, 120)
        XCTAssertEqual(world.network?.roads.first?.surface, "gravel")
        // Written and read again, the same world.
        var again: [MapIssue] = []
        XCTAssertEqual(try MapFile.World(world.json, "world", &again), world)
        // A plain is still a number.
        let plain = try MapFile.World(JSONValue.parse(Data(#"{"box": {"origin": [0, 0], "size": 1000}, "terrain": {"base": 14}}"#.utf8)), "world", &again)
        XCTAssertEqual(plain.terrain?.base, 14)
        XCTAssertNil(plain.terrain?.grid)
    }

    /// heights.png is part of a map's folder.
    func testHeightsIsAMapFile() {
        XCTAssertEqual(MapWad.kind(of: "heights.png"), .heights)
        XCTAssertNil(MapWad.pathProblem("heights.png"))
    }
}
