import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Every road of the island, on every route, against the ground as it's drawn beside it: a report of where a road is
/// covered, hangs, stands in water or meets another at a step, to look at in pictures (TEST_RUNNER_BIKAR_SURVEY=1; one or
/// more maps' with TEST_RUNNER_BIKAR_SURVEY=geant,corona).
@Suite(.serialized) struct IslandSurvey {
    static let asked = ProcessInfo.processInfo.environment["BIKAR_SURVEY"]
    static let maps = asked.map { $0 == "1" ? MapLibrary.all.filter(\.isVelora).map(\.id) : $0.split(separator: ",").map(String.init) } ?? []

    /// Neighbouring faults of one kind on one road, as one line.
    struct Spans {
        var open: [String: (line: Int, from: Double, to: Double, worst: Float, at: Double)] = [:]
        var out: [(kind: String, line: Int, from: Double, to: Double, worst: Float, at: Double)] = []
        mutating func note(_ kind: String, _ line: Int, _ s: Double, _ v: Float) {
            if var o = open[kind], o.line == line, s - o.to < 30 {
                o.to = s
                if v > o.worst { o.worst = v; o.at = s }
                open[kind] = o
            } else {
                close(kind)
                open[kind] = (line, s, s, v, s)
            }
        }
        mutating func close(_ kind: String) {
            if let o = open[kind] { out.append((kind, o.line, o.from, o.to, o.worst, o.at)) }
            open[kind] = nil
        }
        mutating func finish() { for k in Array(open.keys) { close(k) } }
    }

    static func survey(_ w: WorldModel, extras: Bool) -> Spans {
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var spans = Spans()
        let wl = w.waterLevel ?? -.infinity
        for (id, line) in w.route.lines where id < 1000 || extras {
            var before: [Float: Float] = [:], grade: Float?
            for s in stride(from: 0, to: line.length, by: 4) {
                let p = line.position(s), r = line.right(s), h = line.height(s)
                let span = w.inSpan(p), deck = w.onDeck(p) || w.inTunnel(p)
                for a: Float in [-4.9, -2.5, 0, 2.5, 4.9] {
                    let q = p + r * a
                    guard let hit = w.index.nearest(q, within: RouteMap.halfWidth + 1) else { continue }
                    let poke = drawn.at(q) - hit.height
                    if poke > 0.02, !deck { spans.note("covered", id, s, poke) }
                }
                for side: Float in [-1, 1] {
                    // The road's edge over the ground just past it, and the steepest the ground is drawn beside it.
                    if !deck {
                        let q = p + r * (6 * side)
                        if let hit = w.index.nearest(q, within: 7), hit.dist > 5.5, hit.line == id, abs(Double(hit.s) - s) < 15 {
                            let hang = hit.height - drawn.at(q)
                            if hang > 0.9 { spans.note("hangs", id, s, hang) }
                        }
                    }
                    guard !span else { continue }
                    var last: Float?
                    for d in stride(from: Float(8), through: 60, by: 2) {
                        let q = p + r * (d * side)
                        guard let near = w.index.nearest(q, within: 80), near.dist > d - 1.5 else { break }
                        let g = drawn.at(q)
                        if let l = last, abs(g - l) / 2 > 2.4, g > wl { spans.note("cliff", id, s, abs(g - l) / 2) }
                        last = g
                    }
                    let q = p + r * (10 * side)
                    if let near = w.index.nearest(q, within: 12), near.dist > 9 {
                        let off = drawn.at(q) - near.height
                        if let b = before[side], abs(off - b) > 2.2 { spans.note("step", id, s, abs(off - b)) }
                        before[side] = off
                    } else { before[side] = nil }
                }
                if !span, h < wl + 1 { spans.note("low", id, s, wl + 1 - h) }
                if !deck, let k = w.lakes.first(containing: p) { spans.note("lake", id, s, 1 + w.lakeLevels[k] - h) }
                let g = (line.height(min(s + 4, line.length)) - h) / 4
                if let was = grade, abs(g - was) > 0.1 { spans.note("kink", id, s, abs(g - was)) }
                grade = g
                for m in w.index.pieces(near: p, within: 3) where m.line != id && abs(m.height - h) > 0.12 && !span {
                    spans.note("junction", id, s, abs(m.height - h))
                }
            }
        }
        spans.finish()
        return spans
    }

