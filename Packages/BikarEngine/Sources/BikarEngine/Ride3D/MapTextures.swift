import Foundation
import ImageIO
import Metal
import UIKit
import os
import BikarCore
import BikarModelKit

/// A map's own textures (`textures/<name>.png`, AGENTS.md "Textures"), for its materials, its ground and road, and its
/// riders' jerseys. Each is read from the map's folder (its library in `ModelLibrary`) the first time it's drawn, its
/// PNG header checked against the rules before anything is decoded (`MapTextureBudget`: square, power-of-two sides,
/// 64 MB of a map's textures decoded at most), decoded once into a bitmap of exactly that size, and kept until the
/// map's models are let go of (`ModelLibrary.release`). A texture that breaks a rule, or would take its map over its
/// budget, isn't drawn (its faces keep their colours).
public enum MapTextures {
    private struct State {
        var budgets: [String: MapTextureBudget] = [:]
        var images: [String: CGImage] = [:]
        /// Textures already taken from their map's budget, by key: two threads after one at once take it once.
        var admitted: [String: (width: Int, height: Int)] = [:]
        /// Textures that were refused, by key, with why (said once).
        var refused: [String: String] = [:]
        /// Textures' average colours (`mean`), by key.
        var means: [String: SIMD3<Float>] = [:]
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())

    /// The texture `name` (`stone.png`) of the map registered as `library`, decoded; nil if there's no such file, or
    /// it's refused. `ground`: a texture theme.json's ground names, which may be 2048 px; `sky`: a sky picture, which
    /// may be wider than it's tall. Safe from any thread.
    ///
    /// `base:<name>.png` is one of Bikar's own (`Base/textures`, docs/textures.md), whichever map asks: kept under the
    /// base's own budget, never the map's 64 MB.
    public static func image(_ library: String, _ name: String, ground: Bool = false, sky: Bool = false) -> CGImage? {
        if name.hasPrefix(basePrefix) { return image(baseLibrary, String(name.dropFirst(basePrefix.count)), ground: ground, sky: sky) }
        ModelLibrary.onRelease("textures") { release() }
        let key = library + "/" + name
        if let hit = state.withLock({ $0.images[key] }) { return hit }
        if state.withLock({ $0.refused[key] != nil }) { return nil }
        if name.hasPrefix(billboardPrefix) { return picture(library, String(name.dropFirst(billboardPrefix.count)), key: key) }
        guard name.hasSuffix(".png"), MapWad.isName(name.dropLast(4)), let url = url(library, name),
              let data = try? Data(contentsOf: url) else { return nil }
        do {
            // Admitted against the map's budget before it's decoded.
            let size = try state.withLock { s -> (width: Int, height: Int) in
                if let size = s.admitted[key] { return size }
                var b = s.budgets[library] ?? MapTextureBudget()
                let size = try b.admit(data, name: name, ground: ground, sky: sky)
                s.budgets[library] = b
                s.admitted[key] = size
                return size
            }
            guard let image = decode(data, width: size.width, height: size.height) else {
                state.withLock { if $0.admitted.removeValue(forKey: key) != nil { $0.budgets[library]?.release(width: size.width, height: size.height) } }
                throw MapWadError("textures/\(name) doesn't decode to \(size.width)×\(size.height) px")
            }
            state.withLock { $0.images[key] = image }
            return image
        } catch {
            state.withLock { $0.refused[key] = "\(error)" }
            print("[textures] \(library): \(error)")
            return nil
        }
    }

    /// A billboard's picture goes by `billboards/<file>` where a texture's name would (`ModelLibrary.Sink.key`).
    static let billboardPrefix = "billboards/"

    /// One of Bikar's own textures goes by `base:<file>` where a map's would; they're the library `base`'s.
    static let basePrefix = "base:"
    private static let baseLibrary = "base"

