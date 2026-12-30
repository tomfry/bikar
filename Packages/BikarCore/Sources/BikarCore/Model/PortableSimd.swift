import Foundation

// Apple's simd functions, for platforms that haven't got them (Linux, and so Android and Windows).
//
// The vector types (SIMD2, SIMD3) are Swift's own and are everywhere; the free functions on them (simd_distance,
// simd_cross…) are Apple's, from <simd/simd.h>. BikarCore's maps and laps are worked out with them, and riders on every
// platform have to get the same lap, so each function here computes exactly what Apple's does on arm64 (every iPhone,
// iPad and Apple-silicon Mac), bit for bit: the same operations in the same order, fused where Apple's are fused.
//
//   - `PortableSimd.distance(a, b)` and the rest are built on every platform, so a test on a Mac can call both
//     (SimdParityTests checks each against Apple's on a spread of inputs).
//   - `simd_distance(a, b)` and the rest, at the bottom, are the same functions under Apple's names, and exist only
//     where Apple's don't (`#if !canImport(simd)`). On Apple's platforms the code calls Apple's.
//
// What Apple's do on arm64, which isn't always what their names suggest (read from the SDK's simd headers, and
// measured):
//
//   - `dot` is the products added left to right (x, then y, then z), not fused.
//   - `length` and `distance` are a true square root of that.
//   - `cross` and `mix` are fused: clang contracts `a*b - c*d` and `x + t*(y - x)` within the one expression into a
//     fused multiply-add, so `mix` is fma(t, y − x, x) and each lane of `cross` fma(a, b, −(c·d)).
//   - `normalize` in Double is the vector times 1/√(length²). In Float it's the vector times NEON's reciprocal square
//     root: the processor's estimate (FRSQRTE, eight bits from a table the architecture defines) refined by two
//     Newton steps (FRSQRTS), which is a few units in the last place off 1/√x. `rsqrtEstimate` and `rsqrtStep` below
//     are those two instructions as the Arm architecture manual defines them.
//   - `min`, `max`, and the reductions of two and three Floats and three Doubles take the number where one of a pair
//     is a (quiet) NaN, and count −0 below +0 (FMINNM, FMAXNM). The reductions of two Doubles are NaN if either is (FMINV, FMAXV).
//
// On Intel Macs Apple's own differ from these in their NaNs and in Float `normalize` (SSE's estimate is another
// table); nothing races on one, and the parity test runs on arm64 only.

/// Apple's simd functions as arm64 computes them, in plain Swift.
public enum PortableSimd {
    // MARK: Products and lengths

    @inlinable public static func dot<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> T {
        let p = a * b
        return p.x + p.y
    }

    @inlinable public static func dot<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> T {
        let p = a * b
        return p.x + p.y + p.z
    }

    @inlinable public static func lengthSquared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> T { dot(a, a) }
    @inlinable public static func lengthSquared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { dot(a, a) }
    @inlinable public static func length<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> T { lengthSquared(a).squareRoot() }
    @inlinable public static func length<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { lengthSquared(a).squareRoot() }
    @inlinable public static func distance<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> T { length(a - b) }
    @inlinable public static func distance<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> T { length(a - b) }
    @inlinable public static func distanceSquared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> T { lengthSquared(a - b) }
    @inlinable public static func distanceSquared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> T { lengthSquared(a - b) }

    /// The cross product of two vectors on the plane: (0, 0, a.x·b.y − a.y·b.x), fused as Apple's is.
    @inlinable public static func cross<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> SIMD3<T> {
        SIMD3(0, 0, (-(a.y * b.x)).addingProduct(a.x, b.y))
    }

    /// The cross product, each lane fma(a, b, −(c·d)) as Apple's is.
    @inlinable public static func cross<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> SIMD3<T> {
        // Lane by lane, with a scalar's true negation: a vector's `-v` is 0 − v, which loses the sign of a zero.
        SIMD3(
            (-(a.z * b.y)).addingProduct(a.y, b.z),
            (-(a.x * b.z)).addingProduct(a.z, b.x),
            (-(a.y * b.x)).addingProduct(a.x, b.y))
    }

    /// x + t·(y − x), fused: fma(t, y − x, x).
    @inlinable public static func mix<T: BinaryFloatingPoint & SIMDScalar>(_ x: SIMD2<T>, _ y: SIMD2<T>, _ t: SIMD2<T>) -> SIMD2<T> {
        x.addingProduct(t, y - x)
    }

    @inlinable public static func mix<T: BinaryFloatingPoint & SIMDScalar>(_ x: SIMD3<T>, _ y: SIMD3<T>, _ t: SIMD3<T>) -> SIMD3<T> {
        x.addingProduct(t, y - x)
    }

    // MARK: Unit vectors

    public static func normalize(_ a: SIMD2<Double>) -> SIMD2<Double> { a * (1 / lengthSquared(a).squareRoot()) }
    public static func normalize(_ a: SIMD3<Double>) -> SIMD3<Double> { a * (1 / lengthSquared(a).squareRoot()) }
    public static func normalize(_ a: SIMD2<Float>) -> SIMD2<Float> { a * rsqrt(lengthSquared(a)) }
    public static func normalize(_ a: SIMD3<Float>) -> SIMD3<Float> { a * rsqrt(lengthSquared(a)) }

