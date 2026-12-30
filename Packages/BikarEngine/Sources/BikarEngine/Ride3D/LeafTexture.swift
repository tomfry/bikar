import CoreGraphics
import ImageIO
import Metal
import MetalKit
import UIKit
import BikarCore
import BikarModelKit

/// Base's leaf picture (Base/textures/leaves.png), for trees drawn as cards (PropKit.leafCards): four sprays of leaves,
/// one to each quarter, laid out as the drawn ones below, which stand in where the app hasn't got the picture. Its alpha
/// cuts the leaves out and its red is how light each leaf is, both plain numbers rather than a colour, and the
/// clear ground is given the light of the leaves round it, so no dark edge comes in as it's made smaller.
enum LeafPicture {
    /// The shader cuts a card out where the alpha is under this (`WorldShaders.leafCard`, seen face on).
    static let cut: Float = 0.45

    @MainActor private static var made: [Int: MTLTexture] = [:]

    /// The leaves the world's trees wear: the picture at up to `side` pixels square, or the drawn ones.
    @MainActor static func texture(side: Int) -> MTLTexture? {
        if let t = made[side] { return t }
        guard let device = MTLCreateSystemDefaultDevice(),
              let url = Bundle.main.url(forResource: "leaves", withExtension: "png", subdirectory: BaseFolder.textures),
              let t = texture(of: url, side: side, device: device, under: grasses) else { return RetroTextures.leaves }
        made[side] = t
        return t
    }

    /// Base's picture of grass (Base/textures/grasses.png), laid out as the leaves' is, for the cards of the verges' and
    /// meadows' grass (`MeshData.grassKind`).
    private static var grasses: URL? { Bundle.main.url(forResource: "grasses", withExtension: "png", subdirectory: BaseFolder.textures) }

    /// One size of the picture: how light and how solid each pixel is, 0-1. While it's made smaller the light is times the
    /// alpha, as iOS reads a picture, so the clear ground counts for nothing; `solid` divides it out.
    struct Level {
        var side: Int
        var light: [Float], alpha: [Float]

        /// How much of a quarter (0-3) is leaf rather than cut out, with its alpha made `scale` times as strong.
        func leaf(_ quarter: Int, scale: Float = 1) -> Float {
            let h = side / 2, x0 = quarter % 2 * h, y0 = quarter / 2 * h
            var n = 0
            for y in y0..<(y0 + h) { for x in x0..<(x0 + h) where alpha[y * side + x] * scale >= LeafPicture.cut { n += 1 } }
            return Float(n) / Float(h * h)
        }

        var halved: Level {
            let n = side / 2
            var out = Level(side: n, light: .init(repeating: 0, count: n * n), alpha: .init(repeating: 0, count: n * n))
            for y in 0..<n { for x in 0..<n {
                let i = 2 * y * side + 2 * x
                out.light[y * n + x] = (light[i] + light[i + 1] + light[i + side] + light[i + side + 1]) / 4
                out.alpha[y * n + x] = (alpha[i] + alpha[i + 1] + alpha[i + side] + alpha[i + side + 1]) / 4
            } }
            return out
        }

        /// Its leaves' own light, and on the clear ground that of the leaves round it, from the next size down (`smaller`).
        func solid(_ smaller: Level?) -> Level {
            var out = self
            for i in light.indices {
                out.light[i] = alpha[i] > 0.02 ? min(light[i] / alpha[i], 1) : smaller.map { $0.light[i / side / 2 * $0.side + i % side / 2] } ?? 0.5
            }
            return out
        }
    }

