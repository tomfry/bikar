import Foundation
import XCTest
@testable import BikarCore

/// The colour codes the Kit page and Bikar Maps take (`ColourCode`): `#RRGGBB`, `RRGGBB`, `#RGB` and `rgb(R, G, B)`,
/// any case, spaces allowed where a person would type them; anything else refused, a number over 255 refused rather
/// than clamped; and every colour a kit can wear shown as a code that reads back as the same colour.
final class ColourCodeTests: XCTestCase {
    private func ok(_ text: String, _ c: UInt32, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(ColourCode.parse(text), .success(c), "“\(text)”", file: file, line: line)
    }

    private func refused(_ text: String, _ why: ColourCode.Problem, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(ColourCode.parse(text), .failure(why), "“\(text)”", file: file, line: line)
        XCTAssertNil(ColourCode.colour(text), "“\(text)”", file: file, line: line)
    }

    func testHexCodes() {
        ok("#FF8000", 0xFF8000)
        ok("#ff8000", 0xFF8000)
        ok("#Ff80aB", 0xFF80AB)
        ok("FF8000", 0xFF8000)
        ok("ff8000", 0xFF8000)
        ok("#000000", 0)
        ok("#FFFFFF", 0xFFFFFF)
        // #RGB is each digit twice.
        ok("#F80", 0xFF8800)
        ok("#fff", 0xFFFFFF)
        ok("#000", 0)
        ok("#1a2", 0x11AA22)
    }

    func testRGBCodes() {
        ok("rgb(255, 128, 0)", 0xFF8000)
        ok("rgb(255,128,0)", 0xFF8000)
        ok("RGB(255, 128, 0)", 0xFF8000)
        ok("Rgb( 255 ,128 , 0 )", 0xFF8000)
        ok("rgb (255, 128, 0)", 0xFF8000)
        ok("rgb(0, 0, 0)", 0)
        ok("rgb(255, 255, 255)", 0xFFFFFF)
        ok("rgb(1, 2, 3)", 0x010203)
        ok("rgb(007, 08, 9)", 0x070809)
    }

    func testSpacesAroundAreIgnored() {
        ok("  #FF8000  ", 0xFF8000)
        ok("\t#ff8000\n", 0xFF8000)
        ok(" FF8000", 0xFF8000)
        ok("  rgb(255, 128, 0) ", 0xFF8000)
        refused("", .empty)
        refused("   ", .empty)
        refused("\n\t", .empty)
    }

    func testAnythingElseIsRefused() {
        for text in ["#FF800", "#FF80000", "FF80", "#GG8000", "#FF 80 00", "FF8000#", "##FF8000", "0xFF8000", "#",
                     // #RGB needs its #: three digits alone could as well be the start of a longer code.
                     "F80", "fff",
                     "orange", "red", "rgb", "rgb()", "rgb(255, 128)", "rgb(255, 128, 0, 1)", "rgba(255, 128, 0, 1)",
                     "rgb(255 128 0)", "rgb(255, 128, 0", "rgb 255, 128, 0", "rgb(255, , 0)", "rgb(25.5, 128, 0)",
                     "rgb(50%, 0%, 0%)", "rgb(+5, 0, 0)", "rgb(0x10, 0, 0)", "rgb(255, 128, 0) x", "hsl(30, 100%, 50%)",
                     "＃FF8000", "#ＦＦ8000", "rgb(２５５, 0, 0)", "#FF8000;"] {
            refused(text, .notACode)
        }
    }

    func testNumbersOutOfRangeAreRefusedNotClamped() {
        refused("rgb(256, 0, 0)", .outOfRange)
        refused("rgb(0, 300, 0)", .outOfRange)
        refused("rgb(0, 0, 1000)", .outOfRange)
        refused("rgb(-1, 0, 0)", .outOfRange)
        refused("rgb(99999999999999999999999, 0, 0)", .outOfRange)
        ok("rgb(-0, 0, 0)", 0)
    }

    func testEveryProblemHasAMessage() {
        for p in [ColourCode.Problem.empty, .notACode, .outOfRange] { XCTAssertFalse(p.message.isEmpty) }
        XCTAssertTrue(ColourCode.Problem.notACode.message.contains("#RRGGBB"))
        XCTAssertTrue(ColourCode.Problem.notACode.message.contains("rgb(R, G, B)"))
        XCTAssertTrue(ColourCode.Problem.outOfRange.message.contains("255"))
    }