    /// A billboard's picture (`billboards/<name>.jpg` or `.png`), any shape, decoded within the map's budget.
    private static func picture(_ library: String, _ file: String, key: String) -> CGImage? {
        guard file.hasSuffix(".jpg") || file.hasSuffix(".png"), MapWad.isName(file.dropLast(4)),
              let url = pictureURL(library, file), let data = try? Data(contentsOf: url) else { return nil }
        do {
            let size = try state.withLock { s -> (width: Int, height: Int) in
                if let size = s.admitted[key] { return size }
                var b = s.budgets[library] ?? MapTextureBudget()
                let size = try b.admitPicture(data, name: file)
                s.budgets[library] = b
                s.admitted[key] = size
                return size
            }
            guard let image = decode(data, width: size.width, height: size.height) else {
                state.withLock { if $0.admitted.removeValue(forKey: key) != nil { $0.budgets[library]?.release(width: size.width, height: size.height) } }
                throw MapWadError("billboards/\(file) doesn't decode to \(size.width)×\(size.height) px")
            }
            state.withLock { $0.images[key] = image }
            return image
        } catch {
            state.withLock { $0.refused[key] = "\(error)" }
            print("[textures] \(library): \(error)")
            return nil
        }
    }

    /// A library's billboard pictures with their shapes (width over height, from each file's header), in order.
    static func pictureShapes(_ library: String) -> [(name: String, aspect: Float)] {
        pictures(library).compactMap { name in
            guard let url = pictureURL(library, name), let h = FileHandle(forReadingAtPath: url.path) else { return nil }
            defer { try? h.close() }
            guard let head = try? h.read(upToCount: 1 << 16), let (w, ht) = PictureHeader.size(head), ht > 0 else { return nil }
            return (name, Float(w) / Float(ht))
        }
    }