    /// The picture and each smaller size of it, from `side` pixels down. Averaging spreads the gaps between leaves over
    /// the leaves, so a far tree would thin: each quarter's alpha is made stronger until as much of it is leaf as in the
    /// full picture. Nil if it isn't a square, 8-bit picture with alpha, its side a power of two.
    static func levels(of url: URL, side: Int) -> [Level]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == image.height, image.width >= 4, image.width.nonzeroBitCount == 1, image.bitsPerComponent == 8,
              image.bitsPerPixel == 32, [.last, .premultipliedLast].contains(image.alphaInfo), [CGImageByteOrderInfo.orderDefault, .order32Big].contains(image.byteOrderInfo),
              let data = image.dataProvider?.data as Data? else { return nil }
        let n = image.width, row = image.bytesPerRow
        guard data.count >= row * (n - 1) + n * 4 else { return nil }
        var full = Level(side: n, light: .init(repeating: 0, count: n * n), alpha: .init(repeating: 0, count: n * n))
        let straight = image.alphaInfo == .last
        data.withUnsafeBytes { b in
            for y in 0..<n { for x in 0..<n {
                let a = Float(b[y * row + x * 4 + 3]) / 255
                full.alpha[y * n + x] = a
                full.light[y * n + x] = Float(b[y * row + x * 4]) / 255 * (straight ? a : 1)
            } }
        }
        let leaf = (0..<4).map { full.leaf($0) }
        var plain = [full]
        while plain.last!.side > 2 { plain.append(plain.last!.halved) }
        var out: [Level] = []
        for (k, p) in plain.enumerated().reversed() {
            var level = p.solid(out.last)
            if k > 0 {
                let h = p.side / 2
                for q in 0..<4 where leaf[q] > 0 {
                    var low: Float = 0, high: Float = 64
                    for _ in 0..<16 {
                        let mid = (low + high) / 2
                        if p.leaf(q, scale: mid) >= leaf[q] { high = mid } else { low = mid }
                    }
                    for y in 0..<h { for x in 0..<h {
                        let i = (q / 2 * h + y) * p.side + q % 2 * h + x
                        level.alpha[i] = min(p.alpha[i] * high, 1)
                    } }
                }
            }
            out.append(level)
        }
        out = out.reversed().filter { $0.side <= side }
        return out
    }

    /// The picture as a texture: two bytes a pixel, its light read as red, green and blue. `under`: a second picture of the
    /// same size, in the texture's lower half (one texture for every card, so grass costs no material of its own).
    static func texture(of url: URL, side: Int, device: MTLDevice, under: URL? = nil) -> MTLTexture? {
        guard let levels = levels(of: url, side: side), let first = levels.first else { return nil }
        let below = under.flatMap { Self.levels(of: $0, side: side) }.flatMap { $0.count == levels.count && $0.first?.side == first.side ? $0 : nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: first.side, height: first.side * (below == nil ? 1 : 2), mipmapped: true)
        d.mipmapLevelCount = levels.count
        d.usage = .shaderRead
        d.swizzle = MTLTextureSwizzleChannels(red: .red, green: .red, blue: .red, alpha: .green)
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        for (k, l) in levels.enumerated() {
            let sheets = [l] + (below.map { [$0[k]] } ?? [])
            var bytes = [UInt8]()
            bytes.reserveCapacity(l.side * l.side * 2 * sheets.count)
            for s in sheets {
                for i in 0..<(s.side * s.side) {
                    bytes.append(UInt8((s.light[i] * 255).rounded()))
                    bytes.append(UInt8((s.alpha[i] * 255).rounded()))
                }
            }
            bytes.withUnsafeBytes { t.put($0, width: l.side, height: l.side * sheets.count, level: k) }
        }
        return t
    }
}

