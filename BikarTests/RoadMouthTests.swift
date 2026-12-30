import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld
@testable import BikarCore

/// Where roads meet, the road that's drawn: one paved surface through every fork's mouth and every junction of every
/// built-in map, with the ground under all of it. Measured on the meshes themselves (`RouteDressing.surface`) and on the
/// ground as the terrain draws it.
@Suite(.serialized)
struct RoadMouthTests {
    static let maps = ProcessInfo.processInfo.environment["MOUTH_MAPS"].map { $0.split(separator: ",").map(String.init) } ?? MapLibrary.all.map(\.id)

    /// The road's surface round one meeting, to look up by place.
    struct Paved {
        var cells: [SIMD2<Int32>: [Int]] = [:]
        var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []

        init(_ w: WorldModel, round at: SIMD3<Float>, within r: Float) {
            let c = SIMD2(at.x, at.z)
            let near = w.index.pieces(near: c, within: r + 12)
            for road in RouteDressing.roads(w) {
                let s = near.filter { $0.line == road.id }.map { Double($0.s) }.sorted()
                guard var a = s.first else { continue }
                var spans: [(Double, Double)] = [], last = a
                for x in s.dropFirst() { if x - last > 20 { spans.append((a, last)); a = x }; last = x }
                spans.append((a, last))
                for (a, b) in spans {
                    var ch = RouteDressing.Chunk()
                    RouteDressing.surface(w, road, max(a - 6, 0), min(b + 6, road.line.length), &ch)
                    add(ch.road, at.y)
                }
            }
        }

        private mutating func add(_ m: MeshData, _ y: Float) {
            for t in stride(from: 0, to: m.indices.count - 2, by: 3) {
                let i = (0..<3).map { Int(m.indices[t + $0]) }
                // The carriageway: not the skirts, whose place across the road is past its edge.
                guard i.allSatisfy({ k in let x = m.uvs[k].x; return abs(x - 4 * (x / 4).rounded()) < 1.05 }) else { continue }
                let p = i.map { m.positions[$0] }
                guard abs(p[0].y - y) < 4 else { continue }
                let lo = simd_min(simd_min(p[0], p[1]), p[2]), hi = simd_max(simd_max(p[0], p[1]), p[2])
                for cx in Int32(lo.x.rounded(.down))...Int32(hi.x.rounded(.down)) {
                    for cz in Int32(lo.z.rounded(.down))...Int32(hi.z.rounded(.down)) { cells[SIMD2(cx, cz), default: []].append(tris.count) }
                }
                tris.append((p[0], p[1], p[2]))
            }
        }

        /// The highest carriageway over a point.
        func top(_ q: SIMD2<Float>) -> Float? {
            var best: Float?
            for t in cells[SIMD2(Int32(q.x.rounded(.down)), Int32(q.y.rounded(.down)))] ?? [] {
                let (a, b, c) = tris[t]
                let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                guard abs(d) > 1e-7 else { continue }
                let u = ((b.z - c.z) * (q.x - c.x) + (c.x - b.x) * (q.y - c.z)) / d
                let v = ((c.z - a.z) * (q.x - c.x) + (a.x - c.x) * (q.y - c.z)) / d
                // Inside it, or within 2 mm (these are Floats, kilometres from the middle, and some rows are centimetres apart).
                func out(_ share: Float, _ p: SIMD3<Float>, _ q: SIMD3<Float>) -> Float { share * abs(d) / max(simd_distance(SIMD2(p.x, p.z), SIMD2(q.x, q.z)), 1e-4) }
                guard out(u, b, c) > -0.002, out(v, a, c) > -0.002, out(1 - u - v, a, b) > -0.002 else { continue }
                let y = a.y * u + b.y * v + c.y * (1 - u - v)
                best = max(best ?? y, y)
            }
            return best
        }
    }

