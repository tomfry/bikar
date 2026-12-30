import Foundation
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Velora's houses are built of their place's own materials (its villages.json's styles, `HouseStyles`): the texture coordinate that tells the
/// shader so survives interpolation, each village has its own way of building with a few odd ones out, and the
/// houses a village street builds really carry its materials.
@MainActor struct VernacularTests {
    @Test func materialCodesRoundTrip() {
        for wall in BuildMat.allCases {
            for roof in BuildMat.allCases {
                for seed: Float in [0, 0.37, 0.999, 1.4] {
                    let uv = BuildMat.uv(wall: wall, roof: roof, seed: seed)
                    // A little interpolation error either way must not change which material it reads as.
                    for e: Float in [-0.001, 0, 0.001] {
                        #expect(uv.y + e < -15.5)
                        #expect(Int((uv.x + e).rounded(.down)) == wall.rawValue)
                        #expect(Int((-(uv.y + e) - 16).rounded(.down)) == roof.rawValue)
                    }
                }
            }
        }
        #expect(BuildMat.allCases.count <= 16, "the shader's tables hold sixteen")
        #expect(WorldShaders.vernacularDecl.contains("bkVMat[16]"))
    }

    @Test func eachVillageBuildsItsOwnWay() throws {
        let url = HouseFileTests.resources.appendingPathComponent("Maps/velora/villages.json")
        let book = try VillageBook.read(Data(contentsOf: url))
        var names = Set<String>()
        let villages = try #require(BuiltInPacks.pack("velora")).file.world.villages
        for v in villages {
            // (A village without a style of its own builds as its region does: `HouseSeatingTests.theHighVillagesAreAlpine`.)
            let name = book.villageStyles[v.name] ?? book.otherwise
            let style = try #require(book.styles[name])
            names.insert(name)
            // Most houses are the place's own; roughly one in six is an odd one out.
            var odd = 0
            let n = 600
            for i in 0..<n where HouseStyles.look(style, seed: UInt64(i) &* 2_654_435_761).odd { odd += 1 }
            let share = Float(odd) / Float(n)
            #expect(share > 0.05 && share < 0.25, "\(v.name): \(Int(share * 100))% odd ones out")
        }
        #expect(names.count >= 12, "only \(names.count) ways of building across \(villages.count) villages")
        #expect(HouseStyles.look(book.styles[book.villageStyles["Valle"]!], seed: 7).socle?.mat == .rubble, "the mountains build their ground storey in stone")
    }

    /// On the painted coasts a house never stands beside one in its own colour, though by chance alone it often would.
    @Test(arguments: ["pastel-render", "ochre-render", "deep-wash"]) func neighboursDiffer(_ name: String) throws {
        let url = HouseFileTests.resources.appendingPathComponent("Maps/velora/villages.json")
        let style = try #require(try VillageBook.read(Data(contentsOf: url)).styles[name])
        var last: SIMD3<Float>?, before = 0, same = 0
        for i in 0..<400 {
            let p = SIMD3<Float>(Float(i) * 8.5, 0, 40), look = HouseStyles.look(style, at: p, unlike: last)
            if let last {
                if HouseStyles.alike(HouseStyles.look(style, at: p).wall, last) { before += 1 }
                if HouseStyles.alike(look.wall, last) { same += 1 }
            }
            last = look.wall
        }
        #expect(before > 20 && same <= 2, "\(name): \(same) of 400 like the house next door (\(before) by chance)")
    }

    /// The brick towns, on the lake and on the hill, are most of them brick without being one red block: brick is the
    /// commonest wall, a good share are of something else, the bricks themselves differ, and none is so dark that it goes
    /// black in the shade.
    @Test(arguments: ["lake-brick", "market-brick"]) func theBrickTownsArentOneRedBlock(_ name: String) throws {
        let url = HouseFileTests.resources.appendingPathComponent("Maps/velora/villages.json")
        let style = try #require(try VillageBook.read(Data(contentsOf: url)).styles[name])
        let looks = (0..<600).map { HouseStyles.look(style, seed: UInt64($0) &* 2_654_435_761) }
        var count: [BuildMat: Int] = [:]
        for l in looks { count[l.wallMat, default: 0] += 1 }
        let brick = Float(count[.brick] ?? 0) / Float(looks.count)
        #expect(brick > 0.35 && brick < 0.7, "\(name): \(Int(brick * 100))% brick")
        #expect(count.filter { $0.key != .brick }.allSatisfy { $0.value < count[.brick] ?? 0 }, "\(name): brick is the commonest: \(count)")
        let light = looks.map { simd_dot($0.wall, SIMD3(0.2126, 0.7152, 0.0722)) }
        #expect((light.min() ?? 0) > 0.11, "\(name): its darkest wall is \(light.min() ?? 0)")
        let bricks = zip(looks, light).filter { $0.0.wallMat == .brick }.map(\.1)
        #expect((bricks.max() ?? 0) > 1.8 * (bricks.min() ?? 1), "\(name): its bricks run from \(bricks.min() ?? 0) to \(bricks.max() ?? 0)")
    }

    /// The materials (wall ids) on the props of the first chunks of a route.
    private func walls(_ map: String, chunks: Int) -> [BuildMat: Int] {
        let c = CourseGenerator.make(CourseRequest(type: .flat, durationMin: 45, seed: 3, mapID: map), ftp: 250, mass: 87)
        let w = WorldModel(course: c, choice: SceneryChoice())
        var out: [BuildMat: Int] = [:]
        for job in RouteDressing.jobs(w).filter({ $0.road == 0 }).prefix(chunks) {
            let ch = RouteDressing.buildChunk(w, job, units: .metric)
            // The chunk's own lit faces, and its houses' (in full: VillageDetail).
            let lit = [ch.geos.count > 2 ? ch.geos[2] : nil] + ch.village.baked.flatMap { $0.slots.filter { $0.slot == .props }.map(\.near) }
            for g in lit.compactMap({ $0?.geometry }) {
                guard let src = g.sources(for: .texcoord).first else { continue }
                let uvs: [SIMD2<Float>] = src.data.withUnsafeBytes { raw in
                    (0..<src.vectorCount).map { raw.loadUnaligned(fromByteOffset: src.dataOffset + $0 * src.dataStride, as: SIMD2<Float>.self) }
                }
                for uv in uvs where uv.y < -15.5 {
                    if let m = BuildMat(rawValue: Int(uv.x.rounded(.down))) { out[m, default: 0] += 1 }
                }
            }
        }
        return out
    }

    @Test func villageStreetsCarryTheirMaterials() {
        let valle = walls("geant", chunks: 1)       // the Col du Géant starts in Valle
        let lago = walls("lakeside", chunks: 1)     // and the Lakeside Loop in Lago
        print("[vernacular] Valle \(valle) · Lago \(lago)")
        #expect((valle[.logs] ?? 0) + (valle[.rubble] ?? 0) > (valle[.brick] ?? 0) + (valle[.render] ?? 0), "Valle is stone and timber")
        #expect((lago[.brick] ?? 0) > (lago[.logs] ?? 0) + (lago[.adobe] ?? 0), "Lago is brick")
    }
}