/// The drawn leaves, where Base's picture isn't in the app: four sprays of leaves on a clear ground, one to each quarter
/// of the texture. Alpha cuts the spray out; red is how light each leaf is. Drawn once, in code.
///   0 (top left) dense broadleaf · 1 (top right) light and open · 2 (bottom left) bush · 3 (bottom right) a conifer's
///   bough: a ragged point of needles, tip at the top
extension RetroTextures {
    nonisolated(unsafe) static let leaves: MTLTexture? = {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let n = 512, half = 256
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: n, height: n))
        // y runs down the image, as the texture's v does.
        ctx.translateBy(x: 0, y: CGFloat(n))
        ctx.scaleBy(x: 1, y: -1)
        var seed: UInt32 = 20261111
        func rnd() -> CGFloat {
            seed = seed &* 1664525 &+ 1013904223
            return CGFloat((seed >> 8) & 0xFFFF) / 65535
        }
        // (leaves, leaf length as a share of the tile, how far out the spray reaches, how ragged its edge is)
        let sprays: [(count: Int, leaf: CGFloat, reach: CGFloat, ragged: CGFloat)] = [(420, 0.085, 0.43, 0.22), (230, 0.07, 0.42, 0.45), (380, 0.075, 0.42, 0.18), (400, 0.09, 0.43, 0.28)]
        for (t, spray) in sprays.enumerated() where t < 3 {
            let ox = CGFloat(t % 2) * CGFloat(half), oy = CGFloat(t / 2) * CGFloat(half)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: ox + 4, y: oy + 4, width: CGFloat(half) - 8, height: CGFloat(half) - 8))
            // Lobes round the edge, so the outline isn't a disc.
            let lobes = (0..<7).map { _ in (rnd() * 2 * .pi, 0.75 + rnd() * 0.25) }
            // Dark leaves first (the back of the spray), light ones on top.
            for k in 0..<spray.count {
                let a = rnd() * 2 * .pi
                var edge: CGFloat = 1 - spray.ragged
                for (la, lr) in lobes { edge = max(edge, lr * max(cos(a - la), 0)) }
                let r = sqrt(rnd()) * spray.reach * edge
                let cx = ox + (0.5 + cos(a) * r) * CGFloat(half), cy = oy + (0.5 + sin(a) * r) * CGFloat(half)
                let len = spray.leaf * CGFloat(half) * (0.7 + rnd() * 0.6)
                let light = 0.35 + 0.65 * CGFloat(k) / CGFloat(spray.count) * (0.75 + rnd() * 0.25)
                ctx.saveGState()
                ctx.translateBy(x: cx, y: cy)
                ctx.rotate(by: rnd() * 2 * .pi)
                ctx.setFillColor(red: light, green: light, blue: light, alpha: 1)
                // A pointed leaf: two arcs.
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -len / 2, y: 0))
                path.addQuadCurve(to: CGPoint(x: len / 2, y: 0), control: CGPoint(x: 0, y: len * 0.42))
                path.addQuadCurve(to: CGPoint(x: -len / 2, y: 0), control: CGPoint(x: 0, y: -len * 0.42))
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.restoreGState()
        }
        // The conifer's bough: needles in a point, the edge stepped where each layer of branches ends and droops.
        do {
            let ox = CGFloat(half), oy = CGFloat(half), side = CGFloat(half)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: ox + 4, y: oy + 4, width: side - 8, height: side - 8))
            let count = 900
            for k in 0..<count {
                let v = 0.03 + sqrt(rnd()) * 0.95                       // more needles lower down, where it's wider
                let step = v * 5 - (v * 5).rounded(.down)              // five layers of branches
                let width = 0.47 * v * (0.62 + 0.38 * step)
                let u = (rnd() * 2 - 1) * width
                let edge = abs(u) / max(width, 0.001)
                let len = side * 0.075 * (0.7 + rnd() * 0.6)
                // Darker in the middle (the back of the tree), lighter at the tips of the boughs and later drawn.
                let light = (0.3 + 0.5 * edge + 0.2 * step) * (0.8 + 0.2 * CGFloat(k) / CGFloat(count))
                ctx.saveGState()
                ctx.translateBy(x: ox + (0.5 + u) * side, y: oy + v * side)
                // Needles sweep outwards and down.
                ctx.rotate(by: (u < 0 ? .pi - 0.55 : 0.55) + (rnd() - 0.5) * 0.7)
                ctx.setFillColor(red: min(light, 1), green: min(light, 1), blue: min(light, 1), alpha: 1)
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -len / 2, y: 0))
                path.addQuadCurve(to: CGPoint(x: len / 2, y: 0), control: CGPoint(x: 0, y: len * 0.3))
                path.addQuadCurve(to: CGPoint(x: -len / 2, y: 0), control: CGPoint(x: 0, y: -len * 0.3))
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage() else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(cgImage: image, options: [.generateMipmaps: true, .SRGB: false])
    }()
}
