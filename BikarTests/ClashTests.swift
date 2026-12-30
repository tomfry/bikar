import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The clash check. Builds the roadside of every map with every footprint recorded (`Footprint`): the race's
/// furniture, vehicles, street furniture, spectators, scenes, landmarks, the terrain's scatter and, in London, the
/// mapped street furniture, trees and buildings. It fails on anything standing in something another system placed,
/// and on two vehicles in each other, unless the pair is one of the few that are meant to overlap (`allowed`).
///
/// On the short maps and London it builds every chunk of every ridden road; on the long ones (and on the island's
/// other roads, which each map carries) every chunk with race furniture, every chunk through a village and one in
/// every few elsewhere. Each map is checked with a race (two laps, power-ups); the default ride as well with
/// `TEST_RUNNER_CLASH_MODES=race,ride` (it takes as long again, so an ordinary test run leaves it out).
@Suite(.serialized)
struct ClashTests {
    /// Overlaps that are meant to be. Kept short: each one is a reason, not a hole.
    static func allowed(_ a: Footprint, _ b: Footprint) -> Bool {
        let pair = Set([a.kind, b.kind])
        // A crowd is a crowd: the race's spectators and the locals stand among each other.
        if pair == ["spectator"] { return true }
        // Ground cover (a bush, a fern, reeds) grows up against anything: a wall, a house, a bench. It never reaches
        // the road's furniture: the scatter keeps hw + 3.5 off the road and out of the race's band.
        let cover: Set<String> = ["bush", "fern", "reed"]
        if (a.system == .terrain && cover.contains(a.kind)) || (b.system == .terrain && cover.contains(b.kind)) { return true }
        // A scene is drawn by its planned ground, which the scatter already keeps out of (by a margin): a tree at the
        // edge of that ground is the scene's own surroundings.
        if Set([a.system, b.system]) == [.scene, .terrain] { return true }
        // A tree in a hedge is a hedgerow.
        if pair == ["tree", "hedge"] { return true }
        return false
    }

    /// Clashes known of and not yet fixed, each with its reason: reported as known issues, not failures.
    static func known(_ a: Footprint, _ b: Footprint) -> Bool {
        // The race's arch, boards or banners against a real city's building: where the real street is narrower than the
        // ridden road (one width everywhere), the building stands where the race's furniture does. Fixing it needs the
        // road's width to follow the street's.
        let pair = [a, b]
        guard let race = pair.first(where: { $0.system == .race }), race.kind != "spectator",
              let other = pair.first(where: { $0.system != .race }) else { return false }
        return other.system == .landmark && other.kind == "building"
    }

    /// Every map (`TEST_RUNNER_CLASH_MAPS=hydepark,neon` with xcodebuild checks just those).
    static let maps = ProcessInfo.processInfo.environment["CLASH_MAPS"].map { $0.split(separator: ",").map(String.init) } ?? MapLibrary.all.map(\.id)

    /// Which courses to check each map with: `race` (the default), `ride`, or both.
    static let modes = ProcessInfo.processInfo.environment["CLASH_MODES"].map { $0.split(separator: ",").map { $0 == "race" } } ?? [true]

    struct Clash {
        var a: Footprint
        var b: Footprint
        var at: String
    }

    static func world(_ map: String, race: Bool) -> WorldModel {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: map)
        var plan = SoloPlan()
        plan.mode = race ? .race : .justRide
        req.solo = plan
        let c = CourseGenerator.make(req, ftp: 250, mass: 80)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    /// The chunks to build: all of the ridden roads on a short map, or on a long one (and on the island's other roads)
    /// those with race furniture, those through a village, and one in every few.
    static func sample(_ w: WorldModel) -> [RouteDressing.Job] {
        let roads = RouteDressing.roads(w)
        let zones = RaceZones.of(w)
        let ridden = roads.filter { $0.id < 1000 }.reduce(0.0) { $0 + $1.line.length }
        let long = ridden > 30_000
        return RouteDressing.jobs(w).filter { job in
            let road = roads[job.road]
            if road.id < 1000 && !long { return true }
            if zones.spans(road: road.id).contains(where: { $0.s1 + 30 > job.a && $0.s0 - 30 < job.b }) { return true }
            if let v = w.velora, stride(from: job.a, to: job.b, by: 40).contains(where: { v.village(at: road.line.position($0)) != nil }) { return true }
            return job.k % (road.id < 1000 ? 3 : 6) == 0
        }
    }

