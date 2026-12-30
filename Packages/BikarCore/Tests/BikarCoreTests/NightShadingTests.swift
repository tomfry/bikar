import Foundation
import Testing
@testable import BikarCore

@Suite struct NightShadingTests {
    private func read(_ json: String) -> (MapTheme?, [MapIssue]) { MapTheme.read(Data(json.utf8), textures: []) }

    @Test func readsWhatsGivenAndKeepsTheRest() throws {
        let (t, issues) = read(#"{ "shading": { "night": { "line": 0.2, "wet": 0.6, "indoors": 0.3 } } }"#)
        let n = try #require(t).shading.night
        #expect(issues.isEmpty)
        #expect(n.indoors == 0.3 && n.indoorsSize == 1)
        #expect(n.line == 0.2 && n.wet == 0.6 && n.dry == NightShading().dry && n.form == NightShading().form)
    }

    @Test func refusesWhatsOutOfRange() {
        #expect(!read(#"{ "shading": { "night": { "line": 2 } } }"#).1.isEmpty)
    }
}
