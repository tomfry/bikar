import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Each country's own tarmac (Base/country.json's `roads`): its colour and wear run from one country's into the next's with no
/// line across the road, and reach the road's mesh.
@MainActor @Suite(.serialized) struct RoadCountryTests {
    private static func world(_ map: String) -> WorldModel {
        let c = CourseGenerator.make(CourseRequest(type: .hilly, durationMin: 60, seed: 9, mapID: map), ftp: 250, mass: 80)
        return WorldModel(course: c, choice: SceneryChoice())
    }

    @Test(arguments: ["grandtour", "saddle"]) func countriesBlendAlongTheRoad(_ map: String) throws {
        let w = Self.world(map), step = 5.0
        var last: SIMD3<Float>?, before: SIMD2<Float>?, lastBiome: Biome?, seen: Set<Biome> = [], borders: [String] = []
        for s in stride(from: 0, to: w.route.main.length, by: step) {
            let mix = w.biomeWeights(line: -1, s: s), col = w.roadColour(.tarmac, mix), b = w.dominant(mix)
            let wear = w.roadWear(mix, at: w.route.main.position(s))
            #expect(abs(wear.x) <= 1 && abs(wear.y) <= 1)
            // (A step nobody sees: a twentieth of the colour in 5 m.)
            if let last { #expect(simd_reduce_max(abs(col - last)) < 0.05 * simd_reduce_max(col), "\(map) at \(Int(s))") }
            if let before { #expect(simd_reduce_max(abs(wear - before)) < 0.25, "\(map) at \(Int(s))") }
            if let l = lastBiome, l != b { borders.append("\(l)>\(b) \(Int(s))") }
            seen.insert(b); last = col; before = wear; lastBiome = b
        }
        print("[road countries] \(map): \(borders.joined(separator: ", "))")
        #expect(seen.count > 2)
    }

    @Test func theRoadsMeshCarriesItsWear() throws {
        let w = Self.world("highway"), road = try #require(RouteDressing.roads(w).first)
        var ch = RouteDressing.Chunk()
        RouteDressing.surface(w, road, 2000, 2200, &ch)
        #expect(ch.road.uvs3.count == ch.road.positions.count && ch.road.uvs2.count == ch.road.positions.count)
        let dust = ch.road.uvs3.map(\.y).reduce(0, +) / Float(ch.road.uvs3.count) - 2
        #expect(dust > 0.5, "the desert's road is dusty: \(dust)")
        // (Frost and leaves are the minus side of dust and repairs; the shader never sees a negative coordinate.)
        #expect(RoadPictures.stored(SIMD2(-1, -1)) == SIMD2(1, 1))
        #expect(ch.road.uvs3.allSatisfy { $0.x >= 0 && $0.y >= 0 })
        // (A wood's road: leaves, and no dust for the shader to lay over them.)
        let wood = Self.world("grandtour"), under = try #require(RouteDressing.roads(wood).first)
        var there = RouteDressing.Chunk()
        RouteDressing.surface(wood, under, 5950, 6050, &there)
        #expect(there.road.uvs3.allSatisfy { $0.x < 1.5 && $0.y < 2.02 })
        #expect(ch.road.makeGeometry()?.geometry.sources(for: .texcoord).count == 3)
    }

    /// The figures painted on a road know their edges from their middles, for the paint to be scuffed from the edge in.
    @Test func theFiguresOnTheRoadHaveEdges() throws {
        let box = try #require(Furniture.book.livery?.flash?.number)
        for n in 0...9 {
            let m = try #require(RouteDressing.figures("\(n)", in: box, edges: true))
            #expect(m.uvs.contains { $0.y > 0.99 } && m.uvs.contains { $0.y < 0.01 }, "\(n)")
        }
    }
}
