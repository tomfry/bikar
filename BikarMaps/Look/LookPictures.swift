import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import UIKit
import simd
import BikarCore

/// What Look does to pictures: reading them, fitting them to a map's rules (square, power-of-two sides; a sky picture
/// a strip), making them pixel art, writing them as PNG, and finding where a map uses each.
enum LookPictures {
    // MARK: Reading

    /// A picture's first frame, decoded (PNG, JPEG, HEIC, anything ImageIO reads).
    static func image(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) >= 1 else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// A small copy for a thumbnail (`side` px on its long side).
    static func thumbnail(_ data: Data, side: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Small pictures (pixel art) stay as they are, so they're drawn crisp.
        if let (w, h) = PictureHeader.size(data), max(w, h) <= side, let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            return UIImage(cgImage: img)
        }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) }
    }

    // MARK: Fitting

    /// How a picture that isn't square is made square.
    enum Fit: String, CaseIterable, Identifiable {
        /// The middle square of it.
        case crop
        /// All of it, squashed to a square.
        case stretch
        /// All of it, with clear edges round it.
        case pad
        var id: String { rawValue }
        var title: String {
            switch self {
            case .crop: "Crop to the middle"
            case .stretch: "Squash to fit"
            case .pad: "Fit inside, clear edges"
            }
        }
    }

    /// The power-of-two side nearest `x` (16–`cap`), rounding down from halfway up to the next.
    static func powerOfTwo(near x: Int, cap: Int = MapTextureBudget.maxSide) -> Int {
        var p = MapTextureBudget.minSide
        while p * 2 <= cap && Double(p * 2) <= Double(x) * 1.25 { p *= 2 }
        return p
    }

    /// `image` drawn into `width` × `height` px (sRGB, with alpha), fitted as `fit` says; `smooth` false draws hard
    /// pixels (pixel art scaled up stays crisp).
    static func resize(_ image: CGImage, width: Int, height: Int, fit: Fit = .crop, smooth: Bool = true) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = smooth ? .high : .none
        let w = Double(image.width), h = Double(image.height), tw = Double(width), th = Double(height)
        var rect = CGRect(x: 0, y: 0, width: tw, height: th)
        switch fit {
        case .stretch: break
        case .crop:
            let k = max(tw / w, th / h)
            rect = CGRect(x: (tw - w * k) / 2, y: (th - h * k) / 2, width: w * k, height: h * k)
        case .pad:
            let k = min(tw / w, th / h)
            rect = CGRect(x: (tw - w * k) / 2, y: (th - h * k) / 2, width: w * k, height: h * k)
        }
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    // MARK: Pixel art

    /// The picture as pixel art: shrunk to `pixels` across (averaging each block), its colours cut to `colours`
    /// (0 keeps them all), then drawn back up with hard pixels to `side` (the texture's size; pixel art is crisp at any
    /// size under `pixelArt`, so `side` may stay small).
    static func pixelArt(_ image: CGImage, pixels: Int, colours: Int, side: Int) -> CGImage? {
        guard let small = resize(image, width: pixels, height: pixels, fit: .stretch, smooth: true) else { return nil }
        var bmp = rgba(small)
        if colours > 0 { quantise(&bmp, colours: colours) }
        guard let cut = makeImage(bmp, width: pixels, height: pixels) else { return nil }
        return side == pixels ? cut : resize(cut, width: side, height: side, fit: .stretch, smooth: false)
    }

    /// Cuts a picture's colours to `colours`, the most used kept (a small k-means over its pixels, seeded evenly; clear
    /// pixels kept clear).
    static func quantise(_ px: inout [UInt8], colours: Int) {
        let n = px.count / 4
        guard n > 0, colours > 0 else { return }
        var points: [SIMD3<Float>] = []
        points.reserveCapacity(n)
        for i in 0..<n where px[i * 4 + 3] > 0 { points.append(SIMD3(Float(px[i * 4]), Float(px[i * 4 + 1]), Float(px[i * 4 + 2]))) }
        guard !points.isEmpty else { return }
        let k = min(colours, points.count)
        // Seeds spread along the brightness order, so dark and light both get colours.
        let order = points.indices.sorted { simd_reduce_add(points[$0]) < simd_reduce_add(points[$1]) }
        var centres = (0..<k).map { points[order[min(order.count - 1, ($0 * 2 + 1) * order.count / (2 * k))]] }
        for _ in 0..<10 {
            var sums = [SIMD3<Float>](repeating: .zero, count: k), counts = [Int](repeating: 0, count: k)
            for p in points {
                let j = nearest(p, centres)
                sums[j] += p
                counts[j] += 1
            }
            for j in 0..<k where counts[j] > 0 { centres[j] = sums[j] / Float(counts[j]) }
        }
        for i in 0..<n where px[i * 4 + 3] > 0 {
            let c = centres[nearest(SIMD3(Float(px[i * 4]), Float(px[i * 4 + 1]), Float(px[i * 4 + 2])), centres)]
            px[i * 4] = UInt8(min(max(c.x.rounded(), 0), 255))
            px[i * 4 + 1] = UInt8(min(max(c.y.rounded(), 0), 255))
            px[i * 4 + 2] = UInt8(min(max(c.z.rounded(), 0), 255))
        }
    }

    private static func nearest(_ p: SIMD3<Float>, _ cs: [SIMD3<Float>]) -> Int {
        var best = 0, d = Float.greatestFiniteMagnitude
        for (j, c) in cs.enumerated() {
            let e = simd_distance_squared(p, c)
            if e < d { d = e; best = j }
        }
        return best
    }

    /// The picture's pixels, RGBA, premultiplied, top row first.
    static func rgba(_ image: CGImage) -> [UInt8] {
        let w = image.width, h = image.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { buf in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return out
    }

    static func makeImage(_ px: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Whether every pixel is opaque (then the PNG is written without alpha, smaller).
    static func isOpaque(_ image: CGImage) -> Bool {
        let px = rgba(image)
        var i = 3
        while i < px.count { if px[i] != 255 { return false }; i += 4 }
        return true
    }

    // MARK: Writing

    /// The picture as PNG bytes.
    static func png(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    // MARK: Names

    /// A file name a map accepts, made from any (`Lava Rock 2.PNG` → `lava-rock-2`): lower case, `a–z 0–9 - _`, at most 64.
    static func name(from raw: String) -> String {
        var s = raw.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        s = String(s.map { c -> Character in
            if c.isASCII, c.isLetter || c.isNumber || c == "_" || c == "-" { return c }
            return "-"
        })
        while s.contains("--") { s = s.replacingOccurrences(of: "--", with: "-") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        if s.isEmpty { s = "texture" }
        return String(s.prefix(64)).trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
    }

    /// `base`, or `base-2`, `base-3`… if that's taken.
    static func unique(_ base: String, taken: Set<String>) -> String {
        if !taken.contains(base) { return base }
        var i = 2
        while taken.contains("\(String(base.prefix(60)))-\(i)") { i += 1 }
        return "\(String(base.prefix(60)))-\(i)"
    }

    // MARK: Where they're used

    /// A place a map names a file: the JSON file and where in it (`theme.json` `zones[0].ground.texture`), or a model
    /// whose faces show it (through a material).
    struct Use: Hashable, Identifiable {
        var file: String
        var at: String
        var id: String { file + " " + at }
        var text: String { at.isEmpty ? file : "\(file): \(at)" }
    }

    /// Everywhere the map names `value` (a texture's file name, a model's name): every field that names one
    /// (`LookRename.names`) in every JSON file, by its path. For a texture, the models whose materials show it too.
    static func uses(of value: String, in files: [String: Data], texture: Bool = false) -> [Use] {
        var out: [Use] = []
        for (path, data) in files.sorted(by: { $0.key < $1.key }) where path.hasSuffix(".json") {
            guard let v = try? JSONValue.parse(data) else { continue }
            walk(v, "", []) { p, at, s in if s == value, LookRename.names(texture ? .texture : .model, at, in: path) { out.append(Use(file: path, at: p)) } }
        }
        if texture, let data = files["materials.json"], let mats = try? ModelMaterials.read(data) {
            let showing = Set(mats.materials.filter { $0.value.texture == value }.map(\.key))
            if !showing.isEmpty {
                for (model, materials) in modelMaterials(files) {
                    let names = materials.filter { m in showing.contains(m) || showing.contains("\(model)/\(m)") }
                    if !names.isEmpty { out.append(Use(file: "models/\(model).obj", at: "material " + names.sorted().joined(separator: ", "))) }
                }
            }
        }
        return out
    }

    private static func walk(_ v: JSONValue, _ path: String, _ at: [String], _ f: (String, [String], String) -> Void) {
        switch v {
        case .string(let s): f(path, at, s)
        case .array(let a): for (i, x) in a.enumerated() { walk(x, "\(path)[\(i)]", at + ["[]"], f) }
        case .object(let o):
            for k in o.keys.sorted() {
                walk(o[k]!, path.isEmpty ? k : "\(path).\(k)", at + [k], f)
            }
        default: break
        }
    }

    /// Each model's (full version's) `usemtl` names, read quickly from the OBJ text, sorted by model.
    static func modelMaterials(_ files: [String: Data]) -> [(model: String, materials: Set<String>)] {
        var out: [(String, Set<String>)] = []
        for (path, data) in files.sorted(by: { $0.key < $1.key }) {
            guard case .model(let name, .near)? = MapWad.kind(of: path) else { continue }
            out.append((name, usemtl(data)))
        }
        return out
    }

    /// The `usemtl` names in OBJ text.
    static func usemtl(_ data: Data) -> Set<String> {
        var out = Set<String>()
        let bytes = [UInt8](data)
        let key = Array("usemtl ".utf8)
        var i = 0
        while i < bytes.count {
            var j = i
            while j < bytes.count, bytes[j] != 0x0A { j += 1 }
            var a = i
            while a < j, bytes[a] == 0x20 || bytes[a] == 0x09 { a += 1 }
            if j - a > key.count, Array(bytes[a..<(a + key.count)]) == key {
                var name = String(decoding: bytes[(a + key.count)..<j], as: UTF8.self)
                if let hash = name.firstIndex(of: "#") { name = String(name[..<hash]) }
                name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { out.insert(name) }
            }
            i = j + 1
        }
        return out
    }

    // MARK: The budget

    /// The decoded bytes of a map's textures and billboard pictures (4 a pixel), from their headers.
    static func decodedBytes(_ files: [String: Data]) -> Int {
        var total = 0
        for (path, data) in files {
            switch MapWad.kind(of: path) {
            case .texture?, .billboard?:
                if let (w, h) = PictureHeader.size(data) { total += w * h * 4 }
            default: break
            }
        }
        return total
    }

    static func mb(_ bytes: Int) -> String {
        if bytes < 1 << 20 { return "\(max(1, (bytes + 512) >> 10)) KB" }
        let m = Double(bytes) / Double(1 << 20)
        return m < 10 ? String(format: "%.1f MB", m) : String(format: "%.0f MB", m)
    }
}
