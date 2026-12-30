import Foundation
import XCTest
@testable import BikarCore

/// What the roadside builds by rule (`Base/verges.json`, `VergeBook`): the base's reads, every flavour of country has its
/// walls and shares, and what isn't allowed is refused.
final class VergeBookTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content")
    static func text() throws -> String { try String(contentsOf: BaseFolder.book(VergeBook.fileName, in: resources), encoding: .utf8) }

    func testTheBasesReads() throws {
        let book = try VergeBook.read(Data(Self.text().utf8))
        XCTAssertEqual(Set(book.walls.colours.keys), Set(ForestBook.flavours))
        // As tall and as thick as the crowd and the clash check take a wall to be.
        XCTAssertEqual(book.walls.thick, 0.7)
        XCTAssertEqual(book.walls.height + (book.walls.copeHeight.lowerBound + book.walls.copeHeight.upperBound) / 2, 0.95, accuracy: 0.05)
        XCTAssertLessThan(book.walls.low, book.walls.height / 2)
        for shares in [book.boundaries.right, book.boundaries.left] {
            XCTAssertEqual(Set(shares.keys), Set(ForestBook.flavours))
            let hedges = try XCTUnwrap(shares["temperate"])
            XCTAssertGreaterThan(hedges.hedge, hedges.wall, "hedgerows are the temperate country's own")
        }
        XCTAssertLessThanOrEqual(Float(book.vines.rows - 1) * book.vines.row, 17)
        // A stack is widest at its foot, narrower where the waves cut it, and never comes to a point.
        let s = book.stacks
        XCTAssertGreaterThan(s.width(0), s.width(0.5))
        XCTAssertLessThan(s.width(0.16), s.width(0.45))
        XCTAssertGreaterThan(s.width(1), 0.4)
        XCTAssertEqual(s.width(2), s.width(1))
        // A gallery's inside is darker than its concrete in the daylight, but never black; its walkways are a kerb high.
        let g = book.galleries
        XCTAssertLessThan(g.soffit, g.wall)
        XCTAssertGreaterThan(g.soffit, 0.4)
        XCTAssertLessThan(g.wall, 1)
        // There are at least two ways to build one below the snow line and two above it; each clears the riders under it, and
        // is lit without gaps a rider would see flicker past.
        XCTAssertGreaterThanOrEqual(g.designs.filter { $0.snowy != true }.count, 2)
        XCTAssertGreaterThanOrEqual(g.designs.filter { $0.snowy != false }.count, 2)
        for d in g.designs {
            XCTAssertTrue(d.clears(height: GalleryDesign.inside), d.name)
            XCTAssertLessThanOrEqual(d.lamps.every, 8, d.name)
        }
        // A warp tunnel is panelled in every country, and lighter than the ground is dark; its bank keeps to the ground kept
        // clear beside it.
        XCTAssertNotEqual(book.tunnels.panelColour("mars"), book.tunnels.panelColour("village"))
        XCTAssertEqual(book.tunnels.panelColour("village"), book.tunnels.panelColour("coast"))
        XCTAssertGreaterThan(book.tunnels.panelColour("grid").min(), 0.2)
    }

    func testWhatsWrongIsRefused() throws {
        let good = try Self.text()
        for (find, replace, path) in [
            ("\"rubble\"", "\"marble\"", "walls.material"), ("\"foot\": 0.7", "\"foot\": 7", "walls.foot"),
            ("\"length\": [0.26, 0.6]", "\"length\": [0.6, 0.26]", "walls.cope.length"), ("\"pier\": 0.2", "\"pillar\": 0.2", "walls.ends.pier"),
            ("\"#ffffff\", \"#e6ecd0\"", "\"white\"", "hedge.tints[0]"), ("\"every\": 176", "\"every\": 175", "boundaries.every"),
            ("\"wall\": 0.46", "\"wall\": 0.96", "boundaries.right.mediterranean"), ("\"rows\": 8", "\"rows\": 20", "vines.rows"),
            ("[0, 1.3]", "[0.1, 1.3]", "stacks.profile"), ("\"lean\": 0.06", "\"lean\": 0.06, \"moss\": 1", "stacks.moss"),
            ("\"soffit\": 0.72", "\"soffit\": 5", "galleries.soffit"), ("\"away\": 0.5", "\"away\": 0", "galleries.away"), ("\"top\": \"screed\"", "\"top\": \"carpet\"", "galleries.top"),
            ("\"bay\": 8", "\"bay\": 6", "galleries.designs[0].bay"), ("[0.12, 0.08], [1, 0]", "[0.12, 1.5], [1, 1.5]", "galleries.designs[0]"),
            ("\"name\": \"arcade\"", "\"name\": \"raked\"", "galleries.designs"), ("\"parapet\": 0.5,", "\"parapets\": 0.5,", "galleries.designs[0].parapets"),
            ("[0.72, 0.6, 0.6]", "[1.72, 0.6, 0.6]", "galleries.designs[0].column.rows"), ("\"from\": 1.6,", "\"from\": 1.45,", "galleries.designs[0].bands"),
            ("\"mars\": \"#b9a08c\"", "\"moon\": \"#b9a08c\"", "tunnels.panels.moon"), ("\"every\": 20", "\"every\": 21", "tunnels.collar.every"),
            ("\"out\": 8.4", "\"out\": 20", "tunnels.bank.out"),
        ] {
            guard let r = good.range(of: find) else { XCTFail("no \(find) in verges.json"); continue }
            do {
                _ = try VergeBook.read(Data(good.replacingCharacters(in: r, with: replace).utf8))
                XCTFail("read \(replace)")
            } catch let e as MapDecodeError {
                XCTAssertTrue(e.path.hasPrefix(path), "\(replace): \(e.path): \(e.message)")
            }
        }
    }
    /// A beam comes down to its columns and is highest halfway between them, straight or arched; a ceiling is read between
    /// its points; a design that closes the road in doesn't clear.
    func testAGallerysBeamAndCeiling() {
        var d = GalleryDesign(name: "a")
        XCTAssertEqual(d.beamFoot(4, height: 5.8), 5.8 - d.beam)
        d.drop = 1
        for arched in [false, true] {
            d.arched = arched
            XCTAssertEqual(d.beamFoot(0, height: 5.8), 4.8 - d.beam, accuracy: 0.001)
            XCTAssertEqual(d.beamFoot(4, height: 5.8), 5.8 - d.beam, accuracy: 0.001)
            XCTAssertEqual(d.beamFoot(3, height: 5.8), d.beamFoot(13, height: 5.8), accuracy: 0.001)
            XCTAssertLessThan(d.beamFoot(0.5, height: 5.8), d.beamFoot(2, height: 5.8))
        }
        d.ceiling = [SIMD2(0, 1), SIMD2(0.5, 0), SIMD2(1, 0.4)]
        XCTAssertEqual(d.ceilingDrop(0.25), 0.5, accuracy: 0.001)
        XCTAssertEqual(d.ceilingDrop(0.75), 0.2, accuracy: 0.001)
        XCTAssertTrue(d.clears(height: 5.8))
        d.ribs = GalleryDesign.Ribs(every: 4, deep: 0.8, wide: 0.4, drop: 1.6, reach: 4)
        XCTAssertFalse(d.clears(height: 5.8))
    }

    /// A map names its galleries; the names follow the rules every name on a map does.
    func testAMapNamesItsGalleries() throws {
        func book(_ names: String) throws -> StructureBook { try StructureBook.read(Data("{ \"galleries\": { \"countries\": [\"alpine\"]\(names) } }".utf8)) }
        XCTAssertEqual(try book("").galleryNames, [])
        XCTAssertEqual(try book(", \"names\": [\"Galerie du Balcon\", \"Galleria Luna\"]").galleryNames, ["Galerie du Balcon", "Galleria Luna"])
        for bad in ["\"\"", "\"www.example.com\"", "3"] {
            XCTAssertThrowsError(try book(", \"names\": [\"Luna\", \(bad)]"))
        }
    }
}