    /// A library's billboard pictures (`billboards/`), their file names in order.
    static func pictures(_ library: String) -> [String] {
        let names: [String]
        if let dir = ModelLibrary.folder(of: library) {
            names = (try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("billboards").path)) ?? []
        } else {
            let found = ["jpg", "png"].flatMap { Bundle.main.paths(forResourcesOfType: $0, inDirectory: "Maps/\(library)/billboards") }
            names = found.map { ($0 as NSString).lastPathComponent }
        }
        return names.filter { ($0.hasSuffix(".jpg") || $0.hasSuffix(".png")) && MapWad.isName($0.dropLast(4)) }.sorted()
    }

    private static func pictureURL(_ library: String, _ file: String) -> URL? {
        if let dir = ModelLibrary.folder(of: library) {
            let u = dir.appendingPathComponent("billboards").appendingPathComponent(file)
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
        let dot = file.lastIndex(of: ".")!
        return Bundle.main.url(forResource: String(file[..<dot]), withExtension: String(file[file.index(after: dot)...]), subdirectory: "Maps/\(library)/billboards")
    }

    /// Decoded bytes a map's textures take now.
    static func used(_ library: String) -> Int { state.withLock { $0.budgets[library]?.used ?? 0 } }

    /// The average colour (linear) of the texture `name` of `library` (`base:` for Bikar's own), worked out once; nil if
    /// it isn't drawn (`image`). What a model's faces take far off, where the picture is its own colour
    /// (`ModelTextures.mean`).
    static func mean(_ library: String, _ name: String) -> SIMD3<Float>? {
        let key = (name.hasPrefix(basePrefix) ? baseLibrary : library) + "/" + (name.hasPrefix(basePrefix) ? String(name.dropFirst(basePrefix.count)) : name)
        if let hit = state.withLock({ $0.means[key] }) { return hit }
        guard let image = image(library, name) else { return nil }
        let m = average(image)
        state.withLock { $0.means[key] = m }
        return m
    }

    // MARK: On the GPU

    /// A picture on the GPU, mipmapped, in a pixel format of our choosing rather than a loader's: a colour as sRGB
    /// (`rgba8Unorm_srgb`: the GPU hands the shader linear colour, and makes the mipmaps in linear), a normal map as the
    /// numbers it holds (`rgba8Unorm`). Its bytes as decoded here (sRGB, so a normal map's numbers are kept). The ground's
    /// photographs (`GroundLayers`) and models' projected textures (`ModelTextureShader`) both go up this way, so a
    /// picture's average, read back from its smallest mipmap, is in the colour space its samples are.
    /// The one it returns is the GPU's alone (`.private`), which it keeps compressed without loss as it reads it.
    /// `soft`: a partly clear pixel's light is stored times its alpha, rather than its byte, so a soft edge divided by its
    /// alpha is the painted colour (the sky's pictures, which blend). `side`: brought down to that many pixels a side.
    @MainActor static func gpu(_ image: CGImage, srgb: Bool, soft: Bool = false, side: Int? = nil) -> MTLTexture? {
        let w = min(side ?? image.width, image.width), h = min(side ?? image.height, image.height)
        guard let (device, queue) = uploads,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = w == image.width ? .none : .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let bytes = ctx.data else { return nil }
        if soft {
            let p = bytes.bindMemory(to: UInt8.self, capacity: w * h * 4)
            for i in stride(from: 0, to: w * h * 4, by: 4) where p[i + 3] > 0 && p[i + 3] < 255 {
                // CoreGraphics multiplied the bytes; the GPU blends light.
                let k = powf(Float(p[i + 3]) / 255, 1 / 2.2 - 1)
                for c in 0..<3 { p[i + c] = UInt8(min(Float(p[i + c]) * k, 255)) }
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h, mipmapped: true)
        desc.usage = .shaderRead
        desc.storageMode = .private
        guard let t = device.makeTexture(descriptor: desc), let buffer = device.makeBuffer(bytes: bytes, length: w * h * 4),
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: w * 4, sourceBytesPerImage: w * h * 4,
                  sourceSize: MTLSize(width: w, height: h, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return t
    }

    /// The device and one queue for every picture's upload.
    @MainActor private static let uploads: (device: MTLDevice, queue: MTLCommandQueue)? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        return (device, queue)
    }()

    /// The picture's average colour, linear: what it fades to far off.
    static func average(_ image: CGImage) -> SIMD3<Float> {
        let side = 32
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return SIMD3(repeating: 0.2) }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return SIMD3(repeating: 0.2) }
        let px = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var sum = SIMD3<Float>.zero
        for i in 0..<(side * side) {
            sum += SIMD3(toLinear(px[i * 4]), toLinear(px[i * 4 + 1]), toLinear(px[i * 4 + 2]))
        }
        return sum / Float(side * side)
    }

    /// An sRGB byte as linear.
    static func toLinear(_ v: UInt8) -> Float {
        let c = Float(v) / 255
        return c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
    }

    /// Lets go of every texture (with the models: `ModelLibrary.release`).
    public static func release() { state.withLock { $0 = State() } }

    /// Where a library's texture is: in a map file's folder, in the app's folder for a map that comes with it, or in
    /// the app's Base for Bikar's own.
    private static func url(_ library: String, _ name: String) -> URL? {
        if library == baseLibrary {
            return Bundle.main.url(forResource: String(name.dropLast(4)), withExtension: "png", subdirectory: BaseFolder.textures)
        }
        if let dir = ModelLibrary.folder(of: library) {
            let u = dir.appendingPathComponent("textures").appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
        return Bundle.main.url(forResource: String(name.dropLast(4)), withExtension: "png", subdirectory: "Maps/\(library)/textures")
    }

    /// The PNG decoded into an sRGB bitmap of exactly `side` × `side` (its header's size), or nil.
    static func decode(_ data: Data, side: Int) -> CGImage? { decode(data, width: side, height: side) }

    /// The PNG decoded into an sRGB bitmap of exactly `width` × `height` (its header's size), or nil.
    static func decode(_ data: Data, width: Int, height: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
              image.width == width, image.height == height,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}
