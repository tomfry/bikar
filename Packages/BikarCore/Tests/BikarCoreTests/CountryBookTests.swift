import Foundation
import XCTest
@testable import BikarCore

/// The country's colours (`Base/country.json`, `CountryBook`): the base's read, its greens are grass rather than paint, and
/// what isn't allowed is refused.
final class CountryBookTests: XCTestCase {
    static let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/\(BaseFolder.name)/country.json")

    func testTheBasesColoursRead() throws {
        let book = try CountryBook.read(Data(contentsOf: Self.url))
        XCTAssertNotEqual(book, CountryBook())
        XCTAssertEqual(book.coastGrass.a, ModelMaterials.colour("#577131"))
        // Under a day's sun and the camera's grade a bright green albedo turns neon: no grass is more than 2.6 times as
        // green as it is red (linear), nor brighter than 0.36.
        for (name, s) in [("coast", book.coastGrass), ("gardens", book.gardens), ("pasture", book.pasture), ("alpine", book.alpineGrass),
                          ("lawn", book.cityLawn), ("garden", book.cityGarden), ("margin", book.fieldMargin)] {
            for c in [s.a, s.b] {
                XCTAssertLessThan(c.y, c.x * 2.6, name)
                XCTAssertLessThan(c.y, 0.36, name)
            }
        }
        // A wood's floor is darker than the meadow beside it, and its litter browner than either.
        XCTAssertLessThan(book.forestFloor.at(0.5).y, book.pasture.at(0.5).y)
        XCTAssertLessThan(book.forestLitter.at(0.5).y, book.forestFloor.at(0.5).y)
        XCTAssertGreaterThan(book.forestLitter.at(0.5).x, book.forestLitter.at(0.5).z)
        // The desert's and Mars's rock and sand are red enough for the shader to lay their beds on (`CragShader`: from 1.78).
        for s in [book.rockDesert, book.rockMars, book.desertSand, book.marsSoil, book.marsDust, book.marsBasalt, book.marsPale] {
            for c in [s.a, s.b] { XCTAssertGreaterThan(c.x / c.y, 1.78) }
        }
    }

    func testABadBookIsRefused() throws {
        let good = try String(contentsOf: Self.url, encoding: .utf8)
        XCTAssertNoThrow(try CountryBook.read(Data(good.utf8)))
        for (find, put) in [("\"#577131\"", "\"597b30\""), ("\"coast-grass\"", "\"coast-gras\""), ("[\"#577131\", \"#748342\"]", "[\"#577131\"]"),
                            ("\"colours\"", "\"colors\"")] {
            XCTAssertTrue(good.contains(find), find)
            XCTAssertThrowsError(try CountryBook.read(Data(good.replacingOccurrences(of: find, with: put).utf8)), put)
        }
        // One colour alone is both.
        let one = try CountryBook.read(Data(good.replacingOccurrences(of: "[\"#577131\", \"#748342\"]", with: "\"#577131\"").utf8))
        XCTAssertEqual(one.coastGrass.a, one.coastGrass.b)
    }

    /// Each country's tarmac is its own (`roads`): the desert's bleached pale, Mars's near black, the town's a street's; and
    /// two countries mix by their shares, their wear passing through none.
    func testTheRoadsBelongToTheirCountries() throws {
        let book = try CountryBook.read(Data(contentsOf: Self.url))
        func road(_ b: Biome) -> CountryBook.Road { book.roads[b.rawValue] }
        func light(_ b: Biome) -> Float { road(b).tarmac.y }
        XCTAssertGreaterThan(light(.desert), light(.village) * 1.5)
        XCTAssertLessThan(light(.forest), light(.village))
        XCTAssertLessThan(light(.mars), 0.03)
        XCTAssertGreaterThan(road(.desert).dust, road(.coast).dust)
        XCTAssertGreaterThan(road(.alpine).frost, 0)
        XCTAssertGreaterThan(road(.city).street, 0)
        XCTAssertGreaterThan(road(.forest).leaves, 0)
        var mix = BiomeMix(repeating: 0)
        mix[Biome.desert.rawValue] = 1; mix[Biome.alpine.rawValue] = 1
        let half = book.road(mix)
        XCTAssertEqual(half.tarmac.x, (road(.desert).tarmac.x + road(.alpine).tarmac.x) / 2, accuracy: 1e-5)
        XCTAssertEqual(half.wear.y, (road(.desert).dust - road(.alpine).frost) / 2, accuracy: 1e-5)
    }

    func testABadRoadIsRefused() throws {
        let good = try String(contentsOf: Self.url, encoding: .utf8)
        for (find, put) in [("\"leaves\": 1", "\"leaves\": 2"), ("\"leaves\": 1", "\"leaves\": 1, \"street\": 1"), ("\"leaves\": 1", "\"moss\": 1"),
                            ("\"grid\": {", "\"moon\": {"), ("\"#45474a\"", "\"grey\"")] {
            XCTAssertTrue(good.contains(find), find)
            XCTAssertThrowsError(try CountryBook.read(Data(good.replacingOccurrences(of: find, with: put).utf8)), put)
        }
        // The roads are optional, and a country left out has the farmland's.
        let one = try CountryBook.read(Data(good.replacingOccurrences(of: "\"snow\": { \"tarmac\": \"#666c78\", \"frost\": 1 },", with: "").utf8))
        XCTAssertEqual(one.roads[Biome.snow.rawValue], one.roads[Biome.village.rawValue])
    }
}
