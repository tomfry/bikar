import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld
@testable import BikarCore

/// The junctions' markings (RoadJunctions): where roads meet, one has the right of way and is marked through, and the
/// others give way to it, as on a road built for cars.
@Suite(.serialized)
struct RoadJunctionTests {
    static let maps = ProcessInfo.processInfo.environment["JUNCTION_MAPS"].map { $0.split(separator: ",").map(String.init) } ?? MapLibrary.all.map(\.id)

    /// Whether anyone asked for the report: it checks nothing, and builds every map's world.
    static let reports = ["JUNCTION_REPORT", "JUNCTION_LIST", "JUNCTION_PROBE", "JUNCTION_MAPS"].contains { ProcessInfo.processInfo.environment[$0] != nil }

    /// A report of every map's junctions: how many of each kind, and where (TEST_RUNNER_JUNCTION_REPORT=1;
    /// TEST_RUNNER_JUNCTION_LIST=1 lists them).
    @Test(.enabled(if: RoadJunctionTests.reports, "a report, run when asked for")) func report() {
        for id in Self.maps {
            let w = ClashTests.world(id, race: true)
            let t0 = Date()
            let plan = RoadJunctions.of(w)
            let took = Date().timeIntervalSince(t0)
            var kinds: [String: Int] = [:]
            for m in plan.meetings { kinds[m.kind.rawValue, default: 0] += 1 }
            let gaps = plan.roads.values.reduce(0) { $0 + $1.gaps.count }, lines = plan.roads.values.reduce(0) { $0 + $1.noLine.count }
            let paint = plan.roads.values.reduce(0) { $0 + $1.paint.count }
            print("[junctions] \(id): \(kinds.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")); \(gaps) edge gaps, \(lines) line stops, \(paint) give-way dashes (\(String(format: "%.2f", took)) s)")
            if let probe = ProcessInfo.processInfo.environment["JUNCTION_PROBE"] {
                // road:s — that road's gaps and line stops within 60 m of s.
                let parts = probe.split(separator: ":").compactMap { Double($0) }
                let id = Int(parts[0]), s = parts[1]
                let m = plan.marks(id)
                for g in m.gaps where g.s1 > s - 60 && g.s0 < s + 60 { print("[probe] \(id) gap side \(g.side) \(String(format: "%.1f-%.1f", g.s0, g.s1)) \(g.edge)") }
                for g in m.noLine where g.s1 > s - 60 && g.s0 < s + 60 { print("[probe] \(id) noLine \(String(format: "%.1f-%.1f", g.s0, g.s1))") }
                print("[probe] drop at s: \(m.drop(s, 0))")
            }
            if ProcessInfo.processInfo.environment["JUNCTION_LIST"] != nil {
                for m in plan.meetings {
                    print("[junction] \(id) \(m.kind.rawValue) major \(m.major)@\(Int(m.majorS)) minor \(m.minor)@\(Int(m.minorS)) angle \(Int(m.angle)) at \(Int(m.at.x)),\(Int(m.at.z))")
                }
            }
        }
    }
}

