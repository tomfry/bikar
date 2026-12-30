import CoreGraphics
import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A painted chart (Velora's, a map whose chart.json says `"painted": true`) is a function of the world alone: a place comes out the same colour in any close-up of it,
/// however the close-up is framed and at whatever resolution. (Otherwise the setup map's close ground would change its
/// pattern, and flicker, every time its patch is rebuilt as you zoom or pan.)
struct MapChartTests {
    private func world(_ id: String, seed: UInt64) throws -> WorldModel {
        let d = try #require(MapLibrary.find(id))
        let c = CourseGenerator.make(CourseRequest(type: d.suits.first ?? .hilly, durationMin: 60, seed: seed, mapID: d.id), ftp: 250, mass: 87)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    /// The world point of one of the map's own metres, in this world.
    private func at(_ w: WorldModel, _ m: SIMD2<Double>) -> SIMD2<Float> { w.route.world(w.course.request.design.unit(metres: m)) }

    private func pixels(_ ctx: CGContext) -> [UInt8] {
        let n = ctx.bytesPerRow * ctx.height
        return Array(UnsafeBufferPointer(start: ctx.data!.bindMemory(to: UInt8.self, capacity: n), count: n))
    }

    /// How far apart two paintings are where they overlap: `a` from texel (ox, oy) on, `b` from (0, 0).
    private func difference(_ a: CGContext, _ b: CGContext, ox: Int, oy: Int, size: Int) -> (mean: Double, p99: Int) {
        let pa = pixels(a), pb = pixels(b)
        var diffs: [Int] = []
        for y in 0..<size {
            for x in 0..<size {
                let ia = (y + oy) * a.bytesPerRow + (x + ox) * 4, ib = y * b.bytesPerRow + x * 4
                diffs.append((0..<3).map { abs(Int(pa[ia + $0]) - Int(pb[ib + $0])) }.max()!)
            }
        }
        diffs.sort()
        return (Double(diffs.reduce(0, +)) / Double(diffs.count), diffs[diffs.count * 99 / 100])
    }

    @Test func samePlaceInEveryFraming() throws {
        let w = try world("trefoil", seed: 5)
        let book = try #require(MapChart.book(w.course.request.design))
        let chart = try #require(MapChart(w, book: book))
        // Round Trefoglio: its houses, its square, the vineyards and the roads. Two framings 40 texels apart.
        let texel: Float = 600.0 / 256
        let p = at(w, SIMD2(440, -640)) - SIMD2(repeating: 300)
        let a = try #require(chart.paint(lo: p, size: SIMD2(repeating: 600), width: 256, height: 256))
        let b = try #require(chart.paint(lo: p + SIMD2(repeating: 40 * texel), size: SIMD2(repeating: 600), width: 256, height: 256))
        let d = difference(a, b, ox: 40, oy: 40, size: 200)
        print("[chart] same world, reframed: mean \(d.mean), 99% within \(d.p99)")
        #expect(d.mean < 1.5)
        #expect(d.p99 < 12)
    }

    /// The far image (one ground sample every two texels, ~6 m texels) and a close-up of the same place (a sample every
    /// four, texels four times finer) agree once the close-up is averaged down to the far image's texels: where a
    /// patch meets the far image round it, and when it comes or goes, nothing changes but the sharpness.
    @Test func farImageMeetsItsCloseUps() throws {
        let w = try world("trefoil", seed: 5)
        let book = try #require(MapChart.book(w.course.request.design))
        let chart = try #require(MapChart(w, book: book))
        for spot in [SIMD2<Double>(1750, 550), SIMD2(-1700, 3400), SIMD2(-4600, -200)] {
            let lo = at(w, spot) - 400
            let far = try #require(chart.paint(lo: lo, size: SIMD2(repeating: 800), width: 128, height: 128, grid: 2))
            let close = try #require(chart.paint(lo: lo, size: SIMD2(repeating: 800), width: 512, height: 512, grid: 4))
            // The close-up averaged 4 × 4 down to the far image's texels.
            let pc = pixels(close), pf = pixels(far)
            var diffs: [Int] = []
            for y in 0..<128 {
                for x in 0..<128 {
                    var worst = 0
                    for ch in 0..<3 {
                        var sum = 0
                        for dy in 0..<4 { for dx in 0..<4 { sum += Int(pc[(y * 4 + dy) * close.bytesPerRow + (x * 4 + dx) * 4 + ch]) } }
                        worst = max(worst, abs(sum / 16 - Int(pf[y * far.bytesPerRow + x * 4 + ch])))
                    }
                    diffs.append(worst)
                }
            }
            diffs.sort()
            let mean = Double(diffs.reduce(0, +)) / Double(diffs.count)
            print("[chart] \(spot) far against close: mean \(mean), 90% within \(diffs[diffs.count * 9 / 10])")
            // (Velora's ground carries its gullies and crags in its 8 m grid, finer than the far image's samples every
            // 12 m: about 8 and 9 by the Alps.)
            #expect(mean < 9.5, "\(spot)")
        }
    }

    @Test func villagesHaveHousesAndTheLandmarksAreDrawn() throws {
        let w = try world("tour", seed: 1)
        let book = try #require(MapChart.book(w.course.request.design))
        let chart = try #require(MapChart(w, book: book, landmarks: SetPieces.plan(w)))
        #expect(chart.houses.count > 600, "only \(chart.houses.count) houses")
        #expect(chart.squares.count >= 10)
        #expect(chart.marks.count >= 12)
        #expect(chart.runs.contains { $0.kind == .tunnel } && chart.runs.contains { $0.kind == .concrete || $0.kind == .timber })
        #expect(chart.piers.count > 20)
        // Every village has some.
        for v in try #require(w.land).villages {
            let n = chart.houses.filter { simd_distance($0.c, v.centre) < v.radius * 1.2 }.count
            #expect(n >= 8, "\(v.name): \(n) houses")
        }
    }
}