    /// 1/√x as Apple's `simd_precise_rsqrt` works it out in Float on arm64: the estimate, then two Newton steps.
    public static func rsqrt(_ x: Float) -> Float {
        var r = rsqrtEstimate(x)
        r = r * rsqrtStep(x, r * r)
        return r * rsqrtStep(x, r * r)
    }

    /// Arm's FRSQRTE for a single: an estimate of 1/√x good to eight bits (the Arm architecture manual's
    /// FPRSqrtEstimate and RecipSqrtEstimate).
    public static func rsqrtEstimate(_ x: Float) -> Float {
        if x.isNaN { return Float(bitPattern: x.bitPattern | 0x0040_0000) }
        if x == 0 { return x.sign == .minus ? -.infinity : .infinity }
        if x.sign == .minus { return Float(bitPattern: 0x7FC0_0000) }
        if x.isInfinite { return 0 }
        let bits = x.bitPattern
        // The fraction as 52 bits, the single's 23 at the top.
        var fraction = UInt64(bits & 0x007F_FFFF) << 29
        var exp = Int((bits >> 23) & 0xFF)
        if exp == 0 {
            while fraction & (1 << 51) == 0 {
                fraction = (fraction << 1) & 0x000F_FFFF_FFFF_FFFF
                exp -= 1
            }
            fraction = (fraction << 1) & 0x000F_FFFF_FFFF_FFFF
        }
        // The operand scaled to 0.25 ≤ x < 1 in nine bits: an even exponent's in [0.5, 1), an odd one's in [0.25, 0.5).
        let scaled = exp & 1 == 0 ? Int(0x100 | (fraction >> 44)) : Int(0x80 | (fraction >> 45))
        let resultExp = (380 - exp) >> 1
        var a = scaled
        if a < 256 {
            a = a * 2 + 1
        } else {
            a = (a >> 1) << 1
            a = (a + 1) * 2
        }
        var b = 512
        while a * (b + 1) * (b + 1) < 1 << 28 { b += 1 }
        let estimate = (b + 1) / 2
        return Float(bitPattern: UInt32(resultExp & 0xFF) << 23 | UInt32(estimate & 0xFF) << 15)
    }

    /// Arm's FRSQRTS for singles: (3 − a·b) / 2, worked out exactly and rounded once (FPRSqrtStepFused).
    public static func rsqrtStep(_ a: Float, _ b: Float) -> Float {
        if a.isNaN || b.isNaN {
            // A signalling NaN comes first, then the first operand's; quietened.
            let pick = a.isSignalingNaN ? -a : b.isSignalingNaN ? b : a.isNaN ? -a : b
            return Float(bitPattern: pick.bitPattern | 0x0040_0000)
        }
        if (a.isInfinite && b == 0) || (a == 0 && b.isInfinite) { return 1.5 }
        if a.isInfinite || b.isInfinite { return (a.sign == b.sign) ? -.infinity : .infinity }
        // Halve the larger operand (exact, unless both are so small the product can't move 1.5), then fuse.
        return a.magnitude >= b.magnitude ? Float(1.5).addingProduct(-(a * 0.5), b) : Float(1.5).addingProduct(-a, b * 0.5)
    }

    // MARK: Smallest and largest

    /// The smaller of two numbers as Arm's FMINNM has it: the number if the other is a quiet NaN, and −0 under +0.
    @inlinable public static func minNumber<T: BinaryFloatingPoint & SIMDScalar>(_ a: T, _ b: T) -> T {
        if a.isSignalingNaN || b.isSignalingNaN { return .nan }
        if a.isNaN { return b }
        if b.isNaN { return a }
        if a == b { return a.sign == .minus ? a : b }
        return a < b ? a : b
    }

    /// The larger of two numbers as Arm's FMAXNM has it: the number if the other is a quiet NaN, and +0 over −0.
    @inlinable public static func maxNumber<T: BinaryFloatingPoint & SIMDScalar>(_ a: T, _ b: T) -> T {
        if a.isSignalingNaN || b.isSignalingNaN { return .nan }
        if a.isNaN { return b }
        if b.isNaN { return a }
        if a == b { return a.sign == .plus ? a : b }
        return a > b ? a : b
    }

    @inlinable public static func min<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> SIMD2<T> {
        SIMD2(minNumber(a.x, b.x), minNumber(a.y, b.y))
    }

    @inlinable public static func min<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> SIMD3<T> {
        SIMD3(minNumber(a.x, b.x), minNumber(a.y, b.y), minNumber(a.z, b.z))
    }

    @inlinable public static func max<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> SIMD2<T> {
        SIMD2(maxNumber(a.x, b.x), maxNumber(a.y, b.y))
    }

    @inlinable public static func max<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> SIMD3<T> {
        SIMD3(maxNumber(a.x, b.x), maxNumber(a.y, b.y), maxNumber(a.z, b.z))
    }