    @Test(.enabled(if: IslandSurvey.asked != nil, "a report, run when asked for"), arguments: IslandSurvey.maps)
    func report(_ map: String) {
        let w = ClashTests.world(map, race: false)
        let o = w.course.request.design
        var tally: [String: Int] = [:]
        for f in Self.survey(w, extras: map == "tour" || map == "lakeside").out {
            tally[f.kind, default: 0] += 1
            let p = w.route.line(f.line).position(f.at), m = (p - w.route.world(o.unit(metres: .zero)))
            print(String(format: "[island] %@ %@ line %d %.0f-%.0f worst %.2f at %.0f (%.0f,%.0f)", map, f.kind, f.line, f.from, f.to, f.worst, f.at, m.x, m.y))
        }
        print("[island] \(map) all: \(tally.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
        // The scenes: how much the ground rises and falls across each one's own ground, and how it stands to the road.
        for site in RoadsideScenes.plan(w).sites where site.road < 0 || w.route.lines.indices.contains(site.road) {
            var lo = Float.greatestFiniteMagnitude, hi = -lo
            for k in 0..<8 {
                let a = Float(k) / 8 * 2 * .pi
                let g = w.ground(site.p.x + cos(a) * site.radius, site.p.y + sin(a) * site.radius).h
                lo = min(lo, g); hi = max(hi, g)
            }
            if hi - lo > 3.4 { print(String(format: "[island] %@ scene %@ road %d s %.0f radius %.0f across %.1f m", map, site.kind, site.road, site.s, site.radius, hi - lo)) }
        }
        // Everything recorded along the ridden roads: how far its foot is over the lowest ground under it, or under the highest.
        let jobs = RouteDressing.jobs(w).filter { RouteDressing.roads(w)[$0.road].id < 1000 }
        let box = LockedBox<[Footprint]>([])
        let some = jobs.count > 200 ? stride(from: 0, to: jobs.count, by: 3).map { jobs[$0] } : jobs
        DispatchQueue.concurrentPerform(iterations: some.count) { i in
            let ch = RouteDressing.buildChunk(w, some[i], units: .metric, record: true)
            box.withLock { $0 += ch.footprints ?? [] }
        }
        let drawn = Landmarks.CityBuild.DrawnGround(w)
        var worst: [String: (n: Int, over: Float, at: String)] = [:]
        for f in box.withLock({ $0 }) where f.system != .scene && f.system != .structure {
            guard !w.inSpan(f.centre, within: 12) else { continue }
            let pts = [f.centre] + (f.circle ? [] : f.corners)
            let gs = pts.map { drawn.at($0) }
            let over = f.y0 - gs.min()!, under = gs.max()! - f.y0
            for (what, v, most) in [("floats", over, Float(0.45)), ("sinks", under, 1.3)] where v > most {
                let key = "\(what) \(f.system.rawValue)/\(f.kind)"
                var e = worst[key] ?? (0, 0, "")
                e.n += 1
                if v > e.over { e.over = v; e.at = ClashTests.place(w, f.centre) }
                worst[key] = e
            }
        }
        for (k, e) in worst.sorted(by: { $0.key < $1.key }) { print(String(format: "[island] %@ %@ ×%d worst %.2f m at %@", map, k, e.n, e.over, e.at)) }
    }
}

/// The coast road's view: nothing but palms is planted on its seaward side.
@Suite struct SeawardViewTests {
    @Test func onlyPalmsStandBetweenTheRoadAndTheSea() {
        let w = ClashTests.world("corniche", race: false)
        var palms = 0
        for (i, job) in RouteDressing.jobs(w).enumerated() where RouteDressing.roads(w)[job.road].id < 0 && i % 2 == 0 {
            for f in RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints ?? [] where f.system == .country && (f.kind == "bush" || f.kind == "palm") {
                guard let hit = w.index.nearest(f.centre, within: 40), hit.line < 0 else { continue }
                let r = w.route.main.right(Double(hit.s)), at = w.route.main.position(Double(hit.s))
                guard let sea = RouteDressing.shoreSide(w, at, r), (simd_dot(f.centre - at, r) > 0) == (sea > 0) else { continue }
                if f.kind == "palm" { palms += 1 } else { Issue.record("a bush at \(Int(hit.s)) m, on the seaward side") }
            }
        }
        #expect(palms > 0)
    }
}
