import XCTest
#if canImport(simd)
import simd
#endif
@testable import BikarCore

/// Where a world's own trees make a wood (`WoodMask`): a wood of crowns that meet is one, a field with a lone tree or a
/// row of trees isn't, and what grows keeps off their trunks.
final class WoodMaskTests: XCTestCase {
    private func wood(at origin: SIMD2<Float>, size: Float, spacing: Float, radius: Float) -> [WoodMask.Tree] {
        var out: [WoodMask.Tree] = []
        var y: Float = 0
        while y < size {
            var x: Float = 0
            while x < size {
                out.append(WoodMask.Tree(at: origin + SIMD2(x, y), radius: radius))
                x += spacing
            }
            y += spacing
        }
        return out
    }

    func testAWoodIsOneAndOpenGroundAndALoneTreeAndAnAvenueArent() throws {
        // A wood 200 m across, crowns 4 m across every 7 m; a lone oak 300 m off; an avenue of planes 12 m apart.
        var trees = wood(at: SIMD2(0, 0), size: 200, spacing: 7, radius: 4)
        trees.append(WoodMask.Tree(at: SIMD2(500, 100), radius: 8))
        for k in 0..<40 { trees.append(WoodMask.Tree(at: SIMD2(-300 + Float(k) * 12, 400), radius: 6)) }
        let m = try XCTUnwrap(WoodMask(trees: trees))
        XCTAssertEqual(m.at(SIMD2(100, 100)), 1, accuracy: 0.01, "deep in the wood")
        XCTAssertEqual(m.at(SIMD2(500, 100)), 0, "a lone tree")
        XCTAssertEqual(m.at(SIMD2(300, 300)), 0, "open ground")
        XCTAssertLessThan(m.at(SIMD2(-60, 400)), 0.5, "an avenue")
        XCTAssertGreaterThan(m.at(SIMD2(3, 100)), 0.3, "at its edge, easing in")
        XCTAssert(m.any(from: SIMD2(64, 64), to: SIMD2(128, 128)))
        XCTAssertFalse(m.any(from: SIMD2(700, 700), to: SIMD2(764, 764)))
        // Its trunks are kept: a spot on one is near it, a spot between them isn't.
        XCTAssert(m.nearTrunk(SIMD2(70.5, 70), within: 1.2))
        XCTAssertFalse(m.nearTrunk(SIMD2(73.5, 73.5), within: 1.2))
        XCTAssertFalse(m.nearTrunk(SIMD2(500, 100), within: 1.2), "only the woods' own")
    }

    func testAWoodIsOnlyWhereItMayBe() {
        let trees = wood(at: SIMD2(0, 0), size: 200, spacing: 7, radius: 4)
        // A city's woods are only in its parks: here, the western half.
        let m = WoodMask(trees: trees) { $0.x < 100 }
        XCTAssertGreaterThan(m?.at(SIMD2(40, 100)) ?? 0, 0.9)
        XCTAssertEqual(m?.at(SIMD2(160, 100)) ?? 0, 0)
        XCTAssertNil(WoodMask(trees: trees) { _ in false }, "no wood at all")
        XCTAssertNil(WoodMask(trees: []))
    }
}
