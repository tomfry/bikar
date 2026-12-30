#if canImport(simd) && arch(arm64)
import simd
import XCTest
@testable import BikarCore

/// BikarCore's own simd functions (PortableSimd, used where Apple's aren't: Linux, Android, Windows) against Apple's,
/// bit for bit, on a spread of inputs: riders on every platform must work out the same lap. On arm64 only, which is
/// what PortableSimd follows (every iPhone, iPad and Apple-silicon Mac).
final class SimdParityTests: XCTestCase {
    /// A generator with a seed (SplitMix64), so a failure comes up again.
    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static let specialDoubles: [Double] = [
        0, -0.0, 1, -1, 0.5, 2, 3, 1e-9, 1e9, 1e-160, 1e160, .leastNonzeroMagnitude, .leastNormalMagnitude,
        .greatestFiniteMagnitude, -.greatestFiniteMagnitude, .infinity, -.infinity, .nan, .pi, 1 / 3,
    ]
    private static let specialFloats: [Float] = [
        0, -0.0, 1, -1, 0.5, 2, 3, 1e-9, 1e9, 1e-20, 1e19, .leastNonzeroMagnitude, .leastNormalMagnitude, 1e-40,
        .greatestFiniteMagnitude, -.greatestFiniteMagnitude, .infinity, -.infinity, .nan, .pi, 1 / 3,
    ]

    /// Numbers of every size: a map's metres, fractions, whole numbers, any bit pattern at all, and the awkward ones.
    private func double(_ g: inout Random) -> Double {
        switch g.next() % 10 {
        case 0...3: return Double.random(in: -20_000...20_000, using: &g)
        case 4, 5: return Double.random(in: -1...1, using: &g)
        case 6: return Double(Int.random(in: -1000...1000, using: &g))
        case 7: return Double(sign: Bool.random(using: &g) ? .plus : .minus, exponent: Int.random(in: -300...300, using: &g), significand: Double.random(in: 1..<2, using: &g))
        case 8: return Double(bitPattern: g.next())
        default: return Self.specialDoubles.randomElement(using: &g)!
        }
    }

    private func float(_ g: inout Random) -> Float {
        switch g.next() % 10 {
        case 0...3: return Float.random(in: -20_000...20_000, using: &g)
        case 4, 5: return Float.random(in: -1...1, using: &g)
        case 6: return Float(Int.random(in: -1000...1000, using: &g))
        case 7: return Float(sign: Bool.random(using: &g) ? .plus : .minus, exponent: Int.random(in: -40...40, using: &g), significand: Float.random(in: 1..<2, using: &g))
        case 8: return Float(bitPattern: UInt32(truncatingIfNeeded: g.next()))
        default: return Self.specialFloats.randomElement(using: &g)!
        }
    }

