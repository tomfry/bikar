import Foundation
import Testing
import UIKit
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Renders Velora's whole-island picture (its pack's chart.png, the drawn map's fallback) with `MapChart`, the same
/// painter that draws every close-up of it at runtime: the island's own ground, coast, lake, roads, villages and
/// landmarks, four samples a pixel. Only runs when asked, since it writes into the repo:
///
///   TEST_RUNNER_BIKAR_FABRIC="$PWD/Content/Maps/velora/chart.png" xcodebuild test … -only-testing:BikarTests/FabricRender
private let fabricOut = ProcessInfo.processInfo.environment["BIKAR_FABRIC"]

struct FabricRender {
    @Test(.enabled(if: fabricOut != nil)) func veloraFabric() throws {
        guard let path = fabricOut, let design = MapLibrary.find("tour") else { return }
        let c = CourseGenerator.make(CourseRequest(type: .granFondo, durationMin: 120, seed: 1, mapID: design.id), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let book = try #require(MapChart.book(design))
        let chart = try #require(MapChart(w, book: book, landmarks: SetPieces.plan(w)))
        let side = 3072
        // The map's unit box, as `MapData.fabricUV` reads the image.
        let lo = w.route.world(SIMD2(0, 0)), hi = w.route.world(SIMD2(1, 1))
        let t0 = Date()
        let ctx = try #require(chart.paint(lo: lo, size: hi - lo, width: side, height: side, grid: 1, ss: 2))
        let image = try #require(ctx.makeImage())
        try #require(UIImage(cgImage: image).pngData()).write(to: URL(fileURLWithPath: path))
        print("[fabric] \(side) px in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s, \(chart.houses.count) houses, \(chart.marks.count) marks")
    }
}
