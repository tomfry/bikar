import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Birds fly round what stands on a map, not through it: each flock of a map's life.json keeps clear of the bridges and
/// landmarks its book stands there, and of its city's buildings, all the way round every ring.
@MainActor @Suite(.serialized)
struct FlockClearanceTests {
    /// The air a ring of birds sweeps in a turn, wings and bob and all, as heights in half-metre bands of its radius (a
    /// ring turns about its middle, so what one bird sweeps is a band all the way round).
    struct Swept {
        let name: String
        let at: SIMD2<Float>
        let reach: Float
        private var bands: [ClosedRange<Float>?]

        init(_ ring: MapLife.Built.RingCopy) {
            name = ring.name
            at = SIMD2(ring.at.x, ring.at.z)
            let out = ring.mesh.positions.map { simd_length(SIMD2($0.x, $0.z)) }
            reach = out.max() ?? 0
            bands = Array(repeating: nil, count: Int(reach * 2) + 1)
            // Corner to corner of each triangle, in half-metre steps, so a long wing leaves no gap between its corners.
            let m = ring.mesh, bob = abs(ring.bob)
            for t in stride(from: 0, to: m.indices.count - 2, by: 3) {
                let c = (0..<3).map { m.positions[Int(m.indices[t + $0])] }
                for (a, b) in [(c[0], c[1]), (c[1], c[2]), (c[2], c[0])] {
                    let n = max(1, Int(simd_distance(a, b) * 2))
                    for i in 0...n {
                        let p = a + (b - a) * Float(i) / Float(n), k = min(Int(simd_length(SIMD2(p.x, p.z)) * 2), bands.count - 1)
                        let lo = ring.at.y + p.y - bob, hi = ring.at.y + p.y + bob
                        bands[k] = bands[k].map { min($0.lowerBound, lo)...max($0.upperBound, hi) } ?? lo...hi
                    }
                }
            }
        }

        /// Whether something standing at `p`, from `low` to `high`, is within `margin` metres of the birds.
        func meets(_ p: SIMD2<Float>, _ low: Float, _ high: Float, margin: Float) -> Bool {
            let r = simd_distance(p, at)
            guard r <= reach + margin else { return false }
            let a = max(0, Int((r - margin) * 2)), b = min(bands.count - 1, Int((r + margin) * 2))
            guard a <= b else { return false }
            return bands[a...b].contains { $0.map { low <= $0.upperBound + margin && high >= $0.lowerBound - margin } ?? false }
        }
    }

    nonisolated static var maps: [String] {
        MapLibrary.all.filter { d in ["london", "richmond", "velora"].contains(d.dataFile ?? "") }.map(\.id)
    }

    @Test(arguments: FlockClearanceTests.maps)
    func birdsKeepClear(_ id: String) throws {
        let w = try #require(Atlas.world(id))
        guard let book = MapLife.book(w.design), let library = MapPlacements.library(w.design) else { return }
        let rings = MapLife.Built(w, book: book, library: library).rings.map(Swept.init)
        guard !rings.isEmpty else { return }
        var met: [String: Int] = [:]
        func check(_ what: String, _ p: SIMD2<Float>, _ low: Float, _ high: Float) {
            for r in rings where r.meets(p, low, high, margin: 1.5) {
                met["\(r.name) at (\(Int(r.at.x)), \(Int(r.at.y))) and \(what)", default: 0] += 1
            }
        }
        func check(_ what: String, _ ref: String, _ t: simd_float4x4) {
            guard let model = ModelLibrary.model(ref) else { return }
            let b = model.bounds, mid = t * SIMD4((b.lo + b.hi) / 2, 1), size = simd_length(b.hi - b.lo) / 2
            guard rings.contains(where: { simd_distance($0.at, SIMD2(mid.x, mid.z)) < $0.reach + size + 5 }) else { return }
            var sink = ModelLibrary.Sink()
            model.add(to: &sink, t)
            var meshes = [sink.props, sink.animated]
            meshes += sink.textured.values
            for m in meshes {
                for i in stride(from: 0, to: m.indices.count - 2, by: 3) {
                    let c = (0..<3).map { m.positions[Int(m.indices[i + $0])] }
                    for (a, b) in [(c[0], c[1]), (c[1], c[2]), (c[2], c[0])] {
                        let n = max(1, Int(simd_distance(a, b) / 2))
                        for k in 0...n { let p = a + (b - a) * Float(k) / Float(n); check(what, SIMD2(p.x, p.z), p.y, p.y) }
                    }
                }
            }
        }

        if let (lib, landmarks) = LandmarkModels.book(w.design.dataFile) {
            let route = MapLife.routeID(w.design)
            for pm in landmarks.placed where pm.routes.isEmpty || pm.routes.contains(route) {
                check(pm.model, LandmarkModels.ref(pm.model, library: lib), Landmarks.Site.transform(pm, w, w.design))
            }
            if let site = Landmarks.Site.make(w) {
                for pl in site.placed {
                    guard let name = site.model(pl, table: false) else { continue }
                    check(pl.kind, LandmarkModels.ref(name, library: lib), .place(SIMD3(pl.at.x, pl.y, pl.at.y), yaw: pl.yaw))
                }
            }
        }
        for b in w.city?.buildings ?? [] {
            guard let first = b.ring.first, rings.contains(where: { simd_distance($0.at, first) < $0.reach + 150 }) else { continue }
            let ground = b.ring.map { w.ground($0.x, $0.y).h }.max() ?? 0, top = ground + b.height, poly = GroundPolygon(b.ring)
            for (i, p) in b.ring.enumerated() {
                let q = b.ring[(i + 1) % b.ring.count], n = max(1, Int(simd_distance(p, q) / 2))
                for k in 0..<n { check(b.name ?? "a building \(Int(b.height)) m tall", p + (q - p) * Float(k) / Float(n), ground, top) }
            }
            for r in rings where poly.contains(r.at) { check(b.name ?? "a building \(Int(b.height)) m tall", r.at + SIMD2(r.reach * 0.75, 0), ground, top) }
        }
        #expect(met.isEmpty, "\(id): birds fly through \(met.keys.sorted().joined(separator: "; "))")
        print("[flocks] \(id): \(rings.count) rings, \(met.isEmpty ? "all clear" : "\(met.count) met")")
    }
}