    public static func reduceMin(_ a: SIMD2<Float>) -> Float { minNumber(a.x, a.y) }
    public static func reduceMax(_ a: SIMD2<Float>) -> Float { maxNumber(a.x, a.y) }
    /// Two Doubles go through NEON's FMINV, which is NaN if either is.
    public static func reduceMin(_ a: SIMD2<Double>) -> Double { a.x.isNaN || a.y.isNaN ? .nan : minNumber(a.x, a.y) }
    public static func reduceMax(_ a: SIMD2<Double>) -> Double { a.x.isNaN || a.y.isNaN ? .nan : maxNumber(a.x, a.y) }
    /// Three are taken x with z, then y, as Apple's are.
    @inlinable public static func reduceMin<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { minNumber(minNumber(a.x, a.z), a.y) }
    @inlinable public static func reduceMax<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { maxNumber(maxNumber(a.x, a.z), a.y) }

    @inlinable public static func abs<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> SIMD2<T> { SIMD2(a.x.magnitude, a.y.magnitude) }
    @inlinable public static func abs<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> SIMD3<T> { SIMD3(a.x.magnitude, a.y.magnitude, a.z.magnitude) }
}

#if !canImport(simd)
// Apple's names, where Apple's aren't.

@inlinable public func simd_dot<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> T { PortableSimd.dot(a, b) }
@inlinable public func simd_dot<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> T { PortableSimd.dot(a, b) }
@inlinable public func simd_length_squared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> T { PortableSimd.lengthSquared(a) }
@inlinable public func simd_length_squared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { PortableSimd.lengthSquared(a) }
@inlinable public func simd_length<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> T { PortableSimd.length(a) }
@inlinable public func simd_length<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { PortableSimd.length(a) }
@inlinable public func simd_distance<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> T { PortableSimd.distance(a, b) }
@inlinable public func simd_distance<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> T { PortableSimd.distance(a, b) }
@inlinable public func simd_distance_squared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> T { PortableSimd.distanceSquared(a, b) }
@inlinable public func simd_distance_squared<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> T { PortableSimd.distanceSquared(a, b) }
@inlinable public func simd_cross<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> SIMD3<T> { PortableSimd.cross(a, b) }
@inlinable public func simd_cross<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> SIMD3<T> { PortableSimd.cross(a, b) }
@inlinable public func simd_mix<T: BinaryFloatingPoint & SIMDScalar>(_ x: SIMD2<T>, _ y: SIMD2<T>, _ t: SIMD2<T>) -> SIMD2<T> { PortableSimd.mix(x, y, t) }
@inlinable public func simd_mix<T: BinaryFloatingPoint & SIMDScalar>(_ x: SIMD3<T>, _ y: SIMD3<T>, _ t: SIMD3<T>) -> SIMD3<T> { PortableSimd.mix(x, y, t) }
public func simd_normalize(_ a: SIMD2<Double>) -> SIMD2<Double> { PortableSimd.normalize(a) }
public func simd_normalize(_ a: SIMD3<Double>) -> SIMD3<Double> { PortableSimd.normalize(a) }
public func simd_normalize(_ a: SIMD2<Float>) -> SIMD2<Float> { PortableSimd.normalize(a) }
public func simd_normalize(_ a: SIMD3<Float>) -> SIMD3<Float> { PortableSimd.normalize(a) }
@inlinable public func simd_min<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> SIMD2<T> { PortableSimd.min(a, b) }
@inlinable public func simd_min<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> SIMD3<T> { PortableSimd.min(a, b) }
@inlinable public func simd_max<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>, _ b: SIMD2<T>) -> SIMD2<T> { PortableSimd.max(a, b) }
@inlinable public func simd_max<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>, _ b: SIMD3<T>) -> SIMD3<T> { PortableSimd.max(a, b) }
public func simd_reduce_min(_ a: SIMD2<Float>) -> Float { PortableSimd.reduceMin(a) }
public func simd_reduce_max(_ a: SIMD2<Float>) -> Float { PortableSimd.reduceMax(a) }
public func simd_reduce_min(_ a: SIMD2<Double>) -> Double { PortableSimd.reduceMin(a) }
public func simd_reduce_max(_ a: SIMD2<Double>) -> Double { PortableSimd.reduceMax(a) }
@inlinable public func simd_reduce_min<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { PortableSimd.reduceMin(a) }
@inlinable public func simd_reduce_max<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> T { PortableSimd.reduceMax(a) }
@inlinable public func simd_abs<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> SIMD2<T> { PortableSimd.abs(a) }
@inlinable public func simd_abs<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> SIMD3<T> { PortableSimd.abs(a) }
/// `abs` of a vector, as simd's Swift overlay has it (simd_abs).
@inlinable public func abs<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD2<T>) -> SIMD2<T> { PortableSimd.abs(a) }
@inlinable public func abs<T: BinaryFloatingPoint & SIMDScalar>(_ a: SIMD3<T>) -> SIMD3<T> { PortableSimd.abs(a) }
#endif
