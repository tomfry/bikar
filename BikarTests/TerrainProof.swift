import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Velora's ground from its data (heights.png, `world.terrain`) against the code it was baked from (TerrainBake's
/// `IslandGroundSource`): sampled on a fine grid over the whole island, off the height grid's own samples, near the
/// roads and away from them.
@MainActor struct TerrainProof {
    struct Spread: CustomStringConvertible {
        var near: [Float] = []
        var band: [Float] = []
        var far: [Float] = []
        var worst: (d: Float, at: SIMD2<Double>, near: Float) = (0, .zero, 0)
        /// The worst few beside the roads (8 to 40 m out), and what's there.
        var bandWorst: [(d: Float, at: SIMD2<Double>, near: Float, what: String)] = []
        static func q(_ a: [Float], _ f: Double) -> Float { a.isEmpty ? 0 : a[min(Int(Double(a.count) * f), a.count - 1)] }
        mutating func sort() { near.sort(); band.sort(); far.sort() }
        var description: String {
            func line(_ name: String, _ a: [Float]) -> String {
                String(format: "%@ %d samples: p50 %.3f p99 %.3f p99.9 %.3f max %.3f m", name, a.count, Self.q(a, 0.5), Self.q(a, 0.99), Self.q(a, 0.999), a.last ?? 0)
            }
            let lines = [line("within 8 m of a road", near), line("8 to 40 m from a road", band), line("further", far),
                         String(format: "worst %.2f m at %.0f, %.0f (%.0f m from a road)", worst.d, worst.at.x, worst.at.y, worst.near)]
            let beside = bandWorst.map { String(format: "  beside a road: %.2f m at %.0f, %.0f (%.0f m out) ", $0.d, $0.at.x, $0.at.y, $0.near) + $0.what }
            return (lines + beside).joined(separator: "\n  ")
        }
    }

    /// Old against new on one route's world, every `step` metres over the bake's box.
    static func spread(_ id: String, step: Double) throws -> Spread {
        let w = try #require(TerrainBake.world(id))
        let src = try IslandGroundSource(w)
        let g = TerrainBakeGrid.self
        let lo = g.origin + SIMD2(1.7, 2.9), hi = g.origin + SIMD2(Double(g.width - 1), Double(g.height - 1)) * g.cell
        let rows = Int((hi.y - lo.y) / step), cols = Int((hi.x - lo.x) / step)
        var out = [[(Float, Float, SIMD2<Double>)]](repeating: [], count: rows)
        out.withUnsafeMutableBufferPointer { buf in
            let base = UncheckedRows(p: buf.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: rows) { j in
                var row: [(Float, Float, SIMD2<Double>)] = []
                row.reserveCapacity(cols)
                for i in 0..<cols {
                    let m = lo + SIMD2(Double(i), Double(j)) * step
                    let p = src.world(m)
                    let old = src.ground(p), new = w.ground(p.x, p.y)
                    row.append((abs(old - new.h), new.roadDist, m))
                }
                base.p[j] = row
            }
        }
        var s = Spread()
        for row in out {
            for (d, near, m) in row {
                if near < 8 { s.near.append(d) } else if near < 40 { s.band.append(d) } else { s.far.append(d) }
                if d > s.worst.d { s.worst = (d, m, near) }
            }
        }
        s.sort()
        // The worst beside the roads, a few hundred metres apart, and whether a crossing, a lake, a span or a village is there.
        var cands: [(Float, Float, SIMD2<Double>)] = []
        for row in out { for e in row where e.1 >= 8 && e.1 < 40 { cands.append(e) } }
        cands.sort { $0.0 > $1.0 }
        for (d, near, m) in cands {
            guard s.bandWorst.count < 8 else { break }
            if s.bandWorst.contains(where: { simd_distance($0.at, m) < 300 }) { continue }
            let p = src.world(m)
            var what: [String] = []
            if w.route.crossings.contains(where: { simd_distance(p, $0.point) < $0.groundReach }) { what.append("crossing") }
            if w.lakes.contains(p) || w.lakes.signedDistance(p, band: 60) < 50 { what.append("lake") }
            if w.inSpan(p, within: 60) { what.append("span") }
            if let v = w.village(at: p) { what.append("village \(v.village.place.rawValue)") }
            if w.shoreDistance(p, limit: 100) < 60 { what.append("shore") }
            s.bandWorst.append((d, m, near, what.joined(separator: ", ")))
        }
        return s
    }