extension RoadJunctionTests {
    /// The island's side roads meeting the lap square on (the Grand Tour Loop's): the lap's centre line runs on through, its
    /// edge line stays open across each mouth and is carried round both its corners; the side road gives way, drawn under
    /// the lap's road, its centre line stopped short and a give-way line across its lane coming in.
    @Test func sideRoadsGiveWay() {
        let w = ClashTests.world("grandtour", race: true)
        let plan = RoadJunctions.of(w)
        let tees = plan.meetings.filter { $0.kind == .tee && $0.major == -1 && $0.angle > 60 }
        #expect(tees.count >= 3)
        let lap = plan.marks(-1)
        for t in tees {
            let side = plan.marks(t.minor)
            #expect(lap.gaps.contains { $0.edge == .open && $0.s0 < t.majorS + 8 && $0.s1 > t.majorS - 8 }, "open edge across \(t.minor)")
            // (Round the lap: a road comes in on the Grand Tour's start line, at G1, its give-way line either side of it.)
            let length = Double(w.route.main.length)
            func apart(_ s: Double) -> Double { let d = abs(s - t.majorS).truncatingRemainder(dividingBy: length); return min(d, length - d) }
            #expect(lap.paint.contains { apart($0.s) < 10 }, "give-way line on \(t.minor)")
            #expect(lap.corners.filter { $0.minor == t.minor && apart($0.s) < 20 }.count >= 2, "both corners flared at \(t.minor)")
            /// How far the side road's surface lies under the lap's, a metre in from the lap's edge.
            func under(_ t: RoadJunctions.Meeting) -> Float {
                let l = w.route.line(t.minor), end = t.minorS < l.length / 2 ? 0.0 : l.length
                let s = end == 0 ? 4.0 : l.length - 4, p = l.position(s)
                guard let on = w.index.pieces(near: p, within: 6).filter({ $0.line == -1 }).min(by: { $0.dist < $1.dist }) else { return -1 }
                return on.height - (l.height(s) - side.drop(s, 0))
            }
            #expect(!lap.lineOff(t.majorS) && lap.drop(t.majorS, 0) == 0, "the lap's road runs on through")
            #expect(side.lineOff(t.minorS) && under(t) > 0.02, "\(t.minor) gives way")
        }
        // A fork's branch leaves the lap's road at a shallow angle: no give-way line, but the edge is open where it goes.
        let forks = plan.meetings.filter { $0.kind == .merge && $0.major == -1 && $0.minor >= 0 && $0.minor < 1000 }
        #expect(!forks.isEmpty)
        for f in forks { #expect(lap.gaps.contains { $0.edge == .open && $0.s0 < f.majorS + 20 && $0.s1 > f.majorS - 20 }) }
    }

    /// London's side streets: the ridden road's pavement stops either side of each one's mouth, its edge runs on across
    /// it broken, and the street carries a give-way line. No made-up zebra crossings: London's are its own, mapped.
    @Test func londonsSideStreetsOpenOntoTheRoad() {
        let w = ClashTests.world("london", race: true)
        let plan = RoadJunctions.of(w)
        let mouths = plan.meetings.filter { $0.kind == .street }
        #expect(mouths.count > 100)
        let m = plan.marks(-1)
        for st in mouths {
            #expect(!m.pavement(-1, st.majorS) || !m.pavement(1, st.majorS), "the pavement stops at the mouth at \(Int(st.majorS)) m")
            #expect(m.edge(-1, st.majorS) == .dashed || m.edge(1, st.majorS) == .dashed)
        }
        #expect(m.paint.count > 400, "give-way lines on the side streets")
    }

    /// The Neon Circuit starts where the Warp Tunnel comes out: the tunnel's tube (and its arch) stops short of the circuit,
    /// so its first and last metres aren't inside it, while the tunnel road keeps its tube out over the sea.
    @Test func neonStartsOutOfTheTunnel() {
        let w = ClashTests.world("neon", race: true)
        let roads = RouteDressing.roads(w)
        let lap = roads[0]
        for s in stride(from: 0.0, through: 80, by: 2) {
            #expect(RouteDressing.tube(w, lap, s) == nil, "in the tube at \(s) m")
            #expect(RouteDressing.tube(w, lap, lap.line.length - s) == nil, "in the tube \(s) m before the line")
        }
        #expect(roads.contains { r in r.id >= 1000 && stride(from: 0.0, to: r.line.length, by: 20).contains { RouteDressing.tube(w, r, $0) != nil } })
    }

    /// Nobody comes out to watch in the neon grid's country: the Neon Circuit has no crowd, the race's or the locals'.
    @Test func nobodyWatchesTheGrid() {
        let w = ClashTests.world("neon", race: true)
        let roads = RouteDressing.roads(w)
        let jobs = RouteDressing.jobs(w).filter { roads[$0.road].id == -1 }
        let box = LockedBox(0)
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let n = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true).footprints?.filter { $0.kind == "spectator" }.count ?? 0
            box.withLock { $0 += n }
        }
        #expect(box.withLock { $0 } == 0)
        // Lakeside's race still has its crowd.
        let lw = ClashTests.world("lakeside", race: true)
        let first = RouteDressing.jobs(lw).filter { RouteDressing.roads(lw)[$0.road].id == -1 }.prefix(2)
        #expect(first.contains { RouteDressing.buildChunk(lw, $0, units: .metric, record: true).footprints?.contains { $0.kind == "spectator" } ?? false })
    }

    /// The Neon Circuit is ridden at sunset or at night (its route's `time`): those can be chosen, anything else (and Auto)
    /// gives night, and the day doesn't move on. Other routes offer every time.
    @Test func neonIsSunsetOrNight() {
        func plan(_ map: String, _ t: TimeChoice) -> WorldPlan {
            var choice = SceneryChoice()
            choice.time = t
            let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: map), ftp: 250, mass: 80)
            return WorldPlan.make(course: c, choice: choice)
        }
        let neon = MapLibrary.find("neon")
        #expect(neon?.allowedTimes == [.sunset, .night])
        #expect(neon?.keepsTime == true)
        #expect(plan("neon", .sunset).time == .sunset)
        #expect(plan("neon", .night).time == .night)
        for t: TimeChoice in [.auto, .sunrise, .day] { #expect(plan("neon", t).time == .night, "\(t)") }
        #expect(plan("lakeside", .day).time == .day)
        #expect(MapLibrary.find("lakeside")?.keepsTime == false)
    }
}