    /// The same bits, or both NaN (a NaN's payload isn't a number anyone reads).
    private func same(_ a: Double, _ b: Double) -> Bool { a.bitPattern == b.bitPattern || (a.isNaN && b.isNaN) }
    private func same(_ a: Float, _ b: Float) -> Bool { a.bitPattern == b.bitPattern || (a.isNaN && b.isNaN) }
    private func same(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Bool { same(a.x, b.x) && same(a.y, b.y) }
    private func same(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool { same(a.x, b.x) && same(a.y, b.y) && same(a.z, b.z) }
    private func same(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool { same(a.x, b.x) && same(a.y, b.y) }
    private func same(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { same(a.x, b.x) && same(a.y, b.y) && same(a.z, b.z) }

    private let rounds = 300_000

    func testDoublesMatchApple() {
        var g = Random(state: 0xB1CA_2)
        var bad: [String: Int] = [:]
        func check(_ name: String, _ ok: Bool) { if !ok { bad[name, default: 0] += 1 } }
        for _ in 0..<rounds {
            let a = SIMD3(double(&g), double(&g), double(&g)), b = SIMD3(double(&g), double(&g), double(&g))
            let t = SIMD3(double(&g), double(&g), double(&g))
            let a2 = SIMD2(a.x, a.y), b2 = SIMD2(b.x, b.y), t2 = SIMD2(t.x, t.y)
            check("dot3", same(PortableSimd.dot(a, b), simd_dot(a, b)))
            check("dot2", same(PortableSimd.dot(a2, b2), simd_dot(a2, b2)))
            check("lengthSquared3", same(PortableSimd.lengthSquared(a), simd_length_squared(a)))
            check("lengthSquared2", same(PortableSimd.lengthSquared(a2), simd_length_squared(a2)))
            check("length3", same(PortableSimd.length(a), simd_length(a)))
            check("length2", same(PortableSimd.length(a2), simd_length(a2)))
            check("distance3", same(PortableSimd.distance(a, b), simd_distance(a, b)))
            check("distance2", same(PortableSimd.distance(a2, b2), simd_distance(a2, b2)))
            check("distanceSquared3", same(PortableSimd.distanceSquared(a, b), simd_distance_squared(a, b)))
            check("distanceSquared2", same(PortableSimd.distanceSquared(a2, b2), simd_distance_squared(a2, b2)))
            check("cross3", same(PortableSimd.cross(a, b), simd_cross(a, b)))
            check("cross2", same(PortableSimd.cross(a2, b2), simd_cross(a2, b2)))
            check("mix3", same(PortableSimd.mix(a, b, t), simd_mix(a, b, t)))
            check("mix2", same(PortableSimd.mix(a2, b2, t2), simd_mix(a2, b2, t2)))
            check("normalize3", same(PortableSimd.normalize(a), simd_normalize(a)))
            check("normalize2", same(PortableSimd.normalize(a2), simd_normalize(a2)))
            check("min3", same(PortableSimd.min(a, b), simd_min(a, b)))
            check("min2", same(PortableSimd.min(a2, b2), simd_min(a2, b2)))
            check("max3", same(PortableSimd.max(a, b), simd_max(a, b)))
            check("max2", same(PortableSimd.max(a2, b2), simd_max(a2, b2)))
            check("reduceMin3", same(PortableSimd.reduceMin(a), simd_reduce_min(a)))
            check("reduceMin2", same(PortableSimd.reduceMin(a2), simd_reduce_min(a2)))
            check("reduceMax3", same(PortableSimd.reduceMax(a), simd_reduce_max(a)))
            check("reduceMax2", same(PortableSimd.reduceMax(a2), simd_reduce_max(a2)))
            check("abs3", same(PortableSimd.abs(a), simd_abs(a)))
            check("abs2", same(PortableSimd.abs(a2), simd_abs(a2)))
        }
        XCTAssertEqual(bad, [:], "differences from Apple's simd in \(rounds) rounds")
    }

    func testFloatsMatchApple() {
        var g = Random(state: 0xB1CA_4)
        var bad: [String: Int] = [:]
        func check(_ name: String, _ ok: Bool) { if !ok { bad[name, default: 0] += 1 } }
        for _ in 0..<rounds {
            let a = SIMD3(float(&g), float(&g), float(&g)), b = SIMD3(float(&g), float(&g), float(&g))
            let t = SIMD3(float(&g), float(&g), float(&g))
            let a2 = SIMD2(a.x, a.y), b2 = SIMD2(b.x, b.y), t2 = SIMD2(t.x, t.y)
            check("dot3", same(PortableSimd.dot(a, b), simd_dot(a, b)))
            check("dot2", same(PortableSimd.dot(a2, b2), simd_dot(a2, b2)))
            check("lengthSquared3", same(PortableSimd.lengthSquared(a), simd_length_squared(a)))
            check("lengthSquared2", same(PortableSimd.lengthSquared(a2), simd_length_squared(a2)))
            check("length3", same(PortableSimd.length(a), simd_length(a)))
            check("length2", same(PortableSimd.length(a2), simd_length(a2)))
            check("distance3", same(PortableSimd.distance(a, b), simd_distance(a, b)))
            check("distance2", same(PortableSimd.distance(a2, b2), simd_distance(a2, b2)))
            check("distanceSquared3", same(PortableSimd.distanceSquared(a, b), simd_distance_squared(a, b)))
            check("distanceSquared2", same(PortableSimd.distanceSquared(a2, b2), simd_distance_squared(a2, b2)))
            check("cross3", same(PortableSimd.cross(a, b), simd_cross(a, b)))
            check("cross2", same(PortableSimd.cross(a2, b2), simd_cross(a2, b2)))
            check("mix3", same(PortableSimd.mix(a, b, t), simd_mix(a, b, t)))
            check("mix2", same(PortableSimd.mix(a2, b2, t2), simd_mix(a2, b2, t2)))
            check("normalize3", same(PortableSimd.normalize(a), simd_normalize(a)))
            check("normalize2", same(PortableSimd.normalize(a2), simd_normalize(a2)))
            check("rsqrt", same(PortableSimd.rsqrt(a.x), simd_precise_rsqrt(a.x)))
            check("min3", same(PortableSimd.min(a, b), simd_min(a, b)))
            check("min2", same(PortableSimd.min(a2, b2), simd_min(a2, b2)))
            check("max3", same(PortableSimd.max(a, b), simd_max(a, b)))
            check("max2", same(PortableSimd.max(a2, b2), simd_max(a2, b2)))
            check("reduceMin3", same(PortableSimd.reduceMin(a), simd_reduce_min(a)))
            check("reduceMin2", same(PortableSimd.reduceMin(a2), simd_reduce_min(a2)))
            check("reduceMax3", same(PortableSimd.reduceMax(a), simd_reduce_max(a)))
            check("reduceMax2", same(PortableSimd.reduceMax(a2), simd_reduce_max(a2)))
            check("abs3", same(PortableSimd.abs(a), simd_abs(a)))
            check("abs2", same(PortableSimd.abs(a2), simd_abs(a2)))
        }
        XCTAssertEqual(bad, [:], "differences from Apple's simd in \(rounds) rounds")
    }

    /// The reciprocal square root's estimate over every exponent and the whole of its table: every Float whose low
    /// fifteen bits are clear, and a sample of the rest.
    func testFloatReciprocalSquareRootMatchesAppleEverywhere() {
        var bad = 0
        var bits: UInt32 = 0
        while bits < 0x7F80_0000 {
            let x = Float(bitPattern: bits)
            if !same(PortableSimd.rsqrt(x), simd_precise_rsqrt(x)) { bad += 1 }
            let y = Float(bitPattern: bits | (bits &* 2_654_435_761) >> 17)
            if !same(PortableSimd.rsqrt(y), simd_precise_rsqrt(y)) { bad += 1 }
            bits += 1 << 15
        }
        for i in 0..<(1 << 12) {
            let x = Float(bitPattern: UInt32(i) * 2047)
            if !same(PortableSimd.rsqrt(x), simd_precise_rsqrt(x)) { bad += 1 }
        }
        XCTAssertEqual(bad, 0)
    }
}
#endif
