import SwiftUI
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarUI

/// What doesn't move on the ride's strip and the home screen's backdrop is drawn once and kept, and looks as it would
/// if all of it were drawn afresh for every frame.
@MainActor
struct StillPictureTests {
    private var course: Course { CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 60, seed: 11), ftp: 250, mass: 87) }
    private let strip = CGSize(width: 341, height: 78)

    /// The columns drawn one by one, each looked up as it's drawn: the slow, plain way, to compare the strip with.
    private func plain(_ c: Course, _ lo: Double, _ hi: Double, at: Double) -> some View {
        Canvas { ctx, size in
            let span = max(hi - lo, 1), minE = c.minElevation, maxE = max(c.maxElevation, minE + 20)
            var px: CGFloat = 0
            while px < size.width {
                let d = lo + Double(px / size.width) * span
                let top = size.height - 4 - CGFloat((c.elevation(at: d) - minE) / (maxE - minE)) * (size.height - 12)
                ctx.fill(Path(CGRect(x: px, y: top, width: 2, height: size.height - top)),
                         with: .color(Zone(pct: c.segment(at: d).targetPct).color.opacity(d < at ? 0.25 : 0.75)))
                px += 3
            }
        }
    }

    private func pixels(_ v: some View, _ size: CGSize) throws -> [UInt8] {
        let r = ImageRenderer(content: v.frame(width: size.width, height: size.height).background(Color.black))
        r.scale = 2
        let image = try #require(r.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let ctx = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    @Test func theColumnsLookAsTheyDid() throws {
        let c = course, total = c.totalLength
        let heights = c.minElevation...max(c.maxElevation, c.minElevation + 20)
        for (lo, hi) in [(0.0, total), (total * 0.25, total * 0.5)] {
            for at in [0, lo + (hi - lo) * 0.37, hi] {
                let p = CourseProfile(course: c, stretch: lo...hi, heights: heights)
                let now = try pixels(CourseColumns(profile: p, done: p.columnsDone(at, width: strip.width)), strip)
                let before = try pixels(plain(c, lo, hi, at: at), strip)
                let worst = zip(now, before).map { abs(Int($0) - Int($1)) }.max() ?? 255
                #expect(worst <= 1, "the same picture at \(at) of \(lo)-\(hi)")
                #expect(Set(now).count > 8, "and a picture of something")
            }
        }
    }

    @Test func aColumnIsDoneOnceYouPassItsStart() {
        let p = CourseProfile(course: course, stretch: 0...3_000, heights: 0...20)
        for d in stride(from: -10.0, through: 3_200, by: 7.3) {
            #expect(p.columnsDone(d, width: 300) == (0..<100).count { p.distance($0, width: 300) < d })
        }
        #expect(p.columnsDone(50, width: 0) == 0)
    }

    private func sample(_ p: Int, _ hr: Int?) -> RideSample { RideSample(t: 0, p: p, c: 90, hr: hr, v: 8, d: 0, e: 0, tw: 200) }

    @Test func theTraceIsAddedTo() {
        let trace = RideTrace()
        var samples = [RideSample](repeating: sample(200, 150), count: 3)
        #expect(trace.lines(samples, ftp: 200, maxHR: 200).power == [1, 1, 1])
        samples.append(sample(100, nil))
        let l = trace.lines(samples, ftp: 200, maxHR: 200)
        #expect(l.power == [1, 1, 1, 0.5] && l.heart == [0.75, 0.75, 0.75, 0])
        #expect(trace.lines(samples, ftp: 100, maxHR: 200).power == [2, 2, 2, 1], "a new FTP draws it all again")
        #expect(trace.lines([], ftp: 100, maxHR: 200).power.isEmpty)
    }

    @Test func theWorkoutIsDrawnAgainOnlyWhenItLooksDifferent() throws {
        let w = try #require(Workout.library.first)
        let first = w.steps[0].seconds
        let a = WorkoutStrip(workout: w, at: 1, trace: [1, 1]), b = WorkoutStrip(workout: w, at: first - 1, trace: [1, 1])
        #expect(a == b, "still in the first step")
        #expect(a != WorkoutStrip(workout: w, at: first + 1, trace: [1, 1]), "it's done")
        #expect(a != WorkoutStrip(workout: w, at: 1, trace: [1, 1, 1]) && a != WorkoutStrip(workout: w, at: 1, trace: [1, 1], window: 0...600))
    }

    /// The backdrop drawn in one piece: the slow, plain way, to compare it with.
    private func whole(_ t: Double) -> some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let horizon = h * 0.28
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x05030F), Color(hex: 0x1D0A3D), Color(hex: 0x4A1260)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x2A0B45), Theme.bg]), startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h * 0.7)))
            for i in 0..<50 {
                let x = (sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
                let y = (sin(Double(i) * 78.233) * 12543.123).truncatingRemainder(dividingBy: 1)
                let tw = 0.3 + 0.5 * (0.5 + 0.5 * sin(t * (1 + Double(i % 5)) + Double(i)))
                ctx.fill(Path(ellipseIn: CGRect(x: abs(x) * w, y: abs(y) * horizon * 0.9, width: 1.6, height: 1.6)), with: .color(.white.opacity(tw)))
            }
            // Striped sun sitting on the horizon.
            let r = min(w, h) * 0.2
            let c = CGPoint(x: w * 0.74, y: horizon - r * 0.15)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.9, y: c.y - r * 1.9, width: r * 3.8, height: r * 3.8)),
                     with: .radialGradient(Gradient(colors: [Theme.magenta.opacity(0.35), .clear]), center: c, startRadius: r * 0.8, endRadius: r * 1.9))
            ctx.drawLayer { l in
                l.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
                l.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                       with: .linearGradient(Gradient(colors: [Theme.yellow, Theme.orange, Theme.magenta]), startPoint: CGPoint(x: 0, y: c.y - r), endPoint: CGPoint(x: 0, y: c.y + r)))
                l.blendMode = .destinationOut
                for k in 0..<6 {
                    let y = c.y + r * (0.05 + Double(k) * 0.16)
                    l.fill(Path(CGRect(x: c.x - r, y: y, width: 2 * r, height: 2 + Double(k) * 1.6)), with: .color(.black))
                }
            }
            // Perspective grid scrolling towards you.
            let vanish = CGPoint(x: w * 0.5, y: horizon)
            var grid = Path()
            for i in -12...12 {
                grid.move(to: vanish)
                grid.addLine(to: CGPoint(x: w * 0.5 + Double(i) * w * 0.22, y: h))
            }
            let phase = (t * 0.35).truncatingRemainder(dividingBy: 1)
            for k in 0..<14 {
                let z = (Double(k) + phase) / 14
                let y = horizon + (h - horizon) * pow(z, 2.2)
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: w, y: y))
            }
            ctx.stroke(grid, with: .linearGradient(Gradient(colors: [Theme.magenta.opacity(0.0), Theme.magenta.opacity(0.35), Theme.magenta.opacity(0.08)]),
                                                   startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)), lineWidth: 1)
        }
    }

    @Test func theBackdropLooksAsItDid() throws {
        for size in [CGSize(width: 402, height: 420), CGSize(width: 393, height: 853), CGSize(width: 1_133, height: 744)] {
            for t in [0.0, 1_234.567] {
                let now = try pixels(RetroPicture(t: t), size), before = try pixels(whole(t), size)
                let off = zip(now, before).map { abs(Int($0) - Int($1)) }
                #expect((off.max() ?? 255) <= 3, "the same picture at \(t), \(size)")
                #expect(Double(off.reduce(0, +)) / Double(off.count) < 0.5)
            }
        }
    }
}
