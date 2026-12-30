import Foundation
import BikarCore

/// What `bikar gallery review` prints. Anyone can send a map to the queue, without the app, so its names, its note and
/// the errors that quote them could hold codes that hide or rewrite the review's own lines in the terminal.
enum ReviewText {
    /// One line of the review, safe to print (`MapText.printable`): it stays one line, whatever is quoted in it.
    static func line(_ s: String) -> String { MapText.printable(s, most: 2_000) }

    /// The note sent with a map (its JSON file), a line for each thing it says.
    static func note(_ data: Data) -> [String] {
        guard case .object(let o)? = try? JSONValue.parse(data) else { return [] }
        return ["submitted", "name", "author", "version", "app", "note"].compactMap { k in
            switch o[k] {
            case .string(let s)?: line("  \(k): \(s)")
            case .number(let n)?: "  \(k): \(JSONValue.canonicalNumber(n))"
            default: nil
            }
        }
    }
}
