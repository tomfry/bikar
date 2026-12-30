import Foundation
import Testing
import UIKit
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What the roadside builds by rule stands where it belongs: the beach's things on beaches, turbines and vines on dry
/// ground, parapets only on bridges, no invented houses on a real place's map; and its names can be read.
@Suite(.serialized)
struct VergeTests {
    typealias RD = RouteDressing

    // MARK: Real places

    /// A real place's own buildings, by the names of the models its props.json places.
    @Test func aRealPlaceIsKnownByItsBuildings() {
        #expect(VergeLook.brings(["base:birch", "osm-clear", "osm-4995-5003"]))
        #expect(!VergeLook.brings(["osm-clear", "osm-roads-4998-4998", "base:bush"]))
        #expect(VergeLook.brings(Array(repeating: "base:cottage-gable-low", count: 20)))
        #expect(!VergeLook.brings(Array(repeating: "base:townhouse-2-hip-low", count: 19)), "a few houses don't make a place")
        #expect(!VergeLook.brings(Array(repeating: "base:broadleaf-tree", count: 500)))
        // Bikar's own island has a place on the Earth, but no buildings placed by props.json: its villages are the ride's.
        #expect(!VergeLook.bringsBuildings(FenceRunTests.world("eight")))
    }

    // MARK: The shore