    /// How many flared corners have the ground, or a step, showing on them.
    static func flares(_ w: WorldModel) -> Int {
        let plan = RoadJunctions.of(w), drawn = Landmarks.CityBuild.DrawnGround(w)
        var bad = 0
        for (id, m) in plan.roads.sorted(by: { $0.key < $1.key }) {
            for c in m.corners {
                var over: Float = -1, step: Float = 0
                for (i, p) in c.arc.enumerated() {
                    for t: Float in [0, 0.5, 1] {
                        let q = p + (c.inner[i] - p) * t
                        over = max(over, drawn.at(SIMD2(q.x, q.z)) - q.y)
                    }
                    if i > 0 { step = max(step, abs(p.y - c.arc[i - 1].y) - 0.45 * simd_distance(SIMD2(p.x, p.z), SIMD2(c.arc[i - 1].x, c.arc[i - 1].z))) }
                }
                if over > -0.03 || step > 0.05 {
                    bad += 1
                    print("[flare] FAULT road \(id)@\(Int(c.s)) with \(c.minor)@\(Int(c.minorS)): ground \(over) m, step \(step) m at \(c.arc[0])")
                }
            }
        }
        return bad
    }

    struct Fault { var at: [String: SIMD2<Float>] = [:]; var gaps = 0, covered = 0, steps = 0; var step: Float = 0, over: Float = 0; var n = 0 }

    static func look(_ w: WorldModel, _ m: RoadJunctions.Meeting, _ drawn: Landmarks.CityBuild.DrawnGround) -> Fault {
        // (Where one runs in at a shallow angle, as far as the two run together.)
        let r: Float = m.angle < 35 ? 48 : 16, c = SIMD2(m.at.x, m.at.z)
        let paved = Paved(w, round: m.at, within: r)
        var f = Fault()
        let n = Int(r * 2)
        for i in -n...n {
            for j in -n...n {
                let q = c + SIMD2(Float(i), Float(j)) * 0.5
                guard simd_distance(q, c) < r else { continue }
                // On a carriageway at this level, not past an open road's end.
                let on = w.index.pieces(near: q, within: RouteMap.halfWidth - 0.15).contains { p in
                    let l = w.route.line(p.line)
                    guard abs(p.height - m.at.y) < 2.5 else { return false }
                    // (The road as it's drawn, a curve through its points, and not past its ends: a line's last piece runs on
                    // past its end, to interpolate by.)
                    let near = stride(from: Double(p.s) - 3, through: Double(p.s) + 3, by: 0.1).filter { $0 >= 0 && $0 <= l.length }
                        .min { simd_distance_squared(l.position($0), q) < simd_distance_squared(l.position($1), q) }
                    guard let near else { return false }
                    // (A lap that turns on its start line has that corner rounded about it, not squared.)
                    if l.closed, min(near, l.length - near) < 3, simd_distance(l.position(0), q) > RouteMap.halfWidth - 0.15 { return false }
                    return simd_distance(l.position(near), q) < RouteMap.halfWidth - 0.15 && (l.closed || (near > 0.05 && near < l.length - 0.05))
                }
                guard on else { continue }
                // Further along a shallow one, only while the two are side by side.
                if simd_distance(q, c) > 16 {
                    let near = w.index.pieces(near: q, within: 20)
                    guard near.contains(where: { $0.line == m.major }), near.contains(where: { $0.line == m.minor }) else { continue }
                }
                f.n += 1
                guard let y = paved.top(q) else { f.gaps += 1; f.at["open"] = q - c; continue }
                let g = drawn.at(q) - y
                if g > -0.03 { if f.covered == 0 { print("[cover] \(q) paved \(y) world \(w.ground(q.x, q.y).h) drawn \(g + y) near \(w.index.pieces(near: q, within: 15).map { "\($0.line)@\(Int($0.s)) h\($0.height) d\($0.dist)" })") }; if g > f.over || f.at["covered"] == nil { f.at["covered"] = q - c }; f.covered += 1; f.over = max(f.over, g) }
                for d in [SIMD2<Float>(0.1, 0), SIMD2(0, 0.1)] {
                    guard let z = paved.top(q + d) else { continue }
                    // (A road drawn climbing 40 % rises 4 cm in 10.)
                    if abs(z - y) > 0.12 { if abs(z - y) > f.step { f.at["step"] = q - c }; f.steps += 1; f.step = max(f.step, abs(z - y)) }
                }
            }
        }
        return f
    }

