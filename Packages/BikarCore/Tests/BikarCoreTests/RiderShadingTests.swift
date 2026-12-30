import Foundation
import Testing
@testable import BikarCore

@Suite struct RiderShadingTests {
    private func read(_ json: String) -> (MapTheme?, [MapIssue]) { MapTheme.read(Data(json.utf8), textures: []) }

    @Test func readsWhatsGivenAndKeepsTheRest() throws {
        let (t, issues) = read(##"{ "shading": { "riders": { "folds": 4, "flush": "#ff0000", "rim": 0, "ink": 0.5, "even": 0.4, "skinRim": 0.3, "fill": 0.2, "blood": "#ffeedd" } } }"##)
        let r = try #require(t).shading.riders
        #expect(issues.isEmpty)
        #expect(r.ink == 0.5 && r.even == 0.4 && r.skinRim == 0.3 && r.fill == 0.2 && r.blood == 0xFFEEDD && r.knee == RiderShading().knee)
        #expect(r.folds == 4 && r.flush == 0xFF0000 && r.rim == 0 && r.metal == RiderShading().metal)
    }

    @Test func refusesWhatsOutOfRange() {
        #expect(!read(#"{ "shading": { "riders": { "ambient": 9 } } }"#).1.isEmpty)
    }
}
