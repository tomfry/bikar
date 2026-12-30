import Foundation
import ImageIO
import UIKit
import os
import BikarCore
import BikarModelKit

/// The kit's jersey designs, drawn from their data (`JerseyCatalogue`; AGENTS.md, "Jerseys"): each design's two
/// pictures, read once from the catalogue's folder, and a jersey composed from them in a rider's colours when it's asked
/// for. A map's skin brings the same two pictures in its own textures.
///
/// - The **tint** colours the cloth: its red is the rider's jersey colour, its green their trim colour, its blue white,
///   and what's left black.
/// - The **art** goes over it: opaque shows as drawn, clear shows the cloth.
///
/// The engine knows nothing of any one design: the plain jersey is the one with neither picture.
enum JerseyArt {
    /// A picture decoded to premultiplied RGBA, `side` px square.
    struct Bitmap: Sendable {
        let side: Int
        let bytes: [UInt8]
    }

    private struct State {
        /// By file path; nil for a file that's missing or broken (said once).
        var bitmaps: [String: Bitmap?] = [:]
        /// Composed jerseys, by design and colours, oldest first.
        var jerseys: [String: UIImage] = [:]
        var order: [String] = []
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())
    /// Composed jerseys kept (a full pack in different kits is 24).
    static let kept = 48
    /// The largest picture read (they're made at 512 px).
    static let maxSide = 1024

    /// A design in a rider's colours, or nil when there's nothing to draw: the plain jersey, a design this version
    /// doesn't have, or one whose pictures can't be read. The jersey is then just its colour.
    static func image(_ id: JerseyPattern, jersey: UIColor, trim: UIColor) -> UIImage? {
        let catalogue = JerseyCatalogue.shared
        guard let d = catalogue.design(id), !d.isPlain, let folder = catalogue.folder else { return nil }
        let key = "\(id.rawValue)|\(hex(jersey))|\(hex(trim))"
        if let hit = state.withLock({ $0.jerseys[key] }) { return hit }
        let tint = d.tint.flatMap { bitmap(folder.appendingPathComponent($0)) }
        let art = d.art.flatMap { bitmap(folder.appendingPathComponent($0)) }
        guard let image = compose(tint: tint, art: art, jersey: jersey, trim: trim) else { return nil }
        state.withLock { s in
            if s.jerseys[key] == nil { s.order.append(key) }
            s.jerseys[key] = image
            while s.order.count > kept { s.jerseys[s.order.removeFirst()] = nil }
        }
        return image
    }

    /// A map skin's jersey: its art (`jerseyTexture`) over the cloth its tint (`jerseyTint`) colours.
    static func image(art: CGImage?, tint: CGImage?, jersey: UIColor, trim: UIColor) -> UIImage? {
        compose(tint: tint.flatMap(bitmap), art: art.flatMap(bitmap), jersey: jersey, trim: trim)
    }

    // MARK: Reading

    /// A design's picture: a PNG, square, power-of-two sides up to `maxSide`, decoded once.
    static func bitmap(_ url: URL) -> Bitmap? {
        let path = url.path
        if let hit = state.withLock({ $0.bitmaps[path] }) { return hit }
        var out: Bitmap?
        if let data = try? Data(contentsOf: url), let source = CGImageSourceCreateWithData(data as CFData, nil),
           CGImageSourceGetCount(source) == 1, let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            out = bitmap(image)
        }
        if out == nil { print("[jerseys] \(url.lastPathComponent) can't be read (a PNG, square, 16 to \(maxSide) px a side, a power of two)") }
        let read = out
        state.withLock { $0.bitmaps[path] = .some(read) }
        return read
    }

    static func bitmap(_ image: CGImage) -> Bitmap? {
        let side = image.width
        guard side == image.height, side >= 16, side <= maxSide, side & (side - 1) == 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? Bitmap(side: side, bytes: bytes) : nil
    }

    // MARK: Composing

    /// The cloth in the rider's colours (from the tint, or all jersey colour without one) with the art over it.
    static func compose(tint: Bitmap?, art: Bitmap?, jersey: UIColor, trim: UIColor) -> UIImage? {
        let side = max(tint?.side ?? 0, art?.side ?? 0)
        guard side > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let j = rgb(jersey), t = rgb(trim)
        var out = [UInt8](repeating: 255, count: side * side * 4)
        // A smaller picture than the other is read at its own scale (maps' skins may bring two sizes).
        func index(_ b: Bitmap, _ x: Int, _ y: Int) -> Int {
            b.side == side ? (y * side + x) * 4 : ((y * b.side / side) * b.side + x * b.side / side) * 4
        }
        for y in 0..<side {
            for x in 0..<side {
                var r = j.r, g = j.g, b = j.b
                if let tint {
                    let k = index(tint, x, y)
                    let jr = Int(tint.bytes[k]), tr = Int(tint.bytes[k + 1]), wh = Int(tint.bytes[k + 2])
                    r = min(255, (j.r * jr + t.r * tr + 255 * wh + 127) / 255)
                    g = min(255, (j.g * jr + t.g * tr + 255 * wh + 127) / 255)
                    b = min(255, (j.b * jr + t.b * tr + 255 * wh + 127) / 255)
                }
                if let art {
                    // Premultiplied: the art's colour plus what shows through it.
                    let k = index(art, x, y)
                    let a = Int(art.bytes[k + 3])
                    if a > 0 {
                        r = min(255, Int(art.bytes[k]) + r * (255 - a) / 255)
                        g = min(255, Int(art.bytes[k + 1]) + g * (255 - a) / 255)
                        b = min(255, Int(art.bytes[k + 2]) + b * (255 - a) / 255)
                    }
                }
                let o = (y * side + x) * 4
                out[o] = UInt8(r)
                out[o + 1] = UInt8(g)
                out[o + 2] = UInt8(b)
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func rgb(_ c: UIColor) -> (r: Int, g: Int, b: Int) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return (byte(r), byte(g), byte(b))
    }

    private static func hex(_ c: UIColor) -> String {
        let v = rgb(c)
        return String(format: "%02X%02X%02X", v.r, v.g, v.b)
    }
}
