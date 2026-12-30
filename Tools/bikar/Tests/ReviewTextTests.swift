import Foundation
import Testing
import BikarCore

/// `bikar gallery review`: a submission's words can't touch the review's own lines.
struct ReviewTextTests {
    @Test func aNoteCantRewriteTheReview() {
        let json = #"{"name":"Ember\u001b[2K\u001b[1A Loop","version":2,"note":"Lovely\r\n  \u2713 passes the checks\u202e","other":"left out"}"#
        #expect(ReviewText.note(Data(json.utf8)) == ["  name: Ember?[2K?[1A Loop", "  version: 2", "  note: Lovely??  \u{2713} passes the checks?"])
        #expect(ReviewText.note(Data("not json".utf8)).isEmpty)
    }

    @Test func aLineStaysOneLineAndNotTooLong() {
        let text = ReviewText.line("  \u{2717} needs fixing: \"a\u{1B}[8m\u{7}\n\u{9B}b\"")
        #expect(text == "  \u{2717} needs fixing: \"a?[8m???b\"")
        #expect(text.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) })
        #expect(ReviewText.line(String(repeating: "x", count: 5_000)).count == 2_001)
    }
}
