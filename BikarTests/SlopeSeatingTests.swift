import Foundation
import Testing
import simd
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit

/// A scene's piece on wheels (`"slope": true`) stands with both ends on a hillside, whichever way it faces.
struct SlopeSeatingTests {
    @Test(arguments: ["base:scooter", "base:camper-80s", "base:bike-parked"], [Float(0), 0.7, 1.6, 3, -2.2])
    func wheelsStandOnTheSlope(_ ref: String, _ yaw: Float) throws {
        let box = try #require(ModelLibrary.model(ref)).bounds
        // (A van on a bank it may lean all the way with: `steepest`.)
        let k: Float = box.hi.x - box.lo.x < SlopeSeating.twoTracks ? 1 : 0.3
        let ground: (Float, Float) -> Float = { 12 + ($0 * 0.25 - $1 * 0.15) * k }
        let t = SlopeSeating.lean(ref, at: SIMD2(40, -20), yaw: yaw, scale: 1, lift: 0, ground: ground)
        for z in [box.lo.z, box.hi.z] {
            let p = t * SIMD4((box.lo.x + box.hi.x) / 2, 0, z, 1)
            #expect(abs(p.y - ground(p.x, p.z)) < 0.02, "\(ref) at \(z): \(p.y - ground(p.x, p.z)) m off the ground")
        }
        #expect(abs(simd_determinant(t) - 1) < 1e-3, "it's turned, not stretched or mirrored")
        // On level ground it stands as any piece does.
        let level = SlopeSeating.lean(ref, at: .zero, yaw: yaw, scale: 1, lift: 0) { _, _ in 3 }
        let plain = simd_float4x4.place(SIMD3(0, 3, 0), yaw: yaw)
        for c in 0..<4 { #expect(simd_distance(level[c], plain[c]) < 1e-3) }
    }

    @Test func aVanDoesNotLeanLikeTheHill() {
        let t = SlopeSeating.lean("base:camper-80s", at: .zero, yaw: 0.4, scale: 1, lift: 0) { x, z in x * 0.5 + z * 0.3 }
        let up = simd_normalize(SIMD3(t.columns.1.x, t.columns.1.y, t.columns.1.z))
        #expect(acos(up.y) * 180 / .pi < 10.5, "\(acos(up.y) * 180 / .pi)° off upright")
    }

    @Test func slopeIsReadStrictly() throws {
        func read(_ s: String) throws -> PropScene { try PropScene.read(Data(s.utf8)) }
        #expect(try read(#"{"pieces":[{"model":"base:scooter","at":[0,0],"slope":true}]}"#).pieces[0].slope)
        #expect(throws: MapDecodeError.self) { try read(#"{"pieces":[{"model":"base:scooter","at":[0,0],"slope":true,"flat":true}]}"#) }
    }
}
