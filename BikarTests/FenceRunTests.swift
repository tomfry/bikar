import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The roadside's fences and walls (`RouteDressing.fence` and `wall`, along the country's roads and a village's lanes)
/// run on unbroken: each length meets the next end to end, round the bends and up the climbs, and a run stops only where
/// something is in its way (a junction, a bridge, a village, the race's furniture, a scene's ground). Never a length, a
/// gap, a length (the walk takes 2 m steps, so 3 m lengths asked for every 3 m would come round every 6), nor walls
/// with a slit every 4 m. And one post stands at each join, not two. Prints each map's runs (`[fences]`), and where the
/// main road's long ones are along the lap, for screenshots.
@Suite(.serialized)
struct FenceRunTests {
    /// One length of wall or fence: its two ends on the ground.
    struct Length {
        var a: SIMD2<Float>
        var b: SIMD2<Float>
    }

    static func world(_ map: String) -> WorldModel { ClashTests.world(map, race: false) }

    /// Every length of wall and fence along a map's ridden roads, by road and kind (`"-1 fence"`: the main road's), from
    /// their footprints.
    static func lengths(_ w: WorldModel) -> [String: [Length]] {
        let roads = RouteDressing.roads(w)
        let jobs = RouteDressing.jobs(w).filter { roads[$0.road].id < 1000 }
        let box = LockedBox<[String: [Length]]>([:])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let job = jobs[i]
            let ch = RouteDressing.buildChunk(w, job, units: .metric, record: true)
            var found: [String: [Length]] = [:]
            for f in ch.footprints ?? [] where f.system == .street && (f.kind == "fence" || f.kind == "wall") {
                // A run's (or a box's) length lies along its own z, (sin yaw, cos yaw).
                let along = SIMD2(sin(f.yaw), cos(f.yaw)) * f.half.y
                found["\(roads[job.road].id) \(f.kind)", default: []].append(Length(a: f.centre - along, b: f.centre + along))
            }
            box.withLock { all in for (k, v) in found { all[k, default: []] += v } }
        }
        return box.withLock { $0 }
    }

    /// The gaps in a set of lengths: an end with the end of another length in line with it near it, but not touching,
    /// and less than a length (`reach`) on from it along the road (`along`: where an end is along it). A whole length
    /// left out, where something stands in the way, is a break, not a gap, even on the inside of a bend, where its ends
    /// are nearer than that; and a fence across a hairpin from another isn't in line with it. And the runs, as how many
    /// lengths each has. Each gap is where it is along the road and how long.
    static func survey(_ list: [Length], reach: Float = 3.5, along: (SIMD2<Float>) -> Float? = { _ in nil }) -> (gaps: [(s: Float, gap: Float)], runs: [Int]) {
        let ends = list.flatMap { [$0.a, $0.b] }
        func axis(_ i: Int) -> SIMD2<Float> {
            let d = list[i].b - list[i].a
            return simd_length(d) > 1e-3 ? simd_normalize(d) : .zero
        }
        var gaps: [(s: Float, gap: Float)] = []
        // Lengths joined end to end, for the runs (a union of each with the one its end touches).
        var parent = Array(list.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for (i, e) in ends.enumerated() {
            var nearest = Float.greatestFiniteMagnitude, other = -1
            for (j, q) in ends.enumerated() where j / 2 != i / 2 {
                let d = simd_distance(e, q)
                guard d < nearest else { continue }
                // In line: the two lengths run the same way, and the gap between them runs along them.
                if d >= 0.02, abs(simd_dot(axis(i / 2), axis(j / 2))) < 0.9 || abs(simd_dot((q - e) / d, axis(i / 2))) < 0.9 { continue }
                nearest = d
                other = j
            }
            if nearest < 0.02 {
                parent[root(i / 2)] = root(other / 2)
            } else if nearest < reach {
                let s0 = along(e), s1 = along(ends[other])
                let road = s0.flatMap { a in s1.map { abs($0 - a) } } ?? nearest
                if road < reach { gaps.append((s0 ?? 0, road)) }
            }
        }
        var sizes: [Int: Int] = [:]
        for i in list.indices { sizes[root(i), default: 0] += 1 }
        return (gaps, sizes.values.sorted(by: >))
    }

    /// Where along `road` the end of a length at `p` is: the step of the roadside's walk (every 2 m, and the road's
    /// end) whose frame it was laid out from, a wall's or a fence's way out from it, on either side. (The nearest point
    /// of the road's line isn't it on a bend: off the outside of a corner of the line, the nearest point is the corner.)
    static func along(_ road: RouteDressing.Road, _ p: SIMD2<Float>) -> Double {
        let line = road.line
        func d(_ s: Double) -> Float { simd_distance_squared(line.position(min(max(s, 0), line.length)), p) }
        let near = stride(from: 0.0, through: line.length, by: 2).min { d($0) < d($1) } ?? 0
        var steps = Array(stride(from: max(near - 8, 0), through: min(near + 8, line.length), by: 2))
        if line.length - near < 10 { steps.append(line.length) }
        let hw = RouteMap.halfWidth
        func miss(_ s: Double) -> Float {
            let f = road.frame(s)
            return [Float(-1), 1].flatMap { side in [hw + 2.4, hw + 2.6].map { o in
                simd_distance(SIMD2(f.p.x, f.p.z) + f.r * side * o, p)
            } }.min()!
        }
        return steps.min { miss($0) < miss($1) } ?? near
    }

    @Test(arguments: ["lakeside", "corona", "eight"])
    func wallsAndFencesRunOnUnbroken(_ map: String) throws {
        let w = Self.world(map)
        let all = Self.lengths(w)
        var fenced = 0
        for key in all.keys.sorted() {
            let list = all[key]!
            // Where an end is along its own road (the key's first word).
            let id = Int(key.split(separator: " ")[0])!
            let road = try #require(RouteDressing.roads(w).first { $0.id == id })
            let (gaps, runs) = Self.survey(list) { p in Float(Self.along(road, p)) }
            fenced += list.count
            let metres = list.reduce(Float(0)) { $0 + simd_distance($1.a, $1.b) }
            print("[fences] \(map) road \(key): \(list.count) lengths, \(Int(metres)) m in \(runs.count) runs (longest \(runs.first ?? 0) lengths, "
                  + "\(String(format: "%.1f", Float(list.count) / Float(max(runs.count, 1)))) on average), \(gaps.count) gaps")
            #expect(gaps.isEmpty, "\(map) road \(key): \(gaps.count) gaps between lengths, e.g. \(gaps.prefix(5).map { String(format: "%.2f m at %.0f m", $0.gap, $0.s) })")
            // Runs, not lone lengths.
            #expect(Float(list.count) / Float(max(runs.count, 1)) > 4, "\(map) road \(key): \(runs.count) runs of \(list.count) lengths")
        }
        #expect(fenced > 40, "\(map): only \(fenced) lengths of wall or fence")
        // Where the main road's long fences and walls are, along its line (`-bikar-skip`), and on which side.
        let road = RouteDressing.roads(w)[0]
        let line = road.line
        let samples = stride(from: 0.0, to: line.length, by: 1.0).map { ($0, line.position($0)) }
        for kind in ["fence", "wall"] {
            guard let lengths = all["\(road.id) \(kind)"] else { continue }
            let at = lengths.map { f -> (s: Double, side: Float) in
                let near = samples.min { simd_distance_squared($0.1, f.a) < simd_distance_squared($1.1, f.a) }!
                return (near.0, simd_dot(f.a - near.1, line.right(near.0)) < 0 ? -1 : 1)
            }.sorted { $0.s < $1.s }
            var runs: [(Double, Double, Float)] = []
            for q in at {
                if let last = runs.last, q.s - last.1 <= 6, q.side == last.2 { runs[runs.count - 1].1 = q.s } else { runs.append((q.s, q.s, q.side)) }
            }
            let long = runs.filter { $0.1 - $0.0 > 80 }.prefix(6).map { "\(Int($0.0))–\(Int($0.1)) m \($0.2 < 0 ? "left" : "right")" }
            print("[fences] \(map): the main road's long \(kind)s: " + long.joined(separator: ", "))
        }
    }

    /// A run of three lengths has four posts, one at each end and one at each join: none doubled where two meet.
    @Test func onePostAtEachJoin() throws {
        let w = Self.world("lakeside")
        let road = RouteDressing.roads(w)[0]
        var ch = RouteDressing.Chunk()
        let s0 = 300.0
        for k in 0..<3 {
            RouteDressing.fence(&ch, w, road.frame(s0 + Double(k) * 4), road.frame(s0 + Double(k + 1) * 4), side: -1, startPost: k == 0)
        }
        // (Each length is a model's copy: its far version is what the chunk's mesh is given.)
        #expect(ch.furniture.count == 3)
        _ = Furniture.lay(&ch)
        // The posts' feet: what's under the ground (the rails are half a metre over it).
        let feet = ch.props.positions.filter { $0.y < w.ground($0.x, $0.z).h }
        var posts: [(at: SIMD2<Float>, corners: Int)] = []
        for v in feet {
            let q = SIMD2(v.x, v.z)
            if let i = posts.firstIndex(where: { simd_distance($0.at, q) < 0.3 }) { posts[i].corners += 1 } else { posts.append((q, 1)) }
        }
        #expect(posts.count == 4, "\(posts.count) posts")
        // A post's box has four sides, each with two feet: eight, or sixteen where two stand in one place.
        #expect(posts.allSatisfy { $0.corners == 8 }, "\(posts.map(\.corners))")
    }

    /// A wall's pieces are drawn as `MeshData.box` draws a box: each face wound the same way round seen from outside. And
    /// lengths that meet share their corners exactly.
    @Test func aWallsFacesFaceOut() throws {
        let w = Self.world("eight")
        let road = RouteDressing.roads(w)[0]
        /// Which way round each triangle winds, seen from outside the solid (its middle).
        func windings(_ m: MeshData) -> [Bool] {
            let middle = m.positions.reduce(SIMD3<Float>.zero, +) / Float(m.positions.count)
            return stride(from: 0, to: m.indices.count, by: 3).map { i in
                let a = m.positions[Int(m.indices[i])], b = m.positions[Int(m.indices[i + 1])], c = m.positions[Int(m.indices[i + 2])]
                return simd_dot(simd_cross(b - a, c - a), (a + b + c) / 3 - middle) > 0
            }
        }
        var box = MeshData()
        box.box(SIMD3(3, 1, -2), SIMD3(0.7, 1.15, 4), yaw: 0.4, .one)
        let way = try #require(Set(windings(box)).first)
        #expect(Set(windings(box)).count == 1)
        // Two lengths round a bend, each on its own.
        var corners: [[SIMD3<Float>]] = []
        for k in 0..<2 {
            var ch = RouteDressing.Chunk()
            RouteDressing.wall(&ch, w, road.frame(800 + Double(k) * 4), road.frame(804 + Double(k) * 4), side: 1)
            // Its body first (`block`: four faces and a top), then the cope's stones.
            var body = MeshData()
            body.positions = Array(ch.props.positions.prefix(20))
            body.indices = Array(ch.props.indices.prefix(30))
            #expect(Set(windings(body)) == [way], "length \(k): \(windings(body))")
            #expect(ch.props.positions.count > 20, "a cope along its top")
            corners.append(ch.props.positions)
        }
        // The first's far end is the second's near end, corner for corner.
        let shared = corners[0].filter { p in corners[1].contains(p) }
        // Two feet and two tops of the body, and the cope's foot over them.
        #expect(Set(shared.map { "\($0)" }).count >= 4, "\(Set(shared.map { "\($0)" }).count) corners shared")
    }

    /// A wall is drawn in the book's building material, its top uneven, and where its run ends it's lower or built up,
    /// never the same height cut off square.
    @Test func aWallsEndsAreFinished() throws {
        let w = Self.world("eight")
        let road = RouteDressing.roads(w)[0]
        let look = try #require(VergeLook.book?.walls)
        var tops = Set<Int>(), low = 0, built = 0
        for k in 0..<60 {
            let s = 400 + Double(k) * 12
            let f = road.frame(s), g = road.frame(s + 4)
            var plain = RouteDressing.Chunk(), ended = RouteDressing.Chunk()
            RouteDressing.wall(&plain, w, f, g, side: 1)
            RouteDressing.wall(&ended, w, f, g, side: 1, ends: (start: true, stop: false))
            #expect(plain.props.uvs.allSatisfy { $0.y < -15.5 }, "stone on every face")
            // How high it stands within a hand of its first end.
            let at = RouteDressing.off(f, 1, RouteMap.halfWidth + 2.4), ground = w.ground(at.x, at.z).h
            func high(_ ch: RouteDressing.Chunk) -> Float {
                ch.props.positions.filter { simd_distance(SIMD2($0.x, $0.z), SIMD2(at.x, at.z)) < 0.45 }.map(\.y).max()! - ground
            }
            let a = high(plain), b = high(ended)
            #expect(a > look.height - look.wander - 0.1 && a < look.height + look.wander + 0.45, "\(a) m high")
            tops.insert(Int(a * 50))
            if b < a - 0.2 { low += 1 } else if b >= look.height + look.pier - 0.05 { built += 1 }
        }
        #expect(tops.count > 5, "an uneven top: \(tops)")
        #expect(low > 10 && built > 10 && low + built == 60, "\(low) ends fallen, \(built) built square")
    }

    /// A field's boundary is the same whichever chunk asks, changes only between whole lengths, and each country has its
    /// own: hedges in the temperate, none in the Alps.
    @Test func boundariesFollowTheirCountry() throws {
        let book = try #require(VergeLook.book?.boundaries)
        var starts: [Double] = []
        var last = RouteDressing.FieldBoundaries.stretch(book, road: -1, side: 1, 0)
        for s in stride(from: 2.0, to: 20_000, by: 2) {
            let i = RouteDressing.FieldBoundaries.stretch(book, road: -1, side: 1, s)
            #expect(i == last || i == last + 1)
            if i != last { starts.append(s) }
            last = i
        }
        #expect(starts.allSatisfy { Int($0) % 4 == 0 })
        for (a, b) in zip(starts, starts.dropFirst()) { #expect(b - a >= book.every - book.wander && b - a <= book.every + book.wander) }
        func kinds(_ flavour: String) -> Set<String> {
            Set((0..<200).compactMap { RouteDressing.FieldBoundaries.pick(book.right[flavour]!, Float($0) / 200).map { "\($0)" } })
        }
        #expect(kinds("temperate") == ["wall", "fence", "hedge"])
        #expect(kinds("alpine") == ["wall", "fence"])
    }

    /// A map's own wall at the verge keeps the country's off it (its placements' `clear`), on its own side of the road and
    /// for its own length only.
    @Test func aMapsOwnWallTakesTheVerge() {
        let w = Self.world("eight")
        let road = RouteDressing.roads(w)[0]
        let at = RouteDressing.off(road.frame(602), 1, RouteMap.halfWidth + 2.4)
        var plan = MapPlacements.Plan()
        #expect(!RouteDressing.FieldBoundaries.kept(plan, road, 600, 1))
        let p = SIMD2(at.x, at.z)
        for i in -1...1 { for j in -1...1 {
            plan.clearings[SIMD2(Int32((p.x / 64).rounded(.down)) + Int32(i), Int32((p.y / 64).rounded(.down)) + Int32(j))] = [(p, 3)]
        } }
        #expect(RouteDressing.FieldBoundaries.kept(plan, road, 600, 1))
        #expect(!RouteDressing.FieldBoundaries.kept(plan, road, 600, -1))
        #expect(!RouteDressing.FieldBoundaries.kept(plan, road, 620, 1))
    }

    /// The run's bookkeeping: a length that starts where the last one built on its side ended carries the run on (no
    /// post at its start); one after a break, or after a length that wasn't built, starts a run of its own.
    @Test func aRunCarriesOnFromTheLastLengthBuilt() {
        var run = RouteDressing.FenceRun()
        var posts: [Bool] = []
        func lay(_ side: Float, _ s: Double, built: Bool = true) { run.lay(side, from: s, to: s + 4) { posts.append($0); return built } }
        lay(-1, 0); lay(-1, 4); lay(1, 4); lay(-1, 8)
        lay(-1, 16)
        lay(-1, 20, built: false); lay(-1, 24)
        #expect(posts == [true, false, true, false, true, false, true])
    }
}
