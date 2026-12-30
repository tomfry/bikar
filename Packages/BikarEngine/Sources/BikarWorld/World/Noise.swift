import Foundation
import BikarCore

/// Deterministic 2D gradient noise, so the same course always grows the same hills.
public enum Noise {
    private static let grads: [(Float, Float)] = (0..<16).map { i in
        let a = Float(i) / 16 * 2 * .pi
        return (cos(a), sin(a))
    }

    @inline(__always) public static func hash(_ x: Int32, _ y: Int32, _ seed: UInt32) -> UInt32 {
        var h = UInt32(bitPattern: x) &* 0x8DA6_B343 ^ UInt32(bitPattern: y) &* 0xD816_3841 ^ seed &* 0xCB1A_B31F
        h ^= h >> 13
        h = h &* 0x5BD1_E995
        h ^= h >> 15
        return h
    }

    /// Uniform in [0, 1) for an integer cell.
    @inline(__always) public static func cell(_ x: Int32, _ y: Int32, _ seed: UInt32) -> Float {
        Float(hash(x, y, seed) & 0xFFFFFF) / Float(0x1000000)
    }

    /// Perlin-style gradient noise, roughly in [-1, 1].
    public static func gradient(_ x: Float, _ y: Float, _ seed: UInt32) -> Float {
        let fx = x.rounded(.down), fy = y.rounded(.down)
        let ix = Int32(fx), iy = Int32(fy)
        let dx = x - fx, dy = y - fy
        @inline(__always) func g(_ i: Int32, _ j: Int32, _ ox: Float, _ oy: Float) -> Float {
            let v = grads[Int(hash(i, j, seed) & 15)]
            return v.0 * ox + v.1 * oy
        }
        let u = dx * dx * dx * (dx * (dx * 6 - 15) + 10)
        let v = dy * dy * dy * (dy * (dy * 6 - 15) + 10)
        let n00 = g(ix, iy, dx, dy), n10 = g(ix + 1, iy, dx - 1, dy)
        let n01 = g(ix, iy + 1, dx, dy - 1), n11 = g(ix + 1, iy + 1, dx - 1, dy - 1)
        let a = n00 + (n10 - n00) * u
        let b = n01 + (n11 - n01) * u
        return (a + (b - a) * v) * 1.414
    }

    /// Fractal sum of octaves, roughly in [-1, 1].
    public static func fbm(_ x: Float, _ y: Float, _ seed: UInt32, octaves: Int = 4) -> Float {
        var sum: Float = 0, amp: Float = 0.5, fx = x, fy = y, norm: Float = 0
        for o in 0..<octaves {
            sum += amp * gradient(fx, fy, seed &+ UInt32(o) &* 101)
            norm += amp
            amp *= 0.5
            let nx = fx * 1.6 - fy * 1.2, ny = fx * 1.2 + fy * 1.6
            fx = nx + 3.1
            fy = ny - 1.7
        }
        return sum / norm
    }

    /// Ridged noise for mountain ranges: sharp crests, in [0, 1].
    static func ridged(_ x: Float, _ y: Float, _ seed: UInt32, octaves: Int = 5) -> Float {
        var sum: Float = 0, amp: Float = 0.5, fx = x, fy = y, norm: Float = 0, weight: Float = 1
        for o in 0..<octaves {
            var n = 1 - abs(gradient(fx, fy, seed &+ UInt32(o) &* 211))
            n *= n
            n *= weight
            weight = min(max(n * 1.6, 0), 1)
            sum += n * amp
            norm += amp
            amp *= 0.5
            let nx = fx * 1.7 - fy * 1.1, ny = fx * 1.1 + fy * 1.7
            fx = nx + 5.3
            fy = ny + 2.9
        }
        return sum / norm
    }
}

@inlinable @inline(__always) public func sstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

@inlinable @inline(__always) public func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