    /// Huts, boats and turbines on the island's coast courses, from their footprints: huts and boats a short way from the
    /// water and little above it, on the side it's on; and no turbine in the sea or on its edge.
    @Test(arguments: ["bianca", "corniche", "islands"])
    func theBeachsThingsAreOnBeaches(_ map: String) {
        let w = FenceRunTests.world(map)
        let sea = w.waterLevel ?? 0
        let jobs = RD.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<(beach: [Footprint], turbines: [SIMD3<Float>], vines: [Footprint])>(([], [], []))
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RD.buildChunk(w, jobs[i], units: .metric, record: true)
            let prints = ch.footprints ?? []
            box.withLock {
                $0.beach += prints.filter { $0.system == .country && ($0.kind == "hut" || $0.kind == "boat") }
                $0.vines += prints.filter { $0.kind == "vines" }
                $0.turbines += ch.spinners.filter { $0.kind == .turbine }.map(\.position)
            }
        }
        let found = box.withLock { $0 }
        print("[verges] \(map): \(found.beach.count) huts and boats, \(found.turbines.count) turbines, \(found.vines.count) rows of vines")
        for f in found.beach {
            let shore = w.shoreDistance(f.centre, limit: 100)
            #expect(shore > 5 && shore < 46, "\(f.kind) \(shore) m from the water")
            #expect(w.ground(f.centre.x, f.centre.y).h < sea + 5.1, "\(f.kind) high above the beach")
        }
        for t in found.turbines { #expect(w.shoreDistance(SIMD2(t.x, t.z), limit: 60) > 35, "a turbine by the water") }
        for v in found.vines { for c in v.corners { #expect(w.shoreDistance(c, limit: 60) > 20, "vines in the surf") } }
    }

    /// The side the sea is on, against the map's coast: a step that way is nearer the water.
    @Test func theSeaIsOnTheSideItsOn() {
        let w = FenceRunTests.world("bianca")
        let line = w.route.main
        var known = 0, none = 0
        for s in stride(from: 0.0, to: line.length, by: 100) {
            let p = line.position(s), r = line.right(s)
            guard let side = RD.shoreSide(w, p, r) else { none += 1; continue }
            known += 1
            #expect(w.shoreDistance(p + r * side * 45, limit: 320) < w.shoreDistance(p - r * side * 45, limit: 320))
        }
        print("[verges] bianca: the sea's side known at \(known) places, no shore near at \(none)")
        #expect(known > 0)
    }

    // MARK: Vines

    /// A vineyard's leaf runs unbroken along each row and follows the ground: between two posts, some of it is near every
    /// half metre of the wire, never hanging far over the ground or under it.
    @Test func vinesFollowTheGround() throws {
        let w = FenceRunTests.world("eight")
        let road = RD.roads(w)[0]
        let look = try #require(VergeLook.book?.vines)
        var rng = SeededRNG(seed: 1)
        var planted = 0
        for s in stride(from: 350.0, to: road.line.length - 40, by: 700) where planted < 4 {
            let f = road.frame(s)
            guard let side = RD.vineyardSide(w, f, preferred: 1) else { continue }
            var ch = RD.Chunk()
            ch.footprints = []
            RD.vineyard(&ch, w, line: road.id, s: s, f, side: side, rng: &rng)
            guard let rows = ch.footprints, !rows.isEmpty else { continue }
            planted += 1
            #expect(rows.count <= look.rows)
            for v in ch.animated.positions {
                let up = v.y - w.ground(v.x, v.z).h
                #expect(up > -0.6 && up < 3, "leaf \(up) m over the ground")
            }
            print("[verges] a vineyard at \(Int(s)) m: \(rows.count) rows, \(ch.animated.indices.count / 3 + ch.props.indices.count / 3) triangles")
            #expect(ch.animated.indices.count / 3 < 6_000)
        }
        #expect(planted > 0)
    }

    // MARK: Sea stacks

    /// A stack is one column from the sea bed to its height, never pinched to a point, the same for the same seed, and
    /// light enough for a phone.
    @Test func aSeaStackIsOneColumn() throws {
        let look = try #require(VergeLook.book?.stacks)
        for seed in 1...12 {
            var m = MeshData(), again = MeshData(), coarse = MeshData()
            SeaStack.add(&m, look, at: SIMD2(100, 50), bed: -9, sea: 0, height: 24, radius: 7, seed: UInt64(seed))
            SeaStack.add(&again, look, at: SIMD2(100, 50), bed: -9, sea: 0, height: 24, radius: 7, seed: UInt64(seed))
            SeaStack.add(&coarse, look, at: SIMD2(100, 50), bed: -9, sea: 0, height: 24, radius: 7, seed: UInt64(seed), coarse: true)
            #expect(m.positions == again.positions)
            #expect(m.indices.count / 3 <= 500 && coarse.indices.count < m.indices.count / 2)
            let ys = m.positions.map(\.y)
            #expect(ys.min()! < -9 && ys.max()! > 22 && ys.max()! < 27)
            // Every 3 m up it, it's metres across.
            for y in stride(from: Float(1.5), to: 21, by: 3) {
                let band = m.positions.filter { abs($0.y - y) < 2.2 }
                let across = (band.map(\.x).max() ?? 0) - (band.map(\.x).min() ?? 0)
                #expect(across > 4, "seed \(seed): \(across) m across at \(y) m")
            }
        }
    }

    // MARK: Bridges

    /// A road that only passes a bridge's end isn't on it: wherever a parapet would be built, the road runs along the
    /// bridge's own line; and the bridges the courses ride are still there, end to end.
    @Test(arguments: ["corniche", "islands"])
    func parapetsOnlyOnBridges(_ map: String) {
        let w = FenceRunTests.world(map)
        var on = 0, passed = 0
        for road in RD.roads(w) {
            for s in stride(from: 0.0, to: road.line.length, by: 2) {
                let p = road.line.position(s)
                let spans = RD.span(w, road, s) != nil
                if spans {
                    on += 1
                    #expect(w.onBridge(p, within: 9.5))
                } else if w.bridgeFrame(p) != nil {
                    passed += 1
                    // Well inside a bridge and along it, a road is on it, but where the bridge's road runs over level ground
                    // (RoadStructureTests.noParapetsInTheMeadows).
                    if let f = w.spanFrame(p), f.toEnd > 20, f.off < 1, w.deckInside(p) != nil {
                        #expect(abs(simd_dot(f.dir, road.line.direction(s))) < 0.8, "road \(road.id) at \(Int(s)) m has lost its bridge")
                    }
                }
            }
        }
        print("[verges] \(map): \(on * 2) m of bridges, \(passed * 2) m of road past their ends")
        #expect(on > 0)
    }

    // MARK: Names

    /// Every sprint's and climb's name fits its banner on one line, and the banner hangs in front of its arch.
    @MainActor @Test func namesFitTheirBanners() {
        let names = Set(MapLibrary.all.flatMap { d in d.legs.compactMap(\.name) }.map { $0.uppercased() })
            .union(["ALBERT EMBANKMENT SPRINT", "CANNON STREET SPRINT", "CLIFF ROAD SPRINT"])
        #expect(names.count > 10)
        for name in names {
            let width = RetroTextures.flatWords
            let fit = RetroTextures.fitted(name, font: .systemFont(ofSize: 92, weight: .black), least: 48, width: width, y: 0, height: 110)
            let across = (name as NSString).size(withAttributes: fit.attributes).width
            #expect(across <= width + 1, "\(name): \(across) of \(width)")
        }
        let w = FenceRunTests.world("eight")
        let road = RD.roads(w)[0]
        var ch = RD.Chunk()
        RD.arch(&ch, road, 500, color: 0xFFFFFF, art: .flat("SPRINT", nil, fill: 0, text: 0xFFFFFF))
        let f = road.frame(500), ahead = SIMD3(f.d.x, 0, f.d.y)
        let front = ch.props.positions.map { simd_dot($0 - f.p, ahead) }.min() ?? 0
        #expect(ch.banners.allSatisfy { simd_dot($0.position - f.p, ahead) < front }, "the tube is in front of the banner")
    }

    /// A shop's sign (villages.json) is flat on its house's front: nothing of the house's stands in front of it, and its
    /// wall is close behind.
    @MainActor @Test func nothingCoversAShopsSign() throws {
        let book = try VillageBook.read(Data(contentsOf: HouseFileTests.resources.appendingPathComponent("Maps/velora/villages.json")))
        let folder = HouseFileTests.resources.appendingPathComponent("Base/models/houses")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".obj") && !$0.hasSuffix(".far.obj") }
        let mats = try ModelMaterials.read(Data(contentsOf: BaseFolder.book("materials.json", in: HouseFileTests.resources)))
        var checked = 0
        for (house, shop) in book.shopSigns {
            let lo = SIMD2(Float(shop.sign.x - shop.size.x / 2), Float(shop.sign.y - shop.size.y / 2)) + 0.03
            let hi = SIMD2(Float(shop.sign.x + shop.size.x / 2), Float(shop.sign.y + shop.size.y / 2)) - 0.03
            let z = Float(shop.sign.z)
            for file in files where file.hasPrefix(house + "-gable") || file.hasPrefix(house + "-hip") || file.hasPrefix(house + "-flat") {
                guard let model = ModelLibrary.load(folder.appendingPathComponent(file), name: String(file.prefix { $0 != "." }), materials: mats,
                                                    level: file.hasSuffix(".hi.obj") ? .hi : .near) else { Issue.record("\(file) doesn't read"); continue }
                checked += 1
                var wall = Float.greatestFiniteMagnitude
                for part in model.parts {
                    for piece in part.pieces {
                        let m = piece.mesh
                        for t in stride(from: 0, to: m.indices.count - 2, by: 3) {
                            let c = (0..<3).map { m.positions[Int(m.indices[t + $0])] + part.pivot }
                            let a = c.dropFirst().reduce(c[0]) { simd_min($0, $1) }, b = c.dropFirst().reduce(c[0]) { simd_max($0, $1) }
                            guard a.x < hi.x, b.x > lo.x, a.y < hi.y, b.y > lo.y else { continue }
                            // The front is −z: in front of the sign is less than its z.
                            #expect(!(a.z < z - 0.004 && a.z > z - 0.3), "\(file): a face \(z - a.z) m in front of its sign (\(piece.material))")
                            if a.z >= z - 0.004 { wall = min(wall, a.z - z) }
                        }
                    }
                }
                #expect(wall < 0.15, "\(file): its sign hangs \(wall) m off its wall")
            }
        }
        #expect(checked > 0)
    }
}
