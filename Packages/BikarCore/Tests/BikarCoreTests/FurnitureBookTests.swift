import Foundation
import XCTest
@testable import BikarCore

/// The roads' furniture (`Base/furniture.json`, `FurnitureBook`): the base's reads and has every arch and the street
/// lamps' countries, its models are in the base with a far version, and what isn't allowed is refused.
final class FurnitureBookTests: XCTestCase {
    static let content = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")

    func testTheBasesFurnitureReads() throws {
        let book = try FurnitureBook.read(Data(contentsOf: BaseFolder.book("furniture.json", in: Self.content)))
        XCTAssertEqual(Set(book.arches.keys), Set(FurnitureBook.ArchKind.allCases))
        XCTAssertEqual(Set(book.lamps.keys), [.city, .village, .coast])
        let bunting = try XCTUnwrap(book.bunting), warning = try XCTUnwrap(book.warning)
        var files = Set<String>()
        for case let f as URL in try XCTUnwrap(FileManager.default.enumerator(at: BaseFolder.models(in: Self.content), includingPropertiesForKeys: nil)) { files.insert(f.lastPathComponent) }
        for ref in book.arches.values.map(\.model) + book.lamps.values.map(\.model) + [bunting, warning] + book.lamps.values.compactMap(\.banner)
            + [book.livery?.distance?.model, book.livery?.bends?.left, book.livery?.bends?.right].map({ $0 ?? "missing" }) {
            XCTAssert(ref.hasPrefix("base:"), ref)
            let name = String(ref.dropFirst(5))
            XCTAssert(files.contains(name + ".obj") && files.contains(name + ".far.obj"), "\(name) is missing, or its far version")
        }
        // What's written and painted is drawn at one level.
        let livery = try XCTUnwrap(book.livery)
        for ref in [try XCTUnwrap(livery.road).model, try XCTUnwrap(livery.flash).model] + ((0...9).map(String.init) + ["km", "mi", "percent"]).map({ "\(livery.figures)-\($0)" }) {
            XCTAssert(files.contains(ref.dropFirst(5) + ".obj"), "\(ref) is missing")
        }
    }

    func testWhatItRefuses() {
        func message(_ json: String) -> String? {
            do { _ = try FurnitureBook.read(Data(json.utf8)); return nil } catch { return "\(error)" }
        }
        XCTAssertNil(message("{}"))
        XCTAssertNil(message(##"{"arches":{"finish":{"model":"arch-finish"}}}"##))
        // An arch whose words change says so, or it would show the wrong name.
        XCTAssertNotNil(message(##"{"arches":{"sprint":{"model":"arch-sprint"}}}"##))
        XCTAssertNil(message(##"{"arches":{"sprint":{"model":"arch-sprint","words":{"color":"#ffffff"}}}}"##))
        XCTAssertNotNil(message(##"{"arches":{"warp":{"model":"arch-sprint"}}}"##))
        XCTAssertNotNil(message(##"{"arches":{"finish":{"model":"../finish"}}}"##))
        XCTAssertNotNil(message(##"{"lamps":{"moon":{"model":"lamp","light":[1,7],"color":"#ffffff"}}}"##))
        XCTAssertNotNil(message(##"{"lamps":{"city":{"model":"lamp","light":[1,70],"color":"#ffffff"}}}"##))
        XCTAssertNotNil(message(##"{"lamps":{"city":{"model":"lamp","light":[1,7],"color":"white"}}}"##))
        XCTAssertNil(message(##"{"livery":{"figures":"figure"}}"##))
        XCTAssertNil(message(##"{"livery":{"figures":"figure","banners":260,"flash":{"model":"road-flash","number":[0,1,1,1],"unit":[0,1,1,1]}}}"##))
        XCTAssertNotNil(message(##"{"livery":{"figures":"figure","banners":-1}}"##))
        XCTAssertNotNil(message(##"{"livery":{}}"##))
        XCTAssertNil(message(##"{"livery":{"figures":"figure","streets":{"every":1000,"length":200}}}"##))
        XCTAssertNotNil(message(##"{"livery":{"figures":"figure","streets":{"every":0,"length":200}}}"##))
        XCTAssertNotNil(message(##"{"livery":{"figures":"figure","flags":1}}"##))
        XCTAssertNotNil(message(##"{"livery":{"figures":"figure","distance":{"model":"pylon","number":[0,1,2],"unit":[0,1,1,1]}}}"##))
        XCTAssertNotNil(message(##"{"livery":{"figures":"figure","bends":{"left":"l","right":"r","radius":0,"turn":40,"every":7,"most":6,"out":2}}}"##))
        XCTAssertNotNil(message(##"{"gates":{}}"##))
    }
}
