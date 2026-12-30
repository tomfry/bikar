import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Every ridden road's corners are ridable: no tighter than the map's minimum radius (16 m on Velora, 10 m on real
/// streets), no sudden change of direction, and branches leave and rejoin the main road along it. Also prints a survey.
@MainActor struct CornerSurvey {
    /// Circumradius of three points (infinite when they're in a line).
    static func radius(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        let ab = simd_distance(a, b), bc = simd_distance(b, c), ca = simd_distance(c, a)
        let cross = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
        return cross < 1e-6 ? .infinity : ab * bc * ca / (2 * cross)
    }

    struct Worst { var r: Float = .infinity; var s: Double = 0; var jump: Float = 0; var jumpS: Double = 0; var tight = 0 }

    static func survey(_ l: RoutePolyline) -> Worst {
        var w = Worst()
        let n = l.count
        guard n > 6 else { return w }
        // Radius over a 10 m chord either side (2 steps), and the turn between consecutive 5 m steps.
        var inTight = false
        for i in 2..<(n - 2) {
            let r = radius(l.xz[i - 2], l.xz[i], l.xz[i + 2])
            if r < w.r { w.r = r; w.s = Double(i) * RoutePolyline.step }
            if r < 15 { if !inTight { w.tight += 1 }; inTight = true } else { inTight = false }
            let d0 = simd_normalize(l.xz[i] - l.xz[i - 1]), d1 = simd_normalize(l.xz[i + 1] - l.xz[i])
            let turn = acos(min(max(simd_dot(d0, d1), -1), 1)) * 180 / .pi
            if turn > w.jump { w.jump = turn; w.jumpS = Double(i) * RoutePolyline.step }
        }
        return w
    }

    @Test func corners() {
        for d in MapLibrary.all {
            let type = d.suits.first ?? .hilly
            let c = CourseGenerator.make(CourseRequest(type: type, durationMin: 60, seed: 5, mapID: d.id), ftp: 250, mass: 87)
            let r = WorldModel(course: c, choice: SceneryChoice()).route
            var lines: [(String, RoutePolyline)] = [("main", r.main)]
            for f in r.lapForks(of: c) { if let b = r.branches[f.id] { lines.append(("fork\(f.id)", b)) } }
            let minR: Float = d.isVelora || d.streets.isEmpty ? 16 : 10
            for (name, l) in lines {
                let w = Self.survey(l)
                #expect(w.r > minR * 0.9, "\(d.id) \(name): a \(w.r) m corner at \(w.s) m")
                #expect(w.jump < 36, "\(d.id) \(name): turns \(w.jump)° in one 5 m step at \(w.s) m")
                let p = l.position(w.s)
                print(String(format: "[corner] %@ %@ len %.0f  minR %.1f m at s=%.0f (%.0f,%.0f)  tight<15m: %d  maxStepTurn %.1f° at s=%.0f",
                             d.id, name, l.length, w.r, w.s, p.x, p.y, w.tight, w.jump, w.jumpS))
            }
            // The junctions: how sharply each branch leaves and rejoins the main road.
            for f in r.lapForks(of: c) {
                guard let b = r.branches[f.id] else { continue }
                let out = acos(min(max(simd_dot(r.main.direction(f.start), b.direction(4)), -1), 1)) * 180 / .pi
                let back = acos(min(max(simd_dot(r.main.direction(f.start + f.mainLength), b.direction(b.length - 4)), -1), 1)) * 180 / .pi
                print(String(format: "[corner] %@ fork%d junction angles: leave %.0f°, rejoin %.0f°", d.id, f.id, out, back))
                #expect(out < 70 && back < 70, "\(d.id) fork \(f.id): leaves at \(out)°, rejoins at \(back)°")
                if out > 45 {
                    let md = r.main.direction(f.start), j = r.main.position(f.start)
                    let pts = (0..<30).map { k -> String in
                        let q = b.xz[k] - j
                        return String(format: "(%.0f,%.0f)", simd_dot(q, md), md.x * q.y - md.y * q.x)
                    }.joined(separator: " ")
                    print("[corner]   along/across from the junction: \(pts)")
                }
            }
        }
    }
}
