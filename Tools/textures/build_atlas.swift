// Lays out the building materials' photo atlas, Content/Base/textures/build-photos.png, and its normal maps'
// atlas, build-photos-n.png, from Tools/textures/build-atlas.json: 4 × 4 tiles of 256 px, one per building material
// in ModelMaterials.buildMaterials' order (brick at the top left, then across), each its photograph shrunk to a 240 px
// repeat with 8 px of the same picture wrapped round it, so the GPU's mipmaps (2 × 2 boxes, never across a tile's
// edge) don't bleed one material into the next. A material without a photograph gets a plain tile (mid grey, a flat
// normal): it keeps its drawn pattern. Colours are kept as the sRGB they're photographed in; normal maps as the
// numbers they hold (DirectX's, green down).
//
// Usage: swift Tools/textures/build_atlas.swift <sources folder>
//   <sources folder> is where Tools/textures/fetch_build_photos.sh wrote its pictures (<scratch>/sources).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let grid = 4, tile = 256, pad = 8, inner = 240, side = grid * tile

struct Recipe: Decodable {
    struct Tile: Decodable { var material: String; var colour: String?; var normal: String?; var stack: Int? }
    var tiles: [Tile]
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: swift Tools/textures/build_atlas.swift <sources folder>\n".data(using: .utf8)!)
    exit(64)
}
let sources = URL(fileURLWithPath: CommandLine.arguments[1])
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let repo = here.deletingLastPathComponent().deletingLastPathComponent()
let base = repo.appendingPathComponent("Content/Base/textures")
let recipe = try JSONDecoder().decode(Recipe.self, from: Data(contentsOf: here.appendingPathComponent("build-atlas.json")))
guard recipe.tiles.count == grid * grid else { fatalError("build-atlas.json has \(recipe.tiles.count) tiles; it needs \(grid * grid)") }

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let info = CGImageAlphaInfo.premultipliedLast.rawValue

func load(_ name: String) -> CGImage {
    let url = name.hasPrefix("base:") ? base.appendingPathComponent(String(name.dropFirst(5))) : sources.appendingPathComponent(name)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let im = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("can't read \(url.path)")
    }
    return im
}

/// The picture as RGBA bytes, `n` × `n`, drawn smooth: stacked `stack` times down itself first (a wide picture made
/// square), then shrunk. Drawn in sRGB, as the bytes are, so neither a photograph's colours nor a normal map's numbers
/// are converted.
func repeatTexels(_ im: CGImage, stack: Int, _ n: Int) -> [UInt8] {
    var square = im
    if stack > 1 {
        let w = im.width, h = im.height * stack
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info)!
        for i in 0..<stack { c.draw(im, in: CGRect(x: 0, y: i * im.height, width: w, height: im.height)) }
        square = c.makeImage()!
    }
    var px = [UInt8](repeating: 0, count: n * n * 4)
    px.withUnsafeMutableBytes { buf in
        let c = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: info)!
        c.interpolationQuality = .high
        c.draw(square, in: CGRect(x: 0, y: 0, width: n, height: n))
    }
    return px
}

func atlas(_ pick: (Recipe.Tile) -> String?, plain: [UInt8]) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: side * side * 4)
    for (t, entry) in recipe.tiles.enumerated() {
        let rep: [UInt8]
        if let name = pick(entry) {
            rep = repeatTexels(load(name), stack: entry.stack ?? 1, inner)
        } else {
            rep = (0..<(inner * inner)).flatMap { _ in plain }
        }
        let ox = (t % grid) * tile, oy = (t / grid) * tile
        for y in 0..<tile {
            let sy = ((y - pad) % inner + inner) % inner
            for x in 0..<tile {
                let sx = ((x - pad) % inner + inner) % inner
                let s = (sy * inner + sx) * 4, d = ((oy + y) * side + ox + x) * 4
                out[d] = rep[s]; out[d + 1] = rep[s + 1]; out[d + 2] = rep[s + 2]; out[d + 3] = 255
            }
        }
    }
    return out
}

func write(_ px: [UInt8], _ name: String) {
    var bytes = px
    let url = base.appendingPathComponent(name)
    bytes.withUnsafeMutableBytes { buf in
        let c = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, c.makeImage()!, nil)
        guard CGImageDestinationFinalize(dest) else { fatalError("can't write \(url.path)") }
    }
    print("wrote \(url.path)")
}

write(atlas({ $0.colour }, plain: [128, 128, 128, 255]), "build-photos.png")
write(atlas({ $0.normal }, plain: [128, 128, 255, 255]), "build-photos-n.png")