    /// Every fork and junction on every built-in map: tarmac all over the mouth, the ground under it, and no step from one
    /// road's surface to the other's.
    @Test func everyMouthIsOnePavedSurface() {
        for id in Self.maps {
            let w = ClashTests.world(id, race: true)
            let meetings = RoadJunctions.of(w).meetings.filter { $0.kind != .street }
            let found = LockedBox([(Int, Fault)]())
            DispatchQueue.concurrentPerform(iterations: meetings.count) { i in
                let f = Self.look(w, meetings[i], Landmarks.CityBuild.DrawnGround(w))
                found.withLock { $0.append((i, f)) }
            }
            var bad = 0
            for (i, f) in found.withLock({ $0 }).sorted(by: { $0.0 < $1.0 }) {
                let m = meetings[i]
                let name = "\(id) \(m.kind.rawValue) \(m.major)@\(Int(m.majorS)) \(m.minor)@\(Int(m.minorS)) angle \(Int(m.angle)) at \(Int(m.at.x)),\(Int(m.at.z))"
                let fault = f.gaps > 0 || f.covered > 0 || f.steps > 0
                if fault { bad += 1 }
                print("[mouth] \(fault ? "FAULT" : "ok") \(name): \(f.n) points, \(f.gaps) open, \(f.covered) covered (\(f.over) m), \(f.steps) steps (\(f.step) m) \(f.at.map { "\($0.key) \($0.value.x),\($0.value.y)" }.sorted().joined(separator: " "))")
            }
            print("[mouths] \(id): \(meetings.count) meetings, \(bad) faulty")
            #expect(bad == 0, "\(id): \(bad) of \(meetings.count) meetings")
            // Every junction met square on has its corners rounded, each flare with the ground under it.
            #expect(Self.flares(w) == 0, "\(id)'s flared corners")
            if let dir = ProcessInfo.processInfo.environment["MOUTH_DUMP"] {
                var out = "{\"meet\":[" + meetings.map { "[\($0.major),\($0.majorS),\($0.minor),\($0.minorS),\($0.angle),\($0.at.x),\($0.at.y),\($0.at.z),\"\($0.kind.rawValue)\"]" }.joined(separator: ",") + "],\"lines\":{"
                out += w.route.lines.map { id, l in "\"\(id)\":{\"len\":\(l.length),\"closed\":\(l.closed),\"p\":[" + (0..<l.count).map { "[\(l.xz[$0].x),\(l.xz[$0].y),\(l.h[$0])]" }.joined(separator: ",") + "]}" }.joined(separator: ",") + "}}"
                try? out.write(toFile: "\(dir)/\(id).json", atomically: true, encoding: .utf8)
            }
        }
    }

    /// Where the ground lies well under a road's edge (it keeps to the lower of two that meet), the edge falls to it as a bank
    /// you could walk down, its foot in the earth and off every carriageway (in a mouth it goes no further out than the
    /// plain skirt), never a bare wall.
    @Test func aDeepEdgeIsABankNotAWall() {
        let w = ClashTests.world("islands", race: false), marks = RoadJunctions.of(w), hw = RouteMap.halfWidth
        var banks = 0, steep = 0
        for road in RouteDressing.roads(w) {
            let m = marks.marks(road.id)
            for s in stride(from: 0.0, to: road.line.length, by: 20) {
                for side: Float in [-1, 1] where !m.open(side, s) {
                    let f = road.frame(s), out = f.r * side
                    var e = f.p + SIMD3(out.x, 0, out.y) * hw
                    e.y -= m.drop(s, side)
                    guard let b = RouteDressing.bank(w, e, out, w.ground(e.x + out.x * 1.6, e.z + out.y * 1.6)) else { continue }
                    banks += 1
                    let q = SIMD2(b.foot.x, b.foot.z)
                    let g = w.ground(q.x, q.y).h
                    #expect(b.foot.y < g || e.y - b.foot.y > 6.9)
                    let wide = simd_distance(q, SIMD2(e.x, e.z))
                    #expect(w.index.nearest(q, within: hw) == nil || wide < 0.51)
                    // (Down to a metre: a road on an embankment has the ground's own slope below it.)
                    if e.y - g < 1, (e.y - g) / wide > 1 { steep += 1 }
                }
            }
        }
        print("[bank] \(banks) banks, \(steep) steeper than 45 degrees")
        #expect(banks > 50)
        #expect(Double(steep) < Double(banks) * 0.02)
    }
}
