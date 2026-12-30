import XCTest
import simd
@testable import BikarCore

/// The cities' data as the tools leave it (Content/tools/london/refine.py): the parks are grass, a stepped tower stands on
/// its podium, a crown the survey split isn't a poplar, and the city runs on behind the streets as plain blocks.
final class CityLumpTests: XCTestCase {
    private struct City: Decodable {
        struct Building: Decodable { var p: [[Double]]; var h: Double; var s: Int; var m: Double?; var n: String? }
        struct Block: Decodable { var p: [[Double]]; var h: Double; var s: Int; var r: Int? }
        struct Green: Decodable { var p: [[Double]] }
        var route: [[Double]]
        var buildings: [Building]
        var backdrop: [Block]
        var greens: [Green]
        var trees: [[Double]]
    }

    private func data(_ path: String) throws -> Data {
        let root = try XCTUnwrap(MapFile.findResources(from: URL(fileURLWithPath: #filePath)), "no Content folder")
        return try Data(contentsOf: root.appendingPathComponent("Cities/\(path).json"))
    }

    private func city(_ path: String) throws -> City { try JSONDecoder().decode(City.self, from: data(path)) }

    /// Even-odd, as the ride reads a ring: a park's holes are cut out of it along a line there and back.
    private func inside(_ p: SIMD2<Double>, _ r: [[Double]]) -> Bool {
        var c = false
        for i in r.indices {
            let a = r[i], b = r[(i + 1) % r.count]
            if (a[1] > p.y) != (b[1] > p.y), p.x < a[0] + (p.y - a[1]) * (b[0] - a[0]) / (b[1] - a[1]) { c.toggle() }
        }
        return c
    }

    private func middle(_ r: [[Double]]) -> SIMD2<Double> {
        r.reduce(SIMD2<Double>.zero) { $0 + SIMD2($1[0], $1[1]) } / Double(r.count)
    }

    func testBothCitiesPassTheCheckAndStayAPhonesSize() throws {
        for path in ["London/london", "Richmond/richmond"] {
            let d = try data(path)
            XCTAssertLessThan(d.count, 9_500_000, path)
            let errors = MapValidation.cityIssues(d, path, MapLimits()).filter { $0.severity == .error }
            XCTAssertTrue(errors.isEmpty, "\(path): \(errors)")
        }
    }

    /// OpenStreetMap maps Regent's Park as a relation, with the zoo cut out of it.
    func testRegentsParkIsGrassRoundItsZoo() throws {
        let c = try city("London/london")
        func green(_ x: Double, _ y: Double) -> Bool { c.greens.contains { inside(SIMD2(x, y), $0.p) } }
        for p in [(-1072.0, -3446.0), (-1843, -4295), (-1043, -4111), (-1924, -3584)] { XCTAssertTrue(green(p.0, p.1), "\(p)") }
        XCTAssertFalse(green(-1638, -4542), "the zoo's yards")
    }

    func testSteppedTowersStandOnTheirPodiums() throws {
        let c = try city("London/london")
        for name in ["The Cascades", "Valetta House", "Sophora House", "Altissima House"] {
            let b = try XCTUnwrap(c.buildings.first { $0.n == name && ($0.m ?? 0) == 0 }, name)
            let parts = c.buildings.filter { ($0.m ?? 0) > 0.5 && inside(middle($0.p), b.p) }
            XCTAssertGreaterThan(parts.count, 2, name)
            XCTAssertLessThanOrEqual(b.h, (parts.compactMap(\.m).min() ?? 0) + 0.5, "\(name) buries its own towers")
        }
    }

    func testFewTreesAreColumns() throws {
        for path in ["London/london", "Richmond/richmond"] {
            let trees = try city(path).trees
            let columns = trees.filter { $0.count > 4 && $0[4] == 3 }.count
            XCTAssertLessThan(Double(columns), 0.015 * Double(trees.count), path)
        }
    }

    func testTheBackdropStandsClearOfTheRoadAndTheFrontages() throws {
        let c = try city("London/london")
        XCTAssertGreaterThan(c.backdrop.count, 5000)
        XCTAssertLessThanOrEqual(c.backdrop.count, 12_000)
        var cells: [SIMD2<Int>: [Int]] = [:]
        func cell(_ p: SIMD2<Double>) -> SIMD2<Int> { SIMD2(Int((p.x / 200).rounded(.down)), Int((p.y / 200).rounded(.down))) }
        for (i, b) in c.buildings.enumerated() {
            let xs = b.p.map { $0[0] }, ys = b.p.map { $0[1] }
            let lo = cell(SIMD2(xs.min()!, ys.min()!)), hi = cell(SIMD2(xs.max()!, ys.max()!))
            for x in lo.x...hi.x { for y in lo.y...hi.y { cells[SIMD2(x, y), default: []].append(i) } }
        }
        var road: [SIMD2<Int>: [SIMD2<Double>]] = [:]
        for q in c.route.map({ SIMD2($0[0], $0[1]) }) {
            let k = cell(q)
            for x in (k.x - 1)...(k.x + 1) { for y in (k.y - 1)...(k.y + 1) { road[SIMD2(x, y), default: []].append(q) } }
        }
        for b in c.backdrop {
            XCTAssertTrue((3...8).contains(b.p.count) && b.h >= 3, "\(b)")
            let m = middle(b.p)
            XCTAssertFalse((road[cell(m)] ?? []).contains { simd_distance($0, m) < 12 }, "over the road at \(m)")
            // (A box's middle; an odd-shaped block's mean corner needn't be in it.)
            if b.p.count == 4 { XCTAssertFalse((cells[cell(m)] ?? []).contains { inside(m, c.buildings[$0].p) }, "in a building at \(m)") }
        }
    }

    /// A block where a landmark stands would box in its model (the Walkie-Talkie's own tower, 160 m of it).
    func testNoBackdropStandsOnALandmark() throws {
        struct Map: Decodable {
            struct World: Decodable { struct Landmark: Decodable { var kind: String; var at: [Double]? }; var landmarks: [Landmark] }
            var world: World
        }
        let root = try XCTUnwrap(MapFile.findResources(from: URL(fileURLWithPath: #filePath)), "no Content folder")
        let map = try JSONDecoder().decode(Map.self, from: Data(contentsOf: root.appendingPathComponent("Maps/london/map.json")))
        let c = try city("London/london")
        for l in map.world.landmarks {
            guard let at = l.at else { continue }
            XCTAssertFalse(c.backdrop.contains { inside(SIMD2(at[0], at[1]), $0.p) }, l.kind)
        }
    }
}
