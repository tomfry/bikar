import Metal
import simd
import BikarModelKit

/// One small repeating texture that the world's shaders read in place of working noise out per pixel (see
/// `WorldShaders.noiseDecl`): R tarmac grain, G ground detail, B smooth noise, A cloudy fbm. Made once, in code,
/// with its mipmaps, as plain numbers (not colours, so no sRGB).
extension RetroTextures {
    nonisolated(unsafe) static let noise: MTLTexture? = {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let n = 256
        // Value noise that repeats: a lattice of `cells` random values across the tile, smoothly joined.
        func lattice(_ cells: Int, _ seed: UInt32) -> [Float] {
            var v = [Float](repeating: 0, count: cells * cells)
            var s = seed &* 2654435761 &+ 12345
            for i in v.indices {
                s = s &* 1664525 &+ 1013904223
                v[i] = Float((s >> 8) & 0xFFFF) / 65535
            }
            return v
        }
        func sample(_ l: [Float], _ cells: Int, _ x: Int, _ y: Int) -> Float {
            let fx = Float(x) / Float(n) * Float(cells), fy = Float(y) / Float(n) * Float(cells)
            let i = Int(fx), j = Int(fy)
            var u = fx - Float(i), v = fy - Float(j)
            u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
            let i1 = (i + 1) % cells, j1 = (j + 1) % cells
            let a = l[j * cells + i], b = l[j * cells + i1], c = l[j1 * cells + i], d = l[j1 * cells + i1]
            let top: Float = a + (b - a) * u, bottom: Float = c + (d - c) * u
            return top + (bottom - top) * v
        }
        let fine = lattice(128, 1), speck = lattice(64, 2)
        typealias Octave = (values: [Float], cells: Int, weight: Float)
        func octave(_ cells: Int, _ weight: Float, _ seed: UInt32) -> Octave { (lattice(cells, seed), cells, weight) }
        let g: [Octave] = [octave(8, 0.34, 3), octave(16, 0.28, 4), octave(32, 0.22, 5), octave(64, 0.16, 6)]
        let smooth = lattice(16, 7)
        let fbm: [Octave] = [octave(8, 0.5, 8), octave(16, 0.25, 9), octave(32, 0.125, 10), octave(64, 0.0625, 11), octave(128, 0.0625, 12)]
        var px = [UInt8](repeating: 0, count: n * n * 4)
        var white: UInt32 = 99
        for y in 0..<n {
            for x in 0..<n {
                white = white &* 1664525 &+ 1013904223
                let w = Float((white >> 8) & 0xFFFF) / 65535
                // Tarmac: every texel its own stone, over slightly larger flecks.
                let r: Float = w * 0.5 + sample(fine, 128, x, y) * 0.3 + sample(speck, 64, x, y) * 0.2
                var gg: Float = 0, a: Float = 0
                for o in g { gg += sample(o.values, o.cells, x, y) * o.weight }
                for o in fbm { a += sample(o.values, o.cells, x, y) * o.weight }
                let b: Float = sample(smooth, 16, x, y)
                let o = (y * n + x) * 4
                px[o] = UInt8(max(0, min(255, r * 255)))
                px[o + 1] = UInt8(max(0, min(255, gg * 255)))
                px[o + 2] = UInt8(max(0, min(255, b * 255)))
                px[o + 3] = UInt8(max(0, min(255, a * 255)))
            }
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
        d.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: px, bytesPerRow: n * 4)
        // The smaller levels, each the average of four texels of the one above.
        var level = px, size = n, mip = 1
        while size > 1 {
            let half = size / 2
            var next = [UInt8](repeating: 0, count: half * half * 4)
            for y in 0..<half {
                for x in 0..<half {
                    let r0 = (2 * y) * size + 2 * x, r1 = (2 * y + 1) * size + 2 * x
                    for c in 0..<4 {
                        var s = Int(level[r0 * 4 + c])
                        s += Int(level[(r0 + 1) * 4 + c])
                        s += Int(level[r1 * 4 + c])
                        s += Int(level[(r1 + 1) * 4 + c])
                        next[(y * half + x) * 4 + c] = UInt8(s / 4)
                    }
                }
            }
            tex.replace(region: MTLRegionMake2D(0, 0, half, half), mipmapLevel: mip, withBytes: next, bytesPerRow: half * 4)
            level = next; size = half; mip += 1
        }
        return tex
    }()
}
