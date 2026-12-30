import Foundation

/// A colour typed as a code, the way the Kit page and Bikar Maps take one: `#RRGGBB`, `RRGGBB`, `#RGB` or
/// `rgb(R, G, B)` with each of R, G and B a whole number from 0 to 255. Any case, spaces before and after, and spaces
/// round `rgb(…)`'s brackets and commas; anything else is refused, never guessed at (a number over 255 isn't clamped).
///
/// Colours are `0xRRGGBB` in sRGB, as a kit (`Kit`), a rider's card (`PeerCard`) and a map's `"#rrggbb"` keep them:
/// every one of the 16,777,216 is a colour a kit can wear. A map file's own colours stay strictly `"#rrggbb"`
/// (`MapColour`): this is for what a person types.
public enum ColourCode {
    /// Why a code was refused.
    public enum Problem: Error, Equatable, Sendable {
        /// Nothing but spaces.
        case empty
        /// None of the codes.
        case notACode
        /// `rgb(…)` with a number over 255 (or below 0).
        case outOfRange

        /// What to tell the person who typed it: short, under the field.
        public var message: String {
            switch self {
            case .empty, .notACode:
                tr("Not a colour code. Type #RRGGBB or rgb(R, G, B).",
                   comment: "Kit page (and Bikar Maps): under a colour's code field, when what was typed isn't a colour. #RRGGBB and rgb(R, G, B) are the codes: keep them exactly as they are. Short.")
            case .outOfRange:
                tr("R, G and B each go from 0 to 255.",
                   comment: "Kit page (and Bikar Maps): under a colour's code field, when rgb(R, G, B) was typed with a number over 255. R, G and B are red, green and blue: keep the letters as they are. Short.")
            }
        }
    }

    /// The colour a code says, or why it says none.
    public static func parse(_ text: String) -> Result<UInt32, Problem> {
        let s = Array(text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)
        guard !s.isEmpty else { return .failure(.empty) }
        if s.starts(with: Array("rgb".utf8)) { return rgb(Array(s.dropFirst(3))) }
        let digits = s.first == UInt8(ascii: "#") ? Array(s.dropFirst()) : s
        guard digits.allSatisfy(isHex) else { return .failure(.notACode) }
        switch digits.count {
        case 6:
            return .success(digits.reduce(0) { $0 << 4 | hexValue($1) })
        case 3 where s.first == UInt8(ascii: "#"):
            // #RGB is #RRGGBB with each digit twice.
            return .success(digits.reduce(0) { $0 << 8 | hexValue($1) * 0x11 })
        default:
            return .failure(.notACode)
        }
    }

    /// The colour a code says, if it's a code.
    public static func colour(_ text: String) -> UInt32? { try? parse(text).get() }

    /// The code a colour is shown as: `#FF8000`.
    public static func hex(_ c: UInt32) -> String { String(format: "#%06X", c & 0xFF_FFFF) }

    /// The same colour as `rgb(255, 128, 0)`.
    public static func rgb(_ c: UInt32) -> String {
        let (r, g, b) = bytes(c)
        return "rgb(\(r), \(g), \(b))"
    }

    /// Red, green and blue, 0–255 each.
    public static func bytes(_ c: UInt32) -> (r: Int, g: Int, b: Int) {
        (Int(c >> 16 & 0xFF), Int(c >> 8 & 0xFF), Int(c & 0xFF))
    }

    /// Red, green and blue, 0–1 each (sRGB), as a picker's colour takes them.
    public static func components(_ c: UInt32) -> (red: Double, green: Double, blue: Double) {
        let (r, g, b) = bytes(c)
        return (Double(r) / 255, Double(g) / 255, Double(b) / 255)
    }

    /// The colour of sRGB red, green and blue (0–1, as a picker gives them): each rounded to the nearest of 256 steps,
    /// and kept to 0–1 (a wide-gamut picker's colour outside sRGB comes to its nearest edge; not-a-number is 0).
    public static func colour(red: Double, green: Double, blue: Double) -> UInt32 {
        func byte(_ x: Double) -> UInt32 { x.isNaN ? 0 : UInt32((min(max(x, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    // MARK: Reading

    /// What follows `rgb`: `(R, G, B)`, with spaces allowed round the brackets and the commas.
    private static func rgb(_ rest: [UInt8]) -> Result<UInt32, Problem> {
        let space = UInt8(ascii: " "), tab = UInt8(ascii: "\t")
        let trimmed = rest.drop { $0 == space || $0 == tab }
        guard trimmed.first == UInt8(ascii: "("), trimmed.last == UInt8(ascii: ")"), trimmed.count >= 2 else { return .failure(.notACode) }
        let inside = trimmed.dropFirst().dropLast()
        let parts = inside.split(separator: UInt8(ascii: ","), omittingEmptySubsequences: false)
        guard parts.count == 3 else { return .failure(.notACode) }
        var out: UInt32 = 0, over = false
        for p in parts {
            let n = p.drop { $0 == space || $0 == tab }.reversed().drop { $0 == space || $0 == tab }.reversed()
            var digits = Array(n)
            // A minus sign before a number is a number below 0: out of range, not a typing slip.
            let negative = digits.first == UInt8(ascii: "-")
            if negative { digits.removeFirst() }
            guard !digits.isEmpty, digits.allSatisfy({ (48...57).contains($0) }) else { return .failure(.notACode) }
            // A long run of digits is over 255 whatever it is (and mustn't overflow).
            let value = digits.count > 3 ? 256 : digits.reduce(0) { $0 * 10 + UInt32($1 - 48) }
            if negative && value > 0 || value > 255 { over = true }
            out = out << 8 | (negative ? 0 : min(value, 255))
        }
        return over ? .failure(.outOfRange) : .success(out)
    }

    private static func isHex(_ b: UInt8) -> Bool { (48...57).contains(b) || (97...102).contains(b) }

    /// A lower-case hex digit's value.
    private static func hexValue(_ b: UInt8) -> UInt32 { (48...57).contains(b) ? UInt32(b - 48) : UInt32(b - 87) }
}
