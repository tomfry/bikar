import Foundation
import XCTest
@testable import BikarCore

/// What stands on the hillsides (`Base/hills.json`, `HillBook`): the base's reads, has three sizes of thing for every
/// country with open hills, keeps well off the roads, and what isn't allowed is refused.
final class HillBookTests: XCTestCase {
    private static func text() throws -> String {
        try String(contentsOf: BaseFolder.book(HillBook.fileName, in: VergeBookTests.resources), encoding: .utf8)
    }

    func testTheBasesReads() throws {
        let book = try HillBook.read(Data(Self.text().utf8))
        // Level ground has no ledges, a cliff most, and between two points it's between their shares.
        XCTAssertEqual(book.ledges.share(at: 0), 0)
        XCTAssertGreaterThan(book.ledges.share(at: 0.9), book.ledges.share(at: 0.25))
        // Past what a rider's camera leans over, and only the longer ones further off.
        XCTAssertGreaterThan(book.ledges.clear, 20)
        XCTAssertEqual(book.ledges.least, book.ledges.least.sorted())
        XCTAssertEqual(book.drifts.sizes.count, 3)
        for size in book.drifts.sizes { XCTAssertNotNil(size.of["other"]) }
        // Fewer of the big than of the small.
        let counts = book.drifts.sizes.map(\.count.upperBound)
        XCTAssertEqual(counts, counts.sorted())
        for size in book.drifts.sizes { for (country, models) in size.of { for m in models { XCTAssertTrue(m.hasPrefix("base:"), "\(country): \(m)") } } }
    }

    /// The big mounds aren't one green, and have something on them: patches of 60–150 m, stock and walls, all optional.
    func testTheMoundsHavePatchesStockAndWalls() throws {
        let book = try HillBook.read(Data(Self.text().utf8))
        let broad = try XCTUnwrap(book.patches.broad)
        XCTAssert((60...150).contains(broad.size))
        XCTAssertGreaterThanOrEqual(Set(broad.tones.map { "\($0)" }).count, 3)
        XCTAssertLessThan(broad.hollow.max(), 1)
        let stock = try XCTUnwrap(book.stock), walls = try XCTUnwrap(book.walls)
        XCTAssertGreaterThan(stock.beyond.lowerBound, 10)
        XCTAssertNil(stock.of["snow"])
        XCTAssertGreaterThan(walls.beyond.lowerBound, 10)
        // Without them it still reads.
        guard case .object(var top) = try JSONValue.parse(Data(Self.text().utf8), limits: .init(depth: 8, values: 4_000, stringBytes: 128)) else { return XCTFail("not an object") }
        top["stock"] = nil
        top["walls"] = nil
        if case .object(var patches)? = top["patches"] { patches["broad"] = nil; top["patches"] = .object(patches) }
        let plain = try HillBook.read(JSONValue.object(top).canonicalData)
        XCTAssertNil(plain.patches.broad)
        XCTAssertNil(plain.stock)
        XCTAssertNil(plain.walls)
    }

    func testWhatIsntAllowedIsRefused() throws {
        let good = try Self.text()
        for (find, replace, path) in [
            ("\"cell\": 26", "\"cell\": 2", "ledges.cell"), ("[0.13, 0], ", "[0.5, 0], ", "ledges.share"), ("\"sheer\": 2.2", "\"sheer\": 9", "ledges.sheer"),
            ("\"clear\": 34", "\"clear\": 3", "ledges.clear"), ("[1.08, 1.05, 0.92]", "[9, 1, 1]", "patches.dry"), ("\"size\": 62", "\"size\": 62, \"tint\": 1", "patches.tint"),
            ("\"other\": [\"base:boulder\"", "\"moon\": [\"base:boulder\"", "drifts.sizes[0].of.moon"), ("\"dust\": 0.75", "\"dust\": 7", "stones.desert.dust"), ("\"chip\": 0.38", "\"chip\": 3", "ledges.chip"), ("\"cliff\": 0.4", "\"cliff\": 4", "ledges.cliff"), ("\"rise\": 1.8", "\"rise\": 90", "drifts.scree.rise"), ("\"share\": 0.9", "\"share\": 9", "drifts.share"),
            ("\"level\": 0.4", "\"level\": 4", "patches.broad.level"), ("\"spread\": 16,", "\"spread\": 160,", "stock.spread"), ("\"model\": \"base:field-wall\"", "\"model\": \"no way\"", "walls.model"),
        ] {
            guard let r = good.range(of: find) else { XCTFail("no \(find) in hills.json"); continue }
            do {
                _ = try HillBook.read(Data(good.replacingCharacters(in: r, with: replace).utf8))
                XCTFail("read \(replace)")
            } catch let e as MapDecodeError {
                XCTAssertTrue(e.path.hasPrefix(path), "\(replace): \(e.path): \(e.message)")
            }
        }
    }
}