    func testCodesShownReadBackAsTheSameColour() {
        XCTAssertEqual(ColourCode.hex(0xFF8000), "#FF8000")
        XCTAssertEqual(ColourCode.hex(0x0B1F4A), "#0B1F4A")
        XCTAssertEqual(ColourCode.hex(0), "#000000")
        XCTAssertEqual(ColourCode.rgb(0xFF8000), "rgb(255, 128, 0)")
        XCTAssertEqual(ColourCode.rgb(0x010203), "rgb(1, 2, 3)")
        // Only the colour's 24 bits: anything above them isn't a colour.
        XCTAssertEqual(ColourCode.hex(0x12FF8000), "#FF8000")
        // Every kit swatch, and colours right across the range.
        var colours = Kit.colors + Kit.neutrals + Kit.skins + [0, 0xFFFFFF, 0x000001, 0xFFFFFE, 0x800000, 0x008000, 0x000080]
        var rng = SeededRNG(seed: 11)
        for _ in 0..<2000 { colours.append(UInt32.random(in: 0...0xFFFFFF, using: &rng)) }
        for c in colours {
            ok(ColourCode.hex(c), c)
            ok(ColourCode.hex(c).lowercased(), c)
            ok(String(ColourCode.hex(c).dropFirst()), c)
            ok(ColourCode.rgb(c), c)
            // A picker's colour (its 0–1 parts) comes back as the same colour.
            let (r, g, b) = ColourCode.components(c)
            XCTAssertEqual(ColourCode.colour(red: r, green: g, blue: b), c)
            // And a map file's "#rrggbb" reads the same colour (MapColour, the strict reader of map files).
            XCTAssertEqual(MapColour.parse(MapColour.hex(c)), c)
            XCTAssertEqual(ColourCode.colour(MapColour.hex(c)), c)
        }
    }

    func testPickerColoursAreRoundedAndKeptToSRGB() {
        XCTAssertEqual(ColourCode.colour(red: 1, green: 0.5, blue: 0), 0xFF8000)
        XCTAssertEqual(ColourCode.colour(red: 0.999, green: 0.001, blue: 0.5), 0xFF0080)
        // A wide-gamut colour outside sRGB comes to its nearest edge.
        XCTAssertEqual(ColourCode.colour(red: 1.2, green: -0.1, blue: 0.5), 0xFF0080)
        XCTAssertEqual(ColourCode.colour(red: .nan, green: .infinity, blue: -.infinity), 0x00FF00)
    }

    /// A custom colour is a kit like any other: saved and read back, on a rider's card, and the card within the
    /// network's limit for a greeting's profile however its colours are written.
    func testAnyColourTravelsInAKitAndOnACard() throws {
        var kit = Kit()
        kit.colorHex = 0xFF8000
        kit.accentHex = 0x123456
        kit.helmetHex = 0xFEDCBA
        kit.shortsHex = 0x010101
        kit.socksHex = 0xABCDEF
        kit.shoesHex = 0x7F7F7F
        kit.bikeHex = 0xFFFFFE
        kit.skinHex = 0x8C5A3C
        let saved = try JSONDecoder().decode(Kit.self, from: JSONEncoder().encode(kit))
        XCTAssertEqual(saved, kit)
        let card = PeerCard(name: "Sixteen Letters!", flag: "GB", role: .rider, jersey: kit.colorHex, accent: kit.accentHex,
                            helmet: kit.helmetHex, pattern: "cadence-cola", category: "A", massKg: 84, app: "1.0.0",
                            network: "bikar-1", pow: .max, nameSince: 1_800_000_000.123, shorts: kit.shortsHex, socks: kit.socksHex,
                            shoes: kit.shoesHex, bike: kit.bikeHex, skin: kit.skinHex, categoryPoints: 9, ageBand: "30-39",
                            worlds: ["2026-11-A", "2026-10-A"])
        let bytes = try JSONEncoder().encode(card)
        let back = try JSONDecoder().decode(PeerCard.self, from: bytes)
        XCTAssertEqual(back, card)
        XCTAssertEqual(back.jersey, 0xFF8000)
        XCTAssertEqual(back.bike, 0xFFFFFE)
        XCTAssertLessThan(bytes.count, 1024, "a greeting's profile is at most 1,024 bytes")
    }
}