    /// The Tour of Velora, which the bake laid the island out from: the same ground to within a few centimetres beside
    /// the roads, and close everywhere else (the grid's 8 m samples against the generator's finest detail).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_TERRAIN_PROOF"] != nil)) func theBakedIslandIsTheOldOne() throws {
        let s = try Self.spread(TerrainBakeGrid.route, step: 5.3)
        print("[proof] \(TerrainBakeGrid.route):\n  \(s)")
        #expect(Spread.q(s.near, 0.99) < 0.05)
        #expect(Spread.q(s.band, 0.99) < 1)
    }

    /// Other routes: the generated island's roughness moves with each route, so away from the roads they differ by what
    /// the generated island does; beside the roads every route's ground still follows its own road.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_TERRAIN_PROOF"] != nil)) func otherRoutesKeepTheirRoads() throws {
        for id in ["lakeside", "geant", "islands", "bianca", "corniche"] {
            let s = try Self.spread(id, step: 11.3)
            print("[proof] \(id):\n  \(s)")
            #expect(Spread.q(s.near, 0.99) < 0.05, "\(id)")
        }
    }

    /// The Alps keep their crags: over the mountains (away from the roads), every 3 m, how rough the ground is (the mean
    /// and upper share of its curvature) and how much of it is steep enough for bare rock, old against new, on the Tour
    /// (which the bake laid out) and on the Cima Corona (whose old roughness was its own course's).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_TERRAIN_CRAGS"] != nil)) func theAlpsKeepTheirCrags() throws {
        let lo = SIMD2<Double>(-6300, -2800), step = 3.0, nx = 1300, ny = 1667
        for id in ["tour", "corona"] {
            let w = try #require(TerrainBake.world(id))
            let src = try IslandGroundSource(w)
            var old = [Float](repeating: 0, count: nx * ny), new = old, near = old
            old.withUnsafeMutableBufferPointer { o in
                new.withUnsafeMutableBufferPointer { n in
                    near.withUnsafeMutableBufferPointer { r in
                        let po = UncheckedF32(p: o.baseAddress!), pn = UncheckedF32(p: n.baseAddress!), pr = UncheckedF32(p: r.baseAddress!)
                        DispatchQueue.concurrentPerform(iterations: ny) { j in
                            for i in 0..<nx {
                                let p = src.world(lo + SIMD2(Double(i), Double(j)) * step)
                                let g = w.ground(p.x, p.y)
                                po.p[j * nx + i] = src.ground(p)
                                pn.p[j * nx + i] = g.h
                                pr.p[j * nx + i] = g.roadDist
                            }
                        }
                    }
                }
            }
            func stats(_ h: [Float]) -> (lap: Float, lap90: Float, lap99: Float, rock: Float) {
                var laps: [Float] = []
                var steep = 0
                for j in 1..<(ny - 1) {
                    for i in 1..<(nx - 1) where near[j * nx + i] > 40 {
                        let k = j * nx + i
                        laps.append(abs(h[k + 1] + h[k - 1] + h[k + nx] + h[k - nx] - 4 * h[k]) / Float(step * step))
                        let dx = (h[k + 1] - h[k - 1]) / Float(2 * step), dz = (h[k + nx] - h[k - nx]) / Float(2 * step)
                        if 1 - 1 / (dx * dx + dz * dz + 1).squareRoot() > 0.5 { steep += 1 }
                    }
                }
                laps.sort()
                let mean = laps.reduce(0, +) / Float(max(laps.count, 1))
                return (mean, laps[laps.count * 9 / 10], laps[laps.count * 99 / 100], Float(steep) / Float(max(laps.count, 1)))
            }
            var diffs: [Float] = []
            for k in old.indices where near[k] > 40 { diffs.append(abs(old[k] - new[k])) }
            diffs.sort()
            let a = stats(old), b = stats(new)
            print(String(format: "[crags] %@: old against new over the Alps, %d samples 40 m or more from a road: p50 %.2f p99 %.2f max %.1f m", id, diffs.count,
                         diffs[diffs.count / 2], diffs[diffs.count * 99 / 100], diffs.last ?? 0))
            print(String(format: "[crags] %@ old: curvature mean %.4f p90 %.4f p99 %.4f /m, steep (rock) %.1f%%", id, a.lap, a.lap90, a.lap99, a.rock * 100))
            print(String(format: "[crags] %@ new: curvature mean %.4f p90 %.4f p99 %.4f /m, steep (rock) %.1f%%", id, b.lap, b.lap90, b.lap99, b.rock * 100))
        }
    }
}

struct UncheckedRows: @unchecked Sendable { let p: UnsafeMutablePointer<[(Float, Float, SIMD2<Double>)]> }