    /// Every footprint near the roads of `jobs` (built in parallel), the terrain's along them, and a real city's own.
    static func footprints(_ w: WorldModel, _ jobs: [RouteDressing.Job]) -> [Footprint] {
        let box = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            box.withLock { $0 += ch.footprints ?? [] }
        }
        // The terrain's tiles under those roads.
        var keys = Set<TileKey>()
        let roads = RouteDressing.roads(w)
        for job in jobs {
            let line = roads[job.road].line
            for s in stride(from: job.a, through: job.b, by: 40) {
                let p = line.position(s)
                for (dx, dz) in [(0, 0), (-16, 0), (16, 0), (0, -16), (0, 16)] as [(Float, Float)] {
                    keys.insert(TileKey(i: Int32(((p.x + dx) / TileBuilder.size).rounded(.down)), j: Int32(((p.y + dz) / TileBuilder.size).rounded(.down))))
                }
            }
        }
        let tiles = Array(keys)
        DispatchQueue.concurrentPerform(iterations: tiles.count) { i in
            let out = TileBuilder.build(w, tiles[i], lod: 0, props: true, record: true)
            box.withLock { $0 += out.footprints ?? [] }
        }
        var all = box.withLock { $0 }
        // A real city: its mapped street furniture and trees, its hand-built landmarks and its stations' signs.
        if let city = w.city, let site = Landmarks.Site.make(w) {
            all += Landmarks.StreetDetail.footprints(w, site, city)
            var trees: [Footprint] = []
            Landmarks.CityBuild.trees(w, site, city, note: { trees.append($0) }) { _, _, _ in }
            all += trees
            for pl in site.placed {
                for r in pl.rects { all.append(Footprint(system: .landmark, kind: pl.kind, centre: r.centre, half: r.half, yaw: r.yaw, y0: pl.low - 2, y1: pl.y + 60)) }
            }
            for st in city.stations {
                let at = Landmarks.stationSpot(w, st.at)
                let y = w.ground(at.x, at.y).h
                all.append(.round(.landmark, "station", SIMD3(at.x, y, at.y), radius: 0.25, height: 4.5))
            }
        }
        // The island's set pieces, by what of them stands on the ground (their lowest three metres).
        if w.velora != nil {
            for piece in SetPieces.plan(w).pieces {
                var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
                // Its lit faces and those in projected textures alike.
                for q in piece.kit.props.positions + piece.kit.textured.values.flatMap(\.positions) where q.y < 3 && q.y > -2 {
                    lo = simd_min(lo, SIMD2(q.x, q.z)); hi = simd_max(hi, SIMD2(q.x, q.z))
                }
                guard lo.x <= hi.x else { continue }
                let mid = (lo + hi) / 2
                let c = cos(piece.yaw), s = sin(piece.yaw)
                let centre = SIMD2(piece.origin.x, piece.origin.z) + SIMD2(mid.x * c + mid.y * s, -mid.x * s + mid.y * c)
                all.append(Footprint(system: .landmark, kind: piece.name, centre: centre, half: (hi - lo) / 2, yaw: piece.yaw,
                                     y0: piece.origin.y - 2, y1: piece.origin.y + piece.height))
            }
        }
        // Only what's near a road (within hw + 15 of a centre line).
        let reach = RouteMap.halfWidth + 15
        return all.filter { w.index.nearest($0.centre, within: reach + $0.radius) != nil }
    }

    /// Every pair that stands in each other: from different systems, or two vehicles; and anything in a real
    /// city's buildings.
    static func clashes(_ w: WorldModel, _ all: [Footprint]) -> [Clash] {
        let cell: Float = 6
        var grid: [SIMD2<Int32>: [Int32]] = [:]
        for (i, f) in all.enumerated() {
            let r = f.radius
            let lo = SIMD2<Int32>(Int32(((f.centre.x - r) / cell).rounded(.down)), Int32(((f.centre.y - r) / cell).rounded(.down)))
            let hi = SIMD2<Int32>(Int32(((f.centre.x + r) / cell).rounded(.down)), Int32(((f.centre.y + r) / cell).rounded(.down)))
            guard hi.x - lo.x < 40, hi.y - lo.y < 40 else { continue }
            for j in lo.y...hi.y { for k in lo.x...hi.x { grid[SIMD2(k, j), default: []].append(Int32(i)) } }
        }
        var seen = Set<Int64>()
        var out: [Clash] = []
        for (_, list) in grid where list.count > 1 {
            for x in 0..<(list.count - 1) {
                for y in (x + 1)..<list.count {
                    let i = Int(min(list[x], list[y])), j = Int(max(list[x], list[y]))
                    let a = all[i], b = all[j]
                    guard a.system != b.system || (a.isVehicle && b.isVehicle) else { continue }
                    guard seen.insert(Int64(i) << 32 | Int64(j)).inserted else { continue }
                    guard !allowed(a, b), a.overlaps(b) else { continue }
                    let wts = w.ground(b.centre.x, b.centre.y).weights
                    let land = Biome.allCases.filter { wts[$0.rawValue] > 0.05 }.map { String(format: "%@ %.2f", "\($0)", wts[$0.rawValue]) }.joined(separator: " ")
                    out.append(Clash(a: a, b: b, at: place(w, (a.centre + b.centre) / 2)
                        + " (\(describe(a)) \(place(w, a.centre)), half \(a.half), radius \(a.radius); \(describe(b)) \(place(w, b.centre)), radius \(b.radius); \(land))"))
                }
            }
        }
        if let city = w.city {
            for f in all where f.system != .landmark && f.system != .detail && f.system != .trees {
                let pts = f.circle ? [f.centre] : [f.centre] + f.corners.map { f.centre + ($0 - f.centre) * 0.8 }
                if pts.contains(where: { city.buildingsIndex.contains($0) }) {
                    let b = Footprint(system: .landmark, kind: "building", centre: f.centre, half: .zero, y0: 0, y1: 0)
                    out.append(Clash(a: f, b: b, at: place(w, f.centre)))
                }
            }
        }
        return out
    }

    static func place(_ w: WorldModel, _ p: SIMD2<Float>) -> String {
        guard let hit = w.index.nearest(p, within: 60) else { return String(format: "(%.0f, %.0f)", p.x, p.y) }
        return String(format: "road %d s %.0f %@ %.1f m out", hit.line, hit.s, hit.side < 0 ? "L" : "R", hit.dist)
    }

    static func describe(_ f: Footprint) -> String { "\(f.system.rawValue)/\(f.kind)" }

    /// The race's barriers, boards and crowd stand beside the road, never on any road's tarmac: their own road's other
    /// stretches included (Trefoil's lap turns hard through its line, and the finish's boards would stand across the
    /// start).
    @Test(arguments: ClashTests.maps)
    func theRaceKeepsOffTheRoads(_ map: String) {
        let w = Self.world(map, race: true)
        let jobs = Self.sample(w)
        let box = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            box.withLock { $0 += (ch.footprints ?? []).filter { $0.system == .race && ["barrier", "board", "spectator"].contains($0.kind) } }
        }
        let on = box.withLock { $0 }.filter { w.index.nearest($0.centre, within: RouteMap.halfWidth) != nil }
        #expect(on.isEmpty, "\(map): \(on.count) of the race's barriers, boards and crowd on a road: \(on.prefix(4).map { "\($0.kind) at \(Self.place(w, $0.centre))" })")
    }

    /// A real city's lap (London's loops, Richmond Park) runs between barriers nearly all the way round, open only in
    /// its quietest stretches (`RouteDressing.lapBarriers`: never more than 15% of the road); every other map's laps
    /// have the race's barriers by the climbs and the finish.
    @Test(arguments: ClashTests.maps)
    func aCityLapIsBarriered(_ map: String) {
        let w = Self.world(map, race: true)
        guard let main = RouteDressing.roads(w).first(where: { $0.id < 1000 && $0.fork == nil }) else { return }
        let runs = RouteDressing.lapBarriers(w, main)
        let planned = runs.reduce(0) { $0 + $1.upperBound - $1.lowerBound } / main.line.length
        if w.city != nil {
            // What's up as well as what's planned: down both sides, but across a junction.
            let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }, box = LockedBox<Double>(0)
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
                let up = (RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true).footprints ?? []).reduce(0.0) {
                    $0 + ($1.system != .race || $1.y1 - $1.y0 < 0.5 ? 0 : ($1.kind == "barrier" ? 2.5 : ($1.kind == "board" ? 6 : 0)))
                }
                box.withLock { $0 += up }
            }
            let share = box.withLock { $0 } / (2 * main.line.length)
            print(String(format: "[barriers] %@: up along %.0f%% of its kerbs, %.0f%% planned, over %.1f km", map, share * 100, planned * 100, main.line.length / 1000))
            #expect(planned > 0.7, "\(map): barriers planned on \(Int(planned * 100))% of the lap")
            #expect(share > 0.7, "\(map): barriers on \(Int(share * 100))% of the lap")
        } else {
            #expect(runs.isEmpty, "\(map) isn't a city's: no lap of barriers")
        }
    }

    @Test(arguments: ClashTests.maps)
    func nothingStandsInAnythingElse(_ map: String) {
        var report: [String] = []
        var knownReport: [String] = []
        var total = 0
        for race in Self.modes {
            let w = Self.world(map, race: race)
            let jobs = Self.sample(w)
            let t0 = Date()
            let all = Self.footprints(w, jobs)
            let everything = Self.clashes(w, all)
            let found = everything.filter { !Self.known($0.a, $0.b) }
            knownReport += everything.filter { Self.known($0.a, $0.b) }.map { "\(map): \(Self.describe($0.a)) × \(Self.describe($0.b)) at \($0.at)" }
            total += found.count
            var groups: [String: [Clash]] = [:]
            for c in found {
                let key = [Self.describe(c.a), Self.describe(c.b)].sorted().joined(separator: " × ")
                groups[key, default: []].append(c)
            }
            let mode = race ? "race" : "ride"
            // Where the race furniture stands on the main road, to find it on screen.
            let spans = RaceZones.of(w).spans(road: -1).filter { $0.reach > RouteMap.halfWidth + 2.5 }
            print("[zones] \(map) \(mode) lap \(Int(w.route.main.length)) m: " + spans.map { String(format: "%.0f–%.0f (%.1f)", $0.s0, $0.s1, $0.reach - RouteMap.halfWidth) }.joined(separator: ", "))
            print(String(format: "[clash] %@ %@: %d chunks of %d, %d footprints, %d clashes (%.1f s)", map, mode, jobs.count,
                         RouteDressing.jobs(w).count, all.count, found.count, Date().timeIntervalSince(t0)))
            for (key, list) in groups.sorted(by: { $0.value.count > $1.value.count }) {
                let line = "[clash] \(map) \(mode) \(list.count)× \(key): " + list.prefix(3).map(\.at).joined(separator: "; ")
                print(line)
                report.append(line)
            }
        }
        let message = "\(map): \(total) clashes\n" + report.joined(separator: "\n")
        #expect(total == 0, "\(message)")
        if !knownReport.isEmpty {
            let known = knownReport.joined(separator: "\n")
            print("[clash] known: " + knownReport.joined(separator: "; "))
            withKnownIssue("known clashes (ClashTests.known)", isIntermittent: true) {
                Issue.record("\(known)")
            }
        }
    }
}
