import Foundation
import simd
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What lies on the ground lies on the ground that's drawn (`DrapeFit`), and a map's own plants keep their crowns off its
/// roads (`MapPlants.crowds`).
struct DrapeFitTests {
    /// A ribbon 4 m wide along x, a quad every 6 m, `lift` over the ground.
    private func ribbon(_ quads: Int, lift: Float = 0.12) -> MeshData {
        var m = MeshData()
        for i in 0...quads {
            m.vertex(SIMD3(Float(i) * 6, lift, -2), .one)
            m.vertex(SIMD3(Float(i) * 6, lift, 2), .one)
        }
        for i in 0..<quads {
            let k = UInt32(i * 2)
            m.quad(k, k + 1, k + 2, k + 3)
        }
        return m
    }

    @Test func levelGroundCutsNothing() {
        let flat = ribbon(8)
        let laid = DrapeFit.laid(flat, matrix_identity_float4x4, tint: .one, on: .init { _, _ in 5 })
        #expect(laid.indices.count == flat.indices.count)
        #expect(laid.positions.allSatisfy { abs($0.y - 5.12) < 1e-4 })
        // Nor does an even slope: a flat face lies along it.
        let slope = DrapeFit.laid(flat, matrix_identity_float4x4, tint: .one, on: .init { x, z in x * 0.3 - z * 0.2 })
        #expect(slope.indices.count == flat.indices.count)
    }

    /// Less is cut on a lighter graphics level.
    @Test func howFarOutItsCutGoesByTheGraphics() {
        let reach = [GraphicsQuality.ultra, .spectacular, .balanced, .smooth].map { MapPlacements.drapeReach(.init($0)) }
        #expect(reach[0] == 120 && abs(reach[1] - 120) < 0.2 && abs(reach[2] - 75) < 1 && reach[3] < 46)
    }

    /// Over ground that folds between the ribbon's corners, no part of it goes under, and its faces still meet.
    @Test func aRibbonFollowsAFold() {
        // Ridges 6 m apart, half way between the ribbon's own corners, as steep as a bank by a road.
        let ground: (Float, Float) -> Float = { x, z in 1.5 * abs(((x + 0.4 * z) / 6).truncatingRemainder(dividingBy: 1) - 0.5) }
        let source = ribbon(10)
        let laid = DrapeFit.laid(source, matrix_identity_float4x4, tint: .one, on: .init(height: ground))
        #expect(laid.indices.count > source.indices.count && laid.indices.count < source.indices.count * 80)
        #expect(laid.positions.count == laid.colors.count && laid.positions.count == laid.uvs.count)
        var edges: [SIMD2<UInt32>: Int] = [:]
        for t in stride(from: 0, to: laid.indices.count, by: 3) {
            let f = (0..<3).map { laid.indices[t + $0] }
            let p = f.map { laid.positions[Int($0)] }
            let c = (p[0] + p[1] + p[2]) / 3
            #expect(c.y > ground(c.x, c.z) - 0.15, "under the grass at \(c)")
            for k in 0..<3 { edges[SIMD2(min(f[k], f[(k + 1) % 3]), max(f[k], f[(k + 1) % 3])), default: 0] += 1 }
        }
        // An edge has a face on each side but round the ribbon's outline, whose length is what it was: no gaps inside.
        let outline = edges.filter { $0.value == 1 }.reduce(Float(0)) { sum, e in
            let a = laid.positions[Int(e.key.x)], b = laid.positions[Int(e.key.y)]
            return sum + simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z))
        }
        #expect(edges.values.allSatisfy { $0 <= 2 })
        #expect(abs(outline - (2 * 60 + 2 * 4)) < 0.01)
        // Out of sight of a road it's left as it is.
        let far = DrapeFit.laid(source, matrix_identity_float4x4, tint: .one, on: .init(height: ground, close: { _, _ in false }))
        #expect(far.indices.count == source.indices.count)
    }

    /// Over ground rough at every metre the cutting ends: a long edge that happens to lie as it should, beside two that
    /// don't, mustn't have the slivers between them halved for ever.
    @Test func roughGroundIsntCutForEver() {
        func corner(_ i: Float, _ j: Float) -> Float { Float(0.25 * sin(Double(i) * 2.1 + Double(j) * 4.7)) }
        let rough: (Float, Float) -> Float = { x, z in
            let i = x.rounded(.down), j = z.rounded(.down), u = x - i, v = z - j
            let near = corner(i, j) * (1 - u) + corner(i + 1, j) * u
            let next = corner(i, j + 1) * (1 - u) + corner(i + 1, j + 1) * u
            return near * (1 - v) + next * v
        }
        let source = ribbon(10)
        let laid = DrapeFit.laid(source, matrix_identity_float4x4, tint: .one, on: .init(height: rough))
        #expect(laid.indices.count > source.indices.count && laid.indices.count < source.indices.count * 200)
    }

    @Test func aMapsOwnPlantsKeepTheirCrownsOffTheRoad() {
        // A block oak, 3.5 m from trunk to edge, at its largest: its edge 9 m from the road's middle or more.
        #expect(MapPlants.crowds(3.5, scale: 1.37, roadDist: 13, blocky: true))
        #expect(!MapPlants.crowds(3.5, scale: 1.37, roadDist: 14, blocky: true))
        // Bikar's own plants go by the scatter's own rules.
        #expect(!MapPlants.crowds(nil, scale: 1, roadDist: 8.6, blocky: false))
    }
}
