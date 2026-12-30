import Foundation
import ImageIO
import Metal
import BikarCore
import BikarModelKit

/// Base's cumulus (Base/textures/sky-cumulus.png, drawn by Tools/textures/make_clouds.py): numbers rather than a colour,
/// which `WorldShaders.sky` gives the time of day's. Where the app hasn't got it, the sky draws its plain clouds.
enum SkyPicture {
    private static let url = Bundle.main.url(forResource: "sky-cumulus", withExtension: "png", subdirectory: BaseFolder.textures)
    static var has: Bool { url != nil }

    @MainActor private static var made: [Int: MTLTexture] = [:]

    /// The picture at up to `width` pixels across: 9 MB at 3,072, 2 MB at 1,536.
    @MainActor static func texture(width: Int) -> MTLTexture? {
        if let t = made[width] { return t }
        // Its bytes as they're in the file: anything that minds an image's colours (a thumbnail, a texture loader) turns them.
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerComponent == 8, [24, 32].contains(image.bitsPerPixel), let data = image.dataProvider?.data as Data?,
              data.count >= image.bytesPerRow * image.height else { return nil }
        let step = max(1, image.width / width), w = image.width / step, h = image.height / step
        let pixel = image.bitsPerPixel / 8, row = image.bytesPerRow
        // Where a pixel's red, green and blue are: an app's PNGs may be packed blue first, or after an alpha.
        let first = [.first, .premultipliedFirst, .noneSkipFirst].contains(image.alphaInfo)
        let little = image.byteOrderInfo == .order32Little
        let rgb = switch (first, little) { case (true, true): [2, 1, 0]; case (true, false): [1, 2, 3]; case (false, true): [3, 2, 1]; case (false, false): [0, 1, 2] }
        // (No smaller sizes: the sky is always read at its full one, or the seam at north would show.)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        guard let t = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: d) else { return nil }
        var out = [UInt8](repeating: 255, count: w * h * 4)
        data.withUnsafeBytes { p in
            out.withUnsafeMutableBufferPointer { o in
                for y in 0..<h {
                    for x in 0..<w {
                        for c in 0..<3 {
                            var sum = 0
                            for v in 0..<step { for u in 0..<step { sum += Int(p[(y * step + v) * row + (x * step + u) * pixel + rgb[c]]) } }
                            o[(y * w + x) * 4 + c] = UInt8(sum / (step * step))
                        }
                    }
                }
            }
        }
        out.withUnsafeBytes { t.put($0, width: w, height: h) }
        made[width] = t
        return t
    }
}
