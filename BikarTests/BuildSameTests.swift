import CryptoKit
import Darwin
import Foundation
import Metal
import SceneKit
import Testing
import UIKit
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarUI
@testable import BikarWorld

/// For work on how fast the world is built: what the roadside and the ground come out as, as one hash of everything a
/// chunk or a tile holds, and the CPU instructions they took (which other programs on the Mac don't change, as they do
/// the seconds). Run it before and after a change that must draw the same, and compare what it prints:
/// `TEST_RUNNER_BIKAR_BUILD_SAME=1`, or a list of its courses (`lakes,fork`). Off otherwise: it takes minutes.
/// Give it `TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1` too: a city puts its cells down in a dictionary's order, which
/// otherwise changes every launch (and its landmarks' hash with it).
@Suite(.serialized)
struct BuildSameTests {
    nonisolated static let wanted = ProcessInfo.processInfo.environment["BIKAR_BUILD_SAME"]
    /// A folder to note each stage's start in, for a profiler to begin on.
    nonisolated static let marks = ProcessInfo.processInfo.environment["BIKAR_BUILD_MARKS"]

    /// The courses: open country, a climb, a fork, cities, blocks of Mars and the neon grid, villages.
    nonisolated static let courses: [(name: String, request: CourseRequest, choice: SceneryChoice)] = [
        ("fondo", CourseRequest(type: .granFondo, durationMin: 120, seed: 3), SceneryChoice(world: .tour)),
        ("climb", CourseRequest(type: .hilly, durationMin: 45, seed: 3, mapID: "geant"), SceneryChoice(time: .day, weather: .clear)),
        ("fork", CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "trefoil"), SceneryChoice(time: .day, weather: .clear)),
        ("city", CourseRequest(type: .flat, durationMin: 45, seed: 5, mapID: "london"), SceneryChoice(time: .night, weather: .rain)),
        ("park", CourseRequest(type: .flat, durationMin: 45, seed: 2, mapID: "richmond"), SceneryChoice(time: .day, weather: .clear)),
        ("mars", CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: "jezero"), SceneryChoice()),
        ("grid", CourseRequest(type: .flat, durationMin: 45, seed: 11, mapID: "neon"), SceneryChoice(time: .night)),
        ("lakes", CourseRequest(type: .flat, durationMin: 45, seed: 9, mapID: "lakeside"), SceneryChoice(time: .sunset, weather: .clear)),
    ]

    @Test(.enabled(if: wanted != nil), .timeLimit(.minutes(20))) func whatTheWorldIsBuiltAs() {
        let only = Set((Self.wanted ?? "").split(separator: ",").map(String.init))
        for c in Self.courses where only == ["1"] || only.contains(c.name) {
            let course = CourseGenerator.make(c.request, ftp: 250, mass: 87)
            let world = stage(c.name, "world") { WorldModel(course: course, choice: c.choice) }
            let jobs = RouteDressing.jobs(world)
            _ = stage(c.name, "first") { RouteDressing.buildChunk(world, jobs[0], units: .metric) }
            let chunks = stage(c.name, "roadside") { RouteDressing.build(world, units: .metric) }
            // Asked for by name: again, with every model read and every plan made, for the time alone.
            if only != ["1"] { for _ in 0..<2 { _ = stage(c.name, "roadside again") { RouteDressing.build(world, units: .metric).count } } }
            var road = Digest()
            for ch in chunks { road.add(ch) }
            print("[same] \(c.name) roadside \(road.text) of \(chunks.count) chunks")
            var places = Digest()
            places.add(stage(c.name, "landmarks") { Landmarks.build(world) })
            print("[same] \(c.name) landmarks \(places.text), \(Self.peak() >> 20) MB at most so far")
            var ground = Digest()
            for (k, at) in [900.0, 5000].enumerated() {
                let p = world.route.main.position(min(at, world.route.main.length / 2))
                let i = Int32((p.x / TileBuilder.size).rounded(.down)), j = Int32((p.y / TileBuilder.size).rounded(.down))
                let near = stage(c.name, "tiles\(k)") {
                    (0..<25).map { TileBuilder.build(world, TileKey(i: i + Int32($0 % 5) - 2, j: j + Int32($0 / 5) - 2), lod: 0, props: true, verges: k == 1) }
                }
                let far = (1..<TileBuilder.spacing.count).map { TileBuilder.build(world, TileKey(i: i + 3 * Int32($0), j: j + Int32($0)), lod: $0, props: true) }
                for t in near + far { ground.add(t) }
            }
            print("[same] \(c.name) tiles \(ground.text)")
        }
    }

    /// What a rider waits for: from choosing a course to its ride being ready to show, stage by stage, with every model
    /// still to be read.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_BUILD_WAIT"] != nil), .timeLimit(.minutes(15))) @MainActor
    func theWaitForARide() async throws {
        for map in ["geant", "london", "trefoil"] {
            for go in 1...2 {
                ModelLibrary.release()
                let t0 = Date(), c0 = Self.counters()
                if go == 1, let marks = Self.marks { try? "\(getpid())".write(toFile: "\(marks)/wait-\(map)", atomically: true, encoding: .utf8) }
                var request = CourseRequest(mapID: map)
                request.solo = SoloPlan()
                let course = CourseGenerator.make(request, ftp: 250, mass: 84)
                let world = await Task.detached(priority: .userInitiated) { WorldModel(course: course, choice: SceneryChoice(time: .day, weather: .clear)) }.value
                var said = String(format: "world %.2f", Date().timeIntervalSince(t0)), from = Date(), stage = ""
                let status = SceneStatus()
                let ride = RideScene(feed: StreetFeed(world: world, s: 500, settings: AppSettings(), kit: Kit()), world: world, status: status)
                let view = ride.makeView()
                view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
                view.layoutIfNeeded()
                while !status.ready, Date().timeIntervalSince(t0) < 120 {
                    if status.stage != stage {
                        said += String(format: ", %@ %.2f", stage.isEmpty ? "riders" : stage, Date().timeIntervalSince(from))
                        (stage, from) = (status.stage, Date())
                    }
                    try await Task.sleep(for: .milliseconds(5))
                }
                let c1 = Self.counters()
                print(String(format: "[wait] %@ go %d: %.2f s, %.1f G instructions (%@, %@ %.2f)", map, go, Date().timeIntervalSince(t0),
                             Double(c1.instructions - c0.instructions) / 1e9, said, stage, Date().timeIntervalSince(from)))
                view.isPlaying = false
                ride.stop()
            }
        }
    }

    /// Does `work`, printing the instructions, CPU seconds and seconds it took.
    private func stage<T>(_ course: String, _ name: String, _ work: () -> T) -> T {
        if let marks = Self.marks { try? "\(getpid())".write(toFile: "\(marks)/\(course)-\(name)", atomically: true, encoding: .utf8) }
        let t0 = Date(), c0 = Self.counters()
        let made = work()
        let c1 = Self.counters(), took = Date().timeIntervalSince(t0)
        print(String(format: "[cost] %@ %@: %.2f G instructions, %.2f s of CPU, %.2f s", course, name, Double(c1.instructions - c0.instructions) / 1e9, c1.cpu - c0.cpu, took))
        return made
    }

    /// The kernel's count of what this program has used (`rusage_info_v4`: a 16-byte id, then 64-bit numbers).
    private static func usage() -> [UInt64] {
        typealias Usage = @convention(c) (Int32, Int32, UnsafeMutableRawPointer) -> Int32
        var words = [UInt64](repeating: 0, count: 64)
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "proc_pid_rusage") {
            _ = words.withUnsafeMutableBytes { unsafeBitCast(f, to: Usage.self)(getpid(), 4, $0.baseAddress!) }
        }
        return words
    }

    /// The most memory it has held at once, in bytes.
    private static func peak() -> UInt64 { usage()[2 + 28] }

    /// What this program has used so far: its instructions and its CPU time.
    private static func counters() -> (instructions: UInt64, cpu: Double) {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return (usage()[2 + 29], Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6)
    }

    /// Everything a value holds, hashed: its numbers and words, its arrays in order, its dictionaries in any, and its
    /// geometry's corners and triangles (their own numbers, not the bytes between them).
    struct Digest {
        private var sha = SHA256()
        var text: String { sha.finalize().prefix(8).map { String(format: "%02x", $0) }.joined() }

        mutating func add(_ value: Any) {
            switch value {
            case let v as MeshData:
                add(v.positions); add(v.colors); add(v.uvs); add(v.indices); add(v.normals); add(v.uvs2)
            case let v as GeometryBox:
                let g = (v.packed?.open() ?? v).geometry
                corners(g); word("\(g.elements.map(\.primitiveCount))"); add(v.indices)
            case let v as SCNGeometry:
                corners(v)
                for e in v.elements { word("\(e.primitiveType.rawValue) \(e.primitiveCount)"); e.data.withUnsafeBytes { sha.update(bufferPointer: $0) } }
            case let v as any MTLBuffer: sha.update(bufferPointer: UnsafeRawBufferPointer(start: v.contents(), count: v.length))
            case let v as [SIMD3<Float>]: numbers(v.flatMap { [$0.x, $0.y, $0.z] })
            case let v as [SIMD4<Float>]: numbers(v)
            case let v as [SIMD2<Float>]: numbers(v)
            case let v as [Float]: numbers(v)
            case let v as [UInt32]: numbers(v)
            case let v as [Int32]: numbers(v)
            case let v as SIMD3<Float>: numbers([v.x, v.y, v.z])
            case let v as simd_float4x4: numbers([v.columns.0, v.columns.1, v.columns.2, v.columns.3])
            case let v as String: word(v)
            default:
                let m = Mirror(reflecting: value)
                if m.displayStyle == .dictionary || m.displayStyle == .set {
                    let each = m.children.map { c in var d = Digest(); d.add(c.value); return d.text }
                    for t in each.sorted() { word(t) }
                } else if m.children.isEmpty {
                    // (An object with nothing to show would print where it is in memory.)
                    word(m.displayStyle == .class ? "\(type(of: value))" : "\(value)")
                } else {
                    for c in m.children { word(c.label ?? ""); add(c.value) }
                }
            }
        }

        private mutating func corners(_ g: SCNGeometry) {
            for s in g.sources {
                word("\(s.semantic.rawValue) \(s.vectorCount) \(s.componentsPerVector)")
                s.data.withUnsafeBytes { b in
                    let n = s.componentsPerVector * s.bytesPerComponent
                    guard s.vectorCount > 0, b.count >= s.dataOffset + (s.vectorCount - 1) * s.dataStride + n else { return word("on the GPU") }
                    for i in 0..<s.vectorCount { sha.update(bufferPointer: UnsafeRawBufferPointer(rebasing: b[(s.dataOffset + i * s.dataStride)...].prefix(n))) }
                }
            }
            let box = g.boundingBox
            word("\(box.min) \(box.max)")
        }

        private mutating func word(_ s: String) { sha.update(data: Data(s.utf8)); sha.update(data: Data([0])) }
        private mutating func numbers<T>(_ v: [T]) { word("\(v.count)"); v.withUnsafeBytes { sha.update(bufferPointer: $0) } }
    }
}
